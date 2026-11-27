$ErrorActionPreference = 'Stop'
$cfp = "C:\Program Files (x86)\Steam\steamapps\workshop\content\1158310\2220098919\gfx\portraits\portrait_modifiers"
$patch = "C:\Users\ruben\Desktop\EoE_mod_dev\EoE+compatches\other_mods\cfp-reno-compatch\gfx\portraits\portrait_modifiers"

function Get-Templates($dir) {
    $set = @{}
    foreach ($f in Get-ChildItem $dir -Filter *.txt) {
        $cur = $null
        foreach ($line in (Get-Content $f.FullName)) {
            if ($line -match '^\s*gene\s*=\s*(\S+)\s*$') { $cur = $Matches[1] }
            elseif ($line -match '^\s*template\s*=\s*(\S+)\s*$') {
                $t = $Matches[1]
                if ($cur) { $set[$t] = $cur }
            }
        }
    }
    return $set
}

$cfpT = Get-Templates $cfp
$patchT = Get-Templates $patch

$overlap = @()
foreach ($t in $patchT.Keys) {
    if ($cfpT.ContainsKey($t)) {
        $overlap += "$t [$patchT[$t]]"
    }
}

Write-Host ("CFP base templates: " + $cfpT.Count)
Write-Host ("Compat-patch templates: " + $patchT.Count)
Write-Host ("Overlap (in BOTH CFP base AND compat patch): " + $overlap.Count)
Write-Host ""
Write-Host "=== overlap samples ==="
$overlap | Select-Object -First 25 | ForEach-Object { Write-Host $_ } 