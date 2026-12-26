# AGENTS.md — VirtualMacOniPad 接手者速查（压缩后恢复用）

> **如果你是刚被压缩/重启的 Agent**：先读本文件，再按需读 `docs/` 下的专项文档。本文件 = 任务规范 + 环境事实 + 当前战线 + 文档索引。

## 0. 我是谁 / 当前任务

- 项目：让 iPad 原生跑 macOS。本仓库 = **虚拟机路线**（Apple Virtualization.framework + PG/MetalSerializer 转发 GPU）。姐妹项目 `~/Desktop/macPad` = chroot 路线。
- **当前战线**：①外设直通盘点（已产出 `docs/PERIPHERAL-PASSTHROUGH-AUDIT.md`）；②**主线研究：VM 原生 GPU 优化**——目标是接近真 Mac 上 Virtualization.framework 的 GPU 体验。已知痛点：Matlab、Devin(Electron GPU)、Qoder CN 等需 `--disable-gpu` 或崩溃。研究记录写 `docs/GPU-NATIVE-RESEARCH.md`；③**VM 内 Apple Account 登录已突破（2026-10-24）**——关键在 akd 内 interpose `sysctlbyname("kern.hv_vmm_present")` 返回 0（`VM_SEP_FAKE_NONVM=1`），让 AuthKit 走真机 BAA 路径、经 SEP 桥用 iPad 真 SEP 完成真实 2FA。完整复盘（含错误结论与死胡同）：`docs/VM-APPLE-ID-BREAKTHROUGH.md`；**复活/复现入口：`docs/VM-APPLE-ID-REVIVAL-HANDOFF.md`**（含从零复现、重启恢复、资产指纹、探针开关、已知坑）；开机自恢复：`com.vm.sepbridge.autoapply`（env + MTU1400 + pf 封 UDP443 + 重启 akd）。克隆机 `Sequoia-SerialAux.bundle` 已登录 iCloud，原机未动。**App Store/Music/TV 媒体服务仍未通**：AMS 报 `Security level check failed to find IDMS account`，`iTunesStore` 账户从未建行；UI 登录 sheet 不把密码交给 akd（不可注入 appex）。
- 进度日志：`docs/WORKLOG.md`（每完成一步追加，压缩后从这里恢复进度）。

### 2026-11-11 至 11-12 当前账户 / 网络整合

- 最新工作入口 `docs/ACCOUNT-NETWORK-INTEGRATION-20261111.md`，媒体事实纠正 `docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md`。群友独立ADI已按native provider接源码；netsflex10提交整合；账户/网络/安装/克隆回归通过。不要把离线或编译成功当系统媒体已登录。
- 实际仍是用户自编旧包224.317567bbc7；guest224-6b9c1467accb8a6a，尚未安装本轮新包。当前iCloud账户在；两条媒体账户是isLocalAccount=true占位，未登录；AMS nil匹配错误不是VM硬限制证明。
- 用户拔SIM后iPad SSH改用192.168.68.66，公钥与旧19264.1一致；凭据问用户，不写文件。guest实际19268.59/22，配置NAT但bridge100含en0(MACNAT)+vmenet0；当前无热点。watcher已加载runs868/exit0，不能复用“114未装”假设。新root/guest地址选择已补动态，手机+VM蜂窝热点共存仍待现场验收。
- iPad仅做只读SSH与两个独立文件/接口小探针；无运行中注入、无服务重启、无新包部署、无VM盘操作。旧nativeakd已有映射时不得把opainject exit0当新版已加载；新的protocol2反链需首启验证，不能强杀宿主akd来伪装热升级成功。

### 2026-12-20 恢复任务补充

- 11/14用户正常iCloud2FA后已实证OctagonReady/CKKS23ready；旧“Untrusted”是此前未验证时点，不能继续当当前失败。AppStore密码到akd/AuthKit返回0，后续Storetype2slot-1 ADI -45061/AMS307；重点是独立Storeprofile，不能继续密码补位或填keybag。
- 后续native Store provider+AMSStoreCompat+GuestTools进度与媒体按钮源码已完成待最终包，机制与群友独立持久化/failclosed一致；真实SDK9HTTPS200/28适配fixture都不替代系统3媒体UI登录。新证据.diag/20261220-provider/，工作日志/AMS审计追加。
- 最新已交付完整包285功能源5cca6900d5，GuestTools285-038ae90ca66a43d1，已复制iPad指定File Provider但未安装；281保留回滚。285的SDK/协议验收不等于3媒体正常UI已登录。新包不要混入.previous备份/私人profile，也不要写进VMGPU或外部群友目录。真实运行期需要新accountsd映射与正常UI验收，不做自签私权限冒充原生客户端，不把diagnostic误称完整成功。

### 2026-12-20 VM清理后的实际布局

- VM列表仅保留`Sequoia-SerialAux.bundle`，当前App/VMM运行它，磁盘/Aux/身份/config已独立性核验。
- 用户随后明确要求“直接永久删除”，旧退役`/var/mobile/Media/VirtualMac/.RetiredVMs/Sequoia-20261220.bundle`现已永久删除，旧restore脚本已obsolete，不可恢复原盘；可用空间净增加29.01GiB。原metadata备份仅在.diag，不含旧Disk。不要按旧文档假定原盘仍可回滚或“原机未动”是当前状态。
- 只做inactivebundle rename和小metadata取回，没有重启/停止任何App/VMM/宿主系统服务、没有改iCloud账号。证据`.diag/20261220-vm-cleanup/`；SerialAux关键文件SHA和独立ADIready/bound保持。

### 2026-12-21 最新升级修复状态

- 宿主285但guest仍281导致失败：失败callback发布新config，旧agent单tokenACK误停升级。新289修真实GUIguard/等待不耗repair预算/失败不更新config/ACK校payloadbuild与错误stage；启动幂等fallback+guestakd无-k唤醒。
- Current guest手动freshinode补全285+诊断启动app，akd10314实际3库/5次独立Anisette成功；OctagonReady/CKKS23ready但RenewCredentials仍true，当前新登录待用户正常验证。没改账号/keychain/identity或宿主系统进程。
- 最新交付包289功能源4151b90a2f，GuestTools289-a08411f7ce408c1f，SHA692d3322405700e6b64222fea037a8ebb67c3e7eb7e5688f588c9c43ebe94b3a，已复制iPadFileProvider未安装；285/281仍在。源码构建/协议不能冒充实际整包登入成功。

### 2026-12-21 289当前媒体状态

- 289已实际安装，host/guest版本一致、akd894桥映射/独立Anisette成功、OctagonReady/CKKS23ready；不再按“guest281”旧失败状态处理。RenewCredentials仍需正常UI续验。
- 当前用户Store身份已由native --prepare-store成功初始化(5HTTPS200)，StoreReadytrue，GSiCloud3文件SHA不变；VMSTORE1/loader包含AMS库。原生accountsd正常refresh后8104仍未映射AMS库，原签CS_REQUIRE_LV/AMFI门是新阻塞，不能称AppStore已修或继续密码补位。
- 群友.2只含GS独立身份机制并依赖缺失.1基础设备路由；只read/private probes，不改签accountsd/不添fakeentitlement/不关AMFI/不改kernel。adid无LV但systemfpsd及XPC协议未明，不能猜请求。CSRbit8是ANY_RECOVERY_OS，不是DYLD许可，旧研究位名推断已纠正。
- 当前证据/日志 `.diag/20261221-appstore-failure/`，新的`docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md`§11–12。用户被问原基础包具体路径，后续依实际文件取证；没有新包交付或新的系统媒体成功证明。

### 2026-12-22 自主媒体接线研究

- 用户确认群友.1基础包无法取得；继续自主实现，不把缺包当阻塞。新路线`docs/APPLE-MEDIA-INDEPENDENT-IMPLEMENTATION.md`。
- 独立ADI/StoreSDK/持久化/failclosed已实现，iCloud已有实机Ready23；系统媒体剩nativeaccountsd加载/协议接线，不保证已通。原adid/Accounts插件入口待解，不能重签系统服务/添fakeentitlement/填零或返回成功。
- 自身正常只读AMSqueryABI已确认，type2slot-1、headersnil、XPCmetadata未观察，不能否定adid因果。静态main常量分析与插件discovery边界留.diag，未知frame不发/未知指令不执行，未操作真实服务/账户。

### 2026-12-22 Goal build293交付

- 最新完整包293功能源aa5309a0e2，GuestTools293-867b9e1418c32fd4，SHA5d0e037bc146ad23ccb5b0fcb1014db024d9ca9d5fbd25776c68b47769273061，已复制iPadFileProvider但未安装；289保留回滚。
- 新修复sep exit pin仅成功启用akd，真实旧非akd日志gamecontrolleragentd/AMPLibraryAgent支持；新媒体加载三态严格native PID/path映射，不拿storeReady当adapter已加载。93平台/91trustcache/8strict/57guest排除与ownership通过，fullABI缺DSC。
- goal要求完成新版本构建已达闸门，不能误称3媒体接线/登录已全部修好。Nativeheader option原Applefixture已证但正常AKresult通道未知，adidpacket未知，不做guesspatch/AMFI全关/改签系统daemon。本次没有deb安装、进程重启或账号修改。

### 2026-12-22 293 后续候选开发

- 用户已安装293，host/guest一致；本次正常UI登录akd1144密码认证成功，accountsd503仍StoreADI-45061/AMS307，AppStore-43004，原生accountsd无AMS库映射。只读确认iCloud OctagonReady/CKKS23ready/CloudKit有效/RenewCredentialsfalse；不要混用289/285旧时点。
- 新goal要求下一完整候选构建成功。生产SEP/SignIn日志全生命周期上限导致长期无法取证，已修60s窗口256普通/64失败独立预算、dropcount、安全有界轮换；GuestTools新增主动只读脱敏JSON报告，identityready不当登录成功。新候选scope见docs/APPLE-SERVICES-DIAGNOSTIC-CANDIDATE-20261222.md，构建结果以WORKLOG最后条为准。
- 原Applefixture已证native AMS optionsDictionary→AccountStore的AMSAuthenticateOptionsHTTPHeadersKey，AKresult到options仍未知，无guesspatch/未知adidpacket/改签原生daemon/弱化AMFI。adid进一步分析被自动审批拒绝已停止，不绕其他工具继续该项。

