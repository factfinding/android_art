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

#include "base/bit_utils.h"
#include "base/casts.h"
#include "base/logging.h"

namespace art HIDDEN {
namespace loongarch64 {

static_assert(static_cast<size_t>(kLoongArch64PointerSize) == 8u,
              "Unexpected LoongArch64 pointer size.");

// Split a 32-bit offset into a multiple of 4KiB, for instructions that take a 20-bit immediate
// shifted left by 12, and the rest, which fits in a signed 12-bit immediate.
// The highest 0x800 offsets are out of range.
ALWAYS_INLINE static inline std::pair<int32_t, int32_t> SplitOffset(int32_t offset) {
  DCHECK_LT(offset, 0x7ffff800);
  int32_t near_offset = (offset + 0x800) & ~0xfff;
  int32_t short_offset = offset - near_offset;
  DCHECK(IsInt<12>(short_offset));
  return std::make_pair(near_offset >> 12, short_offset);
}

// The constant to add with `addu16i.d` so that the rest of `value` fits in a signed 12-bit
// immediate. Returns zero if there is none.
static int32_t GetAddu16iImmediate(int64_t value) {
  if (!IsInt<32>(value)) {
    return 0;
  }
  int64_t high = (value + 0x8000) >> 16;
  return IsInt<16>(high) && IsInt<12>(value - (high << 16)) ? static_cast<int32_t>(high) : 0;
}

void LoongArch64Assembler::FinalizeCode() {
  CHECK(!finalized_);
  Assembler::FinalizeCode();
  ReserveJumpTableSpace();
  EmitLiterals();
  PromoteBranches();
  EmitBranches();
  EmitJumpTables();
  PatchCFI();
  finalized_ = true;
}

/////////////////////////////////////// Constants ///////////////////////////////////////

// Emit the instructions that load the low 32 bits of `value`, then those that set bits 32-51 and
// 52-63 unless they are already the sign extension of the bits below.
// `emit_*` take the immediate operand.
template <typename EmitAddi,
          typename EmitOri,
          typename EmitLu12i,
          typename EmitLu32i,
          typename EmitLu52i>
static void LoadConstantParts(int64_t value,
                              EmitAddi&& emit_addi,
                              EmitOri&& emit_ori,
                              EmitLu12i&& emit_lu12i,
                              EmitLu32i&& emit_lu32i,
                              EmitLu52i&& emit_lu52i) {
  int32_t low32 = static_cast<int32_t>(value);
  if (IsInt<12>(low32)) {
    emit_addi(low32);
  } else if (IsUint<12>(low32)) {
    emit_ori(static_cast<uint32_t>(low32), /*has_input=*/ false);
  } else {
    emit_lu12i(low32 >> 12);
    if ((low32 & 0xfff) != 0) {
      emit_ori(static_cast<uint32_t>(low32) & 0xfffu, /*has_input=*/ true);
    }
  }
  int32_t bits32_51 = static_cast<int32_t>(value >> 32 << 12) >> 12;
  if (bits32_51 != (low32 >> 31)) {
    emit_lu32i(bits32_51);
  }
  int32_t bits52_63 = static_cast<int32_t>(value >> 52);
  if (bits52_63 != (bits32_51 >> 31)) {
    emit_lu52i(bits52_63);
  }
}

static size_t CountLoadConstantParts(int64_t value) {
  size_t count = 0u;
  auto count_signed = [&](int32_t) { ++count; };
  auto count_ori = [&](uint32_t, bool) { ++count; };
  LoadConstantParts(value, count_signed, count_ori, count_signed, count_signed, count_signed);
  return count;
}

void LoongArch64Assembler::Li(XRegister rd, int64_t value) {
  DCHECK_NE(rd, ZERO);
  if (value != 0 && (value & static_cast<int64_t>(MaxInt<uint64_t>(52))) == 0) {
    Lu52iD(rd, ZERO, static_cast<int32_t>(value >> 52));
    return;
  }

  auto load_parts = [&](int64_t v) {
    LoadConstantParts(
        v,
        [&](int32_t imm) { AddiW(rd, ZERO, imm); },
        [&](uint32_t imm, bool has_input) { Ori(rd, has_input ? rd : ZERO, imm); },
        [&](int32_t imm) { Lu12iW(rd, imm); },
        [&](int32_t imm) { Lu32iD(rd, imm); },
        [&](int32_t imm) { Lu52iD(rd, rd, imm); });
  };

  size_t count = CountLoadConstantParts(value);
  if (count > 2u) {
    // The same value in both halves.
    int64_t low32 = static_cast<int32_t>(value);
    if (static_cast<int32_t>(value >> 32) == low32 && CountLoadConstantParts(low32) + 1u < count) {
      load_parts(low32);
      BstrinsD(rd, rd, 63u, 32u);
      return;
    }
    // A shorter constant with trailing zeros.
    uint32_t shift = CTZ(value);
    if (CountLoadConstantParts(value >> shift) + 1u < count) {
      load_parts(value >> shift);
      SlliD(rd, rd, shift);
      return;
    }
  }
  load_parts(value);
}

void LoongArch64Assembler::AddConst32(XRegister rd, XRegister rj, int32_t value) {
  CHECK_EQ((1u << rj) & available_scratch_core_registers_, 0u);
  CHECK_EQ((1u << rd) & available_scratch_core_registers_, 0u);
  if (IsInt<12>(value)) {
    AddiW(rd, rj, value);
    return;
  }

  ScratchRegisterScope srs(this);
  // `rd` can be used as the temporary unless it's the same as `rj`.
  if (rd != rj) {
    srs.IncludeXRegister(rd);
  }
  XRegister tmp = srs.AllocateXRegister();
  // Only the last instruction needs to sign-extend the result.
  if (value > 0 && IsInt<12>(value - 0x7ff)) {
    AddiD(tmp, rj, 0x7ff);
    AddiW(rd, tmp, value - 0x7ff);
  } else if (value < 0 && IsInt<12>(value + 0x800)) {
    AddiD(tmp, rj, -0x800);
    AddiW(rd, tmp, value + 0x800);
  } else if (int32_t high = GetAddu16iImmediate(value); high != 0) {
    Addu16iD(tmp, rj, high);
    AddiW(rd, tmp, value - static_cast<int32_t>(static_cast<uint32_t>(high) << 16));
  } else {
    Li(tmp, value);
    AddW(rd, rj, tmp);
  }
}

void LoongArch64Assembler::AddConst64(XRegister rd, XRegister rj, int64_t value) {
  CHECK_EQ((1u << rj) & available_scratch_core_registers_, 0u);
  CHECK_EQ((1u << rd) & available_scratch_core_registers_, 0u);
  if (IsInt<12>(value)) {
    AddiD(rd, rj, value);
    return;
  }

  ScratchRegisterScope srs(this);
  // `rd` can be used as the temporary unless it's the same as `rj` or SP. SP must be adjusted with
  // a single instruction.
  if (rd != rj && rd != SP) {
    srs.IncludeXRegister(rd);
  }
  int32_t high = GetAddu16iImmediate(value);
  if (high != 0 && (value & 0xffff) == 0) {
    Addu16iD(rd, rj, high);
    return;
  }
  XRegister tmp = srs.AllocateXRegister();
  if (value > 0 && IsInt<12>(value - 0x7ff)) {
    AddiD(tmp, rj, 0x7ff);
    AddiD(rd, tmp, value - 0x7ff);
  } else if (value < 0 && IsInt<12>(value + 0x800)) {
    AddiD(tmp, rj, -0x800);
    AddiD(rd, tmp, value + 0x800);
  } else if (high != 0) {
    Addu16iD(tmp, rj, high);
    AddiD(rd, tmp, value - static_cast<int64_t>(high) * 0x10000);
  } else {
    Li(tmp, value);
    AddD(rd, rj, tmp);
  }
}

/////////////////////////////////// Loads and stores ///////////////////////////////////

// This method is used to adjust the base register and offset pair for
// a load/store when the offset doesn't fit into 12-bit signed integer.
void LoongArch64Assembler::AdjustBaseAndOffset(XRegister& base,
                                               int32_t& offset,
                                               ScratchRegisterScope& srs) {
  // A scratch register must be available for adjustment even if it's not needed.
  CHECK_NE(srs.AvailableXRegisters(), 0u);
  if (IsInt<12>(offset)) {
    return;
  }

  XRegister tmp = srs.AllocateXRegister();
  if (offset > 0 && IsInt<12>(offset - 0x7ff)) {
    AddiD(tmp, base, 0x7ff);
    offset -= 0x7ff;
  } else if (offset < 0 && IsInt<12>(offset + 0x800)) {
    AddiD(tmp, base, -0x800);
    offset += 0x800;
  } else if (int32_t high = GetAddu16iImmediate(offset); high != 0) {
    Addu16iD(tmp, base, high);
    offset -= static_cast<int32_t>(static_cast<uint32_t>(high) << 16);
  } else if (offset >= 0x7ffff800) {
    // Support even large offsets outside the range supported by `SplitOffset()`.
    Li(tmp, offset);
    AddD(tmp, tmp, base);
    offset = 0;
  } else {
    auto [imm20, short_offset] = SplitOffset(offset);
    Lu12iW(tmp, imm20);
    AddD(tmp, tmp, base);
    offset = short_offset;
  }
  base = tmp;
}

template <void (LoongArch64Assembler::*insn)(XRegister, XRegister, int32_t)>
void LoongArch64Assembler::LoadFromOffset(XRegister rd, XRegister rj, int32_t offset) {
  CHECK_EQ((1u << rj) & available_scratch_core_registers_, 0u);
  CHECK_EQ((1u << rd) & available_scratch_core_registers_, 0u);
  ScratchRegisterScope srs(this);
  // If `rd` differs from `rj`, allow using it as a temporary if needed.
  if (rd != rj) {
    srs.IncludeXRegister(rd);
  }
  AdjustBaseAndOffset(rj, offset, srs);
  (this->*insn)(rd, rj, offset);
}

template <void (LoongArch64Assembler::*insn)(XRegister, XRegister, int32_t)>
void LoongArch64Assembler::StoreToOffset(XRegister rd, XRegister rj, int32_t offset) {
  CHECK_EQ((1u << rj) & available_scratch_core_registers_, 0u);
  CHECK_EQ((1u << rd) & available_scratch_core_registers_, 0u);
  ScratchRegisterScope srs(this);
  AdjustBaseAndOffset(rj, offset, srs);
  (this->*insn)(rd, rj, offset);
}

template <void (LoongArch64Assembler::*insn)(FRegister, XRegister, int32_t)>
void LoongArch64Assembler::FAccessAtOffset(FRegister fd, XRegister rj, int32_t offset) {
  CHECK_EQ((1u << rj) & available_scratch_core_registers_, 0u);
  ScratchRegisterScope srs(this);
  AdjustBaseAndOffset(rj, offset, srs);
  (this->*insn)(fd, rj, offset);
}

// Whether to use `ldptr` or `stptr`. They reach 32KiB but only exist for words and doublewords.
static bool UsePtrInstruction(int32_t offset) {
  return !IsInt<12>(offset) && IsInt<16>(offset) && IsAligned<4>(offset);
}

void LoongArch64Assembler::LoadB(XRegister rd, XRegister rj, int32_t offset) {
  LoadFromOffset<&LoongArch64Assembler::LdB>(rd, rj, offset);
}

void LoongArch64Assembler::LoadH(XRegister rd, XRegister rj, int32_t offset) {
  LoadFromOffset<&LoongArch64Assembler::LdH>(rd, rj, offset);
}

void LoongArch64Assembler::LoadW(XRegister rd, XRegister rj, int32_t offset) {
  if (UsePtrInstruction(offset)) {
    LdptrW(rd, rj, offset);
  } else {
    LoadFromOffset<&LoongArch64Assembler::LdW>(rd, rj, offset);
  }
}

void LoongArch64Assembler::LoadD(XRegister rd, XRegister rj, int32_t offset) {
  if (UsePtrInstruction(offset)) {
    LdptrD(rd, rj, offset);
  } else {
    LoadFromOffset<&LoongArch64Assembler::LdD>(rd, rj, offset);
  }
}

void LoongArch64Assembler::LoadBu(XRegister rd, XRegister rj, int32_t offset) {
  LoadFromOffset<&LoongArch64Assembler::LdBu>(rd, rj, offset);
}

void LoongArch64Assembler::LoadHu(XRegister rd, XRegister rj, int32_t offset) {
  LoadFromOffset<&LoongArch64Assembler::LdHu>(rd, rj, offset);
}

void LoongArch64Assembler::LoadWu(XRegister rd, XRegister rj, int32_t offset) {
  LoadFromOffset<&LoongArch64Assembler::LdWu>(rd, rj, offset);
}

void LoongArch64Assembler::StoreB(XRegister rd, XRegister rj, int32_t offset) {
  StoreToOffset<&LoongArch64Assembler::StB>(rd, rj, offset);
}

void LoongArch64Assembler::StoreH(XRegister rd, XRegister rj, int32_t offset) {
  StoreToOffset<&LoongArch64Assembler::StH>(rd, rj, offset);
}

void LoongArch64Assembler::StoreW(XRegister rd, XRegister rj, int32_t offset) {
  if (UsePtrInstruction(offset)) {
    StptrW(rd, rj, offset);
  } else {
    StoreToOffset<&LoongArch64Assembler::StW>(rd, rj, offset);
  }
}

void LoongArch64Assembler::StoreD(XRegister rd, XRegister rj, int32_t offset) {
  if (UsePtrInstruction(offset)) {
    StptrD(rd, rj, offset);
  } else {
    StoreToOffset<&LoongArch64Assembler::StD>(rd, rj, offset);
  }
}

void LoongArch64Assembler::FloadS(FRegister fd, XRegister rj, int32_t offset) {
  FAccessAtOffset<&LoongArch64Assembler::FldS>(fd, rj, offset);
}

void LoongArch64Assembler::FloadD(FRegister fd, XRegister rj, int32_t offset) {
  FAccessAtOffset<&LoongArch64Assembler::FldD>(fd, rj, offset);
}

void LoongArch64Assembler::FstoreS(FRegister fd, XRegister rj, int32_t offset) {
  FAccessAtOffset<&LoongArch64Assembler::FstS>(fd, rj, offset);
}

void LoongArch64Assembler::FstoreD(FRegister fd, XRegister rj, int32_t offset) {
  FAccessAtOffset<&LoongArch64Assembler::FstD>(fd, rj, offset);
}

void LoongArch64Assembler::LoadW(XRegister rd, Literal* literal) {
  DCHECK_EQ(literal->GetSize(), 4u);
  LoadLiteral(literal, rd, Branch::kLiteral);
}

void LoongArch64Assembler::LoadWu(XRegister rd, Literal* literal) {
  DCHECK_EQ(literal->GetSize(), 4u);
  LoadLiteral(literal, rd, Branch::kLiteralUnsigned);
}

void LoongArch64Assembler::LoadD(XRegister rd, Literal* literal) {
  DCHECK_EQ(literal->GetSize(), 8u);
  LoadLiteral(literal, rd, Branch::kLiteralLong);
}

void LoongArch64Assembler::FloadS(FRegister fd, Literal* literal) {
  DCHECK_EQ(literal->GetSize(), 4u);
  CHECK_NE((1u << TMP) & available_scratch_core_registers_, 0u);
  LoadLiteral(literal, fd, Branch::kLiteralFloat);
}

void LoongArch64Assembler::FloadD(FRegister fd, Literal* literal) {
  DCHECK_EQ(literal->GetSize(), 8u);
  CHECK_NE((1u << TMP) & available_scratch_core_registers_, 0u);
  LoadLiteral(literal, fd, Branch::kLiteralDouble);
}

/////////////////////////////////// Branches to labels ///////////////////////////////////

void LoongArch64Assembler::Beqz(XRegister rj, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondEQ, rj, ZERO);
}

void LoongArch64Assembler::Bnez(XRegister rj, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondNE, rj, ZERO);
}

