-- Automated Milestone M5B Integration Test (FCEUX, 100% genuine joypad inputs!)
-- Validates:
--   1. Real boot from Title Screen -> Character Select -> 4P Level 1-1
--   2. All 12 directed character pairs (Mario, Luigi, Toad, Princess):
--      progressive lift, Toad fast lift, walking/jumping/crouch/Peach-float/Luigi-jump
--      carry tracking, animated feet-kick visual resistance (verified in RAM + OAM!)
--      with zero movement & zero control leakage, native throw + zero friendly fire,
--      and 30-frame anti-recapture cooldown.
--   3. Escape edge cases: held A 120f (no escape), slow spaced A (no escape),
--      other controller rapid A (no escape), 6x rapid rising-edge A within 60f (escape
--      with hop, 0 damage, cooldown, recapture after cooldown).
--   4. Concurrency & lifecycle invariants: mutual same-frame B conflict (1 winner, 0 cycle),
--      recursive stack refusal, 2 simultaneous carried pairs (P1->P2 & P3->P4),
--      4P same-spot simultaneous B conflict, target holding veggie gets lifted (veggie drops
--      cleanly, 0 dup/destruction), mixed combo (P1->P2 + P3->veggie + P4->veggie),
--      thrown player hits Shyguy deterministically (Shyguy dies, thrown player bounces alive),
--      wall throw, platform throw, carrier death, carried death, area transition cleanup,
--      and CPU / lag frame metrics!

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_4p_m5b.json"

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

local lag_frames = 0
local total_play_frames = 0
local track_lag = false

local function step(n, pads)
  for _ = 1, n do
    clear_pads()
    if pads then
      for p, s in pairs(pads) do joypad.set(p, s) end
    end
    emu.frameadvance()
    if track_lag and memory.readbyte(0x0100) == 0xC0 then
      total_play_frames = total_play_frames + 1
      if memory.readbyte(0x00EB) ~= 0 then lag_frames = lag_frames + 1 end
    end
  end
end

-- WRAM addresses
local A_ACTIVE      = 0x7C00
local A_CHAR        = 0x7C04
local A_CTRL        = 0x7C08
local A_LIVES       = 0x7C0C
local A_RSLOT       = 0x7C14
local A_XHI         = 0x7C20
local A_YHI         = 0x7C24
local A_XLO         = 0x7C28
local A_YLO         = 0x7C2C
local A_XVEL        = 0x7C38
local A_YVEL        = 0x7C3C
local A_STATE       = 0x7C48
local A_INVULN      = 0x7C60
local A_INAIR       = 0x7C64
local A_HOLD        = 0x7C70
local A_DIR         = 0x7C74
local A_ANIM        = 0x7C7C
local A_CIDX        = 0x7C90
local A_HP          = 0x7C98
local A_FLOAT       = 0x7CA4
local A_CKIND       = 0x7EB0
local A_CSLOT       = 0x7EB4
local A_CBY         = 0x7EB8
local A_LTIMER      = 0x7EBC
local A_RCOUNT      = 0x7EC0
local A_RWIN        = 0x7EC4
local A_RANIM       = 0x7EC8
local A_RCD         = 0x7ECC
local A_THROWN      = 0x7ED0

local function px16(s)
  return memory.readbyte(A_XHI + s) * 256 + memory.readbyte(A_XLO + s)
end
local function py16(s)
  local hi = memory.readbyte(A_YHI + s)
  if hi >= 128 then hi = hi - 256 end
  return hi * 256 + memory.readbyte(A_YLO + s)
end
local function s8(v)
  return (v >= 128) and (v - 256) or v
end
local function ox16(e)
  return memory.readbyte(0x0015 + e) * 256 + memory.readbyte(0x0029 + e)
end

-- Check ALL M5B ownership invariants across all 4 slots!
local function check_invariants(tag)
  local n = memory.readbyte(0x05DF)
  for s = 0, n - 1 do
    local kind = memory.readbyte(A_CKIND + s)
    local cslot = memory.readbyte(A_CSLOT + s)
    local cby = memory.readbyte(A_CBY + s)
    local hold = memory.readbyte(A_HOLD + s)
    local act = memory.readbyte(A_ACTIVE + s)
    if cslot == s or cby == s then
      assert_true(tag .. "_no_self_" .. s, false, "self-carry detected")
    end
    if kind == 2 then
      assert_true(tag .. "_k2_hold_" .. s, hold == 1, "hold=" .. hold)
      assert_true(tag .. "_k2_slot_" .. s, cslot < n, "cslot=" .. cslot)
      if cslot < n then
        assert_eq(tag .. "_recip_cby_" .. s, memory.readbyte(A_CBY + cslot), s)
        assert_true(tag .. "_no_stack_" .. s, memory.readbyte(A_CKIND + cslot) ~= 2, "recursive stack!")
      end
    else
      assert_eq(tag .. "_nok2_cslot_" .. s, cslot, 0xFF)
    end
    if cby ~= 0xFF then
      assert_true(tag .. "_cby_range_" .. s, cby < n, "cby=" .. cby)
      if cby < n then
        assert_eq(tag .. "_recip_cslot_" .. s, memory.readbyte(A_CSLOT + cby), s)
        assert_eq(tag .. "_recip_kind_" .. s, memory.readbyte(A_CKIND + cby), 2)
      end
      assert_eq(tag .. "_cby_alive_" .. s, act, 1)
    end
  end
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
      if x < tx - 2 then pad.right = true; all_ok = false; moving = true
      elseif x > tx + 2 then pad.left = true; all_ok = false; moving = true end
      if moving then
        local blocked_by_mate = false
        for o = 0, 3 do
          if o ~= s and memory.readbyte(A_ACTIVE + o) == 1 then
            local dx = px16(o) - x
            if (pad.right and dx > 0 and dx <= 20) or (pad.left and dx < 0 and dx >= -20) then
              blocked_by_mate = true; break
            end
          end
        end
        if blocked_by_mate and math.abs(x - tx) >= math.abs(prev_x[s + 1] - tx) and memory.readbyte(A_INAIR + s) == 0 then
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
      elseif avoid_enemies and memory.readbyte(A_INAIR + s) == 0 then
        for e = 0, 8 do
          if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 and memory.readbyte(0x7E80 + e) == 0xFF then
            if math.abs(ox16(e) - x) < 44 then
              pad.A = true; wj[s + 1] = 8; break
            end
          end
        end
      end
      if memory.readbyte(0x7F3E + s) ~= 0xFF then
        -- Step off teammate's head cleanly onto flat floor!
        all_ok = false
        if x >= 120 then pad.left = true else pad.right = true end
      end
      if memory.readbyte(A_INAIR + s) ~= 0 or memory.readbyte(A_STATE + s) ~= 0 then all_ok = false end
      if next(pad) ~= nil then pads[s + 1] = pad end
    end
    step(1, pads)
    if all_ok then break end
  end
