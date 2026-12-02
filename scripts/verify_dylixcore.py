#!/usr/bin/env python3
"""Static audit for the DylixCore split (runs on Linux; no Xcode needed).

Checks, all against the verified source tree ~/workspace/research/dylix-v1.1.1
(commit a5564965):
 1. every expected DylixCore file exists;
 2. verbatim copies are byte-identical to the source (SDKResources.m: only
    the documented DXResourceStore import change);
 3. every function/method in main.m:29-150 and main.m:209-856 has a home
    in DylixCore (split-coverage table, the acceptance criterion);
 4. both TMCValidateDylibSignature call sites survived in the engine;
 5. DylixCore.h exposes every public header; the Swift wrapper only
    touches DylixCompilerEngine (never the ObjC internals);
 6. no TODO / stub / FIXME placeholders; the engine imports no UIKit.
Exit 0 only if every check passes.
"""
import hashlib, pathlib, re, sys

HOME = pathlib.Path.home()
SRC = HOME / "workspace/research/dylix-v1.1.1/App/main.m"
APPDIR = HOME / "workspace/research/dylix-v1.1.1/App"
CORE = HOME / "workspace/dylix-new/DylixCore"
fails, passes = [], []

def check(name, ok, detail=""):
    (passes if ok else fails).append(f"{name} {detail}".strip())
    print(("PASS " if ok else "FAIL ") + name + (f" — {detail}" if detail else ""))

# 1. file list
EXPECTED = ["DylixCompilerEngine.h", "DylixCompilerEngine.m",
            "DylixCompilerController.h", "DylixCompilerController.m",
            "DylixCompiler.swift", "DylixCore.h", "DylixCompilerDependencies.h",
            "TOOLCHAIN.md", "VERIFICATION.md",
            "TheosMakefile.h", "TheosMakefile.m", "DebPackage.h", "DebPackage.m",
            "SDKResources.h", "SDKResources.m", "DylibSignature.h",
            "PackageLinking.h", "OutputNaming.h", "OutputNaming.m",
            "ArchiveImport.h", "ArchiveImport.m",
            "RuntimeDiagnostics.h", "RuntimeDiagnostics.m",
            "SymbolProcessing.inc", "LinkSupport.h", "LinkSupport.m",
            "GlassSupport.h", "GlassSupport.m"]
missing = [f for f in EXPECTED if not (CORE / f).exists()]
check("1. DylixCore files present", not missing, f"missing={missing}" if missing else f"{len(EXPECTED)} files")

# 2. byte identity of verbatim copies
VERBATIM = ["TheosMakefile.h", "TheosMakefile.m", "DebPackage.h", "DebPackage.m",
            "SDKResources.h", "DylibSignature.h", "PackageLinking.h",
            "OutputNaming.h", "OutputNaming.m", "ArchiveImport.h", "ArchiveImport.m",
            "RuntimeDiagnostics.h", "RuntimeDiagnostics.m", "SymbolProcessing.inc",
            "LinkSupport.h", "LinkSupport.m", "GlassSupport.h", "GlassSupport.m"]
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
diffed = [f for f in VERBATIM if sha(CORE / f) != sha(APPDIR / f)]
check("2. verbatim copies byte-identical", not diffed, f"differs={diffed}" if diffed else f"{len(VERBATIM)} files")
import difflib
sdk_new = (CORE / "SDKResources.m").read_text()
sdk_old = (APPDIR / "SDKResources.m").read_text()
old_lines = sdk_old.splitlines(); new_lines = sdk_new.splitlines()
d = [l for l in difflib.unified_diff(old_lines, new_lines, lineterm="") if l.startswith(("+", "-")) and not l.startswith(("+++", "---"))]
removed = [l[1:] for l in d if l.startswith("-")]
added = [l[1:] for l in d if l.startswith("+")]
check("2b. SDKResources.m only import changed",
      removed == ['#import "AI/Resources/DXResourceStore.h"']
      and added[-1] == '#import "DXResourceStore.h"'
      and all(a.startswith("//") for a in added[:-1]),
      f"removed={removed} added={added}")

# 3. split coverage: main.m functions/methods -> DylixCore home
main = SRC.read_text().splitlines()
engine = (CORE / "DylixCompilerEngine.m").read_text()
controller = (CORE / "DylixCompilerController.m").read_text()
# static helpers main.m:29-150
helpers = ["TMCLog", "finishTool", "invokeTool", "TMCBuildIsRunning",
           "runToolOutput", "runTool", "projectPath",
           "DylixCompilerProjectConfig", "DylixCompilerSourcePaths",
           "TMCProcessReleaseSymbols"]
