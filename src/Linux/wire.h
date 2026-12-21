// SPDX-License-Identifier: GPL-2.0-or-later
// One private AF_VSOCK connection. Both endpoints run on little-endian arm64.
#pragma once
#include <stdint.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#define BLOCK (256*1024)
#define MAX_NAME 4096
enum Command { INFO=1,FINFO,SPACE,OPEN,CREATE,READ,WRITE,SYNC,CLOSE,MKDIR,UNLINK,RMDIR,RENAME,TRUNC,TIMES,LIST,DONE };
typedef struct {
    uint32_t op,handle,n1,n2,flags,size;
    int64_t off,at,an,mt,mn;
} Request;
typedef struct {
    int32_t error;
    uint32_t count,handle,dir;
    uint64_t ino,nlink,blocks,bytes,bsize,avail,free;
    int64_t at,an,mt,mn,ct,cn;
} Reply;
static int transfer(int fd,void *ptr,size_t n,int writing) {
    unsigned char *p=ptr;
    while(n) {
        ssize_t k=writing ? write(fd,p,n) : read(fd,p,n);
        if(k<0 && errno==EINTR)continue;
        if(k<=0)return -1;
        p+=k;n-=k;
    }
    return 0;
}
