# verify-cache.ps1 - pwsh7 cache-friendliness self-check (ASCII-only, CL-safe, 5.1+7 dual-runtime)
# v0.4.0 (0.3.x history: ordered report keys, install enumeration -Json fields, -SaveTo/-NoTiming/-Runs,
# StartupProfileData path fix, version capability probes).
# Runtime output contains THIS machine paths - keep local (baselines/ or session log), do not paste publicly.
# On 5.1 use -ExecutionPolicy Bypass if the default policy blocks unsigned scripts.
# Usage:
#   pwsh -NoProfile -File verify-cache.ps1                       # human-readable report
#   pwsh -NoProfile -File verify-cache.ps1 -Json                 # single-line JSON for agents
#   pwsh -NoProfile -File verify-cache.ps1 -NoTiming             # cache check only (fast)
#   pwsh -NoProfile -File verify-cache.ps1 -Runs 5               # custom spawn sample count (1-20)
#   pwsh -NoProfile -File verify-cache.ps1 -Json -SaveTo <path>  # also write JSON to file
# Exit code: 0 = OK, 1 = warnings present, 2 = script error (e.g. bad -SaveTo path).

param(
    [switch]$Json,
    [switch]$NoTiming,
    [ValidateRange(1, 20)][int]$Runs = 3,
    [string]$SaveTo
)

$warnings = @()
$report = [ordered]@{
    edition                 = ''
    psVersion               = ''
    languageMode            = ''
    noProfileLoadTimeSupported = $false
    psAppEncodingSupported     = $false
    pwshOnPath              = ''
    pwshInstalls            = ''
    timingTarget            = ''
    cacheFile               = ''
    cacheSizeBytes          = $null
    cacheAgeDays            = $null
    cacheParentWritable     = $null
    startupProfile          = ''
    spawnFirstMs            = $null
    spawnMedianMs           = $null
    modulesLoaded           = ''
    warnings                = @()
    result                  = 'OK'
}

function Add-Warn([string]$msg) { $script:warnings += $msg }

function Write-Report {
    if ($Json) {
        if ($SaveTo) {
            try {
                $dir = Split-Path -Parent $SaveTo
                if ($dir -and -not (Test-Path $dir -PathType Container)) {
                    Add-Warn ('SaveTo parent directory missing: ' + $dir)
                } else {
                    Set-Content -Path $SaveTo -Value ($report | ConvertTo-Json -Compress) -Encoding UTF8 -ErrorAction Stop
                }
            } catch {
                Add-Warn ('SaveTo failed: ' + $_.Exception.Message)
            }
            if ($script:warnings.Count -gt 0) {
                $report.warnings = $warnings
                $report.result = 'WARNINGS'
            }
        }
        Write-Output ($report | ConvertTo-Json -Compress)
    }
    else {
        # compact human report: one Write-Host per section, culture-invariant values
        Write-Host ('=== 1. PowerShell: {0} {1} | LanguageMode: {2} ===' -f $report.edition, $report.psVersion, $report.languageMode)
        Write-Host ('=== 1b. installs: {0} | on PATH: {1} | timing target: {2} ===' -f $(if ($report.pwshInstalls) { $report.pwshInstalls } else { 'none found' }), $(if ($report.pwshOnPath) { $report.pwshOnPath } else { 'pwsh not resolvable on PATH' }), $(if ($report.timingTarget) { $report.timingTarget } else { '-' }))
        if ($null -ne $report.cacheSizeBytes) {
            Write-Host ('=== 2. ModuleAnalysisCache: {0} | {1} bytes, last write {2} day(s) ago | parent writable: {3} ===' -f $report.cacheFile, $report.cacheSizeBytes, $report.cacheAgeDays, $report.cacheParentWritable)
        } else {
            Write-Host ('=== 2. ModuleAnalysisCache MISSING: {0} | parent writable: {1} ===' -f $report.cacheFile, $report.cacheParentWritable)
        }
        Write-Host ('=== 2b. startup profile: {0} ===' -f $(if ($report.startupProfile) { $report.startupProfile } else { 'not present yet; appears after a few pwsh7 runs (harmless)' }))
        if ($null -ne $report.spawnMedianMs) {
            Write-Host ('=== 3. spawn timing: first {0} ms, median of {1} runs: {2} ms ===' -f $report.spawnFirstMs, $Runs, $report.spawnMedianMs)
        } elseif ($NoTiming) {
            Write-Host '=== 3. spawn timing: skipped (-NoTiming) ==='
        } else {
            Write-Host '=== 3. spawn timing: skipped (see warnings) ==='
        }
        $modCount = if ($report.modulesLoaded) { @($report.modulesLoaded -split ',').Count } else { 0 }
        Write-Host ('=== 4. modules loaded in session: {0} | {1} ===' -f $modCount, $(if ($report.modulesLoaded) { $report.modulesLoaded } else { '(none)' }))
        Write-Host ''
        if ($report.result -eq 'OK') { Write-Host 'RESULT: OK' }
        else {
            Write-Host ('RESULT: WARNINGS ({0})' -f $warnings.Count)
            foreach ($w in $warnings) { Write-Host ('  - ' + $w) }
        }
    }
}

