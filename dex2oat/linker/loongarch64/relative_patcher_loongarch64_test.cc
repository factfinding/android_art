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

#include "linker/linker_patch.h"
#include "linker/relative_patcher_test.h"

namespace art {
namespace linker {

class LoongArch64RelativePatcherTest : public RelativePatcherTest {
 public:
  LoongArch64RelativePatcherTest()
      : RelativePatcherTest(InstructionSet::kLoongArch64, "default") { }

 protected:
  static constexpr uint32_t kNopInsn = 0x03400000u;  // ANDI $zero, $zero, 0

  // The placeholders of the code generator: PCALAU12I rd, 0x12345 and the low instruction with
  // the immediate 0x678.
  static constexpr uint32_t kPcalau12iPlaceholder = 0x1a000000u | (0x12345u << 5);
  static constexpr uint32_t kLowPlaceholderImm = 0x678u << 10;
  static constexpr uint32_t kAddiD = 0x02c00000u;
  static constexpr uint32_t kLdWu = 0x2a800000u;
  static constexpr uint32_t kLdD = 0x28c00000u;

  static constexpr uint32_t kA0 = 4u;
  static constexpr uint32_t kA1 = 5u;
  static constexpr uint32_t kT8 = 20u;

  static void PushBackInsn(std::vector<uint8_t>* code, uint32_t insn) {
    const uint8_t insn_code[] = {
        static_cast<uint8_t>(insn),
        static_cast<uint8_t>(insn >> 8),
        static_cast<uint8_t>(insn >> 16),
        static_cast<uint8_t>(insn >> 24),
    };
    code->insert(code->end(), insn_code, insn_code + sizeof(insn_code));
  }

  static uint32_t ReadInsn(ArrayRef<const uint8_t> code, size_t offset) {
    return static_cast<uint32_t>(code[offset]) |
           (static_cast<uint32_t>(code[offset + 1u]) << 8) |
           (static_cast<uint32_t>(code[offset + 2u]) << 16) |
           (static_cast<uint32_t>(code[offset + 3u]) << 24);
  }

  uint32_t GetMethodOffset(uint32_t method_idx) {
    auto result = method_offset_map_.FindMethodOffset(MethodRef(method_idx));
    CHECK(result.first);
    CHECK_ALIGNED(result.second, 4u);
    return result.second;
  }

  // `start_nops` NOPs, the PCALAU12I, `mid_nops` NOPs and the instruction that uses its result.
  static std::vector<uint8_t> GenCode(size_t start_nops,
                                      size_t mid_nops,
                                      uint32_t pcalau12i,
                                      uint32_t use_insn) {
    std::vector<uint8_t> code;
    for (size_t i = 0; i != start_nops; ++i) {
      PushBackInsn(&code, kNopInsn);
    }
    PushBackInsn(&code, pcalau12i);
    for (size_t i = 0; i != mid_nops; ++i) {
      PushBackInsn(&code, kNopInsn);
    }
    PushBackInsn(&code, use_insn);
    return code;
  }

  // Link a method with a PC-relative reference to `target_offset` and check the linked code by
  // computing the address that the two instructions produce. `make_patch` creates the patches.
  template <typename MakePatch>
  void TestReference(size_t start_nops,
                     size_t mid_nops,
                     uint32_t use_opcode,
                     uint32_t target_offset,
                     MakePatch make_patch) {
    uint32_t base_reg = kT8;
    uint32_t dest_reg = (use_opcode == kLdD) ? kA1 : kA0;
    uint32_t pcalau12i = kPcalau12iPlaceholder | base_reg;
    uint32_t use_insn = use_opcode | kLowPlaceholderImm | (base_reg << 5) | dest_reg;
    std::vector<uint8_t> code = GenCode(start_nops, mid_nops, pcalau12i, use_insn);
    uint32_t pcalau12i_offset = start_nops * 4u;
    uint32_t use_offset = pcalau12i_offset + 4u + mid_nops * 4u;
    const LinkerPatch patches[] = {
        make_patch(pcalau12i_offset, pcalau12i_offset),
        make_patch(use_offset, pcalau12i_offset),
    };
    AddCompiledMethod(MethodRef(1u),
                      ArrayRef<const uint8_t>(code),
                      ArrayRef<const LinkerPatch>(patches));
    Link();

    uint32_t method_offset = GetMethodOffset(1u);
    ASSERT_LE(method_offset + code.size(), output_.size());
    ArrayRef<const uint8_t> linked(&output_[method_offset], code.size());
    // Only the immediates of the two instructions change.
    for (size_t offset = 0; offset != code.size(); offset += 4u) {
      uint32_t insn = ReadInsn(linked, offset);
      if (offset == pcalau12i_offset) {
        ASSERT_EQ(insn & 0xfe00001fu, pcalau12i & 0xfe00001fu) << std::hex << insn;
      } else if (offset == use_offset) {
        ASSERT_EQ(insn & 0xffc003ffu, use_insn & 0xffc003ffu) << std::hex << insn;
      } else {
        ASSERT_EQ(insn, kNopInsn);
      }
    }
    // PCALAU12I: rd = (pc & ~0xfff) + (si20 << 12), then add the sign-extended si12. The offsets
    // stand for addresses, modulo 2^32, because the oat data starts at a page boundary.
    uint32_t hi = ReadInsn(linked, pcalau12i_offset);
    uint32_t lo = ReadInsn(linked, use_offset);
    int32_t si20 = static_cast<int32_t>(((hi >> 5) & 0xfffffu) << 12) >> 12;
    int32_t si12 = static_cast<int32_t>(((lo >> 10) & 0xfffu) << 20) >> 20;
    uint32_t pc = method_offset + pcalau12i_offset;
    uint32_t address = (pc & ~0xfffu) + (static_cast<uint32_t>(si20) << 12) +
                       static_cast<uint32_t>(si12);
    EXPECT_EQ(address, target_offset)
        << std::hex << "pc: 0x" << pc << ", insns: 0x" << hi << ", 0x" << lo;
  }

