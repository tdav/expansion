using System.Threading.Channels;
using Expansion.Server.Models;
using Expansion.Server.Services;
using Microsoft.AspNetCore.Http.Connections;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.SignalR;
using Microsoft.AspNetCore.SignalR.Client;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Expansion.Server.Tests;

public sealed class GameHubTests : IAsyncLifetime
{
    private static readonly TimeSpan Wait = TimeSpan.FromSeconds(5);

    private readonly WebApplicationFactory<Program> factory = new WebApplicationFactory<Program>()
        .WithWebHostBuilder(builder => builder.ConfigureTestServices(services =>
        {
            // маячок в тестах хаба не нужен и мешал бы настоящим серверам в сети
            ServiceDescriptor beacon = services.Single(d => d.ImplementationType == typeof(BeaconService));
            services.Remove(beacon);
        }));

    private readonly List<HubConnection> connections = [];

    public Task InitializeAsync() => Task.CompletedTask;

    public async Task DisposeAsync()
    {
        foreach (HubConnection connection in this.connections)
        {
            await connection.DisposeAsync();
        }

        await this.factory.DisposeAsync();
    }

    [Fact]
    public async Task JoinLobby_ReturnsRooms()
    {
        Client host = await this.ConnectAsync("Хост");
        RoomInfo room = await host.Hub.InvokeAsync<RoomInfo>("CreateRoom", "Туманность");

        Client guest = await this.ConnectAsync(null);
        LobbyInfo lobby = await guest.Hub.InvokeAsync<LobbyInfo>("JoinLobby", "Гость", GameHub.ProtocolVersion);

        Assert.NotEmpty(lobby.PlayerId);
        RoomInfo listed = Assert.Single(lobby.Rooms);
        Assert.Equal(room.Id, listed.Id);
        Assert.Equal("Туманность", listed.Name);
    }

    [Fact]
    public async Task VersionMismatch_Rejected()
    {
        Client client = await this.ConnectAsync(null);

        HubException error = await Assert.ThrowsAsync<HubException>(
            () => client.Hub.InvokeAsync<LobbyInfo>("JoinLobby", "Старый", GameHub.ProtocolVersion - 1));

        Assert.Contains("Версия", error.Message);
        // без успешного JoinLobby комнату создать нельзя
        await Assert.ThrowsAsync<HubException>(() => client.Hub.InvokeAsync<RoomInfo>("CreateRoom", "Нет"));
    }

    [Fact]
    public async Task CreateRoom_CallerIsHost()
    {
        Client host = await this.ConnectAsync("Хост");

        RoomInfo room = await host.Hub.InvokeAsync<RoomInfo>("CreateRoom", "Комната");

        MemberInfo member = Assert.Single(room.Members);
        Assert.Equal(room.HostId, member.Id);
        Assert.Equal(host.PlayerId, room.HostId);
        Assert.Equal("Хост", member.Name);
    }

    [Fact]
    public async Task SendToHost_DeliveredOnlyToHost()
    {
        (Client host, Client first, Client second) = await this.RoomOfThreeAsync();

        await first.Hub.InvokeAsync("SendToHost", """{"t":"send"}""");

        (string sender, string payload) = await host.FromClient.Reader.ReadAsync().AsTask().WaitAsync(Wait);
        Assert.Equal(first.PlayerId, sender);
        Assert.Equal("""{"t":"send"}""", payload);
        // метка после проверяемого сообщения: у второго клиента очередь по порядку, чужой команды в ней нет
        await host.Hub.InvokeAsync("Broadcast", "метка");
        Assert.Equal("метка", await second.FromHost.Reader.ReadAsync().AsTask().WaitAsync(Wait));
        Assert.False(second.FromClient.Reader.TryRead(out _));
        Assert.False(first.FromClient.Reader.TryRead(out _));
    }

    [Fact]
    public async Task Broadcast_FromNonHost_Rejected()
    {
        (Client host, Client first, Client second) = await this.RoomOfThreeAsync();

        await Assert.ThrowsAsync<HubException>(() => first.Hub.InvokeAsync("Broadcast", "подделка"));

        // снимок боя крупнее стандартного лимита SignalR (32 КБ) должен проходить
        string snapshot = new('x', 100_000);
        await host.Hub.InvokeAsync("Broadcast", snapshot);
        Assert.Equal(snapshot, await second.FromHost.Reader.ReadAsync().AsTask().WaitAsync(Wait));
    }

