# Apple 媒体服务（App Store / Music / TV）全量研判与技术路线决策（2026-12-24）

> **目的**：完整阅读外部参考包 `/Users/ciscohe/Desktop/VirtualMac-账号修复源码与说明-20261111.2` 的全部文档与源码，并结合 build 303（`303-89ef3f455a6ddb8e`）实机两轮 App Store 登录日志与 macOS 15.6.1（`24G90`）媒体栈只读取证，给出各条技术路线的真实上限、硬边界与可执行下一步，供唤醒后决策。
>
> **本次操作边界**：全程只读取证与文档整理；未改任何源码、未重打 303、未重启系统守护进程、未注入运行中进程、未修改账号/Keychain/独立身份/VM 盘，未重试曾被自动审批拒绝的 `adid` 深层解码，未触碰任何 FairPlay DRM 绕过或 AMFI/LV 弱化。

---

## 1. 先给结论

1. **群友参考包 `20261111.2` 已 100% 审阅完毕（210/210 文件核对）**：它**只解决 iCloud / GrandSlam（`akd`）独立 ADI**，不含任何 App Store / Music / TV / `accountsd` / `AMSAnisette` type 2 / `X-Apple-AMD` / `adid` 修复。本仓库现有原生 C++ `independent-identity-provider` 已在能力与安全性上全面超越它。
2. **build 303 核心机理（通过 LV=0 caller 经 `options.HTTPHeaders` 向 `accountsd` 透传 `X-Apple-AMD*`）经静态+实机双证确认可行**：
   - `AMSAccountAuthenticationPlugin` 先调用 `requestWithMethod:`（实机日志证实 type-2 `-45061` **非致命**，且 Mescal SAP1 只签请求体并正常工作），**之后**才在 `thenWithBlock:` 遍历 `options.HTTPHeaders` 写入最终 `/auth/v1/native` POST。
   - build 303 两轮测试未触发，**原因不是通道失效**，而是「App Store 侧栏直接点登录」完全留在 LV=1 的 `App Store.app` 进程内，根本没经过 `storeuid`。
3. **新发现两个直接影响落地的关键事实**：
   - **`guid` 不一致（实测证实）**：`accountsd` 在 `/auth/v1/native` body 中发送 `[AMSDevice deviceGUID]`（12 位大写 hex），而 `store/identity.json["guid"]` 是 `apple-auth` 随机生成的另一组 12 位大写 hex（`EXACT_MATCH=False`、`CASE_INSENSITIVE_MATCH=False`）。服务端是否跨校 `amd-finish-provisioning` 与 `/auth/v1/native` 的 `guid` 需在真实命中 LV=0 caller 时实测；如提前用 `[AMSDevice deviceGUID]` 播种 Store profile，可零侵入对齐。
   - **全栈 LV 分化决定真实上限（App Store ≠ Music/TV）**：
     - **`App Store` 生态**：`App Store.app`（LV=1）本体**不含** `X-Apple-AMD` / `com.apple.adid` / `kbsync` / `buyProduct` / `FairPlay`；购买、下载、更新、收据、账户弹窗任务位于 **LV=0 的 `appstoreagent`**（及 `storeuid`/`storekitagent`），走 `AppleMediaServices.framework`（可加载 `AMSStoreCompat.dylib`）。当前 `appstoreagent` / `amsaccountsd` / `amsengagementd` 仅带 2/4 库是因为开机时间早于 GuestTools 发布 4 库。
     - **`Music.app` / `TV.app` 生态**：本体 **LV=1（`0x12000`）** 且二进制内直接集成 `X-Apple-AMD*`、`com.apple.adid*`、`kbsync`、FairPlay DRM。在合规边界内（不弱化 AMFI/LV、不绕过 DRM）无法对本体注入或实现受保护流媒体播放。
