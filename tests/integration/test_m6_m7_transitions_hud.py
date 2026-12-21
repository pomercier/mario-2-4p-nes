#!/usr/bin/env python3
"""Automated Milestone 6 + Milestone 7 integration tests (Transitions, Subspace, HUD, Pause, Hawkmouth, Continue)."""

from __future__ import annotations

import json
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "profiling"))

from emulator_runner import run_fceux  # noqa: E402

ROM = ROOT / "roms" / "smb2_4p.nes"
LUA_A = ROOT / "tests" / "lua" / "test_m6_m7_transitions_hud.lua"
LUA_B = ROOT / "tests" / "lua" / "test_m6_m7_campaign.lua"


def run_case(label: str, lua_path: Path, timeout_s: float = 45.0) -> dict:
    with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as tf:
        res_path = Path(tf.name)
    try:
        res = run_fceux(
            ROM,
            lua_path,
            fourscore=True,
            timeout_s=timeout_s,
            env_extra={"M2_RESULT_PATH": str(res_path)},
        )
        if not res_path.is_file() or res_path.stat().st_size == 0:
            raise RuntimeError(f"{label}: no JSON output (rc={res['returncode']}, timed_out={res['timed_out']})")
        data = json.loads(res_path.read_text(encoding="utf-8"))
        data["elapsed_s"] = res["elapsed_s"]
        return data
    finally:
        res_path.unlink(missing_ok=True)


def main() -> int:
    ok = True

    da = run_case("M6/M7 Transitions, HUD, Pause & Subspace", LUA_A)
    status_a = "PASS" if da.get("pass") else "FAIL"
    print(f"[{status_a}] M6/M7 Transitions, HUD, Pause & Subspace ({da['elapsed_s']}s)")
    print(f"  dual_door_owner={da['dual_door_owner']} subspace={da['entered_subspace']} "
          f"mushroom={da['mushroom_collected']} heart2={da['second_heart']} returned_main={da['returned_main']}")
    if not da.get("pass"):
        print(f"  FAILURES: {da.get('failures')}")
        ok = False

    db = run_case("M6/M7 Collective GameOver/Continue & Non-P1 Hawkmouth Clear", LUA_B)
    status_b = "PASS" if db.get("pass") else "FAIL"
    print(f"[{status_b}] M6/M7 Collective GameOver/Continue & Non-P1 Hawkmouth ({db['elapsed_s']}s)")
    print(f"  gameover={db['saw_gameover']} post_continue={db['post_cont_gameplay']} "
          f"hawk_cleared={db['hawk_cleared']} credits={db['credits']}")
    if not db.get("pass"):
        print(f"  FAILURES: {db.get('failures')}")
        ok = False

    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
