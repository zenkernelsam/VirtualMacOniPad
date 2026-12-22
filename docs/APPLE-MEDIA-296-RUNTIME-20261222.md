# 296 本次启动取证、Accounts XPC 与阻拦清单

## 本次实际状态

用户已安装 296 并启动客机，随后明确回复“还没尝试” App Store 登录。不能将 293 旧登录失败归作 296 的新登录结果。

| 本次证据 | 结果 |
|---|---|
| iPad dpkg / App | `2:1.2.3+296.e8f666df67` / build296 |
| GuestTools / HostConfig | `296-c2cae751c629c55a` 一致 |
| akd | PID2665，当前原生路径 / starttime稳定，桥实际映射，LV=0 |
| accountsd | PID2109，当前原生路径 / starttime稳定，AMS adapter未映射，CS_REQUIRE_LV=1 |
| adid | PID2264，system / `_fpsd`，Apple签名strict通过，LV=0；授权sudo只读映射确认4个VirtualMac库均无 |
| iCloud | provider ready/bound/storeReady true，Octagon Ready、CKKS23/23ready |
| 本次登录捕获 | 360.4秒 / 69,798bytes；73行解析记录，0新SRP成功 / 0Store错误链；没有新AppStore UI回合 |
| 宿主helper | 新正确路径 `/var/jb/usr/libexec/VirtualMac/sepbridge/helper.log`，4,834bytes，job print exit0；尾部start8/link-listen8/guest-listening26/guest-listener-closed13，包含旧启动，不能当当前真实SEP认证完成 |

原生 accountsd / adid 未载库是当前观测事实；没有足够证据唯一判定 DYLD 环境清除门或 F_CHECK_LV 哪一项先拒绝。不能只看 env / StoreReady 推断 loaded，更不能改原签名或返回假成功。正常 query 不执行登录、账户 / profile 写入或系统进程重启。

原始日志仅保存在0700证据目录内的0600文件；摘要不含密码、令牌、DSID、机器身份、完整headers。客机当前日志与旧PID混合时，必须按当前path/PID/starttime关联。

## 修复真实报告错误

296 报告用 `NSProcessInfo.systemUptime` 推算桥日志的 `CLOCK_MONOTONIC` 时间。实测两者差0.478617秒，把 akd2665 的 `loaded.time=355.907994` 误归为 pre-start，报告 currentPidRecords=0。

当前原生进程startUnix=1797940199.786790，真实桥单调时钟起点推算355.786786；原算法推算356.265403。新代码统一使用CLOCK_MONOTONIC，修复后的自身独立只读报告识别当前2条、其他PID10条，耗时4.179秒。单个vmmap预算由1秒改3秒、其余仍1秒、整个报告15秒；本次accountsd query从原timeout unknown到exit0 / parsedtrue / adapterMappedfalse，未以超时伪装未加载。

回归使用上述真实差值，验证合法loaded被接纳、pre-start / future / NaN / 字符串 / 未知时钟被拒；MRC ASan/UBSan、arm64/x86_64 strict、37语言376key均通过。不修改原用户报告文件 / 正在运行的GuestTools / 系统daemon。

## 原生 Accounts XPC 新闸门

已证 `ACRemoteAccountStoreInterface +XPCInterface` 返回 `ACRemoteAccountStoreProtocol`；verify / renew 的完整ABI、输入allowedclasses和reply类型均核实。`AMSAuthenticateOptionsHTTPHeadersKey` 的合成嵌套字典通过原生 `_sanitizeOptionsDictionary:` 和原NSXPCInterface。

正式测试使用自身anonymousListener假服务、nil account，不连接原accountsd，返回预设NSError1234而非认证成功；有效header真实往返保留，NSDate非法输入被原XPC拒绝并未到服务。此证据排除“该字典必然被正常sanitizer或XPC类型过滤删除”，不证明正常AppStore caller已提供它，也不证明AKresult会并入options。没有加入猜测result key或第三方全局headers注册。

## 用户要求的阻拦清单

| 项目 | 类型 / 当前状态 | 实际影响 |
|---|---|---|
| adid更深混淆静态解码 | 上轮自动审批拒绝，返回“可能存在网络安全风险”；本轮没有重试 / 换工具继续被拒项 | 该项无法继续；adid正常metadata/签名/日志分析已完成，不是全部adid分析都被禁止 |
| 普通用户vmmap adid | OS权限拒绝，exit255；已有授权的本地sudo只读查询exit0 | 权限障碍已解决，当前映射事实可确认，不列作持续阻塞 |
| accountsd载入第三方媒体适配 | 原生进程CS_REQUIRE_LV=1且无实际AMS映射；原生载库路径仍未通过 | 实施上的保护门，不能把它说成分析工具拒绝；原签/保护保持 |
| adid packet key/opcode/frame/session/error编码 | 技术未知，公开 / 已命名信息未给出完整规格 | 不能安全实现消息接线，不发送猜测packet |
| 正常AppStore / AKresult 到AMS options | 技术未知；合法字典及XPC类型已证，但真实caller通道未知 | SDK或匿名fixture成功不能代替系统登录 |
| 系统服务重启、运行中注入、改签/弱化AMFI | 用户AGENTS操作边界，本轮没有尝试 / 没有工具拒绝 | 不能拿未执行的危险动作包装成必要前提或请求泛化授权 |
| 296新AppStore登录回合 | 用户已回复尚未尝试，捕获未观察到 | 缺新的运行期证据，不把旧失败当新失败或宣称已登录 |

