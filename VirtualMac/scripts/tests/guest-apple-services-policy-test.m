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

@interface VMDiagnosticFixture : VMGuestToolsDelegate
@property(nonatomic) BOOL invalidIdentity;
@property(nonatomic,copy) NSString *reportDirectory;
@property(nonatomic) NSUInteger commandCount;
@property(nonatomic,copy) NSString *storeLogPath;
@property(nonatomic,copy) NSString *appStoreAgentLogPath;
@end
@implementation VMDiagnosticFixture
- (NSDictionary *)diagnosticCommand:(NSString *)path arguments:(NSArray *)arguments {
    (void)arguments;
    self.commandCount++;
    id output;
    if ([path hasSuffix:@"independent-identity-provider"])
        output=self.invalidIdentity ? @{@"ready":@"1",@"bound":@"secret-user",@"storeReady":@"1"} :
            @{@"ready":@YES,@"bound":@YES,@"storeReady":@YES,@"username":@"PRIVATE-SENTINEL",
                @"DSID":@"PRIVATE-SENTINEL",@"rawHeaders":@"PRIVATE-SENTINEL"};
    else if ([path hasSuffix:@"otctl"])
        output=@{@"state":@"Ready",@"activeAccount":@"PRIVATE-SENTINEL",@"contextDump":@{@"self":@"PRIVATE-SENTINEL"}};
    else if ([path hasSuffix:@"ckksctl"])
        output=@{@"status":@{@"PRIVATE-SENTINEL":@{@"keystate":@"ready",@"keys":@"PRIVATE-SENTINEL"},
            @"second":@{@"keystate":@"waitfortrust"},@"global":@{@"account":@"PRIVATE-SENTINEL"}}};
    else return @{@"started":@YES,@"timedOut":@NO,@"exitCode":@0,@"data":[@"PRIVATE-SENTINEL" dataUsingEncoding:NSUTF8StringEncoding]};
    return @{@"started":@YES,@"timedOut":@NO,@"exitCode":@0,
        @"data":[NSJSONSerialization dataWithJSONObject:output options:0 error:NULL]};
}
- (NSDictionary *)diagnosticProcess:(BOOL)accountsd {
    (void)accountsd;return @{@"observed":@NO,@"adapterMapped":NSNull.null};
}
- (NSDictionary *)diagnosticRecentEvents { return @{@"available":@NO}; }
- (NSDictionary *)diagnosticStoreProxy { return @{@"observed":@NO,@"adapterMapped":NSNull.null}; }
- (NSDictionary *)diagnosticAppStoreAgent { return @{@"observed":@NO,@"adapterMapped":NSNull.null}; }
- (NSString *)storeProxyDiagnosticLogPath { return self.storeLogPath; }
- (NSString *)appStoreAgentDiagnosticLogPath { return self.appStoreAgentLogPath; }
- (NSString *)appleServicesDiagnosticDirectory { return self.reportDirectory; }
- (void)dealloc { [_reportDirectory release];[_storeLogPath release];[_appStoreAgentLogPath release];[super dealloc]; }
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

static NSXPCListenerEndpoint *fixtureStoreSignInEndpoint;
static NSInteger fixtureStoreSignInMode;
static NSUInteger fixtureStoreSignInCalls;
static NSMutableArray *fixtureSeenMediaTypes;
static NSMutableArray *fixtureSeenAuthTypes;
static NSMutableArray *fixtureSeenBundleIDs;

