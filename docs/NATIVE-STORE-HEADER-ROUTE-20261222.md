# 2026-12-22：保持原签 accountsd 的 Store header 接线研究

## 结论

已证明 Apple 原生 AMS plugin 接受 `SSAccountStoreAuthKitHTTPHeadersKey`，并把其中字符串加入最终认证 request。**尚未证明原生 akd 的认证结果回包能把这份 option 送到正常 App Store 所使用的 accountsd**，因此本轮没有向 `AKAuthenticationResults` 填入猜测字段，也没有把该实验当作媒体登录修复。

下一步应静态追踪正常 AppStore 的 `renewCredentials` options 来源及跨 XPC 编码，确认能由既有受托调用者传入这份 option；若不存在，该路线只能用于正常客户端显式提供 options，不能代替正常系统 UI。

## 实测范围

| 核验 | 结果 | 边界 |
|---|---|---|
| 原 `AMSAuthenticateOptions initWithLegacyOptionsDictionary:` | `SSAccountStoreAuthKitHTTPHeadersKey` 保存到 `HTTPHeaders` | 没有执行认证 |
| Apple原 `_createAuthenticateRequestForAccount:URL:requestEncoder:` | 最终 request 保留合成 `X-VirtualMac-Fixture` | fake encoder/promise、无 account 对象、无网络 |
| `NSSecureCoding` 往返 | header 保留 | 可编码不等于真实 XPC 通道使用此字段 |
| 非字符串 header | Apple 原实现拒绝 | 不填零、不返回假成功 |
| AuthKit result → accountsd options | **未证明** | 不添加生产 patch |

正式回归：`VirtualMac/scripts/tests/native-ams-header-options-test.m`、`test-native-ams-header-options.py`。arm64e 严格 warnings 构建与测试通过。测试用动态子类仅覆盖 fixture 的 `options` 和 parameters getter；没有替换 Apple class 方法、操作原生服务或读取密码/令牌。

## 精确静态证据

本机 macOS 15.6.1 / 24G90：

- Apple plugin `/System/Library/Accounts/Authentication/AMSAccountAuthenticationPlugin.bundle`。
- `AMSAuthenticateOptions initWithLegacyOptionsDictionary:` 起点 **0x2428**，ABI `@24@0:8@16`。
- 原 plugin literal **0x148b0** 是 `SSAccountStoreAuthKitHTTPHeadersKey`；对应解析段 **0x2940–0x29bc**，最后调用 `setHTTPHeaders:`。这是 legacy options parse，**不是** AuthKit response merge。
- `AMSVerifyCredentialsTask _createAuthenticateRequestForAccount:URL:requestEncoder:` 起点 **0x450c**，ABI `@40@0:8@16@24@32`。
- 原请求处理 block **0x4650**：**0x4850** 调 `options`、**0x4860** 调 `HTTPHeaders`、**0x48d8** 枚举字典；**0x4a00** 检查 NSString、**0x4a20** 调 `setValue:forHTTPHeaderField:`。
- 非字符串产生原错误 `AMSAuthenticateOptions.HTTPHeaders contains a non-string value`。

方法名/selector/CFString 通过自身新进程已经加载的 Apple plugin 进行只读地址核对；没有执行偏移函数或未知 packet。原始本机证据 `.diag/20261221-native-store-routes/`。

## 当前必须区分的门

原生 accountsd 保留 `CS_REQUIRE_LV=0x2000`，第三方库的签名通过、Guest Tools 环境发布、Store profile ready 都不能解除其加载检查。原生 akd 没有同一 Library Validation 标志，已成功的 GrandSlam 适配不能类推到 accountsd。

此前 `.diag` 探针把 CSR bit8 误名为 unrestricted dyld，现已纠正：Apple XNU bit8 是 `CSR_ALLOW_ANY_RECOVERY_OS`。DYLD 路径与 interposing 由每进程 AMFI policy 决定；自己探针的 policy 不能代替 accountsd。

Accounts plugin loader 正常发现目录仅 System / Cryptexes，当前没有已证用户目录注册面。`_validatedBundleAtURL:` 接受临时自签 bundle 只证明 bundle 过滤器接受，不等于 accountsd 的 LV 允许加载。adid 无 LV 但在 system / `_fpsd` 域，其 Store XPC packet 尚未解；不发送猜测 packet。

## 最短后续规格

1. 追踪正常媒体 `renewCredentials` 调用中的 legacy options，以及其进入 `AMSAuthenticateOptions` 前的清洗/覆盖。
2. 在无账户、无网络 fixture 中核对真正 Accounts XPC interface 对该 option 的允许类型与往返；仅已有方法 ABI 或协议确定后调用。
3. 若仍不能证明 akd 回包能影响这些 options，明确判定该接线未完成，保留当前 SDK Store protocol 实测，不向生产 AuthKit result 填猜测 key。
4. 生产验收仍需实际 native accountsd 的 AMS header/SP 轨迹与用户正常 UI 登录；不重签原生 daemon、补私有权限、关闭 AMFI 或伪造 active/成功。

## 2026-12-22：原生 AMS → AccountStore 精确字段补验

原生 `AMSAuthenticateTask _performAuthenticationUsingAccount:credentialSource:`（起点 `0x4d6a58`）先复制自己的 `options`，更新 `credentialSource`，取 `optionsDictionary` 并加入 `ACShouldSave`，随后调用 AccountStore 的 `verifyCredentialsForAccount:options:completion:`。本轮自身无账户、无网络 fixture 使用 Apple 原方法和 fake store，实际捕获 `AMSAuthenticateOptionsHTTPHeadersKey` 为合成 header 字典，证明 client options 能进入原生 AccountStore 请求层。它不是 legacy key `SSAccountStoreAuthKitHTTPHeadersKey`，后者由 plugin 的 legacy initializer 转换。

`_processAuthKitUpdateResult:error:`（`0x4d7104`）从 update result 读取 `credentialSource` 并更新原 options，随后用 update result 的 account 进入 `_performAuthenticationUsingAccount:credentialSource:`；没有证据显示将 `authenticationResults` 字典并入 HTTPHeaders。`_finishWithVerifiedAccount:andAuthKitUpdateResult:` 读取 authenticationResults 的已见路径用于跨媒体类型后续任务，不能据此假设它被转换成 caller headers。

因此精确结论是：**正常 AMS options → AccountStore header 字段已证；原生 akd 回包 → 该 options 字段仍未证**。不添加猜测 AK result key，不发送账号验证请求，不把 fake store 的方法调用当 XPC/系统媒体登录成功。本轮证据 `.diag/20261223-media-candidate-from293/research/native-accountstore-options-fixture.json`、已命名 method dump / selector 注释。

## 296 启动后：原生 sanitizer / NSXPC 编解码已证

`ACRemoteAccountStoreInterface +XPCInterface` 的原factory和 `ACRemoteAccountStoreProtocol` verify / renew完整ABI已证；options argument允许NSDictionary/NSArray/NSData/NSNumber/NSString等类型。原 `_sanitizeOptionsDictionary:` 对合成header-only输入保留字段，原NSXPCInterface与自身anonymousListener往返保留 `AMSAuthenticateOptionsHTTPHeadersKey` 字典。

正式 `native-accounts-xpc-header-test.m` 返回预设NSError1234，不调用真实accountsd / 创建ACAccount / 登录；NSDate非法nested输入真实拒绝且不进入假服务。该闸门说明合法header字典不存在必然的sanitizer/XPC丢失，但正常AppStore caller如何提供options以及AKresult→options通道仍未知。运行期与阻拦分类见 `APPLE-MEDIA-296-RUNTIME-20261222.md`。
