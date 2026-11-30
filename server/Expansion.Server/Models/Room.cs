namespace Expansion.Server.Models
{
    /// <summary>Комната. Состав меняется только под <see cref="Lobby.Gate"/>.</summary>
    public sealed class Room(string id, string name, string hostId)
    {
        public string Id { get; } = id;

        public string HostId { get; } = hostId;

        public List<MemberInfo> Members { get; } = [];

        public RoomInfo ToInfo() => new(this.Id, name, this.HostId, [.. this.Members]);
    }

}
