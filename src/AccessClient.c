// SPDX-License-Identifier: GPL-2.0-or-later
#include <xpc/xpc.h>
#include <dispatch/dispatch.h>
#include <stdlib.h>
#include <unistd.h>
#include "Access.h"

// Privileged bootstrap namespace only. Wait a bounded time if the service is unavailable.
int bridge_access(int action, const char *bsd, uint64_t token, int *fd) {
    xpc_connection_t c=xpc_connection_create_mach_service(NT_SERVICE,NULL,XPC_CONNECTION_MACH_SERVICE_PRIVILEGED);
    if (!c) return NT_OFFLINE;
    dispatch_semaphore_t wait=dispatch_semaphore_create(0);
    xpc_connection_set_event_handler(c,^(xpc_object_t event) { (void)event; });
    xpc_connection_resume(c);
    xpc_object_t msg=xpc_dictionary_create(NULL,NULL,0);
    xpc_dictionary_set_int64(msg,"action",action);
    if (bsd) xpc_dictionary_set_string(msg,"bsd",bsd);
    xpc_dictionary_set_uint64(msg,"token",token);
    __block int result=NT_OFFLINE, handle=-1;
    xpc_connection_send_message_with_reply(c,msg,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(xpc_object_t r){
        if (xpc_get_type(r)==XPC_TYPE_DICTIONARY && xpc_connection_get_euid(c)==0) {
            xpc_object_t rc=xpc_dictionary_get_value(r,"result");
            if (rc && xpc_get_type(rc)==XPC_TYPE_INT64) result=(int)xpc_int64_get_value(rc);
            if (result==NT_READY && (action==NT_ACCESS || action==MP_GUEST_RO || action==MP_GUEST_RW)) {
                handle=xpc_dictionary_dup_fd(r,"device");
                if (handle<0) result=NT_DENIED;
            }
        }
        dispatch_semaphore_signal(wait);
    });
    xpc_release(msg);
    // This is a single-request helper. If a reply times out, exit to release
    // all outstanding rights before the parent tries to restore the volume.
    if (dispatch_semaphore_wait(wait,dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC))) _exit(NT_OFFLINE);
    xpc_connection_cancel(c);
    xpc_release(c);
    dispatch_release(wait);
    if (fd) *fd=handle;
    return result;
}
