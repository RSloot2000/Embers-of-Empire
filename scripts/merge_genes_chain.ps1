# Merge chain for common/genes: (CFP+EPE compat | CFP standalone) (A) + Reno (B).
# Reno (B) wins on conflicts.
#
# The CFP+EPE compat patch (2996881191) is a complete standalone mod that already
# contains the merged base-game + CFP + EPE content, so we do not merge
# game/CFP/EPE separately.
#
# Rule (mirrors merge_portrait_chain.ps1):
#   - A gene file qualifies only if Reno touches it AND (CFP+EPE compat OR base CFP
#     also touches it). Those are MERGED (Reno wins on conflicts), because the
#     compat patch must resolve the CFP/Reno conflict. Source A prefers CFP+EPE
#     compat and falls back to base CFP.
#   - Files Reno does not touch are EXCLUDED: they load from CFP/EPE directly and
#     shipping a copy would override the live file and go stale.
#   - Files in the output directory that no longer qualify are PRUNED (use -NoPrune
#     to keep them). Without pruning, a file that stops qualifying (or a hand-added
#     copy) is silently shipped forever and overrides the newer upstream version.
#
# Usage: pwsh ./scripts/merge_genes_chain.ps1 [-OutDir <dir>] [-SteamDir <dir>] [-NoPrune]
param(
    [string]$OutDir = "",
    [string]$SteamDir = "",
    [switch]$NoPrune
)

$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
if (-not $SteamDir) { $SteamDir = "C:\Program Files (x86)\Steam\steamapps\workshop\content\1158310" }

if (-not $OutDir) { $OutDir = Join-Path $root "other_mods\cfp-reno-compatch\common\genes" }

$mergeScript = Join-Path $PSScriptRoot "merge_genes.ps1"

# Source directories: A = CFP+EPE compat (preferred) / CFP standalone (fallback),
# B = Reno (leading on conflicts).
$srcCFPE = Join-Path $SteamDir "2996881191\common\genes"
$srcCFP  = Join-Path $SteamDir "2220098919\common\genes"
$srcReno = Join-Path $SteamDir "3798537678\common\genes"

$sources = [ordered]@{ "CFP+EPE" = $srcCFPE; "CFP" = $srcCFP; "Reno" = $srcReno }
foreach ($check in $sources.GetEnumerator()) {
    if (-not (Test-Path -LiteralPath $check.Value)) {
        Write-Error "Source '$($check.Key)' not found: $($check.Value)`nSteam must have downloaded the mod, or pass -SteamDir."
        exit 1
    }
}

# Qualifying files: Reno AND (CFP+EPE OR base CFP). Discovered dynamically so new
# upstream files are picked up without editing this script.
$files = [ordered]@{}
foreach ($renoFile in (Get-ChildItem -LiteralPath $srcReno -Filter "*.txt")) {
    $inCFPE = Test-Path -LiteralPath (Join-Path $srcCFPE $renoFile.Name)
    $inCFP  = Test-Path -LiteralPath (Join-Path $srcCFP $renoFile.Name)
    if ($inCFPE -or $inCFP) { $files[$renoFile.Name] = $true }
}

if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
}

$failures = [System.Collections.Generic.List[string]]::new()
$mergedCount = 0
foreach ($fname in $files.Keys) {
    Write-Host "`n=== Merging $fname ===" -ForegroundColor Cyan

    if (Test-Path -LiteralPath (Join-Path $srcCFPE $fname)) {
        $a = Join-Path $srcCFPE $fname
        $aLabel = "CFP+EPE"
    } else {
        $a = Join-Path $srcCFP $fname
        $aLabel = "base CFP"
    }
    $b = Join-Path $srcReno $fname
    $final = Join-Path $OutDir $fname

    Write-Host "  $aLabel (A) + Reno (B) -> $final"
    pwsh -NoProfile -File $mergeScript -A $a -B $b -Out $final
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  ENGINE FAILED (exit $LASTEXITCODE)" -ForegroundColor Red
        $failures.Add("$fname : merge engine exit $LASTEXITCODE")
        continue
    }

    # Verify braces balanced (comments stripped so `{`/`}` inside comments do not count).
    $content = (Get-Content -LiteralPath $final -Raw) -replace '#[^\r\n]*', ''
    $o = ([regex]::Matches($content, '\{')).Count
    $c = ([regex]::Matches($content, '\}')).Count
    $lines = (Get-Content -LiteralPath $final | Measure-Object -Line).Lines
    $balanced = $o -eq $c
    Write-Host "  Result: ${lines} lines, braces ${o}/${c} balanced=$balanced" -ForegroundColor $(if ($balanced) { "Green" } else { "Red" })
    if (-not $balanced) { $failures.Add("$fname : unbalanced braces $o/$c") }
    $mergedCount++
}

# Prune output files that no longer qualify.
$pruned = 0
if (-not $NoPrune) {
    foreach ($existing in (Get-ChildItem -LiteralPath $OutDir -Filter "*.txt")) {
        if (-not $files.Contains($existing.Name)) {
            Remove-Item -LiteralPath $existing.FullName -Force
            Write-Host "  PRUNE: $($existing.Name) (no longer qualifying)" -ForegroundColor Yellow
            $pruned++
        }
    }
}

Write-Host "`nDone. Merged $mergedCount file(s), pruned $pruned. Output in: $OutDir" -ForegroundColor Cyan
if ($failures.Count -gt 0) {
    Write-Host "FAILURES:`n  $($failures -join "`n  ")" -ForegroundColor Red
    exit 1
}
