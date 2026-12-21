// SPDX-License-Identifier: GPL-2.0-or-later
// File-based FSKit accepts a pre-existing, user-owned mount point.
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <string.h>
#include <sys/stat.h>
static int prepareView(char *path,size_t length,const char *label) {
    const char *base=getenv("MP_FTK_DIR");
    struct stat st;
    if (!base || strncmp(base,"/private/tmp/MP-FSKit-",22) ||
        strchr(base+22,'/') || lstat(base,&st) || !S_ISDIR(st.st_mode) ||
        st.st_uid!=getuid() || (st.st_mode&077) || !*label || *label=='.' || strchr(label,'/'))return 72;
    int n=snprintf(path,length,"%s/%s",base,label);
    if(n<=0 || (size_t)n>=length || mkdir(path,0700))return 72;
    return 0;
}
