# 在 FLEX 中连接 MCP 客户端

将此分支编译的 FLEX 注入目标 App，打开 FLEX 的「全局」页面，进入 **FLEX MCP**。开启服务后，将页面上的 MCP 地址与访问令牌填入客户端。需要点击、滑动、输入或操作 FLEX 页面时，开启「允许控制」。读取网络请求正文、沙盒文件、NSUserDefaults 值或钥匙串账户元数据时，开启「允许读取应用数据」。

例如在 Codex 的 MCP 配置中添加（替换地址与令牌）：

```toml
[mcp_servers.flex_ios]
url = "http://192.168.1.100:8788/mcp"
http_headers = { Authorization = "Bearer <手机页面上的访问令牌>" }
```

手机与客户端须在同一局域网；页面默认选择手机 Wi-Fi IPv4，端口为 8788。未连接 Wi-Fi 时使用 `127.0.0.1`，此地址仅供设备本机访问。可以在服务关闭时修改监听地址与端口。

连接后先调用 `flex_current`、`flex_screen_elements` 或 `flex_capture_screen`。手势操作前调用 `flex_gesture_capabilities`；触摸坐标使用 `windowBounds` 的窗口点坐标，截图像素可能已缩放。操作后重新读取界面，确认实际结果。元素 ID 只用于当前页面。

服务运行在被注入的 App 中，不需要 Dylix 主 App、另一套模型 API 或 Mac 转发进程。进入后台后服务停止；返回前台需重新开启，令牌随每次启动更新。主动关闭服务或撤销控制权限会取消尚未结束的触摸。服务使用局域网 HTTP，访问令牌应仅提供给可信客户端。

## 40 项工具

| 类别 | MCP 工具 |
| --- | --- |
| 界面读取与状态 | `flex_current`、`flex_capture_screen`、`flex_screen_elements`、`flex_view_tree`、`flex_hit_test`、`flex_gesture_capabilities`、`flex_explorer_status`、`flex_capabilities` |
| 界面操作 | `flex_gesture`、`flex_input_text`、`flex_activate_control`、`flex_set_control_value`、`flex_scroll_view`、`flex_set_view`、`flex_undo` |
| 运行时分析 | `flex_object_info`、`flex_select_object`、`flex_class_search`、`flex_class_info`、`flex_class_header`、`flex_runtime_images` |
| 网络调试 | `flex_network_list`、`flex_network_detail`、`flex_set_network_recording` |
| 应用数据 | `flex_cookies_list`、`flex_sandbox_list`、`flex_sandbox_read`、`flex_defaults_keys`、`flex_defaults_get`、`flex_keychain_list` |
| FLEX 页面导航 | `flex_tool_catalog`、`flex_show_explorer`、`flex_hide_explorer`、`flex_open_tool`、`flex_navigate_back`、`flex_dismiss_tool`、`flex_ui_state`、`flex_select_row`、`flex_set_search`、`flex_scroll` |

`flex_capabilities` 返回实际开放的 MCP 工具名称，以及当前的控制、应用数据读取权限。两项权限独立：允许控制不会自动开启应用数据读取，允许读取也不会开放点击或修改。

`flex_network_detail`、`flex_sandbox_read`、`flex_defaults_get`、`flex_keychain_list` 需要应用数据读取权限。Cookie 工具只返回名称、域名等元数据；钥匙串工具只返回账户、服务、分组等元数据，不返回秘密值。

### 打开并检查 FLEX 工具页

1. 调用 `flex_tool_catalog`，从 `agentOpenSupported=true` 的条目选择 `tool_id`。
2. 调用 `flex_open_tool`，例如 `{"tool_id":"extension.headers"}`。
3. 调用 `flex_ui_state` 读取当前工具页和行 ID，使用 `flex_set_search` 搜索。
4. 仅对 `selectSupported=true` 的可见行调用 `flex_select_row`，传入本次读取的 `id`、`section`、`row`；滚动使用 `flex_scroll`。
5. 使用 `flex_navigate_back` 返回上一页，或 `flex_dismiss_tool` 关闭工具页。`flex_hide_explorer` 返回目标 App。

`flex_capture_screen` 默认截取目标 App，传入 `{"surface":"flex"}` 则截取可见的 FLEX 工具页。页面切换期间可用 `flex_explorer_status` 查询状态；页面操作串行执行，关闭服务或撤销控制权限会取消尚未继续的导航。

### 读取文件、头文件与撤销修改

- `flex_sandbox_read` 的 `path` 相对于目标 App 沙盒，只读取 UTF-8 文本。`offset`、`limit` 是字节数，默认单次 131072 字节，上限 524288 字节。使用返回的 `next_offset` 继续读取；`tail=true` 读取末尾，不能与 `offset` 同用。
- `flex_class_header` 接收类名 `name`；`start_line` 从 1 开始，`line_count` 为 1–120。返回 `next_line` 用于下一页。
- `flex_set_view` 只修改当前视图的 `hidden` 或 `alpha`（0–1）。`flex_undo` 撤销本 MCP 运行时最近一次 `flex_set_view` 或 `flex_set_network_recording` 修改。

手势开始前自动隐藏 FLEX 覆盖层。三指或四指长按可以重新唤出 FLEX 并关闭服务。原有运行时对路径、视图 ID、列表选择和触摸范围的限制继续生效；任意方法调用及原先仅供人工操作的入口没有新增执行接口。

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

测试通过本地 TCP 请求覆盖初始化、工具发现、调用、截图内容、令牌校验、Origin 校验、输入错误、两项独立权限、大段中文输入、新增工具参数转发及大文件结果。测试的运行时使用固定数据；HTTP 测试还对照源码检查所有已有运行时操作都已提供 MCP 工具。实际截图、触摸和工具页导航效果需在注入目标 App 后确认。

可选的官方 Python MCP SDK 互操作测试：

```sh
uv run --with 'mcp>=1.12,<2' python scripts/flex-mcp/test_sdk.py
```

此分支已使用 iOS 16.5 SDK 完成 arm64 动态库编译与 RootHide deb 构建，并通过上述 HTTP 测试和官方 SDK 互操作测试。当前环境未安装 iOS 模拟器运行时，设置页显示及真实宿主内的截图、触摸效果尚待设备验证。

## 实现

`FLEXMCPServer` 在已有 `DXRemoteHTTP` 上实现无状态 Streamable HTTP MCP，复用 `FLEXDylixRuntime` 与 `FLEXDylixTouchDriver` 执行操作。协议支持 `2025-03-26`、`2025-06-18`、`2025-11-25` 的初始化、通知、ping、tools/list 和 tools/call；响应使用 JSON，GET 返回 405，不建立服务器主动推送的 SSE 流，不分配 MCP 会话 ID。
