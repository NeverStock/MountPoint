// SPDX-License-Identifier: GPL-2.0-or-later
#define FUSE_USE_VERSION 26
#include <fuse.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/statvfs.h>
#include <stdio.h>
#include <stdlib.h>
#include "host.h"
#include "../FTPath.h"
#include "wire.h"
typedef struct fuse_file_info FI;
static int peer,failed,broken,started,ended,ro;
static char names[BLOCK];
// Linux errno numbers differ from Darwin. Unknown values fail closed.
static int darwin(int e) {
    switch(e) {
    case 1:return EPERM;case 2:return ENOENT;case 9:return EBADF;case 12:return ENOMEM;
    case 13:return EACCES;case 16:return EBUSY;case 17:return EEXIST;case 18:return EXDEV;
    case 20:return ENOTDIR;case 21:return EISDIR;case 22:return EINVAL;case 24:return EMFILE;
    case 27:return EFBIG;case 28:return ENOSPC;case 30:return EROFS;case 31:return EMLINK;
    case 36:return ENAMETOOLONG;case 39:return ENOTEMPTY;case 40:return ELOOP;
    case 95:return ENOTSUP;case 122:return EDQUOT;default:return EIO;
    }
}
// FUSE-T runs single-threaded. Never trust a size or a path from a guest.
static int call(Request q,const char *p,const char *t,void *buf,Reply *r) {
    if(broken)return -EIO;
    q.n1=p?strlen(p):0;q.n2=t?strlen(t):0;
    if(q.n1>=MAX_NAME || q.n2>=MAX_NAME)return -ENAMETOOLONG;
    if(q.size>BLOCK)return -EINVAL;
    Reply scratch;
    if(!r)r=&scratch;
    if(transfer(peer,&q,sizeof(q),1) || transfer(peer,(void *)p,q.n1,1) ||
       transfer(peer,(void *)t,q.n2,1) || (q.op==WRITE && transfer(peer,buf,q.size,1)) ||
       transfer(peer,r,sizeof(*r),0))goto bad;
    if(r->error) {
        if(r->error>0 || r->error < -4096)goto bad;
        int e=darwin(-r->error);
        if(e==EIO || e==ENOSPC || e==EDQUOT)failed=1;
        return -e;
    }
    if(q.op==WRITE && r->count!=q.size)goto bad;
    if((q.op==LIST || q.op==READ) && (r->count>q.size || transfer(peer,buf,r->count,0)))goto bad;
    return 0;
bad:
    failed=broken=1;shutdown(peer,SHUT_RDWR);return -EIO;
}
static int attr(const char *p,struct stat *s,FI *i) {
    Reply r;int rc=call((Request){.op=i?FINFO:INFO,.handle=i?i->fh:0},p,NULL,NULL,&r);
    if(rc)return rc;
    memset(s,0,sizeof(*s));
    s->st_ino=r.ino;s->st_uid=getuid();s->st_gid=getgid();
    s->st_mode=(r.dir?S_IFDIR|0500:S_IFREG|0400)|(ro?0:0200);
    s->st_nlink=r.nlink;s->st_size=r.bytes;s->st_blocks=r.blocks;s->st_blksize=4096;
    s->st_atimespec=(struct timespec){r.at,r.an};s->st_mtimespec=(struct timespec){r.mt,r.mn};
    s->st_ctimespec=(struct timespec){r.ct,r.cn};s->st_birthtimespec=s->st_ctimespec;
    return 0;
}
static int getattr_(const char *p,struct stat *s){return attr(p,s,NULL);}
static int access_(const char *p,int m){
    if(ro && (m&W_OK))return -EROFS;
    struct stat st;int rc=getattr_(p,&st);
    if(rc)return rc;
    return (m&X_OK) && !S_ISDIR(st.st_mode)?-EACCES:0;
}
static int getfile(const char *p,FI *i,int create){
    unsigned f=((i->flags&O_ACCMODE)!=O_RDONLY) | ((i->flags&O_TRUNC)?2:0) | ((i->flags&O_SYNC)?4:0);
    if(ro && (create || (f&3)))return -EROFS;
    Reply r;int rc=call((Request){.op=create?CREATE:OPEN,.flags=f},p,NULL,NULL,&r);
    if(!rc)i->fh=r.handle;
    return rc;
}
static int open_(const char *p,FI *i){return getfile(p,i,0);}
static int create_(const char *p,mode_t m,FI *i){return getfile(p,i,1);}
static int io(char *buf,size_t n,off_t off,FI *i,int wr){
    if(wr && ro)return -EROFS;
    if(n>INT_MAX || off<0 || off>INT64_MAX-(int64_t)n)return -EINVAL;
    size_t done=0;
    while(done<n){
        unsigned amount=n-done>BLOCK ? BLOCK:n-done;
        Reply r;
        int rc=call((Request){.op=wr?WRITE:READ,.handle=i->fh,.off=off+done,.size=amount},NULL,NULL,buf+done,&r);
        if(rc)return rc;
        done+=r.count;
        if(r.count<amount)break;
    }
    return (int)done;
}
static int read_(const char *p,char *b,size_t n,off_t off,FI *i){return io(b,n,off,i,0);}
static int write_(const char *p,const char *b,size_t n,off_t off,FI *i){return io((void *)b,n,off,i,1);}
static int flush_(const char *p,FI *i){
    return (i->flags&O_ACCMODE)==O_RDONLY?0:call((Request){.op=SYNC,.handle=i->fh},NULL,NULL,NULL,NULL);
}
static int fsync_(const char *p,int data,FI *i){return flush_(p,i);}
static int release_(const char *p,FI *i){
    return call((Request){.op=CLOSE,.handle=i->fh,.flags=(i->flags&O_ACCMODE)!=O_RDONLY},NULL,NULL,NULL,NULL);
}
static int change(const char *p,int op){return ro?-EROFS:call((Request){.op=op},p,NULL,NULL,NULL);}
static int mkdir_(const char *p,mode_t m){return change(p,MKDIR);}
static int unlink_(const char *p){return change(p,UNLINK);}
static int rmdir_(const char *p){return change(p,RMDIR);}
static int renamex_(const char *p,const char *t,unsigned flags){
    if(flags & ~RENAME_EXCL)return -ENOTSUP;
    return ro?-EROFS:call((Request){.op=RENAME,.flags=!!flags},p,t,NULL,NULL);
}
static int rename_(const char *p,const char *t){return renamex_(p,t,0);}
static int trunc_(const char *p,off_t n,FI *i){
    return ro?-EROFS:call((Request){.op=TRUNC,.off=n,.handle=i?i->fh:0},p,NULL,NULL,NULL);
}
static int truncate_(const char *p,off_t n){return trunc_(p,n,NULL);}
static int times_(const char *p,const struct timespec ts[2]){
    return ro?-EROFS:call((Request){.op=TIMES,.at=ts[0].tv_sec,.an=ts[0].tv_nsec,
        .mt=ts[1].tv_sec,.mn=ts[1].tv_nsec},p,NULL,NULL,NULL);
}
static int ls_(const char *p,void *b,fuse_fill_dir_t fill,off_t off,FI *i){
    uint64_t cursor=0;
    for(;;){
        Reply r;
        int rc=call((Request){.op=LIST,.off=cursor,.size=BLOCK},p,NULL,names,&r);
        if(rc)return rc;
        for(unsigned j=0;j<r.count;){
            size_t n=strnlen(names+j,r.count-j);
            if(!n || n>255 || n==r.count-j || memchr(names+j,'/',n))return -EIO;
            if(fill(b,names+j,NULL,0))return 0;
            j+=n+1;
        }
        if(!r.handle)return 0;
        if(!r.count || r.ino==cursor)return -EIO;
        cursor=r.ino;
    }
}
static int space_(const char *p,struct statvfs *st){
    Reply r;int rc=call((Request){.op=SPACE},NULL,NULL,NULL,&r);
    if(rc)return rc;
    memset(st,0,sizeof(*st));
    if(!r.bsize || r.bsize>1048576 || r.blocks>INT64_MAX/r.bsize || r.avail>r.blocks || r.free>r.blocks)return -EIO;
    st->f_bsize=st->f_frsize=r.bsize;st->f_blocks=r.blocks;st->f_bfree=r.free;st->f_bavail=r.avail;
    st->f_files=r.ino;st->f_ffree=st->f_favail=r.nlink;st->f_namemax=255;
    return 0;
}
static int birth(const char *p,const struct timespec *ts){return access_(p,F_OK);}
static int mode_(const char *p,mode_t mode){return access_(p,F_OK);}
static int owner_(const char *p,uid_t uid,gid_t gid){
    if((uid!=(uid_t)-1 && uid!=getuid()) || (gid!=(gid_t)-1 && gid!=getgid()))return -EPERM;
    return access_(p,F_OK);
}
static void *begin(struct fuse_conn_info *c){started=1;return NULL;}
static void end(void *p){ended=1;}
static struct fuse_operations ops={
    .init=begin,.destroy=end,.getattr=getattr_,.fgetattr=attr,.access=access_,.chmod=mode_,.chown=owner_,
    .open=open_,.create=create_,.read=read_,.write=write_,.flush=flush_,.fsync=fsync_,.release=release_,
    .mkdir=mkdir_,.rmdir=rmdir_,.unlink=unlink_,.rename=rename_,.truncate=truncate_,
    .ftruncate=trunc_,.utimens=times_,.setcrtime=birth,.readdir=ls_,.statfs=space_
};
int publish_volume(int fd,const char *base,int readonly){
    peer=fd;ro=readonly;
    int yes=1;setsockopt(peer,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof(yes));
    struct timeval tv={.tv_sec=90};
    setsockopt(peer,SOL_SOCKET,SO_RCVTIMEO,&tv,sizeof(tv));
    setsockopt(peer,SOL_SOCKET,SO_SNDTIMEO,&tv,sizeof(tv));
    char hello[8]={0},opts[384],path[256],label[196];
    if(transfer(peer,hello,sizeof(hello),0) || hello[7])return 73;
    const char *fs=NULL;
    if(!strcmp(hello,"ext2") || !strcmp(hello,"ext3") || !strcmp(hello,"ext4"))fs=hello;
    if(!strcmp(hello,"xfs"))fs="XFS";
    if(!strcmp(hello,"btrfs"))fs="Btrfs";
    if(!strcmp(hello,"zfs"))fs="ZFS";
    if(!fs || !*base || strlen(base)>150 || *base=='.' || strpbrk(base,",/\\:\r\n"))return 73;
    snprintf(label,sizeof(label),"%s %s",base,fs);
    if(prepareView(path,sizeof(path),label))return 72;
    snprintf(opts,sizeof(opts),"backend=fskit,local,nobonjour,volname=%s,nodev,nosuid,noexec,default_permissions%s",label,ro?",ro":"");
    char *args[]={"MountPoint","-f","-s","-o",opts,path,NULL};
    printf("%s\n",fs);fflush(stdout);
    int rc=fuse_main(6,args,&ops,NULL);
    Request q={.op=DONE};
    if(transfer(fd,&q,sizeof(q),1) || failed)return 74;
    return !rc && started && ended?0:73;
}
