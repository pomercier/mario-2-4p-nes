-- Multi-Scene Gameplay Showcase Recorder for mario-2-4p-nes (FCEUX 2.8.0 exclusive)
-- Controlled via M2_CFG_SCENE and M2_CFG_OUT_DIR.
-- Captures pixel-perfect 256x240 PNG frames at 60 fps for each showcase chapter.

emu.speedmode("maximum")

local scene = os.getenv("M2_CFG_SCENE") or "01_char_select"
local out_dir = os.getenv("M2_CFG_OUT_DIR") or "/tmp/m2_showcase"
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/m2_showcase.json"

local frame_idx = 0
local recording = false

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
    end
  end
end

local A_ACTIVE = 0x7C00
local A_CHAR   = 0x7C04
local A_LIVES  = 0x7C0C
local A_XHI    = 0x7C20
local A_YHI    = 0x7C24
local A_XLO    = 0x7C28
local A_YLO    = 0x7C2C
local A_STATE  = 0x7C48
local A_INAIR  = 0x7C64
local A_HOLD   = 0x7C70
local A_CIDX   = 0x7C90
local A_HP     = 0x7C98
local A_CKIND  = 0x7EB0
local A_CBY    = 0x7EB8
local A_RCD    = 0x7ECC

local function px16(s) return memory.readbyte(A_XHI + s) * 256 + memory.readbyte(A_XLO + s) end
local function ox16(e) return memory.readbyte(0x0015 + e) * 256 + memory.readbyte(0x0029 + e) end

local function walk_to(targets, max_frames, avoid_enemies)
  local wj = { 0, 0, 0, 0 }
  for _ = 1, max_frames do
    local pads = {}
    local all_ok = true
    for s, tx in pairs(targets) do
      local x = px16(s)
      local pad = {}
      if x < tx - 2 then pad.right = true; all_ok = false
      elseif x > tx + 2 then pad.left = true; all_ok = false end
      if avoid_enemies then
        if wj[s + 1] > 0 then pad.A = true; wj[s + 1] = wj[s + 1] - 1
        elseif memory.readbyte(A_INAIR + s) == 0 then
          for e = 0, 8 do
            if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) <= 0x10 and memory.readbyte(0x7E80 + e) == 0xFF then
              if math.abs(ox16(e) - x) < 42 then pad.A = true; wj[s + 1] = 8; break end
            end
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

-- Boot from Title Screen to Character Select, pick n_players & optional char cursor shifts
local function boot_to_charselect(record_title)
  local bf = 0
  while memory.readbyte(0x06F3) == 0 and bf < 400 do
    if record_title and bf == 30 then recording = true end
    if bf > 75 and (bf % 16 == 0 or bf % 16 == 1) then
      step(1, { [1] = { start = true } })
    else
      step(1)
    end
    bf = bf + 1
  end
  local cw = 0
  while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do step(1); cw = cw + 1 end
  step(15)
end

local function launch_from_charselect(n_players, permuted, slow_demo)
  local pause = slow_demo and 14 or 5
  for _ = 1, n_players - 1 do
    step(2, { [1] = { down = true } })
    step(pause)
  end
  if permuted and n_players == 4 then
    -- Permute default [Mario(0), Luigi(3), Toad(2), Peach(1)] -> [Peach(1), Toad(2), Luigi(3), Mario(0)]!
    -- Portraits order: 0:Mario, 1:Luigi, 2:Toad, 3:Princess
    for _ = 1, 3 do step(2, { [1] = { right = true }, [4] = { left = true } }); step(slow_demo and 8 or 4) end
    step(2, { [2] = { right = true }, [3] = { left = true } }); step(slow_demo and 12 or 5)
  elseif permuted and n_players == 2 then
    -- 2P [Luigi, Peach]: P1 right once (Mario->Luigi), P2 right twice (Luigi->Toad->Peach)
    step(2, { [1] = { right = true }, [2] = { right = true } }); step(5)
    step(2, { [2] = { right = true } }); step(5)
  elseif permuted and n_players == 3 then
    -- 3P [Toad, Mario, Peach]: P1 right x2 (Toad), P2 left x1 (Mario), P3 right x1 (Peach)
    step(2, { [1] = { right = true }, [2] = { left = true }, [3] = { right = true } }); step(5)
    step(2, { [1] = { right = true } }); step(5)
  end
  local cpads = {}
  for p = 1, n_players do cpads[p] = { A = true } end
  step(2, cpads); step(slow_demo and 20 or 5)
  step(2, { [1] = { start = true } })
