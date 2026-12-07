// Theory of operation. These invoke-X opcodes bounce to code labels in main.S which attempt a
// variety of fast paths; the full asm doesn't fit in the per-opcode handler's size limit.
//
// Calling convention. There are three argument transfer types.
// (A) Managed ABI -> Nterp. The ExecuteNterpImpl handles this case. We set up a fresh nterp frame
//     and move arguments from machine arg registers (and sometimes stack) into the frame.
// (B) Nterp -> Nterp. An invoke op's fast path handles this case. If we can stay in nterp, then
//     we set up a fresh nterp frame, and copy the register slots from caller to callee.
// (C) Nterp -> Managed ABI. Invoke op's remaining cases. To leave nterp, we read out arguments from
//     the caller's nterp frame and place them into machine arg registers (and sometimes stack).
//     Doing so requires obtaining and deciphering the method's shorty for arg type, width, and
//     order info.
//
// Fast path structure.
// (0) If the next method's "quick code" is nterp, then set up a fresh nterp frame and perform a
//     vreg->vreg transfer. Jump to handler for the next method's first opcode.
// - The following paths leave nterp. -
// (1) If the next method is guaranteed to be only object refs, then the managed ABI is very simple:
//     just place all arguments in the native arg registers using LD.WU. Call the quick code.
// (2) The next method might have an arg/return shape that can avoid the shorty, or at least avoid
//     most complications of the managed ABI arg setup.
// (2.1) If the next method has 0 args, then peek ahead in dex: if no scalar return, then call the
//       quick code. (Even when the next opcode is move-result-object, nterp will expect the
//       reference at a0, matching where the managed ABI leaves it after the call.)
// (2.2) If the next method has 0 args and scalar return, or has 1 arg, then obtain the shorty.
// (2.2.1) Post-shorty: if 0 args, call the quick code. (After the call, a returned float must be
//         copied from fa0 into a0.)
// (2.2.2) Post-shorty: check the arg's shorty type. If 'L', we must load it with LD.WU. Otherwise,
//         we load it with LD.W and store a copy into FA0 (to avoid another branch). Call the quick code.
// - The fully pessimistic case. -
// (3) The next method has 2+ arguments with a mix of float/double/long, OR it is polymorphic OR
//     custom. Obtain the shorty and perform the full setup for managed ABI. Polymorphic and
//     custom invokes are specially shunted to the runtime. Otherwise we call the quick code.
//
// Code organization. These functions are organized in a three tier structure to aid readability.
// (P) The "front end" is an opcode handler, such as op_invoke_virtual(). They are defined in
//     invoke.S. Since all the invoke code cannot fit in the allotted handler region, every invoke
//     handler has code extending into a "back end".
// (Q) The opcode handler calls a "back end" label that is located in main.S. The code for that
//     label is defined in invoke.S. As a convention, the label in main.S is NterpInvokeVirtual. The
//     code in invoke.S is nterp_invoke_virtual().
// (R) For the Nterp to Nterp fast path case, the back end calls a label located in main.S, the code
//     for which is defined in invoke.S. As a convention, the label in main.S is
//     NterpToNterpInstance, and the code in invoke.S is nterp_to_nterp_instance().
// Helpers for each tier are placed just after the functions of each tier.

//
// invoke-kind {vC, vD, vE, vF, vG}, meth@BBBB
// Format 35c: A|G|op BBBB F|E|D|C
//

// invoke-virtual {vC, vD, vE, vF, vG}, meth@BBBB
// Format 35c: A|G|6e BBBB F|E|D|C
//
// Note: invoke-virtual is used to invoke a normal virtual method (a method that is not private,
// static, or final, and is also not a constructor).
%def op_invoke_virtual(range=""):
   EXPORT_PC
   FETCH s5, count=2                // s5 := F|E|D|C or CCCC (range)
   FETCH_FROM_THREAD_CACHE a0, /*slow path*/2f, t0, t1
                                    // a0 := method idx of resolved virtual method
1:
%  fetch_receiver(reg="a1", vreg="s5", range=range)
                                    // a1 := fp[C] (this)
   // Note: null case handled by SEGV handler.
   ld.wu t0, a1, MIRROR_OBJECT_CLASS_OFFSET
                                    // t0 := klass object (32-bit addr)
   UNPOISON_HEAP_REF t0
   // Entry address = entry's byte offset in vtable + vtable's byte offset in klass object.
   alsl.d a0, a0, t0, 3             // a0 := entry's byte offset
   ld.d a0, a0, MIRROR_CLASS_VTABLE_OFFSET_64
                                    // a0 := ArtMethod*
   b NterpInvokeVirtual${range}     // args a0, a1, s5
2:
%  resolve_method_into_a0()
   b 1b


// invoke-super {vC, vD, vE, vF, vG}, meth@BBBB
// Format 35c: A|G|6f BBBB F|E|D|C
//
// Note: When the method_id references a method of a non-interface class, invoke-super is used to
// invoke the closest superclass's virtual method (as opposed to the one with the same method_id in
// the calling class).
// Note: In Dex files version 037 or later, if the method_id refers to an interface method,
// invoke-super is used to invoke the most specific, non-overridden version of that method defined
// on that interface. The same method restrictions hold as for invoke-virtual. In Dex files prior to
// version 037, having an interface method_id is illegal and undefined.
%def op_invoke_super(range=""):
   EXPORT_PC
   FETCH s5, count=2              // s5 := F|E|D|C or CCCC (range)
   FETCH_FROM_THREAD_CACHE a0, /*slow path*/2f, t0, t1
                                  // a0 := ArtMethod*
1:
%  fetch_receiver(reg="a1", vreg="s5", range=range)
                                  // a1 := fp[C] (this)
   beqz a1, common_errNullObject  // throw if null
   b NterpInvokeSuper${range}     // args a0, a1, s5
2:
%  resolve_method_into_a0()
   b 1b


// invoke-direct {vC, vD, vE, vF, vG}, meth@BBBB
// Format 35c: A|G|70 BBBB F|E|D|C
//
// Note: invoke-direct is used to invoke a non-static direct method (that is, an instance method
// that is by its nature non-overridable, namely either a private instance method or a constructor).
//
// For additional context on string init, see b/28555675. The object reference is replaced after
// the string factory call, so we disable thread-caching the resolution of string init, and skip
// fast paths out to managed ABI calls.
%def op_invoke_direct(range=""):
   EXPORT_PC
   FETCH s5, count=2               // s5 := F|E|D|C or CCCC (range)
   FETCH_FROM_THREAD_CACHE a0, /*slow path*/2f, t0, t1
                                   // a0 := ArtMethod*, never String.<init>
1:
%  fetch_receiver(reg="a1", vreg="s5", range=range)
                                   // a1 := fp[C] (this)
   beqz a1, common_errNullObject   // throw if null
   b NterpInvokeDirect${range}     // args a0, a1, s5
2:
%  resolve_method_into_a0()        #  a0 := ArtMethod* or String.<init>
   BRANCH_IF_BIT_CLEAR t0, a0, 0, 1b  // not string init
   bstrins.d a0, zero, 0, 0        // clear string-init bit
   b NterpInvokeStringInit${range}  // args a0, s5


// invoke-static {vC, vD, vE, vF, vG}, meth@BBBB
// Format 35c: A|G|71 BBBB F|E|D|C
//
// Note: invoke-static is used to invoke a static method (which is always considered a direct
// method).
%def op_invoke_static(range=""):
   EXPORT_PC
   // TODO: Unnecessary if A=0, and unnecessary if nterp-to-nterp.
   FETCH s5, count=2               // s5 := F|E|D|C or CCCC (range)
   FETCH_FROM_THREAD_CACHE a0, /*slow path*/1f, t0, t1
                                   // a0 := ArtMethod*
   b NterpInvokeStatic${range}     // arg a0, s5
1:
%  resolve_method_into_a0()
   b NterpInvokeStatic${range}     // arg a0, s5


// invoke-interface {vC, vD, vE, vF, vG}, meth@BBBB
// Format 35c: A|G|72 BBBB F|E|D|C
//
// Note: invoke-interface is used to invoke an interface method, that is, on an object whose
// concrete class isn't known, using a method_id that refers to an interface.
%def op_invoke_interface(range=""):
   EXPORT_PC
   FETCH s5, count=2      // s5 := F|E|D|C or CCCC (range)
   // T0 is eventually used to carry the "hidden argument" in the managed ABI.
   // This handler is tight on space, so we cache this arg in A0 and move it to T0 later.
   // Here, A0 is one of
   // (1) ArtMethod*
   // (2) ArtMethod* with LSB #1 set (default method)
   // (3) method index << 16 with LSB #0 set (j.l.Object method)
%  slow_path = add_slow_path(op_invoke_interface_slow_path)
   FETCH_FROM_THREAD_CACHE a0, $slow_path, t0, t1
.L${opcode}_resume:
%  fetch_receiver(reg="a1", vreg="s5", range=range)
                          // a1 := fp[C] (this)
   // Note: null case handled by SEGV handler.
   ld.wu t0, a1, MIRROR_OBJECT_CLASS_OFFSET
                          // t0 := klass object (32-bit addr)
   UNPOISON_HEAP_REF t0
   BRANCH_IF_BIT_SET t1, a0, 1, 3f
                          // LSB #1 is set; handle default method
   BRANCH_IF_BIT_SET t1, a0, 0, 4f
                          // LSB #0 is set; handle object method
   // no signal bits; it is a clean ArtMethod*
   ld.hu t1, a0, ART_METHOD_IMT_INDEX_OFFSET
                          // t1 := idx into interface method table (16-bit value)
2:
   ld.d t0, t0, MIRROR_CLASS_IMT_PTR_OFFSET_64
                          // t0 := base address of imt
   alsl.d t0, t1, t0, 3   // t0 := entry's address in imt
   ld.d a2, t0, 0         // a2 := ArtMethod*
   b NterpInvokeInterface${range}  // a0 (hidden arg), a1 (this), a2 (ArtMethod*), s5 (vregs)
