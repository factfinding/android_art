/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#include "asm_support_loongarch64.S"

// ArtMethod::Invoke() receives arguments as 4-byte Dalvik slots. Keep a
// managed transition frame below a copied argument area; overflow arguments
// therefore already occupy the locations expected by quick code.
.macro INVOKE_STUB_CREATE_FRAME
  INCREASE_FRAME 48
  SAVE_GPR_CFI xSELF, 31, 8
  SAVE_GPR $a4, 16
  SAVE_GPR $a5, 24
  SAVE_GPR_CFI $fp, 22, 32
  SAVE_GPR_CFI $ra, 1, 40
  addi.d $fp, $sp, 32
  .cfi_def_cfa 22, 16
  addi.d $t0, $a2, 15
  srli.d $t0, $t0, 4
  slli.d $t0, $t0, 4
  sub.d $sp, $sp, $t0
  or xSELF, $a3, $zero
  beqz $a2, .Linvoke_copy_done\@
  addi.d $t0, $sp, 8
.Linvoke_copy\@:
  addi.d $a2, $a2, -4
  add.d $t1, $a1, $a2
  ld.w $t2, $t1, 0
  add.d $t1, $t0, $a2
  st.w $t2, $t1, 0
  bnez $a2, .Linvoke_copy\@
.Linvoke_copy_done\@:
  st.d $zero, $sp, 0
.endm

.macro INVOKE_STUB_RETURN
  addi.d $sp, $fp, -32
  .cfi_def_cfa 3, 48
  RESTORE_GPR_CFI xSELF, 31, 8
  RESTORE_GPR $a4, 16
  RESTORE_GPR $a5, 24
  RESTORE_GPR_CFI $fp, 22, 32
  RESTORE_GPR_CFI $ra, 1, 40
  DECREASE_FRAME 48
  ld.bu $t0, $a5, 0
  addi.d $t1, $zero, 'V'
  beq $t0, $t1, .Linvoke_return_done\@
  addi.d $t1, $zero, 'D'
  beq $t0, $t1, .Linvoke_return_double\@
  addi.d $t1, $zero, 'F'
  beq $t0, $t1, .Linvoke_return_float\@
  st.d $a0, $a4, 0
  b .Linvoke_return_done\@
.Linvoke_return_double\@:
  fst.d $fa0, $a4, 0
  b .Linvoke_return_done\@
.Linvoke_return_float\@:
  fst.s $fa0, $a4, 0
.Linvoke_return_done\@:
  jirl $zero, $ra, 0
.endm

// Load an integer/reference/long parameter if an argument GPR remains.
.macro INVOKE_LOAD_GPR load, size, sfx
  addi.d $t0, $t0, \size
  addi.d $t5, $zero, 7
  beq $t3, $t5, .Linvoke_loop\sfx
  beqz $t3, .Linvoke_gpr0\sfx\@
  addi.d $t5, $zero, 1
  beq $t3, $t5, .Linvoke_gpr1\sfx\@
  addi.d $t5, $zero, 2
  beq $t3, $t5, .Linvoke_gpr2\sfx\@
  addi.d $t5, $zero, 3
  beq $t3, $t5, .Linvoke_gpr3\sfx\@
  addi.d $t5, $zero, 4
  beq $t3, $t5, .Linvoke_gpr4\sfx\@
  addi.d $t5, $zero, 5
  beq $t3, $t5, .Linvoke_gpr5\sfx\@
  \load $a7, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr0\sfx\@:
  \load $a1, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr1\sfx\@:
  \load $a2, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr2\sfx\@:
  \load $a3, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr3\sfx\@:
  \load $a4, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr4\sfx\@:
  \load $a5, $t0, -\size
  b .Linvoke_gpr_loaded\sfx\@
.Linvoke_gpr5\sfx\@:
  \load $a6, $t0, -\size
.Linvoke_gpr_loaded\sfx\@:
  addi.d $t3, $t3, 1
  b .Linvoke_loop\sfx
.endm

.macro INVOKE_LOAD_FPR load, size, sfx
  addi.d $t0, $t0, \size
  addi.d $t5, $zero, 8
  beq $t4, $t5, .Linvoke_loop\sfx
  beqz $t4, .Linvoke_fpr0\sfx\@
  addi.d $t5, $zero, 1
  beq $t4, $t5, .Linvoke_fpr1\sfx\@
  addi.d $t5, $zero, 2
  beq $t4, $t5, .Linvoke_fpr2\sfx\@
  addi.d $t5, $zero, 3
  beq $t4, $t5, .Linvoke_fpr3\sfx\@
  addi.d $t5, $zero, 4
  beq $t4, $t5, .Linvoke_fpr4\sfx\@
  addi.d $t5, $zero, 5
  beq $t4, $t5, .Linvoke_fpr5\sfx\@
  addi.d $t5, $zero, 6
  beq $t4, $t5, .Linvoke_fpr6\sfx\@
  \load $fa7, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr0\sfx\@:
  \load $fa0, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr1\sfx\@:
  \load $fa1, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr2\sfx\@:
  \load $fa2, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr3\sfx\@:
  \load $fa3, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr4\sfx\@:
  \load $fa4, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr5\sfx\@:
  \load $fa5, $t0, -\size
  b .Linvoke_fpr_loaded\sfx\@
.Linvoke_fpr6\sfx\@:
  \load $fa6, $t0, -\size
.Linvoke_fpr_loaded\sfx\@:
  addi.d $t4, $t4, 1
  b .Linvoke_loop\sfx
.endm

.macro INVOKE_STUB_LOAD_ALL_ARGS instance, sfx
  addi.d $t1, $a5, 1
  addi.d $t0, $sp, 8
  addi.d $t3, $zero, 0
  addi.d $t4, $zero, 0
  .if \instance
    ld.wu $a1, $t0, 0
    addi.d $t0, $t0, 4
    addi.d $t3, $t3, 1
  .endif
.Linvoke_loop\sfx:
  ld.bu $t2, $t1, 0
  addi.d $t1, $t1, 1
  beqz $t2, .Linvoke_call\sfx
  addi.d $t5, $zero, 'L'
  beq $t2, $t5, .Linvoke_ref\sfx
  addi.d $t5, $zero, 'J'
  beq $t2, $t5, .Linvoke_long\sfx
  addi.d $t5, $zero, 'F'
  beq $t2, $t5, .Linvoke_float\sfx
  addi.d $t5, $zero, 'D'
  beq $t2, $t5, .Linvoke_double\sfx
  INVOKE_LOAD_GPR ld.w, 4, \sfx
.Linvoke_ref\sfx:
  INVOKE_LOAD_GPR ld.wu, 4, \sfx
.Linvoke_long\sfx:
  INVOKE_LOAD_GPR ld.d, 8, \sfx
.Linvoke_float\sfx:
  INVOKE_LOAD_FPR fld.s, 4, \sfx
.Linvoke_double\sfx:
  INVOKE_LOAD_FPR fld.d, 8, \sfx
.Linvoke_call\sfx:
.endm

// void art_quick_invoke_stub(ArtMethod*, uint32_t*, uint32_t, Thread*, JValue*, char*).
ENTRY art_quick_invoke_stub
  INVOKE_STUB_CREATE_FRAME
  INVOKE_STUB_LOAD_ALL_ARGS 1, _instance
  ld.d $t0, $a0, ART_METHOD_QUICK_CODE_OFFSET_64
  jirl $ra, $t0, 0
  INVOKE_STUB_RETURN
END art_quick_invoke_stub

ENTRY art_quick_invoke_static_stub
  INVOKE_STUB_CREATE_FRAME
  INVOKE_STUB_LOAD_ALL_ARGS 0, _static
  ld.d $t0, $a0, ART_METHOD_QUICK_CODE_OFFSET_64
  jirl $ra, $t0, 0
  INVOKE_STUB_RETURN
