// DylixCompilerController.m — thin UI shell split out of Dylix App/main.m (a5564965).
// Source lines: TMCLocalFolders/TMCArchiveProjectList main.m:157-207,
// CompilerController methods main.m:209-558 (class renamed, nothing else).
// -runProof below is the only authored method: it wires this controller's
// public interface (buildProgress/buildCompletion/importSource/exportResult)
// to DylixCompilerEngine and restores button state on completion. The build
// pipeline itself lives in DylixCompilerEngine.m; this file must stay UI-only.
#import "DylixCompilerController.h"
#import "DylixCompilerEngine.h"
#import "AIV2Contracts.h"
#import "Studio.h"
#import "DocumentPresentation.h"
#import "ArchiveImport.h"
#import "LinkSupport.h"
#import "GlassSupport.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "../Vendor/MBProgressHUD/MBProgressHUD.h"

@interface DylixCompilerController ()
@property (nonatomic, strong) DylixCompilerEngine *engine;
@end

@interface TMCLocalFolders : UITableViewController
@property NSString *directory;
@property NSString *boundary;
@property NSArray<NSDictionary *> *entries;
@property(copy) void (^selected)(NSString *);
@end
@implementation TMCLocalFolders
- (void)viewDidLoad{
 [super viewDidLoad];self.title=[self.directory isEqual:self.boundary]?@"Dylix 本机目录":self.directory.lastPathComponent;
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"打开" style:UIBarButtonItemStyleDone target:self action:@selector(choose)];self.navigationItem.rightBarButtonItem.accessibilityLabel=@"打开当前工程文件夹";
 self.navigationItem.rightBarButtonItem.enabled=![self.directory isEqual:self.boundary];
 if([self.directory isEqual:self.boundary])self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
 NSMutableArray *items=[NSMutableArray new];NSError *error=nil;
 NSArray *urls=[NSFileManager.defaultManager contentsOfDirectoryAtURL:[NSURL fileURLWithPath:self.directory] includingPropertiesForKeys:@[NSURLIsDirectoryKey,NSURLIsSymbolicLinkKey] options:NSDirectoryEnumerationSkipsHiddenFiles error:&error];
 for(NSURL *url in urls){NSDictionary *v=[url resourceValuesForKeys:@[NSURLIsDirectoryKey,NSURLIsSymbolicLinkKey] error:nil];NSString *name=url.lastPathComponent;if([v[NSURLIsSymbolicLinkKey] boolValue]||[name hasPrefix:@"Build-"]||[name hasPrefix:@"Snapshot-"])continue;[items addObject:@{@"name":name,@"directory":v[NSURLIsDirectoryKey]?:@NO}];}
 [items sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){if([a[@"directory"] boolValue]!=[b[@"directory"] boolValue])return [a[@"directory"] boolValue]?NSOrderedAscending:NSOrderedDescending;return [a[@"name"] localizedStandardCompare:b[@"name"]];}];self.entries=items;
 if(error||!items.count){UILabel *empty=[UILabel new];empty.text=error.localizedDescription?:@"此文件夹为空。请先在“文件”App 中复制工程到 Dylix。";empty.numberOfLines=0;empty.textAlignment=NSTextAlignmentCenter;empty.textColor=UIColor.secondaryLabelColor;self.tableView.backgroundView=empty;}
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section{return @"进入工程文件夹，再点右上角“打开” · 本机直接读取";}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return self.entries.count;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index{NSDictionary *item=self.entries[index.row];BOOL directory=[item[@"directory"] boolValue];UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];cell.textLabel.text=item[@"name"];cell.textLabel.lineBreakMode=NSLineBreakByTruncatingMiddle;cell.imageView.image=[UIImage systemImageNamed:directory?@"folder":@"doc.text"];cell.imageView.tintColor=directory?UIColor.systemOrangeColor:UIColor.secondaryLabelColor;cell.accessoryType=directory?UITableViewCellAccessoryDisclosureIndicator:UITableViewCellAccessoryNone;cell.selectionStyle=directory?UITableViewCellSelectionStyleDefault:UITableViewCellSelectionStyleNone;cell.detailTextLabel.text=directory?@"点击进入":@"工程文件";return cell;}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index{[tableView deselectRowAtIndexPath:index animated:YES];NSDictionary *item=self.entries[index.row];if(![item[@"directory"] boolValue])return;TMCLocalFolders *next=[TMCLocalFolders new];next.directory=[self.directory stringByAppendingPathComponent:item[@"name"]];next.boundary=self.boundary;next.selected=self.selected;[self.navigationController pushViewController:next animated:YES];}
- (void)choose{if([self.directory isEqual:self.boundary])return;if(self.selected)self.selected(self.directory);}
- (void)cancel{[self dismissViewControllerAnimated:YES completion:nil];}
@end

