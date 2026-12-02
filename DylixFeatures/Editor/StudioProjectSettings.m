// StudioProjectSettings.m — Dylix editor support class.
//
// Verbatim extracts from Dylix v1.1.1 (a5564965, Build255), App/Studio.m.
// DO NOT edit the extracted lines to 'tidy' them; they are byte-identical
// to the originals. Only the file layout is new (interface in the .h).
//
//   - @implementation: App/Studio.m lines 666-698.
//   - static ApplyTheme: App/Studio.m line 94.
//   - static Label: App/Studio.m line 95.
//   - static MarkSaved: App/Studio.m line 101.
//   - static OptimizationLevels: App/Studio.m line 339.
//   - static GlobalOptimization: App/Studio.m line 340.
//   - static OptimizationPresets: App/Studio.m line 341.
//   - static OptimizationAdvanced: App/Studio.m line 342.
//   - static OptimizationPreset: App/Studio.m line 343.
//   - static OptimizationName: App/Studio.m line 344.
//   - TMCBlankKeyboardDismiss @interface: App/Studio.m lines 86-87
//     (declaration only; @implementation stays in StudioEditor.m).
//   - Studio.m shared statics (Config/Child/Message/...) come from
//     DylixCore/StudioHelpers.inc, as in StudioEditor.m.
#import <UIKit/UIKit.h>
#import "StudioProjectSettings.h"
#import "StudioEditor.h"
#import "StudioOptimizationPicker.h"
#import "StudioBuildPreferences.h"
#import "LinkSupport.h"
#import "GlassSupport.h"
#import "OutputNaming.h"
#import "GitPreferences.h"
#import "GitAutomation.h"
#import "GitService.h"
#import "Studio.h"
#import "GitUI.h"
#import "TFAIUsageUI.h"
#import "DXRemoteService.h"
#import "StorageSpace.h"
#import "HelpArticle.h"
#import "TFAIDirectoryRegistry.h"
#import "DXBackup.h"
#import "RuntimeDiagnostics.h"
#import "DylixTerminalPresenter.h"
#import "DXAppUpdate.h"
#import <sys/utsname.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
extern UIViewController *TFAIClassDumpController(void);
extern UIViewController *TFAIOptimizationSettingsController(void);
#include "StudioHelpers.inc"

static NSArray<NSDictionary *> *ThirdPartyComponents(void) {
 static NSArray *items; static dispatch_once_t once; dispatch_once(&once, ^{
  NSString *path=[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"DylixResources/ThirdPartyNotices/components.json"];
  NSData *data=[NSData dataWithContentsOfFile:path]; id parsed=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
  items=[parsed isKindOfClass:NSArray.class]?parsed:@[];
 }); return items;
}
static NSString *RuleCatalogText(void) { return @"兼容规则库尚未接入当前合并版界面。规则来源与清单请查看应用资源 DylixResources/ThirdPartyNotices/RuleLibrary-Sources.txt。"; }

@interface TMCBlankKeyboardDismiss : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
@end

