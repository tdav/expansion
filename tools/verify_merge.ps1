# Проверка суммы: сливает ветки во временном дереве и гоняет проверки. Основную папку не трогает.
# Запуск из репозитория: pwsh tools/verify_merge.ps1 -Branches 'ветка1,ветка2'
# Успех: exit 0 и команда переноса суммы в базовую ветку. Провал: exit 1, логи остаются в папке -LogDir.
param(
	[Parameter(Mandatory)][string]$Branches,
	[string]$Check = 'dotnet test server && pwsh tools/run_checks.ps1',
	[string]$Base = 'master',
	[string]$Message = 'Слияние {0}',
	# файлы логов через запятую: копируются в -LogDir до удаления дерева
	[string]$KeepLogs = 'build/run_checks.log',
	[string]$LogDir = ''
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# одной строкой: список через запятую, переданный в pwsh из PowerShell, распался бы на отдельные аргументы
[string[]]$names = @($Branches -split ',' | ForEach-Object Trim | Where-Object { $_ })

$root = (& git rev-parse --show-toplevel)
if ($LASTEXITCODE -ne 0) { throw 'запустите из git-репозитория' }
& git rev-parse --verify --quiet "$Base^{commit}" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "нет ветки $Base" }
foreach ($branch in $names) {
	& git rev-parse --verify --quiet "refs/heads/$branch" | Out-Null
	if ($LASTEXITCODE -ne 0) { throw "нет ветки $branch" }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$tree = Join-Path ([System.IO.Path]::GetTempPath()) ("merge-{0}-{1}" -f (Split-Path $root -Leaf), $stamp)
$temp = "merge/verify-$stamp"
if (-not $LogDir) { $LogDir = Join-Path ([System.IO.Path]::GetTempPath()) "merge-logs-$stamp" }
New-Item -ItemType Directory -Force $LogDir | Out-Null

$ok = $false
try {
	& git worktree add -q -b $temp $tree $Base
	if ($LASTEXITCODE -ne 0) { throw 'не удалось создать временное дерево' }
	foreach ($branch in $names) {
		& git -C $tree merge --no-ff -q $branch -m ($Message -f $branch)
		if ($LASTEXITCODE -ne 0) {
			$files = (& git -C $tree diff --name-only --diff-filter=U) -join ', '
			throw "конфликт при слиянии ${branch}: $files"
		}
		Write-Host "слито: $branch"
	}
	$log = Join-Path $LogDir 'check.log'
	Write-Host "проверка: $Check"
	Push-Location $tree
	try {
		# exit в конце: иначе код последней программы теряется и провал выглядит успехом
		& pwsh -NoProfile -Command "$Check; exit `$LASTEXITCODE" *> $log
		$code = $LASTEXITCODE
	}
	finally { Pop-Location }
	if ($code -ne 0) {
		Get-Content -LiteralPath $log -Tail 25 | Write-Host
		throw "проверка не прошла (код $code)"
	}
	$dirty = & git -C $tree status --porcelain --untracked-files=no
	if ($dirty) { Write-Host "ВНИМАНИЕ: проверки изменили файлы под git:`n$($dirty -join "`n")" }
	$ok = $true
}
catch { Write-Host "ПРОВАЛ: $($_.Exception.Message)" }
finally {
	foreach ($path in @($KeepLogs -split ',' | Where-Object { $_ })) {
		$from = Join-Path $tree $path
		if (Test-Path -LiteralPath $from) { Copy-Item -LiteralPath $from -Destination $LogDir -Recurse -Force }
	}
	if (Test-Path -LiteralPath $tree) {
		# дерево своё, временное; --force — из-за файлов, которые создали проверки
		& git worktree remove --force $tree
		if ($LASTEXITCODE -ne 0) { Write-Host "временное дерево занято, удалите позже: $tree" }
	}
	& git worktree prune
	if (-not $ok) {
		& git rev-parse --verify --quiet "refs/heads/$temp" | Out-Null
		if ($LASTEXITCODE -eq 0) { & git branch -q -D $temp }
	}
}
Write-Host "логи: $LogDir"
if (-not $ok) { exit 1 }
$sha = & git rev-parse --short $temp
Write-Host "`nСУММА ЗЕЛЁНАЯ: $sha. Перенести в ${Base} (в основной папке, на ветке ${Base}):"
Write-Host "  git merge --ff-only $temp && git branch -d $temp"
Write-Host "Отказ --ff-only означает, что ${Base} ушла вперёд: проверьте сумму заново."
exit 0
