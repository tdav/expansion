using System.Diagnostics;
using System.Net;
using System.Net.Sockets;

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
}
