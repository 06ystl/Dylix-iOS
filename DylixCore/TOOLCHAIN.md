# DylixCore 工具链接线（TOOLCHAIN.md）

来源：Dylix a5564965（Build255），`App/main.m`、`scripts/build.py`、
`scripts/fetch_toolchain.py`、`scripts/dependencies.lock.json`、
`scripts/build_sdk.py`，全部在新树重核。旧分析只当索引。

## 1. 工具链从哪来：fetch_toolchain.py

工具链**不在仓库内**。`dylix-new/Vendor/` 现在只有
MBProgressHUD / REipa / ReverseTools / cppjieba / libarchive-headers /
libgit2 —— 没有 clang/lld/ios_system/perl 的 xcframework。先跑：

```sh
cd ~/workspace/dylix-new
python3 scripts/fetch_toolchain.py            # 下载 + 校验 + 装到 Vendor/
python3 scripts/fetch_toolchain.py --archive /path/to/Dylix-toolchain-v1.tar.gz
```

脚本行为（`scripts/fetch_toolchain.py` 全文已读，无外部脚本执行）：

1. 读 `scripts/dependencies.lock.json` 的 `asset` 字段（pin，见 §2）；
2. 下载（120 s 超时）或用 `--archive` 指定的本地包；
3. SHA-256 整包校验，不符即退出、**什么都不装**；
4. 解包时白名单校验：只允许 `Vendor/`、`LICENSES/` 下的常规文件/目录，
   拒绝绝对路径与 `..`；
5. 逐文件 SHA-256 校验 `lock['files']` 的全部 64 个条目；
6. 把 `Vendor/*.xcframework` 移入（或校验已存在的）`Vendor/`。

## 2. Pin（scripts/dependencies.lock.json，全文已核）

| 项 | 值 |
|---|---|
| tarball | `Dylix-toolchain-v1.tar.gz`，v1.0.3-open-source-build134 |
| URL | `https://github.com/yangokok886/dylix/releases/download/v1.0.3-open-source-build134/Dylix-toolchain-v1.tar.gz` |
| SHA-256 | `8fd21764e9988d54bb24e356cfbd3093bac6c66825fd073ee9d38360bec9d6b4` |
| 字节数 | 82,238,091 |
| LLVM-Clang-LLD | 14.0.0（holzschu/llvm-project） |
| ios_system | 3.0.5（holzschu/ios_system） |
| Perl | 5.34.0（holzschu/perl5） |

解包出的 5 个 xcframework 与 slice（lock `files` 键已数过）：

| xcframework | slices |
|---|---|
| clang.xcframework | ios-arm64、ios-x86_64-simulator |
| lld.xcframework | ios-arm64、ios-x86_64-simulator |
| libLLVM.xcframework | ios-arm64、ios-x86_64-simulator |
| ios_system.xcframework | ios-arm64、ios-arm64_x86_64-simulator、ios-arm64_x86_64-maccatalyst |
| perl.xcframework | ios-arm64、ios-x86_64-simulator（以 lock 为准，见下） |

注意：perl 是否有 simulator slice 以 lock 文件为准；`scripts/build.py`
在模拟器构建时**不把 perl framework 拷进包**（见 §3），模拟器上 Logos
走 `--test-logos-preprocessed` 宿主预处理分支（`DylixCompilerEngine.m`
的 `runToolOutput`，原 main.m:85-123）。

## 3. Bundle 内期望路径（build.py 的打包逻辑，已读）

`scripts/build.py`（Dylix 旧单体构建脚本）把 xcframework 的对应 slice
拷进 app 包：

```
<app>.app/Frameworks/ios_system.framework/ios_system
<app>.app/Frameworks/libLLVM.framework/libLLVM
<app>.app/Frameworks/clang.framework/clang
<app>.app/Frameworks/lld.framework/lld
<app>.app/Frameworks/perl.framework/perl        # 仅真机；模拟器不拷
```

引擎取路径的方式（原 main.m:97-103、runProof 预加载循环，一字未改）：