END art_quick_invoke_static_stub

/* extern "C" void art_quick_osr_stub(void* stack, size_t stack_size,
 *                                      const uint8_t* native_pc, JValue* result,
 *                                      char* shorty, Thread* self); */
ENTRY art_quick_osr_stub
  // ArtMethod*, padding, result, fs0-fs7, fp/s0-s8 and RA.
  INCREASE_FRAME 176
  st.d $zero, $sp, 0
  SAVE_GPR $a3, 16
  SAVE_FPR $fs0, 24
  SAVE_FPR $fs1, 32
  SAVE_FPR $fs2, 40
  SAVE_FPR $fs3, 48
  SAVE_FPR $fs4, 56
  SAVE_FPR $fs5, 64
  SAVE_FPR $fs6, 72
  SAVE_FPR $fs7, 80
  SAVE_GPR_CFI $fp, 22, 88
  SAVE_GPR $s0, 96
  SAVE_GPR $s1, 104
  SAVE_GPR $s2, 112
  SAVE_GPR $s3, 120
  SAVE_GPR $s4, 128
  SAVE_GPR $s5, 136
  SAVE_GPR $s6, 144
  SAVE_GPR $s7, 152
  SAVE_GPR_CFI xSELF, 31, 160
  SAVE_GPR_CFI $ra, 1, 168
  addi.d $fp, $sp, 88
  .cfi_def_cfa 22, 88
  or xSELF, $a5, $zero
  CFI_REMEMBER_STATE
  bl .Losr_entry

  .cfi_def_cfa 3, 176
  RESTORE_GPR $a3, 16
  RESTORE_FPR $fs0, 24
  RESTORE_FPR $fs1, 32
  RESTORE_FPR $fs2, 40
  RESTORE_FPR $fs3, 48
  RESTORE_FPR $fs4, 56
  RESTORE_FPR $fs5, 64
  RESTORE_FPR $fs6, 72
  RESTORE_FPR $fs7, 80
  RESTORE_GPR_CFI $fp, 22, 88
  RESTORE_GPR $s0, 96
  RESTORE_GPR $s1, 104
  RESTORE_GPR $s2, 112
  RESTORE_GPR $s3, 120
  RESTORE_GPR $s4, 128
  RESTORE_GPR $s5, 136
  RESTORE_GPR $s6, 144
  RESTORE_GPR $s7, 152
  RESTORE_GPR_CFI xSELF, 31, 160
  RESTORE_GPR_CFI $ra, 1, 168
  DECREASE_FRAME 176
  st.d $a0, $a3, 0
  jirl $zero, $ra, 0

.Losr_entry:
  .cfi_restore_state
  .cfi_def_cfa 22, 88
  // Build the OSR method frame below this wrapper and copy its slots
  // backward, preserving overlap with the source snapshot.
  addi.d $t1, $sp, -8
  sub.d $sp, $sp, $a1
  addi.d $a1, $a1, -8
  st.d $ra, $t1, 0
  add.d $t0, $a0, $a1
.Losr_copy:
  addi.d $t0, $t0, -8
  ld.d $t2, $t0, 0
  addi.d $t1, $t1, -8
  st.d $t2, $t1, 0
  bne $t1, $sp, .Losr_copy
  jirl $zero, $a2, 0
END art_quick_osr_stub

// Return, or deoptimize the caller if the debugger or a class redefinition asked
// for it while the runtime call was running. a0 is the result.
.macro DEOPT_OR_RETURN is_ref = 0
  ld.wu $t0, xSELF, THREAD_DEOPT_CHECK_REQUIRED_OFFSET
  bnez $t0, .Ldeopt_check\@
  jirl $zero, $ra, 0
.Ldeopt_check\@:
  SETUP_SAVE_EVERYTHING_FRAME
  addi.d $a2, $zero, \is_ref
  or $a1, $a0, $zero
  or $a0, xSELF, $zero
  bl artDeoptimizeIfNeeded              // (Thread*, uintptr_t, bool)
  CFI_REMEMBER_STATE
  bnez $a0, .Ldeopt\@
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
.Ldeopt\@:
  CFI_RESTORE_STATE_AND_DEF_CFA FRAME_SIZE_SAVE_EVERYTHING
  bl art_quick_do_long_jump             // (Context*)
  break 0
.endm

// The returns of the downcall stubs below. They remove the refs-only frame.
.macro RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
  RESTORE_SAVE_REFS_ONLY_FRAME
  CFI_REMEMBER_STATE
  beqz $a0, .Lnull_exception\@
  DEOPT_OR_RETURN 1
.Lnull_exception\@:
  CFI_RESTORE_STATE_AND_DEF_CFA 0
  DELIVER_PENDING_EXCEPTION
.endm

.macro RETURN_OR_DEOPT_IF_INT_RESULT_IS_ZERO_OR_DELIVER
  RESTORE_SAVE_REFS_ONLY_FRAME
  CFI_REMEMBER_STATE
  bnez $a0, .Lint_exception\@
  DEOPT_OR_RETURN
.Lint_exception\@:
  CFI_RESTORE_STATE_AND_DEF_CFA 0
  DELIVER_PENDING_EXCEPTION
.endm

.macro RETURN_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION is_ref = 0
  RESTORE_SAVE_REFS_ONLY_FRAME
  ld.d $t0, xSELF, THREAD_EXCEPTION_OFFSET
  CFI_REMEMBER_STATE
  bnez $t0, .Lpending_exception\@
  DEOPT_OR_RETURN \is_ref
.Lpending_exception\@:
  CFI_RESTORE_STATE_AND_DEF_CFA 0
  DELIVER_PENDING_EXCEPTION
.endm

.macro RETURN_REF_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION
  RETURN_OR_DEOPT_OR_DELIVER_PENDING_EXCEPTION 1
.endm

.macro ONE_ARG_DOWNCALL name, entrypoint, return
ENTRY \name
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a1, xSELF, $zero
  bl \entrypoint
  \return
END \name
.endm

.macro TWO_ARG_DOWNCALL name, entrypoint, return
ENTRY \name
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a2, xSELF, $zero
  bl \entrypoint
  \return
END \name
.endm

.macro THREE_ARG_DOWNCALL name, entrypoint, return
ENTRY \name
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a3, xSELF, $zero
  bl \entrypoint
  \return
END \name
.endm

.macro FOUR_ARG_DOWNCALL name, entrypoint, return
ENTRY \name
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a4, xSELF, $zero
  bl \entrypoint
  \return
END \name
.endm

// Exception helpers return a Context* and never return to the current quick
// frame. The save-everything layout is required for a precise long jump.
.macro NO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING name, entrypoint
ENTRY \name
  SETUP_SAVE_EVERYTHING_FRAME
  or $a0, xSELF, $zero
  bl \entrypoint
  bl art_quick_do_long_jump
  break 0
END \name
.endm

.macro TWO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING name, entrypoint
ENTRY \name
  SETUP_SAVE_EVERYTHING_FRAME
  or $a2, xSELF, $zero
  bl \entrypoint
  bl art_quick_do_long_jump
  break 0
END \name
.endm

.macro ONE_ARG_RUNTIME_EXCEPTION name, entrypoint
ENTRY \name
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  or $a1, xSELF, $zero
  bl \entrypoint
  bl art_quick_do_long_jump
  break 0
END \name
.endm

// Compiled code requests deoptimization with the kind in a0. Preserve the
// complete machine state so the runtime can resume in the interpreter.
.extern artDeoptimizeFromCompiledCode
ENTRY art_quick_deoptimize_from_compiled_code
  SETUP_SAVE_EVERYTHING_FRAME
  or $a1, xSELF, $zero
  bl artDeoptimizeFromCompiledCode
  bl art_quick_do_long_jump
  break 0
