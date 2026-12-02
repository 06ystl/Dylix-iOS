// StudioEditor.m — Dylix editor, extracted verbatim from App/Studio.m.
// See EDITOR.md: the editor has no standalone file in Dylix; it lives inside
// Studio.m (1680 lines). L6 owns the 3-Tab shell (TFStudioTabs) in Studio.m;
// this file owns only the editor body. DO NOT edit the excerpts to 'tidy' them;
// integration work is hoisting the shared helpers listed in EDITOR.md.
//
// Required imports at integration time (kept as a single umbrella import so
// the file compiles once the lanes land): UIKit, JavaScriptCore, ProjectSafety.h
// (TMCLineIndex), GitService.h / GitPreferences.h / GitAutomation.h / GitUI.h
// (TMCGit*), SDKResources.h (TMCSDKBuildSettings), DylixCompilerController.h,
// plus the AI contracts (TFAI*) and the Studio.m static helpers (Config, Child,
// ProjectName, Message, Label, Gold, Docs, Projects, JSONWrite, ...).

#import "StudioEditor.h"
#import <JavaScriptCore/JavaScriptCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CommonCrypto/CommonDigest.h>
// Integration imports (closeout 2026-11-11): declarations for the globals
// this file calls. All headers verified present in the new tree; all
// resolve via HEADER_SEARCH_PATHS (DylixCore / DylixAI/ObjC / DylixFeatures/Git).
#import "AIContracts.h"
#import "AIV2Contracts.h"
#import "TFAIBuildCache.h"
#import "TFAIBuildQueue.h"
#import "TFAIArtifactInspection.h"
#import "GlassSupport.h"
#import "LinkSupport.h"
#import "SDKResources.h"
#import "CompatibilityRepair.h"
#import "RuntimeDiagnostics.h"
#import "GitPreferences.h"
#import "GitAutomation.h"
#import "GitUI.h"
#import "GitService.h"
#import "DylixCompilerController.h"
#import "DylixCompilerEngine.h"
#import "StudioBuildResults.h"
#import "StudioProjectSettings.h"
#import "DylixTerminalPresenter.h"

// Shared Studio.m static helpers hoisted verbatim (see DylixCore/StudioHelpers.inc).
#include "StudioHelpers.inc"
// TFAIProjectWorkspace + TFDetachWorkspaceEditor, verbatim from
// App/ProjectWorkspace.inc (originally #included by App/Studio.m:793).
#include "ProjectWorkspace.inc"

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 86-101 (TMCBlankKeyboardDismiss + ApplyTheme + RecordRecent + MarkSaved).
// Extracted by L4 migration; not edited except this banner.
// Shared helpers used here are defined elsewhere in Studio.m or other
// lanes; see EDITOR.md for the dependency inventory.

@interface TMCBlankKeyboardDismiss : NSObject <UIGestureRecognizerDelegate>
@end
@implementation TMCBlankKeyboardDismiss
+ (instancetype)shared{static TMCBlankKeyboardDismiss *value;static dispatch_once_t once;dispatch_once(&once,^{value=[TMCBlankKeyboardDismiss new];});return value;}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch{UIResponder *responder=gesture.view;while(responder){if([responder isKindOfClass:NSClassFromString(@"StudioEditor")])return NO;responder=responder.nextResponder;}for(UIView *v=touch.view;v;v=v.superview){if([v isKindOfClass:UITextView.class]){UITextView *text=(id)v;if(!text.isFirstResponder)return NO;CGRect used=[text.layoutManager usedRectForTextContainer:text.textContainer];CGPoint point=[touch locationInView:text];return point.y>CGRectGetMaxY(used)+text.textContainerInset.top+18;}if([v isKindOfClass:UIControl.class])return NO;}return YES;}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b{return YES;}
- (void)tap:(UITapGestureRecognizer *)gesture{[gesture.view endEditing:YES];}
@end
static void ApplyTheme(UIViewController *vc) { if(![NSStringFromClass(vc.class) isEqual:@"StudioEditor"]){BOOL installed=NO;for(UIGestureRecognizer *gesture in vc.view.gestureRecognizers)if([gesture.name isEqual:@"TMCBlankKeyboardDismiss"])installed=YES;if(!installed){TMCBlankKeyboardDismiss *handler=[TMCBlankKeyboardDismiss shared];UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:handler action:@selector(tap:)];tap.name=@"TMCBlankKeyboardDismiss";tap.delegate=handler;tap.cancelsTouchesInView=NO;[vc.view addGestureRecognizer:tap];}}NSInteger t=[NSUserDefaults.standardUserDefaults integerForKey:@"StudioTheme"]; UIUserInterfaceStyle style=t==1?UIUserInterfaceStyleDark:t==2?UIUserInterfaceStyleLight:UIUserInterfaceStyleUnspecified;vc.view.window.overrideUserInterfaceStyle=style;if(vc.overrideUserInterfaceStyle!=style)vc.overrideUserInterfaceStyle=style;if(vc.navigationController.overrideUserInterfaceStyle!=style)vc.navigationController.overrideUserInterfaceStyle=style; }
static UILabel *Label(NSString *t, CGFloat size, BOOL bold) { UILabel *l=[UILabel new]; l.text=t; l.font=[UIFont systemFontOfSize:size weight:bold?UIFontWeightSemibold:UIFontWeightRegular]; l.numberOfLines=0; return l; }
static UIButton *Button(NSString *t, NSString *symbol, id target, SEL action, BOOL primary) { UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem]; UIButtonConfiguration *c=TMCButtonConfiguration(primary); c.title=t; c.image=[UIImage systemImageNamed:symbol]; c.imagePadding=10; c.cornerStyle=UIButtonConfigurationCornerStyleLarge; c.contentInsets=NSDirectionalEdgeInsetsMake(17,18,17,18); c.baseBackgroundColor=primary?Gold():UIColor.secondarySystemBackgroundColor; c.baseForegroundColor=primary?[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t){return t.userInterfaceStyle==UIUserInterfaceStyleDark?UIColor.blackColor:UIColor.whiteColor;}]:UIColor.labelColor; b.configuration=c; [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside]; return b; }
static UIStackView *Stack(UIView *parent) { UIStackView *s=[UIStackView new]; s.axis=UILayoutConstraintAxisVertical;s.spacing=16;s.translatesAutoresizingMaskIntoConstraints=NO;[parent addSubview:s]; return s; }
static UIVisualEffectView *Glass(void) {UIVisualEffect *effect=TMCGlassEffect(NO);UIVisualEffectView *v=[[UIVisualEffectView alloc] initWithEffect:effect];v.layer.cornerRadius=22;v.clipsToBounds=YES;if(!effect)v.backgroundColor=UIColor.secondarySystemBackgroundColor;return v;}
static void RecordRecent(NSString *p) { NSMutableArray *a=[[NSUserDefaults.standardUserDefaults arrayForKey:@"StudioRecent"] mutableCopy]?:[NSMutableArray new];[a removeObject:p.lastPathComponent];[a insertObject:p.lastPathComponent atIndex:0];if(a.count>20)[a removeObjectsInRange:NSMakeRange(20,a.count-20)];[NSUserDefaults.standardUserDefaults setObject:a forKey:@"StudioRecent"]; }

static void MarkSaved(NSString *root) { [[TMCGitAutomation shared] saved:root]; JSONWrite(@{@"lastSaved":@(NSDate.date.timeIntervalSince1970)},[root stringByAppendingPathComponent:@".studio-state.json"],nil); }

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 102-130 (LastSaved / DiagnosticOffset / SavedTimeLabel / SyntaxTokens (highlight.js via JSContext) / RenderBuildLog).
// Extracted by L4 migration; not edited except this banner.
// Shared helpers used here are defined elsewhere in Studio.m or other
// lanes; see EDITOR.md for the dependency inventory.

static NSDate *LastSaved(NSString *root,NSUInteger *count) {
 NSData *data=[NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:@".studio-state.json"]];NSDictionary *state=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;id stamp=[state isKindOfClass:NSDictionary.class]?state[@"lastSaved"]:nil;
 NSDate *latest=[stamp isKindOfClass:NSNumber.class]?[NSDate dateWithTimeIntervalSince1970:[stamp doubleValue]]:nil;NSDirectoryEnumerator *e=[NSFileManager.defaultManager enumeratorAtPath:root];for(NSString *name in e){if([name.lastPathComponent hasPrefix:@"."]){[e skipDescendants];continue;}NSDictionary *a=[NSFileManager.defaultManager attributesOfItemAtPath:[root stringByAppendingPathComponent:name] error:nil];if([a[NSFileType] isEqual:NSFileTypeSymbolicLink]){[e skipDescendants];continue;}if([a[NSFileType] isEqual:NSFileTypeDirectory])continue;if(count)(*count)++;NSDate *date=a[NSFileModificationDate];if(date&&(!latest||[date compare:latest]==NSOrderedDescending))latest=date;}return latest;
}
// Clang columns count UTF-8 bytes; UITextView positions count UTF-16 units.
static NSUInteger DiagnosticOffset(NSString *text,NSUInteger line,NSUInteger column) {
 NSUInteger row=1,at=0;while(at<text.length&&row<line)if([text characterAtIndex:at++]=='\n')row++;
 NSUInteger remaining=column>0?column-1:0;while(at<text.length&&remaining&&[text characterAtIndex:at]!='\n'){unichar c=[text characterAtIndex:at];NSUInteger width=1,bytes=c<0x80?1:c<0x800?2:3;if(CFStringIsSurrogateHighCharacter(c)&&at+1<text.length&&CFStringIsSurrogateLowCharacter([text characterAtIndex:at+1])){width=2;bytes=4;}if(remaining<bytes)break;remaining-=bytes;at+=width;}return at;
}
static NSString *SavedTimeLabel(NSDate *date,NSDate *now) {
 if(!date)return @"暂无记录";NSTimeInterval age=[now timeIntervalSinceDate:date];
 if(age<0){NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=@"MM-dd HH:mm";return [f stringFromDate:date];}
 if(age<60)return @"刚刚";
 if(age<3600)return [NSString stringWithFormat:@"%ld分钟前",(long)floor(age/60)];
 if(age<86400)return [NSString stringWithFormat:@"%ld小时前",(long)floor(age/3600)];
 NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=[NSCalendar.currentCalendar isDate:date equalToDate:now toUnitGranularity:NSCalendarUnitYear]?@"MM-dd HH:mm":@"yyyy-MM-dd HH:mm";return [f stringFromDate:date];
}
static void SyntaxTokens(NSString *text,NSString *language,BOOL (^current)(void),void (^completion)(NSArray *)) {
 static dispatch_queue_t queue;static dispatch_once_t once;dispatch_once(&once,^{queue=dispatch_queue_create("studio.syntax",DISPATCH_QUEUE_SERIAL);});
 dispatch_async(queue,^{@autoreleasepool{if(!current())return;static NSCache *cache; if(!cache){cache=[NSCache new];cache.totalCostLimit=8*1024*1024;}NSArray *key=@[language,text];NSArray *cached=[cache objectForKey:key];if(cached){dispatch_async(dispatch_get_main_queue(),^{completion(cached);});return;}static JSContext *context;if(!context){context=[JSContext new];NSString *dir=[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"Editor"];[context evaluateScript:[NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"highlight-11.11.1.min.js"] encoding:NSUTF8StringEncoding error:nil]?:@""];[context evaluateScript:[NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"tokenize.js"] encoding:NSUTF8StringEncoding error:nil]?:@""];}
 context.exception=nil;JSValue *result=[context[@"studioTokens"] callWithArguments:@[text,language]];NSArray *tokens=context.exception?nil:result.toArray;if(tokens)[cache setObject:tokens forKey:key cost:text.length*2+tokens.count*64];dispatch_async(dispatch_get_main_queue(),^{completion(tokens?:@[]);});}});
}

static void RenderBuildLog(UITextView *view, NSString *value, BOOL tail) {
 if(!view||[view.text isEqualToString:value])return;
 NSMutableAttributedString *text=[[NSMutableAttributedString alloc] initWithString:value?:@"" attributes:@{NSFontAttributeName:[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular],NSForegroundColorAttributeName:UIColor.labelColor}];
 [value enumerateSubstringsInRange:NSMakeRange(0,value.length) options:NSStringEnumerationByLines usingBlock:^(NSString *line,NSRange range,NSRange enclosing,BOOL *stop){UIColor *color=nil;if([line containsString:@"BUILD SUCCEEDED"]||[line containsString:@"构建成功"]||[line containsString:@"生成文件："])color=UIColor.systemGreenColor;else if([line containsString:@"BUILD FAILED"]||[line containsString:@"构建失败"]||[line containsString:@"error:"])color=UIColor.systemRedColor;else if([line containsString:@"warning:"])color=UIColor.systemOrangeColor;else if([line hasPrefix:@"["])color=UIColor.secondaryLabelColor;if(color)[text addAttribute:NSForegroundColorAttributeName value:color range:range];if([line containsString:@"构建成功"]||[line containsString:@"构建失败"]||[line containsString:@"生成文件："]||[line containsString:@"签名状态："])[text addAttribute:NSFontAttributeName value:[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightSemibold] range:range];}];
 BOOL nearBottom=view.contentSize.height-view.contentOffset.y-view.bounds.size.height<80;TMCEnableTextLinks(view);CGPoint offset=view.contentOffset;view.attributedText=text;if(tail&&nearBottom&&text.length)[view scrollRangeToVisible:NSMakeRange(text.length-1,1)];else [view setContentOffset:offset animated:NO];
}

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 132-164 (TMCLogPresentation / TMCLogAnimator / TMCLogTransition (log-panel presentation)).
// Extracted by L4 migration; not edited except this banner.
// Shared helpers used here are defined elsewhere in Studio.m or other
// lanes; see EDITOR.md for the dependency inventory.

// Animate only the log panel. The source editor keeps its bounds, scale and
// TextKit geometry throughout presentation and dismissal.
@interface TMCLogPresentation : UIPresentationController
@property UIView *shade;
@property BOOL expanded;
@property CGFloat panStartY;
@end
@implementation TMCLogPresentation
- (CGRect)frameOfPresentedViewInContainerView{CGRect bounds=self.containerView.bounds;CGFloat top=self.expanded?self.containerView.safeAreaInsets.top+12:bounds.size.height*.42;CGFloat width=MIN(bounds.size.width,760);return CGRectMake((bounds.size.width-width)/2,top,width,bounds.size.height-top);}
- (void)presentationTransitionWillBegin{self.shade=[[UIView alloc] initWithFrame:self.containerView.bounds];self.shade.backgroundColor=[UIColor colorWithWhite:0 alpha:.22];self.shade.alpha=0;self.shade.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[self.shade addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];[self.containerView insertSubview:self.shade atIndex:0];[self.presentedViewController.transitionCoordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context){self.shade.alpha=1;} completion:nil];
 self.presentedView.layer.cornerRadius=22;self.presentedView.layer.maskedCorners=kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner;self.presentedView.clipsToBounds=YES;
 UINavigationController *nav=(UINavigationController *)self.presentedViewController;[nav.navigationBar addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
}
- (void)containerViewWillLayoutSubviews{self.presentedView.frame=self.frameOfPresentedViewInContainerView;self.shade.frame=self.containerView.bounds;}
- (void)dismissalTransitionWillBegin{[self.presentedViewController.transitionCoordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context){self.shade.alpha=0;} completion:nil];}
- (void)dismissalTransitionDidEnd:(BOOL)completed{if(completed)[self.shade removeFromSuperview];}
- (void)close{[self.presentedViewController dismissViewControllerAnimated:YES completion:nil];}
- (void)pan:(UIPanGestureRecognizer *)gesture{CGFloat delta=[gesture translationInView:self.containerView].y;if(gesture.state==UIGestureRecognizerStateBegan)self.panStartY=self.presentedView.frame.origin.y;if(gesture.state==UIGestureRecognizerStateChanged){CGRect f=self.presentedView.frame;f.origin.y=MAX(self.containerView.safeAreaInsets.top+12,self.panStartY+delta);f.size.height=self.containerView.bounds.size.height-f.origin.y;self.presentedView.frame=f;}if(gesture.state==UIGestureRecognizerStateEnded||gesture.state==UIGestureRecognizerStateCancelled){if(delta>120){[self close];return;}if(delta < -50)self.expanded=YES;else if(delta>50)self.expanded=NO;[UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled()?0:.22 animations:^{self.presentedView.frame=self.frameOfPresentedViewInContainerView;}];}}
@end
@interface TMCLogAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property BOOL presenting;
@end
@implementation TMCLogAnimator
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context{return UIAccessibilityIsReduceMotionEnabled()?0:.25;}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context{UIViewController *controller=[context viewControllerForKey:self.presenting?UITransitionContextToViewControllerKey:UITransitionContextFromViewControllerKey];UIView *view=controller.view;CGRect frame=[context finalFrameForViewController:controller];if(self.presenting){view.frame=frame;[context.containerView addSubview:view];view.transform=CGAffineTransformMakeTranslation(0,context.containerView.bounds.size.height-frame.origin.y);} [UIView animateWithDuration:[self transitionDuration:context] delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{view.transform=self.presenting?CGAffineTransformIdentity:CGAffineTransformMakeTranslation(0,context.containerView.bounds.size.height-view.frame.origin.y);} completion:^(BOOL finished){[context completeTransition:!context.transitionWasCancelled];}];}
@end
@interface TMCLogTransition : NSObject <UIViewControllerTransitioningDelegate>
@end
@implementation TMCLogTransition
- (UIPresentationController *)presentationControllerForPresentedViewController:(UIViewController *)presented presentingViewController:(UIViewController *)presenting sourceViewController:(UIViewController *)source{return [[TMCLogPresentation alloc] initWithPresentedViewController:presented presentingViewController:presenting];}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented presentingController:(UIViewController *)presenting sourceController:(UIViewController *)source{TMCLogAnimator *a=[TMCLogAnimator new];a.presenting=YES;return a;}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed{TMCLogAnimator *a=[TMCLogAnimator new];return a;}
@end

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 166-203 (StudioText + StudioValueEditor).
// Extracted by L4 migration; not edited except this banner.
// Shared helpers used here are defined elsewhere in Studio.m or other
// lanes; see EDITOR.md for the dependency inventory.

@implementation StudioText
- (void)viewDidLoad {
 [super viewDidLoad];ApplyTheme(self);self.view.backgroundColor=UIColor.systemBackgroundColor;
 self.text=[UITextView new];self.text.editable=NO;self.text.selectable=YES;self.text.delegate=self;TMCEnableTextLinks(self.text);self.text.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];self.text.text=self.content;self.text.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:self.text];
 UILongPressGestureRecognizer *copy=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(copyLog:)];[self.text addGestureRecognizer:copy];
 NSLayoutYAxisAnchor *top=self.view.safeAreaLayoutGuide.topAnchor;
 if(self.logMode){self.filter=[[UISegmentedControl alloc] initWithItems:@[@"全部",@"错误",@"警告"]];self.filter.selectedSegmentIndex=0;self.filter.translatesAutoresizingMaskIntoConstraints=NO;[self.filter addTarget:self action:@selector(filterChanged) forControlEvents:UIControlEventValueChanged];[self.view addSubview:self.filter];[NSLayoutConstraint activateConstraints:@[[self.filter.topAnchor constraintEqualToAnchor:top constant:8],[self.filter.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],[self.filter.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],[self.filter.heightAnchor constraintGreaterThanOrEqualToConstant:36]]];top=self.filter.bottomAnchor;
 self.bottom=Button(@"回到底部",@"arrow.down",self,@selector(toBottom),NO);self.bottom.hidden=YES;self.bottom.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:self.bottom];[NSLayoutConstraint activateConstraints:@[[self.bottom.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],[self.bottom.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],[self.bottom.heightAnchor constraintGreaterThanOrEqualToConstant:44]]];}
 [NSLayoutConstraint activateConstraints:@[[self.text.topAnchor constraintEqualToAnchor:top constant:6],[self.text.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[self.text.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[self.text.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor]]];[self.view bringSubviewToFront:self.bottom?:self.text];
 self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"完成" style:UIBarButtonItemStyleDone target:self action:@selector(done)];
}
- (void)updateLog:(NSString *)value{self.content=value?:@"";NSString *display=self.content;NSInteger mode=self.filter.selectedSegmentIndex;if(mode>0){NSMutableArray *lines=[NSMutableArray new];NSInteger context=0;for(NSString *line in [display componentsSeparatedByString:@"\n"]){BOOL match=mode==1?([line containsString:@"error:"]||[line containsString:@"构建失败"]||[line containsString:@"BUILD FAILED"]||[line containsString:@"package error"]):[line containsString:@"warning:"];if(match)context=3;if(context>0){[lines addObject:line];context--;}}display=lines.count?[lines componentsJoinedByString:@"\n"]:@"当前没有匹配的诊断";}RenderBuildLog(self.text,display,YES);[self scrollViewDidScroll:self.text];}
- (void)filterChanged{self.text.text=@"";[self updateLog:self.content];}
- (void)toBottom{if(self.text.text.length)[self.text scrollRangeToVisible:NSMakeRange(self.text.text.length-1,1)];self.bottom.hidden=YES;}
- (void)scrollViewDidScroll:(UIScrollView *)scroll{self.bottom.hidden=scroll.contentSize.height-scroll.contentOffset.y-scroll.bounds.size.height<80;}
- (void)copyLog:(UILongPressGestureRecognizer *)gesture{if(gesture.state!=UIGestureRecognizerStateBegan)return;UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"日志" message:nil preferredStyle:UIAlertControllerStyleActionSheet];[sheet addAction:[UIAlertAction actionWithTitle:@"复制全部日志" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){UIPasteboard.generalPasteboard.string=self.text.text?:@"";}]];[sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];sheet.popoverPresentationController.sourceView=self.text;sheet.popoverPresentationController.sourceRect=CGRectMake(self.text.bounds.size.width/2,self.text.bounds.size.height/2,1,1);[self presentViewController:sheet animated:YES completion:nil];}
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

