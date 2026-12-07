// The production bridge runs against one existing test VM and a fake engine ABI.
// JavaScriptCore is a test dependency only; the shipped bridge calls the game's V8.
#import <Foundation/Foundation.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import <pthread.h>
#import <stdbool.h>
#import "FLEXMCPCocosBridge.h"

static NSUInteger Checks, Calls, Frames;
static JSGlobalContextRef Context;
static void *Engine;

static void Check(BOOL condition, NSString *message) {
    Checks++; if (!condition) { fprintf(stderr, "%s\n", message.UTF8String); exit(1); }
}
static NSString *JSString(JSContextRef context, JSValueRef value) {
    JSStringRef string = JSValueToStringCopy(context, value, NULL);
    NSString *result = CFBridgingRelease(JSStringCopyCFString(kCFAllocatorDefault, string));
    JSStringRelease(string); return result;
}
static JSValueRef Reflection(JSContextRef context, JSObjectRef function, JSObjectRef receiver, size_t count, const JSValueRef values[], JSValueRef *exception) {
    Check(count == 4 && [JSString(context, values[0]) isEqual:@"FLEXMCPCocosBridge"] && [JSString(context, values[1]) isEqual:@"complete:payload:"], @"JSB reflection call shape changed");
    [FLEXMCPCocosBridge complete:JSString(context, values[2]) payload:JSString(context, values[3])];
    return JSValueMakeUndefined(context);
}
static JSValueRef Setup(NSString *code) {
    JSStringRef text = JSStringCreateWithCFString((__bridge CFStringRef)code); JSValueRef exception = NULL;
    JSValueRef result = JSEvaluateScript(Context, text, NULL, NULL, 1, &exception); JSStringRelease(text);
    Check(!exception, @"Test VM setup failed"); return result;
}
static bool Evaluate(void *engine, const char *source, ssize_t length, void *ret, const char *filename) {
    Check(engine == Engine && ret == NULL && length == (ssize_t)strlen(source) && !strcmp(filename, "FLEX-MCP.js"), @"Engine eval ABI changed");
    Calls++; JSStringRef text = JSStringCreateWithUTF8CString(source); JSValueRef exception = NULL;
    JSEvaluateScript(Context, text, NULL, NULL, 1, &exception); JSStringRelease(text); return !exception;
}
@interface FLEXMCPCocosFrameFixture : NSObject
- (void)doCaller:(id)displayLink;
@end
@implementation FLEXMCPCocosFrameFixture
- (void)doCaller:(id)displayLink { Frames++; }
@end

static NSDictionary *Run(FLEXMCPCocosFrameFixture *frame, NSString *code, NSString **error) {
    __block BOOL done = NO; __block NSDictionary *answer = nil; __block NSString *failure = nil;
    [FLEXMCPCocosBridge evaluateScript:code completion:^(NSDictionary *result, NSString *message) { answer = result; failure = message; done = YES; }];
    if (frame) [frame doCaller:nil];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:4];
    while (!done && deadline.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    Check(done, @"Bridge did not finish"); if (error) *error = failure; return answer;
}

