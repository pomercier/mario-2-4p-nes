-- Automated Milestone 6 + Milestone 7 Integration Test A:
--   1. Simultaneous dual-door trigger guard (P1 & P2 press Up at Area 0 door on same frame)
--   2. 4P color-coded vertical left-margin Health HUD verification (OAM $F0/$F4/$F8/$FC)
--   3. Pause screen (Start) + disabled P2 Up+A+B suicide cheat + clean Unpause
--   4. Non-P1 (P2) carrying a Veggie through a Door (Area 2 -> Area 0) -> ownership preserved!
--   5. Subspace Potion -> Subspace Door -> All 4 players enter Subspace ->
--      Collect Subspace Mushroom -> 2nd HUD Heart sprite appears -> Return to Main Area!

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_m6_m7_a.json"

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
local function ox16(e)
  return memory.readbyte(0x0015 + e) * 256 + memory.readbyte(0x0029 + e)
end

local function walk_to(targets, max_frames, avoid_enemies)
  local wj = { 0, 0, 0, 0 }
  local prev_x = { -1, -1, -1, -1 }
  local stuck = { 0, 0, 0, 0 }
  for _ = 1, max_frames do
    local pads = {}
    local all_ok = true
    for s, tx in pairs(targets) do
      local x = px16(s)
      local pad = {}
      local moving = false
      if x < tx - 2 then
        pad.right = true; all_ok = false; moving = true
      elseif x > tx + 2 then
        pad.left = true; all_ok = false; moving = true
      end
      if moving then
        local blocked_by_mate = false
        for o = 0, 3 do
          if o ~= s and memory.readbyte(0x7C00 + o) == 1 then
            local dx = px16(o) - x
            if (pad.right and dx > 0 and dx <= 20) or (pad.left and dx < 0 and dx >= -20) then
              blocked_by_mate = true; break
            end
          end
        end
        if blocked_by_mate and math.abs(x - tx) >= math.abs(prev_x[s + 1] - tx) and memory.readbyte(0x7C64 + s) == 0 then
          stuck[s + 1] = stuck[s + 1] + 1
          if stuck[s + 1] >= (4 + s * 4) then wj[s + 1] = 6; stuck[s + 1] = 0 end
        else
          stuck[s + 1] = 0
        end
      else
        stuck[s + 1] = 0
      end
      prev_x[s + 1] = x
      if wj[s + 1] > 0 then
        pad.A = true; wj[s + 1] = wj[s + 1] - 1
      elseif avoid_enemies and memory.readbyte(0x7C64 + s) == 0 then
        for e = 0, 8 do
          if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 and memory.readbyte(0x7E80 + e) == 0xFF then
            if math.abs(ox16(e) - x) < 48 then
              pad.A = true; wj[s + 1] = (s == 3) and 5 or 10; break
            end
          end
        end
      end
      if memory.readbyte(0x7C64 + s) ~= 0 or memory.readbyte(0x7C48 + s) ~= 0 then all_ok = false end
      if next(pad) ~= nil then pads[s + 1] = pad end
    end
    step(1, pads)
    if all_ok then break end
  end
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
local land_w = 0
while (memory.readbyte(0x7C64) ~= 0 or memory.readbyte(0x7C65) ~= 0 or
       memory.readbyte(0x7C66) ~= 0 or memory.readbyte(0x7C67) ~= 0) and land_w < 180 do
  emu.frameadvance(); land_w = land_w + 1
end
step(8)

-- Descend Area 0 shaft with all 4 players
local fall_f = 0
while (memory.readbyte(0x7C24) < 3 or memory.readbyte(0x7C25) < 3 or
       memory.readbyte(0x7C26) < 3 or memory.readbyte(0x7C27) < 3 or
       memory.readbyte(0x7C64) ~= 0 or memory.readbyte(0x7C65) ~= 0 or
       memory.readbyte(0x7C66) ~= 0 or memory.readbyte(0x7C67) ~= 0) and fall_f < 520 do
  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(0x7C24 + s) < 3 then pads[s + 1] = { right = true } end
  end
  step(1, pads); fall_f = fall_f + 1
end

-- TEST 1: Simultaneous dual-door trigger guard (rightmost of P1/P2 at door $DE, the other beside at $CA,
-- P3/P4 clear; both P1 & P2 press Up together -> strictly 1 owner wins transition!)
local p0_right = (px16(0) >= px16(1))
walk_to({
  [0] = p0_right and 0xDE or 0xCA,
  [1] = p0_right and 0xCA or 0xDE,
  [2] = 0x90,
  [3] = 0x70,
}, 180, false)
step(1)
step(2, { [1] = { up = true }, [2] = { up = true } })
local door_owner = memory.readbyte(0x05E3)
assert_true("dual_door_single_owner", door_owner == 0 or door_owner == 1,
  string.format("owner=%d xs=%d,%d,%d,%d airs=%d,%d,%d,%d",
    door_owner, px16(0), px16(1), px16(2), px16(3),
    memory.readbyte(0x7C64), memory.readbyte(0x7C65), memory.readbyte(0x7C66), memory.readbyte(0x7C67)))

