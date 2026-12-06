		AREA	|.text|, CODE, READONLY, ALIGN=2
		THUMB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; System Call Table
HEAP_TOP	EQU		0x20001000
HEAP_BOT	EQU		0x20004FE0
MAX_SIZE	EQU		0x00004000		; 16KB = 2^14
MIN_SIZE	EQU		0x00000020		; 32B  = 2^5
	
MCB_TOP		EQU		0x20006800      	; 2^10B = 1K Space
MCB_BOT		EQU		0x20006BFE
MCB_ENT_SZ	EQU		0x00000002		; 2B per entry
MCB_TOTAL	EQU		512			; 2^9 = 512 entries
	
INVALID		EQU		-1			; an invalid id
	
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Memory Control Block Initialization
; mcb[0] gets the whole 16k as one free block, everything else gets zeroed
		EXPORT	_kinit
_kinit
		LDR		R0, =MCB_TOP
		LDR		R1, =MAX_SIZE
		STRH	R1, [R0], #MCB_ENT_SZ	; mcb[0] = 0x4000, moves r0 to mcb[1]
		MOVS	R1, #0
		LDR		R2, =MCB_BOT
_kinit_loop
		CMP		R0, R2
		BHI		_kinit_done				; went past the last entry
		STRH	R1, [R0], #MCB_ENT_SZ	; zero this entry, go to the next one
		B		_kinit_loop
_kinit_done
		MOV		pc, lr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Kernel Memory Allocation
; void* _k_alloc( int size )
; r0 = size, hands back the heap address in r0 (0 if it doesnt fit)
		EXPORT	_kalloc
_kalloc
		PUSH	{R4, LR}				; r4 is just here so sp stays 8 byte aligned
		LDR		R1, =MAX_SIZE
		CMP		R0, R1
		BGT		_kalloc_fail			; more than 16k is never gonna fit
		CMP		R0, #MIN_SIZE
		BGE		_kalloc_search
		MOVS	R0, #MIN_SIZE			; anything under 32 just gets 32
_kalloc_search
		LDR		R1, =MCB_TOP			; start with the whole mcb, mcb[0] to mcb[511]
		LDR		R2, =MCB_BOT
		BL		_ralloc
		POP		{R4, PC}
_kalloc_fail
		MOVS	R0, #0
		POP		{R4, PC}

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Recursive allocation helper (see _ralloc in linux/heap.c)
; void* _ralloc( int size, int left_mcb_addr, int right_mcb_addr )
; r0 = size, r1 = left, r2 = right (mcb addresses, right one included)
; basically the same thing as the c version:
;   if mcb[left] is the same size as this span then the span is one block
;     - in use? bail out
;     - size bigger than half? take the whole thing
;     - otherwise cut it in half and go left (left half is free so it works)
;   if mcb[left] is smaller then the span is already split
;     - size bigger than half? cant fit, bail
;     - otherwise try the left half first then the right half
; these stay put across the recursive calls:
;   r4 = size, r5 = left, r6 = right, r7 = midpoint, r8 = half size in bytes
_ralloc
		PUSH	{R4-R8, LR}
		MOV		R4, R0
		MOV		R5, R1
		MOV		R6, R2
		SUB		R3, R6, R5
		ADDS	R3, R3, #MCB_ENT_SZ		; r3 = span size in mcb bytes
		LSR		R12, R3, #1				; half of that
		ADD		R7, R5, R12				; midpoint = left + half
		LSL		R8, R12, #4				; half size in heap bytes (x16)
		LSL		R3, R3, #4				; whole span size in heap bytes
		LDRH	R12, [R5]				; r12 = mcb[left]
		BIC		R0, R12, #0xF			; drop the low bits so its just the size
		CMP		R0, R3
		BNE		_ralloc_split_span

		; span is one block
		TST		R12, #1
		BNE		_ralloc_fail			; somebody already has it
		CMP		R4, R8
		BLE		_ralloc_split_block		; would fit in half so split it
		ORR		R3, R3, #1
		STRH	R3, [R5]				; mark it used
		LDR		R1, =MCB_TOP
		SUB		R0, R5, R1
		LSL		R0, R0, #4				; mcb offset x16 = heap offset
		LDR		R1, =HEAP_TOP
		ADD		R0, R0, R1
		POP		{R4-R8, PC}

