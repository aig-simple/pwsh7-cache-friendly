# verify-cache.ps1 - pwsh7 cache-friendliness self-check (ASCII only, CL-safe)
# v1.2.0
# v1.2.0: $report is [ordered] -> stable -Json key order (CL-tested: allowed);
# new fields pwshOnPath / pwshInstalls / timingTarget (install enumeration,
# zero-spawn versions via VersionInfo); PATH-vs-timing-target mismatch warns.
# v1.1.1: StartupProfileData-* detection accepts FILE or DIRECTORY form (some
# 7.x builds write files, not dirs); -Json early-exit fills languageMode and
# modulesLoaded.
# Works on Windows PowerShell 5.1 and PowerShell 7+; degrades gracefully under
# ConstrainedLanguage (no .NET type literals/static calls outside the allow-list).
#
# Usage:
#   pwsh -NoProfile -File verify-cache.ps1          # human-readable report
#   pwsh -NoProfile -File verify-cache.ps1 -Json    # single-line JSON for agents
# Exit code: 0 = OK, 1 = warnings present.

param(
    [switch]$Json
)

$warnings = @()
$report = [ordered]@{
    edition              = ''
    psVersion            = ''
    languageMode         = ''
    pwshOnPath           = ''
    pwshInstalls         = ''
    timingTarget         = ''
    cacheFile            = ''
    cacheSizeBytes       = $null
    cacheAgeDays         = $null
    cacheParentWritable  = $null
    startupProfile       = ''
    spawnFirstMs         = $null
    spawnMedianMs        = $null
    modulesLoaded        = ''
    warnings             = @()
    result               = 'OK'
}

function Add-Warn([string]$msg) {
    $script:warnings += $msg
}

# --- 1b. pwsh installs & PATH resolution (needs no LOCALAPPDATA; pre-guard so
#        the early-exit JSON can still report it) ---
try {
    $stableExe  = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    $previewExe = Join-Path $env:ProgramFiles 'PowerShell\7-preview\pwsh.exe'
    $installs = @()
    foreach ($exe in @($stableExe, $previewExe)) {
        if (Test-Path $exe -PathType Leaf) {
            # ProductVersion embeds a git SHA ("7.6.10 SHA: ...+...") -> keep the
            # leading version token only
            $ver = ((Get-Item $exe -Force).VersionInfo.ProductVersion).Split(' ')[0]
            $installs += ('{0}@{1}' -f $ver, $exe)
        }
    }
    if ($env:LOCALAPPDATA) {
        $aliasExe = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe'
        if (Test-Path $aliasExe -PathType Leaf) {
            $installs += ('alias@{0}' -f $aliasExe)
        }
    }
    $report.pwshInstalls = ($installs -join ',')
    $pathPwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($pathPwsh) { $report.pwshOnPath = $pathPwsh.Source }
} catch {
    Add-Warn ('install enumeration skipped: ' + $_.Exception.Message)
}

# --- guard: LOCALAPPDATA must exist for every cache path below ---
if (-not $env:LOCALAPPDATA) {
    Write-Host 'LOCALAPPDATA is empty/unset (service context?); cache paths cannot be evaluated.'
    if ($Json) {
        $report.edition = $PSVersionTable.PSEdition
        $report.psVersion = $PSVersionTable.PSVersion.ToString()
        $report.languageMode = ('{0}' -f $ExecutionContext.SessionState.LanguageMode)
        $report.modulesLoaded = ((Get-Module | ForEach-Object { $_.Name }) -join ',')
        $report.warnings = @('LOCALAPPDATA empty/unset')
        $report.result = 'WARNINGS'
        $report | ConvertTo-Json -Compress
    }
    exit 1
}

# --- 1. edition / language mode ---
$report.edition = $PSVersionTable.PSEdition
$report.psVersion = ('{0}' -f $PSVersionTable.PSVersion)
$report.languageMode = ('{0}' -f $ExecutionContext.SessionState.LanguageMode)

# --- 2. ModuleAnalysisCache: a single FILE, shared with Windows PowerShell 5.1 ---
$cacheFile = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\PowerShell\ModuleAnalysisCache'
$report.cacheFile = $cacheFile
if (Test-Path $cacheFile -PathType Leaf) {
    $f = Get-Item $cacheFile -Force
    $report.cacheSizeBytes = $f.Length
    $report.cacheAgeDays = [int]((Get-Date) - $f.LastWriteTime).TotalDays
} else {
    Add-Warn 'ModuleAnalysisCache file missing; warm up once: Get-Module -ListAvailable | Out-Null; Start-Sleep 5'
}
# writability probe in the PARENT dir (pwsh recreates/rotates the cache file,
# so parent-dir write access is what matters; do not write "into" the cache file)
$cacheParent = Split-Path $cacheFile
$parentOk = $false
try {
    $probe = Join-Path $cacheParent (('probe_{0}.tmp') -f (Get-Random))
    Set-Content -Path $probe -Value 'probe' -ErrorAction Stop
    Remove-Item $probe -Force -ErrorAction SilentlyContinue
    $parentOk = $true
} catch {
    Add-Warn ('cache parent dir not writable (spawn will re-analyze every time): ' + $_.Exception.Message)
}
$report.cacheParentWritable = $parentOk

