using MessagePack;

namespace Expansion.Server.Models;

/// <summary>Участник комнаты.</summary>
[MessagePackObject]
public sealed record MemberInfo([property: Key("id")] string Id, [property: Key("name")] string Name);
