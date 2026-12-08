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

#ifndef ART_COMPILER_UTILS_LOONGARCH64_ASSEMBLER_LOONGARCH64_H_
#define ART_COMPILER_UTILS_LOONGARCH64_ASSEMBLER_LOONGARCH64_H_

#include <cstdint>
#include <cstring>
#include <limits>
#include <type_traits>
#include <utility>

#include "arch/loongarch64/instruction_list_loongarch64.h"
#include "base/arena_containers.h"
#include "base/bit_utils.h"
#include "base/casts.h"
#include "base/globals.h"
#include "base/macros.h"
#include "managed_register_loongarch64.h"
#include "utils/assembler.h"
#include "utils/label.h"

namespace art HIDDEN {
namespace loongarch64 {

class ScratchRegisterScope;

// Hints for `Dbar()`, as used by Linux and LLVM. Bit 4 selects an ordering barrier; bits 3-0
// exclude earlier loads, earlier stores, later loads and later stores. Cores without the hints
// execute every `dbar` as a full barrier.
static constexpr uint32_t kDbarFull = 0x10;
static constexpr uint32_t kDbarRelease = 0x12;     // Earlier loads and stores before later stores.
static constexpr uint32_t kDbarAcquire = 0x14;     // Earlier loads before later loads and stores.
static constexpr uint32_t kDbarStoreStore = 0x1a;  // Earlier stores before later stores.
// Earlier loads before later loads from the same address. For cores that can reorder them.
static constexpr uint32_t kDbarSameAddress = 0x700;

static constexpr size_t kLoongArch64DoublewordSize = 8;
static constexpr size_t kLoongArch64FloatRegSizeInBytes = 8;

class LoongArch64Label : public Label {
 public:
  LoongArch64Label() : prev_branch_id_(kNoPrevBranchId) {}

  LoongArch64Label(LoongArch64Label&& src) noexcept
      // NOLINTNEXTLINE - src.prev_branch_id_ is valid after the move
      : Label(std::move(src)), prev_branch_id_(src.prev_branch_id_) {}

 private:
  static constexpr uint32_t kNoPrevBranchId = std::numeric_limits<uint32_t>::max();

  uint32_t prev_branch_id_;  // To get distance from preceding branch, if any.

  friend class LoongArch64Assembler;
  DISALLOW_COPY_AND_ASSIGN(LoongArch64Label);
};

// Assembler literal is a value embedded in code, retrieved using a PC-relative load.
class Literal {
 public:
  static constexpr size_t kMaxSize = 8;

  Literal(uint32_t size, const uint8_t* data) : label_(), size_(size) {
    DCHECK_LE(size, Literal::kMaxSize);
    memcpy(data_, data, size);
  }

  template <typename T>
  T GetValue() const {
    DCHECK_EQ(size_, sizeof(T));
    T value;
    memcpy(&value, data_, sizeof(T));
    return value;
  }

  uint32_t GetSize() const { return size_; }

  const uint8_t* GetData() const { return data_; }

  LoongArch64Label* GetLabel() { return &label_; }

  const LoongArch64Label* GetLabel() const { return &label_; }

 private:
  LoongArch64Label label_;
  const uint32_t size_;
  uint8_t data_[kMaxSize];

  DISALLOW_COPY_AND_ASSIGN(Literal);
};

// Jump table: table of labels emitted after the code and before the literals. Similar to literals.
class JumpTable {
 public:
  explicit JumpTable(ArenaVector<LoongArch64Label*>&& labels)
      : label_(), labels_(std::move(labels)) {}

  size_t GetSize() const { return labels_.size() * sizeof(int32_t); }

  const ArenaVector<LoongArch64Label*>& GetData() const { return labels_; }

  LoongArch64Label* GetLabel() { return &label_; }

  const LoongArch64Label* GetLabel() const { return &label_; }

 private:
  LoongArch64Label label_;
  ArenaVector<LoongArch64Label*> labels_;

  DISALLOW_COPY_AND_ASSIGN(JumpTable);
};

class LoongArch64Assembler final : public Assembler {
 public:
  explicit LoongArch64Assembler(ArenaAllocator* allocator)
      : Assembler(allocator),
        branches_(allocator->Adapter(kArenaAllocAssembler)),
        finalized_(false),
        overwriting_(false),
        overwrite_location_(0),
        literals_(allocator->Adapter(kArenaAllocAssembler)),
        long_literals_(allocator->Adapter(kArenaAllocAssembler)),
        jump_tables_(allocator->Adapter(kArenaAllocAssembler)),
        last_position_adjustment_(0),
        last_old_position_(0),
        last_branch_id_(0),
        available_scratch_core_registers_((1u << TMP) | (1u << TMP2)),
        available_scratch_fp_registers_(1u << FTMP) {
    cfi().DelayEmittingAdvancePCs();
  }

  virtual ~LoongArch64Assembler() {
    for (auto& branch : branches_) {
      CHECK(branch.IsResolved());
    }
  }

