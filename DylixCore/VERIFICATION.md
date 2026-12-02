# DylixCore 验证清单（VERIFICATION.md）

依据：迁移清单 §3 **危险 1**（进程内 Clang/LLD 编译链）与 **危险 5**
（LLD 签名 + 页哈希 + 三种打包形态）的验证方法，改写为 Mac 上逐项
执行的步骤。危险 1 的验证入口是“只搬编译入口 + SDKResources + 工具链
下载”，危险 5 是“三种形态各打一包 + 坏签名产物须被删”。

诚实前提：这台 Linux 沙箱没有 Xcode，**没有任何一项可以在这里执行**；
以下全部是 Mac（Xcode + 真机/模拟器）上的验收步骤，每项都有明确的
通过标准。不要在未执行的情况下把任何一项标为通过。
前置静态检查可在 Linux 跑：`python3 scripts/verify_dylixcore.py`
（文件清单 + 拆分对照 + import 完整性）。

## 0. 前置：静态核对（Linux 可跑，Mac 上也先跑）

```sh
cd ~/workspace/dylix-new
python3 scripts/verify_dylixcore.py
```

通过标准：全部检查 PASS（文件齐全、拷入文件与源树字节一致、
main.m:209-856 每个函数/方法都有去向、umbrella 头文件齐全、
Swift 包装只调引擎层、无 TODO/stub 占位）。

## V-1. 工具链下载与校验（危险 1 前置）

```sh
cd ~/workspace/dylix-new
python3 scripts/fetch_toolchain.py
ls Vendor/   # 应出现 clang.xcframework lld.xcframework libLLVM.xcframework \
             #   ios_system.xcframework perl.xcframework
```

通过标准：

- 整包 SHA-256 `8fd21764e9988d54bb24e356cfbd3093bac6c66825fd073ee9d38360bec9d6b4`、
  字节数 82,238,091，脚本不报错退出；
- 64 个 lock 文件逐项校验通过（脚本内做，失败即退出）；
- 二次运行识别已存在且一致的 xcframework（`Verified existing:`），不重复下载。

## V-2. 工程接线（L1 完成、L3 复核）

1. `Dylix.xcodeproj` 的 app target 包含 `DylixCore/` 全部 `.m` 文件
   （DylixCompilerEngine.m、DylixCompilerController.m、TheosMakefile.m、
   DebPackage.m、SDKResources.m、OutputNaming.m、ArchiveImport.m、
   RuntimeDiagnostics.m、LinkSupport.m、GlassSupport.m）；
2. `DylixApp-Bridging-Header.h` 加一行 `#import "DylixCore.h"`；
   （本 lane 未动该文件，见 TOOLCHAIN.md §6-5）
3. Header Search Paths 能找到 `DylixCore/` 与 `Vendor/libarchive-headers/`；
4. Framework Search Paths / Embed Frameworks 包含 §3 的 5 个 framework
   （真机 slice；模拟器用 simulator slice，perl 除外）；
5. Bundle 资源含 `commands.plist`、`SDK.zip` + `SDKResource.plist`、
   `Perl/`、`logos/`、`ClangInclude/`、`Include/`、`VendorFrameworks/`。

通过标准：Xcode 构建成功，零“file not found / undefined symbol”。
预期缺失（先修好再往下走）：DXResourceStore、TFAIBuildCheckpoint、
TFScreenAwake 三处实现未到齐时链接会报 undefined symbol ——
先由 owning lane 补齐，**不要**为过链接而写空实现。

## V-3. SDK 26.0 裁剪版 diff（危险 3，危险 1 的一部分）

```sh
# Mac 上：解开可下载的 sdk26 zip，与仓库内完整版逐文件比对
unzip -q ~/Downloads/sdk26-3671d08c6cc54298.zip -d /tmp/sdk26-cut
diff -rq /tmp/sdk26-cut ~/workspace/research/dylix-v1.1.1/LocalSDKs/iPhoneOS26.0.sdk \
  | tee /tmp/sdk26-diff.txt
```

通过标准：产出一份**被裁头文件/存根清单**（`/tmp/sdk26-diff.txt`），
确认被裁的只是文档/模拟器 slice/无用平台文件；若裁掉了
`usr/include/c++/v1`、`usr/include/stdio.h`、`System/Library/Frameworks`
等构建必需件，先停下修裁剪清单，不要直接进 V-4。

## V-4. 最小 Logos tweak 编译（危险 1 主项）

在模拟器或真机上，用启动参数跑内置样本（控制器 `viewDidLoad` 的
`--self-test-project` 分支，原样保留）：

```sh
# 方案 A（模拟器，Xcode scheme 的 Arguments 里加）：
--self-test-project --generated-logos
# 方案 B（真机，Logos 源码走 bundle 内 Perl）：
--self-test-project --multi
# 方案 C（对照组，不含 Logos 的纯 ObjC）：
--self-test-project
```

样本来源（`DylixResources/` 下已有）：`SampleLogosGenerated/`（已生成的
Logos 产物对照）、`SampleObjectiveC/`、`SampleMultiObjectiveC/`、
`FLEXProject/`（含 `.x` Logos 源与 Makefile）。

通过标准（逐项查 `Build-<uuid>/` 目录）：

- `build.log` 含 `BUILD STARTED`、`commands=…`、`Logos exit=0`、
  `SDK=16.4`（或 26.0）、`构建成功`；
