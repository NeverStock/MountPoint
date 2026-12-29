// SPDX-License-Identifier: GPL-2.0-or-later
#include "config.h"
#include "Probe.h"
#include <CommonCrypto/CommonDigest.h>
#include <errno.h>
#include <stddef.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "volume.h"
#include "device.h"
#include "logfile.h"
#include "mst.h"

// Never open a path, even if libntfs-3g tries its default Unix backend.
int ntbridge_take_fd(const char *path, int flags) { errno = EPERM; return -1; }

typedef struct {
    NTFS_BOOT_SECTOR boot;
    unsigned char restart[2 * DefaultLogPageSize];
} Identity;

typedef struct {
    int fd, failed;
    s64 length;
} Reader;

static int reader_open(struct ntfs_device *dev, int flags) {
    if (flags != O_RDONLY || NDevOpen(dev)) { errno = EPERM; return -1; }
    NDevSetReadOnly(dev);
    NDevSetOpen(dev);
    return 0;
}

static int reader_close(struct ntfs_device *dev) {
    NDevClearOpen(dev);
    return 0; // The caller owns the descriptor.
}

// ntfs_boot_sector_parse checks that it can seek to the final sector.
// Reads always use explicit offsets, leaving the caller's cursor untouched.
static s64 reader_seek(struct ntfs_device *dev, s64 offset, int whence) {
    Reader *r = dev->d_private;
    if (whence == SEEK_SET && offset >= 0 && offset < r->length) return offset;
    errno = EINVAL;
    return -1;
}

static s64 reader_pread(struct ntfs_device *dev, void *buf, s64 bytes, s64 offset) {
    Reader *r = dev->d_private;
    if (offset < 0 || bytes < 0 || bytes > 64*1024*1024 || offset > r->length - bytes) {
        r->failed = 1;
        errno = EINVAL;
        return -1;
    }
    if (!bytes) return 0;
    size_t skip = offset % 512;
    size_t span = (skip + bytes + 511) & ~(size_t)511;
    void *block;
    int error = posix_memalign(&block, 4096, span);
    if (error) { r->failed = 1; errno = error; return -1; }
    ssize_t count;
    do {
        count = pread(r->fd, block, span, offset - skip);
    } while (count < 0 && errno == EINTR);
    if (count != (ssize_t)span) {
        free(block);
        r->failed = 1;
        errno = EIO;
        return -1;
    }
    memcpy(buf, (char *)block + skip, bytes);
    free(block);
    return bytes;
}

static int deny(struct ntfs_device *dev) {
    ((Reader *)dev->d_private)->failed = 1;
    errno = EPERM;
    return -1;
}
static s64 no_read(struct ntfs_device *d, void *p, s64 n) { return deny(d); }
static s64 no_write(struct ntfs_device *d, const void *p, s64 n) { return deny(d); }
static s64 no_pwrite(struct ntfs_device *d, const void *p, s64 n, s64 pos) { return deny(d); }
static int no_ioctl(struct ntfs_device *d, unsigned long cmd, void *p) { errno = ENOTTY; return -1; }
static int reader_stat(struct ntfs_device *d, struct stat *s) { return fstat(((Reader *)d->d_private)->fd, s); }
static int reader_sync(struct ntfs_device *d) { return NDevDirty(d) ? deny(d) : 0; }

static struct ntfs_device_operations reader_ops = {
    .open = reader_open, .close = reader_close, .seek = reader_seek,
    .read = no_read, .write = no_write, .pread = reader_pread, .pwrite = no_pwrite,
    .stat = reader_stat, .sync = reader_sync, .ioctl = no_ioctl
};

static int boot_matches(struct ntfs_device *d, s64 length, NTFS_BOOT_SECTOR *boot) {
    NTFS_BOOT_SECTOR backup;
    return reader_pread(d, boot, 512, 0) == 512 &&
        reader_pread(d, &backup, 512, length - 512) == 512 &&
        !memcmp(boot, &backup, sizeof *boot) &&
        !memcmp(&boot->oem_id, "NTFS    ", 8) &&
        le16_to_cpu(boot->end_of_sector_marker) == 0xaa55 &&
        le16_to_cpu(boot->bpb.bytes_per_sector) == 512 &&
        sle64_to_cpu(boot->number_of_sectors) == (length / 512) - 1;
}

// Accept only the standard, single-client NTFS layout. The library picks
// the newest valid page, so also check the unused page before allowing replay.
static int restart_area(const RESTART_PAGE_HEADER *h, s64 size) {
    unsigned offset = le16_to_cpu(h->restart_area_offset);
    unsigned end = le16_to_cpu(h->usa_ofs) + 2 * le16_to_cpu(h->usa_count);
    if (h->chkdsk_lsn || offset % 8 || offset < end || offset + sizeof(RESTART_AREA) > 510) return 0;
    const RESTART_AREA *area = (const RESTART_AREA *)((const u8 *)h + offset);
    unsigned len = le16_to_cpu(area->restart_area_length);
    unsigned clients = le16_to_cpu(area->client_array_offset);
    s64 usable = sle64_to_cpu(area->file_size);
    if (le16_to_cpu(area->log_clients) != 1 || clients < sizeof *area || clients % 8 ||
        offset + clients > 510 || offset + len > DefaultLogPageSize ||
        clients + sizeof(LOG_CLIENT_RECORD) > len ||
        usable < (MinLogRecordPages + 2) * DefaultLogPageSize || usable > size ||
        le32_to_cpu(area->seq_number_bits) != (u32)(3 + __builtin_clzll(usable)) ||
        le16_to_cpu(area->log_record_header_length) % 8 ||
        le16_to_cpu(area->log_page_data_offset) % 8) return 0;
    if (area->client_in_use_list == LOGFILE_NO_CLIENT) return area->client_free_list == 0;
    const LOG_CLIENT_RECORD *client = (const LOG_CLIENT_RECORD *)((const u8 *)area + clients);
    return area->client_in_use_list == 0 && area->client_free_list == LOGFILE_NO_CLIENT &&
        client->prev_client == LOGFILE_NO_CLIENT && client->next_client == LOGFILE_NO_CLIENT &&
        le32_to_cpu(client->client_name_length) == 8 && !memcmp(client->client_name, "N\0T\0F\0S\0", 8);
}

