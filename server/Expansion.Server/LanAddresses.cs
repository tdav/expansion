using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace Expansion.Server;

/// <summary>IPv4-адрес активного интерфейса и широковещательный адрес его подсети.</summary>
public sealed record LanAddress(
    string Interface, IPAddress Address, IPAddress Broadcast, string Description, bool HasGateway);

public static class LanAddresses
{
    private static readonly string[] VirtualMarks = ["vEthernet", "WSL", "VPN", "Hyper-V"];

    public static IReadOnlyList<LanAddress> Get()
    {
        var result = new List<LanAddress>();
        foreach (NetworkInterface adapter in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (adapter.OperationalStatus != OperationalStatus.Up
                || adapter.NetworkInterfaceType == NetworkInterfaceType.Loopback)
            {
                continue;
            }

            foreach (UnicastIPAddressInformation info in adapter.GetIPProperties().UnicastAddresses)
            {
                if (info.Address.AddressFamily != AddressFamily.InterNetwork)
                {
                    continue;
                }

                byte[] address = info.Address.GetAddressBytes();
                byte[] mask = info.IPv4Mask.GetAddressBytes();
                byte[] broadcast = [.. address.Select((b, i) => (byte)(b | ~mask[i]))];
                result.Add(new LanAddress(
                    adapter.Name,
                    info.Address,
                    new IPAddress(broadcast),
                    adapter.Description,
                    adapter.GetIPProperties().GatewayAddresses.Count > 0));
            }
        }

        return [.. Order(result)];
    }

    /// <summary>
    /// Ставит адрес настоящей домашней сети первым: со шлюзом (сначала 192.168.x.x и 10.x.x.x),
    /// затем без шлюза, затем виртуальные адаптеры, в самом конце 169.254.x.x. Ничего не выбрасывает.
    /// </summary>
    public static IEnumerable<LanAddress> Order(IEnumerable<LanAddress> addresses) =>
        // OrderBy устойчив: внутри одной группы остаётся порядок системы
        addresses.OrderBy(a =>
        {
            byte[] ip = a.Address.GetAddressBytes();
            if (ip[0] == 169 && ip[1] == 254)
            {
                return 4;
            }

            string adapter = $"{a.Interface} {a.Description}";
            if (VirtualMarks.Any(mark => adapter.Contains(mark, StringComparison.OrdinalIgnoreCase)))
            {
                return 3;
            }

            if (!a.HasGateway)
            {
                return 2;
            }

            return ip[0] == 10 || (ip[0] == 192 && ip[1] == 168) ? 0 : 1;
        });
}
