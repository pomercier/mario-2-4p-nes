-- Automated 4-Player Level 1-1 spawn, OAM rendering, independent controls,
-- authentic per-character physics (under non-default permutation), and CPU profiling!
-- Permutation tested: P1=Princess(1), P2=Toad(2), P3=Luigi(3), P4=Mario(0)
-- (proves character_id is strictly decoupled from player_slot and controller_id!)

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_4p_1_1.json"
local addr_nmi = tonumber(os.getenv("M2_CFG_ADDR_NMI") or "0xEBAC")
local addr_nmi_exit = tonumber(os.getenv("M2_CFG_ADDR_NMI_EXIT") or "0xEC7F")
local addr_wait_nmi = tonumber(os.getenv("M2_CFG_ADDR_WAIT_NMI") or "0xEABA")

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

-- Exact CPU cycle profiler
local last_nmi_start = 0
local frame_had_wait = true
local lag_frames = 0
local profiling = false
local work_samples = {}
local nmi_samples = {}

memory.registerexec(addr_nmi, function()
  local c = debugger.getcyclescount()
  if profiling then
    if not frame_had_wait and last_nmi_start > 0 then
      lag_frames = lag_frames + 1
      work_samples[#work_samples + 1] = c - last_nmi_start
    end
    frame_had_wait = false
  end
  last_nmi_start = c
end)
memory.registerexec(addr_nmi_exit, function()
  if profiling and last_nmi_start > 0 then
    nmi_samples[#nmi_samples + 1] = debugger.getcyclescount() - last_nmi_start
  end
end)
memory.registerexec(addr_wait_nmi, function()
  if profiling and not frame_had_wait and last_nmi_start > 0 then
    work_samples[#work_samples + 1] = debugger.getcyclescount() - last_nmi_start
    frame_had_wait = true
  end
end)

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
  end
end

-- 1. Boot through Title Screen -> Character Select
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 40 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance()
  bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
step(15)

-- Select 4 PLAYERS (Down 3 times)
for _ = 1, 3 do step(2, { [1] = { down = true } }); step(5) end
assert_eq("menu_num_players", memory.readbyte(0x05DF), 4)

-- Set non-default permutation: P1=Princess(1), P2=Toad(2), P3=Luigi(3), P4=Mario(0)
-- Defaults: P1=Mario(0), P2=Luigi(3), P3=Toad(2), P4=Princess(1)
-- Visual order: 0:Mario(0), 1:Luigi(3), 2:Toad(2), 3:Princess(1)
-- Moves: P1 Left->Princess(1); P2 Right->Toad(2); P3 Left->Luigi(3); P4 Right->Mario(0)
step(2, { [1] = { left = true }, [2] = { right = true }, [3] = { left = true }, [4] = { right = true } }); step(5)
-- Confirm all 4 simultaneously!
step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }); step(5)
-- Start on P1!
step(2, { [1] = { start = true } })

-- Wait for Level 1-1 Area 0 active gameplay
local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  emu.frameadvance()
  lw = lw + 1
end
assert_eq("entered_1_1_area0", memory.readbyte(0x04AE), 1)
assert_eq("sprite_chr1_bank_mp4", memory.readbyte(0x06F9), 0x88)

-- Wait for all 4 players to land on the opening hill (MP_PlayerInAir[0..3] == 0)
local land_w = 0
while (memory.readbyte(0x7C64) ~= 0 or memory.readbyte(0x7C65) ~= 0 or
       memory.readbyte(0x7C66) ~= 0 or memory.readbyte(0x7C67) ~= 0) and land_w < 180 do
  emu.frameadvance()
  land_w = land_w + 1
end
step(8)

-- Verify all 4 players are active & alive with exact assigned characters
assert_eq("slot0_char_princess", memory.readbyte(0x7C04), 1)
assert_eq("slot1_char_toad",     memory.readbyte(0x7C05), 2)
assert_eq("slot2_char_luigi",    memory.readbyte(0x7C06), 3)
assert_eq("slot3_char_mario",    memory.readbyte(0x7C07), 0)
for s = 0, 3 do
  assert_eq("slot_alive_" .. s, memory.readbyte(0x7C00 + s), 1)
end

-- Check OAM rendering: all 4 dedicated body blocks (even $20..$50 / odd $B0..$E0) must be visible (Y != $F8)
-- and represent 4 distinct character tile bases ($00, $10, $20, $30)!
local oam_slots = {}
for s = 0, 3 do oam_slots[s + 1] = memory.readbyte(0x7C14 + s) end
local seen_bases = {}
local seen_pals = {}
local visible_bodies = 0
for _, base in ipairs(oam_slots) do
  local y = memory.readbyte(0x0200 + base)
  local tile = memory.readbyte(0x0200 + base + 1)
  local attr = memory.readbyte(0x0200 + base + 2)
  if y ~= 0xF8 then
    visible_bodies = visible_bodies + 1
    seen_bases[math.floor(tile / 16)] = true
    seen_pals[attr % 4] = true
  end
end
local uniq_bases = 0
for _ in pairs(seen_bases) do uniq_bases = uniq_bases + 1 end
local uniq_pals = 0
for _ in pairs(seen_pals) do uniq_pals = uniq_pals + 1 end
assert_eq("visible_4_player_bodies", visible_bodies, 4)
assert_eq("distinct_4_char_tile_bases", uniq_bases, 4)
assert_eq("distinct_4_char_palettes", uniq_pals, 4)

-- Verify OAM rotation changes MP_PlayerRenderSlot[0] across consecutive frames
local rslot_f0 = memory.readbyte(0x7C14)
step(1)
local rslot_f1 = memory.readbyte(0x7C14)
assert_true("oam_priority_rotates", rslot_f0 ~= rslot_f1, rslot_f0 .. " vs " .. rslot_f1)

-- 2. Test STRICT controller isolation WITHOUT colliding with a teammate:
--    a) Vertical isolation on P3 (Luigi jumps in place; P1, P2, P4 X & Y untouched!)
--    b) Horizontal isolation on P4 (leftmost player on opening hill walks Left into open space; P1, P2, P3 untouched!)
local x0 = { memory.readbyte(0x7C28), memory.readbyte(0x7C29), memory.readbyte(0x7C2A), memory.readbyte(0x7C2B) }
local y0 = { memory.readbyte(0x7C2C), memory.readbyte(0x7C2D), memory.readbyte(0x7C2E), memory.readbyte(0x7C2F) }
profiling = true
frame_had_wait = true
step(8, { [3] = { A = true } })
local y1 = { memory.readbyte(0x7C2C), memory.readbyte(0x7C2D), memory.readbyte(0x7C2E), memory.readbyte(0x7C2F) }
assert_eq("iso_v_p1_unmoved", y1[1], y0[1])
assert_eq("iso_v_p2_unmoved", y1[2], y0[2])
assert_true("iso_v_p3_jumped", y1[3] < y0[3], y0[3] .. "->" .. y1[3])
assert_eq("iso_v_p4_unmoved", y1[4], y0[4])
local lw_iso = 0
while memory.readbyte(0x7C66) ~= 0 and lw_iso < 80 do step(1); lw_iso = lw_iso + 1 end
step(6, { [4] = { left = true } })
local x1 = { memory.readbyte(0x7C28), memory.readbyte(0x7C29), memory.readbyte(0x7C2A), memory.readbyte(0x7C2B) }
assert_eq("iso_p1_unmoved", x1[1], x0[1])
assert_eq("iso_p2_unmoved", x1[2], x0[2])
assert_eq("iso_p3_unmoved", x1[3], x0[3])
assert_true("iso_p4_moved_left", x1[4] < x0[4], x0[4] .. "->" .. x1[4])

