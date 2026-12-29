// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#include <stdint.h>

// Borrow a verified 512-byte-sector partition descriptor. No OS mount or write.
// 0 = clean, 1 = candidate for replay, 2 = unsupported, unsafe or unreadable.
int mp_ntfs_probe(int fd, uint64_t length);

// Also return a change token covering the boot sector and both restart pages.
// Zero on failure. This complements device identity checks, it does not replace them.
int mp_ntfs_probe_id(int fd, uint64_t length, uint64_t *id, uint64_t *restart_sector);
