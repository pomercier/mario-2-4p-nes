-- Automated vanilla/solo SMB2 baseline & regression harness for FCEUX.
-- Boots from power-on, selects target character (0=Mario, 1=Princess, 2=Toad, 3=Luigi),
-- enters Level 1-1, runs a deterministic input sequence (drop -> walk -> jump -> float -> crouch-jump -> walk),
-- records semantic game states and exact 6502 CPU cycle timings per frame.

emu.speedmode("maximum")

local target_char = tonumber(os.getenv("M2_CFG_CHAR_ID") or "0")
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/baseline_solo.json"
local addr_nmi = tonumber(os.getenv("M2_CFG_ADDR_NMI") or "0xEB94")
local addr_nmi_exit = tonumber(os.getenv("M2_CFG_ADDR_NMI_EXIT") or "0xEC67")
local addr_wait_nmi = tonumber(os.getenv("M2_CFG_ADDR_WAIT_NMI") or "0xEAB1")

-- Right-presses from Mario(0) to reach each character on vanilla char select:
-- Order left->right: Mario(0), Luigi(3), Toad(2), Princess(1)
local right_presses_map = { [0] = 0, [3] = 1, [2] = 2, [1] = 3 }
local needed_rights = right_presses_map[target_char] or 0

-- Exact cycle profiler hooks
local last_nmi_start = 0
local last_nmi_cycles = 0
local frame_work_cycles = 0
local frame_had_wait = false
local lag_frames = 0
local profiling_active = false

local work_samples = {}
local nmi_samples = {}
local trace_samples = {}

