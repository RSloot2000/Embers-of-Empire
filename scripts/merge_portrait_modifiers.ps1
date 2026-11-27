<#
.SYNOPSIS
Merge two CK3 portrait modifier files (union of add_accessory_modifiers blocks by template name).
A = CFP+EPE compat (base), B = Reno (leading). Shared templates keep B's (Reno) version.
#>
param(
    [Parameter(Mandatory)][string]$A,
    [Parameter(Mandatory)][string]$B,
    [string]$Out,
    [switch]$AnalyzeOnly
)

function Read-Text([string]$path) {
    $raw = [System.IO.File]::ReadAllText($path)
    return $raw -replace "`r`n", "`n"
}

function Parse-PortraitFile([string]$text) {
    $lines = $text -split "`n"
    $sections = [System.Collections.Generic.List[object]]::new()

    $i = 0
    while ($i -lt $lines.Count) {
        $trimmed = $lines[$i].Trim()

        # Top-level key: `name = { ... }`
        if ($trimmed -match '^([A-Za-z_][\w]*)\s*=\s*\{') {
            $keyName = $Matches[1]
            $i++
            $metadata = [System.Collections.Generic.List[string]]::new()
            $blocks = [ordered]@{}          # subkey name -> block text
            $blockOrder = [System.Collections.Generic.List[string]]::new()

            while ($i -lt $lines.Count) {
                $trimmed = $lines[$i].Trim()

                # Top-level closing brace
                if ($trimmed -match '^\}\s*$') {
                    $i++
                    break
                }

                # Nested block: `subkey = { ... }` (covers add_accessory_modifiers AND dna_modifiers files)
                if ($trimmed -match '^([A-Za-z_][\w]*)\s*=\s*\{') {
                    $subKey = $Matches[1]
                    $depth = 1
                    $start = $i
                    $i++
                    while ($i -lt $lines.Count -and $depth -gt 0) {
                        $depth += ([regex]::Matches($lines[$i], '\{')).Count - ([regex]::Matches($lines[$i], '\}')).Count
                        $i++
                    }
                    $subLines = $lines[$start..($i - 1)]

                    # Key add_accessory_modifiers blocks by their template name (matching original behavior);
                    # key other nested blocks (e.g. headgear_base subkeys) by their subKey name.
                    if ($subKey -eq 'add_accessory_modifiers') {
                        $tplLine = $subLines | Where-Object { $_ -match '^\s*template\s*=\s*([A-Za-z_][\w]*)' } | Select-Object -First 1
                        if ($tplLine) {
                            $blockKey = ($tplLine.Trim() -split '=')[1].Trim()
                        } else {
                            $blockKey = $subKey
                        }
                    } else {
                        $blockKey = $subKey
                    }
                    $blocks[$blockKey] = ($subLines -join "`n")
                    if (-not $blockOrder.Contains($blockKey)) {
                        $blockOrder.Add($blockKey)
                    }
                    continue
                }

                # Metadata: `key = scalarvalue` (usage, priority, selection_behavior, ...)
                if ($trimmed -match '^([A-Za-z_][\w]*)\s*=\s*(.+)$') {
                    $metadata.Add($trimmed.TrimEnd())
                    $i++
                    continue
                }

                # comments / blank lines
                $i++
            }

            $sections.Add([pscustomobject]@{
                Key = $keyName
                Metadata = $metadata
                Blocks = $blocks
                BlockOrder = $blockOrder
            })
            continue
        }

        $i++
    }
    return $sections
}

# --- Main ---
$textA = Read-Text $A
$textB = Read-Text $B
$parseA = Parse-PortraitFile $textA
$parseB = Parse-PortraitFile $textB

$aKeys = @()
foreach ($s in $parseA) { foreach ($n in $s.BlockOrder) { $aKeys += "$($s.Key)/$n" } }
$bKeys = @()
foreach ($s in $parseB) { foreach ($n in $s.BlockOrder) { $bKeys += "$($s.Key)/$n" } }
$shared = @($aKeys | Where-Object { $bKeys -contains $_ })
$onlyA  = @($aKeys | Where-Object { -not ($bKeys -contains $_) })
$onlyB  = @($bKeys | Where-Object { -not ($aKeys -contains $_) })

Write-Host "=== Portrait Modifier Analysis ==="
Write-Host "  File A: $A"
Write-Host "  File B: $B"
Write-Host "  Sections: A=$($parseA.Count)  B=$($parseB.Count)"
Write-Host "  Templates: A=$($aKeys.Count)  B=$($bKeys.Count)  shared=$($shared.Count)  A-only=$($onlyA.Count)  B-only=$($onlyB.Count)"

if ($AnalyzeOnly) { return }

if (-not $Out) {
    $Out = [System.IO.Path]::GetFullPath((Join-Path (Split-Path $A -Parent) ([System.IO.Path]::GetFileName($A) + ".merged")))
}

# Build merged output
$sb = [System.Text.StringBuilder]::new()
$indent = "	"  # tab

# Merge each top-level section present in A (base); B (Reno) wins for shared subkeys
foreach ($sectionA in $parseA) {
    $sectionB = @($parseB | Where-Object { $_.Key -eq $sectionA.Key }) | Select-Object -First 1

    # Header
    [void]$sb.AppendLine("$($sectionA.Key) = {")

    # Metadata: A's first, then B's unique metadata
    foreach ($meta in $sectionA.Metadata) {
        [void]$sb.AppendLine("$indent$meta")
    }
    if ($sectionB) {
        foreach ($meta in $sectionB.Metadata) {
            if (-not ($sectionA.Metadata -contains $meta.Trim())) {
                [void]$sb.AppendLine("$indent$meta")
            }
        }
    }
    [void]$sb.AppendLine()

    # Blocks: A's (B wins for shared), then B-only
    foreach ($name in $sectionA.BlockOrder) {
        if ($sectionB -and $sectionB.Blocks.Contains($name)) {
            [void]$sb.AppendLine($sectionB.Blocks[$name])
        } else {
            [void]$sb.AppendLine($sectionA.Blocks[$name])
        }
        [void]$sb.AppendLine()
    }
    if ($sectionB) {
        foreach ($name in $sectionB.BlockOrder) {
            if (-not $sectionA.Blocks.Contains($name)) {
                [void]$sb.AppendLine($sectionB.Blocks[$name])
                [void]$sb.AppendLine()
            }
        }
    }

    # Close section
    [void]$sb.AppendLine("}")
    [void]$sb.AppendLine()
}

# Sections only in B (e.g. Reno's custom_headgear_2 second slot)
foreach ($sectionB in $parseB) {
    if (-not @($parseA | Where-Object { $_.Key -eq $sectionB.Key })) {
        [void]$sb.AppendLine("$($sectionB.Key) = {")
        foreach ($meta in $sectionB.Metadata) {
            [void]$sb.AppendLine("$indent$meta")
        }
        [void]$sb.AppendLine()
        foreach ($name in $sectionB.BlockOrder) {
            [void]$sb.AppendLine($sectionB.Blocks[$name])
            [void]$sb.AppendLine()
        }
        [void]$sb.AppendLine("}")
        [void]$sb.AppendLine()
    }
}

# Tidy: collapse 3+ newlines to 2
$output = $sb.ToString() -replace "(\n){3,}", "`n`n"

[System.IO.File]::WriteAllText($Out, $output, (New-Object System.Text.UTF8Encoding($true)))
Write-Host "Wrote merged file: $Out"
Write-Host "  total templates: $($aKeys.Count + $onlyB.Count)  (A=$($aKeys.Count), B-only appended=$($onlyB.Count))"
