#!/usr/bin/env python3
"""Inspect the existing player OAM ownership before and after world rendering."""
from pathlib import Path
import csv
from collections import Counter
import re
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.profiling.emulator_runner import run_fceux_json
from tools.profiling.source_reference import require_source_rom

def main():
    require_source_rom()
    rom = Path(sys.argv[1]).resolve()
    out = Path(sys.argv[2]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    lst = (ROOT / "build/work/output.lst").read_text(errors="ignore")
    render = [int(a, 16)+3 for a in re.findall(r"([0-9A-F]{5})\s+20\s+[0-9A-F]{2}\s+[0-9A-F]{2}\s+JSR MP_RenderAllPlayers\s*$", lst, re.M)]
    world = [int(a,16)+3 for a in re.findall(r"([0-9A-F]{5})\s+20\s+[0-9A-F]{2}\s+[0-9A-F]{2}\s+JSR AreaMainRoutine\s*$", lst,re.M)]
    assert render and world
    audit = r"""
local audit=assert(io.open(os.getenv("M2_CFG_AUDIT_CSV"),"w"))
audit:write("event,frame,level,area,slot,char,anim,direction,base,topL,topR,bodyL,bodyR,attrTop,attrBody,bank,size,active,attrRight,bytes_changed\n")
local saved={}
local counter=0
local function row(event,s,b,changed)
 audit:write(string.format("%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d\n",event,counter,
 memory.readbyte(0x0531),memory.readbyte(0x0532),s,memory.readbyte(0x7C04+s),
 memory.readbyte(0x7C7C+s),memory.readbyte(0x7C74+s),b,
 memory.readbyte(0x201+b),memory.readbyte(0x205+b),memory.readbyte(0x209+b),memory.readbyte(0x20D+b),
 memory.readbyte(0x202+b),memory.readbyte(0x20A+b),memory.readbyte(0x06F9),memory.readbyte(0x7C18+s),memory.readbyte(0x7C00+s),memory.readbyte(0x206+b),changed))
end
local function rendered()
 counter=counter+1
 saved={}
 if memory.readbyte(0x05DF)<3 then return end
 for s=0,3 do
  local b=memory.readbyte(0x7C14+s)
  local act=memory.readbyte(0x7C00+s)
  if (act==1 or act==2) and b>=0x20 and b<=0xE0 and b%16==0 then
   local v={}
   for i=0,15 do v[i]=memory.readbyte(0x200+b+i) end
   local vis=v[0]<0xF0 or v[4]<0xF0 or v[8]<0xF0 or v[12]<0xF0
   if vis then saved[s]={base=b,bytes=v}; row("render",s,b,0) end
  end
 end
end
local function world_done()
 for s,v in pairs(saved) do
  local changed=0
  for i=0,15 do if memory.readbyte(0x200+v.base+i)~=v.bytes[i] then changed=changed+1 end end
  row("world_check",s,v.base,changed)
 end
 saved={}
end
"""
    audit += "\n".join(f"memory.registerexec({a},rendered)" for a in render)
    audit += "\n" + "\n".join(f"memory.registerexec({a},world_done)" for a in world)+"\n"
    totals = Counter()
    for scene in ("w11_gameplay","varied_showcase","size_death_showcase","extra_situations"):
        script=(ROOT/"tools/capture"/(scene+".lua")).read_text()
        # Disable only screenshot writes; preserve the input sequence.
        script=re.sub(r"gui\.savescreenshotas\([^\n]*\)", "do end", script)
        script=script.replace("emu.exit()", "audit:close()\nemu.exit()")
        with tempfile.TemporaryDirectory(prefix="m2_oam_audit_") as tmp:
            p=Path(tmp)/"audit.lua";p.write_text(audit+script)
            info,data=run_fceux_json(rom,p,fourscore=True,timeout_s=120,
                config={"audit_csv":str(out/(scene+".csv"))})
        print(scene,info["returncode"],data,flush=True)
        if info["returncode"] or info["timed_out"] or not data.get("pass"):
            raise RuntimeError(info)
        with (out/(scene+".csv")).open() as stream:
            for row in csv.DictReader(stream):
                r = {k: int(v) for k, v in row.items() if k != "event"}
                if row["event"] == "world_check":
                    totals["world_checked"] += 1
                    if r["bytes_changed"]:
                        totals["world_changed"] += 1
                    continue
                totals["rendered"] += 1
                if r["active"] == 2:
                    base = 16*r["char"]
                    assert 0xA0 <= r["bank"] <= 0xF0, row
                    assert ((r["bank"]-0xA0)//(3**r["char"]))%3 == 2, row
                    assert r["topL"] == r["topR"] == base, row
                    assert r["bodyL"] == r["bodyR"] == base+2, row
                    assert r["attrTop"] == r["attrBody"], row
                    assert r["attrTop"] & 0xC0 == 0 and r["attrRight"] & 0xC0 == 0x40, row
                    totals[f"death_char_{r['char']}"] += 1
                elif r["size"] == 1:
                    assert 0xA0 <= r["bank"] <= 0xF0, row
                    assert ((r["bank"]-0xA0)//(3**r["char"]))%3 == 1, row
                    totals[f"small_char_{r['char']}"] += 1
    print(dict(totals))
    assert totals["world_checked"] > 0
    assert totals["world_changed"] == 0
    assert all(totals[f"death_char_{c}"] > 0 for c in range(4))
    assert all(totals[f"small_char_{c}"] > 0 for c in range(4))
if __name__ == "__main__": main()
