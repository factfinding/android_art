/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#include "asm_support_loongarch64.S"

.macro JNI_SAVE_MANAGED_ARGS_TRAMPOLINE name, cxx_name, arg1 = "none"
  .extern \cxx_name
ENTRY \name
  SAVE_ALL_ARGS_INCREASE_FRAME 16
  SAVE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  .ifnc \arg1, none
    or $a0, \arg1, $zero
  .endif
  bl \cxx_name
  RESTORE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  RESTORE_ALL_ARGS_DECREASE_FRAME 16
  jirl $zero, $ra, 0
END \name
.endm

.macro JNI_SAVE_RETURN_VALUE_TRAMPOLINE name, cxx_name, arg1, arg2 = "none"
  .extern \cxx_name
ENTRY \name
  INCREASE_FRAME 32
  st.d $a0, $sp, 0
  fst.d $fa0, $sp, 8
  SAVE_GPR_CFI $ra, 1, 24
  or $a0, \arg1, $zero
  .ifnc \arg2, none
    or $a1, \arg2, $zero
  .endif
  bl \cxx_name
  ld.d $a0, $sp, 0
  fld.d $fa0, $sp, 8
  RESTORE_GPR_CFI $ra, 1, 24
  DECREASE_FRAME 32
  jirl $zero, $ra, 0
END \name
.endm

// Resolve a @CriticalNative method.  t0 carries the hidden tagged ArtMethod;
// bit zero denotes a GenericJNI transition, which already owns a managed
// frame and can use the ordinary dlsym stub.
ENTRY art_jni_dlsym_lookup_critical_stub
  andi $t8, $t0, 1
  bnez $t8, .Lcritical_generic

  // Preserve native ABI arguments and ask the runtime for the caller's
  // outgoing stack-argument area (rounded to a 16-byte multiple).
  SAVE_ALL_ARGS_INCREASE_FRAME 16
  SAVE_GPR $t0, ALL_ARGS_SIZE
  SAVE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  or $a0, $t0, $zero
  or $a1, $ra, $zero
  bl artCriticalNativeFrameSize
  or $t2, $a0, $zero
  RESTORE_GPR $t0, ALL_ARGS_SIZE
  RESTORE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  RESTORE_ALL_ARGS_DECREASE_FRAME 16

  // Reserve a refs-and-args frame plus a 16-byte gap below it. Move overflow
  // native arguments below the frame so their addresses remain valid.
  INCREASE_FRAME (FRAME_SIZE_SAVE_REFS_AND_ARGS + 16)
  addi.d $t1, $sp, 16
  beqz $t2, .Lcritical_spills
.Lcritical_copy_down:
  ld.d $t3, $t1, FRAME_SIZE_SAVE_REFS_AND_ARGS
  ld.d $t4, $t1, (FRAME_SIZE_SAVE_REFS_AND_ARGS + 8)
  st.d $t3, $t1, -16
  st.d $t4, $t1, -8
  addi.d $t1, $t1, 16
  addi.d $t2, $t2, -16
  bnez $t2, .Lcritical_copy_down

.Lcritical_spills:
  // t1 is the base of the managed frame, after any moved stack arguments.
  st.d $t0, $t1, 0
  fst.d $fa0, $t1, 8
  fst.d $fa1, $t1, 16
  fst.d $fa2, $t1, 24
  fst.d $fa3, $t1, 32
  fst.d $fa4, $t1, 40
  fst.d $fa5, $t1, 48
  fst.d $fa6, $t1, 56
  fst.d $fa7, $t1, 64
  st.d $a1, $t1, 72
  st.d $a2, $t1, 80
  st.d $a3, $t1, 88
  st.d $a4, $t1, 96
  st.d $a5, $t1, 104
  st.d $a6, $t1, 112
  st.d $a7, $t1, 120
  st.d $fp, $t1, 128
  st.d $s0, $t1, 136
  st.d $s1, $t1, 144
  st.d $s2, $t1, 152
  st.d $s3, $t1, 160
  st.d $s4, $t1, 168
  st.d $s5, $t1, 176
  st.d $s6, $t1, 184
  st.d $s7, $t1, 192
  st.d $ra, $t1, 200

  // The tagged managed SP identifies a GenericJNI-like native frame.
  addi.d $fp, $t1, 0
  addi.d $t3, $fp, 1
  st.d $t3, xSELF, THREAD_TOP_QUICK_FRAME_OFFSET
  or $s0, $a0, $zero
  or $a0, xSELF, $zero
  bl artFindNativeMethodRunnable
  or $t8, $a0, $zero
  or $a0, $s0, $zero

  // Restore the native call ABI. Keep fp until all frame loads are complete.
  fld.d $fa0, $fp, 8
  fld.d $fa1, $fp, 16
  fld.d $fa2, $fp, 24
  fld.d $fa3, $fp, 32
  fld.d $fa4, $fp, 40
  fld.d $fa5, $fp, 48
  fld.d $fa6, $fp, 56
  fld.d $fa7, $fp, 64
  ld.d $a1, $fp, 72
  ld.d $a2, $fp, 80
  ld.d $a3, $fp, 88
  ld.d $a4, $fp, 96
  ld.d $a5, $fp, 104
  ld.d $a6, $fp, 112
  ld.d $a7, $fp, 120
  ld.d $s0, $fp, 136
  ld.d $s1, $fp, 144
  ld.d $s2, $fp, 152
  ld.d $s3, $fp, 160
  ld.d $s4, $fp, 168
  ld.d $s5, $fp, 176
  ld.d $s6, $fp, 184
  ld.d $s7, $fp, 192
  ld.d $ra, $fp, 200
  ld.d $t1, $fp, 128

  // artCriticalNativeFrameSize has already guaranteed 16-byte units. Copy
  // the outgoing stack arguments back to the original native locations.
  beqz $t8, .Lcritical_exception
  // No stack arguments is the common case; the frame base is sp+16.
  addi.d $t2, $fp, -16
  beq $t2, $sp, .Lcritical_tail
