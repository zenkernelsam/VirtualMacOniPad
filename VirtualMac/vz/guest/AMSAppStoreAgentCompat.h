// Opt-in appstoreagent authentication redirector. Routes interactive Store
// authentication prompts from appstoreagent to the genuine LV=0 Apple UI
// service (com.apple.storeuid) via Apple's standard XPC selector
// handleAuthenticateRequest:resultHandler:. Never modifies credentials,
// accounts, code signatures, or system security policy.
#pragma once
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "AccountDiagnosticLog.h"
#import "AMSStoreClientCompat.h"
#include <limits.h>
#include <pthread.h>
#include <stdatomic.h>
#include <time.h>

@protocol VMStoreUIDAuthProxy <NSObject>
- (void)handleAuthenticateRequest:(id)request
                    resultHandler:(void (^)(id result, NSError *error))resultHandler;
@end

@interface VMAppStoreAgentReplyGuard : NSObject {
@public
    _Atomic(int) completed;
}
@property(nonatomic, strong) NSXPCConnection *connection;
@property(nonatomic, copy) void (^handler)(id result, NSError *error);
@end

static IMP vmAppStoreAgentOriginalDeliver, vmAppStoreAgentOriginalPresent;
static pthread_mutex_t vmAppStoreAgentInstallLock = PTHREAD_MUTEX_INITIALIZER;
static VMAccountDiagnosticGate vmAppStoreAgentLogGate = VM_ACCOUNT_DIAGNOSTIC_GATE_INIT;
static char vmAppStoreAgentLogPath[PATH_MAX];
static BOOL vmAppStoreAgentLogPathInitialized;

typedef NSXPCConnection *(*VMAppStoreAgentConnectionFactory)(void);
static VMAppStoreAgentConnectionFactory vmAppStoreAgentConnectionFactory;

static inline const char *VMAppStoreAgentResolvedLogPath(void) {
    if (!vmAppStoreAgentLogPathInitialized) {
        if (!VMStoreResolveUserTempLogPath("virtualmac-appstoreagent-events.log",
                vmAppStoreAgentLogPath, sizeof(vmAppStoreAgentLogPath)))
            vmAppStoreAgentLogPath[0] = '\0';
        vmAppStoreAgentLogPathInitialized = YES;
    }
    return vmAppStoreAgentLogPath[0] ? vmAppStoreAgentLogPath : NULL;
}

static inline void VMAppStoreAgentConfigureLogPath(const char *path) {
    pthread_mutex_lock(&vmAppStoreAgentInstallLock);
    if (path && path[0] == '/' && strlen(path) < sizeof(vmAppStoreAgentLogPath)) {
        strlcpy(vmAppStoreAgentLogPath, path, sizeof(vmAppStoreAgentLogPath));
        vmAppStoreAgentLogPathInitialized = YES;
    }
    pthread_mutex_unlock(&vmAppStoreAgentInstallLock);
}

static inline void VMAppStoreAgentLog(NSString *stage, NSInteger code) {
    const char *path = VMAppStoreAgentResolvedLogPath();
    if (!path) return;
    struct timespec nowSpec = {0};
    if (clock_gettime(CLOCK_MONOTONIC, &nowSpec)) return;
    double now = nowSpec.tv_sec + nowSpec.tv_nsec / 1e9;
    uint64_t dropped = 0;
    if (!VMAccountDiagnosticAllow(&vmAppStoreAgentLogGate, now, code != 0, &dropped)) return;
    NSDictionary *record = @{@"event":stage, @"stage":stage, @"code":@(code),
        @"pid":@(getpid()), @"role":@"appstoreagent-redirect",
        @"time":@(now), @"diagnosticDropped":@(dropped)};
    NSData *data = [NSJSONSerialization dataWithJSONObject:record options:0 error:nil];
    if (!data || data.length > 16383) return;
    NSMutableData *line = [NSMutableData dataWithBytes:"VMAPPSTOREAGENT " length:16];
    [line appendData:data];
    [line appendBytes:"\n" length:1];
    (void)VMAccountDiagnosticAppend(path, line.bytes, line.length);
}

