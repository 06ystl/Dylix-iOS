#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString *const TFAIPromptHubBaseURL;
typedef void (^TFHubCompletion)(NSDictionary *_Nullable result, NSError *_Nullable error);
@interface TFAIPromptHubClient : NSObject <NSURLSessionTaskDelegate>
+ (instancetype)shared;
@property(nonatomic, readonly) NSURL *baseURL;
- (instancetype)initWithBaseURL:(NSURL *)url;
- (void)request:(NSString *)method
           path:(NSString *)path
           body:(nullable NSDictionary *)body
     completion:(TFHubCompletion)completion;
- (void)openURL:(TFHubCompletion)completion;
- (void)webCookie:(void (^)(NSHTTPCookie *_Nullable cookie, NSError *_Nullable error))completion;
@end
FOUNDATION_EXPORT BOOL TFAIPromptHubTrustedURL(NSURL *url, NSURL *base);
FOUNDATION_EXPORT BOOL TFAIPromptHubTrustedMessage(WKScriptMessage *message, NSURL *page, NSURL *base);
// Downloaded text is returned as a draft. It is saved by the Minis editor.
FOUNDATION_EXPORT UIViewController *TFAIPromptHubDraftController(void (^imported)(NSString *name, NSString *body));
FOUNDATION_EXPORT void TFAIPromptHubPublishDraft(UIViewController *presenter, NSString *name, NSString *body);
NS_ASSUME_NONNULL_END
