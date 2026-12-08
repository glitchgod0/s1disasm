; ==============================================================================
; ------------------------------------------------------------------------------
; Nemesis decompression routine
; ------------------------------------------------------------------------------
; Optimized by vladikcomper
; ------------------------------------------------------------------------------

NemDec_RAM:
		movem.l	d0-a1/a3-a6,-(sp)
		lea	NemDec_WriteRowToRAM(pc),a3
		bra.s	NemDec_Main

; ------------------------------------------------------------------------------
NemDec:
		movem.l	d0-a1/a3-a6,-(sp)
		lea	(vdp_data_port).l,a4	; load VDP Data Port     
		lea	NemDec_WriteRowToVDP(pc),a3

NemDec_Main:
		lea	(v_ngfx_buffer).w,a1	; load Nemesis decompression buffer
		move.w	(a0)+,d2		; get number of patterns
		bpl.s	.skip			; are we in Mode 0?
		lea	$A(a3),a3		; if not, use Mode 1
	.skip:	lsl.w	#3,d2
		movea.w	d2,a5
		moveq	#7,d3
		moveq	#0,d2
		moveq	#0,d4
		bsr.w	NemDec_BuildCodeTable
		move.b	(a0)+,d5		; get first byte of compressed data
		asl.w	#8,d5			; shift up by a byte
		move.b	(a0)+,d5		; get second byte of compressed data
		move.w	#$10,d6			; set initial shift value
		bsr.s	NemDec2
		movem.l	(sp)+,d0-a1/a3-a6
		rts

; ---------------------------------------------------------------------------
; Part of the Nemesis decompressor, processes the actual compressed data
; ---------------------------------------------------------------------------

NemDec2:
		move.w	d6,d7
		subq.w	#8,d7			; get shift value
		move.w	d5,d1
		lsr.w	d7,d1			; shift so that high bit of the code is in bit position 7
		cmpi.b	#%11111100,d1		; are the high 6 bits set?
		bcc.s	NemDec_InlineData	; if they are, it signifies inline data
		andi.w	#$FF,d1
		add.w	d1,d1
		sub.b	(a1,d1.w),d6		; ~~ subtract from shift value so that the next code is read next time around
		cmpi.w	#9,d6			; does a new byte need to be read?
		bcc.s	.skip			; if not, branch
		addq.w	#8,d6
		asl.w	#8,d5
		move.b	(a0)+,d5		; read next byte
	.skip:	move.b	1(a1,d1.w),d1
		move.w	d1,d0
		andi.w	#$F,d1			; get palette index for pixel
		andi.w	#$F0,d0

NemDec_GetRepeatCount:
		lsr.w	#4,d0			; get repeat count

NemDec_WritePixel:
		lsl.l	#4,d4			; shift up by a nybble
		or.b	d1,d4			; write pixel
		dbf	d3,NemDec_WritePixelLoop; ~~
		jmp	(a3)			; otherwise, write the row to its destination
; ---------------------------------------------------------------------------

NemDec3:
NemPCD_NewRow:
		moveq	#0,d4			; reset row
		moveq	#7,d3			; reset nybble counter

NemDec_WritePixelLoop:
		dbf	d0,NemDec_WritePixel
		bra.s	NemDec2
; ---------------------------------------------------------------------------

NemDec_InlineData:
		subq.w	#6,d6			; 6 bits needed to signal inline data
		cmpi.w	#9,d6
		bcc.s	.skip
		addq.w	#8,d6
		asl.w	#8,d5
		move.b	(a0)+,d5
	.skip:	subq.w	#7,d6			; and 7 bits needed for the inline data itself
		move.w	d5,d1
		lsr.w	d6,d1			; shift so that low bit of the code is in bit position 0
		move.w	d1,d0
		andi.w	#$F,d1			; get palette index for pixel
		andi.w	#$70,d0			; high nybble is repeat count for pixel
		cmpi.w	#9,d6
		bcc.s	NemDec_GetRepeatCount
		addq.w	#8,d6
		asl.w	#8,d5
		move.b	(a0)+,d5
		bra.s	NemDec_GetRepeatCount