### 2026-12-22 Goal完成：296诊断候选交付

- 最新候选296功能源e8f666df67，GuestTools296-c2cae751c629c55a，包22699708bytes/SHAf2b6553b060ffb32c896c19e5b43c61edebc70e60cd3bc5d440657d126561944；已复制repo release、飞牛本地和iPad指定FileProvider，三处一致/501:501/0644。293保留回滚，当前仍运行293，未安装296/重启或操作账户。
- 新滚动日志/失败配额与只读脱敏报告是已验证候选改动，不宣称AppStore已修：原生Store接线仍未完成。93platform/91trustcache/8strict/57guestprivateexclude/ownership0通过，848源码匹配clean功能HEAD；71cachedruntime与293同bytes；完整14.5ABI缺DSC跳过。资料见docs/APPLE-SERVICES-DIAGNOSTIC-CANDIDATE-20261222.md与.diag/20261223-media-candidate-from293/。

### 2026-12-22 296本次已运行 / 后续候选

- 用户已装296启动，尚未尝试AppStore登录；host/guest296-c2cae751c629c55a，iCloudReady/CKKS23，akd2665桥映射，accountsd2109LV1/AMS未load，adid2264systemfpsd原签LV0/4库无。360s新capture无AppStore登录回合，不能复用293失败冒充296新失败。
- 真实报告时钟混用导致0.478617s误归旧事件，修统一CLOCK_MONOTONIC后当前2/其他10、真实report4.179s；vmmap3s/总15s保持。原Accounts sanitizer+原NSXPCInterface匿名selffixture证headers保留/坏class拒，正常callerAKresult通道仍未知。
- 新阻拦清单docs/APPLE-MEDIA-296-RUNTIME-20261222.md；adid深解既有自动审批拒绝不重试，但正常metadata/signature/log已分析；普通vmmap权限问题通过已授权sudo只读解决。不能将技术未知/用户操作边界全说成工具禁止。

### 2026-12-22 298候选已交付 / 296运行证据已保存

- 候选298功能源48b744878c，GuestTools298-0b55e512c7c2f897，22704504bytes/SHA147b4c8068dc0a64182d625ea4505772e3e4c4df2a1839312d9cc6e3f210a1d0；repo/飞牛本地/iPadFileProvider三处一致，296保留回滚，未安装298。仅报告clock/mapbudget修复+原XPC回归，不宣称媒体接线完成。
- 850源freeze匹配，93platform/91CDHash/8strict/57guestprivate/ownership0通过，71runtime同已验296、AppGuest新编；14.5ABI缺DSC跳过，同类AVF工具warning已列receipt。证据.diag/20261224-media-candidate-from296。
- 本次真实App Store进程名含空格，PID9786；已补抓latest30m/894578bytes/848processrows加1metadata，无新SRP/Store登录stage。296当前iCloudReady23/akd桥mapped/accountsdAMS未load/adid4库无保持；不能复用293错误。阻拦、已解决权限、技术未知分开见docs/APPLE-MEDIA-296-RUNTIME-20261222.md。

### 2026-12-23 296新密码回合已确认Store失败

- 用户本次正常提交密码，仍296（未安装298）；00:02:12akd2665收到密码/00:02:45.528SRP成功，accountsd2109 type2 -45061 / HTTP200 / AMS307，00:02:47 AppStore9786 -43004。不能按前面“没有密码/没有新回合”旧时点处理，也不再密码补位/填keybag。
- 原生adid2264与accountsd共享581847/582113activity，5连接clientPID2109，错误到headers失败1.1ms/0.184ms支持本请求确经adid；packet规格仍未知。caller options无已研究HTTPHeaderskey/JF事件，accountsd/AppStore无AMS映射且LV1；akd3库映射不等于其accountsd-only适配启用。
- 最新docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md§14；证据.diag/appstore-live-20261222-235959/login.ndjson为原回合，focused-log从00:03:37后仅观察，不能混淆。没有新审批拒绝/guesspacket/运行中注入/系统restart或账号改动，298仅诊断候选不修该核心门。

### 2026-12-23 新Goal：原签Store caller候选

- 用户要求下一候选最高概率修AppStore。原签storeuid9787已正常load4库/LV0/platformvalid，UIServiceInterface确建AMSUIAuthenticateTask并走原AMSAuthenticateTask；当前296真实直登caller仍AppStore本体LV1，不伪称代理已命中。
- 新生产AMSStoreClientCompat按nativepath/VMmodel/build/validplatform/LV0/currentUID启用，perrequest仅iTunesStore实际account，异步providerS canonicalAMD60/24B，copy多态options/TLSscoped getter，原AMSPromise传播error/result/cancel，不改共享task/账号/密码；unknown/noStore原路、provider坏failclosed。disable精确VM_STORE_CLIENT_DISABLE1；底层每I/O8s不当total8s。
- 新storeProxy报告mapped/installed/forwarded分开、旧/unknownnull、accountsd三态保持。15caller+28existingAMS+nativePromise+CPUprocessscope/MRCreportASan/dualarch验证通过，新候选scope与直接AppStore限制见docs/STORE-CALLER-CANDIDATE-20261223.md；构建交付后按WORKLOG最后条。adid命名metadata无provider，既有深解拒绝未重试/no签名AMFI/系统restart/running注入/真实认证。

### 2026-12-23 Goal完成：303原签Store caller候选交付

- 最新完整303功能源84aa9390f4，GuestTools303-89ef3f455a6ddb8e，22732076bytes/SHA00115c41c57c845b3030b3c5fdf8d42406c267b1a180c1c1c68dcaa392fbdbb2；repo release/飞牛本地/iPad指定FileProvider三处一致501:501/0644。未安装303、当前296未改，298/296保留回滚。
- 生产新增原签storeuid Store caller接线、async真实providerS+canonicalAMD、copy/TLS/原AMSPromise结果与取消、proxy报告独立三状态。15caller/28AMS/CPUprocessscope/MRCreport/nativePromise通过；856源匹配freeze、93platform/91CDHash/8strict/57guestprivate/ownership0通过，newAMS/GuestTools比新build同bytes且≠298。71cachedruntime同已验298，full14.5ABI缺DSC跳过。
- 正常AppStore本体directcaller仍LV1/原Store失败，未证它会代理storeuid，不能声称整媒体登录已修；要新正常UI以及proxy begin/forwarded+原accountsdoptions/真实结果。详见docs/STORE-CALLER-CANDIDATE-20261223.md/.diag/20261223-store-caller-candidate。
- 最终核验subagentturn自动拒绝原因可能网络安全风险，未指定具体命令/未retry；root仅常规离线metadata/hash/signatures/archive独立核验已生成包并交付，未恢复adid深解/猜packet/改签AMFI或真实服务。记录scope限制，不把子任务失败当新包未构建，也不当拒绝消失。

### 2026-12-23 303已安装、检测结束、完整handover

- 用户已安装303并启动，不再按“未安装/当前296”处理。hostdpkg/App303，guest/HostConfig303-89ef3f455a6ddb8e；5关键guest文件与包内逐字一致+strict签名通过。providerready/bound/storeReadytrue，OctagonReady/CKKS23ready。
- 当前取证storeuid1192原签nativepath/start稳定、LV0/4库mapped、唯一新role installed/code0/time67.083388，尚无begin/headers-ready/forwarded/error；accountsd472原签LV1/4库none，akd1089桥mapped，AppStore1191取证中退出unknown不是false。GuestTools826稳定，最新10m363839bytes无新登录回合结果。
- 用户要求本把分析后交接(访问GPT慢)，已完成自足docs/APPLE-SERVICES-SUPER-HANDOVER-20261223.md：事实/余项/P0P1P2/源码与证据地图/被拒清单/回归/同机cached构建/完整包核验/SSH复制指定FileProvider/回滚/下agent启动prompt。只做只读取证+文档，不compile/restart/注入/env/identity/账户或VM盘修改。
- 证据.diag/20261223-build303-live，下一agent先核当前PID再P0正常登录是否命中proxy；installed不当转发或成功，直接AppStore仍未证代理。当前无自有采集需续跑，旧capture都有界已结束。不要因为文档HEAD变化重打303或恢复旧Sequoia盘。

### 2026-12-23 303实机App Store两轮取证与委托面盘点

- 用户在已装303（`303-89ef3f455a6ddb8e`）正常试登App Store两轮（`22:45:47–22:46:53` / `22:46:56–22:47:55`），证据 `.diag/appstore-live-20261223-224355/`：`App Store`9893(LV=0x2000)进程内直接跑 `AMSUIAuthenticateTask` → `akd`1089 SRP成功 → `accountsd`472(LV=0x2000)无HTTPHeaders → `adid`618 `-45052/-45056` → `AMSAnisette` type2 `-45061` → `AMS 307` / `-43004`。`storeuid`1192日志保持149B仅`installed`，0次`begin/headers-ready/forwarded/error`；iCloud `Octagon Ready` / `CKKS 23/23` / `provider_status` 均正常。
- 只读委托盘点：`App Store`/`Books`/`accountsd`(0x2000)与`Music`/`TV`/`Podcasts`(0x12000)均LV=1；`AppleIDSettings.appex`(PID1201)虽LV=0但ExtensionKit不继承`DYLD_INSERT_LIBRARIES`；`storeuid`(LV=0,已装303 hook)服务`com.apple.storeuid`/CommerceKit/StoreKit；`appstoreagent`(LV=0)含`PromptForAccountTask`/`PerformPurchaseTask`且本地证`AMSAuthenticateRequest`经`NSSecureCoding`保留`options.HTTPHeaders`，但`appstoreagent`/`amsaccountsd`/`amsengagementd`开机早于4库发布仅带2/4库。`/auth/v1/native`的`AMSDevice.deviceGUID`与独立`store/identity.json["guid"]`相关性待真命中时实测。详见 `docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md` §15；未改代码/未重打303/未动系统服务或账号。

