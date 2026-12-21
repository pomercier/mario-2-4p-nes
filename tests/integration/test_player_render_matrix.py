#!/usr/bin/env python3
"""Exhaustively exercise the real FCEUX multiplayer renderer with controlled states."""
from pathlib import Path
import re
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.profiling.emulator_runner import run_fceux_json
from tools.profiling.source_reference import require_source_rom

require_source_rom()
listing = (ROOT/"build/work/output.lst").read_text()
sites = [int(a,16) for a in re.findall(r"([0-9A-F]{5})\s+20\s+[0-9A-F]{2}\s+[0-9A-F]{2}\s+JSR MP_RenderAllPlayers\s*$",listing,re.M)]
assert sites
prefix = (ROOT/"tests/lua/test_4p_pvp_sprite_hud.lua").read_text().split("track_lag = true")[0]
script = prefix + (ROOT/"tests/lua/test_player_render_matrix.lua").read_text().replace("@SITES@",",".join(map(str,sites)))
with tempfile.TemporaryDirectory(prefix="m2_render_matrix_") as folder:
    lua = Path(folder)/"matrix.lua"
    lua.write_text(script)
    info,result = run_fceux_json(ROOT/"roms/smb2_4p.nes",lua,fourscore=True,timeout_s=60)
print(info["returncode"],result)
assert info["returncode"] == 0 and not info["timed_out"] and result.get("pass")
