// TFStudioReceived.m — Studio-side receive actions for the Incoming pipeline.
//
// Provenance: Dylix v1.1.4 (38b95e3c7a) App/Studio.m:1646-1649, where these
// three actions lived as file-scope functions of the monolithic Studio.m.
// The merge tree scattered Studio.m (StudioEditor.m / DylixCore/
// StudioProjects.m / DylixCore/StudioHelpers.inc), leaving the TFStudio*
// actions declared in TFIncoming.h and called from TFIncomingUI.m without
// an implementation. They get their own translation unit here, next to
// their callers in DylixAI/Incoming/.
//
// Adaptations vs the original (only these):
//  1. CompilerController -> DylixCompilerController in TFStudioImportReceived
//     (the merge tree's renamed class, DylixCore/DylixCompilerController.h —
//     its header prescribes exactly this call-site update; presentationHost /
//     importInProgress / importCompletion / importArchiveURL: / importURLs:
//     all exist there unchanged).
//  2. TFWorkspaceNavigation (App/WorkspaceSplit.inc:31 in the original)
//     drops its TFWorkspaceSplit branch: the merge tree has no
//     TFWorkspaceSplit class (the workspace split is a SwiftUI
//     NavigationSplitView — see Views/DylixRootTabView.swift). What remains
//     is the original's fallback expression, unchanged.
//  3. Message / OpenAISession / AssociateAISession are taken from
//     DylixCore/StudioHelpers.inc, the merge tree's shared copy of the
//     Studio.m file-statics, #included here exactly as StudioEditor.m and
//     its siblings include it (each translation unit gets private copies,
//     as in the original single-file Studio.m).

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "TFIncoming.h"
#import "AIContracts.h"
#import "AIV2Contracts.h"
#import "StudioEditor.h"
#import "DylixCompilerController.h"
#import "GitPreferences.h"
#import "GitService.h"
#import "ArchiveImport.h"
#import "GitAutomation.h"
#include "StudioHelpers.inc"

// ---- App/WorkspaceSplit.inc:31 (TFWorkspaceNavigation; TFWorkspaceSplit branch dropped, see note 2) ----
static UINavigationController *TFWorkspaceNavigation(UIViewController *controller){return [controller isKindOfClass:UINavigationController.class]?(id)controller:controller.navigationController;}

// ---- App/Studio.m:1646 (TFReceiveNavigation, verbatim) ----
static UINavigationController *TFReceiveNavigation(UIViewController *host){UIViewController *v=host;while(v.presentingViewController)v=v.presentingViewController;if([v isKindOfClass:UITabBarController.class])v=((UITabBarController *)v).selectedViewController;return TFWorkspaceNavigation(v);}

// ---- App/Studio.m:1647 (TFStudioOpenReceivedProject, verbatim) ----
void TFStudioOpenReceivedProject(UIViewController *host,NSString *root){UINavigationController *nav=TFReceiveNavigation(host);StudioEditor *editor=[StudioEditor new];editor.root=root;[nav pushViewController:editor animated:YES];}

// ---- App/Studio.m:1648 (TFStudioImportReceived; class renamed, see note 1) ----
void TFStudioImportReceived(UIViewController *host,NSURL *url,BOOL archive){if(!host||!url.isFileURL)return;UIViewController *owner=host.navigationController?:host;DylixCompilerController *active=objc_getAssociatedObject(owner,@selector(TF_receivedImporter));if(active.importInProgress){Message(host,@"项目正在导入",@"请等待当前导入完成后再试。");return;}DylixCompilerController *importer=[DylixCompilerController new];importer.presentationHost=host;objc_setAssociatedObject(owner,@selector(TF_receivedImporter),importer,OBJC_ASSOCIATION_RETAIN_NONATOMIC);__weak UIViewController *weakHost=host,*weakOwner=owner;importer.importCompletion=^(NSString *root){UIViewController *target=weakHost,*anchor=weakOwner;if(target)TFStudioOpenReceivedProject(target,root);if(anchor)objc_setAssociatedObject(anchor,@selector(TF_receivedImporter),nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);};if(archive)[importer importArchiveURL:url];else[importer importURLs:@[url]];}

// ---- App/Studio.m:1649 (TFStudioReceiveAttachments, verbatim) ----
void TFStudioReceiveAttachments(UIViewController *host,NSArray *entries,NSDictionary *record){if(!entries.count)return;UINavigationController *nav=TFReceiveNavigation(host);NSString *scope=record[@"storageProjectID"]?:@"general";if(record)TFAIFlushOpenSession(scope,record[@"id"]);dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSMutableDictionary *session=record?[TFAISessions loadSession:record[@"id"] project:scope]:[TFAISessions create:scope title:@"新会话"];NSError *error=nil;BOOL ok=NO;if(session){NSMutableArray *pending=[session[@"pendingAttachments"] isKindOfClass:NSArray.class]?[session[@"pendingAttachments"] mutableCopy]:[NSMutableArray new];if(pending.count+entries.count<=80){[pending addObjectsFromArray:entries];ok=[TFAISessions saveMetadata:@{@"pendingAttachments":pending} identifier:session[@"id"] project:scope error:&error];}else error=[NSError errorWithDomain:@"Incoming" code:1 userInfo:@{NSLocalizedDescriptionKey:@"会话待发送附件超过 80 项，请先清理部分附件。"}];}dispatch_async(dispatch_get_main_queue(),^{if(!ok){Message(host,@"会话附件未保存",error.localizedDescription?:@"会话已删除，请重新选择。");return;}UIViewController *presenter=host;while(presenter.parentViewController)presenter=presenter.parentViewController;void(^open)(void)=^{NSMutableDictionary *target=[session mutableCopy];target[@"incomingAttachments"]=entries;OpenAISession(nav,target,nil);};if(presenter.presentingViewController)[presenter dismissViewControllerAnimated:YES completion:open];else open();});});}

// [merge-v2 FIX9] StudioHelpers.inc declares MarkSaved (static forward
// declaration) and calls it from AIWorkspaceTool; every including TU
// must supply its own static definition, as StudioEditor.m and its
// siblings do. This file was the one includer missing it (Archive 19
// link error: _MarkSaved referenced from TFStudioReceived.o).
static void MarkSaved(NSString *root) { [[TMCGitAutomation shared] saved:root]; JSONWrite(@{@"lastSaved":@(NSDate.date.timeIntervalSince1970)},[root stringByAppendingPathComponent:@".studio-state.json"],nil); }
