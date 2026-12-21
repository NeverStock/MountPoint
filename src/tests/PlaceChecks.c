// Compile against an isolated copy of Places.h with MP_PARENT set to a scratch directory.
#include "Places.h"
#include <assert.h>
#include <stdio.h>
#include <sys/wait.h>
#include <sys/time.h>
int main(int argc,char **argv){
    umask(077);
    assert(getuid()>=501 && geteuid()==getuid() && strncmp(MP_PARENT,"/private/tmp/MP-Dynamic-",24)==0);
    if(argc==2){
        assert(placeForEngine(getuid(),(pid_t)atoi(argv[1])));
        puts("OK");fflush(stdout);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,120*NSEC_PER_SEC),dispatch_get_main_queue(),^{exit(4);});
        dispatch_main();
    }
    struct Place s,t;struct stat st;
    assert(makePlace(getuid(),&s));
    assert(!makePlace(getuid(),&t));
    assert(!lstat(MP_SITE,&st)&&st.st_uid==getuid()&&st.st_mode==040700);
    retirePlace(s);
    assert(lstat(MP_SITE,&st)<0 && errno==ENOENT);puts("PASS exclusive creation and retirement");
    assert(!mkdir(MP_SITE,0700));assert(!makePlace(getuid(),&s));assert(!rmdir(MP_SITE));
    assert(!symlink(MP_PARENT,MP_SITE));assert(!makePlace(getuid(),&s));assert(!unlink(MP_SITE));
    assert(!chmod(MP_PARENT,0777));assert(!makePlace(getuid(),&s));assert(!chmod(MP_PARENT,0700));
    puts("PASS foreign path, unsafe parent and symlink refused");
    assert(makePlace(getuid(),&s));
    int f=open(MP_SITE "/keep",O_WRONLY|O_CREAT|O_EXCL,0600);assert(f>=0);close(f);
    retirePlace(s);
    assert(!unlink(MP_SITE "/keep"));assert(!rmdir(MP_SITE));
    puts("PASS existing data preserved");
    assert(makePlace(getuid(),&s));assert(!rename(MP_SITE,MP_PARENT "/saved"));
    assert(!mkdir(MP_SITE,0700));retirePlace(s);
    assert(!rmdir(MP_SITE));assert(!rmdir(MP_PARENT "/saved"));
    assert(makePlace(getuid(),&s));assert(!rmdir(MP_SITE));retirePlace(s);
    puts("PASS replacement inode and already deleted directory");
    assert(!placeForEngine(getuid(),0));
    pid_t child=fork();assert(child>=0);
    if(!child){pause();_exit(0);}
    assert(placeForEngine(getuid(),child));
    assert(!kill(child,SIGKILL));waitpid(child,NULL,0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        struct stat sb;assert(lstat(MP_SITE,&sb)<0 && errno==ENOENT);
        puts("PASS event cleanup on sudden engine exit");exit(0);
    });
    dispatch_main();
}
