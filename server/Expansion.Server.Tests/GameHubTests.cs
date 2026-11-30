using System.Text.Json;
using System.Threading.Channels;
using Expansion.Server.Models;
using Expansion.Server.Services;
using MessagePack;
using Microsoft.AspNetCore.Http.Connections;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.SignalR;
using Microsoft.AspNetCore.SignalR.Client;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Options;

namespace Expansion.Server.Tests;

public sealed class GameHubTests : IAsyncLifetime
{
    private static readonly TimeSpan Wait = TimeSpan.FromSeconds(5);

    private static readonly byte[] Command = [0, .. """{"t":"send"}"""u8];

    private static readonly byte[] Mark = [1, 0, 255, 0x1E];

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

        await first.Hub.InvokeAsync("SendToHost", Command);

        (string sender, byte[] payload) = await host.FromClient.Reader.ReadAsync().AsTask().WaitAsync(Wait);
        Assert.Equal(first.PlayerId, sender);
        Assert.Equal(Command, payload);
        // метка после проверяемого сообщения: у второго клиента очередь по порядку, чужой команды в ней нет
        await host.Hub.InvokeAsync("Broadcast", Mark);
        Assert.Equal(Mark, await second.FromHost.Reader.ReadAsync().AsTask().WaitAsync(Wait));
        Assert.False(second.FromClient.Reader.TryRead(out _));
        Assert.False(first.FromClient.Reader.TryRead(out _));
    }

    [Fact]
    public async Task Broadcast_FromNonHost_Rejected()
    {
        (Client host, Client first, Client second) = await this.RoomOfThreeAsync();

        await Assert.ThrowsAsync<HubException>(() => first.Hub.InvokeAsync("Broadcast", Command));

        // снимок боя крупнее стандартного лимита SignalR (32 КБ) должен проходить
        byte[] snapshot = new byte[100_000];
        new Random(1).NextBytes(snapshot);
        await host.Hub.InvokeAsync("Broadcast", snapshot);
        Assert.Equal(snapshot, await second.FromHost.Reader.ReadAsync().AsTask().WaitAsync(Wait));
    }

    /// <summary>Игра до протокола 3 говорит по JSON: ей нужен понятный отказ, а не обрыв рукопожатия.</summary>
    [Fact]
    public async Task OldJsonClient_ToldToUpdate()
    {
        Client old = await this.ConnectAsync(null, json: true);

        HubException error = await Assert.ThrowsAsync<HubException>(
            () => old.Hub.InvokeAsync<LobbyInfo>("JoinLobby", "Старый", 2));

        Assert.Contains("Обновите игру", error.Message);
        Assert.Equal(HubConnectionState.Connected, old.Hub.State);
        await Assert.ThrowsAsync<HubException>(() => old.Hub.InvokeAsync("SendToHost", """{"k":"cmd"}"""));
    }

    [Fact]
    public async Task FieldNames_MessagePack_SameAsJson()
    {
        Client host = await this.ConnectAsync("Хост");
        await host.Hub.InvokeAsync<RoomInfo>("CreateRoom", "Туманность «Ёж»");
        Client json = await this.ConnectAsync(null, json: true);
        Client binary = await this.ConnectAsync(null);

        JsonElement expected = await json.Hub.InvokeAsync<JsonElement>("JoinLobby", "А", GameHub.ProtocolVersion);
        var actual = await binary.Hub.InvokeAsync<Dictionary<string, object>>("JoinLobby", "Б", GameHub.ProtocolVersion);

        Assert.Equal(expected.EnumerateObject().Select(p => p.Name), actual.Keys);
        Assert.Equal(["playerId", "rooms"], actual.Keys);
        JsonElement rooms = expected.GetProperty("rooms");
        string packed = MessagePackSerializer.ConvertToJson(MessagePackSerializer.Serialize(actual["rooms"]));
        Assert.True(JsonElement.DeepEquals(rooms, JsonDocument.Parse(packed).RootElement), $"{rooms}\n{packed}");
        Assert.Contains("\"hostId\"", packed);
        Assert.Contains("\"members\":[{\"id\"", packed);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(256)]
    [InlineData(70_000)]
    public async Task Payload_ArrivesByteForByte(int size)
    {
        (Client host, Client first, Client second) = await this.RoomOfThreeAsync();
        byte[] payload = [.. Enumerable.Range(0, size).Select(i => (byte)((i * 31) + (i / 256)))];

        await first.Hub.InvokeAsync("SendToHost", payload);
        await host.Hub.InvokeAsync("Broadcast", payload);

        (_, byte[] toHost) = await host.FromClient.Reader.ReadAsync().AsTask().WaitAsync(Wait);
        Assert.Equal(payload, toHost);
        Assert.Equal(payload, await second.FromHost.Reader.ReadAsync().AsTask().WaitAsync(Wait));
    }

    /// <summary>Предел — на весь кадр: байт сверху рвёт соединение отправителя. Клиент считает так же.</summary>
    [Theory]
    [InlineData(0, true)]
    [InlineData(1, false)]
    public async Task Broadcast_FrameLimit(int extra, bool passes)
    {
        (Client host, _, Client second) = await this.RoomOfThreeAsync();
        // обёртка кадра Broadcast без ответа — 24 байта (см. FRAME_OVERHEAD в test_signalr_client.gd)
        await host.Hub.SendAsync("Broadcast", new byte[(256 * 1024) - 24 + extra]);

        if (passes)
        {
            byte[] received = await second.FromHost.Reader.ReadAsync().AsTask().WaitAsync(Wait);
            Assert.Equal((256 * 1024) - 24, received.Length);
        }
        else
        {
            await second.HostLeft.Reader.ReadAsync().AsTask().WaitAsync(Wait);
        }
    }

    [Fact]
    public async Task Payload_WrongType_RejectedConnectionLives()
    {
        (Client host, Client first, _) = await this.RoomOfThreeAsync();

        await Assert.ThrowsAsync<HubException>(() => first.Hub.InvokeAsync("SendToHost", 5));
        await Assert.ThrowsAsync<HubException>(() => first.Hub.InvokeAsync("SendToHost", new[] { "a" }));

        await first.Hub.InvokeAsync("SendToHost", Command);
        (_, byte[] payload) = await host.FromClient.Reader.ReadAsync().AsTask().WaitAsync(Wait);
        Assert.Equal(Command, payload);
    }

    [Fact]
    public void MessagePack_TreatsClientsAsUntrusted()
    {
        MessagePackSerializerOptions options = this.factory.Services
            .GetRequiredService<IOptions<MessagePackHubProtocolOptions>>().Value.SerializerOptions;

        Assert.Same(MessagePackSecurity.UntrustedData, options.Security);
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
    private async Task<Client> ConnectAsync(string? name, bool json = false)
    {
        IHubConnectionBuilder builder = new HubConnectionBuilder()
            .WithUrl(new Uri(this.factory.Server.BaseAddress, "game"), options =>
            {
                options.Transports = HttpTransportType.LongPolling;
                options.HttpMessageHandlerFactory = _ => this.factory.Server.CreateHandler();
            });
        if (!json)
        {
            builder.AddMessagePackProtocol();
        }

        HubConnection hub = builder.Build();
        this.connections.Add(hub);

        var client = new Client(hub);
        hub.On<string, byte[]>("FromClient", (sender, payload) => client.FromClient.Writer.TryWrite((sender, payload)));
        hub.On<byte[]>("FromHost", payload => client.FromHost.Writer.TryWrite(payload));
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

        public Channel<(string, byte[])> FromClient { get; } = Channel.CreateUnbounded<(string, byte[])>();

        public Channel<byte[]> FromHost { get; } = Channel.CreateUnbounded<byte[]>();

        public Channel<string> MemberLeft { get; } = Channel.CreateUnbounded<string>();

        public Channel<bool> HostLeft { get; } = Channel.CreateUnbounded<bool>();
    }
}
