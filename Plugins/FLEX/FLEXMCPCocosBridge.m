#import "FLEXMCPCocosBridge.h"
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach/machine.h>
#import <pthread.h>
#import <stdbool.h>

// Verified against Hanfeng HXSG OL 2.8.5, Creator 2.4.13 / V8 8.0.426.16.
// No se::Value or V8 C++ layout crosses the call: ret is always NULL.
typedef bool (*CocosEvaluate)(void *engine, const char *source, ssize_t length, void *ret, const char *filename);
static const uint8_t SupportedUUID[16] = {0x20,0xa3,0x84,0x2b,0x5f,0x40,0x39,0x5e,0x8d,0xe6,0x87,0xbf,0xef,0xe7,0x0a,0x11};
static const uintptr_t EvalRVA = 0x21ffd8, InstanceRVA = 0xee5d30, FrameRVA = 0x198748;
static const NSUInteger ThreadOffset = 0x180, IsolateOffset = 0x90, ValidOffset = 0x1ac;

@interface FLEXMCPCocosJob : NSObject
@property (nonatomic, copy) NSString *ticket;
@property (nonatomic, copy) NSString *script;
@property (nonatomic, copy) NSString *value;
@property (nonatomic, copy) NSString *error;
@property BOOL replied;
@property BOOL cancelled;
@property (copy) FLEXMCPCompletion completion;
@end
@implementation FLEXMCPCocosJob
@end

static BOOL Configured, Supported, HookInstalled, LastReady;
static NSString *Reason, *ImageUUID;
static CocosEvaluate Evaluate;
static void **InstanceSlot;
static IMP OriginalFrame;
static CFTimeInterval LastFrame;
static FLEXMCPCocosJob *Pending, *Active;

static void Finish(FLEXMCPCocosJob *job, NSDictionary *result, NSString *error) {
    dispatch_async(dispatch_get_main_queue(), ^{ job.completion(result, error); });
}

static NSString *Wrapper(FLEXMCPCocosJob *job) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[job.script, job.ticket] options:0 error:nil];
    NSString *arguments = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    arguments = [[arguments stringByReplacingOccurrencesOfString:@"\u2028" withString:@"\\u2028"] stringByReplacingOccurrencesOfString:@"\u2029" withString:@"\\u2029"];
    return [NSString stringWithFormat:
        @"(function(a){if(typeof jsb!=='object'||!jsb.reflection||typeof jsb.reflection.callStaticMethod!=='function')return;"
         "var p;try{var v=(0,eval)(a[0]);if(v&&typeof v.then==='function')throw new Error('Only synchronous results are supported');"
         "p=JSON.stringify({value:String(v)});}catch(e){var m=String(e),s=e&&e.stack?String(e.stack):'';"
         "p=JSON.stringify({error:s&&s.indexOf(m)>=0?s:m+(s?'\\n'+s:'')});}"
         "jsb.reflection.callStaticMethod('FLEXMCPCocosBridge','complete:payload:',a[1],p);})(%@);", arguments];
}