### 2026-12-24 外部参考包全量审阅与路线决策

- 100%审阅`VirtualMac-账号修复源码与说明-20261111.2`(210项)：仅修GS/`akd`独立ADI，无任何App Store/Music/TV/`accountsd`/type-2修复，已被本仓库原生C++ provider超越；内嵌`apple-auth`与仓库同版。其全部非重复文档与校验记录已按SSOT规范归档至`docs/archive/external-ref-20261111.2/`。
- 双证确认`AMSAccountAuthenticationPlugin`在非致命`-45061`之后才合并`options.HTTPHeaders`（不破坏Mescal体签名）；实机只读证实`[AMSDevice deviceGUID]`与`store/identity.json["guid"]`不匹配(`EXACT_MATCH=False`)；全栈分化确认`App Store`购买/下载在LV=0 `appstoreagent`，`Music`/`TV`本体LV=1且内嵌`adid`/FairPlay DRM。
- 完整路线对比（A: LV=0原生App Store路线 / B: 独立`AppStoreMacClient` / C: 排除合规红线 / D: 保留iCloud回归GPU与热点）及唤醒后第一步零代码验证见 `docs/APPLE-MEDIA-ROUTE-DECISION-20261224.md`；仅文档提交，未改源码或重打303。

### 2026-12-25 路线 A 候选 build 308 交付（未安装）

- 用户在 303 上点 App Store 免费应用「取得」复现：`appstoreagent`（PID 890，LV=0，因早启仅带 2/4 库）走 `PromptForAccountTask` → `CallerRequestPresenter` → `XPCServiceClient -deliverAuthenticateRequest:withResultHandler:` 回抛 LV=1 `App Store.app`，随后 `accountsd` `adid -45061` / `AMS 307` / `-43004`，按钮回退「取得」，`storeuid` 0 命中。实测 `AMSKeybag` / `fairplayd` 原生可用（`@0, type=1` 返回 212B `err=nil`）；真 `com.apple.appstoreagent.sb` 沙盒内实证 `csops`/`proc_pidpath`/`sysctlbyname`/`_DARWIN_USER_TEMP_DIR` 写/loopback `connect`/mach-lookup `com.apple.storeuid` 全通。
- 生产源码冻结提交 `340124d5e5`（build 308，本地 `main` 待用户推送 `origin/main`）：① `StoreProcessPolicy.h` 严格白名单新增原生 `appstoreagent`（LV=0/有效平台签名/exact path/build/VM/UID>=501）；② 新增 `AMSAppStoreAgentCompat.h` 拦截 `XPCServiceClient -deliverAuthenticateRequest:withResultHandler:` 与 `StoreUIClient -presentAuthenticateRequest:withResultHandler:`（严格 `v32@0:8@16@?24` ABI），经 `NSXPCConnection("com.apple.storeuid")` 转发 `AMSAuthenticateRequest` 至原生 LV=0 `storeuid` 的 `handleAuthenticateRequest:resultHandler:`（单次原子回复守卫、受 `VM_STORE_CLIENT_DISABLE=1`/`VM_STORE_IDENTITY!=1` 控制、有界单调日志落 `_DARWIN_USER_TEMP_DIR/virtualmac-appstoreagent-events.log`）；③ `AMSStoreCompat.m` 在 `appstoreagent` 内启用三套适配（type-2 `AMSAnisette`、`AMSAuthenticateTask` client、`appstoreagent` 鉴权重定向）；④ `VirtualMacGuestToolsApp.m` 在发布 4 库后仅按需对未映射 `AMSStoreCompat.dylib` 的原生 `appstoreagent` 发单次温和 `SIGTERM`（绝不 `SIGKILL`），并在脱敏报告新增 `appstoreagent` 字段，无新增 UI 字符串（37 语言/376 串通过）。
- 回归全过（`env -u DYLD_INSERT_LIBRARIES`）：新 `test-appstoreagent-redirect.py` 9/9（ASan+UBSan，含真 `AppleMediaServices`+`StoreFoundation` `ISUIService` 线协议）、`store-process-policy-test.c` ASan+UBSan、15 caller、28 AMS ASan+UBSan、GuestTools MRC、native XPC/AMS、diagnostic log、SEP exit scope、install/client 与 3-arch `AMSStoreCompat.dylib`。
- 完整包 `VirtualMac_1.2.3_340124d5e5.deb`（`2:1.2.3+308.340124d5e5`，22,756,816 bytes，SHA256 `4c33d32b9dec02a7398b5a81a7922379f02e3d91bb654314edac93591a739560`，GuestTools `308-656888f50124eae4`）：93 platform/min14.5（full 14.5 ABI 缺 DSC 跳过）、91 trustcache CDHash、8 strict 签名、57 guest 私有排除、ownership 0 交集、新 `AMSStoreCompat`/`GuestTools` 与 303 不同且同新编字节、90/91 缓存 Mach-O 与 303 逐字节一致。已复制并逐字节核验 `VirtualMac/build/release/`、飞牛本地、iPad 指定 File Provider（`501:501`/`0644`，本次经 `192.168.68.59:22` 核对原 `192.168.64.1` 公钥上传）；保留 303/298/296 回滚。证据 `.diag/20261225-store-route-a/`。

### 2026-12-25 13:16 Build 308 实机突破：App Store 登录 + 应用下载安装全通

- 用户已安装 308 并重启开机，`HostConfiguration.plist`=`308-656888f50124eae4`，5 核心 guest 二进制与 308 打包产物逐字节一致 + strict 签名通过；`appstoreagent`（PID `8220`，LV=0）与 `storeuid`（PID `8218`，LV=0）均正常映射 4/4 库并安装 hook。
- **实机验证结果（证据 `.diag/appstore-live-308-20261225-131517/login.ndjson`）**：
  - 对照组：点 `App Store.app`（LV=1）左下角手动直登仍走 `accountsd` 无 `HTTPHeaders` → `adid -45061` → `AMS 307`（弹窗消失）。
  - 实验组（路线 A）：未登录状态下直接点免费 App（Affinity by Canva `6751323445`）「取得」→ `appstoreagent[8220]` `PerformPurchaseTask`/`PromptForAccountTask` 经 `AMSAppStoreAgentCompat` 重定向连接 `com.apple.storeuid`（`13:16:01.532`）→ `storeuid[8218]` 弹原生登录框并在 AuthKit SRP 后连续两次命中 `AMSStoreClientCompat`（`begin`→`headers-ready`→`forwarded`）注入独立 `X-Apple-AMD`/`X-Apple-AMD-M` → `accountsd[433]` 合并 `options.HTTPHeaders` 发送 `/auth/v1/native` 直接成功（无 AMS 307，同时实证随机 `store/identity.json["guid"]` 被服务端接受）→ 系统原生建行并激活 `iTunesStore` 账户（14 cookies）→ 完整下载安装 `/Applications/Affinity.app`（含 4,839B `_MASReceipt/receipt`）。
- 已知次要事项：① 直接点 `App Store.app` 左下角登录按钮仍受 LV=1 限制，需通过任一免费 App「取得」完成首次系统 `iTunesStore` 账户登录（登录后整个 App Store 即为已登录态）；② `appstoreagent` 进沙盒后诊断日志未落盘 `redirect-begin`/`redirect-ok`（仅影响诊断计数，不影响重定向功能）；③ Music/TV 本体 LV=1 边界未变。本地 `main` 待用户 `git push origin main`。

### 2026-12-25 Build 311 交付：GuestTools 菜单一键「登录 App Store…」 + 沙盒日志 realpath 修复（未安装）

