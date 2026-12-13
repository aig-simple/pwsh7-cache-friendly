# test-verify-cache.ps1 - Pester tests for verify-cache.ps1 (skill 0.4.0)
# Pester 3.x compatible (this machine ships Pester 3.4.0); basic assert syntax only.
# Run: pwsh -NoProfile -File scripts/test-verify-cache.ps1
# Covers: single-line JSON shape, required fields, exit codes (0 OK / 1 warnings),
# -SaveTo failure wiring, and 5.1 dual-runtime compatibility.

$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'verify-cache.ps1'

$pwshExe = (Get-Command pwsh -ErrorAction SilentlyContinue).Source
if (-not $pwshExe) { $pwshExe = Join-Path $PSHOME 'pwsh.exe' }

Describe 'verify-cache.ps1' {
    It 'script file exists' {
        Test-Path $script -PathType Leaf | Should Be $true
    }

    It 'emits a single-line JSON report with required fields (fast path)' {
        $out = & $pwshExe -NoProfile -NoLogo -File $script -Json -NoTiming
        $out.Count | Should Be 1
        $j = $out | ConvertFrom-Json
        @('edition', 'psVersion', 'languageMode', 'cacheFile', 'cacheParentWritable',
          'startupProfile', 'noProfileLoadTimeSupported', 'psAppEncodingSupported',
          'modulesLoaded', 'result') | ForEach-Object {
            ($j.PSObject.Properties.Name) -contains $_ | Should Be $true
        }
        $j.result | Should Not BeNullOrEmpty
        # 0.3.4 regression guard: JIT profile probe must report the real file names
        ($j.startupProfile -split ',') -contains 'StartupProfileData-NonInteractive' | Should Be $true
        # exit code is contract-verified conditionally: under a sandbox with a
        # non-writable LOCALAPPDATA parent the WARNINGS path (exit 1) is the
        # CORRECT behavior (skill rule G), not a failure
        if ($j.cacheParentWritable) { $LASTEXITCODE | Should Be 0 }
        else { $LASTEXITCODE | Should Be 1 }
    }

    It 'exit code 1 with warnings when -SaveTo parent is missing' {
        $out = & $pwshExe -NoProfile -NoLogo -File $script -Json -NoTiming -SaveTo 'C:\__dsh-skill-nonexistent__\out.json'
        $LASTEXITCODE | Should Be 1
        ($out | ConvertFrom-Json).warnings | Should Not BeNullOrEmpty
    }

    It 'runs under Windows PowerShell 5.1 (dual-runtime promise)' {
        $ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path $ps51 -PathType Leaf)) { return }
        $out = & $ps51 -NoProfile -ExecutionPolicy Bypass -File $script -NoTiming 2>&1
        # same sandbox-aware contract: non-writable LOCALAPPDATA parent -> exit 1 is correct
        $txt = ($out -join "`n")
        $m = [regex]::Match($txt, 'parent writable: (True|False)')
        if ($m.Success -and $m.Groups[1].Value -eq 'False') { $LASTEXITCODE | Should Be 1 }
        else { $LASTEXITCODE | Should Be 0 }
        # NB: blank Write-Host separators surface as empty string elements, so
        # assert on element count, not per-element nullOrEmpty
        (@($out).Count -gt 0) | Should Be $true
    }
}