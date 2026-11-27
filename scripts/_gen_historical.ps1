$ErrorActionPreference = 'Stop'
$patch = "C:\Users\ruben\Desktop\EoE_mod_dev\EoE+compatches\other_mods\cfp-reno-compatch"
$cfp = "C:\Program Files (x86)\Steam\steamapps\workshop\content\1158310\2220098919\gfx\portraits\portrait_modifiers"
$reno = "C:\Program Files (x86)\Steam\steamapps\workshop\content\1158310\3798537678\gfx\portraits\portrait_modifiers"

# --- Collect templates per source layer ---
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
$renoT = Get-Templates $reno

# --- Read compat-patch inventory (register -> templates) ---
$invPath = "C:\Users\ruben\Desktop\EoE_mod_dev\EoE+compatches\scripts\_reg_inventory.txt"
$byReg = @{}
$cur = $null
foreach ($line in (Get-Content $invPath)) {
    if ($line -match '^\[(\w+)\]') { $cur = $Matches[1]; $byReg[$cur] = @() }
    elseif ($line -match '^\s+') {
        foreach ($t in ($line -split ', ')) {
            if ($t) { $byReg[$cur] += $t }
        }
    }
}

# --- Classify each template by layer ---
$all = @()
foreach ($reg in ($byReg.Keys | Sort-Object)) {
    foreach ($t in $byReg[$reg]) {
        $inCfp = $cfpT.ContainsKey($t)
        $inReno = $renoT.ContainsKey($t)
        $layer = if ($inCfp -and $inReno) { 'both' } elseif ($inCfp) { 'cfp' } elseif ($inReno) { 'reno' } else { 'other' }
        $all += [pscustomobject]@{ Register=$reg; Template=$t; Layer=$layer }
    }
}

# --- Report ---
Write-Host "=== layer distribution ==="
$all | Group-Object Layer | ForEach-Object { Write-Host ("  {0} = {1}" -f $_.Name, $_.Count) }
Write-Host ""
Write-Host "=== cfp_laurel ==="
$laurel = $all | Where-Object { $_.Template -eq 'cfp_laurel' }
Write-Host ("  register={0} layer={1}" -f $laurel.Register, $laurel.Layer)

# --- Persist layer map for the emitter ---
$all | Export-Csv -Path (Join-Path $patch 'scripts/_layer_map.csv') -NoInformationType -Encoding UTF8
Write-Host "wrote layer map" 