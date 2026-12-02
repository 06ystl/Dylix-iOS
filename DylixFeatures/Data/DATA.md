# Data — 索引

本目录是 L4 的数据小模块：备份恢复、应用更新、会话归档、目录授权。全部 verbatim 照搬自 Dylix v1.1.1（a5564965，Build255），行为未改。

| 模块 | 文件 | 说明页 |
|---|---|---|
| 备份 / 恢复 | `DXBackup.h/.m`、`DXBackupTask.h/.m`、`DXBackupUI.m` | `BACKUP.md` |
| 应用更新 | `DXAppUpdate.h/.m`、`DXAppUpdateUI.m` | `APPUPDATE.md` |
| 会话归档 | `TFAISessionArchive.h/.m`、`TFAISessionArchiveUI.m` | `SESSIONARCHIVE.md` |
| 目录授权 | `TFAIDirectoryRegistry.h/.m`、`TFAIDirectoryRegistryUI.m` | `DIRECTORYREGISTRY.md` |

共享依赖：`Vendor/libarchive-headers/`（备份与会话归档的 tar/zip，`-larchive`）、`Vendor/MBProgressHUD/`（会话归档 UI）。两个 Vendor 目录新树已有。

共同的集成缺口：四个模块的**启动/设置接线都在 `App/main.m` 与设置页**（`DXBackupApplyPending` 在 `main.m:883`、`DXAppUpdateOnLaunch` 在 `main.m:975`），不在本 lane；集成方需在新工程启动流程与设置页里补上，否则模块能编译、功能永远不会触发。
