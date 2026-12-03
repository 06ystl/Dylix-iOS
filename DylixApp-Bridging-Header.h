//
//  DylixApp-Bridging-Header.h
//  DylixApp
//
//  Bridging header for importing C code into Swift
//

#ifndef DylixApp_Bridging_Header_h
#define DylixApp_Bridging_Header_h

// CommonCrypto: PBKDF2 for the backup passphrase KDF (BackupCrypto.swift).
// CryptoKit has no PBKDF2 and the SDK ships no Argon2, so this is the
// dependency-free path sanctioned by docs/backup-restore-design.md §5.2.
#import <CommonCrypto/CommonKeyDerivation.h>

// Legacy Dylix gzip-tar backup inspection/scheduling bridge.
#import "DylixFeatures/Data/DXBackup.h"

// iSH umbrella header (includes all necessary headers)
#include "ish/ish.h"

// [Dylix lane 5] fakefs import/export (tools/fakefs.c, built into
// libish_rootfs.a by scripts/build_ish.py). Used by DylixRootCatalog
// to import a verified Alpine tar.gz into a fresh fakefs tree
// on-device (first install of 3.22, and version switches via
// scheduleRootVersion). Without this include the Swift side cannot
// see fakefs_import.
#include "tools/fakefs.h"

// Additional headers not in umbrella
#include "fs/devices.h"

// ISH Kernel Wrapper
#import "ISHKernel.h"

// ISH Shell Executor (pipe-based process execution)
#import "ISHShellExecutor.h"

// [v2.1 FIX1] ISHInteractiveProcess (iSH/ISHInteractiveProcess.h): the
// per-process PTY/raw spawn engine DylixPTYSessionTable is built on.
// Foundation-only header; without this import the Swift side cannot
// see the class at all (Xcode Archive 2026-12-01: "cannot find
// 'ISHInteractiveProcess' in scope").
#import "ISHInteractiveProcess.h"

// Native Offloads (native offload handlers for iSH commands)
#import "FFmpegOffload.h"
#import "NativeOffloadUtils.h"
#import "CalendarOffload.h"
#import "LocationOffload.h"
#import "WeatherOffload.h"
#import "VisionOffload.h"
#import "OpenOffload.h"
#import "ClipboardOffload.h"
#import "AlarmOffload.h"

// In-process touch driver used by debug JSON-RPC automation.
#import "FLEXDylixTouchDriver.h"
#import "AutoTouch.h"

// Hang Detector (main-thread hang detector with stack capture).
// Available in both Debug and Release; runtime-gated by HangDetector +start.
#import "HangDetector.h"

// Signal/exception handler — captures crash stacks to disk for next-launch report.
#import "CrashSignalHandler.h"
#import "CrashBreadcrumbs.h"

// Safe KVC wrapper — @try/@catch for private WebKit preference keys.
#import "SafeKVCSetTrue.h"

// NSFileHandle write wrapper that catches NSException (avoids process abort
// when the reader thread hits a closed pipe / invalid fd / full disk).
#import "FileHandleSafeWrite.h"
#import "ObjCExceptionCatcher.h"

// Reentrancy guard for -[NSTextContainer setSize:] to prevent TextKit1
// fillLayoutHole storms (0x8BADF00D scene-update watchdog).
#import "NSTextContainerSetSizeGuard.h"

// CppJieba Chinese word segmentation (ObjC++ wrapper)
#import "JiebaWrapper.h"

// [G-1 wiring 2026-11-11] DylixCore umbrella (engine, controller, Theos
// parser, .deb packaging, SDK selection, pipeline helpers) plus the
// App-root utility headers moved into DylixCore/ (Studio / StorageSpace /
// CompatibilityRepair). Found via Dylix target HEADER_SEARCH_PATHS.
#import "DylixCore.h"
#import "Studio.h"
#import "StorageSpace.h"
#import "CompatibilityRepair.h"

