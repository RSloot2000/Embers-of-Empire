# merge_genes.ps1
# Merges two CK3 special-gene files (A = base, B = Reno) into one file.
#
# CK3 loads gene files by filename: same filename in the same directory means the
# last-loaded mod's file REPLACES the earlier one (file-level override). So when two
# mods ship the same gene filename, one mod's genes are silently lost.
#
# Merge rules:
#   - Accessory registers (blocks containing `N = <template>` ref lines, i.e.
#     clothes/headgear/legwear/cloaks/...): UNION of A's and B's refs per gender.
#     A's block is kept verbatim (comments, weights and formatting preserved) and
#     B-only refs are appended inside the matching gender block. Reno therefore
#     wins on shared entries, but CFP/EPE-only refs are NOT dropped. Whole-block
#     "B wins" here silently deletes CFP content, which is the exact bug this
#     compat patch exists to prevent.
#   - Morph/visual-trait files (files containing `morph_genes`): VERBATIM merge.
#     A's file is passed through untouched and B-only genes are inserted into the
#     matching category. Re-serialising morph genes destroys their payload
#     (`setting`/`decal`/`textures`/`blend_modes` blocks and `attribute`/`value`
#     scalars are not genes), so the file is never rebuilt from a parse tree.
#   - Everything else: shared blocks keep B's version, A-only blocks are kept,
#     B-only blocks are appended to the matching category.
#
# Usage:
#   pwsh ./scripts/merge_genes.ps1 -A <fileA> -B <fileB> -Out <mergedFile>
#   pwsh ./scripts/merge_genes.ps1 -A <fileA> -B <fileB> -AnalyzeOnly

param(
    [Parameter(Mandatory)][string]$A,
    [Parameter(Mandatory)][string]$B,
    [string]$Out,
    [switch]$AnalyzeOnly
)

function Read-Text([string]$path) {
    $raw = [System.IO.File]::ReadAllText($path)
    return ($raw -replace "`r`n", "`n")
}

$CATS = @('special_genes','accessory_genes','morph_genes','clothes','headgear','legwear')
$GENDER_RE = '^\s*(male|female|boy|girl|pregnant)\s*=\s*\{'
$REF_RE = '^\s*(\d+)\s*=\s*([A-Za-z_][\w]*)'

function Get-BlockEnd([string[]]$lines, [int]$start) {
    $d = 0
    for ($j = $start; $j -lt $lines.Count; $j++) {
        $d += ([regex]::Matches($lines[$j], '\{')).Count - ([regex]::Matches($lines[$j], '\}')).Count
        if ($d -eq 0) { return $j }
    }
    return $lines.Count - 1
}

