//
// unop vA, vB
// Format 12x: B|A|op
// (see floating_point.S for float/double ops)
//

// neg-int vA, vB
// Format 12x: B|A|7b
%def op_neg_int():
%  generic_unop(instr="sub.w t1, zero, t1")

// not-int vA, vB
// Format 12x: B|A|7c
%def op_not_int():
%  generic_unop(instr="nor t1, t1, zero")

// neg-long vA, vB
// Format 12x: B|A|7d
%def op_neg_long():
%  generic_unop(instr="sub.d t1, zero, t1", is_wide=True)

// not-long vA, vB
// Format 12x: B|A|7e
%def op_not_long():
%  generic_unop(instr="nor t1, t1, zero", is_wide=True)

// int-to-long vA, vB
// Format 12x: B|A|81
// Note: Sign extension of int32 into int64.
// Read from 32-bit vreg and write to 64-bit vreg, hence a custom impl.
%def op_int_to_long():
   GET_INST_B t1         // t1 := B
   GET_INST_A t2         // t2 := A
%  get_vreg("t1", "t1")  #  t1 := fp[B] with sign extension to 64 bits
   FETCH_ADVANCE_INST 1  // advance xPC, load xINST
   GET_INST_OPCODE t3    // t3 holds next opcode
   SET_VREG_WIDE t1, t2, z0=t0
                         // fp[A:A+1] := t1
   GOTO_OPCODE t3        // continue to next

// long-to-int vA, vB
// Format 12x: B|A|84
// Note: Truncation of int64 into int32.
// Implemented as a read from the low bits from vB, write them to vA.
// Note: instr is intentionally empty.
%def op_long_to_int():
%  generic_unop(instr="")

// int-to-byte vA, vB
// Format 12x: B|A|8d
// Note: Truncation of int32 to int8, sign extending the result.
%def op_int_to_byte():
%  generic_unop(instr="ext.w.b t1, t1")

// int-to-char vA, vB
// Format 12x: B|A|8e
// Note: Truncation of int32 to uint16, without sign extension.
%def op_int_to_char():
%  generic_unop(instr="bstrpick.d t1, t1, 15, 0")

// int-to-short vA, vB
// Format 12x: B|A|8f
// Note: Truncation of int32 to int16, sign extending the result.
%def op_int_to_short():
%  generic_unop(instr="ext.w.h t1, t1")

// unop boilerplate
// instr: operand held in t1, result written to t1.
// instr must not clobber t2.
// Clobbers: t0, t1, t2
%def generic_unop(instr, is_wide=False):
   GET_INST_B t1         // t1 := B
   GET_INST_A t2         // t2 := A
%  get_vreg("t1", "t1", is_wide=is_wide)
                         // t1 := fp[B]
   FETCH_ADVANCE_INST 1  // advance xPC, load xINST
   $instr                // read t1, write result to t1.
                         // do not clobber t2!
%  set_vreg("t1", "t2", z0="t0", is_wide=is_wide)
                         // fp[A] := t1
   GET_INST_OPCODE t0    // t0 holds next opcode
   GOTO_OPCODE t0        // continue to next

//
// binop vAA, vBB, vCC
// Format 23x: AA|op CC|BB
// (see floating_point.S for float/double ops)
//

// add-int vAA, vBB, vCC
// Format 23x: AA|90 CC|BB
%def op_add_int():
%  generic_binop(instr="add.w t1, t1, t2")

// sub-int vAA, vBB, vCC
// Format 23x: AA|91 CC|BB
%def op_sub_int():
%  generic_binop(instr="sub.w t1, t1, t2")

// mul-int vAA, vBB, vCC
// Format 23x: AA|92 CC|BB
%def op_mul_int():
%  generic_binop(instr="mul.w t1, t1, t2")

// div-int vAA, vBB, vCC
// Format 23x: AA|93 CC|BB
// Note: Twos-complement division, rounded towards zero (that is, truncated to integer). This throws
// ArithmeticException if b == 0. The minimum value divided by -1 gives the minimum value.
%def op_div_int():
%  generic_binop(instr="div.w t1, t1, t2", divz_throw=True)

