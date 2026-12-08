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

#include <string>
#include <vector>

#include "gtest/gtest.h"

#include "jni/indirect_reference_table.h"
#include "lock_word.h"
#include "jni/quick/calling_convention.h"
#include "utils/loongarch64/jni_macro_assembler_loongarch64.h"
#include "utils/assembler_test_base.h"

#include "base/macros.h"
#include "base/calloc_arena_pool.h"

namespace art HIDDEN {
namespace loongarch64 {

#define __ assembler_.

class JniMacroAssemblerLoongArch64Test : public AssemblerTestBase {
 public:
  JniMacroAssemblerLoongArch64Test() : pool_(), allocator_(&pool_), assembler_(&allocator_) { }

 protected:
  InstructionSet GetIsa() override { return InstructionSet::kLoongArch64; }

  void DriverStr(const std::string& assembly_text, const std::string& test_name) {
    assembler_.FinalizeCode();
    size_t cs = assembler_.CodeSize();
    std::vector<uint8_t> data(cs);
    MemoryRegion code(&data[0], data.size());
    assembler_.CopyInstructions(code);
    Driver(data, assembly_text, test_name);
  }

  static LoongArch64ManagedRegister AsManaged(XRegister reg) {
    return LoongArch64ManagedRegister::FromXRegister(reg);
  }

  static LoongArch64ManagedRegister AsManaged(FRegister reg) {
    return LoongArch64ManagedRegister::FromFRegister(reg);
  }

  std::string EmitRet() {
    __ RemoveFrame(/*frame_size=*/ 0u,
                   /*callee_save_regs=*/ ArrayRef<const ManagedRegister>(),
                   /*may_suspend=*/ false);
    return "ret\n";
  }

  // Loads and stores of 64-bit fields of the `Thread` object use another instruction if the offset
  // does not fit in 12 bits.
  static std::string ThreadAccess(const std::string& op, const std::string& reg, size_t offset) {
    return op + (offset < 2048u ? ".d $" : "ptr.d $") + reg + ", $s8, " + std::to_string(offset) +
           "\n";
  }

  static const size_t kWordSize = 4u;
  static const size_t kDoubleWordSize = 8u;