static void ApplyTheme(UIViewController *vc) { if(![NSStringFromClass(vc.class) isEqual:@"StudioEditor"]){BOOL installed=NO;for(UIGestureRecognizer *gesture in vc.view.gestureRecognizers)if([gesture.name isEqual:@"TMCBlankKeyboardDismiss"])installed=YES;if(!installed){TMCBlankKeyboardDismiss *handler=[TMCBlankKeyboardDismiss shared];UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:handler action:@selector(tap:)];tap.name=@"TMCBlankKeyboardDismiss";tap.delegate=handler;tap.cancelsTouchesInView=NO;[vc.view addGestureRecognizer:tap];}}NSInteger t=[NSUserDefaults.standardUserDefaults integerForKey:@"StudioTheme"]; UIUserInterfaceStyle style=t==1?UIUserInterfaceStyleDark:t==2?UIUserInterfaceStyleLight:UIUserInterfaceStyleUnspecified;vc.view.window.overrideUserInterfaceStyle=style;if(vc.overrideUserInterfaceStyle!=style)vc.overrideUserInterfaceStyle=style;if(vc.navigationController.overrideUserInterfaceStyle!=style)vc.navigationController.overrideUserInterfaceStyle=style; }
static UILabel *Label(NSString *t, CGFloat size, BOOL bold) { UILabel *l=[UILabel new]; l.text=t; l.font=[UIFont systemFontOfSize:size weight:bold?UIFontWeightSemibold:UIFontWeightRegular]; l.numberOfLines=0; return l; }
static void MarkSaved(NSString *root) { [[TMCGitAutomation shared] saved:root]; JSONWrite(@{@"lastSaved":@(NSDate.date.timeIntervalSince1970)},[root stringByAppendingPathComponent:@".studio-state.json"],nil); }
static NSArray<NSString *> *OptimizationLevels(void){return @[@"debug",@"release-size",@"release-speed",@"-O0",@"-O1",@"-O2",@"-O3",@"-Os",@"-Oz"];}
static NSString *GlobalOptimization(void){NSString *value=[NSUserDefaults.standardUserDefaults stringForKey:@"StudioOptimization"];return [OptimizationLevels() containsObject:value]?value:@"release-speed";}
static NSArray<NSString *> *OptimizationPresets(void){return @[@"release-speed",@"release-size",@"debug"];}
static NSArray<NSString *> *OptimizationAdvanced(void){return @[@"-O1",@"-O3",@"-Oz"];}
static NSString *OptimizationPreset(NSString *value){return @{@"-O0":@"debug",@"-O2":@"release-speed",@"-Os":@"release-size"}[value]?:value;}
static NSString *OptimizationName(NSString *value){return @{@"release-speed":@"默认均衡 · -O2",@"release-size":@"体积优先 · -Os",@"debug":@"调试排错 · -O0",@"-O1":@"基础优化 · -O1",@"-O3":@"激进优化 · -O3",@"-Oz":@"极限体积 · -Oz"}[OptimizationPreset(value)]?:value;}
@implementation StudioProjectSettings
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path{TMCEnableLinksInView(cell);}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];TMCEnableLinksInView(self.view);}
- (void)viewDidLoad{[super viewDidLoad];ApplyTheme(self);self.title=@"项目设置";NSDictionary *config=Config(self.root);NSString *invalid=ValidateProjectOptions(self.root,NO);if(invalid){config=@{};self.navigationItem.rightBarButtonItem.enabled=NO;dispatch_async(dispatch_get_main_queue(),^{Message(self,@"请先修正工程配置",invalid);});}NSString *control=[NSString stringWithContentsOfFile:[self.root stringByAppendingPathComponent:@"control"] encoding:NSUTF8StringEncoding error:nil]?:@"";NSMutableDictionary *meta=[NSMutableDictionary new];for(NSString *line in [control componentsSeparatedByString:@"\n"]){NSRange colon=[line rangeOfString:@":"];if(colon.location!=NSNotFound)meta[[line substringToIndex:colon.location]]=[[line substringFromIndex:colon.location+1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];}for(NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:self.root error:nil])if([f.pathExtension isEqual:@"plist"]){if(self.filterName){self.filterName=nil;self.ambiguousFilter=YES;break;}self.filterName=f;}
 if(self.filterName){id filter=[NSPropertyListSerialization propertyListWithData:[NSData dataWithContentsOfFile:[self.root stringByAppendingPathComponent:self.filterName]] options:0 format:nil error:nil];if([filter isKindOfClass:NSDictionary.class])self.originalFilter=filter;}
 id filterBody=self.originalFilter[@"Filter"];id bundles=[filterBody isKindOfClass:NSDictionary.class]?filterBody[@"Bundles"]:nil;NSString *target=[bundles isKindOfClass:NSArray.class]?[bundles componentsJoinedByString:@", "]:@"";
 NSArray *values=@[ProjectName(self.root),config[@"productName"]?:@"MobileTweak",meta[@"Package"]?:@"com.example.mobiletweak",meta[@"Version"]?:@"1.0.0",meta[@"Author"]?:@"Developer",meta[@"Description"]?:@"Built on iPhone",target,[OptimizationLevels() containsObject:config[@"optimization"]]?config[@"optimization"]:@"",[config[@"frameworks"] componentsJoinedByString:@", "]?:@"Foundation, UIKit",[config[@"libraries"] componentsJoinedByString:@", "]?:@"",[config[@"includeDirectories"] componentsJoinedByString:@", "]?:@"",[config[@"defines"] componentsJoinedByString:@", "]?:@"",config[@"prefixHeader"]?:@""];
 self.fields=[NSMutableArray new];for(NSString *value in values){UITextField *field=[UITextField new];field.text=value;field.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];field.autocorrectionType=UITextAutocorrectionTypeNo;field.autocapitalizationType=UITextAutocapitalizationTypeNone;field.clearButtonMode=UITextFieldViewModeWhileEditing;[self.fields addObject:field];}self.acceptedValues=[self.fields valueForKey:@"text"];self.packageSwitch=[UISwitch new];self.packageSwitch.on=config[@"package"]?[config[@"package"] boolValue]:YES;

}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return 3;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==0?2:s==1?6:6;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return @[@"工程与产物",@"Debian 包与过滤目标",@"编译选项"][s];}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return s==0?@"工程显示名支持中文；产物名使用英文、数字、点、下划线、加号或短横线。":s==1?@"多个目标 Bundle ID 用英文逗号分隔；其他过滤键保持原值。构建开关、包类型及昵称可进入本项目构建设置；未覆盖的选项跟随全局。":@"列表使用英文逗号分隔。SDK、最低系统版本及包类型在本项目构建设置中选择。高级配置仍可编辑 MobileCompiler.json。";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i{UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];if(i.section==1&&i.row==5){cell.textLabel.text=@"构建包类型与产物昵称";cell.textLabel.font=[UIFont systemFontOfSize:13];cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return cell;}NSInteger index=i.section==0?i.row:i.section==1?i.row+2:i.row+7;NSArray *captions=@[@"项目名称",@"产物名称",@"Package 包标识",@"Version 版本",@"Author 作者",@"Description 描述",@"目标 Bundle ID",@"优化方案",@"Frameworks",@"Libraries",@"头文件目录",@"预处理宏",@"Prefix Header"];
 {cell.textLabel.text=captions[index];cell.textLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightMedium];UILabel *summary=Label([self.fields[index].text length]?(index==7?OptimizationName(self.fields[index].text):self.fields[index].text):index==7?[@"跟随全局 · " stringByAppendingString:OptimizationName(GlobalOptimization())]:@"未设置",12,NO);summary.textColor=UIColor.secondaryLabelColor;summary.numberOfLines=2;summary.lineBreakMode=NSLineBreakByTruncatingTail;UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[Label(captions[index],11,YES),summary]];cell.textLabel.text=nil;stack.axis=UILayoutConstraintAxisVertical;stack.spacing=7;stack.translatesAutoresizingMaskIntoConstraints=NO;[cell.contentView addSubview:stack];[NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],[stack.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16],[stack.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:12],[stack.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-12]]];cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return cell;}
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index{[table deselectRowAtIndexPath:index animated:YES];if(!(index.section==1&&index.row==5)){NSUInteger field=index.section==0?index.row:index.section==1?index.row+2:index.row+7;if(field==7){StudioOptimizationPicker *picker=[[StudioOptimizationPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];picker.project=YES;picker.selected=self.fields[7].text;picker.symbolPolicy=Config(self.root)[@"symbolPolicy"];__weak typeof(self) weak=self;picker.symbolCompletion=^(NSString *value){NSMutableDictionary *config=[Config(weak.root) mutableCopy];if(value.length)config[@"symbolPolicy"]=value;else[config removeObjectForKey:@"symbolPolicy"];NSError *error=nil;if(!JSONWrite(config,[weak.root stringByAppendingPathComponent:@"MobileCompiler.json"],&error)){Message(weak,@"保存失败",error.localizedDescription);return NO;}return YES;};picker.completion=^(NSString *value){weak.fields[7].text=value;[weak saveChanges];[weak.tableView reloadRowsAtIndexPaths:@[index] withRowAnimation:UITableViewRowAnimationNone];};[self.navigationController pushViewController:picker animated:YES];return;}StudioValueEditor *editor=[StudioValueEditor new];editor.title=@[@"项目名称",@"产物名称",@"Package 包标识",@"Version 版本",@"Author 作者",@"Description 描述",@"目标 Bundle ID",@"优化方案",@"Frameworks",@"Libraries",@"头文件目录",@"预处理宏",@"Prefix Header"][field];editor.value=self.fields[field].text;editor.helpText=@"点完成后校验并自动保存；列表可按行填写，或用英文逗号分隔。";__weak typeof(self) weak=self;editor.completion=^(NSString *value){NSString *clean=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];if(field==6||(field>=8&&field<=11))clean=[[clean componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@", "];weak.fields[field].text=clean;[weak saveChanges];[weak.tableView reloadRowsAtIndexPaths:@[index] withRowAnimation:UITableViewRowAnimationNone];};UINavigationController *nav=[[TMCNavigationController alloc] initWithRootViewController:editor];nav.modalPresentationStyle=UIModalPresentationPageSheet;nav.sheetPresentationController.detents=@[UISheetPresentationControllerDetent.mediumDetent,UISheetPresentationControllerDetent.largeDetent];nav.sheetPresentationController.prefersGrabberVisible=YES;[self presentViewController:nav animated:YES completion:nil];return;}if(index.section==1&&index.row==5){StudioBuildPreferences *settings=[[StudioBuildPreferences alloc] initWithStyle:UITableViewStyleInsetGrouped];settings.root=self.root;[self.navigationController pushViewController:settings animated:YES];}}
- (BOOL)persistProject{NSString *invalid=ValidateProject(self.root);if(invalid){Message(self,@"请先修正工程配置",invalid);return NO;}TMCGitLease *lease __attribute__((objc_precise_lifetime))=[TMCGitLease tryWrite];if(!lease){Message(self,@"Git 正在处理",@"请稍后保存项目设置。");return NO;}[self.view endEditing:YES];self.packageSwitch.on=[TMCEffectiveBuildOptions(Config(self.root),NSUserDefaults.standardUserDefaults)[@"package"] boolValue];NSMutableArray *values=[NSMutableArray new];for(UITextField *f in self.fields)[values addObject:[f.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]?:@""];
 NSRegularExpression *binary=[NSRegularExpression regularExpressionWithPattern:@"^[A-Za-z0-9_][A-Za-z0-9_.+\\-]{0,63}$" options:0 error:nil];if(!NameOK(values[0])||![binary numberOfMatchesInString:values[1] options:0 range:NSMakeRange(0,[values[1] length])]){Message(self,@"名称格式有误",@"请检查工程名与产物名。");return NO;}
 for(NSString *v in values)if([v rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound){Message(self,@"字段格式有误",@"请移除字段中的换行或控制字符。");return NO;}
 NSArray *(^list)(NSString *)=^NSArray *(NSString *v){NSMutableArray *result=[NSMutableArray new];for(NSString *part in [v componentsSeparatedByString:@","]){NSString *clean=[part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];if(clean.length)[result addObject:clean];}return result;};
 NSMutableDictionary *c=[Config(self.root) mutableCopy];c[@"name"]=values[0];c[@"productName"]=values[1];if([values[7] length]&&![OptimizationLevels() containsObject:values[7]]){Message(self,@"优化级别有误",@"请从优化级别页面选择。");return NO;}if([values[7] length])c[@"optimization"]=values[7];else[c removeObjectForKey:@"optimization"];for(NSUInteger i=0;i<4;i++)c[@[@"frameworks",@"libraries",@"includeDirectories",@"defines"][i]]=list(values[i+8]);if([values[12] length]){if(!Child(self.root,values[12])){Message(self,@"路径有误",@"Prefix Header 应在工程目录内。");return NO;}c[@"prefixHeader"]=values[12];}else[c removeObjectForKey:@"prefixHeader"];
 NSMutableDictionary<NSString *,NSData *> *writes=[NSMutableDictionary new];NSError *error=nil;writes[@"MobileCompiler.json"]=[NSJSONSerialization dataWithJSONObject:c options:NSJSONWritingPrettyPrinted error:&error];
 BOOL hasControl=[NSFileManager.defaultManager fileExistsAtPath:[self.root stringByAppendingPathComponent:@"control"]];
 if(self.packageSwitch.on||hasControl||self.filterName){if(self.ambiguousFilter){Message(self,@"过滤配置不明确",@"工程根目录有多个 plist，请先在文件列表核对并保留唯一过滤 plist 后保存打包设置。");return NO;}NSRegularExpression *pkg=[NSRegularExpression regularExpressionWithPattern:@"^[a-z0-9][a-z0-9+.-]+$" options:0 error:nil];if(![pkg numberOfMatchesInString:values[2] options:0 range:NSMakeRange(0,[values[2] length])]||![values[3] length]||(self.packageSwitch.on&&!list(values[6]).count)){Message(self,@"包信息未完整",@"请填写有效包标识、版本和目标 Bundle ID。");return NO;}
 if(self.packageSwitch.on||hasControl){NSMutableDictionary *updates=[@{@"Package":values[2],@"Name":values[0],@"Version":values[3],@"Author":values[4],@"Description":values[5]} mutableCopy];NSString *old=[NSString stringWithContentsOfFile:[self.root stringByAppendingPathComponent:@"control"] encoding:NSUTF8StringEncoding error:nil];NSMutableArray *lines=[NSMutableArray new];BOOL replacing=NO;for(NSString *line in [old?:@"" componentsSeparatedByString:@"\n"]){if(([line hasPrefix:@" "]||[line hasPrefix:@"\t"])&&replacing)continue;NSRange colon=[line rangeOfString:@":"];NSString *key=colon.location!=NSNotFound?[line substringToIndex:colon.location]:nil;replacing=key&&updates[key];if(replacing){[lines addObject:[NSString stringWithFormat:@"%@: %@",key,updates[key]]];[updates removeObjectForKey:key];}else if(line.length)[lines addObject:line];}for(NSString *key in updates)[lines addObject:[NSString stringWithFormat:@"%@: %@",key,updates[key]]];if(!old.length){[lines addObject:@"Architecture: iphoneos-arm64"];[lines addObject:[@"Maintainer: " stringByAppendingString:values[4]]];[lines addObject:@"Section: Tweaks"];}writes[@"control"]=[[[lines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];}
 if(self.packageSwitch.on||self.filterName){NSMutableDictionary *filter=[self.originalFilter mutableCopy]?:[NSMutableDictionary new];id existing=filter[@"Filter"];NSMutableDictionary *body=[existing isKindOfClass:NSDictionary.class]?[existing mutableCopy]:[NSMutableDictionary new];body[@"Bundles"]=list(values[6]);filter[@"Filter"]=body;NSString *filename=self.filterName?:@"filter.plist";writes[filename]=[NSPropertyListSerialization dataWithPropertyList:filter format:NSPropertyListXMLFormat_v1_0 options:0 error:&error];}}
 if(error){Message(self,@"设置保存失败",error.localizedDescription);return NO;}NSMutableDictionary *backup=[NSMutableDictionary new];NSMutableArray *written=[NSMutableArray new];for(NSString *name in writes){NSString *path=[self.root stringByAppendingPathComponent:name];backup[name]=[NSData dataWithContentsOfFile:path]?:NSNull.null;if(![writes[name] writeToFile:path options:NSDataWritingAtomic error:&error])break;[written addObject:name];}if(error){for(NSString *name in written){NSString *path=[self.root stringByAppendingPathComponent:name];if(backup[name]==NSNull.null)[NSFileManager.defaultManager removeItemAtPath:path error:nil];else[backup[name] writeToFile:path atomically:YES];}Message(self,@"设置保存失败",error.localizedDescription);return NO;}MarkSaved(self.root);if(self.completion)self.completion();return YES;}
- (void)saveChanges{NSArray *before=self.acceptedValues;if([self persistProject]){self.acceptedValues=[self.fields valueForKey:@"text"];self.title=ProjectName(self.root);}else if(before.count==self.fields.count){for(NSUInteger i=0;i<before.count;i++)self.fields[i].text=before[i];[self.tableView reloadData];}}
- (void)commit{[self saveChanges];}

@end

// ============================================================================
// [merge-v2 FIX9] Ported verbatim from Dylix v1.1.4 App/Studio.m lines
// 307-449 (StudioAbout + StudioCrashTools + StudioSettings +
// TMCStudioSettingsController) — this whole section was lost when
// Studio.m was split, leaving TMCStudioSettingsController undefined
// (Archive 19 link error, referenced from TFAIAppActions.o). Three row
// actions are adapted to the merged tree, marked inline: the terminal
// row and the tools row go through DylixTerminalPresenter (v2.1 single
// terminal / Swift tool-install page), and the persona row goes through
// the presenter's personaListController (the Swift persona list has no
// ObjC TFAIPersonaController in the merged tree).
// ============================================================================
@interface StudioAbout : UITableViewController
@end
@implementation StudioAbout
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path{TMCEnableLinksInView(cell);}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];TMCEnableLinksInView(self.view);}
- (void)viewDidLoad{[super viewDidLoad];ApplyTheme(self);self.title=@"关于 Dylix";self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=60;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return 5;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==0?2:s==1?3:s==2?2:s==3?3:ThirdPartyComponents().count;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return @[@"Dylix",@"功能与使用",@"诊断与适配",@"工具链与本机",@"开源组件与许可证"][s];}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return s==4?@"各组件版权归原作者所有。点击查看来源及完整许可证。SDK 与系统框架适用 Apple 条款；此处未将其标为开源组件。":nil;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i{UITableViewCell *c=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.textLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightMedium];c.detailTextLabel.font=[UIFont systemFontOfSize:12];c.detailTextLabel.numberOfLines=0;
 if(i.section==0){c.textLabel.text=@[@"版本",@"作者",@"本机工具链"][i.row];NSDictionary *info=NSBundle.mainBundle.infoDictionary;c.detailTextLabel.text=i.row==0?[NSString stringWithFormat:@"%@（%@）",info[@"CFBundleShortVersionString"],info[@"CFBundleVersion"]]:i.row==1?@"Xuegao":@"Clang / LLD 14 · Perl 5.34.0 · SDK 16.4 / 26.0";c.selectionStyle=i.row==0?UITableViewCellSelectionStyleDefault:UITableViewCellSelectionStyleNone;if(i.row==0){c.detailTextLabel.text=[c.detailTextLabel.text stringByAppendingString:@" · 开源版 · 点击检测更新"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;c.accessibilityIdentifier=@"about.checkUpdate";}}
 else if(i.section==1){c.textLabel.text=@[@"软件功能说明",@"编译与使用说明",@"隐私与本地存储"][i.row];c.detailTextLabel.text=@[@"工程、编辑器、构建与产物",@"支持范围、签名及运行环境",@"离线规则、项目与诊断记录"][i.row];}
 else if(i.section==2){c.textLabel.text=i.row==0?@"编译诊断与兼容适配规则库":@"适配前后诊断记录";c.detailTextLabel.text=i.row==0?@"规则条件、验证状态及来源":@"按项目查看修复前后记录";}
 else if(i.section==3){c.textLabel.text=@[@"Clang / LLD",@"SDK / Perl",@"设备 / 系统"][i.row];struct utsname n;uname(&n);c.detailTextLabel.text=i.row==0?@"14 / 14":i.row==1?@"16.4、26.0 / 5.34.0":[NSString stringWithFormat:@"%s / %@",n.machine,UIDevice.currentDevice.systemVersion];c.selectionStyle=UITableViewCellSelectionStyleNone;}
 else {NSDictionary *component=ThirdPartyComponents()[i.row];c.textLabel.text=component[@"name"];c.detailTextLabel.text=component[@"license"];}
 if(i.section&&i.section!=3)c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
- (void)showText:(NSString *)text title:(NSString *)title{[self.navigationController pushViewController:TMCHelpTextArticle(title,text) animated:YES];}
- (void)historyForProject:(NSString *)root{NSString *folder=[root stringByAppendingPathComponent:@".studio-repair-history"];NSArray *names=[[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil] sortedArrayUsingSelector:@selector(compare:)];NSMutableString *text=[NSMutableString new];for(NSString *name in names)if([name.pathExtension isEqual:@"json"]){NSString *record=[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:name] encoding:NSUTF8StringEncoding error:nil];[text appendFormat:@"%@\n%@\n\n",name,record?:@""];}[self showText:text.length?text:@"本项目暂无适配记录。" title:[NSString stringWithFormat:@"%@ · 适配记录",ProjectName(root)]];}
- (void)chooseHistory{NSMutableArray *projects=[NSMutableArray new];for(NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:Projects() error:nil]){NSString *root=[Projects() stringByAppendingPathComponent:name];if([[NSFileManager.defaultManager contentsOfDirectoryAtPath:[root stringByAppendingPathComponent:@".studio-repair-history"] error:nil] count])[projects addObject:root];}if(!projects.count){Message(self,@"暂无适配记录",@"项目应用修复后会保存原诊断；重新构建完成后追加新诊断。");return;}UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"选择项目" message:nil preferredStyle:UIAlertControllerStyleActionSheet];for(NSString *root in projects)[alert addAction:[UIAlertAction actionWithTitle:ProjectName(root) style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[self historyForProject:root];}]];[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];alert.popoverPresentationController.sourceView=self.view;alert.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,self.view.bounds.size.height/2,1,1);[self presentViewController:alert animated:YES completion:nil];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)i{[t deselectRowAtIndexPath:i animated:YES];
 if(i.section==3)return;if(!i.section){if(i.row==0)DXAppUpdatePresent(self,YES);return;}
 if(i.section==1){NSArray *texts=@[@"Dylix 是在 iPhone 本机工作的插件开发工具。\n\n• 创建、打开与压缩包导入项目，管理最近与本机项目。\n• 文件编辑、语法着色、行号、查找替换、错误位置跳转。\n• Makefile 常用静态配置识别、Objective-C / C / C++ / Objective-C++、多 Logos 源文件构建。\n• 导出 dylib 与 DEB，按项目覆盖全局构建设置，自定义产物名称。\n• 实时构建日志、结果导出、离线诊断与兼容修复。\n• Git 本地暂存、提交、差异、历史、分支合并、版本恢复与撤回。\n• HTTPS 克隆、获取、拉取、推送；冲突逐文件处理；认证令牌存钥匙串。",@"工具链在应用内执行本地编译。支持有根、无根和隐根包布局；包布局与 CPU 架构是两个不同设置。\n\n当前以 arm64 为主要编译目标。复杂 Makefile、真实外部依赖及新语言特性需逐项核对；不包含 Xcode / MonkeyDev 导入器。\n\n产物的签名、安装和宿主加载需要相应工具与运行环境。",@"规则匹配与兼容修复离线运行，不连接 AI 或云端。AI 助手连接你配置的模型服务；明确选择的上下文和工具读取结果会发送给该服务，源码修改须经本机审批。\n\n项目、日志、备份及适配历史保存在本机应用目录。分享仅在你主动操作时导出。\n\nGit 本地操作离线执行；克隆、获取、拉取、推送按你指定的远程仓库联网。用户名和访问令牌保存在设备钥匙串，不写入源码或仓库地址。Git 远程传输当前支持 HTTPS，不包含 SSH、Git LFS 下载和子模块递归克隆。删除项目时，其项目内备份及适配历史也随之删除。"];
 [self showText:texts[i.row] title:@[@"软件功能说明",@"编译与使用说明",@"隐私与本地存储"][i.row]];
 }else if(i.section==2){if(i.row==0)[self showText:RuleCatalogText() title:@"编译诊断与兼容适配规则库"];else[self chooseHistory];}
 else {NSDictionary *component=ThirdPartyComponents()[i.row];NSString *path=[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:[@"ThirdPartyNotices" stringByAppendingPathComponent:component[@"file"]]];NSString *license=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];[self showText:[NSString stringWithFormat:@"%@\n许可：%@\n来源：%@\n\n%@",component[@"name"],component[@"license"],component[@"source"],license?:@"许可文本读取失败，请查看组件来源。"] title:component[@"name"]];}}
