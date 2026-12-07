// Note: Floating point operations must follow IEEE 754 rules, using round-to-nearest and gradual
// underflow, except where stated otherwise. Managed code runs with the default FCSR: round to
// nearest, ties to even.

//
// floating-point comparators vAA, vBB, vCC
// Note: Perform the indicated floating point comparison, setting a to 0 if b == c, 1 if b > c, or
// -1 if b < c. The "bias" listed indicates how NaN comparisons are treated: "gt bias" instructions
// return 1 for NaN comparisons, and "lt bias" instructions return -1.
//

// cmpl-float vAA, vBB, vCC
// Format 23x: AA|2d CC|BB
// LT bias, if NaN then vAA := -1
%def op_cmpl_float(is_double=False):
   FETCH t1, count=1, width=8, byte=0  // t1 := BB
   FETCH t2, count=1, width=8, byte=1  // t2 := CC
   GET_INST_AA t0        // t0 := AA
%  get_vreg_float("fa0", "t1", is_double=is_double)  # fa0 := fp[BB]
%  get_vreg_float("fa1", "t2", is_double=is_double)  # fa1 := fp[CC]
   // result := ((CC <= BB) - 1) + (CC < BB)
%  precision = "d" if is_double else "s"
   fcmp.cle.${precision} fcc0, fa1, fa0
   fcmp.clt.${precision} fcc1, fa1, fa0
   movcf2gr t1, fcc0
   movcf2gr t2, fcc1
   addi.w t1, t1, -1
   add.w t2, t2, t1
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t3
%  set_vreg("t2", "t0", z0="t1")  # fp[AA] := result
   GOTO_OPCODE t3

// cmpg-float vAA, vBB, vCC
// Format 23x: AA|2e CC|BB
// GT bias, if NaN then vAA := 1
%def op_cmpg_float(is_double=False):
   FETCH t1, count=1, width=8, byte=0  // t1 := BB
   FETCH t2, count=1, width=8, byte=1  // t2 := CC
   GET_INST_AA t0        // t0 := AA
%  get_vreg_float("fa0", "t1", is_double=is_double)  # fa0 := fp[BB]
%  get_vreg_float("fa1", "t2", is_double=is_double)  # fa1 := fp[CC]
   // result := ((BB <= CC) ^ 1) - (BB < CC)
%  precision = "d" if is_double else "s"
   fcmp.cle.${precision} fcc0, fa0, fa1
   fcmp.clt.${precision} fcc1, fa0, fa1
   movcf2gr t1, fcc0
   movcf2gr t2, fcc1
   xori t1, t1, 1
   sub.w t2, t1, t2
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t3
%  set_vreg("t2", "t0", z0="t1")  # fp[AA] := result
   GOTO_OPCODE t3

// cmpl-double vAA, vBB, vCC
// Format 23x: AA|2f CC|BB
// LT bias, if NaN then vAA := -1
%def op_cmpl_double():
%  op_cmpl_float(is_double=True)

// cmpg-double vAA, vBB, vCC
// Format 23x: AA|30 CC|BB
// GT bias, if NaN then vAA := 1
%def op_cmpg_double():
%  op_cmpg_float(is_double=True)

//
// funop vA, vB
// Format 12x: B|A|op
//

// neg-float vA, vB
// Format 12x: B|A|7f
%def op_neg_float():
%  generic_funop(instr="fneg.s fa0, fa0", dst="s", src="s")

// neg-double vA, vB
// Format 12x: B|A|80
%def op_neg_double():
%  generic_funop(instr="fneg.d fa0, fa0", dst="d", src="d")

// int-to-float vA, vB
// Format 12x: B|A|82
// Note: Conversion of int32 to float, using round-to-nearest. This loses precision for some values.
%def op_int_to_float():
%  generic_funop(instr="ffint.s.w fa0, fa0", dst="s", src="w")

// int-to-double vA, vB
// Format 12x: B|A|83
// Note: Conversion of int32 to double.
%def op_int_to_double():
%  generic_funop(instr="ffint.d.w fa0, fa0", dst="d", src="w")

// long-to-float vA, vB
// Format 12x: B|A|85
// Note: Conversion of int64 to float, using round-to-nearest. This loses precision for some values.
%def op_long_to_float():
%  generic_funop(instr="ffint.s.l fa0, fa0", dst="s", src="l")

// long-to-double vA, vB
// Format 12x: B|A|86
// Note: Conversion of int64 to double, using round-to-nearest. This loses precision for some values.
%def op_long_to_double():
%  generic_funop(instr="ffint.d.l fa0, fa0", dst="d", src="l")

// float-to-int vA, vB
// Format 12x: B|A|87
// Note: Conversion of float to int32, using round-toward-zero. NaN and -0.0 (negative zero)
// convert to the integer 0. Infinities and values with too large a magnitude to be represented
// get converted to either 0x7fffffff or -0x80000000 depending on sign.
//
// FTINTRZ matches the dex spec without further checks: NaN gives zero, and values out of range give
// the nearest representable integer.
%def op_float_to_int():
%  generic_funop(instr="ftintrz.w.s fa0, fa0", dst="w", src="s")

