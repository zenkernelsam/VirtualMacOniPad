# 外部参考包文档归档（`VirtualMac-账号修复源码与说明-20261111.2`）

> **SSOT 状态**：**历史外部参考归档（只读快照）**。当前唯一权威实现与运行时事实以本仓库 `main` 分支源码及 [AGENTS.md](../../../AGENTS.md) / [APPLE-MEDIA-ROUTE-DECISION-20261224.md](../../APPLE-MEDIA-ROUTE-DECISION-20261224.md) 为准。

## 归档范围与去重原则

本目录完整保留外部参考包 `VirtualMac-账号修复源码与说明-20261111.2` 中**非重复**的文档与校验记录（不含预编译二进制与私有状态）：

| 文件 | 说明 |
|---|---|
| `README-账号修复总结.md` | 外部参考包总说明（独立 GS/`akd` ADI 路线） |
| `SHA256SUMS.txt` | 原参考包 210 项文件完整 SHA256 清单 |
| `说明与验证/独立账号插件安装说明.md` | 独立插件安装与校验步骤 |
| `说明与验证/原包依赖.json` | 原包依赖关系记录 |
| `说明与验证/源码重建验证.json` | 源码重建校验记录 |
| `说明与验证/独立账号插件校验结果.json` | 独立插件校验输出 |
| `说明与验证/组件测试.json` | 组件测试结果 |
| `说明与验证/首次真实重启验证.json` | 首次真实重启验证记录 |

### 已在仓库内存在、不重复复制的部分

- 上游 `apple-auth`（commit `98c862f7bebc8283a9b87f1578e703f0765dc81d`）的 `README.md`、`THIRD_PARTY_NOTICES.md`、`LICENSES/` 与 `docs/*.md` 已在 [VirtualMac/third-party/apple-auth/source/](../../../VirtualMac/third-party/apple-auth/source/) 单份维护，不在此处重复存放。
- 预编译二进制（`libprobe.dylib`、`archive_probe`）不入库。

## 审阅结论摘要

- 该参考包仅覆盖 GS/`akd` 独立 ADI 机制，不包含 App Store / Music / TV / `accountsd` / type-2 媒体服务修复，已被本仓库原生 C++ provider 与 Build 308→319 路线超越（详阅 [APPLE-MEDIA-ROUTE-DECISION-20261224.md](../../APPLE-MEDIA-ROUTE-DECISION-20261224.md)）。