; ---------------------------------------------------------------------------
; Subroutines to output decompressed entry
; Selected depending on current decompression mode
; ---------------------------------------------------------------------------

NemDec_WriteRowToVDP:
NemPCD_WriteRowToVDP:
loc_1502:
		move.l	d4,(a4)			; write 8-pixel row
		subq.w	#1,a5
		move.w	a5,d4			; have all the 8-pixel rows been written?
		bne.s	NemDec3			; if not, branch
		rts
; ---------------------------------------------------------------------------

NemDec_WriteRowToVDP_XOR:
NemPCD_WriteRowToVDP_XOR:
		eor.l	d4,d2			; XOR the previous row by the current row
		move.l	d2,(a4)			; and write the result
		subq.w	#1,a5
		move.w	a5,d4
		bne.s	NemDec3
		rts
; ---------------------------------------------------------------------------

NemDec_WriteRowToRAM:
NemPCD_WriteRowToRAM:
		move.l	d4,(a4)+		; write 8-pixel row
		subq.w	#1,a5
		move.w	a5,d4			; have all the 8-pixel rows been written?
		bne.s	NemDec3			; if not, branch
		rts
; ---------------------------------------------------------------------------

NemDec_WriteRowToRAM_XOR:
NemPCD_WriteRowToRAM_XOR:
		eor.l	d4,d2			; XOR the previous row by the current row
		move.l	d2,(a4)+		; and write the result
		subq.w	#1,a5
		move.w	a5,d4
		bne.s	NemDec3
		rts

; ---------------------------------------------------------------------------
; Part of the Nemesis decompressor, builds the code table (in RAM)
; ---------------------------------------------------------------------------

NemDec4:
NemDec_BuildCodeTable:
		move.b	(a0)+,d0		; read first byte

.ChkEnd:
		cmpi.b	#$FF,d0			; has the end of the code table description been reached?
		bne.s	.NewPalIndex		; if not, branch
		rts
; ---------------------------------------------------------------------------

.NewPalIndex:
		move.w	d0,d7

.ItemLoop:
		move.b	(a0)+,d0		; read next byte
		bmi.s	.ChkEnd			; ~~
		move.b	d0,d1
		andi.w	#$F,d7			; get palette index
		andi.w	#$70,d1			; get repeat count for palette index
		or.w	d1,d7			; combine the two
		andi.w	#$F,d0			; get the length of the code in bits
		move.b	d0,d1
		lsl.w	#8,d1
		or.w	d1,d7			; combine with palette index and repeat count to form code table entry
		moveq	#8,d1
		sub.w	d0,d1			; is the code 8 bits long?
		bne.s	.ItemShortCode		; if not, a bit of extra processing is needed
		move.b	(a0)+,d0		; get code
		add.w	d0,d0			; each code gets a word-sized entry in the table
		move.w	d7,(a1,d0.w)		; store the entry for the code
		bra.s	.ItemLoop		; repeat
; ---------------------------------------------------------------------------

.ItemShortCode:
		move.b	(a0)+,d0		; get code
		lsl.w	d1,d0			; shift so that high bit is in bit position 7
		add.w	d0,d0			; get index into code table
		moveq	#1,d5
		lsl.w	d1,d5
		subq.w	#1,d5			; d5 = 2^d1 - 1
		lea	(a1,d0.w),a6		; ~~

.ItemShortCodeLoop:
		move.w	d7,(a6)+		; ~~ store entry
		dbf	d5,.ItemShortCodeLoop	; repeat for required number of entries
		bra.s	.ItemLoop
; ===========================================================================

		
; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to add entries from a given Pattern Load Cue list ID to the
; PLC decompression queue (decompressed later during VBlank)
; ---------------------------------------------------------------------------
; ARGUMENTS
; d0 = index of PLC list
; ---------------------------------------------------------------------------
; NOTICE: This subroutine does not check for buffer overruns. The programmer
;         (or hacker) is responsible for making sure that no more than
;         16 load requests are copied into the buffer.
;         _________DO NOT PUT MORE THAN 16 LOAD REQUESTS IN A LIST!__________
;         (or if you change the size of Plc_Buffer, the limit becomes (Plc_Buffer_Only_End-Plc_Buffer)/plc_slot_size)
; ---------------------------------------------------------------------------

