# App Store / Music / TV 账户审计：IDMS 关联与本地占位账户

> 2026-11-12；实际客机 macOS 15.6.1 / 24G90。只读取证，不登录、不调用 SDK 账户认证、不编辑账户库、不注入或重启进程。
> 本机证据：`.diag/20261112-media-readonly/`；上游现场摘要：`.diag/20261111-account-build/guest-readonly-status.json`。

> **2026-11-14 实机更新**：281 启用独立身份并由用户完成真实 iPad 2FA 后，Octagon=`Ready`、CKKS **23/23 ready**。本次 App Store 正常 UI 已把密码送到 akd；失败发生于 accountsd 的 **Store type2 Anisette/ADI** 路径，见 §8。旧“密码被 UI 丢失”不适用于这次现场。

## 结论与纠正

**当前两条媒体账户均为未登录的本地占位账户。旧日志中的 `Security level check failed to find IDMS account` 是“给当前输入账户寻找对应 IDMS 账户失败”的分支，不能据此认定 VM 缺 SEP/FairPlay，或直接判定媒体登录不可实现。**

本次确认的是账户状态和该日志的代码含义；**实际登录失败根因仍待新的正常 UI 尝试取证**。近期 `log show` 被 sandbox 拒绝，未获得这次现场的认证错误链。当前占位账户缺少已登录身份，可能只是登录尚未完成的结果，不能反过来证明它就是登录失败的起点。

| 旧记录 | 本次证据与适用范围 |
|---|---|
| “iTunesStore 从未建行” | 已过时：production / sandbox 各有一行，均 `active=0 / authenticated=0 / isLocalAccount=true`。 |
| “找不到 IDMS”说明全库无 IDMS | 不成立：IDMS 行存在且 `active=1 / authenticated=1`；AMS 查找的是与输入账户相对应的 IDMS。 |
| `ZCREDENTIALTYPE=NULL` 证明没 token | 证据不足：当前 IDMS 的该字段也为 NULL；SQL 元数据不能代替 Keychain 或 AuthKit 实际凭据状态。 |
| 这条错误已证明 VM/FairPlay 硬限制 | 撤回该根因推断：分支在 IDMS 关联失败时直接返回 0，还未进入 `securityLevelForAccount:`。 |
| 客机 akd 没有媒体 entitlements | 当前原生 akd 已有 `applemediaservices`、`appstorecomponents`、`accounts.allaccounts`、`accounts.idms.fullaccess`；仍需按实际调用进程核查权限。 |
| 独立 ADI 的 CloudKit 成功证明媒体已通 | 不成立：双端 Octagon/CKKS 改善与媒体登录验收是不同结果。 |

Apple 的 VM 服务限制、FairPlay、DRM、订阅与地区要求仍可能影响后续功能；本轮没有测到这些路径，也没有证明它们不存在。

## 1. 当前账户：只输出类型、布尔、长度

读取方式：SQLite URI `mode=ro`，连接内 `PRAGMA query_only=ON`。未读取或输出密码、令牌内容、账号名、DSID 值或账户 UUID 值。

| 类型 | 行数 | active / authenticated | supportsAuth | 账户 credentialType / authType | identifier 长度 | username 长度 | isLocalAccount |
|---|---:|---|---:|---|---:|---:|---|
| `com.apple.account.idms` | 1 | 1 / 1 | 0 | NULL / NULL | 36 | 22 | 未查询 |
| `com.apple.account.iTunesStore` | 1 | 0 / 0 | 1 | NULL / NULL | 36 | 5 | **true** |
| `com.apple.account.iTunesStore.sandbox` | 1 | 0 / 0 | 1 | NULL / NULL | 36 | 5 | **true** |

- IDMS 的**账户类型默认 credentialType** 为 `token`；两个媒体类型默认 `password`。类型默认值不是已取得凭据的证明。
- 两条媒体账户的 username 与 IDMS username，精确比较和大小写归一化比较均 **false**；账户 identifier 相等比较也是 false。AMS 的实际匹配逻辑不使用账户 UUID，见 §3。
- 三类账户的 `ZCREDENTIALITEM` 均为 **0 行**。这个结果同样不能单独证明 Keychain 无 token。
- `ZPARENTACCOUNT` 未建立媒体→IDMS 关系；但下述 AMS 方法也不是按 parent FK 查找。

| 类型 | properties 总数 | key 含 dsid | key 含 security | key 含 auth |
|---|---:|---:|---:|---:|
| IDMS | 55 | 2 | 1 | 6 |
| iTunesStore | 6 | 0 | 0 | 0 |
| iTunesStore.sandbox | 2 | 0 | 0 | 0 |