@implementation StudioValueEditor
- (void)viewDidLoad{[super viewDidLoad];ApplyTheme(self);self.view.backgroundColor=UIColor.systemBackgroundColor;self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"完成" style:UIBarButtonItemStyleDone target:self action:@selector(done)];UILabel *help=Label(self.helpText?:@"编辑后点完成，校验通过即自动保存。",12,NO);help.numberOfLines=0;help.textColor=UIColor.secondaryLabelColor;self.input=[UITextView new];self.input.text=self.value;self.input.font=[UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightRegular];self.input.autocapitalizationType=UITextAutocapitalizationTypeNone;self.input.autocorrectionType=UITextAutocorrectionTypeNo;self.input.smartQuotesType=UITextSmartQuotesTypeNo;self.input.accessibilityLabel=self.title;self.input.backgroundColor=UIColor.secondarySystemBackgroundColor;self.input.layer.cornerRadius=12;self.input.layer.borderWidth=1;self.input.layer.borderColor=UIColor.separatorColor.CGColor;self.input.textContainerInset=UIEdgeInsetsMake(14,12,14,12);for(UIView *v in @[help,self.input]){v.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:v];}[NSLayoutConstraint activateConstraints:@[[help.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],[help.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],[help.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],[self.input.topAnchor constraintEqualToAnchor:help.bottomAnchor constant:12],[self.input.leadingAnchor constraintEqualToAnchor:help.leadingAnchor],[self.input.trailingAnchor constraintEqualToAnchor:help.trailingAnchor],[self.input.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-12]]];}
- (void)cancel{[self dismissViewControllerAnimated:YES completion:nil];}
- (void)done{NSString *value=self.input.text?:@"";void (^completion)(NSString *)=self.completion;[self dismissViewControllerAnimated:YES completion:^{if(completion)completion(value);}];}
@end

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 532-578 (StudioFiles (file browser)).
// Extracted by L4 migration; not edited except this banner.
// Shared helpers used here are defined elsewhere in Studio.m or other
// lanes; see EDITOR.md for the dependency inventory.

@implementation StudioFiles
- (void)viewDidLoad {
 [super viewDidLoad];ApplyTheme(self);self.files=@[];self.visibleFiles=@[];self.fileTitle=Label(@"",17,YES);self.fileTitle.numberOfLines=1;self.fileTitle.lineBreakMode=NSLineBreakByTruncatingTail;self.fileTitle.adjustsFontSizeToFitWidth=NO;self.titleWidth=[self.fileTitle.widthAnchor constraintLessThanOrEqualToConstant:220];self.titleWidth.active=YES;self.navigationItem.titleView=self.fileTitle;[self updateFileTitle];
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSMutableArray *files=[NSMutableArray new];NSMutableDictionary *dates=[NSMutableDictionary new];NSDirectoryEnumerator *enumerator=[NSFileManager.defaultManager enumeratorAtPath:self.root];
 for(NSString *path in enumerator){if([path.lastPathComponent hasPrefix:@"."]){[enumerator skipDescendants];continue;}NSDictionary *attributes=[NSFileManager.defaultManager attributesOfItemAtPath:[self.root stringByAppendingPathComponent:path] error:nil];if([attributes[NSFileType] isEqual:NSFileTypeSymbolicLink]){[enumerator skipDescendants];continue;}if([attributes[NSFileType] isEqual:NSFileTypeDirectory])continue;if(Child(self.root,path)){[files addObject:path];dates[path]=attributes[NSFileModificationDate]?:NSDate.distantPast;}}
dispatch_async(dispatch_get_main_queue(),^{self.modificationDates=dates;self.files=files;[self sortChanged];[self updateFileTitle];});});
 [self updateFileTitle];self.sortControl=[[UISegmentedControl alloc] initWithItems:@[@"最近修改",@"名称 A–Z"]];self.sortControl.selectedSegmentIndex=0;[self.sortControl addTarget:self action:@selector(sortChanged) forControlEvents:UIControlEventValueChanged];UIView *header=[[UIView alloc] initWithFrame:CGRectMake(0,0,320,50)];self.sortControl.translatesAutoresizingMaskIntoConstraints=NO;[header addSubview:self.sortControl];[NSLayoutConstraint activateConstraints:@[[self.sortControl.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],[self.sortControl.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],[self.sortControl.topAnchor constraintEqualToAnchor:header.topAnchor constant:6],[self.sortControl.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-6]]];self.tableView.tableHeaderView=header;
 self.fileSearch=[[UISearchController alloc] initWithSearchResultsController:nil];self.fileSearch.searchResultsUpdater=self;self.fileSearch.delegate=self;self.fileSearch.obscuresBackgroundDuringPresentation=NO;self.fileSearch.searchBar.placeholder=@"搜索文件名或路径";self.fileSearch.searchBar.autocapitalizationType=UITextAutocapitalizationTypeNone;self.fileSearch.searchBar.autocorrectionType=UITextAutocorrectionTypeNo;self.navigationItem.searchController=self.fileSearch;self.navigationItem.hidesSearchBarWhenScrolling=NO;self.definesPresentationContext=YES;self.tableView.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;
 UIBarButtonItem *import=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(importProjectFiles)];import.accessibilityLabel=@"导入项目文件";self.navigationItem.rightBarButtonItem=import;import.enabled=!self.readOnly;
}
- (void)importProjectFiles {
 if(self.readOnly){Message(self,@"项目只读",@"当前项目正在构建，暂时不能导入文件。");return;}
 UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]initWithDocumentTypes:@[@"public.item"] inMode:UIDocumentPickerModeImport];
 picker.allowsMultipleSelection=YES;picker.delegate=self;[self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
 NSMutableArray<NSString *> *failures=[NSMutableArray new];NSFileManager *fm=NSFileManager.defaultManager;
 for(NSURL *url in urls){BOOL scoped=[url startAccessingSecurityScopedResource];__block NSError *failure=nil;NSString *destination=[self.root stringByAppendingPathComponent:url.lastPathComponent];
  NSFileCoordinator *coordinator=[[NSFileCoordinator alloc]initWithFilePresenter:nil];NSError *coordinationError=nil;
  [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingForUploading error:&coordinationError byAccessor:^(NSURL *safeURL){
   BOOL directory=NO;if(![fm fileExistsAtPath:safeURL.path isDirectory:&directory]||directory){failure=[NSError errorWithDomain:@"Dylix.ProjectImport" code:1 userInfo:@{NSLocalizedDescriptionKey:@"仅支持导入单个文件"}];return;}
   if([fm fileExistsAtPath:destination]){failure=[NSError errorWithDomain:@"Dylix.ProjectImport" code:2 userInfo:@{NSLocalizedDescriptionKey:@"项目中已存在同名文件"}];return;}
   if(![fm copyItemAtURL:safeURL toURL:[NSURL fileURLWithPath:destination] error:&failure])return;
  }];if(scoped)[url stopAccessingSecurityScopedResource];
  if(failure||coordinationError)[failures addObject:[NSString stringWithFormat:@"%@：%@",url.lastPathComponent,(failure?:coordinationError).localizedDescription?:@"未知错误"]];
 }
 if(failures.count){Message(self,@"部分文件导入失败",[failures componentsJoinedByString:@"\n"]);}
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSMutableArray *files=[NSMutableArray new];NSMutableDictionary *dates=[NSMutableDictionary new];for(NSString *path in [fm enumeratorAtPath:self.root]){if([path.lastPathComponent hasPrefix:@"."])continue;NSDictionary *attributes=[fm attributesOfItemAtPath:[self.root stringByAppendingPathComponent:path] error:nil];if([attributes[NSFileType] isEqual:NSFileTypeRegular]&&Child(self.root,path)){[files addObject:path];dates[path]=attributes[NSFileModificationDate]?:NSDate.distantPast;}}dispatch_async(dispatch_get_main_queue(),^{self.files=files;self.modificationDates=dates;[self sortChanged];[self updateFileTitle];});});
}
- (void)sortFilesByModification{self.files=[self.files sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){NSComparisonResult result=[self.modificationDates[b] compare:self.modificationDates[a]];return result==NSOrderedSame?[a localizedStandardCompare:b]:result;}];}
- (void)sortChanged{if(self.sortControl.selectedSegmentIndex==0)[self sortFilesByModification];else self.files=[self.files sortedArrayUsingSelector:@selector(localizedStandardCompare:)];[self updateSearchResultsForSearchController:self.fileSearch];}
- (void)updateSearchResultsForSearchController:(UISearchController *)search {NSString *query=[search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];self.visibleFiles=query.length?[self.files filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *name,NSDictionary *bindings){return [name rangeOfString:query options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location!=NSNotFound;}]]:self.files;[self.tableView reloadData];}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return self.visibleFiles.count;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath{UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];NSString *path=self.visibleFiles[indexPath.row];cell.textLabel.text=path.lastPathComponent;cell.textLabel.numberOfLines=1;cell.textLabel.lineBreakMode=NSLineBreakByTruncatingTail;cell.detailTextLabel.lineBreakMode=NSLineBreakByTruncatingTail;cell.accessibilityLabel=path;cell.textLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightMedium];cell.textLabel.textColor=FileColor(path);NSDate *modified=self.modificationDates[path];NSString *time=modified?SavedTimeLabel(modified,NSDate.date):@"未知";NSString *type=path.pathExtension.length?path.pathExtension.uppercaseString:@"配置";NSString *folder=path.stringByDeletingLastPathComponent;cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · 修改于 %@ · %@",type,time,folder.length?folder:@"项目根目录"];cell.detailTextLabel.font=[UIFont systemFontOfSize:10];cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;cell.imageView.image=[UIImage systemImageNamed:FileSymbol(path)];cell.imageView.tintColor=FileColor(path);return cell;}
- (void)finishSelection:(NSString *)path{[self.navigationController popViewControllerAnimated:YES];if(self.selection)self.selection(path);}
- (void)didDismissSearchController:(UISearchController *)search{if(self.pendingFile){NSString *path=self.pendingFile;self.pendingFile=nil;[self finishSelection:path];}}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath{NSString *path=self.visibleFiles[indexPath.row];if(self.fileSearch.active){self.pendingFile=path;self.fileSearch.active=NO;}else[self finishSelection:path];}
- (void)updateFileTitle{self.title=[NSString stringWithFormat:@"%@（%lu）",ProjectName(self.root),(unsigned long)self.files.count];self.fileTitle.text=self.title;self.fileTitle.accessibilityLabel=self.title;}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];self.titleWidth.constant=MAX(80,MIN(280,self.view.bounds.size.width-150));}
- (void)fileChanged:(NSString *)old replacement:(NSString *)replacement{
 NSMutableArray *files=[self.files mutableCopy];NSUInteger index=[files indexOfObject:old];if(index!=NSNotFound){if(replacement)files[index]=replacement;else[files removeObjectAtIndex:index];}self.files=files;
 NSMutableDictionary *dates=[self.modificationDates mutableCopy];NSDate *date=dates[old];[dates removeObjectForKey:old];if(replacement)dates[replacement]=date?:NSDate.date;self.modificationDates=dates;
 if(self.changed)self.changed(old,replacement);[self updateFileTitle];[self sortChanged];
}
- (void)shareFile:(NSString *)path{
 NSString *file=Child(self.root,path);if(!file||![NSFileManager.defaultManager fileExistsAtPath:file]){Message(self,@"文件已移除",@"请重新打开文件列表。");return;}
 UIActivityViewController *sheet=[[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:file]] applicationActivities:nil];sheet.popoverPresentationController.sourceView=self.view;sheet.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);[self presentViewController:sheet animated:YES completion:nil];
}
- (void)renameFile:(NSString *)path{
 if(self.readOnly)return;UIAlertController *a=[UIAlertController alertControllerWithTitle:@"重命名文件" message:@"明确的编译配置路径及已打开标签会同步更新。源码 include 引用和 Makefile 内的文件名请自行检查。" preferredStyle:UIAlertControllerStyleAlert];
 [a addTextFieldWithConfigurationHandler:^(UITextField *field){field.text=path.lastPathComponent;field.accessibilityLabel=@"文件名称";field.autocapitalizationType=UITextAutocapitalizationTypeNone;field.autocorrectionType=UITextAutocorrectionTypeNo;}];
 [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];[a addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(id action){NSString *name=[a.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];if(!NameOK(name)){Message(self,@"名称有误",@"请填写单个文件名，不包含路径字符。");return;}NSString *next=[path.stringByDeletingLastPathComponent stringByAppendingPathComponent:name];if([next isEqual:path])return;NSError *error=nil;if(!ChangeProjectFile(self.root,path,next,&error)){Message(self,@"重命名未完成",error.localizedDescription);return;}[self fileChanged:path replacement:next];}]];[self presentViewController:a animated:YES completion:nil];
}
- (void)deleteFile:(NSString *)path{
 if(self.readOnly)return;UIAlertController *a=[UIAlertController alertControllerWithTitle:@"确认删除文件？" message:[NSString stringWithFormat:@"将从当前项目删除“%@”，并移除明确的编译配置引用。此操作不可撤回。",path] preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];[a addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(id action){NSError *error=nil;if(!ChangeProjectFile(self.root,path,nil,&error)){Message(self,@"删除未完成",error.localizedDescription);return;}[self fileChanged:path replacement:nil];}]];[self presentViewController:a animated:YES completion:nil];
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)index{
 if(index.row>=self.visibleFiles.count)return nil;NSString *path=self.visibleFiles[index.row];__weak typeof(self) weak=self;
 UIContextualAction *share=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"分享" handler:^(id action,UIView *view,void(^done)(BOOL)){done(YES);[weak shareFile:path];}];share.image=[UIImage systemImageNamed:@"square.and.arrow.up"];share.backgroundColor=UIColor.systemGreenColor;
 UIContextualAction *rename=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"重命名" handler:^(id action,UIView *view,void(^done)(BOOL)){done(YES);[weak renameFile:path];}];rename.image=[UIImage systemImageNamed:@"pencil"];rename.backgroundColor=UIColor.systemYellowColor;
 UIContextualAction *remove=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"删除" handler:^(id action,UIView *view,void(^done)(BOOL)){done(YES);[weak deleteFile:path];}];remove.image=[UIImage systemImageNamed:@"trash"];
 UISwipeActionsConfiguration *actions=[UISwipeActionsConfiguration configurationWithActions:self.readOnly?@[share]:@[remove,rename,share]];actions.performsFirstActionWithFullSwipe=NO;return actions;
}
@end

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 632-654 (StudioDiagnostics).
// Extracted by L4 migration; not edited except this banner.
// Shared helpers used here are defined elsewhere in Studio.m or other
// lanes; see EDITOR.md for the dependency inventory.

@implementation StudioDiagnostics
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path{TMCEnableLinksInView(cell);}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];TMCEnableLinksInView(self.view);}
- (void)viewDidLoad{[super viewDidLoad];ApplyTheme(self);self.title=@"构建诊断";UIBarButtonItem *log=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"doc.text.magnifyingglass"] style:UIBarButtonItemStylePlain target:self action:@selector(fullLog)];log.accessibilityLabel=@"完整日志";UIBarButtonItem *repair=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"wand.and.stars"] style:UIBarButtonItemStylePlain target:self action:@selector(repair)];repair.accessibilityLabel=@"自动修复适配";repair.enabled=self.root.length>0;self.navigationItem.rightBarButtonItems=@[log,repair];UIBarButtonItem *undo=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.uturn.backward"] style:UIBarButtonItemStylePlain target:self action:@selector(undoRepair)];undo.accessibilityLabel=@"撤回上次修复";undo.enabled=self.root.length&&[NSFileManager.defaultManager fileExistsAtPath:[self.root stringByAppendingPathComponent:@".studio-repair-backup.json"]];self.scanButton=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.shield"] style:UIBarButtonItemStylePlain target:self action:@selector(scanRisks)];self.scanButton.accessibilityLabel=@"手动扫描运行风险";self.scanButton.enabled=self.root.length>0;self.toolbarItems=@[undo,[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil],self.scanButton];if(!self.items.count){UILabel *empty=Label(@"暂无构建诊断\n可点击底部盾牌图标手动扫描运行风险",14,NO);empty.textAlignment=NSTextAlignmentCenter;empty.textColor=UIColor.secondaryLabelColor;self.tableView.backgroundView=empty;}}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self.navigationController setToolbarHidden:NO animated:animated];}
- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point{NSDictionary *diagnostic=self.items[indexPath.row];NSString *text=[NSString stringWithFormat:@"%@:%@:%@\n%@",diagnostic[@"file"]?:diagnostic[@"path"],diagnostic[@"line"],diagnostic[@"column"],diagnostic[@"message"]];return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggested){return [UIMenu menuWithChildren:@[[UIAction actionWithTitle:@"复制错误信息" image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil handler:^(UIAction *action){UIPasteboard.generalPasteboard.string=text;}]]];}];}
- (void)scanRisks{self.scanButton.enabled=NO;dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSArray *risks=TFRuntimeRisks(self.root);dispatch_async(dispatch_get_main_queue(),^{self.scanButton.enabled=YES;NSMutableArray *base=[NSMutableArray new];for(NSDictionary *d in self.items)if(!d[@"automaticFix"])[base addObject:d];self.items=base;[self.tableView reloadData];if(!risks.count){Message(self,@"扫描完成",@"未发现当前三类启发式风险；此结果不代表运行验证通过。检查范围：KVC block、objc_msgSend 强制转换、动态类查找。注释与字符串已忽略；宏和复杂表达式可能漏报或误报。仅提供建议，不自动修改。");return;}NSMutableArray *merged=[NSMutableArray new];for(NSDictionary *item in self.items)if(!item[@"automaticFix"])[merged addObject:item];[merged addObjectsFromArray:risks];self.items=merged;self.tableView.backgroundView=nil;[self.tableView reloadData];Message(self,@"运行风险扫描",@"发现项仅为人工核对建议，可能误报；点击可定位源码。不会自动修改回调签名或业务逻辑。");});});}
- (void)repair{NSArray *plan=TMCCompatibilityPlan(self.root,self.items);NSArray *findings=TMCCompatibilityFindings(self.root,self.items);if(!plan.count&&!findings.count){Message(self,@"暂无已识别的适配",@"当前诊断未匹配已验证修复或建议。源码变化后请重新构建；完整日志仍可查看。");return;}StudioRepairPreview *preview=[StudioRepairPreview new];preview.root=self.root;preview.plan=plan;preview.findings=findings;preview.diagnostics=self.items;preview.logText=self.logText;__weak typeof(self) weak=self;preview.completion=^{if(weak.repairCompletion)weak.repairCompletion();weak.toolbarItems.firstObject.enabled=YES;Message(weak,@"适配已应用",@"修复前诊断已存档，请返回重新构建。构建完成后可在适配记录查看前后诊断。");};UINavigationController *nav=[[TMCNavigationController alloc] initWithRootViewController:preview];nav.modalPresentationStyle=UIModalPresentationPageSheet;nav.sheetPresentationController.detents=@[UISheetPresentationControllerDetent.mediumDetent,UISheetPresentationControllerDetent.largeDetent];nav.sheetPresentationController.selectedDetentIdentifier=UISheetPresentationControllerDetentIdentifierLarge;nav.sheetPresentationController.prefersGrabberVisible=YES;[self presentViewController:nav animated:YES completion:nil];}
- (void)undoRepair{UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"确认撤回上次修复？" message:@"将恢复上次修复涉及的文件。若文件已有后续修改，将停止撤回以保留你的修改。撤回后请重新构建。" preferredStyle:UIAlertControllerStyleAlert];[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];[alert addAction:[UIAlertAction actionWithTitle:@"撤回修复" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){[self undoRepairConfirmed];}]];[self presentViewController:alert animated:YES completion:nil];}
- (void)undoRepairConfirmed{TMCGitLease *lease __attribute__((objc_precise_lifetime))=[TMCGitLease tryWrite];if(!lease){Message(self,@"Git 正在处理",@"请稍后撤回修复。");return;}NSError *error=nil;if(!TMCUndoCompatibilityRepair(self.root,&error)){Message(self,@"撤回未完成",error.localizedDescription);return;}MarkSaved(self.root);if(self.repairCompletion)self.repairCompletion();self.toolbarItems.firstObject.enabled=NO;Message(self,@"已撤回上次修复",@"源码已恢复，请重新构建。");}
- (void)fullLog{StudioText *v=[StudioText new];v.title=@"完整构建日志";v.content=self.logText?:@"暂无日志";[self presentViewController:[[TMCNavigationController alloc] initWithRootViewController:v] animated:YES completion:nil];}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section{return self.items.count;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)index{NSDictionary *d=self.items[index.row];UITableViewCell *c=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.textLabel.text=d[@"message"];c.textLabel.font=[UIFont systemFontOfSize:12];c.textLabel.numberOfLines=3;c.detailTextLabel.text=[d[@"line"] integerValue]>0?[NSString stringWithFormat:@"%@ · %@:%@:%@",d[@"severity"],[(d[@"file"]?:d[@"path"]) lastPathComponent],d[@"line"],d[@"column"]]:[NSString stringWithFormat:@"%@ · 查看完整日志",d[@"path"]?:@"构建阶段"];c.detailTextLabel.font=[UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];c.imageView.image=[UIImage systemImageNamed:[d[@"severity"] containsString:@"error"]?@"xmark.octagon.fill":@"exclamationmark.triangle.fill"];c.imageView.tintColor=[d[@"severity"] containsString:@"error"]?UIColor.systemRedColor:UIColor.systemOrangeColor;c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)i{NSDictionary *d=self.items[i.row];[self.navigationController popViewControllerAnimated:YES];void (^jump)(void)=^{if(self.selection)self.selection(d);};id<UIViewControllerTransitionCoordinator> transition=self.navigationController.transitionCoordinator;if(transition)[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context){if(!context.isCancelled)jump();}];else dispatch_async(dispatch_get_main_queue(),jump);}
@end

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 702-792 (StudioGutter + StudioDiagnosticLayoutManager + StudioCodeTextView + TFAIWorkspaceActions category + OpenLinuxProjectTerminal).
// Extracted by L4 migration; not edited except this banner.
// Shared helpers used here are defined elsewhere in Studio.m or other
// lanes; see EDITOR.md for the dependency inventory.

