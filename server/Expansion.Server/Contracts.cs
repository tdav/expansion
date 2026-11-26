namespace Expansion.Server;

/// <summary>Участник комнаты.</summary>
public sealed record MemberInfo(string Id, string Name);

/// <summary>Комната, какой её видят клиенты.</summary>
public sealed record RoomInfo(string Id, string Name, string HostId, MemberInfo[] Members);

/// <summary>Ответ на вход в лобби.</summary>
public sealed record LobbyInfo(string PlayerId, RoomInfo[] Rooms);