仅对已经由静态代码确认的 `isLocalAccount` property 解包布尔：两个账户均为 true，归档长度均 **138 bytes**。没有解包 DSID、altDSID 或 token 内容。

完整受限聚合：`.diag/20261112-media-readonly/metadata.json`；可复验脚本：同目录 `collect-metadata.py`。脚本只输出类型、flags、长度、相等布尔及已知 credential 类型。

## 2. 日志字符串归属与精确分支

当前 guest DSC 搜索命令与逐字结果：

```sh
VirtualMac/build/toolchain/bin/ipsw dyld str \
  /System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e \
  'Security level check failed to find IDMS account'
```

```text
0x19d4e107f: "%{public}@: Security level check failed to find IDMS account" image=AppleMediaServices
```

单独提取一个 image，未导出整个缓存、未占用 IDA：

```sh
VirtualMac/build/toolchain/bin/ipsw dyld extract \
  /System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e \
  AppleMediaServices --objc --output .diag/20261112-media-readonly/dsc
```

产物 `AppleMediaServices`：**12,732,400 bytes**；SHA256：
`00dcf5e2c3b8ac472de51ada1130aa6ce3c2a629d4bdbee839e1e7dc59031cbb`。

`-[ACAccount(AppleMediaServices) ams_securityLevel]` 起点 **0x19d180ca4**，关键逐字指令：

```text
19d180cd8  bl  _objc_msgSend$ams_sharedAccountStore
19d180ce8  mov x2, x20                         ; self 作为查询输入
19d180cec  bl  _objc_msgSend$ams_IDMSAccountForAccount:
19d180cf8  mov x19, x0
19d180d04  cbz x19, 0x19d180d38                ; 找不到对应 IDMS
...
19d180d20  mov x2, x19
19d180d24  bl  _objc_msgSend$securityLevelForAccount:
...
19d180dac  add x3, x3, #0x7f                  ; 上述日志 format
19d180dc0  bl  __os_log_impl
19d180dd4  mov x20, #0x0                      ; 缺对应账户分支返回 0
```

因此“Security level check failed”不是已经执行安全等级查询并被拒绝；在这条日志对应的分支里，**对应 IDMS 账户仍是 nil**。不要改返回值、伪造等级或全局旁路检查。

证据文件：`security-level.txt`。复验可使用 Xcode/CLT 的 `llvm-objdump --disassemble --start-address=0x19d180ca4 --stop-address=0x19d180e14`；所有地址为该 guest 缓存的未 slide 地址，不可当运行中函数指针使用。

## 3. AMS 如何寻找“对应的 IDMS”

| 原生方法 | 未 slide 地址 | 行为 |
|---|---|---|
| `ams_IDMSAccountForAccount:` | `0x19d18d21c` | 将目标 type 设为 IDMS，转给下一个方法。 |
| `_correspondingAccountWithAccountTypeIdentifier:forAccount:` | `0x19d18ff74` | 输入 type 已相同则直接返回输入；否则取 altDSID、DSID、username 做关联。 |
| `ams_accountWithAltDSID:DSID:username:accountTypeIdentifier:` | `0x19d18bd3c` | 查询目标 type 的可见账户，再选第一个匹配者。 |
| 上述匹配 block | `0x19d18bfdc` | altDSID 字符串相等 **或** DSID 数字相等 **或** username 精确字符串相等。 |

关联调用逐字证据：

```text
19d190014  bl  _objc_msgSend$ams_altDSID
19d190028  bl  _objc_msgSend$ams_DSID
19d19003c  bl  _objc_msgSend$username
19d190050  mov x2, x23                       ; altDSID
19d190054  mov x3, x24                       ; DSID
19d190058  mov x4, x25                       ; username
19d19005c  mov x5, x19                       ; 目标 account type
19d190060  bl  _objc_msgSend$ams_accountWithAltDSID:DSID:username:accountTypeIdentifier:
```

过滤和匹配逐字证据：

```text
19d18bdb4  mov w3, #0x1
19d18bdb8  bl  _objc_msgSend$_ams_accountsWithAccountTypeIdentifier:options:error:
19d18be48  bl  _objc_msgSend$ams_firstObjectPassingTest:
...
19d18c004  bl  _objc_msgSend$ams_altDSID
19d18c018  bl  _objc_msgSend$isEqualToString:
19d18c020  mov w21, #0x1                     ; 命中即 true
...
19d18c034  bl  _objc_msgSend$ams_DSID
19d18c048  bl  _objc_msgSend$isEqualToNumber:
...
19d18c05c  bl  _objc_msgSend$username
19d18c070  bl  _objc_msgSend$isEqualToString:
```

