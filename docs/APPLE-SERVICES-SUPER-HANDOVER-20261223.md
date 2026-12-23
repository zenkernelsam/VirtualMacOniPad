# VirtualMac Apple 服务超级交接：303已安装，下一步验证代理请求

> 本文件为2026-12-23本轮自足交接入口。先读根AGENTS.md，再读本文。
> 用户要求本轮完成303检测后交接，原因是当前GPT访问慢；不要继续无人值守修改或重打包。
> 结论：**303已正确安装，原签storeuid里的新caller适配已实际安装；App Store正常登录尚未证明成功。**

## 1. 三分钟恢复事实

| 项目 | 最新状态 |
|---|---|
| 仓库 / 分支 | `/Users/ciscohe/Desktop/VirtualMacOniPad`，main，origin=`https://github.com/zenkernelsam/VirtualMacOniPad.git` |
| 本CLI | 就在iPad上的macOS客机，VirtualMac2,1 /15.6.1 /24G90，8核/10GB；客机操作用本地shell，不通过iPad注入 |
| 宿主 | iPad Pro M1 /iPadOS16.3 /Dopamine rootless；SSH本次`192.168.64.1:22`成功，2222为历史备用 |
| 当前安装包 | `2:1.2.3+303.84aa9390f4`，host App build303 |
| GuestTools / HostConfiguration | `303-89ef3f455a6ddb8e`，两侧一致 |
| 最新功能提交 | `84aa9390f42204f67b83e0f26f1d59a545c9c849`，已推送；后续文档提交不改变包来源/编号 |
| 303文件 | `VirtualMac_1.2.3_84aa9390f4.deb`，22,732,076bytes |
| 包SHA256 | `00115c41c57c845b3030b3c5fdf8d42406c267b1a180c1c1c68dcaa392fbdbb2` |
| 303检测 | 5个关键guest文件与303包内逐字一致，严格签名通过；不是host303/guest旧版 |
| iCloud | native provider ready/bound/storeReady=true，needsPreparation=false；Octagon Ready，CKKS23个ready |
| 新Store代理 | 原签storeuid实际映射AMS库；当前PID记录`installed/code0`，尚无begin/headers-ready/forwarded |
| account daemon | 原签accountsd仍有LV，AMS库未映射，不能当Store身份ready即已接线 |
| 当前VM布局 | 仅`Sequoia-SerialAux.bundle`；旧Sequoia退役盘已按用户要求永久删除，不可假设可恢复 |
| 本轮写入 | 只取证/文档；没重启VM/iPad/系统daemon，没改账号、keychain、profile、VM盘或运行中注入 |

密码在本会话用户消息中，**不写文档/源码/文件**；新agent没有上下文时向用户询问，不猜。SSH本次严格known-host核验，不用StrictHostKeyChecking=no。拔SIM时曾用192.168.68.66；当前不能复用那一时点网络配置。

## 2. 303首启实际证据（不要混用296旧PID）

本次客机boot时间21:20:13。以下PID仅描述取证窗口，后续先重新pgrep核路径/starttime：

| 进程 | PID / 开始时间 | 本次观测 |
|---|---|---|
| GuestTools | 826 /21:20:42 | initialized/provider/bridge稳定，早先511到826两次启动不等于系统崩溃 |
| akd | 1089 /21:21:10 | 原生路径正确，LV=0，实际映射AMS/SEP/SignIn（含GL为4库） |
| accountsd | 472 /21:20:30 | 原生路径/start稳定，LV=1，4库均未映射 |
| storeuid | 1192 /21:21:19 | 原生路径/start稳定，LV=0，4库实际映射；新client安装事件成功 |
| App Store | 初1191 | 在后续查询时已退出，vmmap255/ESRCH，状态unknown，不能说未映射或崩溃 |

`/tmp/virtualmac-store-client-events.log`本次149bytes、uid501、0600、nlink1，唯一事件：

```json
{"event":"installed","stage":"installed","code":0,"pid":1192,"role":"storeuid-client","time":67.083388}
```

这条记录证明新hook安装成功，**不证明已转发headers或登录**。`begin`、`headers-ready`、`forwarded`、`error`均尚未出现。SEP日志当前akd仅loaded/mem/receivers；其他PID的记录不得算作本次akd认证。