4. **推荐的最小代价决策顺序**：
   - **第一步（零代码、零重编、2 分钟验证）**：直接在已装 build 303 上开启有界采集，未登录状态下在 `App Store.app` 点一次免费 App 的 **「获取（Get）」**（触发购买/安装路径而非侧栏「登录」），实测是否命中已在 `storeuid`（PID 1192）安装就绪的 303 hook，并一次性验证 Apple 服务端对 `X-Apple-AMD*` 与当前 `guid` 不一致的真实响应。
   - **第二步（按第一步结果二选一）**：详见 §6 决策矩阵（路线 A 推进系统 App Store LV=0 生态 vs 路线 B 独立 `AppStoreMacClient` 辅助工具 vs 路线 D 保留已通的 iCloud 并回归 GPU / 蜂窝热点主线）。

---

## 2. 群友参考包 `VirtualMac-账号修复源码与说明-20261111.2` 全量审阅结论

已逐一核阅目录内全部说明文档、脚本、`源码/桥接组件/*`、`源码/原始打包脚本/*`、`组件/IndependentIdentity/*` 与上游 `apple-auth`（commit `98c862f7bebc8283a9b87f1578e703f0765dc81d`，与本仓库 `VirtualMac/third-party/apple-auth/source` 源码一致），`SHA256SUMS.txt` 全量 210 项已核对。

| 维度 | `20261111.2` 实际内容 | 本仓库 build 303 现状 | 结论 |
|---|---|---|---|
| **核心解决的问题** | 仅 GrandSlam / AuthKit（`akd`）独立 ADI：`guest_vsock_broker.c` `'A'`/`'H'` 命令 + `native_anisette_27.m` 接管 `AKNativeAnisetteService` 与 `AKAppleIDSession` + Python `provider_payload.py` | 原生 C++ `independent-identity-provider.mm`（免 Python、`IOPlatformUUID+uid` 绑定、fail-closed）+ `SEPBridgeCompat.dylib`；实机 iCloud `Octagon Ready` / `CKKS 23/23` | **已全面超越**，无需再回搬 `.2` 代码 |
| **App Store / 媒体服务** | **0 行修复代码**；`guest_vsock_broker.c` 的 `mediaPort` / `'M'` 路径仍是缺失的 `.1` 基础包遗留透传；文档与验证只覆盖 iCloud/Octagon/CKKS/重启，不含三媒体登录证据 | 已实现独立 Store ADI（`--prepare-store` 5×HTTPS 200、`storeReady=true`）、`AMSStoreCompat.dylib`（`accountsd` 适配器 + `storeuid` caller 代理） | `.2` **不包含**解决三媒体登录的隐藏方案 |
| **内嵌上游 `apple-auth` 能力** | 同本仓库 vendored 版本：`src/client/store.cpp` 实现 `StoreProtocol::macos_accounts`（PET + Mac SAP1 + Store ADI 登录 `/auth/v1/native`）；`src/appstore/client.cpp` 实现 `AppStoreMacClient`（目录查询、`/ent/download` + `kbsync` + `dpInfo3` 解包校验 XAR `.pkg`） | 已在 `VirtualMac/third-party/apple-auth/source` 完整内置 | 可作为**路线 B** 的现成 SDK 底座；但上游 `docs/appstore.md` 明确指出 **未实现 Mac 免费 App 首次获取授权（`buyProduct`）**，且不含 `_MASReceipt` 个性化与 FairPlay 加密二进制运行 |

---

## 3. 核心机理双证：`accountsd` `options.HTTPHeaders` 时序与 `guid` 不一致

### 3.1 `AMSAccountAuthenticationPlugin` 执行时序（静态反汇编 + build 303 实机日志）