`options=1` 的完整语义、AMS 进程中 Accounts 的权限/可见性仍待确认。SQLite“有一行”不保证该进程通过该 API 能读到它。旧 `accountsWithAccountType:` 探针也不能直接替代这个实际调用的参数/结果取证。

证据文件：`corresponding-account.txt`、`matching-and-predicate.txt`。

## 4. 为什么当前两行是 local placeholder

`-[ACAccount(AppleMediaServices) ams_isLocalAccount]` 位于 **0x19cceb110**：先检查 iTunes 账户类型，再读取 `_AMSAccountPropertyIsLocalAccountKey`；另有账户 identifier 常量回退分支。

```text
19cceb124  bl  _objc_msgSend$ams_isiTunesAccount
19cceb12c  adrp x8, 0x1e8aff000
19cceb130  ldr x2, [x8, #0x130]             ; _AMSAccountPropertyIsLocalAccountKey
19cceb138  bl  _objc_msgSend$_accountPropertyBooleanForKey:
19cceb140  mov w0, #0x1                     ; 布尔 true 时是 local account
```

当前 DSC 常量 **0x1e8aff130** 指向 CFString **0x1f1d50458**，静态内容逐字为 `isLocalAccount`。媒体 DSID 常量是 `dsid`；altDSID 常量是 `altDSID`。

据此查库并只解码该布尔，两个媒体账户均 **true**。AMS 还含 `_createLocaliTunesAccountForAccountType:`（**0x19d1901bc**）、`performCreateLocalAccountWithType:` 等路径，说明本地账户本身是框架正式支持的状态，不能把它冒充已登录账户。

证据：`local-account.txt` 与 `metadata.json`。本轮没有调用创建方法或改这些 flags。

## 5. 原生认证入口与权限：下一轮取证地图

当前 AMS image 中存在以下方法；只盘点符号，没有执行：

| 方法 | 地址 | 可用于定位哪一步 |
|---|---|---|
| `AMSAuthenticateTask initWithAccount:accountStore:options:bag:` | `0x19d1afaa8` | 媒体认证 task 的来源、account/options/bag。 |
| `AMSAuthenticateTask performAuthentication` | `0x19d1b040c` | 开始认证，而非只查询账户状态。 |
| `_accountForAuthenticationWithError:` | `0x19d1b0e40` | 为认证选择/准备哪条账户。 |
| `_createAuthKitUpdateTaskForAccount:` | `0x19d1b23d0` | 转入 AuthKit 更新流程。 |
| `_performAuthenticationUsingAccount:credentialSource:` | `0x19d1b5a58` | 真正的 credential source 路径。 |
| `_processAuthKitUpdateResult:error:` | `0x19d1b6104` | AuthKit 结果、错误如何向媒体层传播。 |
| `_finishWithVerifiedAccount:andAuthKitUpdateResult:` | `0x19d1b26e0` | 已验证账户的最终完成结果。 |
| `_signIntoOtherMediaTypeWithVerifiedAccount:authenticationResults:` | `0x19d1b3700` | App Store/Music/TV 之间的媒体类型处理。 |

`AMSAuthenticateOptions` 另有 `authenticationType`、`reason`、`mediaType`、`authKitData`、`presentingViewController` 等 getter/setter。仅知道 selector 存在，不能猜枚举值或任意驱动程序化认证。

通过 `/usr/bin/codesign -d --entitlements :- <系统 bundle/akd>` 只读核对：

| 客机原生进程 | 已确认相关 entitlements |
|---|---|
| App Store | `accounts.allaccounts`、`applemediaservices`、`authkit.client.internal`、`appstoreagent`、`appstorecomponents`、`commercekit.appstore` 等。 |
| Music / TV | `accounts.allaccounts`、`applemediaservices`、`authkit.client.internal/private`、Commerce 权限项。 |
| akd | `accounts.idms.fullaccess`、`accounts.allaccounts`、`authkit.client.internal`、`applemediaservices`、`appstorecomponents`。 |

这些是原生签名的权限，并不授权把任意工具伪装成这些客户端，也不证明媒体服务所有下游依赖可用。`amsengagementd` 的准确磁盘路径/签名尚未在本轮取到，不复用其他进程的 entitlement 推断。

