# 没有群友基础包时的自主实现路线

## 结论

**可以继续自主实现，缺少 `20261111.1` 基础包不是技术上的必需依赖；但当前不能保证 App Store / Music / TV 最终全部可用。** 群友方法论足以复现独立 ADI 的核心语义，本项目已经做到；未公开的设备路由与原生加载部分，需要按本机 Apple 二进制重新建立规格和实现。

群友 `.2` README 明确写出基础包 / 设备路由依赖，已验证范围是 iCloud、Octagon、CloudKit 和 23 个 CKKS ready。不得把它描述成已经证明系统三种媒体服务全部成功，也不应要求用户继续寻找已不存在的安装包才能推进研究。

## 已完成与剩余部分

| 部分 | 本项目已有证据 | 当前结论 |
|---|---|---|
| VM 独立 GrandSlam ADI | 正常 2FA 后 Octagon Ready、CKKS 23/23 ready；新 akd 持续获取独立 Anisette 成功 | 达到群友方案已证明的 iCloud 核心结果 |
| 身份持久化与失败保留 | 兼容 `vm-state-a`，绑定 VM UUID / uid；重装保留；损坏不自动重建，不回退 iPad MID | 已实现，不需要群友基础包 |
| Store ADI / 密码学 | 独立 Store profile、真实 Apple challenge / finish，临时测试 9 次 HTTPS 200；正式媒体身份准备 5 次 HTTPS 200，GS 文件 SHA 不变 | 已实现 Store 生成和验证，不等于系统媒体账户已登录 |
| 正常 Apple UI 密码传递 | 新 akd 明确取得密码；随后 accountsd Store type2 `-45061 → AMS307` | 这次应研究 Store 执行路径，不能继续按密码丢失修 |
| 原生 accountsd 加载 | 原始 Apple 签名、`CS_REQUIRE_LV` 有效；刷新后没有 AMSStoreCompat 映射 | 当前接线阻塞，设置 DYLD / provider ready 不足以解决 |
| 下层原生 ADI 服务 | adid 原签无 LV，system / `_fpsd`；两侧有 XPC 接口 | 可能的自主实现入口，协议与部署仍待取证 |

## 第一阶段：建立真实规格，避免猜测消息

1. 分别确认 AMS 客户端与 adid 服务端的服务名、字典 key、二进制 frame、操作号、Store slot、输入长度与 reply / 错误编码。
2. 明确 Store 读取、开始、完成、释放四种操作的生命周期及并发 / 超时规则；SDK session 不得交给 Apple 的原生 cleanup 函数。
3. 确认 Store 操作实际是否经过 adid。仅有导入符号、字符串或无 LV 标记不能证明因果。
4. 所有取证先使用静态二进制与新建的自身探针进程；未确认 frame / ABI 时不发送猜测请求，不注入或重启 iPad 进程。

### 已执行的最小原生探针

自身新进程 `dlopen` 当前 macOS 15.6.1 的 AppleMediaServices，精确验证两方法 ABI 后调用正常只读接口：

```text
+[AMSAnisette _accountIDForType:account:]  Q32@0:8q16@24
+[AMSAnisette _headersForRequest:account:type:]  @40@0:8@16@24q32
```

结果：Store type2 的 slot 确为 `UINT64_MAX`（即 `-1`），正常查询完成 exit 0，headers 不可用；未执行 provisioning 或账号登录。自身 interpose 仅准备记录 XPC 服务名 / key / 类型 / 字节长度，没有输出 message body、MID、OTP、密码或令牌。

**本次没有观察到 XPC 收发。** 可能是查询在发送前失败，也可能是该观察方法没有覆盖实际调用；不能据此否认 adid 路线。探针没有使用隐藏函数偏移、私有权限或运行中注入。

本机证据 `.diag/20261221-independent-route-research/native-store-xpc-query.m`、`native-query-result.json`、`native-query-metadata.txt`；只读静态入口 / import 引用分析也在该目录。`.diag` 不入库，不含可以作为账号凭据复用的身份材料。

### 另一入口：Accounts 认证插件

只读核对原生 ACPluginLoader：发现目录限定为 `/System/Library/Accounts/Authentication` 和 `/System/Cryptexes/App/System/Library/Accounts/Authentication`，未发现普通 `/Library` 或用户目录注册入口。AMSAccountAuthenticationPlugin 支持 iTunesStore / sandbox；其协议方法属于账户凭据、续验与验证，尚未发现可直接注册 Store ADI header provider 的方法。

