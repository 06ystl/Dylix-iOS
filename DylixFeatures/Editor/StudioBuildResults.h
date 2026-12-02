// StudioBuildResults — Dylix editor support class.
//
// Verbatim @interface from Dylix v1.1.1 (a5564965, Build255), App/Studio.m
// lines 473-478. Only the file it lives in is new; the @implementation is in
// the matching .m in this directory.
#import <UIKit/UIKit.h>

@interface StudioBuildResults : UITableViewController
@property NSString *directory;
@property NSString *projectName;
@property NSArray<NSDictionary *> *files;
@property NSArray<NSArray<NSString *> *> *summary;
@end
