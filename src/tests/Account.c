// SPDX-License-Identifier: GPL-2.0-or-later
#include <assert.h>
#include <stdint.h>
#include "../Account.h"
int main(int argc,char **argv) {
    assert(argc==2 && getuid()>=501);
    const char *path=argv[1];
    uid_t u=getuid();
    assert(currentAccount(path,u,u));
    assert(!currentAccount(path,0,u));
    assert(!currentAccount(path,u,0));
    assert(!currentAccount(path,u,u+1));
    assert(!chmod(path,0644) && !currentAccount(path,u,u));
    assert(!chmod(path,0600) && currentAccount(path,u,u));
    char extra[PATH_MAX];
    snprintf(extra,sizeof(extra),"%s.extra",path);
    assert(!link(path,extra) && !currentAccount(path,u,u) && !unlink(extra));
    assert(!symlink(path,extra) && !currentAccount(extra,u,u) && !unlink(extra));
    int fd=open(path,O_WRONLY);
    assert(fd>=0 && pwrite(fd,"!",1,7)==1 && !close(fd));
    assert(!currentAccount(path,u,u));
    puts("PASS target UID and UUID, changed account, modes, hard links and symlinks");
}
