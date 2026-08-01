/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#include "entrypoints/quick/quick_default_init_entrypoints.h"
#include "entrypoints/quick/quick_entrypoints.h"
#include "entrypoints/quick/runtime_entrypoints_list.h"
#include "trace_profile.h"

namespace art HIDDEN {

void UpdateReadBarrierEntrypoints(QuickEntryPoints* qpoints, bool) {
  // LoongArch64 has no quick-code generator or non-standard register-preserving
  // read-barrier stubs yet. The switch interpreter never dispatches through
  // these slots; leave them unavailable until the assembly stubs land.
#define CLEAR_RB(reg) qpoints->SetReadBarrierMarkReg##reg(nullptr)
  CLEAR_RB(00); CLEAR_RB(01); CLEAR_RB(02); CLEAR_RB(03); CLEAR_RB(04);
  CLEAR_RB(05); CLEAR_RB(06); CLEAR_RB(07); CLEAR_RB(08); CLEAR_RB(09);
  CLEAR_RB(10); CLEAR_RB(11); CLEAR_RB(12); CLEAR_RB(13); CLEAR_RB(14);
  CLEAR_RB(15); CLEAR_RB(16); CLEAR_RB(17); CLEAR_RB(18); CLEAR_RB(19);
  CLEAR_RB(20); CLEAR_RB(21); CLEAR_RB(22); CLEAR_RB(23); CLEAR_RB(24);
  CLEAR_RB(25); CLEAR_RB(26); CLEAR_RB(27); CLEAR_RB(28); CLEAR_RB(29);
#undef CLEAR_RB
}

void InitEntryPoints(JniEntryPoints* jpoints,
                     QuickEntryPoints* qpoints,
                     bool monitor_jni_entry_exit) {
  DefaultInitEntryPoints(jpoints, qpoints, monitor_jni_entry_exit);

  // Cast.
  qpoints->SetInstanceofNonTrivial(artInstanceOfFromCode);
  qpoints->SetCheckInstanceOf(art_quick_check_instance_of);

  UpdateReadBarrierEntrypoints(qpoints, /*is_active=*/false);
}

void UpdateLowOverheadTraceEntrypoints([[maybe_unused]] QuickEntryPoints* qpoints,
                                       [[maybe_unused]] LowOverheadTraceType trace_type) {
  // Low-overhead tracing currently has only an ARM64 implementation.
}

}  // namespace art
