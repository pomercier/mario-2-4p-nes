#!/usr/bin/env python3
"""Exercise crystal ownership and gate progression in a real 4P session."""
from pathlib import Path
import sys, tempfile
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tools.profiling.emulator_runner import run_fceux_json
from tools.profiling.source_reference import require_source_rom
require_source_rom()
prefix=(ROOT/'tests/lua/test_20_levels_bosses.lua').read_text().split('-- PHASE 1: Validate')[0]
script=prefix+(ROOT/'tests/lua/test_crystal_gate.lua').read_text()
with tempfile.TemporaryDirectory() as d:
    p=Path(d)/'test.lua';p.write_text(script)
    run,result=run_fceux_json(ROOT/'roms/smb2_4p.nes',p,fourscore=True,timeout_s=45)
print(result)
assert run['returncode']==0 and result.get('pass')
