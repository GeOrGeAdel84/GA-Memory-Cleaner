# Builds MemoryCleaner.exe from MemoryCleaner.ps1 (keep all 3 files in the same folder)
Set-Location -Path $PSScriptRoot
$src = Join-Path $PSScriptRoot 'MemoryCleaner.ps1'
$out = Join-Path $PSScriptRoot 'GAMemoryCleaner.exe'
$ico = Join-Path $PSScriptRoot 'app.ico'

if (-not (Test-Path $src)) {
    Write-Host "MemoryCleaner.ps1 was not found next to this script." -ForegroundColor Red
    Read-Host "Press Enter to close"
    exit 1
}

if (-not (Get-Module -ListAvailable -Name ps2exe)) {
    Install-Module ps2exe -Scope CurrentUser -Force
}
Import-Module ps2exe

$params = @{
    inputFile    = $src
    outputFile   = $out
    noConsole    = $true
    requireAdmin = $true
    STA          = $true
    title        = 'GA Memory Cleaner'
    description  = 'RAM cleaner'
    product      = 'GA Memory Cleaner'
    company      = 'GeOrGe Adel'
    version      = '1.0.0.0'
}
if (Test-Path $ico) { $params.iconFile = $ico }
else { Write-Host "app.ico not found - building without an icon." -ForegroundColor Yellow }

Invoke-ps2exe @params

if (Test-Path $out) { Write-Host "Done: $out" -ForegroundColor Green }
else { Write-Host "Build failed - see the messages above." -ForegroundColor Red }
Read-Host "Press Enter to close"
