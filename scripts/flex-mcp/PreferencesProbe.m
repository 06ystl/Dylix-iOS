// Keychain fixture: persistence/error behavior is tested without accessing real credentials.
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import "FLEXMCPPreferences.h"

static NSString *KeychainFile(void) {
    return [NSString stringWithUTF8String:getenv("FLEX_MCP_TEST_KEYCHAIN")];
}
static void CheckQuery(CFDictionaryRef query) {
    NSCAssert([((__bridge NSDictionary *)query)[(__bridge id)kSecAttrService] isEqual:@"FLEX.MCP.AccessToken.v1"], @"Unexpected keychain query");
}
OSStatus SecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    CheckQuery(query);
    NSData *data = [NSData dataWithContentsOfFile:KeychainFile()];
    if (!data) return errSecItemNotFound;
    if (result) *result = CFBridgingRetain(data);
    return errSecSuccess;
}
static OSStatus WriteToken(CFDictionaryRef attributes) {
    if ([NSFileManager.defaultManager fileExistsAtPath:[KeychainFile() stringByAppendingString:@".denywrite"]]) return errSecInteractionNotAllowed;
    NSData *data = ((__bridge NSDictionary *)attributes)[(__bridge id)kSecValueData];
    return [data writeToFile:KeychainFile() atomically:YES] ? errSecSuccess : errSecIO;
}
OSStatus SecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributes) {
    CheckQuery(query);
    if (![NSFileManager.defaultManager fileExistsAtPath:KeychainFile()]) return errSecItemNotFound;
    return WriteToken(attributes);
}
OSStatus SecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    CheckQuery(attributes);
    return WriteToken(attributes);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *action = [NSString stringWithUTF8String:argv[1]];
        NSString *suite = [NSString stringWithUTF8String:argv[2]];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        if ([action isEqual:@"cleanup"]) {
            [defaults removePersistentDomainForName:suite]; [defaults synchronize]; return 0;
        }
        BOOL saved = YES;
        if ([action isEqual:@"save"]) saved = [FLEXMCPPreferences saveAddress:@"172.20.10.1" port:8788 defaults:defaults];
        if ([action isEqual:@"groups"]) saved = [FLEXMCPPreferences saveToolGroups:@[@"network", @"files"] defaults:defaults];
        if ([action isEqual:@"groups-off"]) saved = [FLEXMCPPreferences saveToolGroups:@[] defaults:defaults];
        NSError *error = nil;
        NSString *token = [action isEqual:@"rotate"] ? [FLEXMCPPreferences refreshAccessToken:&error] : [FLEXMCPPreferences accessToken:&error];
        NSDictionary *result = @{@"listener": [FLEXMCPPreferences listenerFromDefaults:defaults],
                                 @"groups": [FLEXMCPPreferences toolGroupsFromDefaults:defaults] ?: NSNull.null,
                                 @"token": token ?: NSNull.null, @"saved": @(saved), @"error": error ? @(error.code) : NSNull.null};
        NSData *data = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
        puts([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
    }
}
