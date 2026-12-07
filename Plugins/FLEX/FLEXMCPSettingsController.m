#import "FLEXMCPSettingsController.h"
#import "FLEXMCPServer.h"
#import "FLEXMCPPreferences.h"
#import "FLEXMCPCocosBridge.h"
#import "FLEXDylixRuntime.h"
#import "FLEXManager.h"
#import "FLEXManager+Private.h"
#import "FLEXUtility.h"
#import <ifaddrs.h>
#import <arpa/inet.h>

static UIViewController *ExplorerController(void) {
    FLEXManager *manager = FLEXManager.sharedManager;
    if (manager.isHidden) return nil;
    UIViewController *controller = [FLEXUtility topViewControllerInWindow:manager.explorerWindow];
    return [controller isKindOfClass:UINavigationController.class] ? ((UINavigationController *)controller).visibleViewController : controller;
}

static NSDictionary *ExplorerStatus(BOOL navigating) {
    FLEXManager *manager = FLEXManager.sharedManager;
    BOOL visible = !manager.isHidden;
    UIViewController *controller = ExplorerController();
    return @{@"flexVisible": @(visible), @"targetReady": @(!visible && !navigating),
             @"uiTransitioning": @(navigating), @"controller": controller ? NSStringFromClass(controller.class) : @"",
             @"canGoBack": @(controller.navigationController.viewControllers.count > 1)};
}

@interface FLEXMCPSettingsController ()
@property (nonatomic) FLEXMCPServer *server;
@property (nonatomic) NSTimer *timer;
@property (nonatomic) NSString *address;
@property (nonatomic) NSUInteger port;
@end

