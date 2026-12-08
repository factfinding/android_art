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
  // Only function symbols are kept in the mini debug info. DumpNativeStack looks for AOT code at a
  // PC without a name, and that aborts the runtime if the current method is interpreted.
  .type \name, @function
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

.macro SAVE_FPR_CFI reg, dwarf, offset
  fst.d \reg, $sp, \offset
  .cfi_rel_offset \dwarf, \offset
.endm

.macro RESTORE_FPR_CFI reg, dwarf, offset
  fld.d \reg, $sp, \offset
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

// The caller's value of register \n is at \offset from register \b. Both are DWARF numbers.
.macro CFI_EXPRESSION_BREG n, b, offset
  .if (-0x40 <= (\offset)) && ((\offset) < 0x40)
    CFI_EXPRESSION_BREG_1(\n, \b, \offset)
  .elseif (-0x2000 <= (\offset)) && ((\offset) < 0x2000)
    CFI_EXPRESSION_BREG_2(\n, \b, \offset)
  .else
    .error "Unsupported offset"
  .endif
.endm

.macro CFI_DEF_CFA_BREG_PLUS_UCONST reg, offset, size
  .if (((\offset) < -0x40) || ((\offset) >= 0x40))
    .error "Unsupported offset"
  .endif
  .if ((\size) < 0)
    .error "Unsupported size, negative"
  .elseif ((\size) < 0x80)
    CFI_DEF_CFA_BREG_PLUS_UCONST_1_1(\reg, \offset, \size)
  .elseif ((\size) < 0x4000)
    CFI_DEF_CFA_BREG_PLUS_UCONST_1_2(\reg, \offset, \size)
  .else
    .error "Unsupported size, too large"
  .endif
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
  SAVE_FPR $f0, SAVE_EVERYTHING_FRAME_OFFSET_FA0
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
  SAVE_GPR $a0, SAVE_EVERYTHING_FRAME_OFFSET_A0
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

.macro RESTORE_SAVE_EVERYTHING_FRAME load_a0 = 1
  RESTORE_FPR $f0, SAVE_EVERYTHING_FRAME_OFFSET_FA0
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
  .if \load_a0
    RESTORE_GPR $a0, SAVE_EVERYTHING_FRAME_OFFSET_A0
  .endif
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

// Heap poisoning negates references; keep them zero-extended.
.macro POISON_HEAP_REF ref
#ifdef USE_HEAP_POISONING
  sub.w \ref, $zero, \ref
  bstrpick.d \ref, \ref, 31, 0
#endif  // USE_HEAP_POISONING
.endm

.macro UNPOISON_HEAP_REF ref
#ifdef USE_HEAP_POISONING
  sub.w \ref, $zero, \ref
  bstrpick.d \ref, \ref, 31, 0
#endif  // USE_HEAP_POISONING
.endm

// \tmp may be \reg.
.macro BRANCH_IF_BIT_CLEAR tmp, reg, bit, dest
  bstrpick.d \tmp, \reg, \bit, \bit
  beqz \tmp, \dest
.endm

.macro BRANCH_IF_BIT_SET tmp, reg, bit, dest
  bstrpick.d \tmp, \reg, \bit, \bit
  bnez \tmp, \dest
.endm

// Memory barrier hints, as used by Linux and LLVM. Bit 4 selects an ordering
// barrier; bits 3-0 exclude earlier loads, earlier stores, later loads and later
// stores. Cores without the hints execute every dbar as a full barrier.
#define DBAR_FULL        0x10
#define DBAR_RELEASE     0x12  // Earlier loads and stores before later stores.
#define DBAR_ACQUIRE     0x14  // Earlier loads before later loads and stores.
#define DBAR_STORE_STORE 0x1a  // Earlier stores before later stores.

// Thin lock fast paths. They use t1-t4; t0 may hold \obj. A successful LL/SC pair is
// a full barrier on LoongArch, so neither needs a dbar.
#define LOCK_WORD_GC_STATE_LAST_BIT (LOCK_WORD_GC_STATE_SHIFT + LOCK_WORD_GC_STATE_SIZE - 1)
#define LOCK_WORD_THIN_LOCK_COUNT_LAST_BIT \
    (LOCK_WORD_THIN_LOCK_COUNT_SHIFT + LOCK_WORD_THIN_LOCK_COUNT_SIZE - 1)