  CallocArenaPool pool_;
  ArenaAllocator allocator_;
  LoongArch64JNIMacroAssembler assembler_;
};

TEST_F(JniMacroAssemblerLoongArch64Test, StackFrame) {
  std::string expected;

  std::unique_ptr<JniCallingConvention> jni_conv = JniCallingConvention::Create(
      &allocator_,
      /*is_static=*/ false,
      /*is_synchronized=*/ false,
      /*is_fast_native=*/ false,
      /*is_critical_native=*/ false,
      /*shorty=*/ "V",
      InstructionSet::kLoongArch64);
  size_t frame_size = jni_conv->FrameSize();
  ManagedRegister method_reg = AsManaged(A0);
  ArrayRef<const ManagedRegister> callee_save_regs = jni_conv->CalleeSaveRegisters();

  __ BuildFrame(frame_size, method_reg, callee_save_regs);
  expected += "addi.d $sp, $sp, -160\n"
              "st.d $ra, $sp, 152\n"
              "st.d $s7, $sp, 144\n"
              "st.d $s6, $sp, 136\n"
              "st.d $s5, $sp, 128\n"
              "st.d $s4, $sp, 120\n"
              "st.d $s3, $sp, 112\n"
              "st.d $s2, $sp, 104\n"
              "st.d $s1, $sp, 96\n"
              "st.d $s0, $sp, 88\n"
              "st.d $fp, $sp, 80\n"
              "fst.d $fs7, $sp, 72\n"
              "fst.d $fs6, $sp, 64\n"
              "fst.d $fs5, $sp, 56\n"
              "fst.d $fs4, $sp, 48\n"
              "fst.d $fs3, $sp, 40\n"
              "fst.d $fs2, $sp, 32\n"
              "fst.d $fs1, $sp, 24\n"
              "fst.d $fs0, $sp, 16\n"
              "st.d $a0, $sp, 0\n";

  __ RemoveFrame(frame_size, callee_save_regs, /*may_suspend=*/ false);
  expected += "fld.d $fs0, $sp, 16\n"
              "fld.d $fs1, $sp, 24\n"
              "fld.d $fs2, $sp, 32\n"
              "fld.d $fs3, $sp, 40\n"
              "fld.d $fs4, $sp, 48\n"
              "fld.d $fs5, $sp, 56\n"
              "fld.d $fs6, $sp, 64\n"
              "fld.d $fs7, $sp, 72\n"
              "ld.d $fp, $sp, 80\n"
              "ld.d $s0, $sp, 88\n"
              "ld.d $s1, $sp, 96\n"
              "ld.d $s2, $sp, 104\n"
              "ld.d $s3, $sp, 112\n"
              "ld.d $s4, $sp, 120\n"
              "ld.d $s5, $sp, 128\n"
              "ld.d $s6, $sp, 136\n"
              "ld.d $s7, $sp, 144\n"
              "ld.d $ra, $sp, 152\n"
              "addi.d $sp, $sp, 160\n"
              "ret\n";

  DriverStr(expected, "StackFrame");
}

TEST_F(JniMacroAssemblerLoongArch64Test, ChangeFrameSize) {
  std::string expected;

  __ IncreaseFrameSize(128);
  expected += "addi.d $sp, $sp, -128\n";
  __ DecreaseFrameSize(128);
  expected += "addi.d $sp, $sp, 128\n";

  __ IncreaseFrameSize(0);  // No-op
  __ DecreaseFrameSize(0);  // No-op

  __ IncreaseFrameSize(2048);
  expected += "addi.d $sp, $sp, -2048\n";
  __ DecreaseFrameSize(2048);
  expected += "addi.d $t8, $sp, 2047\n"
              "addi.d $sp, $t8, 1\n";

  __ IncreaseFrameSize(4096);
  expected += "addi.d $t8, $sp, -2048\n"
              "addi.d $sp, $t8, -2048\n";
  __ DecreaseFrameSize(4096);
  expected += "lu12i.w $t8, 1\n"
              "add.d $sp, $sp, $t8\n";

  __ IncreaseFrameSize(6 * KB);
  expected += "lu12i.w $t8, -2\n"
              "ori $t8, $t8, 0x800\n"
              "add.d $sp, $sp, $t8\n";
  __ DecreaseFrameSize(6 * KB);
  expected += "lu12i.w $t8, 1\n"
              "ori $t8, $t8, 0x800\n"
              "add.d $sp, $sp, $t8\n";

  __ IncreaseFrameSize(64 * KB);
  expected += "addu16i.d $sp, $sp, -1\n";
  __ DecreaseFrameSize(64 * KB + 16);
  expected += "addu16i.d $t8, $sp, 1\n"
              "addi.d $sp, $t8, 16\n";

  DriverStr(expected, "ChangeFrameSize");
}

TEST_F(JniMacroAssemblerLoongArch64Test, Store) {
  std::string expected;

  __ Store(FrameOffset(0), AsManaged(A0), kWordSize);
  expected += "st.w $a0, $sp, 0\n";
  __ Store(FrameOffset(2048), AsManaged(S0), kDoubleWordSize);
  expected += "stptr.d $s0, $sp, 2048\n";

  __ Store(AsManaged(A1), MemberOffset(256), AsManaged(S2), kDoubleWordSize);
  expected += "st.d $s2, $a1, 256\n";
  __ Store(AsManaged(S3), MemberOffset(32 * KB), AsManaged(T1), kWordSize);
  expected += "lu12i.w $t8, 8\n"
              "add.d $t8, $t8, $s3\n"
              "st.w $t1, $t8, 0\n";

  __ Store(AsManaged(A3), MemberOffset(384), AsManaged(FA5), kDoubleWordSize);
  expected += "fst.d $fa5, $a3, 384\n";
  __ Store(AsManaged(S4), MemberOffset(4 * KB + 16), AsManaged(FT10), kWordSize);
  expected += "lu12i.w $t8, 1\n"
              "add.d $t8, $t8, $s4\n"
              "fst.s $ft10, $t8, 16\n";

  __ StoreRawPtr(FrameOffset(128), AsManaged(A7));
  expected += "st.d $a7, $sp, 128\n";
  __ StoreRawPtr(FrameOffset(6 * KB), AsManaged(S7));
  expected += "stptr.d $s7, $sp, 6144\n";

  __ StoreStackPointerToThread(ThreadOffset64(512), /*tag_sp=*/ false);
  expected += "st.d $sp, $s8, 512\n";
  __ StoreStackPointerToThread(ThreadOffset64(3 * KB), /*tag_sp=*/ true);
  expected += "ori $t8, $sp, 0x2\n"
              "stptr.d $t8, $s8, 3072\n";

  DriverStr(expected, "Store");
}

TEST_F(JniMacroAssemblerLoongArch64Test, Load) {
  std::string expected;

  __ Load(AsManaged(A0), FrameOffset(0), kWordSize);
  expected += "ld.w $a0, $sp, 0\n";
  __ Load(AsManaged(S0), FrameOffset(2048), kDoubleWordSize);
  expected += "ldptr.d $s0, $sp, 2048\n";

  __ Load(AsManaged(S2), AsManaged(A1), MemberOffset(256), kDoubleWordSize);
  expected += "ld.d $s2, $a1, 256\n";
  __ Load(AsManaged(T1), AsManaged(S3), MemberOffset(32 * KB), kWordSize);
  expected += "lu12i.w $t8, 8\n"
              "add.d $t8, $t8, $s3\n"
              "ld.w $t1, $t8, 0\n";

  __ Load(AsManaged(FA5), AsManaged(A3), MemberOffset(384), kDoubleWordSize);
  expected += "fld.d $fa5, $a3, 384\n";
  __ Load(AsManaged(FT10), AsManaged(S4), MemberOffset(4 * KB + 16), kWordSize);
  expected += "lu12i.w $t8, 1\n"
              "add.d $t8, $t8, $s4\n"
              "fld.s $ft10, $t8, 16\n";

  __ LoadRawPtrFromThread(AsManaged(A7), ThreadOffset64(512));
  expected += "ld.d $a7, $s8, 512\n";
  __ LoadRawPtrFromThread(AsManaged(S7), ThreadOffset64(3 * KB));
  expected += "ldptr.d $s7, $s8, 3072\n";

  __ LoadGcRootWithoutReadBarrier(AsManaged(T0), AsManaged(A0), MemberOffset(0));
  expected += "ld.wu $t0, $a0, 0\n";
  __ LoadGcRootWithoutReadBarrier(AsManaged(T1), AsManaged(S2), MemberOffset(0x800));
  expected += "addi.d $t8, $s2, 2047\n"
              "ld.wu $t1, $t8, 1\n";

  __ LoadStackReference(AsManaged(T0), FrameOffset(0));
  expected += "ld.wu $t0, $sp, 0\n";
  __ LoadStackReference(AsManaged(T1), FrameOffset(0x800));
  expected += "addi.d $t8, $sp, 2047\n"
              "ld.wu $t1, $t8, 1\n";

  DriverStr(expected, "Load");
}

TEST_F(JniMacroAssemblerLoongArch64Test, CreateJObject) {
  std::string expected;

  __ CreateJObject(AsManaged(A0), FrameOffset(8), AsManaged(A0), /*null_allowed=*/ true);
  expected += "beqz $a0, 1f\n"
              "addi.d $a0, $sp, 8\n"
              "1:\n";
  __ CreateJObject(AsManaged(A1), FrameOffset(12), AsManaged(A1), /*null_allowed=*/ false);
  expected += "addi.d $a1, $sp, 12\n";
  __ CreateJObject(AsManaged(A2), FrameOffset(16), AsManaged(A3), /*null_allowed=*/ true);
  expected += "move $a2, $zero\n"
              "beqz $a3, 2f\n"
              "addi.d $a2, $sp, 16\n"
              "2:\n";
  __ CreateJObject(AsManaged(A4), FrameOffset(2048), AsManaged(A5), /*null_allowed=*/ false);
  expected += "addi.d $t8, $sp, 2047\n"
              "addi.d $a4, $t8, 1\n";

  DriverStr(expected, "CreateJObject");
}

TEST_F(JniMacroAssemblerLoongArch64Test, MoveArguments) {
  std::string expected;

  static constexpr FrameOffset kInvalidReferenceOffset =
      JNIMacroAssembler<kLoongArch64PointerSize>::kInvalidReferenceOffset;
  static constexpr size_t kNativePointerSize = static_cast<size_t>(kLoongArch64PointerSize);
  static constexpr size_t kFloatSize = 4u;
  static constexpr size_t kGprSize = 8u;  // Used for integral args and `double`.

  // Normal or \FastNative static with parameters "LIJIJILJI".
  // Note: This shall not spill references to the stack. The JNI compiler spills
  // references in an separate initial pass before moving arguments and creating `jobject`s.
  ArgumentLocation move_dests1[] = {
      ArgumentLocation(AsManaged(A1), kNativePointerSize),  // `jclass`
      ArgumentLocation(AsManaged(A2), kNativePointerSize),
      ArgumentLocation(AsManaged(A3), kGprSize),
      ArgumentLocation(AsManaged(A4), kGprSize),
      ArgumentLocation(AsManaged(A5), kGprSize),
      ArgumentLocation(AsManaged(A6), kGprSize),
      ArgumentLocation(AsManaged(A7), kGprSize),
      ArgumentLocation(FrameOffset(0), kNativePointerSize),
      ArgumentLocation(FrameOffset(8), kGprSize),
      ArgumentLocation(FrameOffset(16), kGprSize),
  };
  ArgumentLocation move_srcs1[] = {
      ArgumentLocation(AsManaged(A0), kNativePointerSize),  // `jclass`
      ArgumentLocation(AsManaged(A1), kVRegSize),
      ArgumentLocation(AsManaged(A2), kVRegSize),
      ArgumentLocation(AsManaged(A3), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A4), kVRegSize),
      ArgumentLocation(AsManaged(A5), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A6), kVRegSize),
      ArgumentLocation(AsManaged(A7), kVRegSize),
      ArgumentLocation(FrameOffset(76), 2 * kVRegSize),
      ArgumentLocation(FrameOffset(84), kVRegSize),
  };
  FrameOffset move_refs1[] {
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(40),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(72),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
  };
  __ MoveArguments(ArrayRef<ArgumentLocation>(move_dests1),
                   ArrayRef<ArgumentLocation>(move_srcs1),
                   ArrayRef<FrameOffset>(move_refs1));
  expected += "beqz $a7, 1f\n"
              "addi.d $a7, $sp, 72\n"
              "1:\n"
              "st.d $a7, $sp, 0\n"
              "ld.d $t8, $sp, 76\n"
              "st.d $t8, $sp, 8\n"
              "ld.w $t8, $sp, 84\n"
              "st.d $t8, $sp, 16\n"
              "move $a7, $a6\n"
              "move $a6, $a5\n"
              "move $a5, $a4\n"
              "move $a4, $a3\n"
              "move $a3, $a2\n"
              "move $a2, $zero\n"
              "beqz $a1, 2f\n"
              "addi.d $a2, $sp, 40\n"
              "2:\n"
              "move $a1, $a0\n";

