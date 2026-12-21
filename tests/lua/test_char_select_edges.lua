-- Automated Character Select menu edge-case & real level-entry test for mario-2-4p-nes.
-- Tests:
--   Mode "no_fs": verifies 3P/4P are blocked without Four Score, and 2P launches cleanly.
--   Mode "edges_4p": verifies 1->2->3->4 selection, same-frame duplicate-claim rejection,
--     already-taken rejection, B cancel/release, reassignment, Start-before-ready blocking,
--     and real launch into Level 1-1 with non-default permutation [Luigi, Princess, Mario, Toad].

emu.speedmode("maximum")

local mode = os.getenv("M2_CFG_MODE") or "edges_4p"
local result_path = os.getenv("M2_RESULT_PATH") or "/tmp/test_cs.json"

local failures = {}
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

-- Boot past Title Screen to Character Select
local boot_f = 0
while memory.readbyte(0x06F3) == 0 and boot_f < 400 do
  if boot_f > 40 and (boot_f % 16 == 0 or boot_f % 16 == 1) then
    joypad.set(1, { start = true })
  end
  emu.frameadvance()
  boot_f = boot_f + 1
end

local wait_cs = 0
while memory.readbyte(0x0609) ~= 0x02 and wait_cs < 200 do
  emu.frameadvance()
  wait_cs = wait_cs + 1
end
step(15)

if mode == "no_fs" then
  assert_eq("no_fs_detected", memory.readbyte(0x05DE), 0)
  assert_eq("init_numplayers", memory.readbyte(0x05DF), 1)
  -- Press Down -> 2P
  step(2, { [1] = { down = true } }); step(6)
  assert_eq("after_down_1", memory.readbyte(0x05DF), 2)
  -- Press Down again -> must wrap to 1P (cannot select 3P without Four Score!)
  step(2, { [1] = { down = true } }); step(6)
  assert_eq("after_down_2_wrap", memory.readbyte(0x05DF), 1)
  -- Press Up -> must wrap to 2P (not 4P!)
  step(2, { [1] = { up = true } }); step(6)
  assert_eq("after_up_wrap_2p", memory.readbyte(0x05DF), 2)

  -- Confirm P1=Mario(0), P2=Luigi(3) (defaults) and launch with Start
  step(2, { [1] = { A = true }, [2] = { A = true } }); step(6)
  assert_eq("2p_p1_conf", memory.readbyte(0x7E96), 1)
  assert_eq("2p_p2_conf", memory.readbyte(0x7E97), 1)
  step(2, { [1] = { start = true } })

  -- Wait for real Level 1-1 entry
  local lw = 0
  while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
    emu.frameadvance()
    lw = lw + 1
  end
  assert_eq("2p_entered_level", memory.readbyte(0x04AE), 1)
  assert_eq("2p_num_players", memory.readbyte(0x05DF), 2)
  assert_eq("2p_bank_mode", memory.readbyte(0x05E6), 1)
  assert_eq("2p_bank_id_ML", memory.readbyte(0x05E7), 0x82) -- Mario(0)+Luigi(3) -> $82

