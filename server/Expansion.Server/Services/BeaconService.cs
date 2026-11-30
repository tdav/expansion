using Expansion.Server.Models;
using System.Net;
using System.Net.Sockets;
using System.Text.Json;

namespace Expansion.Server.Services;

/// <summary>Раз в секунду объявляет сервер в локальной сети UDP-маячком.</summary>
public sealed class BeaconService(ServerOptions options, ILogger<BeaconService> logger) : BackgroundService
{
    public const int BeaconPort = 47800;

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        byte[] message = JsonSerializer.SerializeToUtf8Bytes(
            new { name = Environment.MachineName, port = options.Port, version = GameHub.ProtocolVersion });
        using var udp = new UdpClient(AddressFamily.InterNetwork) { EnableBroadcast = true };
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        var failed = new HashSet<IPAddress>();
        do
        {
            // 255.255.255.255 Windows отправляет только в один интерфейс, поэтому шлём ещё и в каждую подсеть;
            // список читается заново: сеть могли подключить после запуска
            foreach (IPAddress target in LanAddresses.Get().Select(a => a.Broadcast).Append(IPAddress.Broadcast).Distinct())
            {
                try
                {
                    await udp.SendAsync(message, new IPEndPoint(target, BeaconPort), stoppingToken);
                }
                catch (SocketException error)
                {
                    // предупреждаем об адресе один раз, а не каждую секунду
                    if (failed.Add(target))
                    {
                        logger.LogWarning("Маячок не отправлен на {Target}: {Error}", target, error.Message);
                    }
                }
            }
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }
}
