# Сборка под macOS (Apple Silicon) из Windows в build/macos/: игра, MapGen, сервер — и проверка файлов.
# Запуск программ на Mac здесь проверить нельзя: проверяется только устройство бандлов и бинарников.
# Запуск: pwsh tools/build_macos.ps1    Exit 1 при любой ошибке. Лог: build/build_macos.log
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.IO.Compression.FileSystem

$godot = $env:GODOT
if (-not $godot) { $godot = 'D:\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' }
if (-not (Test-Path -LiteralPath $godot)) { throw "Godot не найден: $godot (задайте переменную окружения GODOT)" }
$template = Join-Path $env:APPDATA 'Godot\export_templates\4.7.2.stable\macos.zip'
if (-not (Test-Path -LiteralPath $template)) {
	throw "Нет шаблона экспорта macOS ($template). Возьмите templates/macos.zip из официального Godot_v4.7.2-stable_export_templates.tpz."
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
$mac = Join-Path $build 'macos'
New-Item -ItemType Directory -Force $mac | Out-Null
if (-not (Test-Path (Join-Path $build '.gdignore'))) { New-Item -ItemType File (Join-Path $build '.gdignore') | Out-Null }
$log = Join-Path $build 'build_macos.log'
Set-Content -LiteralPath $log -Value '' -Encoding utf8
$errorPattern = '(?m)SCRIPT ERROR|Parse Error|Failed to load|^ERROR:'

# Разбор Mach-O: для каждого среза — архитектура и наличие подписи (LC_CODE_SIGNATURE = 0x1D).
# Без подписи arm64-бинарник на Apple Silicon не запускается.
function Get-MachO([byte[]]$bytes) {
	function ReadBig([int]$at) { [System.Buffers.Binary.BinaryPrimitives]::ReverseEndianness([BitConverter]::ToUInt32($bytes, $at)) }
	$offsets = @(0)
	if ((ReadBig 0) -eq 0xCAFEBABEu) { $offsets = @(0..((ReadBig 4) - 1) | ForEach-Object { [int](ReadBig (16 + 20 * $_)) }) }
	foreach ($start in $offsets) {
		if ([BitConverter]::ToUInt32($bytes, $start) -ne 0xFEEDFACFu) { throw "не Mach-O 64 (смещение $start)" }
		$cpu = [BitConverter]::ToUInt32($bytes, $start + 4)
		$at = $start + 32
		$signed = $false
		for ($i = 0; $i -lt [BitConverter]::ToUInt32($bytes, $start + 16); $i++) {
			if ([BitConverter]::ToUInt32($bytes, $at) -eq 0x1D) { $signed = $true }
			$at += [BitConverter]::ToUInt32($bytes, $at + 4)
		}
		$arch = switch ($cpu) { 0x0100000Cu { 'arm64' } 0x01000007u { 'x86_64' } default { "cpu 0x{0:X8}" -f $cpu } }
		[pscustomobject]@{ Arch = $arch; Signed = $signed }
	}
}

# --- 1. Сервер: самодостаточный один файл, .NET на Mac не нужен. SDK 10 сам ставит ad-hoc подпись. ---
Write-Host 'сборка: сервер osx-arm64'
$serverDir = Join-Path $mac 'Expansion.Server-osx-arm64'
if (Test-Path -LiteralPath $serverDir) { Remove-Item -LiteralPath $serverDir -Recurse -Force }
Push-Location (Join-Path $root 'server')
try {
	$output = (& dotnet publish Expansion.Server/Expansion.Server.csproj -c Release -r osx-arm64 --self-contained true --disable-build-servers `
			-p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true `
			-p:DebugType=none -p:StaticWebAssetsEnabled=false -p:IsTransformWebConfigDisabled=true -o $serverDir 2>&1 | Out-String)
	$code = $LASTEXITCODE
} finally { Pop-Location }
Add-Content -LiteralPath $log -Value "=== publish (exit $code)`n$output" -Encoding utf8
if ($code -ne 0) { Write-Host $output; throw 'dotnet publish не удался' }
$slices = @(Get-MachO ([IO.File]::ReadAllBytes((Join-Path $serverDir 'Expansion.Server'))))
$summary = ($slices | ForEach-Object { "$($_.Arch) подпись=$($_.Signed)" }) -join ', '
Add-Content -LiteralPath $log -Value "=== server Mach-O: $summary" -Encoding utf8
if ($slices.Count -ne 1 -or $slices[0].Arch -ne 'arm64' -or -not $slices[0].Signed) { throw "сервер: ожидался подписанный arm64, получено: $summary" }

# tar.gz, а не zip: только так из Windows можно записать бит «исполняемый».
$tarPath = "$serverDir.tar.gz"
$gzip = [IO.Compression.GZipStream]::new([IO.File]::Create($tarPath), [IO.Compression.CompressionLevel]::Optimal)
$tar = [System.Formats.Tar.TarWriter]::new($gzip, [System.Formats.Tar.TarEntryFormat]::Pax)
try {
	foreach ($file in Get-ChildItem -LiteralPath $serverDir -File) {
		$entry = [System.Formats.Tar.PaxTarEntry]::new([System.Formats.Tar.TarEntryType]::RegularFile, "Expansion.Server-osx-arm64/$($file.Name)")
		$mode = if ($file.Name -eq 'Expansion.Server') { 493 } else { 420 } # 0755 и 0644
		$entry.Mode = [System.IO.UnixFileMode]$mode
		$entry.DataStream = $file.OpenRead()
		try { $tar.WriteEntry($entry) } finally { $entry.DataStream.Dispose() }
	}
} finally { $tar.Dispose(); $gzip.Dispose() }
Write-Host "ok    сервер ($summary)"

# --- 2. Игра и MapGen ---
if (-not (Test-Path (Join-Path $root '.godot'))) { & $godot --headless --path $root --import 2>&1 | Out-Null }
$output = (& $godot --headless --path $root --import 2>&1 | Out-String)
Add-Content -LiteralPath $log -Value "=== import (exit $LASTEXITCODE)`n$output" -Encoding utf8
if ($LASTEXITCODE -ne 0) { Write-Host $output; throw 'импорт не удался' }

# Проверка содержимого pck — та же, что у Windows-сборки: берём её текст из build_all.ps1, чтобы не было двух копий.
$source = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'build_all.ps1') -Raw -Encoding utf8
if ($source -notmatch "(?s)Set-Content -LiteralPath \`$packCheck[^\n]*@'\r?\n(.*?)\r?\n'@") { throw 'в build_all.ps1 не найден текст pack_check.gd' }
$packCheck = Join-Path $build 'pack_check_macos.gd'
Set-Content -LiteralPath $packCheck -Value $Matches[1] -Encoding utf8

