"""Adapt our two pinned sources in an expendable build directory. GPL-2.0-or-later."""
from pathlib import Path
import sys
nt, om = map(Path,sys.argv[1:])
def replace(path, original, replacement):
    s = path.read_text()
    assert s.count(original) == 1, (path, original)
    path.write_text(s.replace(original, replacement))
driver = nt/'src/ntfs-3g.c'
# The macOS mount is NFS over AF_UNIX. It is not Linux fuseblk.
replace(driver,'fuse_fstype fstype = FSTYPE_UNKNOWN;', 'fuse_fstype fstype = FSTYPE_FUSE;')
replace(driver,'int main(int argc, char *argv[])','int ntbridge_run(int argc, char *argv[])')
replace(driver, 'static void ntfs_close(void)\n{', 'int ntbridge_flush_error;\nstatic void ntfs_close(void)\n{')
replace(driver, 'if (ntfs_umount(ctx->vol, FALSE))\n\t\tntfs_log_perror("Failed to close volume %s", opts.device);',
        '''if (ntfs_umount(ctx->vol, FALSE)) {
        ntbridge_flush_error = 1;
        ntfs_log_perror("Failed to close volume %s", opts.device);
    }''')
replace(driver, 'ctx->vol = ntfs_mount(device, flags);', '''/* No recovery, no removal of the hibernation file, no read-only fallback. */
    if (flags & (NTFS_MNT_RECOVER | NTFS_MNT_IGNORE_HIBERFILE | NTFS_MNT_RDONLY)) {
        errno = EINVAL;
        goto err_out;
    }
    ctx->vol = ntfs_mount(device, NTFS_MNT_EXCLUSIVE);
    if (ctx->vol && NVolReadOnly(ctx->vol)) {
        errno = EROFS;
        goto err_out;
    }''')
replace(driver,'ctx->mounted = TRUE;', 'ctx->mounted = TRUE;\n\tputs("READY"); fflush(stdout);')
replace(driver, 'fuse_loop(fh);\n\t\n\terr = 0;', 'err = fuse_loop(fh) == 0 ? 0 : NTFS_VOLUME_FUSE_ERROR;')
# Keep the whole volume private to the invoking user even on a disk with a UserMapping file.
replace(driver, 'if (!ntfs_build_mapping(&ctx->security,ctx->usermap_path,','if (0 && !ntfs_build_mapping(&ctx->security,ctx->usermap_path,')
replace(nt/'libntfs-3g/volume.c', 'vol->flags = vinf->flags;', '''vol->flags = vinf->flags;
    if (!(flags & NTFS_MNT_RDONLY) && (vol->major_ver != 3 ||
        (vol->flags & (VOLUME_IS_DIRTY | VOLUME_RESIZE_LOG_FILE | VOLUME_UPGRADE_ON_MOUNT | VOLUME_CHKDSK_UNDERWAY)))) {
        ntfs_log_error("NTBRIDGE_UNSAFE_VOLUME\\n");
        errno = EOPNOTSUPP;
        goto error_exit;
    }''')
# Hand libntfs the descriptor we have already opened exclusively and verified, never reopen by path.
replace(nt/'libntfs-3g/unix_io.c', '*(int*)dev->d_private = open(dev->d_name, flags);',
        '''extern int ntbridge_take_fd(const char *, int);
    *(int*)dev->d_private = ntbridge_take_fd(dev->d_name, flags);''')
# Only private local sockets, not even a loopback TCP fallback.
replace(om/'src/fuse_lib.c','if (ch->want_tcp ? chan_listen_tcp(ch) :\n\t    (chan_listen_unix(ch) && chan_listen_tcp(ch))) {','if (ch->want_tcp || chan_listen_unix(ch)) {')
replace(om/'src/fuse_lib.c','if (!ch->is_unix || ch->want_tcp || f->mount_failed_hung)\n\t\t\tgoto fail_mount;', 'goto fail_mount;')
driver.write_text(driver.read_text().replace('ntfs_inode *dir_ni = NULL, *ni;', 'ntfs_inode *dir_ni = NULL, *ni = NULL;'))
# Apply after the local-only transport changes above. Fail closed on a stale patch.
import subprocess
subprocess.run(['/usr/bin/patch', '-p1', '-F0', '-i', str(Path(__file__).resolve().with_name("energy.patch"))], cwd=om, check=True)
subprocess.run(['/usr/bin/patch', '-p1', '-F0', '-i', str(Path(__file__).resolve().with_name("idle.patch"))], cwd=om, check=True)
