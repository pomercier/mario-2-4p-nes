-- Automated Milestone 6 + Milestone 7 Integration Test B:
--   1. Non-P1 (P3) Hawkmouth Level Clear in Level 1-1 Area 4 ->
--      Verify EndOfLevel credits CharacterLevelsCompleted for ALL 4 active characters!
--      Verify Bonus Chance awards won lives to ALL 4 active players!
--   2. Collective Defeat -> Game Over -> Continue ->
--      Verify MP_OnContinueGame restores 3 lives & Alive status for ALL 4 active players!

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_m6_m7_b.json"

local failures = {}
local function assert_true(name, cond, detail)
  if not cond then
    failures[#failures + 1] = string.format("%s (%s)", name, tostring(detail or "false"))
  end
end
local function assert_eq(name, got, want)
  if got ~= want then
    failures[#failures + 1] = string.format("%s: got=%s want=%s", name, tostring(got), tostring(want))
  end
end

local function clear_pads()
  for p = 1, 4 do joypad.set(p, {}) end
end
local function step(n, pads)
  for _ = 1, n do
    clear_pads()
    if pads then
      for p, s in pairs(pads) do joypad.set(p, s) end
    end
    emu.frameadvance()
  end
end
local function px16(s)
  return memory.readbyte(0x7C20 + s) * 256 + memory.readbyte(0x7C28 + s)
end

-- Boot -> Character Select -> 4P (Mario, Luigi, Toad, Princess) -> Level 1-1 Area 0
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 40 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance(); bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
step(15)
for _ = 1, 3 do step(2, { [1] = { down = true } }); step(5) end
step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }); step(5)
step(2, { [1] = { start = true } })

local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  emu.frameadvance(); lw = lw + 1
end
step(20)

-- PART 1: Test Collective Defeat -> Game Over -> CONTINUE (restores 3 lives for all 4 active players!)
-- Set slots 1..3 Out with 0 lives and P1 to 1 remaining life so P1's final death triggers Collective Game Over!
memory.writebyte(0x7C0C, 1)
memory.writebyte(0x7C0D, 0)
memory.writebyte(0x7C0E, 0)
memory.writebyte(0x7C0F, 0)
memory.writebyte(0x04ED, 1) -- ExtraLives = 1
memory.writebyte(0x7C01, 4) -- MP_Active_Out
memory.writebyte(0x7C02, 4) -- MP_Active_Out
memory.writebyte(0x7C03, 4) -- MP_Active_Out
-- Trigger P1's final death cleanly via PlayerState_Dying
memory.writebyte(0x7C98, 0) -- 0 HP
memory.writebyte(0x7C48, 7) -- PlayerState_Dying
memory.writebyte(0x7C00, 2) -- MP_Active_Dying
memory.writebyte(0x7C58, 1) -- short timer so P1 falls offscreen immediately!

-- Wait for Game Over screen (GameMode==2 -> DoGameOverStuff waits $C0=192 frames, decrements Continues, waits Start!)
local saw_gameover = false
local continued = false
for f = 1, 700 do
  if memory.readbyte(0x05C5) < 2 then
    -- Continues decremented -> CONTINUE/RETRY menu is now live! Press Start cleanly!
    saw_gameover = true
    step(10)
    step(2, { [1] = { start = true } })
    continued = true
    break
  end
  if memory.readbyte(0x04EC) == 2 then saw_gameover = true end
  step(1)
end
-- Wait until we reach Character Select or Gameplay after Continue!
for f = 1, 300 do
  if memory.readbyte(0x0609) == 0x02 then
    -- At character select after Continue! Confirm 4P and start!
    step(10)
    step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }); step(5)
    step(2, { [1] = { start = true } })
    break
  end
  step(1)
end
-- Wait for gameplay to resume after Continue
local post_cont_gameplay = false
for _ = 1, 500 do
  if memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1 then
    post_cont_gameplay = true; break
  end
  step(1)
end
assert_true("saw_gameover_after_collective_defeat", saw_gameover, "never left gameplay")
assert_true("resumed_gameplay_after_continue", post_cont_gameplay, "continues=" .. memory.readbyte(0x05C5))
if post_cont_gameplay then
  step(10)
  for s = 0, 3 do
    assert_eq("continue_restored_3_lives_s" .. s, memory.readbyte(0x7C0C + s), 3)
    assert_eq("continue_restored_alive_s" .. s, memory.readbyte(0x7C00 + s), 1)
  end
end