  size_t CodeSize() const override { return Assembler::CodeSize(); }
  DebugFrameOpCodeWriterForAssembler& cfi() { return Assembler::cfi(); }

  /////////////////////////////////////// Instructions ///////////////////////////////////////

  // One function for every instruction in `LOONGARCH64_INSTRUCTION_LIST`, for example
  // `AddiD(rd, rj, imm)` for `addi.d`. The parameters are the operands in assembly order.
  // Offsets of branches and memory accesses are in bytes.

#define DEFINE_DJK(name, opcode)                          \
  void name(XRegister rd, XRegister rj, XRegister rk) {   \
    Emit32(opcode | Rd(rd) | Rj(rj) | Rk(rk));            \
  }
#define DEFINE_DJ(name, opcode) \
  void name(XRegister rd, XRegister rj) { Emit32(opcode | Rd(rd) | Rj(rj)); }
#define DEFINE_DJ_IMM(name, opcode, type, field)          \
  void name(XRegister rd, XRegister rj, type imm) {       \
    Emit32(opcode | Rd(rd) | Rj(rj) | field(imm));        \
  }
#define DEFINE_DJUk5(name, opcode) DEFINE_DJ_IMM(name, opcode, uint32_t, Uk<5>)
#define DEFINE_DJUk6(name, opcode) DEFINE_DJ_IMM(name, opcode, uint32_t, Uk<6>)
#define DEFINE_DJUk12(name, opcode) DEFINE_DJ_IMM(name, opcode, uint32_t, Uk<12>)
#define DEFINE_DJSk12(name, opcode) DEFINE_DJ_IMM(name, opcode, int32_t, Sk<12>)
#define DEFINE_DJSk16(name, opcode) DEFINE_DJ_IMM(name, opcode, int32_t, Sk<16>)
#define DEFINE_DJSk14ps2(name, opcode) DEFINE_DJ_IMM(name, opcode, int32_t, Sk14ps2)
#define DEFINE_DJSk16ps2(name, opcode) DEFINE_DJ_IMM(name, opcode, int32_t, Sk16ps2)
#define DEFINE_DJK_IMM(name, opcode, encoded_imm)                       \
  void name(XRegister rd, XRegister rj, XRegister rk, uint32_t imm) {   \
    Emit32(opcode | Rd(rd) | Rj(rj) | Rk(rk) | encoded_imm);            \
  }
#define DEFINE_DJKUa2pp1(name, opcode) DEFINE_DJK_IMM(name, opcode, Ua<2>(imm - 1u))
#define DEFINE_DJKUa2(name, opcode) DEFINE_DJK_IMM(name, opcode, Ua<2>(imm))
#define DEFINE_DJKUa3(name, opcode) DEFINE_DJK_IMM(name, opcode, Ua<3>(imm))
#define DEFINE_BIT_FIELD(name, opcode, width)                             \
  void name(XRegister rd, XRegister rj, uint32_t msb, uint32_t lsb) {     \
    DCHECK_LE(lsb, msb);                                                  \
    Emit32(opcode | Rd(rd) | Rj(rj) | Um<width>(msb) | Uk<width>(lsb));   \
  }
#define DEFINE_DJUm5Uk5(name, opcode) DEFINE_BIT_FIELD(name, opcode, 5)
#define DEFINE_DJUm6Uk6(name, opcode) DEFINE_BIT_FIELD(name, opcode, 6)
#define DEFINE_DSj20(name, opcode) \
  void name(XRegister rd, int32_t imm) { Emit32(opcode | Rd(rd) | Sj20(imm)); }
// Atomic operations. The result is undefined, or the instruction invalid, if `rd` is also an input.
#define DEFINE_DKJ(name, opcode)                          \
  void name(XRegister rd, XRegister rk, XRegister rj) {   \
    DCHECK(rd == ZERO || (rd != rk && rd != rj));         \
    Emit32(opcode | Rd(rd) | Rj(rj) | Rk(rk));            \
  }
#define DEFINE_Ud5JSk12(name, opcode)                     \
  void name(uint32_t hint, XRegister rj, int32_t imm) {   \
    Emit32(opcode | Ud<5>(hint) | Rj(rj) | Sk<12>(imm));  \
  }
#define DEFINE_Ud15(name, opcode) \
  void name(uint32_t imm) { Emit32(opcode | Ud<15>(imm)); }

#define DEFINE_JSd5k16ps2(name, opcode) \
  void name(XRegister rj, int32_t offset) { Emit32(opcode | Rj(rj) | Sd5k16ps2(offset)); }
#define DEFINE_CjSd5k16ps2(name, opcode) \
  void name(FccRegister cj, int32_t offset) { Emit32(opcode | Rj(cj) | Sd5k16ps2(offset)); }
#define DEFINE_Sd10k16ps2(name, opcode) \
  void name(int32_t offset) { Emit32(opcode | Sd10k16ps2(offset)); }
#define DEFINE_JDSk16ps2(name, opcode)                         \
  void name(XRegister rj, XRegister rd, int32_t offset) {      \
    Emit32(opcode | Rj(rj) | Rd(rd) | Sk16ps2(offset));        \
  }

#define DEFINE_FdFjFk(name, opcode)                       \
  void name(FRegister fd, FRegister fj, FRegister fk) {   \
    Emit32(opcode | Rd(fd) | Rj(fj) | Rk(fk));            \
  }
#define DEFINE_FdFjFkFa(name, opcode)                                   \
  void name(FRegister fd, FRegister fj, FRegister fk, FRegister fa) {   \
    Emit32(opcode | Rd(fd) | Rj(fj) | Rk(fk) | Ra(fa));                 \
  }
// `fd` is `fj` if the condition flag is zero, `fk` otherwise.
#define DEFINE_FdFjFkCa(name, opcode)                                     \
  void name(FRegister fd, FRegister fj, FRegister fk, FccRegister ca) {   \
    Emit32(opcode | Rd(fd) | Rj(fj) | Rk(fk) | Ra(ca));                   \
  }
#define DEFINE_CdFjFk(name, opcode)                         \
  void name(FccRegister cd, FRegister fj, FRegister fk) {   \
    Emit32(opcode | Rd(cd) | Rj(fj) | Rk(fk));              \
  }
#define DEFINE_MOVE(name, opcode, DestRegister, SrcRegister) \
  void name(DestRegister rd, SrcRegister rj) { Emit32(opcode | Rd(rd) | Rj(rj)); }
#define DEFINE_FdFj(name, opcode) DEFINE_MOVE(name, opcode, FRegister, FRegister)
#define DEFINE_FdJ(name, opcode) DEFINE_MOVE(name, opcode, FRegister, XRegister)
#define DEFINE_DFj(name, opcode) DEFINE_MOVE(name, opcode, XRegister, FRegister)
#define DEFINE_CdFj(name, opcode) DEFINE_MOVE(name, opcode, FccRegister, FRegister)
#define DEFINE_FdCj(name, opcode) DEFINE_MOVE(name, opcode, FRegister, FccRegister)
#define DEFINE_CdJ(name, opcode) DEFINE_MOVE(name, opcode, FccRegister, XRegister)
#define DEFINE_DCj(name, opcode) DEFINE_MOVE(name, opcode, XRegister, FccRegister)
// FCSR0 is the whole register, FCSR1-FCSR3 are views of its enable, flag and rounding mode fields.
#define DEFINE_Ud5J(name, opcode) \
  void name(uint32_t fcsr, XRegister rj) { Emit32(opcode | Ud<2>(fcsr) | Rj(rj)); }
#define DEFINE_DUj5(name, opcode) \
  void name(XRegister rd, uint32_t fcsr) { Emit32(opcode | Rd(rd) | Uj<2>(fcsr)); }
#define DEFINE_FdJSk12(name, opcode)                      \
  void name(FRegister fd, XRegister rj, int32_t imm) {    \
    Emit32(opcode | Rd(fd) | Rj(rj) | Sk<12>(imm));       \
  }
#define DEFINE_FdJK(name, opcode)                         \
  void name(FRegister fd, XRegister rj, XRegister rk) {   \
    Emit32(opcode | Rd(fd) | Rj(rj) | Rk(rk));            \
  }

#define DEFINE_INSTRUCTION(name, mnemonic, opcode, format) DEFINE_##format(name, opcode)
  LOONGARCH64_INSTRUCTION_LIST(DEFINE_INSTRUCTION)
#undef DEFINE_INSTRUCTION

#undef DEFINE_DJK
#undef DEFINE_DJ
#undef DEFINE_DJ_IMM
#undef DEFINE_DJUk5
#undef DEFINE_DJUk6
#undef DEFINE_DJUk12
#undef DEFINE_DJSk12
#undef DEFINE_DJSk16
#undef DEFINE_DJSk14ps2
#undef DEFINE_DJSk16ps2
#undef DEFINE_DJK_IMM
#undef DEFINE_DJKUa2pp1
#undef DEFINE_DJKUa2
#undef DEFINE_DJKUa3
#undef DEFINE_BIT_FIELD
#undef DEFINE_DJUm5Uk5
#undef DEFINE_DJUm6Uk6
#undef DEFINE_DSj20
#undef DEFINE_DKJ
#undef DEFINE_Ud5JSk12
#undef DEFINE_Ud15
#undef DEFINE_JSd5k16ps2
#undef DEFINE_CjSd5k16ps2
#undef DEFINE_Sd10k16ps2
#undef DEFINE_JDSk16ps2
#undef DEFINE_FdFjFk
#undef DEFINE_FdFjFkFa
#undef DEFINE_FdFjFkCa
#undef DEFINE_CdFjFk
#undef DEFINE_MOVE
#undef DEFINE_FdFj
#undef DEFINE_FdJ
#undef DEFINE_DFj
#undef DEFINE_CdFj
#undef DEFINE_FdCj
#undef DEFINE_CdJ
#undef DEFINE_DCj
#undef DEFINE_Ud5J
#undef DEFINE_DUj5
#undef DEFINE_FdJSk12
#undef DEFINE_FdJK