# Parse a gene file into a tree of category nodes + gene info.
# Returns @{
#   Root = node
#   Genes = [ordered]@{ geneName = @{ Raw; Refs=[ordered]@{g->[ordered]@{ref->w}};
#                                    GenderRaw=[ordered]@{g->rawText};
#                                    IsCloth; Index; Aliases; Path } }
# }
# A node = @{ Name; Children=[ordered]@{}; Genes=[ordered]@{} ; Path=<string[]> }
function Parse-GeneFile([string]$text) {
    $lines = $text -split "`n"
    $n = $lines.Count
    $delta = New-Object int[] $n
    $depthBefore = New-Object int[] $n
    $depth = 0
    for ($i = 0; $i -lt $n; $i++) {
        $depthBefore[$i] = $depth
        $delta[$i] = ([regex]::Matches($lines[$i], '\{')).Count - ([regex]::Matches($lines[$i], '\}')).Count
        $depth += $delta[$i]
    }

    $root = @{ Name = '_root'; Children = [ordered]@{}; Genes = [ordered]@{}; Path = @() }
    $stack = New-Object System.Collections.Generic.List[object]
    $stack.Add($root)
    $genes = [ordered]@{}

    for ($i = 0; $i -lt $n; $i++) {
        $trimmed = $lines[$i].Trim()
        if ($trimmed -notmatch '^([A-Za-z_][\w]*)\s*=\s*\{') { continue }
        $key = $Matches[1]
        $openDepth = $depthBefore[$i]
        $childDepth = $openDepth + 1
        $end = Get-BlockEnd $lines $i

        # pop stack to the right parent (depth <= openDepth)
        while ($stack.Count -gt 1 -and $depthBefore[$i] -lt (Get-NodeDepth $stack[$stack.Count-1])) { $stack.RemoveAt($stack.Count - 1) }
        $parent = $stack[$stack.Count - 1]

        if ($key -in $CATS) {
            $node = @{ Name = $key; Children = [ordered]@{}; Genes = [ordered]@{}; Path = ($parent.Path + $key) }
            $parent.Children[$key] = $node
            $stack.Add($node)
            continue
        }

        # is it a gene/register? A register has a gender block, an `index = N`, or
        # `N = <template>` refs as direct children. Registers such as
        # `no_clothes_hood = { index = 0 }` have no gender block at all, and treating
        # them as wrapper categories emits them empty and drops their index, which
        # makes CK3 reject the whole accessory group:
        # "invalid index for accessory group [clothes_hoods:no_clothes_hood]".
        $isGene = $false
        for ($j = $i + 1; $j -lt $end; $j++) {
            if ($depthBefore[$j] -ne $childDepth) { continue }
            $jt = $lines[$j].Trim()
            if ($jt -match $GENDER_RE -or $jt -match '^index\s*=\s*\d+' -or $jt -match $REF_RE) { $isGene = $true; break }
        }
        if (-not $isGene) {
            # Skip gender blocks (male, female, boy, girl, pregnant) - they're not categories
            if ($key -in @('male','female','boy','girl','pregnant')) { continue }
            # Not a gene -> treat as a category node (e.g. cloaks, props_left, props_right,
            # animated_props, special_legwear - any section that wraps genes but isn't in $CATS)
            $node = @{ Name = $key; Children = [ordered]@{}; Genes = [ordered]@{}; Path = ($parent.Path + $key) }
            $parent.Children[$key] = $node
            $stack.Add($node)
            continue
        }
        # Gene identity is path-qualified. The same accessory name legitimately appears in
        # several registers (e.g. `no_props` in props_left AND props_right, `no_headgear` in
        # two headgear registers, `mena_royalty`/`ep2_falcon_peregrine` in two registers).
        # Keying by bare name drops every register after the first (so props_right loses its
        # `no_props`), and a dropped accessory's inner `male = {...}` blocks would otherwise be
        # re-scanned as top-level genes -> orphaned gender blocks and "Unexpected token: male"
        # parse errors. Advancing $i past a true in-register duplicate prevents that orphaning.
        $qkey = (($parent.Path) -join '/') + '|' + $key
        if ($genes.Contains($qkey)) { $i = $end; continue }

        $cat = $parent
        $refs = [ordered]@{}; $genderRaw = [ordered]@{}; $isCloth = $false; $index = $null; $aliases = [ordered]@{}
        $j = $i + 1
        while ($j -lt $end) {
            if ($depthBefore[$j] -ne $childDepth) { $j++; continue }
            $ct = $lines[$j].Trim()
            if ($ct -match '^index\s*=\s*(\d+)') { $index = [int]$Matches[1]; $j++ }
            elseif ($ct -match '^([A-Za-z_][\w]*)\s*=\s*\{') {
                $gname = $Matches[1]
                $gend = Get-BlockEnd $lines $j
                $grefs = [ordered]@{}
                for ($k = $j + 1; $k -lt $gend; $k++) {
                    $rt = $lines[$k].Trim()
                    if ($rt -match $REF_RE) { $grefs[$Matches[2]] = [int]$Matches[1]; $isCloth = $true }
                }
                $refs[$gname] = $grefs
                $genderRaw[$gname] = ($lines[$j..$gend]) -join "`n"
                $j = $gend + 1
            }
            elseif ($ct -match '^([A-Za-z_][\w]*)\s*=\s*([A-Za-z_][\w]*)\s*$') { $aliases[$Matches[1]] = $Matches[2]; $j++ }
            else { $j++ }
        }
        $raw = ($lines[$i..$end]) -join "`n"
        $genes[$qkey] = @{ Raw = $raw; Refs = $refs; GenderRaw = $genderRaw; IsCloth = $isCloth; Index = $index; Aliases = $aliases; Path = $parent.Path }
        $cat.Genes[$qkey] = $true
        $i = $end
    }
    return @{ Root = $root; Genes = $genes }
}