; LoadPLC:
AddPLC:
		movem.l	a1-a2,-(sp)				; store register data
		lea	(ArtLoadCues).l,a1			; load PLC list address
		add.w	d0,d0					; double for word-based indexing
		move.w	(a1,d0.w),d0				; load correct relative add address
		lea	(a1,d0.w),a1				; add and load actual address of list
		lea	(v_plc_buffer).w,a2			; load PLC process list

.findspace:
		tst.l	(a2)					; is this slot taken?
		beq.s	.copytoRAM				; if not, branch
		addq.w	#plc_slot_size,a2			; advance to next slot
		bra.s	.findspace				; recheck
; ===========================================================================

.copytoRAM:
		move.w	(a1)+,d0				; load size of list
		bmi.s	.return					; if there is no list, branch

.loop:
		move.l	(a1)+,(a2)+				; copy Nemesis art address
		move.w	(a1)+,(a2)+				; copy VRAM location to dump to
		dbf	d0,.loop				; repeat for all entries

.return:
		movem.l	(sp)+,a1-a2				; restore register data
		rts						; return
; End of function AddPLC

; ===========================================================================
; ---------------------------------------------------------------------------
; Identical to AddPLC, but also stops the current PLC process, and loads
; a brand new queue. (The same 16th entry warning as above applies!)
; ---------------------------------------------------------------------------

; LoadPLC2:
NewPLC:
		movem.l	a1-a2,-(sp)				; store register data
		lea	(ArtLoadCues).l,a1			; load PLC list address
		add.w	d0,d0					; double for word-based indexing
		move.w	(a1,d0.w),d0				; load correct relative add address
		lea	(a1,d0.w),a1				; add and load actual address of list
		bsr.s	ClearPLC				; clear the current PLC entries first
		lea	(v_plc_buffer).w,a2			; load PLC process list
		move.w	(a1)+,d0				; load size of list
		bmi.s	.return					; if there is no list, branch

.loop:
		move.l	(a1)+,(a2)+				; copy Nemesis art address
		move.w	(a1)+,(a2)+				; copy VRAM location to dump to
		dbf	d0,.loop				; repeat for all entries

.return:
		movem.l	(sp)+,a1-a2				; restore register data
		rts						; return
; End of function NewPLC

; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to clear the pattern load cues
; Clear the pattern load queue ($FFF680 - $FFF700)
; ---------------------------------------------------------------------------

ClearPLC:
		lea	(v_plc_buffer).w,a2			; load PLC process list
		moveq	#(v_plc_buffer_end-v_plc_buffer)/4-1,d0	; set size of list

.loop:
		clr.l	(a2)+					; clear PLC process list
		dbf	d0,.loop				; repeat until entire list is cleared
		rts						; return
; End of function ClearPLC

; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to	check the PLC buffer and begin decompression if it contains
; anything. ProcessPLC handles the actual decompression during VBlank
; ---------------------------------------------------------------------------

RunPLC:
		tst.l	(v_plc_buffer).w			; are there any PLC entries left to process?
		beq.s	.return					; if not, branch
		tst.w	(v_plc_patternsleft).w			; is a section counter already set (is art already being decompressed)?
		bne.s	.return					; if so, branch

		movea.l	(v_plc_buffer).w,a0			; load address of first entry's art
		lea	(NemPCD_WriteRowToVDP).l,a3		; load address of dumping routine to use (VDP variant)
		lea	(v_ngfx_buffer).w,a1			; load RLE huffman buffer
		move.w	(a0)+,d2				; load number of sections to decompress (Each section is $20 bytes)
		bpl.s	.skipXor				; if this data doesn't use XOR variant, branch
		adda.w	#NemPCD_WriteRowToVDP_XOR-NemPCD_WriteRowToVDP,a3 ; advance to XOR variant
