# Performance & Profiling Report

All measurements target NTSC NES hardware timing (**29,780.5 CPU cycles/frame**).
`work_cycles` = cycles from `NMI` entry to `WaitForNMI` (includes NMI, OAM DMA, audio, game simulation, enemies, collisions, scrolling, and OAM sprite generation).

## Current reproducible checkpoint — 2026-12-21

FCEUX measured 29 lag frames in the 240-frame Wart stress scenario. The 211 completed frame samples had a p95 of 29,248 CPU cycles and a peak of 29,975, against a 29,780.5-cycle NTSC budget. The outdoor test had zero lag and zero DPCM glitches over 300 frames. All four solo traces matched the reference exactly. The seeded 900-frame fuzzer reported zero hangs or corruption.

## Earlier checkpoint — 2026-12-20

Candidate I: `94c615d11c52a5a8bdb1a01bcd7b97c64320c7ecf8d2abb7cb5174110270406a`.

| Metric | Previous candidate G | Current I |
|---|---:|---:|
| Wart NMI lag / 240 frames | 43 | 29 |
| Wart p95 | 30,480 | 29,300 |
| Wart peak | 31,361 | 30,064 |
| Wart mean | 24,718.6 | 24,217.7 |
| Outdoor peak | 27,333 | 27,160 |
| Outdoor lag | 0 | 0 |

Current peak is 283.5 cycles over nominal budget; lag and mean gates remain failed. Late NMIs now skip OAM/CHR transfer (audio remains serviced), so peak-cycle comparisons include that change in NMI work. No enemy count, input sampling schedule, or physics update rate was intentionally reduced. The completed-frame count (211) is distinct from 240 emulated frames. No thresholds were relaxed. Candidate H was rejected (41 lag, 31,548 peak). Other candidates and full logs are in `artifacts/fixes-20261220/`.

## Earlier reproducible checkpoint — 2026-12-19 (sprite follow-up)

Candidate G: `3902e2645681b469a907aa44931332d16e38cb9be74234b0b5ef25bb8b70ffbd`.

| Metric | Earlier F | Current G |
|---|---:|---:|
| Wart NMI lag / 240 frames | 46 | 43 |
| Wart p95 | 30,771 | 30,480 |
| Wart peak cycles | 31,669 | 31,361 |
| Wart mean cycles | 24,904.4 | 24,718.6 |
| Outdoor peak | 27,430 | 27,333 |
| Outdoor lag | 0 | 0 |

Peak still exceeds NTSC budget by 1,580.5 cycles. Direct alive-state dispatch, cold-code relocation, common-speed initialization and removal of obsolete OAM writes were retained; the more aggressive direct bubble-render dispatch and grouped predicate were rejected because they increased lag. No limit on active objects or collision frequency was introduced. Individual test logs: `artifacts/fixes-20261219/final-tests/`. The performance gate remains failed.

## Earlier reproducible checkpoint — 2026-12-19

Retained candidate F, SHA-256 `f6ff2bfbd9abe12439d0dca882255f71fa77f7bb274f897d8211c3a8257cb51c`. Compared with the December 14 candidate, Wart peak 31,935 → 31,669, p95 30,955 → 30,771, mean 25,169.1 → 24,904.4; lag remains 46/240. Outdoor peak 27,857 → 27,430, zero lag. Solo exact. Frame-level trace: `artifacts/audit-20261219/frame_trace.csv`. Of 194 completed Wart samples, 25 exceeded the modeled CPU budget; the NMI lag count (46) is a distinct metric. Over-budget completed samples averaged 14,739 world cycles and 10,269 player cycles, compared with 8,888 and 8,269 respectively for the other samples. Peak sample: world 14,884; players 10,974; 6 active objects including 4 bubbles. These costs do not imply that equivalent savings are possible by removing objects or skipping simulation.

## Previous reproducible checkpoint — 2026-12-14

FCEUX 2.8.1, canonical read-only Rev 1 input, PRG1 candidate `2f934331fce408f2b23d81e9acae70a9af01f4560a32b980f45a53da5721804b`. The source solo trace regenerated directly from the supplied NES 2.0 ROM is byte-identical to the historical trace file.

| Metric | Initial checkpoint `4c14bba5…` | Current candidate |
|---|---:|---:|
| Outdoor stress lag frames | 0 / 300 | 0 / 300 |
| Outdoor stress peak cycles | 28,378 | 27,857 |
| Wart stress lag frames | 69 / 240 | 46 / 240 |
| Wart stress p95 cycles | 36,215 | 30,955 |
| Wart stress peak cycles | 38,126 | 31,935 |
| Solo trace parity / lag | 4/4 exact, 0 | 4/4 exact, 0 |
| Normal 4P OAM priority (64 frames) | player-first 16/16/16/0 | player-first 12/12/12/12; enemy-first 4/4/4/4 |

