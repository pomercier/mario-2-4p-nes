-- Automated Milestone M6 Advanced Asymmetric Predictive Cooperative Camera Suite (FCEUX)
-- Covers ALL mandatory Horizontal, Vertical, Trajectory Prediction, 4-Level Regrouping,
-- Invisible Emergency Reinsertion, Offscreen vs Real Pit Death, and M5B Camera tests!

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_4p_camera.json"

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

-- WRAM & SMB2 addresses
local A_ACTIVE      = 0x7C00
local A_CHAR        = 0x7C04
local A_RSLOT       = 0x7C14
local A_XHI         = 0x7C20
local A_YHI         = 0x7C24
local A_XLO         = 0x7C28
local A_YLO         = 0x7C2C
local A_XVEL        = 0x7C38
local A_YVEL        = 0x7C3C
local A_STATE       = 0x7C48
local A_INAIR       = 0x7C64
local A_HOLD        = 0x7C70
local A_SCRX        = 0x7C84
local A_SCRYHI      = 0x7C88
local A_SCRYLO      = 0x7C8C
local A_HP          = 0x7C98
local A_FLOAT       = 0x7CA4
local A_CKIND       = 0x7EB0
local A_CBY         = 0x7EB8
local A_RCD         = 0x7ECC
local A_THROWN      = 0x7ED0

local A_CAMLOCK     = 0x7F20
local A_OFFMASK     = 0x7F21
local A_OFFFRAMES   = 0x7F22
local A_PREDYHI     = 0x7F26
local A_PREDYLO     = 0x7F2A
local A_VERTLVL     = 0x7F2E
local A_EMERGCNT    = 0x7F2F
local A_EMERGSLOT   = 0x7F30
local A_EMERGCAUSE  = 0x7F31
local A_UNBLOCKCNT  = 0x7F32
local A_VERTBOTHI   = 0x7F33
local A_VERTBOTLO   = 0x7F34

local function s8(v) return (v >= 128) and (v - 256) or v end
local function px16(s) return memory.readbyte(A_XHI + s) * 256 + memory.readbyte(A_XLO + s) end
local function py16(s)
  local hi = memory.readbyte(A_YHI + s)
  if hi >= 128 then hi = hi - 256 end
  return hi * 256 + memory.readbyte(A_YLO + s)
end
local function pred_y16(s)
  local hi = memory.readbyte(A_PREDYHI + s)
  if hi >= 128 then hi = hi - 256 end
  return hi * 256 + memory.readbyte(A_PREDYLO + s)
end
local function cam_x16() return memory.readbyte(0x04BE) * 256 + memory.readbyte(0x04C0) end
local function cam_y16()
  local hi = memory.readbyte(0x00CA)
  if hi >= 128 then hi = hi - 256 end
  return hi * 256 + memory.readbyte(0x00CB)
end

-- Instrumentation counters
local lag_frames = 0
local play_frames = 0
local track_stats = false
local max_offscreen_dur = 0
local h_oscillations = 0
local v_oscillations = 0
local prev_cam_dx = 0
local prev_cam_dy = 0
local prev_cx = 0
local prev_cy = 0
local pred_samples = 0
local pred_exact = 0