上述四个目标均重新核对了 `Software Signing` / Apple 签名 Authority，均非 ad-hoc；`codesign --verify --strict` **4/4 exit0**。这排除了本轮把自签名工具的 entitlements 当成原生目标权限的错误。

## 6. 可测的下一步与数字闸门

1. **先验新包的身份传输与独立 ADI。** 验实际 Guest Tools build/签名、对应真实 iPad 地址、版本化 token 链路、akd 的真实 anisette/signature 返回；不能用“进程活着”或 SDK 单独成功代替。
2. **正常 UI 进行一次媒体登录对照。** 由用户在 App Store / Music / TV 中输入账号与密码，走正常 2FA。本轮没有尝试 Apple 密码。每次明确记录一个应用、一次点击、起止时刻，避免把后台日志误认为该次登录。
3. **点击前/结束后各采一次受限账户元数据。** local→非 local、active/authenticated、identifier 的内部匹配布尔及相关 property 的存在性可以比较；不输出原始身份和 token。账户 flags 单独变化仍不算登录成功。
4. **只读取这次 AMS/AuthKit 错误链。** 优先用户环境中的 `log show/stream`；本工具 sandbox 当前返回 **exit64 / sandbox denied**，没有新日志。若需要新增运行中 hook/注入，先按 AGENTS 红线处理，不默认授权。
5. **检查真实 API 关联结果。** 要区分 `_ams_accountsWithAccountTypeIdentifier:options:1:error:` 返回 0 行、返回 IDMS 但三条匹配均失败、已经匹配但 `securityLevelForAccount:` 返回低等级这三种状态。只有最后一种才研究实际安全等级依据。
6. **成功闸门**：正常 UI 明确显示已登录且能读取需要账户授权的服务内容；账户元数据和该次认证返回一致。分别验 App Store、Music、TV；单个服务通过不宣称三者全通。DRM播放、订阅、地区问题另计。

禁止把占位行直接改 active/authenticated、随意补 DSID、复用 iPad/SDK token 写系统账户、改 `ams_securityLevel` 返回常数或跳分支。任何实现必须来自已确认的原生认证流程，并保留真实失败与回滚能力。

## 7. 证据边界

- 本轮只读了当前用户账户库的受限元数据；未改 Keychain、账户库、个人身份文件或系统服务。
- 只提取当前 guest 的一个 AMS image，保存的是公开静态代码与脱敏聚合；`.diag` gitignored，换机器需另取或单独携带证据。
- 新 helper/独立 ADI 源码、组件离线测试和构建结果，不代表当前运行的旧库已切换，也不代表媒体 UI 已通过。
- `docs/VM-APPLE-ID-REVIVAL-HANDOFF.md` 和 WORKLOG 的 2026-10-24 条目是历史现场：其中“从未建行”“已证明 VM 安全限制”的推断不能覆盖本次新证据。

## 8. 2026-11-14：iCloud 信任恢复，App Store 卡在 Store ADI

### 8.1 真正成功的部分

用户在281启用 Apple Services profile、准备独立身份并使用正常 iCloud UI 登录，iPad 完成真实 2FA。**16:36:41** 只读系统命令结果：

| 项目 | 真实结果 |
|---|---|
| `otctl status --json` | `Ready`，self included=true / excluded=false，RenewCredentials=false |
| `ckksctl status --json` | **23 个 view 全部 ready** |
| CloudKit account tracker | `Available / hasValidCredentials=true / accountAccessAuthorization=Yes` |
| 媒体账户 | production/sandbox 仍 `isLocalAccount=true / active=0 / authenticated=0` |

证据：`.diag/20261114-media-live/icloud-after-success/`。当前桥日志179次 `independent-anisette` 均 `ok=1 / code=0`，这证明独立 **GrandSlam** Anisette路径正常；不能当 Store ADI 或媒体登录成功。

### 8.2 正常 UI 已传密码：旧密码丢失结论撤回

主 Agent 获取的正确点击窗口显示，两次 App Store 认证中 akd 分别记录：

```text
16:27:15.727245  Successfully obtained password. Time for SRP auth.
16:28:30.086053  Successfully obtained password. Time for SRP auth.
```

AuthKit remote流程 `Error=0` 完成，随后 accountsd 的 `AMSVerifyCredentialsTask` 失败。不能继续用旧10/24的 `_password` staging、全局密码补位或 UI VM分支绕过修这次错误。