  void TestString(size_t start_nops, size_t mid_nops, uint32_t string_offset) {
    constexpr uint32_t kStringIndex = 1u;
    string_index_to_offset_map_.Put(kStringIndex, string_offset);
    auto make_patch = [](uint32_t literal, uint32_t pc) {
      return LinkerPatch::RelativeStringPatch(literal, nullptr, pc, kStringIndex);
    };
    TestReference(start_nops, mid_nops, kAddiD, string_offset, make_patch);
  }

  void TestStringBss(size_t start_nops, size_t mid_nops, uint32_t bss_begin, uint32_t entry) {
    constexpr uint32_t kStringIndex = 1u;
    string_index_to_offset_map_.Put(kStringIndex, entry);
    bss_begin_ = bss_begin;
    auto make_patch = [](uint32_t literal, uint32_t pc) {
      return LinkerPatch::StringBssEntryPatch(literal, nullptr, pc, kStringIndex);
    };
    TestReference(start_nops, mid_nops, kLdWu, bss_begin + entry, make_patch);
  }

  void TestMethodBss(size_t start_nops, size_t mid_nops, uint32_t bss_begin, uint32_t entry) {
    constexpr uint32_t kMethodIndex = 100u;
    method_index_to_offset_map_.Put(kMethodIndex, entry);
    bss_begin_ = bss_begin;
    auto make_patch = [](uint32_t literal, uint32_t pc) {
      return LinkerPatch::MethodBssEntryPatch(literal, nullptr, pc, kMethodIndex);
    };
    TestReference(start_nops, mid_nops, kLdD, bss_begin + entry, make_patch);
  }
};

// Targets on both sides of a page and of the point where the low 12 bits become negative,
// forwards and backwards, up to almost 2 GiB away.
static constexpr uint32_t kTargets[] = {
    0x12345678u, -0x12345678u, 0x123457fcu, 0x12345800u, 0x12345ffcu, 0x12346000u,
    0x7fff0000u, 0x80001000u, 0x00004000u, 0x00004ffcu,
};

TEST_F(LoongArch64RelativePatcherTest, StringReference) {
  for (size_t start_nops : {0u, 1u, 2u, 3u, 1023u, 1024u}) {
    for (size_t mid_nops : {0u, 1u, 5u}) {
      for (uint32_t string_offset : kTargets) {
        Reset();
        TestString(start_nops, mid_nops, string_offset);
      }
    }
  }
}

TEST_F(LoongArch64RelativePatcherTest, StringBssEntry) {
  for (size_t start_nops : {0u, 1u, 2u, 3u, 1023u, 1024u}) {
    for (size_t mid_nops : {0u, 1u, 5u}) {
      for (uint32_t bss_begin : {0x12345678u, -0x12345678u, 0x10000000u, 0x12345000u}) {
        for (uint32_t entry : {0x1234u, 0x4444u, 0x37fcu, 0x3800u}) {
          Reset();
          TestStringBss(start_nops, mid_nops, bss_begin, entry);
        }
      }
    }
  }
}

TEST_F(LoongArch64RelativePatcherTest, MethodBssEntry) {
  for (size_t start_nops : {0u, 1u, 2u, 3u, 1023u, 1024u}) {
    for (size_t mid_nops : {0u, 1u, 5u}) {
      for (uint32_t bss_begin : {0x12345678u, -0x12345678u, 0x10000000u, 0x12345000u}) {
        for (uint32_t entry : {0x1234u, 0x4444u, 0x37f8u, 0x3800u}) {
          Reset();
          TestMethodBss(start_nops, mid_nops, bss_begin, entry);
        }
      }
    }
  }
}

}  // namespace linker
}  // namespace art