END art_quick_deoptimize_from_compiled_code

.extern artStringBuilderAppend
ENTRY art_quick_string_builder_append
  SETUP_SAVE_REFS_ONLY_FRAME
  addi.d $a1, $sp, (FRAME_SIZE_SAVE_REFS_ONLY + 8)
  or $a2, xSELF, $zero
  bl artStringBuilderAppend
  RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
END art_quick_string_builder_append

.extern artMethodEntryHook
ENTRY art_quick_method_entry_hook
  SETUP_SAVE_EVERYTHING_FRAME
  ld.d $a0, $sp, FRAME_SIZE_SAVE_EVERYTHING
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artMethodEntryHook
  CFI_REMEMBER_STATE
  bnez $a0, 1f
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
1:
  CFI_RESTORE_STATE_AND_DEF_CFA FRAME_SIZE_SAVE_EVERYTHING
  bl art_quick_do_long_jump
  break 0
END art_quick_method_entry_hook

.extern artMethodExitHook
ENTRY art_quick_method_exit_hook
  SETUP_SAVE_EVERYTHING_FRAME
  // The frame size of the method is in a4.
  addi.d $a3, $sp, SAVE_EVERYTHING_FRAME_OFFSET_FA0  // FP result
  addi.d $a2, $sp, SAVE_EVERYTHING_FRAME_OFFSET_A0   // Integer result
  addi.d $a1, $sp, FRAME_SIZE_SAVE_EVERYTHING
  or $a0, xSELF, $zero
  bl artMethodExitHook
  CFI_REMEMBER_STATE
  bnez $a0, 1f
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
1:
  CFI_RESTORE_STATE_AND_DEF_CFA FRAME_SIZE_SAVE_EVERYTHING
  bl art_quick_do_long_jump
  break 0
END art_quick_method_exit_hook

// Update one entry of the inline cache at `cache`. Go to `done` if the entry contains `klass`
// and to `next_entry` if it contains another class. If another thread sets an empty entry at the
// same time, the new value is checked again.
.macro UPDATE_INLINE_CACHE_ENTRY klass, cache, temp, loop_label, done_label, next_entry_label
\loop_label:
  ld.wu \temp, \cache, 0
  beq \temp, \klass, \done_label
  bnez \temp, \next_entry_label
  ll.w \temp, \cache, 0
  bnez \temp, \loop_label
  or \temp, \klass, $zero
  sc.w \temp, \cache, 0
  beqz \temp, \loop_label
  b \done_label
.endm

// A0 contains the class, T7 contains the inline cache. T8 can be used, T7 can be clobbered.
ENTRY art_quick_update_inline_cache
#if (INLINE_CACHE_SIZE != 5)
#error "INLINE_CACHE_SIZE not as expected."
#endif
#if defined(USE_READ_BARRIER) && defined(USE_BAKER_READ_BARRIER)
  // Don't update the cache if we are marking.
  ld.wu $t8, xSELF, THREAD_IS_GC_MARKING_OFFSET
  bnez $t8, .Lupdate_inline_cache_done
#endif
  addi.d $t7, $t7, INLINE_CACHE_CLASSES_OFFSET
  UPDATE_INLINE_CACHE_ENTRY $a0, $t7, $t8, .Lentry1_loop, .Lupdate_inline_cache_done, .Lentry2
.Lentry2:
  addi.d $t7, $t7, 4
  UPDATE_INLINE_CACHE_ENTRY $a0, $t7, $t8, .Lentry2_loop, .Lupdate_inline_cache_done, .Lentry3
.Lentry3:
  addi.d $t7, $t7, 4
  UPDATE_INLINE_CACHE_ENTRY $a0, $t7, $t8, .Lentry3_loop, .Lupdate_inline_cache_done, .Lentry4
.Lentry4:
  addi.d $t7, $t7, 4
  UPDATE_INLINE_CACHE_ENTRY $a0, $t7, $t8, .Lentry4_loop, .Lupdate_inline_cache_done, .Lentry5
.Lentry5:
  // Unconditionally store, the inline cache is megamorphic.
  st.w $a0, $t7, 4
.Lupdate_inline_cache_done:
  jirl $zero, $ra, 0
END art_quick_update_inline_cache

// Entry from managed code for a non-trivial check-cast. Keep the initial
// implementation on the architecture-neutral runtime path; this remains
// correct for read barriers and moving collectors without a LoongArch fast
// subtype check.
.extern artInstanceOfFromCode
.extern artThrowClassCastExceptionForObject
ENTRY art_quick_check_instance_of
  // Bit-string type checks use a null target class to request the exception
  // path directly.
  beqz $a1, .Lthrow_class_cast_exception

  INCREASE_FRAME 32
  SAVE_GPR $a0, 0
  SAVE_GPR $a1, 8
  SAVE_GPR_CFI $ra, 1, 24
  bl artInstanceOfFromCode
  or $t0, $a0, $zero
  RESTORE_GPR $a0, 0
  RESTORE_GPR $a1, 8
  RESTORE_GPR_CFI $ra, 1, 24
  DECREASE_FRAME 32
  beqz $t0, .Lthrow_class_cast_exception
  jirl $zero, $ra, 0

.Lthrow_class_cast_exception:
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  or $a2, xSELF, $zero
  bl artThrowClassCastExceptionForObject
  bl art_quick_do_long_jump
  break 0
END art_quick_check_instance_of

#ifdef USE_READ_BARRIER
// Baker read barrier for a reference field: mark the reference if the holder is gray.
// The lock word must be read before the reference. Clobbers t5 and ra.
.macro LOAD_CLASS_REF_WITH_READ_BARRIER dest, obj, offset, mark_function
  ld.w $t5, \obj, MIRROR_OBJECT_LOCK_WORD_OFFSET
  dbar DBAR_ACQUIRE
  ld.wu \dest, \obj, \offset
  UNPOISON_HEAP_REF \dest
  BRANCH_IF_BIT_CLEAR $t5, $t5, LOCK_WORD_READ_BARRIER_STATE_SHIFT, 1f
  bl \mark_function
1:
.endm
#endif  // USE_READ_BARRIER

// Store a reference into an object array. The caller has checked the array for null
// and the index.
//   a0: array, a1: index, a2: value
.extern artIsAssignableFromCode
.extern artThrowArrayStoreException
ENTRY art_quick_aput_obj
  beqz $a2, .Laput_obj_null
#if defined(USE_READ_BARRIER) && !defined(USE_BAKER_READ_BARRIER)
#error "Only Baker read barriers are implemented."
#endif
#ifdef USE_READ_BARRIER
  ld.w $t5, xSELF, THREAD_IS_GC_MARKING_OFFSET
  bnez $t5, .Laput_obj_gc_marking
#endif  // USE_READ_BARRIER
  ld.wu $a3, $a0, MIRROR_OBJECT_CLASS_OFFSET
  UNPOISON_HEAP_REF $a3
  ld.wu $a3, $a3, MIRROR_CLASS_COMPONENT_TYPE_OFFSET
  UNPOISON_HEAP_REF $a3
  ld.wu $a4, $a2, MIRROR_OBJECT_CLASS_OFFSET
  UNPOISON_HEAP_REF $a4
.Laput_obj_check_types:
  // The value's class is the array's component type: trivially assignable.
  bne $a3, $a4, .Laput_obj_check_assignability
.Laput_obj_store:
  alsl.d $a3, $a1, $a0, 2
  POISON_HEAP_REF $a2
  st.w $a2, $a3, MIRROR_OBJECT_ARRAY_DATA_OFFSET
  ld.d $a3, xSELF, THREAD_CARD_TABLE_OFFSET
  srli.d $a0, $a0, CARD_TABLE_CARD_SHIFT
  stx.b $a3, $a0, $a3
  jirl $zero, $ra, 0

