#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface FLEXMCPData : NSObject
+ (nullable NSDictionary *)networkBody:(nullable NSData *)body options:(NSDictionary *)options offsetKey:(NSString *)key error:(NSString * _Nullable * _Nullable)error;
// The runtime resolves and checks the sandbox path before calling these readers.
+ (nullable NSDictionary *)readFile:(NSString *)path options:(NSDictionary *)options error:(NSString * _Nullable * _Nullable)error;
+ (nullable NSDictionary *)querySQLite:(NSString *)path options:(NSDictionary *)options error:(NSString * _Nullable * _Nullable)error;
@end
NS_ASSUME_NONNULL_END