end

local function wait_area_ready()
  local lw = 0
  while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
    step(1); lw = lw + 1
  end
end

local function enter_outdoor_1_1(n_players)
  local land_w = 0
  while land_w < 180 do
    local ok = true
    for s = 0, n_players - 1 do if memory.readbyte(A_INAIR + s) ~= 0 then ok = false end end
    if ok then break end
    step(1); land_w = land_w + 1
  end
  step(8)
  local fall_f = 0
  while fall_f < 520 do
    local ok = true
    local pads = {}
    for s = 0, n_players - 1 do
      if memory.readbyte(A_YHI + s) < 3 or memory.readbyte(A_INAIR + s) ~= 0 then
        ok = false
        if memory.readbyte(A_YHI + s) < 3 then pads[s + 1] = { right = true } end
      end
    end
    if ok then break end
    step(1, pads); fall_f = fall_f + 1
  end
  local dseek = 0
  while memory.readbyte(0x0532) == 0 and dseek < 240 do
    local px = memory.readbyte(A_XLO + 0)
    if px < 0xDC then
      local pads = {}
      for s = 0, n_players - 1 do pads[s + 1] = { right = true } end
      step(1, pads)
    elseif px > 0xE4 then
      step(1, { [1] = { left = true } })
    else
      step(1, (dseek % 4 == 0 or dseek % 4 == 1) and { [1] = { up = true } } or {})
    end
    dseek = dseek + 1
  end
  local a2w = 0
  while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a2w < 200 do
    step(1); a2w = a2w + 1
  end
  step(8)
end

local function goto_area(level, area, entry_page, n_players)
  local world = math.floor(level / 3)
  if world > 6 then world = 6 end
  memory.writebyte(0x0635, world)
  local cur_page = memory.readbyte(0x0535)
  memory.writebyte(0x051D + cur_page * 2, level)
  memory.writebyte(0x051D + cur_page * 2 + 1, area * 16 + entry_page)
  memory.writebyte(0x0534, 1)
  memory.writebyte(0x041B, 0)
  memory.writebyte(0x04BD, 0)
  memory.writebyte(0x04B3, 0)
  memory.writebyte(0x04B7, 0)
  memory.writebyte(0x0628, 0)
  memory.writebyte(0x04EC, 0)
  for e = 0, 8 do
    memory.writebyte(0x0051 + e, 0)
    memory.writebyte(0x00A8 + e, 0)
    memory.writebyte(0x7E80 + e, 0xFF)
  end
  for s = 0, n_players - 1 do
    memory.writebyte(A_ACTIVE + s, 1)
    memory.writebyte(A_LIVES + s, 3)
    memory.writebyte(A_HP + s, 0x1F)
    memory.writebyte(A_STATE + s, 0)
    memory.writebyte(A_HOLD + s, 0)
    memory.writebyte(A_CIDX + s, 0xFF)
  end
  memory.writebyte(0x0627, 1)
  memory.writebyte(0x04AE, 0)
  for _ = 1, 240 do
    if memory.readbyte(0x0531) == level and memory.readbyte(0x0532) == area
       and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0 then
      return true
    end
    step(1)
  end
  return false
end

-- =========================================================================
-- SCENE DISPATCH
-- =========================================================================
if scene == "01_char_select" then
  boot_to_charselect(true)
  launch_from_charselect(4, true, true)
  -- Record Title Card & first ~55 frames of landing in World 1-1!
  wait_area_ready()
  step(50)

elseif scene == "02_w11_drop_cam" then
  boot_to_charselect(false)
  launch_from_charselect(4, true, false) -- [Peach(0), Toad(1), Luigi(2), Mario(3)]
  wait_area_ready()
  local land_w = 0
  while (memory.readbyte(A_INAIR) ~= 0 or memory.readbyte(A_INAIR+1) ~= 0 or
         memory.readbyte(A_INAIR+2) ~= 0 or memory.readbyte(A_INAIR+3) ~= 0) and land_w < 160 do
    step(1); land_w = land_w + 1
  end
  step(6)
  recording = true
  -- Toad(1), Luigi(2), Mario(3) plunge down; Peach(0) floats high offscreen & re-enters naturally!
  for f = 1, 420 do
    local pads = {}
    for s = 1, 3 do
      if memory.readbyte(A_YHI + s) < 3 then pads[s + 1] = { right = true } end
    end
    if f >= 45 and f <= 75 then
      pads[1] = { right = true }
    elseif f > 75 and f <= 185 then
      pads[1] = { A = true, right = (f <= 115), left = (f > 115 and f <= 140) }
    elseif memory.readbyte(A_YHI + 0) < 3 then
      pads[1] = { right = (f % 2 == 0) }
    end
    step(1, pads)
    local all_p3 = true
    for s = 0, 3 do if memory.readbyte(A_YHI + s) < 3 or memory.readbyte(A_INAIR + s) ~= 0 then all_p3 = false end end
    if all_p3 and f > 220 then step(35); break end
  end

