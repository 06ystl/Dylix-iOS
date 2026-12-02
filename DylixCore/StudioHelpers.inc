// StudioHelpers.inc — shared file-static helpers from App/Studio.m.
//
// Verbatim extracts from Dylix v1.1.1 (a5564965, Build255), App/Studio.m.
// This file exists because StudioEditor.m is a verbatim slice of Studio.m
// (lines 86-101, 102-130, 132-164, 166-203, 532-578, 632-654, 702-792,
// 795-1241) and calls the file-static helpers below, whose definitions were
// left behind in Studio.m. A static function is visible only in its own
// translation unit, so the copies in DylixCore/StudioProjects.m cannot
// satisfy StudioEditor.m; each .m that includes this file gets its own
// private copy, exactly as the original single-file Studio.m had one copy.
//
// Usage: #include "StudioHelpers.inc" once, near the top of the .m, after
// its #imports (DylixFeatures/Editor/StudioEditor.m does this). Do NOT
// #include this file in DylixCore/StudioProjects.m: it already defines
// Docs / Projects / Config / Child / ControlName / ProjectName itself,
// and including this file there would redefine them.
//
// What is in here, and why it is ordered this way:
//   - TFAIFlushOpenSession: extern declaration, Studio.m:48 verbatim.
//     Defined in App/AI/UI/TFAIChat.m (not yet ported); the declaration
//     lets OpenAISession compile, the link still waits on that lane.
//   - MarkSaved forward declaration: originally the ONLY line in this
//     file that is not verbatim from the original (two more declaration
//     blocks have since been added below it, same pattern: AssociateAI-
//     Session forward declaration + a StudioEditor category declaring
//     openAIRecord: / aiTool:arguments:completion:, which the scattered
//     translation units otherwise cannot see). ChangeProjectFile (Studio.m:514)
//     calls MarkSaved, which in StudioEditor.m is defined AFTER the
//     #include point (StudioEditor.m:44), so the call needs a declaration
//     first. Same pattern as the NameOK / Child forward declarations
//     the original already carries at Studio.m:55-56.
//   - Gold / Docs / Projects / Config / NameOK / Child /
//     ValidateProjectOptions / ValidateProject / JSONWrite / ControlName /
//     ProjectName / Message: Studio.m:51-85 verbatim. Dependency order
//     is preserved: NameOK and Child are forward-declared before
//     ValidateProjectOptions (which calls both); ControlName and Config
//     come before ProjectName (which calls both).
//   - FileColor / FileSymbol: Studio.m:456-471 verbatim.
//   - ChangeProjectFile: Studio.m:514-530 verbatim. Calls Child,
//     JSONWrite (both above) and MarkSaved (forward-declared above).
//   - AIWorkspaceTool: Studio.m:1448-1463 verbatim. Calls
//     TFAIInternalProjects (global, DylixCore/StudioProjects.m) and
//     NameOK / Projects (above).
//   - OpenAISession / AssociateAISession: Studio.m:1474-1489 verbatim.
//     They call TFAICreateRuntime / TFAIChatController /
//     TFAIConfigureChat / TFAISetSessionOpener (declared in
//     DylixAI/ObjC/AIContracts.h and AIV2Contracts.h, implementations
//     not yet ported) and AIWorkspaceTool / Message (above).
//
// Deliberately NOT in here: Label / Button / Stack / Glass / ApplyTheme /
// RecordRecent / MarkSaved / LastSaved / DiagnosticOffset / SavedTimeLabel /
// SyntaxTokens / RenderBuildLog and the Studio* classes — StudioEditor.m
// already defines them in its own slices, and redefining them here would
// be a duplicate-definition error in that file. Do not edit the extracted
// lines to 'tidy' them; they are byte-identical to the originals.