| 步骤 | 静态证据（`AMSAccountAuthenticationPlugin` arm64e） | build 303 实机 Round 1 日志（`.diag/appstore-live-20261223-224355/focused-224615-224800.ndjson`） | 工程含义 |
|---|---|---|---|
| 1. 构造编码器 | `_createRequestEncoder` (`0x43b0`) 设置 `setMescalType:1` (`0x44c0`)、`setAnisetteType:2` (`0x44c8`) | `22:46:51.812` `AMSURLRequestEncoder: Encoding request for URL: https://auth.itunes.apple.com/auth/v1/native` | `accountsd` 固定请求 Mescal type 1 + Anisette type 2 |
| 2. 组装参数与签名 | `_createAuthenticateRequestForAccount:URL:requestEncoder:` (`0x450c`) → `_createAuthenticateRequestParametersForAccount:` (`0x4cec`) 在 `0x4db0` 写入 `guid = [AMSDevice deviceGUID]` → `requestWithMethod:4` (`0x4594`) | `22:46:51.817` `authkit/fetch-attestation-data-sync` 成功；`22:46:51.834` `AMSAbsinthe` 跳过；Mescal SAP1 无报错（同机 `App Store` `22:46:21.072 Returning Mescal signature` 证实 Mescal 正常） | GS 头与 Mescal 请求体签名在 VM 内均正常；且 Mescal SAP1 只签 HTTP body（`store.cpp:750`） |
| 3. 原生 type-2 失败（**非致命**） | `AMSAnisette` 调 `adid` 失败后不中断 `requestWithMethod:` promise | `22:46:51.835` `Fetching anisette headers for type: 2` → `22:46:51.838` `Failed to generate Anisette (type: 2) headers. error = -45061` | `-45061` **不会**中止请求构建，promise 正常进入下一阶段 |
| 4. 合并 caller `HTTPHeaders` | `thenWithBlock:` (`0x4650`) 在 `0x4850–0x48d8` 遍历 `[[self options] HTTPHeaders]`，在 `0x4a20` 逐项 `setValue:forHTTPHeaderField:` | Round 1 caller 为 LV=1 `App Store.app`，`options.HTTPHeaders` 为空 | **任何带权限的 LV=0 caller 只要把 `X-Apple-AMD` / `X-Apple-AMD-M` 放入 `options.HTTPHeaders`，会在 `-45061` 之后落到发往 `/auth/v1/native` 的真实请求上，且不破坏 Mescal body 签名** |
| 5. 发送请求与失败 | `AMSURLSession` 发送 POST | `22:46:51.841` 发出请求 → Apple 返回 HTTP 200 + `X-Apple-Action: SP` → `22:46:52.523` `AMSAnisetteProvisionTask` → `-45061` → `AMS 307 / -43004` | 缺 AMD 头触发服务端 `SP`（Sync/Provision）重发流程，继而在 `accountsd` 内再次撞 `adid` `-45061` 失败 |

### 3.2 新证实的 `guid` 不一致

在运行中的 build 303 客机只读比对（未输出任何原始值）：

| 项目 | 实测形态 | 比对结果 |
|---|---|---|
| `[AMSDevice deviceGUID]`（`accountsd` / `appstoreagent` 使用） | 12 位大写 hex | — |
| `~/Library/Application Support/VirtualMacIndependentIdentity/vm-state-a/store/identity.json["guid"]` | 12 位大写 hex（`apple-auth` 随机生成） | **`EXACT_MATCH = False`，`CASE_INSENSITIVE_MATCH = False`** |

- `apple-auth` `StoreClient::provision()`（`VirtualMac/third-party/apple-auth/source/src/client/store.cpp:573`）在 `/auth/v1/otp/1.5/finish` 提交的是 `store/identity.json["guid"]`。
- `accountsd` 在 `/auth/v1/native` 请求体提交的是 `[AMSDevice deviceGUID]`（且 `accountsd` LV=1 不可改写其请求体）。
- **结论**：若服务端对 `amd-finish-provisioning` 与 `/auth/v1/native` 的 `guid` 做一致性校验（待实机命中 LV=0 caller 验证），仅需在 `independent-identity-provider.mm` 首次/重建 Store 身份时用 `[AMSDevice deviceGUID]` 播种 `store/identity.json["guid"]` 即可零侵入对齐（`adi.pb` 本地加密密钥为 20B `hardware_hash`，不依赖 `guid`）。

---

## 4. macOS 15.6.1（`24G90`）媒体全栈 LV 与委托面全景