    [Fact]
    public async Task MemberLeft_NotifiesHost()
    {
        (Client host, Client first, Client second) = await this.RoomOfThreeAsync();

        await first.Hub.InvokeAsync("LeaveRoom");
        Assert.Equal(first.PlayerId, await host.MemberLeft.Reader.ReadAsync().AsTask().WaitAsync(Wait));

        // обрыв соединения без LeaveRoom
        await second.Hub.DisposeAsync();
        Assert.Equal(second.PlayerId, await host.MemberLeft.Reader.ReadAsync().AsTask().WaitAsync(Wait));
    }

    [Fact]
    public async Task HostLeft_NotifiesRoom()
    {
        (Client host, Client first, Client second) = await this.RoomOfThreeAsync();

        await host.Hub.DisposeAsync();

        await first.HostLeft.Reader.ReadAsync().AsTask().WaitAsync(Wait);
        await second.HostLeft.Reader.ReadAsync().AsTask().WaitAsync(Wait);
        LobbyInfo lobby = await first.Hub.InvokeAsync<LobbyInfo>("JoinLobby", "Первый", GameHub.ProtocolVersion);
        Assert.Empty(lobby.Rooms);
        // бывший участник свободен и может создать свою комнату
        RoomInfo own = await first.Hub.InvokeAsync<RoomInfo>("CreateRoom", "Новая");
        Assert.Equal(first.PlayerId, own.HostId);
    }

    [Fact]
    public async Task JoinRoom_SixMembers_SeventhRejected()
    {
        Client host = await this.ConnectAsync("Хост");
        RoomInfo room = await host.Hub.InvokeAsync<RoomInfo>("CreateRoom", "Комната");
        for (int i = 2; i <= 6; i++)
        {
            Client guest = await this.ConnectAsync($"Гость {i}");
            room = await guest.Hub.InvokeAsync<RoomInfo>("JoinRoom", room.Id);
        }

        Assert.Equal(6, room.Members.Length);
        Client extra = await this.ConnectAsync("Лишний");
        HubException error = await Assert.ThrowsAsync<HubException>(
            () => extra.Hub.InvokeAsync<RoomInfo>("JoinRoom", room.Id));
        Assert.Contains("нет свободных мест", error.Message);
    }

    /// <summary>Подключает клиента; если задано имя — сразу входит в лобби.</summary>
    private async Task<Client> ConnectAsync(string? name)
    {
        HubConnection hub = new HubConnectionBuilder()
            .WithUrl(new Uri(this.factory.Server.BaseAddress, "game"), options =>
            {
                options.Transports = HttpTransportType.LongPolling;
                options.HttpMessageHandlerFactory = _ => this.factory.Server.CreateHandler();
            })
            .Build();
        this.connections.Add(hub);

        var client = new Client(hub);
        hub.On<string, string>("FromClient", (sender, payload) => client.FromClient.Writer.TryWrite((sender, payload)));
        hub.On<string>("FromHost", payload => client.FromHost.Writer.TryWrite(payload));
        hub.On<string>("MemberLeft", id => client.MemberLeft.Writer.TryWrite(id));
        hub.On("HostLeft", () => client.HostLeft.Writer.TryWrite(true));
        await hub.StartAsync();

        if (name is not null)
        {
            client.PlayerId = (await hub.InvokeAsync<LobbyInfo>("JoinLobby", name, GameHub.ProtocolVersion)).PlayerId;
        }

        return client;
    }

    private async Task<(Client Host, Client First, Client Second)> RoomOfThreeAsync()
    {
        Client host = await this.ConnectAsync("Хост");
        Client first = await this.ConnectAsync("Первый");
        Client second = await this.ConnectAsync("Второй");
        RoomInfo room = await host.Hub.InvokeAsync<RoomInfo>("CreateRoom", "Комната");
        await first.Hub.InvokeAsync<RoomInfo>("JoinRoom", room.Id);
        await second.Hub.InvokeAsync<RoomInfo>("JoinRoom", room.Id);
        return (host, first, second);
    }

    private sealed class Client(HubConnection hub)
    {
        public HubConnection Hub { get; } = hub;

        public string PlayerId { get; set; } = "";

        public Channel<(string, string)> FromClient { get; } = Channel.CreateUnbounded<(string, string)>();

        public Channel<string> FromHost { get; } = Channel.CreateUnbounded<string>();

        public Channel<string> MemberLeft { get; } = Channel.CreateUnbounded<string>();

        public Channel<bool> HostLeft { get; } = Channel.CreateUnbounded<bool>();
    }
}