@implementation StudioGutter
- (void)setNeedsDisplay{[super setNeedsDisplay];[self.textView setNeedsDisplay];}
- (void)setHidden:(BOOL)hidden{[super setHidden:hidden];[self.textView setNeedsDisplay];}
- (void)drawLineNumbers {
 UITextView *v=self.textView;if(!v)return;
 NSLayoutManager *lm=v.layoutManager;NSTextContainer *tc=v.textContainer;
 CGFloat left=CGRectGetMinX(v.bounds);
 [UIColor.systemBackgroundColor setFill];UIRectFill(CGRectMake(left,CGRectGetMinY(v.bounds),44,CGRectGetHeight(v.bounds)));
 CGRect visible=CGRectMake(0,MAX(0,v.contentOffset.y-v.textContainerInset.top),v.bounds.size.width,v.bounds.size.height);
 NSRange glyphs=[lm glyphRangeForBoundingRect:visible inTextContainer:tc];
 NSString *text=lm.textStorage.string;NSDictionary *attrs=@{NSFontAttributeName:[UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightRegular],NSForegroundColorAttributeName:UIColor.secondaryLabelColor};
 __block NSUInteger line=1;
 NSUInteger start=glyphs.length?[lm characterIndexForGlyphAtIndex:glyphs.location]:0;
 if(!text.length){[@"1" drawAtPoint:CGPointMake(left+20,v.textContainerInset.top) withAttributes:attrs];return;}
 line=[self.index lineAt:start];
 [lm enumerateLineFragmentsForGlyphRange:glyphs usingBlock:^(CGRect fragment,CGRect used,NSTextContainer *container,NSRange range,BOOL *stop){
  NSUInteger c=[lm characterIndexForGlyphAtIndex:range.location];
  line=[self.index lineAt:c];
  BOOL first=c==0||(c<=text.length&&[text characterAtIndex:c-1]=='\n');
  if(first){NSString *severity=self.issues[@(line)];if(severity){UIColor *ink=[severity containsString:@"error"]?UIColor.systemRedColor:UIColor.systemOrangeColor;[ink setFill];[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(left+4,fragment.origin.y+v.textContainerInset.top+5,5,5)] fill];}NSString *n=[NSString stringWithFormat:@"%lu",(unsigned long)line];CGFloat width=[n sizeWithAttributes:attrs].width;[n drawAtPoint:CGPointMake(left+34-width,fragment.origin.y+v.textContainerInset.top+2) withAttributes:attrs];}
 }];
 NSRange visibleCharacters=[lm characterRangeForGlyphRange:glyphs actualGlyphRange:NULL];
 if(NSMaxRange(visibleCharacters)>=text.length&&[text hasSuffix:@"\n"]){CGRect extra=lm.extraLineFragmentRect;NSUInteger total=self.index.starts.count;NSString *n=[NSString stringWithFormat:@"%lu",(unsigned long)total];[n drawAtPoint:CGPointMake(left+34-[n sizeWithAttributes:attrs].width,extra.origin.y+v.textContainerInset.top+2) withAttributes:attrs];}
 [UIColor.separatorColor setStroke];UIBezierPath *b=[UIBezierPath bezierPath];[b moveToPoint:CGPointMake(left+42,CGRectGetMinY(v.bounds))];[b addLineToPoint:CGPointMake(left+42,CGRectGetMaxY(v.bounds))];b.lineWidth=.5;[b stroke];
}
@end

// Display-only diagnostic highlight: no attributed text edits or glyph reflow.
@implementation StudioDiagnosticLayoutManager
- (void)setFlashRange:(NSRange)range{NSRange old=_flashRange;_flashRange=range;NSUInteger length=self.textStorage.length;if(old.length&&NSMaxRange(old)<=length)[self invalidateDisplayForCharacterRange:old];if(range.length&&NSMaxRange(range)<=length)[self invalidateDisplayForCharacterRange:range];}
- (void)drawBackgroundForGlyphRange:(NSRange)glyphs atPoint:(CGPoint)origin{
 if(self.flashRange.length&&NSMaxRange(self.flashRange)<=self.textStorage.length){NSRange marked=[self glyphRangeForCharacterRange:self.flashRange actualCharacterRange:NULL];NSRange visible=NSIntersectionRange(marked,glyphs);if(visible.length){[[UIColor.systemYellowColor colorWithAlphaComponent:.30] setFill];[self enumerateLineFragmentsForGlyphRange:visible usingBlock:^(CGRect fragment,CGRect used,NSTextContainer *container,NSRange line,BOOL *stop){CGRect r=CGRectOffset(fragment,origin.x,origin.y);UIRectFill(r);}];}}
 [super drawBackgroundForGlyphRange:glyphs atPoint:origin];
}
@end

// Explicit TextKit 1 layout matches the geometry used by line numbers and
// diagnostics. Avoid UITextView's lazy switch from TextKit 2 during drawing.
@implementation StudioCodeTextView
// UIKit reveals the end of a multiline paste. Anchor its insertion point instead,
// then finish layout before restoring so TextKit 1 cannot apply a stale estimate.
- (void)paste:(id)sender{
 NSString *plain=UIPasteboard.generalPasteboard.string;if(!plain){[super paste:sender];return;}
 NSUInteger revision=++self.pasteRevision;NSUInteger anchor=MIN(self.selectedRange.location,self.text.length);
 UITextPosition *position=[self positionFromPosition:self.beginningOfDocument offset:anchor];
 CGRect caret=[self caretRectForPosition:position];CGPoint offset=self.contentOffset;
 [self insertText:plain];
 NSRange selection=self.selectedRange;NSString *text=self.text;
 void (^restore)(void)=^{
  if(self.pasteRevision!=revision||self.dragging||self.decelerating||self.tracking||!NSEqualRanges(self.selectedRange,selection)||![self.text isEqual:text])return;
  [self.layoutManager ensureLayoutForBoundingRect:CGRectMake(0,0,self.bounds.size.width,MAX(0,offset.y)+self.bounds.size.height) inTextContainer:self.textContainer];[self layoutIfNeeded];
  UITextPosition *at=[self positionFromPosition:self.beginningOfDocument offset:MIN(anchor,self.text.length)];
  CGRect current=[self caretRectForPosition:at];CGFloat y=offset.y+current.origin.y-caret.origin.y;
  y=MAX(-self.adjustedContentInset.top,MIN(y,MAX(-self.adjustedContentInset.top,self.contentSize.height-self.bounds.size.height+self.adjustedContentInset.bottom)));
  [self setContentOffset:CGPointMake(offset.x,y) animated:NO];
 };
 restore();dispatch_async(dispatch_get_main_queue(),restore);
}
- (CGSize)intrinsicContentSize{return CGSizeMake(UIViewNoIntrinsicMetric,UIViewNoIntrinsicMetric);}
- (void)drawRect:(CGRect)rect{[super drawRect:rect];if(!self.lineNumbers.hidden)[self.lineNumbers drawLineNumbers];}
- (void)setContentOffset:(CGPoint)offset{[super setContentOffset:offset];[self setNeedsDisplay];}
- (void)layoutSubviews{CGRect previous=self.bounds;[super layoutSubviews];if(!CGRectEqualToRect(previous,self.bounds))[self setNeedsDisplay];}
@end

// [merge-v2 U1 / J2] Terminal entries now present the base
// ISHTerminalView via DylixTerminalPresenter (the Dylix WKWebView
// terminal page is retired). The presenter registers (session, root)
// with DylixFsRouter first, so these ObjC TFAISessions ids land in
// the project's guest directory (J6 bridge).
static void OpenLinuxProjectTerminal(UIViewController *host, NSString *root) {
 NSString *projectID = TFAIProjectID(root);
 if (!projectID) return;
 NSString *terminalID = [@"project-terminal-" stringByAppendingString:projectID];
 [host.navigationController pushViewController:[DylixTerminalPresenter terminalControllerWithSessionID:terminalID projectRoot:root initCommand:nil] animated:YES];
}

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 795-1241 (StudioEditor).
// Extracted by L4 migration; not edited except this banner.
// Shared helpers used here are defined elsewhere in Studio.m or other
// lanes; see EDITOR.md for the dependency inventory.