// ---- Added imports (NOT verbatim) ----
// The sections below were extracted from the monolithic Studio.m, whose
// translation unit saw every declaration in the app. Each TU that
// includes this file must therefore see the same declarations; importing
// them here (idempotent for TUs that already import them) makes this
// file self-sufficient instead of depending on each includer's imports.
//   AIContracts.h / AIV2Contracts.h: TFAIResult, TFAIRuntime,
//     TFAICreateRuntime, TFAIChatController, TFAIConfigureChat,
//     TFAISetSessionOpener, TFAISetProjectContext, TFAISessions,
//     TFAIInternalProjects, TFAIProjectID.
//   ArchiveImport.h: TMCPrepareImportedProject.
//   GitPreferences.h: TMCGitLease.  GitService.h: TMCGitService.
//   StudioEditor.h: StudioEditor (the category further below).
#import "AIContracts.h"
#import "AIV2Contracts.h"
#import "ArchiveImport.h"
#import "GitPreferences.h"
#import "GitService.h"
#import "StudioEditor.h"

// ---- App/Studio.m:48 (TFAIFlushOpenSession extern, verbatim) ----
extern void TFAIFlushOpenSession(NSString *,NSString *);

// ---- Added forward declaration (NOT verbatim; see header note) ----
static void MarkSaved(NSString *root);

// ---- Added declarations (NOT verbatim; see header note) ----
// AssociateAISession is defined at the bottom of this file but called by
// OpenAISession above it; in the monolithic Studio.m the definition order
// made this visible, in the scattered tree each including TU needs the
// forward declaration. The two StudioEditor methods are implemented in
// StudioEditor.m and were visible TU-wide in the monolith; they are
// declared here as a category so every TU that includes this file sees
// them. No behaviour change; declarations only.
static void AssociateAISession(UINavigationController *nav, NSDictionary *record, NSDictionary *project);
@interface StudioEditor (StudioHelpersDeclarations)
- (void)openAIRecord:(NSDictionary *)record;
- (void)aiTool:(NSString *)name arguments:(NSDictionary *)arguments completion:(TFAIResult)completion;
@end

// ---- App/Studio.m:51 (Gold, verbatim) ----
static UIColor *Gold(void) { return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t){return t.userInterfaceStyle==UIUserInterfaceStyleDark?[UIColor colorWithRed:.93 green:.77 blue:.52 alpha:1]:[UIColor colorWithRed:.43 green:.31 blue:.13 alpha:1];}]; }

// ---- App/Studio.m:52 (Docs, verbatim) ----
static NSString *Docs(void) { return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject; }

// ---- App/Studio.m:53 (Projects, verbatim) ----
static NSString *Projects(void) { NSString *p=[Docs() stringByAppendingPathComponent:@"Projects"]; [NSFileManager.defaultManager createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:nil]; return p; }

// ---- App/Studio.m:54 (Config, verbatim) ----
static NSDictionary *Config(NSString *p) { id v=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[p stringByAppendingPathComponent:@"MobileCompiler.json"]] ?: [NSData data] options:0 error:nil]; return [v isKindOfClass:NSDictionary.class]?v:@{}; }

// ---- App/Studio.m:55 (NameOK fwd, verbatim) ----
static BOOL NameOK(NSString *n);

// ---- App/Studio.m:56 (Child fwd, verbatim) ----
static NSString *Child(NSString *root, NSString *relative);

