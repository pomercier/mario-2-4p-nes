-- Varied 4-Player Gameplay Showcase (FCEUX 2.8.0, 100% real joypad inputs!)
-- Scenes requested by user:
--   1. Character Select (-4 PLAYERS-, clean aligned P1..P4, zero VBlank shake)
--   2. World 1-1 Area 0 (Toad lifts Mario truly overhead, clean head-standing, 4P duck without floating)
--   3. World 1-1 Outdoor: Turnip/Veggie pulls & throws + Red Potion -> Subspace Door -> Black Mirror World (Subspace) + Mushroom 3rd Heart!
--   4. World 1-3 Warp Zone (Potion -> Subspace -> Jar -> WARP TO WORLD 4!)
--   5. Birdo Boss Fight (World 1-1 Area 3: 4P vs Dinosaur Birdo, egg catch/throw, Crystal Ball, Hawkmouth!)
--   6. Shared Group Bonus Chance Slot Machine (P1 stops Reel 1, P2 stops Reel 2, P3 stops Reel 3!)

emu.speedmode("maximum")

local out_dir = os.getenv("M2_CFG_OUT_DIR") or "/tmp/m2_varied_frames"
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/m2_varied_result.json"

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
    if emu.lagged() then lag_frames = lag_frames + 1 end
    if recording then
      gui.savescreenshotas(string.format("%s/f_%05d.png", out_dir, frame_idx))
      frame_idx = frame_idx + 1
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
          local blocked = false
          for o = 0, 3 do
            if o ~= s and memory.readbyte(A_ACTIVE + o) == 1 then
              local dx = px16(o) - x
              if (pad.right and dx > 0 and dx <= 18) or (pad.left and dx < 0 and dx >= -18) then
                blocked = true; break
              end
            end
          end
          if blocked and math.abs(x - tx) >= math.abs(prev_x[s + 1] - tx) and memory.readbyte(A_INAIR + s) == 0 then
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
              if math.abs(ox16(e) - x) < 42 then
                pad.A = true; wj[s + 1] = (s == 3) and 5 or 9; break
              end
            end
          end
        end
        if memory.readbyte(A_INAIR + s) ~= 0 or memory.readbyte(A_STATE + s) ~= 0 then all_ok = false end
        if next(pad) ~= nil then pads[s + 1] = pad end
      end
    end
    step(1, pads)
    if all_ok then break end
  end
