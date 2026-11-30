# Релиз: сборки Windows, веб и macOS -> архивы -> сверка состава -> (только с -Publish) GitHub.
# Подготовка:  pwsh tools/release.ps1 -Version 1.4.0
# Публикация:  pwsh tools/release.ps1 -Version 1.4.0 -Notes <файл.md> -Publish   (архивы берутся готовые, если собраны из того же коммита)
# Exit 1 при любой ошибке. Архивы: build/release/<версия>/
param(
	[Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
	[string]$Notes = '',
	[switch]$Publish
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$build = Join-Path $root 'build'
$out = Join-Path $build "release/$Version"
$repo = 'tdav/expansion'
$tag = "v$Version"
Push-Location $root
try {
	if ((& git branch --show-current) -ne 'master') { throw 'релиз собирается из master' }
	# *.user пишет Visual Studio, в сборку они не входят
	$dirty = & git status --porcelain -- . ':(exclude)*.user'
	if ($dirty) { throw "есть незакоммиченное:`n$($dirty -join "`n")" }
	& git fetch -q origin master
	if ($LASTEXITCODE -ne 0) { throw 'не удалось обновить origin/master' }
	$sha = & git rev-parse HEAD
	if ($sha -ne (& git rev-parse origin/master)) { throw 'master и origin/master различаются: сначала пуш' }
	& git ls-remote --exit-code origin "refs/tags/$tag" | Out-Null
	if ($LASTEXITCODE -eq 0) { throw "тег $tag уже есть" }
	if ($LASTEXITCODE -ne 2) { throw 'не удалось проверить теги на GitHub' }
	if ($Publish -and -not ($Notes -and (Test-Path -LiteralPath $Notes -PathType Leaf))) { throw '-Publish требует -Notes <файл с описанием>' }

	$files = 'Expansion-win-x64.zip', 'Expansion-web.zip', 'Expansion-macOS.zip', 'MapGen-macOS.zip', 'Expansion.Server-osx-arm64.tar.gz'
	$stampFile = Join-Path $out 'commit.txt'
	$ready = (Test-Path -LiteralPath $stampFile) -and ((Get-Content -LiteralPath $stampFile -Raw).Trim() -eq $sha)
	if (-not $ready) {
		$busy = Get-Process -Name 'Expansion', 'MapGen', 'Expansion.Server', 'Godot_v4*' -ErrorAction SilentlyContinue
		if ($busy) { throw "закройте программы: $(($busy | ForEach-Object { "$($_.Name) (PID $($_.Id))" }) -join ', ')" }
		if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force }
		New-Item -ItemType Directory -Force $out | Out-Null
		foreach ($name in 'build_all', 'build_web', 'build_macos') {
			# встроенная подпись macOS иногда не открывает свой временный файл — одна повторная попытка
			$tries = if ($name -eq 'build_macos') { 2 } else { 1 }
			for ($try = 1; $try -le $tries; $try++) {
				Write-Host "сборка: $name (попытка $try)"
				& pwsh -NoProfile -File (Join-Path $PSScriptRoot "$name.ps1") *> (Join-Path $out "$name.log")
				$code = $LASTEXITCODE
				if ($code -eq 0) { break }
			}
			if ($code -ne 0) {
				Get-Content -LiteralPath (Join-Path $out "$name.log") -Tail 15 | Write-Host
				throw "$name не удалась"
			}
		}
		if ((& git rev-parse HEAD) -ne $sha) { throw 'во время сборки сменился коммит — соберите заново' }
		$changed = & git status --porcelain -- . ':(exclude)*.user'
		if ($changed) { throw "во время сборки изменились файлы — соберите заново:`n$($changed -join "`n")" }
		Compress-Archive -Path (@('Expansion.exe', 'MapGen.exe', 'Expansion.Server.exe', 'wwwroot') | ForEach-Object { Join-Path $build $_ }) -DestinationPath (Join-Path $out $files[0])
		Compress-Archive -Path (Join-Path $build 'wwwroot') -DestinationPath (Join-Path $out $files[1])
		foreach ($name in $files[2..4]) { Copy-Item -LiteralPath (Join-Path $build "macos/$name") -Destination $out }
	}

	# состав: пустой или неполный архив не должен дойти до GitHub
	Add-Type -AssemblyName System.IO.Compression.FileSystem
	$expect = @{
		$files[0] = 'Expansion.exe', 'MapGen.exe', 'Expansion.Server.exe', 'wwwroot/index.html', 'wwwroot/index.wasm', 'wwwroot/index.wasm.br', 'wwwroot/index.pck'
		$files[1] = 'wwwroot/index.html', 'wwwroot/index.js', 'wwwroot/index.wasm', 'wwwroot/index.wasm.br', 'wwwroot/index.wasm.gz', 'wwwroot/index.pck'
	}
	foreach ($name in $files) {
		$path = Join-Path $out $name
		if (-not (Test-Path -LiteralPath $path) -or (Get-Item -LiteralPath $path).Length -lt 1MB) { throw "нет или пуст: $name" }
		if ($expect.ContainsKey($name)) {
			$zip = [System.IO.Compression.ZipFile]::OpenRead($path)
			try { $entries = @($zip.Entries | Where-Object Length -GT 0 | ForEach-Object { $_.FullName.Replace('\', '/') }) } finally { $zip.Dispose() }
			$missing = $expect[$name] | Where-Object { $_ -notin $entries }
			if ($missing) { throw "в $name нет: $($missing -join ', ')" }
		}
		Write-Host ('  {0,-36} {1,7:N1} МБ' -f $name, ((Get-Item -LiteralPath $path).Length / 1MB))
	}
	Set-Content -LiteralPath $stampFile -Value $sha -Encoding utf8
	Write-Host "`nГОТОВО К ВЫПУСКУ: $tag из $($sha.Substring(0, 7)), архивы в $out"
	if (-not $Publish) {
		Write-Host "Опубликовать: pwsh tools/release.ps1 -Version $Version -Notes <файл.md> -Publish"
		exit 0
	}

	$assets = $files | ForEach-Object { Join-Path $out $_ }
	& gh release create $tag --repo $repo --target $sha --title "Expansion $Version" --notes-file $Notes @assets
	if ($LASTEXITCODE -ne 0) { throw 'gh release create не удалась — проверьте черновики на GitHub' }
	$info = & gh release view $tag --repo $repo --json assets,isDraft | ConvertFrom-Json
	foreach ($name in $files) {
		$asset = $info.assets | Where-Object name -EQ $name
		if (-not $asset -or $asset.size -ne (Get-Item -LiteralPath (Join-Path $out $name)).Length) { throw "на GitHub нет или другой размер: $name" }
	}
	if ($info.isDraft -or ((& git ls-remote origin "refs/tags/$tag") -notmatch "^$sha")) { throw "релиз — черновик или тег $tag указывает не на $sha" }
	Write-Host "ОПУБЛИКОВАНО: https://github.com/$repo/releases/tag/$tag"
	exit 0
}
catch { Write-Host "ОШИБКА: $($_.Exception.Message)"; exit 1 }
finally { Pop-Location }
