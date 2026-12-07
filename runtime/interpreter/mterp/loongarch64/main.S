%def header():
/*
 * Copyright (C) 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

/*
 * This is a #include, not a %include, because we want the C pre-processor
 * to expand the macros into assembler assignment statements.
 */
#include "asm_support.h"
#include "arch/loongarch64/asm_support_loongarch64.S"

/**
 * LoongArch64 LP64D ABI general notes
 *
 * 32 general purpose registers
 * - fixed purpose: zero, ra, sp, tp (ELF TLS pointer), r21 (reserved), s8
 *     s8/tr: ART thread register - do not clobber!
 * - temporaries: t0-t8
 * - arguments: a0-a7
 * - callee saved: ra, s0-s7, s9/fp
 *     s9 is another name of fp. These files use s9, so that "fp" only means the
 *     interpreted frame pointer.
 *
 * 32 floating point registers
 * - temporaries: ft0-ft15
 * - arguments: fa0-fa7
 * - callee saved: fs0-fs7
 *
 * Managed code passes the ArtMethod* in a0, arguments in a1-a7 and fa0-fa7, and the rest on the
 * stack. 32-bit integers are sign-extended and references are zero-extended to 64 bits.
 */

// Android references
//   Bytecodes: https://source.android.com/docs/core/runtime/dalvik-bytecode
//   Instruction formats: https://source.android.com/docs/core/runtime/instruction-formats
//   Shorty: https://source.android.com/docs/core/runtime/dex-format#shortydescriptor

// Register names without the dollar sign, which would be a template variable in the files below.
// The macros included above already use the real names.
#define zero $$zero
#define ra   $$ra
#define sp   $$sp
#define a0   $$a0
#define a1   $$a1
#define a2   $$a2
#define a3   $$a3
#define a4   $$a4
#define a5   $$a5
#define a6   $$a6
#define a7   $$a7
#define t0   $$t0
#define t1   $$t1
#define t2   $$t2
#define t3   $$t3
#define t4   $$t4
#define t5   $$t5
#define t6   $$t6
#define t7   $$t7
#define t8   $$t8
#define s0   $$s0
#define s1   $$s1
#define s2   $$s2
#define s3   $$s3
#define s4   $$s4
#define s5   $$s5
#define s6   $$s6
#define s7   $$s7
#define s8   $$s8
#define s9   $$fp
#define fa0  $$fa0
#define fa1  $$fa1
#define fa2  $$fa2
#define fa3  $$fa3
#define fa4  $$fa4
#define fa5  $$fa5
#define fa6  $$fa6
#define fa7  $$fa7
#define fcc0 $$fcc0
#define fcc1 $$fcc1

// Fixed register usages in Nterp.
//    nickname  ABI    reg   purpose
#undef xSELF
#define xSELF    s8  // r31,  Thread* self pointer
#define xFP      s0  // r23,  interpreted frame pointer: to access locals and args
#define xPC      s1  // r24,  interpreted program counter: to fetch instructions
#define xINST    s2  // r25,  first 16-bit code unit of current instruction
#define xIBASE   s3  // r26,  interpreted instruction base pointer: for computed goto
#define xREFS    s4  // r27,  base of object references of dex registers
// s5, s6, s7 and s9 hold values across calls within one handler.

// DWARF register numbers: rN is N, fN is 32 + N. The assembler does not take register names in CFI
// directives.
#define CFI_TMP  4   // DWARF register number for       a0/r4
#define CFI_SP   3   // DWARF register number for       sp/r3
#define CFI_DEX  24  // DWARF register number for xPC  /s1/r24
#define CFI_REFS 27  // DWARF register number for xREFS/s4/r27

// Synchronization
//
// Object publication.
// new-instance and new-array operations must first perform a store-store "constructor fence" to
// ensure their new object references are correctly published with a subsequent SET_VREG_OBJECT.
//
// Volatile load/store.
// A volatile load is implemented as: load ; dbar acquire.
// A 32-bit or 64-bit volatile store is implemented as: amswap_db.{w,d}, a full barrier on both sides.
// A volatile store for a narrower type is implemented as: dbar release ; store ; dbar full.
// This is also the mapping of sequentially consistent atomics in the C++ runtime, where every
// store is followed by a full barrier.

