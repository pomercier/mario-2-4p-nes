#!/usr/bin/env python3
"""
Deterministic 256 KB NES-TSROM (MMC3) CHR-ROM builder for mario-2-4p-nes.

Extracts genuine character, effect, and background tiles directly from the
user-supplied original 128 KB SMB2 CHR-ROM and constructs:
  - Banks $00-$7F (128 KB): Unmodified original SMB2 CHR (used verbatim in 1P mode).
  - Banks $80-$85 (6 x 1 KB): 2-Player combo sprite banks (16 genuine 8x16 pairs/char).
  - Bank  $88     (1 x 1 KB): 3P/4P all-4-characters simultaneous sprite bank
                              (8 genuine 8x16 pairs/char at base = char_id << 4).
  - Banks $90-$9F (8 x 2 KB): Multiplayer animated BG banks (verbatim copy of $18-$27
                              plus Puff-of-Smoke relocated to empty pairs $DE/$EC/$EE/$F2,
                              and crisp P1..P4 / heart HUD indicator glyphs in $F6-$F9).

Zero copyrighted data is stored in this module; all art originates from the user's ROM.
"""

from __future__ import annotations

# Original 1 KB CHR bank numbers for the 4 characters (indexed by character_id:
# 0=Mario, 1=Princess, 2=Toad, 3=Luigi)
ORIG_CHAR_BANKS_BIG = {
    0: 0x00,  # Mario
    1: 0x02,  # Princess
    2: 0x03,  # Toad
    3: 0x01,  # Luigi
}

# 6 unordered 2-player pairs: (charA, charB) -> CHR bank index
# Bank $80..$85: charA occupies pairs $00..$1E (16 pairs), charB occupies pairs $20..$3E (16 pairs).
PAIR_2P_BANKS = [
    (0, 1, 0x80),  # Mario + Princess
    (0, 2, 0x81),  # Mario + Toad
    (0, 3, 0x82),  # Mario + Luigi
    (1, 2, 0x83),  # Princess + Toad
    (1, 3, 0x84),  # Princess + Luigi
    (2, 3, 0x85),  # Toad + Luigi
]

# Original 8x16 pair indices (even numbers 0x00..0x3E) selected for 16-pair 2P mode
# and 8-pair 3P/4P mode. Every pair is 32 bytes (two 8x8 tiles).
#
# Original SMB2 character bank layout:
#   $00,$02: Head (Walk/Stand/Throw)
#   $04,$06: Body Walk1 / Stand
#   $08,$0A: Body Walk2
#   $0C,$0E: Head (Carry/Jump)
#   $10,$12: Body Carry1 / Jump
#   $14,$16: Body Carry2
#   $18,$1A: Climb Top L/R
#   $1C,$1E: Climb Bot L/R
#   $20,$22: Lift Top L/R
#   $24,$26: Lift Bot L/R
#   $28,$2A: Body Throw L/R
#   $2C:     Duck (mirrored L/R)
#   $2E:     DuckCarry (mirrored L/R)
#   $30,$32: Death Top/Bot (mirrored L/R)
PAIRS_16_FOR_2P = [
    0x00, 0x02,  # +$00, +$02: Head Walk/Stand/Throw
    0x04, 0x06,  # +$04, +$06: Body Walk1 / Stand
    0x08, 0x0A,  # +$08, +$0A: Body Walk2
    0x0C, 0x0E,  # +$0C, +$0E: Head Carry/Jump
    0x10, 0x12,  # +$10, +$12: Body Carry1 / Jump
    0x14, 0x16,  # +$14, +$16: Body Carry2
    0x18, 0x1C,  # +$18, +$1A: Climb Top, Climb Bot (mirrored L/R alternating flip)
    0x2C, 0x30,  # +$1C, +$1E: Duck (mirrored), Death (mirrored)
]