GuestTools stderr反复显示ready1/store1/policy1/bridge1/accountsd-adapter0，未见本次新failed/error/exception/timeout。最新10分钟log show exit0，363,839bytes，storeuid38/accountsd209/akd86/promotedcontentd2条加1metadata；未观察新SRP/Store认证结果。因此303最新状态是**安装与启动通过，新的正常登录回合未验**。

证据在`.diag/20261223-build303-live/`：

- `host-marker.json`、`guest-fingerprints.json`、`trust-summary.json`：版本、逐字指纹、Ready23。
- `native-mapping-summary.json`：PID/path/start/LV/映射的实际结果。
- `store-client-events-summary.json`、三个private日志副本：新installed事件。
- `startup-accounts.ndjson`、`startup-log-summary.json`：本次启动日志和摘要。
- raw文件0600、目录0700；不要公开或把完整账号日志入git。

本轮结束时没有需要继续的自有logstream采集。所有旧长采集有时限，不能假设下个agent到来仍活。

## 3. 已实锤的登录断点（296的真实密码回合）

不要按老文档里“密码未交给akd”修补。用户在296明确提交密码，完整链路如下：

| 2026-12-23时间 | 实际证据 |
|---|---|
| 00:02:12.661811 | akd2665收到密码，activity221645 |
| 00:02:45.528084 | 同akd `Successful SRP!`，密码认证成功 |
| 00:02:45.903320 | accountsd2109的originalOptions列12个AMS静态键，未观察研究中的HTTPHeaders键 |
| 00:02:46.324283 / .937579 | 原生Store/type2 Anisette headers失败-45061 |
| 00:02:46.921749 | 原生type2 provisioning |
| 00:02:47.199 / .202169 | 原Store HTTP200，但provisioning返回AMS307 |
| 00:02:47.956768 / .957051 | accountsd和App Store9786最终AMS307 /AMSAnisetteErrorCode=-43004 /AMSStatusCode200 |

adid2264与accountsd共享activity581847/582113，5条连接明确clientPID2109；adid错误到accountsd type2错误仅约1.1ms/0.184ms。这支持**该次实际Store请求经原生adid**。A7=2的含义未知，ClientProcessPath被private隐藏，不能据此推断packet格式/操作号/slot。

该回合caller=`com.apple.AppStore`，AMSUIAuthenticateTask在App Store本体中执行；本体LV=1，accountsd也LV=1、均未载入新AMS适配。没有独立Store J/F事件。slot数值未出现在新日志，旧探针slot=-1不能冒充此回合实测。

原回合在`.diag/appstore-live-20261222-235959/login.ndjson`，16MiB有界。该目录`focused-login.ndjson`从00:03:37才开始，**不覆盖原登录**。用verification-receipt、password-stage-summary、native-store-stage-metadata、adid-window/correlation-receipt追溯，不把后续窗口/293旧日志当296新回合。

## 4. 303究竟增加了什么

原签`storeuid`正常启动已能加载库，其`handleAuthenticateRequest:resultHandler:`和purchase delegate使用原AMSUIAuthenticateTask。它继承AMSAuthenticateTask、没有覆盖`_performAuthenticationUsingAccount:credentialSource:`；该原方法copy options、转换optionsDictionary、发原Accounts请求。

新`AMSStoreClientCompat.h`在此已证接口上实现：

1. consumer先核完整native path、VirtualMac2,1、15.6.1/24G90、VM=1、uid>=501、valid platform code flags、storeuid无LV；其他process不安装client role。
2. 每个请求必须实际accountType.identifier为iTunesStore或sandbox。nil/非Store/未知type走原方法，不发送S。
3. 返回原Apple AMSPromise，utility队列向已有token认证localhost provider读S，不在主线程等待。
4. 验证真实AMD-M80字符/60bytes、AMD32字符/24bytes canonical Base64，无控制字符；不借iPadMID、不填keybag、不构造假签名。
5. copy同多态class原options，仅大小写一致地替换2个AMD headers；其他headers/metadata保留。
6. specificself TLS栈只在原同步发送方法内提供copied options，finally恢复；不set共享task，不改account/source/密码。
7. finishWithPromise传原result/error，parent cancel传同一native child；失败finishWithError，不能常数成功。