@implementation StudioEditor
- (void)viewDidLoad { [super viewDidLoad];ApplyTheme(self);self.title=ProjectName(self.root);self.view.backgroundColor=UIColor.systemBackgroundColor;self.engine=[DylixCompilerController new];[self.engine loadViewIfNeeded];self.engine.importedProject=self.root;self.engine.lastBuild=nil;NSString *previousBuild=[NSUserDefaults.standardUserDefaults stringForKey:[@"StudioBuild-" stringByAppendingString:self.root.lastPathComponent]];if(previousBuild)self.engine.lastBuild=[Docs() stringByAppendingPathComponent:previousBuild];self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"house"] style:UIBarButtonItemStylePlain target:self action:@selector(home)];
 UIBarButtonItem *filesButton=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"folder"] style:UIBarButtonItemStylePlain target:self action:@selector(files)];
 filesButton.accessibilityLabel=@"项目文件";
 self.navigationItem.rightBarButtonItems=@[[self makeBuildButton],[self makeTerminalButton],filesButton,[self makeProjectActionsButton]];
 UIStackView *s=Stack(self.view);self.layout=s;s.spacing=0;if(@available(iOS 17.0,*))self.view.keyboardLayoutGuide.usesBottomSafeArea=YES;self.safeBottomConstraint=[s.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor];self.keyboardBottomConstraint=[s.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor];self.safeBottomConstraint.active=YES;[NSLayoutConstraint activateConstraints:@[[s.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:0],[s.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:0],[s.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:0]]];
 self.documentPositions=[NSMutableDictionary new];self.draftQueue=dispatch_queue_create("studio.draft",DISPATCH_QUEUE_SERIAL);self.opened=[NSMutableArray new];self.tabScroll=[UIScrollView new];self.tabScroll.showsHorizontalScrollIndicator=NO;self.tabRow=[[UIStackView alloc] initWithFrame:CGRectZero];self.tabRow.axis=UILayoutConstraintAxisHorizontal;self.tabRow.spacing=0;self.tabRow.translatesAutoresizingMaskIntoConstraints=NO;[self.tabScroll addSubview:self.tabRow];[NSLayoutConstraint activateConstraints:@[[self.tabRow.leadingAnchor constraintEqualToAnchor:self.tabScroll.contentLayoutGuide.leadingAnchor],[self.tabRow.trailingAnchor constraintEqualToAnchor:self.tabScroll.contentLayoutGuide.trailingAnchor],[self.tabRow.topAnchor constraintEqualToAnchor:self.tabScroll.contentLayoutGuide.topAnchor],[self.tabRow.bottomAnchor constraintEqualToAnchor:self.tabScroll.contentLayoutGuide.bottomAnchor],[self.tabRow.heightAnchor constraintEqualToAnchor:self.tabScroll.frameLayoutGuide.heightAnchor],[self.tabScroll.heightAnchor constraintEqualToConstant:44]]];UIView *tabBar=[UIView new];[tabBar.heightAnchor constraintEqualToConstant:44].active=YES;[s addArrangedSubview:tabBar];self.tabScroll.translatesAutoresizingMaskIntoConstraints=NO;[tabBar addSubview:self.tabScroll];self.closeAllButton=[UIButton buttonWithType:UIButtonTypeSystem];[self.closeAllButton setImage:[UIImage systemImageNamed:@"xmark.square"] forState:UIControlStateNormal];self.closeAllButton.accessibilityLabel=@"关闭全部文件标签";self.closeAllButton.tintColor=UIColor.secondaryLabelColor;self.closeAllButton.translatesAutoresizingMaskIntoConstraints=NO;[self.closeAllButton addTarget:self action:@selector(closeAllFiles) forControlEvents:UIControlEventTouchUpInside];[tabBar addSubview:self.closeAllButton];[NSLayoutConstraint activateConstraints:@[[self.tabScroll.leadingAnchor constraintEqualToAnchor:tabBar.leadingAnchor],[self.tabScroll.topAnchor constraintEqualToAnchor:tabBar.topAnchor],[self.tabScroll.bottomAnchor constraintEqualToAnchor:tabBar.bottomAnchor],[self.tabScroll.trailingAnchor constraintEqualToAnchor:self.closeAllButton.leadingAnchor],[self.closeAllButton.trailingAnchor constraintEqualToAnchor:tabBar.trailingAnchor],[self.closeAllButton.topAnchor constraintEqualToAnchor:tabBar.topAnchor],[self.closeAllButton.bottomAnchor constraintEqualToAnchor:tabBar.bottomAnchor],[self.closeAllButton.widthAnchor constraintEqualToConstant:44]]];
 self.tabScroll.backgroundColor=UIColor.secondarySystemBackgroundColor;
 UIView *meta=[UIView new];self.metadataPanel=meta;[meta.heightAnchor constraintEqualToConstant:32].active=YES;[s addArrangedSubview:meta];
 self.language=Label(@"OBJECTIVE-C",9,YES);self.language.font=[UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightMedium];self.language.textColor=UIColor.secondaryLabelColor;
 self.saved=Label(@"已保存于本机",10,NO);self.saved.numberOfLines=1;self.saved.textColor=UIColor.secondaryLabelColor;
 for(UIView *v in @[self.language,self.saved]){v.translatesAutoresizingMaskIntoConstraints=NO;[meta addSubview:v];}
 [NSLayoutConstraint activateConstraints:@[[self.language.leadingAnchor constraintEqualToAnchor:meta.leadingAnchor constant:16],[self.language.centerYAnchor constraintEqualToAnchor:meta.centerYAnchor],[self.saved.trailingAnchor constraintEqualToAnchor:meta.trailingAnchor constant:-16],[self.saved.centerYAnchor constraintEqualToAnchor:meta.centerYAnchor],[self.saved.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.language.trailingAnchor constant:12]]];
 UIView *code=[UIView new];[s addArrangedSubview:code];[code setContentHuggingPriority:(UILayoutPriority)1 forAxis:UILayoutConstraintAxisVertical];[code setContentCompressionResistancePriority:(UILayoutPriority)1 forAxis:UILayoutConstraintAxisVertical];NSLayoutConstraint *codeMinimum=[code.heightAnchor constraintGreaterThanOrEqualToConstant:44];codeMinimum.priority=750;codeMinimum.active=YES;
 NSTextStorage *storage=[NSTextStorage new];NSLayoutManager *manager=[StudioDiagnosticLayoutManager new];manager.allowsNonContiguousLayout=YES;[storage addLayoutManager:manager];
 NSTextContainer *container=[[NSTextContainer alloc] initWithSize:CGSizeMake(0,CGFLOAT_MAX)];container.widthTracksTextView=YES;container.heightTracksTextView=NO;[manager addTextContainer:container];
 self.editor=[[StudioCodeTextView alloc] initWithFrame:CGRectZero textContainer:container];self.editor.scrollEnabled=YES;self.editor.alwaysBounceVertical=YES;self.editor.clipsToBounds=YES;self.editor.font=[UIFont monospacedSystemFontOfSize:[NSUserDefaults.standardUserDefaults integerForKey:@"StudioFont"]?:14 weight:UIFontWeightRegular];self.editor.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;self.editor.backgroundColor=UIColor.clearColor;self.editor.textContainerInset=UIEdgeInsetsMake(12,48,20,12);self.editor.autocorrectionType=UITextAutocorrectionTypeNo;self.editor.autocapitalizationType=UITextAutocapitalizationTypeNone;self.editor.textColor=UIColor.labelColor;self.editor.smartQuotesType=UITextSmartQuotesTypeNo;self.editor.smartDashesType=UITextSmartDashesTypeNo;self.editor.smartInsertDeleteType=UITextSmartInsertDeleteTypeNo;self.editor.delegate=self;self.editor.accessibilityLabel=@"源码编辑器";self.editor.keyboardDismissMode=UIScrollViewKeyboardDismissModeInteractive;self.editor.translatesAutoresizingMaskIntoConstraints=NO;[code addSubview:self.editor];
 [NSLayoutConstraint activateConstraints:@[[self.editor.leadingAnchor constraintEqualToAnchor:code.leadingAnchor],[self.editor.trailingAnchor constraintEqualToAnchor:code.trailingAnchor],[self.editor.topAnchor constraintEqualToAnchor:code.topAnchor],[self.editor.bottomAnchor constraintEqualToAnchor:code.bottomAnchor]]];
 self.diagnosticHint=Label(@"",11,NO);self.diagnosticHint.numberOfLines=2;self.diagnosticHint.backgroundColor=UIColor.secondarySystemBackgroundColor;self.diagnosticHint.textColor=UIColor.systemRedColor;self.diagnosticHint.translatesAutoresizingMaskIntoConstraints=NO;self.diagnosticHint.hidden=YES;[code addSubview:self.diagnosticHint];[NSLayoutConstraint activateConstraints:@[[self.diagnosticHint.leadingAnchor constraintEqualToAnchor:code.leadingAnchor constant:48],[self.diagnosticHint.trailingAnchor constraintEqualToAnchor:code.trailingAnchor constant:-12],[self.diagnosticHint.bottomAnchor constraintEqualToAnchor:code.bottomAnchor constant:-8]]];
 self.gutter=[StudioGutter new];self.gutter.index=[TMCLineIndex new];self.gutter.textView=self.editor;((StudioCodeTextView *)self.editor).lineNumbers=self.gutter;
 UIView *accessory=[UIView new];accessory.translatesAutoresizingMaskIntoConstraints=NO;[accessory.heightAnchor constraintEqualToConstant:48].active=YES;
 self.symbolScroll=[UIScrollView new];self.symbolScroll.showsHorizontalScrollIndicator=NO;self.symbolScroll.translatesAutoresizingMaskIntoConstraints=NO;[accessory addSubview:self.symbolScroll];
 UIStackView *symbols=[UIStackView new];symbols.axis=UILayoutConstraintAxisHorizontal;symbols.translatesAutoresizingMaskIntoConstraints=NO;[self.symbolScroll addSubview:symbols];
 __weak typeof(self) symbolEditor=self;for(NSString *symbol in @[@"⇥",@"{",@"}",@"(",@")",@";",@"\"",@"#"]){UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];[button setTitle:symbol forState:UIControlStateNormal];button.accessibilityLabel=[@"插入 " stringByAppendingString:symbol];[button.widthAnchor constraintEqualToConstant:44].active=YES;[button addAction:[UIAction actionWithHandler:^(UIAction *a){[symbolEditor.editor insertText:[symbol isEqual:@"⇥"]?@"    ":symbol];}] forControlEvents:UIControlEventTouchUpInside];[symbols addArrangedSubview:button];}
 // Plain buttons intentionally avoid UIToolbar's automatic iOS 26 glass groups.
 UIStackView *tools=[UIStackView new];tools.axis=UILayoutConstraintAxisHorizontal;tools.distribution=UIStackViewDistributionFillEqually;tools.translatesAutoresizingMaskIntoConstraints=NO;[accessory addSubview:tools];
 NSArray *toolSymbols=@[@"terminal",@"text.badge.plus",@"magnifyingglass",@"keyboard.chevron.compact.up"];
 NSArray *toolLabels=@[@"显示构建日志",@"代码片段与编辑操作",@"查找与替换",@"展开键盘"];
 NSArray *toolActions=@[NSStringFromSelector(@selector(toggleLog)),NSStringFromSelector(@selector(suggestions)),NSStringFromSelector(@selector(search)),NSStringFromSelector(@selector(toggleKeyboard))];
 for(NSUInteger i=0;i<toolSymbols.count;i++){
  UIButton *button=[UIButton buttonWithType:UIButtonTypeCustom];
  [button setImage:[UIImage systemImageNamed:toolSymbols[i]]?:[UIImage systemImageNamed:@"keyboard"] forState:UIControlStateNormal];
  button.tintColor=UIColor.secondaryLabelColor;button.accessibilityLabel=toolLabels[i];
  [button addTarget:self action:NSSelectorFromString(toolActions[i]) forControlEvents:UIControlEventTouchUpInside];
  [tools addArrangedSubview:button];
  if(i==0)self.logToggleItem=button;if(i==3)self.dismissKeyboardItem=button;
 }
 [NSLayoutConstraint activateConstraints:@[[self.symbolScroll.leadingAnchor constraintEqualToAnchor:accessory.leadingAnchor constant:4],[self.symbolScroll.topAnchor constraintEqualToAnchor:accessory.topAnchor],[self.symbolScroll.bottomAnchor constraintEqualToAnchor:accessory.bottomAnchor],[self.symbolScroll.trailingAnchor constraintEqualToAnchor:tools.leadingAnchor],[tools.trailingAnchor constraintEqualToAnchor:accessory.trailingAnchor],[tools.topAnchor constraintEqualToAnchor:accessory.topAnchor],[tools.bottomAnchor constraintEqualToAnchor:accessory.bottomAnchor],[tools.widthAnchor constraintEqualToConstant:176],[symbols.leadingAnchor constraintEqualToAnchor:self.symbolScroll.contentLayoutGuide.leadingAnchor],[symbols.trailingAnchor constraintEqualToAnchor:self.symbolScroll.contentLayoutGuide.trailingAnchor],[symbols.topAnchor constraintEqualToAnchor:self.symbolScroll.contentLayoutGuide.topAnchor],[symbols.bottomAnchor constraintEqualToAnchor:self.symbolScroll.contentLayoutGuide.bottomAnchor],[symbols.heightAnchor constraintEqualToAnchor:self.symbolScroll.frameLayoutGuide.heightAnchor]]];
 UIView *console=[UIView new];self.consolePanel=console;console.backgroundColor=UIColor.secondarySystemBackgroundColor;[s addArrangedSubview:console];NSLayoutConstraint *consoleHeight=[console.heightAnchor constraintEqualToConstant:66];consoleHeight.priority=999;consoleHeight.active=YES;
 self.logIcon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"terminal"]];self.logIcon.tintColor=Gold();self.logTitle=Label(@"构建日志",13,YES);self.logTitle.numberOfLines=1;self.logDetail=Label(@"准备就绪，编译反馈会出现在这里。",10,NO);self.logDetail.font=[UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];self.logDetail.textColor=UIColor.secondaryLabelColor;self.logDetail.numberOfLines=1;self.logDetail.userInteractionEnabled=YES;UILongPressGestureRecognizer *copyError=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(copyBuildError:)];[self.logDetail addGestureRecognizer:copyError];
 UIImageView *expand=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.up"]];expand.tintColor=UIColor.secondaryLabelColor;
 for(UIView *v in @[self.logIcon,self.logTitle,self.logDetail,expand]){v.translatesAutoresizingMaskIntoConstraints=NO;[console addSubview:v];}
 [NSLayoutConstraint activateConstraints:@[[self.logIcon.leadingAnchor constraintEqualToAnchor:console.leadingAnchor constant:16],[self.logIcon.topAnchor constraintEqualToAnchor:console.topAnchor constant:12],[self.logIcon.widthAnchor constraintEqualToConstant:15],[self.logIcon.heightAnchor constraintEqualToConstant:15],[self.logTitle.leadingAnchor constraintEqualToAnchor:self.logIcon.trailingAnchor constant:8],[self.logTitle.centerYAnchor constraintEqualToAnchor:self.logIcon.centerYAnchor],[self.logTitle.trailingAnchor constraintLessThanOrEqualToAnchor:expand.leadingAnchor constant:-8],[expand.trailingAnchor constraintEqualToAnchor:console.trailingAnchor constant:-18],[expand.centerYAnchor constraintEqualToAnchor:self.logIcon.centerYAnchor],[self.logDetail.leadingAnchor constraintEqualToAnchor:console.leadingAnchor constant:16],[self.logDetail.trailingAnchor constraintEqualToAnchor:console.trailingAnchor constant:-16],[self.logDetail.topAnchor constraintEqualToAnchor:self.logTitle.bottomAnchor constant:7]]];
 self.logButton=[UIButton buttonWithType:UIButtonTypeCustom];self.logButton.accessibilityLabel=@"展开构建日志";self.logButton.translatesAutoresizingMaskIntoConstraints=NO;[console addSubview:self.logButton];[NSLayoutConstraint activateConstraints:@[[self.logButton.leadingAnchor constraintEqualToAnchor:console.leadingAnchor],[self.logButton.trailingAnchor constraintEqualToAnchor:console.trailingAnchor],[self.logButton.topAnchor constraintEqualToAnchor:console.topAnchor],[self.logButton.bottomAnchor constraintEqualToAnchor:console.bottomAnchor]]];[self.logButton addTarget:self action:@selector(buildFeedback) forControlEvents:UIControlEventTouchUpInside];[self.logButton addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(copyBuildError:)]];
 [s addArrangedSubview:accessory];
 UIView *status=[UIView new];self.statusPanel=status;NSLayoutConstraint *statusHeight=[status.heightAnchor constraintEqualToConstant:26];statusHeight.priority=999;statusHeight.active=YES;[s addArrangedSubview:status];UILabel *arch=Label(@"",11,NO);self.sdkLabel=arch;arch.accessibilityIdentifier=@"studio.editor.sdk-status";arch.textColor=UIColor.secondaryLabelColor;self.position=Label(@"行1·列1",11,NO);self.position.textColor=UIColor.secondaryLabelColor;for(UIView *v in @[arch,self.position]){v.translatesAutoresizingMaskIntoConstraints=NO;[status addSubview:v];}[NSLayoutConstraint activateConstraints:@[[arch.leadingAnchor constraintEqualToAnchor:status.leadingAnchor constant:16],[arch.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],[self.position.trailingAnchor constraintEqualToAnchor:status.trailingAnchor constant:-16],[self.position.centerYAnchor constraintEqualToAnchor:status.centerYAnchor]]];
 NSString *first=nil;NSArray *sources=Config(self.root)[@"sources"];if([sources isKindOfClass:NSArray.class])for(id f in sources)if([f isKindOfClass:NSString.class]&&Child(self.root,f)){first=f;break;}if(!first)for(NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:self.root error:nil])if([@[@"x",@"m",@"xm",@"mm",@"c",@"cpp"] containsObject:f.pathExtension]){first=f;break;}NSDictionary *draft=TMCReadDraft(self.root);self.pendingDraft=draft;if([draft isKindOfClass:NSDictionary.class]&&[draft[@"file"] isKindOfClass:NSString.class]&&Child(self.root,draft[@"file"]))first=draft[@"file"];NSData *workspaceData=[NSData dataWithContentsOfFile:[self.root stringByAppendingPathComponent:@".studio-workspace.json"]];id workspace=workspaceData?[NSJSONSerialization JSONObjectWithData:workspaceData options:0 error:nil]:nil;
 if([workspace isKindOfClass:NSDictionary.class]&&[workspace[@"opened"] isKindOfClass:NSArray.class]){if([workspace[@"positions"] isKindOfClass:NSDictionary.class])for(NSString *key in workspace[@"positions"]){id v=workspace[@"positions"][key];if([v isKindOfClass:NSDictionary.class]&&[v[@"location"] isKindOfClass:NSNumber.class]&&[v[@"length"] isKindOfClass:NSNumber.class]&&[v[@"y"] isKindOfClass:NSNumber.class])self.documentPositions[key]=v;}for(id name in workspace[@"opened"]){NSString *path=[name isKindOfClass:NSString.class]?Child(self.root,name):nil;NSDictionary *attributes=path?[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil]:nil;if([attributes[NSFileType] isEqual:NSFileTypeRegular]&&[attributes[NSFileSize] unsignedLongLongValue]<=2*1024*1024&&![self.opened containsObject:name])[self.opened addObject:name];}id selected=workspace[@"selected"];first=[selected isKindOfClass:NSString.class]&&[self.opened containsObject:selected]?selected:self.opened.firstObject;}
 if([draft isKindOfClass:NSDictionary.class]&&[draft[@"file"] isKindOfClass:NSString.class]&&Child(self.root,draft[@"file"]))first=draft[@"file"];
 if(first)[self openFile:first];else[self showEmptyEditor];
 [self updateLogVisibility];
 [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillHideNotification object:nil];
 [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(background) name:UIApplicationWillResignActiveNotification object:nil];[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(recheckDisk) name:UIApplicationDidBecomeActiveNotification object:nil];if(self.engine.lastBuild)dispatch_async(dispatch_get_main_queue(),^{[self refreshBuild];}); }
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];self.editorVisible=YES;NSDictionary *sdkInfo=TMCSDKBuildSettings(Config(self.root),NSUserDefaults.standardUserDefaults,nil);self.sdkLabel.text=[NSString stringWithFormat:@"%@ · SDK %@ · iOS %@+",Config(self.root)[@"cpuArchitecture"]?:@"arm64",sdkInfo[@"sdkVersion"]?:@"?",sdkInfo[@"deploymentTarget"]?:@"?"];self.navigationController.toolbarHidden=YES;ApplyTheme(self);UIFont *font=[UIFont monospacedSystemFontOfSize:[NSUserDefaults.standardUserDefaults integerForKey:@"StudioFont"]?:14 weight:UIFontWeightRegular];if(![self.editor.font isEqual:font]){self.editor.font=font;[self highlight];}}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];self.editorVisible=NO;self.syntaxRevision++;[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(highlight) object:nil];}
- (void)viewDidAppear:(BOOL)animated{[super viewDidAppear:animated];self.editorVisible=YES;[self recheckDisk];self.title=ProjectName(self.root);if(self.syntaxDeferred){self.syntaxDeferred=NO;[self highlight];}}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];BOOL compact=self.keyboardVisible&&self.view.bounds.size.width>self.view.bounds.size.height;if(self.metadataPanel.hidden!=compact)self.metadataPanel.hidden=compact;}
- (void)keyboardChanged:(NSNotification *)note {
 if(!self.isViewLoaded||!self.view.window||(!self.keyboardVisible&&!self.editor.isFirstResponder))return;
 CGRect screenFrame=[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
 CGRect frame=[self.view convertRect:screenFrame fromView:nil];
 BOOL visible=![note.name isEqual:UIKeyboardWillHideNotification]&&CGRectGetMaxY(frame)>=CGRectGetHeight(self.view.bounds)-1&&CGRectGetMinY(frame)<CGRectGetHeight(self.view.bounds)-40;
 [self updateKeyboardButton:visible];
 // keyboardLayoutGuide already follows the system keyboard. Do not animate
 // the entire stack a second time or let hidden rows interpolate the viewport.
 [UIView performWithoutAnimation:^{self.keyboardVisible=visible;self.safeBottomConstraint.active=!visible;self.keyboardBottomConstraint.active=visible;[self updateLogVisibility];self.statusPanel.hidden=visible;[self.view layoutIfNeeded];[self.editor setNeedsDisplay];}];
}
- (void)background{[self flushDraft];[self save];[self persistWorkspace];}
- (void)recheckDisk{if(!self.filename||self.dirty||self.busy)return;NSData *current=[NSData dataWithContentsOfFile:Child(self.root,self.filename)];if(!current){[self showEmptyEditor];return;}if(current&&![current isEqual:self.loadedData]){NSString *file=self.filename;[self openFile:file];self.saved.text=@"已载入磁盘最新版本";}}

- (void)dealloc{[NSObject cancelPreviousPerformRequestsWithTarget:self];[self.timer invalidate];[[NSNotificationCenter defaultCenter] removeObserver:self];}
- (void)updateKeyboardButton:(BOOL)visible{
 [self.dismissKeyboardItem setImage:[UIImage systemImageNamed:visible?@"keyboard.chevron.compact.down":@"keyboard.chevron.compact.up"]?:[UIImage systemImageNamed:@"keyboard"] forState:UIControlStateNormal];
 self.dismissKeyboardItem.accessibilityLabel=visible?@"收起键盘":@"展开键盘";
 self.dismissKeyboardItem.accessibilityValue=visible?@"已展开":@"已收起";
}
- (void)toggleKeyboard{
 if(self.editor.isFirstResponder){[self endEditing];}
 else if(self.filename){[self.editor becomeFirstResponder];}
 [self updateKeyboardButton:self.editor.isFirstResponder];
}
- (void)endEditing{[self.editor resignFirstResponder];[self save];}
- (BOOL)prepareToLeaveEditor {
 if(!self.isViewLoaded)return YES;
 [self.editor resignFirstResponder];
 if(![self save])return NO;
 [self persistWorkspace];
 return YES;
}
- (void)symbol:(UIBarButtonItem *)b{if(!self.filename)return;[self.editor insertText:[b.title isEqual:@"⇥"]?@"    ":b.title];}
- (void)flushDraft{
 if(!self.dirty||!self.filename)return;
 NSDictionary *draft=@{@"file":self.filename,@"text":self.editor.text?:@"",@"base":self.loadedData?[self.loadedData base64EncodedStringWithOptions:0]:@""};
 NSString *path=[self.root stringByAppendingPathComponent:@".studio-draft.json"];
 dispatch_async(self.draftQueue,^{NSError *error=nil;if(!JSONWrite(draft,path,&error))dispatch_async(dispatch_get_main_queue(),^{if(self.dirty){self.saved.text=@"草稿保存失败，请立即导出源码";self.saved.textColor=UIColor.systemRedColor;}});});
}
- (void)resolveSaveConflict{
 if(self.conflictPending||self.presentedViewController)return;self.conflictPending=YES;
 UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"文件出现外部修改" message:@"当前编辑内容和磁盘版本均已保留。重新载入前会另存当前内容，避免丢失修改。" preferredStyle:UIAlertControllerStyleAlert];
 [sheet addAction:[UIAlertAction actionWithTitle:@"保留我的修改" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){self.conflictPending=NO;NSString *path=Child(self.root,self.filename);NSData *disk=[NSData dataWithContentsOfFile:path];NSString *backup=[self.root stringByAppendingPathComponent:[NSString stringWithFormat:@".studio-conflict-%@.bak",NSUUID.UUID.UUIDString]];NSError *error=nil;if(!disk||![disk writeToFile:backup options:NSDataWritingAtomic error:&error]){Message(self,@"备份失败",error.localizedDescription?:@"磁盘版本已变化，请重新载入");return;}self.loadedData=disk;[self save];}]];
 [sheet addAction:[UIAlertAction actionWithTitle:@"另存当前内容并重新载入" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){self.conflictPending=NO;NSString *copy=[NSString stringWithFormat:@"%@-conflict-%@.%@",self.filename.lastPathComponent.stringByDeletingPathExtension,NSUUID.UUID.UUIDString,self.filename.pathExtension];NSError *error=nil;if(![self.editor.text writeToFile:Child(self.root,copy) atomically:YES encoding:NSUTF8StringEncoding error:&error]){Message(self,@"另存失败",error.localizedDescription);return;}self.dirty=NO;NSString *file=self.filename;self.filename=nil;[self openFile:file];self.saved.text=[@"当前编辑已另存：" stringByAppendingString:copy];}]];
 [sheet addAction:[UIAlertAction actionWithTitle:@"继续检查" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){self.conflictPending=NO;}]];[self presentViewController:sheet animated:YES completion:nil];
}
- (BOOL)save {
 if(!self.dirty)return YES;
 [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(flushDraft) object:nil];[self flushDraft];
 TMCGitLease *lease __attribute__((objc_precise_lifetime))=[TMCGitLease tryWrite];if(!lease){self.saved.text=@"Git 正在处理，稍后重试保存";[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(save) object:nil];[self performSelector:@selector(save) withObject:nil afterDelay:.8];return NO;}
 NSError *error=nil;NSString *path=Child(self.root,self.filename);
 if(!TMCWriteDocument(path,self.loadedData,self.editor.text,&error)){self.saved.text=error.code==409?@"外部修改冲突 · 当前编辑已保留":@"保存失败，请导出源码或重试";self.saved.textColor=UIColor.systemRedColor;if(error.code==409)[self resolveSaveConflict];return NO;}
 self.loadedData=[self.editor.text dataUsingEncoding:NSUTF8StringEncoding];self.dirty=NO;
 if([self.filename isEqual:@"control"])self.title=ProjectName(self.root);MarkSaved(self.root);self.saved.text=@"已保存于本机";self.saved.textColor=UIColor.secondaryLabelColor;
 NSString *draft=[self.root stringByAppendingPathComponent:@".studio-draft.json"];dispatch_async(self.draftQueue,^{[NSFileManager.defaultManager removeItemAtPath:draft error:nil];});return YES;
}
- (void)textViewDidChange:(UITextView *)textView {
 if(self.highlighting)return;self.pendingDiagnostic=nil;[self clearDiagnosticFlash];[self.gutter.index update:textView.text];[self textViewDidChangeSelection:textView];self.jumpRevision++;self.jumpRange=NSMakeRange(0,0);self.diagnosticHint.hidden=YES;self.syntaxRevision++;
 [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(highlight) object:nil];[self performSelector:@selector(highlight) withObject:nil afterDelay:.15];self.dirty=YES;self.saved.text=@"正在保存…";
 [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(flushDraft) object:nil];[self performSelector:@selector(flushDraft) withObject:nil afterDelay:.3];
 [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(save) object:nil];[self performSelector:@selector(save) withObject:nil afterDelay:.8];
}
- (void)openFile:(NSString *)f{
 if(![self save])return;
 if(self.filename)self.documentPositions[self.filename]=@{@"location":@(self.editor.selectedRange.location),@"length":@(self.editor.selectedRange.length),@"y":@(self.editor.contentOffset.y)};
 NSString *path=Child(self.root,f);NSDictionary *at=path?[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil]:nil;
 if([at[NSFileSize] unsignedLongLongValue]>2*1024*1024){Message(self,@"文件较大",@"当前编辑器最多打开 2 MB 文本；源码仍完整保留。");return;}
 NSError *error=nil;NSData *bytes=path?[NSData dataWithContentsOfFile:path options:0 error:&error]:nil;NSString *text=bytes?[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding]:nil;
 if(!text){Message(self,@"读取文件出错",error.localizedDescription?:@"请选择 UTF-8 文本文件");return;}
 [self clearDiagnosticFlash];self.pendingDiagnostic=nil;self.syntaxRevision++;self.filename=f;self.loadedData=bytes;self.gutter.hidden=NO;self.editor.editable=YES;self.jumpRevision++;self.jumpRange=NSMakeRange(0,0);self.diagnosticHint.hidden=YES;
 [self.editor.undoManager removeAllActions];self.editor.text=text;[self.editor.undoManager removeAllActions];
 if(![self.opened containsObject:f])[self.opened addObject:f];[self updateTabs];self.saved.text=@"已保存于本机";self.navigationItem.prompt=nil;self.searchOffset=0;
 NSDictionary *draft=self.pendingDraft;
 if([draft[@"file"] isEqual:f]){self.pendingDraft=nil;self.editor.text=draft[@"text"];self.loadedData=[[NSData alloc] initWithBase64EncodedString:draft[@"base"]?:@"" options:0];self.dirty=YES;self.saved.text=@"已恢复草稿 · 等待保存";[self.editor.undoManager removeAllActions];}
 [self.gutter.index update:self.editor.text];NSDictionary *position=self.documentPositions[f];NSUInteger location=MIN([position[@"location"] unsignedIntegerValue],self.editor.text.length),length=MIN([position[@"length"] unsignedIntegerValue],self.editor.text.length-location);self.editor.selectedRange=NSMakeRange(location,length);
 NSUInteger revision=self.syntaxRevision;dispatch_async(dispatch_get_main_queue(),^{if(revision!=self.syntaxRevision)return;[self loadFileDiagnostics];[self highlight];[self.editor.layoutManager ensureLayoutForTextContainer:self.editor.textContainer];[self.editor setContentOffset:CGPointMake(0,MAX(-self.editor.adjustedContentInset.top,MIN([position[@"y"] doubleValue],self.editor.contentSize.height-self.editor.bounds.size.height))) animated:NO];[self persistWorkspace];});
}
- (void)persistWorkspace{if(self.filename)self.documentPositions[self.filename]=@{@"location":@(self.editor.selectedRange.location),@"length":@(self.editor.selectedRange.length),@"y":@(self.editor.contentOffset.y)};JSONWrite(@{@"opened":self.opened?:@[],@"selected":self.filename?:@"",@"positions":self.documentPositions?:@{}},[self.root stringByAppendingPathComponent:@".studio-workspace.json"],nil);}
- (void)showEmptyEditor{self.filename=nil;self.dirty=NO;self.gutter.hidden=YES;[self.editor.undoManager removeAllActions];self.editor.text=@"";[self.editor.undoManager removeAllActions];self.editor.editable=NO;self.syntaxRevision++;self.fileDiagnostics=@[];self.gutter.issues=@{};[self.gutter setNeedsDisplay];self.diagnosticHint.hidden=YES;self.language.text=@"没有打开的文件";self.saved.text=@"点击文件夹选择文件";self.position.text=@"行0·列0";[self updateTabs];}
- (void)closeFile:(NSString *)name{if(![self save])return;NSUInteger index=[self.opened indexOfObject:name];if(index==NSNotFound)return;BOOL current=[self.filename isEqual:name];[self.opened removeObject:name];if(current){NSString *next=self.opened.count?self.opened[MIN(index,self.opened.count-1)]:nil;if(next)[self openFile:next];else[self showEmptyEditor];}else[self updateTabs];[self persistWorkspace];}
- (void)closeAllFiles{if(![self save])return;[self.editor resignFirstResponder];[self.opened removeAllObjects];[self showEmptyEditor];NSString *control=Child(self.root,@"control");NSDictionary *attributes=control?[NSFileManager.defaultManager attributesOfItemAtPath:control error:nil]:nil;if([attributes[NSFileType] isEqual:NSFileTypeRegular])[self openFile:@"control"];else if([NSFileManager.defaultManager fileExistsAtPath:[self.root stringByAppendingPathComponent:@"MobileCompiler.json"]]){[self openFile:@"MobileCompiler.json"];self.saved.text=@"本项目没有 control，已打开项目配置";}[self persistWorkspace];}
- (void)updateTabs {
 __weak typeof(self) weakSelf=self;UIView *selected=nil;
 for(UIView *v in self.tabRow.arrangedSubviews){[self.tabRow removeArrangedSubview:v];[v removeFromSuperview];}
 self.closeAllButton.enabled=self.opened.count>0;UIFont *font=[UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
 for(NSString *name in self.opened){BOOL active=[name isEqual:self.filename];UIView *tab=[UIView new];tab.backgroundColor=active?UIColor.systemBackgroundColor:UIColor.clearColor;
 UIButton *file=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *config=UIButtonConfiguration.plainButtonConfiguration;config.attributedTitle=[[NSAttributedString alloc] initWithString:name.lastPathComponent attributes:@{NSFontAttributeName:font}];config.titleLineBreakMode=NSLineBreakByTruncatingTail;config.baseForegroundColor=active?Gold():UIColor.secondaryLabelColor;config.contentInsets=NSDirectionalEdgeInsetsMake(8,8,8,0);file.configuration=config;file.titleLabel.numberOfLines=1;file.accessibilityLabel=[@"打开文件 " stringByAppendingString:name];file.accessibilityValue=active?@"当前文件":@"";
 [file addAction:[UIAction actionWithHandler:^(UIAction *action){[weakSelf openFile:name];}] forControlEvents:UIControlEventTouchUpInside];
 UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem];[close setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];close.tintColor=UIColor.secondaryLabelColor;close.accessibilityLabel=[@"关闭文件标签 " stringByAppendingString:name];[close addAction:[UIAction actionWithHandler:^(UIAction *action){[weakSelf closeFile:name];}] forControlEvents:UIControlEventTouchUpInside];
 for(UIView *view in @[file,close]){view.translatesAutoresizingMaskIntoConstraints=NO;[tab addSubview:view];}
 CGFloat natural=ceil([name.lastPathComponent sizeWithAttributes:@{NSFontAttributeName:font}].width)+10;CGFloat width=active?MAX(64,natural):MIN(92,MAX(64,natural));
 [NSLayoutConstraint activateConstraints:@[[file.leadingAnchor constraintEqualToAnchor:tab.leadingAnchor],[file.topAnchor constraintEqualToAnchor:tab.topAnchor],[file.bottomAnchor constraintEqualToAnchor:tab.bottomAnchor],[file.widthAnchor constraintEqualToConstant:width],[close.leadingAnchor constraintEqualToAnchor:file.trailingAnchor],[close.trailingAnchor constraintEqualToAnchor:tab.trailingAnchor],[close.topAnchor constraintEqualToAnchor:tab.topAnchor],[close.bottomAnchor constraintEqualToAnchor:tab.bottomAnchor],[close.widthAnchor constraintEqualToConstant:44]]];
 if(active){selected=tab;UIView *line=[UIView new];line.backgroundColor=Gold();line.translatesAutoresizingMaskIntoConstraints=NO;[tab addSubview:line];[NSLayoutConstraint activateConstraints:@[[line.leadingAnchor constraintEqualToAnchor:tab.leadingAnchor constant:8],[line.trailingAnchor constraintEqualToAnchor:tab.trailingAnchor constant:-8],[line.bottomAnchor constraintEqualToAnchor:tab.bottomAnchor],[line.heightAnchor constraintEqualToConstant:2]]];}[self.tabRow addArrangedSubview:tab];
 }
 [self.view layoutIfNeeded];[self.tabRow layoutIfNeeded];[self.tabScroll layoutIfNeeded];
 if(selected){CGFloat viewport=self.tabScroll.bounds.size.width;CGFloat desired=CGRectGetMidX(selected.frame)-viewport/2;CGFloat maximum=MAX(0,self.tabScroll.contentSize.width-viewport);[self.tabScroll setContentOffset:CGPointMake(MAX(0,MIN(desired,maximum)),0) animated:NO];}
}
- (void)home{if(![self save])return;[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(save) object:nil];if(self.busy){Message(self,@"构建进行中",@"请等待当前构建结束后返回，避免中断产物记录。");return;}[self persistWorkspace];[self.navigationController popToRootViewControllerAnimated:YES];}
- (void)files{[self.editor resignFirstResponder];if(![self save])return;StudioFiles *v=[[StudioFiles alloc] initWithStyle:UITableViewStyleInsetGrouped];v.root=self.root;v.readOnly=self.busy;__weak typeof(self) w=self;v.selection=^(NSString *p){[w openFile:p];};v.changed=^(NSString *old,NSString *replacement){
 StudioEditor *editor=w;if(!editor)return;NSUInteger index=[editor.opened indexOfObject:old];if(index!=NSNotFound){if(replacement)editor.opened[index]=replacement;else[editor.opened removeObjectAtIndex:index];}
 if([editor.filename isEqual:old]){if(replacement){editor.filename=replacement;[editor loadFileDiagnostics];[editor highlight];}else{editor.dirty=NO;[editor showEmptyEditor];NSString *next=editor.opened.firstObject;if(!next&&[NSFileManager.defaultManager fileExistsAtPath:Child(editor.root,@"control")])next=@"control";if(next)[editor openFile:next];}}
 [editor updateTabs];[editor persistWorkspace];editor.title=ProjectName(editor.root);
 };[self.navigationController pushViewController:v animated:YES];}
