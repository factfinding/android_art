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

#ifndef ART_RUNTIME_ARCH_LOONGARCH64_INSTRUCTION_LIST_LOONGARCH64_H_
#define ART_RUNTIME_ARCH_LOONGARCH64_INSTRUCTION_LIST_LOONGARCH64_H_

// The instructions that the assembler can emit and the disassembler can print. This header has no
// dependencies, so that the disassembler does not depend on libart.
//
// V(name, mnemonic, opcode, format)
//
// The opcode is the encoding with all operands zero. The format names the operands in the order in
// which they are written in assembly, with the notation of the LoongArch opcode database
// (https://github.com/loongson-community/loongarch-opcodes):
//   D, J, K          general purpose register at bit 0, 5 and 10
//   Fd, Fj, Fk, Fa   floating point register at bit 0, 5, 10 and 15
//   Cd, Cj, Ca       floating point condition flag at bit 0, 5 and 15
//   S, U             signed or unsigned immediate, followed by the position (d, j, k, a or m for
//                    bit 0, 5, 10, 15 or 16) and the width of its parts, the most significant part
//                    first
//   ps2              the operand is the immediate shifted left by 2
//   pp1              the operand is the immediate plus 1
#define LOONGARCH64_INSTRUCTION_LIST(V) \
  /* Integer arithmetic and logic. */                                                              \
  V(AddW, "add.w", 0x00100000, DJK)                                                                \
  V(AddD, "add.d", 0x00108000, DJK)                                                                \
  V(SubW, "sub.w", 0x00110000, DJK)                                                                \
  V(SubD, "sub.d", 0x00118000, DJK)                                                                \
  V(Slt, "slt", 0x00120000, DJK)                                                                   \
  V(Sltu, "sltu", 0x00128000, DJK)                                                                 \
  V(Maskeqz, "maskeqz", 0x00130000, DJK)                                                           \
  V(Masknez, "masknez", 0x00138000, DJK)                                                           \
  V(Nor, "nor", 0x00140000, DJK)                                                                   \
  V(And, "and", 0x00148000, DJK)                                                                   \
  V(Or, "or", 0x00150000, DJK)                                                                     \
  V(Xor, "xor", 0x00158000, DJK)                                                                   \
  V(Orn, "orn", 0x00160000, DJK)                                                                   \
  V(Andn, "andn", 0x00168000, DJK)                                                                 \
  V(SllW, "sll.w", 0x00170000, DJK)                                                                \
  V(SrlW, "srl.w", 0x00178000, DJK)                                                                \
  V(SraW, "sra.w", 0x00180000, DJK)                                                                \
  V(SllD, "sll.d", 0x00188000, DJK)                                                                \
  V(SrlD, "srl.d", 0x00190000, DJK)                                                                \
  V(SraD, "sra.d", 0x00198000, DJK)                                                                \
  V(RotrW, "rotr.w", 0x001b0000, DJK)                                                              \
  V(RotrD, "rotr.d", 0x001b8000, DJK)                                                              \
  V(MulW, "mul.w", 0x001c0000, DJK)                                                                \
  V(MulhW, "mulh.w", 0x001c8000, DJK)                                                              \
  V(MulhWu, "mulh.wu", 0x001d0000, DJK)                                                            \
  V(MulD, "mul.d", 0x001d8000, DJK)                                                                \
  V(MulhD, "mulh.d", 0x001e0000, DJK)                                                              \
  V(MulhDu, "mulh.du", 0x001e8000, DJK)                                                            \
  V(MulwDW, "mulw.d.w", 0x001f0000, DJK)                                                           \
  V(MulwDWu, "mulw.d.wu", 0x001f8000, DJK)                                                         \
  V(DivW, "div.w", 0x00200000, DJK)                                                                \
  V(ModW, "mod.w", 0x00208000, DJK)                                                                \
  V(DivWu, "div.wu", 0x00210000, DJK)                                                              \
  V(ModWu, "mod.wu", 0x00218000, DJK)                                                              \
  V(DivD, "div.d", 0x00220000, DJK)                                                                \
  V(ModD, "mod.d", 0x00228000, DJK)                                                                \
  V(DivDu, "div.du", 0x00230000, DJK)                                                              \
  V(ModDu, "mod.du", 0x00238000, DJK)                                                              \
  V(CrcWBW, "crc.w.b.w", 0x00240000, DJK)                                                          \
  V(CrcWHW, "crc.w.h.w", 0x00248000, DJK)                                                          \
  V(CrcWWW, "crc.w.w.w", 0x00250000, DJK)                                                          \
  V(CrcWDW, "crc.w.d.w", 0x00258000, DJK)                                                          \
  V(CrccWBW, "crcc.w.b.w", 0x00260000, DJK)                                                        \
  V(CrccWHW, "crcc.w.h.w", 0x00268000, DJK)                                                        \
  V(CrccWWW, "crcc.w.w.w", 0x00270000, DJK)                                                        \
  V(CrccWDW, "crcc.w.d.w", 0x00278000, DJK)                                                        \
  V(AlslW, "alsl.w", 0x00040000, DJKUa2pp1)                                                        \
  V(AlslWu, "alsl.wu", 0x00060000, DJKUa2pp1)                                                      \
  V(AlslD, "alsl.d", 0x002c0000, DJKUa2pp1)                                                        \
  V(BytepickW, "bytepick.w", 0x00080000, DJKUa2)                                                   \
  V(BytepickD, "bytepick.d", 0x000c0000, DJKUa3)                                                   \
  V(Slti, "slti", 0x02000000, DJSk12)                                                              \
  V(Sltui, "sltui", 0x02400000, DJSk12)                                                            \
  V(AddiW, "addi.w", 0x02800000, DJSk12)                                                           \
  V(AddiD, "addi.d", 0x02c00000, DJSk12)                                                           \
  V(Lu52iD, "lu52i.d", 0x03000000, DJSk12)                                                         \
  V(Andi, "andi", 0x03400000, DJUk12)                                                              \
  V(Ori, "ori", 0x03800000, DJUk12)                                                                \
  V(Xori, "xori", 0x03c00000, DJUk12)                                                              \
  V(Addu16iD, "addu16i.d", 0x10000000, DJSk16)                                                     \
  V(Lu12iW, "lu12i.w", 0x14000000, DSj20)                                                          \
  V(Lu32iD, "lu32i.d", 0x16000000, DSj20)                                                          \
  V(Pcaddi, "pcaddi", 0x18000000, DSj20)                                                           \
  V(Pcalau12i, "pcalau12i", 0x1a000000, DSj20)                                                     \
  V(Pcaddu12i, "pcaddu12i", 0x1c000000, DSj20)                                                     \
  V(Pcaddu18i, "pcaddu18i", 0x1e000000, DSj20)                                                     \
  /* Shifts by constants and bit manipulation. */                                                  \
  V(SlliW, "slli.w", 0x00408000, DJUk5)                                                            \
  V(SlliD, "slli.d", 0x00410000, DJUk6)                                                            \
  V(SrliW, "srli.w", 0x00448000, DJUk5)                                                            \
  V(SrliD, "srli.d", 0x00450000, DJUk6)                                                            \
  V(SraiW, "srai.w", 0x00488000, DJUk5)                                                            \
  V(SraiD, "srai.d", 0x00490000, DJUk6)                                                            \
  V(RotriW, "rotri.w", 0x004c8000, DJUk5)                                                          \
  V(RotriD, "rotri.d", 0x004d0000, DJUk6)                                                          \
  V(BstrinsW, "bstrins.w", 0x00600000, DJUm5Uk5)                                                   \
  V(BstrpickW, "bstrpick.w", 0x00608000, DJUm5Uk5)                                                 \
  V(BstrinsD, "bstrins.d", 0x00800000, DJUm6Uk6)                                                   \
  V(BstrpickD, "bstrpick.d", 0x00c00000, DJUm6Uk6)                                                 \
  V(CloW, "clo.w", 0x00001000, DJ)                                                                 \
  V(ClzW, "clz.w", 0x00001400, DJ)                                                                 \
  V(CtoW, "cto.w", 0x00001800, DJ)                                                                 \
  V(CtzW, "ctz.w", 0x00001c00, DJ)                                                                 \
  V(CloD, "clo.d", 0x00002000, DJ)                                                                 \
  V(ClzD, "clz.d", 0x00002400, DJ)                                                                 \
  V(CtoD, "cto.d", 0x00002800, DJ)                                                                 \
  V(CtzD, "ctz.d", 0x00002c00, DJ)                                                                 \
  V(Revb2h, "revb.2h", 0x00003000, DJ)                                                             \
  V(Revb4h, "revb.4h", 0x00003400, DJ)                                                             \
  V(Revb2w, "revb.2w", 0x00003800, DJ)                                                             \
  V(RevbD, "revb.d", 0x00003c00, DJ)                                                               \
  V(Revh2w, "revh.2w", 0x00004000, DJ)                                                             \
  V(RevhD, "revh.d", 0x00004400, DJ)                                                               \
  V(Bitrev4b, "bitrev.4b", 0x00004800, DJ)                                                         \
  V(Bitrev8b, "bitrev.8b", 0x00004c00, DJ)                                                         \
  V(BitrevW, "bitrev.w", 0x00005000, DJ)                                                           \
  V(BitrevD, "bitrev.d", 0x00005400, DJ)                                                           \
  V(ExtWH, "ext.w.h", 0x00005800, DJ)                                                              \
  V(ExtWB, "ext.w.b", 0x00005c00, DJ)                                                              \
  /* Loads and stores. */                                                                          \
  V(LdB, "ld.b", 0x28000000, DJSk12)                                                               \
  V(LdH, "ld.h", 0x28400000, DJSk12)                                                               \
  V(LdW, "ld.w", 0x28800000, DJSk12)                                                               \
  V(LdD, "ld.d", 0x28c00000, DJSk12)                                                               \
  V(LdBu, "ld.bu", 0x2a000000, DJSk12)                                                             \
  V(LdHu, "ld.hu", 0x2a400000, DJSk12)                                                             \
  V(LdWu, "ld.wu", 0x2a800000, DJSk12)                                                             \
  V(StB, "st.b", 0x29000000, DJSk12)                                                               \
  V(StH, "st.h", 0x29400000, DJSk12)                                                               \
  V(StW, "st.w", 0x29800000, DJSk12)                                                               \
  V(StD, "st.d", 0x29c00000, DJSk12)                                                               \
  V(LdxB, "ldx.b", 0x38000000, DJK)                                                                \
  V(LdxH, "ldx.h", 0x38040000, DJK)                                                                \
  V(LdxW, "ldx.w", 0x38080000, DJK)                                                                \
  V(LdxD, "ldx.d", 0x380c0000, DJK)                                                                \
  V(LdxBu, "ldx.bu", 0x38200000, DJK)                                                              \
  V(LdxHu, "ldx.hu", 0x38240000, DJK)                                                              \
  V(LdxWu, "ldx.wu", 0x38280000, DJK)                                                              \
  V(StxB, "stx.b", 0x38100000, DJK)                                                                \
  V(StxH, "stx.h", 0x38140000, DJK)                                                                \
  V(StxW, "stx.w", 0x38180000, DJK)                                                                \
  V(StxD, "stx.d", 0x381c0000, DJK)                                                                \
  V(LdptrW, "ldptr.w", 0x24000000, DJSk14ps2)                                                      \
  V(LdptrD, "ldptr.d", 0x26000000, DJSk14ps2)                                                      \
  V(StptrW, "stptr.w", 0x25000000, DJSk14ps2)                                                      \
  V(StptrD, "stptr.d", 0x27000000, DJSk14ps2)                                                      \
  V(Preld, "preld", 0x2ac00000, Ud5JSk12)                                                          \
  V(FldS, "fld.s", 0x2b000000, FdJSk12)                                                            \
  V(FldD, "fld.d", 0x2b800000, FdJSk12)                                                            \
  V(FstS, "fst.s", 0x2b400000, FdJSk12)                                                            \
  V(FstD, "fst.d", 0x2bc00000, FdJSk12)                                                            \
  V(FldxS, "fldx.s", 0x38300000, FdJK)                                                             \
  V(FldxD, "fldx.d", 0x38340000, FdJK)                                                             \
  V(FstxS, "fstx.s", 0x38380000, FdJK)                                                             \
  V(FstxD, "fstx.d", 0x383c0000, FdJK)                                                             \
  /* Atomic operations and barriers. The `_db` variants are full barriers. */                      \
  V(LlW, "ll.w", 0x20000000, DJSk14ps2)                                                            \
  V(LlD, "ll.d", 0x22000000, DJSk14ps2)                                                            \
  V(ScW, "sc.w", 0x21000000, DJSk14ps2)                                                            \
  V(ScD, "sc.d", 0x23000000, DJSk14ps2)                                                            \
  V(AmswapW, "amswap.w", 0x38600000, DKJ)                                                          \
  V(AmswapD, "amswap.d", 0x38608000, DKJ)                                                          \
  V(AmaddW, "amadd.w", 0x38610000, DKJ)                                                            \
  V(AmaddD, "amadd.d", 0x38618000, DKJ)                                                            \
  V(AmandW, "amand.w", 0x38620000, DKJ)                                                            \
  V(AmandD, "amand.d", 0x38628000, DKJ)                                                            \
  V(AmorW, "amor.w", 0x38630000, DKJ)                                                              \
  V(AmorD, "amor.d", 0x38638000, DKJ)                                                              \
  V(AmxorW, "amxor.w", 0x38640000, DKJ)                                                            \
  V(AmxorD, "amxor.d", 0x38648000, DKJ)                                                            \
  V(AmmaxW, "ammax.w", 0x38650000, DKJ)                                                            \
  V(AmmaxD, "ammax.d", 0x38658000, DKJ)                                                            \
  V(AmminW, "ammin.w", 0x38660000, DKJ)                                                            \
  V(AmminD, "ammin.d", 0x38668000, DKJ)                                                            \
  V(AmmaxWu, "ammax.wu", 0x38670000, DKJ)                                                          \
  V(AmmaxDu, "ammax.du", 0x38678000, DKJ)                                                          \
  V(AmminWu, "ammin.wu", 0x38680000, DKJ)                                                          \
  V(AmminDu, "ammin.du", 0x38688000, DKJ)                                                          \
  V(AmswapDbW, "amswap_db.w", 0x38690000, DKJ)                                                     \
  V(AmswapDbD, "amswap_db.d", 0x38698000, DKJ)                                                     \
  V(AmaddDbW, "amadd_db.w", 0x386a0000, DKJ)                                                       \
  V(AmaddDbD, "amadd_db.d", 0x386a8000, DKJ)                                                       \
  V(AmandDbW, "amand_db.w", 0x386b0000, DKJ)                                                       \
  V(AmandDbD, "amand_db.d", 0x386b8000, DKJ)                                                       \
  V(AmorDbW, "amor_db.w", 0x386c0000, DKJ)                                                         \
  V(AmorDbD, "amor_db.d", 0x386c8000, DKJ)                                                         \
  V(AmxorDbW, "amxor_db.w", 0x386d0000, DKJ)                                                       \
  V(AmxorDbD, "amxor_db.d", 0x386d8000, DKJ)                                                       \
  V(AmmaxDbW, "ammax_db.w", 0x386e0000, DKJ)                                                       \
  V(AmmaxDbD, "ammax_db.d", 0x386e8000, DKJ)                                                       \
  V(AmminDbW, "ammin_db.w", 0x386f0000, DKJ)                                                       \
  V(AmminDbD, "ammin_db.d", 0x386f8000, DKJ)                                                       \
  V(AmmaxDbWu, "ammax_db.wu", 0x38700000, DKJ)                                                     \
  V(AmmaxDbDu, "ammax_db.du", 0x38708000, DKJ)                                                     \
  V(AmminDbWu, "ammin_db.wu", 0x38710000, DKJ)                                                     \
  V(AmminDbDu, "ammin_db.du", 0x38718000, DKJ)                                                     \
  V(Dbar, "dbar", 0x38720000, Ud15)                                                                \
  V(Ibar, "ibar", 0x38728000, Ud15)                                                                \
  /* Branches. */                                                                                  \
  V(Beqz, "beqz", 0x40000000, JSd5k16ps2)                                                          \
  V(Bnez, "bnez", 0x44000000, JSd5k16ps2)                                                          \
  V(Bceqz, "bceqz", 0x48000000, CjSd5k16ps2)                                                       \
  V(Bcnez, "bcnez", 0x48000100, CjSd5k16ps2)                                                       \
  V(Jirl, "jirl", 0x4c000000, DJSk16ps2)                                                           \
  V(B, "b", 0x50000000, Sd10k16ps2)                                                                \
  V(Bl, "bl", 0x54000000, Sd10k16ps2)                                                              \
  V(Beq, "beq", 0x58000000, JDSk16ps2)                                                             \
  V(Bne, "bne", 0x5c000000, JDSk16ps2)                                                             \
  V(Blt, "blt", 0x60000000, JDSk16ps2)                                                             \
  V(Bge, "bge", 0x64000000, JDSk16ps2)                                                             \
  V(Bltu, "bltu", 0x68000000, JDSk16ps2)                                                           \
  V(Bgeu, "bgeu", 0x6c000000, JDSk16ps2)                                                           \
  /* Floating point arithmetic. */                                                                 \
  V(FaddS, "fadd.s", 0x01008000, FdFjFk)                                                           \
  V(FaddD, "fadd.d", 0x01010000, FdFjFk)                                                           \
  V(FsubS, "fsub.s", 0x01028000, FdFjFk)                                                           \
  V(FsubD, "fsub.d", 0x01030000, FdFjFk)                                                           \
  V(FmulS, "fmul.s", 0x01048000, FdFjFk)                                                           \
  V(FmulD, "fmul.d", 0x01050000, FdFjFk)                                                           \
  V(FdivS, "fdiv.s", 0x01068000, FdFjFk)                                                           \
  V(FdivD, "fdiv.d", 0x01070000, FdFjFk)                                                           \
  V(FmaxS, "fmax.s", 0x01088000, FdFjFk)                                                           \
  V(FmaxD, "fmax.d", 0x01090000, FdFjFk)                                                           \
  V(FminS, "fmin.s", 0x010a8000, FdFjFk)                                                           \
  V(FminD, "fmin.d", 0x010b0000, FdFjFk)                                                           \
  V(FmaxaS, "fmaxa.s", 0x010c8000, FdFjFk)                                                         \
  V(FmaxaD, "fmaxa.d", 0x010d0000, FdFjFk)                                                         \
  V(FminaS, "fmina.s", 0x010e8000, FdFjFk)                                                         \
  V(FminaD, "fmina.d", 0x010f0000, FdFjFk)                                                         \
  V(FscalebS, "fscaleb.s", 0x01108000, FdFjFk)                                                     \
  V(FscalebD, "fscaleb.d", 0x01110000, FdFjFk)                                                     \
  V(FcopysignS, "fcopysign.s", 0x01128000, FdFjFk)                                                 \
  V(FcopysignD, "fcopysign.d", 0x01130000, FdFjFk)                                                 \
  V(FabsS, "fabs.s", 0x01140400, FdFj)                                                             \
  V(FabsD, "fabs.d", 0x01140800, FdFj)                                                             \
  V(FnegS, "fneg.s", 0x01141400, FdFj)                                                             \
  V(FnegD, "fneg.d", 0x01141800, FdFj)                                                             \
  V(FlogbS, "flogb.s", 0x01142400, FdFj)                                                           \
  V(FlogbD, "flogb.d", 0x01142800, FdFj)                                                           \
  V(FclassS, "fclass.s", 0x01143400, FdFj)                                                         \
  V(FclassD, "fclass.d", 0x01143800, FdFj)                                                         \
  V(FsqrtS, "fsqrt.s", 0x01144400, FdFj)                                                           \
  V(FsqrtD, "fsqrt.d", 0x01144800, FdFj)                                                           \
  V(FrecipS, "frecip.s", 0x01145400, FdFj)                                                         \
  V(FrecipD, "frecip.d", 0x01145800, FdFj)                                                         \
  V(FrsqrtS, "frsqrt.s", 0x01146400, FdFj)                                                         \
  V(FrsqrtD, "frsqrt.d", 0x01146800, FdFj)                                                         \
  V(FmovS, "fmov.s", 0x01149400, FdFj)                                                             \
  V(FmovD, "fmov.d", 0x01149800, FdFj)                                                             \
  V(FmaddS, "fmadd.s", 0x08100000, FdFjFkFa)                                                       \
  V(FmaddD, "fmadd.d", 0x08200000, FdFjFkFa)                                                       \
  V(FmsubS, "fmsub.s", 0x08500000, FdFjFkFa)                                                       \
  V(FmsubD, "fmsub.d", 0x08600000, FdFjFkFa)                                                       \
  V(FnmaddS, "fnmadd.s", 0x08900000, FdFjFkFa)                                                     \
  V(FnmaddD, "fnmadd.d", 0x08a00000, FdFjFkFa)                                                     \
  V(FnmsubS, "fnmsub.s", 0x08d00000, FdFjFkFa)                                                     \
  V(FnmsubD, "fnmsub.d", 0x08e00000, FdFjFkFa)                                                     \
  V(Fsel, "fsel", 0x0d000000, FdFjFkCa)                                                            \
  /* Floating point comparisons. Conditions starting with `s` signal for quiet NaNs. */            \
  V(FcmpCafS, "fcmp.caf.s", 0x0c100000, CdFjFk)                                                    \
  V(FcmpSafS, "fcmp.saf.s", 0x0c108000, CdFjFk)                                                    \
  V(FcmpCltS, "fcmp.clt.s", 0x0c110000, CdFjFk)                                                    \
  V(FcmpSltS, "fcmp.slt.s", 0x0c118000, CdFjFk)                                                    \
  V(FcmpCeqS, "fcmp.ceq.s", 0x0c120000, CdFjFk)                                                    \
  V(FcmpSeqS, "fcmp.seq.s", 0x0c128000, CdFjFk)                                                    \
  V(FcmpCleS, "fcmp.cle.s", 0x0c130000, CdFjFk)                                                    \
  V(FcmpSleS, "fcmp.sle.s", 0x0c138000, CdFjFk)                                                    \
  V(FcmpCunS, "fcmp.cun.s", 0x0c140000, CdFjFk)                                                    \
  V(FcmpSunS, "fcmp.sun.s", 0x0c148000, CdFjFk)                                                    \
  V(FcmpCultS, "fcmp.cult.s", 0x0c150000, CdFjFk)                                                  \
  V(FcmpSultS, "fcmp.sult.s", 0x0c158000, CdFjFk)                                                  \
  V(FcmpCueqS, "fcmp.cueq.s", 0x0c160000, CdFjFk)                                                  \
  V(FcmpSueqS, "fcmp.sueq.s", 0x0c168000, CdFjFk)                                                  \
  V(FcmpCuleS, "fcmp.cule.s", 0x0c170000, CdFjFk)                                                  \
  V(FcmpSuleS, "fcmp.sule.s", 0x0c178000, CdFjFk)                                                  \
  V(FcmpCneS, "fcmp.cne.s", 0x0c180000, CdFjFk)                                                    \
  V(FcmpSneS, "fcmp.sne.s", 0x0c188000, CdFjFk)                                                    \
  V(FcmpCorS, "fcmp.cor.s", 0x0c1a0000, CdFjFk)                                                    \
  V(FcmpSorS, "fcmp.sor.s", 0x0c1a8000, CdFjFk)                                                    \
  V(FcmpCuneS, "fcmp.cune.s", 0x0c1c0000, CdFjFk)                                                  \
  V(FcmpSuneS, "fcmp.sune.s", 0x0c1c8000, CdFjFk)                                                  \
  V(FcmpCafD, "fcmp.caf.d", 0x0c200000, CdFjFk)                                                    \
  V(FcmpSafD, "fcmp.saf.d", 0x0c208000, CdFjFk)                                                    \
  V(FcmpCltD, "fcmp.clt.d", 0x0c210000, CdFjFk)                                                    \
  V(FcmpSltD, "fcmp.slt.d", 0x0c218000, CdFjFk)                                                    \
  V(FcmpCeqD, "fcmp.ceq.d", 0x0c220000, CdFjFk)                                                    \
  V(FcmpSeqD, "fcmp.seq.d", 0x0c228000, CdFjFk)                                                    \
  V(FcmpCleD, "fcmp.cle.d", 0x0c230000, CdFjFk)                                                    \
  V(FcmpSleD, "fcmp.sle.d", 0x0c238000, CdFjFk)                                                    \
  V(FcmpCunD, "fcmp.cun.d", 0x0c240000, CdFjFk)                                                    \
  V(FcmpSunD, "fcmp.sun.d", 0x0c248000, CdFjFk)                                                    \
  V(FcmpCultD, "fcmp.cult.d", 0x0c250000, CdFjFk)                                                  \
  V(FcmpSultD, "fcmp.sult.d", 0x0c258000, CdFjFk)                                                  \
  V(FcmpCueqD, "fcmp.cueq.d", 0x0c260000, CdFjFk)                                                  \
  V(FcmpSueqD, "fcmp.sueq.d", 0x0c268000, CdFjFk)                                                  \
  V(FcmpCuleD, "fcmp.cule.d", 0x0c270000, CdFjFk)                                                  \
  V(FcmpSuleD, "fcmp.sule.d", 0x0c278000, CdFjFk)                                                  \
  V(FcmpCneD, "fcmp.cne.d", 0x0c280000, CdFjFk)                                                    \
  V(FcmpSneD, "fcmp.sne.d", 0x0c288000, CdFjFk)                                                    \
  V(FcmpCorD, "fcmp.cor.d", 0x0c2a0000, CdFjFk)                                                    \
  V(FcmpSorD, "fcmp.sor.d", 0x0c2a8000, CdFjFk)                                                    \
  V(FcmpCuneD, "fcmp.cune.d", 0x0c2c0000, CdFjFk)                                                  \
  V(FcmpSuneD, "fcmp.sune.d", 0x0c2c8000, CdFjFk)                                                  \
  /* Floating point conversions. */                                                                \
  V(FcvtSD, "fcvt.s.d", 0x01191800, FdFj)                                                          \
  V(FcvtDS, "fcvt.d.s", 0x01192400, FdFj)                                                          \
  V(FtintrmWS, "ftintrm.w.s", 0x011a0400, FdFj)                                                    \
  V(FtintrmWD, "ftintrm.w.d", 0x011a0800, FdFj)                                                    \
  V(FtintrmLS, "ftintrm.l.s", 0x011a2400, FdFj)                                                    \
  V(FtintrmLD, "ftintrm.l.d", 0x011a2800, FdFj)                                                    \
  V(FtintrpWS, "ftintrp.w.s", 0x011a4400, FdFj)                                                    \
  V(FtintrpWD, "ftintrp.w.d", 0x011a4800, FdFj)                                                    \
  V(FtintrpLS, "ftintrp.l.s", 0x011a6400, FdFj)                                                    \
  V(FtintrpLD, "ftintrp.l.d", 0x011a6800, FdFj)                                                    \
  V(FtintrzWS, "ftintrz.w.s", 0x011a8400, FdFj)                                                    \
  V(FtintrzWD, "ftintrz.w.d", 0x011a8800, FdFj)                                                    \
  V(FtintrzLS, "ftintrz.l.s", 0x011aa400, FdFj)                                                    \
  V(FtintrzLD, "ftintrz.l.d", 0x011aa800, FdFj)                                                    \
  V(FtintrneWS, "ftintrne.w.s", 0x011ac400, FdFj)                                                  \
  V(FtintrneWD, "ftintrne.w.d", 0x011ac800, FdFj)                                                  \
  V(FtintrneLS, "ftintrne.l.s", 0x011ae400, FdFj)                                                  \
  V(FtintrneLD, "ftintrne.l.d", 0x011ae800, FdFj)                                                  \
  V(FtintWS, "ftint.w.s", 0x011b0400, FdFj)                                                        \
  V(FtintWD, "ftint.w.d", 0x011b0800, FdFj)                                                        \
  V(FtintLS, "ftint.l.s", 0x011b2400, FdFj)                                                        \
  V(FtintLD, "ftint.l.d", 0x011b2800, FdFj)                                                        \
  V(FfintSW, "ffint.s.w", 0x011d1000, FdFj)                                                        \
  V(FfintSL, "ffint.s.l", 0x011d1800, FdFj)                                                        \
  V(FfintDW, "ffint.d.w", 0x011d2000, FdFj)                                                        \
  V(FfintDL, "ffint.d.l", 0x011d2800, FdFj)                                                        \
  V(FrintS, "frint.s", 0x011e4400, FdFj)                                                           \
  V(FrintD, "frint.d", 0x011e4800, FdFj)                                                           \
  /* Moves between register files. */                                                              \
  V(Movgr2frW, "movgr2fr.w", 0x0114a400, FdJ)                                                      \
  V(Movgr2frD, "movgr2fr.d", 0x0114a800, FdJ)                                                      \
  V(Movgr2frhW, "movgr2frh.w", 0x0114ac00, FdJ)                                                    \
  V(Movfr2grS, "movfr2gr.s", 0x0114b400, DFj)                                                      \
  V(Movfr2grD, "movfr2gr.d", 0x0114b800, DFj)                                                      \
  V(Movfrh2grS, "movfrh2gr.s", 0x0114bc00, DFj)                                                    \
  V(Movgr2fcsr, "movgr2fcsr", 0x0114c000, Ud5J)                                                    \
  V(Movfcsr2gr, "movfcsr2gr", 0x0114c800, DUj5)                                                    \
  V(Movfr2cf, "movfr2cf", 0x0114d000, CdFj)                                                        \
  V(Movcf2fr, "movcf2fr", 0x0114d400, FdCj)                                                        \
  V(Movgr2cf, "movgr2cf", 0x0114d800, CdJ)                                                         \
  V(Movcf2gr, "movcf2gr", 0x0114dc00, DCj)                                                         \
  /* Other. */                                                                                     \
  V(Break, "break", 0x002a0000, Ud15)                                                              \
  V(Syscall, "syscall", 0x002b0000, Ud15)                                                          \
  V(RdtimeD, "rdtime.d", 0x00006800, DJ)                                                           \
  V(Cpucfg, "cpucfg", 0x00006c00, DJ)

#endif  // ART_RUNTIME_ARCH_LOONGARCH64_INSTRUCTION_LIST_LOONGARCH64_H_
