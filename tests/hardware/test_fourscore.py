#!/usr/bin/env python3
"""Automated hardware Four Score (ON & OFF) + DPCM resilience test."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT_DIR / "tools" / "profiling"))

from emulator_runner import run_fceux_json


def main() -> int:
    rom_path = ROOT_DIR / "roms" / "smb2_4p.nes"
    lua_path = ROOT_DIR / "tests" / "lua" / "test_fourscore.lua"

    all_ok = True
    for fs_on in (True, False):
        label = "FourScore=ON " if fs_on else "FourScore=OFF"
        run_info, data = run_fceux_json(
            rom_path,
            lua_path,
            fourscore=fs_on,
            timeout_s=30.0,
            config={"expect_fs": 1 if fs_on else 0},
        )
        ok = (not run_info["timed_out"]) and bool(data.get("pass"))
        status = "PASS" if ok else "FAIL"
        print(
            f"[{status}] {label}: detected={data.get('fs_detected')} "
            f"sig=({data.get('sig1', -1):#04x},{data.get('sig2', -1):#04x}) "
            f"dpcm_glitches={data.get('dpcm_glitches')} ({run_info['elapsed_s']}s)"
        )
        if not ok:
            all_ok = False
            print("  Details:", data.get("failures") or run_info)

    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
