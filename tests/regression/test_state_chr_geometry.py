#!/usr/bin/env python3
"""Exhaustively check the multiplayer state-bank mapping against the local source."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.profiling.source_reference import require_source_rom
from tools.builder.chr_packer import (
    ORIG_CHAR_BANKS_BIG, PAIR_2P_BANKS, PAIRS_8_FOR_4P, PAIRS_16_FOR_2P,
    MP2_SMALL_BANKS, MP4_STATE_BASE, _get_pair, _swap_color_1_and_3, _fill_eye_whites,
)

src = require_source_rom().read_bytes()[16+128*1024:]
dst = (ROOT/"roms/smb2_4p.nes").read_bytes()[16+128*1024:]
assert dst[:128*1024] == src
checked = 0

def check(bank, base, char, state, pairs):
    global checked
    for i, pair in enumerate(pairs):
        raw = _get_pair(src, ORIG_CHAR_BANKS_BIG[char]+4*(state==1), pair)
        if pair == 0 or (pair == 0x0C and len(pairs)==16):
            raw = _fill_eye_whites(raw, char)
        assert _get_pair(dst, bank, base+2*i) == _swap_color_1_and_3(raw), (bank, char, state, pair)
        checked += 1

for index in range(81):
    for char in range(4):
        state = (index//3**char)%3
        check(MP4_STATE_BASE+index, char*0x10, char, state, (0x30,0x32) if state==2 else PAIRS_8_FOR_4P)
for mask in range(1,4):
    for idx,(a,b,_) in enumerate(PAIR_2P_BANKS):
        for side,char in enumerate((a,b)):
            check(MP2_SMALL_BANKS[(mask-1)*6+idx],side*0x20,char,(mask>>side)&1, PAIRS_16_FOR_2P)
print(f"[PASS] {checked} source pairs across 81 mixed-state 4P banks and 18 mixed-size 2P banks.")
