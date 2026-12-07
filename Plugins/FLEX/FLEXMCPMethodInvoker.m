#import "FLEXMCPMethodInvoker.h"
#import <objc/runtime.h>
#import <float.h>
#import <limits.h>
#import <math.h>

static const char *Unqualified(const char *type) {
    while (*type && strchr("rnNoORV", *type)) type++;
    return type;
}
static BOOL Supported(const char *type, BOOL isReturn) {
    type = Unqualified(type);
    return (*type && strchr("@#:cCsSiIlLqQfdB", *type) && !(type[0] == '@' && type[1] == '?')) || (isReturn && *type == 'v');
}
static BOOL OwnershipSelector(NSString *selector) {
    if ([@[@"retain", @"release", @"autorelease", @"dealloc", @"retainCount"] containsObject:selector]) return YES;
    for (NSString *family in @[@"alloc", @"init", @"new", @"copy", @"mutableCopy"]) {
        if (![selector hasPrefix:family]) continue;
        if (selector.length == family.length) return YES;
        unichar next = [selector characterAtIndex:family.length];
        if (next < 'a' || next > 'z') return YES;
    }
    return NO;
}

static NSValue *BoxNumber(NSNumber *number, const char *type) {
    double n = number.doubleValue;
    if (!isfinite(n)) return nil;
#define INTEGER(code, ctype, getter, minimum, maximum) \
    case code: { \
        if (floor(n) != n || [number compare:@(minimum)] == NSOrderedAscending || [number compare:@(maximum)] == NSOrderedDescending) return nil; \
        ctype value = number.getter; return [NSValue valueWithBytes:&value objCType:type]; \
    }
    switch (*Unqualified(type)) {
        INTEGER('c', char, charValue, CHAR_MIN, CHAR_MAX)
        INTEGER('C', unsigned char, unsignedCharValue, 0, UCHAR_MAX)
        INTEGER('s', short, shortValue, SHRT_MIN, SHRT_MAX)
        INTEGER('S', unsigned short, unsignedShortValue, 0, USHRT_MAX)
        INTEGER('i', int, intValue, INT_MIN, INT_MAX)
        INTEGER('I', unsigned int, unsignedIntValue, 0, UINT_MAX)
        INTEGER('l', long, longValue, LONG_MIN, LONG_MAX)
        INTEGER('L', unsigned long, unsignedLongValue, 0, ULONG_MAX)
        INTEGER('q', long long, longLongValue, LLONG_MIN, LLONG_MAX)
        INTEGER('Q', unsigned long long, unsignedLongLongValue, 0, ULLONG_MAX)
        case 'B': { bool value = number.boolValue; return [NSValue valueWithBytes:&value objCType:type]; }
        case 'f': { if (fabs(n) > FLT_MAX) return nil; float value = number.floatValue; return [NSValue valueWithBytes:&value objCType:type]; }
        case 'd': { double value = n; return [NSValue valueWithBytes:&value objCType:type]; }
    }
#undef INTEGER
    return nil;
}

@interface FLEXMCPMethodInvoker ()
@property (nonatomic, copy) FLEXMCPMethodCall call;
@property (nonatomic, copy) id (^resolver)(NSString *);
@property (nonatomic) NSMutableDictionary<NSString *, id> *objects;
@end