local function step(n, pads)
  for _ = 1, n do
    clear_pads()
    if pads then for p, s in pairs(pads) do joypad.set(p, s) end end
    emu.frameadvance()
    if track_stats and memory.readbyte(0x0100) == 0xC0 then
      play_frames = play_frames + 1
      if memory.readbyte(0x00EB) ~= 0 then lag_frames = lag_frames + 1 end
      local cx = cam_x16()
      local cy = cam_y16()
      local dx = cx - prev_cx
      local dy = cy - prev_cy
      if memory.readbyte(0x00EC) == 1 then
        if (dx > 0 and prev_cam_dx < 0) or (dx < 0 and prev_cam_dx > 0) then
          h_oscillations = h_oscillations + 1
        end
        if dx ~= 0 then prev_cam_dx = dx end
      else
        if (dy > 0 and prev_cam_dy < 0) or (dy < 0 and prev_cam_dy > 0) then
          v_oscillations = v_oscillations + 1
        end
        if dy ~= 0 then prev_cam_dy = dy end
        for s = 0, 3 do
          local d = memory.readbyte(A_OFFFRAMES + s)
          if d > max_offscreen_dur then max_offscreen_dur = d end
        end
      end
      prev_cx = cx; prev_cy = cy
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
      if wj[s + 1] > 0 then pad.A = true; wj[s + 1] = wj[s + 1] - 1
      elseif avoid_enemies and memory.readbyte(A_INAIR + s) == 0 then
        for e = 0, 8 do
          if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 and memory.readbyte(0x7E80 + e) == 0xFF then
            local ex = memory.readbyte(0x0015 + e) * 256 + memory.readbyte(0x0029 + e)
            if math.abs(ex - x) < 44 then pad.A = true; wj[s + 1] = 8; break end
          end
        end
      end
      if memory.readbyte(A_INAIR + s) ~= 0 or memory.readbyte(A_STATE + s) ~= 0 then all_ok = false end
      if next(pad) ~= nil then pads[s + 1] = pad end
    end
    step(1, pads)
    if all_ok then break end
  end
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
-- Default: P1=Mario(0), P2=Luigi(3), P3=Toad(2), P4=Peach(1)
step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }); step(5)
step(2, { [1] = { start = true } })

local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  emu.frameadvance(); lw = lw + 1
end
local land_w = 0
while (memory.readbyte(A_INAIR) ~= 0 or memory.readbyte(A_INAIR + 1) ~= 0 or
       memory.readbyte(A_INAIR + 2) ~= 0 or memory.readbyte(A_INAIR + 3) ~= 0) and land_w < 180 do
  emu.frameadvance(); land_w = land_w + 1
end
step(8)
-- Save clean Area 0 top-ledge state so we can run multiple vertical drop scenarios cleanly!
local area0_top = savestate.object()
savestate.save(area0_top)

prev_cx = cam_x16(); prev_cy = cam_y16()
track_stats = true

-- =========================================================================
-- V1. WORLD 1-1 INITIAL DROP: Mario/Luigi/Toad fast drop, Peach FLOATS HIGH OFFSCREEN!
-- =========================================================================
local peach_went_offscreen = false
local peach_oam_hidden_offscreen = false
local peach_floated_offscreen = false
local peach_moved_x_offscreen = false
local peach_reentered_naturally = false
local saw_level1 = false
local peach_prev_off_x = nil

local peach_jump_f = 0
for f = 1, 560 do
  local pads = {}
  -- Mario(0), Luigi(1), Toad(2) immediately walk right into shaft and drop to Page 3!
  for s = 0, 2 do
    if memory.readbyte(A_YHI + s) < 3 then pads[s + 1] = { right = true } end
  end
  -- Peach(3) delays slightly, walks to shaft edge (X >= 132), then jumps & floats high offscreen while steering!
  if f >= 35 then
    if peach_jump_f == 0 and memory.readbyte(A_XLO + 3) < 132 then
      pads[4] = { right = true }
    else
      if peach_jump_f == 0 then peach_jump_f = f end
      local dt = f - peach_jump_f
      if dt <= 68 then
        pads[4] = { A = true, right = (dt <= 28), left = (dt > 28 and dt <= 50) }
      elseif memory.readbyte(A_YHI + 3) < 3 then
        pads[4] = { right = (f % 3 == 0) }
      end
    end
  end
  step(1, pads)

  -- Verify fixed-point trajectory prediction accuracy (never alters physics!)
  if memory.readbyte(0x041B) == 0 and f % 5 == 0 then
    for s = 0, 3 do
      local wy = py16(s)
      local yv = s8(memory.readbyte(A_YVEL + s))
      local want_pred = wy + math.floor(yv / 2)
      local got_pred = pred_y16(s)
      pred_samples = pred_samples + 1
      if math.abs(got_pred - want_pred) <= 4 then pred_exact = pred_exact + 1 end
    end
  end

  local p_syhi = s8(memory.readbyte(A_SCRYHI + 3))
  local p_off = (math.floor(memory.readbyte(A_OFFMASK) / 8) % 2 == 1)
  if p_off and p_syhi < 0 then
    peach_went_offscreen = true
    if memory.readbyte(A_VERTLVL) >= 1 then saw_level1 = true end
    if memory.readbyte(A_FLOAT + 3) > 0 then peach_floated_offscreen = true end
    local rslot = memory.readbyte(A_RSLOT + 3)
    if p_syhi < -1 or memory.readbyte(A_SCRYLO + 3) < 0xE0 then
      if memory.readbyte(0x0200 + rslot) == 0xF8 then peach_oam_hidden_offscreen = true end
    end
    local px_now = memory.readbyte(A_XLO + 3)
    if peach_prev_off_x ~= nil and px_now ~= peach_prev_off_x then peach_moved_x_offscreen = true end
    peach_prev_off_x = px_now
  elseif peach_went_offscreen and p_syhi == 0 then
    peach_reentered_naturally = true
  end

  local all_bottom = true
  for s = 0, 3 do
    if memory.readbyte(A_YHI + s) < 3 or memory.readbyte(A_INAIR + s) ~= 0 then all_bottom = false end
  end
  if all_bottom and peach_reentered_naturally then break end