  // Normal or \FastNative static with parameters "LIJIJILJI" - spill references.
  ArgumentLocation move_dests1_spill_refs[] = {
      ArgumentLocation(FrameOffset(40), kVRegSize),
      ArgumentLocation(FrameOffset(72), kVRegSize),
  };
  ArgumentLocation move_srcs1_spill_refs[] = {
      ArgumentLocation(AsManaged(A1), kVRegSize),
      ArgumentLocation(AsManaged(A7), kVRegSize),
  };
  FrameOffset move_refs1_spill_refs[] {
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
  };
  __ MoveArguments(ArrayRef<ArgumentLocation>(move_dests1_spill_refs),
                   ArrayRef<ArgumentLocation>(move_srcs1_spill_refs),
                   ArrayRef<FrameOffset>(move_refs1_spill_refs));
  expected += "st.w $a1, $sp, 40\n"
              "st.w $a7, $sp, 72\n";

  // Normal or \FastNative with parameters "LLIJIJIJLI" (first is `this`).
  // Note: This shall not spill references to the stack. The JNI compiler spills
  // references in an separate initial pass before moving arguments and creating `jobject`s.
  ArgumentLocation move_dests2[] = {
      ArgumentLocation(AsManaged(A1), kNativePointerSize),
      ArgumentLocation(AsManaged(A2), kNativePointerSize),
      ArgumentLocation(AsManaged(A3), kGprSize),
      ArgumentLocation(AsManaged(A4), kGprSize),
      ArgumentLocation(AsManaged(A5), kGprSize),
      ArgumentLocation(AsManaged(A6), kGprSize),
      ArgumentLocation(AsManaged(A7), kGprSize),
      ArgumentLocation(FrameOffset(0), kGprSize),
      ArgumentLocation(FrameOffset(8), kNativePointerSize),
      ArgumentLocation(FrameOffset(16), kGprSize),
  };
  ArgumentLocation move_srcs2[] = {
      ArgumentLocation(AsManaged(A1), kVRegSize),
      ArgumentLocation(AsManaged(A2), kVRegSize),
      ArgumentLocation(AsManaged(A3), kVRegSize),
      ArgumentLocation(AsManaged(A4), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A5), kVRegSize),
      ArgumentLocation(AsManaged(A6), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A7), kVRegSize),
      ArgumentLocation(FrameOffset(76), 2 * kVRegSize),
      ArgumentLocation(FrameOffset(84), kVRegSize),
      ArgumentLocation(FrameOffset(88), kVRegSize),
  };
  FrameOffset move_refs2[] {
      FrameOffset(40),
      FrameOffset(44),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(84),
      FrameOffset(kInvalidReferenceOffset),
  };
  __ MoveArguments(ArrayRef<ArgumentLocation>(move_dests2),
                   ArrayRef<ArgumentLocation>(move_srcs2),
                   ArrayRef<FrameOffset>(move_refs2));
  // Args in A1-A7 do not move but references are converted to `jobject`.
  expected += "addi.d $a1, $sp, 40\n"
              "beqz $a2, 1f\n"
              "addi.d $a2, $sp, 44\n"
              "1:\n"
              "ld.d $t8, $sp, 76\n"
              "st.d $t8, $sp, 0\n"
              "ld.wu $t8, $sp, 84\n"
              "beqz $t8, 2f\n"
              "addi.d $t8, $sp, 84\n"
              "2:\n"
              "st.d $t8, $sp, 8\n"
              "ld.w $t8, $sp, 88\n"
              "st.d $t8, $sp, 16\n";

  // Normal or \FastNative static with parameters "FDFDFDFDFDIJIJIJL".
  ArgumentLocation move_dests3[] = {
      ArgumentLocation(AsManaged(A1), kNativePointerSize),  // `jclass`
      ArgumentLocation(AsManaged(FA0), kFloatSize),
      ArgumentLocation(AsManaged(FA1), kGprSize),
      ArgumentLocation(AsManaged(FA2), kFloatSize),
      ArgumentLocation(AsManaged(FA3), kGprSize),
      ArgumentLocation(AsManaged(FA4), kFloatSize),
      ArgumentLocation(AsManaged(FA5), kGprSize),
      ArgumentLocation(AsManaged(FA6), kFloatSize),
      ArgumentLocation(AsManaged(FA7), kGprSize),
      ArgumentLocation(AsManaged(A2), kFloatSize),
      ArgumentLocation(AsManaged(A3), kGprSize),
      ArgumentLocation(AsManaged(A4), kGprSize),
      ArgumentLocation(AsManaged(A5), kGprSize),
      ArgumentLocation(AsManaged(A6), kGprSize),
      ArgumentLocation(AsManaged(A7), kGprSize),
      ArgumentLocation(FrameOffset(0), kGprSize),
      ArgumentLocation(FrameOffset(8), kGprSize),
      ArgumentLocation(FrameOffset(16), kNativePointerSize),
  };
  ArgumentLocation move_srcs3[] = {
      ArgumentLocation(AsManaged(A0), kNativePointerSize),  // `jclass`
      ArgumentLocation(AsManaged(FA0), kVRegSize),
      ArgumentLocation(AsManaged(FA1), 2 * kVRegSize),
      ArgumentLocation(AsManaged(FA2), kVRegSize),
      ArgumentLocation(AsManaged(FA3), 2 * kVRegSize),
      ArgumentLocation(AsManaged(FA4), kVRegSize),
      ArgumentLocation(AsManaged(FA5), 2 * kVRegSize),
      ArgumentLocation(AsManaged(FA6), kVRegSize),
      ArgumentLocation(AsManaged(FA7), 2 * kVRegSize),
      ArgumentLocation(FrameOffset(88), kVRegSize),
      ArgumentLocation(FrameOffset(92), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A1), kVRegSize),
      ArgumentLocation(AsManaged(A2), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A3), kVRegSize),
      ArgumentLocation(AsManaged(A4), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A5), kVRegSize),
      ArgumentLocation(AsManaged(A6), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A7), kVRegSize),
  };
  FrameOffset move_refs3[] {
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(88),
  };
  __ MoveArguments(ArrayRef<ArgumentLocation>(move_dests3),
                   ArrayRef<ArgumentLocation>(move_srcs3),
                   ArrayRef<FrameOffset>(move_refs3));
  // FP args in FA0-FA7 do not move.
  expected += "st.d $a5, $sp, 0\n"
              "st.d $a6, $sp, 8\n"
              "beqz $a7, 1f\n"
              "addi.d $a7, $sp, 88\n"
              "1:\n"
              "st.d $a7, $sp, 16\n"
              "move $a5, $a2\n"
              "move $a6, $a3\n"
              "move $a7, $a4\n"
              "ld.w $a2, $sp, 88\n"
              "ld.d $a3, $sp, 92\n"
              "move $a4, $a1\n"
              "move $a1, $a0\n";

  // \CriticalNative with parameters "DFDFDFDFIDJIJFDIIJ".
  ArgumentLocation move_dests4[] = {
      ArgumentLocation(AsManaged(FA0), kGprSize),
      ArgumentLocation(AsManaged(FA1), kFloatSize),
      ArgumentLocation(AsManaged(FA2), kGprSize),
      ArgumentLocation(AsManaged(FA3), kFloatSize),
      ArgumentLocation(AsManaged(FA4), kGprSize),
      ArgumentLocation(AsManaged(FA5), kFloatSize),
      ArgumentLocation(AsManaged(FA6), kGprSize),
      ArgumentLocation(AsManaged(FA7), kFloatSize),
      ArgumentLocation(AsManaged(A0), kGprSize),
      ArgumentLocation(AsManaged(A1), kGprSize),
      ArgumentLocation(AsManaged(A2), kGprSize),
      ArgumentLocation(AsManaged(A3), kGprSize),
      ArgumentLocation(AsManaged(A4), kGprSize),
      ArgumentLocation(AsManaged(A5), kFloatSize),
      ArgumentLocation(AsManaged(A6), kGprSize),
      ArgumentLocation(AsManaged(A7), kGprSize),
      ArgumentLocation(FrameOffset(0), kGprSize),
      ArgumentLocation(FrameOffset(8), kGprSize),
  };
  ArgumentLocation move_srcs4[] = {
      ArgumentLocation(AsManaged(FA0), 2 * kVRegSize),
      ArgumentLocation(AsManaged(FA1), kVRegSize),
      ArgumentLocation(AsManaged(FA2), 2 * kVRegSize),
      ArgumentLocation(AsManaged(FA3), kVRegSize),
      ArgumentLocation(AsManaged(FA4), 2 * kVRegSize),
      ArgumentLocation(AsManaged(FA5), kVRegSize),
      ArgumentLocation(AsManaged(FA6), 2 * kVRegSize),
      ArgumentLocation(AsManaged(FA7), kVRegSize),
      ArgumentLocation(AsManaged(A1), kVRegSize),
      ArgumentLocation(FrameOffset(92), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A2), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A3), kVRegSize),
      ArgumentLocation(AsManaged(A4), 2 * kVRegSize),
      ArgumentLocation(FrameOffset(112), kVRegSize),
      ArgumentLocation(FrameOffset(116), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A5), kVRegSize),
      ArgumentLocation(AsManaged(A6), kVRegSize),
      ArgumentLocation(AsManaged(A7), 2 * kVRegSize),
  };
  FrameOffset move_refs4[] {
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
  };
  __ MoveArguments(ArrayRef<ArgumentLocation>(move_dests4),
                   ArrayRef<ArgumentLocation>(move_srcs4),
                   ArrayRef<FrameOffset>(move_refs4));
  // FP args in FA0-FA7 and integral args in A2-A4 do not move.
  expected += "st.d $a6, $sp, 0\n"
              "st.d $a7, $sp, 8\n"
              "move $a0, $a1\n"
              "ld.d $a1, $sp, 92\n"
              "ld.d $a6, $sp, 116\n"
              "move $a7, $a5\n"
              "ld.w $a5, $sp, 112\n";

  // \CriticalNative with parameters "JIJIJIJIJI".
  ArgumentLocation move_dests5[] = {
      ArgumentLocation(AsManaged(A0), kGprSize),
      ArgumentLocation(AsManaged(A1), kGprSize),
      ArgumentLocation(AsManaged(A2), kGprSize),
      ArgumentLocation(AsManaged(A3), kGprSize),
      ArgumentLocation(AsManaged(A4), kGprSize),
      ArgumentLocation(AsManaged(A5), kGprSize),
      ArgumentLocation(AsManaged(A6), kGprSize),
      ArgumentLocation(AsManaged(A7), kGprSize),
      ArgumentLocation(FrameOffset(0), kGprSize),
      ArgumentLocation(FrameOffset(8), kGprSize),
  };
  ArgumentLocation move_srcs5[] = {
      ArgumentLocation(AsManaged(A1), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A2), kVRegSize),
      ArgumentLocation(AsManaged(A3), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A4), kVRegSize),
      ArgumentLocation(AsManaged(A5), 2 * kVRegSize),
      ArgumentLocation(AsManaged(A6), kVRegSize),
      ArgumentLocation(AsManaged(A7), 2 * kVRegSize),
      ArgumentLocation(FrameOffset(84), kVRegSize),
      ArgumentLocation(FrameOffset(88), 2 * kVRegSize),
      ArgumentLocation(FrameOffset(96), kVRegSize),
  };
  FrameOffset move_refs5[] {
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
      FrameOffset(kInvalidReferenceOffset),
  };
  __ MoveArguments(ArrayRef<ArgumentLocation>(move_dests5),
                   ArrayRef<ArgumentLocation>(move_srcs5),
                   ArrayRef<FrameOffset>(move_refs5));
  expected += "ld.d $t8, $sp, 88\n"
              "st.d $t8, $sp, 0\n"
              "ld.w $t8, $sp, 96\n"
              "st.d $t8, $sp, 8\n"
              "move $a0, $a1\n"
              "move $a1, $a2\n"
              "move $a2, $a3\n"
              "move $a3, $a4\n"
              "move $a4, $a5\n"
              "move $a5, $a6\n"
              "move $a6, $a7\n"
              "ld.w $a7, $sp, 84\n";

  DriverStr(expected, "MoveArguments");
}

