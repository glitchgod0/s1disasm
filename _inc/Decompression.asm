; ===========================================================================
; ---------------------------------------------------------------------------
; Enigma Decompression Algorithm
; For format explanation see http://info.sonicretro.org/Enigma_compression
; this one is optimised from the original, but with the more rom-intensive
; speedups locked behind some flags down below
; ---------------------------------------------------------------------------
; INPUTS:
; d0 = starting art tile (added to each 8x8 before writing to destination)
; a0 = source address
; a1 = destination address
; TRASHES:
; d0,a0,a1
; STACK:
; - saved registers d1-d7/a2-a6 (13x4 bytes)
; - 4 bytes for one bsr (EniDec_GetInlineCopyVal and EniDec_ChkGetNextByte)
; - 2 bytes for word conversion
; ---------------------------------------------------------------------------
; proper ASM68K support added by OrionNavattan
_Eni_Assembler:		equ 1	; ASM68K = 0, AS = 1
; ---------------------------------------------------------------------------

_Eni_CompatibilityMode:	equ 1
; if 1, stay compatible with the original Enigma
; (they saved d0 and a1, and made a0 point to the end of the file)

_Eni_EvenAligned:	equ 0
; if 1, allows Enigma compressed files to be at an odd numbered address

_Eni_RemoveJmpTable:	equ 0
; if 1, saves 22 cycles per loop (12 for SubE) at the cost of some rom space

_Eni_InlineBitStream:	equ 0
; if 1, inlines ChkGetNextByte in EniDec_Loop, for a speedup of 34 cycles per loop
; funny how this simple speedup greatly overshadows _Eni_RemoveJmpTable
; that one required infinitely more effort then this. oh well.

; ---------------------------------------------------------------------------

; macro explanations
; enidecpad16:
; - for RemoveJmpTable, routines needs to be aligned in 16($10) byte chunks
;   none of the routines can exceed that boundary, or the code won't work
;   the only exception to this is SubE; the last one
; enidec_checktileflags:
; - this was just repetitive
    
    if _Eni_Assembler<>0

	; AS version
enidecpad16 macro routine
	if *-routine>16		; if it exceeds 16, throw an error
		fatal "ADDR ERROR - EXCEED: routine exceeds 16 bytes! ($\{*-routine} bytes)"
	elseif *-routine<16	; if it's below 16, pad it to 16
	;	message "routine got padded by $\{16-(*-routine)} bytes"	; debug
		dc.b [16-(*-routine)]$69
	endif
	endm
enidec_checktileflags macro bit,setmode
		add.b	d1,d1
		bcc.s	.skip		; if that bit wasn't set, branch
		subq.w	#1,d6		; get next bit number
		btst	d6,d5		; is this tile flag bit set?
		beq.s	.skip		; if not, branch
	if setmode<>0
		addi.w	#1<<bit,d3
	else
		ori.w	#1<<bit,d3
	endif
.skip
	endm
    else
	; ASM68K version
	pusho			; save current options
	opt l.			; use "." as local label symbol
enidecpad16: macro routine
	if (*-routine)>16	; if it exceeds 16, throw an error
		inform 3,"ADDR ERROR - EXCEED: routine exceeds 16 bytes! ($%h bytes)",*-routine
	elseif (*-routine)<16	; if it's below 16, pad it to 16
	;	inform 0,"routine got padded by $%h bytes",*-routine   ; debug
		dcb.b 16-(*-routine),0
	endif
	endm
enidec_checktileflags: macro bit,setmode
		add.b	d1,d1
		bcc.s	.skip\@		; if that bit wasn't set, branch
		subq.w	#1,d6		; get next bit number
		btst	d6,d5		; is this tile flag bit set?
		beq.s	.skip\@		; if not, branch
	if setmode<>0
		addi.w	#1<<bit,d3
	else
		ori.w	#1<<bit,d3
	endif
.skip\@:
	endm
    endif
; ===========================================================================