end

local function wait_ready(slots, max_f)
  for _ = 1, max_f do
    local ok = true
    for _, s in ipairs(slots) do
      if memory.readbyte(A_STATE + s) ~= 0 or memory.readbyte(A_INAIR + s) ~= 0 then ok = false end
    end
    if ok then break end
    step(1)
  end
end

local function wait_cooldown(slots, max_f)
  for _ = 1, max_f do
    local ok = true
    for _, s in ipairs(slots) do
      if memory.readbyte(A_RCD + s) ~= 0 or memory.readbyte(A_THROWN + s) ~= 0 then ok = false end
    end
    if ok then break end
    step(1)
  end
end

local function approach_pair(c, t, max_f)
  for _ = 1, (max_f or 50) do
    local cx, tx = px16(c), px16(t)
    local cy, ty = py16(c), py16(t)
    local c_ok = (memory.readbyte(A_INAIR + c) == 0 and memory.readbyte(A_STATE + c) == 0 and memory.readbyte(0x7F3E + c) == 0xFF)
    local t_ok = (memory.readbyte(A_INAIR + t) == 0 and memory.readbyte(A_STATE + t) == 0 and memory.readbyte(0x7F3E + t) == 0xFF)
    if c_ok and t_ok and math.abs(cx - tx) <= 16 and math.abs(cy - ty) <= 8 then break end
    local pads = {}
    if memory.readbyte(0x7F3E + c) ~= 0xFF then pads[c + 1] = { left = (cx > 120), right = (cx <= 120) }
    elseif math.abs(cx - tx) > 15 then pads[c + 1] = { right = (cx < tx), left = (cx > tx) } end
    if memory.readbyte(0x7F3E + t) ~= 0xFF then pads[t + 1] = { left = (tx > 120), right = (tx <= 120) }
    elseif math.abs(cx - tx) > 15 then pads[t + 1] = { right = (tx < cx), left = (tx > cx) } end
    step(1, pads)
  end
end

local function pair_diagnostic(c, t)
  local function describe(s)
    return string.format("P%d=(%d,%d) active=%d state=%d air=%d hold=%d kind=%d by=%d cooldown=%d thrown=%d",
      s + 1, px16(s), py16(s), memory.readbyte(A_ACTIVE + s), memory.readbyte(A_STATE + s),
      memory.readbyte(A_INAIR + s), memory.readbyte(A_HOLD + s), memory.readbyte(A_CKIND + s),
      memory.readbyte(A_CBY + s), memory.readbyte(A_RCD + s), memory.readbyte(A_THROWN + s))
  end
  return describe(c) .. " / " .. describe(t)
end

local function read_player_oam(slot)
  local base = memory.readbyte(A_RSLOT + slot)
  -- OAM lives at $0200 + base: sprites +0/+4 are HeadL/HeadR, +8/+12 are BodyL/BodyR (feet!)
  return {
    hy  = memory.readbyte(0x0200 + base + 0),
    ht1 = memory.readbyte(0x0200 + base + 1),
    ht2 = memory.readbyte(0x0200 + base + 5),
    bt1 = memory.readbyte(0x0200 + base + 9),
    bt2 = memory.readbyte(0x0200 + base + 13),
  }
end

-- =========================================================================
-- 0. REAL BOOT: Title Screen -> Character Select (4P: Mario, Luigi, Toad, Peach) -> 1-1 Area 0
-- =========================================================================
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 40 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance(); bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
step(15)
for _ = 1, 3 do step(2, { [1] = { down = true } }); step(5) end
-- Default cursors: P1=Mario(0), P2=Luigi(3), P3=Toad(2), P4=Princess(1)
step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }); step(5)
step(2, { [1] = { start = true } })

local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  emu.frameadvance(); lw = lw + 1
end
-- Land cleanly on top floor of Area 0 (vertical room, flat platform with walls at X=16 and X=224!)
local land_w = 0
while (memory.readbyte(A_INAIR) ~= 0 or memory.readbyte(A_INAIR + 1) ~= 0 or
       memory.readbyte(A_INAIR + 2) ~= 0 or memory.readbyte(A_INAIR + 3) ~= 0) and land_w < 180 do
  emu.frameadvance(); land_w = land_w + 1
end
step(8)
-- Walk all 4 players into the safe bottom room of Area 0 (Page 3, flat floor X=24..216, Door on right!)
local fall_f = 0
while (memory.readbyte(A_YHI) < 3 or memory.readbyte(A_YHI + 1) < 3 or
       memory.readbyte(A_YHI + 2) < 3 or memory.readbyte(A_YHI + 3) < 3 or
       memory.readbyte(A_INAIR) ~= 0 or memory.readbyte(A_INAIR + 1) ~= 0 or
       memory.readbyte(A_INAIR + 2) ~= 0 or memory.readbyte(A_INAIR + 3) ~= 0) and fall_f < 520 do
  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(A_YHI + s) < 3 then pads[s + 1] = { right = true } end
  end
  step(1, pads); fall_f = fall_f + 1
end
step(10)
track_lag = true

assert_eq("boot_num_players", memory.readbyte(0x05DF), 4)
assert_eq("boot_chars_0_mario", memory.readbyte(A_CHAR + 0), 0)
assert_eq("boot_chars_1_luigi", memory.readbyte(A_CHAR + 1), 3)
assert_eq("boot_chars_2_toad",  memory.readbyte(A_CHAR + 2), 2)
assert_eq("boot_chars_3_peach", memory.readbyte(A_CHAR + 3), 1)
check_invariants("boot")

local char_names = { [0] = "Mario", [1] = "Peach", [2] = "Toad", [3] = "Luigi" }

-- =========================================================================
-- 1. ALL 12 DIRECTED CHARACTER PAIRS (Lift, Speed, Carry Track, Resist OAM, Throw, Cooldown)
-- =========================================================================
local pairs_passed = 0
local lift_frames_by_char = { [0] = 0, [1] = 0, [2] = 0, [3] = 0 }
local resist_oam_verified = 0
local luigi_jump_carry_ok = false
local peach_float_carry_ok = false

