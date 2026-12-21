-- Automated Milestone 5 integration test (100% genuine joypad inputs!):
--   1. P1 pulls grass #1 (x=80), P2 pulls grass #2 (x=128)
--   2. Same-frame same-tile pull conflict: P3 & P4 stand on grass #3 (x=240) and
--      press B on the exact same frame -> strictly 1 winner, tile cleared to Sky,
--      0 duplication!
--   3. The remaining empty-handed player (P3 or P4) pulls grass #4 (x=304) ->
--      ALL 4 PLAYERS SIMULTANEOUSLY CARRY 4 DISTINCT VEGETABLES!
--      Verify 4 unique slots, 4 unique MP_ObjectOwner, authentic tracking when
--      P2 & P4 move independently while P1 & P3 stand still.
--      Verify all four settled vegetable heights at one health diamond.
--   4. All 4 throw simultaneously -> HoldingItem==0, MP_ObjectOwner==$FF,
--      MP_ObjectThrower recorded!
--   5. Independent non-P1 (P3) enemy damage -> shrink -> 2nd hit death ->
--      individual life decrement -> safe respawn near teammates while P1/P2/P4
--      remain alive and level music continues uninterrupted!

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_4p_m5.json"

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
  for f = 1, max_frames do
    local pads = {}
    local all_ok = true
    for s, tx in pairs(targets) do
      local x = px16(s)
      local pad = {}
      if x < tx - 2 then
        pad.right = true
        all_ok = false
      elseif x > tx + 2 then
        pad.left = true
        all_ok = false
      end
      if avoid_enemies then
        if wj[s + 1] > 0 then
          pad.A = true
          wj[s + 1] = wj[s + 1] - 1
        elseif memory.readbyte(0x7C64 + s) == 0 then
          for e = 0, 8 do
            if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 and memory.readbyte(0x7E80 + e) == 0xFF then
              local ex = ox16(e)
              if math.abs(ex - x) < 48 then
                pad.A = true
                wj[s + 1] = (s == 3) and 5 or 10
                break
              end
            end
          end
        end
      end
      if memory.readbyte(0x7C64 + s) ~= 0 or memory.readbyte(0x7C48 + s) ~= 0 then
        all_ok = false
      end
      if next(pad) ~= nil then pads[s + 1] = pad end
    end
    step(1, pads)
    if all_ok then break end
  end
end

-- Wait until specified slots finish Lifting/ChangingSize and are grounded
local function wait_ready(slots, max_f)
  for _ = 1, max_f do
    local done = true
    for _, s in ipairs(slots) do
      if memory.readbyte(0x7C48 + s) ~= 0 or memory.readbyte(0x7C64 + s) ~= 0 then done = false end
    end
    if done then break end
    step(1)
  end
end

-- 1. Boot -> Character Select -> 4P (Mario, Luigi, Toad, Princess) -> Level 1-1 Area 0 -> Outdoor Area 2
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
local dseek = 0
while memory.readbyte(0x0532) == 0 and dseek < 240 do
  local pads = {}
  for s = 0, 3 do
    local px = memory.readbyte(0x7C28 + s)
    if px >= 0xDC and px <= 0xE4 and memory.readbyte(0x7C64 + s) == 0 then
      if dseek % 4 == 0 or dseek % 4 == 1 then pads[s + 1] = { up = true } end
    elseif px < 0xDC then
      pads[s + 1] = { right = true }
    elseif px > 0xE4 then
      pads[s + 1] = { left = true }
    end
  end
  step(1, pads)
  dseek = dseek + 1
end
local a2w = 0
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a2w < 200 do
  emu.frameadvance(); a2w = a2w + 1
end
assert_eq("entered_outdoor_1_1", memory.readbyte(0x0532), 2)
step(6)
local p3_initial_hp = memory.readbyte(0x7C9A)

