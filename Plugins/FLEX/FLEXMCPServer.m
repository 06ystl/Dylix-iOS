#import "FLEXMCPServer.h"
#import "DXRemoteHTTP.h"
#import "DXRemoteNetwork.h"
#import <math.h>

static NSDictionary *Field(NSString *type) { return @{@"type": type}; }
static NSDictionary *Tool(NSString *operation, NSString *description, NSDictionary *properties, NSArray *required, BOOL readOnly) {
    return @{
        @"name": [@"flex_" stringByAppendingString:operation], @"description": description,
        @"inputSchema": @{@"type": @"object", @"properties": properties, @"required": required, @"additionalProperties": @NO},
        @"annotations": @{@"readOnlyHint": @(readOnly), @"destructiveHint": @(!readOnly), @"openWorldHint": @NO}
    };
}

static NSArray<NSDictionary *> *Tools(void) {
    static NSArray *tools;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *idField = Field(@"string"), *number = Field(@"number");
        tools = @[
            Tool(@"current", @"Read the target app, visible controller and screen text.", @{}, @[], YES),
            Tool(@"capture_screen", @"Capture the target app window. Returns an image and windowBounds. Touch coordinates use window points, not image pixels.", @{}, @[], YES),
            Tool(@"screen_elements", @"Read visible elements and their temporary IDs. Re-query after navigation; offset paginates the result.", @{@"offset": Field(@"integer")}, @[], YES),
            Tool(@"view_tree", @"Read the target view tree, optionally rooted at a current view ID.", @{@"id": idField}, @[], YES),
            Tool(@"hit_test", @"Inspect the view at target-window coordinates in points.", @{@"x": number, @"y": number}, @[@"x", @"y"], YES),
            Tool(@"gesture_capabilities", @"Check whether the in-process touch backend is available before using gestures.", @{}, @[], YES),
            Tool(@"gesture", @"Deliver a touch gesture in target-window points. Swipe/drag require end_x/end_y. Pinch uses start_radius/end_radius; rotate uses radius/angle (degrees). Re-read the screen to verify the effect.",
                 @{@"kind": @{@"type": @"string", @"enum": @[@"tap", @"double_tap", @"long_press", @"swipe", @"drag", @"pinch", @"rotate"]},
                   @"x": number, @"y": number, @"end_x": number, @"end_y": number, @"duration": number,
                   @"start_radius": number, @"end_radius": number, @"radius": number, @"angle": number}, @[@"kind", @"x", @"y"], NO),
            Tool(@"input_text", @"Insert text into a visible text field by current view ID. replace=true replaces its contents. Secure fields are unavailable.",
                 @{@"id": idField, @"text": Field(@"string"), @"replace": Field(@"boolean")}, @[@"id", @"text"], NO),
            Tool(@"activate_control", @"Activate a visible enabled UIButton by current view ID.", @{@"id": idField}, @[@"id"], NO),
            Tool(@"set_control_value", @"Set a visible control: enabled for UISwitch, index for UISegmentedControl, value for UISlider/UIStepper.",
                 @{@"id": idField, @"enabled": Field(@"boolean"), @"index": Field(@"integer"), @"value": number}, @[@"id"], NO),
            Tool(@"scroll_view", @"Scroll a visible UIScrollView by current view ID. pages must be greater than zero and at most 2.",
                 @{@"id": idField, @"direction": @{@"type": @"string", @"enum": @[@"up", @"down", @"left", @"right"]}, @"pages": number}, @[@"id", @"direction", @"pages"], NO)
        ];
    });
    return tools;
}