@interface VMFixtureStoreSignInService : NSObject <VMGuestStoreUIDAuthProxy>
@end
@implementation VMFixtureStoreSignInService
- (void)handleAuthenticateRequest:(id)request
                    resultHandler:(void (^)(id result, NSError *error))resultHandler {
    fixtureStoreSignInCalls++;
    id options = ((id (*)(id, SEL))objc_msgSend)(request, sel_registerName("options"));
    NSUInteger authType = ((NSUInteger (*)(id, SEL))objc_msgSend)(options, sel_registerName("authenticationType"));
    BOOL canMakeActive = ((BOOL (*)(id, SEL))objc_msgSend)(options, sel_registerName("canMakeAccountActive"));
    NSString *mediaType = ((id (*)(id, SEL))objc_msgSend)(options, sel_registerName("mediaType"));
    id clientInfo = ((id (*)(id, SEL))objc_msgSend)(options, sel_registerName("clientInfo"));
    NSString *bundleID = clientInfo ? ((id (*)(id, SEL))objc_msgSend)(clientInfo, sel_registerName("bundleIdentifier")) : nil;
    if (mediaType) [fixtureSeenMediaTypes addObject:mediaType];
    if (bundleID) [fixtureSeenBundleIDs addObject:bundleID];
    [fixtureSeenAuthTypes addObject:@(authType)];
    if (!canMakeActive) {
        resultHandler(nil, [NSError errorWithDomain:@"FixtureBadOptions" code:99 userInfo:nil]);
        return;
    }
    if (fixtureStoreSignInMode == 0) {
        Class resultClass = NSClassFromString(@"AMSAuthenticateResult");
        id result = [((id (*)(id, SEL, id))objc_msgSend)([resultClass alloc], sel_registerName("initWithAccount:"), nil) autorelease];
        resultHandler(result, nil);
    } else if (fixtureStoreSignInMode == 4) {
        if ([mediaType hasSuffix:@".itunes"] && fixtureStoreSignInCalls == 2) {
            NSError *u429 = [NSError errorWithDomain:@"AMSErrorDomain" code:301
                userInfo:@{@"AMSStatusCode": @429, NSLocalizedDescriptionKey: @"Invalid Status Code"}];
            NSError *outer = [NSError errorWithDomain:@"AMSErrorDomain" code:100
                userInfo:@{@"NSMultipleUnderlyingErrorsKey": @[u429]}];
            resultHandler(nil, outer);
        } else {
            Class resultClass = NSClassFromString(@"AMSAuthenticateResult");
            id result = [((id (*)(id, SEL, id))objc_msgSend)([resultClass alloc], sel_registerName("initWithAccount:"), nil) autorelease];
            resultHandler(result, nil);
        }
    } else if (fixtureStoreSignInMode == 1) {
        resultHandler(nil, [NSError errorWithDomain:@"AMSErrorDomain" code:6 userInfo:nil]);
    } else if (fixtureStoreSignInMode == 2) {
        if ([mediaType isEqualToString:@"com.apple.AppleMediaServices.accountmediatype.books"]) {
            resultHandler(nil, [NSError errorWithDomain:@"FixtureBooksFail" code:307 userInfo:nil]);
        } else {
            Class resultClass = NSClassFromString(@"AMSAuthenticateResult");
            id result = [((id (*)(id, SEL, id))objc_msgSend)([resultClass alloc], sel_registerName("initWithAccount:"), nil) autorelease];
            resultHandler(result, nil);
        }
    } else {
        [[NSXPCConnection currentConnection] invalidate];
    }
}
@end

@interface VMFixtureStoreSignInDelegate : NSObject <NSXPCListenerDelegate>
@property(nonatomic, retain) VMFixtureStoreSignInService *service;
@property(nonatomic, retain) NSXPCInterface *exportedInterface;
@end
@implementation VMFixtureStoreSignInDelegate
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
    (void)listener;
    connection.exportedInterface = self.exportedInterface;
    connection.exportedObject = self.service;
    [connection resume];
    return YES;
}
- (void)dealloc { [_service release]; [_exportedInterface release]; [super dealloc]; }
@end

