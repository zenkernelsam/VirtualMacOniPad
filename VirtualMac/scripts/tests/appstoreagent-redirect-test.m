// Exercises AMSAppStoreAgentCompat.h over a real anonymous NSXPCListener
// with synthetic AMSAuthenticateRequest / AMSAuthenticateResult classes.
// No real Apple services, accounts, or network operations.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <sys/stat.h>
#include <unistd.h>
#include <stdio.h>

@interface AMSAuthenticateRequest : NSObject <NSSecureCoding>
@property(nonatomic, copy) NSString *logKey;
@end
@implementation AMSAuthenticateRequest
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:self.logKey forKey:@"logKey"]; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _logKey = [[coder decodeObjectOfClass:NSString.class forKey:@"logKey"] copy];
    }
    return self;
}
@end

@interface AMSAuthenticateResult : NSObject <NSSecureCoding>
@property(nonatomic, copy) NSString *tag;
@end
@implementation AMSAuthenticateResult
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:self.tag forKey:@"tag"]; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _tag = [[coder decodeObjectOfClass:NSString.class forKey:@"tag"] copy];
    }
    return self;
}
@end

static NSUInteger originalDeliverCalls, originalPresentCalls;

#ifdef VM_APPSTOREAGENT_TEST_BAD_ABI
@interface XPCServiceClient : NSObject
- (int)deliverAuthenticateRequest:(id)request withResultHandler:(void (^)(id, NSError *))handler;
@end
@implementation XPCServiceClient
- (int)deliverAuthenticateRequest:(id)request withResultHandler:(void (^)(id, NSError *))handler {
    (void)request; (void)handler; originalDeliverCalls++; return 0;
}
@end
@interface StoreUIClient : NSObject
- (int)presentAuthenticateRequest:(id)request withResultHandler:(void (^)(id, NSError *))handler;
@end
@implementation StoreUIClient
- (int)presentAuthenticateRequest:(id)request withResultHandler:(void (^)(id, NSError *))handler {
    (void)request; (void)handler; originalPresentCalls++; return 0;
}
@end
#else
@interface XPCServiceClient : NSObject
- (void)deliverAuthenticateRequest:(id)request withResultHandler:(void (^)(id, NSError *))handler;
@end
@implementation XPCServiceClient
- (void)deliverAuthenticateRequest:(id)request withResultHandler:(void (^)(id, NSError *))handler {
    (void)request; originalDeliverCalls++;
    if (handler) handler(@"original-deliver", nil);
}
@end
@interface StoreUIClient : NSObject
- (void)presentAuthenticateRequest:(id)request withResultHandler:(void (^)(id, NSError *))handler;
@end
@implementation StoreUIClient
- (void)presentAuthenticateRequest:(id)request withResultHandler:(void (^)(id, NSError *))handler {
    (void)request; originalPresentCalls++;
    if (handler) handler(@"original-present", nil);
}
@end
#endif

#import "../../vz/guest/AMSAppStoreAgentCompat.h"

static NSString *serverMode;
static NSUInteger serverCalls;
static NSXPCListenerEndpoint *fixtureEndpoint;

@interface VMFixtureStoreUIDService : NSObject <VMStoreUIDAuthProxy>
@end
@implementation VMFixtureStoreUIDService
- (void)handleAuthenticateRequest:(id)request
                    resultHandler:(void (^)(id result, NSError *error))resultHandler {
    serverCalls++;
    AMSAuthenticateRequest *typed = (AMSAuthenticateRequest *)request;
    if ([serverMode isEqual:@"error"]) {
        resultHandler(nil, [NSError errorWithDomain:@"FixtureStoreUID" code:307 userInfo:nil]);
    } else if ([serverMode isEqual:@"invalidate"]) {
        [[NSXPCConnection currentConnection] invalidate];
    } else {
        AMSAuthenticateResult *result = [AMSAuthenticateResult new];
        result.tag = [NSString stringWithFormat:@"storeuid:%@", typed.logKey ?: @""];
        resultHandler(result, nil);
    }
}
@end

@interface VMFixtureStoreUIDDelegate : NSObject <NSXPCListenerDelegate>
@property(nonatomic, strong) VMFixtureStoreUIDService *service;
@end
@implementation VMFixtureStoreUIDDelegate
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
    (void)listener;
    connection.exportedInterface = VMAppStoreAgentStoreUIDInterface();
    connection.exportedObject = self.service;
    [connection resume];
    return YES;
}
@end

static NSXPCConnection *VMFixtureMakeConnection(void) {
    return [[NSXPCConnection alloc] initWithListenerEndpoint:fixtureEndpoint];
}

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #x); return 1; } } while (0)

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 3) return 64;
        NSString *mode = @(argv[1]);
        const char *logPath = argv[2];
        VMAppStoreAgentConfigureLogPath(logPath);
        setenv("VM_INDEPENDENT_IDENTITY", "1", 1);
        setenv("VM_STORE_IDENTITY", "1", 1);
        if ([mode isEqual:@"disabled"]) setenv("VM_STORE_CLIENT_DISABLE", "1", 1);
        if ([mode isEqual:@"store-off"]) setenv("VM_STORE_IDENTITY", "0", 1);

#ifdef VM_APPSTOREAGENT_TEST_BAD_ABI
        CHECK(!VMInstallAppStoreAgentAuthRedirect());
        CHECK(vmAppStoreAgentOriginalDeliver == NULL && vmAppStoreAgentOriginalPresent == NULL);
        puts("PASS appstoreagent bad ABI rejected before hooks");
        return 0;