```objc
NSBundle.mainBundle.privateFrameworksPath
  + "/<name>.framework/<name>"     // name = clang | perl | lld
dlopen(path, RTLD_NOW | RTLD_GLOBAL)
```

`privateFrameworksPath` 即 `<app>.app/Frameworks/`。**路径与名字必须与
Dylix 一致**，改名、改目录、改成 xcframework 直引都会让 dlopen 失败
（`runToolOutput` 返回 127，构建日志写 dlerror）。

build.py 同时生成的 bundle 资源（Xcode 工程必须同样提供，见 §6 缺口）：

| 资源 | 来源 / 说明 |
|---|---|
| `commands.plist` | `{"clang": ["clang.framework/clang","main","","no"], "ld64.lld": ["lld.framework/lld","main","","no"]}`；引擎 `addCommandList` 注册用 |
| `commandDictionary.plist` | `{}` |
| `extraCommandsDictionary.plist` | 与 `commands.plist` 相同 |
| `SDK.zip` + `SDKResource.plist` | 16.4 全量 zip + `{"version":"16.4","sha256":...}`；26.0 只写 `SDK26Resource.plist`，不拷 zip（可选下载） |
| `ClangInclude/`、`Include/`、`VendorFrameworks/` | `DylixResources/` 下已有，直接拷入 |
| `Perl/`、`logos/`（含 `logos/bin/logos.pl`） | `DylixResources/` 下已有，直接拷入；build.py 校验 `DylixResources/Perl/Config.pm` 含 `$^V eq 5.34.0` 与 `dlsrc => 'dl_none.xs'` |

SDK 目录现状：16.4 随包唯一拷贝在 `DylixResources/SDK/`（scripts/build.py 打包为 `SDK.zip` + `SDKResource.plist`；重复拷贝 `DylixSDKs/iPhoneOS16.4.sdk` 已于 2026-11-11 由 B 路删除）、26.0 见
`DylixResources/DownloadResources.json`（sdk26，
43,195,711 字节，sha256 `3671d08c…`，dylib.cn）。

## 4. 加载时序要求（不可违反）

1. **App 启动早期完成 dlopen**：原 Dylix 在每次构建开始时
   （runProof，今 `-[DylixCompilerEngine build]`）先
   `dlopen(libLLVM) → dlopen(clang) → dlopen(lld)`（RTLD_NOW|RTLD_GLOBAL，
   逐个记日志 `loaded` / dlerror），随后才跑任何编译命令。
   `runToolOutput` 每次调用也会 dlopen 对应 framework（dlopen 有缓存，
   重复加载返回同一句柄）。
2. **第一次编译前必须就绪**：`cc1_main`（`_Z8cc1_mainN4llvm8ArrayRefIPKcEES2_Pv`）
   与 lld Mach-O link（`_ZN3lld5macho4linkEN4llvm8ArrayRefIPKcEEbRNS1_11raw_ostreamES7_`）
   是 `dlsym` 取的；找不到即返回 127，构建在第一条 clang 命令处失败。
   不要把预加载推迟到“用户第一次点构建之后”——构建内第一次
   `runTool` 依赖它。
3. **LLVM 全局状态必须保留**：引擎直接调 `cc1_main` 而不是 clang
   driver 的 `main`，注释原文：避免 driver 的 InitLLVM 析构使 LLVM
   进程级 pass registry 在多个源文件之间失效。每次 cc1 调用前后调
   `_ZN4llvm2cl25ResetAllOptionOccurrencesEv` 与
   `_ZN4llvm26remove_fatal_error_handlerEv`（`invokeTool`，原样保留）。
4. **每条工具调用跑在独立 pthread 上**（`invokeTool` + `ios_switchSession` /
   `ios_setStreams` + `pthread_cleanup_push(finishTool)`），`joinMainThread = true`。
   编译是长耗时同步调用，必须在后台线程跑（引擎内部已用
   `QOS_CLASS_USER_INITIATED` 队列），进度回调跳回主线程。
