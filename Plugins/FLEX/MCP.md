# 在 FLEX 中连接 MCP 客户端

将此分支编译的 FLEX 注入目标 App，打开 FLEX 的「全局」页面，进入 **FLEX MCP**。开启服务后，将页面上的 MCP 地址与访问令牌填入客户端。需要点击、滑动、输入或操作 FLEX 页面时，开启「允许控制」。读取网络请求正文、沙盒文件、NSUserDefaults 值或钥匙串账户元数据时，开启「允许读取应用数据」。调用 Objective-C 方法还需同时开启「允许控制」与「允许方法与脚本调用」。

例如在 Codex 的 MCP 配置中添加（替换地址与令牌）：

```toml
[mcp_servers.flex_ios]
url = "http://192.168.1.100:8788/mcp"
http_headers = { Authorization = "Bearer <手机页面上的访问令牌>" }
```

手机与客户端须在同一局域网；首次使用时自动选择手机 Wi-Fi IPv4，端口为 8788；未识别到 Wi-Fi 地址时使用仅供本机访问的 `127.0.0.1`。保存或开启服务后，监听地址与端口会被记住，重新打开页面、服务或游戏都会恢复。可以在服务关闭时修改它们；如果手机实际 IP 因换网络而变化，需要手动更新保存的监听地址。

连接后先调用 `flex_current`、`flex_screen_elements` 或 `flex_capture_screen`。手势操作前调用 `flex_gesture_capabilities`；触摸坐标使用 `windowBounds` 的窗口点坐标，截图像素可能已缩放。操作后重新读取界面，确认实际结果。元素 ID 只用于当前页面。

服务运行在被注入的 App 中，不需要 Dylix 主 App、另一套模型 API 或 Mac 转发进程。进入后台后服务停止；返回前台需重新开启。访问令牌存入钥匙串，服务和游戏重启都继续使用原令牌；只有点击「刷新访问令牌」才会更换，旧令牌随即失效，需更新客户端配置。主动关闭服务或撤销控制权限会取消尚未结束的触摸。服务使用局域网 HTTP，访问令牌应仅提供给可信客户端。

## 按开关减少客户端加载量

在 FLEX MCP 的「工具分组」里按需选择：界面与交互、类与方法、网络、文件与数据库、应用配置、FLEX 面板、Cocos JavaScript。分组选择会保存；页面显示当前可用工具数量和工具列表大小。

只有分组已开启、对应权限也允许的工具，才会进入 `tools/list`。关闭后，旧客户端直接调用该工具也会收到停用提示。`flex_capabilities` 始终可用；撤销工具同时属于界面和网络分组，任一开启即可使用。

**先选好分组和权限，再在 MCP 客户端重新连接或重新加载工具。** 服务使用无状态 HTTP，不主动推送工具列表变更，`listChanged=false`。客户端已缓存的旧列表不会因手机端开关而自动消失，压缩聊天历史也不会移除这些原生工具定义。

例如只分析网络和 `jsb.sqlite`，关闭其他分组，只保留「网络」「文件与数据库」并开启「允许读取应用数据」：通常只加载 6 项；再允许控制录制与撤销时为 8 项。

同一组紧凑 JSON 测量结果（字节）：

| 配置 | 工具数量 | 工具定义 JSON |
| --- | ---: | ---: |
| 旧版全部工具 | 43 | 16776 |
| 原有六组全部开启（JS 组关闭） | 43 | 13480 |
| 新版权限默认关闭 | 19 | 5261 |
| 仅网络和文件数据库，含录制控制 | 8 | 2791 |
| 仅网络和文件数据库，只读 | 6 | 2248 |

工具说明总字符数从 5080 减到 1806，初始化说明从 428 减到 105。具体通道容量还受客户端系统提示和其他 MCP 服务的工具定义影响。

未保存分组选择时，原有六组默认开启，Cocos JavaScript 默认关闭；已保存的选择继续恢复。可以全部关闭，此时仅保留状态查询。权限关闭也会隐藏对应工具，例如未开启方法调用时不会公布 `flex_invoke_method`。工具名称和参数保持兼容。

## 可选工具（最多 45 项）

