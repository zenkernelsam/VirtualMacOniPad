// Verifies wire-level NSSecureCoding compatibility between
// AMSAppStoreAgentCompat.h and real Apple AppleMediaServices.framework +
// StoreFoundation.framework (ISUIService / ASDNotificationCenterDialogObserver)
// over an anonymous self-owned NSXPCListener. No live services, accounts,
// credentials, or networking are touched.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <stdio.h>
#import "../../vz/guest/AMSAppStoreAgentCompat.h"

static NSXPCListenerEndpoint *nativeEndpoint;

@interface VMNativeStoreUIDService : NSObject <VMStoreUIDAuthProxy>
@property(nonatomic, strong) NSDictionary *receivedHeaders;
@property(nonatomic, copy) NSString *receivedLogKey;
@property(nonatomic) BOOL returnError;
@end
@implementation VMNativeStoreUIDService
- (void)handleAuthenticateRequest:(id)request
                    resultHandler:(void (^)(id result, NSError *error))resultHandler {
    id options = ((id (*)(id, SEL))objc_msgSend)(request, sel_registerName("options"));
    self.receivedHeaders = ((id (*)(id, SEL))objc_msgSend)(options, sel_registerName("HTTPHeaders"));
    self.receivedLogKey = ((id (*)(id, SEL))objc_msgSend)(request, sel_registerName("logKey"));
    if (self.returnError) {
        resultHandler(nil, [NSError errorWithDomain:@"VMNativeXPCFixture" code:43004 userInfo:nil]);
        return;
    }
    Class resultClass = NSClassFromString(@"AMSAuthenticateResult");
    id result = ((id (*)(id, SEL, id))objc_msgSend)([resultClass alloc],
        sel_registerName("initWithAccount:"), nil);
    resultHandler(result, nil);
}
@end

@interface VMNativeStoreUIDDelegate : NSObject <NSXPCListenerDelegate>
@property(nonatomic, strong) VMNativeStoreUIDService *service;
@property(nonatomic, strong) NSXPCInterface *exportedInterface;
@end
@implementation VMNativeStoreUIDDelegate
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
    (void)listener;
    connection.exportedInterface = self.exportedInterface;
    connection.exportedObject = self.service;
    [connection resume];
    return YES;
}
@end

static NSXPCConnection *VMNativeMakeConnection(void) {
    return [[NSXPCConnection alloc] initWithListenerEndpoint:nativeEndpoint];
}

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #x); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        CHECK(dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY | RTLD_LOCAL));
        CHECK(dlopen("/System/Library/PrivateFrameworks/StoreFoundation.framework/StoreFoundation", RTLD_LAZY | RTLD_LOCAL));
        Protocol *isuProtocol = objc_getProtocol("ISUIService");
        CHECK(isuProtocol != NULL);
        NSXPCInterface *serverInterface = [NSXPCInterface interfaceWithProtocol:isuProtocol];
        CHECK(serverInterface != nil);

        NSXPCListener *listener = [NSXPCListener anonymousListener];
        VMNativeStoreUIDDelegate *delegate = [VMNativeStoreUIDDelegate new];
        delegate.service = [VMNativeStoreUIDService new];
        delegate.exportedInterface = serverInterface;
        listener.delegate = delegate;
        [listener resume];
        nativeEndpoint = listener.endpoint;
        vmAppStoreAgentConnectionFactory = VMNativeMakeConnection;

        Class optionsClass = NSClassFromString(@"AMSAuthenticateOptions");
        Class requestClass = NSClassFromString(@"AMSAuthenticateRequest");
        Class resultClass = NSClassFromString(@"AMSAuthenticateResult");
        CHECK(optionsClass && requestClass && resultClass);

        id options = [optionsClass new];
        ((void (*)(id, SEL, id))objc_msgSend)(options, sel_registerName("setHTTPHeaders:"),
            @{@"X-Fixture-Header": @"synthetic-value"});
        id request = ((id (*)(id, SEL, id, id))objc_msgSend)([requestClass alloc],
            sel_registerName("initWithAccount:options:"), nil, options);
        ((void (*)(id, SEL, id))objc_msgSend)(request, sel_registerName("setLogKey:"), @"NATIVE-WIRE-1");

        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block id gotResult = nil; __block NSError *gotError = nil;
        CHECK(VMAppStoreAgentForwardToStoreUID(request, ^(id result, NSError *error) {
            gotResult = result; gotError = error; dispatch_semaphore_signal(done);
        }));
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
        CHECK(!gotError && [gotResult isKindOfClass:resultClass]);
        CHECK([delegate.service.receivedLogKey isEqual:@"NATIVE-WIRE-1"]);
        CHECK([delegate.service.receivedHeaders[@"X-Fixture-Header"] isEqual:@"synthetic-value"]);

        delegate.service.returnError = YES;
        gotResult = nil; gotError = nil;
        CHECK(VMAppStoreAgentForwardToStoreUID(request, ^(id result, NSError *error) {
            gotResult = result; gotError = error; dispatch_semaphore_signal(done);
        }));
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)));
        CHECK(!gotResult && [gotError.domain isEqual:@"VMNativeXPCFixture"] && gotError.code == 43004);

        [listener invalidate];
        puts("PASS native Apple AMSAuthenticateRequest/AMSAuthenticateResult over ISUIService NSXPCInterface");
        return 0;
    }
}
