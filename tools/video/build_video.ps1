# Сборка обучающего видео: озвучка -> запись сцен Godot -> склейка с музыкой и субтитрами.
#   pwsh tools/video/build_video.ps1                       всё заново
#   pwsh tools/video/build_video.ps1 -Only c03,c06         переделать только эти главы и склеить
#   pwsh tools/video/build_video.ps1 -Only none            только склейка из готовых глав
# Нужны venv и модель по tools/video/README.md. Результат: build/video/Expansion_Обучение.mp4 и .srt.
param([string[]]$Only)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$inv = [System.Globalization.CultureInfo]::InvariantCulture

$lead = 1.5   # с до начала речи, то же число в scenes/video_scene.gd
$tempo = 1.12 # темп речи
$fps = 15

$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$godot = $env:GODOT
if (-not $godot) { $godot = 'D:\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe' }
$ffmpeg = if ($env:FFMPEG) { $env:FFMPEG } else { 'D:/Install/FFMpeg/ffmpeg' }
$ffprobe = Join-Path (Split-Path $ffmpeg) 'ffprobe'
$python = Join-Path $PSScriptRoot '.venv/Scripts/python.exe'
foreach ($need in $godot, $python, (Join-Path $PSScriptRoot 'models/v5_6_ru.pt')) {
	if (-not (Test-Path -LiteralPath $need)) { throw "Не найдено: $need (см. tools/video/README.md)" }
}

$out = Join-Path $root 'build/video'
foreach ($dir in 'audio', 'avi', 'parts', 'logs', 'frames') { New-Item -ItemType Directory -Force (Join-Path $out $dir) | Out-Null }
# чтобы Godot не импортировал venv, модель и результаты сборки
foreach ($dir in (Join-Path $root 'build'), (Join-Path $PSScriptRoot '.venv'), (Join-Path $PSScriptRoot 'models')) {
	$flag = Join-Path $dir '.gdignore'
	if (-not (Test-Path -LiteralPath $flag)) { New-Item -ItemType File $flag | Out-Null }
}

$ids = Get-ChildItem (Join-Path $PSScriptRoot 'scenes') -Filter 'c??.gd' | Sort-Object Name | ForEach-Object BaseName
# через `pwsh <скрипт> -Only c03,c06` список приходит одной строкой
if ($Only) { $Only = @($Only -split ',') }
$unknown = $Only | Where-Object { $_ -ne 'none' -and $ids -notcontains $_ }
if ($unknown) { throw "нет таких глав: $($unknown -join ', ')" }
$todo = if ($Only) { $ids | Where-Object { $Only -contains $_ } } else { $ids }

if ($todo) {
	# первый импорт чистой копии падает в Godot 4.7.2, поэтому прогреваем кеш без проверки
	if (-not (Test-Path (Join-Path $root '.godot'))) { & $godot --headless --path $root --import 2>&1 | Out-Null }
	$import = (& $godot --headless --path $root --import 2>&1 | Out-String)
	Set-Content -LiteralPath (Join-Path $out 'logs/import.log') -Value $import -Encoding utf8
	if ($LASTEXITCODE -ne 0) { Write-Host $import; throw 'импорт не удался' }
}

