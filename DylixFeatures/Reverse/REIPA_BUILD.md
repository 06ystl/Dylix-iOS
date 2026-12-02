# REipa — Rust 静态库在 Mac 上怎么编

> 来源：Dylix v1.1.1（a5564965，Build255）。REipa 本次 delta 无改动；接法照原样保留。

## 是什么

- `Vendor/REipa/`：Rust workspace，版本 0.1.0，edition 2021（2026-11-11 之前另有一份逐字节相同的 `DylixFeatures/Reverse/REipa/`，已由 B 路删除，仅保留 `Vendor/REipa/` 为 canonical；本目录的构建命令已同步改到 `Vendor/REipa/`）。
  - `bridge/`：crate `tweakforge-classdump`，`crate-type = ["staticlib"]`，唯一对外产物。
  - `crates/reipa-macho`：Mach-O 解析（fat slice、load commands、linkedit、chained fixups、symtab）。
  - `crates/reipa-objc`：ObjC 元数据解析 + 类型编码解码。
  - `crates/reipa-image`：镜像处理（workspace 成员；bridge 不直接依赖它）。
  - `Cargo.lock`、`README-TweakForge.md`、`licenses/` 原样保留。
- ~~`Vendor/REipa/`（新树已有）与本目录的 `Reverse/REipa/` 是**逐字节相同的两份拷贝**（`diff -rq` 验证过）。这是本次迁移有意做的重复：任务要求把 bridge + crates 源码原样搬入 `DylixFeatures/Reverse/`。集成时必须定一个唯一 canonical 位置（二选一），另一份删除，否则两份迟早漂移。建议：以 `DylixFeatures/Reverse/REipa/` 为 L4 的 canonical，`Vendor/REipa/` 的去留由底座 lane 定。~~已处理（2026-11-11，B 路）：两份 `diff -rq` 无差异，`DylixFeatures/Reverse/REipa/` 已删，`Vendor/REipa/` 为唯一 canonical。

## C ABI（不要发明新接法）

Dylix 里 Rust 桥就是经 C ABI 暴露、ObjC 调 C 函数。三个导出函数（`bridge/src/lib.rs`，`#[no_mangle] pub unsafe extern "C"`）：

- `tf_classdump_visit_bytes(data, len, context, emit, error) -> i32`：流式输出，每声明调一次 `emit` 回调；成功 1，失败 0。
- `tf_classdump_bytes(data, len, error) -> *mut c_char`：整包输出；失败 NULL。
- `tf_classdump_free(value)`：释放上面两个函数返回的字符串（含 `*error`）。

C 头文件见本目录 `tweakforge_classdump.h`（Dylix 原树没有这个头文件，`TFAIClassDump.m` 是 inline `extern` 声明；本头文件由那两处原文转录，签名未变）。

行为（Rust 侧强制执行）：只解析、不加载、不执行镜像；加密镜像拒绝（`cryptid != 0`，报错 `ENCRYPTED: ...`）；输入 32 字节～4 GB；声明总数 ≤ 1,000,000；单声明 ≤ 4 MB；整包输出 ≤ 256 MB；无 ObjC 元数据时报 `NO_OBJC_METADATA`；独立 protocol 声明与纯 Swift 类型不导出。

## Mac 上怎么编（照抄 Dylix `scripts/build_classdump.py`）

```sh
# 前置：rustup + stable toolchain，需装 Apple target std：
rustup target add aarch64-apple-ios x86_64-apple-ios aarch64-apple-darwin
# 构建（--platform device|simulator|macos，默认 device）：
IPHONEOS_DEPLOYMENT_TARGET=15.0 cargo +stable build \
  --manifest-path Vendor/REipa/Cargo.toml \
  --package tweakforge-classdump --release --target <target>
cp Vendor/REipa/target/<target>/release/libtweakforge_classdump.a \
  build/classdump-<platform>/libtweakforge_classdump.a
```

| platform | target | 用途 |
|---|---|---|
| `device` | `aarch64-apple-ios` | 真机 IPA（默认） |
| `simulator` | `x86_64-apple-ios` | 模拟器 |
| `macos` | `aarch64-apple-darwin` | Mac 测试 |

- Release profile：`opt-level = 2`、`lto = "thin"`、`codegen-units = 1`、`panic = "unwind"`（见 workspace `Cargo.toml`）。
- 增量：Dylix 脚本按 mtime 判断——若 `build/classdump-<platform>/libtweakforge_classdump.a` 比所有 `.rs` / `Cargo.toml` / `Cargo.lock` / `build.rs` 都新，直接复用。
- Xcode 接线：把 `libtweakforge_classdump.a` 加入 Link Binary With Libraries；`TFAIClassDump.m` 调它时只需 `#import "tweakforge_classdump.h"`（本目录）。Rust 静态库本身不依赖系统 framework 之外的内容。

## ObjC 侧调用链（已搬入本目录）

- `TFAIClassDump.h/.m`：`TFAIClassDumpFile(input, output, ...)` 解 IPA、逐镜像调 `tf_classdump_visit_bytes` 写头文件、`TFAIClassDumpZip` 打包；输出 `index.json`（`backend: "REipa 0.1.0 · native in-process"`，`parserRevision: 97`——改动解析器行为时该数字要跟着涨，旧缓存按它失效）。
- `TFAIClassDumpExecution.h/.m`：`TFAIClassDumpStage`（IPA 附件暂存 + SHA-256 校验，目录 `Documents/AIClassDumpInputs/<uuid>/`，0700）、`TFAIClassDumpExecute`（执行 + 导出 ZIP 到 `Documents/ClassDumpExports/<jobID>.zip`）、`TFAIClassDumpExportURL`。执行全程持 `NSLock` 串行；IPA 上限 4 GB；旧版缓存（`parserRevision < 97`）会先移走再重建。
- 两个 `.m` 都用 `Vendor/libarchive-headers/archive.h`（新树 `Vendor/libarchive-headers/` 已有）做 zip 解包/打包；链接 `libarchive`（Dylix 主工程链接行里有 `-larchive`）。

## radare2 / r2ghidra 在哪

不在本文件：见 `REVERSETOOLS.md`。一句话：radare2 跑在 iSH guest 里，不链接进 iOS 应用；Dylix 侧适配器在 `TFAIISHRuntime.m`（沙箱 lane）。

## 未完成 / 需集成方做的事

1. 本机 Linux、无 Xcode、无 Rust Apple target：**没有编译过**，`libtweakforge_classdump.a` 未产出。验收办法是文件清单核对（本文件 + `tweakforge_classdump.h` + REipa 树哈希），不是“编译通过”。
2. ~~`Vendor/REipa` 与 `DylixFeatures/Reverse/REipa` 两份拷贝需集成时二选一（见上）。~~已处理（2026-11-11，B 路）：`DylixFeatures/Reverse/REipa/` 已删，仅保留 `Vendor/REipa/`；`tweakforge_classdump.h` 的注释路径已同步改到 `Vendor/REipa/bridge/src/lib.rs`。
3. `TFAIClassDump.m` 的 UI 部分（`TFAIClassDumpController`）依赖 AI 侧 UI 契约，属 AI lane 接线范围；本 lane 只保证执行体文件完整。