void LoongArch64Assembler::Bltz(XRegister rj, LoongArch64Label* label, bool is_bare) {
  Blt(rj, ZERO, label, is_bare);
}

void LoongArch64Assembler::Bgez(XRegister rj, LoongArch64Label* label, bool is_bare) {
  Bge(rj, ZERO, label, is_bare);
}

void LoongArch64Assembler::Blez(XRegister rj, LoongArch64Label* label, bool is_bare) {
  Ble(rj, ZERO, label, is_bare);
}

void LoongArch64Assembler::Bgtz(XRegister rj, LoongArch64Label* label, bool is_bare) {
  Bgt(rj, ZERO, label, is_bare);
}

void LoongArch64Assembler::Beq(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondEQ, rj, rk);
}

void LoongArch64Assembler::Bne(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondNE, rj, rk);
}

void LoongArch64Assembler::Blt(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondLT, rj, rk);
}

void LoongArch64Assembler::Bge(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondGE, rj, rk);
}

void LoongArch64Assembler::Ble(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondGE, rk, rj);
}

void LoongArch64Assembler::Bgt(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondLT, rk, rj);
}

void LoongArch64Assembler::Bltu(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondLTU, rj, rk);
}

void LoongArch64Assembler::Bgeu(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondGEU, rj, rk);
}