-- 3. Drop all 4 players down Area 0 vertical shaft to the bottom floor (yhi=3, ylo=$80)
--    so we have a full flat floor to test simultaneous jumps, Peach float, Luigi jump height, and door!
local fall_f = 0
while (memory.readbyte(0x7C24) < 3 or memory.readbyte(0x7C25) < 3 or
       memory.readbyte(0x7C26) < 3 or memory.readbyte(0x7C27) < 3 or
       memory.readbyte(0x7C64) ~= 0 or memory.readbyte(0x7C65) ~= 0 or
       memory.readbyte(0x7C66) ~= 0 or memory.readbyte(0x7C67) ~= 0) and fall_f < 480 do
  local pads = {}
  for s = 0, 3 do
    if memory.readbyte(0x7C24 + s) < 3 then
      pads[s + 1] = { right = true }
    end
  end
  step(1, pads)
  fall_f = fall_f + 1
end
assert_eq("all_4_at_bottom_p1", memory.readbyte(0x7C24), 3)
assert_eq("all_4_at_bottom_p2", memory.readbyte(0x7C25), 3)
assert_eq("all_4_at_bottom_p3", memory.readbyte(0x7C26), 3)
assert_eq("all_4_at_bottom_p4", memory.readbyte(0x7C27), 3)