local a2w = 0
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a2w < 200 do
  emu.frameadvance(); a2w = a2w + 1
end
assert_eq("entered_area2_after_dual_door", memory.readbyte(0x0532), 2)
assert_eq("transition_owner_reset_after_door", memory.readbyte(0x05E3), 0xFF)
for s = 0, 3 do
  assert_eq("all4_alive_area2_s" .. s, memory.readbyte(0x7C00 + s), 1)
end
step(4)

-- TEST 2: Verify 4P Individual Color-Coded Horizontal Health Bars in OAM $00/$08/$10/$18 (2 hearts each!)
local hud_oam = { 0x00, 0x08, 0x10, 0x18 }
local hud_y   = { 0x18, 0x28, 0x38, 0x48 }
for s = 0, 3 do
  local o = hud_oam[s + 1]
  local y = memory.readbyte(0x0200 + o)
  local tile = memory.readbyte(0x0201 + o)
  local attr = memory.readbyte(0x0202 + o)
  local x = memory.readbyte(0x0203 + o)
  local cid = memory.readbyte(0x7C04 + s)
  local want_pal = memory.readbyte(0x05E8 + cid)
  if cid == 2 then want_pal = 1 end -- contrast for Toad health diamonds
  assert_eq("hud_y_s" .. s, y, hud_y[s + 1])
  assert_eq("hud_x_s" .. s, x, 0x08)
  assert_eq("hud_tile_full_s" .. s, tile, 0xB8)
  assert_eq("hud_pal_s" .. s, attr % 4, want_pal % 4)
  assert_eq("hud_h2_y_s" .. s, memory.readbyte(0x0200 + o + 4), hud_y[s + 1])
  assert_eq("hud_h2_x_s" .. s, memory.readbyte(0x0203 + o + 4), 0x10)
  assert_eq("hud_h2_tile_s" .. s, memory.readbyte(0x0201 + o + 4), 0xB8)
end

-- TEST 3: Pause Screen & Disabled P2 Up+A+B Suicide Cheat!
step(2, { [1] = { start = true } })
local pw = 0
while memory.readbyte(0x0100) ~= 0x41 and pw < 60 do emu.frameadvance(); pw = pw + 1 end
assert_eq("entered_pause_screen", memory.readbyte(0x0100), 0x41)

-- Hold P2 Up+A+B for 20 frames while paused -> MUST NOT kill anyone!
step(20, { [2] = { up = true, A = true, B = true } })
for s = 0, 3 do
  assert_eq("pause_no_suicide_alive_s" .. s, memory.readbyte(0x7C00 + s), 1)
  assert_eq("pause_no_suicide_lives_s" .. s, memory.readbyte(0x7C0C + s), 3)
end

-- Unpause cleanly
step(2, { [1] = { start = true } })
local upw = 0
while memory.readbyte(0x0100) ~= 0xC0 and upw < 90 do emu.frameadvance(); upw = upw + 1 end
assert_eq("unpaused_cleanly", memory.readbyte(0x0100), 0xC0)
step(4)
-- Confirm HUD still intact after unpause
for s = 0, 3 do
  assert_eq("hud_intact_post_unpause_s" .. s, memory.readbyte(0x0201 + hud_oam[s + 1]), 0xB8)
end