自身临时 discovery 探针确认 bundle 的有效性过滤接受原 AMS bundle 和测试 dummy；这仅说明 `_validatedBundleAtURL` 的行为，不证明原生 accountsd 的 library-validation 会允许加载 dummy。不能据此把自签插件安装到 System 或宣布正常扩展接口已可用。

另一组静态分析已解析 adid arm64e 的 chained fixup 表与 main 的部分常量路径，尚未到 listener / packet key。该工作不执行 Apple 代码，不向运行中的服务发送消息；未知调用和内存返回值保留未解状态。两条研究入口都不依赖群友缺失的基础包。

## 第二阶段：独立实现接线

有完整规格后，再选择实现位置。优先使用原生 ADI 服务的已证实接口承接独立 Store 数据，保留原始 accountsd 的签名、密码验证、账户存储与正常 UI 流程。

实现需保证：

- 仅 Store/type2 使用独立 Store profile；iCloud / GrandSlam 路径和原身份不变。
- challenge、GUID、hardware binding 和 finish 属于同一真实 exchange；失败保留旧 profile。
- 只有真实 SDK 校验和安全落盘完成才回报成功，不填 keybag、不改 `active` / `authenticated`、不返回伪造等级。
- 版本 / ABI 不匹配时明确失败；每操作有界，取消与 replay 不会错用另一个 session。
- 初始部署与回滚能明确核对文件、签名、进程映射和请求结果，不以“程序在运行”代替功能成功。

若原生 ADI 服务不是 Store 请求实际入口，就依据客户端完整调用链选择另一种适配位置。不能为绕过当前加载问题直接重签 accountsd、增添伪私有权限、全局关闭 AMFI，或修改未证实的内核位。

## 第三阶段：真实验收

| 闸门 | 必须取得的证据 |
|---|---|
| 协议 | 每个已确认 Store 操作都有输入 / reply 规格和错误测试，未知操作不放行 |
| 部署 | 正确版本的适配实际执行，原生服务 / 系统组件签名与身份保持；有可用回滚 |
| Store | 新一次正常 UI 请求关联到独立 Store profile，原 `-45061 / 307` 失败链在该请求中被真实成功回合替代 |
| iCloud 回归 | 原身份文件保持，Octagon Ready / 23 个 CKKS ready / CloudKit 有效 |
| 媒体登录 | App Store、Music、TV 各自 UI 显示已登录，账户元数据与该次认证一致，并能访问需要授权的内容 |
| 播放 / 下载 | DRM、订阅、区域、播放或下载分别测试；登录成功不能代替这些功能验收 |

先完成一个 App Store 登录回合，再扩展其他媒体服务。不重打没有新功能或没有新证据的同一包，也不把临时 SDK 测试成功当作整个系统已经修好。

关联文档：`docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md`、`docs/ACCOUNT-NETWORK-INTEGRATION-20261111.md`、`docs/WORKLOG.md`。


## 2026-12-22 新版本施工范围

用户要求持续推进至完整版本构建。本轮采用已经有证据的两项代码修复：SEP退出pin只限制成功启用的客机akd，解决真实其他GUI服务被拦退出；GuestTools严格区分Store身份准备与原生媒体库实际映射，不把设置env显示为媒体可用。原生options研究保留正式Apple request构造fixture和静态证据，未证明的AuthKit回包通道不进入生产。

原accountsd保护门和adid协议不因版本号增加而自动解决；新包不重签Apple服务、不改成功标志或猜测packet。精确研究见`docs/NATIVE-STORE-HEADER-ROUTE-20261222.md`。版本构建完成、签名/回滚通过与正常三媒体登录分别验收。

## 2026-12-23 原签Store代理caller候选

新增有加载和命名接口证据的生产接线：原storeuid正常启动已加载4库，真实UIServiceInterface构造AMSUIAuthenticateTask，继承的原AMSAuthenticateTask会发送Accounts options。新adapter只在严格nativepath/VM/build/有效platform签名/LV0/实际Store account下异步读取providerS、复制原options合并2个独立AMD header，通过已证原生AMSPromise和Accounts字段链保留原账号/密码/结果。

这覆盖storeuid自己的代理回合，当前296的AppStore直接caller仍未证明会经过它；不改AppStore/accountsd签名，不借ASG/hostMID，不猜adidpacket。新报告分别记录proxy mapped /installed /headersforwarded。完整scope、测试、未证风险、回滚和安装验收见`STORE-CALLER-CANDIDATE-20261223.md`。此处是候选行为，不是三媒体正常登录成功证明。