// rem-int vAA, vBB, vCC
// Format 23x: AA|94 CC|BB
// Note: Twos-complement remainder after division. The sign of the result is the same as that of a,
// and it is more precisely defined as result == a - (a / b) * b. This throws ArithmeticException if
// b == 0.
%def op_rem_int():
%  generic_binop(instr="mod.w t1, t1, t2", divz_throw=True)

// and-int vAA, vBB, vCC
// Format 23x: AA|95 CC|BB
%def op_and_int():
%  generic_binop(instr="and t1, t1, t2")

// or-int vAA, vBB, vCC
// Format 23x: AA|96 CC|BB
%def op_or_int():
%  generic_binop(instr="or t1, t1, t2")

// xor-int vAA, vBB, vCC
// Format 23x: AA|97 CC|BB
%def op_xor_int():
%  generic_binop(instr="xor t1, t1, t2")

// shl-int vAA, vBB, vCC
// Format 23x: AA|98 CC|BB
// Note: SLL.W uses t2[4:0] for the shift amount.
%def op_shl_int():
%  generic_binop(instr="sll.w t1, t1, t2")

// shr-int vAA, vBB, vCC
// Format 23x: AA|99 CC|BB
// Note: SRA.W uses t2[4:0] for the shift amount.
%def op_shr_int():
%  generic_binop(instr="sra.w t1, t1, t2")

// ushr-int vAA, vBB, vCC
// Format 23x: AA|9a CC|BB
// Note: SRL.W uses t2[4:0] for the shift amount.
%def op_ushr_int():
%  generic_binop(instr="srl.w t1, t1, t2")

// add-long vAA, vBB, vCC
// Format 23x: AA|9b CC|BB
%def op_add_long():
%  generic_binop(instr="add.d t1, t1, t2", is_wide=True)

// sub-long vAA, vBB, vCC
// Format 23x: AA|9c CC|BB
%def op_sub_long():
%  generic_binop(instr="sub.d t1, t1, t2", is_wide=True)

// mul-long vAA, vBB, vCC
// Format 23x: AA|9d CC|BB
%def op_mul_long():
%  generic_binop(instr="mul.d t1, t1, t2", is_wide=True)

// div-long vAA, vBB, vCC
// Format 23x: AA|9e CC|BB
// Note: Twos-complement division, rounded towards zero (that is, truncated to integer). This throws
// ArithmeticException if b == 0. The minimum value divided by -1 gives the minimum value.
%def op_div_long():
%  generic_binop(instr="div.d t1, t1, t2", divz_throw=True, is_wide=True)

// rem-long vAA, vBB, vCC
// Format 23x: AA|9f CC|BB
// Note: Twos-complement remainder after division. The sign of the result is the same as that of a,
// and it is more precisely defined as result == a - (a / b) * b. This throws ArithmeticException if
// b == 0.
%def op_rem_long():
%  generic_binop(instr="mod.d t1, t1, t2", divz_throw=True, is_wide=True)

// and-long vAA, vBB, vCC
// Format 23x: AA|a0 CC|BB
%def op_and_long():
%  generic_binop(instr="and t1, t1, t2", is_wide=True)

// or-long vAA, vBB, vCC
// Format 23x: AA|a1 CC|BB
%def op_or_long():
%  generic_binop(instr="or t1, t1, t2", is_wide=True)

// xor-long vAA, vBB, vCC
// Format 23x: AA|a2 CC|BB
%def op_xor_long():
%  generic_binop(instr="xor t1, t1, t2", is_wide=True)

// shl-long vAA, vBB, vCC
// Format 23x: AA|a3 CC|BB
// Note: SLL.D uses t2[5:0] for the shift amount.
%def op_shl_long():
%  generic_shift_wide(instr="sll.d t1, t1, t2")

// shr-long vAA, vBB, vCC
// Format 23x: AA|a4 CC|BB
// Note: SRA.D uses t2[5:0] for the shift amount.
%def op_shr_long():
%  generic_shift_wide(instr="sra.d t1, t1, t2")

// ushr-long vAA, vBB, vCC
// Format 23x: AA|a5 CC|BB
// Note: SRL.D uses t2[5:0] for the shift amount.
%def op_ushr_long():
%  generic_shift_wide(instr="srl.d t1, t1, t2")