| 进程 / 二进制 | 签名 LV 标志 | 开机时间（本机 build 303） | 当前库映射 | 关键权限 / 角色 | 媒体栈定位与边界 |
|---|---|---|---|---|---|
| `App Store.app` | **LV=1 (`0x2000`)** | `22:08:16`（PID 9893） | 0/4 | 侧栏直接登录在本体跑 `AMSUIAuthenticateTask` | 二进制内**无** `X-Apple-AMD`/`com.apple.adid`/`kbsync`/`buyProduct`/`FairPlay`；登录外业务委托 `appstoreagent` |
| `accountsd` | **LV=1 (`0x2000`)** | `21:20:30`（PID 472） | 0/4 | 账户持久化与 `AMSAccountAuthenticationPlugin` | 不可注入，但可通过 `options.HTTPHeaders` 接收 LV=0 caller 的 AMD 头 |
| `Books.app` | **LV=1 (`0x2000`)** | — | 0/4 | 顶层 GUI App | 不可注入 |
| `Music.app` / `TV.app` / `Podcasts.app` | **LV=1 (`0x12000`)** | — | 0/4 | 顶层 GUI App | **硬上限**：`Music`/`TV` 本体直接包含 `X-Apple-AMD*`/`com.apple.adid*`/`kbsync`/`buyProduct`/FairPlay DRM |
| `AppleIDSettings.appex` | LV=0 (`0x0`) | 运行中（PID 1201） | **0/4** | 系统设置「媒体与购买」 | ExtensionKit unmanaged 进程**不继承** `gui/501` `DYLD_INSERT_LIBRARIES` |
| `storeuid.app` | **LV=0 (`0x0`)** | `21:21:19`（PID 1192） | **4/4 + 303 hook 已安装** | `com.apple.storeuid`、`com.apple.storeagent.storekit`；含 `allaccounts` / `applemediaservices` / `authkit.client.internal` | 正常启动即完整加载 4 库；含 `handleAuthenticateRequest:resultHandler:` 与 `PurchaseDelegate` |
| `appstoreagent` | **LV=0 (`0x0`)** | `21:20:48`（PID 890） | **2/4**（缺 SEP/AMS） | `com.apple.appstoreagent.xpc` 等 14 个 MachServices；含 `allaccounts` / `applemediaservices` / `appstored` / `adi-client` / `adid` | **核心突破口**：负责 `PromptForAccountTask` / `PerformPurchaseTask` / `FetchReceiptTask` / 下载安装，经 `AppleMediaServices.framework` 调 `AMSAnisette`，**可完整挂载 `AMSStoreCompat.dylib`**（仅因启动早于 GuestTools 发布 4 库导致少 2 库） |
| `amsaccountsd` | **LV=0 (`0x0`)** | `21:20:37`（PID 630） | **2/4** | `com.apple.xpc.amsaccountsd`；负责 `AMSDCookieService`（Round 1 中 `accountsd` 与 `appstoreagent` 均实连它） | 开机早于 4 库发布 |
| `amsengagementd` | **LV=0 (`0x0`)** | `21:20:37`（PID 633） | **2/4** | `com.apple.xpc.amsengagementd`；TreatmentStore/Metrics（Round 1 产生 3027 行日志） | 开机早于 4 库发布 |
| `storeaccountd` / `storekitagent` / `appstored` / `AMPLibraryAgent` / `itunescloudd` | **LV=0 (`0x0`)** | 按需 / 后台 | 视启动时机 | CommerceKit / StoreKit / 媒体库守护 | 均未开 LV |
| `adid` | LV=0 (`0x0`), uid 265 (`_fpsd`) | `21:20:36`（PID 618） | 0/4（系统域） | `com.apple.adid` | 启动即报 `A4: -45053/-45052`、`A5: -45056/-45052`；协议未公开，深解曾被自动审批拒绝，不碰 |
| `fairplayd` / `fairplaydeviceidentityd` | LV=0 (`0x0`), uid 265 (`_fpsd`) | `21:21:18` / `21:20:49` | 0/4（系统域） | `com.apple.fairplayd` / `com.apple.fairplaydeviceidentityd` | 本次开机至取证窗未见 `fairplayd` 报错（43 行主要为 `fairplaydeviceidentityd` 正常检查与 `mobileactivationd` 通信）；但下载后 `kbsync`/收据/FairPlay 加密 App 运行仍属**待实测**边界 |

