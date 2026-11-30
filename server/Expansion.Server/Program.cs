using System.Diagnostics;
using System.Text;
using Expansion.Server;
using Expansion.Server.Models;
using Expansion.Server.Services;
using Microsoft.AspNetCore.StaticFiles;
using Microsoft.Extensions.FileProviders;

Console.OutputEncoding = Encoding.UTF8;

// Модуль ASP.NET Core в IIS задаёт эту переменную и в процессе IIS, и рядом с ним
bool underIis = Environment.GetEnvironmentVariable("ASPNETCORE_IIS_PHYSICAL_PATH") is not null;

// --port N, --no-beacon, --parent-pid N (завершиться вместе с указанным процессом — для тестов),
// --wwwroot путь (папка веб-сборки игры; по умолчанию wwwroot рядом с исполняемым файлом)
int port = 5080;
int portIndex = Array.IndexOf(args, "--port");
if (portIndex >= 0
    && (portIndex + 1 >= args.Length || !int.TryParse(args[portIndex + 1], out port) || port is < 1 or > 65535))
{
    Console.Error.WriteLine("После --port нужен номер порта от 1 до 65535.");
    return 1;
}

// флаг без значения разбор командной строки склеил бы со следующим ключом: --no-beacon --wwwroot путь
var builder = WebApplication.CreateBuilder(args.Where(a => a != "--no-beacon").ToArray());
if (!underIis)
{
    // под IIS адрес и порт задают привязки сайта
    builder.WebHost.UseUrls($"http://0.0.0.0:{port}");
}

// Снимки боя крупнее стандартных 32 КБ; предел — на весь кадр вместе с длиной, в игре он же SignalRClient.MAX_SEND_FRAME.
// Игра говорит по MessagePack (разбор чужих данных в нём по умолчанию — MessagePackSecurity.UntrustedData).
// JSON остаётся ради старых версий игры: им нужен понятный отказ из JoinLobby.
builder.Services.AddSignalR(options => options.MaximumReceiveMessageSize = 256 * 1024).AddMessagePackProtocol();
builder.Services.AddSingleton<Lobby>();
builder.Services.AddSingleton(new ServerOptions(port));
if (!underIis && !args.Contains("--no-beacon"))
{
    builder.Services.AddHostedService<BeaconService>();
}

var app = builder.Build();

// Веб-сборка игры: раздаётся с корня тем же портом, что и хаб. Путь читаем после Build,
// чтобы его видели и тестовые настройки WebApplicationFactory.
string webRoot = app.Configuration["wwwroot"] ?? Path.Combine(AppContext.BaseDirectory, "wwwroot");
bool hasWeb = Directory.Exists(webRoot);
if (hasWeb)
{
    var files = new PhysicalFileProvider(Path.GetFullPath(webRoot));
    var types = new FileExtensionContentTypeProvider();
    types.Mappings[".pck"] = "application/octet-stream";
    types.Mappings[".wasm"] = "application/wasm";
    types.Mappings[".br"] = types.Mappings[".gz"] = "application/octet-stream";
    app.UseDefaultFiles(new DefaultFilesOptions { FileProvider = files });

    // Рядом с большими файлами лежат готовые .br и .gz (tools/build_web.ps1). Подходящий вариант подставляем
    // вместо запрошенного пути, остальное (ETag, 304, HEAD) делает UseStaticFiles. MapStaticAssets не годится:
    // его манифест пишется при сборке сервера, а папку игры меняют без пересборки.
    app.Use(async (context, next) =>
    {
        HttpRequest request = context.Request;
        string path = request.Path.Value ?? "";
        if (path.EndsWith(".br", StringComparison.OrdinalIgnoreCase)
            || path.EndsWith(".gz", StringComparison.OrdinalIgnoreCase))
        {
            context.Response.StatusCode = StatusCodes.Status404NotFound;
            return;
        }

        // Range относится к байтам оригинала
        IFileInfo original = files.GetFileInfo(path);
        if (original.Exists && request.Headers.Range.Count == 0)
        {
            var accepted = request.GetTypedHeaders().AcceptEncoding;
            foreach ((string coding, string suffix) in new[] { ("br", ".br"), ("gzip", ".gz") })
            {
                // точное имя важнее «*», q=0 — «не присылать»
                var entry = accepted.FirstOrDefault(v => v.Value.Equals(coding, StringComparison.OrdinalIgnoreCase))
                    ?? accepted.FirstOrDefault(v => v.Value == "*");
                IFileInfo packed = files.GetFileInfo(path + suffix);
                if (entry is not null && entry.Quality != 0
                    && packed.Exists && packed.LastModified >= original.LastModified)
                {
                    request.Path = path + suffix;
                    context.Items["Content-Encoding"] = coding;
                    break;
                }
            }
        }

        await next(context);
    });
    app.UseStaticFiles(new StaticFileOptions
    {
        FileProvider = files,
        ContentTypeProvider = types,
        OnPrepareResponse = context =>
        {
            HttpResponse response = context.Context.Response;
            // no-cache = браузер каждый раз сверяет ETag: после обновления сервера получит новую игру,
            // без изменений — короткий ответ 304
            response.Headers.CacheControl = "no-cache";
            response.Headers.Vary = "Accept-Encoding";
            if (context.Context.Items["Content-Encoding"] is string coding)
            {
                // тип — от оригинала: имя без .br/.gz
                types.TryGetContentType(Path.GetFileNameWithoutExtension(context.File.Name), out string? type);
                response.ContentType = type;
                if (response.StatusCode == StatusCodes.Status200OK)
                {
                    response.Headers.ContentEncoding = coding;
                }
            }
        },
    });
}

app.MapHub<GameHub>("/game");

app.Lifetime.ApplicationStarted.Register(() =>
{
    if (underIis)
    {
        // порт и адреса знает только IIS; строка попадёт в журнал stdout, если он включён в web.config
        Console.WriteLine("Сервер Expansion запущен под IIS: адрес задают привязки сайта, маячок выключен.");
        Console.WriteLine(hasWeb
            ? "Игра в браузере — в корне сайта."
            : $"Игра в браузере выключена: нет папки {Path.GetFullPath(webRoot)}");
        return;
    }

    Console.WriteLine($"Сервер Expansion запущен, порт {port}. Адрес для ввода в игре:");
    foreach (LanAddress lan in LanAddresses.Get())
    {
        Console.WriteLine($"  {lan.Address}:{port}  ({lan.Interface})");
    }

    Console.WriteLine($"  127.0.0.1:{port}  (только этот компьютер)");
    if (hasWeb)
    {
        Console.WriteLine("Игра в браузере — откройте страницу:");
        foreach (LanAddress lan in LanAddresses.Get())
        {
            Console.WriteLine($"  http://{lan.Address}:{port}/  ({lan.Interface})");
        }

        Console.WriteLine($"  http://localhost:{port}/  (только этот компьютер)");
    }
    else
    {
        Console.WriteLine($"Игра в браузере выключена: нет папки {Path.GetFullPath(webRoot)}");
    }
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
