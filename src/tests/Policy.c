// SPDX-License-Identifier: GPL-2.0-or-later
#define MP_TEST_POLICY 1
#include "../SDPolicy.c"
#include <assert.h>
int main(int argc,char **argv) {
    assert(getuid()!=0 && geteuid()==getuid());
    assert(!diskName("disk") && !diskName("disk1s2s3") && !diskName("disk2s5/") && !diskName("disk0s0"));
    assert(diskName("disk7s1") && diskName("disk10"));
    assert(isGuestAction(MP_GUEST_RW) && !isGuestAction(NT_ACCESS));
    struct Media nt={.bus="USB",.model="USB Device",.content="Windows_NTFS",.kind="ntfs",.internal=0,
        .local=true,.leaf=true,.writable=true,.bytes=512*1024*1024,.block=512};
    assert(classify(&nt,NT_ACCESS)==NTFS && classify(&nt,MP_GUEST_RW)==UNKNOWN);
    struct Media m=nt;m.bus="PCI-Express";m.internal=1;
    assert(classify(&m,NT_ACCESS)==UNKNOWN);
    m.bus="Secure Digital";m.model="Built In SDXC Reader";m.removable=true;
    assert(classify(&m,NT_ACCESS)==NTFS);
    m.removable=false;assert(classify(&m,NT_ACCESS)==UNKNOWN);
    m=nt;m.internal=-1;assert(classify(&m,NT_ACCESS)==UNKNOWN);
    m.externalLocation=true;assert(classify(&m,NT_ACCESS)==NTFS);
    m=nt;m.mounted=true;assert(classify(&m,NT_ACCESS)==UNKNOWN && classify(&m,NT_MATCH)==NTFS);
    m=nt;m.writable=false;assert(classify(&m,NT_ACCESS)==UNKNOWN);
    m=nt;m.local=false;assert(classify(&m,NT_ACCESS)==UNKNOWN);
    m=nt;m.bus="Virtual Interface";assert(classify(&m,NT_ACCESS)==UNKNOWN);
    m=nt;m.model="Disk Image";assert(classify(&m,NT_ACCESS)==UNKNOWN);
    m=nt;m.kind="apfs";assert(classify(&m,NT_ACCESS)==UNKNOWN);
    m=nt;m.kind="";m.content="0x83";
    assert(classify(&m,NT_ACCESS)==UNKNOWN && classify(&m,MP_GUEST_RW)==LINUX_PART);
    m.writable=false;assert(classify(&m,MP_GUEST_RO)==LINUX_PART && classify(&m,MP_GUEST_RW)==UNKNOWN);
    m.content="6A898CC3-1DD2-11B2-99A6-080020736631";m.block=4096;
    assert(classify(&m,MP_GUEST_RO)==ZFS_PART);
    m.whole=true;assert(classify(&m,MP_GUEST_RO)==UNKNOWN);
    m.whole=false;m.content="EFI";assert(classify(&m,MP_GUEST_RO)==UNKNOWN);
    m=nt;m.whole=true;m.leaf=false;assert(classify(&m,NT_ACCESS)==UNKNOWN);
    puts("PASS physical media, buses, external identity, SD reader, mount state, system and virtual exclusions");
    if(argc==3 && !strcmp(argv[1],"--reject")) {
        struct Identity identity={0};
        assert(!describe(argv[2],MP_GUEST_MATCH,&identity) && !describe(argv[2],NT_MATCH,&identity));
        puts("PASS real device excluded without opening");return 0;
    }
    assert(argc==8);
    for(int i=1;i<8;++i) {
        int fd=open(argv[i],O_RDONLY|O_NOFOLLOW);
        struct stat st;
        assert(fd>=0 && !fstat(fd,&st) && S_ISREG(st.st_mode));
        enum Family family=i==1 ? NTFS : i==7 ? ZFS_PART : LINUX_PART;
        assert(signatureOK(fd,family,512,false));
        assert(!signatureOK(fd,i==1 ? LINUX_PART : NTFS,512,false));
        if(i>1)assert(signatureOK(fd,family,4096,false));
        if(i<7)assert(!signatureOK(fd,ZFS_PART,512,false));
        close(fd);
    }
    puts("PASS raw headers for NTFS, ext2, ext3, ext4, Btrfs, XFS, ZFS and wrong backend rejection");
}