#if LOCK_WORD_GC_STATE_SHIFT != (LOCK_WORD_THIN_LOCK_COUNT_SHIFT + LOCK_WORD_THIN_LOCK_COUNT_SIZE)
#error "The thin lock count and GC state bits are expected to be adjacent."
#endif

.macro LOCK_OBJECT_FAST_PATH obj, slow_lock, can_be_null
  ld.w $t1, xSELF, THREAD_ID_OFFSET
  .if \can_be_null
    beqz \obj, \slow_lock
  .endif
1:
  ll.w $t2, \obj, MIRROR_OBJECT_LOCK_WORD_OFFSET
  // If unlocked, store the thread id with a count of 0 and the same GC bits.
  xor $t3, $t2, $t1
  or $t4, $t2, $zero
  bstrins.w $t4, $zero, LOCK_WORD_GC_STATE_LAST_BIT, LOCK_WORD_GC_STATE_SHIFT
  beqz $t4, 2f
  // Otherwise it must be a thin lock (state 0) of this thread; increment the count.
  or $t4, $t3, $zero
  bstrins.w $t4, $zero, LOCK_WORD_GC_STATE_LAST_BIT, LOCK_WORD_THIN_LOCK_COUNT_SHIFT
  bnez $t4, \slow_lock
  lu12i.w $t3, (LOCK_WORD_THIN_LOCK_COUNT_ONE >> 12)
  add.w $t3, $t2, $t3
  bstrpick.d $t4, $t3, LOCK_WORD_THIN_LOCK_COUNT_LAST_BIT, LOCK_WORD_THIN_LOCK_COUNT_SHIFT
  beqz $t4, \slow_lock          // The count overflowed.
2:
  sc.w $t3, \obj, MIRROR_OBJECT_LOCK_WORD_OFFSET
  beqz $t3, 1b
  jirl $zero, $ra, 0
.endm

.macro UNLOCK_OBJECT_FAST_PATH obj, slow_unlock, can_be_null
  ld.w $t1, xSELF, THREAD_ID_OFFSET
  .if \can_be_null
    beqz \obj, \slow_unlock
  .endif
1:
  ll.w $t2, \obj, MIRROR_OBJECT_LOCK_WORD_OFFSET
  // If locked once by this thread, store 0 with the same GC bits.
  xor $t3, $t2, $t1
  or $t4, $t3, $zero
  bstrins.w $t4, $zero, LOCK_WORD_GC_STATE_LAST_BIT, LOCK_WORD_GC_STATE_SHIFT
  beqz $t4, 2f
  // Otherwise it must be a thin lock (state 0) of this thread; decrement the count.
  bstrins.w $t4, $zero, LOCK_WORD_THIN_LOCK_COUNT_LAST_BIT, LOCK_WORD_THIN_LOCK_COUNT_SHIFT
  bnez $t4, \slow_unlock
  lu12i.w $t3, (LOCK_WORD_THIN_LOCK_COUNT_ONE >> 12)
  sub.w $t3, $t2, $t3
2:
  sc.w $t3, \obj, MIRROR_OBJECT_LOCK_WORD_OFFSET
  beqz $t3, 1b
  jirl $zero, $ra, 0
.endm

// Argument registers only, for runtime calls from the nterp entry. The CFA of an
// nterp frame does not depend on sp, so no CFI is needed.
.macro SPILL_ALL_ARGUMENTS
#if (FRAME_SIZE_SAVE_ARGS_ONLY != 128)
#error "FRAME_SIZE_SAVE_ARGS_ONLY(LoongArch64) not as expected."
#endif
  addi.d $sp, $sp, -FRAME_SIZE_SAVE_ARGS_ONLY
  st.d $a0, $sp, 0
  st.d $a1, $sp, 8
  st.d $a2, $sp, 16
  st.d $a3, $sp, 24
  st.d $a4, $sp, 32
  st.d $a5, $sp, 40
  st.d $a6, $sp, 48
  st.d $a7, $sp, 56
  fst.d $fa0, $sp, 64
  fst.d $fa1, $sp, 72
  fst.d $fa2, $sp, 80
  fst.d $fa3, $sp, 88
  fst.d $fa4, $sp, 96
  fst.d $fa5, $sp, 104
  fst.d $fa6, $sp, 112
  fst.d $fa7, $sp, 120
