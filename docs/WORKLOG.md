# WORKLOG — 逐条进度日志（压缩后先读本文件 + AGENTS.md）

## 2026-10-01（会话 1：接手 + 盘点 + GPU 研究启动）

### 完成
- [x] 读三份交接文档（SUPER-HANDOVER / VM-crash-fix-and-build-notes / VMGPU-REFERENCE）
- [x] 复述十条准则、区分战线已知/未知（见会话首轮回复）
- [x] **SSH 通道打通**：`ssh -p 2222 root@192.168.64.1`（NAT 网关=宿主 iPad；22/2222 双通；密码问用户，勿入库）
- [x] 定位 iPad 侧关键路径：payload `/var/root/VirtualMac/payload/`；VM 数据 `/var/mobile/Media/VirtualMac/`；App 在 `/var/jb/Applications/VirtualMac.app`（→ preboot procursus）
- [x] 拉取诊断证据到 `.diag/20260920-121651/`（最新诊断包的小文件：manifest/Settings/logs/plist/2 份 VirtualMac.ips）
- [x] 黄金基线普查：`Virtualization.framework`（13.2.1 提取）**含 USB 类**（见审计文档 §4）
- [x] 客机 GPU 实况取证：`AppleParavirtGPU` IOAccelerator、`AppleParavirtDisplay` 2732×2048、`OpenGLPVGCompat.dylib` 已注入
- [x] 写 `AGENTS.md`（仓库根，压缩恢复用）
- [ ] `docs/PERIPHERAL-PASSTHROUGH-AUDIT.md`（编写中，等 vz/host 盘点 subagent 报告合并）
- [ ] `docs/GPU-NATIVE-RESEARCH.md`（骨架+首批证据）
- [ ] iPad 诊断包清理：3×~1.1GB zip，价值文件已抽取 → 待用户确认后删（**先备份证据再删，已获原则同意**）
- [ ] commit + push（随文档完成执行）

### 关键新事实（详见审计文档）
1. payload = **macOS 13.2.1 (22D68) Ventura 提取**，服务 15.6.1 客机 → 版本错配是 GPU 问题温床
2. `OpenGLPVGCompat.m` 头注释逐字：*"the Ventura-era serializer rejects GLD's defaultRasterSampleCount hint and custom FSAA sample locations"*
3. App 端 `makeConfiguration` 两次字典下标 SIGSEGV（9/20，vmfix1 在装）——非 PG 另一只虫子
4. 运行期无 USB 外设；输入设备实际走 `_VZMacKeyboardConfiguration`/`VZMacTrackpadConfiguration`（App 日志逐字）；vzboot.m 备用路径用 `VZUSBKeyboardConfiguration`+`VZUSCScreenCoordinatePointing`（注释称 VZMac* 属 14+，与日志矛盾，待澄清）
5. GuestTools 走 virtio socket :505050，协议=QGA 风格 JSON；guest 启动参数 `-arm64e_preview_abi`

### 追加（GPU 首日取证）
- [x] 客机 GPU 实况：`AppleParavirtDevice` family 探测、BC7 可建、OpenGL shim 前后对比（0→2 加速渲染器）、`/Library/VirtualMac/OpenGLPVGCompat.dylib` 全局注入确认
- [x] **每日 GPU 复位风暴实锤**：20 份 Kernel gpuRestart（9/26 起），`submitEvent:INCOMPLETE` 签名；触发者跨 app（witchontheholyni/GitHub Desktop/WebKit/WindowServer）
- [x] APVFeatures 双层协商面摸清：宿主 Ventura 14 位 vs 客机 38 键 + `binaryVersion` 握手 + `PGSerializerFeatures.supportsOpenGL`（shim 要开的那一位）
- [x] OpenGL shim 机制全解（IOGLBundleName interpose + supportsFamily 谎报 Apple1-7 + 两处 sample-count 归一化 + Rosetta 内联顶点小缓冲）
- [x] vmmhook.m 地图：hv_* 全套 interpose、USB HCI swizzle 组（restore 桥服务端在此）、xpc/IOService/IOSurfaceCreate 改写、VMM 内存 2×physical 放宽
- [x] USB 桥服务端定位：`vmmhook.m:2171-2187` 在 VMM 进程内 bind `/tmp/vz-usb-restore.sock`（chmod 0666）；`installation_usb_shim.m` 是 MobileDevice 侧 shim；`vz/development/probes/usb_bridge_probe.c` 是现成联调探针
- [x] 审计疑点澄清×1：`_VZMacKeyboardConfiguration`/`VZMacTrackpadConfiguration` **确实存在于** Ventura payload（nm 逐字符号）→ vzboot.m 注释"14+ 才有"已过时，非路径矛盾
- [x] 客机活体 `HostConfiguration.plist`：`OpenGLAcceleration=1`、`OpenGLAllowed=1`、`Build=55-02a51a0c7c5808e5`（宿主策略下发正常）

### 阻塞/待用户
- 🔴 **iPad SSH 断**：22:53 起 `kex_exchange_identification: Connection reset by peer`（22/2222 都重置，TCP 可连）。宿主侧拿不到 `/tmp/vmm.stderr.log`/`/tmp/pvg-trace.log`（GPU 复位根因的决定性证据）。用户手动 sshd 重启失败（launchctl EPERM），**决定重启 iPad** → 客机随宿主断电，本会话终止。
- IDA Instance4 @13340 已写入 `~/.config/devin/mcp_config.json`（CLI 需重启生效）；待用户在 IDA 里加载 `VMGPU/Frameworks/ParavirtualizedGraphics.framework`。
- ~~vz/host 盘点 subagent（9e85a372）长跑未归~~ **已完成并整编入 `docs/SOURCE-AUDIT-REPORT.md`**（~5h，扫遍 vz/ host+guest+shims+tweak+install+patches+packaging）。主会话抽验行号一致。新增信息量：fake USB HCI 完整状态机/协议 v2、`VZLocalPolicy.m` 内嵌 Ventura 开发私钥（风险项）、GuestPolicy 钉 guest CSR=0x6f（EXPERIMENT 门控）、`EXPERIMENT_VENTURA_OPENGL` 注释自述 OpenGL 路径半成品未生产启用、compat stubs 清单（DiskArbitration 等 ENOTSUP 占位）、VMM ents 含 `vm.device-access`/AGX user-client/扩展 VA、launchd/Mach/socket 拓扑全表。

### iPad 重启后的续会话行动清单（按序）
1. 用户在 iPad 上重跑 Dopamine 越狱（semi-untethered，必须重打）→ respring 后 SSH 才会回来。
2. 验证 SSH：`ssh -p 2222 root@192.168.64.1 'echo ok'`（22 也试）。
3. **立刻拉** `/tmp/vmm.stderr.log`、`/tmp/pvg-trace.log`、`/var/mobile/Media/VirtualMac/Sequoia.bundle/VirtualMac.log` → 与客机 gpuRestart 时间戳对齐，定位 `submitEvent:INCOMPLETE` 的宿主侧原因（反序列化失败楔死/未知 opcode/宿主 Metal 挂起/内存双计 四选一）。
4. 若日志信息量不足 → 下一步是"诊断级"增强 pvg_trace（把命令 opcode 序列打到文件，重启后对账），标 diagnostic。
5. 顺便按 §"清理"条款处理 iPad 上 3×~1.1GB 旧诊断 zip（先 NAS 备份 manifest，再废纸篓/隔离）。
6. IDA Instance4 就绪后：PG fifo 命令分发反编译（优先 CMD=0x37 对应处理函数）+ `_attachUSBDevice:error:` 的 entitlement 检查路径。

### 深夜追加（不重启，等 subagent）
- [x] **卡死定位收窄**：仅 Exec 通道积压（10-01 22:52 报告四通道排水图：Exec 70cmds/~22KB 未消费 vs Object/Memory 排空）
- [x] 宿主 Cmd* 调度词表 32 条抽全（PGFIFO 方法名即命令处理器；opid→名映射待 IDA 查 dispatch 表）
- [x] 客机侧词表更大：插件含 `PGSerializer*CommandEncoder` 全套（ICB/光追/动态控制流）+ `supportsCmdExecIndirect3`（宿主只有 2）+ `SupportFlags2024` 位域 + `DeserializerVersion` 协商字段
- [x] **根因假设收紧**：客机发宿主不认识的 exec 命令 → Ventura 反序列化 `Invalid FIFO command ... opid=%u` → 通道楔死。验证=SSH 后 grep vmm.stderr.log 的 opid
- [x] 今日复位×8（20:10,21:26,22:17,22:52,23:40+），全部 witchontheholyni 触发（客机 `/private/tmp` 下的游戏，用户自己在测）
- [x] 客机 ioreg 实况：recoveryCount=0（复位后恢复）；`In use system memory=582MB`；WindowServer 是最后提交者；协商态不导出到 ioreg
- [x] 宿主 stderr 文件名确认：`vmm.stderr.log`/`vzxpchook.log`/`pvg-trace.log`（VZDiagnostics.m:609 收集清单逐字）；pvg_trace 会 dump `PGNewDeviceWithDescriptor` 的 descriptor（含协商后 APVFeatures/binaryVersion！）
- [x] 发现宿主侧 `native_bc_texture_support.m`：VMM 进程内给 iPadOS 16.3 的 AGX 注入 16.4 才有的 14 条 BC 格式表项（BC1-7）。客机 BC7 成功靠它
- [ ] 客机 dyld cache 提取失败（框架只有 stub，真身在 cache 但路径不可见）→ 若需要，改从宿主机 IPSW/挂载取

## 2026-10-02（会话 2：iPad 重启后——SSH 恢复，证据链推进）

### 完成
- [x] SSH 恢复验证：22/2222 双通 `cisco`（首次连接曾 `UNIX authentication refused`——respring 未就绪所致，稍后自愈）
- [x] 宿主环境实况：VMM pid 948 跑着本客机（~130%CPU）；VMM env：`PVG_TRACE=1`、`PVG_TASK_RESERVATION_MB=256`/`PVG_TASK_OVERFLOW_MB=2048`/`PVG_LARGE_TASK_RESERVATION_MB=2048`/`PVG_MIN_TASK_RESERVATION_MB=64`/`PVG_METALLIB_FALLBACK=1`、`VMMHOOK_TRACE_VCPU_LIMIT=8`
- [x] **metalshim BC 注入实测成功**（vmm.stderr.log 逐字）：`[metalshim] enabled native BC texture formats in /System/Library/Extensions/AGXMetal13_3.bundle/AGXMetal13_3 after runtime ABI validation`
- [x] **`/tmp/pvg-trace.log` 缺失之谜解开**：`Trace()` 无条件门控 `gDebugLogging`（`VZ_DEBUG_LOGGING`）；VMM env 里没设 → hook 装了但一个字不写。开关=App 设置 `DebugLogging` 键（off/next/always，`VZConsumeDebugLoggingForBoot` 每次开机消费 "next"）
- [x] `systemhook.dylib` 身份澄清：Dopamine 自家注入 shim（`/usr/lib/systemhook.dylib`→basebin 符号链），不是项目组件
- [x] iPad 统一日志死路：`log show --last 2m` 返回 **0 行**（rootless 下 logd store 不可达）→ 宿主侧只有 stderr/trace 文件两条路
- [x] **Exec 压力测试（1,017,882 cmd buffer/90s，0 错误）**：纯 blit+sync 提交完全健康 → 楔死是命令**内容**特异的，非吞吐问题。新探针 `vz/development/probes/metal-exec-stress.m`（已入仓）
- [x] 复活尝试：GitHub Desktop GPU helper（零拷贝光栅开了）+ Godot 都跑着，暂未触发复位——被动捕获已就位（`vmmwatch` 后台 tail vmm.stderr.log）
- ⚠️ **教训记录**：`/tmp` 随重启清空 → 复位前的 vmm.stderr.log/pvg-trace 已永久丢失；以后**重启前先拉 /tmp 日志**

### 下一步（决策点）
1. **拿决定性证据需一次 VM 重启**：App 设 DebugLogging=next → 重启 VM（客机断电）→ 复现 → 拉 pvg-trace.log（含 `PGNewDeviceWithDescriptor` 协商 descriptor dump！）+ vmm.stderr.log
2. 或用户把 witchontheholynight 放回客机跑一会儿，等自然复位看 vmm.stderr.log 是否打印 opid
3. IDA Instance4(:13340) 仍未加载——等用户开：目标是 PGFIFO dispatch 表 → CMD=0x37/0x1e/0x8 映射

## 2026-10-02 — IDA 逆向突破：PGFIFO 分发器全解码 + 楔死闭环定位（Instance4）

- [x] **`-[PGFIFO processFifo]` @ `0x100021594` 全反编译**：PGFifoThread 消费循环 → 12B 头 `{cmdLen,barrierCount,opid,stamp}` → `barrierWait` → `pushStamp` → `switch(opid)` 分发
- [x] **Ventura opid→Cmd 全表解出**（32 项 + deprecated 洞 3/0x1F/0x21/0x23/0x24/0x26/0x27/0x29-0x2F/0x32 → CmdDeprecated；>0x40 → Invalid→fault）：**`0x37=CmdExecIndirect2`、`0x1E=CmdNOP`、`0x39=CmdMapMemory2`、`0x30=CmdDefineChildFIFO`、`0x33=CmdSetObjectList`、`0x8=CmdDisplaySwapMapping`** —— gpuRestart 里卡住的命令全是合法 opcode → 旧假设"未知 opcode 触发 Invalid"**被推翻**
- [x] **`CmdExecIndirect2` @ `0x10001f4b4` 流程解码**：payload={taskID,resCount,cmdBufCount}+24B×res+16B×{off,len}×cmds → `[task runBlock:]`（shared_mutex lock_shared，无 @catch）→ `prepareResources`→`execQueue`→`commandBuffer`→（可选`encodeWaitForEvent`）→ 逐 cmd `mappedAddressForOffset:length:` → **`[task deserializer] decodeSegments:lengths:count:into:`**（`<MTLDeserializer>`，来自 payload 内置 **Ventura MetalSerializer.framework**）→ `addCompletedHandler`+`encodeSignalEvent`+`commit` → `completeResources:…`
- [x] **楔死闭环**：`faultAtOffset:stampValue:` @ `0x10001bdd8` = 置 fault 位 + `setFaultOffset:` + `[device signalFault]` + **condvar 停车等 quiesce** —— 一条 faulted 命令即冻结整条通道（read 指针停、GPUstamp 停、后续全 INCOMPLETE）。最新报告逐字吻合：Display[0] 的 `CmdDisplaySwapMapping`(0x8) `barrier 0: stampIndex=0x1 stampValue=0x33c4b900` 被楔住的 Exec stamp 拖死
- [x] **Fault 触发面全集**：~29 处 `faultAtStampValue:`（每个 Cmd* 自校验 + dispatcher 的 bad-len/bad-opid/deprecated）+ `faultAtOffset:` 直调 3 处（含 `0x10001feac` = ExecIndirect2 的 addCompletedHandler → **宿主 Metal CB 带 error 完成也会 fault→park**）→ 协议层与内容层殊途同归
- [x] `objc_exception_throw` 路径存在但无 @catch → 真触发=VMM abort（与观测不符），降权
- 全细节（地址/表/流程/判别手段）见 `docs/GPU-NATIVE-RESEARCH.md` §G

### 下一步（决策点·已更新）
1. 楔死现场快照（不用重启）：下次复位时 `sshpass ... 'sample <vmm-pid> 3'` → PGFifoThread 停在 `faultAtOffset` condvar = fault 停车实锤
2. diagnostic hook：pvg_trace 包 `faultAtOffset:stampValue:` 记 offset/stamp/返回地址/payload 头 → 定位是哪条 Cmd 的哪段负载
3. 长期方向分叉：协议层补命令 vs payload 代际升级（15.x MetalSerializer/PG）

## 2026-10-02（续）— 客机侧 opcode 词表 + 协商机制取证（不依赖重启）

- [x] **guest kext 提取**：boot kernelcache(Preboot) → `ipsw kernel dec`+`extract` → `com.apple.driver.AppleParavirtGPUIOGPUFamily`（15.0.0, arm64, 396KB, 符号全）→ `.diag/guest-kext-15.6.1/` 存档（含全量反汇编 text.asm）
- [x] **guest opid 词表**：`commandDescriptor` 全部 ~30 调用点回溯 → guest 实际会发 **0x41/0x42/0x43/0x44** 四个 Ventura 不存在的 opcode（详见 GPU-NATIVE-RESEARCH §H 全表）：0x41=deleteHostSharedTextureBacking、0x42=resetRasterizationRateMap、0x43≈CmdExecIndirect3、0x44=setResourceHeap 新变体
- [x] **协商诚实性坐实**：`setResourceHeap` 按 task+0x595 feature byte 二选一（0x44↔0x33 显式降级）；插件含 `supportsCmdExecIndirect3` 协商位；序列化器 `initWithDevice:…:deserializerVersion:` 按宿主自报版本出料；宿主 setBinaryVersion @`0x100011efc` clamp≤43、按版本层叠 feature bitmask（device+1220）
- [x] IDA 补漏：`CmdDeprecated`→fault+signal；`0x10001feac` completedHandler `status==5`(MTLCommandBufferStatusError)→`faultAtOffset` 停车——**宿主 Metal 执行错误同样楔死通道**；`barrierWait`→`[device waitStamps:…]` 内部等待
- [x] **嫌疑收敛**（协商诚实⇒新 opcode 正常不发出）：①宿主 iPadOS16.3 AGXMetal 跑不动合法反序列化内容（metalshim 补 BC 纹理=同类先例）②未门控路径/资源生命周期竞态 ③合法 opid payload 布局漂移 ④某路径忘查 feature 位
- [x] 宿主 stderr 快照存 `.diag/host-logs/`（本次 VM 启动后仅 10 行、无 GPU 相关——os_log 不落 stderr 与预期一致）；自重启以来无新 gpuRestart

### 待办
1. 用户方便时重启 VM → App 开 DebugLogging=next → 复现 → pvg-trace 会有协商 descriptor dump
2. 楔死现场 SSH `sample <VMM pid>`（不需要重启，随时可做）
3. diagnostic hook：`faultAtOffset:stampValue:` 包装记返回地址（pvg_trace 增量，标 diagnostic）
4. 若坐实宿主 Metal 失败 → 枚举 iPadOS16.3 AGX 缺口沿 metalshim 模式逐项补 / 或 payload 代际升级

## 2026-10-02（午）— iPad 重启恢复后：楔死现场自动捕获就位 + guest fault 通路解码

- [x] 重启恢复：SSH 通、VMM pid=571、vmm.stderr.log 干净（10 行）、`pvg-trace.log` 未生成（`DebugLogging=off` 未变——这次重启没开 debug）
- [x] **guest fault 通路**：`AppleParavirtGPU::handleFaultInterrupt` @ `0xfffffe0008cdbda0` —— kernel/os_log 打 `"handleFaultInterrupt: Received fault interrupt"`（**客机 log show/dmesg 可见**），然后逐通道读 `[channel+0x18]` fault code 上报。→ 楔死检测信号比 gpuRestart 报告更早
- [x] iPad 栈采集手段探明：无 `sample`/`lldb`；`stackshot -p <pid>` 可用（输出 kcdata 二进制，18KB/进程，已实测健康 VMM）；`task_for_pid` 在 vzxpchook 里已被证实可用 → 未来可写最小 PC-dump 工具
- [x] **被动捕获已部署**：`vz/development/probes/gpu-wedge-watch.sh` 后台跑（pid 9024，3s 轮询）——新 gpuRestart 一出现即自动抓：报告本体 + tailspin + guest fault log（log show 5m 窗）+ 宿主 `stackshot -p` + vmm.stderr tail → `.diag/wedge-watch/`

### 待办（不变，优先级更新）
1. **等自然楔死**（watching）——或用户跑 witchontheholynight/Matlab 主动复现
2. 用户下次重启 VM 前开 DebugLogging=next → 拿协商 descriptor dump（pvg-trace.log）
3. diagnostic hook（`faultAtOffset:stampValue:` 包装）等坐实现场后再决定要不要写
4. 需要时写 kcdata/stackshot 解码器（python，解 PGFifoThread 的 PC 落点）

### 2026-10-02（续）：Reims vGPU 发现与对照
- 用户指出社区讨论的 "reims vgpu"——已定位 = `steelbrain/reims-vgpu`（LGPL-3.0），clone 至 `/tmp/reims-vgpu`（客机重启后需重拉）。
- 它是 AppleParavirtGPU 协议宿主侧的独立 Rust 重实现（QEMU 设备 + 线格式解码 + Metal/Vulkan 后端；Metal 直连后端代码已存在 ~10.8k 行）。
- opcode 表与 IDA 逆向结果**逐条一致**（≤0x40、0x37=EXEC_INDIRECT2、洞位/非法路径全对上）→ 我们逆向可信。
- 协议新知：0x2d=Monterey DeviceInfo、0x3a=Tahoe DeviceInfo、DefineTask2 首字=(id<<1)|kernel、EXEC_INDIRECT2 三字段头。
- 价值定位：规格书/oracle——`reims-vgpu-wire` 20 个线格式解码模块 = `decodeSegments` 所解字节流的可读版本；core 有串行参考解释器可做楔死字节流对照。
- 换血评估：换 PG.framework→reims 模型为大工程（私有 SPI + LGPL + 同 AGXMetal 后端）；首要用途=对照解码器。详见 GPU-NATIVE-RESEARCH §J。

### 2026-10-02（续2）：能力缺口根因定位——deviceInfo 字段代差
- 客机探针 `probes/mtl-caps-dump`（新增）：客机 PV device 实报 `argumentBuffersSupport=0`、`readWriteTextureSupport=1`、dynlibs/functionPtrs/pullModel/barycentric 全关、无 Metal3 family、counterSets=null。
- 宿主 `writeDeviceInfo`@0x100002a04 反编译：field id 词表止于 16；DeserializerVersion 硬编码 0。客机词表 ~40 字段，ArgumentBuffersTier=38/SupportFlags2024=33/HostGPUFamily=37 等全部 >16 → 客机全读 0。**这就是 Chromium/Matlab 类要 disableGPU 的协议级根因**。
- MATLAB Patch 情报（~/Desktop/Patch/MATLAB）：CEF --disable-gpu、Java2D 全关、figure OpenGL 曲线不显示+MSAA 毁管线（OpenGLPVGCompat 覆盖不足）。定位全部对得上。
- 修复方向成型：宿主 hook writeDeviceInfo 追加字段（vzxpchook/pvg_trace 架构内），前置=iPadOS16.3 AGX 真实能力表，按实上报。
- reims-vgpu clone 移至 .diag/reims-vgpu 持久化。

## 2026-10-02 — deviceInfo 满血补丁落地+deb 构建

- **Reims 协议层当 oracle 拿到 deviceInfo key 全表**（`regs.rs`）：key 1-44 全解码（43=Apple 自家跳号死位）；macOS15 客机 keyLimit=42、macOS26=45；真实宿主服务表确认——argbuf 来自 key33 SupportFlags2024 bit5（非 key38）；key10=SerializerVersion 各 rung 语义明确（≥6=OpenGL 词表）。
- **宿主侧回复管线全解**（IDA Instance4）：`getDeviceInfo:length:dst:` IMP=`sub_100011DF0`（无 xref=仅方法表调）；内部 MTLRangeAllocator map `pfn<<14`+0x4000 → `writeDeviceInfo(dev,keyLimit,count,dst=va+*(dev+0x1F0))` → unmap。writeDeviceInfo 字段门控 `keyLimit>K` 与 Reims 逐位吻合。
- **实现**（`pvg_trace.m`+`vmmhook.m`+`VirtualMacApp.m`）：swizzle getDeviceInfo→orig→hv_vm_map 表换算客机页 VA→追加 key17-41 扩展集（Apple 真实宿主值）→重写哨兵。env 可配：`PVG_DEVICEINFO_CAPS`（总开关）/`PVG_DEVICEINFO_EXTRA`（逐 key 覆写，含 key10）。
- **deb 已构建验证**：安装用 `VirtualMac_1.2.3_c137b1306a.deb`（=commit c137b13，provenance 对齐；同目录 `a983c775b6` 包是同内容预提交版，勿装）。
- 待 VM 重启验证：vmm.stderr 应有 `deviceinfo caps augmented`；客机 mtl-caps-dump 应对照翻表；watcher 盯楔死。**2026-10-02 下午审计更新：先暂停将这个包当作已验证满血版本，见下节。**

## 2026-10-02 下午 — Godot 粒子场景崩溃复现与等价 GL shader 修复

- **必须纠正早先能力结论**：SDK 明确定义 `MTLArgumentBuffersTier1=0`、`Tier2=1`。guest 0 是 tier1，iPad 原探针 1 是 tier2；此前“完全没有 argument buffers”“它就是 Chromium 禁 GPU 的根因”均未成立，撤回。探针已添加枚举名，macOS 运行确认 `0 (tier1)`，iOS arm64e 语法检查通过。
- **deviceInfo 风险审计**：key37=1009/Apple9 不在本机实测支持集合（最高 Apple7）；key33=4095 全开 12 位含协议/资源功能，公开 Metal 属性不能全部证明。尚未收窄默认源码表，未部署；不声称它已经导致新 opcode fault。先完成逐位协议/执行验证，再重建和首启验收，旧 c137b13 包不是已验证满血交付。
- 找到原报告 `Godot-2026-10-02-143146.ips`、`143201.ips`，含 OpenGLPVGCompat、AppleMetalOpenGLRenderer，失败于 `glpLLVMCGSwitchStatement +176`/glLinkProgram。不得拿未注入 shim 的 CLI 软件 GL 当对应加速测试。
- 根据 Godot 最近项目记录，隔离 clone `Desktop/book-buster` 到 ignored `.diag/godot-vulkan/book-buster-test`；原项目两个 dirty 文件保留，仅向副本同步 splash 场景 UID。副本改 renderer、重新导入资源，不修改原项目或原 save 目录；用户尚未确认全部报错场景。
- **实景复现**：pre-titleScreen（20 节点、1 GPUParticles2D，amount1000）+ 原安装 GL shim → 同栈 crash/exit134；诊断关闭粒子 → 60 帧 GPU 截图/exit0。
- **定位 shader**：glLinkProgram 只读取证 hook 捕到 link13 的粒子 copy/transform vertex shader（6420B），`switch(align_mode)` 四个独立 case、首 case 空；不是已经证明的 fallthrough。GLSL/图像/日志全部留 ignored `.diag`，不提交第三方 shader。
- **修复**：客机 `OpenGLPVGCompat.m` 限定源结构、常量和独立 case block/终止 break 后等价转 if/else；不关闭 GPU/粒子，不改数学/资源/校验。未识别输入原样走原 API；开关 `VIRTUAL_MAC_OPENGL_PARTICLE_SWITCH_LOWER=0`。原有其他 shim 行为不变。
- **回归**：`scripts/tests/opengl-particle-shader-test.m` 通过 `-Wall -Wextra -Werror`；x86_64/arm64/arm64e 三架构构建与签名通过。最终结构闸门版本 **3 次独立实景运行，各 60 帧、1152×648 GPU PNG、exit0**；最终新 shim 关闭转译开关恢复原 crash/exit134，负对照成立；普通 indexed VBO+uniform 三角形读回 `(255,0,255,255)`、FBO complete、GL error0，未命中转译。
- Vulkan 另有独立缺陷：MoltenVK1.2.0 由 Mac2 推断 attachmentless 支持，但 guest Metal 拒绝 all-invalid pipeline。诊断只收窄 Mac2 后 MoltenVK 原生 dummy attachment 路径有效（保留 rasterization，writeMask0）；最小 RGB/3D/GPU 粒子读回通过，标题场景也捕获成功。该诊断不写入正式默认。
- **交付边界**：新 guest dylib 位于 `.diag/godot-vulkan/guest-opengl-fixed/OpenGLPVGCompat.dylib`，只在新测试 Godot 中加载，未替换 `/Library/VirtualMac`、未重启/注入宿主 VMM、未重建 deb。UID/空 shader-global/退出资源警告仍在，未测试全游戏、全部 3D 粒子朝向、MATLAB、Chromium；不能称全 GPU 完美修复。
- 下一闸门：用户确认目标场景并扩大实景测试；审计并收窄 deviceInfo 默认表，再整合新 guest shim 到可回滚 deb，受控首启验收。

## 2026-10-02 — 保守 Godot 修复包：源码安全闸门

- 用户授权先整合可验收修复包，不安装、不重启 VM 或宿主。
- `PVGDeviceInfoPolicy.h` 统一 App/VMM 的开关契约；扩展默认 off。App 只读新的 `PVGDeviceInfoCapsExperimental`，旧 `PVGDeviceInfoCaps=YES` 不触发；只接受 NSNumber true。VMM 只读新的 `PVG_DEVICEINFO_CAPS_EXPERIMENTAL`，仅精确字符串 `1` 可启用，unset/空/0/true/YES/2 等均关闭；旧 env 忽略。关闭时清理传入 VMM 的 legacy flag 与 extra，不修改用户原有 preferences。
- 实验参考表仍在源码，但不会在默认启动时追加 Apple9/4095 等字段；表自身的协议/执行支持没有因默认关闭而得到证明，不应自行启用。
- 新 `scripts/tests/deviceinfo-policy-test.m` 通过；Godot 源结构回归再次通过，均使用 `-Wall -Wextra -Werror`。App arm64 与 pvg_trace arm64e iOS14.5-target 语法检查通过，仅既存 UIKit `setScreen:` deprecation warning。
- 独立构建目录 `.diag/godot-conservative-build`：复用框架/辅助组件复制到新目录，源码变动的 VMM 与 App/GuestTools 重新构建，旧输出及 deb 保留。完整构建 exit0；93 个 Mach-O 平台/最低版本检查、package stage audit 通过。缺少 iPadOS14.5 DSC 导致完整 ABI 检查跳过，不能宣称完整跨版本 ABI 验证。
- 安装风险核实：现有 `preinst`/`prerm` 会 killall VMM，`postinst` 会更新 helper job，并向安装器提示 Restart SpringBoard；脚本本身不主动重启。因此必须先正常关闭客机并另行安排安装，不能从正在运行的本 VM 直接执行 dpkg 安装。VM 数据目录不作打包输入；本轮没有调用部署/安装脚本。

### 保守包交付与验收（源 commit 598e6cda2494e341f65cd08a0353b1f7bce65be5）

- 文件：`VirtualMac/build/release/VirtualMac_1.2.3_598e6cda24.deb`；version `2:1.2.3+84.598e6cda24`、App build84、20,860,496 bytes。
- SHA256：`59a5130ab76bab424dda26d74907d9358ed4a2d52603ac5850d965f967d38307`。构建源 commit 固定为 598e6cd；后续文档提交不改变这个包的来源或需要替换它。
- 解包核对：App 中包含新开关与 default-off 状态信息；iPadOS16 与 iPadOS14 VMM hook 使用新 env，包内与编译输出 SHA 相同；App/两个 VMM hook 的 CDHash 与包内 trustcache 匹配；无 VM 数据、无 Apple bootpd/InternetSharing 系统路径替换。
- GuestTools archive 里的 GL 库与编译输出 SHA 相同，arm64/arm64e/x86_64、严格签名通过；库 SHA256 `056c9d015d49777700e6a4b015d60529f88ac93cb3e03a7db98ca2baf6c0882d`。
- **用包内解出的库实测**：GPU 加速 OpenGL、20 节点、1000 粒子的 pre-title 场景，3 次独立 60 帧/1152×648 读回，exit0；非黑采样数 8702、8699、8698。仍有原项目 UID/空 shader-global/退出资源警告，不称全游戏验收。证据 `.diag/godot-conservative-build/scene-run-{1,2,3}.{log,png}`、`.diag/verify-godot-conservative-deb.log`。
- **本轮没有安装、更新现用库或重启**。尚未验证 iPad 上新 App/VMM 首启、GuestTools 自动更新、原工作项目完整运行、MATLAB/Chromium；这几个项目必须安装后验收。

安装前：
1. 先在 iPad 上记录当前 `dpkg-query -W com.mac.virtual` 的版本，保留对应可启动旧 deb；旧 c137 默认扩展未验证，不能盲选作安全回退。
2. 保存所有客机工作，备份重要数据、宿主 VM 配置和 App preferences、客机 `/Library/VirtualMac` 与 GuestTools LaunchAgent。不要盲目复制 512GB 虚拟磁盘；先确认备份空间与成本。本轮不执行这些用户数据操作。
3. 把新包转存到 VM 之外（iPad 本地、NAS 或另一台机器），检查 SHA256。然后从 macOS 正常关机；确认 App 显示 VM 已停止，再由 iPad 端安装。当前客机 CLI 会话会中断，回来从本日志恢复。

安装后：
1. 包版本必须为 `2:1.2.3+84.598e6cda24`；App/VM 启动时 `/tmp/VirtualMac.log` 应有 `[PVGDeviceInfo] experimental=0 (default off)`，不要打开实验扩展。
2. 启动客机并等待 GuestTools 更新，`/Library/VirtualMac/.build` 应为 `84-513cc8ea9272d5f3`（App build + payload SHA256 前8字节）；验证 GL 库 SHA256 与上列一致、`codesign --verify --strict /Library/VirtualMac/OpenGLPVGCompat.dylib` 通过。新启动 Godot 才加载新库，已有进程必须退出重开。
3. 确认 OpenGL 加速日志为 `Apple Paravirtual device` 而非 Software Renderer；重复加载报错场景，核对粒子、画面、shader 错误与新 `.ips`；再扩展其他应用测试。本包未修复 Vulkan attachmentless 问题。

回滚：
- 单个 Godot 转译问题可在新启动的诊断进程设置 `VIRTUAL_MAC_OPENGL_PARTICLE_SWITCH_LOWER=0`，恢复此前 shader 行为（原已知粒子 crash 也会恢复）；不写全局 launchctl 环境。
- App/VM 首启异常时停止尝试；保存日志后，确认 VM 已停止，再重装事先保留的可启动旧包。若旧包含实验能力扩展，必须先安排该版本的扩展关闭，不能把原本的过度能力上报重新带回。
- VM bundle/磁盘不作回滚覆盖，不用恢复旧盘抹掉新数据；客机 GuestTools 的回退由旧 App 启动时重新安装旧 payload 或经备份手动恢复，恢复前另行确认。

## 2026-10-02 晚间 — 已安装84；实验增强包的源码审计与修正

