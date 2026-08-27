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
function W-INFO($s) { Write-Host "  [..] $s" -ForegroundColor Yellow }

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

    # Render scale and in-match FrameRateLimit are NOT managed here (user
    # preference, 2026-08-25): sg.ResolutionQuality, NeverUpscaled,
    # DesiredScreenWidth/Height, LastUserConfirmed*, FrameRateLimit are left
    # exactly as the game/user set them.

    # Frontend (lobby) frame cap = 60 (was 120 — heat saving, does NOT affect in-match)
    $content = $content -replace 'FrontendFrameRateLimit=\d+', 'FrontendFrameRateLimit=60'
    W-OK "FrontendFrameRateLimit=60 (lobby cap, heat saving)"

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
# PART 2: Power plan -> Ultimate Performance + ASPM off + PERFBOOSTMODE 4
# ============================================================
Write-Host "--- Part 2: Power plan -> Ultimate Performance ---" -ForegroundColor Yellow

# Locate the machine's Ultimate Performance plan by parsing powercfg /list
# (WMI root\cimv2\power proved unreliable here; powercfg is the robust path).
# Instance GUID varies per machine; the template GUID below is Microsoft's
# documented default.
$upTemplate = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$subPci   = '501a4d13-42af-4429-9fd1-a8218c268e20'
$aspm     = 'ee12f906-d277-404b-b6da-e5fa1a576df5'
$subWifi  = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'
$wifiPwr  = '12bbebe6-58d6-4636-95bb-3217ef867c1a'
# GUIDs read from `powercfg /query SCHEME_CURRENT SUB_PROCESSOR PERFBOOSTMODE`
# on DESKTOP-74JD88I, 2026-08-19 (SUB_PROCESSOR / PERFBOOSTMODE aliases).
$subProc   = '54533251-82be-4824-96c1-47b60b740d00'
$perfBoost = 'be337238-0d82-4146-a960-4f3749d470c7'

function Find-UpPlan {
    # -First 1: multiple duplicate UP plans exist on this machine; an array
    # LHS makes -match filter instead of populating $Matches.
    $line = (powercfg /list | Select-String 'Ultimate Performance' | Select-Object -First 1).ToString()
    if ($line -match '([a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})') { $Matches[1] } else { $null }
}

$plan = Find-UpPlan
if (-not $plan) {
    powercfg /duplicatescheme $upTemplate | Out-Null
    $plan = Find-UpPlan
    if (-not $plan) { W-FAIL "Could not find or create Ultimate Performance plan"; return }
    W-INFO "Ultimate Performance created from template ($plan)"
}

powercfg /setacvalueindex $plan $subPci $aspm 0
powercfg /setdcvalueindex $plan $subPci $aspm 0
powercfg /setacvalueindex $plan $subWifi $wifiPwr 0
powercfg /setdcvalueindex $plan $subWifi $wifiPwr 0

# PERFBOOSTMODE 4 (Efficient Aggressive) on Ultimate Performance.
# The 2026-08-12 A/B test in pc-tweaks\clean-baseline-20260812-1622\CPU-GPU-RESULTS.md
# measured Efficient Aggressive on Ultimate Performance at +26% FPS vs stock.
# Earlier versions of this script activated Balanced instead; that reverted the
# desktop to a non-benchmarked plan and silently dropped the boost setting.
powercfg /setacvalueindex $plan $subProc $perfBoost 4
powercfg /setdcvalueindex $plan $subProc $perfBoost 4

powercfg /setactive $plan
$active = powercfg /getactivescheme
W-OK "Power plan: $active"
W-OK "  PCIe ASPM off (AC+DC), Wireless max perf (AC+DC)"

$pbm = (powercfg /query $plan $subProc $perfBoost |
    Select-String 'Current AC Power Setting Index')
if ($pbm -match '0x00000004') { W-OK "  PERFBOOSTMODE=4 (Efficient Aggressive)" }
else { W-FAIL "  PERFBOOSTMODE not 4: $($pbm -replace '.*Index:\s*','')" }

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
# PART 4: QoS upload shaper (bufferbloat fix) — 8 Mbps cap
# ============================================================
Write-Host "--- Part 4: QoS upload shaper (8 Mbps) ---" -ForegroundColor Yellow

# Cap must sit BELOW the line's real upstream (~8.8 Mbps measured on
# DESKTOP-74JD88I, 2026-08-25: raw Cloudflare upload 1,102,907 B/s unshaped).
# The old 10 Mbps cap was ABOVE the line rate, so it never engaged and
# bufferbloat survived: ping during upload averaged 55ms (spikes 124ms).
# At 8 Mbps the queue forms in Windows' scheduler instead of the modem
# buffer: ping during full upload load measured 21ms avg / 28ms max.
$upCap = 8000000

Remove-NetQosPolicy -Name 'FN-UploadShaper' -PolicyStore 'localhost' -Confirm:$false -ErrorAction SilentlyContinue
New-NetQosPolicy -Name 'FN-UploadShaper' -Default -ThrottleRateActionBitsPerSecond $upCap -PolicyStore 'localhost' | Out-Null
$q = Get-NetQosPolicy -Name 'FN-UploadShaper' -PolicyStore 'localhost'
W-OK "FN-UploadShaper: ThrottleRateAction=$($q.ThrottleRateAction) bits/s (8 Mbps cap)"
W-OK "  Prevents modem upstream buffer bloat (measured: 55ms -> 21ms under load)"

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

# --- Ethernet (wired desktops) ---
# Display names/values taken verbatim from Intel I219-V advanced properties
# on DESKTOP-74JD88I, 2026-08-25. Fail-soft per property: names vary by
# driver version, and a missing one must not abort the run.
$ethAdapter = Get-NetAdapter -Physical | Where-Object { $_.InterfaceDescription -match 'Ethernet' } | Select-Object -First 1
if (-not $ethAdapter) {
    W-INFO "No physical Ethernet adapter found (skipping Ethernet tweaks)"
} else {
    $ethTargets = @(
        @{ Name = 'Flow Control';             Value = 'Disabled' },
        @{ Name = 'Interrupt Moderation';     Value = 'Disabled' },
        @{ Name = 'Energy Efficient Ethernet'; Value = 'Off' },
        @{ Name = 'Link Speed Battery Saver'; Value = 'Disabled' }
    )
    foreach ($t in $ethTargets) {
        try {
            Set-NetAdapterAdvancedProperty -Name $ethAdapter.Name -DisplayName $t.Name -DisplayValue $t.Value -ErrorAction Stop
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
