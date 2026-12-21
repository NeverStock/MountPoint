// SPDX-License-Identifier: GPL-2.0-or-later
// Private to the signed SD service. No component or path from a caller.
#pragma once
#include <dispatch/dispatch.h>
#include <signal.h>
#include <sys/stat.h>
#include <sys/mount.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <stdbool.h>
#include <string.h>
#include <stdlib.h>
#define MP_LEAF "MountPoint"
#define MP_PARENT "/Volumes"
#define MP_SITE MP_PARENT "/" MP_LEAF
struct Place {int parent; dev_t dev; ino_t ino; uid_t owner;};
static bool siteFree(void){
    struct statfs *table=NULL;
    int count=getmntinfo_r_np(&table,MNT_NOWAIT);
    bool ok=table && count>0;
    for(int i=0;ok && i<count;i++)
        if(!strcmp(table[i].f_mntonname,MP_SITE))ok=false;
    free(table);
    return ok;
}
// The only destructive call is rmdir on an empty directory. A remount,
// symlink, replacement inode, ownership change or nonempty folder is left alone.
static void retirePlace(struct Place s){
    struct stat st;
    if(s.parent<0)return;
    if(siteFree() && !fstatat(s.parent,MP_LEAF,&st,AT_SYMLINK_NOFOLLOW) &&
       S_ISDIR(st.st_mode) && st.st_ino==s.ino && st.st_dev==s.dev &&
       st.st_uid==s.owner && (st.st_mode&07777)==0700)
        (void)unlinkat(s.parent,MP_LEAF,AT_REMOVEDIR);
    close(s.parent);
}
static bool makePlace(uid_t user,struct Place *out){
    if(user<501 || !siteFree())return false;
    int p=open(MP_PARENT,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC);
    struct stat parent,st;
    if(p<0)return false;
    // /Volumes is under root's exclusive control. Never adopt existing entries.
    if(fstat(p,&parent) || parent.st_uid!=geteuid() || (parent.st_mode&0022) ||
       mkdirat(p,MP_LEAF,0700)){
        close(p);return false;
    }
    int d=openat(p,MP_LEAF,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW_ANY);
    if(d<0 || fstat(d,&st) || st.st_uid!=geteuid() || st.st_dev!=parent.st_dev ||
       (st.st_mode&07777)!=0700){
        if(d>=0)close(d);
        close(p);return false;
    }
    struct Place s={p,st.st_dev,st.st_ino,st.st_uid};
    if(fchown(d,user,(gid_t)-1)){
        close(d);retirePlace(s);return false;
    }
    close(d);
    s.owner=user;
    if(!siteFree() || fstatat(p,MP_LEAF,&st,AT_SYMLINK_NOFOLLOW) ||
       st.st_dev!=s.dev || st.st_ino!=s.ino || st.st_uid!=user ||
       !S_ISDIR(st.st_mode) || (st.st_mode&07777)!=0700){
        retirePlace(s);return false;
    }
    *out=s;return true;
}
// The trusted engine closes its XPC connection immediately after receiving
// the device. Its process stays alive until the hidden NTFS mount has closed.
// Watch that process once. No recurring timer, no additional worker.
static bool placeForEngine(uid_t uid,pid_t pid){
    if(pid<=1 || kill(pid,0))return false;
    dispatch_source_t exitEvent=dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC,
                            (uintptr_t)pid,DISPATCH_PROC_EXIT,dispatch_get_main_queue());
    if(!exitEvent)return false;
    struct Place s={.parent=-1};
    if(!makePlace(uid,&s)){
        dispatch_source_cancel(exitEvent);
        dispatch_activate(exitEvent);
        dispatch_release(exitEvent);
        return false;
    }
    dispatch_source_set_cancel_handler(exitEvent,^{
        retirePlace(s);
        dispatch_release(exitEvent);
    });
    dispatch_source_set_event_handler(exitEvent,^{dispatch_source_cancel(exitEvent);});
    dispatch_source_set_registration_handler(exitEvent,^{
        if(kill(pid,0) && errno==ESRCH)dispatch_source_cancel(exitEvent);
    });
    dispatch_activate(exitEvent);
    return true;
}