$programs = @(
	@{ Preset = 'Expansion (macOS)'; Zip = 'Expansion-macOS.zip'; Name = 'Expansion'; Id = 'org.expansion.game'; Scene = 'res://scenes/main/Main.tscn' }
	@{ Preset = 'MapGen (macOS)'; Zip = 'MapGen-macOS.zip'; Name = 'MapGen'; Id = 'org.expansion.mapgen'; Scene = 'res://scenes/mapgen/MapGen.tscn' }
)
foreach ($program in $programs) {
	$zipPath = Join-Path $mac $program.Zip
	Remove-Item -LiteralPath $zipPath -ErrorAction SilentlyContinue
	Write-Host "сборка: $($program.Zip)"
	$output = (& $godot --headless --path $root --export-release $program.Preset $zipPath 2>&1 | Out-String)
	$code = $LASTEXITCODE
	Add-Content -LiteralPath $log -Value "=== export $($program.Zip) (exit $code)`n$output" -Encoding utf8
	if ($code -ne 0 -or $output -match $errorPattern -or -not (Test-Path -LiteralPath $zipPath)) {
		Write-Host $output; throw "экспорт $($program.Zip) не удался"
	}

	$zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
	try {
		$plistEntry = @($zip.Entries | Where-Object { $_.FullName -match '^[^/]+\.app/Contents/Info\.plist$' })
		if ($plistEntry.Count -ne 1) { throw "$($program.Zip): ожидался один Info.plist" }
		$app = $plistEntry[0].FullName.Split('/')[0]
		$reader = [IO.StreamReader]::new($plistEntry[0].Open())
		try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
		# XmlResolver = $null: DTD Apple из сети не загружается
		$xml = [xml]::new(); $xml.XmlResolver = $null; $xml.LoadXml($text)
		$plist = @{}
		$nodes = @($xml.plist.dict.ChildNodes)
		for ($i = 0; $i -lt $nodes.Count - 1; $i++) { if ($nodes[$i].Name -eq 'key') { $plist[$nodes[$i].InnerText] = $nodes[$i + 1].InnerText } }
		if ($plist['CFBundleIdentifier'] -ne $program.Id) { throw "$($program.Zip): CFBundleIdentifier = $($plist['CFBundleIdentifier'])" }
		# Имя в Finder и Dock берётся из имени бандла и InfoPlist.strings (config/name с учётом переопределений пресета)
		if ($app -ne "$($program.Name).app" -or $plist['CFBundleName'] -ne $program.Name) { throw "$($program.Zip): бандл $app, CFBundleName = $($plist['CFBundleName'])" }

		$exeName = $plist['CFBundleExecutable']
		$exe = $zip.GetEntry("$app/Contents/MacOS/$exeName")
		if (-not $exe) { throw "$($program.Zip): нет $app/Contents/MacOS/$exeName" }
		$unixMode = ($exe.ExternalAttributes -shr 16) -band 0xFFFF
		if (-not ($unixMode -band 64)) { throw "$($program.Zip): у бинарника нет бита «исполняемый»" }
		if (-not $zip.GetEntry("$app/Contents/_CodeSignature/CodeResources")) { throw "$($program.Zip): нет _CodeSignature" }
		if (-not $zip.GetEntry("$app/Contents/Resources/$($plist['CFBundleIconFile'])")) { throw "$($program.Zip): нет иконки" }

		$memory = [IO.MemoryStream]::new()
		$stream = $exe.Open()
		try { $stream.CopyTo($memory) } finally { $stream.Dispose() }
		$slices = @(Get-MachO $memory.ToArray())
		$summary = ($slices | ForEach-Object { "$($_.Arch) подпись=$($_.Signed)" }) -join ', '
		if ('arm64' -notin $slices.Arch -or ($slices | Where-Object { -not $_.Signed })) { throw "$($program.Zip): бинарник не годится: $summary" }

		$pck = @($zip.Entries | Where-Object { $_.FullName -like "$app/Contents/Resources/*.pck" })
		if ($pck.Count -ne 1) { throw "$($program.Zip): ожидался один .pck" }
		$pckPath = Join-Path $build "macos_check_$($program.Zip).pck"
		[IO.Compression.ZipFileExtensions]::ExtractToFile($pck[0], $pckPath, $true)
	} finally { $zip.Dispose() }
	$info = "$app, $exeName ($summary), права $([Convert]::ToString($unixMode, 8)), id $($program.Id), минимальная macOS: см. Info.plist в логе"
	Add-Content -LiteralPath $log -Value "=== bundle $($program.Zip)`n$info`n$text" -Encoding utf8

	Push-Location $build
	try {
		$output = (& $godot --headless --main-pack $pckPath --quit-after 600 -s $packCheck 2>&1 | Out-String)
		$code = $LASTEXITCODE
	} finally { Pop-Location }
	Remove-Item -LiteralPath $pckPath
	Add-Content -LiteralPath $log -Value "=== pack $($program.Zip) (exit $code)`n$output" -Encoding utf8
	if ($code -ne 0 -or $output -match $errorPattern -or $output -notmatch 'PACK OK' -or $output -notmatch "main=$($program.Scene) ") {
		Write-Host $output; throw "содержимое $($program.Zip) не прошло проверку"
	}
	Write-Host ($output -split "`n" | Where-Object { $_ -match '^PACK main' })
	Write-Host "ok    $($program.Zip): $info"
}

Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'README_macOS.txt') -Destination $mac

Write-Host "`nСБОРКА ГОТОВА (на Mac не запускалась):"
foreach ($path in (Join-Path $mac 'Expansion-macOS.zip'), (Join-Path $mac 'MapGen-macOS.zip'), $tarPath) {
	Write-Host ('  {0,-36} {1,7:N1} МБ' -f (Split-Path $path -Leaf), ((Get-Item $path).Length / 1MB))
}
exit 0
