# measure-supplements.ps1 - doc/roadmap.md phase-0 step 0.3 supplementary measurements
# 0.3.3 (born at 0.2.1, 2026-11-29; key order fixed 2026-11-30; nested maps ordered 2026-12-01; roadmap renamed doc/roadmap.md). ASCII only. Companion to verify-cache.ps1.
# NOTE: runtime output (spawn resolution / install paths) contains THIS machine
# paths - do not paste tool output into public docs; keep it local.
# Measures: (1) default(profile) vs -NoProfile spawn delta; (2) 7 stable vs
# 7-preview spawn; (3) pwsh.exe PATH resolution (Get-Command + where.exe order
# + known install paths). Timing targets are resolved by ABSOLUTE path so this
# works even when bare `pwsh` is not on the harness PATH.
#
# Usage:
#   pwsh -NoProfile -File measure-supplements.ps1          # human-readable
#   pwsh -NoProfile -File measure-supplements.ps1 -Json    # single-line JSON
# Exit code: 0.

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

# --- guard: LOCALAPPDATA only affects the store-alias probe ---
if (-not $env:LOCALAPPDATA) {
    $R.notes += 'LOCALAPPDATA empty; store-alias probe skipped'
}

# --- install paths (absolute, independent of PATH) ---
$stable     = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
$preview    = Join-Path $env:ProgramFiles 'PowerShell\7-preview\pwsh.exe'
$storeAlias = ''
if ($env:LOCALAPPDATA) {
    $storeAlias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe'
}

# --- resolution: what does `pwsh` resolve to, in what order ---
$cmdResolved = ''
$c = Get-Command pwsh.exe -ErrorAction SilentlyContinue
if ($c) { $cmdResolved = $c.Source }

$whereOrder = ''
$w = where.exe pwsh 2>$null
if ($LASTEXITCODE -eq 0 -and $w) {
    $whereOrder = (@($w | ForEach-Object { $_.Trim() }) -join ' | ')
}

function Get-ExeVersion([string]$exe) {
    if (-not (Test-Path $exe -PathType Leaf)) { return '' }
    $out = & $exe -NoLogo -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' 2>$null
    return ('{0}' -f (@($out) | Select-Object -First 1))
}

function Get-SpawnStats([string]$exe, [switch]$loadProfile) {
    if (-not (Test-Path $exe -PathType Leaf)) { return $null }
    $times = @()
    foreach ($i in 1..$Runs) {
        if ($loadProfile) {
            $t = Measure-Command { & $exe -NoLogo -NonInteractive -Command 'exit 0' }
        } else {
            $t = Measure-Command { & $exe -NoLogo -NoProfile -NonInteractive -Command 'exit 0' }
        }
        $times += [int]$t.TotalMilliseconds
    }
    $sorted = $times | Sort-Object
    return [ordered]@{
        first  = $times[0]
        median = $sorted[([int](($Runs - 1) / 2))]
        all    = ($times -join ',')
    }
}

$R.measuredBy = ('{0} {1} @ {2}' -f $PSVersionTable.PSVersion.ToString(), $PSVersionTable.PSEdition, $PSHOME)

$R.resolution = [ordered]@{
    getCommand     = $cmdResolved
    whereOrder     = $whereOrder
    stableExists   = (Test-Path $stable -PathType Leaf)
    previewExists  = (Test-Path $preview -PathType Leaf)
    storeExists    = ($storeAlias -ne '' -and (Test-Path $storeAlias -PathType Leaf))
    stableVersion  = (Get-ExeVersion $stable)
    previewVersion = (Get-ExeVersion $preview)
}

# --- timings ---
$R.stableSpawn    = Get-SpawnStats $stable
$R.previewSpawn   = Get-SpawnStats $preview
$R.noProfileSpawn = Get-SpawnStats $stable                     # -NoProfile
$R.profileSpawn   = Get-SpawnStats $stable -loadProfile        # default (loads profile if any)
if ($R.noProfileSpawn -and $R.profileSpawn) {
    $R.profileDeltaMs = ($R.profileSpawn.median - $R.noProfileSpawn.median)
}

if ($Json) {
    $R | ConvertTo-Json -Compress -Depth 4
    exit 0
}

Write-Host '=== measure-supplements (doc/roadmap.md phase-0 step 0.3) ==='
Write-Host ('measured by   : {0}' -f $R.measuredBy)
Write-Host ''
Write-Host '=== 3(3). pwsh.exe resolution ==='
Write-Host ('Get-Command   : {0}' -f $R.resolution.getCommand)
Write-Host ('where.exe     : {0}' -f $R.resolution.whereOrder)
Write-Host ('stable        : {0} (v{1})' -f $R.resolution.stableExists, $R.resolution.stableVersion)
Write-Host ('preview       : {0} (v{1})' -f $R.resolution.previewExists, $R.resolution.previewVersion)
Write-Host ('store alias   : {0}' -f $R.resolution.storeExists)
Write-Host ''
Write-Host ('=== (1) default vs -NoProfile spawn ({0} runs, stable exe) ===' -f $Runs)
if ($R.noProfileSpawn) {
    Write-Host ('-NoProfile    : first={0}ms median={1}ms [{2}]' -f $R.noProfileSpawn.first, $R.noProfileSpawn.median, $R.noProfileSpawn.all)
}
if ($R.profileSpawn) {
    Write-Host ('default(prof) : first={0}ms median={1}ms [{2}]' -f $R.profileSpawn.first, $R.profileSpawn.median, $R.profileSpawn.all)
}
Write-Host ('profile delta : {0} ms' -f $R.profileDeltaMs)
Write-Host ''
Write-Host ('=== (2) 7 stable vs 7-preview spawn ({0} runs, -NoProfile) ===' -f $Runs)
if ($R.stableSpawn) {
    Write-Host ('stable {0} : first={1}ms median={2}ms [{3}]' -f $R.resolution.stableVersion, $R.stableSpawn.first, $R.stableSpawn.median, $R.stableSpawn.all)
}
if ($R.previewSpawn) {
    Write-Host ('preview {0} : first={1}ms median={2}ms [{3}]' -f $R.resolution.previewVersion, $R.previewSpawn.first, $R.previewSpawn.median, $R.previewSpawn.all)
}
if ($R.notes.Count -gt 0) {
    Write-Host ''
    Write-Host ('notes: {0}' -f ($R.notes -join '; '))
}
exit 0