// An assembly entry for nterp.
.macro OAT_ENTRY name
    .type \name, @function
    .hidden \name
    .global \name
    .balign 16
\name:
.endm

.macro SIZE name
    .size \name, .-\name
.endm

// Similar to ENTRY but without the CFI directives.
.macro NAME_START name
    .type \name, @function
    .hidden \name  // Hide this as a global symbol, so we do not incur plt calls.
    .global \name
    /* Cache alignment for function entry */
    .balign 16
\name:
.endm

.macro NAME_END name
  SIZE \name
.endm

// Macro for defining entrypoints into runtime. We don't need to save registers (we're not holding
// references there), but there is no kDontSave runtime method. So just use the kSaveRefsOnly
// runtime method.
.macro NTERP_TRAMPOLINE name, helper
ENTRY \name
    SETUP_SAVE_REFS_ONLY_FRAME
    bl \helper
    RESTORE_SAVE_REFS_ONLY_FRAME
    ld.d t0, xSELF, THREAD_EXCEPTION_OFFSET
    bnez t0, nterp_deliver_pending_exception
    ret
END \name
.endm

// Unpack code items from dex format.
// Input: \code_item
// Output:
//   - \regs: register count
//   - \outs: out count
//   - \ins: in count. If set to register "zero", load is skipped.
//   - \code_item: holds instruction array on exit
.macro FETCH_CODE_ITEM_INFO code_item, regs, outs, ins
    // Unpack values from regular dex format.
    ld.hu \regs, \code_item, CODE_ITEM_REGISTERS_SIZE_OFFSET
    ld.hu \outs, \code_item, CODE_ITEM_OUTS_SIZE_OFFSET
    .ifnc \ins, zero
      ld.hu \ins, \code_item, CODE_ITEM_INS_SIZE_OFFSET
    .endif
    addi.d \code_item, \code_item, CODE_ITEM_INSNS_OFFSET
.endm

.macro EXPORT_PC
    st.d xPC, xREFS, -16
.endm

.macro TEST_IF_MARKING reg, label
    ld.b \reg, xSELF, THREAD_IS_GC_MARKING_OFFSET
    bnez \reg, \label
.endm

// Clobbers: t0
.macro DO_SUSPEND_CHECK continue
    ld.w t0, xSELF, THREAD_FLAGS_OFFSET
    andi t0, t0, THREAD_SUSPEND_OR_CHECKPOINT_REQUEST
    beqz t0, \continue
    EXPORT_PC
    bl art_quick_test_suspend
.endm

// Fetch one or more half-word units from an offset past the current PC.
// The offset is specified in 16-bit code units.
//
// A \width flag allows reading 32 bits (2 units) or 64 bits (4 units) from the offset.
// These wider loads can be unaligned, which all 64-bit LoongArch cores support in user mode.
//
// If \width=8, \byte={0,1} indexes into the code unit at the offset.
//
// Default behavior loads one code unit with unsigned zext.
// The \signed flag is for signed sext, for shorter loads.
//
// Does not advance xPC.
.macro FETCH reg, count, signed=0, width=16, byte=0
    .if \width == 8
      .if \signed
        ld.b  \reg, xPC, (\count*2 + \byte)
      .else
        ld.bu \reg, xPC, (\count*2 + \byte)
      .endif
    .elseif \width == 16
      .if \signed
        ld.h  \reg, xPC, (\count*2)
      .else
        ld.hu \reg, xPC, (\count*2)
      .endif
    .elseif \width == 32
      .if \signed
        ld.w  \reg, xPC, (\count*2)
      .else
        ld.wu \reg, xPC, (\count*2)
      .endif
    .elseif \width == 64
      ld.d  \reg, xPC, (\count*2)
    .else
      .error "FETCH: unsupported width"
    .endif
.endm

// Fetch the next instruction, from xPC into xINST.
// Does not advance xPC.
.macro FETCH_INST
    ld.hu xINST, xPC, 0  // zero in upper 48 bits
.endm

