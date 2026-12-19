// Offline tests. The test-only transport rejects every request and never
// connects to Apple. Synthetic headers exercise only secure serialization.
#define VM_INDEPENDENT_PROVIDER_NO_MAIN 1
#define VM_INDEPENDENT_PROVIDER_TESTING 1
#include "../../vz/guest/independent-identity-provider.mm"

#define CHECK(expression) do { if (!(expression)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #expression); return 1; } } while (0)
template <typename Operation> static bool VMFails(Operation operation) {
    try { operation(); } catch (...) { return true; }
    return false;
}
int main(void) { @autoreleasepool {
    umask(0077);
    char temporary[] = "/tmp/virtualmac-independent-tests.XXXXXX";
    CHECK(mkdtemp(temporary));
    VMFD root(open(temporary, O_RDONLY | O_DIRECTORY | O_CLOEXEC));
    CHECK(root.value >= 0);
    NSString *machine = VMHash(@"synthetic-guest-machine:501");
    NSString *lookup = @"https://gsa.apple.com/grandslam/GsService2/lookup";
    CHECK(VMAllowedRequest(lookup, @"GET", @{}));
    CHECK(VMAllowedRequest(@"https://gsa.apple.com/grandslam/MidService/startMachineProvisioning", @"POST", @{}));
    CHECK(VMAllowedRequest(@"https://gsa.apple.com/grandslam/MidService/finishMachineProvisioning", @"POST", @{}));
    CHECK(!VMAllowedRequest(@"https://gsa.apple.com/grandslam/GsService2/startMachineProvisioning", @"POST", @{}));
    CHECK(!VMAllowedRequest(@"https://gsa.apple.com.evil.invalid/grandslam/GsService2/lookup", @"GET", @{}));
    CHECK(!VMAllowedRequest(@"http://gsa.apple.com/grandslam/GsService2/lookup", @"GET", @{}));
    CHECK(!VMAllowedRequest([lookup stringByAppendingString:@"?x=1"], @"GET", @{}));
    CHECK(!VMAllowedRequest(@"https://gsa.apple.com/grandslam/GsService2/authenticate", @"POST", @{}));
    CHECK(!VMAllowedRequest(lookup, @"GET", @{@"Cookie":@"account=value"}));
    CHECK(!VMAllowedRequest(lookup, @"GET", @{@"x":@"bad\r\nheader"}));
    puts("PASS official account-free provisioning endpoints and safe headers only");

    setenv("VM_INDEPENDENT_TEST_TRANSPORT", "fail", 1);
    CHECK(VMFails([&]{ VMPrepareAtRoot(root.value, machine); }));
    NSString *pendingName = [@"vm-state-initializing-" stringByAppendingString:machine];
    VMFD pending(VMOpenDirectoryAt(root.value, pendingName, NO, YES));
    NSData *firstIdentity = VMReadAt(pending.value, @"identity.json");
    CHECK(firstIdentity.length > 0 && VMBound(pending.value, machine));
    CHECK(VMReadAt(pending.value, @"adi.pb", YES) == nil);
    CHECK(VMFails([&]{ VMPrepareAtRoot(root.value, machine); }));
    CHECK([firstIdentity isEqual:VMReadAt(pending.value, @"identity.json")]);
    CHECK(!VMBound(pending.value, VMHash(@"clone-machine:501")));
    puts("PASS failed/retried preparation preserves the exact pending identity and rejects clone binding");

    VMFD heldLock(VMLockAt(root.value, @".initialization-lock"));
    CHECK(VMFails([&]{ VMPrepareAtRoot(root.value, machine); }));
    CHECK([firstIdentity isEqual:VMReadAt(pending.value, @"identity.json")]);
    close(heldLock.value); heldLock.value = -1;
    puts("PASS competing preparation lock fails without replacing state");

    VMTransportContext expired = {VMMonotonic() - 1, YES, 0};
    aauth_http_request request = {lookup.UTF8String, "GET", "{}", nullptr, 0};
    aauth_http_response response = {};
    CHECK(VMTransport(&expired, &request, &response) == AAUTH_NETWORK_ERROR);
    VMTransportContext offline = {VMMonotonic() + 110, NO, 0};
    CHECK(VMTransport(&offline, &request, &response) == AAUTH_NETWORK_ERROR && offline.requests == 0);
    puts("PASS expired preparation budget and offline transport deny HTTP");

    VMWriteAt(pending.value, @"adi.pb", [@"not-an-ADI-profile" dataUsingEncoding:NSUTF8StringEncoding]);
    VMClient corrupt;
    CHECK(VMFails([&]{ VMCreateClient(corrupt, VMSnapshot(pending.value, YES), &offline); }));
    CHECK(offline.requests == 0 && [firstIdentity isEqual:VMReadAt(pending.value, @"identity.json")]);
    puts("PASS malformed ADI state fails closed without network or identity replacement");

    CHECK(symlinkat("identity.json", pending.value, "unsafe-link") == 0);
    CHECK(VMFails([&]{ (void)VMReadAt(pending.value, @"unsafe-link"); }));
    CHECK(fchmodat(pending.value, "identity.json", 0644, 0) == 0);
    CHECK(VMFails([&]{ (void)VMReadAt(pending.value, @"identity.json"); }));
    CHECK(fchmodat(pending.value, "identity.json", 0600, 0) == 0);
    puts("PASS symlink and public state permissions are rejected");
    CHECK(mkfifoat(pending.value, "unsafe-fifo", 0600) == 0);
    CHECK(VMFails([&]{ (void)VMReadAt(pending.value, @"unsafe-fifo"); }));
    CHECK(VMFails([&]{ VMWriteAt(pending.value, @"unsafe-link", firstIdentity); }));
    CHECK(VMFails([&]{ VMWriteAt(pending.value, @"../outside", firstIdentity); }));
    VMWriteAt(pending.value, @"hardlink-source", firstIdentity);
    CHECK(linkat(pending.value, "hardlink-source", pending.value, "unsafe-hardlink", 0) == 0);
    CHECK(VMFails([&]{ (void)VMReadAt(pending.value, @"unsafe-hardlink"); }));
    CHECK(VMFails([&]{ VMWriteAt(pending.value, @"unsafe-hardlink", firstIdentity); }));
    // Restore a single-link identity by moving the extra link out of this
    // fixture's live state, preserving it as evidence instead of deleting it.
    CHECK(renameat(pending.value, "unsafe-hardlink", root.value, "kept-hardlink-evidence") == 0);


    VMProvisionHTTP *http = [VMProvisionHTTP new];
    __block NSURLRequest *redirect = [NSURLRequest requestWithURL:[NSURL URLWithString:lookup]];
    NSURLSession *unusedSession = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    NSURLSessionDataTask *unstartedTask = [unusedSession dataTaskWithRequest:redirect];
    NSHTTPURLResponse *redirectResponse = [[NSHTTPURLResponse alloc] initWithURL:redirect.URL
        statusCode:302 HTTPVersion:@"HTTP/1.1" headerFields:@{}];
    [http URLSession:unusedSession task:unstartedTask willPerformHTTPRedirection:redirectResponse newRequest:redirect
        completionHandler:^(NSURLRequest *value) { redirect = value; }];
    CHECK(http.rejected && redirect == nil);
    [unusedSession invalidateAndCancel];
    puts("PASS HTTPS redirect delegate rejects replacement requests");

    unsigned char token[32]; memset(token, 0x5a, sizeof token);
    unsigned char wire[33]; memcpy(wire, token, 32); wire[32] = 'P';
    int pair[2]; CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0);
    VMFD peer(pair[0]), reader(pair[1]);
    CHECK(write(peer.value, wire, sizeof wire) == sizeof wire);
    CHECK(VMReadAuthenticatedRequest(reader.value, token) == 'P');
    wire[32] = 'S';
    CHECK(write(peer.value, wire, sizeof wire) == sizeof wire);
    CHECK(VMReadAuthenticatedRequest(reader.value, token) == 'S');
    for (char operation : {'J', 'F', 'C'}) {
        wire[32] = operation;
        CHECK(write(peer.value, wire, sizeof wire) == sizeof wire);
        CHECK(VMReadAuthenticatedRequest(reader.value, token) == operation);
    }
    wire[32] = 'P';
    wire[0] ^= 1;
    CHECK(write(peer.value, wire, sizeof wire) == sizeof wire);
    CHECK(!VMReadAuthenticatedRequest(reader.value, token));
    wire[0] ^= 1; wire[32] = 'Q';
    CHECK(write(peer.value, wire, sizeof wire) == sizeof wire);
    CHECK(!VMReadAuthenticatedRequest(reader.value, token));
    CHECK(write(peer.value, token, 8) == 8);
    close(peer.value); peer.value = -1;
    CHECK(!VMReadAuthenticatedRequest(reader.value, token));
    puts("PASS server accepts only complete authenticated supported requests");

    CHECK(VMAllowedStoreRequest(@"https://bag.itunes.apple.com/bag.xml?os=OS%20X&osVersion=13.1&deviceClass=Macintosh&product=TestFlight&productVersion=4.4.0&profile=Accounts&profileVersion=1&format=json", @"GET", @{}));
    CHECK(VMAllowedStoreRequest(@"https://auth.itunes.apple.com/auth/v1/otp/1.5/finish", @"POST", @{}));
    CHECK(!VMAllowedStoreRequest(@"https://auth.itunes.apple.com/auth/v1/native", @"POST", @{}));
    CHECK(!VMAllowedStoreRequest(@"https://bag.itunes.apple.com/bag.xml?profile=Accounts", @"GET", @{}));
    CHECK(!VMAllowedStoreRequest(@"https://auth.itunes.apple.com/auth/v1/otp/1.5/finish", @"POST", @{@"Authorization":@"account"}));
    CHECK(renameat(root.value, pendingName.fileSystemRepresentation, root.value, "vm-state-a") == 0);
    NSData *preservedGrandAdi = VMReadAt(pending.value, @"adi.pb");
    CHECK(VMFails([&]{ VMPrepareStoreAtRoot(root.value, machine); }));
    VMFD store(VMOpenDirectoryAt(pending.value, @"store", NO, YES));
    NSData *storeIdentity = VMReadAt(store.value, @"identity.json");
    CHECK([VMStoreIdentity(storeIdentity) isKindOfClass:NSDictionary.class]);
    CHECK(VMFails([&]{ VMPrepareStoreAtRoot(root.value, machine); }));
    CHECK([storeIdentity isEqual:VMReadAt(store.value, @"identity.json")]);
    CHECK([firstIdentity isEqual:VMReadAt(pending.value, @"identity.json")] &&
        [preservedGrandAdi isEqual:VMReadAt(pending.value, @"adi.pb")]);
    CHECK(VMFails([&]{ (void)VMLoadStorePayload(root.value, machine); }));
    CHECK(VMFails([&]{ VMPrepareStoreAtRoot(root.value, VMHash(@"another-clone")); }));
    VMWriteAt(store.value, @"adi.pb", [@"bad-store-profile" dataUsingEncoding:NSUTF8StringEncoding]);
    CHECK(VMFails([&]{ VMPrepareStoreAtRoot(root.value, machine); }));
    CHECK([storeIdentity isEqual:VMReadAt(store.value, @"identity.json")]);
    puts("PASS Store endpoint scope, failed prepare preserves independent Store and GrandSlam identities, cloned/malformed profiles fail closed");

    // Session policy tests never manufacture a valid SP exchange. Dummy
    // handles cover binding/expiry/replay gates; real challenge tests are in
    // the isolated HTTPS integration probe.
    VMStoreSessions.clear();
    for (uint32_t identifier = 1; identifier <= 8; ++identifier) {
        VMStoreSession session; session.deadline = VMMonotonic() + 120;
        VMStoreSessions.emplace(identifier, std::move(session));
    }
    CHECK(VMFails([&]{ (void)VMStoreBegin(root.value, machine, @{@"challenge":[NSData dataWithBytes:"x" length:1]}); }));
    VMStoreSessions.begin()->second.deadline = VMMonotonic() - 1;
    VMExpireStoreSessions(); CHECK(VMStoreSessions.size() == 7);
    VMStoreSessions.clear();
    VMStoreSession pendingSession; pendingSession.deadline = VMMonotonic() + 120;
    pendingSession.machine = machine.UTF8String; pendingSession.activeState = "vm-state-a";
    VMStoreSessions.emplace(123, std::move(pendingSession));
    CHECK(VMFails([&]{ (void)VMStoreFinish(root.value, machine, @{@"sessionID":@123}); }));
    CHECK(VMStoreSessions.count(123) == 0);
    CHECK(VMFails([&]{ (void)VMStoreFinish(root.value, machine, @{@"sessionID":@123}); }));
    CHECK(VMFails([&]{ (void)VMStoreBegin(root.value, machine, @{@"challenge":@"invalid"}); }));
    NSData *requestFrame = VMFrame(@{@"challenge":[NSData dataWithBytes:"synthetic" length:9]});
    int bodyPair[2]; CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, bodyPair) == 0);
    VMFD bodyPeer(bodyPair[0]), bodyReader(bodyPair[1]);
    CHECK(VMWriteAll(bodyPeer.value, requestFrame));
    CHECK([VMReadRequestBody(bodyReader.value)[@"challenge"] isKindOfClass:NSData.class]);
    uint32_t oversized = htonl(65537); CHECK(write(bodyPeer.value, &oversized, 4) == 4);
    CHECK(VMFails([&]{ (void)VMReadRequestBody(bodyReader.value); }));
    puts("PASS Store J/F session capacity, expiry, replay consumption and framed body validation");
    CHECK(VMFails([&]{ (void)VMStoreSessionID(@YES); }));
    CHECK(VMFails([&]{ (void)VMStoreSessionID(@1.25); }));
    CHECK(VMFails([&]{ (void)VMStoreSessionID(@0); }));
    CHECK(VMFails([&]{ (void)VMStoreSessionID(@4294967296ULL); }));
    CHECK(VMStoreSessionID(@4294967295ULL) == UINT32_MAX);
    struct stat stateIdentity, storeIdentityStat;
    CHECK(fstat(pending.value, &stateIdentity) == 0 && fstat(store.value, &storeIdentityStat) == 0);
    VMStoreSession cancellable;
    cancellable.deadline = VMMonotonic() + 120; cancellable.machine = machine.UTF8String;
    cancellable.activeState = "vm-state-a"; cancellable.storeIdentityHash = VMDataHash(storeIdentity);
    cancellable.stateDevice = stateIdentity.st_dev; cancellable.stateInode = stateIdentity.st_ino;
    cancellable.storeDevice = storeIdentityStat.st_dev; cancellable.storeInode = storeIdentityStat.st_ino;
    VMStoreSessions.emplace(555, std::move(cancellable));
    CHECK(VMFails([&]{ (void)VMStoreCancel(root.value, VMHash(@"wrong-machine"), @{@"sessionID":@555}); }));
    CHECK(VMStoreSessions.count(555) == 1);
    CHECK([VMStoreCancel(root.value, machine, @{@"sessionID":@555})[@"cancelled"] boolValue]);
    CHECK(VMStoreSessions.count(555) == 0);
    CHECK([VMStoreCancel(root.value, machine, @{@"sessionID":@555})[@"cancelled"] boolValue]);
    CHECK([firstIdentity isEqual:VMReadAt(pending.value, @"identity.json")] &&
        [preservedGrandAdi isEqual:VMReadAt(pending.value, @"adi.pb")]);
    VMFD mappedStore(openat(store.value, "adi.pb", O_RDONLY | O_NOFOLLOW));
    NSData *oldProfile = VMReadAt(store.value, @"adi.pb");
    struct stat originalInode, freshInode;
    CHECK(fstat(mappedStore.value, &originalInode) == 0);
    VMPublishStoreProfile(store.value, [@"new-opaque-profile-test" dataUsingEncoding:NSUTF8StringEncoding]);
    VMFD newStore(openat(store.value, "adi.pb", O_RDONLY | O_NOFOLLOW));
    CHECK(fstat(newStore.value, &freshInode) == 0 && originalInode.st_ino != freshInode.st_ino);
    char oldBytes[64] = {}; CHECK(pread(mappedStore.value, oldBytes, oldProfile.length, 0) == (ssize_t)oldProfile.length);
    CHECK(memcmp(oldBytes, oldProfile.bytes, oldProfile.length) == 0);
    puts("PASS Store C cancel is authenticated, bound, idempotent; invalid IDs reject and profile publication preserves old inode");


    NSString *mid = [@"M" stringByPaddingToLength:80 withString:@"M" startingAtIndex:0];
    NSString *otp = [@"O" stringByPaddingToLength:40 withString:@"O" startingAtIndex:0];
    NSDictionary *headers = @{@"X-Apple-I-MD-M":mid, @"X-Apple-I-MD":otp,
        @"X-Apple-I-MD-RINFO":@"123456", @"X-Apple-I-MD-LU":@"synthetic-local-user",
        @"X-Mme-Device-Id":@"aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"};
    NSDictionary *payload = VMPayloadForHeaders(headers);
    NSData *frame = VMFrame(payload);
    CHECK(frame.length > 4);
    uint32_t length; memcpy(&length, frame.bytes, 4);
    CHECK(ntohl(length) + 4 == frame.length);
    NSDictionary *restored = [NSPropertyListSerialization propertyListWithData:
        [frame subdataWithRange:NSMakeRange(4, frame.length - 4)] options:0 format:nil error:nil];
    CHECK([restored[@"independentEnabled"] boolValue] &&
        [restored[@"nativeHeaders"] isEqual:headers] && [restored[@"anisetteArchive"] isKindOfClass:NSData.class]);
    CHECK(VMFails([&]{ (void)VMPayloadForHeaders(@{}); }));
    puts("PASS real AKAnisetteData secure archive roundtrip and binary framed payload");
    printf("test evidence kept at %s; no accounts or network used\n", temporary);
    return 0;
} }
