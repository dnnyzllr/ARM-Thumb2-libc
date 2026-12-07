# runs keil/heap.s in thumb_sim.py and linux/heap.c side by side and makes
# sure they give the same result and the same mcb after every single op
#   python3 tests/heap_s_test.py   (from the repo root)
# covers the driver steps, edge cases, and 40 random runs
import os
import random
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from thumb_sim import ThumbSim  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MCB = 0x20006800


def build_oracle():
    exe = os.path.join(tempfile.gettempdir(), "heap_oracle")
    subprocess.run(["gcc", "-w", "-O1", os.path.join(ROOT, "linux/heap.c"),
                    os.path.join(ROOT, "tests/heap_oracle.c"), "-o", exe], check=True)
    return exe


def run_c(exe, ops):
    text = "".join(f"{o[0]}\n" if o[0] == "i" else
                   f"a {o[1]}\n" if o[0] == "a" else f"f {o[1]:x}\n" for o in ops)
    out = subprocess.run([exe], input=text, capture_output=True, text=True, check=True).stdout
    return out.splitlines()


def mcb_line(sim, res):
    parts = [f"{res:x}"]
    for i in range(512):
        e = sim.ld(MCB + 2 * i, 2)
        if e:
            parts.append(f"{i}:{e:x}")
    return " ".join(parts)


def run_asm(sim, ops):
    lines = []
    for o in ops:
        if o[0] == "i":
            # real sram is junk at reset so fill the mcb with garbage first
            sim.mem[MCB - 0x20000000:MCB - 0x20000000 + 1024] = b"\xa5" * 1024
            res = sim.call("_kinit") and 0
        elif o[0] == "a":
            res = sim.call("_kalloc", o[1])
        else:
            res = sim.call("_kfree", o[1])
        lines.append(mcb_line(sim, res))
    return lines


def driver_ops():
    # driver_keil.c: mem1..mem8, then the alarm-loop pattern
    ops = [("i",), ("a", 1024), ("a", 1024), ("a", 8192), ("a", 4096),
           ("a", 512), ("a", 1024), ("a", 512)]
    p = {1: 0x20001000, 2: 0x20001400, 3: 0x20003000, 4: 0x20002000,
         5: 0x20001800, 6: 0x20001C00, 7: 0x20001A00}
    ops += [("f", p[k]) for k in (6, 5, 1, 7, 2)]
    ops += [("a", 4096), ("f", p[4]), ("f", p[3]), ("f", 0x20001000)]
    ops += [("a", 4)] + [("a", 4), ("f", 0x20001020)] * 20
    return ops


def edge_ops():
    ops = [("i",), ("a", 0x4001), ("a", 0), ("f", 0x20001000), ("a", 4), ("a", 33), ("a", 1000),
           ("a", 0x4000), ("a", 0x4001), ("a", -5), ("f", 0), ("f", 0x20000000),
           ("f", 0x20005000), ("f", 0x20001004), ("f", 0x20001020), ("i",)]
    ops += [("a", 32)] * 513                                  # exhaustion
    ops += [("f", 0x20001000 + 32 * i) for i in range(1, 512, 2)]
    ops += [("a", 64)]
    ops += [("f", 0x20001000 + 32 * i) for i in range(0, 512, 2)]
    ops += [("f", 0x20001000), ("a", 0x4000), ("f", 0x20001000), ("f", 0x20001000)]
    ops += [("i",), ("a", 1024), ("a", 512), ("a", 512), ("f", 0x20001400),
            ("f", 0x20001000), ("a", 1024), ("a", 1024)]      # split preserved
    return ops


def main():
    exe = build_oracle()
    sim = ThumbSim(os.path.join(ROOT, "keil/heap.s"))
    suites = [("driver", driver_ops()), ("edges", edge_ops())]
    for seed in range(1, 41):
        suites.append((f"random-{seed}", None))
    total = 0
    for name, ops in suites:
        if ops is None:
            # random ops, frees use real pointers that c handed out
            rng = random.Random(int(name.split("-")[1]))
            ops, live = [("i",)], []
            for _ in range(600):
                r = rng.random()
                if live and r < 0.45:
                    ops.append(("f", live.pop(rng.randrange(len(live)))))
                elif r < 0.5:
                    ops.append(("f", 0x20001000 + 32 * rng.randrange(512)))
                else:
                    ops.append(("a", rng.randint(1, 16384 if rng.random() < 0.2 else 2048)))
                    res = int(run_c(exe, ops)[-1].split()[0], 16)
                    if res:
                        live.append(res)
        c_out = run_c(exe, ops)
        s_out = run_asm(sim, ops)
        for k, (c, s) in enumerate(zip(c_out, s_out)):
            if c != s:
                print(f"MISMATCH {name} op {k} {ops[k]}\n  C:   {c[:200]}\n  asm: {s[:200]}")
                return 1
        total += len(ops)
    print(f"heap.s matches heap.c on {total} ops across {len(suites)} suites")
    print(f"instructions executed: {sim.steps}, deepest stack use: {0x20006000 - sim.min_sp} bytes of 2048")
    return 0


if __name__ == "__main__":
    sys.exit(main())