// Fetch the next instruction, from xPC into xINST. Advance xPC by \count units, each 2 bytes.
//
// Immediates have a 12-bit offset range from xPC. Thus, \count can range from -1024 to 1023.
//
// Note: Must be placed AFTER anything that can throw an exception, or the exception catch may miss.
// Thus, this macro must be placed after EXPORT_PC.
.macro FETCH_ADVANCE_INST count
    ld.hu xINST, xPC, (\count*2)  // zero in upper 48 bits
    addi.d xPC, xPC, (\count*2)
.endm

// Operand fields of the first code unit. The upper bits of xINST are zero.
// B|A|op: A is bits 11-8 and B is bits 15-12.
.macro GET_INST_A reg
    bstrpick.d \reg, xINST, 11, 8
.endm
.macro GET_INST_B reg
    srli.d \reg, xINST, 12
.endm
// AA|op
.macro GET_INST_AA reg
    srli.d \reg, xINST, 8
.endm

// Clobbers: \reg
.macro GET_INST_OPCODE reg
    andi \reg, xINST, 0xFF
.endm

// Clobbers: \reg
.macro GOTO_OPCODE reg
    slli.d \reg, \reg, ${handler_size_bits}
    add.d \reg, \reg, xIBASE
    jr \reg
.endm

// Clobbers: \z0, \z1
.macro FETCH_FROM_THREAD_CACHE reg, miss_label, z0, z1
    // See art::InterpreterCache::IndexOf() for computing index of key within cache array.
    // Entry address: xSELF + OFFSET + ((xPC>>2 & 0xFF) << 4)
#if (THREAD_INTERPRETER_CACHE_SIZE_LOG2 != 8)
#error Expected interpreter cache array size = 256 elements
#endif
#if (THREAD_INTERPRETER_CACHE_SIZE_SHIFT != 2)
#error Expected interpreter cache entry size = 16 bytes
#endif
#if ((THREAD_INTERPRETER_CACHE_OFFSET & 0x3) != 0)
#error Expected interpreter cache offset to be 4-byte aligned
#endif
#if (THREAD_INTERPRETER_CACHE_OFFSET + 8 >= 0x8000)
#error Expected interpreter cache offset to fit LDPTR
#endif
    bstrpick.d \z0, xPC, 9, 2
    alsl.d \z0, \z0, xSELF, 4
    ldptr.d \z1, \z0, THREAD_INTERPRETER_CACHE_OFFSET  // z1 := dex PC
    bne xPC, \z1, \miss_label
    ldptr.d \reg, \z0, THREAD_INTERPRETER_CACHE_OFFSET + 8
                                        // value: depends on context; see call site
.endm

// Inputs:
//   - a0
//   - xSELF
// Clobbers: t0, t1
.macro CHECK_AND_UPDATE_SHARED_MEMORY_METHOD if_hot, if_not_hot
    ld.w t0, a0, ART_METHOD_ACCESS_FLAGS_OFFSET
    BRANCH_IF_BIT_CLEAR t1, t0, ART_METHOD_IS_MEMORY_SHARED_FLAG_BIT, \if_hot
    // Intrinsics are always in the boot image and considered hot.
    BRANCH_IF_BIT_SET t1, t0, ART_METHOD_IS_INTRINSIC_FLAG_BIT, \if_hot
    ld.w t0, xSELF, THREAD_SHARED_METHOD_HOTNESS_OFFSET  // t0 := hotness
    beqz t0, \if_hot

    addi.w t0, t0, -1  // increase hotness
    st.w t0, xSELF, THREAD_SHARED_METHOD_HOTNESS_OFFSET
    b \if_not_hot
.endm

// Update xPC by \units code units. On back edges, perform hotness and suspend.
// Clobbers: t0
.macro BRANCH units
    alsl.d xPC, \units, xPC, 1
    bge zero, \units, NterpHotnessCheck
                        // If branch is <= 0, increase hotness and do a suspend check.
    FETCH_INST
    GET_INST_OPCODE t0
    GOTO_OPCODE t0
.endm

// Increase method hotness before starting the method.
// Hardcoded:
// - a0: ArtMethod*
// Clobbers: t0, t1
.macro START_EXECUTING_INSTRUCTIONS
    ld.d a0, sp, 0
    ld.hu t0, a0, ART_METHOD_HOTNESS_COUNT_OFFSET  // t0 := hotness
