-- Controlled ownership fixture; the actual object and player routines run.
assert_true("birdo_room",goto_area(0,5,2))
step(10)
local function find(t)
  for e=0,8 do if memory.readbyte(0x51+e)==1 and memory.readbyte(0x90+e)==t then return e end end
end
local birdo=find(0x1C)
local crystal=find(0x44)
assert_true("live_birdo",birdo~=nil)
assert_true("attached_crystal",crystal~=nil)
local s=1
local function hold(e)
  memory.writebyte(0x7C70+s,1)
  memory.writebyte(0x7C90+s,e)
  memory.writebyte(0x7C48+s,2)
  memory.writebyte(0x7C58+s,3)
  memory.writebyte(0x7E80+e,s)
  memory.writebyte(0x7EB0+s,1)
  memory.writebyte(0x00A8+e,1)
  memory.writebyte(0x7C68+s,0)
end
if birdo and crystal then
  hold(crystal)
  step(12)
  assert_eq("closed_with_birdo_alive",memory.readbyte(0x04B5),0)
  assert_eq("early_crystal_not_consumed",memory.readbyte(0x51+crystal),1)
  assert_eq("early_picker_not_stuck_lifting",memory.readbyte(0x7C48+s),0)
  -- Remove the boss in this fixture; game code must consume the crystal
  -- and open the gate without any direct write to gate state.
  memory.writebyte(0x51+birdo,0)
  hold(crystal)
  step(15)
  assert_true("gate_started_after_crystal",memory.readbyte(0x04B5)>0,memory.readbyte(0x04B5))
  assert_eq("picker_unlocked",memory.readbyte(0x7C48+s),0)
  assert_eq("picker_no_object",memory.readbyte(0x7C90+s),255)
  local start_x = memory.readbyte(0x7C20+s)*256 + memory.readbyte(0x7C28+s)
  local moved = false
  for frame=1,30 do
    step(1,{[s+1]={left=frame<=15,right=frame>15}})
    local x = memory.readbyte(0x7C20+s)*256 + memory.readbyte(0x7C28+s)
    if math.abs(x-start_x)>=3 then moved=true; break end
  end
  assert_true("picker_can_walk_after_crystal",moved)
end
-- Two already-thrown enemies overlap in an outdoor room. The collision
-- consumes both projectile timers and must not inject a new upward speed.
assert_true("throw_test_room",goto_area(0,2,0))
step(12)
for e=0,8 do memory.writebyte(0x51+e,0);memory.writebyte(0x7E80+e,255) end
for e=0,1 do
  memory.writebyte(0x51+e,1)
  memory.writebyte(0x90+e,1)
  memory.writebyte(0x15+e,0)
  memory.writebyte(0x29+e,0x65+e*3)
  memory.writebyte(0x1F+e,0)
  memory.writebyte(0x33+e,0x65)
  memory.writebyte(0x3D+e,e==0 and 0x10 or 0xF0)
  memory.writebyte(0x47+e,0xF0)
  memory.writebyte(0x65+e,1)
  memory.writebyte(0x046E+e,0)
  memory.writebyte(0x0489+e,2)
  memory.writebyte(0x042F+e,0x20)
end
step(1)
assert_eq("throw_left_timer_cleared",memory.readbyte(0x042F),0)
assert_eq("throw_right_timer_cleared",memory.readbyte(0x0430),0)
assert_true("throw_left_not_rising",memory.readbyte(0x47)<0x80,memory.readbyte(0x47))
assert_true("throw_right_not_rising",memory.readbyte(0x48)<0x80,memory.readbyte(0x48))
local f=assert(io.open(result_path,"w"))
f:write(string.format('{"pass":%s,"failures":[',tostring(#failures==0)))
for i,v in ipairs(failures) do if i>1 then f:write(",") end; f:write('"'..v..'"') end
f:write("]}");f:close();emu.exit()