@interface TMCArchiveProjectList : UITableViewController
@property NSArray<NSDictionary *> *projects;
@property(copy) void (^selected)(NSDictionary *);
@property(copy) void (^cancelled)(void);
@property BOOL completed;
@end
@implementation TMCArchiveProjectList
- (void)viewDidLoad {
    [super viewDidLoad];self.title=[NSString stringWithFormat:@"选择工程（%lu）",(unsigned long)self.projects.count];
    self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section{return @"压缩包中发现多个工程，选择一个导入";}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return self.projects.count;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    NSDictionary *project=self.projects[index.row];UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text=project[@"name"];cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@ 个源码",project[@"relative"],project[@"sources"]];cell.detailTextLabel.numberOfLines=2;
    cell.imageView.image=[UIImage systemImageNamed:@"folder"];cell.imageView.tintColor=UIColor.systemOrangeColor;cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];if(self.completed)return;self.completed=YES;
    NSDictionary *project=self.projects[index.row];[self dismissViewControllerAnimated:YES completion:^{if(self.selected)self.selected(project);}];
}
- (void)cancel {if(self.completed)return;self.completed=YES;[self dismissViewControllerAnimated:YES completion:^{if(self.cancelled)self.cancelled();}];}
- (void)viewDidDisappear:(BOOL)animated {[super viewDidDisappear:animated];if(!self.completed&&(!self.navigationController.presentingViewController||self.navigationController.isBeingDismissed)){self.completed=YES;if(self.cancelled)self.cancelled();}}
@end

