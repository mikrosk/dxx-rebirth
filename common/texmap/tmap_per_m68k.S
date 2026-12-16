| This file is part of the DXX-Rebirth project <https://www.dxx-rebirth.com/>.
| It is copyright by its individual contributors, as recorded in the
| project's Git history.  See COPYING.txt at the top level for license
| terms and a link to the Git history.
|
| Perspective texture mapper for m68k (68020-68060 + FPU), after the
| "PER/16" loop of Parallax' tmap_per.asm: the texture coordinates are
| divided by z once per 16 pixels and interpolated in between.
|
| The x86 original divides 64 by 32 bits. The 68060 lacks that instruction,
| so 1/z comes from the FPU. The division for the end of the next span is
| started before the pixels of the current one are drawn, and runs in
| parallel with them.
|
| Distant surfaces are drawn without perspective: the same pixel loops, with
| a constant step and no division.
|
| void tmap_per_opaque_m68k(const tmap_per_args *);
| void tmap_per_masked_m68k(const tmap_per_args *);	skips colour 255
| void tmap_lin_opaque_m68k(const tmap_per_args *);	ignores z
| void tmap_lin_masked_m68k(const tmap_per_args *);
|
| The pixels are drawn in pairs. While one pair is fetched, lit and stored, the
| texture indices of the next one are computed. This order lets the 68060
| execute two instructions per cycle without waiting for an index register,
| 9 cycles per pair by the rules in chapter 10 of its manual.
|
| d0	u:v, both as 6:10	a0	texture, 64x64
| d1	light, level in 8-14	a1	fade table, 256 bytes per level
| d2	pixels left		a2	destination
| d4/d7	texture indices of a pair	a3	light step
| d5/d3	colours of a pair	a4	u:v step
| d6	10			a5/a6	u/v at the start of the next span, as 22:10
| fp0-2	u, v, z at the end of the span
| fp3-5	their steps per span
| fp6	1024/z at the end of the span
| fp7	scratch

#if !defined(__mcoldfire__)

| Offsets into tmap_per_args in scanline.cpp
	.equ	ARG_U,0
	.equ	ARG_V,4
	.equ	ARG_Z,8
	.equ	ARG_DU,12
	.equ	ARG_DV,16
	.equ	ARG_DZ,20
	.equ	ARG_L,24
	.equ	ARG_DL,28
	.equ	ARG_COUNT,32
	.equ	ARG_TEXTURE,36
	.equ	ARG_FADE,40
	.equ	ARG_DEST,44

	.equ	SAVED,11*4+6*12

	.text

	.balign	4
c16:	.single	0r16.0
c1_16:	.single	0r0.0625
c1024:	.single	0r1024.0
| 1/(n-1): step of the last span, which ends at its last pixel
recip:	.single	0r0.0,0r0.0,0r1.0,0r0.5,0r0.3333333333,0r0.25,0r0.2,0r0.1666666667
	.single	0r0.1428571429,0r0.125,0r0.1111111111,0r0.1,0r0.0909090909
	.single	0r0.0833333333,0r0.0769230769,0r0.0714285714,0r0.0666666667

| Texture indices of the first pair
	.macro	INDEX2
	move.l	%d0,%d4
	add.l	%a4,%d0
	move.l	%d0,%d7
	add.l	%a4,%d0
	lsr.w	%d6,%d4
	lsr.w	%d6,%d7
	rol.l	#6,%d4				| v*64+u
	rol.l	#6,%d7
	.endm

| Draws a pair and computes the texture indices of the next one.
	.macro	PAIR_opaque
	move.l	%d1,%d5
	add.l	%a3,%d1
	move.l	%d1,%d3
	move.b	(%a0,%d4.w),%d5
	move.l	%d0,%d4
	add.l	%a4,%d0
	move.b	(%a0,%d7.w),%d3
	lsr.w	%d6,%d4
	move.l	%d0,%d7
	move.b	(%a1,%d5.l),%d5
	rol.l	#6,%d4
	move.b	%d5,(%a2)+
	lsr.w	%d6,%d7
	move.b	(%a1,%d3.l),%d3
	rol.l	#6,%d7
	move.b	%d3,(%a2)+
	add.l	%a3,%d1
	add.l	%a4,%d0
	.endm

	.macro	PAIR_masked
	move.l	%d1,%d5
	add.l	%a3,%d1
	move.l	%d1,%d3
	move.b	(%a0,%d4.w),%d5
	move.l	%d0,%d4
	add.l	%a4,%d0
	move.b	(%a0,%d7.w),%d3
	lsr.w	%d6,%d4
	move.l	%d0,%d7
	add.l	%a3,%d1
	rol.l	#6,%d4
	add.l	%a4,%d0
	lsr.w	%d6,%d7
	cmp.b	#255,%d5
	beq.s	.Lskip1\@
	move.b	(%a1,%d5.l),(%a2)
