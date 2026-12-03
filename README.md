# CSS 422 Final Project (Cache Me If You Can)

Our repo for the final project. Spec is in `docs/Final_Project_Spec.pdf`.

## Due dates
- Presentation + video demo: Thu Dec 10
- Final project zip + 2-page write-up: Fri Dec 11
- Confidential eval: Fri Dec 11 (everyone does their own)

## Who's doing what
- Matiyas: `stdlib.s`, `startup_TM4C129.s`
- Daniel: `heap.s`
- Fizza: `svc.s`, `timer.s`

Try to only edit your own files so we don't step on each other. Pull before you start, push when something works.

## Stuff we all need to match
Syscall numbers (goes in R7):
- alarm = 1
- signal = 2
- malloc = 3
- free = 4

The original templates had malloc/free as 4/5. Ignore that and go with the spec.

Addresses:
- heap: 0x20001000 – 0x20004FFF
- MCB: 0x20006800
- syscall table: 0x20007B00
- seconds left: 0x20007B80
- signal handler: 0x20007B84

## Folders
- `keil/`: what goes in the Keil project (this is what we turn in)
- `linux/`: C stuff for testing. `heap.c` already works
- `docs/`: spec, Keil tutorial, C hints, expected MCB values

## Keil setup
Follow `docs/CSS422_Keil_Tutorial.pdf` (device TM4C129XNCZAD). Add `driver_keil.c` and all the `.s` files from `keil/`. Keil also adds its own `startup_TM4C129.s`, so make sure it's using ours.
