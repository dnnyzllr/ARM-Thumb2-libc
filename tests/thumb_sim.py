# small interpreter for just the thumb-2 instructions heap.s uses
# it reads the .s file text directly and runs it on fake sram, so we can test
# the allocator without keil. every call also checks r4-r11 and sp come back
# the same, sp is 8 byte aligned at each bl, and the stack stays in its 2k
# this only checks the logic, the real snapshots still have to come from keil
import re

SRAM_BASE = 0x20000000
SRAM_SIZE = 0x8000
MSP_TOP = 0x20006000          # handler stack: 0x20005800 - 0x20005FFF
MSP_LIMIT = 0x20005800
RETURN_SENTINEL = 0xFFFFFFF0
MASK = 0xFFFFFFFF
REGS = {f"R{i}": i for i in range(13)}
REGS.update({"SP": 13, "LR": 14, "PC": 15})


class SimError(Exception):
    pass


class ThumbSim:
    def __init__(self, path):
        self.mem = bytearray(SRAM_SIZE)
        self.equ = {}
        self.labels = {}
        self.code = []          # (op, operands, source line number)
        self._load(path)
        self.r = [0] * 16
        self.N = self.Z = self.C = self.V = False
        self.steps = 0
        self.min_sp = MSP_TOP

    # ---------------------------------------------------------------- parse
    def _load(self, path):
        text = open(path, newline="").read().replace("\r\n", "\n")
        for lineno, raw in enumerate(text.split("\n"), 1):
            line = raw.split(";", 1)[0].rstrip()
            if not line.strip():
                continue
            if not line[0].isspace():
                m = re.match(r"(\w+)\s+EQU\s+(.+)", line)
                if m:
                    self.equ[m.group(1)] = self._num(m.group(2).strip())
                    continue
                parts = line.split(None, 1)
                self.labels[parts[0]] = len(self.code)
                if len(parts) == 1:
                    continue
                line = parts[1]
            line = line.strip()
            op, _, rest = line.partition(" ")
            op = op.split("\t")[0].upper()
            rest = line[len(op):].strip()
            if op in ("AREA", "THUMB", "EXPORT", "IMPORT", "PRESERVE8", "ALIGN", "LTORG"):
                continue
            if op == "END":
                break
            self.code.append((op, rest, lineno))

    def _num(self, s):
        s = s.strip()
        if s in self.equ:
            return self.equ[s] & MASK
        return int(s, 0) & MASK

    # ---------------------------------------------------------------- memory
    def _addr(self, a, n):
        if not (SRAM_BASE <= a and a + n <= SRAM_BASE + SRAM_SIZE):
            raise SimError(f"memory access outside SRAM: 0x{a:08x}")
        return a - SRAM_BASE

    def ld(self, a, n):
        if n > 1 and a % n:
            raise SimError(f"unaligned {n}-byte access at 0x{a:08x}")
        i = self._addr(a, n)
        return int.from_bytes(self.mem[i:i + n], "little")

    def st(self, a, n, v):
        if n > 1 and a % n:
            raise SimError(f"unaligned {n}-byte access at 0x{a:08x}")
        i = self._addr(a, n)
        self.mem[i:i + n] = (v & ((1 << (8 * n)) - 1)).to_bytes(n, "little")

    # ---------------------------------------------------------------- helpers
    def _ops(self, rest):
        return [x.strip() for x in re.split(r",(?![^{]*})(?![^\[]*\])", rest)]

    def _val(self, tok):
        tok = tok.strip()
        if tok.upper() in REGS:
            return self.r[REGS[tok.upper()]]
        if tok.startswith("#"):
            expr = tok[1:].strip("() ")
            return self._num(expr)
        raise SimError(f"bad operand {tok}")

    def _reg(self, tok):
        return REGS[tok.strip().upper()]

    def _reglist(self, tok):
        regs = []
        for part in tok.strip("{} ").split(","):
            part = part.strip().upper()
            if "-" in part:
                a, b = part.split("-")
                regs += list(range(REGS[a], REGS[b] + 1))
            else:
                regs.append(REGS[part])
        return sorted(regs)

    def _nz(self, v):
        self.N = bool(v & 0x80000000)
        self.Z = (v & MASK) == 0

    def _sub_flags(self, a, b):
        res = (a - b) & MASK
        self._nz(res)
        self.C = a >= b
        sa, sb, sr = a >> 31, b >> 31, res >> 31
        self.V = (sa != sb) and (sr != sa)
        return res

    def _cond(self, cc):
        return {
            "": True, "EQ": self.Z, "NE": not self.Z,
            "HS": self.C, "CS": self.C, "LO": not self.C, "CC": not self.C,
            "HI": self.C and not self.Z, "LS": (not self.C) or self.Z,
            "GE": self.N == self.V, "LT": self.N != self.V,
            "GT": (not self.Z) and self.N == self.V,
            "LE": self.Z or self.N != self.V,
            "MI": self.N, "PL": not self.N,
        }[cc]

    # ---------------------------------------------------------------- execute
    def step(self):
        pc = self.r[15]
        if not (0 <= pc < len(self.code)):
            raise SimError(f"PC out of code: {pc}")
        op, rest, lineno = self.code[pc]
        self.r[15] = pc + 1
        self.steps += 1
        a = self._ops(rest) if rest else []
        try:
            self._exec(op, a)
        except SimError as e:
            raise SimError(f"line {lineno} '{op} {rest}': {e}") from None
        sp = self.r[13]
        self.min_sp = min(self.min_sp, sp)
        if sp < MSP_LIMIT or sp > MSP_TOP:
            raise SimError(f"line {lineno}: SP out of handler stack: 0x{sp:08x}")

    def _branch(self, label):
        if label not in self.labels:
            raise SimError(f"unknown label {label}")
        self.r[15] = self.labels[label]

    def _exec(self, op, a):
        r = self.r
        m = re.fullmatch(r"B(EQ|NE|HS|CS|LO|CC|HI|LS|GE|LT|GT|LE|MI|PL)?", op)
        if m:
            if self._cond(m.group(1) or ""):
                self._branch(a[0])
            return
        if op == "BL":
            if r[13] % 8:
                raise SimError("SP not 8-byte aligned at BL")
            r[14] = r[15]
            self._branch(a[0])
            return
        if op == "BX":
            r[15] = r[self._reg(a[0])]
            return
        if op in ("MOV", "MOVS"):
            v = self._val(a[1])
            r[self._reg(a[0])] = v
            if op == "MOVS":
                self._nz(v)
            return
        if op == "LDR" and a[1].startswith("="):
            sym = a[1][1:].strip()
            r[self._reg(a[0])] = self.labels_or_equ(sym)
            return
        if op in ("LDRH", "STRH", "LDR", "STR", "LDRB", "STRB"):
            n = {"H": 2, "B": 1}.get(op[-1], 4)
            mem = a[1].strip()
            post = a[2] if len(a) > 2 else None
            inner = mem.strip("[]!").split(",")
            base = self._reg(inner[0])
            off = self._val(inner[1]) if len(inner) > 1 else 0
            addr = (r[base] + off) & MASK
            if op.startswith("LDR"):
                r[self._reg(a[0])] = self.ld(addr, n)
            else:
                self.st(addr, n, r[self._reg(a[0])])
            if post is not None:
                r[base] = (r[base] + self._val(post)) & MASK
            elif mem.endswith("!"):
                r[base] = addr
            return
        if op == "PUSH":
            regs = self._reglist(a[0])
            r[13] = (r[13] - 4 * len(regs)) & MASK
            for i, reg in enumerate(regs):
                self.st(r[13] + 4 * i, 4, r[reg])
            return
        if op == "POP":
            regs = self._reglist(a[0])
            for i, reg in enumerate(regs):
                r[reg] = self.ld(r[13] + 4 * i, 4)
            r[13] = (r[13] + 4 * len(regs)) & MASK
            return
        if op in ("CMP", "TST"):
            x, y = r[self._reg(a[0])], self._val(a[1])
            if op == "CMP":
                self._sub_flags(x, y)
            else:
                self._nz(x & y)
            return
        alu = {
            "ADD": lambda x, y: x + y, "ADDS": lambda x, y: x + y,
            "SUB": lambda x, y: x - y, "SUBS": lambda x, y: x - y,
            "LSL": lambda x, y: x << y, "LSR": lambda x, y: x >> y,
            "AND": lambda x, y: x & y, "ORR": lambda x, y: x | y,
            "EOR": lambda x, y: x ^ y, "BIC": lambda x, y: x & ~y,
        }
        if op in alu:
            if len(a) == 2:
                a = [a[0], a[0], a[1]]
            x, y = r[self._reg(a[1])], self._val(a[2])
            if op == "SUBS":
                res = self._sub_flags(x, y)
            elif op == "ADDS":
                res = (x + y) & MASK
                self._nz(res)
                self.C = x + y > MASK
                self.V = ((x ^ res) & (y ^ res)) >> 31 == 1
            else:
                res = alu[op](x, y) & MASK
            r[self._reg(a[0])] = res
            return
        raise SimError(f"unsupported instruction {op}")

    def labels_or_equ(self, sym):
        if sym in self.equ:
            return self.equ[sym]
        raise SimError(f"LDR = of unknown symbol {sym}")

    # ---------------------------------------------------------------- calls
    def call(self, name, *args, max_steps=2_000_000):
        r = self.r
        for i, v in enumerate(args):
            r[i] = v & MASK
        guard = [0xC0DE0000 + i for i in range(4, 12)]
        for i, g in zip(range(4, 12), guard):
            r[i] = g
        r[13] = MSP_TOP
        r[14] = RETURN_SENTINEL
        self._branch(name)
        n = 0
        while r[15] != RETURN_SENTINEL:
            self.step()
            n += 1
            if n > max_steps:
                raise SimError(f"{name}: step limit")
        for i, g in zip(range(4, 12), guard):
            if r[i] != g:
                raise SimError(f"{name}: callee-saved R{i} not preserved")
        if r[13] != MSP_TOP:
            raise SimError(f"{name}: SP not restored (0x{r[13]:08x})")
        return r[0]
