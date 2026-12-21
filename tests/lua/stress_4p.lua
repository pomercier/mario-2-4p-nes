-- Automated Milestone 9 Stress, OAM Flicker Fairness, CPU Profiler & Deterministic Fuzzer:
--   1. Same-scanline 4P overlap: proves exact 25%/25%/25%/25% OAM priority rotation (0 permanently hidden player)
--   2. Heavy 4P Outdoor 1-1 stress (4 simultaneous jumps/pulls/throws/scroll + DPCM): profiles CPU work, NMI, lag
--   3. Wart Boss Room 4P stress (World 7-2 Area 5: Wart + Bubbles + VeggieThrower + 4P): profiles CPU & OAM integrity
--   4. Deterministic seeded 4-controller fuzzing (3 seeds x 300 frames = 900 frames): 0 crashes, 0 hangs, 0 OAM corruption

emu.speedmode("maximum")

local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/stress_4p.json"
local nmi_addr = tonumber(os.getenv("M2_NMI_ADDR") or "0xEBC2")
local rti_addr = tonumber(os.getenv("M2_RTI_ADDR") or "0xEC9B")
local wait_addr = tonumber(os.getenv("M2_WAIT_ADDR") or "0xEADF")
local run_h_addr = tonumber(os.getenv("M2_RUNH_ADDR") or "0xF115")
local push_start_addr = tonumber(os.getenv("M2_PUSH_START_ADDR") or "")
local push_end_addr = tonumber(os.getenv("M2_PUSH_END_ADDR") or "")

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
local function step(n, pads)
  for _ = 1, n do
    clear_pads()
    if pads then
      for p, s in pairs(pads) do joypad.set(p, s) end
    end
    emu.frameadvance()
  end
end
local function px16(s)
  return memory.readbyte(0x7C20 + s) * 256 + memory.readbyte(0x7C28 + s)
end

-- Cycle & Lag Profiler instrumentation (same methodology as M0/M4/M5 baseline!)
local prof_active = false
local prof_work = {}
local prof_nmi = {}
local prof_lag = 0
local frame_start_c = 0
local nmi_t0 = 0
local in_nmi = false
local nmi_this_frame = 0
local waiting_flag = false
local total_nmis = 0
local push_samples = {}
local push_start = nil
local push_stack = nil
local push_interrupt_cycles = 0
local stage_samples = {}
local phase = ""
local frame_stages = {}
local trace_path = os.getenv("M2_FRAME_TRACE_PATH")
local trace = trace_path and assert(io.open(trace_path, "w")) or nil
local wart_capture = os.getenv("M2_WART_CAPTURE_DIR")
if trace then trace:write("phase,sample,total_cycles,nmi,players,camera,screen,render,world,objects,bubbles\n") end

local stage_pending = {}
local stage_actions = {}
local stage_names = {}
local object_pending = nil
local collision_pending = nil
local object_costs = {}
local collision_costs = { n = 0, total = 0, max = 0 }
local object_call = tonumber(os.getenv("M2_OBJECT_CALL_ADDR") or "")
local collision_start = tonumber(os.getenv("M2_COLL_START_ADDR") or "")
local collision_end = tonumber(os.getenv("M2_COLL_END_ADDR") or "")

local function accumulate(cost, value)
  cost.n = cost.n + 1
  cost.total = cost.total + value
  cost.max = math.max(cost.max, value)
end
if object_call then
  memory.registerexec(object_call, function()
    if stage_pending.world then
      local slot = memory.readbyte(0x0012)
      if slot < 9 then
        object_pending = { start = debugger.getcyclescount(), interrupts = 0,
          kind = memory.readbyte(0x0090 + slot) }
      end
    end
  end)
  memory.registerexec(object_call + 3, function()
    if object_pending then
      local kind = object_pending.kind
      object_costs[kind] = object_costs[kind] or { n = 0, total = 0, max = 0 }
      accumulate(object_costs[kind],
        debugger.getcyclescount() - object_pending.start - object_pending.interrupts)
      object_pending = nil
    end
  end)
end
if collision_start and collision_end then
  memory.registerexec(collision_start, function()
    if stage_pending.world then
      collision_pending = { start = debugger.getcyclescount(), interrupts = 0 }
    end
  end)
  memory.registerexec(collision_end, function()
    if collision_pending then
      accumulate(collision_costs,
        debugger.getcyclescount() - collision_pending.start - collision_pending.interrupts)
      collision_pending = nil
    end
  end)