# --- 1b. pwsh installs & PATH resolution (pre-guard; LOCALAPPDATA-independent) ---
try {
    $installs = @()
    foreach ($exe in @((Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'),
                       (Join-Path $env:ProgramFiles 'PowerShell\7-preview\pwsh.exe'))) {
        if (Test-Path $exe -PathType Leaf) {
            # ProductVersion embeds a git SHA -> keep the leading version token only
            $ver = ((Get-Item $exe -Force).VersionInfo.ProductVersion).Split(' ')[0]
            $installs += ('{0}@{1}' -f $ver, $exe)
        }
    }
    if ($env:LOCALAPPDATA) {
        $aliasExe = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe'
        if (Test-Path $aliasExe -PathType Leaf) { $installs += ('alias@{0}' -f $aliasExe) }
    }
    $report.pwshInstalls = ($installs -join ',')
    # resolve PATH pwsh ONCE; reused by the timing-target mismatch check below
    $pathPwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($pathPwsh) { $report.pwshOnPath = $pathPwsh.Source }
} catch {
    Add-Warn ('install enumeration skipped: ' + $_.Exception.Message)
}

# --- guard: LOCALAPPDATA must exist for every cache path below ---
if (-not $env:LOCALAPPDATA) {
    if (-not $Json) {
        Write-Host 'LOCALAPPDATA is empty/unset (service context?); cache paths cannot be evaluated.'
    }
    $report.edition = $PSVersionTable.PSEdition
    $report.psVersion = $PSVersionTable.PSVersion.ToString()
    $report.languageMode = ('{0}' -f $ExecutionContext.SessionState.LanguageMode)
    $report.modulesLoaded = ((Get-Module | ForEach-Object { $_.Name }) -join ',')
    $report.warnings = @('LOCALAPPDATA empty/unset')
    $report.result = 'WARNINGS'
    Write-Report
    exit 1
}

# --- 1. edition / language mode ---
$report.edition = $PSVersionTable.PSEdition
$report.psVersion = ('{0}' -f $PSVersionTable.PSVersion)
$report.languageMode = ('{0}' -f $ExecutionContext.SessionState.LanguageMode)

# --- 1d. version capability probes (gated; feature probing would cost a nested spawn) ---
try {
    $report.noProfileLoadTimeSupported = ([version]$PSVersionTable.PSVersion -ge [version]'7.6.0')
    $report.psAppEncodingSupported     = ([version]$PSVersionTable.PSVersion -ge [version]'7.7.0')
} catch {
    Add-Warn ('version probe failed: ' + $_.Exception.Message)
}

# --- 2. ModuleAnalysisCache: single FILE shared with Windows PowerShell 5.1 ---
$cacheFile = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\PowerShell\ModuleAnalysisCache'
$report.cacheFile = $cacheFile
if (Test-Path $cacheFile -PathType Leaf) {
    $f = Get-Item $cacheFile -Force
    $report.cacheSizeBytes = $f.Length
    $report.cacheAgeDays = [int]((Get-Date) - $f.LastWriteTime).TotalDays
} else {
    Add-Warn 'ModuleAnalysisCache file missing; warm up once: Get-Module -ListAvailable | Out-Null; Start-Sleep 5'
}
# writability probe in the PARENT dir (pwsh recreates/rotates the cache file; do not write into it)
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

# --- 2b. pwsh7 startup profile data (JIT) - informational ---
# JIT profiles live under Microsoft\Windows\PowerShell on Windows 7.x (measured 7.6.10);
# previous Microsoft\PowerShell path silently missed them (fixed in 0.3.4).
$sp = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\PowerShell') -Force -Filter 'StartupProfileData-*' -ErrorAction SilentlyContinue
if ($sp) { $report.startupProfile = ($sp | ForEach-Object { $_.Name }) -join ',' }

# --- 3. spawn timing (-NoTiming skips entirely; PATH probe reused) ---
if (-not $NoTiming) {
    $target = $null
    if ($PSVersionTable.PSEdition -eq 'Core') {
        $candidate = Join-Path $PSHOME 'pwsh.exe'
        if (Test-Path $candidate -PathType Leaf) { $target = $candidate }
    } else {
        if ($pathPwsh) { $target = $pathPwsh.Source }
    }
    if ($target -and (Test-Path $target -PathType Leaf)) {
        $report.timingTarget = $target
        if ($pathPwsh -and ($pathPwsh.Source -ne $target)) {
            Add-Warn ('PATH pwsh differs from timing target: ' + $pathPwsh.Source + ' vs ' + $target)
        }
        try {
            $times = @()
            foreach ($i in 1..$Runs) {
                $times += [int](Measure-Command { & $target -NoLogo -NoProfile -NonInteractive -Command 'exit 0' }).TotalMilliseconds
            }
            $sorted = $times | Sort-Object
            $report.spawnFirstMs = $times[0]
            $report.spawnMedianMs = $sorted[([int](($Runs - 1) / 2))]
        } catch {
            Add-Warn ('timing skipped: ' + $_.Exception.Message)
        }
    } else {
        Add-Warn 'pwsh executable not found; spawn timing skipped'
    }
}

# --- 4. modules loaded in current session (informational; single enumeration) ---
$report.modulesLoaded = ((Get-Module | ForEach-Object { $_.Name }) -join ',')

# --- finalize ---
if ($warnings.Count -gt 0) {
    $report.warnings = $warnings
    $report.result = 'WARNINGS'
}

Write-Report

if ($warnings.Count -gt 0) { exit 1 }
exit 0