### 为什么 `appstoreagent` / `amsaccountsd` / `amsengagementd` 开机只带 2/4 库？

查看 `VirtualMac/vz/guest/VirtualMacGuestToolsApp.m`（L749–L792）：
1. GuestTools 启动初期先发布 `OpenGLPVGCompat.dylib` + `AppleAccountSignInCompat.dylib`（2 库）；
2. 待 `independent-identity-provider` 拉起并回报 `providerReady` + `storeReady` 后，才把 `SEPBridgeCompat.dylib` + `AMSStoreCompat.dylib` 写入 `gui/501` `DYLD_INSERT_LIBRARIES`；
3. 目前 GuestTools 只对 `com.apple.akd` 执行 `refreshGuestAkd` 唤醒刷新，未处理更早启动的 `appstoreagent` / `amsaccountsd` / `amsengagementd`（而 `storeuid` 启动于 `21:21:19`，恰在 4 库发布之后，因此自然拿到 4/4 库）。

---

## 5. 四条候选技术路线对比与真实上限

| 路线 | 核心做法 | 能达到的真实上限 | 无法解决 / 硬边界 | 工程成本与风险 |
|---|---|---|---|---|
| **路线 A（推荐优先）**：LV=0 原生 Store 登录 + `appstoreagent` 适配器 | ① 先在现网 303 上点免费 App「获取」零成本验证 `storeuid` 委托；② 按实测决定是否补：`guid` 对齐 `[AMSDevice deviceGUID]` + 扩大 `AMSStoreCompat.dylib` 至 LV=0 `appstoreagent`（含 `VMInstallStoreAdapter` 覆盖下载期 `AMSAnisette` type 2 及 `VMInstallStoreClientAdapter` 覆盖认证）+ 解决 4 库发布时序 | **乐观上限**：真实 `iTunesStore` 账户落库 `accountsd` → `App Store.app` 显示已登录 → 经 `appstoreagent` 发起免费 App 购买/下载请求（AMD 头由 `AMSStoreCompat` 提供） | ① `App Store.app` 侧栏「登录」按钮本身仍为 LV=1；② 登录后 `/buyProduct` 的 `kbsync`/`fairplayd`/收据与加密 MAS App 能否在 VM 运行**尚未实证**；③ **`Music.app`/`TV.app` LV=1 本体内 `adid` 与 FairPlay DRM 播放仍不通** | **低→中**；完全在合规边界内，零破坏性，可逐闸门验证与回滚 |
| **路线 B（互补/兜底）**：基于已内置 `apple-auth` 的独立 Mac App Store 辅助下载器 | 复用 `VirtualMac/third-party/apple-auth/source` 现成 C++ `StoreClient(macos_accounts)` + `AppStoreMacClient`（PET + Store ADI + SAP1 + `kbsync` + `dpInfo3` 解包 XAR `.pkg`） | 绕开 `accountsd`/`adid` 直接下载账号**已拥有**的未加密 Mac `.pkg` 并校验签名安装 | ① **不登录系统 App Store/Music/TV UI**；② 上游 SDK **不支持首次领取未拥有的免费 Mac App 授权**；③ 不解决 FairPlay 加密二进制或 MAS 收据校验 | **中**；独立 CLI/工具，不污染系统进程，可与路线 A 并存 |
| **路线 C（明确排除）**：重签系统进程 / 弱化 AMFI/LV / 逆向伪造 `adid` 或绕过 FairPlay DRM | 破坏 macOS 代码签名 / LV / DRM 边界 | 不可评估 | **明确违反项目红线与安全边界**；此前 `adid` 深层解码已触发自动审批拒绝 | **禁止** |
| **路线 D（理性止损）**：接受 Apple 官方 VM 媒体服务限制，回归主线 | 保持 build 303 稳定的 iCloud（`Octagon Ready` + `CKKS 23/23`），App 安装走 Homebrew / `.dmg` / `.pkg`；精力转向 P2 蜂窝热点共存验收 + GPU 原生优化（`docs/GPU-NATIVE-RESEARCH.md`） | iCloud 全家桶可用 + VM 核心体验（GPU/网络）最大化提升 | 系统 App Store / Music / TV 不登录 | **最低**；零回归风险 |