.Laput_obj_null:
  alsl.d $a3, $a1, $a0, 2
  st.w $zero, $a3, MIRROR_OBJECT_ARRAY_DATA_OFFSET
  jirl $zero, $ra, 0

.Laput_obj_check_assignability:
  INCREASE_FRAME 32
  SAVE_GPR $a0, 0
  SAVE_GPR $a1, 8
  SAVE_GPR $a2, 16
  SAVE_GPR_CFI $ra, 1, 24
  or $a0, $a3, $zero
  or $a1, $a4, $zero
  bl artIsAssignableFromCode
  or $t0, $a0, $zero
  RESTORE_GPR $a0, 0
  RESTORE_GPR $a1, 8
  RESTORE_GPR $a2, 16
  RESTORE_GPR_CFI $ra, 1, 24
  DECREASE_FRAME 32
  bnez $t0, .Laput_obj_store

  CFI_REMEMBER_STATE
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  or $a1, $a2, $zero
  or $a2, xSELF, $zero
  bl artThrowArrayStoreException        // (Object*, Object*, Thread*)
  bl art_quick_do_long_jump             // (Context*)
  break 0
  CFI_RESTORE_STATE_AND_DEF_CFA 0

#ifdef USE_READ_BARRIER
.Laput_obj_gc_marking:
  // The mark entrypoints preserve everything except their own register and ra.
  or $t6, $ra, $zero
  .cfi_register 1, 18
  LOAD_CLASS_REF_WITH_READ_BARRIER $a3, $a0, MIRROR_OBJECT_CLASS_OFFSET, \
      art_quick_read_barrier_mark_reg07
  LOAD_CLASS_REF_WITH_READ_BARRIER $a3, $a3, MIRROR_CLASS_COMPONENT_TYPE_OFFSET, \
      art_quick_read_barrier_mark_reg07
  LOAD_CLASS_REF_WITH_READ_BARRIER $a4, $a2, MIRROR_OBJECT_CLASS_OFFSET, \
      art_quick_read_barrier_mark_reg08
  or $ra, $t6, $zero
  .cfi_restore 1
  b .Laput_obj_check_types
#endif  // USE_READ_BARRIER
END art_quick_aput_obj

NO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING \
    art_quick_throw_null_pointer_exception, artThrowNullPointerExceptionFromCode

.extern artThrowNullPointerExceptionFromSignal
ENTRY art_quick_throw_null_pointer_exception_from_signal
  // The fault handler placed the managed return PC at sp and the fault
  // address in ra. Grow that reservation into a save-everything frame while
  // retaining the return PC in the normal ra spill slot.
  .cfi_def_cfa_offset 8
  .cfi_rel_offset 1, 0
  INCREASE_FRAME (FRAME_SIZE_SAVE_EVERYTHING - 8)
  SETUP_SAVE_EVERYTHING_FRAME RUNTIME_SAVE_EVERYTHING_METHOD_OFFSET, 0, 0
  or $a0, $ra, $zero
  or $a1, xSELF, $zero
  bl artThrowNullPointerExceptionFromSignal
  bl art_quick_do_long_jump
  break 0
END art_quick_throw_null_pointer_exception_from_signal

NO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING art_quick_throw_div_zero, artThrowDivZeroFromCode
TWO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING \
    art_quick_throw_array_bounds, artThrowArrayBoundsFromCode
TWO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING \
    art_quick_throw_string_bounds, artThrowStringBoundsFromCode
NO_ARG_RUNTIME_EXCEPTION_SAVE_EVERYTHING art_quick_throw_stack_overflow, artThrowStackOverflowFromCode
ONE_ARG_RUNTIME_EXCEPTION art_quick_deliver_exception, artDeliverExceptionFromCode

ENTRY art_quick_test_suspend
  SETUP_SAVE_EVERYTHING_FRAME RUNTIME_SAVE_EVERYTHING_FOR_SUSPEND_CHECK_METHOD_OFFSET
  or $a0, xSELF, $zero
  bl artTestSuspendFromCode
  CFI_REMEMBER_STATE
  bnez $a0, .Ltest_suspend_deoptimize
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
.Ltest_suspend_deoptimize:
  CFI_RESTORE_STATE_AND_DEF_CFA FRAME_SIZE_SAVE_EVERYTHING
  bl art_quick_do_long_jump
  break 0
END art_quick_test_suspend

// The JIT compile request is allowed to return normally. The managed method
// is immediately above the save-everything frame on entry.
ENTRY art_quick_compile_optimized
  SETUP_SAVE_EVERYTHING_FRAME
  ld.d $a0, $sp, FRAME_SIZE_SAVE_EVERYTHING
  or $a1, xSELF, $zero
  bl artCompileOptimized
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
END art_quick_compile_optimized

ENTRY art_quick_compile_baseline
  SETUP_SAVE_EVERYTHING_FRAME
  ld.d $a0, $sp, FRAME_SIZE_SAVE_EVERYTHING
  or $a1, xSELF, $zero
  bl artCompileBaseline
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
END art_quick_compile_baseline

.macro RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
  ld.d $t0, xSELF, THREAD_EXCEPTION_OFFSET
  bnez $t0, .Lquick_exception\@
  jirl $zero, $ra, 0
.Lquick_exception\@:
  DELIVER_PENDING_EXCEPTION
.endm

// Method-handle and invoke-custom slow paths hand a GC-visible argument
// frame to ART, which returns the result in a0 (mirrored to fa0 for FP
// callers).
ENTRY art_quick_invoke_polymorphic
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a0, $a1, $zero
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artInvokePolymorphic
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
END art_quick_invoke_polymorphic

// Slow path of the MethodHandle.invokeExact intrinsic, which passes the arguments without the
// method handle, as the target method expects them. On entry a0 is the method handle.
ENTRY art_quick_invoke_polymorphic_with_hidden_receiver
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artInvokePolymorphicWithHiddenReceiver
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
END art_quick_invoke_polymorphic_with_hidden_receiver

ENTRY art_quick_invoke_custom
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artInvokeCustom
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
END art_quick_invoke_custom

// Mark the reference in \reg and return the marked reference in \reg. All other
// registers are preserved, except ra, which the call itself changes.
//
// \slot is the offset of \reg in the frame of the slow path, or -1 if \reg is
// callee-saved and the C++ code preserves it:
//   0-191: fa0-fa7 and ft0-ft15, 192-255: a0-a7, 256-311: t0-t6, 312: ra,
//   320: t7, 328: t8.
.extern artReadBarrierMark
.macro READ_BARRIER_MARK_REG name, reg, slot
ENTRY \name
  beqz \reg, .Lrb_return\@
  INCREASE_FRAME 16
  SAVE_GPR $t7, 0
  SAVE_GPR $t8, 8
  ld.w $t7, \reg, MIRROR_OBJECT_LOCK_WORD_OFFSET
  BRANCH_IF_BIT_SET $t8, $t7, LOCK_WORD_MARK_BIT_SHIFT, .Lrb_restore\@
  // Both state bits set: the lock word is a forwarding address.
  slli.w $t8, $t7, 1
  and $t8, $t8, $t7
  CFI_REMEMBER_STATE
  bge $t8, $zero, .Lrb_mark\@
#if LOCK_WORD_STATE_FORWARDING_ADDRESS != 3 || LOCK_WORD_STATE_SHIFT != 30
#error "The forwarding address state is expected to be both top bits."
#endif
  slli.w $t8, $t7, LOCK_WORD_STATE_FORWARDING_ADDRESS_SHIFT
  .if \slot >= 320
    bstrpick.d $t8, $t8, 31, 0
    st.d $t8, $sp, (\slot - 320)
  .else
    bstrpick.d \reg, $t8, 31, 0
  .endif
