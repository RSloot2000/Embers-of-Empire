# check-duplicate-indices.ps1
# Scans a merged CK3 gene file for DUPLICATE index values WITHIN the same
# category. CK3 uses the index as the slot for weighted-random selection;
# two registers with the same index in the same category cause the game to
# randomly pick one (or ignore one), which is why priests show "random"
# clothing / missing omophorion.

param(
    [Parameter(Mandatory)][string]$GeneFile
)

$lines = Get-Content $GeneFile
$n = $lines.Count
$delta = New-Object int[] $n
$depthBefore = New-Object int[] $n
$depth = 0
for ($i = 0; $i -lt $n; $i++) {
    $depthBefore[$i] = $depth
    $delta[$i] = ([regex]::Matches($lines[$i], '\{')).Count - ([regex]::Matches($lines[$i], '\}')).Count
    $depth += $delta[$i]
}

# Track the current category (top-level accessory sub-category) by depth.
# Categories are at depth 3 (special_genes > accessory_genes > <category>).
$catStack = New-Object System.Collections.Generic.List[object]
$catStack.Add('_root')
$currentIndexes = [ordered]@{}   # categoryName -> [ordered]@{ index -> geneName }
$duplicates = [ordered]@{}

for ($i = 0; $i -lt $n; $i++) {
    $trimmed = $lines[$i].Trim()
    if ($trimmed -match '^([A-Za-z_][\w]*)\s*=\s*\{') {
        $key = $Matches[1]
        $openDepth = $depthBefore[$i]
        # pop stack to matching parent
        while ($catStack.Count -gt 1 -and $openDepth -lt ($catStack.Count - 1)) { $catStack.RemoveAt($catStack.Count - 1) }
        $category = $catStack[$catStack.Count - 1]

        if ($key -in @('special_genes','accessory_genes','morph_genes')) { $catStack.Add($key); continue }
        if ($key -in @('male','female','boy','girl','pregnant')) { continue }

        # is this a gene register? check for index block inside
        $isGene = $false
        for ($j = $i + 1; $j -lt $n; $j++) {
            if ($depthBefore[$j] -eq ($openDepth + 1)) {
                if ($lines[$j].Trim() -match '^index\s*=\s*\d+') { $isGene = $true; break }
            }
        }
        if ($isGene) {
            if (-not $duplicates.Contains($category)) { $duplicates[$category] = [ordered]@{} }
            if (-not $duplicates[$category].Contains($key)) { $duplicates[$category][$key] = [System.Collections.Generic.List[int]]::new() }
            # extract index
            for ($j = $i + 1; $j -lt $n; $j++) {
                if ($depthBefore[$j] -eq ($openDepth + 1) -and $lines[$j].Trim() -match '^index\s*=\s*(\d+)') {
                    $idx = [int]$Matches[1]
                    if ($duplicates[$category][$key].Contains($idx)) {
                        Write-Output "DUPLICATE INDEX in category '$category': register '$key' has index $idx"
                    } else {
                        $duplicates[$category][$key].Add($idx)
                    }
                    break
                }
            }
        }
    }
}

Write-Output "Scan complete: $GeneFile"
foreach ($cat in $duplicates.Keys) {
    $dupCount = 0
    foreach ($gene in $duplicates[$cat].Keys) {
        $idxs = $duplicates[$cat][$gene]
        $seen = New-Object System.Collections.Generic.HashSet[int]
        $dup = $false
        foreach ($x in $idxs) { if (-not $seen.Add($x)) { $dup = $true } }
        if ($dup) { $dupCount++ }
    }
    if ($dupCount -gt 0) {
        Write-Output "  category '$cat': $dupCount register(s) with duplicate indices"
    }
}