已证明字段链：原HTTPHeaders→optionsDictionary→Accounts sanitizer→原NSXPCInterface→plugin request。**未证明直接App Store登录会委托storeuid**。因此303只能改进代理自己的回合，不能把本体保护门说成已解决，也不能报“最高概率xx%”。

底层8秒是每次socket I/O timeout，不是任务总8秒。不要添加未知packet、把SDK handle交native cleanup或更改全局AMFI。`VM_STORE_CLIENT_DISABLE=1`精确关闭client行为，整体回滚包也可退回。

## 5. 下一位agent任务顺序与数字闸门

### P0：先做一次303正常App Store登录验收

- 先启动有界collector，明确告诉用户“采集已运行”；再请用户正常输入密码/2FA，只需回报结果，不让用户发凭据。
- 捕获真实进程名`App Store`（含空格）、storeuid、AKAuthorizationRemoteViewService、akd、accountsd、adid、AMS相关服务。
- 新request必须按当前PID/path/start/activity关联；installed只是安装，不等于begin/forwarded。
- 若storeuid出现begin→headers-ready→forwarded，核同次accountsd options /StoreHTTP /AMS结果 /正常UI是否已登录。
- 若仍由App Store本体直接发出且无proxy事件，结论应为“303caller接线没被本次UI选择”；不要反复重装或重输密码来掩盖。
- 同时核OctagonReady/CKKS23，profile不重建，不退出iCloud，不清提示/AccountsDB。

### P1：只针对P0确定的断点继续

| 实际结果 | 下一步 |
|---|---|
| proxy未被调用 | 追已命名正常AMSUI/CommerceKit delegate入口，确认正常caller选择条件；不要触发购买/下载来伪造成功，不发猜测XPC |
| begin后error | 根据真实error/ABI/provider条件修，不回退host身份；验证copy、cancel、时间预算 |
| forwarded但Store仍SP失败 | 核原request headers/GUID/同profile一致性与server错误，保原网络编码/签名；不填keybag |
| 本体direct caller持续失败 | 原App Store/accountsd的LV/AMFI仍是实际部署门；寻找有证正常扩展/委托路径，未证则准确阻塞，不改签系统daemon |
| App Store登录成功 | 再独立验证Music/TV、下载/DRM/播放；登录成功不等于订阅与内容播放正常 |

### P2：原始用户需求尚欠验收

- iPad蜂窝热点+iPhone+VM共存：watcher源码已整合，最新真实有SIM切换验收未完成；当前Wi-Fi/NAT正常不能替代蜂窝热点。
- 上游netsflex的10提交此前已整合；新提交需diff取证，避免重复合并或覆盖账户/GPU基线。
- GPU/外设主线暂不扩；VMGPU黄金基线只读，macPad/Patch等外部仓库只读。

## 6. 安全边界和已被阻拦项目

| 项目 | 状态与影响 |
|---|---|
| adid更深混淆静态解码 | 既有自动审批拒绝“可能存在网络安全风险”；未重试/换工具继续同动作 |
| 303最终核验子任务 | 自动检查拒绝同类理由，没指出具体命令；未retry该turn。已生成包常规离线SHA/CDHash/签名/档案由root独立复核通过 |
| 普通用户vmmap adid | exit255；已授权本地sudo只读查询曾exit0解决，不是永久分析禁止 |
| 当前packet/provider注册接口 | 技术未知；正常metadata仅导出`__mh_execute_header`、无ObjC注册/可证provider setter，不发送猜测消息 |
| App Store/accountsd载库 | OS保护/部署门，不能等同工具审批拒绝；无AMS映射不唯一说明哪道门先拒 |
| CUA查看界面 | 辅助功能/录屏permission pending曾等待119秒拖住回复；不要再次用长等待拖住对话 |
| 子任务stream/decrypt失败 | 曾有基础设施错误，不是Apple认证或安全拒绝 |

