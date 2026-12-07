#import <Foundation/Foundation.h>
#import "FLEXMCPMethodInvoker.h"
#import <limits.h>

@interface FLEXMCPInvocationFixture : NSObject
@property (nonatomic, getter=isReady) BOOL ready;
+ (instancetype)fixture;
- (int)sum:(int)a other:(int)b;
- (unsigned char)echoByte:(unsigned char)value;
- (unsigned long long)maxUnsigned;
- (double)twice:(double)value;
- (id)echo:(id)value;
- (Class)echoClass:(Class)value;
- (SEL)echoSelector:(SEL)value;
- (void *)unsupportedPointer;
- (void)takeBlock:(void (^)(void))block;
- (void)raiseFixture;
@end
@implementation FLEXMCPInvocationFixture
+ (instancetype)fixture { static id fixture; if (!fixture) fixture = [self new]; return fixture; }
- (int)sum:(int)a other:(int)b { return a + b; }
- (unsigned char)echoByte:(unsigned char)value { return value; }
- (unsigned long long)maxUnsigned { return ULLONG_MAX; }
- (double)twice:(double)value { return value * 2; }
- (id)echo:(id)value { return value; }
- (Class)echoClass:(Class)value { return value; }
- (SEL)echoSelector:(SEL)value { return value; }
- (void *)unsupportedPointer { abort(); }
- (void)takeBlock:(void (^)(void))block { abort(); }
- (void)raiseFixture { [NSException raise:@"MCPFixture" format:@"fixture exception"]; }
@end

static NSUInteger checks;
static void Check(BOOL condition, NSString *message) {
    checks++;
    if (!condition) { fprintf(stderr, "%s\n", message.UTF8String); exit(1); }
}

// Execute the adapter's boxed arguments with Foundation, matching FLEX's call contract.
static id FoundationCall(SEL selector, id target, NSArray *arguments, NSError **error) {
    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.selector = selector; invocation.target = target;
    for (NSUInteger i = 0; i < arguments.count; i++) {
        const char *type = [signature getArgumentTypeAtIndex:i + 2];
        id value = arguments[i] == NSNull.null ? nil : arguments[i];
        if (*type == '@' || *type == '#') [invocation setArgument:&value atIndex:i + 2];
        else {
            NSUInteger size = 0; NSGetSizeAndAlignment(type, &size, NULL);
            NSMutableData *buffer = [NSMutableData dataWithLength:size];
            [value getValue:buffer.mutableBytes]; [invocation setArgument:buffer.mutableBytes atIndex:i + 2];
        }
    }
    [invocation retainArguments]; [invocation invoke];
    const char *type = signature.methodReturnType;
    if (*type == 'v') return nil;
    if (*type == '@' || *type == '#') {
        __unsafe_unretained id result = nil; [invocation getReturnValue:&result]; return result;
    }
    NSMutableData *buffer = [NSMutableData dataWithLength:signature.methodReturnLength];
    [invocation getReturnValue:buffer.mutableBytes];
    return [NSValue valueWithBytes:buffer.bytes objCType:type];
}