EniDec:
	if _Eni_CompatibilityMode<>0
		movem.l	d0-d7/a1-a6,-(sp)
	else
		movem.l	d1-d7/a2-a6,-(sp)
	endif

		; compared to my original implementation, this prevents a race condition
		; big thanks to DSK for finding this first
		subq.l	#2,sp		; allocate 2 bytes from stack
		lea	(sp),a6		; use those bytes (via a6) for conversions

		; set subroutine loop address
		; compared to a bra, jmp (aN) saves 2 cycles per-loop
		lea	EniDec_Loop(pc),a5

		movea.w	d0,a3		; store starting art tile

		move.b	(a0)+,d0
		ext.w	d0
		movea.w	d0,a2		; set initial bit amount for inline copy

		move.b	(a0)+,d0	; 000PCCHV ; set vram flag permits
		lsl.b	#3,d0		; PCCHV000 ; shift by 3
		move.w	d0,d2		; store in the high word of d2
		swap	d2

		; set increment word
	if _Eni_EvenAligned<>0
		move.b	(a0)+,(a6)+
		move.b	(a0)+,(a6)+
		move.w	-(a6),d4
	else
		move.w	(a0)+,d4
	endif
		add.w	a3,d4		; add starting art tile

		; set static word
	if _Eni_EvenAligned<>0
		move.b	(a0)+,(a6)+
		move.b	(a0)+,(a6)+
		move.w	-(a6),d0
	else
		move.w	(a0)+,d0
	endif
		add.w	a3,d0		; add starting art tile
		movea.w	d0,a4		; store in a4 (moves and adds are faster on dN.w, saves 4 cycles)

		; set initial subroutine flag
	if _Eni_EvenAligned<>0
		move.b	(a0)+,(a6)+
		move.b	(a0)+,(a6)+
		move.w	-(a6),d5
	else
		move.w	(a0)+,d5	
	endif

		; set bit counter
		moveq	#16,d6		; 16 bits = 2 bytes
EniDec_Loop:
		moveq	#7,d0			; process 7 bits at a time
		move.w	d6,d7			; move d6 to d7
		sub.w	d0,d7			; subtract by 7 (convenient)
		move.w	d5,d1			; copy d5 into d1
		lsr.w	d7,d1			; right shift by value in d7

		move.w	d1,d2			; move d1 to d2
		andi.w	#%01110000,d1		; keep only 3 bits. Lower 4 are for d2, sign bit unused

		cmpi.w	#1<<6,d1		; is bit 6 set?
		bhs.s	.prcocess7bits		; if it is, branch
		moveq	#6,d0			; if not, process 6 bits instead of 7
		lsr.w	#1,d2			; bitfield now becomes TTSSSS instead of TTTSSSS
.prcocess7bits:
	if _Eni_InlineBitStream<>0
		; EniDec_ChkGetNextByte:
		sub.w	d0,d6		; subtract d0 from d6
		cmpi.w	#8,d6		; has it hit 8 or lower?
		bhi.s	.nonewbyte	; if not, branch
		addq.w	#8,d6		; 8 bits = 1 byte

		asl.w	#8,d5		; shift up by a byte
		move.b	(a0)+,d5	; store next byte in lower register byte
.nonewbyte:
	else
		bsr.w	EniDec_ChkGetNextByte	; uses d0, doesn't touch d1 or d2
	endif

		moveq	#$F,d3			; d3 is also used for SubE
		and.w	d3,d2			; keep only lower nybble
	if _Eni_RemoveJmpTable<>0
		; all subroutines are offset by 16 bytes. Some of them barely fit, I'm quite proud of that
		; SubE exceeds this, but it's the last one so it doesn't matter
		jmp	EniDec_Sub0(pc,d1.w)
	else
		; JmpTable addresses are word-sized.
		; Due to its placement in rom, SubE just falls into itself
		lsr.w	#4-1,d1			; store upper nybble multiplied by 2 (max value = 7)
		jmp	EniDec_JmpTable(pc,d1.w)
	endif
; ---------------------------------------------------------------------------
EniDec_Sub0:
.loop:
		move.w	d4,(a1)+		; write to destination
		addq.w	#1,d4			; increment
		dbra	d2,.loop		; repeat
		jmp	(a5)		; EniDec_Loop
	if _Eni_RemoveJmpTable<>0
		enidecpad16 EniDec_Sub0
EniDec_Sub2:
.loop:
		move.w	d4,(a1)+		; write to destination
		addq.w	#1,d4			; increment
		dbra	d2,.loop		; repeat
		jmp	(a5)		; EniDec_Loop
		enidecpad16 EniDec_Sub2
	endif
; ---------------------------------------------------------------------------
EniDec_Sub4:
.loop:
		move.w	a4,(a1)+		; write to destination
		dbra	d2,.loop		; repeat
		jmp	(a5)		; EniDec_Loop
	if _Eni_RemoveJmpTable<>0
		enidecpad16 EniDec_Sub4
EniDec_Sub6:
.loop:
		move.w	a4,(a1)+		; write to destination
		dbra	d2,.loop		; repeat
		jmp	(a5)		; EniDec_Loop
		enidecpad16 EniDec_Sub6
	endif
; ---------------------------------------------------------------------------
EniDec_Sub8:
		bsr.s	EniDec_GetInlineCopyVal
.loop:
		move.w	d1,(a1)+
		dbra	d2,.loop
		jmp	(a5)		; EniDec_Loop
	if _Eni_RemoveJmpTable<>0
		enidecpad16 EniDec_Sub8
	endif