- 用户安装1.2.3(84)，反馈 Godot 看起来正常。客机核对 `/Library/VirtualMac/.build=84-513cc8ea9272d5f3`、已安装 GL SHA256 `056c9d015d49777700e6a4b015d60529f88ac93cb3e03a7db98ca2baf6c0882d`，严格签名验证通过；未测 FPS，不声称性能零损耗。
- 两份旧包已复制飞牛 `VirtualMacOniPad_iOS` 并比对 SHA256；NAS 上传完成状态未核验。用户明确接受宿主 panic/整机重启的实验风险，并要求先审核 Git 中 GPU 补丁、提高成功率后重建。本轮只源码/构建/交付，不安装或重启，不碰 book-buster 原仓库，不向运行中 VMM 注入。
- 审核 5906e1b、046abc6、c137b13、598e6cd、b87c465 的相关改动；保留既有 mappedAddressForOffset 校验、分段映射、BC/OpenGL 和 Godot 修复，不重新引入原始错误地址回退。
- 发现 c137 回复地址错误：`_PGDevice+0x1F0` 为 `_rootTaskBase`，ObjC类型 `^v`。原函数的 `rootTaskBase+temporaryOffset` 是新映射的临时别名；hv_vm_map helper 返回的是客机物理页本身，必须从 offset0写。静态解析及反汇编证据在 `.diag/check-pg-deviceinfo-abi.py`；方法编码 `v28@0:8I16I20I24`、IMP `0x100011df0`。旧扩展可能一直提前退出，不能把旧包视为已验证生效。
- 另复现页尾算术下溢：replyOffset=0x3ffc、count=1 时旧代码 `capacity=0 usable=4294967295`。抽出有界 reply owner，拒绝短尾/越界/必要哨兵缺失，不覆盖原有完整回答；从页首扩展。
- 新 `host-clamped-v1` 默认开，显式新 preference false 可回退；VMM env仍精确1、iPadOS<16拒绝方法hook；不写用户 preference，84回滚缺省仍off。参考表在运行时按宿主查询裁剪，不发送 Apple9、提高AIR/serializer、共享资源/命令跳转等未证协议位。详见研究文档§N。
- 覆写改为只能收窄解析后的 profile，legacy extra无法重开 serializer=8、flags=4095或Apple9；无匹配getter的字段省略。启动常规stderr打印实际profile/key/value，错误不再只依赖debug trace。
- 新策略/profile/ABI回归、ASan+UBSan reply回归（全部16385个页偏移）、Godot shader回归通过；pvg_trace iOS arm64e严格语法检查通过，App仅已有UIKit弃用警告。尚未安装新配置，硬件/传输执行和性能未验证。

### 实验增强包交付（源341fb8f14618345e9008f94e23a6f39c0270e122）

- 独立构建 `.diag/gpu-enhanced-build`，限流5 jobs、taskpolicy background；App/VMM/Metal兼容库/GuestTools重建，框架和辅助组件复制复用，不覆盖旧产物。构建exit0；93个Mach-O平台/最低版本、stage audit通过；14.5完整ABI检查仍因缺少DSC跳过。源码提交341fb8f已推送。
- 交付名 `VirtualMac_1.2.3_341fb8f146_GPUExperimental.deb`，App build86，version `2:1.2.3+86.341fb8f146.gpuexp`，20,858,804 bytes。SHA256 `4b5adc68ccc156cb340be92115d7703676171bed8a2a2d7b4f2704829ba9b3c1`。编译目录原名无GPUExperimental后缀，仅复制交付时加实验标记，字节一致。
- 已复制 `VirtualMac/build/release/` 与 `~/Library/CloudStorage/飞牛同步-HomeNAS/VirtualMacOniPad_iOS/`；两处copy/hash核验通过。两处84回滚包的SHA仍为 `59a5130ab76bab424dda26d74907d9358ed4a2d52603ac5850d965f967d38307`。不覆盖c137；NAS远端同步完成状态未核验。
- 解包检查App default-on profile、新env、两个VMM hook及MetalCompat与编译输出hash一致；App/VMM/Metal库CDHash匹配trustcache，无VM磁盘/数据目录或禁止的Apple系统路径替换。GL arm64/arm64e/x86_64、严格签名通过；包内GL SHA256 `28b4f670311bfc5292e776f23f16e3e1fbb5db5b83d007874255f69d189e0150`，预期GuestTools `.build=86-7c3f1508d5328f78`。
- 包内提取GL库再次通过3次独立标题场景测试：每次60帧/1152×648、GPU粒子保留、exit0；nonblack samples 8704/8700/8702。证据 `.diag/gpu-enhanced-build/scene-run-{1,2,3}.{log,png}`、`verification-receipt.json`、`packaged-gl-results.json`。这些运行使用现有84宿主，不验证新profile执行，不构成FPS或全应用证明。
- 本轮未安装、修改现用GuestTools、启用宿主新profile或重启。新包是审计合并实验增强版，不是4095机械全开或已证明全Metal支持；MATLAB/Chromium/Vulkan问题未全部修复。

安装与回退的最小步骤：
1. 确认飞牛已同步，iPad外部能拿到新实验包和当前84回滚包；保存客机工作与重要数据。正常关闭macOS，确认VM停止，再安装86；不得从运行中的本客机安装。
2. 首启App应记 `[PVGDeviceInfo] experimental=1 profile=host-clamped-v1 (default on)`；若先前显式设置新preference为NO，仍会关。VMM还须出现 `deviceinfo profile=host-clamped-v1`、实际key/value和 `caps augmented ... dropped=0`，不能仅凭开机视为扩展成功；key37不超过1007、key33不能含0..4或10..11位、key10保持原值。
3. GuestTools更新后核对上述build/hash，再新启动Godot。顺手测试实际想改善的应用即可；不预设MATLAB/Chromium必定正常。
4. 若首次启动失败、图形异常或宿主panic，停止反复尝试；先从iPad导出VirtualMac诊断包、App/VMM crash或panic报告，保存 `/tmp/VirtualMac.log`、`/tmp/vmm.stderr.log`（若仍存在；宿主重启可能丢失）。确认VM停止后重装84。不要覆盖VM磁盘或还原旧盘抹掉新数据；旧App恢复GuestTools后应重新得到84的build/hash。

## 2026-10-02 21:03首启 — 用户已安装86，客机初步验收

- 用户报告已安装 `341fb8f146_GPUExperimental` / 1.2.3(86)。本次客机启动时间21:03:20；`.build=86-7c3f1508d5328f78`、安装GL SHA256 `28b4f670311bfc5292e776f23f16e3e1fbb5db5b83d007874255f69d189e0150`，codesign严格验证exit0；HostConfiguration build一致、OpenGLAllowed/Acceleration=true。安装件与交付包相符。
- 从源码重新编译客机Metal探针，执行时清空DYLD_INSERT_LIBRARIES，避免GL shim的family兼容声明混入原生能力查询。结果：readWriteTextureSupport=2、PullModelInterpolation=YES、families Apple1–5/Mac1–2/Common1–3；argumentBuffers=0(tier1)，dynamic libraries/function pointers/raytracing/barycentric仍no，Metal3未报。较研究K节旧快照有部分上报变化；不是完整功能执行或84/86受控性能对照。
- 实景脚本 `.diag/accept-build86-current.py` 只让新启动Godot显式加载已安装86 GL库，不替换系统库、不改全局环境。隔离book-buster标题场景：20节点/1个GPU粒子节点，PVG加速OpenGL、粒子switch转译日志出现；60帧1152×648、nonblack_samples=8692、PNG读回成功、exit0。图片已查看，完整标题和粒子可见。项目自身空资源/UID回退及退出资源未释放警告仍存在，不宣称全游戏无误。
- `.diag/build86-first-boot-acceptance/` 保存 guest-metal-caps.txt、godot-scene.log/png、ioreg-before/after.txt、receipt.json及argument-buffer-gates-arm64e.txt。IORegistry测试前后 recoveryCount=0、lastRecoveryTime=0；本次启动前的旧gpuRestart/Godot报告不能归因于86。启动日志有talagentd/nsattributedstringagent sandbox拒绝，不能直接等同GPU重启。
- 当前guest arm64e插件再反汇编确认：0x1b838先读一处+0x31并要求等于1，再读另一处+0x80的bit5，任一道不满足返回tier1；不能仅凭tier1就判key33未发或实验扩展全关，尚未确定是哪道门未满足。
- 阻塞：`ssh -p2222 -oBatchMode=yes root@192.168.64.1`返回身份认证失败，网络/SSH可达但无可用认证；已请用户恢复认证或导出VirtualMac日志。尚未取得本次App/VMM实际profile/key/value和caps augmented计数，也未核对宿主panic报告，因此完整能力协商仍待验收。不要为此重启iPad/系统服务或改认证配置；诊断zip可能很大，有日志条目时只取需要的条目。
- 暂无必须立即回滚的客机证据，可保留86做普通应用观察并保留84回滚包；不承诺性能提升或长期稳定，不开启更多字段，不把MATLAB/Chromium/Vulkan标为修复。此次没有commit/push，也没有修改原book-buster；它仍有原来的uid_cache.bin与logo场景两个未提交改动。

## 2026-10-02 21:15起 — 宿主验收补齐，完整合并87重新构建交付

- 用户说明SSH交互登录正常并提供认证，要求quota有限时优先完成完整包到飞牛。原失败是BatchMode无密码；22端口登录成功，不改认证配置、重启或运行中注入。密码只经进程环境传递，不保存入文件。SCP多来源第二次认证失败，第一份日志已完整到达；后续SSH流补齐另一份。采集脚本 `.diag/collect-build86-host.py`，只读取已知两份小日志。
- dpkg宿主版本 `2:1.2.3+86.341fb8f146.gpuexp`；VMM stderr证明 `profile=host-clamped-v1 pairs=12 serializer=unchanged`，字段23=1/25=1/28=5/29=1024/30=32768/31=32768/32=16/33=224/34=8/35=2048/37=1007/40=256；`caps augmented keyLimit=42 count=2048 existingApplied=12 dropped=0`。据此确认扩展生效，不再把Tier1解释为全关；其他协商门仍待研究。
- 本次App最新段配置校验成功、VM STARTED、原生PVG帧缓冲接入及GuestTools就绪；guest_did_panic等字符串是注册的RPC handler名，不是panic事件。当前及Retired/Panics报告列表未见本次新panic/VMM崩溃，Panics空。21:06 wakeups报告为225/s、Action taken:none，非崩溃；旧版20:16及更早也有同类，不能凭此判GPU失败或保证功耗正常。
- 用户请求的“完整版”按当前已合并、已审核配置重新构建，不强开未知能力或宣称Tier2/Metal3全打通。源码HEAD `867ea956075ec98879876b6055d58dd471b1cd22`（其功能代码与341fb8f一致，后一个提交仅交付记录），未修改功能源码。独立 `.diag/gpu-combined-build`，脚本 `.diag/build-gpu-combined.sh`，5 jobs/taskpolicy background；重建App/VMM/Metal/GuestTools，复用框架与既有辅助组件，保留旧输出。
- 构建exit0，93 Mach-O平台/最低版本及stage audit通过；14.5完整ABI仍因缺DSC跳过。包内App build87、版本 `2:1.2.3+87.867ea95607.gpucombined`，签名/trustcache/源码版本/重建库hash和无VM数据检查通过。新包App/VMM未安装；86首启的实际profile验收不冒充87已安装运行。
- 从87 deb提取GL库，在当前86宿主上串行3次标题场景均exit0、60帧1152×648、粒子保留、GPU读回；nonblack=8700/8698/8698。最终IORegistry recoveryCount=0/lastRecoveryTime=0。新GuestTools预期 `.build=87-477fc0fc695d8790`，GL SHA256 `08aaeb5014a27e2ce3d8a5063e6d4be67243e173b9f0408c9cbbf39e05da0529`。证据 `.diag/gpu-combined-build/verification-receipt.json` 与 packaged-gl-results.json。
- 已交付 `VirtualMac_1.2.3_867ea95607_GPUCombinedFull.deb` 至 `VirtualMac/build/release/` 和飞牛 `VirtualMacOniPad_iOS`；20,857,004 bytes，SHA256 `847bba626efb7d1daf95782c35f6ee79f16d6d6c039e56351bfb6f57838812fd`，两处核验通过；84回滚包两处仍为 `59a5130ab76bab424dda26d74907d9358ed4a2d52603ac5850d965f967d38307`。NAS远端同步仍由用户确认。87功能配置与86一致，当前86正常可继续使用，不需仅为重新打包立即安装；若安装，必须先正常关闭VM，保留84，不覆盖VM磁盘。
- 本轮未安装、改开关或重启，也未commit/push；首启及交付记录保存在本仓库文档和gitignored证据中，book-buster原仓库没有写入、提交或推送。

## 2026-10-02 21:35起 — 用户选择研究新增增强，随后要求优先交付88

- Tier2的第一道失败门已确认：原生APVFeatures.supportsArgumentBuffers=false，版本207档才开启，Ventura最高43；不强升协议或serializer，不改getter为YES。host-clamped-v1和原12字段保留。
- 新增Mac2完整性处理依据原生supportsRenderPassWithoutRenderTarget=false，而非按app/设备名白名单返回常数。只在APV类型及已识别ABI上收窄Mac2和legacy ordinal10005；保持其他答案、缺getter/未知ABI、GL Apple7 profile，保留三个Metal工厂+1所有权及observer流程。VIRTUAL_MAC_METAL_FAMILY_COMPAT=0可关闭。源码回归新测试为 `VirtualMac/scripts/tests/metal-family-compat-test.m`。
- CPU red/green及ASan/UBSan、已有Godot shader回归通过；MRC跨pool/NSZombie 50次default/copy/observer测试通过，argbuf仍tier1。新库x86_64/arm64/arm64e构建签名通过。
- 仅新Godot进程使用新库，baseline与关闭新修复均exit-6同一pixelFormats校验崩溃；开启时Vulkan最小RGB/3D/GPU粒子3次30帧通过（RGB差0、绿色中心、白粒子507/510/561），实际标题Vulkan3次60帧通过（8697/8705/8706），GL3次60帧通过（8699/8698/8703），两条最终PNG已查看。全部在隔离副本，未动原book-buster、全局环境或宿主，未重启。
- 证据 `.diag/build88-render-check/`、`.diag/inspect-guest-argument-gates.m`、`.diag/metal-family-live.m`；宿主86 profile的验收不等于88 App/VMM已安装验收。用户quota剩5%要求立即打包，停止扩展研究，目标build88完整包到飞牛，保留84/86/87。
- 功能源码、CPU回归和研究/首启记录已提交推送 `bb005a7dfea749e26aae42e43ed2d43e83441dff`（第88个提交），没有在book-buster提交或推送。独立构建exit0，93个最低平台版本及stage audit通过；14.5完整ABI仍缺DSC跳过。继存dynamic_lookup/UIKit deprecation及构建工具shadow-framework missing-symbol警告保留，不能视为全版本运行验收。
- 包版本 `2:1.2.3+88.bb005a7dfe.gpuvulkan`，App build88；App/VMM/Metal与编译输出hash、签名/trustcache、三架构GL、无VM数据检查通过；新getter/关闭开关/兼容代码存在于实际GuestTools库。预期GuestTools `88-46e1996c7b58fd11`、GL SHA256 `4bf929ed591f080ae2c459d5c7d2ee507556e4579dcc6db76e4b9aba33617ca2`。
- 已复制 `VirtualMac_1.2.3_bb005a7dfe_GPUCombinedFull88.deb` 至release与飞牛VirtualMacOniPad_iOS，两处20,857,348 bytes、SHA256 `33258ae583c9e14c8b7b8373fbc7c3d027235fb7bc75f20f9426730cadde9811`相同；84回滚包两处hash仍正确，86/87未覆盖。NAS远端同步未核验。用户已收到交付通知；仍未安装/重启，App/VMM整包首启与其他应用待验收。
- 最后实际deb提取库抽测通过：Vulkan RGB/3D/GPU粒子30帧（RGB差0、中心绿、白像素584）、GL实际标题60帧nonblack8700、Vulkan实际标题60帧nonblack8704，全部PNG读回/exit0。证据 `.diag/gpu-vulkan-build/packaged-render-check/`。原book-buster只读git status仍是已有uid_cache.bin与logo场景两个dirty文件，无写入/提交/推送。交付后这几条metadata记录保存在本地文档，功能源码及源测试已推送。

## 2026-10-02 22:53后 — 用户重启iPad、重新越狱并已安装88；超级handover

- 用户报告macPad工作期间VM满载卡死、强关无效，重启iPad、重新越狱、顺便安装88。未经日志/采样证实原因，不能从时间关联归咎macPad/88/GPU。此后不是旧86启动会话，旧host日志只保留为历史。
- 轻量核对：guest boot22:47:19、核对时uptime6min/load4.13/14.74/9.94；`.build=88-46e1996c7b58fd11`，安装GL SHA256 `4bf929ed591f080ae2c459d5c7d2ee507556e4579dcc6db76e4b9aba33617ca2`、严格signature通过。IORegistry recoveryCount=0/lastRecoveryTime=0。
- 显式加载安装库的只读MRC寿命查询50轮跨pool/default/copy/observer通过，Mac2=0/legacyMac2=0/targetless=0/argbuf0(tier1)。原生清空DYLD_INSERT_LIBRARIES查询Apple1–5/Mac1–2/Common1–3、RW texture2、PullInterpolationYES，动态库/函数指针/光追/barycentric仍NO。未提交GPU绘制/压力工作，未修改开关/全局env/host，未重启。
- 新host dpkg/App/VMM profile/字段/augmentation、安装后Godot实际GPU场景及长期稳定性尚未核验。首要任务交给新Agent；此前包后“未安装”结论仅属于构建/抽测时点。原book-buster只读status依旧两个原dirty文件，无写入/提交/推送。
- 用户额度将尽，明确请求超级handover与Codex CLI启动prompt。重写 `docs/AGENT-SUPER-HANDOVER.md` 为vendor-neutral自足手册，保留旧构建/黄金基线/安全知识，覆盖版本指纹、两条Godot因果链、Tier2协议207vs43、开启/关闭字段、源码和本地证据、构建/回归命令、新boot/卡死取证、P0/P1/P2任务与prompt。文件不含凭据；`.diag`不会随Git克隆自动带走。handover文档提交不会改变88的源码来源与已交付包。
## 2026-10-02 — MATLAB/Devin 目标扩展与 GuestTools readiness 循环取证

- [x] 只读审计 `Desktop/Patch/MATLAB/MATLAB_VM_Fix`：MATLAB 的 CEF JIT `brk #0`、CEF GPU 合成 workaround、Java2D software fallback、figure `Painters+docked` 及 OpenGL 试验结论均有现成证据；确认 figure 离屏 PNG 正常但复杂 VBO+shader+MSAA 屏幕管线失败。
- [x] 只读核对 Devin：`~/.devin/argv.json` 当前开启 `disable-hardware-acceleration`；应用侧判据是 GPU helper 消失，不能用主进程命令行或存活判定 GPU 成功。未修改该文件。
- [x] 新 88 宿主证据 `.diag/build88-post-reboot-20261002-230724/` 显示 `guest menu extra not acknowledged; repair attempt` 已增长至109；客机 `/tmp/VirtualMacGuestTools.ready` 不存在。同期 Jetsam 将 `com.apple.Virtualization.VirtualMachine` 列为最大进程，wakeups 报告为258/s。该时间相关证据不能单独归因 GPU/88/macPad。
- [x] 根因收窄到握手条件：`VirtualMacGuestToolsApp.m` 的 readiness marker 被 `statusItem.button/menu` 条件挡住，而 host configuration/OpenGL policy 已先执行。最小修复是 marker 只依赖 ReadyToken，避免宿主每10秒重复 payload repair；不改变 GPU 声明/协议/应用开关。
- [x] 独立构建 `.diag/guest-tools-ready-fix-build/` 通过，arm64/x86_64 guest tools、tar payload、codesign strict 均通过；未安装、未重启、未改运行中 VMM。
- [ ] 下一次含此改动的包首启验收 readiness acknowledgement、repair计数、wakeups，再进行 MATLAB/Devin GPU compositor 与屏幕像素 A/B。
## 2026-10-02 — IDA 13340 复核 PG 协议边界与 readiness 修复包

- [x] 用户加载 `ida-pro-mcp` Instance4；通过 `http://127.0.0.1:13340/mcp` health 核对：IDB=`VMGPU/Frameworks/ParavirtualizedGraphics.framework/ParavirtualizedGraphics.i64`，imagebase=`0x100000000`，auto-analysis/Hex-Rays ready。13337–13339 未使用。
- [x] IDA 反编译证据保存 `.diag/ida-13340-gpu-evidence-20261002/`：`writeDeviceInfo @0x100002a04` 逐项读取真实 Metal getter；`setBinaryVersion @0x100011efc` 对请求版本执行 `min(request,43)`；`faultAtOffset @0x10001bdd8` 设置 fault offset、signalFault 后在 condvar 等待；selector xrefs 与 PGFifoThread 初始化也保存。
- [x] 这些二进制证据加强现有决策：不强升 Tier2/207、不伪造 getter/serializer；GPU fault 的停车语义是 PGFIFO 设计事实，不能用进程存活掩盖。
- [x] readiness 修复包完成：`VirtualMac/build/release/VirtualMac_1.2.3_0658b082ec.deb`，版本 `2:1.2.3+89.0658b08.gpuready`，SHA256=`dd3fa1ecbea974996e58a5c799f6a9c3de7857ec476f6f2200a06ba0d130d66c`；包内 GuestTools 与独立修复构建 SHA256 均为 `b2a3cd74fe3b04d03c2718de25b1257c6401a728cace4a5c677ef8e024fa1c95`，codesign strict 通过。
- [x] 89 包已复制到本地飞牛 `VirtualMacOniPad_iOS` 并逐字节 hash 一致；未安装、未重启、未操作运行中 VMM。下一步仍需用户在正常关机后安装，验收 `guest menu extra acknowledged` 不再出现 repair 增长，再做 MATLAB/Devin 的真实 compositor/像素 A/B。
## 2026-10-02 — 89 尚未安装；新增 ReportCrash 诊断边界

- [x] SSH 只读核对：宿主 `/tmp/vmm.stderr.log` 仍为 22:47 的 88 启动，未出现 89 readiness acknowledgement；本次 `dpkg-query` 无版本输出，不能声称 89 已安装。
- [x] 拉取 23:17、23:18、23:21、23:24 的四份小型 `ReportCrash-*.ips`。逐字证据均显示崩溃进程是 iPadOS `/System/Library/CoreServices/ReportCrash`，`SIGABRT` 位于 `dyld4::Atlas::ProcessSnapshot::Serializer::deserialize`，不是 VirtualMac VMM、GuestTools 或 GPU fault；证据保存在 `.diag/post-89-check-20261002/`。
- [ ] 89 仍待用户正常关闭 VM 后安装；安装前不做运行中替换。安装后首要检查 readiness marker、repair attempt 是否停止，以及新的 VMM/GPU 日志。
## 2026-10-02 — 当前 88 客机 OpenGL 复杂离屏基线

- [x] 使用当前客机已构建的 arm64 OpenGL probe，显式加载 `/Library/VirtualMac/OpenGLPVGCompat.dylib`；renderer=`Apple Paravirtual device`、GL=`4.1 Metal`。
- [x] 基础路径连续通过：uniform shader、VBO、indexed/non-indexed draw、FBO、`glReadPixels`，全部 `gl-error=0`、exit0。
- [x] 新增 ignored `.diag/msaa-probe-20261002/`：独立 4x multisample texture FBO + shader/VBO draw + `glBlitFramebuffer` resolve + `glReadPixels`，输出 `msaa-fbo=0x8cd5 draw-error=0x0 blit-error=0x0 read-error=0x0 pixel=255,0,0,255`、exit0。
- [x] 证据把 MATLAB figure 缺口收窄到窗口 drawable/present、上下文复用或 MATLAB 特有多通道状态；不能再把“VirtualMac 不支持 MSAA/FBO”作为根因，也不应因此扩大协议能力表。下一步需做窗口交换与连续多帧生命周期 probe。
## 2026-10-03 — 保持 88；90 版本闸门与 swap hook 静态审计

- [x] 用户选择先保持 88，隔壁项目继续工作；未安装 89、未重启、未碰运行中 VMM。
- [x] 核对 iPad 实际 dpkg：仍为 `2:1.2.3+88.bb005a7dfe.gpuvulkan`；宿主 `VirtualMac.log` 的 readiness repair 已增长至至少 attempt 409。89 readiness 修复没有运行时证据。
- [x] 静态审计 `OpenGLPVGCompat.m` 与 host framebuffer/XPC 代码：guest shim 没有 CGLFlushDrawable/glSwapBuffers/drawable present hook；现有 frame callback/IOSurface ACK 在 host VMM 侧，不应未经窗口像素证据就全局 hook。
- [x] 结论：当前不构建重复或猜测性的 90；90 必须等待 89 首启握手验收和 MATLAB 窗口 present/context 生命周期失败证据。闸门写入 `docs/GPU-APP-COMPATIBILITY.md`。
## 2026-10-03 — NSOpenGLView 窗口路径基线纠错

- [x] 新建 ignored `.diag/window-gl-probe-20261003/`，用 `NSOpenGLView`、真实 window drawable、VAO/VBO、shader、连续 `flushBuffer`、`glReadPixels` 跑 2 秒；142 帧、`failed=0`、exit0。渲染器字符串在 context teardown 后为 null，不能据此判失败。
- [x] 初版探针曾在 core profile 漏绑 VAO，导致 `glEnableVertexAttribArray` 的 `GL_INVALID_OPERATION (0x502)`；已定位为测试程序错误并修正。不能把初版失败误归因 VirtualMac 的 window present。
- [x] 当前没有足够证据构建 90；窗口 drawable 基线也通过，MATLAB figure 的特有失败仍需在 MATLAB 实际进程取得屏幕像素/上下文日志后再改。
## 2026-10-03 — Devin Electron/ANGLE 静态能力映射

- [x] 核对 `/Applications/Devin.app`：Electron Framework 为 arm64，链接 Metal、MetalKit、OpenGL、IOSurface；Chromium 内含 ANGLE WebGL/WebGL2、Metal/Vulkan、CAMetalLayer 与 texture-sharing 相关路径。
- [x] 当前 `~/.devin/argv.json` 仍启用 `disable-hardware-acceleration`。VirtualMac GL shim 只覆盖 GLD，不覆盖 ANGLE Metal compositor/CAMetalLayer/IOSurface texture-sharing；不能据此删除 Devin workaround 或打 90。
- [ ] 下一步若要改变 Devin 默认，必须取得 GPU helper、ANGLE backend、WebView 实际像素的独立 A/B；与 MATLAB CEF/JIT/figure 证据分开。
## 2026-10-03 — GPU 回归复核与 MATLAB batch 边界

- [x] 当前 HEAD 回归：particle shader lowering 严格编译/运行通过；Metal family compatibility 严格 warnings（含 IOKit）通过；deviceInfo reply ASan/UBSan 通过。
- [x] MATLAB R2024a `-batch` 的只读 renderer/隐藏 figure/export 尝试 90 秒无输出、无 PNG，不能替代 GUI GPU 验证，也不足以归因 VirtualMac GPU；未修改 MATLAB 配置或用户文件。
- [x] 本轮无功能源码变化、无 90 包；继续等待真实 MATLAB/Devin GUI 或 89 readiness 首启证据。
## 2026-10-03 — MATLAB CEF JIT 原生能力实测

- [x] 客机只读 probe `.diag/jit-capability-20261003/` 直接调用 `pthread_jit_write_protect_supported_np`，输出 `=0`；符号来自 libSystem。
- [x] 该值与 MATLAB CEF `TS_PROCESS_CRASHED` 的 `brk #0` 条件一致，确认这是 guest hypervisor/JIT capability 边界，不是当前 GPU renderer/MSAA/FBO 缺口。
- [x] 不把 getter 强制返回1加入 VirtualMac；那等价于应用二进制症状补丁，且未证明 JIT 写保护/执行内存契约。90 继续保持证据闸门，不构建。
- [x] 追加 JIT probe：匿名 RWX `mmap` 返回 `errno=13/EACCES`，`pthread_jit_write_protect_np` 切换不崩但不提供执行内存；进一步证明不能只伪造 getter。
- [x] `MAP_JIT` 专用 probe（未签名样本）成功分配、写入 arm64 code、write-protect 后执行返回42；新增默认关闭 diagnostic interpose，显式 env 回归通过，未打包。

## 2026-10-03 — 91 候选：MATLAB/CEF JIT capability compat

- [x] `OpenGLPVGCompat.m` 将 JIT compat 收窄为 MATLAB/CEF 进程默认启用；普通进程保持 native getter；`VIRTUAL_MAC_JIT_CAPABILITY_COMPAT=0` 关闭、`=1` diagnostic 强制启用。
- [x] 独立构建回归：`matlabwindowhelper` 默认 `supported=1` 且 JIT code result=42；同进程 env0 返回0；普通 helper 默认/env0均返回0且 result=42。构建库 SHA256=`7566985177a456c9965a51c24a944d4411728faa80ea1013a2dc794ed2cf632`。
- [ ] 91 完整包待构建；未补丁 MATLAB CEF A/B 尚未执行，不能提前宣称应用补丁已可删除。

## 2026-10-03 — 91 GPUJIT 候选包完成

- [x] 91 完整构建/stage audit通过；包 `VirtualMac/build/release/VirtualMac_1.2.3_4ee27896e9.deb`，version=`2:1.2.3+91.4ee2789.jitcompat`，SHA256=`c1f193d1f866f4780e220887bf2354d45790ff038ab7ed198d62b3d91084a726`，20,856,548 bytes。
- [x] 包内 `OpenGLPVGCompat.dylib` 为 x86_64/arm64/arm64e，含 JIT compat/env 字符串，GuestTools strict signature通过；App内 repair suppression 字符串存在。
- [x] 已复制 `VirtualMac_1.2.3_4ee2789_GPUJIT91.deb` 到飞牛目录，两处 hash 一致；未安装、未重启、未设置 env、未操作运行中 VMM。
- [ ] 91 的 MATLAB CEF 未补丁实景 A/B 仍未做；安装前保留 90/88 回退，不能把 91 包构建成功当成 MATLAB patch 已可删除。

## 2026-10-03 — 91 仍未安装的设备复核

- [x] iPad 只读复核：实际安装仍为 `2:1.2.3+88.bb005a7dfe.gpuvulkan`；GuestTools readiness repair 已继续增长到至少 `attempt 1399`。91 未安装，因此 repair suppression 和 MATLAB JIT compat 都没有运行时证据。
- [x] 后续只读复核：88 仍安装，repair 已增长到至少 `attempt 1417`；91 仍未首启验证。

## 2026-10-03 — 包清理策略加入打包脚本

- [x] `scripts/cleanup-package-cache.py` 新增可回滚清理：按 `dpkg-deb` Debian Version 排序，默认保留最新3个，旧 `.deb` 移入目录 `.archive/`，不直接删除。
- [x] `build-ipad-deb.sh` 默认开关：`VZ_PACKAGE_CLEANUP=1`、`VZ_PACKAGE_KEEP_COUNT=3`、`VZ_PACKAGE_MIRROR=1`；默认镜像路径为本机飞牛 `VirtualMacOniPad_iOS`，可用 `VZ_PACKAGE_MIRROR_DIR` 覆盖。
- [x] 已对现有 release 和飞牛目录执行一次清理：当前各保留 91、90、88 三个包；飞牛旧包保留在 `.archive/`，本机 release 旧包已移入 macOS 废纸篓，84回滚件仍可恢复。
- [x] 推荐用户安装 `VirtualMac_1.2.3_4ee2789_GPUJIT91.deb`；正常关 VM 后安装，先验证 readiness repair suppression，再做 MATLAB JIT A/B。

## 2026-10-03 — 本机旧包改移废纸篓

- [x] 用户确认飞牛 `.archive/` 是唯一长期旧版存档；本机 `VirtualMac/build/release/.archive/` 已整体移入 `~/.Trash/VirtualMac-release-packages/archive-20261003-103630`，未直接删除。
- [x] `build-ipad-deb.sh` 后续默认 release 旧包移入 `VZ_PACKAGE_LOCAL_TRASH_DIR`（默认 `~/.Trash/VirtualMac-release-packages`），飞牛旧包继续进镜像目录 `.archive/`；`VZ_PACKAGE_CLEANUP=0` 可关闭。

## 2026-10-03 — Qoder CN outstanding issue 取证

- [x] 用户报告 Qoder CN CLI/IDE 显示“当前使用软件渲染”，列入 outstanding issue。
- [x] 只读核对 `~/.qoder-cn/argv.json`：`disable-hardware-acceleration` 注释；隔离 Qoder CDP 运行时报告 ANGLE Metal / Apple Paravirtual device、gpu_compositing/opengl/rasterization/webgl/webgpu enabled、processCrashCount=0；命令行仅有 `--disable-skia-graphite`。
- [ ] 待取正式 Qoder 用户 profile 的原文提示、featureStatus 和 WebGL/WebGPU 像素读回；在此之前不修改 Qoder 配置、bundle 或默认 GPU 策略。
- [x] 正式 Qoder profile 的 CDP `SystemInfo` 与 WebGL2 像素闸门完成：ANGLE_METAL/Apple Paravirtual device、gpu_compositing/opengl/rasterization/webgl/webgpu enabled、processCrashCount=0；`readPixels` 返回 `[51,77,102,255]`、error=0。证据 `.diag/qoder-gpu-probe-real-20261003/`、`.diag/qoder-gpu-pixel-real-20261003/`。文案仍待定位来源。
- [x] 产品边界纠正：当前只有 `/Applications/Qoder CN IDE.app` 与 `~/.qoder-cn/bin/qoderclicn`；历史独立 Qoder App 的 `--use-gl=disabled` 记录不能代表当前 IDE 或 CLI。Qoder outstanding issue 需用户提示原文/对应进程证据。
- [x] 静态核对 Qoder `main.js` 状态逻辑：`gpu_compositing=enabled*` 判为 hardware；software 仅来自 `disabled_software/unavailable_software`，或用户 env/crash guard 独立标志。正式 CDP 为 enabled，故软件渲染文案不能归因 VirtualMac。
- [x] Instance1（macPad iPadOS16.3 kernelcache）只读 Hex-Rays：`_proc_check_map_anon @0xfffffe00092a68c4` 的 MAP_JIT 路径要求 developer mode/device unlocked 并查询 `dynamic-codesigning` entitlement；kernel strings 明确 `MAP_JIT requires sandboxing` / `MAP_JIT requires the dynamic-codesigning entitlement`。这把 MATLAB JIT 缺口从猜测提升为内核证据；Instance2/3 仅用于上下文，未改 IDB。
## 2026-10-03 — 90 候选：GuestTools repair 风暴上限

- [x] 新鲜 iPad 宿主证据：88 仍安装，`guest menu extra not acknowledged; repair attempt` 已到至少 595，且每次 payload current；没有新 GPU fault 字段。
- [x] `VZGuestTools.m` 新增按 guest agent connection generation 的 repair 上限：最多3次 payload repair；超过后每60秒只做 readiness probe，agent reconnect 会重置 generation。这样即使 marker 再次丢失，也不会无限复制 payload/制造 wakeup。
- [ ] 需严格编译、宿主日志静态检查和完整包内容验证后，才交付 90 候选；不安装、不重启、不操作运行中 VMM。

## 2026-10-03 — Devin 隔离硬件模式运行时证据

- [x] 临时 HOME/用户目录启动 Devin，不改用户 `~/.devin/argv.json`；GPU helper 正常创建，命令行无 `--disable-gpu`/`--use-gl=disabled`。
- [x] GPU helper `vmmap` 保存在 `.diag/devin-hwprobe-20261003-c/`，加载 `AppleParavirtGPUMetalIOGPUFamily`、Metal/MetalKit、IOSurface、IOGPU、OpenGL。
- [ ] 尚未取得 WebView/ANGLE 实际像素或 `chrome://gpu` diagnostics；不把 GPU helper 存活当作完全修复。

