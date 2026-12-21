// MountPoint GPL-2.0-or-later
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
#include "openmacfuse.h"
#include "devwatch.h"
#include "Access.h"
extern int bridge_access(int,const char *,uint64_t,int *);

extern int ntbridge_run(int, char **);
extern int ntbridge_flush_error;
static int lockedDevice = -1;
static char node[64];

int ntbridge_take_fd(const char *path, int flags) {
    if (lockedDevice < 0 || strcmp(node, path) || (flags & O_ACCMODE) != O_RDWR) {
        errno = EPERM; return -1;
    }
    int out = lockedDevice;
    lockedDevice = -1;
    return out;
}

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
static int allowed(const char *bsd) {
    DASessionRef session = DASessionCreate(NULL);
    if (!session) return 0;
    DADiskRef disk = DADiskCreateFromBSDName(NULL, session, bsd);
    CFDictionaryRef d = disk ? DADiskCopyDescription(disk) : NULL;
    int ok = 0;
    if (d) {
        #define key(X) CFDictionaryGetValue(d,kDADiskDescription##X##Key)
        CFTypeRef proto=key(DeviceProtocol);
        int card = proto && CFEqual(proto, CFSTR("Secure Digital")) && key(MediaRemovable)==kCFBooleanTrue;
        int external = key(DeviceInternal)==kCFBooleanFalse;
        int image = (key(DeviceModel) && CFEqual(key(DeviceModel),CFSTR("Disk Image"))) || (proto && CFEqual(proto, CFSTR("Disk Image")));
        ok = (external || card || image) && key(MediaWritable)==kCFBooleanTrue &&
             !key(VolumePath) && key(VolumeNetwork)!=kCFBooleanTrue &&
             key(VolumeKind) && CFEqual(key(VolumeKind),CFSTR("ntfs"));
        CFRelease(d);
    }
    if (disk) CFRelease(disk);
    CFRelease(session);
    if (!ok) return 0;
    struct statfs *table = NULL;
    int n = getmntinfo(&table,MNT_NOWAIT);
    for (int i=0;i<n;i++) if (!strcmp(table[i].f_mntfromname,node)) return 0;
    return n>0;
}

// Apple's authopen asks for the selected device only. No password enters this process.
static int authorizedOpen(void) {
    int fds[2], status=0, out=-1;
    if (socketpair(AF_UNIX,SOCK_STREAM,0,fds)) return -1;
    char number[24];
    // authopen rejects O_NOFOLLOW on macOS 27 (EINVAL). Accept only the
    // checked /dev/diskN[sM] block device, verified before and after opening.
    snprintf(number,sizeof(number),"%d",O_RDWR|O_EXCL);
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

int main(int argc, char **argv) {
    if (argc==2 && !strcmp(argv[1],"--service-status"))
        return bridge_access(NT_PING,NULL,0,NULL);
    if (argc==3 && !strcmp(argv[1],"--service-check")) {
        uint64_t token=identify(argv[2]);
        return token ? bridge_access(NT_MATCH,argv[2],token,NULL) : NT_OTHER;
    }
    if (argc==3 && !strcmp(argv[1],"--identify")) {
        uint64_t id=identify(argv[2]);
        if (!id) return 1;
        printf("%llu\n",(unsigned long long)id); return 0;
    }
    int paired=argc==7 && !strcmp(argv[6],"--paired");
    if ((!paired && argc!=6) || !bsdOK(argv[1]) || !getuid() || getuid()!=geteuid()) return 40;
    const char *bsd=argv[1];
    unsigned long long id=strtoull(argv[2],NULL,10), size=strtoull(argv[3],NULL,10);
    if (!id || !size || id!=identify(bsd)) return 41;
    snprintf(node,sizeof(node),"/dev/%s",bsd);
    struct stat mountDir;
    if (argv[4][0]!='/' || lstat(argv[4],&mountDir) || !S_ISDIR(mountDir.st_mode) ||
        mountDir.st_uid!=getuid() || (mountDir.st_mode&077)) return 42;
    struct stat before;
    if (!allowed(bsd) || lstat(node,&before) || !S_ISBLK(before.st_mode)) return 43;
    int mode=O_RDWR|O_EXCL|O_NOFOLLOW;
    int fd=-1;
    if (paired) {
        int rc=bridge_access(NT_ACCESS,bsd,id,&fd);
        if (rc!=NT_READY) return rc;
    } else {
        fd=open(node,mode);
        if (fd<0 && (errno==EACCES || errno==EPERM)) fd=authorizedOpen();
    }
    if (fd<0) return 44;
    fcntl(fd,F_SETFD,FD_CLOEXEC);
    struct stat dev, path;
    uint64_t count=0;
    uint32_t block=0;
    int fl=fcntl(fd,F_GETFL);
    if (id!=identify(bsd) || !allowed(bsd) || fstat(fd,&dev) || !S_ISBLK(dev.st_mode) ||
        lstat(node,&path) || !S_ISBLK(path.st_mode) || dev.st_rdev!=path.st_rdev ||
        dev.st_rdev!=before.st_rdev || fl<0 || (fl&O_ACCMODE)!=O_RDWR ||
        ioctl(fd,DKIOCGETBLOCKSIZE,&block) || ioctl(fd,DKIOCGETBLOCKCOUNT,&count) ||
        !block || count!=size/block || size%block) return 45;
    unsigned char header[512];
    if (pread(fd,header,sizeof(header),0)!=512 || memcmp(header+3,"NTFS    ",8) ||
        header[510]!=0x55 || header[511]!=0xaa) return 46;
    if (!argv[5][0] || strlen(argv[5])>160 || strpbrk(argv[5],",/\\:\r\n")) return 47;
    lockedDevice=fd;
    char opts[512];
    snprintf(opts,sizeof(opts),"rw,norecover,no_detach,nobrowse,umask=077,windows_names,nosuid,nodev,noexec,noatime,openmacfuse_xattr=appledouble,openmacfuse_adclean=0,volname=%s",argv[5]);
    char *args[]={"MountPoint",node,argv[4],"-o",opts,NULL};
    setenv("OPENMACFUSE_TRANSPORT","unix",1);
    setenv("OPENMACFUSE_WATCH_DEV",node,1);
    setenv("LC_ALL","en_US.UTF-8",1);
    unsetenv("OPENMACFUSE_MOUNT_EXTRA");
    if (openmacfuse_devwatch_prepare()) return 48;
    struct openmacfuse_ext_ops ops = { .progress = openmacfuse_devwatch_progress };
    openmacfuse_set_ext_ops(&ops,sizeof(ops));
    if (openmacfuse_devwatch_start(NULL)) return 48;
    int rc=ntbridge_run(5,args);
    openmacfuse_devwatch_stop();
    if (lockedDevice>=0) close(lockedDevice);
    return ntbridge_flush_error ? 49 : rc;
}
