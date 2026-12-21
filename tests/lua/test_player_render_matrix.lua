-- Controlled renderer fixtures, not simulated natural gameplay. Hooks at fixed-bank
-- call boundaries isolate OAM/CHR selection from physics and restore player state.
local cases={}
local pairs2={{0,1},{0,2},{0,3},{1,2},{1,3},{2,3}}
local banks={0x89,0x8A,0x8B,0x8C,0x8D,0x8E,0x8F,0xF1,0xF2,0xF3,0xF4,0xF5,0xF6,0xF7,0xF8,0xF9,0xFA,0xFB}
local function generate(chars,pair)
  for code=0,3^#chars-1 do
    local states={}
    local v=code
    for s=1,#chars do states[s]=v%3; v=math.floor(v/3) end
    cases[#cases+1]={chars=chars,states=states,pair=pair}
  end
end
generate({0,1,2,3})
for missing=0,3 do
  local chars={}
  for c=0,3 do if c~=missing then chars[#chars+1]=c end end
  generate(chars)
end
for p,c in ipairs(pairs2) do generate(c,p-1) end

local idx=0
local saved={}
local pending=nil
local function set(a,v)
  if saved[a]==nil then saved[a]=memory.readbyte(a) end
  memory.writebyte(a,v)
end
local function setup()
  if idx>=#cases or pending then return end
  idx=idx+1; pending=cases[idx]; saved={}
  local c=pending
  set(0x05DF,#c.chars); set(0x05E6,#c.chars==2 and 1 or 2);set(0x00FB,0)
  if c.pair then
    set(0x05E7,0x80+c.pair);set(0x7EAC,c.chars[1]);set(0x7EAD,c.chars[2])
  end
  for s=0,3 do
    local state=c.states[s+1]
    set(0x7C00+s,state==nil and 0 or (state==2 and 2 or 1))
    set(0x7C04+s,c.chars[s+1] or 0);set(0x7C18+s,state==1 and 1 or 0)
    set(0x7C7C+s,state==2 and 7 or 2)
    set(0x7C48+s,state==2 and 7 or 0)
    set(0x7C60+s,0);set(0x7CB0+s,0);set(0x7CA8+s,0);set(0x7CAC+s,0)
    set(0x7C50+s,0);set(0x7C70+s,0)
    set(0x7C74+s,idx%2)
    set(0x7C84+s,40+s*40);set(0x7C88+s,0);set(0x7C8C+s,0x70)
    set(0x7C20+s,memory.readbyte(0x04BE))
    set(0x7C28+s,(memory.readbyte(0x04C0)+40+s*40)%256)
  end
  -- The test takes place in a vertical area, so no horizontal death clipping.
end
local function verify()
  if not pending then return end
  local c=pending;local code=0;local dead=false;local mask=0
  for s,st in ipairs(c.states) do
    code=code+st*3^c.chars[s]
    if st==2 then dead=true elseif st==1 then mask=mask+2^(s-1) end
  end
  local use4=(#c.chars~=2 or dead)
  local expected=use4 and (code==0 and 0x88 or 0xA0+code) or (mask==0 and 0x80+c.pair or banks[(mask-1)*6+c.pair+1])
  assert_eq("bank_"..idx,memory.readbyte(0x06F9),expected)
  for s,st in ipairs(c.states) do
    local b=memory.readbyte(0x7C14+s-1)
    local base=use4 and 16*c.chars[s] or 32*(s-1)
    local tl=memory.readbyte(0x201+b);local tr=memory.readbyte(0x205+b)
    local bl=memory.readbyte(0x209+b);local br=memory.readbyte(0x20D+b)
    if st==2 then
      assert_eq("death_top_l_"..idx,tl,base);assert_eq("death_top_r_"..idx,tr,base)
      assert_eq("death_body_l_"..idx,bl,base+2);assert_eq("death_body_r_"..idx,br,base+2)
      assert_eq("death_left_attr_"..idx,math.floor(memory.readbyte(0x202+b)/64),0)
      assert_eq("death_right_attr_"..idx,math.floor(memory.readbyte(0x206+b)/64),1)
    else
      assert_eq("normal_top_l_"..idx,tl,base+(idx%2)*2)
      assert_eq("normal_top_r_"..idx,tr,base+(1-idx%2)*2)
      assert_eq("walk2_body_l_"..idx,bl,base+8+(idx%2)*2)
      assert_eq("walk2_body_r_"..idx,br,base+8+(1-idx%2)*2)
    end
    assert_eq("top_y_"..idx,memory.readbyte(0x200+b),0x70+(st==1 and 8 or 0))
    assert_eq("body_y_"..idx,memory.readbyte(0x208+b),0x80+(st==1 and 8 or 0))
  end
  for a,v in pairs(saved) do memory.writebyte(a,v) end
  pending=nil
end
for _,addr in ipairs({@SITES@}) do
  memory.registerexec(addr,setup)
  memory.registerexec(addr+3,verify)
end
for i=1,1200 do if idx>=#cases and not pending then break end; step(1) end
assert_eq("all_cases",idx,#cases)
local f=assert(io.open(result_path,"w"))
f:write(string.format('{"pass":%s,"cases":%d,"failures":[',tostring(#failures==0),idx))
for i,v in ipairs(failures) do if i>1 then f:write(",") end; f:write('"'..v..'"') end
f:write("]}");f:close();emu.exit()
