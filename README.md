<div align="center">

# Dylix

**把 AI 助手与 iOS 插件开发工作台，装进口袋。**

在 iPhone 和 iPad 上与 AI 协作、管理项目、编辑源码，并使用内置终端与开发工具。

[功能介绍](#功能) · [项目来源](#项目来源) · [许可证](#许可证) · [问题反馈](https://github.com/yangokok886/Dylix-iOS/issues)

</div>

## Dylix 是什么

Dylix 是一款面向 iOS 开发者的移动工作台。它以 **OpenMinis 的 AI 助手与运行环境**为基础，融合 **Dylix 的项目开发体验**，让 AI 会话、项目源码、终端和开发工具可以在同一款 App 中协同使用。

无论是让 AI 帮你梳理想法，还是在外出时查看项目、改几行代码、检查 Git 状态或处理插件构建，都可以从手机上继续。

## 功能

- **AI 会话**：连接你配置的 AI 服务，在会话中讨论问题、整理思路并处理开发任务。
- **项目与代码**：创建或导入项目，在编辑器中浏览和修改源码，并查看构建结果。
- **iOS 插件开发**：提供面向 tweak 开发的编译与打包工作流，以及相关源码分析工具。
- **终端环境**：在 App 内使用基于 iSH 的 Alpine Linux 环境，管理文件并运行可用的命令行工具。
- **Git 工作流**：在项目中查看和管理版本变更，让代码协作不只停留在聊天窗口里。

具体能力会受 iOS 系统、设备资源、项目类型及所配置服务影响；并非桌面 Xcode 或完整 Theos 环境的替代品。

## 项目来源

Dylix 基于 [OpenMinis](https://github.com/OpenMinis/OpenMinis) 开发，并融合了原版 [Dylix](https://github.com/yangokok886/dylix) 的 iOS 插件开发工作流。这个仓库维护的是 **Dylix iOS** 合并版本，不是 OpenMinis 官方发行版。

感谢 OpenMinis、Dylix 原版及所有第三方依赖的作者和维护者。各部分代码与依赖的许可、版权和使用条件请以仓库中的许可文件及对应上游项目说明为准。

## 版本与平台

- 当前源码版本：**1.0.1**
- 平台：**iOS / iPadOS**
- 项目地址：[yangokok886/Dylix-iOS](https://github.com/yangokok886/Dylix-iOS)

## 许可证

本仓库包含 [Dylix 许可证](LICENSE.Dylix) 与 [OpenMinis 许可证](LICENSE.OpenMinis)。使用、修改或再分发前，请阅读相应许可文件，并遵守第三方组件各自的许可证要求。

## 开发与构建

本仓库主要面向产品介绍与源码协作。首次构建还需要准备本机 Apple 开发环境及项目所需资源；生成资源的说明见 [MAC-GENERATED.md](MAC-GENERATED.md)。

## 问题反馈

发现问题或有改进想法，请在 [GitHub Issues](https://github.com/yangokok886/Dylix-iOS/issues) 提交。反馈前请移除 API Key、个人文件和其他敏感信息。

## FLEX MCP 扩展

本分支为 `Plugins/FLEX` 增加应用内 MCP 服务，支持界面控制、Objective-C 方法调用、二进制读取、SQLite 只读查询，以及针对已核对游戏版本的 Cocos JS 求值。监听地址与访问令牌可保存，令牌支持手动刷新；工具可按权限和分类开关加载，减少客户端工具定义占用。使用方式与验证命令见 [FLEX MCP](Plugins/FLEX/MCP.md)。
