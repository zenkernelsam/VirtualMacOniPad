#import <Foundation/Foundation.h>
#include "../../vz/guest/AccountDiagnosticLog.h"
#include <sys/wait.h>
#include <stdlib.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)
static VMAccountDiagnosticGate concurrent = VM_ACCOUNT_DIAGNOSTIC_GATE_INIT;
static unsigned accepted;
static void *burst(void *unused) {
    (void)unused;
    for (unsigned n = 0; n < 10000; ++n)
        if (VMAccountDiagnosticAllow(&concurrent, 1, 0, NULL))
            __atomic_fetch_add(&accepted, 1, __ATOMIC_RELAXED);
    return NULL;
}
int main(int argc, char **argv) { @autoreleasepool {
    CHECK(argc == 2);
    VMAccountDiagnosticGate gate = VM_ACCOUNT_DIAGNOSTIC_GATE_INIT;
    uint64_t lost = 0;
    for (unsigned n = 0; n < 256; ++n) CHECK(VMAccountDiagnosticAllow(&gate, 1, 0, &lost));
    // Over 2048 lifetime events cannot permanently silence the next login.
    for (unsigned n = 0; n < 10000; ++n) CHECK(!VMAccountDiagnosticAllow(&gate, 2, 0, &lost));
    CHECK(VMAccountDiagnosticAllow(&gate, 2, 1, &lost) && lost == 10000);
    for (unsigned n = 1; n < 64; ++n) CHECK(VMAccountDiagnosticAllow(&gate, 2, 1, &lost));
    CHECK(!VMAccountDiagnosticAllow(&gate, 2, 1, &lost));
    CHECK(VMAccountDiagnosticAllow(&gate, 61, 0, &lost) && lost == 1);
    CHECK(VMAccountDiagnosticAllow(&gate, 0, 0, &lost));
    CHECK(!VMAccountDiagnosticAllow(&gate, NAN, 0, &lost));
    pthread_t threads[8];
    for (unsigned n = 0; n < 8; ++n) CHECK(!pthread_create(&threads[n], NULL, burst, NULL));
    for (unsigned n = 0; n < 8; ++n) CHECK(!pthread_join(threads[n], NULL));
    CHECK(accepted <= 256 && accepted > 0);
    CHECK(VMAccountDiagnosticAllow(&concurrent, 61, 0, NULL));
    CHECK(VMAccountDiagnosticImportant(@"forward-ok", @{@"err": @YES}));
    CHECK(VMAccountDiagnosticImportant(@"independent-anisette", @{@"ok": @NO, @"code": @0}));
    CHECK(!VMAccountDiagnosticImportant(@"independent-anisette", @{@"ok": @YES, @"code": @0}));
    NSDictionary *safe = VMAccountDiagnosticSafeValue(@{@"username": @"private@example.test",
        @"nested": @{@"token": @"private-secret", @"code": @(-43004)},
        @"errDesc": @"private-error", @"sel": @"fetchAnisetteData"}, @"", 0);
    NSData *json = [NSJSONSerialization dataWithJSONObject:safe options:0 error:nil];
    NSString *encoded = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    CHECK(![encoded containsString:@"private-"] && ![encoded containsString:@"private@example"]);
    CHECK([encoded containsString:@"-43004"] && [encoded containsString:@"fetchAnisetteData"]);
    const char *path = argv[1];
    char line[8192]; memset(line, 'X', sizeof(line)); line[sizeof(line)-1] = '\n';
    for (unsigned n = 0; n < 400; ++n) CHECK(!VMAccountDiagnosticAppend(path, line, sizeof(line)));
    char previous[1024], linkPath[1024], hardPath[1024], fifoPath[1024];
    snprintf(previous, sizeof(previous), "%s.previous", path);
    snprintf(linkPath, sizeof(linkPath), "%s.symlink", path);
    snprintf(hardPath, sizeof(hardPath), "%s.hardlink", path);
    snprintf(fifoPath, sizeof(fifoPath), "%s.fifo", path);
    struct stat st;
    CHECK(!stat(path, &st) && st.st_size <= 1048576 && (st.st_mode & 0777) == 0600);
    CHECK(!stat(previous, &st) && st.st_size <= 1048576 && (st.st_mode & 0777) == 0600);
    CHECK(!symlink(path, linkPath));
    CHECK(VMAccountDiagnosticAppend(linkPath, line, sizeof(line)) == -1);
    CHECK(!link(path, hardPath));
    CHECK(VMAccountDiagnosticAppend(hardPath, line, sizeof(line)) == -1);
    CHECK(!mkfifo(fifoPath, 0600));
    CHECK(VMAccountDiagnosticAppend(fifoPath, line, sizeof(line)) == -1);
    CHECK(VMAccountDiagnosticAppend(previous, line, 16385) == -1);
    puts("PASS recovery after 10000 drops, reserved errors, 8-thread burst, private fields, 400-line bounded rotation, link/FIFO rejection");
    return 0;
} }
