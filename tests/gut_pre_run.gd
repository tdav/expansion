extends GutHookScript
## Тесты не пишут записи партий в настоящую user://match_logs, даже если у разработчика запись включена.


func run() -> void:
	SettingsService.match_log = false
	MatchLog.dir = "user://test_match_logs"
