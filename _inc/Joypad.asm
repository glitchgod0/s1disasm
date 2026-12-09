; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to initialize joypads and check if either port is using
; a 6-button controller. MSB is set in v_jpadhold_6btn/v_jpadhold_6btn_p2
; if one has been detected.
; For reference, see: https://www.plutiedev.com/controllers#6-button
; ---------------------------------------------------------------------------

; Small helper macro that toggles the TH line and adds the required delay
; so the controller can output the correct button states. Defined as a macro
; to avoid repeating the same move/nop sequence over and over.
PollTH	macro	hiPoll
		if hiPoll>0
			move.b	#$40,(a1)		; read D-Pad, B, and C input (hi poll)
		else
			move.b	#0,(a1)			; read A and Start input (lo poll)
		endif
		nop					; wait a bit after polling
		nop					; (bus synchronization)
	endm

; ---------------------------------------------------------------------------

JoypadInit:
		stopZ80					; stop the Z80
		waitZ80					; wait until it has fully stopped

		moveq	#$40,d0				; set TH high
		move.b	d0,(port_1_control).l		; init port 1 (joypad 1)
		move.b	d0,(port_2_control).l		; init port 2 (joypad 2)
		move.b	d0,(expansion_control).l	; init port 3 (expansion/extra)

		lea	(port_1_data).l,a1		; load address to read controller 1 data
		bsr.s	.check6btn			; check whether it's a 6-button controller
		sne.b	(v_jpadhold_6btn).w		; set P1 to 6-button controller flag if it is

		lea	(port_2_data).l,a1		; load address to read controller 2 data
		bsr.s	.check6btn			; check whether it's a 6-button controller
		sne.b	(v_jpadhold_6btn_p2).w		; set P2 to 6-button controller flag if it is

		startZ80				; restart Z80
		rts					; return
; ---------------------------------------------------------------------------

.check6btn:
		PollTH	1				; 1st TH poll (hi)
		PollTH	0				; 2nd TH poll (lo)
		PollTH	1				; 3rd TH poll (hi)
		PollTH	0				; 4th TH poll (lo)
		PollTH	1				; 5th TH poll (hi)
		PollTH	0				; 6th TH poll (lo)
		cmpi.b	#%00110011,(a1)			; check if 6th TH poll returned 3-button controller data
		rts					; CCR check is done after the return
; End of function JoypadInit

; ---------------------------------------------------------------------------
; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to read joypad input for P1 and P2 controllers and write to RAM.
; Extended to support 6-button controllers for both controller ports.
; ---------------------------------------------------------------------------

ReadJoypads:
		lea	(port_1_data).l,a1		; set to read first joypad port
		lea	(v_jpadhold1).w,a0		; address where P1 joypad states are written to
		bsr.s	.read_3btn			; read standard 3-button inputs for P1
		tst.b	(a0)				; is P1 using a 6-button controller?
		bpl.s	.readP2				; if not, branch
		bsr.s	.read_6btn			; read additional 6-button inputs for P1

	.readP2:
		lea	(port_2_data).l,a1		; set to read second joypad port
		lea	(v_jpadhold_p2).w,a0		; address where P2 joypad states are written to
		bsr.s	.read_3btn			; read standard 3-button inputs for P2
		tst.b	(a0)				; is P2 using a 6-button controller?
		bpl.s	.return				; if not, branch
		bsr.s	.read_6btn			; read additional 6-button inputs for P2

	.return:
		rts					; return
; ---------------------------------------------------------------------------

.read_3btn:
		; 3-Button inputs (SACBRLDU)
		PollTH	1				; 1st TH poll (hi)
		moveq	#%00111111,d0			; clear all other inputs from the hi-poll (for sanity)
		and.b	(a1),d0				; write D-Pad, B, and C input states to d0
		PollTH	0				; 2nd TH poll (lo)
		moveq	#%00110000,d1			; clear all other inputs from the lo-poll (up and down)
		and.b	(a1),d1				; write A and Start input states to d1
		lsl.b	#2,d1				; move A and Start to highest bits
		or.b	d1,d0				; merge both poll results into d0
		; write result to v_jpadhold/v_jpadpress

	.toJpadRam:
		not.b	d0				; flip bits so that 0=released and 1=pressed
		move.b	(a0),d1				; get buttons held the previous frame
		move.b	d0,(a0)+			; write new HELD buttons
		eor.b	d0,d1				; xor with buttons held this frame
		and.b	d0,d1				; find buttons pressed this frame
		move.b	d1,(a0)+			; write new PRESSED buttons
		rts					; return
; ---------------------------------------------------------------------------

.read_6btn:
		; 6-button inputs (0000MXYZ)
		PollTH	1				; 3rd TH poll (hi)
		PollTH	0				; 4th TH poll (lo)
		PollTH	1				; 5th TH poll (hi)
		PollTH	0				; 6th TH poll (lo)
		PollTH	1				; 7th TH poll (hi, extra buttons are returned now)
		moveq	#%00001111,d0			; clear all other inputs from the poll
		and.b	(a1),d0				; write MODE, X, Y, Z input states to d0
		bra.s	.toJpadRam			; write result to v_jpadhold_6btn/v_jpadpress_6btn
; End of function ReadJoypads
; ---------------------------------------------------------------------------
; ===========================================================================