本轮独立提取当前 `AuthKitUI`（**2,066,648 bytes**，SHA256 `097513012b0a685c5614dd5f6fc0e27f4109541e4506d184749d7fcac790c8fd`），确认旧日志字符串 **0x19a718867** 有三个普通 UI 错误/密码请求调用点：

- `AKAppleIDAuthenticationiCloudPrefPaneContext presentLoginAlertWithError:...`，0x19a6cde38。
- `AKInAppAuthenticationMacOSUIProvider presentLoginAlertWithError:...`，0x19a6e5604。
- `AKAppleIDAuthenticationInAppContext presentBasicLoginUIWithCompletion:` 的block，0x19a6e93c4。

第三处在 username非空且 `_passwordDelegate`存在时打印该提示，然后 **0x19a6e9518** 调 `context:needsPasswordWithCompletion:` 请求客户端提供真实密码；它不是“密码已被吞”的证明。此次日志随后成功取得密码，符合正常delegate完成链。

AuthKitUI唯一定位到的 `sysctlbyname` 调用取的是 `hw.model`（0x19a694fe8）；上述密码分支未见 `kern.hv_vmm_present` 判定。不能假定把 UI伪装非VM就能修复。

### 8.3 正确的失败窗口与 type2

一开始的16:32–16:36四分钟窗口只有周期性未个性化请求，**没有本次认证阶段**；周期bag `AMSErrorDomain=204` 不能当登录根因。改为准确的16:27–16:29 accountsd窗口后取得：

```text
16:27:48.294583  Fetching anisette headers for type: 2
16:27:48.295111  Failed to generate Anisette (type: 2) headers. error = -45061
16:27:49.071041  Performing provisioning. type: 2
16:27:49.079681  Failed to generate Anisette (type: 2) headers. error = -45061
16:27:49.337023  Anisette provisioning did not provide keybag data
16:27:49.337946  Provisioning failed. Error = { Error domain=AMSErrorDomain, code=307 }
16:27:49.342575  AMSVerifyCredentialsTask: The authentication finished. result = (null)
```

第二次16:29:02再次复现同一 type2/-45061/307序列。主 Agent的更完整捕获确认：`/auth/v1/native` HTTP200 → anisette SP action type2 → `/auth/v1/otp/1.5/finish` HTTP200 → 本地provision处理失败 → App Store AMS100含307。账号/nonce/token原始数据不输出。

证据：`.diag/20261114-media-live/ams-verify-window-raw.json`（**0600**，190行，仅指定accountsd、准确2m10s窗口）、`ams-verify-sanitized.json`、`store-adi-evidence-sanitized.json`。原始日志可能有个人材料，只保留本地ignored、不得入库。

### 8.4 静态证据：type2使用 Store slot 与 AMD头

`+[AMSAnisette _accountIDForType:account:]`，**0x19cd02638**：

```text
19cd02638  cmp x2, #0x2
19cd0263c  b.ne 0x19cd02648
19cd02640  mov x0, #-0x1
19cd02644  ret
```

type2用 **-1全局Store slot**；其他type才取账户 `ams_DSID`。`_headersForRequest:account:type:`（0x19cd02204）把该slot交给AMS内部混淆C函数 `_qi864985u0`（0x19cf4ad6c）取MID/OTP；成功时 type2分别选择：

- `_AMSHTTPHeaderXAppleAMDM`（0x1e8b01800）：`X-Apple-AMD-M`。
- `_AMSHTTPHeaderXAppleAMD`（0x1e8b017e8）：`X-Apple-AMD`。

它与当前provider产生的 `X-Apple-I-MD-M / X-Apple-I-MD` **不是同一profile**。现有provider也只保存 `identity.json / adi.pb` 的GrandSlam状态，未建立Store profile。这足以解释为何iCloud能通过而媒体仍走原生缺失ADI，但具体适配还须验证协议/ABI。

### 8.5 `keybag` 警告不是独立的致命闸门

`AMSAnisetteProvisionTask _processFinishProvisioningResult:sessionID:error:`，**0x19d1a7298**，依次读取静态字段：

| 字段 | CFString地址 | 检查 |
|---|---|---|
| `transportKey` | 0x1f1d508d8 | 必须是NSString |
| `keybag` | 0x1f1d50898 | 有NSData且非空才导入；缺失会记录警告但继续 |
| `settingInfo` | 0x1f1d508b8 | 必须是NSString |

transportKey/settingInfo缺失或类型错误→307；keybag缺失的分支在记录 `did not provide keybag data` 后仍继续base64解码并于 **0x19d1a7610** 调内部 `_uv5t6nhkui`（0x19cf64fec）结束ADI provisioning。该函数返回非0又产生307。