void LoongArch64Assembler::Bleu(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondGEU, rk, rj);
}

void LoongArch64Assembler::Bgtu(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare) {
  Bcond(label, is_bare, kCondLTU, rk, rj);
}

void LoongArch64Assembler::Bceqz(FccRegister cj, LoongArch64Label* label, bool is_bare) {
  branches_.emplace_back(buffer_.Size(), GetBranchTarget(label), kCondCEQZ, cj, is_bare);
  FinalizeLabeledBranch(label);
}

void LoongArch64Assembler::Bcnez(FccRegister cj, LoongArch64Label* label, bool is_bare) {
  branches_.emplace_back(buffer_.Size(), GetBranchTarget(label), kCondCNEZ, cj, is_bare);
  FinalizeLabeledBranch(label);
}

void LoongArch64Assembler::B(LoongArch64Label* label) {
  branches_.emplace_back(buffer_.Size(), GetBranchTarget(label), Branch::kUncondBranch, ZERO);
  FinalizeLabeledBranch(label);
}

void LoongArch64Assembler::Bl(LoongArch64Label* label) {
  branches_.emplace_back(buffer_.Size(), GetBranchTarget(label), Branch::kCall, ZERO);
  FinalizeLabeledBranch(label);
}

void LoongArch64Assembler::LoadLabelAddress(XRegister rd, LoongArch64Label* label) {
  DCHECK_NE(rd, ZERO);
  branches_.emplace_back(buffer_.Size(), GetBranchTarget(label), Branch::kLabel, rd);
  FinalizeLabeledBranch(label);
}