// Reject a torn or mixed-version pair even if libntfs-3g can fall back to
// one valid page. In particular, a 2.0 log can indicate Windows Fast Startup.
static int restart_pair(const Identity *identity, s64 size) {
    unsigned char page[DefaultLogPageSize];
    RESTART_PAGE_HEADER *h = (RESTART_PAGE_HEADER *)page;
    for (int i = 0; i < 2; ++i) {
        memcpy(page, identity->restart + i * sizeof page, sizeof page);
        if (!ntfs_is_rstr_record(h->magic) || sle16_to_cpu(h->major_ver) != 1 ||
            sle16_to_cpu(h->minor_ver) != 1 || le32_to_cpu(h->system_page_size) != sizeof page ||
            le32_to_cpu(h->log_page_size) != sizeof page ||
            le16_to_cpu(h->usa_count) != sizeof page / 512 + 1 ||
            le16_to_cpu(h->usa_ofs) < offsetof(RESTART_PAGE_HEADER, usn) ||
            le16_to_cpu(h->usa_ofs) + 2 * le16_to_cpu(h->usa_count) > 510 ||
            ntfs_mst_post_read_fixup((NTFS_RECORD *)page, sizeof page) || !restart_area(h, size)) return 0;
    }
    return 1;
}

static int classify(ntfs_volume *volume, Identity *identity, uint64_t *sector) {
    if (!NVolReadOnly(volume) || volume->sector_size != 512 ||
        volume->major_ver != 3 || volume->minor_ver != 1 || volume->flags ||
        ntfs_volume_check_hiberfile(volume, 0)) return 2;
    ntfs_inode *inode = ntfs_inode_open(volume, FILE_LogFile);
    if (!inode) return 2;
    ntfs_attr *log = ntfs_attr_open(inode, AT_DATA, AT_UNNAMED, 0);
    int result = 2;
    if (log) {
        RESTART_PAGE_HEADER *page = NULL;
        if (ntfs_attr_pread(log, 0, sizeof identity->restart, identity->restart) == sizeof identity->restart &&
            ntfs_check_logfile(log, &page)) {
            if (!page && NVolLogFileEmpty(volume)) {
                // A completed Linux replay can leave both pages filled with 0xff.
                result = 0;
                for (size_t i = 0; i < sizeof identity->restart; ++i)
                    if (identity->restart[i] != 0xff) { result = 2; break; }
            } else if (page && restart_pair(identity, log->data_size)) {
                result = ntfs_is_logfile_clean(log, page) ? 0 : 1;
            }
        }
        // In preview mode, the guest also checks these exact two restart
        // pages in the RAM snapshot, without sending their contents back.
        if (result == 1 && sector) {
            LCN first = ntfs_attr_vcn_to_lcn(log, 0);
            uint64_t per = volume->cluster_size / 512;
            if (!per || first <= 0 || first >= volume->nr_clusters) result = 2;
            else {
                for (int i=1; i*per < sizeof identity->restart/512; ++i)
                    if (ntfs_attr_vcn_to_lcn(log, i) != first+i) result = 2;
                if (result == 1) *sector = first * per;
            }
        }
        free(page);
        ntfs_attr_close(log);
    }
    return ntfs_inode_close(inode) ? 2 : result;
}

int mp_ntfs_probe_id(int fd, uint64_t length, uint64_t *id, uint64_t *sector) {
    if (sector) *sector = 0;
    if (id) *id = 0;
    Identity identity;
    if (fd < 0 || length < 64*1024*1024 || length > INT64_MAX || length % 512) return 2;
    Reader reader = { .fd = fd, .length = (s64)length };
    struct ntfs_device *dev = ntfs_device_alloc("NTFS", 0, &reader_ops, &reader);
    if (!dev) return 2;
    ntfs_volume *volume = boot_matches(dev, reader.length, &identity.boot) ?
        ntfs_device_mount(dev, NTFS_MNT_RDONLY | NTFS_MNT_FORENSIC) : NULL;
    if (!volume) {
        ntfs_device_free(dev);
        return 2;
    }
    int result = classify(volume, &identity, sector);
    if (ntfs_umount(volume, 0) || reader.failed || result == 2) return 2;
    if (id) {
        unsigned char digest[CC_SHA256_DIGEST_LENGTH];
        if (!CC_SHA256(&identity, sizeof identity, digest)) return 2;
        memcpy(id, digest, sizeof *id);
        if (!*id) return 2;
    }
    return result;
}

int mp_ntfs_probe(int fd, uint64_t length) {
    return mp_ntfs_probe_id(fd, length, NULL, NULL);
}