function Get-NodeDepth($node) { return $node.Path.Count }

# Union-merge one shared accessory register: keep A's raw block verbatim (comments,
# weights, formatting) and append B-only refs inside the matching gender block.
function Merge-AccessoryGene($ga, $gb) {
    $aLines = New-Object System.Collections.Generic.List[string]
    foreach ($l in ($ga.Raw -split "`n")) { [void]$aLines.Add($l) }

    # relative depth of every line inside A's block (0 = the `name = {` line)
    $rel = New-Object int[] $aLines.Count
    $d = 0
    for ($i = 0; $i -lt $aLines.Count; $i++) {
        $rel[$i] = $d
        $d += ([regex]::Matches($aLines[$i], '\{')).Count - ([regex]::Matches($aLines[$i], '\}')).Count
    }
    $closeIdx = $aLines.Count - 1

    # B-only gender blocks / aliases go just before the register's closing brace
    $tail = New-Object System.Collections.Generic.List[string]
    foreach ($g in $gb.Refs.Keys) {
        if ($ga.Refs.Contains($g)) { continue }
        foreach ($l in ($gb.GenderRaw[$g] -split "`n")) { [void]$tail.Add($l) }
    }
    foreach ($al in $gb.Aliases.Keys) {
        if ($ga.Aliases.Contains($al) -and $ga.Aliases[$al] -eq $gb.Aliases[$al]) { continue }
        if (-not $ga.Aliases.Contains($al)) { [void]$tail.Add("`t`t`t$al = $($gb.Aliases[$al])") }
    }

    # B-only refs for genders that exist in A
    for ($i = 0; $i -lt $aLines.Count; $i++) {
        $t = $aLines[$i].Trim()
        if ($rel[$i] -ne 1) { continue }
        if ($t -notmatch '^(male|female|boy|girl|pregnant)\s*=\s*\{') { continue }
        $gender = $Matches[1]
        # The closing brace of a block opened at relative depth R sits at relative
        # depth R + 1 (the depth recorded for that line still includes the opening).
        $closeRel = $rel[$i] + 1
        $gClose = -1
        for ($j = $i + 1; $j -lt $aLines.Count; $j++) {
            if ($rel[$j] -eq $closeRel -and $aLines[$j].Trim() -match '^\}') { $gClose = $j; break }
        }
        if ($gClose -lt 0) { continue }
        if (-not $gb.Refs.Contains($gender)) { continue }
        $extra = New-Object System.Collections.Generic.List[string]
        $indent = "`t`t`t`t"
        foreach ($l in ($aLines[($i + 1)..($gClose - 1)])) {
            if ($l.Trim() -match $REF_RE) { $indent = ($l -replace '^(\s*).*$', '$1'); break }
        }
        $bGenderLines = $gb.GenderRaw[$gender] -split "`n"
        for ($k = 1; $k -lt ($bGenderLines.Count - 1); $k++) {
            $bl = $bGenderLines[$k]
            if ($bl.Trim() -notmatch $REF_RE) { continue }
            if ($ga.Refs[$gender].Contains($Matches[2])) { continue }
            [void]$extra.Add($indent + $bl.Trim())
        }
        foreach ($l in $extra) { $aLines.Insert($gClose, $l); $gClose++; $closeIdx++ }
        if ($extra.Count -gt 0) {
            # indices below the insertion point shifted; recompute relative depths
            $rel = New-Object int[] $aLines.Count
            $d = 0
            for ($m = 0; $m -lt $aLines.Count; $m++) {
                $rel[$m] = $d
                $d += ([regex]::Matches($aLines[$m], '\{')).Count - ([regex]::Matches($aLines[$m], '\}')).Count
            }
        }
        $i = $gClose
    }

    foreach ($l in $tail) { $aLines.Insert($closeIdx, $l); $closeIdx++ }
    return ($aLines -join "`n")
}

