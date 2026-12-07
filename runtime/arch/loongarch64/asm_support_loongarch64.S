/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#ifndef ART_RUNTIME_ARCH_LOONGARCH64_ASM_SUPPORT_LOONGARCH64_S_
#define ART_RUNTIME_ARCH_LOONGARCH64_ASM_SUPPORT_LOONGARCH64_S_

#include "asm_support_loongarch64.h"
#include "interpreter/cfi_asm_support.h"

// ART Thread register. r2/$tp remains the ELF TLS pointer and r21 is reserved.
#define xSELF $s8

.macro ENTRY name
  .hidden \name
  .global \name
  .balign 16
\name:
  .cfi_startproc
.endm

.macro END name
  .cfi_endproc
  .size \name, .-\name
.endm

.macro INCREASE_FRAME size
  addi.d $sp, $sp, -\size
  .cfi_adjust_cfa_offset \size
.endm

.macro DECREASE_FRAME size
  addi.d $sp, $sp, \size
  .cfi_adjust_cfa_offset -\size
.endm

.macro SAVE_GPR reg, offset
  st.d \reg, $sp, \offset
.endm

.macro RESTORE_GPR reg, offset
  ld.d \reg, $sp, \offset
.endm

.macro SAVE_FPR reg, offset
  fst.d \reg, $sp, \offset
.endm

.macro RESTORE_FPR reg, offset
  fld.d \reg, $sp, \offset
.endm

// Spills described to the unwinder. Clang only takes DWARF register numbers in
// LoongArch CFI directives: rN is N and fN is 32 + N.
.macro SAVE_GPR_CFI reg, dwarf, offset
  st.d \reg, $sp, \offset
  .cfi_rel_offset \dwarf, \offset
.endm

.macro RESTORE_GPR_CFI reg, dwarf, offset
  ld.d \reg, $sp, \offset
  .cfi_restore \dwarf
.endm

.macro CFI_REMEMBER_STATE
  .cfi_remember_state
.endm

// Set the CFA explicitly, because tools differ in whether it belongs to the
// remembered state. The offset is relative to $sp.
.macro CFI_RESTORE_STATE_AND_DEF_CFA offset
  .cfi_restore_state
  .cfi_def_cfa 3, \offset
.endm

.macro LOAD_RUNTIME_INSTANCE reg
  la.local \reg, _ZN3art7Runtime9instance_E
  ld.d \reg, \reg, 0
.endm

// Preserve all platform argument registers across native runtime calls. This
// is intentionally separate from ART callee-save frames: these stubs run on
// the JNI/native ABI before a managed transition is necessarily installed.
.macro SAVE_ALL_ARGS_INCREASE_FRAME extra
  INCREASE_FRAME (ALL_ARGS_SIZE + \extra)
  SAVE_GPR $a0, 0
  SAVE_GPR $a1, 8
  SAVE_GPR $a2, 16
  SAVE_GPR $a3, 24
  SAVE_GPR $a4, 32
  SAVE_GPR $a5, 40
  SAVE_GPR $a6, 48
  SAVE_GPR $a7, 56
  SAVE_FPR $fa0, 64
  SAVE_FPR $fa1, 72
  SAVE_FPR $fa2, 80
  SAVE_FPR $fa3, 88
  SAVE_FPR $fa4, 96
  SAVE_FPR $fa5, 104
  SAVE_FPR $fa6, 112
  SAVE_FPR $fa7, 120
.endm

.macro RESTORE_ALL_ARGS_DECREASE_FRAME extra
  RESTORE_GPR $a0, 0
  RESTORE_GPR $a1, 8
  RESTORE_GPR $a2, 16
  RESTORE_GPR $a3, 24
  RESTORE_GPR $a4, 32
  RESTORE_GPR $a5, 40
  RESTORE_GPR $a6, 48
  RESTORE_GPR $a7, 56
  RESTORE_FPR $fa0, 64
  RESTORE_FPR $fa1, 72
  RESTORE_FPR $fa2, 80
  RESTORE_FPR $fa3, 88
  RESTORE_FPR $fa4, 96
  RESTORE_FPR $fa5, 104
  RESTORE_FPR $fa6, 112
  RESTORE_FPR $fa7, 120
  DECREASE_FRAME (ALL_ARGS_SIZE + \extra)
.endm

// The frames below only describe ra to the unwinder, since the stubs leave the
// other callee-saves unchanged. GenericJNI uses fp as its frame pointer, so the
// refs-and-args frame also describes fp.