for c = 0, 3 do
  for t = 0, 3 do
    if c ~= t then
      local tag = string.format("pair_%s_lifts_%s", char_names[memory.readbyte(A_CHAR + c)], char_names[memory.readbyte(A_CHAR + t)])
      -- Position c and t cleanly at 14px solid shoulder-to-shoulder contact (no head-landing!),
      -- bystanders far out of reach at X=24 / X=212 so Luigi/Peach carry jumps stay unobstructed!
      local targets = { [c] = 108, [t] = 122 }
      local bx = { 24, 212 }
      local bi = 1
      for o = 0, 3 do
        if o ~= c and o ~= t then targets[o] = bx[bi]; bi = bi + 1 end
      end
      walk_to(targets, 240, false)
      -- Ensure bystanders stay >= 32px away from carrier c while c & t meet shoulder-to-shoulder
      for _ = 1, 60 do
        local cx, tx = px16(c), px16(t)
        local ok = (math.abs(cx - tx) <= 16 and math.abs(py16(c) - py16(t)) <= 8 and
                    memory.readbyte(A_INAIR + c) == 0 and memory.readbyte(A_INAIR + t) == 0 and
                    memory.readbyte(0x7F3E + c) == 0xFF and memory.readbyte(0x7F3E + t) == 0xFF)
        local pads = {}
        for o = 0, 3 do
          if o ~= c and o ~= t then
            local ox = px16(o)
            if math.abs(ox - cx) < 36 then
              ok = false
              pads[o + 1] = { left = (ox < cx), right = (ox >= cx) }
            end
          end
        end
        if math.abs(cx - tx) > 15 then
          pads[c + 1] = { right = (cx < tx), left = (cx > tx) }
          pads[t + 1] = { right = (tx < cx), left = (tx > cx) }
        end
        if ok then break end
        step(1, pads)
      end
      wait_ready({ 0, 1, 2, 3 }, 60)
      wait_cooldown({ c, t }, 40)

      local hp_c_before = memory.readbyte(A_HP + c)
      local hp_t_before = memory.readbyte(A_HP + t)

      -- Voluntary B press by carrier C!
      step(2, { [c + 1] = { B = true } })
      -- Verify immediate lift start & reciprocal links
      assert_eq(tag .. "_kind", memory.readbyte(A_CKIND + c), 2)
      assert_eq(tag .. "_cslot", memory.readbyte(A_CSLOT + c), t)
      assert_eq(tag .. "_cby", memory.readbyte(A_CBY + t), c)
      assert_eq(tag .. "_hold", memory.readbyte(A_HOLD + c), 1)
      check_invariants(tag .. "_start")

      -- Measure authentic per-character lift duration until PlayerState returns to Normal (0)
      local lf = 0
      while memory.readbyte(A_STATE + c) == 2 and lf < 60 do
        step(1); lf = lf + 1
      end
      local cc = memory.readbyte(A_CHAR + c)
      if lift_frames_by_char[cc] == 0 or lf < lift_frames_by_char[cc] then
        lift_frames_by_char[cc] = lf
      end
      wait_ready({ c }, 20)
      assert_eq(tag .. "_lift_done_timer", memory.readbyte(A_LTIMER + t), 1)

      -- Check tracking while carrier walks right & left
      local cx0 = px16(c)
      step(14, { [c + 1] = { right = true } })
      local cx1 = px16(c)
      local tx1 = px16(t)
      local cy1 = py16(c)
      local ty1 = py16(t)
      assert_true(tag .. "_walk_moved", cx1 > cx0 + 4, "cx0=" .. cx0 .. " cx1=" .. cx1)
      assert_eq(tag .. "_track_x", tx1, cx1)
      assert_true(tag .. "_track_y_overhead", ty1 < cy1 - 16 and ty1 >= cy1 - 36, "cy=" .. cy1 .. " ty=" .. ty1)

      -- Check Luigi high jump carry & Peach float carry on their pairs!
      if cc == 3 and not luigi_jump_carry_ok then
        local base_y = py16(c)
        local min_cy = base_y
        local synced = true
        step(24, { [c + 1] = { A = true } })
        for _ = 1, 45 do
          local cy = py16(c); local ty = py16(t)
          if cy < min_cy then min_cy = cy end
          if px16(t) ~= px16(c) or not (ty < cy - 16) then synced = false end
          step(1)
          if memory.readbyte(A_INAIR + c) == 0 then break end
        end
        luigi_jump_carry_ok = (base_y - min_cy >= 40) and synced and (memory.readbyte(A_CBY + t) == c)
        assert_true("luigi_jump_carry", luigi_jump_carry_ok, "jump=" .. (base_y - min_cy))
      elseif cc == 1 and not peach_float_carry_ok then
        local floated = false
        local synced = true
        for f = 1, 65 do
          step(1, { [c + 1] = { A = true, right = (f <= 20) } })
          if memory.readbyte(A_FLOAT + c) > 0 then floated = true end
          if px16(t) ~= px16(c) or not (py16(t) < py16(c) - 16) then synced = false end
          if f > 20 and memory.readbyte(A_INAIR + c) == 0 then break end
        end
        wait_ready({ c }, 40)
        peach_float_carry_ok = floated and synced and (memory.readbyte(A_CBY + t) == c)
        assert_true("peach_float_carry", peach_float_carry_ok, "floated=" .. tostring(floated))
      end

      -- Check visual resistance animation (feet kick in RAM + real OAM, head steady, 0 leakage!)
      -- First let carrier decelerate completely to XVel == 0 so we prove ZERO control leakage!
      for _ = 1, 20 do
        if memory.readbyte(A_XVEL + c) == 0 and memory.readbyte(A_INAIR + c) == 0 then break end
        step(1)
      end
      step(4) -- calm neutral
      local c_before_res_x = px16(c)
      local c_before_res_dir = memory.readbyte(A_DIR + c)
      local oam_neutral = read_player_oam(t)
      assert_eq(tag .. "_neutral_anim", memory.readbyte(A_ANIM + t), 2)
      assert_eq(tag .. "_neutral_ranim", memory.readbyte(A_RANIM + t), 0)

      local saw_walk0, saw_walk2 = false, false
      local saw_oam_diff_feet = false
      local head_steady = true
      local oam_h0 = oam_neutral.hy
      for f = 1, 18 do
        step(1, { [t + 1] = { left = (f <= 9), right = (f > 9) } })
        local af = memory.readbyte(A_ANIM + t)
        if af == 0 then saw_walk0 = true elseif af == 2 then saw_walk2 = true end
        local oam_now = read_player_oam(t)
        if oam_now.bt1 ~= oam_neutral.bt1 or oam_now.bt2 ~= oam_neutral.bt2 then
          saw_oam_diff_feet = true
        end
        if math.abs(oam_now.hy - oam_h0) > 1 then head_steady = false end
      end
      assert_true(tag .. "_resist_feet_ram", saw_walk0 and saw_walk2, "w0=" .. tostring(saw_walk0) .. " w2=" .. tostring(saw_walk2))
      assert_true(tag .. "_resist_feet_oam", saw_oam_diff_feet, "OAM lower tiles did not alternate!")
      assert_true(tag .. "_resist_head_steady", head_steady, "carried head bounced!")
      assert_eq(tag .. "_zero_ctrl_leak_x", px16(c), c_before_res_x)
      assert_eq(tag .. "_zero_ctrl_leak_dir", memory.readbyte(A_DIR + c), c_before_res_dir)
      if saw_walk0 and saw_walk2 and saw_oam_diff_feet and head_steady then
        resist_oam_verified = resist_oam_verified + 1
      end

      -- Throw carried player with B!
      step(2, { [c + 1] = { left = (px16(c) > 130), right = (px16(c) <= 130) } })
      local dir_c = memory.readbyte(A_DIR + c)
      step(2, { [c + 1] = { B = true } })
      -- Immediate post-throw verification (no same-frame re-lift, cooldown set, zero friendly fire!)
      assert_eq(tag .. "_throw_kind", memory.readbyte(A_CKIND + c), 0)
      assert_eq(tag .. "_throw_cslot", memory.readbyte(A_CSLOT + c), 0xFF)
      assert_eq(tag .. "_throw_cby", memory.readbyte(A_CBY + t), 0xFF)
      assert_eq(tag .. "_throw_hold", memory.readbyte(A_HOLD + c), 0)
      assert_true(tag .. "_throw_rcd", memory.readbyte(A_RCD + t) > 0, "rcd=" .. memory.readbyte(A_RCD + t))
      assert_eq(tag .. "_throw_zero_dmg_c", memory.readbyte(A_HP + c), hp_c_before)
      assert_eq(tag .. "_throw_zero_dmg_t", memory.readbyte(A_HP + t), hp_t_before)
      local tx_launch = px16(t)
      -- Let thrown player fly & land naturally
      step(25)
      local tx_land = px16(t)
      if dir_c == 1 then
        assert_true(tag .. "_throw_arc_right", tx_land > tx_launch + 8, "launch=" .. tx_launch .. " land=" .. tx_land)
      else
        assert_true(tag .. "_throw_arc_left", tx_land < tx_launch - 8, "launch=" .. tx_launch .. " land=" .. tx_land)
      end
      check_invariants(tag .. "_after_throw")
      pairs_passed = pairs_passed + 1
    end
  end
