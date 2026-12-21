#!/usr/bin/env python3
"""Automated Character Select edge-case tests (Four Score OFF & 4P conflict/cancel/launch)."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT_DIR / "tools" / "profiling"))

from emulator_runner import run_fceux_json


def main() -> int:
    rom_path = ROOT_DIR / "roms" / "smb2_4p.nes"
    lua_path = ROOT_DIR / "tests" / "lua" / "test_char_select_edges.lua"

    all_ok = True
    for mode, fs in [("no_fs", False), ("edges_4p", True)]:
        run_info, data = run_fceux_json(
            rom_path,
            lua_path,
            fourscore=fs,
            timeout_s=30.0,
            config={"mode": mode},
        )
        ok = (not run_info["timed_out"]) and bool(data.get("pass"))
        print(f"[{'PASS' if ok else 'FAIL'}] char_select/{mode} (fourscore={fs}) ({run_info['elapsed_s']}s)")
        if not ok:
            all_ok = False
            print("  Details:", data.get("failures") or run_info)
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