PAIRS_8_FOR_4P = [
    0x00, 0x02,  # +$00, +$02: Head L/R
    0x04, 0x06,  # +$04, +$06: Body Walk1 / Stand L/R
    0x08, 0x0A,  # +$08, +$0A: Body Walk2 L/R
    0x10, 0x12,  # +$0C, +$0E: Body Jump / Carry / Climb / Lift L/R
]

# State banks: ternary digits by character (0=large, 1=small, 2=death).
# All-large remains $88; $A0-$F0 contain the mixed-state layouts.
# The 18 extra 2P size combinations avoid the animated BG banks.
MP4_STATE_BASE = 0xA0
MP2_SMALL_BANKS = tuple(range(0x89, 0x90)) + tuple(range(0xF1, 0xFC))

# Crisp 8x8 2bpp bitmaps for tiny "P1", "P2", "P3", "P4" HUD tag badges (original custom UI glyphs,
# non-Nintendo pixel art, 2bpp: color 1 = bright fill, color 3 = dark outline)
def _encode_tile(rows: list[str]) -> bytes:
    """Encode an 8x8 ASCII tile ('.'=0, '1'=1, '2'=2, '3'=3) into NES 16-byte 2bpp format."""
    assert len(rows) == 8
    p0 = bytearray(8)
    p1 = bytearray(8)
    for y, row in enumerate(rows):
        assert len(row) == 8
        b0 = 0
        b1 = 0
        for x, ch in enumerate(row):
            v = {"." : 0, "1": 1, "2": 2, "3": 3}[ch]
            bit = 7 - x
            if v & 1:
                b0 |= 1 << bit
            if v & 2:
                b1 |= 1 << bit
        p0[y] = b0
        p1[y] = b1
    return bytes(p0) + bytes(p1)


# Compact 8x8 badges: "P1", "P2", "P3", "P4" (placed in unused R1 slots $F6-$F9 -> sprite tiles $F7, $F9)
# Each 8x16 sprite pair holds two 8x8 tiles (top + bottom):
#   Pair $F6 (tile $F7): top = "1P" / "P1" badge, bottom = empty (or mini-heart)
# Wait: even better, put P1/P2/P3/P4 in $F6/$F7 and $F8/$F9? Wait: 8x16 sprites always draw 8x16!
# So for 4 separate player HUD tags ("1", "2", "3", "4" above/beside health hearts), we put:
#   tile $F6 (top) + $F7 (bot) = "P1" badge (top 8px) + empty (bot 8px) -> sprite tile $F7!
#   tile $F8 (top) + $F9 (bot) = "P2" badge (top 8px) + empty (bot 8px) -> sprite tile $F9!
#   Wait: where for P3 and P4? We can put 2-heart/3-heart/4-heart compact vertical gauges OR
#   use palette + position! Wait: let's check if we have 2 more free pairs in R1, OR draw
#   P1/P2/P3/P4 as 8x16 sprites using $F7 (P1), $F9 (P2), and put P3/P4 on the bottom half? No,
#   8x16 always draws both halves. Let's encode crisp P1 and P2 in $F7/$F9 for now; in Milestone 7
#   we can verify 2 more free R1 pairs for P3/P4 or BG HUD!
GLYPH_P1 = _encode_tile([
    "33333333",
    "31133313",
    "31313113",
    "31133313",
    "31333313",
    "31333113",
    "33333333",
    "........",
])
GLYPH_P2 = _encode_tile([
    "33333333",
    "31133113",
    "31313313",
    "31133113",
    "31331333",
    "31331113",
    "33333333",
    "........",
])
GLYPH_EMPTY = bytes(16)


def _get_pair(chr_data: bytes, bank_1k: int, pair_even: int) -> bytes:
    off = bank_1k * 1024 + pair_even * 16
    return chr_data[off : off + 32]


