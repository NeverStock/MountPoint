// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#define NT_SERVICE "local.mountpoint.sdaccess"
enum { NT_READY=0, NT_OFFLINE=51, NT_OTHER=52, NT_BUSY=53, NT_DENIED=54, NT_CHANGED=55, NT_LOCATION=56 };
enum { NT_PING=1, NT_MATCH=2, NT_ACCESS=3 };
enum { MP_GUEST_MATCH=4, MP_GUEST_RO=5, MP_GUEST_RW=6, MP_GUEST_PING=7 };
int bridge_access(int action,const char *bsd,uint64_t token,int *fd);
