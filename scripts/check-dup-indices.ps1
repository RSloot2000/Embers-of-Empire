# check-dup-indices.ps1
# Scans merged CK3 gene files for DUPLICATE index values ACROSS registers
# within the same top-level category. CK3 uses the index as the weighted-random
# slot; two registers sharing an index in the same category cause the game to
# randomly pick one (or ignore one) -> priests show "random" clothing /
# missing omophorion.

param(
    [Parameter(Mandatory)][string]$GeneDir
)

$categories = @('clothes','headgear','legwear','cloaks','special_legwear','props_left','props_right','animated_props','special_accessories_hands')

foreach ($file in Get-ChildItem -Path $GeneDir -Filter *.txt) {
    $lines = Get-Content $file.FullName
    $n = $lines.Count
    $delta = New-Object int[] $n
    $depthBefore = New-Object int[] $n
    $depth = 0
    for ($i = 0; $i -lt $n; $i++) {
        $depthBefore[$i] = $depth
        $delta[$i] = ([regex]::Matches($lines[$i], '\{')).Count - ([regex]::Matches($lines[$i], '\}')).Count
        $depth += $delta[$i]
    }

    # Actual CK3 gene file depth structure:
    #   accessory_genes  -> depthBefore 1
    #   <category>       -> depthBefore 2   (clothes, headgear, cloaks, ...)
    #   <register>       -> depthBefore 3
    #   index line       -> depthBefore 4
    $globalIdx = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[string]]]::new()
    foreach ($c in $categories) { $globalIdx[$c] = [System.Collections.Generic.List[string]]::new() }

    for ($i = 0; $i -lt $n; $i++) {
        $t = $lines[$i].Trim()
        if ($t -match '^index\s*=\s*(\d+)') {
            $idx = [int]$Matches[1]
            if ($depthBefore[$i] -ge 4) {
                # walk up to find register name (depth 3)
                $regName = ''
                for ($j = $i - 1; $j -ge 0; $j--) {
                    if ($depthBefore[$j] -eq 3 -and $lines[$j].Trim() -match '^([a-z_]+)\s*=\s*\{') {
                        $regName = $Matches[1]
                        break
                    }
                }
                # walk up to find category (depth 2) — break on first match
                $curCat = ''
                for ($j = $i - 1; $j -ge 0; $j--) {
                    if ($depthBefore[$j] -eq 2 -and $lines[$j].Trim() -match '^([a-z_]+)\s*=\s*\{') {
                        $regAtDepth2 = $Matches[1]
                        foreach ($c in $categories) {
                            if ($regAtDepth2 -eq $c) { $curCat = $c }
                        }
                        break
                    }
                }
                if ($curCat -and $regName) {
                    # A duplicate is two DIFFERENT registers sharing the same index
                    # within the same category. Key on index alone.
                    if ($globalIdx[$curCat].Contains($idx)) {
                        $firstReg = $globalIdx[$curCat][0]
                        Write-Output "DUP [$($file.Name)] cat=$curCat idx=$idx registers='$firstReg',$regName"
                    } else {
                        $globalIdx[$curCat].Add($idx)
                    }
                }
            }
        }
    }
}