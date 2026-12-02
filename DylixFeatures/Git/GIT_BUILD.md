# Git — libgit2 链接方式（新工程）

> 来源：Dylix v1.1.1（a5564965，Build255）。Git 代码本身未改行为；本页只写它在新工程里怎么编进 target。

## 版本与位置

- libgit2 **1.9.7**，vendored 上游 C 源码，位于新树 `Vendor/libgit2/`（已在新树中，`diff -rq` 对 Dylix 原树逐字节一致，无需再搬）。
- Dylix 侧调用方（本 lane 已搬入 `DylixFeatures/Git/`）：
  - `GitService.m`：`#import <git2.h>` + `#import <git2/sys/errors.h>`，`git_libgit2_init()`，超时 `GIT_OPT_SET_SERVER_CONNECT_TIMEOUT 15000` / `GIT_OPT_SET_SERVER_TIMEOUT 30000`（`TMCGitService initWithRoot:`，`dispatch_once`）。
  - `GitDiffView.m`：`#import <git2.h>`（diff 渲染用）。
  - 其余 Git 文件不直接碰 libgit2，只调 `TMCGitService`。
- 新代码统一 `#import "libgit2-bridge.h"`（本目录），不要各处散写 `<git2.h>`。

## Mac / iOS 上怎么编进 target

照抄 Dylix 的 `scripts/build_git.py`（Dylix 原树，未搬入本目录；构建脚本 lane 负责落盘）：

```sh
cmake -S Vendor/libgit2 -B build/git-<platform> \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTS=OFF -DBUILD_CLI=OFF \
  -DUSE_SSH=OFF -DUSE_HTTPS=SecureTransport -DUSE_BUNDLED_ZLIB=ON \
  -DUSE_NTLMCLIENT=OFF -DUSE_GSSAPI=OFF -DREGEX_BACKEND=builtin \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5
cmake --build build/git-<platform> -j 6
# 产物：build/git-<platform>/libgit2.a
```

平台参数（`--platform`）：

| platform | 目标 | 额外 CMake 参数 |
|---|---|---|
| `device` | iOS arm64 | `-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=<iphoneos SDK> -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0` |
| `simulator` | iOS 模拟器 x86_64 | 同上，sysroot `iphonesimulator`，arch `x86_64` |
| `macos` | macOS arm64（仅测试） | 无额外参数 |

Xcode target 接线（Dylix 主工程 `scripts/build.py` 的链接行，原样）：

- Header Search Paths：`Vendor/libgit2/include`
- Link Binary With Libraries：`build/git-device/libgit2.a`（按 target 换 simulator/macos 产物）
- 链接：`-liconv` + `Security.framework` + `CoreFoundation.framework`（Dylix 还链 Network/CoreImage 等，那是主工程其它模块的，不是 libgit2 的）
- `USE_HTTPS=SecureTransport`：走系统 Apple TLS；IPA 内**没有 shell `git` 可执行文件**，所有 Git 操作都走本库。

Mac 上的验证办法（Dylix 原树 `scripts/test_git.py` / `test_git_automation.py` 的做法）：

```sh
xcrun --sdk macosx clang -fobjc-arc -fmodules \
  -I Vendor/libgit2/include -I DylixFeatures/Git \
  -framework Foundation -framework Security -framework CoreFoundation \
  tests/GitFixtureDriver.m DylixFeatures/Git/GitService.m \
  build/git-macos/libgit2.a -liconv -o /tmp/git-test
```

## 行为（未改，原样保留）

- `TMCGitService`：同步方法，调用方在共享串行队列上跑、永不在主线程（见 `GitService.h` 注释）。Keychain PAT：service `com.xuegao.tweakforge.git`，URL 不带凭据（`TransportURL` 拒绝含 user/password 的地址）；只接受 HTTPS（模拟器 `--git-test` 下才放行 http/file）。
- `TMCGitPreferences` / `TMCGitLease` 只有 `.h`（`GitPreferences.h`）：**实现在 `GitService.m` 第 32/46 行**（`@implementation TMCGitLease` / `@implementation TMCGitPreferences`），不是缺文件，不要另写一份。
- `GitAutomation`：保存/构建开始/结束时自动提交检查点（`saved:` / `buildStarted:` / `buildFinished:`）。
- AI 侧 Git 工具（`TFAIGitConflicts.h/.m`，本目录）只处理冲突解决，执行体调 `TMCGitService`；注册表里的 `git_status/diff/history/stage/save_version/download_updates/upload` 的 AI 执行体在 `TFAIToolbox.m`，属 AI lane，不在本 lane。
- `GitHubRepositories`：只认 GitHub.com / Gitee.com API，token 不跟随重定向；`GitPATGuide` 配 `DylixResources/GitHelp/PATGuide.json`（已在新树）。

## 未完成 / 需集成方做的事

1. Xcode 工程目前**没有任何** `DylixFeatures` 引用（`Dylix.xcodeproj/project.pbxproj` grep 为 0）：`Git/*.m` 需加入 target，`libgit2.a` 需按上表编出并链接，`Vendor/libgit2/include` 需加入 Header Search Paths。本机是 Linux、无 Xcode，无法完成也无法验证。
2. `GitUI.m` 依赖 `GlassSupport.h`、`LinkSupport.h`、`ArchiveImport.h`（App/ 侧其它模块），`GitPATGuide.m` 依赖 `HelpArticle.h`：这些头文件不在本 lane，需对应 lane 落盘后才能编 `GitUI.m` / `GitPATGuide.m`。
3. `GitDiffView` 的 Web 资源在新树 `DylixResources/GitDiff/`（已在，`index.html` + diff2html），`GitUI` 引用它时按 bundle 内 `GitDiff/` 路径取。