The current peak is still **2,154.5 cycles above** the NTSC budget. The PvP functional audit separately has 1 lag frame in 843, at frame 775, in the fully initialized Wart room (level index 19, area 5, normal gameplay mode). Both zero-lag performance gates must remain failed. Stress testing uses real emulated CPU timing; no overclock or artificial reduction of enemy/player simulation was applied.

### Measured CPU attribution (current candidate)

| Stage | Outdoor p95 cycles | Wart p95 cycles |
|---|---:|---:|
| All player updates | 11,084 | 11,023 |
| PvP push (nested in player updates) | 1,103 | 738 |
| Camera | 676 | 650 |
| Screen position | 975 | 1,071 |
| Player render | 1,786 | 1,774 |
| Shared world update | 8,253 | 16,205 |

The final selected candidate reduces the stress peak by 16.2% and lag count by 33.3% relative to the interrupted checkpoint. The largest gain came from discarding provable no-op enemy pairs before building hitboxes, retaining full projectile/explosion interactions. Spatial broad-phase rejection and a damage-invulnerable bubble-contact fast path further reduce dispatcher cost. Candidate 8 exceeded the fixed PRG bank 2-3 capacity and was rejected, not padded or expanded.

The stage percentiles need not occur on the same frame and the PvP row is nested, so do not sum these values as a frame budget. In the Wart test, PvP push averaged 631.1 cycles and the complete shared-world update averaged 9,635.6. The multiplayer collision dispatcher consumed 269,357 cycles across 696 calls (387.0 per call; approximately 1,388 per shared-world update). This rejects the earlier hypothesis that PvP push alone is the primary bottleneck. Object processing, especially simultaneous boss/bubble/object updates, is the remaining dominant optimization target.

Reproduction on hosts without X11: `M2_FCEUX_HEADLESS=1 python3 tests/performance/stress_4p.py` (FCEUX Qt offscreen + SDL dummy video, actual emulation timing unchanged). Keep the nonzero exit status until the CPU budget and lag requirements are met.

The sections below preserve historical measurements, not current certification.

## 1. Vanilla Baseline — Super Mario Bros. 2 (USA) (Rev 1 / PRG1)
- **ROM SHA-256 (iNES 1.0)**: `6ca47e9da206914730895e45fef4f7393e59772c1c80e9b9befc1a01d7ecf724`
- **Emulator**: FCEUX 2.8.0 (NTSC, headless Lua cycle profiler `debugger.getcyclescount()`)
- **Scenario**: Power-on boot -> Title Screen -> Character Select -> Level 1-1 Area 0 (vertical drop + jump + crouch-jump) -> Door transition -> Level 1-1 Area 2 (outdoor horizontal scrolling + enemies + jump + float + crouch-jump + B action).
- **Reproduction**: `python3 tests/performance/baseline_vanilla.py`
- **Artifact**: `artifacts/baseline_vanilla_prg1.json`

| Character | Outdoor 1-1 | Lag Frames | Work Mean (cyc) | Work P95 (cyc) | Work P99 (cyc) | Work Max (cyc) | Peak Headroom (%) | NMI Mean / Max (cyc) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Mario (0) | Yes | 0 | 14,576 | 20,442 | 22,219 | 23,564 | 20.9% | 2,378 / 3,796 |
| Luigi (3) | Yes | 0 | 14,961 | 20,446 | 22,043 | 23,569 | 20.9% | 2,382 / 3,800 |
| Toad (2) | Yes | 0 | 14,624 | 20,431 | 22,183 | 23,567 | 20.9% | 2,375 / 3,796 |
| Princess (1) | Yes | 0 | 14,794 | 20,546 | 22,569 | 24,195 | 18.8% | 2,379 / 3,796 |

## 2. Multiplayer Performance Measurements

