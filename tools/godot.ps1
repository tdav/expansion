# Версия Godot проекта — одно место для всех скриптов tools/. Подключение: . (Join-Path $PSScriptRoot 'godot.ps1')
# Задаёт $GodotVersion, $godot (консольный Godot: переменная окружения GODOT или путь по умолчанию)
# и $GodotTemplates (папка шаблонов экспорта). Обновление Godot — правка $GodotVersion и project.godot.
$GodotVersion = '4.8'
$godot = $env:GODOT
if (-not $godot) { $godot = "D:\Downloads\Godot_v$GodotVersion-stable_win64.exe\Godot_v$GodotVersion-stable_win64_console.exe" }
if (-not (Test-Path -LiteralPath $godot)) { throw "Godot не найден: $godot (задайте переменную окружения GODOT)" }
# GODOT от прошлой версии иначе молча соберёт и проверит проект не тем движком
$actual = "$(& $godot --version)".Trim()
if (-not $actual.StartsWith("$GodotVersion.")) { throw "Нужен Godot $GodotVersion, а $godot — версии $actual (поправьте переменную окружения GODOT)" }
$GodotTemplates = Join-Path $env:APPDATA "Godot\export_templates\$GodotVersion.stable"