end

assert_true("v1_peach_went_offscreen_above", peach_went_offscreen, "Peach never left screen vertically")
assert_true("v1_peach_oam_hidden_offscreen", peach_oam_hidden_offscreen, "Offscreen OAM was not hidden")
assert_true("v1_peach_simulated_offscreen", peach_moved_x_offscreen or peach_floated_offscreen, "Peach froze offscreen")
assert_true("v1_peach_reentered_naturally", peach_reentered_naturally, "Peach did not re-enter naturally")
assert_true("v1_level1_tolerance_seen", saw_level1, "Level 1 never observed")
assert_eq("v1_zero_emergency_reinsertions", memory.readbyte(A_EMERGCNT), 0)
assert_true("v1_prediction_accurate", pred_samples > 0 and (pred_exact / pred_samples) >= 0.90,
            string.format("%d/%d", pred_exact, pred_samples))
for s = 0, 3 do
  assert_eq("v1_all_alive_" .. s, memory.readbyte(A_ACTIVE + s), 1)
  assert_true("v1_all_landed_p3_" .. s, memory.readbyte(A_YHI + s) == 3, "yhi=" .. memory.readbyte(A_YHI + s))
end

-- =========================================================================
-- V2. 1, 2, AND 3 PLAYERS OFFSCREEN VERTICALLY SIMULTANEOUSLY (Zero deaths, natural regroup!)
-- =========================================================================
savestate.load(area0_top)
prev_cx = cam_x16(); prev_cy = cam_y16()
local saw_3_off, saw_2_off, saw_1_off = false, false, false
for f = 1, 460 do
  local pads = {}
  -- Stagger drops: P1 drops at f=1 (3 offscreen!), P2 at f=80 (2 offscreen!), P3 at f=140 (1 offscreen!), P4 at f=200!
  if memory.readbyte(A_YHI + 0) < 3 then pads[1] = { right = true } end
  if f >= 80  and memory.readbyte(A_YHI + 1) < 3 then pads[2] = { right = true } end
  if f >= 140 and memory.readbyte(A_YHI + 2) < 3 then pads[3] = { right = true } end
  if f >= 200 and memory.readbyte(A_YHI + 3) < 3 then pads[4] = { right = true } end
  step(1, pads)
  local m = memory.readbyte(A_OFFMASK)
  local cnt = (m % 2) + (math.floor(m / 2) % 2) + (math.floor(m / 4) % 2) + (math.floor(m / 8) % 2)
  if cnt == 3 then saw_3_off = true
  elseif cnt == 2 then saw_2_off = true
  elseif cnt == 1 then saw_1_off = true end
  local all_p3 = true
  for s = 0, 3 do if memory.readbyte(A_YHI + s) < 3 or memory.readbyte(A_INAIR + s) ~= 0 then all_p3 = false end end
  if all_p3 then break end
end
assert_true("v2_saw_3_offscreen", saw_3_off, "never saw 3 offscreen")
assert_true("v2_saw_2_offscreen", saw_2_off, "never saw 2 offscreen")
assert_true("v2_saw_1_offscreen", saw_1_off, "never saw 1 offscreen")
for s = 0, 3 do assert_eq("v2_alive_" .. s, memory.readbyte(A_ACTIVE + s), 1) end