// binop boilerplate
// instr: operands held in t1 and t2, result written to t1.
// instr must not throw. Exceptions to be thrown prior to instr.
// instr must not clobber t3.
//
// The divz_throw flag generates check-and-throw code for div/0.
// The is_wide flag ensures vregs are read and written in 64-bit widths.
// Clobbers: t0, t1, t2, t3
%def generic_binop(instr, divz_throw=False, is_wide=False):
   FETCH t1, count=1, width=8, byte=0  // t1 := BB
   FETCH t2, count=1, width=8, byte=1  // t2 := CC
   GET_INST_AA t3        // t3 := AA
%  get_vreg("t1", "t1", is_wide=is_wide)  # t1 := fp[BB]
%  get_vreg("t2", "t2", is_wide=is_wide)  # t2 := fp[CC]
%  if divz_throw:
     beqz t2, common_errDivideByZero  // Must throw before FETCH_ADVANCE_INST.
%#:
   FETCH_ADVANCE_INST 2  // advance xPC, load xINST
   $instr                // read t1 and t2, write result to t1.
                         // do not clobber t3!
   GET_INST_OPCODE t2    // t2 holds next opcode
%  set_vreg("t1", "t3", z0="t0", is_wide=is_wide)
                         // fp[AA] := t1
   GOTO_OPCODE t2        // continue to next

// binop wide shift boilerplate
// instr: operands held in t1 (64-bit) and t2 (32-bit), result written to t1.
// instr must not clobber t3.
// Clobbers: t0, t1, t2, t3
//
// Note: Contrary to other -long mathematical operations (which take register pairs for both their
// first and their second source), shl-long, shr-long, and ushr-long take a register pair for their
// first source (the value to be shifted), but a single register for their second source (the
// shifting distance).
%def generic_shift_wide(instr):
   FETCH t1, count=1, width=8, byte=0  // t1 := BB
   FETCH t2, count=1, width=8, byte=1  // t2 := CC
   GET_INST_AA t3        // t3 := AA
   GET_VREG_WIDE t1, t1  // t1 := fp[BB]
%  get_vreg("t2", "t2")  #  t2 := fp[CC]
   FETCH_ADVANCE_INST 2  // advance xPC, load xINST
   $instr                // read t1 and t2, write result to t1.
                         // do not clobber t3!
   GET_INST_OPCODE t2    // t2 holds next opcode
   SET_VREG_WIDE t1, t3, z0=t0
                         // fp[AA] := t1
   GOTO_OPCODE t2        // continue to next

//
// binop/2addr vA, vB
// Format 12x: B|A|op
// (see floating_point.S for float/double ops)
//

// add-int/2addr vA, vB
// Format 12x: B|A|b0
%def op_add_int_2addr():
%  generic_binop_2addr(instr="add.w t1, t1, t2")

// sub-int/2addr vA, vB
// Format 12x: B|A|b1
%def op_sub_int_2addr():
%  generic_binop_2addr(instr="sub.w t1, t1, t2")

// mul-int/2addr vA, vB
// Format 12x: B|A|b2
%def op_mul_int_2addr():
%  generic_binop_2addr(instr="mul.w t1, t1, t2")

// div-int/2addr vA, vB
// Format 12x: B|A|b3
// Note: Twos-complement division, rounded towards zero (that is, truncated to integer). This throws
// ArithmeticException if b == 0. The minimum value divided by -1 gives the minimum value.
%def op_div_int_2addr():
%  generic_binop_2addr(instr="div.w t1, t1, t2", divz_throw=True)

// rem-int/2addr vA, vB
// Format 12x: B|A|b4
// Note: Twos-complement remainder after division. The sign of the result is the same as that of a,
// and it is more precisely defined as result == a - (a / b) * b. This throws ArithmeticException if
// b == 0.
%def op_rem_int_2addr():
%  generic_binop_2addr(instr="mod.w t1, t1, t2", divz_throw=True)

// and-int/2addr vA, vB
// Format 12x: B|A|b5
%def op_and_int_2addr():
%  generic_binop_2addr(instr="and t1, t1, t2")

// or-int/2addr vA, vB
// Format 12x: B|A|b6
%def op_or_int_2addr():
%  generic_binop_2addr(instr="or t1, t1, t2")

