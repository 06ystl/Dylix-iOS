// StudioOptimizationPicker.m — Dylix editor support class.
//
// Verbatim extracts from Dylix v1.1.1 (a5564965, Build255), App/Studio.m.
// DO NOT edit the extracted lines to 'tidy' them; they are byte-identical
// to the originals. Only the file layout is new (interface in the .h).
//
//   - @implementation: App/Studio.m lines 353-381.
//   - static ApplyTheme: App/Studio.m line 94.
//   - static OptimizationLevels: App/Studio.m line 339.
//   - static GlobalOptimization: App/Studio.m line 340.
//   - static OptimizationPresets: App/Studio.m line 341.
//   - static OptimizationAdvanced: App/Studio.m line 342.
//   - static OptimizationPreset: App/Studio.m line 343.
//   - static OptimizationName: App/Studio.m line 344.
//   - TMCBlankKeyboardDismiss @interface: App/Studio.m lines 86-87
//     (declaration only; @implementation stays in StudioEditor.m).
#import <UIKit/UIKit.h>
#import "StudioOptimizationPicker.h"

@interface TMCBlankKeyboardDismiss : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
@end

static void ApplyTheme(UIViewController *vc) { if(![NSStringFromClass(vc.class) isEqual:@"StudioEditor"]){BOOL installed=NO;for(UIGestureRecognizer *gesture in vc.view.gestureRecognizers)if([gesture.name isEqual:@"TMCBlankKeyboardDismiss"])installed=YES;if(!installed){TMCBlankKeyboardDismiss *handler=[TMCBlankKeyboardDismiss shared];UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:handler action:@selector(tap:)];tap.name=@"TMCBlankKeyboardDismiss";tap.delegate=handler;tap.cancelsTouchesInView=NO;[vc.view addGestureRecognizer:tap];}}NSInteger t=[NSUserDefaults.standardUserDefaults integerForKey:@"StudioTheme"]; UIUserInterfaceStyle style=t==1?UIUserInterfaceStyleDark:t==2?UIUserInterfaceStyleLight:UIUserInterfaceStyleUnspecified;vc.view.window.overrideUserInterfaceStyle=style;if(vc.overrideUserInterfaceStyle!=style)vc.overrideUserInterfaceStyle=style;if(vc.navigationController.overrideUserInterfaceStyle!=style)vc.navigationController.overrideUserInterfaceStyle=style; }
static NSArray<NSString *> *OptimizationLevels(void){return @[@"debug",@"release-size",@"release-speed",@"-O0",@"-O1",@"-O2",@"-O3",@"-Os",@"-Oz"];}
static NSString *GlobalOptimization(void){NSString *value=[NSUserDefaults.standardUserDefaults stringForKey:@"StudioOptimization"];return [OptimizationLevels() containsObject:value]?value:@"release-speed";}
static NSArray<NSString *> *OptimizationPresets(void){return @[@"release-speed",@"release-size",@"debug"];}
static NSArray<NSString *> *OptimizationAdvanced(void){return @[@"-O1",@"-O3",@"-Oz"];}
static NSString *OptimizationPreset(NSString *value){return @{@"-O0":@"debug",@"-O2":@"release-speed",@"-Os":@"release-size"}[value]?:value;}
static NSString *OptimizationName(NSString *value){return @{@"release-speed":@"默认均衡 · -O2",@"release-size":@"体积优先 · -Os",@"debug":@"调试排错 · -O0",@"-O1":@"基础优化 · -O1",@"-O3":@"激进优化 · -O3",@"-Oz":@"极限体积 · -Oz"}[OptimizationPreset(value)]?:value;}
@implementation StudioOptimizationPicker
- (void)viewDidLoad{[super viewDidLoad];ApplyTheme(self);self.title=@"优化方案";self.advancedExpanded=[OptimizationAdvanced() containsObject:self.selected];self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=76;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table{return self.project?4:3;}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section{if(self.project&&section==0)return 1;NSInteger group=section-(self.project?1:0);return group==0?OptimizationPresets().count:group==2?(self.project?3:2):1+(self.advancedExpanded?OptimizationAdvanced().count:0);}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section{if(self.project&&section==0)return @"配置来源";NSInteger group=section-(self.project?1:0);return group==0?@"常用方案":group==2?@"符号处理":nil;}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section{
 if(self.project&&section==0)return @"未单独指定时，跟随软件设置中的方案。";
 if(section-(self.project?1:0)==2)return @"自动模式下，调试排错（-O0）保留完整符号；其他方案裁剪发布副本，同时保存完整调试副本与离线符号索引。";
 if(section-(self.project?1:0)==0)return self.project?@"选择后自动保存到当前项目。":@"默认使用 -O2；项目单独指定的方案优先。";
 return self.advancedExpanded?@"高级参数按项目实测选择。编译优化与下面的符号处理分别生效。":nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path{
 UITableViewCell *cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];cell.textLabel.numberOfLines=0;cell.detailTextLabel.numberOfLines=0;cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
 if(self.project&&path.section==0){cell.textLabel.text=@"跟随全局";cell.detailTextLabel.text=OptimizationName(GlobalOptimization());cell.imageView.image=[UIImage systemImageNamed:@"arrow.triangle.branch"];cell.accessoryType=!self.selected.length?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;return cell;}
 NSInteger group=path.section-(self.project?1:0);
 if(group==2){NSArray *values=self.project?@[@"",@"auto",@"keep"]:@[@"auto",@"keep"];NSString *value=values[path.row];cell.textLabel.text=!value.length?@"跟随全局":[value isEqual:@"auto"]?@"自动裁剪 · 推荐":@"保留完整符号";cell.detailTextLabel.text=!value.length?([[NSUserDefaults.standardUserDefaults stringForKey:@"StudioSymbolPolicy"] isEqual:@"keep"]?@"当前全局：保留完整符号":@"当前全局：自动裁剪"):[value isEqual:@"auto"]?@"发布产物更小，完整副本另存本机。":@"导出的 dylib 与 deb 使用未裁剪产物。";cell.imageView.image=[UIImage systemImageNamed:[value isEqual:@"auto"]?@"scissors":@"doc.text.magnifyingglass"];cell.accessoryType=[(self.symbolPolicy?:@"") isEqual:value]?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;return cell;}
 if(group==1&&path.row==0){cell.textLabel.text=@"高级选项";cell.detailTextLabel.text=self.advancedExpanded?@"收起其他编译参数":@"-O1、-O3、-Oz";cell.imageView.image=[UIImage systemImageNamed:self.advancedExpanded?@"chevron.up":@"chevron.down"];cell.accessibilityValue=self.advancedExpanded?@"已展开":@"已收起";return cell;}
 NSString *value=group==0?OptimizationPresets()[path.row]:OptimizationAdvanced()[path.row-1];
 NSDictionary *details=@{@"release-speed":@"日常推荐，兼顾运行效率与代码体积。",@"release-size":@"更注重体积，接近 Theos 正式构建的默认级别。",@"debug":@"关闭常规优化，便于定位问题。",@"-O1":@"基础优化，适合功能测试。",@"-O3":@"更激进，可能增大体积，需实测收益。",@"-Oz":@"进一步缩小代码，可能牺牲运行效率。"};
 NSDictionary *icons=@{@"release-speed":@"slider.horizontal.3",@"release-size":@"arrow.down.right.and.arrow.up.left",@"debug":@"ladybug",@"-O1":@"dial.low",@"-O3":@"bolt",@"-Oz":@"arrow.down.to.line"};
 cell.textLabel.text=OptimizationName(value);cell.detailTextLabel.text=details[value];cell.imageView.image=[UIImage systemImageNamed:icons[value]];cell.accessoryType=[OptimizationPreset(self.selected) isEqual:value]?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path{
 [table deselectRowAtIndexPath:path animated:YES];BOOL inherit=self.project&&path.section==0;NSInteger group=path.section-(self.project?1:0);
 if(!inherit&&group==2){NSArray *values=self.project?@[@"",@"auto",@"keep"]:@[@"auto",@"keep"];NSString *value=values[path.row];if(self.symbolCompletion&&!self.symbolCompletion(value))return;self.symbolPolicy=value;[table reloadSections:[NSIndexSet indexSetWithIndex:path.section] withRowAnimation:UITableViewRowAnimationNone];return;}
 if(!inherit&&group==1&&path.row==0){self.advancedExpanded=!self.advancedExpanded;[table reloadSections:[NSIndexSet indexSetWithIndex:path.section] withRowAnimation:UITableViewRowAnimationFade];return;}
 NSString *value=inherit?@"":group==0?OptimizationPresets()[path.row]:OptimizationAdvanced()[path.row-1];if(self.completion)self.completion(value);[self.navigationController popViewControllerAnimated:YES];
}
@end
