# turns keil syntax into gnu syntax so llvm-mc can assemble it without keil
#   python3 tests/armasm_to_gnu.py keil/heap.s > /tmp/heap_gnu.s
#   llvm-mc --triple=thumbv7em-none-eabi -filetype=obj /tmp/heap_gnu.s -o /tmp/heap.o
# only handles the stuff heap.s uses (AREA, THUMB, EQU, EXPORT/IMPORT, labels,
# ; comments, END). it catches bad instructions but keil still has the final say
import re
import sys


def translate(text):
    out = [".syntax unified", ".thumb", ".text"]
    for raw in text.replace("\r\n", "\n").split("\n"):
        line = raw.split(";", 1)[0].rstrip()
        if not line.strip():
            continue
        if not line[0].isspace():  # label or EQU in column 1
            m = re.match(r"(\w+)\s+EQU\s+(.+)", line)
            if m:
                out.append(f".equ {m.group(1)}, {m.group(2).strip()}")
                continue
            parts = line.split(None, 1)
            out.append(parts[0] + ":")
            line = "\t" + parts[1] if len(parts) > 1 else ""
            if not line:
                continue
        words = line.split()
        op = words[0].upper()
        if op in ("AREA", "THUMB", "PRESERVE8"):
            continue
        if op == "END":
            break
        if op == "EXPORT":
            out.append(f".global {words[1]}")
            out.append(f".thumb_func")
            continue
        if op == "IMPORT":
            out.append(f".extern {words[1]}")
            continue
        out.append(line)
    out.append(".ltorg")
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    sys.stdout.write(translate(open(sys.argv[1], newline="").read()))