// refs-and-args frame (208 bytes): ArtMethod*, fa0-fa7, a1-a7,
// fp/s0-s7, ra. r2/$tp, r21 and r31/$s8 are never spilled.
.macro SETUP_SAVE_REFS_AND_ARGS_FRAME_INTERNAL
  SAVE_FPR $fa0, 8
  SAVE_FPR $fa1, 16
  SAVE_FPR $fa2, 24
  SAVE_FPR $fa3, 32
  SAVE_FPR $fa4, 40
  SAVE_FPR $fa5, 48
  SAVE_FPR $fa6, 56
  SAVE_FPR $fa7, 64
  SAVE_GPR $a1, 72
  SAVE_GPR $a2, 80
  SAVE_GPR $a3, 88
  SAVE_GPR $a4, 96
  SAVE_GPR $a5, 104
  SAVE_GPR $a6, 112
  SAVE_GPR $a7, 120
  SAVE_GPR_CFI $fp, 22, 128
  SAVE_GPR $s0, 136
  SAVE_GPR $s1, 144
  SAVE_GPR $s2, 152
  SAVE_GPR $s3, 160
  SAVE_GPR $s4, 168
  SAVE_GPR $s5, 176
  SAVE_GPR $s6, 184
  SAVE_GPR $s7, 192
  SAVE_GPR_CFI $ra, 1, 200
.endm

.macro RESTORE_SAVE_REFS_AND_ARGS_FRAME
  RESTORE_FPR $fa0, 8
  RESTORE_FPR $fa1, 16
  RESTORE_FPR $fa2, 24
  RESTORE_FPR $fa3, 32
  RESTORE_FPR $fa4, 40
  RESTORE_FPR $fa5, 48
  RESTORE_FPR $fa6, 56
  RESTORE_FPR $fa7, 64
  RESTORE_GPR $a1, 72
  RESTORE_GPR $a2, 80
  RESTORE_GPR $a3, 88
  RESTORE_GPR $a4, 96
  RESTORE_GPR $a5, 104
  RESTORE_GPR $a6, 112
  RESTORE_GPR $a7, 120
  RESTORE_GPR_CFI $fp, 22, 128
  RESTORE_GPR $s0, 136
  RESTORE_GPR $s1, 144
  RESTORE_GPR $s2, 152
  RESTORE_GPR $s3, 160
  RESTORE_GPR $s4, 168
  RESTORE_GPR $s5, 176
  RESTORE_GPR $s6, 184
  RESTORE_GPR $s7, 192
  RESTORE_GPR_CFI $ra, 1, 200
  DECREASE_FRAME FRAME_SIZE_SAVE_REFS_AND_ARGS
.endm

.macro SETUP_SAVE_REFS_AND_ARGS_FRAME
  INCREASE_FRAME FRAME_SIZE_SAVE_REFS_AND_ARGS
  SETUP_SAVE_REFS_AND_ARGS_FRAME_INTERNAL
  LOAD_RUNTIME_INSTANCE $t0
  ld.d $t0, $t0, RUNTIME_SAVE_REFS_AND_ARGS_METHOD_OFFSET
  st.d $t0, $sp, 0
  st.d $sp, xSELF, THREAD_TOP_QUICK_FRAME_OFFSET
.endm

// Variant for entrypoints reached with the managed ArtMethod in a0. This is
// used for proxy and JNI transitions; unlike the generic variant, slot zero
// must identify the invoked method rather than the callee-save runtime method.
.macro SETUP_SAVE_REFS_AND_ARGS_FRAME_WITH_METHOD_IN_A0
  INCREASE_FRAME FRAME_SIZE_SAVE_REFS_AND_ARGS
  SETUP_SAVE_REFS_AND_ARGS_FRAME_INTERNAL
  st.d $a0, $sp, 0
  st.d $sp, xSELF, THREAD_TOP_QUICK_FRAME_OFFSET
.endm

// refs-only frame (96 bytes): ArtMethod*, padding, fp/s0-s7 and RA.
.macro SETUP_SAVE_REFS_ONLY_FRAME
  INCREASE_FRAME FRAME_SIZE_SAVE_REFS_ONLY
  SAVE_GPR $fp, 16
  SAVE_GPR $s0, 24
  SAVE_GPR $s1, 32
  SAVE_GPR $s2, 40
  SAVE_GPR $s3, 48
  SAVE_GPR $s4, 56
  SAVE_GPR $s5, 64
  SAVE_GPR $s6, 72
  SAVE_GPR $s7, 80
  SAVE_GPR_CFI $ra, 1, 88
  LOAD_RUNTIME_INSTANCE $t0
  ld.d $t0, $t0, RUNTIME_SAVE_REFS_ONLY_METHOD_OFFSET
  st.d $t0, $sp, 0
  st.d $sp, xSELF, THREAD_TOP_QUICK_FRAME_OFFSET