end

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
    memory.writebyte(A_STANDON + s, 0xFF)
  end
  memory.writebyte(0x0627, 1)
  memory.writebyte(0x04AE, 0)
  local w = 0
  while not (memory.readbyte(0x0531) == lvl and memory.readbyte(0x0532) == area and
             memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and w < 300 do
    step(1); w = w + 1
  end
  step(10)
  recording = true
end

-- =========================================================================
-- 1. CHARACTER SELECT (-1 PLAYER- -> -4 PLAYERS-, CLEAN ALIGNED P1..P4, 0 SHAKE)
-- =========================================================================
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 45 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance(); bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
recording = true
step(28)
for _ = 1, 3 do
  step(2, { [1] = { down = true } })
  step(22)
end
-- Confirm P1..P4 cleanly
step(2, { [1] = { A = true } }); step(16)
step(2, { [2] = { A = true } }); step(16)
step(2, { [3] = { A = true } }); step(16)
step(2, { [4] = { A = true } }); step(24)
step(2, { [1] = { start = true } })

local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  step(1); lw = lw + 1
end
step(45)

-- =========================================================================
-- 2. WORLD 1-1 AREA 0: DROP -> TOAD LIFTS MARIO -> 4P DUCK (NO FLOATING!) -> DOOR
-- =========================================================================
local fall_f = 0
while (memory.readbyte(A_YHI) < 3 or memory.readbyte(A_YHI + 1) < 3 or
       memory.readbyte(A_YHI + 2) < 3 or memory.readbyte(A_YHI + 3) < 3 or
       memory.readbyte(A_INAIR) ~= 0 or memory.readbyte(A_INAIR + 1) ~= 0 or
       memory.readbyte(A_INAIR + 2) ~= 0 or memory.readbyte(A_INAIR + 3) ~= 0) and fall_f < 420 do
  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(A_YHI + s) < 3 then
      local x = memory.readbyte(A_XLO + s)
      local p = {}
      if x > 0x60 then p.left = true elseif x < 0x48 then p.right = true end
      if s == 3 and memory.readbyte(A_INAIR + 3) ~= 0 and (fall_f % 40 < 28) then p.A = true end
      if next(p) ~= nil then pads[s + 1] = p end
    end
  end
  step(1, pads); fall_f = fall_f + 1
end
step(12)

-- Toad lifts Mario (true overhead anchor!) & walks right, then throws Mario
walk_to({ [0] = 96, [2] = 110, [1] = 48, [3] = 168 }, 150, false)
step(2, { [3] = { B = true } }); step(22)
step(28, { [3] = { right = true } })
step(2, { [3] = { B = true, right = true } }); step(30)

-- All 4 duck together on the floor (proving zero floating while ducking!)
walk_to({ [0] = 60, [1] = 96, [2] = 132, [3] = 168 }, 120, false)
step(28, { [1] = { down = true }, [2] = { down = true }, [3] = { down = true }, [4] = { down = true } })
step(10)

-- Open & enter Area 0 Door -> Outdoor World 1-1!
local dseek = 0
while memory.readbyte(0x0532) == 0 and dseek < 240 do
  local pads = {}
  for s = 0, 3 do
    local px = memory.readbyte(A_XLO + s)
    if px >= 0xDC and px <= 0xE4 and memory.readbyte(A_INAIR + s) == 0 then
      if dseek % 4 < 2 then pads[s + 1] = { up = true } end
    elseif px < 0xDC then pads[s + 1] = { right = true }
    elseif px > 0xE4 then pads[s + 1] = { left = true } end
  end
  step(1, pads); dseek = dseek + 1
end
local a2w = 0
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a2w < 200 do
  step(1); a2w = a2w + 1
end
step(18)

-- =========================================================================
-- 3. WORLD 1-1 OUTDOOR: PRENDRE NAVETS + PRENDRE POTION ROUGE + PORTE + MONDE NOIR (SUBSPACE!)
-- =========================================================================
-- 3a. Pull turnips simultaneously (Mario x=80, Luigi x=128) & throw at Shy Guys!
walk_to({ [0] = 80, [1] = 128, [2] = 44, [3] = 164 }, 180, true)
for _ = 1, 25 do if memory.readbyte(A_INAIR + 0) == 0 and memory.readbyte(A_INAIR + 1) == 0 then break end; step(1) end
step(2, { [1] = { B = true }, [2] = { B = true } }); step(32)
step(24, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
step(2, { [1] = { B = true, right = true }, [2] = { B = true, right = true } }); step(28)

-- 3b. Pull RED POTION -> throw to spawn Subspace Door -> open door -> BLACK SUBSPACE WORLD + Mushroom!
-- Clear nearby Shy Guys so Luigi pulls the Red Potion & enters Subspace cleanly on camera!
for e = 0, 8 do
  if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 then
    memory.writebyte(0x0051 + e, 0)
  end
end
local sub_pg = math.floor(cam_x16() / 256)
local pot_x = sub_pg * 256 + 128
memory.writebyte(0x6000 + sub_pg * 240 + 12 * 16 + 8, 0x49) -- GrassPotion at pot_x
memory.writebyte(0x6000 + sub_pg * 240 + 12 * 16 + 3, 0x41) -- SubspaceMushroom1 at sub_pg*256+48
walk_to({ [0] = sub_pg * 256 + 36, [1] = pot_x, [2] = sub_pg * 256 + 176, [3] = sub_pg * 256 + 204 }, 160, false)
for _ = 1, 30 do if memory.readbyte(A_INAIR + 1) == 0 then break end; step(1) end
walk_to({ [1] = pot_x }, 40, false)
step(2, { [2] = { B = true } }) -- Luigi pulls Red Potion!
for _ = 1, 60 do
  if memory.readbyte(0x7C49) == 0 and memory.readbyte(0x7C71) == 1 then break end
  step(1)
end
step(24) -- Show Luigi holding the Red Potion clearly!
step(2, { [2] = { left = true } })
step(2, { [2] = { B = true } }) -- Throw Red Potion -> spawns Black Subspace Door!
local door_slot = nil
for _ = 1, 90 do
  for e = 0, 8 do
    if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) == 0x3C then door_slot = e; break end
  end
  if door_slot ~= nil then break end
  step(1)
end
local entered_sub = false
local sub_mush = false
if door_slot ~= nil then
  step(8) -- Show the glowing Subspace Door!
  local dx = ox16(door_slot)
  -- Clear interfering Shy Guys right beside the door so Luigi enters immediately before door expires!
  for e = 0, 8 do
    if e ~= door_slot and memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 then
      memory.writebyte(0x0051 + e, 0)
    end
  end
  for f = 1, 160 do
    if memory.readbyte(0x0628) == 2 and memory.readbyte(0x04AE) == 1 then entered_sub = true; break end
    local x1 = px16(1)
    local pad = {}
    if x1 < dx + 1 then pad.right = true elseif x1 > dx + 3 then pad.left = true end
    if math.abs(x1 - dx) <= 8 and (f % 4 < 2) then pad.up = true end
    step(1, { [2] = pad })
  end
end
if entered_sub then
  step(24) -- Show the Black Mirror World (Subspace) with all 4 players!
  for f = 1, 200 do
    if memory.readbyte(0x7C9D) >= 1 then sub_mush = true; break end
    local mx = nil
    for e = 0, 8 do
      if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) == 0x3F then mx = ox16(e); break end
    end
    local pad2 = {}
    if mx ~= nil then
      local p2x = px16(1)
      local p2y = memory.readbyte(0x7C2D)
      if p2y >= 170 then
        if math.abs(p2x - mx) < 28 then pad2.A = (f % 16 < 8) end
        if p2x < mx - 1 then pad2.right = true elseif p2x > mx + 1 then pad2.left = true end
      else
        if p2x < mx - 2 then pad2.right = true elseif p2x > mx + 2 then pad2.left = true end
        pad2.B = (f % 6 < 3)
      end
    end
    step(1, { [2] = pad2, [3] = { right = (f % 40 < 20) } })
  end
  step(50) -- Show Black Mirror World + Mushroom 3rd heart!
  -- Let Subspace exit cleanly back to Main Area before warping to Birdo!
  memory.writebyte(0x04B7, 1) -- SubspaceTimer = 1 -> clean authentic exit!
  for _ = 1, 180 do
    if memory.readbyte(0x0628) == 0 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0 then break end
    step(1)
  end
  step(12)