#if (NTERP_HOTNESS_VALUE != 0)
#error Expected 0 for hotness value
#endif
    // If the counter is at zero (hot), handle it in the runtime.
    beqz t0, 3f
    addi.d t0, t0, -1  // increase hotness
    st.h t0, a0, ART_METHOD_HOTNESS_COUNT_OFFSET
1:
    DO_SUSPEND_CHECK continue=2f
2:
    FETCH_INST
    GET_INST_OPCODE t0
    GOTO_OPCODE t0
3:
    CHECK_AND_UPDATE_SHARED_MEMORY_METHOD if_hot=4f, if_not_hot=1b
4:
    move a1, zero  // dex_pc_ptr=nullptr
    move a2, zero  // vregs=nullptr
    bl nterp_hot_method
    b 2b
.endm

// 64 bit read
// Clobbers: \reg
// Safe if \reg == \vreg.
.macro GET_VREG_WIDE reg, vreg
    alsl.d \reg, \vreg, xFP, 2  // vreg addr in register array
    ld.d \reg, \reg, 0          // reg := fp[vreg](lo) | fp[vreg+1](hi)
.endm

// 64 bit write
// Clobbers: z0
// Safe if \z0 == \vreg.
.macro SET_VREG_WIDE reg, vreg, z0
    slli.d \z0, \vreg, 2        // vreg offset in both arrays
    stx.d \reg, xFP, \z0        // fp[vreg] := reg(lo) ; fp[vreg+1] := reg(hi)
    stx.d zero, xREFS, \z0      // refs[vreg] := null ; refs[vreg+1] := null
.endm

// Object read
// Clobbers: \reg
// Safe if \reg == \vreg.
.macro GET_VREG_OBJECT reg, vreg
    alsl.d \reg, \vreg, xREFS, 2  // vreg addr in reference array
    ld.wu \reg, \reg, 0           // reg := refs[vreg]
.endm

// Object write
// Clobbers: z0
// Safe if \z0 == \vreg.
.macro SET_VREG_OBJECT reg, vreg, z0
    slli.d \z0, \vreg, 2        // vreg offset in both arrays
    stx.w \reg, xFP, \z0        // fp[vreg] := reg
    stx.w \reg, xREFS, \z0      // refs[vreg] := reg
.endm

// Floating-point 64 bit read
// Clobbers: \reg, \vreg
.macro GET_VREG_DOUBLE reg, vreg
    alsl.d \vreg, \vreg, xFP, 2  // vreg addr in register array
    fld.d \reg, \vreg, 0         // reg := fp[vreg](lo) | fp[vreg+1](hi)
.endm

// Floating-point 64 bit write
// Clobbers: z0
// Safe if \z0 == \vreg.
.macro SET_VREG_DOUBLE reg, vreg, z0
    slli.d \z0, \vreg, 2        // vreg offset in both arrays
    fstx.d \reg, xFP, \z0       // fp[vreg] := reg(lo) ; fp[vreg+1] := reg(hi)
    stx.d zero, xREFS, \z0      // refs[vreg] := null ; refs[vreg+1] := null
.endm

// Put "%def" definitions after ".macro" definitions for proper expansion. %def is greedy.

// Typed read, defaults to 32-bit read
// Note: An object ref requires a zero-extending load.
// Clobbers: \reg
// Safe if \reg == \vreg.
%def get_vreg(reg, vreg, width=32, is_wide=False, is_unsigned=False):
%  if is_wide or width == 64:
     GET_VREG_WIDE $reg, $vreg
%  elif is_unsigned:
     alsl.d $reg, $vreg, xFP, 2  // vreg addr in register array
     ld.wu $reg, $reg, 0         // reg := fp[vreg], zext
%  else:
     alsl.d $reg, $vreg, xFP, 2  // vreg addr in register array
     ld.w $reg, $reg, 0          // reg := fp[vreg]
%#:

// Typed write, defaults to 32-bit write.
// Note: Incorrect for an object ref; it requires a store of the reference into xREFS.
// Clobbers: z0
// Safe if z0 == vreg.
%def set_vreg(reg, vreg, z0, width=32, is_wide=False):
%  if is_wide or width == 64:
     SET_VREG_WIDE $reg, $vreg, $z0
