#define main production
#include "../FinderVolume.cpp"
#undef main
#include <cassert>
int main(int argc,char **argv){
    assert(argc==3);signal(SIGPIPE,SIG_IGN);signal(SIGCHLD,SIG_DFL);
    debugMode=true;
    root=open(argv[1],O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY);assert(root>=0);
    struct stat st={};assert(!fstat(root,&st));volume=st.st_dev;
    return runSession(argv[2],"MP-Event-QA");
}
