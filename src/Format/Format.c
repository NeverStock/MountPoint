// SPDX-License-Identifier: GPL-2.0-or-later
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/disk.h>
#include <sys/ioctl.h>
#include "Format.h"
#include "../Access.h"
// Never borrow the unattended service for an erase operation.
int bridge_access(int action,const char *bsd,uint64_t token,int *fd){return NT_DENIED;}
static int target=-1;
static char node[64];
int ntbridge_take_fd(const char *path,int flags) {
    if (target<0 || strcmp(node,path) || (flags&O_ACCMODE)!=O_RDWR) {errno=EPERM;return -1;}
    int fd=target;target=-1;return fd;
}
int mp_mkntfs(int,char **);
int make_ntfs(int fd,const char *id,const char *label,long long sectors,long long offset) {
    char length[32],start[32];
    snprintf(length,sizeof length,"%lld",sectors);
    snprintf(start,sizeof start,"%lld",offset);
    snprintf(node,sizeof node,"/dev/%s",id);
    target=dup(fd);
    if(target<0)return 1;
    // The only writable handle
    // is the already exclusive and identity-checked partition descriptor.
    char *args[]={"mkntfs","-Q","-s","512","-p",start,"-L",(char *)label,node,length,NULL};
    int ret=mp_mkntfs(10,args);
    if(ret || target>=0 || fsync(fd)) return 1;
    char block[512];
    if(pread(fd,block,512,0)!=512 || memcmp(block+3,"NTFS    ",8))return 1;
    if(pread(fd,block,512,(sectors-1)*512)!=512 || memcmp(block+3,"NTFS    ",8))return 1;
    return 0;
}
