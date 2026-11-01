$ErrorActionPreference = 'Stop'

$reno = [System.IO.File]::ReadAllBytes('scripts\workshop_eoe-compat-reno.vdf')
$cfp = [System.IO.File]::ReadAllBytes('scripts\workshop_cfp-reno-compatch.vdf')

$renoText = [System.Text.UTF8Encoding]::new($false).GetString($reno)
$cfpText = [System.Text.UTF8Encoding]::new($false).GetString($cfp)

$renoCR = ([regex]::Matches($renoText, "`r")).Count
$cfpCR = ([regex]::Matches($cfpText, "`r")).Count

Write-Host ('eoe-compat-reno: total=' + $reno.Length + ' CR=' + $renoCR)
Write-Host ('cfp-reno-compatch: total=' + $cfp.Length + ' CR=' + $cfpCR)

# Check line endings
$renoHasCRLF = $renoText.Contains("`r`n")
$cfpHasCRLF = $cfpText.Contains("`r`n")
Write-Host ('eoe-compat-reno has CRLF: ' + $renoHasCRLF)
Write-Host ('cfp-reno-compatch has CRLF: ' + $cfpHasCRLF)

# Check for null bytes
$renoHasNull = $reno -contains 0
$cfpHasNull = $cfp -contains 0
Write-Host ('eoe-compat-reno has null: ' + $renoHasNull)
Write-Host ('cfp-reno-compatch has null: ' + $cfpHasNull)
