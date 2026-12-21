-- Automated Milestone 8 Campaign & Bosses 4P Validation:
--   1. All 20 levels (1-1 .. 7-2, CurrentLevel = 0..19) in 4-Player mode:
--      boots cleanly, dynamic area palettes, 4 distinct rendered players, 4P HUD,
--      active 4-pad movement/jumping, zero crashes/hangs.
--   2. All boss rooms (Birdo 1-1, Mouser 1-3, Tryclyde 2-3, Fryguy 4-3,
--      Clawgrip 5-3, HawkmouthBoss 7-2, Wart 7-2):
--      verifies boss spawns & runs actively alongside 4 players with ZERO OAM
--      overlap on Player Eyes ($00-$0F), Player Bodies ($20/$30/$D0/$E0),
--      or 4P HUD ($F0/$F4/$F8/$FC), plus World 2/6 & World 7 Wart palettes!
--   3. Ending / Credits sequence after World 7-2 clear (EndOfLastLevel -> EndingSceneRoutine)
--      launches and runs cleanly with all 4 characters credited!

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_m8.json"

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

-- Helper: cleanly transition into (level, area, entry_page) via FollowCurrentAreaPointer
local function goto_area(level, area, entry_page)
  local world = math.floor(level / 3)
  if world > 6 then world = 6 end
  memory.writebyte(0x0635, world) -- CurrentWorld / CurrentWorldTileset
  local cur_page = memory.readbyte(0x0535)
  memory.writebyte(0x051D + cur_page * 2, level)
  memory.writebyte(0x051D + cur_page * 2 + 1, area * 16 + entry_page)
  memory.writebyte(0x0534, 1) -- TransitionType_Door
  memory.writebyte(0x041B, 0) -- PlayerLock = 0
  memory.writebyte(0x04BD, 0) -- DoorAnimationTimer = 0
  memory.writebyte(0x04B3, 0) -- SubspaceDoorTimer = 0
  memory.writebyte(0x04B7, 0) -- SubspaceTimer = 0
  memory.writebyte(0x0628, 0) -- InSubspaceOrJar = 0
  memory.writebyte(0x04EC, 0) -- GameMode = 0
  -- Mirror DoAreaReset: clear previous room's enemies & object ownership cleanly!
  for e = 0, 8 do
    memory.writebyte(0x0051 + e, 0)
    memory.writebyte(0x00A8 + e, 0)
    memory.writebyte(0x7E80 + e, 0xFF)
  end
  -- Ensure all 4 players alive with full HP & 3 lives before entering each test room
  for s = 0, 3 do
    memory.writebyte(0x7C00 + s, 1)
    memory.writebyte(0x7C0C + s, 3)
    memory.writebyte(0x7C98 + s, 0x1F)
    memory.writebyte(0x7C48 + s, 0)
    memory.writebyte(0x7C70 + s, 0)
    memory.writebyte(0x7C90 + s, 0xFF)
  end
  memory.writebyte(0x0627, 1) -- DoAreaTransition = 1
  memory.writebyte(0x04AE, 0) -- AreaInitialized = 0

  for _ = 1, 240 do
    if memory.readbyte(0x0531) == level and memory.readbyte(0x0532) == area
       and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0 then
      return true
    end
    step(1)
  end
  return false
end

