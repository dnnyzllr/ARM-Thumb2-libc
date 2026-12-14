# CSS 422 Final Project: Thumb-2 C Standard Library

**Team Cache Me If You Can** · CSS 422 · UW Bothell · Autumn 2026

We implemented part of the C standard library (`bzero`, `strncpy`, `malloc`, `free`,
`signal`, `alarm`) in ARM Thumb-2 assembly for a Cortex-M4 (TI TM4C129). User code
runs unprivileged and reaches the kernel through supervisor calls. `malloc`/`free` are
backed by a **buddy memory allocator** written in assembly, and `alarm`/`signal` are
driven by the SysTick timer.

The full assignment is in [`docs/Final_Project_Spec.pdf`](docs/Final_Project_Spec.pdf).

## Team

| Member | Part |
|---|---|
| Matiyas Dawit | `stdlib.s` (user-mode library and SVC wrappers), `startup_TM4C129.s` (reset, stacks, SVC/SysTick handlers) |
| Fizza | `svc.s` (system call table and dispatch), `timer.s` (SysTick, `alarm`, `signal`) |
| Daniel Zeller | `heap.s` (buddy allocator: `_kinit`, `_kalloc`, `_kfree`), test tooling, integration |

## How it works

```mermaid
sequenceDiagram
    participant D as driver_keil.c (user mode)
    participant L as stdlib.s
    participant H as SVC_Handler (startup)
    participant S as svc.s
    participant K as heap.s / timer.s
    D->>L: _malloc(1024)
    L->>H: R7 = 3, SVC #3
    H->>S: _syscall_table_jump
    S->>K: table[R7] → _kalloc
    K-->>S: address in R0
    S-->>H: return value in stacked R0
    H-->>D: back to user mode
```

1. **Startup** sets up the handler stack (MSP) and user stack (PSP), calls `_kinit`,
   `_timer_init` and `_systemcall_table_init`, then drops to unprivileged thread mode.
2. **stdlib.s** runs `bzero` and `strncpy` directly in user mode. For the other four it
   loads the system call number into R7 and executes `SVC`.
3. **svc.s** looks up `table[R7]` at `0x20007B00` and branches to the kernel routine.
4. **timer.s** counts down `alarm` seconds on each SysTick interrupt and calls the
   registered `signal` handler when it reaches zero.

### System calls

| R7 | Call | Kernel routine |
|---|---|---|
| 1 | `alarm` | `_timer_start` |
| 2 | `signal` | `_signal_handler` |
| 3 | `malloc` | `_kalloc` |
| 4 | `free` | `_kfree` |

(The original templates numbered `malloc`/`free` as 4/5; we followed the spec.)

### Memory map

| Region | Address |
|---|---|
| Heap (16 KB) | `0x20001000`–`0x20004FFF` |
| Handler stack (MSP) | `0x20005800`–`0x20005FFF` |
| MCB (512 × 2 B) | `0x20006800`–`0x20006BFF` |
| System call table | `0x20007B00` |
| Seconds left (`alarm`) | `0x20007B80` |
| User signal handler | `0x20007B84` |

## Buddy allocator

The 16 KB heap is tracked by a **memory control block** (MCB) of 512 halfword entries.
Each entry stands for one 32-byte slice of the heap. The entry at the start of a block
holds the block's size, with bit 0 set when the block is in use (for example `0x0401` is
an allocated 1 KB block).

- **`_kalloc(size)`** treats anything under 32 B as 32 B (16 KB max) and recursively
  halves the MCB range (`_ralloc`) to find the smallest free power-of-two block that fits,
  writing each split-off buddy into the MCB as it goes.
- **`_kfree(ptr)`** clears the in-use bit and recursively merges the block with its buddy
  (`_rfree`) for as long as the buddy is free and the same size.

The assembly follows the recursive structure of the C reference in
[`linux/heap.c`](linux/heap.c), keeps R4–R11 and the stack pointer intact across calls,
and keeps SP 8-byte aligned at every `BL`.
[`docs/expected_mcb.md`](docs/expected_mcb.md) lists the exact MCB contents after every
step of the Keil driver, which we used to check the Keil memory window.

## Testing

Besides running `driver_keil.c` in the Keil simulator, we tested the allocator outside
Keil (needs `gcc` and Python 3):

```bash
# C reference: driver steps, edge cases, and randomized alloc/free with the MCB checked every call
gcc -w linux/heap.c tests/heap_test.c -o heap_test && ./heap_test
# → 263 checks, 0 failures

# heap.s vs heap.c: runs the actual assembly in a small Thumb-2 interpreter and compares
# the return value and full MCB after every operation, including 40 randomized runs
python3 tests/heap_s_test.py
# → heap.s matches heap.c on 25152 ops across 42 suites
```

| File | What it does |
|---|---|
| `tests/heap_test.c` | unit and randomized tests for `linux/heap.c` |
| `tests/thumb_sim.py` | interpreter for the Thumb-2 instructions `heap.s` uses; also checks callee-saved registers, stack alignment and stack depth |
| `tests/heap_s_test.py` | runs `heap.s` and `heap.c` side by side and diffs them |
| `tests/heap_oracle.c` | small stdin-driven wrapper around `heap.c` for the comparison |
| `tests/armasm_to_gnu.py` | converts Keil syntax to GNU syntax so `llvm-mc` can assemble `heap.s` as an extra check |

The interpreter only checks the logic. The final MCB snapshots come from Keil.

## Running in Keil

Follow [`docs/CSS422_Keil_Tutorial.pdf`](docs/CSS422_Keil_Tutorial.pdf) (device
**TM4C129XNCZAD**). Add `keil/driver_keil.c` and every `.s` file in `keil/` to the project,
and make sure the project uses our `startup_TM4C129.s` instead of the one Keil adds.

## Repository layout

```
keil/    the Keil project sources (what we submitted)
linux/   C versions for testing on Linux/macOS (heap.c, drivers, template)
tests/   allocator tests and the Thumb-2 interpreter
docs/    course spec, Keil tutorial, C hints, expected MCB values
```

Course materials in `docs/` and the provided driver/template files belong to the CSS 422
course staff.