@end


@interface StudioCrashTools : UITableViewController <UIDocumentPickerDelegate>
@end
@implementation StudioCrashTools
- (void)viewDidLoad{[super viewDidLoad];ApplyTheme(self);self.title=@"离线崩溃分析";}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section{return 1;}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section{return @"选择 .ips 分析故障线程；也可先导入对应的 symbols.json，再导入报告。只按相同 UUID 匹配，全部在本机处理。历史构建和不同项目均可分析。";}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path{UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];cell.textLabel.text=@"导入 .ips / 符号档案";cell.imageView.image=[UIImage systemImageNamed:@"waveform.path.ecg"];cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return cell;}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path{[table deselectRowAtIndexPath:path animated:YES];[self importCrash];}
- (void)importCrash{UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];picker.delegate=self;[self presentViewController:picker animated:YES completion:nil];}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls{NSURL *url=urls.firstObject;if(!url)return;[url startAccessingSecurityScopedResource];NSNumber *size=nil;[url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];if(!size||size.unsignedLongLongValue>20*1024*1024){[url stopAccessingSecurityScopedResource];Message(self,@"报告大小有误",@"请选择 20 MB 以内的 .ips 报告或 symbols.json 符号档案。");return;}NSData *data=[NSData dataWithContentsOfURL:url];[url stopAccessingSecurityScopedResource];dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{id value=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;NSString *result=nil;if([value isKindOfClass:NSDictionary.class]&&[value[@"schema"] isEqual:@1]&&[value[@"images"] isKindOfClass:NSArray.class]){NSString *dir=[Docs() stringByAppendingPathComponent:[@"Build-ImportedSymbols-" stringByAppendingString:NSUUID.UUID.UUIDString]];NSError *error=nil;BOOL ok=[NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&error]&&[data writeToFile:[dir stringByAppendingPathComponent:@"symbols.json"] options:NSDataWritingAtomic error:&error];result=ok?@"符号档案已导入。再次导入 .ips 可按 UUID 匹配。符号档案仅用于查找，不执行任何内容。":error.localizedDescription;}else result=TFCrashAnalysis(data,Docs());dispatch_async(dispatch_get_main_queue(),^{StudioText *v=[StudioText new];v.title=@"崩溃分析";v.content=result;[self.navigationController pushViewController:v animated:YES];});});}
@end


