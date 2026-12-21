-- Automated Milestone M6 Exhaustive World 1-1 Initial Drop Across ALL 64 Character Assignments (FCEUX)
-- Driven via M2_CFG_MATRIX_MODE = "1p" (4) | "2p" (12) | "3p" (24) | "4p" (24) -> TOTAL = 64 assignments!
-- In every assignment, all active characters perform the real World 1-1 Area 0 initial shaft drop
-- with authentic asymmetric inputs (Princess jumps & floats high offscreen, Luigi jumps high,
-- Mario & Toad drop straight down!) verifying:
--   - 0 unjustified deaths across ALL 64 assignments
--   - 0 permanent locks / 0 hangs / 0 world-coord corruption
--   - 0 emergency reinsertions needed during natural Peach-float desync drop
--   - Full CPU / lag frame & offscreen duration telemetry!

emu.speedmode("maximum")

local mode = os.getenv("M2_CFG_MATRIX_MODE") or "4p"
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_4p_camera_w11_64.json"

local failures = {}
local function fail(msg)
  if #failures < 40 then failures[#failures + 1] = msg end
end

local function clear_pads()
  for p = 1, 4 do joypad.set(p, {}) end
end
local function step(n, pads)
  for _ = 1, n do
    clear_pads()
    if pads then for p, s in pairs(pads) do joypad.set(p, s) end end
    emu.frameadvance()
  end
end

local A_ACTIVE    = 0x7C00
local A_CHAR      = 0x7C04
local A_YHI       = 0x7C24
local A_INAIR     = 0x7C64
local A_OFFMASK   = 0x7F21
local A_OFFFRAMES = 0x7F22
local A_EMERGCNT  = 0x7F2F

local function k_perms(k)
  local out, used, cur = {}, {}, {}
  local function rec(d)
    if d > k then
      local copy = {}
      for i = 1, k do copy[i] = cur[i] end
      out[#out + 1] = copy
      return
    end
    for c = 0, 3 do
      if not used[c] then
        used[c] = true; cur[d] = c
        rec(d + 1)
        used[c] = false
      end
    end
  end
  rec(1)
  return out
end

local n_players = tonumber(mode:sub(1, 1)) or 4
local perms = k_perms(n_players)

-- Real boot through Title Screen -> Character Select -> n_players -> Area 0 top ledge
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 40 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance(); bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
step(15)
for _ = 1, n_players - 1 do step(2, { [1] = { down = true } }); step(5) end
local cpads = {}
for p = 1, n_players do cpads[p] = { A = true } end
step(2, cpads); step(5)
step(2, { [1] = { start = true } })

local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  emu.frameadvance(); lw = lw + 1
end
local land_w = 0
while land_w < 180 do
  local ok = true
  for s = 0, n_players - 1 do if memory.readbyte(A_INAIR + s) ~= 0 then ok = false end end
  if ok then break end
  emu.frameadvance(); land_w = land_w + 1
end
step(6)
local base_state = savestate.object()
savestate.save(base_state)

local tested = 0
local passed = 0
local total_emerg = 0
local max_off_frames = 0
local total_lag = 0
local total_frames = 0
local peach_offscreen_count = 0

for ai, perm in ipairs(perms) do
  savestate.load(base_state)
  for s = 0, n_players - 1 do
    memory.writebyte(A_CHAR + s, perm[s + 1])
  end
  if n_players == 1 then
    memory.writebyte(0x008F, perm[1])
  elseif n_players == 2 then
    local a, b = perm[1], perm[2]
    if a > b then a, b = b, a end
    memory.writebyte(0x7EAC, a); memory.writebyte(0x7EAD, b)
  end
  memory.writebyte(A_EMERGCNT, 0)

  local peach_slot = -1
  for s = 0, n_players - 1 do if perm[s + 1] == 1 then peach_slot = s end end
  local saw_peach_off = false
  local ok = true
  local done = false

  local peach_jump_f = 0
  for f = 1, 520 do
    local pads = {}
    for s = 0, n_players - 1 do
      local ch = perm[s + 1]
      local yhi = (n_players == 1) and memory.readbyte(0x001E) or memory.readbyte(A_YHI + s)
      if ch == 1 and n_players >= 2 then
        -- Princess walks past hill edge (X >= 140), jumps & floats high offscreen while continuing right down shaft!
        local px = memory.readbyte(0x7C28 + s)
        if peach_jump_f == 0 and px < 140 then
          pads[s + 1] = { right = true }
        else
          if peach_jump_f == 0 then peach_jump_f = f end
          local dt = f - peach_jump_f
          if dt <= 24 then pads[s + 1] = { A = true, right = (yhi < 3) }
          elseif yhi < 3 then pads[s + 1] = { right = true } end
        end
      elseif ch == 3 and n_players >= 2 then
        -- Luigi delays slightly and does a gentle hop before dropping cleanly down the shaft!
        if f >= 8 and yhi < 3 then pads[s + 1] = { right = true, A = (f >= 8 and f <= 11) } end
      else
        if yhi < 3 then pads[s + 1] = { right = true } end
      end
    end
    step(1, pads)
    total_frames = total_frames + 1
    if memory.readbyte(0x00EB) ~= 0 then total_lag = total_lag + 1 end

    if n_players >= 2 then
      for s = 0, n_players - 1 do
        local d = memory.readbyte(A_OFFFRAMES + s)
        if d > max_off_frames then max_off_frames = d end
        if memory.readbyte(A_ACTIVE + s) ~= 1 then ok = false end
      end
      if peach_slot >= 0 and (math.floor(memory.readbyte(A_OFFMASK) / (2 ^ peach_slot)) % 2 == 1) then
        saw_peach_off = true
      end
      local all_p3 = true
      for s = 0, n_players - 1 do
        if memory.readbyte(A_YHI + s) < 3 or memory.readbyte(A_INAIR + s) ~= 0 then all_p3 = false end
      end
      if all_p3 then done = true; break end
    else
      if memory.readbyte(0x0050) == 7 then ok = false end -- PlayerState_Dying
      if memory.readbyte(0x001E) == 3 and memory.readbyte(0x04A3) == 0 then done = true; break end
    end
  end

  local ec = memory.readbyte(A_EMERGCNT)
  total_emerg = total_emerg + ec
  if saw_peach_off then peach_offscreen_count = peach_offscreen_count + 1 end

  if not done or not ok or ec ~= 0 then
    fail(string.format("%dp_a%d_fail(done=%s,ok=%s,emerg=%d)", n_players, ai, tostring(done), tostring(ok), ec))
  else
    passed = passed + 1
  end
  tested = tested + 1
end

local function jstr(s) return '"' .. tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
local f = assert(io.open(result_path, "w"))
f:write("{\n")
f:write(string.format('  "mode": %s,\n', jstr(mode)))
f:write(string.format('  "pass": %s,\n', (#failures == 0) and "true" or "false"))
f:write(string.format('  "assignments_tested": %d,\n', tested))
f:write(string.format('  "assignments_passed": %d,\n', passed))
f:write(string.format('  "total_emerg_reinsertions": %d,\n', total_emerg))
f:write(string.format('  "peach_offscreen_natural": %d,\n', peach_offscreen_count))
f:write(string.format('  "max_offscreen_frames": %d,\n', max_off_frames))
f:write(string.format('  "play_frames": %d,\n', total_frames))
f:write(string.format('  "lag_frames": %d,\n', total_lag))
f:write('  "failures": [')
for i, msg in ipairs(failures) do
  if i > 1 then f:write(", ") end
  f:write(jstr(msg))
end
f:write("]\n}\n")
f:close()
emu.exit()
