// StudioProjectSettings — Dylix editor support class.
//
// Verbatim @interface from Dylix v1.1.1 (a5564965, Build255), App/Studio.m
// lines 656-665. Only the file it lives in is new; the @implementation is in
// the matching .m in this directory.
#import <UIKit/UIKit.h>

@interface StudioProjectSettings : UITableViewController
@property NSString *root;
@property NSMutableArray<UITextField *> *fields;
@property UISwitch *packageSwitch;
@property NSString *filterName;
@property NSArray *acceptedValues;
@property NSDictionary *originalFilter;
@property BOOL ambiguousFilter;
@property(copy) void (^completion)(void);
@end