# ---- verbatim merge for morph/visual-trait files ----
# A's file is passed through untouched; B-only genes are inserted into the matching
# category. Morph gene payloads (setting/decal/textures/blend_modes, attribute/value
# scalars) must never be rebuilt from a parse tree.
function Merge-Verbatim([string]$textA, [string]$textB, [ref]$report) {
    $linesA = $textA -split "`n"

    # Direct child blocks (name -> start/end) of the block opened at $openIdx.
    # Scanning starts AFTER the opening line: including it would register the block
    # as its own child, which makes the wrapper recursion below never terminate.
    function Get-ChildBlocks([string[]]$lines, [int]$openIdx) {
        $map = [ordered]@{}
        $d = 1
        $i = $openIdx + 1
        while ($i -lt $lines.Count) {
            if ($d -eq 0) { break }
            if ($d -eq 1 -and $lines[$i].Trim() -match '^([A-Za-z_]\w*)\s*=\s*\{') {
                $name = $Matches[1]
                $end = Get-BlockEnd $lines $i
                if (-not $map.Contains($name)) { $map[$name] = @{ Start = $i; End = $end } }
                $i = $end + 1
                continue
            }
            $d += ([regex]::Matches($lines[$i], '\{')).Count - ([regex]::Matches($lines[$i], '\}')).Count
            $i++
        }
        return $map
    }

    function Find-BlockIndex([string[]]$lines, [string]$name) {
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i].Trim() -match ('^' + [regex]::Escape($name) + '\s*=\s*\{')) { return $i }
        }
        return -1
    }

    $aSpecial = Find-BlockIndex $linesA 'special_genes'
    if ($aSpecial -lt 0) { return $textA }
    $aCats = Get-ChildBlocks $linesA $aSpecial

    $linesB = $textB -split "`n"
    $bSpecial = Find-BlockIndex $linesB 'special_genes'
    if ($bSpecial -lt 0) { return $textA }
    $bCats = Get-ChildBlocks $linesB $bSpecial

    $insertions = New-Object System.Collections.Generic.List[object]
    $added = New-Object System.Collections.Generic.List[string]

    # A block is a wrapper (more categories) when none of its DIRECT children are
    # `N = <template>` refs or gender blocks; such blocks are recursed into instead
    # of compared whole.
    function Test-IsWrapperBlock([string[]]$lines, $span) {
        $d = 0
        for ($k = $span.Start; $k -le $span.End; $k++) {
            $t = $lines[$k].Trim()
            if ($d -eq 1) {
                if ($t -match '^\d+\s*=\s*[A-Za-z_]') { return $false }
                if ($t -match '^(male|female|boy|girl|pregnant)\s*=\s*\{') { return $false }
            }
            $d += ([regex]::Matches($lines[$k], '\{')).Count - ([regex]::Matches($lines[$k], '\}')).Count
        }
        return $true
    }

    # Compare the children of two blocks that share a path; append B-only children and
    # recurse into shared wrapper children. Indices stay in A's coordinate space.
    function Merge-NodePair([string[]]$la, $aSpan, [string[]]$lb, $bSpan, [string]$label, [int]$depth = 0) {
        if ($depth -gt 8) { return }
        $aKids = Get-ChildBlocks $la $aSpan.Start
        $bKids = Get-ChildBlocks $lb $bSpan.Start
        $pending = New-Object System.Collections.Generic.List[string]
        foreach ($g in $bKids.Keys) {
            if ($aKids.Contains($g)) {
                if (Test-IsWrapperBlock $la $aKids[$g]) {
                    Merge-NodePair $la $aKids[$g] $lb $bKids[$g] "$label/$g" ($depth + 1)
                }
                continue
            }
            foreach ($l in $lb[$bKids[$g].Start..$bKids[$g].End]) { [void]$pending.Add($l) }
            $added.Add("$label/$g")
        }
        if ($pending.Count -gt 0) {
            [void]$insertions.Add(@{ Index = $aSpan.End; Lines = $pending })
        }
    }

    foreach ($cat in $bCats.Keys) {
        $bCat = $bCats[$cat]
        if (-not $aCats.Contains($cat)) {
            # whole category is B-only: append before special_genes closes
            $whole = $linesB[$bCat.Start..$bCat.End]
            $lastEnd = 0
            foreach ($c in $aCats.Keys) { if ($aCats[$c].End -gt $lastEnd) { $lastEnd = $aCats[$c].End } }
            [void]$insertions.Add(@{ Index = $lastEnd; Lines = $whole })
            $added.Add("$cat/* (whole category)")
            continue
        }
        Merge-NodePair $linesA $aCats[$cat] $linesB $bCats[$cat] $cat
    }

    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in $linesA) { [void]$out.Add($l) }
    foreach ($ins in ($insertions | Sort-Object -Property @{ Expression = { $_.Index } } -Descending)) {
        $at = $ins.Index
        for ($k = $ins.Lines.Count - 1; $k -ge 0; $k--) { $out.Insert($at, $ins.Lines[$k]) }
    }

    $report.Value = $added
    return (($out -join "`n") -replace "`n{3,}", "`n`n")
}