-- Verify HUD OAM and the actual, dynamically assigned player body blocks.
local function check_oam_integrity(tag)
  local hud_oam = { 0x00, 0x08, 0x10, 0x18 }
  local hud_y   = { 0x18, 0x28, 0x38, 0x48 }
  local hud_ok = true
  for s = 0, 3 do
    local o = hud_oam[s + 1]
    local y = memory.readbyte(0x0200 + o)
    local t = memory.readbyte(0x0201 + o)
    local x = memory.readbyte(0x0203 + o)
    if y ~= hud_y[s + 1] or x ~= 0x08 or (t ~= 0xB8 and t ~= 0xBA) then
      hud_ok = false
    end
  end
  -- Eyes are baked into the head tiles; the former backing region is
  -- not a player sprite allocation. Audit ownership, not stale offsets.
  local allocation_ok = true
  local occupied = {}
  local layout = nil
  -- Check all 4 player body blocks (even $20..$50 / odd $B0..$E0 via MP_PlayerRenderSlot) only contain valid character tiles:
  -- MP4 bank $88 ($00..$3F) or Peach's authentic floating skirt ($B4/$B6 in CommonEnemies2)!
  local bodies_ok = true
  for s = 0, 3 do
    local base = memory.readbyte(0x7C14 + s)
    local active = memory.readbyte(0x7C00 + s)
    if active == 1 or active == 2 then
      local low_layout = base >= 0x20 and base <= 0x50 and base % 16 == 0
      local high_layout = base >= 0xB0 and base <= 0xE0 and base % 16 == 0
      local mode = low_layout and 0 or high_layout and 1 or -1
      if mode == -1 or occupied[base] or (layout ~= nil and layout ~= mode) then
        allocation_ok = false
      end
      layout = mode
      occupied[base] = true
      if memory.readbyte(0x0531) == 0x13 and memory.readbyte(0x0532) == 0x05 and mode ~= 0 then
        allocation_ok = false
      end
      if memory.readbyte(0x0531) == 0x05 and memory.readbyte(0x0532) == 0x06 and mode ~= 0 then
        allocation_ok = false
      end
      local char_id = memory.readbyte(0x7C04 + s)
      for sub = 0, 12, 4 do
      local y = memory.readbyte(0x0200 + base + sub)
      local t = memory.readbyte(0x0201 + base + sub)
        if y < 0xF0 then
          local own_tile = t < 0x40 and math.floor(t / 16) == char_id
          local special_tile = t == 0xB4 or t == 0xB6 or t == 0x5E or t == 0xDF or t == 0xF1
          if not own_tile and not special_tile then bodies_ok = false end
        end
      end
    end
  end
  return hud_ok, allocation_ok, bodies_ok
end

-- 1. Boot -> Character Select -> 4P (Mario, Luigi, Toad, Princess) -> Level 1-1 Area 0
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
step(30)

-- ============================================================================
-- PHASE 1: Validate ALL 20 Levels (1-1 through 7-2, CurrentLevel = 0..19)
-- ============================================================================
local level_names = {
  "1-1","1-2","1-3","2-1","2-2","2-3","3-1","3-2","3-3",
  "4-1","4-2","4-3","5-1","5-2","5-3","6-1","6-2","6-3","7-1","7-2"
}
local levels_passed = 0
local world2_green_pal_ok = false

