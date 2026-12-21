#!/usr/bin/env python3
"""Verify multiplayer walk-body geometry against the canonical local input."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.profiling.source_reference import require_source_rom
from tools.builder.chr_packer import ORIG_CHAR_BANKS_BIG, PAIR_2P_BANKS, _get_pair, _swap_color_1_and_3


def main():
    source = require_source_rom().read_bytes()
    candidate = (ROOT / "roms/smb2_4p.nes").read_bytes()
    assert len(candidate) == 16 + 128 * 1024 + 256 * 1024
    src = source[16 + 128 * 1024:]
    dst = candidate[16 + 128 * 1024:]
    assert dst[:128 * 1024] == src
    checked = 0
    for char in (0, 3):
        banks = [(0x88, char * 0x10)]
        for a, b, bank in PAIR_2P_BANKS:
            if a == char:
                banks.append((bank, 0))
            elif b == char:
                banks.append((bank, 0x20))
        for bank, base in banks:
            for pair in (4, 6):
                original = _get_pair(src, ORIG_CHAR_BANKS_BIG[char], pair)
                actual = _get_pair(dst, bank, base + pair)
                assert actual == _swap_color_1_and_3(original), (char, bank, pair)
                checked += 1
    print(f"[PASS] 128 KiB solo CHR unchanged; {checked} multiplayer walk-body pairs retain source geometry.")


if __name__ == "__main__":
    main()
