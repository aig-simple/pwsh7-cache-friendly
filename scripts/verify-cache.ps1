# verify-cache.ps1 - pwsh7 cache-friendliness self-check (ASCII only, CL-safe)
# 0.3.2
# 0.3.3: SKILL.md slimmed into bootstrap; references/ carries measured detail
# 0.3.4: startupProfile section 2b path fixed (was Microsoft\PowerShell; the
#        Windows\PowerShell location is the measured 7.6.10 write target, so
#        the old path silently missed every JIT profile); version capability
#        probes added (noProfileLoadTimeSupported / psAppEncodingSupported);
#        ThreadJob removal note in references; tests added (0.3.4)
# 0.3.2: -SaveTo / -NoTiming / -Runs params (controllability + fast path);
# NOTE: runtime output (pwshOnPath / pwshInstalls / cacheFile) contains THIS
# machine paths - do not paste tool output into public docs; keep it local
# (baselines/ or the session log only).
# culture-invariant size output; reuse PATH probe; distinct exit codes.
# 0.3.1: $report is [ordered] -> stable -Json key order (CL-tested: allowed);
# new fields pwshOnPath / pwshInstalls / timingTarget (install enumeration,
# zero-spawn versions via VersionInfo); PATH-vs-timing-target mismatch warns.
# 0.2.1: StartupProfileData-* detection accepts FILE or DIRECTORY form (some
# 7.x builds write files, not dirs); -Json early-exit fills languageMode and
# modulesLoaded.
# Works on Windows PowerShell 5.1 and PowerShell 7+; degrades gracefully under
# ConstrainedLanguage (no .NET type literals/static calls outside the allow-list).
# On 5.1 use -ExecutionPolicy Bypass if the default policy blocks unsigned scripts.
#
# Usage:
#   pwsh -NoProfile -File verify-cache.ps1                       # human-readable report
#   pwsh -NoProfile -File verify-cache.ps1 -Json                 # single-line JSON for agents
#   pwsh -NoProfile -File verify-cache.ps1 -NoTiming             # cache check only (fast)
#   pwsh -NoProfile -File verify-cache.ps1 -Runs 5               # custom spawn sample count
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
    edition              = ''
    psVersion            = ''
    languageMode         = ''
    noProfileLoadTimeSupported = $false
    psAppEncodingSupported     = $false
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
        # single output line, after SaveTo has updated warnings/result
        Write-Output ($report | ConvertTo-Json -Compress)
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
            # culture-invariant: no -f 'N0' (de-DE would render 26.830 instead of 26,830)
            Write-Host ('size         : {0} bytes, last write {1} day(s) ago' -f $report.cacheSizeBytes, $report.cacheAgeDays)
        } else {
            Write-Host ('cache file MISSING: {0}' -f $report.cacheFile)
        }
        Write-Host ('parent writable: {0}' -f $report.cacheParentWritable)

        Write-Host ''
        Write-Host '=== 2b. pwsh7 startup profile (JIT) ==='
        if ($report.startupProfile) { Write-Host ('found        : {0}' -f $report.startupProfile) }
        else { Write-Host 'not present yet; appears after a few pwsh7 runs (harmless)' }

        Write-Host ''
        Write-Host '=== 3. spawn timing ==='
        if ($null -ne $report.spawnMedianMs) {
            Write-Host ('sample 1     : {0} ms' -f $report.spawnFirstMs)
            Write-Host ('median of {0} : {1} ms' -f $Runs, $report.spawnMedianMs)
        } elseif ($NoTiming) {
            Write-Host 'timing skipped (-NoTiming)'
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
}

# --- 1b. pwsh installs & PATH resolution (needs no LOCALAPPDATA; pre-guard so
#        the early-exit JSON can still report it) ---
try {
    $stableExe  = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    $previewExe = Join-Path $env:ProgramFiles 'PowerShell\7-preview\pwsh.exe'
    $installs = @()
    foreach ($exe in @($stableExe, $previewExe)) {
        if (Test-Path $exe -PathType Leaf) {
            # ProductVersion embeds a git SHA ("<version> SHA: ...+...") -> keep
            # the leading version token only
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
    # resolve PATH pwsh ONCE; reused by the timing-target mismatch check below
    $pathPwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($pathPwsh) { $report.pwshOnPath = $pathPwsh.Source }
} catch {
    Add-Warn ('install enumeration skipped: ' + $_.Exception.Message)
}

# --- guard: LOCALAPPDATA must exist for every cache path below ---
if (-not $env:LOCALAPPDATA) {
    # In -Json mode keep stdout to exactly one JSON line (rule E); the reason
    # is carried in report.warnings. Human-readable mode gets a plain hint.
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

# --- 1d. version capability probes (upstream 7.7 features on older hosts) ---
# Version-gated on purpose: feature detection would cost one nested spawn per
# probe. Gates anchored on measured evidence (7.6.10: -NoProfileLoadTime
# accepted, PSApplicationOutputEncoding absent) + upstream 7.7 changelog.
try {
    $report.noProfileLoadTimeSupported = ([version]$PSVersionTable.PSVersion -ge [version]'7.6.0')
    $report.psAppEncodingSupported     = ([version]$PSVersionTable.PSVersion -ge [version]'7.7.0')
} catch {
    Add-Warn ('version probe failed: ' + $_.Exception.Message)
}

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
# JIT profiles live under Microsoft\Windows\PowerShell on Windows 7.x
# (measured 7.6.10: StartupProfileData-Interactive / -NonInteractive);
# previous Microsoft\PowerShell path silently missed them (fixed in 0.3.4).
$profileRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\PowerShell'
$sp = Get-ChildItem $profileRoot -Force -Filter 'StartupProfileData-*' -ErrorAction SilentlyContinue
if ($sp) { $report.startupProfile = ($sp | ForEach-Object { $_.Name }) -join ',' }

# --- 3. spawn timing (sample count configurable; -NoTiming skips entirely) ---
if (-not $NoTiming) {
    $target = $null
    if ($PSVersionTable.PSEdition -eq 'Core') {
        $candidate = Join-Path $PSHOME 'pwsh.exe'
        if (Test-Path $candidate -PathType Leaf) { $target = $candidate }
    } else {
        # reuse the PATH probe from section 1b (no second Get-Command)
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
                $t = Measure-Command { & $target -NoLogo -NoProfile -NonInteractive -Command 'exit 0' }
                $times += [int]$t.TotalMilliseconds
            }
            $sorted = $times | Sort-Object
            $report.spawnFirstMs = $times[0]
            $report.spawnMedianMs = $sorted[([int](($Runs - 1) / 2))]
        } catch {
            Add-Warn ('timing skipped: ' + $_.Exception.Message)
        }
    } else {
        Add-Warn 'pwsh executable not found on this PATH; spawn timing skipped'
    }
}

# --- 4. modules loaded in current session (informational) ---
$report.modulesLoaded = ((Get-Module | ForEach-Object { $_.Name }) -join ',')

# --- finalize ---
if ($warnings.Count -gt 0) {
    $report.warnings = $warnings
    $report.result = 'WARNINGS'
}

Write-Report

if ($warnings.Count -gt 0) { exit 1 }
exit 0
