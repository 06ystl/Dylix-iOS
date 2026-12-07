#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface FLEXMCPPreferences : NSObject
+ (NSDictionary *)listenerFromDefaults:(NSUserDefaults *)defaults;
+ (BOOL)saveAddress:(NSString *)address port:(NSUInteger)port defaults:(NSUserDefaults *)defaults;
+ (nullable NSArray<NSString *> *)toolGroupsFromDefaults:(NSUserDefaults *)defaults;
+ (BOOL)saveToolGroups:(NSArray<NSString *> *)groups defaults:(NSUserDefaults *)defaults;
+ (nullable NSString *)accessToken:(NSError **)error;
+ (nullable NSString *)refreshAccessToken:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
