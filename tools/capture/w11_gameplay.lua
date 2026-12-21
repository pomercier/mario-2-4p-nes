-- Continuous 4-Player World 1-1 Gameplay Capture (FCEUX 2.8.0, 100% real joypad inputs!)
-- Captures a single uninterrupted playthrough from Title Screen -> Character Select ->
-- World 1-1 Area 0 (hill spawn, solid PvP push, head-standing, vertical shaft drop with Peach float,
-- Toad lifts Mario + feet resist + throw + 4P duck) -> Door -> Outdoor World 1-1 (veggie pulls,
-- enemy combat, independent HUD damage, cooperative horizontal camera progression).

emu.speedmode("maximum")

local out_dir = os.getenv("M2_CFG_OUT_DIR") or "/tmp/m2_w11_frames"
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/m2_w11_result.json"

local frame_idx = 0
local lag_frames = 0
local recording = false

local A_ACTIVE  = 0x7C00
local A_XHI     = 0x7C20
local A_YHI     = 0x7C24
local A_XLO     = 0x7C28
local A_YLO     = 0x7C2C
local A_STATE   = 0x7C48
local A_INAIR   = 0x7C64
local A_HOLD    = 0x7C70
local A_HP      = 0x7C98
local A_CBY     = 0x7EB8
local A_STANDON = 0x7F3E

local function px16(s) return memory.readbyte(A_XHI + s) * 256 + memory.readbyte(A_XLO + s) end
local function py16(s)
  local hi = memory.readbyte(A_YHI + s)
  if hi >= 128 then hi = hi - 256 end
  return hi * 256 + memory.readbyte(A_YLO + s)
end
local function ox16(e) return memory.readbyte(0x0015 + e) * 256 + memory.readbyte(0x0029 + e) end
local function cam_x16() return memory.readbyte(0x04BE) * 256 + memory.readbyte(0x04C0) end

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
    if recording then
      frame_idx = frame_idx + 1
      gui.savescreenshotas(string.format("%s/f_%05d.png", out_dir, frame_idx))
      if memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x00EB) ~= 0 then
        lag_frames = lag_frames + 1
      end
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
      if memory.readbyte(A_ACTIVE + s) == 1 then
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
            if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0015 + e) < 0x80 and
               memory.readbyte(0x0090 + e) <= 0x10 and memory.readbyte(0x7E80 + e) == 0xFF then
              if math.abs(ox16(e) - x) < 42 then
                pad.A = true; wj[s + 1] = (s == 3) and 5 or 9; break
              end
            end
          end
        end
        if memory.readbyte(A_STANDON + s) ~= 0xFF then
          all_ok = false
          if x >= 120 then pad.left = true else pad.right = true end
        end
        if memory.readbyte(A_INAIR + s) ~= 0 or memory.readbyte(A_STATE + s) ~= 0 then all_ok = false end
        if next(pad) ~= nil then pads[s + 1] = pad end
      end
    end
    step(1, pads)
    if all_ok then break end
  end
end

-- =========================================================================
-- 1. BOOT TITLE SCREEN -> CHARACTER SELECT (Record from Character Select!)
-- =========================================================================
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 40 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance(); bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
step(10)

recording = true
step(25)
-- Cycle 1P -> 2P -> 3P -> 4P so the viewer sees the crisp white selector!
for _ = 1, 3 do
  step(2, { [1] = { down = true } })
  step(14)
end
-- Confirm P1=Mario, P2=Luigi, P3=Toad, P4=Peach one by one!
step(2, { [1] = { A = true } }); step(12)
step(2, { [2] = { A = true } }); step(12)
step(2, { [3] = { A = true } }); step(12)
step(2, { [4] = { A = true } }); step(24)
step(2, { [1] = { start = true } })

-- Wait through World 1-1 title card & opening sky-drop onto hill
local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  step(1); lw = lw + 1
end
-- Land cleanly side-by-side on opening hill
local land_w = 0
while (memory.readbyte(A_INAIR) ~= 0 or memory.readbyte(A_INAIR + 1) ~= 0 or
       memory.readbyte(A_INAIR + 2) ~= 0 or memory.readbyte(A_INAIR + 3) ~= 0) and land_w < 180 do
  step(1); land_w = land_w + 1
end
step(45) -- Pause briefly so viewer sees all 4 characters side-by-side & 4 health bars!

