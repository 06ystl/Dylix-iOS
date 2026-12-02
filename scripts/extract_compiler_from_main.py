#!/usr/bin/env python3
"""Split Dylix App/main.m (a5564965) into DylixCore engine + thin controller.

Mechanical, auditable extraction — no hand retyping of the build pipeline:
- DylixCompilerEngine.m  <- main.m:29-150 static helpers + runProof body (559-856)
- DylixCompilerController.m <- main.m:157-207 UI helpers + 209-558 controller methods
  + an authored -runProof that only wires the engine (see below).
Run from anywhere; paths are repo-absolute. Idempotent.
"""
import pathlib, re, sys

SRC = pathlib.Path.home() / "workspace/research/dylix-v1.1.1/App/main.m"
DST = pathlib.Path.home() / "workspace/dylix-new/DylixCore"
lines = SRC.read_text().splitlines(keepends=True)
assert len(lines) == 983, len(lines)

def text(a, b):  # 1-based inclusive
    return "".join(lines[a-1:b])

# ---- sanity anchors (line numbers from the re-verified new tree) ----
assert lines[28].startswith("static void TMCLog"), lines[28]
assert lines[150].strip() == "}", lines[150]
assert lines[156].startswith("@interface TMCLocalFolders"), lines[156]
assert lines[208].startswith("@implementation CompilerController"), lines[208]
assert lines[558].startswith("- (void)runProof"), lines[558]
assert lines[854].strip() == "}", lines[854]
assert lines[855].strip() == "@end", lines[855]

helpers = text(29, 151)
# projectConfig/sourcePaths become visible: controller + engine share them.
helpers = helpers.replace("static NSDictionary *projectConfig(NSString *root) {",
                          "NSDictionary *DylixCompilerProjectConfig(NSString *root) {")
helpers = helpers.replace("static NSArray<NSString *> *sourcePaths(NSString *root) {",
                          "NSArray<NSString *> *DylixCompilerSourcePaths(NSString *root) {")
helpers = helpers.replace("NSDictionary *config = projectConfig(root);",
                          "NSDictionary *config = DylixCompilerProjectConfig(root);")
assert "static NSDictionary *projectConfig" not in helpers
assert "static NSArray<NSString *> *sourcePaths" not in helpers

ui_helpers = text(157, 207)
assert ui_helpers.rstrip().endswith("@end")

methods = text(209, 558)
assert methods.startswith("@implementation CompilerController")
assert methods.rstrip().endswith("}"), methods[-200:]
# runProof (559-856) is NOT in methods; it moves to the engine.
methods = methods.replace("CompilerController", "DylixCompilerController")
# Explicit ivar: the setter is overridden below to forward into the engine.
methods = methods.replace("@implementation DylixCompilerController",
                          "@implementation DylixCompilerController\n@synthesize cancelRequested = _cancelRequested; // setter is overridden below to forward into the engine",
                          1)
methods = methods.replace("sourcePaths(dest)", "DylixCompilerSourcePaths(dest)")
methods = methods.replace("NSDictionary *config = projectConfig(dest);",
                          "NSDictionary *config = DylixCompilerProjectConfig(dest);")
assert "CompilerController" not in methods.replace("DylixCompilerController", "")
assert "projectConfig(dest)" not in methods and "sourcePaths(dest)" not in methods

# ---- engine: runProof body -> -build, UI stripped, logic untouched ----
body = text(559, 856)  # - (void)runProof { ... } (no @end)
body = body.replace("- (void)runProof {", "- (void)build {", 1)
# 1. Navigation / toolbar state stays in the controller; delete those stmts.
body = re.sub(r"self\.navigationItem\.[^;]+;", "", body)
body = re.sub(r"\(\(UIBarButtonItem \*\)self\.toolbarItems\.firstObject\)\.enabled\s*=\s*(YES|NO);", "", body)
assert "navigationItem" not in body and "toolbarItems" not in body
# 2. console.text writes -> statusTextHandler (same strings, same thread).
body = body.replace('self.console.text = @"已有构建正在执行，请等待当前任务完成。";',
                    'if (self.statusTextHandler) self.statusTextHandler(@"已有构建正在执行，请等待当前任务完成。");')
body = body.replace('self.console.text = @"执行 IPA 内嵌编译器…\\n";',
                    'if (self.statusTextHandler) self.statusTextHandler(@"执行 IPA 内嵌编译器…\\n");')
body = body.replace('self.console.text=[@"创建构建目录失败：" stringByAppendingString:directoryError.localizedDescription];',
                    'if (self.statusTextHandler) self.statusTextHandler([@"创建构建目录失败：" stringByAppendingString:directoryError.localizedDescription]);')
body = body.replace('self.console.text=failure[@"packageError"];',
                    'if (self.statusTextHandler) self.statusTextHandler(failure[@"packageError"]);')
body = body.replace('self.console.text = @"Logos 执行失败，请点击导出结果，保存 build.log 以便排查。";',
                    'if (self.statusTextHandler) self.statusTextHandler(@"Logos 执行失败，请点击导出结果，保存 build.log 以便排查。");')
body = body.replace('self.console.text=sdkError.localizedDescription;',
                    'if (self.statusTextHandler) self.statusTextHandler(sdkError.localizedDescription);')
body = body.replace('self.console.text=namingError.localizedDescription;',
                    'if (self.statusTextHandler) self.statusTextHandler(namingError.localizedDescription);')
body = body.replace('dispatch_async(dispatch_get_main_queue(), ^{ self.console.text = label;',
                    'dispatch_async(dispatch_get_main_queue(), ^{ if (self.statusTextHandler) self.statusTextHandler(label);')
