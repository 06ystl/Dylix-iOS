# 备份 / 恢复（DXBackup）

## 原位置 → 新位置

| 文件 | 原位置 | 新位置 |
|---|---|---|
| `DXBackup.h` / `DXBackup.m`（13 / 139 行） | `App/AI/Backup/DXBackup.*` | `DylixFeatures/Data/DXBackup.h` / `.m` |
| `DXBackupTask.h` / `DXBackupTask.m`（13 / 32 行） | `App/AI/Backup/DXBackupTask.*` | `DylixFeatures/Data/DXBackupTask.h` / `.m` |
| `DXBackupUI.m`（96 行） | `App/AI/Backup/DXBackupUI.m` | `DylixFeatures/Data/DXBackupUI.m` |

全部 verbatim 照搬（SHA-256 校验见 lane 报告），行为未改。

## 对外行为是否变：不变

- **格式**：`Dylix-<uuid>.dylixbak`，libarchive `tar.gz`（pax restricted）+ `manifest.json`（每文件 path/category/sha256/bytes）；可选密码加密时整包再包一层版本化流式 **AES-256-CBC + encrypt-then-HMAC-SHA256**，密钥由 **PBKDF2-HMAC-SHA256（600k 次）**派生，随机 16 字节 salt/IV，先验签后解密；文件头魔数 `DYLIBAK01`。无密码时为明文 tar.gz。**备份格式一个字节未改**，旧备份可直接恢复。
- **分类**（7 个，`DXBackupCategories`）：projects（源码、配置、Git 历史与项目技能/记忆）、chats（聊天记录、工具历史与会话索引）、files（附件副本、IPA 原文件、解包内容与头文件）、skills（全局技能、记忆、提示词与人设）、providers（连接、模型选择与参数配置）、mcp（服务器配置；恢复后重新连接并授权工具）、settings（外观、编辑器、上下文等偏好；不迁移设备授权）。
- **限制**：文件数 ≤ 200,000；`secrets=YES` 时必须设密码；密钥只从 Keychain 的 4 个固定 service 读（`com.xuegao.tweakforge.ai.connection.v1` 等，见 `DXBackup.m` 的 `SecretServices`），恢复后重新授权。
- **恢复**：`DXBackupSchedule` 写 `Library/Application Support/DylixRestore/pending.json`；下次启动 `main.m`（883 行附近）检测到就显示“正在恢复 Dylix 数据，请勿关闭应用”加载屏，`DXBackupApplyPending` 在非主线程跑（避启动看门狗），恢复完成前推迟处理 incoming URL。`DXBackupTask` 是单例后台任务（`busy` / `progress` / `startedAt` / `finishedAt` / `result` / `error`，`DXBackupTaskChanged` 通知）。

## 外部依赖（不在本目录）

- `Vendor/libarchive-headers/archive.h`（新树 `Vendor/libarchive-headers/` 已有）+ 链接 `-larchive`。
- `DXBackupUI.m` 引用 `../UI/TFAIUIHelpers.h`、`../AIV2Contracts.h`、`../../GitPreferences.h`——前两个属 AI lane，`GitPreferences.h` 已随本 lane 搬入 `Git/`。
- **启动恢复接线在 `App/main.m`，不在本 lane**：集成方需把 `DXBackupApplyPending` + `DXAppUpdateOnLaunch` 的调用（`main.m:883` / `:975`）搬进新工程的启动流程，否则备份文件能建、恢复永远不会触发。