// [G-1/G-2 wiring 2026-11-11] ObjC AI backend (DylixAI/ObjC/): the 18 headers
// DylixObjCToolBackend.swift relies on, plus TFAISubtasks /
// TFAIToolAvailability (subtask runner + tool availability) and the G-3
// checkpoint / screen-awake headers. Found via HEADER_SEARCH_PATHS.
#import "AIContracts.h"
#import "AIV2Contracts.h"
#import "AIPolicy.h"
#import "TFAIISHRuntime.h"
#import "TFAIISHPreview.h"
#import "TFAIWebTools.h"
#import "TFAIAppControls.h"
#import "TFAIActionRegistry.h"
#import "TFAIAgentContext.h"
#import "TFAIBuildQueue.h"
#import "TFAIReadOnlyBrowser.h"
#import "TFAIMCP.h"
#import "TFAIToolRegistry.h"
#import "TFAIToolIsolation.h"
#import "TFAIBinary.h"
#import "TFAIContextProjection.h"
#import "TFAIDeveloperPrompt.h"
#import "TFAIAttachmentStore.h"
#import "TFAISubtasks.h"
#import "TFAIToolAvailability.h"
#import "TFAIBuildCheckpoint.h"
#import "TFScreenAwake.h"
#import "DXResourceStore.h"
#import "DylixAI/PromptHub/TFAIPromptHub.h"

// [merge-v2 stage2b wiring] Dylix Remote service (DylixAI/ObjC/Remote/):
// AppDelegate touches [DXRemoteService shared] at launch (the original
// starts it in finishLaunching) and DylixSettingsView wraps
// DXRemoteSettingsController() for the 局域网远程 settings page.
// Found via HEADER_SEARCH_PATHS (DylixAI/ObjC/Remote is listed).
#import "DXRemoteService.h"

// [merge-v2 stage3b] DXStudioWorkspace (declared in DXRemoteWorkspace.h)
// is the shared Studio adapter the Swift session binding rebinds as its
// project bridge (DylixSessionBinding.rebindRuntime); StudioEditor is
// the workspace-owner editor that adapter forwards build-service calls
// to — its Swift wrapper (DylixFeatures/Editor/DylixEditorView.swift)
// needs this import as well. Search paths cover both directories
// (DylixAI/ObjC/Remote, DylixFeatures/Editor).
#import "DXRemoteWorkspace.h"
#import "StudioEditor.h"
#import "HelpArticle.h"
#import "GitPATGuide.h"

// [merge-v2 stage3c wiring] Reverse-engineering page for DylixSettingsView:
// TFAIClassDumpController() (DylixFeatures/Reverse/TFAIClassDump.h — IPA
// header export page). The ObjC entry point is compiled into the app
// target; the settings row wraps it in UIViewControllerRepresentable.
// [v2.1 U2] The ObjC tool-center page (ex-TFAIISHHub.h) is retired; the
// settings tool-center row wraps the Swift DylixToolInstallView instead
// (see DylixSettingsView), so no Hub import remains here.
#import "TFAIClassDump.h"

// [v2.1 FIX1] TFAIClassDumpExecute (DylixFeatures/Reverse/
// TFAIClassDumpExecution.h, same directory as TFAIClassDump.h):
// the class-dump execution entry DylixObjCToolBackend calls.
// Foundation-only header.
#import "TFAIClassDumpExecution.h"

// [v2.1 FIX1] Persona (DylixAI/Persona/TFAIPersona.h): TFAIPersona /
// TFAIPersonaStore / TFAIPersonaEngine, the begin/end marker
// constants and the TFAIPersonasSorted C function — everything
// PersonaBridge.swift mirrors. Foundation-only header; no Swift
// type in the tree reuses these names (the Swift value type is
// DylixPersonaRecord, the UI store is DylixPersonaStore).
#import "TFAIPersona.h"

// [v2.1 FIX1] DXFlexBridge (DylixFeatures/FLEX/DXFlexBridge.h):
// per-session FLEX snapshot context + operation queue that
// DylixObjCToolBackend's flex tools call. Foundation-only header.
#import "DXFlexBridge.h"

// Folder-picker signing metadata diagnostics used by the mounted-folders UI.
#import "DylixAI/ObjC/Attachments/TFAIDirectoryPickerDiagnostics.h"

// Incoming records and the Objective-C share extension's transfer queue.
#import "TFIncoming.h"
#import "TFShareGroups.h"
#import "DylixCompilerController.h"
#import "DylixFeatures/ShareExtension/TFShareFolderArchive.h"
#import "DylixFeatures/Editor/ProjectSafety.h"

// LiveActivity bridge (DylixFeatures/LiveActivity/): dlopen-based updater.
#import "TFAILiveActivity.h"

// Git account and repository settings controller (DylixFeatures/Git).
#import "GitUI.h"

#endif /* DylixApp_Bridging_Header_h */

// rclone static library (deps/frameworks/Rclone.xcframework) — see RcloneBridge.swift
#import "librclone.h"