void LoongArch64Assembler::Bcond(LoongArch64Label* label,
                                 bool is_bare,
                                 BranchCondition condition,
                                 XRegister rj,
                                 XRegister rk) {
  if (rj == rk) {
    // The result does not depend on the register.
    if (condition == kCondEQ || condition == kCondGE || condition == kCondGEU) {
      B(label);
    }
    return;
  }
  branches_.emplace_back(buffer_.Size(), GetBranchTarget(label), condition, rj, rk, is_bare);
  FinalizeLabeledBranch(label);
}

template <typename XRegisterOrFRegister>
void LoongArch64Assembler::LoadLiteral(Literal* literal,
                                       XRegisterOrFRegister rd,
                                       Branch::Type literal_type) {
  LoongArch64Label* label = literal->GetLabel();
  DCHECK(!label->IsBound());
  branches_.emplace_back(buffer_.Size(), Branch::kUnresolved, literal_type, rd);
  FinalizeLabeledBranch(label);
}

const LoongArch64Assembler::Branch::BranchInfo& LoongArch64Assembler::Branch::GetInfo(Type type) {
  static constexpr BranchInfo kBranchInfo[] = {
      {4, 0, 18},  // kCondBranch
      {4, 0, 23},  // kCondZBranch
      {4, 0, 18},  // kBareCondBranch
      {4, 0, 23},  // kBareCondZBranch
      {8, 4, 28},  // kLongCondBranch
      {4, 0, 28},  // kUncondBranch
      {4, 0, 28},  // kCall
      {4, 0, 22},  // kLabel
      {8, 0, 32},  // kLongLabel
      {8, 0, 32},  // kLiteral
      {8, 0, 32},  // kLiteralUnsigned
      {8, 0, 32},  // kLiteralLong
      {8, 0, 32},  // kLiteralFloat
      {8, 0, 32},  // kLiteralDouble
  };
  static_assert(arraysize(kBranchInfo) == kLiteralDouble + 1u);
  return kBranchInfo[type];
}

