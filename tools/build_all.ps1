# Сборка трёх программ в build/: Expansion.Server.exe, Expansion.exe, MapGen.exe — и проверка запуска.
# Запуск: pwsh tools/build_all.ps1    Exit 1 при любой ошибке. Лог: build/build_all.log
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$godot = $env:GODOT
if (-not $godot) { $godot = 'D:\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' }
if (-not (Test-Path -LiteralPath $godot)) { throw "Godot не найден: $godot (задайте переменную окружения GODOT)" }

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
New-Item -ItemType Directory -Force $build | Out-Null
if (-not (Test-Path (Join-Path $build '.gdignore'))) { New-Item -ItemType File (Join-Path $build '.gdignore') | Out-Null }
$log = Join-Path $build 'build_all.log'
Set-Content -LiteralPath $log -Value '' -Encoding utf8
$errorPattern = '(?m)SCRIPT ERROR|Parse Error|Failed to load|^ERROR:'

# --- 1. Сервер (из server/, чтобы подхватился global.json с SDK 10) ---
Write-Host 'сборка: сервер'
Push-Location (Join-Path $root 'server')
try {
	$output = (& dotnet publish Expansion.Server/Expansion.Server.csproj -p:PublishProfile=win-x64 -c Release 2>&1 | Out-String)
	$code = $LASTEXITCODE
} finally { Pop-Location }
Add-Content -LiteralPath $log -Value "=== publish (exit $code)`n$output" -Encoding utf8
if ($code -ne 0) { Write-Host $output; throw 'dotnet publish не удался' }

# Сервер: за 10 с печатает адрес и не падает; гасим только свой PID.
# Порт не 5080, чтобы не мешать запущенному серверу; --parent-pid страхует от зависшего процесса.
$serverOut = Join-Path $build 'check_server.log'
$serverErr = Join-Path $build 'check_server.err.log'
$server = Start-Process -FilePath (Join-Path $build 'Expansion.Server.exe') -PassThru -WindowStyle Hidden `
	-ArgumentList '--port', '5093', '--no-beacon', '--parent-pid', "$PID" `
	-RedirectStandardOutput $serverOut -RedirectStandardError $serverErr
try {
	$exitedEarly = $server.WaitForExit(10000)
} finally {
	if (-not $server.HasExited) { Stop-Process -Id $server.Id -Force; $server.WaitForExit() }
}
$text = "$(Get-Content -LiteralPath $serverOut -Raw -Encoding utf8)`n$(Get-Content -LiteralPath $serverErr -Raw -Encoding utf8)"
Add-Content -LiteralPath $log -Value "=== server`n$text" -Encoding utf8
if ($exitedEarly -or $text -notmatch '\d+\.\d+\.\d+\.\d+:5093' -or $text -match 'fail:|crit:|Unhandled exception') {
	Write-Host $text; throw 'сервер не прошёл проверку запуска'
}
Write-Host 'ok    сервер'

# --- 2. Игра и MapGen ---
$templates = Join-Path $env:APPDATA 'Godot\export_templates\4.7.2.stable\windows_release_x86_64.exe'
if (-not (Test-Path -LiteralPath $templates)) {
	throw "Нет шаблонов экспорта Godot 4.7.2 ($templates). Скачайте с godotengine.org архив export templates для 4.7.2 standard и установите: Editor -> Manage Export Templates -> Install from File."
}

# Первый импорт чистой копии падает в Godot 4.7.2, поэтому прогреваем кеш без проверки.
if (-not (Test-Path (Join-Path $root '.godot'))) { & $godot --headless --path $root --import 2>&1 | Out-Null }
$output = (& $godot --headless --path $root --import 2>&1 | Out-String)
Add-Content -LiteralPath $log -Value "=== import (exit $LASTEXITCODE)`n$output" -Encoding utf8
if ($LASTEXITCODE -ne 0) { Write-Host $output; throw 'импорт не удался' }

# Скрипт проверки содержимого сборки: запускается консольным Godot поверх встроенного в exe pck.
$packCheck = Join-Path $build 'pack_check.gd'
Set-Content -LiteralPath $packCheck -Encoding utf8 -Value @'
extends SceneTree


