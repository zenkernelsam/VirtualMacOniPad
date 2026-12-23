// Uses real Apple AMSPromise solely with synthetic results/errors. No account,
// credential, networking, native service or SDK provisioning operations.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <stdio.h>
#import "../../vz/guest/AMSStoreClientCompat.h"
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL line%d %s\n",__LINE__,#x);return 1;}}while(0)
int main(void){@autoreleasepool{
 CHECK(dlopen("/System/Library/PrivateFrameworks/AppleMediaServices.framework/AppleMediaServices",RTLD_LAZY|RTLD_LOCAL));
 Class cls=NSClassFromString(@"AMSPromise");
 CHECK(VMStoreClientMethod(cls,"finishWithPromise:","B24@0:8@16",NO));
 CHECK(VMStoreClientMethod(cls,"addFinishBlock:","v24@0:8@?16",NO));
 CHECK(VMStoreClientMethod(cls,"finishWithError:","B24@0:8@16",NO));
 CHECK(VMStoreClientMethod(cls,"resultWithTimeout:error:","@32@0:8d16^@24",NO));
 CHECK(VMStoreClientMethod(cls,"isCancelled","B16@0:8",NO));
 CHECK(VMStoreClientMethod(cls,"cancel","B16@0:8",NO));
 id parent=[cls new],native=[cls new];CHECK(VMStoreClientForwardNative(parent,native));
 NSError *expected=[NSError errorWithDomain:@"VMNativePromiseFixture" code:1234 userInfo:nil];
 CHECK(((BOOL(*)(id,SEL,id))objc_msgSend)(native,sel_registerName("finishWithError:"),expected));
 NSError *actual=nil;
 id result=((id(*)(id,SEL,double,NSError**))objc_msgSend)(parent,sel_registerName("resultWithTimeout:error:"),1.0,&actual);
 CHECK(!result&&[actual.domain isEqual:expected.domain]&&actual.code==expected.code);
 id cancelParent=[cls new],cancelNative=[cls new];CHECK(VMStoreClientForwardNative(cancelParent,cancelNative));
 CHECK(((BOOL(*)(id,SEL))objc_msgSend)(cancelParent,sel_registerName("cancel")));
 for(unsigned i=0;i<100&&!VMStoreClientCancelled(cancelNative);i++)[NSThread sleepForTimeInterval:.01];
 CHECK(VMStoreClientCancelled(cancelParent)&&VMStoreClientCancelled(cancelNative));
 id successParent=[cls new],successNative=[cls new];CHECK(VMStoreClientForwardNative(successParent,successNative));
 CHECK(VMStoreClientMethod(cls,"finishWithResult:","B24@0:8@16",NO));
 CHECK(((BOOL(*)(id,SEL,id))objc_msgSend)(successNative,sel_registerName("finishWithResult:"),@"synthetic-native-result"));
 NSError *failure=nil;id successful=((id(*)(id,SEL,double,NSError**))objc_msgSend)(successParent,sel_registerName("resultWithTimeout:error:"),1.0,&failure);
 CHECK(!failure&&[successful isEqual:@"synthetic-native-result"]);
 puts("PASS real native AMSPromise result/error forwarding and cancellation; accounts/network0");return 0;
}}
