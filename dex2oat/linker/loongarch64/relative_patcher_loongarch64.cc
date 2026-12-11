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

#include "relative_patcher_loongarch64.h"

#include "base/bit_utils.h"
#include "debug/method_debug_info.h"
#include "linker/linker_patch.h"

namespace art {
namespace linker {

namespace {

// The instructions of a PC-relative reference: PCALAU12I and one of the instructions that add
// the low 12 bits of the address. See `CodeGeneratorLOONGARCH64::EmitPcRelative*Placeholder()`.
constexpr uint32_t kPcalau12iMask = 0xfe000000u;
constexpr uint32_t kPcalau12i = 0x1a000000u;
constexpr uint32_t kSi12OpcodeMask = 0xffc00000u;
constexpr uint32_t kAddiD = 0x02c00000u;
constexpr uint32_t kLdWu = 0x2a800000u;
constexpr uint32_t kLdD = 0x28c00000u;

// The immediates of the placeholders, `kLinkTimeOffsetPlaceholderHigh` and `...Low` of the code
// generator.
constexpr uint32_t kPlaceholderHigh = 0x12345u;
constexpr uint32_t kPlaceholderLow = 0x678u;

constexpr uint32_t kRegMask = 0x1fu;
constexpr uint32_t kSi12Shift = 10u;
constexpr uint32_t kSi20Shift = 5u;

}  // namespace

LoongArch64RelativePatcher::LoongArch64RelativePatcher(
    [[maybe_unused]] RelativePatcherThunkProvider* thunk_provider,
    [[maybe_unused]] RelativePatcherTargetProvider* target_provider,
    [[maybe_unused]] const LoongArch64InstructionSetFeatures* features)
    : RelativePatcher() {
}

uint32_t LoongArch64RelativePatcher::ReserveSpace(
    uint32_t offset,
    [[maybe_unused]] const CompiledMethod* compiled_method,
    [[maybe_unused]] MethodReference method_ref) {
  // TODO(loongarch64): Reduce code size for AOT by using shared trampolines for slow path
  // runtime calls across the entire oat file. These need space reserved here.
  return offset;
}

uint32_t LoongArch64RelativePatcher::ReserveSpaceEnd(uint32_t offset) {
  // TODO(loongarch64): See `ReserveSpace()`.
  return offset;
}

uint32_t LoongArch64RelativePatcher::WriteThunks([[maybe_unused]] OutputStream* out,
                                                 uint32_t offset) {
  // TODO(loongarch64): See `ReserveSpace()`.
  return offset;
}

void LoongArch64RelativePatcher::PatchCall([[maybe_unused]] std::vector<uint8_t>* code,
                                           [[maybe_unused]] uint32_t literal_offset,
                                           [[maybe_unused]] uint32_t patch_offset,
                                           [[maybe_unused]] uint32_t target_offset) {
  // Direct calls are currently not used on any architecture.
  UNIMPLEMENTED(FATAL) << "Unsupported direct call.";
}

void LoongArch64RelativePatcher::PatchPcRelativeReference(std::vector<uint8_t>* code,
                                                          const LinkerPatch& patch,
                                                          uint32_t patch_offset,
                                                          uint32_t target_offset) {
  DCHECK_ALIGNED(patch_offset, 4u);
  DCHECK_ALIGNED(target_offset, 4u);
  uint32_t literal_offset = patch.LiteralOffset();
  uint32_t insn = GetInsn(code, literal_offset);
  uint32_t pc_insn_offset = patch.PcInsnOffset();
  if (literal_offset == pc_insn_offset) {
    // PCALAU12I adds its immediate, shifted left by 12, to the address of its own 4 KiB page. The
    // offsets are relative to the start of the oat data, which is mapped at a page boundary, so
    // they have the same position in a page as the addresses.
    CHECK_EQ(insn & ~kRegMask, kPcalau12i | (kPlaceholderHigh << kSi20Shift))
        << "literal offset: " << literal_offset << ", insn: 0x" << std::hex << insn;
    uint32_t pc_offset = patch_offset - literal_offset + pc_insn_offset;
    uint32_t page_disp = target_offset - (pc_offset & ~0xfffu);
    insn = PatchPcalau12i(insn, page_disp);
  } else {
    uint32_t opcode = insn & kSi12OpcodeMask;
    CHECK(opcode == kAddiD || opcode == kLdWu || opcode == kLdD)
        << "insn: 0x" << std::hex << insn << ", type: " << patch.GetType();
    CHECK_EQ((insn >> kSi12Shift) & 0xfffu, kPlaceholderLow) << "insn: 0x" << std::hex << insn;
    // The base register must be the destination of the PCALAU12I.
    uint32_t pcalau12i = GetInsn(code, pc_insn_offset);
    DCHECK_EQ(pcalau12i & kPcalau12iMask, kPcalau12i) << "insn: 0x" << std::hex << pcalau12i;
    DCHECK_EQ(pcalau12i & kRegMask, (insn >> 5) & kRegMask)
        << "insns: 0x" << std::hex << pcalau12i << ", 0x" << insn;
    // The instruction sign-extends the low 12 bits. `PatchPcalau12i()` compensates for that.
    uint32_t si12 = target_offset & 0xfffu;
    insn = (insn & ~(0xfffu << kSi12Shift)) | (si12 << kSi12Shift);
  }
  SetInsn(code, literal_offset, insn);
}

void LoongArch64RelativePatcher::PatchEntrypointCall([[maybe_unused]] std::vector<uint8_t>* code,
                                                     [[maybe_unused]] const LinkerPatch& patch,
                                                     [[maybe_unused]] uint32_t patch_offset) {
  // TODO(loongarch64): See `ReserveSpace()`.
  UNIMPLEMENTED(FATAL) << "Shared entrypoint trampolines are not implemented.";
}

void LoongArch64RelativePatcher::PatchBakerReadBarrierBranch(
    [[maybe_unused]] std::vector<uint8_t>* code,
    [[maybe_unused]] const LinkerPatch& patch,
    [[maybe_unused]] uint32_t patch_offset) {
  // The code generator does not use Baker read barrier thunks with introspection.
  UNIMPLEMENTED(FATAL) << "Baker read barrier branches are not used on loongarch64.";
}

std::vector<debug::MethodDebugInfo> LoongArch64RelativePatcher::GenerateThunkDebugInfo(
    [[maybe_unused]] uint32_t executable_offset) {
  // TODO(loongarch64): See `ReserveSpace()`.
  return {};
}

uint32_t LoongArch64RelativePatcher::PatchPcalau12i(uint32_t pcalau12i, uint32_t page_disp) {
  // `page_disp` is the distance from the page of the PCALAU12I to the target. The low 12 bits of
  // the target are added with sign extension, so round to the nearest page. The result must fit
  // in 20 signed bits, that is, the target must be within 2 GiB.
  int64_t disp = static_cast<int32_t>(page_disp);
  int64_t pages = (disp + 0x800) >> 12;
  DCHECK(IsInt<20>(pages)) << "page displacement: 0x" << std::hex << page_disp;
  uint32_t si20 = static_cast<uint32_t>(pages) & 0xfffffu;
  return (pcalau12i & ~(0xfffffu << kSi20Shift)) | (si20 << kSi20Shift);
}

void LoongArch64RelativePatcher::SetInsn(std::vector<uint8_t>* code,
                                         uint32_t offset,
                                         uint32_t value) {
  DCHECK_LE(offset + 4u, code->size());
  DCHECK_ALIGNED(offset, 4u);
  uint8_t* addr = &(*code)[offset];
  addr[0] = (value >> 0) & 0xff;
  addr[1] = (value >> 8) & 0xff;
  addr[2] = (value >> 16) & 0xff;
  addr[3] = (value >> 24) & 0xff;
}

uint32_t LoongArch64RelativePatcher::GetInsn(ArrayRef<const uint8_t> code, uint32_t offset) {
  DCHECK_LE(offset + 4u, code.size());
  DCHECK_ALIGNED(offset, 4u);
  const uint8_t* addr = &code[offset];
  return
      (static_cast<uint32_t>(addr[0]) << 0) +
      (static_cast<uint32_t>(addr[1]) << 8) +
      (static_cast<uint32_t>(addr[2]) << 16)+
      (static_cast<uint32_t>(addr[3]) << 24);
}

template <typename Alloc>
uint32_t LoongArch64RelativePatcher::GetInsn(std::vector<uint8_t, Alloc>* code, uint32_t offset) {
  return GetInsn(ArrayRef<const uint8_t>(*code), offset);
}

}  // namespace linker
}  // namespace art