- (void)sourceControl{if(self.busy){Message(self,@"构建进行中",@"请等待构建结束后再执行 Git 操作。");return;}[self.editor resignFirstResponder];if(![self save])return;__weak typeof(self) weak=self;UIViewController *v=TMCGitController(self.root,^{StudioEditor *editor=weak;if(!editor)return;editor.diagnosticsStamp=nil;editor.cachedDiagnostics=nil;if(editor.editorVisible){if(editor.filename&&![NSFileManager.defaultManager fileExistsAtPath:Child(editor.root,editor.filename)])[editor showEmptyEditor];else[editor recheckDisk];editor.title=ProjectName(editor.root);}});[self.navigationController pushViewController:v animated:YES];}
- (UIBarButtonItem *)makeTerminalButton{UIBarButtonItem *button=[[UIBarButtonItem alloc]initWithImage:[UIImage systemImageNamed:@"terminal"] style:UIBarButtonItemStylePlain target:self action:@selector(openLinuxTerminal)];button.accessibilityLabel=@"项目 Linux 终端";button.accessibilityIdentifier=@"project-linux-terminal";return button;}
- (void)openLinuxTerminal {
 if(![self prepareToLeaveEditor])return;
 if(self.workspaceSessionID.length){
  UIViewController *terminal=[DylixTerminalPresenter terminalControllerWithSessionID:self.workspaceSessionID projectRoot:self.root initCommand:nil];
  [self.navigationController pushViewController:terminal animated:YES];
 }else{
  OpenLinuxProjectTerminal(self,self.root);
 }
}
- (void)aiAssistant {
 [self endEditing];if(![self save])return;NSString *scope=TFAIProjectID(self.root);if(!scope)return;
 __weak typeof(self) weak=self;
 UIViewController *home=TFAISessionHomeController(scope,^NSArray *{return TFAIInternalProjects();},^(NSDictionary *record){OpenAISession(weak.navigationController,record,weak);},^(NSDictionary *record,NSDictionary *project){AssociateAISession(weak.navigationController,record,project);});
 [self.navigationController pushViewController:home animated:YES];
}
- (void)openAIRecord:(NSDictionary *)record {
 [self endEditing];if(![self save])return;
 NSString *projectID=record[@"storageProjectID"]?:TFAIProjectID(self.root);if(!projectID){Message(self,@"项目正在处理",@"请稍后重试 AI 助手；尚未创建会话。");return;}
 TFAIProjectWorkspace *workspace=[TFAIProjectWorkspace new];workspace.editor=self;__block __weak TFAIProjectWorkspace *weakWorkspace=workspace;
 __weak typeof(self) weak=self;
 id<TFAIRuntime> runtime=TFAICreateRuntime(self.root,projectID,^(NSString *name,NSDictionary *arguments,TFAIResult completion){
  dispatch_async(dispatch_get_main_queue(),^{StudioEditor *e=weak;if(!e){completion(nil,[NSError errorWithDomain:@"AI.Bridge" code:1 userInfo:@{NSLocalizedDescriptionKey:@"项目编辑器已关闭"}]);return;}[e aiTool:name arguments:arguments completion:completion];});
 });
 UIViewController *chat=TFAIChatController(self.root,projectID,runtime,^(NSString *file,NSUInteger line){StudioEditor *e=weak;if(!e||!Child(e.root,file))return;[weakWorkspace showEditor];void (^jump)(void)=^{[e jumpToDiagnostic:@{@"file":file,@"line":@(MAX(1,line)),@"column":@1,@"message":@"AI 引用位置",@"severity":@"note"}];};id<UIViewControllerTransitionCoordinator> transition=e.navigationController.transitionCoordinator;if(transition)[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> c){jump();}];else jump();});
 TFAISetContextProvider(chat,^(NSString *kind,TFAIResult completion){StudioEditor *e=weak;if(!e){completion(nil,[NSError errorWithDomain:@"AI.Context" code:1 userInfo:@{NSLocalizedDescriptionKey:@"项目已关闭"}]);return;}completion([e aiAttachmentContext:kind],nil);});
 // Opening/reopening a chat is navigation, not consent to attach the editor selection.
 // The explicit + attachment menu still offers the current selection.
 chat=TFAIConfigureChat(chat,record,NO,^(NSDictionary *project){AssociateAISession(weak.navigationController,record,project);});TFAISetSessionOpener(chat,^(NSDictionary *r){OpenAISession(weak.navigationController,r,weak);});
 TFAISetProjectContext(chat,self,^(NSString *name,NSDictionary *arguments,TFAIResult completion){dispatch_async(dispatch_get_main_queue(),^{StudioEditor *e=weak;if(!e){completion(nil,[NSError errorWithDomain:@"AI.Bridge" code:1 userInfo:@{NSLocalizedDescriptionKey:@"项目编辑器已关闭"}]);return;}[e aiTool:name arguments:arguments completion:completion];});});
 UINavigationController *navigation=self.aiNavigation?:self.navigationController;
 if([chat.parentViewController isKindOfClass:TFAIProjectWorkspace.class]){workspace=(TFAIProjectWorkspace *)chat.parentViewController;weakWorkspace=workspace;workspace.switcher.selectedSegmentIndex=0;[workspace changePage];if([navigation.viewControllers containsObject:workspace]){[navigation popToViewController:workspace animated:YES];return;}}
 workspace.chat=chat;TFDetachWorkspaceEditor(self);[navigation pushViewController:workspace animated:YES];
}
// Attachment content is separate from the tool's structured build-result response.
- (NSDictionary *)aiAttachmentContext:(NSString *)kind {
 NSString *path=self.engine.lastBuild.length?[self.engine.lastBuild stringByAppendingPathComponent:@"build.log"]:nil;
 if([kind isEqual:@"availability"]){NSDictionary *attrs=path?[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil]:nil;return @{@"selection":@(self.editor.selectedRange.length>0&&NSMaxRange(self.editor.selectedRange)<=self.editor.text.length),@"build_log":@([attrs[NSFileSize] unsignedLongLongValue]>0),@"diagnostics":@([self diagnosticItems].count>0)};}
 if([kind isEqual:@"selection"]){NSRange range=self.editor.selectedRange;BOOL available=range.length>0&&range.location!=NSNotFound&&NSMaxRange(range)<=self.editor.text.length;return @{@"available":@(available),@"title":[NSString stringWithFormat:@"%@:%lu 所选代码",self.filename?:@"文件",(unsigned long)[self.gutter.index lineAt:MIN(range.location,self.editor.text.length)]],@"text":available?[self.editor.text substringWithRange:range]:@""};}
 if([kind isEqual:@"build_log"]){NSString *log=path?[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil]:nil;return @{@"title":@"当前构建日志",@"text":log?:@"",@"available":@(log.length>0)};}
 if([kind isEqual:@"diagnostics"]){NSArray *items=[self diagnosticItems];NSMutableString *text=[NSMutableString new];NSDictionary *labels=@{@"fatal error":@"致命错误",@"error":@"错误",@"warning":@"警告",@"note":@"说明"};for(NSDictionary *item in items){NSString *severity=item[@"severity"]?:@"note",*file=item[@"file"]?:item[@"path"]?:@"构建阶段";NSUInteger line=[item[@"line"] unsignedIntegerValue],column=[item[@"column"] unsignedIntegerValue];NSString *location=line?[NSString stringWithFormat:@"%@:%lu:%lu",file,(unsigned long)line,(unsigned long)MAX(1,column)]:file;if(text.length)[text appendString:@"\n\n"];[text appendFormat:@"%@ · %@\n%@",location,labels[severity]?:severity,item[@"message"]?:@""];}
 return @{@"title":@"当前构建诊断",@"text":text,@"available":@(items.count>0),@"count":@(items.count)};}
 return @{@"available":@NO,@"text":@""};
}
- (NSDictionary *)aiBuildResult {
 NSString *dir=self.engine.lastBuild;if(!dir.length)return @{@"success":@NO,@"diagnostics":@[],@"artifacts":@[],@"note":@"尚未构建"};
 NSData *bytes=dir?[NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"report.json"]]:nil;
 NSDictionary *report=bytes?[NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil]:nil;
 if(![report isKindOfClass:NSDictionary.class]||![report[@"success"] isKindOfClass:NSNumber.class])return @{@"error":@"构建报告缺失或格式异常，请查看完整构建日志",@"buildID":dir.lastPathComponent?:@"",@"artifacts":@[],@"diagnostics":@[]};
 if(![report isKindOfClass:NSDictionary.class])report=@{};
 NSMutableArray *artifacts=[NSMutableArray new];
 for(NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil])if([@[@"dylib",@"deb"] containsObject:name.pathExtension]){NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:[dir stringByAppendingPathComponent:name] error:nil];[artifacts addObject:@{@"name":name,@"bytes":attrs[NSFileSize]?:@0,@"modified":@([attrs[NSFileModificationDate] timeIntervalSince1970])}];}
 NSArray *diagnostics=[self diagnosticItems];if(diagnostics.count>100)diagnostics=[diagnostics subarrayWithRange:NSMakeRange(0,100)];
 return @{@"buildID":dir.lastPathComponent?:@"",@"success":report[@"success"]?:@NO,@"diagnostics":diagnostics?:@[],@"artifacts":artifacts,@"sdkVersion":report[@"sdkSettings"][@"sdkVersion"]?:report[@"sdkVersion"]?:@"",@"deploymentTarget":report[@"sdkSettings"][@"deploymentTarget"]?:report[@"deploymentTarget"]?:@"",@"stripSymbols":report[@"stripSymbols"]?:@NO,@"symbolProcessing":report[@"symbolProcessing"]?:@[],@"runtimeValidated":@NO,@"cachePolicy":report[@"cachePolicy"]?:@"manual",@"note":@"本机编译结果；注入和宿主运行需要真机验证。"};
}
- (void)aiTool:(NSString *)name arguments:(NSDictionary *)arguments completion:(TFAIResult)completion {
 if([name isEqual:@"list_builds"]){completion(@{@"builds":TFAIProjectBuilds(self.root,Docs()),@"scope":@"current_project"},nil);return;}
 if([name isEqual:@"clean_builds"]){if(self.busy||[TMCGitLease isBuilding:self.root]){completion(nil,[NSError errorWithDomain:@"AI.BuildCache" code:3 userInfo:@{NSLocalizedDescriptionKey:@"构建进行中，请完成后清理"}]);return;}NSError *error=nil;NSDictionary *result=TFAICleanProjectBuilds(self.root,Docs(),arguments[@"build_ids"],&error);if(result&&[result[@"deletedBuildIDs"] containsObject:self.engine.lastBuild.lastPathComponent?:@""]){self.engine.lastBuild=nil;self.engine.lastPackage=nil;self.logDetail.text=@"已清理所选构建结果";}completion(result,error);return;}
 if([name isEqual:@"read_diagnostics"]){completion([self aiBuildResult],nil);return;}
 if([name isEqual:@"list_artifacts"]){NSDictionary *base=[self aiBuildResult];NSString *dir=self.engine.lastBuild;dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSMutableArray *items=[NSMutableArray new];NSUInteger total=0;for(NSDictionary *file in base[@"artifacts"]){NSMutableDictionary *item=[file mutableCopy];NSUInteger size=[file[@"bytes"] unsignedIntegerValue];if(items.count<12&&size<=64*1024*1024&&total+size<=128*1024*1024){total+=size;NSError *error=nil;NSString *path=[dir stringByAppendingPathComponent:file[@"name"]];NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:path error:&error];NSDictionary *inspection=[attrs[NSFileType] isEqual:NSFileTypeRegular]?TFAIInspectArtifact([NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:&error],file[@"name"],&error):nil;if(inspection)item[@"inspection"]=inspection;else item[@"inspectionError"]=error.localizedDescription?:@"产物类型已变化，请重新构建";}else item[@"inspectionError"]=@"本次检查上限为 12 个产物、单个 64 MB、合计 128 MB，可通过附件逐项检查";[items addObject:item];}NSMutableDictionary *result=[base mutableCopy];result[@"artifacts"]=items;dispatch_async(dispatch_get_main_queue(),^{completion(result,nil);});});return;}
 if([name isEqual:@"cancel_build"]){if(self.queuedBuildID)[TFAIBuildQueue.shared cancel:self.queuedBuildID];[self.snapshotProgress cancel];self.engine.cancelRequested=YES;completion(@{@"cancelRequested":@YES,@"message":@"排队任务立即取消；编译在当前步骤结束后停止。"},nil);return;}
 if(![name isEqual:@"build_project"]){completion(nil,[NSError errorWithDomain:@"AI.Bridge" code:2 userInfo:@{NSLocalizedDescriptionKey:@"未注册的编辑器操作"}]);return;}
 NSString *session=[arguments[@"_dylixBuildSession"] isKindOfClass:NSString.class]?arguments[@"_dylixBuildSession"]:nil;
 [self enqueueBuild:completion session:session];
}
- (UIBarButtonItem *)makeProjectActionsButton {
 __weak typeof(self) weakSelf=self;
 // Resolve file-specific actions when opening the menu, including after switching tabs.
 UIDeferredMenuElement *items=[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
  StudioEditor *editor=weakSelf;
  if(!editor){completion(@[]);return;}
  UIAction *(^action)(NSString *,NSString *,BOOL,void (^)(StudioEditor *))=^UIAction *(NSString *title,NSString *symbol,BOOL enabled,void (^run)(StudioEditor *)) {
   UIAction *entry=[UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(UIAction *selected) {
    StudioEditor *current=weakSelf;
    if([current prepareToLeaveEditor])run(current);
   }];
   if(!enabled)entry.attributes=UIMenuElementAttributesDisabled;
   return entry;
  };
  BOOL hasFile=editor.filename.length>0;
  BOOL canRename=hasFile&&!editor.busy&&![@[@"control",@"MobileCompiler.json"] containsObject:editor.filename];
  UIMenu *files=[UIMenu menuWithTitle:@"文件" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
   action(@"新建文件",@"doc.badge.plus",!editor.busy,^(StudioEditor *current){[current fileDialog:NO];}),
   action(@"重命名当前文件",@"pencil",canRename,^(StudioEditor *current){[current fileDialog:YES];}),
   action(@"查找与替换",@"magnifyingglass",hasFile,^(StudioEditor *current){[current search];}),
   action(@"分享当前源码",@"square.and.arrow.up",hasFile,^(StudioEditor *current){[current shareSource];}),
   action(@"关闭全部文件标签",@"xmark.square",editor.opened.count>1,^(StudioEditor *current){[current closeAllFiles];})]];
  UIMenu *project=[UIMenu menuWithTitle:@"项目" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[
   action(@"项目设置",@"gearshape",YES,^(StudioEditor *current){[current projectSettings];}),
   action(@"构建诊断",@"exclamationmark.bubble",YES,^(StudioEditor *current){[current diagnostics];}),
   action(@"源代码管理 Git",@"point.3.connected.trianglepath.dotted",!editor.busy,^(StudioEditor *current){[current sourceControl];}),
   action(@"项目附件与构建结果",@"folder",editor.openWorkspaceStorage!=nil,^(StudioEditor *current){if(current.openWorkspaceStorage)current.openWorkspaceStorage();}),
   action(@"AI 开发助手",@"bubble.left.and.text.bubble.right",YES,^(StudioEditor *current){if(current.openWorkspaceChat)current.openWorkspaceChat();else [current aiAssistant];})]];
  completion(@[files,project]);
 }];
 UIBarButtonItem *button=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis"] menu:[UIMenu menuWithTitle:@"工程操作" children:@[items]]];
 button.accessibilityLabel=@"工程操作";
 return button;
}

