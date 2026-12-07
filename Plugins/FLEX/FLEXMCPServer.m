#import "FLEXMCPServer.h"
#import "DXRemoteHTTP.h"
#import "DXRemoteNetwork.h"
#import <math.h>

static NSDictionary *Field(NSString *type) { return @{@"type": type}; }
static NSDictionary *Tool(NSString *operation, NSString *description, NSDictionary *properties, NSArray *required, BOOL readOnly) {
    return @{
        @"name": [operation hasPrefix:@"flex_"] ? operation : [@"flex_" stringByAppendingString:operation], @"description": description,
        @"inputSchema": @{@"type": @"object", @"properties": properties, @"required": required, @"additionalProperties": @NO},
        @"annotations": @{@"readOnlyHint": readOnly ? @YES : @NO, @"destructiveHint": readOnly ? @NO : @YES, @"openWorldHint": @NO}
    };
}

static NSArray<NSDictionary *> *Tools(void) {
    static NSArray *tools;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *idField = Field(@"string"), *number = Field(@"number");
        tools = @[
            Tool(@"current", @"App, controller and screen text.", @{}, @[], YES),
            Tool(@"capture_screen", @"Window screenshot; touch coordinates use windowBounds points.", @{@"surface": @{@"type": @"string", @"enum": @[@"target", @"flex"]}}, @[], YES),
            Tool(@"screen_elements", @"Visible elements and IDs; refresh after navigation.", @{@"offset": Field(@"integer")}, @[], YES),
            Tool(@"view_tree", @"View tree; optional root ID.", @{@"id": idField}, @[], YES),
            Tool(@"hit_test", @"View at window-point x/y.", @{@"x": number, @"y": number}, @[@"x", @"y"], YES),
            Tool(@"gesture_capabilities", @"Touch backend availability.", @{}, @[], YES),
            Tool(@"gesture", @"Touch in window points. Swipe/drag need end_x/end_y; pinch uses radii, rotate uses angle.",
                 @{@"kind": @{@"type": @"string", @"enum": @[@"tap", @"double_tap", @"long_press", @"swipe", @"drag", @"pinch", @"rotate"]},
                   @"x": number, @"y": number, @"end_x": number, @"end_y": number, @"duration": number,
                   @"start_radius": number, @"end_radius": number, @"radius": number, @"angle": number}, @[@"kind", @"x", @"y"], NO),
            Tool(@"input_text", @"Text into visible field ID; replace=true overwrites.",
                 @{@"id": idField, @"text": Field(@"string"), @"replace": Field(@"boolean")}, @[@"id", @"text"], NO),
            Tool(@"activate_control", @"Tap enabled UIButton ID.", @{@"id": idField}, @[@"id"], NO),
            Tool(@"set_control_value", @"Switch: enabled; segment: index; slider/stepper: value.",
                 @{@"id": idField, @"enabled": Field(@"boolean"), @"index": Field(@"integer"), @"value": number}, @[@"id"], NO),
            Tool(@"scroll_view", @"Scroll ID by direction; pages in (0,2].",
                 @{@"id": idField, @"direction": @{@"type": @"string", @"enum": @[@"up", @"down", @"left", @"right"]}, @"pages": number}, @[@"id", @"direction", @"pages"], NO),
            Tool(@"capabilities", @"Enabled tools and phone permissions.", @{}, @[], YES),
            Tool(@"tool_catalog", @"FLEX tool IDs; open only agentOpenSupported entries.", @{}, @[], YES),
            Tool(@"object_info", @"Inspect an ID or the selected object.", @{@"id": idField}, @[], YES),
            Tool(@"select_object", @"Select an object ID for inspection.", @{@"id": idField}, @[@"id"], NO),
            Tool(@"class_search", @"Find class names (2-100 chars).", @{@"query": Field(@"string")}, @[@"query"], YES),
            Tool(@"class_info", @"Class superclass, instance methods and properties.", @{@"name": Field(@"string")}, @[@"name"], YES),
            Tool(@"class_header", @"Class header; start_line>=1, line_count<=120.",
                 @{@"name": Field(@"string"), @"start_line": Field(@"integer"), @"line_count": Field(@"integer")}, @[@"name"], YES),
            Tool(@"runtime_images", @"Loaded images, optionally filtered.", @{@"query": Field(@"string")}, @[], YES),
            Tool(@"network_list", @"Up to 50 recorded HTTP requests.", @{}, @[], YES),
            Tool(@"network_detail", @"Cached body bytes. auto=utf8/base64; offsets/limit are bytes; body_limit<=131072.",
                 @{@"id": idField, @"body_encoding": @{@"type": @"string", @"enum": @[@"auto", @"utf8", @"base64", @"hex"]}, @"body_limit": Field(@"integer"), @"request_offset": Field(@"integer"), @"response_offset": Field(@"integer")}, @[@"id"], YES),
            Tool(@"set_network_recording", @"Toggle recording; undo restores it.", @{@"enabled": Field(@"boolean")}, @[@"enabled"], NO),
            Tool(@"cookies_list", @"Cookie metadata; values omitted.", @{}, @[], YES),
            Tool(@"sandbox_list", @"List relative sandbox directory.", @{@"path": Field(@"string")}, @[], YES),
            Tool(@"sandbox_read", @"File: utf8(default)/base64/hex. Byte offsets/limit; limit<=524288; tail excludes offset.",
                 @{@"path": Field(@"string"), @"encoding": @{@"type": @"string", @"enum": @[@"utf8", @"base64", @"hex"]}, @"offset": Field(@"integer"), @"limit": Field(@"integer"), @"tail": Field(@"boolean")}, @[@"path"], YES),
            Tool(@"sqlite_query", @"Read-only SQL with positional parameters; max 500 rows, 0.5s. BLOB=base64; substr for large cells.",
                 @{@"path": Field(@"string"), @"sql": Field(@"string"), @"parameters": @{@"type": @"array", @"items": @{}}, @"offset": Field(@"integer"), @"limit": Field(@"integer")}, @[@"path", @"sql"], YES),
            Tool(@"defaults_keys", @"NSUserDefaults keys.", @{}, @[], YES),
            Tool(@"defaults_get", @"NSUserDefaults value for key.", @{@"key": Field(@"string")}, @[@"key"], YES),
            Tool(@"keychain_list", @"Keychain account metadata; secrets omitted.", @{}, @[], YES),
            Tool(@"set_view", @"Set view hidden or alpha (0-1).",
                 @{@"id": idField, @"hidden": Field(@"boolean"), @"alpha": number}, @[@"id"], NO),
            Tool(@"undo", @"Undo last view/recording change.", @{}, @[], NO),
            Tool(@"explorer_status", @"FLEX visibility and navigation state.", @{}, @[], YES),
            Tool(@"show_explorer", @"Show FLEX.", @{}, @[], NO),
            Tool(@"hide_explorer", @"Hide FLEX.", @{}, @[], NO),
            Tool(@"open_tool", @"Open tool_id from tool_catalog.", @{@"tool_id": Field(@"string")}, @[@"tool_id"], NO),
            Tool(@"navigate_back", @"Previous FLEX page.", @{}, @[], NO),
            Tool(@"dismiss_tool", @"Close FLEX page.", @{}, @[], NO),
            Tool(@"flex_ui_state", @"FLEX IDs/rows; select only selectSupported rows.", @{}, @[], YES),
            Tool(@"select_row", @"Select fresh row id/section/row.",
                 @{@"id": idField, @"section": Field(@"integer"), @"row": Field(@"integer")}, @[@"id", @"section", @"row"], NO),
            Tool(@"set_search", @"Search FLEX page (<=200 chars).", @{@"query": Field(@"string")}, @[@"query"], NO),
            Tool(@"flex_scroll", @"Scroll FLEX ID; pages in (0,2].",
                 @{@"id": idField, @"direction": @{@"type": @"string", @"enum": @[@"up", @"down", @"left", @"right"]}, @"pages": number}, @[@"id", @"direction", @"pages"], NO),
            Tool(@"invoke_method", @"Call selector on class_name/id/selection. JSON args; {$ref:id}/{$class:name} refs. Executes app code. No pointers, blocks, structs or ownership methods.",
                 @{@"class_name": Field(@"string"), @"id": idField, @"selector": Field(@"string"), @"arguments": @{@"type": @"array", @"items": @{}}}, @[@"selector"], NO),
            Tool(@"release_object", @"Release invoke_method object ID.", @{@"id": idField}, @[@"id"], NO),
            Tool(@"cocos_status", @"Cocos JS engine/profile and frame readiness.", @{}, @[], YES),
            Tool(@"cocos_eval", @"Evaluate synchronous JS in the existing Cocos context; returns String(result). Executes app code.", @{@"script": Field(@"string")}, @[@"script"], NO)
        ];
    });
    return tools;
}