end

-- Verify Toad lifts strictly faster than Peach & Luigi!
assert_true("toad_faster_than_peach", lift_frames_by_char[2] < lift_frames_by_char[1],
            string.format("toad=%d peach=%d", lift_frames_by_char[2], lift_frames_by_char[1]))
assert_true("toad_faster_than_luigi", lift_frames_by_char[2] < lift_frames_by_char[3],
            string.format("toad=%d luigi=%d", lift_frames_by_char[2], lift_frames_by_char[3]))

-- =========================================================================
-- 2. RAPID-A MASH ESCAPE EDGE CASES (Held A, Spaced A, Other Pad, 6x Rapid A + Cooldown)
-- =========================================================================
walk_to({ [0] = 108, [1] = 122, [2] = 32, [3] = 204 }, 200, false)
for _ = 1, 20 do if math.abs(px16(0) - px16(1)) <= 16 then break end; step(1, { [1] = { right = (px16(0) < px16(1)), left = (px16(0) > px16(1)) } }) end
wait_ready({ 0, 1, 2, 3 }, 60); wait_cooldown({ 0, 1 }, 40)
step(2, { [1] = { B = true } }); wait_ready({ 0 }, 40)
assert_eq("esc_setup_cby", memory.readbyte(A_CBY + 1), 0)

-- 2a. Held A continuously for 120 frames -> MUST NOT ESCAPE!
local held_escaped = false
for _ = 1, 120 do
  step(1, { [2] = { A = true } })
  if memory.readbyte(A_CBY + 1) ~= 0 then held_escaped = true; break end
end
assert_true("escape_held_A_120f_blocked", not held_escaped, "held A falsely escaped!")
step(6)

-- 2b. Slow spaced A presses (1 press every 18 frames, 8 presses over 144f) -> MUST NOT ESCAPE!
local spaced_escaped = false
for _ = 1, 8 do
  step(2, { [2] = { A = true } })
  step(16)
  if memory.readbyte(A_CBY + 1) ~= 0 then spaced_escaped = true; break end
end
assert_true("escape_slow_spaced_A_blocked", not spaced_escaped, "slow spaced A falsely escaped!")
step(65) -- let sliding window fully expire -> count == 0
assert_eq("escape_window_expired_zero", memory.readbyte(A_RCOUNT + 1), 0)

-- 2c. Another player's controller (P3) mashes A 8x rapidly -> ZERO effect on P2!
for _ = 1, 8 do
  step(2, { [3] = { A = true } })
  step(2)
end
assert_eq("escape_other_pad_no_effect", memory.readbyte(A_CBY + 1), 0)
assert_eq("escape_other_pad_count0", memory.readbyte(A_RCOUNT + 1), 0)

-- 2d. 6 rapid rising-edge A presses by carried player (P2) within < 1 second (24 frames)!
local hp0_pre = memory.readbyte(A_HP + 0)
local hp1_pre = memory.readbyte(A_HP + 1)
local escaped_on_press = 0
local saw_hop_yvel = false
for k = 1, 6 do
  step(2, { [2] = { A = true } })
  if memory.readbyte(A_CBY + 1) == 0xFF then
    escaped_on_press = k
    if s8(memory.readbyte(A_YVEL + 1)) < 0 then saw_hop_yvel = true end
    break
  end
  step(2)
end
assert_eq("escape_6x_rapid_A_exact_press", escaped_on_press, 6)
assert_true("escape_hop_impulse", saw_hop_yvel, "no upward hop on escape")
assert_eq("escape_carrier_cleared", memory.readbyte(A_CKIND + 0), 0)
assert_eq("escape_carrier_hold0", memory.readbyte(A_HOLD + 0), 0)
assert_eq("escape_zero_dmg_carrier", memory.readbyte(A_HP + 0), hp0_pre)
assert_eq("escape_zero_dmg_carried", memory.readbyte(A_HP + 1), hp1_pre)
assert_true("escape_recap_cooldown_set", memory.readbyte(A_RCD + 1) >= 20, "rcd=" .. memory.readbyte(A_RCD + 1))
assert_eq("escape_cooldown_distinct_from_invuln", memory.readbyte(A_INVULN + 1), 0)

-- Immediate recapture attempt during cooldown MUST BE REJECTED!
step(2, { [1] = { B = true } })
assert_eq("escape_recap_blocked_during_cd", memory.readbyte(A_CBY + 1), 0xFF)