  //////////////////////////////////// Macro instructions ////////////////////////////////////

  void Nop() { Andi(ZERO, ZERO, 0u); }
  void Move(XRegister rd, XRegister rj) { Or(rd, rj, ZERO); }
  void Not(XRegister rd, XRegister rj) { Nor(rd, rj, ZERO); }
  void NegW(XRegister rd, XRegister rj) { SubW(rd, ZERO, rj); }
  void NegD(XRegister rd, XRegister rj) { SubD(rd, ZERO, rj); }
  void SextB(XRegister rd, XRegister rj) { ExtWB(rd, rj); }
  void SextH(XRegister rd, XRegister rj) { ExtWH(rd, rj); }
  void SextW(XRegister rd, XRegister rj) { AddiW(rd, rj, 0); }
  void ZextB(XRegister rd, XRegister rj) { Andi(rd, rj, 0xffu); }
  void ZextH(XRegister rd, XRegister rj) { BstrpickD(rd, rj, 15u, 0u); }
  void ZextW(XRegister rd, XRegister rj) { BstrpickD(rd, rj, 31u, 0u); }
  void Seqz(XRegister rd, XRegister rj) { Sltui(rd, rj, 1); }
  void Snez(XRegister rd, XRegister rj) { Sltu(rd, ZERO, rj); }

