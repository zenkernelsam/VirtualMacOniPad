#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <signal.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <libproc.h>
#include <math.h>
#include <stdatomic.h>

typedef struct { pid_t pid; struct timeval started; } VMGuestAkdSnapshot;
static NSString * const VMGuestAkdPath =
    @"/System/Library/PrivateFrameworks/AuthKit.framework/Versions/A/Support/akd";

static BOOL VMGuestAkdMatches(struct kinfo_proc *process, VMGuestAkdSnapshot *snapshot)
{
    if (process->kp_eproc.e_ucred.cr_uid != getuid() ||
        strcmp(process->kp_proc.p_comm, "akd")) return NO;
    char path[PROC_PIDPATHINFO_MAXSIZE] = {0};
    if (proc_pidpath(process->kp_proc.p_pid, path, sizeof(path)) <= 0 ||
        strcmp(path, VMGuestAkdPath.fileSystemRepresentation)) return NO;
    snapshot->pid = process->kp_proc.p_pid;
    snapshot->started = process->kp_proc.p_starttime;
    return snapshot->pid > 1;
}

static VMGuestAkdSnapshot VMCurrentGuestAkd(void)
{
    VMGuestAkdSnapshot result = {.pid = -1};
    int vm = 0; size_t vmSize = sizeof(vm);
    if (sysctlbyname("kern.hv_vmm_present", &vm, &vmSize, NULL, 0) || vm != 1)
        return result;
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0}; size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) || !size) return result;
    struct kinfo_proc *processes = malloc(size);
    if (!processes) return result;
    if (!sysctl(mib, 4, processes, &size, NULL, 0))
        for (size_t i = 0; i < size / sizeof(*processes); i++)
            if (VMGuestAkdMatches(&processes[i], &result)) break;
    free(processes); return result;
}

static BOOL VMGuestAkdWakeAllowed(void)
{
    int vm = 0; size_t size = sizeof(vm);
    return getuid() >= 501 && !sysctlbyname("kern.hv_vmm_present", &vm, &size, NULL, 0) &&
        size == sizeof(vm) && vm == 1;
}

static BOOL VMGuestAkdUnchanged(VMGuestAkdSnapshot original)
{
    struct kinfo_proc process = {0}; size_t size = sizeof(process);
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, original.pid};
    VMGuestAkdSnapshot now = {.pid = -1};
    return original.pid > 1 && !sysctl(mib, 4, &process, &size, NULL, 0) &&
        size == sizeof(process) && VMGuestAkdMatches(&process, &now) &&
        now.pid == original.pid && now.started.tv_sec == original.started.tv_sec &&
        now.started.tv_usec == original.started.tv_usec;
}

static BOOL VMGuestBridgeMapped(NSString *mapping, pid_t pid)
{
    if (pid <= 1 || !mapping.length) return NO;
    NSString *pidHeader = [NSString stringWithFormat:@"[%d]", pid];
    return [mapping containsString:pidHeader] &&
        [mapping containsString:@"/Library/VirtualMac/SEPBridgeCompat.dylib"];
}

static BOOL VMRefreshGuestAkdSnapshot(VMGuestAkdSnapshot original)
{
    if (!VMGuestAkdUnchanged(original)) return NO;
    if (kill(original.pid, SIGTERM)) return NO;
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 2.0;
    while (VMGuestAkdUnchanged(original) &&
        NSProcessInfo.processInfo.systemUptime < deadline)
        [NSThread sleepForTimeInterval:0.05];
    return !VMGuestAkdUnchanged(original) || kill(original.pid, SIGKILL) == 0;
}
static BOOL VMStoreIdentityReady(NSDictionary *status)
{
    id value = status[@"storeReady"];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

static NSString * const VMGuestAccountsdPath =
    @"/System/Library/Frameworks/Accounts.framework/Versions/A/Support/accountsd";

static BOOL VMGuestAccountsdMatches(struct kinfo_proc *process, VMGuestAkdSnapshot *snapshot)
{
    if (process->kp_eproc.e_ucred.cr_uid != getuid() ||
        strcmp(process->kp_proc.p_comm, "accountsd")) return NO;
    char path[PROC_PIDPATHINFO_MAXSIZE] = {0};
    if (proc_pidpath(process->kp_proc.p_pid, path, sizeof(path)) <= 0 ||
        strcmp(path, VMGuestAccountsdPath.fileSystemRepresentation)) return NO;
    snapshot->pid = process->kp_proc.p_pid;
    snapshot->started = process->kp_proc.p_starttime;
    return snapshot->pid > 1;
}

static VMGuestAkdSnapshot VMCurrentGuestAccountsd(void)
{
    VMGuestAkdSnapshot result = {.pid = -1};
    if (!VMGuestAkdWakeAllowed()) return result;
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0}; size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) || !size) return result;
    struct kinfo_proc *processes = malloc(size);
    if (!processes) return result;
    if (!sysctl(mib, 4, processes, &size, NULL, 0))
        for (size_t i = 0; i < size / sizeof(*processes); i++)
            if (VMGuestAccountsdMatches(&processes[i], &result)) break;
    free(processes); return result;
}

static BOOL VMGuestAccountsdUnchanged(VMGuestAkdSnapshot original)
{
    struct kinfo_proc process = {0}; size_t size = sizeof(process);
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, original.pid};
    VMGuestAkdSnapshot now = {.pid = -1};
    return original.pid > 1 && !sysctl(mib, 4, &process, &size, NULL, 0) &&
        size == sizeof(process) && VMGuestAccountsdMatches(&process, &now) &&
        now.pid == original.pid && now.started.tv_sec == original.started.tv_sec &&
        now.started.tv_usec == original.started.tv_usec;
}

static BOOL VMGuestStoreAdapterMapped(NSString *mapping, pid_t pid)
{
    if (pid <= 1 || !mapping.length ||
        [mapping containsString:@"has not fully started"]) return NO;
    NSString *header = [NSString stringWithFormat:@"accountsd [%d]", pid];
    BOOL process = NO, executable = NO, library = NO;
    for (NSString *line in [mapping componentsSeparatedByCharactersInSet:
        NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceCharacterSet];
        if ([trimmed hasPrefix:@"Process:"] && [trimmed hasSuffix:header]) process = YES;
        if ([trimmed hasPrefix:@"Path:"] &&
            [[trimmed substringFromIndex:5] stringByTrimmingCharactersInSet:
                NSCharacterSet.whitespaceCharacterSet].length)
            executable = [[[trimmed substringFromIndex:5] stringByTrimmingCharactersInSet:
                NSCharacterSet.whitespaceCharacterSet] isEqualToString:VMGuestAccountsdPath];
        // vmmap's mapped-region records end in the full image path. Ignore
        // diagnostic text, similarly named backups, and environment strings.
        if ([trimmed hasPrefix:@"__"] &&
            [trimmed hasSuffix:@" /Library/VirtualMac/AMSStoreCompat.dylib"])
            library = YES;
    }
    return process && executable && library;
}

static NSString * const VMGuestStoreProxyPath =
    @"/System/Library/PrivateFrameworks/CommerceKit.framework/Versions/A/Resources/storeuid.app/Contents/MacOS/storeuid";

static BOOL VMGuestStoreProxyMatches(struct kinfo_proc *process, VMGuestAkdSnapshot *snapshot)
{
    if (process->kp_eproc.e_ucred.cr_uid != getuid() || strcmp(process->kp_proc.p_comm,"storeuid")) return NO;
    char path[PROC_PIDPATHINFO_MAXSIZE] = {0};
    if (proc_pidpath(process->kp_proc.p_pid,path,sizeof(path)) <= 0 ||
        strcmp(path,VMGuestStoreProxyPath.fileSystemRepresentation)) return NO;
    snapshot->pid=process->kp_proc.p_pid; snapshot->started=process->kp_proc.p_starttime;
    return snapshot->pid>1;
}

static VMGuestAkdSnapshot VMCurrentGuestStoreProxy(void)
{
    VMGuestAkdSnapshot result={.pid=-1};
    if (!VMGuestAkdWakeAllowed()) return result;
    int mib[]={CTL_KERN,KERN_PROC,KERN_PROC_ALL,0};size_t size=0;
    if (sysctl(mib,4,NULL,&size,NULL,0)||!size) return result;
    struct kinfo_proc *processes=malloc(size); if(!processes)return result;
    if(!sysctl(mib,4,processes,&size,NULL,0)) for(size_t i=0;i<size/sizeof(*processes);i++)
        if(VMGuestStoreProxyMatches(&processes[i],&result))break;
    free(processes);return result;
}

static BOOL VMGuestStoreProxyUnchanged(VMGuestAkdSnapshot original)
{
    struct kinfo_proc process={0};size_t size=sizeof(process);
    int mib[]={CTL_KERN,KERN_PROC,KERN_PROC_PID,original.pid};VMGuestAkdSnapshot now={.pid=-1};
    return original.pid>1&&!sysctl(mib,4,&process,&size,NULL,0)&&size==sizeof(process)&&
        VMGuestStoreProxyMatches(&process,&now)&&now.pid==original.pid&&
        now.started.tv_sec==original.started.tv_sec&&now.started.tv_usec==original.started.tv_usec;
}

