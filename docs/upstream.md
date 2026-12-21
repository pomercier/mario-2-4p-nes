# Upstream Sources & Pinned Dependencies

## 1. Primary Disassembly Reference
- **Repository**: https://github.com/Xkeeper0/smb2
- **Pinned Commit**: `b73415e1953d7fdffd4957d5fb43fa7a13844c1c`
- **Documentation**: https://xkeeper0.github.io/smb2/
- **Usage**: `python3 tools/prepare_upstream.py /path/to/smb2-upstream` imports the pinned assembly sources into `src/upstream/` and applies `patches/upstream-multiplayer.patch`. Binary CHR assets are extracted dynamically from the user's supplied ROM by `build.py`.

## 2. Assembler Toolchain
- **Repository**: https://github.com/freem/asm6f
- **Pinned Commit**: `fd03633e7bf2612d7485280b291f9089197ae74b`
- **Build**: Compiled locally via `gcc -O2 -o tools/bin/asm6f tools/vendor/asm6f/asm6f.c`.

## 3. Verified Reference ROM SHA-256 Hashes
- **NTSC USA PRG0 (iNES 1.0)**: `47ba60fad332fdea5ae44b7979fe1ee78de1d316ee027fea2ad5fe3c0d86f25a` — **VERIFIED BYTE-FOR-BYTE** via `build.py --vanilla --target prg0`.
- **NTSC USA PRG1 / Rev 1 (iNES 1.0)**: `6ca47e9da206914730895e45fef4f7393e59772c1c80e9b9befc1a01d7ecf724` — **VERIFIED BYTE-FOR-BYTE** via `build.py --vanilla --target prg1`.
- **Supplied Source ROM (`Super Mario Bros. 2 (USA) (Rev 1).nes`, NES 2.0 header)**:
  - Full file SHA-256: `7aaaf89257b1653b70104c6ac1539eafa87b714d38a2f118eb419bf6f67f1559`
  - Headerless PRG+CHR SHA-256: `728d0ca6751b0c039fc3e34f2e7f27a870afcab30f5e270244ac40979c5f69ca`
  - PRG-ROM SHA-256: `18a1731ac05ee7421a86c1ba033a59b6900fd83b55ed9840afebe86573935639`
  - CHR-ROM SHA-256: `08443c183631292e36bb4e111fefccbff76f5052d12c4daa1200cb2a054807e4`