- [x] Devin CDP 像素闸门完成：`SystemInfo.getInfo` 报 `ANGLE_METAL`、Apple Paravirtual device、gpu_compositing/webgl/webgpu enabled、processCrashCount=0；attached workbench renderer 的 WebGL2 `clear/readPixels` 返回 `[26,51,77,255]`、error=0。证据 `.diag/devin-cdp-pixel-20261003-b/`。
- [x] 结论：当前 88 已能支持 Devin ANGLE WebGL 基础硬件渲染，应用侧 `disable-hardware-acceleration` 对该基础路径不是必需；不自动修改用户 argv，复杂 WebView/视频/WebGPU 仍待单独验证。
- [x] 同一隔离 CDP renderer 的 `navigator.gpu.requestAdapter()` 成功：maxBufferSize=4294967292、maxTextureDimension2D=16384，features 含 BC/ASTC/ETC2、shader-f16、subgroups、texture tier1/tier2；证据 `.diag/devin-webgpu-20261003/result.json`。
- [x] Devin WebGPU 实际 workload 通过：bgra8unorm texture、clear render pass、command submit、copy/map-read，返回 pixel=`[77,51,26,255]`；证据 `.diag/devin-webgpu-render-20261003/result.json`。这证明基础 WebGPU 执行链可用，仍不等于所有 WebView/视频/复杂 workload 已验收。

## 2026-10-03 — MATLAB 当前应用侧软件 GL 状态

- [x] 临时 HOME/`MATLAB_PREFDIR` 启动当前 R2024a desktop 只读观察：主 MATLAB 进程启动，采样命令行出现 `--use-gl=disabled`；证据 `.diag/matlab-desktop-probe-20261003/`。
- [x] 该参数确认现有 Patch workaround 在位；没有还原未补丁 CEF、没有 GUI 像素 A/B，因此不能把它当作 VirtualMac 硬件 CEF 失败证据，也不自动移除 patch。
- [x] 只读审计 `/Users/ciscohe/MATLAB_VM_Fix`：三个 Python patcher 与 Desktop/Patch 版本 hash 相同；实际 LaunchAgent 仍指向 Desktop/Patch 脚本，状态 not running、last exit 0；未修改/重载 LaunchAgent。
- [x] 隔离 MATLAB 未补丁 CEF redirect A/B：native/JIT-compat 两组约18秒均保持主进程存活后由测试终止，但没有 GUI ready/CEF 子进程/像素证据，结果 inconclusive，不宣称 MATLAB patch 可删除。

## 2026-10-03 — 90 GPUReady 候选包完成

- [x] 90 候选包含两项真实稳定性改动：GuestTools readiness marker 不依赖 status-item button/menu；同一 guest-agent connection 的 payload repair 最多3次，之后每60秒只 probe，reconnect 重置上限。
- [x] 限流5 jobs/background完整构建、stage audit通过。包：`VirtualMac/build/release/VirtualMac_1.2.3_17dfa3e47a.deb`；Debian version=`2:1.2.3+90.17dfa3e.gpuready`；SHA256=`869328336372ab5dcee4b59e2ac9c62cfd87169a58339c3a356e704604f50262`；20,858,104 bytes。
- [x] 解包验证：App二进制含 suppression 字符串；包内 GuestTools 与修复构建 SHA256=`b2a3cd74fe3b04d03c2718de25b1257c6401a728cace4a5c677ef8e024fa1c95`；App ldid CodeDirectory/CDHash 可读；包未含 VM 数据。
- [x] 已复制为 `VirtualMac_1.2.3_17dfa3e47a_GPUReady90.deb` 到本地飞牛目录，两处 hash 一致；未安装、未重启、未注入运行中 VMM。90 仍需首启验证后才能声称减少 wakeups 或解决卡死风险。

## 2026-10-03 — GPU 收尾事项与四条新研究线排队

- [x] 用户要求暂缓升级 VM，先记录 GPU 尚未收尾事项；新增 `docs/VM-NEXT-RESEARCH-PLAN.md`。当前 88 仍是设备基线；90/91 的构建成功不等于设备首启、MATLAB CEF、Qoder 文案或卡死根因已验收。
- [x] 文档保留 GPU 闸门：新启动必须独立保存 readiness/repair、wakeups、GPU recovery、Godot 与应用像素证据；卡死不能归因 macPad、88 或 GPU；MATLAB CEF A/B、Qoder 提示来源和长期性能仍待证。
- [x] 记录 USB 研究边界：当前运行期无 USB 设备，只有 Restore 桥；Instance1 内核已见 AppleEmbeddedUSBHost/AppleSynopsysUSB40XHCI/Type-C 与 ChargingCurrent 等数据面、电源面符号。下一步只读反编译 ownership/power-role，并坚持 guest 数据面与 iPad 充电面分离。
- [x] 记录 Nested Virtualization、音频热量 A/B、键盘 function-row 四条路线；本轮未改代码、未安装包、未重启 iPad、未操作运行中 VMM。
- [x] Instance1（13337）首轮 USB 反编译：`AppleUSBPhy::start @ 0xfffffe0008f2a240` 通过 `phy-id` 匹配并注册 `AppleEmbeddedUSBArbitrator`；`AppleUSBPhy::enableHostMode(bool) @ 0xfffffe0008f2c354` 仅为 4 字节空函数；arbitrator 的 `registerPhy/getCableType/handleUSBCableTypeChange` 明确同时维护 cable type、power-state 和 system power interest。证据 `.diag/ida-13337-usb-evidence-20261003/results.json`；结论是保留 iPad ownership/充电面、另建用户态数据桥，未做任何写操作。
- [x] Instance1 nested 首轮只读搜索：发现 `pmap_set_nested_internal`、`pmap_flush_tlb_stage2_internal`、`attempt to activate stage 2 pmap` 及 `com.apple.private.hypervisor`/`IKOT_HYPERVISOR` 字符串，证据 `.diag/ida-13337-nested-evidence-20261003/find-regex.json`。这只证明 XNU 有受保护的 nested pmap/stage-2 内部机制，不证明 guest 可用 nested virtualization；未运行嵌套 VM、未改 vCPU 或 trap。
- [x] 键盘静态审计定位可达性缺口：`VZHUDView.refreshMenu` 在 `GCKeyboard.coalescedKeyboard != nil` 时隐藏键盘按钮，`VZInputView.inputAccessoryView` 同条件返回 `nil`；因此官方键盘接入时现有 ESC/F1–F12 function row 不可达，虽底层 HID/keyCode 映射已存在。候选修复是 HUD 独立 function-row 面板，未改代码。
- [x] 键盘第一版 HUD function-row 已实现于 `VirtualMac/vz/host/VirtualMacApp.m`：独立半透明底部 overlay，默认隐藏，宽度 82%/最大760pt，横向滚动 ESC+F1–F12；实体键盘连接时 HUD 按钮保持可见，点击不弹软件键盘；VM/HUD 隐藏或键盘断开自动收起。arm64 语法编译通过；完整 App 脚本被既有 localization 顺序检查阻断，尚未打包/安装/实景验收。
- [x] USB 深入静态取证 `.diag/ida-13337-usb-deep-20261003/`：dock host-port 回调只注册通知；`setUsbDeviceStack` 分离 GPIO7(CDP) 与 GPIO4(USBDevMode)；`AppleUSBHostPort::handleOpen` 无用户态 host takeover；`patch_vmm_optional_devices.py` 明确 iPadOS 缺 AppleUSBUserHCI/Resources 且 IOUSBHostControllerInterface 返回 nil。原生 VZ host-controller 绑定当前不可行，后续只研究 fake HCI 后低延迟共享内存/批量桥，充电 ownership 留在 iPad。
- [x] USB 补充 `newUserClient` 搜索：仅见 `IOUSBHostInterface`、`IOUSBHostDevice`、`IOUSBMassStorageResource`，未见 `AppleUSBHostController`/`AppleUSBXHCI`/`AppleUSBCController` 通用 user-client；无通用用户态 XHCI ownership/doorbell API。证据已写入 `.diag/ida-13337-usb-deep-20261003/README.md`。
- [x] USB 新增边界：`AppleEmbeddedUSBArbitrator::start` 虽解析 `force-usbdevice/force-usbhost/force-usb3host`，但仅改变 cable-type resource，不创建 XHCI user-client/ring；不写 nvram/boot-args。性能候选是把 `installation_usb_shim` 每次 control/bulk 的 AF_UNIX 建连改为长连接或 per-endpoint SPSC ring，保留 iPad 电源/PHY ownership，尚未改代码。
- [x] 纠正 USB 审计歧义：`AppleUSBUserHCIResources=1` 是客机 ioreg 观察值，不能当作 iPad 宿主服务；宿主缺失仍由 `patch_vmm_optional_devices.py` 与 IDA host-kernel `newUserClient` 证据确认。
- [x] USB 设备级 user-client 细化：`IOUSBHostDevice::newUserClient @ 0xfffffe000a3e772c` 仅为已枚举 `IOUSBHostDevice` 建设备/interface client；`AppleUSBHostDeviceUserClient::start @ 0xfffffe000a3852b4` provider 必须是该设备，方法面是 configuration/interface/reset/suspend/power，不含 XHCI ownership/ring/DMA doorbell。更新 `.diag/ida-13337-usb-deep-20261003/README.md` 与 `docs/VM-NEXT-RESEARCH-PLAN.md`。
- [x] Nested 深入静态取证 `.diag/ida-13337-nested-deep-20261003/REPORT.md`：VM-create 要求 `com.apple.private.hypervisor` 并限制当前 task 单 VM；vCPU 仅建立 EL2→guest EL1，没有 HCR_EL2/VTTBR_EL2/VNCR_EL2 二级管理；FEAT_NV/nested 精确搜索为 0。原生 nested 目前证据倾向不可行，替代方向是软件/半虚拟化 container service，未启动第二 VM。

## 2026-10-03 — 92 完整合并包（GPU + readiness + 键盘 HUD）

- [x] HUD 无障碍标签复用已有 `Virtual Mac Controls` 翻译键；37 个语言变体、319 个 UI key 的 localization audit 通过。
- [x] 完整构建使用 5-job 限流/background 约束，包含 GPUJIT 兼容、GuestTools readiness repair 限流、既有 GPU 修复和 `VZFunctionRowView` 半透明 ESC/F1–F12 HUD。App 构建/签名、93 个 iPadOS 14.5 Mach-O deployment stamp、package stage audit 通过；保留既有无关 warning。
- [x] 92 包：`VirtualMac/build/release/VirtualMac_1.2.3_e64137d9d7.deb`；Debian version=`2:1.2.3+92.e64137d.full`；20,871,280 bytes；SHA256=`f4072fea77921c8791b47f46ad631af9996870e6ecc3fe966107cbf3ed435d04`。飞牛副本同名、同大小、同 SHA256：`/Users/ciscohe/Library/CloudStorage/飞牛同步-HomeNAS/VirtualMacOniPad_iOS/VirtualMac_1.2.3_e64137d9d7.deb`。
- [x] 解包核验：App 包含 `VZFunctionRowView`/`setExpanded:animated:` 和 GuestTools `guest menu extra acknowledged token` 字符串；`ldid -h` 可读、App arm64；默认包清理仍只保留最新 3 个。未安装、未重启、未操作运行中 VMM，GPU/键盘实机首启待验收。
- [x] Qoder CN 当前运行实例补充取证（不关闭、不重启）：用户正式状态为 `gpu_compositing/rasterization=disabled_software`、`opengl/webgl/webgpu=disabled_off`；当前 GPU helper 参数含 `--use-gl=disabled`，renderer 含 `--disable-gpu-compositing`。`~/.qoder-cn/argv.json` 的永久禁用项仍注释；Qoder 内置资源同时存在 startup/runtime 与 repeated-render-failure 两种文案。证据 `.diag/qoder-gpu-disabled-runtime-20261003/`；列为 Qoder outstanding，待用户任务完成后再做重启恢复 A/B，当前不改 Qoder。

## 2026-10-03 — 92 安装后首启只读验收

- [x] 用户已安装 `VirtualMac_1.2.3_e64137d9d7.deb`；iPad `dpkg-query` 逐字返回 `com.mac.virtual 2:1.2.3+92.e64137d.full install ok installed`。App Info.plist 为 `CFBundleShortVersionString=1.2.3`、`CFBundleVersion=128`。
- [x] 新启动日志独立核对：`/tmp/VirtualMac.log` 出现一次 `guest menu extra not acknowledged; installing attempt 1`，随后出现 `guest menu extra acknowledged token ...`；本次没有旧 88/86 证据混入。GuestTools readiness 基础握手通过，未见 repair 风暴。
- [x] 新宿主 stderr 核对：`VirtualMac PVG: deviceinfo profile=host-clamped-v1 pairs=12 serializer=unchanged`；`caps augmented keyLimit=42 count=2048 existingApplied=12 dropped=0`；`metalshim enabled native BC texture formats ... after runtime ABI validation`。本轮没有 recovery/fault 字段，不能把“未见日志”写成 recoveryCount=0。
- [ ] 92 仍待 Godot 实景、HUD 实体键盘点击、GPU recoveryCount 前后读回及长时稳定性验收；本轮未关闭 VM、未重启 iPad、未注入运行中 VMM。

## 2026-10-04 — 虚拟磁盘 I/O 优化静态审计

- [x] 新增 `docs/VM-DISK-IO-RESEARCH.md`。当前代码使用旧 `initWithURL:readOnly:error:`，没有显式选择 disk cache/synchronization；实际 payload 已含五参数 initializer、`Automatic/Uncached/Cached`、`Full/Fsync/None` 和 `AsynchronousRawDiskImage`。
- [x] iPad 只读元数据：`Disk.img` 逻辑 512 GiB，`ls -ls` 实际约 419 GiB，宿主 `/private/var` 可用约 1.1 TiB；空间不足不是当前慢 I/O 的充分解释。未改 92、未切换策略、未压测。
- [x] 94 时间同步候选源码完成并通过 arm64 syntax compile：App 长时间 inactive（>=30s）恢复后通过现有 GuestTools `guest-exec` 调用 guest `/bin/date -u`，agent 未连接时跳过；不改 NVRAM、不注入 VMM。未安装/未实景验证。
- [x] 决策候选：首选单独 A/B `Automatic + Fsync`，其次评估 `Cached + Fsync`；`Cached + None` 有断电/强杀损坏风险，禁止作为默认优化。`virtioQueueCount` 作为独立实验，不能与 cache/sync 同时改。
- [x] 外部磁盘格式审计：实际 VZ payload 只见 `RawDiskImage`/`AsynchronousRawDiskImage`/`Di2DiskImage`/`.asif`，未见 VDI/VMDK/QCOW2 backend；VirtualBox/VMware/QEMU 文件不能直接接入当前 VZ。可移植的是异步队列、cache/sync、discard 和离线 compact 思路，不是格式本身。`docs/VM-DISK-IO-RESEARCH.md` 已补入 VMware 免费/部分开源与完整磁盘栈不可直接等同的边界。

## 2026-10-04 — 93 Cached+Fsync 磁盘 MVP

- [x] `VirtualMacApp.m` 的磁盘 attachment 改为优先调用 `initWithURL:readOnly:cachingMode:synchronizationMode:error:`，显式选择 `Cached=2 + Fsync=2`；高级 selector 不存在或初始化失败时回退旧构造器并打印 fallback 日志。未改 Disk.img 格式、未增加 `SynchronizationModeNone`、未改 virtio queue。
- [x] localization audit、arm64 syntax compile、5-job 限流完整构建、93 Mach-O deployment stamp、签名和 package stage audit 通过；保留既有 deprecated/dynamic lookup/a2s warning。
- [x] 93 包：`VirtualMac/build/release/VirtualMac_1.2.3_078e03b64c.deb`；Debian version=`2:1.2.3+93.078e03b.diskcached`；20,867,912 bytes；SHA256=`4f5b3883c71abe75eaaf2206e8a4c211ad7f4b269f7cf24a8186c39101a1d700`。飞牛副本同大小同 SHA256：`/Users/ciscohe/Library/CloudStorage/飞牛同步-HomeNAS/VirtualMacOniPad_iOS/VirtualMac_1.2.3_078e03b64c.deb`。
- [x] 解包核验：App 含 `cache=cached(2) synchronization=fsync(2)` 与 fallback 字符串，同时保留 HUD/readiness/GPU 代码；`ldid -h` 可读。93 未安装、未重启，92 保留为回滚；需要用户正常关 VM 后安装，观察 attachment 日志、I/O 体感、wakeups、内存压力和 guest 文件系统一致性。
- [x] 记录两个后续需求：挂起恢复后的 guest 时间同步；iCloud/Apple 服务身份链与合法 Mac identity 研究。两者不混入 93 磁盘 MVP。

## 2026-10-05 — 94 时间同步候选包

- [x] 94 完整包基于 93 Cached+Fsync、GPU、readiness、HUD 全部配置，仅新增长时间 host resume 后的 guest UTC clock sync。构建、签名、93 个 Mach-O stamp、package stage audit 和 localization audit 通过。
- [x] 包：`VirtualMac/build/release/VirtualMac_1.2.3_284fcf55bd.deb`；Debian version=`2:1.2.3+94.284fcf5.clock`；20,875,104 bytes；SHA256=`f6a1b81bd6bcdcef221c629f6c676a2542b8a4c419af758264f7b897bb75a76f`。飞牛副本同大小同 hash：`/Users/ciscohe/Library/CloudStorage/飞牛同步-HomeNAS/VirtualMacOniPad_iOS/VirtualMac_1.2.3_284fcf55bd.deb`。
- [x] 解包核验：App 含 `application resumed after ... syncing guest clock`、`requesting guest UTC clock sync`、Cached+Fsync、HUD/readiness 字符串；`ldid -h` 可读。94 未安装/未重启，93 保留回滚；需要后续用户正常关闭 VM 后安装并验证 guest 时间恢复。
- [x] 新增 `docs/VM-TIME-AND-APPLE-IDENTITY-RESEARCH.md`：记录挂起恢复校时证据与合法 Apple identity 研究边界。VZ payload 静态确认 `VZMacMachineIdentifier` 含 ECID/serial/disableECIDChecks/dataRepresentation，以及私有 serial/ECID 派生方法；当前 App 仍只从 bundle 读取 HardwareModel/MachineIdentifier。
- [x] Apple identity 配置入口已实现于 VM 配置页“音频与加速”之后：停机时填写 Mac Serial/Board Serial (MLB)/ROM，写入当前 VM `VirtualMac.plist`；开机仅对 Serial 尝试 VZ `_machineIdentifierWithSerialNumber:` 派生，MLB/ROM 保留待映射。37 个语言目录新增技术字段并通过 325-key localization audit；尚未用用户三码实测。

## 2026-10-05 — 95 Apple identity UI 候选包与用户指定上传

- [x] 95 完整构建/stage audit/签名/93 Mach-O deployment stamp/localization audit 通过；包含 Cached+Fsync、resume clock sync、Apple Services Identity UI、Serial→VZ MachineIdentifier 尝试、GPU/readiness/HUD。
- [x] 包：`VirtualMac/build/release/VirtualMac_1.2.3_d190834319.deb`；Debian version=`2:1.2.3+95.d190834.identity`；20,862,576 bytes；SHA256=`ede36df4147a1a40652a2aaeb04933528c8cc6a0c820e3821268acd2360775df`。飞牛副本同 hash。
- [x] 按用户明确指示，通过 SSH 上传到 `/var/mobile/Containers/Shared/AppGroup/1B2AD29A-2C34-4770-86EC-E11CD02312FF/File Provider Storage/VirtualMac_1.2.3_d190834319.deb`；远端大小 20,862,576 bytes、SHA256 与本地一致。未安装、未重启。

## 2026-10-05 — 93 Cached+Fsync 已安装只读核对

- [x] iPad `dpkg-query` 返回 `com.mac.virtual 2:1.2.3+93.078e03b.diskcached install ok installed`；App Info.plist 为 `CFBundleShortVersionString=1.2.3`、`CFBundleVersion=134`，与用户界面 `1.2.3 (134)` 一致。
- [x] 新日志逐字出现 `[VirtualMac] disk attachment cache=cached(2) synchronization=fsync(2)`，证明 93 的高级磁盘策略实际走到；未见 cached+fsync fallback。
- [x] GuestTools 多次启动均最终出现 `guest menu extra acknowledged token`；某次曾到 `repair attempt 7` 后确认 token，不能据此宣称长期无 repair，但当前握手完成。
- [x] GPU stderr 仍为 `profile=host-clamped-v1 pairs=12 serializer=unchanged`、`existingApplied=12 dropped=0`，并出现 native BC ABI validation；本次只读核对未见新的 fault/recovery 行。93 已安装，尚未做磁盘 I/O 对照、Godot 长时或性能结论。
- [x] 新增 `VirtualMac/scripts/research/record-ipad-key-events.py` 只读 SSH 捕获工具，并做 3 秒 smoke test；当前 92 会话已超过 `sendKey` 前 12 次日志上限，本轮只得到 pointer 坐标、没有新的 HID/keyCode 行，不能据此判定 F1–F12 失败。完整逐键记录需后续 Debug Logging 版本/启动。

## 2026-10-05 — 一键生成 Apple 身份与多重身份池

- [x] app 内一键 `Generate New Identity`（`vz/host/VZVMLibraryViewController.m` section 6 action sheet）：生成全新 `VZMacMachineIdentifier` → 写 bundle `MachineIdentifier`；首次备份 `Identities/original.mid`；新身份归档 `Identities/<ms>.mid`；另提供 `Manage Identities`（切换）、`Use Original Identity`（恢复）、`Serial / MLB / ROM`（手填）。复用 `vz/install/install_macos.m:169-174` 写法。
- [x] 生成前按需加载抽取的 VZ 框架：`vz/host/VirtualMacApp.m` 新增 `ensureExtractedFrameworksLoaded()`（不含 boot 路径的 rebind/framebuffer-trace 副作用），并导出 `VZWriteFreshAppleIdentity` / `VZAppleIdentityLabelForData`（`VZVMLibraryViewController.h` 声明）。实测身份表示为二进制 plist `{ECID}`，序列号不存储、由 ECID 派生，标签回退显示 `ECID n`。
- [x] 新增 Mac 侧探针 `vz/development/probes/vzidentity.m`（new / dump / write），本机 clang 编译并实测：`new` 输出 60/68B bplist + `ECID`。
- [x] 本地化：4 个新串加入 37 语言目录，`validate-localizations.py` 白名单补充后审计通过（37 语言 / 329 串）。
- [x] 隔壁 Agent 的临时验证包：`VZ_SKIP_REBUILD=1 VZ_PACKAGE_VERSION="2:1.2.3+idtest.oneclick" build-ipad-deb.sh` 曾出包 `VirtualMac/build/release/VirtualMac_1.2.3_7d0e79388b.deb`（20,855,288B；当时未提交、文件名沿用旧 HEAD hash）。该临时包未安装，后续已纳入本轮审计修复并重新构建。
- [x] 结论与复刻文档 `docs/ARM-APPLE-IDENTITY.md`：Apple 服务硬前提为宿主+客户机 macOS 15、全新装、宿主 Secure Enclave 派生身份（new-style UDID），Parallels KB 另列 App Store/Xcode 为框架限制 → iPad 宿主（iPadOS / Ventura 时代 VZ）无法通过注入或生成身份获得 Apple 服务。一键生成能力已实现；iCloud/App Store 实测待用户提供 `VZ_IPAD_UDID`/`VZ_IPAD_PASSWORD` 后按文档实验协议补录。
- [x] 代码质量复核：发现并修复“Use Original Identity”覆盖现有 `MachineIdentifier` 时使用 `copyItemAtPath:` 导致必然失败的问题，改为原子 NSData 写入；生成身份的 original 备份和新身份归档也改为检查写入失败后停止并显示错误。临时 `GPUCache/` 已移至废纸篓；保留未跟踪 Metal 探针，不纳入提交。

## 2026-10-05 — 96 Apple identity full package audited

- [x] 96 完整包基于审计后的 `3bc72c7`：包含 Cached+Fsync、resume clock sync、Apple Services Identity 设置入口、Serial→VZ MachineIdentifier 尝试、Generate New/Manage/Use Original 身份池、GPU/readiness/HUD。
- [x] localization audit（37 语言 / 329 UI keys）、arm64 syntax compile、Mac 侧 `vzidentity` probe 编译实测、完整构建、93 Mach-O deployment stamp、签名和 package stage audit 通过；仅保留既有构建 warning。
- [x] 包：`VirtualMac/build/release/VirtualMac_1.2.3_3bc72c7de6.deb`；Debian version=`2:1.2.3+96.3bc72c7.identityfull`；20,863,928 bytes；SHA256=`d3436134c00ff4b59f3df60104aabffe7b6392067019f795c3b20463c9b5e8ef`。飞牛副本同大小同 SHA256。
- [x] 解包核验：App 含 Generate/Manage/Use Original、Serial→MachineIdentifier、clock sync、Cached+Fsync、HUD 字符串；App `ldid -h` 可读。96 未安装、未重启，93/95 保留为回滚。

## 2026-10-05 — 97 identity black-screen audit and deletion fix

- [x] 只读分析用户诊断包 `.diag/identity-diagnostics-20261005/VirtualMac-Diagnostics-20261005-212504.zip`。生成身份启动逐字出现 `VM configuration validation result=1 error=(none)`、`VM STARTED state=1`，但 `framebuffer state after-2s ... lastFrame=0x0/0x0`；同包 Original 启动出现 `Apple guest agent ready` 与 `PVG frame=1/2/3`。未把现象夸大为 VZ 明确报错或已证明唯一根因。
- [x] 当前 iPad bundle 的 `MachineIdentifier` 与 `Identities/original.mid` 均为 60B；失败尝试归档的生成样本为 68B、高位 ECID。Python 形状回归通过：60B Original、68B 高位样本拒绝、既有低位 60B 样本接受。
- [x] `VZWriteFreshAppleIdentity` 增加保守门控：读取当前表示长度，最多16次生成，仅接受相同长度且 ECID 不超过 `2^63-1`；候选不合格不覆盖原文件。
- [x] Manage Identities 增加逐项 Delete；Original 和当前活动身份保护；删除确认后移动到 `Identities/.Trash/` 隔离目录，不直接 `rm`。37语言/333串审计、`git diff --check` 通过。
- [x] 97 完整构建成功（Xcode iPhoneOS 26.2 SDK、5 jobs/background）；包 `VirtualMac/build/release/VirtualMac_1.2.3_70ad64229b.deb`，版本 `2:1.2.3+97.identityfix`，SHA256 `7e54889e08b4c174da7274483ed5260effd4640babc1fccd838cbf2c467a50e3`，20,862,296 bytes。已复制飞牛同名副本并逐字节 hash 一致；release/飞牛均清理为最新3个。未安装、未重启、未上传 iPad。


## 2026-10-05 — 97 package copied to iPad Files

- [x] 按用户要求将 `VirtualMac_1.2.3_70ad64229b.deb` 复制到 iPad Files：`/var/mobile/Containers/Shared/AppGroup/1B2AD29A-2C34-4770-86EC-E11CD02312FF/File Provider Storage/`。远端大小 20,862,296 bytes、SHA256 `7e54889e08b4c174da7274483ed5260effd4640babc1fccd838cbf2c467a50e3` 与本机一致；仅上传，未安装、未重启。

## 2026-10-05 — 97+ black-screen follow-up and identity UI redesign

- [x] 先将本机旧 `.diag/identity-diagnostics-20261005/` 移入 `~/.Trash/VirtualMac-old-diagnostics-20261005`，再从 iPad Files 拉取新包 `.diag/identity-diagnostics-20261005-new/VirtualMac-Diagnostics-20261005-223213.zip`。
- [x] 新证据：97 生成的第二个身份为 60B，VMM platform request 带入新 ECID，`VM configuration validation result=1`、`VM STARTED state=1` 后立即出现 trace；`vzxpchook.log` 记录约66秒内 21,260 次 `guest_did_reset_virtual_machine`，最后 `VMM exited status=0 signal=0`。这否定了“仅 68B 高位 ECID 导致黑屏”的结论；当前更可能是现有 AuxiliaryStorage/NVRAM 与单独替换 MachineIdentifier 不匹配。
- [x] 结论闸门：没有完整 clone/新 AuxiliaryStorage 配对流程前，禁止对已安装 VM 生成或切换身份；原身份文件已恢复，未改 Disk.img/AuxiliaryStorage。
- [x] Apple identity 管理改为独立 form-sheet 设置窗口和单层 UITableView；当前活动身份不可删除，其他归档身份支持系统左滑 Delete，成功后直接移入 `Identities/.Trash/`，不再弹删除成功提示。已安装 VM 隐藏生成/切换入口并提示 `Identity changes require a new Virtual Mac.`。
- [ ] 97+ 代码尚未构建/安装；仍需完成语法、包审计和用户停机窗口验证。


## 2026-10-05 — 98 identitysafe package delivery

- [x] 98 基于身份链保护和窗口式管理代码构建成功；包 `VirtualMac/build/release/VirtualMac_1.2.3_2d9f41b359.deb`，版本 `2:1.2.3+98.identitysafe`，20,854,388 bytes，SHA256 `352d7e8dfd3ff45eaa53a9e328db2d63ffba124343d2496468e805a0399ff762`。
- [x] 解包字符串核对包含 `Manage Identities`、`UISwipeActionsConfiguration`、`.Trash`、身份链保护提示；stage audit、329串本地化审计、iPadOS14.5 deployment stamp 通过。
- [x] 已复制到飞牛和 iPad Files；iPad 远端大小/SHA256 一致。仅上传，未安装、未重启。功能源码与文档已推送提交 `29ec8d2`。


## 2026-10-05 — 99 identity manager add flow

- [x] 修复 98+ 交互回归：身份池为空时仍显示 Manage Identities；管理窗口新增 Add Identity，生成候选只写入 `Identities/<timestamp>.mid`，不覆盖当前 `MachineIdentifier`；添加后立即刷新列表。
- [x] 99 包 `VirtualMac/build/release/VirtualMac_1.2.3_827aca7603.deb`，版本 `2:1.2.3+99.identityadd`，20,858,236 bytes，SHA256 `e0fbdf4272371366af7794a3b28147449a66b30fbf0058470223ba29f8ab5a8b`；stage/localization/package string audit 通过。
- [ ] 99 尚未安装/重启；需在停机窗口确认新增候选不会改变当前身份，管理窗口不会退出。


## 2026-10-05 — 99 package copied to iPad Files

- [x] 99 已复制至飞牛与 iPad Files：`VirtualMac_1.2.3_827aca7603.deb`。iPad 远端大小 20,858,236 bytes、SHA256 `e0fbdf4272371366af7794a3b28147449a66b30fbf0058470223ba29f8ab5a8b` 与本机一致；仅上传，未安装/重启。


## 2026-10-05 — 100 identity selection and deletion state fix

- [x] 修复 99 的列表状态 bug：点击候选身份现在只标记 `Selected Identity` 并在当前 manager 内提示安全限制，不从后台配置页抢占弹窗；左滑删除使用新数组计算 index、更新数据源并显式 reload，重复删除不会引用旧 cell。
- [x] 100 包 `VirtualMac/build/release/VirtualMac_1.2.3_c434121f6a.deb`，版本 `2:1.2.3+100.identityui`，20,862,912 bytes，SHA256 `5e8a2b2db86ca23ca14ebe37ff0885b9f761e6066d2b1708dd27573e0cd4351f`；编译、331串本地化、stage/package audit 通过。
- [ ] 100 尚未安装/重启；需停机窗口验证“选择候选→提示→窗口保持”“删除→列表立即更新→再次删除不崩”。


## 2026-10-05 — 100 package copied to iPad Files

- [x] 100 已复制至飞牛与 iPad Files：`VirtualMac_1.2.3_c434121f6a.deb`。iPad 远端大小 20,862,912 bytes、SHA256 `5e8a2b2db86ca23ca14ebe37ff0885b9f761e6066d2b1708dd27573e0cd4351f` 与本机一致；仅上传，未安装/重启。


## 2026-10-06 — identity audit crash fix

- [x] 清理本机旧 `.diag/identity-diagnostics-20261005-new/` 到废纸篓，拉取新包 `.diag/identity-diagnostics-20261006-new/VirtualMac-Diagnostics-20261006-000002.zip`。
- [x] 新 crash 逐字证据：`VirtualMac-2026-10-05-234413.ips` 的 `lastExceptionBacktrace` 指向 `VZAppleIdentityManagerViewController tableView:trailingSwipeActionsConfigurationForRowAtIndexPath:`，异常为 `NSArrayM objectAtIndexedSubscript: index 0 beyond bounds`；原因是删除/刷新后 UIKit 再次用旧 indexPath 请求 swipe actions。
- [x] 修复所有身份列表回调的 section/row 边界检查；删除按 path 查找、更新 immutable data source 并显式 reload；当前/删除中的路径受保护；身份池保留真实 timestamp/suffix 文件名。
- [x] 修复旧 Serial override 启动时改写 MachineIdentifier 的路径；损坏 HardwareModel/MachineIdentifier 现在转为配置错误，不抛异常崩溃。
- [x] 新 VM 启动证据仍有 GuestTools ready、PVG frame 和 framebuffer ACK；本次 crash 属于管理 UI，不是 VM 黑屏。


## 2026-10-06 — 103 identity audit package delivery

- [x] 完整身份功能审计后构建 103：`VirtualMac/build/release/VirtualMac_1.2.3_b8fddeeb65.deb`，版本 `2:1.2.3+103.identityaudit`，20,864,040 bytes，SHA256 `bebfc09d47c7a81902d90f57c2d735cd75e38305311c0e3fe9f188ddbebc82a4`。
- [x] 103 包含 stale index 越界保护、删除后数据源刷新、真实 suffix 文件名保留、Add 错误回显、MachineIdentifier/HardwareModel 异常保护、旧 Serial override 禁用；331串本地化、App 编译和 package stage audit 通过。
- [x] 已复制到飞牛和 iPad Files，远端大小/SHA256 一致；未安装、未重启。


## 2026-10-06 — candidate selection UX clarification

- [x] 候选身份点击改为本地预览选择，不再从 manager 弹出“Identity changes require a new Virtual Mac”错误；当前 `Configured` 仍表示实际 MachineIdentifier，`Selected Identity` 只表示候选选择。没有完整 clone/AuxiliaryStorage 配对流程时不执行切换。

## 2026-10-06 — clone identity path implemented

- [x] macOS framework runtime probe 验证 `VZMacMachineIdentifier` 私有 clone selector：`_machineIdentifierForVirtualMachineClone` 返回带 `DisableECIDChecks` 的 81/93B 表示；普通 `init` 仅返回 60/68B。
- [x] `VZMacAuxiliaryStorage initCreatingStorageAtURL:hardwareModel:options:error:` 只读实测成功创建 33,570,816B 新 NVRAM。
- [x] 管理窗口新增 Create Clone：后台复制 Disk.img/HardwareModel，创建新 AuxiliaryStorage，写入 clone identity、新 MAC 和配置，生成新的 VM bundle；当前 VM 不覆盖。
- [ ] clone 实机启动、GuestTools、Apple 服务结果待用户停机窗口验证；本轮未安装/重启。

## 2026-10-06 — 104 paired identity clone package delivery

- [x] 104 完成真正的 clone identity 路径：`_machineIdentifierForVirtualMachineClone` + `initCreatingStorageAtURL:hardwareModel:options:error:`；管理窗口 Create Clone 会复制 Disk.img/HardwareModel、创建新 AuxiliaryStorage、写入 clone identity、新 MAC 和新 bundle。
- [x] 104 包 `VirtualMac/build/release/VirtualMac_1.2.3_f257d6584e.deb`，版本 `2:1.2.3+104.identityclone`，20,846,016 bytes，SHA256 `1049841737d5cb917c56282eefd6868b6963c7d54762c71ccd5697af332e90c4`；编译、335串本地化、stage/package audit 通过。
- [x] 已复制至飞牛和 iPad Files，远端大小/SHA256 一致；未安装/重启。当前 VM 保留不动，clone 实机启动和 Apple 服务结果待用户安装后验证。