static NSString *Operation(NSDictionary *tool) {
    NSString *name = tool[@"name"];
    return [@[@"flex_ui_state", @"flex_scroll"] containsObject:name] ? name : [name substringFromIndex:5];
}

static NSArray<NSDictionary *> *Groups(void) {
    static NSArray *groups;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ groups = @[
        @{@"id": @"screen", @"title": @"界面与交互", @"operations": @[@"current", @"capture_screen", @"screen_elements", @"view_tree", @"hit_test", @"gesture_capabilities", @"gesture", @"input_text", @"activate_control", @"set_control_value", @"scroll_view", @"set_view", @"undo"]},
        @{@"id": @"runtime", @"title": @"类与方法", @"operations": @[@"object_info", @"select_object", @"class_search", @"class_info", @"class_header", @"runtime_images", @"invoke_method", @"release_object"]},
        @{@"id": @"network", @"title": @"网络", @"operations": @[@"network_list", @"network_detail", @"set_network_recording", @"undo"]},
        @{@"id": @"files", @"title": @"文件与数据库", @"operations": @[@"sandbox_list", @"sandbox_read", @"sqlite_query"]},
        @{@"id": @"storage", @"title": @"应用配置", @"operations": @[@"cookies_list", @"defaults_keys", @"defaults_get", @"keychain_list"]},
        @{@"id": @"flex", @"title": @"FLEX 面板", @"operations": @[@"explorer_status", @"show_explorer", @"hide_explorer", @"tool_catalog", @"open_tool", @"navigate_back", @"dismiss_tool", @"flex_ui_state", @"select_row", @"set_search", @"flex_scroll"]},
        @{@"id": @"scripts", @"title": @"Cocos JavaScript", @"defaultEnabled": @NO, @"operations": @[@"cocos_status", @"cocos_eval"]}
    ]; });
    return groups;
}
static BOOL GroupEnabled(NSDictionary *tool, NSSet *enabled) {
    NSString *operation = Operation(tool);
    if ([operation isEqual:@"capabilities"]) return YES;
    for (NSDictionary *group in Groups()) if ([enabled containsObject:group[@"id"]] && [group[@"operations"] containsObject:operation]) return YES;
    return NO;
}
static BOOL NeedsDataRead(NSString *operation) {
    return [@[@"network_detail", @"sandbox_read", @"sqlite_query", @"defaults_get", @"keychain_list"] containsObject:operation];
}
static BOOL NeedsMethodInvocation(NSString *operation) {
    return [@[@"invoke_method", @"release_object", @"cocos_eval"] containsObject:operation];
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
        if ([type isEqual:@"array"] && ![value isKindOfClass:NSArray.class]) return NO;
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
        NSMutableSet *defaults = [NSMutableSet new];
        for (NSDictionary *group in Groups()) if (!group[@"defaultEnabled"] || [group[@"defaultEnabled"] boolValue]) [defaults addObject:group[@"id"]];
        _enabledToolGroups = defaults.copy;
        _http = [[DXRemoteHTTP alloc] initWithQueue:dispatch_get_main_queue()];
        __weak typeof(self) weakSelf = self;
        _http.stateChanged = ^(NSString *state) {
            weakSelf.state = state;
            if ([state isEqual:@"failed"]) {
                weakSelf.endpoint = nil;
                if (weakSelf.cancelPendingOperations) weakSelf.cancelPendingOperations();
            }
        };
        _http.asyncHandler = ^(NSDictionary *request, void (^complete)(NSDictionary *)) {
            [weakSelf handle:request complete:complete];
        };
    }
    return self;
}