5. **环境变量**：引擎在构建内 `setenv("SYSROOT"/"APPDIR"/"PERL5LIB",
   bundlePath[/Perl])`，并 `chdir(build目录)`。`PERL5LIB` 指向 bundle 内
   `Perl/`，Logos 才能找到 iOS 版 Perl 模块。
6. **不要混用 RTLD_LOCAL**：Dylix 全程用 `RTLD_GLOBAL`，iSH 内核侧也
   dlopen 大量符号；两套加载逻辑不要互相覆盖符号（桥接评估 §3.2(a)
   的风险点，合并时逐项检查）。

## 5. 模拟器与真机的差异

| 维度 | 真机（arm64） | 模拟器（x86_64 / arm64 sim） |
|---|---|---|
| perl framework | 拷进包，Logos 用 bundle 内 Perl 5.34 | **不拷进包**；Logos 只能走 `--test-logos-preprocessed` 宿主预处理分支（测试夹具），或缺失即失败 |
| xcframework slice | ios-arm64 | ios-x86_64-simulator |
| 产物可用性 | 产出的 arm64 dylib/deb 可装机验证 | 只能验证“编得过 + 签名验证过”流程，不能装机 |
| arm64e | LLD 14 接受 `-arch arm64e` 但输出 ARM64_ALL；引擎显式拒绝（cpusubtype != 2 即删产物，见 VERIFICATION.md） | 同左 |
| SDK 26.0 + C++ | C++ 源文件时 C++ 标准库头文件回落 16.4（`main.m:656`，引擎内原样），平台头文件/链接器存根仍用 26.0 | 同左 |

## 6. 已知缺口（未完成项，不是“已解决”）

1. **DXResourceStore 缺失**：`SDKResources.m` 引用的
   `DXResourceStore.h`（`+directory` / `+shared` / `-fetch:completion:` /
   `+verifiedPath:error:`，旧 `App/AI/Resources/DXResourceStore.h`）在
   dylix-new 里不存在（2026-11-11 全树 grep 零命中）。SDK 26.0 的可选
   下载路径（信号量等 1810 s、缺失报错引导）因此**无法链接**，
   16.4 路径不受影响（不走 DXResourceStore）。归属：AI/Resources 侧
   lane（L5 接入时补）。不要写 stub 顶替。
2. **TFAIBuildCheckpoint / TFScreenAwake 缺失**：引擎调用的
   `TFAIBuildInputFingerprint / TFAIBuildRestoreObject / TFAIBuildSaveObject`
   与 `TFScreenAwakeSet` 同样不在新树（零命中）。声明集中在
   `DylixCompilerDependencies.h`（签名与旧头文件一字相同），实现随
   其 owning lane 到来。缺 checkpoint 只丢“断点续编”优化，不丢构建；
   缺 TFScreenAwake 只丢构建期防锁屏，不断构建。
3. **commands.plist 等 bundle 资源未进 Xcode 工程**：`scripts/build.py`
   是 Dylix 旧单体构建脚本（ROOT-relative，期望 `Resources/SDK` 等旧
   路径），**不是**新 Xcode 工程的构建步骤。新工程（L1）必须把 §3 的
   frameworks 与资源（commands.plist、SDK.zip + SDKResource.plist、
   Perl/logos/ClangInclude/Include/VendorFrameworks）配进 target，否则
   引擎在真机上 dlopen 即失败。
4. **sdk26 裁剪清单未核实**：43 MB 裁剪版 zip 与仓库内 275 MB
   `LocalSDKs/iPhoneOS26.0.sdk` 的文件级 diff 没做过（清单 §4 第 3 项）。
   首次用裁剪版构建前必须按 VERIFICATION.md §V-3 做 diff。
5. **DylixCore 尚未挂进 Dylix.xcodeproj**：2026-11-11 检查，
   `project.pbxproj` 与 `DylixApp-Bridging-Header.h` 中无 DylixCore 引用
   （L1 负责：加文件进 target +  bridging header 加 `#import "DylixCore.h"`）。
