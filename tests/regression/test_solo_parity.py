#!/usr/bin/env python3
"""Verify 1-player semantic physics parity & CPU headroom against vanilla PRG1 baseline."""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT_DIR / "tools" / "profiling"))

from emulator_runner import parse_nl_symbols, run_fceux_json

CHAR_NAMES = {0: "Mario", 1: "Princess", 2: "Toad", 3: "Luigi"}


def main() -> int:
    rom_path = ROOT_DIR / "roms" / "smb2_4p.nes"
    lua_path = ROOT_DIR / "tests" / "lua" / "baseline_solo.lua"
    baseline = json.loads((ROOT_DIR / "artifacts" / "baseline_vanilla_prg1.json").read_text())
    syms = parse_nl_symbols(ROOT_DIR / "build" / "symbols")

    all_ok = True
    for cid in (0, 3, 2, 1):
        name = CHAR_NAMES[cid]
        run_info, data = run_fceux_json(
            rom_path,
            lua_path,
            fourscore=False,
            timeout_s=30.0,
            config={
                "char_id": cid,
                "addr_nmi": hex(syms["NMI"]),
                "addr_nmi_exit": hex(syms["NMI_Exit"]),
                "addr_wait_nmi": hex(syms["WaitForNMI"]),
            },
        )
        if run_info["timed_out"] or run_info["returncode"] != 0 or not data:
            print(f"[FAIL] {name}: runner error {run_info}")
            return 1

        ref = baseline[name]
        # Compare trace frame-by-frame
        mismatches = []
        t_ref = ref["trace"]
        t_got = data["trace"]
        if len(t_ref) != len(t_got):
            mismatches.append(f"trace len {len(t_got)} != {len(t_ref)}")
        for a, b in zip(t_ref, t_got):
            if a != b:
                mismatches.append(f"f={a['f']}: got={b} want={a}")
                if len(mismatches) >= 3:
                    break

        wc = data["work_cycles"]
        rwc = ref["work_cycles"]
        ok = (
            len(mismatches) == 0
            and data["lag_frames"] == 0
            and data["reached_outdoor"] is True
            # The multiplayer menu commits CurrentCharacter on confirmation,
            # not on cursor movement. Validate the in-game trace itself.
            and data.get("target_char") == cid
            and bool(t_got)
            and all(frame.get("char") == cid for frame in t_got)
            and wc["n"] > 0
        )
        status = "PASS" if ok else "FAIL"
        delta_mean = wc["mean"] - rwc["mean"]
        delta_max = wc["max"] - rwc["max"]
        print(
            f"[{status}] {name:8s}: parity={'EXACT' if not mismatches else 'DIFF'} "
            f"outdoor={data['reached_outdoor']} lag={data['lag_frames']} "
            f"work[mean={wc['mean']:.0f} ({delta_mean:+.0f}) max={wc['max']} ({delta_max:+d}) "
            f"headroom={wc['headroom_pct_at_max']:.1f}%]"
        )
        if not ok:
            all_ok = False
        if mismatches:
            for m in mismatches:
                print("  DIFF:", m)

    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