- (void)highlight {
 if(!self.filename)return;
 if(!self.editor.font||self.highlighting||self.editor.markedTextRange)return;
 NSString *text=self.editor.text?:@"",*file=self.filename?:@"",*ext=file.pathExtension.lowercaseString;
 NSDictionary *languages=@{@"m":@"objectivec",@"mm":@"objectivec",@"xm":@"objectivec",@"x":@"objectivec",@"h":@"objectivec",@"c":@"c",@"cpp":@"cpp",@"hpp":@"cpp",@"plist":@"xml",@"xml":@"xml",@"json":@"json",@"swift":@"swift",@"js":@"javascript",@"py":@"python"};NSString *language=languages[ext]?:@"plaintext";
 self.language.text=[ext isEqual:@"xm"]?@"LOGOS / OBJECTIVE-C++":[language isEqual:@"objectivec"]?@"OBJECTIVE-C":language.uppercaseString;
 NSUInteger revision=++self.syntaxRevision;__weak typeof(self) w=self;
 SyntaxTokens(text,language,^BOOL{return w&&w.syntaxRevision==revision;},^(NSArray *tokens){StudioEditor *v=w;if(v&&!v.editorVisible){v.syntaxDeferred=YES;return;}if(!v||revision!=v.syntaxRevision||![file isEqual:v.filename]||![text isEqual:v.editor.text]||v.editor.markedTextRange)return;
 v.highlighting=YES;CGPoint offset=v.editor.contentOffset;
 BOOL dark=v.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
 UIColor *(^rgb)(NSInteger,NSInteger)=^UIColor *(NSInteger night,NSInteger day){NSInteger x=dark?night:day;return [UIColor colorWithRed:((x>>16)&255)/255. green:((x>>8)&255)/255. blue:(x&255)/255. alpha:1];};
 NSDictionary *palette=@{@"keyword":rgb(0xC586C0,0xAF00DB),@"type":rgb(0x4EC9B0,0x267F99),@"title":rgb(0xDCDCAA,0x795E26),@"built_in":rgb(0x4FC1FF,0x0070C1),@"string":rgb(0xCE9178,0xA31515),@"comment":rgb(0x6A9955,0x008000),@"number":rgb(0xB5CEA8,0x098658),@"literal":rgb(0x569CD6,0x0000FF),@"attr":rgb(0x9CDCFE,0x0451A5),@"attribute":rgb(0x9CDCFE,0x0451A5),@"property":rgb(0x9CDCFE,0x0451A5),@"variable":rgb(0x9CDCFE,0x001080),@"meta":rgb(0xC586C0,0xAF00DB),@"tag":rgb(0x569CD6,0x800000),@"selector-tag":rgb(0xD7BA7D,0x800000),@"symbol":rgb(0xD7BA7D,0x795E26),@"operator":rgb(0xC586C0,0x7B3FB2),@"punctuation":rgb(0xABB2BF,0x52606D)};
 [v.editor.undoManager disableUndoRegistration];[v.editor.textStorage beginEditing];[v.editor.textStorage setAttributes:@{NSFontAttributeName:v.editor.font,NSForegroundColorAttributeName:UIColor.labelColor} range:NSMakeRange(0,text.length)];
 for(NSArray *token in tokens){if(token.count!=3)continue;NSUInteger start=[token[0] unsignedIntegerValue],length=[token[1] unsignedIntegerValue];if(start>text.length||length>text.length-start)continue;UIColor *ink=nil;for(NSString *scope in [token[2] componentsSeparatedByString:@" "])if([scope hasPrefix:@"hljs-"]&&palette[[scope substringFromIndex:5]])ink=palette[[scope substringFromIndex:5]];if(ink)[v.editor.textStorage addAttribute:NSForegroundColorAttributeName value:ink range:NSMakeRange(start,length)];}
 [v paintDiagnostics];[v.editor.textStorage endEditing];[v.editor.layoutManager ensureLayoutForBoundingRect:CGRectMake(0,0,v.editor.bounds.size.width,MAX(0,offset.y)+v.editor.bounds.size.height) inTextContainer:v.editor.textContainer];[v.editor.undoManager enableUndoRegistration];
 // Attribute-only changes preserve selection. Reassigning selectedRange asks
 // UITextView to reveal the caret and can cancel a user's swipe/scroll.
 if(!v.editor.dragging&&!v.editor.decelerating&&!v.editor.tracking)[v.editor setContentOffset:offset animated:NO];v.editor.typingAttributes=@{NSFontAttributeName:v.editor.font,NSForegroundColorAttributeName:UIColor.labelColor};v.highlighting=NO;[v.gutter setNeedsDisplay];[v textViewDidChangeSelection:v.editor];if(v.pendingDiagnostic){NSDictionary *diagnostic=v.pendingDiagnostic;v.pendingDiagnostic=nil;if([diagnostic[@"file"] isEqual:v.filename])[v revealDiagnostic:diagnostic];}if(v.initialSyntaxReady){void (^ready)(void)=v.initialSyntaxReady;v.initialSyntaxReady=nil;ready();}
 });
}
- (void)paintDiagnostics {
 NSString *text=self.editor.text;NSMutableDictionary *issues=[NSMutableDictionary new];
 for(NSDictionary *d in self.fileDiagnostics){NSString *original=self.diagnosticSource;if(![original isEqual:text])continue;
 NSUInteger line=1,offset=0,target=[d[@"line"] unsignedIntegerValue];while(offset<text.length&&line<target)if([text characterAtIndex:offset++]=='\n')line++;if(line!=target||offset>=text.length)continue;NSUInteger end=offset;while(end<text.length&&[text characterAtIndex:end]!='\n')end++;
 BOOL error=[d[@"severity"] containsString:@"error"];issues[@(line)]=error?@"error":issues[@(line)]?:@"warning";
 UIColor *ink=error?UIColor.systemRedColor:UIColor.systemOrangeColor;NSUInteger at=DiagnosticOffset(text,target,[d[@"column"] unsignedIntegerValue]);
 NSUInteger length=0;while(at+length<end&&([NSCharacterSet.alphanumericCharacterSet characterIsMember:[text characterAtIndex:at+length]]||[text characterAtIndex:at+length]=='_'))length++;if(!length&&at<text.length)length=1;
 if(end>offset)[self.editor.textStorage addAttribute:NSBackgroundColorAttributeName value:[ink colorWithAlphaComponent:.07] range:NSMakeRange(offset,end-offset)];if(length)[self.editor.textStorage addAttributes:@{NSForegroundColorAttributeName:ink,NSUnderlineStyleAttributeName:@(NSUnderlineStyleSingle|NSUnderlinePatternDot),NSUnderlineColorAttributeName:ink} range:NSMakeRange(at,length)];
 }
 self.gutter.issues=issues;
 
}
- (void)loadFileDiagnostics{NSMutableArray *a=[NSMutableArray new];for(NSDictionary *d in [self diagnosticItems])if([d[@"file"] isEqual:self.filename])[a addObject:d];self.fileDiagnostics=a;self.diagnosticSource=a.count?[NSString stringWithContentsOfFile:a.firstObject[@"path"] encoding:NSUTF8StringEncoding error:nil]:nil;}
- (void)copyBuildError:(UILongPressGestureRecognizer *)gesture{if(gesture.state==UIGestureRecognizerStateBegan){UIPasteboard.generalPasteboard.string=self.logDetail.text?:@"";[[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,@"已复制构建信息");}}
- (void)buildFeedback {NSDictionary *r=self.engine.lastBuild?[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[self.engine.lastBuild stringByAppendingPathComponent:@"report.json"]]?:[NSData data] options:0 error:nil]:nil;if(!self.busy&&r&&![r[@"success"] boolValue])[self diagnostics];else[self logs];}
- (void)scrollViewDidScroll:(UIScrollView *)scrollView{[self.gutter setNeedsDisplay];}
- (void)textViewDidChangeSelection:(UITextView *)textView {if(!self.filename){self.position.text=@"行0·列0";return;}NSUInteger offset=MIN(textView.selectedRange.location,textView.text.length),line=[self.gutter.index lineAt:offset];NSUInteger start=line<=self.gutter.index.starts.count?[self.gutter.index.starts[line-1] unsignedIntegerValue]:0;self.position.text=[NSString stringWithFormat:@"行%lu·列%lu",(unsigned long)line,(unsigned long)(offset>=start?offset-start+1:1)];}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];if(self.isViewLoaded&&[self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous])[self highlight];}
- (void)suggestions {
 if(!self.filename)return;[self.editor resignFirstResponder];UIAlertController *a=[UIAlertController alertControllerWithTitle:@"代码片段与编辑" message:@"插入常用语法模板；保留选区，可通过撤销恢复。" preferredStyle:UIAlertControllerStyleActionSheet];
 NSDictionary *snippets=@{@"if 条件":@"if (<#condition#>) {\n    <#code#>\n}",@"for 循环":@"for (NSInteger i = 0; i < <#count#>; i++) {\n    <#code#>\n}",@"Objective-C 方法":@"- (void)<#method#> {\n    <#code#>\n}",@"Logos Hook":@"%hook <#ClassName#>\n- (void)<#method#> {\n    %orig;\n}\n%end",@"import":@"#import <Foundation/Foundation.h>"};
 [a addAction:[UIAlertAction actionWithTitle:@"撤销" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[self.editor.undoManager undo];[self highlight];[self save];}]];[a addAction:[UIAlertAction actionWithTitle:@"重做" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[self.editor.undoManager redo];[self highlight];[self save];}]];
 for(NSString *key in [snippets.allKeys sortedArrayUsingSelector:@selector(compare:)])[a addAction:[UIAlertAction actionWithTitle:key style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[self.editor becomeFirstResponder];[self.editor insertText:snippets[key]];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];a.popoverPresentationController.sourceView=self.view;a.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,self.view.bounds.size.height-110,1,1);[self presentViewController:a animated:YES completion:nil];
}
- (void)projectSettings{if(self.busy){Message(self,@"构建进行中",@"构建结束后可调整工程元数据。");return;}[self endEditing];StudioProjectSettings *v=[[StudioProjectSettings alloc] initWithStyle:UITableViewStyleInsetGrouped];v.root=self.root;__weak typeof(self) w=self;v.completion=^{w.diagnosticsStamp=nil;w.cachedDiagnostics=nil;};[self.navigationController pushViewController:v animated:YES];}
- (void)search {
 [self.editor resignFirstResponder];UIAlertController *a=[UIAlertController alertControllerWithTitle:@"查找与替换" message:@"区分大小写、按字面匹配；查找下一个会循环到文件开头。替换操作支持编辑器撤销。" preferredStyle:UIAlertControllerStyleAlert];
 [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"查找";f.text=self.searchQuery;f.autocorrectionType=UITextAutocorrectionTypeNo;f.autocapitalizationType=UITextAutocapitalizationTypeNone;}];
 [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"替换为（可留空）";f.text=self.replacement;f.autocorrectionType=UITextAutocorrectionTypeNo;f.autocapitalizationType=UITextAutocapitalizationTypeNone;}];
 for(NSUInteger mode=0;mode<3;mode++)[a addAction:[UIAlertAction actionWithTitle:@[@"查找下一个",@"替换并查找下一个",@"全部替换"][mode] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){NSString *q=a.textFields[0].text,*replacement=a.textFields[1].text?:@"";if(!q.length)return;self.searchQuery=q;self.replacement=replacement;NSString *text=self.editor.text;
 if(mode==2){NSUInteger count=[[text componentsSeparatedByString:q] count]-1;if(!count){Message(self,@"查找结果",@"没有匹配内容");return;}self.editor.selectedRange=NSMakeRange(0,text.length);[self.editor insertText:[text stringByReplacingOccurrencesOfString:q withString:replacement]];[self save];Message(self,@"替换完成",[NSString stringWithFormat:@"已替换 %lu 处，可在编辑工具中撤销。",(unsigned long)count]);return;}
 NSRange selected=self.editor.selectedRange;if(mode==1&&selected.location!=NSNotFound&&NSMaxRange(selected)<=text.length&&[[text substringWithRange:selected] isEqual:q]){[self.editor insertText:replacement];text=self.editor.text;}
 NSUInteger start=MIN(NSMaxRange(self.editor.selectedRange),text.length);NSRange r=[text rangeOfString:q options:0 range:NSMakeRange(start,text.length-start)];if(r.location==NSNotFound)r=[text rangeOfString:q];if(r.location==NSNotFound)Message(self,@"查找结果",@"没有匹配内容");else{[self.editor becomeFirstResponder];self.editor.selectedRange=r;[self.editor scrollRangeToVisible:r];}
 }]];
 [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
- (NSArray *)diagnosticItems {
 NSString *base=self.engine.lastBuild;if(!base.length)return @[];
 NSMutableArray *fingerprint=[NSMutableArray arrayWithObjects:base,self.snapshot?:@"",nil];for(NSString *name in @[@"build.log",@"report.json"]){NSDictionary *a=[NSFileManager.defaultManager attributesOfItemAtPath:[base stringByAppendingPathComponent:name] error:nil];[fingerprint addObject:[NSString stringWithFormat:@"%@:%@",a[NSFileModificationDate],a[NSFileSize]]];}NSString *stamp=[fingerprint componentsJoinedByString:@"|"];if([stamp isEqual:self.diagnosticsStamp]&&self.cachedDiagnostics)return self.cachedDiagnostics;
 NSData *rd=[NSData dataWithContentsOfFile:[base stringByAppendingPathComponent:@"report.json"]];NSDictionary *report=rd?[NSJSONSerialization JSONObjectWithData:rd options:0 error:nil]:nil;
 NSString *log=self.engine.lastBuild?[NSString stringWithContentsOfFile:[self.engine.lastBuild stringByAppendingPathComponent:@"build.log"] encoding:NSUTF8StringEncoding error:nil]:nil;
 NSRegularExpression *rx=[NSRegularExpression regularExpressionWithPattern:@"^(.+?):([0-9]+):([0-9]+): (fatal error|error|warning|note): (.*)$" options:NSRegularExpressionAnchorsMatchLines error:nil];NSMutableArray *items=[NSMutableArray new];
 for(NSTextCheckingResult *m in [rx matchesInString:log?:@"" options:0 range:NSMakeRange(0,log.length)]){NSString *path=[log substringWithRange:[m rangeAtIndex:1]],*relative=nil;NSString *snapshot=self.snapshot;
 if(!snapshot){for(NSDictionary *cmd in report[@"commands"]){NSString *source=cmd[@"source"];if(source.length&&[path hasSuffix:[@"/" stringByAppendingString:source]]&&Child(self.root,source)){relative=source;break;}}}
 if(snapshot&&[path hasPrefix:[snapshot stringByAppendingString:@"/"]])relative=[path substringFromIndex:snapshot.length+1];if(!relative&&[path hasPrefix:[self.root stringByAppendingString:@"/"]])relative=[path substringFromIndex:self.root.length+1];
 NSMutableDictionary *d=[@{@"path":path,@"line":@([[log substringWithRange:[m rangeAtIndex:2]] integerValue]),@"column":@([[log substringWithRange:[m rangeAtIndex:3]] integerValue]),@"severity":[log substringWithRange:[m rangeAtIndex:4]],@"message":[log substringWithRange:[m rangeAtIndex:5]]} mutableCopy];if(relative&&Child(self.root,relative))d[@"file"]=relative;[items addObject:d];}
 BOOL hasError=NO;for(NSDictionary *d in items)if([d[@"severity"] containsString:@"error"])hasError=YES;
 if(report&&![report[@"success"] boolValue]&&!hasError){NSString *reason=report[@"outputNamingError"]?:report[@"packageError"],*stage=@"构建失败";if(!reason){NSArray *lines=[log componentsSeparatedByString:@"\n"];for(NSUInteger i=0;i<lines.count;i++)if([lines[i] containsString:@"error:"]||[lines[i] containsString:@"Undefined symbols"]||[lines[i] containsString:@"Can't locate"]){reason=lines[i];if(i+1<lines.count)reason=[reason stringByAppendingFormat:@"\n%@",lines[i+1]];break;}}for(NSDictionary *command in report[@"commands"])if([command[@"exit"] intValue]!=0){stage=[NSString stringWithFormat:@"%@ · exit %@",command[@"stage"],command[@"exit"]];break;}if(!reason.length)reason=@"本次构建未生成成功报告，请展开完整日志查看工具链输出。";[items insertObject:@{@"path":stage,@"line":@0,@"column":@0,@"severity":@"error",@"message":reason} atIndex:0];}
 NSString *fixSnapshot=self.snapshot;if(!fixSnapshot)for(NSDictionary *item in items){NSString *file=item[@"file"],*path=item[@"path"];if(file.length&&[path hasSuffix:file]){fixSnapshot=[path substringToIndex:path.length-file.length];while([fixSnapshot hasSuffix:@"/"])fixSnapshot=[fixSnapshot substringToIndex:fixSnapshot.length-1];break;}}for(NSDictionary *fix in TMCParseFixIts(log?:@"",self.root,fixSnapshot)){for(NSUInteger index=0;index<items.count;index++){NSDictionary *item=items[index];if([item[@"path"] isEqual:fix[@"path"]]&&[fix[@"message"] containsString:item[@"message"]]){NSMutableDictionary *copy=[item mutableCopy];NSMutableArray *fixes=[copy[@"fixits"] mutableCopy]?:[NSMutableArray new];[fixes addObject:fix];copy[@"fixits"]=fixes;items[index]=copy;break;}}}self.diagnosticsStamp=stamp;self.cachedDiagnostics=items;return items;
}
- (void)clearDiagnosticFlash{
 ((StudioDiagnosticLayoutManager *)self.editor.layoutManager).flashRange=NSMakeRange(0,0);self.jumpRange=NSMakeRange(0,0);self.diagnosticHint.hidden=YES;
}
- (void)jumpToDiagnostic:(NSDictionary *)diagnostic{
 NSString *file=diagnostic[@"file"];if(!file.length){Message(self,@"诊断位于生成文件或 SDK",diagnostic[@"message"]?:@"请查看完整日志。");return;}
 self.pendingDiagnostic=nil;[self.editor resignFirstResponder];[self clearDiagnosticFlash];[self openFile:file];if(![self.filename isEqual:file])return;
 // openFile queues scroll restoration and syntax layout. Reveal only after
 // that syntax pass completes, when TextKit has final line geometry.
 self.pendingDiagnostic=diagnostic;
}
- (void)revealDiagnostic:(NSDictionary *)diagnostic{
 NSString *source=self.editor.text;NSUInteger offset=DiagnosticOffset(source,[diagnostic[@"line"] unsignedIntegerValue],[diagnostic[@"column"] unsignedIntegerValue]);
 NSUInteger begin=offset;while(begin>0&&[source characterAtIndex:begin-1]!='\n')begin--;NSUInteger end=offset;while(end<source.length&&[source characterAtIndex:end]!='\n')end++;
 self.editor.selectedRange=NSMakeRange(offset,0);[self.view layoutIfNeeded];NSLayoutManager *layout=self.editor.layoutManager;[layout ensureLayoutForTextContainer:self.editor.textContainer];
 NSRange lineRange=NSMakeRange(begin,end-begin);((StudioDiagnosticLayoutManager *)layout).flashRange=lineRange;self.jumpRange=lineRange;
 CGRect caret=[self.editor caretRectForPosition:[self.editor positionFromPosition:self.editor.beginningOfDocument offset:offset]];
 CGFloat target=CGRectGetMidY(caret)-self.editor.bounds.size.height*.4;CGFloat low=-self.editor.adjustedContentInset.top,high=MAX(low,self.editor.contentSize.height-self.editor.bounds.size.height+self.editor.adjustedContentInset.bottom);
 [self.editor setContentOffset:CGPointMake(self.editor.contentOffset.x,MAX(low,MIN(target,high))) animated:NO];[self textViewDidChangeSelection:self.editor];[self.gutter setNeedsDisplay];
 self.diagnosticHint.text=[@"  " stringByAppendingString:diagnostic[@"message"]?:@""];self.diagnosticHint.textColor=[diagnostic[@"severity"] containsString:@"error"]?UIColor.systemRedColor:UIColor.systemOrangeColor;self.diagnosticHint.hidden=NO;
 NSUInteger flash=++self.jumpRevision;[self persistWorkspace];UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,diagnostic[@"message"]);
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(self.jumpRevision==flash){[self clearDiagnosticFlash];}});
}
- (void)diagnostics {
 if(self.busy){Message(self,@"构建进行中",@"请在构建结束后查看和修复诊断。");return;}if(![self save])return;StudioDiagnostics *v=[[StudioDiagnostics alloc] initWithStyle:UITableViewStylePlain];v.root=self.root;__weak typeof(self) repairEditor=self;v.repairCompletion=^{StudioEditor *editor=repairEditor;editor.diagnosticsStamp=nil;editor.cachedDiagnostics=nil;editor.dirty=NO;if(editor.filename)[editor openFile:editor.filename];};v.items=[self diagnosticItems];v.logText=[NSString stringWithContentsOfFile:[self.engine.lastBuild stringByAppendingPathComponent:@"build.log"] encoding:NSUTF8StringEncoding error:nil];__weak typeof(self) w=self;v.selection=^(NSDictionary *d){[w jumpToDiagnostic:d];};[self.navigationController pushViewController:v animated:YES];
}