// float-to-long vA, vB
// Format 12x: B|A|88
// Note: Conversion of float to int64, using round-toward-zero. The same special case rules as for
// float-to-int apply here, except that out-of-range values get converted to either
// 0x7fffffffffffffff or -0x8000000000000000 depending on sign.
%def op_float_to_long():
%  generic_funop(instr="ftintrz.l.s fa0, fa0", dst="l", src="s")

// float-to-double vA, vB
// Format 12x: B|A|89
// Note: Conversion of float to double, preserving the value exactly.
%def op_float_to_double():
%  generic_funop(instr="fcvt.d.s fa0, fa0", dst="d", src="s")

// double-to-int vA, vB
// Format 12x: B|A|8a
// Note: Conversion of double to int32, using round-toward-zero. The same special case rules as for
// float-to-int apply here.
%def op_double_to_int():
%  generic_funop(instr="ftintrz.w.d fa0, fa0", dst="w", src="d")

// double-to-long vA, vB
// Format 12x: B|A|8b
// Note: Conversion of double to int64, using round-toward-zero. The same special case rules as for
// float-to-long apply here.
%def op_double_to_long():
%  generic_funop(instr="ftintrz.l.d fa0, fa0", dst="l", src="d")

// double-to-float vA, vB
// Format 12x: B|A|8c
// Note: Conversion of double to float, using round-to-nearest. This loses precision for some values.
%def op_double_to_float():
%  generic_funop(instr="fcvt.s.d fa0, fa0", dst="s", src="d")

// unop boilerplate
// instr: operand held in fa0, result written to fa0. Integer operands and results are also in fa0,
// which is where the conversion instructions take them.
// dst: one of w (int32), l (int64), s (float), d (double)
// src: one of w (int32), l (int64), s (float), d (double)
// Clobbers: fa0, t0, t1, t2
%def generic_funop(instr, dst, src):
   GET_INST_B t0            // t0 := B
   GET_INST_A t2            // t2 := A
%  get_vreg_float("fa0", "t0", is_double=(src in ("l", "d")))  # fa0 := fp[B]
   FETCH_ADVANCE_INST 1     // advance xPC, load xINST
   $instr                   // read fa0, write result to fa0
   GET_INST_OPCODE t1       // t1 holds next opcode
%  set_vreg_float("fa0", "t2", z0="t0", is_double=(dst in ("l", "d")))  # fp[A] := fa0
   GOTO_OPCODE t1           // continue to next

//
// fbinop vAA, vBB, vCC
// Format 23x: AA|op CC|BB
//

// add-float vAA, vBB, vCC
// Format 23x: AA|a6 CC|BB
%def op_add_float():
%  generic_fbinop(instr="fadd.s fa0, fa0, fa1")

// sub-float vAA, vBB, vCC
// Format 23x: AA|a7 CC|BB
%def op_sub_float():
%  generic_fbinop(instr="fsub.s fa0, fa0, fa1")

// mul-float vAA, vBB, vCC
// Format 23x: AA|a8 CC|BB
%def op_mul_float():
%  generic_fbinop(instr="fmul.s fa0, fa0, fa1")

// div-float vAA, vBB, vCC
// Format 23x: AA|a9 CC|BB
%def op_div_float():
%  generic_fbinop(instr="fdiv.s fa0, fa0, fa1")

// rem-float vAA, vBB, vCC
// Format 23x: AA|aa CC|BB
// Note: Floating point remainder after division. This function is different than IEEE 754 remainder
// and is defined as result == a - roundTowardZero(a / b) * b.
// Note: LoongArch does not offer floating point remainder; use fmodf in libm.
%def op_rem_float():
%  generic_fbinop(instr="bl fmodf")

// add-double vAA, vBB, vCC
// Format 23x: AA|ab CC|BB
%def op_add_double():
%  generic_fbinop(instr="fadd.d fa0, fa0, fa1", is_double=True)

// sub-double vAA, vBB, vCC
// Format 23x: AA|ac CC|BB
%def op_sub_double():
%  generic_fbinop(instr="fsub.d fa0, fa0, fa1", is_double=True)

// mul-double vAA, vBB, vCC
// Format 23x: AA|ad CC|BB
%def op_mul_double():
%  generic_fbinop(instr="fmul.d fa0, fa0, fa1", is_double=True)

// div-double vAA, vBB, vCC
// Format 23x: AA|ae CC|BB
%def op_div_double():
%  generic_fbinop(instr="fdiv.d fa0, fa0, fa1", is_double=True)

// rem-double vAA, vBB, vCC
// Format 23x: AA|af CC|BB
// Note: Floating point remainder after division. This function is different than IEEE 754 remainder
// and is defined as result == a - roundTowardZero(a / b) * b.
// Note: LoongArch does not offer floating point remainder; use fmod in libm.
%def op_rem_double():
%  generic_fbinop(instr="bl fmod", is_double=True)

