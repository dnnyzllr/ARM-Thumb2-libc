		AREA	|.text|, CODE, READONLY, ALIGN=2
		THUMB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; kernel routines this file needs the addresses of
		IMPORT	_kfree
		IMPORT	_kalloc
		IMPORT	_signal_handler
		IMPORT	_timer_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; System Call Table (numbers follow the final project spec, not the old template)
SYSTEMCALLTBL	EQU		0x20007B00
SYS_EXIT		EQU		0x0		; address 20007B00 (reserved)
SYS_ALARM		EQU		0x1		; address 20007B04
SYS_SIGNAL		EQU		0x2		; address 20007B08
SYS_MALLOC		EQU		0x3		; address 20007B0C
SYS_FREE		EQU		0x4		; address 20007B10

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; System Call Table Initialization
; void _systemcall_table_init( )
; the spec calls it _systemcall_table_init but the template calls it _syscall_table_init,
; so both names point to the same code and either startup file works
		EXPORT	_syscall_table_init
		EXPORT	_systemcall_table_init
_syscall_table_init
_systemcall_table_init
		PUSH	{R0, R1}				; keep the caller's registers safe

		LDR		R0, =SYSTEMCALLTBL		; R0 = start of the table

		MOV		R1, #0
		STR		R1, [R0]				; #0 reserved, just zero it

		LDR		R1, =_timer_start
		STR		R1, [R0, #0x04]			; #1 alarm  -> _timer_start

		LDR		R1, =_signal_handler
		STR		R1, [R0, #0x08]			; #2 signal -> _signal_handler

		LDR		R1, =_kalloc
		STR		R1, [R0, #0x0C]			; #3 malloc -> _kalloc

		LDR		R1, =_kfree
		STR		R1, [R0, #0x10]			; #4 free   -> _kfree

		POP		{R0, R1}
		BX		LR

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; System Call Table Jump Routine
; called from SVC_Handler with the system call number in R7
; R0 and R1 still hold the arguments, so don't touch them before the jump
		EXPORT	_syscall_table_jump
		EXPORT	_systemcall_table_jump
_syscall_table_jump
_systemcall_table_jump
		PUSH	{LR}					; BLX below overwrites LR, so save it

		SUBS	R12, R7, #1				; valid numbers are 1 to 4, so R7 - 1 should be 0 to 3
		CMP		R12, #3
		BHI		_jump_done				; anything else, ignore it (unsigned compare)

		LDR		R12, =SYSTEMCALLTBL
		LDR		R12, [R12, R7, LSL #2]	; R12 = table[R7] (each entry is 4 bytes)
		BLX		R12						; go run the real routine, it leaves its answer in R0

		; the user program runs on PSP, so when we return from the SVC the hardware
		; reloads R0 from the saved frame on PSP. put our answer there or it gets lost
		MRS		R12, PSP
		STR		R0, [R12]

_jump_done
		POP		{LR}
		BX		LR

		END