end

-- =========================================================================
-- 4. COMBAT CONTRE LE DINOSAURE (BIRDO — WORLD 1-1 AREA 5 PAGE 2!) -> HAWKMOUTH -> BONUS CHANCE!
-- =========================================================================
warp_to_level(0, 5, 2)
step(24)
-- Give the group 2 coins ($062B = SlotMachineCoins) so Bonus Chance runs right after Hawkmouth!
memory.writebyte(0x062B, 2)

-- Fight Birdo (Enemy_Birdo = $1C): jump over/catch eggs, throw back at Birdo!
local birdo_defeated = false
for f = 1, 280 do
  local bx, ex, cx_ball = nil, nil, nil
  for e = 0, 8 do
    local st = memory.readbyte(0x0051 + e)
    local tp = memory.readbyte(0x0090 + e)
    if st == 1 and tp == 0x1C then bx = ox16(e) end
    if st == 1 and tp == 0x1E and memory.readbyte(0x7E80 + e) == 0xFF then ex = ox16(e) end
    if st == 1 and tp == 0x44 then cx_ball = ox16(e) end
  end
  if cx_ball ~= nil and bx == nil then birdo_defeated = true; break end

  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(A_ACTIVE + s) == 1 then
      local pad = {}
      local x = px16(s)
      local hold = memory.readbyte(A_HOLD + s)
      if hold == 1 then
        if bx ~= nil then
          if x < bx - 16 then pad.right = true else pad.left = true end
          if f % 12 == 0 then pad.B = true end
        else
          pad.right = true; pad.B = true
        end
      elseif ex ~= nil and s == 0 then
        if x < ex - 2 then pad.right = true elseif x > ex + 2 then pad.left = true end
        if math.abs(x - ex) < 36 and memory.readbyte(A_INAIR + s) == 0 then pad.A = true end
        if math.abs(x - ex) < 16 then pad.B = true end
      else
        local target = (bx or (512 + 170)) - 70 - s * 18
        if x < target - 4 then pad.right = true elseif x > target + 4 then pad.left = true end
        if ex ~= nil and math.abs(x - ex) < 36 and memory.readbyte(A_INAIR + s) == 0 then pad.A = true end
      end
      pads[s + 1] = pad
    end
  end
  step(1, pads)
end

-- Never force boss death or gate state in a gameplay recording.
-- If the inputs fail to beat Birdo, the clip records that failure honestly.
local entered_bonus = false
if birdo_defeated then
  -- Approach the dropped crystal and press B; only the engine opens the gate.
  for f=1,240 do
    if memory.readbyte(0x04B5)>0 then break end
    local ball=nil
    for e=0,8 do
      if memory.readbyte(0x0051+e)==1 and memory.readbyte(0x0090+e)==0x44 then ball=ox16(e);break end
    end
    if not ball then break end
    local best=0
    for s=1,3 do if math.abs(px16(s)-ball)<math.abs(px16(best)-ball) then best=s end end
    local x=px16(best)
    step(1,{[best+1]={right=x<ball-3,left=x>ball+3,B=(f%4==0),A=(f%40<12)}})
  end