// xor-int/2addr vA, vB
// Format 12x: B|A|b7
%def op_xor_int_2addr():
%  generic_binop_2addr(instr="xor t1, t1, t2")

// shl-int/2addr vA, vB
// Format 12x: B|A|b8
// Note: SLL.W uses t2[4:0] for the shift amount.
%def op_shl_int_2addr():
%  generic_binop_2addr(instr="sll.w t1, t1, t2")

// shr-int/2addr vA, vB
// Format 12x: B|A|b9
// Note: SRA.W uses t2[4:0] for the shift amount.
%def op_shr_int_2addr():
%  generic_binop_2addr(instr="sra.w t1, t1, t2")

// ushr-int/2addr vA, vB
// Format 12x: B|A|ba
// Note: SRL.W uses t2[4:0] for the shift amount.
%def op_ushr_int_2addr():
%  generic_binop_2addr(instr="srl.w t1, t1, t2")

// add-long/2addr vA, vB
// Format 12x: B|A|bb
%def op_add_long_2addr():
%  generic_binop_2addr(instr="add.d t1, t1, t2", is_wide=True)

// sub-long/2addr vA, vB
// Format 12x: B|A|bc
%def op_sub_long_2addr():
%  generic_binop_2addr(instr="sub.d t1, t1, t2", is_wide=True)

// mul-long/2addr vA, vB
// Format 12x: B|A|bd
%def op_mul_long_2addr():
%  generic_binop_2addr(instr="mul.d t1, t1, t2", is_wide=True)

// div-long/2addr vA, vB
// Format 12x: B|A|be
// Note: Twos-complement division, rounded towards zero (that is, truncated to integer). This throws
// ArithmeticException if b == 0. The minimum value divided by -1 gives the minimum value.
%def op_div_long_2addr():
%  generic_binop_2addr(instr="div.d t1, t1, t2", divz_throw=True, is_wide=True)

// rem-long/2addr vA, vB
// Format 12x: B|A|bf
// Note: Twos-complement remainder after division. The sign of the result is the same as that of a,
// and it is more precisely defined as result == a - (a / b) * b. This throws ArithmeticException if
// b == 0.
%def op_rem_long_2addr():
%  generic_binop_2addr(instr="mod.d t1, t1, t2", divz_throw=True, is_wide=True)

// and-long/2addr vA, vB
// Format 12x: B|A|c0
%def op_and_long_2addr():
%  generic_binop_2addr(instr="and t1, t1, t2", is_wide=True)

// or-long/2addr vA, vB
// Format 12x: B|A|c1
%def op_or_long_2addr():
%  generic_binop_2addr(instr="or t1, t1, t2", is_wide=True)

// xor-long/2addr vA, vB
// Format 12x: B|A|c2
%def op_xor_long_2addr():
%  generic_binop_2addr(instr="xor t1, t1, t2", is_wide=True)

// shl-long/2addr vA, vB
// Format 12x: B|A|c3
// Note: SLL.D uses t2[5:0] for the shift amount.
%def op_shl_long_2addr():
%  generic_shift_wide_2addr(instr="sll.d t1, t1, t2")

// shr-long/2addr vA, vB
// Format 12x: B|A|c4
// Note: SRA.D uses t2[5:0] for the shift amount.
%def op_shr_long_2addr():
%  generic_shift_wide_2addr(instr="sra.d t1, t1, t2")

// ushr-long/2addr vA, vB
// Format 12x: B|A|c5
// Note: SRL.D uses t2[5:0] for the shift amount.
%def op_ushr_long_2addr():
%  generic_shift_wide_2addr(instr="srl.d t1, t1, t2")

// binop 2addr boilerplate
// instr: operands held in t1 and t2, result written to t1.
// instr must not throw. Exceptions to be thrown prior to instr.
// instr must not clobber t3.
//
// The divz_throw flag generates check-and-throw code for div/0.
// The is_wide flag ensures vregs are read and written in 64-bit widths.
// Clobbers: t0, t1, t2, t3
%def generic_binop_2addr(instr, divz_throw=False, is_wide=False):
   GET_INST_B t2         // t2 := B
   GET_INST_A t3         // t3 := A