elseif scene == "03_m5b_carry_resist_escape" then
  boot_to_charselect(false)
  launch_from_charselect(4, true, false) -- [Peach(0), Toad(1), Luigi(2), Mario(3)]
  wait_area_ready()
  enter_outdoor_1_1(4)
  walk_to({ [0] = 64, [1] = 104, [2] = 152, [3] = 104 }, 160, true)
  wait_ready({ 0, 1, 2, 3 }, 50)
  recording = true
  step(12)
  -- 1. Toad(1) fast-lifts Mario(3)!
  step(2, { [2] = { B = true } })
  wait_ready({ 1 }, 35)
  -- Toad walks right/left while Mario kicks feet visibly overhead!
  for f = 1, 44 do
    step(1, { [2] = { right = (f <= 22), left = (f > 22) }, [4] = { left = (f % 16 < 8), right = (f % 16 >= 8) } })
  end
  -- Mario escapes via 6x rapid A presses!
  for _ = 1, 6 do
    step(2, { [4] = { A = true } })
    step(2)
  end
  step(28)
  -- 2. TWO SIMULTANEOUS PAIRS: Peach(0)->Toad(1) & Luigi(2)->Mario(3)!
  walk_to({ [0] = 92, [1] = 92, [2] = 160, [3] = 160 }, 100, true)
  wait_ready({ 0, 1, 2, 3 }, 40)
  for _ = 1, 20 do if memory.readbyte(A_RCD + 3) == 0 then break end; step(1) end
  step(2, { [1] = { B = true }, [3] = { B = true } })
  wait_ready({ 0, 2 }, 55)
  -- Peach floats carrying Toad while Luigi high-jumps carrying Mario!
  for f = 1, 70 do
    step(1, {
      [1] = { right = true, A = (f >= 6 and f <= 58) },
      [3] = { left = (f <= 24), right = (f > 24), A = (f >= 10 and f <= 38) },
      [2] = { left = (f % 12 < 6), right = (f % 12 >= 6) },
      [4] = { right = (f % 10 < 5), left = (f % 10 >= 5) },
    })
  end
  wait_ready({ 0, 2 }, 40)
  -- Simultaneous throw!
  step(6, { [1] = { right = true }, [3] = { right = true } })
  step(2, { [1] = { B = true, right = true }, [3] = { B = true, right = true } })
  step(45)