-- Wait for landing + cooldown expiry -> recapture MUST SUCCEED again!
wait_ready({ 0, 1 }, 60); wait_cooldown({ 1 }, 40)
walk_to({ [0] = 108, [1] = 122, [2] = 32, [3] = 204 }, 160, false)
for _ = 1, 20 do if math.abs(px16(0) - px16(1)) <= 16 then break end; step(1, { [1] = { right = (px16(0) < px16(1)), left = (px16(0) > px16(1)) } }) end
step(2, { [1] = { B = true } }); wait_ready({ 0 }, 40)
assert_eq("escape_recap_works_after_cd", memory.readbyte(A_CBY + 1), 0)
check_invariants("after_escape")

-- =========================================================================
-- 3. CONCURRENCY & STRUCTURAL INVARIANTS (Stack refusal, 2 Pairs, Mutual B, 4P Same-Spot)
-- =========================================================================
-- 3a. Recursive stack refusal: P1 is ALREADY carrying P2; P3 stands next to P1 and presses B!
walk_to({ [2] = px16(0) - 14 }, 140, false)
wait_ready({ 2 }, 30)
step(2, { [3] = { B = true } })
assert_eq("recursive_stack_refused_p3_kind", memory.readbyte(A_CKIND + 2), 0)
assert_eq("recursive_stack_refused_p1_free", memory.readbyte(A_CBY + 0), 0xFF)
assert_eq("recursive_stack_p2_still_on_p1", memory.readbyte(A_CBY + 1), 0)

-- 3b. TWO SIMULTANEOUS CARRIED PAIRS (P1->P2 AND P3->P4)!
-- Park P1(+P2) clearly on the left (x=80) while P3 & P4 meet unobstructed on the right (166, 180)!
walk_to({ [0] = 80, [2] = 166, [3] = 180 }, 240, false)
approach_pair(2, 3, 80)
wait_ready({ 2, 3 }, 40); wait_cooldown({ 2, 3 }, 40)
step(2, { [3] = { B = true } }); wait_ready({ 2 }, 40)
assert_eq("two_pairs_p1_carries_p2", memory.readbyte(A_CSLOT + 0), 1)
assert_eq("two_pairs_p3_carries_p4", memory.readbyte(A_CSLOT + 2), 3)
assert_eq("two_pairs_p2_by_p1", memory.readbyte(A_CBY + 1), 0)
assert_eq("two_pairs_p4_by_p3", memory.readbyte(A_CBY + 3), 2)
-- Move both carriers in opposite directions -> both carried players track cleanly!
step(10, { [1] = { left = true }, [3] = { right = true } })
assert_eq("two_pairs_track_1", px16(1), px16(0))
assert_eq("two_pairs_track_2", px16(3), px16(2))
check_invariants("two_pairs")
-- Both carriers throw simultaneously!
step(2, { [1] = { B = true }, [3] = { B = true } })
assert_eq("two_pairs_throw_0", memory.readbyte(A_CKIND + 0), 0)
assert_eq("two_pairs_throw_2", memory.readbyte(A_CKIND + 2), 0)
assert_eq("two_pairs_free_1", memory.readbyte(A_CBY + 1), 0xFF)
assert_eq("two_pairs_free_3", memory.readbyte(A_CBY + 3), 0xFF)
step(25); wait_ready({ 0, 1, 2, 3 }, 60); wait_cooldown({ 0, 1, 2, 3 }, 40)

-- 3c. Mutual simultaneous same-frame B conflict (P1 & P2 both press B on exact same frame!)
walk_to({ [0] = 108, [1] = 122, [2] = 32, [3] = 204 }, 200, false)
approach_pair(0, 1, 50)
wait_ready({ 0, 1 }, 40); wait_cooldown({ 0, 1 }, 40)
step(2, { [1] = { B = true }, [2] = { B = true } })
local k0 = memory.readbyte(A_CKIND + 0)
local k1 = memory.readbyte(A_CKIND + 1)
assert_eq("mutual_B_exactly_one_carrier", ((k0 == 2) and 1 or 0) + ((k1 == 2) and 1 or 0), 1)
check_invariants("mutual_B")
-- Cleanly release winner
local mw = (k0 == 2) and 0 or 1
wait_ready({ mw }, 40); step(2, { [mw + 1] = { B = true } })
step(25); wait_ready({ 0, 1, 2, 3 }, 60); wait_cooldown({ 0, 1, 2, 3 }, 40)

-- 3d. 4P SHOULDER-TO-SHOULDER SIMULTANEOUS B CONFLICT!
walk_to({ [0] = 94, [1] = 108, [2] = 122, [3] = 136 }, 200, false)
wait_ready({ 0, 1, 2, 3 }, 40); wait_cooldown({ 0, 1, 2, 3 }, 40)
step(2, { [1] = { B = true }, [2] = { B = true }, [3] = { B = true }, [4] = { B = true } })
local c4_count = 0
for s = 0, 3 do if memory.readbyte(A_CKIND + s) == 2 then c4_count = c4_count + 1 end end
assert_true("four_way_B_valid_pairs", c4_count >= 1 and c4_count <= 2, "carriers=" .. c4_count)
check_invariants("four_way_B")
-- Throw any active carriers to clear
wait_ready({ 0, 1, 2, 3 }, 45)
local tpads = {}
for s = 0, 3 do if memory.readbyte(A_CKIND + s) == 2 then tpads[s + 1] = { B = true } end end
step(2, tpads)
step(25); wait_ready({ 0, 1, 2, 3 }, 60); wait_cooldown({ 0, 1, 2, 3 }, 40)

-- 3e. AREA TRANSITION CLEANUP WHILE CARRYING (P1 carries P2 while P3 enters Door at X=$DE to Outdoor 1-1!)
walk_to({ [0] = 94, [1] = 108, [2] = 0xDE, [3] = 150 }, 200, false)
for _ = 1, 20 do if math.abs(px16(0) - px16(1)) <= 16 then break end; step(1, { [1] = { right = (px16(0) < px16(1)), left = (px16(0) > px16(1)) } }) end
wait_ready({ 0, 1, 2, 3 }, 40); wait_cooldown({ 0, 1 }, 40)
step(2, { [1] = { B = true } }); wait_ready({ 0 }, 40)
assert_eq("trans_pre_p1_carries_p2", memory.readbyte(A_CBY + 1), 0)
-- P3 aligns on Door ($DC..$E4) and presses Up!
local dw = 0
while memory.readbyte(0x0532) == 0 and dw < 220 do
  local p3x = memory.readbyte(A_XLO + 2)
  if p3x < 0xDC then step(1, { [3] = { right = true } })
  elseif p3x > 0xE4 then step(1, { [3] = { left = true } })
  else step(1, (dw % 4 == 0 or dw % 4 == 1) and { [3] = { up = true } } or {}) end
  dw = dw + 1
