// Actual adapter source, fixture-only provider protocol and native AMS objects.
// No Apple endpoints, credentials, certificates, CoreADI or account database.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static NSString *fixtureMode;
static NSURLRequest *capturedRequest;
static NSUInteger nativePerformCalls, nativeHeadersCalls, timedWaitCalls, cancelCalls;
static BOOL nativeCreateSawClientData;
static dispatch_semaphore_t networkReached;

static NSData *clientFixture(void) { return [@"client-data-fixture" dataUsingEncoding:NSUTF8StringEncoding]; }
static NSData *trustFixture(void) { return [@"0123456789abcdef" dataUsingEncoding:NSUTF8StringEncoding]; }
static NSData *settingFixture(void) { return [@"verified-setting-fixture" dataUsingEncoding:NSUTF8StringEncoding]; }
static NSString *guidFixture(void) { return @"A1B2C3D4E5F6"; }

@interface AMSBinaryPromise : NSObject
@property(nonatomic,strong) NSCondition *condition;
@property(nonatomic) BOOL done;
@property(nonatomic) BOOL success;
@property(nonatomic,strong) NSError *failure;
@property(nonatomic) BOOL fixtureCancelled;
- (BOOL)finishWithSuccess:(BOOL)success error:(id)error;
- (void)cancel;
- (id)backingPromise;
- (BOOL)isCancelled;
- (BOOL)fixtureWait;
@end
@implementation AMSBinaryPromise
- (instancetype)init { if ((self=[super init])) _condition=[NSCondition new]; return self; }
- (BOOL)finishWithSuccess:(BOOL)success error:(id)error {
    [self.condition lock];
    if (self.done) { [self.condition unlock]; return NO; }
    self.success=success; self.failure=error; self.done=YES;
    [self.condition broadcast]; [self.condition unlock]; return YES;
}
- (void)cancel { cancelCalls++; self.fixtureCancelled=YES; [self finishWithSuccess:NO error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]]; }
- (id)backingPromise { return self; }
- (BOOL)isCancelled { return self.fixtureCancelled; }
- (BOOL)fixtureWait {
    NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:3];
    [self.condition lock];
    while (!self.done && [self.condition waitUntilDate:limit]) {}
    BOOL done=self.done; [self.condition unlock]; return done;
}
@end

@interface VMFixtureResult : NSObject
@property(nonatomic,strong) id object;
@end
@implementation VMFixtureResult @end