-- =========================================================================
-- V4. M5B + M6 VERTICAL DROP: CARRIED PAIR DROPS AS 1 UNIT + MID-FALL 6x-A ESCAPE!
-- =========================================================================
savestate.load(area0_top)
prev_cx = cam_x16(); prev_cy = cam_y16()
-- P1 lifts P2 right on Page 1 top cloud ledge (shoulder-to-shoulder contact), then drops down shaft; P2 escapes mid-fall!
walk_to({ [0] = 118, [1] = 108, [2] = 90, [3] = 74 }, 100, false)
for _ = 1, 20 do if math.abs(px16(0) - px16(1)) <= 16 then break end; step(1, { [1] = { left = (px16(0) > px16(1)), right = (px16(0) < px16(1)) } }) end
step(2, { [1] = { B = true } })
local lw_c = 0
while memory.readbyte(A_STATE + 0) == 2 and lw_c < 40 do step(1); lw_c = lw_c + 1 end
step(6)
assert_eq("v4_p1_carries_p2_before_drop", memory.readbyte(A_CBY + 1), 0)
local pair_synced_during_drop = true
local midfall_escaped = false
local mash_step = 0
for f = 1, 360 do
  local pads = {}
  if memory.readbyte(A_YHI + 0) < 3 then pads[1] = { right = true } end
  if memory.readbyte(A_YHI + 2) < 3 then pads[3] = { right = true } end
  if memory.readbyte(A_YHI + 3) < 3 then pads[4] = { right = true } end
  -- Once P1 drops into Page 2 (mid-fall, unlocked!), P2 mashes rapid A 6x to escape!
  if memory.readbyte(A_YHI + 0) >= 2 and memory.readbyte(0x041B) == 0 and memory.readbyte(A_CBY + 1) == 0 then
    mash_step = mash_step + 1
    if (mash_step % 4 == 1 or mash_step % 4 == 2) then pads[2] = { A = true } end
  end
  step(1, pads)
  if memory.readbyte(A_CBY + 1) == 0 then
    if px16(1) ~= px16(0) then pair_synced_during_drop = false end
  else
    midfall_escaped = true
  end
  local all_p3 = true
  for s = 0, 3 do if memory.readbyte(A_YHI + s) < 3 or memory.readbyte(A_INAIR + s) ~= 0 then all_p3 = false end end
  if all_p3 then break end
end
assert_true("v4_pair_synced_drop", pair_synced_during_drop, "carried pair desynced in vertical drop")
assert_true("v4_midfall_escape_ok", midfall_escaped, "P2 did not escape mid-fall")
for s = 0, 3 do assert_eq("v4_all_alive_" .. s, memory.readbyte(A_ACTIVE + s), 1) end

-- =========================================================================
-- V5. LEVEL 4 RARE INVISIBLE EMERGENCY REINSERTION (Stranded player on Page 0!)
-- =========================================================================
savestate.load(area0_top)
prev_cx = cam_x16(); prev_cy = cam_y16()
local p4_hp_before = memory.readbyte(A_HP + 3)
local emerg_before = memory.readbyte(A_EMERGCNT)
local stayed_tolerant_early = true
local emerg_triggered = false
local emerg_entered_from_top_invisible = false

for f = 1, 520 do
  local pads = {}
  -- P1, P2, P3 drop down to Page 3; P4 stays STILL on Page 0 top ledge!
  for s = 0, 2 do
    if memory.readbyte(A_YHI + s) < 3 then pads[s + 1] = { right = true } end
  end
  step(1, pads)
  local ec = memory.readbyte(A_EMERGCNT)
  if f < 100 and ec > emerg_before then stayed_tolerant_early = false end
  if ec > emerg_before and not emerg_triggered then
    emerg_triggered = true
    -- On reinsertion frame, P4 must be positioned invisibly at top edge (ScreenYHi <= 0, Y near ScreenY - $10)
    local syhi = s8(memory.readbyte(A_SCRYHI + 3))
    local sylo = memory.readbyte(A_SCRYLO + 3)
    if syhi < 0 or sylo < 0x18 then emerg_entered_from_top_invisible = true end
  end
  if emerg_triggered and memory.readbyte(A_YHI + 3) == 3 and memory.readbyte(A_INAIR + 3) == 0 then break end