@implementation FLEXMCPSettingsController
+ (FLEXMCPServer *)sharedServer {
    static FLEXMCPServer *server;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        FLEXDylixRuntime *runtime = [FLEXDylixRuntime new];
        __block BOOL navigating = NO;
        __block NSUInteger navigationGeneration = 0;
        server = [[FLEXMCPServer alloc] initWithExecutor:^(NSString *operation, NSDictionary *arguments, FLEXMCPCompletion complete) {
            if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
                complete(nil, @"请将目标 App 保持在前台并解锁设备"); return;
            }
            if ([operation isEqual:@"cocos_status"]) { complete([FLEXMCPCocosBridge status], nil); return; }
            if ([operation isEqual:@"cocos_eval"]) { [FLEXMCPCocosBridge evaluateScript:arguments[@"script"] completion:complete]; return; }
            if ([operation isEqual:@"explorer_status"]) { complete(ExplorerStatus(navigating), nil); return; }
            if (navigating) { complete(nil, @"FLEX 页面正在切换，请稍后重新读取 explorer_status"); return; }
            FLEXManager *manager = FLEXManager.sharedManager;
            if ([operation isEqual:@"show_explorer"] || [operation isEqual:@"hide_explorer"]) {
                if ([operation isEqual:@"show_explorer"]) [manager showExplorer]; else [manager hideExplorer];
                complete(ExplorerStatus(NO), nil); return;
            }
            if ([operation isEqual:@"open_tool"] || [operation isEqual:@"navigate_back"] || [operation isEqual:@"dismiss_tool"]) {
                UIViewController *visible = ExplorerController();
                if ([visible isKindOfClass:UIAlertController.class]) { complete(nil, @"请先人工处理当前 FLEX 弹窗"); return; }
                if ([operation isEqual:@"navigate_back"]) {
                    if (visible.navigationController.viewControllers.count < 2) { complete(nil, @"当前 FLEX 页没有可以返回的上一页"); return; }
                    [visible.navigationController popViewControllerAnimated:NO];
                    complete(ExplorerStatus(NO), nil); return;
                }
                NSString *error = nil;
                UIViewController *tool = [operation isEqual:@"open_tool"] ? [runtime controllerForTool:arguments[@"tool_id"] error:&error] : nil;
                if ([operation isEqual:@"open_tool"] && !tool) { complete(nil, error); return; }
                navigating = YES;
                NSUInteger generation = navigationGeneration;
                dispatch_block_t finish = ^{
                    if (generation != navigationGeneration) { complete(nil, @"FLEX 页面操作已取消"); return; }
                    navigating = NO; complete(ExplorerStatus(NO), nil);
                };
                [manager dismissAnyPresentedTools:^{
                    if (generation != navigationGeneration) { complete(nil, @"FLEX 页面操作已取消"); return; }
                    if (tool) [manager presentEmbeddedTool:tool completion:^(UINavigationController *nav) { finish(); }];
                    else finish();
                }];
                return;
            }
            if ([operation isEqual:@"gesture"]) {
                [FLEXManager.sharedManager hideExplorer];
                [runtime performGesture:arguments completion:complete];
            } else {
                NSString *error = nil;
                NSDictionary *result = [runtime execute:operation arguments:arguments error:&error];
                complete(result, error);
            }
        }];
        server.cancelPendingOperations = ^{
            navigationGeneration++; navigating = NO; [runtime cancelPendingInput]; [FLEXMCPCocosBridge cancel];
        };
        // A foreground app hosts the listener. Never keep a game alive in the background.
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [server stop];
            server.allowsControl = NO;
            server.allowsAppDataRead = NO;
            server.allowsMethodInvocation = NO;
        }];
    });
    return server;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"FLEX MCP";
    self.server = [self.class sharedServer];
    NSArray *groups = [FLEXMCPPreferences toolGroupsFromDefaults:NSUserDefaults.standardUserDefaults];
    if (groups) self.server.enabledToolGroups = [NSSet setWithArray:groups];
    NSDictionary *saved = [FLEXMCPPreferences listenerFromDefaults:NSUserDefaults.standardUserDefaults];
    self.port = saved[@"port"] ? [saved[@"port"] unsignedIntegerValue] : 8788;
    self.address = saved[@"address"];
    if (!self.address.length) {
        self.address = @"127.0.0.1";
        struct ifaddrs *interfaces = NULL;
        if (getifaddrs(&interfaces) == 0) {
            for (struct ifaddrs *entry = interfaces; entry; entry = entry->ifa_next) {
                if (!entry->ifa_addr || entry->ifa_addr->sa_family != AF_INET || strcmp(entry->ifa_name, "en0")) continue;
                char address[INET_ADDRSTRLEN];
                if (inet_ntop(AF_INET, &((struct sockaddr_in *)entry->ifa_addr)->sin_addr, address, sizeof(address))) {
                    self.address = [NSString stringWithUTF8String:address]; break;
                }
            }
            freeifaddrs(interfaces);
        }
    }
    NSString *token = [FLEXMCPPreferences accessToken:nil];
    if (token) [self.server useAccessToken:token];
    if (self.server.endpoint) {
        NSURL *endpoint = [NSURL URLWithString:self.server.endpoint];
        self.address = endpoint.host; self.port = endpoint.port.unsignedIntegerValue;
    }
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    [self refresh];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.timer invalidate]; self.timer = nil;
}
- (void)refresh { if (!self.presentedViewController) [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 6 : section == 1 ? FLEXMCPServer.toolGroups.count : 4;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"服务" : section == 1 ? @"工具分组" : @"连接";
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section == 1) {
        NSArray *tools = self.server.toolsForClient;
        NSUInteger bytes = [NSJSONSerialization dataWithJSONObject:@{@"tools": tools} options:0 error:nil].length;
        return [NSString stringWithFormat:@"当前可用 %lu 项，工具列表约 %.1f KB。关闭不需要的分组可减少加载内容，修改后请在 MCP 客户端重新连接刷新列表。", (unsigned long)tools.count, bytes / 1024.0];
    }
    return section == 0 ? @"仅控制当前 App。进入后台后服务停止，地址、端口和令牌会保留。手势执行时会自动收起 FLEX。" : @"点击地址或令牌可复制。令牌仅在手动刷新时更换，刷新后旧令牌立即失效。";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    if (index.section == 1) {
        NSDictionary *group = FLEXMCPServer.toolGroups[index.row];
        cell.textLabel.text = group[@"title"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"共 %lu 项，受上方权限开关控制", (unsigned long)[group[@"operations"] count]];
        UISwitch *toggle = [UISwitch new]; toggle.tag = index.row;
        toggle.on = [self.server.enabledToolGroups containsObject:group[@"id"]];
        [toggle addTarget:self action:@selector(toggleToolGroup:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if (index.section == 0 && (index.row == 0 || index.row >= 3)) {
        BOOL service = index.row == 0;
        BOOL dataRead = index.row == 4;
        BOOL methodInvocation = index.row == 5;
        cell.textLabel.text = service ? @"开启 MCP 服务" : dataRead ? @"允许读取应用数据" : methodInvocation ? @"允许方法与脚本调用" : @"允许控制";
        if (methodInvocation) cell.detailTextLabel.text = @"调用会执行 App 代码，可能修改数据或导致闪退。";
        UISwitch *toggle = [UISwitch new];
        toggle.on = service ? [@[@"starting", @"running"] containsObject:self.server.state] : dataRead ? self.server.allowsAppDataRead : methodInvocation ? self.server.allowsMethodInvocation : self.server.allowsControl;
        [toggle addTarget:self action:service ? @selector(toggleService:) : dataRead ? @selector(toggleDataRead:) : methodInvocation ? @selector(toggleMethodInvocation:) : @selector(toggleControl:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (index.section == 0 && index.row == 1) {
        cell.textLabel.text = @"状态";
        cell.detailTextLabel.text = @{@"stopped": @"已停止", @"starting": @"正在启动", @"running": @"运行中", @"failed": @"启动失败，请检查地址或端口"}[self.server.state];
    } else if (index.section == 0) {
        cell.textLabel.text = @"监听地址与端口";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@:%lu", self.address, (unsigned long)self.port];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = @[@"MCP 地址", @"访问令牌", @"刷新访问令牌", @"收起 FLEX，返回 App"][index.row];
        cell.detailTextLabel.text = index.row == 0 ? [self connectionAddress] : index.row == 1 ? (self.server.token ?: @"令牌读取失败，请开启服务重试") : nil;
    }
    return cell;
}
- (void)message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"FLEX MCP" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)toggleService:(UISwitch *)toggle {
    if (toggle.on) {
        NSError *error = nil;
        NSString *token = [FLEXMCPPreferences accessToken:&error];
        if (!token) { toggle.on = NO; [self message:error.localizedDescription]; return; }
        [self.server useAccessToken:token];
        if (![FLEXMCPPreferences saveAddress:self.address port:self.port defaults:NSUserDefaults.standardUserDefaults]) {
            toggle.on = NO; [self message:@"监听配置保存失败，请重试"]; return;
        }
        if (![self.server startAddress:self.address port:self.port error:&error]) [self message:error.localizedDescription];
    } else {
        [self.server stop];
    }
    [self refresh];
}
- (void)toggleControl:(UISwitch *)toggle { self.server.allowsControl = toggle.on; }
- (void)toggleDataRead:(UISwitch *)toggle { self.server.allowsAppDataRead = toggle.on; }
- (void)toggleMethodInvocation:(UISwitch *)toggle { self.server.allowsMethodInvocation = toggle.on; }
- (void)toggleToolGroup:(UISwitch *)toggle {
    NSString *identifier = FLEXMCPServer.toolGroups[toggle.tag][@"id"];
    NSMutableSet *groups = [self.server.enabledToolGroups mutableCopy];
    if (toggle.on) [groups addObject:identifier]; else [groups removeObject:identifier];
    if (![FLEXMCPPreferences saveToolGroups:[[groups allObjects] sortedArrayUsingSelector:@selector(compare:)] defaults:NSUserDefaults.standardUserDefaults]) {
        toggle.on = !toggle.on; [self message:@"工具分组保存失败，请重试"]; return;
    }
    self.server.enabledToolGroups = groups; [self refresh];
}
- (NSString *)connectionAddress {
    return self.server.endpoint ?: [NSString stringWithFormat:@"http://%@:%lu/mcp", self.address, (unsigned long)self.port];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    [table deselectRowAtIndexPath:index animated:YES];
    if (index.section == 1) return;
    if (index.section == 2) {
        if (index.row == 3) { [FLEXManager.sharedManager hideExplorer]; return; }
        if (index.row == 2) {
            NSError *error = nil;
            NSString *token = [FLEXMCPPreferences refreshAccessToken:&error];
            if (!token) { [self message:error.localizedDescription]; return; }
            [self.server useAccessToken:token];
            [self refresh]; [self message:@"访问令牌已刷新，请更新客户端配置"]; return;
        }
        NSString *text = index.row == 0 ? [self connectionAddress] : self.server.token;
        if (text.length) { UIPasteboard.generalPasteboard.string = text; [self message:@"已复制"]; }
    } else if (index.row == 2) {
        if ([@[@"running", @"starting"] containsObject:self.server.state]) { [self message:@"请先关闭服务，再修改监听地址与端口"]; return; }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"监听地址与端口" message:@"填写本机或局域网 IPv4，端口范围 1024–65535。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text = self.address; field.placeholder = @"IPv4 地址"; field.keyboardType = UIKeyboardTypeDecimalPad; }];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text = @(self.port).stringValue; field.placeholder = @"端口"; field.keyboardType = UIKeyboardTypeNumberPad; }];
        [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSString *port = alert.textFields[1].text;
            struct in_addr address;
            if (inet_pton(AF_INET, alert.textFields[0].text.UTF8String, &address) != 1 || !port.length ||
                [port rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound || port.integerValue < 1024 || port.integerValue > 65535) {
                [self message:@"地址或端口无效"]; return;
            }
            if (![FLEXMCPPreferences saveAddress:alert.textFields[0].text port:port.integerValue defaults:NSUserDefaults.standardUserDefaults]) {
                [self message:@"监听配置保存失败，请重试"]; return;
            }
            self.address = alert.textFields[0].text; self.port = port.integerValue; [self refresh];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
@end
