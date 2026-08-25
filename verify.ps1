# verify.ps1 — read back all settings from the live machine to confirm they applied

$ErrorActionPreference = 'Continue'

Write-Host ""
Write-Host "=== Verification — reading live state from machine ===" -ForegroundColor Cyan
Write-Host ""

# ============================================================
# INI
# ============================================================
Write-Host "--- Fortnite INI (GameUserSettings.ini) ---" -ForegroundColor Yellow
$ini = "$env:LOCALAPPDATA\FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini"

if (-not (Test-Path $ini)) {
    Write-Host "  [FAIL] GameUserSettings.ini not found" -ForegroundColor Red
} else {
    $checks = @(
        @{ Key = 'LatencyTweak2';                      Want = '1';                  Label = 'Reflex On (not On+Boost)' },
        @{ Key = 'FrontendFrameRateLimit';             Want = '60';                 Label = 'Lobby cap 60' },
        @{ Key = 'AudioQualityLevel';                  Want = '0';                  Label = 'Audio Low' },
        @{ Key = 'LastConfirmedAudioQualityLevel';     Want = '0';                  Label = 'Confirmed audio Low' },
        @{ Key = 'bUseVSync';                          Want = 'False';              Label = 'VSync off' },
        @{ Key = 'PreferredFeatureLevel';              Want = 'es31';               Label = 'Performance Mode' },
        @{ Key = 'bUseNanite';                         Want = 'False';              Label = 'Nanite off' },
        @{ Key = 'bMotionBlur';                        Want = 'False';              Label = 'Motion blur off' },
        @{ Key = 'bUseDynamicResolution';              Want = 'False';              Label = 'Dynamic res off' },
        @{ Key = 'FortAntiAliasingMethod';             Want = 'Disabled';           Label = 'AA off' }
    )
    foreach ($c in $checks) {
        $m = Select-String -Path $ini -Pattern ('^' + [regex]::Escape($c.Key) + '=') | Select-Object -First 1
        if ($m) {
            $val = $m.Line.Split('=')[1]
            if ($val -eq $c.Want) {
                Write-Host "  [OK]   $($c.Key)=$val  ($($c.Label))" -ForegroundColor Green
            } else {
                Write-Host "  [DIFF] $($c.Key)=$val  (want $($c.Want) — $($c.Label))" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  [MISS] $($c.Key) absent" -ForegroundColor Red
        }
    }
}

Write-Host ""

# ============================================================
# System-level
# ============================================================
Write-Host "--- Power plan ---" -ForegroundColor Yellow
$active = powercfg /getactivescheme
Write-Host "  $active"
if ($active -match 'Ultimate Performance') {
    Write-Host "  [OK] Ultimate Performance" -ForegroundColor Green
} else {
    Write-Host "  [DIFF] Expected Ultimate Performance" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "--- Win32PrioritySeparation ---" -ForegroundColor Yellow
$w = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name Win32PrioritySeparation -ErrorAction SilentlyContinue).Win32PrioritySeparation
if ($w -eq 36) {
    Write-Host "  [OK] Win32PrioritySeparation=36" -ForegroundColor Green
} else {
    Write-Host "  [DIFF] Win32PrioritySeparation=$w (want 36)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "--- QoS FN-UploadShaper ---" -ForegroundColor Yellow
$q = Get-NetQosPolicy -Name 'FN-UploadShaper' -PolicyStore 'localhost' -ErrorAction SilentlyContinue
if ($q -and $q.ThrottleRateAction -eq 8000000) {
    Write-Host "  [OK] FN-UploadShaper throttle=8 Mbps" -ForegroundColor Green
} elseif ($q) {
    Write-Host "  [DIFF] FN-UploadShaper throttle=$($q.ThrottleRateAction) (want 8000000)" -ForegroundColor Yellow
} else {
    Write-Host "  [MISS] FN-UploadShaper policy not found" -ForegroundColor Red
}

Write-Host ""
Write-Host "--- Ethernet adapter ---" -ForegroundColor Yellow
$eth = Get-NetAdapter -Physical | Where-Object { $_.InterfaceDescription -match 'Ethernet' } | Select-Object -First 1
if ($eth) {
    $ethChecks = @(
        @{ Name = 'Flow Control';             Want = 'Disabled' },
        @{ Name = 'Interrupt Moderation';     Want = 'Disabled' },
        @{ Name = 'Energy Efficient Ethernet'; Want = 'Off' },
        @{ Name = 'Link Speed Battery Saver'; Want = 'Disabled' }
    )
    $props = Get-NetAdapterAdvancedProperty -Name $eth.Name -ErrorAction SilentlyContinue
    foreach ($c in $ethChecks) {
        $p = $props | Where-Object { $_.DisplayName -eq $c.Name } | Select-Object -First 1
        if ($p) {
            if ($p.DisplayValue -eq $c.Want) {
                Write-Host "  [OK]   $($c.Name) = $($p.DisplayValue)" -ForegroundColor Green
            } else {
                Write-Host "  [DIFF] $($c.Name) = $($p.DisplayValue) (want $($c.Want))" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  [MISS] $($c.Name) not found" -ForegroundColor Yellow
        }
    }
} else {
    Write-Host "  [..] No physical Ethernet adapter found (skipping)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "--- Wi-Fi adapter ---" -ForegroundColor Yellow
$wifi = Get-NetAdapter | Where-Object { $_.InterfaceDescription -match 'AX201|Wi-Fi' } | Select-Object -First 1
if ($wifi) {
    $wifiChecks = @(
        @{ Name = 'MIMO Power Save Mode';   Want = 'No SMPS' },
        @{ Name = 'Packet Coalescing';      Want = 'Disabled' },
        @{ Name = 'Roaming Aggressiveness'; Want = '1. Lowest' },
        @{ Name = 'Preferred Band';         Want = '3. Prefer 5GHz band' }
    )
    $props = Get-NetAdapterAdvancedProperty -Name $wifi.Name -ErrorAction SilentlyContinue
    foreach ($c in $wifiChecks) {
        $p = $props | Where-Object { $_.DisplayName -eq $c.Name } | Select-Object -First 1
        if ($p) {
            if ($p.DisplayValue -eq $c.Want) {
                Write-Host "  [OK]   $($c.Name) = $($p.DisplayValue)" -ForegroundColor Green
            } else {
                Write-Host "  [DIFF] $($c.Name) = $($p.DisplayValue) (want $($c.Want))" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  [MISS] $($c.Name) not found" -ForegroundColor Red
        }
    }
} else {
    Write-Host "  [MISS] No Wi-Fi adapter found" -ForegroundColor Red
}

Write-Host ""

# ============================================================
# Part 6: Audio ducking / Power throttling / StickyKeys
# ============================================================
Write-Host "--- Audio ducking / Power throttling / StickyKeys ---" -ForegroundColor Yellow

$duck = (Get-ItemProperty 'HKCU:\SOFTWARE\Microsoft\Multimedia\Audio' -Name 'UserDuckingPreference' -ErrorAction SilentlyContinue).UserDuckingPreference
if ($duck -eq 3) {
    Write-Host "  [OK]   UserDuckingPreference=3 (audio ducking off)" -ForegroundColor Green
} else {
    Write-Host "  [DIFF] UserDuckingPreference=$duck (want 3)" -ForegroundColor Yellow
}

$pt = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -ErrorAction SilentlyContinue).PowerThrottlingOff
if ($pt -eq 1) {
    Write-Host "  [OK]   PowerThrottlingOff=1 (power throttling off)" -ForegroundColor Green
} else {
    Write-Host "  [DIFF] PowerThrottlingOff=$pt (want 1)" -ForegroundColor Yellow
}

$sk = (Get-ItemProperty 'HKCU:\Control Panel\Accessibility\StickyKeys' -Name 'Flags' -ErrorAction SilentlyContinue).Flags
if ($sk -eq '506') {
    Write-Host "  [OK]   StickyKeys Flags=506 (stickykeys off)" -ForegroundColor Green
} else {
    Write-Host "  [DIFF] StickyKeys Flags=$sk (want 506)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "=== Verification complete ===" -ForegroundColor Cyan
