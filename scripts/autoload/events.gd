extends Node
## Глобальные сигналы игры (автолоад Events).

@warning_ignore("unused_signal")
signal star_captured(star_id: int, old_owner: int, new_owner: int)
@warning_ignore("unused_signal")
signal fleet_sent(owner: int, count: int)
@warning_ignore("unused_signal")
signal game_over(winner_id: int)
@warning_ignore("unused_signal")
signal ui_click
@warning_ignore("unused_signal")
signal deny
