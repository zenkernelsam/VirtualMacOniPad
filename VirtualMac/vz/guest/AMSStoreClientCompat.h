// Opt-in Store caller adapter. Installed only in a process whose native path,
// VM, OS build and startup environment have been verified by the consumer.
// Never modifies a shared task option or the original account/credential flow.
#pragma once
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "AccountDiagnosticLog.h"
#import "IndependentIdentityClient.h"
#include <time.h>
#include <pthread.h>
#include <limits.h>
#include <unistd.h>

static IMP vmStoreClientOriginalPerform, vmStoreClientOriginalOptions;
static pthread_mutex_t vmStoreClientInstallLock = PTHREAD_MUTEX_INITIALIZER;
static VMAccountDiagnosticGate vmStoreClientLogGate = VM_ACCOUNT_DIAGNOSTIC_GATE_INIT;
static NSString *vmStoreClientRole = @"storeuid-client";
static char vmStoreClientLogPath[PATH_MAX] = "/tmp/virtualmac-store-client-events.log";

static inline BOOL VMStoreResolveUserTempLogPath(const char *filename, char *output, size_t size) {
    if (!filename || !filename[0] || !output || size < 64) return NO;
    char dir[PATH_MAX] = {0}, resolved[PATH_MAX] = {0};
    size_t len = confstr(_CS_DARWIN_USER_TEMP_DIR, dir, sizeof(dir));
    if (len == 0 || len >= sizeof(dir) || dir[0] != '/') return NO;
    const char *base = realpath(dir, resolved) ? resolved : dir;
    char clean[PATH_MAX] = {0};
    strlcpy(clean, base, sizeof(clean));
    size_t actual = strlen(clean);
    while (actual > 1 && clean[actual - 1] == '/') clean[--actual] = '\0';
    int written = snprintf(output, size, "%s/%s", clean, filename);
    return written > 0 && (size_t)written < size;
}

static inline void VMStoreClientConfigure(NSString *role, const char *logPath) {
    pthread_mutex_lock(&vmStoreClientInstallLock);
    if (role.length) vmStoreClientRole = [role copy];
    if (!logPath) vmStoreClientLogPath[0] = '\0';
    else if (logPath[0] == '/' && strlen(logPath) < sizeof(vmStoreClientLogPath))
        strlcpy(vmStoreClientLogPath, logPath, sizeof(vmStoreClientLogPath));
    pthread_mutex_unlock(&vmStoreClientInstallLock);
}

