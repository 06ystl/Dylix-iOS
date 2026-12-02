// StudioProjects.m — internal-project enumeration + resume-build entry.
//
// Verbatim extracts from Dylix v1.1.1 (a5564965, Build255). DO NOT edit the
// extracted lines to 'tidy' them; they are byte-identical to the originals.
//   - static helpers Docs/Projects/Config/Child/ControlName/ProjectName:
//     App/Studio.m lines 52-54, 56, 82-84 (only the direct dependencies of
//     TFAIInternalProjects; the rest of Studio.m was NOT moved here).
//   - TFAIInternalProjects: App/Studio.m lines 1435-1446.
//   - TFAIProjectID: previously extracted here from AIRuntime.m; the
//     extract was removed in merge-v2 stage 2a when AIRuntime.m itself
//     was ported (DylixAI/ObjC/Core/AIRuntime.m) — the single definition
//     now lives there, declared in DylixAI/ObjC/AIContracts.h:72.
//   - TMCStudioResumeBuild: App/Studio.m line 1680 (last line of the file).
//     Declared in DylixCore/Studio.h:44, called by
//     DylixAI/ObjC/Agent/TFAIBuildQueue.m (checkpoint resume).
//
// NOTE on [editor build]: TMCStudioResumeBuild calls [editor build].
// That method EXISTS in the new tree: DylixFeatures/Editor/StudioEditor.m:758
// `- (void)build{[self enqueueBuild:nil];}` is byte-identical to the original
// App/Studio.m:1201. Nothing was cut; no extraction was needed for -build.
//
// The static helpers are file-local (as in the original Studio.m), so this
// file does NOT also satisfy StudioEditor.m's own references to the same
// helpers (Docs/Projects/Config/Child/ProjectName/Message/Gold/JSONWrite) —
// that hoisting is separate integration work, already flagged in
// DylixFeatures/Editor/EDITOR.md. This file only closes the link gap for
// TFAIInternalProjects / TMCStudioResumeBuild.

#import <Foundation/Foundation.h>
#import "Studio.h"
#import "StudioEditor.h"
#import "AIContracts.h"
#import "AIV2Contracts.h"
#import "GitPreferences.h" // TMCGitLease (used by TFAIProjectID in AIRuntime.m)

// ---- App/Studio.m:52-54,56,82-84 (static helpers, verbatim) ----
static NSString *Docs(void) { return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject; }
static NSString *Projects(void) { NSString *p=[Docs() stringByAppendingPathComponent:@"Projects"]; [NSFileManager.defaultManager createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:nil]; return p; }
static NSDictionary *Config(NSString *p) { id v=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[p stringByAppendingPathComponent:@"MobileCompiler.json"]] ?: [NSData data] options:0 error:nil]; return [v isKindOfClass:NSDictionary.class]?v:@{}; }
static NSString *Child(NSString *root, NSString *relative);
static NSString *Child(NSString *root, NSString *relative) { if (relative.isAbsolutePath) return nil; NSString *base=root.stringByResolvingSymlinksInPath; NSString *p=[root stringByAppendingPathComponent:relative].stringByResolvingSymlinksInPath; return [p hasPrefix:[base stringByAppendingString:@"/"]]?p:nil; }
static NSString *ControlName(NSString *root){NSString *text=[NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:@"control"] encoding:NSUTF8StringEncoding error:nil];for(NSString *line in [text componentsSeparatedByString:@"\n"]){if([line hasPrefix:@"Name:"]){NSString *name=[[line substringFromIndex:5] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];if(name.length)return name;}}return nil;}
static NSString *ProjectName(NSString *p) { NSString *control=ControlName(p);if(control)return control;id n=Config(p)[@"name"]; return [n isKindOfClass:NSString.class]?n:[p.lastPathComponent hasPrefix:@"Imported-"]?@"导入工程":p.lastPathComponent; }

// ---- TFAIProjectID extract removed in merge-v2 stage 2a: the canonical
// definition now lives in DylixAI/ObjC/Core/AIRuntime.m (ported from
// Dylix v1.1.4 App/AI/Core/AIRuntime.m). ----

NSString *DylixProjectSourceRoot(NSString *container) {
 NSFileManager *fm = NSFileManager.defaultManager;
 if (![[fm attributesOfItemAtPath:container error:nil][NSFileType] isEqual:NSFileTypeDirectory]) return nil;
 NSString *name = container.lastPathComponent;
 NSString *marker = [container stringByAppendingPathComponent:@".dylix-project-layout"];
 if (![[fm attributesOfItemAtPath:marker error:nil][NSFileType] isEqual:NSFileTypeRegular]) return nil;
 NSString *record = [NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil];
 if (![record isEqual:name] || [name hasPrefix:@"."] || [@[@"builds", @"attachments"] containsObject:name.lowercaseString]) return nil;
 NSString *source = [container stringByAppendingPathComponent:name];
 return [[fm attributesOfItemAtPath:source error:nil][NSFileType] isEqual:NSFileTypeDirectory] ? source : nil;
}

// ---- App/Studio.m:1435-1446 (TFAIInternalProjects, verbatim) ----
NSArray<NSDictionary *> *TFAIInternalProjects(void) {
 NSMutableArray *items=[NSMutableArray new];NSFileManager *fm=NSFileManager.defaultManager;
 // Match the home screen: created projects and legacy imported projects.
 for(NSString *base in @[Projects(),Docs()])for(NSString *name in [fm contentsOfDirectoryAtPath:base error:nil]){
  if([name hasPrefix:@"."]||([base isEqual:Docs()]&&![name hasPrefix:@"Imported-"]))continue;
  NSString *root=Child(base,name);NSDictionary *a=root?[fm attributesOfItemAtPath:root error:nil]:nil;
  if(![a[NSFileType] isEqual:NSFileTypeDirectory])continue;
  if ([NSFileManager.defaultManager fileExistsAtPath:[root stringByAppendingPathComponent:@".dylix-project-attachment-owner"]]) continue;
  root = DylixProjectSourceRoot(root) ?: root;
  NSString *identifier=TFAIProjectID(root);if(!identifier)continue;
  [items addObject:@{@"id":identifier,@"name":ProjectName(root),@"root":root}];
 }
 return [items sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"name"] localizedStandardCompare:b[@"name"]];}];
}

// ---- App/Studio.m:1680 (TMCStudioResumeBuild, verbatim) ----
BOOL TMCStudioResumeBuild(NSString *root,UINavigationController *navigation){if(![root isKindOfClass:NSString.class]||!navigation)return NO;BOOL valid=NO;for(NSDictionary *project in TFAIInternalProjects())if([project[@"root"] isEqual:root])valid=YES;if(!valid)return NO;StudioEditor *editor=[StudioEditor new];editor.root=root;[editor loadViewIfNeeded];[navigation pushViewController:editor animated:YES];[editor build];return YES;}