# --- 2b. pwsh7 startup profile data (JIT optimization) - informational ---
$profileRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerShell'
$sp = Get-ChildItem $profileRoot -Force -Filter 'StartupProfileData-*' -ErrorAction SilentlyContinue
if ($sp) { $report.startupProfile = ($sp | ForEach-Object { $_.Name }) -join ',' }

# --- 3. cold vs warm spawn timing (median of 3) ---
$target = $null
if ($PSVersionTable.PSEdition -eq 'Core') {
    $candidate = Join-Path $PSHOME 'pwsh.exe'
    if (Test-Path $candidate -PathType Leaf) { $target = $candidate }
} else {
    $cmd = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($cmd) { $target = $cmd.Source }
}
if ($target -and (Test-Path $target -PathType Leaf)) {
    $report.timingTarget = $target
    if ($pathPwsh -and ($pathPwsh.Source -ne $target)) {
        Add-Warn ('PATH pwsh differs from timing target: ' + $pathPwsh.Source + ' vs ' + $target)
    }
    try {
        $times = @()
        foreach ($i in 1..3) {
            $t = Measure-Command { & $target -NoLogo -NoProfile -NonInteractive -Command 'exit 0' }
            $times += [int]$t.TotalMilliseconds
        }
        $sorted = $times | Sort-Object
        $report.spawnFirstMs = $times[0]
        $report.spawnMedianMs = $sorted[1]
    } catch {
        Add-Warn ('timing skipped: ' + $_.Exception.Message)
    }
} else {
    Add-Warn 'pwsh executable not found on this PATH; spawn timing skipped'
}

# --- 4. modules loaded in current session (informational) ---
$report.modulesLoaded = ((Get-Module | ForEach-Object { $_.Name }) -join ',')

# --- finalize ---
if ($warnings.Count -gt 0) {
    $report.warnings = $warnings
    $report.result = 'WARNINGS'
}

if ($Json) {
    $report | ConvertTo-Json -Compress
} else {
    Write-Host '=== 1. PowerShell version ==='
    Write-Host ('PSVersion    : {0}' -f $report.psVersion)
    Write-Host ('PSEdition    : {0}' -f $report.edition)
    Write-Host ('LanguageMode : {0}' -f $report.languageMode)

    Write-Host ''
    Write-Host '=== 1b. pwsh installs / PATH ==='
    if ($report.pwshOnPath) { Write-Host ('on PATH      : {0}' -f $report.pwshOnPath) }
    else { Write-Host 'on PATH      : (pwsh not resolvable on PATH)' }
    if ($report.pwshInstalls) { Write-Host ('installs     : {0}' -f $report.pwshInstalls) }
    else { Write-Host 'installs     : none found' }
    if ($report.timingTarget) { Write-Host ('timing target: {0}' -f $report.timingTarget) }

    Write-Host ''
    Write-Host '=== 2. ModuleAnalysisCache (single FILE, shared with 5.1) ==='
    if ($null -ne $report.cacheSizeBytes) {
        Write-Host ('cache file   : {0}' -f $report.cacheFile)
        Write-Host ('size         : {0:N0} bytes, last write {1} day(s) ago' -f $report.cacheSizeBytes, $report.cacheAgeDays)
    } else {
        Write-Host ('cache file MISSING: {0}' -f $report.cacheFile)
    }
    Write-Host ('parent writable: {0}' -f $report.cacheParentWritable)

    Write-Host ''
    Write-Host '=== 2b. pwsh7 startup profile (JIT) ==='
    if ($report.startupProfile) { Write-Host ('found        : {0}' -f $report.startupProfile) }
    else { Write-Host 'not present yet; appears after a few pwsh7 runs (harmless)' }

    Write-Host ''
    Write-Host '=== 3. cold vs warm spawn timing ==='
    if ($null -ne $report.spawnMedianMs) {
        Write-Host ('first spawn  : {0} ms' -f $report.spawnFirstMs)
        Write-Host ('median of 3  : {0} ms' -f $report.spawnMedianMs)
    } else {
        Write-Host 'timing skipped (see warnings)'
    }

    Write-Host ''
    Write-Host '=== 4. modules loaded in current session ==='
    if ($report.modulesLoaded) {
        Write-Host ('count: {0}' -f @(Get-Module).Count)
        Write-Host ('names: {0}' -f $report.modulesLoaded)
        Write-Host '# persistent session with modules pre-imported -> no re-import cost'
    } else {
        Write-Host 'count: 0'
    }

    Write-Host ''
    if ($report.result -eq 'OK') {
        Write-Host 'RESULT: OK'
    } else {
        Write-Host ('RESULT: WARNINGS ({0})' -f $warnings.Count)
        foreach ($w in $warnings) { Write-Host ('  - ' + $w) }
    }
}

if ($warnings.Count -gt 0) { exit 1 }
exit 0
