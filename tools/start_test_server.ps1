# Собирает и запускает тестовый экземпляр Expansion.Server.
# Результат (одна строка) пишется в -ResultFile и на экран:
#   OK <pid> <порт>      — сервер слушает порт
#   ERROR <что случилось>
# Файл вместо вывода нужен тестам: сервер наследует каналы вывода, и ожидающий их вызов завис бы.
param(
	[int]$Port = 0,             # 0 — взять свободный
	[switch]$NoBeacon,
	[int]$ParentPid = 0,        # сервер завершится вместе с этим процессом
	[string]$ResultFile = ''
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
$out = Join-Path $build 'test_server'
$process = $null

try {
	New-Item -ItemType Directory -Force $out | Out-Null
	if (-not (Test-Path (Join-Path $build '.gdignore'))) { New-Item -ItemType File (Join-Path $build '.gdignore') | Out-Null }

	# запуск из server/: global.json ищется от текущей папки и фиксирует SDK 10
	Push-Location (Join-Path $root 'server')
	try {
		$buildLog = & dotnet build Expansion.Server -o $out --nologo 2>&1 | Out-String
		if ($LASTEXITCODE -ne 0) {
			Set-Content -LiteralPath (Join-Path $build 'test_server_build.log') -Value $buildLog -Encoding utf8
			throw 'сервер не собрался, см. build/test_server_build.log'
		}
	} finally { Pop-Location }

	if ($Port -eq 0) {
		$probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Any, 0)
		$probe.Start()
		$Port = $probe.LocalEndpoint.Port
		$probe.Stop()
	}

	$serverArgs = @("`"$(Join-Path $out 'Expansion.Server.dll')`"", '--port', $Port)
	if ($NoBeacon) { $serverArgs += '--no-beacon' }
	if ($ParentPid -gt 0) { $serverArgs += @('--parent-pid', $ParentPid) }

	$log = Join-Path $build "test_server_$Port.log"
	$process = Start-Process dotnet -ArgumentList $serverArgs -PassThru -NoNewWindow `
		-RedirectStandardOutput $log -RedirectStandardError "$log.err"

	$deadline = (Get-Date).AddSeconds(30)
	while ($true) {
		if ($process.HasExited) { throw "сервер завершился при запуске, см. $log и $log.err" }
		# строка о запуске печатается после того, как порт занят именно этим процессом
		if ((Get-Content -LiteralPath $log -Raw -Encoding utf8 -ErrorAction SilentlyContinue) -match "порт $Port") { break }
		if ((Get-Date) -gt $deadline) { throw "сервер не открыл порт $Port за 30 с, см. $log" }
		Start-Sleep -Milliseconds 200
	}
	$result = "OK $($process.Id) $Port"
} catch {
	if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id -Force }
	$result = "ERROR $($_.Exception.Message)"
}

if ($ResultFile) {
	# сначала временный файл, чтобы читатель не увидел половину строки
	Set-Content -LiteralPath "$ResultFile.tmp" -Value $result -Encoding utf8
	Move-Item -LiteralPath "$ResultFile.tmp" -Destination $ResultFile -Force
}
Write-Host $result
if ($result -like 'ERROR*') { exit 1 }
exit 0