3:
   addi.d a0, a0, -2      // a0 := default ArtMethod*, LSB #1 cleared
   ld.hu t1, a0, ART_METHOD_METHOD_INDEX_OFFSET
                          // t1 := method_index_ (16-bit value)
   // Default methods have a contract with art::IMTable.
   andi t1, t1, ART_METHOD_IMT_MASK
                          // t1 := idx into interface method table
   b 2b
4:
   // Interface methods on j.l.Object have a contract with NterpGetMethod.
   bstrpick.d t1, a0, 31, 16  // t1 := method index
   alsl.d t0, t1, t0, 3   // t0 := entry's byte offset, before vtable offset adjustment
   ld.d a0, t0, MIRROR_CLASS_VTABLE_OFFSET_64
   b NterpInvokeDirect${range}  // args a0, a1, s5


%def op_invoke_interface_slow_path():
%  resolve_method_into_a0()
   b .L${opcode}_resume


//
// invoke-kind/range {vCCCC .. vNNNN}, meth@BBBB
// Format 3rc: AA|op BBBB CCCC
// where NNNN = CCCC + AA - 1, that is A determines the count 0..255, and C determines the first
// register.
//

// invoke-virtual/range {vCCCC .. vNNNN}, meth@BBBB
// Format 3rc: AA|74 BBBB CCCC
//
// Note: invoke-virtual/range is used to invoke a normal virtual method (a method that is not
// private, static, or final, and is also not a constructor).
%def op_invoke_virtual_range():
%   op_invoke_virtual(range="Range")


// invoke-super/range {vCCCC .. vNNNN}, meth@BBBB
// Format 3rc: AA|75 BBBB CCCC
//
// Note: When the method_id references a method of a non-interface class, invoke-super/range is used
// to invoke the closest superclass's virtual method (as opposed to the one with the same method_id
// in the calling class).
// Note: In Dex files version 037 or later, if the method_id refers to an interface method,
// invoke-super/range is used to invoke the most specific, non-overridden version of that method
// defined on that interface. In Dex files prior to version 037, having an interface method_id is
// illegal and undefined.
%def op_invoke_super_range():
%   op_invoke_super(range="Range")


// invoke-direct/range {vCCCC .. vNNNN}, meth@BBBB
// Format 3rc: AA|76 BBBB CCCC
//
// Note: invoke-direct/range is used to invoke a non-static direct method (that is, an instance
// method that is by its nature non-overridable, namely either a private instance method or a
// constructor).
%def op_invoke_direct_range():
%   op_invoke_direct(range="Range")


// invoke-static/range {vCCCC .. vNNNN}, meth@BBBB
// Format 3rc: AA|77 BBBB CCCC
//
// Note: invoke-static/range is used to invoke a static method (which is always considered a direct
// method).
%def op_invoke_static_range():
%   op_invoke_static(range="Range")


// invoke-interface/range {vCCCC .. vNNNN}, meth@BBBB
// Format 3rc: AA|78 BBBB CCCC
//
// Note: invoke-interface/range is used to invoke an interface method, that is, on an object whose
// concrete class isn't known, using a method_id that refers to an interface.
%def op_invoke_interface_range():
%   op_invoke_interface(range="Range")


// invoke-polymorphic {vC, vD, vE, vF, vG}, meth@BBBB, proto@HHHH
// Format 45cc: A|G|fa BBBB F|E|D|C HHHH
//
// Note: Invoke the indicated signature polymorphic method. The result (if any) may be stored with
// an appropriate move-result* variant as the immediately subsequent instruction.
//
// The method reference must be to a signature polymorphic method, such as
// java.lang.invoke.MethodHandle.invoke or java.lang.invoke.MethodHandle.invokeExact.
//
// The receiver must be an object supporting the signature polymorphic method being invoked.
//
// The prototype reference describes the argument types provided and the expected return type.
//
// The invoke-polymorphic bytecode may raise exceptions when it executes. The exceptions are
// described in the API documentation for the signature polymorphic method being invoked.
//
// Present in Dex files from version 038 onwards.
%def op_invoke_polymorphic(range=""):
   EXPORT_PC
   FETCH s5, count=2  // s5 := F|E|D|C or CCCC (range)
   // No need to fetch the target method; the runtime handles it.
%  fetch_receiver(reg="s6", vreg="s5", range=range)
   beqz s6, common_errNullObject  // throw if null

   ld.d a0, sp, 0     // a0 := caller ArtMethod*
   move a1, xPC
   bl NterpGetShortyFromInvokePolymorphic  // args a0, a1
   move a1, s6
   b NterpInvokePolymorphic${range}  // args a0 (shorty), a1 (this), s5 (vregs)


// invoke-polymorphic/range {vCCCC .. vNNNN}, meth@BBBB, proto@HHHH
// Format 4rcc: AA|fb BBBB CCCC HHHH
// where NNNN = CCCC + AA - 1, that is A determines the count 0..255, and C determines the first
// register.
//
// Note: Invoke the indicated method handle. See the invoke-polymorphic description above for
// details.
//
// Present in Dex files from version 038 onwards.
%def op_invoke_polymorphic_range():
%   op_invoke_polymorphic(range="Range")


// invoke-custom {vC, vD, vE, vF, vG}, call_site@BBBB
// Format 35c: A|G|fc BBBB F|E|D|C
//
// Note: Resolves and invokes the indicated call site. The result from the invocation (if any) may
// be stored with an appropriate move-result* variant as the immediately subsequent instruction.
//
// This instruction executes in two phases: call site resolution and call site invocation.
//
// Call site resolution checks whether the indicated call site has an associated
// java.lang.invoke.CallSite instance. If not, the bootstrap linker method for the indicated call
// site is invoked using arguments present in the DEX file (see call_site_item). The bootstrap
// linker method returns a java.lang.invoke.CallSite instance that will then be associated with the
// indicated call site if no association exists. Another thread may have already made the
// association first, and if so execution of the instruction continues with the first associated
// java.lang.invoke.CallSite instance.
//
// Call site invocation is made on the java.lang.invoke.MethodHandle target of the resolved
// java.lang.invoke.CallSite instance. The target is invoked as if executing invoke-polymorphic
// (described above) using the method handle and arguments to the invoke-custom instruction as the
// arguments to an exact method handle invocation.
//
// Exceptions raised by the bootstrap linker method are wrapped in a java.lang.BootstrapMethodError.
// A BootstrapMethodError is also raised if:
// - the bootstrap linker method fails to return a java.lang.invoke.CallSite instance.
// - the returned java.lang.invoke.CallSite has a null method handle target.
// - the method handle target is not of the requested type.
//
// Present in Dex files from version 038 onwards.
%def op_invoke_custom(range=""):
   EXPORT_PC
   ld.d a0, sp, 0  // a0 := caller ArtMethod*
   move a1, xPC
   bl NterpGetShortyFromInvokeCustom  // args a0, a1
   move s5, a0     // s5 := shorty
   FETCH a0, 1     // a0 := BBBB
   FETCH s6, 2     // s6 := F|E|D|C or CCCC (range)
   b NterpInvokeCustom${range}  // args a0 (BBBB), s5 (shorty), s6 (vregs)


// invoke-custom/range {vCCCC .. vNNNN}, call_site@BBBB
// Format 3rc: AA|fd BBBB CCCC
// where NNNN = CCCC + AA - 1, that is A determines the count 0..255, and C determines the first
// register.
//
// Note: Resolve and invoke a call site. See the invoke-custom description above for details.
//
// Present in Dex files from version 038 onwards.
%def op_invoke_custom_range():
%  op_invoke_custom(range="Range")


// handler helpers

%def resolve_method_into_a0():
   move a0, xSELF
   ld.d a1, sp, 0  // We can't always rely on a0 = ArtMethod*.
   move a2, xPC
   move a3, xFP
   bl nterp_get_method


%def fetch_receiver(reg="", vreg="", range=""):
%  if range == 'Range':
     GET_VREG_OBJECT $reg, $vreg           // reg := refs[CCCC]
%  else:
     andi $reg, $vreg, 0xF                 // reg := C
     GET_VREG_OBJECT $reg, $reg            // reg := refs[C]


//
// These asm blocks are positioned in main.S for visibility to stack walking.
//
// Callee-saved registers of these blocks:
// s5: (regular) vreg ids F|E|D|C, (range) vreg id CCCC
// s6: quick code
// s7: shorty
// s9: argument count for the 0/1 argument path
// There is no callee-saved register left for a0, a1 and t0, so they are saved on the stack while
// getting the shorty.
//


// NterpInvokeVirtual
// a0: ArtMethod*
// a1: this
// s5: vreg ids F|E|D|C
%def nterp_invoke_virtual():
%  nterp_invoke_direct(uniq="invoke_virtual")


// NterpInvokeSuper
// a0: ArtMethod*
// a1: this
// s5: vreg ids F|E|D|C
%def nterp_invoke_super():
%  nterp_invoke_direct(uniq="invoke_super")


// NterpInvokeDirect
// a0: ArtMethod*
// a1: this
// s5: (regular) vreg ids F|E|D|C, (range) vreg id CCCC
%def nterp_invoke_direct(uniq="invoke_direct", range=""):
   ld.d s6, a0, ART_METHOD_QUICK_CODE_OFFSET_64
                                 // s6 := quick code
%  try_nterp(quick="s6", z0="t0", skip=f".L{uniq}_simple")
   bl NterpToNterpInstance${range}  // args a0, a1
   b .L${uniq}_next_op

.L${uniq}_simple:
%  if range == 'Range':
%    try_simple_args_range(vC="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", skip=f".L{uniq}_01", uniq=uniq)
%  else:
%    try_simple_args(v_fedc="s5", z0="t0", z1="t1", skip=f".L{uniq}_01", uniq=uniq)
%#:
   jirl ra, s6, 0                // (regular) args a0 - a5, (range) args a0 - a7 and stack
   b .L${uniq}_next_op

.L${uniq}_01:
   move s7, zero                 // initialize shorty reg
%  try_01_args(vreg="s5", shorty="s7", z0="t0", z1="t1", z2="t2", y0="s9", skip=f".L{uniq}_slow", call=f".L{uniq}_01_call", uniq=uniq, range=range)
                                 // if s7 := shorty, then maybe (a2, fa0) := fp[D] or fp[CCCC + 1]