static BOOL VMGuestStoreProxyMappingParsed(NSString *mapping,pid_t pid)
{
    if(pid<=1||!mapping.length||[mapping containsString:@"has not fully started"])return NO;
    NSString *header=[NSString stringWithFormat:@"storeuid [%d]",pid];BOOL process=NO,path=NO;
    for(NSString *line in [mapping componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if([trimmed hasPrefix:@"Process:"]&&[trimmed hasSuffix:header])process=YES;
        if([trimmed hasPrefix:@"Path:"]&&[[[trimmed substringFromIndex:5]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] isEqual:VMGuestStoreProxyPath])path=YES;
    }
    return process&&path;
}

static BOOL VMGuestStoreProxyMapped(NSString *mapping,pid_t pid)
{
    if(!VMGuestStoreProxyMappingParsed(mapping,pid))return NO;
    for(NSString *line in [mapping componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if([trimmed hasPrefix:@"__"]&&[trimmed hasSuffix:@" /Library/VirtualMac/AMSStoreCompat.dylib"])return YES;
    }
    return NO;
}

static NSUInteger VMStoreReadinessState(NSDictionary *status, BOOL mapped)
{
    return !VMStoreIdentityReady(status) ? 0 : mapped ? 2 : 1;
}

static id VMDiagnosticBoolean(id value)
{
    return [value isKindOfClass:NSNumber.class] ? @([value boolValue]) : (id)NSNull.null;
}

static double VMDiagnosticMonotonic(void)
{
    struct timespec now;
    return clock_gettime(CLOCK_MONOTONIC,&now) == 0 ? now.tv_sec + now.tv_nsec / 1e9 : NAN;
}

static BOOL VMDiagnosticEventTimeMatches(id timestamp, struct timeval started,
                                        double wallNow, double monotonicNow)
{
    if (![timestamp isKindOfClass:NSNumber.class] || !isfinite([timestamp doubleValue]) ||
        !isfinite(wallNow) || !isfinite(monotonicNow)) return NO;
    double start = started.tv_sec + started.tv_usec / 1e6 - (wallNow - monotonicNow);
    return [timestamp doubleValue] >= start && [timestamp doubleValue] <= monotonicNow + 5.0;
}

static NSDictionary *VMDiagnosticStoreProxyEvents(NSData *data,VMGuestAkdSnapshot proxy,
                                                 double wallNow,double monotonicNow,BOOL truncated)
{
    NSString *text=[[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    NSMutableDictionary *counts=[NSMutableDictionary dictionary];NSUInteger parsed=0,current=0,other=0,invalid=0;
    NSSet *known=[NSSet setWithArray:@[@"installed",@"begin",@"headers-ready",@"forwarded",@"error"]];
    for(NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if(!line.length)continue;
        if(![line hasPrefix:@"VMSTORECLIENT "]){invalid++;continue;}
        NSData *json=[[line substringFromIndex:14] dataUsingEncoding:NSUTF8StringEncoding];
        id event=[NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
        if(![event isKindOfClass:NSDictionary.class]||![event[@"pid"] isKindOfClass:NSNumber.class]||
            ![event[@"role"] isEqual:@"storeuid-client"]||![event[@"event"] isKindOfClass:NSString.class]||
            ![known containsObject:event[@"event"]]){invalid++;continue;}
        parsed++;
        if(proxy.pid<=1||[event[@"pid"] intValue]!=proxy.pid||
            !VMDiagnosticEventTimeMatches(event[@"time"],proxy.started,wallNow,monotonicNow)){other++;continue;}
        current++;NSString *tag=event[@"event"];counts[tag]=@([counts[tag] unsignedIntegerValue]+1);
    }
    BOOL installed=[counts[@"installed"] unsignedIntegerValue]>0;
    return @{@"parsedRecords":@(parsed),@"currentPidRecords":@(current),@"otherPidOrTimeRecords":@(other),
        @"unparsedRecords":@(invalid),@"eventCounts":counts,
        @"clientAdapterInstalled":installed?@YES:(!truncated&&current>0?@NO:(id)NSNull.null),
        @"headersForwardedCount":current>0?(counts[@"forwarded"]?:@0):(id)NSNull.null};
}

static NSString * const VMGuestAppStoreAgentPath =
    @"/System/Library/PrivateFrameworks/AppStoreDaemon.framework/Support/appstoreagent";
static NSString * const VMGamepadScriptPath =
    @"/Library/VirtualMac/Gamepad/Start VirtualMac Gamepad.command";
static NSString * const VMGuestAmsAccountsdPath =
    @"/System/Library/PrivateFrameworks/AppleMediaServices.framework/Resources/amsaccountsd";
static NSString * const VMGuestAMPLibraryAgentPath =
    @"/System/Library/PrivateFrameworks/AMPLibrary.framework/Versions/A/Support/AMPLibraryAgent";
static NSString * const VMGuestCommercePath =
    @"/System/Library/PrivateFrameworks/CommerceKit.framework/Versions/A/Resources/commerce";

static BOOL VMGuestNativeProcessMatches(struct kinfo_proc *process, const char *comm,
                                        NSString *expectedPath, VMGuestAkdSnapshot *snapshot)
{
    if (process->kp_eproc.e_ucred.cr_uid != getuid() || strcmp(process->kp_proc.p_comm, comm)) return NO;
    char path[PROC_PIDPATHINFO_MAXSIZE] = {0};
    if (proc_pidpath(process->kp_proc.p_pid, path, sizeof(path)) <= 0 ||
        strcmp(path, expectedPath.fileSystemRepresentation)) return NO;
    snapshot->pid = process->kp_proc.p_pid; snapshot->started = process->kp_proc.p_starttime;
    return snapshot->pid > 1;
}

static VMGuestAkdSnapshot VMCurrentGuestNativeProcess(const char *comm, NSString *expectedPath)
{
    VMGuestAkdSnapshot result = {.pid = -1};
    if (!VMGuestAkdWakeAllowed()) return result;
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0}; size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) || !size) return result;
    struct kinfo_proc *processes = malloc(size); if (!processes) return result;
    if (!sysctl(mib, 4, processes, &size, NULL, 0)) for (size_t i = 0; i < size / sizeof(*processes); i++)
        if (VMGuestNativeProcessMatches(&processes[i], comm, expectedPath, &result)) break;
    free(processes); return result;
}

static BOOL VMGuestNativeProcessUnchanged(VMGuestAkdSnapshot original, const char *comm, NSString *expectedPath)
{
    struct kinfo_proc process = {0}; size_t size = sizeof(process);
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, original.pid}; VMGuestAkdSnapshot now = {.pid = -1};
    return original.pid > 1 && !sysctl(mib, 4, &process, &size, NULL, 0) && size == sizeof(process) &&
        VMGuestNativeProcessMatches(&process, comm, expectedPath, &now) && now.pid == original.pid &&
        now.started.tv_sec == original.started.tv_sec && now.started.tv_usec == original.started.tv_usec;
}

static BOOL VMGuestNativeProcessMappingParsed(NSString *mapping, const char *comm, NSString *expectedPath, pid_t pid)
{
    if (pid <= 1 || !mapping.length || [mapping containsString:@"has not fully started"]) return NO;
    NSString *header = [NSString stringWithFormat:@"%s [%d]", comm, pid]; BOOL process = NO, path = NO;
    for (NSString *line in [mapping componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([trimmed hasPrefix:@"Process:"] && [trimmed hasSuffix:header]) process = YES;
        if ([trimmed hasPrefix:@"Path:"] && [[[trimmed substringFromIndex:5]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] isEqual:expectedPath]) path = YES;
    }
    return process && path;
}

static BOOL VMGuestNativeProcessMapped(NSString *mapping, const char *comm, NSString *expectedPath, pid_t pid)
{
    if (!VMGuestNativeProcessMappingParsed(mapping, comm, expectedPath, pid)) return NO;
    for (NSString *line in [mapping componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([trimmed hasPrefix:@"__"] && [trimmed hasSuffix:@" /Library/VirtualMac/AMSStoreCompat.dylib"]) return YES;
    }
    return NO;
}

static BOOL VMRefreshGuestNativeProcessSnapshot(VMGuestAkdSnapshot original, const char *comm, NSString *expectedPath)
{
    // Graceful SIGTERM only: on-demand user LaunchAgents restart under launchd
    // with the updated 4-library environment when next needed. Never SIGKILL.
    if (!VMGuestNativeProcessUnchanged(original, comm, expectedPath)) return NO;
    return kill(original.pid, SIGTERM) == 0;
}

static VMGuestAkdSnapshot VMCurrentGuestAppStoreAgent(void)
{
    return VMCurrentGuestNativeProcess("appstoreagent", VMGuestAppStoreAgentPath);
}

static BOOL VMGuestAppStoreAgentUnchanged(VMGuestAkdSnapshot original)
{
    return VMGuestNativeProcessUnchanged(original, "appstoreagent", VMGuestAppStoreAgentPath);
}

static BOOL VMGuestAppStoreAgentMappingParsed(NSString *mapping, pid_t pid)
{
    return VMGuestNativeProcessMappingParsed(mapping, "appstoreagent", VMGuestAppStoreAgentPath, pid);
}

static BOOL VMGuestAppStoreAgentMapped(NSString *mapping, pid_t pid)
{
    return VMGuestNativeProcessMapped(mapping, "appstoreagent", VMGuestAppStoreAgentPath, pid);
}

static BOOL VMRefreshGuestAppStoreAgentSnapshot(VMGuestAkdSnapshot original)
{
    return VMRefreshGuestNativeProcessSnapshot(original, "appstoreagent", VMGuestAppStoreAgentPath);
}

static NSDictionary *VMDiagnosticAppStoreAgentEvents(NSData *data, VMGuestAkdSnapshot agent,
                                                     double wallNow, double monotonicNow, BOOL truncated)
{
    NSString *text=[[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    NSMutableDictionary *redirectCounts=[NSMutableDictionary dictionary];
    NSMutableDictionary *clientCounts=[NSMutableDictionary dictionary];
    NSUInteger parsed=0,current=0,other=0,invalid=0;
    NSSet *redirectKnown=[NSSet setWithArray:@[@"installed",@"redirect-begin",@"redirect-ok",@"redirect-error"]];
    NSSet *clientKnown=[NSSet setWithArray:@[@"installed",@"begin",@"headers-ready",@"forwarded",@"cancelled",@"error"]];
    for(NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if(!line.length)continue;
        BOOL isRedirect=[line hasPrefix:@"VMAPPSTOREAGENT "];
        BOOL isClient=[line hasPrefix:@"VMSTORECLIENT "];
        if(!isRedirect&&!isClient){invalid++;continue;}
        NSData *json=[[line substringFromIndex:isRedirect?16:14] dataUsingEncoding:NSUTF8StringEncoding];
        id event=[NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
        if(![event isKindOfClass:NSDictionary.class]||![event[@"pid"] isKindOfClass:NSNumber.class]||
            ![event[@"event"] isKindOfClass:NSString.class]){invalid++;continue;}
        if(isRedirect&&(![event[@"role"] isEqual:@"appstoreagent-redirect"]||![redirectKnown containsObject:event[@"event"]])){invalid++;continue;}
        if(isClient&&(![event[@"role"] isEqual:@"appstoreagent-client"]||![clientKnown containsObject:event[@"event"]])){invalid++;continue;}
        parsed++;
        if(agent.pid<=1||[event[@"pid"] intValue]!=agent.pid||
            !VMDiagnosticEventTimeMatches(event[@"time"],agent.started,wallNow,monotonicNow)){other++;continue;}
        current++;
        NSString *tag=event[@"event"];
        NSMutableDictionary *bucket=isRedirect?redirectCounts:clientCounts;
        bucket[tag]=@([bucket[tag] unsignedIntegerValue]+1);
    }
    BOOL redirectInstalled=[redirectCounts[@"installed"] unsignedIntegerValue]>0;
    BOOL clientInstalled=[clientCounts[@"installed"] unsignedIntegerValue]>0;
    return @{@"parsedRecords":@(parsed),@"currentPidRecords":@(current),@"otherPidOrTimeRecords":@(other),
        @"unparsedRecords":@(invalid),@"redirectEventCounts":redirectCounts,@"clientEventCounts":clientCounts,
        @"redirectAdapterInstalled":redirectInstalled?@YES:(!truncated&&current>0?@NO:(id)NSNull.null),
        @"redirectBeginCount":current>0?(redirectCounts[@"redirect-begin"]?:@0):(id)NSNull.null,
        @"redirectOkCount":current>0?(redirectCounts[@"redirect-ok"]?:@0):(id)NSNull.null,
        @"redirectErrorCount":current>0?(redirectCounts[@"redirect-error"]?:@0):(id)NSNull.null,
        @"clientAdapterInstalled":clientInstalled?@YES:(!truncated&&current>0?@NO:(id)NSNull.null),
        @"headersForwardedCount":current>0?(clientCounts[@"forwarded"]?:@0):(id)NSNull.null};
}

static NSDictionary *VMDiagnosticTrustSummary(id octagon, id ckks)
{
    NSMutableDictionary *summary = [NSMutableDictionary dictionary];
    NSSet *states = [NSSet setWithArray:@[@"Ready", @"Untrusted", @"NoAccount",
        @"WaitForCDP", @"WaitForUnlock", @"Initializing", @"Error"]];
    id state = [octagon isKindOfClass:NSDictionary.class] ? octagon[@"state"] : nil;
    summary[@"octagonParsed"] = @([state isKindOfClass:NSString.class]);
    summary[@"octagonState"] = [state isKindOfClass:NSString.class] && [states containsObject:state]
        ? state : (id)NSNull.null;
    id views = [ckks isKindOfClass:NSDictionary.class] ? ckks[@"status"] : nil;
    NSMutableDictionary *counts = [NSMutableDictionary dictionary];
    NSUInteger recognized = 0, unknown = 0;
    if ([views isKindOfClass:NSDictionary.class]) for (id value in [views allValues]) {
        id keyState = [value isKindOfClass:NSDictionary.class] ? value[@"keystate"] : nil;
        if (![keyState isKindOfClass:NSString.class]) { unknown++; continue; }
        NSString *safe = [@[@"ready", @"waitfortrust", @"waitforunlock", @"initializing", @"error"]
            containsObject:keyState] ? keyState : @"other";
        counts[safe] = @([counts[safe] unsignedIntegerValue] + 1); recognized++;
    }
    summary[@"ckksParsed"] = @([views isKindOfClass:NSDictionary.class] && recognized > 0);
    summary[@"ckksViewCount"] = recognized ? @(recognized) : (id)NSNull.null;
    summary[@"ckksReadyCount"] = recognized ? (counts[@"ready"] ?: @0) : (id)NSNull.null;
    summary[@"ckksUnknownRecords"] = @(unknown);
    summary[@"ckksStateCounts"] = counts;
    return summary;
}

static BOOL VMStoreAdapterEnabled(BOOL requested, BOOL providerReady,
                                  NSDictionary *status, BOOL security, BOOL libraryExists)
{
    return requested && providerReady && VMStoreIdentityReady(status) && security && libraryExists;
}
#import "SEPBridgeNetwork.h"

static NSString * const VMOpenGLKey = @"OpenGLAcceleration";
static NSString * const VMOpenGLAllowedKey = @"OpenGLAllowed";
static NSString * const VMAccountSignInKey = @"AccountSignInAdapter";
static NSString * const VMSEPBridgeKey = @"SEPIdentityBridge";
static NSString * const VMPencilSupportKey =
    @"ApplePencilPressureTiltEnabled";
static NSString * const VMLibrary = @"/Library/VirtualMac";
static NSString * const VMHostConfiguration =
    @"/Library/VirtualMac/HostConfiguration.plist";
static NSString * const VMReadyTokenKey = @"LastHostReadyToken";
static NSString * const VMReadyPath = @"/tmp/VirtualMacGuestTools.ready";
static NSString * const VMDockIconCacheRebuiltKey = @"DockIconCacheRebuilt";
static const NSInteger VMDockIconCacheRepairVersion = 3;
static const NSTimeInterval VMDockIconCacheQuietInterval = 30.0;
static const NSTimeInterval VMDockIconCacheVerificationInterval = 90.0;

static NSString *VML(NSString *key)
{
    return [NSBundle.mainBundle localizedStringForKey:key value:key table:nil];
}

@protocol VMGuestStoreUIDAuthProxy <NSObject>
- (void)handleAuthenticateRequest:(id)request
                    resultHandler:(void (^)(id result, NSError *error))resultHandler;
@end

@interface VMGuestStoreSignInGuard : NSObject {
@public
    _Atomic(int) completed;
}
@property(nonatomic, retain) NSXPCConnection *connection;
@property(nonatomic, copy) void (^completion)(id result, BOOL cancelled, NSError *error);
@end

@implementation VMGuestStoreSignInGuard
- (void)finishWithResult:(id)result cancelled:(BOOL)cancelled error:(NSError *)error
{
    if (atomic_exchange(&self->completed, 1) != 0) return;
    void (^completion)(id, BOOL, NSError *) = [self.completion retain];
    NSXPCConnection *connection = [self.connection retain];
    self.completion = nil;
    self.connection = nil;
    connection.interruptionHandler = nil;
    connection.invalidationHandler = nil;
    if (completion) completion(result, cancelled, error);
    [connection invalidate];
    [connection release];
    [completion release];
}
- (void)dealloc
{
    [_connection release];
    [_completion release];
    [super dealloc];
}
@end

static NSXPCConnection *(*vmGuestStoreSignInConnectionFactory)(void);
static NSTimeInterval vmGuestMediaInterDomainDelaySeconds = 4.0;
static NSTimeInterval vmGuestMediaRateLimitRetryDelaySeconds = 10.0;

static BOOL VMGuestStoreErrorIsCancelled(NSError *error)
{
    if (!error) return NO;
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return YES;
    if ([error.domain isEqualToString:NSCocoaErrorDomain] && error.code == NSUserCancelledError) return YES;
    if ([error.domain isEqualToString:@"AMSErrorDomain"] && error.code == 6) return YES;
    return NO;
}

static BOOL VMGuestStoreErrorIsRateLimitedDepth(NSError *error, int depth)
{
    if (!error || depth > 4) return NO;
    id statusCode = error.userInfo[@"AMSStatusCode"];
    if ([statusCode respondsToSelector:@selector(integerValue)] && [statusCode integerValue] == 429) return YES;
    if ([error.domain isEqualToString:@"AMSErrorDomain"] && error.code == 301) {
        NSString *desc = error.localizedDescription;
        NSString *debugDesc = error.userInfo[@"NSDebugDescription"];
        if ((desc && [desc containsString:@"429"]) || (debugDesc && [debugDesc containsString:@"429"])) return YES;
    }
    id underlying = error.userInfo[NSUnderlyingErrorKey];
    if ([underlying isKindOfClass:NSError.class] &&
        VMGuestStoreErrorIsRateLimitedDepth((NSError *)underlying, depth + 1)) return YES;
    id multiple = error.userInfo[@"NSMultipleUnderlyingErrorsKey"];
    if ([multiple isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)multiple) {
            if ([item isKindOfClass:NSError.class] &&
                VMGuestStoreErrorIsRateLimitedDepth((NSError *)item, depth + 1)) return YES;
        }
    }
    return NO;
}

static BOOL VMGuestStoreErrorIsRateLimited(NSError *error)
{
    return VMGuestStoreErrorIsRateLimitedDepth(error, 0);
}

@interface VMGuestToolsDelegate : NSObject <NSApplicationDelegate, NSMenuDelegate>
@property(nonatomic, retain) NSStatusItem *statusItem;
@property(nonatomic, retain) NSMenuItem *statusMenuItem;
@property(nonatomic, retain) NSMenuItem *openGLMenuItem;
@property(nonatomic, retain) NSMenuItem *gamepadScriptMenuItem;
@property(nonatomic, copy) NSString *readyToken;
@property(nonatomic) NSUInteger dockIconCacheRepairAttempts;
@property(nonatomic) NSTimeInterval dockIconCacheRepairTime;
@property(nonatomic, retain) NSTask *identityServer;
@property(nonatomic, copy) NSString *identityToken;
@property(nonatomic, copy) NSString *identityPort;
@property(nonatomic) BOOL identityStarting;
@property(nonatomic) BOOL identityPreparing;
@property(nonatomic) BOOL storePreparing;
@property(nonatomic) BOOL storeSigningIn;
@property(nonatomic, copy) NSString *hostRelayToken;
@property(nonatomic, copy) NSString *hostRelayAddress;
@property(nonatomic, retain) NSMenuItem *identityMenuItem;
@property(nonatomic, retain) NSMenuItem *identityStatusItem;
@property(nonatomic, retain) NSMenuItem *bridgeStatusItem;
@property(nonatomic, retain) NSMenuItem *storeMenuItem;
@property(nonatomic, retain) NSMenuItem *storeStatusItem;
@property(nonatomic, retain) NSMenuItem *storeSignInMenuItem;
@property(nonatomic, retain) NSTimer *identityStatusTimer;
@property(nonatomic, retain) NSDictionary *identityStatus;
@property(nonatomic) BOOL statusChecking;
@property(nonatomic) BOOL bridgeLoaded;
@property(nonatomic) BOOL storeAdapterLoaded;
@property(nonatomic) BOOL policyRefreshing;
@property(nonatomic) BOOL policyRefreshPending;
@property(nonatomic) BOOL akdRefreshPending;
@property(nonatomic) BOOL appStoreAgentRefreshPending;
@property(nonatomic) BOOL securityPolicyAvailable;
@property(nonatomic) BOOL securityPolicyChecked;
@property(nonatomic, retain) NSAlert *identityProgressAlert;
@property(nonatomic, retain) NSMutableDictionary *publishedEnvironment;
@property(nonatomic) BOOL akdRefreshing;
@property(nonatomic) BOOL akdRefreshAgain;
@property(nonatomic) BOOL appStoreAgentRefreshing;
@property(nonatomic) BOOL appStoreAgentRefreshAgain;
@property(nonatomic) NSUInteger identityGeneration;
@property(nonatomic, retain) NSDictionary *environmentSnapshot;
@property(nonatomic) BOOL environmentPolicyAvailable;
@property(nonatomic) BOOL guestToolsStarted;
@property(nonatomic) BOOL diagnosticPreparing;
@property(nonatomic, retain) NSMenuItem *diagnosticMenuItem;
@property(nonatomic) NSTimeInterval diagnosticDeadline;
@end

@implementation VMGuestToolsDelegate

- (NSUserDefaults *)preferences { return NSUserDefaults.standardUserDefaults; }

- (BOOL)preferenceForKey:(NSString *)key defaultValue:(BOOL)value
{
    if ([self.preferences objectForKey:key] == nil)
        [self.preferences setBool:value forKey:key];
    return [self.preferences boolForKey:key];
}

- (void)applyHostConfiguration
{
    NSDictionary *configuration = [NSDictionary
        dictionaryWithContentsOfFile:VMHostConfiguration];
    if (![configuration isKindOfClass:NSDictionary.class]) return;
    NSString *token = configuration[@"ReadyToken"];
    if (![token isKindOfClass:NSString.class] || !token.length) return;
    self.readyToken = token;

    // Host policy is machine-owned, while the menu extra is the authority for
    // its own user preference domain. Initialize a new VM boot exactly once so
    // a user can still toggle OpenGL for the rest of that boot without a host
    // repair relaunch overwriting the choice.
    NSString *lastToken = [self.preferences stringForKey:VMReadyTokenKey];
    if (![lastToken isEqualToString:token]) {
        NSNumber *openGL = configuration[VMOpenGLKey];
        if ([openGL isKindOfClass:NSNumber.class])
            [self.preferences setBool:openGL.boolValue forKey:VMOpenGLKey];
        NSNumber *appleServices = configuration[@"AppleServicesEnabled"];
        if ([appleServices isKindOfClass:NSNumber.class])
            [self.preferences setBool:appleServices.boolValue forKey:VMSEPBridgeKey];
        [self.preferences setObject:token forKey:VMReadyTokenKey];
    }
    for (NSString *key in @[VMOpenGLAllowedKey, VMPencilSupportKey]) {
        NSNumber *value = configuration[key];
        if ([value isKindOfClass:NSNumber.class])
            [self.preferences setBool:value.boolValue forKey:key];
    }
    id relayToken = configuration[@"AppleServicesRelayToken"];
    self.hostRelayToken = [relayToken isKindOfClass:NSString.class] && [relayToken length] == 64
        ? relayToken : nil;
    self.hostRelayAddress = VMSEPPreferredHost(configuration[@"AppleServicesRelayHosts"]);
    fprintf(stderr, "[GuestTools] host-config token=%d services=%d relay=%d address=%s\n",
        self.readyToken.length > 0, [self.preferences boolForKey:VMSEPBridgeKey],
        self.hostRelayToken.length == 64, self.hostRelayAddress.UTF8String ?: "none");
    [self.preferences synchronize];
}

- (void)publishReady
{
    // The marker acknowledges that the guest tools process has applied the
    // host configuration.  It must not depend on AppKit having produced a
    // visible status-item button: on some Aqua boots the menu extra is alive
    // and has already applied DYLD/OpenGL policy while that button is still
    // nil.  Refusing to publish in that state makes the host retry payload
    // installation forever, creating needless virtio traffic and wakeups.
    if (!self.readyToken.length)
        return;
    NSString *temporary = [VMReadyPath stringByAppendingFormat:@".%d", getpid()];
    NSData *data = [self.readyToken dataUsingEncoding:NSUTF8StringEncoding];
    if ([data writeToFile:temporary atomically:YES]) {
        [NSFileManager.defaultManager removeItemAtPath:VMReadyPath error:nil];
        [NSFileManager.defaultManager moveItemAtPath:temporary
                                               toPath:VMReadyPath error:nil];
    }
}

- (NSString *)outputForExecutable:(NSString *)path arguments:(NSArray *)arguments
{
    NSPipe *pipe = [NSPipe pipe];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    task.launchPath = path;
    task.arguments = arguments;
    task.standardOutput = pipe;
    task.standardError = pipe;
    @try {
        [task launch];
        NSMutableDictionary *resultBox = [NSMutableDictionary dictionary];
        dispatch_semaphore_t drained = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            @autoreleasepool {
                NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
                @synchronized(resultBox) { if (data) resultBox[@"data"] = data; }
                dispatch_semaphore_signal(drained);
            }
        });
        NSTimeInterval limit = [arguments containsObject:@"--prepare-store"] ? 205.0 :
            [arguments containsObject:@"--prepare"] ? 115.0 : 5.0;
        NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + limit;
        while (task.running && NSProcessInfo.processInfo.systemUptime < deadline)
            [NSThread sleepForTimeInterval:0.025];
        if (task.running) [task terminate];
        NSTimeInterval cleanup = NSProcessInfo.processInfo.systemUptime + 0.5;
        while (task.running && NSProcessInfo.processInfo.systemUptime < cleanup)
            [NSThread sleepForTimeInterval:0.025];
        if (task.running) kill(task.processIdentifier, SIGKILL); // only our own tool child
        if (dispatch_semaphore_wait(drained,
            dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC))) return @"";
        NSData *data = resultBox[@"data"];
        NSString *result = [[[NSString alloc] initWithData:data
            encoding:NSUTF8StringEncoding] autorelease] ?: @"";
#if !OS_OBJECT_USE_OBJC
        dispatch_release(drained);
#endif
        return result;
    } @catch (__unused NSException *exception) { return @""; }
}

- (void)setEnvironmentVariable:(NSString *)name value:(NSString *)value
{
    if (!self.publishedEnvironment)
        self.publishedEnvironment = [NSMutableDictionary dictionary];
    id requested = value ?: (id)NSNull.null;
    if ([self.publishedEnvironment[name] isEqual:requested]) return;
    [self outputForExecutable:@"/bin/launchctl"
        arguments:value ? @[@"setenv", name, value] : @[@"unsetenv", name]];
    NSString *actual = [[self outputForExecutable:@"/bin/launchctl"
        arguments:@[@"getenv", name]] stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (value ? [actual isEqualToString:value] : !actual.length)
        self.publishedEnvironment[name] = requested;
}

- (NSString *)dockIconCacheDirectory
{
    NSString *directory = [[self outputForExecutable:@"/usr/bin/getconf"
        arguments:@[@"DARWIN_USER_CACHE_DIR"]] stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return directory.isAbsolutePath ? directory : nil;
}

- (NSArray *)runningDockApplications
{
    NSArray *applications = [NSRunningApplication
        runningApplicationsWithBundleIdentifier:@"com.apple.dock"];
    if (!applications.count) return nil;
    for (NSRunningApplication *application in applications) {
        if (!application.finishedLaunching || application.terminated)
            return nil;
    }
    return applications;
}

- (NSTimeInterval)latestIconServicesCrashTime
{
    NSTimeInterval latest = 0;
    NSFileManager *manager = NSFileManager.defaultManager;
    for (NSString *directory in @[@"/Library/Logs/DiagnosticReports",
            [NSHomeDirectory() stringByAppendingPathComponent:
                @"Library/Logs/DiagnosticReports"]]) {
        for (NSString *name in [manager contentsOfDirectoryAtPath:directory
                                                          error:nil]) {
            if (![name hasPrefix:@"iconservices"] ||
                ![name.pathExtension isEqualToString:@"ips"]) continue;
            NSDictionary *attributes = [manager attributesOfItemAtPath:
                [directory stringByAppendingPathComponent:name] error:nil];
            NSDate *date = attributes[NSFileModificationDate];
            latest = MAX(latest, date.timeIntervalSince1970);
        }
    }
    return latest;
}

- (BOOL)dockIconCachesAreReady
{
    NSString *directory = [self dockIconCacheDirectory];
    if (!directory || ![self runningDockApplications]) return NO;
    for (NSString *name in @[@"com.apple.iconservices/store.index",
                             @"com.apple.dock.iconcache"]) {
        NSDictionary *attributes = [NSFileManager.defaultManager
            attributesOfItemAtPath:[directory stringByAppendingPathComponent:name]
                             error:nil];
        if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular] ||
            [attributes[NSFileSize] unsignedLongLongValue] == 0) return NO;
    }
    return YES;
}

- (BOOL)rebuildDockIconCaches
{
    NSString *directory = [self dockIconCacheDirectory];
    NSArray *applications = [self runningDockApplications];
    if (!directory || !applications) return NO;

    // First-login IconServices failures can leave a stale user index. Dock
    // recreates blank icons from it even after its own image cache is removed.
    // Invalidate both disposable files, preserving Dock preferences and the
    // shared system icon store. Missing files already need to be regenerated.
    NSFileManager *manager = NSFileManager.defaultManager;
    for (NSString *name in @[@"com.apple.iconservices/store.index",
                             @"com.apple.dock.iconcache"]) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        BOOL isDirectory = NO;
        if (![manager fileExistsAtPath:path isDirectory:&isDirectory]) continue;
        NSError *error = nil;
        if (isDirectory || ![manager removeItemAtPath:path error:&error]) {
            NSLog(@"Could not rebuild icon cache at %@: %@", path, error);
            return NO;
        }
    }

    // The agent holds the old index in memory. Reload only this user's job
    // before asking Dock to render its icons again; no root access is needed.
    NSTask *task = [[[NSTask alloc] init] autorelease];
    task.launchPath = @"/bin/launchctl";
    task.arguments = @[@"kickstart", @"-k", [NSString stringWithFormat:
        @"gui/%u/com.apple.iconservices.iconservicesagent", getuid()]];
    @try {
        [task launch];
        [task waitUntilExit];
        if (task.terminationStatus != 0) {
            NSLog(@"Could not restart the user's icon services agent");
            return NO;
        }
    } @catch (NSException *exception) {
        NSLog(@"Could not restart the user's icon services agent: %@", exception);
        return NO;
    }
    for (NSRunningApplication *application in applications) {
        pid_t pid = application.processIdentifier;
        if (pid <= 0 || kill(pid, SIGTERM) != 0) {
            NSLog(@"Could not restart Dock to rebuild its icon cache");
            return NO;
        }
    }
    return YES;
}

- (void)rebuildDockIconCacheIfNeeded
{
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26 ||
        [self.preferences integerForKey:VMDockIconCacheRebuiltKey] >=
            VMDockIconCacheRepairVersion) return;

    // A fresh login can keep crashing IconServices after a successful
    // restart. Do not mark the repair complete merely because the commands
    // succeeded: wait for regenerated caches and a stable rendering period.
    // A later crash invalidates the pending repair, even in another session
    // such as Setup Assistant, which can affect the shared icon store.
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSTimeInterval crash = [self latestIconServicesCrashTime];
    if (self.dockIconCacheRepairTime && crash > self.dockIconCacheRepairTime) {
        NSLog(@"IconServices failed after the Dock cache rebuild; retrying");
        self.dockIconCacheRepairTime = 0;
    }
    if (!self.dockIconCacheRepairTime) {
        if (now - crash >= VMDockIconCacheQuietInterval &&
            [self rebuildDockIconCaches]) {
            self.dockIconCacheRepairTime = now;
            NSLog(@"Dock icon caches rebuilt; waiting for regeneration");
        }
    } else if (now - self.dockIconCacheRepairTime >=
                    VMDockIconCacheVerificationInterval &&
                [self dockIconCachesAreReady]) {
        [self.preferences setInteger:VMDockIconCacheRepairVersion
                              forKey:VMDockIconCacheRebuiltKey];
        [self.preferences synchronize];
        NSLog(@"Dock icon cache rebuild verified");
        return;
    }
    // Poll for up to five minutes. A timed-out or failed repair remains
    // eligible on the next launch, including upgrades from versions 1 and 2.
    if (++self.dockIconCacheRepairAttempts < 60)
        [self performSelector:_cmd withObject:nil afterDelay:5.0];
    else
        NSLog(@"Dock icon cache repair did not stabilize; retrying next launch");
}

