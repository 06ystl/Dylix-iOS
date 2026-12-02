// StudioBuildPreferences — Dylix editor support class.
//
// Verbatim @interface from Dylix v1.1.1 (a5564965, Build255), App/Studio.m
// lines 207-220. Only the file it lives in is new; the @implementation is in
// the matching .m in this directory.
#import <UIKit/UIKit.h>

@interface StudioBuildPreferences : UITableViewController
@property NSString *root;
@property BOOL exportDylib;
@property BOOL exportDeb;
@property BOOL inheritOutput;
@property BOOL inheritSchemes;
@property NSArray<UISwitch *> *schemeSwitches;
@property NSArray<UITextField *> *patterns;
@property NSArray<UILabel *> *previews;
@property NSDictionary *original;
@property NSDate *previewDate;
@property NSMutableDictionary<NSIndexPath *, UITableViewCell *> *settingCells;
@property NSDictionary *acceptedState;
@end