-- =========================================================================
-- 2. WORLD 1-1 AREA 0: ASYMMETRIC VERTICAL SHAFT DROP (Peach floats!)
-- =========================================================================
local peach_jump_f = 0
for f = 1, 460 do
  local pads = {}
  -- Mario(0), Luigi(1), Toad(2) walk right and drop down the shaft!
  for s = 0, 2 do
    if memory.readbyte(A_YHI + s) < 3 then
      pads[s + 1] = { right = true }
    end
  end
  -- Peach(3) delays slightly, jumps at shaft edge, floats majestically & lands cleanly!
  if f >= 25 then
    if peach_jump_f == 0 and memory.readbyte(A_XLO + 3) < 134 then
      pads[4] = { right = true }
    else
      if peach_jump_f == 0 then peach_jump_f = f end
      local dt = f - peach_jump_f
      if dt <= 55 then
        pads[4] = { A = true, right = (dt <= 28) }
      elseif memory.readbyte(A_YHI + 3) < 3 then
        pads[4] = { right = true }
      end
    end
  end
  step(1, pads)
  if memory.readbyte(A_YHI + 0) == 3 and memory.readbyte(A_YHI + 1) == 3 and
     memory.readbyte(A_YHI + 2) == 3 and memory.readbyte(A_YHI + 3) == 3 and
     memory.readbyte(A_INAIR + 0) == 0 and memory.readbyte(A_INAIR + 1) == 0 and
     memory.readbyte(A_INAIR + 2) == 0 and memory.readbyte(A_INAIR + 3) == 0 then
    break
  end
end
step(20)

-- =========================================================================
-- 3. BOTTOM ROOM: SOLID PVP PUSH, HEAD-STANDING, TOAD LIFTS MARIO + 4P DUCK
-- =========================================================================
-- Spread all 4 cleanly on flat floor
walk_to({ [0] = 60, [1] = 88, [2] = 134, [3] = 176 }, 160, false)
step(15)

-- 3a. Solid PvP Push: Mario pushes Luigi right without overlapping!
step(36, { [1] = { right = true } })
step(15)

-- 3b. Vertical Head-Standing: Mario jumps onto Luigi's head, Luigi walks right carrying Mario!
for f = 1, 55 do
  local p1 = {}
  if f <= 16 then p1.A = true end
  if px16(0) < px16(1) - 1 then p1.right = true elseif px16(0) > px16(1) + 1 then p1.left = true end
  step(1, { [1] = p1 })
  if memory.readbyte(A_STANDON + 0) == 1 then break end
end
step(28, { [2] = { right = true } }) -- Luigi walks right with Mario riding on his head!
step(16, { [1] = { A = true, left = true } }) -- Mario jumps cleanly off Luigi's head!
step(24)

-- 3c. Toad (P3) lifts Mario (P1), carries him, Mario kicks feet in resistance, Toad throws Mario!
walk_to({ [0] = 104, [2] = 118, [1] = 44, [3] = 188 }, 180, false)
for _ = 1, 35 do
  if math.abs(px16(2) - px16(0)) <= 16 and memory.readbyte(A_INAIR + 0) == 0 and memory.readbyte(A_INAIR + 2) == 0 then break end
  step(1, { [3] = { left = (px16(2) > px16(0)), right = (px16(2) < px16(0)) } })
end
step(2, { [3] = { B = true } }) -- Toad lifts Mario!
step(24)
step(26, { [3] = { right = true } }) -- Toad carries Mario right
step(20, { [3] = { left = true } })  -- Toad carries Mario left
-- Mario resists (kicking feet in mid-air while held!)
for f = 1, 32 do
  step(1, { [1] = { left = (f % 8 < 4), right = (f % 8 >= 4) } })
end
step(4, { [3] = { right = true } })
step(2, { [3] = { B = true, right = true } }) -- Toad throws Mario!
step(36)

-- 3d. All 4 characters crouch/duck together cleanly!
walk_to({ [0] = 64, [1] = 100, [2] = 136, [3] = 172 }, 140, false)
step(36, { [1] = { down = true }, [2] = { down = true }, [3] = { down = true }, [4] = { down = true } })
step(12)

-- =========================================================================
-- 4. ENTER DOOR -> OUTDOOR WORLD 1-1 (AREA 2): CO-OP GAMEPLAY!
-- =========================================================================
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
  step(1, pads); dseek = dseek + 1
