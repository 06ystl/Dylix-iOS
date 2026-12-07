# 在 FLEX 中连接 MCP 客户端

将此分支编译的 FLEX 注入目标 App，打开 FLEX 的「全局」页面，进入 **FLEX MCP**。开启服务后，将页面上的 MCP 地址与访问令牌填入客户端。需要点击、滑动或输入时，再开启「允许控制」。

例如在 Codex 的 MCP 配置中添加（替换地址与令牌）：

```toml
[mcp_servers.flex_ios]
url = "http://192.168.1.100:8788/mcp"
http_headers = { Authorization = "Bearer <手机页面上的访问令牌>" }
```

手机与客户端须在同一局域网；页面默认选择手机 Wi-Fi IPv4，端口为 8788。未连接 Wi-Fi 时使用 `127.0.0.1`，此地址仅供设备本机访问。可以在服务关闭时修改监听地址与端口。

连接后先调用 `flex_current`、`flex_screen_elements` 或 `flex_capture_screen`。手势操作前调用 `flex_gesture_capabilities`；触摸坐标使用 `windowBounds` 的窗口点坐标，截图像素可能已缩放。操作后重新读取界面，确认实际结果。元素 ID 只用于当前页面。

服务运行在被注入的 App 中，不需要 Dylix 主 App、另一套模型 API 或 Mac 转发进程。进入后台后服务停止；返回前台需重新开启，令牌随每次启动更新。主动关闭服务或撤销控制权限会取消尚未结束的触摸。服务使用局域网 HTTP，访问令牌应仅提供给可信客户端。

## 工具

| 工具 | 用途 |
| --- | --- |
| `flex_current` | 当前应用、控制器与屏幕文字 |
| `flex_capture_screen` | 目标窗口截图，以 MCP image 内容返回 |
| `flex_screen_elements` | 可见元素及其 ID，支持 offset 分页 |
| `flex_view_tree` | 视图树，可指定元素 ID |
| `flex_hit_test` | 查询坐标处的视图 |
| `flex_gesture_capabilities` | 查询触摸后端是否可用 |
| `flex_gesture` | 点击、双击、长按、滑动、拖动、缩放、旋转 |
| `flex_input_text` | 向可见的非安全文本框输入 |
| `flex_activate_control` | 激活可见的 UIButton |
| `flex_set_control_value` | 修改开关、分段控件、滑块或步进器 |
| `flex_scroll_view` | 滚动可见的 UIScrollView |

后五项需要开启「允许控制」。手势开始前自动隐藏 FLEX 覆盖层。三指或四指长按可以重新唤出 FLEX 并关闭服务。

## 构建与验证

真实插件源码位于 `Plugins/FLEX`，本次修改应用于这里；`DylixResources/FLEXProject` 是 App 随附的独立项目模板，未自动同步这项扩展。

使用 Xcode 命令行工具及 Theos：

```sh
cd Plugins/FLEX
make package THEOS=/path/to/theos FINALPACKAGE=1 DEBUG=0 -j4
```

RootHide 使用对应的 Theos 并指定 `THEOS_PACKAGE_SCHEME=roothide`。默认仍按原工程的 rootless 方式打包。该工程输出的动态库需要通过宿主 App 的注入方式加载；安装到 DynamicLibraries 时还需配置匹配宿主 Bundle ID 的同名过滤 plist。已有的 Dylix AI 联动入口继续使用原连接方式。

新增 MCP 功能要求 iOS 12 或更新版本。Network.framework 使用弱链接，旧系统上的原有 FLEX 功能不因此增加最低系统要求。

macOS 上可直接验证生产 HTTP/MCP 代码，无需启动真实 App：

```sh
python3 scripts/flex-mcp/test_mcp.py
```

测试通过本地 TCP 请求覆盖初始化、工具发现、调用、截图内容、令牌校验、Origin 校验、输入错误、控制权限及大段中文输入。测试的运行时使用固定数据；实际截图和触摸效果需在注入目标 App 后确认。

可选的官方 Python MCP SDK 互操作测试：

```sh
uv run --with 'mcp>=1.12,<2' python scripts/flex-mcp/test_sdk.py
```

此分支已使用 iOS 16.5 SDK 完成 arm64 动态库编译与 RootHide deb 构建，并通过上述 HTTP 测试和官方 SDK 互操作测试。当前环境未安装 iOS 模拟器运行时，设置页显示及真实宿主内的截图、触摸效果尚待设备验证。

## 实现

`FLEXMCPServer` 在已有 `DXRemoteHTTP` 上实现无状态 Streamable HTTP MCP，复用 `FLEXDylixRuntime` 与 `FLEXDylixTouchDriver` 执行操作。协议支持 `2025-03-26`、`2025-06-18`、`2025-11-25` 的初始化、通知、ping、tools/list 和 tools/call；响应使用 JSON，GET 返回 405，不建立服务器主动推送的 SSE 流，不分配 MCP 会话 ID。