TEST_F(JniMacroAssemblerLoongArch64Test, Move) {
  std::string expected;

  __ Move(AsManaged(A0), AsManaged(A1), kWordSize);
  expected += "move $a0, $a1\n";
  __ Move(AsManaged(A2), AsManaged(A3), kDoubleWordSize);
  expected += "move $a2, $a3\n";

  __ Move(AsManaged(A4), AsManaged(A4), kWordSize);  // No-op.
  __ Move(AsManaged(A5), AsManaged(A5), kDoubleWordSize);  // No-op.

  __ Move(AsManaged(A6), 0x12345678u);
  expected += "lu12i.w $a6, 0x12345\n"
              "ori $a6, $a6, 0x678\n";

  DriverStr(expected, "Move");
}

TEST_F(JniMacroAssemblerLoongArch64Test, GetCurrentThread) {
  std::string expected;

  __ GetCurrentThread(AsManaged(A0));
  expected += "move $a0, $s8\n";

  __ GetCurrentThread(FrameOffset(256));
  expected += "st.d $s8, $sp, 256\n";
  __ GetCurrentThread(FrameOffset(3 * KB));
  expected += "stptr.d $s8, $sp, 3072\n";

  DriverStr(expected, "GetCurrentThread");
}

TEST_F(JniMacroAssemblerLoongArch64Test, DecodeJNITransitionOrLocalJObject) {
  std::string expected;

  constexpr uint32_t kGlobalOrWeakGlobalMask = IndirectReferenceTable::GetGlobalOrWeakGlobalMask();
  static_assert(IndirectReferenceTable::GetIndirectRefKindMask() == 3u);

  std::unique_ptr<JNIMacroLabel> slow_path = __ CreateLabel();
  std::unique_ptr<JNIMacroLabel> resume = __ CreateLabel();

  __ DecodeJNITransitionOrLocalJObject(AsManaged(A0), slow_path.get(), resume.get());
  expected += "beqz $a0, 1f\n"
              "andi $t8, $a0, " + std::to_string(kGlobalOrWeakGlobalMask) + "\n"
              "bnez $t8, 2f\n"
              "bstrins.d $a0, $zero, 1, 0\n"
              "ld.wu $a0, $a0, 0\n";

  __ Bind(resume.get());
  expected += "1:\n";

  expected += EmitRet();

  __ Bind(slow_path.get());
  expected += "2:\n";

  __ Jump(resume.get());
  expected += "b 1b\n";

  DriverStr(expected, "DecodeJNITransitionOrLocalJObject");
}