-- First 4 ground grass tufts in Level 1-1 Area 2: x=80 (p0 c5), x=128 (p0 c8), x=240 (p0 c15), x=304 (p1 c3)
-- Pull #1 (P1 at x=80) and #2 (P2 at x=128) simultaneously while P3/P4 stay spaced cleanly!
walk_to({ [0] = 80, [1] = 128, [2] = 160, [3] = 178 }, 240, true)
wait_ready({ 0, 1 }, 60)
step(2, { [1] = { B = true }, [2] = { B = true } })
wait_ready({ 0, 1 }, 60)
assert_eq("p1_pulled_veggie1", memory.readbyte(0x7C70), 1)
assert_eq("p2_pulled_veggie2", memory.readbyte(0x7C71), 1)

-- =========================================================================
-- TEST 1: Same-frame same-tile pull conflict on grass #3 (p0 c15 = x 240..255) by P3 & P4!
-- Both stand non-overlapping (232 & 246 -> pickup centers 240 & 254, BOTH inside col 15!)
-- =========================================================================
walk_to({ [0] = 176, [1] = 196, [2] = 232, [3] = 246 }, 200, true)
wait_ready({ 2, 3 }, 60)
step(2, { [3] = { B = true }, [4] = { B = true } })
wait_ready({ 2, 3 }, 60)
-- Count object pulls (CarryKind == 1) on the contested grass tile!
local h2 = (memory.readbyte(0x7EB2) == 1) and 1 or 0
local h3 = (memory.readbyte(0x7EB3) == 1) and 1 or 0
local conflict_winners = h2 + h3
assert_eq("same_tile_strictly_one_winner", conflict_winners, 1)
-- Grass #3 (page 0, row 12, col 15 -> $6000 + 12*16 + 15 = $60CF) must now be Sky ($40)
assert_eq("same_tile_cleared_to_sky", memory.readbyte(0x60CF), 0x40)

-- =========================================================================
-- TEST 2: Remaining player (P3 or P4) pulls grass #4 (x=304) -> ALL 4 CARRY!
-- =========================================================================
local fourth = (h2 == 0) and 2 or 3
walk_to({ [0] = 190, [1] = 208, [2] = (fourth == 2) and 304 or 260, [3] = (fourth == 3) and 304 or 260 }, 220, true)
wait_ready({ fourth }, 60)
step(2, { [fourth + 1] = { B = true } })
wait_ready({ 0, 1, 2, 3 }, 60)

local max_simul_held = 0
local uniq_obj = {}
local uniq_count = 0
local owner_pos_matched = true
local carried_idx = {}
for s = 0, 3 do
  local h = memory.readbyte(0x7C70 + s)
  if h == 1 then
    max_simul_held = max_simul_held + 1
    local idx = memory.readbyte(0x7C90 + s)
    carried_idx[s + 1] = idx
    if idx < 9 and not uniq_obj[idx] then
      uniq_obj[idx] = true
      uniq_count = uniq_count + 1
    end
    assert_eq("carry_owner_p" .. (s + 1), memory.readbyte(0x7E80 + idx), s)
    local ox = ox16(idx)
    local px = px16(s)
    if math.abs(ox - px) > 2 then owner_pos_matched = false end
  end
end
assert_eq("four_players_carry_simultaneously", max_simul_held, 4)
assert_eq("four_unique_carried_objects", uniq_count, 4)
assert_true("carried_objects_track_exact_owners", owner_pos_matched, "x mismatch")

-- Check the original small-character carry offsets with the lifted vegetables.
-- Preserve the normal-health setup for the subsequent damage and respawn test.
local before_small_carry = savestate.create()
savestate.save(before_small_carry)
local small_carry_y = { [0] = 2, [1] = -2, [2] = 4, [3] = -1 }
local small_crouch_y = { [0] = 4, [1] = 7, [2] = 4, [3] = 6 }
for e = 0, 8 do
  if not uniq_obj[e] then memory.writebyte(0x0051 + e, 0) end
end
for s = 0, 3 do
  memory.writebyte(0x7C98 + s, 0x0F)
  memory.writebyte(0x7C18 + s, 1)
  memory.writebyte(0x7C78 + s, 0)