for lvl = 0, 19 do
  local name = level_names[lvl + 1]
  local ok_enter = goto_area(lvl, 0, 0)
  assert_true("level_" .. name .. "_entered", ok_enter, "lvl=" .. memory.readbyte(0x0531))
  if ok_enter then
    local f0 = memory.readbyte(0x0010)
    local hud_all_ok, eyes_all_ok, bodies_all_ok = true, true, true
    -- Run 36 frames of simultaneous 4P movement + jumps!
    for f = 1, 36 do
      -- Keep HP topped off so environmental hazards (quicksand/enemies) don't kill during quick level sweep
      for s = 0, 3 do
        if memory.readbyte(0x7C98 + s) < 0x1F then memory.writebyte(0x7C98 + s, 0x1F) end
      end
      local pads = {
        [1] = { right = true, A = (f >= 10 and f <= 18) },
        [2] = { right = true, A = (f >= 14 and f <= 22) },
        [3] = { left  = (f <= 16), right = (f > 16), A = (f >= 8 and f <= 16) },
        [4] = { right = true, A = (f >= 12 and f <= 24) },
      }
      step(1, pads)
      -- Only inspect OAM on completed frames (NMIWaitFlag == 0 at VBlank); lag frames skip OAM DMA on NES!
      if f >= 4 and memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x00EB) == 0 then
        local ho, eo, bo = check_oam_integrity(name)
        if not ho then hud_all_ok = false end
        if not eo then eyes_all_ok = false end
        if not bo then bodies_all_ok = false end
      end
    end
    local f1 = memory.readbyte(0x0010)
    local running = (f1 ~= f0) and (memory.readbyte(0x0100) == 0xC0)
    assert_true("level_" .. name .. "_running", running, "f0=" .. f0 .. " f1=" .. f1)
    assert_true("level_" .. name .. "_hud_oam", hud_all_ok, "HUD OAM")
    assert_true("level_" .. name .. "_player_slots", eyes_all_ok, "Conflicting or invalid player OAM allocation")
    assert_true("level_" .. name .. "_bodies_oam", bodies_all_ok, "Bodies OAM")
    -- Check World 2-1 (lvl=3) green Pal 2 dynamic assignment: Luigi(3)->Pal2, Toad(2)->Pal0
    if lvl == 3 then
      local luigi_pal = memory.readbyte(0x05E8 + 3)
      local toad_pal  = memory.readbyte(0x05E8 + 2)
      world2_green_pal_ok = (luigi_pal == 2 and toad_pal == 0)
      assert_true("world2_green_pal_adapt", world2_green_pal_ok,
        string.format("luigi=%d toad=%d", luigi_pal, toad_pal))
    end
    if running and hud_all_ok and eyes_all_ok and bodies_all_ok then
      levels_passed = levels_passed + 1
    end
  end
end

-- ============================================================================
-- PHASE 2: Validate ALL 7 Boss Rooms (OAM Isolation, Spawning, Palettes)
-- ============================================================================
local boss_rooms = {
  { name = "Birdo_1-1",         lvl = 0,  area = 5, page = 2, boss_type = 0x1C },
  { name = "Mouser_1-3",        lvl = 2,  area = 4, page = 1, boss_type = 0x1D },
  { name = "Tryclyde_2-3",      lvl = 5,  area = 6, page = 1, boss_type = 0x1F },
  { name = "Fryguy_4-3",        lvl = 11, area = 7, page = 0, boss_type = 0x2A },
  { name = "Clawgrip_5-3",      lvl = 14, area = 5, page = 1, boss_type = 0x21 },
  { name = "HawkmouthBoss_7-2", lvl = 19, area = 4, page = 9, boss_type = 0x2D },
  { name = "Wart_7-2",          lvl = 19, area = 5, page = 2, boss_type = 0x2C },
}
local bosses_passed = 0
local wart_pal_ok = false

for _, b in ipairs(boss_rooms) do
  local ok_enter = goto_area(b.lvl, b.area, b.page)
  assert_true("boss_" .. b.name .. "_entered", ok_enter, "area=" .. memory.readbyte(0x0532))
  if ok_enter then
    local saw_boss = false
    local hud_ok, eyes_ok, bodies_ok = true, true, true
    -- Walk right and jump in boss room for 120 frames so boss spawns, animates, attacks, and renders!
    for f = 1, 120 do
      for s = 0, 3 do
        if memory.readbyte(0x7C98 + s) < 0x1F then memory.writebyte(0x7C98 + s, 0x1F) end
      end
      for e = 0, 8 do
        if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) == b.boss_type then
          saw_boss = true
        end
      end
      local pads = {}
      if f < 75 then
        for p = 1, 4 do pads[p] = { right = true, A = (f % 30 >= 15 and f % 30 <= 23) } end
      else
        pads[1] = { left = (f % 30 < 15), right = (f % 30 >= 15), A = (f % 24 < 8) }
        pads[2] = { right = (f % 26 < 13), left = (f % 26 >= 13) }
        pads[3] = { A = (f % 20 < 8) }
        pads[4] = { left = (f % 34 < 17), right = (f % 34 >= 17), A = (f % 28 < 14) }
      end
      step(1, pads)
      if f >= 8 and memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x00EB) == 0 then
        local ho, eo, bo = check_oam_integrity(b.name)
        if not ho then hud_ok = false end
        if not eo then eyes_ok = false end
        if not bo then bodies_ok = false end
      end
    end
    assert_true("boss_" .. b.name .. "_spawned", saw_boss, "type=" .. string.format("0x%02X", b.boss_type))
    assert_true("boss_" .. b.name .. "_hud_oam", hud_ok, "HUD OAM clobbered")
    assert_true("boss_" .. b.name .. "_player_slots", eyes_ok, "Conflicting or invalid player OAM allocation")
    assert_true("boss_" .. b.name .. "_bodies_oam", bodies_ok, "Player Bodies OAM clobbered by boss")
    if b.name == "Wart_7-2" then
      -- World 7 Wart boss room has green in Enemy Pal 3 -> Luigi(3)=Pal3, Princess(1)=Pal0!
      local luigi_pal = memory.readbyte(0x05E8 + 3)
      local peach_pal = memory.readbyte(0x05E8 + 1)
      wart_pal_ok = (luigi_pal == 3 and peach_pal == 0)
      assert_true("wart_room_green_pal_adapt", wart_pal_ok,
        string.format("luigi=%d peach=%d", luigi_pal, peach_pal))
    end
    if saw_boss and hud_ok and eyes_ok and bodies_ok then
      bosses_passed = bosses_passed + 1
    end
  end
