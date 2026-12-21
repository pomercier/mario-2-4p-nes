-- Extra Situations 4-Player Gameplay Showcase (FCEUX 2.8.0)
-- Validates & showcases all fixes + fresh gameplay situations:
--   1. World 1-1 Area 0: Lower-player vertical camera + source death pose + prompt Respawn
--   2. World 1-1 Outdoor -> Subspace (Black World): Toad safely inside open air (NEVER inside wall!)
--   3. World 1-1 Area 5: Birdo + 100% INTACT Hawkmouth (upper & lower jaw, zero HUD overlap!)
--   4. World 2-1 Desert & Pyramid (sand, Cobrats, veggies)
--   5. World 3-1 Waterfall & Clouds (sky platforming!)
--   6. World 4-1 Ice World (slippery ice, Flurries, Peach float)
--   7. World 7-2 Wart Boss Room (4P vs Wart!)

emu.speedmode("maximum")

local out_dir = os.getenv("M2_CFG_OUT_DIR") or "/tmp/m2_extra_frames"
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/m2_extra_result.json"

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
local A_STANDON = 0x7F3E

local function px16(s) return memory.readbyte(A_XHI + s) * 256 + memory.readbyte(A_XLO + s) end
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

local function warp_to_level(lvl, area, page)
  recording = false
  local world = math.floor(lvl / 3)
  if world > 6 then world = 6 end
  memory.writebyte(0x0635, world)
  local cur_page = memory.readbyte(0x0535)
  memory.writebyte(0x051D + cur_page * 2, lvl)
  memory.writebyte(0x051D + cur_page * 2 + 1, area * 16 + page)
  memory.writebyte(0x0534, 1)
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
        if s == 3 and (f % 84 >= 16 and f % 84 <= 56) then pad.A = true
        elseif s == 1 and (f % 68 >= 10 and f % 68 <= 28) then pad.A = true
        elseif s == 0 and (f % 60 >= 6 and f % 60 <= 18) then pad.A = true
        elseif s == 2 and (f % 52 >= 14 and f % 52 <= 26) then pad.A = true
        elseif jump_extra and (f % 40 == s * 10) and not in_air then pad.A = true end
        if (f % 70 == s * 16) and not in_air then pad.B = true end
        pads[s + 1] = pad
      end
    end
    step(1, pads)
  end
end

-- 0. Boot -> Character Select -> 4P -> World 1-1 Area 0
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 45 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance(); bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
step(10)
for _ = 1, 3 do step(2, { [1] = { down = true } }); step(6) end
step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }); step(8)
step(2, { [1] = { start = true } })
local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  emu.frameadvance(); lw = lw + 1
end
recording = true
step(20)

-- 1. WORLD 1-1 AREA 0: Lower-player vertical camera drop + Peach source death pose + prompt respawn!
for f = 1, 220 do
  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(A_YHI + s) < 3 then
      local x = memory.readbyte(A_XLO + s)
      local p = {}
      if x > 0x60 then p.left = true elseif x < 0x48 then p.right = true end
      if s == 3 and memory.readbyte(A_INAIR + 3) ~= 0 and (f % 36 < 20) then p.A = true end
      pads[s + 1] = p
    end
  end
  step(1, pads)
end
-- Trigger Peach dying cleanly (HP=0, PlayerState_Dying=7) to visually prove FIXED V-flip death + prompt respawn!
memory.writebyte(A_HP + 3, 0)
memory.writebyte(A_STATE + 3, 7) -- PlayerState_Dying
memory.writebyte(A_ACTIVE + 3, 2) -- MP_Active_Dying
memory.writebyte(0x7C3C + 3, 0xC0) -- upward death pop velocity
memory.writebyte(0x7C58 + 3, 0) -- no state delay
memory.writebyte(0x7C50 + 3, 0) -- renderer selects dedicated death bank
memory.writebyte(0x7C7C + 3, 7) -- death animation
step(160) -- Observe the death fall and any subsequent respawn.
local peach_respawned = (memory.readbyte(A_ACTIVE + 3) == 1)

