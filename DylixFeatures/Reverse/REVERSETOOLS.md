# ReverseTools — radare2 / r2ghidra 清单与下载链接线

> 来源：Dylix v1.1.1（a5564965，Build255）。本页只记录事实，不搬二进制。

## 关键结论（先说）

- radare2 **不链接进 iOS 应用**，跑在每会话的 iSH Linux guest 里，用独立 prefix 与 loader（`Vendor/ReverseTools/README.md` 原文）。
- Dylix 侧适配器在 `App/AI/Sandbox/TFAIISHRuntime.m`（`sandbox_reverse` 等），属沙箱 lane，**不在**本 lane。
- 本 lane 只负责：REipa（见 `REIPA_BUILD.md`）+ ClassDump 执行体 + 本清单。

## 源码材料（已在新树 `Vendor/ReverseTools/`，与 Dylix 原树逐字节一致）

| 路径 | 内容 |
|---|---|
| `Vendor/ReverseTools/README.md` | 说明：不改动绑定的 Alpine 二进制；源码归档 + 构建配方用于复现上游版本 |
| `Vendor/ReverseTools/sources.json` | 8 个文件的本地 SHA-256 / SHA-512 / 字节数 pin（见下） |
| `Vendor/ReverseTools/radare2/` | radare2 6.2.6-r0：`APKBUILD`、`radare2-6.2.6.tar.gz`（12,971,516 字节）、`radare-sdb-2.6.2.tar.gz`、`quickjs-b51e5278439b2fa0510fbb1f3b3dff9f0064d5d7.tar.gz` |
| `Vendor/ReverseTools/r2ghidra/` | r2ghidra 6.2.6-r0：`APKBUILD`、`r2ghidra-6.2.6.tar.gz`（403,312 字节）、`ghidra-native-0.7.2.tar.gz`（3,595,743 字节）、`use-system-zlib.patch` |

上游来源（`README.md` 原文）：radare2 aports `c74a6cfebe42557a0989654176b4263bd13e8b3c` / community；r2ghidra aports `aeae0145e82f476825fb1745ce3a0c8ce6d37bff` / testing。APKBUILD 在 Alpine aarch64 内构建，**不要在宿主 macOS shell 里执行**。

`sources.json` 的 pin（SHA-256，取前 16 位示意，全值见文件本身）：

| file | bytes | sha256 前缀 |
|---|---|---|
| `r2ghidra/APKBUILD` | 1,783 | `d88996c4c1d714a2…` |
| `r2ghidra/ghidra-native-0.7.2.tar.gz` | 3,595,743 | `955cf54c15a8babf…` |
| `r2ghidra/r2ghidra-6.2.6.tar.gz` | 403,312 | `112e681b383494c3…` |
| `r2ghidra/use-system-zlib.patch` | 1,968 | `d2ed2a32327ce8c…` |
| `radare2/APKBUILD` | 4,703 | `fa3da0651c408d75…` |
| `radare2/quickjs-….tar.gz` | 870,744 | `34e92aefe62e0663…` |
| `radare2/radare-sdb-2.6.2.tar.gz` | 325,096 | `ca634db0bc0f85f1e…` |
| `radare2/radare2-6.2.6.tar.gz` | 12,971,516 | `ef5ae9a0785be28f…` |

## Guest 侧下载链（reverse-tools 包）

- `Resources/DownloadResources.json`（新树 `DylixResources/DownloadResources.json` 已有）里的 `reverse-tools` 条目：
  - 文件：`reverse-tools-8b4a5013ac2196c0.tar`
  - 大小：**30,576,640 字节**（约 29.2 MB，在 43 MB 内）
  - SHA-256：`8b4a5013ac2196c064c2648d4259e821d0ad8e15d06386e6217b163820f6bae6`
  - URL：`https://dylib.cn/downloads/dylix/v1/reverse-tools-8b4a5013ac2196c0.tar`
- 链路：`TFAIISHRuntime` 的 `installReverseTools`（按需从 dylib.cn 下载，SHA-256 校验）→ 解进 guest → radare2/r2ghidra 在 guest 内可用。`scripts/fetch_reverse_tools.py`（Dylix 原树）用于恢复精确的签名离线 APK 包，校验 manifest。
- 注意：源码归档（`Vendor/ReverseTools/`，约 18 MB）**不拷进 IPA**；IPA 只带许可文本、精确包 manifest 与官方源码引用。

## 版本

- radare2 **6.2.6**，r2ghidra **6.2.6**，ghidra-native **0.7.2**。刷新版本是显式行为：需同步更新 `reverse-tools.json` pin 与 runtime 适配器并重测（`README.md` 原文）。
