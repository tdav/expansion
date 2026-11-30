using MessagePack;

namespace Expansion.Server.Models;

/// <summary>Комната, какой её видят клиенты.</summary>
[MessagePackObject]
public sealed record RoomInfo(
    [property: Key("id")] string Id,
    [property: Key("name")] string Name,
    [property: Key("hostId")] string HostId,
    [property: Key("members")] MemberInfo[] Members);
