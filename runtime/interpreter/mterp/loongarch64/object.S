// check-cast vAA, type@BBBB
// Format 21c: AA|1f BBBB
// Throw a ClassCastException if the reference in the given register cannot be cast to the indicated
// type.
%def op_check_cast():
   FETCH_FROM_THREAD_CACHE /*expected klass*/a1, .L${opcode}_miss, t0, t1
.L${opcode}_miss_resume:

   GET_INST_AA t0             // t0 := AA
%  get_vreg("a0", "t0", is_unsigned=True)  # a0 := fp[AA], zext
   beqz a0, .L${opcode}_next  // null
   ld.wu a2, a0, MIRROR_OBJECT_CLASS_OFFSET  // a2 := actual klass
   UNPOISON_HEAP_REF a2
   // Fast path: compare without read barrier.
%  slow_path = add_slow_path(op_check_cast_slow_path, "t0", "t1", "t2")
   bne a1, a2, $slow_path     // args a0, a1, a2

.L${opcode}_next:
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t0
   GOTO_OPCODE t0

.L${opcode}_miss:
   EXPORT_PC
   move a0, xSELF
   ld.d a1, sp, 0  // caller ArtMethod*
   move a2, xPC
   bl nterp_get_class
   move a1, a0
   b .L${opcode}_miss_resume


// Checks cases for (1) interface, (2) array, and (3) super classes.
// Hardcoded: a0 (obj), a1 (expected klass), a2 (actual klass)
//
// Note. We don't do read barriers for simplicity. However, this means that fetched objects may be a
// from-space reference. That's OK as we only fetch constant information from the references. This
// also means that some of the comparisons below may lead to false negative due to stale data, so
// all negative cases must pass through the runtime, via potential read barrier.
%def op_check_cast_slow_path(z0, z1, z2):
   // Interface check: cut to runtime.
   ld.wu $z0, a1, MIRROR_CLASS_ACCESS_FLAGS_OFFSET
   BRANCH_IF_BIT_SET $z0, $z0, MIRROR_CLASS_IS_INTERFACE_FLAG_BIT, .L${opcode}_runtime

   // Array check handled below.
   ld.wu $z0, a1, MIRROR_CLASS_COMPONENT_TYPE_OFFSET
   // Defer z0 unpoison to array path.
   bnez $z0, .L${opcode}_array

   // Super check: find expected class, else cut to runtime.
.L${opcode}_super:
   ld.wu a2, a2, MIRROR_CLASS_SUPER_CLASS_OFFSET
   UNPOISON_HEAP_REF a2
   beq a2, a1, .L${opcode}_next
   bnez a2, .L${opcode}_super

.L${opcode}_runtime:
   TEST_IF_MARKING $z0, .L${opcode}_mark
.L${opcode}_mark_resume:
   EXPORT_PC
   bl art_quick_check_instance_of  // args a0 (obj), a1 (expected klass)
   b .L${opcode}_next

.L${opcode}_mark:
   bl art_quick_read_barrier_mark_reg05  // a1, expected klass
   b .L${opcode}_mark_resume

.L${opcode}_array:
   UNPOISON_HEAP_REF $z0          // z0 = expected.component
   ld.wu $z1, a2, MIRROR_CLASS_COMPONENT_TYPE_OFFSET  // z1 := actual.component
   beqz $z1, .L${opcode}_runtime  // null: actual not an array
   UNPOISON_HEAP_REF $z1
   ld.wu $z2, $z0, MIRROR_CLASS_SUPER_CLASS_OFFSET  // z2 := expected.component.super
   // z2 can skip unpoison for null check
   bnez $z2, .L${opcode}_runtime  // super type exists
   // expected.component.super is null: expected is either Object[] or primitive array.
   ld.hu $z2, $z0, MIRROR_CLASS_OBJECT_PRIMITIVE_TYPE_OFFSET  // z2 := expected.component.primitive
   bnez $z2, .L${opcode}_runtime  // expected's component is primitive
   ld.hu $z2, $z1, MIRROR_CLASS_OBJECT_PRIMITIVE_TYPE_OFFSET  // z2 := actual.component.primitive
   bnez $z2, .L${opcode}_runtime  // actual's component is primitive
   // Here, z0 is Object, and z1 is a subclass of Object.
   b .L${opcode}_next