@implementation FLEXMCPMethodInvoker
- (instancetype)initWithCall:(FLEXMCPMethodCall)call resolver:(id (^)(NSString *))resolver {
    if ((self = [super init])) { _call = [call copy]; _resolver = [resolver copy]; _objects = [NSMutableDictionary new]; }
    return self;
}
- (id)objectForID:(NSString *)identifier { return self.objects[identifier] ?: self.resolver(identifier); }
- (BOOL)releaseObject:(NSString *)identifier {
    if (!self.objects[identifier]) return NO;
    [self.objects removeObjectForKey:identifier]; return YES;
}
- (void)clear { [self.objects removeAllObjects]; }
- (id)decodeObject:(id)value {
    if ([value isKindOfClass:NSDictionary.class]) {
        if ([value count] == 1 && value[@"$ref"]) {
            if (![value[@"$ref"] isKindOfClass:NSString.class]) return nil;
            return [self objectForID:value[@"$ref"]];
        }
        if ([value count] == 1 && value[@"$class"]) {
            return [value[@"$class"] isKindOfClass:NSString.class] ? NSClassFromString(value[@"$class"]) : nil;
        }
        NSMutableDictionary *result = [NSMutableDictionary new];
        for (NSString *key in value) { id item = [self decodeObject:value[key]]; if (!item) return nil; result[key] = item; }
        return result;
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *result = [NSMutableArray new];
        for (id item in value) { id decoded = [self decodeObject:item]; if (!decoded) return nil; [result addObject:decoded]; }
        return result;
    }
    return value;
}
- (NSDictionary *)invoke:(NSDictionary *)input selectedObject:(id)selected error:(NSString **)error {
    NSString *name = input[@"class_name"], *identifier = input[@"id"], *selectorName = input[@"selector"];
    NSArray *arguments = input[@"arguments"] ?: @[];
    if ((name && ![name isKindOfClass:NSString.class]) || (identifier && ![identifier isKindOfClass:NSString.class]) ||
        (name && identifier) || ![selectorName isKindOfClass:NSString.class] || !selectorName.length || ![arguments isKindOfClass:NSArray.class]) {
        if (error) *error = @"请指定 selector，并使用 class_name 或对象 id 选择一个目标"; return nil;
    }
    if (OwnershipSelector(selectorName)) { if (error) *error = @"内存管理与 alloc/init/new/copy 方法不通过 MCP 调用，请使用已有实例或工厂方法"; return nil; }
    id target = name ? NSClassFromString(name) : identifier ? [self objectForID:identifier] : selected;
    if (!target) { if (error) *error = @"类或对象不存在；请重新查询当前对象 ID"; return nil; }
    SEL selector = NSSelectorFromString(selectorName);
    Method method = class_getInstanceMethod(object_getClass(target), selector);
    if (!method) { if (error) *error = @"目标没有该方法；请先读取 class_header 确认类方法或实例方法"; return nil; }
    @try {
        if (method_getNumberOfArguments(method) != arguments.count + 2) { if (error) *error = @"参数数量与方法签名不一致"; return nil; }
        char *encodedReturn = method_copyReturnType(method);
        BOOL supportedReturn = Supported(encodedReturn, YES); free(encodedReturn);
        if (!supportedReturn) { if (error) *error = @"返回类型暂不支持；指针、Block 和结构体不通过该接口传递"; return nil; }
        for (NSUInteger i = 0; i < arguments.count; i++) {
            char *encoded = method_copyArgumentType(method, (unsigned int)i + 2);
            BOOL supported = Supported(encoded, NO); free(encoded);
            if (!supported) { if (error) *error = @"参数类型暂不支持；指针、Block 和结构体不通过该接口传递"; return nil; }
        }
        NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        const char *returnType = Unqualified(signature.methodReturnType);
        NSMutableArray *typed = [NSMutableArray new];
        for (NSUInteger i = 0; i < arguments.count; i++) {
            const char *type = [signature getArgumentTypeAtIndex:i + 2], *base = Unqualified(type);
            id value = [self decodeObject:arguments[i]], boxed = nil;
            if (!value) { if (error) *error = @"参数中的对象引用或类名无效"; return nil; }
            if (*base == '@') boxed = value;
            else if (*base == '#') {
                if (value == NSNull.null || object_isClass(value)) boxed = value;
                else if ([value isKindOfClass:NSString.class]) boxed = NSClassFromString(value);
            }
            else if (*base == ':' && [value isKindOfClass:NSString.class]) { SEL sel = NSSelectorFromString(value); boxed = [NSValue valueWithBytes:&sel objCType:type]; }
            else if ([value isKindOfClass:NSNumber.class]) boxed = BoxNumber(value, type);
            if (!boxed) { if (error) *error = @"参数类型或数值范围与方法签名不一致"; return nil; }
            [typed addObject:boxed];
        }
        NSError *failure = nil;
        id result = self.call(selector, target, typed, &failure);
        if (failure) { if (error) *error = failure.localizedDescription; return nil; }
        NSMutableDictionary *output = [@{@"executed": @YES, @"selector": selectorName, @"returnType": @(returnType), @"value": NSNull.null} mutableCopy];
        if (*returnType == 'v' || !result) return output;
        if (*returnType == '#') { output[@"value"] = NSStringFromClass(result); return output; }
        if (*returnType == ':') {
            SEL sel = NULL; [(NSValue *)result getValue:&sel]; output[@"value"] = sel ? NSStringFromSelector(sel) : NSNull.null; return output;
        }
        if (*returnType != '@' && [result isKindOfClass:NSValue.class] && ![result isKindOfClass:NSNumber.class]) {
#define VALUE(code, ctype) case code: { ctype value = 0; [result getValue:&value]; result = @(value); break; }
            switch (*returnType) {
                VALUE('c', char) VALUE('C', unsigned char) VALUE('s', short) VALUE('S', unsigned short)
                VALUE('i', int) VALUE('I', unsigned int) VALUE('l', long) VALUE('L', unsigned long)
                VALUE('q', long long) VALUE('Q', unsigned long long) VALUE('f', float) VALUE('d', double) VALUE('B', bool)
            }
#undef VALUE
        }
        BOOL jsonValue = [NSJSONSerialization isValidJSONObject:@[result]];
        if (jsonValue) output[@"value"] = result;
        if (*returnType == '@') {
            NSString *reference = [@"object." stringByAppendingString:NSUUID.UUID.UUIDString];
            self.objects[reference] = result;
            output[@"object"] = @{@"id": reference, @"class": NSStringFromClass(object_getClass(result))};
        } else if (!jsonValue) { if (error) *error = @"方法已执行，但返回值无法表示为 JSON"; return nil; }
        return output;
    } @catch (NSException *exception) {
        if (error) *error = [NSString stringWithFormat:@"方法调用异常 %@：%@", exception.name, exception.reason ?: @""]; return nil;
    }
}
@end