- (void)fileDialog:(BOOL)rename{if(self.busy){Message(self,@"构建进行中",@"请在构建完成后修改文件结构。");return;}UIAlertController *a=[UIAlertController alertControllerWithTitle:rename?@"重命名文件":@"新建文件" message:@"新建源码会加入编译列表；重命名会同步明确的配置路径。源码内 include 引用请自行检查。" preferredStyle:UIAlertControllerStyleAlert];[a addTextFieldWithConfigurationHandler:^(UITextField *f){f.text=rename?self.filename.lastPathComponent:@"Helper.m";f.autocorrectionType=UITextAutocorrectionTypeNo;f.autocapitalizationType=UITextAutocapitalizationTypeNone;}];[a addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){TMCGitLease *lease __attribute__((objc_precise_lifetime))=[TMCGitLease tryWrite];if(!lease){Message(self,@"Git 正在处理",@"请稍后修改文件。");return;}NSString *n=a.textFields.firstObject.text;if(!NameOK(n)){Message(self,@"名称有误",@"请使用单个文件名，避免斜线与特殊路径。");return;}NSString *relative=rename?[self.filename.stringByDeletingLastPathComponent stringByAppendingPathComponent:n]:n;NSString *dest=Child(self.root,relative);if(!dest||[NSFileManager.defaultManager fileExistsAtPath:dest]){Message(self,@"文件已存在",@"请选择其他名称。");return;}if(rename && [@[@"MobileCompiler.json",@"control"] containsObject:self.filename]){Message(self,@"固定配置名称",@"编译器依赖此文件名，请保留名称并编辑内容。");return;}NSError *e=nil;NSMutableDictionary *c=[Config(self.root) mutableCopy];NSMutableArray *sources=[c[@"sources"] isKindOfClass:NSArray.class]?[c[@"sources"] mutableCopy]:[NSMutableArray new];if(!c[@"sources"])for(NSString *existing in [NSFileManager.defaultManager contentsOfDirectoryAtPath:self.root error:nil])if([@[@"x",@"m",@"mm",@"xm",@"c",@"cpp"] containsObject:existing.pathExtension])[sources addObject:existing];BOOL ok=rename?ChangeProjectFile(self.root,self.filename,relative,&e):[@"" writeToFile:dest atomically:YES encoding:NSUTF8StringEncoding error:&e];if(!ok){Message(self,@"文件操作失败",e.localizedDescription);return;}if(!rename&&[@[@"x",@"m",@"mm",@"xm",@"c",@"cpp"] containsObject:n.pathExtension]){NSMutableDictionary *c=[Config(self.root) mutableCopy];NSMutableArray *sources=[c[@"sources"] mutableCopy]?:[NSMutableArray new];[sources addObject:relative];c[@"sources"]=sources;if(!JSONWrite(c,[self.root stringByAppendingPathComponent:@"MobileCompiler.json"],&e)){[NSFileManager.defaultManager removeItemAtPath:dest error:nil];Message(self,@"配置保存失败",e.localizedDescription);return;}}MarkSaved(self.root);if(rename)[self.opened removeObject:self.filename];[self openFile:relative];}]];[a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];}
- (void)shareSource{if(![self save])return;NSString *p=Child(self.root,self.filename);if(!p)return;[self shareURLs:@[[NSURL fileURLWithPath:p]] from:self.navigationItem.rightBarButtonItems.lastObject];}
- (void)shareURLs:(NSArray *)urls from:(UIBarButtonItem *)bar{if(!urls.count){Message(self,@"暂无产物",@"请先完成构建。");return;}UIActivityViewController *v=[[UIActivityViewController alloc] initWithActivityItems:urls applicationActivities:nil];v.popoverPresentationController.barButtonItem=bar;if(!bar){v.popoverPresentationController.sourceView=self.view;v.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,self.view.bounds.size.height-80,1,1);}[self presentViewController:v animated:YES completion:nil];}
- (void)shareBuild{if(!self.engine.lastBuild){Message(self,@"暂无产物",@"请先完成构建。");return;}NSMutableArray *urls=[NSMutableArray new];NSData *rd=[NSData dataWithContentsOfFile:[self.engine.lastBuild stringByAppendingPathComponent:@"report.json"]];NSDictionary *report=rd?[NSJSONSerialization JSONObjectWithData:rd options:0 error:nil]:nil;NSMutableArray *names=[@[@"report.json",@"build.log",@"symbols.json",@"provenance.json",@"filter.plist",@"control"] mutableCopy];NSArray *named=report[@"namedArtifacts"];if([named isKindOfClass:NSArray.class]&&named.count)[names addObjectsFromArray:named];else[names addObjectsFromArray:@[@"Smoke.dylib",@"MobileTweak.deb"]];for(NSString *f in names){NSString *p=[self.engine.lastBuild stringByAppendingPathComponent:f];if(p&&[NSFileManager.defaultManager fileExistsAtPath:p])[urls addObject:[NSURL fileURLWithPath:p]];}[self shareURLs:urls from:self.navigationItem.rightBarButtonItems.lastObject];}
- (UIBarButtonItem *)makeBuildButton{
 __weak typeof(self) w=self;
 UIAction *build=[UIAction actionWithTitle:@"构建" image:[UIImage systemImageNamed:@"play.fill"] identifier:nil handler:^(UIAction *a){[w build];}];
 UIAction *clean=[UIAction actionWithTitle:@"清理构建缓存" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *a){[w cleanBuildCache];}];
 UIAction *rebuild=[UIAction actionWithTitle:@"清理后重新构建" image:[UIImage systemImageNamed:@"arrow.clockwise"] identifier:nil handler:^(UIAction *a){if([w cleanBuildCache])[w build];}];
 UIAction *view=[UIAction actionWithTitle:@"查看构建结果" image:[UIImage systemImageNamed:@"shippingbox"] identifier:nil handler:^(UIAction *a){[w viewBuildResults];}];
 UIAction *results=[UIAction actionWithTitle:@"分享构建结果" image:[UIImage systemImageNamed:@"square.and.arrow.up"] identifier:nil handler:^(UIAction *a){[w shareBuild];}];
 UIBarButtonItem *button=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"play.fill"] style:UIBarButtonItemStylePlain target:nil action:nil];button.accessibilityLabel=@"构建操作";button.menu=[UIMenu menuWithTitle:@"构建操作" children:@[build,[UIAction actionWithTitle:@"取消准备构建" image:[UIImage systemImageNamed:@"stop.circle"] identifier:nil handler:^(UIAction *a){[w cancelPreparingBuild];}],clean,rebuild,view,results]];return button;
}
- (void)viewBuildResults{StudioBuildResults *v=[[StudioBuildResults alloc] initWithStyle:UITableViewStyleInsetGrouped];v.directory=self.engine.lastBuild;v.projectName=ProjectName(self.root);[self.navigationController pushViewController:v animated:YES];}
- (void)updateLogVisibility{BOOL shown=self.logVisible&&!self.keyboardVisible;self.consolePanel.hidden=!shown;[self.logToggleItem setImage:[UIImage systemImageNamed:shown?@"chevron.down.square.fill":@"terminal"]?:[UIImage systemImageNamed:shown?@"terminal.fill":@"terminal"] forState:UIControlStateNormal];self.logToggleItem.tintColor=shown?Gold():UIColor.secondaryLabelColor;self.logToggleItem.accessibilityLabel=shown?@"隐藏构建日志":@"显示构建日志";self.logToggleItem.accessibilityValue=shown?@"已显示":@"已隐藏";}
- (void)toggleLog{
 self.logVisible=self.consolePanel.hidden;if(self.logVisible)[self endEditing];
 CGPoint offset=self.editor.contentOffset;
 // UIStackView's hidden animation used to interpolate the code area's height
 // while TextKit and the separate gutter redrew in different frames.
 [UIView performWithoutAnimation:^{[self updateLogVisibility];[self.view layoutIfNeeded];[self.editor.layoutManager ensureLayoutForTextContainer:self.editor.textContainer];[self.editor setContentOffset:offset animated:NO];[self.gutter setNeedsDisplay];[self.gutter layoutIfNeeded];}];
 if(!self.consolePanel.hidden&&!UIAccessibilityIsReduceMotionEnabled()){self.consolePanel.alpha=0;[UIView animateWithDuration:.15 animations:^{self.consolePanel.alpha=1;}];}else self.consolePanel.alpha=1;
}
- (NSString *)cacheOwner{NSString *prefix=[Docs() stringByAppendingString:@"/"];return [self.root hasPrefix:prefix]?[self.root substringFromIndex:prefix.length]:self.root;}
- (void)rememberBuildCache{
 NSString *path=[self.root stringByAppendingPathComponent:@".studio-build-cache.json"];id value=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:path]?:[NSData data] options:0 error:nil];NSArray *previous=[value isKindOfClass:NSDictionary.class]&&[value[@"owner"] isEqual:[self cacheOwner]]&&[value[@"items"] isKindOfClass:NSArray.class]?value[@"items"]:@[];NSMutableArray *names=[previous mutableCopy];
 for(NSString *item in @[self.snapshot?:@"",self.engine.lastBuild?:@""]){if(![item.stringByDeletingLastPathComponent isEqual:Docs()])continue;NSString *name=item.lastPathComponent;if(![names containsObject:name])[names addObject:name];}
 JSONWrite(@{@"owner":[self cacheOwner],@"items":names},path,nil);
}
- (BOOL)cleanBuildCache{
 if(self.busy){Message(self,@"构建进行中",@"请在当前构建完成后清理。");return NO;}if(![self save])return NO;
 NSString *history=[self.root stringByAppendingPathComponent:@".studio-build-cache.json"];id value=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:history]?:[NSData data] options:0 error:nil];NSMutableSet *names=[NSMutableSet set];if([value isKindOfClass:NSDictionary.class]&&[value[@"owner"] isEqual:[self cacheOwner]]&&[value[@"items"] isKindOfClass:NSArray.class])for(id name in value[@"items"])if([name isKindOfClass:NSString.class])[names addObject:name];
 for(NSString *item in @[self.snapshot?:@"",self.engine.lastBuild?:@""])if([item.stringByDeletingLastPathComponent isEqual:Docs()])[names addObject:item.lastPathComponent];
 NSError *error=nil;for(NSString *name in names){NSString *prefix=[name hasPrefix:@"Build-"]?@"Build-":[name hasPrefix:@"Snapshot-"]?@"Snapshot-":nil;if(!prefix||![[NSUUID alloc] initWithUUIDString:[name substringFromIndex:prefix.length]])continue;NSString *path=Child(Docs(),name);if(path&&[NSFileManager.defaultManager fileExistsAtPath:path]&&![NSFileManager.defaultManager removeItemAtPath:path error:&error])break;}
 if(error){Message(self,@"部分缓存清理失败",error.localizedDescription);return NO;}[NSFileManager.defaultManager removeItemAtPath:history error:nil];[NSUserDefaults.standardUserDefaults removeObjectForKey:[@"StudioBuild-" stringByAppendingString:self.root.lastPathComponent]];
 self.snapshot=nil;self.engine.lastBuild=nil;self.engine.lastPackage=nil;self.engine.importedProject=self.root;self.fileDiagnostics=@[];self.diagnosticSource=nil;self.jumpRevision++;self.jumpRange=NSMakeRange(0,0);self.diagnosticHint.hidden=YES;self.logTitle.text=@"构建日志";self.logDetail.text=@"已清理本项目构建缓存";self.saved.text=@"已清理构建缓存";self.logVisible=NO;[self updateLogVisibility];[self highlight];return YES;
}
- (void)build{[self enqueueBuild:nil];}
- (void)enqueueBuild:(TFAIResult)completion{[self enqueueBuild:completion session:nil];}
- (void)enqueueBuild:(TFAIResult)completion session:(NSString *)sessionID{
 if(![self save]){if(completion)completion(nil,[NSError errorWithDomain:@"AI.BuildQueue" code:1 userInfo:@{NSLocalizedDescriptionKey:@"编辑未保存，构建未排队。"}]);return;}
 StudioEditor *owner=self;self.queuedBuildID=[TFAIBuildQueue.shared enqueue:self.root session:sessionID name:ProjectName(self.root) executor:^(void(^progress)(NSString *,double),TFAIResult done){NSString *previous=owner.engine.lastBuild;owner.engine.buildProgress=progress;[owner performQueuedBuild:sessionID];if(!owner.busy){done(nil,[NSError errorWithDomain:@"AI.BuildQueue" code:2 userInfo:@{NSLocalizedDescriptionKey:@"构建未启动，请检查配置或Git任务。"}]);return;}progress(sessionID.length?@"清理本项目本会话缓存并准备快照":@"准备项目快照",0);[NSTimer scheduledTimerWithTimeInterval:.4 repeats:YES block:^(NSTimer *timer){if(owner.busy)return;[timer invalidate];owner.engine.buildProgress=nil;BOOL newBuild=owner.engine.lastBuild.length&&![owner.engine.lastBuild isEqual:previous];if(newBuild)done([owner aiBuildResult],nil);else done(nil,[NSError errorWithDomain:@"AI.BuildQueue" code:3 userInfo:@{NSLocalizedDescriptionKey:owner.logDetail.text?:@"快照准备失败或已取消。"}]);}];} cancel:^{[owner.snapshotProgress cancel];owner.engine.cancelRequested=YES;} completion:^(NSDictionary *result,NSError *error){owner.queuedBuildID=nil;if(completion)completion(result,error);}];
 self.logVisible=YES;if(!self.busy&&self.queuedBuildID){self.logTitle.text=@"已加入构建队列";self.logDetail.text=@"前序任务结束后在本机执行";[self updateLogVisibility];}
}
- (void)performQueuedBuild:(NSString *)sessionID{
 if(self.busy||![self save])return;
 self.engine.cancelRequested=NO;
 TMCGitLease *lease __attribute__((objc_precise_lifetime))=[TMCGitLease tryWrite];if(!lease){Message(self,@"Git 正在处理",@"请稍后开始构建。");return;}
 if([self.root hasPrefix:[Projects() stringByAppendingString:@"/"]]&&!Config(self.root)[@"productName"]){NSMutableDictionary *c=[Config(self.root) mutableCopy];c[@"productName"]=@"MobileTweak";NSError *migration=nil;if(!JSONWrite(c,[self.root stringByAppendingPathComponent:@"MobileCompiler.json"],&migration)){Message(self,@"配置保存失败",migration.localizedDescription);return;}}
 NSString *invalid=ValidateProject(self.root);if(invalid){Message(self,@"工程配置有误",invalid);return;}
 [self.editor resignFirstResponder];self.keyboardVisible=NO;self.statusPanel.hidden=NO;[[TMCGitAutomation shared] buildStarted:self.root];self.busy=YES;self.logVisible=YES;self.logTitle.text=@"准备构建";self.logDetail.text=@"正在创建项目快照…";self.logIcon.image=[UIImage systemImageNamed:@"gearshape.2"];self.logIcon.tintColor=Gold();self.logTitle.textColor=UIColor.labelColor;[self updateLogVisibility];[self.view layoutIfNeeded];
 self.snapshotProgress=[NSProgress progressWithTotalUnitCount:1];self.logDetail.text=@"正在扫描构建输入…";
 self.editor.editable=NO;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  TMCGitLease *copyLease __attribute__((objc_precise_lifetime))=[TMCGitLease acquire];
  NSError *error=nil;NSString *snap=[Docs() stringByAppendingPathComponent:[@"Snapshot-" stringByAppendingString:NSUUID.UUID.UUIDString]];
  NSString *caches=NSSearchPathForDirectoriesInDomains(NSCachesDirectory,NSUserDomainMask,YES).firstObject;BOOL cleaned=YES;
  if(sessionID.length)cleaned=TFAICleanSessionBuildCache(self.root,Docs(),sessionID,caches,&error)!=nil;
  self.engine.checkpointCacheDirectory=sessionID.length?TFAISessionCheckpointDirectory(caches,self.root,sessionID):nil;
  NSProgress *progress=self.snapshotProgress;
  __block NSTimeInterval last=0;
  BOOL copied=cleaned&&!progress.cancelled&&TMCCopyProject(self.root,snap,NO,progress,^(NSProgress *p){NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(now-last<.15&&p.fractionCompleted<1)return;last=now;double fraction=p.fractionCompleted;dispatch_async(dispatch_get_main_queue(),^{self.logDetail.text=[NSString stringWithFormat:@"准备构建输入 %.0f%% · 播放菜单可取消",fraction*100];});},&error);
  if(!copied)[NSFileManager.defaultManager removeItemAtPath:snap error:nil];
  dispatch_async(dispatch_get_main_queue(),^{
   self.editor.editable=YES;self.snapshotProgress=nil;
   if(!copied||progress.cancelled||self.engine.cancelRequested){if(copied)[NSFileManager.defaultManager removeItemAtPath:snap error:nil];self.busy=NO;[[TMCGitAutomation shared] buildFinished:self.root success:NO];self.navigationItem.rightBarButtonItems.firstObject.enabled=YES;self.logTitle.text=progress.cancelled?@"已取消准备构建":@"创建构建快照失败";self.logDetail.text=error.localizedDescription;self.logIcon.image=[UIImage systemImageNamed:@"xmark.circle.fill"];self.logIcon.tintColor=UIColor.systemRedColor;return;}
   if (TMCBuildIsRunning()) {
    [NSFileManager.defaultManager removeItemAtPath:snap error:nil];
    self.engine.console.text = @"已有构建正在执行，请等待当前任务完成。";
    [self finishBuildWithoutReport];
    return;
   }
   self.snapshot = snap;
   self.engine.importedProject = snap;
   self.engine.projectOutputID = TFAIProjectID(self.root);
   self.engine.lastBuild = nil;
   __weak typeof(self) weakSelf = self;
   self.engine.buildCompletion = ^(BOOL success) {
    StudioEditor *editor = weakSelf;
    if (!editor) return;
    [editor refreshBuild];
    NSString *keep = editor.engine.lastBuild;
    if (keep.length) {
     NSString *root = editor.root;
     dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
      TMCPruneBuildCaches(Docs(), root, keep);
     });
    }
   };
   [self.engine runProof];
   NSString *build = self.engine.lastBuild;
   BOOL isDirectory = NO;
   if (build.length && [NSFileManager.defaultManager fileExistsAtPath:build isDirectory:&isDirectory] && isDirectory) {
    NSDictionary *owner = @{@"project": self.root, @"projectKey": [self cacheOwner],
                            @"snapshot": snap, @"sessionID": sessionID ?: @""};
    JSONWrite(owner, [build stringByAppendingPathComponent:@".studio-cache-owner.json"], nil);
    [self rememberBuildCache];
   } else {
    [NSFileManager.defaultManager removeItemAtPath:snap error:nil];
    self.snapshot = nil;
    if (self.busy) [self finishBuildWithoutReport];
   }
   if (self.busy) {
    self.timer = [NSTimer scheduledTimerWithTimeInterval:.35 repeats:YES block:^(NSTimer *timer) {
     [weakSelf refreshBuild];
    }];
   }
  });
 });
}
- (void)cancelPreparingBuild{if(self.queuedBuildID)[TFAIBuildQueue.shared cancel:self.queuedBuildID];[self.snapshotProgress cancel];self.engine.cancelRequested=YES;}