// instance-of vA, vB, type@CCCC
// Format 22c: B|A|20 CCCC
// vA := 1 if vB instance-of CCCC, else 0
// Store in the given destination register 1 if the indicated reference is an instance of the given
// type, or 0 if not.
%def op_instance_of():
   GET_INST_A s5         // s5 := A, used in slow path
   GET_INST_B s6         // s6 := B
   FETCH_FROM_THREAD_CACHE /*expected klass*/ a1, .L${opcode}_miss, t0, t1
.L${opcode}_miss_resume:

%  get_vreg("a0", "s6", is_unsigned=True)  # a0 := fp[B], zext
   beqz a0, .L${opcode}_next  // a0 = null = dst value "false"
   ld.wu a2, a0, MIRROR_OBJECT_CLASS_OFFSET  // a2 := actual klass
   UNPOISON_HEAP_REF a2
   // Fast path: compare without read barrier.
%  slow_path = add_slow_path(op_instance_of_slow_path, "t0", "t1", "t2")
   bne a1, a2, $slow_path     // args a0, a1, a2

   li.w a0, 1  // dst value "true"

.L${opcode}_next:
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t0
%  set_vreg("a0", "s5", z0="t1")  # fp[A] := a0
   GOTO_OPCODE t0

.L${opcode}_miss:
   EXPORT_PC
   move a0, xSELF
   ld.d a1, sp, 0  // caller ArtMethod*
   move a2, xPC
   bl nterp_get_class
   move a1, a0
   b .L${opcode}_miss_resume


// Checks cases for (1) interface, (2) array, and (3) super classes.
// Hardcoded: a0 (obj), a1 (expected klass), a2 (actual klass)
// Result: a0, stored by the handler.
//
// Note. If marking, don't bother with read barrier calls - cut to runtime. This arrangement allows
// the (non marking) super class fast path's negative case to skip the read barrier and runtime
// call, and correctly diagnose the situation with fp[A] := 0.
%def op_instance_of_slow_path(z0, z1, z2):
   TEST_IF_MARKING $z0, .L${opcode}_runtime_with_read_barrier

   // Interface check: cut to runtime.
   ld.wu $z0, a1, MIRROR_CLASS_ACCESS_FLAGS_OFFSET
   BRANCH_IF_BIT_SET $z0, $z0, MIRROR_CLASS_IS_INTERFACE_FLAG_BIT, .L${opcode}_runtime

   // Array check handled below.
   ld.wu $z0, a1, MIRROR_CLASS_COMPONENT_TYPE_OFFSET
   // Defer z0 unpoison to array path.
   bnez $z0, .L${opcode}_array

   // Super check: find klass up the hierarchy.
.L${opcode}_super:
   ld.wu a2, a2, MIRROR_CLASS_SUPER_CLASS_OFFSET
   UNPOISON_HEAP_REF a2
   beq a2, a1, .L${opcode}_super_exit
   bnez a2, .L${opcode}_super
.L${opcode}_super_exit:
   sltu a0, zero, a2  // a0 := 1 if (a1 = a2 != null), else 0 (because a2 = null)
   b .L${opcode}_next

.L${opcode}_runtime_with_read_barrier:
   bl art_quick_read_barrier_mark_reg05  // a1, expected klass
.L${opcode}_runtime:
   EXPORT_PC
   bl artInstanceOfFromCode  // args a0 (obj), a1 (expected klass)
       // return a0: 1 if true, else 0
   b .L${opcode}_next

.L${opcode}_array:
   UNPOISON_HEAP_REF $z0           // z0 = expected.component
   ld.wu $z1, $z0, MIRROR_CLASS_SUPER_CLASS_OFFSET  // z1 := expected.component.super
   // z1 can skip unpoison for null check
   bnez $z1, .L${opcode}_runtime   // super type exists
   // Here, expected.component.super is null: expected is either Object[] or primitive array.
   ld.wu a3, a2, MIRROR_CLASS_COMPONENT_TYPE_OFFSET  // a3 := actual.component
   move a0, zero
   beqz a3, .L${opcode}_next       // actual not an array, dst value "false"
   UNPOISON_HEAP_REF a3
   ld.hu $z1, $z0, MIRROR_CLASS_OBJECT_PRIMITIVE_TYPE_OFFSET  // z1 := expected.component.primitive
   ld.hu $z2, a3, MIRROR_CLASS_OBJECT_PRIMITIVE_TYPE_OFFSET   // z2 := actual.component.primitive
   or a0, $z1, $z2  // a0 := 0 if z1 = z2 = 0, else non-zero (Primitive::Type enum)
   sltui a0, a0, 1  // a0 := 1 if both are class types, else 0
   // Here, when a0 = 1, expected.component is Object, and actual.component is a subclass of Object.
   b .L${opcode}_next


