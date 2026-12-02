// StudioEditor.h — public interface of the Dylix editor.
// Transcribed verbatim from App/Studio.m (Dylix v1.1.1, a5564965, Build255).
// The @interface blocks below are copied character-for-character from the
// Studio.m excerpts assembled in StudioEditor.m; only the file they live in
// is new. Two methods are additionally declared at the bottom (openFile: /
// closeFile:): they exist in the StudioEditor @implementation in Studio.m
// but were never in a header; declaring them is the Swift-wrapper seam and
// changes no behaviour.

#import <UIKit/UIKit.h>
#import "ProjectSafety.h" // TMCLineIndex (gutter line numbers)

NS_ASSUME_NONNULL_BEGIN

@class DylixCompilerController;
@class TMCLogTransition;

@interface StudioGutter : UIView
@property(weak) UITextView *textView;
@property NSDictionary<NSNumber *,NSString *> *issues;
@property TMCLineIndex *index;
- (void)drawLineNumbers;
@end

@interface StudioDiagnosticLayoutManager : NSLayoutManager
@property(nonatomic) NSRange flashRange;
@end

// Explicit TextKit 1 layout matches the geometry used by line numbers and
// diagnostics. Avoid UITextView's lazy switch from TextKit 2 during drawing.
@interface StudioCodeTextView : UITextView
@property StudioGutter *lineNumbers;
@property NSUInteger pasteRevision;
@end

// Workspace actions a child controller may implement. Declared as a
// UIViewController category because ProjectWorkspace.inc sends
// [editor save] through a UIViewController-typed reference; in the
// original Studio.m this category preceded the ProjectWorkspace
// include, and it must likewise be visible before that include point
// here (StudioEditor.m includes the .inc after importing this header).
@interface UIViewController (TFAIWorkspaceActions)
- (void)background;
- (BOOL)save;
@end

@interface StudioText : UIViewController <UITextViewDelegate>
@property UITextView *text;
@property NSString *content;
@property BOOL logMode;
@property UISegmentedControl *filter;
@property UIButton *bottom;
- (void)updateLog:(NSString *)value;
@end

@interface StudioValueEditor : UIViewController
@property NSString *value;
@property NSString *helpText;
@property UITextView *input;
@property(copy) void (^completion)(NSString *);
@end

@interface StudioFiles : UITableViewController <UISearchResultsUpdating,UISearchControllerDelegate,UIDocumentPickerDelegate>
@property NSString *root;
@property(copy) void (^selection)(NSString *);
@property(copy) void (^changed)(NSString *,NSString *);
@property BOOL readOnly;
@property UILabel *fileTitle;
@property NSLayoutConstraint *titleWidth;
@property NSArray *files;
@property NSArray *visibleFiles;
@property NSDictionary *modificationDates;
@property UISegmentedControl *sortControl;
@property UISearchController *fileSearch;
@property NSString *pendingFile;
@end

@interface StudioRepairPreview : UIViewController
@property NSString *root;
@property NSArray *diagnostics;
@property NSString *logText;
@property NSArray *findings;
@property NSMutableSet *selected;
@property NSMutableArray *editChoices;
@property UIStackView *content;
@property NSArray *plan;
@property(copy) void (^completion)(void);
@end

@interface StudioDiagnostics : UITableViewController <UIDocumentPickerDelegate>
@property NSString *root;
@property(copy) void (^repairCompletion)(void);
@property NSArray *items;
@property NSString *logText;
@property UIBarButtonItem *scanButton;
@property(copy) void (^selection)(NSDictionary *);
@end

@interface StudioEditor : UIViewController <UITextViewDelegate>
@property NSString *root;
@property NSString *filename;
@property UITextView *editor;
@property UILabel *saved;
@property UIButton *logButton;
@property UILabel *logTitle;
@property UILabel *logDetail;
@property UIImageView *logIcon;
@property UILabel *language;
@property UILabel *position;
@property UILabel *sdkLabel;
@property StudioGutter *gutter;
@property(copy) void (^initialSyntaxReady)(void);
@property TMCLogTransition *logTransition;
@property BOOL highlighting;
@property NSUInteger syntaxRevision;
@property NSArray *fileDiagnostics;
@property NSArray *cachedDiagnostics;
@property NSString *diagnosticsStamp;
@property NSString *diagnosticSource;
@property NSRange jumpRange;
@property NSDictionary *pendingDiagnostic;
@property NSUInteger jumpRevision;
@property UILabel *diagnosticHint;
@property NSUInteger searchOffset;
@property NSString *searchQuery;
@property NSString *replacement;
@property UISegmentedControl *tabs;
@property UIScrollView *tabScroll;
@property UIStackView *tabRow;
@property NSMutableArray<NSString *> *opened;
@property UIStackView *layout;
@property NSLayoutConstraint *keyboardBottomConstraint;
@property NSLayoutConstraint *safeBottomConstraint;
@property UIButton *dismissKeyboardItem;
@property UIView *consolePanel;
@property UIView *statusPanel;
@property UIView *metadataPanel;
@property DylixCompilerController *engine;
@property(weak) UINavigationController *aiNavigation;
@property NSTimer *timer;
@property BOOL dirty;
@property NSData *loadedData;
@property NSDictionary *pendingDraft;
@property BOOL conflictPending;
@property NSMutableDictionary *documentPositions;
@property NSProgress *snapshotProgress;
@property NSString *queuedBuildID;
@property UIScrollView *symbolScroll;
@property dispatch_queue_t draftQueue;
@property BOOL followingLog;
@property UIButton *logBottomButton;
@property BOOL busy;
@property BOOL fullLog;
@property BOOL keyboardVisible;
@property BOOL editorVisible;
@property BOOL syntaxDeferred;
@property BOOL logVisible;
@property UIButton *logToggleItem;
@property UIButton *closeAllButton;
@property UITextView *logView;
@property(weak) StudioText *logController;
@property NSString *snapshot;

// File-navigation API. Implemented in StudioEditor.m (Studio.m excerpts);
// declared here so the Swift wrapper and other lanes can drive the editor.
// build is declared on the same basis: TMCStudioResumeBuild in
// DylixCore/StudioProjects.m drives it from another translation unit.
@property(nonatomic, copy, nullable) void (^openWorkspaceChat)(void);
@property(nonatomic, copy, nullable) void (^openWorkspaceStorage)(void);
@property(nonatomic, copy, nullable) NSString *workspaceSessionID;
- (BOOL)prepareToLeaveEditor;
- (void)jumpToDiagnostic:(NSDictionary *)diagnostic NS_SWIFT_NAME(jump(toDiagnostic:));
- (void)openFile:(NSString *)name;
- (void)closeFile:(NSString *)name;
- (void)build;
// save is implemented by StudioEditor (StudioEditor.m) and declared
// here for typed StudioEditor receivers; the workspace's
// UIViewController-typed call is covered by the category above.
- (BOOL)save;
@end

NS_ASSUME_NONNULL_END
