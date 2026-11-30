using System.Net;

namespace Expansion.Server.Models;

/// <summary>IPv4-адрес активного интерфейса и широковещательный адрес его подсети.</summary>
public sealed record LanAddress(
    string Interface, IPAddress Address, IPAddress Broadcast, string Description, bool HasGateway);
