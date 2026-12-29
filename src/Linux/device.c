// SPDX-License-Identifier: GPL-2.0-or-later
// Run unprivileged. Obtain exactly one descriptor, tied to one IOMedia entry.
#include <CoreFoundation/CoreFoundation.h>
#include <DiskArbitration/DiskArbitration.h>
#include <IOKit/IOKitLib.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/mount.h>
#include <sys/disk.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <spawn.h>
#include <signal.h>
#include <unistd.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <errno.h>
#include <ctype.h>
#include <limits.h>
#include "host.h"
#include "../Access.h"
static char node[64];
static int bsdOK(const char *s) {
    if (strncmp(s, "disk", 4) || !isdigit(s[4]) || strlen(s)>24) return 0;
    s += 4;
    while (isdigit(*s)) ++s;
    if (*s == 's') {
        if (!isdigit(*++s)) return 0;
        while (isdigit(*s)) ++s;
    }
    return !*s;
}
static uint64_t identify(const char *bsd) {
    if (!bsdOK(bsd)) return 0;
    io_service_t media=IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault,0,bsd));
    if (!media) return 0;
    uint64_t id=0;
    if (IOObjectConformsTo(media, "IOMedia")) IORegistryEntryGetRegistryEntryID(media, &id);
    IOObjectRelease(media);
    return id;
}
// Apple's authopen asks for the selected device only. No password enters this process.
static int authorizedOpen(int flags) {
    int fds[2], status=0, out=-1;
    if (socketpair(AF_UNIX,SOCK_STREAM,0,fds)) return -1;
    char number[24];
    // authopen rejects O_NOFOLLOW on macOS 27 (EINVAL). Accept only the
    // checked /dev/diskN[sM] block device, verified before and after opening.
    snprintf(number,sizeof(number),"%d",flags);
    char *argv[]={"/usr/libexec/authopen","-stdoutpipe","-o",number,node,NULL};
    char *env[]={"PATH=/usr/bin:/bin:/usr/sbin:/sbin",NULL};
    pid_t pid;
    posix_spawn_file_actions_t act;
    if (posix_spawn_file_actions_init(&act)) goto done;
    int bad = posix_spawn_file_actions_addclose(&act,fds[0]) ||
              posix_spawn_file_actions_adddup2(&act,fds[1],STDOUT_FILENO) ||
              posix_spawn_file_actions_addclose(&act,fds[1]) ||
              posix_spawn(&pid,argv[0],&act,NULL,argv,env);
    posix_spawn_file_actions_destroy(&act);
    if (bad) goto done;
    close(fds[1]); fds[1]=-1;
    union { struct cmsghdr align; char bytes[CMSG_SPACE(sizeof(int))]; } control = {0};
    char byte[32];
    struct iovec iov = { byte, sizeof(byte) };
    struct msghdr msg = { .msg_iov=&iov, .msg_iovlen=1, .msg_control=control.bytes, .msg_controllen=sizeof(control.bytes) };
    ssize_t n;
    do { n=recvmsg(fds[0],&msg,0); } while (n<0 && errno==EINTR);
    if (n>=0 && !(msg.msg_flags & MSG_CTRUNC)) {
        struct cmsghdr *c=CMSG_FIRSTHDR(&msg);
        if (c && c->cmsg_level==SOL_SOCKET && c->cmsg_type==SCM_RIGHTS &&
            c->cmsg_len==CMSG_LEN(sizeof(int))) memcpy(&out,CMSG_DATA(c),sizeof(out));
    }
    pid_t waited;
    do { waited=waitpid(pid,&status,0); } while (waited<0 && errno==EINTR);
    if (waited!=pid || !WIFEXITED(status) || WEXITSTATUS(status)) {
        if (out>=0) close(out);
        out=-1;
    }
done:
    close(fds[0]); if(fds[1]>=0) close(fds[1]);
    return out;
}

// Only this signed guest host may receive a raw partition for the VM.
int guest_status(const char *disk) {
    if(!disk)return bridge_access(MP_GUEST_PING,NULL,0,NULL);
    uint64_t token=identify(disk);
    return token ? bridge_access(MP_GUEST_MATCH,disk,token,NULL) : NT_OTHER;
}
static int open_checked(const char *disk,unsigned long long token,unsigned long long length,int readonly,int service,int block) {
    if(!getuid() || geteuid()!=getuid() || !token || identify(disk)!=token)return -1;
    snprintf(node,sizeof(node),block ? "/dev/%s" : "/dev/r%s",disk);
    int flags=(readonly ? O_RDONLY:O_RDWR)|O_EXCL;
#ifdef MP_JOURNAL
    // The preview only reads the existing native read-only mount. A commit
    // still requires an unmounted volume and an exclusive descriptor.
    if (readonly) flags=O_RDONLY;
#endif
    struct stat before,after,st;
    if(lstat(node,&before) || !(block ? S_ISBLK(before.st_mode):S_ISCHR(before.st_mode)))return -1;
    int fd=-1;
    if(service){
        int status=bridge_access(readonly ? MP_GUEST_RO : MP_GUEST_RW,disk,token,&fd);
        if(status!=NT_READY)return -status;
    } else {
        fd=open(node,flags|O_NOFOLLOW);
        if(fd<0 && (errno==EACCES || errno==EPERM))fd=authorizedOpen(flags);
    }
    if(fd<0)return -1;
    uint32_t bl=0;uint64_t count=0;
    int mode=fcntl(fd,F_GETFL);
    if(fstat(fd,&st) || lstat(node,&after) || (st.st_mode&S_IFMT)!=(before.st_mode&S_IFMT) || (after.st_mode&S_IFMT)!=(before.st_mode&S_IFMT) ||
        st.st_rdev!=before.st_rdev || st.st_rdev!=after.st_rdev || mode<0 || (mode&O_ACCMODE)!=(flags&O_ACCMODE) ||
        identify(disk)!=token || ioctl(fd,DKIOCGETBLOCKSIZE,&bl) || ioctl(fd,DKIOCGETBLOCKCOUNT,&count) ||
        (bl!=512 && bl!=4096) || !length || length%bl || count!=length/bl ||
        fcntl(fd,F_SETFD,FD_CLOEXEC)<0){close(fd);return -1;}
    return fd;
}

int open_volume(const char *disk,unsigned long long token,unsigned long long length,int readonly,int service) {
    return open_checked(disk,token,length,readonly,service,0);
}
#ifdef MP_FORMAT
int open_format(const char *disk,unsigned long long token,unsigned long long length,int block) {
    return open_checked(disk,token,length,0,0,block);
}
#endif

#ifdef MP_JOURNAL
#include "../Repair/Host.h"
#include "../SDPolicy.c"
// Never ask the automatic mounting service for repair access.
int bridge_access(int action,const char *bsd,uint64_t token,int *fd) {return NT_DENIED;}
int open_journal(const char *disk,uint64_t token,uint64_t length,int preview) {
    struct Identity before={0},after={0};
    int action=preview ? NT_MATCH : NT_ACCESS;
    if (!describe(disk,action,&before) || before.family!=NTFS || before.whole ||
        before.token!=token || before.block!=512 || before.size!=length) return -1;
    int fd=open_checked(disk, token, length, preview, 0, 0);
    if (fd<0) return -1;
    uint32_t sector=0;
    if (!describe(disk,action,&after) || before.token!=after.token || before.parent!=after.parent ||
        before.dev!=after.dev || after.family!=NTFS || after.whole || after.size!=length ||
        ioctl(fd,DKIOCGETBLOCKSIZE,&sector) || sector!=512) {close(fd);return -1;}
    return fd;
}
#endif