| 类别 | MCP 工具 |
| --- | --- |
| 界面读取与状态 | `flex_current`、`flex_capture_screen`、`flex_screen_elements`、`flex_view_tree`、`flex_hit_test`、`flex_gesture_capabilities`、`flex_explorer_status`、`flex_capabilities` |
| 界面操作 | `flex_gesture`、`flex_input_text`、`flex_activate_control`、`flex_set_control_value`、`flex_scroll_view`、`flex_set_view`、`flex_undo` |
| 运行时分析 | `flex_object_info`、`flex_select_object`、`flex_class_search`、`flex_class_info`、`flex_class_header`、`flex_runtime_images`、`flex_invoke_method`、`flex_release_object` |
| 网络调试 | `flex_network_list`、`flex_network_detail`、`flex_set_network_recording` |
| 应用数据 | `flex_cookies_list`、`flex_sandbox_list`、`flex_sandbox_read`、`flex_sqlite_query`、`flex_defaults_keys`、`flex_defaults_get`、`flex_keychain_list` |
| Cocos JavaScript | `flex_cocos_status`、`flex_cocos_eval` |
| FLEX 页面导航 | `flex_tool_catalog`、`flex_show_explorer`、`flex_hide_explorer`、`flex_open_tool`、`flex_navigate_back`、`flex_dismiss_tool`、`flex_ui_state`、`flex_select_row`、`flex_set_search`、`flex_scroll` |

`flex_capabilities` 返回当前开放的 MCP 工具名称、已选分组，以及控制、应用数据读取权限。控制与应用数据读取权限独立；方法调用另外受「允许方法与脚本调用」开关控制。`arbitraryMethodInvocation` 仅在「类与方法」分组、控制和方法调用开关都开启时为 true。

`flex_network_detail`、`flex_sandbox_read`、`flex_sqlite_query`、`flex_defaults_get`、`flex_keychain_list` 需要应用数据读取权限。Cookie 工具只返回名称、域名等元数据；钥匙串工具只返回账户、服务、分组等元数据，不返回秘密值。

### 打开并检查 FLEX 工具页

1. 调用 `flex_tool_catalog`，从 `agentOpenSupported=true` 的条目选择 `tool_id`。
2. 调用 `flex_open_tool`，例如 `{"tool_id":"extension.headers"}`。
3. 调用 `flex_ui_state` 读取当前工具页和行 ID，使用 `flex_set_search` 搜索。
4. 仅对 `selectSupported=true` 的可见行调用 `flex_select_row`，传入本次读取的 `id`、`section`、`row`；滚动使用 `flex_scroll`。
5. 使用 `flex_navigate_back` 返回上一页，或 `flex_dismiss_tool` 关闭工具页。`flex_hide_explorer` 返回目标 App。

`flex_capture_screen` 默认截取目标 App，传入 `{"surface":"flex"}` 则截取可见的 FLEX 工具页。页面切换期间可用 `flex_explorer_status` 查询状态；页面操作串行执行，关闭服务或撤销控制权限会取消尚未继续的导航。

### 读取文件、头文件与撤销修改

- `flex_sandbox_read` 的 `path` 相对于目标 App 沙盒，默认保持 UTF-8 文本读取；二进制文件可指定 `encoding=base64` 或 `encoding=hex`。`offset`、`limit` 是字节数，默认单次 131072 字节，上限 524288 字节。使用返回的 `next_offset` 继续读取；`tail=true` 读取末尾，不能与 `offset` 同用。
- `flex_class_header` 接收类名 `name`；`start_line` 从 1 开始，`line_count` 为 1–120。返回 `next_line` 用于下一页。
- `flex_set_view` 只修改当前视图的 `hidden` 或 `alpha`（0–1）。`flex_undo` 撤销本 MCP 运行时最近一次 `flex_set_view` 或 `flex_set_network_recording` 修改。

手势开始前自动隐藏 FLEX 覆盖层。三指或四指长按可以重新唤出 FLEX 并关闭服务。原有运行时对路径、视图 ID、列表选择和触摸范围的限制继续生效；方法调用使用独立的 `flex_invoke_method` 接口，不通过自动点击对象方法列表执行。

## 读取 protobuf body 与 SQLite 本地存储

网络请求详情现在可直接取回二进制字节。例如向 `flex_network_detail` 传入：

```json
{"id":"请求ID","body_encoding":"base64","response_offset":0,"body_limit":65536}
```

从 `responseBody.base64` 解码原始字节，使用返回的 `next_offset` 作为下次的 `response_offset`；请求体使用独立的 `request_offset`。`body_limit` 默认 16384 字节，上限 131072 字节；也支持 `hex`。默认 `auto` 会返回可用的 UTF-8 文本，二进制自动返回 Base64。只有当前 FLEX 缓存中的 body 可读取，`available=false` 时需要重新录制请求。原始 protobuf 字节的字段含义仍由对应协议定义决定。

读取 `Documents/jsb.sqlite` 的原始文件字节时使用 `flex_sandbox_read`：

```json
{"path":"Documents/jsb.sqlite","encoding":"base64","offset":0,"limit":131072}
```