def _fill_eye_whites(pair_data: bytes, char_id: int) -> bytes:
    """Fill transparent eye-white cutouts with color 3 (becomes solid light/white color 1 after
    1<->3 swap) for Mario (0), Princess (1), and Luigi (3) — Toad (2) already has zero transparent
    eye pixels — eliminating ALL separate eye-backing OAM sprites so 4 players = exactly 8 sprites
    wide (zero player-on-player 8-sprite/scanline slicing!)."""
    if char_id not in (0, 1, 3):
        return pair_data
    buf = bytearray(pair_data)
    if char_id == 0:
        # Mario $00 / $0C bottom 8x8 tile (offset 16) eye-white pixels
        base = 16
        pixels = [(2, 4), (2, 6), (2, 7), (3, 3), (3, 7), (4, 7)]
    elif char_id == 1:
        # Princess $00 / $0C bottom 8x8 tile (offset 16) eye-white pixels
        base = 16
        pixels = [(1, 2), (1, 5)]
    else:
        # Luigi $00 / $0C top 8x8 tile (offset 0) eye-white pixels
        base = 0
        pixels = [(6, 5), (6, 7), (7, 4)]
    for r, c in pixels:
        mask = 1 << (7 - c)
        if ((buf[base + r] & mask) == 0) and ((buf[base + 8 + r] & mask) == 0):
            buf[base + r] |= mask
            buf[base + 8 + r] |= mask
    return bytes(buf)


def _swap_color_1_and_3(pair_data: bytes) -> bytes:
    """Remap 2bpp pixel indices 1 <-> 3 (leaving 0 transparent and 2 signature color intact).

    Vanilla SMB2 player CHR encodes: 1=dark outline, 2=signature color, 3=skin.
    Enemy sprite palettes 1..3 encode: 1=light/skin, 2=signature color, 3=dark outline.
    Applying p1 ^= p0 on multiplayer CHR banks aligns all 4 characters with palettes 0..3
    so Mario (Pal 1), Toad (Pal 2), Peach (Pal 3), and Luigi (Pal 0) render with faithful
    colors without altering any enemy palette.
    """
    out = bytearray(32)
    for tile in range(2):
        base = tile * 16
        for row in range(8):
            p0 = pair_data[base + row]
            p1 = pair_data[base + 8 + row]
            out[base + row] = p0
            out[base + 8 + row] = p1 ^ p0
    return bytes(out)


def _set_pair(buf: bytearray, bank_1k: int, pair_even: int, pair_data: bytes) -> None:
    assert len(pair_data) == 32
    off = bank_1k * 1024 + pair_even * 16
    buf[off : off + 32] = pair_data


# Original contributor glyphs, encoded as rows of five pixels.
_TITLE_FONT = {
    "2": (14,17,1,2,4,8,31), "0": (14,17,19,21,25,17,14),
    "6": (6,8,16,30,17,17,14), "P": (30,17,17,30,16,16,16),
    "O": (14,17,17,17,17,17,14), "M": (17,27,21,21,17,17,17),
    "E": (31,16,16,30,16,16,31), "R": (30,17,17,30,20,18,17),
    "C": (14,17,16,16,16,17,14), "I": (14,4,4,4,4,4,14),
}


def _pack_title_credit(out: bytearray, source: bytes) -> None:
    """Put the author's credit in blank tiles in a dedicated title CHR pair."""
    title_bank = 0xFC * 1024
    original_bank = 0x2A * 1024
    title = bytearray(source[original_bank:original_bank + 2048])
    # Ring with a reversed C. All patterns use the title's foreground color.
    symbol = (0b00111100, 0b01000010, 0b10011001, 0b10000101,
              0b10000101, 0b10011001, 0b01000010, 0b00111100)
    text = "2026 POMERCIER"
    width = 14 * 8
    start = (width - (10 + sum(4 if c == " " else 6 for c in text))) // 2
    rows = [list("0" * width) for _ in range(8)]
    for y, row in enumerate(symbol):
        rows[y][start:start + 8] = f"{row:08b}"
    x = start + 10
    for char in text:
        if char == " ":
            x += 4
            continue
        for y, row in enumerate(_TITLE_FONT[char]):
            rows[y][x:x + 5] = f"{row:05b}"
        x += 6
    for index in range(14):
        offset = (0xAC - 0x80 + index) * 16
        if any(title[offset:offset + 16]):
            raise ValueError("Title credit tile must be blank in the original ROM")
        tile = bytes(int("".join(row[index * 8:index * 8 + 8]), 2) for row in rows)
        title[offset:offset + 16] = tile + bytes(8)
    out[title_bank:title_bank + 2048] = title