// new-instance vAA, type@BBBB
// Format 21c: AA|22 BBBB
// Construct a new instance of the indicated type, storing a reference to it in the destination. The
// type must refer to a non-array class.
%def op_new_instance():
   EXPORT_PC
   GET_INST_AA s5         // s5 := AA
   FETCH_FROM_THREAD_CACHE /*resolved klass*/a0, .L${opcode}_miss, t0, t1
   TEST_IF_MARKING t0, .L${opcode}_mark
.L${opcode}_mark_resume:

   ldptr.d t0, xSELF, THREAD_ALLOC_OBJECT_ENTRYPOINT_OFFSET
   jirl ra, t0, 0         // arg a0 (klass)
                          // return a0 := new-obj
   dbar DBAR_STORE_STORE  // constructor fence; main.S has details

.L${opcode}_miss_resume:
   SET_VREG_OBJECT a0, s5, z0=t0  // refs[AA] := new-obj
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t0
   GOTO_OPCODE t0

.L${opcode}_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, klass
   b .L${opcode}_mark_resume

.L${opcode}_miss:
   move a0, xSELF
   ld.d a1, sp, 0  // caller ArtMethod*
   move a2, xPC
   bl nterp_allocate_object
       // return a0 := new-obj, plus cache entry is updated with the resolved klass
   b .L${opcode}_miss_resume


// *** iget ***

// dst := base[index]
%def load_indexed(dst, base, index, width, zext):
%  if width == 8 and zext:
     ldx.bu $dst, $base, $index
%  elif width == 8:
     ldx.b $dst, $base, $index
%  elif width == 16 and zext:
     ldx.hu $dst, $base, $index
%  elif width == 16:
     ldx.h $dst, $base, $index
%  elif width == 32:
     ldx.w $dst, $base, $index
%  elif width == 64:
     ldx.d $dst, $base, $index
%  else:
%    assert False, width
%#:


// base[index] := src
%def store_indexed(src, base, index, width):
%  if width == 8:
     stx.b $src, $base, $index
%  elif width == 16:
     stx.h $src, $base, $index
%  elif width == 32:
     stx.w $src, $base, $index
%  elif width == 64:
     stx.d $src, $base, $index
%  else:
%    assert False, width
%#:


// Sequentially consistent store; main.S has details.
// Clobbers: z0
%def volatile_store_indexed(src, base, index, width, z0):
%  if width in (8, 16):
     dbar DBAR_RELEASE
%    store_indexed(src=src, base=base, index=index, width=width)
     dbar DBAR_FULL
%  elif width == 32:
     add.d $z0, $base, $index
     amswap_db.w zero, $src, $z0
%  elif width == 64:
     add.d $z0, $base, $index
     amswap_db.d zero, $src, $z0
%  else:
%    assert False, width
%#:


// iget vA, vB, field@CCCC
// Format 22c: B|A|52 CCCC
// vA := vB.field
%def op_iget(width=32, zext=False):
   GET_INST_B s5           // s5 := B
   GET_INST_A s6           // s6 := A

   // Fast path: NterpGetInstanceFieldOffset's byte offset from thread-local cache.
   FETCH_FROM_THREAD_CACHE /*field_offset*/a0, .L${opcode}_slow, t1, t2
.L${opcode}_slow_resume:

%  get_vreg("t0", "s5", is_unsigned=True)  # t0 := holder
   beqz t0, common_errNullObject
%  load_indexed(dst="t1", base="t0", index="a0", width=width, zext=zext)
                           // t1 := value
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t2
%  set_vreg("t1", "s6", z0="t0", width=width)
   GOTO_OPCODE t2