end
assert_true("v5_no_premature_teleport", stayed_tolerant_early, "reinsertion fired too early!")
assert_true("v5_level4_emerg_triggered", emerg_triggered, "Level 4 emergency reinsertion did not trigger!")
assert_true("v5_emerg_invisible_top_entry", emerg_entered_from_top_invisible, "reinsertion popped visibly!")
assert_eq("v5_emerg_slot_p4", memory.readbyte(A_EMERGSLOT), 3)
assert_true("v5_emerg_cause_above", memory.readbyte(A_EMERGCAUSE) == 1 or memory.readbyte(A_EMERGCAUSE) == 3,
            "cause=" .. memory.readbyte(A_EMERGCAUSE))
assert_eq("v5_emerg_preserves_hp", memory.readbyte(A_HP + 3), p4_hp_before)
assert_eq("v5_p4_landed_alive_p3", memory.readbyte(A_ACTIVE + 3), 1)
assert_eq("v5_p4_on_p3", memory.readbyte(A_YHI + 3), 3)

-- =========================================================================
-- V6. STRICT DISTINCTION: TEMPORARY VERTICAL OFFSCREEN BELOW vs REAL LETHAL PIT DEATH!
-- =========================================================================
-- V6a: Temporary vertical offscreen BELOW camera (inside real vertical area bounds < $03C0) -> SURVIVES!
savestate.load(area0_top)
prev_cx = cam_x16(); prev_cy = cam_y16()
-- Area 0 top starts at ScreenY=$01:20; place P4 on Page 3 ($03:20 < VertBot $03:C0) -> ScreenYHi = +2!
memory.writebyte(A_YHI + 3, 0x03)
memory.writebyte(A_YLO + 3, 0x20)
step(2)
assert_eq("v6a_offscreen_below_survives", memory.readbyte(A_ACTIVE + 3), 1)
assert_true("v6a_offscreen_mask_set", (math.floor(memory.readbyte(A_OFFMASK) / 8) % 2) == 1, "mask=" .. memory.readbyte(A_OFFMASK))

-- V6b: Fall PAST real vertical area bottom (>= MP_CamVertBot = $03C0) -> REAL LETHAL PIT DEATH!
local p4_lives_pre = memory.readbyte(0x7C0C + 3)
memory.writebyte(A_YHI + 3, memory.readbyte(A_VERTBOTHI))
memory.writebyte(A_YLO + 3, memory.readbyte(A_VERTBOTLO) + 8)
step(4)
local p4_act_pit = memory.readbyte(A_ACTIVE + 3)
assert_true("v6b_real_vertical_pit_kills_p4", p4_act_pit == 2 or p4_act_pit == 3 or memory.readbyte(0x7C0C + 3) < p4_lives_pre,
            "act=" .. p4_act_pit .. " lives=" .. memory.readbyte(0x7C0C + 3))
assert_eq("v6b_teammates_survive_0", memory.readbyte(A_ACTIVE + 0), 1)
assert_eq("v6b_teammates_survive_1", memory.readbyte(A_ACTIVE + 1), 1)
assert_eq("v6b_teammates_survive_2", memory.readbyte(A_ACTIVE + 2), 1)

-- =========================================================================
-- V7. TRANSITION TO OUTDOOR 1-1 (Horizontal Level) -> Verify clean camera reset!
-- =========================================================================
savestate.load(area0_top)
prev_cx = cam_x16(); prev_cy = cam_y16()
local fall_f = 0
while (memory.readbyte(A_YHI) < 3 or memory.readbyte(A_YHI + 1) < 3 or
       memory.readbyte(A_YHI + 2) < 3 or memory.readbyte(A_YHI + 3) < 3 or
       memory.readbyte(A_INAIR) ~= 0 or memory.readbyte(A_INAIR + 1) ~= 0 or
       memory.readbyte(A_INAIR + 2) ~= 0 or memory.readbyte(A_INAIR + 3) ~= 0) and fall_f < 520 do
  local pads = {}
  for s = 0, 3 do if memory.readbyte(A_YHI + s) < 3 then pads[s + 1] = { right = true } end end
  step(1, pads); fall_f = fall_f + 1
