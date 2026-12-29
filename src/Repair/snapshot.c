// SPDX-License-Identifier: GPL-2.0-or-later
// This program runs only in the disposable Linux guest. The origin is the
// read-only virtio device. /dev/loop0 points at a sparse file in guest RAM.
#include <fcntl.h>
#include <linux/dm-ioctl.h>
#include <linux/fs.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static struct {
    struct dm_ioctl header;
    struct dm_target_spec target;
    char params[1024];
} msg;

static void reset(void) {
    memset(&msg, 0, sizeof(msg));
    msg.header.version[0] = DM_VERSION_MAJOR;
    msg.header.version[1] = DM_VERSION_MINOR;
    msg.header.version[2] = DM_VERSION_PATCHLEVEL;
    msg.header.data_size = sizeof(msg);
    msg.header.data_start = sizeof(msg.header);
    strcpy(msg.header.name, "preview");
}

static void command(int fd, unsigned long op) {
    if (ioctl(fd, op, &msg) < 0) {
        perror("snapshot");
        exit(1);
    }
}

static uint64_t size_in_sectors(const char *path, int readonly) {
    uint64_t size = 0;
    int ro = -1;
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0 || ioctl(fd, BLKROGET, &ro) || ro != readonly ||
        ioctl(fd, BLKGETSIZE64, &size) || !size || size % 512 || close(fd))
        exit(1);
    return size / 512;
}

int main(int argc, char **argv) {
    int verify = argc==3 && !strcmp(argv[1],"verify");
    if (argc != 2 && !verify) return 1;
    int fd = open("/dev/mapper/control", O_RDWR | O_CLOEXEC);
    if (fd < 0) return 1;
    uint64_t sectors = size_in_sectors("/dev/vda", 1);
    uint64_t capacity = size_in_sectors("/dev/loop0", 0);
    if (!strcmp(argv[1], "create")) {
        reset();
        command(fd, DM_DEV_CREATE);
        reset();
        msg.header.target_count = 1;
        msg.target.length = sectors;
        strcpy(msg.target.target_type, "snapshot");
        // Private metadata on the RAM loop device permits checking exact
        // capacity usage. Never create a merge target or writable origin.
        strcpy(msg.params, "/dev/vda /dev/loop0 P 8");
        msg.target.next = (sizeof(msg.target) + strlen(msg.params) + 8) & ~7u;
        command(fd, DM_TABLE_LOAD);
        reset();
        command(fd, DM_DEV_SUSPEND); // Resume the new mapping.
    } else if (!verify && strcmp(argv[1], "check")) return 1;
    reset();
    command(fd, DM_TABLE_STATUS);
    if (!(msg.header.flags & DM_ACTIVE_PRESENT_FLAG) ||
        (msg.header.flags & (DM_BUFFER_FULL_FLAG | DM_SUSPEND_FLAG)) ||
        msg.header.data_start != sizeof(msg.header) || msg.header.target_count != 1 ||
        msg.target.status || msg.target.sector_start || msg.target.length != sectors ||
        strcmp(msg.target.target_type, "snapshot") ||
        size_in_sectors("/dev/dm-0", 0) != sectors) return 1;
    unsigned long long used, total, metadata;
    if (sscanf(msg.params, "%llu/%llu %llu", &used, &total, &metadata) != 3 ||
        total != capacity || used >= total || used < metadata) return 1;
    if (verify) {
        // This pinned ntfs3 driver resets the restart pages after replay.
        // A no-op mount or unrelated pre-existing blank page must not pass.
        char *end=NULL;
        uint64_t pos=strtoull(argv[2], &end, 10);
        if (!pos || *end || sectors<16 || pos>sectors-16 || pos>INT64_MAX/512) return 1;
        unsigned char pages[8192];
        int origin=open("/dev/vda",O_RDONLY|O_CLOEXEC);
        int copy=open("/dev/dm-0",O_RDONLY|O_CLOEXEC);
        if (origin<0 || copy<0 ||
            pread(origin,pages,sizeof pages,pos*512)!=sizeof pages ||
            memcmp(pages,"RSTR",4) || memcmp(pages+4096,"RSTR",4) ||
            pread(copy,pages,sizeof pages,pos*512)!=sizeof pages) return 1;
        for (size_t i=0;i<sizeof pages;i++) if (pages[i]!=0xff) return 1;
    }
    return 0;
}
