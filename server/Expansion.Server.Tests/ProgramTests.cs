using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Text;
using Expansion.Server.Services;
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

    [Theory]
    [InlineData("br, gzip", "br")]
    [InlineData("gzip, deflate", "gzip")]
    [InlineData("br;q=0, gzip", "gzip")]
    [InlineData("*", "br")]
    [InlineData("*, br;q=0", "gzip")]
    [InlineData("br;q=0, gzip;q=0", null)]
    [InlineData("*;q=0", null)]
    [InlineData("deflate", null)]
    [InlineData(null, null)]
    public async Task Compression_PicksReadyVariantByAcceptEncoding(string? accept, string? coding)
    {
        string root = await CreateCompressedRoot();
        try
        {
            await using WebApplicationFactory<Program> factory = CreateFactory(root);
            using HttpClient client = factory.CreateClient();

            using HttpResponseMessage response = await client.SendAsync(Request("/index.wasm", accept));

            Assert.Equal(HttpStatusCode.OK, response.StatusCode);
            Assert.Equal(coding is null ? [] : [coding], response.Content.Headers.ContentEncoding);
            Assert.Equal(coding ?? "original", await response.Content.ReadAsStringAsync());
            Assert.Equal((coding ?? "original").Length, response.Content.Headers.ContentLength);
            Assert.Equal("application/wasm", response.Content.Headers.ContentType?.MediaType);
            Assert.Equal(["Accept-Encoding"], response.Headers.Vary);
            Assert.True(response.Headers.CacheControl?.NoCache);
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    [Fact]
    public async Task Compression_StaleVariant_ServesNewerOriginal()
    {
        string root = await CreateCompressedRoot();
        try
        {
            // заменили только index.wasm: старый .br отдавать нельзя, свежий .gz — можно
            File.SetLastWriteTimeUtc(Path.Combine(root, "index.wasm.br"), DateTime.UtcNow.AddHours(-1));
            await using WebApplicationFactory<Program> factory = CreateFactory(root);
            using HttpClient client = factory.CreateClient();

            using HttpResponseMessage both = await client.SendAsync(Request("/index.wasm", "br, gzip"));
            Assert.Equal("gzip", await both.Content.ReadAsStringAsync());
            using HttpResponseMessage stale = await client.SendAsync(Request("/index.wasm", "br"));
            Assert.Equal("original", await stale.Content.ReadAsStringAsync());
            Assert.Empty(stale.Content.Headers.ContentEncoding);
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    [Fact]
    public async Task Compression_MatchingETag_Returns304_VariantsHaveDifferentETags()
    {
        string root = await CreateCompressedRoot();
        try
        {
            await using WebApplicationFactory<Program> factory = CreateFactory(root);
            using HttpClient client = factory.CreateClient();
            using HttpResponseMessage original = await client.GetAsync("/index.wasm");
            using HttpResponseMessage packed = await client.SendAsync(Request("/index.wasm", "br"));
            EntityTagHeaderValue? tag = packed.Headers.ETag;
            Assert.NotNull(tag);
            Assert.NotEqual(original.Headers.ETag, tag);

            HttpRequestMessage again = Request("/index.wasm", "br");
            again.Headers.IfNoneMatch.Add(tag);
            using HttpResponseMessage repeated = await client.SendAsync(again);
            Assert.Equal(HttpStatusCode.NotModified, repeated.StatusCode);
            Assert.Equal(tag, repeated.Headers.ETag);
            Assert.Equal(["Accept-Encoding"], repeated.Headers.Vary);
            Assert.True(repeated.Headers.CacheControl?.NoCache);

            // тот же ETag без br — другое представление, не 304
            HttpRequestMessage other = Request("/index.wasm", null);
            other.Headers.IfNoneMatch.Add(tag);
            using HttpResponseMessage plain = await client.SendAsync(other);
            Assert.Equal(HttpStatusCode.OK, plain.StatusCode);
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    [Fact]
    public async Task Compression_Range_ServesBytesOfOriginal()
    {
        string root = await CreateCompressedRoot();
        try
        {
            await using WebApplicationFactory<Program> factory = CreateFactory(root);
            using HttpClient client = factory.CreateClient();
            HttpRequestMessage request = Request("/index.wasm", "br, gzip");
            request.Headers.Range = new RangeHeaderValue(2, 4);

            using HttpResponseMessage response = await client.SendAsync(request);

            Assert.Equal(HttpStatusCode.PartialContent, response.StatusCode);
            Assert.Empty(response.Content.Headers.ContentEncoding);
            Assert.Equal("igi", await response.Content.ReadAsStringAsync());
            Assert.Equal(8, response.Content.Headers.ContentRange?.Length);
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    [Fact]
    public async Task Compression_DefaultPageAndHead_Compressed_DirectVariantHidden()
    {
        string root = await CreateCompressedRoot();
        try
        {
            await using WebApplicationFactory<Program> factory = CreateFactory(root);
            using HttpClient client = factory.CreateClient();
            using HttpResponseMessage page = await client.SendAsync(Request("/", "br"));
            Assert.Equal("text/html", page.Content.Headers.ContentType?.MediaType);
            Assert.Equal(["br"], page.Content.Headers.ContentEncoding);

            HttpRequestMessage request = Request("/index.wasm", "gzip");
            request.Method = HttpMethod.Head;
            using HttpResponseMessage head = await client.SendAsync(request);
            Assert.Equal(["gzip"], head.Content.Headers.ContentEncoding);
            Assert.Equal("gzip".Length, head.Content.Headers.ContentLength);

            foreach (string path in new[] { "/index.wasm.br", "/index.wasm.gz", "/index.wasm.BR" })
            {
                using HttpResponseMessage direct = await client.GetAsync(path);
                Assert.Equal(HttpStatusCode.NotFound, direct.StatusCode);
            }
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    [Fact]
    public async Task UnderIis_AddressFromHost_BeaconOff()
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;
        using var spare = new TcpListener(IPAddress.Loopback, 0);
        spare.Start();
        int ignoredPort = ((IPEndPoint)spare.LocalEndpoint).Port;
        spare.Stop();
        listener.Stop();

        // модуль ASP.NET Core в IIS узнаётся по переменной; адрес вместо IIS даёт --urls
        var start = new ProcessStartInfo("dotnet")
        {
            RedirectStandardOutput = true, StandardOutputEncoding = Encoding.UTF8,
        };
        start.Environment["ASPNETCORE_IIS_PHYSICAL_PATH"] = AppContext.BaseDirectory;
        foreach (string argument in new[]
        {
            typeof(Program).Assembly.Location, "--urls", $"http://127.0.0.1:{port}", "--port", $"{ignoredPort}",
            "--parent-pid", $"{Environment.ProcessId}",
        })
        {
            start.ArgumentList.Add(argument);
        }

        using Process server = Process.Start(start)!;
        try
        {
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30));
            string? line;
            do
            {
                line = await server.StandardOutput.ReadLineAsync(timeout.Token);
                Assert.DoesNotContain($":{ignoredPort}", line ?? "");
            }
            while (line is not null && !line.Contains("под IIS"));
            Assert.NotNull(line);
            _ = server.StandardOutput.ReadToEndAsync();

            // адрес от хозяина процесса не перекрыт --port
            using var client = new HttpClient();
            using HttpResponseMessage negotiate = await client.PostAsync(
                $"http://127.0.0.1:{port}/game/negotiate?negotiateVersion=1", null, timeout.Token);
            Assert.Equal(HttpStatusCode.OK, negotiate.StatusCode);

            // маячок слал бы пакет со своим портом раз в секунду
            using var udp = new UdpClient(AddressFamily.InterNetwork);
            udp.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
            udp.Client.Bind(new IPEndPoint(IPAddress.Any, BeaconService.BeaconPort));
            DateTime end = DateTime.UtcNow.AddSeconds(2.5);
            while (DateTime.UtcNow < end)
            {
                if (udp.Available > 0)
                {
                    UdpReceiveResult packet = await udp.ReceiveAsync(timeout.Token);
                    Assert.DoesNotContain($"\"port\":{ignoredPort}", Encoding.UTF8.GetString(packet.Buffer));
                }

                await Task.Delay(20, timeout.Token);
            }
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
    public async Task NoBeacon_BeforeWwwroot_FolderIsServed()
    {
        string root = await CreateCompressedRoot();
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        int port = ((IPEndPoint)listener.LocalEndpoint).Port;
        listener.Stop();

        var start = new ProcessStartInfo("dotnet")
        {
            RedirectStandardOutput = true, StandardOutputEncoding = Encoding.UTF8,
        };
        foreach (string argument in new[]
        {
            typeof(Program).Assembly.Location, "--port", $"{port}", "--no-beacon", "--wwwroot", root,
            "--parent-pid", $"{Environment.ProcessId}",
        })
        {
            start.ArgumentList.Add(argument);
        }

        using Process server = Process.Start(start)!;
        try
        {
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(30));
            string? line;
            do
            {
                line = await server.StandardOutput.ReadLineAsync(timeout.Token);
                Assert.DoesNotContain("Игра в браузере выключена", line ?? "");
            }
            while (line is not null && !line.Contains("Игра в браузере"));
            Assert.NotNull(line);
        }
        finally
        {
            if (!server.HasExited)
            {
                server.Kill();
                await server.WaitForExitAsync();
            }

            Directory.Delete(root, true);
        }
    }

    private static HttpRequestMessage Request(string path, string? acceptEncoding)
    {
        var request = new HttpRequestMessage(HttpMethod.Get, path);
        if (acceptEncoding is not null)
        {
            request.Headers.TryAddWithoutValidation("Accept-Encoding", acceptEncoding);
        }

        return request;
    }

    /// <summary>Вместо настоящего сжатия — имя варианта: видно, какой файл отдан.</summary>
    private static async Task<string> CreateCompressedRoot()
    {
        string root = Directory.CreateTempSubdirectory("expansion-www-").FullName;
        foreach (string name in new[] { "index.html", "index.wasm" })
        {
            await File.WriteAllTextAsync(Path.Combine(root, name), "original");
            await File.WriteAllTextAsync(Path.Combine(root, name + ".br"), "br");
            await File.WriteAllTextAsync(Path.Combine(root, name + ".gz"), "gzip");
        }

        return root;
    }

    private static WebApplicationFactory<Program> CreateFactory(string webRoot) => new WebApplicationFactory<Program>()
        .WithWebHostBuilder(builder =>
        {
            builder.UseSetting("wwwroot", webRoot);
            builder.ConfigureTestServices(services =>
                services.Remove(services.Single(d => d.ImplementationType == typeof(BeaconService))));
        });
}