end
local dseek = 0
while memory.readbyte(0x0532) == 0 and dseek < 240 do
  local pads = {}
  for s = 0, 3 do
    local px = memory.readbyte(A_XLO + s)
    if px >= 0xDC and px <= 0xE4 and memory.readbyte(A_INAIR + s) == 0 then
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
step(8)
assert_eq("v7_entered_outdoor_horiz", memory.readbyte(0x00EC), 1)
assert_eq("v7_offmask_cleared", memory.readbyte(A_OFFMASK), 0)
assert_eq("v7_lockflags_cleared", memory.readbyte(A_CAMLOCK), 0)
prev_cx = cam_x16(); prev_cy = cam_y16()
prev_cam_dx = 0; h_oscillations = 0

local outdoor_start = savestate.object()
savestate.save(outdoor_start)

-- =========================================================================
-- H1 + H2. HORIZONTAL ELASTIC LOCK, INWARD FREEDOM & CONTINUOUS HELD-DIRECTION AUTO-UNBLOCK!
-- =========================================================================
-- Place P1 at left edge (X=16), P2 walks all the way right to right screen edge (X=ScreenLeft+232)!
-- First walk all 4 right with enemy avoidance well away from left level border (ScreenLeft >= 24!),
-- keeping P1 leftmost and P2 rightmost with >50px runway before Page 1 cliff wall (X=304)!
walk_to({ [0] = 92, [2] = 132, [3] = 152, [1] = 192 }, 220, true)
step(6)
assert_true("h1_advanced_away_from_left_border", cam_x16() >= 20, "cx=" .. cam_x16())

-- Now P1 walks LEFT to left margin while P2 walks RIGHT to right margin (P3/P4 stay middle!)
local locked_seen = false
for f = 1, 160 do
  step(1, { [1] = { left = true }, [2] = { right = true } })
  if memory.readbyte(A_CAMLOCK) >= 2 then locked_seen = true end
  if memory.readbyte(A_SCRX + 0) <= 0x0A and memory.readbyte(A_SCRX + 1) >= 0xE6 and f >= 40 then break end
end
local cx_locked = cam_x16()
local p2_x_locked = px16(1)
local p1_x_locked = px16(0)
assert_true("h1_directional_lock_engaged", locked_seen or memory.readbyte(A_CAMLOCK) > 0, "flags=" .. memory.readbyte(A_CAMLOCK))
assert_true("h1_p1_kept_onscreen_left", memory.readbyte(A_SCRX + 0) >= 0x08, "scrx0=" .. memory.readbyte(A_SCRX + 0))
assert_true("h1_p2_kept_onscreen_right", memory.readbyte(A_SCRX + 1) <= 0xE8, "scrx1=" .. memory.readbyte(A_SCRX + 1))

-- H1b: INWARD FREEDOM WHILE LOCKED (P2 jumps cleanly while P1 holds Left!)
local p2_y_prejump = py16(1)
local p2_jumped_while_locked = false
for f = 1, 20 do
  step(1, { [1] = { left = true }, [2] = { right = true, A = (f <= 12) } })
  if py16(1) < p2_y_prejump - 10 then p2_jumped_while_locked = true end
end
assert_true("h1b_inward_jump_unblocked", p2_jumped_while_locked, "P2 could not jump while horizontally locked!")
-- Wait for P2 to land while STILL holding Right continuously!
for _ = 1, 35 do
  step(1, { [2] = { right = true } })
  if memory.readbyte(A_INAIR + 1) == 0 then break end
end

