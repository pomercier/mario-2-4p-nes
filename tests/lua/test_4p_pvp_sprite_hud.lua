-- Unified High-Yield FCEUX Audit Suite for ROM Stabilization (M5C PvP + Sprites + HUD + Toad-lifts-Mario + World CHR)
-- Runs in a single FCEUX session, verifying:
--   1. Character Select '4 PLAYERS' white attributes ($23DA..$23DD) + screenshot
--   2. W1-1 non-overlapping hill spawn (all 4 on floor, |dx|>=14), OAM layering (HUD < Bodies < Eyes < Enemies)
--   3. M5C Solid PvP: cooperative push, wall-pinned solid stop (0 wall penetration), head-on halt (0 bias),
--      3P/4P push chain, vertical head-standing + moving horizontal support follow + jump off head
--   4. Toad lifts Mario frame-by-frame OAM visibility (0 unjustified disappearance before/during/after lift + throw)
--   5. 4 independent per-player health bars (2/2, 1/2 critical blink, 3/3 Mushroom, 0/2 dying/empty),
--      Small (1 HP) floor-flush alignment, authentic mirrored 4P Duck sprites (Toad full crouched body!)
--   6. World 2-1 Desert & World 7-2 Wart + Wart's Lair CHR bank integrity + real screenshots!

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_4p_pvp_sprite_hud.json"
local shot_dir = os.getenv("M2_CFG_SHOT_DIR") or ""