static void DrainFrame(void) {
    void *engine = InstanceSlot ? *InstanceSlot : NULL;
    pthread_t thread = NULL; void *isolate = NULL; uint8_t valid = 0;
    if (engine) {
        memcpy(&thread, (uint8_t *)engine + ThreadOffset, sizeof(thread));
        memcpy(&isolate, (uint8_t *)engine + IsolateOffset, sizeof(isolate));
        memcpy(&valid, (uint8_t *)engine + ValidOffset, sizeof(valid));
    }
    BOOL ready = engine && isolate && valid && thread == pthread_self();
    FLEXMCPCocosJob *job = nil;
    @synchronized(FLEXMCPCocosBridge.class) {
        LastFrame = CFAbsoluteTimeGetCurrent(); LastReady = ready;
        job = Pending; Pending = nil;
        if (job && !job.cancelled) Active = job;
    }
    if (!job) return;
    if (job.cancelled) {
        @synchronized(FLEXMCPCocosBridge.class) { Active = nil; }
        Finish(job, nil, @"JS 求值已取消"); return;
    }
    if (!ready) {
        @synchronized(FLEXMCPCocosBridge.class) { Active = nil; }
        Finish(job, nil, @"游戏 JS 上下文未就绪或线程不匹配；脚本未执行"); return;
    }
    NSString *source = Wrapper(job);
    BOOL success = Evaluate(engine, source.UTF8String, (ssize_t)[source lengthOfBytesUsingEncoding:NSUTF8StringEncoding], NULL, "FLEX-MCP.js");
    @synchronized(FLEXMCPCocosBridge.class) { Active = nil; }
    if (job.cancelled) Finish(job, nil, @"脚本调用已取消；已经开始执行的代码可能产生了副作用");
    else if (!success || !job.replied) Finish(job, nil, @"JS 求值或回传桥未就绪；未收到结果，请先检查 cocos_status");
    else if (job.error) Finish(job, nil, job.error);
    else Finish(job, @{@"executed": @YES, @"value": job.value ?: @"", @"bytes": @([job.value lengthOfBytesUsingEncoding:NSUTF8StringEncoding])}, nil);
}

static void Frame(id target, SEL selector, id displayLink) {
    ((void (*)(id, SEL, id))OriginalFrame)(target, selector, displayLink);
    DrainFrame();
}

static BOOL InstallFrame(Class cls, uintptr_t expected) {
    Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(@"doCaller:")) : NULL;
    if (!method) { Reason = @"未找到已核对的 Cocos MainLoop.doCaller:"; return NO; }
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    IMP current = method_getImplementation(method);
    if (signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, "v") || [signature getArgumentTypeAtIndex:2][0] != '@' ||
        (expected && (uintptr_t)current != expected)) {
        Reason = @"游戏帧入口签名或地址不匹配，未安装 JS 桥"; return NO;
    }
    OriginalFrame = current; method_setImplementation(method, (IMP)Frame); HookInstalled = YES;
    return YES;
}

