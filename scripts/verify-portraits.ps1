$ErrorActionPreference = 'Stop'
$root = Join-Path $PSScriptRoot '..\other_mods\cfp-reno-compatch\gfx\portraits\portrait_modifiers'
$files = Get-ChildItem $root -Filter '*.txt'
foreach ($f in $files) {
    $c = Get-Content $f.FullName -Raw
    $o = ([regex]::Matches($c, '\{')).Count
    $cl = ([regex]::Matches($c, '\}')).Count
    $lines = ($c -split "`n").Count
    $status = if ($o -eq $cl) { 'OK' } else { 'MISMATCH' }
    Write-Host ($f.Name + ': lines=' + $lines + ', braces=' + $o + '/' + $cl + ', ' + $status)
}