# ---- main ----
$textA = Read-Text $A
$textB = Read-Text $B

# Morph/visual-trait files: verbatim structural merge (never re-serialised).
if ($textA -match '(?m)^\s*morph_genes\s*=\s*\{' -or $textB -match '(?m)^\s*morph_genes\s*=\s*\{') {
    $added = @()
    $merged = Merge-Verbatim $textA $textB ([ref]$added)
    Write-Host "=== $(Split-Path $A -Leaf) ===  (morph file: verbatim merge)"
    if ($added.Count -gt 0) {
        Write-Host "  B-only genes appended:"
        $added | ForEach-Object { Write-Host "    $_" }
    } else {
        Write-Host "  no B-only genes; A passed through unchanged"
    }
    if ($AnalyzeOnly) { return }
    if (-not $Out) { $Out = (Join-Path (Split-Path $A -Parent) ((Split-Path $A -Leaf) + ".merged")) }
    $Out = [System.IO.Path]::GetFullPath($Out)
    [System.IO.File]::WriteAllText($Out, $merged, (New-Object System.Text.UTF8Encoding($true)))
    $balanced = (([regex]::Matches(($merged -replace '#[^\r\n]*',''), '\{')).Count -eq ([regex]::Matches(($merged -replace '#[^\r\n]*',''), '\}')).Count)
    Write-Host ""
    Write-Host "Wrote merged file: $Out"
    Write-Host "  appended genes: $($added.Count)  braces balanced=$balanced"
    if (-not $balanced) { exit 1 }
    return
}

$parseA = Parse-GeneFile $textA
$parseB = Parse-GeneFile $textB
$allA = $parseA.Genes
$allB = $parseB.Genes

$shared=@(); $identical=@(); $different=@(); $aOnly=@(); $bOnly=@(); $union=@()
foreach ($k in $allA.Keys) { if ($allB.Contains($k)) { $shared += $k } else { $aOnly += $k } }
foreach ($k in $allB.Keys) { if (-not $allA.Contains($k)) { $bOnly += $k } }
foreach ($k in $shared) {
    $ga = $allA[$k]; $gb = $allB[$k]
    if ($ga.IsCloth -and $gb.IsCloth) {
        $same = $true
        foreach ($g in $ga.Refs.Keys) {
            if (-not $gb.Refs.Contains($g)) { $same=$false; break }
            foreach ($r in $ga.Refs[$g].Keys) { if (-not $gb.Refs[$g].Contains($r)) { $same=$false; break } }
            if (-not $same) { break }
        }
        if ($same) { foreach ($g in $gb.Refs.Keys) { if (-not $ga.Refs.Contains($g)) { $same=$false; break }; foreach ($r in $gb.Refs[$g].Keys) { if (-not $ga.Refs.Contains($r)) { $same=$false; break } } } }
        if ($same) { $identical += $k } else { $different += $k; $union += $k }
    }
    else {
        if (($ga.Index -eq $gb.Index) -and ($ga.Refs.Count -eq $gb.Refs.Count)) { $identical += $k } else { $different += $k }
    }
}

