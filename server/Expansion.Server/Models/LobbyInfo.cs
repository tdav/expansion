using MessagePack;

namespace Expansion.Server.Models;

/// <summary>Ответ на вход в лобби.</summary>
/// <remarks>Ключи MessagePack — те же имена, что в JSON: без них поля пришли бы с большой буквы.</remarks>
[MessagePackObject]
public sealed record LobbyInfo([property: Key("playerId")] string PlayerId, [property: Key("rooms")] RoomInfo[] Rooms);
