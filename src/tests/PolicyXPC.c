// Exercise the OS peer checks in a private, in-process, unprivileged test.
#define MP_TEST_XPC 1
#include "../SDPolicy.c"
#include <assert.h>
int main(void) {
    assert(getuid()!=0 && getuid()==geteuid() && configureTrust());
    dispatch_queue_t q=dispatch_queue_create("local.mountpoint.check",DISPATCH_QUEUE_SERIAL);
    xpc_connection_t server=xpc_connection_create(NULL,q);
    xpc_connection_set_event_handler(server,^(xpc_object_t peer){
        if(xpc_get_type(peer)==XPC_TYPE_CONNECTION)listenPeer(peer,q);
    });
    xpc_connection_resume(server);
    xpc_endpoint_t ep=xpc_endpoint_create(server);
    xpc_connection_t client=xpc_connection_create_from_endpoint(ep);
    xpc_connection_set_event_handler(client,^(xpc_object_t v){(void)v;});
    xpc_connection_resume(client);
    alarm(8);
    for(int i=0;i<2;i++) {
        xpc_object_t msg=xpc_dictionary_create(NULL,NULL,0);
        xpc_dictionary_set_int64(msg,"action",i ? MP_GUEST_PING : NT_PING);
        xpc_object_t r=xpc_connection_send_message_with_reply_sync(client,msg);
        assert(xpc_get_type(r)==XPC_TYPE_DICTIONARY && xpc_dictionary_get_value(r,"result"));
        int status=(int)xpc_dictionary_get_int64(r,"result");
        printf("role %d result %d\n",i,status);
        assert(status==(i ? NT_DENIED : NT_READY));
        xpc_release(msg);xpc_release(r);
    }
    puts("PASS audit token, client signature and independent backend requirements");
    return 0;
}