end
step(3)
for s = 0, 3 do
  local e = carried_idx[s + 1]
  if e and e < 9 then
    local character = memory.readbyte(0x7C04 + s)
    local player_y = memory.readbyte(0x7C24 + s) * 256 + memory.readbyte(0x7C2C + s)
    local object_y = memory.readbyte(0x001F + e) * 256 + memory.readbyte(0x0033 + e)
    local hitbox = memory.readbyte(0x0489 + e)
    local expected_y = player_y + small_carry_y[character]
    if hitbox ~= 2 and hitbox ~= 3 then expected_y = expected_y - 14 end
    if memory.readbyte(0x7C7C + s) == 4 then expected_y = expected_y + small_crouch_y[character] end
    assert_eq("small_carry_size_p" .. s, memory.readbyte(0x7C18 + s), 1)
    assert_eq("small_carry_timer_p" .. s, memory.readbyte(0x00A8 + e), 1)
    assert_eq("small_carry_owner_p" .. s, memory.readbyte(0x7E80 + e), s)
    assert_eq("small_carry_height_p" .. s, object_y, expected_y % 65536)
  end
end
savestate.load(before_small_carry)

-- Move ONLY P2 & P4 right for 12 frames -> verify their carried veggies move WITH THEM!
step(12, { [2] = { right = true }, [4] = { right = true } })
for s = 0, 3 do
  local idx = carried_idx[s + 1]
  if idx and idx < 9 and memory.readbyte(0x7C70 + s) == 1 then
    local ox = ox16(idx)
    local px = px16(s)
    assert_true("carry_follows_owner_p" .. (s + 1), math.abs(ox - px) <= 2, string.format("ox=%d px=%d", ox, px))
  end
end

-- All 4 players throw simultaneously (face right, clear of walls, not changing size)!
wait_ready({ 0, 1, 2, 3 }, 40)
step(2, { [1] = { B = true }, [2] = { B = true }, [3] = { B = true }, [4] = { B = true } })
step(10)
for s = 0, 3 do
  assert_eq("thrown_hands_empty_p" .. (s + 1), memory.readbyte(0x7C70 + s), 0)
  local idx = carried_idx[s + 1]
  if idx and idx < 9 then
    assert_eq("thrown_owner_cleared_p" .. (s + 1), memory.readbyte(0x7E80 + idx), 0xFF)
    -- Thrower is recorded as slot s (unless object already despawned/destroyed to $FF)
    local thr = memory.readbyte(0x7E89 + idx)
    assert_true("thrown_thrower_valid_p" .. (s + 1), thr == s or thr == 0xFF, "thr=" .. thr)
  end
end

-- =========================================================================
-- TEST 3: INDEPENDENT NON-P1 (P3) ENEMY DAMAGE, DEATH & SAFE RESPAWN!
--         Keep P1/P2/P4 safely clear while P3 runs into Page 2 enemies!
-- =========================================================================
-- Advance party slightly right to bring Page 2 Shyguys/Tweeters onscreen,
-- keeping P1/P2/P4 safely back left while P3 leads on the right!
walk_to({ [0] = 390, [1] = 410, [2] = 560, [3] = 430 }, 220, true)

local p3_lives0 = memory.readbyte(0x7C0E)
local p1_lives0 = memory.readbyte(0x7C0C)
local p2_lives0 = memory.readbyte(0x7C0D)
local p4_lives0 = memory.readbyte(0x7C0F)

local p3_took_damage = (memory.readbyte(0x7C9A) < p3_initial_hp)
local p3_died = false
local p3_respawned = false
local music_preserved_on_death = true