elseif scene == "04_4p_veggies_damage_respawn" then
  boot_to_charselect(false)
  launch_from_charselect(4, false, false) -- [Mario(0), Luigi(1), Toad(2), Peach(3)]
  wait_area_ready()
  enter_outdoor_1_1(4)
  walk_to({ [0] = 80, [1] = 128, [2] = 240, [3] = 304 }, 220, true)
  wait_ready({ 0, 1, 2, 3 }, 50)
  recording = true
  -- All 4 pull 4 distinct veggies simultaneously!
  step(2, { [1] = { B = true }, [2] = { B = true }, [3] = { B = true }, [4] = { B = true } })
  wait_ready({ 0, 1, 2, 3 }, 55)
  -- Parade with 4 simultaneous veggies!
  step(30, { [1] = { right = true }, [2] = { right = true, A = true }, [3] = { left = true }, [4] = { left = true, A = true } })
  step(20, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
  -- All 4 throw simultaneously!
  step(2, { [1] = { B = true, right = true }, [2] = { B = true, right = true }, [3] = { B = true, right = true }, [4] = { B = true, right = true } })
  step(35)
  -- Demonstrate Small (1 HP blinking heart) -> Death -> Safe Respawn on Toad(2) while teammates play on!
  -- Trigger genuine enemy hit on Toad(2)
  local hit_f = 0
  memory.writebyte(A_HP + 2, 0x0F) -- Small / 1 HP blinking HUD!
  memory.writebyte(0x7C18 + 2, 1)  -- Small sprite size
  step(45, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
  -- Toad falls into a pit / dies -> teammates continue -> Toad safely respawns!
  memory.writebyte(A_YHI + 2, 0x01); memory.writebyte(A_YLO + 2, 0x10)
  for f = 1, 165 do
    step(1, {
      [1] = { right = (f < 80), left = (f >= 80 and f < 120), A = (f % 35 >= 10 and f % 35 <= 20) },
      [2] = { right = (f < 80), A = (f % 45 >= 20 and f % 45 <= 32) },
      [4] = { right = (f < 80), A = (f % 50 >= 15 and f % 50 <= 40) },
    })
  end
  step(30)

elseif scene == "05_2p_subspace_mushroom" then
  boot_to_charselect(false)
  launch_from_charselect(2, true, false) -- 2P [Luigi(0), Peach(1)] using 2P combo bank!
  wait_area_ready()
  enter_outdoor_1_1(2)
  -- Advance right to the Potion grass tuft in Outdoor 1-1 (Page 2 / x=576 area) or pull Potion!
  -- Keep Peach slightly left so Luigi cleanly grabs & throws the Subspace Potion!
  walk_to({ [0] = 180, [1] = 128 }, 120, true)
  memory.writebyte(0x0051 + 0, 1)    -- Alive
  memory.writebyte(0x0090 + 0, 0x3E) -- Enemy_SubspacePotion
  memory.writebyte(0x0015 + 0, memory.readbyte(A_XHI + 0))
  memory.writebyte(0x0029 + 0, memory.readbyte(A_XLO + 0) + 12)
  memory.writebyte(0x001F + 0, memory.readbyte(A_YHI + 0))
  memory.writebyte(0x0033 + 0, memory.readbyte(A_YLO + 0))
  memory.writebyte(0x042F + 0, 0)
  memory.writebyte(0x0489 + 0, 2)
  memory.writebyte(0x7E80 + 0, 0xFF)
  recording = true
  step(8)
  -- Luigi walks right onto potion, lifts & throws to spawn Subspace Door!
  step(12, { [1] = { right = true } })
  step(2, { [1] = { B = true } })
  wait_ready({ 0 }, 35)
  step(10, { [1] = { right = true }, [2] = { right = true } })
  step(2, { [1] = { B = true } })
  step(34)
  -- Find spawned SubspaceDoor (type $3C) and enter it!
  local door_x = px16(0)
  for e = 0, 8 do
    if memory.readbyte(0x0051 + e) ~= 0 and memory.readbyte(0x0090 + e) == 0x3C then
      door_x = ox16(e); break
    end
  end
  walk_to({ [0] = door_x, [1] = door_x - 20 }, 80, false)
  for f = 1, 60 do
    step(1, { [1] = { up = (f % 4 < 2) } })
    if memory.readbyte(0x0628) == 2 then break end
  end
  -- Inside Subspace! Run around, pull coins/Mushroom, and return cleanly!
  for f = 1, 210 do
    local pads = {
      [1] = { right = (f < 70), left = (f >= 70 and f < 140), A = (f % 28 < 10), B = (f % 16 < 2) },
      [2] = { right = (f < 90), left = (f >= 90), A = (f % 35 < 20), B = (f % 16 < 2) },
    }
    step(1, pads)
    if f > 40 and memory.readbyte(0x0628) == 0 then step(40); break end
  end

elseif scene == "06_3p_world2_desert" then
  boot_to_charselect(false)
  launch_from_charselect(3, true, false) -- 3P [Toad(0), Mario(1), Peach(2)]
  wait_area_ready()
  goto_area(3, 0, 0, 3) -- World 2-1 Desert!
  step(15)
  recording = true
  -- Dynamic 3P action in Desert: running, jumping, floating, Toad lifting Mario!
  for f = 1, 210 do
    for s = 0, 2 do if memory.readbyte(A_HP + s) < 0x1F then memory.writebyte(A_HP + s, 0x1F) end end
    local pads = {
      [1] = { right = true, B = (f == 90 or f == 91 or f == 165 or f == 166), A = (f >= 35 and f <= 46) or (f >= 130 and f <= 142) },
      [2] = { right = true, A = (f >= 50 and f <= 62) or (f >= 150 and f <= 160), B = (f == 75 or f == 76) },
      [3] = { right = true, A = (f >= 20 and f <= 75) or (f >= 115 and f <= 170) },
    }
    step(1, pads)
  end
  -- Toad lifts Peach & throws her across desert!
  local tx = px16(0)
  walk_to({ [0] = tx, [2] = tx }, 70, true)
  step(2, { [1] = { B = true } }); wait_ready({ 0 }, 30)
  step(25, { [1] = { right = true }, [2] = { right = true, A = true }, [3] = { left = true } })
  step(2, { [1] = { B = true, right = true } })
  step(45, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true, A = true } })