static inline NSError *VMAppStoreAgentError(NSInteger code, NSString *description) {
    return [NSError errorWithDomain:@"VirtualMacAppStoreAgentRedirect" code:code
        userInfo:@{NSLocalizedDescriptionKey:description}];
}

@implementation VMAppStoreAgentReplyGuard
- (void)finishWithResult:(id)result error:(NSError *)error {
    if (atomic_exchange(&self->completed, 1) != 0) return;
    void (^handler)(id, NSError *) = self.handler;
    NSXPCConnection *connection = self.connection;
    self.handler = nil;
    self.connection = nil;
    connection.interruptionHandler = nil;
    connection.invalidationHandler = nil;
    VMAppStoreAgentLog(error ? @"redirect-error" : @"redirect-ok", error ? error.code : 0);
    if (handler) handler(result, error);
    [connection invalidate];
}
@end

static inline NSXPCInterface *VMAppStoreAgentStoreUIDInterface(void) {
    Class requestClass = NSClassFromString(@"AMSAuthenticateRequest");
    Class resultClass = NSClassFromString(@"AMSAuthenticateResult");
    if (!requestClass || !resultClass) return nil;
    SEL selector = @selector(handleAuthenticateRequest:resultHandler:);
    Protocol *nativeProtocol = objc_getProtocol("ASDNotificationCenterDialogObserver");
    if (nativeProtocol) {
        NSXPCInterface *native = [NSXPCInterface interfaceWithProtocol:nativeProtocol];
        NSSet *arg0 = [native classesForSelector:selector argumentIndex:0 ofReply:NO];
        NSSet *rep0 = [native classesForSelector:selector argumentIndex:0 ofReply:YES];
        NSSet *rep1 = [native classesForSelector:selector argumentIndex:1 ofReply:YES];
        if ([arg0 containsObject:requestClass] && [rep0 containsObject:resultClass] &&
            [rep1 containsObject:NSError.class])
            return native;
    }
    NSXPCInterface *interface = [NSXPCInterface interfaceWithProtocol:@protocol(VMStoreUIDAuthProxy)];
    [interface setClasses:[NSSet setWithObject:requestClass]
              forSelector:selector argumentIndex:0 ofReply:NO];
    [interface setClasses:[NSSet setWithObject:resultClass]
              forSelector:selector argumentIndex:0 ofReply:YES];
    [interface setClasses:[NSSet setWithObject:NSError.class]
              forSelector:selector argumentIndex:1 ofReply:YES];
    return interface;
}

static inline BOOL VMAppStoreAgentForwardToStoreUID(id request,
        void (^resultHandler)(id result, NSError *error)) {
    Class requestClass = NSClassFromString(@"AMSAuthenticateRequest");
    if (!requestClass || !request || ![request isKindOfClass:requestClass]) return NO;
    NSXPCInterface *interface = VMAppStoreAgentStoreUIDInterface();
    if (!interface) {
        NSError *error = VMAppStoreAgentError(2, @"Store authentication XPC interface is unavailable");
        VMAppStoreAgentLog(@"redirect-error", error.code);
        if (resultHandler) resultHandler(nil, error);
        return YES;
    }
    NSXPCConnection *connection = vmAppStoreAgentConnectionFactory
        ? vmAppStoreAgentConnectionFactory()
        : [[NSXPCConnection alloc] initWithMachServiceName:@"com.apple.storeuid" options:0];
    if (!connection) {
        NSError *error = VMAppStoreAgentError(3, @"Could not connect to com.apple.storeuid");
        VMAppStoreAgentLog(@"redirect-error", error.code);
        if (resultHandler) resultHandler(nil, error);
        return YES;
    }
    connection.remoteObjectInterface = interface;
    VMAppStoreAgentReplyGuard *guard = [VMAppStoreAgentReplyGuard new];
    atomic_init(&guard->completed, 0);
    guard.connection = connection;
    guard.handler = resultHandler;
    connection.interruptionHandler = ^{
        [guard finishWithResult:nil error:VMAppStoreAgentError(4, @"com.apple.storeuid connection interrupted")];
    };
    connection.invalidationHandler = ^{
        [guard finishWithResult:nil error:VMAppStoreAgentError(5, @"com.apple.storeuid connection invalidated")];
    };
    [connection resume];
    id<VMStoreUIDAuthProxy> proxy = [connection remoteObjectProxyWithErrorHandler:^(NSError *error) {
        [guard finishWithResult:nil error:error ?: VMAppStoreAgentError(6, @"com.apple.storeuid XPC delivery failed")];
    }];
    if (!proxy) {
        [guard finishWithResult:nil error:VMAppStoreAgentError(7, @"com.apple.storeuid remote proxy unavailable")];
        return YES;
    }
    VMAppStoreAgentLog(@"redirect-begin", 0);
    [proxy handleAuthenticateRequest:request resultHandler:^(id result, NSError *error) {
        [guard finishWithResult:result error:error];
    }];
    return YES;
}

