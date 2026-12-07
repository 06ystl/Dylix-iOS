#import "FLEXMCPSettingsController.h"
#import "FLEXMCPServer.h"
#import "FLEXDylixRuntime.h"
#import "FLEXManager.h"
#import <ifaddrs.h>
#import <arpa/inet.h>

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
        server = [[FLEXMCPServer alloc] initWithExecutor:^(NSString *operation, NSDictionary *arguments, FLEXMCPCompletion complete) {
            if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
                complete(nil, @"请将目标 App 保持在前台并解锁设备"); return;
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
        server.cancelPendingOperations = ^{ [runtime cancelPendingInput]; };
        // A foreground app hosts the listener. Never keep a game alive in the background.
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [server stop];
            server.allowsControl = NO;
        }];
    });
    return server;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"FLEX MCP";
    self.server = [self.class sharedServer];
    self.port = 8788;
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
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section == 0 ? 4 : 3; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return section == 0 ? @"服务" : @"连接"; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return section == 0 ? @"仅控制当前 App。进入后台后服务停止；重新开启会生成新令牌。手势执行时会自动收起 FLEX。" : @"点击地址或令牌可复制。电脑与手机连接同一局域网，客户端使用 HTTP MCP 和 Bearer 令牌。";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    if (index.section == 0 && (index.row == 0 || index.row == 3)) {
        BOOL service = index.row == 0;
        cell.textLabel.text = service ? @"开启 MCP 服务" : @"允许控制";
        UISwitch *toggle = [UISwitch new];
        toggle.on = service ? [@[@"starting", @"running"] containsObject:self.server.state] : self.server.allowsControl;
        [toggle addTarget:self action:service ? @selector(toggleService:) : @selector(toggleControl:) forControlEvents:UIControlEventValueChanged];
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
        cell.textLabel.text = @[@"MCP 地址", @"访问令牌", @"收起 FLEX，返回 App"][index.row];
        cell.detailTextLabel.text = index.row == 0 ? (self.server.endpoint ?: @"开启服务后显示") : index.row == 1 ? (self.server.token ?: @"开启服务后生成") : nil;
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
        if (![self.server startAddress:self.address port:self.port error:&error]) [self message:error.localizedDescription];
    } else {
        [self.server stop];
    }
    [self refresh];
}
- (void)toggleControl:(UISwitch *)toggle { self.server.allowsControl = toggle.on; }
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)index {
    [table deselectRowAtIndexPath:index animated:YES];
    if (index.section == 1) {
        if (index.row == 2) { [FLEXManager.sharedManager hideExplorer]; return; }
        NSString *text = index.row == 0 ? self.server.endpoint : self.server.token;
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
            self.address = alert.textFields[0].text; self.port = port.integerValue; [self refresh];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
@end
