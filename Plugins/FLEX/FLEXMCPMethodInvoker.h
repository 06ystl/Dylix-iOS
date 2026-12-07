#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// FLEX supplies its existing method-call implementation; this class translates JSON values.
typedef id _Nullable (^FLEXMCPMethodCall)(SEL selector, id target, NSArray *arguments, NSError **error);
@interface FLEXMCPMethodInvoker : NSObject
- (instancetype)initWithCall:(FLEXMCPMethodCall)call resolver:(id _Nullable (^)(NSString *identifier))resolver;
- (nullable id)objectForID:(NSString *)identifier;
- (nullable NSDictionary *)invoke:(NSDictionary *)input selectedObject:(nullable id)selected error:(NSString * _Nullable * _Nullable)error;
- (BOOL)releaseObject:(NSString *)identifier;
- (void)clear;
@end
NS_ASSUME_NONNULL_END