因此不能直接把“missing keybag”当唯一根因，不能填零keybag或return成功。应继续区分：**服务器返回的两个必需字段是否齐全**，以及**与原生Store start-session匹配的finish是否成功**。当前日志只给307，没有完整underlying错误对象；具体 `_uv5t6nhkui` 内部返回值仍待新的受限取证。

### 8.6 SDK能提供的协议及必须补齐的整合

库已有真正Store协议：`ProvisioningSession(challenge, hardware20, seconds, ProfileKind::store)`；其源码 `src/adi/core.cpp` 将profile设为 **-1、type2**。`src/client/store.cpp` 使用独立Store identity（GUID/random deviceID/hardware20），从服务拿SPIM，生成clientData，以 `transportKey / settingInfo`完成并持久化 Store `adi.pb`，输出 `X-Apple-AMD-M / X-Apple-AMD`。不借用iPadMID，也不调用账户登录。

但不能直接给现有provider加 `aauth_client_store_provision` 就称系统媒体修完：

- `Client::provision_store()` 默认选择 `StoreProtocol::android_music`；Mac应显式选择 `AAUTH_STORE_MACOS_ACCOUNTS=1` 的 `aauth_store_client_create` 或更低层 Store ProvisioningSession适配，具体参数按已验证协议。
- SDK高层StoreClient自己执行HTTP并保存profile，**不会自动安装到AMS原生slot-1，也不接管当前AMS的start/finish session**。单独成功生成AMD头或SDK登录会话，不代表系统App Store通过。
- 当前native provider的endpoint白名单只有GSA3path、总3次请求，快照保存只支持两文件。Store新增必须使用独立安全状态、允许明确bag/provisioning端点与预算，不扩大到账户登录API、不触碰既有iCloudADI。
- 对原生AMS可行的研究方向是精确type2适配到独立Store profile：保留正常UI密码、真实认证HTTP与SP/finish消息，正确管理start-session、frame/error及原始响应的必需字段。混淆C函数不能猜ABI；ObjC挂钩也须核方法encoding、并发和内存寿命。
- 完成前需要验证真实AMD生成、完整SP/finish回合及随后原生 `AMSVerifyCredentialsTask`成功；不能把关闭安全检查、移除必要字段或nil completion作为修复。

本轮没有写任何账户/Keychain/Store身份，没有修改原生进程或注入，没有执行SDKStore登录。下一施工仍须按源码和新的端到端取证推进。

## 9. Store provisioning 三方法：真实输入、请求与会话生命周期

> 2026-11-14 后续只读反汇编；主 Agent 已动态核对以下三个 ObjC ABI。此节是接线规格，不是已经成功的媒体补丁。

| 方法 | 起点 | 当前 guest type encoding |
|---|---|---|
| `_startProvisioningWithOutputSessionID:error:` | `0x19d1a778c` | `@32@0:8^I16^@24` |
| `_createFinishProvisioningRequestWithClientData:error:` | `0x19d1a6c70` | `@32@0:8@16^@24` |
| `_processFinishProvisioningResult:sessionID:error:` | `0x19d1a7298` | `B36@0:8@16I24^@28` |

### 9.1 start 的 self.data 是 NSData challenge，不是 spim 字典

`NSHTTPURLResponse ams_actionDataV1_5`（0x19d3d4dc0）读取 response header `X-Apple-AMD-Data`，用 `initWithBase64EncodedString:options:0`解码为NSData。SP action将这份actionData原样传给 `AMSAnisetteProvisionTask initWithData:type:account:bag:`（0x19d1a65f8）；后者保存data/type/account/bag。

因此type2适配的challenge输入应是 **task.data的原始bytes**，不要把它当JSON/plist去找`spim`字段，也不要自己重新向GSA获取另一份challenge覆盖本回合。

原生start的外层已确定寄存器契约：

```text
19d1a781c  bl  _objc_msgSend$_accountIDForType:account:  ; type2 -> -1
...
19d1a784c  bl  _objc_msgSend$bytes
19d1a7868  bl  _objc_msgSend$length
19d1a786c  mov x2, x0                   ; challenge length
19d1a7870  add x3, sp, #0x10            ; clientData output pointer
19d1a7874  add x4, sp, #0xc             ; clientData output uint32 length
19d1a7878  mov x0, x22                 ; account/profile slot, type2=-1
19d1a787c  mov x1, x24                 ; challenge bytes
19d1a7880  mov x5, x20                 ; caller's uint32 sessionID output
19d1a7884  bl  _rsegvyrt87
```

