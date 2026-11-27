$ErrorActionPreference = 'Stop'
$patch = "C:\Users\ruben\Desktop\EoE_mod_dev\EoE+compatches\other_mods\cfp-reno-compatch"
$pmDir = Join-Path $patch 'gfx/portraits/portrait_modifiers'
$byReg = @{}
$curReg = $null
foreach ($f in Get-ChildItem $pmDir -Filter *.txt) {
    $lines = Get-Content $f.FullName
    foreach ($line in $lines) {
        if ($line -match '^\s*gene\s*=\s*(\S+)\s*$') {
            $curReg = $Matches[1]
            if (-not $byReg[$curReg]) { $byReg[$curReg] = [System.Collections.Generic.List[string]]::new() }
        }
        elseif ($line -match '^\s*template\s*=\s*(\S+)\s*$') {
            $tmpl = $Matches[1]
            if ($curReg -and -not ($byReg[$curReg] -contains $tmpl)) { $byReg[$curReg].Add($tmpl) }
        }
    }
}
$out = @()
foreach ($reg in ($byReg.Keys | Sort-Object)) {
    $out += "[$reg] ($($byReg[$reg].Count))"
    $out += ("   " + ($byReg[$reg] -join ', '))
}
[IO.File]::WriteAllLines("C:\Users\ruben\Desktop\EoE_mod_dev\EoE+compatches\scripts\_reg_inventory.txt", $out, [Text.UTF8Encoding]::new($false))
Write-Host "Wrote inventory."