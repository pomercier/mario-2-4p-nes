#!/usr/bin/env python3
"""
mario-2-4p-nes deterministic ROM builder.

Usage:
    python3 build.py "<input_rom.nes>" "<output_rom.nes>" [--vanilla] [--target auto|prg0|prg1|sm_usa] [--xdelta <out.xdelta>]
"""

from __future__ import annotations

import argparse
import hashlib
import os
import platform
import shutil
import struct
import subprocess
import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent
SRC_UPSTREAM_DIR = ROOT_DIR / "src" / "upstream"
SRC_DIR = ROOT_DIR / "src"
BUILD_WORK_DIR = ROOT_DIR / "build" / "work"
TOOLS_BIN_DIR = ROOT_DIR / "tools" / "bin"
ASM6F_SRC = ROOT_DIR / "tools" / "vendor" / "asm6f" / "asm6f.c"

# Known official SMB2 ROM SHA-256 definitions (headerless PRG+CHR body and standard iNES 1.0).
KNOWN_VARIANTS = {
    "prg0": {
        "name": "Super Mario Bros. 2 (USA) (PRG0)",
        "ines1_sha256": "47ba60fad332fdea5ae44b7979fe1ee78de1d316ee027fea2ad5fe3c0d86f25a",
        "prg_sha256": None,  # Populated/verified if PRG0 supplied
        "chr_sha256": "08443c183631292e36bb4e111fefccbff76f5052d12c4daa1200cb2a054807e4",
        "asm_flags": [],
        "chr_filename": "smb2.chr",
    },
    "prg1": {
        "name": "Super Mario Bros. 2 (USA) (Rev 1 / PRG1)",
        "ines1_sha256": "6ca47e9da206914730895e45fef4f7393e59772c1c80e9b9befc1a01d7ecf724",
        "body_sha256": "728d0ca6751b0c039fc3e34f2e7f27a870afcab30f5e270244ac40979c5f69ca",
        "prg_sha256": "18a1731ac05ee7421a86c1ba033a59b6900fd83b55ed9840afebe86573935639",
        "chr_sha256": "08443c183631292e36bb4e111fefccbff76f5052d12c4daa1200cb2a054807e4",
        "asm_flags": ["-dREV_A"],
        "chr_filename": "smb2.chr",
    },
    "sm_usa": {
        "name": "Super Mario USA (Japan)",
        "ines1_sha256": None,
        "chr_sha256": None,
        "asm_flags": ["-dSM_USA"],
        "chr_filename": "smusa.chr",
    },
}

