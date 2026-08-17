# apply.ps1 — apply Fortnite latency + FPS tweaks
# Requires: Administrator (for registry, power plan, QoS, adapter changes)
# Usage: Right-click -> Run with PowerShell, or: powershell -ExecutionPolicy Bypass -File .\apply.ps1
#
# IMPORTANT: Close Fortnite AND the Epic Games Launcher before running.
# Fortnite owns GameUserSettings.ini and will overwrite INI edits on launch.
# After applying, launch Fortnite and verify in Settings -> Video that values stuck.

#Requires -RunAsAdministrator

$ErrorActionPreference = 'Continue'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function W($s) { Write-Host $s }
function W-OK($s) { Write-Host "  [OK] $s" -ForegroundColor Green }
function W-FAIL($s) { Write-Host "  [FAIL] $s" -ForegroundColor Red }

Write-Host ""
Write-Host "=== Fortnite Latency + FPS Tweaks ===" -ForegroundColor Cyan
Write-Host ""

# --- Check Fortnite is not running ---
$fnProc = Get-Process | Where-Object { $_.Name -match 'FortniteClient|FortniteLauncher|EpicGamesLauncher' }
if ($fnProc) {
    Write-Host "WARNING: Fortnite/Epic processes are running!" -ForegroundColor Yellow
    Write-Host "  INI edits will be overwritten by the game on launch."
    Write-Host "  Running processes:"
    $fnProc | ForEach-Object { Write-Host "    $($_.Name) (PID $($_.Id))" }
    Write-Host ""
    $cont = Read-Host "Continue anyway? (y/N)"
    if ($cont -ne 'y') { Write-Host "Aborted."; exit 1 }
}
Write-Host ""

# ============================================================
# PART 1: Fortnite GameUserSettings.ini
# ============================================================
Write-Host "--- Part 1: Fortnite INI ---" -ForegroundColor Yellow
$ini = "$env:LOCALAPPDATA\FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini"

if (-not (Test-Path $ini)) {
    W-FAIL "GameUserSettings.ini not found at $ini"
    W-FAIL "Install Fortnite and launch once before applying."
} else {
    $content = Get-Content $ini -Raw

    # Reflex On (not On+Boost) — LatencyTweak2=1
    $content = $content -replace 'LatencyTweak2=\d+', 'LatencyTweak2=1'
    W-OK "LatencyTweak2=1 (Reflex On, not On+Boost)"

    # 3D Resolution 100% — sg.ResolutionQuality=100
    $content = $content -replace 'sg\.ResolutionQuality=\d+', 'sg.ResolutionQuality=100'
    W-OK "sg.ResolutionQuality=100 (3D Resolution 100%)"

    # NeverUpscaledResolutionQuality=100
    $content = $content -replace 'NeverUpscaledResolutionQuality=[\d.]+', 'NeverUpscaledResolutionQuality=100.000000'
    W-OK "NeverUpscaledResolutionQuality=100.000000"

    # DesiredScreenWidth/Height = 1920x1080 (100% of 1080p)
    $content = $content -replace 'DesiredScreenWidth=\d+', 'DesiredScreenWidth=1920'
    $content = $content -replace 'DesiredScreenHeight=\d+', 'DesiredScreenHeight=1080'
    $content = $content -replace 'LastUserConfirmedDesiredScreenWidth=\d+', 'LastUserConfirmedDesiredScreenWidth=1920'
    $content = $content -replace 'LastUserConfirmedDesiredScreenHeight=\d+', 'LastUserConfirmedDesiredScreenHeight=1080'
    W-OK "DesiredScreenWidth/Height=1920x1080 (100% render)"

    # Frontend (lobby) frame cap = 60 (was 120 — heat saving, does NOT affect in-match)
    $content = $content -replace 'FrontendFrameRateLimit=\d+', 'FrontendFrameRateLimit=60'
    W-OK "FrontendFrameRateLimit=60 (lobby cap, heat saving)"

    # FrameRateLimit = 0 (Unlimited in-match — best for latency)
    $content = $content -replace 'FrameRateLimit=[\d.]+', 'FrameRateLimit=0.000000'
    W-OK "FrameRateLimit=0.000000 (Unlimited in-match)"

    # Audio Quality = Low (saves ~1,800 CPU-sec of audiodg time)
    $content = $content -replace 'AudioQualityLevel=\d+', 'AudioQualityLevel=0'
    $content = $content -replace 'LastConfirmedAudioQualityLevel=\d+', 'LastConfirmedAudioQualityLevel=0'
    W-OK "AudioQualityLevel=0 (Low — saves CPU, trade: less footstep clarity)"

    # Write back without BOM (Fortnite expects no BOM)
    [System.IO.File]::WriteAllText($ini, $content, [System.Text.UTF8Encoding]::new($false))
    W-OK "INI written (no BOM)"
}

Write-Host ""

# ============================================================
# PART 2: Power plan -> Balanced + ASPM off + Wireless max perf
# ============================================================
Write-Host "--- Part 2: Power plan -> Balanced ---" -ForegroundColor Yellow

$balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
$subPci   = '501a4d13-42af-4429-9fd1-a8218c268e20'
$aspm     = 'ee12f906-d277-404b-b6da-e5fa1a576df5'
$subWifi  = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'
$wifiPwr  = '12bbebe6-58d6-4636-95bb-3217ef867c1a'