TEST_F(JniMacroAssemblerLoongArch64Test, JumpCodePointer) {
  std::string expected;

  __ Jump(AsManaged(A0), Offset(24));
  expected += "ld.d $t8, $a0, 24\n"
              "jr $t8\n";

  __ Jump(AsManaged(S2), Offset(2048));
  expected += "ldptr.d $t8, $s2, 2048\n"
              "jr $t8\n";

  DriverStr(expected, "JumpCodePointer");
}

TEST_F(JniMacroAssemblerLoongArch64Test, Call) {
  std::string expected;

  __ Call(AsManaged(A0), Offset(32));
  expected += "ld.d $ra, $a0, 32\n"
              "jirl $ra, $ra, 0\n";

  __ Call(AsManaged(S2), Offset(2048));
  expected += "ldptr.d $ra, $s2, 2048\n"
              "jirl $ra, $ra, 0\n";

  __ CallFromThread(ThreadOffset64(256));
  expected += "ld.d $ra, $s8, 256\n"
              "jirl $ra, $ra, 0\n";

  __ CallFromThread(ThreadOffset64(3 * KB));
  expected += "ldptr.d $ra, $s8, 3072\n"
              "jirl $ra, $ra, 0\n";

  DriverStr(expected, "Call");
}

TEST_F(JniMacroAssemblerLoongArch64Test, Transitions) {
  std::string expected;

  constexpr uint32_t kNativeStateValue = Thread::StoredThreadStateValue(ThreadState::kNative);
  constexpr uint32_t kRunnableStateValue = Thread::StoredThreadStateValue(ThreadState::kRunnable);
  static_assert(kRunnableStateValue == 0u);
  constexpr ThreadOffset64 thread_flags_offset =
      Thread::ThreadFlagsOffset<kLoongArch64PointerSize>();
  static_assert(thread_flags_offset.SizeValue() == 0u);
  constexpr size_t thread_held_mutex_mutator_lock_offset =
      Thread::HeldMutexOffset<kLoongArch64PointerSize>(kMutatorLock).SizeValue();
  constexpr size_t thread_mutator_lock_offset =
      Thread::MutatorLockOffset<kLoongArch64PointerSize>().SizeValue();

  std::unique_ptr<JNIMacroLabel> slow_path = __ CreateLabel();
  std::unique_ptr<JNIMacroLabel> resume = __ CreateLabel();

  const ManagedRegister raw_scratch_regs[] = { AsManaged(T0), AsManaged(T1) };
  const ArrayRef<const ManagedRegister> scratch_regs(raw_scratch_regs);

  __ TryToTransitionFromRunnableToNative(slow_path.get(), scratch_regs);
  expected += "1:\n"
              "ll.w $t0, $s8, 0\n"
              "bnez $t0, 4f\n"
              "li.w $t1, " + std::to_string(kNativeStateValue) + "\n"
              "sc.w $t1, $s8, 0\n"
              "beqz $t1, 1b\n" +
              ThreadAccess("st", "zero", thread_held_mutex_mutator_lock_offset);

  __ TryToTransitionFromNativeToRunnable(slow_path.get(), scratch_regs, AsManaged(A0));
  expected += "li.w $t1, " + std::to_string(kNativeStateValue) + "\n"
              "2:\n"
              "ll.w $t0, $s8, 0\n"
              "bne $t0, $t1, 4f\n"
              "move $t0, $zero\n"
              "sc.w $t0, $s8, 0\n"
              "beqz $t0, 2b\n" +
              ThreadAccess("ld", "t0", thread_mutator_lock_offset) +
              ThreadAccess("st", "t0", thread_held_mutex_mutator_lock_offset);

  __ Bind(resume.get());
  expected += "3:\n";

  expected += EmitRet();

  __ Bind(slow_path.get());
  expected += "4:\n";

  __ Jump(resume.get());
  expected += "b 3b\n";

  DriverStr(expected, "Transitions");
}