  void Jr(XRegister rj) { Jirl(ZERO, rj, 0); }
  void Jalr(XRegister rj) { Jirl(RA, rj, 0); }
  void Ret() { Jr(RA); }

  // Invalid instruction that triggers SIGILL: an atomic operation with the same `rd` and `rj`. This
  // is what clang emits for `__builtin_trap()`.
  void Unimp() { AmswapW(ZERO, RA, ZERO); }

  // Load a constant. Up to four instructions, two for constants that fit in 32 bits (signed).
  void Li(XRegister rd, int64_t value);

  // Add a constant.
  void AddConst32(XRegister rd, XRegister rj, int32_t value);
  void AddConst64(XRegister rd, XRegister rj, int64_t value);

  // Loads and stores with arbitrary 32-bit offsets.
  void LoadB(XRegister rd, XRegister rj, int32_t offset);
  void LoadH(XRegister rd, XRegister rj, int32_t offset);
  void LoadW(XRegister rd, XRegister rj, int32_t offset);
  void LoadD(XRegister rd, XRegister rj, int32_t offset);
  void LoadBu(XRegister rd, XRegister rj, int32_t offset);
  void LoadHu(XRegister rd, XRegister rj, int32_t offset);
  void LoadWu(XRegister rd, XRegister rj, int32_t offset);
  void StoreB(XRegister rd, XRegister rj, int32_t offset);
  void StoreH(XRegister rd, XRegister rj, int32_t offset);
  void StoreW(XRegister rd, XRegister rj, int32_t offset);
  void StoreD(XRegister rd, XRegister rj, int32_t offset);
  void FloadS(FRegister fd, XRegister rj, int32_t offset);
  void FloadD(FRegister fd, XRegister rj, int32_t offset);
  void FstoreS(FRegister fd, XRegister rj, int32_t offset);
  void FstoreD(FRegister fd, XRegister rj, int32_t offset);

  // Literal loads.
  void LoadW(XRegister rd, Literal* literal);
  void LoadWu(XRegister rd, Literal* literal);
  void LoadD(XRegister rd, Literal* literal);
  void FloadS(FRegister fd, Literal* literal);
  void FloadD(FRegister fd, Literal* literal);

