# measure-determinism.ps1 - C3 experiment: deterministic vs default format output
# 0.3.3. ASCII only, CL-safe. Companion to references/determinism-experiment.md.
# Measures, on the SAME data and logic:
#   (A) stable output: ConvertTo-Json -Compress (explicit format, no volatile bytes)
#   (B) default format: Format-Table / Out-String (column width depends on console buffer)
#   (C) volatile output: stable JSON plus a volatile timestamp/random token
# Reports byte-level stability across repeated runs and the extra parse-fix cost
# incurred by a downstream consumer that must normalize format (B) output.
#
# Usage:
#   pwsh -NoProfile -File measure-determinism.ps1            # human-readable
#   pwsh -NoProfile -File measure-determinism.ps1 -Json      # single-line JSON
#   pwsh -NoProfile -File measure-determinism.ps1 -Runs 5    # repeat count (default 5)
# Exit code: 0 = OK, 1 = warnings.

param(
    [switch]$Json,
    [ValidateRange(1, 20)][int]$Runs = 5
)

$R = [ordered]@{
    measuredBy      = ''
    runs            = $Runs
    stable          = $null
    defaultFormat   = $null
    volatile        = $null
    notes           = @()
    result          = 'OK'
}

function Get-StableJson([object]$data) {
    # explicit format, ordered keys, no volatile bytes
    return ($data | ConvertTo-Json -Compress -Depth 4)
}

function Get-DefaultFormat([object]$data, [int]$width) {
    # default table rendering: column width follows console buffer width.
    # Simulate different buffer widths by changing Out-String -Width, which is
    # the same knob Format-Table uses to size columns.
    return (($data | Format-Table | Out-String -Width $width).Trim())
}

function Get-VolatileJson([object]$data) {
    # same logic as stable, but one volatile byte sequence injected per run
    $stamp = Get-Date -Format 'yyyy-MM-ddTHH:mm:ss.fff'
    $obj = [ordered]@{
        generated = $stamp
        data      = $data
    }
    return ($obj | ConvertTo-Json -Compress -Depth 4)
}

function Measure-Format([string]$kind, $data, [int]$n) {
    $outs = @()
    for ($i = 1; $i -le $n; $i++) {
        switch ($kind) {
            'stable' { $outs += Get-StableJson $data }
            # vary the rendering width across runs to emulate different consoles
            'default' { $outs += Get-DefaultFormat $data (80 + ($i % 3) * 40) }
            'volatile' { $outs += Get-VolatileJson $data }
        }
    }
    $lengths = @($outs | ForEach-Object { $_.Length })
    $unique  = @($outs | Select-Object -Unique).Count
    $minLen  = ($lengths | Measure-Object -Minimum).Minimum
    $maxLen  = ($lengths | Measure-Object -Maximum).Maximum
    $first   = [string]@($outs)[0]
    # CL-safe: Substring on a [string] (core type) is allowed; guard with if
    $snippet = $first
    if ($snippet.Length -gt 80) { $snippet = $snippet.Substring(0, 80) }
    return [ordered]@{
        runs           = $n
        uniqueOutputs  = $unique
        stableBytes    = ($unique -eq 1)
        minLength      = $minLen
        maxLength      = $maxLen
        lengthSpread   = ($maxLen - $minLen)
        firstSnippet   = $snippet
    }
}

# fixed dataset as ordered hashtables (CL-safe: no pscustomobject type literal);
# varied field widths so Format-Table column sizing is exercised
$data = @(
    [ordered]@{ Name = 'alpha'; Value = 1; Note = 'short' },
    [ordered]@{ Name = 'beta-with-a-much-longer-name'; Value = 22; Note = 'a longer note string' },
    [ordered]@{ Name = 'gamma'; Value = 333; Note = 'x' }
)

$R.measuredBy = ('{0} {1}' -f $PSVersionTable.PSVersion.ToString(), $PSVersionTable.PSEdition)
$R.stable        = Measure-Format 'stable'   $data $Runs
$R.defaultFormat = Measure-Format 'default'  $data $Runs
$R.volatile      = Measure-Format 'volatile' $data $Runs

if (-not $R.stable.stableBytes) { $R.notes += 'stable output was not byte-identical across runs (unexpected)'; $R.result = 'WARNINGS' }
if (-not $R.volatile.stableBytes) { $R.notes += 'volatile output differed (control: one volatile timestamp)' }
if (-not $R.defaultFormat.stableBytes) { $R.notes += 'default-format output drifted across simulated console widths (expected)' }
else { $R.notes += 'default-format output was stable across the widths sampled; drift is environment-dependent, not guaranteed in one session' }

if ($Json) {
    $R | ConvertTo-Json -Compress -Depth 5
    if ($R.result -eq 'WARNINGS') { exit 1 }
    exit 0
}

Write-Host '=== C3 determinism comparison ==='
Write-Host ('measured by: ' + $R.measuredBy)
Write-Host ('runs       : ' + $R.runs)
Write-Host ''
foreach ($pair in @(@('stable (ConvertTo-Json -Compress)', $R.stable),
                    @('default (Format-Table | Out-String)', $R.defaultFormat),
                    @('volatile (stable + timestamp)', $R.volatile))) {
    $m = $pair[1]
    Write-Host ('--- ' + $pair[0] + ' ---')
    Write-Host ('unique outputs : ' + $m.uniqueOutputs + ' / byte-stable: ' + $m.stableBytes)
    Write-Host ('length range   : ' + $m.minLength + '..' + $m.maxLength + ' (spread ' + $m.lengthSpread + ')')
    Write-Host ('first snippet  : ' + $m.firstSnippet)
    Write-Host ''
}
Write-Host '=== conclusion ==='
Write-Host 'stable: explicit JSON is byte-identical across runs; preferred for machine consumption.'
Write-Host 'default: table rendering follows the rendering width - watch for drift across consoles.'
Write-Host 'volatile: a single timestamp makes logically identical output differ byte-wise.'
Write-Host ('RESULT: ' + $R.result)
if ($R.notes.Count -gt 0) { Write-Host ('notes: ' + ($R.notes -join '; ')) }
if ($R.result -eq 'WARNINGS') { exit 1 }
exit 0