- (void)setSavedApplicationRelaunchSuppressed:(BOOL)suppressed
{
    NSUserDefaults *loginwindow = [[[NSUserDefaults alloc]
        initWithSuiteName:@"com.apple.loginwindow"] autorelease];
    for (NSString *key in @[@"TALLogoutSavesState",
                             @"LoginwindowLaunchesRelaunchApps"]) {
        if (suppressed)
            [loginwindow setBool:NO forKey:key];
        else
            [loginwindow removeObjectForKey:key];
    }
    [loginwindow synchronize];
}

- (BOOL)hostAllowsOpenGL
{
    return [self preferenceForKey:VMOpenGLAllowedKey defaultValue:NO];
}

- (BOOL)guestSupportsOpenGL
{
    return NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14;
}

- (BOOL)securityPolicySupportsOpenGL
{
    // Virtual Mac applies SIP capabilities to the running guest kernel while
    // leaving its signed persistent LocalPolicy untouched. Modern csrutil
    // reports that persistent startup policy, so query the enforcement ABI
    // used by dyld and the kernel instead.
    return self.securityPolicyAvailable;
}

- (BOOL)querySecurityPolicy
{
    int (*csr_check_fn)(uint32_t) = dlsym(RTLD_DEFAULT, "csr_check");
    NSString *bootArguments = [self outputForExecutable:@"/usr/sbin/nvram"
                                      arguments:@[@"boot-args"]];
    return csr_check_fn && csr_check_fn(1U << 1) == 0 &&
        [bootArguments containsString:@"-arm64e_preview_abi"];
}

- (BOOL)openGLAvailable
{
    return [self guestSupportsOpenGL] && [self hostAllowsOpenGL] &&
        [self securityPolicySupportsOpenGL] &&
        [NSFileManager.defaultManager fileExistsAtPath:[VMLibrary
            stringByAppendingPathComponent:@"OpenGLPVGCompat.dylib"]];
}

- (BOOL)accountSignInAdapterAvailable
{
    // Opt-in Apple Account sign-in diagnostic adapter. Default off; the guest
    // enables it with `defaults write com.mac.virtual.guest-tools
    // AccountSignInAdapter -bool true`. It requires the same relaxed
    // run-time security policy as the OpenGL dylib and is only injected into
    // processes launched after the environment change.
    return ([self preferenceForKey:VMAccountSignInKey defaultValue:NO] ||
        [self sepIdentityBridgeAvailable]) &&
        [self securityPolicySupportsOpenGL] &&
        [NSFileManager.defaultManager fileExistsAtPath:[VMLibrary
            stringByAppendingPathComponent:@"AppleAccountSignInCompat.dylib"]];
}