.L${opcode}_slow:
   move a0, xSELF
   ld.d a1, sp, 0  // a1 := caller ArtMethod*
   move a2, xPC
   move a3, xFP
   EXPORT_PC
   bl nterp_get_instance_field_offset  // result a0 := field_offset

   // Test for volatile (negative value).
   bgez a0, .L${opcode}_slow_resume
%  volatile_path = add_slow_path(op_iget_volatile, width, zext, "s5", "s6", "t0", "t1", "t2")
   b $volatile_path


%def op_iget_volatile(width, zext, holder, dst, z0, z1, z2):
%  get_vreg(z0, holder, is_unsigned=True)  # z0 := holder
   beqz $z0, common_errNullObject
   sub.d a0, zero, a0         // a0 := field offset
%  load_indexed(dst=z1, base=z0, index="a0", width=width, zext=zext)
   dbar DBAR_ACQUIRE
                              // z1 := value
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE $z2
%  set_vreg(z1, dst, z0=z0, width=width)
   GOTO_OPCODE $z2


// iget-wide vA, vB, field@CCCC
// Format 22c: B|A|53 CCCC
%def op_iget_wide():
%  op_iget(width=64)


// iget-object vA, vB, field@CCCC
// Format 22c: B|A|54 CCCC
%def op_iget_object():
   GET_INST_B s5           // s5 := B
   GET_INST_A s6           // s6 := A

   // Fast path: NterpGetInstanceFieldOffset's byte offset from thread-local cache.
%  slow_path = add_slow_path(op_iget_object_slow_path, "s5", "t0", "t1")
   FETCH_FROM_THREAD_CACHE /*field_offset*/a0, $slow_path, t1, t2
.L${opcode}_slow_resume:

%  get_vreg("t0", "s5", is_unsigned=True)  # t0 := holder
   beqz t0, common_errNullObject
   ldx.wu a0, t0, a0       // a0 := object
   UNPOISON_HEAP_REF a0
.L${opcode}_loaded:
   TEST_IF_MARKING t1, .L${opcode}_mark
.L${opcode}_mark_resume:

   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t1
   SET_VREG_OBJECT a0, s6, z0=t0
   GOTO_OPCODE t1

.L${opcode}_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, object
   b .L${opcode}_mark_resume


%def op_iget_object_slow_path(holder, z0, z1):
   move a0, xSELF
   ld.d a1, sp, 0  // a1 := caller ArtMethod*
   move a2, xPC
   move a3, xFP
   EXPORT_PC
   bl nterp_get_instance_field_offset  // result a0 := field_offset

   // Test for volatile (negative value).
   bgez a0, .L${opcode}_slow_resume

%  get_vreg(z0, holder, is_unsigned=True)  # z0 := holder
   beqz $z0, common_errNullObject
   sub.d a0, zero, a0         // a0 := field offset
   ldx.wu a0, $z0, a0         // a0 := object
   dbar DBAR_ACQUIRE
   UNPOISON_HEAP_REF a0
   b .L${opcode}_loaded


// iget-boolean vA, vB, field@CCCC
// Format 22c: B|A|55 CCCC
%def op_iget_boolean():
%  op_iget(width=8, zext=True)


// iget-byte vA, vB, field@CCCC
// Format 22c: B|A|56 CCCC
%def op_iget_byte():
%  op_iget(width=8)


// iget-char vA, vB, field@CCCC
// Format 22c: B|A|57 CCCC
%def op_iget_char():
%  op_iget(width=16, zext=True)


// iget-short vA, vB, field@CCCC
// Format 22c: B|A|58 CCCC
%def op_iget_short():
%  op_iget(width=16)


// *** iput ***

// iput vA, vB, field@CCCC
// Format 22c: B|A|59 CCCC
// vB.field := vA
%def op_iput(width=32):
   GET_INST_A s6           // s6 := A
   GET_INST_B s5           // s5 := B
%  get_vreg("s6", "s6", width=width)
                           // s6 := value, held across slow path call

   // Fast path: NterpGetInstanceFieldOffset's byte offset from thread-local cache.
   FETCH_FROM_THREAD_CACHE /*resolved_field*/a0, .L${opcode}_slow, t0, t1
.L${opcode}_slow_resume:

%  get_vreg("t0", "s5", is_unsigned=True)  # t0 := holder
   beqz t0, common_errNullObject
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t1
%  store_indexed(src="s6", base="t0", index="a0", width=width)
   GOTO_OPCODE t1

.L${opcode}_slow:
   move a0, xSELF
   ld.d a1, sp, 0  // a1 := caller ArtMethod*
   move a2, xPC
   move a3, xFP
   EXPORT_PC
   bl nterp_get_instance_field_offset  // result a0 := field_offset

   // Test for volatile (negative value).
   bgez a0, .L${opcode}_slow_resume
%  volatile_path = add_slow_path(op_iput_volatile, width, "s5", "s6", "t0", "t1")
   b $volatile_path


%def op_iput_volatile(width, holder, value, z0, z1):
%  get_vreg(z0, holder, is_unsigned=True)  # z0 := holder
   beqz $z0, common_errNullObject
   sub.d a0, zero, a0            // a0 := field offset
%  volatile_store_indexed(src=value, base=z0, index="a0", width=width, z0=z1)

   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE $z0
   GOTO_OPCODE $z0


// iput-wide vA, vB, field@CCCC
// Format 22c: B|A|5a CCCC
%def op_iput_wide():
%  op_iput(width=64)


// iput-object vA, vB, field@CCCC
// Format 22c: B|A|5b CCCC
%def op_iput_object():
   GET_INST_A s6           // s6 := A
   GET_INST_B s5           // s5 := B
%  get_vreg("s7", "s6", is_unsigned=True)  # s7 := reference

   // Fast path: NterpGetInstanceFieldOffset's byte offset from thread-local cache.
%  slow_path = add_slow_path(op_iput_object_slow_path, "s5", "s6", "s7", "t0", "t1", "t2")
   FETCH_FROM_THREAD_CACHE /*resolved_field*/a0, $slow_path, t0, t1
.L${opcode}_slow_resume:   // s7 := reference, reloaded by the slow path

%  get_vreg("t0", "s5", is_unsigned=True)  # t0 := holder
   beqz t0, common_errNullObject
   POISON_HEAP_REF s7      // Poisoning maps null to null for the null check in write barrier.
   stx.w s7, t0, a0
%  object_write_barrier(value="s7", holder="t0", z0="t1", z1="t2", uniq=f"{opcode}")

   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t0
   GOTO_OPCODE t0


%def op_iput_object_slow_path(holder, src, value, z0, z1, z2):
   move a0, xSELF
   ld.d a1, sp, 0  // a1 := caller ArtMethod*
   move a2, xPC
   move a3, xFP
   EXPORT_PC
   bl nterp_get_instance_field_offset  // result a0 := field_offset

   // Reload value, object may have moved.
%  get_vreg(value, src, is_unsigned=True)  # value := fp[A] zext

   // Test for volatile (negative value).
   bgez a0, .L${opcode}_slow_resume

%  get_vreg(z0, holder, is_unsigned=True)  # z0 := holder
   beqz $z0, common_errNullObject
   sub.d a0, zero, a0      // a0 := field offset
   POISON_HEAP_REF $value  // Poisoning maps null to null for the null check in write barrier.
%  volatile_store_indexed(src=value, base=z0, index="a0", width=32, z0=z1)
%  object_write_barrier(value=value, holder=z0, z0=z1, z1=z2, uniq=f"slow_{opcode}")

   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE $z0
   GOTO_OPCODE $z0


// iput-boolean vA, vB, field@CCCC
// Format 22c: B|A|5c CCCC
%def op_iput_boolean():
%  op_iput(width=8)


// iput-byte vA, vB, field@CCCC
// Format 22c: B|A|5d CCCC
%def op_iput_byte():
%  op_iput(width=8)


// iput-char vA, vB, field@CCCC
// Format 22c: B|A|5e CCCC
%def op_iput_char():
%  op_iput(width=16)


// iput-short vA, vB, field@CCCC
// Format 22c: B|A|5f CCCC
%def op_iput_short():
%  op_iput(width=16)


// *** sget ***

// The low bit of a resolved ArtField* marks a volatile field.
.macro CLEAR_STATIC_VOLATILE_MARKER reg
    bstrins.d \reg, zero, 0, 0
.endm