不重签App Store/accountsd，不补fake entitlement，不全局关AMFI/LV，不猜内核/CSR位：bit8是ANY_RECOVERY_OS，非DYLD许可。iPad不重启系统服务/kill系统进程/写sysctl/NVRAM/内核或注入运行中进程。客机也不为本任务热注入，正常启动加载与自身fixture区分。

不沿用早期handover的killall/setup/PF/staged-password命令。fresh inode部署是重要教训，禁止同inode覆写已mmap库；当前303已正常安装，不需要手动热替换。安装新deb前用户正常关闭VM，preinst会终止VMM，不能在CLI客机活着时自行安装。

## 7. 本机文件和文档地图

| 文件 / 目录 | 用途 |
|---|---|
| `VirtualMac/vz/guest/AMSStoreClientCompat.h` | 新caller/S/AMSPromise/TLS/cancel，主修复 |
| `AMSStoreCompat.m` | accountsd原type2 header/provision/JF适配 + caller入口分派；在akd载库不启用 |
| `StoreProcessPolicy.h` | exact path/model/build/UID/VM/platform/LV门 |
| `IndependentIdentityClient.h` | token/loopback P/S/J/F/C framing，每I/O8秒 |
| `independent-identity-provider.mm` | 独立GS与Store profile、持久化、真实SDK、failclosed |
| `VirtualMacGuestToolsApp.m` | environment/升级/身份菜单/只读JSON报告，proxy mapped/install/forwarded分离 |
| `AccountDiagnosticLog.h` | 60秒普通256/重要64预算、私有有界轮换 |
| `VirtualMac/scripts/build-ipad-app.sh` | 自动重建GuestTools/hostSEP并包入宿主App |
| `.diag/20261223-store-caller-candidate/` | 已验303全部build/cache/source/verification/delivery receipt与脚本 |
| `docs/STORE-CALLER-CANDIDATE-20261223.md` | 新候选机制/风险/交付 |
| `docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md`§14 | 296密码成功→原adid Store失败最新审计 |
| `docs/APPLE-MEDIA-INDEPENDENT-IMPLEMENTATION.md` | 缺群友基础包时的自主路线 |
| `docs/HOTSPOT-COEXIST-HANDOVER.md` | 热点共存根因/修复/切换验收 |
| `docs/WORKLOG.md`末尾 | 最新事实与本交接，按时间读取 |

`.diag`gitignored，只在这台机器存在；换机器须主动拷必要证据/构建资产。群友目录`/Users/ciscohe/Desktop/VirtualMac-账号修复源码与说明-20261111.2`只读；没有.1基础包。其证据只证明iCloud/Octagon/23CKKS/重启，不证明三媒体全部登录；不要再让用户找不存在包。

303唯一VM在iPad `/var/mobile/Media/VirtualMac/Sequoia-SerialAux.bundle`。原`.RetiredVMs/Sequoia-20261220.bundle`已永久删除，原盘回滚不存在；只剩metadata证据。回滚“软件包”不等于回滚旧VM盘。

## 8. 只读取证与有界采集

```bash
cd /Users/ciscohe/Desktop/VirtualMacOniPad
cat /Library/VirtualMac/.build
pgrep -x akd
pgrep -x accountsd
pgrep -x storeuid
pgrep -x 'App Store'
/Library/VirtualMac/independent-identity-provider --status
```

不要打印launchctl完整env/token。使用GuestTools“生成 Apple 服务诊断报告”，用户主动保存到`~/Library/Logs/VirtualMac/AppleServices-*.json`，0700目录/0600文件，不自动上传。report未知应为null；currentpid与旧log、library与backup严格区分。

同机可复用现有有界collector，以下只生成新文件、不启动登录：

```bash
python3 - <<'PY'
from pathlib import Path
import time
repo = Path('/Users/ciscohe/Desktop/VirtualMacOniPad')
root = repo / '.diag' / ('appstore-live-' + time.strftime('%Y%m%d-%H%M%S'))
root.mkdir(); root.chmod(0o700)
source = (repo/'.diag/20261222-appstore-retry/capture-wide.py').read_text()
source = source.replace('login-wide','login').replace('capture-wide-state.json','capture-state.json')
(root/'capture.py').write_text(source)
(repo/'.diag/current-appstore-live-path.txt').write_text(str(root))
print(root)
PY
python3 "$(cat .diag/current-appstore-live-path.txt)/capture.py"
```