// ---- App/Studio.m:57-78 (ValidateProjectOptions, verbatim) ----
static NSString *ValidateProjectOptions(NSString *root, BOOL checkSources) {
    NSString *manifest=[root stringByAppendingPathComponent:@"MobileCompiler.json"];
    if (![NSFileManager.defaultManager fileExistsAtPath:manifest]) return nil;
    NSError *error=nil; id c=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:manifest] ?: [NSData data] options:0 error:&error];
    if (![c isKindOfClass:NSDictionary.class]) return error.localizedDescription ?: @"MobileCompiler.json 应为 JSON 对象";
    for (NSString *key in @[@"packageSchemes",@"sources",@"includeDirectories",@"defines",@"warningFlags",@"frameworks",@"libraries",@"forcedIncludes"]) {
        id value=c[key]; if (!value) continue;
        if (![value isKindOfClass:NSArray.class]) return [key stringByAppendingString:@" 应为数组"];
        for (id item in value) if (![item isKindOfClass:NSString.class]) return [key stringByAppendingString:@" 只能包含字符串"];
    }
    for (NSString *key in @[@"name",@"productName",@"prefixHeader",@"optimization",@"logosGenerator",@"sdkVersion",@"deploymentTarget",@"cxxStandard",@"cStandard",@"outputPattern-deb",@"outputPattern-dylib"]) if(c[key] && ![c[key] isKindOfClass:NSString.class]) return [key stringByAppendingString:@" 应为字符串"];
    if(c[@"packageSchemes"]&&![c[@"packageSchemes"] count])return @"packageSchemes 至少选择一项";
    for(NSString *scheme in c[@"packageSchemes"])if(![@[@"rootless",@"rootful",@"roothide"] containsObject:scheme])return @"包类型无效";
    if(c[@"name"] && !NameOK(c[@"name"])) return @"项目名称不应包含路径字符";
    for (NSString *key in @[@"package",@"exportDylib",@"collectErrors",@"objcArc"]) if(c[key] && ![c[key] isKindOfClass:NSNumber.class]) return [key stringByAppendingString:@" 应为布尔值"];
    if(checkSources)for (NSString *f in c[@"sources"]) {
        NSString *path=Child(root,f); BOOL dir=NO;
        if (!path || ![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&dir] || dir) return [@"源码路径不存在或超出工程：" stringByAppendingString:f];
        if (![@[@"x",@"m",@"mm",@"xm",@"c",@"cpp"] containsObject:f.pathExtension.lowercaseString]) return [@"尚未支持的源码类型：" stringByAppendingString:f];
    }
    return nil;
}

// ---- App/Studio.m:79 (ValidateProject, verbatim) ----
static NSString *ValidateProject(NSString *root){return ValidateProjectOptions(root,YES);}

// ---- App/Studio.m:80 (JSONWrite, verbatim) ----
static BOOL JSONWrite(NSDictionary *d, NSString *path, NSError **error) { NSData *data=[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted error:error]; return data && [data writeToFile:path options:NSDataWritingAtomic error:error]; }

// ---- App/Studio.m:81 (NameOK, verbatim) ----
static BOOL NameOK(NSString *n) { return n.length && n.length<100 && ![n containsString:@"/"] && ![n containsString:@"\\"] && ![n isEqual:@"."] && ![n isEqual:@".."] && [n rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound; }

// ---- App/Studio.m:82 (Child, verbatim) ----
static NSString *Child(NSString *root, NSString *relative) { if (relative.isAbsolutePath) return nil; NSString *base=root.stringByResolvingSymlinksInPath; NSString *p=[root stringByAppendingPathComponent:relative].stringByResolvingSymlinksInPath; return [p hasPrefix:[base stringByAppendingString:@"/"]]?p:nil; }

// ---- App/Studio.m:83 (ControlName, verbatim) ----
static NSString *ControlName(NSString *root){NSString *text=[NSString stringWithContentsOfFile:[root stringByAppendingPathComponent:@"control"] encoding:NSUTF8StringEncoding error:nil];for(NSString *line in [text componentsSeparatedByString:@"\n"]){if([line hasPrefix:@"Name:"]){NSString *name=[[line substringFromIndex:5] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];if(name.length)return name;}}return nil;}

// ---- App/Studio.m:84 (ProjectName, verbatim) ----
static NSString *ProjectName(NSString *p) { NSString *control=ControlName(p);if(control)return control;id n=Config(p)[@"name"]; return [n isKindOfClass:NSString.class]?n:[p.lastPathComponent hasPrefix:@"Imported-"]?@"导入工程":p.lastPathComponent; }

// ---- App/Studio.m:85 (Message, verbatim) ----
static void Message(UIViewController *vc, NSString *title, NSString *text) { UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert]; [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]]; [vc presentViewController:a animated:YES completion:nil]; }

