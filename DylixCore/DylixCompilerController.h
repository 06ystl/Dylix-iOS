// DylixCompilerController.h — thin UI shell for the Dylix compiler.
// Verbatim copy of Dylix App/CompilerController.h (a5564965) with only the
// class renamed CompilerController -> DylixCompilerController. Every public
// property, callback and method signature is preserved, including
// buildProgress / buildCompletion / importSource / runProof / exportResult,
// so existing callers (Studio.m, TFStudioImportReceived) only need the
// class-name update — see the lane-3 report for the three call sites.
// The implementation lives in DylixCompilerController.m; the build pipeline
// it used to contain now lives in DylixCompilerEngine.m.

#import <UIKit/UIKit.h>
@class MBProgressHUD;
@interface DylixCompilerController : UIViewController <UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate>
@property(nonatomic) UITextView *console;
@property(nonatomic) NSString *importedSource;
@property(nonatomic) NSString *importedProject;
@property(nonatomic,copy) NSString *projectOutputID;
@property(nonatomic) UIDocumentPickerViewController *activePicker;
@property(nonatomic,weak) UIViewController *presentationHost;
@property(nonatomic) BOOL importInProgress;
@property(nonatomic) BOOL pickingArchive;
@property(nonatomic) NSProgress *archiveProgress;
@property(nonatomic) MBProgressHUD *archiveHUD;
@property(nonatomic) NSString *archiveWorkRoot;
@property(nonatomic) NSString *archiveInputPath;
@property(nonatomic) NSString *archiveProjectName;

@property(nonatomic) NSString *lastPackage;
@property(nonatomic) NSString *lastBuild;
@property(nonatomic) BOOL hasBuilt;
@property(atomic) BOOL cancelRequested;
@property(nonatomic,copy) void (^buildProgress)(NSString *,double);
// nil keeps manual-build checkpoint behavior; AI sets a session-only namespace.
@property(nonatomic,copy) NSString *checkpointCacheDirectory;
@property(nonatomic) NSString *pendingImportedProject;
@property(nonatomic,copy) void (^importCompletion)(NSString *path);
@property(nonatomic,copy) void (^buildCompletion)(BOOL success);
- (void)importSource;
- (void)openFilePicker;
- (void)openArchivePicker;
- (void)loadDocumentsProject;
- (void)importArchiveURL:(NSURL *)url;
- (void)importURLs:(NSArray<NSURL *> *)urls;
- (void)runProof;
- (void)exportResult;
@end
