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

#include "disassembler_loongarch64.h"

#include <array>
#include <ostream>
#include <string_view>

#include "android-base/logging.h"
#include "android-base/stringprintf.h"

#include "arch/loongarch64/instruction_list_loongarch64.h"
#include "base/bit_utils.h"
#include "base/casts.h"

using android::base::StringPrintf;

namespace art {
namespace loongarch64 {

namespace {

// These should mirror the declarations in runtime/arch/loongarch64/registers_loongarch64.h.
// We do not include that file to avoid a dependency on libart.
constexpr uint32_t ZERO = 0;
constexpr uint32_t RA = 1;
constexpr uint32_t TR = 31;

constexpr const char* kXRegisterNames[] = {
    "zero", "ra", "tp", "sp", "a0", "a1",  "a2", "a3",
    "a4",   "a5", "a6", "a7", "t0", "t1",  "t2", "t3",
    "t4",   "t5", "t6", "t7", "t8", "r21", "fp", "s0",
    "s1",   "s2", "s3", "s4", "s5", "s6",  "s7", "s8",
};
static_assert(arraysize(kXRegisterNames) == 32u);

constexpr const char* kFRegisterNames[] = {
    "fa0", "fa1", "fa2",  "fa3",  "fa4",  "fa5",  "fa6",  "fa7",
    "ft0", "ft1", "ft2",  "ft3",  "ft4",  "ft5",  "ft6",  "ft7",
    "ft8", "ft9", "ft10", "ft11", "ft12", "ft13", "ft14", "ft15",
    "fs0", "fs1", "fs2",  "fs3",  "fs4",  "fs5",  "fs6",  "fs7",
};
static_assert(arraysize(kFRegisterNames) == 32u);

enum class OperandType : uint8_t {
  kNone,
  kXRegister,
  kFRegister,
  kFccRegister,
  kFcsrRegister,
  kSignedImmediate,
  kUnsignedImmediate,
};

struct Operand {
  OperandType type = OperandType::kNone;
  uint8_t pos = 0u;
  uint8_t width = 0u;
  // The most significant part of an immediate that is split in two parts.
  uint8_t high_pos = 0u;
  uint8_t high_width = 0u;
  // The value of the operand is the immediate shifted left by `shift`, plus `increment`.
  uint8_t shift = 0u;
  uint8_t increment = 0u;

  constexpr uint32_t GetMask() const {
    return (MaxInt<uint32_t>(width) << pos) | (MaxInt<uint32_t>(high_width) << high_pos);
  }

  constexpr int32_t GetValue(uint32_t insn) const {
    uint32_t bits = ((insn >> pos) & MaxInt<uint32_t>(width)) |
                    (((insn >> high_pos) & MaxInt<uint32_t>(high_width)) << width);
    if (type == OperandType::kSignedImmediate) {
      uint32_t unused_bits = 32u - width - high_width;
      bits = static_cast<uint32_t>(static_cast<int32_t>(bits << unused_bits) >> unused_bits);
    }
    return static_cast<int32_t>((bits << shift) + increment);
  }
};

struct Instruction {
  static constexpr size_t kMaxOperands = 4u;