.L${uniq}_01_call:
   jirl ra, s6, 0                // args a0, a1, and maybe a2, fa0
   beqz s7, .L${uniq}_next_op    // no shorty, no scalar return
%  maybe_float_returned(shorty="s7", z0="t0", z1="t1", uniq=f"{uniq}_0")
                                 // a0 := fa0 if float return
   b .L${uniq}_next_op

.L${uniq}_slow:
%  get_shorty_save_a0_a1(shorty="s7")
%  if range == 'Range':
%    slow_setup_args_range(shorty="s7", vC="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", z6="t6", z7="t7", uniq=uniq)
%  else:
%    slow_setup_args(shorty="s7", vregs="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", z6="t6", uniq=uniq)
%#:
   jirl ra, s6, 0                // args in a0-a5, fa0-fa4
%  maybe_float_returned(shorty="s7", z0="t0", z1="t1", uniq=f"{uniq}_1")
                                 // a0 := fa0 if float return
.L${uniq}_next_op:
   FETCH_ADVANCE_INST 3
   GET_INST_OPCODE t0
   GOTO_OPCODE t0


// NterpInvokeStringInit
// a0: ArtMethod*
// s5: (regular) vreg ids F|E|D|C, (range) vreg id CCCC
%def nterp_invoke_string_init(uniq="invoke_string_init", range=""):
   ld.d s6, a0, ART_METHOD_QUICK_CODE_OFFSET_64
                        // s6 := quick code
%  try_nterp(quick="s6", z0="t0", skip=f".L{uniq}_slow")
   bl NterpToNterpStringInit${range}  // arg a0
   b .L${uniq}_next_op

.L${uniq}_slow:
%  get_shorty_save_a0(shorty="s7")
%  if range == 'Range':
%    slow_setup_args_string_init_range(shorty="s7", vC="s5", z0="t0", z1="t1", z2="t2", z3="t3", uniq=uniq)
%  else:
%    slow_setup_args_string_init(shorty="s7", v_fedc="s5", z0="t0", z1="t1", z2="t2", uniq=uniq)
%#:
   jirl ra, s6, 0       // args (regular) a0 - a5, (range) a0 - a5

.L${uniq}_next_op:
%  fetch_receiver(reg="t0", vreg="s5", range=range)
                        // t0 := fp[C] (this)
%  subst_vreg_references(old="t0", new="a0", z0="t1", z1="t2", z2="t3", uniq=uniq)
   FETCH_ADVANCE_INST 3
   GET_INST_OPCODE t0
   GOTO_OPCODE t0


// NterpInvokeStatic
// a0: ArtMethod*
// s5: (regular) vreg ids F|E|D|C, (range) vreg id CCCC
%def nterp_invoke_static(uniq="invoke_static", range=""):
   ld.d s6, a0, ART_METHOD_QUICK_CODE_OFFSET_64
                               // s6 := quick code
%  try_nterp(quick="s6", z0="t0", skip=f".L{uniq}_simple")
   bl NterpToNterpStatic${range}  // arg a0
   b .L${uniq}_next_op

.L${uniq}_simple:
%  if range == 'Range':
%    try_simple_args_range(vC="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", arg_start="0", skip=f".L{uniq}_01", uniq=uniq)
%  else:
%    try_simple_args(v_fedc="s5", z0="t0", z1="t1", arg_start="0", skip=f".L{uniq}_01", uniq=uniq)
%#:
   jirl ra, s6, 0              // args (regular) a0 - a5, (range) a0 - a7 and maybe stack
   b .L${uniq}_next_op

.L${uniq}_01:
   move s7, zero               // initialize shorty reg
%  try_01_args_static(vreg="s5", shorty="s7", z0="t0", z1="t1", z2="t2", y0="s9", skip=f".L{uniq}_slow", call=f".L{uniq}_01_call", uniq=uniq, range=range)
                               // if s7 := shorty, then maybe (a1, fa0) := fp[C] or fp[CCCC]
.L${uniq}_01_call:
   jirl ra, s6, 0              // args a0, and maybe a1, fa0
   beqz s7, .L${uniq}_next_op  // no shorty, no scalar return
%  maybe_float_returned(shorty="s7", z0="t0", z1="t1", uniq=f"{uniq}_0")
                               // a0 := fa0 if float return
   b .L${uniq}_next_op

.L${uniq}_slow:
%  get_shorty_save_a0(shorty="s7")
%  if range == 'Range':
%    slow_setup_args_range(shorty="s7", vC="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", z6="t6", z7="t7", arg_start="0", uniq=uniq)
%  else:
%    slow_setup_args(shorty="s7", vregs="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", z6="t6", arg_start="0", uniq=uniq)
%#:
   jirl ra, s6, 0              // args (regular) a0 - a5 and fa0 - fa4, (range) a0 - a7 and fa0 - fa7 and maybe stack
%  maybe_float_returned(shorty="s7", z0="t0", z1="t1", uniq=f"{uniq}_1")
                               // a0 := fa0 if float return
.L${uniq}_next_op:
   FETCH_ADVANCE_INST 3
   GET_INST_OPCODE t0
   GOTO_OPCODE t0


// NterpInvokeInterface
// a0: the target interface method
//     - ignored in nterp-to-nterp transfer
//     - preserved through shorty calls
//     - side-loaded in T0 as a "hidden argument" in managed ABI transfer
// a1: this
// a2: ArtMethod*
// s5: vreg ids F|E|D|C
%def nterp_invoke_interface(uniq="invoke_interface", range=""):
   // We immediately adjust the incoming arguments to suit the rest of the invoke.
   move t0, a0                 // t0 := hidden arg, preserve until quick call
   move a0, a2                 // a0 := ArtMethod*

   ld.d s6, a0, ART_METHOD_QUICK_CODE_OFFSET_64
                               // s6 := quick code
%  try_nterp(quick="s6", z0="t1", skip=f".L{uniq}_simple")
   bl NterpToNterpInstance${range}  // args a0, a1
   b .L${uniq}_next_op

.L${uniq}_simple:
%  if range == 'Range':
%    try_simple_args_range(vC="s5", z0="t1", z1="t2", z2="t3", z3="t4", z4="t5", skip=f".L{uniq}_01", uniq=uniq)
%  else:
%    try_simple_args(v_fedc="s5", z0="t1", z1="t2", skip=f".L{uniq}_01", uniq=uniq)
%#:
   jirl ra, s6, 0              // args (regular) a0 - a5 and t0, (range) a0 - a7 and t0 and maybe stack
   b .L${uniq}_next_op

.L${uniq}_01:
   move s7, zero               // initialize shorty reg
%  try_01_args(vreg="s5", shorty="s7", z0="t1", z1="t2", z2="t3", y0="s9", interface=True, skip=f".L{uniq}_slow", call=f".L{uniq}_01_call", uniq=uniq, range=range)
                               // if s7 := shorty, then maybe (a2, fa0) := fp[D] or fp[CCCC + 1]
.L${uniq}_01_call:
   jirl ra, s6, 0              // args a0, a1, and t0, and maybe a2, fa0
   beqz s7, .L${uniq}_next_op  // no shorty, no scalar return
%  maybe_float_returned(shorty="s7", z0="t0", z1="t1", uniq=f"{uniq}_0")
                               // a0 := fa0 if float return
   b .L${uniq}_next_op

.L${uniq}_slow:
%  get_shorty_for_interface_save_a0_a1_t0(shorty="s7")
%  if range == 'Range':
%    slow_setup_args_range(shorty="s7", vC="s5", z0="t1", z1="t2", z2="t3", z3="t4", z4="t5", z5="t6", z6="t7", z7="t8", uniq=uniq)
%  else:
%    slow_setup_args(shorty="s7", vregs="s5", z0="t1", z1="t2", z2="t3", z3="t4", z4="t5", z5="t6", z6="t7", uniq=uniq)
%#:
   jirl ra, s6, 0              // args (regular) a0 - a5, fa0 - fa4, t0, (range) a0 - a7, fa0 - fa7, t0
%  maybe_float_returned(shorty="s7", z0="t0", z1="t1", uniq=f"{uniq}_1")
                               // a0 := fa0 if float return
.L${uniq}_next_op:
   FETCH_ADVANCE_INST 3
   GET_INST_OPCODE t0
   GOTO_OPCODE t0


// NterpInvokePolymorphic
// a0: shorty
// a1: receiver this
// s5: (regular) vreg ids F|E|D|C, (range) vreg id CCCC
%def nterp_invoke_polymorphic(uniq="invoke_polymorphic", range=""):
%  if range == "Range":
%    slow_setup_args_range(shorty="a0", vC="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", z6="t6", z7="t7", uniq=uniq)
%  else:
%    slow_setup_args(shorty="a0", vregs="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", z6="t6", uniq=uniq)
%#:
   // Managed ABI argument regs get spilled to stack and consumed by artInvokePolymorphic.
   bl art_quick_invoke_polymorphic  // args a1 - a7, fa0 - fa7, and maybe stack
   // Note: If float return, artInvokePolymorphic will place the value in A0, as Nterp expects.
   FETCH_ADVANCE_INST 4
   GET_INST_OPCODE t0
   GOTO_OPCODE t0


