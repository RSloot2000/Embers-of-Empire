# check-portrait-refs.ps1
# Verifies that every `template = <name>` reference in the cfp-reno-compatch
# portrait modifier files resolves to a gene register defined in the merged
# gene files. Reports dangling references (which CK3 renders as the literal
# string) and missing categories.

param(
    [Parameter(Mandatory)][string]$PortraitDir,
    [Parameter(Mandatory)][string]$GeneDir
)

# Collect all defined gene register names across all gene files in $GeneDir.
$defined = [System.Collections.Generic.HashSet[string]]::new()
foreach ($gf in Get-ChildItem -Path $GeneDir -File -Filter *.txt) {
    foreach ($line in Get-Content $gf.FullName) {
        $t = $line.Trim()
        if ($t -match '^([A-Za-z_][\w]*)\s*=\s*\{') {
            $name = $Matches[1]
            # Skip top-level containers (special_genes, accessory_genes, etc.)
            if ($name -in @('special_genes','accessory_genes','morph_genes','clothes','headgear','legwear','cloaks','props_left','props_right','animated_props','special_accessories_hands','special_legwear')) {
                continue
            }
            [void]$defined.Add($name)
        }
    }
}

# Collect all `template = <name>` references in portrait modifier files.
$templates = [System.Collections.Generic.HashSet[string]]::new()
foreach ($pf in Get-ChildItem -Path $PortraitDir -Recurse -File -Filter *.txt) {
    foreach ($line in Get-Content $pf.FullName) {
        $t = $line.Trim()
        if ($t -match '^template\s*=\s*([A-Za-z_][\w]*)') {
            [void]$templates.Add($Matches[1])
        }
    }
}

# Report: templates that don't resolve to a gene register.
$dangling = @()
foreach ($tpl in $templates) {
    if (-not $defined.Contains($tpl)) {
        $dangling += $tpl
    }
}

Write-Output "=== Defined gene registers: $($defined.Count) ==="
Write-Output "=== Referenced templates: $($templates.Count) ==="
Write-Output ""
if ($dangling.Count -gt 0) {
    Write-Output "=== DANGLING templates (not defined in any gene file): $($dangling.Count) ==="
    foreach ($d in ($dangling | Sort-Object -Unique)) {
        Write-Output "  $d"
    }
} else {
    Write-Output "=== No dangling template references ==="
}

# Report: gene registers defined but never referenced by any portrait modifier.
$unused = @()
foreach ($g in ($defined | Sort-Object)) {
    if (-not $templates.Contains($g)) {
        $unused += $g
    }
}
Write-Output ""
Write-Output "=== Defined-but-unreferenced gene registers: $($unused.Count) ==="
foreach ($u in $unused) {
    Write-Output "  $u"
}