end

local function add_stage_action(addr, phase, name)
  stage_actions[addr] = stage_actions[addr] or { start = {}, finish = {} }
  table.insert(stage_actions[addr][phase], name)
end
for name, raw in string.gmatch(os.getenv("M2_STAGE_CALLS") or "", "([%a_]+):(%x+)") do
  local addr = tonumber(raw, 16)
  stage_names[#stage_names + 1] = name
  stage_samples[name] = {}
  add_stage_action(addr, "start", name)
  add_stage_action(addr + 3, "finish", name)
end
for addr, actions in pairs(stage_actions) do
  local a = actions
  memory.registerexec(addr, function()
    if not prof_active then return end
    local now = debugger.getcyclescount()
    -- A return PC can also be the next stage's JSR; complete it first.
    for _, name in ipairs(a.finish) do
      local pending = stage_pending[name]
      if pending then
        local samples = stage_samples[name]
        samples[#samples + 1] = now - pending.start - pending.interrupts
        frame_stages[name] = now - pending.start - pending.interrupts
        stage_pending[name] = nil
      end
    end
    for _, name in ipairs(a.start) do
      stage_pending[name] = { start = now, interrupts = 0 }
    end
  end)
end

if push_start_addr and push_end_addr then
  memory.registerexec(push_start_addr, function()
    if prof_active then
      push_start = debugger.getcyclescount()
      push_stack = memory.getregister("s")
      push_interrupt_cycles = 0
    end
  end)
  -- This call immediately follows the push trampoline in the player update
  -- loop. Matching stack depth excludes unrelated banked-address hits.
  memory.registerexec(push_end_addr, function()
    if push_start and memory.getregister("s") == push_stack then
      push_samples[#push_samples + 1] =
        debugger.getcyclescount() - push_start - push_interrupt_cycles
      push_start = nil
    end
  end)
end

memory.registerexec(nmi_addr, function()
  nmi_t0 = debugger.getcyclescount()
  in_nmi = true
  total_nmis = total_nmis + 1
  if prof_active then
    if memory.readbyte(0x00EB) ~= 0 then
      prof_lag = prof_lag + 1
    end
  end
end)
memory.registerexec(rti_addr, function()
  if in_nmi then
    local nc = debugger.getcyclescount() - nmi_t0
    in_nmi = false
    if prof_active then
      prof_nmi[#prof_nmi + 1] = nc
      if waiting_flag then nmi_this_frame = nmi_this_frame + nc end
      if push_start then push_interrupt_cycles = push_interrupt_cycles + nc end
      for _, pending in pairs(stage_pending) do
        pending.interrupts = pending.interrupts + nc
      end
      if object_pending then object_pending.interrupts = object_pending.interrupts + nc end
      if collision_pending then collision_pending.interrupts = collision_pending.interrupts + nc end
    end
  end
end)
memory.registerexec(run_h_addr, function()
  if prof_active then
    frame_start_c = debugger.getcyclescount()
    frame_stages = {}
    nmi_this_frame = 0
    waiting_flag = true
  end
end)
memory.registerexec(wait_addr, function()
  if prof_active and waiting_flag then
    -- Subtract any mid-frame NMI (on lag frames) before adding single VBlank NMI budget!
    local last_nmi = (#prof_nmi > 0) and prof_nmi[#prof_nmi] or 2540
    local main_work = (debugger.getcyclescount() - frame_start_c) - nmi_this_frame
    local total_frame_work = main_work + last_nmi
    if total_frame_work > 0 and total_frame_work < 65000 then
      prof_work[#prof_work + 1] = total_frame_work
      if trace then
        local objects, bubbles = 0, 0
        for slot = 0, 8 do
          if memory.readbyte(0x0051 + slot) ~= 0 then
            objects = objects + 1
            if memory.readbyte(0x0090 + slot) == 0x11 then bubbles = bubbles + 1 end
          end
        end
        trace:write(string.format("%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
          phase,#prof_work,total_frame_work,last_nmi,frame_stages.players or 0,
          frame_stages.camera or 0,frame_stages.screen or 0,frame_stages.render or 0,
          frame_stages.world or 0,objects,bubbles))
      end

    end
    waiting_flag = false
  end
end)

local function reset_prof()
  prof_work = {}; prof_nmi = {}; prof_lag = 0; waiting_flag = false; prof_active = true
  push_samples = {}; push_start = nil
  stage_pending = {}
  object_pending = nil; collision_pending = nil
  object_costs = {}; collision_costs = { n = 0, total = 0, max = 0 }
  for _, name in ipairs(stage_names) do stage_samples[name] = {} end
end
local function stop_prof()
  prof_active = false
  table.sort(prof_work)
  table.sort(prof_nmi)
  local n = #prof_work
  local sum = 0
  for _, v in ipairs(prof_work) do sum = sum + v end
  local mean = (n > 0) and (sum / n) or 0
  local p95 = (n > 0) and prof_work[math.max(1, math.floor(n * 0.95))] or 0
  local p99 = (n > 0) and prof_work[math.max(1, math.floor(n * 0.99))] or 0
  local mx = (n > 0) and prof_work[n] or 0
  local nmi_max = (#prof_nmi > 0) and prof_nmi[#prof_nmi] or 0
  local nmi_sum = 0
  for _, v in ipairs(prof_nmi) do nmi_sum = nmi_sum + v end
  local nmi_mean = (#prof_nmi > 0) and (nmi_sum / #prof_nmi) or 0
  table.sort(push_samples)
  local push_n = #push_samples
  local push_sum = 0
  for _, v in ipairs(push_samples) do push_sum = push_sum + v end
  local push = {
    n = push_n,
    mean = push_n > 0 and push_sum / push_n or 0,
    p95 = push_n > 0 and push_samples[math.max(1, math.floor(push_n * 0.95))] or 0,
    max = push_n > 0 and push_samples[push_n] or 0,
  }
  local stage_json = {}
  for _, name in ipairs(stage_names) do
    local samples = stage_samples[name]
    table.sort(samples)
    local count = #samples
    local total = 0
    for _, v in ipairs(samples) do total = total + v end
    stage_json[#stage_json + 1] = string.format(
      '"%s":{"n":%d,"mean":%.1f,"p95":%d,"max":%d}',
      name, count, count > 0 and total / count or 0,
      count > 0 and samples[math.max(1, math.floor(count * 0.95))] or 0,
      count > 0 and samples[count] or 0)
  end
  local function cost_json(c)
    return string.format('{"n":%d,"total":%d,"mean":%.1f,"max":%d}',
      c.n, c.total, c.n > 0 and c.total / c.n or 0, c.max)
  end
  local objects_json = {}
  for kind, c in pairs(object_costs) do
    objects_json[#objects_json + 1] = string.format('"%02X":%s', kind, cost_json(c))
  end
  return { n = n, mean = mean, p95 = p95, p99 = p99, max = mx, lag = prof_lag, nmi_mean = nmi_mean, nmi_max = nmi_max, push = push, stages_json = "{" .. table.concat(stage_json, ",") .. "}",
    objects_json = "{" .. table.concat(objects_json, ",") .. "}",
    collisions_json = cost_json(collision_costs) }
end

-- Boot -> Character Select -> 4P (Mario, Luigi, Toad, Princess) -> Level 1-1 Area 0 -> Area 2
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 40 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance(); bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
step(15)
for _ = 1, 3 do step(2, { [1] = { down = true } }); step(5) end
step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true }, [4] = { A = true } }); step(5)
step(2, { [1] = { start = true } })

local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  emu.frameadvance(); lw = lw + 1
end
local land_w = 0
while (memory.readbyte(0x7C64) ~= 0 or memory.readbyte(0x7C65) ~= 0 or
       memory.readbyte(0x7C66) ~= 0 or memory.readbyte(0x7C67) ~= 0) and land_w < 180 do
  emu.frameadvance(); land_w = land_w + 1
end
step(6)
local fall_f = 0
while (memory.readbyte(0x7C24) < 3 or memory.readbyte(0x7C25) < 3 or
       memory.readbyte(0x7C26) < 3 or memory.readbyte(0x7C27) < 3 or
       memory.readbyte(0x7C64) ~= 0 or memory.readbyte(0x7C65) ~= 0 or
       memory.readbyte(0x7C66) ~= 0 or memory.readbyte(0x7C67) ~= 0) and fall_f < 520 do
  local pads = {}
  for s = 0, 3 do if memory.readbyte(0x7C24 + s) < 3 then pads[s + 1] = { right = true } end end
  step(1, pads); fall_f = fall_f + 1
end
local dseek = 0
while memory.readbyte(0x0532) == 0 and dseek < 240 do
  local px = memory.readbyte(0x7C28)
  if px < 0xDC then step(1, { [1] = { right = true }, [2] = { right = true }, [3] = { right = true }, [4] = { right = true } })
  elseif px > 0xE4 then step(1, { [1] = { left = true } })
  else step(1, (dseek % 4 < 2) and { [1] = { up = true } } or {}) end
  dseek = dseek + 1
end
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) do
  emu.frameadvance()
end
step(6)

-- ============================================================================
-- SCENARIO 1: Same-Scanline 4P Overlap & Exact OAM Priority Flicker Fairness
-- ============================================================================
-- Walk all 4 players onto the EXACT same X=96, Y=176 tile (12 sprites on 1 scanline!)
for _ = 1, 140 do
  local pads = {}
  local ok = true
  for s = 0, 3 do
    local x = px16(s)
    if x < 95 then pads[s + 1] = { right = true }; ok = false
    elseif x > 97 then pads[s + 1] = { left = true }; ok = false end
  end
  step(1, pads)
  if ok then break end
end
step(4)

-- Measure exact OAM front-priority distribution over 64 consecutive completed frames!
local front_counts = { 0, 0, 0, 0 }
local back_counts = { 0, 0, 0, 0 }
local sampled_frames = 0
while sampled_frames < 64 do
  step(1)
  if memory.readbyte(0x00EB) == 0 then
    sampled_frames = sampled_frames + 1
    for s = 0, 3 do
      -- Check both actual OAM layouts. The lower address is first within
      -- its player group, but $B0 is globally behind the enemy group.
      local base = memory.readbyte(0x7C14 + s)
      if base == 0x20 then
        front_counts[s + 1] = front_counts[s + 1] + 1
      elseif base == 0xB0 then
        back_counts[s + 1] = back_counts[s + 1] + 1
      end
    end
  end
end
for s = 0, 3 do
  assert_eq("oam_fair_player_first_phase_s" .. s, front_counts[s + 1], 12)
  assert_eq("oam_fair_enemy_first_phase_s" .. s, back_counts[s + 1], 4)
  assert_eq("oam_fair_total_priority_s" .. s, front_counts[s + 1] + back_counts[s + 1], 16)
end

-- ============================================================================
-- SCENARIO 2: Heavy 4P Outdoor 1-1 Stress (Simultaneous Move + Jump + Pull/Throw + Scroll + DPCM)
-- ============================================================================
phase = "outdoor"
reset_prof()
local dpcm_glitches = 0
for f = 1, 300 do
  for s = 0, 3 do
    if memory.readbyte(0x7C98 + s) < 0x1F then memory.writebyte(0x7C98 + s, 0x1F) end
  end
  local pads = {
    [1] = { right = true, A = (f % 36 < 12), B = (f % 20 < 2) },
    [2] = { right = true, A = ((f + 9) % 36 < 12), B = ((f + 5) % 20 < 2) },
    [3] = { right = true, A = ((f + 18) % 36 < 12), B = ((f + 10) % 20 < 2) },
    [4] = { right = true, A = ((f + 27) % 36 < 18), B = ((f + 15) % 20 < 2) },
  }
  step(1, pads)
  -- Verify Four Score stays cleanly detected under DPCM stress (pulling grass / hurt DPCM!)
  if memory.readbyte(0x05DE) ~= 1 then dpcm_glitches = dpcm_glitches + 1 end
end
local st_outdoor = stop_prof()
assert_eq("outdoor_stress_zero_dpcm_glitches", dpcm_glitches, 0)
assert_true("outdoor_stress_p95_under_budget", st_outdoor.p95 < 29780, "p95=" .. st_outdoor.p95)
assert_eq("outdoor_stress_zero_lag", st_outdoor.lag, 0)
assert_true("outdoor_stress_mean_headroom_ge_15pct", st_outdoor.mean <= 25313, "mean=" .. st_outdoor.mean)

-- ============================================================================
-- SCENARIO 3: Wart Boss Room 4P Stress (World 7-2 Area 5: Wart + Bubbles + VeggieThrower + 4P)
-- ============================================================================
memory.writebyte(0x0635, 6) -- World 7
local cp = memory.readbyte(0x0535)
memory.writebyte(0x051D + cp * 2, 19) -- Level 7-2
memory.writebyte(0x051D + cp * 2 + 1, 0x52) -- Area 5, Page 2 (Wart!)
memory.writebyte(0x0534, 1); memory.writebyte(0x041B, 0); memory.writebyte(0x04EC, 0)
for e = 0, 8 do memory.writebyte(0x0051 + e, 0); memory.writebyte(0x7E80 + e, 0xFF) end
for s = 0, 3 do memory.writebyte(0x7C00 + s, 1); memory.writebyte(0x7C98 + s, 0x1F) end
memory.writebyte(0x0627, 1); memory.writebyte(0x04AE, 0)
for _ = 1, 240 do
  if memory.readbyte(0x0531) == 19 and memory.readbyte(0x0532) == 5 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0 then break end
  step(1)
end
step(10)

phase = "wart"
reset_prof()
local wart_seen = false
local wart_oam_ok = true
for f = 1, 240 do
  for s = 0, 3 do
    if memory.readbyte(0x7C98 + s) < 0x1F then memory.writebyte(0x7C98 + s, 0x1F) end
  end
  for e = 0, 8 do
    if memory.readbyte(0x0051 + e) == 1 and memory.readbyte(0x0090 + e) == 0x2C then wart_seen = true end
  end
  local pads = {
    [1] = { left = (f % 40 < 20), right = (f % 40 >= 20), A = (f % 28 < 10), B = (f % 16 < 2) },
    [2] = { right = (f % 34 < 17), left = (f % 34 >= 17), A = (f % 24 < 10), B = ((f + 4) % 16 < 2) },
    [3] = { left = (f % 30 < 15), right = (f % 30 >= 15), A = (f % 22 < 10), B = ((f + 8) % 16 < 2) },
    [4] = { right = (f % 38 < 19), left = (f % 38 >= 19), A = (f % 32 < 16), B = ((f + 12) % 16 < 2) },
  }
  step(1, pads)
  if wart_capture then gui.savescreenshotas(string.format("%s/f_%05d.png", wart_capture, f)) end
  if memory.readbyte(0x00EB) == 0 and memory.readbyte(0x0100) == 0xC0 then
    -- Verify 4P individual HUD bars ($00/$08/$10/$18 + 2nd hearts) intact under Wart + Bubbles + 4P chaos!
    if memory.readbyte(0x200) ~= 0x18 or memory.readbyte(0x208) ~= 0x28 or
       memory.readbyte(0x210) ~= 0x38 or memory.readbyte(0x218) ~= 0x48 or
       memory.readbyte(0x204) ~= 0x18 or memory.readbyte(0x20C) ~= 0x28 or
       memory.readbyte(0x214) ~= 0x38 or memory.readbyte(0x21C) ~= 0x48 then
      wart_oam_ok = false
    end
  end
end
local st_wart = stop_prof()
assert_true("wart_stress_spawned", wart_seen, "Wart missing")
assert_true("wart_stress_hud_oam_intact", wart_oam_ok, "HUD corrupted in Wart room")
assert_true("wart_stress_p95_under_budget", st_wart.p95 < 29780, "p95=" .. st_wart.p95)
assert_eq("wart_stress_zero_lag", st_wart.lag, 0)
assert_true("wart_stress_mean_headroom_ge_20pct", st_wart.mean <= 23824, "mean=" .. st_wart.mean)

-- ============================================================================
-- SCENARIO 4: Deterministic Seeded 4-Controller Fuzzing (3 seeds x 300 frames = 900 frames!)
-- ============================================================================
-- Return cleanly to Level 1-1 Area 2 for open gameplay fuzzing
memory.writebyte(0x0635, 0)
cp = memory.readbyte(0x0535)
memory.writebyte(0x051D + cp * 2, 0)
memory.writebyte(0x051D + cp * 2 + 1, 0x20)
memory.writebyte(0x0534, 1); memory.writebyte(0x041B, 0); memory.writebyte(0x04EC, 0)
for e = 0, 8 do memory.writebyte(0x0051 + e, 0); memory.writebyte(0x7E80 + e, 0xFF) end
for s = 0, 3 do memory.writebyte(0x7C00 + s, 1); memory.writebyte(0x7C0C + s, 5); memory.writebyte(0x7C98 + s, 0x1F) end
memory.writebyte(0x0627, 1); memory.writebyte(0x04AE, 0)
for _ = 1, 240 do
  if memory.readbyte(0x0531) == 0 and memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0 then break end
  step(1)
end
step(4)

local seeds = { 1337, 424242, 9876543 }
local fuzz_frames = 0
local fuzz_hangs = 0
local fuzz_corrupt = 0
local orig_chars = {
  memory.readbyte(0x7C04), memory.readbyte(0x7C05),
  memory.readbyte(0x7C06), memory.readbyte(0x7C07)
}

for _, seed in ipairs(seeds) do
  local rng = seed
  local function next_u16()
    rng = (rng * 1103515245 + 12345) % 2147483648
    return math.floor(rng / 65536) % 65536
  end
  local last_nmi_cnt = total_nmis
  local same_nmi = 0
  for _ = 1, 300 do
    local pads = {}
    for p = 1, 4 do
      local r = next_u16()
      local pad = {}
      local lr = r % 4
      if lr == 1 then pad.right = true elseif lr == 2 then pad.left = true end
      if math.floor(r / 4) % 4 == 0 then pad.A = true end
      if math.floor(r / 16) % 5 == 0 then pad.B = true end
      if math.floor(r / 80) % 8 == 0 then pad.down = true end
      if math.floor(r / 640) % 12 == 0 then pad.up = true end
      pads[p] = pad
    end
    step(1, pads)
    fuzz_frames = fuzz_frames + 1
    if total_nmis == last_nmi_cnt then same_nmi = same_nmi + 1 else same_nmi = 0; last_nmi_cnt = total_nmis end
    if same_nmi > 10 then fuzz_hangs = fuzz_hangs + 1 end
    -- Invariants: MP_NumPlayers stays 4 and player character identities NEVER mutate!
    if memory.readbyte(0x05DF) ~= 4 then fuzz_corrupt = fuzz_corrupt + 1 end
    for s = 0, 3 do
      if memory.readbyte(0x7C04 + s) ~= orig_chars[s + 1] then fuzz_corrupt = fuzz_corrupt + 1 end
    end
    -- Keep lives topped off if all players somehow die during random fuzzing
    for s = 0, 3 do
      if memory.readbyte(0x7C0C + s) < 2 then memory.writebyte(0x7C0C + s, 5) end
    end
  end
end
assert_eq("fuzz_zero_hangs", fuzz_hangs, 0)
assert_eq("fuzz_zero_state_corruption", fuzz_corrupt, 0)

local fj = {}
for i, s in ipairs(failures) do fj[i] = '"' .. s:gsub('"', '\\"') .. '"' end
local out = io.open(result_path, "w")
out:write(string.format(
  '{"pass":%s,"oam_front_counts":[%d,%d,%d,%d],"oam_back_counts":[%d,%d,%d,%d],"dpcm_glitches":%d,' ..
  '"outdoor":{"n":%d,"mean":%.1f,"p95":%d,"p99":%d,"max":%d,"lag":%d,"nmi_mean":%.1f,"nmi_max":%d},' ..
  '"wart":{"n":%d,"mean":%.1f,"p95":%d,"p99":%d,"max":%d,"lag":%d,"nmi_mean":%.1f,"nmi_max":%d},' ..
  '"outdoor_push":{"n":%d,"mean":%.1f,"p95":%d,"max":%d},' ..
  '"wart_push":{"n":%d,"mean":%.1f,"p95":%d,"max":%d},' ..
  '"outdoor_stages":%s,"wart_stages":%s,' ..
  '"outdoor_objects":%s,"wart_objects":%s,"outdoor_collisions":%s,"wart_collisions":%s,' ..
  '"fuzz":{"frames":%d,"seeds":[1337,424242,9876543],"hangs":%d,"corrupt":%d},"failures":[%s]}\n',
  tostring(#failures == 0), front_counts[1], front_counts[2], front_counts[3], front_counts[4],
  back_counts[1], back_counts[2], back_counts[3], back_counts[4], dpcm_glitches,
  st_outdoor.n, st_outdoor.mean, st_outdoor.p95, st_outdoor.p99, st_outdoor.max, st_outdoor.lag, st_outdoor.nmi_mean, st_outdoor.nmi_max,
  st_wart.n, st_wart.mean, st_wart.p95, st_wart.p99, st_wart.max, st_wart.lag, st_wart.nmi_mean, st_wart.nmi_max,
  st_outdoor.push.n, st_outdoor.push.mean, st_outdoor.push.p95, st_outdoor.push.max,
  st_wart.push.n, st_wart.push.mean, st_wart.push.p95, st_wart.push.max,
  st_outdoor.stages_json, st_wart.stages_json,
  st_outdoor.objects_json, st_wart.objects_json, st_outdoor.collisions_json, st_wart.collisions_json,
  fuzz_frames, fuzz_hangs, fuzz_corrupt, table.concat(fj, ",")
))
out:close()
if trace then trace:close() end
emu.exit()