+ (NSArray<NSDictionary *> *)toolGroups { return Groups(); }
- (void)setEnabledToolGroups:(NSSet<NSString *> *)enabledToolGroups {
    NSMutableSet *valid = [enabledToolGroups mutableCopy];
    [valid intersectSet:[NSSet setWithArray:[Groups() valueForKey:@"id"]]];
    NSMutableSet *removed = [self.enabledToolGroups mutableCopy]; [removed minusSet:valid];
    _enabledToolGroups = valid.copy;
    if ([removed intersectsSet:[NSSet setWithArray:@[@"screen", @"runtime", @"flex", @"scripts"]]] && self.cancelPendingOperations) self.cancelPendingOperations();
}
- (NSArray<NSDictionary *> *)toolsForClient {
    NSMutableArray *tools = [NSMutableArray new];
    for (NSDictionary *tool in Tools()) {
        NSString *operation = Operation(tool);
        if (!GroupEnabled(tool, self.enabledToolGroups)) continue;
        if (!self.allowsControl && ![tool[@"annotations"][@"readOnlyHint"] boolValue]) continue;
        if (!self.allowsAppDataRead && NeedsDataRead(operation)) continue;
        if (!self.allowsMethodInvocation && NeedsMethodInvocation(operation)) continue;
        [tools addObject:tool];
    }
    return tools;
}