-- TEST 4: Non-P1 (P2 = Luigi) pulls grass at x=80, carries Enemy_Key ($3D) to Door at x=16, enters Door ->
-- Verify ALL 4 enter Area 0 AND P2 STILL OWNS/CARRIES the exact Key in Area 0!
-- Park teammates cleanly to the right (100, 116, 132) keeping cam_x=0 while leaving P2's path 80->16 wide open!
walk_to({ [0] = 100, [1] = 80, [2] = 116, [3] = 132 }, 200, true)
step(2, { [2] = { B = true } })
step(24)
assert_eq("p2_holding_before_door", memory.readbyte(0x7C71), 1)
local p2_held_idx = memory.readbyte(0x7C91)
memory.writebyte(0x0090 + p2_held_idx, 0x3D) -- Enemy_Key ($3D)
local carried_type_before = 0x3D
-- Walk P2 left to the entrance door at x=16 (unobstructed!)
walk_to({ [1] = 16 }, 160, false)
step(1)
step(2, { [2] = { up = true } })
local a0w = 0
while not (memory.readbyte(0x0532) == 0 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a0w < 200 do
  emu.frameadvance(); a0w = a0w + 1
end
assert_eq("p2_door_entered_area0", memory.readbyte(0x0532), 0)
step(3)
assert_eq("p2_still_holding_after_door", memory.readbyte(0x7C71), 1)
local new_cidx = memory.readbyte(0x7C91)
assert_eq("carryover_slot_is_5", new_cidx, 5)
assert_eq("carryover_owner_is_p2", memory.readbyte(0x7E80 + new_cidx), 1)
assert_eq("carryover_type_preserved", memory.readbyte(0x0090 + new_cidx), carried_type_before)
assert_eq("p1_not_holding_carryover", memory.readbyte(0x7C70), 0)

-- Re-enter Area 2 via the Area 0 exit door (x=$E0) without blocking doorway
walk_to({ [0] = 0xDE, [1] = 0xCA, [2] = 0x90, [3] = 0x70 }, 160, false)
step(2, { [1] = { up = true } })
a2w = 0
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a2w < 200 do
  emu.frameadvance(); a2w = a2w + 1
end
assert_eq("returned_area2_for_subspace", memory.readbyte(0x0532), 2)
step(4)
-- Have P2 drop/throw the carried veggie cleanly before Subspace test
step(2, { [2] = { B = true } })
step(12)

-- TEST 5: Subspace Potion -> Subspace Door -> All 4 Enter Subspace -> Collect Mushroom -> 2nd HUD Heart -> Exit!
-- Place GrassPotion ($49) at p0 c8 r12 (x=128) and SubspaceMushroom1 ($41) at p0 c3 r12 (x=48)
-- so Potion lands on pure Sky ($40) and GenerateSubspaceArea + CreateSubspaceMushroomObject run authentically!
memory.writebyte(0x6000 + 12 * 16 + 8, 0x49)
memory.writebyte(0x6000 + 12 * 16 + 3, 0x41)
walk_to({ [0] = 32, [1] = 128, [2] = 164, [3] = 180 }, 200, true)
for _ = 1, 40 do if memory.readbyte(0x7C65) == 0 then break end; step(1) end
walk_to({ [1] = 128 }, 40, false)
step(2, { [2] = { B = true } }) -- P2 pulls Potion!
for _ = 1, 60 do
  if memory.readbyte(0x7C49) == 0 and memory.readbyte(0x7C71) == 1 then break end
  step(1)
end
local p2_cidx = memory.readbyte(0x7C91)
assert_eq("p2_pulled_potion", memory.readbyte(0x0090 + p2_cidx), 0x3E)
step(2, { [2] = { left = true } }) -- face left onto clear flat ground (x~96)!
step(2, { [2] = { B = true } }) -- P2 throws Potion -> spawns Subspace Door!

local door_slot = nil
for _ = 1, 90 do
  for e = 0, 8 do
    if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) == 0x3C then
      door_slot = e; break
    end
  end
  if door_slot ~= nil then break end
  step(1)
end
assert_true("subspace_door_spawned", door_slot ~= nil, "no Enemy_SubspaceDoor")

-- Walk P2 to the Subspace Door and press Up!
local entered_subspace = false
local sub_all4_alive = false
local mushroom_collected = false
local second_heart_found = false
local returned_main_area = false
local p2_maxhp_preserved = false

if door_slot ~= nil then
  local dx = ox16(door_slot)
  walk_to({ [1] = dx - 16 }, 120, false)
  step(6) -- let Luigi's momentum settle completely
  for f = 1, 200 do
    if memory.readbyte(0x0628) == 2 and memory.readbyte(0x04AE) == 1 then
      entered_subspace = true; break
    end
    local x1 = px16(1)
    local pad = {}
    if x1 < dx + 1 then pad.right = true
    elseif x1 > dx + 3 then pad.left = true end
    if math.abs(x1 - dx) <= 6 and (f % 6 < 3) then pad.up = true end
    step(1, { [2] = pad })
  end
end
assert_true("entered_subspace", entered_subspace, "InSubspaceOrJar=" .. memory.readbyte(0x0628))

