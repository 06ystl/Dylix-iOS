# Dylix 分享扩展源码（已接入 DylixShare target）

> **merge-v2 stage3d 更新（2026-12-01）**：pbxproj 切换已执行——ObjC
> `ShareViewController` 已成为 DylixShare 的 principal class（ShareExtension/
> Info.plist 已改：去 storyboard、去 Text/WebURL 激活、File 上限 20），
> 本目录 4 个 .m 与 DylixAI/Incoming 正本的 TFShareGroups/TFShareTransfer
> 已编入 DylixShare；本目录的 TFShareGroups/TFShareTransfer 两对重复文件
> 已按计划删除（正本在 DylixAI/Incoming/）；Swift 版 VC/ViewModel 已退出
> DylixShare 的 Sources。详见
> `~/workspace/research/merge-v2/changes/stage3d-closer.md`。

来源：Dylix v1.1.1（commit a5564965），原文原样复制，只读保存。

> **merge-v2 stage3c 更新（2026-12-01）**：下文 L1 决策已被合并方案 C6 取代——
> 以 ObjC 版（Dylix 原版流程）为 DylixShare 的最终形态，pbxproj 统一执行时
> ObjC `ShareViewController` 替换 Swift 版成为 principal class（替换关系与
> 风险见 `~/workspace/research/merge-v2/changes/stage3c-share-re.md`）。
> 本阶段已完成的文件侧准备：① 主 App 侧 `App/Incoming/` 已落到
> `DylixAI/Incoming/`（TFIncoming.h/.m、TFIncomingUI.m、TFShareGroups、
> TFShareTransfer），其中 `TFShareGroup` 已改为 `group.com.dylix.app`；
> ② 本目录 ShareViewController.m 的 Incoming import 已改指
> `../../DylixAI/Incoming/…`，TFShareFolderArchive.m 的 libarchive import
> 已改指 `../../Vendor/libarchive-headers/…`；③ TFShareGroups.m 里主 App
> 侧定位扩展包的 `TweakForgeShare.appex` 已改为 `DylixShare.appex`（与
> DylixAI/Incoming 的正本同步修改，两份保持逐字节一致）。
> 本目录的 TFShareGroups/TFShareTransfer 两对与 DylixAI/Incoming 正本
> 逐字节重复，pbxproj 统一执行时只编正本、删本目录两对的 fileRef 与文件，
> 防重复符号。

## 文件

- `ShareViewController.m` / `TFShareLauncher.h/.m` — Dylix 的分享扩展主界面（"存入 Dylix"，
  接收文件 → 经 App Group 交给主 app → 打开主 app；带接收诊断与导出）。
- `TFShareFileProvider.h/.m` — 注意：名字虽叫 FileProvider，但**不是** `NSFileProviderExtension`。
  它是分享扩展内的 `NSItemProvider`  intake 助手：判断 provider 是否含文件/文件夹/数据、
  安全读取（拒绝符号链接、协调读取），文件夹则调 `TFShareFolderArchive` 打成临时 ZIP。
- `TFShareFolderArchive.h/.m` — 文件夹打包成 ZIP（libarchive；上限 10000 项 / 512 MiB / 90s）。
- `TFShareTransfer.h/.m` / `TFShareGroups.h/.m` — `ShareViewController.m` 依赖的
  `App/Incoming/` 支持文件（传输作业、App Group 协商；`TFShareGroup` =
  `group.com.xuegao.tweakforge.share`，见 `TFShareGroups.m`）。

## 决策（L1）

- 新工程的分享扩展保留 Dylix 的 Swift 版（`ShareExtension/`，target 已改名
  `DylixShare`）：无界面、经 App Group 存入后打开主 app，与新底座的共享机制一致。
- 本目录的 ObjC 版**不直接并入 `DylixShare` target**：两边都有同名 `ShareViewController`
  类（Swift 版 vs ObjC 版），直接合并不了；且 ObjC 版依赖的 `TFShareGroups`/`TFShareTransfer`
  还没有进入新工程。由负责分享的 lane 决定：保留 Swift 版仅作入口、还是把 Dylix 的
  "存入 Dylix" 界面与诊断接回来。
- 真正的 File Provider 能力由 Dylix 的 `FileProvider/` target 提供（已改名
  `DylixFileProvider`，`com.apple.fileprovider-nonui`），不在本目录；Dylix 旧树里
  没有与之对应的扩展，删除 ShareExtension 的 ObjC 版不丢失 File Provider 能力。

## 接入时必须修的点

- `TFShareFolderArchive.m` 里的 `#import "../Vendor/libarchive-headers/archive.h"` 是按
  Dylix 旧树相对路径写的，从本目录看应为 `../../Vendor/libarchive-headers/archive.h`
  （新工程 `Vendor/libarchive-headers/` 已有）。
- `ShareViewController.m` 里的 `#import "../App/Incoming/..."` 同理失效；`TFShareGroups.h`
  的 `TFShareGroup`（`group.com.xuegao.tweakforge.share`）与新工程的
  `group.com.dylix.app` 不是同一个 group——接入时要决定：沿用 Dylix 旧 group、
  还是迁移到 `group.com.dylix.app`（迁移则主 app 侧 `TFIncoming` 的 group 协商逻辑
  也要同步改，见主工程 `Dylix.entitlements`）。