@interface StudioSettings : UITableViewController
@end
static NSArray *StudioSettingSections(void){return @[
 @{@"title":@"AI 对话",@"rows":@[@[@"ai",@"模型与连接",@"sparkles",@"服务商、模型与能力测试"],@[@"persona",@"人设与提示词",@"person.crop.square",@"本地人设与提示词"],@[@"answer",@"执行与回答",@"slider.horizontal.3",@"回答风格、工具加载与缓存"],@[@"usage",@"用量统计",@"chart.bar",@"按时间、会话与模型查看"]]},
 @{@"title":@"插件开发",@"rows":@[@[@"build",@"默认构建设置",@"hammer",@"SDK、最低系统与产物"],@[@"optimization",@"优化方案",@"speedometer",@""],@[@"git",@"Git 与源代码管理",@"point.3.connected.trianglepath.dotted",@"身份、服务账号与自动存档"],@[@"remote",@"局域网远程",@"network",@"浏览器工作台与本机连接"]]},
 @{@"title":@"终端与逆向",@"rows":@[@[@"terminal",@"终端",@"terminal",@"打开独立 Linux 沙盒"],@[@"tools",@"安装工具",@"shippingbox",@"按需安装、查看状态与卸载"],@[@"headers",@"IPA 头文件导出",@"doc.text.magnifyingglass",@"本机分析与 ZIP 分享"],@[@"crash",@"离线崩溃分析",@"waveform.path.ecg",@"导入 .ips 与符号档案"]]},
 @{@"title":@"数据与工具",@"rows":@[@[@"mounts",@"挂载文件夹",@"externaldrive",@"管理外部文件夹授权"],@[@"backup",@"备份与恢复",@"archivebox",@"项目、会话、附件与软件配置"],@[@"storage",@"存储空间",@"internaldrive",@"查看占用与清理缓存"]]},
 @{@"title":@"外观与编辑器",@"rows":@[@[@"theme",@"界面外观",@"circle.lefthalf.filled",@""],@[@"font",@"代码字号",@"textformat.size",@""],@[@"tabs",@"始终显示底部导航栏",@"rectangle.bottomthird.inset.filled",@""]]},
 @{@"title":@"关于与支持",@"rows":@[@[@"about",@"关于 Dylix",@"info.circle",@"版本更新、使用说明与工具链"],@[@"feedback",@"反馈与建议",@"bubble.left.and.bubble.right",@""],@[@"website",@"官方网站",@"globe",@""],@[@"source",@"项目开源地址",@"chevron.left.forwardslash.chevron.right",@""],@[@"license",@"软件许可证",@"doc.text",@""]]}
 ];}