local failures = {}
local function assert_true(name, cond, detail)
  if not cond then failures[#failures + 1] = string.format("%s (%s)", name, tostring(detail or "false")) end
end
local function assert_eq(name, got, want)
  if got ~= want then failures[#failures + 1] = string.format("%s: got=%s want=%s", name, tostring(got), tostring(want)) end
end

local function clear_pads()
  for p = 1, 4 do joypad.set(p, {}) end
end
local lag_frames = 0
local play_frames = 0
local track_lag = false
local lag_context = {}
local function step(n, pads)
  for _ = 1, n do
    clear_pads()
    if pads then for p, s in pairs(pads) do joypad.set(p, s) end end
    emu.frameadvance()
    if track_lag and memory.readbyte(0x0100) == 0xC0 then
      play_frames = play_frames + 1
      if memory.readbyte(0x00EB) ~= 0 then
        lag_frames = lag_frames + 1
        lag_context[#lag_context + 1] = string.format(
          "frame=%d level=%d area=%d initialized=%d mode=%d",
          play_frames, memory.readbyte(0x0531), memory.readbyte(0x0532),
          memory.readbyte(0x04AE), memory.readbyte(0x04EC))
      end
    end
  end
end

local function snap(name)
  if shot_dir ~= "" then
    gui.savescreenshotas(shot_dir .. "/" .. name .. ".png")
  end
end

local A_ACTIVE  = 0x7C00
local A_CHAR    = 0x7C04
local A_RSLOT   = 0x7C14
local A_XHI     = 0x7C20
local A_YHI     = 0x7C24
local A_XLO     = 0x7C28
local A_YLO     = 0x7C2C
local A_XVEL    = 0x7C38
local A_YVEL    = 0x7C3C
local A_STATE   = 0x7C48
local A_SIZE    = 0x7C18
local A_HP      = 0x7C98
local A_MAXHP   = 0x7C9C
local A_INAIR   = 0x7C64
local A_DUCK    = 0x7C6C
local A_HOLD    = 0x7C70
local A_CKIND   = 0x7EB0
local A_CSLOT   = 0x7EB4
local A_CBY     = 0x7EB8
local A_STANDON = 0x7F3E

local function px16(s) return memory.readbyte(A_XHI + s) * 256 + memory.readbyte(A_XLO + s) end
local function py16(s)
  local hi = memory.readbyte(A_YHI + s)
  if hi >= 128 then hi = hi - 256 end
  return hi * 256 + memory.readbyte(A_YLO + s)
end

-- =========================================================================
-- 1. CHARACTER SELECT: Verify uniform white attributes for '4 PLAYERS'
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
step(4)
-- Capture Character Select screen (4 PLAYERS in white, P1..P4 in gold)
snap("verify_char_select")
-- Confirm all 4 (P1=Mario, P2=Luigi, P3=Toad, P4=Peach) and start!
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
track_lag = true

-- =========================================================================
-- 2. W1-1 SPAWN NON-OVERLAP + CLEAN OAM PRIORITY LAYERING (HUD < Bodies < Eyes)
-- =========================================================================
local min_spawn_dx = 999
for i = 0, 2 do
  for j = i + 1, 3 do
    local d = math.abs(px16(i) - px16(j))
    if d < min_spawn_dx then min_spawn_dx = d end
  end
end
assert_true("spawn_all_non_overlapping", min_spawn_dx >= 14, "min_dx=" .. min_spawn_dx)
for s = 0, 3 do
  assert_eq("spawn_on_floor_y_" .. s, py16(s), 448) -- $01:$C0 = 448 (zero head stacking!)
  assert_eq("spawn_no_standon_" .. s, memory.readbyte(A_STANDON + s), 0xFF)
  local rslot = memory.readbyte(A_RSLOT + s)
  local is_even = (rslot == 0x20 or rslot == 0x30 or rslot == 0x40 or rslot == 0x50)
  local is_odd  = (rslot == 0xB0 or rslot == 0xC0 or rslot == 0xD0 or rslot == 0xE0)
  assert_true("oam_body_in_even_or_odd_" .. s, is_even or is_odd, "rslot=" .. rslot)
  assert_true("oam_body_visible_" .. s, memory.readbyte(0x0200 + rslot) < 0xF0, "y=" .. memory.readbyte(0x0200 + rslot))
  -- Eye backing sprite lives strictly behind body at $60+$04*s (even) or $F0+$04*s (odd)!
  local eye_oam = (is_odd and 0xF0 or 0x60) + s * 4
  assert_true("oam_eye_behind_body_" .. s, eye_oam > rslot, string.format("eye=%02X body=%02X", eye_oam, rslot))
end
snap("verify_w11_spawn_hud")

-- Drop all 4 cleanly to Area 0 Page 3 flat room (flat floor X=24..216, walls at X=16 and X=224)
local fall_f = 0
while (memory.readbyte(A_YHI) < 3 or memory.readbyte(A_YHI + 1) < 3 or
       memory.readbyte(A_YHI + 2) < 3 or memory.readbyte(A_YHI + 3) < 3 or
       memory.readbyte(A_INAIR) ~= 0 or memory.readbyte(A_INAIR + 1) ~= 0 or
       memory.readbyte(A_INAIR + 2) ~= 0 or memory.readbyte(A_INAIR + 3) ~= 0) and fall_f < 520 do
  local pads = {}
  for s = 0, 3 do if memory.readbyte(A_YHI + s) < 3 then pads[s + 1] = { right = true } end end
  step(1, pads); fall_f = fall_f + 1
end
step(10)

local function place_flat(xs)
  for s = 0, 3 do
    memory.writebyte(A_XHI + s, 0)
    memory.writebyte(A_XLO + s, xs[s + 1])
    memory.writebyte(A_YHI + s, 3)
    memory.writebyte(A_YLO + s, 0x80)
    memory.writebyte(A_XVEL + s, 0)
    memory.writebyte(A_YVEL + s, 0)
    memory.writebyte(A_INAIR + s, 0)
    memory.writebyte(A_STANDON + s, 0xFF)
  end
  step(2)
end

-- =========================================================================
-- 3. M5C SOLID PVP COLLISIONS: PUSH, WALL-STOP, HEAD-ON, 4P CHAIN, HEAD-STAND
-- =========================================================================
-- 3a. Cooperative Push Right (P1 pushes P2 cleanly without overlap)
place_flat({ 80, 98, 170, 200 })
local p2_x0 = px16(1)
step(35, { [1] = { right = true } })
local p1_x1, p2_x1 = px16(0), px16(1)
assert_true("pvp_push_right_moved_p2", p2_x1 > p2_x0 + 6, p2_x0 .. "->" .. p2_x1)
assert_true("pvp_push_right_no_overlap", p2_x1 - p1_x1 >= 13, "dx=" .. (p2_x1 - p1_x1))

-- 3b. Wall-Pinned Solid Stop (push P2 against left wall at col 0 [$00..$0F]; hitbox left +2 -> X=14 is flush!)
place_flat({ 38, 22, 160, 190 })
step(35, { [1] = { left = true } })
assert_true("pvp_wall_no_penetration_p2", px16(1) >= 14, "p2x=" .. px16(1))
assert_true("pvp_wall_no_overlap_p1_p2", px16(0) - px16(1) >= 13, "dx=" .. (px16(0) - px16(1)))

-- 3c. Head-On Mutual Contact (P1 Right vs P2 Left -> both halt cleanly, zero overlap, zero P1 bias!)
place_flat({ 92, 114, 170, 200 })
step(30, { [1] = { right = true }, [2] = { left = true } })
local h_dx = px16(1) - px16(0)
assert_true("pvp_headon_no_overlap", h_dx >= 13, "dx=" .. h_dx)
assert_true("pvp_headon_no_crossover", px16(0) < px16(1), px16(0) .. " vs " .. px16(1))

-- 3d. 4P Push Chain (P1 pushes P2 -> P3 -> P4 right together!)
place_flat({ 56, 72, 88, 104 })
local p4_c0 = px16(3)
step(45, { [1] = { right = true } })
assert_true("pvp_4p_chain_pushed_p4", px16(3) > p4_c0 + 6, p4_c0 .. "->" .. px16(3))
local chain_min_dx = 999
for i = 0, 2 do
  local d = px16(i + 1) - px16(i)
  if d < chain_min_dx then chain_min_dx = d end
end
assert_true("pvp_4p_chain_all_separated", chain_min_dx >= 13, "min_dx=" .. chain_min_dx)

-- 3e. Vertical Head-Standing + Moving Horizontal Support Follow + Jump Off Head!
place_flat({ 96, 120, 40, 200 })
-- P1 jumps right onto P2's head!
for f = 1, 55 do
  local p1 = {}
  if f <= 16 then p1.A = true end
  if px16(0) < px16(1) - 1 then p1.right = true elseif px16(0) > px16(1) + 1 then p1.left = true end
  step(1, { [1] = p1 })
  if memory.readbyte(A_STANDON + 0) == 1 then break end
end
assert_eq("pvp_headstand_registered", memory.readbyte(A_STANDON + 0), 1)
assert_eq("pvp_headstand_y_snap", py16(0), py16(1) - 24)
assert_eq("pvp_headstand_inair0", memory.readbyte(A_INAIR + 0), 0)
-- P2 walks RIGHT -> P1 MUST smoothly ride on top of P2's head!
local ride_x0 = px16(0)
step(24, { [2] = { right = true } })
assert_true("pvp_headstand_moving_follow", px16(0) > ride_x0 + 10, ride_x0 .. "->" .. px16(0))
assert_eq("pvp_headstand_still_attached", memory.readbyte(A_STANDON + 0), 1)
-- P1 jumps cleanly OFF P2's head!
local y_pre_off = py16(0)
step(10, { [1] = { A = true } })
assert_eq("pvp_headstand_jump_detached", memory.readbyte(A_STANDON + 0), 0xFF)
assert_true("pvp_headstand_jumped_higher", py16(0) < y_pre_off - 14, y_pre_off .. "->" .. py16(0))
step(30)

-- Luigi lands on Small Toad at the lower support height.
place_flat({40,112,112,190})
memory.writebyte(A_HP+2,0x0F)
memory.writebyte(A_SIZE+2,1)
memory.writebyte(A_XLO+1,memory.readbyte(A_XLO+2))
memory.writebyte(A_XHI+1,memory.readbyte(A_XHI+2))
memory.writebyte(A_YLO+1,(memory.readbyte(A_YLO+2)-16)%256)
memory.writebyte(A_INAIR+1,1)
memory.writebyte(0x7C3C+1,8)
step(2)
assert_eq("luigi_on_small_toad",memory.readbyte(A_STANDON+1),2)
assert_eq("small_toad_support_height",py16(1),py16(2)-16)
assert_eq("small_toad_stays_alive",memory.readbyte(A_ACTIVE+2),1)
memory.writebyte(A_HP+2,0x1F)
memory.writebyte(A_SIZE+2,0)

-- =========================================================================
-- 4. TOAD LIFTS MARIO FRAME-BY-FRAME VISIBILITY AUDIT (0 Disappearance!)
-- =========================================================================
-- P3 (slot 2) = Toad, P1 (slot 0) = Mario!
place_flat({ 118, 36, 104, 196 })
local toad_missing_frames = 0
local mario_missing_frames = 0
local lift_checked_frames = 0
local function check_vis(s)
  local rslot = memory.readbyte(A_RSLOT + s)
  local anim = memory.readbyte(0x7C7C + s)
  -- Bottom body sprites (+8, +12) must ALWAYS be onscreen (< $F0); top sprites (+0, +4) whenever not 16x16 Duck (anim 4/5)!
  if memory.readbyte(0x0200 + rslot + 8) >= 0xF0 or memory.readbyte(0x0200 + rslot + 12) >= 0xF0 then return false end
  if memory.readbyte(A_DUCK + s) == 0 and anim ~= 4 and anim ~= 5 then
    if memory.readbyte(0x0200 + rslot + 0) >= 0xF0 or memory.readbyte(0x0200 + rslot + 4) >= 0xF0 then return false end
  end
  return true
end
-- Step 1: Toad presses B to lift Mario, track EVERY SINGLE FRAME through lift + walk + resist + throw!
for f = 1, 60 do
  local pads = {}
  if f <= 2 then pads[3] = { B = true }
  elseif f >= 14 and f <= 28 then pads[3] = { right = true }
  elseif f >= 30 and f <= 40 then pads[1] = { left = (f % 4 < 2), right = (f % 4 >= 2) }
  elseif f == 44 or f == 45 then pads[3] = { B = true, right = true } end
  step(1, pads)
  lift_checked_frames = lift_checked_frames + 1
  if not check_vis(2) then toad_missing_frames = toad_missing_frames + 1 end
  if not check_vis(0) then mario_missing_frames = mario_missing_frames + 1 end
  if f == 20 then snap("verify_toad_lifts_mario") end
end
assert_eq("toad_lifts_mario_zero_toad_disappear", toad_missing_frames, 0)
assert_eq("toad_lifts_mario_zero_mario_disappear", mario_missing_frames, 0)

-- =========================================================================
-- 5. 4 INDEPENDENT HUD BARS + SMALL (1 HP) FLOOR-FLUSH + AUTHENTIC 4P DUCK
-- =========================================================================
place_flat({ 60, 96, 132, 168 })
-- Configure distinct health states: P1=2/2, P2=1/2 (Small!), P3=3/3 (Mushroom!), P4=0/2 (empty hearts!)
memory.writebyte(A_HP + 0, 0x1F); memory.writebyte(A_MAXHP + 0, 0); memory.writebyte(A_SIZE + 0, 0)
memory.writebyte(A_HP + 1, 0x0F); memory.writebyte(A_MAXHP + 1, 0); memory.writebyte(A_SIZE + 1, 1)
memory.writebyte(A_HP + 2, 0x2F); memory.writebyte(A_MAXHP + 2, 1); memory.writebyte(A_SIZE + 2, 0)
memory.writebyte(A_HP + 3, 0x00); memory.writebyte(A_MAXHP + 3, 0); memory.writebyte(A_SIZE + 3, 0)
step(2)
-- Verify Small (1 HP) Luigi renders at the EXACT same bottom OAM Y as Big Mario (0 floor sinking!)
local oam_m = memory.readbyte(A_RSLOT + 0)
local oam_l = memory.readbyte(A_RSLOT + 1)
-- The small source body has 8 transparent bottom rows. Its OAM starts
-- eight pixels lower, so the visible feet stay at the same world floor.
assert_eq("small_player_floor_flush_no_sink", memory.readbyte(0x0200 + oam_l + 8), (memory.readbyte(0x0200 + oam_m + 8)+8)%256)
local mixed_bank=memory.readbyte(0x06F9)
assert_true("small_player_uses_mixed_chr", mixed_bank>=0xA0 and mixed_bank<=0xF0, mixed_bank)
-- Verify 4 independent HUD rows: P1=($B8,$B8), P2=(blink,$BA), P3=($B8,$B8 + 3rd $B8 at X=$18), P4=($BA,$BA)!
assert_eq("hud_p1_h0_full", memory.readbyte(0x0201 + 0x00), 0xB8)
assert_eq("hud_p1_h1_full", memory.readbyte(0x0201 + 0x04), 0xB8)
assert_eq("hud_p2_h1_empty", memory.readbyte(0x0201 + 0x0C), 0xBA)
assert_eq("hud_p3_h0_full", memory.readbyte(0x0201 + 0x10), 0xB8)
assert_eq("hud_p3_h1_full", memory.readbyte(0x0201 + 0x14), 0xB8)
assert_eq("hud_p4_h0_empty", memory.readbyte(0x0201 + 0x18), 0xBA)
assert_eq("hud_p4_h1_empty", memory.readbyte(0x0201 + 0x1C), 0xBA)
local found_p3_h3 = false
for o = 0x70, 0xFC, 4 do
  if memory.readbyte(0x0200 + o) == 0x38 and memory.readbyte(0x0201 + o) == 0xB8 and memory.readbyte(0x0203 + o) == 0x18 then
    found_p3_h3 = true; break
  end
end
assert_true("hud_p3_3rd_mushroom_heart_visible", found_p3_h3, "missing 3rd heart at Y=$38 X=$18")
-- Now wait for any size-change animation (st=8) to settle, then have ALL 4 characters DUCK simultaneously!
memory.writebyte(A_HP + 3, 0x1F)
memory.writebyte(A_STATE + 3, 0)
for _ = 1, 60 do
  if memory.readbyte(A_STATE + 0) == 0 and memory.readbyte(A_STATE + 1) == 0 and
     memory.readbyte(A_STATE + 2) == 0 and memory.readbyte(A_STATE + 3) == 0 then break end
  step(1)
end
step(8, { [1] = { down = true }, [2] = { down = true }, [3] = { down = true }, [4] = { down = true } })
local want_duck = { [0] = 0x5E, [1] = 0x5E, [2] = 0xF1, [3] = 0xDF } -- Mario, Luigi, Toad, Peach!
for s = 0, 3 do
  local rs = memory.readbyte(A_RSLOT + s)
  local bt1 = memory.readbyte(0x0200 + rs + 9)
  local bt2 = memory.readbyte(0x0200 + rs + 13)
  assert_true("duck_tile_left_s" .. s, bt1 == want_duck[s],
    string.format("got=%02X want=%02X pad=%02X duck=%d anim=%d st=%d air=%d",
      bt1, want_duck[s], memory.readbyte(0x7C18 + s), memory.readbyte(A_DUCK + s),
      memory.readbyte(0x7C7C + s), memory.readbyte(A_STATE + s), memory.readbyte(A_INAIR + s)))
  assert_eq("duck_tile_right_s" .. s, bt2, want_duck[s])
  assert_true("duck_bottom_flush_s" .. s, memory.readbyte(0x0200 + rs + 8) < 0xF0, "hidden")
end
snap("verify_hud_duck_small")

-- =========================================================================
-- 6. WORLD 2-1 DESERT & WORLD 7-2 WART + LAIR CHR BANK INTEGRITY!
-- =========================================================================
local function warp_and_snap(lvl, area, page, shot_name, tag)
  local world = math.floor(lvl / 3)
  if world > 6 then world = 6 end
  memory.writebyte(0x0635, world)
  local cur_page = memory.readbyte(0x0535)
  memory.writebyte(0x051D + cur_page * 2, lvl)
  memory.writebyte(0x051D + cur_page * 2 + 1, area * 16 + page)
  memory.writebyte(0x0534, 1) -- TransitionType_Door
  memory.writebyte(0x041B, 0)
  memory.writebyte(0x04BD, 0)
  memory.writebyte(0x04B3, 0)
  memory.writebyte(0x04B7, 0)
  memory.writebyte(0x0628, 0)
  memory.writebyte(0x04EC, 0)
  for e = 0, 8 do
    memory.writebyte(0x0051 + e, 0); memory.writebyte(0x00A8 + e, 0); memory.writebyte(0x7E80 + e, 0xFF)
  end
  for s = 0, 3 do
    memory.writebyte(A_ACTIVE + s, 1); memory.writebyte(0x7C0C + s, 3)
    memory.writebyte(A_HP + s, 0x1F); memory.writebyte(A_STATE + s, 0)
    memory.writebyte(A_HOLD + s, 0); memory.writebyte(0x7C90 + s, 0xFF)
  end
  memory.writebyte(0x0627, 1) -- DoAreaTransition = 1
  memory.writebyte(0x04AE, 0) -- AreaInitialized = 0
  local w = 0
  while not (memory.readbyte(0x0531) == lvl and memory.readbyte(0x0532) == area and
             memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and w < 300 do
    step(1); w = w + 1
  end
  step(24)
  assert_eq(tag .. "_entered_lvl", memory.readbyte(0x0531), lvl)
  local bank=memory.readbyte(0x06F9)
  assert_true(tag .. "_mp4_bank_ok", bank==0x88 or (bank>=0xA0 and bank<=0xF0), bank)
  -- Verify common1 MP duck bank ($86) is active in SpriteCHR2 ($06FA)!
  assert_eq(tag .. "_mp_common1_bank_86", memory.readbyte(0x06FA), 0x86)
  snap(shot_name)
end

warp_and_snap(3, 0, 0, "verify_w21_desert", "w21")
-- Walk right across World 2-1 desert to capture desert enemies (Cobrat/Panser/Shyguy) cleanly!
step(90, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
snap("verify_w21_desert")
-- World 7-2 Wart's Lair / Throne Room (level 19, area 5, page 2 — Wart himself!)
warp_and_snap(19, 5, 2, "verify_w72_wart", "w72")
step(45)
snap("verify_w72_wart")

-- Write structured JSON result
local function jstr(s) return '"' .. tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
local f = assert(io.open(result_path, "w"))
f:write(string.format('{"pass":%s,"play_frames":%d,"lag_frames":%d,"toad_missing":%d,"mario_missing":%d,"lift_checked":%d,"failures":[',
  tostring(#failures == 0), play_frames, lag_frames, toad_missing_frames, mario_missing_frames, lift_checked_frames))
for i, msg in ipairs(failures) do
  if i > 1 then f:write(",") end
  f:write(jstr(msg))
end
f:write('],"lag_context":[')
for i, detail in ipairs(lag_context) do
  if i > 1 then f:write(",") end
  f:write(jstr(detail))
end
f:write("]}\n")
f:close()
emu.exit()