@interface VMFixturePending : NSObject
- (id)resultWithError:(NSError **)error;
- (id)resultWithTimeout:(double)timeout error:(NSError **)error;
- (void)cancel;
@end
@implementation VMFixturePending
- (id)fixtureResult:(NSError **)error {
    if ([fixtureMode isEqual:@"caller-cancel"]) usleep(200000);
    if ([fixtureMode isEqual:@"network-error"]) {
        if (error) *error=[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
        return nil;
    }
    if ([fixtureMode isEqual:@"network-cancel"] || [fixtureMode isEqual:@"network-timeout"]) {
        if (error) *error=[NSError errorWithDomain:NSURLErrorDomain
            code:[fixtureMode isEqual:@"network-cancel"]?NSURLErrorCancelled:NSURLErrorTimedOut userInfo:nil];
        return nil;
    }
    VMFixtureResult *result=[VMFixtureResult new];
    if ([fixtureMode isEqual:@"invalid-response"]) result.object=@[];
    else if ([fixtureMode isEqual:@"missing-finish-field"]) result.object=@{@"transportKey":[trustFixture() base64EncodedStringWithOptions:0]};
    else result.object=@{@"transportKey":[trustFixture() base64EncodedStringWithOptions:0],
                         @"settingInfo":[settingFixture() base64EncodedStringWithOptions:0],
                         @"serverMetadata":@"preserved-fixture"};
    return result;
}
- (id)resultWithError:(NSError **)error { return [self fixtureResult:error]; }
- (id)resultWithTimeout:(double)timeout error:(NSError **)error {
    timedWaitCalls++;
    if (!(timeout>0 && timeout<=120)) {
        if (error) *error=[NSError errorWithDomain:@"FixtureTimeout" code:1 userInfo:nil];
        return nil;
    }
    return [self fixtureResult:error];
}
- (void)cancel { cancelCalls++; }
@end

@interface AMSURLSession : NSObject
+ (instancetype)defaultSession;
- (id)dataTaskPromiseWithRequest:(id)request;
@end
@implementation AMSURLSession
+ (instancetype)defaultSession { return [self new]; }
- (id)dataTaskPromiseWithRequest:(id)request {
    capturedRequest=request; dispatch_semaphore_signal(networkReached);
    return [VMFixturePending new];
}
@end

static NSMutableURLRequest *nativeRequest(NSData *clientData, BOOL form) {
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:@"https://store-fixture.invalid/auth/v1/otp/1.5/finish?opaque=keep"]
        cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:19];
    request.HTTPMethod=@"POST";
    [request setValue:@"native-account-metadata-fixture" forHTTPHeaderField:@"X-Native-Metadata"];
    [request setValue:@"session-fixture" forHTTPHeaderField:@"Cookie"];
    [request setValue:@"999" forHTTPHeaderField:@"Content-Length"];
    [request setValue:form?@"application/x-www-form-urlencoded; charset=utf-8":@"application/x-apple-plist"
        forHTTPHeaderField:@"Content-Type"];
    [NSURLProtocol setProperty:@"keep-property-fixture" forKey:@"FixtureNativeProperty" inRequest:request];
    if (form) {
        // Repeated/unrelated fields, escaped base64 '+/= ', escaped GUID and
        // empty fields are intentional: a GUID update must not re-encode them.
        NSString *body=@"clientData=Y2xpZW50LWRhdGEtZml4dHVyZQ%3D%3D&guid=OLD%30GUID0000&keep=a%2Bb%3Dc&duplicate=one&duplicate=two&empty=";
        request.HTTPBody=[body dataUsingEncoding:NSUTF8StringEncoding];
    } else request.HTTPBody=[NSPropertyListSerialization dataWithPropertyList:
        @{@"clientData":[clientData base64EncodedStringWithOptions:0], @"guid":@"OLD0GUID0000",
          @"keep":@"native-fixture", @"nested":@{@"value":@7}}
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return request;
}

@interface AMSAnisetteProvisionTask : NSObject
@property(nonatomic) long long type;
@property(nonatomic,strong) id data;
- (id)performProvisioning;
- (id)_createFinishProvisioningRequestWithClientData:(id)data error:(NSError **)error;
@end
@implementation AMSAnisetteProvisionTask
- (id)performProvisioning { nativePerformCalls++; return @"native-perform-sentinel"; }
- (id)_createFinishProvisioningRequestWithClientData:(id)data error:(NSError **)error {
    nativeCreateSawClientData=[data isEqual:clientFixture()];
    if ([fixtureMode isEqual:@"native-create-error"]) {
        if (error) *error=[NSError errorWithDomain:@"FixtureNative" code:71 userInfo:nil]; return nil;
    }
    return nativeRequest(data,[fixtureMode isEqual:@"form-success"]);
}
@end

@interface AMSAnisette : NSObject
+ (id)_headersForRequest:(id)request account:(id)account type:(long long)type;
@end
@implementation AMSAnisette
+ (id)_headersForRequest:(id)request account:(id)account type:(long long)type {
    (void)request;(void)account;(void)type;nativeHeadersCalls++;return @{@"native-sentinel":@YES};
}
@end

static const char *fixtureGetprogname(void) { return "ams-store-test"; }
static void fixtureRegisterImage(void (*callback)(const struct mach_header *, intptr_t)) { (void)callback; }
#define getprogname fixtureGetprogname
#define _dyld_register_func_for_add_image fixtureRegisterImage
#include "../../vz/guest/AMSStoreCompat.m"
#undef _dyld_register_func_for_add_image
#undef getprogname

