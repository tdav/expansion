using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace Expansion.Server;

/// <summary>IPv4-адрес активного интерфейса и широковещательный адрес его подсети.</summary>
public sealed record LanAddress(string Interface, IPAddress Address, IPAddress Broadcast);

public static class LanAddresses
{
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
                result.Add(new LanAddress(adapter.Name, info.Address, new IPAddress(broadcast)));
            }
        }

        // TODO(human): упорядочить result так, чтобы адрес настоящей домашней сети печатался первым,
        // а виртуальные адаптеры (Hyper-V, WSL, VPN) и 169.254.x.x — в конце. Ничего не выбрасывать.
        return result;
    }
}