elseif mode == "edges_4p" then
  assert_eq("fs_detected", memory.readbyte(0x05DE), 1)
  assert_eq("init_num", memory.readbyte(0x05DF), 1)
  -- Cycle 1 -> 2 -> 3 -> 4 via Down
  step(2, { [1] = { down = true } }); step(5)
  assert_eq("count_2", memory.readbyte(0x05DF), 2)
  step(2, { [1] = { down = true } }); step(5)
  assert_eq("count_3", memory.readbyte(0x05DF), 3)
  step(2, { [1] = { down = true } }); step(5)
  assert_eq("count_4", memory.readbyte(0x05DF), 4)

  -- Move P2 left from Luigi(3) to Mario(0) so BOTH P1 & P2 hover Mario(0)
  step(2, { [2] = { left = true } }); step(5)
  assert_eq("p1_cursor_mario", memory.readbyte(0x7E92), 0)
  assert_eq("p2_cursor_mario", memory.readbyte(0x7E93), 0)

  -- SIMULTANEOUS A press on exact same frame by P1 & P2 on Mario(0)!
  step(2, { [1] = { A = true }, [2] = { A = true } }); step(5)
  assert_eq("simul_p1_wins", memory.readbyte(0x7E96), 1)
  assert_eq("simul_p2_rejected", memory.readbyte(0x7E97), 0)
  assert_eq("simul_mario_owner", memory.readbyte(0x7E9A), 0)

  -- P2 tries pressing A again on claimed Mario -> still rejected!
  step(2, { [2] = { A = true } }); step(5)
  assert_eq("reclaim_p2_rejected", memory.readbyte(0x7E97), 0)

  -- P1 presses B to cancel & free Mario!
  step(2, { [1] = { B = true } }); step(5)
  assert_eq("cancel_p1_unconf", memory.readbyte(0x7E96), 0)
  assert_eq("cancel_mario_free", memory.readbyte(0x7E9A), 0xFF)

  -- Now set permutation: P1=Luigi(3), P2=Princess(1), P3=Mario(0), P4=Toad(2)
  -- Current cursors: P1=0(M), P2=0(M), P3=2(T), P4=1(P)
  -- Move: P1 Right->Luigi(3), P2 Left->Princess(1), P3 Right+Right->Mario(0), P4 Left->Toad(2)
  step(2, { [1] = { right = true }, [2] = { left = true }, [3] = { right = true }, [4] = { left = true } }); step(5)
  step(2, { [3] = { right = true } }); step(5)
  assert_eq("perm_c0_luigi", memory.readbyte(0x7E92), 3)
  assert_eq("perm_c1_peach", memory.readbyte(0x7E93), 1)
  assert_eq("perm_c2_mario", memory.readbyte(0x7E94), 0)
  assert_eq("perm_c3_toad",  memory.readbyte(0x7E95), 2)

  -- Confirm only P1, P2, P3 (leave P4 unconfirmed!)
  step(2, { [1] = { A = true }, [2] = { A = true }, [3] = { A = true } }); step(5)
  -- Try Start on P1 -> MUST NOT launch while P4 is unconfirmed!
  step(2, { [1] = { start = true } }); step(15)
  assert_eq("start_blocked_still_menu", memory.readbyte(0x0100), 0x40)

  -- Now P4 confirms Toad(2), then P1 presses Start!
  step(2, { [4] = { A = true } }); step(5)
  assert_eq("p4_confirmed", memory.readbyte(0x7E99), 1)
  step(2, { [1] = { start = true } })

  -- Wait for real Level 1-1 entry!
  local lw = 0
  while not (memory.readbyte(0x0100) == 0xC0 and memory.readbyte(0x04EC) == 0 and memory.readbyte(0x04AE) == 1) and lw < 500 do
    emu.frameadvance()
    lw = lw + 1
  end
  assert_eq("4p_entered_level", memory.readbyte(0x04AE), 1)
  assert_eq("4p_num_players", memory.readbyte(0x05DF), 4)
  assert_eq("4p_current_char_p1", memory.readbyte(0x008F), 3) -- Luigi!
  assert_eq("4p_slot0_char", memory.readbyte(0x7C04), 3)
  assert_eq("4p_slot1_char", memory.readbyte(0x7C05), 1)
  assert_eq("4p_slot2_char", memory.readbyte(0x7C06), 0)
  assert_eq("4p_slot3_char", memory.readbyte(0x7C07), 2)
  assert_eq("4p_bank_mode", memory.readbyte(0x05E6), 2)
  for s = 0, 3 do
    assert_eq("4p_active_slot_" .. s, memory.readbyte(0x7C00 + s), 1)
  end
end

local out = io.open(result_path, "w")
local fj = {}
for i, s in ipairs(failures) do fj[i] = '"' .. s:gsub('"', '\\"') .. '"' end
out:write(string.format('{"pass":%s,"mode":"%s","failures":[%s]}\n', tostring(#failures == 0), mode, table.concat(fj, ",")))
out:close()
emu.exit()
