#import <Foundation/Foundation.h>
#define TFShareGroup @"group.com.dylix.app"
NSDictionary *TFIncomingStage(NSURL *url,NSError **error);
NSDictionary *TFIncomingIdentify(NSString *path,NSError **error);
#if __has_include(<UIKit/UIKit.h>)
#import <UIKit/UIKit.h>
NSArray<NSURL *> * _Nonnull TFIncomingPendingURLs(void);
void TFIncomingPresent(UIViewController *host,NSDictionary *record);
UIViewController *TFIncomingHistory(void);
NSArray<NSDictionary<NSString *, id> *> * _Nonnull TFIncomingRecords(void);
UIViewController *TFIncomingImportAnchor(UIViewController *source);
UIViewController *TFIncomingImportPresentation(UIViewController *source);
UIViewController *TFBinaryWorkbench(NSDictionary *entry);
void TFStudioImportReceived(UIViewController *host,NSURL *url,BOOL archive);
void TFStudioReceiveAttachments(UIViewController *host,NSArray *entries,NSDictionary *session);
void TFStudioOpenReceivedProject(UIViewController *host,NSString *root);
#endif
