# 目录授权（TFAIDirectoryRegistry）

## 原位置 → 新位置

| 文件 | 原位置 | 新位置 |
|---|---|---|
| `TFAIDirectoryRegistry.h` / `TFAIDirectoryRegistry.m`（12 / 10 行） | `App/AI/Attachments/TFAIDirectoryRegistry.*` | `DylixFeatures/Data/TFAIDirectoryRegistry.h` / `.m` |
| `TFAIDirectoryRegistryUI.m`（168 行） | `App/AI/Attachments/TFAIDirectoryRegistryUI.m` | `DylixFeatures/Data/TFAIDirectoryRegistryUI.m` |
| 诊断（未搬入本目录，见下） | `App/AI/Attachments/TFAIDirectoryPickerDiagnostics.h/.m` | 未搬——它只是目录选择诊断页，不属注册表本体 |

全部 verbatim 照搬，行为未改。

## 对外行为是否变：不变

- **是什么**：持久化的**多目录授权注册表**。`entries` / `add:` / `remove:` 三个操作；注册表文件 `ApplicationSupport/Dylix/DirectoryRegistry.plist`（二进制 plist，目录 0700、文件 0600，拒绝符号链接路径）。
- **规则**：最多 **10 个**目录；`add:` 拒绝非真实目录、拒绝符号链接（`/var/` 前缀会规范化为 `/private` 再比对）、拒绝与已登记目录重叠（父子包含任一方向都算重叠）；每条记录由 `TFAIAuthorizeDirectory` 产生，含 `directoryGrant`（UUID）；`remove:` 先 `TFAIRevokeDirectory` 再落盘；`entries` 每次读都用 `TFAIReadDirectoryReference(..., validate)` 校验可用性并标 `available`。
- **UI**：`TFAIDirectoryRegistryController(session)` 管理页；`TFAIMountedAttachmentBrowser(selection)` 挂载附件浏览器（选整个授权目录或其中一个文件，`relativePath` 为 nil 表示整个授权）。

## 明确不是什么（红线，别写错）

- **这只是授权注册表，不是 live mount。P0-3 的“外部文件夹就地编辑”仍未实现。** 注册表记录“用户授权 Dylix 读哪几个目录”，不等于把外部目录挂进沙箱、更不等于在原位置改文件。`ShareExtension` 侧的 `TFShareFileProvider` 是否覆盖主 app 的就地编辑，inventory §4 第 8 项明确写着“未核实”，本 lane 不做任何推断。
- `TFAIDirectoryRegistryUI.m` 第 164–165 行的 `DXImportDirectoryFile` 调 `TFAIISHRuntime.shared importFile:…` 把文件**复制**进 guest——复制，不是就地编辑。

## 外部依赖（不在本目录）

- `TFAIAttachmentStore.h`（`TFAIAuthorizeDirectory` / `TFAIRevokeDirectory` / `TFAIReadDirectoryReference` / `TFAIDirectoryBrowserURL`）：属附件 lane，需它落盘后注册表才能工作。
- `TFAIDirectoryPickerDiagnostics.h`（诊断页）：未搬入本目录；`TFAIDirectoryRegistryUI.m` 引用它，集成时要么补搬该文件，要么去掉这次引用——不要静默删功能。
- `TFAIISHRuntime.h`（`DXImportDirectoryFile` 用）：属沙箱 lane。
- `../UI/TFAIUIHelpers.h`：属 AI lane。