bool LoongArch64Assembler::Branch::CanReachTarget(Type type) const {
  // For unresolved targets assume that the branch is short (it will be made longer if needed).
  if (!IsResolved()) {
    return true;
  }
  const BranchInfo& info = GetInfo(type);
  int64_t distance = static_cast<int64_t>(target_) - (location_ + info.pc_offset);
  return IsInt(info.offset_bits, distance);
}

void LoongArch64Assembler::Branch::InitializeType(Type type) {
  type_ = type;
  PromoteIfNeeded();
  old_type_ = type_;
}

LoongArch64Assembler::Branch::Branch(uint32_t location, uint32_t target, Type type, XRegister rd)
    : old_location_(location),
      location_(location),
      target_(target),
      left_reg_(enum_cast<uint8_t>(rd)),
      right_reg_(ZERO),
      condition_(kUncond),
      next_branch_id_(0u) {
  InitializeType(type);
}

LoongArch64Assembler::Branch::Branch(uint32_t location, uint32_t target, Type type, FRegister fd)
    : old_location_(location),
      location_(location),
      target_(target),
      left_reg_(enum_cast<uint8_t>(fd)),
      right_reg_(ZERO),
      condition_(kUncond),
      next_branch_id_(0u) {
  DCHECK(type == kLiteralFloat || type == kLiteralDouble);
  InitializeType(type);
}

LoongArch64Assembler::Branch::Branch(uint32_t location,
                                     uint32_t target,
                                     BranchCondition condition,
                                     XRegister rj,
                                     XRegister rk,
                                     bool is_bare)
    : old_location_(location),
      location_(location),
      target_(target),
      left_reg_(enum_cast<uint8_t>(rj)),
      right_reg_(enum_cast<uint8_t>(rk)),
      condition_(condition),
      next_branch_id_(0u) {
  DCHECK_NE(rj, rk);
  if ((condition == kCondEQ || condition == kCondNE) && (rj == ZERO || rk == ZERO)) {
    // There are instructions with a longer range.
    left_reg_ = enum_cast<uint8_t>(rj == ZERO ? rk : rj);
    right_reg_ = enum_cast<uint8_t>(ZERO);
    InitializeType(is_bare ? kBareCondZBranch : kCondZBranch);
  } else {
    InitializeType(is_bare ? kBareCondBranch : kCondBranch);
  }
}

LoongArch64Assembler::Branch::Branch(uint32_t location,
                                     uint32_t target,
                                     BranchCondition condition,
                                     FccRegister cj,
                                     bool is_bare)
    : old_location_(location),
      location_(location),
      target_(target),
      left_reg_(enum_cast<uint8_t>(cj)),
      right_reg_(ZERO),
      condition_(condition),
      next_branch_id_(0u) {
  DCHECK(condition == kCondCEQZ || condition == kCondCNEZ);
  InitializeType(is_bare ? kBareCondZBranch : kCondZBranch);
}

LoongArch64Assembler::BranchCondition LoongArch64Assembler::Branch::OppositeCondition(
    BranchCondition cond) {
  switch (cond) {
    case kCondEQ:
      return kCondNE;
    case kCondNE:
      return kCondEQ;
    case kCondLT:
      return kCondGE;
    case kCondGE:
      return kCondLT;
    case kCondLTU:
      return kCondGEU;
    case kCondGEU:
      return kCondLTU;
    case kCondCEQZ:
      return kCondCNEZ;
    case kCondCNEZ:
      return kCondCEQZ;
    case kUncond:
      LOG(FATAL) << "Unexpected branch condition " << enum_cast<uint32_t>(cond);
      UNREACHABLE();
  }
}

void LoongArch64Assembler::Branch::Relocate(uint32_t expand_location, uint32_t delta) {
  // All targets should be resolved before we start promoting branches.
  DCHECK(IsResolved());
  if (location_ > expand_location) {
    location_ += delta;
  }
  if (target_ > expand_location) {
    target_ += delta;
  }
}

uint32_t LoongArch64Assembler::Branch::PromoteIfNeeded() {
  if (CanReachTarget(type_)) {
    return 0u;
  }
  uint32_t old_length = GetLength();
  switch (type_) {
    case kCondBranch:
    case kCondZBranch:
      type_ = kLongCondBranch;
      break;
    case kLabel:
      type_ = kLongLabel;
      break;
    default:
      LOG(FATAL) << "Branch of type " << enum_cast<uint32_t>(type_) << " at " << location_
                 << " cannot reach " << target_;
      UNREACHABLE();
  }
  CHECK(CanReachTarget(type_)) << location_ << " " << target_;
  return GetLength() - old_length;
}