%  get_vreg("t2", "t2", is_wide=is_wide)  # t2 := fp[B]
%  get_vreg("t1", "t3", is_wide=is_wide)  # t1 := fp[A]
%  if divz_throw:
     beqz t2, common_errDivideByZero  // Must throw before FETCH_ADVANCE_INST.
%#:
   FETCH_ADVANCE_INST 1  // advance xPC, load xINST
   $instr                // read t1 and t2, write result to t1.
                         // do not clobber t3!
   GET_INST_OPCODE t2    // t2 holds next opcode
%  set_vreg("t1", "t3", z0="t0", is_wide=is_wide)
                         // fp[A] := t1
   GOTO_OPCODE t2        // continue to next

// binop wide shift 2addr boilerplate
// instr: operands held in t1 (64-bit) and t2 (32-bit), result written to t1.
// instr must not clobber t3.
// Clobbers: t0, t1, t2, t3
%def generic_shift_wide_2addr(instr):
   GET_INST_B t2         // t2 := B
   GET_INST_A t3         // t3 := A
%  get_vreg("t2", "t2")  #  t2 := fp[B]
   GET_VREG_WIDE t1, t3  // t1 := fp[A]
   FETCH_ADVANCE_INST 1  // advance xPC, load xINST
   $instr                // read t1 and t2, write result to t1.
                         // do not clobber t3!
   GET_INST_OPCODE t2    // t2 holds next opcode
   SET_VREG_WIDE t1, t3, z0=t0
                         // fp[A] := t1
   GOTO_OPCODE t2        // continue to next

//
// binop/lit16 vA, vB, #+CCCC
// Format 22s: B|A|op CCCC
//

// add-int/lit16 vA, vB, #+CCCC
// Format 22s: B|A|d0 CCCC
%def op_add_int_lit16():
%  generic_binop_lit16(instr="add.w t1, t1, t2")

// rsub-int vA, vB, #+CCCC
// Format 22s: B|A|d1 CCCC
// Note: rsub-int does not have a suffix since this version is the main opcode of its family.
// Twos-complement reverse subtraction (b - a).
%def op_rsub_int():
%  generic_binop_lit16(instr="sub.w t1, t2, t1")

// mul-int/lit16 vA, vB, #+CCCC
// Format 22s: B|A|d2 CCCC
%def op_mul_int_lit16():
%  generic_binop_lit16(instr="mul.w t1, t1, t2")

// div-int/lit16 vA, vB, #+CCCC
// Format 22s: B|A|d3 CCCC
// Note: Twos-complement division, rounded towards zero (that is, truncated to integer). This throws
// ArithmeticException if b == 0. The minimum value divided by -1 gives the minimum value.
%def op_div_int_lit16():
%  generic_binop_lit16(instr="div.w t1, t1, t2", divz_throw=True)

// rem-int/lit16 vA, vB, #+CCCC
// Format 22s: B|A|d4 CCCC
// Note: Twos-complement remainder after division. The sign of the result is the same as that of a,
// and it is more precisely defined as result == a - (a / b) * b. This throws ArithmeticException if
// b == 0.
%def op_rem_int_lit16():
%  generic_binop_lit16(instr="mod.w t1, t1, t2", divz_throw=True)

// and-int/lit16 vA, vB, #+CCCC
// Format 22s: B|A|d5 CCCC
%def op_and_int_lit16():
%  generic_binop_lit16(instr="and t1, t1, t2")

// or-int/lit16 vA, vB, #+CCCC
// Format 22s: B|A|d6 CCCC
%def op_or_int_lit16():
%  generic_binop_lit16(instr="or t1, t1, t2")

// xor-int/lit16 vA, vB, #+CCCC
// Format 22s: B|A|d7 CCCC
%def op_xor_int_lit16():
%  generic_binop_lit16(instr="xor t1, t1, t2")

// binop lit16 boilerplate
// instr: operands held in t1 and t2, result written to t1.
// instr must not throw. Exceptions to be thrown prior to instr.
// instr must not clobber t3.
//
// The divz_throw flag generates check-and-throw code for div/0.
// Clobbers: t0, t1, t2, t3
%def generic_binop_lit16(instr, divz_throw=False):
   FETCH t2, count=1, signed=1  // t2 := ssssCCCC
   GET_INST_B t1         // t1 := B
   GET_INST_A t3         // t3 := A