- 用户进一步确认商店内 iOS/iPadOS `.ipa` 应用（Shadowrocket）亦安装成功，并希望在 GuestTools 菜单栏直接提供登录入口。实证 ad-hoc 签名客户端可直连 `com.apple.storeuid`（`barrier_reached=1`、`accepted_no_error`）。
- 功能冻结提交 `cfef4c84a3`（build 311）：① `VirtualMacGuestToolsApp.m` 新增菜单项 `Sign In to App Store…`（`登录 App Store…`），由 `VMGuestToolsDelegate -signInAppStore:` 构造标准 `AMSAuthenticateRequest`（`authenticationType=2`、`canMakeAccountActive=YES`、`accountMediaType=com.apple.AppleMediaServices.accountmediatype.appstore`）经 `NSXPCConnection("com.apple.storeuid")` 弹原生登录框（单次原子回复守卫、用户取消静默、忙态保护），37 种语言 `Localizable.strings`（379 UI 串）全量同步并通过审计；② `AMSStoreClientCompat.h` 与 `VirtualMacGuestToolsApp.m` 的用户临时日志目录改用 `realpath` 解析 `/private/var/folders/...`，匹配 `appstoreagent` 沙盒路径规则。
- 全量回归通过（含新增真实 `AppleMediaServices` + 匿名 `NSXPCListener` 的 GuestTools 登录单测），完整包 `VirtualMac_1.2.3_cfef4c84a3.deb`（`2:1.2.3+311.cfef4c84a3`，22,790,788 bytes，SHA256 `6449249e49bf025fa3b964c99c8ae7458810d7e13e1d17f61d6dbe76ab31a117`，GuestTools `311-778b0bcc9acc1236`）全部闸门通过（93 platform/min14.5、91 trustcache CDHash、8 strict 签名、57 guest 私有排除、ownership 0 交集），已三处交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644`），保留 308/303 回滚。证据 `.diag/20261225-guesttools-appstore-signin/`；本地 `main` 待用户 `git push origin main`。

### 2026-12-25 Build 313（`/goal` 完成）：Apple 媒体服务大一统方案交付（未安装）

- 实机日志证实 macOS 15.6.1 媒体服务归属 3 个 `AMSAccountMediaType` 域：`appstore`（App Store）、`itunes`（Music/TV/Podcasts 共用）、`books`（Books）；且后台原生守护进程 `amsaccountsd`、`AMPLibraryAgent`、`commerce` 均为 `LV=0` 并直接链接 `AppleMediaServices`（仅因早启未带 4 库）。
- 功能冻结提交 `3d65a33958`（build 313）：① `StoreProcessPolicy.h` + `AMSStoreCompat.m` 严格白名单新增 `VMStoreProcessMediaAgent = 4`（`amsaccountsd`、`AMPLibraryAgent`、`commerce`，均要求 exact path、`VirtualMac2,1`、`24G90`、`uid>=501`、`vm==1`、有效平台签名、`LV=0`），为其安装 type-2 `AMSAnisette` 与 `AMSAuthenticateTask` 独立 AMD 适配（有界日志落 `_DARWIN_USER_TEMP_DIR/virtualmac-media-agents-events.log`）；② `VirtualMacGuestToolsApp.m` 在发布 4 库后对未映射 `AMSStoreCompat.dylib` 的上述 4 个早启 `LV=0` 媒体后台（`appstoreagent`、`amsaccountsd`、`AMPLibraryAgent`、`commerce`）按需各发单次温和 `SIGTERM`（绝不 `SIGKILL`）；③ 菜单栏登录入口升级为「登录 Apple 媒体服务…」（`Sign In to Apple Media Services…`），经 `LV=0` `com.apple.storeuid` 按序激活 `appstore`（`Always=2` 弹一次密码框）→ `itunes`（`SilentPreferred=0` 复用首步账户）→ `books`（`SilentPreferred=0`），首步取消即静默中止，全部 37 语言（380 UI 串）同步通过审计。
- 回归全过（`store-process-policy-test` ASan+UBSan、`guest-apple-services-policy-test` MRC 4 场景三域 XPC + `AMPLibraryAgent` 温和刷新、`appstoreagent-redirect` 9/9、`store-client` 15/15、`ams-store-compat` 28/28 ASan+UBSan、native/diagnostic/sep/install/client、3-arch `AMSStoreCompat`）。完整包 `VirtualMac_1.2.3_3d65a33958.deb`（`2:1.2.3+313.3d65a33958`，22,790,776 bytes，SHA256 `4c2102f75b1e4cd43e1d8532d0766283bd95f7c047765456b2fea557ac340b94`，GuestTools `313-b8ce21edddc3c744`）全部闸门通过（93 platform/min14.5、91 trustcache CDHash、8 strict 签名、57 guest 私有排除、ownership 0 交集），已三处逐字节交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 311/308/303 回滚。证据 `.diag/20261225-unified-media-signin/`。
- **边界声明**：`Music.app`/`TV.app` 进程本体仍为 `LV=1`（`0x12000`），其进程内直调 `AMSAnisette type=2` 与 FairPlay DRM 播放的实际表现待安装 313 后实机验证；当前 VM 仍运行 308，未安装 313，本地 `main` 待用户 `git push origin main`。

### 2026-12-25 Build 315 交付：宿主设置修复 + SEP 探针清理 + 上游/Fork 全量融合（未安装）

- 先打本地保存点 tag `pre-cleanup-build313`（指向 `f35ed1e`），冻结提交 `b907e86e9e`（build 315）：
  1. 宿主设置修复：`VZVMLibraryViewController.m` 点击 `Enable Independent Identity` 时同步清除 `AppleServicesIdentityResetRequired=@NO`，避免克隆机持续提示准备需求；新建 VM 凭证生成经核对正常。
  2. 研究探针清理：`SEPBridgeCompat.m` 移除约 310 行已废弃 env-gated 研究探针（`VM_SEP_MEDIA_SIGNIN`、`VM_SEP_STAGE_PASSWORD/EMAIL/BUNDLE_ID`、`VM_SEP_PROBE_CTX/CREDS`、`VM_SEP_DEVID_TEST`、`VM_SEP_FORCE_DEVID`、`ams-probe`），保留全部核心 BAA/SEP relay、`akd` 退守与有界脱敏日志。
  3. Fork 融合：① `upstream/main` 1.2.4（`ee635ab`）的 `vmmhook.m` `BTAudioHALPlugin` 断线重连防高 CPU 修复（Issue #71）；② `upstream/main` PR #65（`eabdd99`）低延迟 iPad→macOS 游戏手柄转发（`VZGamepadBridge` / `VZGamepadSettingsViewController` / `VirtualMacGamepadReceiver` + 37 语言 381 串通过）；③ `netsflex/main` `ccc9153` 的 `touch_screen_display.inc` 11 寸 iPad 物理尺寸实验补丁（跳过与现有 netsflex Native Touch 冲突的 PR #86；`netsflex/fixes` 为 0 领先）。
- 重编 `LaunchServicesCompat.dylib`（`build-vmm-compat.sh`）+ App/GuestTools/Gamepad/SEP/AMS，全量回归与包闸门全部通过：`VirtualMac_1.2.3_b907e86e9e.deb`（`2:1.2.3+315.b907e86e9e`，22,790,152 bytes，SHA256 `ac052ea13cf64317f4897b3a9c6f5e34b9dd88f853af6360441e88d80fcc9ee6`，GuestTools `315-f474c03f162c0c13`），93 platform/min14.5、91 trustcache CDHash、8+1 strict 签名（含 `VirtualMacGamepadReceiver`）、59 guest 文件零私有状态、ownership 0 交集，已三处交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 313/311/308/303 回滚。证据 `.diag/20261225-merged-cleanup-build/`；本地 `main` 待用户 `git push origin main`。

### 2026-12-25 Build 317 交付：整合 LemomQ PR #75 客机网络自愈 + 热点混沌根因盘点（未安装）

- 冻结提交 `f32fd9b56d`（build 317）：整合 `LemomQ` PR #75（`34549cc8` + `6e240fbf`）客机侧网络自愈守护进程 `VirtualMac/vz/guest/network-watchdog.sh` + `com.mac.virtual.network-watchdog.plist`，接入 `build-guest-tools.sh`、`install-guest-payload.sh`（`/bin/sh -n` 校验 + fresh-inode 安装）与 `VZGuestTools.m`（安装/卸载系统 LaunchDaemon `bootout`+`bootstrap system`）。每 2s 探测客机默认网关（200ms 超时），连续 2 次丢包即逐级触发 ARP 刷新 → 异步 DHCP renew → 接口重启 + `FRESH_DISCOVER=1` 清旧网段 IP 重拿新 DHCP → `networksetup` 服务开关，解决宿主切 Wi-Fi/开个人热点时 `virtio-net` 链路不掉导致客机持有失效旧 IP/网关/ARP 黑洞断网问题。
- 历史热点混沌根因盘点完毕：① 外接手机连热点无网 = `vzi.apple.bootpd` 占 UDP 67 阻断原生 `com.apple.bootpd`（`runs=0`），外接设备拿 `169.254.x.x`；② 早期 109–113 补丁硬编码 `bridge101` 引发动态 `bridge100/101` 竞态（已在 `bootpd-hotspot-merge.py` 用 `retained_interfaces` + 动态 `misd`/AP 检测修复）；③ 开热点无手机连接时 VM 也断网 = 宿主从 `en0(MACNAT)` 切蜂窝 `pdp_ip0`/重建 NAT `bridge`，客机 `virtio-net` 无 link-down 事件保留死路由/ARP（本次 PR #75 直接治本）；④ 遗留待实测点：`bootpd-hotspot-merge.py` 原子更新 `/tmp/bootpd.plist` 后未向常驻 `vzi.apple.bootpd` 发 `SIGHUP`，若其在空闲退出前已常驻可能延迟感知新热点子网，留待实机验证。
- 回归全过（`bootpd-hotspot-merge` 15/15、`install-guest-payload` 4/4、`guest-install-readiness` 5/5、`guest-apple-services-policy` 1/1、`appstoreagent-redirect` 9/9、37 语言 381 串）。完整包 `VirtualMac_1.2.3_f32fd9b56d.deb`（`2:1.2.3+317.f32fd9b56d`，22,811,320 bytes，SHA256 `9335c67c282d9b6388fcd15230469fbde4881fc45ed8bfe23c896b72d2c083d3`，GuestTools `317-12260ca8fac3f64d`）闸门全通（93 platform/min14.5、91 trustcache CDHash、strict 签名含 `VirtualMacGamepadReceiver`、61 guest 文件零私有状态、ownership 0 交集），已三处逐字节交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 315/313/311/308/303 回滚。证据 `.diag/20261225-network-watchdog-build/`；当前 VM 仍运行 308，本地 `main` 与 tag `pre-cleanup-build313` 待用户 `git push origin main --tags`。

### 2026-12-25 Build 319 交付：修复 SEPBridgeCompat `exit()` 吞掉管道 stdout 大坑（未安装）

- 根因定位：此前 `SEPBridgeCompat.m` 将 `exit` 与 `_exit` 同时 interpose 到 `sepExitBlock0`，并对非 `akd` 进程直接 `syscall(SYS_exit, status)`，跳过了 libc `exit()` 的 `fflush(NULL)` 与 `atexit()`。导致所有非 LV 命令行工具在管道（块缓冲）模式下短输出被丢弃（实证 GitHub Desktop 内置 `git version`/`git remote`/`git status` 返回 0 字节，引发 `Git version 2.0.0 or higher is required for Git LFS; your version: `、`Publish repository` 与 `error: remote upstream already exists.`）。
- 冻结提交 `8103bb7dc7`（build 319）：拆分 `sepExitBlock0`（interpose `exit`，非 `akd` 或 `status!=0` 走真实 `exit(status)`）与 `sepRawExitBlock0`（interpose `_exit`，走真实 `_exit(status)`），保持 `akd` 启用时对 `exit(0)`/`_exit(0)` 的拦截语义不变；`test-sep-exit-scope.py` 新增编译真实 `SEPBridgeCompat.dylib` 注入管道 `stdout` + `atexit` 回归测试（2/2 通过，全量 guest 回归通过）。
- 完整包 `VirtualMac_1.2.3_8103bb7dc7.deb`（`2:1.2.3+319.8103bb7dc7`，22,810,000 bytes，SHA256 `b09393347682df93e50ee9bc6d110435128e2be17851698744ef6b5798c0c1c6`，GuestTools `319-8dbad14701d4cef5`）闸门全通（93 platform/min14.5、91 trustcache CDHash、strict 签名含 `VirtualMacGamepadReceiver`、61 guest 文件零私有状态、ownership 0 交集；包内 `SEPBridgeCompat.dylib` 实测注入 GitHub Desktop `git version` 输出 `git version 2.56.1`、`git lfs install --skip-repo` 输出 `Git LFS initialized.`），已三处逐字节交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 317/315/313/311/308/303 回滚。证据 `.diag/20261225-sep-exit-flush-build/`；已安装实测通过：GitHub Desktop 直开正常、PR #75 网络看门狗运行中、三域登录 `appstore` + `books` 均 200 成功（`books` 零密码弹窗复用 PET 秒过），仅 `itunes` 因 610ms 连发触发苹果 `/auth/v1/native/fast` HTTP 429 限流。

### 2026-12-25 Build 322 交付：三域媒体登录防 429 限流 + Restart Guest Tools 菜单（未安装）

- 冻结提交 `ad92c4d855`（build 322）：① `VirtualMacGuestToolsApp.m` 在三域统一媒体登录中新增域间 4s 节奏间隔（`vmGuestMediaInterDomainDelaySeconds`）与 `VMGuestStoreErrorIsRateLimited`（递归识别 `AMSStatusCode=429` / `NSMultipleUnderlyingErrorsKey`），命中 429 时自动退避 10s 静默重试一次；② 新增 `Restart Virtual Mac Guest Tools` 菜单项（含 37 语言本地化 382 串通过）与 `applicationWillTerminate:` 清理，重启前先终止 `independent-identity-provider` 子进程再用 `launchctl kickstart -k gui/<uid>/com.mac.virtual.guest-tools` 干净拉起，并用分隔线归组 Apple 服务菜单。
- 回归全过：`validate-localizations.py`（37 语言/382 串）、`test-guest-apple-services-policy.py`（含新增 Mode 4 HTTP 429 自动重试测试）、`test-sep-exit-scope.py`（2/2）、`test-appstoreagent-redirect.py`（9/9）。
- 完整包 `VirtualMac_1.2.3_ad92c4d855.deb`（`2:1.2.3+322.ad92c4d855`，22,820,272 bytes，SHA256 `2d255c65faa64805e736525952ed4ae79eb525d1a8babf660a81441f00193f0e`，GuestTools `322-a44b91cb3cc3ec9e`）闸门全通（93 platform/min14.5、91 trustcache CDHash、strict 签名、61 guest 文件零私有状态、ownership 0 交集），已三处逐字节交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 319/317/315/313/311/308/303 回滚。证据 `.diag/20261225-media-429-restart-build/`；当前 VM 运行 319。

### 2026-12-25 Build 324 交付：锁屏安全断帧 + 严格状态机自动暂停 + 热切换省电模式（未安装）

- 冻结提交 `1ad601d1d7`（build 324）：① 新增纯 C 状态机 [VZPowerLifecycle.h](VirtualMac/vz/host/VZPowerLifecycle.h)（`Running/PauseScheduled/Pausing/Paused/Resuming`，generation 防陈旧回调、`resumePending`/`pausePending` 防快速锁屏解锁竞态、失败自动恢复）；② [VirtualMacApp.m](VirtualMac/vz/host/VirtualMacApp.m) 接入锁屏/后台显示层安全摘除（`com.apple.springboard.lockstate` / `hasBlankedScreen` / `ProtectedData` / `Background`，防 FrontBoard `0x2BAD45EC` 闪退），配合 2.5s 防抖自动 `pauseWithCompletionHandler:` / `resumeWithCompletionHandler:`（开关 `AutoPauseOnBackground`，默认开启）；③ 新增可运行中热切换的 `Eco Power Mode (60 Hz)`（`VZEcoPowerModeKey`，HUD 菜单 + 通用设置双入口）：同 UID VMM `setpriority(PRIO_PROCESS, vmmPid, 12)` + `gScrollDisplayLink` 60 Hz 限帧 + 外屏镜像 60 Hz 节流，无需重启 VM。
- 回归全过：`power-lifecycle-test.c`（7 场景 ASan+UBSan `-Wall -Wextra -Werror`）、`validate-localizations.py`（37 语言/386 串）、`test-guest-apple-services-policy.py`、`test-sep-exit-scope.py`（2/2）。
- 完整包 `VirtualMac_1.2.3_1ad601d1d7.deb`（`2:1.2.3+324.1ad601d1d7`，22,811,624 bytes，SHA256 `f8678b4521cf9fe030a559e505e818b202375af8d4877f796c24e74f687c7605`，GuestTools `324-241cd41eb8c557ff`）已安装实机验收：`EcoPowerMode` 热切换生效（`VMM nice 0 → 12`）、GitHub Desktop 直开正常、PR #75 看门狗运行中。

### 2026-12-25 Build 326 交付：彻底根治 `itunes` 域 `HTTP 429`（Apple Music / TV 登录实机打通！）

- **根因破案**：实测 `AMSBag`（`Accounts` profile）发现苹果服务端根据 `AMSProcessInfo.bundleIdentifier` 分流：`com.apple.AppStore` / `com.apple.Music` → `https://auth.itunes.apple.com/auth/v1/native`（`HTTP 200`），而 `com.mac.virtual.guest-tools` 等第三方 bundle ID → `https://auth.itunes.apple.com/auth/v1/native/fast`（固定 `HTTP 429`）。实机在 Build 324 上用 `com.apple.Music` 经原生 `com.apple.storeuid` 实测 `itunes` 域一次返回 `RESULT: ok=1 err=(none)`！
- **冻结提交 `8cbe883f66`**（build 326）：`VirtualMacGuestToolsApp.m` 的 `buildMediaAuthenticateRequestForMediaType:` 改为按域使用标准第一方 `AMSProcessInfo`（`appstore` → `com.apple.AppStore`、`itunes` → `com.apple.Music`、`books` → `com.apple.iBooksX`）；`guest-apple-services-policy-test.m` 补齐三域 `bundleIdentifier` 断言，全量回归通过。
- **完整包 `VirtualMac_1.2.3_8cbe883f66.deb`**（`2:1.2.3+326.8cbe883f66`，22,814,056 bytes，SHA256 `39cbb6889047e2618f3d3eb293eb2b2b18da19892b0d165e23e9ae475e9c43d4`，GuestTools `326-956810813b4afdb8`）已安装并实机全项验收通过（Host/Guest 一致、iCloud Ready、App Store / Music / TV / Books 全通、GitHub Desktop 正常、Eco 模式开机自动应用 `VMM nice=12`、PR #75 看门狗运行中）。

