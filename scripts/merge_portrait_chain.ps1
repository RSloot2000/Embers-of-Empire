# portrait modifier merge chain: CFP+EPE compat / base CFP (A) + Reno (B). Reno (B)
# wins on conflicts. Mirrors merge_genes_chain.ps1 but for gfx/portraits files.
#
# Rule (same as genes):
#   - A portrait file qualifies for the compat patch only if Reno touches it AND
#     (CFP+EPE compat OR base CFP also touches it). Those are MERGED (Reno wins on
#     conflicts), because the compat patch must resolve the CFP/Reno conflict.
#   - Reno-only files (not in CFP+EPE and not in base CFP) are EXCLUDED: Reno
#     loads them directly, nothing else touches them, so there is no conflict to
#     resolve. Shipping them would be redundant.
#
# Usage: pwsh ./scripts/merge_portrait_chain.ps1 [-OutDir <dir>]
param(
    [string]$OutDir = ""
)

$root = "c:\Users\ruben\Desktop\EoE_mod_dev\EoE+compatches"
$ws   = "C:\Program Files (x86)\Steam\steamapps\workshop\content\1158310"

if (-not $OutDir) { $OutDir = "$root\other_mods\cfp-reno-compatch\gfx\portraits\portrait_modifiers" }

$mergeScript = "$root\scripts\merge_portrait_modifiers.ps1"

# Source directories.
$srcCFPE = "$ws\2996881191\gfx\portraits\portrait_modifiers"   # CFP+EPE compat patch (base)
$srcCFP  = "$ws\2220098919\gfx\portraits\portrait_modifiers"   # CFP standalone (base)
$srcReno = "$ws\3798537678\gfx\portraits\portrait_modifiers"   # Reno (leading on conflicts)

# Dynamically discover qualifying files: Reno AND (CFP+EPE OR base CFP).
# This picks up new files automatically without editing this script.
$files = [ordered]@{}
foreach ($renoFile in (Get-ChildItem $srcReno -Filter "*.txt")) {
    $inCFPE = Test-Path (Join-Path $srcCFPE $renoFile.Name)
    $inCFP  = Test-Path (Join-Path $srcCFP $renoFile.Name)
    if ($inCFPE -or $inCFP) {
        $files[$renoFile.Name] = $true
    }
}

$mergedCount = 0
$skippedCount = 0
foreach ($fname in $files.Keys) {
    Write-Host "`n=== Merging $fname ===" -ForegroundColor Cyan

    # Choose source A: prefer CFP+EPE compat, fall back to base CFP.
    if (Test-Path (Join-Path $srcCFPE $fname)) {
        $a = Join-Path $srcCFPE $fname
        $aLabel = "CFP+EPE"
    } else {
        $a = Join-Path $srcCFP $fname
        $aLabel = "base CFP"
    }
    $b = Join-Path $srcReno $fname
    $final = Join-Path $OutDir $fname

    Write-Host "  $aLabel (A) + Reno (B) -> $final"
    $mergeOut = pwsh -NoProfile -File $mergeScript -A $a -B $b -Out $final
    Write-Host "  $mergeOut"

    # Verify braces balanced.
    $content = (Get-Content $final -Raw) -replace '#[^\r\n]*',''
    $o = ([regex]::Matches($content,'\{')).Count
    $c = ([regex]::Matches($content,'\}')).Count
    $lines = (Get-Content $final | Measure-Object -Line).Lines
    $balanced = $o -eq $c
    Write-Host "  Result: ${lines} lines, braces ${o}/${c} balanced=$balanced" -ForegroundColor $(if ($balanced) { "Green" } else { "Red" })
    $mergedCount++
}

# Report Reno-only files that were correctly excluded.
Write-Host "`n=== Reno-only files (excluded: Reno loads them directly) ===" -ForegroundColor Yellow
foreach ($renoFile in (Get-ChildItem $srcReno -Filter "*.txt")) {
    $inCFPE = Test-Path (Join-Path $srcCFPE $renoFile.Name)
    $inCFP  = Test-Path (Join-Path $srcCFP $renoFile.Name)
    if (-not $inCFPE -and -not $inCFP) {
        Write-Host "  SKIP: $($renoFile.Name)"
        $skippedCount++
    }
}

Write-Host "`nDone. Merged $mergedCount file(s), excluded $skippedCount Reno-only file(s). Output in: $OutDir" -ForegroundColor Cyan