.Lrb_restore\@:
  RESTORE_GPR $t7, 0
  RESTORE_GPR $t8, 8
  DECREASE_FRAME 16
.Lrb_return\@:
  jirl $zero, $ra, 0

.Lrb_mark\@:
  CFI_RESTORE_STATE_AND_DEF_CFA 16
  INCREASE_FRAME 320
  SAVE_FPR $fa0, 0
  SAVE_FPR $fa1, 8
  SAVE_FPR $fa2, 16
  SAVE_FPR $fa3, 24
  SAVE_FPR $fa4, 32
  SAVE_FPR $fa5, 40
  SAVE_FPR $fa6, 48
  SAVE_FPR $fa7, 56
  SAVE_FPR $ft0, 64
  SAVE_FPR $ft1, 72
  SAVE_FPR $ft2, 80
  SAVE_FPR $ft3, 88
  SAVE_FPR $ft4, 96
  SAVE_FPR $ft5, 104
  SAVE_FPR $ft6, 112
  SAVE_FPR $ft7, 120
  SAVE_FPR $ft8, 128
  SAVE_FPR $ft9, 136
  SAVE_FPR $ft10, 144
  SAVE_FPR $ft11, 152
  SAVE_FPR $ft12, 160
  SAVE_FPR $ft13, 168
  SAVE_FPR $ft14, 176
  SAVE_FPR $ft15, 184
  SAVE_GPR $a0, 192
  SAVE_GPR $a1, 200
  SAVE_GPR $a2, 208
  SAVE_GPR $a3, 216
  SAVE_GPR $a4, 224
  SAVE_GPR $a5, 232
  SAVE_GPR $a6, 240
  SAVE_GPR $a7, 248
  SAVE_GPR $t0, 256
  SAVE_GPR $t1, 264
  SAVE_GPR $t2, 272
  SAVE_GPR $t3, 280
  SAVE_GPR $t4, 288
  SAVE_GPR $t5, 296
  SAVE_GPR $t6, 304
  SAVE_GPR_CFI $ra, 1, 312
  .if \slot >= 320
    ld.d $a0, $sp, \slot
  .else
    or $a0, \reg, $zero
  .endif
  bl artReadBarrierMark
  .if \slot >= 0
    st.d $a0, $sp, \slot
  .else
    or \reg, $a0, $zero
  .endif
  RESTORE_FPR $fa0, 0
  RESTORE_FPR $fa1, 8
  RESTORE_FPR $fa2, 16
  RESTORE_FPR $fa3, 24
  RESTORE_FPR $fa4, 32
  RESTORE_FPR $fa5, 40
  RESTORE_FPR $fa6, 48
  RESTORE_FPR $fa7, 56
  RESTORE_FPR $ft0, 64
  RESTORE_FPR $ft1, 72
  RESTORE_FPR $ft2, 80
  RESTORE_FPR $ft3, 88
  RESTORE_FPR $ft4, 96
  RESTORE_FPR $ft5, 104
  RESTORE_FPR $ft6, 112
  RESTORE_FPR $ft7, 120
  RESTORE_FPR $ft8, 128
  RESTORE_FPR $ft9, 136
  RESTORE_FPR $ft10, 144
  RESTORE_FPR $ft11, 152
  RESTORE_FPR $ft12, 160
  RESTORE_FPR $ft13, 168
  RESTORE_FPR $ft14, 176
  RESTORE_FPR $ft15, 184
  RESTORE_GPR $a0, 192
  RESTORE_GPR $a1, 200
  RESTORE_GPR $a2, 208
  RESTORE_GPR $a3, 216
  RESTORE_GPR $a4, 224
  RESTORE_GPR $a5, 232
  RESTORE_GPR $a6, 240
  RESTORE_GPR $a7, 248
  RESTORE_GPR $t0, 256
  RESTORE_GPR $t1, 264
  RESTORE_GPR $t2, 272
  RESTORE_GPR $t3, 280
  RESTORE_GPR $t4, 288
  RESTORE_GPR $t5, 296
  RESTORE_GPR $t6, 304
  RESTORE_GPR_CFI $ra, 1, 312
  RESTORE_GPR $t7, 320
  RESTORE_GPR $t8, 328
  DECREASE_FRAME 336
  jirl $zero, $ra, 0
END \name
.endm

// There is no entrypoint for zero, ra, tp, sp, r21 and the thread register. The
// entrypoint of s7 (r30) does not fit in the thread's table and takes slot 0.
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg04, $a0, 192
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg05, $a1, 200
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg06, $a2, 208
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg07, $a3, 216
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg08, $a4, 224
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg09, $a5, 232
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg10, $a6, 240
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg11, $a7, 248
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg12, $t0, 256
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg13, $t1, 264
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg14, $t2, 272
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg15, $t3, 280
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg16, $t4, 288
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg17, $t5, 296
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg18, $t6, 304
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg19, $t7, 320
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg20, $t8, 328
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg22, $fp, -1
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg23, $s0, -1
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg24, $s1, -1
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg25, $s2, -1
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg26, $s3, -1
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg27, $s4, -1
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg28, $s5, -1
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg29, $s6, -1
READ_BARRIER_MARK_REG art_quick_read_barrier_mark_reg30, $s7, -1

#include "arch/quick_alloc_entrypoints.S"
GENERATE_ALLOC_ENTRYPOINTS_FOR_NON_TLAB_ALLOCATORS
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_OBJECT_RESOLVED(_rosalloc, RosAlloc)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_OBJECT_INITIALIZED(_rosalloc, RosAlloc)

