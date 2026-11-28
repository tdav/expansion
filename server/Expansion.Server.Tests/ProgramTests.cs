using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Expansion.Server.Tests;

public sealed class ProgramTests
{
    [Fact]
    public async Task ParentPid_AlreadyExited_ServerStopsCleanly()
    {
        // процесс-родитель, который успел завершиться
        using Process parent = Process.Start(
            new ProcessStartInfo("dotnet", "--list-runtimes") { RedirectStandardOutput = true })!;
        await parent.StandardOutput.ReadToEndAsync();
        await parent.WaitForExitAsync();

        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;
        listener.Stop();

        var start = new ProcessStartInfo("dotnet") { RedirectStandardError = true };
        foreach (string argument in new[]
        {
            typeof(Program).Assembly.Location, "--port", $"{port}", "--no-beacon", "--parent-pid", $"{parent.Id}",
        })
        {
            start.ArgumentList.Add(argument);
        }

        using Process server = Process.Start(start)!;
        try
        {
            Task<string> errors = server.StandardError.ReadToEndAsync();
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30));
            await server.WaitForExitAsync(timeout.Token);

            Assert.True(server.ExitCode == 0, await errors);
        }
        finally
        {
            if (!server.HasExited)
            {
                server.Kill();
            }
        }
    }

    [Fact]
    public async Task WebRoot_Present_ServesGameWithTypesAndNoCache()
    {
        string root = Directory.CreateTempSubdirectory("expansion-www-").FullName;
        try
        {
            await File.WriteAllTextAsync(Path.Combine(root, "index.html"), "<html>игра</html>");
            await File.WriteAllBytesAsync(Path.Combine(root, "index.wasm"), [0, 97, 115, 109]);
            await File.WriteAllBytesAsync(Path.Combine(root, "index.pck"), [1, 2, 3]);
            await using WebApplicationFactory<Program> factory = CreateFactory(root);
            using HttpClient client = factory.CreateClient();

            using HttpResponseMessage page = await client.GetAsync("/");
            Assert.Equal(HttpStatusCode.OK, page.StatusCode);
            Assert.Equal("text/html", page.Content.Headers.ContentType?.MediaType);
            Assert.Contains("игра", await page.Content.ReadAsStringAsync());
            Assert.True(page.Headers.CacheControl?.NoCache, "index.html не должен кэшироваться намертво");

            using HttpResponseMessage wasm = await client.GetAsync("/index.wasm");
            Assert.Equal("application/wasm", wasm.Content.Headers.ContentType?.MediaType);

            using HttpResponseMessage pck = await client.GetAsync("/index.pck");
            Assert.Equal(HttpStatusCode.OK, pck.StatusCode);
            Assert.Equal("application/octet-stream", pck.Content.Headers.ContentType?.MediaType);
            Assert.True(pck.Headers.CacheControl?.NoCache, "пакет игры не должен кэшироваться намертво");

            // хаб на месте и рядом со страницей
            using HttpResponseMessage negotiate = await client.PostAsync("/game/negotiate?negotiateVersion=1", null);
            Assert.Equal(HttpStatusCode.OK, negotiate.StatusCode);
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    [Fact]
    public async Task WebRoot_Missing_ServerWorksAsBefore()
    {
        string missing = Path.Combine(Path.GetTempPath(), "expansion-www-missing-" + Guid.NewGuid());
        await using WebApplicationFactory<Program> factory = CreateFactory(missing);
        using HttpClient client = factory.CreateClient();

        using HttpResponseMessage page = await client.GetAsync("/");
        Assert.Equal(HttpStatusCode.NotFound, page.StatusCode);

        using HttpResponseMessage negotiate = await client.PostAsync("/game/negotiate?negotiateVersion=1", null);
        Assert.Equal(HttpStatusCode.OK, negotiate.StatusCode);
    }

    private static WebApplicationFactory<Program> CreateFactory(string webRoot) => new WebApplicationFactory<Program>()
        .WithWebHostBuilder(builder =>
        {
            builder.UseSetting("wwwroot", webRoot);
            builder.ConfigureTestServices(services =>
                services.Remove(services.Single(d => d.ImplementationType == typeof(BeaconService))));
        });
}
