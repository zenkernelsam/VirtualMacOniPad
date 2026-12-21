// Execute the real Guest Tools methods with a temporary plist and memory-only
// preferences. Environment changes, provider startup and AppKit UI are stubbed.
#import <AppKit/AppKit.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/sysctl.h>
#include <libproc.h>
#include <signal.h>

static struct kinfo_proc fixtureAkd;
static BOOL fixtureIsVM = YES;
static BOOL fixtureWrongPath;
static const char *fixtureNativePath;
static NSUInteger fixtureProcessReads;
static BOOL fixtureTermExits;
static BOOL fixturePidReused;
static NSUInteger fixtureTermCount, fixtureKillCount;
static int fixtureSysctlName(const char *name, void *oldp, size_t *size, void *newp, size_t newsize) {
    (void)name;(void)size;(void)newp;(void)newsize;
    *(int *)oldp=fixtureIsVM?1:0;return 0;
}
static int fixtureSysctl(int *mib, unsigned count, void *oldp,size_t *size,void *newp,size_t newsize) {
    (void)count;(void)newp;(void)newsize;
    fixtureProcessReads++;
    if(mib[0]!=CTL_KERN||mib[1]!=KERN_PROC)return -1;
    if(!oldp){*size=sizeof(fixtureAkd);return 0;}
    if(mib[2]==KERN_PROC_PID&&mib[3]!=fixtureAkd.kp_proc.p_pid)return -1;
    memcpy(oldp,&fixtureAkd,sizeof(fixtureAkd));*size=sizeof(fixtureAkd);return 0;
}
static int fixturePidPath(int pid,void *output,uint32_t size) {
    (void)pid;
    return snprintf(output,size,"%s",fixtureNativePath ? fixtureNativePath : fixtureWrongPath?
        "/System/Library/PrivateFrameworks/AuthKit.framework/akd":
        "/System/Library/PrivateFrameworks/AuthKit.framework/Versions/A/Support/akd");
}
static int fixtureSignal(pid_t pid,int signal) {
    if(pid!=fixtureAkd.kp_proc.p_pid)return -1;
    if(signal==SIGTERM){fixtureTermCount++;if(fixtureTermExits)fixtureAkd.kp_proc.p_pid=-1;
        if(fixturePidReused)fixtureAkd.kp_proc.p_starttime.tv_usec++;}
    if(signal==SIGKILL){fixtureKillCount++;fixtureAkd.kp_proc.p_pid=-1;}
    return 0;
}

static NSString *fixtureConfiguration;
static struct ifaddrs fixtureInterface;
static struct sockaddr_in fixtureAddress, fixtureMask;
static int fixtureGetIfaddrs(struct ifaddrs **interfaces) {
    *interfaces = &fixtureInterface;
    return 0;
}
static void fixtureFreeIfaddrs(struct ifaddrs *interfaces) { (void)interfaces; }
@interface NSDictionary (VMFixtureRead)
+ (instancetype)VMFixture_dictionaryWithContentsOfFile:(NSString *)path;
@end

#define getifaddrs fixtureGetIfaddrs
#define freeifaddrs fixtureFreeIfaddrs
#define dictionaryWithContentsOfFile VMFixture_dictionaryWithContentsOfFile
#define main unusedProductionGuestToolsMain
#define sysctl fixtureSysctl
#define sysctlbyname fixtureSysctlName
#define proc_pidpath fixturePidPath
#define kill fixtureSignal
#include "../../vz/guest/VirtualMacGuestToolsApp.m"
#undef main
#undef sysctl
#undef sysctlbyname
#undef proc_pidpath
#undef kill
#undef dictionaryWithContentsOfFile
#undef freeifaddrs
#undef getifaddrs

@implementation NSDictionary (VMFixtureRead)
+ (instancetype)VMFixture_dictionaryWithContentsOfFile:(NSString *)path {
    (void)path;
    return [NSDictionary dictionaryWithContentsOfFile:fixtureConfiguration];
}
@end