// The entrypoints of the TLAB allocators without a fast path below.
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_OBJECT_WITH_ACCESS_CHECK(_region_tlab, RegionTLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_STRING_OBJECT(_region_tlab, RegionTLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_STRING_FROM_BYTES(_region_tlab, RegionTLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_STRING_FROM_CHARS(_region_tlab, RegionTLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_STRING_FROM_STRING(_region_tlab, RegionTLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_OBJECT_WITH_ACCESS_CHECK(_tlab, TLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_STRING_OBJECT(_tlab, TLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_STRING_FROM_BYTES(_tlab, TLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_STRING_FROM_CHARS(_tlab, TLAB)
GENERATE_ALLOC_ENTRYPOINTS_ALLOC_STRING_FROM_STRING(_tlab, TLAB)

// Allocate an object of the class in a0 in the thread local buffer. The caller is responsible
// for the StoreStore barrier before the object is published.
.macro GENERATE_ALLOC_OBJECT_TLAB name, entrypoint
ENTRY \name
  ld.d $a4, xSELF, THREAD_LOCAL_POS_OFFSET
  ld.d $a5, xSELF, THREAD_LOCAL_END_OFFSET
  // The size is very large if the class is not visibly initialized or if it is finalizable.
  // See `Class::SetStatus()`.
  ld.wu $a7, $a0, MIRROR_CLASS_OBJECT_SIZE_ALLOC_FAST_PATH_OFFSET
  add.d $a6, $a4, $a7
  bltu $a5, $a6, .Lslow_path\name
  st.d $a6, xSELF, THREAD_LOCAL_POS_OFFSET
  POISON_HEAP_REF $a0
  st.w $a0, $a4, MIRROR_OBJECT_CLASS_OFFSET
  or $a0, $a4, $zero
  jirl $zero, $ra, 0
.Lslow_path\name:
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a1, xSELF, $zero
  bl \entrypoint                        // (mirror::Class*, Thread*)
  RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
END \name
.endm

GENERATE_ALLOC_OBJECT_TLAB \
    art_quick_alloc_object_resolved_region_tlab, artAllocObjectFromCodeResolvedRegionTLAB
GENERATE_ALLOC_OBJECT_TLAB \
    art_quick_alloc_object_initialized_region_tlab, artAllocObjectFromCodeInitializedRegionTLAB
GENERATE_ALLOC_OBJECT_TLAB art_quick_alloc_object_resolved_tlab, artAllocObjectFromCodeResolvedTLAB
GENERATE_ALLOC_OBJECT_TLAB \
    art_quick_alloc_object_initialized_tlab, artAllocObjectFromCodeInitializedTLAB

// Load the size shift of the components of the array class \class.
.macro LOAD_COMPONENT_SIZE_SHIFT shift, class
  ld.wu \shift, \class, MIRROR_CLASS_COMPONENT_TYPE_OFFSET
  UNPOISON_HEAP_REF \shift
  ld.wu \shift, \shift, MIRROR_CLASS_OBJECT_PRIMITIVE_TYPE_OFFSET
  srli.d \shift, \shift, PRIMITIVE_TYPE_SIZE_SHIFT_SHIFT
.endm

// Allocate an array with the class in a0 and the length in a1 in the thread local buffer. The
// caller is responsible for the StoreStore barrier before the array is published. Array classes
// are always initialized and never finalizable. \shift is the size shift of the components, or
// -1 if it is not known.
.macro GENERATE_ALLOC_ARRAY_TLAB name, entrypoint, shift
ENTRY \name
  // Calculate the size. The length counts as an unsigned value, so that the size of an array with
  // a negative length is larger than every buffer.
  bstrpick.d $a5, $a1, 31, 0
  .if \shift == -1
    LOAD_COMPONENT_SIZE_SHIFT $a4, $a0
    sll.d $a5, $a5, $a4
    addi.d $a5, $a5, (MIRROR_INT_ARRAY_DATA_OFFSET + OBJECT_ALIGNMENT_MASK)
#if MIRROR_LONG_ARRAY_DATA_OFFSET != MIRROR_INT_ARRAY_DATA_OFFSET + 4
#error Long array data offset must be 4 greater than int array data offset.
#endif
    // Add 4 if the size shift is 3.
    addi.d $a4, $a4, 1
    andi $a4, $a4, 4
    add.d $a5, $a5, $a4
  .else
    .if \shift != 0
      slli.d $a5, $a5, \shift
    .endif
    .if \shift == 3
      addi.d $a5, $a5, (MIRROR_WIDE_ARRAY_DATA_OFFSET + OBJECT_ALIGNMENT_MASK)
    .else
      addi.d $a5, $a5, (MIRROR_INT_ARRAY_DATA_OFFSET + OBJECT_ALIGNMENT_MASK)
    .endif
  .endif
#if OBJECT_ALIGNMENT_MASK != 7
#error Object alignment mask not as expected.
#endif
  bstrins.d $a5, $zero, 2, 0
  li.w $a6, MIN_LARGE_OBJECT_THRESHOLD
  bgeu $a5, $a6, .Lslow_path\name       // Possibly a large object.

  ld.d $a4, xSELF, THREAD_LOCAL_POS_OFFSET
  ld.d $a6, xSELF, THREAD_LOCAL_END_OFFSET
  add.d $a5, $a4, $a5
  bltu $a6, $a5, .Lslow_path\name
  st.d $a5, xSELF, THREAD_LOCAL_POS_OFFSET
  POISON_HEAP_REF $a0
  st.w $a0, $a4, MIRROR_OBJECT_CLASS_OFFSET
  st.w $a1, $a4, MIRROR_ARRAY_LENGTH_OFFSET
  or $a0, $a4, $zero
  jirl $zero, $ra, 0
.Lslow_path\name:
  SETUP_SAVE_REFS_ONLY_FRAME
  or $a2, xSELF, $zero
  bl \entrypoint                        // (mirror::Class*, int32_t, Thread*)
  RETURN_OR_DEOPT_IF_RESULT_IS_NON_NULL_OR_DELIVER
END \name
.endm

.macro GENERATE_ALLOC_ARRAYS_TLAB suffix, entrypoint
GENERATE_ALLOC_ARRAY_TLAB art_quick_alloc_array_resolved\suffix, \entrypoint, -1
GENERATE_ALLOC_ARRAY_TLAB art_quick_alloc_array_resolved8\suffix, \entrypoint, 0
GENERATE_ALLOC_ARRAY_TLAB art_quick_alloc_array_resolved16\suffix, \entrypoint, 1
GENERATE_ALLOC_ARRAY_TLAB art_quick_alloc_array_resolved32\suffix, \entrypoint, 2
GENERATE_ALLOC_ARRAY_TLAB art_quick_alloc_array_resolved64\suffix, \entrypoint, 3
.endm

GENERATE_ALLOC_ARRAYS_TLAB _region_tlab, artAllocArrayFromCodeResolvedRegionTLAB
GENERATE_ALLOC_ARRAYS_TLAB _tlab, artAllocArrayFromCodeResolvedTLAB

// Shared definitions generate all static and instance get/set slow paths.
// They are placed after the LoongArch downcall and return macros above.
#include "arch/quick_field_entrypoints.S"
GENERATE_FIELD_ENTRYPOINTS

// Return a0 from an entrypoint with a save-everything frame, or deoptimize the caller if the
// debugger or a class redefinition asked for it while the runtime call was running.
.macro DEOPT_OR_RESTORE_SAVE_EVERYTHING_FRAME_AND_RETURN_A0 temp, is_ref
  ld.wu \temp, xSELF, THREAD_DEOPT_CHECK_REQUIRED_OFFSET
  CFI_REMEMBER_STATE
  bnez \temp, .Lcheck_deopt\@
  RESTORE_SAVE_EVERYTHING_FRAME /* load_a0= */ 0
  jirl $zero, $ra, 0
.Lcheck_deopt\@:
  CFI_RESTORE_STATE_AND_DEF_CFA FRAME_SIZE_SAVE_EVERYTHING
  st.d $a0, $sp, SAVE_EVERYTHING_FRAME_OFFSET_A0  // Update the result in the frame.
  addi.d $a2, $zero, \is_ref
  or $a1, $a0, $zero
  or $a0, xSELF, $zero
  bl artDeoptimizeIfNeeded              // (Thread*, uintptr_t, bool)
  CFI_REMEMBER_STATE
  bnez $a0, .Ldeopt_everything\@
  RESTORE_SAVE_EVERYTHING_FRAME
  jirl $zero, $ra, 0
.Ldeopt_everything\@:
  CFI_RESTORE_STATE_AND_DEF_CFA FRAME_SIZE_SAVE_EVERYTHING
  bl art_quick_do_long_jump             // (Context*)
  break 0
.endm

// Compiled code expects that these entrypoints change no register except a0, ra and the
// assembler's scratch registers. They take an index or a class in a0.
.macro ONE_ARG_SAVE_EVERYTHING_DOWNCALL \
    name, entrypoint, runtime_method_offset = RUNTIME_SAVE_EVERYTHING_METHOD_OFFSET
ENTRY \name
  SETUP_SAVE_EVERYTHING_FRAME \runtime_method_offset
  or $a1, xSELF, $zero
  bl \entrypoint                        // (uint32_t/Class* index/klass, Thread* self)
  beqz $a0, .Leverything_exception\@
  DEOPT_OR_RESTORE_SAVE_EVERYTHING_FRAME_AND_RETURN_A0 /* temp= */ $a1, /* is_ref= */ 1
.Leverything_exception\@:
  DELIVER_PENDING_EXCEPTION_FRAME_READY
END \name
.endm

ONE_ARG_SAVE_EVERYTHING_DOWNCALL \
    art_quick_initialize_static_storage, artInitializeStaticStorageFromCode, \
    RUNTIME_SAVE_EVERYTHING_FOR_CLINIT_METHOD_OFFSET
ONE_ARG_SAVE_EVERYTHING_DOWNCALL \
    art_quick_resolve_type, artResolveTypeFromCode, \
    RUNTIME_SAVE_EVERYTHING_FOR_CLINIT_METHOD_OFFSET
ONE_ARG_SAVE_EVERYTHING_DOWNCALL \
    art_quick_resolve_type_and_verify_access, artResolveTypeAndVerifyAccessFromCode
ONE_ARG_SAVE_EVERYTHING_DOWNCALL art_quick_resolve_method_handle, artResolveMethodHandleFromCode
ONE_ARG_SAVE_EVERYTHING_DOWNCALL art_quick_resolve_method_type, artResolveMethodTypeFromCode
ONE_ARG_SAVE_EVERYTHING_DOWNCALL art_quick_resolve_string, artResolveStringFromCode

// Monitor operations. The no-inline variants are the slow paths of the others and the
// entrypoints ART installs when lock tracing is enabled.
ENTRY art_quick_lock_object
  LOCK_OBJECT_FAST_PATH $a0, art_quick_lock_object_no_inline, 1
END art_quick_lock_object
ONE_ARG_DOWNCALL art_quick_lock_object_no_inline, artLockObjectFromCode, \
                 RETURN_OR_DEOPT_IF_INT_RESULT_IS_ZERO_OR_DELIVER
ENTRY art_quick_unlock_object
  UNLOCK_OBJECT_FAST_PATH $a0, art_quick_unlock_object_no_inline, 1
END art_quick_unlock_object
ONE_ARG_DOWNCALL art_quick_unlock_object_no_inline, artUnlockObjectFromCode, \
                 RETURN_OR_DEOPT_IF_INT_RESULT_IS_ZERO_OR_DELIVER

// a0: payload, a1: array.
TWO_ARG_DOWNCALL art_quick_handle_fill_data, artHandleFillArrayDataFromCode, \
                 RETURN_OR_DEOPT_IF_INT_RESULT_IS_ZERO_OR_DELIVER

// Proxy calls use a refs-and-args frame so a moving GC can update the receiver
// and all managed arguments while the runtime reflects into the invocation
// handler.
ENTRY art_quick_proxy_invoke_handler
  SETUP_SAVE_REFS_AND_ARGS_FRAME_WITH_METHOD_IN_A0
  or $a2, xSELF, $zero
  or $a3, $sp, $zero
  bl artQuickProxyInvokeHandler
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
END art_quick_proxy_invoke_handler

// Marshal a managed quick frame to the platform JNI ABI. The runtime helper
// writes eight GPRs, eight FPRs, the @CriticalNative hidden method argument,
// and the native-call stack pointer into the reserved area.
ENTRY art_quick_generic_jni_trampoline
  SETUP_SAVE_REFS_AND_ARGS_FRAME_WITH_METHOD_IN_A0
  or $fp, $sp, $zero
  .cfi_def_cfa_register 22

  // GENERIC_JNI_TRAMPOLINE_RESERVED_AREA is 5120 bytes, larger than an
  // addi immediate; materialize it without using r21.
  lu12i.w $t0, 1
  addi.d $t0, $t0, 1024
  sub.d $sp, $sp, $t0
  or $a0, xSELF, $zero
  or $a1, $fp, $zero
  or $a2, $sp, $zero
  bl artQuickGenericJniTrampoline
  beqz $a0, .Lgeneric_jni_exception

  or $t2, $a0, $zero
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
  ld.d $t0, $sp, 128
  ld.d $t1, $sp, 136
  or $sp, $t1, $zero
  jirl $ra, $t2, 0

  // artQuickGenericJniEndTrampoline returns the integer result in a0; copy
  // the floating result through a2 as raw bits for float/double JNI returns.
  or $a1, $a0, $zero
  or $a0, xSELF, $zero
  movfr2gr.d $a2, $fa0
  bl artQuickGenericJniEndTrampoline
  ld.d $t0, xSELF, THREAD_EXCEPTION_OFFSET
  CFI_REMEMBER_STATE
  bnez $t0, .Lgeneric_jni_exception
  or $sp, $fp, $zero
  .cfi_def_cfa_register 3
  CFI_REMEMBER_STATE

  LOAD_RUNTIME_INSTANCE $t0
  ld.d $t0, $t0, RUNTIME_INSTRUMENTATION_OFFSET
  ld.bu $t0, $t0, INSTRUMENTATION_RUN_EXIT_HOOKS_OFFSET
  bnez $t0, .Lgeneric_jni_call_exit_hook
.Lgeneric_jni_return:
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  jirl $zero, $ra, 0

.Lgeneric_jni_call_exit_hook:
  CFI_RESTORE_STATE_AND_DEF_CFA FRAME_SIZE_SAVE_REFS_AND_ARGS
  movgr2fr.d $fa0, $a0
  ori $a4, $zero, FRAME_SIZE_SAVE_REFS_AND_ARGS
  bl art_quick_method_exit_hook
  b .Lgeneric_jni_return

.Lgeneric_jni_exception:
  // fp remains the managed-frame SP both before and after the native call. Keep
  // the native method's frame and deliver from an all-callee-saves frame below it.
  or $sp, $fp, $zero
  CFI_RESTORE_STATE_AND_DEF_CFA FRAME_SIZE_SAVE_REFS_AND_ARGS
  DELIVER_PENDING_EXCEPTION
END art_quick_generic_jni_trampoline

// Managed quick ABI -> switch interpreter bridge.
// a0 is the target ArtMethod. The refs-and-args frame makes all live
// references visible to GC while artQuickToInterpreterBridge executes.
ENTRY art_quick_to_interpreter_bridge
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a1, xSELF, $zero
  or $a2, $sp, $zero
  bl artQuickToInterpreterBridge
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  movgr2fr.d $fa0, $a0
  RETURN_OR_DELIVER_PENDING_EXCEPTION_AFTER_RESTORE
END art_quick_to_interpreter_bridge

// Resolve the method in a0 and branch straight to the generated quick code.
ENTRY art_quick_resolution_trampoline
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a2, xSELF, $zero
  or $a3, $sp, $zero
  bl artQuickResolutionTrampoline
  // t0 is caller-save and is not restored by this callee-save frame.
  or $t0, $a0, $zero
  ld.d $a0, $sp, 0                 // Reload the resolved method.
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  beqz $t0, .Lresolution_exception
  jirl $zero, $t0, 0
.Lresolution_exception:
  DELIVER_PENDING_EXCEPTION
END art_quick_resolution_trampoline

// Obsolete compiled methods always transfer to the runtime, which returns a
// long-jump Context after selecting the interpreter/deoptimization path.
ENTRY art_invoke_obsolete_method_stub
  SETUP_SAVE_ALL_CALLEE_SAVES_FRAME
  or $a1, xSELF, $zero
  bl artInvokeObsoleteMethod
  bl art_quick_do_long_jump
  break 0
END art_invoke_obsolete_method_stub

// Shared slow path for unresolved managed invokes. The helper returns the
// resolved ArtMethod in a0 and its quick entrypoint in a1, or null in a0 with a
// pending exception.
.macro INVOKE_TRAMPOLINE_BODY cxx_name
  SETUP_SAVE_REFS_AND_ARGS_FRAME
  or $a2, xSELF, $zero
  or $a3, $sp, $zero
  bl \cxx_name
  or $t0, $a1, $zero
  RESTORE_SAVE_REFS_AND_ARGS_FRAME
  beqz $a0, .Linvoke_exception\@
  jirl $zero, $t0, 0
.Linvoke_exception\@:
  DELIVER_PENDING_EXCEPTION
.endm

.macro INVOKE_TRAMPOLINE c_name, cxx_name
ENTRY \c_name
  INVOKE_TRAMPOLINE_BODY \cxx_name
END \c_name
.endm

INVOKE_TRAMPOLINE art_quick_invoke_interface_trampoline_with_access_check, artInvokeInterfaceTrampolineWithAccessCheck
INVOKE_TRAMPOLINE art_quick_invoke_static_trampoline_with_access_check, artInvokeStaticTrampolineWithAccessCheck
INVOKE_TRAMPOLINE art_quick_invoke_direct_trampoline_with_access_check, artInvokeDirectTrampolineWithAccessCheck
INVOKE_TRAMPOLINE art_quick_invoke_super_trampoline_with_access_check, artInvokeSuperTrampolineWithAccessCheck
INVOKE_TRAMPOLINE art_quick_invoke_virtual_trampoline_with_access_check, artInvokeVirtualTrampolineWithAccessCheck

// Resolve an IMT conflict. a0 is the conflict method, whose data pointer is the
// ImtConflictTable: pairs of interface method and target, ended by a null pair. t0 is
// the hidden argument with the interface method.
ENTRY art_quick_imt_conflict_trampoline
  ld.d $t1, $a0, ART_METHOD_JNI_OFFSET_64       // ImtConflictTable*
.Limt_table_iterate:
  ld.d $t2, $t1, 0                              // Interface method.
  beq $t2, $t0, .Limt_table_found
  addi.d $t1, $t1, 16
  bnez $t2, .Limt_table_iterate                 // A null entry ends the table.
  b .Limt_table_conflict
.Limt_table_found:
  ld.d $a0, $t1, 8                              // Target method.
  ld.d $t1, $a0, ART_METHOD_QUICK_CODE_OFFSET_64
  jirl $zero, $t1, 0
.Limt_table_conflict:
  // Let the runtime populate the table and find the target.
  or $a0, $t0, $zero
  INVOKE_TRAMPOLINE_BODY artInvokeInterfaceTrampoline
END art_quick_imt_conflict_trampoline

// String.indexOf(char, start). On entry a0 is the string, a1 the char (at most 0xffff) and a2
// the start index. Returns the index of the char or -1 in a0.
ENTRY art_quick_indexof
  ld.wu $a3, $a0, MIRROR_STRING_COUNT_OFFSET
  addi.d $a0, $a0, MIRROR_STRING_VALUE_OFFSET
#if (STRING_COMPRESSION_FEATURE)
  andi $a4, $a3, 1                              // 0 if the string is compressed.
  srli.d $a3, $a3, 1                            // Length.
#endif
  srai.w $a5, $a2, 31
  andn $a2, $a2, $a5                            // A negative start index counts as 0.
  bge $a2, $a3, .Lindexof_no_match
#if (STRING_COMPRESSION_FEATURE)
  beqz $a4, .Lindexof_compressed
#endif
  alsl.d $a2, $a2, $a0, 1                       // Start of the data to test.
  alsl.d $a3, $a3, $a0, 1                       // End of the data.
.Lindexof_loop:
  ld.hu $a4, $a2, 0
  beq $a4, $a1, .Lindexof_match
  addi.d $a2, $a2, 2
  bne $a2, $a3, .Lindexof_loop
.Lindexof_no_match:
  addi.d $a0, $zero, -1
  jirl $zero, $ra, 0
.Lindexof_match:
  sub.d $a0, $a2, $a0
  srli.d $a0, $a0, 1
  jirl $zero, $ra, 0
#if (STRING_COMPRESSION_FEATURE)
.Lindexof_compressed:
  add.d $a2, $a2, $a0
  add.d $a3, $a3, $a0
.Lindexof_compressed_loop:
  ld.bu $a4, $a2, 0
  beq $a4, $a1, .Lindexof_compressed_match
  addi.d $a2, $a2, 1
  bne $a2, $a3, .Lindexof_compressed_loop
  addi.d $a0, $zero, -1
  jirl $zero, $ra, 0
.Lindexof_compressed_match:
  sub.d $a0, $a2, $a0
  jirl $zero, $ra, 0
#endif
END art_quick_indexof

// Restore a Context returned by artDeliverPendingExceptionFromCode or a
// deoptimization entrypoint. Context has 33 GPR slots (r0-r31, PC) followed
// by 32 FPR slots. r2/$tp and r21 are deliberately not restored.
ENTRY art_quick_do_long_jump
  INCREASE_FRAME 528
  or $a1, $sp, $zero
  addi.d $a2, $sp, LOONGARCH64_LONG_JUMP_GPRS_SIZE
  bl artContextCopyForLongJump

  // a0 points at the floating-point register image.
  addi.d $a0, $sp, LOONGARCH64_LONG_JUMP_GPRS_SIZE
  fld.d $fa0,  $a0, 8*0
  fld.d $fa1,  $a0, 8*1
  fld.d $fa2,  $a0, 8*2
  fld.d $fa3,  $a0, 8*3
  fld.d $fa4,  $a0, 8*4
  fld.d $fa5,  $a0, 8*5
  fld.d $fa6,  $a0, 8*6
  fld.d $fa7,  $a0, 8*7
  fld.d $ft0,  $a0, 8*8
  fld.d $ft1,  $a0, 8*9
  fld.d $ft2,  $a0, 8*10
  fld.d $ft3,  $a0, 8*11
  fld.d $ft4,  $a0, 8*12
  fld.d $ft5,  $a0, 8*13
  fld.d $ft6,  $a0, 8*14
  fld.d $ft7,  $a0, 8*15
  fld.d $ft8,  $a0, 8*16
  fld.d $ft9,  $a0, 8*17
  fld.d $ft10, $a0, 8*18
  fld.d $ft11, $a0, 8*19
  fld.d $ft12, $a0, 8*20
  fld.d $ft13, $a0, 8*21
  fld.d $ft14, $a0, 8*22
  fld.d $ft15, $a0, 8*23
  fld.d $fs0,  $a0, 8*24
  fld.d $fs1,  $a0, 8*25
  fld.d $fs2,  $a0, 8*26
  fld.d $fs3,  $a0, 8*27
  fld.d $fs4,  $a0, 8*28
  fld.d $fs5,  $a0, 8*29
  fld.d $fs6,  $a0, 8*30
  fld.d $fs7,  $a0, 8*31

  // Restore GPRs. Keep t0/t1 as temporaries for the final SP/PC handoff.
  ld.d $ra,  $sp, 8*1
  ld.d $a0,  $sp, 8*4
  ld.d $a1,  $sp, 8*5
  ld.d $a2,  $sp, 8*6
  ld.d $a3,  $sp, 8*7
  ld.d $a4,  $sp, 8*8
  ld.d $a5,  $sp, 8*9
  ld.d $a6,  $sp, 8*10
  ld.d $a7,  $sp, 8*11
  ld.d $t2,  $sp, 8*14
  ld.d $t3,  $sp, 8*15
  ld.d $t4,  $sp, 8*16
  ld.d $t5,  $sp, 8*17
  ld.d $t6,  $sp, 8*18
  ld.d $t7,  $sp, 8*19
  ld.d $t8,  $sp, 8*20
  ld.d $fp,  $sp, 8*22
  ld.d $s0,  $sp, 8*23
  ld.d $s1,  $sp, 8*24
  ld.d $s2,  $sp, 8*25
  ld.d $s3,  $sp, 8*26
  ld.d $s4,  $sp, 8*27
  ld.d $s5,  $sp, 8*28
  ld.d $s6,  $sp, 8*29
  ld.d $s7,  $sp, 8*30
  ld.d $s8,  $sp, 8*31
  ld.d $t0,  $sp, 8*3
  ld.d $t1,  $sp, 8*32
  or $sp, $t0, $zero
  jirl $zero, $t1, 0
END art_quick_do_long_jump