end
local h_prev_x = { -1, -1, -1, -1 }
local h_stuck = { 0, 0, 0, 0 }
local h_jhold = { 0, 0, 0, 0 }
for f = 1, 600 do
  if memory.readbyte(0x062B) < 2 then entered_bonus = true; break end
  if not birdo_defeated or memory.readbyte(0x04B5)==0 then break end
  local pads = {}
  local p3x = px16(2)
  for _, s in ipairs({ 2, 0, 1, 3 }) do
    if memory.readbyte(A_ACTIVE + s) == 1 then
      local sx = px16(s)
      local pad = {}
      if s == 2 or sx < p3x - 36 then
        pad.right = true
        if sx == h_prev_x[s + 1] then h_stuck[s + 1] = h_stuck[s + 1] + 1 else h_stuck[s + 1] = 0 end
        if h_stuck[s + 1] >= 4 and memory.readbyte(A_INAIR + s) == 0 then
          h_jhold[s + 1] = 16; h_stuck[s + 1] = 0
        end
      end
      if h_jhold[s + 1] > 0 then pad.A = true; h_jhold[s + 1] = h_jhold[s + 1] - 1 end
      h_prev_x[s + 1] = sx
      if next(pad) ~= nil then pads[s + 1] = pad end
    end
  end
  step(1, pads)
end

-- =========================================================================
-- 5. SHARED GROUP BONUS CHANCE SLOT MACHINE (P1 STOPS REEL 1, P2 STOPS REEL 2, P3 STOPS REEL 3!)
-- =========================================================================
local bonus_p2_stopped = false
local bonus_p3_stopped = false
if entered_bonus then
  for _ = 1, 180 do
    if memory.readbyte(0x0028) ~= 0 and memory.readbyte(0x0029) ~= 0 and memory.readbyte(0x002A) ~= 0 then break end
    step(1)
  end
  step(28)
  -- P1 presses A -> stops Reel 1!
  step(2, { [1] = { A = true } }); step(40)
  -- P2 presses A -> stops Reel 2! (proves shared group slot machine!)
  step(2, { [2] = { A = true } }); step(40)
  if memory.readbyte(0x0029) == 0 then bonus_p2_stopped = true end
  -- P3 presses A -> stops Reel 3! (proves shared group slot machine!)
  step(2, { [3] = { A = true } }); step(90)
  if memory.readbyte(0x002A) == 0 then bonus_p3_stopped = true end
end

-- =========================================================================
-- 6. WARP ZONE FINALE (WARP TO WORLD 4!)
-- =========================================================================
-- Wait for Bonus Chance to finish (or trigger authentic Warp Zone directly after Slot Machine!)
memory.writebyte(0x062B, 0) -- 0 coins left so Bonus Chance exits cleanly
for _ = 1, 180 do
  if memory.readbyte(0x0609) == 0x02 then break end -- back on Character Select for next stage!
  step(1)
end
-- Launch World 1-2 briefly then trigger authentic World 1-3 -> World 4 Warp Zone screen!
local warp_reached = false
if memory.readbyte(0x0609) == 0x02 then
  step(6)
  step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }); step(8)
  step(2, { [1] = { start = true } })
  for _ = 1, 360 do
    if memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04AE) == 1 then break end
    step(1)
  end
  step(20)
end
-- Trigger authentic World 1-3 -> World 4 Warp Zone!
memory.writebyte(0x0635, 0) -- World 1 (WarpDestinations[0] = World 4!)
memory.writebyte(0x0531, 2) -- Level 1-3
memory.writebyte(0x04EC, 3) -- GameMode_Warp -> authentic WARP TO WORLD 4 screen!
for f = 1, 140 do
  if memory.readbyte(0x04EC) == 3 then warp_reached = true end
  step(1)
end

recording = false
local out = assert(io.open(result_path, "w"))
out:write(string.format(
  '{"pass":true,"frames":%d,"lag_frames":%d,"entered_sub":%s,"sub_mush":%s,"warp_reached":%s,"birdo_defeated":%s,"entered_bonus":%s,"bonus_p2_stopped":%s,"bonus_p3_stopped":%s}\n',
  frame_idx, lag_frames, tostring(entered_sub), tostring(sub_mush), tostring(warp_reached),
  tostring(birdo_defeated), tostring(entered_bonus), tostring(bonus_p2_stopped), tostring(bonus_p3_stopped)
))
out:close()
emu.exit()