.endm

.macro RESTORE_SAVE_REFS_ONLY_FRAME
  RESTORE_GPR $fp, 16
  RESTORE_GPR $s0, 24
  RESTORE_GPR $s1, 32
  RESTORE_GPR $s2, 40
  RESTORE_GPR $s3, 48
  RESTORE_GPR $s4, 56
  RESTORE_GPR $s5, 64
  RESTORE_GPR $s6, 72
  RESTORE_GPR $s7, 80
  RESTORE_GPR_CFI $ra, 1, 88
  DECREASE_FRAME FRAME_SIZE_SAVE_REFS_ONLY
.endm

// Save-everything frame (480 bytes). Its descending spill order is kept in
// lock-step with LoongArch64CalleeSaveFrame::GetMethodFrameInfo(): f31..f0,
// s7..s0/fp, t8..t0, a7..a0, ra. Slot zero is the runtime method.
.macro SETUP_SAVE_EVERYTHING_FRAME \
    runtime_method_offset = RUNTIME_SAVE_EVERYTHING_METHOD_OFFSET, adjust_sp = 1, save_ra = 1
  .if \adjust_sp
    INCREASE_FRAME FRAME_SIZE_SAVE_EVERYTHING
  .endif
  SAVE_FPR $f0, 8
  SAVE_FPR $f1, 16
  SAVE_FPR $f2, 24
  SAVE_FPR $f3, 32
  SAVE_FPR $f4, 40
  SAVE_FPR $f5, 48
  SAVE_FPR $f6, 56
  SAVE_FPR $f7, 64
  SAVE_FPR $f8, 72
  SAVE_FPR $f9, 80
  SAVE_FPR $f10, 88
  SAVE_FPR $f11, 96
  SAVE_FPR $f12, 104
  SAVE_FPR $f13, 112
  SAVE_FPR $f14, 120
  SAVE_FPR $f15, 128
  SAVE_FPR $f16, 136
  SAVE_FPR $f17, 144
  SAVE_FPR $f18, 152
  SAVE_FPR $f19, 160
  SAVE_FPR $f20, 168
  SAVE_FPR $f21, 176
  SAVE_FPR $f22, 184
  SAVE_FPR $f23, 192
  SAVE_FPR $f24, 200
  SAVE_FPR $f25, 208
  SAVE_FPR $f26, 216
  SAVE_FPR $f27, 224
  SAVE_FPR $f28, 232
  SAVE_FPR $f29, 240
  SAVE_FPR $f30, 248
  SAVE_FPR $f31, 256
  SAVE_GPR $a0, 264
  SAVE_GPR $a1, 272
  SAVE_GPR $a2, 280
  SAVE_GPR $a3, 288
  SAVE_GPR $a4, 296
  SAVE_GPR $a5, 304
  SAVE_GPR $a6, 312
  SAVE_GPR $a7, 320
  SAVE_GPR $t0, 328
  SAVE_GPR $t1, 336
  SAVE_GPR $t2, 344
  SAVE_GPR $t3, 352
  SAVE_GPR $t4, 360
  SAVE_GPR $t5, 368
  SAVE_GPR $t6, 376
  SAVE_GPR $t7, 384
  SAVE_GPR $t8, 392
  SAVE_GPR $fp, 400
  SAVE_GPR $s0, 408
  SAVE_GPR $s1, 416
  SAVE_GPR $s2, 424
  SAVE_GPR $s3, 432
  SAVE_GPR $s4, 440
  SAVE_GPR $s5, 448
  SAVE_GPR $s6, 456
  SAVE_GPR $s7, 464
  .if \save_ra
    SAVE_GPR_CFI $ra, 1, 472
  .endif
  LOAD_RUNTIME_INSTANCE $t0
  ld.d $t0, $t0, \runtime_method_offset
  st.d $t0, $sp, 0
  st.d $sp, xSELF, THREAD_TOP_QUICK_FRAME_OFFSET
.endm