int main(void) {
    @autoreleasepool {
        FLEXMCPInvocationFixture *fixture = [FLEXMCPInvocationFixture fixture];
        __block NSUInteger calls = 0;
        FLEXMCPMethodInvoker *invoker = [[FLEXMCPMethodInvoker alloc] initWithCall:^id(SEL selector, id target, NSArray *arguments, NSError **error) {
            calls++; return FoundationCall(selector, target, arguments, error);
        } resolver:^id(NSString *identifier) { return [identifier isEqual:@"view.fixture"] ? fixture : nil; }];
        NSString *error = nil;
        NSDictionary *result = [invoker invoke:@{@"class_name": @"FLEXMCPInvocationFixture", @"selector": @"fixture"} selectedObject:nil error:&error];
        NSString *reference = result[@"object"][@"id"];
        Check(reference.length && !error, @"Class factory must return a reusable object ID");
        result = [invoker invoke:@{@"id": reference, @"selector": @"sum:other:", @"arguments": @[@7, @8]} selectedObject:nil error:&error];
        Check([result[@"value"] intValue] == 15, @"Integer ABI conversion failed");
        result = [invoker invoke:@{@"selector": @"setReady:", @"arguments": @[@YES]} selectedObject:fixture error:&error];
        Check(result && fixture.isReady && result[@"value"] == NSNull.null, @"BOOL/void invocation failed");
        result = [invoker invoke:@{@"id": @"view.fixture", @"selector": @"isReady"} selectedObject:nil error:&error];
        Check([result[@"value"] boolValue], @"Discovered object lookup failed");
        result = [invoker invoke:@{@"id": reference, @"selector": @"twice:", @"arguments": @[@1.25]} selectedObject:nil error:&error];
        Check([result[@"value"] doubleValue] == 2.5, @"Double ABI conversion failed");
        result = [invoker invoke:@{@"id": reference, @"selector": @"maxUnsigned"} selectedObject:nil error:&error];
        Check([result[@"value"] unsignedLongLongValue] == ULLONG_MAX, @"Unsigned 64-bit result lost precision");
        result = [invoker invoke:@{@"id": reference, @"selector": @"echoClass:", @"arguments": @[@{@"$class": @"NSString"}]} selectedObject:nil error:&error];
        Check([result[@"value"] isEqual:@"NSString"], @"Class argument/return conversion failed");
        result = [invoker invoke:@{@"id": reference, @"selector": @"echoSelector:", @"arguments": @[@"sum:other:"]} selectedObject:nil error:&error];
        Check([result[@"value"] isEqual:@"sum:other:"], @"SEL conversion failed");
        result = [invoker invoke:@{@"id": reference, @"selector": @"echo:", @"arguments": @[@{@"$ref": reference}]} selectedObject:nil error:&error];
        Check([invoker objectForID:result[@"object"][@"id"]] == fixture, @"Object-reference argument failed");
        result = [invoker invoke:@{@"id": reference, @"selector": @"echo:", @"arguments": @[@{@"items": @[@1, @"text", NSNull.null]}]} selectedObject:nil error:&error];
        Check([result[@"value"][@"items"] count] == 3, @"JSON collection argument failed");
        result = [invoker invoke:@{@"id": reference, @"selector": @"echo:", @"arguments": @[NSNull.null]} selectedObject:nil error:&error];
        Check(result[@"value"] == NSNull.null, @"nil return must be explicit");
        for (NSDictionary *input in @[
            @{@"id": reference, @"selector": @"sum:other:", @"arguments": @[@1]},
            @{@"id": reference, @"selector": @"sum:other:", @"arguments": @[@"bad", @2]},
            @{@"id": reference, @"selector": @"echoByte:", @"arguments": @[@256]},
            @{@"id": reference, @"selector": @"unsupportedPointer"},
            @{@"id": reference, @"selector": @"takeBlock:", @"arguments": @[NSNull.null]},
            @{@"id": reference, @"selector": @"noSuchMethod"},
            @{@"id": reference, @"selector": @"release"},
            @{@"id": reference, @"selector": @"echo:", @"arguments": @[@{@"$ref": @"expired"}]}
        ]) {
            NSUInteger before = calls; error = nil;
            result = [invoker invoke:input selectedObject:nil error:&error];
            Check(!result && error.length && calls == before, @"Invalid input must fail before executing the method");
        }
        error = nil;
        result = [invoker invoke:@{@"id": reference, @"selector": @"raiseFixture"} selectedObject:nil error:&error];
        Check(!result && [error containsString:@"MCPFixture"], @"Method exception must become a tool error");
        Check([invoker releaseObject:reference] && ![invoker objectForID:reference], @"Released handle remained usable");
        [invoker clear];
        Check(![invoker objectForID:@"expired"], @"Unknown handle lookup failed");
        printf("Method invocation adapter: %lu checks passed\n", (unsigned long)checks);
    }
}
