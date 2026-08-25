# revert.ps1 — undo all changes made by apply.ps1
# Usage: powershell -ExecutionPolicy Bypass -File .\revert.ps1
#        powershell -ExecutionPolicy Bypass -File .\revert.ps1 -BackupDir .\backups\20260816-202112
#
# If -BackupDir is not specified, reverts to Windows defaults (not your original state).
# For a true restore, always run backup.ps1 first and pass that folder to revert.

#Requires -RunAsAdministrator

param(
    [string]$BackupDir
)

$ErrorActionPreference = 'Continue'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function W-OK($s) { Write-Host "  [OK] $s" -ForegroundColor Green }
function W-INFO($s) { Write-Host "  [..] $s" -ForegroundColor Yellow }

Write-Host ""
Write-Host "=== Reverting Fortnite Latency Tweaks ===" -ForegroundColor Cyan
Write-Host ""

# --- Check Fortnite is not running ---
$fnProc = Get-Process | Where-Object { $_.Name -match 'FortniteClient|FortniteLauncher|EpicGamesLauncher' }
if ($fnProc) {
    Write-Host "WARNING: Fortnite/Epic is running. INI revert will be overwritten." -ForegroundColor Yellow
    Write-Host "  Close Fortnite first for a clean revert."
    $cont = Read-Host "Continue anyway? (y/N)"
    if ($cont -ne 'y') { Write-Host "Aborted."; exit 1 }
}
Write-Host ""

# ============================================================
# PART 1: Restore GameUserSettings.ini from backup
# ============================================================
Write-Host "--- Part 1: Restore Fortnite INI ---" -ForegroundColor Yellow

if ($BackupDir -and (Test-Path "$BackupDir\GameUserSettings.ini.bak")) {
    $ini = "$env:LOCALAPPDATA\FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini"
    Copy-Item "$BackupDir\GameUserSettings.ini.bak" $ini -Force
    W-OK "GameUserSettings.ini restored from $BackupDir"
} else {
    # Revert to sane defaults if no backup.
    # NOTE: render scale and FrameRateLimit are not managed by apply.ps1
    # (user preference, 2026-08-25) and are deliberately left untouched here.
    $ini = "$env:LOCALAPPDATA\FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini"
    if (Test-Path $ini) {
        $content = Get-Content $ini -Raw
        $content = $content -replace 'LatencyTweak2=\d+', 'LatencyTweak2=1'
        $content = $content -replace 'FrontendFrameRateLimit=\d+', 'FrontendFrameRateLimit=120'
        $content = $content -replace 'AudioQualityLevel=\d+', 'AudioQualityLevel=1'
        $content = $content -replace 'LastConfirmedAudioQualityLevel=\d+', 'LastConfirmedAudioQualityLevel=1'
        [System.IO.File]::WriteAllText($ini, $content, [System.Text.UTF8Encoding]::new($false))
        W-OK "INI reverted to defaults (no backup provided)"
    }
}

Write-Host ""

# ============================================================
# PART 2: Power plan -> High Performance (Windows default for gaming)
# ============================================================
Write-Host "--- Part 2: Power plan -> High Performance ---" -ForegroundColor Yellow

if ($BackupDir -and (Test-Path "$BackupDir\active-scheme-before.txt")) {
    # Try to parse the GUID from backup
    $schemeText = Get-Content "$BackupDir\active-scheme-before.txt" -Raw
    if ($schemeText -match '([a-f0-9-]{36})') {
        $oldGuid = $Matches[1]
        powercfg /setactive $oldGuid
        W-OK "Power plan restored to: $(powercfg /getactivescheme)"
    } else {
        powercfg /setactive '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        W-OK "Power plan -> High Performance (couldn't parse backup GUID)"
    }
} else {
    powercfg /setactive '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
    W-OK "Power plan -> High Performance (default)"
}

Write-Host ""

# ============================================================
# PART 3: Win32PrioritySeparation -> 38 (stock)
# ============================================================
Write-Host "--- Part 3: Win32PrioritySeparation -> 38 (stock) ---" -ForegroundColor Yellow

if ($BackupDir -and (Test-Path "$BackupDir\prioritycontrol.reg")) {
    reg import "$BackupDir\prioritycontrol.reg" 2>$null
    W-OK "PriorityControl registry restored from backup"
} else {
    Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name Win32PrioritySeparation -Value 38 -Type DWord
    W-OK "Win32PrioritySeparation=38 (stock)"
}

Write-Host ""