.macro RESTORE_SAVE_EVERYTHING_FRAME
  RESTORE_FPR $f0, 8
  RESTORE_FPR $f1, 16
  RESTORE_FPR $f2, 24
  RESTORE_FPR $f3, 32
  RESTORE_FPR $f4, 40
  RESTORE_FPR $f5, 48
  RESTORE_FPR $f6, 56
  RESTORE_FPR $f7, 64
  RESTORE_FPR $f8, 72
  RESTORE_FPR $f9, 80
  RESTORE_FPR $f10, 88
  RESTORE_FPR $f11, 96
  RESTORE_FPR $f12, 104
  RESTORE_FPR $f13, 112
  RESTORE_FPR $f14, 120
  RESTORE_FPR $f15, 128
  RESTORE_FPR $f16, 136
  RESTORE_FPR $f17, 144
  RESTORE_FPR $f18, 152
  RESTORE_FPR $f19, 160
  RESTORE_FPR $f20, 168
  RESTORE_FPR $f21, 176
  RESTORE_FPR $f22, 184
  RESTORE_FPR $f23, 192
  RESTORE_FPR $f24, 200
  RESTORE_FPR $f25, 208
  RESTORE_FPR $f26, 216
  RESTORE_FPR $f27, 224
  RESTORE_FPR $f28, 232
  RESTORE_FPR $f29, 240
  RESTORE_FPR $f30, 248
  RESTORE_FPR $f31, 256
  RESTORE_GPR $a0, 264
  RESTORE_GPR $a1, 272
  RESTORE_GPR $a2, 280
  RESTORE_GPR $a3, 288
  RESTORE_GPR $a4, 296
  RESTORE_GPR $a5, 304
  RESTORE_GPR $a6, 312
  RESTORE_GPR $a7, 320
  RESTORE_GPR $t0, 328
  RESTORE_GPR $t1, 336
  RESTORE_GPR $t2, 344
  RESTORE_GPR $t3, 352
  RESTORE_GPR $t4, 360
  RESTORE_GPR $t5, 368
  RESTORE_GPR $t6, 376
  RESTORE_GPR $t7, 384
  RESTORE_GPR $t8, 392
  RESTORE_GPR $fp, 400
  RESTORE_GPR $s0, 408
  RESTORE_GPR $s1, 416
  RESTORE_GPR $s2, 424
  RESTORE_GPR $s3, 432
  RESTORE_GPR $s4, 440
  RESTORE_GPR $s5, 448
  RESTORE_GPR $s6, 456
  RESTORE_GPR $s7, 464
  RESTORE_GPR_CFI $ra, 1, 472
  DECREASE_FRAME FRAME_SIZE_SAVE_EVERYTHING
.endm

// all-callee-saves frame (160 bytes): ArtMethod*, padding, fs0-fs7,
// fp/s0-s7, ra.  The ART thread register is deliberately not spilled.
.macro SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  INCREASE_FRAME FRAME_SIZE_SAVE_ALL_CALLEE_SAVES
  SAVE_FPR $fs0, 16
  SAVE_FPR $fs1, 24
  SAVE_FPR $fs2, 32
  SAVE_FPR $fs3, 40
  SAVE_FPR $fs4, 48
  SAVE_FPR $fs5, 56
  SAVE_FPR $fs6, 64
  SAVE_FPR $fs7, 72
  SAVE_GPR $fp, 80
  SAVE_GPR $s0, 88
  SAVE_GPR $s1, 96
  SAVE_GPR $s2, 104
  SAVE_GPR $s3, 112
  SAVE_GPR $s4, 120
  SAVE_GPR $s5, 128
  SAVE_GPR $s6, 136
  SAVE_GPR $s7, 144
  SAVE_GPR_CFI $ra, 1, 152
  LOAD_RUNTIME_INSTANCE $t0
  ld.d $t0, $t0, RUNTIME_SAVE_ALL_CALLEE_SAVES_METHOD_OFFSET
  st.d $t0, $sp, 0
  st.d $sp, xSELF, THREAD_TOP_QUICK_FRAME_OFFSET
.endm

// Deliver Thread::Current()->exception_. The stub's own frame must be gone and ra
// must hold its managed return PC. Only the all-callee-saves frame spills fs0-fs7,
// so the long jump needs it to return their values to a native caller.
.macro DELIVER_PENDING_EXCEPTION
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
.endm

#endif  // ART_RUNTIME_ARCH_LOONGARCH64_ASM_SUPPORT_LOONGARCH64_S_