%  else:
     slli.d $z0, $vreg, 2        // vreg offset in both arrays
     stx.w $reg, xFP, $z0        // fp[vreg] := reg
     stx.w zero, xREFS, $z0      // refs[vreg] := null
%#:

// Floating-point read, defaults to 32-bit read.
// Clobbers: reg, vreg
%def get_vreg_float(reg, vreg, is_double=False):
%  if is_double:
     GET_VREG_DOUBLE $reg, $vreg
%  else:
     alsl.d $vreg, $vreg, xFP, 2  // vreg addr in register array
     fld.s $reg, $vreg, 0         // reg := fp[vreg]
%#:

// Floating-point write, defaults to 32-bit write.
// Clobbers: z0
// Safe if z0 == vreg.
%def set_vreg_float(reg, vreg, z0, is_double=False):
%  if is_double:
     SET_VREG_DOUBLE $reg, $vreg, $z0
%  else:
     slli.d $z0, $vreg, 2        // vreg offset in both arrays
     fstx.s $reg, xFP, $z0       // fp[vreg] := reg
     stx.w zero, xREFS, $z0      // refs[vreg] := null
%#:

%def entry():
/*
 * ArtMethod entry point.
 *
 * On entry:
 *  a0     ArtMethod* callee
 *  a1-a7  method parameters
 */
OAT_ENTRY ExecuteNterpWithClinitImpl
    .cfi_startproc
    // For simplicity, we don't do a read barrier here, but instead rely
    // on art_quick_resolution_trampoline to always have a suspend point before
    // calling back here.
    ld.wu t0, a0, ART_METHOD_DECLARING_CLASS_OFFSET
    ld.w t1, t0, MIRROR_CLASS_STATUS_OFFSET  // t1 := status word, sext
    // The status is the top bits of the word. Sign extension of both sides keeps the order of the
    // unsigned comparison.
    li.w t2, (MIRROR_CLASS_STATUS_VISIBLY_INITIALIZED << MIRROR_CLASS_STATUS_SHIFT)
    bgeu t1, t2, ExecuteNterpImpl
    li.w t2, (MIRROR_CLASS_STATUS_INITIALIZED << MIRROR_CLASS_STATUS_SHIFT)
    bltu t1, t2, .Linitializing_check
    dbar DBAR_STORE_STORE
    b ExecuteNterpImpl
.Linitializing_check:
    li.w t2, (MIRROR_CLASS_STATUS_INITIALIZING << MIRROR_CLASS_STATUS_SHIFT)
    bltu t1, t2, .Lresolution_trampoline
    ld.w t1, t0, MIRROR_CLASS_CLINIT_THREAD_ID_OFFSET
    ld.w t0, xSELF, THREAD_TID_OFFSET
    beq t0, t1, ExecuteNterpImpl
.Lresolution_trampoline:
    b art_quick_resolution_trampoline
    .cfi_endproc
    .type EndExecuteNterpWithClinitImpl, @function
    .hidden EndExecuteNterpWithClinitImpl
    .global EndExecuteNterpWithClinitImpl
EndExecuteNterpWithClinitImpl:

OAT_ENTRY ExecuteNterpImpl
   .cfi_startproc
%  setup_nterp_frame(cfi_refs="CFI_REFS", refs="xREFS", fp="xFP", pc="xPC", regs="s5", ins="t4", spills_sp="s6", cfi_spills_sp="29", z0="t0", z1="t1", uniq="entry")
                            // xREFS := callee refs array
                            // xFP   := callee fp array
                            // xPC   := callee dex array
                            // s5    := refs/fp vreg count
                            // t4    := ins count
                            // s6    := post-spills pre-frame sp
                            // sp    := post-frame sp
   CFI_DEFINE_DEX_PC_WITH_OFFSET(/*tmpReg*/CFI_TMP, /*dexReg*/CFI_DEX, /*dexOffset*/0)

   // Fast path: zero args.
   beqz t4, .Lentry_go

   sub.d s5, s5, t4         // s5 := a1 index in fp/refs
   ld.w s7, a0, ART_METHOD_ACCESS_FLAGS_OFFSET
                            // s7 := method flags

   // Fast path: all reference args.
   alsl.d t0, s5, xFP, 2    // t0 := &xFP[a1]
   alsl.d t1, s5, xREFS, 2  // t1 := &xREFS[a1]
   BRANCH_IF_BIT_CLEAR t2, s7, ART_METHOD_NTERP_ENTRY_POINT_FAST_PATH_FLAG_BIT, .Lentry_a1
