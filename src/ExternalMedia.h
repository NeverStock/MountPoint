// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <sys/types.h>
#include <unistd.h>
#include <string.h>
#include <stdlib.h>
#include <errno.h>
#include "Access.h"

enum Family { UNKNOWN, NTFS, LINUX_PART, ZFS_PART };
struct Media {
    const char *bus, *model, *content, *kind;
    // 1 internal, 0 external, -1 not reported by Disk Arbitration
    int internal;
    bool externalLocation, removable, local, leaf, whole, mounted, writable;
    uint64_t bytes;
    uint32_t block;
};
static bool equal(const char *a,const char *b) {return a && !strcasecmp(a,b);}
static bool isGuestAction(int64_t action) {
    return action==MP_GUEST_MATCH || action==MP_GUEST_RO || action==MP_GUEST_RW || action==MP_GUEST_PING;
}
static bool wantsDevice(int64_t action) {
    return action==NT_ACCESS || action==MP_GUEST_RO || action==MP_GUEST_RW;
}
static bool supportedBus(const char *name) {
    static const char *list[]={"USB","Secure Digital","Thunderbolt","PCI-Express","PCI Express",
        "Serial ATA","SATA","ATA","NVMe","FireWire","SCSI","SAS","Serial Attached SCSI"};
    for (size_t i=0;i<sizeof(list)/sizeof(*list);i++) if (equal(name,list[i]))return true;
    return false;
}
static enum Family classify(const struct Media *m,int64_t action) {
    if (!supportedBus(m->bus) || equal(m->model,"Disk Image") || !m->local || !m->leaf ||
        !m->bytes || (m->block!=512 && m->block!=4096) || m->bytes%m->block ||
        m->bytes<1024*1024 || (m->mounted && wantsDevice(action))) return UNKNOWN;
    bool reader=equal(m->bus,"Secure Digital") && m->removable &&
        (equal(m->model,"Built In SDXC Reader") || equal(m->model,"Built-in SD Card Reader"));
    if (!reader && m->internal!=0 && !(m->internal<0 && m->externalLocation)) return UNKNOWN;
    const char *type=m->content;
    if (action==NT_MATCH || action==NT_ACCESS) {
        if(!m->writable || !equal(m->kind,"ntfs"))return UNKNOWN;
        // Whole media must be a single leaf recognised by macOS as NTFS.
        if (equal(type,"EBD0A0A2-B9E5-4433-87C0-68B6B72699C7") ||
            equal(type,"Windows_NTFS") || equal(type,"0x07") || equal(type,"0x7") ||
            equal(type,"Microsoft Basic Data") || equal(type,"NTFS") ||
            (m->whole && (!*type || equal(type,"DOS_FAT_32") || equal(type,"DOS_FAT_16"))))return NTFS;
        return UNKNOWN;
    }
    if ((action!=MP_GUEST_MATCH && action!=MP_GUEST_RO && action!=MP_GUEST_RW) ||
        m->whole || m->mounted || *m->kind || (!m->writable && action==MP_GUEST_RW))return UNKNOWN;
    if (equal(type,"0FC63DAF-8483-4772-8E79-3D69D8477DE4") || equal(type,"0x83") ||
        equal(type,"Linux") || equal(type,"Linux Filesystem"))return LINUX_PART;
    if (equal(type,"6A898CC3-1DD2-11B2-99A6-080020736631") || equal(type,"516E7CBA-6ECF-11D6-8FF8-00022D09712B") ||
        equal(type,"Solaris_USR") || equal(type,"FreeBSD_ZFS") || equal(type,"ZFS"))return ZFS_PART;
    return UNKNOWN;
}
// Limit the privileged probe to fixed, block-aligned offsets. Filesystem
// metadata and compatibility are parsed only by the normal backend.
static bool signatureOK(int fd,enum Family family,uint32_t block,bool whole) {
    if (block!=512 && block!=4096)return false;
    unsigned char *p=NULL;
    if (posix_memalign((void **)&p,4096,262144))return false;
    size_t bytes=family==NTFS ? 8192 : 262144;
    bool ok=false;
    if(pread(fd,p,bytes,0)!=(ssize_t)bytes)goto done;
    if (family==NTFS) {
        uint32_t sector=p[11]|(p[12]<<8);
        ok=!memcmp(p+3,"NTFS    ",8) && p[510]==0x55 && p[511]==0xaa &&
            (sector==512 || sector==1024 || sector==2048 || sector==4096) && sector>=block;
        if(whole) {
            if(!memcmp(p+block,"EFI PART",8))ok=false;
            for (size_t i=446;i<510;i+=16) if(p[i+4])ok=false;
        }
        goto done;
    }
    if (whole || !memcmp(p+3,"NTFS    ",8) || !memcmp(p+3,"EXFAT   ",8) ||
        !memcmp(p+32,"NXSB",4) || !memcmp(p,"LUKS\xba\xbe",6) ||
        !memcmp(p+block,"EFI PART",8))goto done;
    if (family==LINUX_PART) {
        if (!memcmp(p,"XFSB",4) || !memcmp(p+65536+64,"_BHRfS_M",8) ||
            (p[1080]==0x53 && p[1081]==0xef)) {ok=true;goto done;}
    }
    // A Linux partition can contain a ZFS member. Validate the nvlist
    // header and an uberblock in the first vdev label in either byte order.
    if ((family==ZFS_PART || family==LINUX_PART) && p[16384]==1 && p[16385]<=1 && !p[16386] && !p[16387]) {
        for (size_t i=131072;i<262144;i+=1024) {
            uint64_t magic;
            memcpy(&magic,p+i,sizeof(magic));
            if (magic==0xbab10c || __builtin_bswap64(magic)==0xbab10c) {ok=true;break;}
        }
    }
done:
    free(p);
    return ok;
}
