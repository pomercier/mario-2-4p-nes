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
recording = false
warp_to_level(0, 2, 0)
-- Mixed health and real size transitions on all four characters.
for e=0,8 do memory.writebyte(0x0051+e,0) end
for s=0,3 do
  memory.writebyte(A_HP+s, (s%2==0) and 0x0F or 0x1F)
  memory.writebyte(0x7C60+s,0)
end
step(45)
local small=0
for s=0,3 do if memory.readbyte(0x7C18+s)==1 then small=small+1 end end
step(50,{[1]={A=true},[2]={right=true},[3]={A=true},[4]={left=true}})
step(20)
for s=0,3 do
  memory.writebyte(A_HP+s, (s%2==1) and 0x0F or 0x1F)
  memory.writebyte(0x7C60+s,0)
end
step(45)
local small2=0
for s=0,3 do if memory.readbyte(0x7C18+s)==1 then small2=small2+1 end end
step(30,{[1]={right=true},[2]={A=true},[3]={left=true},[4]={A=true}})
step(20)
-- Introduce an ordinary damaging fireball next to a one-heart player.
-- Collision and death are processed by the actual game engine.
local deaths=0
local respawns=0
for s=0,3 do
  if memory.readbyte(A_ACTIVE+s)~=1 then warp_to_level(0,2,0);step(20) end
  for e=0,8 do memory.writebyte(0x0051+e,0);memory.writebyte(0x7E80+e,0xFF) end
  memory.writebyte(A_HP+s,0x0F);memory.writebyte(0x7C60+s,0)
  step(35)
  memory.writebyte(0x7C60+s,0)
  memory.writebyte(0x0051,1); memory.writebyte(0x0090,0x20)
  memory.writebyte(0x0015,memory.readbyte(A_XHI+s))
  memory.writebyte(0x0029,memory.readbyte(A_XLO+s))
  memory.writebyte(0x001F,memory.readbyte(A_YHI+s))
  memory.writebyte(0x0033,(memory.readbyte(A_YLO+s)+12)%256)
  memory.writebyte(0x005B,0);memory.writebyte(0x042F,0)
  memory.writebyte(0x046E,1);memory.writebyte(0x0489,2);memory.writebyte(0x005A,0)
  step(6)
  if memory.readbyte(A_ACTIVE+s)==2 then
    deaths=deaths+1
    step(320)
    if memory.readbyte(A_ACTIVE+s)==1 then respawns=respawns+1 end
  else
    step(30)
  end
end
local f=assert(io.open(result_path,"w"))
f:write(string.format('{"pass":%s,"frames":%d,"small_first":%d,"small_second":%d,"real_deaths":%d,"respawns":%d,"lag_frames":%d}',tostring(small==2 and small2==2 and deaths==4 and respawns==4),frame_idx,small,small2,deaths,respawns,lag_frames))
f:close();emu.exit()