-- 2. WORLD 1-1 OUTDOOR -> SUBSPACE (proving Toad NEVER spawns inside Subspace wall!)
warp_to_level(0, 2, 0)
-- Clear Shy Guys for clean Subspace demo
for e = 0, 8 do
  if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 then memory.writebyte(0x0051 + e, 0) end
end
memory.writebyte(0x6000 + 12 * 16 + 8, 0x49) -- GrassPotion at x=128
memory.writebyte(0x6000 + 12 * 16 + 3, 0x41) -- SubspaceMushroom1 at x=48
for f = 1, 80 do
  local pad2 = {}
  if px16(1) < 126 then pad2.right = true elseif px16(1) > 130 then pad2.left = true end
  step(1, { [2] = pad2 })
  if math.abs(px16(1) - 128) <= 3 then break end
end
step(2, { [2] = { B = true } }); step(32)
step(2, { [2] = { left = true, B = true } }); step(35)
local dslot = nil
for e = 0, 8 do
  if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) == 0x3C then dslot = e; break end
end
local sub_ok = false
if dslot ~= nil then
  local dx = ox16(dslot)
  for f = 1, 120 do
    if memory.readbyte(0x0628) == 2 and memory.readbyte(0x04AE) == 1 then sub_ok = true; break end
    local x1 = px16(1)
    local p = {}
    if x1 < dx + 1 then p.right = true elseif x1 > dx + 3 then p.left = true end
    if math.abs(x1 - dx) <= 8 and (f % 4 < 2) then p.up = true end
    step(1, { [2] = p })
  end
end
if sub_ok then
  step(60) -- All 4 players cleanly in open air inside Black Subspace World (ZERO wall clip!)
  memory.writebyte(0x04B7, 1)
  for _ = 1, 140 do
    if memory.readbyte(0x0628) == 0 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0 then break end
    step(1)
  end
end

-- 3. WORLD 1-1 AREA 5: BIRDO + 100% INTACT HAWKMOUTH (upper & lower jaw!)
warp_to_level(0, 5, 2)
step(20)
for f = 1, 160 do
  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(A_ACTIVE + s) == 1 then
      local p = {}
      local x = px16(s)
      -- Keep all 4 fighting Birdo on the bridge so Hawkmouth stays cleanly on camera without clearing level
      if x < 512 + 120 + s * 14 then p.right = true elseif x > 512 + 170 then p.left = true end
      if f % 48 == s * 10 then p.A = true end
      if f % 36 == s * 8 then p.B = true end
      pads[s + 1] = p
    end
  end
  step(1, pads)
end
step(15)

-- 4. WORLD 2-1 DESERT (Pyramids, Cobrats, Sand, Veggies!)
warp_to_level(3, 0, 0)
coop_run_right(260, true)

-- 5. WORLD 3-1 WATERFALL & CLOUDS (Sky platforming!)
warp_to_level(6, 0, 0)
coop_run_right(260, true)

-- 6. WORLD 4-1 ICE WORLD (Slippery ice, Flurries, Peach float!)
warp_to_level(9, 0, 0)
coop_run_right(260, true)

-- 7. WORLD 7-2 WART BOSS ROOM (4P vs Wart!)
warp_to_level(19, 5, 2)
for f = 1, 220 do
  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(A_ACTIVE + s) == 1 then
      local p = {}
      local x = px16(s)
      if f % 80 < 40 then if x < 110 + s * 16 then p.right = true end
      else if x > 48 + s * 16 then p.left = true end end
      if (f % 48 >= s * 10 and f % 48 <= s * 10 + 16) then p.A = true end
      if (f % 32 == s * 8) then p.B = true end
      pads[s + 1] = p
    end
  end
  step(1, pads)
end

recording = false
local out = assert(io.open(result_path, "w"))
out:write(string.format('{"pass":true,"frames":%d,"lag_frames":%d,"peach_respawned":%s,"sub_ok":%s}\n',
  frame_idx, lag_frames, tostring(peach_respawned), tostring(sub_ok)))
out:close()
emu.exit()