int main(void) {
    @autoreleasepool {
        [NSRunLoop.mainRunLoop addPort:[NSMachPort port] forMode:NSDefaultRunLoopMode];
        Check(![[FLEXMCPCocosBridge status][@"supported"] boolValue], @"Unknown executable must not use game offsets");
        NSString *error = nil;
        Check(!Run(nil, @"1+1", &error) && error.length, @"Unsupported engine must fail explicitly");
        Context = JSGlobalContextCreate(NULL);
        Setup(@"this.window=this;this.cc={activity:{actID:101,state:2}};this.counter=0;this.jsb={reflection:{}};");
        JSObjectRef reflection = JSValueToObject(Context, Setup(@"jsb.reflection"), NULL);
        JSStringRef name = JSStringCreateWithUTF8CString("callStaticMethod");
        JSObjectSetProperty(Context, reflection, name, JSObjectMakeFunctionWithCallback(Context, name, Reflection), kJSPropertyAttributeNone, NULL); JSStringRelease(name);
        __attribute__((objc_precise_lifetime)) NSMutableData *memory = [NSMutableData dataWithLength:0x1b0]; Engine = memory.mutableBytes;
        pthread_t owner = pthread_self(); void *isolate = (void *)Context; uint8_t valid = 1;
        memcpy((uint8_t *)Engine + 0x180, &owner, sizeof(owner)); memcpy((uint8_t *)Engine + 0x90, &isolate, sizeof(isolate)); memcpy((uint8_t *)Engine + 0x1ac, &valid, 1);
        [FLEXMCPCocosBridge installTestEvaluator:(void *)Evaluate engineSlot:&Engine frameClass:FLEXMCPCocosFrameFixture.class];
        FLEXMCPCocosFrameFixture *frame = [FLEXMCPCocosFrameFixture new]; [frame doCaller:nil];
        Check([[FLEXMCPCocosBridge status][@"available"] boolValue], @"Engine frame readiness not observed");
        NSDictionary *result = Run(frame, @"JSON.stringify(cc.activity)", &error);
        NSDictionary *activity = [NSJSONSerialization JSONObjectWithData:[result[@"value"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        Check([activity[@"actID"] intValue] == 101 && [activity[@"state"] intValue] == 2 && !error, @"Existing game fields were not returned");
        Check([Run(frame, @"counter+=1;counter", &error)[@"value"] isEqual:@"1"] && [Run(frame, @"counter", &error)[@"value"] isEqual:@"1"], @"Evaluation did not share the existing context");
        Check([Run(frame, @"'汉字🙂'", &error)[@"value"] isEqual:@"汉字🙂"], @"Unicode result changed");
        NSString *withNull = Run(frame, @"'a\\u0000b'", &error)[@"value"];
        Check(withNull.length == 3 && [withNull characterAtIndex:1] == 0, @"NUL result was truncated by the native string bridge");
        Check([Run(frame, @"({x:1})", &error)[@"value"] isEqual:@"[object Object]"], @"Return contract must be String(result)");
        Check(!Run(frame, @"throw new Error('fixture boom')", &error) && [error containsString:@"fixture boom"], @"JS exception was not reported");
        Check(!Run(frame, @"throw ''", &error) && error.length, @"Empty JS exception became success");
        Check(!Run(frame, @"Promise.resolve(1)", &error) && [error containsString:@"synchronous"], @"Promise must not be reported as an awaited result");
        Check(!Run(frame, @"'x'.repeat(262145)", &error) && [error containsString:@"262144"], @"Oversized JS result was not rejected");
        NSUInteger before = Calls;
        owner = NULL; memcpy((uint8_t *)Engine + 0x180, &owner, sizeof(owner));
        Check(!Run(frame, @"counter+=100", &error) && Calls == before, @"Wrong-thread engine must not execute");
        owner = pthread_self(); memcpy((uint8_t *)Engine + 0x180, &owner, sizeof(owner));
        __block BOOL cancelled = NO;
        [FLEXMCPCocosBridge evaluateScript:@"counter+=100" completion:^(NSDictionary *answer, NSString *failure) { cancelled = failure.length > 0; }];
        [FLEXMCPCocosBridge cancel]; [frame doCaller:nil];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
        Check(cancelled && Calls == before, @"Cancelled queued JS executed later");
        Check(!Run(nil, @"counter+=100", &error) && [error containsString:@"3 秒"], @"Missing frame timeout did not finish");
        [frame doCaller:nil]; Check(Calls == before, @"Timed-out JS executed on a later frame");
        Setup(@"jsb.reflection=null");
        Check(!Run(frame, @"counter+=100", &error) && [JSString(Context, Setup(@"counter")) isEqual:@"1"], @"Missing reflection bridge executed user code");
        Check(Frames > 0, @"Original game frame was not preserved");
        [FLEXMCPCocosBridge cancel]; Engine = NULL; JSGlobalContextRelease(Context);
        printf("Cocos bridge: %lu checks passed\n", (unsigned long)Checks);
    }
}