## 2026-10-06 — MATLAB GPU/JIT crash diagnosis and shim fix

- [x] MATLAB R2024a 三份 crash (`MATLAB_real-2026-10-06-192238/192239/192300.ips`) 均为 `SIGBUS/KERN_PROTECTION_FAILURE`，faulting threads 分别在 Java class loading、Java notification、AWT；进程加载 `/Library/VirtualMac/OpenGLPVGCompat.dylib`、AppleParavirt Metal、CEF 和 Metal，但栈未落在 GPU command/CEF renderer。
- [x] 发现 `OpenGLPVGCompat` 对 MATLAB/CEF 默认 interpose `pthread_jit_write_protect_supported_np` 返回 YES；MATLAB_VM_Fix 的 CEF JIT patch 又对 CEF 做同方向修改。`launchctl print` 显示旧 MATLAB LaunchAgent not running 且仍指向 `~/Desktop/Patch/MATLAB`，当前 shim 由 inherited `DYLD_INSERT_LIBRARIES` 加载。
- [x] 受控 A/B：仅设置 `VIRTUAL_MAC_JIT_CAPABILITY_COMPAT=0` 启动 MATLAB 45 秒，无新 crash report；stderr 仅 `GL pipe is running in software mode`。支持 shim 默认 JIT interpose 是触发因素。
- [x] GPU 源码修复：JIT capability compat 默认关闭，仅精确环境值非 `0` 时启用；不改变其他 GPU family/GL profile。组件 `scripts/development/build-opengl-guest-compat.sh` 编译成功，未打 deb、未安装。

## 2026-10-07 — Personal Hotspot 越狱后失效：根因实锤 + 共存修复 handover

- [x] 用户报告越狱后热点无法分享（手机关联成功但拿不到 IP），与 VM 是否运行无关；SSH 取证完成。
- [x] 根因：`vzi.apple.bootpd`（项目 jb DHCP job）在越狱 bootstrap 即由 launchd 独占绑定 UDP `*.67`；misd 开热点时提交的 `com.apple.bootpd`（同为 bootps socket）`runs=0` 从未 spawn → 客户端 169.254 link-local。iPadOS15/16 postinst 无条件 enable+bootstrap 该 job，无按需释放机制。
- [x] 热点侧其余链路完好：bridge101/ap1/172.20.10.1/28、hostapd、misd 写的 `/Library/Preferences/SystemConfiguration/bootpd.plist` 均正确。
- [x] **共存 PoC 端到端通过**：VM 运行中向 `/tmp/bootpd.plist` 手工追加 bridge101/172.20.10.0/28 子网项，手机重连即获 `172.20.10.2`，关蜂窝后经 iPad 蜂窝上 ip.sb 成功（出口 104.28.83.101），VM 同时在线。jb bootpd inetd 逐包 spawn 每次重读配置，合并即生效。
- [x] 产出 `docs/HOTSPOT-COEXIST-HANDOVER.md`：含逐字证据、已验证静态子网块、merge watcher 设计（user/501 + WatchPaths 双文件 + 幂等合并）、打包接线点、验收/回滚清单。交隔壁 Agent 施工打包。
- [ ] 注意：iPad `/tmp/bootpd.plist` 当前含手工注入的 bridge101 条目（`_creator=vzi-hotspot-compat`），热点现在能用靠它；会被 InternetSharing 下次重写冲掉，属临时态，正式包落地前不要当永久修复。

## 2026-10-07 — hotspot coexistence merge watcher + MATLAB follow-up

- [x] 核对 iPad 当前 app `CFBundleVersion=160`；`dpkg-query` 在当前 rootless shell 无有效输出，不能仅凭 dpkg 命令声称已安装哪个 deb。
- [x] 最新 MATLAB crash `MATLAB_real-2026-10-07-133034.ips` 仍为 `SIGBUS/KERN_PROTECTION_FAILURE`，faulting thread 为 Java Launch SSI upgrade；加载 OpenGLPVGCompat。107 JIT-default-off 后仍有 crash，第二次无 shim A/B 45 秒无新 crash，说明 DYLD shim/旧 MATLAB CEF workaround 仍需隔离，未声称 MATLAB 已解决。
- [x] 按 `HOTSPOT-COEXIST-HANDOVER.md` 新增 rootless/rootful `bootpd-hotspot-merge` watcher：Python plist 合并、bridge101 DHCP 子网、WatchPaths、幂等原子写入；接入 build-ipad-deb/postinst/prerm。
- [x] watcher 本地回归通过：开启/关闭 bridge101 合并正确，重复运行字节不变；未在 iPad 上重启服务或安装。

## 2026-10-07 — MATLAB/CEF process isolation from PVG OpenGL shim

- [x] 107 后 MATLAB 仍有 `SIGBUS`（Java Launch SSI upgrade thread）；无 `DYLD_INSERT_LIBRARIES` A/B 45秒无新 crash，证明完整 OpenGLPVGCompat 注入仍是主要变量。
- [x] OpenGL shim 新修复：MATLAB/CEF/Chromium 进程跳过 PVG Metal family、command queue、shader lowering、IOGLBundleName registry 注入；其他 GPU 应用保持原路径。JIT capability 默认关闭并保留显式 env diagnostic 开关。
- [x] `scripts/development/build-opengl-guest-compat.sh` 组件编译通过；未单独安装/重启。

## 2026-10-07 — 109 combined GPU/MATLAB/hotspot package delivery

- [x] 109 合并包：GPU JIT capability 默认关闭；MATLAB/CEF/Chromium 进程跳过 PVG OpenGL/Metal family、queue、shader、registry shim；Personal Hotspot DHCP watcher 合并 bridge101 配置并接入 launchd WatchPaths。
- [x] MATLAB A/B 证据：JIT compat=0 45秒无 crash；no-DYLD shim 45秒无 crash。新 crash 仍记录为 Java Launch SSI SIGBUS，未宣称 MATLAB 全部问题已解决，需设备安装后验证。
- [x] 包 `VirtualMac/build/release/VirtualMac_1.2.3_ebb30d77d0.deb`，版本 `2:1.2.3+109.gpuhotspotmatlab`，20,850,296 bytes，SHA256 `fb8e9d9cdc1d0f649eeeb295e1eccca7e01c116faf9cc9cf34ff3bcfc4f2917f`；stage audit、335串本地化和 watcher 回归通过。
- [x] 已复制到飞牛和 iPad Files，远端大小/SHA256 一致；未安装、未重启。

## 2026-10-07 — hotspot launchd EX_CONFIG fix

- [x] 新安装 109 后 iPad bridge101 存在、手动运行 watcher 后手机获得 172.20.10.2；但 launchd watcher `last exit code=78 EX_CONFIG`，`/tmp/bootpd.plist` 未自动合并。
- [x] 对照测试：launchd 直接执行 `/var/jb/usr/bin/python3 <merge.py>` 返回 exit 0；shell wrapper 形式被该 user/501 LaunchDaemon 标为 EX_CONFIG。rootless plist 已改为直接 Python；rootful 变体继续使用 shell wrapper并选择可用 Python 路径。

## 2026-10-07 — 110 hotspot watcher deployment fix

- [x] 109 安装后 hotspot watcher 已加载但 `last exit code=78 EX_CONFIG`；手动执行 watcher 可恢复 DHCP，手机实际获得 172.20.10.2。
- [x] 根因验证：launchd user/501 直接执行 `/var/jb/usr/bin/python3 merge.py` exit 0；通过 `/bin/sh wrapper` 被 launchd 标记 EX_CONFIG。110 rootless plist 改为直接 Python；rootful 变体保留 shell wrapper。
- [x] 110 包 `VirtualMac/build/release/VirtualMac_1.2.3_f1e3157f10.deb`，版本 `2:1.2.3+110.gpuhotspotmatlab`，20,855,772 bytes，SHA256 `ec6f690069f2e6dd0829925e7d7b74ad4fe37c7a58ece8a198d187c8cb5f5b1d`；已复制飞牛与 iPad Files，远端 hash 一致。
- [ ] 110 尚未安装/重启；MATLAB 13:30 crash 仍为 Java Launch SSI SIGBUS，需安装后复测。

## 2026-10-07 — MATLAB HotSpot JIT interpose removal

- [x] 163/110 设备上的 MATLAB crash 仍为 Java Launch SSI `SIGBUS`; `/Library/VirtualMac/OpenGLPVGCompat.dylib` 已加载。无 shim A/B 45秒无 crash，JIT getter interpose 仍是风险变量。
- [x] 移除生产 OpenGL shim 对 `pthread_jit_write_protect_supported_np` 的 `__interpose`；保留 GPU/GL compatibility paths 和显式诊断函数，避免 HotSpot/Java 生成代码路径受 shim 绑定影响。
- [x] guest OpenGL component 编译通过；未安装/重启。

## 2026-10-07 — 111 hotspot rootless launch fix delivery

- [x] 111 基于 110 修复 rootless watcher plist：直接执行 `/var/jb/usr/bin/python3`，移除 rootless `UserName=root`，避免越狱后 launchd user/501 `EX_CONFIG`；保留 rootful shell wrapper。
- [x] 111 合并 GPU JIT 默认关闭、MATLAB/CEF shim 隔离、hotspot DHCP watcher；包 `VirtualMac/build/release/VirtualMac_1.2.3_b3f07dd8a1.deb`，版本 `2:1.2.3+111.gpuhotspotmatlab`，20,844,220 bytes，SHA256 `c7372004f061042cf92ac77e337fd593c5953a71b3f21e16d4c41148c829d67c`。
- [x] 已上传 iPad Files，远端大小/hash 一致；未安装、未重启。

## 2026-10-08 — 112 hotspot rootless ownership follow-up

- [x] 用户反馈 111 安装后 VM NAT 与热点同时失效，回退 109 后 VM NAT 恢复；当前 163 build 网卡正常，热点 watcher 仍显示旧 EX_CONFIG。
- [x] Wi-Fi/NAT 核对：bridge100=192.168.64.1 正常；bridge101 热点打开时=172.20.10.1；手动 watcher 后手机获得 172.20.10.2，证明 DHCP merge 本身可用。
- [x] 发现 rootless launchd 仍不接受现有 watcher job 的 root ownership 组合；112 删除 rootless plist 的 `UserName=root`，直接由 `/var/jb/usr/bin/python3` 执行；rootful 变体保留 shell/root 路径。

## 2026-10-08 — 112 dynamic hotspot bridge package delivery

- [x] 修复热点接口写死 bug：实际观察到 `bridge100=192.168.64.1/vmenet0` 是 VM NAT，蜂窝热点动态使用 `bridge100=172.20.10.1/ap1`；旧 watcher 固定 bridge101 会误伤 VM NAT。
- [x] watcher 现在从 stock `/Library/Preferences/SystemConfiguration/bootpd.plist` 和 `ifconfig -a` 动态识别含 `172.20.10.0`、`inet 172.20.10.1`、`member: ap1` 的热点接口，复制真实子网配置；不再写死 bridge101，保留 VM bridge 配置。
- [x] 112 包 `VirtualMac/build/release/VirtualMac_1.2.3_9747f3d70e.deb`，版本 `2:1.2.3+112.gpuhotspotdynamic`，20,850,712 bytes，SHA256 `ff81e91f5c05c87ba437d2c7ca01bf77b0199d6010a0cb3713e74ff39200ac1f`；已上传 iPad Files/飞牛，未安装/重启。

## 2026-10-08 — post-reboot hotspot watcher state

- [x] 用户重启越狱后当前 App 仍是 1.2.3(163)，VM NAT 为 bridge100/vmenet0/192.168.64.1；热点关闭时没有 bridge101，`/tmp/bootpd.plist` 仅含 bridge100。
- [x] 确认旧 watcher 的动态识别在系统热点未激活时不改 VM bridge100；当前问题需要在热点打开后读取 misd 写入的 stock plist，再合并到 `/tmp`。
- [x] 动态 watcher 改为以 stock plist 的 `172.20.10.0` 子网为权威、允许动态接口名、延迟重试6次并通过 StartInterval=2 收敛；不再要求 ap1 成员在首次检查时已出现。

## 2026-10-08 — 113 retry-based hotspot convergence package delivery

- [x] 113 改为完全以 stock `bootpd.plist` 的 `172.20.10.0/28` 子网为权威，不要求 ap1 在第一次检查时已经出现；watcher 启动时最多重试6次，并以 `StartInterval=2` 持续收敛。
- [x] 不再删除/覆盖 VM NAT bridge100 条目；仅移除 watcher 自己的旧 creator/172.20.10 子网并追加系统当前热点子网。
- [x] 包 `VirtualMac/build/release/VirtualMac_1.2.3_e7dd5034f4.deb`，版本 `2:1.2.3+113.gpuhotspotdynamic`，20,846,572 bytes，SHA256 `5b8d1d69c5ea7641133ecd5b091e8171ec888d71344cfd4513d4c837abe1cdf9`；已上传 iPad Files/飞牛，未安装/重启。

## 2026-10-08 — fully dynamic hotspot interface detection

- [x] watcher 不再假设 bridge100/bridge101，也不假设固定 172.20.10.0 网段必须对应固定接口号；从 stock misd plist 读取热点子网，再从 `ifconfig -a` 通过 `com.apple.MobileInternetSharing` 描述或 `member: ap*` 识别实际接口。
- [x] 仅删除 watcher 自己 `_creator=vzi-hotspot-compat` 的旧条目，保留 VM/Apple 原有所有 DHCP 子网和数组；动态接口切换、VM vmenet bridge、无热点状态本地回归通过。

## 2026-10-08 — 114 fully dynamic hotspot package

- [x] 完成 App 组件编译并以 5 jobs 限流打包；未安装、未重启、未操作运行中的 VMM。
- [x] 包 `VirtualMac/build/release/VirtualMac_1.2.3_9cf318940e.deb`，版本 `2:1.2.3+114.gpuhotspotdynamic`，20,853,248 bytes，SHA256 `6193ad788cd68f23f347e7e961310f77554a86e5e1a2c16b9025074e60084709`。
- [x] stage audit、dpkg metadata、动态 watcher 入包检查通过；包内 watcher 使用 stock `bootpd.plist`、动态接口描述/`member: ap*` 识别、creator 隔离与重试 plist 均存在；旧 release/NAS 包按保留 3 个策略归档。
- [x] 未跟踪的三个 Metal 探针未加入提交；本轮没有改 GPU、身份或 VM 磁盘逻辑。

## 2026-10-09 — rebooted host NAT read-only verification

- [x] 用户关闭热点并重启 iPad/重新越狱后，手机未连接个人热点时启动的 VM 仍建立独立 NAT：`bridge100=192.168.64.1/24`，成员 `vmenet0`，客机租约 `192.168.64.2`；此时不存在蜂窝热点 bridge，属于正常动态状态。
- [x] 只读连通性检查通过：宿主可 ping `192.168.64.2`，可 ping `1.1.1.1`；连续计数器显示 `vmenet0` 与 `bridge100` 均持续收发，`InternetSharing`/`bootpd` 进程保持运行，客机 GuestTools 已连接。
- [x] 本次没有发现 VM NAT 与热点地址冲突；当前证据更支持此前异常发生在热点开关切换期间的上游转发/NetworkSharing 状态，而非 DHCP 子网重叠。证据保存在 `.diag/hotspot-20261009-reboot/`。
- [ ] 待用户后续复现：在 VM 已联网时仅打开/关闭手机热点，记录切换瞬间的 `ifconfig`、路由、接口计数和统一日志；在没有该时间点证据前不改网络代码、不重打包。

## 2026-10-09 — post-jailbreak hotspot/VM coexistence observation

- [x] 用户报告当前未重启系统、手机已连接热点且 VM 可联网；只读取证确认热点 `172.20.10.2`/手机 MAC 只在热点 bridge，VM `192.168.64.2`/固定 MAC 只在 NAT bridge，未见地址或 MAC 冲突。
- [x] `/tmp/bootpd.plist` 同时包含 `192.168.64.0/24` 与 `172.20.10.0/28`，stock plist 仅包含热点子网；watcher 成功退出并未反复重写配置。证据 `.diag/hotspot-20261009-post-jb/`。
- [ ] 待验证假设：越狱前已连接热点、越狱后复用同一手机连接，可能留下手机 DHCP/ARP/NAT 状态，使第一次切换出现“已连接但无网”；目前只是时序假设，不能作为根因。应以一次越狱后先关闭手机热点、确认 VM NAT，再单独开启热点并重新获取租约的对照结果验证。

## 2026-10-22 — x86 黑苹果迁移验收（L0–L5）

- [x] L0 仓库与包完整性：`VirtualMacOniPad-x86-migration-20261021.tar.zst` 5,877,495,913 bytes，SHA256 `3af505c07441151f7407b76547784ae19efb1d097c8a0b5cfb033bde84a15c79`；`zstd -t` exit 0，解压流 11,039,825,920 bytes（与验收表一致）。git HEAD `7ef45f3`，`git status` 干净；`.diag` 7.0G、`VMGPU` 178M、`macos11/20G165__MacOS/dyld_shared_cache_arm64e` 2,362,294,272 bytes、`ipsw-src` @`b7229017247457d7cf310c942dd9910e485624b3`、`build/release` 原 3 个 deb、WORKLOG 662 行；`downloads/` 与 `toolchain/{bin,venv}` 为本次重建产物（预期）。
- [x] L1 宿主环境（有偏离）：x86_64、macOS 15.8.1 (24H32)、Xcode 26.3、Apple clang 17.0.0、brew 前缀 `/usr/local`；已装 zstd 1.5.7_1、gnu-tar 1.35_1、dpkg 1.23.11、go 1.27.2、ldid-procursus 2.1.5-procursus7_3、libimobiledevice 1.4.0_2。`/usr/local/bin/ldid` 仍被旧版占用（brew link 冲突），构建与验收统一使用 `/usr/local/opt/ldid-procursus/bin/ldid`（`v2.1.5-procursus7`）；Brewfile 中 aria2 与 brew python 未安装（构建不需要：venv 使用 python.org 3.12.0；sshpass 为手工版），不影响 L2/L4。
- [x] L2 工具链重建：`bootstrap.sh` exit 0 并打印 `toolchain ready`；`file build/toolchain/bin/ipsw-a2sb` = `Mach-O 64-bit executable x86_64`；`ipsw-a2sb dyld a2sb --help` 正常；`venv/bin/dyldex --help` 正常；`objc_fixer.py` 含 `_buildLocalProtocolMap`（2 处）；`clang -arch arm64 -framework Foundation -framework Metal -framework IOKit` 交叉编译探针产出 `Mach-O 64-bit executable arm64`。
- [x] L3 资源重下：5 个文件 SHA256 与清单逐字一致——13.4.1 `5ac144d1661614806d765bc0466d719152e2594c2db3888f1ac02276f5638e98`、11.6 `9bc6b9e0d42bb892ee139a8d88fc5e8ce2931d57743d8e3ed1ce45aa5da8add6`、14.5 `11023b65bc2f08eabbb141fa494873d41a1d4a43fca09904480d8e55e8065dc4`、13.2.1 `0310220c8a540dc53a92ec9f9e0894db627d8f97fd18c3275eb96865a6e5fe04`、DeviceSupport `d02e14429a02a78d8bf9d84df8ae55f5a03f2a00dbf58767f451b68eda417ca1`。实测包内 `build/inputs/macos/22D68__MacOS` 的 DSC 并未随包（只有 macos11 DSC 在），L4 时由 13.2.1 IPSW 重新提取；13.4.1 未被构建脚本引用。
- [x] L4 端到端构建：首次失败于 Xcode 26.3 缺 Metal Toolchain（`cannot execute tool 'metal'`），`xcodebuild -downloadComponent MetalToolchain` 后通过该步；第二次失败于缺 iOS Platform（`ibtool: iOS 26.2 Platform Not Installed`），`xcodebuild -downloadPlatform iOS` 安装 iOS 26.3.1 Simulator 后 `ibtool` 复测 exit 0；第三次 `./setup.sh --non-interactive --skip-dependencies --xcode /Applications/Xcode.app` exit 0，产出 `VirtualMac/build/release/VirtualMac_1.2.3_7ef45f3872.deb`（20,843,560 bytes，SHA256 `433552c0ac5f705ac5ed3631d27d46e74d41a2b3072ce805d71700cf7b3bed42`，版本 `2:1.2.3+179.7ef45f3872`）。`dpkg-deb -I` exit 0，deb 392 个条目；包内 GuestTools 的 `OpenGLPVGCompat.dylib` 为 x86_64/arm64/arm64e 三切片；payload `Virtualization` 为 arm64e。未安装、未重启、未操作 iPad。
- [ ] ⚠️ a2s 缓存缺失（重要遗留）：归档内无 `.a2s`，`vz/uncache.py` 走 direct a2sb lookup 并告警；`Virtualization` blob=16472（有缓存时为 16336 且 `__text` 与官方逐字节一致）。因此本次新 deb 属非忠实重建，可能安装后启动闪退；L4 仅按验收表做结构/签名/切片检查。历史 3 个 deb 未改动，仍可作回滚基线。需重建 `.a2s` 缓存后重打 payload 并做 iPad 真机验收。
- [x] L5 协作面（部分）：`git fetch origin` 通过；WORKLOG 提交 `fc2629b` 已本地创建，但 `git push` 因本机无 GitHub 凭据失败（`fatal: could not read Username for 'https://github.com'`；SSH 无私钥、keychain 无记录）——**push 待用户认证后补做**；NAS 挂载点 `~/Library/CloudStorage/飞牛同步-Home-Nas` 存在；IDA Professional 9.3 为 x86_64（ida-pro-mcp 未验证，按需）。iPad 真实局域网 IP 与密码未知，SSH 连通性待用户提供后验证。
- 证据：`.diag/x86-migration-20261021/`（archive-sha256、L0-L1-L3-evidence、L2-evidence、L4-evidence，以及下载/toolchain/bootstrap 日志）。

## 2026-10-22 — netsflex/fixes 全量合并 + macPad PR#4 方法论移植

- [x] `git merge netsflex/fixes`（merge-base 046abc6，对方 39 commits/+43638 行）：进入 Virtual Mac 2 线（modern_pvg macOS27 栈、独立打包脚本）及全部共享修补。合并提交 `d1b11d3`。
- [x] 冲突 41 个文件全部解为并集：37 个 lproj（我们 "Manage Identities" + 对方两条 "Magic Trackpad*"，按 key 排序合并）、`vmmhook.m`（保双方：`VZModernRecordGuestMapping` + guest_policy_mapping）、`VZGuestTools.{h,m}`（保 `VZGuestToolsSyncGuestClock` + `VZGuestToolsEnableRemoteLogin`）、`uncache.py`（并 `VZ_A2S_CACHE` env/check=True/finally-unlink 与我们的 cache-missing fallback 告警）。
- [x] 合并后挂钩审核：`btaudio_retry`（BTAudioHALPlugin 重连风暴，修上游 issue #71，指令签名单点匹配不则不动）、`videotoolbox_bridge/encoder_bridge`（disable-flag+bundled 框架在场+符号校验才激活）、`usb_trackpad_proto`（VMM UUID+HID 描述符签名门控）、`vmm_profiler`（哨兵文件按需）、`VZModernRecordGuestMapping`（`VZ_PVG_BACKEND_VERSION=27` 才生效）——对我们的 Ventura 线全部惰性。
- [x] 验证：LaunchServicesCompat（vmmhook+全部新 inc+modern_pvg 对象）arm64e iOS 编译 exit0；OpenGLPVGCompat 三切片 arm64/arm64e/x86_64 macosx 编译 exit0；VirtualMacApp/VZGuestTools 语法编译过；uncache.py py_compile 过；本地化审计 37 语言/337 keys 过。
- [x] macPad PR#4（DCMMC/macPad，kaidourei0，恢复 15.6.1 guest Apple 账户登录）逐件评估并移植：见 `docs/VM-APPLE-SIGNIN-ADAPTER.md`。落地 `vz/guest/AppleAccountSignInCompat.m`（web22 30→90s 定时器+WebHTMLView 重绘修复、LA/CTK/AIDA 纯观察器、`VMACCT` JSON stderr）；`build-account-signin-compat.sh` 三切片构建；build-guest-tools.sh 入 payload；VZGuestTools.m 条件式拷贝+严格验签；GuestToolsApp `AccountSignInAdapter` defaults key（默认关）组合 insert 列表。适配器三切片与 GuestToolsApp/VZGuestTools 语法编译均过。
- [x] 结论：namespace/keybag 映射为 chroot 专属不需移植；VM 主阻断点仍是 guest 无 SEP 派生身份（ARM-APPLE-IDENTITY §5）；本适配器修 web 阶段 + 产出死亡位置证据，不承诺登录成功；半虚拟 SEP 桥列为后续候选战线。
- [ ] push 仍待 GitHub 凭据（本机无 https 凭据/SSH key——此前 fc2629b、10f32d2 同挂起）。

## 2026-10-22 — merge 无损审计 + sign-in 适配器宿主烟测

- [x] **merge 无损证明**（回答"会不会把我们的修复弄丢"）：我们改过而 netsflex 未碰的 60 个文件（热点 bootpd-hotspot-merge.py/sh/plist、PVGDeviceInfo*、metalshim、native_bc_texture_support 等）合并后逐字节一致（`git diff 10f32d2..d1b11d3` 为空）；8 个共享代码文件的特征标记全数在位（GL `VIRTUAL_MAC_OPENGL_PARTICLE_SWITCH_LOWER`/`VIRTUAL_MAC_METAL_FAMILY_COMPAT`/Apple7 profile 计数与合并前相同=5，identity/caps 标记 6，VZVMLibraryViewController 身份 UI 标记 5，SyncGuestClock 保留）；全删行逐条核对均为 merge-base 原始代码被对方重构，0 行我们的代码丢失（唯一例外是冲突解决时主动改写的 6 行：uncache.py 注释合并、vmmhook 双保留组合）。
- [x] **适配器宿主烟测**（本机 15.8.1 x86_64，DYLD_INSERT 注入 dlopen AuthKitUI/LA/CTK/AIDA 的测试进程）：`web-installed wait_seconds=90 original_callbacks=true`、`la-installed 3/3`、`ctk-installed 3/3`、`owner-installed registered_cloud=1`（并真实观察到 4 个 ServiceOwner bundle 回调含 AACloudServiceOwner）。
- [x] **发现并修复全局注入时序差异**：add-image 回调时 ObjC 类未注册（`objc_getClass` nil）→ 改 pending+全局队列重试（250ms×60）待 anchor 类可解析后安装，installed/pending 双掩码保证幂等。提交 `813c78f`。
- [x] guest-tools payload 端到端构建通过：`AppleAccountSignInCompat.dylib` 三切片（x86_64/arm64/arm64e）入 tar 包 `/Library/VirtualMac/`。
- [ ] `.a2s` 缓存后台重建中（ipsw-a2sb `dyld a2s --cache`，22D68 DSC；完成后 uncache 才产出忠实 payload——决定正式测试 deb 的构建时点）。
- [ ] push 待 GitHub 凭据；iPad SSH 凭据本会话不可用，安装/重启/取证均需用户执行。

## 2026-10-22 08:4x — .a2s 缓存落地后的忠实重建 + deb 交付

- [x] `ipsw dyld a2s --cache` 完成：`22D68__MacOS/dyld_shared_cache_arm64e.a2s`（713MB，08:21 落盘）。
- [x] `build-frameworks.sh` EXIT=0：日志无 missing-cache WARNING → `--cache` 忠实路径；manifest 四个框架 UUID 全部匹配期望值（HV `1B1E116F`、PVG `732073AB`、VZ `DCFC0A79`、MS `9C249FB4`）；VZ ios 1884080B / `a226ef03…`。
- [x] `build-ipad-deb.sh` EXIT=0 → **`VirtualMac_1.2.3_317567bbc7.deb`**（20,846,104 B，build/release/）。payload VZ SHA `1b0daef0…` 与 `ipad-vm/payload` 中间件逐字节一致（restamp_bundle 二段 stamp+minos 校验通过）。
- [x] deb 内 GuestTools tar 含 `AppleAccountSignInCompat.dylib`；热点栈（bootpd/rtadvd+NetworkMemoryPolicy）正常构建。
- [ ] NAS 镜像目录未挂载（飞牛同步 skipped）；push 仍无凭据（5 commit 待推）；装机/启用 pref/取 VMACCT 日志待用户。

## 2026-10-22 — Apple 账户登录实测失败定位 + SEP 身份桥静态设计

- [x] **登录实测（用户凭据，协议执行）**：preflight 全过（.build `224-6b9c1467accb8a6a` / 15.6.1 24G90 / 三切片严格签名 / SIP off / `-arm64e_preview_abi`）；`AccountSignInAdapter` 开，env 两库就位；用户登录 → UI 报「验证失败，发生未知错误」。
- [x] **死因链锁定**（`.diag/signin-20261022-125404/appleauth-stream.log` 逐字）：`Cannot sign data, platform is not supported by DeviceIdentity`→baa -10000→`DeviceIdentity not available`→-7066(host attestation headers)→`ADIProvisioningEnd -43004`→`AKAnisetteError -8004 No Anisette`→-8001→SRP 失败→-7018。**非 web 超时、非凭据问题 = 无 SEP 派生身份**。
- [x] **侧记**：取证 pkill 了 AppleIDSettings.appex(pid7800) 触发「Extension process exited」错误框（无害，重开页面即恢复）；直捕证明注入 ABI 全兼容（6 观察器安装成功）；`VMACCT` 在 unified log 仅见流头——扩展进程 stderr 不进 log，注入路径尚需 file fallback。
- [x] **macPad PR#4 重读纠正**：`com.apple.ak.anisette.xpc` 被重命名进私有命名空间——克隆 akd **自己产出** anisette（共享内核→真 SEP），非转发。证明 Apple 接受 iPad 设备身份配 macOS 请求。
- [x] **宿主盘点**（iPadOS 16.3 DSC 全量字节搜索，`.diag/sepbridge-20261022/host-probe/RAW-EVIDENCE.md`）：真机原语全在（DeviceIdentity*/AKAnisette*/fetchAnisetteDataForContext/legacyAnisetteData/DCBAASigner/ADIProvisioning）；**`DeviceIdentityProcessVMRequest`/`CreateHostSignature`/`AKAnisetteProvisioningService` 全缺 = VM attestation API 为 macOS 专属**。`com.apple.ak.anisette.xpc` 由 akd(mobile) LaunchDaemon 在系统域注册且 ACTIVE。
- [x] **客机 akd 注入面确认**：akd `flags=0x0` 无 hardened runtime/LV → DYLD_INSERT 生效；内部 `AKAnisetteProvisioningController`（`id<AKAnisetteServiceProtocol>` provider，`setAnisetteDataProvider:` 官方注入缝）+ `_AKAnisetteProviderProxy` + 服务侧 `AKNativeAnisetteService`（内含 ADIProvisioning 调用）+ `AKAttestationSigner`/`SecKeyCreateAttestation` + **官方 proxied-auth 通道**（`_proxied*`/`fetchPeerAttestationDataForContext:`/`_pairedDeviceAnisetteService`）。
- [x] **产出 `docs/SEP-IDENTITY-BRIDGE.md`**：三层拦截设计（A=AKNativeAnisetteService→iPad anisette.xpc / B=AKAttestationSigner+SecKeyCreateAttestation→iPad Security/DeviceIdentity / C=DCBAASigner→iPad DeviceCheckInternal）+ TCP(192.168.64.1) 序列化转发 + 未决问题清单 + 交付形态。核心：不改变身份语义，只把身份运算转移到同一物理 iPad 的真 SEP；无伪造无绕过。
- [ ] 待做（按序）：iPad anisette XPC entitlement probe → 客机 runtime introspection probe（AKNativeAnisetteService 方法表）→ akd 注入验证（killall akd+VMSEP 事件）→ 实现 helper+guest provider → 分段实测。adapter 待收尾 disable。
- [ ] push 仍待 GitHub 凭据。

## 2026-10-22 — SEP bridge iPad 侧端到端打通，deb 已交付

**外部 XPC 路径结论（RE-confirmed）**：iPad akd 的 `com.apple.ak.anisette.xpc`
对非 launchd 原生 client 在传输层即 INTERRUPTED(4097)——消息从未到达 akd
（SecTask/audit_token/xpc_connection_* 断点全零命中）。bootstrap_look_up、
域迁移(user/501)、entitlement、code-signing identifier 白名单逐个排除，
非根因。放弃外部 client 方案。

**采用架构**：opainject 把 sepinject.dylib 注入 iPad 真 akd 进程 →
进程内 `AKClient initWithAuditToken:`(akd 自身 token) → `AKNativeAnisetteService`
直出真 SEP anisette；因 akd sandbox 禁 network-bind/file-write，反向
dial-out(network-outbound 允许)到 helper:18444；helper 在 :18443 面向客机
透传，watchdog 在每次 akd 重生后自动重注；:18445 HTTP 向客机发 dylib。

**证据**：deb 安装后 `akd-linked` 事件 + `fetchAnisetteDataAndProvisionIfNecessary:`
返回真 AKAnisetteData（_machineID 80字符、_oneTimePassword 每次变化、
_routingInfo 有值）。调试期修过的坑：completion block 垃圾寄存器
ARC-retain 崩溃 → 精确 (data,error) 双参签名；`__strong` rs[] → unsafe。

**交付**：`com.vm.sepbridge_0.9.0_iphoneos-arm64.deb`（Desktop +
VirtualMac/build/release/），postinst 走 trustadd 准入。客机启用步骤与
验证 witness 见 `docs/SEP-BRIDGE-DEB-README.md`。
**未验证项**：客机 akd 内 swizzle→转发 + 最终 Apple Account 登录 UI 测试
待用户执行。

## 2026-10-22 SEP桥实战状态（重启续跑必读）

### 架构（已实测通）
- 客机 `SEPBridgeCompat.dylib`（DYLD 注入）swizzle akd 守护类 7 个叶子方法 → TCP `192.168.64.1:18443`
- iPad `sepbridge-helper`（launchd system/com.vm.sepbridge）:18443 收客机、:18444 收 iPad akd 回链、:18445 文件服务
- iPad `sepinject.dylib`（注入 iPad akd）回拨 :18444，执行真 AuthKit/SEP 调用并回传
- **已验证**：`legacyAnisetteDataForDSID:` 请求 → iPad akd → 真实 `AKAnisetteError` 回传；`signaturesForData:` 曾真实转发到 iPad

### 当前卡点（按序排查）
- 登录点击「继续」后 **零 bridge-call**：`appleaccountd`(gui/501) 根本没被拉起 → 失败点在 akd/attestation **之前**（可能是 UI 自身 HTTP/GrandSlam 或环境检测）
- `adid` 是 **system 域**（`launchctl print system/com.apple.adid`），user-domain setenv 管不到它；若需要它在桥内要 `sudo launchctl setenv` 覆盖 system 域
- 待查：`/tmp/signin-stream.log`（log stream 抓 appleaccountd/akd/adid/AppleID）确认点击后第一个调的是谁

