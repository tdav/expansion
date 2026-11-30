using Expansion.Server.Models;
using Expansion.Server.Services;
using System.Net;

namespace Expansion.Server.Tests;

public sealed class LanAddressesTests
{
    [Fact]
    public void Order_PutsRealHomeNetworkFirst_AndKeepsEveryAddress()
    {
        LanAddress[] input =
        [
            new("Ethernet 2", IPAddress.Parse("169.254.10.1"), IPAddress.Broadcast, "Realtek", true),
            new("vEthernet (Default Switch)", IPAddress.Parse("192.168.100.1"), IPAddress.Broadcast, "Hyper-V Virtual Ethernet Adapter", true),
            new("Ethernet 3", IPAddress.Parse("192.168.50.1"), IPAddress.Broadcast, "Realtek", false),
            new("Туннель", IPAddress.Parse("10.8.0.2"), IPAddress.Broadcast, "OpenVPN Adapter", true),
            new("Модем", IPAddress.Parse("100.64.0.5"), IPAddress.Broadcast, "USB Modem", true),
            new("Wi-Fi", IPAddress.Parse("192.168.1.20"), IPAddress.Broadcast, "Intel Wi-Fi", true),
            new("WSL", IPAddress.Parse("172.20.0.1"), IPAddress.Broadcast, "Virtual Adapter", false),
            new("Ethernet", IPAddress.Parse("10.0.0.7"), IPAddress.Broadcast, "Realtek", true),
        ];

        string[] ordered = [.. LanAddresses.Order(input).Select(a => a.Address.ToString())];

        Assert.Equal(
            [
                "192.168.1.20", "10.0.0.7",                    // со шлюзом, домашние диапазоны (порядок системы)
                "100.64.0.5",                                  // со шлюзом, прочие
                "192.168.50.1",                                // без шлюза
                "192.168.100.1", "10.8.0.2", "172.20.0.1",     // виртуальные: Hyper-V, VPN, WSL
                "169.254.10.1",                                // автоназначенный адрес
            ],
            ordered);
    }
}