### 2026-12-26 Build 329 交付：合盖/锁屏过夜保活修复（`UIBackgroundModes=audio` + 自动暂停后台任务保护，未安装）

- **过夜被杀根因实锤**：分析 iPad 昨晚 02:52–11:45 共 8 份 `JetsamEvent`：`VirtualMac(pid=69866)` 全程处于 `states=[suspended], prio=30, 0MB`（未死，但刚锁屏即因缺少 `UIBackgroundModes=audio` 被 RunningBoard 冻结，导致持有 10.5GB 内存的 VMM XPC 子进程被系统回收）。
- **冻结提交 `86da873bd7`**（基于 `8a16e8e`，build 329）：① `VirtualMac/vz/host/VirtualMac-Info.plist` 新增 `UIBackgroundModes = [audio]`（保留分屏多任务，不加 `UIRequiresFullScreen`）；② `VirtualMac/vz/host/VirtualMacApp.m` 为锁屏 2.5s 防抖 + `pauseWithCompletionHandler:` 全程加上 `beginBackgroundTaskWithName:@"VirtualMacAutoPause"` 保护，防止暂停过程被系统半途冻结。
- **完整包 `VirtualMac_1.2.3_86da873bd7.deb`**（`2:1.2.3+329.86da873bd7`，22,815,204 bytes，SHA256 `b1a326dc1e3e939b404ab60daade6625f19653a4aafe77147037660cec99a447`，GuestTools `329-45006c4488eeaea6`）闸门全通（93 platform/min14.5、91 trustcache CDHash、strict 签名、61 guest 文件零私有状态、ownership 0 交集、包内 `Info.plist` 实证 `UIBackgroundModes=["audio"]`），已三处逐字节交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 326/303 回滚。证据 `.diag/20261226-background-audio-keepalive-build/`；当前 VM 运行 326。

## 1. 十条行为准则（load-bearing，逐条遵守）

1. **取证先行**：改代码前先检索建立事实，禁止盲改。
2. **证据优先**：任何结论附逐字证据（崩溃报告/寄存器/反编译/命令输出）。"进程还活着"不算成功。
3. **禁止症状式补丁**：NOP 逃逸/改分支强走/全局 bypass assert/白名单 return 常数/填零防崩 —— 只算 diagnostic 且必须显式标注。
4. **先计划后施工**：多步任务先 todo；大工程先给可测第一步+数字闸门。
5. **并行加速**：大量取证/读文档先派 subagent 并行挖，主 Agent 保留抽验与落地。
6. **编译限流**：默认 ncpu×70%（8→5），`NUM_JOBS`/`CMAKE_BUILD_PARALLEL_LEVEL` 限子构建；`QOS=background` 用 `taskpolicy -b`。
7. **Git 纪律**：只 `git add <明确路径>`；commit message 英文 ASCII；**commit 后立即 `git push origin main`**；绝不 force push。
8. **写入边界**：只写当次指定子项目；`~/Desktop/Patch` 等其他仓库只读。`VMGPU/` = 黄金基线**只读**。
9. **破坏性操作零容忍**：删除挪废纸篓/挪一边，不用 rm；改用户数据前备份+回滚脚本；先算代价。**iPad 上只能只读取证**（见 §2 红线）。
10. **交付习惯**：实测数据+决策闸门+可回滚方案+中文 Markdown+已推送。先结论后依据，用表格，不吹不空谈。

沟通：中文交流，术语保留原文。直接、给数字、给权衡、不确定标"待确认"。

## 2. 环境事实