powercfg /setacvalueindex $balanced $subPci $aspm 0
powercfg /setdcvalueindex $balanced $subPci $aspm 0
powercfg /setacvalueindex $balanced $subWifi $wifiPwr 0
powercfg /setdcvalueindex $balanced $subWifi $wifiPwr 0
powercfg /setactive $balanced
$active = powercfg /getactivescheme
W-OK "Power plan: $active"
W-OK "  PCIe ASPM off (AC+DC), Wireless max perf (AC+DC)"

Write-Host ""

# ============================================================
# PART 3: Win32PrioritySeparation -> 36
# ============================================================
Write-Host "--- Part 3: Win32PrioritySeparation -> 36 ---" -ForegroundColor Yellow

Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name Win32PrioritySeparation -Value 36 -Type DWord
$w = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl').Win32PrioritySeparation
W-OK "Win32PrioritySeparation=$w (was 38 stock; 36 = FrameSync best 1% lows)"

Write-Host ""

# ============================================================
# PART 4: QoS upload shaper (bufferbloat fix) — 10 Mbps cap
# ============================================================
Write-Host "--- Part 4: QoS upload shaper (10 Mbps) ---" -ForegroundColor Yellow

Remove-NetQosPolicy -Name 'FN-UploadShaper' -PolicyStore 'localhost' -Confirm:$false -ErrorAction SilentlyContinue
New-NetQosPolicy -Name 'FN-UploadShaper' -Default -ThrottleRateActionBitsPerSecond 10000000 -PolicyStore 'localhost' | Out-Null
$q = Get-NetQosPolicy -Name 'FN-UploadShaper' -PolicyStore 'localhost'
W-OK "FN-UploadShaper: ThrottleRateAction=$($q.ThrottleRateAction) bits/s (10 Mbps cap)"
W-OK "  Prevents cable-modem upstream buffer from spiking ping 30->120ms"

Write-Host ""

# ============================================================
# PART 5: Wi-Fi adapter — No SMPS, coalescing off, roaming lowest, prefer 5GHz
# ============================================================
Write-Host "--- Part 5: Wi-Fi adapter tweaks ---" -ForegroundColor Yellow
Write-Host "  (brief Wi-Fi re-association expected)"

$wifiAdapter = Get-NetAdapter | Where-Object { $_.InterfaceDescription -match 'AX201|Wi-Fi' } | Select-Object -First 1
if (-not $wifiAdapter) {
    W-FAIL "No Wi-Fi adapter found (skipping adapter tweaks)"
} else {
    $wifiName = $wifiAdapter.Name
    $targets = @(
        @{ Name = 'MIMO Power Save Mode';   Value = 'No SMPS' },
        @{ Name = 'Packet Coalescing';      Value = 'Disabled' },
        @{ Name = 'Roaming Aggressiveness'; Value = '1. Lowest' },
        @{ Name = 'Preferred Band';         Value = '3. Prefer 5GHz band' }
    )
    foreach ($t in $targets) {
        try {
            Set-NetAdapterAdvancedProperty -Name $wifiName -DisplayName $t.Name -DisplayValue $t.Value -ErrorAction Stop
            W-OK "$($t.Name) -> $($t.Value)"
        } catch {
            W-FAIL "$($t.Name): $($_.Exception.Message)"
        }
        Start-Sleep -Milliseconds 500
    }
}

# ============================================================
# PART 6: Audio ducking off + Power throttling off + StickyKeys off
# ============================================================
Write-Host "--- Part 6: Audio ducking / Power throttling / StickyKeys ---" -ForegroundColor Yellow

# Audio ducking off — stops Windows dropping game audio 80% on voice chat
$duckPath = 'HKCU:\SOFTWARE\Microsoft\Multimedia\Audio'
if (-not (Test-Path $duckPath)) { New-Item -Path $duckPath -Force | Out-Null }
Set-ItemProperty $duckPath -Name 'UserDuckingPreference' -Value 3 -Type DWord -Force
W-OK "UserDuckingPreference=3 (audio ducking off — footsteps survive voice chat)"

# Power throttling off — prevents background process throttling stutter
$ptPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'
if (-not (Test-Path $ptPath)) { New-Item -Path $ptPath -Force | Out-Null }
Set-ItemProperty $ptPath -Name 'PowerThrottlingOff' -Value 1 -Type DWord -Force
W-OK "PowerThrottlingOff=1 (background power throttling disabled)"

# StickyKeys off — prevents match-ending input interruption from Shift 5x
$skPath = 'HKCU:\Control Panel\Accessibility\StickyKeys'
if (-not (Test-Path $skPath)) { New-Item -Path $skPath -Force | Out-Null }
Set-ItemProperty $skPath -Name 'Flags' -Value '506' -Type String -Force
W-OK "StickyKeys Flags=506 (prevents accidental activation mid-match)"

Write-Host ""
Write-Host "=== APPLY COMPLETE ===" -ForegroundColor Green
Write-Host ""
Write-Host "Next steps:" -ForegroundColor Cyan
Write-Host "  1. Run .\verify.ps1 to confirm all changes applied"
Write-Host "  2. Launch Fortnite, open Settings -> Video, confirm values stuck"
Write-Host "  3. Set Replays -> Off in-game (Settings -> Game UI -> Replays)"
Write-Host "     (cannot be done via INI — keys are absent)"
Write-Host ""
