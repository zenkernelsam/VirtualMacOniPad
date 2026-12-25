#include "../../vz/guest/StoreProcessPolicy.h"
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d\n",__LINE__);return 1; } } while(0)
int main(void) {
    unsigned validPlatform=0x04000001u;
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessProxy);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessAppStoreAgent);
    CHECK(VMStoreProcessPolicy("amsaccountsd",VM_STORE_AMSACCOUNTSD_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessMediaAgent);
    CHECK(VMStoreProcessPolicy("AMPLibraryAgent",VM_STORE_AMPLIBRARYAGENT_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessMediaAgent);
    CHECK(VMStoreProcessPolicy("commerce",VM_STORE_COMMERCE_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessMediaAgent);
    CHECK(VMStoreProcessPolicy("accountsd",VM_STORE_ACCOUNTSD_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform|0x2000u)==VMStoreProcessAccountsd);
    const char *other[]={"App Store","Music","TV","Books","akd","adid","amsengagementd",NULL};
    for(unsigned i=0;i<sizeof(other)/sizeof(other[0]);i++) {
        CHECK(VMStoreProcessPolicy(other[i],VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
        CHECK(VMStoreProcessPolicy(other[i],VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
        CHECK(VMStoreProcessPolicy(other[i],VM_STORE_AMSACCOUNTSD_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    }
    CHECK(VMStoreProcessPolicy("amsaccountsd","/tmp/amsaccountsd","VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("amsaccountsd",VM_STORE_AMSACCOUNTSD_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform|0x2000u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("AMPLibraryAgent",VM_STORE_AMPLIBRARYAGENT_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform|0x2000u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("commerce",VM_STORE_COMMERCE_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform|0x2000u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("AMPLibraryAgent",VM_STORE_COMMERCE_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid","/tmp/storeuid","VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"Mac14,5","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G91",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",0,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",501,0,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",501,1,0,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform|0x2000u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",501,1,1,1u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",501,1,1,0x04000000u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("storeuid",NULL,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent","/tmp/appstoreagent","VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_PROXY_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"Mac14,5","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G91",501,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",0,1,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",501,0,1,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",501,1,0,validPlatform)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",501,1,1,validPlatform|0x2000u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",501,1,1,1u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",VM_STORE_APPSTOREAGENT_PATH,"VirtualMac2,1","24G90",501,1,1,0x04000000u)==VMStoreProcessNone);
    CHECK(VMStoreProcessPolicy("appstoreagent",NULL,"VirtualMac2,1","24G90",501,1,1,validPlatform)==VMStoreProcessNone);
    puts("PASS genuine Store proxy and appstoreagent only; exact path/build/VM/UID/valid platform signature and LV guards");
    return 0;
}