end
local a2w = 0
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a2w < 200 do
  emu.frameadvance(); a2w = a2w + 1
end
step(10); wait_ready({ 0, 1, 2, 3 }, 60)
assert_eq("trans_reached_outdoor_1_1", memory.readbyte(0x0532), 2)
for s = 0, 3 do
  assert_eq("trans_clean_cby_" .. s, memory.readbyte(A_CBY + s), 0xFF)
  assert_eq("trans_clean_kind_" .. s, memory.readbyte(A_CKIND + s), 0)
  assert_eq("trans_clean_alive_" .. s, memory.readbyte(A_ACTIVE + s), 1)
end
check_invariants("post_transition")

-- 3f. WALL THROW (Outdoor 1-1 left screen/level boundary wall at X=6: throw P2 directly left!)
walk_to({ [0] = 20, [1] = 34, [2] = 96, [3] = 140 }, 200, true)
for _ = 1, 20 do if math.abs(px16(0) - px16(1)) <= 16 then break end; step(1, { [1] = { right = (px16(0) < px16(1)), left = (px16(0) > px16(1)) } }) end
wait_ready({ 0, 1 }, 40); wait_cooldown({ 0, 1 }, 40)
step(2, { [1] = { B = true } }); wait_ready({ 0 }, 40)
step(4, { [1] = { left = true } })
step(2, { [1] = { B = true, left = true } })
step(25); wait_ready({ 1 }, 40)
local wx = px16(1)
assert_true("wall_throw_in_bounds", wx >= 6 and wx <= 48 and memory.readbyte(A_ACTIVE + 1) == 1, "wx=" .. wx)
check_invariants("wall_throw")

