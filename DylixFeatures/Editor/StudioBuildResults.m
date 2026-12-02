// StudioBuildResults.m — Dylix editor support class.
//
// Verbatim extracts from Dylix v1.1.1 (a5564965, Build255), App/Studio.m.
// DO NOT edit the extracted lines to 'tidy' them; they are byte-identical
// to the originals. Only the file layout is new (interface in the .h).
//
//   - @implementation: App/Studio.m lines 479-511.
//   - static BuildDate: App/Studio.m line 472.
//   - static ApplyTheme: App/Studio.m line 94.
//   - TMCBlankKeyboardDismiss @interface: App/Studio.m lines 86-87
//     (declaration only; @implementation stays in StudioEditor.m).
//   - Studio.m shared statics (Config/Child/Message/...) come from
//     DylixCore/StudioHelpers.inc, as in StudioEditor.m.
#import <UIKit/UIKit.h>
#import "StudioBuildResults.h"
#import "StudioEditor.h"
#import "LinkSupport.h"
#import "GlassSupport.h"
#import "GitService.h"
#include "StudioHelpers.inc"

@interface TMCBlankKeyboardDismiss : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
@end

static NSString *BuildDate(NSDate *date){if(!date)return @"暂无记录";NSDateFormatter *f=[NSDateFormatter new];f.dateFormat=@"yyyy-MM-dd HH:mm:ss";return [f stringFromDate:date];}
static void ApplyTheme(UIViewController *vc) { if(![NSStringFromClass(vc.class) isEqual:@"StudioEditor"]){BOOL installed=NO;for(UIGestureRecognizer *gesture in vc.view.gestureRecognizers)if([gesture.name isEqual:@"TMCBlankKeyboardDismiss"])installed=YES;if(!installed){TMCBlankKeyboardDismiss *handler=[TMCBlankKeyboardDismiss shared];UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:handler action:@selector(tap:)];tap.name=@"TMCBlankKeyboardDismiss";tap.delegate=handler;tap.cancelsTouchesInView=NO;[vc.view addGestureRecognizer:tap];}}NSInteger t=[NSUserDefaults.standardUserDefaults integerForKey:@"StudioTheme"]; UIUserInterfaceStyle style=t==1?UIUserInterfaceStyleDark:t==2?UIUserInterfaceStyleLight:UIUserInterfaceStyleUnspecified;vc.view.window.overrideUserInterfaceStyle=style;if(vc.overrideUserInterfaceStyle!=style)vc.overrideUserInterfaceStyle=style;if(vc.navigationController.overrideUserInterfaceStyle!=style)vc.navigationController.overrideUserInterfaceStyle=style; }
@implementation StudioBuildResults
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];TMCEnableLinksInView(self.view);}
- (void)viewDidLoad{[super viewDidLoad];ApplyTheme(self);self.title=@"构建结果";self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=78;self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"] style:UIBarButtonItemStylePlain target:self action:@selector(shareAll)];[self reloadResults];}
- (void)reloadResults{
 NSMutableArray *files=[NSMutableArray new];NSFileManager *fm=NSFileManager.defaultManager;
 if(self.directory){NSDirectoryEnumerator *enumerator=[fm enumeratorAtPath:self.directory];for(NSString *name in enumerator){if([name.lastPathComponent hasPrefix:@"."]){[enumerator skipDescendants];continue;}if([name.pathExtension.lowercaseString isEqual:@"o"])continue;NSString *path=Child(self.directory,name);NSDictionary *a=path?[fm attributesOfItemAtPath:path error:nil]:nil;if(![a[NSFileType] isEqual:NSFileTypeRegular]){if([a[NSFileType] isEqual:NSFileTypeSymbolicLink])[enumerator skipDescendants];continue;}[files addObject:@{@"name":name,@"bytes":a[NSFileSize]?:@0,@"date":a[NSFileModificationDate]?:NSDate.distantPast}];}}
 [files sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){NSArray *types=@[@"dylib",@"deb"];NSUInteger left=[types indexOfObject:[a[@"name"] pathExtension].lowercaseString],right=[types indexOfObject:[b[@"name"] pathExtension].lowercaseString];if(left!=right)return left<right?NSOrderedAscending:NSOrderedDescending;return [a[@"name"] localizedStandardCompare:b[@"name"]];}];self.files=files;
 NSData *data=self.directory?[NSData dataWithContentsOfFile:[self.directory stringByAppendingPathComponent:@"report.json"]]:nil;id value=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;NSDictionary *report=[value isKindOfClass:NSDictionary.class]?value:nil;
 NSMutableArray *rows=[NSMutableArray arrayWithObjects:@[@"项目",self.projectName?:@"—"],@[@"状态",report?([report[@"success"] boolValue]?@"构建通过 · 运行待验证":@"构建失败，请查看日志和报告"):(files.count?@"构建报告缺失":@"暂无构建结果")],nil];
 NSDictionary *provenance=[report[@"provenance"] isKindOfClass:NSDictionary.class]?report[@"provenance"]:@{};if(provenance.count){[rows addObject:@[@"方案 / 优化",[NSString stringWithFormat:@"%@ · %@",provenance[@"profile"],provenance[@"optimization"]]]];[rows addObject:@[@"编译器 / SDK",[NSString stringWithFormat:@"%@ · %@",provenance[@"compiler"],provenance[@"sdk"]]]];}
 for(NSString *key in @[@"startedAt",@"finishedAt"]){id stamp=report[key];if([stamp isKindOfClass:NSNumber.class])[rows addObject:@[[key isEqual:@"startedAt"]?@"开始时间":@"完成时间",BuildDate([NSDate dateWithTimeIntervalSince1970:[stamp doubleValue]])]];}
 if([report[@"durationSeconds"] isKindOfClass:NSNumber.class])[rows addObject:@[@"构建耗时",[NSString stringWithFormat:@"%.2f 秒",[report[@"durationSeconds"] doubleValue]]]];
 else if(report){NSDictionary *a=[fm attributesOfItemAtPath:[self.directory stringByAppendingPathComponent:@"report.json"] error:nil];[rows addObject:@[@"报告修改时间",BuildDate(a[NSFileModificationDate])]];}
 unsigned long long bytes=0;for(NSDictionary *file in files)bytes+=[file[@"bytes"] unsignedLongLongValue];[rows addObject:@[@"文件合计",[NSString stringWithFormat:@"%lu 个 · %@",(unsigned long)files.count,[NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]]]];self.summary=rows;self.navigationItem.rightBarButtonItem.enabled=files.count>0;[self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return 2;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return section==0?self.summary.count:self.files.count;}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section{return section==0?@"本次构建":@"产物与构建记录";}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section{return section==1?(self.files.count?@"显示产物、日志、报告及修改时间。文本可打开阅读，长按文件可分享；清理构建缓存会同时移除这些结果。":@"完成构建后，这里会列出产物、日志和报告。"):nil;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath{
 UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];cell.textLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightMedium];cell.detailTextLabel.font=[UIFont systemFontOfSize:12];cell.detailTextLabel.numberOfLines=0;
 if(indexPath.section==0){cell.textLabel.text=self.summary[indexPath.row][0];cell.detailTextLabel.text=self.summary[indexPath.row][1];cell.selectionStyle=UITableViewCellSelectionStyleNone;return cell;}
 NSDictionary *file=self.files[indexPath.row];NSString *name=file[@"name"];cell.textLabel.text=name;cell.textLabel.numberOfLines=2;cell.imageView.image=[UIImage systemImageNamed:[@[@"dylib",@"deb",@"o"] containsObject:name.pathExtension]?@"shippingbox":FileSymbol(name)];cell.imageView.tintColor=FileColor(name);NSString *type=name.pathExtension.length?name.pathExtension.uppercaseString:@"配置";cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@\n修改于 %@",type,[NSByteCountFormatter stringFromByteCount:[file[@"bytes"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile],BuildDate(file[@"date"])];cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return cell;
}
- (void)shareFiles:(NSArray<NSDictionary *> *)files anchor:(NSIndexPath *)indexPath{
 NSMutableArray *urls=[NSMutableArray new];for(NSDictionary *file in files){NSString *path=Child(self.directory,file[@"name"]);if(path&&[NSFileManager.defaultManager fileExistsAtPath:path])[urls addObject:[NSURL fileURLWithPath:path]];}if(!urls.count){Message(self,@"文件已移除",@"请重新构建后查看结果。");return;}UIActivityViewController *sheet=[[UIActivityViewController alloc] initWithActivityItems:urls applicationActivities:nil];if(indexPath){UITableViewCell *cell=[self.tableView cellForRowAtIndexPath:indexPath];sheet.popoverPresentationController.sourceView=cell;sheet.popoverPresentationController.sourceRect=cell.bounds;}else sheet.popoverPresentationController.barButtonItem=self.navigationItem.rightBarButtonItem;[self presentViewController:sheet animated:YES completion:nil];
}
- (void)shareAll{[self shareFiles:self.files anchor:nil];}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath{
 [tableView deselectRowAtIndexPath:indexPath animated:YES];if(indexPath.section==0)return;NSDictionary *file=self.files[indexPath.row];NSString *name=file[@"name"],*path=Child(self.directory,name);NSSet *types=[NSSet setWithArray:@[@"log",@"json",@"m",@"mm",@"xm",@"h",@"c",@"cpp",@"plist",@"txt"]];BOOL text=[types containsObject:name.pathExtension.lowercaseString]||[name.lastPathComponent isEqual:@"control"];if(text&&[file[@"bytes"] unsignedLongLongValue]<=2*1024*1024){NSError *error=nil;NSString *content=path?[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&error]:nil;if(content){StudioText *preview=[StudioText new];preview.title=name;preview.content=content;[self presentViewController:[[TMCNavigationController alloc] initWithRootViewController:preview] animated:YES completion:nil];return;}if(error){Message(self,@"读取文件出错",error.localizedDescription);return;}}[self shareFiles:@[file] anchor:indexPath];
}
- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point{if(indexPath.section==0)return nil;NSDictionary *file=self.files[indexPath.row];return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggested){return [UIMenu menuWithTitle:file[@"name"] children:@[[UIAction actionWithTitle:@"分享文件" image:[UIImage systemImageNamed:@"square.and.arrow.up"] identifier:nil handler:^(UIAction *action){[self shareFiles:@[file] anchor:indexPath];}]]];}];}
@end