if entered_subspace then
  step(6)
  sub_all4_alive = (memory.readbyte(0x7C00) == 1 and memory.readbyte(0x7C01) == 1 and
                    memory.readbyte(0x7C02) == 1 and memory.readbyte(0x7C03) == 1)
  assert_true("subspace_all4_alive", sub_all4_alive, "active flags")

  -- Find the Subspace Mushroom object (Enemy_Mushroom = $3F) and walk P2 to touch/collect it!
  -- Also move P3 right a bit to prove non-slot-0 players are actively simulated inside Subspace!
  local p3_x0 = px16(2)
  step(10, { [3] = { right = true } })
  local p3_moved_in_subspace = (px16(2) ~= p3_x0)
  assert_true("p3_controllable_in_subspace", p3_moved_in_subspace, "p3_x0=" .. p3_x0)

  local mushroom_seen = false
  local shortest_gap = 0xFFFF
  local last_mx = nil
  local on_mushroom_frames = 0
  for f = 1, 240 do
    if memory.readbyte(0x7C9D) >= 1 then -- P2 MP_PlayerMaxHealth >= 1 (3 hearts!)
      mushroom_collected = true; break
    end
    local mx, my = nil, nil
    for e = 0, 8 do
      if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) == 0x3F then
        mx = ox16(e)
        my = memory.readbyte(0x0033 + e)
        mushroom_seen = true; last_mx = mx; break
      end
    end
    local pad2 = {}
    if mx ~= nil then
      local p2x = px16(1)
      local p2y = memory.readbyte(0x7C2D)
      shortest_gap = math.min(shortest_gap, math.abs(p2x - mx))
      -- Only issue B when P2 is actually supported above the object.
      -- Earlier mid-air B pulses could lift a nearby teammate instead.
      local above = my - p2y >= 8 and my - p2y <= 40
      local grounded = memory.readbyte(0x7C65) == 0
      local close = math.abs(p2x - mx) <= 6
      if grounded and above and close and memory.readbyte(0x7F3F) == 0xFF then
        on_mushroom_frames = on_mushroom_frames + 1
        pad2.B = (f % 6 < 3)
      else
        if p2x < mx - 2 then pad2.right = true
        elseif p2x > mx + 2 then pad2.left = true end
        if grounded and math.abs(p2x - mx) < 32 and not (above and close) then
          pad2.A = (f % 18 < 10)
        end
      end
    else
      -- Scan right/left for mushroom if not found yet
      pad2.right = (f % 80 < 40)
      pad2.left = not pad2.right
    end
    local pads = { [2] = pad2 }
    if mx then
      -- P1/P3/P4 are real solid bodies. Keep the pickup path clear
      -- using their controllers instead of manipulating their positions.
      for _, s in ipairs({0, 2, 3}) do
        local x = px16(s)
        if math.abs(x - mx) < 24 then
          pads[s + 1] = {
            left = x <= mx, right = x > mx,
            A = f % 24 < 10
          }
        end
      end
    end
    step(1, pads)
  end
  assert_true("p2_collected_subspace_mushroom", mushroom_collected,
    string.format("maxhp=%d seen=%s target_x=%s min_dx=%d slots_x=%d/%d/%d/%d p2_y=%d state=%d active=%d on_object=%d",
      memory.readbyte(0x7C9D), tostring(mushroom_seen), tostring(last_mx), shortest_gap,
      px16(0), px16(1), px16(2), px16(3), memory.readbyte(0x7C2D),
      memory.readbyte(0x7C49), memory.readbyte(0x7C01), on_mushroom_frames))

  if mushroom_collected then
    step(2)
    -- Verify 3rd HUD Heart sprite appears at X=$18, Y=hud_y[2] ($28), tile=$B8 (3/3 HP)!
    for o = 0, 0xFC, 4 do
      if memory.readbyte(0x0200 + o) == 0x28 and memory.readbyte(0x0201 + o) == 0xB8 and memory.readbyte(0x0203 + o) == 0x18 then
        second_heart_found = true; break
      end
    end
    assert_true("third_hud_heart_sprite_visible", second_heart_found, "hp=" .. memory.readbyte(0x7C99))
  end

  -- Wait for Subspace timer to expire and return to Main Area cleanly!
  for _ = 1, 900 do
    if memory.readbyte(0x0628) == 0 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0 then
      returned_main_area = true; break
    end
    step(1)
  end
  assert_true("returned_main_area_from_subspace", returned_main_area, "InSubspaceOrJar=" .. memory.readbyte(0x0628))
  if returned_main_area then
    step(4)
    for s = 0, 3 do
      assert_eq("all4_alive_post_subspace_s" .. s, memory.readbyte(0x7C00 + s), 1)
    end
    p2_maxhp_preserved = (memory.readbyte(0x7C9D) >= 1 and memory.readbyte(0x7C99) >= 0x20)
    assert_true("p2_mushroom_hp_preserved_in_main", p2_maxhp_preserved,
      string.format("maxhp=%d hp=0x%02X", memory.readbyte(0x7C9D), memory.readbyte(0x7C99)))
  end
end

local fj = {}
for i, s in ipairs(failures) do fj[i] = '"' .. s:gsub('"', '\\"') .. '"' end
local out = io.open(result_path, "w")
out:write(string.format(
  '{"pass":%s,"dual_door_owner":%d,"entered_subspace":%s,"mushroom_collected":%s,"second_heart":%s,"returned_main":%s,"failures":[%s]}\n',
  tostring(#failures == 0), door_owner, tostring(entered_subspace), tostring(mushroom_collected),
  tostring(second_heart_found), tostring(returned_main_area), table.concat(fj, ",")
))
out:close()
emu.exit()