  const char* mnemonic = nullptr;
  uint32_t opcode = 0u;
  uint32_t mask = 0u;  // The bits of the opcode.
  std::array<Operand, kMaxOperands> operands;
};

enum class InstructionId : uint32_t {
#define DEFINE_INSTRUCTION_ID(name, mnemonic, opcode, format) k##name,
  LOONGARCH64_INSTRUCTION_LIST(DEFINE_INSTRUCTION_ID)
#undef DEFINE_INSTRUCTION_ID
};

consteval uint8_t GetFieldPosition(char field) {
  switch (field) {
    case 'd': return 0u;
    case 'j': return 5u;
    case 'k': return 10u;
    case 'a': return 15u;
    case 'm': return 16u;
    default:
      LOG(FATAL) << "Unexpected field " << field;
      UNREACHABLE();
  }
}

// See LOONGARCH64_INSTRUCTION_LIST for the formats.
consteval Instruction ParseInstruction(const char* mnemonic,
                                       uint32_t opcode,
                                       std::string_view format) {
  Instruction result;
  result.mnemonic = mnemonic;
  result.opcode = opcode;
  result.mask = 0xffffffffu;

  auto is_digit = [](char c) { return c >= '0' && c <= '9'; };
  size_t num_operands = 0u;
  while (!format.empty()) {
    Operand operand;
    char type = format[0];
    format.remove_prefix(1u);
    switch (type) {
      case 'D':
      case 'J':
      case 'K':
        operand.type = OperandType::kXRegister;
        operand.pos = GetFieldPosition(type - 'A' + 'a');
        operand.width = 5u;
        break;
      case 'F':
      case 'C':
        operand.type = (type == 'F') ? OperandType::kFRegister : OperandType::kFccRegister;
        operand.pos = GetFieldPosition(format[0]);
        operand.width = (type == 'F') ? 5u : 3u;
        format.remove_prefix(1u);
        break;
      case 'S':
      case 'U':
        operand.type =
            (type == 'S') ? OperandType::kSignedImmediate : OperandType::kUnsignedImmediate;
        while (format.size() >= 2u && is_digit(format[1])) {
          // Parts are written from the most significant one to the least significant one.
          CHECK_EQ(operand.high_width, 0u);
          operand.high_pos = operand.pos;
          operand.high_width = operand.width;
          operand.pos = GetFieldPosition(format[0]);
          operand.width = 0u;
          format.remove_prefix(1u);
          while (!format.empty() && is_digit(format[0])) {
            operand.width = operand.width * 10u + (format[0] - '0');
            format.remove_prefix(1u);
          }
        }
        if (format.starts_with("ps2")) {
          operand.shift = 2u;
          format.remove_prefix(3u);
        } else if (format.starts_with("pp1")) {
          operand.increment = 1u;
          format.remove_prefix(3u);
        }
        if (std::string_view(mnemonic) == "movgr2fcsr" ||
            std::string_view(mnemonic) == "movfcsr2gr") {
          operand.type = OperandType::kFcsrRegister;
          operand.width = 2u;  // There are only four registers.
        }
        break;
      default:
        LOG(FATAL) << "Unexpected operand " << type;
        UNREACHABLE();
    }
    // Operands must not overlap with the opcode or with each other.
    CHECK_EQ(opcode & operand.GetMask(), 0u);
    CHECK_EQ(~result.mask & operand.GetMask(), 0u);
    result.mask &= ~operand.GetMask();
    result.operands[num_operands] = operand;
    ++num_operands;
  }
  return result;
}

constexpr Instruction kInstructions[] = {
#define DEFINE_INSTRUCTION(name, mnemonic, opcode, format) \
  ParseInstruction(mnemonic, opcode, #format),
  LOONGARCH64_INSTRUCTION_LIST(DEFINE_INSTRUCTION)
#undef DEFINE_INSTRUCTION
};

}  // anonymous namespace

class DisassemblerLoongArch64::Printer {
 public:
  Printer(DisassemblerLoongArch64* disassembler, std::ostream& os)
      : disassembler_(disassembler), os_(os) {}

  void Dump32(const uint8_t* insn);
  void DumpByte(const uint8_t* data);

 private:
  static uint32_t GetRd(uint32_t insn32) { return insn32 & 31u; }
  static uint32_t GetRj(uint32_t insn32) { return (insn32 >> 5) & 31u; }
  static uint32_t GetRk(uint32_t insn32) { return (insn32 >> 10) & 31u; }

  // Prints common instructions that have their own name in assembly. Returns false for others.
  bool PrintAlias(InstructionId id, uint32_t insn32);
  // Returns the value of the last operand.
  int32_t PrintOperands(const Instruction& instruction, uint32_t insn32);
  // Prints the target of a PC-relative instruction or the name of an entry in the `Thread` object.
  void PrintComment(const uint8_t* insn, InstructionId id, uint32_t insn32, int32_t last_operand);
  void Print32(const uint8_t* insn, uint32_t insn32);

