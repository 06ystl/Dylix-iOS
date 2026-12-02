# 应用更新（DXAppUpdate）

## 原位置 → 新位置

| 文件 | 原位置 | 新位置 |
|---|---|---|
| `DXAppUpdate.h` / `DXAppUpdate.m`（15 / 39 行） | `App/AI/Resources/DXAppUpdate.*` | `DylixFeatures/Data/DXAppUpdate.h` / `.m` |
| `DXAppUpdateUI.m`（37 行） | `App/AI/Resources/DXAppUpdateUI.m` | `DylixFeatures/Data/DXAppUpdateUI.m` |

全部 verbatim 照搬，行为未改。

## 对外行为是否变：不变

- **检查来源**：只认 `https://dylib.cn/`（`DXAppUpdate.m:30`）。`ephemeralSessionConfiguration`，请求超时 20 秒、资源超时 30 秒、无缓存、无 Cookie；响应超过 2 MiB 即停；重定向只放行同 host（`dylib.cn`）、同 scheme（https）、无 user/password 的地址。
- **解析**：`DXAppUpdateFromHTML(html, page)` 只接受 `page` host 为 `dylib.cn` 的 HTTPS 页；只取路径以 `/downloads/` 开头的链接，取其中版本号最大的一个，返回 `{version, ipaURL, website: "https://dylib.cn/"}`。`DXAppVersionIsNewer(remote, installed)` 做版本比较。
- **UI**：`DXAppUpdatePresent(host, manual)` 弹更新提示；`DXAppUpdateWebsite()` 打开官网页（`DXAppUpdateUI.m`，WebKit）；`DXAppUpdateOnLaunch(root)` 供启动时调用。
- **注意**：只做“检查 + 提示 + 打开官网”，不做应用内下载安装；IPA 获取仍走用户现有方式。

## 外部依赖 / 接线缺口

- 无 Dylix 内部依赖（只有 Foundation + WebKit + NSURLSession），是本 lane 里耦合最浅的模块。
- **启动调用在 `App/main.m:975`（`DXAppUpdateOnLaunch(self.window.rootViewController)`），不在本 lane**：集成方需在新工程启动流程里补上，否则更新检查永远不会自动跑。手动检查入口 `DXAppUpdatePresent` 由设置页调用，属 UI lane。
