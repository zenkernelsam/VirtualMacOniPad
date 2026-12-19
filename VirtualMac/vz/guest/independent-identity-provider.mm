// Account-free independent ADI provider. Only --prepare / --prepare-store may contact Apple;
// --payload/--serve import an immutable local snapshot with networking denied.
// No passwords, account sessions, iPad identity, or SDK login APIs are used.
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <CommonCrypto/CommonDigest.h>
#import <objc/message.h>
#include <apple_auth/client_c_api.h>
#include <apple_auth/core.hpp>
#include <map>
#include <memory>
#include <cmath>
#include <poll.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/file.h>
#include <fcntl.h>
#include <unistd.h>
#include <dlfcn.h>
#include <errno.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <stdexcept>
#include <string>

static constexpr size_t VMStateLimit = 16 * 1024 * 1024;
static constexpr size_t VMPayloadLimit = 65536;
static void VMRequire(bool condition, const char *message) {
    if (!condition) throw std::runtime_error(message);
}
struct VMFD {
    int value = -1;
    explicit VMFD(int fd = -1) : value(fd) {}
    ~VMFD() { if (value >= 0) close(value); }
    VMFD(const VMFD &) = delete;
    VMFD &operator=(const VMFD &) = delete;
};
struct VMClient {
    aauth_client *value = nullptr;
    ~VMClient() { if (value) aauth_client_free(value); }
    VMClient() = default;
    VMClient(const VMClient &) = delete;
    VMClient &operator=(const VMClient &) = delete;
};
struct VMStoreClient {
    aauth_store_client *value = nullptr;
    ~VMStoreClient() { if (value) aauth_store_client_free(value); }
    VMStoreClient() = default;
    VMStoreClient(const VMStoreClient &) = delete;
};
struct VMProfile {
    aauth_profile *value = nullptr;
    ~VMProfile() { if (value) aauth_profile_free(value); }
};
static NSData *VMJSONData(id object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    VMRequire(data != nil, "json-encoding-failed");
    return data;
}
static id VMJSON(NSData *data) {
    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    VMRequire(object != nil, "invalid-state-json");
    return object;
}
static NSString *VMHash(NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *result = [NSMutableString string];
    for (unsigned char byte : hash) [result appendFormat:@"%02x", byte];
    return result;
}
static NSString *VMMachineHash(void) {
    io_service_t platform = IOServiceGetMatchingService(kIOMainPortDefault,
        IOServiceMatching("IOPlatformExpertDevice"));
    VMRequire(platform != IO_OBJECT_NULL, "machine-binding-unavailable");
    CFTypeRef uuid = IORegistryEntryCreateCFProperty(platform, CFSTR("IOPlatformUUID"),
        kCFAllocatorDefault, 0);
    IOObjectRelease(platform);
    NSString *value = CFBridgingRelease(uuid);
    VMRequire([value isKindOfClass:NSString.class] && value.length >= 32,
        "machine-binding-unavailable");
    return VMHash([NSString stringWithFormat:@"%@:%u", value, getuid()]);
}
static BOOL VMResetRequired(void) {
    NSDictionary *configuration = [NSDictionary dictionaryWithContentsOfFile:
        @"/Library/VirtualMac/HostConfiguration.plist"];
    return [configuration[@"AppleServicesIdentityResetRequired"] boolValue];
}
static void VMCheckPrivate(int descriptor, BOOL directory) {
    struct stat status;
    VMRequire(fstat(descriptor, &status) == 0 && status.st_uid == getuid() &&
        (directory ? S_ISDIR(status.st_mode) : S_ISREG(status.st_mode)) &&
        (status.st_mode & 077) == 0 && (directory || status.st_nlink == 1),
        "unsafe-state-permissions");
}
static int VMOpenDirectoryAt(int parent, NSString *name, BOOL create, BOOL privateDirectory) {
    VMRequire(name.length && ![name containsString:@"/"] &&
        ![name isEqual:@"."] && ![name isEqual:@".."], "unsafe-state-name");
    if (create && mkdirat(parent, name.fileSystemRepresentation, 0700) != 0)
        VMRequire(errno == EEXIST, "state-directory-creation-failed");
    int descriptor = openat(parent, name.fileSystemRepresentation,
        O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    VMRequire(descriptor >= 0, "state-directory-unavailable");
    if (privateDirectory) {
        try { VMCheckPrivate(descriptor, YES); }
        catch (...) { close(descriptor); throw; }
    }
    return descriptor;
}
static int VMOpenRoot(BOOL create) {
    // Walk every ancestor without following symlinks. Only the application
    // directory itself is required to be private; normal home ancestors may
    // have the user's conventional directory permissions.
    VMFD root(open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC));
    VMRequire(root.value >= 0, "home-unavailable");
    for (NSString *component in [NSHomeDirectory() pathComponents]) {
        if ([component isEqual:@"/"]) continue;
        int next = VMOpenDirectoryAt(root.value, component, NO, NO);
        close(root.value); root.value = next;
    }
    for (NSString *component in @[@"Library", @"Application Support"] ) {
        int next = VMOpenDirectoryAt(root.value, component, create, NO);
        close(root.value); root.value = next;
    }
    return VMOpenDirectoryAt(root.value, @"VirtualMacIndependentIdentity", create, YES);
}
static NSData *VMReadAt(int directory, NSString *name, BOOL optional = NO) {
    VMRequire(name.length && ![name containsString:@"/"] && ![name isEqual:@"."] &&
        ![name isEqual:@".."], "unsafe-state-name");
    VMFD file(openat(directory, name.fileSystemRepresentation,
        O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC));
    if (file.value < 0 && optional && errno == ENOENT) return nil;
    VMRequire(file.value >= 0, "state-file-unavailable");
    VMCheckPrivate(file.value, NO);
    struct stat status;
    VMRequire(fstat(file.value, &status) == 0 && status.st_size > 0 &&
        (uint64_t)status.st_size <= VMStateLimit, "state-file-size-invalid");
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)status.st_size];
    size_t done = 0;
    while (done < data.length) {
        ssize_t count = read(file.value, (char *)data.mutableBytes + done, data.length - done);
        if (count < 0 && errno == EINTR) continue;
        VMRequire(count > 0, "state-read-failed"); done += (size_t)count;
    }
    struct stat after, named;
    VMRequire(fstat(file.value, &after) == 0 && fstatat(directory, name.fileSystemRepresentation,
        &named, AT_SYMLINK_NOFOLLOW) == 0 && S_ISREG(named.st_mode) &&
        after.st_dev == status.st_dev && after.st_ino == status.st_ino &&
        after.st_size == status.st_size && after.st_mtimespec.tv_sec == status.st_mtimespec.tv_sec &&
        after.st_mtimespec.tv_nsec == status.st_mtimespec.tv_nsec &&
        after.st_ctimespec.tv_sec == status.st_ctimespec.tv_sec &&
        after.st_ctimespec.tv_nsec == status.st_ctimespec.tv_nsec &&
        named.st_dev == status.st_dev && named.st_ino == status.st_ino, "state-changed-during-read");
    return data;
}
static void VMWriteAt(int directory, NSString *name, NSData *data) {
    VMRequire(name.length && ![name containsString:@"/"] && ![name isEqual:@"."] &&
        ![name isEqual:@".."], "unsafe-state-name");
    VMCheckPrivate(directory, YES);
    VMRequire(data.length > 0 && data.length <= VMStateLimit, "state-write-size-invalid");
    // Refuse unsafe existing targets and a replacement race. Publication
    // always renames a fresh inode; its destination is never opened to write.
    struct stat original;
    BOOL existed = fstatat(directory, name.fileSystemRepresentation, &original, AT_SYMLINK_NOFOLLOW) == 0;
    VMRequire(existed ? (S_ISREG(original.st_mode) && original.st_uid == getuid() &&
        (original.st_mode & 077) == 0 && original.st_nlink == 1) : errno == ENOENT,
        "unsafe-state-write-target");
    NSString *temporary = [@".pending-" stringByAppendingString:NSUUID.UUID.UUIDString];
    VMFD file(openat(directory, temporary.fileSystemRepresentation,
        O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600));
    VMRequire(file.value >= 0, "state-write-open-failed");
    size_t done = 0;
    while (done < data.length) {
        ssize_t count = write(file.value, (const char *)data.bytes + done, data.length - done);
        if (count < 0 && errno == EINTR) continue;
        VMRequire(count > 0, "state-write-failed"); done += (size_t)count;
    }
    struct stat current;
    BOOL existsNow = fstatat(directory, name.fileSystemRepresentation, &current, AT_SYMLINK_NOFOLLOW) == 0;
    VMRequire(existed ? (existsNow && current.st_dev == original.st_dev &&
        current.st_ino == original.st_ino && current.st_size == original.st_size &&
        current.st_mtimespec.tv_sec == original.st_mtimespec.tv_sec &&
        current.st_mtimespec.tv_nsec == original.st_mtimespec.tv_nsec) : (!existsNow && errno == ENOENT),
        "state-write-target-changed");
    VMRequire(fsync(file.value) == 0 &&
        renameat(directory, temporary.fileSystemRepresentation,
                 directory, name.fileSystemRepresentation) == 0 && fsync(directory) == 0,
        "state-publish-failed");
}
static void VMPublishStoreProfile(int store, NSData *profile) {
    NSData *previous = VMReadAt(store, @"adi.pb", YES);
    if (previous) {
        // Keep a recoverable private copy. Never overwrite an inode which a
        // running loader may still have mapped, or discard the old profile.
        NSString *backup = [@".adi-previous-" stringByAppendingString:NSUUID.UUID.UUIDString];
        VMWriteAt(store, backup, previous);
    }
    VMWriteAt(store, @"adi.pb", profile);
}
static int VMLockAt(int directory, NSString *name) {
    int descriptor = openat(directory, name.fileSystemRepresentation,
        O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0600);
    VMRequire(descriptor >= 0, "state-lock-unavailable");
    try {
        VMCheckPrivate(descriptor, NO);
        VMRequire(flock(descriptor, LOCK_EX | LOCK_NB) == 0, "state-busy");
    } catch (...) { close(descriptor); throw; }
    return descriptor;
}
static NSString *VMActiveState(int root) {
    NSData *marker = VMReadAt(root, @"active-state.json", YES);
    if (!marker) return @"vm-state-a";
    id dictionary = VMJSON(marker);
    NSString *name = [dictionary isKindOfClass:NSDictionary.class] ? dictionary[@"state"] : nil;
    VMRequire([name isKindOfClass:NSString.class] && [name hasPrefix:@"vm-state-"] &&
        [name rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:
            @"abcdefghijklmnopqrstuvwxyz0123456789-"] invertedSet]].location == NSNotFound &&
        name.length < 100, "invalid-active-state");
    return name;
}
static BOOL VMBound(int state, NSString *machine) {
    NSData *data = VMReadAt(state, @"machine-binding.json", YES);
    if (!data) return NO;
    id binding = VMJSON(data);
    return [binding isKindOfClass:NSDictionary.class] &&
        [binding[@"version"] isEqual:@1] && [binding[@"machineHash"] isEqual:machine];
}
static NSData *VMSnapshot(int state, BOOL complete) {
    NSData *identity = VMReadAt(state, @"identity.json", !complete);
    NSData *adi = VMReadAt(state, @"adi.pb", !complete);
    VMRequire(identity || !adi, "identity-missing-beside-profile");
    if (!identity) return nil;
    VMRequire([VMJSON(identity) isKindOfClass:NSDictionary.class], "invalid-identity-json");
    NSMutableDictionary *files = [NSMutableDictionary dictionaryWithObject:
        [identity base64EncodedStringWithOptions:0] forKey:@"identity.json"];
    if (adi) files[@"adi.pb"] = [adi base64EncodedStringWithOptions:0];
    return VMJSONData(@{@"kind":@"apple-auth-state", @"version":@1, @"files":files});
}
static void VMSaveSnapshot(aauth_client *client, int state) {
    aauth_client_buffer buffer = {};
    VMRequire(aauth_client_state(client, &buffer) == AAUTH_OK, "sdk-state-export-failed");
    NSData *data = [NSData dataWithBytes:buffer.data length:buffer.size];
    aauth_client_buffer_free(&buffer);
    id snapshot = VMJSON(data);
    id files = snapshot[@"files"];
    VMRequire([files isKindOfClass:NSDictionary.class], "sdk-state-export-invalid");
    for (NSString *name in @[@"identity.json", @"adi.pb"]) {
        NSString *value = files[name];
        if (!value) continue;
        VMRequire([value isKindOfClass:NSString.class], "sdk-state-export-invalid");
        NSData *decoded = [[NSData alloc] initWithBase64EncodedString:value options:0];
        VMWriteAt(state, name, decoded);
    }
}