TEST_F(JniMacroAssemblerLoongArch64Test, SuspendCheck) {
  std::string expected;

  static_assert(Thread::ThreadFlagsOffset<kLoongArch64PointerSize>().SizeValue() == 0u);

  std::unique_ptr<JNIMacroLabel> slow_path = __ CreateLabel();
  std::unique_ptr<JNIMacroLabel> resume = __ CreateLabel();

  __ SuspendCheck(slow_path.get());
  expected += "ld.w $t8, $s8, 0\n"
              "andi $t8, $t8, " + std::to_string(Thread::SuspendOrCheckpointRequestFlags()) + "\n"
              "bnez $t8, 2f\n";

  __ Bind(resume.get());
  expected += "1:\n";

  expected += EmitRet();

  __ Bind(slow_path.get());
  expected += "2:\n";

  __ Jump(resume.get());
  expected += "b 1b\n";

  DriverStr(expected, "SuspendCheck");
}

TEST_F(JniMacroAssemblerLoongArch64Test, Exception) {
  std::string expected;

  size_t exception_offset = Thread::ExceptionOffset<kLoongArch64PointerSize>().SizeValue();
  size_t deliver_offset =
      QUICK_ENTRYPOINT_OFFSET(kLoongArch64PointerSize, pDeliverException).SizeValue();

  std::unique_ptr<JNIMacroLabel> slow_path = __ CreateLabel();

  __ ExceptionPoll(slow_path.get());
  expected += ThreadAccess("ld", "t8", exception_offset) +
              "bnez $t8, 1f\n";

  expected += EmitRet();

  __ Bind(slow_path.get());
  expected += "1:\n";

  __ DeliverPendingException();
  expected += ThreadAccess("ld", "a0", exception_offset) +
              ThreadAccess("ld", "ra", deliver_offset) +
              "jirl $ra, $ra, 0\n"
              "amswap.w $zero, $ra, $zero\n";

  DriverStr(expected, "Exception");
}