%  setup_ref_args_and_go(fp="t0", refs="t1", refs_end="xFP", spills_sp="s6", z0="t2", z1="t3", done=".Lentry_go")

   // Fast path: instance with zero args.
.Lentry_a1:
   bstrpick.d s7, s7, ART_METHOD_IS_STATIC_FLAG_BIT, ART_METHOD_IS_STATIC_FLAG_BIT
                            // s7 := 1 if static, 0 if instance
   bnez s7, .Lentry_shorty
   st.w a1, t0, 0
   st.w a1, t1, 0
   li.w t2, 1
   beq t4, t2, .Lentry_go

   // Slow path: runtime call to obtain shorty, full setup from managed ABI.
.Lentry_shorty:
   SPILL_ALL_ARGUMENTS
   // TODO: Better way to get shorty
   bl NterpGetShorty        // arg a0
   move s9, a0              // s9 := shorty
   RESTORE_ALL_ARGUMENTS

   // temporaries are trashed, recompute some values
   alsl.d t0, s5, xFP, 2    // t0 := &xFP[a1]
   alsl.d t1, s5, xREFS, 2  // t1 := &xREFS[a1]
   addi.d t2, s9, 1         // t2 := shorty arg (skip return type)
   xori s7, s7, 1           // s7 := 0 if static, 1 if instance
   slli.d t3, s7, 2         // t3 := (static) 0, (instance) 4: fp/refs/outs byte offset
   // constant setup for gpr/fpr shorty comparisons
   li.w xINST, 'D'          // double char (unused xINST)
   li.w xIBASE, 'F'         // float char (unused xIBASE)
   li.w t7, 'J'             // long char
   li.w t8, 'L'             // ref char
   bnez s7, .Lentry_args    // instance a1 already stored into callee's xFP and xREFS

%  store_gpr_to_vreg(gpr="a1", offset="t3", shorty="t2", fp="t0", refs="t1", z0="t4", D="xINST", F="xIBASE", J="t7", L="t8", next=".Lentry_fargs")

.Lentry_args:
   // linear scan through shorty: extract non-float args
%  for gpr in ["a2", "a3", "a4", "a5", "a6", "a7"]:
%    store_gpr_to_vreg(gpr=gpr, offset="t3", shorty="t2", fp="t0", refs="t1", z0="t4", D="xINST", F="xIBASE", J="t7", L="t8", next=".Lentry_fargs")
%#:
   // We drained arg registers, so continue from caller stack's out array. Unlike the reference-only
   // fast-path, the continuation offset in the out array can vary, depending on the presence of
   // 64-bit values in the arg registers. \offset tracks this value as a byte offset.
   addi.d t5, s6, (NTERP_SIZE_SAVE_CALLEE_SAVES + 8)
                            // t5 := (caller) outs array base address
   add.d t4, t3, t0         // t4 := (callee) &FP[next]
   add.d t1, t3, t1         // t1 := (callee) &REFS[next]
   add.d t3, t3, t5         // t3 := (caller) &OUTS[next]
%  store_outs_to_vregs(outs="t3", shorty="t2", fp="t4", refs="t1", z0="t5", z1="t6", D="xINST", F="xIBASE", J="t7", L="t8", next=".Lentry_fargs")
                            // t0 = &xFP[a1], unclobbered
.Lentry_fargs:
   addi.d t1, s9, 1         // t1 := shorty arg (skip return type)
   slli.d t2, s7, 2         // t2 := starting byte offset for fp/outs, static and instance
   // linear scan through shorty: extract float args
