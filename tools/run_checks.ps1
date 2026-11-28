# Полная проверка проекта: импорт -> компиляция всех .gd -> GUT -> бот-прогоны битвы и «Завоевания».
# Exit 1, если любой шаг вернул не 0 или в логе есть ошибка скрипта
# (Godot часто завершается с кодом 0 даже после SCRIPT ERROR).
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$godot = $env:GODOT
if (-not $godot) { $godot = 'D:\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' }
if (-not (Test-Path -LiteralPath $godot)) {
	Write-Host "Godot не найден: $godot (задайте переменную окружения GODOT)"
	exit 1
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
New-Item -ItemType Directory -Force $build | Out-Null
# .gdignore: Godot не должен сканировать логи и сборки
if (-not (Test-Path (Join-Path $build '.gdignore'))) { New-Item -ItemType File (Join-Path $build '.gdignore') | Out-Null }
$log = Join-Path $build 'run_checks.log'
Set-Content -LiteralPath $log -Value '' -Encoding utf8

$errorPattern = 'SCRIPT ERROR|Parse Error|Failed to load'
$failed = [System.Collections.Generic.List[string]]::new()

# Все .gd вне addons/ и вне скрытых папок (.godot, .claude/worktrees)
$scripts = Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.gd' |
	ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') } |
	Where-Object { $_ -notmatch '^(addons|build)/' -and $_ -notmatch '(^|/)\.' } |
	Sort-Object

$steps = @(@{ Name = 'import'; Args = @('--import') })
$resPaths = @($scripts | ForEach-Object { "res://$_" })
# --quit-after в этих шагах страхует от зависания, если скрипт упал и не вызвал quit()
$steps += @{ Name = 'check_scripts'; Args = @('--quit-after', '600', '-s', 'tools/check_scripts.gd', '--') + $resPaths; Marker = 'CHECK OK' }
$steps += @{ Name = 'gut'; Args = @('-s', 'addons/gut/gut_cmdln.gd', '-gdir=res://tests', '-ginclude_subdirs', '-gexit') }
$steps += @{ Name = 'bot_run'; Args = @('--quit-after', '600', '-s', 'tools/bot_run.gd'); Marker = 'BOT RUN OK' }
$steps += @{ Name = 'conquest_bot'; Args = @('--quit-after', '600', '-s', 'tools/run_node.gd', '--', 'res://tools/conquest_bot.gd'); Marker = 'CONQUEST BOT OK' }

# Самый первый импорт чистой копии падает в Godot 4.7.2 (signal 11: шрифты GUT
# запрашиваются раньше, чем импортированы), поэтому прогреваем кеш без проверки.
if (-not (Test-Path (Join-Path $root '.godot'))) {
	Write-Host 'прогрев: первый импорт'
	& $godot --headless --path $root --import 2>&1 | Out-Null
}

foreach ($step in $steps) {
	$stepArgs = @('--headless', '--path', $root) + $step.Args
	$output = (& $godot @stepArgs 2>&1 | ForEach-Object { "$_" }) -join "`n"
	$code = $LASTEXITCODE
	Add-Content -LiteralPath $log -Value "=== $($step.Name) (exit $code)`n$output" -Encoding utf8

	$reason = $null
	if ($code -ne 0) { $reason = "exit $code" }
	elseif ($output -match $errorPattern) { $reason = 'ошибка в логе' }
	elseif ($step.Marker -and $output -notmatch $step.Marker) { $reason = "нет маркера '$($step.Marker)'" }

	if ($reason) {
		$failed.Add("$($step.Name): $reason")
		Write-Host "FAIL  $($step.Name): $reason"
		Write-Host $output
	} else {
		Write-Host "ok    $($step.Name)"
		if ($step.Name -ne 'import') {
			$output -split "`n" | Where-Object { $_ -match '^(Scripts|Tests|Passing Tests|Failing Tests|Asserts)\s|All tests passed|BOT RUN|CONQUEST BOT|CHECK OK' } | ForEach-Object { Write-Host "      $_" }
		}
	}
}

if ($failed.Count -gt 0) {
	Write-Host "`nПРОВЕРКА НЕ ПРОЙДЕНА ($($failed.Count)):"
	$failed | ForEach-Object { Write-Host "  - $_" }
	Write-Host "Лог: $log"
	exit 1
}
Write-Host "`nПРОВЕРКА ПРОЙДЕНА. Лог: $log"
exit 0
