# Веб-сборка игры в build/wwwroot/ — рядом с build/Expansion.Server.exe, который её и раздаёт.
# Запуск: pwsh tools/build_web.ps1    Exit 1 при любой ошибке. Лог: build/build_web.log
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$godot = $env:GODOT
if (-not $godot) { $godot = 'D:\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' }
if (-not (Test-Path -LiteralPath $godot)) { throw "Godot не найден: $godot (задайте переменную окружения GODOT)" }

$template = Join-Path $env:APPDATA 'Godot\export_templates\4.7.2.stable\web_nothreads_release.zip'
if (-not (Test-Path -LiteralPath $template)) {
	throw "Нет шаблона экспорта для веба ($template). Установите export templates Godot 4.7.2: Editor -> Manage Export Templates."
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
$web = Join-Path $build 'wwwroot'
New-Item -ItemType Directory -Force $build | Out-Null
if (-not (Test-Path (Join-Path $build '.gdignore'))) { New-Item -ItemType File (Join-Path $build '.gdignore') | Out-Null }
$log = Join-Path $build 'build_web.log'
Set-Content -LiteralPath $log -Value '' -Encoding utf8
$errorPattern = '(?m)SCRIPT ERROR|Parse Error|Failed to load|^ERROR:'

# старые файлы не должны пережить сборку: сервер раздаёт всё, что лежит в папке
if (Test-Path -LiteralPath $web) { Remove-Item -LiteralPath $web -Recurse -Force }
New-Item -ItemType Directory -Force $web | Out-Null

# Первый импорт чистой копии падает в Godot 4.7.2, поэтому прогреваем кеш без проверки.
if (-not (Test-Path (Join-Path $root '.godot'))) { & $godot --headless --path $root --import 2>&1 | Out-Null }
$output = (& $godot --headless --path $root --import 2>&1 | Out-String)
Add-Content -LiteralPath $log -Value "=== import (exit $LASTEXITCODE)`n$output" -Encoding utf8
if ($LASTEXITCODE -ne 0) { Write-Host $output; throw 'импорт не удался' }

Write-Host 'сборка: веб'
$output = (& $godot --headless --path $root --export-release 'Expansion (Web)' (Join-Path $web 'index.html') 2>&1 | Out-String)
$code = $LASTEXITCODE
Add-Content -LiteralPath $log -Value "=== export web (exit $code)`n$output" -Encoding utf8
if ($code -ne 0 -or $output -match $errorPattern) { Write-Host $output; throw 'экспорт веб-версии не удался' }

foreach ($name in 'index.html', 'index.js', 'index.wasm', 'index.pck', 'index.audio.worklet.js') {
	$file = Join-Path $web $name
	if (-not (Test-Path -LiteralPath $file) -or (Get-Item -LiteralPath $file).Length -eq 0) { throw "в сборке нет $name" }
}
# сборка с потоками в браузере по http://192.168.x.x не запустится: нет защищённого контекста
$page = Join-Path $web 'index.html'
$html = Get-Content -LiteralPath $page -Raw -Encoding utf8
if ($html -notmatch 'GODOT_THREADS_ENABLED = false') { throw 'веб-сборка собрана с потоками — нужен шаблон без потоков' }

# Страница с сервера в локальной сети (http://192.168.x.x) — не защищённый контекст. Сборке без потоков
# он не нужен, но шаблон Godot всё равно отказывается стартовать, а звук движка всегда грузит
# AudioWorklet, которого вне защищённого контекста нет. Поэтому: проверку «Secure Context» пропускаем,
# а addModule подменяем вечным ожиданием — звук идёт через ScriptProcessor (project.godot, *.web).
$anchor = "const missing = Engine.getMissingFeatures({`n`t`tthreads: GODOT_THREADS_ENABLED,`n`t});"
$html = $html -replace "`r`n", "`n"
if (-not $html.Contains($anchor)) { throw 'index.html: не найдена проверка возможностей браузера — изменился шаблон Godot' }
$html = $html.Replace($anchor, @'
// Expansion: игра работает и по HTTP из локальной сети (см. tools/build_web.ps1)
	if (!('audioWorklet' in BaseAudioContext.prototype)) {
		Object.defineProperty(BaseAudioContext.prototype, 'audioWorklet', {
			get: () => ({ addModule: () => new Promise(() => {}) }),
		});
	}
	const missing = Engine.getMissingFeatures({
		threads: GODOT_THREADS_ENABLED,
	}).filter((feature) => !feature.startsWith('Secure Context'));
'@.Replace("`r`n", "`n").TrimEnd())
[System.IO.File]::WriteAllText($page, $html, [System.Text.UTF8Encoding]::new($false))

$size = (Get-ChildItem -LiteralPath $web -File | Measure-Object Length -Sum).Sum / 1MB

# Готовые .br и .gz рядом с файлом: сервер отдаёт их вместо оригинала и сам ничего не сжимает. Пишутся после
# оригинала — сервер не возьмёт сжатый файл старше него.
Write-Host 'сжатие: br и gz (около минуты)'
$packed = 0L
foreach ($file in Get-ChildItem -LiteralPath $web -File | Where-Object Extension -In '.wasm', '.pck', '.js', '.html') {
	$sizes = @{}
	foreach ($suffix in '.br', '.gz') {
		$target = $file.FullName + $suffix
		$source = [System.IO.File]::OpenRead($file.FullName)
		$output = [System.IO.File]::Create($target)
		$level = [System.IO.Compression.CompressionLevel]::SmallestSize
		$stream = if ($suffix -eq '.br') { [System.IO.Compression.BrotliStream]::new($output, $level) }
			else { [System.IO.Compression.GZipStream]::new($output, $level) }
		try { $source.CopyTo($stream) } finally { $stream.Dispose(); $output.Dispose(); $source.Dispose() }
		$sizes[$suffix] = (Get-Item -LiteralPath $target).Length
		# не сжалось — раздаётся оригинал
		if ($sizes[$suffix] -ge $file.Length) { Remove-Item -LiteralPath $target } else { $packed += $sizes[$suffix] }
	}
	$line = '  {0,-32} {1,11:N0} -> br {2,11:N0}, gz {3,11:N0} байт' -f $file.Name, $file.Length, $sizes['.br'], $sizes['.gz']
	Add-Content -LiteralPath $log -Value $line -Encoding utf8
	Write-Host $line
}

Add-Content -LiteralPath $log -Value ("=== ok, {0:N1} МБ и сжатые копии {1:N1} МБ" -f $size, ($packed / 1MB)) -Encoding utf8
Write-Host ("`nВЕБ-СБОРКА ГОТОВА: {0}  ({1:N1} МБ и сжатые копии {2:N1} МБ)" -f $web, $size, ($packed / 1MB))
Write-Host 'Положите папку wwwroot рядом с Expansion.Server.exe и откройте http://<адрес сервера>:5080/'
exit 0