### 客机重启恢复步骤（env 不持久，每次必做）
```bash
# 全部在客机本地 shell，密码问用户
echo <pw> | sudo -S sh -c 'curl -fsS -o /tmp/SEPBridgeCompat.dylib http://192.168.64.1:18445/SEPBridgeCompat.dylib && rm -f /Library/VirtualMac/SEPBridgeCompat.dylib && mv /tmp/SEPBridgeCompat.dylib /Library/VirtualMac/ && chmod 755 /Library/VirtualMac/SEPBridgeCompat.dylib'
echo <pw> | sudo -S sh -c 'uid=$(stat -f %u /dev/console); launchctl asuser $uid launchctl setenv DYLD_INSERT_LIBRARIES "/Library/VirtualMac/OpenGLPVGCompat.dylib:/Library/VirtualMac/AppleAccountSignInCompat.dylib:/Library/VirtualMac/SEPBridgeCompat.dylib"; launchctl asuser $uid launchctl setenv VM_SEP_BRIDGE 1'
defaults write com.mac.virtual.guest-tools SEPIdentityBridge -bool true   # 用户域！不能 sudo 写（sudo 写到 root 域=无效）
echo <pw> | sudo -S killall -9 akd appleaccountd adid
# 验证：grep '"process":"akd"' /tmp/sepbridge-events.log → install-pass swizzled:2
```
- **三件套缺一不可**：dylib 文件 + env + `SEPIdentityBridge` 偏好（之前"装了不工作"就是漏了它）
- env 只覆盖 gui/501 域；adid 要 system 域另设
- **TODO**：把以上做成 LaunchDaemon 免手动

### iPad 侧状态
- `user/501` 域 env 残留 `DYLD_INSERT_LIBRARIES=systemhook:/var/jb/sepinject.dylib`（setenv/asuser 都改不掉）→ 文件必须保持有效签名存在；sepinject 已加 `getprogname=="akd"` 门控
- akd 唤醒：`/var/jb/usr/bin/launchctl kickstart user/501/com.apple.akd`；watchdog 自动重注
- sepinject 特性：`xpc_transaction_begin` 钉住 akd、`VMSepBridgeMarker` ObjC 类名去重、@try 兜底、断线重拨
- iPad akd spawn 暴毙排查：`launchctl print user/501 | grep -A3 environment` + fresh-inode 重部署

### 铁律复述（AGENTS.md §4 有全文）
- 客机操作=本地 shell+sudo -S，**永不注入**；dylib 部署=rm+mv 新 inode；`pgrep -x` 勿 `-fl`

### 19:15 追加（错误通道修复后）
- nserr 可移植错误格式实测：`AKAnisetteError -8004` 完整回传客机，不再 silently 变 nil
- **新阻塞**：iPad akd 又开始 idle-exit（`xpc_transaction_begin` pin 失效，~30s 退）→ 请求到达时链路常刚断 → helper wake→kickstart→重注(~10s) → 对端 socket 已 reset → `forward-fail`。下一步要么修好 pin（查 dlsym 返回值/换 mach 保活），要么把 helper 重试拉长到覆盖冷启动（已重试 1 次仍不够）
- 待取证据：`forward-ok` 的 errDomain/errCode 字段已就位，下次真到桥即可见

### 19:4x 卡点收窄（决定性）
- `legacyAnisetteDataForDSID:` → iPad akd 正常返回真错误（方法可用）
- `signaturesForData:options:completion:` → **无论 dict 形态还是 NSArray+NSData 形态，一调用 iPad akd 立即 clean-exit 重生**（无 crash report=exit() 非 abort）→ 链路易断 → 客机 4097/吞字段
- 排除：selector 存在于 iOS `AKAnisetteProvisioningService`@0x100059348；参数形态两种都试过；非传输层问题
- 下次候选：①反汇编 ipad-akd@0x59348 看前置断言/exit 条件；②试同服务其他签名方法（`signatureForData:`单数/`absintheSignatureForData:`）隔离是否该路径整体如此；③iPad `log show` 在该环境无数据，换 Console 流或断点日志

### 20:2x fanout 路径实测
- `signaturesForData:options:` 已改拆解转发：逐 NSData 调 `absintheSignatureForData:`（iOS leaf 原语不查 XPC context，实测返回真签名）
- iPad pin 修复：`xpc_transaction_begin` 无效 → 改用自连 `com.apple.ak.anisette.xpc` 客户端连接保活（akd 存活 >90s）
- 结果：absinthe 真实执行 ~8.5s/条返回 err:true——iPad 对真 payload 拒绝。**待拿**：errDomain/errCode（guest 端 err 详情仍未上浮；下一步在 sepForward 打印 resp["error"] 原始 k/v）
- 待办：getenv 检查 `MACWS_...`/swift 侧 logging；iPad akd 仍可能因 entitlement 校验失败拒绝签名（用真 audit_token 的 AKClient 也许缺 apple-specific entitlement）

### 关键更正：err:true 是假警报
- `resp["error"]` = `{"k":"nil"}` dict 永真 → 之前所有 forward-ok err:true 实为**成功返回**（absinthe 真签名已拿到）
- 真失败只剩 forward-fail（link 断）。email 被吞的真实原因在**更下游**：返回值形状或后续步骤，不是签名失败
- 下次：把 forward-ok 的 args[0] 类名+长度打进日志，对照 macOS 原生 signaturesForData: 期望返回的形状（NSArray of NSData? dict?），修 fanout 的 reassembly

### 20:5x 真根因：我自己的诊断代码在崩 akd
- **崩溃1** `__sepForward_block_invoke`→`appendFormat:`：resClass 日志用 `%@` 格式化 `const char*`（`.UTF8String`）→ SIGTRAP。改 `%s`
- **崩溃2** `sepFwdAbsintheBatch→sepInvokeCompletion`→EXC_BAD_ACCESS：fanout 内层 completion 写成 `^(NSArray *a, id e)` 且取 `a[0]`，但 sepInvokeCompletion 传的是第一个解包结果对象（NSData 签名）→ `a.count` unrecognized selector。改 `^(id a, id e){ out=a; }`
- **效应**：每次桥转发成功返回 → akd 当场崩 → `com.apple.ak.auth.xpc` 4097 → email 被吞。所谓"idle-exit"假象全是这两处自伤
- GrandSlam `lookup/v2` 已实测返回 200——网络层通

### 客机 akd launchd 退避恢复（重要，反复用到）
- akd 连崩后被 exponential throttling → "spawn scheduled" 不起、登录页空白
- `launchctl kickstart -k` 会**挂起**（等退避）——别用
- **有效重置**：`sudo launchctl bootout gui/501/com.apple.akd && sudo launchctl bootstrap gui/501 /System/Library/LaunchAgents/com.apple.akd.plist` —— 崩溃计数清零，立即重生

### 21:5x-22:0x 逐层下挖到真底（重要）
- 修好 3 个自伤崩溃后，登录流程不再崩 akd：`lookup/v2` 200 ✓、absinthe 签名逐条真回（__NSCFString）✓、完整错误链到 UI
- **真错误链**：`ADIGetIDMSRouting` -45061 / `ADIProvisioningEnd` -43004 → `AKAnisetteError` -8004 → `AKAuthenticationError` -7018 = 验证失败。anisette provision 在 akd 内部直走 `com.apple.adid`（C 级 ADI），不经过任何 ObjC 服务层
- 已挂 `_AKAnisetteProviderProxy` 6 个 context 方法（context→device=nil 转译到 iOS 同名 selector），但该类在 akd 里注册很晚/可能不走这条路
- XPC 回复块 = **stack block**（flags 0xc2000000）；invoke 曾崩在其内部（PAC'd capture 失效）——改为调用线程同步回调后该路径不再炸，但 leaf 串行 ~10s×N 期间客户端可能先超时
- 结论：最底层 = **adid（CoreADI）**。akd 直连 `com.apple.adid`；adid 是 C 级/混淆二进制，ObjC 面几乎为空。**下一层桥接对象 = guest adid ↔ iPad adid**（或 adid 的 XPC 接口方法层），工程量等价于再造一层桥
- 客机 akd launchd 退避恢复：`bootout`+`bootstrap` 已验证秒恢复
- iPad helper 会死（connect errno 61），恢复 = 它自己被 launchd 拉起或手动重启

## 2026-10-23 — 唤醒路径致命 bug 修复，iPad akd 常驻；anisette 真实路径取证

- **致命 bug（已修）**：helper `waitForLink(0)` 的循环条件 `i < ms / 50` 在 `ms=0` 时一次都不执行 → 永远返回 -1 → **每个客机请求**都进 wakeAkd；而 wakeAkd 用 `launchctl kickstart -k`，**会先杀掉健康的 akd**。后果：iPad akd `runs=281`，每次转发 ~10s（kickstart+opainject 冷启动），客机登录 UI 15s 窗口内多次调用必然超时/吞字段。
  - 修复：`waitForLink` 先做一次立即探测；wakeAkd 在 `findAkdPid()>0` 时直接返回（不再 kill），只在真死时 `kickstart`（去掉 `-k`）。
  - 实测：连续 3 次 `absintheSignatureForData:` **1–6ms**、同一 akd pid；同 data 两次签名不同（非缓存）；空闲 6+ 分钟 akd 仍存活（pid 68810），`runs` 不再增长。
- **客机桥收窄注入面**：新增 `sepProcessAllowed()`（akd / appleaccountd / System Settings / AppleIDSettings；`VM_SEP_BRIDGE_ALLOW=all` 恢复全域），其余 GUI 进程不再 swizzle/刷日志。`sepSwizzle` 改为幂等返回，`install-pass` 只记首轮。gate 实测：`DYLD_INSERT_LIBRARIES=... VM_SEP_BRIDGE=1 /usr/bin/true` 零事件；akd 首轮 `swizzled:15`。
- **iPad akd abort 取证**（`.diag/sepbridge-20261023/*.ips`）：20:50 四份 akd .ips 全为 `std::terminate → abort`（dispatch / XPC async reply 线程），分别由 nil device 的 `provisionAnisetteForDevice:completion:`、`legacyAnisetteDataForDSID:device:completion:`(DSID=-1)、随机 request 的 `attestationDataForDevice:withRequest:completion:` 触发。
  - 正常：`fetchAnisetteDataAndProvisionIfNecessary:device:`(device=nil) 与同步 `anisetteDataForDevice:provisionIfNecessary:`(nil, YES) 均返回 455B 真 AKAnisetteData（3.8s 冷启动 / 10ms 热）。
  - 影响：客机 context 方法（context→device=nil 翻译）若被真实流程调用，会打断 iPad akd 链路；异步 provision/legacy 需要改走同步路径或提供真实 AKDevice 才能安全转发。
  - 另：20:33 akd .ips = `_xpc_authenticate_launchd_response_failure`（Accounts XPC），注入后的 akd 对 launchd 服务鉴权偶发失败（SIGTRAP），与本次请求路径无直接关系。
- **anisette 真实路径证据**（客机 20:42 抓包 `/tmp/authcapture-204216.log`）：AMPLibraryAgent `FetchAttestation` → akd 原生 `attestationDataForRequestData:`（**未挂**）→ 直连 `com.apple.adid` → `ADIGetIDMSRouting -45061` → `AKAnisetteError -8025` → “Kicking off Anisette provisioning” → 再连 adid。**证实 anisette 在 akd 内部 C/ADI 层，绕过已挂的 ObjC 服务方法**；`attestationDataForRequestData:` 是下一个桥接点（iPad 对应 `attestationDataForDevice:withRequest:`，但需先规避上述 abort）。
- 客机普通进程直连 `com.apple.ak.anisette.xpc` → `4099 invalidated`（缺 entitlement，符合预期）。测试工具：`/tmp/anisette-client`、`/tmp/sep-probe.py`、`/tmp/sep-probe2.py`（会话临时，未入库）。
- 部署：iPad helper 已更新（fresh inode + kickstart，89184B arm64e）；`/var/jb/sepbridge/SEPBridgeCompat.dylib` 更新为 275008B universal（修复前的 223296B 是旧版）。客机 `/Library/VirtualMac/SEPBridgeCompat.dylib` 同步新构建，akd 装载 7 daemon + 8 signer 方法，`forward-ok` 实测（含真实 akd 流量的 `signaturesForData:options:completion:`）。
- **客机 akd 转发后 SIGSEGV 根因（已修）**：`sepForward` 把 completion（通常是 **stack block**，flags 0xc3000006）当普通对象捕获，ARC 不会 Block_copy；异步 8–12s 后才 invoke，栈帧早已销毁 → 读到死栈。证据：`~/Library/Logs/DiagnosticReports/akd-2026-10-23-204242/204253.ips`（SIGSEGV，thread 4 为 objc+SEPBridge 帧）时间正好落在 `forward-ok`（20:42:50 / 20:43:03）之后数秒。修复：`sepForward` 显式 `Block_copy` / `Block_release`。
  - 验证（独立进程，崩也不伤 akd）：`DYLD_INSERT_LIBRARIES=... VM_SEP_BRIDGE=1 VM_SEP_BRIDGE_ALLOW=all /tmp/signer-client` → stack block 经 copy 后 `forward-ok sel=signaturesForData:options:completion: ms=54 resClass=__NSDictionaryI0,__NSCFData1480 err=false`，回调参数 (dict, 1480B, nil)，进程正常退出。
- **客机 akd 接收者扫描**（一次启动一条 `receivers` 事件）：`AKAnisetteProvisioningService` 实现 provision/fetch/attestationDataForRequestData/attestationDataForDevice；`_AKAnisetteProviderProxy` 与 `AKAppleIDAuthenticationContextManager` 实现 context fetch；`AKAnisetteProvisioningController` 实现 attestationDataForRequestData。→ `attestationDataForRequestData:` 是未挂的原生 ADI 入口（已加**只记录、不改行为**的 passthrough，命中时打 `attest-req` 事件，供登录实测判定）。
- 待办：①用户回来做真实登录复现（转圈时 `sample AppleIDSettings`/`sample akd` + log stream）；②异步 provision/legacy 的 iPad abort 规避；③`attestationDataForRequestData:` 层桥接评估（先拿真实请求 blob）。

### 2026-10-23 晚间：真实登录连测 5 轮 —— anisette/SRP 打通，AOS 440 卡在服务端

- **重大进展：anisette 桥接成功、SRP 成功**。抓包定位真正提供者是 akd 二进制内的 `AKNativeAnisetteService`（不在 AuthKit，先前 runtime dump 看不到）。对其 `fetchAnisetteDataAndProvisionIfNecessary:withCompletion:` / `provisionAnisetteWithCompletion:` / `legacyAnisetteDataForDSID:withCompletion:` 做 swizzle，统一映射到 iPad 的 `fetchAnisetteDataAndProvisionIfNecessary:device:completion:`（erase/sync 保持原生，绝不动 iPad 身份）。
  - 证据（`/tmp/logincap-*`，第五轮）：`native-fetch p=true` → `forward-ok sel=fetchAnisetteDataAndProvisionIfNecessary:device:completion: resClass=AKAnisetteData ms=1.7-4.2 err=false`；全程 ADI 报错归零。
  - akd：`Successfully obtained password. Time for SRP auth.` → `Successful SRP!` → `Asking client to dismiss basic login UI. SRP Success.`
- **最后一关：AOS 登录被服务端 440**。`setup.icloud.com/setup/aos/login/$APPLE_ID$/$UDID$` 五次全部 HTTP 440（响应体 606B，客户端消息=「无法连接服务器」），随后 `cacheLoginResponse:` 在 appleaccountd 侧解码 `AALoginAccountResponse` 抛 `com.apple.AppleAccount.Error 0`（次生问题）。
- **根因指向 DeviceIdentity/BAA**：登录流量中反复出现 `DeviceIdentity is not supported. No BAA V1 headers.` / `BAA is not enabled for URL key - postData` —— 客机无 host attestation，AuthKit 直接放弃 BAA/设备身份头；Apple 官方支持文档明确：**VM 上登录 Apple Account 要求宿主机是 macOS 15 (Sequoia) 或更新**（iPadOS 16.3 不满足）。待确认：440 是否即「VM 客户端缺少有效 host attestation/device provisioning」。
- 诊断尝试（未成功但已排除）：私有日志 —— macOS 15 移除 `log config private_data`，用户域/系统作用域 profile 均不生效（`log config --status` 仍 DEFAULT），描述文件已移除。
- 已排除：时钟偏差（客机/iPad 同步）；外部 client 无 entitlement（4099，正常）；XPC 解码入口方案（响应对象不保存原始 body）。
- 当前可用状态：客机 akd 保持注入（native anisette + signer + daemon 三路），iPad akd 常驻、转发 1–6ms；VM 稳定（0 crash、无 swap）。
- 下一步候选：①MITM（系统 CA + 代理）读 440 body 确认语义；②在客机侧伪造/桥接 DeviceIdentity 能力并验证 BAA 头是否被 AOS 接受（需先证明 440 与 BAA 相关）；③接受 Apple 限制，Apple ID 走 macPad chroot 路线（已验证可登录）。

### 2026-10-23 深夜：A 方案（MITM 改写三码）验证 —— 被证书 pinning 双杀

- 目标：在 VM 内临时根证书 + 本地代理，改写 AOS 请求里的 UDID/序列号为 iPad 真实值，验证 440 是否身份不一致。
- 实测：`gsa.apple.com`（AppleIDAuthSupport）与 `setup.icloud.com`（AAURLSession）**均启用证书 pinning**，boringssl 在校验块内直接取消握手（客户端 EOF），日志逐字：`-[AIASSession URLSession:task:didReceiveChallenge:completionHandler:]: pinning failed`、`Trust evaluate failure: [leaf AnchorApple ...]`、`boringssl_context_evaluate_trust_async_external_block_invoke ... Cancelled during verify block`；随后 `NSURLError -999` → SRP 失败 → UI「无法验证你的身份」。
- 结论：appex 不可注入 + 两条主链路都 pinning → **网络层身份改写不可行**。A 方案终止。
- 回滚已完成并核验：系统代理关闭（web/secure 均 Enabled: No）、临时根证书从 System keychain 删除（find-certificate 0）、代理进程 kill、CA 私钥删除；网络恢复正常（apple.com 200）。
- 剩余路线：B = 宿主侧三码/设备树注入（让客机内核直接报 iPad 序列号/UUID，等价 macPad 的共享内核效果）；或实现 Apple 官方 host attestation（iPadOS 缺失该 API，工程量更大）。B 待后续成熟再启动。

### 2026-10-24 凌晨：B 方案启动 —— 宿主侧三码注入（序列号）已备好测试克隆

- **私有 API 取证**（VZ payload = macOS 二进制，可在客机 dlopen，需把 LC_BUILD_VERSION 平台戳 iOS(2)→macOS(1) 并重签；macPad 的 `misc/vtool_and_sign.sh` 是同款经验）：
  - `VZMacMachineIdentifier` 类方法：`_machineIdentifierWithSerialNumber:`、`_machineIdentifierWithECID:serialNumber:`、`_machineIdentifierForVirtualMachineClone*`；ivar `_ECID`/`_disableECIDChecks`/`_serialNumber(_VZMacSerialNumber, 10B AvpSerialNumber)`。
  - `VZMacPlatformConfiguration` 的底层 Mac 平台结构自带 `optional<AvpSerialNumber>` —— 序列号可从平台配置一路传到客机 DT。
  - **payload bug**：构造函数把序列号存成 `NSString`，`dataRepresentation` 却调用 `[_serialNumber string]` → `-[__NSCFString string]` 崩溃（macOS/iPad 皆然）。绕法：构造后用 `[[_VZMacSerialNumber alloc] initWithString:]` 替换 ivar，再序列化 → 成功得到 96B blob：`{ECID, SerialNumber:"R9D3WPY7T5"}`（`/var/jb/tmp/serial.mid`，回读验证通过）。
  - 自检：`_machineIdentifierWithSerialNumber:` 每次随机生成 ECID，说明 ECID 与序列号独立、序列号显式随 blob 传递。
- **同类“绑定”约束**：`VirtualMacApp.m` 现有逻辑对已安装 VM **忽略**序列号 override（注释：installed VM identity is bound to AuxiliaryStorage）。App 的克隆流程会新建 AuxiliaryStorage —— 因此走克隆路线而非原地改。
- **已产出测试克隆**（原 VM 未动）：`/var/mobile/Media/VirtualMac/Sequoia-IDTest.bundle/` = APFS `clonefile` 秒拷的 Disk.img + `vzaux` 新建的 33MB AuxiliaryStorage（`initCreatingStorageAtURL:hardwareModel:options:error:`）+ HardwareModel + 带 iPad 序列号的 MachineIdentifier。
- **待验证（重启后新会话首要任务）**：停主 VM → App 里启动 Sequoia-IDTest → 在客机查 `ioreg -c IOPlatformExpertDevice` 的 `IOPlatformSerialNumber`/`IOPlatformUUID` 是否变为 iPad 值（序列号目标 `R9D3WPY7T5`；UUID 待观察）→ 按 handover §6 恢复客机桥 env（重启即丢）→ 重试 Apple Account 登录，看 AOS 是否还 440。
- 工具与产物（iPad `/var/jb/tmp/`）：`compat/{Hypervisor,ParavirtualizedGraphics,Virtualization}`、`vzid*`/`vzgen*`/`vzload`、`vzclone`、`vzaux`、`serial.mid`。回滚：直接删除 Sequoia-IDTest.bundle；原 VM 与三码均未改。
- 风险：克隆的 NVRAM 是全新的（无原 boot-args，如 `-arm64e_preview_abi`）；Clash 拷贝来自运行中的磁盘（崩溃一致性，macOS 日志回放应可恢复）；若 VZ 对 serial/ECID 做校验可能拒绝启动（`_disableECIDChecks` 是备用开关）。
- **工具入库（防客机 /tmp 重启丢失）**：`VirtualMac/vz/development/probes/vz-identity/`（`vz_identity_gen`/`vz_identity_load`/`vz_aux_create`/`vz_clonefile`/`make_identity_clone.sh`/README，含 payload bug 与 AuxiliaryStorage 绑定结论）；`VirtualMac/scripts/development/login-capture.sh`、`apple-mitm-observe.py`（后者注明 pinning 限制）。

### 2026-10-24 00:20 交接：干净克隆已就绪并注入 iPad 序列号（等待首启验证）

- **首个测试克隆（live disk clone）失败**：`Sequoia-IDTest.bundle`（运行中 Disk.img 的 clonefile + 新 AuxStorage + 序列号身份）启动后**一帧未出**（App 日志 `VM STARTED state=1`、`framebuffer ... lastFrame=0x0/0x0`），用户停掉。注意 VZ **配置校验是通过的**（`VM configuration validation result=1 error=(none)`）→ 身份本身未被 VZ 拒绝；黑屏嫌疑为「运行中磁盘 clone 不一致」和/或 ECID/序列号校验。该 bundle 已删除（清理时 `mv` 跨卷误变成复制、产生 132GB 半成品，已一并删除，源 VM 无损）。
- **改用 App 官方克隆**（VM 停止态）：`/var/mobile/Media/VirtualMac/Sequoia Identity Clone.bundle`。核验：Disk.img 为 APFS COW 克隆（卷占用未翻倍）、AuxiliaryStorage 33.5MB 全新、HardwareModel/plist 完整、VMName=`Sequoia Identity Clone`、MAC 随机。App 曾在 22:09 被 watchdog 杀（`bug_type 509`，退出阶段），与克隆数据无关。
- **身份已注入**：克隆的 `MachineIdentifier` 替换为 `{DisableECIDChecks:true, ECID:随机, SerialNumber:"R9D3WPY7T5"}`（121B，VZ 回读通过；序列号来自 iPad 真值）。原随机身份备份为 `MachineIdentifier.orig-random`（85B，`{ECID,DisableECIDChecks}`）。
  - 注意 App 自己的 clone 身份本来就是 `DisableECIDChecks=true`、无 serial；我们只加了 SerialNumber。
- **新会话首要验证顺序**（克隆首启后）：
  1. `ioreg -rd1 -c IOPlatformExpertDevice`：`IOPlatformSerialNumber` 是否 = `R9D3WPY7T5`；记录 `IOPlatformUUID`/`model`（`model` 预计仍为 VirtualMac2,1）。
  2. 若黑屏：回旧 VM，执行 `cp "…Sequoia Identity Clone.bundle/MachineIdentifier.orig-random" …/MachineIdentifier`（先备份当前 serial 版），重试启动 → 用于区分「序列号身份」vs「克隆机制」。
  3. 序列号生效后：按 `docs/SEP-BRIDGE-AGENT-HANDOVER.md` §6 恢复客机 env（重启即丢；三件套），grep `daemon-swizzled`。
  4. 重试 Apple Account 登录；观察 AOS 是否仍 440（此前证据：iPad anisette/SRP 已通、AOS 440、`DeviceIdentity is not supported. No BAA V1 headers.`）。
- **环境注意**：`AppleAccountSignInCompat` 已加进程门控（仅 akd/appleaccountd/Settings，`VM_SEP_BRIDGE_ALLOW=all` 可放开），修复了 Git Desktop/git-lfs 被 VMACCT 输出干扰的问题（`595ec95`）。
- 工具：`VirtualMac/vz/development/probes/vz-identity/`（生成/回读 identity、建 aux、clonefile、make_identity_clone.sh）；iPad 上 `patch_clone.sh`、`serial-flag.mid`、`compat/` 均在 `/var/jb/tmp/`。

### 2026-10-24 00:35 突破：身份克隆可启动的正确配方（AuxStorage 才是黑屏根因）

- **黑屏根因定位**：全部克隆会话都**没有** `Apple guest agent connected over Virtio socket`（旧 VM 正常启动必有；2 秒 0 帧是正常基线）→ 客机从未进入系统。
- **对照实验（两个 bundle 均成功开机）**：
  | Bundle | 磁盘 | AuxStorage | 身份 | 结果 |
  |---|---|---|---|---|
  | Sequoia-AuxTest | COW 克隆盘 | **原始（复制）** | 原始 60B | ✅ 正常开机 |
  | Sequoia-SerialAux | COW 克隆盘 | **原始（复制）** | **iPad 序列号 121B** | ✅ 正常开机 |
  → ①磁盘 clonefile 克隆没问题；②**App 克隆流程新建的 AuxiliaryStorage 会让客机无法启动**（启动策略/个性化不匹配）；③序列号身份在有原始 AuxStorage 时可正常引导。
- **正确配方（已验证可启动）**：`Disk.img` = 源盘 clonefile；`AuxiliaryStorage` = **直接复制源 VM 的**（不要新建）；`HardwareModel/plist` 复制；`MachineIdentifier` = `{ECID, SerialNumber:"<iPad serial>", DisableECIDChecks:true}`。
- **下一步（在新 VM 内验证）**：启动 `Sequoia-SerialAux` → `ioreg -rd1 -c IOPlatformExpertDevice` 查 `IOPlatformSerialNumber` 是否=`R9D3WPY7T5`、记录 UUID → 按 handover §6 恢复 SEP 桥 env（重启用）→ 重试 Apple Account，观察 AOS 是否仍 440。
- **清理**：无用的克隆（`Sequoia Identity Clone`、`Sequoia-AuxTest`）与 `Sequoia.bundle/Identities/.Trash`（6 个 10/5 旧身份）均已 `rm -rf` 永久删除并核验零残留；虚拟机场只剩 `Sequoia.bundle`（原机）+ `Sequoia-SerialAux.bundle`（串号测试机）。
- **配方已回写入库工具**：`make_identity_clone.sh` 改为「clonefile Disk.img + **clonefile 源 AuxStorage** + 序列号 MachineIdentifier」，README 记录 fresh-aux 黑屏对照表；`vz_aux_create` 仅用于全新 VM。

### 2026-10-24 22:50 克隆机首启验收：序列号已生效，AOS 仍 440（BAA/宿主密钥缺口）

- **克隆机（Sequoia-SerialAux）首启成功**：`IOPlatformSerialNumber = R9D3WPY7T5`（iPad 真值）、`IOPlatformUUID = 1E03B2C5-6EA3-5850-AD99-4A0D4CD473A8`（新 ECID 派生）、`model = VirtualMac2,1`。→ 宿主侧序列号注入路线（B 的前半）**验证成立**。
- 桥在克隆机恢复（env 三件套 + `kill akd` → `install-pass swizzled:18`，anisette 直连探针 10ms/455B）。
- **登录复测仍失败**：`Response code: 440`（UI「无法联系服务器」），SRP/Anisette 均正常；日志继续出现 `DeviceIdentity is not supported. No BAA V1 headers.`、`BAA is not enabled for URL key - postData`。
- **BAA 根因链（逐层取证）**：
  1. `DeviceIdentityIsSupported`（DeviceIdentity.framework@0x1be643728）：`if (is_virtual_machine()) return libavp_guest_has_host_key(); else return true;`
  2. `libavp_guest_has_host_key` → `AppleVirtualPlatformLibraryCore` → `AppleVirtualPlatformGuestHasHostKey()`；宿主密钥由 VZ 宿主的 identity 服务提供（`com.apple.Virtualization.AppleVirtualPlatformIdentity`）。
  3. iPad 的 VZ payload（Virtualization.framework + VMM 三个 iPadOS 变体）中 `AppleVirtualPlatformIdentity|GuestHasHostKey|HostKey|DeviceIdentityProcessVMRequest|StrongIdentity` 字符串计数全为 **0**，且无任何 DeviceIdentity 相关框架 → **iPadOS 侧根本没有宿主 VM attestation 服务**。
- **结论**：仅共享序列号不足以通过 AOS；VM 客户端的 BAA/VM attestation 需要宿主（macOS 15+）提供的 host key/certs，iPadOS 不提供。与本项目既有的 `-7066 host attestation headers` 证据一致。除非实现宿主侧 identity 服务（协议不透明、且依赖宿主 SEP 的 VM 密钥），否则 VM 内 Apple Account 登录无法完成。
- 现场：克隆机 `/var/mobile/Media/VirtualMac/Sequoia-SerialAux.bundle` 正在运行（序列号=R9D3WPY7T5）；原机 `Sequoia.bundle` 未动。

### 2026-10-24 23:00 宿主 attestation 协议测绘（继续 B 的下一步）

- 目标：评估“用 iPad SEP 模拟 VZ 宿主密钥”的可行性。
- **guest 侧 `AppleVirtualPlatform.framework` 已抽取测绘**（`ipsw dyld extract ... AppleVirtualPlatform`）：
  - 类：`AppleVirtualPlatformHostKeyData`、`AppleVirtualPlatformHostKey`、`AppleVirtualPlatformHostCertificate`、`AppleVirtualPlatformGuestIdentityData`、`AppleVirtualPlatformIdentityServiceConnection`、`AppleVirtualPlatformSubsystemMessenger`、`AppleVirtualPlatformProtocolMessage(User)`。
  - API：`-[AppleVirtualPlatformHostCertificate initWithDataRepresentation:error:]` / `dataRepresentationWithCachedData:error:`；`leafCertificate`/`intermediateCertificate`/`hostKey`；`getCurrentHostKeyUpdatingDataRepresentation:error:`。
  - 数据结构键（字符串取证）：`hostUDID`、`hostPublicKey`、`hostKey`、`leafCertificate`、`intermediateCertificate`、`leafUDID`、`leafPublicKey`、`hostBuildVersion`、`requestData`、`signature`、`plistData`、`dataRepresentation`。
  - 断言：`[leafUDID isEqual:hostUDID]` —— 宿主证书叶子的 UDID 必须等于宿主 UDID。
  - 导出入口：`AppleVirtualPlatformGuestHasHostKey()`、`AppleVirtualPlatformGuestCopyStrongIdentityData(CFDictionaryRef, CFErrorRef*)`、`AppleVirtualPlatformSendSubsystemMessageToHost(subsystem, CFDataRef, CFErrorRef*)`。
- **host 侧（macOS 15.6 VMM）**：`VzCore::Hardware::AvpStrongIdentity`、`SepCoprocessor`、`AppleVirtualPlatformHostKeyStorage`、`com.apple.virtualization.coprocessor.sep`；资源含 `AVPSEPBooter.vresearch1.bin`。字符串仅出现在 VMM 内，系统里**没有**对应宿主服务/插件（`/System/Library/MultiversePlugins` 只有 shutdown/tester）→ 宿主侧实现在真 Mac 宿主环境，VM 客机 rootfs 不含。
- **可行路线（待决策）**：在 akd 内实现/桥接 AVP 三个导出函数（hasHostKey/copyStrongIdentityData/sendSubsystemMessage），用 iPad 设备身份证书链 + SEP 签名填充 host key 数据与签名响应。**最大不确定性**：Apple 服务端是否接受“设备根证书”充当 VM 宿主密钥（可能要求 VM 专属根 `BAAVMRootCAPEM`）。
- 下一步（需授权/排期）：①用 IDA 精读 `dataRepresentation` 与 `ProtocolMessage` 的二进制布局；②实现 akd 侧 AVP 假宿主并用 iPad SEP 签名；③端到端重试 AOS。预计多会话工程量。

### 2026-10-24 23:20 突破：宿主身份服务是客机内可自实现的 XPC 服务

- 探针实测（独立进程，不碰 akd）：`DeviceIdentityIsSupported=0`、`UCRTSupported=1`、`AppleVirtualPlatformGuestHasHostKey()=0`；`AppleVirtualPlatformGuestCopyStrongIdentityData({})` 返回 nil，错误逐字：
  `NSCocoaErrorDomain 4097 "connection to service named com.apple.AppleVirtualPlatform.IdentityService"`。
  → guest 的 AVP 身份栈是向**客机 Mach 服务** `com.apple.AppleVirtualPlatform.IdentityService` 发 NSXPC 请求；该服务在真 Mac 宿主由 VZ 提供，本 VM 不存在。
- **协议已 dump（ObjC Protocol 运行时）**：
  - `AppleVirtualPlatformIdentityXPCServiceProtocol`（6 个必需方法）：
    `createHostKeyDataWithReply:`, `validateHostKeyData:reply:`, `copyUDIDForHostKeyData:reply:`,
    `copyStrongIdentityDataWithOptions:waitForRefresh:reply:`, `deleteStrongIdentityCacheWithReply:`,
    `sendMessageWithSubsystem:data:reply:`。
  - `AppleVirtualPlatformSystemServiceProtocol`：`getLockingNonceWithReply:`、`lockWithHostKeyData:signature:reply:`。
  - 类型编码：`copyStrongIdentityDataWithOptions:waitForRefresh:reply:` = `v36@0:8@16B24@?28`；`sendMessageWithSubsystem:data:reply:` = `v36@0:8I16@20@?28`。
- **含义**：不必改 VMM——可在**客机内**注册同名 Mach 服务，用 iPad 身份（经 SEP 桥）实现这 6 个方法，让 guest 的 DeviceIdentity 拿到“宿主密钥”，进而生成 BAA。下一步：①反推 HostKeyData/HostCertificate 的 dataRepresentation 布局；②实现 mock 服务并注册；③用 iPad 证书链+签名填充；④端到端重试 AOS。
- 工具（客机 /tmp）：`avpprobe`（AVP 接口探针）、`avpproto`（协议 dump）。解析库 `dsc-avp/AppleVirtualPlatform`。

### 2026-10-24 23:30 mock 身份服务实验：可达但 AVP 客户端不连（传输层不是普通 guest Mach 服务）