# Movie Maker берёт размер кадра только из настроек проекта: на время записи кладём override.cfg
$override = Join-Path $root 'override.cfg'
$marker = '; временный файл build_video.ps1'
# свой файл мог остаться после прерванной сборки, чужой не трогаем
if ((Test-Path -LiteralPath $override) -and (Get-Content -LiteralPath $override -TotalCount 1) -ne $marker) {
	throw "уже есть $override — уберите его и повторите"
}
try {
if ($todo) {
	Set-Content -LiteralPath $override -Encoding utf8NoBOM -Value "$marker`n[display]`n`nwindow/size/viewport_width=1920`nwindow/size/viewport_height=1080"
}
foreach ($id in $todo) {
	$text = Join-Path $PSScriptRoot "script/$id.txt"
	$wav = Join-Path $out "audio/$id.wav"
	$voiced = Test-Path -LiteralPath $text
	if ($voiced) {
		& $python -I (Join-Path $PSScriptRoot 'tts.py') --text-file $text --tempo $tempo.ToString($inv) --out $wav `
			--timings (Join-Path $out "audio/$id.json")
		if ($LASTEXITCODE -ne 0) { throw "озвучка $id не удалась" }
	}

	$avi = Join-Path $out "avi/$id.avi"
	$log = Join-Path $out "logs/$id.log"
	Remove-Item -LiteralPath $avi, $log -ErrorAction SilentlyContinue
	Write-Host "запись сцены $id"
	$process = Start-Process -FilePath $godot -PassThru -WindowStyle Minimized -RedirectStandardOutput $log `
		-RedirectStandardError "$log.err" -ArgumentList '--path', "`"$root`"", '--fixed-fps', "$fps", '--write-movie', "`"$avi`"", '-s', 'tools/run_node.gd', '--', "res://tools/video/scenes/$id.gd"
	if (-not $process.WaitForExit(900000)) { Stop-Process -Id $process.Id -Force; throw "$id завис" }
	$output = "$(Get-Content -LiteralPath $log -Raw -Encoding utf8)`n$(Get-Content -LiteralPath "$log.err" -Raw -Encoding utf8)"
	# принудительный выход обрывает музыку, и Godot пишет о ресурсах «still in use at exit»
	$checked = $output -replace '(?m)^ERROR: \d+ resources still in use at exit.*$', ''
	if ($checked -match '(?m)SCRIPT ERROR|Parse Error|^ERROR:' -or -not (Test-Path -LiteralPath $avi)) {
		Write-Host $output; throw "сцена $id записана с ошибками"
	}
	$output -split "`n" | Where-Object { $_ -match '^VIDEO ' } | ForEach-Object { Write-Host "  $($_.Trim())" }

	$frames = [int](& $ffprobe -v error -select_streams v:0 -count_packets -show_entries stream=nb_read_packets -of csv=p=0 $avi)
	$seconds = $frames / $fps
	if ($voiced) {
		$voice = (Get-Content -LiteralPath (Join-Path $out "audio/$id.json") -Raw -Encoding utf8 | ConvertFrom-Json).duration
		if ($seconds -lt $lead + $voice) { throw "${id}: видео $seconds с короче речи $($lead + $voice) с" }
		$audio = '-i', $wav, '-filter_complex', "[1:a]adelay=$([int]($lead * 1000)):all=1,apad[a]"
	} else {
		$audio = '-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo', '-filter_complex', '[1:a]anull[a]'
	}
	& $ffmpeg -hide_banner -loglevel error -y -i $avi @audio -map '0:v' -map '[a]' -t $seconds.ToString($inv) `
		-c:v libx264 -preset medium -crf 20 -pix_fmt yuv420p -c:a pcm_s16le -ar 48000 -ac 2 (Join-Path $out "parts/$id.mkv")
	if ($LASTEXITCODE -ne 0) { throw "кодирование $id не удалось" }
}

} finally {
	if ($todo) { Remove-Item -LiteralPath $override -ErrorAction SilentlyContinue }
}

# --- Склейка: список глав, субтитры, метки глав, музыка ---
$name = 'Expansion_Обучение'
$list = @()
$srt = [System.Collections.Generic.List[string]]::new()
$meta = [System.Collections.Generic.List[string]]::new()
$meta.Add(';FFMETADATA1')
$sheet = @()
$offset = 0.0
$number = 0
Write-Host "`nГлавы:"
foreach ($id in $ids) {
	$part = Join-Path $out "parts/$id.mkv"
	if (-not (Test-Path -LiteralPath $part)) { throw "нет $part — соберите главу $id" }
	$length = [double]::Parse((& $ffprobe -v error -show_entries format=duration -of csv=p=0 $part), $inv)
	$list += "file '$($part.Replace('\', '/'))'"

	$source = Get-Content -LiteralPath (Join-Path $PSScriptRoot "scenes/$id.gd") -Raw -Encoding utf8
	$title = [regex]::Match($source, 'heading = "([^"]*)"').Groups[1].Value
	if (-not $title) { $title = if ($id -eq $ids[0]) { 'Начало' } else { 'Титры' } }
	$meta.Add("[CHAPTER]`nTIMEBASE=1/1000`nSTART=$([long]($offset * 1000))`nEND=$([long](($offset + $length) * 1000))`ntitle=$title")
	Write-Host ('  {0}  {1}' -f [TimeSpan]::FromSeconds($offset).ToString('mm\:ss'), $title)

	$timings = Join-Path $out "audio/$id.json"
	if (Test-Path -LiteralPath (Join-Path $PSScriptRoot "script/$id.txt")) {
		foreach ($sentence in (Get-Content -LiteralPath $timings -Raw -Encoding utf8 | ConvertFrom-Json).sentences) {
			$line = $sentence.text.Replace('Эксп+эншн', 'Expansion').Replace('эск+ейп', 'Esc').Replace('+', '')
			# длинное предложение делим на реплики по словам, время — пропорционально длине
			$cues = @([regex]::Matches($line, '.{1,84}(\s|$)') | ForEach-Object { $_.Value.Trim() })
			$total = ($cues | Measure-Object -Property Length -Sum).Sum
			$begin = $offset + $lead + $sentence.start
			foreach ($cue in $cues) {
				$end = $begin + ($sentence.end - $sentence.start) * $cue.Length / $total
				$number++
				$srt.Add("$number`n$([TimeSpan]::FromSeconds($begin).ToString('hh\:mm\:ss\,fff')) --> $([TimeSpan]::FromSeconds($end).ToString('hh\:mm\:ss\,fff'))`n$cue`n")
				$begin = $end
			}
		}
	}
	# кадр для контактного листа — из второй половины главы
	$frame = Join-Path $out "frames/$id.png"
	& $ffmpeg -hide_banner -loglevel error -y -ss ($length * 0.6).ToString($inv) -i $part -frames:v 1 -vf 'scale=640:360' $frame
	$sheet += $frame
	$offset += $length
}

$listFile = Join-Path $out 'parts/list.txt'
$metaFile = Join-Path $out 'parts/chapters.txt'
$srtFile = Join-Path $out "$name.srt"
$full = Join-Path $out 'parts/full.mkv'
Set-Content -LiteralPath $listFile -Value $list -Encoding utf8NoBOM
Set-Content -LiteralPath $metaFile -Value $meta -Encoding utf8NoBOM
Set-Content -LiteralPath $srtFile -Value $srt -Encoding utf8
& $ffmpeg -hide_banner -loglevel error -y -f concat -safe 0 -i $listFile -c copy $full
if ($LASTEXITCODE -ne 0) { throw 'склейка глав не удалась' }

# Музыка: треки -18 LUFS, речь -16 LUFS; -22 дБ дают музыку примерно на 24 дБ тише речи
$music = Join-Path $root 'assets/music/menu.ogg'
$fadeOut = ($offset - 4).ToString($inv)
$mix = "[1:a]volume=-22dB,afade=t=in:d=1.5,afade=t=out:st=${fadeOut}:d=4[m];[0:a][m]amix=inputs=2:duration=first:normalize=0[a]"
$mp4 = Join-Path $out "$name.mp4"
& $ffmpeg -hide_banner -loglevel error -y -i $full -stream_loop -1 -i $music -i $srtFile -i $metaFile `
	-filter_complex $mix -map '0:v' -map '[a]' -map '2:s' -map_metadata 3 -map_chapters 3 `
	-c:v copy -c:a aac -b:a 192k -c:s mov_text -metadata:s:s:0 language=rus -t $offset.ToString($inv) `
	-movflags +faststart $mp4
if ($LASTEXITCODE -ne 0) { throw 'сведение видео не удалось' }

$inputs = $sheet | ForEach-Object { '-i', $_ }
$count = $sheet.Count
$layout = (0..($count - 1) | ForEach-Object { "$(($_ % 3) * 640)_$([math]::Floor($_ / 3) * 360)" }) -join '|'
$stack = (-join (0..($count - 1) | ForEach-Object { "[$($_):v]" })) + "xstack=inputs=${count}:layout=${layout}:fill=black"
& $ffmpeg -hide_banner -loglevel error -y @inputs -filter_complex $stack -frames:v 1 (Join-Path $out 'contact_sheet.png')
if ($LASTEXITCODE -ne 0) { throw 'контактный лист не собрался' }

Write-Host ("`nГОТОВО: {0} ({1}, {2:N0} МБ)" -f $mp4, [TimeSpan]::FromSeconds($offset).ToString('mm\:ss'), ((Get-Item -LiteralPath $mp4).Length / 1MB))
exit 0
