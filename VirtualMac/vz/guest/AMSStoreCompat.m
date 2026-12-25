// Independent media ADI adapter. GrandSlam/iCloud and Store/type-2 use
// distinct profiles. Never return a borrowed MID, invented success or keybag.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "IndependentIdentityClient.h"
#import "StoreProcessPolicy.h"
#import "AMSStoreClientCompat.h"
#import "AMSAppStoreAgentCompat.h"
#include <mach-o/dyld.h>
#include <pthread.h>
#include <math.h>
#include <dlfcn.h>
#include <libproc.h>
#include <sys/sysctl.h>

static BOOL VMStoreEnabled(void) {
    const char *value = getenv("VM_STORE_IDENTITY");
    return value && !strcmp(value,"1") && VMIndependentEnabled();
}

static NSDictionary *VMStorePayload(NSError **error) {
    // Shared authenticated server; S reads an existing Store profile only.
    return VMIdentityPayloadForOperation('S',error);
}

static IMP originalStoreHeaders;
static IMP originalPerformProvisioning;
static NSError *VMStoreError(NSInteger code, NSString *description) {
    return [NSError errorWithDomain:@"VirtualMacStoreIdentity" code:code
        userInfo:@{NSLocalizedDescriptionKey:description}];
}
static id VMCall0(id object, const char *selector) {
    return ((id(*)(id,SEL))objc_msgSend)(object,sel_registerName(selector));
}
static long long VMStoreType(id task) {
    return ((long long(*)(id,SEL))objc_msgSend)(task,sel_registerName("type"));
}
static BOOL VMStorePromiseCancelled(id promise) {
    id backing = [promise respondsToSelector:sel_registerName("backingPromise")]
        ? VMCall0(promise,"backingPromise") : promise;
    if (![backing respondsToSelector:sel_registerName("isCancelled")]) return NO;
    return ((BOOL(*)(id,SEL))objc_msgSend)(backing,sel_registerName("isCancelled"));
}
static NSData *VMDecodeStoreField(id object) {
    if (![object isKindOfClass:NSString.class]) return nil;
    return [[NSData alloc] initWithBase64EncodedString:object options:0];
}
static BOOL VMStoreGUIDValid(id guid) {
    return [guid isKindOfClass:NSString.class] && [guid length] == 12 &&
        [guid rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:
            @"0123456789abcdefABCDEF"] invertedSet]].location == NSNotFound;
}
static BOOL VMStoreHandleValid(id number) {
    if (![number isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)number) == CFBooleanGetTypeID()) return NO;
    double value = [number doubleValue];
    return isfinite(value) && value >= 1 && value <= UINT32_MAX && floor(value) == value;
}
static NSMutableURLRequest *VMStoreRequestWithGUID(id request, NSString *guid, NSError **error) {
    if (![request isKindOfClass:NSURLRequest.class] || !VMStoreGUIDValid(guid)) {
        if (error) *error = VMStoreError(4,@"Native Store provisioning request shape is unsupported");
        return nil;
    }
    NSData *data = [request HTTPBody];
    NSData *body = nil;
    if (data.length && data.length <= 65536) {
        NSString *contentType = [[request valueForHTTPHeaderField:@"Content-Type"] lowercaseString];
        if ([contentType hasPrefix:@"application/x-www-form-urlencoded"]) {
            NSString *form = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            NSMutableArray *fields = [[form componentsSeparatedByString:@"&"] mutableCopy];
            unsigned guidCount = 0, clientCount = 0;
            for (NSUInteger i = 0; i < fields.count; i++) {
                NSString *field = fields[i]; NSRange separator = [field rangeOfString:@"="];
                NSString *key = separator.location == NSNotFound ? field : [field substringToIndex:separator.location];
                key = [[key stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding];
                if ([key isEqual:@"guid"] && separator.location != NSNotFound) {
                    guidCount++; fields[i] = [[field substringToIndex:separator.location] stringByAppendingFormat:@"=%@",guid];
                } else if ([key isEqual:@"clientData"] && separator.location != NSNotFound && separator.location + 1 < field.length) clientCount++;
            }
            if (guidCount == 1 && clientCount == 1) body = [[fields componentsJoinedByString:@"&"] dataUsingEncoding:NSUTF8StringEncoding];
        } else {
            NSPropertyListFormat format = NSPropertyListXMLFormat_v1_0;
            id decoded = [NSPropertyListSerialization propertyListWithData:data
                options:NSPropertyListImmutable format:&format error:nil];
            if ([decoded isKindOfClass:NSDictionary.class] && [decoded[@"clientData"] isKindOfClass:NSString.class]) {
                NSMutableDictionary *parameters = [decoded mutableCopy]; parameters[@"guid"] = guid;
                body = [NSPropertyListSerialization dataWithPropertyList:parameters format:format options:0 error:error];
            }
        }
    }
    if (!body) {
        if (error) *error = VMStoreError(4,@"Native Store provisioning request shape is unsupported");
        return nil;
    }
    NSMutableURLRequest *result = [request mutableCopy]; result.HTTPBody = body;
    [result setValue:nil forHTTPHeaderField:@"Content-Length"];
    return result;
}
static id VMStorePerformProvisioning(id task, SEL selector) {
    if (!VMStoreEnabled() || VMStoreType(task) != 2)
        return ((id(*)(id,SEL))originalPerformProvisioning)(task,selector);
    id promise = [NSClassFromString(@"AMSBinaryPromise") new];
    if (!promise) return nil;
    // Replace the complete type-2 operation so no opaque SDK session is ever
    // passed to Apple's native CoreADI cleanup function. Native network and
    // request metadata remain in use; completion depends on genuine finish.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        @autoreleasepool {
            NSError *error = nil;
            NSNumber *handle = nil;
            @try {
                if (VMStorePromiseCancelled(promise)) error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
                id challenge = VMCall0(task,"data");
                if (![challenge isKindOfClass:NSData.class] || ![challenge length])
                    error = VMStoreError(1,@"Store provisioning challenge is unavailable");
                NSDictionary *start = error ? nil : VMIdentityRequest('J',@{@"challenge":challenge},&error);
                if (!error && (!start || !VMStoreHandleValid(start[@"sessionID"]) || ![start[@"clientData"] isKindOfClass:NSData.class] ||
                    ![start[@"clientData"] length] || ![start[@"guid"] isKindOfClass:NSString.class]))
                    error = VMStoreError(2,@"Independent Store session could not be started");
                handle = VMStoreHandleValid(start[@"sessionID"]) ? start[@"sessionID"] : nil;
                if (!error && !VMStoreGUIDValid(start[@"guid"])) error = VMStoreError(2,@"Independent Store GUID is invalid");
                id nativeRequest = nil;
                if (!error) nativeRequest = ((id(*)(id,SEL,id,NSError **))objc_msgSend)(task,
                    sel_registerName("_createFinishProvisioningRequestWithClientData:error:"),start[@"clientData"],&error);
                NSMutableURLRequest *request = error ? nil : VMStoreRequestWithGUID(nativeRequest,start[@"guid"],&error);
                id session = VMCall0((id)NSClassFromString(@"AMSURLSession"),"defaultSession");
                id result = nil;
                if (!error && VMStorePromiseCancelled(promise)) error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
                if (!error && request && session) {
                    id pending = ((id(*)(id,SEL,id))objc_msgSend)(session,
                        sel_registerName("dataTaskPromiseWithRequest:"),request);
                    Method wait = pending ? class_getInstanceMethod([pending class],sel_registerName("resultWithTimeout:error:")) : NULL;
                    if (!wait || strcmp(method_getTypeEncoding(wait),"@32@0:8d16^@24"))
                        error = VMStoreError(6,@"Native Store request promise interface is unsupported");
                    if (!error) result = ((id(*)(id,SEL,double,NSError **))objc_msgSend)(pending,
                        sel_registerName("resultWithTimeout:error:"),60.0,&error);
                    if (error && [pending respondsToSelector:sel_registerName("cancel")]) (void)VMCall0(pending,"cancel");
                }
                id object = result ? VMCall0(result,"object") : nil;
                NSData *trust = [object isKindOfClass:NSDictionary.class] ? VMDecodeStoreField(object[@"transportKey"]) : nil;
                NSData *setting = [object isKindOfClass:NSDictionary.class] ? VMDecodeStoreField(object[@"settingInfo"]) : nil;
                if (!error && (trust.length != 16 || !setting.length))
                    error = VMStoreError(3,@"Apple Store provisioning response is incomplete");
                if (!error && VMStorePromiseCancelled(promise)) error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
                NSDictionary *finished = error ? nil : VMIdentityRequest('F',
                    @{@"sessionID":handle,@"transportKey":trust,@"settingInfo":setting},&error);
                if (!error && (![finished[@"finished"] isKindOfClass:NSNumber.class] || ![finished[@"finished"] boolValue]))
                    error = VMStoreError(5,@"Independent Store provisioning verification failed");
            } @catch (__unused NSException *exception) {
                error = VMStoreError(6,@"Native Store provisioning interface is unsupported");
            }
            if (error && handle) (void)VMIdentityRequest('C',@{@"sessionID":handle},nil);
            fprintf(stderr,"VMSTORE provision finished=%d code=%ld\n",error == nil,(long)error.code);
            ((BOOL(*)(id,SEL,BOOL,id))objc_msgSend)(promise,
                sel_registerName("finishWithSuccess:error:"),error == nil,error);
        }
    });
    return promise;
}
static id VMStoreHeaders(id self, SEL selector, id request, id account, long long type) {
    if (!VMStoreEnabled() || type != 2)
        return ((id(*)(id,SEL,id,id,long long))originalStoreHeaders)(self,selector,request,account,type);
    NSError *failure = nil;
    NSDictionary *payload = VMStorePayload(&failure);
    NSDictionary *headers = payload[@"storeHeaders"];
    if (![payload[@"storeEnabled"] boolValue] ||
        ![headers isKindOfClass:NSDictionary.class] ||
        ![headers[@"X-Apple-AMD-M"] isKindOfClass:NSString.class] ||
        ![headers[@"X-Apple-AMD"] isKindOfClass:NSString.class] ||
        [headers[@"X-Apple-AMD-M"] length] != 80 ||
        [headers[@"X-Apple-AMD"] length] != 32) {
        fprintf(stderr,"VMSTORE headers available=0 code=%ld\n",(long)failure.code);
        return nil;
    }
    // Native type-2 method constructs only AMD/AMD-M from global slot -1.
    // Other headers/cookies are built by the surrounding request encoder.
    fprintf(stderr,"VMSTORE headers available=1 type=2\n");
    return @{@"X-Apple-AMD-M":headers[@"X-Apple-AMD-M"],@"X-Apple-AMD":headers[@"X-Apple-AMD"]};
}