// fbinop boilerplate
// instr: operands held in fa0 and fa1, result written to fa0
// instr may be a libm call, so avoid caller-save state across instr; s5 is used instead.
//
// The is_double flag ensures vregs are read and written in 64-bit widths.
// Clobbers: t0, t1, fa0, fa1, s5
%def generic_fbinop(instr, is_double=False):
   FETCH t0, count=1, width=8, byte=0  // t0 := BB
   FETCH t1, count=1, width=8, byte=1  // t1 := CC
   GET_INST_AA s5        // s5 := AA
%  get_vreg_float("fa0", "t0", is_double=is_double)
                         // fa0 := fp[BB]
%  get_vreg_float("fa1", "t1", is_double=is_double)
                         // fa1 := fp[CC]
   FETCH_ADVANCE_INST 2  // advance xPC, load xINST
   $instr                // read fa0 and fa1, write result to fa0.
                         // instr may be a function call.
   GET_INST_OPCODE t1    // t1 holds next opcode
%  set_vreg_float("fa0", "s5", z0="t0", is_double=is_double)
                         // fp[AA] := fa0
   GOTO_OPCODE t1        // continue to next

//
// fbinop/2addr vA, vB
// Format 12x: B|A|op
//

// add-float/2addr vA, vB
// Format 12x: B|A|c6
%def op_add_float_2addr():
%  generic_fbinop_2addr(instr="fadd.s fa0, fa0, fa1")

// sub-float/2addr vA, vB
// Format 12x: B|A|c7
%def op_sub_float_2addr():
%  generic_fbinop_2addr(instr="fsub.s fa0, fa0, fa1")

// mul-float/2addr vA, vB
// Format 12x: B|A|c8
%def op_mul_float_2addr():
%  generic_fbinop_2addr(instr="fmul.s fa0, fa0, fa1")

// div-float/2addr vA, vB
// Format 12x: B|A|c9
%def op_div_float_2addr():
%  generic_fbinop_2addr(instr="fdiv.s fa0, fa0, fa1")

// rem-float/2addr vA, vB
// Format 12x: B|A|ca
// Note: Floating point remainder after division. This function is different than IEEE 754 remainder
// and is defined as result == a - roundTowardZero(a / b) * b.
// Note: LoongArch does not offer floating point remainder; use fmodf in libm.
%def op_rem_float_2addr():
%  generic_fbinop_2addr(instr="bl fmodf")

// add-double/2addr vA, vB
// Format 12x: B|A|cb
%def op_add_double_2addr():
%  generic_fbinop_2addr(instr="fadd.d fa0, fa0, fa1", is_double=True)

// sub-double/2addr vA, vB
// Format 12x: B|A|cc
%def op_sub_double_2addr():
%  generic_fbinop_2addr(instr="fsub.d fa0, fa0, fa1", is_double=True)

// mul-double/2addr vA, vB
// Format 12x: B|A|cd
%def op_mul_double_2addr():
%  generic_fbinop_2addr(instr="fmul.d fa0, fa0, fa1", is_double=True)

// div-double/2addr vA, vB
// Format 12x: B|A|ce
%def op_div_double_2addr():
%  generic_fbinop_2addr(instr="fdiv.d fa0, fa0, fa1", is_double=True)

// rem-double/2addr vA, vB
// Format 12x: B|A|cf
// Note: Floating point remainder after division. This function is different than IEEE 754 remainder
// and is defined as result == a - roundTowardZero(a / b) * b.
// Note: LoongArch does not offer floating point remainder; use fmod in libm.
%def op_rem_double_2addr():
%  generic_fbinop_2addr(instr="bl fmod", is_double=True)

// fbinop/2addr boilerplate
// instr: operands held in fa0 and fa1, result written to fa0
// instr may be a libm call, so avoid caller-save state across instr; s5 is used instead.
//
// The is_double flag ensures vregs are read and written in 64-bit widths.
// Clobbers: t0, t1, fa0, fa1, s5
%def generic_fbinop_2addr(instr, is_double=False):
   GET_INST_A s5            // s5 := A
   GET_INST_B t1            // t1 := B
   move t0, s5              // t0 := A, clobbered by the read
%  get_vreg_float("fa1", "t1", is_double=is_double)
                            // fa1 := fp[B]
%  get_vreg_float("fa0", "t0", is_double=is_double)
                            // fa0 := fp[A]
   FETCH_ADVANCE_INST 1     // advance xPC, load xINST
   $instr                   // read fa0 and fa1, write result to fa0.
                            // instr may be a function call.
   GET_INST_OPCODE t1       // t1 holds next opcode
%  set_vreg_float("fa0", "s5", z0="t0", is_double=is_double)
                            // fp[A] := fa0
   GOTO_OPCODE t1           // continue to next