Write-Host "=== $(Split-Path $A -Leaf) ==="
Write-Host "  genes: $($allA.Count)"
Write-Host "=== $(Split-Path $B -Leaf) ==="
Write-Host "  genes: $($allB.Count)"
Write-Host "shared: $($shared.Count)  (identical: $($identical.Count), different: $($different.Count))"
Write-Host "A-only: $($aOnly.Count)"
Write-Host "B-only: $($bOnly.Count)"
if ($union.Count -gt 0) {
    Write-Host ""
    Write-Host "  shared accessory genes (UNION of refs, B wins shared entries):"
    $union | Select-Object -First 40 | ForEach-Object {
        $ga = $allA[$_]; $gb = $allB[$_]
        $aCount = 0; $bCount = 0
        foreach ($g in $ga.Refs.Keys) { $aCount += $ga.Refs[$g].Count }
        foreach ($g in $gb.Refs.Keys) { $bCount += $gb.Refs[$g].Count }
        Write-Host "    $_  A=$aCount B=$bCount"
    }
    if ($union.Count -gt 40) { Write-Host "    ... ($($union.Count) total)" }
}
$other = @($different | Where-Object { $union -notcontains $_ })
if ($other.Count -gt 0) {
    Write-Host ""
    Write-Host "  shared non-accessory genes (B-wins):"
    $other | Select-Object -First 20 | ForEach-Object { Write-Host "    $_  [B-wins]" }
    if ($other.Count -gt 20) { Write-Host "    ... ($($other.Count) total)" }
}
if ($bOnly.Count -gt 0) {
    Write-Host ""
    Write-Host "  B-only (appended):"
    $bOnly | ForEach-Object { Write-Host "    $_  [cat: $($allB[$_].Path -join ' > ')]" }
}

if ($AnalyzeOnly) { return }

# Build merged gene list per leaf category (in A's tree order).
# A leaf category = a node that has genes.
$mergedByPath = [ordered]@{}   # pathString -> [ordered]@{ geneName -> textBlock }
function Join-PathStr([string[]]$p) { return ($p -join ' > ') }

# Walk A's tree in order, collecting leaf categories and their merged genes.
$leafOrder = New-Object System.Collections.Generic.List[object]
function Walk-Node($node) {
    foreach ($child in $node.Children.Keys) {
        Walk-Node $node.Children[$child]
    }
    if ($node.Genes.Count -gt 0) {
        $script:leafOrder.Add($node)
    }
}
Walk-Node $parseA.Root

foreach ($leaf in $leafOrder) {
    $ps = Join-PathStr $leaf.Path
    $mergedByPath[$ps] = [ordered]@{}
    # A's genes in order; B (Reno) wins for shared genes
    foreach ($k in $leaf.Genes.Keys) {
        if ($allB.Contains($k)) {
            $ga = $allA[$k]; $gb = $allB[$k]
            if ($ga.IsCloth -and $gb.IsCloth) {
                $mergedByPath[$ps][$k] = Merge-AccessoryGene $ga $gb
            } else {
                $mergedByPath[$ps][$k] = $gb.Raw
            }
        }
        else {
            $mergedByPath[$ps][$k] = $allA[$k].Raw
        }
    }
    # B-only genes for this path, in B's order
    foreach ($k in $allB.Keys) {
        if ((-not $allA.Contains($k)) -and ((Join-PathStr $allB[$k].Path) -eq $ps)) {
            $mergedByPath[$ps][$k] = $allB[$k].Raw
        }
    }
}

