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
            Tool(@"current", @"Read the target app, visible controller and screen text.", @{}, @[], YES),
            Tool(@"capture_screen", @"Capture the target app window, or the visible FLEX tool when surface=flex. Returns an image and windowBounds. Touch coordinates use window points, not image pixels.", @{@"surface": @{@"type": @"string", @"enum": @[@"target", @"flex"]}}, @[], YES),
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
                 @{@"id": idField, @"direction": @{@"type": @"string", @"enum": @[@"up", @"down", @"left", @"right"]}, @"pages": number}, @[@"id", @"direction", @"pages"], NO),
            Tool(@"capabilities", @"Read the MCP operations and current control/data-read permissions.", @{}, @[], YES),
            Tool(@"tool_catalog", @"List FLEX tools and their tool_id. Only entries with agentOpenSupported=true can be opened.", @{}, @[], YES),
            Tool(@"object_info", @"Inspect a current view ID, or the object selected with select_object.", @{@"id": idField}, @[], YES),
            Tool(@"select_object", @"Select a current view ID for later inspection. Does not invoke methods.", @{@"id": idField}, @[@"id"], NO),
            Tool(@"class_search", @"Search loaded Objective-C class names. query must contain 2–100 characters.", @{@"query": Field(@"string")}, @[@"query"], YES),
            Tool(@"class_info", @"Read a loaded class's superclass, methods and properties.", @{@"name": Field(@"string")}, @[@"name"], YES),
            Tool(@"class_header", @"Read the generated Objective-C header for a loaded class. start_line is 1-based; line_count is 1–120.",
                 @{@"name": Field(@"string"), @"start_line": Field(@"integer"), @"line_count": Field(@"integer")}, @[@"name"], YES),
            Tool(@"runtime_images", @"List loaded Objective-C runtime images, optionally filtered by query.", @{@"query": Field(@"string")}, @[], YES),
            Tool(@"network_list", @"List up to 50 recorded HTTP requests. Use each request ID with network_detail.", @{}, @[], YES),
            Tool(@"network_detail", @"Read a cached HTTP request/response body, including binary protobuf bytes. body_encoding is auto (UTF-8 or Base64), utf8, base64 or hex. request_offset/response_offset are separate byte cursors; body_limit is 1–131072 bytes (default 16384). Requires Allow App Data Read.",
                 @{@"id": idField, @"body_encoding": @{@"type": @"string", @"enum": @[@"auto", @"utf8", @"base64", @"hex"]}, @"body_limit": Field(@"integer"), @"request_offset": Field(@"integer"), @"response_offset": Field(@"integer")}, @[@"id"], YES),
            Tool(@"set_network_recording", @"Enable or disable the existing FLEX network recorder. This change can be undone.", @{@"enabled": Field(@"boolean")}, @[@"enabled"], NO),
            Tool(@"cookies_list", @"List cookie names, domains and expiry metadata. Cookie values are not returned.", @{}, @[], YES),
            Tool(@"sandbox_list", @"List a directory relative to the target app's sandbox. Omit path for its root.", @{@"path": Field(@"string")}, @[], YES),
            Tool(@"sandbox_read", @"Read a target-app sandbox file. encoding defaults to utf8; use base64 or hex for binary files such as SQLite. offset and limit are bytes; limit is at most 524288 (default 131072). Follow next_offset to reconstruct a file. tail=true cannot be combined with offset. Requires Allow App Data Read.",
                 @{@"path": Field(@"string"), @"encoding": @{@"type": @"string", @"enum": @[@"utf8", @"base64", @"hex"]}, @"offset": Field(@"integer"), @"limit": Field(@"integer"), @"tail": Field(@"boolean")}, @[@"path"], YES),
            Tool(@"sqlite_query", @"Query a SQLite database relative to the app sandbox, including current WAL data. Supply one read-only SQL statement; parameters is an optional positional array (string/number/null or {\"base64\":\"...\"} for BLOB). SELECT and schema-introspection PRAGMAs are supported; writes, ATTACH and extensions are blocked. limit is 1–500 rows (default 100); follow next_offset with a stable ORDER BY. BLOB/oversized cells return Base64, totalBytes and truncated; use SQL substr for larger values. Queries have a 0.5-second work budget. Requires Allow App Data Read.",
                 @{@"path": Field(@"string"), @"sql": Field(@"string"), @"parameters": @{@"type": @"array", @"items": @{}}, @"offset": Field(@"integer"), @"limit": Field(@"integer")}, @[@"path", @"sql"], YES),
            Tool(@"defaults_keys", @"List up to 100 NSUserDefaults keys without their values.", @{}, @[], YES),
            Tool(@"defaults_get", @"Read an NSUserDefaults value by key. Requires Allow App Data Read.", @{@"key": Field(@"string")}, @[@"key"], YES),
            Tool(@"keychain_list", @"List keychain account/service/group metadata; secret values are not returned. Requires Allow App Data Read.", @{}, @[], YES),
            Tool(@"set_view", @"Set a target view's hidden flag or alpha (0–1) by current view ID. This change can be undone.",
                 @{@"id": idField, @"hidden": Field(@"boolean"), @"alpha": number}, @[@"id"], NO),
            Tool(@"undo", @"Undo the last set_view or set_network_recording change made through this MCP runtime.", @{}, @[], NO),
            Tool(@"explorer_status", @"Read whether FLEX is visible, whether the target app is ready for gestures, and whether tool navigation is in progress.", @{}, @[], YES),
            Tool(@"show_explorer", @"Show the FLEX overlay. Does not connect to a Dylix AI chat.", @{}, @[], NO),
            Tool(@"hide_explorer", @"Hide the FLEX overlay and return to the target app.", @{}, @[], NO),
            Tool(@"open_tool", @"Open a supported FLEX tool using tool_id from tool_catalog. Then read flex_ui_state.", @{@"tool_id": Field(@"string")}, @[@"tool_id"], NO),
            Tool(@"navigate_back", @"Go back one page in the visible FLEX tool's navigation stack.", @{}, @[], NO),
            Tool(@"dismiss_tool", @"Dismiss the current FLEX tool, leaving the FLEX toolbar visible.", @{}, @[], NO),
            Tool(@"flex_ui_state", @"Read the visible FLEX tool page, element IDs and visible rows. Only rows with selectSupported=true can be selected.", @{}, @[], YES),
            Tool(@"select_row", @"Select a verified visible FLEX class/method-list row using id, section and row from flex_ui_state. Arbitrary method invocation is unavailable.",
                 @{@"id": idField, @"section": Field(@"integer"), @"row": Field(@"integer")}, @[@"id", @"section", @"row"], NO),
            Tool(@"set_search", @"Set the visible FLEX tool's native search field (at most 200 characters).", @{@"query": Field(@"string")}, @[@"query"], NO),
            Tool(@"flex_scroll", @"Scroll a visible FLEX-tool UIScrollView by its ID from flex_ui_state. pages must be greater than zero and at most 2.",
                 @{@"id": idField, @"direction": @{@"type": @"string", @"enum": @[@"up", @"down", @"left", @"right"]}, @"pages": number}, @[@"id", @"direction", @"pages"], NO),
            Tool(@"invoke_method", @"Invoke a fixed-arity Objective-C method. Use class_name for a class method, id for a current view/returned object, or omit both for the selected object. selector is required; arguments is a JSON array. Use {\"$ref\":\"object ID\"} or {\"$class\":\"ClassName\"} inside arguments for references. Supports objects, numeric scalars, BOOL, Class and SEL; pointer, block, struct and memory-management methods are unavailable. Requires Allow Control and Allow Method Invocation; the method executes app code and can change state or crash the host.",
                 @{@"class_name": Field(@"string"), @"id": idField, @"selector": Field(@"string"), @"arguments": @{@"type": @"array", @"items": @{}}}, @[@"selector"], NO),
            Tool(@"release_object", @"Release a retained object ID returned by invoke_method. References also expire when the service stops or method invocation is disabled.", @{@"id": idField}, @[@"id"], NO)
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
            @"serverInfo": @{@"name": @"FLEX MCP", @"version": @"0.4.0"},
            @"instructions": @"Tools operate only inside the foreground injected app. Read the screen after actions. Coordinates use windowBounds in points. Control tools require Allow Control; flex_network_detail, flex_sandbox_read, flex_sqlite_query, flex_defaults_get and flex_keychain_list require Allow App Data Read. Method calls additionally require Allow Method Invocation. Use flex_tool_catalog -> flex_open_tool -> flex_ui_state for FLEX navigation."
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
    NSString *operation = [@[@"flex_ui_state", @"flex_scroll"] containsObject:tool[@"name"]] ? tool[@"name"] : [tool[@"name"] substringFromIndex:5];
    if ([operation isEqual:@"capabilities"]) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(@{
            @"tools": [Tools() valueForKey:@"name"], @"controlEnabled": self.allowsControl ? @YES : @NO,
            @"appDataReadEnabled": self.allowsAppDataRead ? @YES : @NO,
            @"arbitraryMethodInvocation": self.allowsControl && self.allowsMethodInvocation ? @YES : @NO
        }, nil)))); return;
    }
    if (!self.allowsAppDataRead && [@[@"network_detail", @"sandbox_read", @"sqlite_query", @"defaults_get", @"keychain_list"] containsObject:operation]) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, @"请在手机 FLEX MCP 页面开启“允许读取应用数据”")))); return;
    }
    if (!self.allowsControl && ![tool[@"annotations"][@"readOnlyHint"] boolValue]) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, @"请在手机 FLEX MCP 页面开启“允许控制”")))); return;
    }
    if (!self.allowsMethodInvocation && [@[@"invoke_method", @"release_object"] containsObject:operation]) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, @"请在手机 FLEX MCP 页面开启“允许方法调用”")))); return;
    }
    @try {
        self.executor(operation, arguments, ^(NSDictionary *result, NSString *error) {
            if ([operation isEqual:@"tool_catalog"] && result && !error) {
                NSMutableDictionary *catalog = [result mutableCopy];
                catalog[@"arbitraryMethodInvocation"] = self.allowsControl && self.allowsMethodInvocation ? @YES : @NO;
                result = catalog;
            }
            complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(result, error))));
        });
    } @catch (NSException *exception) {
        complete(DXRemoteResponse(200, RPCResult(identifier, ToolResult(nil, [NSString stringWithFormat:@"FLEX operation failed (%@)", exception.name]))));
    }
}
@end