; ---------------------------------------------------------------------------
EniDec_SubA:
		bsr.s	EniDec_GetInlineCopyVal
.loop:
		move.w	d1,(a1)+
		addq.w	#1,d1
		dbra	d2,.loop
		jmp	(a5)		; EniDec_Loop
	if _Eni_RemoveJmpTable<>0
		enidecpad16 EniDec_SubA
	endif
; ---------------------------------------------------------------------------
EniDec_SubC:
		bsr.s	EniDec_GetInlineCopyVal
.loop:
		move.w	d1,(a1)+
		subq.w	#1,d1
		dbra	d2,.loop
		jmp	(a5)		; EniDec_Loop
	if _Eni_RemoveJmpTable<>0
		enidecpad16 EniDec_SubC
	else
; ---------------------------------------------------------------------------
EniDec_JmpTable:
		bra.s	EniDec_Sub0
		bra.s	EniDec_Sub0	; Sub2
		bra.s	EniDec_Sub4
		bra.s	EniDec_Sub4	; Sub6

		bra.s	EniDec_Sub8
		bra.s	EniDec_SubA
		bra.s	EniDec_SubC
		;bra.s	EniDec_SubE	; fall into SubE
	endif
; ---------------------------------------------------------------------------
; EniDec_SubE is truly a special case
EniDec_SubE:
		cmp.w	d3,d2			; d3 = $F ; is the loop set to 16?
		beq.s	EniDec_End		; if so, branch (signifies to end
.loop:
		bsr.s	EniDec_GetInlineCopyVal
		move.w	d1,(a1)+
		dbra	d2,.loop
		jmp	(a5)		; EniDec_Loop
EniDec_End:
		addq.l	#2,sp		; deallocate those 2 bytes

	if _Eni_CompatibilityMode<>0
		; this code figures out where a0 should end
		subq.w	#1,a0
		cmpi.w	#16,d6			; were we going to start on a completely new byte?
		bne.s	.got_byte		; if not, branch
		subq.w	#1,a0
.got_byte:
		if _Eni_EvenAligned<>1	; TODO: thorough testing
			; Orion: small optimization, saves 8-10 cycles
			move.w	a0,d0
			andi.w	#1,d0
			adda.w	d0,a0			; ensure we're on an even byte
		endif

		movem.l	(sp)+,d0-d7/a1-a6
	else
		movem.l	(sp)+,d1-d7/a2-a6
	endif
		rts
; ===========================================================================

EniDec_GetInlineCopyVal:
		move.w	a3,d3			; starting art tile
		; original didn't need to use a high word
		; this is a 4 cycle loss, though it's usually made up for everywhere else
		move.l	d2,d1			; get vram tile flags
		swap	d1			; (it's in the high word of d2)
		enidec_checktileflags 15,0
		enidec_checktileflags 14,1
		enidec_checktileflags 13,1
		enidec_checktileflags 12,0
		enidec_checktileflags 11,0

		move.w	d5,d1
		move.w	d6,d7			; get remaining bits
		sub.w	a2,d7			; subtract minimum bit number
		bhs.s	.got_enough		; if we're beyond that, branch
		move.w	d7,d6
		addi.w	#16,d6			; 16 bits = 2 bytes
		neg.w	d7			; calculate bit deficit
		lsl.w	d7,d1			; make space for this many bits
		move.b	(a0),d5			; get next byte
		rol.b	d7,d5			; make the upper X bits the lower X bits
		add.w	d7,d7
		and.w	.andvalues-2(pc,d7.w),d5; only keep X lower bits
		add.w	d5,d1			; compensate for the bit deficit
.got_field:
		move.w	a2,d0
		add.w	d0,d0
		and.w	.andvalues-2(pc,d0.w),d1; only keep as many bits as required
		add.w	d3,d1			; add starting art tile

	;	move.b	(a0)+,d5	; 08 ; get current byte, move onto next byte
	;	lsl.w	#8,d5		; 22 ; shift up by a byte
	;	move.b	(a0)+,d5	; 08 ; store next byte in lower register byte
					; 38

		; saves 4 cycles per branch, at the cost of saving and restoring a6, and setting up the register
		; those caveats add around 24 cycles, but from my tests, it usually results in a speedup
		move.b	(a0)+,(a6)+	; 12 ; temporarily write into the destination
		move.b	(a0)+,(a6)+	; 12
		move.w	-(a6),d5	; 10 ; move result to d5, set destination back to correct spot
					; 34
		rts
; ---------------------------------------------------------------------------
.andvalues:
		dc.w	 1,    3,    7,   $F
		dc.w   $1F,  $3F,  $7F,  $FF
		dc.w  $1FF, $3FF, $7FF, $FFF
		dc.w $1FFF,$3FFF,$7FFF,$FFFF
; ---------------------------------------------------------------------------
.got_exact:
		moveq	#16,d6		; 16 bits = 2 bytes
		bra.s	.got_field
; ---------------------------------------------------------------------------
.got_enough:
		beq.s	.got_exact	; if the exact number of bits are leftover, branch
		lsr.w	d7,d1		; remove unneeded bits
		move.w	a2,d0
		add.w	d0,d0
		and.w	.andvalues-2(pc,d0.w),d1	; only keep as many bits as required
		add.w	d3,d1		; add starting art tile
		move.w	a2,d0		; store number of bits used up by inline copy
	;	bra.s	EniDec_ChkGetNextByte	; move onto next byte

EniDec_ChkGetNextByte:
		sub.w	d0,d6		; subtract d0 from d6
		cmpi.w	#8,d6		; has it hit 8 or lower?
		bhi.s	.nonewbyte	; if not, branch
		addq.w	#8,d6		; 8 bits = 1 byte
		; shift lowest byte to highest byte, and load a new value into low byte
		asl.w	#8,d5		; 22 ; shift up by a byte
		move.b	(a0)+,d5	; 08 ; store next byte in lower register byte
					; 30
	;	move.b	d5,(a6)+	; 08
	;	move.b	(a0)+,(a6)+	; 12
	;	move.w	-(a6),d5	; 10
					; 30, sad.
.nonewbyte:
		rts
; ---------------------------------------------------------------------------
	if _Eni_Assembler<>1
		popo			; restore previous options
	endif
; ===========================================================================

; sub_188C:
EniDec_FetchByte:
		sub.w	d0,d6					; subtract length of current entry from shift value so that next entry is read next time around
		cmpi.w	#9,d6					; does a new byte need to be read?
		bhs.s	.locret					; if not, branch
		addq.w	#8,d6
		asl.w	#8,d5
		move.b	(a0)+,d5
.locret:
		rts
; End of function EniDec_FetchByte

; ===========================================================================
; ---------------------------------------------------------------------------
; For format explanation see https://segaretro.org/Kosinski_compression
; New faster version written by vladikcomper, with additional improvements
; by MarkeyJester and Flamewing
; ---------------------------------------------------------------------------
; Permission to use, copy, modify, and/or distribute this software for any
; purpose with or without fee is hereby granted.
;
; THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
; WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
; MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
; ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
; WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
; ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT
; OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
; ---------------------------------------------------------------------------
; FUNCTION:
; 	KosDec
;
; DESCRIPTION
; 	Kosinski Decompressor
;
; INPUT:
; 	a0	source address
; 	a1	destination address
; ---------------------------------------------------------------------------
_Kos_Assembler:		equ 1	; ASM68K = 0, AS = 1
; ---------------------------------------------------------------------------
_Kos_UseLUT:		equ 1
_Kos_LoopUnroll:	equ 3
_Kos_ExtremeUnrolling:	equ 1
; ---------------------------------------------------------------------------

    if _Kos_Assembler<>0
_Kos_RunBitStream macro
	dbra	d2,.skip
	moveq	#7,d2					; We have 8 new bits, but will use one up below.
	move.b	d1,d0					; Use the remaining 8 bits.
	not.w	d3						; Have all 16 bits been used up?
	bne.s	.skip					; Branch if not.
	move.b	(a0)+,d0				; Get desc field low-byte.
	move.b	(a0)+,d1				; Get desc field hi-byte.
	if _Kos_UseLUT<>0
		move.b	(a4,d0.w),d0		; Invert bit order...
		move.b	(a4,d1.w),d1		; ... for both bytes.
	endif
.skip
	endm
    else
_Kos_RunBitStream macro
	dbra	d2,.skip\@
	moveq	#7,d2					; We have 8 new bits, but will use one up below.
	move.b	d1,d0					; Use the remaining 8 bits.
	not.w	d3						; Have all 16 bits been used up?
	bne.s	.skip\@					; Branch if not.
	move.b	(a0)+,d0				; Get desc field low-byte.
	move.b	(a0)+,d1				; Get desc field hi-byte.
	if _Kos_UseLUT<>0
		move.b	(a4,d0.w),d0		; Invert bit order...
		move.b	(a4,d1.w),d1		; ... for both bytes.
	endif
.skip\@
	endm
    endif

_Kos_ReadBit macro
	if _Kos_UseLUT<>0
		add.b	d0,d0				; Get a bit from the bitstream.
	else
		lsr.b	#1,d0				; Get a bit from the bitstream.
	endif
	endm
; ===========================================================================

; Kosinski decompression algorithm
; ---------------------------------------------------------------------------
KosDec:
	if _Kos_LoopUnroll>0
		moveq	#(1<<_Kos_LoopUnroll)-1,d7
	endif
	if _Kos_UseLUT<>0
		moveq	#0,d0
		moveq	#0,d1
		lea	KosDec_ByteMap(pc),a4	; Load LUT pointer.
	endif
	move.b	(a0)+,d0				; Get desc field low-byte.
	move.b	(a0)+,d1				; Get desc field hi-byte.
	if _Kos_UseLUT<>0
		move.b	(a4,d0.w),d0		; Invert bit order...
		move.b	(a4,d1.w),d1		; ... for both bytes.
	endif
	moveq	#7,d2					; Set repeat count to 8.
	moveq	#0,d3					; d3 will be desc field switcher.
	bra.s	.FetchNewCode
; ---------------------------------------------------------------------------
.FetchCodeLoop:
	; Code 1 (Uncompressed byte).
	_Kos_RunBitStream
	move.b	(a0)+,(a1)+

.FetchNewCode:
	_Kos_ReadBit
	bcs.s	.FetchCodeLoop			; If code = 1, branch.

	; Codes 00 and 01.
	moveq	#-1,d5
	lea	(a1),a5
	_Kos_RunBitStream
	if _Kos_ExtremeUnrolling<>0
		_Kos_ReadBit
		bcs.w	.Code_01

		; Code 00 (Dictionary ref. short).
		_Kos_RunBitStream
		_Kos_ReadBit
		bcs.s	.Copy45
		_Kos_RunBitStream
		_Kos_ReadBit
		bcs.s	.Copy3
		_Kos_RunBitStream
		move.b	(a0)+,d5				; d5 = displacement.
		adda.w	d5,a5
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		bra.s	.FetchNewCode
	; ---------------------------------------------------------------------------
.Copy3:
		_Kos_RunBitStream
		move.b	(a0)+,d5				; d5 = displacement.
		adda.w	d5,a5
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		bra.w	.FetchNewCode
; ---------------------------------------------------------------------------
.Copy45:
		_Kos_RunBitStream
		_Kos_ReadBit
		bcs.s	.Copy5
		_Kos_RunBitStream
		move.b	(a0)+,d5				; d5 = displacement.
		adda.w	d5,a5
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		bra.w	.FetchNewCode
; ---------------------------------------------------------------------------
.Copy5:
		_Kos_RunBitStream
		move.b	(a0)+,d5				; d5 = displacement.
		adda.w	d5,a5
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		move.b	(a5)+,(a1)+
		bra.w	.FetchNewCode
; ---------------------------------------------------------------------------
	else
		moveq	#0,d4					; d4 will contain copy count.
		_Kos_ReadBit
		bcs.s	.Code_01

		; Code 00 (Dictionary ref. short).
		_Kos_RunBitStream
		_Kos_ReadBit
		addx.w	d4,d4
		_Kos_RunBitStream
		_Kos_ReadBit
		addx.w	d4,d4
		_Kos_RunBitStream
		move.b	(a0)+,d5				; d5 = displacement.

.StreamCopy:
		adda.w	d5,a5
		move.b	(a5)+,(a1)+				; Do 1 extra copy (to compensate +1 to copy counter).

.copy:
		move.b	(a5)+,(a1)+
		dbra	d4,.copy
		bra.w	.FetchNewCode
	endif
; ---------------------------------------------------------------------------
.Code_01:
	moveq	#0,d4					; d4 will contain copy count.
	; Code 01 (Dictionary ref. long / special).
	_Kos_RunBitStream
	move.b	(a0)+,d6				; d6 = %LLLLLLLL.
	move.b	(a0)+,d4				; d4 = %HHHHHCCC.
	move.b	d4,d5					; d5 = %11111111 HHHHHCCC.
	lsl.w	#5,d5					; d5 = %111HHHHH CCC00000.
	move.b	d6,d5					; d5 = %111HHHHH LLLLLLLL.
	if _Kos_LoopUnroll<>3
		andi.w	#7,d4				; d4 = %00000CCC.
	else
		and.w	d7,d4				; d4 = %00000CCC.
	endif
	bne.s	.StreamCopy				; if CCC=0, branch.

	; special mode (extended counter)
	move.b	(a0)+,d4				; Read cnt
	beq.s	.Quit					; If cnt=0, quit decompression.
	subq.b	#1,d4
	beq.w	.FetchNewCode			; If cnt=1, fetch a new code.

	adda.w	d5,a5
	move.b	(a5)+,(a1)+				; Do 1 extra copy (to compensate +1 to copy counter).
	if _Kos_LoopUnroll>0
		move.w	d4,d6
		not.w	d6
		and.w	d7,d6
		add.w	d6,d6
		lsr.w	#_Kos_LoopUnroll,d4
		jmp	.largecopy(pc,d6.w)
	endif
; ---------------------------------------------------------------------------
.largecopy:
	if _Kos_Assembler<>0
		rept (1<<_Kos_LoopUnroll)
			move.b	(a5)+,(a1)+
		endm
	else
		rept (1<<_Kos_LoopUnroll)
			move.b	(a5)+,(a1)+
		endr
	endif
	dbra	d4,.largecopy
	bra.w	.FetchNewCode
; ---------------------------------------------------------------------------
	if _Kos_ExtremeUnrolling<>0
.StreamCopy:
		adda.w	d5,a5
		move.b	(a5)+,(a1)+				; Do 1 extra copy (to compensate +1 to copy counter).
		if _Kos_LoopUnroll<>3
			eori.w	#7,d4
		else
			eor.w	d7,d4
		endif
		add.w	d4,d4
		jmp	.mediumcopy(pc,d4.w)
; ---------------------------------------------------------------------------
.mediumcopy:
		if _Kos_Assembler<>0
			rept 8
				move.b	(a5)+,(a1)+
			endm
		else
			rept 8
				move.b	(a5)+,(a1)+
			endr
		endif
		bra.w	.FetchNewCode
	endif
; ---------------------------------------------------------------------------
.Quit:
	rts								; End of function KosDec.
; ===========================================================================
	if _Kos_UseLUT<>0
KosDec_ByteMap:
	dc.b	$00,$80,$40,$C0,$20,$A0,$60,$E0,$10,$90,$50,$D0,$30,$B0,$70,$F0
	dc.b	$08,$88,$48,$C8,$28,$A8,$68,$E8,$18,$98,$58,$D8,$38,$B8,$78,$F8
	dc.b	$04,$84,$44,$C4,$24,$A4,$64,$E4,$14,$94,$54,$D4,$34,$B4,$74,$F4
	dc.b	$0C,$8C,$4C,$CC,$2C,$AC,$6C,$EC,$1C,$9C,$5C,$DC,$3C,$BC,$7C,$FC
	dc.b	$02,$82,$42,$C2,$22,$A2,$62,$E2,$12,$92,$52,$D2,$32,$B2,$72,$F2
	dc.b	$0A,$8A,$4A,$CA,$2A,$AA,$6A,$EA,$1A,$9A,$5A,$DA,$3A,$BA,$7A,$FA
	dc.b	$06,$86,$46,$C6,$26,$A6,$66,$E6,$16,$96,$56,$D6,$36,$B6,$76,$F6
	dc.b	$0E,$8E,$4E,$CE,$2E,$AE,$6E,$EE,$1E,$9E,$5E,$DE,$3E,$BE,$7E,$FE
	dc.b	$01,$81,$41,$C1,$21,$A1,$61,$E1,$11,$91,$51,$D1,$31,$B1,$71,$F1
	dc.b	$09,$89,$49,$C9,$29,$A9,$69,$E9,$19,$99,$59,$D9,$39,$B9,$79,$F9
	dc.b	$05,$85,$45,$C5,$25,$A5,$65,$E5,$15,$95,$55,$D5,$35,$B5,$75,$F5
	dc.b	$0D,$8D,$4D,$CD,$2D,$AD,$6D,$ED,$1D,$9D,$5D,$DD,$3D,$BD,$7D,$FD
	dc.b	$03,$83,$43,$C3,$23,$A3,$63,$E3,$13,$93,$53,$D3,$33,$B3,$73,$F3
	dc.b	$0B,$8B,$4B,$CB,$2B,$AB,$6B,$EB,$1B,$9B,$5B,$DB,$3B,$BB,$7B,$FB
	dc.b	$07,$87,$47,$C7,$27,$A7,$67,$E7,$17,$97,$57,$D7,$37,$B7,$77,$F7
	dc.b	$0F,$8F,$4F,$CF,$2F,$AF,$6F,$EF,$1F,$9F,$5F,$DF,$3F,$BF,$7F,$FF
	endif
; ===========================================================================




; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to add all entries from a PLC list to the PLC queue
;
; Input:
;    d0 = index of PLC list
; ---------------------------------------------------------------------------

; Update this equate if you change the UNDERLYING compression format
; to something other than Kosinski (e.g. KosPlusDec for Kosinski+ Moduled).
PLC_Decompressor:	equ KosDec

; ---------------------------------------------------------------------------

AddPLC_Direct:	; a1 = already points to the start of a PLC list (skip PLC ID system)
		movem.l	a1-a2,-(sp)				; store register data
		bra.s	AddPLC_ListSet				; PLC list was already set in a1
; ---------------------------------------------------------------------------

NewPLC:		; like AddPLC, but clear the PLC queue first
		bsr.s	ClearPLC				; clear previous PLC list
; ---------------------------------------------------------------------------

AddPLC:		; load a PLC list via the regular PLC ID system
		movem.l	a1-a2,-(sp)				; store register data
		lea	(ArtLoadCues).l,a1			; load PLC list address
		add.w	d0,d0					; double for word-based indexing
		move.w	(a1,d0.w),d0				; load correct relative add address
		lea	(a1,d0.w),a1				; add and load actual address of list

AddPLC_ListSet:
		move.w	(a1)+,d0				; load size of list
		bmi.s	.return					; if there is no list, branch

		lea	(v_plc_buffer).w,a2			; load PLC process list
	.findspace:
		tst.l	(a2)					; is this slot taken?
		beq.s	.fillQueue				; if not, branch
		addq.w	#plc_slot_size,a2			; advance to next slot
		bra.s	.findspace				; recheck

.fillQueue:
		cmpa.l	#v_plc_buffer_only_end,a2		; is PLC queue full?
		bhs.s	.overflow				; if yes, overflow...
		move.l	(a1)+,(a2)+				; copy Nemesis art address
		move.w	(a1)+,(a2)+				; copy VRAM location to dump to
		dbf	d0,.fillQueue				; repeat for all entries

	.return:
		movem.l	(sp)+,a1-a2				; restore register data
		rts						; return
; ---------------------------------------------------------------------------

.overflow:
	ifdef RaiseError
		RaiseError "PLC queue overflow"			; show a proper error message if vladikcomper's debugger is installed
	else
		; WARNING: This will just silently drop the new PLC request and move on like nothing happened!
		bra.s	.return					; otherwise, just silently return...
	endif
; End of function AddPLC

; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to clear the PLC queue and all helper variables
; ---------------------------------------------------------------------------

ClearPLC:
		lea	(v_plc_buffer).w,a2			; load PLC process list
		moveq	#(v_plc_buffer_end-v_plc_buffer)/4-1,d1	; set size of list
	.loop:	clr.l	(a2)+					; clear PLC process list
		dbf	d1,.loop				; repeat until entire list is cleared
		rts						; return
; End of function ClearPLC

; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to directly load a full PLC list, blocking until done.
; ---------------------------------------------------------------------------
; Input:
;    d0 = index of PLC list
; ---------------------------------------------------------------------------

QuickPLC:
		bsr.w	NewPLC					; write PLC ID to new queue on the fly...
; ---------------------------------------------------------------------------

.loop:
		move.b	#id_VBlank_PaletteFade,(v_vblank_routine).w ; set VBlank routine (palette fade is good enough)
		bsr.w	WaitForVBlank				; execute PLC and DMA in VBlank
		tst.l	(v_plc_buffer).w			; is more work to be done?
		bne.s	.loop					; if yes, loop
		tst.b	(v_plc_Busy).w				; has last entry failed to get DMA'd in time?
		bne.s	.loop					; if yes, VBlank for one extra frame
		rts						; return
; End of function QuickPLC


; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to execute PLC (decompress queued entries and queue for DMA)
; ---------------------------------------------------------------------------

ExecutePLC:
		tst.l	(v_plc_buffer).w			; does PLC queue contain any work for us?
		beq.s	.queueEmpty				; if not, branch

		movem.l	d0-a6,-(sp)				; backup all registers
		move.w	#Art_Buffer,(v_plc_BufferPtr).w		; reset decompression buffer pointer to start
		bsr.s	.executePLC				; execute the next PLC entry
		movem.l	(sp)+,d0-a6				; restore backed-up registers

	.queueEmpty:
		rts						; nothing to do
; ---------------------------------------------------------------------------

.executePLC:
		tst.b	(v_plc_Modules).w			; is multi-module decompression currently in progress?
		bne.s	.decompressAndQueueDMA			; if yes, continue decompressing next module
		; fresh entry...

; ---------------------------------------------------------------------------
; Process PLC queue (get next entry, prepare variables, get module count...)
; ---------------------------------------------------------------------------

.getNewPLCEntry:
		lea	(v_plc_buffer).w,a0			; get next entry of PLC queue
		move.l	(a0)+,d0				; get art offset
		move.w	(a0)+,(v_plc_VRAMAddr).w		; remember start VRAM address
		movea.l	d0,a0					; get art pointer

		move.w	(a0)+,d2				; get moduled header
		move.l	a0,(v_plc_ArtPtr).w			; remember start address of compressed data
		move.w	d2,d3					; copy module header
		and.w	#$F000,d2				; high nybble contains number of total modules - 1
		rol.w	#4,d2					; move to low nybble
		and.w	#$0FFF,d3				; get size of the last module
		seq.b	d3					; d3 = 0 if last module size is non-zero, -1 otherwise
		add.b	d3,d2					; reduce number of modules if the last module's size is zero

		addq.b	#1,d2					; make module count 1-based
		move.b	d2,(v_plc_Modules).w			; get number of modules to decompress
		; begin decompressing first module...

; ---------------------------------------------------------------------------
; Decompress a single module and queue it for DMA
; ---------------------------------------------------------------------------

.decompressAndQueueDMA:
		movea.w	(v_plc_BufferPtr).w,a1			; a1 = decompression buffer
		move.l	(v_plc_ArtPtr).w,a0			; a0 = compressed art pointer

		bsr.w	PLC_Decompressor			; decompress module to buffer using the specified decompressor

	if PLC_Decompressor=KosDec ; <== DO NOT CHANGE! This special case is ONLY relevant for regular KosDec, it must NOT be used with KosPlusDec or any other format!
		; Regular Kosinski-Moduled compression has a unique quirk not found in any other moduled compression:
		; "[...] all modules but the last are padded out to a size which is a multiple of $10 bytes."
		; Because of this, we need to manually adjust the compressed art pointer to account for it.
		move.l	(v_plc_ArtPtr).w,d0			; get base compressed art offset before decompression began
		sub.l	a0,d0					; subtract by actual end of pointer after compression
		andi.l	#$F,d0					; default limit is a maximum of 16 KosM padding bytes
		adda.l	d0,a0					; adjust final art pointer to account for KosM padding
	endif
		move.l	a0,(v_plc_ArtPtr).w			; remember compressed art pointer

		movea.w	(v_plc_BufferPtr).w,a0			; a0 = source
		move.w	a1,d3					; d3 = end of buffer
		sub.w	a0,d3					; d3 = size of decompressed module
		add.w	d3,(v_plc_BufferPtr).w			; adjust decompression buffer pointer
		move.l	a0,d1					; d1 = source address
		andi.l	#$FFFFFF,d1				; mask to 24-bit address
		move.w	(v_plc_VRAMAddr).w,d2			; d2 = destination VRAM address
		add.w	d3,(v_plc_VRAMAddr).w			; adjust destination VRAM address
		lsr.w	#1,d3					; d3 = DMA transfer length (transfer size / 2)

		move.w	sr,-(sp)				; remember interrupt state
		disable_ints					; need to disable interrupts while accessing DMA queue
		jsr	(QueueDMATransfer).l			; queue decompressed art to be DMA'd
		move.w	(sp)+,sr				; restore previous interrupt state

		subq.b	#1,(v_plc_Modules).w			; decrement number of remaining modules
		bne.s	.return					; if this is a multi-module asset and more modules are left to do, branch
		; all modules for this entry are completed, go to next PLC entry...

; ---------------------------------------------------------------------------
; When a single PLC entry (with all modules) has been fully decompressed
; ---------------------------------------------------------------------------

.entryCompleted:
		; Shift the whole PLC queue 6 bytes to the left
		lea	(v_plc_buffer).w,a0			; load PLC process list
		moveq	#(v_plc_buffer_only_end-v_plc_buffer-plc_slot_size)/4-1,d0 ; set size of list
	.loop:	move.l	plc_slot_size(a0),(a0)+			; shift contents of PLC buffer up 6 bytes
		dbf	d0,.loop				; repeat until done

		; Properly 'POP' last entry
		if (v_plc_buffer_only_end-v_plc_buffer-plc_slot_size)&2
			move.w	plc_slot_size(a0),(a0)		; pop trailing word of last entry
		endif
		clr.l	(v_plc_buffer_only_end-plc_slot_size+0).w ; clear art location of last entry
		clr.w	(v_plc_buffer_only_end-plc_slot_size+4).w ; clear VRAM dump location of last entry

		; Immediately execute the next PLC entry if it's small enough to fit into the buffer
		tst.l	(v_plc_buffer).w			; are more tasks in the PLC queue?
		beq.s	.return					; if not, branch
		movea.l	(v_plc_buffer).w,a0			; get art location of next entry from PLC queue
		move.w	(a0),d0					; get module header of art data
		move.w	#Art_Buffer_End,d1			; get end location of decompression buffer
		sub.w	(v_plc_BufferPtr).w,d1			; d1 = remaining space in buffer
		cmp.w	d1,d0					; is remaining space in buffer big enough for the next entry?
		bge.s	.return					; if not, branch
		movea.w	(VDP_Command_Buffer_Slot).w,a0		; get current DMA queue length
		cmpa.w	#VDP_Command_Buffer_Slot,a0		; is DMA queue already full?
		bne.w	.getNewPLCEntry				; if not, immediately execute next PLC entry

.return:
		rts						; return
; End of function ExecutePLC

; ---------------------------------------------------------------------------
; ===========================================================================