-- Position all 4 under the unobstructed open shaft floor (X=148..208, zero low ceiling!)
-- so Luigi's high jump never bonks the left-side ledge ceiling, and let everyone settle to XVel=0!
for _ = 1, 80 do
  local pads = {}
  local targets = { [0] = 152, [1] = 168, [2] = 184, [3] = 200 }
  local all_ok = true
  for s = 0, 3 do
    local x = memory.readbyte(0x7C28 + s)
    if memory.readbyte(0x7F3E + s) ~= 0xFF then
      all_ok = false
      pads[s + 1] = { left = (x > 176), right = (x <= 176) }
    elseif x < targets[s] - 3 then
      all_ok = false; pads[s + 1] = { right = true }
    elseif x > targets[s] + 3 then
      all_ok = false; pads[s + 1] = { left = true }
    end
  end
  step(1, pads)
  if all_ok then break end
end
for _ = 1, 20 do
  step(1)
  if memory.readbyte(0x7C64) == 0 and memory.readbyte(0x7C65) == 0 and
     memory.readbyte(0x7C66) == 0 and memory.readbyte(0x7C67) == 0 and
     memory.readbyte(0x7C38) == 0 and memory.readbyte(0x7C39) == 0 and
     memory.readbyte(0x7C3A) == 0 and memory.readbyte(0x7C3B) == 0 then
    break
  end
end
step(4)

-- 4. Test AUTHENTIC CHARACTER PHYSICS simultaneously on flat floor!
--    All 4 players jump + hold A for 55 frames:
--      P1 = Princess -> MUST activate JumpFloatTimer ($7CA4 > 0) and stay airborne longest!
--      P3 = Luigi    -> MUST reach HIGHER peak (lower Y) than P4 Mario and P2 Toad!
local start_y = { memory.readbyte(0x7C2C), memory.readbyte(0x7C2D), memory.readbyte(0x7C2E), memory.readbyte(0x7C2F) }
local min_y = { start_y[1], start_y[2], start_y[3], start_y[4] }
local peach_floated = false
local air_frames = { 0, 0, 0, 0 }

for f = 1, 70 do
  local pads = {}
  if f <= 55 then
    pads = { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }
  end
  step(1, pads)
  for s = 0, 3 do
    local y = memory.readbyte(0x7C2C + s)
    if y < min_y[s + 1] then min_y[s + 1] = y end
    if memory.readbyte(0x7C64 + s) ~= 0 then air_frames[s + 1] = air_frames[s + 1] + 1 end
  end
  -- Check Princess (slot 0) float timer decremented below $3C while airborne!
  local p1_ft = memory.readbyte(0x7CA4)
  if p1_ft > 0 and p1_ft < 0x3C then
    peach_floated = true
  end
end

local jump_h = {
  start_y[1] - min_y[1], -- P1 Princess
  start_y[2] - min_y[2], -- P2 Toad
  start_y[3] - min_y[3], -- P3 Luigi
  start_y[4] - min_y[4], -- P4 Mario
}
assert_true("p1_princess_floated", peach_floated, "float_timer never decremented")
assert_true("p3_luigi_higher_than_p4_mario", jump_h[3] > jump_h[4], string.format("luigi=%d mario=%d", jump_h[3], jump_h[4]))
assert_true("p1_princess_longest_airtime", air_frames[1] > air_frames[4], string.format("peach=%d mario=%d", air_frames[1], air_frames[4]))
assert_true("all_4_jumped", jump_h[1] > 20 and jump_h[2] > 20 and jump_h[3] > 20 and jump_h[4] > 20, table.concat(jump_h, ","))