#else
        NSXPCListener *listener = [NSXPCListener anonymousListener];
        VMFixtureStoreUIDDelegate *delegate = [VMFixtureStoreUIDDelegate new];
        delegate.service = [VMFixtureStoreUIDService new];
        listener.delegate = delegate;
        [listener resume];
        fixtureEndpoint = listener.endpoint;
        vmAppStoreAgentConnectionFactory = VMFixtureMakeConnection;

        CHECK(VMInstallAppStoreAgentAuthRedirect());
        CHECK(vmAppStoreAgentOriginalDeliver != NULL && vmAppStoreAgentOriginalPresent != NULL);

        XPCServiceClient *xpcClient = [XPCServiceClient new];
        StoreUIClient *uiClient = [StoreUIClient new];
        AMSAuthenticateRequest *request = [AMSAuthenticateRequest new];
        request.logKey = @"REQ-42";

        if ([mode isEqual:@"deliver-ok"]) {
            serverMode = @"ok";
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            __block id gotResult = nil; __block NSError *gotError = nil; __block int calls = 0;
            [xpcClient deliverAuthenticateRequest:request withResultHandler:^(id result, NSError *error) {
                calls++; gotResult = result; gotError = error; dispatch_semaphore_signal(done);
            }];
            CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
            usleep(100000);
            CHECK(calls == 1 && serverCalls == 1 && originalDeliverCalls == 0 && !gotError);
            CHECK([gotResult isKindOfClass:AMSAuthenticateResult.class] && [((AMSAuthenticateResult *)gotResult).tag isEqual:@"storeuid:REQ-42"]);
        } else if ([mode isEqual:@"present-ok"]) {
            serverMode = @"ok";
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            __block id gotResult = nil; __block NSError *gotError = nil; __block int calls = 0;
            [uiClient presentAuthenticateRequest:request withResultHandler:^(id result, NSError *error) {
                calls++; gotResult = result; gotError = error; dispatch_semaphore_signal(done);
            }];
            CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
            usleep(100000);
            CHECK(calls == 1 && serverCalls == 1 && originalPresentCalls == 0 && !gotError);
            CHECK([gotResult isKindOfClass:AMSAuthenticateResult.class] && [((AMSAuthenticateResult *)gotResult).tag isEqual:@"storeuid:REQ-42"]);
        } else if ([mode isEqual:@"remote-error"]) {
            serverMode = @"error";
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            __block id gotResult = nil; __block NSError *gotError = nil; __block int calls = 0;
            [xpcClient deliverAuthenticateRequest:request withResultHandler:^(id result, NSError *error) {
                calls++; gotResult = result; gotError = error; dispatch_semaphore_signal(done);
            }];
            CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
            usleep(100000);
            CHECK(calls == 1 && serverCalls == 1 && !gotResult && [gotError.domain isEqual:@"FixtureStoreUID"] && gotError.code == 307);
        } else if ([mode isEqual:@"invalidate"]) {
            serverMode = @"invalidate";
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            __block id gotResult = nil; __block NSError *gotError = nil; __block int calls = 0;
            [xpcClient deliverAuthenticateRequest:request withResultHandler:^(id result, NSError *error) {
                calls++; gotResult = result; gotError = error; dispatch_semaphore_signal(done);
            }];
            CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
            usleep(200000);
            CHECK(calls == 1 && !gotResult && gotError != nil);
        } else if ([mode isEqual:@"disabled"] || [mode isEqual:@"store-off"]) {
            __block id gotResult = nil;
            [xpcClient deliverAuthenticateRequest:request withResultHandler:^(id result, NSError *error) {
                (void)error; gotResult = result;
            }];
            CHECK(originalDeliverCalls == 1 && serverCalls == 0 && [gotResult isEqual:@"original-deliver"]);
            [uiClient presentAuthenticateRequest:request withResultHandler:^(id result, NSError *error) {
                (void)error; gotResult = result;
            }];
            CHECK(originalPresentCalls == 1 && serverCalls == 0 && [gotResult isEqual:@"original-present"]);
        } else if ([mode isEqual:@"non-request"]) {
            __block id gotResult = nil;
            [xpcClient deliverAuthenticateRequest:@"not-a-request" withResultHandler:^(id result, NSError *error) {
                (void)error; gotResult = result;
            }];
            CHECK(originalDeliverCalls == 1 && serverCalls == 0 && [gotResult isEqual:@"original-deliver"]);
            [xpcClient deliverAuthenticateRequest:nil withResultHandler:^(id result, NSError *error) {
                (void)error; gotResult = result;
            }];
            CHECK(originalDeliverCalls == 2 && serverCalls == 0);
        } else {
            return 64;
        }

        struct stat st;
        CHECK(!lstat(logPath, &st) && S_ISREG(st.st_mode) && (st.st_mode & 0777) == 0600);
        NSString *logText = [NSString stringWithContentsOfFile:@(logPath) encoding:NSUTF8StringEncoding error:nil];
        CHECK([logText containsString:@"\"event\":\"installed\""]);
        if ([mode isEqual:@"deliver-ok"] || [mode isEqual:@"present-ok"]) {
            CHECK([logText containsString:@"\"event\":\"redirect-begin\""]);
            CHECK([logText containsString:@"\"event\":\"redirect-ok\""]);
        } else if ([mode isEqual:@"remote-error"] || [mode isEqual:@"invalidate"]) {
            CHECK([logText containsString:@"\"event\":\"redirect-begin\""]);
            CHECK([logText containsString:@"\"event\":\"redirect-error\""]);
        }
        [listener invalidate];
        puts("PASS appstoreagent auth redirector");
        return 0;
#endif
    }
}
