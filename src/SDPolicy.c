// SPDX-License-Identifier: GPL-2.0-or-later
// The launchd label is retained across upgrades. No per-card secrets.
#include <CoreFoundation/CoreFoundation.h>
#include <DiskArbitration/DiskArbitration.h>
#include <IOKit/IOKitLib.h>
#include <sys/stat.h>
#include <sys/mount.h>
#include <sys/disk.h>
#include <sys/ioctl.h>
#include <fcntl.h>
#include <stdio.h>
#include <limits.h>
#include "ExternalMedia.h"

struct Identity {
    uint64_t token, parent, size;
    dev_t dev;
    uint32_t block;
    enum Family family;
    bool whole;
};
static bool diskName(const char *p) {
    if(!p || strnlen(p,25)>=25 || strncmp(p,"disk",4))return false;
    p+=4;
    size_t n=strspn(p,"0123456789");
    if(!n || (p[0]=='0' && n>1))return false;
    if(!p[n])return true;
    if(p[n]!='s')return false;
    p+=n+1;
    return *p && *p!='0' && p[strspn(p,"0123456789")]==0;
}
static long long num(CFTypeRef v) {
    long long a=-1;
    if(v && CFGetTypeID(v)==CFNumberGetTypeID()) CFNumberGetValue(v,kCFNumberLongLongType,&a);
    return a;
}
static bool stringValue(CFTypeRef obj,char *buf,size_t cap) {
    *buf=0;
    return !obj || (CFGetTypeID(obj)==CFStringGetTypeID() && CFStringGetCString(obj,buf,cap,kCFStringEncodingUTF8));
}
static bool externalLocation(io_service_t media) {
    CFTypeRef props=IORegistryEntrySearchCFProperty(media,kIOServicePlane,CFSTR("Protocol Characteristics"),
        NULL,kIORegistryIterateRecursively|kIORegistryIterateParents);
    CFTypeRef where=props && CFGetTypeID(props)==CFDictionaryGetTypeID() ?
        CFDictionaryGetValue(props,CFSTR("Physical Interconnect Location")) : NULL;
    bool yes=where && CFEqual(where,CFSTR("External"));
    if(props)CFRelease(props);
    return yes;
}
static bool describe(const char *bsd,int64_t action,struct Identity *result) {
    if(!diskName(bsd))return false;
    bool ok=false;
    DASessionRef sess=DASessionCreate(NULL);
    DADiskRef disk=sess ? DADiskCreateFromBSDName(NULL,sess,bsd) : NULL;
    DADiskRef root=disk ? DADiskCopyWholeDisk(disk) : NULL;
    CFDictionaryRef desc=disk ? DADiskCopyDescription(disk) : NULL;
    CFDictionaryRef whole=root ? DADiskCopyDescription(root) : NULL;
    io_service_t media=disk ? DADiskCopyIOMedia(disk) : 0;
    io_service_t parent=root ? DADiskCopyIOMedia(root) : 0;
    if(!media || !parent || !desc || !whole || !IOObjectConformsTo(media,"IOMedia") ||
       !IOObjectConformsTo(parent,"IOMedia") || !DADiskGetBSDName(disk) || strcmp(DADiskGetBSDName(disk),bsd) ||
       IORegistryEntryGetRegistryEntryID(media,&result->token) || !result->token ||
       IORegistryEntryGetRegistryEntryID(parent,&result->parent) || !result->parent) goto done;
    #define FIELD(k) CFDictionaryGetValue(desc,kDADiskDescription##k##Key)
    #define ROOT(k) CFDictionaryGetValue(whole,kDADiskDescription##k##Key)
    char bus[100],model[512],kind[128],type[128];
    if(!stringValue(FIELD(DeviceProtocol),bus,sizeof(bus)) || !stringValue(FIELD(DeviceModel),model,sizeof(model)) ||
       !stringValue(FIELD(VolumeKind),kind,sizeof(kind)) || !stringValue(FIELD(MediaContent),type,sizeof(type)))goto done;
    long long majorNo=num(FIELD(MediaBSDMajor)),minorNo=num(FIELD(MediaBSDMinor)),size=num(FIELD(MediaSize));
    long long block=num(FIELD(MediaBlockSize));
    if(majorNo<0 || majorNo>255 || minorNo<0 || minorNo>0xffffff || size<=0 ||
       (block!=512 && block!=4096) || ROOT(MediaWhole)!=kCFBooleanTrue ||
       !ROOT(DeviceProtocol) || !FIELD(DeviceProtocol) || !CFEqual(FIELD(DeviceProtocol),ROOT(DeviceProtocol)) ||
       ROOT(VolumeNetwork)==kCFBooleanTrue || (ROOT(VolumePath) && wantsDevice(action)) ||
       (FIELD(MediaWhole)!=kCFBooleanFalse && FIELD(MediaWhole)!=kCFBooleanTrue))goto done;
    result->whole=FIELD(MediaWhole)==kCFBooleanTrue;
    if(result->whole!=(result->token==result->parent) || result->whole!=(strchr(bsd+4,'s')==NULL))goto done;
    bool internal=FIELD(DeviceInternal)==kCFBooleanTrue || ROOT(DeviceInternal)==kCFBooleanTrue;
    bool external=FIELD(DeviceInternal)==kCFBooleanFalse || ROOT(DeviceInternal)==kCFBooleanFalse;
    struct Media m={.bus=bus,.model=model,.content=type,.kind=kind,.internal=internal ? 1 : external ? 0 : -1,
        .externalLocation=(!internal && !external && externalLocation(parent)),
        .removable=FIELD(MediaRemovable)==kCFBooleanTrue,.local=FIELD(VolumeNetwork)==kCFBooleanFalse,
        .leaf=FIELD(MediaLeaf)==kCFBooleanTrue,.whole=result->whole,.mounted=FIELD(VolumePath)!=NULL,
        .writable=FIELD(MediaWritable)==kCFBooleanTrue,.bytes=(uint64_t)size,.block=(uint32_t)block};
    result->family=classify(&m,action);
    if (result->family==UNKNOWN)goto done;
    result->size=m.bytes;result->block=m.block;
    result->dev=makedev(majorNo,minorNo);
    ok=true;
done:
    if(media)IOObjectRelease(media);
    if(parent)IOObjectRelease(parent);
    if(desc)CFRelease(desc);
    if(whole)CFRelease(whole);
    if(root)CFRelease(root);
    if(disk)CFRelease(disk);
    if(sess)CFRelease(sess);
    return ok;
}