| 项 | 值 |
|---|---|
| 我跑在 | `VirtualMac2,1` macOS 15.6.1 (24G90)，8核/10GB —— **就是 iPad 上的虚拟机客机** |
| 宿主 iPad | iPad Pro 11" M1 (iPad13,11)，iPadOS 16.3 (20D47) + Dopamine 3.0.2 rootless，16GB |
| **SSH 到 iPad** | `ssh -p 2222 root@192.168.64.1`（NAT 网关即 iPad；22/2222 都通；密码见用户消息，勿写入会入库的文件——本条注意：密码只保留在会话上下文，文档里写"密码问用户"） |
| iPad 上关键路径 | App: `/var/jb/Applications/VirtualMac.app` → `/private/preboot/.../procursus/Applications/`；payload: `/var/root/VirtualMac/payload/`；VM 数据: `/var/mobile/Media/VirtualMac/`（`Sequoia.bundle/`、`Settings.plist`、`Diagnostics/`） |
| 网络 | 客机经 NAT 出网；飞牛 NAS 中转 `~/Library/CloudStorage/飞牛同步-HomeNAS/` |
| 工具 | Xcode/clang/brew；`ldid`/`dpkg-deb`/`sshpass`/`expect`；IDA Pro 9.2 + ida-pro-mcp（Instance1-3 被别的项目占用；需要时让 Instance4 @13340，由用户加载二进制）；`dyldex`/`ipsw-a2sb` 在 `VirtualMac/build/toolchain/`；**iPad 探针**：iOS 版二进制须放 `/var/jb` 前缀下 + ldid 签 `iokit-user-client-class`(IOGPU/AGX 系列)+`platform-application`+`get-task-allow`，否则 MTLCreateSystemDefaultDevice 返回 nil / 被 AMFI 杀 |
| 陷阱 | **无 `timeout` 命令**（用 `nc -G`/ssh `ConnectTimeout`/后台任务）；无 fakeroot/Theos；macOS 15 的 `dyld_info`/`ld` 读不了重建件（chained fixups）→ 用 `llvm-objdump` + `-Wl,-ld_classic` |

### 🔴 iPad 侧红线（用户授权规则，2026-10-02 更新）
- **唯一硬门槛 = 不得制造 panic/一波带走宿主+VM+macPad 的风险**。除此之外用户已默认放行：拉文件、跑用户态探针（Metal/IOKit 查询等）、scp 上传小工具到 `/var/jb` 前缀、往 `/tmp` 写诊断文件等都允许。
- 仍禁止（=panic 风险）：launchctl 重启系统服务、kill 系统进程、sysctl -w、nvram 写、注入/挂钩运行中进程、内核态操作、全文件系统 find。**往 VMM/PG 等运行中进程注入 hook 也属于此类，须先问**。
- 效率约定（非安全线，但别浪费）：iPad 上不做大文件下载（诊断 zip ~1.1GB/个，只拉需要的条目）、不在 iPad 上编译。

### 🔄 iPad 重启后的恢复（2026-10-01 发生过一次）
- iPad 重启 = **本客机断电，当前会话死**。重启后 Dopamine 需重新越狱（semi-untethered），respring 后 OpenSSH 才恢复；然后用户启动 VirtualMac App → 客机启动 → 新 CLI 会话。
- 新会话第一步：读 `docs/WORKLOG.md` 末尾"iPad 重启后的续会话行动清单"，按序执行（先验 SSH，立刻拉 `/tmp/vmm.stderr.log` `/tmp/pvg-trace.log`）。
- sshd 挂死的历史症状：`kex_exchange_identification: Connection reset by peer`（TCP 可连、banner 前被重置）。用户侧 launchctl kickstart 报 EPERM——终端里须先 `su` root；实在不行重启 iPad 是正解。
- 清理 iPad 文件前：先把有价值证据拉回本机 `.diag/`（已 gitignore），再删。

## 3. 已确认事实速查（2026-10-01 盘点）

- VM 配置 = `Sequoia.bundle/VirtualMac.plist`（非 App 的 Settings.plist）：8 vCPU / 10GB / 512GB 盘 / 2732×2048@264ppi NativeRetina / NAT / MacKeyboard+MacTrackpad / virtio audio in+out / **VideoToolbox 强制注入**（`original-supported=0`）/ **OpenGLAccelerationEnabled=1、MetalBCSupportEnabled=1**（自有扩展，非 Apple 键）/ GuestTools virtio socket :505050（QGA 式 JSON）。
- payload `Virtualization.framework` **含 macOS 15 代 USB 类**：`VZUSBMassStorageDeviceConfiguration`、`_VZUSBDevice`、`_canAttachUSBDevices`/`_attachUSBDevice:error:` 等 153 个 ObjC 类——能不能在 iPadOS 16.3 跑通待 IDA 取证（Instance4）。
- 运行期设备表（VirtualMac.log 逐字）：`_VZMacKeyboardConfiguration`、`VZMacTrackpadConfiguration`、virtio audio、`native VideoToolbox accelerator`、NAT、`_VZGraphicsDevice`+`_VZFramebuffer`（PVG 原生显示）、virtio socket。**无任何 USB 运行时设备**。
- 注入面：`VZHostCompat.dylib`（App 内）+ `vzxpchook`（VMM XPC 内，rebind IOSurface/confstr/sysctlbyname/sandbox_extension/xpc_connection_*）+ `VZKeyboardPassthrough.dylib`（TweakInject）。详见审计文档。
- App 端遗留 bug：两次 `makeConfiguration` 内 `NSDictionary` 下标 SIGSEGV@0x10（9/20，vmfix1 已装）——与 PG 修复无关的另一只虫子，见 `.diag/20260920-121651/crash-reports/`。
- Guest 侧 NVRAM 启动参数含 `-arm64e_preview_abi`；GuestTools guest agent 协议是 QGA 风格 JSON（virtio socket :505050）。
- **GPU 已知大事（详见 docs/GPU-NATIVE-RESEARCH.md §G-K）**：payload=macOS 13.2.1 Ventura 提取（PG 13.0.34 / VZ 104.7.1），客机 Metal 插件 40.7.1(15.6)。客机**每日 gpuRestart 风暴**（`submitEvent:INCOMPLETE` 签名）；OpenGL 全靠客机 shim `OpenGLPVGCompat.dylib`。**IDA 已全解 Ventura PGFIFO**：`processFifo`@0x100021594 分发 32 命令（0x37=CmdExecIndirect2），opid>0x40 或未识别→`faultAtOffset`（@0x10001bdd8，condvar 停车等 quiesce）= 一条 fault 冻整条通道。guest 15.6 词表含 Ventura 没有的 0x41-0x44，但协商诚实（feature 位门控 + binaryVersion clamp≤43 + deserializerVersion 出料）→ 新 opcode 正常不发；**楔死头号嫌疑 = 宿主 iPadOS16.3 AGXMetal 跑不动合法内容**（completedHandler status==5→fault，与 metalshim 补 BC 同类）。guest kext 存档 `.diag/guest-kext-15.6.1/`。**Reims vGPU**（steelbrain，LGPL3，`.diag/reims-vgpu/`）= 同协议 Rust 重实现，opcode 表与 IDA 结果逐条一致→可作规格书/oracle。
- **能力协商差异（§K，2026-10-02 下午纠正）**：Ventura `writeDeviceInfo` 字段止于 16，guest 现代字段缺失。但 **`MTLArgumentBuffersTier1=0`、`Tier2=1`**：guest 原值 0 是 tier1，iPad 实测 1 是 tier2，并非完全没有 argbuf；此前据此声称 Chromium/Electron/Matlab 根因已定位的结论撤回。`mtl-caps-dump` 已打印枚举名称。**旧 c137b13 deb 的默认能力表尚未安全验收**：key37=Apple9 不在 M1 实测 Apple1–7 集合，key33=4095 的 12 个协议位没有全部端到端证明；不能当已验证满血包。保守新包中扩展默认关闭：新 preference `PVGDeviceInfoCapsExperimental`（仅 NSNumber true 可启用）、新 env `PVG_DEVICEINFO_CAPS_EXPERIMENTAL`（仅精确 `1`）；旧 key/env 不再启用，关闭时不传 extra。实验表本身尚未完成协议验证，不应自行开启。
- **Godot 已复现并定点修复（§L）**：4.1.1、`book-buster/Scenes/tittleScreen/pre-titleScreen.tscn`、GPUParticles2D，已安装 PVG GL shim 时稳定崩在 `glpLLVMCGSwitchStatement +176`。失败 shader 是 `switch(align_mode)` 四独立 case（首 case 空），不是已证明的 fallthrough。新 `OpenGLPVGCompat.m` 仅在识别固定枚举和 case block/终止 break 后等价转成 if/else，未知 shader 原样放行；不关闭 GPU/粒子/校验。最终构建 3 次独立 60 帧+GPU 截图、exit0；最终版关闭开关恢复同栈 crash/exit134。回退 `VIRTUAL_MAC_OPENGL_PARTICLE_SWITCH_LOWER=0`。保守修复包已输出 `VirtualMac/build/release/VirtualMac_1.2.3_598e6cda24.deb`（源 598e6cd，version `2:1.2.3+84.598e6cda24`），包内提取的 guest 库又通过 3 次独立实景读回；未安装/重启，实际渲染只验证 arm64，其他架构仅构建。安装前必须先正常关闭 VM，preinst 会终止 VMM；保留当前可启动旧包作为回退，不把未验的 c137 包视为安全基线。
- MATLAB 定位（`~/Desktop/Patch/MATLAB`）：CEF 被迫 `--disable-gpu`、Java2D 全关、figure OpenGL 曲线不显示+MSAA 毁管线（OpenGLPVGCompat 只覆盖简单场景：谎报 supportsFamily:Apple7+清 FSAA+Rosetta 顶点内联）。
- vmmhook.m = VMM 进程兼容层：`hv_*` 全套 interpose、USB HCI swizzle（restore 桥服务端）、xpc/IOService/IOSurfaceCreate 改写、VMM 内存放宽至 2×physical（GPU 重载相关的真实约束）。
- 已知疑点：客机 `system_profiler SPDisplaysDataType` 输出空；App `makeConfiguration` 有字典下标 SIGSEGV 历史崩溃（9/20，vmfix1 在装）；vzboot.m 输入类注释与运行日志矛盾。

