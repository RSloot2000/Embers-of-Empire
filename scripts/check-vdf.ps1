$ErrorActionPreference = 'Stop'
$vdfPath = Join-Path $PSScriptRoot 'workshop_cfp-reno-compatch.vdf'
$bytes = [System.IO.File]::ReadAllBytes($vdfPath)
Write-Host ("VDF byte count: " + $bytes.Length)

# Find the description value and measure its length
$descKey = [byte[]][char]'d',[byte[]][char]'e',[byte[]][char]'s',[byte[]][char]'c',[byte[]][char]'r',[byte[]][char]'i',[byte[]][char]'p',[byte[]][char]'t'
$idx = 0
while ($idx -lt ($bytes.Length - $descKey.Length)) {
    $match = $true
    for ($k = 0; $k -lt $descKey.Length; $k++) {
        if ($bytes[$idx + $k] -ne $descKey[$k]) { $match = $false; break }
    }
    if ($match) { break }
    $idx++
}
Write-Host ("description key found at byte index: " + $idx)

# Find the opening quote after the key
$openQuote = $idx + $descKey.Length
while ($bytes[$openQuote] -ne 34) { $openQuote++ }
Write-Host ("opening quote at: " + $openQuote)

# Find the closing quote (last quote before the previewfile or })
$closeQuote = $bytes.Length - 1
while ($bytes[$closeQuote] -ne 34) { $closeQuote-- }
Write-Host ("closing quote at: " + $closeQuote)

$descLen = $closeQuote - $openQuote - 1
Write-Host ("description string length: " + $descLen)
Write-Host ("exceeds 1100 limit: " + ($descLen -gt 1100))

# Print last 40 bytes as chars
for ($i = [Math]::Max(0, $bytes.Length - 40); $i -lt $bytes.Length; $i++) {
    Write-Host ("byte $i: " + $bytes[$i] + " (" + [char]$bytes[$i] + ")")
}

# Print the description value as text
Write-Host "--- description text ---"
$utf8 = New-Object System.Text.UTF8Encoding($false)
Write-Host ($utf8.GetString($bytes, $openQuote + 1, $descLen))
</content>}}, {