		AREA	|.text|, CODE, READONLY, ALIGN=2
		THUMB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; System Call Table
SYSTEMCALLTBL	EQU		0x20007B00 ; originally 0x20007500
; Numbers follow spec Tables 3 and 4, NOT the original template's numbering
SYS_EXIT		EQU		0x0		; address 20007B00 (reserved)
SYS_ALARM		EQU		0x1		; address 20007B04 -> _timer_start
SYS_SIGNAL		EQU		0x2		; address 20007B08 -> _signal_handler
SYS_MALLOC		EQU		0x3		; address 20007B0C -> _kalloc
SYS_FREE		EQU		0x4		; address 20007B10 -> _kfree

		IMPORT	_kfree
		IMPORT	_kalloc
		IMPORT	_signal_handler
		IMPORT	_timer_start

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; System Call Table Initialization
		EXPORT	_systemcall_table_init
_systemcall_table_init
	;; Implement by yourself
	
		MOV		pc, lr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; System Call Table Jump Routine
        EXPORT	_systemcall_table_jump
_systemcall_table_jump
	;; Implement by yourself
	
		MOV		pc, lr			
		
		END


		