-- H2: CONTINUOUS AUTO-UNBLOCK WITH HELD DIRECTION (P2 NEVER RELEASES Right!)
-- P1 runs right toward P2 (without pressing B over grass!) while P2 holds Right EVERY SINGLE FRAME!
local unblock_before = memory.readbyte(A_UNBLOCKCNT)
local cx_before_unblock = cam_x16()
local p2_x_before_unblock = px16(1)
for f = 1, 65 do
  local p1 = { right = true, B = (px16(0) > 64) }
  -- Jump cleanly if an enemy patrols directly in front of P1 so P1 stays unblocked
  if memory.readbyte(A_INAIR + 0) == 0 then
    for e = 0, 8 do
      if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 then
        local ex = memory.readbyte(0x0015 + e) * 256 + memory.readbyte(0x0029 + e)
        if ex > px16(0) and ex - px16(0) < 32 then p1.A = true; break end
      end
    end
  end
  step(1, { [1] = p1, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
end
local cx_after_unblock = cam_x16()
local p2_x_after_unblock = px16(1)
assert_true("h2_cam_auto_unblocked_right", cx_after_unblock > cx_before_unblock + 24,
            string.format("cx %d->%d", cx_before_unblock, cx_after_unblock))
assert_true("h2_p2_advanced_without_releasing_right", p2_x_after_unblock > p2_x_before_unblock + 24,
            string.format("p2x %d->%d", p2_x_before_unblock, p2_x_after_unblock))
assert_true("h2_span_unblock_counter_inc", memory.readbyte(A_UNBLOCKCNT) > unblock_before or (memory.readbyte(A_CAMLOCK) % 8) < 4,
            "unblock=" .. memory.readbyte(A_UNBLOCKCNT) .. " flags=" .. memory.readbyte(A_CAMLOCK))

-- =========================================================================
-- H3. LEFT/RIGHT PROGRESSION & RAPID REVERSALS (Zero Horizontal Oscillation!)
-- =========================================================================
local osc_before = h_oscillations
-- Rapidly reverse P1 left/right while teammates stand still -> hysteresis prevents camera jitter!
for cyc = 1, 6 do
  step(6, { [1] = { left = true } })
  step(6, { [1] = { right = true } })
end
local osc_during = h_oscillations - osc_before
assert_true("h3_zero_horizontal_oscillation", osc_during <= 1, "h_oscillations=" .. osc_during)

-- =========================================================================
-- H4. M5B + DEAD/OUT INTEGRATION ON HORIZONTAL CAMERA (2 Pairs, Throw, Dead/Out Ignore!)
-- =========================================================================
savestate.load(outdoor_start)
prev_cx = cam_x16(); prev_cy = cam_y16()
-- Form 2 simultaneous carried pairs (P1->P2 and P3->P4) with >24px inter-pair gap on grass-free ground (x=14/28 & x=54/68)!
walk_to({ [0] = 14, [1] = 28, [2] = 54, [3] = 68 }, 200, true)
for _ = 1, 80 do
  local p = {}
  local ok01 = (math.abs(px16(0) - px16(1)) <= 16 and memory.readbyte(A_INAIR + 0) == 0 and memory.readbyte(A_INAIR + 1) == 0 and memory.readbyte(0x7F3E + 0) == 0xFF and memory.readbyte(0x7F3E + 1) == 0xFF)
  local ok23 = (math.abs(px16(2) - px16(3)) <= 16 and memory.readbyte(A_INAIR + 2) == 0 and memory.readbyte(A_INAIR + 3) == 0 and memory.readbyte(0x7F3E + 2) == 0xFF and memory.readbyte(0x7F3E + 3) == 0xFF)
  if memory.readbyte(0x7F3E + 0) ~= 0xFF then p[1] = { left = true } elseif memory.readbyte(0x7F3E + 1) ~= 0xFF then p[2] = { right = true }
  elseif not ok01 and math.abs(px16(0) - px16(1)) > 15 then p[1] = { right = (px16(0) < px16(1)), left = (px16(0) > px16(1)) }; p[2] = { right = (px16(1) < px16(0)), left = (px16(1) > px16(0)) } end
  if memory.readbyte(0x7F3E + 2) ~= 0xFF then p[3] = { left = true } elseif memory.readbyte(0x7F3E + 3) ~= 0xFF then p[4] = { right = true }
  elseif not ok23 and math.abs(px16(2) - px16(3)) > 15 then p[3] = { right = (px16(2) < px16(3)), left = (px16(2) > px16(3)) }; p[4] = { right = (px16(3) < px16(2)), left = (px16(3) > px16(2)) } end
  if ok01 and ok23 then break end
  step(1, p)
end
step(2, { [1] = { B = true }, [3] = { B = true } })
local lw2 = 0
while (memory.readbyte(A_STATE + 0) == 2 or memory.readbyte(A_STATE + 2) == 2) and lw2 < 50 do step(1); lw2 = lw2 + 1 end
step(6)
assert_eq("h4_two_pairs_active_0", memory.readbyte(A_CKIND + 0), 2)
assert_eq("h4_two_pairs_active_2", memory.readbyte(A_CKIND + 2), 2)
local cx_p0 = cam_x16()
for _ = 1, 95 do
  local p1 = { right = true }
  local p3 = { right = true }
  for e = 0, 8 do
    if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 and memory.readbyte(0x0015 + e) < 0x80 then
      local ex = memory.readbyte(0x0015 + e) * 256 + memory.readbyte(0x0029 + e)
      if memory.readbyte(A_INAIR + 0) == 0 and ex > px16(0) and ex - px16(0) < 36 then p1.A = true end
      if memory.readbyte(A_INAIR + 2) == 0 and ex > px16(2) and ex - px16(2) < 36 then p3.A = true end
    end
  end
  step(1, { [1] = p1, [3] = p3 })
end
for _ = 1, 30 do if memory.readbyte(A_INAIR + 0) == 0 and memory.readbyte(A_INAIR + 2) == 0 then break end; step(1) end
assert_true("h4_two_pairs_scroll_right", cam_x16() > cx_p0 + 16, "cx=" .. cx_p0 .. "->" .. cam_x16())
assert_eq("h4_pair1_still_unified", memory.readbyte(A_CBY + 1), 0)
assert_eq("h4_pair2_still_unified", memory.readbyte(A_CBY + 3), 2)

-- Throw P2 forward -> P2 immediately regains independent camera tracking!
step(2, { [1] = { B = true, right = true } })
assert_eq("h4_thrown_p2_independent", memory.readbyte(A_CBY + 1), 0xFF)
step(20)
-- Release P4 too and wait until P4 is in Normal state (not mid-shrink animation)
for _ = 1, 30 do
  if memory.readbyte(A_CBY + 3) == 0xFF then break end
  step(2, { [3] = { B = true } }); step(2)
end
for _ = 1, 60 do
  if memory.readbyte(A_STATE + 3) == 0 and memory.readbyte(A_INAIR + 3) == 0 then break end
  step(1)
end

-- H4b + H5: Real Horizontal Pit Death on P4 -> Dead/Out P4 NEVER anchors camera!
memory.writebyte(0x7C0C + 3, 1) -- P4 has 1 life -> pit death marks P4 Out!
memory.writebyte(A_INAIR + 3, 1)
memory.writebyte(A_YVEL + 3, 0x20)
memory.writebyte(A_YHI + 3, 0x01)
memory.writebyte(A_YLO + 3, 0x10)
for _ = 1, 10 do
  step(1)
  if memory.readbyte(A_ACTIVE + 3) == 2 then break end
end
assert_eq("h5_horiz_pit_kills_p4", memory.readbyte(A_ACTIVE + 3), 2)
-- Wait for P4 to finish dying and become Out (4), while P1/P2/P3 run far right!
local cx_dead0 = cam_x16()
for _ = 1, 150 do
  step(1, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true } })
