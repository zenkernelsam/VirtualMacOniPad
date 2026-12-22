# 293 后续 Apple 服务诊断候选

本轮候选修复持续取证和界面诊断，不宣称 App Store / Music / TV 已能登录。293 的正常 UI 实测已确认密码到达 akd、SRP 成功，之后原生 Store ADI 失败；独立 Store 身份 ready 不能替代原生 accountsd 载库或登录验收。

## 实际问题与改动

| 项目 | 证据 / 原行为 | 候选行为 |
|---|---|---|
| 日志长期失效 | `sepCount >= 2048`、`acctCount >= 512` 为进程全生命周期门槛 | 每个单调时钟 60 秒窗口恢复，普通事件 256、重要失败 64 个独立额度，下一条带已抑制数量 |
| 日志交织和增长 | SEP 三段 write、缓存 fd、无文件大小上限 | 完整单行写入；非阻塞进程间锁；重新打开当前文件，1 MiB 主文件加 previous 轮换 |
| 诊断内容和文件 | 原 SEP 文件 0644；部分 opt-in probe 含 username / DSID / 自由错误文本 | 新普通事件递归过滤明显敏感字段，限制深度 / 数量 / 字符串长度；文件 0600，拒绝 symlink / hardlink / FIFO / 非当前用户文件 |
| 身份界面取证 | 只能看状态，长时间登录后难以准确交接 | 新建本地 Apple 服务 JSON 报告，报告当前版本、身份布尔、环境 presence、原生 PID/path/载库/CS_REQUIRE_LV、Octagon/CKKS 摘要和错误码 |

日志丢弃和文件错误只影响诊断，不改变真实返回值、账户、身份或认证。配额竞争使用 trylock，不等待认证线程；失败独立配额避免成功事件洪峰覆盖关键失败。文件使用非阻塞锁，争用时允许丢弃诊断；partial write 不补写并明确作为失败。首次轮换保留既有日志，因此旧的 oversized 文件可能大于 1 MiB；后续新生成 main/previous 合计最多 2 MiB。原有 crash handler 是紧急路径，仍不受普通事件预算控制，未声称完整 async-signal-safe 或 crash 连续增长也被限额。

报告只在用户点击时生成，不自动上传、不登录、不重启服务、不修改 profile。账号、密码、验证码、token 值、机器身份、DSID、完整 headers、raw vmmap 和 raw 系统日志不写入报告。recentEvents 是 SEP 文件尾部摘要，不代替原生 AMS 系统日志；失败、拒绝查询、未知结构保持 unknown / null，不报告为 ready 或登录成功。

## 原生接线研究的实际边界

- 293 本次 `Successful SRP!` 后，accountsd Store type 2 出现 `-45061` / AMS 307，App Store `AMSAnisetteErrorCode=-43004`；accountsd 没有实际 AMSStoreCompat 映射。证据 `.diag/20261222-appstore-current/`。
- Apple 原生 fixture 已证 `SSAccountStoreAuthKitHTTPHeadersKey` legacy options 解析、secure archive、request header 消费。新增研究继续证实 `AMSAuthenticateOptions` → `optionsDictionary` → `AccountStore` 使用 `AMSAuthenticateOptionsHTTPHeadersKey`。详见 `NATIVE-STORE-HEADER-ROUTE-20261222.md`。
- AuthKit result → 上述 normal options 通道仍未知。不能把 synthetic fixture 当真实登录，也没有加入猜测 key / 未知 adid packet。
- 进一步 adid 静态解码被自动审批检查以“可能存在网络安全风险”拒绝，该项已停止；拒绝后未通过其他工具继续该项分析。

## 验证与回滚

正式回归包含生产日志 helper 的 ASan/UBSan：连续 10000 次抑制后恢复、失败预留、8 线程突发、敏感字段、400 行轮换、链接和 FIFO 拒绝；AMS adapter 28 fixtures；既有 SEP 非 akd 退出范围；Apple 原生 header fixtures。GuestTools 报告 fixture 验证脱敏、未知字段、超时 / 截断、目录和文件权限，正式完整包再重编并核验平台、签名、trustcache、私有 state 排除和包归属。

候选安装前正常关闭 VM。保留已安装 293 完整包作为回滚，不修改 VM 数据盘和独立身份目录；回滚安装 293 后新报告功能和滚动日志恢复旧行为。报告保存在用户 `Library/Logs/VirtualMac/`，无需登录账户才能保存；目录必须是当前用户的私有真实目录，拒绝时不放宽权限。整包构建结果及指纹见 WORKLOG 最后一条，不用源码 / fixture 成功代替正常系统媒体 UI 验收。

## 已完成：build296

| 项目 | 结果 |
|---|---|
| 功能源 | `e8f666df6720edebadfc16c03b18334bc3fa0a9f`，已推送 |
| 包 | `VirtualMac_1.2.3_e8f666df67.deb` / `2:1.2.3+296.e8f666df67` |
| 大小 / SHA256 | 22,699,708 bytes / `f2b6553b060ffb32c896c19e5b43c61edebc70e60cd3bc5d440657d126561944` |
| GuestTools | `296-c2cae751c629c55a` |
| 整包检查 | 93 平台、91 trustcache 逐 CDHash、8 strict 签名、57 guest 文件私有状态排除、旧包归属交集 0 |
| 新功能入包 | SEP / SignIn 与本次编译库逐字相同且不同 293；37 语言内 2 个新报告文案齐全 |
| 交付 | repository release、飞牛本地、指定 iPad File Provider 三处 hash 相同；iPad uid/gid 501、0644 |
| 回滚 / 现场状态 | 293 包保留；未安装 296、未重启 VM / iPad；系统媒体正常 UI 登录未通过 |

848 个 tracked VirtualMac 源文件与冻结 HEAD 匹配。71 个未修改 runtime 缓存与已验 293 同 bytes，实际 App / Guest / hostSEP 重新编译；完整 14.5 ABI 因 DSC 不可用仍明确跳过。证据 `.diag/20261223-media-candidate-from293/final-verification-receipt.json`、`delivery-receipt.json`，目录名称不改变本次 12-22 交付时点。飞牛远端同步未核验。