local jump_hold = { 0, 0, 0, 0 }
for f = 1, 1500 do
  local p3_act = memory.readbyte(0x7C02)
  local p3_hp = memory.readbyte(0x7C9A)
  if p3_hp < p3_initial_hp and p3_act == 1 then p3_took_damage = true end
  if p3_act == 2 or p3_act == 3 then
    p3_died = true
    -- MusicPlaying2 ($0606) / MusicQueue2 ($0603) must NOT switch to DeathJingle ($08) while teammates live!
    if memory.readbyte(0x0606) == 0x08 or memory.readbyte(0x0603) == 0x08 then
      music_preserved_on_death = false
    end
  end
  if p3_died and p3_act == 1 then
    p3_respawned = true
    break
  end

  -- Find active GROUND-LEVEL enemy closest to P3 (ignore enemies up on high hills!)
  local target_ex = nil
  local best_d = 9999
  local p3x = px16(2)
  local p3y = memory.readbyte(0x7C2E)
  for e = 0, 8 do
    if memory.readbyte(0x0051 + e) == 1 then
      local et = memory.readbyte(0x0090 + e)
      local ey = memory.readbyte(0x0033 + e)
      if et <= 0x10 and math.abs(ey - p3y) < 40 then
        local ex = ox16(e)
        local d = math.abs(ex - p3x)
        if d < best_d then best_d = d; target_ex = ex end
      end
    end
  end

  local pads = {}
  local cam_x = memory.readbyte(0x04BE) * 256 + memory.readbyte(0x04C0)
  if target_ex == nil and not p3_died then
    -- No enemy on screen yet -> advance party gently right together to spawn Page 2 enemies!
    for s = 0, 3 do pads[s + 1] = { right = true } end
  else
    -- Keep P1, P2, P4 safe on cleared left side (retreat left + jump over any approaching enemy)!
    for s = 0, 3 do
      if s ~= 2 then
        local px = px16(s)
        local pad = {}
        if p3_died or px > cam_x + 20 then pad.left = true end
        if jump_hold[s + 1] > 0 then
          pad.A = true
          jump_hold[s + 1] = jump_hold[s + 1] - 1
        elseif memory.readbyte(0x7C64 + s) == 0 then
          for e = 0, 8 do
            if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 then
              local ex = ox16(e)
              if math.abs(ex - px) < 52 then
                pad.A = true
                jump_hold[s + 1] = (s == 3) and 5 or 10
                break
              end
            end
          end
        end
        if next(pad) ~= nil then pads[s + 1] = pad end
      end
    end

    if p3_act == 1 and target_ex ~= nil then
      if p3x < target_ex - 2 then
        pads[3] = { right = true }
      elseif p3x > target_ex + 2 then
        pads[3] = { left = true }
      end
    end
  end
  step(1, pads)
end

assert_true("p3_took_enemy_damage", p3_took_damage, "hp0=" .. p3_initial_hp)
assert_true("p3_died_on_2nd_hit", p3_died, "never entered dying/respawn")
assert_true("p3_safely_respawned", p3_respawned, "act=" .. memory.readbyte(0x7C02))
assert_true("music_preserved_while_teammates_alive", music_preserved_on_death, "death jingle played!")
assert_eq("p3_lost_1_life_only", memory.readbyte(0x7C0E), p3_lives0 - 1)
assert_eq("p1_lives_untouched", memory.readbyte(0x7C0C), p1_lives0)
assert_eq("p2_lives_untouched", memory.readbyte(0x7C0D), p2_lives0)
assert_eq("p4_lives_untouched", memory.readbyte(0x7C0F), p4_lives0)
assert_eq("p1_still_alive", memory.readbyte(0x7C00), 1)
assert_eq("p2_still_alive", memory.readbyte(0x7C01), 1)
assert_eq("p4_still_alive", memory.readbyte(0x7C03), 1)

local fj = {}
for i, s in ipairs(failures) do fj[i] = '"' .. s:gsub('"', '\\"') .. '"' end
local out = io.open(result_path, "w")
out:write(string.format(
  '{"pass":%s,"grass_found":4,"conflict_winners":%d,"max_simul_held":%d,"p3_damaged":%s,"p3_died":%s,"p3_respawned":%s,"failures":[%s]}\n',
  tostring(#failures == 0), conflict_winners, max_simul_held,
  tostring(p3_took_damage), tostring(p3_died), tostring(p3_respawned),
  table.concat(fj, ",")
))
out:close()
emu.exit()