- (BOOL)sepIdentityBridgeAvailable
{
    // Opt-in identity bridge. Default off; the guest enables it with
    // `defaults write com.mac.virtual.guest-tools SEPIdentityBridge
    // -bool true`. Forwards anisette/attestation operations to the host
    // iPad's real SEP path (see docs/SEP-IDENTITY-BRIDGE.md).
    return self.hostRelayToken.length == 64 && self.hostRelayAddress.length &&
        self.identityServer.running && self.identityPort.length &&
        [self preferenceForKey:VMSEPBridgeKey defaultValue:NO] &&
        [self securityPolicySupportsOpenGL] &&
        [NSFileManager.defaultManager fileExistsAtPath:[VMLibrary
            stringByAppendingPathComponent:@"SEPBridgeCompat.dylib"]];
}

- (void)applyOpenGL
{
    if ([NSThread isMainThread]) {
        if (self.policyRefreshing) { self.policyRefreshPending = YES; return; }
        self.environmentSnapshot = @{
            @"openGL": @([self preferenceForKey:VMOpenGLKey defaultValue:YES] &&
                [self guestSupportsOpenGL] && [self hostAllowsOpenGL]),
            @"account": @([self preferenceForKey:VMAccountSignInKey defaultValue:NO]),
            @"identity": @(self.hostRelayToken.length == 64 && self.hostRelayAddress.length &&
                self.identityServer.running && self.identityPort.length &&
                [self preferenceForKey:VMSEPBridgeKey defaultValue:NO]),
            @"store": @(VMStoreIdentityReady(self.identityStatus)),
            @"storeRequested": @([self preferenceForKey:VMSEPBridgeKey defaultValue:NO]),
            @"providerReady": @(self.identityServer.running && self.identityPort.length &&
                self.identityToken.length == 64),
            @"port": self.identityPort ?: @"", @"token": self.identityToken ?: @"",
            @"relayToken": self.hostRelayToken ?: @"", @"relayAddress": self.hostRelayAddress ?: @""};
        self.environmentPolicyAvailable = self.securityPolicyAvailable;
        self.policyRefreshing = YES;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            @autoreleasepool {
                if (!self.securityPolicyChecked) {
                    self.environmentPolicyAvailable = [self querySecurityPolicy];
                    self.securityPolicyAvailable = self.environmentPolicyAvailable;
                    self.securityPolicyChecked = YES;
                }
                [self applyOpenGL];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                self.policyRefreshing = NO;
                if (self.policyRefreshPending) {
                    self.policyRefreshPending = NO; [self applyOpenGL];
                } else {
                    [self publishReady];
                    if (self.akdRefreshPending) {
                        self.akdRefreshPending = NO; [self refreshGuestAkd];
                    }
                    if (self.appStoreAgentRefreshPending) {
                        self.appStoreAgentRefreshPending = NO; [self refreshGuestAppStoreAgentIfNeeded];
                    }
                }
            });
        });
        return;
    }
    NSDictionary *snapshot = self.environmentSnapshot;
    BOOL requested = [snapshot[@"openGL"] boolValue];
    BOOL enabled = requested && self.environmentPolicyAvailable &&
        [NSFileManager.defaultManager fileExistsAtPath:[VMLibrary
            stringByAppendingPathComponent:@"OpenGLPVGCompat.dylib"]];
    NSMutableArray *libraries = [NSMutableArray array];
    if (enabled)
        [libraries addObject:[VMLibrary
            stringByAppendingPathComponent:@"OpenGLPVGCompat.dylib"]];
    BOOL identity = [snapshot[@"identity"] boolValue] &&
        self.environmentPolicyAvailable && [NSFileManager.defaultManager
            fileExistsAtPath:[VMLibrary stringByAppendingPathComponent:@"SEPBridgeCompat.dylib"]];
    if (([snapshot[@"account"] boolValue] || identity) &&
        self.environmentPolicyAvailable && [NSFileManager.defaultManager
            fileExistsAtPath:[VMLibrary stringByAppendingPathComponent:@"AppleAccountSignInCompat.dylib"]])
        [libraries addObject:[VMLibrary
            stringByAppendingPathComponent:@"AppleAccountSignInCompat.dylib"]];
    if (identity)
        [libraries addObject:[VMLibrary
            stringByAppendingPathComponent:@"SEPBridgeCompat.dylib"]];
    BOOL store = VMStoreAdapterEnabled([snapshot[@"storeRequested"] boolValue],
        [snapshot[@"providerReady"] boolValue], @{@"storeReady": snapshot[@"store"] ?: @NO},
        self.environmentPolicyAvailable, [NSFileManager.defaultManager fileExistsAtPath:
            [VMLibrary stringByAppendingPathComponent:@"AMSStoreCompat.dylib"]]);
    if (store) [libraries addObject:[VMLibrary stringByAppendingPathComponent:@"AMSStoreCompat.dylib"]];
    if (!store) [self setEnvironmentVariable:@"VM_STORE_IDENTITY" value:nil];
    // This changes only the requested Aqua environment variable and leaves
    // unrelated values intact.
    // Publish dependencies before activation. When disabling, remove the
    // loader/enable values first, before clearing any token or port.
    if (!identity) {
        if (!store) [self setEnvironmentVariable:@"DYLD_INSERT_LIBRARIES"
            value:libraries.count ? [libraries componentsJoinedByString:@":"] : nil];
        [self setEnvironmentVariable:@"VM_SEP_BRIDGE" value:nil];
        [self setEnvironmentVariable:@"VM_INDEPENDENT_IDENTITY" value:nil];
    }
    [self setEnvironmentVariable:@"VM_INDEPENDENT_IDENTITY_PORT" value:identity || store ? snapshot[@"port"] : nil];
    [self setEnvironmentVariable:@"VM_INDEPENDENT_IDENTITY_TOKEN" value:identity || store ? snapshot[@"token"] : nil];
    [self setEnvironmentVariable:@"VM_SEP_REMOTE_TOKEN" value:identity ? snapshot[@"relayToken"] : nil];
    [self setEnvironmentVariable:@"VM_SEP_HOST" value:identity ? snapshot[@"relayAddress"] : nil];
    [self setEnvironmentVariable:@"VM_SEP_FAKE_NONVM" value:identity ? @"1" : nil];
    if (store) [self setEnvironmentVariable:@"VM_STORE_IDENTITY" value:@"1"];
    if (identity || store) {
        if (identity) {
            [self setEnvironmentVariable:@"VM_INDEPENDENT_IDENTITY" value:@"1"];
            [self setEnvironmentVariable:@"VM_SEP_BRIDGE" value:@"1"];
        }
        [self setEnvironmentVariable:@"DYLD_INSERT_LIBRARIES"
            value:[libraries componentsJoinedByString:@":"]];
    }
    // loginwindow can restore applications before an ordinary LaunchAgent is
    // scheduled, so those processes cannot inherit a value published by this
    // menu extra. While acceleration is enabled, turn off saved-application
    // relaunch instead of racing loginwindow or injecting a boot-time agent.
    // Removing the OpenGL preference restores the guest's normal defaults.
    // Preserve the configured intent if the host is still applying its
    // running-kernel policy when this login item starts. That transient state
    // must not re-enable saved-app restoration for the following boot.
    [self setSavedApplicationRelaunchSuppressed:requested];
}

- (NSDictionary *)independentIdentityStatus
{
    NSString *provider = [VMLibrary stringByAppendingPathComponent:@"independent-identity-provider"];
    NSString *output = [self outputForExecutable:provider arguments:@[@"--status"]];
    NSData *data = [output dataUsingEncoding:NSUTF8StringEncoding];
    id result = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [result isKindOfClass:NSDictionary.class] ? result : @{};
}

- (void)refreshGuestAkd
{
    if (self.akdRefreshing) { self.akdRefreshAgain = YES; return; }
    self.akdRefreshing = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            VMGuestAkdSnapshot original = VMCurrentGuestAkd();
            BOOL refreshed = VMRefreshGuestAkdSnapshot(original);
            BOOL wake = (original.pid < 0 || refreshed) && [self wakeGuestAkd];
            fprintf(stderr, "[GuestTools] guest-akd refresh=%d wake-requested=%d\n", refreshed, wake);
            dispatch_async(dispatch_get_main_queue(), ^{
                self.akdRefreshing = NO;
                if (self.akdRefreshAgain) {
                    self.akdRefreshAgain = NO; [self refreshGuestAkd];
                } else [self refreshIdentityStatus];
            });
        }
    });
}

- (BOOL)wakeGuestAkd
{
    if (!VMGuestAkdWakeAllowed()) return NO;
    NSString *job = [NSString stringWithFormat:@"gui/%u/com.apple.akd", getuid()];
    [self outputForExecutable:@"/bin/launchctl" arguments:@[@"kickstart", job]];
    // This requests an on-demand launch, not proof that a new process loaded
    // the bridge; the separate current-PID mapping check provides that witness.
    return YES;
}

- (void)refreshGuestAppStoreAgentIfNeeded
{
    if (self.appStoreAgentRefreshing) { self.appStoreAgentRefreshAgain = YES; return; }
    if (!VMGuestAkdWakeAllowed() || !VMStoreIdentityReady(self.identityStatus) ||
        ![self preferenceForKey:VMSEPBridgeKey defaultValue:NO] ||
        !self.securityPolicyAvailable) return;
    self.appStoreAgentRefreshing = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            struct { const char *comm; NSString *path; } targets[] = {
                {"appstoreagent", VMGuestAppStoreAgentPath},
                {"amsaccountsd", VMGuestAmsAccountsdPath},
                {"AMPLibraryAgent", VMGuestAMPLibraryAgentPath},
                {"commerce", VMGuestCommercePath},
            };
            for (size_t i = 0; i < sizeof(targets) / sizeof(targets[0]); i++) {
                VMGuestAkdSnapshot snap = VMCurrentGuestNativeProcess(targets[i].comm, targets[i].path);
                BOOL needed = NO, signalled = NO;
                if (snap.pid > 1) {
                    NSString *mapping = [self outputForExecutable:@"/usr/bin/vmmap"
                        arguments:@[@"-w", [NSString stringWithFormat:@"%d", snap.pid]]];
                    if (VMGuestNativeProcessUnchanged(snap, targets[i].comm, targets[i].path) &&
                        VMGuestNativeProcessMappingParsed(mapping, targets[i].comm, targets[i].path, snap.pid) &&
                        !VMGuestNativeProcessMapped(mapping, targets[i].comm, targets[i].path, snap.pid)) {
                        needed = YES;
                        signalled = VMRefreshGuestNativeProcessSnapshot(snap, targets[i].comm, targets[i].path);
                    }
                }
                fprintf(stderr, "[GuestTools] guest-%s refresh-needed=%d signalled=%d\n",
                    targets[i].comm, needed, signalled);
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                self.appStoreAgentRefreshing = NO;
                if (self.appStoreAgentRefreshAgain) {
                    self.appStoreAgentRefreshAgain = NO;
                    [self refreshGuestAppStoreAgentIfNeeded];
                }
            });
        }
    });
}

- (void)refreshIdentityStatus
{
    if (self.statusChecking || self.identityPreparing || self.storePreparing || self.diagnosticPreparing) return;
    self.statusChecking = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            NSDictionary *status = [[self independentIdentityStatus] retain];
            BOOL policy = [self querySecurityPolicy];
            VMGuestAkdSnapshot akd = VMCurrentGuestAkd();
            NSString *mapping = akd.pid > 1 ? [self outputForExecutable:@"/usr/bin/vmmap"
                arguments:@[@"-w", [NSString stringWithFormat:@"%d", akd.pid]]] : @"";
            BOOL mapped = VMGuestAkdUnchanged(akd) && VMGuestBridgeMapped(mapping, akd.pid);
            BOOL storeMapped = VMStoreIdentityReady(status) && [self queryStoreAdapterLoaded];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.identityStatus = status; [status release];
                self.bridgeLoaded = mapped;
                self.storeAdapterLoaded = storeMapped;
                self.securityPolicyAvailable = policy;
                self.securityPolicyChecked = YES;
                self.statusChecking = NO;
                fprintf(stderr, "[GuestTools] identity-status ready=%d store=%d policy=%d bridge=%d store-adapter=%d\n",
                    [self.identityStatus[@"ready"] boolValue], VMStoreIdentityReady(self.identityStatus),
                    policy, mapped, storeMapped);
                [self applyOpenGL]; [self startIndependentIdentity]; [self updateMenu];
            });
        }
    });
}

- (BOOL)queryStoreAdapterLoaded
{
    VMGuestAkdSnapshot accountsd = VMCurrentGuestAccountsd();
    if (accountsd.pid <= 1) return NO;
    NSString *mapping = [self outputForExecutable:@"/usr/bin/vmmap"
        arguments:@[@"-w", [NSString stringWithFormat:@"%d", accountsd.pid]]];
    return VMGuestAccountsdUnchanged(accountsd) &&
        VMGuestStoreAdapterMapped(mapping, accountsd.pid);
}

- (NSDictionary *)diagnosticCommand:(NSString *)path arguments:(NSArray *)arguments
{
    // This report-only runner polls its own nonblocking pipe. It cannot leave
    // a readDataToEndOfFile thread waiting on a descendant's inherited pipe.
    if (self.diagnosticDeadline > 0 && NSProcessInfo.processInfo.systemUptime >= self.diagnosticDeadline)
        return @{@"started":@NO,@"timedOut":@YES,@"skipped":@YES,@"exitCode":NSNull.null};
    NSPipe *pipe = [NSPipe pipe];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    task.launchPath = path; task.arguments = arguments;
    task.standardOutput = pipe; task.standardError = [NSFileHandle fileHandleWithNullDevice];
    @try {
        [task launch];
        int fd = pipe.fileHandleForReading.fileDescriptor;
        int flags = fcntl(fd,F_GETFL);
        if (flags < 0 || fcntl(fd,F_SETFL,flags|O_NONBLOCK)) {
            [task terminate]; [pipe.fileHandleForReading closeFile];
            return @{@"started":@YES,@"timedOut":@NO,@"readError":@(errno),@"exitCode":NSNull.null};
        }
        NSMutableData *output = [NSMutableData data];
        BOOL drained = NO, truncated = NO;
        int readError = 0;
        NSTimeInterval budget = [path isEqualToString:@"/usr/bin/vmmap"] ? 3.0 : 1.0;
        NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + budget;
        if (self.diagnosticDeadline > 0) deadline = MIN(deadline,self.diagnosticDeadline);
        while (NSProcessInfo.processInfo.systemUptime < deadline && (!drained || task.running)) {
            uint8_t bytes[4096]; ssize_t count = read(fd,bytes,sizeof(bytes));
            if (count > 0) {
                if (output.length + (NSUInteger)count <= 2*1024*1024)
                    [output appendBytes:bytes length:(NSUInteger)count];
                else truncated = YES;
            } else if (count == 0) drained = YES;
            else if (errno != EAGAIN && errno != EINTR) { readError = errno; break; }
            if (count <= 0) [NSThread sleepForTimeInterval:0.01];
        }
        BOOL timedOut = task.running || !drained;
        if (task.running) [task terminate];
        NSTimeInterval cleanup = NSProcessInfo.processInfo.systemUptime + 0.25;
        while (task.running && NSProcessInfo.processInfo.systemUptime < cleanup)
            [NSThread sleepForTimeInterval:0.01];
        if (task.running) kill(task.processIdentifier,SIGKILL); // own report tool only
        [pipe.fileHandleForReading closeFile];
        BOOL exited = !task.running;
        NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:@{
            @"started":@YES,@"timedOut":@(timedOut),@"drained":@(drained),
            @"readError":@(readError),@"truncated":@(truncated),
            @"exitCode":exited ? @(task.terminationStatus) : (id)NSNull.null}];
        if (!timedOut && !truncated && !readError && exited && task.terminationStatus == 0)
            result[@"data"] = output;
        return result;
    } @catch (__unused NSException *exception) {
        if (task.running) [task terminate];
        @try { [pipe.fileHandleForReading closeFile]; } @catch (__unused NSException *closeException) {}
        return @{@"started":@NO,@"timedOut":@NO,@"exitCode":NSNull.null};
    }
}

