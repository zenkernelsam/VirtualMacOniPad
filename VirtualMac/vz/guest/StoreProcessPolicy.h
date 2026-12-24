// Scope only; never changes signature flags, launchd or process credentials.
#ifndef VM_STORE_PROCESS_POLICY_H
#define VM_STORE_PROCESS_POLICY_H
#include <string.h>
#include <sys/types.h>
#define VM_STORE_ACCOUNTSD_PATH "/System/Library/Frameworks/Accounts.framework/Versions/A/Support/accountsd"
#define VM_STORE_PROXY_PATH "/System/Library/PrivateFrameworks/CommerceKit.framework/Versions/A/Resources/storeuid.app/Contents/MacOS/storeuid"
#define VM_STORE_APPSTOREAGENT_PATH "/System/Library/PrivateFrameworks/AppStoreDaemon.framework/Support/appstoreagent"
typedef enum { VMStoreProcessNone = 0, VMStoreProcessAccountsd = 1,
               VMStoreProcessProxy = 2, VMStoreProcessAppStoreAgent = 3 } VMStoreProcessRole;
static inline VMStoreProcessRole VMStoreProcessPolicy(const char *name,
        const char *path, const char *model, const char *build, uid_t uid,
        int vm, int flagsKnown, unsigned flags) {
    if (!name || !path || !model || !build || uid < 501 || vm != 1 ||
        strcmp(model,"VirtualMac2,1") || strcmp(build,"24G90") || !flagsKnown ||
        !(flags & 1u) || !(flags & 0x04000000u)) return VMStoreProcessNone;
    if (!strcmp(name,"accountsd") && !strcmp(path,VM_STORE_ACCOUNTSD_PATH))
        return VMStoreProcessAccountsd;
    // These genuine Apple helpers already run without Library Validation at
    // normal startup. The direct App Store executable is deliberately absent.
    if (!strcmp(name,"storeuid") && !strcmp(path,VM_STORE_PROXY_PATH) &&
        !(flags & 0x2000u)) return VMStoreProcessProxy;
    if (!strcmp(name,"appstoreagent") && !strcmp(path,VM_STORE_APPSTOREAGENT_PATH) &&
        !(flags & 0x2000u)) return VMStoreProcessAppStoreAgent;
    return VMStoreProcessNone;
}
#endif