@implementation DylixCompilerController
@synthesize cancelRequested = _cancelRequested; // setter is overridden below to forward into the engine
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"本地编译验证";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.console = [[UITextView alloc] initWithFrame:self.view.bounds];
    self.console.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.console.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.console.editable = NO;
    TMCEnableTextLinks(self.console);
    [self.view addSubview:self.console];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"运行" style:UIBarButtonItemStylePlain target:self action:@selector(runProof)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"导入源码" style:UIBarButtonItemStylePlain target:self action:@selector(importSource)];
    self.toolbarItems = @[[[UIBarButtonItem alloc] initWithTitle:@"导出结果" style:UIBarButtonItemStylePlain target:self action:@selector(exportResult)]];
    self.navigationController.toolbarHidden = NO;
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSArray *previous = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:documents error:nil] sortedArrayUsingSelector:@selector(compare:)];
    NSDate *latest = NSDate.distantPast;
    for (NSString *name in previous) {
        if (![name hasPrefix:@"Build-"]) continue;
        NSString *path = [documents stringByAppendingPathComponent:name];
        NSDate *date = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil][NSFileModificationDate];
        if (date && [date compare:latest] == NSOrderedDescending) { latest = date; self.lastBuild = path; }
    }
    self.console.text = @"Dylix · 技术验证版\n\n导入多源码工程文件夹，或点击运行构建内置 Objective-C 样本。\n\n目标：arm64 · iOS 15+ · Rootless .deb\n所有构建步骤在 App 进程内执行。";
    NSString *savedSource = [NSUserDefaults.standardUserDefaults stringForKey:@"ImportedSourceRelativePath"];
    if (savedSource) {
        NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *restored = [documents stringByAppendingPathComponent:savedSource];
        if ([NSFileManager.defaultManager fileExistsAtPath:restored]) {
            self.importedSource = restored;
            self.console.text = [self.console.text stringByAppendingFormat:@"\n\n已恢复导入源码：%@", restored.lastPathComponent];
        }
    }
    NSString *savedProject = [NSUserDefaults.standardUserDefaults stringForKey:@"ImportedProject"];
    if (savedProject) {
        NSString *path = [documents stringByAppendingPathComponent:savedProject];
        if ([NSFileManager.defaultManager fileExistsAtPath:path]) self.importedProject = path;
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--repeat-builds"]) {
        __weak typeof(self) weakSelf = self;
        __block NSMutableArray *runs = [NSMutableArray new];
        __block NSString *baseline = nil;
        self.buildCompletion = ^(BOOL success) {
            DylixCompilerController *controller = weakSelf;
            if (!baseline) baseline = controller.importedProject;
            [runs addObject:@{@"success":@(success), @"build":controller.lastBuild ?: @""}];
            [[NSJSONSerialization dataWithJSONObject:runs options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[documents stringByAppendingPathComponent:@"repeat-builds.json"] atomically:YES];
            BOOL expected = runs.count != 2 && runs.count != 4;
            if (success != expected || runs.count >= 10) return;
            if (runs.count == 1 || runs.count == 3) {
                NSString *fixture = [documents stringByAppendingPathComponent:@"RepeatFailureFixture"];
                [NSFileManager.defaultManager createDirectoryAtPath:fixture withIntermediateDirectories:YES attributes:nil error:nil];
                NSString *code = runs.count == 1 ? @"invalid syntax here !!!" : @"int repeat_fixture(void) { return 1; }";
                [code writeToFile:[fixture stringByAppendingPathComponent:@"Fixture.c"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
                NSDictionary *config = @{@"name":@"RepeatFailure", @"sources":@[@"Fixture.c"], @"package":@NO, @"frameworks":runs.count == 3 ? @[@"MissingFixtureFramework"] : @[]};
                [[NSJSONSerialization dataWithJSONObject:config options:0 error:nil] writeToFile:[fixture stringByAppendingPathComponent:@"MobileCompiler.json"] atomically:YES];
                controller.importedProject = fixture;
            } else controller.importedProject = baseline;
            [controller runProof];
        };
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--self-test"]) [self runProof];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--self-test-project"]) {
#if TARGET_OS_SIMULATOR
        NSArray *testArguments = NSProcessInfo.processInfo.arguments;
        NSUInteger testPathIndex = [testArguments indexOfObject:@"--test-project-path"];
        if (testPathIndex != NSNotFound && testPathIndex + 1 < testArguments.count) {
            [self importURLs:@[[NSURL fileURLWithPath:testArguments[testPathIndex + 1] isDirectory:YES]]];
            return;
        }
#endif
        NSString *fixture = [NSProcessInfo.processInfo.arguments containsObject:@"--flex"] ? @"FLEXProject" : [NSProcessInfo.processInfo.arguments containsObject:@"--multi"] ? @"SampleMultiObjectiveC" : ([NSProcessInfo.processInfo.arguments containsObject:@"--generated-logos"] ? @"SampleLogosGenerated" : @"SampleObjectiveC");
        [self importURLs:@[[NSBundle.mainBundle.bundleURL URLByAppendingPathComponent:fixture]]];
    }

}
- (void)showImportMessage:(NSString *)message {
#if TARGET_OS_SIMULATOR
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--test-project-path"]) {
        NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        [[NSJSONSerialization dataWithJSONObject:@{@"message":message ?: @"", @"imported":@([message hasPrefix:@"已导入"])} options:0 error:nil] writeToFile:[documents stringByAppendingPathComponent:@"TestImportResult.json"] atomically:YES];
    }
#endif
    self.console.text = message;
    if (self.importCompletion && [message hasPrefix:@"已导入"]) return;
    UIViewController *host=[self importHost];
    id<UIViewControllerTransitionCoordinator> transition=host.presentedViewController.transitionCoordinator?:host.transitionCoordinator;
    if(transition&&[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){dispatch_async(dispatch_get_main_queue(),^{[self showImportMessage:message];});}])return;
    if(host.presentedViewController){[host dismissViewControllerAnimated:YES completion:^{[self showImportMessage:message];}];return;}
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"导入结果" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [[self importHost] presentViewController:alert animated:YES completion:nil];
}
- (UIViewController *)importHost { return self.presentationHost ?: self; }
- (void)openFilePicker {
    if(self.activePicker)return;
    self.pickingArchive=NO;
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.allowsMultipleSelection=YES;
    picker.shouldShowFileExtensions=YES;
    picker.delegate=self;
    picker.title=@"选择源码及配置文件";
    self.activePicker=picker;
    dispatch_async(dispatch_get_main_queue(), ^{[self presentPendingPicker];});
}
- (void)openArchivePicker {
    if(self.activePicker||self.importInProgress)return;
    self.pickingArchive=YES;
    // A generic type also exposes providers' unregistered .7z/.rar types.
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.allowsMultipleSelection=NO;picker.shouldShowFileExtensions=YES;picker.delegate=self;
    picker.title=@"选择压缩包 · ZIP / 7z / RAR / TAR";self.activePicker=picker;
    dispatch_async(dispatch_get_main_queue(),^{[self presentPendingPicker];});
}
- (void)presentPendingPicker {
    UIViewController *host=[self importHost];
    UIDocumentPickerViewController *picker=self.activePicker;
    if(!picker||picker.presentingViewController)return;
    id<UIViewControllerTransitionCoordinator> transition=host.presentedViewController.transitionCoordinator?:host.transitionCoordinator;
    if(transition&&[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){dispatch_async(dispatch_get_main_queue(),^{[self presentPendingPicker];});}])return;
    if(host.presentedViewController)return;
    [host presentViewController:picker animated:YES completion:^{picker.presentationController.delegate=self;}];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { self.activePicker=nil; }
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if(presentationController.presentedViewController==self.activePicker)self.activePicker=nil;
}
- (void)loadDocumentsProject {
    UIViewController *host=[self importHost];
    id<UIViewControllerTransitionCoordinator> transition=host.presentedViewController.transitionCoordinator?:host.transitionCoordinator;
    if(transition&&[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){dispatch_async(dispatch_get_main_queue(),^{[self loadDocumentsProject];});}])return;
    if(host.presentedViewController)return;
    NSString *documents=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    TMCLocalFolders *folders=[TMCLocalFolders new];folders.directory=documents;folders.boundary=documents;
    __weak typeof(self) weakSelf=self;
    folders.selected=^(NSString *path){typeof(self) owner=weakSelf;if(!owner)return;[[owner importHost] dismissViewControllerAnimated:YES completion:^{[owner importURLs:@[[NSURL fileURLWithPath:path isDirectory:YES]]];}];};
    UINavigationController *nav=[[TMCNavigationController alloc] initWithRootViewController:folders];
    [host presentViewController:nav animated:YES completion:nil];
}
- (void)importSource {
    UIViewController *host=[self importHost];
    if(host.presentedViewController)return;
    UIAlertController *menu=[UIAlertController alertControllerWithTitle:@"打开项目" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [menu addAction:[UIAlertAction actionWithTitle:@"从 ZIP / 压缩包导入" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[self openArchivePicker];}]];
    [menu addAction:[UIAlertAction actionWithTitle:@"选择源码及配置文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[self openFilePicker];}]];
    [menu addAction:[UIAlertAction actionWithTitle:@"从 App 内工程目录载入" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){dispatch_async(dispatch_get_main_queue(),^{[self loadDocumentsProject];});}]];
    [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    menu.popoverPresentationController.sourceView=host.view;
    menu.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(host.view.bounds),CGRectGetMidY(host.view.bounds),1,1);
    [host presentViewController:menu animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if(controller!=self.activePicker)return;
    self.activePicker=nil;
    if(self.pickingArchive){self.pickingArchive=NO;if(urls.count)[self importArchiveURL:urls.firstObject];return;}
    // Acquire security scopes immediately; provider work stays on the worker queue.
    [self importURLs:urls];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
    [self documentPicker:controller didPickDocumentsAtURLs:url?@[url]:@[]];
}
- (void)afterImportPresentation:(void (^)(void))completion {
    UIViewController *host=[self importHost];
    id<UIViewControllerTransitionCoordinator> transition=host.presentedViewController.transitionCoordinator?:host.transitionCoordinator;
    if(transition&&[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){dispatch_async(dispatch_get_main_queue(),^{[self afterImportPresentation:completion];});}])return;
    if(host.presentedViewController){[host dismissViewControllerAnimated:YES completion:^{[self afterImportPresentation:completion];}];return;}
    completion();
}
- (void)cancelArchive {[self.archiveProgress cancel];self.archiveHUD.button.enabled=NO;}
- (void)showArchiveHUD {
    if(self.archiveHUD)return;
    UIView *view=[self importHost].navigationController.view?:[self importHost].view;
    MBProgressHUD *hud=[MBProgressHUD showHUDAddedTo:view animated:YES];self.archiveHUD=hud;
    hud.removeFromSuperViewOnHide=YES;hud.label.font=[UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];hud.label.text=@"正在读取压缩包…";
    [hud.button setTitle:@"取消" forState:UIControlStateNormal];[hud.button addTarget:self action:@selector(cancelArchive) forControlEvents:UIControlEventTouchUpInside];
}
- (void)hideArchiveHUD {[self.archiveHUD hideAnimated:YES];self.archiveHUD=nil;}
- (void)cleanupArchive {
    [self hideArchiveHUD];
    if(self.archiveWorkRoot)[NSFileManager.defaultManager removeItemAtPath:self.archiveWorkRoot error:nil];
    self.archiveWorkRoot=nil;self.archiveInputPath=nil;self.archiveProjectName=nil;self.archiveProgress=nil;
}
- (void)importArchiveURL:(NSURL *)url {
    if(self.importInProgress)return;
    if(!url.isFileURL){[self showImportMessage:@"所选压缩包不是本地文件，请先在“文件”中下载后重试。"];return;}
    self.importInProgress=YES;
    // Keep the security scope alive until coordinated copying has completed.
    // A false return is valid for URLs already inside the app sandbox; the
    // coordinated read below remains the authoritative access check.
    BOOL scoped=[url startAccessingSecurityScopedResource];
    self.archiveProgress=[NSProgress progressWithTotalUnitCount:1];
    [self afterImportPresentation:^{
      [self showArchiveHUD];
      dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSFileManager *fm=NSFileManager.defaultManager;
        NSString *work=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"ArchiveImport-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        NSString *leaf=url.lastPathComponent.length?url.lastPathComponent:@"Project.archive";
        NSString *input=[[work stringByAppendingPathComponent:@"Source"] stringByAppendingPathComponent:leaf];
        NSError *error=nil;__block NSError *copyError=nil;
        BOOL prepared=[fm createDirectoryAtPath:input.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&error];
        if(prepared){
            NSFileCoordinator *coordinator=[[NSFileCoordinator alloc] initWithFilePresenter:nil];
            NSError *coordinationError=nil;__block BOOL accessorRan=NO;
            [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingWithoutChanges error:&coordinationError byAccessor:^(NSURL *readURL){
                accessorRan=YES;
                NSNumber *isDirectory=nil;
                [readURL getResourceValue:&isDirectory forKey:NSURLIsDirectoryKey error:&copyError];
                if(!copyError&&isDirectory.boolValue)copyError=[NSError errorWithDomain:@"TweakForgeArchive" code:TMCArchiveInvalid userInfo:@{NSLocalizedDescriptionKey:@"请选择 ZIP 或其他压缩包文件，不要选择文件夹。"}];
                if(!copyError&&![fm fileExistsAtPath:readURL.path])copyError=[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:@{NSLocalizedDescriptionKey:@"文件提供器没有返回可读取的压缩包，请先将文件下载到本机后重试。"}];
                if(!copyError)[fm copyItemAtURL:readURL toURL:[NSURL fileURLWithPath:input] error:&copyError];
            }];
            if(coordinationError)error=coordinationError;
            else if(!accessorRan)error=[NSError errorWithDomain:@"TweakForgeArchive" code:TMCArchiveInvalid userInfo:@{NSLocalizedDescriptionKey:@"无法从文件提供器读取压缩包。"}];
        }
        if(scoped)[url stopAccessingSecurityScopedResource];
        error=error?:copyError;
        dispatch_async(dispatch_get_main_queue(),^{
            self.archiveWorkRoot=work;self.archiveInputPath=input;
            if(error||self.archiveProgress.cancelled){self.importInProgress=NO;[self cleanupArchive];if(error)[self showImportMessage:[NSString stringWithFormat:@"压缩包读取失败：%@",error.localizedDescription?:@"未知错误"]];return;}
            [self expandArchiveWithPassword:nil];
        });
      });
    }];
}
- (void)expandArchiveWithPassword:(NSString *)password {
    self.archiveProgress=[NSProgress progressWithTotalUnitCount:1];
    [self showArchiveHUD];self.archiveHUD.button.enabled=YES;
    NSString *expanded=[self.archiveWorkRoot stringByAppendingPathComponent:@"Expanded"];
    NSString *input=self.archiveInputPath;NSProgress *progress=self.archiveProgress;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        [NSFileManager.defaultManager removeItemAtPath:expanded error:nil];
        NSError *error=nil;__block NSTimeInterval updated=0;
        BOOL ok=TMCExtractArchive([NSURL fileURLWithPath:input],[NSURL fileURLWithPath:expanded],password,progress,^(NSUInteger files,unsigned long long bytes){
            NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(now-updated<.15)return;updated=now;
            dispatch_async(dispatch_get_main_queue(),^{if(self.archiveProgress==progress)self.archiveHUD.label.text=[NSString stringWithFormat:@"%lu 个条目 · %@",(unsigned long)files,[NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile]];});
        },&error);
        NSArray *projects=ok?TMCArchiveProjects(expanded,progress,&error):nil;
        dispatch_async(dispatch_get_main_queue(),^{
            if(progress.cancelled){self.importInProgress=NO;[self cleanupArchive];return;}
            if(!projects){
                [self hideArchiveHUD];
                if([error.domain isEqual:@"TweakForgeArchive"]&&error.code==TMCArchivePassword){[self requestArchivePassword:password.length>0];return;}
                self.importInProgress=NO;[self cleanupArchive];[self showImportMessage:error.localizedDescription?:@"压缩包识别失败"];return;
            }
            if(projects.count==1){[self importArchiveProject:projects.firstObject];return;}
            [self hideArchiveHUD];
            TMCArchiveProjectList *list=[[TMCArchiveProjectList alloc] initWithStyle:UITableViewStyleInsetGrouped];list.projects=projects;
            __weak typeof(self) weakSelf=self;
            list.selected=^(NSDictionary *project){[weakSelf importArchiveProject:project];};
            list.cancelled=^{weakSelf.importInProgress=NO;[weakSelf cleanupArchive];};
            [[self importHost] presentViewController:[[TMCNavigationController alloc] initWithRootViewController:list] animated:YES completion:nil];
        });
    });
}
- (void)requestArchivePassword:(BOOL)retry {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:retry?@"请检查压缩包密码":@"压缩包需要密码" message:@"支持的加密格式将在本机使用此密码解压；密码不会保存。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field){field.secureTextEntry=YES;field.placeholder=@"压缩包密码";}];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action){self.importInProgress=NO;[self cleanupArchive];}]];
    [alert addAction:[UIAlertAction actionWithTitle:@"解压" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){NSString *password=alert.textFields.firstObject.text?:@"";[self afterImportPresentation:^{[self expandArchiveWithPassword:password];}];}]];
    [[self importHost] presentViewController:alert animated:YES completion:nil];
}
- (void)importArchiveProject:(NSDictionary *)project {
    NSString *name=project[@"name"];
    if([project[@"relative"] isEqual:@"压缩包根目录"]){name=self.archiveInputPath.lastPathComponent.stringByDeletingPathExtension;for(NSString *suffix in @[@"tar",@"tgz",@"tbz2",@"txz"])if([name.pathExtension.lowercaseString isEqual:suffix])name=name.stringByDeletingPathExtension;}
    self.archiveProjectName=name;
    [self showArchiveHUD];self.archiveHUD.label.text=@"正在导入工程…";self.archiveHUD.button.hidden=YES;
    self.importInProgress=NO;
    [self importURLs:@[[NSURL fileURLWithPath:project[@"root"] isDirectory:YES]]];
}
- (void)importURLs:(NSArray<NSURL *> *)urls {
    if(!urls.count){[self showImportMessage:@"没有选中的文件或目录。"];return;}
    if(self.importInProgress)return;
    self.importInProgress=YES;
    NSString *projectName=self.archiveProjectName?:urls.firstObject.lastPathComponent.stringByDeletingPathExtension;
    NSMutableArray<NSURL *> *scoped=[NSMutableArray new];
    for(NSURL *url in urls){BOOL granted=[url startAccessingSecurityScopedResource];if(granted)[scoped addObject:url];}
    self.console.text = @"正在复制工程文件…";
    self.navigationItem.leftBarButtonItem.enabled = NO;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *dest = [documents stringByAppendingPathComponent:[@"Imported-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        __block NSError *copyError = nil;
        for (NSURL *url in urls) {
            NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
            NSError *coordinationError = nil;
            [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingWithoutChanges error:&coordinationError byAccessor:^(NSURL *readURL) {
                BOOL directory = NO;
                [NSFileManager.defaultManager fileExistsAtPath:readURL.path isDirectory:&directory];
                if(directory&&urls.count!=1){copyError=[NSError errorWithDomain:@"TweakForgeImport" code:2 userInfo:@{NSLocalizedDescriptionKey:@"工程文件夹每次仅支持一个；源码文件支持多选。"}];return;}
                if (directory && urls.count == 1) [NSFileManager.defaultManager copyItemAtPath:readURL.path toPath:dest error:&copyError];
                else {
                    if (![NSFileManager.defaultManager createDirectoryAtPath:dest withIntermediateDirectories:YES attributes:nil error:&copyError]) return;
                    [NSFileManager.defaultManager copyItemAtPath:readURL.path toPath:[dest stringByAppendingPathComponent:readURL.lastPathComponent] error:&copyError];
                }
            }];
            if (coordinationError) copyError = coordinationError;
            if (copyError) break;
        }
        for(NSURL *url in scoped)[url stopAccessingSecurityScopedResource];
        if(!copyError){for(NSString *entry in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dest error:nil])if([entry hasPrefix:@".studio-"])[NSFileManager.defaultManager removeItemAtPath:[dest stringByAppendingPathComponent:entry] error:&copyError];}
        if(!copyError)TMCPrepareImportedProject(dest,projectName,&copyError);
        NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dest error:nil];
        NSMutableArray *sources = [NSMutableArray array];
        NSMutableArray *plists = [NSMutableArray array];
        for (NSString *file in files) {
            if ([@[@"x", @"xm", @"m", @"mm", @"c", @"cpp"] containsObject:file.pathExtension.lowercaseString]) [sources addObject:file];
            if ([file.pathExtension.lowercaseString isEqualToString:@"plist"]) [plists addObject:file];
        }
        NSArray *configuredSources = DylixCompilerSourcePaths(dest);
        NSDictionary *config = DylixCompilerProjectConfig(dest);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.importInProgress=NO;
            [self cleanupArchive];
            self.navigationItem.leftBarButtonItem.enabled = YES;
            self.navigationItem.rightBarButtonItem.enabled = YES;
            if (copyError) { [NSFileManager.defaultManager removeItemAtPath:dest error:nil];[self showImportMessage:[@"导入出错：" stringByAppendingString:copyError.localizedDescription]]; return; }
            NSUInteger logosCount = 0;
            for (NSString *name in sources) if ([name.pathExtension.lowercaseString isEqualToString:@"xm"]) logosCount++;
            if (!configuredSources.count) { [NSFileManager.defaultManager removeItemAtPath:dest error:nil];[self showImportMessage:@"没有找到可编译的源码，请检查 MobileCompiler.json 中的 sources 配置。"]; return; }
            [sources sortUsingSelector:@selector(compare:)];
            self.importedSource = configuredSources.firstObject;
            self.importedProject = dest;
            [NSUserDefaults.standardUserDefaults setObject:dest.lastPathComponent forKey:@"ImportedProject"];
            [NSUserDefaults.standardUserDefaults setObject:[self.importedSource substringFromIndex:documents.length + 1] forKey:@"ImportedSourceRelativePath"];
            BOOL control = [files containsObject:@"control"];
            NSString *metadata = (control && plists.count == 1) ? @"将使用导入的 control 和过滤 plist。" : @"未同时提供 control 与过滤 plist，运行时将提示补齐；仅源码测试可使用默认测试元数据。";
            [self showImportMessage:[NSString stringWithFormat:@"已导入 %lu 个源码：%@\n%@\n%@", (unsigned long)configuredSources.count, [config[@"name"] isKindOfClass:NSString.class] ? config[@"name"] : [sources componentsJoinedByString:@", "], metadata, self.hasBuilt ? @"已有构建正在执行。" : @"点击运行开始本机构建。"]];
            if(self.importCompletion){self.pendingImportedProject=dest;[self finishPendingImport];}
            if ([NSProcessInfo.processInfo.arguments containsObject:@"--self-test-project"]) [self runProof];
        });
    });
}
- (void)viewDidAppear:(BOOL)animated{[super viewDidAppear:animated];[self presentPendingPicker];[self finishPendingImport];}
- (void)finishPendingImport{
    if(!self.pendingImportedProject)return;
    UIViewController *host=[self importHost];
    id<UIViewControllerTransitionCoordinator> transition=host.presentedViewController.transitionCoordinator?:host.transitionCoordinator;
    if(transition&&[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){dispatch_async(dispatch_get_main_queue(),^{[self finishPendingImport];});}])return;
    if(host.presentedViewController){
        [host dismissViewControllerAnimated:YES completion:^{[self finishPendingImport];}];
        return;
    }
    NSString *path=self.pendingImportedProject;self.pendingImportedProject=nil;
    if(self.importCompletion)self.importCompletion(path);
}
- (void)exportResult {
    NSMutableArray *files = [NSMutableArray array];
    NSMutableArray *exportNames=[@[@"build.log",@"report.json",@"symbols.json",@"provenance.json",@"checkpoint.json",@"Tweak.mm",@"control",@"filter.plist"] mutableCopy];
    for(NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:self.lastBuild error:nil])if([file hasPrefix:@"logos-"]&&[@[@"m",@"mm"] containsObject:file.pathExtension])[exportNames addObject:file];
    id exportReport=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[self.lastBuild stringByAppendingPathComponent:@"report.json"]]?:[NSData data] options:0 error:nil];
    if([exportReport isKindOfClass:NSDictionary.class]&&[exportReport[@"namedArtifacts"] isKindOfClass:NSArray.class])[exportNames addObjectsFromArray:exportReport[@"namedArtifacts"]];else [exportNames addObjectsFromArray:@[@"MobileTweak.deb",@"Smoke.dylib"]];
    for(NSDictionary *entry in exportReport[@"symbolProcessing"])if([entry[@"debugFile"] isKindOfClass:NSString.class])[exportNames addObject:entry[@"debugFile"]];
    for (NSString *name in exportNames) {
        NSString *path = [self.lastBuild stringByAppendingPathComponent:name];
        if (path && [NSFileManager.defaultManager fileExistsAtPath:path]) [files addObject:[NSURL fileURLWithPath:path]];
    }
    if (files.count == 0) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"暂无可导出文件" message:@"请先点击运行。构建完成后，这里会打开系统分享菜单，可保存结果或日志到“文件”。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:files applicationActivities:nil];
    sheet.popoverPresentationController.barButtonItem = self.toolbarItems.firstObject;
    [self presentViewController:sheet animated:YES completion:nil];
}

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
    NSString *projectID = self.projectOutputID;
    __weak DylixCompilerEngine *weakEngine = engine;
    engine.buildCompletion = ^(BOOL success) {
        DylixCompilerEngine *finishedEngine = weakEngine;
        NSString *build = finishedEngine.lastBuild;
        if (projectID.length && build.length) {
            for (NSDictionary *project in TFAIInternalProjects()) {
                    if (![project[@"id"] isEqual:projectID]) continue;
                    NSString *root = project[@"root"];
                    NSString *container = root.stringByDeletingLastPathComponent;
                    if (![DylixProjectSourceRoot(container) isEqual:root]) break;
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    if (![DylixProjectSourceRoot(container) isEqual:root]) return;
                    NSError *error = nil;
                    if (!TMCDocumentPublishProjectBuild(build, container, &error) && error) {
                        NSLog(@"Dylix project build export: %@", error.localizedDescription);
                    }
                });
                break;
            }
        }
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.hasBuilt = finishedEngine.hasBuilt;
        strongSelf.lastBuild = build;
        strongSelf.lastPackage = finishedEngine.lastPackage;
        strongSelf.navigationItem.rightBarButtonItem.enabled = YES;
        strongSelf.navigationItem.leftBarButtonItem.enabled = YES;
        ((UIBarButtonItem *)strongSelf.toolbarItems.firstObject).enabled = YES;
        if (strongSelf.buildCompletion) strongSelf.buildCompletion(success);
    };
    self.navigationItem.rightBarButtonItem.enabled = NO;
    self.navigationItem.leftBarButtonItem.enabled = NO;
    ((UIBarButtonItem *)self.toolbarItems.firstObject).enabled = NO;
    [engine build];
    // The engine reserves its output directory synchronously. Callers need it
    // for the running log and cache metadata, before buildCompletion fires.
    self.lastBuild = engine.lastBuild;
}
@end