// ---- App/Studio.m:456-465 (FileColor, verbatim) ----
static UIColor *FileColor(NSString *path) {
 NSString *ext=path.pathExtension.lowercaseString;
 if([@[@"m",@"mm"] containsObject:ext])return UIColor.systemBlueColor;
 if([@[@"h",@"hpp"] containsObject:ext])return UIColor.systemTealColor;
 if([@[@"xm",@"x"] containsObject:ext])return UIColor.systemPurpleColor;
 if([@[@"c",@"cpp",@"cc"] containsObject:ext])return UIColor.systemIndigoColor;
 if([@[@"json",@"plist",@"xml"] containsObject:ext])return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t){return t.userInterfaceStyle==UIUserInterfaceStyleDark?UIColor.systemOrangeColor:[UIColor colorWithRed:.62 green:.30 blue:.04 alpha:1];}];
 if([path.lastPathComponent isEqual:@"control"]||[path.lastPathComponent isEqual:@"Makefile"])return UIColor.systemGreenColor;
 return UIColor.labelColor;
}

// ---- App/Studio.m:466-471 (FileSymbol, verbatim) ----
static NSString *FileSymbol(NSString *path) {
 NSString *ext=path.pathExtension.lowercaseString;
 if([@[@"m",@"mm",@"c",@"cpp",@"xm",@"h",@"hpp"] containsObject:ext])return @"chevron.left.forwardslash.chevron.right";
 if([@[@"json",@"plist",@"xml"] containsObject:ext])return @"slider.horizontal.3";
 return @"doc.text";
}