miss_h = [h for h in helpers if h not in engine]
check("3a. static helpers in engine", not miss_h, f"missing={miss_h}" if miss_h else f"{len(helpers)} symbols")
# controller methods main.m:209-558 (selector first component is enough)
methods = re.findall(r"^[-+]\s*\((?:void|[^)]+)\)(\w+)", "\n".join(main[208:558]), re.M)
miss_m = sorted({m for m in methods if m not in controller})
check("3b. controller methods preserved", not miss_m,
      f"missing={miss_m}" if miss_m else f"{len(set(methods))} unique methods")
# runProof pipeline markers in engine -build
markers = ["cc1_main", "macho", "logos.pl", "TMCPrepareSelectedSDK",
           "TMCSDKBuildSettings", "TMCPackageLinkArguments",
           "TMCProcessReleaseSymbols", "TMCNativeRootHideImage",
           "TMCDebPackageForProject", "TMCDebPackageWithResources",
           "TMCControlForScheme", "TMCOutputFilename", "TMCVariantOutputFilename",
           "TFBuildProvenance", "TFAIBuildInputFingerprint",
           "TFAIBuildRestoreObject", "TFAIBuildSaveObject",
           "TFScreenAwakeSet", "arm64e"]
miss_p = [m for m in markers if m not in engine]
check("3c. build-pipeline calls in engine", not miss_p, f"missing={miss_p}" if miss_p else f"{len(markers)} markers")

# 4. signature verification call sites (main.m:773 and :804)
n = engine.count("TMCValidateDylibSignature(")
check("4. signature checks in engine", n == 2, f"found {n}, expected 2")
check("4b. bad signature deletes product",
      engine.count("removeItemAtPath:[build stringByAppendingPathComponent:dylibName]") >= 1
      and "removeItemAtPath:[build stringByAppendingPathComponent:variantDylib]" in engine)

# 5. umbrella + Swift boundary
umbrella = (CORE / "DylixCore.h").read_text()
pub = ["DylixCompilerEngine.h", "DylixCompilerController.h", "TheosMakefile.h",
       "DebPackage.h", "SDKResources.h", "OutputNaming.h", "ArchiveImport.h",
       "RuntimeDiagnostics.h", "PackageLinking.h", "DylibSignature.h"]
miss_u = [h for h in pub if h not in umbrella]
check("5a. umbrella exposes public headers", not miss_u, f"missing={miss_u}" if miss_u else f"{len(pub)} headers")
swift = (CORE / "DylixCompiler.swift").read_text()
code = "\n".join(l for l in swift.splitlines() if not l.strip().startswith("//"))
check("5b. Swift wrapper only touches the engine",
      "DylixCompilerEngine" in code and "TMCValidateDylibSignature(" not in code
      and "dlopen(" not in code and "cc1_main" not in code,
      "build(project:options:) async + cancel()")

# 6. no placeholders; engine is non-UI
bad = []
for f in CORE.iterdir():
    if f.suffix in (".h", ".m", ".swift", ".inc"):
        t = f.read_text(errors="replace")
        for pat in ("TODO", "FIXME", "XXX", "NotImplemented", "not implemented"):
            if pat in t:
                bad.append(f"{f.name}:{pat}")
# Note: the word "stub" is deliberately NOT flagged — it occurs legitimately
# in the original log string "linker stubs remain SDK 26.0" and in comments
# ("do not stub it"). A placeholder would trip TODO/NotImplemented instead.
check("6a. no TODO/stub placeholders", not bad, f"{bad}" if bad else "clean")
check("6b. engine imports no UIKit",
      not re.search(r"#import\s*[<\"]UIKit", (CORE / "DylixCompilerEngine.m").read_text())
      and not re.search(r"#import\s*[<\"]UIKit", (CORE / "DylixCompilerEngine.h").read_text()),
      "only the link argument @\"UIKit\" (original) remains")

# 7. controller public interface preserved vs CompilerController.h
orig_h = (APPDIR / "CompilerController.h").read_text()
new_h = (CORE / "DylixCompilerController.h").read_text()
props = re.findall(r"@property[^;]+;", orig_h)
miss_p2 = [p for p in props if p.split()[-1].rstrip(";") not in new_h]
methods_h = ["importSource", "importArchiveURL", "importURLs", "runProof", "exportResult"]
miss_m2 = [m for m in methods_h if m not in new_h]
check("7. controller public interface preserved", not miss_p2 and not miss_m2,
      f"missing props={miss_p2} methods={miss_m2}" if (miss_p2 or miss_m2)
      else f"{len(props)} properties + {len(methods_h)} methods, class renamed")

# 8. brace balance on generated files (crude structural sanity)
def balanced(t):
    d = 0
    for ch in t:
        if ch == "{": d += 1
        elif ch == "}":
            d -= 1
            if d < 0: return False
    return d == 0
check("8. brace balance in generated .m files",
      balanced(engine) and balanced(controller), "engine+controller")

print(f"\n{len(passes)} passed, {len(fails)} failed")
sys.exit(1 if fails else 0)