// Args for nterp_get_static_field. \resolve_value: reference to be stored by sput-object, or zero.
.macro RESOLVE_STATIC_FIELD resolve_value
    move a0, xSELF
    ld.d a1, sp, 0  // a1 := caller ArtMethod*
    move a2, xPC
    move a3, \resolve_value
    EXPORT_PC
    bl nterp_get_static_field  // result a0 := resolved_field
.endm

// sget vAA, field@BBBB
// Format 21c: AA|60 BBBB
// vAA := klass.field
%def op_sget(width=32, zext=False):
   GET_INST_AA s5      // s5 := AA (live through volatile path)
   // Fast path: NterpGetStaticField's resolved_field from thread-local cache.
   // Stores cache value in a0 to match slow path's return from NterpGetStaticField.
   FETCH_FROM_THREAD_CACHE /*resolved_field*/a0, .L${opcode}_slow, t0, t1
.L${opcode}_slow_resume:

   ld.wu t0, a0, ART_FIELD_OFFSET_OFFSET           // t0 := field offset
   ld.wu a0, a0, ART_FIELD_DECLARING_CLASS_OFFSET  // a0 := holder
   TEST_IF_MARKING t2, .L${opcode}_mark
.L${opcode}_mark_resume:

%  load_indexed(dst="t1", base="a0", index="t0", width=width, zext=zext)
                       // t1 := value
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t2
%  set_vreg("t1", "s5", z0="t0", width=width)
   GOTO_OPCODE t2

.L${opcode}_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, holder
   b .L${opcode}_mark_resume

.L${opcode}_slow:
   RESOLVE_STATIC_FIELD zero

   // Test for volatile bit
%  volatile_path = add_slow_path(op_sget_volatile, width, zext, "s5", "t0", "t1", "t2")
   BRANCH_IF_BIT_CLEAR t0, a0, 0, .L${opcode}_slow_resume
   b $volatile_path


// Volatile static load.
// Temporaries: z0, z1, z2
%def op_sget_volatile(width, zext, dst_vreg, z0, z1, z2):
   CLEAR_STATIC_VOLATILE_MARKER a0
   ld.wu $z0, a0, ART_FIELD_OFFSET_OFFSET          // z0 := field offset
   ld.wu a0, a0, ART_FIELD_DECLARING_CLASS_OFFSET  // a0 := holder
   TEST_IF_MARKING $z1, .L${opcode}_volatile_mark
.L${opcode}_volatile_mark_resume:

%  load_indexed(dst=z1, base="a0", index=z0, width=width, zext=zext)
   dbar DBAR_ACQUIRE
       // z1 := value
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE $z2
%  set_vreg(z1, dst_vreg, z0=z0, width=width)
   GOTO_OPCODE $z2

.L${opcode}_volatile_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, holder
   b .L${opcode}_volatile_mark_resume


// sget-wide vAA, field@BBBB
// Format 21c: AA|61 BBBB
%def op_sget_wide():
%  op_sget(width=64)


// sget-object vAA, field@BBBB
// Format 21c: AA|62 BBBB
// Variant for object load contains extra logic for GC mark.
%def op_sget_object():
   GET_INST_AA s5      // s5 := AA (live through volatile path)
   // Fast path: NterpGetStaticField's resolved_field from thread-local cache.
   // Stores cache value in a0 to match slow path's return from NterpGetStaticField.
%  slow_path = add_slow_path(op_sget_object_slow_path, "s5", "t0", "t1")
   FETCH_FROM_THREAD_CACHE /*resolved_field*/a0, $slow_path, t0, t1
.L${opcode}_slow_resume:

   ld.wu t0, a0, ART_FIELD_OFFSET_OFFSET           // t0 := field offset
   ld.wu a0, a0, ART_FIELD_DECLARING_CLASS_OFFSET  // a0 := holder
   TEST_IF_MARKING t1, .L${opcode}_mark

   ldx.wu a0, a0, t0   // a0 := value (ref)
   UNPOISON_HEAP_REF a0

.L${opcode}_mark_resume:
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t1
   SET_VREG_OBJECT a0, s5, z0=t0
   GOTO_OPCODE t1