- (void)finishBuildWithoutReport {
 self.busy = NO;
 [[TMCGitAutomation shared] buildFinished:self.root success:NO];
 [self.timer invalidate];
 self.timer = nil;
 self.logTitle.text = @"构建未完成";
 self.logTitle.textColor = UIColor.systemRedColor;
 self.logDetail.text = self.engine.console.text.length ? self.engine.console.text : @"构建报告未保存，请检查剩余存储空间";
 self.logIcon.image = [UIImage systemImageNamed:@"xmark.circle.fill"];
 self.logIcon.tintColor = UIColor.systemRedColor;
 self.navigationItem.rightBarButtonItems.firstObject.enabled = YES;
 [self.logController updateLog:self.logDetail.text];
}

- (void)refreshBuild{if(self.busy&&!self.engine.hasBuilt&&(!self.engine.lastBuild.length||![NSFileManager.defaultManager fileExistsAtPath:[self.engine.lastBuild stringByAppendingPathComponent:@"report.json"]])){[self finishBuildWithoutReport];return;}NSString *report=[self.engine.lastBuild stringByAppendingPathComponent:@"report.json"];BOOL done=!self.engine.hasBuilt&&report&&[NSFileManager.defaultManager fileExistsAtPath:report];NSString *status=self.engine.console.text?:@"构建进行中";if(done){NSDictionary *r=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:report] options:0 error:nil];BOOL success=[r[@"success"] boolValue];BOOL finishedBuild=self.busy;if(finishedBuild)[[TMCGitAutomation shared] buildFinished:self.root success:success];self.logTitle.text=success?@"构建成功":@"构建失败 · 查看诊断";self.logIcon.image=[UIImage systemImageNamed:success?@"checkmark.circle.fill":@"xmark.circle.fill"];self.logIcon.tintColor=success?UIColor.systemGreenColor:UIColor.systemRedColor;self.busy=NO;self.logVisible=YES;self.logTitle.textColor=success?UIColor.systemGreenColor:UIColor.systemRedColor;[self updateLogVisibility];[self.timer invalidate];self.timer=nil;self.navigationItem.rightBarButtonItems.firstObject.enabled=YES;[NSUserDefaults.standardUserDefaults setObject:self.engine.lastBuild.lastPathComponent forKey:[@"StudioBuild-" stringByAppendingString:self.root.lastPathComponent]];NSArray *diagnostics=[self diagnosticItems];TMCRecordRebuildDiagnostics(self.root,self.engine.lastBuild,diagnostics);NSDictionary *first=nil;for(NSDictionary *d in diagnostics)if([d[@"severity"] containsString:@"error"]){first=d;break;}self.logDetail.text=success?[NSString stringWithFormat:@"%@ 个源码 · %lu 条诊断 · 运行待验证",r[@"sourceCount"]?:@"—",(unsigned long)diagnostics.count]:first[@"message"]?:@"构建失败，点击查看原因";[self loadFileDiagnostics];[self highlight];}else{self.logTitle.text=@"正在本机编译";self.logIcon.image=[UIImage systemImageNamed:@"gearshape.2"];self.logIcon.tintColor=Gold();NSArray *lines=[status componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];NSString *last=@"正在准备工具链…";for(NSString *line in lines)if(line.length)last=line;self.logDetail.text=last;}if(self.logView){NSString *p=[self.engine.lastBuild stringByAppendingPathComponent:@"build.log"];[self.logController updateLog:[NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil]?:status];}}
- (void)logDiagnostics{[self dismissViewControllerAnimated:YES completion:^{[self diagnostics];}];}
- (void)logResults{self.logView=nil;[self dismissViewControllerAnimated:YES completion:^{[self viewBuildResults];}];}
- (void)logShare{NSString *path=[self.engine.lastBuild stringByAppendingPathComponent:@"build.log"];NSData *data=path?[NSData dataWithContentsOfFile:path]:nil;if(!data.length){Message(self.presentedViewController?:self,@"暂无日志",@"请先运行一次构建。");return;}NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];[NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];NSString *copy=[dir stringByAppendingPathComponent:@"build.log"];NSError *error=nil;if(![data writeToFile:copy options:NSDataWritingAtomic error:&error]){Message(self.presentedViewController?:self,@"日志导出失败",error.localizedDescription);return;}UIViewController *presenter=self.presentedViewController?:self;UIActivityViewController *share=[[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:copy]] applicationActivities:nil];share.popoverPresentationController.sourceView=presenter.view;share.popoverPresentationController.sourceRect=CGRectMake(presenter.view.bounds.size.width/2,40,1,1);[presenter presentViewController:share animated:YES completion:nil];}
- (void)logs{[self endEditing];StudioText *v=[StudioText new];v.logMode=YES;v.title=self.busy?@"实时构建日志":@"构建日志";NSString *saved=[NSUserDefaults.standardUserDefaults stringForKey:[@"StudioBuild-" stringByAppendingString:self.root.lastPathComponent]];if(!self.engine.lastBuild&&saved)self.engine.lastBuild=[Docs() stringByAppendingPathComponent:saved];v.content=(self.engine.lastBuild?[NSString stringWithContentsOfFile:[self.engine.lastBuild stringByAppendingPathComponent:@"build.log"] encoding:NSUTF8StringEncoding error:nil]:nil)?:@"准备就绪。构建后可在这里查看和分享日志。产物请从“查看构建结果”导出。";v.navigationItem.leftBarButtonItems=@[[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"exclamationmark.bubble"] style:UIBarButtonItemStylePlain target:self action:@selector(logDiagnostics)],[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"] style:UIBarButtonItemStylePlain target:self action:@selector(logShare)]];UINavigationController *nav=[[TMCNavigationController alloc] initWithRootViewController:v];self.logTransition=[TMCLogTransition new];nav.modalPresentationStyle=UIModalPresentationCustom;nav.transitioningDelegate=self.logTransition;[self presentViewController:nav animated:YES completion:^{self.logView=v.text;self.logController=v;UIBarButtonItem *results=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"shippingbox"] style:UIBarButtonItemStylePlain target:self action:@selector(logResults)];results.accessibilityLabel=@"查看构建结果";v.navigationItem.rightBarButtonItems=@[v.navigationItem.rightBarButtonItem,results];v.text.text=@"";[v updateLog:v.content];if(v.text.text.length)[v.text scrollRangeToVisible:NSMakeRange(v.text.text.length-1,1)];}];}
@end

// ---- Dylix v1.1.1 (a5564965, Build255) verbatim excerpt ----
// Source: App/Studio.m lines 591-630 (@implementation StudioRepairPreview).
// Extracted by lane-fix-A (G-13); not edited except this banner.
// Its @interface is already in StudioEditor.h:67. Dependencies provided
// elsewhere in this file / tree: TMCEnableLinksInView, Label, ApplyTheme,
// Message, MarkSaved, TMCGitLease, TMCGitPreferences, TMCGitService.
// STILL MISSING in the new tree (see lane-fix-a-report.md): the
// compatibility-plan engine TMCSelectedCompatibilityPlan /
// TMCRecordRepairContext / TMCApplyCompatibilityPlan (orig
// App/CompatibilityRepair.h/.m, App/ root — not copied by this lane).
@implementation StudioRepairPreview
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];TMCEnableLinksInView(self.view);}
- (UIView *)diffBlock:(NSString *)source added:(BOOL)added {
 UIColor *color=added?[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){return traits.userInterfaceStyle==UIUserInterfaceStyleDark?[UIColor colorWithRed:.40 green:.88 blue:.57 alpha:1]:[UIColor colorWithRed:.10 green:.42 blue:.23 alpha:1];}]:[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){return traits.userInterfaceStyle==UIUserInterfaceStyleDark?[UIColor colorWithRed:1 green:.53 blue:.54 alpha:1]:[UIColor colorWithRed:.68 green:.16 blue:.20 alpha:1];}];
 UILabel *caption=Label(added?@"＋ 修改后":@"− 修改前",12,YES);caption.textColor=color;
 UILabel *code=Label(source.length?source:(added?@"（无新增内容）":@"（此处新增，无原内容）"),13,NO);code.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];code.numberOfLines=0;code.textColor=color;code.lineBreakMode=NSLineBreakByCharWrapping;code.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",added?@"修改后":@"修改前",code.text];
 UIStackView *block=[[UIStackView alloc] initWithArrangedSubviews:@[caption,code]];block.axis=UILayoutConstraintAxisVertical;block.spacing=8;block.layoutMargins=UIEdgeInsetsMake(12,12,12,12);block.layoutMarginsRelativeArrangement=YES;block.backgroundColor=[color colorWithAlphaComponent:.09];block.layer.cornerRadius=10;block.layer.borderWidth=1;block.layer.borderColor=[color colorWithAlphaComponent:.18].CGColor;return block;
}
- (void)viewDidLoad {
 [super viewDidLoad];ApplyTheme(self);self.title=@"适配修改预览";self.view.backgroundColor=UIColor.systemBackgroundColor;
 self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"应用修复" style:UIBarButtonItemStyleDone target:self action:@selector(apply)];
 UIScrollView *scroll=[UIScrollView new];scroll.alwaysBounceVertical=YES;scroll.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:scroll];
 self.content=[UIStackView new];self.content.axis=UILayoutConstraintAxisVertical;self.content.spacing=16;self.content.translatesAutoresizingMaskIntoConstraints=NO;[scroll addSubview:self.content];
 self.selected=[NSMutableSet new];self.editChoices=[NSMutableArray new];for(NSDictionary *entry in self.plan)for(NSDictionary *edit in entry[@"edits"])[self.selected addObject:edit[@"id"]];
 [self renderChanges];
 [NSLayoutConstraint activateConstraints:@[[scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],[self.content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],[self.content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],[self.content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],[self.content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],[self.content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32]]];
}
- (void)toggleChange:(UIButton *)sender{NSDictionary *edit=self.editChoices[sender.tag];NSString *identifier=edit[@"id"];if([self.selected containsObject:identifier])[self.selected removeObject:identifier];else[self.selected addObject:identifier];[sender setImage:[UIImage systemImageNamed:[self.selected containsObject:identifier]?@"checkmark.circle.fill":@"circle"] forState:UIControlStateNormal];self.navigationItem.rightBarButtonItem.enabled=self.selected.count>0;}
- (void)renderChanges {
 UIStackView *content=self.content;
 UILabel *summary=Label([NSString stringWithFormat:@"可修复 · %lu 个文件",(unsigned long)self.plan.count],15,YES);[content addArrangedSubview:summary];
 UILabel *help=Label(@"逐项勾选后应用。红色为原内容，绿色为修改后内容。修改前保存备份；修复后请重新构建验证。",12,NO);help.numberOfLines=0;help.textColor=UIColor.secondaryLabelColor;[content addArrangedSubview:help];
 for(NSDictionary *entry in self.plan){
  UIStackView *file=[UIStackView new];file.axis=UILayoutConstraintAxisVertical;file.spacing=12;file.layoutMargins=UIEdgeInsetsMake(14,12,14,12);file.layoutMarginsRelativeArrangement=YES;file.backgroundColor=UIColor.secondarySystemBackgroundColor;file.layer.cornerRadius=14;
  BOOL config=[entry[@"file"] isEqual:@"MobileCompiler.json"];UILabel *name=Label([NSString stringWithFormat:@"%@ · %@",config?@"项目配置修改":@"源码修改",entry[@"file"]],14,YES);name.numberOfLines=0;name.lineBreakMode=NSLineBreakByCharWrapping;[file addArrangedSubview:name];
  for(NSDictionary *edit in entry[@"edits"]){
   UIButton *choose=[UIButton buttonWithType:UIButtonTypeSystem];choose.tag=self.editChoices.count;[self.editChoices addObject:edit];[choose setImage:[UIImage systemImageNamed:@"checkmark.circle.fill"] forState:UIControlStateNormal];[choose setTitle:[NSString stringWithFormat:@"  %@ · 行 %@ · %@",edit[@"ruleID"],edit[@"line"],edit[@"ruleName"]] forState:UIControlStateNormal];choose.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];choose.titleLabel.numberOfLines=0;choose.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeading;choose.accessibilityLabel=choose.titleLabel.text;[choose.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;[choose addTarget:self action:@selector(toggleChange:) forControlEvents:UIControlEventTouchUpInside];[file addArrangedSubview:choose];
   UILabel *reason=Label(edit[@"reason"],12,NO);reason.numberOfLines=0;reason.textColor=UIColor.secondaryLabelColor;[file addArrangedSubview:reason];
   [file addArrangedSubview:[self diffBlock:edit[@"displayBefore"]?:edit[@"before"] added:NO]];[file addArrangedSubview:[self diffBlock:edit[@"displayAfter"]?:edit[@"after"] added:YES]];
   UILabel *source=Label([NSString stringWithFormat:@"规则来源：\n%@",[edit[@"sources"] componentsJoinedByString:@"\n"]],11,NO);source.numberOfLines=0;source.textColor=UIColor.secondaryLabelColor;source.lineBreakMode=NSLineBreakByCharWrapping;[file addArrangedSubview:source];
  }[content addArrangedSubview:file];
 }
 for(NSDictionary *finding in self.findings){BOOL choice=[finding[@"handling"][@"category"] isEqual:@"choice"];UILabel *advice=Label([NSString stringWithFormat:@"%@ · %@ %@\n%@ · 行 %@\n%@\n验证：%@\n来源：%@",choice?@"需要选择方案":@"仅诊断建议",finding[@"id"],finding[@"name"],finding[@"file"],finding[@"line"],finding[@"explanation"],[finding[@"validation"][@"status"] isEqual:@"verified"]?@"已验证":@"待验证（不自动修改）",[finding[@"sources"] componentsJoinedByString:@"\n"]],12,NO);advice.numberOfLines=0;advice.textColor=UIColor.secondaryLabelColor;advice.lineBreakMode=NSLineBreakByCharWrapping;[content addArrangedSubview:advice];}
 self.navigationItem.rightBarButtonItem.enabled=self.selected.count>0;
}

- (void)cancel{[self dismissViewControllerAnimated:YES completion:nil];}
- (void)apply{NSArray *plan=TMCSelectedCompatibilityPlan(self.plan,self.selected);NSUInteger count=0;for(NSDictionary *entry in plan)count+=[entry[@"edits"] count];if(!count)return;UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"确认应用修复？" message:[NSString stringWithFormat:@"将应用已勾选的 %lu 处修改，涉及 %lu 个文件。应用前保存备份，完成后请重新构建验证。",(unsigned long)count,(unsigned long)plan.count] preferredStyle:UIAlertControllerStyleAlert];[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];[alert addAction:[UIAlertAction actionWithTitle:@"应用修复" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[self applyConfirmed];}]];[self presentViewController:alert animated:YES completion:nil];}
- (void)applyConfirmed{NSArray *selected=TMCSelectedCompatibilityPlan(self.plan,self.selected);void (^apply)(void)=^{TMCGitLease *lease __attribute__((objc_precise_lifetime))=[TMCGitLease tryWrite];if(!lease){Message(self,@"Git 正在处理",@"请稍后重新预览修复。");self.navigationItem.rightBarButtonItem.enabled=YES;return;}NSError *error=nil;if(!TMCRecordRepairContext(self.root,self.diagnostics,self.logText,&error)||!TMCApplyCompatibilityPlan(self.root,selected,&error)){Message(self,@"修复未应用",error.localizedDescription);self.navigationItem.rightBarButtonItem.enabled=YES;return;}MarkSaved(self.root);[self dismissViewControllerAnimated:YES completion:self.completion];};if([[TMCGitPreferences effective:self.root][@"protect"] boolValue]&&[NSFileManager.defaultManager fileExistsAtPath:[self.root stringByAppendingPathComponent:@".git"]]){self.navigationItem.rightBarButtonItem.enabled=NO;dispatch_async(TMCGitService.queue,^{dispatch_sync(dispatch_get_main_queue(),^{TMCGitLease *transaction __attribute__((objc_precise_lifetime))=[TMCGitLease tryWrite];if(!transaction){self.navigationItem.rightBarButtonItem.enabled=YES;Message(self,@"Git 正在处理",@"请稍后重试。");return;}TMCGitService *git=[[TMCGitService alloc] initWithRoot:self.root];NSError *error=nil;NSString *checkpoint=[git checkpoint:@"Before compatibility repair" error:&error];if(!checkpoint){self.navigationItem.rightBarButtonItem.enabled=YES;Message(self,@"修复前检查点未创建",error.localizedDescription);return;}apply();});});}else apply();}
@end

// ---- App/Studio.m:1461-1470 (DXStudioWorkspace / DXStudioWorkspaceState, verbatim) ----
// [merge-v2 stage3b] DXRemoteWorkspace (DylixAI/ObjC/Remote) calls these
// shared Studio adapters for every workspace action, including the
// ai_send runtime bridge and the build monitor. The v1 port brought
// AIWorkspaceTool over (DylixCore/StudioHelpers.inc) but dropped the two
// exported wrappers, leaving them declared (DXRemoteWorkspace.h) with no
// definition anywhere in the tree. They are defined here — the
// StudioEditor translation unit, after its @implementation, mirroring
// Studio.m's layout; the .inc cannot host them because it is included by
// four .m files and a non-static definition there would be duplicated.
// Remote uses these adapters instead of duplicating Studio project/build behavior.
void DXStudioWorkspace(NSMutableDictionary *owner,NSString *tool,NSDictionary *arguments,TFAIResult completion){
 NSCAssert(NSThread.isMainThread,@"Studio workspace adapter runs on main");AIWorkspaceTool(owner,tool,arguments,completion);
}
NSDictionary *DXStudioWorkspaceState(NSMutableDictionary *owner){
 NSCAssert(NSThread.isMainThread,@"Studio build state runs on main");StudioEditor *editor=owner[@"editor"];if(!editor)return @{};
 NSString *log=editor.engine.console.text?:@"";if(log.length>24000)log=[log substringFromIndex:log.length-24000];
 return @{@"busy":@(editor.busy),@"log":log,@"buildID":editor.engine.lastBuild.lastPathComponent?:@"",@"result":[editor aiBuildResult]};
}

