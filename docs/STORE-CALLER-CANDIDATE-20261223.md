# Store caller 接线候选：保留原签的代理认证

## 本轮结果与可用范围

本轮新增生产接线，使用已能原签加载兼容库的 `storeuid`，在其正常 Store 认证请求发送前加入真实独立 Store headers。它只覆盖该原生代理自己发起的认证，不保证 App Store 侧栏直接登录会委托该代理；已抓到的296失败回合由 App Store 本体发起，当前不能宣布这一直接路径修复。

这是目前已取得加载与接口证据的候选路径。原生 adid 请求虽已关联到296登录，但完整packet和命名provider接口仍未知；更深解码此前被自动审批拒绝，未绕过继续。不能用未知packet、重签accountsd / App Store或弱化AMFI补出“成功”。

## 证据与实现

| 闸门 | 证据 / 行为 |
|---|---|
| 原签加载点 | storeuid9787原Apple签名有效、platformbinary、LV=0，正常启动真实映射4个VirtualMac库；非仅推测无LV就能载库 |
| 原生代理入口 | `handleAuthenticateRequest:resultHandler:` 与 purchase delegate构造AMSUIAuthenticateTask并调用performAuthentication；该class继承AMSAuthenticateTask，未覆盖原options发送方法 |
| 字段链 | 原AMSAuthenticateOptions.HTTPHeaders → optionsDictionary → 原Accounts NSXPC → 原plugin request构造已分别实证，非猜测AKresult key |
| 精确生产范围 | native storeuid完整路径，VirtualMac2,1 / macOS15.6.1 /24G90，VM=1、uid>=501、有效platform code flags、LV=0；App Store本体、akd、adid、其他AMS服务不启用此caller hook |
| 每请求范围 | 实际accountType.identifier为iTunesStore或其sandbox；nil / 非Store / 未知ABI继续原流程，不获取Store headers |
| 身份材料 | 已有token认证localhost provider的S操作读取独立Store profile；只使用AMD-M80字符/60bytes与AMD32字符/24bytes canonical Base64，拒绝控制字符和错误类型；不借iPadMID，不生成假签名 |
| 并发与共享options | copy同多态class的原options，大小写替换仅2个AMD字段，保留其他header/metadata；specificself的TLS栈只覆盖原同步发送阶段，finally恢复，不更改共享task/账号/密码 |
| 主线程与结果 | 立即返回Apple原AMSPromise，utility队列读取provider；finishWithPromise传播原结果/错误，取消传播同一child；失败finishWithError，不以常数成功替代 |
| 回滚开关 | `VM_STORE_CLIENT_DISABLE=1`精确关闭caller行为；原身份总开关关闭也不读S；整包回滚保留298 /296 |

provider沿用底层每次socket I/O 8秒超时，不应描述成整个任务8秒；请求在后台处理，但极慢provider可能使待处理promise持续更久。没有主动运行真实认证、修改系统服务/launchd、强制新spawn或运行中注入。新的代码要在用户正常关闭VM、安装候选并正常启动后才会固化生效。

## 新诊断字段与验收

GuestTools主动生成的报告增加独立 `storeProxy` 角色：当前native PID /path /starttime、严格库映射、同PID同时间段的installed /forwarded事件；日志0600、nlink1、NOFOLLOW、最多64KiB尾部，仅角色/事件/错误码，不写headers /token /账号。库映射不等于hook安装，headers转发不等于服务器认证或UI已登录。accountsd的原三态保持，不因proxy映射变成ready；未知 /过期记录保持null。

正式回归15项包括真实loopback token/S协议、canonical坏值拒绝、Store/非Store范围、disable、originalerror /throw、same-task重入、跨线程TLS、cancel前/后、ABI拒绝。真实Apple AMSPromise的合成result /error /cancel验证通过；既有AMS Store28回归与GuestTools报告MRC /ASan/UBSan /双架构检查保持。processpolicy CPU测试验证原路径/build/VM/UID/signature/LV各门，未知不启用。未将fixture结果当真实系统登录成功。

安装后的数字闸门：

1. Host与Guest marker一致；原storeuid新PID正常加载候选AMS库，当前role出现installed。
2. 用户正常媒体代理认证若触发该helper，出现begin→headers-ready→forwarded；原account/source和真实SDK身份保持，失败不回退host identity。
3. 原accountsd该次options含已知HTTPHeaders字段，并关联实际Store request；若仍直接App Store发起，准确记录没有命中proxy，不宣称修复已运行。
4. 同次实际AMS错误/HTTP结果和正常UI是否登录分别核对；App Store、Music、TV各自验收，不假设一项等于全部。
5. iCloud独立GS /OctagonReady /CKKS23回归，发生异常先回滚候选包，不重置账户/身份。

当前没有可靠成功概率百分比，候选最大的限制是正常App Store直登可能继续留在受LV保护的本体。没有添加主动购买/下载/登录动作来制造代理命中；验收由用户正常操作触发。构建结果与指纹后续追加。

证据目录：`.diag/20261223-native-media-caller/`、`.diag/20261223-caller-route/`、`.diag/20261223-store-integration/`、`.diag/20261223-store-caller-candidate/`；296真实失败见`AMS-MEDIA-ACCOUNT-AUDIT-20261112.md`§14。

## 已完成：303完整候选交付

| 项目 | 结果 |
|---|---|
| 功能源 | `84aa9390f42204f67b83e0f26f1d59a545c9c849`，已推送 |
| 包 / 版本 | `VirtualMac_1.2.3_84aa9390f4.deb` / `2:1.2.3+303.84aa9390f4` |
| 大小 / SHA256 | 22,732,076bytes / `00115c41c57c845b3030b3c5fdf8d42406c267b1a180c1c1c68dcaa392fbdbb2` |
| GuestTools marker | `303-89ef3f455a6ddb8e` |
| 构建 / 核验 | 正式AppGuest、AMS客户端三架构、SEP/SignIn/provider/hostSEP新编；856tracked源与冻结HEAD匹配；93platform、91CDHash、8strict、57guest/private排除、旧包归属交集0通过 |
| 新功能入包 | AMS与GuestTools包内逐字匹配新build，均不同298；slice含x86_64/arm64，AMS另含arm64e |
| 缓存与限制 | 71runtime/101,602,933bytes匹配已验298；VM源未改，AppGuest新编；full14.5ABI因DSC不可用仍跳过 |
| 三处交付 | repo release、飞牛本地、指定iPad FileProvider哈希/大小一致，iPad501:501/0644；NAS远端同步未核验 |
| 回滚 / 实机 | 298、296保留；未安装303 /重启 /修改账号或profile，当前直登失败事实不变 |

负责最终核验的子任务被自动检查拒绝，返回“可能存在网络安全风险”，但没有标出被拒的具体命令。该子任务未重试；既有更深adid解码也未恢复。已写出的包与核验记录通过root的常规离线SHA/dpkg版本/91CDHash/8签名/文件排除/新旧产物差异抽验，修正缓存来源记录为真实298，不沿用旧虚日志路径。此项拒绝与系统媒体尚未登录分别记录，不能虚称拒绝已解除或packaging成功解决了原生保护门。

独立抽验和三处交付receipt位于`.diag/20261223-store-caller-candidate/final-verification-receipt.json`及`delivery-receipt.json`。用户正常关闭VM后可安装303；先确认marker，然后正常媒体UI验收并检查storeProxy事件。若AppStore仍directcaller、没有proxy begin/forwarded，说明该代理接线未被此次UI选择，不能按headers已转发或媒体已修好处理。