.L${opcode}_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, holder
   ldx.wu a0, a0, t0   // a0 := value (ref)
   UNPOISON_HEAP_REF a0
   bl art_quick_read_barrier_mark_reg04  // a0, object
   b .L${opcode}_mark_resume


// Static load, object variant. Contains both slow path and volatile path.
// Hardcoded: a0, a1, a2, a3, xSELF, xPC, xINST, xFP, xREFS
// Temporaries: z0, z1
%def op_sget_object_slow_path(dst_vreg, z0, z1):
   RESOLVE_STATIC_FIELD zero

   // Test for volatile bit
   BRANCH_IF_BIT_CLEAR $z0, a0, 0, .L${opcode}_slow_resume

   CLEAR_STATIC_VOLATILE_MARKER a0
   ld.wu $z0, a0, ART_FIELD_OFFSET_OFFSET          // z0 := field offset
   ld.wu a0, a0, ART_FIELD_DECLARING_CLASS_OFFSET  // a0 := holder
   TEST_IF_MARKING $z1, .L${opcode}_volatile_mark

   ldx.wu a0, a0, $z0  // a0 := value (ref)
   dbar DBAR_ACQUIRE
   UNPOISON_HEAP_REF a0
   b .L${opcode}_mark_resume

.L${opcode}_volatile_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, holder
   ldx.wu a0, a0, $z0  // a0 := value (ref)
   dbar DBAR_ACQUIRE
   UNPOISON_HEAP_REF a0
   bl art_quick_read_barrier_mark_reg04  // a0, object
   b .L${opcode}_mark_resume


// sget-boolean vAA, field@BBBB
// Format 21c: AA|63 BBBB
%def op_sget_boolean():
%  op_sget(width=8, zext=True)


// sget-byte vAA, field@BBBB
// Format 21c: AA|64 BBBB
%def op_sget_byte():
%  op_sget(width=8)


// sget-char vAA, field@BBBB
// Format 21c: AA|65 BBBB
%def op_sget_char():
%  op_sget(width=16, zext=True)


// sget-short vAA, field@BBBB
// Format 21c: AA|66 BBBB
%def op_sget_short():
%  op_sget(width=16)


// *** sput ***

// sput vAA, field@BBBB
// Format 21c: AA|67 BBBB
// klass.field := vAA
%def op_sput(width=32):
   GET_INST_AA t2      // t2 := AA
%  get_vreg("s5", "t2", width=width)
                       // s5 := value, held across slow path call

   // Fast path: NterpGetStaticField's resolved_field from thread-local cache.
   // Stores cache value in a0 to match slow path's return from NterpGetStaticField.
   FETCH_FROM_THREAD_CACHE /*resolved_field*/a0, .L${opcode}_slow, t0, t1
.L${opcode}_slow_resume:

   ld.wu t0, a0, ART_FIELD_OFFSET_OFFSET           // t0 := field offset
   ld.wu a0, a0, ART_FIELD_DECLARING_CLASS_OFFSET  // a0 := holder
   TEST_IF_MARKING t1, .L${opcode}_mark
.L${opcode}_mark_resume:

   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t1
%  store_indexed(src="s5", base="a0", index="t0", width=width)
   GOTO_OPCODE t1

.L${opcode}_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, holder
   b .L${opcode}_mark_resume

.L${opcode}_slow:
   RESOLVE_STATIC_FIELD zero

   // Test for volatile bit
%  volatile_path = add_slow_path(op_sput_volatile, width, "s5", "t0", "t1")
   BRANCH_IF_BIT_CLEAR t0, a0, 0, .L${opcode}_slow_resume
   b $volatile_path


// Volatile static store.
// Temporaries: z0, z1
%def op_sput_volatile(width, value, z0, z1):
   CLEAR_STATIC_VOLATILE_MARKER a0
   ld.wu $z0, a0, ART_FIELD_OFFSET_OFFSET          // z0 := field offset
   ld.wu a0, a0, ART_FIELD_DECLARING_CLASS_OFFSET  // a0 := holder
   TEST_IF_MARKING $z1, .L${opcode}_volatile_mark
.L${opcode}_volatile_mark_resume:

%  volatile_store_indexed(src=value, base="a0", index=z0, width=width, z0=z1)

   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE $z0
   GOTO_OPCODE $z0