INES1_HEADER_USA = bytes.fromhex("4e45531a081040000000000000000000")
INES1_HEADER_JP = bytes.fromhex("4e45531a081041000000000000000000")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def inspect_input_rom(rom_path: Path) -> dict:
    if not rom_path.is_file():
        raise RuntimeError(f"Input ROM not found: {rom_path}")

    raw = rom_path.read_bytes()
    if len(raw) < 16 or raw[:4] != b"NES\x1a":
        raise RuntimeError(f"Invalid NES ROM header (missing 'NES\\x1a' magic): {rom_path}")

    prg_banks_16k = raw[4]
    chr_banks_8k = raw[5]
    flags6 = raw[6]
    flags7 = raw[7]
    is_nes2 = (flags7 & 0x0C) == 0x08
    mapper = ((flags6 >> 4) & 0x0F) | (flags7 & 0xF0)
    mirroring = "vertical" if (flags6 & 0x01) else "horizontal"
    has_trainer = bool(flags6 & 0x04)

    if has_trainer:
        raise RuntimeError("ROMs with 512-byte trainers are not supported.")

    prg_size = prg_banks_16k * 16384
    chr_size = chr_banks_8k * 8192
    expected_len = 16 + prg_size + chr_size
    if len(raw) != expected_len:
        raise RuntimeError(
            f"Unexpected ROM size: got {len(raw)} bytes, header declares {expected_len} bytes "
            f"(PRG={prg_size}, CHR={chr_size})."
        )

    if mapper != 4 or prg_size != 131072 or chr_size != 131072:
        raise RuntimeError(
            f"Unsupported ROM hardware config: mapper={mapper}, PRG={prg_size}, CHR={chr_size}. "
            f"Expected MMC3 (mapper 4), 128KB PRG, 128KB CHR."
        )

    body = raw[16:]
    prg = body[:prg_size]
    chr_data = body[prg_size:]

    full_sha = sha256_bytes(raw)
    body_sha = sha256_bytes(body)
    prg_sha = sha256_bytes(prg)
    chr_sha = sha256_bytes(chr_data)
    ines1_usa_sha = sha256_bytes(INES1_HEADER_USA + body)

    detected = None
    if ines1_usa_sha == KNOWN_VARIANTS["prg0"]["ines1_sha256"]:
        detected = "prg0"
    elif ines1_usa_sha == KNOWN_VARIANTS["prg1"]["ines1_sha256"]:
        detected = "prg1"
    else:
        # Check whether this is Super Mario USA (vertical mirroring bit set + ASCII tag)
        if b"SUPER MARIO USA" in prg:
            detected = "sm_usa"

    if detected is None:
        raise RuntimeError(
            "Unrecognized Super Mario Bros. 2 ROM variant.\n"
            f"  File SHA-256      : {full_sha}\n"
            f"  iNES 1.0 SHA-256  : {ines1_usa_sha}\n"
            f"  PRG+CHR SHA-256   : {body_sha}\n"
            "Expected NTSC USA PRG0, NTSC USA PRG1 (Rev 1), or Super Mario USA (J)."
        )

    return {
        "path": rom_path,
        "format": "NES 2.0" if is_nes2 else "iNES 1.0",
        "mapper": mapper,
        "mirroring": mirroring,
        "prg_size": prg_size,
        "chr_size": chr_size,
        "full_sha256": full_sha,
        "body_sha256": body_sha,
        "prg_sha256": prg_sha,
        "chr_sha256": chr_sha,
        "ines1_sha256": ines1_usa_sha,
        "variant": detected,
        "prg": prg,
        "chr": chr_data,
    }


def ensure_asm6f() -> Path:
    exe_name = "asm6f.exe" if platform.system() == "Windows" else "asm6f"
    local_bin = TOOLS_BIN_DIR / exe_name
    if local_bin.is_file() and os.access(local_bin, os.X_OK):
        return local_bin

    which_bin = shutil.which("asm6f")
    if which_bin:
        return Path(which_bin)

    if ASM6F_SRC.is_file():
        cc = shutil.which("gcc") or shutil.which("clang") or shutil.which("cc")
        if cc:
            TOOLS_BIN_DIR.mkdir(parents=True, exist_ok=True)
            subprocess.run([cc, "-O2", "-o", str(local_bin), str(ASM6F_SRC)], check=True)
            return local_bin

    raise RuntimeError(
        "asm6f assembler not found. Place asm6f in tools/bin/ or install it in PATH."
    )


def verify_output_rom(rom_bytes: bytes, expected_prg: int, expected_chr: int) -> dict:
    if len(rom_bytes) < 16 or rom_bytes[:4] != b"NES\x1a":
        raise RuntimeError("Generated ROM has invalid iNES header.")

    prg_size = rom_bytes[4] * 16384
    chr_size = rom_bytes[5] * 8192
    mapper = ((rom_bytes[6] >> 4) & 0x0F) | (rom_bytes[7] & 0xF0)

    if prg_size != expected_prg or chr_size != expected_chr:
        raise RuntimeError(
            f"Generated ROM size mismatch: got PRG={prg_size}, CHR={chr_size}; "
            f"expected PRG={expected_prg}, CHR={expected_chr}."
        )
    if len(rom_bytes) != 16 + prg_size + chr_size:
        raise RuntimeError(
            f"Generated ROM byte length mismatch: {len(rom_bytes)} != {16 + prg_size + chr_size}."
        )
    if mapper != 4:
        raise RuntimeError(f"Generated ROM mapper mismatch: got {mapper}, expected 4 (MMC3).")

    # Check 6502 interrupt vectors at end of PRG-ROM ($FFFA-$FFFF)
    prg = rom_bytes[16 : 16 + prg_size]
    nmi, reset, irq = struct.unpack("<HHH", prg[-6:])
    if not (0xC000 <= nmi <= 0xFFF9 and 0xC000 <= reset <= 0xFFF9):
        raise RuntimeError(
            f"Invalid 6502 vectors in fixed bank: NMI=${nmi:04X}, RESET=${reset:04X}, IRQ=${irq:04X}"
        )

    return {
        "size": len(rom_bytes),
        "mapper": mapper,
        "prg_size": prg_size,
        "chr_size": chr_size,
        "nmi": nmi,
        "reset": reset,
        "irq": irq,
        "sha256": sha256_bytes(rom_bytes),
        "prg_sha256": sha256_bytes(prg),
        "chr_sha256": sha256_bytes(rom_bytes[16 + prg_size :]),
    }