### 2026-10-02 晚间更新：84基线与实验增强配置

- 用户已安装84并反馈Godot正常；客机 `.build=84-513cc8ea9272d5f3`、GL SHA/signature核对一致。未做性能基准，不声称零损耗。
- 用户当次明确接受实验包可能导致宿主panic/整机重启，要求审核后重建；不延伸为主动安装、重启或运行中VMM注入授权。保留84作为回滚基线，不在book-buster commit/push。
- 当前源码的新实验 profile=`host-clamped-v1`：App缺省on，新preference false可关，VMM仍仅精确env1；旧4095/Apple9参考表不直接发送。宿主family最高Apple7，shader flag逐getter查询，协议/资源位不全开；AIR/serializer保持原值，known sample-position路径不开。实际应用/性能仍待首启验收。
- c137代码的 `_PGDevice+0x1F0` 是 `_rootTaskBase`指针，不是页内offset；hv_vm_map得到物理页后从offset0扩展。新增reply owner修复容量0下溢；extra只能收窄，不能追加或扩大能力。规则以新headers为准，旧参考表不是可直接发送的能力表。研究§N/WORKLOG晚间条目含证据与测试。
- 实验包已交付release+飞牛VirtualMacOniPad_iOS：`VirtualMac_1.2.3_341fb8f146_GPUExperimental.deb`，build86/version `2:1.2.3+86.341fb8f146.gpuexp`，SHA256 `4b5adc68ccc156cb340be92115d7703676171bed8a2a2d7b4f2704829ba9b3c1`。包内GL又通过3次60帧GPU场景读回；当前仍是84宿主，不证明新profile执行。未安装/重启，NAS远端同步待确认。预期GuestTools `.build=86-7c3f1508d5328f78`；源码来源341fb8f，不随后续文档提交变化。

### 2026-10-02 21:03 首启：用户已安装86，客机与宿主扩展启动验收通过

- 用户安装86并启动新客机；`.build=86-7c3f1508d5328f78`，安装GL SHA256与包内一致、严格签名通过，HostConfiguration的OpenGLAllowed/Acceleration均true。先前“未安装/仍84”只描述构建交付时点。
- 本次只做客机能力查询、IORegistry/日志取证和一轮60帧Godot实景，不改开关、不重启、不注入运行中VMM。证据 `.diag/build86-first-boot-acceptance/`，复现脚本 `.diag/accept-build86-current.py`。
- 原生Metal探针清空DYLD_INSERT_LIBRARIES：Apple1–5/Mac1–2/Common1–3，readWriteTextureSupport=2、PullModelInterpolation=YES；argumentBuffers仍0(tier1)，dynamic libraries/function pointers/raytracing仍no。与早先K节快照有部分变化，不能代替84/86受控性能对照，也不能称全部扩展生效。
- Godot明确加载已安装86 GL库、PVG加速路径；20节点/1个GPU粒子节点，60帧1152×648、nonblack=8692、PNG成功、exit0，已查看完整标题画面。项目资源/UID及退出资源警告仍存在。IORegistry recoveryCount在测试前后均0；不是长期稳定性或FPS证明。
- 用户提供认证后通过22端口取得本次日志；原问题只是BatchMode未提供密码，不是SSH不可用。VMM确认host-clamped-v1/pairs=12、serializer=unchanged、key33=224、key37=1007、caps augmented keyLimit=42 count=2048 existingApplied=12 dropped=0；扩展实际生效。日志在上述证据目录，凭据不保存到文件。当前/Retired/Panics列表未见本次新panic或VMM崩溃；有非致命wakeups报告（225/s、Action taken:none），旧版也有同类，不能称所有问题解决。用户要求优先构建完整合并包到飞牛，沿用已审核86配置，不另开未验能力。
- 重新反汇编当前guest arm64e插件：supportsArgumentBuffers@0x1b838确实要求一处+0x31==1与另一处+0x80 bit5同时成立。Tier1不能仅据此判key33没发或profile全关；哪道门未满足待取证。

### 完整合并87交付（86配置不变）

- 用户quota有限，要求验收后立即编完整包；已独立重建 `.diag/gpu-combined-build`，功能代码与86一致，源码HEAD867ea956075ec98879876b6055d58dd471b1cd22（后一个提交仅记录），App build87/version `2:1.2.3+87.867ea95607.gpucombined`。不强开未验能力，不承诺满血/性能。
- `VirtualMac_1.2.3_867ea95607_GPUCombinedFull.deb` 已复制release和飞牛VirtualMacOniPad_iOS，两处SHA256 `847bba626efb7d1daf95782c35f6ee79f16d6d6c039e56351bfb6f57838812fd`、20,857,004 bytes一致；84回滚包仍完整。NAS远端同步未核验。
- 包内容/签名/trustcache/来源及93个最低平台版本检查通过，14.5完整ABI仍缺DSC；包内GL在86宿主3次60帧实景通过，GPU recoveryCount仍0。87 App/VMM未安装，预期GuestTools `87-477fc0fc695d8790`、GL SHA256 `08aaeb5014a27e2ce3d8a5063e6d4be67243e173b9f0408c9cbbf39e05da0529`。证据 `.diag/gpu-combined-build/verification-receipt.json`、packaged-gl-results.json。
- 86正常可继续使用，不需仅为重打包立即重装87；若安装必须正常关闭VM。未改开关、重启或操作VM磁盘，本轮文档更新尚未commit/push；不要将其误认为缺少功能源码提交，包来源HEAD此前已推送。

### 88新增增强与紧急交付（已构建、核验并复制到飞牛）

- 用户明确选择研究新增增强而非仅换编号，随后quota剩5%要求立即构建交付。Tier2已定位为APVFeatures.supportsArgumentBuffers门控，当前false，207档才开启而Ventura最高43；不强升协议/serializer或假报Tier2。
- 新增完整Mac2 gate：只对运行时APVFeatures类型的设备，在识别原生BOOL getter ABI且supportsRenderPassWithoutRenderTarget=false时收窄Mac2及legacy ordinal10005。未知ABI/缺getter/其他声明保持，GL Apple7 profile保留；三个Metal工厂返回+1与observer语义保持。进程开关VIRTUAL_MAC_METAL_FAMILY_COMPAT=0可关闭，未改全局env或宿主。
- CPU red/green、严格warnings、ASan/UBSan、既有shader回归及MRC/NSZombie50轮跨pool工厂/observer寿命通过。原生baseline/关闭新修复均pixelFormats校验exit-6；新库Vulkan RGB/3D/粒子3次30帧、Vulkan标题3次60帧、GL标题3次60帧通过，最终PNG已查看。仅arm64实景；三架构构建签名完成。
- 源码与回归已提交推送bb005a7dfea749e26aae42e43ed2d43e83441dff；独立build88 exit0（5 jobs/background），93个最低平台版本/stage audit及包内容、签名、trustcache、来源通过，14.5完整ABI缺DSC跳过。已复制 `VirtualMac_1.2.3_bb005a7dfe_GPUCombinedFull88.deb` 到release与飞牛；20,857,348 bytes、SHA256 `33258ae583c9e14c8b7b8373fbc7c3d027235fb7bc75f20f9426730cadde9811`，84两处完整，86/87未覆盖，NAS远端待确认。预期GuestTools88-46e1996c7b58fd11，GL SHA4bf929ed591f080ae2c459d5c7d2ee507556e4579dcc6db76e4b9aba33617ca2。
- 实际deb提取库再抽测Vulkan RGB/3D/粒子30帧（差0、白像素584），GL/Vulkan实际标题各60帧、PNG读回、exit0（nonblack8700/8704）；证据 `.diag/gpu-vulkan-build/packaged-render-check/` 和verification-receipt.json。未安装/重启，App/VMM整包首启待验，不伪装全部Metal/所有应用/性能已验证；先正常关VM再安装。book-buster仅原有两个dirty文件，未修改/提交/推送。本段包后记录尚未提交，不影响已推送的功能源码。

### 2026-10-02 22:53后最新状态：iPad重启，88已安装，正式交接

- 用户报告macPad操作期间VM满载卡死且无法强关，随后重启iPad、重新越狱并安装88。时间关联不是根因证明；未取得卡死前采样/新host报告，不能归因macPad或GPU/88。此前“88未安装”只描述包构建/抽测时点。
- 当前guest boot=22:47:19，`.build=88-46e1996c7b58fd11`，安装GL SHA4bf929ed591f080ae2c459d5c7d2ee507556e4579dcc6db76e4b9aba33617ca2及严格签名通过；recoveryCount/lastRecoveryTime=0。显式加载安装库的只读查询Mac2/legacyMac2=0、targetless=0、argbuf0(tier1)，50次跨pool工厂/observer寿命通过。原生清空注入仍Mac2=YES/Apple1–5、RW texture2/PullInterpolationYES、动态库/函数指针/光追/barycentricNO，环境不同不是矛盾。
- 88这次启动的新App/VMM日志、实际profile/字段、Godot实景/正常GUI注入和长期稳定性仍待验收。不要复用旧86日志冒充新启动，不跑压力/运行中VMM注入，重启前卡死待取证。原book-buster仍只有原来的两个dirty文件，未写入/提交/推送。
- 自足接手手册已重写 `docs/AGENT-SUPER-HANDOVER.md`（含最新状态、精确包/库指纹、源码/证据地图、已纠正结论、操作边界、P0/P1/P2任务、验证命令及Codex启动prompt）。新Agent先读本文和该手册；不要求Devin/Qoder私有记忆工具，不去启动旧USB/macPad路线。
- 88功能源码来源仍bb005a7dfea749e26aae42e43ed2d43e83441dff；handover后文档提交计数可能超过88，不代表交付包换版本，不要重打相同包或改写已推送历史。`.diag`为本地ignored证据，换机器须另取必要证据。

## 4. 文档索引