- (NSDictionary *)diagnosticCommandState:(NSDictionary *)result
{
    NSMutableDictionary *state = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"started", @"timedOut", @"drained", @"exitCode", @"truncated", @"readError", @"skipped"])
        state[key] = result[key] ?: (id)NSNull.null;
    return state;
}

- (id)diagnosticJSON:(NSDictionary *)result
{
    NSData *data = result[@"data"];
    return [data isKindOfClass:NSData.class] ?
        [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
}

- (NSDictionary *)diagnosticProcess:(BOOL)accountsd
{
    VMGuestAkdSnapshot snapshot = accountsd ? VMCurrentGuestAccountsd() : VMCurrentGuestAkd();
    if (snapshot.pid <= 1) return @{@"observed":@NO, @"adapterMapped":NSNull.null,
        @"reason":@"native-process-not-observed-or-query-denied"};
    NSDictionary *command = [self diagnosticCommand:@"/usr/bin/vmmap"
        arguments:@[@"-w", [NSString stringWithFormat:@"%d", snapshot.pid]]];
    BOOL current = accountsd ? VMGuestAccountsdUnchanged(snapshot) : VMGuestAkdUnchanged(snapshot);
    NSString *mapping = [[[NSString alloc] initWithData:command[@"data"] ?: [NSData data]
        encoding:NSUTF8StringEncoding] autorelease];
    BOOL parsed = mapping.length && [mapping containsString:
        [NSString stringWithFormat:@"[%d]", snapshot.pid]] &&
        ![mapping containsString:@"has not fully started"];
    uint32_t flags = 0;
    int (*query)(pid_t,unsigned,void *,size_t) = dlsym(RTLD_DEFAULT, "csops");
    int code = query ? query(snapshot.pid, 0, &flags, sizeof(flags)) : -1;
    int error = code ? (query ? errno : ENOSYS) : 0;
    current = current && (accountsd ? VMGuestAccountsdUnchanged(snapshot) : VMGuestAkdUnchanged(snapshot));
    return @{@"observed":@YES, @"pid":@(snapshot.pid), @"uidMatchesCurrentUser":@YES,
        @"path":accountsd ? VMGuestAccountsdPath : VMGuestAkdPath,
        @"processStartSeconds":@(snapshot.started.tv_sec), @"snapshotStillCurrent":@(current),
        @"mappingStage":[self diagnosticCommandState:command], @"mappingParsed":@(parsed),
        @"adapterMapped":current && parsed ?
            @(accountsd ? VMGuestStoreAdapterMapped(mapping,snapshot.pid) : VMGuestBridgeMapped(mapping,snapshot.pid)) : (id)NSNull.null,
        @"codeFlagsQueryError":@(error), @"codeFlags":!error && current ? @(flags) : (id)NSNull.null,
        @"requiresLibraryValidation":!error && current ? @((flags & 0x2000) != 0) : (id)NSNull.null};
}

- (NSString *)storeProxyDiagnosticLogPath
{
    return @"/tmp/virtualmac-store-client-events.log";
}

- (NSDictionary *)diagnosticStoreProxyEvents:(VMGuestAkdSnapshot)proxy
{
    int fd=open([self storeProxyDiagnosticLogPath].fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK);
    if(fd<0)return @{@"available":@NO,@"readError":@(errno),@"clientAdapterInstalled":NSNull.null,
        @"headersForwardedCount":NSNull.null};
    struct stat info;
    if(fstat(fd,&info)||!S_ISREG(info.st_mode)||info.st_uid!=getuid()||info.st_nlink!=1||
        (info.st_mode&0777)!=0600){close(fd);return @{@"available":@NO,@"readError":@(EINVAL),
        @"clientAdapterInstalled":NSNull.null,@"headersForwardedCount":NSNull.null};}
    const off_t maximum=64*1024;off_t offset=MAX((off_t)0,info.st_size-maximum);
    NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)(info.st_size-offset)];
    ssize_t bytes=pread(fd,data.mutableBytes,data.length,offset);int error=errno;close(fd);
    if(bytes<0)return @{@"available":@YES,@"readError":@(error),@"clientAdapterInstalled":NSNull.null,
        @"headersForwardedCount":NSNull.null};
    data.length=(NSUInteger)bytes;
    NSMutableDictionary *result=[NSMutableDictionary dictionaryWithDictionary:
        VMDiagnosticStoreProxyEvents(data,proxy,NSDate.date.timeIntervalSince1970,VMDiagnosticMonotonic(),offset>0)];
    BOOL current=proxy.pid>1&&VMGuestStoreProxyUnchanged(proxy);
    result[@"available"]=@YES;result[@"readError"]=@0;result[@"tailBytesRead"]=@(bytes);
    result[@"tailTruncated"]=@(offset>0);result[@"modifiedAtUnix"]=@(info.st_mtimespec.tv_sec);
    result[@"snapshotStillCurrent"]=@(current);
    if(!current){result[@"clientAdapterInstalled"]=NSNull.null;result[@"headersForwardedCount"]=NSNull.null;}
    return result;
}

- (NSDictionary *)diagnosticStoreProxy
{
    VMGuestAkdSnapshot proxy=VMCurrentGuestStoreProxy();
    NSDictionary *events=[self diagnosticStoreProxyEvents:proxy];
    if(proxy.pid<=1)return @{@"role":@"storeuid-client",@"observed":@NO,@"adapterMapped":NSNull.null,
        @"clientAdapterInstalled":NSNull.null,@"headersForwardedCount":NSNull.null,@"events":events};
    NSDictionary *command=[self diagnosticCommand:@"/usr/bin/vmmap"
        arguments:@[@"-w",[NSString stringWithFormat:@"%d",proxy.pid]]];
    NSString *mapping=[[[NSString alloc] initWithData:command[@"data"]?:[NSData data]
        encoding:NSUTF8StringEncoding] autorelease];
    BOOL current=VMGuestStoreProxyUnchanged(proxy),parsed=VMGuestStoreProxyMappingParsed(mapping,proxy.pid);
    uint32_t flags=0;int(*query)(pid_t,unsigned,void*,size_t)=dlsym(RTLD_DEFAULT,"csops");
    int code=query?query(proxy.pid,0,&flags,sizeof(flags)):-1;
    int error=code?(query?errno:ENOSYS):0;current=current&&VMGuestStoreProxyUnchanged(proxy);
    return @{@"role":@"storeuid-client",@"observed":@YES,@"pid":@(proxy.pid),@"path":VMGuestStoreProxyPath,
        @"uidMatchesCurrentUser":@YES,@"processStartSeconds":@(proxy.started.tv_sec),@"snapshotStillCurrent":@(current),
        @"mappingStage":[self diagnosticCommandState:command],@"mappingParsed":@(parsed),
        @"adapterMapped":current&&parsed?@(VMGuestStoreProxyMapped(mapping,proxy.pid)):(id)NSNull.null,
        @"codeFlagsQueryError":@(error),@"requiresLibraryValidation":!error&&current?@((flags&0x2000)!=0):(id)NSNull.null,
        @"clientAdapterInstalled":current?events[@"clientAdapterInstalled"]:(id)NSNull.null,
        @"headersForwardedCount":current?events[@"headersForwardedCount"]:(id)NSNull.null,@"events":events};
}

- (NSString *)appStoreAgentDiagnosticLogPath
{
    char dir[PATH_MAX] = {0}, resolved[PATH_MAX] = {0};
    size_t len = confstr(_CS_DARWIN_USER_TEMP_DIR, dir, sizeof(dir));
    if (len == 0 || len >= sizeof(dir) || dir[0] != '/') return nil;
    const char *path = realpath(dir, resolved) ? resolved : dir;
    NSString *base = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path length:strlen(path)];
    return [base stringByAppendingPathComponent:@"virtualmac-appstoreagent-events.log"];
}

- (NSDictionary *)diagnosticAppStoreAgentEvents:(VMGuestAkdSnapshot)agent
{
    NSString *logPath = [self appStoreAgentDiagnosticLogPath];
    if (!logPath.length) return @{@"available":@NO,@"readError":@(ENOENT),
        @"redirectAdapterInstalled":NSNull.null,@"redirectBeginCount":NSNull.null,
        @"redirectOkCount":NSNull.null,@"redirectErrorCount":NSNull.null,
        @"clientAdapterInstalled":NSNull.null,@"headersForwardedCount":NSNull.null};
    int fd=open(logPath.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK);
    if(fd<0)return @{@"available":@NO,@"readError":@(errno),
        @"redirectAdapterInstalled":NSNull.null,@"redirectBeginCount":NSNull.null,
        @"redirectOkCount":NSNull.null,@"redirectErrorCount":NSNull.null,
        @"clientAdapterInstalled":NSNull.null,@"headersForwardedCount":NSNull.null};
    struct stat info;
    if(fstat(fd,&info)||!S_ISREG(info.st_mode)||info.st_uid!=getuid()||info.st_nlink!=1||
        (info.st_mode&0777)!=0600){close(fd);return @{@"available":@NO,@"readError":@(EINVAL),
        @"redirectAdapterInstalled":NSNull.null,@"redirectBeginCount":NSNull.null,
        @"redirectOkCount":NSNull.null,@"redirectErrorCount":NSNull.null,
        @"clientAdapterInstalled":NSNull.null,@"headersForwardedCount":NSNull.null};}
    const off_t maximum=64*1024; off_t offset=MAX((off_t)0,info.st_size-maximum);
    NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)(info.st_size-offset)];
    ssize_t bytes=pread(fd,data.mutableBytes,data.length,offset); int error=errno; close(fd);
    if(bytes<0)return @{@"available":@YES,@"readError":@(error),
        @"redirectAdapterInstalled":NSNull.null,@"redirectBeginCount":NSNull.null,
        @"redirectOkCount":NSNull.null,@"redirectErrorCount":NSNull.null,
        @"clientAdapterInstalled":NSNull.null,@"headersForwardedCount":NSNull.null};
    data.length=(NSUInteger)bytes;
    NSMutableDictionary *result=[NSMutableDictionary dictionaryWithDictionary:
        VMDiagnosticAppStoreAgentEvents(data,agent,NSDate.date.timeIntervalSince1970,VMDiagnosticMonotonic(),offset>0)];
    BOOL current=agent.pid>1&&VMGuestAppStoreAgentUnchanged(agent);
    result[@"available"]=@YES; result[@"readError"]=@0; result[@"tailBytesRead"]=@(bytes);
    result[@"tailTruncated"]=@(offset>0); result[@"modifiedAtUnix"]=@(info.st_mtimespec.tv_sec);
    result[@"snapshotStillCurrent"]=@(current);
    if(!current){
        result[@"redirectAdapterInstalled"]=NSNull.null; result[@"redirectBeginCount"]=NSNull.null;
        result[@"redirectOkCount"]=NSNull.null; result[@"redirectErrorCount"]=NSNull.null;
        result[@"clientAdapterInstalled"]=NSNull.null; result[@"headersForwardedCount"]=NSNull.null;
    }
    return result;
}

- (NSDictionary *)diagnosticAppStoreAgent
{
    VMGuestAkdSnapshot agent=VMCurrentGuestAppStoreAgent();
    NSDictionary *events=[self diagnosticAppStoreAgentEvents:agent];
    if(agent.pid<=1)return @{@"role":@"appstoreagent",@"observed":@NO,@"adapterMapped":NSNull.null,
        @"redirectAdapterInstalled":NSNull.null,@"redirectBeginCount":NSNull.null,
        @"redirectOkCount":NSNull.null,@"redirectErrorCount":NSNull.null,
        @"clientAdapterInstalled":NSNull.null,@"headersForwardedCount":NSNull.null,@"events":events};
    NSDictionary *command=[self diagnosticCommand:@"/usr/bin/vmmap"
        arguments:@[@"-w",[NSString stringWithFormat:@"%d",agent.pid]]];
    NSString *mapping=[[[NSString alloc] initWithData:command[@"data"]?:[NSData data]
        encoding:NSUTF8StringEncoding] autorelease];
    BOOL current=VMGuestAppStoreAgentUnchanged(agent),parsed=VMGuestAppStoreAgentMappingParsed(mapping,agent.pid);
    uint32_t flags=0; int(*query)(pid_t,unsigned,void*,size_t)=dlsym(RTLD_DEFAULT,"csops");
    int code=query?query(agent.pid,0,&flags,sizeof(flags)):-1;
    int error=code?(query?errno:ENOSYS):0; current=current&&VMGuestAppStoreAgentUnchanged(agent);
    return @{@"role":@"appstoreagent",@"observed":@YES,@"pid":@(agent.pid),@"path":VMGuestAppStoreAgentPath,
        @"uidMatchesCurrentUser":@YES,@"processStartSeconds":@(agent.started.tv_sec),@"snapshotStillCurrent":@(current),
        @"mappingStage":[self diagnosticCommandState:command],@"mappingParsed":@(parsed),
        @"adapterMapped":current&&parsed?@(VMGuestAppStoreAgentMapped(mapping,agent.pid)):(id)NSNull.null,
        @"codeFlagsQueryError":@(error),@"requiresLibraryValidation":!error&&current?@((flags&0x2000)!=0):(id)NSNull.null,
        @"redirectAdapterInstalled":current?events[@"redirectAdapterInstalled"]:(id)NSNull.null,
        @"redirectBeginCount":current?events[@"redirectBeginCount"]:(id)NSNull.null,
        @"redirectOkCount":current?events[@"redirectOkCount"]:(id)NSNull.null,
        @"redirectErrorCount":current?events[@"redirectErrorCount"]:(id)NSNull.null,
        @"clientAdapterInstalled":current?events[@"clientAdapterInstalled"]:(id)NSNull.null,
        @"headersForwardedCount":current?events[@"headersForwardedCount"]:(id)NSNull.null,@"events":events};
}