按 `next_offset` 翻页，把各页 Base64 分别解码后拼接。二进制模式不会跳过或裁剪 UTF-8 边界字节。

分析正在使用的数据库时，优先使用 `flex_sqlite_query`；SQLite 连接会包含 WAL 中已提交的记录，单独读取主数据库文件不包含这些 WAL 内容。先查看表结构：

```json
{"path":"Documents/jsb.sqlite","sql":"SELECT name,sql FROM sqlite_master WHERE type='table' ORDER BY name"}
```

再按实际表名查询，也可用 `PRAGMA table_info(表名)` 查看列。参数通过 `parameters` 绑定到 SQL 中的 `?`，例如 `SELECT value FROM storage WHERE key=?` 对应 `parameters=["目标键"]`；此处 `storage` 和列名仅为示例。

返回 `columns` 与按列顺序排列的 `rows`，保留 SQLite 的整数、实数、文本和 NULL 类型。BLOB 返回 `base64`、`totalBytes`、`bytesRead` 和 `truncated`。单元格超过 65536 字节时也以带类型、截断标记的 Base64 前缀返回；完整字节可用 `substr(CAST(列 AS BLOB), 起始字节+1, 长度)` 分段查询。

查询使用只读连接与 SQLite 授权回调，仅执行一条只读语句；写入、附加数据库及加载扩展不开放。每次默认最多 100 行，`limit` 上限 500 行，结果内容约 512 KiB，计算预算 0.5 秒。返回 `next_offset`、`has_more` 用于继续读取。跨次查询不共享快照，分页应使用稳定的 `ORDER BY`，或按主键条件继续查询。

## 调用 Objective-C 方法

`flex_invoke_method` 支持固定参数数量的方法，并在主线程执行宿主代码。方法可能改变应用状态或导致宿主崩溃，耗时方法会阻塞界面。先通过 `flex_class_header` 或 `flex_class_info` 确认方法及参数。

调用类方法时传 `class_name`，实例方法传当前视图 ID 或上次返回的对象 ID；两者都省略时使用当前选中对象。例如：

```json
{"class_name":"NSDate","selector":"date","arguments":[]}
```

返回结果中的 `object.id` 可用于下一次调用：

```json
{"id":"object.<上次返回的ID>","selector":"timeIntervalSince1970","arguments":[]}
```

`arguments` 按方法参数顺序填写。支持对象、整数、float/double、BOOL、Class 与 SEL；JSON null 表示对象 nil，数组和字典直接传入。引用已有对象时使用 `{"$ref":"对象ID"}`，引用类对象使用 `{"$class":"NSString"}`。返回值中 `executed` 表示方法已经执行，`value` 提供可表示为 JSON 的结果，`object` 提供对象返回值的引用。

指针、Block、结构体、可变参数方法和内存管理方法不由此接口传递；alloc/init/new/copy 等所有权方法应改用已有实例或工厂方法。调用前检查参数个数、类型及数值范围，异常作为工具错误返回。

`flex_release_object` 释放不再使用的返回对象 ID。关闭服务、撤销控制或方法调用权限、关闭类与方法分组、刷新令牌后，返回对象引用会清除；这不影响保存的监听配置和令牌。

旧版 0.2.x 没有持久化访问令牌，因此升级后首次使用会创建并保存一个令牌；之后不会因重启而自动更换。钥匙串读写失败时页面会报告错误，不会临时生成替代令牌开启服务。

## 在游戏现有 Cocos JS 上下文中求值

开启「Cocos JavaScript」分组，以及「允许控制」「允许方法与脚本调用」，再重新连接 MCP 客户端。只开该分组时仅需加载状态查询、`flex_cocos_status` 和 `flex_cocos_eval` 三项工具。

先调用 `flex_cocos_status`，检查 `supported`、`hookInstalled`、`available` 和 `reason`。首次调用会安装帧观察钩子，需要等下一次游戏帧后才能看到引擎就绪。

`flex_cocos_eval` 的 `script` 是 JS 源码。例如：

```json
{"script":"JSON.stringify({version: cc.ENGINE_VERSION, scene: cc.director.getScene() && cc.director.getScene().name})"}
```

工具在**游戏已有的 JS 上下文**中执行，返回 `String(result)`，可用于 `typeof`、`Object.keys`，或对已定位对象用 `JSON.stringify` 取回 `actID` 和所需字段。对象路径需根据当前场景或模块实际定位，求值使用其中已经加载的模块和状态。

