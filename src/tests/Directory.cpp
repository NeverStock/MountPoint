// SPDX-License-Identifier: GPL-2.0-or-later
// No device access or extension. Test the protocol on a scratch directory.
#define main mounted_main
#include "../FinderVolume.cpp"
#undef main
#include <cassert>
struct Cmd {
    yyjson_doc *doc;
    explicit Cmd(const string& q):doc(yyjson_read(q.data(),q.size(),0)){assert(doc);}
    ~Cmd(){yyjson_doc_free(doc);}
    J *get(){return yyjson_doc_get_root(doc);}
};
int main(){
    char dir[]="/private/tmp/MP-DirTest-XXXXXXXX";
    assert(mkdtemp(dir));root=open(dir,O_RDONLY|O_DIRECTORY|O_NOFOLLOW_ANY);assert(root>=0);
    struct stat st={};assert(fstat(root,&st)==0);volume=st.st_dev;
    Files fs(st);
    std::unordered_set<string> expected;
    for(int i=0;i<271;i++){
        string name="test-"+std::to_string(i);
        int fd=openat(root,name.c_str(),O_WRONLY|O_CREAT|O_EXCL,0600);
        assert(fd>=0&&!close(fd));expected.insert(name);
    }
    auto perform=[&](const string& request,Reply& r){
        Cmd q(request);try{return fs.perform(q.get(),r,nullptr,0);}catch(int e){return e;}
    };
    Reply start;
    assert(!perform(R"({"method":"open_directory","node_id":1})",start));
    auto h=yyjson_mut_get_uint(yyjson_mut_obj_get(start.obj,"handle_id"));assert(h==1);
    size_t cookie=0,seen=0;
    for(int i=0;i<50;i++){
        Reply r;
        assert(!perform(R"({"method":"enumerate_directory","parent_id":1,"handle_id":1,"max_entries":128,"cookie":)"+std::to_string(cookie)+"}",r));
        auto list=yyjson_mut_obj_get(r.obj,"dir_items");
        size_t count=yyjson_mut_arr_size(list);if(!count)break;
        assert(count<=128);
        // Simulate running out of space after only seven entries of a page.
        for(size_t j=0;j<std::min(size_t(7),count);j++){
            auto item=yyjson_mut_arr_get(list,j);
            auto next=yyjson_mut_get_uint(yyjson_mut_obj_get(item,"next_cookie"));
            assert(next>cookie);cookie=next;
            assert(expected.erase(yyjson_mut_get_str(yyjson_mut_obj_get(item,"name")))==1);
            ++seen;
        }
    }
    assert(seen==271&&expected.empty());
    Reply end;assert(!perform(R"({"method":"close_directory","handle_id":1})",end));
    for(const char *n:{".","..","/a","a/b",""}){
        Reply r;assert(perform(string(R"({"method":"lookup","parent_id":1,"name":")")+n+"\"}",r)==EINVAL);
    }
    for(int i=0;i<271;i++)assert(!unlinkat(root,("test-"+std::to_string(i)).c_str(),0));
    close(root);assert(!rmdir(dir));
    puts("PASS 271 distinct entries, short page replay, invalid names");
}