.L${opcode}_volatile_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, holder
   b .L${opcode}_volatile_mark_resume


// sput-wide vAA, field@BBBB
// Format 21c: AA|68 BBBB
%def op_sput_wide():
%  op_sput(width=64)


// sput-object vAA, field@BBBB
// Format 21c: AA|69 BBBB
%def op_sput_object():
   GET_INST_AA s5          // s5 := AA (live through slow path)
%  get_vreg("s6", "s5", is_unsigned=True)  # s6 := reference, replaced in slow path

   // Fast path: NterpGetStaticField's resolved_field from thread-local cache.
   // Stores cache value in a0 to match slow path's return from NterpGetStaticField.
%  slow_path = add_slow_path(op_sput_object_slow_path, "s5", "s6", "t0", "t1")
   FETCH_FROM_THREAD_CACHE /*resolved_field*/a0, $slow_path, t0, t1
.L${opcode}_slow_resume:   // s6 := reference, reloaded by the slow path

   ld.wu t0, a0, ART_FIELD_OFFSET_OFFSET           // t0 := field offset
   ld.wu a0, a0, ART_FIELD_DECLARING_CLASS_OFFSET  // a0 := holder
   TEST_IF_MARKING t1, .L${opcode}_mark
.L${opcode}_mark_resume:

   POISON_HEAP_REF s6      // Poisoning maps null to null for the null check in write barrier.
   stx.w s6, a0, t0        // store reference
%  object_write_barrier(value="s6", holder="a0", z0="t0", z1="t1", uniq=f"{opcode}")
   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE t0
   GOTO_OPCODE t0

.L${opcode}_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, holder
   b .L${opcode}_mark_resume


// Static store, object variant. Contains both slow path and volatile path.
// Hardcoded: a0, a1, a2, a3, xSELF, xPC, xINST, xFP, xREFS
// Temporaries z0, z1
%def op_sput_object_slow_path(src_vreg, value, z0, z1):
   RESOLVE_STATIC_FIELD $value

   // Reload value, it may have moved.
%  get_vreg(value, src_vreg, is_unsigned=True)  # value := fp[AA], zext

   // Test for volatile bit
   BRANCH_IF_BIT_CLEAR $z0, a0, 0, .L${opcode}_slow_resume

   CLEAR_STATIC_VOLATILE_MARKER a0
   ld.wu $z0, a0, ART_FIELD_OFFSET_OFFSET          // z0 := field offset
   ld.wu a0, a0, ART_FIELD_DECLARING_CLASS_OFFSET  // a0 := holder
   TEST_IF_MARKING $z1, .L${opcode}_volatile_mark
.L${opcode}_volatile_mark_resume:

   POISON_HEAP_REF $value  // Poisoning maps null to null for the null check in write barrier.
%  volatile_store_indexed(src=value, base="a0", index=z0, width=32, z0=z1)
%  object_write_barrier(value=value, holder="a0", z0=z0, z1=z1, uniq=f"slow_{opcode}")

   FETCH_ADVANCE_INST 2
   GET_INST_OPCODE $z0
   GOTO_OPCODE $z0

.L${opcode}_volatile_mark:
   bl art_quick_read_barrier_mark_reg04  // a0, holder
   b .L${opcode}_volatile_mark_resume


// The card table base is biased so that its low byte is the dirty value.
%def object_write_barrier(value, holder, z0, z1, uniq):
   beqz $value, .L${uniq}_skip_write_barrier  // No object, skip out.
   ld.d $z0, xSELF, THREAD_CARD_TABLE_OFFSET
   srli.d $z1, $holder, CARD_TABLE_CARD_SHIFT
   stx.b $z0, $z0, $z1
.L${uniq}_skip_write_barrier:


// sput-boolean vAA, field@BBBB
// Format 21c: AA|6a BBBB
%def op_sput_boolean():
%  op_sput(width=8)


// sput-byte vAA, field@BBBB
// Format 21c: AA|6b BBBB
%def op_sput_byte():
%  op_sput(width=8)


// sput-char vAA, field@BBBB
// Format 21c: AA|6c BBBB
%def op_sput_char():
%  op_sput(width=16)


// sput-short vAA, field@BBBB
// Format 21c: AA|6d BBBB
%def op_sput_short():
%  op_sput(width=16)