.Lskip1\@:
	rol.l	#6,%d7
	cmp.b	#255,%d3
	beq.s	.Lskip2\@
	move.b	(%a1,%d3.l),1(%a2)
.Lskip2\@:
	addq.l	#2,%a2
	.endm

| Draws d2 (1 to 65535) pixels with a constant step. INDEX2 comes first.
	.macro	PIXELS kind
	move.w	%d2,%d3
	lsr.w	#1,%d3
	swap	%d2				| the odd pixel, if any
	move.w	%d3,%d2
	bra.s	.Lnext\@
	.balignw	4,0x4e71
.Lpair\@:
	PAIR_\kind
.Lnext\@:
	dbra	%d2,.Lpair\@
	swap	%d2
	lsr.w	#1,%d2
	bcc.s	.Leven\@
	move.l	%d1,%d5
	move.b	(%a0,%d4.w),%d5
	.ifc	\kind,masked
	cmp.b	#255,%d5
	beq.s	.Leven\@
	.endif
	move.b	(%a1,%d5.l),(%a2)
.Leven\@:
	.endm

| The last span ends at its last pixel.
	.macro	SCALE_LAST
	moveq	#16,%d3
	cmp.l	%d3,%d2
	bgt.s	.Lfull\@
	move.l	%d2,%d3
	subq.l	#1,%d3
	fmove.l	%d3,%fp7
	fmul.s	c1_16(%pc),%fp7
	fmul.x	%fp7,%fp3
	fmul.x	%fp7,%fp4
	fmul.x	%fp7,%fp5
.Lfull\@:
	.endm

	.macro	TMAP_PER kind
	movem.l	%d2-%d7/%a2-%a6,-(%sp)
	fmovem.x	%fp2-%fp7,-(%sp)
	move.l	SAVED+4(%sp),%a0

	fmove.l	ARG_U(%a0),%fp0
	fmove.l	ARG_V(%a0),%fp1
	fmove.l	ARG_Z(%a0),%fp2
	fmove.s	c1024(%pc),%fp6
	fdiv.x	%fp2,%fp6
	move.l	ARG_L(%a0),%d1
	move.l	ARG_DL(%a0),%a3
	move.l	ARG_COUNT(%a0),%d2
	move.l	ARG_FADE(%a0),%a1
	move.l	ARG_DEST(%a0),%a2
	moveq	#10,%d6
	fmove.l	ARG_DU(%a0),%fp3
	fmove.l	ARG_DV(%a0),%fp4
	fmove.l	ARG_DZ(%a0),%fp5
	move.l	ARG_TEXTURE(%a0),%a0
	fmul.s	c16(%pc),%fp3
	fmul.s	c16(%pc),%fp4
	fmul.s	c16(%pc),%fp5

	fmove.x	%fp6,%fp7
	fmul.x	%fp0,%fp6
	fmul.x	%fp1,%fp7
	fmove.l	%fp6,%d3
	fmove.l	%fp7,%d4
	move.l	%d3,%a5
	move.l	%d4,%a6
	SCALE_LAST
	fadd.x	%fp5,%fp2
	fmove.s	c1024(%pc),%fp6
	fdiv.x	%fp2,%fp6
	fadd.x	%fp3,%fp0
	fadd.x	%fp4,%fp1
	fmove.x	%fp6,%fp7
	fmul.x	%fp0,%fp6
	fmul.x	%fp1,%fp7

	.balignw	4,0x4e71
