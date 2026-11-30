namespace Expansion.Server.Models;

/// <summary>Комната, какой её видят клиенты.</summary>
public sealed record RoomInfo(string Id, string Name, string HostId, MemberInfo[] Members);