默认600秒/16MiB，raw0600；要在异步exec中启动，1秒yield后告诉用户可登录，每30–60秒给短进度，不能阻塞等待超过60秒。最大尺寸到达后可能丢后续raw，必要时另建focused捕获；保留原登录窗口，不拿后建focused冒充原证据。只结束collector自己的logstream，不kill系统daemon。

辅助：`log show --last 5m --style ndjson --info --debug --predicate 'process == "App Store" OR process == "storeuid" OR process == "akd" OR process == "accountsd" OR process == "adid"'`输出到新0600文件，用Python subprocess timeout约15秒。临时sample为只读但只在确实需要时做1–2秒；不要反复CPU压力/全FS扫描。

## 9. 改代码前与回归

先`git status --short`，保用户dirty文件。多步任务todo/数字闸门，AGENTS要求大量读证据可并行子任务，root抽验落地；别并发编8核全负载。

只对有证新功能写回归。已验正式脚本：

```bash
python3 VirtualMac/scripts/tests/test-store-client-compat.py
VM_STORE_TEST_SANITIZERS=address,undefined python3 VirtualMac/scripts/tests/test-ams-store-compat.py
python3 VirtualMac/scripts/tests/test-guest-apple-services-policy.py
python3 VirtualMac/scripts/tests/test-native-accounts-xpc-headers.py
python3 VirtualMac/scripts/tests/test-native-ams-header-options.py
python3 VirtualMac/scripts/tests/test-account-diagnostic-log.py
python3 VirtualMac/scripts/tests/test-sep-exit-scope.py
python3 VirtualMac/scripts/validate-localizations.py
xcrun clang -Wall -Wextra -Werror -fsanitize=address,undefined \
  VirtualMac/scripts/tests/store-process-policy-test.c -o /private/tmp/virtualmac-store-process-test
/private/tmp/virtualmac-store-process-test
```

15caller/28AMS、真实AppleAMSPromise结果/错误/取消、strict/ASan已过，不无理由再做真实SDK初始化/账号登录。native测试都是synthetic/self/fake endpoint，不当正常媒体已登录。主目标是P0现场请求证据，不是反复重跑同fixture。

功能完成后只`git add <明确文件>`、英文ASCII commit、立即`git push origin main`。**freeze commit后到App/包核验完成之间不要再提交文档**，build编号来自rev-list计数，App与package检查要求一致。

## 10. 同机下一完整候选怎么构建

303不需要因为交接文档HEAD增加再重打。只有新有意义源码变化并commit/push后才下一候选。

优先复用已验303未变VM/install/network/tweak缓存，App/GuestTools/AMS/provider/hostSEP必须新编。已验303缓存71MachO/101,602,933bytes匹配前包；不能复制旧App/guest“换编号”。若动VM/install/network源码，先重建相关依赖，不能还叫same-source cache。

以下准备独立新root，拷写CoW不会覆盖303；复制脚本只替换本地旧buildroot路径，archive脚本保留旧生成物，不用rm：