-- 5. Enter door to outdoor horizontal 1-1 (Area 2) and run 4-player simultaneous horizontal stress!
--    With solid PvP collisions, whichever player reaches the door ($DC..$E4) presses Up!
local dseek = 0
while memory.readbyte(0x0532) == 0 and dseek < 240 do
  local pads = {}
  local at_door = false
  for s = 0, 3 do
    local px = memory.readbyte(0x7C28 + s)
    if px >= 0xDC and px <= 0xE4 and memory.readbyte(0x7C64 + s) == 0 then
      at_door = true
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

profiling = false
local a2w = 0
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and a2w < 200 do
  emu.frameadvance()
  a2w = a2w + 1
end
local reached_outdoor = (memory.readbyte(0x0532) == 2)
assert_true("4p_reached_outdoor_1_1", reached_outdoor, "area=" .. memory.readbyte(0x0532))

if reached_outdoor then
  profiling = true
  frame_had_wait = true
  -- All 4 players run right & jump simultaneously across outdoor 1-1!
  step(40, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
  -- Opposite directions test (P1+P3 right, P2+P4 left) -> verify camera & edge clamp!
  step(40, { [1] = { right = true, A = true }, [2] = { left = true }, [3] = { right = true }, [4] = { left = true, A = true } })
  -- All 4 run right + jump together again (100 frames so party midpoint advances clearly past $78!)
  step(100, { [1] = { right = true, A = true }, [2] = { right = true }, [3] = { right = true, A = true }, [4] = { right = true } })
  profiling = false

  -- Verify camera scrolled forward and all 4 players stayed within visible horizontal screen bounds
  local cam_x = memory.readbyte(0x04BE) * 256 + memory.readbyte(0x04C0)
  assert_true("4p_camera_scrolled", cam_x > 16, "cam_x=" .. cam_x)
  for s = 0, 3 do
    local px = memory.readbyte(0x7C20 + s) * 256 + memory.readbyte(0x7C28 + s)
    local dx = px - cam_x
    assert_true("4p_in_camera_bounds_p" .. (s + 1), dx >= 0 and dx <= 248, "dx=" .. dx)
  end
end

table.sort(work_samples)
table.sort(nmi_samples)
local function stats(arr)
  local n = #arr
  if n == 0 then return { n = 0, mean = 0, p95 = 0, p99 = 0, max = 0 } end
  local sum = 0
  for i = 1, n do sum = sum + arr[i] end
  return {
    n = n,
    mean = sum / n,
    p95 = arr[math.max(1, math.min(n, math.ceil(n * 0.95)))],
    p99 = arr[math.max(1, math.min(n, math.ceil(n * 0.99)))],
    max = arr[n],
  }
end
local ws = stats(work_samples)
local ns = stats(nmi_samples)

local fj = {}
for i, s in ipairs(failures) do fj[i] = '"' .. s:gsub('"', '\\"') .. '"' end
local out = io.open(result_path, "w")
out:write(string.format(
  '{"pass":%s,"reached_outdoor":%s,"jump_heights":[%d,%d,%d,%d],"air_frames":[%d,%d,%d,%d],"peach_floated":%s,' ..
  '"lag_frames":%d,"work_cycles":{"n":%d,"mean":%.1f,"p95":%d,"p99":%d,"max":%d,"headroom_pct_at_max":%.2f},' ..
  '"nmi_cycles":{"n":%d,"mean":%.1f,"max":%d},"failures":[%s]}\n',
  tostring(#failures == 0), tostring(reached_outdoor),
  jump_h[1], jump_h[2], jump_h[3], jump_h[4],
  air_frames[1], air_frames[2], air_frames[3], air_frames[4], tostring(peach_floated),
  lag_frames, ws.n, ws.mean, ws.p95, ws.p99, ws.max, (29780.0 - ws.max) * 100.0 / 29780.0,
  ns.n, ns.mean, ns.max, table.concat(fj, ",")
))
out:close()
emu.exit()
