// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#include "Probe.h"
int open_journal(const char *disk, uint64_t token, uint64_t length, int preview);