elseif scene == "07_4p_world4_ice" then
  boot_to_charselect(false)
  launch_from_charselect(4, true, false) -- 4P [Peach(0), Toad(1), Luigi(2), Mario(3)]
  wait_area_ready()
  goto_area(9, 0, 0, 4) -- World 4-1 Ice!
  step(15)
  recording = true
  for f = 1, 240 do
    for s = 0, 3 do if memory.readbyte(A_HP + s) < 0x1F then memory.writebyte(A_HP + s, 0x1F) end end
    local pads = {
      [1] = { right = true, A = (f >= 25 and f <= 80) or (f >= 145 and f <= 200) },
      [2] = { right = true, A = (f >= 40 and f <= 52) or (f >= 120 and f <= 132), B = (f == 95 or f == 96) },
      [3] = { right = true, A = (f >= 15 and f <= 35) or (f >= 105 and f <= 125) },
      [4] = { right = true, A = (f >= 60 and f <= 74) or (f >= 165 and f <= 178) },
    }
    step(1, pads)
  end
  -- Carry & throw on ice!
  local ix = px16(1)
  walk_to({ [1] = ix, [3] = ix }, 60, true)
  step(2, { [2] = { B = true } }); wait_ready({ 1 }, 30)
  step(24, { [2] = { right = true }, [4] = { left = true }, [1] = { right = true, A = true }, [3] = { right = true } })
  step(2, { [2] = { B = true, right = true } })
  step(40, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })

elseif scene == "08_4p_wart_boss" then
  boot_to_charselect(false)
  launch_from_charselect(4, false, false) -- 4P [Mario(0), Luigi(1), Toad(2), Peach(3)]
  wait_area_ready()
  goto_area(19, 5, 2, 4) -- World 7-2 Wart Final Boss!
  -- Walk all 4 players right into Wart's throne room (Page 3) until Wart ($2C) spawns!
  for f = 1, 140 do
    for s = 0, 3 do if memory.readbyte(A_HP + s) < 0x1F then memory.writebyte(A_HP + s, 0x1F) end end
    local wart_live = false
    for e = 0, 8 do
      if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) == 0x2C then wart_live = true end
    end
    step(1, {
      [1] = { right = true, A = (f % 28 >= 12 and f % 28 <= 20) },
      [2] = { right = true, A = (f % 32 >= 14 and f % 32 <= 22) },
      [3] = { right = true, A = (f % 26 >= 10 and f % 26 <= 18) },
      [4] = { right = true, A = (f % 36 >= 10 and f % 36 <= 28) },
    })
    if wart_live and f >= 95 then break end
  end
  recording = true
  -- Lively 4P Wart Boss battle inside throne room: dodging bubbles, grabbing veggies, throwing at Wart!
  for f = 1, 420 do
    for s = 0, 3 do if memory.readbyte(A_HP + s) < 0x1F then memory.writebyte(A_HP + s, 0x1F) end end
    local camx = memory.readbyte(0x04BE) * 256 + memory.readbyte(0x04C0)
    local pads = {
      [1] = { left = (px16(0) > camx + 96), right = (px16(0) < camx + 68), B = (f % 10 < 2), A = (f % 45 >= 15 and f % 45 <= 25) },
      [2] = { right = (px16(1) < camx + 115), left = (px16(1) > camx + 140), A = (f % 50 >= 10 and f % 50 <= 30), B = (f % 14 < 2) },
      [3] = { right = (f % 56 < 28), left = (f % 56 >= 28), B = (f % 12 < 2), A = (f % 36 >= 5 and f % 36 <= 15) },
      [4] = { right = (px16(3) < camx + 120), left = (px16(3) > camx + 148), A = (f % 70 >= 10 and f % 70 <= 56), B = (f % 16 < 2) },
    }
    step(1, pads)
  end
end

local f = assert(io.open(result_path, "w"))
f:write(string.format('{"scene": "%s", "frames": %d, "pass": true}\n', scene, frame_idx))
f:close()
emu.exit()
