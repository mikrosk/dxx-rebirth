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
| void tmap_per_opaque_m68k(const tmap_per_args *);
| void tmap_per_masked_m68k(const tmap_per_args *);	skips colour 255
|
| d0	u:v, both as 6:10	a0	texture, 64x64
| d1	light, level in 8-14	a1	fade table, 256 bytes per level
| d2	pixels left		a2	destination
| d3-d5	scratch			a3	light step
| d6	10			a4	u:v step
| d7	scratch			a5/a6	u/v at the start of the next span, as 22:10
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

| Moves u, v, z to the end of the next span and starts the division there.
	.macro	ADVANCE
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
	fadd.x	%fp3,%fp0
	fadd.x	%fp4,%fp1
	fadd.x	%fp5,%fp2
	fmove.s	c1024(%pc),%fp6
	fdiv.x	%fp2,%fp6
	.endm

| Colour and light of the next two pixels to d5 and d3
	.macro	FETCH2
	move.l	%d0,%d4
	add.l	%a4,%d0
	move.l	%d0,%d7
	add.l	%a4,%d0
	lsr.w	%d6,%d4
	lsr.w	%d6,%d7
	rol.l	#6,%d4				| v*64+u
	rol.l	#6,%d7
	move.w	%d1,%d5
	add.l	%a3,%d1
	move.w	%d1,%d3
	add.l	%a3,%d1
	move.b	(%a0,%d4.w),%d5
	move.b	(%a0,%d7.w),%d3
	.endm

	.macro	FETCH1
	move.l	%d0,%d4
	add.l	%a4,%d0
	lsr.w	%d6,%d4
	move.w	%d1,%d5
	rol.l	#6,%d4
	add.l	%a3,%d1
	move.b	(%a0,%d4.w),%d5
	.endm

	.macro	STORE_opaque pix
	move.b	(%a1,\pix\().w),(%a2)+
	.endm

	.macro	STORE_masked pix
	cmp.b	#255,\pix
	beq.s	.Lskip\@
	move.b	(%a1,\pix\().w),(%a2)
.Lskip\@:
	addq.l	#1,%a2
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
	ADVANCE

.Lspan\@:
	fmove.x	%fp6,%fp7
	fmul.x	%fp0,%fp6
	fmul.x	%fp1,%fp7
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
	ADVANCE
	.rept	8
	FETCH2
	STORE_\kind	%d5
	STORE_\kind	%d3
	.endr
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
	lsr.l	#1,%d2
	bcc.s	.Leven\@
	FETCH1
	STORE_\kind	%d5
	bra.s	.Leven\@
.Lpair\@:
	FETCH2
	STORE_\kind	%d5
	STORE_\kind	%d3
.Leven\@:
	dbra	%d2,.Lpair\@

	fmovem.x	(%sp)+,%fp2-%fp7
	movem.l	(%sp)+,%d2-%d7/%a2-%a6
	rts
	.endm

	.globl	tmap_per_opaque_m68k
	.globl	tmap_per_masked_m68k

	.balign	16
tmap_per_opaque_m68k:
	TMAP_PER opaque

	.balign	16
tmap_per_masked_m68k:
	TMAP_PER masked

#endif