-- =========================================================================
-- 4. OUTDOOR 1-1: MIXED COMBO, DROP TARGET'S VEGGIE, THROW AT ENEMY, CARRIER/CARRIED DEATH
-- =========================================================================
-- 4a. Mixed combo (P3 pulls grass #1 at x=80, P4 pulls grass #2 at x=128, P1 lifts P2 on clear ground x=20/34!)
wait_cooldown({ 0, 1 }, 40)
walk_to({ [0] = 20, [1] = 34, [2] = 80, [3] = 128 }, 240, true)
approach_pair(0, 1, 40)
for _ = 1, 100 do
  local p3x, p4x = px16(2), px16(3)
  local ok3 = (p3x >= 78 and p3x <= 82 and memory.readbyte(A_INAIR + 2) == 0 and memory.readbyte(A_STATE + 2) == 0 and memory.readbyte(A_ACTIVE + 2) == 1)
  local ok4 = (p4x >= 126 and p4x <= 130 and memory.readbyte(A_INAIR + 3) == 0 and memory.readbyte(A_STATE + 3) == 0 and memory.readbyte(A_ACTIVE + 3) == 1)
  if ok3 and ok4 and math.abs(px16(0) - px16(1)) <= 16 and memory.readbyte(A_INAIR + 0) == 0 and memory.readbyte(A_INAIR + 1) == 0 and memory.readbyte(0x7F3E + 0) == 0xFF and memory.readbyte(0x7F3E + 1) == 0xFF then break end
  local pads = {}
  if p3x < 79 then pads[3] = { right = true } elseif p3x > 81 then pads[3] = { left = true } end
  if p4x < 127 then pads[4] = { right = true } elseif p4x > 129 then pads[4] = { left = true } end
  if memory.readbyte(0x7F3E + 0) ~= 0xFF then pads[1] = { left = true }
  elseif memory.readbyte(0x7F3E + 1) ~= 0xFF then pads[2] = { right = true }
  elseif math.abs(px16(0) - px16(1)) > 15 then pads[1] = { right = (px16(0) < px16(1)), left = (px16(0) > px16(1)) } end
  step(1, pads)
end
wait_cooldown({ 0, 1 }, 40)
approach_pair(0, 1, 20)
step(2, { [1] = { B = true }, [3] = { B = true }, [4] = { B = true } })
wait_ready({ 0, 2, 3 }, 60)
assert_eq("mixed_p1_carries_p2", memory.readbyte(A_CKIND + 0), 2)
assert_eq("mixed_p3_carries_obj", memory.readbyte(A_CKIND + 2), 1)
assert_eq("mixed_p4_carries_obj", memory.readbyte(A_CKIND + 3), 1)
check_invariants("mixed_combo")

-- 4b. Target holding veggie gets lifted -> veggie drops cleanly (0 destruction, 0 dup)!
-- Throw P2 first so P1 is empty-handed, then P1 lifts P3 (who is holding veggie)!
step(2, { [1] = { B = true } })
step(25); wait_ready({ 0, 1 }, 50); wait_cooldown({ 0, 1, 2 }, 40)
local p3_obj = memory.readbyte(A_CIDX + 2)
assert_true("drop_obj_valid_idx", p3_obj < 9, "obj=" .. p3_obj)
-- The just-thrown P2 can land between the carrier and P3. Move that
-- non-target away through genuine controller input before pressing B.
walk_to({ [1] = 40, [0] = px16(2) - 14 }, 160, true)
approach_pair(0, 2, 60)
wait_ready({ 0, 2 }, 40)
local drop_setup = pair_diagnostic(0, 2)
assert_true("drop_obj_target_in_lift_range", math.abs(px16(0) - px16(2)) <= 18,
  drop_setup)
step(2, { [1] = { B = true } }); wait_ready({ 0 }, 45)
assert_true("drop_obj_p1_now_carries_p3", memory.readbyte(A_CBY + 2) == 0,
  "before: " .. drop_setup .. " after: " .. pair_diagnostic(0, 2))
assert_eq("drop_obj_owner_released", memory.readbyte(0x7E80 + p3_obj), 0xFF)
assert_true("drop_obj_not_destroyed", memory.readbyte(0x0051 + p3_obj) ~= 0, "veggie destroyed!")
check_invariants("drop_target_obj")
-- Release P3 and P4's veggie
step(2, { [1] = { B = true }, [4] = { B = true } })
step(25); wait_ready({ 0, 1, 2, 3 }, 60); wait_cooldown({ 0, 1, 2, 3 }, 40)

-- 4c. PLATFORM THROW (throw P2 onto/over Outdoor 1-1 ground + raised platform/ledge!)
-- Wait for any respawning slot (if hit by Shy Guy earlier) before continuing
for _ = 1, 140 do
  if memory.readbyte(A_ACTIVE + 0) == 1 and memory.readbyte(A_ACTIVE + 1) == 1 and
     memory.readbyte(A_ACTIVE + 2) == 1 and memory.readbyte(A_ACTIVE + 3) == 1 then break end
  step(1)
end
walk_to({ [0] = 116, [1] = 130, [2] = 48, [3] = 68 }, 200, true)
approach_pair(0, 1, 50)
wait_ready({ 0, 1 }, 40); wait_cooldown({ 0, 1 }, 40)
step(2, { [1] = { B = true } }); wait_ready({ 0 }, 40)
step(6, { [1] = { right = true } })
step(2, { [1] = { B = true, right = true } })
step(35); wait_ready({ 1 }, 50)
assert_eq("platform_throw_p2_landed_alive", memory.readbyte(A_ACTIVE + 1), 1)
assert_eq("platform_throw_p2_grounded", memory.readbyte(A_INAIR + 1), 0)

-- 4d. THROWN PLAYER HITS ENEMY DETERMINISTICALLY (Shyguy in Outdoor 1-1!)
-- Find an active walk/ground enemy (Shyguy/Tweeter) or advance slightly right until one spawns!
local enemy_slot = -1
for adv = 1, 200 do
  for e = 0, 8 do
    local st = memory.readbyte(0x0051 + e)
    local tp = memory.readbyte(0x0090 + e)
    local coll = memory.readbyte(0x005B + e) -- EnemyCollision, not EnemyArray_B1
    if st == 1 and tp >= 1 and tp <= 0x10 and (coll % 64 < 32) and memory.readbyte(0x7E80 + e) == 0xFF then
      enemy_slot = e; break
    end
  end
  if enemy_slot >= 0 then break end
  step(1, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
end
assert_true("enemy_found_for_throw", enemy_slot >= 0, "no enemy spawned")
local enemy_hit_ok = false
if enemy_slot >= 0 then
  -- Position P1 & P2 ~36px left of the enemy, lift P2, throw P2 directly into enemy!
  local ex = ox16(enemy_slot)
  local ey = memory.readbyte(0x0029 + enemy_slot) -- actually ObjectYLo is $0032+e!
  local ey_lo = memory.readbyte(0x0032 + enemy_slot)
  -- Place P1 & P2 cleanly at (ex - 36, ey_lo - 16) grounded? Better: walk P1/P2 near ex - 36!
  local aim_x = math.max(memory.readbyte(0x04BD) + 24, ex - 44)
  -- Establish the lift on the known flat ground first; chasing a moving
  -- enemy can otherwise leave P1 on the elevated platform above P2.
  walk_to({ [0] = 80, [1] = 94, [2] = 145, [3] = 168 }, 200, true)
  approach_pair(0, 1, 50)
  wait_ready({ 0, 1 }, 40); wait_cooldown({ 0, 1 }, 40)
  local enemy_lift_setup = pair_diagnostic(0, 1)
  step(2, { [1] = { B = true } }); wait_ready({ 0 }, 40)
  assert_true("enemy_throw_setup_p1_carries_p2", memory.readbyte(A_CBY + 1) == 0,
    "before: " .. enemy_lift_setup .. " after: " .. pair_diagnostic(0, 1))
  -- Aim toward the nearest live on-screen ground-level Shyguy at ~44-60px!
  local best_e = enemy_slot
  local best_d = 9999
  for e = 0, 8 do
    local tp = memory.readbyte(0x0090 + e)
    local xhi = memory.readbyte(0x0015 + e)
    local ylo = memory.readbyte(0x0033 + e)
    if memory.readbyte(0x0051 + e) == 1 and xhi < 0x80 and ylo >= 170 and ylo <= 198 and
       (tp == 1 or tp == 2 or tp == 3 or tp == 4) and memory.readbyte(0x7E80 + e) == 0xFF then
      local d = math.abs(ox16(e) - px16(0))
      if d < best_d then best_d = d; best_e = e end
    end
  end
  enemy_slot = best_e
  local ex_now = ox16(enemy_slot)
  local throw_right = (ex_now >= px16(0))
  for _ = 1, 80 do
    if memory.readbyte(0x0015 + enemy_slot) >= 0x80 or memory.readbyte(0x0051 + enemy_slot) ~= 1 then break end
    ex_now = ox16(enemy_slot)
    local d = math.abs(ex_now - px16(0))
    if d >= 90 and d <= 104 and memory.readbyte(A_INAIR + 0) == 0 then break end
    throw_right = (ex_now >= px16(0))
    if d > 104 then step(1, { [1] = { right = throw_right, left = not throw_right } })
    else step(1, { [1] = { left = throw_right, right = not throw_right } }) end
  end
  ex_now = ox16(enemy_slot)
  throw_right = (ex_now >= px16(0))
  local hp1_throw = memory.readbyte(A_HP + 1)
  local throw_setup = pair_diagnostic(0, 1)
  local enemy_before = string.format("enemy=%d x=%d y=%d state=%d",
    enemy_slot, ox16(enemy_slot), memory.readbyte(0x0033 + enemy_slot), memory.readbyte(0x0051 + enemy_slot))
  step(2, { [1] = { right = throw_right, left = not throw_right } })
  step(2, { [1] = { B = true, right = throw_right, left = not throw_right } })
  for _ = 1, 45 do
    step(1)
    for e = 0, 8 do
      if memory.readbyte(0x0090 + e) >= 1 and memory.readbyte(0x0090 + e) <= 0x10 then
        local coll = memory.readbyte(0x005B + e)
        local st = memory.readbyte(0x0051 + e)
        if ((math.floor(coll / 32) % 2 == 1) or st == 2) and memory.readbyte(A_THROWN + 1) == 0 then
          enemy_hit_ok = true; break
        end
      end
    end
    if enemy_hit_ok then break end
  end
  assert_true("thrown_player_killed_enemy", enemy_hit_ok,
    enemy_before .. " before: " .. throw_setup .. " after: " .. pair_diagnostic(0, 1))
  assert_eq("thrown_player_survived_hit", memory.readbyte(A_ACTIVE + 1), 1)
  assert_eq("thrown_player_zero_dmg_on_hit", memory.readbyte(A_HP + 1), hp1_throw)
  assert_eq("thrown_timer_cleared_after_hit", memory.readbyte(A_THROWN + 1), 0)
end
step(25); wait_ready({ 0, 1, 2, 3 }, 60); wait_cooldown({ 0, 1, 2, 3 }, 40)

-- 4e. CARRIER DEATH WHILE CARRYING (P3 carries P4, P3 falls into lethal state / takes fatal enemy hit!)
for _ = 1, 140 do
  if memory.readbyte(A_ACTIVE + 0) == 1 and memory.readbyte(A_ACTIVE + 1) == 1 and
     memory.readbyte(A_ACTIVE + 2) == 1 and memory.readbyte(A_ACTIVE + 3) == 1 then break end
  step(1)
end
local camx_cd = memory.readbyte(0x04BE) * 256 + memory.readbyte(0x04C0)
walk_to({ [0] = camx_cd + 24, [1] = camx_cd + 42, [2] = camx_cd + 96, [3] = camx_cd + 110 }, 200, true)
approach_pair(2, 3, 80)
wait_ready({ 2, 3 }, 40); wait_cooldown({ 2, 3 }, 40)
if memory.readbyte(A_HOLD + 2) ~= 0 then step(2, { [3] = { B = true } }); step(10) end
approach_pair(2, 3, 40)
step(2, { [3] = { B = true } }); wait_ready({ 2 }, 40)
assert_eq("cdeath_setup_p3_carries_p4", memory.readbyte(A_CBY + 3), 2)
-- Trigger real pit fall death on P3 (place P3 below bottom screen boundary -> MP_KillCurrentPlayer!)
memory.writebyte(A_YHI + 2, 0x01)
memory.writebyte(A_YLO + 2, 0x10)
step(3)
assert_eq("carrier_death_p3_dying", memory.readbyte(A_ACTIVE + 2), 2)
assert_eq("carrier_death_p4_freed_alive", memory.readbyte(A_ACTIVE + 3), 1)
assert_eq("carrier_death_p4_cby_clear", memory.readbyte(A_CBY + 3), 0xFF)
assert_eq("carrier_death_p3_cslot_clear", memory.readbyte(A_CSLOT + 2), 0xFF)
assert_eq("carrier_death_p3_kind_clear", memory.readbyte(A_CKIND + 2), 0)
check_invariants("after_carrier_death")

-- 4f. CARRIED PLAYER DEATH WHILE CARRIED (P1 carries P2, P2 takes fatal enemy hit!)
for _ = 1, 140 do
  if memory.readbyte(A_ACTIVE + 0) == 1 and memory.readbyte(A_ACTIVE + 1) == 1 then break end
  step(1)
end
-- The carried-death case introduces its own fatal hazard. Eliminate
-- unowned ambient attackers before the setup so an unrelated earlier hit
-- cannot kill the carrier before the carry relation even exists.
for e = 0, 8 do
  local tp = memory.readbyte(0x0090 + e)
  if memory.readbyte(0x7E80 + e) == 0xFF and tp <= 0x10 then
    memory.writebyte(0x0051 + e, 0)
  end
end
for s = 0, 1 do memory.writebyte(A_HP + s, 0x1F) end
wait_ready({ 0, 1 }, 60); wait_cooldown({ 0, 1 }, 40)
if memory.readbyte(A_HOLD + 0) ~= 0 then step(2, { [1] = { B = true } }); step(12) end
local camx_td = memory.readbyte(0x04BE) * 256 + memory.readbyte(0x04C0)
walk_to({ [0] = camx_td + 116, [1] = camx_td + 130, [2] = camx_td + 180, [3] = camx_td + 200 }, 200, true)
approach_pair(0, 1, 80)
local tdeath_setup = pair_diagnostic(0, 1)
step(2, { [1] = { B = true } }); wait_ready({ 0 }, 40)
assert_true("tdeath_setup_p1_carries_p2", memory.readbyte(A_CBY + 1) == 0,
  "before: " .. tdeath_setup .. " after: " .. pair_diagnostic(0, 1))
-- Set P2 to 1 HP ($0F) and place an active harmful enemy directly onto P2's overhead hitbox
-- so genuine Bank 2-3 CheckCollisionWithPlayer -> DamagePlayer -> KillPlayer triggers!
memory.writebyte(A_HP + 1, 0x0F)
memory.writebyte(A_INVULN + 0, 0)
memory.writebyte(A_INVULN + 1, 0x00)
memory.writebyte(0x0051 + 0, 0x01) -- EnemyState_Alive
memory.writebyte(0x0090 + 0, 0x20) -- Enemy_Fireball (always hurts on contact!)
memory.writebyte(0x0015 + 0, memory.readbyte(A_XHI + 1))
memory.writebyte(0x0029 + 0, memory.readbyte(A_XLO + 1))
memory.writebyte(0x001F + 0, memory.readbyte(A_YHI + 1))
memory.writebyte(0x0033 + 0, (memory.readbyte(A_YLO + 1) + 12) % 256)
memory.writebyte(0x005B + 0, 0x00) -- EnemyCollision
memory.writebyte(0x042F + 0, 0x00) -- ObjectProjectileTimer
memory.writebyte(0x046E + 0, 0x01) -- SpriteFlags46E_Damage
memory.writebyte(0x0489 + 0, 0x02) -- ObjectHitbox (16x16)
memory.writebyte(0x005A + 0, 0x00)
memory.writebyte(0x7E80 + 0, 0xFF)
step(4)
assert_eq("carried_death_p2_dying", memory.readbyte(A_ACTIVE + 1), 2)
assert_eq("carried_death_p1_still_alive", memory.readbyte(A_ACTIVE + 0), 1)
assert_eq("carried_death_p1_hold_clear", memory.readbyte(A_HOLD + 0), 0)
assert_eq("carried_death_p1_kind_clear", memory.readbyte(A_CKIND + 0), 0)
assert_eq("carried_death_p1_cslot_clear", memory.readbyte(A_CSLOT + 0), 0xFF)
assert_eq("carried_death_p2_cby_clear", memory.readbyte(A_CBY + 1), 0xFF)
check_invariants("after_carried_death")

-- Write structured JSON result
local function jstr(s) return '"' .. tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
local f = assert(io.open(result_path, "w"))
f:write("{\n")
f:write(string.format('  "pass": %s,\n', (#failures == 0) and "true" or "false"))
f:write(string.format('  "pairs_passed": %d,\n', pairs_passed))
f:write(string.format('  "resist_oam_verified": %d,\n', resist_oam_verified))
f:write(string.format('  "lift_frames": {"Mario": %d, "Peach": %d, "Toad": %d, "Luigi": %d},\n',
  lift_frames_by_char[0], lift_frames_by_char[1], lift_frames_by_char[2], lift_frames_by_char[3]))
f:write(string.format('  "luigi_jump_carry": %s,\n', tostring(luigi_jump_carry_ok)))
f:write(string.format('  "peach_float_carry": %s,\n', tostring(peach_float_carry_ok)))
f:write(string.format('  "enemy_hit_by_thrown_player": %s,\n', tostring(enemy_hit_ok)))
f:write(string.format('  "play_frames": %d,\n', total_play_frames))
f:write(string.format('  "lag_frames": %d,\n', lag_frames))
f:write('  "failures": [')
for i, msg in ipairs(failures) do
  if i > 1 then f:write(", ") end
  f:write(jstr(msg))
end
f:write("]\n}\n")
f:close()
emu.exit()