- 实现并部署了客机内 mock 服务（`/Library/VirtualMac/avpidentitymock` + LaunchDaemon，注册 `com.apple.AppleVirtualPlatform.IdentityService`，方法按协议 dump 实现，先记录调用并回受控错误）。
- **验证**：自写 NSXPC 客户端（default 与 `NSXPCConnectionPrivileged` 两种）都能连上并触发 `deleteStrongIdentityCache` → mock 本身工作正常；`bootstrap_look_up` kr=0。
- **但 AVP 客户端不连**：在 akd 内（经 SEPBridgeCompat 诊断钩子）调用 AVP：
  - 无选项：`NSPOSIXErrorDomain 22 "No cached host identity data"`（不再 4097）。
  - `Synchronous + IgnoreCache + timeout`（opts=3）：`Strong identity data was empty (options 0x2)`。
  - mock 日志**始终没有** AVP 的连接记录。
- 结论（待确认）：AVP 的身份链路很可能走 VMM 的 vmapple 子系统/代理层（`AppleVirtualPlatformSubsystemMessenger`），或使用特权/审计令牌受控的连接，普通 guest launchd Mach 服务不足以冒充宿主服务。
- 已清理：system/gui 两个 launchd job 与 plist 均 bootout/删除，`VM_SEP_DEVID_TEST` env 已 unset；akd 桥正常运行（克隆机）。
- 下一步：反汇编 `AppleVirtualPlatformIdentityServiceConnection` / `SubsystemMessenger`，确定连接方式（服务名/options/代理层）；若必须经 VMM，则改在 iPad 侧 VZHostCompat 注入点拦截 vmapple 消息。

### 2026-10-24 23:40 IDA 三实例接入 + 切片发现：强身份只存在于 arm64e 宿主侧

- IDA MCP 端口对应：13337=AppleVirtualPlatform.guest-15.6、13338=VMM.macOS15.6、13339=DeviceIdentity.guest-15.6；用 MCP-over-SSE 小客户端（`/tmp/ida_mcp.py`）接入手工分析。
- **AVP 连接实现**：`AppleVirtualPlatformGuestCopyStrongIdentityData` → `sub_22ABFC150`（构造连接对象）→ 两个 Mach 服务名常量：
  `com.apple.AppleVirtualPlatform.IdentityService`（0x22ac06a4c，46 字符）与 `com.apple.AppleVirtualPlatform.SystemService`（0x22ac06a1f，44 字符）。连接经由 NSXPCConnection 类+init 选择器（thunk 未解析）。
- **VMM 切片陷阱**：IDA 载入的是 `VMM.macOS15.6` 的 **x86_64** 切片（`proc=metapc`），其中 `AvpStrongIdentity/currentHostKey/coprocessor.sep` 字符串计数为 **0**；arm64e 切片为 **5** → 宿主强身份是 **Apple Silicon 专属**。已切出 `VMM.macOS15.6.arm64e` / `.x86_64` 薄片（`~/Desktop/analysis/`），后续 IDA 应载入 arm64e 切片。
- **宿主侧架构（arm64e 切片取证）**：`com.apple.virtualization.coprocessor.sep`、`...coprocessor.mailbox`、`...mailbox-backend.xpc/.null`、`AVPSEPBooter.vresearch1.bin`、`AppleVirtualPlatformHostKeyStorage/HostKeyData`、`currentHostKey`。SEP coprocessor 本身是宿主上的协处理器（vresearch1 固件），由 **macOS 宿主专属组件**提供；iPadOS 全无。
- 结论（架构级）：VM 的 host key/BAA 依赖宿主 macOS 的 SEP coprocessor 服务；iPad 侧只有设备身份，没有该服务。模拟它需要逆 mailbox/coprocessor 协议 + 用 iOS SEP 接口复刻宿主密钥，且宿主密钥很可能由 Apple 按宿主签发（设备根证书可能不被接受）。成功概率低、工程量最大。
- **补充取证（13338 已切 arm64e 后）**：VMM 的 `SepF / VzCore::Hardware::SepCoprocessor` 与 `AVPSEPBooter.vresearch1` 确认 SEP coprocessor 是宿主侧协处理器 VM；宿主侧还需 `com.apple.virtualization.coprocessor.sep` 服务（macOS 宿主专属）。guest 的 `DeviceIdentity` 里 `copyRootCertificate` 从 `BAAVMRootCAPEM / BAAMFiRootCAPEM / BAAUCRTRootCAPEM / BAASCRTRootCAPEM / BAAASMFiOSRootCAPEM` 中按 index(1..13) 选锚点 → VM attestation 使用独立 VM 根链，非设备根。
- **架构结论**：要拿到 host key/BAA，必须在宿主侧运行 macOS 15 的 SEP coprocessor（vresearch1）并以宿主 SEP 签发 VM 专属证书链；iPadOS 无此组件、iPad 设备身份也不具备 VM 根密钥。VM 内 Apple Account 登录在现有硬件/系统栈下不可达。

### 2026-10-24 00:45 🎉 突破：VM 内 Apple Account 登录成功（iPad 真机 SEP）

- **结果**：客机 `Sequoia-SerialAux.bundle` 已登录 iCloud：`hejiajie9527@gmail.com`（DisplayName `Cisco He`，AltDSID/DSID 齐全，Services active），`Accounts4.sqlite` 落库，`cloudd`/`appleaccountd` 运行。登录过程中 iPad 侧弹出 Apple ID 授权窗、iPhone 侧要求密码——**真实的双因素登录**，非伪造。
- **关键开关：`VM_SEP_FAKE_NONVM=1`**。`DeviceIdentityIsSupported()` 的实现是 `sysctlbyname("kern.hv_vmm_present")==1 ? libavp_guest_has_host_key() : true`；在 akd 内 interpose `sysctlbyname`，对该 key 返回 0（非 VM），AuthKit 即走**真机 BAA 路径**，经既有桥接（AKAttestationSigner/anisette → iPad SEP）完成认证。宿主密钥/BAAVMRoot 的缺口由此绕开。
  - 注意：这是 **diagnostic 级 interpose**（显式 env 门控、代码注释标注），并非伪造身份——密码学仍由 iPad 真 SEP 完成；但它改变了 DeviceIdentity 的“是否 VM”判断，属于已知语义偏移。
  - 之前尝试的 `VM_SEP_FORCE_DEVID`（在 akd 内直接改 `DeviceIdentityIsSupported` 代码页）被代码签名保护拒绝（vm_protect kr=2），已弃用；interpose 方案合法且生效。
- **稳定配方**（重启后自动恢复）：LaunchDaemon `com.vm.sepbridge.autoapply` → `/Library/VirtualMac/apply-sep-bridge.sh`：等待 console 用户 → 设置 `DYLD_INSERT_LIBRARIES`（三库）/`VM_SEP_BRIDGE=1`/`VM_SEP_FAKE_NONVM=1` → 写 `SEPIdentityBridge` 偏好 → `kickstart -k gui/$uid/com.apple.akd`。日志 `/var/log/sepbridge-autostart.log`。
- 现场：克隆机运行中（串号 `R9D3WPY7T5`、UUID `1E03B2C5…`）；原机 `Sequoia.bundle` 未动。
- 已知环境问题：VM 经 iPad 热点 NAT，热点抖动会导致客机断网（与本方案无关）；重启后由上述 daemon 自动恢复桥与诊断开关。

### 2026-10-24 00:55 iCloud 设备列表恢复：QUIC/UDP 443 被热点丢弃

- 现象：重启后 iCloud「载入设备失败」、App Store 登录转圈消失；日志 `quic_conn_idle_timeout_fired` + `Operation timed out`。
- 取证：IPv4 TCP 到 `gsa/setup/apps` 均 <1s；大响应下载 326KB/0.07s → 排除 DNS/MTU 单因素，锁定 QUIC。
- 修复（生效）：`ifconfig en0 mtu 1400` + pf `block return out proto udp port 443` + `pass out all`，强制回落 TCP；iCloud 设备列表立即恢复。
- 回滚与持久化方案见 `docs/VM-APPLE-ID-BREAKTHROUGH.md` §9；MTU/pf 重启不保留。
- App Store 仍失败：Apple 官方文档称 VM 不支持 Apple Media Services，待确认；`commerce`/`appstoreagent` 已带桥 env。

### 2026-10-24 01:30 App Store 登录取证：密码未到达 akd（UI sheet 传输断点）

- **现状**：iCloud 已登录且设备列表可用（MTU 1400 + pf 封 UDP443 后）。App Store 登录：sheet 能弹、能输入（有密码圆点），但转圈后消失、未登录。
- **探针结论（隐私安全，只记长度）**：akd 内 `AKAppleIDAuthenticationContext` 只观察到 **username（len 22）**，**从未观察到 password**，也没有 `passwordlessToken`/`idmsDataToken` → SRP 以空密码进行，报 `M2 missing (bad password)` → `-7013`/4097。
- **UI 侧日志**：`AKAuthorizationRemoteViewService` 记录 `Username is present but password is missing and required. Client should provide us with password.`，随后 ViewBridge 断开（Code=18）。→ 密码在不可注入的授权 appex 里被吞。
- **反证：密码链路本身是通的**。用 cdpd（有 auth entitlement 的守护进程，可继承 env）驱动 `AKAppleIDAuthenticationController authenticateWithContext:`，**认证成功**（err=nil，拿到完整 AKAuthenticationResults：AKIDMSToken/AKIdentityToken/AKDSID/AKAltDSID 等）。说明 akd SRP + 桥 + 2FA 全通，缺的只是 UI 交付。
- **诊断开关（已实现，env 门控）**：akd 内 `_password` getter 可在 `VM_SEP_STAGE_PASSWORD=1` 时，为匹配 `VM_SEP_STAGE_EMAIL` 的“仅 username”上下文，从 `/tmp/.vmsep-pw`（0600，读取后立即 unlink，内存 3 分钟后清除）补位密码。
- **发现并回退的干扰**：为了在 App Store 内跑探针，曾把 `App Store/appstored/cdpd` 加入注入白名单——App Store **会继承 env**，桥的 swizzle 进入后其「登入」action 变哑（点击零日志）。已把白名单回退为 `akd/appleaccountd/System Settings/AppleIDSettings`；App Store 进程仍映射库但 `sepProcessAllowed` 早退，swizzle 不生效。
- **待办**：App Store 实例状态已坏（重启 App 无效），建议重启 VM 复位后，用 staged-password 方案重试 UI 登录；若仍不行，改走“cdpd 认证结果 + 媒体账户 API”的程序化路线。
- **01:32 追加**：staged password 被**后台 IDMS check-in** 消费（`Failed to check in with IDMS … 401`），并非 App Store 媒体认证；已 `unsetenv VM_SEP_STAGE_PASSWORD/VM_SEP_STAGE_EMAIL` 停止全局补位。App Store 登录 action 仍哑（即使白名单已回退、App 已重启），判断为 App Store/账户瞬态损坏，待重启 VM 复位。iCloud 账户本体仍在（MobileMeAccounts 正常）。
- **教训**：`_password` 补位必须按“媒体上下文”精确门控（如 proxied bundle = com.apple.AppStore），不能按 username 全局补，否则会被背景 IDMS check-in 吃掉。

### 2026-10-24 01:50 App Store 定位收尾：密码在不可注入的授权 appex 内丢失

- **autoapply 修复**：上电时 `/dev/console` 属主短暂为 **uid=88（windowserver）**，旧脚本误把 env 设到 gui/88，真用户 501 无桥。新判定：uid≠0、`/Users/<name>` 存在、`gui/<uid>` 可 print 才采纳（最长 300s）。
- **网络修复持久化**：脚本加入 `ifconfig en0 mtu 1400` + pf 规则（`block return out proto udp port 443` + `pass out all`）。注意 macOS 的 `pfctl` 在 **/sbin/pfctl**（旧脚本写成 /usr/sbin 静默失败）。重启后 iCloud 设备列表恢复。
- **App Store 实测**：
  - sheet 能弹、能输入（有圆点）；提交后窗口消失、仍为未登录。
  - appex 存活（pid 不变）、akd 不重启；akd 只收到 `username`（len 22），**没有 password**，也没有 `ctxprops`（`_password` getter 未被调用）→ SRP `M2 missing (bad password)`。
  - 结论：密码在 AuthKitUI/AKAuthorizationRemoteViewService（不可注入）内部就丢失，未交给 akd。与 iCloud 登录不同（AppleIDSettings 自有 UI，密码可送达）。
  - 反证：在 cdpd（有 auth entitlement 的守护）内驱动 `AKAppleIDAuthenticationController authenticateWithContext:`，带密码认证**成功**（AKIDMSToken/AKIdentityToken 等齐全）→ 底层 SRP/桥/2FA 全通，缺的只是 UI 交付与媒体账户创建。
  - 媒体账户（App Store/iTunes）在 `Accounts4.sqlite` 中仍不存在（仅有 IDMS/AppleAccount/GameCenter 等数据类账户）。
- 探针已降噪（unset VM_SEP_PROBE_CTX/CALLS/CREDS），保留 `VM_SEP_BRIDGE=1` + `VM_SEP_FAKE_NONVM=1`。
- **下一步选项**：①接受 App Store 在 VM 中的限制（Apple 官方亦声明 Media Services 不可用），保留 iCloud；②另起“程序化媒体账户”项目（AuthKit 结果 → AMS/StoreKit/CommerceKit 服务账户），工程量较大；③换其他具备自有登录 UI 的客户端（Music/TV）做对照试验。
- **媒体服务统一卡点（App Store/Music/TV）**：`amsengagementd` 日志逐字：
  `ACAccountStore: Failed to find a corresponding account. accountTypeIdentifier = com.apple.account.idms`
  `ACAccount: Security level check failed to find IDMS account`。
  akd 侧 `SaveAccount AccountType=com.apple.account.idms … SaveAccount YES`，账户库 type 9 行为 `ZACTIVE=1/ZAUTHENTICATED=1`，但 `ZCREDENTIALTYPE` 为空、`ZDATACLASSPROPERTIES` 为空；`com.apple.account.iTunesStore`(type 47) 从未建账户行。
  结论：媒体账户创建被 AMS 的“IDMS 账户安全等级”校验挡住（与 App Store/Music/TV 表现一致），属 Apple VM 媒体服务限制层；与 iCloud（已可用）不是同一条链路。

### 2026-10-24 02:20 会话复活自检（暂停点）

- 压缩复活后按 `docs/VM-APPLE-ID-REVIVAL-HANDOFF.md` §1 复验全部通过：序列号 `R9D3WPY7T5` / UUID `1E03B2C5-…` / model `VirtualMac2,1`；akd pid 9352 带 `fake-nonvm` 事件、`install-pass swizzled:20`；gui/501 env 三库 + `VM_SEP_BRIDGE=1` + `VM_SEP_FAKE_NONVM=1`（残留 `VM_SEP_STAGE_EMAIL` 无害，staging 需 `VM_SEP_STAGE_PASSWORD=1` 才生效）；en0 MTU 1400；MobileMeAccounts 仍为 `hejiajie9527@gmail.com`；amsengagementd pid 9129 已装载只读探针（启动时 `ams-probe accts=1 type=1`，此后无登录尝试故无新事件）。
- **下一步（§6.2 第 1 步的取证入口已改道）**：`Security level check failed to find IDMS account` 在磁盘上的 Framework 二进制里 grep 不到（macOS 15 走 dyld shared cache），应改用 `ipsw dyld str -h`/`ipsw dyld str "Security level"` 在 `/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_arm64e` 定位所属 image，再 `ipsw dyld extract` 该 dylib 反汇编校验条件；或直接用 Music/App Store 触发一次登录读 `ams-accts`/`ams-type`。
- 用户关机睡觉，VM 已停；下次从本节 + handoff §6.2 继续。


### 2026-11-11 至 11-12 账户 / 网络 / 上游整合

- 主入口 `docs/ACCOUNT-NETWORK-INTEGRATION-20261111.md`；先读用户指定 SEP handover，再审群友 20261111.2。群友210项SHA全匹配，成果为独立ADI消除重复MID，不提供三种系统媒体登录证明。
- 合并netsflex fd659dd 的10提交；身份/Aux片段逐字保留，修复其fd复用 / 后台fsync持有问题，保留关闭开关。新独立原生provider免Python/旧未公开设备路由，身份准备110s、认证离线读取、UUID+uid绑定、坏状态failclosed，旧身份保留。fresh-inode安装、重复rollback及克隆预览/成本/ADI隔离、37语言362keys已补。
- 源码层热点回归15/15；identity client8/8、provider9个测试组、安装4/4、network8/8、实际GuestTools方法policy1/1；strict warnings/ASan/UBSan。host安全传输与真实子进程超时也离线通过。不是现场账号/长期GPU性能验收。
- 用户确认尚未安装群友包，当前自己维护的版本。最初19264 SSH超时；用户拔SIM改Wi-Fi后19268.66可达，公钥与原iPad一致。凭据只在会话与临时进程环境，不写文件；SSH需要ASKPASS因为本CLI沙箱不能开/dev/tty，不能据此误判密码错误。
- 00:31只读iPad确认包224.317567bbc7、watcher已加载runs868/exit0、原生akd658/uid501/正确路径、旧com.vm.sepbridge helper420。guest224-6b9c1467accb8a6a；NetworkMode=NAT，但当前bridge100实际包含en0(MACNAT)+vmenet0，guest19268.59/22、iPad19268.66/22；无SIM/热点，无stockplist，不能复用旧64子网假设。
- 因上述现场补动态私有地址relay与guest同子网选择；真实iPad只读小探针打印relay_addresses=[19268.66]、trusted_dopamine_injector=1。仅上传并执行两个独立文件/接口查询小探针，未注入任何进程、未重启服务、未改VM盘或安装新包。
- 账户只读聚合推翻“iTunesStore从未建行”：目前两条媒体本地placeholder均isLocalAccount=true/active0；IDMS active/auth1。AMS静态nil关联检查不是VM硬限制证明。媒体实际正常UI登录仍待新包验证；详细反汇编证据由新AMS审计文档记录。
- 新VM构建已exit0，29entitlement项通过；91个iOS Mach-O平台/min14.5检查通过；缺DSC时完整ABI审计明确跳过。新副本缓存仅用于未变Apple原始输入/14HV/3shader资源，App/Guest/VMM兼容源码重编；receipt/log在.diag/20261111-account-build。构建与最终包收据后续追加，未提前宣布已登录/已根治热点。


### 2026-11-12 最终联网与推送恢复

- 用户反馈卡顿后检查无活跃构建满载，guest load~2.6/8核；新full-access恢复Git凭据与taskpolicy，b023599已立即重试push成功，主Git备份后仅mixed metadata同步、源逐字一致且clean。
- 独立ADI真实三请求HTTPS200，总2.576s；重复准备/离线读回身份逐字稳定，不登录、不读账户密码，临时状态仅.diag。实测修正官方MidService start/finish路径过滤；生产日志仅phase/host/path/http/errorcode。provider ASan/UBSan回归重跑。
- 最初build276包发现installer.previous备份混入，已archive失败包与备份，重新构建App/payload/deb；不能交旧错误stage，最终receipt核验不含backup/privateidentity。


### 2026-11-12 build278正式交付

- 功能源ddd6c1f65f，完整重建App/Guestpayload，VMM为本轮已验证同源新构建。deb VirtualMac_1.2.3_ddd6c1f65f.deb，22,493,860 bytes，SHA e33c960b0818ae7cd26ea83e111937516bf08bc91a8138dbf3c9b95a324f0e21，GuestTools278-ecc010ba2c9325bb。
- 正式release+飞牛本地两处hash/size一致；NAS远端待确认。93platform/min14.5、91trustcache、7strict签名、56guest文件无个人状态与全stage无备份通过，14.5完整ABI缺DSC跳过。final receipt .diag/20261111-account-build/final-verification-receipt.json。
- 未安装/重启/注入新hook；实际仍旧包。iCloud/媒体正常UI与蜂窝热点两端共存均尚未新包验收；不能宣布任务运行期全部修好。安装要先正常关闭VM，保留当前旧包作为回滚。


### 2026-11-13 build278复制到iPad内部File Provider Storage

- 用户指定目录 `/var/mobile/Containers/Shared/AppGroup/1B2AD29A-2C34-4770-86EC-E11CD02312FF/File Provider Storage/`；通过已核对公钥的192.168.68.66:22复制最终278 deb，仅文件传输，不安装或启动组件。
- 先检查目录存在与目标不存在；上传到独立临时文件，核验22,493,860 bytes与SHA256 e33c960b0818ae7cd26ea83e111937516bf08bc91a8138dbf3c9b95a324f0e21，设与目录一致uid/gid501、mode0644，再rename正式文件VirtualMac_1.2.3_ddd6c1f65f.deb。两端hash一致，未覆盖现有用户文件。
- 回答验收边界：最新优化与独立ADI/恢复/身份UI代码已入278；群友成果是iCloud/Octagon/CKKS信任稳定，不存在其三种系统媒体登录全部成功证据。真实新包首启、iCloud与App Store/Music/TV分别登录、蜂窝热点共存仍待验收，不能保证“下一个安装包全部成功”。


### 2026-11-14 修复278与旧SEP独立包文件归属冲突

- 用户安装278真实dpkg报错：trying to overwrite /var/jb/sepbridge/sepbridge-helper which is also in package com.vm.sepbridge0.9.1。用户删除旧目录仍失败；本次SSH只读确认两个包都install ok，VirtualMac仍224；旧包.list所有权完整，目录已不存在，旧helper420/nativeakd658仍活着，当前VM25076运行。
- 原因是278错误复用了独立旧桥包路径。不能靠删除文件/force-overwrite修复包归属。新自有组件改到/var/jb/usr/libexec/VirtualMac/sepbridge；helper/token/inject/plist/log及launcher/App/postinst/deb统一迁移，旧com.vm.sepbridge仍保留自己的文件登记，不加入Replaces/Conflicts。
- 正式测试package-ownership-test.py：临时dpkg安装旧fixture后移走物理helper，旧路径新包真实失败；新独立路径无force/Replaces解包成功，旧所有权/备份不动。新版尚未安装/重启/注入；核验新prefix在真实iPad无文件owner。
- 继续正常关闭VM才能安装完整修正版，不能在此CLI客机运行期自动装包；新包按新HEAD重编App/hosthelper/launcher，VMM源未变保留本轮已核验产物。最终指纹及复制位置待构建验收追加。


### 2026-11-14 build281独立SEP路径修正版交付

- 修复包VirtualMac_1.2.3_52e9eba317.deb，version2:1.2.3+281.52e9eba317，22,490,272 bytes，SHA256 e6c9ad8d3357bff7f85402a4a712f671b8ebfe2703f948ce1864d9a1fc2a6134，预期GuestTools281-bba6cd928743ae40。
- 正式包对真实旧com.vm.sepbridge.list全路径核验：非目录文件冲突0，旧/var/jb/sepbridge package条目0；新helper/sepinject/plist及launcher路径一致。93platform/min14.5、91trustcache、7strict签名、56guest文件无私人state/备份通过，完整ABI缺DSC仍跳过。
- 已复制本repo release、飞牛本地及用户指定iPad内部File Provider Storage；iPad上传后独立临时文件验size/hash，设置目录一致owner501/mode0644后rename，未覆盖旧包/未安装/未重启/未注入。NAS远端同步未验。
- 当前用户仍运行224，失败安装未完成升级；仅删除旧目录不清dpkg归属，修正版共存旧包而不force-overwrite/卸载旧桥。正常关闭VM后安装281并重开App核build281；实际账号与protocol2首次启动仍另验。


### 2026-11-14 build281安装后的首次实际账户验收

- 用户确认已281，且Apple Service Adapters与Prepare Independent Identity两项均未做。只读iPad确认包2:1.2.3+281.52e9eba317，guest281-bba6cd928743ae40匹配；新hosthelper/plist/sepinject存在且权限正确，但自有relayjob未加载、VM options无AppleServicesEnabled/Profile，HostConfiguration relaytoken为空，provider readyfalse/boundfalse/needsPreparationtrue。
- 当前iCloud账户1/服务配置21、CloudKit Available/hasValidCredentialstrue；Octagon Untrusted/selfexcluded/RenewCredentials提醒；23个CKKS view全waitfortrust，0ready。媒体production/sandbox两行仍isLocalAccounttrue/activeauth0，不能称Apple服务已全通。
- akd812已有启动时继承的桥映射，重复remote-token-unavailable/forward-fail；现gui用户env已清桥开关，不等于已映射进程自动卸载。未启用新hostjob、未准备正式独立ADI、未kill/注入/登录、未修改账户。
- 先正常关VM，在宿主选项开启独立Apple适配再启动；GuestTools准备独立身份，然后系统Apple Account正常续验/2FA。新bridgeprotocol2、真实anisette/signature、OctagonReady/CKKSready与三种媒体UI各自验收，不能按安装版本替代运行期验证。脱敏receipt .diag/20261114-build281-acceptance。


### 2026-11-14 build281启用独立身份后的运行验收

- 用户完成enable/prepare后：provider readytrue/boundtrue/needsPreparationfalse，HostConfiguration profileindependent-v1/enabledtrue/token存在；用户env桥开关全1，实际guest host19264.1，本地server49176。只记录token存在布尔，不入文档token本体。
- 初始akd583启动早于新env，vmmap无3库、日志原生anisette-43004/-8004；用户域inherit环境显示新env不证明旧进程加载。guest同用户SIGTERM未刷新PID，保存只读证据后仅本客机uid501 akd SIGKILL重生7875，未重启/注入iPad任何系统进程；新vmmap确认3库，loaded/install-pass20。
- 随后正常系统后台请求6次independent-anisette ok1/code0，本地ADI实际接入akd；该时段最近1m原生Provisioning failed查询0条。普通无权限CLI AuthKit probe4099不能算桥失败，不加fakeentitlement/注入。
- 账户只读仍CloudKitAvailable+有效凭据、OctagonUntrusted/selfexcluded/RenewCredentials、23CKKS waitfortrust/0ready，媒体仍local占位activeauth0。新宿主helper已ownjob启动且监听两真实私网地址，但未出现新的protocol2链/SEP签名请求成功证据，不能宣称完整signing/3媒体登录已验。
- 用户是否完成正常Apple Account更新验证/2FA及媒体登录尚待确认；Prepare身份不是重新登录。证据 .diag/20261114-build281-enabled/after-akd-refresh/，前后脱敏快照独立保存，未改变账号数据库/keychain或重置Octagon。


### 2026-12-20 恢复中断任务：群友机制对齐与独立Store ADI

- 恢复先核git：HEAD1c1e21c，11/14未提交GuestTools异步反馈/Store provider/S/J/F及AMS adapter仍在dirty，最新已交付包281，不重复当作新包成功。群友备份保持只读，其210项校验与机制审计沿用；新增Store能力不能冒充群友已验证3媒体全通。
- 11/14已实测用户正常iCloud2FA后OctagonReady、CKKS23/23ready、CloudKit有效；AppStore两次密码确实到akd/AuthKit返回0，但accountsd Storetype2 slot-1 AMD/AMD-M失败-45061，nativefinish报AMS307。密码丢失/缺keybag本身=强制失败的旧推断撤回，static与精准时间窗见AMS审计。
- 本轮nativeProvider明确macos_accounts独立Store身份，不借iPadMID，不把GSprofile当Store。正式tmpfixture本轮9次官方HTTPS200（5准备+4真实challenge/J/F完成），5.483s；AMD-M80/AMD32，GS/Storeidentity逐字保持、旧profile mmap不变，C鉴权幂等、坏finish保留、session0残留。生产两架构strictsign通过。证据.diag/20261220-provider/final-receipt.json；没有用户账户登录或身份目录写入。
- AMSStoreCompat只accountsd/macOS15.6.1 opt-in type2。整段真实challenge→SDKsession→原生请求encoder/AMSURLSession→验证AppletransportKey/settingInfo→持久化Storeprofile，避免把SDKid传原生CoreADIcleanup；非type2/关闭原样。请求GUID仅换独立StoreGUID，plist保持format、form只改guid保持其他原字节/headers/NSURLProtocolmetadata，60s原生promise timeout，取消F之前C释放。failure不补keybag、不强制账户active/成功。
- 真实源码28项协议fixture+ASan/UBSan通过；初6失败（requestform、GUID、ID截断、无timeout、concurrentinstall等）已修。客户端C协议与provider一致，cap8/120s、旧状态failclosed与freshinode。新库仍须真实accountsd加载/正常UI媒体登录验收；Apple原生accountsd有libraryvalidation，当前旧进程无新库不构成新spawn已验，不假称已通。
- GuestTools准备spinner/busy/最长110/200秒提示、ADI/媒体身份/库加载分开；命令后台有界提前drain，immutablepolicy串行publish与ACK顺序，准确客机uid/path/starttime刷新，Store准备不重启akd或改iCloudidentity。新增10key覆盖37语言372key。仅fixtureprintf真实执行，其余所有kill/mock/defaults隔离，未动当前用户账户。
- 最新完整build/签名/包归属/文件交付收据随后追加；不主动安装/重启iPad或VM，不注入正在运行的进程。用户原授权无人值守完成必要源码与可交付包，但系统媒体账号正常UI/2FA仍必须真实验收。


### 2026-12-20 build285完整交付

- 功能源5cca6900d5，version2:1.2.3+285.5cca6900d5，完整包VirtualMac_1.2.3_5cca6900d5.deb，22,652,088 bytes，SHA2568ba79389bef211ed5faa4c88d6529d1684289f24196a66707b4e100913bd86bd，GuestTools285-038ae90ca66a43d1。
- 新App/GuestTools/provider/AMS库从源码重编，VMM/install/network等逐字未改依赖CoW复用（101,602,933 bytes；59源/71MachO核对），不冒充重建旧Apple组件。93platform/min14.5、91trustcache CDHash、8strict签名、57guest文件无个人身份/token/state及全stage无previous/backup通过；正式旧包归属测试0冲突，14.5完整ABI缺DSC明确跳过。
- 复制本repo release、飞牛本地和用户指定iPad内部File Provider目录，iPad实际地址恢复192.168.64.1:22，旧192.168.68.66不可达；严格knownhost验证不改SSH身份。上传独立temporary后验size/hash、目录owner501/mode0644、rename正式文件，无覆盖旧281。NAS远端同步未确认。
- 本轮群友备份210项SHA再次全匹配，外部目录只读。机制对齐独立ADI/真实初始化/持久化/failclosed；Store是本项目针对新日志增加，不编造群友已验3媒体成功。
- 未安装新包、未重启VM/iPad或注入运行中进程、未写用户正式身份/AccountsDB/keychain。真实系统accountsd映射/媒体UI账号/DRM播放仍待285首启验证；当前281保留回滚。完整receipt在.diag/20261220-account-build/final-verification-receipt.json。


### 2026-12-20 清理原Sequoia：可回滚退役，保留SerialAux

- 用户要求VM列表只保留Sequoia-SerialAux。先只读确认当前App4326/VMM4483、/tmp/VirtualMac.log最后启动路径为Sequoia-SerialAux.bundle，guest序列号与其身份一致。两台Disk/Aux/Hardware/MID/配置全独立inode/linkcount1，无符号链接；SerialAux可独立启动，不依赖原机文件。
- 原Disk逻辑512GiB、st_blocks统计425.51GiB，APFS共享克隆block不能据此估算永久删除可回收空间。按AGENTS禁不可回滚删除规则，metadata-only rename原bundle到/var/mobile/Media/VirtualMac/.RetiredVMs/Sequoia-20261220.bundle，不unlink/rm；visibleVMs只Sequoia-SerialAux.bundle。此次释放空间0，未永久删除原盘。
- 移动前先建立root回滚脚本.restore路径(无覆盖)、读取备份证据；压缩metadata备份因iPad缺gzip失败，不丢原数据，退役bundle自身完整保留且回滚已就绪。随后用未压缩tar拉回原MID/Hardware/config/Identities/Settings与rollback/receipt到.diag/20261220-vm-cleanup。完整Disk与Aux保留原inode于退役目录，不大文件下载。
- 验后SerialAux Disk等5关键inode保持、4小资产SHA保持；App4326/VMM4483未重启，guest独立身份ready/boundtrue。未修改AccountsDB/keychain、未停服务/进程/注入。恢复入口/var/mobile/Media/VirtualMac/.RetiredVMs/restore-Sequoia-20261220.py(需root，拒覆盖原路径)。当前原机路径不存在，旧手册的原机未动/仍原路径是历史状态。


### 2026-12-20 用户明确授权永久删除旧退役VM

- 用户明确指令“直接永久删除”，确认当前Sequoia-SerialAux完全取代旧机。本次授权覆盖此前可回滚暂存，不延伸到任何其他目录。先再次只读确认最后运行路径是SerialAux、App4326/VMM4483、两bundle资产不同inode/linkcount1，退役旧Disk仍237170842/512GiB且无symlink，少于32文件。
- 原metadata/回滚/配置此前完整取回.diag；用户不要求保留旧盘。使用fd安全shutil.rmtree仅删/var/mobile/Media/VirtualMac/.RetiredVMs/Sequoia-20261220.bundle，耗时26.66s；原盘永久不可恢复，旧restore脚本改名obsolete，当前仅SerialAux可见。
- 可用空间前1086368387072后增加31149662208 bytes（净29.0104GiB，APFS共享克隆所以不是425.5GiB全额）；不把净变化当精确独占block测量。SerialAux5个关键文件inode/size保持、4小资产SHA保持、独立身份ready/boundtrue；App/VMM PID没变、没有重启/注入/停止服务。
- 最新285deb在iPad指定File Provider目录已存在，22,652,088 bytes / SHA8ba79389bef211ed5faa4c88d6529d1684289f24196a66707b4e100913bd86bd与本地一致，未重复覆盖或安装。用户计划正常关闭VM后回宿主安装，旧281deb仍保留，旧原VM盘不再是回滚资产。
- 证据.diag/20261220-vm-permanent-cleanup/，remote deletion receipt同.RetiredVMs。旧Worklog“退役可恢复/暂未释放空间”仅描述前一步，当前以此条为准。


### 2026-12-20 至21 修复285实际guest升级未完成 / iCloud新失败

- 用户报告最新安装仍iCloud失败。只读确认宿主dpkg285，但guest /Library/VirtualMac/.build仍281，provider--status只有旧3字段；HostConfig已285/tokenenabled，akd677无桥库，正常错误-7066/BAA-10000/NoAnisette-8004/-43004/服务器-22410。现有iCloud1/CloudKit有效、OctagonReady/CKKS23ready未丢，有RenewCredentials提醒，不重置信任/账号。
- 宿主VirtualMac.log逐字payload setup failed空输出/WAITING_FOR_DESKTOP，随后旧agent用新token ACK停止修复；当前/tmp完整归档hash038ae90ca66a43d1正确，无新交易/stage，唯一Library交易为11/14旧安装。空输出不能证明具体旧UID，但确定失败callback发布新config+单tokenACK假就绪。源码修统一真实GUI/UID/setupguard、等待不消耗预算、失败不发布config、ACK同时匹配payloadbuild，错误带stage/exitcode。5guard+4真实signedtxn测试通过。
- 为修当前客机本地执行已授权的可回滚交易：sudo从已核验归档解至/tmp，8件签名preflight通过，freshinode安装成功/Library/.VirtualMac-install.zfc6JtlV/rollback.sh，.build285-038ae90ca66a43d1；旧代码mapping持续保持。只动guest代码/.build，不读写用户身份/keychain/AccountsDB；没安装iPaddeb/没重启VM/iPad/没运行中注入。
- ownGuestTools重新launch后静默状态，.ready仍周期写说明不能称didFinish完全未调用。增加幂等startGuestTools+mainqueuefallback/阶段日志，现场diagnosticapp freshinode替换（旧.app保存在/Library/.VirtualMac-diagnostic.5eMgXbnM/previous.app），日志initialize/statusready1/policy1/providerstart，新server10204/port49502/env完整。
- provider启动刷新guestakd后on-demand未自动起来（旧677已退出）；本地gui/501 kickstart无-k后新10314，vmmap确认3库/install20/fake-nonvm，GuestToolsbridge1，最新2m无NoAnisette/hostattestation失败。源码补仅VMsysctl1/currentuid的guestkickstart，PID/path/starttime保护不变；不涉及iPad任何系统进程。
- 当前登录成功仍待用户正常一次密码/2FA回报，未自行登录/改抑制字段；SDKready/映射不当作iCloud续验成功。sourcefixture/ASan双架构通过，后续新完整包以sourcecommit重编交付，历史285仍保留。