static void VMAppStoreAgentDeliverAuth(id self, SEL selector, id request,
        void (^resultHandler)(id result, NSError *error)) {
    if (!VMStoreClientEnabled() || !VMAppStoreAgentForwardToStoreUID(request, resultHandler))
        ((void (*)(id, SEL, id, id))vmAppStoreAgentOriginalDeliver)(self, selector, request, resultHandler);
}

static void VMAppStoreAgentPresentAuth(id self, SEL selector, id request,
        void (^resultHandler)(id result, NSError *error)) {
    if (!VMStoreClientEnabled() || !VMAppStoreAgentForwardToStoreUID(request, resultHandler))
        ((void (*)(id, SEL, id, id))vmAppStoreAgentOriginalPresent)(self, selector, request, resultHandler);
}

static inline BOOL VMInstallAppStoreAgentAuthRedirect(void) {
    if (pthread_mutex_trylock(&vmAppStoreAgentInstallLock)) return NO;
    BOOL installed = NO;
    @try {
        if (vmAppStoreAgentOriginalDeliver && vmAppStoreAgentOriginalPresent) return YES;
        if (!NSClassFromString(@"AMSAuthenticateRequest") ||
            !NSClassFromString(@"AMSAuthenticateResult")) return NO;
        BOOL newlyInstalled = NO;
        if (!vmAppStoreAgentOriginalDeliver) {
            Class client = NSClassFromString(@"XPCServiceClient");
            if (VMStoreClientMethod(client, "deliverAuthenticateRequest:withResultHandler:", "v32@0:8@16@?24", NO)) {
                Method method = class_getInstanceMethod(client, sel_registerName("deliverAuthenticateRequest:withResultHandler:"));
                vmAppStoreAgentOriginalDeliver = method_getImplementation(method);
                method_setImplementation(method, (IMP)VMAppStoreAgentDeliverAuth);
                newlyInstalled = YES;
            }
        }
        if (!vmAppStoreAgentOriginalPresent) {
            Class uiClient = NSClassFromString(@"StoreUIClient");
            if (VMStoreClientMethod(uiClient, "presentAuthenticateRequest:withResultHandler:", "v32@0:8@16@?24", NO)) {
                Method method = class_getInstanceMethod(uiClient, sel_registerName("presentAuthenticateRequest:withResultHandler:"));
                vmAppStoreAgentOriginalPresent = method_getImplementation(method);
                method_setImplementation(method, (IMP)VMAppStoreAgentPresentAuth);
                newlyInstalled = YES;
            }
        }
        installed = (vmAppStoreAgentOriginalDeliver != NULL || vmAppStoreAgentOriginalPresent != NULL);
        if (newlyInstalled) VMAppStoreAgentLog(@"installed", 0);
    } @finally { pthread_mutex_unlock(&vmAppStoreAgentInstallLock); }
    return installed;
}