body = body.replace('self.console.text = [NSString stringWithFormat:',
                    'if (self.statusTextHandler) self.statusTextHandler([NSString stringWithFormat:')
assert "self.console" not in body, [l for l in body.splitlines() if "self.console" in l]
# 3. Keep the final report reachable from Swift: record it when written.
body = body.replace(
    '[[NSJSONSerialization dataWithJSONObject:failure options:0 error:nil] writeToFile:[build stringByAppendingPathComponent:@"report.json"] atomically:YES];',
    '[[NSJSONSerialization dataWithJSONObject:failure options:0 error:nil] writeToFile:[build stringByAppendingPathComponent:@"report.json"] atomically:YES];\n        self.lastReport = failure;')
body = body.replace(
    '[[NSJSONSerialization dataWithJSONObject:failure options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[build stringByAppendingPathComponent:@"report.json"] atomically:YES];',
    '[[NSJSONSerialization dataWithJSONObject:failure options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[build stringByAppendingPathComponent:@"report.json"] atomically:YES];\n        self.lastReport = failure;')
body = body.replace(
    'NSData *json = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];',
    'self.lastReport = [report copy];\n        NSData *json = [NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted error:nil];')
assert body.count("self.lastReport") == 4, body.count("self.lastReport")

engine_m = """\
// DylixCompilerEngine.m — build engine split out of Dylix App/main.m (a5564965).
// Source lines: static helpers main.m:29-150, -runProof body main.m:559-856.
// Only mechanical changes vs. the original (see split log in the lane-3 report):
//  - projectConfig/sourcePaths renamed DylixCompiler* and made visible;
//  - self.console.text writes became statusTextHandler calls (same strings);
//  - navigationItem/toolbar enable-disable deleted (controller owns UI state);
//  - lastReport is recorded when report.json is written.
// Everything else — dlopen/cc1/lld/Logos/SDK fallback/link/pack/sign-verify
// order, flags, rpaths, failure paths — is verbatim. Do not "improve" it here;
// behaviour changes belong in a new version with a regression run.
#import "DylixCompilerEngine.h"
#import <ios_system/ios_system.h>
#import <mach-o/loader.h>
#import <dlfcn.h>
#import <pthread.h>
#import "DylibSignature.h"
#import "SDKResources.h"
#import "DebPackage.h"
#import "PackageLinking.h"
#import "OutputNaming.h"
#import "ArchiveImport.h"
#import "RuntimeDiagnostics.h"
#import "DylixCompilerDependencies.h"

""" + helpers + """
@implementation DylixCompilerEngine

""" + body + """
@end
"""
(DST / "DylixCompilerEngine.m").write_text(engine_m)

controller_m = """\
// DylixCompilerController.m — thin UI shell split out of Dylix App/main.m (a5564965).
// Source lines: TMCLocalFolders/TMCArchiveProjectList main.m:157-207,
// CompilerController methods main.m:209-558 (class renamed, nothing else).
// -runProof below is the only authored method: it wires this controller's
// public interface (buildProgress/buildCompletion/importSource/exportResult)
// to DylixCompilerEngine and restores button state on completion. The build
// pipeline itself lives in DylixCompilerEngine.m; this file must stay UI-only.
#import "DylixCompilerController.h"
#import "DylixCompilerEngine.h"
#import "ArchiveImport.h"
#import "LinkSupport.h"
#import "GlassSupport.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "../Vendor/MBProgressHUD/MBProgressHUD.h"

@interface DylixCompilerController ()
@property (nonatomic, strong) DylixCompilerEngine *engine;
@end

""" + ui_helpers + "\n" + methods + """
// Forward cancel requests into the running engine (originally the same object
// read self.cancelRequested inside the build worker loop).
- (void)setCancelRequested:(BOOL)cancelRequested {
    _cancelRequested = cancelRequested;
    self.engine.cancelRequested = cancelRequested;
}

- (void)runProof {
    if (TMCBuildIsRunning()) {
        self.console.text = @"已有构建正在执行，请等待当前任务完成。";
        return;
    }
    if (!self.engine) self.engine = [DylixCompilerEngine new];
    DylixCompilerEngine *engine = self.engine;
    engine.importedProject = self.importedProject;
    engine.importedSource = self.importedSource;
    engine.checkpointCacheDirectory = self.checkpointCacheDirectory;
    self.cancelRequested = NO;
    self.hasBuilt = YES;
    self.lastPackage = nil;
    __weak typeof(self) weakSelf = self;
    engine.statusTextHandler = ^(NSString *text) { weakSelf.console.text = text; };
    engine.buildProgress = ^(NSString *label, double fraction) {
        if (weakSelf.buildProgress) weakSelf.buildProgress(label, fraction);
    };
    engine.buildCompletion = ^(BOOL success) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.hasBuilt = engine.hasBuilt;
        strongSelf.lastBuild = engine.lastBuild;
        strongSelf.lastPackage = engine.lastPackage;
        strongSelf.navigationItem.rightBarButtonItem.enabled = YES;
        strongSelf.navigationItem.leftBarButtonItem.enabled = YES;
        ((UIBarButtonItem *)strongSelf.toolbarItems.firstObject).enabled = YES;
        if (strongSelf.buildCompletion) strongSelf.buildCompletion(success);
    };
    self.navigationItem.rightBarButtonItem.enabled = NO;
    self.navigationItem.leftBarButtonItem.enabled = NO;
    ((UIBarButtonItem *)self.toolbarItems.firstObject).enabled = NO;
    [engine build];
}
@end
"""
(DST / "DylixCompilerController.m").write_text(controller_m)
print("wrote", DST / "DylixCompilerEngine.m", len(engine_m), "bytes")
print("wrote", DST / "DylixCompilerController.m", len(controller_m), "bytes")