int32_t LoongArch64Assembler::Branch::GetOffset() const {
  CHECK(IsResolved());
  CHECK(CanReachTarget(type_));
  return static_cast<int32_t>(target_ - GetOffsetLocation());
}

void LoongArch64Assembler::EmitBcond(BranchCondition cond, const Branch& branch, int32_t offset) {
  XRegister rj = branch.GetLeftRegister();
  XRegister rk = branch.GetRightRegister();
  switch (cond) {
    case kCondEQ:
      if (rk == ZERO) {
        Beqz(rj, offset);
      } else {
        Beq(rj, rk, offset);
      }
      break;
    case kCondNE:
      if (rk == ZERO) {
        Bnez(rj, offset);
      } else {
        Bne(rj, rk, offset);
      }
      break;
    case kCondLT:
      Blt(rj, rk, offset);
      break;
    case kCondGE:
      Bge(rj, rk, offset);
      break;
    case kCondLTU:
      Bltu(rj, rk, offset);
      break;
    case kCondGEU:
      Bgeu(rj, rk, offset);
      break;
    case kCondCEQZ:
      Bceqz(branch.GetFccRegister(), offset);
      break;
    case kCondCNEZ:
      Bcnez(branch.GetFccRegister(), offset);
      break;
    case kUncond:
      LOG(FATAL) << "Unexpected branch condition " << enum_cast<uint32_t>(cond);
      UNREACHABLE();
  }
}

void LoongArch64Assembler::EmitBranch(const Branch& branch) {
  CHECK(overwriting_);
  overwrite_location_ = branch.GetLocation();
  const int32_t offset = branch.GetOffset();
  XRegister rd = branch.GetLeftRegister();

  auto emit_pcaddu12i_and_next = [&](XRegister reg, auto next) {
    CHECK_EQ(overwrite_location_, branch.GetOffsetLocation());
    auto [imm20, short_offset] = SplitOffset(offset);
    Pcaddu12i(reg, imm20);
    next(short_offset);
  };

  switch (branch.GetType()) {
    case Branch::kCondBranch:
    case Branch::kCondZBranch:
    case Branch::kBareCondBranch:
    case Branch::kBareCondZBranch:
      EmitBcond(branch.GetCondition(), branch, offset);
      break;
    case Branch::kLongCondBranch:
      EmitBcond(Branch::OppositeCondition(branch.GetCondition()), branch, branch.GetLength());
      CHECK_EQ(overwrite_location_, branch.GetOffsetLocation());
      B(offset);
      break;
    case Branch::kUncondBranch:
      B(offset);
      break;
    case Branch::kCall:
      Bl(offset);
      break;
    case Branch::kLabel:
      DCHECK_ALIGNED(offset, 4);
      Pcaddi(rd, offset >> 2);
      break;
    case Branch::kLongLabel:
      emit_pcaddu12i_and_next(rd, [&](int32_t short_offset) { AddiD(rd, rd, short_offset); });
      break;
    case Branch::kLiteral:
      emit_pcaddu12i_and_next(rd, [&](int32_t short_offset) { LdW(rd, rd, short_offset); });
      break;
    case Branch::kLiteralUnsigned:
      emit_pcaddu12i_and_next(rd, [&](int32_t short_offset) { LdWu(rd, rd, short_offset); });
      break;
    case Branch::kLiteralLong:
      emit_pcaddu12i_and_next(rd, [&](int32_t short_offset) { LdD(rd, rd, short_offset); });
      break;
    case Branch::kLiteralFloat:
      emit_pcaddu12i_and_next(
          TMP, [&](int32_t short_offset) { FldS(branch.GetFRegister(), TMP, short_offset); });
      break;
    case Branch::kLiteralDouble:
      emit_pcaddu12i_and_next(
          TMP, [&](int32_t short_offset) { FldD(branch.GetFRegister(), TMP, short_offset); });
      break;
  }
  CHECK_EQ(overwrite_location_, branch.GetEndLocation());
}

void LoongArch64Assembler::EmitBranches() {
  CHECK(!overwriting_);
  // Switch from appending instructions at the end of the buffer to overwriting
  // existing instructions (branch placeholders) in the buffer.
  overwriting_ = true;
  for (const Branch& branch : branches_) {
    EmitBranch(branch);
  }
  overwriting_ = false;
}

void LoongArch64Assembler::FinalizeLabeledBranch(LoongArch64Label* label) {
  Branch& this_branch = branches_.back();
  if (!label->IsBound()) {
    // Branch forward (to a following label), distance is unknown.
    // The first branch forward will contain 0, serving as the terminator of
    // the list of forward-reaching branches.
    this_branch.LinkToList(label->position_);
    // Now make the label object point to this branch
    // (this forms a linked list of branches preceding this label).
    uint32_t branch_id = branches_.size() - 1;
    label->LinkTo(branch_id);
  }
  // Reserve space for the branch.
  for (uint32_t i = 0u, length = this_branch.GetLength(); i != length; i += sizeof(uint32_t)) {
    Emit32(0u);
  }
}

