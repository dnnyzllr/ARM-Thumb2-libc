		AREA	|.text|, CODE, READONLY, ALIGN=2
		THUMB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; System Timer Definition
STCTRL		EQU		0xE000E010		; SysTick Control and Status Register
STRELOAD	EQU		0xE000E014		; SysTick Reload Value Register
STCURRENT	EQU		0xE000E018		; SysTick Current Value Register

STCTRL_STOP	EQU		0x00000004		; Bit 2 (CLK_SRC) = 1, Bit 1 (INT_EN) = 0, Bit 0 (ENABLE) = 0
STCTRL_GO	EQU		0x00000007		; Bit 2 (CLK_SRC) = 1, Bit 1 (INT_EN) = 1, Bit 0 (ENABLE) = 1
STRELOAD_MX	EQU		0x00FFFFFF		; MAX Value = 1/16MHz * 16M = 1 second
STCURR_CLR	EQU		0x00000000		; Clear STCURRENT and STCTRL.COUNT
SIGALRM		EQU		14				; sig alarm

; System Variables
SECOND_LEFT	EQU		0x20007B80		; Seconds left for alarm( )
USR_HANDLER	EQU		0x20007B84		; Address of a user-given signal handler function

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Timer initialization
; void timer_init( )
		EXPORT		_timer_init
_timer_init
		PUSH	{R1, R2}				; keep the caller's registers safe

		LDR		R1, =STCTRL
		LDR		R2, =STCTRL_STOP
		STR		R2, [R1]				; make sure SysTick is stopped

		LDR		R1, =STRELOAD
		LDR		R2, =STRELOAD_MX
		STR		R2, [R1]				; reload value = max, about 1 second per tick

		MOV		R2, #0					; start the two variables at 0 so alarm( )
		LDR		R1, =SECOND_LEFT		; and signal( ) don't return leftover garbage
		STR		R2, [R1]
		LDR		R1, =USR_HANDLER
		STR		R2, [R1]

		POP		{R1, R2}
		BX		LR						; return to Reset_Handler

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Timer start
; int timer_start( int seconds )
; R0 = seconds in, R0 = previous seconds left out
		EXPORT		_timer_start
_timer_start
		PUSH	{R1-R3}

		LDR		R1, =SECOND_LEFT
		LDR		R2, [R1]				; R2 = old seconds left, this is what we return
		STR		R0, [R1]				; save the new seconds

		LDR		R1, =STCTRL
		LDR		R3, =STCTRL_GO
		STR		R3, [R1]				; turn SysTick on with interrupts

		LDR		R1, =STCURRENT
		LDR		R3, =STCURR_CLR
		STR		R3, [R1]				; clear the current value so it counts from the top

		MOV		R0, R2					; old value goes back in R0
		POP		{R1-R3}
		BX		LR						; return to SVC_Handler

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Timer update
; void timer_update( )
; runs every time SysTick fires (about once a second)
		EXPORT		_timer_update
_timer_update
		PUSH	{R0-R3, LR}				; LR gets overwritten by the BLX below

		LDR		R1, =SECOND_LEFT
		LDR		R2, [R1]
		SUBS	R2, R2, #1				; one second went by
		STR		R2, [R1]				; save it back (STR doesn't change the flags)
		BNE		_timer_update_done		; still not 0, wait for the next tick

		LDR		R1, =STCTRL
		LDR		R3, =STCTRL_STOP
		STR		R3, [R1]				; hit 0, so stop the timer

		LDR		R1, =USR_HANDLER
		LDR		R2, [R1]				; R2 = the user's signal function
		CBZ		R2, _timer_update_done	; nobody registered one, nothing to call
		MOV		R0, #SIGALRM			; handler takes the signal number
		BLX		R2						; call sig_handler

_timer_update_done
		POP		{R0-R3, LR}
		BX		LR						; return to SysTick_Handler

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; Signal handler registration
; void* signal_handler( int signum, void* handler )
; R0 = signum, R1 = handler in, R0 = previous handler out
		EXPORT		_signal_handler
_signal_handler
		PUSH	{R2, R3}

		LDR		R2, =USR_HANDLER
		LDR		R3, [R2]				; R3 = previous handler, this is what we return
		CMP		R0, #SIGALRM
		BNE		_signal_done			; we only care about SIGALRM
		STR		R1, [R2]				; save the new handler

_signal_done
		MOV		R0, R3					; previous handler goes back in R0
		POP		{R2, R3}
		BX		LR						; return to SVC_Handler

		END