static BOOL IsBoolean(id value) {
    return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

static BOOL ValidArguments(NSDictionary *arguments, NSDictionary *schema) {
    for (NSString *key in schema[@"required"]) if (!arguments[key]) return NO;
    for (NSString *key in arguments) {
        NSDictionary *field = schema[@"properties"][key];
        if (!field) return NO;
        id value = arguments[key];
        NSString *type = field[@"type"];
        if ([type isEqual:@"string"] && ![value isKindOfClass:NSString.class]) return NO;
        if ([type isEqual:@"boolean"] && !IsBoolean(value)) return NO;
        if ([@[@"number", @"integer"] containsObject:type]) {
            if (![value isKindOfClass:NSNumber.class] || IsBoolean(value) || !isfinite([value doubleValue])) return NO;
            if ([type isEqual:@"integer"] && floor([value doubleValue]) != [value doubleValue]) return NO;
        }
        if (field[@"enum"] && ![field[@"enum"] containsObject:value]) return NO;
    }
    return YES;
}

static NSDictionary *RPCResult(id identifier, NSDictionary *result) {
    return @{@"jsonrpc": @"2.0", @"id": identifier, @"result": result};
}
static NSDictionary *RPCError(id identifier, NSInteger code, NSString *message) {
    return @{@"jsonrpc": @"2.0", @"id": identifier ?: NSNull.null, @"error": @{@"code": @(code), @"message": message}};
}
static NSDictionary *ToolResult(NSDictionary *result, NSString *error) {
    if (error) return @{@"isError": @YES, @"content": @[@{@"type": @"text", @"text": error}]};
    NSMutableDictionary *metadata = [result mutableCopy] ?: [NSMutableDictionary new];
    NSMutableArray *content = [NSMutableArray new];
    if ([metadata[@"imageBase64"] isKindOfClass:NSString.class]) {
        [content addObject:@{@"type": @"image", @"data": metadata[@"imageBase64"], @"mimeType": metadata[@"mime"] ?: @"image/jpeg"}];
        [metadata removeObjectForKey:@"imageBase64"];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:metadata options:0 error:nil];
    if (!data) return ToolResult(nil, @"FLEX returned an invalid result");
    [content addObject:@{@"type": @"text", @"text": [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]}];
    return @{@"content": content, @"isError": @NO};
}

@interface FLEXMCPServer ()
@property (nonatomic) DXRemoteHTTP *http;
@property (nonatomic, copy) FLEXMCPExecutor executor;
@property (nonatomic, readwrite) NSString *state;
@property (nonatomic, readwrite) NSString *endpoint;
@property (nonatomic, readwrite) NSString *token;
@end

@implementation FLEXMCPServer
- (instancetype)initWithExecutor:(FLEXMCPExecutor)executor {
    if ((self = [super init])) {
        _executor = [executor copy];
        _state = @"stopped";
        _http = [[DXRemoteHTTP alloc] initWithQueue:dispatch_get_main_queue()];
        __weak typeof(self) weakSelf = self;
        _http.stateChanged = ^(NSString *state) {
            weakSelf.state = state;
            if ([state isEqual:@"failed"]) {
                weakSelf.endpoint = nil;
                weakSelf.token = nil;
                if (weakSelf.cancelPendingOperations) weakSelf.cancelPendingOperations();
            }
        };
        _http.asyncHandler = ^(NSDictionary *request, void (^complete)(NSDictionary *)) {
            [weakSelf handle:request complete:complete];
        };
    }
    return self;
}

- (BOOL)startAddress:(NSString *)address port:(NSUInteger)port error:(NSError **)error {
    [self stop];
    if (![address isEqual:@"127.0.0.1"] && !DXRemotePrivateIPv4(address)) {
        if (error) *error = [NSError errorWithDomain:@"FLEX.MCP" code:1 userInfo:@{NSLocalizedDescriptionKey: @"请选择本机或局域网 IPv4 地址"}];
        return NO;
    }
    self.token = NSUUID.UUID.UUIDString;
    self.state = @"starting";
    if (![self.http startAddress:address port:port error:error]) { [self stop]; return NO; }
    self.endpoint = [self.http.origin stringByAppendingString:@"/mcp"];
    return YES;
}

- (void)stop {
    if (self.cancelPendingOperations) self.cancelPendingOperations();
    [self.http stop];
    self.state = @"stopped";
    self.endpoint = nil;
    self.token = nil;
}

- (void)setAllowsControl:(BOOL)allowsControl {
    _allowsControl = allowsControl;
    if (!allowsControl && self.cancelPendingOperations) self.cancelPendingOperations();
}

- (void)handle:(NSDictionary *)request complete:(void (^)(NSDictionary *))complete {
    if (![request[@"path"] isEqual:@"/mcp"]) { complete(DXRemoteResponse(404, @{})); return; }
    NSString *authorization = request[@"headers"][@"authorization"];
    if (!self.token.length || ![authorization isEqual:[@"Bearer " stringByAppendingString:self.token]]) {
        NSMutableDictionary *response = [DXRemoteResponse(401, @{@"error": @"Bearer token required"}) mutableCopy];
        response[@"headers"] = @{@"WWW-Authenticate": @"Bearer realm=\"FLEX MCP\""};
        complete(response); return;
    }
    // Stateless transport: JSON responses only, no server-initiated SSE stream.
    if (![request[@"method"] isEqual:@"POST"]) {
        NSMutableDictionary *response = [DXRemoteResponse(405, @{}) mutableCopy];
        response[@"headers"] = @{@"Allow": @"POST"};
        complete(response); return;
    }
    NSString *version = request[@"headers"][@"mcp-protocol-version"];
    NSArray *versions = @[@"2025-03-26", @"2025-06-18", @"2025-11-25"];
    if (version && ![versions containsObject:version]) { complete(DXRemoteResponse(400, RPCError(nil, -32600, @"Unsupported protocol version"))); return; }
    if (![[request[@"headers"][@"content-type"] lowercaseString] hasPrefix:@"application/json"]) {
        complete(DXRemoteResponse(415, @{})); return;
    }
    NSError *parseError = nil;
    id body = [NSJSONSerialization JSONObjectWithData:request[@"body"] options:NSJSONReadingFragmentsAllowed error:&parseError];
    if (parseError) { complete(DXRemoteResponse(400, RPCError(nil, -32700, @"Parse error"))); return; }
    if (![body isKindOfClass:NSDictionary.class] || ![body[@"jsonrpc"] isEqual:@"2.0"] ||
        ![body[@"method"] isKindOfClass:NSString.class]) {
        complete(DXRemoteResponse(400, RPCError(nil, -32600, @"Invalid request"))); return;
    }
    id identifier = body[@"id"];
    if (identifier && ![identifier isKindOfClass:NSString.class] &&
        (![identifier isKindOfClass:NSNumber.class] || IsBoolean(identifier))) {
        complete(DXRemoteResponse(400, RPCError(nil, -32600, @"Invalid request ID"))); return;
    }
    // Notifications never execute tools, including malformed tools/call notifications.
    if (!identifier) { complete(@{@"status": @202, @"body": NSData.data}); return; }
    id params = body[@"params"] ?: @{};
    if (![params isKindOfClass:NSDictionary.class]) {
        complete(DXRemoteResponse(200, RPCError(identifier, -32602, @"Invalid params"))); return;
    }
    NSString *method = body[@"method"];
    if ([method isEqual:@"initialize"]) {
        if (![params[@"protocolVersion"] isKindOfClass:NSString.class] ||
            ![params[@"capabilities"] isKindOfClass:NSDictionary.class] ||
            ![params[@"clientInfo"] isKindOfClass:NSDictionary.class]) {
            complete(DXRemoteResponse(200, RPCError(identifier, -32602, @"Invalid initialize params"))); return;
        }
        NSString *negotiated = [versions containsObject:params[@"protocolVersion"]] ? params[@"protocolVersion"] : @"2025-11-25";
        complete(DXRemoteResponse(200, RPCResult(identifier, @{
            @"protocolVersion": negotiated, @"capabilities": @{@"tools": @{@"listChanged": @NO}},
            @"serverInfo": @{@"name": @"FLEX MCP", @"version": @"0.1.0"},
            @"instructions": @"Tools operate only inside the foreground injected app. Read the screen after actions. Coordinates use windowBounds in points. Control tools require the phone's Allow Control switch."
        }))); return;
    }
    if ([method isEqual:@"ping"]) { complete(DXRemoteResponse(200, RPCResult(identifier, @{}))); return; }
    if ([method isEqual:@"tools/list"]) { complete(DXRemoteResponse(200, RPCResult(identifier, @{@"tools": Tools()}))); return; }
    if (![method isEqual:@"tools/call"]) { complete(DXRemoteResponse(200, RPCError(identifier, -32601, @"Method not found"))); return; }
    NSDictionary *tool = nil;
    for (NSDictionary *candidate in Tools()) if ([candidate[@"name"] isEqual:params[@"name"]]) { tool = candidate; break; }
    id arguments = params[@"arguments"] ?: @{};
    if (!tool || ![arguments isKindOfClass:NSDictionary.class] || !ValidArguments(arguments, tool[@"inputSchema"])) {
        complete(DXRemoteResponse(200, RPCError(identifier, -32602, @"Unknown tool or invalid arguments"))); return;
    }
    if (!self.allowsControl && ![tool[@"annotations"][@"readOnlyHint"] boolValue]) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, @"请在手机 FLEX MCP 页面开启“允许控制”")))); return;
    }
    NSString *operation = [tool[@"name"] substringFromIndex:5];
    @try {
        self.executor(operation, arguments, ^(NSDictionary *result, NSString *error) {
            complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(result, error))));
        });
    } @catch (NSException *exception) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, [NSString stringWithFormat:@"FLEX operation failed (%@)", exception.name]))));
    }
}
@end
