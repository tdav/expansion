# W2-E → W3-A / W4-D: передаточная заметка

Ветка `x-/w2e-visual-c31450`, коммит 7ee494f. В master не слито. run_checks exit 0; PERF 3000 точек — 120 FPS (vsync).

## Использование views
- `Background.new()` — CanvasLayer (-10); камера пишет свою позицию в `background.scroll`.
- Порядок в мире: LaneView → FleetLayer → StarView'ы. `Palette.new(colorblind)`.
- `FleetLayer.bind(sim)`; `fleet_layer.palette` задать до bind; `refresh()` вызывать каждый кадр после `sim.step`.
- `LaneView` перерисовывается только при bind/highlight_path/clear_highlight.
- `StarView.refresh()` вызывать при изменении звезды (число кораблей — каждый кадр или при смене целого). `flash(color)` — 0.3 с.
- Скин локального игрока: `star_view.skin = &"hex"` (при смене владельца звезды выставлять заново/сбрасывать на `&"default"`).
- Радиусы звёзд для клика: `StarView.RADII[star.size]` (26/34/43/54 px).
- Стенд: `scenes/dev/VisualTestbed.tscn`, аргументы после `--`: `--colorblind`, `--perf`.

## Для координатора
- Пороги скинов (0/10/25/45/70 ★) лежат в `scripts/core/skins.gd`.
- Godot импортирует `docs/shots/*.png` (появляются `.png.import`); можно добавить `docs/.gdignore`.
- Живой редактор с MCP не открывался: в editor_settings-4.7.tres нет `godot_ai/auto_configure_clients = false`.