memory.registerexec(addr_nmi, function()
  local c = debugger.getcyclescount()
  if profiling_active then
    if not frame_had_wait and last_nmi_start > 0 then
      -- Game loop did not reach WaitForNMI before next NMI -> true lag frame!
      lag_frames = lag_frames + 1
      work_samples[#work_samples + 1] = c - last_nmi_start
    end
    frame_had_wait = false
  end
  last_nmi_start = c
end)

memory.registerexec(addr_nmi_exit, function()
  local c = debugger.getcyclescount()
  last_nmi_cycles = c - last_nmi_start
  if profiling_active then
    nmi_samples[#nmi_samples + 1] = last_nmi_cycles
  end
end)

memory.registerexec(addr_wait_nmi, function()
  if profiling_active and not frame_had_wait and last_nmi_start > 0 then
    local c = debugger.getcyclescount()
    frame_work_cycles = c - last_nmi_start
    work_samples[#work_samples + 1] = frame_work_cycles
    frame_had_wait = true
  end
end)

local function step(n, pad1)
  for _ = 1, n do
    if pad1 then
      joypad.set(1, pad1)
    end
    emu.frameadvance()
  end
end

-- 1. Boot through title screen -> character select
-- GameMilestoneCounter ($06F3): 0 = Title, 1 = Gameplay/CharSelect
local boot_frames = 0
while memory.readbyte(0x06F3) == 0 and boot_frames < 400 do
  if boot_frames > 40 and (boot_frames % 16 == 0 or boot_frames % 16 == 1) then
    joypad.set(1, { start = true })
  end
  emu.frameadvance()
  boot_frames = boot_frames + 1
end

-- Wait until character select is ready (StackArea $0100 == $40 Menu, MusicPlaying1 $0609 == $02)
local menu_wait = 0
while memory.readbyte(0x0609) ~= 0x02 and menu_wait < 200 do
  emu.frameadvance()
  menu_wait = menu_wait + 1
end
step(15)

-- 2. Select target character
for _ = 1, needed_rights do
  step(3, { right = true })
  step(12)
end
local selected_char = memory.readbyte(0x008F)

-- Confirm character with A
step(4, { A = true })

-- 3. Wait until Level 1-1 gameplay is active (StackArea $0100 == $C0, GameMode $04EC == 0, AreaInitialized $04AE == 1)
local load_frames = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and load_frames < 600 do
  emu.frameadvance()
  load_frames = load_frames + 1
end

-- Wait for initial drop onto ground in 1-1 Area 0 (vertical drop area -> door -> outdoor 1-1)
-- Actually 1-1 starts in Area 0 (vertical shaft with door at bottom)! Let's profile both Area 0 and outdoor 1-1!
local drop_frames = 0
while memory.readbyte(0x0099) ~= 0 and drop_frames < 180 do
  emu.frameadvance()
  drop_frames = drop_frames + 1
end
step(10)

-- Enable profiling and run deterministic sequence in 1-1 Area 0 (walk right to door, enter door -> 1-1 outdoors!)
-- First test deterministic movement/jump/float/crouch-jump on flat floor in 1-1 Area 0!
profiling_active = true
frame_had_wait = true
local seq_frame = 0
local function rec_step(n, pad1)
  for _ = 1, n do
    if pad1 then joypad.set(1, pad1) end
    emu.frameadvance()
    seq_frame = seq_frame + 1
    if seq_frame % 10 == 0 or seq_frame <= 30 then
      trace_samples[#trace_samples + 1] = string.format(
        '{"f":%d,"xhi":%d,"xlo":%d,"xsub":%d,"yhi":%d,"ylo":%d,"ysub":%d,"vx":%d,"vy":%d,"air":%d,"st":%d,"hp":%d,"char":%d}',
        seq_frame,
        memory.readbyte(0x0014), memory.readbyte(0x0028), memory.readbyte(0x0407),
        memory.readbyte(0x001E), memory.readbyte(0x0032), memory.readbyte(0x0411),
        memory.readbytesigned(0x003C), memory.readbytesigned(0x0046),
        memory.readbyte(0x0099), memory.readbyte(0x0050),
        memory.readbyte(0x04C2), memory.readbyte(0x008F)
      )
    end
  end
end

-- Sequence:
-- (a) Walk right 25 frames
rec_step(25, { right = true })
-- (b) Jump & hold A + right for 55 frames (tests Luigi high jump + Peach float + Mario/Toad arcs)
rec_step(55, { right = true, A = true })
-- (c) Land & settle
rec_step(30, {})
-- (d) Crouch-charge 65 frames then super-jump!
rec_step(65, { down = true })
rec_step(45, { A = true })
rec_step(30, {})
-- (e) Walk left 20 frames (towards door), then press Up to enter door to main horizontal 1-1!
rec_step(20, { left = true })
-- Move to door X ($E0) dynamically and pulse Up (rising edge) so all 4 characters enter the door to Area 2 (outdoor 1-1)!
local door_seek = 0
while memory.readbyte(0x0532) == 0 and door_seek < 300 do
  local px = memory.readbyte(0x0028)
  if memory.readbyte(0x001E) < 3 then
    rec_step(1, { right = true })
  elseif px < 0xDC then
    rec_step(1, { right = true })
  elseif px > 0xE4 then
    rec_step(1, { left = true })
  else
    if door_seek % 4 == 0 then
      rec_step(1, { up = true })
    else
      rec_step(1, {})
    end
  end
  door_seek = door_seek + 1
end

-- Wait for Area 2 (horizontal outdoor 1-1) to finish loading
profiling_active = false
local area2_wait = 0
while not (memory.readbyte(0x0532) == 2 and memory.readbyte(0x04AE) == 1 and memory.readbyte(0x0100) == 0xC0) and area2_wait < 200 do
  emu.frameadvance()
  area2_wait = area2_wait + 1
end

-- Now profile 260 frames of real horizontal scrolling + Shyguys + veggies in 1-1 outdoors (Area 2)!
local reached_outdoor = (memory.readbyte(0x0532) == 2)
if reached_outdoor then
  profiling_active = true
  frame_had_wait = true
  rec_step(50, { right = true })
  rec_step(45, { right = true, A = true })
  rec_step(45, { right = true })
  rec_step(4, { B = true })
  rec_step(35, { right = true })
  rec_step(45, { right = true, A = true })
  rec_step(35, { down = true })
  rec_step(30, { down = true })
  rec_step(45, { A = true })
  profiling_active = false
end

-- Compute stats
table.sort(work_samples)
table.sort(nmi_samples)
local function stats(arr)
  local n = #arr
  if n == 0 then return { n = 0, mean = 0, p95 = 0, p99 = 0, max = 0 } end
  local sum = 0
  for i = 1, n do sum = sum + arr[i] end
  local p95 = arr[math.max(1, math.min(n, math.ceil(n * 0.95)))]
  local p99 = arr[math.max(1, math.min(n, math.ceil(n * 0.99)))]
  return { n = n, mean = sum / n, p95 = p95, p99 = p99, max = arr[n] }
end

local ws = stats(work_samples)
local ns = stats(nmi_samples)

local f = io.open(result_path, "w")
f:write(string.format(
  '{"target_char":%d,"selected_char":%d,"boot_frames":%d,"load_frames":%d,"reached_outdoor":%s,' ..
  '"final_area":%d,"final_xhi":%d,"final_xlo":%d,"final_ylo":%d,"lag_frames":%d,' ..
  '"work_cycles":{"n":%d,"mean":%.1f,"p95":%d,"p99":%d,"max":%d,"headroom_pct_at_max":%.2f},' ..
  '"nmi_cycles":{"n":%d,"mean":%.1f,"p95":%d,"p99":%d,"max":%d},' ..
  '"trace":[%s]}\n',
  target_char, selected_char, boot_frames, load_frames, tostring(reached_outdoor),
  memory.readbyte(0x0532), memory.readbyte(0x0014), memory.readbyte(0x0028), memory.readbyte(0x0032),
  lag_frames,
  ws.n, ws.mean, ws.p95, ws.p99, ws.max, (29780.0 - ws.max) * 100.0 / 29780.0,
  ns.n, ns.mean, ns.p95, ns.p99, ns.max,
  table.concat(trace_samples, ",")
))
f:close()
emu.exit()
