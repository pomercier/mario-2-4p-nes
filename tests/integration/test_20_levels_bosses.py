#!/usr/bin/env python3
"""Automated Milestone 8 test: All 20 levels (1-1..7-2), all 6 boss rooms + OAM audit, palettes, and Ending."""

from __future__ import annotations

import json
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "profiling"))

from emulator_runner import run_fceux  # noqa: E402

ROM = ROOT / "roms" / "smb2_4p.nes"
LUA = ROOT / "tests" / "lua" / "test_20_levels_bosses.lua"


def main() -> int:
    with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as tf:
        res_path = Path(tf.name)
    try:
        res = run_fceux(
            ROM,
            LUA,
            fourscore=True,
            timeout_s=90.0,
            env_extra={"M2_RESULT_PATH": str(res_path)},
        )
        if res["timed_out"] or res["returncode"] != 0 or not res_path.is_file() or res_path.stat().st_size == 0:
            print(f"[FAIL] M8 20-Level & Bosses Campaign: no JSON output (rc={res['returncode']}, timed_out={res['timed_out']})")
            return 1
        data = json.loads(res_path.read_text(encoding="utf-8"))
    finally:
        res_path.unlink(missing_ok=True)

    status = "PASS" if data.get("pass") else "FAIL"
    print(f"[{status}] M8 Full 20-Level Campaign, All Bosses & Ending ({res['elapsed_s']}s)")
    print(f"  levels_passed : {data['levels_passed']}/20")
    print(f"  bosses_passed : {data['bosses_passed']}/7 (Birdo, Mouser, Tryclyde, Fryguy, Clawgrip, HawkmouthBoss, Wart)")
    print(f"  palettes      : world2_green={data['world2_pal']} wart_green={data['wart_pal']}")
    print(f"  ending        : ran={data['ending_ran']} credits={data['credits']}")
    if not data.get("pass"):
        print(f"  FAILURES ({len(data['failures'])}): {data['failures'][:12]}")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
