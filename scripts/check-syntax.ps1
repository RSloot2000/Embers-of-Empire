$ErrorActionPreference = 'Stop'
$path = Join-Path $PSScriptRoot 'merge_portrait_modifiers.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
if ($errors.Count) {
    foreach ($e in $errors) {
        Write-Host ('ERROR: ' + $e.Message)
    }
} else {
    Write-Host 'merge_portrait_modifiers.ps1: syntax OK'
}