static BOOL VMAllowedRequest(NSString *urlString, NSString *method, NSDictionary *headers) {
    NSURLComponents *url = [NSURLComponents componentsWithString:urlString];
    NSSet *hosts = [NSSet setWithArray:@[@"gsa.apple.com", @"gsas.apple.com"]];
    NSSet *paths = [NSSet setWithArray:@[@"/grandslam/GsService2/lookup",
        @"/grandslam/MidService/startMachineProvisioning",
        @"/grandslam/MidService/finishMachineProvisioning"]];
    if (![url.scheme isEqual:@"https"] || ![hosts containsObject:url.host.lowercaseString] ||
        (url.port && url.port.integerValue != 443) || url.user || url.password ||
        url.query || url.fragment || ![paths containsObject:url.percentEncodedPath] ||
        ![@[@"GET", @"POST"] containsObject:method] ||
        ![headers isKindOfClass:NSDictionary.class]) return NO;
    for (id key in headers) {
        id value = headers[key];
        if (![key isKindOfClass:NSString.class] || ![value isKindOfClass:NSString.class] ||
            [@[@"authorization", @"cookie", @"proxy-authorization"] containsObject:[key lowercaseString]] ||
            [key rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound ||
            [value rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound)
            return NO;
    }
    return YES;
}
static BOOL VMAllowedStoreRequest(NSString *urlString, NSString *method, NSDictionary *headers) {
    NSURLComponents *url = [NSURLComponents componentsWithString:urlString];
    if (![url.scheme isEqual:@"https"] || (url.port && url.port.integerValue != 443) ||
        url.user || url.password || url.fragment || ![headers isKindOfClass:NSDictionary.class]) return NO;
    for (id name in headers) {
        id value = headers[name];
        if (![name isKindOfClass:NSString.class] || ![value isKindOfClass:NSString.class] ||
            [@[@"cookie", @"authorization", @"proxy-authorization"] containsObject:[name lowercaseString]] ||
            [name rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound ||
            [value rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) return NO;
    }
    if ([method isEqual:@"GET"] && [url.host isEqual:@"bag.itunes.apple.com"] &&
        [url.percentEncodedPath isEqual:@"/bag.xml"])
        return [url.percentEncodedQuery isEqual:@"os=OS%20X&osVersion=13.1&deviceClass=Macintosh&product=TestFlight&productVersion=4.4.0&profile=Accounts&profileVersion=1&format=json"];
    if ([method isEqual:@"GET"] && [urlString isEqual:@"https://init.itunes.apple.com/bag.xml?ix=6"]) return YES;
    if (!url.query && [url.host isEqual:@"gsa.apple.com"] &&
        (([method isEqual:@"GET"] && [url.percentEncodedPath isEqual:@"/grandslam/GsService2/lookup"]) ||
         ([method isEqual:@"POST"] && [url.percentEncodedPath isEqual:@"/grandslam/MidService/startMachineProvisioning"]))) return YES;
    return [method isEqual:@"POST"] &&
        [urlString isEqual:@"https://auth.itunes.apple.com/auth/v1/otp/1.5/finish"];
}
@interface VMProvisionHTTP : NSObject <NSURLSessionDataDelegate>
@property(nonatomic, strong) NSMutableData *body;
@property(nonatomic, strong) NSHTTPURLResponse *response;
@property(nonatomic, strong) NSError *error;
@property(nonatomic) BOOL rejected;
@property(nonatomic, strong) dispatch_semaphore_t done;
@end
@implementation VMProvisionHTTP
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    (void)session; (void)task; (void)response; (void)request;
    self.rejected = YES; completion(nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    (void)session; (void)task;
    self.response = [response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
    BOOL accepted = self.response && response.expectedContentLength <= (int64_t)VMStateLimit;
    if (!accepted) self.rejected = YES;
    completion(accepted ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    (void)session;
    if (data.length > VMStateLimit - self.body.length) { self.rejected = YES; [task cancel]; }
    else [self.body appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    (void)session; (void)task; self.error = error; dispatch_semaphore_signal(self.done);
}
@end
struct VMTransportContext { double deadline; BOOL network; unsigned requests = 0; BOOL store = NO; };
static double VMMonotonic(void) { return NSProcessInfo.processInfo.systemUptime; }
static int VMTransport(void *opaque, const aauth_http_request *request, aauth_http_response *response) {
    VMTransportContext *context = (VMTransportContext *)opaque;
    @autoreleasepool {
        try {
            VMRequire(context->network && request && response && request->url &&
                request->method && request->headers_json && request->body_size <= VMStateLimit &&
                (!request->body_size || request->body), "offline-network-denied");
            VMRequire(++context->requests <= (context->store ? 5U : 3U) && context->deadline > VMMonotonic(), "preparation-budget-exhausted");
            NSDictionary *headers = VMJSON([NSData dataWithBytes:request->headers_json
                length:strlen(request->headers_json)]);
            NSString *url = @(request->url), *method = @(request->method);
            NSURLComponents *endpoint = [NSURLComponents componentsWithString:url];
            fprintf(stderr,"independent-identity: provisioning phase=%u host=%s path=%s\n",
                context->requests, endpoint.host.UTF8String ?: "", endpoint.path.UTF8String ?: "");
            VMRequire(context->store ? VMAllowedStoreRequest(url, method, headers) :
                VMAllowedRequest(url, method, headers), "provisioning-endpoint-rejected");
#ifdef VM_INDEPENDENT_PROVIDER_TESTING
            const char *test = getenv("VM_INDEPENDENT_TEST_TRANSPORT");
            if (test) return AAUTH_NETWORK_ERROR; // Never present in the production binary.
#endif
            NSTimeInterval budget = MIN(30.0, context->deadline - VMMonotonic());
            VMRequire(budget > 0, "preparation-budget-exhausted");
            NSMutableURLRequest *native = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]
                cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:budget];
            native.HTTPMethod = method; native.allHTTPHeaderFields = headers;
            if (request->body_size) native.HTTPBody = [NSData dataWithBytes:request->body length:request->body_size];
            NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
            configuration.timeoutIntervalForRequest = budget;
            configuration.timeoutIntervalForResource = budget;
            configuration.HTTPShouldSetCookies = NO; configuration.HTTPCookieStorage = nil;
            configuration.URLCredentialStorage = nil; configuration.URLCache = nil;
            VMProvisionHTTP *delegate = [VMProvisionHTTP new];
            delegate.body = [NSMutableData data]; delegate.done = dispatch_semaphore_create(0);
            NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration delegate:delegate delegateQueue:nil];
            NSURLSessionDataTask *task = [session dataTaskWithRequest:native];
            [task resume];
            long waited = dispatch_semaphore_wait(delegate.done,
                dispatch_time(DISPATCH_TIME_NOW, (int64_t)(budget * NSEC_PER_SEC)));
            if (waited) { [task cancel]; [session invalidateAndCancel]; return AAUTH_NETWORK_ERROR; }
            [session finishTasksAndInvalidate];
            fprintf(stderr,"independent-identity: provisioning response=%ld transportCode=%ld\n",
                (long)delegate.response.statusCode, (long)delegate.error.code);
            VMRequire(!delegate.error && !delegate.rejected && delegate.response.statusCode == 200,
                "verified-https-failed");
            NSMutableArray *pairs = [NSMutableArray array];
            for (NSString *name in delegate.response.allHeaderFields)
                [pairs addObject:@[name, [delegate.response.allHeaderFields[name] description]]];
            NSData *headerData = VMJSONData(pairs);
            response->status = delegate.response.statusCode;
            VMRequire(aauth_client_buffer_alloc(delegate.body.length, &response->body) == AAUTH_OK &&
                aauth_client_buffer_alloc(headerData.length, &response->headers_json) == AAUTH_OK,
                "transport-allocation-failed");
            memcpy(response->body.data, delegate.body.bytes, delegate.body.length);
            memcpy(response->headers_json.data, headerData.bytes, headerData.length);
            return AAUTH_OK;
        } catch (const std::exception &error) {
            fprintf(stderr,"independent-identity: provisioning failure=%s\n",error.what());
            return AAUTH_NETWORK_ERROR;
        }
    }
}
static void VMCreateClient(VMClient &client, NSData *snapshot, VMTransportContext *context) {
    aauth_client_options options = {}; options.transport = VMTransport; options.context = context;
    aauth_client_config config = {}; config.options = &options;
    config.platform = snapshot ? AAUTH_DEVICE_AUTOMATIC : AAUTH_DEVICE_MAC;
    aauth_mac_device mac = {"Mac14,2", "15.6.1", "24G90"};
    if (!snapshot) config.mac_device = &mac;
    config.state = (const uint8_t *)snapshot.bytes; config.state_size = snapshot.length;
    VMRequire(aauth_client_create(&config, &client.value) == AAUTH_OK, "invalid-sdk-state");
    aauth_device_platform platform;
    VMRequire(aauth_client_device_platform(client.value, &platform) == AAUTH_OK &&
        platform == AAUTH_DEVICE_MAC, "state-is-not-mac-profile");
}
@interface NSObject (VMAnisetteAccess)
- (void)setMachineID:(NSString *)value;
- (void)setOneTimePassword:(NSString *)value;
- (void)setRoutingInfo:(unsigned long long)value;
- (NSString *)machineID;
- (NSString *)oneTimePassword;
- (unsigned long long)routingInfo;
@end
static NSDictionary *VMPayloadForHeaders(NSDictionary *headers) {
    NSMutableDictionary *selected = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"X-Apple-I-MD", @"X-Apple-I-MD-M", @"X-Apple-I-MD-RINFO",
                           @"X-Apple-I-MD-LU", @"X-Mme-Device-Id"]) {
        id value = headers[key];
        VMRequire([value isKindOfClass:NSString.class] && [value length] > 0 &&
            [value length] < 1024, "incomplete-native-headers");
        selected[key] = value;
    }
    NSString *machine = selected[@"X-Apple-I-MD-M"], *otp = selected[@"X-Apple-I-MD"];
    NSString *routing = selected[@"X-Apple-I-MD-RINFO"];
    VMRequire(machine.length == 80 && otp.length == 40, "invalid-anisette-shape");
    NSScanner *scanner = [NSScanner scannerWithString:routing]; unsigned long long routingValue;
    VMRequire([scanner scanUnsignedLongLong:&routingValue] && scanner.isAtEnd,
        "invalid-routing-info");
    VMRequire(dlopen("/System/Library/PrivateFrameworks/AuthKit.framework/AuthKit", RTLD_NOW) != NULL,
        "authkit-unavailable");
    Class klass = NSClassFromString(@"AKAnisetteData");
    VMRequire(klass && [klass supportsSecureCoding], "secure-anisette-class-unavailable");
    id object = [klass new];
    [object setMachineID:machine]; [object setOneTimePassword:otp]; [object setRoutingInfo:routingValue];
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:object requiringSecureCoding:YES error:&error];
    id restored = archive ? [NSKeyedUnarchiver unarchivedObjectOfClass:klass fromData:archive error:&error] : nil;
    VMRequire(restored && !error && [[restored machineID] isEqual:machine] &&
        [[restored oneTimePassword] isEqual:otp] && [restored routingInfo] == routingValue,
        "secure-archive-roundtrip-failed");
    return @{@"independentEnabled":@YES, @"anisetteArchive":archive, @"nativeHeaders":selected};
}
static NSDictionary *VMLoadStatePayload(int root, NSString *active, NSString *machine) {
    VMFD state(VMOpenDirectoryAt(root, active, NO, YES));
    // All states require a stable local binding. This also makes a stale host
    // reset marker harmless after explicit preparation of the replacement.
    VMRequire(VMBound(state.value, machine), VMResetRequired() ? "identity-reset-needs-preparation" : "state-unbound-or-cloned");
    VMFD lock(VMLockAt(state.value, @".provider-lock"));
    NSData *snapshot = VMSnapshot(state.value, YES);
    VMTransportContext context = {0, NO, 0}; VMClient client;
    VMCreateClient(client, snapshot, &context);
    aauth_client_buffer buffer = {};
    VMRequire(aauth_client_headers(client.value, &buffer) == AAUTH_OK && context.requests == 0,
        "offline-payload-unavailable");
    NSData *data = [NSData dataWithBytes:buffer.data length:buffer.size];
    aauth_client_buffer_free(&buffer);
    return VMPayloadForHeaders(VMJSON(data));
}
static NSDictionary *VMLoadPayload(int root, NSString *machine) {
    return VMLoadStatePayload(root, VMActiveState(root), machine);
}
static void VMPrepareAtRoot(int root, NSString *machine) {
    VMFD lock(VMLockAt(root, @".initialization-lock"));
    NSString *active = VMActiveState(root);
    struct stat existing;
    BOOL exists = fstatat(root, active.fileSystemRepresentation, &existing, AT_SYMLINK_NOFOLLOW) == 0;
    if (exists) {
        VMFD state(VMOpenDirectoryAt(root, active, NO, YES));
        if (VMBound(state.value, machine)) { (void)VMLoadPayload(root, machine); return; }
        // Preserve every legacy or cloned state. Never attach a new machine
        // binding to somebody else's unbound ADI identity.
    }
    NSString *destination = exists ? [@"vm-state-" stringByAppendingString:machine] : @"vm-state-a";
    // Recover a completed rename if publishing the active selector was
    // interrupted. Validate the existing replacement; never overwrite it.
    struct stat completed;
    if (fstatat(root, destination.fileSystemRepresentation, &completed, AT_SYMLINK_NOFOLLOW) == 0) {
        (void)VMLoadStatePayload(root, destination, machine);
        VMWriteAt(root, @"active-state.json", VMJSONData(@{@"state":destination}));
        return;
    }
    NSString *pendingName = [@"vm-state-initializing-" stringByAppendingString:machine];
    VMFD pending(VMOpenDirectoryAt(root, pendingName, YES, YES));
    NSData *binding = VMReadAt(pending.value, @"machine-binding.json", YES);
    if (binding) VMRequire(VMBound(pending.value, machine), "pending-state-binding-mismatch");
    else VMWriteAt(pending.value, @"machine-binding.json", VMJSONData(@{@"version":@1, @"machineHash":machine}));
    VMFD providerLock(VMLockAt(pending.value, @".provider-lock"));
    VMTransportContext context = {VMMonotonic() + 110.0, YES, 0}; VMClient client;
    VMCreateClient(client, VMSnapshot(pending.value, NO), &context);
    VMSaveSnapshot(client.value, pending.value); // Commit random identity before any HTTP.
    aauth_status provisioned = aauth_client_provision(client.value);
    VMSaveSnapshot(client.value, pending.value); // Preserve completed progress even on error.
    VMRequire(provisioned == AAUTH_OK && VMMonotonic() <= context.deadline, "preparation-failed-pending-preserved");
    (void)VMSnapshot(pending.value, YES);
    aauth_client_buffer headers = {};
    VMRequire(aauth_client_headers(client.value, &headers) == AAUTH_OK, "prepared-headers-invalid");
    NSData *headerData = [NSData dataWithBytes:headers.data length:headers.size];
    aauth_client_buffer_free(&headers); (void)VMPayloadForHeaders(VMJSON(headerData));
    struct stat target;
    VMRequire(fstatat(root, destination.fileSystemRepresentation, &target, AT_SYMLINK_NOFOLLOW) != 0 &&
        errno == ENOENT, "replacement-state-already-exists");
    VMRequire(renameat(root, pendingName.fileSystemRepresentation,
        root, destination.fileSystemRepresentation) == 0 && fsync(root) == 0,
        "prepared-state-publication-failed");
    VMWriteAt(root, @"active-state.json", VMJSONData(@{@"state":destination}));
}
static void VMPrepare(void) {
    VMFD root(VMOpenRoot(YES)); VMPrepareAtRoot(root.value, VMMachineHash());
}
static void VMDecodeHex(NSString *string, uint8_t *output, size_t count) {
    VMRequire([string isKindOfClass:NSString.class] && string.length == 2 * count, "invalid-store-hardware-binding");
    const char *text = string.UTF8String;
    auto digit = [](char c) { return c >= '0' && c <= '9' ? c - '0' :
        c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; };
    for (size_t i = 0; i < count; ++i) {
        int high = digit(text[2*i]), low = digit(text[2*i+1]);
        VMRequire(high >= 0 && low >= 0, "invalid-store-hardware-binding");
        output[i] = (uint8_t)((high << 4) | low);
    }
}
static NSDictionary *VMStoreIdentity(NSData *data) {
    id identity = VMJSON(data);
    VMRequire([identity isKindOfClass:NSDictionary.class] && [identity[@"version"] isEqual:@1] &&
        [identity[@"device_id"] isKindOfClass:NSString.class] && [identity[@"device_id"] length] == 36 &&
        [identity[@"guid"] isKindOfClass:NSString.class] && [identity[@"guid"] length] == 12,
        "invalid-store-identity");
    uint8_t hardware[20], guid[6];
    VMDecodeHex(identity[@"hardware_hash"], hardware, sizeof hardware);
    VMDecodeHex(identity[@"guid"], guid, sizeof guid);
    return identity;
}
static NSDictionary *VMStoreHeaders(int store) {
    NSDictionary *identity = VMStoreIdentity(VMReadAt(store, @"identity.json"));
    NSData *adi = VMReadAt(store, @"adi.pb");
    uint8_t hardware[20]; VMDecodeHex(identity[@"hardware_hash"], hardware, sizeof hardware);
    VMProfile profile;
    VMRequire(aauth_profile_import((const uint8_t *)adi.bytes, adi.length, hardware, "adi.pb", &profile.value) == AAUTH_OK,
        "invalid-store-profile");
    int kind = 0;
    VMRequire(aauth_profile_kind(profile.value, &kind) == AAUTH_OK && kind == AAUTH_PROFILE_STORE,
        "wrong-store-profile-kind");
    uint32_t counter;
    VMRequire(aauth_time_counter((int64_t)time(NULL), &counter) == AAUTH_OK, "store-clock-invalid");
    uint8_t machine[AAUTH_MACHINE_ID_SIZE], otp[AAUTH_OTP_SIZE];
    VMRequire(aauth_profile_machine_id(profile.value, machine, sizeof machine) == AAUTH_OK &&
        aauth_profile_otp(profile.value, counter, otp, sizeof otp) == AAUTH_OK, "store-headers-unavailable");
    // The audited SDK Store profile envelope is format 4: 8-byte header and
    // 16-byte OTP, without GrandSlam's 4-byte platform trailer (format 5).
    uint8_t envelope[8 + AAUTH_OTP_SIZE] = {0, 0, 0, 4, 0, 0, 0, AAUTH_OTP_SIZE};
    memcpy(envelope + 8, otp, sizeof otp);
    return @{@"X-Apple-AMD-M":[[NSData dataWithBytes:machine length:sizeof machine] base64EncodedStringWithOptions:0],
             @"X-Apple-AMD":[[NSData dataWithBytes:envelope length:sizeof envelope] base64EncodedStringWithOptions:0]};
}
static NSDictionary *VMLoadStorePayload(int root, NSString *machine) {
    VMFD state(VMOpenDirectoryAt(root, VMActiveState(root), NO, YES));
    VMRequire(VMBound(state.value, machine), "store-state-unbound-or-cloned");
    VMFD store(VMOpenDirectoryAt(state.value, @"store", NO, YES));
    VMFD lock(VMLockAt(store.value, @".provider-lock"));
    return @{@"storeEnabled":@YES, @"storeHeaders":VMStoreHeaders(store.value)};
}
static void VMPrepareStoreAtRoot(int root, NSString *machine) {
    VMFD initialization(VMLockAt(root, @".initialization-lock"));
    VMFD state(VMOpenDirectoryAt(root, VMActiveState(root), NO, YES));
    VMRequire(VMBound(state.value, machine), "store-state-unbound-or-cloned");
    // Store preparation never replaces or writes GrandSlam identity/profile.
    NSData *grandIdentity = VMReadAt(state.value, @"identity.json");
    NSData *grandAdi = VMReadAt(state.value, @"adi.pb");
    (void)grandIdentity; (void)grandAdi;
    VMFD store(VMOpenDirectoryAt(state.value, @"store", YES, YES));
    VMFD lock(VMLockAt(store.value, @".provider-lock"));
    NSData *existingIdentity = VMReadAt(store.value, @"identity.json", YES);
    NSData *existingAdi = VMReadAt(store.value, @"adi.pb", YES);
    VMRequire(existingIdentity || !existingAdi, "store-identity-missing-beside-profile");
    if (existingIdentity) (void)VMStoreIdentity(existingIdentity);
    if (existingAdi) { (void)VMStoreHeaders(store.value); return; }
    // SDK file writes are isolated from the authoritative Store directory.
    // Persist the independent identity before any HTTP; retry the exact same
    // identity after a failure, while keeping GrandSlam and old Store data.
    VMFD work(VMOpenDirectoryAt(store.value, @".native-preparing", YES, YES));
    if (existingIdentity) VMWriteAt(work.value, @"identity.json", existingIdentity);
    else {
        NSData *pendingIdentity = VMReadAt(work.value, @"identity.json", YES);
        if (pendingIdentity) (void)VMStoreIdentity(pendingIdentity);
    }
    NSData *pendingAdi = VMReadAt(work.value, @"adi.pb", YES);
    if (pendingAdi) {
        VMRequire(VMReadAt(work.value, @"identity.json", YES) != nil, "store-work-identity-missing");
        (void)VMStoreHeaders(work.value);
    }
    char path[MAXPATHLEN];
    VMRequire(fcntl(work.value, F_GETPATH, path) == 0, "store-directory-path-unavailable");
    struct stat pinnedDirectory; VMRequire(fstat(work.value, &pinnedDirectory) == 0, "store-directory-stat-failed");
    VMTransportContext context = {VMMonotonic() + 110.0, YES, 0, YES};
    aauth_client_options options = {}; options.transport = VMTransport; options.context = &context;
    VMStoreClient client;
    VMRequire(aauth_store_client_create(path, AAUTH_STORE_MACOS_ACCOUNTS, &options, nullptr, nullptr, &client.value) == AAUTH_OK,
        "invalid-store-sdk-state");
    NSData *createdIdentity = VMReadAt(work.value, @"identity.json");
    (void)VMStoreIdentity(createdIdentity);
    if (existingIdentity) VMRequire([existingIdentity isEqual:createdIdentity], "store-identity-replaced");
    else VMWriteAt(store.value, @"identity.json", createdIdentity);
    aauth_status result = aauth_store_client_provision(client.value);
    struct stat currentDirectory;
    VMRequire(lstat(path, &currentDirectory) == 0 && S_ISDIR(currentDirectory.st_mode) &&
        currentDirectory.st_dev == pinnedDirectory.st_dev && currentDirectory.st_ino == pinnedDirectory.st_ino,
        "store-directory-replaced");
    VMRequire(result == AAUTH_OK && VMMonotonic() <= context.deadline,
        "store-preparation-failed-identity-preserved");
    VMRequire([createdIdentity isEqual:VMReadAt(work.value, @"identity.json")] &&
        [createdIdentity isEqual:VMReadAt(store.value, @"identity.json")], "store-identity-replaced");
    (void)VMStoreHeaders(work.value);
    VMPublishStoreProfile(store.value, VMReadAt(work.value, @"adi.pb"));
    (void)VMStoreHeaders(store.value);
    VMRequire([grandIdentity isEqual:VMReadAt(state.value, @"identity.json")] &&
        [grandAdi isEqual:VMReadAt(state.value, @"adi.pb")], "grandslam-state-changed");
}
struct VMStoreSession {
    std::unique_ptr<apple_auth::ProvisioningSession> provisioning;
    apple_auth::HardwareId hardware;
    std::string machine, activeState, storeIdentityHash;
    dev_t stateDevice = 0, storeDevice = 0;
    ino_t stateInode = 0, storeInode = 0;
    double deadline;
};
static std::map<uint32_t, VMStoreSession> VMStoreSessions;
static std::string VMDataHash(NSData *data) {
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    char text[65];
    for (unsigned i = 0; i < sizeof digest; ++i) snprintf(text + 2*i, 3, "%02x", digest[i]);
    return text;
}
static void VMExpireStoreSessions(void) {
    for (auto current = VMStoreSessions.begin(); current != VMStoreSessions.end();) {
        if (current->second.deadline <= VMMonotonic()) current = VMStoreSessions.erase(current);
        else ++current;
    }
}
static NSDictionary *VMStoreBegin(int root, NSString *machine, NSDictionary *request) {
    VMExpireStoreSessions();
    VMRequire(VMStoreSessions.size() < 8, "store-session-limit");
    id challenge = request[@"challenge"];
    VMRequire([challenge isKindOfClass:NSData.class] && [challenge length] > 0 &&
        [challenge length] <= VMPayloadLimit, "invalid-store-challenge");
    NSString *active = VMActiveState(root);
    VMFD state(VMOpenDirectoryAt(root, active, NO, YES));
    VMRequire(VMBound(state.value, machine), "store-state-unbound-or-cloned");
    VMFD store(VMOpenDirectoryAt(state.value, @"store", NO, YES));
    VMFD lock(VMLockAt(store.value, @".provider-lock"));
    NSData *identityData = VMReadAt(store.value, @"identity.json");
    NSDictionary *identity = VMStoreIdentity(identityData);
    if (VMReadAt(store.value, @"adi.pb", YES)) (void)VMStoreHeaders(store.value);
    VMStoreSession session;
    struct stat stateIdentity, storeIdentity;
    VMRequire(fstat(state.value, &stateIdentity) == 0 && fstat(store.value, &storeIdentity) == 0,
        "store-session-directory-stat-failed");
    session.stateDevice = stateIdentity.st_dev; session.stateInode = stateIdentity.st_ino;
    session.storeDevice = storeIdentity.st_dev; session.storeInode = storeIdentity.st_ino;
    VMDecodeHex(identity[@"hardware_hash"], session.hardware.data(), session.hardware.size());
    time_t now = time(NULL);
    VMRequire(now >= 0 && (uint64_t)now <= UINT32_MAX, "store-clock-invalid");
    session.provisioning = std::make_unique<apple_auth::ProvisioningSession>(
        apple_auth::ByteView((const uint8_t *)[challenge bytes], [challenge length]),
        session.hardware, (uint32_t)now, apple_auth::ProfileKind::store);
    session.machine = machine.UTF8String;
    session.activeState = active.UTF8String;
    session.storeIdentityHash = VMDataHash(identityData);
    session.deadline = VMMonotonic() + 120.0;
    auto bytes = session.provisioning->request();
    NSData *clientData = [NSData dataWithBytes:bytes.data() length:bytes.size()];
    uint32_t identifier;
    do { arc4random_buf(&identifier, sizeof identifier); }
    while (!identifier || VMStoreSessions.count(identifier));
    VMStoreSessions.emplace(identifier, std::move(session));
    return @{@"sessionID":@(identifier), @"clientData":clientData, @"guid":identity[@"guid"]};
}
static uint32_t VMStoreSessionID(id value) {
    VMRequire([value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID(), "invalid-store-session-id");
    double numeric = [value doubleValue];
    VMRequire(std::isfinite(numeric) && numeric > 0 && numeric <= UINT32_MAX &&
        std::floor(numeric) == numeric, "invalid-store-session-id");
    return [value unsignedIntValue];
}
static void VMCheckStoreSessionBinding(int root, NSString *machine, const VMStoreSession &session,
                                      int state, int store) {
    VMRequire(session.machine == machine.UTF8String &&
        session.activeState == VMActiveState(root).UTF8String && VMBound(state, machine),
        "store-session-binding-changed");
    struct stat currentState, currentStore;
    VMRequire(fstat(state, &currentState) == 0 && fstat(store, &currentStore) == 0 &&
        currentState.st_dev == session.stateDevice && currentState.st_ino == session.stateInode &&
        currentStore.st_dev == session.storeDevice && currentStore.st_ino == session.storeInode,
        "store-session-directory-changed");
    VMRequire(session.storeIdentityHash == VMDataHash(VMReadAt(store, @"identity.json")),
        "store-identity-changed-during-session");
}
static NSDictionary *VMStoreCancel(int root, NSString *machine, NSDictionary *request) {
    VMExpireStoreSessions();
    uint32_t identifier = VMStoreSessionID(request[@"sessionID"]);
    // Idempotent for this token-authenticated, currently bound VM. A wrong
    // machine or changed active state never cancels another live exchange.
    VMFD state(VMOpenDirectoryAt(root, VMActiveState(root), NO, YES));
    VMRequire(VMBound(state.value, machine), "store-state-unbound-or-cloned");
    auto found = VMStoreSessions.find(identifier);
    if (found != VMStoreSessions.end()) {
        VMFD store(VMOpenDirectoryAt(state.value, @"store", NO, YES));
        VMCheckStoreSessionBinding(root, machine, found->second, state.value, store.value);
        VMStoreSessions.erase(found);
    }
    return @{@"cancelled":@YES};
}
static NSDictionary *VMStoreFinish(int root, NSString *machine, NSDictionary *request) {
    VMExpireStoreSessions();
    uint32_t identifier = VMStoreSessionID(request[@"sessionID"]);
    auto found = VMStoreSessions.find(identifier);
    VMRequire(found != VMStoreSessions.end(), "unknown-or-expired-store-session");
    // Consume once even for malformed finish data. A fresh challenge must
    // produce a new exchange; no cross-session or replay substitution.
    VMStoreSession session = std::move(found->second); VMStoreSessions.erase(found);
    VMRequire(session.machine == machine.UTF8String &&
        session.activeState == VMActiveState(root).UTF8String, "store-session-binding-changed");
    id trust = request[@"transportKey"], setting = request[@"settingInfo"];
    VMRequire([trust isKindOfClass:NSData.class] && [trust length] == 16 &&
        [setting isKindOfClass:NSData.class] && [setting length] > 0 && [setting length] <= VMPayloadLimit,
        "invalid-store-finish-material");
    VMFD state(VMOpenDirectoryAt(root, @(session.activeState.c_str()), NO, YES));
    VMRequire(VMBound(state.value, machine), "store-state-unbound-or-cloned");
    VMFD store(VMOpenDirectoryAt(state.value, @"store", NO, YES));
    VMFD lock(VMLockAt(store.value, @".provider-lock"));
    VMCheckStoreSessionBinding(root, machine, session, state.value, store.value);
    if (VMReadAt(store.value, @"adi.pb", YES)) (void)VMStoreHeaders(store.value);
    apple_auth::Block key; memcpy(key.data(), [trust bytes], key.size());
    apple_auth::Profile completed = session.provisioning->finish(
        apple_auth::ByteView((const uint8_t *)[setting bytes], [setting length]), key);
    VMRequire(completed.kind() == apple_auth::ProfileKind::store, "wrong-store-completed-profile");
    auto exported = completed.export_file(session.hardware, "adi.pb");
    apple_auth::Profile checked = apple_auth::Profile::import_file(exported, session.hardware, "adi.pb");
    VMRequire(checked.kind() == apple_auth::ProfileKind::store, "invalid-exported-store-profile");
    VMCheckStoreSessionBinding(root, machine, session, state.value, store.value);
    VMPublishStoreProfile(store.value, [NSData dataWithBytes:exported.data() length:exported.size()]);
    (void)VMStoreHeaders(store.value); // authenticated import validates publication
    return @{@"finished":@YES};
}
static void VMPrepareStore(void) {
    VMFD root(VMOpenRoot(NO)); VMPrepareStoreAtRoot(root.value, VMMachineHash());
}
static NSData *VMFrame(NSDictionary *payload) {
    NSData *body = [NSPropertyListSerialization dataWithPropertyList:payload
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    VMRequire(body.length > 0 && body.length <= VMPayloadLimit, "payload-size-invalid");
    uint32_t length = htonl((uint32_t)body.length);
    NSMutableData *frame = [NSMutableData dataWithBytes:&length length:4];
    [frame appendData:body]; return frame;
}
static BOOL VMWriteAll(int descriptor, NSData *data) {
    size_t done = 0;
    while (done < data.length) {
        ssize_t count = write(descriptor, (const char *)data.bytes + done, data.length - done);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return NO; done += (size_t)count;
    }
    return YES;
}
static char VMReadAuthenticatedRequest(int descriptor, const unsigned char token[32]) {
    unsigned char request[33]; size_t done = 0;
    double deadline = VMMonotonic() + 2.0;
    while (done < sizeof request) {
        double remaining = deadline - VMMonotonic();
        if (remaining <= 0) return NO;
        struct timeval timeout = {(time_t)remaining, (suseconds_t)((remaining - (time_t)remaining) * 1000000)};
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);
        ssize_t count = read(descriptor, request + done, sizeof request - done);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) return NO; done += (size_t)count;
    }
    unsigned difference = 0;
    for (size_t i = 0; i < 32; ++i) difference |= token[i] ^ request[i];
    return difference == 0 && (request[32] == 'P' || request[32] == 'S' || request[32] == 'J' || request[32] == 'F' || request[32] == 'C') ? request[32] : 0;
}
static BOOL VMReadSocketBytes(int descriptor, void *output, size_t count) {
    size_t done = 0; double deadline = VMMonotonic() + 2.0;
    while (done < count) {
        double remaining = deadline - VMMonotonic(); if (remaining <= 0) return NO;
        struct timeval timeout = {(time_t)remaining, (suseconds_t)((remaining - (time_t)remaining) * 1000000)};
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);
        ssize_t length = read(descriptor, (char *)output + done, count - done);
        if (length < 0 && errno == EINTR) continue;
        if (length <= 0) return NO; done += (size_t)length;
    }
    return YES;
}
static NSDictionary *VMReadRequestBody(int descriptor) {
    uint32_t framed;
    VMRequire(VMReadSocketBytes(descriptor, &framed, sizeof framed), "store-request-frame-missing");
    uint32_t length = ntohl(framed);
    VMRequire(length > 0 && length <= VMPayloadLimit, "store-request-size-invalid");
    NSMutableData *body = [NSMutableData dataWithLength:length];
    VMRequire(VMReadSocketBytes(descriptor, body.mutableBytes, body.length), "store-request-truncated");
    id request = [NSPropertyListSerialization propertyListWithData:body options:NSPropertyListImmutable format:NULL error:nil];
    VMRequire([request isKindOfClass:NSDictionary.class], "store-request-plist-invalid");
    return request;
}
static void VMServe(void) {
    const char *tokenText = getenv("VM_INDEPENDENT_IDENTITY_TOKEN");
    VMRequire(tokenText && strlen(tokenText) == 64, "server-token-invalid");
    unsigned char token[32];
    for (size_t i = 0; i < 32; ++i) {
        int high = tokenText[2*i], low = tokenText[2*i+1];
        auto hex = [](int c) { return c >= '0' && c <= '9' ? c - '0' :
            c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; };
        VMRequire(hex(high) >= 0 && hex(low) >= 0, "server-token-invalid");
        token[i] = (unsigned char)((hex(high) << 4) | hex(low));
    }
    // Preparation is explicit and separate from server startup and requests.
    VMFD root(VMOpenRoot(NO)); NSString *machine = VMMachineHash();
    (void)VMLoadPayload(root.value, machine);
    VMFD listener(socket(AF_INET, SOCK_STREAM, 0));
    VMRequire(listener.value >= 0, "server-socket-failed");
    fcntl(listener.value, F_SETFD, FD_CLOEXEC);
    struct sockaddr_in address = {}; address.sin_len = sizeof address;
    address.sin_family = AF_INET; address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    const char *requested = getenv("VM_INDEPENDENT_IDENTITY_PORT");
    if (requested && *requested) {
        char *end = nullptr; long port = strtol(requested, &end, 10);
        VMRequire(end && !*end && port >= 1024 && port <= 65535, "server-port-invalid");
        address.sin_port = htons((uint16_t)port);
    }
    VMRequire(bind(listener.value, (struct sockaddr *)&address, sizeof address) == 0 &&
        listen(listener.value, 8) == 0, "server-bind-failed");
    socklen_t size = sizeof address;
    VMRequire(getsockname(listener.value, (struct sockaddr *)&address, &size) == 0, "server-port-unavailable");
    printf("%u\n", ntohs(address.sin_port)); fflush(stdout);
    for (;;) { @autoreleasepool {
        VMExpireStoreSessions();
        struct pollfd event = {listener.value, POLLIN, 0};
        int available = poll(&event, 1, 1000);
        if (available == 0 || (available < 0 && errno == EINTR)) continue;
        VMRequire(available > 0, "server-poll-failed");
        VMFD connection(accept(listener.value, nullptr, nullptr));
        if (connection.value < 0) { if (errno == EINTR) continue; throw std::runtime_error("server-accept-failed"); }
        fcntl(connection.value, F_SETFD, FD_CLOEXEC);
        struct timeval timeout = {2, 0};
        setsockopt(connection.value, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof timeout);
        char operation = VMReadAuthenticatedRequest(connection.value, token);
        if (!operation) continue;
        try {
            NSDictionary *reply;
            if (operation == 'J' || operation == 'F' || operation == 'C') {
                NSDictionary *request = VMReadRequestBody(connection.value);
                reply = operation == 'J' ? VMStoreBegin(root.value, machine, request) :
                    operation == 'F' ? VMStoreFinish(root.value, machine, request) : VMStoreCancel(root.value, machine, request);
            } else reply = operation == 'S' ? VMLoadStorePayload(root.value, machine) : VMLoadPayload(root.value, machine);
            (void)VMWriteAll(connection.value, VMFrame(reply));
        }
        catch (...) { uint32_t zero = 0; (void)write(connection.value, &zero, sizeof zero); }
    }}
}
#ifndef VM_INDEPENDENT_PROVIDER_NO_MAIN
int main(int argc, const char **argv) { @autoreleasepool {
    umask(0077); signal(SIGPIPE, SIG_IGN);
    if (argc != 2) return 64;
    std::string command(argv[1]);
    if (command == "--status") {
        BOOL bound = NO, ready = NO, storeReady = NO;
        try {
            NSString *machine = VMMachineHash(); VMFD root(VMOpenRoot(NO));
            VMFD state(VMOpenDirectoryAt(root.value, VMActiveState(root.value), NO, YES));
            bound = VMBound(state.value, machine);
            if (bound) { (void)VMLoadPayload(root.value, machine); ready = YES;
                try { (void)VMLoadStorePayload(root.value, machine); storeReady = YES; } catch (...) {}
            }
        } catch (...) {}
        NSData *report = VMJSONData(@{@"ready":@(ready), @"bound":@(bound), @"needsPreparation":@(!ready), @"storeReady":@(storeReady)});
        (void)VMWriteAll(STDOUT_FILENO, report); puts(""); return 0;
    }
    @try { try {
        if (command == "--prepare") { VMPrepare(); puts("prepared"); return 0; }
        if (command == "--prepare-store") { VMPrepareStore(); puts("store-prepared"); return 0; }
        if (command == "--payload") {
            VMFD root(VMOpenRoot(NO));
            VMRequire(VMWriteAll(STDOUT_FILENO, VMFrame(VMLoadPayload(root.value, VMMachineHash()))), "payload-write-failed");
            return 0;
        }
        if (command == "--serve") { VMServe(); return 0; }
        return 64;
    } catch (const std::exception &error) {
        fprintf(stderr, "independent-identity: %s\n", error.what()); return 1;
    } } @catch (__unused NSException *error) {
        fputs("independent-identity: native-operation-failed\n", stderr); return 1;
    }
} }
#endif