%  for fpr in ["fa0", "fa1", "fa2", "fa3", "fa4", "fa5", "fa6", "fa7"]:
%    store_fpr_to_vreg(fpr=fpr, offset="t2", shorty="t1", fp="t0", z0="t3", D="xINST", F="xIBASE", J="t7", next=".Lentry_go")
%#:
   addi.d t3, s6, (NTERP_SIZE_SAVE_CALLEE_SAVES + 8)
                            // t3 := (caller) outs array base address
   add.d t0, t2, t0         // t0 := (callee) &FP[next]
   add.d t2, t2, t3         // t2 := (caller) &OUTS[next]
%  store_float_outs_to_vregs(outs="t2", shorty="t1", fp="t0", z0="t3", D="xINST", F="xIBASE", J="t7", next=".Lentry_go")

.Lentry_go:
    la.local xIBASE, artNterpAsmInstructionStart
    START_EXECUTING_INSTRUCTIONS
    // NOTE: no fallthrough
    // cfi info continues, and covers the whole nterp implementation.
    SIZE ExecuteNterpImpl

%def footer():
/*
 * ===========================================================================
 *  Common subroutines and data
 * ===========================================================================
 */

    .text
    .balign 4


// Enclose all code below in a symbol (which gets printed in backtraces).
NAME_START nterp_helper

// The handlers branch here directly. BL sets a return address in the nterp range for stack walking.
common_errArrayIndex:
    EXPORT_PC
    bl art_quick_throw_array_bounds  // args a0 (index), a1 (length)

common_errDivideByZero:
    EXPORT_PC
    bl art_quick_throw_div_zero

common_errNullObject:
    EXPORT_PC
    bl art_quick_throw_null_pointer_exception

NterpInvokeVirtual:
%  nterp_invoke_virtual()
NterpInvokeSuper:
%  nterp_invoke_super()
NterpInvokeDirect:
%  nterp_invoke_direct()
NterpInvokeStringInit:
%  nterp_invoke_string_init()
NterpInvokeStatic:
%  nterp_invoke_static()
NterpInvokeInterface:
%  nterp_invoke_interface()
NterpInvokePolymorphic:
%  nterp_invoke_polymorphic()
NterpInvokeCustom:
%  nterp_invoke_custom()
NterpInvokeVirtualRange:
%  nterp_invoke_virtual_range()
NterpInvokeSuperRange:
%  nterp_invoke_super_range()
NterpInvokeDirectRange:
%  nterp_invoke_direct_range()
NterpInvokeStringInitRange:
%  nterp_invoke_string_init_range()
NterpInvokeStaticRange:
%  nterp_invoke_static_range()
NterpInvokeInterfaceRange:
%  nterp_invoke_interface_range()
NterpInvokePolymorphicRange:
%  nterp_invoke_polymorphic_range()
NterpInvokeCustomRange:
%  nterp_invoke_custom_range()

NterpHotnessCheck:
    ld.d a0, sp, 0
    ld.hu t0, a0, ART_METHOD_HOTNESS_COUNT_OFFSET  // t0 := hotness
#if (NTERP_HOTNESS_VALUE != 0)
#error Expected 0 for hotness value
#endif
    // If the counter is at zero (hot), handle it in the runtime.
    beqz t0, 3f
    addi.d t0, t0, -1  // increase hotness
    st.h t0, a0, ART_METHOD_HOTNESS_COUNT_OFFSET
1:
    DO_SUSPEND_CHECK continue=2f
2:
    FETCH_INST
    GET_INST_OPCODE t0
    GOTO_OPCODE t0

3:
   CHECK_AND_UPDATE_SHARED_MEMORY_METHOD if_hot=4f, if_not_hot=1b