@implementation StudioSettings
- (NSArray *)rowAt:(NSIndexPath *)i{return StudioSettingSections()[i.section][@"rows"][i.row];}
- (void)viewDidLoad{[super viewDidLoad];self.title=@"设置";ApplyTheme(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=60;}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self.tableView reloadData];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return StudioSettingSections().count;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return [StudioSettingSections()[s][@"rows"] count];}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return StudioSettingSections()[s][@"title"];}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return s==4?@"自动保存始终开启。关闭底部导航栏常驻后，进入内部页面自动隐藏。":nil;}
- (void)tabBarPreferenceChanged:(UISwitch *)sender{[NSUserDefaults.standardUserDefaults setBool:sender.on forKey:@"StudioAlwaysShowTabBar"];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i{
 NSArray *r=[self rowAt:i];NSString *key=r[0];NSUserDefaults *u=NSUserDefaults.standardUserDefaults;
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.textLabel.text=r[1];c.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];c.textLabel.numberOfLines=0;c.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];c.detailTextLabel.textColor=UIColor.secondaryLabelColor;c.detailTextLabel.numberOfLines=0;c.detailTextLabel.text=r[3];c.imageView.image=[UIImage systemImageNamed:r[2]];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;c.accessibilityIdentifier=[@"settings." stringByAppendingString:key];
 if([key isEqual:@"optimization"])c.detailTextLabel.text=OptimizationName(GlobalOptimization());
 if([key isEqual:@"theme"]){NSInteger n=[u integerForKey:@"StudioTheme"];c.detailTextLabel.text=@[@"跟随系统",@"石墨深色",@"纸感浅色"][(n>=0&&n<3)?n:0];}
 if([key isEqual:@"font"])c.detailTextLabel.text=[NSString stringWithFormat:@"%ld pt",(long)([u integerForKey:@"StudioFont"]?:14)];
 if([key isEqual:@"tabs"]){UISwitch *v=[UISwitch new];v.on=[u boolForKey:@"StudioAlwaysShowTabBar"];v.accessibilityLabel=r[1];v.accessibilityIdentifier=@"studio.alwaysShowTabBar";[v addTarget:self action:@selector(tabBarPreferenceChanged:) forControlEvents:UIControlEventValueChanged];c.accessoryView=v;c.accessoryType=UITableViewCellAccessoryNone;c.selectionStyle=UITableViewCellSelectionStyleNone;}
 return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)i{
 [t deselectRowAtIndexPath:i animated:YES];NSString *key=[self rowAt:i][0];UIViewController *page=nil;
 if([key isEqual:@"feedback"]){[UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://github.com/yangokok886/Dylix-iOS/issues"] options:@{} completionHandler:nil];return;}
 NSDictionary *links=@{@"telegram":@"https://t.me/xxuegao6",@"website":@"https://dylib.cn",@"source":@"https://github.com/yangokok886/Dylix-iOS"};
 if(links[key]){[UIApplication.sharedApplication openURL:[NSURL URLWithString:links[key]] options:@{} completionHandler:^(BOOL ok){if(!ok)dispatch_async(dispatch_get_main_queue(),^{Message(self,@"打开失败",@"请检查浏览器设置后重试。");});}];return;}
 if([key isEqual:@"license"]){NSString *file=[NSBundle.mainBundle pathForResource:@"Dylix-LICENSE" ofType:@"txt"];page=TMCHelpTextArticle(@"软件许可证",[NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:nil]?:@"GPL-3.0-or-later；请查看项目开源地址。");[self.navigationController pushViewController:page animated:YES];return;}

 if([key isEqual:@"ai"])page=TFAISettingsController(nil);
 else if([key isEqual:@"persona"])page=[DylixTerminalPresenter personaListController];
 else if([key isEqual:@"answer"])page=TFAIOptimizationSettingsController();
 else if([key isEqual:@"usage"])page=TFAIUsageController(nil,nil);
 else if([key isEqual:@"build"])page=[[StudioBuildPreferences alloc]initWithStyle:UITableViewStyleInsetGrouped];
 else if([key isEqual:@"git"])page=TMCGitSettingsController(nil);
 else if([key isEqual:@"remote"])page=DXRemoteSettingsController();
 else if([key isEqual:@"terminal"])page=[DylixTerminalPresenter terminalControllerWithSessionID:nil projectRoot:nil initCommand:nil];
 else if([key isEqual:@"tools"])page=[DylixTerminalPresenter toolInstallController];
 else if([key isEqual:@"headers"])page=TFAIClassDumpController();
 else if([key isEqual:@"crash"])page=[[StudioCrashTools alloc]initWithStyle:UITableViewStyleInsetGrouped];
 else if([key isEqual:@"mounts"])page=TFAIDirectoryRegistryController(nil);
 else if([key isEqual:@"backup"])page=DXBackupController();
 else if([key isEqual:@"storage"])page=TMCStorageController();
 else if([key isEqual:@"about"])page=[[StudioAbout alloc]initWithStyle:UITableViewStyleInsetGrouped];
 else if([key isEqual:@"optimization"]){StudioOptimizationPicker *picker=[[StudioOptimizationPicker alloc]initWithStyle:UITableViewStyleInsetGrouped];picker.selected=GlobalOptimization();picker.symbolPolicy=[NSUserDefaults.standardUserDefaults stringForKey:@"StudioSymbolPolicy"]?:@"auto";picker.symbolCompletion=^(NSString *value){[NSUserDefaults.standardUserDefaults setObject:value forKey:@"StudioSymbolPolicy"];return YES;};__weak typeof(self) weak=self;picker.completion=^(NSString *value){[NSUserDefaults.standardUserDefaults setObject:value forKey:@"StudioOptimization"];[weak.tableView reloadData];};page=picker;}
 if(page){[self.navigationController pushViewController:page animated:YES];return;}
 NSArray *choices=nil;NSString *preference=nil;if([key isEqual:@"theme"]){choices=@[@"跟随系统",@"石墨深色",@"纸感浅色"];preference=@"StudioTheme";}else if([key isEqual:@"font"]){choices=@[@"12",@"14",@"16",@"18",@"20"];preference=@"StudioFont";}if(!choices)return;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"选择偏好" message:nil preferredStyle:UIAlertControllerStyleActionSheet];for(NSUInteger n=0;n<choices.count;n++){NSString *value=choices[n];[a addAction:[UIAlertAction actionWithTitle:value style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[NSUserDefaults.standardUserDefaults setInteger:[preference isEqual:@"StudioTheme"]?n:value.integerValue forKey:preference];ApplyTheme(self);[self.tableView reloadData];}]];}[a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];a.popoverPresentationController.sourceView=[t cellForRowAtIndexPath:i];a.popoverPresentationController.sourceRect=[t cellForRowAtIndexPath:i].bounds;[self presentViewController:a animated:YES completion:nil];
}

@end
UIViewController *TMCStudioSettingsController(void){return [[StudioSettings alloc]initWithStyle:UITableViewStyleInsetGrouped];}