def stage_work_tree(work_dir: Path, chr_data: bytes, chr_filename: str, multiplayer: bool) -> None:
    if work_dir.exists():
        shutil.rmtree(work_dir)
    work_dir.mkdir(parents=True, exist_ok=True)

    # Mirror src/upstream into work_dir so upstream relative includes ("src/...") resolve deterministically.
    shutil.copytree(SRC_UPSTREAM_DIR, work_dir / "src")
    # Move top-level upstream files out of work_dir/src to work_dir root
    for top_file in ("smb2.asm", "config.asm", "constants.asm"):
        src_top = work_dir / "src" / top_file
        if src_top.is_file():
            shutil.move(str(src_top), str(work_dir / top_file))

    # Write extracted original CHR
    (work_dir / chr_filename).write_bytes(chr_data)

    if multiplayer:
        # Copy multiplayer and hardware modules into work_dir/src/
        for subdir in ("multiplayer", "hardware"):
            src_sub = SRC_DIR / subdir
            if src_sub.is_dir():
                shutil.copytree(src_sub, work_dir / "src" / subdir, dirs_exist_ok=True)
        mp_top = SRC_DIR / "smb2_mp.asm"
        if mp_top.is_file():
            shutil.copy2(mp_top, work_dir / "smb2_mp.asm")
        # Build expanded multiplayer CHR-ROM from extracted original CHR
        sys.path.insert(0, str(ROOT_DIR / "tools" / "builder"))
        import chr_packer  # type: ignore

        mp_chr = chr_packer.build_multiplayer_chr(chr_data)
        (work_dir / "smb2_mp.chr").write_bytes(mp_chr)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Build mario-2-4p-nes ROM from an original SMB2 ROM.")
    parser.add_argument("input_rom", help="Path to original Super Mario Bros. 2 (.nes) ROM")
    parser.add_argument("output_rom", help="Path to write built (.nes) ROM")
    parser.add_argument(
        "--vanilla",
        action="store_true",
        help="Assemble unmodified vanilla SMB2 ROM (baseline verification)",
    )
    parser.add_argument(
        "--target",
        choices=["auto", "prg0", "prg1", "sm_usa"],
        default="auto",
        help="Target ROM revision (default: auto-detect from input ROM)",
    )
    parser.add_argument(
        "--symbols",
        action="store_true",
        help="Emit assembler listing (.lst) and FCEUX debug name-list (.nl) files in build/",
    )
    parser.add_argument(
        "--xdelta",
        type=str,
        default=None,
        help="Optional output path for an xdelta3 patch against input_rom",
    )
    args = parser.parse_args(argv)

    input_path = Path(args.input_rom).resolve()
    output_path = Path(args.output_rom).resolve()
    # Pin this development checkout's input without imposing a personal path
    # on portable builds in other checkouts.
    if ROOT_DIR == Path("/home/pomercier/Disque_dur/mario2_4p"):
        from tools.profiling.source_reference import require_source_rom

        try:
            canonical = require_source_rom().resolve()
        except (OSError, ValueError) as exc:
            parser.error(str(exc))
        if input_path != canonical:
            parser.error(f"Local builds must use the canonical source ROM: {canonical}")
    destinations = [output_path]
    if args.xdelta:
        destinations.append(Path(args.xdelta).resolve())
    for destination in destinations:
        if destination == input_path or (
            destination.exists() and input_path.exists()
            and destination.samefile(input_path)
        ):
            parser.error("The source ROM is read-only; use a different output path.")

    print(f"[1/6] Inspecting input ROM: {input_path}")
    info = inspect_input_rom(input_path)
    variant = info["variant"] if args.target == "auto" else args.target
    vmeta = KNOWN_VARIANTS[variant]
    print(f"      Format   : {info['format']} (Mapper {info['mapper']} MMC3, {info['mirroring']} mirroring)")
    print(f"      Detected : {KNOWN_VARIANTS[info['variant']]['name']} [{info['variant']}]")
    print(f"      Target   : {vmeta['name']} [{variant}]")
    print(f"      File SHA : {info['full_sha256']}")
    print(f"      iNES1 SHA: {info['ines1_sha256']}")
    print(f"      CHR SHA  : {info['chr_sha256']}")

    print("[2/6] Checking assembler toolchain (asm6f)...")
    asm6f = ensure_asm6f()
    print(f"      Assembler: {asm6f}")

    multiplayer = not args.vanilla
    if multiplayer and not (SRC_DIR / "smb2_mp.asm").is_file():
        raise RuntimeError(
            "Multiplayer entry file src/smb2_mp.asm not found. Use --vanilla for baseline build."
        )

    print("[3/6] Staging sources and extracting original CHR resources...")
    stage_work_tree(BUILD_WORK_DIR, info["chr"], vmeta["chr_filename"], multiplayer=multiplayer)

    entry_asm = "smb2_mp.asm" if multiplayer else "smb2.asm"
    out_tmp = BUILD_WORK_DIR / "output.nes"
    cmd = [str(asm6f)] + list(vmeta["asm_flags"])
    if args.symbols:
        cmd.extend(["-n", "-l"])
    cmd.extend([entry_asm, str(out_tmp)])
    if args.symbols:
        cmd.append(str(BUILD_WORK_DIR / "output.lst"))

    print(f"[4/6] Assembling {entry_asm} ({' '.join(vmeta['asm_flags']) or 'PRG0'})...")
    res = subprocess.run(cmd, cwd=BUILD_WORK_DIR, capture_output=True, text=True)
    if res.returncode != 0:
        print(res.stdout)
        print(res.stderr, file=sys.stderr)
        raise RuntimeError(f"Assembly failed with exit code {res.returncode}")

    rom_bytes = out_tmp.read_bytes()
    expected_prg = 131072
    expected_chr = 262160 - 16 - 131072 if not multiplayer else 262164 - 4  # 128KB vanilla, 256KB MP
    expected_chr = 131072 if not multiplayer else 262144

    print("[5/6] Verifying hardware constraints and vectors...")
    out_info = verify_output_rom(rom_bytes, expected_prg=expected_prg, expected_chr=expected_chr)

    output_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_dest = output_path.with_suffix(output_path.suffix + ".tmp")
    tmp_dest.write_bytes(rom_bytes)
    tmp_dest.replace(output_path)

    if args.symbols:
        sym_dir = ROOT_DIR / "build" / "symbols"
        sym_dir.mkdir(parents=True, exist_ok=True)
        for ext in ("*.lst", "*.nl"):
            for f in BUILD_WORK_DIR.glob(ext):
                shutil.copy2(f, sym_dir / f.name)

    if args.xdelta:
        xdelta_bin = shutil.which("xdelta3")
        if not xdelta_bin:
            raise RuntimeError("xdelta3 not found in PATH.")
        patch_path = Path(args.xdelta).resolve()
        patch_path.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(
            [xdelta_bin, "-f", "-e", "-s", str(input_path), str(output_path), str(patch_path)],
            check=True,
        )
        print(f"      Patch    : {patch_path} (SHA-256: {sha256_bytes(patch_path.read_bytes())})")

    print(f"[6/6] Build complete: {output_path}")
    print(f"      Size     : {out_info['size']} bytes (PRG={out_info['prg_size']}, CHR={out_info['chr_size']})")
    print(f"      Vectors  : NMI=${out_info['nmi']:04X}, RESET=${out_info['reset']:04X}, IRQ=${out_info['irq']:04X}")
    print(f"      SHA-256  : {out_info['sha256']}")

    if not multiplayer and vmeta["ines1_sha256"]:
        if out_info["sha256"] != vmeta["ines1_sha256"]:
            raise RuntimeError(
                f"Vanilla build mismatch! Expected {vmeta['ines1_sha256']}, got {out_info['sha256']}"
            )
        print("      Baseline : EXACT BYTE-FOR-BYTE MATCH WITH OFFICIAL ROM!")

    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