```bash
cd /Users/ciscohe/Desktop/VirtualMacOniPad
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export NUM_JOBS=5 CMAKE_BUILD_PARALLEL_LEVEL=5
export VZ_BUILD_ROOT="$PWD/.diag/store-candidate-$(date +%Y%m%d-%H%M%S)"
export VZ_PACKAGE_CLEANUP=0 VZ_PACKAGE_MIRROR=0
python3 - <<'PY'
from pathlib import Path
import os,subprocess,hashlib,json
repo=Path('/Users/ciscohe/Desktop/VirtualMacOniPad')
old=repo/'.diag/20261223-store-caller-candidate'
new=Path(os.environ['VZ_BUILD_ROOT']); new.mkdir(); (new/'logs').mkdir(); (new/'scripts').mkdir()
assets=[]
for component in ['ipad-vm','ipad-installation','ipad-network-helpers','ipad-network-sharing','ipad-tweak']:
    subprocess.run(['/bin/cp','-cR',str(old/component),str(new/component)],check=True)
    for source in (old/component).rglob('*'):
        if source.is_file() and not source.is_symlink():
            target=new/source.relative_to(old)
            digest=hashlib.sha256(source.read_bytes()).hexdigest()
            assert hashlib.sha256(target.read_bytes()).hexdigest()==digest
            assets.append({'path':str(source.relative_to(old)),'sha256':digest})
(new/'toolchain').symlink_to((old/'toolchain').resolve(),target_is_directory=True)
for name in ['archive-generated.py','build-ipad-deb-derived.sh','final-package-receipt.py','deliver-303.py']:
    text=(old/'scripts'/name).read_text().replace(str(old),str(new))
    (new/'scripts'/name).write_text(text)
(new/'input-receipt.json').write_text(json.dumps({'cached_from':str(old),'assets':assets,
    'required_source_check':'Compare cached component sources to303 before reusing; rebuild changed components'},indent=2))
print(new)
PY
taskpolicy -b bash VirtualMac/scripts/build-ipad-app.sh >"$VZ_BUILD_ROOT/logs/build-ipad-app-final.log" 2>&1
VZ_SKIP_REBUILD=1 taskpolicy -b bash "$VZ_BUILD_ROOT/scripts/build-ipad-deb-derived.sh" \
  >"$VZ_BUILD_ROOT/logs/build-ipad-deb-final.log" 2>&1
```

build-ipad-app自动新编GuestTools/hostSEP。`VZ_SKIP_REBUILD=1`只跳已缓存/已构建组件，**不是跳App重编**。默认包名由当前commit短hash生成，版本`2:1.2.3+<count>.<hash10>`；freeze期间不要改变HEAD。

缓存不能用时，全量入口是仓库`VirtualMac/setup.sh --non-interactive --skip-dependencies --xcode /Applications/Xcode.app`，或按依赖重建frameworks、VM、network helpers/sharing、installation、springboard tweak、App。需要`build/inputs/macos/22D68__MacOS`和toolchain/DSC；不要在iPad编译/下载1GB证据。查setup/组件脚本后再运行，仍限5jobs/background，避免绕开只读VMGPU基线。

## 11. 包核验闸门与receipt

构建exit0之后必须核：

| 检查 | 303参考值 |
|---|---|
| source freeze | 856trackedVirtualMacfiles与功能commit一致；保存新的git SHA/每源hash，不能沿用303结果 |
| App / Guest marker | App count等当前freeze计数；guest marker=`count-<GuestTools.tar.gz SHA前16>` |
| 平台 | 93个iPad MachO platform2/min14.5，full14.5ABI缺DSC明确跳过 |
| trustcache | 91条与package内ldid CDHash逐字一致 |
| 严格签名 | 8目标：hosthelper/sepinject、guestprovider/GuestTools/GL/SignIn/SEP/AMS |
| guest archive | 57文件，无identity/adi/token/profile/backup/log/ips/绝对路径/逃逸链接 |
| 包归属 | 与com.vm.sepbridge旧.list非目录路径交集0，新prefix专属；不添加伪Replaces/Conflicts掩盖 |
| 产物一致 | 包内AMS及GuestTools与新build同bytes，不同上版；架构正确 |
| provenance | 明确缓存前包和same-source校验，不保留虚旧VMbuildlog/52e等模板文字 |

离线解包示例（保持freeze HEAD）：

```bash
mkdir "$VZ_BUILD_ROOT/packaged-verification"
export CANDIDATE_DEB="$VZ_BUILD_ROOT/release/VirtualMac_1.2.3_$(git rev-parse --short=10 HEAD).deb"
test -f "$CANDIDATE_DEB"
dpkg-deb -x "$CANDIDATE_DEB" "$VZ_BUILD_ROOT/packaged-verification"
python3 "$VZ_BUILD_ROOT/scripts/final-package-receipt.py"
VZ_TEST_OUTPUT="$VZ_BUILD_ROOT" python3 VirtualMac/scripts/tests/package-ownership-test.py "$CANDIDATE_DEB"
```