# ============================================================
# PART 4: Remove QoS shaper
# ============================================================
Write-Host "--- Part 4: Remove QoS shaper ---" -ForegroundColor Yellow

if ($BackupDir -and (Test-Path "$BackupDir\qos-policies.reg")) {
    reg import "$BackupDir\qos-policies.reg" 2>$null
    W-OK "QoS policies restored from backup"
} else {
    Remove-NetQosPolicy -Name 'FN-UploadShaper' -PolicyStore 'localhost' -Confirm:$false -ErrorAction SilentlyContinue
    W-OK "FN-UploadShaper removed"
}

Write-Host ""

# ============================================================
# PART 5: Wi-Fi adapter -> defaults
# ============================================================
Write-Host "--- Part 5: Wi-Fi adapter -> defaults ---" -ForegroundColor Yellow

$wifiAdapter = Get-NetAdapter | Where-Object { $_.InterfaceDescription -match 'AX201|Wi-Fi' } | Select-Object -First 1
if ($wifiAdapter) {
    $defaults = @(
        @{ Name = 'MIMO Power Save Mode';   Value = 'Auto SMPS' },
        @{ Name = 'Packet Coalescing';      Value = 'Enabled' },
        @{ Name = 'Roaming Aggressiveness'; Value = '3. Medium' },
        @{ Name = 'Preferred Band';         Value = '1. No Preference' }
    )
    foreach ($t in $defaults) {
        try {
            Set-NetAdapterAdvancedProperty -Name $wifiAdapter.Name -DisplayName $t.Name -DisplayValue $t.Value -ErrorAction Stop
            W-OK "$($t.Name) -> $($t.Value)"
        } catch {
            W-INFO "$($t.Name): $($_.Exception.Message)"
        }
        Start-Sleep -Milliseconds 500
    }
} else {
    W-INFO "No Wi-Fi adapter found (skipping)"
}

Write-Host ""

# ============================================================
# PART 5b: Ethernet adapter -> pre-change state
# ============================================================
Write-Host "--- Part 5b: Ethernet adapter -> defaults ---" -ForegroundColor Yellow

$ethAdapter = Get-NetAdapter -Physical | Where-Object { $_.InterfaceDescription -match 'Ethernet' } | Select-Object -First 1
if (-not $ethAdapter) {
    W-INFO "No physical Ethernet adapter found (skipping)"
} elseif ($BackupDir -and (Test-Path "$BackupDir\ethernet-adapter-before.csv")) {
    # Restore exactly what backup.ps1 captured — do not guess driver defaults.
    $rows = Import-Csv "$BackupDir\ethernet-adapter-before.csv"
    foreach ($r in $rows) {
        try {
            Set-NetAdapterAdvancedProperty -Name $ethAdapter.Name -DisplayName $r.DisplayName -DisplayValue $r.DisplayValue -ErrorAction Stop
            W-OK "$($r.DisplayName) -> $($r.DisplayValue)"
        } catch {
            W-INFO "$($r.DisplayName): $($_.Exception.Message)"
        }
        Start-Sleep -Milliseconds 300
    }
} else {
    W-INFO "No ethernet-adapter-before.csv in backup dir — run backup.ps1 first."
    W-INFO "Skipping Ethernet revert (refusing to guess driver defaults)."
}

Write-Host ""

# ============================================================
# PART 6: Audio ducking / Power throttling / StickyKeys -> defaults
# ============================================================
Write-Host "--- Part 6: Audio ducking / Power throttling / StickyKeys ---" -ForegroundColor Yellow

# Audio ducking -> default (0 = Windows controls)
try { Set-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Multimedia\Audio' -Name 'UserDuckingPreference' -Value 0 -Type DWord -Force; W-OK "UserDuckingPreference=0 (default)" } catch { W-INFO "Audio ducking: $($_.Exception.Message)" }

# Power throttling -> default (remove key)
try { Remove-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -ErrorAction SilentlyContinue; W-OK "PowerThrottlingOff removed (default)" } catch { W-INFO "Power throttling: $($_.Exception.Message)" }

# StickyKeys -> default (Flags=510 = default Windows)
try { Set-ItemProperty 'HKCU:\Control Panel\Accessibility\StickyKeys' -Name 'Flags' -Value '510' -Type String -Force; W-OK "StickyKeys Flags=510 (default)" } catch { W-INFO "StickyKeys: $($_.Exception.Message)" }

Write-Host ""
Write-Host "=== REVERT COMPLETE ===" -ForegroundColor Green
Write-Host ""
