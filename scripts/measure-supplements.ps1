# measure-supplements.ps1 - supplementary measurements (doc/roadmap.md phase-0 step 0.3)
# v0.4.0. ASCII-only, CL-safe. Companion to verify-cache.ps1; results are recorded in baselines/.
# Runtime output contains THIS machine paths - keep local.
# Measures: (1) default(profile) vs -NoProfile spawn delta; (2) 7 stable vs 7-preview spawn;
# (3) pwsh.exe resolution (Get-Command + where.exe + known install paths, absolute targets).
# Usage: pwsh -NoProfile -File measure-supplements.ps1 [-Json] [-Runs N]   (exit 0)

param(
    [switch]$Json,
    [int]$Runs = 5
)

$R = [ordered]@{
    measuredBy      = ''
    resolution      = $null
    stableSpawn     = $null
    previewSpawn    = $null
    noProfileSpawn  = $null
    profileSpawn    = $null
    profileDeltaMs  = $null
    notes           = @()
}

if (-not $env:LOCALAPPDATA) { $R.notes += 'LOCALAPPDATA empty; store-alias probe skipped' }

$stable     = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
$preview    = Join-Path $env:ProgramFiles 'PowerShell\7-preview\pwsh.exe'
$storeAlias = ''
if ($env:LOCALAPPDATA) { $storeAlias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe' }

function Get-ExeVersion([string]$exe) {
    if (-not (Test-Path $exe -PathType Leaf)) { return '' }
    $out = & $exe -NoLogo -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' 2>$null
    return ('{0}' -f (@($out) | Select-Object -First 1))
}

function Get-SpawnStats([string]$exe, [switch]$loadProfile) {
    if (-not (Test-Path $exe -PathType Leaf)) { return $null }
    $times = @()
    foreach ($i in 1..$Runs) {
        $invokeArgs = if ($loadProfile) { @('-NoLogo', '-NonInteractive', '-Command', 'exit 0') } else { @('-NoLogo', '-NoProfile', '-NonInteractive', '-Command', 'exit 0') }
        $times += [int](Measure-Command { & $exe @invokeArgs }).TotalMilliseconds
    }
    $sorted = $times | Sort-Object
    return [ordered]@{ first = $times[0]; median = $sorted[([int](($Runs - 1) / 2))]; all = ($times -join ',') }
}

$R.measuredBy = ('{0} {1}' -f $PSVersionTable.PSVersion.ToString(), $PSVersionTable.PSEdition)

$cmdResolved = ''
$c = Get-Command pwsh.exe -ErrorAction SilentlyContinue
if ($c) { $cmdResolved = $c.Source }
$whereOrder = ''
$w = where.exe pwsh 2>$null
if ($LASTEXITCODE -eq 0 -and $w) { $whereOrder = (@($w | ForEach-Object { $_.Trim() }) -join ' | ') }

$R.resolution = [ordered]@{
    getCommand     = $cmdResolved
    whereOrder     = $whereOrder
    stableExists   = (Test-Path $stable -PathType Leaf)
    previewExists  = (Test-Path $preview -PathType Leaf)
    storeExists    = ($storeAlias -ne '' -and (Test-Path $storeAlias -PathType Leaf))
    stableVersion  = (Get-ExeVersion $stable)
    previewVersion = (Get-ExeVersion $preview)
}

$R.stableSpawn    = Get-SpawnStats $stable
$R.previewSpawn   = Get-SpawnStats $preview
$R.noProfileSpawn = Get-SpawnStats $stable
$R.profileSpawn   = Get-SpawnStats $stable -loadProfile
if ($R.noProfileSpawn -and $R.profileSpawn) {
    $R.profileDeltaMs = ($R.profileSpawn.median - $R.noProfileSpawn.median)
}

if ($Json) {
    $R | ConvertTo-Json -Compress -Depth 4
    exit 0
}

Write-Host ('measured by : {0}' -f $R.measuredBy)
Write-Host ('resolution  : Get-Command={0} | where.exe={1} | stable={2} preview={3} store={4}' -f $R.resolution.getCommand, $R.resolution.whereOrder, $R.resolution.stableVersion, $R.resolution.previewVersion, $R.resolution.storeExists)
foreach ($pair in @(@('stable spawn', $R.stableSpawn), @('preview spawn', $R.previewSpawn), @('-NoProfile spawn', $R.noProfileSpawn), @('profile spawn', $R.profileSpawn))) {
    $m = $pair[1]
    if ($m) { Write-Host ('{0}: first={1}ms median={2}ms [{3}]' -f $pair[0], $m.first, $m.median, $m.all) }
}
Write-Host ('profile delta: {0} ms' -f $R.profileDeltaMs)
if ($R.notes.Count -gt 0) { Write-Host ('notes: {0}' -f ($R.notes -join '; ')) }
exit 0