- (NSDictionary *)diagnosticRecentEvents
{
    int fd = open("/tmp/sepbridge-events.log",O_RDONLY|O_NOFOLLOW);
    struct stat info;
    if (fd < 0) return @{@"available":@NO,@"readError":@(errno)};
    if (fstat(fd,&info) || !S_ISREG(info.st_mode) || info.st_uid != getuid() || info.st_nlink != 1) {
        close(fd); return @{@"available":@NO,@"readError":@(EINVAL)};
    }
    const size_t maximum = 128 * 1024;
    off_t offset = MAX((off_t)0, info.st_size - (off_t)maximum);
    NSMutableData *tail = [NSMutableData dataWithLength:(NSUInteger)(info.st_size-offset)];
    ssize_t count = pread(fd,tail.mutableBytes,tail.length,offset); close(fd);
    if (count < 0) return @{@"available":@YES,@"readError":@(errno)};
    tail.length = (NSUInteger)count;
    NSString *text = [[[NSString alloc] initWithData:tail encoding:NSUTF8StringEncoding] autorelease];
    VMGuestAkdSnapshot akd = VMCurrentGuestAkd();
    VMGuestAkdSnapshot accountsd = VMCurrentGuestAccountsd();
    NSMutableDictionary *events = [NSMutableDictionary dictionary];
    NSMutableDictionary *codes = [NSMutableDictionary dictionary];
    NSUInteger current = 0, prior = 0, invalid = 0, unverifiedTime = 0;
    double monotonicNow = VMDiagnosticMonotonic();
    double wallNow = NSDate.date.timeIntervalSince1970;
    NSSet *known = [NSSet setWithArray:@[@"forward-ok",@"forward-fail",@"independent-anisette",
        @"transport-connect-fail",@"transport-read-fail",@"transport-write-fail",@"crash",
        @"loaded",@"install-pass",@"remote-token-unavailable"]];
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if (![line hasPrefix:@"VMSEP "]) { if (line.length) invalid++; continue; }
        NSData *json = [[line substringFromIndex:6] dataUsingEncoding:NSUTF8StringEncoding];
        id event = [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL];
        if (![event isKindOfClass:NSDictionary.class] || ![event[@"pid"] isKindOfClass:NSNumber.class]) {
            invalid++; continue;
        }
        pid_t pid = [event[@"pid"] intValue];
        if (pid <= 1 || (pid != akd.pid && pid != accountsd.pid)) { prior++; continue; }
        id timestamp = event[@"time"];
        if (![timestamp isKindOfClass:NSNumber.class] || !isfinite([timestamp doubleValue])) {
            unverifiedTime++; continue;
        }
        struct timeval started = pid == akd.pid ? akd.started : accountsd.started;
        if (!VMDiagnosticEventTimeMatches(timestamp,started,wallNow,monotonicNow)) { prior++; continue; }
        current++;
        id name = event[@"event"];
        NSString *safe = [name isKindOfClass:NSString.class] && [known containsObject:name] ? name : @"other";
        events[safe] = @([events[safe] unsignedIntegerValue] + 1);
        id code = event[@"errCode"] ?: event[@"code"];
        if ([code isKindOfClass:NSNumber.class] && [code longLongValue] != 0 &&
            [code longLongValue] >= -1000000 && [code longLongValue] <= 1000000) {
            NSString *key = [NSString stringWithFormat:@"%lld",[code longLongValue]];
            codes[key] = @([codes[key] unsignedIntegerValue] + 1);
        }
    }
    BOOL stillCurrent = (akd.pid < 0 || VMGuestAkdUnchanged(akd)) &&
        (accountsd.pid < 0 || VMGuestAccountsdUnchanged(accountsd));
    return @{@"available":@YES,@"readError":@0,@"fileBytes":@(info.st_size),
        @"modifiedAtUnix":@(info.st_mtimespec.tv_sec),@"tailBytesRead":@(count),
        @"tailTruncated":@(offset > 0),@"currentPidRecords":@(current),
        @"otherPidRecords":@(prior),@"unparsedRecords":@(invalid),
        @"samePidUnverifiedTimeRecords":@(unverifiedTime),@"eventClock":@"monotonic",
        @"pidSnapshotsStillCurrent":@(stillCurrent),@"eventCounts":events,@"errorCodeCounts":codes};
}

- (NSString *)appleServicesDiagnosticDirectory
{
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/VirtualMac"];
}

- (NSString *)writeAppleServicesDiagnosticReport:(NSDictionary *)report error:(NSError **)error
{
    NSString *directory = [self appleServicesDiagnosticDirectory];
    BOOL saved = [NSFileManager.defaultManager createDirectoryAtPath:directory
        withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:error];
    struct stat info;
    saved = saved && !lstat(directory.fileSystemRepresentation,&info) &&
        S_ISDIR(info.st_mode) && info.st_uid == getuid() && !(info.st_mode & 0077);
    if (!saved) {
        if (error && !*error) *error = [NSError errorWithDomain:NSCocoaErrorDomain
            code:NSFileWriteNoPermissionError userInfo:nil];
        return nil;
    }
    NSString *path = [directory stringByAppendingPathComponent:[NSString stringWithFormat:
        @"AppleServices-%.0f-%@.json",NSDate.date.timeIntervalSince1970,NSUUID.UUID.UUIDString]];
    NSData *data = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:error];
    saved = saved && data && [data writeToFile:path options:NSDataWritingAtomic error:error];
    if (saved && chmod(path.fileSystemRepresentation,0600)) {
        saved = NO;
        if (error && !*error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
    }
    return saved ? path : nil;
}

- (NSDictionary *)appleServicesDiagnosticReport
{
    NSTimeInterval started = NSProcessInfo.processInfo.systemUptime;
    self.diagnosticDeadline = started + 15.0;
    NSDictionary *host = [NSDictionary dictionaryWithContentsOfFile:VMHostConfiguration];
    NSDictionary *system = [NSDictionary dictionaryWithContentsOfFile:@"/System/Library/CoreServices/SystemVersion.plist"];
    NSDictionary *identityCommand = [self diagnosticCommand:
        [VMLibrary stringByAppendingPathComponent:@"independent-identity-provider"] arguments:@[@"--status"]];
    id identity = [self diagnosticJSON:identityCommand];
    NSDictionary *octagonCommand = [self diagnosticCommand:@"/usr/sbin/otctl" arguments:@[@"status",@"--json"]];
    NSDictionary *ckksCommand = [self diagnosticCommand:@"/usr/sbin/ckksctl" arguments:@[@"status",@"--json"]];
    NSMutableDictionary *environment = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"DYLD_INSERT_LIBRARIES",@"VM_SEP_BRIDGE",@"VM_STORE_IDENTITY",
        @"VM_INDEPENDENT_IDENTITY_PORT",@"VM_INDEPENDENT_IDENTITY_TOKEN",@"VM_SEP_REMOTE_TOKEN"]) {
        NSDictionary *value = [self diagnosticCommand:@"/bin/launchctl" arguments:@[@"getenv",key]];
        NSData *data = value[@"data"];
        NSString *text = [data isKindOfClass:NSData.class] ? [[[NSString alloc]
            initWithData:data encoding:NSUTF8StringEncoding] autorelease] : nil;
        environment[key] = @{@"present":text ? @([text stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0) : (id)NSNull.null,
            @"stage":[self diagnosticCommandState:value]};
    }
    NSMutableDictionary *safeIdentity = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"ready",@"bound",@"storeReady",@"needsPreparation"])
        safeIdentity[key] = VMDiagnosticBoolean([identity isKindOfClass:NSDictionary.class] ? identity[key] : nil);
    safeIdentity[@"stage"] = [self diagnosticCommandState:identityCommand];
    id profile = host[@"AppleServicesProfile"];
    NSString *safeProfile = [profile isKindOfClass:NSString.class] &&
        [@[@"independent-v1",@"disabled"] containsObject:profile] ? profile : nil;
    NSString *build = [NSString stringWithContentsOfFile:[VMLibrary stringByAppendingPathComponent:@".build"]
        encoding:NSUTF8StringEncoding error:NULL];
    BOOL safeBuild = build.length > 0 && build.length < 128 &&
        [build rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:
            @"0123456789abcdefABCDEF-\n"] invertedSet]].location == NSNotFound;
    NSDictionary *akdReport = [self diagnosticProcess:NO];
    NSDictionary *accountsdReport = [self diagnosticProcess:YES];
    NSDictionary *storeProxyReport = [self diagnosticStoreProxy];
    NSDictionary *appStoreAgentReport = [self diagnosticAppStoreAgent];
    self.diagnosticDeadline = 0;
    return @{@"schema":@1, @"generatedAtUnix":@(NSDate.date.timeIntervalSince1970),
        @"collectionBudgetSeconds":@15,@"collectionDurationSeconds":@(NSProcessInfo.processInfo.systemUptime-started),
        @"systemVersion":system[@"ProductVersion"] ?: (id)NSNull.null,
        @"systemBuild":system[@"ProductBuildVersion"] ?: (id)NSNull.null,
        @"guestPayloadBuild":safeBuild ? [build stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet] : (id)NSNull.null,
        @"hostEnabled":VMDiagnosticBoolean(host[@"AppleServicesEnabled"]),
        @"profile":safeProfile ?: (id)NSNull.null, @"identity":safeIdentity,
        @"environmentPresence":environment,
        @"akd":akdReport, @"accountsd":accountsdReport,
        @"storeProxy":storeProxyReport,
        @"appstoreagent":appStoreAgentReport,
        @"trust":VMDiagnosticTrustSummary([self diagnosticJSON:octagonCommand],[self diagnosticJSON:ckksCommand]),
        @"trustStages":@{@"octagon":[self diagnosticCommandState:octagonCommand],
            @"ckks":[self diagnosticCommandState:ckksCommand]},
        @"recentEvents":[self diagnosticRecentEvents],
        @"mediaSignInVerified":NSNull.null};
}

- (void)createAppleServicesDiagnosticReport:(NSMenuItem *)sender
{
    (void)sender;
    if (self.diagnosticPreparing) return;
    self.diagnosticPreparing = YES; self.diagnosticMenuItem.enabled = NO;
    self.diagnosticMenuItem.title = VML(@"Creating Apple Services Diagnostic Report…");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            NSDictionary *report = [self appleServicesDiagnosticReport];
            NSError *error = nil;
            NSString *path = [self writeAppleServicesDiagnosticReport:report error:&error];
            BOOL saved = path != nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                self.diagnosticPreparing = NO; self.diagnosticMenuItem.enabled = YES;
                self.diagnosticMenuItem.title = VML(@"Create Apple Services Diagnostic Report");
                if (saved) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:path]]];
                else {
                    fprintf(stderr,"[GuestTools] diagnostic-save failed code=%ld\n",(long)error.code);
                    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
                    alert.messageText = VML(@"Could Not Save"); [alert runModal];
                }
            });
        }
    });
}

- (void)identityStatusTick:(NSTimer *)timer
{
    (void)timer; [self refreshIdentityStatus];
}

- (void)stopIdentityTask:(NSTask *)task
{
    if (!task.running) return;
    [task terminate];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
        dispatch_get_main_queue(), ^{
            if (task.running) kill(task.processIdentifier, SIGKILL); // own provider only
        });
}

- (void)startIndependentIdentity
{
    if (self.identityStarting || self.identityPreparing || self.identityServer.running ||
        ![self preferenceForKey:VMSEPBridgeKey defaultValue:NO] ||
        NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 15 ||
        ![self securityPolicySupportsOpenGL] ||
        ![self.identityStatus[@"ready"] boolValue]) return;
    self.identityStarting = YES;
    fprintf(stderr, "[GuestTools] provider-start requested\n");
    NSUInteger generation = ++self.identityGeneration;
    unsigned char random[32]; arc4random_buf(random, sizeof(random));
    NSMutableString *token = [NSMutableString string];
    for (unsigned i = 0; i < sizeof(random); i++) [token appendFormat:@"%02x", random[i]];
    self.identityToken = token;
    NSTask *task = [[[NSTask alloc] init] autorelease];
    task.launchPath = [VMLibrary stringByAppendingPathComponent:@"independent-identity-provider"];
    task.arguments = @[@"--serve"];
    NSMutableDictionary *environment = [NSProcessInfo.processInfo.environment mutableCopy];
    [environment removeObjectForKey:@"DYLD_INSERT_LIBRARIES"];
    // A repair relaunch inherits the previous provider's published port.
    // Always request a fresh random listener instead of rebinding that port.
    [environment removeObjectForKey:@"VM_INDEPENDENT_IDENTITY_PORT"];
    environment[@"VM_INDEPENDENT_IDENTITY_TOKEN"] = token;
    task.environment = environment; [environment release];
    NSPipe *pipe = [NSPipe pipe]; task.standardOutput = pipe;
    self.identityServer = task;
    @try { [task launch]; }
    @catch (__unused NSException *exception) { self.identityStarting = NO; self.identityServer = nil; return; }
    // A missing startup line must not hang the menu extra indefinitely.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5LL * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (self.identityStarting && self.identityServer == task && task.running)
            [self stopIdentityTask:task];
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
        NSMutableData *line = [NSMutableData data];
        while (line.length < 16) {
            NSData *byte = [pipe.fileHandleForReading readDataOfLength:1];
            if (!byte.length || ((const uint8_t *)byte.bytes)[0] == '\n') break;
            [line appendData:byte];
        }
        NSString *text = [[[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding] autorelease];
        NSString *port = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        BOOL valid = port.length && port.length <= 5 &&
            [port rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound &&
            port.integerValue >= 1024 && port.integerValue <= 65535;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.identityGeneration || self.identityServer != task) {
                [self stopIdentityTask:task]; return;
            }
            self.identityStarting = NO;
            if (!valid || !task.running) {
                [self stopIdentityTask:task];
                self.identityServer = nil; self.identityPort = nil; [self applyOpenGL]; return;
            }
            self.identityPort = port;
            fprintf(stderr, "[GuestTools] provider-port ready=%d running=%d\n", valid, task.running);
            self.akdRefreshPending = YES;
            self.appStoreAgentRefreshPending = YES;
            [self applyOpenGL];
            // Guest akd must inherit the new user environment. This occurs once
            // at provider startup, never on every menu opening/request.
        });
    });
}

- (void)showAppleServices:(NSMenuItem *)sender
{
    (void)sender;
    if (self.identityPreparing || self.identityStarting || self.storePreparing) {
        [self.identityProgressAlert.window makeKeyAndOrderFront:nil]; return;
    }
    [self refreshIdentityStatus];
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = VML(@"Apple Services Identity");
    alert.informativeText = [self.identityStatus[@"ready"] boolValue]
        ? VML(@"Independent identity is ready. iCloud and media sign-in still require verification in their apps.")
        : VML(@"Prepare a separate identity for this Virtual Mac before signing in. Existing account data is preserved.");
    if (!self.hostRelayToken.length)
        alert.informativeText = VML(@"Enable the independent-v1 identity profile for this VM. Guest Tools will guide identity preparation; iCloud and media sign-in are verified separately. Copied ADI identities stay blocked until a new identity is prepared. Disabling adapters preserves account data.");
    [alert addButtonWithTitle:VML(@"Prepare Independent Identity")];
    [alert addButtonWithTitle:VML(@"Open Apple Account Settings")];
    [alert addButtonWithTitle:VML(@"Disable Apple Service Adapters")];
    [alert addButtonWithTitle:VML(@"Cancel")];
    NSModalResponse choice = [alert runModal];
    if (choice == NSAlertSecondButtonReturn) {
        NSAlert *waiting = [[[NSAlert alloc] init] autorelease];
        waiting.messageText = VML(@"Apple Services Identity");
        waiting.informativeText = VML(@"Identity preparation and Apple sign-in are separate. Apple Account may keep loading while it contacts Apple; wait for the system page to confirm sign-in. Media services must be checked in each app.");
        [waiting addButtonWithTitle:VML(@"OK")]; [waiting runModal];
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings"]];
    } else if (choice == NSAlertThirdButtonReturn) {
        self.identityGeneration++;
        [self.preferences setBool:NO forKey:VMSEPBridgeKey];
        [self stopIdentityTask:self.identityServer];
        self.identityServer = nil; self.identityPort = nil; self.identityToken = nil;
        self.akdRefreshPending = YES;
        [self applyOpenGL];
    } else if (choice == NSAlertFirstButtonReturn && !self.identityPreparing) {
        self.identityPreparing = YES;
        [self updateMenu];
        NSAlert *progress = [[[NSAlert alloc] init] autorelease];
        progress.messageText = VML(@"Preparing independent identity…");
        progress.informativeText = VML(@"Preparation can take up to 110 seconds. Keep Guest Tools open; your existing account data is preserved.");
        NSProgressIndicator *spinner = [[[NSProgressIndicator alloc]
            initWithFrame:NSMakeRect(0, 0, 280, 24)] autorelease];
        spinner.style = NSProgressIndicatorStyleSpinning;
        spinner.indeterminate = YES; [spinner startAnimation:nil];
        progress.accessoryView = spinner;
        self.identityProgressAlert = progress;
        [progress.window makeKeyAndOrderFront:nil];
        // Initial HTTPS provisioning has its own 110s budget. Auth requests
        // subsequently use existing state only, avoiding the old 15s race.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
            [self outputForExecutable:[VMLibrary stringByAppendingPathComponent:@"independent-identity-provider"]
                arguments:@[@"--prepare"]];
            BOOL ready = [[self independentIdentityStatus][@"ready"] boolValue];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.identityPreparing = NO;
                [self.identityProgressAlert.window orderOut:nil];
                self.identityProgressAlert = nil;
                NSMutableDictionary *status = [self.identityStatus mutableCopy];
                if (!status) status = [NSMutableDictionary new];
                status[@"ready"] = @(ready);
                self.identityStatus = status; [status release];
                if (ready) { [self.preferences setBool:YES forKey:VMSEPBridgeKey]; [self startIndependentIdentity]; }
                [self updateMenu];
                NSAlert *result = [[[NSAlert alloc] init] autorelease];
                result.messageText = VML(@"Apple Services Identity");
                result.informativeText = ready
                    ? VML(@"Independent identity is ready. iCloud and media sign-in still require verification in their apps.")
                    : VML(@"Identity preparation failed. Existing identity was kept; check the Guest Tools log and try again.");
                [result runModal];
            });
        });
    }
}