static pthread_mutex_t storeInstallMutex = PTHREAD_MUTEX_INITIALIZER;
static void VMInstallStoreAdapter(void) {
    if (pthread_mutex_trylock(&storeInstallMutex)) return;
    @try {
        if (originalStoreHeaders) return;
        Class cls = NSClassFromString(@"AMSAnisette");
        Method method = class_getClassMethod(cls,sel_registerName("_headersForRequest:account:type:"));
        Class provision = NSClassFromString(@"AMSAnisetteProvisionTask");
        Method perform = class_getInstanceMethod(provision,sel_registerName("performProvisioning"));
        Method create = class_getInstanceMethod(provision,sel_registerName("_createFinishProvisioningRequestWithClientData:error:"));
        Method type = class_getInstanceMethod(provision,sel_registerName("type"));
        Method promiseFinish = class_getInstanceMethod(NSClassFromString(@"AMSBinaryPromise"),sel_registerName("finishWithSuccess:error:"));
        if (!method || strcmp(method_getTypeEncoding(method),"@40@0:8@16@24q32") ||
            !perform || strcmp(method_getTypeEncoding(perform),"@16@0:8") ||
            !create || strcmp(method_getTypeEncoding(create),"@32@0:8@16^@24") ||
            !type || strcmp(method_getTypeEncoding(type),"q16@0:8") ||
            !promiseFinish || strcmp(method_getTypeEncoding(promiseFinish),"B28@0:8B16@20")) return;
        // Publish both genuine originals before either hook is callable.
        originalStoreHeaders = method_getImplementation(method);
        originalPerformProvisioning = method_getImplementation(perform);
        method_setImplementation(method,(IMP)VMStoreHeaders);
        method_setImplementation(perform,(IMP)VMStorePerformProvisioning);
        fprintf(stderr,"VMSTORE installed profile=macos-accounts type=2\n");
    } @finally { pthread_mutex_unlock(&storeInstallMutex); }
}
static BOOL VMStoreIsMediaAgentName(const char *name) {
    return name && (!strcmp(name,"amsaccountsd") ||
        !strcmp(name,"AMPLibraryAgent") || !strcmp(name,"commerce"));
}
static void VMStoreImageAdded(const struct mach_header *image, intptr_t slide) {
    (void)image; (void)slide;
    if (!VMStoreEnabled()) return;
    const char *name = getprogname();
    if (name && !strcmp(name,"accountsd")) VMInstallStoreAdapter();
    else if (name && !strcmp(name,"storeuid")) VMInstallStoreClientAdapter();
    else if (name && !strcmp(name,"appstoreagent")) {
        VMInstallStoreAdapter();
        VMInstallStoreClientAdapter();
        VMInstallAppStoreAgentAuthRedirect();
    } else if (VMStoreIsMediaAgentName(name)) {
        VMInstallStoreAdapter();
        VMInstallStoreClientAdapter();
    }
}
__attribute__((constructor)) static void VMStoreInitialize(void) {
    if (!VMStoreEnabled()) return;
    const char *name = getprogname();
    if (!name || (strcmp(name,"accountsd") && strcmp(name,"storeuid") &&
        strcmp(name,"appstoreagent") && !VMStoreIsMediaAgentName(name))) return;
    NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
    if (version.majorVersion != 15 || version.minorVersion != 6 || version.patchVersion != 1) {
        fprintf(stderr,"VMSTORE unsupported macOS profile\n"); return;
    }
    char path[PROC_PIDPATHINFO_MAXSIZE] = {0}, model[256] = {0}, build[256] = {0};
    int vm = 0; size_t vmSize = sizeof(vm), modelSize = sizeof(model), buildSize = sizeof(build);
    unsigned flags = 0;
    int (*queryFlags)(pid_t, unsigned, void *, size_t) = dlsym(RTLD_DEFAULT,"csops");
    BOOL flagsKnown = queryFlags && !queryFlags(getpid(),0,&flags,sizeof(flags));
    if (proc_pidpath(getpid(),path,sizeof(path)) <= 0 ||
        sysctlbyname("hw.model",model,&modelSize,NULL,0) ||
        sysctlbyname("kern.osversion",build,&buildSize,NULL,0) ||
        sysctlbyname("kern.hv_vmm_present",&vm,&vmSize,NULL,0) ||
        vmSize != sizeof(vm) ||
        VMStoreProcessPolicy(name,path,model,build,getuid(),vm,flagsKnown,flags) == VMStoreProcessNone) {
        fprintf(stderr,"VMSTORE native process scope unavailable\n"); return;
    }
    if (!strcmp(name,"appstoreagent")) {
        char logPath[PATH_MAX] = {0};
        BOOL resolved = VMStoreResolveUserTempLogPath("virtualmac-appstoreagent-events.log", logPath, sizeof(logPath));
        VMStoreClientConfigure(@"appstoreagent-client", resolved ? logPath : NULL);
    } else if (VMStoreIsMediaAgentName(name)) {
        char logPath[PATH_MAX] = {0};
        BOOL resolved = VMStoreResolveUserTempLogPath("virtualmac-media-agents-events.log", logPath, sizeof(logPath));
        NSString *role = [NSString stringWithFormat:@"%s-client", name];
        VMStoreClientConfigure(role, resolved ? logPath : NULL);
    }
    // The Store proxy's own options are extended through Apple's known API.
    // Direct App Store / Music / TV / account daemon signatures and their LV
    // policy remain unchanged; loading this image in akd installs no role.
    _dyld_register_func_for_add_image(VMStoreImageAdded);
}
