// SPDX-License-Identifier: GPL-2.0-or-later
// A user-only FSKit view. No raw device, XPC, authopen or admin privileges.
// All file operations are relative to a pinned private BridgeEngine mount.
// The event loop serializes operations. All storage stays behind this boundary.
#include <stddef.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/attr.h>
#include <fcntl.h>
#include <dirent.h>
#include <stdio.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <stdlib.h>
#include <limits.h>


static int root=-1, failed;
static dev_t volume;
// Serve the virtual Finder icon directly from one read-only system file.
// No copy of the complete ICNS, no temporary file or data on the volume.
#define ICON_HANDLE UINT64_MAX
#define FINDER_INFO "com.apple.FinderInfo"
static int iconFD=-1;
static struct stat iconStat;
static int iconPath(const char *p) { return iconFD>=0 && p && !strcmp(p,"/.VolumeIcon.icns"); }
static void iconSetup(const char *path) {
    if (!path) return;
    int fd=open(path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    struct stat s;
    if(fd<0)return;
    if(fstat(fd,&s) || s.st_uid || !S_ISREG(s.st_mode) ||
       (s.st_mode&022) || s.st_size<8 || s.st_size>4194304) { close(fd); return; }
    iconFD=fd;
    iconStat.st_dev=volume;
    iconStat.st_nlink=1;
    iconStat.st_uid=getuid(); iconStat.st_gid=getgid();
    iconStat.st_mode=S_IFREG|0400;
    iconStat.st_size=s.st_size; iconStat.st_blksize=s.st_blksize;
    iconStat.st_blocks=(s.st_size+511)/512;
    iconStat.st_atimespec=s.st_atimespec;
    iconStat.st_mtimespec=s.st_mtimespec;
    iconStat.st_ctimespec=s.st_ctimespec;
    iconStat.st_birthtimespec=s.st_birthtimespec;
}
[[maybe_unused]] static int finderAttr(const char *p,const char *name,char *value,size_t size,uint32_t position) {
    if(iconFD<0 || strcmp(p,"/") || strcmp(name,FINDER_INFO))return -ENOTSUP;
    if(position)return -EINVAL;
    if(!value || !size)return 32;
    if(size<32)return -ERANGE;
    memset(value,0,32);
    value[8]=4; // big-endian kHasCustomIcon
    return 32;
}
[[maybe_unused]] static int finderList(const char *p,char *list,size_t size) {
    if(iconFD<0 || strcmp(p,"/"))return -ENOTSUP;
    if(list && size) {
        if(size<sizeof(FINDER_INFO))return -ERANGE;
        memcpy(list,FINDER_INFO,sizeof(FINDER_INFO));
    }
    return sizeof(FINDER_INFO);
}

#include "FTPath.h"
static int result(int r) { return r<0 ? -errno : r; }
// Reject traversal and resolve the parent using the kernel's no-symlinks
// lookup, including intermediate components. Never pass an absolute path.
struct entry { int dir; const char *leaf; };
static void drop(struct entry *p) { if (p->dir>=0 && p->dir!=root) close(p->dir); }
static int resolve(const char *path, struct entry *out) {
    if(!path || iconPath(path))return -EACCES;
    if(!path || *path!='/') return -EINVAL;
    if(!path[1]) { out->dir=root; out->leaf="."; return 0; }
    const char *rel=path+1, *part=rel;
    for (;;) {
        size_t n=strcspn(part,"/");
        if(!n || (n==1 && *part=='.') || (n==2 && !memcmp(part,"..",2))) return -EPERM;
        if(!part[n]) break;
        part+=n+1;
    }
    out->leaf=part;
    if(part==rel) { out->dir=root; return 0; }
    size_t n=part-rel-1;
    char buf[PATH_MAX];
    if(n>=sizeof(buf)) return -ENAMETOOLONG;
    memcpy(buf,rel,n); buf[n]=0;
    out->dir=openat(root,buf,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC);
    if(out->dir<0) return -errno;
    struct stat st;
    if(fstat(out->dir,&st) || st.st_dev!=volume) return -EXDEV;
    return 0;
}
#define ENTRY(e,p) struct entry e __attribute__((cleanup(drop)))={-1,NULL}; \
    do { int r=resolve((p),&e); if(r<0)return r; } while(0)
static int sanitize(struct stat *s) {
    if(s->st_dev!=volume) return -EXDEV;
    if(!S_ISDIR(s->st_mode) && !S_ISREG(s->st_mode)) return -EOPNOTSUPP;
    s->st_mode=(s->st_mode&S_IFMT)|(S_ISDIR(s->st_mode)?0700:0600);
    s->st_uid=getuid(); s->st_gid=getgid(); s->st_flags=0;
    return 0;
}
static int getattr_(const char *p,struct stat *s) {
    if(iconPath(p)){ *s=iconStat; return 0; }
    ENTRY(e,p);
    if(fstatat(e.dir,e.leaf,s,AT_SYMLINK_NOFOLLOW))return -errno;
    return sanitize(s);
}
static int open_(const char *p, int flags, int dir) {
    ENTRY(e,p);
    int fd=openat(e.dir,e.leaf,flags|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK,0600);
    if(fd<0)return -errno;
    struct stat st;
    if(fstat(fd,&st) || st.st_dev!=volume || (dir ? !(S_ISREG(st.st_mode)||S_ISDIR(st.st_mode)) : !S_ISREG(st.st_mode))) {
        close(fd); return -EPERM;
    }
    return fd;
}
static int mkdir_(const char *p,mode_t m) { ENTRY(e,p);return result(mkdirat(e.dir,e.leaf,0700)); }
static int unlink_(const char *p) { ENTRY(e,p);return result(unlinkat(e.dir,e.leaf,0)); }
static int rmdir_(const char *p) { ENTRY(e,p);return result(unlinkat(e.dir,e.leaf,AT_REMOVEDIR)); }
static int renamex_(const char *p,const char *q,unsigned int flags) {
    ENTRY(a,p); ENTRY(b,q);
    if(flags & ~RENAME_EXCL)return -ENOTSUP;
    if(flags) {
        if(!renameatx_np(a.dir,a.leaf,b.dir,b.leaf,flags)) return 0;
        if(errno!=ENOTSUP && errno!=ENOSYS)return -errno;
        // NFSv3 lacks RENAME_EXCL. This is the only writer to the private
        // mount and all its requests are serialized.
        struct stat s;
        if(!fstatat(b.dir,b.leaf,&s,AT_SYMLINK_NOFOLLOW)) return -EEXIST;
        if(errno!=ENOENT)return -errno;
    }
    return result(renameat(a.dir,a.leaf,b.dir,b.leaf));
}
static int parentTimes(const char *p,const struct timespec t[2]) {
    ENTRY(e,p); return result(utimensat(e.dir,e.leaf,t,AT_SYMLINK_NOFOLLOW));
}
// Capture a validated directory at open time. The serialized loop keeps
// one directory stream per handle. No path reconstruction for handle I/O.
// FSKit sets creation time immediately after CREATE/MKDIR. If NFS does
// not support custom birth times, retain NTFS's own creation timestamp.
static int setbirth(const char *p,const struct timespec *ts) {
    int fd=open_(p,O_RDONLY,1);
    if(fd<0)return fd;
    struct attrlist attrs={.bitmapcount=ATTR_BIT_MAP_COUNT,.commonattr=ATTR_CMN_CRTIME};
    struct timespec value=*ts;
    int r=result(fsetattrlist(fd,&attrs,&value,sizeof(value),0));
    close(fd);
    return r==-ENOTSUP || r==-EINVAL || r==-ENOSYS ? 0 : r;
}
// Supply FinderInfo and .VolumeIcon.icns virtually. Only use
// read-only system resources. No path or mount options come from the card.
static const char *systemIcon(const char *kind) {
    const char *path=NULL;
    if(!strcmp(kind,"sd"))
        path="/System/Library/Extensions/IOSCSIArchitectureModelFamily.kext/Contents/Resources/SD.icns";
    else if(!strcmp(kind,"removable"))
        path="/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/Removable.icns";
    else if(!strcmp(kind,"external"))
        path="/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/External.icns";
    else if(!strcmp(kind,"image"))
        path="/System/Library/PrivateFrameworks/DiskImages.framework/Versions/A/Resources/CDiskImage.icns";
    struct stat sb;
    if(!path || stat(path,&sb) || !S_ISREG(sb.st_mode) || sb.st_uid!=0 ||
       sb.st_size<8 || sb.st_size>4194304 || access(path,R_OK))return NULL;
    return path;
}
static int initialize(int argc,char **argv,char mp[PATH_MAX]) {
    if((argc!=3 && argc!=4) || !getuid() || getuid()!=geteuid())return 70;
    const char *name=argv[2];
    if(!*name || !strcmp(name,"..") || *name=='.' || strlen(name)>160 || strpbrk(name,",/\\:\r\n"))return 70;
    struct statfs fs;
    struct stat st;
    root=open(argv[1],O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW_ANY);
    if(root<0 || fstat(root,&st) || fstatfs(root,&fs) || strcmp(fs.f_fstypename,"nfs") ||
       strcmp(fs.f_mntonname,argv[1]) || fs.f_owner!=getuid() || !(fs.f_flags&MNT_DONTBROWSE) ||
       (fs.f_flags&MNT_RDONLY) || !strstr(fs.f_mntfromname,"/openmacfuse."))return 71;
    volume=st.st_dev;

    const char *identity=getenv("MP_SESSION_INODE");
    if(identity) {
        const char *site="/Volumes/MountPoint";
        char *end=NULL;
        errno=0;
        unsigned long long ino=strtoull(identity,&end,10);
        if(errno||!ino||!end||*end)return 72;
        int fd=open(site,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW_ANY);
        if(fd<0)return 72;
        struct stat a,parent;
        if(lstat("/Volumes",&parent)||fstat(fd,&a)||a.st_uid!=getuid()||
           a.st_dev!=parent.st_dev||(a.st_mode&07777)!=0700||a.st_ino!=ino){
            close(fd);return 72;
        }
        DIR *dir=fdopendir(fd);
        if(!dir){close(fd);return 72;}
        bool empty=true;
        errno=0;
        while(auto *ent=readdir(dir)){
            if(strcmp(ent->d_name,".") && strcmp(ent->d_name,"..")){empty=false;break;}
        }
        int err=errno;
        if(closedir(dir)||err||!empty)return 72;
        snprintf(mp,PATH_MAX,"%s",site);
    } else if(prepareView(mp,PATH_MAX,name))return 72;
    iconSetup(systemIcon(argc==4 ? argv[3] : "external"));
    return 0;
}
