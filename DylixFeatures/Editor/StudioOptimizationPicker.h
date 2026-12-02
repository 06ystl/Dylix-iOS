// StudioOptimizationPicker — Dylix editor support class.
//
// Verbatim @interface from Dylix v1.1.1 (a5564965, Build255), App/Studio.m
// lines 345-352. Only the file it lives in is new; the @implementation is in
// the matching .m in this directory.
#import <UIKit/UIKit.h>

@interface StudioOptimizationPicker : UITableViewController
@property NSString *selected;
@property BOOL project;
@property BOOL advancedExpanded;
@property NSString *symbolPolicy;
@property(copy) BOOL(^symbolCompletion)(NSString *value);
@property(copy) void (^completion)(NSString *value);
@end