成功时 **0x19d1a799c** `NSData initWithBytes:length:`复制clientData；**0x19d1a79ac** `_jk24uiwqrg(clientPtr)`释放原C缓冲。失败将原native status包装为AMS307。已知的是外层调用契约，内部混淆C实现仍未完整解析，不能仅据上述寄存器直接hook其全部语义。

### 9.2 原生 createFinish 可以保留真实网络编码

外层创建带原account/bag的AMS encoder，`requestEncoding=2`、`dialogOptions=1`，随后构建：

```text
clientData = base64(input NSData)
guid       = AMSDevice.deviceGUID
```

type2在 **0x19d1a7010** 选bag key **`amd-finish-provisioning`**，调用 `requestWithMethod:bagURL:parameters:`（method枚举4）并等待 `resultWithError:`。type1才加入 `keybagSyncDataWithAccountID:transactionType:error:` 与DSID并使用 `md-finish-provisioning`；不要把type1分支扩大到type2。

如果独立StoreSDK使用自己的GUID，则HTTP参数GUID必须与该Store state一致；不能让SDK以A身份生成challenge/clientData而原encoder发送B身份GUID。可以仅在已识别type2回合精确提供一致GUID，保留原URL、HTTP编码、account、server验证和错误通道。

### 9.3 finish 接收 AMSURLResult，不是直接NSDictionary

`_processFinishProvisioningResult:sessionID:error:` 先调用参数的 **`object`**（0x19d1a72dc），再验证该object为NSDictionary并取 `transportKey / keybag / settingInfo`。替换方法不能直接对最外层参数下标。

- transportKey、settingInfo是base64 **NSString**，解码后传真实SDKfinish；trust key必须16bytes、PTM长度/认证必须由SDK验证。
- keybag有NSData且非空才按原生导入逻辑处理；缺失保持原框架支持的警告语义，不填零、不改分支。下游DRM依赖尚未验收。
- 原finish在 **0x19d1a7610** 调 `_uv5t6nhkui(sessionID, settingInfo.bytes, settingInfo.length, transportKey.bytes, transportKey.length)`，非0status生成真实AMS307。

### 9.4 cleanup 不能遗漏或交给错误的会话域

原 `performProvisioning` block（0x19d1a67d4）完整执行：start → createFinish →真实HTTP → processFinish →释放session。**0x19d1a6994–0x19d1a699c** 在完成/失败共同路径读取uint32sessionID，非0时调用原 `_fy34trz2st(sessionID)`。

SDK opaque会话句柄不能直接转成原uint32 sessionID，否则原cleanup会把它交给错误会话域；也不能硬给1/0假装生命周期完整。若接管Store回合，必须明确自己的会话标识、task绑定、匹配检查、一次性完成及失败/取消清理方案，并保留可测的完整网络与AMSPromise错误语义。单替换start/finish而忽略perform的cleanup是不完整接线。

### 9.5 现有 C API 默认不是 Store

`c_api.h`里存在 `AAUTH_PROFILE_STORE=-1`枚举，但现有 **`aauth_provisioning_begin`没有profile/platform参数**。源码 `src/api/c_api.cpp:266` 实际构造：

```cpp
ProvisioningSession(view(challenge, size), fixed<20>(hardware), seconds, entropy)
```

这个构造函数在 `src/adi/core.cpp`委托默认Windows/GrandSlam实现。因此不能把`AAUTH_PROFILE_STORE`放进selector位置、换常数或不检查最终profile kind就当Store。

正确低层入口是已有C++重载：

```cpp
ProvisioningSession(challenge, hardware20, unix_seconds,
                    ProfileKind::store, ProvisioningEntropy::random());
```

如需C接口，新增显式Store wrapper必须真正调用该重载并保持原ABI/错误保护；或直接在ObjC++ provider使用 `core.hpp`。已有C API中 `aauth_provisioning_request`支持尺寸查询、`aauth_provisioning_finish`输入PTM与16byte trust key、profile import/export/MID/OTP各有caller-owned buffer与错误状态；不要改变buffer ownership。

Store state持久化需独立hardware20、GUID、deviceID、profile，安全原子写入且保留已有iCloudGrandSlam文件；`Profile.kind()==store`应成为明确闸门。OTP使用库 `time_counter`，不能以随意Unix秒作counter。

### 9.6 接线验收闸门