实现排队到游戏 `MainLoop.doCaller:` 帧回调，检查现有引擎实例、有效标记和所属线程后，调用其原有 `se::ScriptEngine::evalString`。返回值不跨越 `se::Value` ABI，而是通过游戏已包含的 `jsb.reflection.callStaticMethod` 把 JSON 编码的字符串回传到原生桥，保留 Unicode 与 NUL。`executed=true` 表示求值已执行，`value` 为结果字符串。

脚本最多 32768 UTF-8 字节，结果字符串最多 262144 字节；只支持同步结果，不等待 Promise。3 秒超时仅用于等待可用游戏帧，**不能中断已经运行的 JS**。脚本可能修改游戏状态或阻塞、崩溃宿主；先用简单只读表达式验证，失败后不要盲目重复有副作用的脚本。

关闭服务、关闭 JS 分组、撤销代码执行权限或刷新令牌会取消尚未开始的排队求值；已经进入引擎的执行无法强制撤销。

### 当前原生 ABI 适配范围

当前只适配所提供的汉风幻想三国OL 2.8.5 原生二进制：

- Cocos Creator 2.4.13，V8 8.0.426.16，arm64。
- 可执行文件 UUID：`20A3842B-5F40-395E-8DE6-87BFEFE70A11`。
- `evalString` RVA `0x21ffd8`，实例槽 RVA `0xee5d30`，游戏帧方法 RVA `0x198748`。
- 引擎线程、Isolate 和有效标记偏移为 `0x180`、`0x90`、`0x1ac`；由目标指令与对应源码核对。

游戏去掉了 Cocos C++ 导出名，因此按 UUID 和入口指令严格匹配，并检查 `MainLoop.doCaller:` 的地址与方法签名。其他构建、入口被改写或未知版本会报告不支持并停止求值。JS 热更新使用当前引擎中的已加载数据。

可用原始 IPA 或提取的可执行文件复核：

```sh
python3 scripts/flex-mcp/verify_cocos_profile.py '/path/to/game.ipa'
```

对应源码：[ScriptEngine.cpp](https://github.com/cocos-creator/engine-native/blob/v2.4.13/cocos/scripting/js-bindings/jswrapper/v8/ScriptEngine.cpp)、[JavaScriptObjCBridge.mm](https://github.com/cocos-creator/engine-native/blob/v2.4.13/cocos/scripting/js-bindings/manual/JavaScriptObjCBridge.mm)。本机已通过 IPA 指令匹配、帧队列与回传夹具测试以及 iOS 构建；**尚未在真实游戏进程中完成求值验证**。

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
python3 scripts/flex-mcp/test_preferences.py
python3 scripts/flex-mcp/test_invocation.py
python3 scripts/flex-mcp/test_data.py
python3 scripts/flex-mcp/test_cocos.py
```

测试通过本地 TCP 请求覆盖初始化、工具发现、调用、截图内容、令牌校验、Origin 校验、输入错误、独立权限、大段中文输入、新增工具参数转发及大文件结果。测试的运行时使用固定数据；HTTP 测试还对照源码检查所有已有运行时操作都已提供 MCP 工具。测试还严格检查 annotations 的提示字段为 JSON 布尔值，验证重启沿用令牌、手动刷新使旧令牌失效、分组和权限过滤、工具定义大小预算，以及配置跨进程恢复。钥匙串测试使用隔离夹具，不访问用户真实钥匙串；方法适配测试调用真实的 Objective-C 测试类；数据读取测试验证 protobuf 字节还原、UTF-8 兼容、SQLite BLOB/WAL、禁止写入及查询限额。Cocos 测试用单个独立测试 VM 验证帧队列、上下文复用、字符串和异常回传；JavaScriptCore 仅用于测试，发布模块调用游戏自己的 V8。实际截图、触摸、工具页导航、目标 App 方法和 JS 求值的业务效果需在注入后确认。

可选的官方 Python MCP SDK 互操作测试：

```sh
uv run --with 'mcp>=1.12,<2' python scripts/flex-mcp/test_sdk.py
```

此分支已使用 iOS 16.5 SDK 完成 arm64 动态库编译与 RootHide deb 构建，并通过上述 HTTP 测试和官方 SDK 互操作测试。当前环境未安装 iOS 模拟器运行时，设置页显示及真实宿主内的截图、触摸效果尚待设备验证。

## 实现

`FLEXMCPServer` 在已有 `DXRemoteHTTP` 上实现无状态 Streamable HTTP MCP，复用 `FLEXDylixRuntime` 与 `FLEXDylixTouchDriver` 执行操作。协议支持 `2025-03-26`、`2025-06-18`、`2025-11-25` 的初始化、通知、ping、tools/list 和 tools/call；响应使用 JSON，GET 返回 405，不建立服务器主动推送的 SSE 流，不分配 MCP 会话 ID。