static void Configure(void) {
    @synchronized(FLEXMCPCocosBridge.class) {
        if (Configured) return; Configured = YES;
        Reason = @"当前可执行文件不在已验证的 Cocos JS 适配范围内";
        const struct mach_header_64 *header = (const struct mach_header_64 *)_dyld_get_image_header(0);
        if (!header || header->magic != MH_MAGIC_64) return;
        const struct uuid_command *uuid = NULL;
        const struct load_command *command = (const struct load_command *)(header + 1);
        for (uint32_t i = 0; i < header->ncmds; i++) {
            if (command->cmd == LC_UUID) uuid = (const struct uuid_command *)command;
            command = (const struct load_command *)((const uint8_t *)command + command->cmdsize);
        }
        if (uuid) ImageUUID = [[[NSUUID alloc] initWithUUIDBytes:uuid->uuid] UUIDString];
        if (header->cputype != CPU_TYPE_ARM64 || !uuid || memcmp(uuid->uuid, SupportedUUID, 16) ||
            ![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.hanfeng.hxsgch"]) return;
        uintptr_t base = (uintptr_t)header;
        const uint32_t prologue[] = {0xd10443ff,0xa90c6ffc,0xa90d5ff8,0xa90e57f6};
        if (memcmp((void *)(base + EvalRVA), prologue, sizeof(prologue))) { Reason = @"JS 求值入口指令不匹配，未调用未知地址"; return; }
        Evaluate = (CocosEvaluate)(base + EvalRVA); InstanceSlot = (void **)(base + InstanceRVA);
        Supported = InstallFrame(NSClassFromString(@"MainLoop"), base + FrameRVA);
        if (Supported) Reason = @"等待游戏线程帧回调";
    }
}

@implementation FLEXMCPCocosBridge
+ (NSDictionary *)status {
    Configure();
    @synchronized(self) {
        BOOL recent = LastFrame && CFAbsoluteTimeGetCurrent() - LastFrame < 3;
        NSString *reason = !Supported ? Reason : !recent ? @"未收到最近游戏帧" : LastReady ? @"ready" : @"JS 上下文未就绪或线程不匹配";
        return @{@"supported": Supported ? @YES : @NO, @"available": Supported && HookInstalled && LastReady && recent ? @YES : @NO,
                 @"hookInstalled": HookInstalled ? @YES : @NO, @"pending": Pending || Active ? @YES : @NO,
                 @"engine": @"Cocos Creator 2.4.13 / V8 8.0.426.16", @"imageUUID": ImageUUID ?: @"",
                 @"reason": reason ?: @"unsupported",
                 @"resultLimitBytes": @262144, @"queueTimeoutSeconds": @3};
    }
}
+ (void)evaluateScript:(NSString *)script completion:(FLEXMCPCompletion)completion {
    Configure();
    if (![script isKindOfClass:NSString.class] || !script.length || [script lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 32768) {
        completion(nil, @"script 必须是非空 JS 字符串，最多 32768 字节"); return;
    }
    FLEXMCPCocosJob *job = [FLEXMCPCocosJob new]; job.ticket = NSUUID.UUID.UUIDString; job.script = script; job.completion = completion;
    @synchronized(self) {
        if (!Supported || !HookInstalled) { completion(nil, Reason ?: @"当前引擎不支持求值"); return; }
        if (Pending || Active) { completion(nil, @"已有 JS 求值等待或执行中，请等待返回"); return; }
        Pending = job;
    }
    NSString *ticket = job.ticket;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        FLEXMCPCocosJob *expired = nil;
        @synchronized(self) { if ([Pending.ticket isEqual:ticket]) { expired = Pending; Pending = nil; expired.cancelled = YES; } }
        if (expired) Finish(expired, nil, @"3 秒内没有可用游戏帧回调；脚本未执行");
    });
}
+ (void)complete:(NSString *)ticket payload:(NSString *)payload {
    if (![ticket isKindOfClass:NSString.class] || ![payload isKindOfClass:NSString.class]) return;
    @synchronized(self) {
        FLEXMCPCocosJob *job = Active;
        if (!job || job.cancelled || job.replied || ![job.ticket isEqual:ticket]) return;
        job.replied = YES;
        if ([payload lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 1048576) { job.error = @"JS 回传结果过大，请缩小对象或字段范围"; return; }
        id packet = [NSJSONSerialization JSONObjectWithData:[payload dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if (![packet isKindOfClass:NSDictionary.class]) { job.error = @"JS 回传格式无效"; return; }
        if ([packet[@"error"] isKindOfClass:NSString.class]) job.error = [packet[@"error"] length] ? packet[@"error"] : @"JavaScript 抛出了空错误";
        else if ([packet[@"value"] isKindOfClass:NSString.class] && [packet[@"value"] lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 262144) job.value = packet[@"value"];
        else job.error = @"JS 结果不是字符串或超过 262144 字节";
    }
}
+ (void)cancel {
    FLEXMCPCocosJob *job = nil;
    @synchronized(self) { job = Pending; Pending = nil; job.cancelled = YES; Active.cancelled = YES; }
    if (job) Finish(job, nil, @"JS 求值已取消，脚本未执行");
}
#if defined(FLEX_MCP_COCOS_TESTING)
+ (void)installTestEvaluator:(void *)evaluator engineSlot:(void **)slot frameClass:(Class)frameClass {
    Configured = YES; Evaluate = (CocosEvaluate)evaluator; InstanceSlot = slot; ImageUUID = @"test-fixture";
    Supported = InstallFrame(frameClass, 0); Reason = Supported ? @"waiting frame" : Reason;
}
#endif
@end