| 文件 | 内容 |
|---|---|
| `docs/AGENT-SUPER-HANDOVER.md` | 完整手册（准则/项目地图/踩坑/检查表） |
| `docs/APPLE-SERVICES-SUPER-HANDOVER-20261223.md` | 当前303实机与Apple服务自足handover、余项、构建/交付/回滚命令 |
| `docs/VM-crash-fix-and-build-notes.md` | VM 崩溃修复（PG mappedAddressForOffset）+ macOS15 构建坑（a2sb 缓存必须、chained fixups、llvm-objdump、-ld_classic） |
| `docs/VMGPU-REFERENCE.md` | 黄金基线用法：`__text` 逐字节比对 / UUID / CDHash 核对 |
| `docs/VMGPU-cdhash.tsv` | 基线 UUID/CDHash 清单 |
| `docs/PERIPHERAL-PASSTHROUGH-AUDIT.md` | 外设直通盘点（本轮产出） |
| `docs/SOURCE-AUDIT-REPORT.md` | vz/ 全源码逐行静态审计（架构地图/hook 全表/USB 状态机/entitlement/风险清单） |
| `docs/GPU-NATIVE-RESEARCH.md` | GPU 主线研究记录（本轮起持续更新） |
| `docs/ACCOUNT-NETWORK-INTEGRATION-20261111.md` | 最新账户、热点、身份界面与netsflex整合及验收边界 |
| `docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md` | 媒体placeholder / 对应IDMS查找反汇编与旧结论纠正 |
| `docs/APPLE-MEDIA-INDEPENDENT-IMPLEMENTATION.md` | 缺群友基础包时的自主实现路线与验收闸门 |
| `docs/WORKLOG.md` | 逐条进度日志（压缩后先读它） |
| `.diag/` | 本机取证暂存（gitignored，不入库） |

## 5. 构建/验证命令

```bash
cd ~/Desktop/VirtualMacOniPad/VirtualMac
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
./setup.sh --non-interactive --skip-dependencies --xcode /Applications/Xcode.app   # 全量
bash scripts/build-frameworks.sh && bash scripts/build-ipad-deb.sh                # 重建+打包
VZ_SKIP_REBUILD=1 VZ_PACKAGE_VERSION="2:1.2.3+608.vmfixN" bash scripts/build-ipad-deb.sh  # 仅打包
# 忠实性：__text 逐字节比对（脚本见 docs/VMGPU-REFERENCE.md §3.1）
# 修复入包验证：dpkg-deb -x 后 strings | grep -E "VirtualMacPGFifoUnmappedRange|refusing unmapped"
# trustcache：ldid -h <dylib> vs var/jb/usr/share/VirtualMac/trustcache.txt
```

### Godot 粒子 shader 回归验证

```bash
clang -fobjc-arc -fblocks -Wall -Wextra -Werror -DGL_SILENCE_DEPRECATION \
  -framework CoreFoundation -framework Foundation -framework IOKit \
  -framework Metal -framework OpenGL \
  VirtualMac/scripts/tests/opengl-particle-shader-test.m -o /tmp/opengl-particle-shader-test
/tmp/opengl-particle-shader-test
bash VirtualMac/scripts/development/build-opengl-guest-compat.sh
```

GL 回归必须显式加载目标 guest shim，且日志确认 `Apple Paravirtual device`，不能将 `Apple Software Renderer` 当 GPU 成功；GPU 测试串行，保留 PNG 读回和 shader/error 日志。尚未安装的测试库不要写进全局 launchctl 环境。

### deviceInfo CPU回归验证

```bash
clang -Wall -Wextra -Werror -fsanitize=address,undefined VirtualMac/scripts/tests/deviceinfo-reply-test.c -o /tmp/virtualmac-deviceinfo-reply-test
/tmp/virtualmac-deviceinfo-reply-test
clang -fobjc-arc -fblocks -Wall -Wextra -Werror -framework Foundation -framework Metal VirtualMac/scripts/tests/deviceinfo-profile-test.m -o /tmp/virtualmac-deviceinfo-profile-test
/tmp/virtualmac-deviceinfo-profile-test
clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation VirtualMac/scripts/tests/deviceinfo-policy-test.m -o /tmp/virtualmac-deviceinfo-policy-test
/tmp/virtualmac-deviceinfo-policy-test
```

> 最高优先级：**用户当下指令 > 代码/配置 > 文档/记忆**。发现文档与现实不符 → 以证据为准并更新文档。

## 4. SEP 桥 / 客机操作硬教训（2026-10-22，务必先读）

- **本 CLI 就跑在客机里**。客机侧一切操作 = 本地命令 + `echo <密码> | sudo -S`（密码问用户，勿写文件）。**永远不需要为了执行客机命令去注入 iPad 进程**——之前为这目的搭的 opainject→App 通道多次把 VM 弄崩，属红线。
- **禁止 opainject/注入任何运行中进程**（App、VirtualMachine.xpc、akd、ReportCrash）——已实测：注入 App 会连带杀死 VM xpc 实例（客机重启），fd 枚举扫到 guarded fd 直接 SIGGUARD 杀进程。客机侧用本地 shell；iPad 侧 akd 例外已授权（watchdog+opainject 流程），但也要走"先 kickstart 再注入"的既定流程。
- **dylib 部署必须 fresh inode**：`rm 旧文件` 再放新文件。`cp`/scp 同 inode 覆写已被 mmap 的 dylib → 内核缓存 `cs_mtime != mtime` → `tainted:1` → 所有加载者 page-fault 被 SIGKILL（客机和 iPad 两侧都踩过，伪装成"哪项 env 都有罪"的假阳性）。
- **launchd 域 env 的 DYLD_INSERT_LIBRARIES 指向坏文件 = 全域 spawn 死**：iPad `user/501` 域曾残留 `/var/jb/sepinject.dylib`，全部 user daemon `OS_REASON_CODESIGNING` 循环；客机同理。排障 spawn 暴毙先 `launchctl print <domain> | grep -A3 environment`，再 `pgrep -x`（不要 `-fl`，自己的命令行会假阳性）。
- **iPad akd 是 on-demand**：无请求即 idle-exit。唤醒 `/var/jb/usr/bin/launchctl kickstart user/501/com.apple.akd`（rootless 下 `/bin/launchctl` 不存在）；`gui/501`、`system/` 为备选域。多实例去重用 ObjC 类名占用（`objc_allocateClassPair("VMSepBridgeMarker")`）——`bootstrap_check_in` 在 akd 沙盒内被拒。
- **`launchctl setenv` 不持久**：客机重启后 env 全丢，需重新执行 setup（`curl http://192.168.64.1:18445/setup.sh | sudo sh`）或把它做成 LaunchDaemon。诊断清理时同步检查 `/private/var/tmp/*.dylib`——App 启动会 dlopen 该路径，残留坏 dylib 会让 App 循环闪退。
- **客机 akd 连崩退避**：连崩 ~10+ 次后 launchd exponential throttling → "spawn scheduled" 不起、登录页空白；`kickstart -k` 会挂起等退避。**重置**：`sudo launchctl bootout gui/501/com.apple.akd && sudo launchctl bootstrap gui/501 /System/Library/LaunchAgents/com.apple.akd.plist`。
- **桥代码自身会崩 akd（已踩 2 次）**：①`%@` 格式化 `const char*`(.UTF8String)→SIGTRAP——ObjC 格式串里 C 字符串一律用 `%s`；②fanout completion 写成 `^(NSArray *a,…)` 但 `sepInvokeCompletion` 传的是解包结果对象本身（NSData）→ unrecognized selector EXC_BAD_ACCESS。桥代码改动后先看 `~/Library/Logs/DiagnosticReports/akd-*.ips` 排除自伤再查远端。
- 桥源码入仓库：`VirtualMac/vz/guest/sepinject.m`（iPad 侧注入件）、`VirtualMac/vz/guest/sepbridge-helper.m`（iPad 常驻转发器）、`SEPBridgeCompat.m`（客机注入件）。工作日志 `docs/WORKLOG.md`。

### 2026-10-24 00:45 突破：VM 内 Apple Account 登录成功（真实 iPad SEP）

- **结果**：克隆机 `Sequoia-SerialAux.bundle` 已登录 iCloud（`hejiajie9527@gmail.com` / Cisco He，DSID 10118378221，Services active）；iPad 弹授权窗、iPhone 要求密码 = 真实 2FA。原机 `Sequoia.bundle` 未动。
- **关键**：`DeviceIdentityIsSupported()` 的 VM 分支要求宿主密钥（iPadOS 无），但该判断只是本地 `sysctlbyname("kern.hv_vmm_present")==1`。在 akd 内 interpose `sysctlbyname` 对该 key 返回 0（env `VM_SEP_FAKE_NONVM=1`）→ AuthKit 走真机 BAA 路径 → 既有 SEP 桥（anisette/AKAttestationSigner）用 iPad 真 SEP 完成认证。
- **不是伪造**：证书/签名/2FA 都是真的；改的是本地“是否 VM”判断。属 diagnostic 级 interpose，env 门控、代码注释标注、可回滚（unset env + kill akd）。
- **稳定配方**：`DYLD_INSERT_LIBRARIES`（OpenGLPVGCompat+AppleAccountSignInCompat+SEPBridgeCompat）+ `VM_SEP_BRIDGE=1` + `VM_SEP_FAKE_NONVM=1` + `SEPIdentityBridge=true`；克隆身份 = 宿主侧 `_machineIdentifierWithSerialNumber:` 生成（`{ECID, SerialNumber:"R9D3WPY7T5", DisableECIDChecks:true}`）+ **复制原 AuxiliaryStorage**（新建会黑屏）。
- **开机自恢复**：`/Library/LaunchDaemons/com.vm.sepbridge.autoapply.plist` + `/Library/VirtualMac/apply-sep-bridge.sh`（等 console 用户 → setenv → kickstart akd），日志 `/var/log/sepbridge-autostart.log`。源码在 `VirtualMac/vz/guest/`。
- **完整复盘**（为什么先判死路、错在哪、死胡同清单、验证与回滚）：`docs/VM-APPLE-ID-BREAKTHROUGH.md`。
- **已知环境限制**：VM 经 iPad 热点 NAT，热点抖动会断网；账户只在克隆盘；App Store/查找/Apple Pay 按 Apple 文档在 VM 中仍不可用。
