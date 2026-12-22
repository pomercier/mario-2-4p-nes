# mario-2-4p-nes

Simultaneous 1–4 player cooperative modification of **Super Mario Bros. 2 (NES / USA)** targeting unmodified physical Nintendo Entertainment System hardware (MMC3 / NES-TSROM: 128 KB PRG-ROM, 256 KB CHR-ROM, 8 KB WRAM; optional Four Score for 1–2P, required Four Score for 3–4P).

## Key Features
- **True 1–4 Player Simultaneous Co-op**: Independent DPCM-safe Four Score controller support, integrated 1–4P Character Select screen, distinct authentic Mario/Luigi/Peach/Toad physics and animations, rotating OAM priority, dynamic area palettes, and vertical left-margin 4P Health HUD.
- **Cooperative Player Lift, Carry, Resist & Throw (M5B)**: Any player can lift, carry, and throw any other player using native SMB2 lift/carry/throw mechanics (including Toad's fast lift, Luigi's jump carry, Peach's float carry, 2 simultaneous carried pairs, animated feet-kick resistance with zero control leakage, 6× rapid rising-edge `A` sliding-window escape with 30-frame recapture cooldown, and deterministic thrown-player-vs-enemy impact).
- **Advanced Asymmetric Predictive Cooperative Camera (M6)**: Elastic horizontal bounds with directional outbound lock, full inward freedom, continuous held-direction auto-unblock and hysteresis; vertically tolerant offscreen simulation (hidden OAM, full world physics/float/tile collisions, fixed-point trajectory prediction, zero vertical oscillation, strict offscreen vs real pit distinction, and rare verified Level 4 invisible emergency reinsertion).
- **Full 20-Level Campaign & 100% Vanilla 1P Solo Parity**: All 20 levels (`1-1`..`7-2`), all 7 bosses (OAM isolated), Subspace, Jars, Vines, Rockets, Bonus Chance, Continue, and Ending credits, while preserving bit-identical 1P solo physics.

## Screenshots

| Title Screen | 4-Player Character Select |
| :---: | :---: |
| ![Title screen](docs/screenshots/title-screen.png) | ![4-player character select](docs/screenshots/character-select-4p.png) |

| World 1-1 · Cooperative Lift & Carry | World 2-1 · 4-Player Desert Co-op | World 7-2 · 4-Player Wart Boss |
| :---: | :---: | :---: |
| ![World 1-1 cooperative lift and carry](docs/screenshots/world-1-1-coop-carry.png) | ![World 2-1 desert four-player co-op](docs/screenshots/world-2-1-desert-4p.png) | ![World 7-2 Wart boss fight with four players](docs/screenshots/world-7-2-wart-boss.png) |

## Create the 4-player ROM

The release requires `Super Mario Bros. 2 (USA) (Rev 1).nes` (PRG1, NES 2.0 header, 262,160 bytes).
The original file's SHA-256 is `7aaaf89257b1653b70104c6ac1539eafa87b714d38a2f118eb419bf6f67f1559`.
The modified title screen displays “🄯 2026 POMERCIER” beneath the Nintendo copyright.

```bash
python3 code.py "Super Mario Bros. 2 (USA) (Rev 1).nes" "Mario2_4P.nes"
```

The standalone script uses Python 3.9+ and the standard library. It verifies the original ROM, bundled xdelta patch and output by SHA-256. It only creates a new destination file. The verified output is 393,232 bytes with SHA-256 `d98399a6f2ca9ef8a5ea834d70f16634b5b1b9712a30fa246673ce05efb17ecb`.

## Rebuild and modify the project

Clone the pinned disassembly and install or build `asm6f` as described in [Upstream & Toolchain](docs/upstream.md). The setup command imports only assembly source and applies the multiplayer overlay.

```bash
git clone https://github.com/Xkeeper0/smb2.git /path/to/smb2-upstream
python3 tools/prepare_upstream.py /path/to/smb2-upstream
python3 build.py "Super Mario Bros. 2 (USA) (Rev 1).nes" "Mario2_4P.nes"
```

Optional flags:
- `--vanilla` — rebuild unmodified PRG0/PRG1 baseline (exact official SHA-256 verification)
- `--target {auto,prg0,prg1}` — explicitly target PRG0 or PRG1
- `--xdelta smb2_4p.xdelta` — emit an `xdelta3` patch for command-line use
- `--symbols` — emit assembler listings and FCEUX `.nl` debug symbols in `build/symbols/`

No Nintendo ROMs or CHR binaries are stored in this repository. Original graphics resources are extracted deterministically from the user-supplied ROM at build time. The builder rejects output paths that would overwrite the source.

## Applying the release patch

Use the [browser patcher](https://pomercier.github.io/mario-2-4p-nes/), the standalone Python patcher ([`code.py`](code.py)), the [xdelta3 patch](docs/Mario2_4P.xdelta), or the [IPS patch](docs/Mario2_4P.ips).
The browser patcher runs entirely on the user's device and verifies the input, patch and output against the [release manifest](docs/release-manifest.json).
To preview it locally, run `python3 -m http.server 8000 --directory docs` and open `http://localhost:8000/`.

```bash
python3 code.py "Super Mario Bros. 2 (USA) (Rev 1).nes" Mario2_4P.nes
xdelta3 -d -s "Super Mario Bros. 2 (USA) (Rev 1).nes" docs/Mario2_4P.xdelta Mario2_4P.nes
```

To regenerate the IPS patch locally from verified files, run:

```bash
python3 tools/create_ips.py --manifest docs/release-manifest.json "Super Mario Bros. 2 (USA) (Rev 1).nes" Mario2_4P.nes docs/Mario2_4P.ips
```

When preparing a new release, regenerate the uncompressed xdelta patch with `xdelta3 -S none -A -e -s original.nes modified.nes docs/Mario2_4P.xdelta`, regenerate `docs/Mario2_4P.ips` with `tools/create_ips.py`, update `docs/release-manifest.json` with the new sizes and hashes, then run `python3 tools/sync_python_patch.py`.

## Documentation
- [Architecture](docs/architecture.md)
- [Memory & Bank Map](docs/memory-map.md)
- [Performance & Profiling](docs/performance.md)
- [Compatibility](docs/compatibility.md)
- [Upstream & Toolchain](docs/upstream.md)
- [Development Status](docs/development-status.md)
