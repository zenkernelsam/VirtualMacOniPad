# VirtualMac 账号修复独立备份

日期：2026-11-11；版本：20261111.2。

## 修复了什么

原桥接复用了 iPad 的 Anisette 机器身份，两个系统登录同一 Apple 账户时出现 Octagon duplicateMachineID 信任冲突，表现为轮流要求更新账户设置、输入设备密码。此次为 macOS 配置独立 ADI 身份，保留原设备签名和其他桥接功能。

## 实现

- guest_vsock_broker：A/H 请求由虚拟机本地认证组件处理，其他桥接通道沿用原实现。
- native_anisette_27.dylib：衔接 AuthKit 原生数据请求，并使 MID、OTP、路由和设备标识字段保持一致。
- IndependentIdentity：调用 apple-auth SDK；首次使用通过 Apple HTTPS 服务初始化，之后读取持久化身份，认证失败不会退回 iPad 身份。
- 状态保存在用户目录 `~/Library/Application Support/VirtualMacIndependentIdentity/vm-state-a`，插件重装保留它。状态不完整时停止认证，不自动删除或更换身份。

## 已验证与限制

双端 Octagon Ready、CloudKit 凭据有效，23 个 CKKS 状态 ready。一次真实 macOS 重启后双方正常，用户确认无验证弹窗。本次包内代码另通过全新初始化、身份稳定、旧身份保留和缺失状态拒绝测试。最终 deb 的签名、信任缓存和改动范围已校验；新 deb 尚未在 iPad 上完整重装验证。

仅在当前 macOS 15.6.1 / 24G90 arm64 环境验证。使用了私有 AuthKit 接口，系统升级后需要重新核查。不能保证苹果今后不要求正常账户验证。新系统首次登录仍可能需要验证。

## 备份内容

`源码/桥接组件` 是实际修复源码；`组件` 是已整合的二进制及 Python 运行代码；`上游源码` 和 `构建依赖` 保留对应 SDK 源码、静态库、头文件和许可；`说明与验证` 保存安装说明和验证结果。

本包只备份账号修复，不包含整套插件、AirDrop 修改、Python 解释器或原来缺失源码的设备路由组件。运行需原 VirtualMac 插件中的 Guest Tools、现有设备路由组件及 NativeAirDrop/Python。原插件 deb 文件的名称与 SHA256 见校验清单。

本包没有个人身份文件、密码、验证码、Apple 令牌或原始账户日志。它是修复方案与代码备份，不能作为 Apple 账户登录凭据备份。请保留当前虚拟机磁盘和用户目录，以保留现有登录状态。

## 重建与还原

在 macOS 安装 Xcode Command Line Tools 后运行 `构建组件.sh` 可编译核心组件到 `重建产物`，不会安装或改变当前账号。已签名交付组件在 `组件` 中。

`源码/原始打包脚本` 为本次打包过程的原始记录，依赖原工作区路径及原始 deb，不是独立的一键安装脚本；重新打包需按新目录调整路径，并重签客户机 app、宿主 app，更新宿主 trustcache 和版本。不要直接替换插件而遗漏这些步骤。

安装整合 deb 的步骤见 `说明与验证/独立账号插件安装说明.md`。此备份包本身无需安装，不会修改系统。

上游： https://github.com/apple-auth/apple-auth ，v0.1.3，commit 98c862f7bebc8283a9b87f1578e703f0765dc81d。上游许可证和第三方声明随源码保留。