1. 离线fixture验证SP输入原bytes、clientData真实产生、Store profile kind、坏PTM/trust key失败、并发session隔离、取消/网络失败cleanup、replay拒绝及保存失败可回退。
2. 真实正常UI一次新SP回合：requestGUID与profile一致、finish必需字段齐、SDK验证完成、下一次原生AMS产生AMD头。日志只记录长度/阶段/status，不输出SPIM/PTM、trust key、AMD/MID或账户材料。
3. 原生AMSVerifyCredentialsTask成功且媒体UI显示登录，再确认账户local→非local、active/authenticated状态与授权服务读取。header adapter编译成功或SDKStore预配成功只证明组件；不能称AMS307已修。

证据新增：`.diag/20261114-media-live/ams-start-provisioning.txt`、`ams-create-finish-request.txt`、`ams-finish-provisioning.txt`，以及上述SDK源文件与固定commit源码。

## 10. 2026-12-20 恢复：Store adapter 的离线审阅结果

本轮新增 `AMSStoreCompat.m`，以完整type2 operation管理独立SDK会话，保留AMS原生请求编码/网络与真实finish结果，避免把SDK opaque handle交给原CoreADI cleanup。其源码接线不等于系统媒体登录成功，11/14的实机账户与日志只描述当时现场；本轮没有新账户或进程操作。

新增正式回归 `VirtualMac/scripts/tests/ams-store-compat-test.m` 与 `test-ams-store-compat.py` **直接编译实际生产源码**，使用本地authenticated-loopback provider协议fixture和假的AMS task/promise/session对象。fixture网络URL是 `.invalid`，不会连接Apple、提交账号密码、伪造Apple证书或运行系统账户认证。Provider的F=true是用于验证协议成功传播的fixture，应与真实SDK/Apple验证严格区分。

审阅前22项回归中6项失败，随后增加用户取消与边界验证，主Agent据证修复：

| 问题 | 修复后验收 |
|---|---|
| 并发image callback多次安装，original被自己的hook替换 | 32次并发安装，原始IMP不会自指；安装前先保存两个original。 |
| 仅支持plist请求，form body报code4 | 按原content type处理form；只替换GUID值，保留clientData及其他字段的原编码、重复与空字段。 |
| 原生Promise无界等待 | 使用已存在的 `resultWithTimeout:error:`；超时失败并取消provider handle。 |
| 非hex GUID与截断/布尔/小数sessionID可通过 | 拒绝错误GUID与非1–UINT32_MAX整数ID；不对无效handle发送可能别名化的取消。 |
| caller取消后仍执行F、可能发布profile | 在F前检查backingPromise取消状态；fixture观察J,C，无F。 |
| form GUID无等号触发NSRangeException | 返回受限错误并保持原请求，不抛异常。 |

最终 **28/28** 普通严格warnings回归通过，**28/28 ASan+UBSan**通过；`git diff --check`通过。覆盖：

- disabled与非type2走原生；type2失败不借用原生MID。
- XML/binary plist格式、原URL/query/method/headers/cookies/NSURLProtocol metadata、request policy不变；仅GUID/clientData对应正确，旧Content-Length移除。
- form编码GUID key、重复/空的无关字段、缺GUID/重复GUID/clientData拒绝且输入不变。
- 真实loopback J/F/C frame中challenge/clientData/trust/setting/session handle不变；F=false、错类型、断线都不能完成成功。
- native-create/network-error的错误domain/code保留；网络取消/超时、caller在网络开始后取消，缺finish字段/错误response类型均fail-closed并取消handle。
- provider对replayed handle返回失败时正确传播；不执行原生perform，因此不把SDK handle交给原CoreADI清理。

复验命令：

```sh
python3 VirtualMac/scripts/tests/test-ams-store-compat.py
VM_STORE_TEST_SANITIZERS=address,undefined \
  python3 VirtualMac/scripts/tests/test-ams-store-compat.py
```

**仍待验证**：当前系统实际native request body的具体格式、每个原生Promise/AMSURLSession selector ABI、SDK对真正server challenge/finish的认证结果、原生AMSVerifyCredentialsTask成功及App Store/Music/TV正常UI分别登录。取消测试确认的是F发出前的门控，不能声称可撤销已经发送并提交的finish。离线fake AMSURLSession也不能证明Apple TLS/DRM/Keybag路径已通过。

群友备份仍只证明独立GrandSlam ADI改善iCloud/CloudKit/Octagon/CKKS；它没有系统媒体登录成功证据。此次Store实现属于针对11/14新type2/-45061/307证据的后续工作，不把群友SDKStore APIs或组件签名通过当成系统登录成果。
