		AREA	|.text|, CODE, READONLY, ALIGN=2
		THUMB

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; void _bzero( void *s, int n )
; Parameters
;	s 		- pointer to the memory location to zero-initialize
;	n		- a number of bytes to zero-initialize
; Return value
;   none
	EXPORT	_bzero
_bzero
	; implement your complete logic, including stack operations
	PUSH    {R4, LR}	; R4 is callee saved so keep it
	CMP     R1, #0
	BEQ     done		; n = 0, nothing to do (was B, which always skipped)
	LSR     R2, R1, #2 ; quotient
	LSL     R3, R2, #2 
	SUB     R3, R1, R3 ; remainder
	MOV     R4, #0
loop
	CMP     R2, #0
	BLE     for_loop
	STR 	R4, [R0], #4 ; zero-initialize 4 bytes and increment R0 by 4 bytes 
	SUB 	R2, R2, #1
	B 		loop

for_loop 
	CMP 	R3, #0
	BLE  	done
	STRB 	R4, [R0], #1 ; zero-initialize 1 byte and increment by 1 byte
	SUB 	R3, R3, #1
	B 		for_loop
done
	POP     {R4, LR}
	MOV		pc, lr	

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; char* _strncpy( char* dest, char* src, int size )
; Parameters
;   	dest 	- pointer to the buffer to copy to
;	src	- pointer to the zero-terminated string to copy from
;	size	- a total of n bytes
; Return value
;   dest
		EXPORT	_strncpy
_strncpy
		; implement your complete logic, including stack operations
	PUSH    {R0, LR}	; keep dest so we can return it
	MOV 	R3, #0
forloop    
	CMP 	R2, #0
	BEQ 	finish
	LDRB 	R3, [R1], #1 ; load one character from src
	STRB	R3, [R0], #1 ; store one character into dest
	SUB 	R2, R2, #1
	CMP 	R3, #0
	BNE 	forloop		; stop reading src once we copied the null

padloop
	CMP 	R2, #0
	BEQ 	finish
	STRB 	R3, [R0], #1 ; R3 is 0 here, fill the rest like real strncpy
	SUB 	R2, R2, #1
	B 		padloop

finish
	POP 	{R0, LR}	; R0 = dest again
	MOV		pc, lr
		
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; void* _malloc( int size )
; Parameters
;	size	- #bytes to allocate
; Return value
;   	void*	a pointer to the allocated space
		EXPORT	_malloc
_malloc
		PUSH    {R7, LR}	; R7 is callee saved, LR so we can get back to main
		MOV     R7, #3 ; see table 3 in system call parameters
		SVC     #0x3	; R0/R1 already hold the args
		POP     {R7, LR}	; dont pop R0, it has the return value from the kernel now
		MOV		pc, lr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; void _free( void* addr )
; Parameters
;	size	- the address of a space to deallocate
; Return value
;   	none
		EXPORT	_free
_free
		PUSH    {R7, LR}	; R7 is callee saved, LR so we can get back to main
		MOV     R7, #4 ; see table 3 in system call parameters
		SVC     #0x4	; R0/R1 already hold the args
		POP     {R7, LR}	; dont pop R0, it has the return value from the kernel now
		MOV		pc, lr

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; unsigned int _alarm( unsigned int seconds )
; Parameters
;   seconds - seconds when a SIGALRM signal should be delivered to the calling program	
; Return value
;   unsigned int - the number of seconds remaining until any previously scheduled alarm
;                  was due to be delivered, or zero if there was no previously schedul-
;                  ed alarm. 
		EXPORT	_alarm
_alarm
		PUSH    {R7, LR}	; R7 is callee saved, LR so we can get back to main
		MOV     R7, #1 ; see table 3 in system call parameters
		SVC     #0x1	; R0/R1 already hold the args
		POP     {R7, LR}	; dont pop R0, it has the return value from the kernel now
		MOV		pc, lr		
			
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
; void* _signal( int signum, void *handler )
; Parameters
;   signum - a signal number (assumed to be 14 = SIGALRM)
;   handler - a pointer to a user-level signal handling function
; Return value
;   void*   - a pointer to the user-level signal handling function previously handled
;             (the same as the 2nd parameter in this project)
		EXPORT	_signal
_signal
; if you are confused perhaps you need to do STR into a specific 
; memoery address - look at table 7
; STR R0, [0X2000.7B84]
; STR R1, [0X2000.7B80]
		PUSH    {R7, LR}	; R7 is callee saved, LR so we can get back to main
		MOV     R7, #2 ; see table 3 in system call parameters
		SVC     #0x2	; R0/R1 already hold the args
		POP     {R7, LR}	; dont pop R0, it has the return value from the kernel now
		MOV		pc, lr	

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
		END			