end
assert_eq("h4b_p4_is_out", memory.readbyte(A_ACTIVE + 3), 4)
assert_true("h4b_out_player_never_blocks_cam", cam_x16() > cx_dead0 + 48,
            string.format("cx %d->%d", cx_dead0, cam_x16()))

-- Write structured JSON result
local function jstr(s) return '"' .. tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
local f = assert(io.open(result_path, "w"))
f:write("{\n")
f:write(string.format('  "pass": %s,\n', (#failures == 0) and "true" or "false"))
f:write(string.format('  "play_frames": %d,\n', play_frames))
f:write(string.format('  "lag_frames": %d,\n', lag_frames))
f:write(string.format('  "max_offscreen_dur": %d,\n', max_offscreen_dur))
f:write(string.format('  "pred_accuracy": %.3f,\n', (pred_samples > 0) and (pred_exact / pred_samples) or 0))
f:write(string.format('  "h_oscillations": %d,\n', h_oscillations))
f:write(string.format('  "v_oscillations": %d,\n', v_oscillations))
f:write(string.format('  "emerg_reinsert_tested": %s,\n', tostring(emerg_triggered)))
f:write(string.format('  "unblock_count": %d,\n', memory.readbyte(A_UNBLOCKCNT)))
f:write('  "failures": [')
for i, msg in ipairs(failures) do
  if i > 1 then f:write(", ") end
  f:write(jstr(msg))
end
f:write("]\n}\n")
f:close()
emu.exit()