%  if divz_throw:
     beqz t2, common_errDivideByZero  // Must throw before FETCH_ADVANCE_INST.
%#:
%  get_vreg("t1", "t1")  #  t1 := fp[B]
   FETCH_ADVANCE_INST 2  // advance xPC, load xINST
   $instr                // read t1 and t2, write result to t1.
                         // do not clobber t3!
   GET_INST_OPCODE t2    // t2 holds next opcode
%  set_vreg("t1", "t3", z0="t0")  # fp[A] := t1
   GOTO_OPCODE t2        // continue to next

//
// binop/lit8 vAA, vBB, #+CC
// Format 22b: AA|op CC|BB
//

// add-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|d8 CC|BB
%def op_add_int_lit8():
%  generic_binop_lit8(instr="add.w t1, t1, t2")

// rsub-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|d9 CC|BB
// Note: Twos-complement reverse subtraction (b - a).
%def op_rsub_int_lit8():
%  generic_binop_lit8(instr="sub.w t1, t2, t1")

// mul-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|da CC|BB
%def op_mul_int_lit8():
%  generic_binop_lit8(instr="mul.w t1, t1, t2")

// div-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|db CC|BB
// Note: Twos-complement division, rounded towards zero (that is, truncated to integer). This throws
// ArithmeticException if b == 0. The minimum value divided by -1 gives the minimum value.
%def op_div_int_lit8():
%  generic_binop_lit8(instr="div.w t1, t1, t2", divz_throw=True)

// rem-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|dc CC|BB
// Note: Twos-complement remainder after division. The sign of the result is the same as that of a,
// and it is more precisely defined as result == a - (a / b) * b. This throws ArithmeticException if
// b == 0.
%def op_rem_int_lit8():
%  generic_binop_lit8(instr="mod.w t1, t1, t2", divz_throw=True)

// and-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|dd CC|BB
%def op_and_int_lit8():
%  generic_binop_lit8(instr="and t1, t1, t2")

// or-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|de CC|BB
%def op_or_int_lit8():
%  generic_binop_lit8(instr="or t1, t1, t2")

// xor-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|df CC|BB
%def op_xor_int_lit8():
%  generic_binop_lit8(instr="xor t1, t1, t2")

// shl-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|e0 CC|BB
// Note: SLL.W uses t2[4:0] for the shift amount.
%def op_shl_int_lit8():
%  generic_binop_lit8(instr="sll.w t1, t1, t2")

// shr-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|e1 CC|BB
// Note: SRA.W uses t2[4:0] for the shift amount.
%def op_shr_int_lit8():
%  generic_binop_lit8(instr="sra.w t1, t1, t2")

// ushr-int/lit8 vAA, vBB, #+CC
// Format 22b: AA|e2 CC|BB
// Note: SRL.W uses t2[4:0] for the shift amount.
%def op_ushr_int_lit8():
%  generic_binop_lit8(instr="srl.w t1, t1, t2")

// binop lit8 boilerplate
// instr: operands held in t1 and t2, result written to t1.
// instr must not throw. Exceptions to be thrown prior to instr.
// instr must not clobber t3.
//
// The divz_throw flag generates check-and-throw code for div/0.
// Clobbers: t0, t1, t2, t3
%def generic_binop_lit8(instr, divz_throw=False):
   FETCH t1, count=1, width=8, byte=0  // t1 := BB
   FETCH t2, count=1, signed=1, width=8, byte=1  // t2 := ssssssCC
   GET_INST_AA t3        // t3 := AA
%  if divz_throw:
     beqz t2, common_errDivideByZero  // Must throw before FETCH_ADVANCE_INST.
%#:
%  get_vreg("t1", "t1")  #  t1 := fp[BB]
   FETCH_ADVANCE_INST 2  // advance xPC, load xINST
   $instr                // read t1 and t2, write result to t1.
                         // do not clobber t3!
   GET_INST_OPCODE t2    // t2 holds next opcode
%  set_vreg("t1", "t3", z0="t0")  # fp[AA] := t1
   GOTO_OPCODE t2        // continue to next