- (void)showMediaIdentity:(NSMenuItem *)sender
{
    (void)sender;
    if (self.identityPreparing || self.identityStarting || self.storePreparing) {
        [self.identityProgressAlert.window makeKeyAndOrderFront:nil]; return;
    }
    if (![self preferenceForKey:VMSEPBridgeKey defaultValue:NO]) return;
    self.storePreparing = YES;
    [self updateMenu];
    NSAlert *progress = [[[NSAlert alloc] init] autorelease];
    progress.messageText = VML(@"Prepare Media Identity");
    progress.informativeText = VML(@"Media identity preparation can take up to 200 seconds. Keep Guest Tools open; your iCloud identity and account data are preserved.");
    NSProgressIndicator *spinner = [[[NSProgressIndicator alloc]
        initWithFrame:NSMakeRect(0, 0, 280, 24)] autorelease];
    spinner.style = NSProgressIndicatorStyleSpinning;
    spinner.indeterminate = YES; [spinner startAnimation:nil];
    progress.accessoryView = spinner;
    self.identityProgressAlert = progress;
    [progress.window makeKeyAndOrderFront:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_BACKGROUND, 0), ^{
        @autoreleasepool {
            [self outputForExecutable:[VMLibrary stringByAppendingPathComponent:@"independent-identity-provider"]
                arguments:@[@"--prepare-store"]];
            NSDictionary *status = [[self independentIdentityStatus] retain];
            BOOL loaded = VMStoreIdentityReady(status) && [self queryStoreAdapterLoaded];
            dispatch_async(dispatch_get_main_queue(), ^{
                self.storePreparing = NO;
                [self.identityProgressAlert.window orderOut:nil];
                self.identityProgressAlert = nil;
                self.identityStatus = status; [status release];
                self.storeAdapterLoaded = loaded;
                // Media preparation does not replace the running provider or
                // refresh akd: an already successful iCloud session stays intact.
                if (VMStoreIdentityReady(self.identityStatus))
                    self.appStoreAgentRefreshPending = YES;
                [self applyOpenGL]; [self updateMenu];
                NSAlert *result = [[[NSAlert alloc] init] autorelease];
                result.messageText = VML(@"Prepare Media Identity");
                result.informativeText = VMStoreIdentityReady(self.identityStatus)
                    ? self.storeAdapterLoaded
                        ? VML(@"Media identity is ready. Quit and reopen App Store, Music, or TV normally, then verify sign-in in each app. Existing system processes may still use the previous libraries.")
                        : VML(@"Media identity is prepared, but the adapter is not confirmed in native accountsd. System loading protection may block it; Guest Tools does not change Apple signatures or disable protection. Reopening media apps alone does not prove this gate is resolved.")
                    : VML(@"Identity preparation failed. Existing identity was kept; check the Guest Tools log and try again.");
                [result runModal];
            });
        }
    });
}

- (NSXPCInterface *)storeUIDSignInInterface
{
    Class requestClass = NSClassFromString(@"AMSAuthenticateRequest");
    Class resultClass = NSClassFromString(@"AMSAuthenticateResult");
    if (!requestClass || !resultClass) return nil;
    SEL selector = @selector(handleAuthenticateRequest:resultHandler:);
    Protocol *nativeProtocol = objc_getProtocol("ASDNotificationCenterDialogObserver");
    if (!nativeProtocol) nativeProtocol = objc_getProtocol("ISUIService");
    if (nativeProtocol) {
        NSXPCInterface *native = [NSXPCInterface interfaceWithProtocol:nativeProtocol];
        NSSet *arg0 = [native classesForSelector:selector argumentIndex:0 ofReply:NO];
        NSSet *rep0 = [native classesForSelector:selector argumentIndex:0 ofReply:YES];
        NSSet *rep1 = [native classesForSelector:selector argumentIndex:1 ofReply:YES];
        if ([arg0 containsObject:requestClass] && [rep0 containsObject:resultClass] &&
            [rep1 containsObject:NSError.class])
            return native;
    }
    NSXPCInterface *interface = [NSXPCInterface interfaceWithProtocol:@protocol(VMGuestStoreUIDAuthProxy)];
    [interface setClasses:[NSSet setWithObject:requestClass]
              forSelector:selector argumentIndex:0 ofReply:NO];
    [interface setClasses:[NSSet setWithObject:resultClass]
              forSelector:selector argumentIndex:0 ofReply:YES];
    [interface setClasses:[NSSet setWithObject:NSError.class]
              forSelector:selector argumentIndex:1 ofReply:YES];
    return interface;
}

- (id)buildMediaAuthenticateRequestForMediaType:(NSString *)mediaType
                                        account:(id)account
                             authenticationType:(NSUInteger)authType
{
    dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices", RTLD_LAZY | RTLD_LOCAL);
    dlopen("/System/Library/PrivateFrameworks/StoreFoundation.framework/StoreFoundation", RTLD_LAZY | RTLD_LOCAL);
    Class optionsClass = NSClassFromString(@"AMSAuthenticateOptions");
    Class requestClass = NSClassFromString(@"AMSAuthenticateRequest");
    Class infoClass = NSClassFromString(@"AMSProcessInfo");
    if (!optionsClass || !requestClass || !infoClass || !mediaType.length) return nil;
    // Apple's Accounts bag routes unknown third-party bundle IDs to
    // /auth/v1/native/fast (HTTP 429) instead of /auth/v1/native (HTTP 200).
    // Use the canonical first-party client bundle ID for each media domain.
    NSString *clientBundleID = @"com.apple.AppStore";
    if ([mediaType hasSuffix:@".itunes"]) {
        clientBundleID = @"com.apple.Music";
    } else if ([mediaType hasSuffix:@".books"]) {
        clientBundleID = @"com.apple.iBooksX";
    }
    id info = nil;
    if ([infoClass instancesRespondToSelector:sel_registerName("initWithBundleIdentifier:")]) {
        info = [((id (*)(id, SEL, id))objc_msgSend)([infoClass alloc],
            sel_registerName("initWithBundleIdentifier:"), clientBundleID) autorelease];
    }
    if (!info) {
        info = ((id (*)(id, SEL))objc_msgSend)((id)infoClass, sel_registerName("currentProcess"));
    }
    if (info && [info respondsToSelector:sel_registerName("setAccountMediaType:")]) {
        ((void (*)(id, SEL, id))objc_msgSend)(info, sel_registerName("setAccountMediaType:"), mediaType);
    }
    id options = [[[optionsClass alloc] init] autorelease];
    if (!options) return nil;
    if ([options respondsToSelector:sel_registerName("setAuthenticationType:")])
        ((void (*)(id, SEL, NSUInteger))objc_msgSend)(options, sel_registerName("setAuthenticationType:"), authType);
    if ([options respondsToSelector:sel_registerName("setCanMakeAccountActive:")])
        ((void (*)(id, SEL, BOOL))objc_msgSend)(options, sel_registerName("setCanMakeAccountActive:"), YES);
    if ([options respondsToSelector:sel_registerName("setMediaType:")])
        ((void (*)(id, SEL, id))objc_msgSend)(options, sel_registerName("setMediaType:"), mediaType);
    if (info && [options respondsToSelector:sel_registerName("setClientInfo:")])
        ((void (*)(id, SEL, id))objc_msgSend)(options, sel_registerName("setClientInfo:"), info);
    return [((id (*)(id, SEL, id, id))objc_msgSend)([requestClass alloc],
        sel_registerName("initWithAccount:options:"), account, options) autorelease];
}

- (id)buildAppStoreAuthenticateRequest
{
    return [self buildMediaAuthenticateRequestForMediaType:@"com.apple.AppleMediaServices.accountmediatype.appstore"
                                                   account:nil
                                        authenticationType:2];
}

- (void)performMediaSignInForMediaType:(NSString *)mediaType
                               account:(id)account
                    authenticationType:(NSUInteger)authType
                            completion:(void (^)(id result, BOOL cancelled, NSError *error))completion
{
    id request = [self buildMediaAuthenticateRequestForMediaType:mediaType account:account authenticationType:authType];
    NSXPCInterface *interface = [self storeUIDSignInInterface];
    if (!request || !interface) {
        if (completion) completion(nil, NO, [NSError errorWithDomain:@"VirtualMacGuestTools" code:1 userInfo:nil]);
        return;
    }
    NSXPCConnection *connection = vmGuestStoreSignInConnectionFactory
        ? vmGuestStoreSignInConnectionFactory()
        : [[NSXPCConnection alloc] initWithMachServiceName:@"com.apple.storeuid" options:0];
    if (!connection) {
        if (completion) completion(nil, NO, [NSError errorWithDomain:@"VirtualMacGuestTools" code:2 userInfo:nil]);
        return;
    }
    connection.remoteObjectInterface = interface;
    VMGuestStoreSignInGuard *guard = [[VMGuestStoreSignInGuard alloc] init];
    atomic_init(&guard->completed, 0);
    guard.connection = connection;
    guard.completion = completion;
    [connection release];
    connection.interruptionHandler = ^{
        [guard finishWithResult:nil cancelled:NO error:[NSError errorWithDomain:@"VirtualMacGuestTools" code:3 userInfo:nil]];
    };
    connection.invalidationHandler = ^{
        [guard finishWithResult:nil cancelled:NO error:[NSError errorWithDomain:@"VirtualMacGuestTools" code:4 userInfo:nil]];
    };
    [connection resume];
    id<VMGuestStoreUIDAuthProxy> proxy = [connection remoteObjectProxyWithErrorHandler:^(NSError *error) {
        [guard finishWithResult:nil cancelled:VMGuestStoreErrorIsCancelled(error) error:error];
    }];
    if (!proxy) {
        [guard finishWithResult:nil cancelled:NO error:[NSError errorWithDomain:@"VirtualMacGuestTools" code:5 userInfo:nil]];
        [guard release];
        return;
    }
    [proxy handleAuthenticateRequest:request resultHandler:^(id result, NSError *error) {
        id okResult = (error == nil) ? result : nil;
        [guard finishWithResult:okResult cancelled:VMGuestStoreErrorIsCancelled(error) error:error];
    }];
    [guard release];
}

- (void)runUnifiedMediaSignInDomains:(NSArray *)domains
                               index:(NSUInteger)index
                             attempt:(NSUInteger)attempt
                           activated:(NSMutableArray *)activated
                      primaryAccount:(id)primaryAccount
                          firstError:(NSError *)firstError
                          completion:(void (^)(NSArray *activatedDomains, BOOL cancelled, NSError *firstError))completion
{
    if (index >= domains.count) {
        NSArray *snapshot = [[activated copy] autorelease];
        if (completion) completion(snapshot, NO, firstError);
        return;
    }
    NSString *mediaType = domains[index];
    NSUInteger authType = (index == 0) ? 2 : 0;
    void (^savedCompletion)(NSArray *, BOOL, NSError *) = [completion copy];
    [domains retain];
    [activated retain];
    [primaryAccount retain];
    [firstError retain];
    void (^executeStep)(void) = ^{
        [self performMediaSignInForMediaType:mediaType
                                     account:(index == 0 ? nil : primaryAccount)
                          authenticationType:authType
                                  completion:^(id result, BOOL cancelled, NSError *error) {
            if (cancelled && index == 0) {
                if (savedCompletion) savedCompletion(@[], YES, error);
            } else if (index > 0 && attempt == 0 && (result == nil || error != nil) &&
                       VMGuestStoreErrorIsRateLimited(error)) {
                fprintf(stderr, "[GuestTools] media-signin domain=%s rate-limited (429), retrying after %.1fs\n",
                    mediaType.UTF8String ?: "", vmGuestMediaRateLimitRetryDelaySeconds);
                NSTimeInterval retryDelay = vmGuestMediaRateLimitRetryDelaySeconds;
                if (retryDelay > 0.0) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(retryDelay * NSEC_PER_SEC)),
                                   dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                        @autoreleasepool {
                            [self runUnifiedMediaSignInDomains:domains
                                                         index:index
                                                       attempt:1
                                                     activated:activated
                                                primaryAccount:primaryAccount
                                                    firstError:firstError
                                                    completion:savedCompletion];
                            [firstError release];
                            [primaryAccount release];
                            [activated release];
                            [domains release];
                            [savedCompletion release];
                        }
                    });
                    return;
                }
                [self runUnifiedMediaSignInDomains:domains
                                             index:index
                                           attempt:1
                                         activated:activated
                                    primaryAccount:primaryAccount
                                        firstError:firstError
                                        completion:savedCompletion];
            } else {
                id nextAccount = primaryAccount;
                NSError *nextError = firstError;
                if (result != nil && error == nil) {
                    [activated addObject:mediaType];
                    if (index == 0 && [result respondsToSelector:sel_registerName("account")]) {
                        id acct = ((id (*)(id, SEL))objc_msgSend)(result, sel_registerName("account"));
                        if (acct) nextAccount = acct;
                    }
                } else if (!nextError && error) {
                    nextError = error;
                }
                if (index == 0 && (result == nil || error != nil)) {
                    NSArray *snapshot = [[activated copy] autorelease];
                    if (savedCompletion) savedCompletion(snapshot, NO, nextError);
                } else {
                    [self runUnifiedMediaSignInDomains:domains
                                                 index:index + 1
                                               attempt:0
                                             activated:activated
                                        primaryAccount:nextAccount
                                            firstError:nextError
                                            completion:savedCompletion];
                }
            }
            [firstError release];
            [primaryAccount release];
            [activated release];
            [domains release];
            [savedCompletion release];
        }];
    };
    NSTimeInterval paceDelay = (index > 0 && attempt == 0) ? vmGuestMediaInterDomainDelaySeconds : 0.0;
    if (paceDelay > 0.0) {
        void (^savedStep)(void) = [executeStep copy];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(paceDelay * NSEC_PER_SEC)),
                       dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            @autoreleasepool {
                savedStep();
                [savedStep release];
            }
        });
    } else {
        executeStep();
    }
}