@interface VMFixturePreferences : NSObject
@property(nonatomic, retain) NSMutableDictionary *values;
- (id)objectForKey:(NSString *)key;
- (NSString *)stringForKey:(NSString *)key;
- (BOOL)boolForKey:(NSString *)key;
- (void)setObject:(id)value forKey:(NSString *)key;
- (void)setBool:(BOOL)value forKey:(NSString *)key;
- (BOOL)synchronize;
@end
@implementation VMFixturePreferences
- (id)init { if ((self = [super init])) self.values = [NSMutableDictionary dictionary]; return self; }
- (id)objectForKey:(NSString *)key { return self.values[key]; }
- (NSString *)stringForKey:(NSString *)key { return self.values[key]; }
- (BOOL)boolForKey:(NSString *)key { return [self.values[key] boolValue]; }
- (void)setObject:(id)value forKey:(NSString *)key { self.values[key] = value; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { self.values[key] = @(value); }
- (BOOL)synchronize { return YES; }
- (void)dealloc { [_values release]; [super dealloc]; }
@end

@interface VMFixtureDelegate : VMGuestToolsDelegate
@property(nonatomic, retain) VMFixturePreferences *fixturePreferences;
@property(nonatomic) NSUInteger environmentCalls;
@property(nonatomic) NSUInteger providerCalls;
@property(nonatomic) NSUInteger menuCalls;
@end
@implementation VMFixtureDelegate
- (NSUserDefaults *)preferences { return (NSUserDefaults *)self.fixturePreferences; }
- (void)applyOpenGL { self.environmentCalls++; }
- (void)startIndependentIdentity { self.providerCalls++; }
- (void)updateMenu { self.menuCalls++; }
- (void)dealloc { [_fixturePreferences release]; [super dealloc]; }
@end

@interface VMWakeFixture : VMGuestToolsDelegate
@property(nonatomic,copy) NSString *command;
@property(nonatomic,retain) NSArray *arguments;
@property(nonatomic,copy) NSString *response;
@property(nonatomic) BOOL replaceProcess;
@end
@implementation VMWakeFixture
- (NSString *)outputForExecutable:(NSString *)path arguments:(NSArray *)arguments {
    self.command=path;self.arguments=arguments;
    if(self.replaceProcess)fixtureAkd.kp_proc.p_starttime.tv_usec++;
    return self.response ?: @"";
}
- (void)dealloc { [_command release];[_arguments release];[_response release];[super dealloc]; }
@end

@interface VMLaunchFixture : VMGuestToolsDelegate
@property(nonatomic) NSUInteger starts;
@end
@implementation VMLaunchFixture
- (void)startGuestTools {
    if ([self beginGuestToolsInitialization]) self.starts++;
}
@end

@interface VMEnvironmentFixture : VMGuestToolsDelegate
@property(nonatomic,retain) NSMutableArray *events;
@end
@implementation VMEnvironmentFixture
- (void)setEnvironmentVariable:(NSString *)name value:(NSString *)value {
    (void)value;[self.events addObject:name];
}
- (void)setSavedApplicationRelaunchSuppressed:(BOOL)suppressed { (void)suppressed; }
- (void)dealloc { [_events release];[super dealloc]; }
@end

#define CHECK(condition) do { if (!(condition)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); return 1; } } while (0)
static BOOL store(id token, id enabled) {
    return [@{@"ReadyToken":token, @"AppleServicesEnabled":enabled,
              @"OpenGLAcceleration":@YES, @"OpenGLAllowed":@YES,
              @"AppleServicesRelayToken":[@"" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0],
              @"AppleServicesRelayHosts":@[@"192.168.64.1", @"192.168.68.66"]}
            writeToFile:fixtureConfiguration atomically:YES];
}
int main(void) { @autoreleasepool {
    char directory[] = "/tmp/virtualmac-guest-policy.XXXXXX";
    CHECK(mkdtemp(directory));
    fixtureConfiguration = [[NSString alloc] initWithFormat:@"%s/HostConfiguration.plist", directory];
    fixtureAddress.sin_len = sizeof(fixtureAddress); fixtureAddress.sin_family = AF_INET;
    fixtureMask.sin_len = sizeof(fixtureMask); fixtureMask.sin_family = AF_INET;
    CHECK(inet_pton(AF_INET, "192.168.68.59", &fixtureAddress.sin_addr) == 1);
    CHECK(inet_pton(AF_INET, "255.255.252.0", &fixtureMask.sin_addr) == 1);
    fixtureInterface.ifa_name = "en0"; fixtureInterface.ifa_flags = IFF_UP;
    fixtureInterface.ifa_addr = (void *)&fixtureAddress;
    fixtureInterface.ifa_netmask = (void *)&fixtureMask;

    VMFixturePreferences *preferences = [VMFixturePreferences new];
    VMFixtureDelegate *delegate = [VMFixtureDelegate new];
    // Production menuWillOpen only discards its parameter; an opaque fixture
    // avoids constructing any actual AppKit menu or opening a UI session.
    NSObject *fixtureMenu = [NSObject new];
    VMLaunchFixture *launch=[VMLaunchFixture new];
    NSNotification *launched=[NSNotification notificationWithName:NSApplicationDidFinishLaunchingNotification object:nil];
    // The fallback starts without AppKit delivery; a later real callback is
    // routed through the same production state gate and cannot initialize twice.
    [launch startGuestTools];
    [launch applicationDidFinishLaunching:launched];
    CHECK(launch.starts==1&&launch.guestToolsStarted);
    [launch release];
    launch=[VMLaunchFixture new];
    [launch applicationDidFinishLaunching:launched];
    [launch startGuestTools];
    CHECK(launch.starts==1&&launch.guestToolsStarted);
    [launch release];
    delegate.fixturePreferences = preferences;
    CHECK(store(@"boot-A", @YES));
    [delegate applyHostConfiguration];
    CHECK([preferences boolForKey:VMSEPBridgeKey]);
    CHECK([[preferences stringForKey:VMReadyTokenKey] isEqual:@"boot-A"]);
    CHECK([delegate.hostRelayAddress isEqual:@"192.168.68.66"]);

    // User disables adapters. Opening the real menu path must not undo it.
    [preferences setBool:NO forKey:VMSEPBridgeKey];
    [delegate menuWillOpen:(NSMenu *)fixtureMenu];
    CHECK(![preferences boolForKey:VMSEPBridgeKey]);
    CHECK(delegate.environmentCalls == 1 && delegate.providerCalls == 1 && delegate.menuCalls == 1);
    // A repair relaunch with the same persisted token must also preserve it.
    VMFixtureDelegate *relaunched = [VMFixtureDelegate new];
    relaunched.fixturePreferences = preferences;
    [relaunched applyHostConfiguration];
    CHECK(![preferences boolForKey:VMSEPBridgeKey]);
    CHECK([relaunched.readyToken isEqual:@"boot-A"]);

    CHECK(store(@"boot-B", @YES));
    [delegate applyHostConfiguration];
    CHECK([preferences boolForKey:VMSEPBridgeKey]);
    CHECK([[preferences stringForKey:VMReadyTokenKey] isEqual:@"boot-B"]);
    CHECK(store(@"boot-C", @NO));
    [delegate applyHostConfiguration];
    CHECK(![preferences boolForKey:VMSEPBridgeKey]);
    [preferences setBool:YES forKey:VMSEPBridgeKey];
    [delegate menuWillOpen:(NSMenu *)fixtureMenu];
    CHECK([preferences boolForKey:VMSEPBridgeKey]);

    // Missing/incorrect ReadyToken and non-NSNumber policy never overwrite a
    // user's current preference. No standard defaults domain is opened here.
    [preferences setBool:NO forKey:VMSEPBridgeKey];
    CHECK(store(@"", @YES));
    [delegate applyHostConfiguration];
    CHECK(![preferences boolForKey:VMSEPBridgeKey]);
    CHECK([[preferences stringForKey:VMReadyTokenKey] isEqual:@"boot-C"]);
    CHECK(store(@[], @YES));
    [delegate applyHostConfiguration];
    CHECK(![preferences boolForKey:VMSEPBridgeKey]);
    CHECK(store(@"boot-D", @"1"));
    [delegate applyHostConfiguration];
    CHECK(![preferences boolForKey:VMSEPBridgeKey]);
    CHECK([[preferences stringForKey:VMReadyTokenKey] isEqual:@"boot-D"]);
    strcpy(fixtureAkd.kp_proc.p_comm,"akd");fixtureAkd.kp_proc.p_pid=999999;
    fixtureAkd.kp_eproc.e_ucred.cr_uid=getuid();fixtureAkd.kp_proc.p_starttime.tv_sec=1;
    VMGuestAkdSnapshot original=VMCurrentGuestAkd();CHECK(original.pid==999999);
    fixtureIsVM=NO;CHECK(VMCurrentGuestAkd().pid==-1);fixtureIsVM=YES;
    VMWakeFixture *wake=[VMWakeFixture new];
    CHECK([wake wakeGuestAkd]);
    CHECK([wake.command isEqual:@"/bin/launchctl"]);
    CHECK(([wake.arguments isEqual:@[@"kickstart",[NSString stringWithFormat:@"gui/%u/com.apple.akd",getuid()]]]));
    CHECK(![wake.arguments containsObject:@"-k"]);
    wake.command=nil;fixtureIsVM=NO;
    CHECK(![wake wakeGuestAkd]&&!wake.command);fixtureIsVM=YES;
    [wake release];
    fixtureWrongPath=YES;CHECK(VMCurrentGuestAkd().pid==-1);fixtureWrongPath=NO;
    fixtureAkd.kp_eproc.e_ucred.cr_uid=getuid()+1;CHECK(VMCurrentGuestAkd().pid==-1);
    fixtureAkd.kp_eproc.e_ucred.cr_uid=getuid();
    fixtureTermExits=YES;CHECK(VMRefreshGuestAkdSnapshot(original));
    CHECK(fixtureTermCount==1&&fixtureKillCount==0);
    fixtureAkd.kp_proc.p_pid=999999;fixtureTermExits=NO;fixturePidReused=YES;
    CHECK(VMRefreshGuestAkdSnapshot(original));CHECK(fixtureTermCount==2&&fixtureKillCount==0);
    fixtureAkd.kp_proc.p_starttime.tv_usec=0;fixturePidReused=NO;
    CHECK(VMRefreshGuestAkdSnapshot(original));CHECK(fixtureTermCount==3&&fixtureKillCount==1);
    CHECK(VMGuestBridgeMapped(@"Process: akd [999999]\n/Library/VirtualMac/SEPBridgeCompat.dylib",999999));
    CHECK(!VMGuestBridgeMapped(@"Process: akd [999998]\n/Library/VirtualMac/SEPBridgeCompat.dylib",999999));
    CHECK(!VMGuestBridgeMapped(@"VM_SEP_BRIDGE=1",999999));
    strcpy(fixtureAkd.kp_proc.p_comm,"accountsd");fixtureAkd.kp_proc.p_pid=999998;
    fixtureNativePath="/System/Library/Frameworks/Accounts.framework/Versions/A/Support/accountsd";
    VMGuestAkdSnapshot account=VMCurrentGuestAccountsd();CHECK(account.pid==999998);
    CHECK(VMGuestAccountsdUnchanged(account));
    fixtureAkd.kp_proc.p_starttime.tv_usec++;CHECK(!VMGuestAccountsdUnchanged(account));
    fixtureAkd.kp_proc.p_starttime.tv_usec--;
    fixtureNativePath="/var/tmp/accountsd";CHECK(VMCurrentGuestAccountsd().pid<0);
    fixtureNativePath="/System/Library/Frameworks/Accounts.framework/Versions/A/Support/accountsd";
    fixtureAkd.kp_eproc.e_ucred.cr_uid=getuid()+1;CHECK(VMCurrentGuestAccountsd().pid<0);
    fixtureAkd.kp_eproc.e_ucred.cr_uid=getuid();fixtureIsVM=NO;
    CHECK(VMCurrentGuestAccountsd().pid<0);fixtureIsVM=YES;
    NSString *accountMapping=@"Process: accountsd [999998]\nPath: /System/Library/Frameworks/Accounts.framework/Versions/A/Support/accountsd\n__TEXT 1000-2000 [ 4K] r-x/r-x SM=COW /Library/VirtualMac/AMSStoreCompat.dylib\n";
    CHECK(VMGuestStoreAdapterMapped(accountMapping,999998));
    CHECK(!VMGuestStoreAdapterMapped(accountMapping,999999));
    CHECK(!VMGuestStoreAdapterMapped(@"VM_STORE_IDENTITY=1 DYLD_INSERT_LIBRARIES=/Library/VirtualMac/AMSStoreCompat.dylib",999998));
    CHECK(!VMGuestStoreAdapterMapped([@"Process exists but has not fully started\n" stringByAppendingString:accountMapping],999998));
    CHECK(!VMGuestStoreAdapterMapped([accountMapping stringByReplacingOccurrencesOfString:
        @"/System/Library/Frameworks/Accounts.framework/Versions/A/Support/accountsd" withString:@"/var/tmp/accountsd"],999998));
    NSString *backupMapping=[accountMapping stringByReplacingOccurrencesOfString:@"AMSStoreCompat.dylib" withString:@"AMSStoreCompat.dylib.previous"];
    CHECK(!VMGuestStoreAdapterMapped(backupMapping,999998));
    CHECK(!VMGuestStoreAdapterMapped(@"vmmap: failed to read process memory",999998));
    VMWakeFixture *accountProbe=[VMWakeFixture new];accountProbe.response=accountMapping;
    CHECK([accountProbe queryStoreAdapterLoaded]);
    CHECK([accountProbe.command isEqual:@"/usr/bin/vmmap"]);
    accountProbe.replaceProcess=YES;CHECK(![accountProbe queryStoreAdapterLoaded]);
    [accountProbe release];
    CHECK(VMStoreReadinessState(@{},YES)==0);
    CHECK(VMStoreReadinessState(@{@"storeReady":@"1"},YES)==0);
    CHECK(VMStoreReadinessState(@{@"storeReady":@YES},NO)==1);
    CHECK(VMStoreReadinessState(@{@"storeReady":@YES},YES)==2);
    delegate.statusChecking=YES;NSUInteger reads=fixtureProcessReads;
    [delegate refreshIdentityStatus];CHECK(fixtureProcessReads==reads);
    delegate.statusChecking=NO;
    CHECK(!VMStoreIdentityReady(@{}));
    CHECK(!VMStoreIdentityReady(@{@"ready":@YES}));
    CHECK(!VMStoreIdentityReady(@{@"storeReady":@"1"}));
    CHECK(VMStoreIdentityReady(@{@"storeReady":@YES}));
    CHECK(VMStoreAdapterEnabled(YES,YES,@{@"storeReady":@YES},YES,YES));
    CHECK(!VMStoreAdapterEnabled(NO,YES,@{@"storeReady":@YES},YES,YES));
    CHECK(!VMStoreAdapterEnabled(YES,NO,@{@"storeReady":@YES},YES,YES));
    CHECK(!VMStoreAdapterEnabled(YES,YES,@{@"storeReady":@YES},NO,YES));
    CHECK(!VMStoreAdapterEnabled(YES,YES,@{@"storeReady":@YES},YES,NO));
    delegate.storePreparing=YES;
    [delegate showMediaIdentity:nil];
    CHECK(delegate.storePreparing); // busy guard must not open UI or launch tools
    delegate.storePreparing=NO;
    delegate.identityPreparing=YES;
    [delegate showAppleServices:nil];
    CHECK(delegate.identityPreparing); // guarded path never creates UI/tasks
    NSString *large=[@"" stringByPaddingToLength:131072 withString:@"x" startingAtIndex:0];
    NSString *drained=[delegate outputForExecutable:@"/usr/bin/printf" arguments:@[@"%s",large]];
    CHECK([drained isEqual:large]); // exceeds pipe capacity; drain precedes child exit
    VMEnvironmentFixture *environment=[VMEnvironmentFixture new];
    environment.events=[NSMutableArray array];environment.environmentPolicyAvailable=YES;
    // Disable path is exercised with actual applyOpenGL worker implementation.
    environment.environmentSnapshot=@{@"openGL":@NO,@"identity":@NO,@"account":@NO};
    dispatch_semaphore_t applied=dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        [environment applyOpenGL];dispatch_semaphore_signal(applied);
    });
    CHECK(!dispatch_semaphore_wait(applied,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)));
    CHECK([environment.events.firstObject isEqual:@"VM_STORE_IDENTITY"]);
    CHECK([environment.events indexOfObject:@"DYLD_INSERT_LIBRARIES"]<
        [environment.events indexOfObject:@"VM_INDEPENDENT_IDENTITY_TOKEN"]);
    CHECK([environment.events indexOfObject:@"VM_SEP_BRIDGE"]<
        [environment.events indexOfObject:@"VM_INDEPENDENT_IDENTITY_TOKEN"]);
    CHECK([environment.events indexOfObject:@"VM_STORE_IDENTITY"]<
        [environment.events indexOfObject:@"DYLD_INSERT_LIBRARIES"]);
    [environment release];
    puts("PASS real Guest Tools boot-token initialization, same-boot menu/relaunch preservation, new-token policy and type guards; temporary plist and memory-only preferences.");
    [relaunched release]; [delegate release]; [preferences release]; [fixtureMenu release];
    [fixtureConfiguration release];
    return 0;
} }