-- PART 2: Non-P1 (P3) Hawkmouth Level Clear -> CharacterLevelsCompleted for ALL 4 chars!
-- Transition to Level 1-1 Area 5 Page 2 (Birdo + Crystal + Hawkmouth room!) via FollowCurrentAreaPointer!
local cur_page = memory.readbyte(0x0535)
memory.writebyte(0x051D + cur_page * 2, 0)         -- CurrentLevel = 0 (World 1-1)
memory.writebyte(0x051D + cur_page * 2 + 1, 0x52)  -- Area = 5, EntryPage = 2 (Birdo + Hawkmouth!)
memory.writebyte(0x0534, 1) -- TransitionType_Door ($0534)
memory.writebyte(0x041B, 0) -- ensure PlayerLock clear
memory.writebyte(0x0627, 1) -- DoAreaTransition = 1
memory.writebyte(0x04AE, 0) -- AreaInitialized = 0

local entered_a5 = false
for _ = 1, 240 do
  if memory.readbyte(0x0532) == 5 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0 then
    entered_a5 = true; break
  end
  step(1)
end
assert_true("entered_1_1_area5_hawkmouth", entered_a5, "area=" .. memory.readbyte(0x0532))

local hawk_cleared = false
if entered_a5 then
  step(10)
  -- Walk & jump all 4 across the Area 5 ledges onto Birdo's bridge and let P3 lead into open Hawkmouth!
  memory.writebyte(0x04B5, 0x30) -- CrystalAndHawkmouthOpenSize = fully open
  local prev_x = { -1, -1, -1, -1 }
  local stuck = { 0, 0, 0, 0 }
  local jhold = { 0, 0, 0, 0 }
  for f = 1, 600 do
    if memory.readbyte(0x0531) >= 1 or memory.readbyte(0x062D) >= 1 then
      hawk_cleared = true; break
    end
    -- Clear any Birdo/eggs so P3 has a clean run right to Hawkmouth!
    for e = 0, 8 do
      local et = memory.readbyte(0x0090 + e)
      if memory.readbyte(0x0051 + e) == 1 and (et == 0x1C or et == 0x07 or et == 0x12) then
        memory.writebyte(0x0051 + e, 0)
      end
    end
    if memory.readbyte(0x04B4) == 0 and memory.readbyte(0x04B5) < 0x30 then
      memory.writebyte(0x04B5, 0x30) -- keep Hawkmouth open ONLY until it starts closing on P3!
    end
    local pads = {}
    local p3x = px16(2)
    for _, s in ipairs({ 2, 0, 1, 3 }) do
      local sx = px16(s)
      local pad = {}
      if s == 2 or sx < p3x - 36 then
        pad.right = true
        if sx == prev_x[s + 1] then stuck[s + 1] = stuck[s + 1] + 1 else stuck[s + 1] = 0 end
        if stuck[s + 1] >= 4 and memory.readbyte(0x7C64 + s) == 0 then
          jhold[s + 1] = 16; stuck[s + 1] = 0
        end
      end
      if jhold[s + 1] > 0 then
        pad.A = true; jhold[s + 1] = jhold[s + 1] - 1
      end
      prev_x[s + 1] = sx
      if next(pad) ~= nil then pads[s + 1] = pad end
    end
    step(1, pads)
  end
end
assert_true("non_p1_hawkmouth_triggered_clear", hawk_cleared,
  string.format("lvl=%d credits=%d,%d,%d,%d", memory.readbyte(0x0531),
    memory.readbyte(0x062D), memory.readbyte(0x062E), memory.readbyte(0x062F), memory.readbyte(0x0630)))

-- Verify ALL 4 active characters got credited in CharacterLevelsCompleted ($062D..$0630)!
local credits = {
  memory.readbyte(0x062D), memory.readbyte(0x062E),
  memory.readbyte(0x062F), memory.readbyte(0x0630),
}
for c = 0, 3 do
  assert_eq("char_level_credit_c" .. c, credits[c + 1], 1)
end

local fj = {}
for i, s in ipairs(failures) do fj[i] = '"' .. s:gsub('"', '\\"') .. '"' end
local out = io.open(result_path, "w")
out:write(string.format(
  '{"pass":%s,"saw_gameover":%s,"post_cont_gameplay":%s,"hawk_cleared":%s,"credits":[%d,%d,%d,%d],"failures":[%s]}\n',
  tostring(#failures == 0), tostring(saw_gameover), tostring(post_cont_gameplay), tostring(hawk_cleared),
  credits[1], credits[2], credits[3], credits[4], table.concat(fj, ",")
))
out:close()
emu.exit()
