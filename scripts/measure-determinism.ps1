# measure-determinism.ps1 - C3 experiment: deterministic vs default vs volatile output
# v0.4.0. ASCII-only, CL-safe. Companion to references/determinism-experiment.md.
# Same data, same logic, three output shapes:
#   stable  = ConvertTo-Json -Compress (explicit format, ordered keys, no volatile bytes)
#   default = Format-Table | Out-String -Width N (N varies across runs)
#   volatile= stable JSON + one Get-Date timestamp per run
# Usage: pwsh -NoProfile -File measure-determinism.ps1 [-Json] [-Runs N]   (exit 0 = OK, 1 = WARNINGS)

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

function Get-StableJson([object]$data) { return ($data | ConvertTo-Json -Compress -Depth 4) }

function Get-DefaultFormat([object]$data, [int]$width) {
    return (($data | Format-Table | Out-String -Width $width).Trim())
}

function Get-VolatileJson([object]$data) {
    $obj = [ordered]@{ generated = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss.fff'); data = $data }
    return ($obj | ConvertTo-Json -Compress -Depth 4)
}

function Measure-Format([string]$kind, $data, [int]$n) {
    $outs = @()
    for ($i = 1; $i -le $n; $i++) {
        switch ($kind) {
            'stable'   { $outs += Get-StableJson $data }
            'default'  { $outs += Get-DefaultFormat $data (80 + ($i % 3) * 40) }
            'volatile' { $outs += Get-VolatileJson $data }
        }
    }
    $lengths = @($outs | ForEach-Object { $_.Length })
    $unique  = @($outs | Select-Object -Unique).Count
    $minLen  = ($lengths | Measure-Object -Minimum).Minimum
    $maxLen  = ($lengths | Measure-Object -Maximum).Maximum
    $snippet = [string]@($outs)[0]
    if ($snippet.Length -gt 80) { $snippet = $snippet.Substring(0, 80) }  # CL-safe: core-type string
    return [ordered]@{
        runs          = $n
        uniqueOutputs = $unique
        stableBytes   = ($unique -eq 1)
        minLength     = $minLen
        maxLength     = $maxLen
        lengthSpread  = ($maxLen - $minLen)
        firstSnippet  = $snippet
    }
}

# fixed dataset: ordered hashtables (CL-safe, no type literals); widths vary to exercise column sizing
$data = @(
    [ordered]@{ Name = 'alpha'; Value = 1; Note = 'short' },
    [ordered]@{ Name = 'beta-with-a-much-longer-name'; Value = 22; Note = 'a longer note string' },
    [ordered]@{ Name = 'gamma'; Value = 333; Note = 'x' }
)

$R.measuredBy = ('{0} {1}' -f $PSVersionTable.PSVersion.ToString(), $PSVersionTable.PSEdition)
$R.stable        = Measure-Format 'stable'   $data $Runs
$R.defaultFormat = Measure-Format 'default'  $data $Runs
$R.volatile      = Measure-Format 'volatile' $data $Runs

if (-not $R.stable.stableBytes)      { $R.notes += 'stable output was not byte-identical across runs (unexpected)'; $R.result = 'WARNINGS' }
if (-not $R.volatile.stableBytes)    { $R.notes += 'volatile output differed (control: one volatile timestamp)' }
if (-not $R.defaultFormat.stableBytes) { $R.notes += 'default-format output drifted across simulated console widths (expected)' }
else { $R.notes += 'default-format output was stable across the widths sampled; drift is environment-dependent' }

if ($Json) {
    $R | ConvertTo-Json -Compress -Depth 5
    if ($R.result -eq 'WARNINGS') { exit 1 }
    exit 0
}

Write-Host ('=== C3 determinism: {0}, runs={1} ===' -f $R.measuredBy, $R.runs)
foreach ($pair in @(@('stable (ConvertTo-Json -Compress)', $R.stable),
                    @('default (Format-Table | Out-String)', $R.defaultFormat),
                    @('volatile (stable + timestamp)', $R.volatile))) {
    $m = $pair[1]
    Write-Host ('--- {0} ---' -f $pair[0])
    Write-Host ('unique outputs : {0} | byte-stable: {1}' -f $m.uniqueOutputs, $m.stableBytes)
    Write-Host ('length range   : {0}..{1} (spread {2})' -f $m.minLength, $m.maxLength, $m.lengthSpread)
    Write-Host ('first snippet  : {0}' -f $m.firstSnippet)
}
Write-Host ('notes: {0}' -f ($R.notes -join '; '))
Write-Host ('RESULT: {0}' -f $R.result)
if ($R.result -eq 'WARNINGS') { exit 1 }
exit 0