static int failures;
#define CHECK(condition,label) do { if (!(condition)) { fprintf(stderr,"FAIL %s\n",label); failures++; } } while(0)
static void enable(BOOL yes) {
    setenv("VM_INDEPENDENT_IDENTITY",yes?"1":"0",1);
    setenv("VM_STORE_IDENTITY",yes?"1":"0",1);
}
static void originals(void) {
    originalPerformProvisioning=method_getImplementation(class_getInstanceMethod(AMSAnisetteProvisionTask.class,@selector(performProvisioning)));
    originalStoreHeaders=method_getImplementation(class_getClassMethod(AMSAnisette.class,@selector(_headersForRequest:account:type:)));
}
static void checkRequest(BOOL form) {
    NSURLRequest *original=nativeRequest(clientFixture(),form);
    NSError *error=nil;
    NSURLRequest *changed=VMStoreRequestWithGUID(original,guidFixture(),&error);
    CHECK(changed && !error,"request-accepted");
    if (!changed) return;
    CHECK([changed.URL isEqual:original.URL],"native-url-and-query-preserved");
    CHECK([changed.HTTPMethod isEqual:original.HTTPMethod],"native-method-preserved");
    CHECK([changed valueForHTTPHeaderField:@"X-Native-Metadata"] &&
          [[changed valueForHTTPHeaderField:@"Cookie"] isEqual:@"session-fixture"],"native-account-headers-preserved");
    CHECK([[changed valueForHTTPHeaderField:@"Content-Type"] isEqual:[original valueForHTTPHeaderField:@"Content-Type"]],"native-content-type-preserved");
    CHECK(changed.cachePolicy==original.cachePolicy && changed.timeoutInterval==original.timeoutInterval,"native-request-policy-preserved");
    CHECK([[NSURLProtocol propertyForKey:@"FixtureNativeProperty" inRequest:changed] isEqual:@"keep-property-fixture"],"native-protocol-metadata-preserved");
    CHECK(![changed valueForHTTPHeaderField:@"Content-Length"],"stale-body-length-removed");
    if (form) {
        NSString *body=[[NSString alloc]initWithData:changed.HTTPBody encoding:NSUTF8StringEncoding];
        CHECK([body isEqual:@"clientData=Y2xpZW50LWRhdGEtZml4dHVyZQ%3D%3D&guid=A1B2C3D4E5F6&keep=a%2Bb%3Dc&duplicate=one&duplicate=two&empty="],"form-only-guid-changed");
    } else {
        NSDictionary *body=[NSPropertyListSerialization propertyListWithData:changed.HTTPBody options:0 format:nil error:nil];
        CHECK([body[@"guid"] isEqual:guidFixture()] &&
              [body[@"clientData"] isEqual:[clientFixture() base64EncodedStringWithOptions:0]] &&
              [body[@"nested"] isEqual:@{@"value":@7}],"plist-client-and-unrelated-fields-preserved");
    }
    CHECK(![changed.HTTPBody isEqual:original.HTTPBody],"input-not-mutated-new-body");
}
static void invalidRequestChecks(void) {
    NSArray *forms=@[@"clientData=abc&guid", @"clientData=abc&guid=old&guid=other",
                    @"guid=old&clientData=one&clientData=two", @"guid=old&clientData=",
                    @"clientData=abc&keep=value"];
    for(NSString *form in forms) {
        NSMutableURLRequest *request=nativeRequest(clientFixture(),YES);
        request.HTTPBody=[form dataUsingEncoding:NSUTF8StringEncoding];
        NSData *before=request.HTTPBody;NSError *error=nil;
        @try {
            CHECK(!VMStoreRequestWithGUID(request,guidFixture(),&error) && error.code==4,
                  "malformed-form-fails-with-error");
        } @catch(__unused NSException *exception) {
            CHECK(NO,"malformed-form-must-not-raise");
        }
        CHECK([request.HTTPBody isEqual:before],"malformed-form-input-preserved");
    }
    NSError *error=nil;
    CHECK(!VMStoreRequestWithGUID(@"not-request",guidFixture(),&error)&&error.code==4,"wrong-request-type-rejected");
    error=nil;
    CHECK(!VMStoreRequestWithGUID(nativeRequest(clientFixture(),NO),@"!!!!!!!!!!!!",&error)&&error.code==4,"nonhex-guid-rejected");
}
static void plistFormatChecks(void) {
    for(NSNumber *kind in @[@(NSPropertyListBinaryFormat_v1_0),@(NSPropertyListXMLFormat_v1_0)]) {
        NSMutableURLRequest *request=nativeRequest(clientFixture(),NO);
        request.HTTPBody=[NSPropertyListSerialization dataWithPropertyList:
            @{@"clientData":[clientFixture() base64EncodedStringWithOptions:0],@"guid":@"OLD0GUID0000",@"keep":@"fixture"}
            format:kind.unsignedIntegerValue options:0 error:nil];
        NSData *before=request.HTTPBody;NSError *error=nil;
        NSURLRequest *result=VMStoreRequestWithGUID(request,guidFixture(),&error);
        NSPropertyListFormat actual=0;
        NSDictionary *parameters=result?[NSPropertyListSerialization propertyListWithData:result.HTTPBody options:0 format:&actual error:nil]:nil;
        CHECK(result && !error && actual==kind.unsignedIntegerValue,"native-plist-format-preserved");
        CHECK([parameters[@"clientData"] isEqual:[clientFixture() base64EncodedStringWithOptions:0]] &&
              [parameters[@"keep"] isEqual:@"fixture"] && [parameters[@"guid"] isEqual:guidFixture()],"native-plist-data-preserved");
        CHECK([request.HTTPBody isEqual:before],"original-plist-body-not-mutated");
    }
}
static void escapedFormChecks(void) {
    NSMutableURLRequest *request=nativeRequest(clientFixture(),YES);
    NSString *before=@"clientData=a%2Bb%3D&g%75id=OLD0GUID0000&keep=%2F%2B%3D&dup=1&dup=2&empty=";
    request.HTTPBody=[before dataUsingEncoding:NSUTF8StringEncoding];
    NSError *error=nil;NSURLRequest *result=VMStoreRequestWithGUID(request,guidFixture(),&error);
    NSString *body=result?[[NSString alloc]initWithData:result.HTTPBody encoding:NSUTF8StringEncoding]:nil;
    CHECK(result && !error,"encoded-guid-key-accepted");
    CHECK([body isEqual:@"clientData=a%2Bb%3D&g%75id=A1B2C3D4E5F6&keep=%2F%2B%3D&dup=1&dup=2&empty="],"escaped-form-only-guid-value-changed");
    CHECK([request.HTTPBody isEqual:[before dataUsingEncoding:NSUTF8StringEncoding]],"escaped-form-original-unmodified");
}
static void gateChecks(void) {
    originals(); AMSAnisetteProvisionTask *task=[AMSAnisetteProvisionTask new];task.type=2;
    enable(NO);
    CHECK([VMStorePerformProvisioning(task,@selector(performProvisioning)) isEqual:@"native-perform-sentinel"],"disabled-perform-native");
    CHECK([VMStoreHeaders(AMSAnisette.class,@selector(_headersForRequest:account:type:),nil,nil,2)[@"native-sentinel"] boolValue],"disabled-header-native");
    enable(YES);task.type=1;
    CHECK([VMStorePerformProvisioning(task,@selector(performProvisioning)) isEqual:@"native-perform-sentinel"],"non2-perform-native");
    CHECK([VMStoreHeaders(AMSAnisette.class,@selector(_headersForRequest:account:type:),nil,nil,1)[@"native-sentinel"] boolValue],"non2-header-native");
    CHECK(nativePerformCalls==2 && nativeHeadersCalls==2,"native-passthrough-call-count");
}
static void installChecks(void) {
    enable(YES);
    dispatch_apply(32,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^(size_t index){(void)index;VMInstallStoreAdapter();});
    CHECK(method_getImplementation(class_getClassMethod(AMSAnisette.class,@selector(_headersForRequest:account:type:)))==(IMP)VMStoreHeaders,"class-method-installed");
    CHECK(method_getImplementation(class_getInstanceMethod(AMSAnisetteProvisionTask.class,@selector(performProvisioning)))==(IMP)VMStorePerformProvisioning,"instance-method-installed");
    CHECK(originalStoreHeaders && originalStoreHeaders!=(IMP)VMStoreHeaders,"original-header-not-self");
    CHECK(originalPerformProvisioning && originalPerformProvisioning!=(IMP)VMStorePerformProvisioning,"original-perform-not-self");
}
static void provisionChecks(BOOL expectedSuccess, BOOL replay) {
    originals();enable(YES);
    unsigned attempts=replay?2:1;
    for(unsigned index=0;index<attempts;index++) {
        AMSAnisetteProvisionTask *task=[AMSAnisetteProvisionTask new];task.type=2;
        task.data=[@"server-challenge-fixture" dataUsingEncoding:NSUTF8StringEncoding];
        if ([fixtureMode isEqual:@"invalid-challenge"])task.data=@"invalid-type";
        AMSBinaryPromise *promise=VMStorePerformProvisioning(task,@selector(performProvisioning));
        if ([fixtureMode isEqual:@"caller-cancel"]) {
            CHECK(!dispatch_semaphore_wait(networkReached,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC)),"caller-cancel-after-real-request-start");
            [promise cancel];
            usleep(400000); // Let the mock network finish; F must remain suppressed.
        }
        CHECK([promise isKindOfClass:AMSBinaryPromise.class] && [promise fixtureWait],"operation-completes-bounded");
        BOOL expected=expectedSuccess && (!replay || !index);
        CHECK(promise.success==expected,"success-only-after-provider-finish");
        CHECK(expected ? promise.failure==nil : promise.failure!=nil,"failure-error-preserved");
        if ([fixtureMode isEqual:@"network-error"])
            CHECK([promise.failure.domain isEqual:NSURLErrorDomain] && promise.failure.code==NSURLErrorNotConnectedToInternet,"native-network-error-domain-code-preserved");
        if ([fixtureMode isEqual:@"native-create-error"])
            CHECK([promise.failure.domain isEqual:@"FixtureNative"] && promise.failure.code==71,"native-create-error-domain-code-preserved");
    }
    CHECK(nativePerformCalls==0,"sdk-handle-never-sent-to-native-perform-cleanup");
    if (expectedSuccess) {
        CHECK(nativeCreateSawClientData,"provider-clientdata-to-native-encoder");
        CHECK(capturedRequest!=nil,"native-network-called");
        CHECK([capturedRequest.URL.host isEqual:@"store-fixture.invalid"],"fixture-native-url-preserved");
    }
    if ([fixtureMode isEqual:@"network-timeout"])CHECK(timedWaitCalls>0,"uses-native-bounded-promise-wait");
}
static void headerChecks(BOOL expected) {
    originals();enable(YES);
    NSDictionary *headers=VMStoreHeaders(AMSAnisette.class,@selector(_headersForRequest:account:type:),nil,nil,2);
    CHECK(expected ? headers.count==2 : headers==nil,"store-headers-valid-or-fail-closed");
    if(expected)CHECK([headers[@"X-Apple-AMD-M"] length]==80 && [headers[@"X-Apple-AMD"] length]==32,"store-header-lengths");
    CHECK(nativeHeadersCalls==0,"no-borrowed-native-header-fallback");
}
int main(int argc,const char **argv) { @autoreleasepool {
    if(argc!=2)return 64;fixtureMode=@(argv[1]);
    networkReached=dispatch_semaphore_create(0);
    // Consume shared header helpers so strict -Wunused-function checks apply
    // to the actual adapter translation unit without broad warning suppression.
    (void)&VMIdentityPayload;(void)&VMIdentityAnisette;(void)&VMIdentityMergeHeaders;
    if([fixtureMode isEqual:@"plist-request"])checkRequest(NO);
    else if([fixtureMode isEqual:@"form-request"])checkRequest(YES);
    else if([fixtureMode isEqual:@"invalid-request"])invalidRequestChecks();
    else if([fixtureMode isEqual:@"plist-formats"])plistFormatChecks();
    else if([fixtureMode isEqual:@"encoded-form"])escapedFormChecks();
    else if([fixtureMode isEqual:@"gates"])gateChecks();
    else if([fixtureMode isEqual:@"install-race"])installChecks();
    else if([fixtureMode isEqual:@"headers"])headerChecks(YES);
    else if([fixtureMode isEqual:@"bad-headers"])headerChecks(NO);
    else provisionChecks([fixtureMode isEqual:@"success"] || [fixtureMode isEqual:@"form-success"] || [fixtureMode isEqual:@"replay"],[fixtureMode isEqual:@"replay"]);
    puts(failures?"FAIL actual-source fixture checks":"PASS actual-source fixture checks; no Apple authentication performed");
    return failures?1:0;
} }
