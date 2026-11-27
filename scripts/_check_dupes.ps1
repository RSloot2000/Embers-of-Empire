$ErrorActionPreference = 'Stop'
$inv = "C:\Users\ruben\Desktop\EoE_mod_dev\EoE+compatches\scripts\_reg_inventory.txt"
$lines = Get-Content $inv
$all = @()
$laurelLine = $null
foreach ($line in $lines) {
    if ($line -match 'cfp_laurel') { $laurelLine = $line }
    if ($line -match '^\[(\w+)\]') {
        $reg = $Matches[1]
        $tmpls = ($line -split '\]\s*')[1]
        foreach ($t in ($tmpls -split ', ')) {
            if ($t) { $all += "$reg|$t" }
        }
    }
}
Write-Host "laurel register line:"
Write-Host $laurelLine
Write-Host ""
Write-Host "=== templates in MULTIPLE registers ==="
$dup = $all | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name }
Write-Host "count: $($dup.Count)"
$dup | ForEach-Object { Write-Host $_ } 