.Lspan\@:
	fmove.l	%fp6,%d3
	fmove.l	%fp7,%d4
	move.l	%a5,%d0
	move.l	%a6,%d5
	move.l	%d3,%a5
	move.l	%d4,%a6
	sub.l	%d0,%d3
	sub.l	%d5,%d4
	swap	%d0
	move.w	%d5,%d0
	moveq	#16,%d7
	cmp.l	%d7,%d2
	ble	.Llast\@

	asr.l	#4,%d3
	asr.l	#4,%d4
	swap	%d3
	ext.l	%d4
	clr.w	%d3
	add.l	%d4,%d3
	move.l	%d3,%a4
	sub.l	%d7,%d2
	INDEX2
	SCALE_LAST
| The FPU works on the end of the next span meanwhile.
	fadd.x	%fp5,%fp2
	PAIR_\kind
	fmove.s	c1024(%pc),%fp6
	fdiv.x	%fp2,%fp6
	PAIR_\kind
	PAIR_\kind
	PAIR_\kind
	PAIR_\kind
	fadd.x	%fp3,%fp0
	PAIR_\kind
	fadd.x	%fp4,%fp1
	fmove.x	%fp6,%fp7
	PAIR_\kind
	fmul.x	%fp0,%fp6
	PAIR_\kind
	fmul.x	%fp1,%fp7
	bra	.Lspan\@

.Llast\@:
	fmove.s	recip(%pc,%d2.l*4),%fp5
	fmove.l	%d3,%fp6
	fmove.l	%d4,%fp7
	fmul.x	%fp5,%fp6
	fmul.x	%fp5,%fp7
	fmove.l	%fp6,%d3
	fmove.l	%fp7,%d4
	swap	%d3
	ext.l	%d4
	clr.w	%d3
	add.l	%d4,%d3
	move.l	%d3,%a4
	INDEX2
	PIXELS	\kind

	fmovem.x	(%sp)+,%fp2-%fp7
	movem.l	(%sp)+,%d2-%d7/%a2-%a6
	rts
	.endm

| d0	16:16 to 6:10		a5/a6	u/v as 16:16
| The packed step is rounded, so start again from the exact u and v after
| every 64 pixels.
	.macro	TMAP_LIN kind
	movem.l	%d2-%d7/%a2-%a6,-(%sp)
	move.l	11*4+4(%sp),%a0
	move.l	ARG_DU(%a0),%d3
	move.l	ARG_DV(%a0),%d4
	move.l	ARG_U(%a0),%a5
	move.l	ARG_V(%a0),%a6
	move.l	%d3,%d0
	move.l	%d4,%d1
	lsl.l	#6,%d0
	lsl.l	#6,%d1
	move.l	ARG_COUNT(%a0),-(%sp)
	move.l	%d1,-(%sp)
	move.l	%d0,-(%sp)
	moveq	#32,%d0
	add.l	%d0,%d3
	add.l	%d0,%d4
	asr.l	#6,%d3
	asr.l	#6,%d4
	swap	%d3
	ext.l	%d4
	clr.w	%d3
	add.l	%d4,%d3
	move.l	%d3,%a4
	move.l	ARG_L(%a0),%d1
	move.l	ARG_DL(%a0),%a3
	move.l	ARG_FADE(%a0),%a1
	move.l	ARG_DEST(%a0),%a2
	moveq	#10,%d6
	move.l	ARG_TEXTURE(%a0),%a0

.Lspan\@:
	move.l	%a5,%d0
	move.l	%a6,%d3
	lsl.l	%d6,%d0
	lsr.l	#6,%d3
	add.l	(%sp),%a5
	move.w	%d3,%d0
	add.l	4(%sp),%a6
	moveq	#64,%d2
	cmp.l	8(%sp),%d2
	ble.s	.Lcount\@
	move.l	8(%sp),%d2
.Lcount\@:
	sub.l	%d2,8(%sp)
	INDEX2
	PIXELS	\kind
	tst.l	8(%sp)
	bgt	.Lspan\@

	lea	12(%sp),%sp
	movem.l	(%sp)+,%d2-%d7/%a2-%a6
	rts
	.endm

	.globl	tmap_per_opaque_m68k
	.globl	tmap_per_masked_m68k
	.globl	tmap_lin_opaque_m68k
	.globl	tmap_lin_masked_m68k

	.balign	16
tmap_per_opaque_m68k:
	TMAP_PER opaque

	.balign	16
tmap_per_masked_m68k:
	TMAP_PER masked

	.balign	16
tmap_lin_opaque_m68k:
	TMAP_LIN opaque

	.balign	16
tmap_lin_masked_m68k:
	TMAP_LIN masked

#endif
