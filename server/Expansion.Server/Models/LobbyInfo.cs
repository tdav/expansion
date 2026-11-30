namespace Expansion.Server.Models;

/// <summary>Ответ на вход в лобби.</summary>
public sealed record LobbyInfo(string PlayerId, RoomInfo[] Rooms);