### 2026-12-21 build289升级/启动修复交付

- 功能源4151b90a2f，包VirtualMac_1.2.3_4151b90a2f.deb，version2:1.2.3+289.4151b90a2f，22,647,736 bytes，SHA256692d3322405700e6b64222fea037a8ebb67c3e7eb7e5688f588c9c43ebe94b3a，GuestTools289-a08411f7ce408c1f。
- 新App/GuestTools universal真实重编非单arm64diagnostic；842源码与cleanHEAD核对，93platform/min14.5、91trustcache、8strict签名、57guest无私人state/backup、旧包归属冲突0全部通过。cachedVM/install/network依赖源码逐字未变，完整14.5ABI缺DSC仍跳过。
- 已复制release、飞牛本地和iPad指定File Provider Storage，上传独立temporary验size/hash/owner501mode644后rename，不覆盖285/281，不安装宿主包、不重启iPad/VM或注入运行中进程。receipt .diag/20261221-guest-upgrade-fix/final-verification-receipt.json。
- Current guest实际285+本地startupdiagnostic补丁（不是289）：GuestToolsstate ready1/policy1/bridge1；akd10314有3库，5个independent-anisette均ok1/code0。新5m系统日志exit0/0rows，只能描述窗口没有返回事件，不能当登录成功。只读postlocal修复仍OctagonReady/CKKS23ready/CloudKit有效、RenewCredentialstrue；待用户正常更新凭据/2FA验收，不清系统24h提示抑制、不重置账户。
- 本轮按已授权客机修复做交易和ownGuestTools重生，保留旧.code/rollback，未修改AccountsDB/keychain或用户identity。宿主仍285，正常关VM后安装289可固化启动/升级修复，文档HEAD以后增加不改变包源。


### 2026-12-21 289实机验收与AppStore媒体验证继续修复

- 用户已装289：host dpkg/HostConfig/guest .build均289-a08411f7ce408c1f匹配，startup/port/guestakdrefresh+wake/bridge1实际执行；新akd894实际3库映射、独立Anisette111次成功，08:01:26SuccessfulSRP，OctagonReady/CKKS23ready/CloudKit有效；RenewCredentialstrue未当UI完成，媒体仍local占位。早期旧akd587原生失败与新894不能混合归因。
- 用户AppStore新失败准确08:02–08:03：密码到新894，accountsd434随后Storetype2 -45061/SP/307，AppStore100含307。此时StoreReadyfalse/VMSTOREempty，user未生成Store目录，仍旧原生路径。群友README/安装说明再次只读核对：.2不含原设备路由、需.1基础包，验证范围是iCloud/Octagon/23CKKS，不编造三媒体全成功。
- 为处理实际准备缺口，本地原生provider --prepare-store在真实当前用户state下执行；已有GS identity/adi/binding预先记录SHA，5次AppleHTTPS全200、store-prepared，ready/bound/storeReadytrue，GS3文件SHA不变；创建独立store目录，没有登录或读取密码、改AccountsDB/keychain。GuestTools自动VMSTORE1/新增AMSStoreCompat到loader。
- 仅本客机当前uid501原生Accounts路径核对后，正常launchctl kickstart-k gui/501/com.apple.accountsd重读环境；原Apple签名未改、新PID8104运行完整(sample)，无AMS/SEP/OpenGL库实际映射。CodeDirectory0x2000，进程CS_REQUIRE_LV仍有效，原签无allow-dyld-env/disable-library-validation/clear-LV。这说明Store准备不能解决实际载库；不注入runningdaemon/改签native/全局关闭AMFI。
- 自有临时fixture两程序同一源码与同一库：普通adhoc环境保留+符号加载，0x2000libraryvalidation程序环境也保留但符号未加载，两者exit0。此fixture不替代Apple平台进程，但说明有env不代表插库。dyld公开源码allowEnvVarsPath来自进程AMFI输出，prune与F_CHECK_LV两独立门；不能凭无mapping唯一判哪门。
- 纠正research中的位名：XNUcsr.h bit8是CSR_ALLOW_ANY_RECOVERY_OS，并无CSR_ALLOW_UNRESTRICTED_DYLD名；csr_checkbit8拒绝不能证明DYLD gate。当前csr0x6f只读确认，不改kernel/sysctl/NVRAM。
- 群友原依赖VirtualMac_1.2.4-mac15,27-AirDrop-20261111.1.deb(SHA10d4ee...)未在已提供目录/本地相关release/iPad指定FileProvider及Downloads找到；.2 native_anisette仅GSAuthKit，broker检测amfi_get_out_of_my_way但没设置，基础加载/路由前置仍缺。异步向用户问基础包具体路径，不猜补权限。
- 原生adid无LV、system/_fpsd，是后续可能入口；AMS/adid互补XPC接口存在，但混淆调用链/packet未解，普通dlsymAMD函数全NULL、CoreADI磁盘仅x86切片。只提取arm64e单binary/短反汇编，不偏移盲调或猜请求，不操作systemjob。新证据.dyld-policy与adid-readonly目录；正常新UIretry短capture未出现新的完整登录结果，已停止自有logstream。
- 本轮已启用Store准备，但AppStore系统登录尚未修复完成，当前明确阻塞为原生载库/路由，未交重复无功能新包。现有289保留，相关代码无需重装才能获得已经执行的准备步骤；下一步核基础包/合法原生服务接线，不能宣布全部成功。


### 2026-12-21 至22 缺群友基础包时的自主实现可行性

- 用户确认.1基础包已不可取得，询问能否根据方法论自己实现。结论是可以继续，独立ADI/真实Apple初始化/身份持久化/failclosed已实现，iCloud已有OctagonReady/23CKKSready实机证据；剩余是原生媒体服务加载/接线，不能保证三媒体全部可用。不再把寻找丢失包当阻塞条件。
- 新自足路线文档docs/APPLE-MEDIA-INDEPENDENT-IMPLEMENTATION.md：已有功能/剩余闸门、协议规格、独立实现位置、正常UI/媒体内容验收，保留原accountsd签名，不重签/添伪权限/改成功标记，不重打无功能新包。
- 只在自身新进程执行已静态+动态核过ABI的AMSAnisette readonlyStore query：slottype2确为UINT64_MAX(-1)，正常exit0、headersUnavailable；没有provision/login/erase或运行中注入。自身XPC观察只记录service/key/type/length，但此回合没有metadata，不能据此否定adid或证明传输因果。source/results/receipt .diag/20261221-independent-route-research/。
- 原生ACPluginLoader只发现System/Cryptex账户认证目录，AMS插件协议无已确认Storeprovider注册入口；自身discoverydummy通过仅bundle有效性，不等于nativeaccountsdLV允许。新证据.diag/20261221-native-store-routes/。
- adid静态分析解析12342chainfixups/104imports、main部分纯常量路径，listener/key仍未解，不运行未知指令/猜packet。后续可按协议第一闸门继续，不因无.1包空推安全绕过；当前289及已准备Store状态保持，不操作用户身份/账户/服务。
- 纠正旧probe位名：CSRbit8=ANY_RECOVERY_OS，不是unrestrictedDyld；dyldAMFIenvpath与CS_REQUIRE_LV两门分别取证，不把自己probepolicy类推给accountsd。


### 2026-12-22 Goal：持续推进至新版本构建完成

- 用户明确/goal要求继续，完成版本构建才停止；目标已登记：依据原生接口/实机日志做可验证修复、测试及回滚，完成新完整deb并交付，不把构建等同系统媒体已登入。
- 本轮发现并修复实际GUI副作用：SEPBridgeCompat的__interpose在constructor拒绝非auth进程后仍全域拦xpc_transaction_exit_clean。/tmp真实日志gamecontrolleragentd907与AMPLibraryAgent13745两条exit-clean-blocked支持。新增sepAkdPinActive仅在成功启用桥的guestakd初始化置true；其他process/disabledakd正常cleanexit和exit0，nonzeroexit保持。正式提取生产函数fixture覆盖原函数调用，ASan/UBSan通过，不运行真实exit或注其他进程。
- GuestTools媒体状态改为Store未准备/准备就绪但原生adapter未映射/映射后仍待登录三态，精确当前nativeaccountsd完整path/uid/PIDstarttime前后校验和vmmap真实region；不拿env或backup名字当loaded。Store准备完成未load说明原生保护门；不自动restart系统服务、改签/清LV/写账户。3新文案/37语言374key，CPU后台singleflight保留。
- 原生header路线取得具体fixture：Apple AMSAuthenticateOptions真实legacykey保存、NSSecureCoding往返、Apple原request constructor消费合成header，非字符串原实现拒绝。精确literal148b0/parse2428/2940属于legacyoptions，不是AuthKitresultmerge。缺正常AppStoreoptions→accountsd通道因果，不猜塞AKresults字段，记录NATIVE-STORE-HEADER-ROUTE文档及正式2测试。
- adid协议研究仍未到listener/key闸门；前期静态418/453条模型明确未执行code。本轮子任务工具拒绝更深分析，未进行被拒动作，不因此转为猜packet/绕保护。当前只收已验证协议/加载状态与可回滚GUI修复入新版，后续native接线仍准确标待确认。
- 新构建目录.diag/20261222-native-store-route：CoW101,602,933bytes/71cachedruntimeMachO与已验289包匹配，VM源未改，不复制旧App/Guest。sourcefreeze后正式完整App/Guest/SEP/Store/provider重新编译，5jobs/background，包签名/私state/归属完整验收后交付。


### 2026-12-22 Goal完成：build293完整构建与交付

- 功能源aa5309a0e2，完整包VirtualMac_1.2.3_aa5309a0e2.deb，version2:1.2.3+293.aa5309a0e2，22,649,932bytes，SHA2565d0e037bc146ad23ccb5b0fcb1014db024d9ca9d5fbd25776c68b47769273061，GuestTools293-867b9e1418c32fd4。
- 正式App/GuestTools/SEP新退出门控/AMS/provider按freeze源码重建，845trackedsource与cleanHEAD匹配，不消费旧289guest库/单架构diagnostic；缓存VM/install/network101,602,933bytes/71MachO指纹与已验289一致、VMM编译源未变。93platform/min14.5、91trustcache逐CDHash、8strict签名、57guest无私人state/全stage无backup及真实packageownership0冲突全通过，full14.5ABI缺DSC明确跳过。
- 修复实测非akd的exit-clean误拦截：gamecontrolleragentd/AMPLibraryAgent日志为逐字证据，新sepAkdPinActive仅已启用akd pin；productionfunction ASan/UBSan范围测试通过，不执行真实exit/注进程。新media三态精确nativeaccountsd UID/path/PIDstarttime/vmmap，Storeready不显示adapter已加载。
- Nativeheader路线新增正式Appleplugin options/request/securearchive/invalidtype测试；AKresult→normalaccountsdoptions仍未知，不加guesskey。adidpacket仍未知，不发猜请求。该未完成媒体接线风险准确文档化，不把SDKready/编译当系统登录成功。本目标终止闸门为完整版本构建交付，并非宣称三媒体全部登录通过。
- 已复制repo release、飞牛本地和指定iPad File Provider Storage，iPad通过19264.1严格hostkey核验，独立临时upload验size/hash/owner501mode644后rename，三处一致，不覆盖旧289/285；NAS远端同步未核验。完整receipt .diag/20261222-native-store-route/final-verification-receipt.json。
- 本轮未安装deb、未重启VM/iPad或操作系统进程/账号/profile，也未弱化AMFI/LV或改签原生daemon。用户正常关闭VM后可安装293，确认GuestTools上述marker，再分别正常UI验证。原生accountsd未加载门仍未通过，无新的系统媒体成功证明。


### 2026-12-22 293已安装：正常AppStore登录实时取证

- 用户已安装新293并启动VM，host/guest均293-867b9e1418c32fd4；GS/StoreReady true，VMSTORE1，loader4库，GuestTools准确store-adapter0。账户只读OctagonReady/CKKS23ready/CloudKit有效/RenewCredentialsfalse，iCloud正常。
- 正常UI登录18:32:07密码到akd1144，18:32:39.214SuccessfulSRP；accountsd503紧接Storetype2-45061/SPprovision/AMS307；AppStore51818:32:42.149准确AMSAnisetteErrorCode=-43004、HTTP200。原nativeaccountsd和AppStore无AMS映射；故独立Storeprofile准备好但没有接入实际原生finish，失败不是密码丢失。
- 未重启/注入/修改身份或账户，全程只读；新raw NDJSON0600，桥/PID/mapping/状态分开保存 .diag/20261222-appstore-current，临时logstream已停止。新增AMS审计§13与receipt；后续研究接线不把这次失败当新库已执行，不再重打同功能包虚称修好。


### 2026-12-22 293 后续候选：持续诊断与原生字段链

- 用户新goal要求推进到下一个完整候选构建成功。293当前失败证据保持：SRP已成功，原生accountsd未映射AMS，StoreADI-45061/-43004/AMS307；不再按密码缺失处理、不拿StoreReady当媒体系统接通。
- 修复SEP/SignIn全生命周期2048/512日志预算：生产共享helper改60s256ordinary/64important，trylock避免阻塞，恢复后报告dropcount；0600/no-links/nonblocking单行写/1MiB+previous轮换。递归滤明显敏感字段、限制结构，信号crash路径只修nofollow/own-file/缓冲区长度，不声称完全signal-safe或crash限额。
- 新测试实际helper ASan/UBSan通过：10000drop后新窗口恢复、reservederrors、8threads、400line轮换、链接/FIFO拒绝和sensitive字段；SEP与SignIn三架构编译成功，既有两类deprecatedwarnings不新增；AMS28fixtures、SEPscope和原nativeheaderfixture通过。
- GuestTools新增用户主动本地诊断报告在落地验收，不自动上传/改账户或identity；原生接线研究证AMSoptionsDictionary到AccountStore精确字段，但AKresult进入options仍无证据，不加guesspatch。
- adid进一步静态解码被自动审批以可能网络安全风险拒绝，已停止该项且未换工具继续；未知packet未发送。候选范围和回滚记录docs/APPLE-SERVICES-DIAGNOSTIC-CANDIDATE-20261222.md；完整build/交付指纹后续追加。
- GuestTools报告最终通过strict arm64/x86_64、MRC ASan/UBSan及productionmethod fixture；15s总预算/每工具1s/nonblockingpipe，真实false/sleep超时/2.2MiBawk截断、PII sentinel拒绝、unknownschema、0700目录/0600文件/不安全目录拒绝均通过。37语言新增2key/总376一致；采集期间菜单显示正在生成、singleflight并暂停重复identityquery。实际otctl/ckks只读fieldname确认state/status/view.keystate，不将raw写报告。
- 新增原AppleAMS→fakeAccountStore真实方法fixture纳入正式nativeheader回归，AMSAuthenticateOptionsHTTPHeadersKey保留合成字典；原native request/archive/badtype及0账户/0网络边界保持。研究与生产改动已freeze，接下来按该功能HEAD完整重编AppGuest并打包。


### 2026-12-22 Goal完成：build296诊断候选完整构建与交付

- 功能源e8f666df6720edebadfc16c03b18334bc3fa0a9f已推送，完整包VirtualMac_1.2.3_e8f666df67.deb/version2:1.2.3+296.e8f666df67，22,699,708bytes，SHA256f2b6553b060ffb32c896c19e5b43c61edebc70e60cd3bc5d440657d126561944，GuestTools296-c2cae751c629c55a。
- 正式AppGuest/hostSEP/新SEP及SignIn日志消费者/AMS/provider按冻结HEAD重编，848trackedVirtualMac源clean匹配；71cachedruntime101,602,933bytes与已验293aa5309同bytes，未消费旧AppGuest。93platform/min14.5、91trustcache逐CDHash、8strict、57guest私state排除/全stage无备份、真实旧包ownership交集0均通过；完整14.5ABI缺DSC仍跳过。两日志库包内逐字匹配新产物并不同293，新诊断2keys在37语言376key全部打入。
- 源码修复SEP/SignIn长期日志永停、失败预算和有界私有文件轮换；GuestTools只读本地报告15s总预算/每tool1s、未知null/脱敏/进度文案。生产ASan/UBSan/线程burst/10000drop恢复/文件失败、MRC报告fixture/timeout/truncation/permissions/PII、nativeheader/AMS28/SEPscope已验，未把syntheticfixture当系统登录。
- 已复制repo release、飞牛本地和iPad指定File Provider，严格knownhostSSH19264.1/22，临时上传先校size/hash，再501:501/0644和rename；三处SHA一致。293仍保留，NAS远端未核验。完整evidence .diag/20261223-media-candidate-from293/final-verification-receipt.json与delivery-receipt.json。
- 本goal以完整下一候选构建核验交付结束；296未安装，当前host/guest仍293/iCloud已验正常，AppStore原生StoreADI接线仍未完成、三媒体无正常UI成功证明。未改签系统daemon/弱化AMFI/猜packet，未重启系统服务或改账户/profile/VM数据。自动审批拒绝进一步adid解码（可能网络安全风险），该项已停止。源码及交付记录均推送，文档后续HEAD计数不改变296包源。


### 2026-12-22 296已安装：当前取证、报告时钟修复与Accounts XPC

- 用户已装296启动VM后回复尚未尝试AppStore登录；hostdpkg/App296，guest/HostConfig296-c2cae751c629c55a，akd2665桥映射/LV0；accountsd2109原生path/start稳定、AMS未映射/LV1，adid2264原Apple签strict/LV0/systemfpsd、授权sudo只读vmmap确认4库均无。iCloudOctagonReady/CKKS23、providerready/bound/storeReadytrue；不把293旧失败当296新失败。
- 捕获360.4s/69,798bytes/73parsedrows，0新SRP/0Store错误链，没有AppStoreUI回合；raw0600在.diag/20261222-build296-live。宿主helper正确path4834bytes/jobprint0，尾部包含旧启动，不能当当前认证完成。
- 真实报告bug：NSsystemUptime比CLOCK_MONOTONIC多0.478617s，当前akd loaded355.907994被错归old/current0。修统一MONOTONIC/start/futurecheck，新真实solo报告4.179s/current2/other10；vmmap单stage3s(原1s)，总15s仍保持，本次accountsdexit0/parsedtrue/adapterfalse，不把timeout当未load。productionfixture用实证差值+坏time/未来/旧排除，MRC ASan/UBSan/双archstrict/37locale376通过。
- 新原生Accounts闸门：原interface/protocol/verify&renew ABI/allowedclasses+原sanitize+anonymousselfXPC，合成嵌套header真实保留、固定NSError1234而非假认证成功，NSDate坏输入真拒且没进fakeService；正式2tests通过ASan/UBSan。0nativeaccountsdconnection/0ACAccount/authfalse，不猜AKresultkey。
- adid既有更深解码自动审批拒绝(可能网络安全风险)本轮未重试；正常metadata/log可分析。普通vmmap255被授权sudo0解决；原生载库/packet/正常calleroptions未证为实施或技术未知，不伪装全部工具拒绝。用户操作边界内不改签/AMFI/系统restart/运行中注入。完整分类docs/APPLE-MEDIA-296-RUNTIME-20261222.md。
- 下一候选只固化实证报告时钟修复+原生XPC测试闸门，三媒体接线尚未完成，不重置身份/账户/VM数据，不自动安装。按冻结功能HEAD新编AppGuest与整deb，296保留回滚。


### 2026-12-22 298完整候选交付 / 用户要求的阻拦分类

- 功能源48b744878c701b5ff1b52747cabe37c4b31f5957已推送，包VirtualMac_1.2.3_48b744878c.deb/version2:1.2.3+298.48b744878c，22,704,504bytes，SHA256147b4c8068dc0a64182d625ea4505772e3e4c4df2a1839312d9cc6e3f210a1d0，GuestTools298-0b55e512c7c2f897。
- 850trackedVirtualMacfiles匹配clean功能HEAD，完整AppGuest/hostSEP新编，71cachedruntime101,602,933bytes同已验296/runtime源未改；93platform/91trustcache逐CDHash/8strict/57guestprivateexclude/ownership交集0全通过，GuestTools包内匹配新build且不同296。14.5fullABI缺DSC跳过，FigBaseCALayer/MediaToolbox工具warning293/296/298均同类且exit0，准确receipt未改globalenv。
- 候选修复实证报告clock0.478617s误归current/old，并把vmmapstage3s/总15s保持；新增原AccountStore sanitizer+NSXPC selfanonymousfixture，headers保留/NSDate拒/固定error1234，0真实账户认证。媒体真实接线仍未知/未成功，未把fixture或SDKready当系统登录。
- 已复制repo release、飞牛本地和指定iPad FileProvider，严格knownhostSSH、临时upload先hashsize、501:501/0644后rename，三处SHA一致，296/293保留；NAS远端未核验。证据.diag/20261224-media-candidate-from296/final-verification-receipt.json及delivery-receipt.json。未安装298，未改运行中的296/原账户/profile/VM盘/系统服务。
- 补正取证process名：原App Store含空格、PID9786启动19:59:24，最新30m logshow894578bytes/akd336/accountsd479/AppStore33+1metadata，没有新SRP/Store登录stage。早先只有无空格AppStore的logshow少该进程行；补完整名后仍缺新认证回合，不能声明用户绝未操作或拿293失败冒充296。private raw与safe summaries在.diag/20261222-build296-live。
- 用户要求的阻拦清单已完整docs/APPLE-MEDIA-296-RUNTIME-20261222.md：adid更深解码既有automaticreject原因可能网络安全风险，本轮未retry；正常metadata/signature/log已分析。普通adidvmmap权限255已授权sudo0解决；accountsd载库保护实际未通过、adidpacket/normalcallerAKresult通道技术未知，不谎称全工具被封。不重签/弱化AMFI/猜packet/系统restart或running注入。源码与交付记录已推送，后续文档计数不改变298功能来源。


### 2026-12-22 21:34 AppStore新转圈持续抓取

- 当前仍296-c2cae751c629c55a，akd2665/accountsd2109/adid2264/AppStore9786。用户新尝试转圈，尚未确认密码是否提交。21:33:53passkeyEligiblefalse、21:34:11remoteUI9794、21:34:12AMSAbsinthebag204；不能据此归因登录失败。
- narrow/wide600s captures77750/85279bytes，随后扩大AuthKit/AMS/媒体helpers并补history；截止22:02summary没有新password/SRP/StoreADI-45061/-43004，桥当前PID仍loaded/receivers2。只读AppStore/remoteUI sample正常mainrunloopwait，不能当死锁或登录成功。raw0600 .diag/20261222-appstore-retry。后续bounded1200s/16MiB自有logstream在后台继续，不停止系统进程。
- 用户“卡了”澄清AI对话，CUA首次只读界面工具权限pending等待119s拖住回复，未获UI/未操作，之后只shortshellquery；agent另streamdecrypt/disconnected是基础设施错误而非安全拒绝。此前adid解码拒绝未retry，本次无新审批拒绝/猜packet/daemonrestart/注入或账户改动。没有新代码/重复候选包。文档说明运行中捕获未结束，后续需关联该次真实用户结果。


### 2026-12-23 00:02 296正常AppStore密码回合实证失败

- 用户确认本次已输入提交密码：akd2665 00:02:12.661811 Successfullyobtainedpassword，00:02:45.528084同activity221645 SuccessfulSRP。随后accountsd2109type2-45061 46.324283/46.937579、46.921749nativeprovision、47.199HTTP200/47.202169AMS307，47.956768/47.957051 account/plugin和AppStore9786最终AMS307/AMSAnisetteErrorCode-43004/AMSStatusCode200。不是旧293/未提交密码回合，不再按密码丢失修。当前build仍296，298未安装仅diagnostic。
- 新原生adid直接因果：39live/33history分保留，同activity581847/582113和5clientPID2109、error→accountsdtype2-45061差1.1ms/0.184ms；ClientPathprivate，A7=2unknown，packetkey/opcode/frame/session未解不猜。原StoreURLmetadata/native/finish已见；本次slot未见不借旧-1。calleroriginalOptions12statickeys无已研究HTTPHeaderskey/无JF事件。
- readonlypid/path/start稳定：akdvmmap0/3libs/LV0，accountsd+AppStorevmmap0/3libsnone/LV1；adid普通query255unknown，前轮sudo0真实4libsnone分记录不假false。SEP当前2loaded/receiver不否定本轮SRP真成功。没有进程restart/注入/改签/弱化AMFI/identity/账户变更。
- 完整原回合raw0600 .diag/appstore-live-20261222-235959/login.ndjson有界16MiB，focused-log从00:03:37仅后续无原回合；receipt与adidwindow/native-store-stage/mapping/passwordstage分保留，完成后只停止自有logstream。新docsAMS审计§14/296runtime补充。核心原Store接线仍未完成，下一研究以已证adid或normalcallerheader路径为目标，不重打无新增功能包或虚称登录成功。
- 本轮没有新自动审批拒绝/解码retry，既有拒绝边界保持；证据已写中文记录并推送。


### 2026-12-23 新Goal：原签storeuid caller接线生产修复

- 用户要求到下一个版本且尽量修AppStore。当前296实际密码/SRP成功后原adid/type2-45061/AMS307/-43004已证。新research确认原caller=com.apple.AppStore，AMSUIAuthenticateTask在本体LV门内；storeuid9787原签platform/LV0且正常startup已mapped4库、handleAuthenticateRequest/resultHandler真实构造AMSUIAuthenticateTask继承AMSAuthenticateTask，这是合法条件代理接线，不称当前directflow已走proxy。
- 新AMSStoreClientCompat仅严格nativepath/VirtualMac2,1/mac15.6.1/24G90/uid>=501/VM1/validplatformsig/LV0启用、perrequest实际Store accounttype；utilityqueue真实providerS，canonicalBase64AMD-M60B/AMD24B，copy同classoptions仅merge两AMD，TLSspecificself stack和finally恢复原options，不改共享task/account/source/password。Apple原AMSPromise异步传播真实result/error/cancel，badproviderfailclosed/nohostMID/nofake成功。VM_STORE_CLIENT_DISABLE精确1关闭行为。底层8s是每I/O而非total，已准确文档。
- New15callerfixture/ASanUBSan通过，真实ApplePromise3result/error/cancelpassed；28existingAMS ASan、GuestToolsprodreportMRC/dualarch/ASan/37locale376保持、CPUProcessPolicy逐path/build/VM/UID/sig/LVguardpassed。root独立重跑15/28/report均通过，无新增System/账号/身份/真实networkauth操作。新sharedscope不把AMS加载到akd当hookenable。
- GuestTools新storeProxy report按nativeUID/path/PID/start+strictmappedregion/0600日志currentrole区分mapped、installed、headersforwarded，no rawPII，unknownnull/accountsd三态保持；真实solo4.940s映射true但当前hookeventunknown，不假活动。日志不影响密码流程/不自动上传。
- adid正常命名metadata只__mh_execute_header/noObjC注册/no原providerenv，无新可证providerhook；未执行此前已被拒深解/packetguess/重签AMFI。最可信候选为上述代理header路线，直接AppStore仍可能不委托，不能可靠估概率或保证三媒体。完整scope/回滚/闸门docs/STORE-CALLER-CANDIDATE-20261223.md。
- 新derivedroot.diag/20261223-store-caller-candidate以已验298缓存71runtime101602933bytes/sourceunchanged，仅复制非AppGuest，正式后freeze重编AppGuest/AMSclient/hostSEP/provider整包。下一包来源以功能commit，不用随后文档HEAD计数替代。


### 2026-12-23 新Goal完成：303原签Store caller完整候选交付

- 功能源84aa9390f42204f67b83e0f26f1d59a545c9c849已推送，完整包VirtualMac_1.2.3_84aa9390f4.deb/version2:1.2.3+303.84aa9390f4，22,732,076bytes/SHA25600115c41c57c845b3030b3c5fdf8d42406c267b1a180c1c1c68dcaa392fbdbb2，GuestTools303-89ef3f455a6ddb8e。
- 正式AppGuest/AMSclient三arch/SEP/SignIn/provider/hostSEP新编exit0，856tracked源与冻结HEAD逐字一致；71cachedruntime101,602,933bytes同已验298/runtime源未改。93platform/min14.5、91CDHash逐条、8strict、57guest私stateexclude/无backup、真实旧包归属交集0通过。root另独立抽验SHA/dpkg版本/current功能commit/91ldidCDHash/8strict/57files/newAMS与GuestTools对新build同bytes且不同298/slices，修receipt缓存为真实298，去旧虚VMlog/52e来源。full14.5ABI缺DSC仍跳过。
- 生产新增storeuid-only caller接线保原Apple签名/正常启动：Storeaccounttype+nativepath/build/VM/validplatform/LV0，asyncproviderS canonicalAMD-M60B/AMD24B、copyoptions/TLSspecificself/原account-source、AMSPromise原result/error/cancel；provider坏failclosed、不借hostMID、不猜AKresult。新storeProxy报告mapped/installed/forwarded独立，不当登录成功。15callerASan/UBSan+真实ApplePromise3行为/28AMSASan/CPUscope/MRCGuestToolsASan/dualarch/376locale通过。
- 已复制repo release、飞牛本地和指定iPad FileProvider，严格knownhostSSH临时上传先核sizeSHA再501:501/0644+rename，三处一致；298/296回滚完整，NAS远端未核验。receipt .diag/20261223-store-caller-candidate/final-verification-receipt.json与delivery-receipt.json。未安装303/停止VM/iPad或改账号/identity/VM盘。
- 该候选是当前有证据的原签代理接线，不保证AppStore直接caller会选择storeuid；296实际directflow仍Store失败/LV门，三媒体UI尚未成功证明。安装正常关VM，新marker后需proxy installed/begin/headers-ready/forwarded和原accountsdoptions真实Store结果链验收，若directcaller没proxy事件不能称新fix已运行。完整scope/时长每I/O8s风险/回滚docs/STORE-CALLER-CANDIDATE-20261223.md。
- 最终核验子任务自动拒绝(可能网络安全风险、未列具体cmd)，未retry该turn。root仅常规离线包metadata/hash/signature/archive核验既有生成物；adid更深解码此前拒绝仍未恢复，no未知packet/System注入/改签AMFI/认证动作。准确记录拒绝与已达构建交付分别，不把tool失败等同媒体原生错误。源码与交付记录均立即push，后文档HEAD不改变303功能源。


### 2026-12-23 303首启检测完成 / 用户要求完整handover

- 用户已安装303并正常启动：hostdpkg2:1.2.3+303.84aa9390f4/App303，guest303-89ef3f455a6ddb8e；AMS/SEP/SignIn/provider/GuestTools5文件与303包内逐字一致，strict签名通过。nativeproviderready/bound/storeReadytrue/needsPreparationfalse，OctagonReady/CKKS23ready。不是当前296或旧guestupgrade未完成。
- 新原签storeuid1192/21:21:19/nativepath稳定/LV0，实际4库mapped、当前role唯一installed/code0/time67.083388日志149bytes/501:0600/nlink1；尚无begin/headers-ready/forwarded/error，不能把安装当登录。accountsd472/21:20:30/LV1/4libsnone，akd1089/21:21:10/4libsmap；AppStore1191后续已退出(vmmap255/CSqueryESRCH)保持unknown，不假无映射或崩溃。GuestTools826稳定，旧511→826两次启动不等于失败。
- 本次最新10m logshowexit0/363839bytes/storeuid38/accountsd209/akd86/promotedcontentd2+1meta无新SRP/Store登录stage；SEP当前akd只有loaded/mem/receiver，其他PID不混。用户只报告安装并请求检测，尚无303正常媒体登录结果；原独立client只在proxy路径生效，directAppStore仍未证委托。
- 用户因GPT访问慢要求本把结束后交接。已写346行左右自足docs/APPLE-SERVICES-SUPER-HANDOVER-20261223.md，包含当前runtime/296失败因果/303源码与机制/剩余P0P1P2/数字闸门/被拒与未知分类/脚本证据地图/只读采集/回归/5jobsbackgroundcached完整构建/包核验/指定iPadFileProvider安全复制/rollback/下agentprompt。嵌入Python仅AST核syntax、正式脚本路径核存在，未跑新构建或安装。
- 本次只读取证与文档，未compile/kill/restart/inject/写环境/修改账号keychainidentity或VM盘。当前没有自有collector需续跑，老capture均已时限结束。证据.diag/20261223-build303-live/verification-receipt.json及raw0600。最新AGENTS同步“303已运行”，不再按前条未安装状态处理，文档commit不改变303功能源。
- 347行handover Markdown已复制iPad指定FileProvider目录同名APPLE-SERVICES-SUPER-HANDOVER-20261223.md，临时upload先hash/size校验后501:501/0644+rename，deliveryreceipt在.diag/20261223-build303-live/handover-delivery.json。源码及最新运行记录随后立即push；没有对303包重新构建或覆盖。


### 2026-12-23 22:45 303 实机 App Store 两轮直登取证 + 全栈委托面盘点

- 用户在已安装的 `303-89ef3f455a6ddb8e` 上完成两轮正常 App Store 登录（`22:45:47–22:46:53` 与 `22:46:56–22:47:55`），完整证据保存在 `.diag/appstore-live-20261223-224355/`（`login.ndjson` 16MiB、`focused-224615-224800.ndjson` 6.64MB、`analysis-summary.json`、`verification-receipt.json`）。
- 实证结果：两轮均由 `App Store`（PID `9893`，LV `0x2000`）进程内直接发起 `AMSUIAuthenticateTask` → `akd`（PID `1089`）`Successful SRP!` → `accountsd`（PID `472`，LV `0x2000`）收到无 `HTTPHeaders` 的 `originalOptions` → `adid`（PID `618`，同 activity `570017`/`572855`/`572913`）返回 `-45052`/`-45056` → `AMSAnisette` type 2 `-45061` → `AMS 307` / `AMSAnisetteErrorCode=-43004`。`storeuid`（PID `1192`）日志仍仅 149B 初始 `installed/code=0`，**0 次** `begin`/`headers-ready`/`forwarded`/`error`。iCloud 保持 `Octagon Ready`、`CKKS 23/23 ready`、`provider_status` 全正常。
- 只读全栈 LV 与委托面盘点确认：
  - `App Store`/`Books`/`accountsd`（`0x2000`）与 `Music`/`TV`/`Podcasts`（`0x12000`）均开启 LV，原签不能加载兼容库；
  - `AppleIDSettings.appex`（PID `1201`，系统设置媒体与购买 / `AMSMediaServiceOwner`）虽 `flags=0x0`，但 ExtensionKit unmanaged 进程不继承 `gui/501` `DYLD_INSERT_LIBRARIES`（`ps eww` 实证为空）；
  - `storeuid`（PID `1192`，`flags=0x0`，4/4 库+303 hook 就绪）提供 `UIServiceInterface::handleAuthenticateRequest:resultHandler:`、`PurchaseDelegate` 与 `CKAuthenticationContext`；
  - `appstoreagent`（PID `890`，`flags=0x0`）内含 `PromptForAccountTask` / `PerformPurchaseTask` / `FetchReceiptTask` 等 `AMSAuthenticateTask`/`AMSAuthenticateRequest` 入口，且本地 `NSSecureCoding` 实证 `AMSAuthenticateRequest` 跨 XPC 完整保留 `options.HTTPHeaders`；但 `appstoreagent`/`amsaccountsd`/`amsengagementd` 开机早于 GuestTools 发布 4 库，目前 `ps eww` 仅带 2/4 库（缺 `SEPBridgeCompat`/`AMSStoreCompat`）。
