/*
 * Copyright (C) 2026 The Android Open Source Project
 * Licensed under the Apache License, Version 2.0 (the "License");
 */

#include "thread.h"

namespace art HIDDEN {

void Thread::InitCpu() {
  // Per-thread architectural state is introduced with the quick assembly ABI.
}

void Thread::CleanupCpu() {}

}  // namespace art
