#!/usr/bin/env python3
"""Account-free native Store provider integration test, explicitly opt-in.

Compiles the production provider into a private fixture harness. It writes only
new /tmp state, never reads a user's identity, and never calls SDK login APIs.
HTTPS requests use the same production endpoint/TLS policy. Evidence is kept.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import subprocess
import tempfile

HARNESS = r'''
#define VM_INDEPENDENT_PROVIDER_NO_MAIN 1
#include "@PROVIDER@"
static NSDictionary *LiveHTTP(VMTransportContext &context, NSString *url, NSDictionary *headers, NSDictionary *body) {
    NSData *headerData = VMJSONData(headers);
    NSData *bodyData = body ? [NSPropertyListSerialization dataWithPropertyList:body format:NSPropertyListXMLFormat_v1_0 options:0 error:nil] : nil;
    std::string headerText((const char *)headerData.bytes, headerData.length);
    aauth_http_request request = {url.UTF8String, body ? "POST" : "GET", headerText.c_str(), (const uint8_t *)bodyData.bytes, bodyData.length};
    aauth_http_response response = {};
    VMRequire(VMTransport(&context, &request, &response) == AAUTH_OK, "live-https-failed");
    NSData *data = [NSData dataWithBytes:response.body.data length:response.body.size];
    aauth_client_buffer_free(&response.body); aauth_client_buffer_free(&response.headers_json);
    id result = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (!result) result = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil];
    VMRequire([result isKindOfClass:NSDictionary.class], "invalid-live-response"); return result;
}
static NSData *LiveBinary(id value) {
    if ([value isKindOfClass:NSData.class]) return value;
    VMRequire([value isKindOfClass:NSString.class], "invalid-live-binary-field");
    NSData *data = [[NSData alloc] initWithBase64EncodedString:value options:0];
    VMRequire(data != nil, "invalid-live-binary-field"); return data;
}
static NSDictionary *LiveWire(int root, NSString *machine, char operation, NSDictionary *body, bool correctToken = true) {
    unsigned char token[32]; memset(token, 0x5a, sizeof token);
    int descriptors[2]; VMRequire(socketpair(AF_UNIX, SOCK_STREAM, 0, descriptors) == 0, "socketpair-failed");
    VMFD sender(descriptors[0]), receiver(descriptors[1]);
    unsigned char request[33]; memcpy(request, token, 32); request[32] = operation;
    if (!correctToken) request[0] ^= 1;
    VMRequire(write(sender.value, request, sizeof request) == sizeof request, "wire-write-failed");
    if (body) VMRequire(VMWriteAll(sender.value, VMFrame(body)), "wire-write-failed");
    char accepted = VMReadAuthenticatedRequest(receiver.value, token);
    if (!accepted) return nil;
    if (accepted == 'S') return VMLoadStorePayload(root, machine);
    NSDictionary *decoded = VMReadRequestBody(receiver.value);
    if (accepted == 'J') return VMStoreBegin(root, machine, decoded);
    if (accepted == 'F') return VMStoreFinish(root, machine, decoded);
    VMRequire(accepted == 'C', "invalid-live-operation"); return VMStoreCancel(root, machine, decoded);
}
int main(void) { @autoreleasepool {
    umask(0077); signal(SIGPIPE, SIG_IGN);
    char directory[] = "/tmp/virtualmac-store-live.XXXXXX";
    VMRequire(mkdtemp(directory) != nullptr, "fixture-directory-failed");
    VMFD root(open(directory, O_RDONLY | O_DIRECTORY | O_CLOEXEC));
    NSString *machine = VMHash(@"store-provider-private-fixture");
    VMFD state(VMOpenDirectoryAt(root.value, @"vm-state-a", YES, YES));
    VMWriteAt(state.value, @"machine-binding.json", VMJSONData(@{@"version":@1, @"machineHash":machine}));
    // Opaque sentinels prove Store never reads/writes the GrandSlam protocol.
    NSData *grandIdentity = [@"{\"fixture\":\"unchanged-grand-identity\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *grandAdi = [@"unchanged-grand-profile" dataUsingEncoding:NSUTF8StringEncoding];
    VMWriteAt(state.value, @"identity.json", grandIdentity); VMWriteAt(state.value, @"adi.pb", grandAdi);
    try {
        double started = VMMonotonic(); VMPrepareStoreAtRoot(root.value, machine);
        VMFD store(VMOpenDirectoryAt(state.value, @"store", NO, YES));
        NSData *identity = VMReadAt(store.value, @"identity.json"), *oldProfile = VMReadAt(store.value, @"adi.pb");
        NSDictionary *firstHeaders = LiveWire(root.value, machine, 'S', nil);
        VMRequire([firstHeaders[@"storeEnabled"] boolValue], "initial-store-payload-failed");
        VMPrepareStoreAtRoot(root.value, machine);
        VMRequire([identity isEqual:VMReadAt(store.value, @"identity.json")] && [oldProfile isEqual:VMReadAt(store.value, @"adi.pb")], "repeat-prepare-changed-state");
        VMFD oldMapping(openat(store.value, "adi.pb", O_RDONLY | O_NOFOLLOW));
        struct stat oldInode; VMRequire(fstat(oldMapping.value, &oldInode) == 0, "old-profile-stat-failed");
        NSDictionary *description = VMStoreIdentity(identity); NSString *device = description[@"device_id"];
        VMTransportContext network = {VMMonotonic() + 110, YES, 0, YES};
        NSDictionary *adiHeaders = @{@"User-Agent":@"iTunes/12.9.5 (Macintosh; OS X 10.14.5) AppleWebKit/607.2.6", @"Content-Type":@"application/x-apple-plist"};
        NSDictionary *bag = LiveHTTP(network, @"https://init.itunes.apple.com/bag.xml?ix=6", adiHeaders, nil);
        NSDictionary *headers = @{@"User-Agent":@"akd/1.0", @"Content-Type":@"application/x-www-form-urlencoded", @"X-Mme-Device-Id":device,
            @"X-Apple-I-MD-LU":[[device dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0], @"X-Apple-Client-App-Name":@"akd",
            @"X-Apple-I-TimeZone":@"UTC", @"X-Apple-Locale":@"en_US", @"X-MMe-Client-Info":@"<MacBookPro18,3> <macOS;13.1;22C65> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"};
        NSDictionary *lookup = LiveHTTP(network, @"https://gsa.apple.com/grandslam/GsService2/lookup", headers, nil);
        NSDictionary *start = LiveHTTP(network, lookup[@"urls"][@"midStartProvisioning"], headers, @{@"Header":@{}, @"Request":@{}})[@"Response"];
        NSData *challenge = LiveBinary(start[@"spim"]);
        NSDictionary *begin = LiveWire(root.value, machine, 'J', @{@"challenge":challenge});
        NSString *endpoint = bag[@"amd-finish-provisioning"] ?: bag[@"urlBag"][@"amd-finish-provisioning"];
        NSDictionary *finish = LiveHTTP(network, endpoint, adiHeaders, @{@"clientData":[begin[@"clientData"] base64EncodedStringWithOptions:0], @"guid":begin[@"guid"]});
        NSDictionary *finishRequest = @{@"sessionID":begin[@"sessionID"], @"transportKey":LiveBinary(finish[@"transportKey"]), @"settingInfo":LiveBinary(finish[@"settingInfo"])};
        VMRequire([LiveWire(root.value, machine, 'F', finishRequest)[@"finished"] boolValue], "live-store-finish-failed");
        bool replayRejected = false; try { (void)LiveWire(root.value, machine, 'F', finishRequest); } catch (...) { replayRejected = true; }
        VMRequire(replayRejected, "finish-replay-not-rejected");
        VMFD published(openat(store.value, "adi.pb", O_RDONLY | O_NOFOLLOW)); struct stat newInode;
        VMRequire(fstat(published.value, &newInode) == 0 && newInode.st_ino != oldInode.st_ino, "profile-inode-was-overwritten");
        NSMutableData *stillMapped = [NSMutableData dataWithLength:oldProfile.length];
        VMRequire(pread(oldMapping.value, stillMapped.mutableBytes, stillMapped.length, 0) == (ssize_t)stillMapped.length && [oldProfile isEqual:stillMapped], "old-profile-was-lost");
        NSDictionary *cancelBegin = LiveWire(root.value, machine, 'J', @{@"challenge":challenge});
        VMRequire(LiveWire(root.value, machine, 'C', @{@"sessionID":cancelBegin[@"sessionID"]}, false) == nil && VMStoreSessions.count([cancelBegin[@"sessionID"] unsignedIntValue]), "unauthenticated-cancel-consumed-session");
        VMRequire([LiveWire(root.value, machine, 'C', @{@"sessionID":cancelBegin[@"sessionID"]})[@"cancelled"] boolValue], "cancel-failed");
        VMRequire([LiveWire(root.value, machine, 'C', @{@"sessionID":cancelBegin[@"sessionID"]})[@"cancelled"] boolValue], "cancel-not-idempotent");
        NSDictionary *failedBegin = LiveWire(root.value, machine, 'J', @{@"challenge":challenge});
        NSData *latestProfile = VMReadAt(store.value, @"adi.pb");
        bool malformedRejected = false;
        try { (void)LiveWire(root.value, machine, 'F', @{@"sessionID":failedBegin[@"sessionID"], @"transportKey":[NSMutableData dataWithLength:16], @"settingInfo":[NSData dataWithBytes:"bad" length:3]}); } catch (...) { malformedRejected = true; }
        VMRequire(malformedRejected && [latestProfile isEqual:VMReadAt(store.value, @"adi.pb")], "failed-finish-lost-old-profile");
        VMRequire([identity isEqual:VMReadAt(store.value, @"identity.json")] && [grandIdentity isEqual:VMReadAt(state.value, @"identity.json")] && [grandAdi isEqual:VMReadAt(state.value, @"adi.pb")], "identity-was-modified");
        NSDictionary *payload = LiveWire(root.value, machine, 'S', nil);
        NSDictionary *report = @{@"prepared":@YES, @"finished":@YES, @"storeIdentityUnchanged":@YES, @"grandSlamBytesUnchanged":@YES,
            @"cancelAuthenticatedAndIdempotent":@YES, @"replayRejected":@(replayRejected), @"malformedFinishPreservedProfile":@(malformedRejected),
            @"oldMappedProfilePreserved":@YES, @"midLength":@([payload[@"storeHeaders"][@"X-Apple-AMD-M"] length]), @"otpLength":@([payload[@"storeHeaders"][@"X-Apple-AMD"] length]),
            @"sessionCountAfterTests":@(VMStoreSessions.size()), @"exchangeHTTPSRequests":@(network.requests), @"seconds":@(VMMonotonic()-started),
            @"privateFixture":@(directory), @"accountLoginAttempted":@NO, @"userStateAccessed":@NO};
        NSData *json = VMJSONData(report); fwrite(json.bytes, 1, json.length, stdout); puts(""); return 0;
    } catch (const std::exception &error) { fprintf(stderr, "live Store test failed: %s\n", error.what()); fprintf(stderr, "fixture retained: %s\n", directory); return 1; }
}}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--live', action='store_true', help='explicitly permit account-free Apple provisioning HTTPS')
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    if not args.live:
        parser.error('--live is required; the default does not contact Apple')
    repo = Path(__file__).resolve().parents[2]
    output = args.output or Path(tempfile.mkdtemp(prefix='virtualmac-store-evidence-'))
    output.mkdir(parents=True, exist_ok=True)
    dependency = repo / 'third-party/apple-auth/prebuilt/macos-arm64_x86_64'
    library = dependency / 'libapple_auth.a'
    expected = '69ee8eb959aabaf5b4444fc57958d98d037ff2897f8684c1c034186d9f7bddca'
    if hashlib.sha256(library.read_bytes()).hexdigest() != expected:
        raise RuntimeError('native dependency fingerprint mismatch')
    provider = repo / 'vz/guest/independent-identity-provider.mm'
    source_hash = hashlib.sha256(provider.read_bytes()).hexdigest()
    source = output / 'live-store-test.mm'
    source.write_text(HARNESS.replace('@PROVIDER@', str(provider)))
    binary = output / 'live-store-test'
    command = ['xcrun', 'clang++', '-std=c++20', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra', '-Werror',
               '-Wno-unused-function', '-fsanitize=address,undefined', '-I', str(dependency / 'Headers'), str(source),
               str(library), '-framework', 'Foundation', '-framework', 'IOKit', '-framework', 'Security', '-lcurl', '-lz', '-o', str(binary)]
    subprocess.run(command, check=True)
    with (output / 'events.txt').open('w') as errors, (output / 'result.json').open('w') as results:
        result = subprocess.run([str(binary)], stdout=results, stderr=errors, timeout=240)
    if hashlib.sha256(provider.read_bytes()).hexdigest() != source_hash:
        raise RuntimeError('provider changed while the live regression was running')
    receipt = {'source_sha256': source_hash, 'library_sha256': expected,
               'exit_code': result.returncode, 'evidence': str(output), 'account_login_attempted': False, 'user_state_accessed': False}
    (output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    if result.returncode:
        raise RuntimeError(f'live Store regression failed; inspect {output / "events.txt"}')
    print((output / 'result.json').read_text())


if __name__ == '__main__':
    main()