func _initialize() -> void:
	var main: String = ProjectSettings.get_setting_with_override("application/run/main_scene")
	var duel: Dictionary = LevelIO.load_file("res://data/levels/test/duel.json")
	var tutorial: Dictionary = LevelIO.load_file("res://data/tutorial/level.json")
	var params := MapGen.Params.new()
	params.seed = 1
	var random: LevelData = MapGen.generate(params)
	var campaign := 0
	if DirAccess.dir_exists_absolute("res://data/levels/campaign"):
		for file: String in DirAccess.get_files_at("res://data/levels/campaign"):
			if file.get_extension() == "json" and LevelIO.load_file("res://data/levels/campaign".path_join(file))["ok"]:
				campaign += 1
	var leaked: PackedStringArray = []
	for dir: String in ["docs", "mydocs", "tests", "tools", "server", "addons/gut", "addons/godot_ai", "addons/godot_omni"]:
		if DirAccess.dir_exists_absolute("res://" + dir):
			leaked.append(dir)
	print("PACK main=%s duel=%s tutorial=%s random_stars=%d campaign=%d leaked=%s" % [
		main, duel["ok"], tutorial["ok"], random.stars.size(), campaign, ",".join(leaked)])
	var good: bool = duel["ok"] and tutorial["ok"] and random.stars.size() > 0 and campaign == 30 and leaked.is_empty()
	print("PACK OK" if good else "PACK FAIL")
	quit(0 if good else 1)
'@

$programs = @(
	@{ Preset = 'Expansion (Windows)'; Exe = 'Expansion.exe'; Scene = 'res://scenes/main/Main.tscn' }
	@{ Preset = 'MapGen (Windows)'; Exe = 'MapGen.exe'; Scene = 'res://scenes/mapgen/MapGen.tscn' }
)
foreach ($program in $programs) {
	$exe = Join-Path $build $program.Exe
	Remove-Item -LiteralPath $exe -ErrorAction SilentlyContinue
	Write-Host "сборка: $($program.Exe)"
	$output = (& $godot --headless --path $root --export-release $program.Preset $exe 2>&1 | Out-String)
	$code = $LASTEXITCODE
	Add-Content -LiteralPath $log -Value "=== export $($program.Exe) (exit $code)`n$output" -Encoding utf8
	if ($code -ne 0 -or $output -match $errorPattern -or -not (Test-Path -LiteralPath $exe)) {
		Write-Host $output; throw "экспорт $($program.Exe) не удался"
	}

	Push-Location $build
	try {
		$output = (& $godot --headless --main-pack $exe --quit-after 600 -s $packCheck 2>&1 | Out-String)
		$code = $LASTEXITCODE
	} finally { Pop-Location }
	Add-Content -LiteralPath $log -Value "=== pack $($program.Exe) (exit $code)`n$output" -Encoding utf8
	if ($code -ne 0 -or $output -match $errorPattern -or $output -notmatch 'PACK OK' -or $output -notmatch "main=$($program.Scene) ") {
		Write-Host $output; throw "содержимое $($program.Exe) не прошло проверку"
	}
	Write-Host ($output -split "`n" | Where-Object { $_ -match '^PACK main' })

	# Запуск с окном: 600 кадров при 60 к/с = 10 с.
	$runLog = Join-Path $build "check_$($program.Exe).log"
	Remove-Item -LiteralPath $runLog -ErrorAction SilentlyContinue
	$timer = [System.Diagnostics.Stopwatch]::StartNew()
	$process = Start-Process -FilePath $exe -PassThru -ArgumentList '--max-fps', '60', '--quit-after', '600', '--log-file', "`"$runLog`""
	if (-not $process.WaitForExit(60000)) { Stop-Process -Id $process.Id -Force; throw "$($program.Exe) завис" }
	$seconds = $timer.Elapsed.TotalSeconds
	$text = Get-Content -LiteralPath $runLog -Raw -Encoding utf8
	Add-Content -LiteralPath $log -Value "=== run $($program.Exe) (exit $($process.ExitCode), $seconds с)`n$text" -Encoding utf8
	# Принудительный выход по --quit-after обрывает играющую музыку меню, и Godot пишет о ресурсах
	# «still in use at exit». Вторая допустимая пара ERROR — на машине нет активного устройства вывода
	# звука (наушники и мониторы отключены), и Godot уходит на фиктивный драйвер. Остальные ERROR — провал.
	$checked = $text -replace '(?m)^ERROR: \d+ resources still in use at exit.*$', ''
	if ($text -match 'All audio drivers failed') {
		$checked = $checked -replace '(?m)^ERROR: (WASAPI: init_output_device error|Condition "hr != \(\(HRESULT\)0x00000000\)" is true\. Returning: ERR_CANT_OPEN)\.?\r?\n\s+at: (init|audio_device_init) \(drivers/wasapi/.*$', ''
	}
	if ($process.ExitCode -ne 0 -or $seconds -lt 9 -or $checked -match $errorPattern) {
		Write-Host $text; throw "$($program.Exe): ошибка запуска (exit $($process.ExitCode), $([math]::Round($seconds, 1)) с)"
	}
	Write-Host "ok    $($program.Exe)"
}

Write-Host "`nСБОРКА ГОТОВА:"
foreach ($name in 'Expansion.exe', 'MapGen.exe', 'Expansion.Server.exe') {
	Write-Host ('  {0,-22} {1,7:N1} МБ' -f $name, ((Get-Item (Join-Path $build $name)).Length / 1MB))
}
exit 0
