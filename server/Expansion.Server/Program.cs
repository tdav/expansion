using System.Diagnostics;
using System.Text;
using Expansion.Server;

Console.OutputEncoding = Encoding.UTF8;

// --port N, --no-beacon, --parent-pid N (завершиться вместе с указанным процессом — для тестов)
int port = 5080;
int portIndex = Array.IndexOf(args, "--port");
if (portIndex >= 0
    && (portIndex + 1 >= args.Length || !int.TryParse(args[portIndex + 1], out port) || port is < 1 or > 65535))
{
    Console.Error.WriteLine("После --port нужен номер порта от 1 до 65535.");
    return 1;
}

var builder = WebApplication.CreateBuilder(args);
builder.WebHost.UseUrls($"http://0.0.0.0:{port}");
// снимки боя крупнее стандартных 32 КБ
builder.Services.AddSignalR(options => options.MaximumReceiveMessageSize = 256 * 1024);
builder.Services.AddSingleton<Lobby>();
builder.Services.AddSingleton(new ServerOptions(port));
if (!args.Contains("--no-beacon"))
{
    builder.Services.AddHostedService<BeaconService>();
}

var app = builder.Build();
app.MapHub<GameHub>("/game");

app.Lifetime.ApplicationStarted.Register(() =>
{
    Console.WriteLine($"Сервер Expansion запущен, порт {port}. Адрес для ввода в игре:");
    foreach (LanAddress lan in LanAddresses.Get())
    {
        Console.WriteLine($"  {lan.Address}:{port}  ({lan.Interface})");
    }

    Console.WriteLine($"  127.0.0.1:{port}  (только этот компьютер)");
});

int parentIndex = Array.IndexOf(args, "--parent-pid");
if (parentIndex >= 0 && parentIndex + 1 < args.Length && int.TryParse(args[parentIndex + 1], out int parentPid))
{
    try
    {
        Process parent = Process.GetProcessById(parentPid);
        _ = parent.WaitForExitAsync().ContinueWith(_ => app.Lifetime.StopApplication());
    }
    catch (ArgumentException)
    {
        // родитель уже завершился — сервер ему вслед не запускается
        return 0;
    }
}

app.Run();
return 0;

public partial class Program;