TEST_F(JniMacroAssemblerLoongArch64Test, JumpLabel) {
  std::string expected;

  std::unique_ptr<JNIMacroLabel> target = __ CreateLabel();
  std::unique_ptr<JNIMacroLabel> back = __ CreateLabel();

  __ Jump(target.get());
  expected += "b 2f\n";

  __ Bind(back.get());
  expected += "1:\n";

  __ Move(AsManaged(A0), AsManaged(A1), static_cast<size_t>(kLoongArch64PointerSize));
  expected += "move $a0, $a1\n";

  __ Bind(target.get());
  expected += "2:\n";

  __ Jump(back.get());
  expected += "b 1b\n";

  DriverStr(expected, "JumpLabel");
}

TEST_F(JniMacroAssemblerLoongArch64Test, ReadBarrier) {
  std::string expected;

  size_t is_gc_marking_offset = Thread::IsGcMarkingOffset<kLoongArch64PointerSize>().SizeValue();
  size_t monitor_offset = mirror::Object::MonitorOffset().SizeValue();
  std::string mark_bit = std::to_string(LockWord::kMarkBitStateShift);

  std::unique_ptr<JNIMacroLabel> slow_path = __ CreateLabel();
  std::unique_ptr<JNIMacroLabel> resume = __ CreateLabel();

  __ TestGcMarking(slow_path.get(), JNIMacroUnaryCondition::kNotZero);
  expected += "ld.w $t8, $s8, " + std::to_string(is_gc_marking_offset) + "\n"
              "bnez $t8, 2f\n";

  __ TestGcMarking(slow_path.get(), JNIMacroUnaryCondition::kZero);
  expected += "ld.w $t8, $s8, " + std::to_string(is_gc_marking_offset) + "\n"
              "beqz $t8, 2f\n";

  __ Bind(resume.get());
  expected += "1:\n";

  expected += EmitRet();

  __ Bind(slow_path.get());
  expected += "2:\n";

  __ TestMarkBit(AsManaged(A0), resume.get(), JNIMacroUnaryCondition::kNotZero);
  expected += "ld.w $t8, $a0, " + std::to_string(monitor_offset) + "\n"
              "bstrpick.w $t8, $t8, " + mark_bit + ", " + mark_bit + "\n"
              "bnez $t8, 1b\n";

  __ TestMarkBit(AsManaged(T0), resume.get(), JNIMacroUnaryCondition::kZero);
  expected += "ld.w $t8, $t0, " + std::to_string(monitor_offset) + "\n"
              "bstrpick.w $t8, $t8, " + mark_bit + ", " + mark_bit + "\n"
              "beqz $t8, 1b\n";

  DriverStr(expected, "ReadBarrier");
}

