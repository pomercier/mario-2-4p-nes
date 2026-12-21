-- Automated hardware Four Score & 2-controller isolation test for mario-2-4p-nes.
-- Tests:
--   1. Four Score signature verification ($05DE == expected)
--   2. Independent 4-controller Held / Press / Release detection ($05C6-$05D1)
--   3. Zero cross-talk (P3/P4 never bleed into P1/P2; absent Four Score forces P3/P4 == 0)
--   4. DPCM stress during gameplay music + SFX (no spurious input glitches)
--   5. WRAM resident 4-character physics table integrity ($7E00-$7E5F)

emu.speedmode("maximum")

local expect_fs = tonumber(os.getenv("M2_CFG_EXPECT_FS") or "1")
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_fourscore.json"

local failures = {}
local function assert_eq(name, got, want)
  if got ~= want then
    failures[#failures + 1] = string.format("%s: got=%s want=%s", name, tostring(got), tostring(want))
  end
end

local function clear_pads()
  for p = 1, 4 do
    joypad.set(p, {})
  end
end

local function step(n, pads)
  for _ = 1, n do
    clear_pads()
    if pads then
      for p, state in pairs(pads) do
        joypad.set(p, state)
      end
    end
    emu.frameadvance()
  end
end

-- Boot past title screen into Character Select so MP_InitNewGame and MP_CopyAllCharacterStatsToWRAM have executed
local boot_f = 0
while memory.readbyte(0x06F3) == 0 and boot_f < 400 do
  if boot_f > 40 and (boot_f % 16 == 0 or boot_f % 16 == 1) then
    joypad.set(1, { start = true })
  end
  emu.frameadvance()
  boot_f = boot_f + 1
end

local wait_cs = 0
while memory.readbyte(0x0609) ~= 0x02 and wait_cs < 200 do
  emu.frameadvance()
  wait_cs = wait_cs + 1
end
step(10)

-- 1. Check Four Score detection flag & raw signatures
local fs_det = memory.readbyte(0x05DE)
local sig1 = memory.readbyte(0x05D6)
local sig2 = memory.readbyte(0x05D7)
assert_eq("MP_FourScoreDetected", fs_det, expect_fs)
if expect_fs == 1 then
  assert_eq("FourScore_Sig1", sig1, 0x10)
  assert_eq("FourScore_Sig2", sig2, 0x20)
end

-- 2. Check boot init & resident character stats in WRAM ($7E00+)
assert_eq("MP_BootInitDone", memory.readbyte(0x7EAE), 0x5A)
assert_eq("MP_NumPlayers_default", memory.readbyte(0x05DF), 1)
-- StatOffsets at $7E5C: Mario=0, Princess=69($45), Toad=23($17), Luigi=46($2E)
assert_eq("StatOffset_Mario", memory.readbyte(0x7E5C), 0)
assert_eq("StatOffset_Princess", memory.readbyte(0x7E5D), 69)
assert_eq("StatOffset_Toad", memory.readbyte(0x7E5E), 23)
assert_eq("StatOffset_Luigi", memory.readbyte(0x7E5F), 46)
-- Princess JumpFloatLength is at Mario+69+13 = $7E00 + 82 = $7E52 -> $3C
assert_eq("Princess_FloatLength", memory.readbyte(0x7E52), 0x3C)
-- Toad RunSpeedRightCarrying is at $7E00 + 23 + 18 = $7E29 -> $1D
assert_eq("Toad_CarryRunSpeed", memory.readbyte(0x7E29), 0x1D)
-- Luigi GravityWithJumpButton is at $7E00 + 46 + 15 = $7E3D -> $01
assert_eq("Luigi_JumpGravity", memory.readbyte(0x7E3D), 0x01)

-- 3. Test idle state (all released)
step(2)
for i = 0, 3 do
  assert_eq("idle_held_p" .. (i + 1), memory.readbyte(0x05C6 + i), 0)
  assert_eq("idle_press_p" .. (i + 1), memory.readbyte(0x05CA + i), 0)
end

-- 4. Test P3 & P4 isolation (press B+Up on P3, Select+Down on P4; P1/P2 must stay 0!)
-- Note: SMB2 button bitmask: A=$80, B=$40, Select=$20, Start=$10, Up=$08, Down=$04, Left=$02, Right=$01
step(1, { [3] = { B = true, up = true }, [4] = { select = true, down = true } })
assert_eq("iso_p1_held", memory.readbyte(0x05C6), 0)
assert_eq("iso_p2_held", memory.readbyte(0x05C7), 0)
assert_eq("iso_vanilla_p1", memory.readbyte(0x00F7), 0)
assert_eq("iso_vanilla_p2", memory.readbyte(0x00F8), 0)
if expect_fs == 1 then
  assert_eq("iso_p3_held", memory.readbyte(0x05C8), 0x48) -- B($40) | Up($08)
  assert_eq("iso_p3_press", memory.readbyte(0x05CC), 0x48)
  assert_eq("iso_p4_held", memory.readbyte(0x05C9), 0x24) -- Select($20) | Down($04)
  assert_eq("iso_p4_press", memory.readbyte(0x05CD), 0x24)
else
  -- Without Four Score, P3 & P4 MUST be strictly 0
  assert_eq("nofs_p3_held", memory.readbyte(0x05C8), 0)
  assert_eq("nofs_p4_held", memory.readbyte(0x05C9), 0)
end

-- Hold same buttons on next frame -> Press must clear to 0 while Held remains!
step(1, { [3] = { B = true, up = true }, [4] = { select = true, down = true } })
if expect_fs == 1 then
  assert_eq("hold_p3_held", memory.readbyte(0x05C8), 0x48)
  assert_eq("hold_p3_press", memory.readbyte(0x05CC), 0x00)
  assert_eq("hold_p4_held", memory.readbyte(0x05C9), 0x24)
  assert_eq("hold_p4_press", memory.readbyte(0x05CD), 0x00)
end

-- Release on next frame -> Release must capture falling edges!
step(1, {})
if expect_fs == 1 then
  assert_eq("rel_p3_held", memory.readbyte(0x05C8), 0x00)
  assert_eq("rel_p3_release", memory.readbyte(0x05D0), 0x48)
  assert_eq("rel_p4_held", memory.readbyte(0x05C9), 0x00)
  assert_eq("rel_p4_release", memory.readbyte(0x05D1), 0x24)
end

-- 5. Test all 4 controllers simultaneously with unique distinct bitmasks
step(1, {
  [1] = { select = true },                -- $20 (safe on char select)
  [2] = { B = true, right = true },       -- $41
  [3] = { A = true, left = true },        -- $82
  [4] = { start = true, up = true },      -- $18
})
assert_eq("sim_p1_held", memory.readbyte(0x05C6), 0x20)
assert_eq("sim_p2_held", memory.readbyte(0x05C7), 0x41)
assert_eq("sim_vanilla_p1", memory.readbyte(0x00F7), 0x20)
assert_eq("sim_vanilla_p2", memory.readbyte(0x00F8), 0x41)
if expect_fs == 1 then
  assert_eq("sim_p3_held", memory.readbyte(0x05C8), 0x82)
  assert_eq("sim_p4_held", memory.readbyte(0x05C9), 0x18)
else
  assert_eq("sim_nofs_p3", memory.readbyte(0x05C8), 0x00)
  assert_eq("sim_nofs_p4", memory.readbyte(0x05C9), 0x00)
end

-- 6. Enter gameplay (1-1 Overworld music uses DPCM drum samples constantly!) and test 180 frames of DPCM stress!
step(2, {})
step(4, { [1] = { A = true } }) -- confirm Mario
local wait_lvl = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and wait_lvl < 600 do
  emu.frameadvance()
  wait_lvl = wait_lvl + 1
end

local dpcm_glitches = 0
for f = 1, 180 do
  -- Continuously hold distinct non-interfering patterns on P2/P3/P4 while overworld DPCM drums play
  -- and trigger DPCM_ItemPull ($08) via $0601 periodically? No, let natural overworld DPCM drums play + jump on P1!
  local p1_in = (f % 30 < 10) and { right = true } or {}
  local p2_in = { B = true, up = true }         -- $48
  local p3_in = { select = true, left = true }  -- $22
  local p4_in = { B = true, down = true }       -- $44
  clear_pads()
  joypad.set(1, p1_in)
  joypad.set(2, p2_in)
  joypad.set(3, p3_in)
  joypad.set(4, p4_in)
  emu.frameadvance()

  local want_p1 = (f % 30 < 10) and 0x01 or 0x00
  local want_p2 = 0x48
  local want_p3 = (expect_fs == 1) and 0x22 or 0x00
  local want_p4 = (expect_fs == 1) and 0x44 or 0x00

  if memory.readbyte(0x05C6) ~= want_p1 or
     memory.readbyte(0x05C7) ~= want_p2 or
     memory.readbyte(0x05C8) ~= want_p3 or
     memory.readbyte(0x05C9) ~= want_p4 or
     memory.readbyte(0x05DE) ~= expect_fs then
    dpcm_glitches = dpcm_glitches + 1
  end
end
assert_eq("dpcm_stress_glitches", dpcm_glitches, 0)

local out = io.open(result_path, "w")
local fail_json = {}
for i, s in ipairs(failures) do
  fail_json[i] = '"' .. s:gsub('"', '\\"') .. '"'
end
out:write(string.format(
  '{"pass":%s,"expect_fs":%d,"fs_detected":%d,"sig1":%d,"sig2":%d,"dpcm_glitches":%d,"failures":[%s]}\n',
  tostring(#failures == 0), expect_fs, fs_det, sig1, sig2, dpcm_glitches, table.concat(fail_json, ",")
))
out:close()
emu.exit()