// NterpInvokeCustom
// a0: BBBB
// s5: shorty
// s6: (regular) vreg ids F|E|D|C, (range) vreg id CCCC
%def nterp_invoke_custom(uniq="invoke_custom", range=""):
%  if range == "Range":
%    slow_setup_args_range(shorty="s5", vC="s6", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", z6="t6", z7="t7", arg_start="0", uniq=uniq)
%  else:
%    slow_setup_args(shorty="s5", vregs="s6", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", z6="t6", arg_start="0", uniq=uniq)
%#:
   // Managed ABI argument regs get spilled to stack and consumed by artInvokeCustom.
   bl art_quick_invoke_custom  // args a0 - a7, fa0 - fa7, and maybe stack
   // Note: If float return, artInvokeCustom will place the value in A0, as Nterp expects.
   FETCH_ADVANCE_INST 3
   GET_INST_OPCODE t0
   GOTO_OPCODE t0


// NterpInvokeVirtualRange
// a0: ArtMethod*
// a1: this
// s5: vreg id CCCC
%def nterp_invoke_virtual_range():
%  nterp_invoke_direct(uniq="invoke_virtual_range", range="Range")


// NterpInvokeSuperRange
// a0: ArtMethod*
// a1: this
// s5: vreg id CCCC
%def nterp_invoke_super_range():
%  nterp_invoke_direct(uniq="invoke_super_range", range="Range")


// NterpInvokeDirectRange
// a0: ArtMethod*
// a1: this
// s5: vreg id CCCC
%def nterp_invoke_direct_range():
%  nterp_invoke_direct(uniq="invoke_direct_range", range="Range")


// NterpInvokeStringInitRange
// a0: ArtMethod*
// s5: vreg id CCCC
%def nterp_invoke_string_init_range():
%  nterp_invoke_string_init(uniq="invoke_string_init_range", range="Range")


// NterpInvokeStaticRange
// a0: ArtMethod*
// s5: vreg id CCCC
%def nterp_invoke_static_range():
%  nterp_invoke_static(uniq="invoke_static_range", range="Range")


// NterpInvokeInterfaceRange
// a0: the target interface method
//     - ignored in nterp-to-nterp transfer
//     - preserved through shorty calls
//     - side-loaded in T0 as a "hidden argument" in managed ABI transfer
// a1: this
// a2: ArtMethod*
// s5: vreg id CCCC
%def nterp_invoke_interface_range():
%  nterp_invoke_interface(uniq="invoke_interface_range", range="Range")


// NterpInvokePolymorphicRange
%def nterp_invoke_polymorphic_range():
%  nterp_invoke_polymorphic(uniq="invoke_polymorphic_range", range="Range")


// NterpInvokeCustomRange
%def nterp_invoke_custom_range():
%  nterp_invoke_custom(uniq="invoke_custom_range", range="Range")


// fast path and slow path helpers


// Input
// - quick: quick code ptr
// Temporaries: z0
%def try_nterp(quick="", z0="", skip=""):
   la.local $z0, ExecuteNterpImpl
   bne $z0, $quick, $skip


// Hardcoded
// - a0: ArtMethod*
// - xINST
// Input
// - v_fedc: vreg ids F|E|D|C
// Temporaries: z0, z1
%def try_simple_args(v_fedc="", z0="", z1="", arg_start="1", skip="", uniq=""):
   ld.w $z0, a0, ART_METHOD_ACCESS_FLAGS_OFFSET
   // The nterp-invoke-fast-path-flag for LoongArch64 has the RISC-V meaning: all parameters are
   // references. The managed ABI sign-extends integers and zero-extends references.
   BRANCH_IF_BIT_CLEAR $z0, $z0, ART_METHOD_NTERP_INVOKE_FAST_PATH_FLAG_BIT, $skip

   GET_INST_B $z0                    // z0 := A
%  if arg_start == "0":
     beqz $z0, .L${uniq}_simple_done  // A = 0: no further args.
%#:
   li.w $z1, 2
   blt $z0, $z1, .L${uniq}_simple_1  // A = 1
   beq $z0, $z1, .L${uniq}_simple_2  // A = 2
   li.w $z1, 4
   blt $z0, $z1, .L${uniq}_simple_3  // A = 3
   beq $z0, $z1, .L${uniq}_simple_4  // A = 4
   // A = 5
   GET_INST_A $z1                    // z1 := G
   GET_VREG_OBJECT a5, $z1
.L${uniq}_simple_4:
   bstrpick.d $z1, $v_fedc, 15, 12   // z1 := F
   GET_VREG_OBJECT a4, $z1
.L${uniq}_simple_3:
   bstrpick.d $z1, $v_fedc, 11, 8    // z1 := E
   GET_VREG_OBJECT a3, $z1
.L${uniq}_simple_2:
   bstrpick.d $z1, $v_fedc, 7, 4     // z1 := D
   GET_VREG_OBJECT a2, $z1
.L${uniq}_simple_1:
%  if arg_start == "0":
     andi $z1, $v_fedc, 0xF          // z1 := C
     GET_VREG_OBJECT a1, $z1
   // instance: a1 already set to "this"
.L${uniq}_simple_done:


// Range variant.
%def try_simple_args_range(vC="", z0="", z1="", z2="", z3="", z4="", skip="", arg_start="1", uniq=""):
   ld.w $z0, a0, ART_METHOD_ACCESS_FLAGS_OFFSET
   // See try_simple_args.
   BRANCH_IF_BIT_CLEAR $z0, $z0, ART_METHOD_NTERP_INVOKE_FAST_PATH_FLAG_BIT, $skip

   GET_INST_AA $z0                     // z0 := AA
%  if arg_start == "0":  # static:
     beqz $z0, .L${uniq}_simple_done   // AA = 0: no further args.
     alsl.d $z1, $vC, xFP, 2           // z1 := &FP[CCCC]
     li.w $z2, 2
     blt $z0, $z2, .L${uniq}_simple_1  // AA = 1
%  else:  # instance:
     li.w $z2, 2
     blt $z0, $z2, .L${uniq}_simple_done  // AA = 1, and a1 already loaded.
     alsl.d $z1, $vC, xFP, 2           // z1 := &FP[CCCC]
%#:
   // Here: z0, z1, z2 same values for static vs instance.
   beq $z0, $z2, .L${uniq}_simple_2  // AA = 2
   li.w $z2, 4
   blt $z0, $z2, .L${uniq}_simple_3  // AA = 3
   beq $z0, $z2, .L${uniq}_simple_4  // AA = 4
   li.w $z2, 6
   blt $z0, $z2, .L${uniq}_simple_5  // AA = 5
   beq $z0, $z2, .L${uniq}_simple_6  // AA = 6
   li.w $z2, 7
   beq $z0, $z2, .L${uniq}_simple_7  // AA = 7

   // AA >= 8: store in stack. Load/store from FP[CCCC + 7] upwards.
   andi $z2, $z0, 1                  // z2 := 1 if AA is odd
   alsl.d $z0, $z0, $z1, 2           // z0 := loop guard at top of stack
   addi.d $z3, $z1, 7*4              // z3 := &FP[CCCC + 7]
   addi.d $z4, sp, __SIZEOF_POINTER__ + 7*4
                                     // z4 := &OUT[CCCC + 7]
   bnez $z2, .L${uniq}_simple_loop_wide
                                     // if AA odd, branch to wide-copy
   ld.w $z2, $z3, 0
   st.w $z2, $z4, 0
   addi.d $z3, $z3, 4
   addi.d $z4, $z4, 4

.L${uniq}_simple_loop_wide:
   // TODO: Consider ensuring 64-bit stores are aligned.
   beq $z3, $z0, .L${uniq}_simple_7
   ld.d $z2, $z3, 0
   st.d $z2, $z4, 0
   addi.d $z3, $z3, 8
   addi.d $z4, $z4, 8
   b .L${uniq}_simple_loop_wide

   // Bottom 7 slots of OUT array never written; first args are passed with a1-a7.
.L${uniq}_simple_7:
   ld.wu a7, $z1, 6*4
.L${uniq}_simple_6:
   ld.wu a6, $z1, 5*4
.L${uniq}_simple_5:
   ld.wu a5, $z1, 4*4
.L${uniq}_simple_4:
   ld.wu a4, $z1, 3*4
.L${uniq}_simple_3:
   ld.wu a3, $z1, 2*4
.L${uniq}_simple_2:
   ld.wu a2, $z1, 1*4
.L${uniq}_simple_1:
%  if arg_start == "0":  # static:
     ld.wu a1, $z1, 0*4
%#:
.L${uniq}_simple_done:


// Check if a 0/1 arg invoke form is possible, set up a2 and fa0 if needed.
// If a return value expected, move possible float return to a0.
// Hardcoded: xINST, xPC, xFP, a0, a1, t0, fa0
// zN are temporaries, y0 is callee-save
%def try_01_args(vreg="", shorty="", z0="", z1="", z2="", y0="", interface=False, skip="", call="", uniq="", range=""):
%  if range == 'Range':
     GET_INST_AA $y0       // y0 := AA
%  else:
     GET_INST_B $y0        // y0 := A
%#:
   addi.d $y0, $y0, -2     // y0 := A - 2 or (range) AA - 2
   bgtz $y0, $skip         // 2+ args: slow path
   beqz $y0, .L${uniq}_01_shorty  // this and 1 arg: determine arg type with shorty
   // 0 args
%  try_01_args_peek_next(z0=z0)  # z0 is zero if invoke has scalar return
   bnez $z0, $call         // Non-scalar return, 0 args: make the call.
   // Scalar return, 0 args: determine return type with shorty

.L${uniq}_01_shorty:
   // Get shorty, stash in callee-save to be available on return.
   // When getting shorty, stash this fast path's A0 and A1, then restore.
%  if interface:
%    get_shorty_for_interface_save_a0_a1_t0(shorty=shorty)
%  else:
%    get_shorty_save_a0_a1(shorty=shorty)
%#:
   // shorty assigned
   bltz $y0, $call         // Scalar return, 0 args: make the call.
   // ins = 2: this and 1 arg. Load arg type.
   ld.b $z0, $shorty, 1    // z0 := first arg
   li.w $z1, 'L'           // ref type
%  if range == 'Range':
     alsl.d $z2, $vreg, xFP, 2  // z2 := &fp[CCCC]
     ld.wu a2, $z2, 4      // a2 := fp[CCCC + 1], zext
%  else:
     bstrpick.d $z2, $vreg, 7, 4  // z2 := D
     alsl.d $z2, $z2, xFP, 2  // z2 := &fp[D]
     ld.wu a2, $z2, 0      // a2 := fp[D], zext
%#:
   beq $z0, $z1, $call     // ref type: zero-extended in a2
   // non-'L' type
   movgr2fr.w fa0, a2      // overload of managed ABI, for one arg
   addi.w a2, a2, 0        // scalar type: sign-extended in a2
   // immediately followed by call


// Static variant.
%def try_01_args_static(vreg="", shorty="", z0="", z1="", z2="", y0="", skip="", call="", uniq="", range=""):
%  if range == 'Range':
     GET_INST_AA $y0         // y0 := AA
%  else:
     GET_INST_B $y0          // y0 := A
%#:
   addi.d $y0, $y0, -1       // y0 := A - 1 or (range) AA - 1
   bgtz $y0, $skip           // 2+ args: slow path
   beqz $y0, .L${uniq}_01_shorty  // 1 arg: determine arg type with shorty
   // 0 args
%  try_01_args_peek_next(z0=z0)  # z0 is zero if invoke has scalar return
   bnez $z0, $call           // Non-scalar return, 0 args: make the call.
   // Scalar return, 0 args: determine return type with shorty.

.L${uniq}_01_shorty:
   // Get shorty, stash in callee-save to be available on return.
   // When getting shorty, stash this fast path's A0 then restore.
%  get_shorty_save_a0(shorty=shorty)
   // shorty assigned
   bltz $y0, $call           // Scalar return, 0 args: make the call.
   // ins = 1: load arg type
   ld.b $z0, $shorty, 1      // z0 := first arg
   li.w $z1, 'L'             // ref type
%  if range == 'Range':
     alsl.d $z2, $vreg, xFP, 2  // z2 := &fp[CCCC]
%  else:
     andi $z2, $vreg, 0xF    // z2 := C
     alsl.d $z2, $z2, xFP, 2  // z2 := &fp[C]
%#:
   ld.wu a1, $z2, 0          // a1 := fp[C] or (range) fp[CCCC], zext
   beq $z0, $z1, $call       // ref type: zero-extended in a1
   // non-'L' type
   movgr2fr.w fa0, a1        // overload of managed ABI, for one arg
   addi.w a1, a1, 0          // scalar type: sign-extended in a1
   // immediately followed by call


%def try_01_args_peek_next(z0=""):
   FETCH $z0, count=3, width=8, byte=0
                                // z0 := next op
   srli.d $z0, $z0, 1           // drop bit #0
   addi.d $z0, $z0, -0x05       // z0 := zero if op is 0x0A or 0x0B


// The invoked method might return in FA0, via managed ABI.
// The next opcode, MOVE-RESULT{-WIDE}, expects the value in A0.
%def maybe_float_returned(shorty="", z0="", z1="", uniq=""):
   ld.b $z0, $shorty, 0  // z0 := first byte of shorty; type of return
   li.w $z1, 'F'         //
   beq $z0, $z1, .L${uniq}_float_return_move
   li.w $z1, 'D'         //
   bne $z0, $z1, .L${uniq}_float_return_done
.L${uniq}_float_return_move:
   // If fa0 carries a 32-bit float, the hi bits of fa0 are undefined. That is okay, because the next
   // opcode, move-result, will only read the lo 32-bits of a0.
   movfr2gr.d a0, fa0
.L${uniq}_float_return_done:


// The helpers below are plain C++ functions without suspend points, so the ArtMethod* slot does not
// need to be at sp during the call, and the saved reference in a1 cannot become stale. The CFA of
// the nterp frame comes from xREFS and does not depend on sp.

// Hardcoded:
// - a0: ArtMethod*
// - a1: this
%def get_shorty_save_a0_a1(shorty=""):
   addi.d sp, sp, -16
   st.d a0, sp, 0
   st.d a1, sp, 8
   bl NterpGetShorty  // arg a0
   move $shorty, a0
   ld.d a0, sp, 0
   ld.d a1, sp, 8
   addi.d sp, sp, 16


// Static variant.
// Hardcoded:
// - a0: ArtMethod*
%def get_shorty_save_a0(shorty=""):
   addi.d sp, sp, -16
   st.d a0, sp, 0
   bl NterpGetShorty  // arg a0
   move $shorty, a0
   ld.d a0, sp, 0
   addi.d sp, sp, 16


// Interface variant.
// Hardcoded:
// - a0: ArtMethod*
// - a1: this
// - t0: "hidden argument"
%def get_shorty_for_interface_save_a0_a1_t0(shorty=""):
   addi.d sp, sp, -32
   st.d a0, sp, 0
   st.d a1, sp, 8
   st.d t0, sp, 16
   ld.d a0, sp, 32        // a0 := caller ArtMethod*
   FETCH reg=a1, count=1  // a1 := BBBB method idx
   bl NterpGetShortyFromMethodId
   move $shorty, a0
   ld.d a0, sp, 0
   ld.d a1, sp, 8
   ld.d t0, sp, 16
   addi.d sp, sp, 32


// Hardcoded: xFP, xREFS
// Starting with vreg index 0, replace any old reference with new reference.
%def subst_vreg_references(old="", new="", z0="", z1="", z2="", uniq=""):
   move $z0, xFP             // z0 := &fp[0]
   move $z1, xREFS           // z1 := &refs[0]
.L${uniq}_subst_try:
   ld.wu $z2, $z1, 0
   bne $z2, $old, .L${uniq}_subst_next
   st.w $new, $z0, 0
   st.w $new, $z1, 0
.L${uniq}_subst_next:
   addi.d $z0, $z0, 4
   addi.d $z1, $z1, 4
   bne $z1, xFP, .L${uniq}_subst_try


// Hardcoded
// - a0: ArtMethod*
// - a1: this
// Input
// - vregs: F|E|D|C from dex
%def slow_setup_args(shorty="", vregs="", z0="", z1="", z2="", z3="", z4="", z5="", z6="", arg_start="1", uniq=""):
   // If A = 5, the fifth vreg is G. Otherwise, G is never read.
   GET_INST_A $z1                 // z1 := G
   bstrins.d $vregs, $z1, 19, 16  // vregs := G|F|E|D|C

   addi.d $z0, $shorty, 1   // z0 := first arg of shorty
   srli.d $z1, $vregs, 4*$arg_start
                            // z1 := (instance) G|F|E|D, (static) G|F|E|D|C
   li.w $z2, 'D'            // double
   li.w $z3, 'F'            // float
   li.w $z4, 'J'            // long
   li.w $z5, 'L'            // ref
   // linear scan through shorty: extract non-float vregs
%  if arg_start == "0":  # static can place vC into a1; instance already loaded "this" into a1.
%    load_vreg_in_gpr(gpr="a1", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, L=z5, z0=z6, done=f".L{uniq}_slow_fpr", uniq=f"{uniq}_0")
%  load_vreg_in_gpr(gpr="a2", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, L=z5, z0=z6, done=f".L{uniq}_slow_fpr", uniq=f"{uniq}_1")
%  load_vreg_in_gpr(gpr="a3", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, L=z5, z0=z6, done=f".L{uniq}_slow_fpr", uniq=f"{uniq}_2")
%  load_vreg_in_gpr(gpr="a4", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, L=z5, z0=z6, done=f".L{uniq}_slow_fpr", uniq=f"{uniq}_3")
%  load_vreg_in_gpr(gpr="a5", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, L=z5, z0=z6, done=f".L{uniq}_slow_fpr", uniq=f"{uniq}_4")

.L${uniq}_slow_fpr:
   addi.d $z0, $shorty, 1   // z0 := first arg of shorty
   srli.d $z1, $vregs, 4*$arg_start
                            // z1 := (instance) G|F|E|D, (static) G|F|E|D|C
   // linear scan through shorty: extract float/double vregs
%  load_vreg_in_fpr(fpr="fa0", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, z0=z5, done=f".L{uniq}_slow_done", uniq=f"{uniq}_0")
%  load_vreg_in_fpr(fpr="fa1", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, z0=z5, done=f".L{uniq}_slow_done", uniq=f"{uniq}_1")
%  load_vreg_in_fpr(fpr="fa2", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, z0=z5, done=f".L{uniq}_slow_done", uniq=f"{uniq}_2")
%  load_vreg_in_fpr(fpr="fa3", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, z0=z5, done=f".L{uniq}_slow_done", uniq=f"{uniq}_3")
%  if arg_start == "0":  # static can place G into fa4; instance has only 4 args.
%    load_vreg_in_fpr(fpr="fa4", shorty=z0, vregs=z1, D=z2, F=z3, J=z4, z0=z5, done=f".L{uniq}_slow_done", uniq=f"{uniq}_4")
%#:
.L${uniq}_slow_done:


// String-init variant: up to 4 args, no long/double/float args.
// Ref args ('L') loaded with a sign-extending load *must* be zero-extended to avoid subtle address
// bugs.
%def slow_setup_args_string_init(shorty="", v_fedc="", z0="", z1="", z2="", uniq=""):
   GET_INST_B $z0                  // z0 := A; possible values 1-5
   li.w $z1, 2
   blt $z0, $z1, .L${uniq}_slow_1  // A = 1
   li.w $z2, 'L'                   // z2 := ref type
   beq $z0, $z1, .L${uniq}_slow_2  // A = 2
   li.w $z1, 4
   blt $z0, $z1, .L${uniq}_slow_3  // A = 3
   beq $z0, $z1, .L${uniq}_slow_4  // A = 4

   // A = 5
   GET_INST_A $z0                  // z0 := G
%  get_vreg("a4", z0)
   ld.b $z1, $shorty, 4            // shorty RDEFG
   bne $z1, $z2, .L${uniq}_slow_4
   bstrpick.d a4, a4, 31, 0
.L${uniq}_slow_4:
   bstrpick.d $z1, $v_fedc, 15, 12  // z1 := F
%  get_vreg("a3", z1)
   ld.b $z1, $shorty, 3            // shorty RDEF
   bne $z1, $z2, .L${uniq}_slow_3
   bstrpick.d a3, a3, 31, 0
.L${uniq}_slow_3:
   bstrpick.d $z1, $v_fedc, 11, 8  // z1 := E
%  get_vreg("a2", z1)
   ld.b $z1, $shorty, 2            // shorty RDE
   bne $z1, $z2, .L${uniq}_slow_2
   bstrpick.d a2, a2, 31, 0
.L${uniq}_slow_2:
   bstrpick.d $z1, $v_fedc, 7, 4   // z1 := D
%  get_vreg("a1", z1)
   ld.b $z1, $shorty, 1            // shorty RD
   bne $z1, $z2, .L${uniq}_slow_1
   bstrpick.d a1, a1, 31, 0
.L${uniq}_slow_1:
   // "this" never read in string-init


// Range and static-range variant.
// Hardcoded
// - (caller) xPC, xINST, xFP
// - (callee) sp
// Input
// - vC: CCCC from dex
%def slow_setup_args_range(shorty="", vC="", z0="", z1="", z2="", z3="", z4="", z5="", z6="", z7="", arg_start="1", uniq=""):
   addi.d $z0, $shorty, 1     // z0 := first arg of shorty
   addi.d $z1, $vC, $arg_start  // z1 := (instance) CCCC+1, (static) CCCC
   move $z2, zero             // z2 := is_out_stack_needed false
   li.w $z3, 'D'              // double
   li.w $z4, 'F'              // float
   li.w $z5, 'J'              // long
   li.w $z6, 'L'              // ref

   // linear scan through shorty: extract non-float vregs
%  if arg_start == "0":  # static can place vCCCC into a1; instance already loaded "this" into a1.
%    load_vreg_in_gpr_range(gpr="a1", shorty=z0, idx=z1, D=z3, F=z4, J=z5, L=z6, z0=z7, done=f".L{uniq}_slow_fpr", uniq=f"{uniq}_1")
%  for i in range(2, 8):
%    load_vreg_in_gpr_range(gpr=f"a{i}", shorty=z0, idx=z1, D=z3, F=z4, J=z5, L=z6, z0=z7, done=f".L{uniq}_slow_fpr", uniq=f"{uniq}_{i}")
%  is_out_stack_needed(needed=z2, shorty=z0, D=z3, F=z4, z0=z1, uniq=uniq)

.L${uniq}_slow_fpr:
   addi.d $z0, $shorty, 1     // z0 := first arg of shorty
   addi.d $z1, $vC, $arg_start  // z1 := (instance) CCCC+1, (static) CCCC
   // linear scan through shorty: extract float/double vregs
%  for i in range(0, 8):
%    load_vreg_in_fpr_range(fpr=f"fa{i}", shorty=z0, idx=z1, D=z3, F=z4, J=z5, z0=z6, done=f".L{uniq}_slow_stack", uniq=f"{uniq}_{i}")
%  is_out_stack_needed_float(needed=z2, shorty=z0, D=z3, F=z4, z0=z1, uniq=uniq)

.L${uniq}_slow_stack:
   beqz $z2, .L${uniq}_slow_done  // No stack needed, skip it. Otherwise copy-paste it all with LD/SD.
   addi.d $z0, sp, 8          // z0 := base addr of out array
   alsl.d $z1, $vC, xFP, 2    // z1 := base addr of FP[CCCC]
   GET_INST_AA $z2            // z2 := AA, vreg count
   alsl.d $z2, $z2, $z1, 2    // z2 := loop guard, addr of one slot past top of xFP array
%  copy_vregs_to_out(out=z0, fp=z1, fp_top=z2, z0=z3, uniq=uniq)
.L${uniq}_slow_done:


// String-init variant: up to 4 args, no long/float/double args.
// Ref args ('L') loaded with a sign-extending load *must* be zero-extended to avoid subtle address
// bugs.
%def slow_setup_args_string_init_range(shorty="", vC="", z0="", z1="", z2="", z3="", uniq=""):
   GET_INST_AA $z0                 // z0 := AA; possible values 1-5
   li.w $z1, 2
   blt $z0, $z1, .L${uniq}_slow_1  // A = 1
   alsl.d $z2, $vC, xFP, 2         // z2 := &fp[CCCC]
   li.w $z3, 'L'                   // z3 := ref type
   beq $z0, $z1, .L${uniq}_slow_2  // A = 2
   li.w $z1, 4
   blt $z0, $z1, .L${uniq}_slow_3  // A = 3
   beq $z0, $z1, .L${uniq}_slow_4  // A = 4
   // A = 5
   ld.w a4, $z2, 4*4
   ld.b $z1, $shorty, 4
   bne $z1, $z3, .L${uniq}_slow_4
   bstrpick.d a4, a4, 31, 0
.L${uniq}_slow_4:
   ld.w a3, $z2, 3*4
   ld.b $z1, $shorty, 3
   bne $z1, $z3, .L${uniq}_slow_3
   bstrpick.d a3, a3, 31, 0
.L${uniq}_slow_3:
   ld.w a2, $z2, 2*4
   ld.b $z1, $shorty, 2
   bne $z1, $z3, .L${uniq}_slow_2
   bstrpick.d a2, a2, 31, 0
.L${uniq}_slow_2:
   ld.w a1, $z2, 1*4
   ld.b $z1, $shorty, 1
   bne $z1, $z3, .L${uniq}_slow_1
   bstrpick.d a1, a1, 31, 0
.L${uniq}_slow_1:
   // "this" never read in string-init


// Iterate through 4-bit vreg ids in the "vregs" register, load a non-FP value
// into one argument register.
%def load_vreg_in_gpr(gpr="", shorty="", vregs="", D="", F="", J="", L="", z0="", done="", uniq=""):
.L${uniq}_gpr_find:
   ld.b $z0, $shorty, 0      // z0 := next shorty arg spec
   addi.d $shorty, $shorty, 1  // increment char ptr
   beqz $z0, $done           // z0 == \0
   beq $z0, $F, .L${uniq}_gpr_skip_4_bytes
   beq $z0, $D, .L${uniq}_gpr_skip_8_bytes

   andi $gpr, $vregs, 0xF    // gpr := vreg id
   beq $z0, $J, .L${uniq}_gpr_load_8_bytes
%  get_vreg(gpr, gpr)        #  gpr := 32-bit load
   srli.d $vregs, $vregs, 4  // shift out the processed arg, one vreg
   bne $z0, $L, .L${uniq}_gpr_set
   bstrpick.d $gpr, $gpr, 31, 0
   b .L${uniq}_gpr_set       // and exit
.L${uniq}_gpr_load_8_bytes:
   GET_VREG_WIDE $gpr, $gpr  // gpr := 64-bit load
   srli.d $vregs, $vregs, 8  // shift out the processed arg, a vreg pair
   b .L${uniq}_gpr_set       // and exit

.L${uniq}_gpr_skip_8_bytes:
   srli.d $vregs, $vregs, 4  // shift out a skipped arg
.L${uniq}_gpr_skip_4_bytes:
   srli.d $vregs, $vregs, 4  // shift out a skipped arg
   b .L${uniq}_gpr_find
.L${uniq}_gpr_set:


// Iterate through 4-bit vreg ids in the "vregs" register, load a float or double
// value into one floating point argument register.
%def load_vreg_in_fpr(fpr="", shorty="", vregs="", D="", F="", J="", z0="", done="", uniq=""):
.L${uniq}_fpr_find:
   ld.b $z0, $shorty, 0      // z0 := next shorty arg spec
   addi.d $shorty, $shorty, 1  // increment char ptr
   beqz $z0, $done           // z0 == \0
   beq $z0, $F, .L${uniq}_fpr_load_4_bytes
   beq $z0, $D, .L${uniq}_fpr_load_8_bytes

   srli.d $vregs, $vregs, 4  // shift out a skipped arg, one vreg
   bne $z0, $J, .L${uniq}_fpr_find
   srli.d $vregs, $vregs, 4  // shift out one more skipped arg, for J
   b .L${uniq}_fpr_find

.L${uniq}_fpr_load_4_bytes:
   andi $z0, $vregs, 0xF
%  get_vreg_float(fpr, z0)
   srli.d $vregs, $vregs, 4  // shift out the processed arg, one vreg
   b .L${uniq}_fpr_set
.L${uniq}_fpr_load_8_bytes:
   andi $z0, $vregs, 0xF
   GET_VREG_DOUBLE $fpr, $z0
   srli.d $vregs, $vregs, 8  // shift out the processed arg, a vreg pair
.L${uniq}_fpr_set:


// Range variant
%def load_vreg_in_gpr_range(gpr="", shorty="", idx="", D="", F="", J="", L="", z0="", done="", uniq=""):
.L${uniq}_gpr_range_find:
   ld.b $z0, $shorty, 0        // z0 := next shorty arg
   addi.d $shorty, $shorty, 1  // increment char ptr
   beqz $z0, $done             // z0 == \0
   beq $z0, $F, .L${uniq}_gpr_range_skip_1_vreg
   beq $z0, $D, .L${uniq}_gpr_range_skip_2_vreg

   beq $z0, $J, .L${uniq}_gpr_range_load_2_vreg
%  get_vreg(gpr, idx)
   addi.d $idx, $idx, 1
   bne $z0, $L, .L${uniq}_gpr_range_done
   bstrpick.d $gpr, $gpr, 31, 0
   b .L${uniq}_gpr_range_done
.L${uniq}_gpr_range_load_2_vreg:
   GET_VREG_WIDE $gpr, $idx
   addi.d $idx, $idx, 2
   b .L${uniq}_gpr_range_done

.L${uniq}_gpr_range_skip_2_vreg:
   addi.d $idx, $idx, 1
.L${uniq}_gpr_range_skip_1_vreg:
   addi.d $idx, $idx, 1
   b .L${uniq}_gpr_range_find
.L${uniq}_gpr_range_done:


// Range variant.
%def load_vreg_in_fpr_range(fpr="", shorty="", idx="", D="", F="", J="", z0="", done="", uniq=""):
.L${uniq}_fpr_range_find:
   ld.b $z0, $shorty, 0      // z0 := next shorty arg
   addi.d $shorty, $shorty, 1  // increment char ptr
   beqz $z0, $done           // z0 == \0
   beq $z0, $F, .L${uniq}_fpr_range_load_4_bytes
   beq $z0, $D, .L${uniq}_fpr_range_load_8_bytes

   addi.d $idx, $idx, 1      // increment idx
   bne $z0, $J, .L${uniq}_fpr_range_find
   addi.d $idx, $idx, 1      // increment once more for J
   b .L${uniq}_fpr_range_find

.L${uniq}_fpr_range_load_4_bytes:
   move $z0, $idx
%  get_vreg_float(fpr, z0)
   addi.d $idx, $idx, 1
   b .L${uniq}_fpr_range_set
.L${uniq}_fpr_range_load_8_bytes:
   move $z0, $idx
   GET_VREG_DOUBLE $fpr, $z0
   addi.d $idx, $idx, 2
.L${uniq}_fpr_range_set:


%def is_out_stack_needed(needed="", shorty="", D="", F="", z0="", uniq=""):
.L${uniq}_scan_arg:
   ld.b $z0, $shorty, 0
   addi.d $shorty, $shorty, 1
   beqz $z0, .L${uniq}_scan_done
   beq $z0, $F, .L${uniq}_scan_arg
   beq $z0, $D, .L${uniq}_scan_arg
   li.w $needed, 1
.L${uniq}_scan_done:


%def is_out_stack_needed_float(needed="", shorty="", D="", F="", z0="", uniq=""):
   bnez $needed, .L${uniq}_scan_float_done
.L${uniq}_scan_float_arg:
   ld.b $z0, $shorty, 0
   addi.d $shorty, $shorty, 1
   beqz $z0, .L${uniq}_scan_float_done
   beq $z0, $F, .L${uniq}_scan_float_found
   beq $z0, $D, .L${uniq}_scan_float_found
   b .L${uniq}_scan_float_arg
.L${uniq}_scan_float_found:
   li.w $needed, 1
.L${uniq}_scan_float_done:


%def copy_vregs_to_out(out="", fp="", fp_top="", z0="", uniq=""):
   sub.d $z0, $fp_top, $fp  // z0 := byte range
   BRANCH_IF_BIT_CLEAR $z0, $z0, 2, .L${uniq}_copy_wide
                          // branch if even count of slots
   ld.w $z0, $fp, 0
   st.w $z0, $out, 0
   addi.d $fp, $fp, 4
   addi.d $out, $out, 4
.L${uniq}_copy_wide:
   beq $fp, $fp_top, .L${uniq}_copy_done
   ld.d $z0, $fp, 0
   st.d $z0, $out, 0
   addi.d $fp, $fp, 8
   addi.d $out, $out, 8
   b .L${uniq}_copy_wide
.L${uniq}_copy_done:


// NterpToNterpInstance
// a0: ArtMethod*
// a1: this
%def nterp_to_nterp_instance():
%  nterp_to_nterp(how_vC="in_a1", uniq="n2n_instance")


// NterpToNterpStringInit
// a0: ArtMethod*
%def nterp_to_nterp_string_init():
%  nterp_to_nterp(how_vC="skip", uniq="n2n_string_init")


// NterpToNterpStatic
// a0: ArtMethod*
%def nterp_to_nterp_static():
%  nterp_to_nterp(a1_instance=False, how_vC="load", uniq="n2n_static")


// NterpToNterpInstanceRange
%def nterp_to_nterp_instance_range():
%  nterp_to_nterp(how_vC="in_a1", uniq="n2n_instance_range", range="Range")


// NterpToNterpStringInitRange
%def nterp_to_nterp_string_init_range():
%  nterp_to_nterp(how_vC="skip", uniq="n2n_string_init_range", range="Range")


// NterpToNterpStaticRange
%def nterp_to_nterp_static_range():
%  nterp_to_nterp(a1_instance=False, how_vC="load", uniq="n2n_static_range", range="Range")


// helpers


// The frame setup saves the caller's registers first, so the callee-saved scratch registers other
// than s5 (vregs) are free here. No calls happen before the callee's registers are in place.
%def nterp_to_nterp(a1_instance=True, how_vC="", uniq="", range=""):
   .cfi_startproc
%  setup_nterp_frame(cfi_refs="29", refs="s6", fp="s7", pc="s9", regs="a2", spills_sp="t0", cfi_spills_sp="12", z0="t1", z1="t2", uniq=uniq)
       // s6  := callee xREFS
       // s7  := callee xFP
       // s9  := callee xPC
       // a2  := fp/refs vreg count
       // t0  := post-spills pre-frame sp (unused here)
       // sp  := post-frame callee sp
%  if range == 'Range':
%    n2n_arg_move_range(refs="s6", fp="s7", regs="a2", vC="s5", z0="t0", z1="t1", z2="t2", z3="t3", z4="t4", z5="t5", a1_instance=a1_instance, how_vC=how_vC, uniq=uniq)
%  else:
%    n2n_arg_move(refs="s6", fp="s7", regs="a2", v_fedc="s5", z0="t0", z1="t1", z2="t2", z3="t3", a1_instance=a1_instance, how_vC=how_vC, uniq=uniq)
%#:
   move xREFS, s6
   CFI_DEF_CFA_BREG_PLUS_UCONST CFI_REFS, -8, NTERP_SIZE_SAVE_CALLEE_SAVES
   move xFP, s7
   move xPC, s9
   CFI_DEFINE_DEX_PC_WITH_OFFSET(/*tmpReg*/CFI_TMP, /*dexReg*/CFI_DEX, /*dexOffset*/0)

   START_EXECUTING_INSTRUCTIONS
   .cfi_endproc


// See runtime/nterp_helpers.cc for a diagram of the setup.
// Hardcoded
// - a0 - ArtMethod*
// Input
// - \cfi_refs: dwarf register number of \refs, for CFI
// - \cfi_spills_sp: dwarf register number of \spills_sp, for CFI
// - \uniq: string to ensure unique symbolic labels between instantiations
// Output
// - sp: adjusted downward for callee-saves and nterp frame
// - \refs: callee xREFS
// - \fp: callee xFP
// - \pc: callee xPC
// - \regs: register count in \refs
// - \ins: in count
// - \spills_sp: stack pointer after reg spills
%def setup_nterp_frame(cfi_refs="", refs="", fp="", pc="", regs="", ins="zero", spills_sp="", cfi_spills_sp="", z0="", z1="", uniq=""):
   // Check guard page for stack overflow. The fault handler expects this exact address.
   li.w $z0, -STACK_OVERFLOW_RESERVED_BYTES
   ldx.w $z0, sp, $z0

   INCREASE_FRAME NTERP_SIZE_SAVE_CALLEE_SAVES
                        // sp := sp - callee-saves
   SETUP_NTERP_SAVE_CALLEE_SAVES

   ld.d $pc, a0, ART_METHOD_DATA_OFFSET_64
   FETCH_CODE_ITEM_INFO code_item=$pc, regs=$regs, outs=$z0, ins=$ins
                        // pc   := callee dex array
                        // regs := vreg count for fp array and refs array
                        // z0   := vreg count for outs array
                        // ins  := vreg count for ins array

   // Compute required frame size: ((2 * \regs) + \z0) * 4 + 24
   // - The register array and reference array each have \regs number of slots.
   // - The out array has \z0 slots.
   // - Each register slot is 4 bytes.
   // - Additional 24 bytes for 3 fields: saved frame pointer, dex pc, and ArtMethod*.
   alsl.d $z1, $regs, $z0, 1
   slli.d $z1, $z1, 2
   addi.d $z1, $z1, 24  // z1 := frame size, without alignment padding

   // compute new stack pointer
   sub.d $z1, sp, $z1
   // 16-byte alignment.
   bstrins.d $z1, zero, 3, 0  // z1 := new sp

   // Set \refs to base of reference array. Align to pointer size for the frame pointer and dex pc
   // pointer, below the reference array.
   alsl.d $z0, $z0, $z1, 2  // z0 := out array size in bytes
   addi.d $refs, $z0, 28    //     + 24 bytes for 3 fields, plus 4 for alignment slack.
   bstrins.d $refs, zero, 2, 0
                         // refs := refs array base

   // Set \fp to base of register array, above the reference array. This region is already aligned.
   alsl.d $fp, $regs, $refs, 2
                         // fp := fp array base

   // Set up the stack pointer.
   move $spills_sp, sp   // spills_sp := old sp
   .cfi_def_cfa_register $cfi_spills_sp
   move sp, $z1          // sp := new sp
   st.d $spills_sp, $refs, -8
   // The CFA rule is now a dwarf expression, because the nterp frame offset for SP is a dynamic
   // value, and thus SP cannot help compute CFA. For the duration of the nterp frame, CFI
   // directives cannot adjust this CFA rule, but may still capture CFI for register spills as
   // "register + offset" with a dwarf expression.
   CFI_DEF_CFA_BREG_PLUS_UCONST $cfi_refs, -8, NTERP_SIZE_SAVE_CALLEE_SAVES

   // Put nulls in reference array.
   beqz $regs, .L${uniq}_ref_zero_done
   move $z0, $refs       // z0 := address iterator
.L${uniq}_ref_zero:
   // Write in 8-byte increments, so fp[0] gets zero'ed too, if \regs is odd.
   st.d zero, $z0, 0
   addi.d $z0, $z0, 8
   bltu $z0, $fp, .L${uniq}_ref_zero
.L${uniq}_ref_zero_done:
   // Save the ArtMethod*.
   st.d a0, sp, 0


// Copy one vreg from the caller to the callee.
// - offset: byte offset of the vreg in the caller's arrays, clobbered
// - idx: index of the argument
// - fp_args, refs_args: address of the first argument in the callee's arrays
%def n2n_copy_vreg(offset="", idx="", fp_args="", refs_args="", z0=""):
   ldx.w $z0, xFP, $offset
   ldx.w $offset, xREFS, $offset
   st.w $z0, $fp_args, $idx*4
   st.w $offset, $refs_args, $idx*4


// Hardcoded
// - (caller) xINST, xFP, xREFS, xPC
// - a0: ArtMethod*
// - a1: this, for instance invoke
%def n2n_arg_move(refs="", fp="", regs="", v_fedc="", z0="", z1="", z2="", z3="", a1_instance=True, how_vC="", uniq=""):
   GET_INST_B $z0             // z0 := A (arg count)

%  if not a1_instance:
     beqz $z0, .L${uniq}_arg_done
%#:
   // A >= 1, decide and branch
   li.w $z1, 2
   sub.d $z2, $regs, $z0      // z2 := regs - A; vC's index in fp
   alsl.d $z3, $z2, $fp, 2    // z3 := addr of fp[C]
   alsl.d $z2, $z2, $refs, 2  // z2 := addr of refs[C]
   blt $z0, $z1, .L${uniq}_arg_1
   beq $z0, $z1, .L${uniq}_arg_2
   li.w $z1, 4
   blt $z0, $z1, .L${uniq}_arg_3
   beq $z0, $z1, .L${uniq}_arg_4

   // A = 5. The vreg id is extracted as a byte offset, that is, multiplied by 4.
   srli.d $z0, xINST, 8-2
   andi $z0, $z0, 0xF<<2      // z0 := G*4
%  n2n_copy_vreg(offset=z0, idx="4", fp_args=z3, refs_args=z2, z0=z1)
.L${uniq}_arg_4:
   srli.d $z0, $v_fedc, 12-2
   andi $z0, $z0, 0xF<<2      // z0 := F*4
%  n2n_copy_vreg(offset=z0, idx="3", fp_args=z3, refs_args=z2, z0=z1)
.L${uniq}_arg_3:
   srli.d $z0, $v_fedc, 8-2
   andi $z0, $z0, 0xF<<2      // z0 := E*4
%  n2n_copy_vreg(offset=z0, idx="2", fp_args=z3, refs_args=z2, z0=z1)
.L${uniq}_arg_2:
   srli.d $z0, $v_fedc, 4-2
   andi $z0, $z0, 0xF<<2      // z0 := D*4
%  n2n_copy_vreg(offset=z0, idx="1", fp_args=z3, refs_args=z2, z0=z1)
.L${uniq}_arg_1:
%  if how_vC == "in_a1":
     // a1 = xFP[C] from earlier stage of instance invoke
     st.w a1, $z3, 0*4        // fp[C] := a1
     st.w a1, $z2, 0*4        // refs[C] := a1
%  elif how_vC == "skip":
     // string init doesn't read "this"
%  elif how_vC == "load":
     // static method loads vC just like other vregs
     slli.d $z0, $v_fedc, 2
     andi $z0, $z0, 0xF<<2    // z0 := C*4
%    n2n_copy_vreg(offset=z0, idx="0", fp_args=z3, refs_args=z2, z0=z1)
%#:
.L${uniq}_arg_done:


%def n2n_arg_move_range(refs="", fp="", regs="", vC="", z0="", z1="", z2="", z3="", z4="", z5="", a1_instance=True, how_vC="", uniq=""):
   GET_INST_AA $z0          // z0 := AA (arg count)

%  if not a1_instance:
     beqz $z0, .L${uniq}_arg_range_done
%#:
   // AA >= 1, iterator setup
   sub.d $z4, $regs, $z0      // z4 := regs - AA; starting idx in fp and refs
   alsl.d $z1, $vC, xREFS, 2  // z1 := addr of xREFS[CCCC]
   alsl.d $z2, $vC, xFP, 2    // z2 := addr of xFP[CCCC]
   alsl.d $z3, $z4, $refs, 2  // z3 := addr of refs[z4]
   alsl.d $z4, $z4, $fp, 2    // z4 := addr of fp[z4]

   BRANCH_IF_BIT_CLEAR $z0, $z0, 0, .L${uniq}_arg_range_copy_wide
                           // branch if AA is even
   // AA is odd, transfer one slot. Apply some optimizations.
%  if how_vC == "in_a1":
     st.w a1, $z3, 0
     st.w a1, $z4, 0
%  elif how_vC == "skip":
     // string init doesn't read "this"
%  elif how_vC == "load":
     ld.w $z0, $z1, 0
     ld.w $z5, $z2, 0
     st.w $z0, $z3, 0
     st.w $z5, $z4, 0
%#:
   addi.d $z1, $z1, 4
   addi.d $z2, $z2, 4
   addi.d $z3, $z3, 4
   addi.d $z4, $z4, 4
.L${uniq}_arg_range_copy_wide:
   // Even count of vreg slots, apply LD.D/ST.D.
   beq $z3, $fp, .L${uniq}_arg_range_done  // terminate loop if refs[regs] == fp[0]
   ld.d $z0, $z1, 0
   ld.d $z5, $z2, 0
   st.d $z0, $z3, 0
   st.d $z5, $z4, 0
   addi.d $z1, $z1, 8
   addi.d $z2, $z2, 8
   addi.d $z3, $z3, 8
   addi.d $z4, $z4, 8
   b .L${uniq}_arg_range_copy_wide
.L${uniq}_arg_range_done:


//
// Nterp entry point helpers
//


// Hardcoded:
// - a0: ArtMethod*
%def setup_ref_args_and_go(fp="", refs="", refs_end="", spills_sp="", z0="", z1="", done=""):
   // Store managed-ABI register args into fp/refs arrays.
%  for i in range(7):
%    store_ref_to_vreg(gpr=f"a{i + 1}", idx=str(i), fp=fp, refs=refs, refs_end=refs_end, z0=z0, done=done)
%#:
   // We drained arg registers, so continue from caller's stack.
   // A ref arg is 4 bytes, so the continuation offset is well known.
   addi.d $fp, $fp, 7*4
   addi.d $refs, $refs, 7*4
   addi.d $z0, $spills_sp, (NTERP_SIZE_SAVE_CALLEE_SAVES + 8 + 7*4)
       // z0 := out array base addr + 7 vreg slots
.Lentry_ref_stack:
   ld.w $z1, $z0, 0
   st.w $z1, $fp, 0
   st.w $z1, $refs, 0
   addi.d $z0, $z0, 4
   addi.d $fp, $fp, 4
   addi.d $refs, $refs, 4
   bne $refs, $refs_end, .Lentry_ref_stack

   b $done


// \fp and \refs are unmodified.
%def store_ref_to_vreg(gpr="", idx="", fp="", refs="", refs_end="", z0="", done=""):
   st.w $gpr, $fp, $idx*4
   st.w $gpr, $refs, $idx*4
   addi.d $z0, $refs, ($idx+1)*4
   beq $z0, $refs_end, $done


// \fp and \refs are used as array base addrs, unmodified.
%def store_gpr_to_vreg(gpr="", offset="", shorty="", fp="", refs="", z0="", D="", F="", J="", L="", next=""):
.Lentry_arg_${gpr}:
   ld.b $z0, $shorty, 0      // z0 := shorty type
   addi.d $shorty, $shorty, 1  // Increment char ptr.
   beqz $z0, $next           // z0 = \0: finished shorty pass
   beq $z0, $D, .Lentry_arg_skip_double_${gpr}
   beq $z0, $F, .Lentry_arg_skip_float_${gpr}

   beq $z0, $J, .Lentry_arg_long_${gpr}
   stx.w $gpr, $fp, $offset
   bne $z0, $L, .Lentry_arg_finish_${gpr}
   stx.w $gpr, $refs, $offset
   b .Lentry_arg_finish_${gpr}
.Lentry_arg_skip_double_${gpr}:
   addi.d $offset, $offset, 4
.Lentry_arg_skip_float_${gpr}:
   addi.d $offset, $offset, 4
   b .Lentry_arg_${gpr}
.Lentry_arg_long_${gpr}:
   stx.d $gpr, $fp, $offset
   addi.d $offset, $offset, 4
.Lentry_arg_finish_${gpr}:
   addi.d $offset, $offset, 4


// \fp is used as array base addr, unmodified.
%def store_fpr_to_vreg(fpr="", offset="", shorty="", fp="", z0="", D="", F="", J="", next=""):
.Lentry_farg_${fpr}:
   ld.b $z0, $shorty, 0      // z0 := shorty type
   addi.d $shorty, $shorty, 1  // Increment char ptr.
   beqz $z0, $next           // z0 = \0: finished shorty pass
   beq $z0, $D, .Lentry_farg_double_${fpr}
   beq $z0, $F, .Lentry_farg_float_${fpr}
   addi.d $offset, $offset, 4
   bne $z0, $J, .Lentry_farg_${fpr}
   addi.d $offset, $offset, 4
   b .Lentry_farg_${fpr}

.Lentry_farg_float_${fpr}:
   fstx.s $fpr, $fp, $offset
   b .Lentry_farg_finish_${fpr}
.Lentry_farg_double_${fpr}:
   fstx.d $fpr, $fp, $offset
   addi.d $offset, $offset, 4
.Lentry_farg_finish_${fpr}:
   addi.d $offset, $offset, 4


// \outs, \fp, \refs are used as iterators, modified.
%def store_outs_to_vregs(outs="", shorty="", fp="", refs="", z0="", z1="", D="", F="", J="", L="", next=""):
.Lentry_stack:
   ld.b $z0, $shorty, 0      // z0 := next shorty arg spec
   addi.d $shorty, $shorty, 1  // Increment char ptr.
   beqz $z0, $next           // z0 == \0
   beq $z0, $F, .Lentry_stack_next_4
   beq $z0, $D, .Lentry_stack_next_8
   beq $z0, $J, .Lentry_stack_long
   // 32-bit arg
   ld.w $z1, $outs, 0
   st.w $z1, $fp, 0
   bne $z0, $L, .Lentry_stack_next_4
   // and also a ref
   st.w $z1, $refs, 0
.Lentry_stack_next_4:
   addi.d $outs, $outs, 4
   addi.d $fp, $fp, 4
   addi.d $refs, $refs, 4
   b .Lentry_stack
.Lentry_stack_long:
   ld.d $z1, $outs, 0
   st.d $z1, $fp, 0
.Lentry_stack_next_8:
   addi.d $outs, $outs, 8
   addi.d $fp, $fp, 8
   addi.d $refs, $refs, 8
   b .Lentry_stack


// \outs, \fp are used as iterators, modified.
%def store_float_outs_to_vregs(outs="", shorty="", fp="", z0="", D="", F="", J="", next=""):
.Lentry_fstack:
   ld.b $z0, $shorty, 0      // z0 := next shorty arg spec
   addi.d $shorty, $shorty, 1  // Increment char ptr.
   beqz $z0, $next           // z0 == \0
   beq $z0, $F, .Lentry_fstack_float
   beq $z0, $D, .Lentry_fstack_double
   beq $z0, $J, .Lentry_fstack_next_8
   // 32-bit arg
   addi.d $outs, $outs, 4
   addi.d $fp, $fp, 4
   b .Lentry_fstack
.Lentry_fstack_float:
   ld.w $z0, $outs, 0
   st.w $z0, $fp, 0
   addi.d $outs, $outs, 4
   addi.d $fp, $fp, 4
   b .Lentry_fstack
.Lentry_fstack_double:
   ld.d $z0, $outs, 0
   st.d $z0, $fp, 0
.Lentry_fstack_next_8:
   addi.d $outs, $outs, 8
   addi.d $fp, $fp, 8
   b .Lentry_fstack