static void VMStoreClientLog(NSString *stage, NSInteger code) {
    if (!vmStoreClientLogPath[0]) return;
    struct timespec time = {0};
    if (clock_gettime(CLOCK_MONOTONIC, &time)) return;
    double now = time.tv_sec + time.tv_nsec / 1e9; uint64_t dropped = 0;
    if (!VMAccountDiagnosticAllow(&vmStoreClientLogGate, now, code != 0, &dropped)) return;
    NSString *role = vmStoreClientRole.length ? vmStoreClientRole : @"storeuid-client";
    NSDictionary *record = @{@"event":stage, @"stage":stage, @"code":@(code),
        @"pid":@(getpid()), @"role":role, @"time":@(now), @"diagnosticDropped":@(dropped)};
    NSData *data = [NSJSONSerialization dataWithJSONObject:record options:0 error:nil];
    if (!data || data.length > 16383) return;
    NSMutableData *line = [NSMutableData dataWithBytes:"VMSTORECLIENT " length:14]; [line appendData:data]; [line appendBytes:"\n" length:1];
    (void)VMAccountDiagnosticAppend(vmStoreClientLogPath, line.bytes, line.length);
}
static NSError *VMStoreClientError(NSInteger code) {
    return [NSError errorWithDomain:@"VirtualMacStoreClientIdentity" code:code
        userInfo:@{NSLocalizedDescriptionKey:@"Independent Store caller identity is unavailable"}];
}
static BOOL VMStoreClientEnabled(void) {
    const char *disabled = getenv("VM_STORE_CLIENT_DISABLE");
    if (disabled && !strcmp(disabled, "1")) return NO;
    const char *value = getenv("VM_STORE_IDENTITY");
    return value && !strcmp(value, "1") && VMIndependentEnabled();
}
static BOOL VMStoreClientAccountIsStore(id account) {
    Method accountType = account ? class_getInstanceMethod([account class], sel_registerName("accountType")) : NULL;
    if (!accountType || strcmp(method_getTypeEncoding(accountType), "@16@0:8")) return NO;
    id type = ((id (*)(id, SEL))objc_msgSend)(account, sel_registerName("accountType"));
    Method identifier = type ? class_getInstanceMethod([type class], sel_registerName("identifier")) : NULL;
    if (!identifier || strcmp(method_getTypeEncoding(identifier), "@16@0:8")) return NO;
    id value = ((id (*)(id, SEL))objc_msgSend)(type, sel_registerName("identifier"));
    return [value isKindOfClass:NSString.class] &&
        ( [value isEqual:@"com.apple.account.iTunesStore"] || [value isEqual:@"com.apple.account.iTunesStore.sandbox"] );
}
static BOOL VMStoreClientCancelled(id promise) {
    return ((BOOL (*)(id, SEL))objc_msgSend)(promise, sel_registerName("isCancelled"));
}
static BOOL VMStoreClientMethod(Class cls, const char *name, const char *types, BOOL meta) {
    Method method = meta ? class_getClassMethod(cls, sel_registerName(name)) :
        class_getInstanceMethod(cls, sel_registerName(name));
    return method && !strcmp(method_getTypeEncoding(method), types);
}
static NSDictionary *VMStoreClientValidatedHeaders(NSDictionary *payload) {
    id enabled = payload[@"storeEnabled"], headers = payload[@"storeHeaders"];
    if (![enabled isKindOfClass:NSNumber.class] || ![enabled isEqual:@YES] ||
        ![headers isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *selected = [NSMutableDictionary dictionary];
    for (NSString *name in @[@"X-Apple-AMD-M", @"X-Apple-AMD"]) {
        id value = headers[name]; NSUInteger expected = [name isEqual:@"X-Apple-AMD-M"] ? 60 : 24;
        if (![value isKindOfClass:NSString.class] || [value length] != (expected == 60 ? 80 : 32) ||
            [value rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) return nil;
        NSData *bytes = [[NSData alloc] initWithBase64EncodedString:value options:0];
        if (bytes.length != expected || ![[bytes base64EncodedStringWithOptions:0] isEqual:value]) return nil;
        selected[name] = value;
    }
    return selected;
}
static NSDictionary *VMStoreClientMergeHeaders(id original, NSDictionary *selected) {
    if (original && ![original isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *merged = original ? [original mutableCopy] : [NSMutableDictionary dictionary];
    for (id name in [merged.allKeys copy]) {
        if (![name isKindOfClass:NSString.class]) return nil;
        if ([name caseInsensitiveCompare:@"X-Apple-AMD-M"] == NSOrderedSame ||
            [name caseInsensitiveCompare:@"X-Apple-AMD"] == NSOrderedSame) [merged removeObjectForKey:name];
    }
    [merged addEntriesFromDictionary:selected]; return merged;
}

typedef struct VMStoreClientScope {
    __unsafe_unretained id task;
    __unsafe_unretained id options;
    struct VMStoreClientScope *previous;
} VMStoreClientScope;
static __thread VMStoreClientScope *vmStoreClientScope;
static id VMStoreClientScopedOptions(id task, SEL selector) {
    for (VMStoreClientScope *scope = vmStoreClientScope; scope; scope = scope->previous)
        if (scope->task == task) return scope->options;
    return ((id (*)(id, SEL))vmStoreClientOriginalOptions)(task, selector);
}
static void VMStoreClientFinishError(id parent, NSError *error) {
    (void)((BOOL (*)(id, SEL, id))objc_msgSend)(parent, sel_registerName("finishWithError:"), error);
    VMStoreClientLog(@"error", error.code);
}
static BOOL VMStoreClientForwardNative(id parent, id native) {
    if (!native || !VMStoreClientMethod([native class], "cancel", "B16@0:8", NO)) {
        VMStoreClientFinishError(parent, VMStoreClientError(5)); return NO;
    }
    // The native object preserves its own result/error. Parent cancellation
    // propagates to this exact child; no invented authentication result.
    ((void (*)(id, SEL, id))objc_msgSend)(parent, sel_registerName("addFinishBlock:"), ^(id result, NSError *error) {
        (void)result; (void)error;
        if (VMStoreClientCancelled(parent))
            (void)((BOOL (*)(id, SEL))objc_msgSend)(native, sel_registerName("cancel"));
    });
    if (VMStoreClientCancelled(parent)) {
        (void)((BOOL (*)(id, SEL))objc_msgSend)(native, sel_registerName("cancel")); VMStoreClientLog(@"cancelled", 1); return NO;
    }
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(parent, sel_registerName("finishWithPromise:"), native);
}
static id VMStoreClientPerform(id task, SEL selector, id account, unsigned long long source) {
    if (!VMStoreClientEnabled() || !VMStoreClientAccountIsStore(account))
        return ((id (*)(id, SEL, id, unsigned long long))vmStoreClientOriginalPerform)(task, selector, account, source);
    for (VMStoreClientScope *scope = vmStoreClientScope; scope; scope = scope->previous)
        if (scope->task == task)
            return ((id (*)(id, SEL, id, unsigned long long))vmStoreClientOriginalPerform)(task, selector, account, source);
    VMStoreClientLog(@"begin", 0);
    id parent = [NSClassFromString(@"AMSPromise") new];
    if (!parent) return nil; // installation verifies this native factory
    Method currentGetter = class_getInstanceMethod([task class], sel_registerName("options"));
    if (!currentGetter || method_getImplementation(currentGetter) != (IMP)VMStoreClientScopedOptions) {
        VMStoreClientFinishError(parent, VMStoreClientError(2)); return parent;
    }
    id originalOptions = nil;
    @try { originalOptions = ((id (*)(id, SEL))vmStoreClientOriginalOptions)(task, sel_registerName("options")); }
    @catch (__unused NSException *error) { VMStoreClientFinishError(parent, VMStoreClientError(2)); return parent; }
    id copied = nil;
    if (!originalOptions ||
        !VMStoreClientMethod([originalOptions class], "HTTPHeaders", "@16@0:8", NO) ||
        !VMStoreClientMethod([originalOptions class], "setHTTPHeaders:", "v24@0:8@16", NO)) {
        VMStoreClientFinishError(parent, VMStoreClientError(2)); return parent;
    }
    @try { copied = [originalOptions copy]; }
    @catch (__unused NSException *error) { VMStoreClientFinishError(parent, VMStoreClientError(2)); return parent; }
    if (!copied || copied == originalOptions || [copied class] != [originalOptions class]) {
        VMStoreClientFinishError(parent, VMStoreClientError(2)); return parent;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            if (VMStoreClientCancelled(parent)) { VMStoreClientLog(@"cancelled", 1); return; }
            NSError *error = nil; NSDictionary *selected = nil;
            @try { selected = VMStoreClientValidatedHeaders(VMIdentityPayloadForOperation('S', &error)); }
            @catch (__unused NSException *exception) { error = VMStoreClientError(3); }
            if (!selected || error) { VMStoreClientFinishError(parent, error ?: VMStoreClientError(3)); return; }
            if (VMStoreClientCancelled(parent)) { VMStoreClientLog(@"cancelled", 1); return; }
            if (!VMStoreClientEnabled()) { VMStoreClientFinishError(parent, VMStoreClientError(6)); return; }
            VMStoreClientLog(@"headers-ready", 0);
            @try {
                id headers = ((id (*)(id, SEL))objc_msgSend)(copied, sel_registerName("HTTPHeaders"));
                NSDictionary *merged = VMStoreClientMergeHeaders(headers, selected);
                if (!merged) { VMStoreClientFinishError(parent, VMStoreClientError(4)); return; }
                ((void (*)(id, SEL, id))objc_msgSend)(copied, sel_registerName("setHTTPHeaders:"), merged);
                VMStoreClientScope scope = {task, copied, vmStoreClientScope}; vmStoreClientScope = &scope;
                id native = nil;
                @try { native = ((id (*)(id, SEL, id, unsigned long long))vmStoreClientOriginalPerform)(task, selector, account, source); }
                @finally { vmStoreClientScope = scope.previous; }
                if (VMStoreClientForwardNative(parent, native)) VMStoreClientLog(@"forwarded", 0);
            } @catch (__unused NSException *exception) { VMStoreClientFinishError(parent, VMStoreClientError(5)); }
        }
    });
    return parent;
}
static BOOL VMInstallStoreClientAdapter(void) {
    if (pthread_mutex_trylock(&vmStoreClientInstallLock)) return NO;
    BOOL installed = NO;
    @try {
        if (vmStoreClientOriginalPerform) return YES;
        Class task = NSClassFromString(@"AMSAuthenticateTask"), promise = NSClassFromString(@"AMSPromise");
        if (!VMStoreClientMethod(task, "_performAuthenticationUsingAccount:credentialSource:", "@32@0:8@16Q24", NO) ||
            !VMStoreClientMethod(task, "options", "@16@0:8", NO) ||
            !VMStoreClientMethod(promise, "init", "@16@0:8", NO) ||
            !VMStoreClientMethod(promise, "isCancelled", "B16@0:8", NO) ||
            !VMStoreClientMethod(promise, "finishWithError:", "B24@0:8@16", NO) ||
            !VMStoreClientMethod(promise, "finishWithPromise:", "B24@0:8@16", NO) ||
            !VMStoreClientMethod(promise, "addFinishBlock:", "v24@0:8@?16", NO)) return NO;
        Method original = class_getInstanceMethod(task, sel_registerName("_performAuthenticationUsingAccount:credentialSource:"));
        Method getter = class_getInstanceMethod(task, sel_registerName("options"));
        vmStoreClientOriginalPerform = method_getImplementation(original);
        vmStoreClientOriginalOptions = method_getImplementation(getter);
        method_setImplementation(getter, (IMP)VMStoreClientScopedOptions);
        method_setImplementation(original, (IMP)VMStoreClientPerform);
        installed = YES; VMStoreClientLog(@"installed", 0);
    } @finally { pthread_mutex_unlock(&vmStoreClientInstallLock); }
    return installed;
}