# ---- post-merge: fix duplicate indices within each leaf category ----
# CK3 selects a gene by weighted-random INDEX within a category. Two genes sharing
# the same index in the same category collide (the game randomly picks one), which
# produces "random clothing" and "missing omophorion". Detect those collisions here
# and reassign the duplicate (non-first) genes to the lowest FREE index in the
# category, so every gene gets a unique index. This makes the merge robust against
# future index collisions instead of requiring one-off manual edits.
function Get-GeneIndex([string]$raw) {
    foreach ($line in ($raw -split "`n")) {
        if ($line -match '^(\s*)index\s*=\s*(\d+)') { return [int]$Matches[2] }
    }
    return $null
}
function Set-GeneIndex([string]$raw, [int]$newIndex) {
    $lines = $raw -split "`n"
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^(\s*)index\s*=\s*\d+') {
            $lines[$i] = $Matches[1] + "index = $newIndex"
            break
        }
    }
    return ($lines -join "`n")
}

$dupTotal = 0
foreach ($ps in $mergedByPath.Keys) {
    $genes = $mergedByPath[$ps]
    $byIndex = [System.Collections.Generic.Dictionary[int, System.Collections.Generic.List[string]]]::new()
    foreach ($gname in $genes.Keys) {
        $idx = Get-GeneIndex $genes[$gname]
        if ($null -eq $idx) { continue }
        if (-not $byIndex.ContainsKey($idx)) { $byIndex[$idx] = New-Object System.Collections.Generic.List[string] }
        $byIndex[$idx].Add($gname)
    }
    if ($byIndex.Count -eq 0) { continue }
    $used = @{}
    foreach ($idx in $byIndex.Keys) { $used[[string]$idx] = $true }
    # smallest free indices in this category (not used by any gene here)
    $free = New-Object System.Collections.Generic.List[int]
    $probe = 0
    while ($probe -lt 100000) {
        if (-not $used.ContainsKey([string]$probe)) { [void]$free.Add($probe) }
        $probe++
    }
    $freePtr = 0
    foreach ($idx in $byIndex.Keys) {
        $names = $byIndex[$idx]
        if ($names.Count -le 1) { continue }
        for ($k = 1; $k -lt $names.Count; $k++) {
            $gname = $names[$k]
            $newIdx = $free[$freePtr]; $freePtr++
            $genes[$gname] = Set-GeneIndex $genes[$gname] $newIdx
            Write-Host "    DUP[$ps] idx=$idx -> $gname reassigned $idx -> $newIdx"
            $dupTotal++
        }
    }
}
if ($dupTotal -gt 0) {
    Write-Host "Reassigned $dupTotal duplicate index(es) to free spots."
}

# Serialize the tree.
function Emit-Node($node, [int]$indent) {
    $pad = ' ' * (4 * $indent)
    $sb = New-Object System.Text.StringBuilder
    if ($node.Name -ne '_root') {
        [void]$sb.AppendLine("$pad$($node.Name) = {")
    }
    foreach ($child in $node.Children.Keys) {
        $childOut = Emit-Node $node.Children[$child] ($indent + 1)
        [void]$sb.Append($childOut)
    }
    $ps = Join-PathStr $node.Path
    if ($mergedByPath.Contains($ps)) {
        foreach ($k in $mergedByPath[$ps].Keys) {
            $block = $mergedByPath[$ps][$k]
            [void]$sb.AppendLine("")
            [void]$sb.Append($block)
            [void]$sb.AppendLine("")
        }
    }
    if ($node.Name -ne '_root') {
        [void]$sb.AppendLine("$pad}")
    }
    return $sb.ToString()
}

$outText = Emit-Node $parseA.Root 0
# tidy: collapse 3+ blank lines to 1, trim trailing blank
$outText = ($outText -replace "`n{3,}", "`n`n").TrimEnd() + "`n"

if (-not $Out) { $Out = (Join-Path (Split-Path $A -Parent) ((Split-Path $A -Leaf) + ".merged")) }
$Out = [System.IO.Path]::GetFullPath($Out)
[System.IO.File]::WriteAllText($Out, $outText, (New-Object System.Text.UTF8Encoding($true)))
$total = $allA.Count + $bOnly.Count
Write-Host ""
Write-Host "Wrote merged file: $Out"
Write-Host "  total genes: $total  (A=$($allA.Count), B-only appended=$($bOnly.Count), accessory unions=$($union.Count), B-wins=$($other.Count))"