; loc_160E:
.skipXor:
		andi.w	#$7FFF,d2				; clear XOR flag

	if FixBugs=0
		; Relocated to bugfix below
		move.w	d2,(v_plc_patternsleft).w		; save section counter
	endif
		bsr.w	NemDec_BuildCodeTable			; decompress the huffman tree RLE table
		move.b	(a0)+,d5				; load lookup field
		asl.w	#8,d5					; ''
		move.b	(a0)+,d5				; ''
		moveq	#$10,d6					; prepare bit shift counter (shifting up to a word in size)
		moveq	#0,d0					; clear d0
		move.l	a0,(v_plc_buffer).w			; store current entry address
		move.l	a3,(v_plc_ptrnemcode).w			; store dumping routine (XOR/Non-XOR)
		move.l	d0,(v_plc_repeatcount).w		; clear RLE dump counter
		move.l	d0,(v_plc_paletteindex).w		; clear RLE dump nybble
		move.l	d0,(v_plc_previousrow).w		; clear previous XOR dump
		move.l	d5,(v_plc_dataword).w			; store lookup field
		move.l	d6,(v_plc_shiftvalue).w			; store bit shift counter
	if FixBugs
		; Fix a race condition with Pattern Load Cues
		; https://info.sonicretro.org/SCHG_How-to:Fix_a_race_condition_with_Pattern_Load_Cues
		move.w	d2,(v_plc_patternsleft).w		; save section counter
	endif

.return:
		rts						; return
; End of function RunPLC

; ===========================================================================
; ---------------------------------------------------------------------------
; Subroutine to decompress and dump a specified number of Nemesis-compressed
; PLC tiles from the PLC process list to VRAM. These are called from VBlank,
; probably done to smooth out level loading because of how slow Nemesis is.
; (Note: Process"D"PLC is an old misnomer!)
; ---------------------------------------------------------------------------

; sub_1642: ProcessDPLC_9Tiles:
ProcessPLC_9Tiles:
		tst.w	(v_plc_patternsleft).w			; is a section counter set (is art being decompressed)?
		beq.w	ProcessPLC_Return			; if not, branch (nothing to decompress)

		move.w	#9,(v_plc_framepatternsleft).w		; set tile counter to 9 (number of tiles to decompress in a frame)
		moveq	#0,d0					; clear d0
		move.w	(v_plc_buffer_dest).w,d0		; load VRAM address for this frame
		addi.w	#9*tile_size,(v_plc_buffer_dest).w	; increase address for next frame
		bra.s	ProcessPLC				; continue
; ===========================================================================

; sub_165E: ProcessDPLC2: ProcessPLC_3Tiles:
ProcessPLC_3Tiles:
		tst.w	(v_plc_patternsleft).w			; is a section counter set (is art being decompressed)?
		beq.s	ProcessPLC_Return			; if not, branch (nothing to decompress)

		move.w	#3,(v_plc_framepatternsleft).w		; set tile counter to 3 (number of tiles to decompress in a frame)
		moveq	#0,d0					; clear d0
		move.w	(v_plc_buffer_dest).w,d0		; load VRAM address for this frame
		addi.w	#3*tile_size,(v_plc_buffer_dest).w	; increase address for next frame
		; fall-through to ProcessPLC...
; ---------------------------------------------------------------------------

; loc_1676: ProcessPLC:
ProcessPLC:
		lea	(vdp_control_port).l,a4			; load VDP control port address
		lsl.l	#2,d0					; get address MSB bits and send to LSB of long-word
		lsr.w	#2,d0					; send rest back
		ori.w	#$4000,d0				; set mode bits
		swap	d0					; align for VDP port
		move.l	d0,(a4)					; set VDP address/mode
		subq.w	#4,a4					; move a4 down to VDP data port
		movea.l	(v_plc_buffer).w,a0			; load current entry address
		movea.l	(v_plc_ptrnemcode).w,a3			; load dumping routine to use (XOR/Non-XOR)
		move.l	(v_plc_repeatcount).w,d0		; load RLE dump counter
		move.l	(v_plc_paletteindex).w,d1		; load RLE dump nybble
		move.l	(v_plc_previousrow).w,d2		; load previous XOR dump
		move.l	(v_plc_dataword).w,d5			; load lookup field
		move.l	(v_plc_shiftvalue).w,d6			; load bit shift counter
		lea	(v_ngfx_buffer).w,a1			; load RLE huffman buffer

