# Fortnite Latency + FPS Tweaks

Evidence-based Fortnite performance config for **CPU-bound laptops on Wi-Fi**.
Tested on a ThinkPad P15 Gen 1 (i7-10750H, Quadro T1000 4GB, 32GB RAM, 1080p 60Hz, Intel AX201 Wi-Fi 6, Comcast cable).

Every change is reversible. Run `backup.ps1` first, then `apply.ps1`, then `verify.ps1`.

## What this does

Three categories of tweaks, all measured on the target hardware:

### 1. Fortnite INI (`GameUserSettings.ini`)

| Setting | Value | Why |
|---|---|---|
| NVIDIA Reflex | On (`LatencyTweak2=1`) | **Not** On+Boost. Boost adds ~5°C on single-fan GPUs — ruled out by benchmark testing. |
| Lobby Frame Cap | 60 (`FrontendFrameRateLimit=60`) | Halved from 120. Free heat saving on the lobby/menu. Does NOT affect in-match FPS. |
| Audio Quality | Low (`AudioQualityLevel=0`) | Saves ~1,800 CPU-sec of audiodg time per session. Trade: reduced footstep clarity. |
| VSync | Off | Input latency. |
| Performance Mode | On (`PreferredFeatureLevel=es31`) | Bypasses Nanite/Lumen — the single biggest FPS lever. |
| Motion Blur | Off | Competitive standard. |
| Dynamic Resolution | Off | Prevents resolution drops mid-fight. |
| Anti-Aliasing | Disabled | Performance Mode forces this; confirmed. |
| All quality groups | Low (0) | Shadows, textures, effects, foliage, view distance — all 0. |

Not managed by `apply.ps1` (user preference, 2026-08-25): render scale (`sg.ResolutionQuality`, `NeverUpscaledResolutionQuality`, `DesiredScreenWidth/Height`) and in-match `FrameRateLimit` are left exactly as set in-game.

### 2. Windows system-level

| Setting | Value | Why |
|---|---|---|
| Power plan | **Ultimate Performance** (+ PCIe ASPM off, PERFBOOSTMODE=4, Wireless max perf) | Per-machine decision. On the ThinkPad P15 (thermally constrained), Balanced measured better — Ultimate Performance caged the GPU at 23W. On DESKTOP-74JD88I, the 2026-08-12 A/B test measured Efficient Aggressive boost on Ultimate Performance at +26% FPS. The script now targets Ultimate Performance on whichever machine it runs; check your own benchmarks before trusting either way. |
| `Win32PrioritySeparation` | 36 (registry DWORD) | Stock is 38. FrameSync Labs measured best 1% lows at 36 using LDAT/CapFrameX across 20 passes. No restart required. |
| QoS upload shaper | 8 Mbps cap (`FN-UploadShaper`) | Bufferbloat fix. Cable modems have large upstream buffers that spike ping during any background upload. Measured on DESKTOP-74JD88I (2026-08-25): raw upstream ~8.8 Mbps; at 10 Mbps the cap never engaged and ping under upload load hit 55ms avg / 124ms spikes. At 8 Mbps it holds 21ms avg / 28ms max. Cap must sit below the line rate — re-measure if your connection changes. |
| Audio ducking off | `UserDuckingPreference=3` | Stops Windows from dropping game audio volume 80% when voice chat is active. Footsteps survive voice chat. Independently confirmed by MaxxTopia's efficacy audit. |
| Power throttling off | `PowerThrottlingOff=1` | Prevents Windows from throttling background processes in a way that can cause stutter when they wake up. |
| StickyKeys off | `StickyKeys\Flags=506` | Prevents StickyKeys from interrupting gameplay if you hit Shift 5x. Match-ending input interruption prevention. |

### 3. Wi-Fi adapter (Intel AX201)

| Setting | Value | Why |
|---|---|---|
| MIMO Power Save Mode | No SMPS | **The biggest ping win.** Auto SMPS causes intermittent Wi-Fi spike class (100ms+ outliers). Disabling it cut gateway ping max from 177ms to 11ms and Epic NA-West max from 241ms to 25ms. |
| Packet Coalescing | Disabled | Reduces receive latency by not batching packets. |
| Roaming Aggressiveness | 1. Lowest | Prevents unnecessary roam-scan latency spikes. |
| Preferred Band | Prefer 5GHz | Forces 5GHz (defensive — already on 5GHz). |

## Measured results

### Ping (before -> after, 30-packet tests)

| Target | Before | After |
|---|---|---|
| Epic NA-West avg | 22.8 ms | 21 ms |
| Epic NA-West max | **241 ms** | **25 ms** |
| Gateway avg | 13.3 ms | 7 ms |
| Gateway max | **100 ms** | **11 ms** |

The Wi-Fi spike class (100ms+ outliers on an idle network) was eliminated. All 30 post-change packets to Epic landed in an 8ms band.

### FPS (context, not A/B'd against these specific tweaks)

- 117.8 avg / 71.8 1% low FPS on a 60Hz panel
- CPU-bound (CPU frame time 11.5ms vs GPU frame time 3.9ms)
- GPU at 50W enforced / 1530 MHz / P0 after the power plan fix

