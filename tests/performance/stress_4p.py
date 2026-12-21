#!/usr/bin/env python3
"""Automated Milestone 9 Stress, OAM Flicker Fairness, CPU Profiler & Deterministic Fuzzer."""

from __future__ import annotations

import json
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "profiling"))

from emulator_runner import parse_nl_symbols, run_fceux  # noqa: E402

ROM = ROOT / "roms" / "smb2_4p.nes"
LST = ROOT / "build" / "work" / "output.lst"
LUA = ROOT / "tests" / "lua" / "stress_4p.lua"
NTSC_FRAME_CYCLES = 29780.5


def resolve_symbols() -> dict[str, str]:
    txt = LST.read_text(encoding="utf-8", errors="ignore")
    nmi = re.search(r"([0-9A-F]{5})\s+NMI:", txt)
    nmi_pos = nmi.start()
    rti = re.search(r"([0-9A-F]{5})\s+40\s+RTI", txt[nmi_pos : nmi_pos + 40000])
    wait = re.search(r"([0-9A-F]{5})\s+WaitForNMI:", txt)
    runh = re.search(r"([0-9A-F]{5})\s+RunFrame_Horizontal:", txt)
    common = re.search(r"([0-9A-F]{5})\s+RunFrame_Common:", txt)
    stages = {
        "players": "MP_UpdateAllPlayers",
        "camera": "MP_GetMoveCameraX",
        "screen": "MP_SetAllPlayersScreenPosition",
        "render": "MP_RenderAllPlayers",
        "world": "AreaMainRoutine",
    }
    stage_calls = []
    for stage, label in stages.items():
        # Restrict call sites to the fixed-bank horizontal frame and its
        # common tail; these addresses cannot alias banked routines.
        matches = list(re.finditer(
            rf"([0-9A-F]{{5}})\s+20\s+[0-9A-F]{{2}}\s+[0-9A-F]{{2}}\s+JSR {label}\s*$",
            txt[runh.start():common.start() + 5000], re.MULTILINE,
        ))
        if not matches:
            raise ValueError(f"Missing profiling call site: {label}")
        stage_calls.append(f"{stage}:{int(matches[0].group(1), 16):04X}")
    syms = parse_nl_symbols(ROOT / "build" / "symbols")
    object_call = re.search(r"([0-9A-F]{5})\s+20\s+[0-9A-F]{2}\s+[0-9A-F]{2}\s+JSR HandleEnemyState\s*$", txt, re.MULTILINE)
    if not object_call:
        raise ValueError("Missing object update call site")
    return {
        "M2_NMI_ADDR": f"0x{int(nmi.group(1), 16):04X}",
        "M2_RTI_ADDR": f"0x{int(rti.group(1), 16):04X}",
        "M2_WAIT_ADDR": f"0x{int(wait.group(1), 16):04X}",
        "M2_RUNH_ADDR": f"0x{int(runh.group(1), 16):04X}",
        "M2_PUSH_START_ADDR": hex(syms["MP_ResolvePlayerPush"]),
        "M2_PUSH_END_ADDR": hex(syms["MP_UpdateAllCarriedPlayers"]),
        "M2_STAGE_CALLS": ",".join(stage_calls),
        "M2_OBJECT_CALL_ADDR": hex(int(object_call.group(1), 16)),
        "M2_COLL_START_ADDR": hex(syms["MP_CheckAllPlayersObjectCollision"]),
        "M2_COLL_END_ADDR": hex(syms["CheckObjectCollision_RestoreObjectSlotExit"]),
    }


def main() -> int:
    env = resolve_symbols()
    with tempfile.NamedTemporaryFile(suffix=".json", delete=False) as tf:
        res_path = Path(tf.name)
    env["M2_RESULT_PATH"] = str(res_path)
    try:
        res = run_fceux(ROM, LUA, fourscore=True, timeout_s=90.0, env_extra=env)
        if res["timed_out"] or res["returncode"] != 0 or not res_path.is_file() or res_path.stat().st_size == 0:
            print(f"[FAIL] M9 Stress Suite: no JSON output (rc={res['returncode']}, timed_out={res['timed_out']})")
            return 1
        data = json.loads(res_path.read_text(encoding="utf-8"))
    finally:
        res_path.unlink(missing_ok=True)

    out_hr = (1.0 - data["outdoor"]["max"] / NTSC_FRAME_CYCLES) * 100.0
    wart_hr = (1.0 - data["wart"]["max"] / NTSC_FRAME_CYCLES) * 100.0
    status = "PASS" if data.get("pass") else "FAIL"
    print(f"[{status}] M9 4P Stress, OAM Fairness, Boss CPU & Seeded Fuzzer ({res['elapsed_s']}s)")
    print(f"  OAM player-first phase (64f)   : {data['oam_front_counts']} (expected 12 each)")
    print(f"  OAM enemy-first phase (64f)    : {data['oam_back_counts']} (expected 4 each)")
    print(f"  Outdoor 4P+DPCM stress         : n={data['outdoor']['n']} mean={data['outdoor']['mean']:.1f} "
          f"p95={data['outdoor']['p95']} p99={data['outdoor']['p99']} max={data['outdoor']['max']} "
          f"headroom={out_hr:.1f}% lag={data['outdoor']['lag']} dpcm_glitches={data['dpcm_glitches']}")
    print(f"  Wart Boss 4P stress            : n={data['wart']['n']} mean={data['wart']['mean']:.1f} "
          f"p95={data['wart']['p95']} p99={data['wart']['p99']} max={data['wart']['max']} "
          f"headroom={wart_hr:.1f}% lag={data['wart']['lag']}")
    print(f"  Seeded 4P fuzzing              : frames={data['fuzz']['frames']} seeds={data['fuzz']['seeds']} "
          f"hangs={data['fuzz']['hangs']} corrupt={data['fuzz']['corrupt']}")
    print(f"  PvP push CPU, outdoor / boss   : {data['outdoor_push']} / {data['wart_push']}")
    print(f"  Outdoor stage CPU             : {data['outdoor_stages']}")
    print(f"  Boss stage CPU                : {data['wart_stages']}")
    print(f"  Object dispatch, outdoor/boss : {data['outdoor_objects']} / {data['wart_objects']}")
    print(f"  Collision dispatch, outdoor/boss: {data['outdoor_collisions']} / {data['wart_collisions']}")
    if not data.get("pass"):
        print(f"  FAILURES: {data.get('failures')}")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
