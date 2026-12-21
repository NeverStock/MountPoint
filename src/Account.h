// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <membership.h>
#include <pwd.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <uuid/uuid.h>

// The installer stores the console UID and directory-service UUID on the
// destination. No preference file, client request or environment can select it.
static bool accountMatches(int fd, uid_t owner, uid_t uid) {
    struct stat s;
    char record[64], expected[64];
    uuid_t uuid;
    uuid_string_t id;
    struct passwd *pw;
    if(uid<501 || uid>=INT32_MAX || fstat(fd,&s) || !S_ISREG(s.st_mode) ||
       s.st_uid!=owner || (s.st_mode&07777)!=0600 || s.st_nlink!=1 ||
       s.st_size<1 || s.st_size>=(off_t)sizeof(record) ||
       !(pw=getpwuid(uid)) || pw->pw_uid!=uid || mbr_uid_to_uuid(uid,uuid) ||
       pread(fd,record,sizeof(record),0)!=s.st_size) return false;
    uuid_unparse_upper(uuid,id);
    int n=snprintf(expected,sizeof(expected),"%u %s\n",uid,id);
    return n==s.st_size && !memcmp(record,expected,n);
}
static bool currentAccount(const char *path, uid_t owner, uid_t uid) {
    int fd=open(path,O_RDONLY|O_NONBLOCK|O_NOFOLLOW_ANY|O_CLOEXEC);
    if(fd<0)return false;
    bool valid=accountMatches(fd,owner,uid);
    close(fd);
    return valid;
}