LoongArch64Assembler::Branch* LoongArch64Assembler::GetBranch(uint32_t branch_id) {
  CHECK_LT(branch_id, branches_.size());
  return &branches_[branch_id];
}

const LoongArch64Assembler::Branch* LoongArch64Assembler::GetBranch(uint32_t branch_id) const {
  CHECK_LT(branch_id, branches_.size());
  return &branches_[branch_id];
}

void LoongArch64Assembler::Bind(LoongArch64Label* label) {
  CHECK(!label->IsBound());
  uint32_t bound_pc = buffer_.Size();

  // Walk the list of branches referring to and preceding this label.
  // Store the previously unknown target addresses in them.
  while (label->IsLinked()) {
    uint32_t branch_id = label->Position();
    Branch* branch = GetBranch(branch_id);
    branch->Resolve(bound_pc);
    // On to the next branch in the list...
    label->position_ = branch->NextBranchId();
  }

  // Now make the label object contain its own location (relative to the end of the preceding
  // branch, if any; it will be used by the branches referring to and following this label).
  uint32_t prev_branch_id = LoongArch64Label::kNoPrevBranchId;
  if (!branches_.empty()) {
    prev_branch_id = branches_.size() - 1u;
    const Branch* prev_branch = GetBranch(prev_branch_id);
    bound_pc -= prev_branch->GetEndLocation();
  }
  label->prev_branch_id_ = prev_branch_id;
  label->BindTo(bound_pc);
}

Literal* LoongArch64Assembler::NewLiteral(size_t size, const uint8_t* data) {
  // We don't support byte and half-word literals.
  if (size == 4u) {
    literals_.emplace_back(size, data);
    return &literals_.back();
  } else {
    DCHECK_EQ(size, 8u);
    long_literals_.emplace_back(size, data);
    return &long_literals_.back();
  }
}

JumpTable* LoongArch64Assembler::CreateJumpTable(ArenaVector<LoongArch64Label*>&& labels) {
  jump_tables_.emplace_back(std::move(labels));
  JumpTable* table = &jump_tables_.back();
  DCHECK(!table->GetLabel()->IsBound());
  return table;
}

uint32_t LoongArch64Assembler::GetLabelLocation(const LoongArch64Label* label) const {
  CHECK(label->IsBound());
  uint32_t target = label->Position();
  if (label->prev_branch_id_ != LoongArch64Label::kNoPrevBranchId) {
    // Get label location based on the branch preceding it.
    const Branch* prev_branch = GetBranch(label->prev_branch_id_);
    target += prev_branch->GetEndLocation();
  }
  return target;
}

uint32_t LoongArch64Assembler::GetAdjustedPosition(uint32_t old_position) {
  // We can reconstruct the adjustment by going through all the branches from the beginning
  // up to the `old_position`. Since we expect `GetAdjustedPosition()` to be called in a loop
  // with increasing `old_position`, we can use the data from last `GetAdjustedPosition()` to
  // continue where we left off and the whole loop should be O(m+n) where m is the number
  // of positions to adjust and n is the number of branches.
  if (old_position < last_old_position_) {
    last_position_adjustment_ = 0;
    last_old_position_ = 0;
    last_branch_id_ = 0;
  }
  while (last_branch_id_ != branches_.size()) {
    const Branch* branch = GetBranch(last_branch_id_);
    if (branch->GetLocation() >= old_position + last_position_adjustment_) {
      break;
    }
    last_position_adjustment_ += branch->GetLength() - branch->GetOldLength();
    ++last_branch_id_;
  }
  last_old_position_ = old_position;
  return old_position + last_position_adjustment_;
}

void LoongArch64Assembler::ReserveJumpTableSpace() {
  for (JumpTable& table : jump_tables_) {
    Bind(table.GetLabel());

    // Bulk ensure capacity, as this may be large.
    size_t required_capacity = buffer_.Size() + table.GetSize();
    if (required_capacity > buffer_.Capacity()) {
      buffer_.ExtendCapacity(required_capacity);
    }
#ifndef NDEBUG
    buffer_.has_ensured_capacity_ = true;
#endif

    // Fill the space with placeholder data as the data is not final
    // until the branches have been promoted. And we shouldn't
    // be moving uninitialized data during branch promotion.
    for (size_t cnt = table.GetData().size(), i = 0; i < cnt; ++i) {
      buffer_.Emit<uint32_t>(0x1abe1234u);
    }

#ifndef NDEBUG
    buffer_.has_ensured_capacity_ = false;
#endif
  }
}