---

## 6. 唤醒后立即可执行的决策闸门

### 建议先做 1 个零成本探针（不改代码、不重编，直接在当前 build 303 执行）

1. **动作**：开启有界采集（`capture.py`，覆含 `App Store`、`appstoreagent`、`storeuid`、`accountsd`、`adid`、`akd`），请用户在未登录状态的 `App Store.app` 中随便找一个免费应用点击 **「获取（Get）」**（而非点击左下角「登录」）。
2. **判定表**：

| 实测观测结果 | 结论 | 下一步选择 |
|---|---|---|
| **分支 1**：`storeuid` 出现 `begin → headers-ready → forwarded`，且 `accountsd` `/auth/v1/native` 返回成功（无 `SP`/307） | **路线 A 直接大通**：原生 `iTunesStore` 账号已落库，随后立刻测 `App Store.app` 识别与免费 App 下载（暴露 `appstoreagent` 2/4 库与 `fairplayd`/收据真实表现） | 继续路线 A 补齐 `appstoreagent` 4 库时序与 `AMSStoreCompat` 覆盖 |
| **分支 2**：`storeuid` 出现 `begin → headers-ready → forwarded`，但 `accountsd` `/auth/v1/native` 仍返回 `SP` 或服务端拒绝 | 说明 AMD 头已送达，大概率命中 **§3.2 已证实的 `guid` 不一致**（或服务端额外校验） | 路线 A 下一步聚焦 **对齐 `[AMSDevice deviceGUID]` 播种 Store profile** 后复测 |
| **分支 3**：点「获取」仍由 `App Store.app`（LV=1）本体弹窗且 `storeuid` 0 次命中（同时观察 `appstoreagent` 是否触发 `PromptForAccountTask`） | 确认 `App Store.app` 登录/获取均不走 `storeuid`；检查日志中 `appstoreagent` 是否参与，或考虑由苹果原签 LV=0 入口/路线 B/路线 D 决策 | 若 `appstoreagent` 参与 → 扩 `AMSStoreCompat` 到 `appstoreagent`；若全程都在 LV=1 `App Store.app` 内 → 在 **路线 B** 与 **路线 D** 之间拍板 |

---

## 7. 关键证据与文件索引

- 群友参考包（只读）：`/Users/ciscohe/Desktop/VirtualMac-账号修复源码与说明-20261111.2/`
- 303 两轮实机登录日志：`.diag/appstore-live-20261223-224355/`（`login.ndjson`、`focused-224615-224800.ndjson`、`analysis-summary.json`、`verification-receipt.json`）
- 303 生产源码：`VirtualMac/vz/guest/AMSStoreCompat.m`、`VirtualMac/vz/guest/AMSStoreClientCompat.h`、`VirtualMac/vz/guest/StoreProcessPolicy.h`、`VirtualMac/vz/guest/independent-identity-provider.mm`、`VirtualMac/vz/guest/VirtualMacGuestToolsApp.m`
- 已内置上游 SDK：`VirtualMac/third-party/apple-auth/source/src/client/store.cpp`、`VirtualMac/third-party/apple-auth/source/src/appstore/client.cpp`、`VirtualMac/third-party/apple-auth/source/docs/appstore.md`
- 历史审计与交接：`docs/APPLE-SERVICES-SUPER-HANDOVER-20261223.md`、`docs/STORE-CALLER-CANDIDATE-20261223.md`、`docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md` §14–§15
