-- Automated Milestone M5B Exhaustive 64-Assignment / 456-Directed-Relation Matrix (FCEUX)
-- Tests ALL 64 distinct ordered player/character assignments:
--   - 1P:  4 assignments (0 pairs -> verifies solo B never false-triggers player carry)
--   - 2P: 12 assignments x  2 directed relations =  24 relations
--   - 3P: 24 assignments x  6 directed relations = 144 relations
--   - 4P: 24 assignments x 12 directed relations = 288 relations
--   TOTAL = 64 assignments, 456 directed (carrier -> target) relations!
-- Driven via M2_MATRIX_MODE = "1p" | "2p" | "3p" | "4p" so each mode boots cleanly
-- through genuine Title Screen -> Character Select with real CHR bank mode & real pads!

emu.speedmode("maximum")

local mode = os.getenv("M2_CFG_MATRIX_MODE") or os.getenv("M2_MATRIX_MODE") or "4p"
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_4p_m5b_matrix.json"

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

local A_ACTIVE = 0x7C00
local A_CHAR   = 0x7C04
local A_CTRL   = 0x7C08
local A_XHI    = 0x7C20
local A_YHI    = 0x7C24
local A_XLO    = 0x7C28
local A_YLO    = 0x7C2C
local A_STATE  = 0x7C48
local A_INAIR  = 0x7C64
local A_HOLD   = 0x7C70
local A_ANIM   = 0x7C7C
local A_CKIND  = 0x7EB0
local A_CSLOT  = 0x7EB4
local A_CBY    = 0x7EB8
local A_LTIMER = 0x7EBC
local A_RANIM  = 0x7EC8
local A_RCD    = 0x7ECC
local A_THROWN = 0x7ED0

local function px16(s) return memory.readbyte(A_XHI + s) * 256 + memory.readbyte(A_XLO + s) end
local function py16(s)
  local hi = memory.readbyte(A_YHI + s)
  if hi >= 128 then hi = hi - 256 end
  return hi * 256 + memory.readbyte(A_YLO + s)
end

-- Generate all ordered k-permutations of {0, 1, 2, 3}
local function k_perms(k)
  local out = {}
  local used = {}
  local cur = {}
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

-- 1. Real boot: Title Screen -> Character Select -> n_players -> Level 1-1 Area 0 flat floor
local bf = 0
while memory.readbyte(0x06F3) == 0 and bf < 400 do
  if bf > 40 and (bf % 16 == 0 or bf % 16 == 1) then joypad.set(1, { start = true }) end
  emu.frameadvance(); bf = bf + 1
end
local cw = 0
while memory.readbyte(0x0609) ~= 0x02 and cw < 200 do emu.frameadvance(); cw = cw + 1 end
step(15)
for _ = 1, n_players - 1 do step(2, { [1] = { down = true } }); step(5) end
local confirm_pads = {}
for p = 1, n_players do confirm_pads[p] = { A = true } end
step(2, confirm_pads); step(5)
step(2, { [1] = { start = true } })

local lw = 0
while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
  emu.frameadvance(); lw = lw + 1
end
-- 1. First land cleanly from initial sky drop onto Area 0 Page 0 ledge!
local land_w = 0
while land_w < 180 do
  local ok = true
  for s = 0, n_players - 1 do
    if memory.readbyte(A_INAIR + s) ~= 0 then ok = false end
  end
  if ok then break end
  emu.frameadvance(); land_w = land_w + 1
end
step(8)

-- 2. Walk all active players down the Area 0 shaft onto the flat solid floor of Page 3 (no holes!)
local fall_f = 0
while fall_f < 520 do
  local all_bottom = true
  local pads = {}
  for s = 0, n_players - 1 do
    if memory.readbyte(A_YHI + s) < 3 or memory.readbyte(A_INAIR + s) ~= 0 then
      all_bottom = false
      if memory.readbyte(A_YHI + s) < 3 then pads[s + 1] = { right = true } end
    end
  end
  if all_bottom then break end
  step(1, pads); fall_f = fall_f + 1
end
step(10)
-- Save clean grounded state on Page 3 solid floor (X=24..220 all solid ground, zero scroll locks!)
local base_state = savestate.object()
savestate.save(base_state)

local assignments_tested = 0
local relations_tested = 0
local relations_passed = 0