### M3 + M4 — 4-Player Simultaneous Gameplay + 1P Solo Regression (PRG1)
- **Built ROM SHA-256**: `dcc9e6fc27d3f11d3045d0dd6148f5cd9c64a2495e1cd4e94bc47b6c5a3b0e74` (`roms/smb2_4p.nes`, 128 KB PRG / 256 KB CHR, NES-TSROM MMC3)
- **Reproduction**: `python3 tests/integration/test_4p_gameplay.py` and `python3 tests/regression/test_solo_parity.py`
- **Structural 6502 Optimizations Applied** (zero physics/behavioral changes, 100% 1P solo parity verified):
  - Inlined 4-deep nested tile lookup in Bank 0-1 (`MP_FastTileLookup_Bank0`) and Bank 2-3 (`MP_FastTileLookup_Bank3`).
  - Precomputed 256-byte `MP_TileFlags` table in Bank 0-1 (O(1) solidness, climbable, and interactive tile checks).
  - Door/grass tile lookup gated on `B | Up` rising edge (`loc_BANK0_917C`).
  - Fully unrolled 64-sprite `MP_HideAllSprites_Fast` (`260` vs `1,024` cycles/frame).
  - Unrolled horizontal attribute packer (`sub_BANK0_8925`) and repeat-tile cache in `CopyBackgroundToPPUBuffer_Horizontal`.
  - Fast onscreen enemy clipping (`ScreenSpriteClipping_Horizontal`), inactive enemy slot skip in 2P–4P (`AreaMainRoutine_ObjectLoop`), and empty-slot early-out in `CheckObjectCollision`.
  - Hardware APU `$4015` bit-4 DMC-gated single-pass Four Score read with unrolled ZP bit shifts (full multi-pass consensus whenever DMC is active or queued).

| Mode / Scenario | Outdoor 1-1 | Lag Frames | Work Mean (cyc) | Work P95 (cyc) | Work P99 (cyc) | Work Max (cyc) | Mean / P99 / Max Headroom | NMI Mean / Max (cyc) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **4P Co-op `[Peach, Toad, Luigi, Mario]`** (Area 0 + Outdoor 1-1, 672f) | Yes | **0** | 18,845 | 25,348 | 27,903 | 29,692 | 36.7% / 6.3% / 0.3% | 2,545 / 4,132 |
| **1P Solo — Mario** (exact parity) | Yes | 0 | 12,460 (-2,115) | — | — | 19,844 (-3,720) | 58.2% / — / **33.4%** | — |
| **1P Solo — Luigi** (exact parity) | Yes | 0 | 12,765 (-2,196) | — | — | 19,738 (-3,831) | 57.1% / — / **33.7%** | — |
| **1P Solo — Toad** (exact parity) | Yes | 0 | 12,499 (-2,125) | — | — | 20,025 (-3,542) | 58.0% / — / **32.8%** | — |
| **1P Solo — Princess** (exact parity) | Yes | 0 | 12,606 (-2,188) | — | — | 20,737 (-3,458) | 57.7% / — / **30.4%** | — |

### M5 — Full 4-Player Object Ownership & Enemy Collisions (PRG1)
- **Built ROM SHA-256**: `f275e1bdb95cb34991d721f40fe80b2a336d66d8e1abdd7623565200635c9da4`
- **Reproduction**: `python3 tests/integration/test_4p_objects_enemies.py`, `python3 tests/integration/test_4p_gameplay.py`, `python3 tests/regression/test_solo_parity.py`
- **4P Level 1-1** (with full 4P enemy collisions + 4x carry/ownership active): `mean = 19,017` cyc (36.1% mean headroom), `p95 = 25,453` cyc (14.5% headroom), `p99 = 28,737` cyc, `lag = 2` (2 scroll-column spike frames; target 0 lag in M9 deep pass).
- **1P Solo Regression**: All 4 characters `EXACT` parity, `0` lag frames, `30.5%–33.8%` peak headroom (`-3,490` to `-3,840` cycles faster than vanilla).

### M9 Baseline Pass (Post-M8 + FCEUX-Only Optimization Checkpoint, PRG1)
- **Built ROM SHA-256**: `0c1079165347a5e18f9756c2220aef30e0e7f0bdb7e3a6c6713746393f5b5af6`
- **Additional Structural 6502 Optimizations** (zero physics/behavioral changes):
  - Tight AABB coarse rejection + deferred `MP_BindPlayerForCollision` in `src/multiplayer/collisions.asm` (~2,970 cycles saved on busy enemy frames).
  - `NoEnemyCollision` instant skip, 16-cycle horizontal coarse X-reject on enemy-vs-enemy pairs, zero-velocity early-out in `ApplyObjectPhysicsX`, WRAM `$7D00` O(1) `MP_TileFlags`, and WRAM `$7CB8` O(1) 73-byte `MP_RenderIsSpecial` table in `prg-2-3.asm`.
  - Fast `HandlePlayerState_Normal` path, split signed `ApplyPlayerPhysics`, ultra-lean `MP_FastTileLookup_Player` with on-demand `B | Up` restore, and streamlined `MP_LoadPlayerContext` / `MP_RenderOnePlayer`.