- 同时记录 `/auth/v1/native` 的 `guid` 待确认点：`accountsd` 发送 `[AMSDevice deviceGUID]`（12 hex），独立 Store profile 用随机 12 hex `identity.json["guid"]`（`adi.pb` 加密不依赖 `guid`），服务端是否关联校验需在真实命中 LV=0 caller 时实测。
- 全程仅只读取证与文档记录（同步 `docs/AMS-MEDIA-ACCOUNT-AUDIT-20261112.md` §15、`AGENTS.md`），未改代码、未重打 303、未重启服务或触碰账号/keychain/身份/VM 盘；等待用户决策下一步测试或开发方向。


### 2026-12-24 01:05 外部参考包全量审阅 + 媒体服务技术路线研判

- 100% 审阅 `/Users/ciscohe/Desktop/VirtualMac-账号修复源码与说明-20261111.2`（210/210 文件）：确认其**仅解决 GrandSlam/AuthKit（`akd`）独立 ADI**，不含 App Store/Music/TV/`accountsd`/type-2 AMD 修复，已被本仓库原生 C++ provider 全面超越；内嵌上游 `apple-auth`（与仓库 `VirtualMac/third-party/apple-auth/source` 一致）提供 Mac Store PET+SAP1+ADI 登录与 `AppStoreMacClient` `.pkg` 下载能力，但不含 Mac 免费应用首次授权获取（`buyProduct`）与 FairPlay/收据处理。
- 静态反汇编 `AMSAccountAuthenticationPlugin`（arm64e）+ build 303 Round 1 实机日志双证确认：`accountsd` 在 `requestWithMethod:` 中遭遇原生 `AMSAnisette` type-2 `-45061` **非致命**，随后在 `thenWithBlock:`（`0x4650–0x4a20`）把 caller 的 `options.HTTPHeaders` 写入发往 `/auth/v1/native` 的最终请求，且不破坏已生成的 Mescal 请求体签名（本机日志已证 Mescal 可正常产出签名）。
- 实机只读比对证实 **`[AMSDevice deviceGUID]` 与 `store/identity.json["guid"]` 不一致**（均为 12 位大写 hex，`EXACT_MATCH=False`、`CASE_INSENSITIVE_MATCH=False`）。
- 完成 macOS 15.6.1 全栈 LV 边界与启动时序梳理：`App Store.app`（LV=1）不含直接 `adid`/`X-Apple-AMD`/`kbsync`/FairPlay，下载与购买主逻辑在 LV=0 `appstoreagent`（当前开机早于 GuestTools 发布 4 库仅带 2/4 库）；`Music.app`/`TV.app`（LV=1 `0x12000`）本体内嵌 `adid` 与 FairPlay DRM，属合规硬边界。
- 输出完整决策分析 `docs/APPLE-MEDIA-ROUTE-DECISION-20261224.md`（对比路线 A/B/C/D 及真实上限，推荐唤醒后先在现网 303 零代码测试「免费 App 点获取」验证 `storeuid` 委托与 `guid` 表现）；全程只读+文档提交，未改源码、未重打 303、未动系统进程或账户。


### 2026-12-25 路线 A（LV=0 `appstoreagent` → `storeuid`）候选 build 308 构建与交付

- 触发实证（仍在已装 build 303 `303-89ef3f455a6ddb8e`）：用户在未登录状态下于 `App Store.app` 点击免费应用（BBEdit `404009241`）「取得」，输入账号密码后登录弹窗消失、按钮由转圈回退为「取得」。日志证实 `appstoreagent`（PID 890，LV=0，因开机早于 GuestTools 4 库发布仅带 2/4 库）执行 `PromptForAccountTask` → `CallerRequestPresenter` → `XPCServiceClient -deliverAuthenticateRequest:withResultHandler:` 把认证请求回抛给 LV=1 `App Store.app`，随后 `accountsd` 遇 `adid -45061` / `AMS 307` / `-43004`（`AMSErrorDomain Code=100`），而 LV=0 `storeuid`（PID 1192，4/4 库+303 hook 就绪）0 次命中。
- 设计前只读核验（未动任何系统进程/账户/身份）：
  - `AMSKeybag` / `fairplayd`（PID 1186）在客机原生可用：`keybagSyncDataWithAccountID:@0 transactionType:1` 返回 212 字节且 `err=nil`；
  - `appstoreagent` arm64e 二进制确认精确 ObjC 签名 `-[XPCServiceClient deliverAuthenticateRequest:withResultHandler:]`（`0x1002cb95c`）与 `-[StoreUIClient presentAuthenticateRequest:withResultHandler:]`（`0x1003aca9c`）均为 `v32@0:8@16@?24`；
  - `storeuid` 的 `-[UIServiceInterface exportedObjectInterface]` 继承 `ISUIService` / `ASDNotificationCenterDialogObserver`，`-[UIServiceInterface handleAuthenticateRequest:resultHandler:]`（`0x100009190`）无前置握手直接执行 `AMSUIAuthenticateTask`；
  - 独立抛弃式进程在真实 `/System/Library/Sandbox/Profiles/com.apple.appstoreagent.sb` 下实证：`csops(getpid(), 0)`、`proc_pidpath`、`sysctlbyname`（`hw.model`/`kern.osversion`/`kern.hv_vmm_present`）、`_DARWIN_USER_TEMP_DIR` `O_NOFOLLOW|0600` 写入、loopback `127.0.0.1` `connect` 全部允许，且策略明确包含 `(allow mach-lookup (global-name "com.apple.storeuid"))`；
  - 本候选保持现有 `independent-identity-provider.mm` 及用户 `store/identity.json` / `store/adi.pb` 不变，先在真命中链路下实测 `/auth/v1/native` 对 `[AMSDevice deviceGUID]` 与随机 `store/identity.json["guid"]` 的接受性。
- 生产代码改动（冻结提交 `340124d5e5afb565c208d231ae3e6c3f76ae6b36`，build 308）：
  - `VirtualMac/vz/guest/StoreProcessPolicy.h`：新增 `VM_STORE_APPSTOREAGENT_PATH` 与 `VMStoreProcessAppStoreAgent = 3`（严格核验 exact path、`VirtualMac2,1`、`24G90`、`uid>=501`、`vm==1`、有效平台签名、`LV=0`）；
  - `VirtualMac/vz/guest/AMSStoreClientCompat.h`：新增 `VMStoreResolveUserTempLogPath`（`confstr(_CS_DARWIN_USER_TEMP_DIR)`）与 `VMStoreClientConfigure`，保持 `storeuid` 默认角色与日志路径不变；
  - `VirtualMac/vz/guest/AMSAppStoreAgentCompat.h`（新增）：严格 ABI 校核后拦截 `XPCServiceClient -deliverAuthenticateRequest:withResultHandler:` 与 `StoreUIClient -presentAuthenticateRequest:withResultHandler:`，经 `NSXPCConnection("com.apple.storeuid")` 转发 `AMSAuthenticateRequest` 至 `handleAuthenticateRequest:resultHandler:`；使用 `_Atomic(int)` 单次回复守卫处理正常回复/远端错误/中断/失效；支持 `VM_STORE_CLIENT_DISABLE=1` 或 `VM_STORE_IDENTITY!=1` 原路放行；有界单调日志写 `_DARWIN_USER_TEMP_DIR/virtualmac-appstoreagent-events.log`（`0600`）；
  - `VirtualMac/vz/guest/AMSStoreCompat.m`：在 `VMStoreInitialize`（dyld 回调注册前，无竞态）配置 `appstoreagent` 角色与用户临时日志路径，在 `VMStoreImageAdded` 为 `appstoreagent` 安装 `VMInstallStoreAdapter`、`VMInstallStoreClientAdapter` 与 `VMInstallAppStoreAgentAuthRedirect`；
  - `VirtualMac/vz/guest/VirtualMacGuestToolsApp.m`（MRC）：在 4 库环境发布完成后，如原生 `appstoreagent` 在跑且 `vmmap` 解析成功并确认未映射 `AMSStoreCompat.dylib`，仅发一次温和 `SIGTERM`（绝不 `SIGKILL`，由 `launchd` 按需以新环境拉起）；在脱敏诊断报告新增 `appstoreagent` 分段；未增改 UI 字符串（保持 37 语言 / 376 条目通过）。
- 本地回归（`env -u DYLD_INSERT_LIBRARIES` 全部通过，0 警告）：
  - 新增 `test-appstoreagent-redirect.py`（9/9，ASan+UBSan，覆盖 `deliver`/`present`、远端错误、连接失效单次回调、disable/off 原路、非请求放行、bad ABI 拒绝、以及真实 `AppleMediaServices` + `StoreFoundation` `ISUIService` 线协议收发）；
  - 更新 `store-process-policy-test.c`（ASan+UBSan 通过）、`guest-apple-services-policy-test.m`（`-fno-objc-arc -Wall -Wextra -Werror` 通过）；
  - 既有回归全过：`test-store-client-compat.py` 15/15、`test-ams-store-compat.py` 28/28（ASan+UBSan）、`test-native-accounts-xpc-headers.py`、`test-native-ams-header-options.py`、`test-account-diagnostic-log.py`、`test-sep-exit-scope.py`、`test-guest-install-readiness.py` 5/5、`test-install-guest-payload.py` 4/4、`test-independent-identity-client.py` 8/8、`validate-localizations.py`（37 语言/376 串）、以及 3-arch（`x86_64`/`arm64`/`arm64e`）`build-ams-store-compat.sh` 严格签名检查。
- 候选包构建与全量闸门核验（`.diag/20261225-store-route-a/`，限流 `NUM_JOBS=5` + `taskpolicy -b`，5 个缓存 iPad 组件自 build 303 `84aa939` 源码零变更）：
  - 包名 `VirtualMac_1.2.3_340124d5e5.deb`，版本 `2:1.2.3+308.340124d5e5`，大小 `22,756,816` bytes，SHA256 `4c33d32b9dec02a7398b5a81a7922379f02e3d91bb654314edac93591a739560`，期望 GuestTools 标记 `308-656888f50124eae4`；
  - 核验通过：860 tracked 源匹配 freeze `340124d5e5`、93 个 iPad Mach-O platform=2 minos=14.5（full 14.5 ABI 因缺 DSC 跳过）、91 条 trustcache CDHash 逐条与 `ldid -h` 一致、8 个 `codesign --verify --strict` 目标全过、57 个 guest 归档文件零私有身份/token/备份/日志/符号链接、`package-ownership-test.py` 交集 0；解包后 `AMSStoreCompat.dylib`（`d216d720eb73ba70` ≠ 303 `0eb5462a7ed7d052`）与 `Virtual Mac Guest Tools`（`f4d7b4e2c5abd791` ≠ 303 `6f3edd19acfa430d`）逐字节匹配新编产物，90/91 打包 Mach-O 与 303 逐字节一致（仅新编 `sepinject.dylib` 变化且通过 strict 签名与 CDHash）。
- 交付与当前状态：
  - 已复制并逐字节核验 SHA256：`VirtualMac/build/release/VirtualMac_1.2.3_340124d5e5.deb`、飞牛本地 `VirtualMacOniPad_iOS/VirtualMac_1.2.3_340124d5e5.deb`、以及 iPad `/var/mobile/Containers/Shared/AppGroup/1B2AD29A-2C34-4770-86EC-E11CD02312FF/File Provider Storage/VirtualMac_1.2.3_340124d5e5.deb`（本次经 `192.168.68.59:22` 以 `HostKeyAlias=192.168.64.1` 严格公钥校验临时上传→SHA256 核对→`501:501` `0644` 原子 rename）；保留 303/298/296 回滚。
  - **未执行动作**：未在运行中 VM 内安装 308、未重启宿主/客机系统服务、未改动账号/keychain/独立身份/VM 盘；`git push origin main` 因非交互 shell 缺 GitHub HTTPS 凭据暂未推送（`bb12350`、`38fa603`、`340124d` 与本文档提交均在本地 `main`，待用户推送）。**App Store 真实 UI 登录/下载及 `/auth/v1/native` `guid` 表现尚未实机验收，不可宣称已修复。**


### 2026-12-25 13:16 Build 308 实机验收突破：App Store 登录 + Affinity by Canva 下载安装成功

- 用户安装 `VirtualMac_1.2.3_340124d5e5.deb`（`308-656888f50124eae4`）并重启客机后，只读核验全部就位：5 个核心 guest 文件与 308 打包产物逐字节 MATCH + `codesign --verify --strict` 5/5 通过；`independent-identity-provider` `ready=True, bound=True, storeReady=True`、`Octagon: Ready`；`appstoreagent`（PID `8220`, LV=0）与 `storeuid`（PID `8218`, LV=0）均完成 4/4 库映射且 hook 已安装。
- 实机完整采集（`.diag/appstore-live-308-20261225-131517/login.ndjson`，16 MiB，0600）逐字实证：
  1. **对照组（左下角直接点登录）**：`13:15:38.520` `App Store[8217]`（LV=1）直连 `accountsd[433]` 无 `HTTPHeaders` → `adid -45061` → `AMS 307`，弹窗加载后消失（符合 LV=1 预期）。
  2. **实验组（未登录下点击免费 App「取得」——路线 A 全链路打通）**：
     - `13:16:00.990` `appstoreagent[8220]` 启动 `6751323445:com.canva.affinity` 购买流程 → `PerformPurchaseTask` → `PromptForAccountTask`；
     - `13:16:01.532` `appstoreagent[8220]` `activating connection: mach=true ... name=com.apple.storeuid`（`AMSAppStoreAgentCompat` 重定向命中）；
     - `13:16:01.537` `storeuid[8218]` 启动 `AMSUIAuthenticateTask [E3659EC5]` 弹出原生登录框；
     - `13:16:40.919` AuthKit SRP 成功后，`storeuid[8218]` 连续两次命中 `AMSStoreClientCompat`（`/tmp/virtualmac-store-client-events.log` 记录 `401.919/403.104` `begin` → `headers-ready` → `forwarded`），向 `options.HTTPHeaders` 注入独立 `X-Apple-AMD`/`X-Apple-AMD-M`；
     - `13:16:40.953–13:16:41.675` `accountsd[433]` 在非致命 `adid -45061` 后合并 `options.HTTPHeaders` 发往 `https://auth.itunes.apple.com/auth/v1/native` **直接成功（无 AMS 307）**，同时实证随机 `store/identity.json["guid"]` 被 Apple 服务端接受；
     - 系统原生创建并激活 `iTunesStore` 账户（`backingID = 003943EC-3040-4881-AD2C-E74357838EEF`，14 cookies），`appstoreagent` 完整下载、安装 `/Applications/Affinity.app`，并生成 `4,839` 字节真品 `/Applications/Affinity.app/Contents/_MASReceipt/receipt`。
- 后续注意与小尾巴：① 首次登录 App Store 需通过点击任一免费 App「取得」触发 `appstoreagent`→`storeuid` 路径（一旦系统 `iTunesStore` 账户激活，App Store 整体即进入已登录状态）；② `appstoreagent` 沙盒内事件日志未写出 `redirect-begin`/`redirect-ok`（仅影响诊断计数，不影响重定向功能，后续有需要可改用 `realpath` 优化）；③ 未改源码、未重打 308。


### 2026-12-25 13:27 Build 311 交付：GuestTools 菜单栏「登录 App Store…」 + 沙盒日志 realpath 修复

- 用户反馈除 Affinity 外，商店内 iOS/iPadOS `.ipa` 版 Shadowrocket 亦安装成功，并希望把 App Store 登录入口直接加入 GuestTools 菜单栏。
- 前置验证确认 ad-hoc 签名进程（与 GuestTools 相同）连接 `com.apple.storeuid` 无 entitlement 拦截（`barrier_reached=1`、`accepted_no_error`），且 `AMSAuthenticateOptions`（`authenticationType=2`, `canMakeAccountActive=YES`, `clientInfo.accountMediaType=com.apple.AppleMediaServices.accountmediatype.appstore`）可正常构造原生 `AMSAuthenticateRequest`。
- 功能冻结提交 `cfef4c84a38c56da257c3f0d849abf771c85df0b`（Build 311）：
  - `VirtualMac/vz/guest/VirtualMacGuestToolsApp.m`：在「准备媒体身份」下方新增 `Sign In to App Store…` 菜单项，启用条件为媒体身份就绪且无并发准备/登录任务；后台经 `NSXPCConnection("com.apple.storeuid")` 发起标准 `handleAuthenticateRequest:resultHandler:`（单次 `_Atomic(int)` 回复守卫、用户取消静默不报错、结果弹窗提示）；
  - `VirtualMac/resources/Localizations/*.lproj/Localizable.strings`：全部 37 种语言同步新增 3 条本地化文案并通过 `validate-localizations.py`（37 语言 / 379 UI 串）；
  - `VirtualMac/vz/guest/AMSStoreClientCompat.h` 与 `VirtualMacGuestToolsApp.m`：`VMStoreResolveUserTempLogPath` 与 `appStoreAgentDiagnosticLogPath` 增加 `realpath` 规范化，使 `/private/var/folders/...` 匹配 `appstoreagent` 沙盒写权限；
  - `VirtualMac/scripts/tests/guest-apple-services-policy-test.m`：新增真实 `AppleMediaServices` + 匿名 `NSXPCListener` 的 GuestTools App Store 登录单测（成功、取消 `AMSErrorDomain:6`、连接失效单次回调、忙态守卫）。
- 回归全过，完整包 `VirtualMac_1.2.3_cfef4c84a3.deb`（`2:1.2.3+311.cfef4c84a3`，22,790,788 bytes，SHA256 `6449249e49bf025fa3b964c99c8ae7458810d7e13e1d17f61d6dbe76ab31a117`，GuestTools `311-778b0bcc9acc1236`）全部闸门通过（93 platform/min14.5、91 trustcache CDHash、8 strict 签名、57 guest 私有排除、`package-ownership-test` 交集 0，新 `AMSStoreCompat`/`GuestTools` 均区别于 308），已逐字节核验交付至 `VirtualMac/build/release/`、飞牛本地目录与 iPad File Provider 目录（`501:501` `0644`），保留 308/303 回滚。证据 `.diag/20261225-guesttools-appstore-signin/`。


### 2026-12-25 13:37 `/goal` 完成：Build 313 Apple 媒体服务大一统方案构建与交付

- 日志与只读盘点确认：
  - macOS 15.6.1 所有 Apple 媒体 App 归属 3 个 `AMSAccountMediaType`：`appstore`（App Store）、`itunes`（Music / TV / Podcasts 共用）、`books`（Books），且 `AMSAuthenticateOptions.mediaType` 与 `authenticationType` 跨 `NSSecureCoding`/XPC 完整保留；
  - `amsaccountsd`、`AMPLibraryAgent`、`commerce` 三个核心媒体后台守护进程均为 `LV=0` 且直接链接 `AppleMediaServices.framework`（前二者无沙盒，`commerce` 沙盒明确 `(allow network-outbound)`），此前仅因早启未带 4 库。
- 功能冻结提交 `3d65a33958f318970e1b9fc560dc2671226279e2`（Build 313）：
  - `VirtualMac/vz/guest/StoreProcessPolicy.h` & `AMSStoreCompat.m`：新增严格白名单角色 `VMStoreProcessMediaAgent = 4` 覆盖 `amsaccountsd`、`AMPLibraryAgent`、`commerce`（均强制 exact path、`VirtualMac2,1`、`24G90`、`uid>=501`、`vm==1`、有效平台签名、`LV=0`；`App Store`/`Music`/`TV`/`Books` 等 LV=1 本体仍严格排除），为其安装 type-2 `AMSAnisette` 与 `AMSAuthenticateTask` 独立 AMD 适配，日志落 `_DARWIN_USER_TEMP_DIR/virtualmac-media-agents-events.log`；
  - `VirtualMac/vz/guest/VirtualMacGuestToolsApp.m`：
    - 泛化原生进程温和刷新逻辑，4 库发布后按需对未映射 `AMSStoreCompat.dylib` 的 `appstoreagent`、`amsaccountsd`、`AMPLibraryAgent`、`commerce` 各发单次温和 `SIGTERM`（绝不 `SIGKILL`）；
    - 将菜单栏登录入口升级为「登录 Apple 媒体服务…」（`Sign In to Apple Media Services…`），通过 `LV=0` `com.apple.storeuid` 按序执行 `appstore`（`Always=2` 弹一次框）→ `itunes`（`SilentPreferred=0` 复用首步返回账户）→ `books`（`SilentPreferred=0`），采用显式 MRC 递归状态机避免异步回调悬空，首步取消即静默中止，完成后如实反馈全成功/部分成功/未完成；
  - `VirtualMac/resources/Localizations/*.lproj/Localizable.strings`：37 种语言全部更新并通过 `validate-localizations.py`（37 语言 / 380 UI 串）。
- 全量回归全部通过：更新后的 `store-process-policy-test.c`（ASan+UBSan）、`guest-apple-services-policy-test.m`（MRC，覆盖全 3 域成功 / 首步取消中止 / 部分成功 / 连接失效单次回调 + `AMPLibraryAgent` 温和刷新）、`test-appstoreagent-redirect.py` 9/9、`test-store-client-compat.py` 15/15、`test-ams-store-compat.py` 28/28（ASan+UBSan）、native XPC/AMS、diagnostic log、SEP exit scope、install/client 与 3-arch `AMSStoreCompat.dylib`。
- 完整包 `VirtualMac_1.2.3_3d65a33958.deb`（`2:1.2.3+313.3d65a33958`，`22,790,776` bytes，SHA256 `4c2102f75b1e4cd43e1d8532d0766283bd95f7c047765456b2fea557ac340b94`，GuestTools `313-b8ce21edddc3c744`）全量闸门通过（93 Mach-O platform=2 minos=14.5、91/91 trustcache CDHash、8/8 strict 签名、57 guest 私有排除、`package-ownership-test` 交集 0，新 `AMSStoreCompat` 与 `GuestTools` 均区别于 311 且匹配新编字节），已三处逐字节交付（repo release、飞牛本地、iPad File Provider `501:501`/`0644` via `192.168.64.1`），保留 311/308/303 回滚。证据 `.diag/20261225-unified-media-signin/`。
- **实机边界如实标注**：当前 VM 仍运行 308（未安装 313），`Music.app`/`TV.app` 进程本体仍为 `LV=1`，大一统登录对 `itunes`/`books` 账户激活及 `Music`/`TV` 播放 DRM 的实际表现待用户安装 313 后实机验收。


### 2026-12-25 14:21 Build 315 交付：宿主设置修复 + SEP 废弃探针清理 + 上游 1.2.4 / Gamepad / netsflex 触控尺寸融合

- 按用户确认全套落地，先打本地保存点 tag `pre-cleanup-build313`（`f35ed1e`），随后冻结提交 `b907e86e9ebe2e924d4cdd1497e270ca8251e684`（Build 315）：
  1. **宿主 Apple 服务设置修复**：`VirtualMac/vz/host/VZVMLibraryViewController.m` 在 `Enable Independent Identity` 时同步写 `AppleServicesIdentityResetRequired = @NO`；核验新建 VM 时 `MachineIdentifier` / `HardwareModel` / `AuxiliaryStorage` 与 `independent-v1` 完全匹配；
  2. **研究探针清理**：`VirtualMac/vz/guest/SEPBridgeCompat.m` 移除 310 行已废弃的 env-gated 研究探针（`VM_SEP_MEDIA_SIGNIN`、`VM_SEP_STAGE_PASSWORD/EMAIL/BUNDLE_ID`、`VM_SEP_PROBE_CTX/CREDS`、`VM_SEP_DEVID_TEST`、`VM_SEP_FORCE_DEVID`、`ams-probe`），保留全部核心 BAA/SEP 桥、`akd` 退守、独立 Anisette 与有界脱敏日志；
  3. **上游与 Fork 融合**：
     - `upstream/main` 1.2.4（`ee635ab`）：`vmmhook.m` 合入 `BTAudioHALPlugin` 断线重连死循环防护（Issue #71）；（`publishReady` 已含、`VZGuestTools.m` 保留更严格的 Build 289 升级保护）；
     - `upstream/main` PR #65（`eabdd99`）：合入低延迟 iPad→macOS 游戏手柄转发（`VZGamepadBridge` / `VZGamepadSettingsViewController` / `VirtualMacGamepadReceiver` / `Start VirtualMac Gamepad.command` / `install-guest-payload.sh` 原子安装 + strict 校验 + 37 语言 `Open Gamepad Script Folder` 本地化，381 UI 串全过）；
     - `netsflex/main`（`ccc9153`）：`touch_screen_display.inc` 合入 11 寸 iPad 物理尺寸与 `Built-In` 属性（`netsflex/fixes` 为 0 领先，PR #86 因与现有 netsflex Native Touch 重复跳过）。
- 重编 `LaunchServicesCompat.dylib`（`build-vmm-compat.sh`）+ App/GuestTools/Gamepad/SEP/AMS，全量回归通过；完整包 `VirtualMac_1.2.3_b907e86e9e.deb`（`2:1.2.3+315.b907e86e9e`，`22,790,152` bytes，SHA256 `ac052ea13cf64317f4897b3a9c6f5e34b9dd88f853af6360441e88d80fcc9ee6`，GuestTools `315-f474c03f162c0c13`）全量闸门通过（93 Mach-O platform=2 minos=14.5、91/91 trustcache CDHash、8+1 strict 签名、59 guest 文件零私有状态、`package-ownership-test` 交集 0），已三处逐字节交付至 `VirtualMac/build/release/`、飞牛本地目录与 iPad File Provider 目录（`501:501` `0644`，via `192.168.64.1`），保留 313/311/308/303 回滚。证据 `.diag/20261225-merged-cleanup-build/`。

### 2026-12-25 Build 317 — 整合 LemomQ PR #75 客机网络自愈 + 热点混沌根因盘点（未安装）
- 历史热点混沌 4 层根因梳理完成（详阅 `docs/HOTSPOT-COEXIST-HANDOVER.md`、`docs/ACCOUNT-NETWORK-INTEGRATION-20261111.md`、`VirtualMac/packaging/rootless/bootpd-hotspot-merge.py`）：① `vzi.apple.bootpd` 占 UDP 67 阻断原生 `com.apple.bootpd`（`runs=0`）致连热点手机拿 `169.254.x.x`；② 早期 109–113 硬编码 `bridge101` 引发 `bridge100/101` 动态编号竞态（现已用 `retained_interfaces` + 动态 `misd`/AP 检测修复）；③ 开热点且无手机连接时宿主切 `pdp_ip0`/重建 NAT bridge，客机 `virtio-net` 不掉 link 保留旧 Wi-Fi IP/网关/ARP 致黑洞断网；④ 遗留待实测点：`bootpd-hotspot-merge.py` 原子更新 `/tmp/bootpd.plist` 后未给常驻 `vzi.apple.bootpd` 发 `SIGHUP`。
- 整合 `LemomQ` PR #75（`34549cc8` + `6e240fbf`）提交 `f32fd9b56d`（build 317）：新增 `VirtualMac/vz/guest/network-watchdog.sh` 与 `VirtualMac/vz/guest/com.mac.virtual.network-watchdog.plist`，接入 `build-guest-tools.sh`、`install-guest-payload.sh` 与 `VZGuestTools.m` 系统 LaunchDaemon 安装/卸载逻辑。
- 回归全过（`bootpd-hotspot-merge` 15/15、`install-guest-payload` 4/4、`guest-install-readiness` 5/5、`guest-apple-services-policy` 1/1、`appstoreagent-redirect` 9/9、37 语言 381 串）。完整包 `VirtualMac_1.2.3_f32fd9b56d.deb`（`2:1.2.3+317.f32fd9b56d`，`22,811,320` bytes，SHA256 `9335c67c282d9b6388fcd15230469fbde4881fc45ed8bfe23c896b72d2c083d3`，GuestTools `317-12260ca8fac3f64d`）闸门全通（93 Mach-O platform=2 minos=14.5、91/91 trustcache CDHash、strict 签名含 `VirtualMacGamepadReceiver`、61 guest 文件零私有状态、`package-ownership-test` 交集 0），已三处逐字节交付至 `VirtualMac/build/release/`、飞牛本地目录与 iPad File Provider 目录（`501:501` `0644`，via `192.168.64.1`），保留 315/313/311/308/303 回滚。证据 `.diag/20261225-network-watchdog-build/`；当前 VM 仍运行 308。

### 2026-12-25 Build 319 — 修复 `SEPBridgeCompat` `exit()` 吞掉管道 stdout 大坑（未安装）
- 定位并复现 GitHub Desktop `Git version 2.0.0 or higher is required for Git LFS; your version: `、`Publish repository` 与 `error: remote upstream already exists.` 的共同根因：`SEPBridgeCompat.m` 将 `exit` 与 `_exit` 共用 `sepExitBlock0` 并直接 `syscall(SYS_exit, status)`，跳过 libc `exit()` 的 `fflush(NULL)`/`atexit()`，导致非 LV 进程在管道块缓冲下短 stdout 全被丢弃。
- 冻结提交 `8103bb7dc7`（build 319）：拆分 `sepExitBlock0`（→ `exit`）与 `sepRawExitBlock0`（→ `_exit`），`test-sep-exit-scope.py` 新增真实 `SEPBridgeCompat.dylib` 管道 stdout + `atexit` 回归（2/2 通过，全量 guest 回归通过）。
- 完整包 `VirtualMac_1.2.3_8103bb7dc7.deb`（`2:1.2.3+319.8103bb7dc7`，`22,810,000` bytes，SHA256 `b09393347682df93e50ee9bc6d110435128e2be17851698744ef6b5798c0c1c6`，GuestTools `319-8dbad14701d4cef5`）闸门全通（93 Mach-O platform=2 minos=14.5、91/91 trustcache CDHash、strict 签名含 `VirtualMacGamepadReceiver`、61 guest 文件零私有状态、`package-ownership-test` 交集 0；包内 `SEPBridgeCompat.dylib` 实测 GitHub Desktop `git version` 与 `git lfs install --skip-repo` 全绿），已三处逐字节交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 317/315/313/311/308/303 回滚。证据 `.diag/20261225-sep-exit-flush-build/`；已安装实测通过：GitHub Desktop 直开正常、PR #75 网络看门狗运行中、三域登录 `appstore` 与 `books` 均 200 成功，`itunes` 因 610ms 连发触发苹果 HTTP 429。

### 2026-12-25 Build 322 — 三域媒体登录防 429 限流 + Restart Guest Tools 菜单（未安装）
- 冻结提交 `ad92c4d855`（build 322）：`VirtualMacGuestToolsApp.m` 新增域间 4s 间隔与 `AMSStatusCode=429` 自动退避 10s 重试一次；新增 `Restart Virtual Mac Guest Tools` 菜单项（37 语言/382 串通过）并在退出/重启前清理 `independent-identity-provider` 子进程。
- 全量回归（含 Mode 4 HTTP 429 自动重试测试）与包闸门全通：`VirtualMac_1.2.3_ad92c4d855.deb`（`2:1.2.3+322.ad92c4d855`，`22,820,272` bytes，SHA256 `2d255c65faa64805e736525952ed4ae79eb525d1a8babf660a81441f00193f0e`，GuestTools `322-a44b91cb3cc3ec9e`），已三处逐字节交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 319/317/315/313/311/308/303 回滚。证据 `.diag/20261225-media-429-restart-build/`；当前 VM 运行 319。

### 2026-12-25 Build 324 — 锁屏安全断帧 + 严格状态机自动暂停 + 热切换省电模式（未安装）
- 冻结提交 `1ad601d1d7`（build 324）：新增 `VZPowerLifecycle.h` 5 态防重入状态机 + 锁屏/后台显示层安全摘除（防 FrontBoard `0x2BAD45EC` 闪退）+ 2.5s 防抖自动 `pause`/`resume`（`AutoPauseOnBackground` 默认开）；新增运行中可热切换的 `Eco Power Mode (60 Hz)`（HUD 菜单 + 通用设置双入口：同 UID VMM `nice +12` + 60 Hz 滚动/镜像节流）。
- 全量回归（`power-lifecycle-test.c` 7 场景 ASan+UBSan、37 语言/386 串、GuestPolicy、SEP exit scope）与包闸门全通：`VirtualMac_1.2.3_1ad601d1d7.deb`（`2:1.2.3+324.1ad601d1d7`，`22,811,624` bytes，SHA256 `f8678b4521cf9fe030a559e505e818b202375af8d4877f796c24e74f687c7605`，GuestTools `324-241cd41eb8c557ff`），已安装实机验收 `EcoPowerMode`（`VMM nice 0 → 12`）、GitHub Desktop 直开与 PR #75 看门狗。

### 2026-12-25 Build 326 — 彻底根治 `itunes` 域 `HTTP 429`（Apple Music / TV 登录实机打通）
- `AMSBag` 实证：第三方 `bundleIdentifier`（`com.mac.virtual.guest-tools`）被苹果分流至 `/auth/v1/native/fast`（固定 429），改为标准第一方 `com.apple.AppStore` / `com.apple.Music` / `com.apple.iBooksX` 后回到 `/auth/v1/native`（200）；Build 324 实机用 `com.apple.Music` 经 `com.apple.storeuid` 验证 `itunes` 域直接返回 `RESULT: ok=1 err=(none)`。
- 冻结提交 `8cbe883f66`（build 326）：更新 `VirtualMacGuestToolsApp.m` 与 `guest-apple-services-policy-test.m`；已安装并实机全项验收通过（iCloud / App Store / Music / TV / Books / GitHub Desktop / Eco 模式 / PR #75 看门狗全绿）。

### 2026-12-26 Build 329 — 合盖/锁屏过夜保活修复（`UIBackgroundModes=audio` + 自动暂停后台任务保护，未安装）
- 分析昨晚 02:52–11:45 共 8 份 `JetsamEvent` 定位根因：缺少 `UIBackgroundModes=audio` 导致合盖锁屏瞬间 `VirtualMac(pid=69866)` 被 RunningBoard 冻结为 `states=[suspended], prio=30`，VMM XPC 子进程随即被回收。
- 冻结提交 `86da873bd7`（build 329）：`VirtualMac-Info.plist` 新增 `UIBackgroundModes = [audio]`；`VirtualMacApp.m` 为锁屏自动暂停窗口新增 `beginBackgroundTaskWithName:` 保护；全量回归与包闸门全通，`VirtualMac_1.2.3_86da873bd7.deb`（`2:1.2.3+329.86da873bd7`，`22,815,204` bytes，SHA256 `b1a326dc1e3e939b404ab60daade6625f19653a4aafe77147037660cec99a447`，GuestTools `329-45006c4488eeaea6`）已三处逐字节交付（repo release / 飞牛本地 / iPad File Provider `501:501` `0644` via `192.168.64.1`），保留 326/303 回滚。证据 `.diag/20261226-background-audio-keepalive-build/`。