// ---- App/Studio.m:514-530 (ChangeProjectFile, verbatim) ----
static BOOL ChangeProjectFile(NSString *root,NSString *old,NSString *replacement,NSError **error){TMCGitLease *lease __attribute__((objc_precise_lifetime))=[TMCGitLease tryWrite];if(!lease){if(error)*error=[NSError errorWithDomain:@"TweakForge.Git" code:2 userInfo:@{NSLocalizedDescriptionKey:@"Git 正在处理，请稍后修改文件"}];return NO;}
 NSFileManager *fm=NSFileManager.defaultManager;NSString *source=Child(root,old),*dest=replacement?Child(root,replacement):[NSTemporaryDirectory() stringByAppendingPathComponent:[@"DeletedFile-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 NSString *reason=nil;NSDictionary *attributes=source?[fm attributesOfItemAtPath:source error:error]:nil;
 if(![attributes[NSFileType] isEqual:NSFileTypeRegular])reason=@"文件已变化，请重新打开文件列表。";
 else if(!dest)reason=@"目标路径超出项目目录。";
 else if(replacement&&[fm fileExistsAtPath:dest])reason=@"同名文件已存在，请使用其他名称。";
 else if(replacement&&[@[@"MobileCompiler.json",@"control"] containsObject:old])reason=@"此配置使用固定文件名，请保留名称并编辑内容。";
 if(reason){if(error)*error=[NSError errorWithDomain:@"TweakForge.Files" code:1 userInfo:@{NSLocalizedDescriptionKey:reason}];return NO;}
 NSString *manifest=[root stringByAppendingPathComponent:@"MobileCompiler.json"];NSData *data=[NSData dataWithContentsOfFile:manifest];NSMutableDictionary *config=nil;BOOL changed=NO;
 if(data&&![old isEqual:@"MobileCompiler.json"]){id value=[NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:error];if(![value isKindOfClass:NSDictionary.class]){if(error&&!*error)*error=[NSError errorWithDomain:@"TweakForge.Files" code:2 userInfo:@{NSLocalizedDescriptionKey:@"请先修正 MobileCompiler.json 的 JSON 格式。"}];return NO;}config=value;
  for(NSString *key in @[@"sources",@"forcedIncludes"]){if(![config[key] isKindOfClass:NSArray.class])continue;NSMutableArray *paths=[NSMutableArray new];for(id path in config[key]){if([path isEqual:old]){changed=YES;if(replacement)[paths addObject:replacement];}else[paths addObject:path];}config[key]=paths;}
  if([config[@"prefixHeader"] isEqual:old]){changed=YES;if(replacement)config[@"prefixHeader"]=replacement;else[config removeObjectForKey:@"prefixHeader"];}
 }
 if(![fm moveItemAtPath:source toPath:dest error:error])return NO;
 if(changed&&!JSONWrite(config,manifest,error)){[fm moveItemAtPath:dest toPath:source error:nil];return NO;}
 if(!replacement)[fm removeItemAtPath:dest error:nil];MarkSaved(root);return YES;
}

// ---- App/Studio.m:1448-1463 (AIWorkspaceTool, verbatim) ----
static void AIWorkspaceTool(NSMutableDictionary *owner,NSString *tool,NSDictionary *args,TFAIResult completion){
 if([tool isEqual:@"cancel_workspace"]){[(NSProgress *)owner[@"workspaceProgress"] cancel];[(TMCGitService *)owner[@"workspaceGit"] setCancelled:YES];completion(@{},nil);return;}
 if([tool isEqual:@"list_projects"]){NSMutableArray *items=[NSMutableArray new];for(NSDictionary *p in TFAIInternalProjects())[items addObject:@{@"project_id":p[@"id"],@"name":p[@"name"]}];completion(@{@"projects":items},nil);return;}
 if(![@[@"create_project",@"clone_project",@"select_project"] containsObject:tool]){StudioEditor *editor=owner[@"editor"];if(editor)[editor aiTool:tool arguments:args completion:completion];else completion(nil,[NSError errorWithDomain:@"AI.Workspace" code:1 userInfo:@{NSLocalizedDescriptionKey:@"请先创建、克隆或选择项目"}]);return;}
 NSProgress *progress=[NSProgress progressWithTotalUnitCount:1];owner[@"workspaceProgress"]=progress;
 dispatch_async(TMCGitService.queue,^{NSError *error=nil;NSString *root=nil,*name=args[@"name"];
 if([tool isEqual:@"select_project"]){for(NSDictionary *p in TFAIInternalProjects())if([p[@"id"] isEqual:args[@"project_id"]]){root=p[@"root"];name=p[@"name"];}if(!root)error=[NSError errorWithDomain:@"AI.Workspace" code:2 userInfo:@{NSLocalizedDescriptionKey:@"项目已移动或不存在，请重新列出项目"}];}
 else if(!NameOK(name)||name.length>80||[name hasPrefix:@"."]){error=[NSError errorWithDomain:@"AI.Workspace" code:3 userInfo:@{NSLocalizedDescriptionKey:@"请输入有效项目名"}];}
 else {root=[Projects() stringByAppendingPathComponent:name];NSString *temp=[Projects() stringByAppendingPathComponent:[@".creating-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 if([NSFileManager.defaultManager fileExistsAtPath:root])error=[NSError errorWithDomain:@"AI.Workspace" code:4 userInfo:@{NSLocalizedDescriptionKey:@"同名项目已存在，未覆盖"}];
 else {BOOL ok=NO;if([tool isEqual:@"clone_project"]){NSURLComponents *url=[NSURLComponents componentsWithString:args[@"url"]];if([url.scheme.lowercaseString isEqual:@"https"]&&url.host.length&&!url.user&&!url.password&&!url.query&&!url.fragment){TMCGitService *git=[[TMCGitService alloc]initWithRoot:temp];dispatch_sync(dispatch_get_main_queue(),^{owner[@"workspaceGit"]=git;git.cancelled=progress.cancelled;});ok=[git cloneURL:args[@"url"] error:&error];if(ok)ok=TMCPrepareImportedProject(temp,name,&error)!=nil;}else error=[NSError errorWithDomain:@"AI.Workspace" code:5 userInfo:@{NSLocalizedDescriptionKey:@"仓库地址须为不含凭据的 HTTPS URL"}];}
 else {NSString *kind=args[@"template"];if([@[@"logos",@"objectivec",@"dylib"] containsObject:kind]){NSString *resource=[kind isEqual:@"logos"]?@"SampleProject":@"SampleObjectiveC";ok=[NSFileManager.defaultManager copyItemAtPath:[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:resource] toPath:temp error:&error];if(ok){NSMutableDictionary *config=[Config(temp) mutableCopy]?:[NSMutableDictionary new];config[@"name"]=name;config[@"productName"]=@"DylixTweak";config[@"sources"]=[kind isEqual:@"logos"]?@[@"Tweak.xm"]:@[@"Test.m"];config[@"frameworks"]=[kind isEqual:@"logos"]?@[@"Foundation",@"UIKit",@"CydiaSubstrate"]:@[@"Foundation",@"UIKit"];if([kind isEqual:@"dylib"])config[@"package"]=@NO;ok=JSONWrite(config,[temp stringByAppendingPathComponent:@"MobileCompiler.json"],&error);}}else error=[NSError errorWithDomain:@"AI.Workspace" code:6 userInfo:@{NSLocalizedDescriptionKey:@"请选择有效模板"}];}
 if(progress.cancelled){ok=NO;error=[NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:@{NSLocalizedDescriptionKey:@"项目操作已取消"}];}if(ok)ok=[NSFileManager.defaultManager moveItemAtPath:temp toPath:root error:&error];if(!ok){[NSFileManager.defaultManager removeItemAtPath:temp error:nil];if(!error)error=[NSError errorWithDomain:@"AI.Workspace" code:7 userInfo:@{NSLocalizedDescriptionKey:@"项目创建失败"}];}else MarkSaved(root);}}
 dispatch_async(dispatch_get_main_queue(),^{if(owner[@"workspaceProgress"]==progress){[owner removeObjectForKey:@"workspaceGit"];[owner removeObjectForKey:@"workspaceProgress"];}if(error||progress.cancelled){completion(nil,error?:[NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil]);return;}StudioEditor *editor=[StudioEditor new];editor.root=root;[editor loadViewIfNeeded];owner[@"editor"]=editor;completion(@{@"root":root,@"projectID":TFAIProjectID(root),@"name":name?:root.lastPathComponent},nil);});
 });
}

// ---- App/Studio.m:1474-1483 (OpenAISession, verbatim) ----
static void OpenAISession(UINavigationController *nav,NSDictionary *record,id sourceEditor) {
 if(!nav)return;NSString *scope=record[@"storageProjectID"]?:@"general",*identifier=record[@"id"];TFAIFlushOpenSession(scope,identifier);
 __weak UINavigationController *weakNav=nav;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSMutableDictionary *session=[TFAISessions loadSession:identifier project:scope];dispatch_async(dispatch_get_main_queue(),^{UINavigationController *n=weakNav;if(!n||!session)return;if([record[@"incomingAttachments"] isKindOfClass:NSArray.class]){NSMutableArray *pending=[session[@"pendingAttachments"] mutableCopy]?:[NSMutableArray new];for(NSDictionary *entry in record[@"incomingAttachments"])if(![pending containsObject:entry])[pending addObject:entry];session[@"pendingAttachments"]=pending;[TFAISessions saveMetadata:@{@"pendingAttachments":pending} identifier:identifier project:scope error:nil];}
  if(![scope isEqual:@"general"]){NSDictionary *project=nil;for(NSDictionary *p in TFAIInternalProjects())if([p[@"id"] isEqual:scope]){project=p;break;}if(!project){Message(n.topViewController,@"关联项目已不在本机",@"会话历史仍保留。请从会话列表重新关联可用项目；不会自动使用旧路径。");return;}StudioEditor *editor=nil;if(![editor.root isEqual:project[@"root"]]){editor=[StudioEditor new];editor.root=project[@"root"];[editor loadViewIfNeeded];}editor.aiNavigation=n;session[@"projectName"]=project[@"name"];session[@"projectRoot"]=project[@"root"];[editor openAIRecord:session];return;}
  NSMutableDictionary *owner=[NSMutableDictionary new];NSString *workspaceRoot=@"";for(NSDictionary *p in TFAIInternalProjects())if([p[@"id"] isEqual:session[@"workspaceID"]]){workspaceRoot=p[@"root"];StudioEditor *editor=[StudioEditor new];editor.root=workspaceRoot;[editor loadViewIfNeeded];owner[@"editor"]=editor;session[@"projectName"]=p[@"name"];session[@"projectRoot"]=workspaceRoot;break;}
  void (^bridge)(NSString *,NSDictionary *,TFAIResult)=^(NSString *tool,NSDictionary *arguments,TFAIResult completion){AIWorkspaceTool(owner,tool,arguments,completion);};
  id<TFAIRuntime> runtime=TFAICreateRuntime(workspaceRoot,@"general",bridge);UIViewController *chat=TFAIChatController(workspaceRoot,@"general",runtime,^(NSString *path,NSUInteger line){StudioEditor *editor=owner[@"editor"];if(editor){[weakNav pushViewController:editor animated:YES];}});chat=TFAIConfigureChat(chat,session,!workspaceRoot.length,^(NSDictionary *project){AssociateAISession(weakNav,session,project);});TFAISetProjectContext(chat,owner,bridge);TFAISetSessionOpener(chat,^(NSDictionary *r){OpenAISession(weakNav,r,nil);});if([n.viewControllers containsObject:chat])[n popToViewController:chat animated:YES];else{UINavigationController *old=chat.navigationController;if(old){NSMutableArray *stack=[old.viewControllers mutableCopy];[stack removeObject:chat];[old setViewControllers:stack animated:NO];}[n pushViewController:chat animated:YES];}
 });});
}

// ---- App/Studio.m:1484-1489 (AssociateAISession, verbatim) ----
static void AssociateAISession(UINavigationController *nav,NSDictionary *record,NSDictionary *project) {
 if(!nav||!project)return;NSDictionary *actual=nil;for(NSDictionary *p in TFAIInternalProjects())if([p[@"id"] isEqual:project[@"id"]])actual=p;if(!actual)return;
 UIAlertController *confirm=[UIAlertController alertControllerWithTitle:@"关联项目并新建会话？" message:[NSString stringWithFormat:@"目标：%@\n原会话与操作记录保持不变。新会话只获得该项目范围，参考附件不会自动写入工程。",actual[@"name"]] preferredStyle:UIAlertControllerStyleAlert];
 [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
 [confirm addAction:[UIAlertAction actionWithTitle:@"创建关联会话" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSMutableDictionary *fresh=[TFAISessions create:actual[@"id"] title:record[@"title"]?:@"项目会话"];fresh[@"projectName"]=actual[@"name"];fresh[@"projectRoot"]=actual[@"root"];fresh[@"storageProjectID"]=actual[@"id"];fresh[@"mode"]=@"ask";NSError *error=nil;BOOL ok=[TFAISessions save:fresh project:actual[@"id"] error:&error];dispatch_async(dispatch_get_main_queue(),^{if(!ok){Message(nav.topViewController,@"创建失败",error.localizedDescription);return;}OpenAISession(nav,fresh,nil);});});}]];[nav.topViewController presentViewController:confirm animated:YES completion:nil];
}
