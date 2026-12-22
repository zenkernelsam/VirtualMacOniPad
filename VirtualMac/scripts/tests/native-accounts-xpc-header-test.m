// Uses the Apple-native Accounts interface only with an anonymous, self-owned
// listener. No connection to accountsd, account object or authentication call.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <stdio.h>
@interface VMFakeAccounts : NSObject
@property(nonatomic, strong) NSDictionary *received;
@property(nonatomic) unsigned calls;
- (void)verifyCredentialsForAccount:(id)account options:(NSDictionary *)options completion:(void (^)(id,NSError *))completion;
@end
@implementation VMFakeAccounts
- (void)verifyCredentialsForAccount:(id)account options:(NSDictionary *)options completion:(void (^)(id,NSError *))completion {
 if(account)abort();self.received=options;self.calls++;
 completion(nil,[NSError errorWithDomain:@"VirtualMacAnonymousFixture" code:1234 userInfo:nil]);
}
@end
@interface VMListener : NSObject <NSXPCListenerDelegate>
@property(nonatomic, strong) NSXPCInterface *interface;
@property(nonatomic, strong) VMFakeAccounts *service;
@property(nonatomic, strong) NSMutableArray *connections;
@end
@implementation VMListener
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
 (void)listener;connection.exportedInterface=self.interface;connection.exportedObject=self.service;
 [self.connections addObject:connection];[connection resume];return YES;
}
@end
int main(void){@autoreleasepool {
 dlopen("/System/Library/Frameworks/Accounts.framework/Accounts",RTLD_LAZY|RTLD_LOCAL);
 Class cls=objc_getClass("ACRemoteAccountStoreInterface");SEL factory=sel_registerName("XPCInterface");Method method=class_getClassMethod(cls,factory);
 if(!method||strcmp(method_getTypeEncoding(method),"@16@0:8"))return 1;
 NSXPCInterface *interface=((id(*)(id,SEL))objc_msgSend)(cls,factory);if(![interface isKindOfClass:NSXPCInterface.class])return 2;
 NSSet *verifyAllowed=[interface classesForSelector:sel_registerName("verifyCredentialsForAccount:options:completion:") argumentIndex:1 ofReply:NO];
 NSSet *renewAllowed=[interface classesForSelector:sel_registerName("renewCredentialsForAccount:options:completion:") argumentIndex:1 ofReply:NO];
 NSArray *required=@[NSArray.class,NSData.class,NSDictionary.class,NSNumber.class,NSString.class];
 for(Class value in required)if(![verifyAllowed containsObject:value]||![renewAllowed containsObject:value])return 5;
 BOOL unsupportedClassRejected=![verifyAllowed containsObject:NSDate.class]&&![renewAllowed containsObject:NSDate.class];
 if(!unsupportedClassRejected)return 6;
 Protocol *actual=interface.protocol;
 if(strcmp(protocol_getName(actual),"ACRemoteAccountStoreProtocol"))return 7;
 struct objc_method_description renewal=protocol_getMethodDescription(actual,sel_registerName("renewCredentialsForAccount:options:completion:"),YES,YES);
 if(!renewal.types||strcmp(renewal.types,"v40@0:8@16@24@?32"))return 8;
 SEL selector=sel_registerName("verifyCredentialsForAccount:options:completion:");Protocol *proto=objc_getProtocol("ACRemoteAccountStoreProtocol");
 struct objc_method_description signature=protocol_getMethodDescription(proto,selector,YES,YES);
 if(!signature.types||strcmp(signature.types,"v40@0:8@16@24@?32"))return 3;
 VMListener *delegate=[VMListener new];delegate.interface=interface;delegate.service=[VMFakeAccounts new];delegate.connections=[NSMutableArray array];
 NSXPCListener *listener=[NSXPCListener anonymousListener];listener.delegate=delegate;[listener resume];
 NSXPCConnection *connection=[[NSXPCConnection alloc]initWithListenerEndpoint:listener.endpoint];connection.remoteObjectInterface=interface;[connection resume];
 NSDictionary *headers=@{@"X-VirtualMac-Fixture":@"synthetic-no-secrets"};NSDictionary *options=@{@"AMSAuthenticateOptionsHTTPHeadersKey":headers};
 Class storeClass=objc_getClass("ACAccountStore");SEL sanitize=sel_registerName("_sanitizeOptionsDictionary:");Method sanitizer=class_getInstanceMethod(storeClass,sanitize);
 if(!sanitizer||strcmp(method_getTypeEncoding(sanitizer),"@24@0:8@16"))return 4;
 // Static analysis of this named method confirms it only converts one
 // optional special key. Controlled header-only input never takes that path.
 id storeObject=[storeClass alloc];NSDictionary *sanitized=((id(*)(id,SEL,id))objc_msgSend)(storeObject,sanitize,options);
 BOOL sanitizerKept=[sanitized isEqual:options];options=sanitized;
 dispatch_semaphore_t done=dispatch_semaphore_create(0);__block BOOL expectedFailure=NO;__block BOOL transportFailure=NO;
 id proxy=[connection remoteObjectProxyWithErrorHandler:^(NSError *error){(void)error;transportFailure=YES;dispatch_semaphore_signal(done);}];
 void (^completion)(id,NSError *)=^(id account,NSError *error){expectedFailure=account==nil&&[error.domain isEqual:@"VirtualMacAnonymousFixture"]&&error.code==1234;dispatch_semaphore_signal(done);};
 ((void(*)(id,SEL,id,id,id))objc_msgSend)(proxy,selector,nil,options,completion);
 BOOL completed=dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5LL*NSEC_PER_SEC))==0;
 BOOL kept=[delegate.service.received isEqual:options]&&delegate.service.calls==1;
 [connection invalidate];
 // An unsupported NSDate in the options dictionary must never reach even
 // the fake service. A separate self-owned connection isolates its failure.
 NSXPCConnection *invalid=[[NSXPCConnection alloc]initWithListenerEndpoint:listener.endpoint];
 invalid.remoteObjectInterface=interface;[invalid resume];
 dispatch_semaphore_t invalidDone=dispatch_semaphore_create(0);__block BOOL invalidRejected=NO;
 id invalidProxy=[invalid remoteObjectProxyWithErrorHandler:^(NSError *error){(void)error;invalidRejected=YES;dispatch_semaphore_signal(invalidDone);}];
 @try {
  void (^invalidCompletion)(id,NSError *)=^(id account,NSError *error){(void)account;(void)error;dispatch_semaphore_signal(invalidDone);};
  ((void(*)(id,SEL,id,id,id))objc_msgSend)(invalidProxy,selector,nil,
      @{@"AMSAuthenticateOptionsHTTPHeadersKey":@{@"X-VirtualMac-Fixture":[NSDate dateWithTimeIntervalSince1970:0]}},invalidCompletion);
 } @catch (__unused NSException *error) {invalidRejected=YES;dispatch_semaphore_signal(invalidDone);}
 (void)dispatch_semaphore_wait(invalidDone,dispatch_time(DISPATCH_TIME_NOW,5LL*NSEC_PER_SEC));
 [invalid invalidate];
 BOOL invalidInputDidNotReachService=delegate.service.calls==1;
 for(NSXPCConnection *accepted in delegate.connections)[accepted invalidate];[listener invalidate];
 NSDictionary *report=@{@"nativeInterfaceProtocol":NSStringFromProtocol(interface.protocol),@"anonymousListenerRoundtrip":@(completed),@"nestedSyntheticHeadersPreserved":@(kept),@"nativeOptionsSanitizerPreservedHeaders":@(sanitizerKept),@"expectedFixtureErrorReturned":@(expectedFailure),@"transportFailure":@(transportFailure),@"unsupportedClassNotAllowed":@(unsupportedClassRejected),@"invalidInputRejected":@(invalidRejected),@"invalidInputDidNotReachService":@(invalidInputDidNotReachService),@"nativeMethodABIVerified":@YES,@"nativeAccountsdConnections":@0,@"accountObjectsCreated":@0,@"authenticationPerformed":@NO};
 NSData *json=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];fwrite(json.bytes,1,json.length,stdout);puts("");return completed&&kept&&expectedFailure&&!transportFailure&&sanitizerKept&&invalidRejected&&invalidInputDidNotReachService?0:1;
}}