_ralloc_split_block
		STRH	R8, [R5]				; left half, free
		STRH	R8, [R7]				; right half, free
		MOV		R0, R4
		MOV		R1, R5
		SUB		R2, R7, #MCB_ENT_SZ
		BL		_ralloc					; left half is free so this always works
		POP		{R4-R8, PC}

_ralloc_split_span
		CMP		R0, #0
		BEQ		_ralloc_fail			; not the start of a block
		CMP		R0, R3
		BHI		_ralloc_fail			; were inside something bigger
		CMP		R4, R8
		BGT		_ralloc_fail			; too big for either half
		MOV		R0, R4
		MOV		R1, R5
		SUB		R2, R7, #MCB_ENT_SZ
		BL		_ralloc					; left half first
		CMP		R0, #0
		BNE		_ralloc_done
		MOV		R0, R4
		MOV		R1, R7
		MOV		R2, R6
		BL		_ralloc					; no luck, try the right half
_ralloc_done
		POP		{R4-R8, PC}
_ralloc_fail
		MOVS	R0, #0
		POP		{R4-R8, PC}

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Kernel Memory De-allocation
; void free( void *ptr )
; r0 = ptr, gives ptr back if it worked, 0 if not
; null, outside the heap, not on a 32 byte boundary, or not an in use block
; all just get ignored so a bad free cant mess up the mcb
		EXPORT	_kfree
_kfree
		PUSH	{R4, LR}
		MOV		R4, R0					; hang on to ptr so we can return it
		LDR		R1, =HEAP_TOP
		CMP		R0, R1
		BLO		_kfree_fail				; below the heap (null lands here too)
		LDR		R2, =HEAP_BOT
		CMP		R0, R2
		BHI		_kfree_fail				; past the heap
		SUB		R0, R0, R1				; offset into the heap
		TST		R0, #0x1F
		BNE		_kfree_fail				; has to be a multiple of 32
		LSR		R0, R0, #4				; heap offset / 16 = mcb offset
		LDR		R1, =MCB_TOP
		ADD		R0, R0, R1				; r0 = mcb entry for this block
		LDRH	R1, [R0]
		TST		R1, #1
		BEQ		_kfree_fail				; not in use, nothing to free
		BL		_rfree
		CMP		R0, #0
		BEQ		_kfree_fail
		MOV		R0, R4
		POP		{R4, PC}
_kfree_fail
		MOVS	R0, #0
		POP		{R4, PC}

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Recursive de-allocation helper (see _rfree in linux/heap.c)
; int _rfree( int mcb_addr )
; r0 = mcb entry. clears the used bit, then checks the buddy
; buddy offset = my offset xor (size / 16)
; if the buddy is free and the same size we merge: lower entry gets double
; the size, upper entry gets zeroed, then do it again on the bigger block
; returns the mcb address we ended on, or 0 if there was no block there
_rfree
		PUSH	{R4, LR}				; r4 is just for 8 byte alignment again
		LDRH	R1, [R0]
		BIC		R1, R1, #0xF			; r1 = my size
		CMP		R1, #0
		BEQ		_rfree_fail
		STRH	R1, [R0]				; clear the used bit
		LDR		R2, =MAX_SIZE
		CMP		R1, R2
		BHS		_rfree_done				; whole heap, no buddy to merge with
		LDR		R2, =MCB_TOP
		SUB		R3, R0, R2				; my mcb offset
		LSR		R12, R1, #4				; my size in mcb bytes
		EOR		R3, R3, R12				; flip that bit to get the buddy
		ADD		R3, R3, R2				; r3 = buddy entry
		LDRH	R12, [R3]
		CMP		R12, R1
		BNE		_rfree_done				; buddy is used, split, or a different size
		CMP		R3, R0
		BHS		_rfree_buddy_above
		MOVS	R12, #0					; buddy is below us so we get zeroed
		STRH	R12, [R0]
		MOV		R0, R3
		B		_rfree_merge
_rfree_buddy_above
		MOVS	R12, #0					; buddy is above us so it gets zeroed
		STRH	R12, [R3]
_rfree_merge
		LSL		R1, R1, #1
		STRH	R1, [R0]				; lower entry = double size, free
		BL		_rfree					; keep merging up
_rfree_done
		POP		{R4, PC}
_rfree_fail
		MOVS	R0, #0
		POP		{R4, PC}

		END
