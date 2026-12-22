// Native Apple plugin code plus fake encoder/options. No account, credential,
// networking, preference write, process hook, or system service operation.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <stdio.h>
@interface VMOptions : NSObject
@property(nonatomic, strong) NSDictionary *HTTPHeaders;
- (BOOL)ignoreAccountConversion;
- (NSString *)userAgent;
- (NSString *)userAgentSuffix;
@end
@implementation VMOptions
- (BOOL)ignoreAccountConversion { return NO; }
- (NSString *)userAgent { return nil; }
- (NSString *)userAgentSuffix { return nil; }
@end
@interface VMPromise : NSObject
@property(nonatomic, strong) NSMutableURLRequest *request;
- (id)thenWithBlock:(id (^)(id))block;
@end
@implementation VMPromise
- (id)thenWithBlock:(id (^)(id))block { return block(self.request); }
@end
@interface VMEncoder : NSObject
@property(nonatomic, strong) VMPromise *promise;
@property(nonatomic) NSUInteger calls;
- (void)setAccount:(id)account;
- (id)requestWithMethod:(NSInteger)method bagURL:(id)url parameters:(id)parameters;
@end
@implementation VMEncoder
- (void)setAccount:(id)account { if (account) abort(); }
- (id)requestWithMethod:(NSInteger)method bagURL:(id)url parameters:(id)parameters {
    (void)url; (void)parameters; if (method != 4) abort(); self.calls++; return self.promise;
}
@end
@interface VMAccountStoreCapture : NSObject
@property(nonatomic, strong) NSDictionary *capturedOptions;
@property(nonatomic) NSUInteger calls;
- (void)verifyCredentialsForAccount:(id)account options:(NSDictionary *)options completion:(id)completion;
@end
@implementation VMAccountStoreCapture
- (void)verifyCredentialsForAccount:(id)account options:(NSDictionary *)options completion:(id)completion {
    if (account) abort(); (void)completion; self.capturedOptions = options; self.calls++;
}
@end
static VMAccountStoreCapture *fixtureStore;
static id VMGetStore(id object, SEL selector) { (void)object; (void)selector; return fixtureStore; }
static id fixtureOptions;
static id VMGetOptions(id object, SEL selector) { (void)object; (void)selector; return fixtureOptions; }
static id VMParameters(id object, SEL selector, id account) { (void)object; (void)selector; if (account) abort(); return @{}; }
static BOOL runCase(NSDictionary *headers, NSMutableURLRequest **output) {
    Class optionsClass = objc_getClass("AMSAuthenticateOptions");
    SEL legacy = sel_registerName("initWithLegacyOptionsDictionary:");
    Method initializer = class_getInstanceMethod(optionsClass, legacy);
    if (!initializer || strcmp(method_getTypeEncoding(initializer), "@24@0:8@16")) return NO;
    fixtureOptions = ((id (*)(id, SEL, id))objc_msgSend)([optionsClass alloc], legacy,
        @{@"SSAccountStoreAuthKitHTTPHeadersKey":headers});
    Class superclass = objc_getClass("AMSVerifyCredentialsTask");
    Class cls = objc_getClass("VMNativeRequestFixture");
    if (!cls) { cls = objc_allocateClassPair(superclass, "VMNativeRequestFixture", 0);
        class_addMethod(cls, sel_registerName("options"), (IMP)VMGetOptions, "@16@0:8");
        class_addMethod(cls, sel_registerName("_createAuthenticateRequestParametersForAccount:"), (IMP)VMParameters, "@24@0:8@16");
        objc_registerClassPair(cls); }
    // Allocate without the authentication initializer. Only the overridden
    // accessors above are accessed by this isolated request-construction path.
    id task = [cls alloc];
    VMEncoder *encoder = [VMEncoder new]; encoder.promise = [VMPromise new];
    encoder.promise.request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://example.invalid/no-network"]];
    SEL selector = sel_registerName("_createAuthenticateRequestForAccount:URL:requestEncoder:");
    Method method = class_getInstanceMethod(superclass, selector);
    if (!method || strcmp(method_getTypeEncoding(method), "@40@0:8@16@24@32")) return NO;
    id result = ((id (*)(id, SEL, id, id, id))objc_msgSend)(task, selector, nil, nil, encoder);
    *output = encoder.promise.request;
    return result && encoder.calls == 1;
}
static BOOL nativeAccountStoreOptionsPreserved(NSDictionary *headers) {
    Class optionsClass = objc_getClass("AMSAuthenticateOptions");
    fixtureOptions = ((id (*)(id, SEL, id))objc_msgSend)([optionsClass alloc],
        sel_registerName("initWithLegacyOptionsDictionary:"), @{@"SSAccountStoreAuthKitHTTPHeadersKey":headers});
    Class superclass = objc_getClass("AMSAuthenticateTask");
    SEL selector = sel_registerName("_performAuthenticationUsingAccount:credentialSource:");
    Method method = class_getInstanceMethod(superclass, selector);
    if (!method || strcmp(method_getTypeEncoding(method), "@32@0:8@16Q24")) return NO;
    Class cls = objc_allocateClassPair(superclass, "VMNativeAccountStoreFixture", 0);
    if (!cls) return NO;
    class_addMethod(cls, sel_registerName("options"), (IMP)VMGetOptions, "@16@0:8");
    class_addMethod(cls, sel_registerName("accountStore"), (IMP)VMGetStore, "@16@0:8");
    objc_registerClassPair(cls);
    fixtureStore = [VMAccountStoreCapture new];
    // Only the native conversion to optionsDictionary is exercised. The fake
    // store captures the request and never invokes authentication completion.
    id promise = ((id (*)(id, SEL, id, unsigned long long))objc_msgSend)([cls alloc], selector, nil, 0);
    return promise && fixtureStore.calls == 1 &&
        [fixtureStore.capturedOptions[@"AMSAuthenticateOptionsHTTPHeadersKey"] isEqual:headers];
}
int main(void) { @autoreleasepool {
    dlopen("/System/Library/Accounts/Authentication/AMSAccountAuthenticationPlugin.bundle/Contents/MacOS/AMSAccountAuthenticationPlugin", RTLD_LAZY | RTLD_LOCAL);
    NSMutableURLRequest *request = nil;
    BOOL executed = runCase(@{@"X-VirtualMac-Fixture":@"synthetic-no-secrets"}, &request);
    BOOL kept = [[request valueForHTTPHeaderField:@"X-VirtualMac-Fixture"] isEqual:@"synthetic-no-secrets"];
    NSMutableURLRequest *invalidRequest = nil;
    BOOL badInputHandled = runCase(@{@"X-VirtualMac-Fixture":@123}, &invalidRequest) &&
        [invalidRequest valueForHTTPHeaderField:@"X-VirtualMac-Fixture"] == nil;
    Class optionsClass = objc_getClass("AMSAuthenticateOptions");
    id options = ((id (*)(id, SEL, id))objc_msgSend)([optionsClass alloc],
        sel_registerName("initWithLegacyOptionsDictionary:"),
        @{@"SSAccountStoreAuthKitHTTPHeadersKey":@{@"X-VirtualMac-Fixture":@"synthetic-no-secrets"}});
    NSError *error = nil;
    NSData *encoded = [NSKeyedArchiver archivedDataWithRootObject:options requiringSecureCoding:YES error:&error];
    id decoded = encoded ? [NSKeyedUnarchiver unarchivedObjectOfClass:optionsClass fromData:encoded error:&error] : nil;
    NSDictionary *decodedHeaders = decoded ? ((id (*)(id, SEL))objc_msgSend)(decoded, sel_registerName("HTTPHeaders")) : nil;
    BOOL archivePreserved = !error && [decodedHeaders[@"X-VirtualMac-Fixture"] isEqual:@"synthetic-no-secrets"];
    BOOL storeOptions = nativeAccountStoreOptionsPreserved(@{@"X-VirtualMac-Fixture":@"synthetic-no-secrets"});
    NSDictionary *report = @{@"nativeAccountStoreOptionsPreserved":@(storeOptions),
        @"nativeRequestConstructorExecuted":@(executed),
        @"legacyOptionsAndRequestPreserved":@(kept), @"secureArchivePreservedHeaders":@(archivePreserved),
        @"invalidHeaderRejected":@(badInputHandled), @"nativeAuthenticationResultBridgeProven":@NO, @"syntheticHeaderPreserved":@(kept),
        @"networkRequests":@0, @"accountObjectsCreated":@0, @"credentialsRead":@0, @"systemProcessesModified":@0};
    NSData *json = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];
    fwrite(json.bytes, 1, json.length, stdout); puts(""); return executed && kept && archivePreserved && badInputHandled && storeOptions ? 0 : 1;
}}
