// Fake native objects and the actual caller adapter. Only an authenticated
// self-owned loopback provider is contacted; no account database or Apple HTTP.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <unistd.h>
#include <stdio.h>
static NSString *mode;
static id expectedAccount;
static NSUInteger nativeCalls;
static id lastNative;
static BOOL preserved, wrongTaskPreserved;
@interface VMFixtureAccountType : NSObject
@property(nonatomic,strong) NSString *identifier;
@end
@implementation VMFixtureAccountType @end
@interface VMFixtureAccount : NSObject
@property(nonatomic,strong) VMFixtureAccountType *accountType;
@end
@implementation VMFixtureAccount @end
@interface AMSPromise : NSObject
@property(nonatomic,strong) NSCondition *condition;
@property(nonatomic,strong) NSMutableArray *blocks;
@property(nonatomic,strong) id result;
@property(nonatomic,strong) NSError *error;
@property(nonatomic) BOOL done;
@property(nonatomic) BOOL cancelled;
- (BOOL)isCancelled;
- (BOOL)cancel;
- (BOOL)finishWithError:(id)error;
- (BOOL)finishWithPromise:(id)promise;
- (void)addFinishBlock:(void (^)(id,NSError *))block;
- (BOOL)fixtureFinish:(id)result error:(NSError *)error;
- (BOOL)fixtureWait;
@end
@implementation AMSPromise
- (id)init {if((self=[super init])){_condition=[NSCondition new];_blocks=[NSMutableArray array];}return self;}
- (BOOL)isCancelled {return self.cancelled;}
- (BOOL)cancel {self.cancelled=YES;return [self fixtureFinish:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];}
- (BOOL)finishWithError:(id)error {return [self fixtureFinish:nil error:error];}
- (BOOL)fixtureFinish:(id)result error:(NSError *)error {
 [self.condition lock];if(self.done){[self.condition unlock];return NO;}self.result=result;self.error=error;self.done=YES;
 NSArray *ready=[self.blocks copy];[self.blocks removeAllObjects];[self.condition broadcast];[self.condition unlock];
 for(void(^block)(id,NSError *) in ready)block(result,error);return YES;
}
- (void)addFinishBlock:(void(^)(id,NSError *))block {
 [self.condition lock];BOOL done=self.done;id result=self.result;NSError *error=self.error;if(!done)[self.blocks addObject:[block copy]];[self.condition unlock];if(done)block(result,error);
}
- (BOOL)finishWithPromise:(id)promise { [promise addFinishBlock:^(id result,NSError *error){[self fixtureFinish:result error:error];}];return YES; }
- (BOOL)fixtureWait {[self.condition lock];NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:3];while(!self.done&&[self.condition waitUntilDate:limit]){}BOOL done=self.done;[self.condition unlock];return done;}
@end
@interface AMSAuthenticateOptions : NSObject <NSCopying>
@property(nonatomic,strong) NSDictionary *HTTPHeaders;
@property(nonatomic,strong) NSString *metadata;
@end
@implementation AMSAuthenticateOptions
- (id)copyWithZone:(NSZone *)zone {(void)zone;AMSAuthenticateOptions *result=[self.class new];result.HTTPHeaders=self.HTTPHeaders;result.metadata=self.metadata;return result;}
@end
#ifdef VM_STORE_CLIENT_TEST_BAD_ABI
typedef long long VMFixtureSource;
#else
typedef unsigned long long VMFixtureSource;
#endif
@interface AMSAuthenticateTask : NSObject
@property(nonatomic,strong) AMSAuthenticateOptions *options;
- (id)_performAuthenticationUsingAccount:(id)account credentialSource:(VMFixtureSource)source;
@end
@implementation AMSAuthenticateTask
- (id)_performAuthenticationUsingAccount:(id)account credentialSource:(VMFixtureSource)source {
 nativeCalls++;if(account!=expectedAccount||source!=0x123456789ULL)abort();
 AMSAuthenticateOptions *options=self.options;
 if([mode isEqual:@"disabled"]||[mode isEqual:@"non-store"]||[mode isEqual:@"nil-account"]){preserved=[options.HTTPHeaders[@"x-apple-amd"]isEqual:@"old-otp"];}
 else {
  preserved=[options.metadata isEqual:@"preserved-metadata"]&&[options.HTTPHeaders[@"Cookie"]isEqual:@"native-cookie-fixture"]&&
   options.HTTPHeaders[@"X-Apple-AMD"]&&options.HTTPHeaders[@"X-Apple-AMD-M"]&&!options.HTTPHeaders[@"x-apple-amd"];
  AMSAuthenticateTask *other=[AMSAuthenticateTask new];other.options=[AMSAuthenticateOptions new];other.options.metadata=@"other-task";
  wrongTaskPreserved=[other.options.metadata isEqual:@"other-task"];
 }
 if([mode isEqual:@"nested"]&&nativeCalls==1)return [self _performAuthenticationUsingAccount:account credentialSource:source];
 if([mode isEqual:@"native-throw"])@throw [NSException exceptionWithName:@"Fixture" reason:@"fixture" userInfo:nil];
 AMSPromise *promise=[AMSPromise new];lastNative=promise;
 if([mode isEqual:@"native-error"])[promise fixtureFinish:nil error:[NSError errorWithDomain:@"NativeFixture" code:71 userInfo:nil]];
 else if(![mode isEqual:@"cancel-after"])[promise fixtureFinish:@"native-result" error:nil];
 return promise;
}
@end
#import "../../vz/guest/AMSStoreClientCompat.h"
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d %s\n",__LINE__,#x);return 1;}}while(0)
int main(int argc,const char **argv){@autoreleasepool {
 if(argc!=2)return 64;mode=@(argv[1]);VMFixtureAccount *fixture=[VMFixtureAccount new];fixture.accountType=[VMFixtureAccountType new];fixture.accountType.identifier=[mode isEqual:@"non-store"]?@"com.apple.account.idms":@"com.apple.account.iTunesStore";expectedAccount=[mode isEqual:@"nil-account"]?nil:fixture;
 setenv("VM_STORE_IDENTITY","1",1);setenv("VM_INDEPENDENT_IDENTITY","1",1);
 if([mode isEqual:@"disabled"])setenv("VM_STORE_CLIENT_DISABLE","1",1);
 if([mode isEqual:@"bad-abi"]){
  CHECK(!VMInstallStoreClientAdapter());CHECK(vmStoreClientOriginalPerform==NULL&&vmStoreClientOriginalOptions==NULL);puts("PASS unsupported native ABI rejected before hooks/provider");return 0;
 }
 CHECK(VMInstallStoreClientAdapter());
 AMSAuthenticateTask *scopeTask=[AMSAuthenticateTask new],*otherTask=[AMSAuthenticateTask new];
 AMSAuthenticateOptions *outerOptions=[AMSAuthenticateOptions new],*innerOptions=[AMSAuthenticateOptions new];
 otherTask.options=[AMSAuthenticateOptions new];
 VMStoreClientScope outerScope={scopeTask,outerOptions,NULL},innerScope={scopeTask,innerOptions,&outerScope};
 vmStoreClientScope=&outerScope;CHECK(VMStoreClientScopedOptions(scopeTask,sel_registerName("options"))==outerOptions);
 vmStoreClientScope=&innerScope;CHECK(VMStoreClientScopedOptions(scopeTask,sel_registerName("options"))==innerOptions);
 CHECK(VMStoreClientScopedOptions(otherTask,sel_registerName("options"))==otherTask.options);
 dispatch_semaphore_t isolated=dispatch_semaphore_create(0);__block BOOL cleanThread=NO;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{cleanThread=vmStoreClientScope==NULL;dispatch_semaphore_signal(isolated);});
 CHECK(!dispatch_semaphore_wait(isolated,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC))&&cleanThread);vmStoreClientScope=NULL;
 AMSAuthenticateTask *task=[AMSAuthenticateTask new];task.options=[AMSAuthenticateOptions new];task.options.metadata=@"preserved-metadata";
 NSDictionary *original=@{@"x-apple-amd":@"old-otp",@"X-Apple-AMD-M":@"old-mid",@"Cookie":@"native-cookie-fixture"};task.options.HTTPHeaders=original;
 double started=NSProcessInfo.processInfo.systemUptime;
 AMSPromise *parent=[task _performAuthenticationUsingAccount:expectedAccount credentialSource:0x123456789ULL];
 CHECK(NSProcessInfo.processInfo.systemUptime-started<0.25);
 if([mode isEqual:@"cancel-before"])[parent cancel];
 if([mode isEqual:@"cancel-after"]){for(unsigned i=0;i<100&&!lastNative;i++)usleep(10000);CHECK(lastNative!=nil);[parent cancel];}
 CHECK([parent fixtureWait]);usleep(300000);
 CHECK([task.options.HTTPHeaders isEqual:original]&&[task.options.metadata isEqual:@"preserved-metadata"]);
 if([mode hasPrefix:@"bad-"]||[mode isEqual:@"provider-error"]){CHECK(nativeCalls==0&&parent.error!=nil);}
 else if([mode isEqual:@"cancel-before"]){CHECK(nativeCalls==0&&parent.cancelled);}
 else if([mode isEqual:@"native-throw"]){CHECK(nativeCalls==1&&parent.error!=nil);CHECK(VMStoreClientScopedOptions(task,sel_registerName("options"))==task.options);}
 else if([mode isEqual:@"cancel-after"]){CHECK(nativeCalls==1&&[lastNative isCancelled]);}
 else if([mode isEqual:@"native-error"]){CHECK(nativeCalls==1&&[parent.error.domain isEqual:@"NativeFixture"]&&parent.error.code==71);}
 else if([mode isEqual:@"nested"])CHECK(nativeCalls==2&&preserved&&[parent.result isEqual:@"native-result"]);
 else CHECK(nativeCalls==1&&preserved&&[parent.result isEqual:@"native-result"]&&(![mode isEqual:@"success"]||wrongTaskPreserved));
 puts("PASS store caller adapter: immutable options, authenticated provider, native result/error, cancellation and main nonblocking");return 0;
}}