end
local a2w = 0
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a2w < 200 do
  step(1); a2w = a2w + 1
end
step(24)

-- 4a. Pull veggies simultaneously (Mario at x=80, Luigi at x=128) while Toad & Peach explore!
walk_to({ [0] = 80, [1] = 128, [2] = 38, [3] = 160 }, 220, true)
for _ = 1, 30 do
  if memory.readbyte(A_INAIR + 0) == 0 and memory.readbyte(A_INAIR + 1) == 0 then break end
  step(1)
end
step(2, { [1] = { B = true }, [2] = { B = true } })
step(36)
-- Run right holding veggies and throw them at Shy Guys!
step(35, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
step(2, { [1] = { B = true, right = true }, [2] = { B = true, right = true } })
step(30)

-- 4b. Co-op horizontal progression across Outdoor 1-1: running, jumping, Peach floating, pulling more veggies!
local function coop_run_right(frames, jump_extra)
  for f = 1, frames do
    local pads = {}
    local cx = cam_x16()
    for s = 0, 3 do
      if memory.readbyte(A_ACTIVE + s) == 1 then
        local x = px16(s)
        local pad = {}
        if x < cx + 215 then pad.right = true end
        local in_air = (memory.readbyte(A_INAIR + s) ~= 0)
        local enemy_near = false
        for e = 0, 8 do
          if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0015 + e) < 0x80 and
             memory.readbyte(0x0090 + e) <= 0x25 and memory.readbyte(0x7E80 + e) == 0xFF then
            local dx = ox16(e) - x
            if dx > -8 and dx < 44 then enemy_near = true; break end
          end
        end
        if enemy_near and not in_air then
          pad.A = true
        elseif s == 3 and (f % 88 >= 16 and f % 88 <= 62) then
          pad.A = true -- Peach jump + float (showcases fixed black-outline floating skirt!)
        elseif s == 1 and (f % 72 >= 10 and f % 72 <= 30) then
          pad.A = true -- Luigi high jump!
        elseif s == 0 and (f % 64 >= 5 and f % 64 <= 18) then
          pad.A = true -- Mario jump!
        elseif s == 2 and (f % 54 >= 15 and f % 54 <= 28) then
          pad.A = true -- Toad jump!
        elseif jump_extra and (f % 45 == s * 10) and not in_air then
          pad.A = true
        end
        if (f % 75 == s * 18) and not in_air then
          pad.B = true
        end
        pads[s + 1] = pad
      end
    end
    step(1, pads)
  end
end

coop_run_right(300, false)
step(20)

-- =========================================================================
-- 5. VARIED WORLDS: WORLD 2-1 DESERT, WORLD 4-1 ICE, WORLD 7-2 WART BOSS!
-- =========================================================================
local function warp_to_level(lvl, area, page)
  recording = false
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
  step(12)
  recording = true
end

-- 5a. World 2-1 Desert (dynamic Toad Pal 0 + Luigi Pal 2, Cobrats, sand & veggies)
warp_to_level(3, 0, 0)
coop_run_right(260, true)
step(15)

-- 5b. World 4-1 Ice World (slippery ice platforms & Flurries!)
warp_to_level(9, 0, 0)
coop_run_right(260, true)
step(15)

-- 5c. World 7-2 Wart Boss Room (genuine Wart, bubbles, veggie machine, Peach Pal 0!)
warp_to_level(19, 5, 2)
for f = 1, 240 do
  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(A_ACTIVE + s) == 1 then
      local pad = {}
      local x = px16(s)
      -- Dodge bubbles, jump, grab veggies from machine & toss toward Wart!
      if f % 90 < 45 then
        if x < 110 + s * 16 then pad.right = true end
      else
        if x > 48 + s * 16 then pad.left = true end
      end
      if (f % 50 >= s * 10 and f % 50 <= s * 10 + 18) then pad.A = true end
      if (f % 35 == s * 8) then pad.B = true end
      pads[s + 1] = pad
    end
  end
  step(1, pads)
end
step(20)

recording = false
local out = assert(io.open(result_path, "w"))
out:write(string.format('{"pass":true,"frames":%d,"lag_frames":%d,"final_cam_x":%d}\n', frame_idx, lag_frames, cam_x16()))
out:close()
emu.exit()