- (void)runUnifiedMediaSignInDomains:(NSArray *)domains
                               index:(NSUInteger)index
                           activated:(NSMutableArray *)activated
                      primaryAccount:(id)primaryAccount
                          firstError:(NSError *)firstError
                          completion:(void (^)(NSArray *activatedDomains, BOOL cancelled, NSError *firstError))completion
{
    [self runUnifiedMediaSignInDomains:domains
                                 index:index
                               attempt:0
                             activated:activated
                        primaryAccount:primaryAccount
                            firstError:firstError
                            completion:completion];
}

- (void)performUnifiedMediaSignInWithCompletion:(void (^)(NSArray *activatedDomains, BOOL cancelled, NSError *firstError))completion
{
    // Unified 3-domain Apple Media sign-in via native LV=0 com.apple.storeuid:
    // 1) appstore (interactive Always=2) prompts once for credentials;
    // 2) itunes (Music/TV/Podcasts) & books follow with SilentPreferred=0 and
    //    the returned account so credentials can be reused without re-prompting.
    NSArray *domains = @[
        @"com.apple.AppleMediaServices.accountmediatype.appstore",
        @"com.apple.AppleMediaServices.accountmediatype.itunes",
        @"com.apple.AppleMediaServices.accountmediatype.books",
    ];
    NSMutableArray *activated = [NSMutableArray array];
    [self runUnifiedMediaSignInDomains:domains
                                 index:0
                             activated:activated
                        primaryAccount:nil
                            firstError:nil
                            completion:completion];
}

- (void)signInAppStore:(NSMenuItem *)sender
{
    (void)sender;
    if (self.identityPreparing || self.identityStarting || self.storePreparing || self.storeSigningIn) return;
    if (!VMGuestAkdWakeAllowed() || ![self preferenceForKey:VMSEPBridgeKey defaultValue:NO] ||
        !VMStoreIdentityReady(self.identityStatus)) return;
    self.storeSigningIn = YES;
    [self updateMenu];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            [self performUnifiedMediaSignInWithCompletion:^(NSArray *activatedDomains, BOOL cancelled, NSError *firstError) {
                fprintf(stderr, "[GuestTools] media-signin activated=%lu cancelled=%d code=%ld\n",
                    (unsigned long)activatedDomains.count, cancelled, (long)firstError.code);
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.storeSigningIn = NO;
                    [self updateMenu];
                    if (cancelled) return;
                    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
                    alert.messageText = VML(@"Sign In to Apple Media Services…");
                    if (activatedDomains.count >= 3) {
                        alert.informativeText = VML(@"Apple Media Services sign-in succeeded for App Store, Music, TV, and Books.");
                    } else if (activatedDomains.count > 0) {
                        alert.informativeText = VML(@"Apple Media Services sign-in completed for some services. Open App Store, Music, TV, or Books to verify your account.");
                    } else {
                        alert.informativeText = VML(@"Apple Media Services sign-in did not complete. Make sure Media Identity is prepared and try again.");
                    }
                    [alert addButtonWithTitle:VML(@"OK")];
                    [alert runModal];
                });
            }];
        }
    });
}

- (NSImage *)statusImageNamed:(NSString *)name
{
    NSImage *image = [NSImage imageNamed:name];
    image.template = YES;
    image.size = NSMakeSize(18, 18);
    return image;
}

- (void)updateMenu
{
    BOOL available = [self openGLAvailable];
    BOOL enabled = available &&
        [self preferenceForKey:VMOpenGLKey defaultValue:YES];
    self.statusMenuItem.title = VML(@"Virtual Mac");
    self.openGLMenuItem.state = enabled ? NSControlStateValueOn
                                        : NSControlStateValueOff;
    self.openGLMenuItem.enabled = [self guestSupportsOpenGL];
    self.gamepadScriptMenuItem.enabled =
        [NSFileManager.defaultManager fileExistsAtPath:VMGamepadScriptPath];
    self.statusItem.button.image = [self statusImageNamed:enabled
        ? @"vm.laptopcomputer.badge.checkmark" : @"vm.laptopcomputer"];
    self.statusItem.button.imageScaling = NSImageScaleProportionallyDown;
    self.identityMenuItem.enabled = !self.identityPreparing && !self.identityStarting &&
        !self.storePreparing && !self.storeSigningIn;
    self.storeMenuItem.enabled = !self.identityPreparing && !self.identityStarting &&
        !self.storePreparing && !self.storeSigningIn &&
        [self preferenceForKey:VMSEPBridgeKey defaultValue:NO];
    self.storeSignInMenuItem.enabled = !self.identityPreparing && !self.identityStarting &&
        !self.storePreparing && !self.storeSigningIn &&
        [self preferenceForKey:VMSEPBridgeKey defaultValue:NO] &&
        VMStoreIdentityReady(self.identityStatus);
    NSUInteger storeState = VMStoreReadinessState(self.identityStatus, self.storeAdapterLoaded);
    self.storeStatusItem.title = self.storePreparing ? VML(@"Prepare Media Identity") :
        storeState == 2 ? VML(@"Media adapter: loaded; sign-in unverified") :
        storeState == 1 ? VML(@"Media identity ready; native adapter not loaded") :
        VML(@"Identity Preparation Required");
    self.identityStatusItem.title = self.identityPreparing || self.identityStarting
        ? VML(@"Preparing independent identity…")
        : [self.identityStatus[@"ready"] boolValue]
            ? VML(@"Independent identity: ready") : VML(@"Identity Preparation Required");
    self.bridgeStatusItem.title = self.bridgeLoaded
        ? VML(@"Guest bridge: loaded; sign-in unverified")
        : VML(@"Guest bridge: waiting for akd to load");
    if (![self preferenceForKey:VMSEPBridgeKey defaultValue:NO])
        self.bridgeStatusItem.title = VML(@"Disabled");
}

- (void)menuWillOpen:(NSMenu *)menu
{
    (void)menu;
    [self applyHostConfiguration];
    // The host applies the running-kernel policy asynchronously during boot.
    // Refresh both the effective environment and the visible checkmark when
    // the user opens the menu instead of freezing startup-time state.
    [self applyOpenGL];
    [self startIndependentIdentity];
    [self updateMenu];
    [self refreshIdentityStatus];
}

- (void)showOpenGLUnavailable
{
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = VML(@"OpenGL Acceleration Is Off");
    alert.informativeText = [self guestSupportsOpenGL]
        ? VML(@"To enable OpenGL acceleration, shut down this Virtual Mac, then in its options, enable OpenGL Acceleration.")
        : VML(@"OpenGL Acceleration requires macOS Sonoma or later.");
    [alert addButtonWithTitle:VML(@"OK")];
    [alert runModal];
}

- (void)toggleOpenGL:(NSMenuItem *)sender
{
    (void)sender;
    if (![self openGLAvailable]) {
        [self showOpenGLUnavailable];
        [self updateMenu];
        return;
    }
    BOOL enabled = ![self preferenceForKey:VMOpenGLKey defaultValue:YES];
    [self.preferences setBool:enabled forKey:VMOpenGLKey];
    [self applyOpenGL];
    [self startIndependentIdentity];
    [self updateMenu];
}

- (void)openGamepadScriptFolder:(NSMenuItem *)sender
{
    (void)sender;
    NSURL *script = [NSURL fileURLWithPath:VMGamepadScriptPath];
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[script]];
}

- (NSString *)productVersion
{
    NSString *version = [self outputForExecutable:@"/usr/bin/sw_vers"
                                      arguments:@[@"-productVersion"]];
    return [version stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
}

- (void)openWebItem:(NSMenuItem *)sender
{
    NSURLComponents *components = [NSURLComponents componentsWithString:
        @"https://nfzerox.github.io/virtual-mac/app/"];
    NSString *virtualMacVersion = [NSBundle.mainBundle
        objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"app" value:sender.representedObject],
        [NSURLQueryItem queryItemWithName:@"vm" value:virtualMacVersion],
        [NSURLQueryItem queryItemWithName:@"os" value:self.productVersion],
    ];
    [NSWorkspace.sharedWorkspace openURL:components.URL];
}

- (void)openSupport:(NSMenuItem *)sender
{
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
        sender.representedObject]];
}

- (NSMenuItem *)itemWithTitle:(NSString *)title action:(SEL)action
             representedObject:(id)object
{
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:title action:action
        keyEquivalent:@""] autorelease];
    item.target = self;
    item.representedObject = object;
    return item;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    (void)notification;
    [self startGuestTools];
}

- (void)startGuestTools
{
    if (![self beginGuestToolsInitialization]) return;
    fprintf(stderr, "[GuestTools] initialization pid=%d\n", getpid());
    [self applyHostConfiguration];
    [self applyOpenGL];
    [self startIndependentIdentity];
    [self rebuildDockIconCacheIfNeeded];
    self.statusItem = [NSStatusBar.systemStatusBar
        statusItemWithLength:NSSquareStatusItemLength];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:VML(@"Virtual Mac Guest Tools")]
        autorelease];
    menu.autoenablesItems = NO;
    menu.delegate = self;
    self.statusMenuItem = [[[NSMenuItem alloc]
        initWithTitle:VML(@"Virtual Mac")
        action:nil keyEquivalent:@""] autorelease];
    self.statusMenuItem.enabled = NO;
    [menu addItem:self.statusMenuItem];
    BOOL supportsOpenGL = [self guestSupportsOpenGL];
    self.openGLMenuItem = [self itemWithTitle:supportsOpenGL
        ? VML(@"OpenGL Acceleration")
        : VML(@"OpenGL Acceleration requires macOS Sonoma or later.")
        action:@selector(toggleOpenGL:) representedObject:nil];
    [menu addItem:self.openGLMenuItem];
    self.gamepadScriptMenuItem = [self itemWithTitle:
        VML(@"Open Gamepad Script Folder")
        action:@selector(openGamepadScriptFolder:) representedObject:nil];
    [menu addItem:self.gamepadScriptMenuItem];
    [menu addItem:NSMenuItem.separatorItem];
    self.identityMenuItem = [self itemWithTitle:VML(@"Apple Services Identity")
        action:@selector(showAppleServices:) representedObject:nil];
    [menu addItem:self.identityMenuItem];
    self.identityStatusItem = [self itemWithTitle:VML(@"Identity Preparation Required")
        action:nil representedObject:nil];
    self.bridgeStatusItem = [self itemWithTitle:VML(@"Guest bridge: waiting for akd to load")
        action:nil representedObject:nil];
    self.identityStatusItem.enabled = NO; self.bridgeStatusItem.enabled = NO;
    [menu addItem:self.identityStatusItem]; [menu addItem:self.bridgeStatusItem];
    self.storeMenuItem = [self itemWithTitle:VML(@"Prepare Media Identity")
        action:@selector(showMediaIdentity:) representedObject:nil];
    self.storeStatusItem = [self itemWithTitle:VML(@"Identity Preparation Required")
        action:nil representedObject:nil];
    self.storeStatusItem.enabled = NO;
    [menu addItem:self.storeMenuItem]; [menu addItem:self.storeStatusItem];
    self.storeSignInMenuItem = [self itemWithTitle:VML(@"Sign In to Apple Media Services…")
        action:@selector(signInAppStore:) representedObject:nil];
    [menu addItem:self.storeSignInMenuItem];
    self.diagnosticMenuItem = [self itemWithTitle:VML(@"Create Apple Services Diagnostic Report")
        action:@selector(createAppleServicesDiagnosticReport:) representedObject:nil];
    [menu addItem:self.diagnosticMenuItem];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[self itemWithTitle:VML(@"Download Xcode")
        action:@selector(openWebItem:) representedObject:@"xcode"]];
    if (supportsOpenGL) {
        [menu addItem:[self itemWithTitle:VML(@"Download Final Cut Pro Trial")
            action:@selector(openWebItem:)
            representedObject:@"final-cut-pro-trial"]];
    }
    [menu addItem:[self itemWithTitle:VML(@"Download Logic Pro Trial")
        action:@selector(openWebItem:) representedObject:@"logic-pro-trial"]];
    [menu addItem:[self itemWithTitle:VML(@"Download Pixelmator Pro Trial")
        action:@selector(openWebItem:)
        representedObject:@"pixelmator-pro-trial"]];
    if ([self preferenceForKey:VMPencilSupportKey defaultValue:NO]) {
        [menu addItem:[self itemWithTitle:VML(@"Download Apple Pencil Support")
            action:@selector(openWebItem:) representedObject:@"pencil"]];
    }
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[self itemWithTitle:VML(@"Get Help")
        action:@selector(openSupport:) representedObject:
        @"https://nfzerox.github.io/virtual-mac/help/"]];
    [menu addItem:[self itemWithTitle:VML(@"Report Issue")
        action:@selector(openSupport:) representedObject:
        @"https://nfzerox.github.io/virtual-mac/issues/"]];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[self itemWithTitle:VML(@"Restart Virtual Mac Guest Tools")
        action:@selector(restartGuestTools:) representedObject:nil]];
    self.statusItem.menu = menu;
    [self updateMenu];
    [self refreshIdentityStatus];
    self.identityStatusTimer = [NSTimer scheduledTimerWithTimeInterval:15.0
        target:self selector:@selector(identityStatusTick:) userInfo:nil repeats:YES];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
    (void)notification;
    [self.identityStatusTimer invalidate];
    self.identityStatusTimer = nil;
    [self stopIdentityTask:self.identityServer];
    self.identityServer = nil;
}

- (void)restartGuestTools:(NSMenuItem *)sender
{
    (void)sender;
    fprintf(stderr, "[GuestTools] restart requested by user\n");
    [self.identityStatusTimer invalidate];
    self.identityStatusTimer = nil;
    [self stopIdentityTask:self.identityServer];
    self.identityServer = nil;
    self.identityPort = nil;
    self.identityToken = nil;
    NSString *target = [NSString stringWithFormat:@"gui/%u/com.mac.virtual.guest-tools", getuid()];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    task.launchPath = @"/bin/launchctl";
    task.arguments = @[@"kickstart", @"-k", target];
    @try {
        [task launch];
    } @catch (NSException *exception) {
        fprintf(stderr, "[GuestTools] restart kickstart failed: %s\n", exception.reason.UTF8String ?: "");
    }
}

- (BOOL)beginGuestToolsInitialization
{
    if (self.guestToolsStarted) return NO;
    self.guestToolsStarted = YES;
    return YES;
}

@end


int main(int argc, const char *argv[])
{
    (void)argc; (void)argv;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSApplication *application = NSApplication.sharedApplication;
    VMGuestToolsDelegate *delegate = [VMGuestToolsDelegate new];
    application.delegate = delegate;
    // A command-line LaunchAgent may enter the AppKit event loop without the
    // normal launch notification. Start from that loop as well; the common
    // method is idempotent when AppKit delivers its delegate callback.
    dispatch_async(dispatch_get_main_queue(), ^{ [delegate startGuestTools]; });
    [application run];
    [delegate release];
    [pool drain];
    return 0;
}