void LoongArch64Assembler::PromoteBranches() {
  // Promote short branches to long as necessary.
  bool changed;
  do {
    changed = false;
    for (auto& branch : branches_) {
      CHECK(branch.IsResolved());
      uint32_t delta = branch.PromoteIfNeeded();
      // If this branch has been promoted and needs to expand in size,
      // relocate all branches by the expansion size.
      if (delta != 0u) {
        changed = true;
        uint32_t expand_location = branch.GetLocation();
        for (auto& branch2 : branches_) {
          branch2.Relocate(expand_location, delta);
        }
      }
    }
  } while (changed);

  // Account for branch expansion by resizing the code buffer
  // and moving the code in it to its final location.
  size_t branch_count = branches_.size();
  if (branch_count > 0) {
    // Resize.
    Branch& last_branch = branches_[branch_count - 1];
    uint32_t size_delta = last_branch.GetEndLocation() - last_branch.GetOldEndLocation();
    uint32_t old_size = buffer_.Size();
    buffer_.Resize(old_size + size_delta);
    // Move the code residing between branch placeholders.
    uint32_t end = old_size;
    for (size_t i = branch_count; i > 0;) {
      Branch& branch = branches_[--i];
      uint32_t size = end - branch.GetOldEndLocation();
      buffer_.Move(branch.GetEndLocation(), branch.GetOldEndLocation(), size);
      end = branch.GetOldLocation();
    }
  }

  // Align 64-bit literals by moving them up by 4 bytes if needed. This can increase the PC-relative
  // distance but all literals are accessed with PCADDU12I+Load(imm12) without branch promotion, so
  // this late adjustment cannot take them out of instruction range.
  if (!long_literals_.empty()) {
    uint32_t first_literal_location = GetLabelLocation(long_literals_.front().GetLabel());
    size_t lit_size = long_literals_.size() * sizeof(uint64_t);
    size_t buf_size = buffer_.Size();
    // 64-bit literals must be at the very end of the buffer.
    CHECK_EQ(first_literal_location + lit_size, buf_size);
    if (!IsAligned<sizeof(uint64_t)>(first_literal_location)) {
      // Insert the padding.
      buffer_.Resize(buf_size + sizeof(uint32_t));
      buffer_.Move(first_literal_location + sizeof(uint32_t), first_literal_location, lit_size);
      DCHECK(!overwriting_);
      overwriting_ = true;
      overwrite_location_ = first_literal_location;
      Emit32(0);  // Illegal instruction.
      overwriting_ = false;
      // Increase target addresses in literal and address loads by 4 bytes in order for correct
      // offsets from PC to be generated.
      for (auto& branch : branches_) {
        uint32_t target = branch.GetTarget();
        if (target >= first_literal_location) {
          branch.Resolve(target + sizeof(uint32_t));
        }
      }
      // If after this we ever call GetLabelLocation() to get the location of a 64-bit literal,
      // we need to adjust the location of the literal's label as well.
      for (Literal& literal : long_literals_) {
        // Bound label's position is negative, hence decrementing it instead of incrementing.
        literal.GetLabel()->position_ -= sizeof(uint32_t);
      }
    }
  }
}

void LoongArch64Assembler::PatchCFI() {
  if (cfi().NumberOfDelayedAdvancePCs() == 0u) {
    return;
  }

  using DelayedAdvancePC = DebugFrameOpCodeWriterForAssembler::DelayedAdvancePC;
  const auto data = cfi().ReleaseStreamAndPrepareForDelayedAdvancePC();
  const std::vector<uint8_t>& old_stream = data.first;
  const std::vector<DelayedAdvancePC>& advances = data.second;

  // Refill our data buffer with patched opcodes.
  static constexpr size_t kExtraSpace = 16;  // Not every PC advance can be encoded in one byte.
  cfi().ReserveCFIStream(old_stream.size() + advances.size() + kExtraSpace);
  size_t stream_pos = 0;
  for (const DelayedAdvancePC& advance : advances) {
    DCHECK_GE(advance.stream_pos, stream_pos);
    // Copy old data up to the point where advance was issued.
    cfi().AppendRawData(old_stream, stream_pos, advance.stream_pos);
    stream_pos = advance.stream_pos;
    // Insert the advance command with its final offset.
    size_t final_pc = GetAdjustedPosition(advance.pc);
    cfi().AdvancePC(final_pc);
  }
  // Copy the final segment if any.
  cfi().AppendRawData(old_stream, stream_pos, old_stream.size());
}

void LoongArch64Assembler::EmitJumpTables() {
  CHECK(!overwriting_);
  // Switch from appending instructions at the end of the buffer to overwriting
  // existing instructions (here, jump tables) in the buffer.
  overwriting_ = true;
  for (JumpTable& table : jump_tables_) {
    uint32_t start = GetLabelLocation(table.GetLabel());
    overwrite_location_ = start;
    for (LoongArch64Label* target : table.GetData()) {
      CHECK_EQ(buffer_.Load<uint32_t>(overwrite_location_), 0x1abe1234u);
      // The table will contain target addresses relative to the table start.
      Emit32(GetLabelLocation(target) - start);
    }
  }
  overwriting_ = false;
}

void LoongArch64Assembler::EmitLiterals() {
  // 64-bit literals need to be 8-byte-aligned but we shall add the alignment padding after the
  // branch promotion, if needed, see `PromoteBranches()`.
  for (ArenaDeque<Literal>* literals : {&literals_, &long_literals_}) {
    for (Literal& literal : *literals) {
      Bind(literal.GetLabel());
      AssemblerBuffer::EnsureCapacity ensured(&buffer_);
      for (size_t i = 0, size = literal.GetSize(); i != size; ++i) {
        buffer_.Emit<uint8_t>(literal.GetData()[i]);
      }
    }
  }
}

}  // namespace loongarch64
}  // namespace art