TEST_F(JniMacroAssemblerLoongArch64Test, TestByteAndJumpIfNotZero) {
  // Note: The `TestByteAndJumpIfNotZero()` takes the address as a `uintptr_t`.
  // Use 32-bit addresses, so that we can include this test in 32-bit host tests.

  std::string expected;

  std::unique_ptr<JNIMacroLabel> slow_path = __ CreateLabel();
  std::unique_ptr<JNIMacroLabel> resume = __ CreateLabel();

  __ TestByteAndJumpIfNotZero(0x12345678u, slow_path.get());
  expected += "lu12i.w $t8, 0x12345\n"
              "ld.b $t8, $t8, 0x678\n"
              "bnez $t8, 2f\n";

  __ TestByteAndJumpIfNotZero(0x87654321u, slow_path.get());
  expected += "lu12i.w $t8, 0x87654-0x100000\n"
              "lu32i.d $t8, 0\n"
              "ld.b $t8, $t8, 0x321\n"
              "bnez $t8, 2f\n";

  __ Bind(resume.get());
  expected += "1:\n";

  expected += EmitRet();

  __ Bind(slow_path.get());
  expected += "2:\n";

  __ TestByteAndJumpIfNotZero(0x456789abu, resume.get());
  expected += "lu12i.w $t8, 0x45678+1\n"
              "ld.b $t8, $t8, 0x9ab-0x1000\n"
              "bnez $t8, 1b\n";

  DriverStr(expected, "TestByteAndJumpIfNotZero");
}

#undef __

}  // namespace loongarch64
}  // namespace art