; loc_16AA:
.loop:
		movea.w	#8,a5					; set size of data to decompress (20 bytes, 1 tile)
		bsr.w	NemPCD_NewRow				; continue the decompression
		subq.w	#1,(v_plc_patternsleft).w		; decrease section count by 1
		beq.s	ProcessPLC_ShiftCue			; if decompression is finished, branch
		subq.w	#1,(v_plc_framepatternsleft).w		; decrease tile counter
		bne.s	.loop					; if still running, branch to decompress another tile

		move.l	a0,(v_plc_buffer).w			; store current entry address
		move.l	a3,(v_plc_ptrnemcode).w			; store dumping routine to use (XOR/Non-XOR)
		move.l	d0,(v_plc_repeatcount).w		; store RLE dump counter
		move.l	d1,(v_plc_paletteindex).w		; store RLE dump nybble
		move.l	d2,(v_plc_previousrow).w		; store previous XOR dump
		move.l	d5,(v_plc_dataword).w			; store lookup field
		move.l	d6,(v_plc_shiftvalue).w			; store bit shift counter

ProcessPLC_Return:
		rts						; return
; ===========================================================================

; loc_16DC:
ProcessPLC_ShiftCue:
		lea	(v_plc_buffer).w,a0			; load PLC process list
		moveq	#(v_plc_buffer_only_end-v_plc_buffer-plc_slot_size)/4-1,d0 ; set size of list

; loc_16E2:
.loop:
		move.l	plc_slot_size(a0),(a0)+			; shift contents of PLC buffer up 6 bytes
		dbf	d0,.loop				; repeat til done

	if FixBugs
		; The above code does not properly 'pop' the 16th PLC entry.
		; Because of this, occupying the 16th slot will cause it to
		; be repeatedly decompressed infinitely.
		; Granted, this could be considered more of an optimisation
		; than a bug: treating the 16th entry as a dummy that
		; should never be occupied makes this code unnecessary.
		; Still, the overhead of this code is minimal.
		if (v_plc_buffer_only_end-v_plc_buffer-plc_slot_size)&2
			move.w	plc_slot_size(a0),(a0)
		endif
		clr.l	(v_plc_buffer_only_end-plc_slot_size).w
	endif

		rts						; return
; End of function ProcessPLC

; ===========================================================================
; ---------------------------------------------------------------------------
; Like AddPLC, but instead of adding entries to a queue to be processed later,
; this will decompress and transfer all entries of the given PLC ID's list
; immediately, blocking until it is done. Does not use or affect the queue.
; ---------------------------------------------------------------------------

QuickPLC:
		lea	(ArtLoadCues).l,a1			; load PLC list address
		add.w	d0,d0					; double for word-based indexing
		move.w	(a1,d0.w),d0				; load correct relative add address
		lea	(a1,d0.w),a1				; add and load actual address of list
		move.w	(a1)+,d1				; load size of list

.loop:
		movea.l	(a1)+,a0				; load Nemesis art address
		moveq	#0,d0					; clear d0
		move.w	(a1)+,d0				; load VRAM dump address
		lsl.l	#2,d0					; get address MSB bits and send to LSB of long-word
		lsr.w	#2,d0					; send rest back
		ori.w	#$4000,d0				; set mode bits
		swap	d0					; align for VDP port
		move.l	d0,(vdp_control_port).l			; set VDP address/mode
		bsr.w	NemDec					; decompress the entire entry
		dbf	d1,.loop				; repeat for all entries in the list
		rts						; return
; End of function QuickPLC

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