static NSXPCConnection *VMFixtureStoreSignInConnection(void) {
    return [[NSXPCConnection alloc] initWithListenerEndpoint:fixtureStoreSignInEndpoint];
}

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
    strcpy(fixtureAkd.kp_proc.p_comm,"storeuid");fixtureAkd.kp_proc.p_pid=999997;
    fixtureNativePath="/System/Library/PrivateFrameworks/CommerceKit.framework/Versions/A/Resources/storeuid.app/Contents/MacOS/storeuid";
    VMGuestAkdSnapshot proxy=VMCurrentGuestStoreProxy();CHECK(proxy.pid==999997);
    CHECK(VMGuestStoreProxyUnchanged(proxy));
    fixtureAkd.kp_proc.p_starttime.tv_usec++;CHECK(!VMGuestStoreProxyUnchanged(proxy));
    fixtureAkd.kp_proc.p_starttime.tv_usec--;
    fixtureNativePath="/tmp/storeuid";CHECK(VMCurrentGuestStoreProxy().pid<0);
    fixtureNativePath="/System/Library/PrivateFrameworks/CommerceKit.framework/Versions/A/Resources/storeuid.app/Contents/MacOS/storeuid";
    NSString *proxyMapping=@"Process: storeuid [999997]\nPath: /System/Library/PrivateFrameworks/CommerceKit.framework/Versions/A/Resources/storeuid.app/Contents/MacOS/storeuid\n__TEXT 1000-2000 [ 4K] r-x/r-x SM=COW /Library/VirtualMac/AMSStoreCompat.dylib\n";
    CHECK(VMGuestStoreProxyMapped(proxyMapping,999997));
    CHECK(!VMGuestStoreProxyMapped(proxyMapping,999998));
    CHECK(!VMGuestStoreProxyMapped([proxyMapping stringByReplacingOccurrencesOfString:@"AMSStoreCompat.dylib" withString:@"AMSStoreCompat.dylib.previous"],999997));
    CHECK(!VMGuestStoreProxyMapped(@"DYLD_INSERT_LIBRARIES=/Library/VirtualMac/AMSStoreCompat.dylib",999997));
    CHECK(!VMGuestStoreProxyMapped([@"has not fully started\n" stringByAppendingString:proxyMapping],999997));
    strcpy(fixtureAkd.kp_proc.p_comm,"appstoreagent");fixtureAkd.kp_proc.p_pid=999995;
    fixtureNativePath="/System/Library/PrivateFrameworks/AppStoreDaemon.framework/Support/appstoreagent";
    VMGuestAkdSnapshot agent=VMCurrentGuestAppStoreAgent();CHECK(agent.pid==999995);
    CHECK(VMGuestAppStoreAgentUnchanged(agent));
    fixtureAkd.kp_proc.p_starttime.tv_usec++;CHECK(!VMGuestAppStoreAgentUnchanged(agent));
    fixtureAkd.kp_proc.p_starttime.tv_usec--;
    fixtureNativePath="/tmp/appstoreagent";CHECK(VMCurrentGuestAppStoreAgent().pid<0);
    fixtureNativePath="/System/Library/PrivateFrameworks/AppStoreDaemon.framework/Support/appstoreagent";
    fixtureAkd.kp_eproc.e_ucred.cr_uid=getuid()+1;CHECK(VMCurrentGuestAppStoreAgent().pid<0);
    fixtureAkd.kp_eproc.e_ucred.cr_uid=getuid();fixtureIsVM=NO;
    CHECK(VMCurrentGuestAppStoreAgent().pid<0);fixtureIsVM=YES;
    NSString *agentMapping=@"Process: appstoreagent [999995]\nPath: /System/Library/PrivateFrameworks/AppStoreDaemon.framework/Support/appstoreagent\n__TEXT 1000-2000 [ 4K] r-x/r-x SM=COW /Library/VirtualMac/AMSStoreCompat.dylib\n";
    CHECK(VMGuestAppStoreAgentMapped(agentMapping,999995));
    CHECK(!VMGuestAppStoreAgentMapped(agentMapping,999996));
    CHECK(!VMGuestAppStoreAgentMapped([agentMapping stringByReplacingOccurrencesOfString:@"AMSStoreCompat.dylib" withString:@"AMSStoreCompat.dylib.previous"],999995));
    CHECK(!VMGuestAppStoreAgentMapped(@"DYLD_INSERT_LIBRARIES=/Library/VirtualMac/AMSStoreCompat.dylib",999995));
    CHECK(!VMGuestAppStoreAgentMapped([@"has not fully started\n" stringByAppendingString:agentMapping],999995));
    CHECK(!VMGuestAppStoreAgentMapped([agentMapping stringByReplacingOccurrencesOfString:
        @"/System/Library/PrivateFrameworks/AppStoreDaemon.framework/Support/appstoreagent" withString:@"/tmp/appstoreagent"],999995));
    NSUInteger agentTermsBefore=fixtureTermCount, agentKillsBefore=fixtureKillCount;
    fixtureTermExits=NO;fixturePidReused=NO;
    CHECK(VMRefreshGuestAppStoreAgentSnapshot(agent));
    CHECK(fixtureTermCount==agentTermsBefore+1 && fixtureKillCount==agentKillsBefore);
    fixtureAkd.kp_proc.p_starttime.tv_usec++;
    CHECK(!VMRefreshGuestAppStoreAgentSnapshot(agent));
    CHECK(fixtureTermCount==agentTermsBefore+1 && fixtureKillCount==agentKillsBefore);
    fixtureAkd.kp_proc.p_starttime.tv_usec--;
    strcpy(fixtureAkd.kp_proc.p_comm,"storeuid");fixtureAkd.kp_proc.p_pid=999997;
    fixtureNativePath="/System/Library/PrivateFrameworks/CommerceKit.framework/Versions/A/Resources/storeuid.app/Contents/MacOS/storeuid";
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
    NSDictionary *trust=VMDiagnosticTrustSummary(@{@"state":@"Ready",@"account":@"PRIVATE-SENTINEL"},
        @{@"status":@{@"secret-view":@{@"keystate":@"ready"},@"global":@{}}});
    CHECK([trust[@"ckksReadyCount"] integerValue]==1);
    CHECK([trust[@"octagonState"] isEqual:@"Ready"]);
    CHECK(VMDiagnosticTrustSummary(nil,nil)[@"ckksReadyCount"]==NSNull.null);
    CHECK(VMDiagnosticBoolean(@"true")==NSNull.null);
    // Actual 296 evidence: Foundation uptime was 0.478617 seconds ahead of
    // CLOCK_MONOTONIC, falsely treating the real loaded event as pre-start.
    struct timeval observedStart={.tv_sec=1797940199,.tv_usec=786790};
    double observedWall=1797942738.965969, observedMonotonic=2894.965965;
    CHECK(VMDiagnosticEventTimeMatches(@355.907994,observedStart,observedWall,observedMonotonic));
    CHECK(!VMDiagnosticEventTimeMatches(@355.700000,observedStart,observedWall,observedMonotonic));
    CHECK(!VMDiagnosticEventTimeMatches(@3000.0,observedStart,observedWall,observedMonotonic));
    CHECK(!VMDiagnosticEventTimeMatches(@(NAN),observedStart,observedWall,observedMonotonic));
    CHECK(!VMDiagnosticEventTimeMatches(@"355.907994",observedStart,observedWall,observedMonotonic));
    CHECK(!VMDiagnosticEventTimeMatches(@355.907994,observedStart,observedWall,NAN));
    VMDiagnosticFixture *diagnostic=[VMDiagnosticFixture new];
    diagnostic.reportDirectory=[@(directory) stringByAppendingPathComponent:@"reports"];
    diagnostic.storeLogPath=[@(directory) stringByAppendingPathComponent:@"store-client.log"];
    diagnostic.appStoreAgentLogPath=[@(directory) stringByAppendingPathComponent:@"appstoreagent-events.log"];
    double mono=VMDiagnosticMonotonic(),wall=NSDate.date.timeIntervalSince1970;
    fixtureAkd.kp_proc.p_starttime.tv_sec=(time_t)(wall-10);fixtureAkd.kp_proc.p_starttime.tv_usec=0;
    proxy=VMCurrentGuestStoreProxy();
    NSMutableString *clientEvents=[NSMutableString string];
    for(NSDictionary *event in @[
        @{@"event":@"installed",@"role":@"storeuid-client",@"pid":@999997,@"time":@(mono-1),@"headers":@"PRIVATE-SENTINEL"},
        @{@"event":@"forwarded",@"role":@"storeuid-client",@"pid":@999997,@"time":@(mono-1),@"password":@"PRIVATE-SENTINEL"},
        @{@"event":@"forwarded",@"role":@"storeuid-client",@"pid":@999996,@"time":@(mono-1)},
        @{@"event":@"installed",@"role":@"storeuid-client",@"pid":@999997,@"time":@(mono-20)},
        @{@"event":@"forwarded",@"role":@"storeuid-client",@"pid":@999997,@"time":@(mono+100)},
        @{@"event":@"error",@"role":@"accountsd",@"pid":@999997,@"time":@(mono-1)}]) {
        NSData *json=[NSJSONSerialization dataWithJSONObject:event options:0 error:NULL];
        [clientEvents appendFormat:@"VMSTORECLIENT %@\n",[[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] autorelease]];
    }
    NSDictionary *proxyEvents=VMDiagnosticStoreProxyEvents([clientEvents dataUsingEncoding:NSUTF8StringEncoding],proxy,wall,mono,NO);
    CHECK([proxyEvents[@"clientAdapterInstalled"] boolValue]);
    CHECK([proxyEvents[@"headersForwardedCount"] unsignedIntegerValue]==1);
    CHECK([proxyEvents[@"currentPidRecords"] unsignedIntegerValue]==2);
    CHECK([proxyEvents[@"otherPidOrTimeRecords"] unsignedIntegerValue]==3);
    NSData *eventSummary=[NSJSONSerialization dataWithJSONObject:proxyEvents options:0 error:NULL];
    CHECK([[[[NSString alloc] initWithData:eventSummary encoding:NSUTF8StringEncoding] autorelease] rangeOfString:@"PRIVATE-SENTINEL"].location==NSNotFound);
    CHECK([clientEvents writeToFile:diagnostic.storeLogPath atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    CHECK(!chmod(diagnostic.storeLogPath.fileSystemRepresentation,0600));
    CHECK([[diagnostic diagnosticStoreProxyEvents:proxy][@"clientAdapterInstalled"] boolValue]);
    CHECK(!chmod(diagnostic.storeLogPath.fileSystemRepresentation,0644));
    CHECK([diagnostic diagnosticStoreProxyEvents:proxy][@"clientAdapterInstalled"]==NSNull.null);
    CHECK(VMDiagnosticStoreProxyEvents([NSData data],proxy,wall,mono,NO)[@"clientAdapterInstalled"]==NSNull.null);
    VMGuestAkdSnapshot missingProxy={.pid=-1};
    CHECK(VMDiagnosticStoreProxyEvents([clientEvents dataUsingEncoding:NSUTF8StringEncoding],missingProxy,wall,mono,NO)[@"headersForwardedCount"]==NSNull.null);
    strcpy(fixtureAkd.kp_proc.p_comm,"appstoreagent");fixtureAkd.kp_proc.p_pid=999995;
    fixtureNativePath="/System/Library/PrivateFrameworks/AppStoreDaemon.framework/Support/appstoreagent";
    fixtureAkd.kp_proc.p_starttime.tv_sec=(time_t)(wall-10);fixtureAkd.kp_proc.p_starttime.tv_usec=0;
    agent=VMCurrentGuestAppStoreAgent();
    NSMutableString *agentEvents=[NSMutableString string];
    for(NSArray *entry in @[
        @[@"VMAPPSTOREAGENT ",@{@"event":@"installed",@"role":@"appstoreagent-redirect",@"pid":@999995,@"time":@(mono-1),@"headers":@"PRIVATE-SENTINEL"}],
        @[@"VMAPPSTOREAGENT ",@{@"event":@"redirect-begin",@"role":@"appstoreagent-redirect",@"pid":@999995,@"time":@(mono-1)}],
        @[@"VMAPPSTOREAGENT ",@{@"event":@"redirect-ok",@"role":@"appstoreagent-redirect",@"pid":@999995,@"time":@(mono-1),@"password":@"PRIVATE-SENTINEL"}],
        @[@"VMAPPSTOREAGENT ",@{@"event":@"redirect-error",@"role":@"appstoreagent-redirect",@"pid":@999994,@"time":@(mono-1)}],
        @[@"VMAPPSTOREAGENT ",@{@"event":@"redirect-ok",@"role":@"appstoreagent-redirect",@"pid":@999995,@"time":@(mono-20)}],
        @[@"VMSTORECLIENT ",@{@"event":@"installed",@"role":@"appstoreagent-client",@"pid":@999995,@"time":@(mono-1)}],
        @[@"VMSTORECLIENT ",@{@"event":@"forwarded",@"role":@"appstoreagent-client",@"pid":@999995,@"time":@(mono-1)}],
        @[@"VMSTORECLIENT ",@{@"event":@"forwarded",@"role":@"storeuid-client",@"pid":@999995,@"time":@(mono-1)}]]) {
        NSData *json=[NSJSONSerialization dataWithJSONObject:entry[1] options:0 error:NULL];
        [agentEvents appendFormat:@"%@%@\n",entry[0],[[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] autorelease]];
    }
    NSDictionary *agentParsed=VMDiagnosticAppStoreAgentEvents([agentEvents dataUsingEncoding:NSUTF8StringEncoding],agent,wall,mono,NO);
    CHECK([agentParsed[@"redirectAdapterInstalled"] boolValue]);
    CHECK([agentParsed[@"redirectBeginCount"] unsignedIntegerValue]==1);
    CHECK([agentParsed[@"redirectOkCount"] unsignedIntegerValue]==1);
    CHECK([agentParsed[@"redirectErrorCount"] unsignedIntegerValue]==0);
    CHECK([agentParsed[@"clientAdapterInstalled"] boolValue]);
    CHECK([agentParsed[@"headersForwardedCount"] unsignedIntegerValue]==1);
    CHECK([agentParsed[@"currentPidRecords"] unsignedIntegerValue]==5);
    CHECK([agentParsed[@"otherPidOrTimeRecords"] unsignedIntegerValue]==2);
    CHECK([agentParsed[@"unparsedRecords"] unsignedIntegerValue]==1);
    NSData *agentSummary=[NSJSONSerialization dataWithJSONObject:agentParsed options:0 error:NULL];
    CHECK([[[[NSString alloc] initWithData:agentSummary encoding:NSUTF8StringEncoding] autorelease] rangeOfString:@"PRIVATE-SENTINEL"].location==NSNotFound);
    CHECK([agentEvents writeToFile:diagnostic.appStoreAgentLogPath atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    CHECK(!chmod(diagnostic.appStoreAgentLogPath.fileSystemRepresentation,0600));
    NSDictionary *agentDisk=[diagnostic diagnosticAppStoreAgentEvents:agent];
    CHECK([agentDisk[@"redirectAdapterInstalled"] boolValue] && [agentDisk[@"redirectOkCount"] unsignedIntegerValue]==1 && [agentDisk[@"clientAdapterInstalled"] boolValue]);
    CHECK(!chmod(diagnostic.appStoreAgentLogPath.fileSystemRepresentation,0644));
    CHECK([diagnostic diagnosticAppStoreAgentEvents:agent][@"redirectAdapterInstalled"]==NSNull.null);
    CHECK(VMDiagnosticAppStoreAgentEvents([NSData data],agent,wall,mono,NO)[@"redirectAdapterInstalled"]==NSNull.null);
    CHECK(VMDiagnosticAppStoreAgentEvents([agentEvents dataUsingEncoding:NSUTF8StringEncoding],missingProxy,wall,mono,NO)[@"redirectOkCount"]==NSNull.null);
    CHECK(([@{@"AppleServicesEnabled":@YES,@"AppleServicesProfile":@"independent-v1",
        @"AppleServicesRelayToken":@"PRIVATE-SENTINEL",@"AccountID":@"PRIVATE-SENTINEL"}
        writeToFile:fixtureConfiguration atomically:YES]));
    NSDictionary *report=[diagnostic appleServicesDiagnosticReport];
    NSData *reportJSON=[NSJSONSerialization dataWithJSONObject:report options:0 error:NULL];
    NSString *reportText=[[[NSString alloc] initWithData:reportJSON encoding:NSUTF8StringEncoding] autorelease];
    CHECK([reportText rangeOfString:@"PRIVATE-SENTINEL"].location==NSNotFound);
    CHECK(report[@"mediaSignInVerified"]==NSNull.null);
    CHECK([report[@"hostEnabled"] boolValue]);
    CHECK([report[@"profile"] isEqual:@"independent-v1"]);
    CHECK([report[@"environmentPresence"][@"VM_SEP_REMOTE_TOKEN"][@"present"] boolValue]);
    CHECK(!report[@"identity"][@"username"]&&!report[@"identity"][@"DSID"]);
    CHECK([report[@"identity"][@"storeReady"] boolValue]);
    CHECK([report[@"trust"][@"ckksReadyCount"] integerValue]==1);
    CHECK([report[@"appstoreagent"][@"observed"] isEqual:@NO]);
    diagnostic.invalidIdentity=YES;report=[diagnostic appleServicesDiagnosticReport];
    CHECK(report[@"identity"][@"ready"]==NSNull.null);
    CHECK(report[@"identity"][@"bound"]==NSNull.null);
    NSError *reportError=nil;
    NSString *reportPath=[diagnostic writeAppleServicesDiagnosticReport:report error:&reportError];
    CHECK(reportPath&&!reportError);
    struct stat reportStat;CHECK(!lstat(reportPath.fileSystemRepresentation,&reportStat));
    CHECK((reportStat.st_mode&0777)==0600);
    CHECK([NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:reportPath] options:0 error:NULL]);
    VMGuestToolsDelegate *runner=[VMGuestToolsDelegate new];
    NSDictionary *failed=[runner diagnosticCommand:@"/usr/bin/false" arguments:@[]];
    CHECK([failed[@"started"] boolValue]&&[failed[@"exitCode"] intValue]!=0&&!failed[@"data"]);
    CHECK(![runner diagnosticJSON:failed]);
    NSDictionary *malformed=@{@"data":[@"{bad-json" dataUsingEncoding:NSUTF8StringEncoding]};
    CHECK(![runner diagnosticJSON:malformed]);
    runner.diagnosticDeadline=NSProcessInfo.processInfo.systemUptime-1;
    NSDictionary *skipped=[runner diagnosticCommand:@"/usr/bin/false" arguments:@[]];
    CHECK([skipped[@"skipped"] boolValue]&&![skipped[@"started"] boolValue]);
    runner.diagnosticDeadline=0;
    NSTimeInterval reportStart=NSProcessInfo.processInfo.systemUptime;
    NSDictionary *timeout=[runner diagnosticCommand:@"/bin/sleep" arguments:@[@"2"]];
    CHECK([timeout[@"timedOut"] boolValue]&&!timeout[@"data"]);
    CHECK(NSProcessInfo.processInfo.systemUptime-reportStart<1.8);
    NSDictionary *oversize=[runner diagnosticCommand:@"/usr/bin/awk"
        arguments:@[@"BEGIN {for (i=0;i<550000;i++) printf(\"1234\");}"]];
    CHECK([oversize[@"truncated"] boolValue]&&!oversize[@"data"]);
    [runner release];
    CHECK(!chmod(diagnostic.reportDirectory.fileSystemRepresentation,0777));
    CHECK(![diagnostic writeAppleServicesDiagnosticReport:report error:&reportError]);
    diagnostic.diagnosticPreparing=YES;NSUInteger count=diagnostic.commandCount;
    [diagnostic createAppleServicesDiagnosticReport:nil];CHECK(diagnostic.commandCount==count);
    [diagnostic release];
    // GuestTools App Store sign-in XPC tests (real AppleMediaServices classes over anonymous NSXPCListener)
    CHECK(VMGuestStoreErrorIsCancelled([NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]));
    CHECK(VMGuestStoreErrorIsCancelled([NSError errorWithDomain:@"AMSErrorDomain" code:6 userInfo:nil]));
    CHECK(!VMGuestStoreErrorIsCancelled([NSError errorWithDomain:@"AMSErrorDomain" code:307 userInfo:nil]));
    delegate.storeSigningIn=YES;
    [delegate signInAppStore:nil];
    CHECK(delegate.storeSigningIn && fixtureStoreSignInCalls==0);
    delegate.storeSigningIn=NO;
    id builtReq=[delegate buildAppStoreAuthenticateRequest];
    CHECK(builtReq!=nil);
    NSXPCInterface *signInIface=[delegate storeUIDSignInInterface];
    CHECK(signInIface!=nil);
    NSXPCListener *signInListener=[NSXPCListener anonymousListener];
    VMFixtureStoreSignInDelegate *signInDelegate=[VMFixtureStoreSignInDelegate new];
    signInDelegate.service=[[VMFixtureStoreSignInService new] autorelease];
    signInDelegate.exportedInterface=signInIface;
    signInListener.delegate=signInDelegate;
    [signInListener resume];
    fixtureStoreSignInEndpoint=signInListener.endpoint;
    vmGuestStoreSignInConnectionFactory=VMFixtureStoreSignInConnection;
    vmGuestMediaInterDomainDelaySeconds=0.01;
    vmGuestMediaRateLimitRetryDelaySeconds=0.01;
    fixtureSeenMediaTypes=[[NSMutableArray alloc] init];
    fixtureSeenAuthTypes=[[NSMutableArray alloc] init];
    fixtureSeenBundleIDs=[[NSMutableArray alloc] init];
    // Mode 0: all 3 media domains succeed (appstore Always=2, itunes SilentPreferred=0, books SilentPreferred=0)
    fixtureStoreSignInMode=0;
    fixtureStoreSignInCalls=0;
    {
        dispatch_semaphore_t done=dispatch_semaphore_create(0);
        __block NSUInteger activatedCount=0; __block BOOL gotCancelled=NO; __block int callbacks=0;
        [delegate performUnifiedMediaSignInWithCompletion:^(NSArray *activatedDomains, BOOL cancelled, NSError *firstError) {
            (void)firstError; callbacks++; activatedCount=activatedDomains.count; gotCancelled=cancelled; dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)));
        usleep(100000);
        CHECK(callbacks==1 && activatedCount==3 && !gotCancelled && fixtureStoreSignInCalls==3);
        CHECK(([fixtureSeenMediaTypes isEqual:@[
            @"com.apple.AppleMediaServices.accountmediatype.appstore",
            @"com.apple.AppleMediaServices.accountmediatype.itunes",
            @"com.apple.AppleMediaServices.accountmediatype.books"]]));
        CHECK(([fixtureSeenAuthTypes isEqual:@[@2, @0, @0]]));
        CHECK(([fixtureSeenBundleIDs isEqual:@[
            @"com.apple.AppStore",
            @"com.apple.Music",
            @"com.apple.iBooksX"]]));
        dispatch_release(done);
    }
    // Mode 1: user cancels step 0 -> stops immediately (1 call, cancelled=YES)
    [fixtureSeenMediaTypes removeAllObjects]; [fixtureSeenAuthTypes removeAllObjects];
    fixtureStoreSignInMode=1;
    fixtureStoreSignInCalls=0;
    {
        dispatch_semaphore_t done=dispatch_semaphore_create(0);
        __block NSUInteger activatedCount=99; __block BOOL gotCancelled=NO; __block int callbacks=0;
        [delegate performUnifiedMediaSignInWithCompletion:^(NSArray *activatedDomains, BOOL cancelled, NSError *firstError) {
            (void)firstError; callbacks++; activatedCount=activatedDomains.count; gotCancelled=cancelled; dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)));
        usleep(100000);
        CHECK(callbacks==1 && activatedCount==0 && gotCancelled && fixtureStoreSignInCalls==1);
        dispatch_release(done);
    }
    // Mode 2: partial success (appstore + itunes succeed, books fails)
    [fixtureSeenMediaTypes removeAllObjects]; [fixtureSeenAuthTypes removeAllObjects];
    fixtureStoreSignInMode=2;
    fixtureStoreSignInCalls=0;
    {
        dispatch_semaphore_t done=dispatch_semaphore_create(0);
        __block NSUInteger activatedCount=0; __block BOOL gotCancelled=NO; __block BOOL gotErr=NO; __block int callbacks=0;
        [delegate performUnifiedMediaSignInWithCompletion:^(NSArray *activatedDomains, BOOL cancelled, NSError *firstError) {
            callbacks++; activatedCount=activatedDomains.count; gotCancelled=cancelled; gotErr=(firstError!=nil); dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)));
        usleep(100000);
        CHECK(callbacks==1 && activatedCount==2 && !gotCancelled && gotErr && fixtureStoreSignInCalls==3);
        dispatch_release(done);
    }
    // Mode 3: connection invalidated on step 0 -> finishes once with 0 activated
    [fixtureSeenMediaTypes removeAllObjects]; [fixtureSeenAuthTypes removeAllObjects];
    fixtureStoreSignInMode=3;
    fixtureStoreSignInCalls=0;
    {
        dispatch_semaphore_t done=dispatch_semaphore_create(0);
        __block NSUInteger activatedCount=99; __block BOOL gotCancelled=NO; __block int callbacks=0;
        [delegate performUnifiedMediaSignInWithCompletion:^(NSArray *activatedDomains, BOOL cancelled, NSError *firstError) {
            (void)firstError; callbacks++; activatedCount=activatedDomains.count; gotCancelled=cancelled; dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)));
        usleep(100000);
        CHECK(callbacks==1 && activatedCount==0 && !gotCancelled && fixtureStoreSignInCalls==1);
        dispatch_release(done);
    }
    // Mode 4: itunes hits HTTP 429 once -> backs off and retries once -> all 3 succeed
    [fixtureSeenMediaTypes removeAllObjects]; [fixtureSeenAuthTypes removeAllObjects];
    fixtureStoreSignInMode=4;
    fixtureStoreSignInCalls=0;
    {
        dispatch_semaphore_t done=dispatch_semaphore_create(0);
        __block NSUInteger activatedCount=0; __block BOOL gotCancelled=NO; __block BOOL gotErr=NO; __block int callbacks=0;
        [delegate performUnifiedMediaSignInWithCompletion:^(NSArray *activatedDomains, BOOL cancelled, NSError *firstError) {
            callbacks++; activatedCount=activatedDomains.count; gotCancelled=cancelled; gotErr=(firstError!=nil); dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)));
        usleep(100000);
        CHECK(callbacks==1 && activatedCount==3 && !gotCancelled && !gotErr && fixtureStoreSignInCalls==4);
        CHECK(([fixtureSeenMediaTypes isEqual:@[
            @"com.apple.AppleMediaServices.accountmediatype.appstore",
            @"com.apple.AppleMediaServices.accountmediatype.itunes",
            @"com.apple.AppleMediaServices.accountmediatype.itunes",
            @"com.apple.AppleMediaServices.accountmediatype.books"]]));
        dispatch_release(done);
    }
    // Verify generic native media daemon snapshot/refresh (SIGTERM only, never SIGKILL)
    strcpy(fixtureAkd.kp_proc.p_comm,"AMPLibraryAgent");fixtureAkd.kp_proc.p_pid=999993;
    fixtureNativePath=VMGuestAMPLibraryAgentPath.fileSystemRepresentation;
    VMGuestAkdSnapshot amp=VMCurrentGuestNativeProcess("AMPLibraryAgent",VMGuestAMPLibraryAgentPath);
    CHECK(amp.pid==999993 && VMGuestNativeProcessUnchanged(amp,"AMPLibraryAgent",VMGuestAMPLibraryAgentPath));
    NSUInteger ampTerms=fixtureTermCount, ampKills=fixtureKillCount;
    CHECK(VMRefreshGuestNativeProcessSnapshot(amp,"AMPLibraryAgent",VMGuestAMPLibraryAgentPath));
    CHECK(fixtureTermCount==ampTerms+1 && fixtureKillCount==ampKills);
    [fixtureSeenMediaTypes release]; [fixtureSeenAuthTypes release]; [fixtureSeenBundleIDs release];
    vmGuestStoreSignInConnectionFactory=NULL;
    [signInListener invalidate];
    [signInDelegate release];
    puts("PASS real Guest Tools boot-token initialization, same-boot menu/relaunch preservation, new-token policy and type guards; temporary plist and memory-only preferences.");
    [relaunched release]; [delegate release]; [preferences release]; [fixtureMenu release];
    [fixtureConfiguration release];
    return 0;
} }
