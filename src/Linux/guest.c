// SPDX-License-Identifier: GPL-2.0-or-later
#define _GNU_SOURCE
#include "wire.h"
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <linux/vm_sockets.h>
#include <fcntl.h>
#include <dirent.h>
#include <stdlib.h>
#include <stdio.h>
#include <signal.h>
#define LIMIT 4096
static int handles[LIMIT];
static char data[BLOCK];
static int failed;
static int info(struct stat *s,Reply *r) {
    if(!S_ISREG(s->st_mode) && !S_ISDIR(s->st_mode))return -ENOTSUP;
    r->ino=s->st_ino;r->dir=S_ISDIR(s->st_mode);
    r->nlink=s->st_nlink;r->blocks=s->st_blocks;r->bytes=s->st_size;r->bsize=s->st_blksize;
    r->at=s->st_atim.tv_sec;r->an=s->st_atim.tv_nsec;
    r->mt=s->st_mtim.tv_sec;r->mn=s->st_mtim.tv_nsec;
    r->ct=s->st_ctim.tv_sec;r->cn=s->st_ctim.tv_nsec;
    return 0;
}
static int valid(const char *p,size_t n) {
    if(!n)return 1;
    if(*p!='/' || strlen(p)!=n)return 0;
    if(n==1)return 1;
    while(*p){
        ++p;
        size_t l=strcspn(p,"/");
        if(!l || (l==1 && *p=='.') || (l==2 && !memcmp(p,"..",2)))return 0;
        p+=l;
    }
    return 1;
}
static int flush(int fd) {
    if(!fsync(fd))return 0;
    failed=1;return -errno;
}
static int perform(Request q,Reply *r,const char *p,const char *t) {
    int fd=(q.handle<LIMIT && handles[q.handle]) ? handles[q.handle] : -1;
    struct stat s;
    switch(q.op) {
    case INFO: return lstat(p,&s) ? -errno : info(&s,r);
    case FINFO: return fstat(fd,&s) ? -errno : info(&s,r);
    case SPACE: {
        struct statvfs st;
        if(statvfs("/",&st))return -errno;
        r->bsize=st.f_frsize;r->blocks=st.f_blocks;r->free=st.f_bfree;r->avail=st.f_bavail;
        r->ino=st.f_files;r->nlink=st.f_ffree;return 0;
    }
    case OPEN: case CREATE: {
        int flags=O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK|((q.flags&1)?O_RDWR:O_RDONLY);
        if(q.op==CREATE)flags|=O_CREAT|O_EXCL;
        if(q.flags&2)flags|=O_TRUNC;
        if(q.flags&4)flags|=O_SYNC;
        int slot=1;
        while(slot<LIMIT && handles[slot])slot++;
        if(slot==LIMIT)return -EMFILE;
        int f=open(p,flags,0644);
        if(f<0)return -errno;
        if(fstat(f,&s) || !S_ISREG(s.st_mode)){close(f);return -EPERM;}
        handles[slot]=f;r->handle=slot;return 0;
    }
    case READ: {
        ssize_t n=pread(fd,data,q.size,q.off);
        if(n<0)return -errno;
        r->count=n;return 0;
    }
    case WRITE:
        while(r->count<q.size){
            ssize_t n=pwrite(fd,data+r->count,q.size-r->count,q.off+r->count);
            if(n<0 && errno==EINTR)continue;
            if(n<=0){failed=1;return n ? -errno : -EIO;}
            r->count+=n;
        }
        return 0;
    case SYNC: return flush(fd);
    case CLOSE:{
        if(fd<0)return -EBADF;
        int rc=q.flags ? flush(fd) : 0;
        handles[q.handle]=0;
        if(close(fd)){failed=1;return -errno;}
        return rc;
    }
    case MKDIR:return mkdir(p,0755) ? -errno:0;
    case UNLINK:return unlink(p) ? -errno:0;
    case RMDIR:return rmdir(p) ? -errno:0;
    case RENAME:return syscall(SYS_renameat2,AT_FDCWD,p,AT_FDCWD,t,q.flags?1:0) ? -errno:0;
    case TRUNC:{
        if(q.handle)return ftruncate(fd,q.off) ? -errno:0;
        int f=open(p,O_WRONLY|O_NOFOLLOW|O_NONBLOCK);
        if(f<0)return -errno;
        int rc=ftruncate(f,q.off) ? -errno:flush(f);
        if(close(f)){failed=1;return -errno;}
        return rc;
    }
    case TIMES:{
        struct timespec ts[2]={{q.at,q.an},{q.mt,q.mn}};
        return utimensat(AT_FDCWD,p,ts,AT_SYMLINK_NOFOLLOW) ? -errno:0;
    }
    case LIST:{
        DIR *d=opendir(p);
        if(!d)return -errno;
        if(q.off)seekdir(d,q.off);
        int rc=0;
        for(;;) {
            errno=0;struct dirent *e=readdir(d);
            if(!e){rc=-errno;break;}
            if(e->d_type!=DT_REG && e->d_type!=DT_DIR && e->d_type!=DT_UNKNOWN)continue;
            size_t n=strlen(e->d_name)+1;
            if(n>BLOCK-r->count){r->handle=1;break;}
            memcpy(data+r->count,e->d_name,n);r->count+=n;r->ino=telldir(d);
        }
        closedir(d);return rc;
    }
    default:return -EINVAL;
    }
}
int main(int argc,char **argv) {
    if(argc!=2 || strlen(argv[1])>=8)return 1;
    signal(SIGPIPE,SIG_IGN);
    int sock=socket(AF_VSOCK,SOCK_STREAM,0);
    struct sockaddr_vm a={.svm_family=AF_VSOCK,.svm_cid=VMADDR_CID_HOST,.svm_port=9701};
    if(sock<0 || connect(sock,(void *)&a,sizeof(a))){perror("vsock");return 1;}
    if(chdir("/mnt") || chroot(".") || chdir("/"))return 1;
    umask(022);
    char hello[8]={0};memcpy(hello,argv[1],strlen(argv[1]));
    if(transfer(sock,hello,sizeof(hello),1))return 1;
    for(;;) {
        Request q;Reply r={0};
        if(transfer(sock,&q,sizeof(q),0))return 1;
        if(q.op==DONE)break;
        char p[MAX_NAME]={0},t[MAX_NAME]={0};
        if(q.n1>=MAX_NAME || q.n2>=MAX_NAME || q.size>BLOCK ||
           transfer(sock,p,q.n1,0) || transfer(sock,t,q.n2,0) ||
           (q.op==WRITE && transfer(sock,data,q.size,0)) || !valid(p,q.n1) || !valid(t,q.n2))return 1;
        r.error=perform(q,&r,p,t);
        if(r.error==-EIO || r.error==-ENOSPC)failed=1;
        if(transfer(sock,&r,sizeof(r),1) || (!r.error && (q.op==READ || q.op==LIST) && transfer(sock,data,r.count,1)))return 1;
    }
    for(int i=1;i<LIMIT;i++)if(handles[i]){flush(handles[i]);if(close(handles[i]))failed=1;}
    if(syncfs(open("/",O_RDONLY|O_DIRECTORY)))failed=1;
    return failed;
}