  // Branches to a label. Conditional branches that cannot reach the label become an inverted branch
  // over an unconditional one, unless they are `is_bare`.
  void Beqz(XRegister rj, LoongArch64Label* label, bool is_bare = false);
  void Bnez(XRegister rj, LoongArch64Label* label, bool is_bare = false);
  void Bltz(XRegister rj, LoongArch64Label* label, bool is_bare = false);
  void Bgez(XRegister rj, LoongArch64Label* label, bool is_bare = false);
  void Blez(XRegister rj, LoongArch64Label* label, bool is_bare = false);
  void Bgtz(XRegister rj, LoongArch64Label* label, bool is_bare = false);
  void Beq(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Bne(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Blt(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Bge(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Ble(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Bgt(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Bltu(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Bgeu(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Bleu(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Bgtu(XRegister rj, XRegister rk, LoongArch64Label* label, bool is_bare = false);
  void Bceqz(FccRegister cj, LoongArch64Label* label, bool is_bare = false);
  void Bcnez(FccRegister cj, LoongArch64Label* label, bool is_bare = false);
  void B(LoongArch64Label* label);
  void Bl(LoongArch64Label* label);

  // Load the address of a label.
  void LoadLabelAddress(XRegister rd, LoongArch64Label* label);

  void Bind(Label* label) override { Bind(down_cast<LoongArch64Label*>(label)); }

  void Jump([[maybe_unused]] Label* label) override {
    UNIMPLEMENTED(FATAL) << "Do not use Jump for LoongArch64";
  }

  void Jump(LoongArch64Label* label) { B(label); }

  void Bind(LoongArch64Label* label);

  // Create a new literal with a given value.
  // NOTE: Use `Identity<>` to force the template parameter to be explicitly specified.
  template <typename T>
  Literal* NewLiteral(typename Identity<T>::type value) {
    static_assert(std::is_integral<T>::value, "T must be an integral type.");
    return NewLiteral(sizeof(value), reinterpret_cast<const uint8_t*>(&value));
  }

  // Create a new literal with the given data.
  Literal* NewLiteral(size_t size, const uint8_t* data);

  // Create a jump table for the given labels that will be emitted when finalizing.
  // When the table is emitted, offsets will be relative to the location of the table.
  // The table location is determined by the location of its label (the label precedes
  // the table data) and should be loaded using LoadLabelAddress().
  JumpTable* CreateJumpTable(ArenaVector<LoongArch64Label*>&& labels);

  // Emit slow paths queued during assembly, promote short branches to long if needed,
  // and emit branches.
  void FinalizeCode() override;

  // Returns the current location of a label.
  //
  // This function must be used instead of `LoongArch64Label::GetPosition()`
  // which returns assembler's internal data instead of an actual location.
  //
  // The location can change during branch fixup in `FinalizeCode()`. Before that,
  // the location is not final and therefore not very useful to external users,
  // so they should preferably retrieve the location only after `FinalizeCode()`.
  uint32_t GetLabelLocation(const LoongArch64Label* label) const;

  // Get the final position of a label after local fixup based on the old position
  // recorded before FinalizeCode().
  uint32_t GetAdjustedPosition(uint32_t old_position);

 private:
  // Register fields.
  static constexpr uint32_t RegisterNumber(XRegister reg) {
    DCHECK_LT(enum_cast<uint32_t>(reg), enum_cast<uint32_t>(kNumberOfXRegisters));
    return enum_cast<uint32_t>(reg);
  }
  static constexpr uint32_t RegisterNumber(FRegister reg) {
    DCHECK_LT(enum_cast<uint32_t>(reg), enum_cast<uint32_t>(kNumberOfFRegisters));
    return enum_cast<uint32_t>(reg);
  }
  static constexpr uint32_t RegisterNumber(FccRegister reg) {
    DCHECK_LT(enum_cast<uint32_t>(reg), enum_cast<uint32_t>(kNumberOfFccRegisters));
    return enum_cast<uint32_t>(reg);
  }
  template <typename Reg>
  static constexpr uint32_t Rd(Reg reg) { return RegisterNumber(reg); }
  template <typename Reg>
  static constexpr uint32_t Rj(Reg reg) { return RegisterNumber(reg) << 5; }
  template <typename Reg>
  static constexpr uint32_t Rk(Reg reg) { return RegisterNumber(reg) << 10; }
  template <typename Reg>
  static constexpr uint32_t Ra(Reg reg) { return RegisterNumber(reg) << 15; }

  // Immediate fields, see `LOONGARCH64_INSTRUCTION_LIST`.
  template <size_t kWidth>
  static constexpr uint32_t Unsigned(uint32_t imm) {
    DCHECK(IsUint<kWidth>(imm)) << imm;
    return imm;
  }
  template <size_t kWidth>
  static constexpr uint32_t Signed(int32_t imm) {
    DCHECK(IsInt<kWidth>(imm)) << imm;
    return static_cast<uint32_t>(imm) & MaxInt<uint32_t>(kWidth);
  }
  template <size_t kWidth>
  static constexpr uint32_t SignedShifted2(int32_t imm) {
    DCHECK_ALIGNED(imm, 4);
    return Signed<kWidth>(imm >> 2);
  }
  template <size_t kWidth>
  static constexpr uint32_t Ud(uint32_t imm) { return Unsigned<kWidth>(imm); }
  template <size_t kWidth>
  static constexpr uint32_t Uj(uint32_t imm) { return Unsigned<kWidth>(imm) << 5; }
  template <size_t kWidth>
  static constexpr uint32_t Uk(uint32_t imm) { return Unsigned<kWidth>(imm) << 10; }
  template <size_t kWidth>
  static constexpr uint32_t Ua(uint32_t imm) { return Unsigned<kWidth>(imm) << 15; }
  template <size_t kWidth>
  static constexpr uint32_t Um(uint32_t imm) { return Unsigned<kWidth>(imm) << 16; }
  template <size_t kWidth>
  static constexpr uint32_t Sk(int32_t imm) { return Signed<kWidth>(imm) << 10; }
  static constexpr uint32_t Sj20(int32_t imm) { return Signed<20>(imm) << 5; }
  static constexpr uint32_t Sk14ps2(int32_t imm) { return SignedShifted2<14>(imm) << 10; }
  static constexpr uint32_t Sk16ps2(int32_t imm) { return SignedShifted2<16>(imm) << 10; }
  static constexpr uint32_t Sd5k16ps2(int32_t imm) {
    uint32_t value = SignedShifted2<21>(imm);
    return ((value & 0xffffu) << 10) | (value >> 16);
  }
  static constexpr uint32_t Sd10k16ps2(int32_t imm) {
    uint32_t value = SignedShifted2<26>(imm);
    return ((value & 0xffffu) << 10) | (value >> 16);
  }

  enum BranchCondition : uint8_t {
    kCondEQ,
    kCondNE,
    kCondLT,
    kCondGE,
    kCondLTU,
    kCondGEU,
    kCondCEQZ,  // Floating point condition flag is zero.
    kCondCNEZ,  // Floating point condition flag is not zero.
    kUncond,
  };

  // Note that PC-relative literal loads are handled as pseudo branches because they need
  // to be emitted after branch relocation to use correct offsets.
  class Branch {
   public:
    enum Type : uint8_t {
      // Conditional branches that can be promoted to `kLongCondBranch`.
      kCondBranch,   // Compares two registers.
      kCondZBranch,  // Compares a register or a condition flag with zero. This has a longer range.
      // Conditional branches that cannot be promoted.
      kBareCondBranch,
      kBareCondZBranch,
      // Inverted branch over an unconditional branch.
      kLongCondBranch,

      kUncondBranch,
      kCall,

      // Label address. Can be promoted to `kLongLabel`.
      kLabel,
      kLongLabel,

      // Literals.
      kLiteral,
      kLiteralUnsigned,
      kLiteralLong,
      kLiteralFloat,
      kLiteralDouble,
    };

    static constexpr uint32_t kUnresolved = 0xffffffff;  // Unresolved target_

    struct BranchInfo {
      // Branch length in bytes.
      uint32_t length;
      // The offset in bytes of the (only) PC-relative instruction from the start of the sequence.
      uint32_t pc_offset;
      // How large (in bits) a PC-relative offset can be for a given type of branch.
      uint32_t offset_bits;
    };

    // Unconditional branch, call, label address or literal in a core register. `rd` is `ZERO` for
    // branches and calls.
    Branch(uint32_t location, uint32_t target, Type type, XRegister rd);
    // Literal in a floating point register.
    Branch(uint32_t location, uint32_t target, Type type, FRegister fd);
    // Conditional branch that compares registers.
    Branch(uint32_t location,
           uint32_t target,
           BranchCondition condition,
           XRegister rj,
           XRegister rk,
           bool is_bare);
    // Conditional branch that tests a condition flag.
    Branch(uint32_t location,
           uint32_t target,
           BranchCondition condition,
           FccRegister cj,
           bool is_bare);

    static BranchCondition OppositeCondition(BranchCondition cond);

    Type GetType() const { return type_; }
    BranchCondition GetCondition() const { return condition_; }
    XRegister GetLeftRegister() const { return enum_cast<XRegister>(left_reg_); }
    XRegister GetRightRegister() const { return enum_cast<XRegister>(right_reg_); }
    FRegister GetFRegister() const { return enum_cast<FRegister>(left_reg_); }
    FccRegister GetFccRegister() const { return enum_cast<FccRegister>(left_reg_); }
    uint32_t GetTarget() const { return target_; }
    uint32_t GetLocation() const { return location_; }
    uint32_t GetOldLocation() const { return old_location_; }
    uint32_t GetLength() const { return GetInfo(type_).length; }
    uint32_t GetOldLength() const { return GetInfo(old_type_).length; }
    uint32_t GetEndLocation() const { return GetLocation() + GetLength(); }
    uint32_t GetOldEndLocation() const { return GetOldLocation() + GetOldLength(); }
    bool IsResolved() const { return target_ != kUnresolved; }

    uint32_t NextBranchId() const { return next_branch_id_; }

    // Resolve a branch when the target is known.
    void Resolve(uint32_t target) { target_ = target; }

    // Relocate a branch by a given delta if needed due to expansion of this or another
    // branch at a given location by this delta (just changes location_ and target_).
    void Relocate(uint32_t expand_location, uint32_t delta);

    // If necessary, updates the type by promoting a short branch to a longer branch
    // based on the branch location and target. Returns the amount (in bytes) by
    // which the branch size has increased.
    uint32_t PromoteIfNeeded();

    // Returns the location of the PC-relative instruction.
    uint32_t GetOffsetLocation() const { return location_ + GetInfo(type_).pc_offset; }

    // Calculates and returns the offset ready for encoding in the branch instruction(s).
    int32_t GetOffset() const;

    // Link with the next branch
    void LinkToList(uint32_t next_branch_id) { next_branch_id_ = next_branch_id; }

   private:
    static const BranchInfo& GetInfo(Type type);

    // Whether a branch of type `type` at the current location can reach the target.
    bool CanReachTarget(Type type) const;

    // Completes branch construction by determining and recording its type.
    void InitializeType(Type type);

    uint32_t old_location_;  // Offset into assembler buffer in bytes.
    uint32_t location_;      // Offset into assembler buffer in bytes.
    uint32_t target_;        // Offset into assembler buffer in bytes.

    uint8_t left_reg_;           // Left-hand side register in conditional branches, tested
                                 // condition flag, or destination register of label addresses
                                 // and literals.
    uint8_t right_reg_;          // Right-hand side register in conditional branches.
    BranchCondition condition_;  // Condition for conditional branches.

    Type type_;      // Current type of the branch.
    Type old_type_;  // Initial type of the branch.

    // Id of the next branch bound to the same label in singly-linked zero-terminated list
    // NOTE: encoded the same way as a position in a linked Label (id + sizeof(void*))
    // Label itself is used to hold the 'head' of this list
    uint32_t next_branch_id_;
  };

  // Branch and literal fixup.

  void EmitBcond(BranchCondition cond, const Branch& branch, int32_t offset);
  void EmitBranch(const Branch& branch);
  void EmitBranches();
  void EmitJumpTables();
  void EmitLiterals();

  // Location of a label if it is already bound, `Branch::kUnresolved` otherwise.
  uint32_t GetBranchTarget(const LoongArch64Label* label) const {
    return label->IsBound() ? GetLabelLocation(label) : Branch::kUnresolved;
  }

  void FinalizeLabeledBranch(LoongArch64Label* label);
  void Bcond(LoongArch64Label* label,
             bool is_bare,
             BranchCondition condition,
             XRegister rj,
             XRegister rk);
  template <typename XRegisterOrFRegister>
  void LoadLiteral(Literal* literal, XRegisterOrFRegister rd, Branch::Type literal_type);

  Branch* GetBranch(uint32_t branch_id);
  const Branch* GetBranch(uint32_t branch_id) const;

  void ReserveJumpTableSpace();
  void PromoteBranches();
  void PatchCFI();

  // Emit data (e.g. encoded instruction or immediate) to the instruction stream.
  void Emit32(uint32_t value) {
    if (overwriting_) {
      // Branches to labels are emitted into their placeholders here.
      buffer_.Store<uint32_t>(overwrite_location_, value);
      overwrite_location_ += sizeof(uint32_t);
    } else {
      // Other instructions are simply appended at the end here.
      AssemblerBuffer::EnsureCapacity ensured(&buffer_);
      buffer_.Emit<uint32_t>(value);
    }
  }

  // Adjust base register and offset if needed for load/store with a large offset.
  void AdjustBaseAndOffset(XRegister& base, int32_t& offset, ScratchRegisterScope& srs);

  // Helper templates for loads/stores with 32-bit offsets.
  template <void (LoongArch64Assembler::*insn)(XRegister, XRegister, int32_t)>
  void LoadFromOffset(XRegister rd, XRegister rj, int32_t offset);
  template <void (LoongArch64Assembler::*insn)(XRegister, XRegister, int32_t)>
  void StoreToOffset(XRegister rd, XRegister rj, int32_t offset);
  template <void (LoongArch64Assembler::*insn)(FRegister, XRegister, int32_t)>
  void FAccessAtOffset(FRegister fd, XRegister rj, int32_t offset);

  ArenaVector<Branch> branches_;

  // For checking that we finalize the code only once.
  bool finalized_;

  // Whether appending instructions at the end of the buffer or overwriting the existing ones.
  bool overwriting_;
  // The current overwrite location.
  uint32_t overwrite_location_;

  // Use `std::deque<>` for literal labels to allow insertions at the end
  // without invalidating pointers and references to existing elements.
  ArenaDeque<Literal> literals_;
  ArenaDeque<Literal> long_literals_;  // 64-bit literals separated for alignment reasons.

  // Jump table list.
  ArenaDeque<JumpTable> jump_tables_;

  // Data for `GetAdjustedPosition()`, see the description there.
  uint32_t last_position_adjustment_;
  uint32_t last_old_position_;
  uint32_t last_branch_id_;

  uint32_t available_scratch_core_registers_;
  uint32_t available_scratch_fp_registers_;

  friend class ScratchRegisterScope;

  DISALLOW_COPY_AND_ASSIGN(LoongArch64Assembler);
};

class ScratchRegisterScope {
 public:
  explicit ScratchRegisterScope(LoongArch64Assembler* assembler)
      : assembler_(assembler),
        old_available_scratch_core_registers_(assembler->available_scratch_core_registers_),
        old_available_scratch_fp_registers_(assembler->available_scratch_fp_registers_) {}

  ~ScratchRegisterScope() {
    assembler_->available_scratch_core_registers_ = old_available_scratch_core_registers_;
    assembler_->available_scratch_fp_registers_ = old_available_scratch_fp_registers_;
  }

  // Alocate a scratch `XRegister`. There must be an available register to allocate.
  XRegister AllocateXRegister() {
    CHECK_NE(assembler_->available_scratch_core_registers_, 0u);
    // Allocate the highest available scratch register (prefer TMP(T8) over TMP2(T7)).
    uint32_t reg_num = (BitSizeOf(assembler_->available_scratch_core_registers_) - 1u) -
                       CLZ(assembler_->available_scratch_core_registers_);
    assembler_->available_scratch_core_registers_ &= ~(1u << reg_num);
    DCHECK_LT(reg_num, enum_cast<uint32_t>(kNumberOfXRegisters));
    return enum_cast<XRegister>(reg_num);
  }

  // Free a previously unavailable core register for use as a scratch register.
  // This can be an arbitrary register, not necessarly the usual `TMP` or `TMP2`.
  void FreeXRegister(XRegister reg) {
    uint32_t reg_num = enum_cast<uint32_t>(reg);
    DCHECK_LT(reg_num, enum_cast<uint32_t>(kNumberOfXRegisters));
    CHECK_EQ((1u << reg_num) & assembler_->available_scratch_core_registers_, 0u);
    assembler_->available_scratch_core_registers_ |= 1u << reg_num;
  }

  // The number of available scratch core registers.
  size_t AvailableXRegisters() {
    return POPCOUNT(assembler_->available_scratch_core_registers_);
  }

  // Make sure a core register is available for use as a scratch register.
  void IncludeXRegister(XRegister reg) {
    uint32_t reg_num = enum_cast<uint32_t>(reg);
    DCHECK_LT(reg_num, enum_cast<uint32_t>(kNumberOfXRegisters));
    assembler_->available_scratch_core_registers_ |= 1u << reg_num;
  }

  // Make sure a core register is not available for use as a scratch register.
  void ExcludeXRegister(XRegister reg) {
    uint32_t reg_num = enum_cast<uint32_t>(reg);
    DCHECK_LT(reg_num, enum_cast<uint32_t>(kNumberOfXRegisters));
    assembler_->available_scratch_core_registers_ &= ~(1u << reg_num);
  }

  // Alocate a scratch `FRegister`. There must be an available register to allocate.
  FRegister AllocateFRegister() {
    CHECK_NE(assembler_->available_scratch_fp_registers_, 0u);
    // Allocate the highest available scratch register (same as for core registers).
    uint32_t reg_num = (BitSizeOf(assembler_->available_scratch_fp_registers_) - 1u) -
                       CLZ(assembler_->available_scratch_fp_registers_);
    assembler_->available_scratch_fp_registers_ &= ~(1u << reg_num);
    DCHECK_LT(reg_num, enum_cast<uint32_t>(kNumberOfFRegisters));
    return enum_cast<FRegister>(reg_num);
  }

  // Free a previously unavailable FP register for use as a scratch register.
  // This can be an arbitrary register, not necessarly the usual `FTMP`.
  void FreeFRegister(FRegister reg) {
    uint32_t reg_num = enum_cast<uint32_t>(reg);
    DCHECK_LT(reg_num, enum_cast<uint32_t>(kNumberOfFRegisters));
    CHECK_EQ((1u << reg_num) & assembler_->available_scratch_fp_registers_, 0u);
    assembler_->available_scratch_fp_registers_ |= 1u << reg_num;
  }

  // The number of available scratch FP registers.
  size_t AvailableFRegisters() {
    return POPCOUNT(assembler_->available_scratch_fp_registers_);
  }

  // Make sure an FP register is available for use as a scratch register.
  void IncludeFRegister(FRegister reg) {
    uint32_t reg_num = enum_cast<uint32_t>(reg);
    DCHECK_LT(reg_num, enum_cast<uint32_t>(kNumberOfFRegisters));
    assembler_->available_scratch_fp_registers_ |= 1u << reg_num;
  }

  // Make sure an FP register is not available for use as a scratch register.
  void ExcludeFRegister(FRegister reg) {
    uint32_t reg_num = enum_cast<uint32_t>(reg);
    DCHECK_LT(reg_num, enum_cast<uint32_t>(kNumberOfFRegisters));
    assembler_->available_scratch_fp_registers_ &= ~(1u << reg_num);
  }

 private:
  LoongArch64Assembler* const assembler_;
  const uint32_t old_available_scratch_core_registers_;
  const uint32_t old_available_scratch_fp_registers_;

  DISALLOW_COPY_AND_ASSIGN(ScratchRegisterScope);
};

}  // namespace loongarch64
}  // namespace art

#endif  // ART_COMPILER_UTILS_LOONGARCH64_ASSEMBLER_LOONGARCH64_H_
