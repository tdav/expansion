using Expansion.Server.Models;
using Microsoft.AspNetCore.SignalR;

namespace Expansion.Server;

/// <summary>Тонкий хаб: лобби, комнаты и ретрансляция. Содержимое payload сервер не разбирает.</summary>
public sealed class GameHub(Lobby lobby) : Hub
{
    public const int ProtocolVersion = 3; // 2: до 6 игроков в партии; 3: двоичный протокол, payload — байты
    public const int MaxMembers = 6; // у игры своя Balance.MAX_PLAYERS
    public const int MaxNameLength = 24;

    public async Task<LobbyInfo> JoinLobby(string name, int protocolVersion)
    {
        if (protocolVersion != ProtocolVersion)
        {
            throw new HubException(
                $"Версия игры не подходит серверу: у игры протокол {protocolVersion}, у сервера {ProtocolVersion}. Обновите игру и сервер.");
        }

        string trimmed = (name ?? "").Trim();
        if (trimmed.Length == 0)
        {
            throw new HubException("Введите имя игрока.");
        }

        await lobby.Gate.WaitAsync();
        try
        {
            lobby.Names[this.Context.ConnectionId] = trimmed[..Math.Min(trimmed.Length, MaxNameLength)];
            return new LobbyInfo(this.Context.ConnectionId, [.. lobby.Rooms.Values.Select(r => r.ToInfo())]);
        }
        finally
        {
            lobby.Gate.Release();
        }
    }

    public async Task<RoomInfo> CreateRoom(string roomName)
    {
        string id = this.Context.ConnectionId;
        await lobby.Gate.WaitAsync();
        try
        {
            if (!lobby.Names.TryGetValue(id, out string? playerName))
            {
                throw new HubException("Сначала войдите в лобби.");
            }

            if (lobby.Membership.ContainsKey(id))
            {
                throw new HubException("Вы уже в комнате.");
            }

            string trimmed = (roomName ?? "").Trim();
            if (trimmed.Length == 0)
            {
                trimmed = $"Комната игрока {playerName}";
            }

            var room = new Room(
                Guid.NewGuid().ToString("N")[..8],
                trimmed[..Math.Min(trimmed.Length, MaxNameLength * 2)],
                id);
            room.Members.Add(new MemberInfo(id, playerName));
            lobby.Rooms[room.Id] = room;
            lobby.Membership[id] = room;
            await this.Groups.AddToGroupAsync(id, room.Id);
            return room.ToInfo();
        }
        finally
        {
            lobby.Gate.Release();
        }
    }

    public async Task<RoomInfo> JoinRoom(string roomId)
    {
        string id = this.Context.ConnectionId;
        await lobby.Gate.WaitAsync();
        try
        {
            if (!lobby.Names.TryGetValue(id, out string? playerName))
            {
                throw new HubException("Сначала войдите в лобби.");
            }

            if (lobby.Membership.ContainsKey(id))
            {
                throw new HubException("Вы уже в комнате.");
            }

            if (!lobby.Rooms.TryGetValue(roomId ?? "", out Room? room))
            {
                throw new HubException("Комната не найдена: возможно, хост уже вышел.");
            }

            if (room.Members.Count >= MaxMembers)
            {
                throw new HubException("В комнате нет свободных мест.");
            }

            room.Members.Add(new MemberInfo(id, playerName));
            lobby.Membership[id] = room;
            await this.Groups.AddToGroupAsync(id, room.Id);
            RoomInfo info = room.ToInfo();
            await this.Clients.Group(room.Id).SendAsync("RoomUpdated", info);
            return info;
        }
        finally
        {
            lobby.Gate.Release();
        }
    }

    public async Task LeaveRoom()
    {
        string id = this.Context.ConnectionId;
        await lobby.Gate.WaitAsync();
        try
        {
            if (!lobby.Membership.TryRemove(id, out Room? room))
            {
                return;
            }

            room.Members.RemoveAll(m => m.Id == id);
            await this.Groups.RemoveFromGroupAsync(id, room.Id);

            if (id != room.HostId)
            {
                await this.Clients.Group(room.Id).SendAsync("MemberLeft", id);
                await this.Clients.Group(room.Id).SendAsync("RoomUpdated", room.ToInfo());
                return;
            }

            // без хоста партии нет: комната закрывается, все участники свободны
            lobby.Rooms.TryRemove(room.Id, out _);
            await this.Clients.Group(room.Id).SendAsync("HostLeft");
            foreach (MemberInfo member in room.Members)
            {
                lobby.Membership.TryRemove(member.Id, out _);
                await this.Groups.RemoveFromGroupAsync(member.Id, room.Id);
            }
        }
        finally
        {
            lobby.Gate.Release();
        }
    }

    public Task SendToHost(byte[] payload)
    {
        if (!lobby.Membership.TryGetValue(this.Context.ConnectionId, out Room? room))
        {
            throw new HubException("Вы не в комнате.");
        }

        return this.Clients.Client(room.HostId).SendAsync("FromClient", this.Context.ConnectionId, payload);
    }

    public Task Broadcast(byte[] payload)
    {
        if (!lobby.Membership.TryGetValue(this.Context.ConnectionId, out Room? room)
            || room.HostId != this.Context.ConnectionId)
        {
            throw new HubException("Рассылать сообщения может только хост комнаты.");
        }

        return this.Clients.Group(room.Id).SendAsync("FromHost", payload);
    }

    public override async Task OnDisconnectedAsync(Exception? exception)
    {
        await this.LeaveRoom();
        lobby.Names.TryRemove(this.Context.ConnectionId, out _);
        await base.OnDisconnectedAsync(exception);
    }
}