- **Verified Results (FCEUX 2.8.0)**:
  - **4P Level 1-1 (672f reference)**: `lag = 0`, `mean = 18,475.1`, `p95 = 23,389`, `p99 = 25,409`, `max = 27,232` (**`8.56%` worst-case headroom**), `NMI mean = 2,543.1 / max = 3,837`.
  - **1P Solo Regression**: All 4 characters `EXACT` parity, `lag = 0`: Mario `11,927 / 18,334 (38.4%)`, Luigi `12,170 / 18,229 (38.8%)`, Toad `11,958 / 18,467 (38.0%)`, Princess `12,041 / 19,197 (35.5%)`.
  - **M9 Stress Suite (`tests/performance/stress_4p.py`)**: 64f OAM 4-way front priority `[16, 16, 16, 16]` (exact 25% each), Outdoor 4P+DPCM stress (`dpcm_glitches=0`, `mean=24,299`), Wart Boss 4P stress (`mean=22,255`), 900f 3-seed fuzzer (`hangs=0, corrupt=0`).

### Final M5B + M6 + M9 Integrated Release Build (PRG1 & PRG0, FCEUX 2.8.0)
- **Built ROM SHA-256 (PRG1)**: `ced9ca267ad14b2aba2b73969603de690123f9316e6e0364de3b104f47cc89d4` (`roms/smb2_4p.nes`, 128 KB PRG / 256 KB CHR / 8 KB WRAM, NES-TSROM MMC3)
- **Built ROM SHA-256 (PRG0)**: `8e09260f5005a16d0cc119810720d00ce041501e2666ee113e367d2ad889f1ce`
- **Additional Optimizations**: O(1) 19-entry `RenderSprite` jump table (`MP_RenderIsSpecial`), carried-player simulation fast-path (skips full `HandlePlayerState` + tile collision while carried, saving ~1,500 cycles/carried player), vertical offscreen OAM early-out in `MP_RenderOnePlayer`, and Bank A-B cold lifecycle dispatch (`MP_BankA_ColdDispatch` keeping all hot code resident in Bank 0-1 with zero hot bank switches).
- **Verified Results (FCEUX 2.8.0, NTSC 29,780.5 cyc/frame)**:
  - **4P Level 1-1 (672f reference, full M5B+M6 active)**: **`lag = 0`**, `mean = 19,742.0` (`33.7%` mean headroom), `p95 = 24,937`, `p99 = 26,568`, `max = 28,483` (**`4.36%` worst-case headroom**), `NMI mean = 2,543.1 / max = 3,837`.
  - **M5B 4P Player Carry/Resist/Escape/Throw (4,491f)**: **`lag = 0`**; 12/12 directed pairs + 64/64 assignments / 456/456 directed relations PASS.
  - **M6 Advanced Predictive Camera (2,459f + 64-assignment W1-1 drop)**: **`lag = 0`** across all 64 assignments (`emerg = 0`, `v_osc = 0`, `pred_accuracy = 96.7%`).
  - **M9 Stress Suite (`tests/performance/stress_4p.py`)**:
    - OAM 4-way front priority (64f): exact `[16, 16, 16, 16]` (25% each).
    - Outdoor 4P + DPCM stress: `mean = 24,397.4`, `p95 = 27,867`, `p99 = 28,677`, `max = 29,057` (**`+2.4%` positive peak headroom**), `dpcm_glitches = 0`.
    - Wart Boss 4P stress: `mean = 22,120.4`, `p95 = 29,053`, `p99 = 29,597`, `max = 30,636`.
    - 900-frame 3-seed fuzzer: `hangs = 0`, `corrupt = 0`.
  - **1P Solo Regression (`tests/regression/test_solo_parity.py`)**: All 4 characters **`EXACT`** bit-for-bit physics parity, **`lag = 0`**: Mario `11,932 / 18,349 (38.4%)`, Luigi `12,175 / 18,243 (38.7%)`, Toad `11,963 / 18,477 (38.0%)`, Princess `12,047 / 19,236 (35.4%)`.
  - **PAL 50 Hz (`--pal 1` in FCEUX)**: Four Score (`dpcm_glitches = 0`), 4P Gameplay (`lag = 0`), M5B Carry/Throw (`12/12, lag = 0`), M6 Camera (`v_osc = 0, lag = 0`).