4:
   move a1, xPC
   move a2, xFP
   bl nterp_hot_method  // args a0, a1, a2
   beqz a0, 2b

   // a0 = OsrData*
   // Drop most of the current nterp frame, but keep the callee-saves.
   // The nterp callee-saves (count and layout) match the OSR frame's callee-saves.
   ld.d sp, xREFS, -8  // caller's interpreted frame pointer
   .cfi_def_cfa CFI_SP, NTERP_SIZE_SAVE_CALLEE_SAVES
   ld.wu t0, a0, OSR_DATA_FRAME_SIZE
   addi.d t0, t0, -NTERP_SIZE_SAVE_CALLEE_SAVES  // t0 := osr frame - callee saves, in bytes
   move s5, sp         // Remember CFA in a callee-save register.
   .cfi_def_cfa_register 28
   sub.d sp, sp, t0    // OSR size guaranteed to be stack aligned (16 bytes).

   addi.d t1, a0, OSR_DATA_MEMORY  // t1 := read start
   add.d t1, t1, t0                // t1 := read end (exclusive)
   move t2, s5                     // t2 := write end (exclusive)
   // t0 >= 8 (OSR places ArtMethod* at bottom of frame), so loop will terminate.
.Lhotspill_osr_copy_loop:
   addi.d t1, t1, -8
   ld.d t3, t1, 0
   addi.d t2, t2, -8
   st.d t3, t2, 0
   bne t2, sp, .Lhotspill_osr_copy_loop

   ld.d s6, a0, OSR_DATA_NATIVE_PC  // s6 := native PC; jump after free
   bl free    // arg a0; release OsrData*
   jr s6      // Jump to the compiled code.

// This is the logical end of ExecuteNterpImpl, where the frame info applies.
.cfi_endproc

NterpToNterpInstance:
%  nterp_to_nterp_instance()
NterpToNterpStringInit:
%  nterp_to_nterp_string_init()
NterpToNterpStatic:
%  nterp_to_nterp_static()
NterpToNterpInstanceRange:
%  nterp_to_nterp_instance_range()
NterpToNterpStringInitRange:
%  nterp_to_nterp_string_init_range()
NterpToNterpStaticRange:
%  nterp_to_nterp_static_range()

NAME_END nterp_helper

// EndExecuteNterpImpl includes the methods after .cfi_endproc, as we want the runtime to see them
// as part of the Nterp PCs. This label marks the end of PCs contained by the OatQuickMethodHeader
// created for the interpreter entry point.
    .type EndExecuteNterpImpl, @function
    .hidden EndExecuteNterpImpl
    .global EndExecuteNterpImpl
EndExecuteNterpImpl:

// Entrypoints into runtime.
NTERP_TRAMPOLINE nterp_allocate_object, NterpAllocateObject
NTERP_TRAMPOLINE nterp_filled_new_array, NterpFilledNewArray
NTERP_TRAMPOLINE nterp_filled_new_array_range, NterpFilledNewArrayRange
NTERP_TRAMPOLINE nterp_get_class, NterpGetClass
NTERP_TRAMPOLINE nterp_get_instance_field_offset, NterpGetInstanceFieldOffset
NTERP_TRAMPOLINE nterp_get_method, NterpGetMethod
NTERP_TRAMPOLINE nterp_get_static_field, NterpGetStaticField
NTERP_TRAMPOLINE nterp_hot_method, NterpHotMethod
NTERP_TRAMPOLINE nterp_load_object, NterpLoadObject

ENTRY nterp_deliver_pending_exception
    DELIVER_PENDING_EXCEPTION
END nterp_deliver_pending_exception

// gen_mterp.py will inline the following definitions
// within [ExecuteNterpImpl, EndExecuteNterpImpl).
%def instruction_start():
    .type artNterpAsmInstructionStart, @function
    .hidden artNterpAsmInstructionStart
    .global artNterpAsmInstructionStart
artNterpAsmInstructionStart = .L_op_nop
    .text

%def instruction_end():
    .type artNterpAsmInstructionEnd, @function
    .hidden artNterpAsmInstructionEnd
    .global artNterpAsmInstructionEnd
artNterpAsmInstructionEnd:
    // artNterpAsmInstructionEnd is used as landing pad for exception handling.
    // xPC (s1) for the exception handler was set just prior to the long jump coming here.
    FETCH_INST
    GET_INST_OPCODE t0
    GOTO_OPCODE t0

%def opcode_pre():
%   pass
%def opcode_name_prefix():
%   return "nterp_"
%def opcode_start():
    NAME_START nterp_${opcode}
%def opcode_end():
    NAME_END nterp_${opcode}
%def opcode_slow_path_start(name):
    NAME_START ${name}
%def opcode_slow_path_end(name):
    NAME_END ${name}