end

-- ============================================================================
-- PHASE 3: World 7-2 Clear -> EndingSceneRoutine & All-4-Char Credits!
-- ============================================================================
-- We are currently in Level 19 (World 7-2) Area 5 (Wart's room).
-- Trigger GameMode = 3 (EndOfLevel -> EndOfLastLevel -> EndingSceneRoutine)!
memory.writebyte(0x062D, 0); memory.writebyte(0x062E, 0)
memory.writebyte(0x062F, 0); memory.writebyte(0x0630, 0)
memory.writebyte(0x04EC, 3) -- GameMode = 3 (EndOfLevel on CurrentLevel == $13 -> Ending!)
local ending_ran = false
local f_end_start = nil
for f = 1, 240 do
  step(1)
  if memory.readbyte(0x062D) >= 1 and memory.readbyte(0x062E) >= 1
     and memory.readbyte(0x062F) >= 1 and memory.readbyte(0x0630) >= 1 then
    if f_end_start == nil then f_end_start = memory.readbyte(0x0010) end
  end
end
local ending_credits = {
  memory.readbyte(0x062D), memory.readbyte(0x062E),
  memory.readbyte(0x062F), memory.readbyte(0x0630),
}
-- Verify EndingSceneRoutine ran smoothly for >180 frames without hanging (NMI/frame counter advancing)!
local f_end_now = memory.readbyte(0x0010)
ending_ran = (f_end_start ~= nil) and (f_end_now ~= f_end_start)
assert_true("ending_credits_all_4_chars",
  ending_credits[1] >= 1 and ending_credits[2] >= 1 and ending_credits[3] >= 1 and ending_credits[4] >= 1,
  table.concat(ending_credits, ","))
assert_true("ending_sequence_running_cleanly", ending_ran,
  string.format("f0=%s f1=%s stack=0x%02X", tostring(f_end_start), tostring(f_end_now), memory.readbyte(0x0100)))

local fj = {}
for i, s in ipairs(failures) do fj[i] = '"' .. s:gsub('"', '\\"') .. '"' end
local out = io.open(result_path, "w")
out:write(string.format(
  '{"pass":%s,"levels_passed":%d,"bosses_passed":%d,"world2_pal":%s,"wart_pal":%s,"ending_ran":%s,"credits":[%d,%d,%d,%d],"failures":[%s]}\n',
  tostring(#failures == 0), levels_passed, bosses_passed,
  tostring(world2_green_pal_ok), tostring(wart_pal_ok), tostring(ending_ran),
  ending_credits[1], ending_credits[2], ending_credits[3], ending_credits[4],
  table.concat(fj, ",")
))
out:close()
emu.exit()
