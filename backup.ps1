# backup.ps1 — capture pre-change state before applying tweaks
# Run this FIRST. Creates a timestamped backup folder with everything needed to revert.

$ErrorActionPreference = 'Continue'
$ts = Get-Date -Format 'yyyyMMdd-HHmmss'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$dest = Join-Path $scriptDir "backups\$ts"
New-Item -ItemType Directory -Force -Path $dest | Out-Null

Write-Host "Backing up to: $dest" -ForegroundColor Cyan

# Registry exports
Write-Host "  Exporting registry..." -NoNewline
reg export 'HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl' "$dest\prioritycontrol.reg" /y 2>$null
reg export 'HKLM\SOFTWARE\Policies\Microsoft\Windows\QoS' "$dest\qos-policies.reg" /y 2>$null
Write-Host " done"

# Power plan
Write-Host "  Exporting power plan..." -NoNewline
powercfg /getactivescheme | Out-File "$dest\active-scheme-before.txt" -Encoding utf8
Write-Host " done"

# Wi-Fi adapter properties
Write-Host "  Exporting Wi-Fi adapter properties..." -NoNewline
$wifi = Get-NetAdapter | Where-Object { $_.InterfaceDescription -match 'AX201|Wi-Fi' } | Select-Object -First 1
if ($wifi) {
    Get-NetAdapterAdvancedProperty -Name $wifi.Name | Select-Object DisplayName, DisplayValue, RegistryKeyword, RegistryValue | Export-Csv "$dest\wifi-adapter-before.csv" -NoTypeInformation
}
Write-Host " done"

# Ethernet adapter properties (revert.ps1 restores from this CSV)
Write-Host "  Exporting Ethernet adapter properties..." -NoNewline
$eth = Get-NetAdapter -Physical | Where-Object { $_.InterfaceDescription -match 'Ethernet' } | Select-Object -First 1
if ($eth) {
    Get-NetAdapterAdvancedProperty -Name $eth.Name | Select-Object DisplayName, DisplayValue, RegistryKeyword, RegistryValue | Export-Csv "$dest\ethernet-adapter-before.csv" -NoTypeInformation
}
Write-Host " done"

# Fortnite config
Write-Host "  Copying GameUserSettings.ini..." -NoNewline
$fn = "$env:LOCALAPPDATA\FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini"
if (Test-Path $fn) { Copy-Item $fn "$dest\GameUserSettings.ini.bak" -Force }
Write-Host " done"

Write-Host ""
Write-Host "Backup complete: $dest" -ForegroundColor Green
Write-Host "To revert: .\revert.ps1 -BackupDir $dest"