- (BOOL)startAddress:(NSString *)address port:(NSUInteger)port error:(NSError **)error {
    [self stop];
    if (![address isEqual:@"127.0.0.1"] && !DXRemotePrivateIPv4(address)) {
        if (error) *error = [NSError errorWithDomain:@"FLEX.MCP" code:1 userInfo:@{NSLocalizedDescriptionKey: @"请选择本机或局域网 IPv4 地址"}];
        return NO;
    }
    if (!self.token.length) self.token = NSUUID.UUID.UUIDString;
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
}

- (void)useAccessToken:(NSString *)token {
    NSParameterAssert(token.length);
    if ([self.token isEqual:token]) return;
    if (self.cancelPendingOperations) self.cancelPendingOperations();
    self.token = [token copy];
}

- (void)setAllowsControl:(BOOL)allowsControl {
    _allowsControl = allowsControl;
    if (!allowsControl && self.cancelPendingOperations) self.cancelPendingOperations();
}

- (void)setAllowsMethodInvocation:(BOOL)allowsMethodInvocation {
    _allowsMethodInvocation = allowsMethodInvocation;
    if (!allowsMethodInvocation && self.cancelPendingOperations) self.cancelPendingOperations();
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
            @"serverInfo": @{@"name": @"FLEX MCP", @"version": @"0.6.0"},
            @"instructions": @"Foreground app only. Coordinates are window points. Phone switches select tools; reconnect after changes."
        }))); return;
    }
    if ([method isEqual:@"ping"]) { complete(DXRemoteResponse(200, RPCResult(identifier, @{}))); return; }
    if ([method isEqual:@"tools/list"]) { complete(DXRemoteResponse(200, RPCResult(identifier, @{@"tools": [self toolsForClient]}))); return; }
    if (![method isEqual:@"tools/call"]) { complete(DXRemoteResponse(200, RPCError(identifier, -32601, @"Method not found"))); return; }
    NSDictionary *tool = nil;
    for (NSDictionary *candidate in Tools()) if ([candidate[@"name"] isEqual:params[@"name"]]) { tool = candidate; break; }
    id arguments = params[@"arguments"] ?: @{};
    if (!tool || ![arguments isKindOfClass:NSDictionary.class] || !ValidArguments(arguments, tool[@"inputSchema"])) {
        complete(DXRemoteResponse(200, RPCError(identifier, -32602, @"Unknown tool or invalid arguments"))); return;
    }
    NSString *operation = Operation(tool);
    if (!GroupEnabled(tool, self.enabledToolGroups)) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, @"该工具分组已关闭，请在手机开启后重新连接 MCP 客户端")))); return;
    }
    if ([operation isEqual:@"capabilities"]) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(@{
            @"tools": [[self toolsForClient] valueForKey:@"name"],
            @"enabledToolGroups": [[self.enabledToolGroups allObjects] sortedArrayUsingSelector:@selector(compare:)],
            @"controlEnabled": self.allowsControl ? @YES : @NO,
            @"appDataReadEnabled": self.allowsAppDataRead ? @YES : @NO,
            @"arbitraryMethodInvocation": self.allowsControl && self.allowsMethodInvocation && [self.enabledToolGroups containsObject:@"runtime"] ? @YES : @NO,
            @"javaScriptEvaluation": self.allowsControl && self.allowsMethodInvocation && [self.enabledToolGroups containsObject:@"scripts"] ? @YES : @NO
        }, nil)))); return;
    }
    if (!self.allowsAppDataRead && NeedsDataRead(operation)) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, @"请在手机 FLEX MCP 页面开启“允许读取应用数据”")))); return;
    }
    if (!self.allowsControl && ![tool[@"annotations"][@"readOnlyHint"] boolValue]) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, @"请在手机 FLEX MCP 页面开启“允许控制”")))); return;
    }
    if (!self.allowsMethodInvocation && NeedsMethodInvocation(operation)) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, @"请在手机 FLEX MCP 页面开启“允许方法与脚本调用”")))); return;
    }
    @try {
        self.executor(operation, arguments, ^(NSDictionary *result, NSString *error) {
            if ([operation isEqual:@"tool_catalog"] && result && !error) {
                NSMutableDictionary *catalog = [result mutableCopy];
                catalog[@"arbitraryMethodInvocation"] = self.allowsControl && self.allowsMethodInvocation && [self.enabledToolGroups containsObject:@"runtime"] ? @YES : @NO;
                result = catalog;
            }
            complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(result, error))));
        });
    } @catch (NSException *exception) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, [NSString stringWithFormat:@"FLEX operation failed (%@)", exception.name]))));
    }
}
@end
