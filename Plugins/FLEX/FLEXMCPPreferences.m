#import "FLEXMCPPreferences.h"
#import <Security/Security.h>

static NSString *const ListenerKey = @"FLEX.MCP.Listener.v1";
static NSString *const GroupsKey = @"FLEX.MCP.ToolGroups.v1";

static NSDictionary *TokenQuery(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: @"FLEX.MCP.AccessToken.v1",
             (__bridge id)kSecAttrAccount: NSBundle.mainBundle.bundleIdentifier ?: @"host"};
}

static void StorageError(OSStatus status, NSError **error) {
    if (error) *error = [NSError errorWithDomain:@"FLEX.MCP.Storage" code:status userInfo:@{
        NSLocalizedDescriptionKey: [NSString stringWithFormat:@"访问令牌的钥匙串读写失败（%d），请检查 App 的签名和钥匙串权限。", (int)status]
    }];
}

static NSString *StoreNewToken(NSError **error) {
    NSString *token = NSUUID.UUID.UUIDString;
    NSDictionary *attributes = @{(__bridge id)kSecValueData: [token dataUsingEncoding:NSUTF8StringEncoding],
                                (__bridge id)kSecAttrAccessible: (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly};
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)TokenQuery(), (__bridge CFDictionaryRef)attributes);
    if (status == errSecItemNotFound) {
        NSMutableDictionary *query = [TokenQuery() mutableCopy];
        [query addEntriesFromDictionary:attributes];
        status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
    }
    if (status != errSecSuccess) { StorageError(status, error); return nil; }
    return token;
}

@implementation FLEXMCPPreferences
+ (NSDictionary *)listenerFromDefaults:(NSUserDefaults *)defaults {
    id saved = [defaults objectForKey:ListenerKey];
    if (![saved isKindOfClass:NSDictionary.class] || ![saved[@"address"] isKindOfClass:NSString.class] ||
        ![saved[@"address"] length] || ![saved[@"port"] isKindOfClass:NSNumber.class] ||
        [saved[@"port"] integerValue] < 1024 || [saved[@"port"] integerValue] > 65535) return @{};
    return saved;
}
+ (BOOL)saveAddress:(NSString *)address port:(NSUInteger)port defaults:(NSUserDefaults *)defaults {
    [defaults setObject:@{@"address": address, @"port": @(port)} forKey:ListenerKey];
    return [defaults synchronize];
}
+ (NSArray<NSString *> *)toolGroupsFromDefaults:(NSUserDefaults *)defaults {
    id saved = [defaults objectForKey:GroupsKey];
    if (![saved isKindOfClass:NSArray.class]) return nil;
    for (id group in saved) if (![group isKindOfClass:NSString.class]) return nil;
    return saved;
}
+ (BOOL)saveToolGroups:(NSArray<NSString *> *)groups defaults:(NSUserDefaults *)defaults {
    [defaults setObject:groups forKey:GroupsKey]; return [defaults synchronize];
}
+ (NSString *)accessToken:(NSError **)error {
    NSMutableDictionary *query = [TokenQuery() mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef value = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &value);
    NSData *data = CFBridgingRelease(value);
    if (status == errSecItemNotFound) return StoreNewToken(error);
    if (status != errSecSuccess) { StorageError(status, error); return nil; }
    NSString *token = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!token.length) { StorageError(errSecDecode, error); return nil; }
    return token;
}
+ (NSString *)refreshAccessToken:(NSError **)error { return StoreNewToken(error); }
@end
