# Portrait modifier merge chain: (CFP+EPE compat | CFP standalone) (A) + Reno (B).
# Reno (B) wins on conflicts. Mirrors merge_genes_chain.ps1 but for gfx/portraits files.
#
# Rule (same as genes):
#   - A portrait file qualifies for the compat patch only if Reno touches it AND
#     (CFP+EPE compat OR base CFP also touches it). Those are MERGED (Reno wins on
#     conflicts), because the compat patch must resolve the CFP/Reno conflict.
#     Source A prefers CFP+EPE compat and falls back to base CFP.
#   - Reno-only files (not in CFP+EPE and not in base CFP) are EXCLUDED: Reno
#     loads them directly, nothing else touches them, so there is no conflict to
#     resolve. Shipping them would be redundant AND harmful: the compat patch loads
#     after Reno, so a copy silently downgrades Reno's newer file (this is what
#     happened with 01_headgear_base.txt).
#   - Files in the output directory that no longer qualify are PRUNED (use -NoPrune
#     to keep them), so excluded/stale files cannot linger in the shipped mod.
#
# Usage: pwsh ./scripts/merge_portrait_chain.ps1 [-OutDir <dir>] [-SteamDir <dir>] [-NoPrune]
param(
    [string]$OutDir = "",
    [string]$SteamDir = "",
    [switch]$NoPrune
)

$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
if (-not $SteamDir) { $SteamDir = "C:\Program Files (x86)\Steam\steamapps\workshop\content\1158310" }

if (-not $OutDir) { $OutDir = Join-Path $root "other_mods\cfp-reno-compatch\gfx\portraits\portrait_modifiers" }

$mergeScript = Join-Path $PSScriptRoot "merge_portrait_modifiers.ps1"

# Source directories.
$srcCFPE = Join-Path $SteamDir "2996881191\gfx\portraits\portrait_modifiers"   # CFP+EPE compat patch (base)
$srcCFP  = Join-Path $SteamDir "2220098919\gfx\portraits\portrait_modifiers"   # CFP standalone (base)
$srcReno = Join-Path $SteamDir "3798537678\gfx\portraits\portrait_modifiers"   # Reno (leading on conflicts)

$sources = [ordered]@{ "CFP+EPE" = $srcCFPE; "CFP" = $srcCFP; "Reno" = $srcReno }
foreach ($check in $sources.GetEnumerator()) {
    if (-not (Test-Path -LiteralPath $check.Value)) {
        Write-Error "Source '$($check.Key)' not found: $($check.Value)`nSteam must have downloaded the mod, or pass -SteamDir."
        exit 1
    }
}

# Dynamically discover qualifying files: Reno AND (CFP+EPE OR base CFP).
# This picks up new files automatically without editing this script.
$files = [ordered]@{}
$excluded = [System.Collections.Generic.List[string]]::new()
foreach ($renoFile in (Get-ChildItem -LiteralPath $srcReno -Filter "*.txt")) {
    $inCFPE = Test-Path -LiteralPath (Join-Path $srcCFPE $renoFile.Name)
    $inCFP  = Test-Path -LiteralPath (Join-Path $srcCFP $renoFile.Name)
    if ($inCFPE -or $inCFP) {
        $files[$renoFile.Name] = $true
    } else {
        $excluded.Add($renoFile.Name)
    }
}

if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
}

$failures = [System.Collections.Generic.List[string]]::new()
$mergedCount = 0
foreach ($fname in $files.Keys) {
    Write-Host "`n=== Merging $fname ===" -ForegroundColor Cyan

    # Choose source A: prefer CFP+EPE compat, fall back to base CFP.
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

    # Verify braces balanced.
    $content = (Get-Content -LiteralPath $final -Raw) -replace '#[^\r\n]*', ''
    $o = ([regex]::Matches($content, '\{')).Count
    $c = ([regex]::Matches($content, '\}')).Count
    $lines = (Get-Content -LiteralPath $final | Measure-Object -Line).Lines
    $balanced = $o -eq $c
    Write-Host "  Result: ${lines} lines, braces ${o}/${c} balanced=$balanced" -ForegroundColor $(if ($balanced) { "Green" } else { "Red" })
    if (-not $balanced) { $failures.Add("$fname : unbalanced braces $o/$c") }
    $mergedCount++
}

# Prune output files that no longer qualify (Reno-only or hand-added copies).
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

# Report Reno-only files that were correctly excluded.
if ($excluded.Count -gt 0) {
    Write-Host "`n=== Reno-only files (excluded: Reno loads them directly) ===" -ForegroundColor Yellow
    foreach ($name in $excluded) { Write-Host "  SKIP: $name" }
}

Write-Host "`nDone. Merged $mergedCount file(s), excluded $($excluded.Count) Reno-only file(s), pruned $pruned. Output in: $OutDir" -ForegroundColor Cyan
if ($failures.Count -gt 0) {
    Write-Host "FAILURES:`n  $($failures -join "`n  ")" -ForegroundColor Red
    exit 1
}