.Lcritical_copy_up:
  ld.d $t3, $t2, 0
  ld.d $t4, $t2, 8
  st.d $t3, $t2, (FRAME_SIZE_SAVE_REFS_AND_ARGS + 16)
  st.d $t4, $t2, (FRAME_SIZE_SAVE_REFS_AND_ARGS + 24)
  addi.d $t2, $t2, -16
  bne $t2, $sp, .Lcritical_copy_up
.Lcritical_tail:
  or $fp, $t1, $zero
  DECREASE_FRAME (FRAME_SIZE_SAVE_REFS_AND_ARGS + 16)
  jirl $zero, $t8, 0

.Lcritical_exception:
  or $fp, $t1, $zero
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0

.Lcritical_generic:
  b art_jni_dlsym_lookup_stub
END art_jni_dlsym_lookup_critical_stub

// JNI transition helpers preserve either all managed arguments or the native
// return value while calling their C++ slow paths.
JNI_SAVE_MANAGED_ARGS_TRAMPOLINE art_jni_read_barrier, artJniReadBarrier
JNI_SAVE_MANAGED_ARGS_TRAMPOLINE art_jni_method_start, artJniMethodStart, xSELF
JNI_SAVE_MANAGED_ARGS_TRAMPOLINE art_jni_method_entry_hook, artJniMethodEntryHook, xSELF
JNI_SAVE_MANAGED_ARGS_TRAMPOLINE art_jni_monitored_method_start, artJniMonitoredMethodStart, xSELF
JNI_SAVE_RETURN_VALUE_TRAMPOLINE art_jni_method_end, artJniMethodEnd, xSELF
JNI_SAVE_RETURN_VALUE_TRAMPOLINE art_jni_monitored_method_end, artJniMonitoredMethodEnd, xSELF

// The initial LoongArch64 implementation intentionally uses the runtime lock
// helpers for all cases. Fast paths can be added after runtime validation.
ENTRY art_jni_lock_object
  b art_jni_lock_object_no_inline
END art_jni_lock_object

.extern artLockObjectFromCode
ENTRY art_jni_lock_object_no_inline
  SAVE_ALL_ARGS_INCREASE_FRAME 16
  SAVE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  or $a0, $t0, $zero
  or $a1, xSELF, $zero
  bl artLockObjectFromCode
  RESTORE_GPR_CFI $ra, 1, (ALL_ARGS_SIZE + 8)
  bnez $a0, 1f
  RESTORE_ALL_ARGS_DECREASE_FRAME 16
  jirl $zero, $ra, 0
  .cfi_adjust_cfa_offset (ALL_ARGS_SIZE + 16)
1:
  DECREASE_FRAME (ALL_ARGS_SIZE + 16)
  or $a0, xSELF, $zero
  bl artDeliverPendingExceptionFromCode
  bl art_quick_do_long_jump
  break 0
END art_jni_lock_object_no_inline

ENTRY art_jni_unlock_object
  b art_jni_unlock_object_no_inline
END art_jni_unlock_object

JNI_SAVE_RETURN_VALUE_TRAMPOLINE art_jni_unlock_object_no_inline, artJniUnlockObject, $t0, xSELF
