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

#include <sstream>
#include <string>
#include <vector>

#include "gtest/gtest.h"

namespace art {
namespace loongarch64 {

// Note: `AssemblerLoongArch64Test.Instructions` checks the output for all instructions.
class DisassemblerLoongArch64Test : public testing::Test {
 protected:
  static std::string Disassemble(const uint8_t* begin, const uint8_t* end) {
    auto print_thread_offset = [](std::ostream& os, uint32_t offset) { os << "thread+" << offset; };
    DisassemblerLoongArch64 disassembler(new DisassemblerOptions(/*absolute_addresses=*/ false,
                                                                 /*base_address=*/ begin,
                                                                 /*end_address=*/ end,
                                                                 /*can_read_literals=*/ true,
                                                                 print_thread_offset));
    std::ostringstream range_output;
    disassembler.Dump(range_output, begin, end);
    // Dumping the instructions one by one must give the same output.
    std::ostringstream output;
    for (const uint8_t* cur = begin; cur != end;) {
      size_t size = disassembler.Dump(output, cur);
      EXPECT_NE(size, 0u);
      cur += size;
    }
    EXPECT_EQ(range_output.str(), output.str());
    EXPECT_EQ(0u, disassembler.Dump(output, end));
    return output.str();
  }

  static std::string Disassemble(const std::vector<uint32_t>& code) {
    const uint8_t* begin = reinterpret_cast<const uint8_t*>(code.data());
    return Disassemble(begin, begin + code.size() * sizeof(uint32_t));
  }
};

TEST_F(DisassemblerLoongArch64Test, Instructions) {
  EXPECT_EQ("0x00000000: 001098a4\tadd.d $a0, $a1, $a2\n"
            "0x00000004: 02bffc84\taddi.w $a0, $a0, -1\n"
            "0x00000008: 03bffc84\tori $a0, $a0, 4095\n"
            "0x0000000c: 00df7ca4\tbstrpick.d $a0, $a1, 31, 31\n"
            "0x00000010: 0828a820\tfmadd.d $fa0, $fa1, $ft2, $ft9\n"
            "0x00000014: 0c2218a2\tfcmp.ceq.d $fcc2, $fa5, $fa6\n"
            "0x00000018: 0114c080\tmovgr2fcsr $fcsr0, $a0\n",
            Disassemble({0x001098a4u,
                         0x02bffc84u,
                         0x03bffc84u,
                         0x00df7ca4u,
                         0x0828a820u,
                         0x0c2218a2u,
                         0x0114c080u}));
}

TEST_F(DisassemblerLoongArch64Test, Aliases) {
  EXPECT_EQ("0x00000000: 03400000\tnop\n"
            "0x00000004: 03400004\tandi $a0, $zero, 0\n"
            "0x00000008: 001500a4\tmove $a0, $a1\n"
            "0x0000000c: 001514a4\tor $a0, $a1, $a1\n"
            "0x00000010: 4c000020\tret\n"
            "0x00000014: 4c000080\tjr $a0\n"
            "0x00000018: 4c000480\tjirl $zero, $a0, 4\n"
            "0x0000001c: 4c000081\tjirl $ra, $a0, 0\n",
            Disassemble({0x03400000u,
                         0x03400004u,
                         0x001500a4u,
                         0x001514a4u,
                         0x4c000020u,
                         0x4c000080u,
                         0x4c000480u,
                         0x4c000081u}));
}

TEST_F(DisassemblerLoongArch64Test, Targets) {
  EXPECT_EQ("0x00000000: 58001085\tbeq $a0, $a1, 16 ; 0x00000010\n"
            "0x00000004: 43fffc9f\tbeqz $a0, -4 ; 0x00000000\n"
            "0x00000008: 48000400\tbceqz $fcc0, 4 ; 0x0000000c\n"
            "0x0000000c: 53fff7ff\tb -12 ; 0x00000000\n"
            "0x00000010: 54000800\tbl 8 ; 0x00000018\n"
            "0x00000014: 18ffffe4\tpcaddi $a0, 524287 ; 0x00200010\n"
            "0x00000018: 1c000024\tpcaddu12i $a0, 1\n",
            Disassemble({0x58001085u,
                         0x43fffc9fu,
                         0x48000400u,
                         0x53fff7ffu,
                         0x54000800u,
                         0x18ffffe4u,
                         0x1c000024u}));
}

TEST_F(DisassemblerLoongArch64Test, ThreadOffsets) {
  EXPECT_EQ("0x00000000: 28c023e4\tld.d $a0, $s8, 8 ; thread+8\n"
            "0x00000004: 260403e4\tldptr.d $a0, $s8, 1024 ; thread+1024\n"
            "0x00000008: 29bfffe4\tst.w $a0, $s8, -1\n"
            "0x0000000c: 28c020a4\tld.d $a0, $a1, 8\n"
            "0x00000010: 02c023e4\taddi.d $a0, $s8, 8\n",
            Disassemble({0x28c023e4u, 0x260403e4u, 0x29bfffe4u, 0x28c020a4u, 0x02c023e4u}));
}

TEST_F(DisassemblerLoongArch64Test, Data) {
  alignas(4) static constexpr uint8_t kData[] = {
      0x00, 0x00, 0x00, 0x00,  // Zeros are not a valid instruction.
      0x84, 0xc8, 0x14, 0x01,  // $fcsr4 does not exist.
      0x00, 0x00, 0x40,        // An incomplete instruction.
  };
  EXPECT_EQ("0x00000000: 00000000\t.4byte 0x00000000\n"
            "0x00000004: 0114c884\t.4byte 0x0114c884\n"
            "0x00000008: 00      \t.byte 0\n"
            "0x00000009: 00      \t.byte 0\n"
            "0x0000000a: 40      \t.byte 64\n",
            Disassemble(kData, kData + sizeof(kData)));
  EXPECT_EQ("0x00000000: 00      \t.byte 0\n"
            "0x00000001: 00      \t.byte 0\n"
            "0x00000002: 00      \t.byte 0\n"
            "0x00000003: 0114c884\t.4byte 0x0114c884\n",
            Disassemble(kData + 1, kData + 8));
}

}  // namespace loongarch64
}  // namespace art
