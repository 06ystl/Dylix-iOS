#import <Foundation/Foundation.h>
#import "FLEXMCPServer.h"

NS_ASSUME_NONNULL_BEGIN
@interface FLEXMCPCocosBridge : NSObject
+ (NSDictionary *)status;
+ (void)evaluateScript:(NSString *)script completion:(FLEXMCPCompletion)completion;
+ (void)cancel;
// Called by the existing Cocos JSB reflection bridge, with a JSON string payload.
+ (void)complete:(NSString *)ticket payload:(NSString *)payload;
#if defined(FLEX_MCP_COCOS_TESTING)
+ (void)installTestEvaluator:(void *)evaluator engineSlot:(void * _Nullable * _Nonnull)slot frameClass:(Class)frameClass;
#endif
@end
NS_ASSUME_NONNULL_END
