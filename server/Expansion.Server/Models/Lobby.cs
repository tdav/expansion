using System.Collections.Concurrent;

namespace Expansion.Server.Models;

/// <summary>Общее состояние лобби: кто вошёл и в каких комнатах сидит.</summary>
public sealed class Lobby
{
    /// <summary>Сериализует смену состава комнат вместе с оповещениями, чтобы они приходили по порядку.</summary>
    // ponytail: один замок на весь сервер; замок на комнату — если комнат станут сотни
    public SemaphoreSlim Gate { get; } = new(1, 1);

    /// <summary>Имена вошедших в лобби по id соединения.</summary>
    public ConcurrentDictionary<string, string> Names { get; } = new();

    /// <summary>Комнаты по id комнаты.</summary>
    public ConcurrentDictionary<string, Room> Rooms { get; } = new();

    /// <summary>Комната каждого участника по id соединения.</summary>
    public ConcurrentDictionary<string, Room> Membership { get; } = new();
}