for ai, perm in ipairs(perms) do
  savestate.load(base_state)
  -- Assign exact character permutation to slots 0..n_players-1
  for s = 0, n_players - 1 do
    memory.writebyte(A_CHAR + s, perm[s + 1])
  end
  if n_players == 1 then
    memory.writebyte(0x008F, perm[1]) -- CurrentCharacter
    step(2, { [1] = { B = true } })
    step(6)
    if memory.readbyte(A_CKIND + 0) ~= 0 or memory.readbyte(A_CBY + 0) ~= 0xFF then
      fail(string.format("1P_c%d_false_carry", perm[1]))
    end
    assignments_tested = assignments_tested + 1
  else
    -- Sync 2P combo bank metadata if 2P mode
    if n_players == 2 then
      local a, b = perm[1], perm[2]
      if a > b then a, b = b, a end
      memory.writebyte(0x7EAC, a)
      memory.writebyte(0x7EAD, b)
    end
    local perm_state = savestate.object()
    savestate.save(perm_state)

    for c = 0, n_players - 1 do
      for t = 0, n_players - 1 do
        if c ~= t then
          savestate.load(perm_state)
          relations_tested = relations_tested + 1
          -- Place C and T together at X=112 on Area 0 floor; place other slots out of reach!
          local base_y_hi = memory.readbyte(A_YHI + 0)
          local base_y_lo = memory.readbyte(A_YLO + 0)
          memory.writebyte(A_XLO + c, 112); memory.writebyte(A_YHI + c, base_y_hi); memory.writebyte(A_YLO + c, base_y_lo)
          memory.writebyte(A_XLO + t, 112); memory.writebyte(A_YHI + t, base_y_hi); memory.writebyte(A_YLO + t, base_y_lo)
          local bx = 44
          for o = 0, n_players - 1 do
            if o ~= c and o ~= t then
              memory.writebyte(A_XLO + o, bx); bx = 188
            end
          end
          step(2)

          local ok = true
          local tag = string.format("%dp_a%d_%d(c%d)->%d(c%d)", n_players, ai, c, perm[c+1], t, perm[t+1])

          -- 1. Genuine B press on C's controller -> Lift!
          step(2, { [c + 1] = { B = true } })
          if memory.readbyte(A_CKIND + c) ~= 2 or memory.readbyte(A_CSLOT + c) ~= t or memory.readbyte(A_CBY + t) ~= c then
            fail(tag .. "_lift_failed"); ok = false
          end

          -- 2. Wait for authentic lift animation completion
          local w = 0
          while memory.readbyte(A_STATE + c) == 2 and w < 55 do step(1); w = w + 1 end
          for _ = 1, 15 do if memory.readbyte(A_INAIR + c) == 0 then break end; step(1) end

          -- 3. Carrier walks right + carried player resists with Left -> verify tracking + feet kick!
          local cx0 = px16(c)
          local saw_kick = false
          for f = 1, 10 do
            step(1, { [c + 1] = { right = true }, [t + 1] = { left = true } })
            if memory.readbyte(A_RANIM + t) > 0 and memory.readbyte(A_ANIM + t) == 0 then saw_kick = true end
          end
          if px16(c) <= cx0 + 2 or px16(t) ~= px16(c) or not (py16(t) < py16(c) - 16) then
            fail(tag .. "_track_failed"); ok = false
          end
          if not saw_kick then
            fail(tag .. "_resist_kick_failed"); ok = false
          end

          -- 4. Genuine B press on C's controller -> Throw!
          step(2, { [c + 1] = { B = true, right = true } })
          if memory.readbyte(A_CKIND + c) ~= 0 or memory.readbyte(A_CSLOT + c) ~= 0xFF or
             memory.readbyte(A_CBY + t) ~= 0xFF or memory.readbyte(A_HOLD + c) ~= 0 or
             memory.readbyte(A_RCD + t) == 0 then
            fail(tag .. "_throw_failed"); ok = false
          end
          step(12)
          if px16(t) <= px16(c) + 4 then
            fail(tag .. "_throw_arc_failed"); ok = false
          end

          if ok then relations_passed = relations_passed + 1 end
        end
      end
    end
    assignments_tested = assignments_tested + 1
  end
end

local function jstr(s) return '"' .. tostring(s):gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
local f = assert(io.open(result_path, "w"))
f:write("{\n")
f:write(string.format('  "mode": %s,\n', jstr(mode)))
f:write(string.format('  "pass": %s,\n', (#failures == 0) and "true" or "false"))
f:write(string.format('  "assignments_tested": %d,\n', assignments_tested))
f:write(string.format('  "relations_tested": %d,\n', relations_tested))
f:write(string.format('  "relations_passed": %d,\n', relations_passed))
f:write('  "failures": [')
for i, msg in ipairs(failures) do
  if i > 1 then f:write(", ") end
  f:write(jstr(msg))
end
f:write("]\n}\n")
f:close()
emu.exit()