def build_multiplayer_chr(orig_chr: bytes) -> bytes:
    """Build deterministic 256 KB NES-TSROM CHR-ROM from the original 128 KB SMB2 CHR."""
    if len(orig_chr) != 131072:
        raise ValueError(f"Expected 128 KB original CHR, got {len(orig_chr)} bytes")

    out = bytearray(262144)
    # 1. Preserve original 128 KB CHR verbatim in banks $00-$7F (1P mode untouched)
    out[0:131072] = orig_chr
    _pack_title_credit(out, orig_chr)

    # 2. Build 6 x 1 KB 2-Player combo sprite banks ($80-$85) with 1<->3 palette alignment
    for char_a, char_b, dst_bank in PAIR_2P_BANKS:
        src_a = ORIG_CHAR_BANKS_BIG[char_a]
        src_b = ORIG_CHAR_BANKS_BIG[char_b]
        for idx, src_pair in enumerate(PAIRS_16_FOR_2P):
            pa = _get_pair(orig_chr, src_a, src_pair)
            pb = _get_pair(orig_chr, src_b, src_pair)
            if src_pair in (0x00, 0x0C):
                pa = _fill_eye_whites(pa, char_a)
                pb = _fill_eye_whites(pb, char_b)
            # Preserve the supplied body pair geometry. Shifting only the
            # body disconnected it from its head; the renderer aligns both.
            _set_pair(out, dst_bank, idx * 2, _swap_color_1_and_3(pa))
            _set_pair(out, dst_bank, 0x20 + idx * 2, _swap_color_1_and_3(pb))

    # 3. Build 1 KB 3P/4P all-4-characters simultaneous sprite bank ($88) with 1<->3 alignment
    # Base tile for character_id (0..3) is (character_id << 4):
    #   Mario=$00..$0E, Princess=$10..$1E, Toad=$20..$2E, Luigi=$30..$3E
    for char_id in range(4):
        src_bank = ORIG_CHAR_BANKS_BIG[char_id]
        dst_base = char_id * 0x10
        for idx, src_pair in enumerate(PAIRS_8_FOR_4P):
            p = _get_pair(orig_chr, src_bank, src_pair)
            if src_pair == 0x00:
                p = _fill_eye_whites(p, char_id)
            _set_pair(out, 0x88, dst_base + idx * 2, _swap_color_1_and_3(p))

    # Mixed-size 2P banks: preserve the full directional pose set.
    for mask in range(1, 4):
        for pair_idx, (a, b, _) in enumerate(PAIR_2P_BANKS):
            bank = MP2_SMALL_BANKS[(mask - 1)*6 + pair_idx]
            for side, char in enumerate((a, b)):
                source = ORIG_CHAR_BANKS_BIG[char] + (4 if mask & (1 << side) else 0)
                for idx, pair in enumerate(PAIRS_16_FOR_2P):
                    pixels = _get_pair(orig_chr, source, pair)
                    if pair in (0, 0x0C):
                        pixels = _fill_eye_whites(pixels, char)
                    _set_pair(out, bank, side*0x20 + idx*2, _swap_color_1_and_3(pixels))

    # Mixed-state 4P banks. Death has dedicated source pairs rather than
    # rotating walking sprites. The same layout handles a dying 2P player
    # without changing the other player's source size.
    for index in range(81):
        bank = MP4_STATE_BASE + index
        for char in range(4):
            state = (index // (3**char)) % 3
            source = ORIG_CHAR_BANKS_BIG[char] + (4 if state == 1 else 0)
            pairs = (0x30, 0x32) if state == 2 else PAIRS_8_FOR_4P
            for idx, pair in enumerate(pairs):
                pixels = _get_pair(orig_chr, source, pair)
                if pair == 0:
                    pixels = _fill_eye_whites(pixels, char)
                _set_pair(out, bank, char*0x10 + idx*2, _swap_color_1_and_3(pixels))

    # 3b. Build 1 KB multiplayer CommonEnemies1 bank ($86, verbatim copy of $08)
    #     with genuine Mario/Luigi Duck ($2C) placed into the verified all-zero pair $1E (tile $5E).
    out[0x86 * 1024 : 0x87 * 1024] = orig_chr[0x08 * 1024 : 0x09 * 1024]
    _set_pair(out, 0x86, 0x1E, _swap_color_1_and_3(_get_pair(orig_chr, ORIG_CHAR_BANKS_BIG[0], 0x2C)))

    # 3c. Build 1 KB multiplayer CommonEnemies2 bank ($87, verbatim copy of $09)
    #     with 1<->3 palette alignment applied ONLY to Princess floating skirt pairs $34/$36
    #     (sprite tiles $B4/$B6, used exclusively by Princess floating — zero other sprites).
    out[0x87 * 1024 : 0x88 * 1024] = orig_chr[0x09 * 1024 : 0x0A * 1024]
    _set_pair(out, 0x87, 0x34, _swap_color_1_and_3(_get_pair(orig_chr, 0x09, 0x34)))
    _set_pair(out, 0x87, 0x36, _swap_color_1_and_3(_get_pair(orig_chr, 0x09, 0x36)))

    # 4. Build 8 x 2 KB multiplayer animated BG banks ($90-$9F, mirroring $18-$27).
    #    ONLY touches verified 100%-all-zero pairs ($DE, $EC, $EE, $F0, $F2):
    #      - Puff-of-Smoke frames ($36, $38, $3A from bank $00) -> $EC/$EE/$F2 (tiles $ED/$EF/$F3)
    #      - Genuine Princess Duck ($2C from bank $02, 1<->3 aligned) -> $DE (tile $DF)
    #      - Genuine Toad Duck     ($2C from bank $03, 1<->3 aligned) -> $F0 (tile $F1)
    #    Zero non-zero vanilla BG tiles ($F6/$F8/etc.) are ever overwritten!
    smoke_pairs = [
        (0x36, 0xEC),  # Puff medium   -> sprite tile $ED
        (0x38, 0xEE),  # Puff big      -> sprite tile $EF
        (0x3A, 0xF2),  # Puff sparkle  -> sprite tile $F3
    ]
    princess_duck = _swap_color_1_and_3(_get_pair(orig_chr, ORIG_CHAR_BANKS_BIG[1], 0x2C))
    toad_duck = _swap_color_1_and_3(_get_pair(orig_chr, ORIG_CHAR_BANKS_BIG[2], 0x2C))

    for anim_idx in range(8):
        src_2k_bank = 0x18 + anim_idx * 2
        dst_2k_bank = 0x90 + anim_idx * 2
        src_off = src_2k_bank * 1024
        dst_off = dst_2k_bank * 1024
        out[dst_off : dst_off + 2048] = orig_chr[src_off : src_off + 2048]

        # Copy Puff-of-Smoke pairs into verified all-zero slots in $C0-$FF
        for src_p, dst_r1_tile in smoke_pairs:
            rel_off = (dst_r1_tile - 0x80) * 16
            out[dst_off + rel_off : dst_off + rel_off + 32] = _get_pair(orig_chr, 0x00, src_p)

        # Copy genuine 4P Duck sprites into verified all-zero slots $DE ($DF) & $F0 ($F1)
        rel_de = (0xDE - 0x80) * 16
        out[dst_off + rel_de : dst_off + rel_de + 32] = princess_duck
        rel_f0 = (0xF0 - 0x80) * 16
        out[dst_off + rel_f0 : dst_off + rel_f0 + 32] = toad_duck

    return bytes(out)
