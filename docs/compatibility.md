# Compatibility Matrix

All emulator validation is performed **exclusively in FCEUX** targeting unmodified NES-TSROM (MMC3 Mapper 4) hardware. Historical results used FCEUX 2.8.0; the current 2026-12-14 checkpoint used FCEUX 2.8.1.

Current modified PRG1 and PRG0 candidate builds retain 128 KiB PRG, 256 KiB CHR, 8 KiB WRAM. Current PRG1 functional checks and the selected PRG0/PAL compatibility cases passed; NTSC zero-lag stress remains failed. See [development status](development-status.md) for exact hashes and evidence. **Physical NES, Four Score and cartridge validation remain NOT STARTED.** No claim of real hardware compatibility is implied by an emulator pass.

## 1. ROM Variants

| Variant | Vanilla Baseline Build | Multiplayer Build (4P) | Emulator Validation (FCEUX 2.8.0) | Physical Hardware Validation |
|---|---|---|---|---|
| **NTSC USA PRG1 (Rev 1)** | EMULATOR VALIDATED (`6ca47e9da...`) | EMULATOR VALIDATED (`ced9ca26...`) | EMULATOR VALIDATED (all 11 suites: 4P 1-1 `lag=0`, 456/456 M5B, 64/64 M6 drop, 20 levels, 7 bosses, solo parity, xdelta3 `17,646 B`) | NOT STARTED |
| **NTSC USA PRG0** | EMULATOR VALIDATED (`47ba60fad...`) | EMULATOR VALIDATED (`8e09260f...`) | EMULATOR VALIDATED (`test_prg0_pal_matrix.py`: M5, M5B 12/12 `lag=0`, M6 `v_osc=0 lag=0`) | NOT STARTED |
| **PAL 50 Hz (FCEUX `--pal 1`)** | — | EMULATOR VALIDATED (PRG1 ROM in PAL mode) | EMULATOR VALIDATED (Four Score `0` DPCM glitches, 4P Gameplay `lag=0`, M5B 12/12 `lag=0`, M6 `v_osc=0 lag=0`) | NOT STARTED |
| **Super Mario USA (Japan)** | NOT STARTED | NOT STARTED | NOT STARTED | NOT STARTED |

## 2. Host Platforms (`build.py`)

| Platform | Status | Notes |
|---|---|---|
| Linux x86_64 | EMULATOR VALIDATED | Verified with Python 3.14, gcc, `asm6f`, `xdelta3`, FCEUX 2.8.0 |
| Windows | NOT STARTED | Untested |
| macOS Intel | NOT STARTED | Untested |
| macOS ARM64 | NOT STARTED | Untested |

## 3. Physical NES / Flashcart Compatibility
- **Mapper**: Standard unmodified **MMC3 (Mapper 4, NES-TSROM)**: 128 KB PRG-ROM, 256 KB CHR-ROM, 8 KB WRAM (`$6000-$7FFF`), horizontal/vertical hardware mirroring control, no overclocking, no emulator-only extensions.
- **Controllers**: Standard 2-controller ports (1P–2P; Four Score optional), genuine NES Four Score (`$10/$20` signatures, 24-bit DPCM-safe consensus read) required for 3P–4P.
- **Physical NES verification (NES-001 / NES-101 / EverDrive N8 / PowerPak + real Four Score)**: **NOT STARTED** (must be verified on real hardware before declaring `HARDWARE VALIDATED`).

### Physical acceptance gate

The following remain **NOT STARTED** on physical hardware. Record console/flashcart/Four Score models, candidate SHA-256 and observation for each run:

| Configuration or scenario | Required observation |
|---|---|
| Without Four Score, 1P and 2P | Both ports respond correctly; 3P and 4P unavailable |
| With genuine Four Score | 1P, 2P, 3P and 4P select and play with independent inputs |
| DPCM-active multiplayer | No spontaneous input bits, controller cross-talk or lost inputs |
| Player collisions, carrying and transitions | Correct ownership, independent controls, stable camera and HUD |
| Dense object/boss encounters | No unacceptable frame delays or permanent sprite loss |
| Continuous campaign | No hang, memory corruption, transition lock or save-state dependence |

The present candidate remains blocked from release certification by its NTSC stress failures, even though the functional emulator checks pass.