- `report.json` 中 `success: true`、`signatureVerified: true`、
  `logos[].exit == 0`；
- `report.json` 的 dylib 条目 `cputype` 为 arm64、`filetype` 为 dylib；
- `TMCValidateDylibSignature` 通过（即产物**没有**在 :773 处被删；
  若失败，引擎会删 dylib 并在日志写 `签名验证失败：…`）。

## V-5. C++ 项目：SDK 26.0 + 16.4 头文件回落（危险 1）

编一个含 `.mm` 的项目，`MobileCompiler.json` 设 `sdkVersion: "26.0"`。

通过标准：

- `build.log` 出现 `C++ standard library headers: SDK 16.4 compatibility
  set for Clang 14 (platform headers/linker stubs remain SDK 26.0)`；
- 构建成功且签名验证通过；
- 再用同一项目设 `sdkVersion: "16.4"` 编一次，两次产物均可用。

## V-6. 三种打包形态各打一包（危险 5 主项）

同一工程（或三次构建）分别用 `packageSchemes` /
`MobileCompiler.json` 指定 `rootless`、`rootful`、`roothide`，或用
`TMCPackageScheme` 的 control 判定路径。检查 `Build-<uuid>/`：

| 形态 | 通过标准 |
|---|---|
| rootless | `report.json: packages[]` 含 rootless .deb；`variants[].signatureVerified == true`；`install_name` 为 `@rpath/<name>.dylib`；rpath `/var/jb/Library/Frameworks` |
| rootful | 同上；rpath `/Library/Frameworks`；`packageArch` 为 `iphoneos-arm` |
| roothide | 同上；`install_name` 为 `@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/<name>.dylib`；rpath `@loader_path/.jbroot/Library/Frameworks`；`TMCNativeRootHideImage` 通过（产物内无 `/var/jb` 引用、无未适配的 Substrate 路径）；`packageArch` 为 `iphoneos-arm64e`（注意：dylib 本身仍是 arm64，见 V-7） |

每种形态的 `report.json` 必须 `success: true` 且 `packages.count ==
packageSchemes.count`；任一形态的 dylib 在 :804 验证失败时该形态的
deb 不得生成、dylib 已被删除。

## V-7. 真机安装与加载（危险 5）

在测试设备上（按用户现有方式：TrollStore / 越狱，二选一，不新设），
逐个安装 V-6 的三个 .deb 并启动目标 App。

通过标准：

- 三个包都能安装、目标 App 正常启动、无闪退；
- FLEX 三指手势能打开（FLEX 1.0.4 随包，`DylixResources/FLEXPlugin/`）；
- FLEX 内推理设置按会话 thinking level 生效（Build255 行为）；
- `report.json` 中 `runtimeVerified` 仍为 `false` 是**预期**的
  （原实现只写死 `runtimeVerified: false`，宿主内验证未做）——
  不要把它当作失败，也不要顺手改成 true。

## V-8. 坏签名产物须被删（危险 5 负向项）

1. 取 V-4 任一成功产物 dylib，翻转一个字节后重新跑签名验证，
   或直接跑旧测试 harness（Mac）：
   ```sh
   python3 ~/workspace/research/dylix-v1.1.1/tests/DylibSignatureRun.py
   ```
   该脚本用 `xcrun clang` 生成一个 ad-hoc 签名 dylib 与一个无签名 dylib，
   再跑 `tests/DylibSignatureTests.m`（截断头、篡改页哈希、越界
   dataoff/datasize、三种形态的 `TMCPackageLinkArguments` 幂等性）。
   通过标准：输出 `PASS <N> dylib signature and scheme checks`，且
   无签名/被篡改的输入一律被拒。
2. 在新工程里复核删除语义：把一个已通过 :773 验证的 dylib 在打包前
   篡改（改一个字节），走一次打包流程。
   通过标准：`report.json: success == false`、`packageError` 为签名
   错误文案、被篡改的 dylib 已从 `Build-<uuid>/` 删除、deb 未生成。

## V-9. arm64e 拒绝路径（危险 1 附带）

`MobileCompiler.json` 设 `cpuArchitecture: "arm64e"` 编一次。

通过标准：构建失败，日志含 `当前内嵌 LLVM 14 链接器将 arm64e 输出…
…真正 arm64e ABI 需要更新链接器`，dylib 已被删除。
（这是原实现的已知限制，不是 bug；不要“修”成静默通过。）

## V-10. 回归启动参数（控制器行为）

- `--self-test`：启动即跑一次构建；
- `--repeat-builds`：10 次内按 1/3 次注入失败夹具、2/4 次恢复，
  `repeat-builds.json` 记录每次 `success` 与 build 目录；
  通过标准：成功/失败交替符合预期（第 2、4 次失败，其余成功），
  且失败后能恢复构建。
- `--test-project-path <dir>`（模拟器）：导入指定工程并跑构建，
  `TestImportResult.json` 的 `imported` 为 true。

## 未覆盖项（本清单不宣称覆盖）

- iSH 沙箱、终端、rootfs、AI 工具层（`build_project` 工具经
  `DylixCompiler.swift` 调引擎）的回归：归属 L4/L5 的清单；
- 性能/耗时基线（构建耗时与旧版对比）：Mac 上补测，未定阈值；
- 模拟器上 Logos 真实 Perl 路径：模拟器不含 perl framework，
  该路径只能在真机验证（见 TOOLCHAIN.md §5）。