#if !defined(MP_TEST_POLICY) && !defined(MP_JOURNAL)
#include "Enrolled.h"
#ifndef MP_TEST_XPC
#include "Account.h"
static uid_t boundUID;
#define ENROLLED_UID boundUID
#endif
#include "Places.h"
#include <xpc/xpc.h>
#include <Security/Security.h>

static SecRequirementRef ntClient,vmClient;
static bool consoleOwner(void) {
    struct stat st;
    if(stat("/dev/console",&st) || st.st_uid!=ENROLLED_UID)return false;
#ifdef MP_TEST_XPC
    return true;
#else
    return currentAccount("/Library/PrivilegedHelperTools/" NT_SERVICE ".account",0,st.st_uid);
#endif
}
static bool unmounted(const char *bsd) {
    struct statfs *table=NULL;
    int n=getmntinfo_r_np(&table,MNT_NOWAIT);
    bool ok=n>0 && table;
    for(int i=0;ok && i<n;i++) {
        const char *node=table[i].f_mntfromname;
        if(!strncmp(node,"/dev/",5) && !strcmp(node+5+(node[5]=='r'),bsd))ok=false;
    }
    free(table);
    return ok;
}
static bool trustedRequest(xpc_object_t req,int64_t action) {
    SecCodeRef source=NULL;
    if(SecCodeCreateWithXPCMessage(req,kSecCSDefaultFlags,&source)!=errSecSuccess || !source)return false;
    SecRequirementRef rule=isGuestAction(action) ? vmClient : ntClient;
    OSStatus status=SecCodeCheckValidity(source,kSecCSDefaultFlags,rule);
    CFRelease(source);
    return status==errSecSuccess;
}
static int respond(xpc_object_t req,xpc_object_t reply,pid_t peerPID) {
    int64_t action=xpc_dictionary_get_int64(req,"action");
    if(!trustedRequest(req,action))return NT_DENIED;
    if(action==NT_PING || action==MP_GUEST_PING)return NT_READY;
    if(!wantsDevice(action) && action!=NT_MATCH && action!=MP_GUEST_MATCH)return NT_OTHER;
    uint64_t token=xpc_dictionary_get_uint64(req,"token");
    const char *bsd=xpc_dictionary_get_string(req,"bsd");
    struct Identity a={0},b={0};
    if(!token || !describe(bsd,action,&a) || a.token!=token)return NT_OTHER;
    if(!wantsDevice(action))return NT_READY;
    bool guest=isGuestAction(action);
    char node[64];
    snprintf(node,sizeof(node),guest ? "/dev/r%s" : "/dev/%s",bsd);
    struct stat s,path;
    mode_t kind=guest ? S_IFCHR : S_IFBLK;
    if(!unmounted(bsd) || lstat(node,&s) || (s.st_mode&S_IFMT)!=kind || s.st_rdev!=a.dev)return NT_BUSY;
    int mode=action==MP_GUEST_RO ? O_RDONLY : O_RDWR;
    int fd=open(node,mode|O_EXCL|O_NOFOLLOW|O_CLOEXEC);
    if(fd<0)return errno==EBUSY ? NT_BUSY : NT_DENIED;
    uint64_t count=0;
    uint32_t block=0;
    int flags=fcntl(fd,F_GETFL);
    bool ok=flags>=0 && (flags&O_ACCMODE)==mode &&
        !fstat(fd,&s) && (s.st_mode&S_IFMT)==kind && s.st_rdev==a.dev &&
        !ioctl(fd,DKIOCGETBLOCKSIZE,&block) && block==a.block &&
        !ioctl(fd,DKIOCGETBLOCKCOUNT,&count) && count==a.size/block &&
        signatureOK(fd,a.family,block,a.whole) &&
        !lstat(node,&path) && path.st_rdev==a.dev && (path.st_mode&S_IFMT)==kind &&
        describe(bsd,action,&b) && b.token==a.token && b.parent==a.parent && b.dev==a.dev &&
        b.family==a.family && b.block==a.block && b.size==a.size &&
        unmounted(bsd) && consoleOwner();
    if(ok && !guest && !placeForEngine(ENROLLED_UID,peerPID)){close(fd);return NT_LOCATION;}
    if(ok)xpc_dictionary_set_fd(reply,"device",fd);
    close(fd);
    return ok ? NT_READY : NT_CHANGED;
}
static bool configureTrust(void) {
    return SecRequirementCreateWithString(CFSTR(NT_REQUIREMENT),kSecCSDefaultFlags,&ntClient)==errSecSuccess &&
           SecRequirementCreateWithString(CFSTR(VM_REQUIREMENT),kSecCSDefaultFlags,&vmClient)==errSecSuccess;
}
static void listenPeer(xpc_connection_t peer,dispatch_queue_t q) {
    xpc_connection_set_target_queue(peer,q);
    if(xpc_connection_set_peer_code_signing_requirement(peer,CLIENT_REQUIREMENT)) {
        xpc_connection_cancel(peer);return;
    }
    xpc_connection_set_event_handler(peer,^(xpc_object_t req){
        if(xpc_get_type(req)!=XPC_TYPE_DICTIONARY)return;
        xpc_object_t reply=xpc_dictionary_create_reply(req);
        if(!reply)return;
        int rc=NT_DENIED;
        if(xpc_connection_get_euid(peer)==ENROLLED_UID && consoleOwner())
            rc=respond(req,reply,xpc_connection_get_pid(peer));
        xpc_dictionary_set_int64(reply,"result",rc);
        xpc_connection_send_message(peer,reply);
        xpc_release(reply);
    });
    xpc_connection_resume(peer);
}
#ifndef MP_TEST_XPC
int main(void) {
    struct stat console;
    if(geteuid()!=0 || getuid()!=0 || stat("/dev/console",&console))return 1;
    boundUID=console.st_uid;
    if(!consoleOwner() || !configureTrust())return 1;
    dispatch_queue_t q=dispatch_get_main_queue();
    xpc_connection_t service=xpc_connection_create_mach_service(NT_SERVICE,q,XPC_CONNECTION_MACH_SERVICE_LISTENER);
    if(!service)return 2;
    xpc_connection_set_event_handler(service,^(xpc_object_t peer) {
        if(xpc_get_type(peer)==XPC_TYPE_CONNECTION)listenPeer(peer,q);
    });
    xpc_connection_resume(service);
    dispatch_main();
}
#endif
#endif