## Requirements

- Windows 10 or 11
- Administrator access (for registry, power plan, QoS, adapter changes)
- Fortnite installed (for the INI changes)
- Intel AX201 Wi-Fi adapter (for the Wi-Fi tweaks — other adapters have similar settings under different names)
- PowerShell 5.1+

## Usage

```powershell
# 1. Back up your current state (creates backups\<timestamp>\)
powershell -ExecutionPolicy Bypass -File .\backup.ps1

# 2. Apply all tweaks (requires admin)
powershell -ExecutionPolicy Bypass -File .\apply.ps1

# 3. Verify everything applied
powershell -ExecutionPolicy Bypass -File .\verify.ps1

# To revert:
powershell -ExecutionPolicy Bypass -File .\revert.ps1 -BackupDir .\backups\<timestamp>
```

## Important notes

- **Close Fortnite and the Epic Games Launcher before applying.** Fortnite owns `GameUserSettings.ini` and will overwrite INI edits on launch (cloud sync). After applying, launch the game and verify in Settings -> Video that the values stuck.
- **Replays cannot be disabled via INI.** The replay settings (`bRecordReplays`, `bRecordLargeTeamReplays`, `bUsePreloadedReplays`) are absent from `GameUserSettings.ini`. Set them in-game: Settings -> Game UI -> Replays -> Off.
- **The power plan is a per-machine decision.** On the thermally-constrained ThinkPad P15, Ultimate Performance caged the GPU at 23W and Balanced measured better. On DESKTOP-74JD88I (desktop), the 2026-08-12 A/B test measured +26% FPS with Efficient Aggressive boost on Ultimate Performance. `apply.ps1` targets Ultimate Performance; benchmark your own machine before trusting it.
- **The QoS shaper cap (8 Mbps) is tuned to the measured upstream on DESKTOP-74JD88I (~8.8 Mbps raw, 2026-08-25).** If your upload bandwidth is different, adjust `$upCap` in `apply.ps1`. Set it to ~90% of your measured upload speed — a cap at or above the line rate does nothing and bufferbloat survives.

## What was explicitly rejected (and why)

These are commonly recommended tweaks that were tested and found ineffective or harmful on this hardware:

| Tweak | Why rejected |
|---|---|
| NVIDIA Reflex On+Boost | Adds ~5°C on single-fan GPUs. Measured negative. |
| Ultimate Performance power plan | Crippled GPU (23W cage instead of 50W). Measured negative. |
| 3D Resolution below 100% | Blurs enemy models for minimal FPS gain. |
| Timer resolution tweaks | Fortnite got slightly *worse* in testing. |
| TCP/Nagle registry packs | Fortnite gameplay is UDP — TCP tweaks don't affect in-match ping. |
| NIC offload disabling | No in-match mechanism; standard guidance is leave ON. |
| Mouse/keyboard queue size | Queue depth != drain rate; smaller queue drops inputs under burst. |
| Core unparking | Moot on high-perf plan; can hurt hybrid Thread Director. |
| Process priority High | Measured twice, inside margin of error. Windows already prioritizes foreground. |
| Disabling HPET / `useplatformclock` | Modern Windows already runs invariant TSC; disabling HPET risks clock skew anti-cheats can misread. |
| Ping boosters (ExitLag, GearUP) | No bad route exists to fix; proxy adds a hop. Physically implausible claims. |
| Third-party FPS booster injectors | Anti-cheat ban risk. |
| Marking config files read-only | Causes settings corruption and silent resets. |
| Disabling Secure Boot | Fortnite requires it on Windows 11. |
| Disabling Meltdown/Spectre mitigations | Security reduction for unmeasured gain. |

## Hardware this was tested on

- **Laptop:** Lenovo ThinkPad P15 Gen 1 (20SU)
- **CPU:** Intel i7-10750H (6C/12T)
- **GPU:** NVIDIA Quadro T1000 4GB (50W cap, single fan)
- **RAM:** 32GB dual-channel DDR4-2933
- **Display:** 1920x1080 @ 60Hz (internal panel)
- **Wi-Fi:** Intel AX201 160MHz (Wi-Fi 6)
- **Internet:** Comcast cable (XB7 gateway)
- **OS:** Windows 11
- **GPU driver:** NVIDIA 596.86 (Quadro RTX Enterprise branch)

## License

MIT — do whatever, just don't blame me if your machine catches fire. (It won't. Everything is reversible.)

## Sources

- Epic competitive settings guide: https://store.epicgames.com/news/fortnite-on-pc-best-settings-for-competitive-play-in-2026
- NVIDIA Reflex guide: https://www.nvidia.com/en-us/geforce/news/reflex-low-latency-platform/
- FrameSync Labs (Win32PrioritySeparation, power plan A/B): measured with LDAT/CapFrameX, 20-pass methodology, 4% noise floor
- Bruce Dawson (timer resolution): https://randomascii.wordpress.com/2020/02/04/when-the-high-performance-timer-is-broken/
- Waveform bufferbloat test: https://www.waveform.com/tools/bufferbloat
