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

#include "assembler_loongarch64.h"

#include <array>
#include <random>
#include <sstream>
#include <type_traits>

#include "base/bit_utils.h"
#include "disassembler.h"
#include "utils/assembler_test.h"

#define __ GetAssembler()->

namespace art HIDDEN {
namespace loongarch64 {

// An operand value that converts to the type of any parameter of the instruction functions.
struct AnyOperand {
  int64_t value;

  operator XRegister() const { return static_cast<XRegister>(value); }
  operator FRegister() const { return static_cast<FRegister>(value); }
  operator FccRegister() const { return static_cast<FccRegister>(value); }
  operator int32_t() const { return dchecked_integral_cast<int32_t>(value); }
  operator uint32_t() const { return dchecked_integral_cast<uint32_t>(value); }
};

// An operand of an instruction format: the prefix in assembly and the values to test.
struct OperandKind {
  std::string prefix;
  std::vector<int64_t> values;

  std::string ToString(int64_t value) const {
    std::ostringstream oss;
    if (prefix == "x") {
      oss << "$" << static_cast<XRegister>(value);
    } else if (prefix == "f") {
      oss << "$" << static_cast<FRegister>(value);
    } else {
      oss << prefix << value;
    }
    return oss.str();
  }
};

class AssemblerLoongArch64Test : public AssemblerTest<LoongArch64Assembler,
                                                      LoongArch64Label,
                                                      XRegister,
                                                      FRegister,
                                                      int32_t> {
 public:
  using Base =
      AssemblerTest<LoongArch64Assembler, LoongArch64Label, XRegister, FRegister, int32_t>;

 protected:
  static constexpr size_t kCondBranchRange = 128 * KB;
  static constexpr size_t kCondZBranchRange = 4 * MB;
  static constexpr size_t kPcaddiRange = 2 * MB;
  static constexpr uint32_t kNop = 0x03400000u;

  InstructionSet GetIsa() override { return InstructionSet::kLoongArch64; }

  std::vector<LoongArch64Label> GetAddresses() override {
    UNIMPLEMENTED(FATAL) << "Feature not implemented yet";
    UNREACHABLE();
  }

  ArrayRef<const XRegister> GetRegisters() override {
    UNIMPLEMENTED(FATAL) << "Feature not implemented yet";
    UNREACHABLE();
  }

  int32_t CreateImmediate(int64_t imm_value) override {
    return dchecked_integral_cast<int32_t>(imm_value);
  }

  static std::vector<int64_t> Range(int64_t begin, int64_t end) {
    std::vector<int64_t> result;
    for (int64_t i = begin; i != end; ++i) {
      result.push_back(i);
    }
    return result;
  }

  // Parse the name of an instruction format, see `LOONGARCH64_INSTRUCTION_LIST`.
  std::vector<OperandKind> ParseFormat(const std::string& mnemonic, const std::string& format) {
    std::vector<OperandKind> result;
    size_t pos = 0u;
    while (pos != format.size()) {
      char c = format[pos];
      ++pos;
      if (c == 'D' || c == 'J' || c == 'K') {
        result.push_back({"x", Range(0, 32)});
      } else if (c == 'F') {
        ++pos;
        result.push_back({"f", Range(0, 32)});
      } else if (c == 'C') {
        ++pos;
        result.push_back({"$fcc", Range(0, 8)});
      } else {
        CHECK(c == 'S' || c == 'U') << format;
        int width = 0;
        while (pos < format.size() - 1u && islower(format[pos]) && isdigit(format[pos + 1u])) {
          size_t length;
          width += std::stoi(format.substr(pos + 1u), &length);
          pos += 1u + length;
        }
        CHECK_NE(width, 0);
        bool shifted = format.compare(pos, 3u, "ps2") == 0;
        bool plus_one = format.compare(pos, 3u, "pp1") == 0;
        pos += (shifted || plus_one) ? 3u : 0u;
        if (mnemonic == "movgr2fcsr" || mnemonic == "movfcsr2gr") {
          result.push_back({"$fcsr", Range(0, 4)});
        } else {
          result.push_back(
              {"", CreateImmediateValuesBits(width, /*as_uint=*/ c == 'U', shifted ? 2 : 0)});
          if (plus_one) {
            for (int64_t& value : result.back().values) {
              value += 1;
            }
          }
        }
      }
    }
    return result;
  }

  static bool IsValid(const std::string& format, const std::vector<int64_t>& values) {
    if (format == "DKJ") {  // Atomic operations.
      return values[0] == 0 || (values[0] != values[1] && values[0] != values[2]);
    } else if (format == "DJUm5Uk5" || format == "DJUm6Uk6") {  // Bit fields.
      return values[2] >= values[3];
    } else {
      return true;
    }
  }

  // Emit an instruction with every value of every operand, the other operands being random.
  // Returns the assembly text.
  template <typename Emit>
  std::string RepeatInstruction(Emit&& emit,
                                const std::string& mnemonic,
                                const std::string& format) {
    std::vector<OperandKind> kinds = ParseFormat(mnemonic, format);
    std::ostringstream oss;
    for (size_t tested = 0; tested != kinds.size(); ++tested) {
      for (int64_t tested_value : kinds[tested].values) {
        std::vector<int64_t> values(kinds.size());
        do {
          for (size_t i = 0; i != kinds.size(); ++i) {
            values[i] = (i == tested)
                ? tested_value
                : kinds[i].values[random_() % kinds[i].values.size()];
          }
        } while (!IsValid(format, values));

        auto operand = [&](size_t i) { return AnyOperand{values[i]}; };
        if constexpr (std::is_invocable_v<Emit, AnyOperand>) {
          CHECK_EQ(kinds.size(), 1u);
          emit(operand(0));
        } else if constexpr (std::is_invocable_v<Emit, AnyOperand, AnyOperand>) {
          CHECK_EQ(kinds.size(), 2u);
          emit(operand(0), operand(1));
        } else if constexpr (std::is_invocable_v<Emit, AnyOperand, AnyOperand, AnyOperand>) {
          CHECK_EQ(kinds.size(), 3u);
          emit(operand(0), operand(1), operand(2));
        } else {
          CHECK_EQ(kinds.size(), 4u);
          emit(operand(0), operand(1), operand(2), operand(3));
        }

        oss << mnemonic;
        for (size_t i = 0; i != kinds.size(); ++i) {
          oss << (i == 0 ? " " : ", ") << kinds[i].ToString(values[i]);
        }
        oss << "\n";
      }
    }
    return oss.str();
  }

  // Returns the output of the disassembler without the addresses, encodings and comments.
  static std::string GetDisassembly(const std::vector<uint8_t>& code) {
    std::unique_ptr<Disassembler> disassembler(Disassembler::Create(
        InstructionSet::kLoongArch64,
        new DisassemblerOptions(/*absolute_addresses=*/ false,
                                /*base_address=*/ code.data(),
                                /*end_address=*/ code.data() + code.size(),
                                /*can_read_literals=*/ false,
                                [](std::ostream&, uint32_t) {})));
    std::string result;
    for (size_t pos = 0; pos != code.size(); pos += 4u) {
      std::ostringstream oss;
      CHECK_EQ(disassembler->Dump(oss, code.data() + pos), 4u);
      std::string line = oss.str();
      size_t start = line.find('\t') + 1u;
      result += line.substr(start, line.find_first_of(";\n") - start) + "\n";
    }
    EXPECT_EQ(std::string::npos, result.find(".4byte"));
    return result;
  }

  void EmitNops(size_t size) {
    CHECK_ALIGNED(size, 4u);
    for (size_t i = 0; i != size; i += 4u) {
      __ Nop();
    }
  }

  static std::string NopsText(size_t size) {
    return ".fill " + std::to_string(size / 4u) + ", 4, " + std::to_string(kNop) + "\n";
  }

  // Test a branch over `nops_size` bytes of NOPs.
  template <typename Emit>
  void TestForwardBranch(Emit&& emit,
                         const std::string& expected,
                         size_t nops_size,
                         const std::string& test_name) {
    LoongArch64Label label;
    emit(&label);
    EmitNops(nops_size);
    __ Bind(&label);
    __ Nop();
    DriverStr(expected + NopsText(nops_size) + "1:\nnop\n", test_name);
  }

  template <typename Emit>
  void TestBackwardBranch(Emit&& emit,
                          const std::string& expected,
                          size_t nops_size,
                          const std::string& test_name) {
    LoongArch64Label label;
    __ Bind(&label);
    EmitNops(nops_size);
    emit(&label);
    __ Nop();
    DriverStr("1:\n" + NopsText(nops_size) + expected + "nop\n", test_name);
  }

  // Four branches over the same NOPs. If one is out of range, promoting it moves the targets of the
  // ones before it out of range, too.
  void TestBranchPromotionCascade(size_t nops_size, const std::string& test_name) {
    static constexpr size_t kBranches = 4u;
    bool promoted = nops_size + kBranches * 4u > kCondBranchRange - 4u;
    LoongArch64Label labels[kBranches];
    std::string expected;
    for (size_t i = 0; i != kBranches; ++i) {
      __ Beq(A0, A1, &labels[i]);
      std::string target = std::to_string(i + 1u) + "f\n";
      expected += promoted ? "bne $a0, $a1, 9f\nb " + target + "9:\n" : "beq $a0, $a1, " + target;
    }
    EmitNops(nops_size);
    expected += NopsText(nops_size);
    for (size_t i = 0; i != kBranches; ++i) {
      __ Bind(&labels[i]);
      __ Nop();
      expected += std::to_string(i + 1u) + ":\nnop\n";
    }
    DriverStr(expected, test_name);
  }

  void TestLiterals(size_t nops_size, const std::string& test_name) {
    Literal* literal1 = __ NewLiteral<int32_t>(0x12345678);
    Literal* literal2 = __ NewLiteral<int64_t>(INT64_C(0x123456789abcdef0));
    Literal* literal3 = __ NewLiteral<uint32_t>(0x87654321u);
    Literal* literal4 = __ NewLiteral<int64_t>(-1);
    __ LoadW(A0, literal1);
    __ LoadWu(A1, literal3);
    __ LoadD(A2, literal2);
    __ FloadS(FA0, literal1);
    __ FloadD(FA1, literal4);
    __ LoadD(A3, literal2);
    size_t code_size = __ CodeSize() + nops_size;
    EmitNops(nops_size);

    // The 32-bit literals come first.
    size_t long_literals = RoundUp(code_size + 8u, 8u);
    std::ostringstream expected;
    size_t position = 0u;
    auto load = [&](const char* insn, const char* reg, const char* base, size_t literal) {
      int32_t offset = dchecked_integral_cast<int32_t>(literal - position);
      int32_t high = (offset + 0x800) >> 12;
      expected << "pcaddu12i $" << base << ", " << high << "\n"
               << insn << " $" << reg << ", $" << base << ", " << offset - high * 4096 << "\n";
      position += 8u;
    };
    load("ld.w", "a0", "a0", code_size);
    load("ld.wu", "a1", "a1", code_size + 4u);
    load("ld.d", "a2", "a2", long_literals);
    load("fld.s", "fa0", "t8", code_size);
    load("fld.d", "fa1", "t8", long_literals + 8u);
    load("ld.d", "a3", "a3", long_literals);
    expected << NopsText(nops_size)
             << ".4byte 0x12345678, 0x87654321\n"
             << (long_literals != code_size + 8u ? ".4byte 0\n" : "")
             << ".8byte 0x123456789abcdef0, -1\n";
    DriverStr(expected.str(), test_name);

    EXPECT_EQ(code_size, __ GetLabelLocation(literal1->GetLabel()));
    EXPECT_EQ(long_literals, __ GetLabelLocation(literal2->GetLabel()));
    EXPECT_EQ(long_literals + 8u, __ GetLabelLocation(literal4->GetLabel()));
  }

  // Read the instructions emitted since the code had `size` bytes.
  std::vector<uint32_t> ReadCode(size_t size) {
    std::vector<uint32_t> result;
    for (; size != __ CodeSize(); size += 4u) {
      result.push_back(__ GetBuffer()->Load<uint32_t>(size));
    }
    return result;
  }

  static uint64_t SignExtend(int32_t value) {
    return static_cast<uint64_t>(static_cast<int64_t>(value));
  }

  // Execute instructions that compute constants and addresses.
  static void Execute(ArrayRef<const uint32_t> code, std::array<int64_t, 32>* regs) {
    for (uint32_t insn : code) {
      uint32_t rd = insn & 31u;
      uint64_t rd_value = static_cast<uint64_t>((*regs)[rd]);
      uint64_t rj_value = static_cast<uint64_t>((*regs)[(insn >> 5) & 31u]);
      uint64_t rk_value = static_cast<uint64_t>((*regs)[(insn >> 10) & 31u]);
      uint64_t uk12 = (insn >> 10) & 0xfffu;
      uint64_t sk12 = SignExtend(static_cast<int32_t>(insn << 10) >> 20);
      uint64_t sk16 = SignExtend(static_cast<int32_t>(insn << 6) >> 16);
      uint64_t sj20 = SignExtend(static_cast<int32_t>(insn << 7) >> 12);
      uint64_t result;
      if ((insn & 0xffc00000u) == 0x02800000u) {  // addi.w
        result = SignExtend(static_cast<int32_t>(rj_value + sk12));
      } else if ((insn & 0xffc00000u) == 0x02c00000u) {  // addi.d
        result = rj_value + sk12;
      } else if ((insn & 0xffc00000u) == 0x03000000u) {  // lu52i.d
        result = (rj_value & MaxInt<uint64_t>(52)) | (sk12 << 52);
      } else if ((insn & 0xffc00000u) == 0x03800000u) {  // ori
        result = rj_value | uk12;
      } else if ((insn & 0xfc000000u) == 0x10000000u) {  // addu16i.d
        result = rj_value + (sk16 << 16);
      } else if ((insn & 0xfe000000u) == 0x14000000u) {  // lu12i.w
        result = sj20 << 12;
      } else if ((insn & 0xfe000000u) == 0x16000000u) {  // lu32i.d
        result = (rd_value & UINT64_C(0xffffffff)) | (sj20 << 32);
      } else if ((insn & 0xffff0000u) == 0x00410000u) {  // slli.d
        result = rj_value << (uk12 & 63);
      } else if ((insn & 0xfffffc00u) == 0x00bf8000u) {  // bstrins.d rd, rj, 63, 32
        result = (rd_value & UINT64_C(0xffffffff)) | (rj_value << 32);
      } else if ((insn & 0xffff8000u) == 0x00100000u) {  // add.w
        result = SignExtend(static_cast<int32_t>(rj_value + rk_value));
      } else if ((insn & 0xffff8000u) == 0x00108000u) {  // add.d
        result = rj_value + rk_value;
      } else {
        LOG(FATAL) << "Unexpected instruction 0x" << std::hex << insn;
        UNREACHABLE();
      }
      if (rd != 0u) {
        (*regs)[rd] = static_cast<int64_t>(result);
      }
    }
  }

  std::array<int64_t, 32> RandomRegisters() {
    std::array<int64_t, 32> regs;
    for (int64_t& value : regs) {
      value = static_cast<int64_t>(random_());
    }
    regs[0] = 0;
    return regs;
  }

  // Check that only `rd` and the scratch registers changed.
  static void CheckClobbers(const std::array<int64_t, 32>& before,
                            const std::array<int64_t, 32>& after,
                            XRegister rd) {
    for (int i = 0; i != 32; ++i) {
      if (i != rd && i != TMP && i != TMP2) {
        ASSERT_EQ(before[i], after[i]) << static_cast<XRegister>(i);
      }
    }
  }

  // Values with every bit pattern near the boundaries of the immediates.
  std::vector<int64_t> InterestingConstants() {
    std::vector<int64_t> result;
    for (int shift = 0; shift != 64; ++shift) {
      for (int64_t value : {1, 3, 5, 0x7ff, 0x800, 0x801, 0xfff, 0x12345}) {
        for (int64_t delta : {-0x801, -0x800, -0x7ff, -1, 0, 1, 0x7ff, 0x800, 0x801, 0x10000}) {
          int64_t shifted = static_cast<int64_t>(static_cast<uint64_t>(value) << shift);
          int64_t sum = static_cast<int64_t>(static_cast<uint64_t>(shifted) + delta);
          result.push_back(sum);
          result.push_back(~sum);
        }
      }
    }
    for (int i = 0; i != 2000; ++i) {
      uint64_t value = random_();
      // Make some of the parts all zeros, all ones or equal to another part.
      static constexpr uint64_t kPartMasks[] = {
          0xfffu, 0xfffff000u, UINT64_C(0xfffff00000000), UINT64_C(0xfff0000000000000)};
      for (uint64_t mask : kPartMasks) {
        switch (random_() % 4u) {
          case 0: value &= ~mask; break;
          case 1: value |= mask; break;
          default: break;
        }
      }
      result.push_back(static_cast<int64_t>(value));
      result.push_back(static_cast<int64_t>((value << 32) | (value & 0xffffffffu)));
    }
    return result;
  }

  std::mt19937_64 random_{20261208u};
};

TEST_F(AssemblerLoongArch64Test, Toolchain) { EXPECT_TRUE(CheckTools()); }

TEST_F(AssemblerLoongArch64Test, Instructions) {
  std::string expected;
#define TEST_INSTRUCTION(name, mnemonic, opcode, format)                                  \
  expected += RepeatInstruction(                                                          \
      [&](auto... operands) requires requires { GetAssembler()->name(operands...); } {    \
        GetAssembler()->name(operands...);                                                \
      },                                                                                  \
      mnemonic,                                                                           \
      #format);
  LOONGARCH64_INSTRUCTION_LIST(TEST_INSTRUCTION)
#undef TEST_INSTRUCTION
  DriverStr(expected, "Instructions");

  // The output of the disassembler must assemble to the same code.
  std::vector<uint8_t> code(__ CodeSize());
  __ CopyInstructions(MemoryRegion(code.data(), code.size()));
  Driver(code, GetDisassembly(code), "Disassembler");
}

TEST_F(AssemblerLoongArch64Test, MacroInstructions) {
  __ Nop();
  __ Move(A0, A1);
  __ Not(A0, A1);
  __ NegW(A0, A1);
  __ NegD(A0, A1);
  __ SextB(A0, A1);
  __ SextH(A0, A1);
  __ SextW(A0, A1);
  __ ZextB(A0, A1);
  __ ZextH(A0, A1);
  __ ZextW(A0, A1);
  __ Seqz(A0, A1);
  __ Snez(A0, A1);
  __ Jr(A0);
  __ Jalr(A0);
  __ Ret();
  __ Unimp();
  DriverStr(
      "nop\n"
      "move $a0, $a1\n"
      "nor $a0, $a1, $zero\n"
      "sub.w $a0, $zero, $a1\n"
      "sub.d $a0, $zero, $a1\n"
      "ext.w.b $a0, $a1\n"
      "ext.w.h $a0, $a1\n"
      "addi.w $a0, $a1, 0\n"
      "andi $a0, $a1, 255\n"
      "bstrpick.d $a0, $a1, 15, 0\n"
      "bstrpick.d $a0, $a1, 31, 0\n"
      "sltui $a0, $a1, 1\n"
      "sltu $a0, $zero, $a1\n"
      "jr $a0\n"
      "jirl $ra, $a0, 0\n"
      "ret\n"
      "amswap.w $zero, $ra, $zero\n",
      "MacroInstructions");
}

TEST_F(AssemblerLoongArch64Test, Li) {
  __ Li(A0, 0);
  __ Li(A0, -0x800);
  __ Li(A0, 0xfff);
  __ Li(A0, 0x1000);
  __ Li(A0, 0x12345678);
  __ Li(A0, -0x12345000);
  __ Li(A0, INT64_C(0xffffffff));
  __ Li(A0, INT64_C(0x3ff0000000000000));
  __ Li(A0, INT64_C(0x123456789abcdef0));
  __ Li(A0, INT64_C(0x5555555555555555));
  __ Li(A0, INT64_C(0x0000123456700000));
  DriverStr(
      "addi.w $a0, $zero, 0\n"
      "addi.w $a0, $zero, -2048\n"
      "ori $a0, $zero, 4095\n"
      "lu12i.w $a0, 1\n"
      "lu12i.w $a0, 0x12345\n"
      "ori $a0, $a0, 0x678\n"
      "lu12i.w $a0, -0x12345\n"
      "addi.w $a0, $zero, -1\n"
      "lu32i.d $a0, 0\n"
      "lu52i.d $a0, $zero, 0x3ff\n"
      "lu12i.w $a0, -0x65433\n"
      "ori $a0, $a0, 0xef0\n"
      "lu32i.d $a0, 0x45678\n"
      "lu52i.d $a0, $a0, 0x123\n"
      "lu12i.w $a0, 0x55555\n"
      "ori $a0, $a0, 0x555\n"
      "bstrins.d $a0, $a0, 63, 32\n"
      "lu12i.w $a0, 0x56700\n"
      "lu32i.d $a0, 0x1234\n",
      "Li");
}

TEST_F(AssemblerLoongArch64Test, LiValues) {
  for (int64_t value : InterestingConstants()) {
    size_t size = __ CodeSize();
    __ Li(A0, value);
    std::vector<uint32_t> code = ReadCode(size);
    ASSERT_LE(code.size(), IsInt<32>(value) ? 2u : 4u) << value;
    std::array<int64_t, 32> regs = RandomRegisters();
    Execute(ArrayRef<const uint32_t>(code), &regs);
    ASSERT_EQ(value, regs[A0]);
  }
}

TEST_F(AssemblerLoongArch64Test, AddConst32) {
  __ AddConst32(A0, A1, 0x7ff);
  __ AddConst32(A0, A1, 0x800);
  __ AddConst32(A0, A0, -0x1000);
  __ AddConst32(A0, A1, 0x1237f0);
  __ AddConst32(A0, A1, 0x120010);
  __ AddConst32(A0, A0, 0x120000);
  DriverStr(
      "addi.w $a0, $a1, 2047\n"
      "addi.d $t8, $a1, 2047\n"
      "addi.w $a0, $t8, 1\n"
      "addi.d $t8, $a0, -2048\n"
      "addi.w $a0, $t8, -2048\n"
      "lu12i.w $t8, 0x123\n"
      "ori $t8, $t8, 0x7f0\n"
      "add.w $a0, $a1, $t8\n"
      "addu16i.d $t8, $a1, 18\n"
      "addi.w $a0, $t8, 16\n"
      "addu16i.d $t8, $a0, 18\n"
      "addi.w $a0, $t8, 0\n",
      "AddConst32");
}

TEST_F(AssemblerLoongArch64Test, AddConst64) {
  __ AddConst64(A0, A1, 0x7ff);
  __ AddConst64(A0, A1, 0x800);
  __ AddConst64(SP, SP, -0x1000);
  __ AddConst64(SP, A0, -0x1000);
  __ AddConst64(SP, SP, 0x120000);
  __ AddConst64(A0, A1, 0x1237f0);
  __ AddConst64(A0, A0, -0x120010);
  DriverStr(
      "addi.d $a0, $a1, 2047\n"
      "addi.d $t8, $a1, 2047\n"
      "addi.d $a0, $t8, 1\n"
      "addi.d $t8, $sp, -2048\n"
      "addi.d $sp, $t8, -2048\n"
      "addi.d $t8, $a0, -2048\n"
      "addi.d $sp, $t8, -2048\n"
      "addu16i.d $sp, $sp, 18\n"
      "lu12i.w $t8, 0x123\n"
      "ori $t8, $t8, 0x7f0\n"
      "add.d $a0, $a1, $t8\n"
      "addu16i.d $t8, $a0, -18\n"
      "addi.d $a0, $t8, -16\n",
      "AddConst64");
}

TEST_F(AssemblerLoongArch64Test, AddConstValues) {
  for (int64_t value : InterestingConstants()) {
    for (auto [rd, rj] : {std::make_pair(A0, A1), {A0, A0}, {SP, SP}, {A0, SP}}) {
      std::array<int64_t, 32> regs = RandomRegisters();
      int64_t expected = static_cast<int64_t>(static_cast<uint64_t>(regs[rj]) + value);
      size_t size = __ CodeSize();
      __ AddConst64(rd, rj, value);
      std::vector<uint32_t> code = ReadCode(size);
      std::array<int64_t, 32> result = regs;
      Execute(ArrayRef<const uint32_t>(code), &result);
      ASSERT_EQ(expected, result[rd]) << value;
      CheckClobbers(regs, result, rd);

      if (IsInt<32>(value)) {
        size = __ CodeSize();
        __ AddConst32(rd, rj, dchecked_integral_cast<int32_t>(value));
        code = ReadCode(size);
        ASSERT_LE(code.size(), 3u) << value;
        result = regs;
        Execute(ArrayRef<const uint32_t>(code), &result);
        ASSERT_EQ(static_cast<int32_t>(expected), result[rd]) << value;
        CheckClobbers(regs, result, rd);
      }
    }
  }
}

TEST_F(AssemblerLoongArch64Test, LoadsAndStores) {
  __ LoadB(A0, A1, -2048);
  __ LoadH(A0, A1, 2047);
  __ LoadW(A0, A1, 2048);
  __ LoadW(A0, A1, 2049);
  __ LoadD(A0, A1, -32768);
  __ LoadD(A0, A0, 32768);
  __ LoadBu(A0, A1, 4094);
  __ LoadHu(A0, A0, 0x12340);
  __ LoadWu(A0, A1, 2048);
  __ StoreB(A0, A1, 2048);
  __ StoreH(A0, A1, -2050);
  __ StoreW(A0, A1, 32764);
  __ StoreD(A0, A1, 0x123450);
  __ FloadS(FA0, A1, 2048);
  __ FloadD(FA0, A1, 16);
  __ FstoreS(FA0, A1, -4096);
  __ FstoreD(FA0, A1, 0x7ffffff8);
  DriverStr(
      "ld.b $a0, $a1, -2048\n"
      "ld.h $a0, $a1, 2047\n"
      "ldptr.w $a0, $a1, 2048\n"
      "addi.d $t8, $a1, 2047\n"
      "ld.w $a0, $t8, 2\n"
      "ldptr.d $a0, $a1, -32768\n"
      "lu12i.w $t8, 8\n"
      "add.d $t8, $t8, $a0\n"
      "ld.d $a0, $t8, 0\n"
      "addi.d $t8, $a1, 2047\n"
      "ld.bu $a0, $t8, 2047\n"
      "lu12i.w $t8, 18\n"
      "add.d $t8, $t8, $a0\n"
      "ld.hu $a0, $t8, 0x340\n"
      "addi.d $t8, $a1, 2047\n"
      "ld.wu $a0, $t8, 1\n"
      "addi.d $t8, $a1, 2047\n"
      "st.b $a0, $t8, 1\n"
      "addi.d $t8, $a1, -2048\n"
      "st.h $a0, $t8, -2\n"
      "stptr.w $a0, $a1, 32764\n"
      "lu12i.w $t8, 0x123\n"
      "add.d $t8, $t8, $a1\n"
      "st.d $a0, $t8, 0x450\n"
      "addi.d $t8, $a1, 2047\n"
      "fld.s $fa0, $t8, 1\n"
      "fld.d $fa0, $a1, 16\n"
      "addi.d $t8, $a1, -2048\n"
      "fst.s $fa0, $t8, -2048\n"
      "lu12i.w $t8, 0x7ffff\n"
      "ori $t8, $t8, 0xff8\n"
      "add.d $t8, $t8, $a1\n"
      "fst.d $fa0, $t8, 0\n",
      "LoadsAndStores");
}

TEST_F(AssemblerLoongArch64Test, LoadAndStoreAddresses) {
  std::vector<int32_t> offsets;
  for (int64_t value : InterestingConstants()) {
    if (IsInt<32>(value)) {
      offsets.push_back(dchecked_integral_cast<int32_t>(value));
    }
  }
  ASSERT_GT(offsets.size(), 1000u);
  auto test = [&](auto&& emit, uint32_t short_opcode, uint32_t ptr_opcode, XRegister clobber) {
    for (int32_t offset : offsets) {
      size_t size = __ CodeSize();
      emit(offset);
      std::vector<uint32_t> code = ReadCode(size);
      ASSERT_LE(code.size(), offset >= 0x7ffff800 ? 4u : 3u) << offset;
      // Execute all but the last instruction, then check the address used by that one.
      std::array<int64_t, 32> regs = RandomRegisters();
      std::array<int64_t, 32> result = regs;
      Execute(ArrayRef<const uint32_t>(code).SubArray(0u, code.size() - 1u), &result);
      CheckClobbers(regs, result, clobber);
      uint32_t access = code.back();
      EXPECT_EQ(access & 31u, 4u);  // $a0 or $fa4
      int64_t base = result[(access >> 5) & 31u];
      int64_t expected = static_cast<int64_t>(static_cast<uint64_t>(regs[A1]) + offset);
      if ((access & 0xffc00000u) == short_opcode) {
        ASSERT_EQ(expected, base + (static_cast<int32_t>(access << 10) >> 20)) << offset;
      } else {
        ASSERT_NE(ptr_opcode, 0u);
        ASSERT_EQ(ptr_opcode, access & 0xff000000u) << offset;
        ASSERT_EQ(expected, base + (static_cast<int32_t>(access << 8) >> 18 << 2)) << offset;
      }
    }
  };
#define TEST_ACCESS(name, reg, short_opcode, ptr_opcode, clobber) \
  test([&](int32_t offset) { __ name(reg, A1, offset); }, short_opcode, ptr_opcode, clobber)
  TEST_ACCESS(LoadB, A0, 0x28000000u, 0u, A0);
  TEST_ACCESS(LoadH, A0, 0x28400000u, 0u, A0);
  TEST_ACCESS(LoadW, A0, 0x28800000u, 0x24000000u, A0);
  TEST_ACCESS(LoadD, A0, 0x28c00000u, 0x26000000u, A0);
  TEST_ACCESS(LoadBu, A0, 0x2a000000u, 0u, A0);
  TEST_ACCESS(LoadHu, A0, 0x2a400000u, 0u, A0);
  TEST_ACCESS(LoadWu, A0, 0x2a800000u, 0u, A0);
  TEST_ACCESS(StoreB, A0, 0x29000000u, 0u, ZERO);
  TEST_ACCESS(StoreH, A0, 0x29400000u, 0u, ZERO);
  TEST_ACCESS(StoreW, A0, 0x29800000u, 0x25000000u, ZERO);
  TEST_ACCESS(StoreD, A0, 0x29c00000u, 0x27000000u, ZERO);
  TEST_ACCESS(FloadS, FA4, 0x2b000000u, 0u, ZERO);
  TEST_ACCESS(FloadD, FA4, 0x2b800000u, 0u, ZERO);
  TEST_ACCESS(FstoreS, FA4, 0x2b400000u, 0u, ZERO);
  TEST_ACCESS(FstoreD, FA4, 0x2bc00000u, 0u, ZERO);
#undef TEST_ACCESS
}

TEST_F(AssemblerLoongArch64Test, Branches) {
  LoongArch64Label label;
  __ Bind(&label);
  for (bool is_bare : {false, true}) {
    __ Beqz(A0, &label, is_bare);
    __ Bnez(A0, &label, is_bare);
    __ Bltz(A0, &label, is_bare);
    __ Bgez(A0, &label, is_bare);
    __ Blez(A0, &label, is_bare);
    __ Bgtz(A0, &label, is_bare);
    __ Beq(A0, A1, &label, is_bare);
    __ Bne(A0, A1, &label, is_bare);
    __ Blt(A0, A1, &label, is_bare);
    __ Bge(A0, A1, &label, is_bare);
    __ Ble(A0, A1, &label, is_bare);
    __ Bgt(A0, A1, &label, is_bare);
    __ Bltu(A0, A1, &label, is_bare);
    __ Bgeu(A0, A1, &label, is_bare);
    __ Bleu(A0, A1, &label, is_bare);
    __ Bgtu(A0, A1, &label, is_bare);
    __ Bceqz(FCC1, &label, is_bare);
    __ Bcnez(FCC7, &label, is_bare);
  }
  __ Beq(ZERO, A1, &label);
  __ Bne(A0, ZERO, &label);
  __ B(&label);
  __ Bl(&label);
  __ Jump(&label);
  std::string conditional =
      "beqz $a0, 1b\n"
      "bnez $a0, 1b\n"
      "blt $a0, $zero, 1b\n"
      "bge $a0, $zero, 1b\n"
      "bge $zero, $a0, 1b\n"
      "blt $zero, $a0, 1b\n"
      "beq $a0, $a1, 1b\n"
      "bne $a0, $a1, 1b\n"
      "blt $a0, $a1, 1b\n"
      "bge $a0, $a1, 1b\n"
      "bge $a1, $a0, 1b\n"
      "blt $a1, $a0, 1b\n"
      "bltu $a0, $a1, 1b\n"
      "bgeu $a0, $a1, 1b\n"
      "bgeu $a1, $a0, 1b\n"
      "bltu $a1, $a0, 1b\n"
      "bceqz $fcc1, 1b\n"
      "bcnez $fcc7, 1b\n";
  DriverStr(
      "1:\n" + conditional + conditional +
      "beqz $a1, 1b\n"
      "bnez $a0, 1b\n"
      "b 1b\n"
      "bl 1b\n"
      "b 1b\n",
      "Branches");
}

// Branches whose condition does not depend on the registers.
TEST_F(AssemblerLoongArch64Test, BranchesOnOneRegister) {
  LoongArch64Label label;
  __ Bind(&label);
  __ Bne(A0, A0, &label);
  __ Blt(A0, A0, &label);
  __ Bgt(A0, A0, &label);
  __ Bltu(A0, A0, &label);
  __ Bgtu(A0, A0, &label);
  __ Bnez(ZERO, &label);
  EXPECT_EQ(0u, __ CodeSize());
  __ Beq(A0, A0, &label);
  __ Bge(A0, A0, &label);
  __ Ble(A0, A0, &label);
  __ Bgeu(A0, A0, &label);
  __ Bleu(A0, A0, &label);
  __ Beqz(ZERO, &label);
  DriverStr("1:\nb 1b\nb 1b\nb 1b\nb 1b\nb 1b\nb 1b\n", "BranchesOnOneRegister");
}

// Forward offsets are up to the range minus 4, backward offsets up to the range.

TEST_F(AssemblerLoongArch64Test, CondBranchForwardMaxOffset) {
  TestForwardBranch([&](LoongArch64Label* label) { __ Blt(A0, A1, label); },
                    "blt $a0, $a1, 1f\n",
                    kCondBranchRange - 8u,
                    "CondBranchForwardMaxOffset");
}

TEST_F(AssemblerLoongArch64Test, CondBranchForwardOverMaxOffset) {
  TestForwardBranch([&](LoongArch64Label* label) { __ Blt(A0, A1, label); },
                    "bge $a0, $a1, 2f\nb 1f\n2:\n",
                    kCondBranchRange - 4u,
                    "CondBranchForwardOverMaxOffset");
}

TEST_F(AssemblerLoongArch64Test, CondBranchBackwardMaxOffset) {
  TestBackwardBranch([&](LoongArch64Label* label) { __ Bgeu(A0, A1, label); },
                     "bgeu $a0, $a1, 1b\n",
                     kCondBranchRange,
                     "CondBranchBackwardMaxOffset");
}

TEST_F(AssemblerLoongArch64Test, CondBranchBackwardOverMaxOffset) {
  TestBackwardBranch([&](LoongArch64Label* label) { __ Bgeu(A0, A1, label); },
                     "bltu $a0, $a1, 2f\nb 1b\n2:\n",
                     kCondBranchRange + 4u,
                     "CondBranchBackwardOverMaxOffset");
}

TEST_F(AssemblerLoongArch64Test, CondZBranchForwardMaxOffset) {
  TestForwardBranch([&](LoongArch64Label* label) { __ Beqz(A0, label); },
                    "beqz $a0, 1f\n",
                    kCondZBranchRange - 8u,
                    "CondZBranchForwardMaxOffset");
}

TEST_F(AssemblerLoongArch64Test, CondZBranchForwardOverMaxOffset) {
  TestForwardBranch([&](LoongArch64Label* label) { __ Beqz(A0, label); },
                    "bnez $a0, 2f\nb 1f\n2:\n",
                    kCondZBranchRange - 4u,
                    "CondZBranchForwardOverMaxOffset");
}

TEST_F(AssemblerLoongArch64Test, CondZBranchBackwardMaxOffset) {
  TestBackwardBranch([&](LoongArch64Label* label) { __ Bcnez(FCC3, label); },
                     "bcnez $fcc3, 1b\n",
                     kCondZBranchRange,
                     "CondZBranchBackwardMaxOffset");
}

TEST_F(AssemblerLoongArch64Test, CondZBranchBackwardOverMaxOffset) {
  TestBackwardBranch([&](LoongArch64Label* label) { __ Bcnez(FCC3, label); },
                     "bceqz $fcc3, 2f\nb 1b\n2:\n",
                     kCondZBranchRange + 4u,
                     "CondZBranchBackwardOverMaxOffset");
}

TEST_F(AssemblerLoongArch64Test, UncondBranchForward5MiB) {
  TestForwardBranch(
      [&](LoongArch64Label* label) { __ B(label); }, "b 1f\n", 5 * MB, "UncondBranchForward5MiB");
}

TEST_F(AssemblerLoongArch64Test, CallBackward5MiB) {
  TestBackwardBranch(
      [&](LoongArch64Label* label) { __ Bl(label); }, "bl 1b\n", 5 * MB, "CallBackward5MiB");
}

TEST_F(AssemblerLoongArch64Test, BranchPromotionCascade) {
  TestBranchPromotionCascade(/*nops_size=*/ kCondBranchRange - 16u, "BranchPromotionCascade");
}

TEST_F(AssemblerLoongArch64Test, BranchPromotionNoCascade) {
  TestBranchPromotionCascade(/*nops_size=*/ kCondBranchRange - 20u, "BranchPromotionNoCascade");
}

TEST_F(AssemblerLoongArch64Test, AdjustedPositions) {
  LoongArch64Label promoted, not_promoted, label1, label2;
  __ Nop();
  size_t before = __ CodeSize();
  __ Beq(A0, A1, &promoted);
  size_t after = __ CodeSize();
  __ Bind(&label1);
  __ Beqz(A0, &not_promoted);
  __ Bind(&label2);
  size_t after2 = __ CodeSize();
  EmitNops(kCondBranchRange);
  __ Bind(&promoted);
  __ Bind(&not_promoted);
  size_t end = __ CodeSize();
  __ FinalizeCode();
  EXPECT_EQ(before, __ GetAdjustedPosition(before));
  EXPECT_EQ(after + 4u, __ GetAdjustedPosition(after));
  EXPECT_EQ(after2 + 4u, __ GetAdjustedPosition(after2));
  EXPECT_EQ(end + 4u, __ GetAdjustedPosition(end));
  EXPECT_EQ(before, __ GetAdjustedPosition(before));
  EXPECT_EQ(after + 4u, __ GetLabelLocation(&label1));
  EXPECT_EQ(after2 + 4u, __ GetLabelLocation(&label2));
  EXPECT_EQ(end + 4u, __ GetLabelLocation(&promoted));
  EXPECT_EQ(end + 4u, __ CodeSize());
}

TEST_F(AssemblerLoongArch64Test, LoadLabelAddress) {
  TestForwardBranch([&](LoongArch64Label* label) { __ LoadLabelAddress(A0, label); },
                    "pcaddi $a0, 0x7ffff\n",
                    kPcaddiRange - 8u,
                    "LoadLabelAddress");
}

TEST_F(AssemblerLoongArch64Test, LoadLabelAddressLong) {
  TestForwardBranch([&](LoongArch64Label* label) { __ LoadLabelAddress(A0, label); },
                    "pcaddu12i $a0, 0x200\naddi.d $a0, $a0, 4\n",
                    kPcaddiRange - 4u,
                    "LoadLabelAddressLong");
}

TEST_F(AssemblerLoongArch64Test, LoadLabelAddressBackward) {
  TestBackwardBranch([&](LoongArch64Label* label) { __ LoadLabelAddress(A0, label); },
                     "pcaddi $a0, -0x80000\n",
                     kPcaddiRange,
                     "LoadLabelAddressBackward");
}

TEST_F(AssemblerLoongArch64Test, LoadLabelAddressBackwardLong) {
  TestBackwardBranch([&](LoongArch64Label* label) { __ LoadLabelAddress(A0, label); },
                     "pcaddu12i $a0, -0x200\naddi.d $a0, $a0, -4\n",
                     kPcaddiRange + 4u,
                     "LoadLabelAddressBackwardLong");
}

TEST_F(AssemblerLoongArch64Test, Literals) { TestLiterals(/*nops_size=*/ 8u, "Literals"); }

TEST_F(AssemblerLoongArch64Test, LiteralsWithPadding) {
  TestLiterals(/*nops_size=*/ 12u, "LiteralsWithPadding");
}

TEST_F(AssemblerLoongArch64Test, LiteralsFar) {
  TestLiterals(/*nops_size=*/ 16u * KB, "LiteralsFar");
}

TEST_F(AssemblerLoongArch64Test, LiteralsFarWithPadding) {
  TestLiterals(/*nops_size=*/ 18u * KB + 4u, "LiteralsFarWithPadding");
}

TEST_F(AssemblerLoongArch64Test, JumpTable) {
  LoongArch64Label targets[4];
  ArenaVector<LoongArch64Label*> labels(__ GetAllocator()->Adapter());
  for (LoongArch64Label& target : targets) {
    labels.push_back(&target);
  }
  // Use a target twice.
  labels.push_back(&targets[1]);
  JumpTable* jump_table = __ CreateJumpTable(std::move(labels));
  // This literal must not move into the table.
  Literal* literal = __ NewLiteral<int32_t>(0x12345678);

  __ Bind(&targets[0]);
  __ LoadLabelAddress(A0, jump_table->GetLabel());
  __ Bind(&targets[1]);
  __ LoadW(A1, literal);
  __ Beq(A0, A1, &targets[3]);
  __ Bind(&targets[2]);
  EmitNops(kCondBranchRange);
  __ Bind(&targets[3]);
  __ Nop();
  DriverStr(
      "1:\n"
      "pcaddi $a0, 32774\n"
      "2:\n"
      "pcaddu12i $a1, 32\n"
      "ld.w $a1, $a1, 40\n"
      "bne $a0, $a1, 3f\n"
      "b 4f\n"
      "3:\n" +
      NopsText(kCondBranchRange) +
      "4:\n"
      "nop\n"
      "5:\n"
      ".4byte 1b - 5b\n"
      ".4byte 2b - 5b\n"
      ".4byte 3b - 5b\n"
      ".4byte 4b - 5b\n"
      ".4byte 2b - 5b\n"
      ".4byte 0x12345678\n",
      "JumpTable");
}

TEST_F(AssemblerLoongArch64Test, ScratchRegisters) {
  ScratchRegisterScope srs(GetAssembler());
  ASSERT_EQ(2u, srs.AvailableXRegisters());  // Default: TMP(T8) and TMP2(T7).
  ASSERT_EQ(1u, srs.AvailableFRegisters());  // Default: FTMP(FT15).

  XRegister tmp = srs.AllocateXRegister();
  EXPECT_EQ(TMP, tmp);
  XRegister tmp2 = srs.AllocateXRegister();
  EXPECT_EQ(TMP2, tmp2);
  ASSERT_EQ(0u, srs.AvailableXRegisters());

  FRegister ftmp = srs.AllocateFRegister();
  EXPECT_EQ(FTMP, ftmp);
  ASSERT_EQ(0u, srs.AvailableFRegisters());

  // Test nesting.
  {
    ScratchRegisterScope srs2(GetAssembler());
    ASSERT_EQ(0u, srs2.AvailableXRegisters());
    ASSERT_EQ(0u, srs2.AvailableFRegisters());

    srs2.FreeXRegister(A0);
    ASSERT_EQ(1u, srs2.AvailableXRegisters());
    srs2.IncludeXRegister(A0);  // No-op as the register was already available.
    srs2.IncludeXRegister(S0);
    ASSERT_EQ(2u, srs2.AvailableXRegisters());
    EXPECT_EQ(S0, srs2.AllocateXRegister());
    srs2.ExcludeXRegister(A0);
    ASSERT_EQ(0u, srs2.AvailableXRegisters());

    srs2.FreeFRegister(FA0);
    srs2.IncludeFRegister(FA1);
    ASSERT_EQ(2u, srs2.AvailableFRegisters());
    EXPECT_EQ(FA1, srs2.AllocateFRegister());
    srs2.ExcludeFRegister(FA0);
    ASSERT_EQ(0u, srs2.AvailableFRegisters());
  }
  ASSERT_EQ(0u, srs.AvailableXRegisters());
  ASSERT_EQ(0u, srs.AvailableFRegisters());

  srs.IncludeXRegister(TMP);
  srs.IncludeXRegister(TMP2);
  __ LoadBu(A0, A0, 0x12345);
  DriverStr(
      "lu12i.w $t8, 18\n"
      "add.d $t8, $t8, $a0\n"
      "ld.bu $a0, $t8, 0x345\n",
      "ScratchRegisters");
}

}  // namespace loongarch64
}  // namespace art

#undef __
