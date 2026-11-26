# W2-C → W4-B и координатор: передаточная заметка

Ветка `refs/heads/x-/w2c-server-f13b0d`. run_checks exit 0 (30/30), `dotnet test server` 7/7. В master не слито.

## Хаб `ws://host:5080/game`
JoinLobby(name, protocolVersion=1) -> {playerId, rooms[]}; CreateRoom(roomName) -> RoomInfo; JoinRoom(roomId) -> RoomInfo;
LeaveRoom(); SendToHost(payload); Broadcast(payload) (только хост).
Клиенту: RoomUpdated(RoomInfo), FromClient(senderId, payload), FromHost(payload), MemberLeft(playerId), HostLeft().
RoomInfo {id, name, hostId, members:[{id,name}]}; playerId = id соединения (после переподключения новый).

## Что учесть W4-B
- `Broadcast` идёт ВСЕЙ комнате, включая хоста: хост должен игнорировать свой `FromHost`.
- Максимум 4 участника-человека в комнате; имя ≤ 24 символов; payload ≤ 256 КБ (с экранированием).
- Сервер про ИИ-слоты не знает: людей он пускает до 4 независимо от слотов хоста.
- Список комнат не рассылается: обновлять повторным JoinLobby.
- RoomUpdated получают участники при входе/выходе; создателю после CreateRoom — только результат вызова.
- `SignalRClient` — узел: add_child, затем connect_to. Об ошибке/разрыве — сигнал `disconnected(reason)` (русский текст).
  `completion.error` — уже чистый текст HubException. Числа из JSON — float. В аргументы целые передавать как int.
- `close()` добавлен сверх контракта; invoke без соединения возвращает -1.
- `LanDiscovery.server_found` приходит каждую секунду — дедуплицировать по address:port и убирать пропавшие.
  `start_listening` вернёт ошибку, если порт 47800 занят вторым экземпляром игры: оставить ручной ввод.
- Тестовый сервер: `tools/start_test_server.ps1 -ParentPid .. -ResultFile ..` (пример в tests/integration/test_signalr_client.gd).
- run_checks стал дольше примерно на 55 с (тест пинга ждёт 35 с); нужен pwsh и .NET SDK 10.