证据：`.diag/20261222-build296-live/`、`.diag/20261223-adid-normal-readonly/`、`.diag/20261223-guesttools-readonly/`、`.diag/20261223-accounts-xpc-route/`。目录名称有历史日期编号，本次真实执行日期12-22。更深解码的既有拒绝记录见 `APPLE-SERVICES-DIAGNOSTIC-CANDIDATE-20261222.md`。

## 最新日志与298候选交付

补抓原生可执行名 `App Store`（含空格；不是仅 `AppStore`）。原生App Store PID9786启动19:59:24；最新30分钟log show exit0，894,578bytes，解析akd336/accountsd479/App Store33行加1条metadata，未观察到新SRP或Store认证错误stage。此前仅按不带空格process名的log show不包含该App的行；新的完整名称结果不改变尚缺新登录回合的结论。没有以无日志断言用户绝未操作，也未把旧293失败迁移到296。

| 298交付项 | 结果 |
|---|---|
| 功能源 | `48b744878c701b5ff1b52747cabe37c4b31f5957`，已推送 |
| 包 / 版本 | `VirtualMac_1.2.3_48b744878c.deb` / `2:1.2.3+298.48b744878c` |
| 大小 / SHA256 | 22,704,504bytes / `147b4c8068dc0a64182d625ea4505772e3e4c4df2a1839312d9cc6e3f210a1d0` |
| GuestTools | `298-0b55e512c7c2f897`，包内与本轮新buildroot同bytes且不同296 |
| 整包检查 | 93platform、91trustcache逐CDHash、8strict、57guest私有状态排除、ownership交集0、850tracked源匹配clean功能HEAD |
| 来源 / 限制 | 71cachedruntime101,602,933bytes匹配已验296，runtime源未改；实际AppGuest/hostSEP新编，完整14.5ABI缺DSC跳过 |
| 交付 / 回滚 | repo release、飞牛本地、指定iPad FileProvider三处SHA一致，iPad501:501/0644；296保留，不自动安装 |

298只固化报告时钟与mapping查询预算修复，并加入原生Accounts XPC回归；未声称三媒体登录成功。运行中296 / 原身份 / 账户 / VM盘未修改，无系统restart或注入。293/296/298构建工具阶段均有同类FigBaseCALayer/MediaToolbox warning并均buildexit0，receipt已准确记录，未全局改环境掩盖。证据 `.diag/20261224-media-candidate-from296/final-verification-receipt.json`、`delivery-receipt.json`；飞牛远端同步未核验。正常关闭VM后才能安装候选包。

## 21:34 用户新一次转圈：持续捕获

用户开始新尝试，实际仍运行296，akd2665/accountsd2109/adid2264/App Store9786。21:33:53 akd有passkey资格检查false；21:34:11原生AKAuthorizationRemoteViewService9794参与界面；21:34:12 App Store记录 `Failed to load Absinthe requests from bag` / AMSErrorDomain204。这些事件不能证明password提交或Store认证失败。

随后两段600秒捕获分别77,750 / 85,279bytes；扩大predicate覆盖App Store真实名称、AuthKit、AppleMediaServices及媒体helpers。截止22:02摘要未观察到新的密码/SRP/StoreADI已知错误链，SEP当前akd仍只有loaded/receivers两条。App Store和remoteUI的只读sample均在正常主线程事件循环等待，没有该采样窗口内崩溃或同步阻塞栈。尚缺用户确认是否提交密码，不能依据无日志断言其未提交。

用户“卡了”已澄清是AI对话停住。首次界面读取工具因辅助功能/录屏权限pending等待约119秒，拖延回复；未获界面状态，也未操作UI。之后不再使用该等待工具，日志进程仍持续运行。子任务另发生stream disconnected / encrypted output解码失败，属于执行基础设施错误，不是安全审批拒绝或Apple认证结果。

后续只读capture最长1200秒/16MiB、raw0600、终止自有logstream，不操作系统daemon。证据 `.diag/20261222-appstore-retry/`，活动PID与启动时点见capture-followup-state.json；后台日志阶段与最终登录结果要在下一次核对，不能把尚未结束的转圈写成成功/失败。本次没有新的adid解码审批尝试或拒绝，也没有根据用户“重试可能放行”的建议重试既有被拒动作。

## 12-23 00:02新正常密码回合已完成失败

此后用户重新开始并明确提交密码。296当前akd2665在00:02:12.661811收到密码、00:02:45.528084 SRP成功；原accountsd2109 type2-45061 / 原StoreHTTP200 / AMS307 / App Store9786 -43004于00:02:47结束。原生adid2264和accountsd同activity与clientPID已直接关联；正常caller options未观察独立header key，accountsd/App Store均无AMS映射。不能继续用前面的“尚未看到密码提交/错误链”描述这个新回合。

完整新的证据和后续接线闸门见`AMS-MEDIA-ACCOUNT-AUDIT-20261112.md`§14；本次raw `.diag/appstore-live-20261222-235959/login.ndjson`。后来的focused capture不覆盖原回合，结论不复用293旧日志，不把库在akd映射当accountsd执行。该次失败的核心路径仍未修复；没有新自动审批拒绝，没有账号/identity或系统进程变更。