`CANDIDATE_DEB`按实际输出确认，模板final-package脚本仅覆盖基础检查，需更新缓存provenance、核新source/新库，不假所有check已做。旧.list必要时通过只读SSH取得，按脚本实际第二参数提供；没有list只能说fixture过，不伪称实机交集。303完整参考在final-verification-receipt.json及logs/package-ownership-final.log，root曾独立复核91CDHash/8strict/57files。

## 12. 复制deb到用户指定iPad位置

固定目录（有空格）：

```text
/var/mobile/Containers/Shared/AppGroup/1B2AD29A-2C34-4770-86EC-E11CD02312FF/File Provider Storage/
```

本机release：`VirtualMac/build/release/`；飞牛本地：`/Users/ciscohe/Library/CloudStorage/飞牛同步-HomeNAS/VirtualMacOniPad_iOS/`。本地复制/hash一致不等于NAS远端已同步。

复用`$VZ_BUILD_ROOT/scripts/deliver-303.py`：它读取该root的final-verification-receipt.json确定新包名/大小/SHA，不固定303文件名；脚本内部rollback文字需改成真实保留的303/298/296，删除或重写旧`installed:false`是当次交付状态，不能影响正式receipt。

该脚本用严格SSH、`scp -O`带远端shell正确quote，上传唯一`.upload-<timestamp>`，在iPadPython先校hash/size/regularfile/nlink，再501:501/0644、rename正式文件。若正式名已存在，脚本拒绝覆盖；先只读核其hash，正确则跳传并写receipt，异常先归档不要rm。不要不核hash就强行覆盖。

密码由下一agent从用户获取，通过进程环境/交互安全使用，不写文件。工具无交互时可这样启动Python（getpass内容不进文档/源码）：

```bash
python3 - <<'PY'
import getpass,os,subprocess
from pathlib import Path
p=Path('/private/tmp/virtualmac-task-askpass.sh')
p.write_text('#!/bin/sh\nprintf \'%s\\n\' "$VM_TASK_SSH_PASSWORD"\n');p.chmod(0o700)
env=os.environ.copy();env['VM_TASK_SSH_PASSWORD']=getpass.getpass('iPad root SSH password: ')
env.update(SSH_ASKPASS=str(p),SSH_ASKPASS_REQUIRE='force',DISPLAY='virtualmac-task')
script=Path(env['VZ_BUILD_ROOT'])/'scripts/deliver-303.py'
subprocess.run(['python3',str(script)],env=env,check=True)
PY
```

同机此前用户已授权把最新deb复制此目录；不用再问上传许可。**安装是另一动作**：当前CLI跑在VM，不自行执行iPad dpkg安装/preinst；告诉用户正常关闭VM、退回iPad安装，再启动客机核marker。回滚旧deb不改独立identity/profile，保留已验包。

## 13. 给下一agent的启动prompt

```text
请先读AGENTS.md及docs/APPLE-SERVICES-SUPER-HANDOVER-20261223.md。
当前303已安装，Host/Guest marker303-89ef3f455a6ddb8e，原签storeuid当前1192
已安装caller hook，但无begin/headers-ready/forwarded；iCloudReady/CKKS23，
accountsd472原签LV1且无AMS映射。先重新核当前PID/path/start，不混296旧日志。
启动有界捕获，让用户做一次正常AppStore登录；按是否命中storeuid proxy选择下一步。
303是原签Store代理接线候选，直登是否会委托proxy未知，不宣称三媒体已通。
不重建身份/退出iCloud/改AccountsDB，不重签系统daemon/弱化AMFI/猜adidpacket/
运行中注入或iPad服务重启；既有adid深解自动审批拒绝未重试。
仅证据支持的新源码变化才构建下一候选，5jobs/background，freeze后App/Guest新编，
核source/platform/trustcache/signature/privateexclude/ownership，保留303回滚，
复制新deb到文档里的iPad FileProvider目录，不在运行VM时自行安装。
中文短进度每30–60秒；不要因工具等待界面权限再次拖住对话。完整证据在.diag本机。
```

本文件是接手基线，不是允许扩张到新系统保护绕过的授权。用户当下指令优先，新增事实先核验再更新WORKLOG；后续源码/文档提交英文message、立即push，不force、不混私人证据。
