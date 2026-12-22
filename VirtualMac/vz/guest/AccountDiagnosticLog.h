// Bounded diagnostics only. No account, identity, signing or service changes.
#ifndef VM_ACCOUNT_DIAGNOSTIC_LOG_H
#define VM_ACCOUNT_DIAGNOSTIC_LOG_H
#include <pthread.h>
#include <math.h>
#include <stdint.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    pthread_mutex_t mutex;
    double start;
    unsigned normal, important;
    uint64_t dropped;
    int initialized;
} VMAccountDiagnosticGate;
#define VM_ACCOUNT_DIAGNOSTIC_GATE_INIT { PTHREAD_MUTEX_INITIALIZER, 0, 0, 0, 0, 0 }

// Independent quotas prevent a burst of successful operations from hiding
// the next error. A new monotonic minute recovers without restarting akd.
// Contention drops diagnostics rather than blocking authentication threads.
static inline int VMAccountDiagnosticAllow(VMAccountDiagnosticGate *gate,
        double now, int important, uint64_t *dropped) {
    if (!isfinite(now) || pthread_mutex_trylock(&gate->mutex)) return 0;
    if (!gate->initialized || now < gate->start || now - gate->start >= 60.0) {
        gate->initialized = 1;
        gate->start = now;
        gate->normal = gate->important = 0;
    }
    unsigned *count = important ? &gate->important : &gate->normal;
    unsigned limit = important ? 64 : 256;
    int allowed = *count < limit;
    if (allowed) {
        ++*count;
        if (dropped) *dropped = gate->dropped;
        gate->dropped = 0;
    } else if (gate->dropped != UINT64_MAX) {
        ++gate->dropped;
    }
    pthread_mutex_unlock(&gate->mutex);
    return allowed;
}

// Reject links, special files and another user's files before touching data.
static inline int VMAccountDiagnosticOpen(const char *path) {
    int fd = open(path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC |
                        O_NOFOLLOW | O_NONBLOCK, 0600);
    struct stat st;
    if (fd < 0) return -1;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_uid != getuid() ||
        st.st_nlink != 1 || fchmod(fd, 0600)) {
        close(fd);
        return -1;
    }
    return fd;
}

// Newly generated main and previous together hold at most 2 MiB (a legacy
// oversized file is retained on its first rotation). A nonblocking file lock
// coordinates different processes; reopening avoids stale rotated inodes.
// Caller supplies one complete line <=16 KiB. Errors affect diagnostics only.
static inline int VMAccountDiagnosticAppend(const char *path,
                                            const void *bytes, size_t length) {
    if (!path || !bytes || !length || length > 16384) return -1;
    char lockPath[1024], previousPath[1024];
    if (snprintf(lockPath, sizeof(lockPath), "%s.lock", path) >= (int)sizeof(lockPath) ||
        snprintf(previousPath, sizeof(previousPath), "%s.previous", path) >= (int)sizeof(previousPath)) return -1;
    int lock = VMAccountDiagnosticOpen(lockPath);
    if (lock < 0) return -1;
    if (flock(lock, LOCK_EX | LOCK_NB)) { close(lock); return -1; }
    int result = -1, fd = VMAccountDiagnosticOpen(path);
    struct stat st;
    if (fd < 0 || fstat(fd, &st)) goto finish;
    if (st.st_size > 1048576 - (off_t)length) {
        struct stat previous;
        if (!lstat(previousPath, &previous)) {
            if (!S_ISREG(previous.st_mode) || previous.st_uid != getuid() ||
                previous.st_nlink != 1 || (previous.st_mode & 0777) != 0600) goto finish;
        } else if (errno != ENOENT) goto finish;
        close(fd); fd = -1;
        if (rename(path, previousPath)) goto finish;
        fd = VMAccountDiagnosticOpen(path);
        if (fd < 0) goto finish;
    }
    // One write prevents interleaving a JSON line with another producer.
    result = write(fd, bytes, length) == (ssize_t)length ? 0 : -1;
finish:
    if (fd >= 0) close(fd);
    flock(lock, LOCK_UN);
    close(lock);
    return result;
}

#ifdef __OBJC__
#import <Foundation/Foundation.h>
static inline BOOL VMAccountDiagnosticImportant(NSString *tag, NSDictionary *details) {
    if ([tag containsString:@"fail"] || [tag containsString:@"error"] ||
        [tag containsString:@"crash"]) return YES;
    for (NSString *key in @[@"code", @"errCode", @"status"])
        if ([details[key] isKindOfClass:NSNumber.class] && [details[key] longLongValue]) return YES;
    if ([details[@"ok"] isKindOfClass:NSNumber.class] && ![details[@"ok"] boolValue]) return YES;
    id err = details[@"err"];
    return ([err isKindOfClass:NSNumber.class] && [err boolValue]) ||
           ([err isKindOfClass:NSString.class] && [err length] && ![err isEqual:@"nil"]);
}

// Preserve codes, stages, shapes and timing; omit obvious secret-bearing
// fields and free-form error descriptions, including nested dictionaries.
static inline id VMAccountDiagnosticSafeValue(id value, NSString *key, unsigned depth) {
    if (depth > 4) return @"[depth-limit]";
    NSString *lower = [key lowercaseString];
    for (NSString *word in @[@"password", @"token", @"username", @"email", @"dsid", @"machineid", @"header"])
        if ([lower containsString:word]) return @"[redacted]";
    if ([@[@"user", @"mid", @"errdesc", @"errunder", @"description"] containsObject:lower] ||
        ([lower isEqual:@"err"] && [value isKindOfClass:NSString.class])) return @"[redacted]";
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        for (id child in value) {
            if (result.count >= 32) break;
            if (![child isKindOfClass:NSString.class] || [child length] > 128) continue;
            result[child] = VMAccountDiagnosticSafeValue(value[child], child, depth + 1);
        }
        return result;
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *result = [NSMutableArray array];
        for (id child in value) {
            if (result.count >= 32) break;
            [result addObject:VMAccountDiagnosticSafeValue(child, key, depth + 1)];
        }
        return result;
    }
    if ([value isKindOfClass:NSString.class])
        return [value length] > 512 ? [value substringToIndex:512] : value;
    if ([value isKindOfClass:NSNumber.class] || value == NSNull.null) return value;
    return value ? NSStringFromClass([value class]) : @"nil";
}
#endif
#endif
