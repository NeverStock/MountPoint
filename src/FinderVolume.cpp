// SPDX-License-Identifier: GPL-2.0-or-later
// NTFS view for FUSE-T's FSKit client. No helper running behind this process.
// One authenticated local connection per fresh FSKit session. No network port.
#include "Store.hpp"
#include "vendor/yyjson.h"
#include <sys/event.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <sys/uio.h>
#include <arpa/inet.h>
#include <spawn.h>
#include <signal.h>
#include <pwd.h>
#include <libproc.h>
#include <memory>
#include <map>
#include <unordered_map>
#include <unordered_set>
#include <string>
#include <vector>
#include <algorithm>
#include <stdexcept>
#include <string_view>
using std::string;
using std::string_view;
using Id=uint64_t;
using J=yyjson_val;
using Obj=yyjson_mut_val;
static bool debugMode;
static constexpr size_t MaxIO=8*1024*1024, MaxHeader=64*1024;
static int failure(int e) {
    if(e==EIO||e==ENXIO||e==ENOSPC||e==ESTALE) failed=1;
    return e;
}
struct Reply {
    yyjson_mut_doc *doc=yyjson_mut_doc_new(nullptr);
    Obj *obj=yyjson_mut_obj(doc);
    const void *data=nullptr;
    size_t size=0;
    Reply(){yyjson_mut_doc_set_root(doc,obj);}
    ~Reply(){yyjson_mut_doc_free(doc);}
    void num(const char *k,uint64_t v){yyjson_mut_obj_add_uint(doc,obj,k,v);}
    void str(const char *k,const string &v){yyjson_mut_obj_add_strncpy(doc,obj,k,v.data(),v.size());}
    void boolean(const char *k,bool v){yyjson_mut_obj_add_bool(doc,obj,k,v);}
    Obj *dict(const char *key){return yyjson_mut_obj_add_obj(doc,obj,key);}
};
static Id num(J *q,const char *key,Id fallback=0) {
    auto v=yyjson_obj_get(q,key);
    if(!v)return fallback;
    if(!yyjson_is_uint(v))throw EINVAL;
    return yyjson_get_uint(v);
}
static string field(J *q,const char *key) {
    auto v=yyjson_obj_get(q,key);
    if(!yyjson_is_str(v)||yyjson_get_len(v)!=strlen(yyjson_get_str(v)))throw EINVAL;
    return yyjson_get_str(v);
}
static string leaf(J *q,const char *k="name"){
    string s=field(q,k);
    if(s.empty()||s=="."||s==".."||s.find('/')!=s.npos) throw EINVAL;
    if(s.size()>NAME_MAX) throw ENAMETOOLONG;
    return s;
}
struct Node {
    Id id,parent;
    string name;
    ino_t ino;
    bool dir,removed=false;
    int fd=-1;
    bool dirty=false,readOnly=false;
    Node(Id i,Id p,string n,ino_t file,bool d):id(i),parent(p),name(std::move(n)),ino(file),dir(d){}
    Node(const Node&)=delete;
    int flush(){
        if(!dirty||fd<0)return 0;
        if(fsync(fd)){failed=1;return errno;}
        dirty=false;return 0;
    }
    int finish(){
        int err=flush();
        if(fd>=0&&close(fd)){if(!err)err=errno;failed=1;}
        fd=-1;return err;
    }
    ~Node(){finish();}
};
struct Cursor {
    Id node,position=0;
    DIR *dir;
    explicit Cursor(Id n,DIR *d):node(n),dir(d){}
    ~Cursor(){closedir(dir);}
    Cursor(const Cursor&)=delete;
};
class Files {
    using Key=std::pair<Id,string>;
    std::map<Key,Id> byName;
    std::unordered_map<Id,Node> nodes;
    std::unordered_map<Id,Cursor> cursors;
    std::unordered_set<Id> active;
    Id counter=1,handle=0;
    std::vector<char> buffer;
    // Only coalesce successive free-space queries inside an I/O burst.
    // This is a passive expiry, with no timer or work during idle.
    struct statvfs space={};
    uint64_t spaceTime=0,bytesWritten=0;
    Node& node(Id n){
        auto it=nodes.find(n);
        if(it==nodes.end())throw ENOENT;
        return it->second;
    }
    string path(Node &n) {
        if(n.id==1)return "/";
        string s;
        for(Node *p=&n;p->id!=1;p=&node(p->parent)){
            if(p->removed)throw ESTALE;
            s.insert(0,p->name);s.insert(0,1,'/');
            if(s.size()>=PATH_MAX)throw ENAMETOOLONG;
        }
        return s;
    }
    string child(Id p,const string &name){
        auto &d=node(p);if(!d.dir)throw ENOTDIR;
        string base=path(d);
        if(p!=1)base+='/';
        if(base.size()+name.size()>=PATH_MAX)throw ENAMETOOLONG;
        return base+name;
    }
    void forget(const Key& key){
        auto it=byName.find(key);if(it==byName.end())return;
        Id nid=it->second;byName.erase(it);
        Node &n=node(nid);n.removed=true;
        if(n.fd<0)nodes.erase(nid);
    }
    Node& identify(Id p,const string &name,const struct stat& st){
        Key k{p,name};
        auto it=byName.find(k);
        if(it!=byName.end()){
            Node &n=node(it->second);
            if(n.ino==st.st_ino && n.dir==bool(S_ISDIR(st.st_mode)))return n;
            forget(k);
        }
        if(nodes.size()>=262144)throw ENFILE;
        Id id=++counter;
        auto &n=nodes.try_emplace(id,id,p,name,st.st_ino,S_ISDIR(st.st_mode)).first->second;
        byName.emplace(k,id);
        return n;
    }
    int status(Node &n,struct stat &st){
        if(n.fd>=0){
            if(fstat(n.fd,&st))return errno;
            if(n.ino!=st.st_ino)return ESTALE;
            return -sanitize(&st);
        }
        int e=-getattr_(path(n).c_str(),&st);
        if(e)return e;
        return st.st_ino==n.ino ? 0:ESTALE;
    }
    void attrs(Reply &r,Obj *a,const Node& n,const struct stat &st){
        auto add=[&](const char *k,int64_t x){yyjson_mut_obj_add_int(r.doc,a,k,x);};
        yyjson_mut_obj_add_strncpy(r.doc,a,"name",n.name.c_str(),n.name.size());
        yyjson_mut_obj_add_str(r.doc,a,"type",n.dir?"directory":"file");
        add("node_id",n.id);add("parent_id",n.parent);add("mode",st.st_mode&0777);
        add("link_count",st.st_nlink);add("uid",getuid());add("gid",getgid());
        add("size",n.dir?0:st.st_size);add("alloc_size",st.st_blocks*512);
        add("modify_time_sec",st.st_mtimespec.tv_sec);add("modify_time_nsec",st.st_mtimespec.tv_nsec);
        add("change_time_sec",st.st_ctimespec.tv_sec);add("change_time_nsec",st.st_ctimespec.tv_nsec);
        add("access_time_sec",st.st_atimespec.tv_sec);add("access_time_nsec",st.st_atimespec.tv_nsec);
        add("birth_time_sec",st.st_birthtimespec.tv_sec);add("birth_time_nsec",st.st_birthtimespec.tv_nsec);
    }
    // FSKit uses open_modes for cumulative access. Keep one descriptor per
    // live item. A final close flushes only when a write actually occurred.
    int acquire(Node &n,bool writable){
        if(n.dir)return EISDIR;
        if(n.fd>=0 && (!n.readOnly||!writable))return 0;
        string s=path(n);
        if(iconPath(s.c_str()))return writable?EACCES:0;
        int fd=open_(s.c_str(),writable?O_RDWR:O_RDONLY,0);
        if(fd<0)return -fd;
        struct stat st;
        if(fstat(fd,&st)||st.st_ino!=n.ino){close(fd);return ESTALE;}
        if(n.fd>=0 && n.finish()){close(fd);return EIO;}
        n.fd=fd;n.readOnly=!writable;active.insert(n.id);return 0;
    }
    int release(Node &n){
        int e=n.finish();active.erase(n.id);
        if(n.removed)nodes.erase(n.id);
        return e;
    }
    int directory(Node &n,Id &h){
        if(!n.dir)return ENOTDIR;
        int fd=open_(path(n).c_str(),O_RDONLY|O_DIRECTORY,1);
        if(fd<0)return -fd;
        DIR *d=fdopendir(fd);
        if(!d){int e=errno;close(fd);return e;}
        h=++handle;cursors.try_emplace(h,n.id,d);return 0;
    }
    int listing(J *q,Reply &r){
        Id h=num(q,"handle_id"),parent=num(q,"parent_id"),cookie=num(q,"cookie");
        auto it=cursors.find(h);
        if(it==cursors.end()||parent!=it->second.node)return EBADF;
        auto &cur=it->second;
        if(!cookie||cookie<cur.position){rewinddir(cur.dir);cur.position=0;}
        Obj *list=yyjson_mut_obj_add_arr(r.doc,r.obj,"dir_items");
        Id limit=std::clamp<Id>(num(q,"max_entries",128),1,256);
        Id emitted=0;
        while(emitted<limit){
            errno=0;dirent *d=readdir(cur.dir);
            if(!d){if(errno)return errno;break;}
            if(!strcmp(d->d_name,".")||!strcmp(d->d_name,".."))continue;
            if(++cur.position<=cookie)continue;
            struct stat st={};
            if(fstatat(dirfd(cur.dir),d->d_name,&st,AT_SYMLINK_NOFOLLOW)){
                if(errno==ENOENT)continue;
                return errno;
            }
            if(sanitize(&st))continue;
            string name=d->d_name;
            if(parent==1&&iconFD>=0&&name==".VolumeIcon.icns")continue;
            Node &n=identify(parent,name,st);
            Obj *a=yyjson_mut_obj(r.doc);attrs(r,a,n,st);
            // FSKit can fill its output buffer *before* the end of this
            // batch. Each item must carry the precise resume position.
            yyjson_mut_obj_add_uint(r.doc,a,"next_cookie",cur.position);
            yyjson_mut_arr_append(list,a);emitted++;
        }
        return 0;
    }
public:
    explicit Files(const struct stat &st){nodes.try_emplace(1,1,1,"/",st.st_ino,true);}
    int synchronize(){
        int e=0;
        for(Id id:active)if(node(id).flush())e=EIO;
        return e;
    }
    int perform(J *q,Reply &r,const char *payload,size_t bytes);
};
int Files::perform(J *q,Reply &r,const char *payload,size_t bytes){
    const string method=field(q,"method");
    const Id id=num(q,"node_id"),p=num(q,"parent_id");
    if(debugMode)fprintf(stderr,"recv %s n=%llu p=%llu h=%llu len=%zu\n",method.c_str(),id,p,num(q,"handle_id"),bytes);
    if(method=="ping")return 0;
    if(method=="synchronize")return synchronize();
    if(method=="statfs"){
        const auto now=clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
        if(!spaceTime||now-spaceTime>100000000||bytesWritten>=8388608){
            if(fstatvfs(root,&space))return errno;
            spaceTime=now;bytesWritten=0;
        }
        const auto &st=space;
        r.num("block_size",st.f_frsize?st.f_frsize:st.f_bsize);
        r.num("io_size",131072);r.num("blocks",st.f_blocks);
        r.num("free_blocks",st.f_bfree);r.num("available_blocks",st.f_bavail);
        r.num("files",st.f_files);r.num("free_files",st.f_ffree);return 0;
    }
    if(method=="enumerate_directory")return listing(q,r);
    if(method=="open_directory"){
        Id h;int e=directory(node(id),h);if(!e)r.num("handle_id",h);return e;
    }
    if(method=="close_directory"){
        cursors.erase(num(q,"handle_id"));return 0;
    }
    if(method=="lookup"||method=="create_directory"||method=="create_file"){
        string name=leaf(q),s=child(p,name);
        struct stat st={};
        if(method!="lookup"){
            if(iconPath(s.c_str()))return EACCES;
            if(nodes.size()>=262144)return ENFILE;
            if(method=="create_directory"){
                int e=-mkdir_(s.c_str(),0700);if(e)return e;
            }else{
                int fd=open_(s.c_str(),O_CREAT|O_EXCL|O_RDWR,0);
                if(fd<0)return -fd;
                if(close(fd)){failed=1;return errno;}
            }
        }
        int e=-getattr_(s.c_str(),&st);if(e)return e;
        Node &n=identify(p,name,st);
        attrs(r,r.dict(method=="lookup"?"lookup_item":"item_attrs"),n,st);return 0;
    }
    if(method=="remove_file"||method=="remove_directory"){
        string name=leaf(q),s=child(p,name);
        if(iconPath(s.c_str()))return EACCES;
        int e=method=="remove_directory"?-rmdir_(s.c_str()):-unlink_(s.c_str());
        if(!e){forget({p,name});}return e;
    }
    if(method=="rename"){
        Id np=num(q,"new_parent_id");
        string name=leaf(q),to=leaf(q,"new_name");
        string a=child(p,name),b=child(np,to);
        if(iconPath(a.c_str())||iconPath(b.c_str()))return EACCES;
        Id flags=num(q,"rename_flags");
        if(flags&~Id(RENAME_EXCL))return ENOTSUP;
        struct stat st={};
        int e=-getattr_(a.c_str(),&st);if(e)return e;
        Node &n=identify(p,name,st);
        if(a!=b){
            e=-renamex_(a.c_str(),b.c_str(),(unsigned)flags);if(e)return e;
            forget({np,to});byName.erase({p,name});
            n.parent=np;n.name=to;byName[{np,to}]=n.id;
        }
        attrs(r,r.dict("lookup_item"),n,st);attrs(r,r.dict("item_attrs"),n,st);return 0;
    }
    if(method=="create_symlink"||method=="readlink"||method=="remove_xattr"||method=="set_xattr")return ENOTSUP;
    Node &n=node(method=="get_root_attributes"?1:id);
    if(method=="get_attributes"||method=="get_root_attributes"||method=="set_attributes"){
        struct stat st={};int e=status(n,st);if(e)return e;
        if(method=="set_attributes"){
            string s=path(n);
            if(iconPath(s.c_str()))return EACCES;
            if(num(q,"set_uid",getuid())!=getuid()||num(q,"set_gid",getgid())!=getgid())return EPERM;
            if(yyjson_obj_get(q,"set_size")){
                Id count=num(q,"set_size");if(count>INT64_MAX)return EFBIG;
                bool temporary=n.fd<0;if((e=acquire(n,true)))return e;
                if(ftruncate(n.fd,(off_t)count))e=failure(errno);else n.dirty=true;
                if(temporary&&release(n)&&!e)e=EIO;
                if(e)return e;
            }
            timespec ts[2]={st.st_atimespec,st.st_mtimespec};
            auto setTime=[&](const char *key,const char *ns,timespec &t){
                J *v=yyjson_obj_get(q,key);if(!v)return false;
                if(!yyjson_is_int(v))throw EINVAL;
                Id nanos=num(q,ns);if(nanos>=1000000000)throw EINVAL;
                t.tv_sec=yyjson_get_sint(v);t.tv_nsec=(long)nanos;return true;
            };
            bool a=setTime("set_access_time_sec","set_access_time_nsec",ts[0]);
            bool m=setTime("set_modify_time_sec","set_modify_time_nsec",ts[1]);
            if((a||m) && (e=-parentTimes(s.c_str(),ts)))return e;
            timespec birth={};
            if(setTime("set_birth_time_sec","set_birth_time_nsec",birth) && (e=-setbirth(s.c_str(),&birth)))return e;
            if((e=status(n,st)))return e;
        }
        attrs(r,r.dict(method=="get_root_attributes"?"root_attrs":"item_attrs"),n,st);return 0;
    }
    if(method=="list_xattrs"){
        auto arr=yyjson_mut_obj_add_arr(r.doc,r.obj,"xattr_names");
        if(iconFD>=0&&n.id==1)yyjson_mut_arr_add_str(r.doc,arr,FINDER_INFO);
        return 0;
    }
    if(method=="get_xattr"){
        if(n.id!=1||field(q,"xattr_name")!=FINDER_INFO||iconFD<0)return ENOATTR;
        buffer.resize(32);int len=finderAttr("/",FINDER_INFO,buffer.data(),buffer.size(),0);
        if(len<0)return -len;
        r.data=buffer.data();r.size=len;return 0;
    }
    if(method=="open"){
        Id mode=num(q,"open_modes",1);
        r.num("handle_id",id);return acquire(n,(mode&2)!=0);
    }
    if(method=="close"){
        if(num(q,"keeping_modes"))return n.flush();
        return release(n);
    }
    if(method!="read"&&method!="write")return ENOTSUP;
    bool write=method=="write";
    Id offset=num(q,"offset"),length=num(q,"length",bytes);
    if(length>MaxIO||offset>INT64_MAX-length||(write&&length!=bytes))return EINVAL;
    bool temporary=n.fd<0;
    int e=acquire(n,write);if(e)return e;
    if(write){
        size_t done=0;
        while(done<length){
            auto w=pwrite(n.fd,payload+done,length-done,offset+done);
            if(w<0&&errno==EINTR)continue;
            if(w<=0){failed=1;e=w<0?errno:EIO;break;}
            done+=w;bytesWritten+=w;n.dirty=true;
        }
        if(!e)r.num("write_size",done);
    }else{
        buffer.resize(length);
        ssize_t got;
        do{got=pread(n.fd<0?iconFD:n.fd,buffer.data(),length,offset);}while(got<0&&errno==EINTR);
        if(got<0)e=failure(errno);
        else {r.data=buffer.data();r.size=got;}
    }
    if(temporary&&release(n)&&!e)e=EIO;
    return e;
}

