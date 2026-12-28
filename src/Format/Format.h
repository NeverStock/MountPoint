// SPDX-License-Identifier: GPL-2.0-or-later
#include "../Linux/host.h"
int make_ntfs(int fd,const char *id,const char *label,long long sectors,long long offset);
int open_format(const char *disk,unsigned long long token,unsigned long long length,int block);