.endm

.macro RESTORE_ALL_ARGUMENTS
  ld.d $a0, $sp, 0
  ld.d $a1, $sp, 8
  ld.d $a2, $sp, 16
  ld.d $a3, $sp, 24
  ld.d $a4, $sp, 32
  ld.d $a5, $sp, 40
  ld.d $a6, $sp, 48
  ld.d $a7, $sp, 56
  fld.d $fa0, $sp, 64
  fld.d $fa1, $sp, 72
  fld.d $fa2, $sp, 80
  fld.d $fa3, $sp, 88
  fld.d $fa4, $sp, 96
  fld.d $fa5, $sp, 104
  fld.d $fa6, $sp, 112
  fld.d $fa7, $sp, 120
  addi.d $sp, $sp, FRAME_SIZE_SAVE_ARGS_ONLY
.endm

// Spill layout of an nterp frame. It must match the descending register order
// QuickMethodFrameInfo implies for kSaveAllCalleeSaves: ra on top, then s7..s0 and
// fp, then fs7..fs0.
.macro SETUP_NTERP_SAVE_CALLEE_SAVES
#if (NTERP_SIZE_SAVE_CALLEE_SAVES != 8 * (8 + 9 + 1))
#error "NTERP_SIZE_SAVE_CALLEE_SAVES(LoongArch64) size not as expected."
#endif
  SAVE_FPR_CFI $fs0, 56, 0
  SAVE_FPR_CFI $fs1, 57, 8
  SAVE_FPR_CFI $fs2, 58, 16
  SAVE_FPR_CFI $fs3, 59, 24
  SAVE_FPR_CFI $fs4, 60, 32
  SAVE_FPR_CFI $fs5, 61, 40
  SAVE_FPR_CFI $fs6, 62, 48
  SAVE_FPR_CFI $fs7, 63, 56
  SAVE_GPR_CFI $fp, 22, 64
  SAVE_GPR_CFI $s0, 23, 72
  SAVE_GPR_CFI $s1, 24, 80
  SAVE_GPR_CFI $s2, 25, 88
  SAVE_GPR_CFI $s3, 26, 96
  SAVE_GPR_CFI $s4, 27, 104
  SAVE_GPR_CFI $s5, 28, 112
  SAVE_GPR_CFI $s6, 29, 120
  SAVE_GPR_CFI $s7, 30, 128
  SAVE_GPR_CFI $ra, 1, 136
.endm

.macro RESTORE_NTERP_SAVE_CALLEE_SAVES
  RESTORE_FPR_CFI $fs0, 56, 0
  RESTORE_FPR_CFI $fs1, 57, 8
  RESTORE_FPR_CFI $fs2, 58, 16
  RESTORE_FPR_CFI $fs3, 59, 24
  RESTORE_FPR_CFI $fs4, 60, 32
  RESTORE_FPR_CFI $fs5, 61, 40
  RESTORE_FPR_CFI $fs6, 62, 48
  RESTORE_FPR_CFI $fs7, 63, 56
  RESTORE_GPR_CFI $fp, 22, 64
  RESTORE_GPR_CFI $s0, 23, 72
  RESTORE_GPR_CFI $s1, 24, 80
  RESTORE_GPR_CFI $s2, 25, 88
  RESTORE_GPR_CFI $s3, 26, 96
  RESTORE_GPR_CFI $s4, 27, 104
  RESTORE_GPR_CFI $s5, 28, 112
  RESTORE_GPR_CFI $s6, 29, 120
  RESTORE_GPR_CFI $s7, 30, 128
  RESTORE_GPR_CFI $ra, 1, 136
.endm

// Deliver Thread::Current()->exception_ from the frame in Thread::Current()->top_quick_frame.
.macro DELIVER_PENDING_EXCEPTION_FRAME_READY
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
.endm

// Deliver Thread::Current()->exception_. The stub's own frame must be gone and ra
// must hold its managed return PC. Only the all-callee-saves frame spills fs0-fs7,
// so the long jump needs it to return their values to a native caller.
.macro DELIVER_PENDING_EXCEPTION
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  DELIVER_PENDING_EXCEPTION_FRAME_READY
.endm

#endif  // ART_RUNTIME_ARCH_LOONGARCH64_ASM_SUPPORT_LOONGARCH64_S_