  DisassemblerLoongArch64* const disassembler_;
  std::ostream& os_;
};

bool DisassemblerLoongArch64::Printer::PrintAlias(InstructionId id, uint32_t insn32) {
  const char* rd = kXRegisterNames[GetRd(insn32)];
  const char* rj = kXRegisterNames[GetRj(insn32)];
  if (id == InstructionId::kAndi && (insn32 & ~kInstructions[enum_cast<>(id)].mask) == 0u) {
    os_ << "nop";
  } else if (id == InstructionId::kOr && GetRk(insn32) == ZERO) {
    os_ << "move $" << rd << ", $" << rj;
  } else if (id == InstructionId::kJirl && insn32 << 6 >> 16 == 0u && GetRd(insn32) == ZERO) {
    if (GetRj(insn32) == RA) {
      os_ << "ret";
    } else {
      os_ << "jr $" << rj;
    }
  } else {
    return false;
  }
  return true;
}

int32_t DisassemblerLoongArch64::Printer::PrintOperands(const Instruction& instruction,
                                                        uint32_t insn32) {
  const char* separator = " ";
  int32_t value = 0;
  for (const Operand& operand : instruction.operands) {
    if (operand.type == OperandType::kNone) {
      break;
    }
    os_ << separator;
    separator = ", ";
    value = operand.GetValue(insn32);
    switch (operand.type) {
      case OperandType::kXRegister:
        os_ << "$" << kXRegisterNames[value];
        break;
      case OperandType::kFRegister:
        os_ << "$" << kFRegisterNames[value];
        break;
      case OperandType::kFccRegister:
        os_ << "$fcc" << value;
        break;
      case OperandType::kFcsrRegister:
        os_ << "$fcsr" << value;
        break;
      default:
        os_ << value;
        break;
    }
  }
  return value;
}

void DisassemblerLoongArch64::Printer::PrintComment(const uint8_t* insn,
                                                    InstructionId id,
                                                    uint32_t insn32,
                                                    int32_t last_operand) {
  switch (id) {
    case InstructionId::kPcaddi:
      os_ << " ; " << disassembler_->FormatInstructionPointer(insn + last_operand * INT64_C(4));
      break;
    case InstructionId::kB:
    case InstructionId::kBl:
    case InstructionId::kBeqz:
    case InstructionId::kBnez:
    case InstructionId::kBceqz:
    case InstructionId::kBcnez:
    case InstructionId::kBeq:
    case InstructionId::kBne:
    case InstructionId::kBlt:
    case InstructionId::kBge:
    case InstructionId::kBltu:
    case InstructionId::kBgeu:
      os_ << " ; " << disassembler_->FormatInstructionPointer(insn + last_operand);
      break;
    default:
      // All loads and stores with an immediate offset have opcodes in this range.
      if ((insn32 >> 28) == 2u && GetRj(insn32) == TR && last_operand >= 0) {
        os_ << " ; ";
        disassembler_->GetDisassemblerOptions()->thread_offset_name_function_(
            os_, dchecked_integral_cast<uint32_t>(last_operand));
      }
      break;
  }
}

void DisassemblerLoongArch64::Printer::Print32(const uint8_t* insn, uint32_t insn32) {
  for (size_t i = 0; i != arraysize(kInstructions); ++i) {
    const Instruction& instruction = kInstructions[i];
    if ((insn32 & instruction.mask) != instruction.opcode) {
      continue;
    }
    InstructionId id = enum_cast<InstructionId>(i);
    if (PrintAlias(id, insn32)) {
      return;
    }
    os_ << instruction.mnemonic;
    int32_t last_operand = PrintOperands(instruction, insn32);
    PrintComment(insn, id, insn32, last_operand);
    return;
  }
  // Data, or an instruction that the assembler does not support.
  os_ << StringPrintf(".4byte 0x%08x", insn32);
}

void DisassemblerLoongArch64::Printer::Dump32(const uint8_t* insn) {
  uint32_t insn32 = static_cast<uint32_t>(insn[0]) +
                    (static_cast<uint32_t>(insn[1]) << 8) +
                    (static_cast<uint32_t>(insn[2]) << 16) +
                    (static_cast<uint32_t>(insn[3]) << 24);
  os_ << disassembler_->FormatInstructionPointer(insn) << StringPrintf(": %08x\t", insn32);
  Print32(insn, insn32);
  os_ << "\n";
}

void DisassemblerLoongArch64::Printer::DumpByte(const uint8_t* data) {
  uint32_t value = *data;
  os_ << disassembler_->FormatInstructionPointer(data)
      << StringPrintf(": %02x      \t.byte %u\n", value, value);
}

size_t DisassemblerLoongArch64::Dump(std::ostream& os, const uint8_t* begin) {
  if (begin < GetDisassemblerOptions()->base_address_ ||
      begin >= GetDisassemblerOptions()->end_address_) {
    return 0u;  // Outside the range.
  }
  Printer printer(this, os);
  if (!IsAligned<4u>(begin) || GetDisassemblerOptions()->end_address_ - begin < 4) {
    printer.DumpByte(begin);
    return 1u;
  }
  printer.Dump32(begin);
  return 4u;
}

void DisassemblerLoongArch64::Dump(std::ostream& os, const uint8_t* begin, const uint8_t* end) {
  Printer printer(this, os);
  const uint8_t* cur = begin;
  while (cur < end) {
    if (IsAligned<4u>(cur) && end - cur >= 4) {
      printer.Dump32(cur);
      cur += 4;
    } else {
      printer.DumpByte(cur);
      cur += 1;
    }
  }
}

}  // namespace loongarch64
}  // namespace art
