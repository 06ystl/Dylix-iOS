# 会话归档（TFAISessionArchive）

## 原位置 → 新位置

| 文件 | 原位置 | 新位置 |
|---|---|---|
| `TFAISessionArchive.h` / `TFAISessionArchive.m`（9 / 56 行） | `App/AI/Sessions/TFAISessionArchive.*` | `DylixFeatures/Data/TFAISessionArchive.h` / `.m` |
| `TFAISessionArchiveUI.m`（40 行） | `App/AI/UI/TFAISessionArchiveUI.m` | `DylixFeatures/Data/TFAISessionArchiveUI.m` |

全部 verbatim 照搬，行为未改。

## 对外行为是否变：不变

- **格式**：ZIP（libarchive `archive_write_set_format_zip`），文件名 `Dylix会话.zip`，内含：
  - `DylixSession.json`：`{format: "dylix-session/1", sourceHome, title}`
  - `session.json`：会话快照（导出前删掉 `grants` / `approval` / `apiKey` / `secret` / `Authorization` 五个键——**授权与密钥不进归档**）
  - `resources/<uuid>/…`：会话文本中引用到的资源文件（附件归档等）
  - 上限：会话 JSON ≤ 32 MiB；整包 ≤ 512 MiB、文件 ≤ 10,000。
- **导入**：`TFAISessionArchiveRecognizes` / `TFAISessionArchiveImport` 先读 `DylixSession.json` 校验 `format == "dylix-session/1"`，再逐项校验：拒绝符号链接/硬链接/加密项、非 `session.json` / `DylixSession.json` / `resources/` 的顶层项、单文件 > 512 MiB；UUID 全部重映射（`metadata.json`、`.dylix-export.plist`、DirectoryGrants 引用同步改写）；DirectoryGrants 引用必须指向 `AttachmentArchives/` 下的真实目录且不带 bookmark，否则整个导入失败。
- **UI**：`TFAISessionArchiveShare(host, summary, anchor)` 调系统分享表分享 ZIP。

## 外部依赖（不在本目录）

- `Vendor/libarchive-headers/archive.h`（新树已有）+ 链接 `-larchive`。
- `TFAISessionArchiveUI.m` 引用 `../AIV2Contracts.h`（AI lane）与 `Vendor/MBProgressHUD/MBProgressHUD.h`（新树 `Vendor/MBProgressHUD/` 已有）。
- 导入目标是 AI 会话存储（`TFAISessions`），属 AI lane；本模块只负责“导出成 ZIP / 从 ZIP 恢复成会话字典”，不直接写会话存储。