// Frames consist of two network-order lengths, a JSON object, and raw bytes.
// All paths and handles are local. ID values never cross over as native fds.
static bool receiveAll(int fd,void *b,size_t n){
    char *p=(char*)b;
    while(n){
        ssize_t a=recv(fd,p,n,0);
        if(a<0&&errno==EINTR)continue;
        if(a<=0)return false;
        n-=a;p+=a;
    }
    return true;
}
static bool sendReply(int fd,Reply &r){
    size_t len=0;
    char *header=yyjson_mut_write(r.doc,0,&len);
    if(!header||len>MaxIO){free(header);return false;}
    uint32_t sizes[2]={htonl(uint32_t(len)),htonl(uint32_t(r.size))};
    iovec v[3]={{sizes,8},{header,len},{(void*)r.data,r.size}};
    int i=0,limit=r.size?3:2;
    while(i<limit){
        ssize_t n=writev(fd,v+i,limit-i);
        if(n<0&&errno==EINTR)continue;
        if(n<=0)break;
        while(i<limit&&size_t(n)>=v[i].iov_len){n-=v[i].iov_len;++i;}
        if(n>0&&i<limit){
            v[i].iov_base=(char*)v[i].iov_base+n;v[i].iov_len-=n;
        }
    }
    free(header);return i==limit;
}
static string randomHex(unsigned bytes){
    string result;
    for(unsigned i=0;i<bytes;++i){
        unsigned v=arc4random_uniform(256);
        result+="0123456789abcdef"[v/16];result+="0123456789abcdef"[v%16];
    }
    return result;
}
static int addEvent(int k,uintptr_t id,int16_t filter,uint32_t mask=0){
    struct kevent ev;
    EV_SET(&ev,id,filter,EV_ADD|EV_ENABLE|((filter==EVFILT_FS)?EV_CLEAR:0),mask,0,nullptr);
    return kevent(k,&ev,1,nullptr,0,nullptr);
}
struct Endpoint {
    string session,folder,descriptor,sock,secret,peerPath;
    int listener=-1,client=-1,queue=-1;
    bool authenticated=false,created=false,bound=false,wrote=false;
    std::vector<char> packet;
    ~Endpoint(){
        if(queue>=0)close(queue);
        if(client>=0)close(client);
        if(listener>=0)close(listener);
        if(bound)unlink(sock.c_str());
        if(wrote)unlink(descriptor.c_str());
        if(created)rmdir(folder.c_str());
    }
    bool prepare(const char *label){
        auto pw=getpwuid(getuid());if(!pw||!pw->pw_dir)return false;
        if(label){
            const char* module=getenv("MP_FSKIT_EXTENSION");
            const string suffix="/fuse-t.app/Contents/Extensions/FskitSrvModule.appex";
            if(!module || ("/Applications"+suffix!=module &&
               string(pw->pw_dir)+"/Applications/MountPoint Lab"+suffix!=module))return false;
            peerPath=string(module)+"/Contents/MacOS/FskitSrvModule";
        }
        string base=string(pw->pw_dir)+"/Library/Group Containers/6DY7Z4SVDZ.org.fuset.fskit-srv/s";
        if(mkdir(base.c_str(),0700)&&errno!=EEXIST)return false;
        struct stat st={};
        if(lstat(base.c_str(),&st)||st.st_uid!=getuid()||!S_ISDIR(st.st_mode)||(st.st_mode&077))return false;
        // Only request the specific FUSE-T socket directory. A denial stops
        // before unmounting the native volume. No fallback to another group.
        int directory=open(base.c_str(),O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY|O_CLOEXEC);
        if(directory<0)return false;
        close(directory);
        sock=base+"/"+randomHex(5)+".sock";
        sockaddr_un addr={};
        addr.sun_family=AF_UNIX;addr.sun_len=sizeof(addr);
        if(strlcpy(addr.sun_path,sock.c_str(),sizeof(addr.sun_path))>=sizeof(addr.sun_path))return false;
        queue=kqueue();listener=socket(AF_UNIX,SOCK_STREAM,0);
        if(queue<0||listener<0||bind(listener,(sockaddr*)&addr,sizeof(addr)))return false;
        bound=true;
        if(!label)return true;
        if(listen(listener,3)||addEvent(queue,listener,EVFILT_READ))return false;
        session="fuset-session-"+std::to_string((uint64_t(arc4random())<<16)|arc4random_uniform(65536));
        secret=randomHex(32);
        folder="/private/tmp/"+session;
        descriptor=folder+"/session.json";
        if(mkdir(folder.c_str(),0700))return false;
        created=true;
        int f=open(descriptor.c_str(),O_CREAT|O_WRONLY|O_EXCL|O_CLOEXEC|O_NOFOLLOW_ANY,0600);
        if(f<0)return false;
        wrote=true;
        Reply r;
        r.str("session_id",session);r.str("socket_path",sock);r.str("auth_token",secret);
        r.str("volume_name",label);r.boolean("readonly",false);r.boolean("namedattr",false);
        size_t len=0;char *j=yyjson_mut_write(r.doc,0,&len);
        bool ok=j&&write(f,j,len)==(ssize_t)len;
        free(j);return !close(f)&&ok;
    }
    bool newClient(){
        int c=accept(listener,nullptr,nullptr);
        if(c<0)return false;
        uid_t uid;gid_t gid;
        pid_t pid=0;socklen_t len=sizeof(pid);char path[PROC_PIDPATHINFO_MAXSIZE];
        if(client>=0||getpeereid(c,&uid,&gid)||uid!=getuid()||
           getsockopt(c,SOL_LOCAL,LOCAL_PEERPID,&pid,&len)||len!=sizeof(pid)||pid<=0||
           proc_pidpath(pid,path,sizeof path)<=0||peerPath!=path){close(c);return true;}
        timeval tv={10,0};
        if(setsockopt(c,SOL_SOCKET,SO_RCVTIMEO,&tv,sizeof tv)||
           setsockopt(c,SOL_SOCKET,SO_SNDTIMEO,&tv,sizeof tv)||addEvent(queue,c,EVFILT_READ)){
            close(c);return false;
        }
        client=c;return true;
    }
    bool respond(Files &files){
        uint32_t sz[2];if(!receiveAll(client,sz,8))return false;
        size_t head=ntohl(sz[0]),bytes=ntohl(sz[1]);
        if(!head||head>MaxHeader||bytes>MaxIO||(!authenticated&&bytes))return false;
        packet.resize(head+bytes);
        if(!receiveAll(client,packet.data(),packet.size()))return false;
        std::unique_ptr<yyjson_doc,decltype(&yyjson_doc_free)> doc(yyjson_read(packet.data(),head,0),yyjson_doc_free);
        if(!doc)return false;
        J *q=yyjson_doc_get_root(doc.get());
        if(!yyjson_is_obj(q)||!yyjson_is_uint(yyjson_obj_get(q,"request_id")))return false;
        Reply r;r.num("request_id",num(q,"request_id"));r.str("session_id",session);
        int e=0;
        try{
            if(!authenticated){
                if(field(q,"method")!="handshake")return false;
                string key=field(q,"auth_token");
                if(key.size()!=secret.size()||timingsafe_bcmp(key.data(),secret.data(),key.size()))return false;
                authenticated=true;
            }else {
#ifdef MP_TRACE
                uint64_t start=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
#endif
                e=files.perform(q,r,packet.data()+head,bytes);
#ifdef MP_TRACE
                auto end=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
                static uint64_t last=0;
                fprintf(stderr,"time %s %llu %llu %d %d\n",field(q,"method").c_str(),(end-start)/1000,(start-last)/1000,e,yyjson_obj_get(q,"name")?int(field(q,"name").substr(0,2)=="._"):0);last=end;
#endif
            }
        }catch(int err){e=err;}
        if(e){
            if(debugMode&&e!=ENOENT)fprintf(stderr,"RPC errno %d\n",e);
            r.num("errno",e);r.str("error",strerror(e));r.size=0;
        }
        // The client expects an explicit zero for replies without a live handle.
        if(!yyjson_mut_obj_get(r.obj,"handle_id"))r.num("handle_id",0);
        r.boolean("ok",e==0);
        return sendReply(client,r);
    }
};
static int mountState(const char *path,const string& source,fsid_t *identity){
    struct statfs *list=nullptr;
    int n=getmntinfo_r_np(&list,MNT_NOWAIT);
    if(n<=0||!list)return -1;
    int result=0;
    for(int i=0;i<n;++i){
        auto &v=list[i];
        if(strcmp(path,v.f_mntonname))continue;
        result=-1;
        if(v.f_owner==getuid()&&!strcmp(v.f_fstypename,"fuse-t")&&
           (v.f_flags_ext&MNT_EXT_FSKIT)&&source==v.f_mntfromname){
            if(!identity->val[0]&&!identity->val[1])*identity=v.f_fsid;
            if(!memcmp(identity,&v.f_fsid,sizeof(fsid_t)))result=1;
        }
        break;
    }
    free(list);return result;
}
extern char **environ;
static int runSession(const char *mp,const char *name){
    struct stat s={};if(getattr_("/",&s))return 71;
    Files files(s);
    Endpoint ep;
    if(!ep.prepare(name)){perror("FSKit listener");return 73;}
    const string source="file://"+ep.descriptor;
    fsid_t fsid={};
    // A new filesystem event is only a hint. Pin the complete mount identity.
    // The RPC stream also closes automatically on FSKit deactivation.
    const bool events=addEvent(ep.queue,0,EVFILT_FS,VQ_UNMOUNT)==0;
    if(debugMode)fprintf(stderr,"EVFILT_FS=%d\n",events);
    if(addEvent(ep.queue,SIGCHLD,EVFILT_SIGNAL))return 73;
    char *args[]={(char*)"/sbin/mount",(char*)"-t",(char*)"fuset",(char*)ep.descriptor.c_str(),(char*)mp,nullptr};
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_setflags(&attr,POSIX_SPAWN_CLOEXEC_DEFAULT);
    pid_t child;
    int rc=posix_spawn(&child,args[0],nullptr,&attr,args,environ);
    posix_spawnattr_destroy(&attr);
    if(rc)return 73;
    bool mounted=false,exited=false,clean=false,broken=false;
    timespec setup={20,0};
    for(;;){
        struct kevent ev={};
        int k=kevent(ep.queue,nullptr,0,&ev,1,exited?nullptr:&setup);
        if(k<0&&errno==EINTR)continue;
        if(k<=0||(ev.flags&EV_ERROR)){broken=true;break;}
        if(ev.filter==EVFILT_SIGNAL){
            int status=0;
            pid_t got=waitpid(child,&status,WNOHANG);
            if(got!=child)continue;
            exited=true;
            if(!WIFEXITED(status)||WEXITSTATUS(status)||!ep.authenticated||mountState(mp,source,&fsid)!=1){broken=true;break;}
            mounted=true;
        }else if(ev.filter==EVFILT_FS){
            if(mounted&&mountState(mp,source,&fsid)==0){clean=true;break;}
        }else if(ev.filter==EVFILT_READ&&ev.ident==uintptr_t(ep.listener)){
            if(!ep.newClient()){broken=true;break;}
        }else if(ev.filter==EVFILT_READ&&ev.ident==uintptr_t(ep.client)){
            if(!ep.respond(files)){
                if(!ep.authenticated){close(ep.client);ep.client=-1;continue;}
                // Final EOF and the mount table update may be slightly reordered.
                close(ep.client);ep.client=-1;
                if(mounted&&events&&mountState(mp,source,&fsid)==1){
                    timespec grace={0,300000000};
                    struct kevent notification={};
                    kevent(ep.queue,nullptr,0,&notification,1,&grace);
                }
                clean=mounted&&mountState(mp,source,&fsid)==0;
                broken=!clean;break;
            }
        }
    }
    if(!exited){kill(child,SIGTERM);waitpid(child,nullptr,0);}
    if(files.synchronize())return 74;
    if(broken&&mountState(mp,source,&fsid)==1)unmount(mp,0);
    return mounted&&clean&&!broken ? 0:73;
}
int main(int argc,char **argv){
    umask(0077);signal(SIGPIPE,SIG_IGN);signal(SIGCHLD,SIG_DFL);
#ifdef MP_TRACE
    debugMode=true;
#endif
    if(argc==2&&!strcmp(argv[1],"--check-socket")&&getuid()&&getuid()==geteuid()){
        Endpoint check;
        return check.prepare(nullptr)?0:75;
    }
    char mp[PATH_MAX];
    int rc=initialize(argc,argv,mp);if(rc)return rc;
    try{rc=runSession(mp,argv[2]);}catch(...){rc=74;}
    if(iconFD>=0)close(iconFD);
    close(root);
    return failed?74:rc;
}
