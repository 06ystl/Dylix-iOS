// Prompt Hub client and WebKit UI adapted from Dylix v1.1.4. The
// bridge passes text to the Minis editor without enabling the legacy agent.
#import "TFAIPromptHub.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
NSString *const TFAIPromptHubBaseURL = @"https://dylib.cn/hub/";
static NSError *HubError(NSInteger code, NSString *message, NSDictionary *response) {
    return [NSError errorWithDomain:@"Dylix.PromptHub"
                               code:code
                           userInfo:@{
                               NSLocalizedDescriptionKey : message ?: @"合集请求失败",
                               @"response" : response ?: @{}
                           }];
}
static NSMutableDictionary *HubKeyQuery(void) {
    return [@{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : @"cn.dylix.prompt-hub",
        (__bridge id)kSecAttrAccount : @"device-v1"
    } mutableCopy];
}
static NSDictionary *HubReadKey(NSError **error) {
    NSMutableDictionary *q = HubKeyQuery();
    q[(__bridge id)kSecReturnData] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef item = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)q, &item);
    if (status == errSecItemNotFound)
        return @{};
    if (status != errSecSuccess) {
        if (error)
            *error = HubError(status, @"无法读取合集钥匙串，请解锁设备后重试。", nil);
        return nil;
    }
    id data = CFBridgingRelease(item);
    id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![value isKindOfClass:NSDictionary.class]) {
        if (error)
            *error = HubError(1, @"合集设备配置损坏，请检查钥匙串。", nil);
        return nil;
    }
    return value;
}
static BOOL HubWriteKey(NSDictionary *value, NSError **error) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:error];
    if (!data)
        return NO;
    NSMutableDictionary *q = HubKeyQuery();
    OSStatus status =
        SecItemUpdate((__bridge CFDictionaryRef)q, (__bridge CFDictionaryRef) @{(__bridge id)kSecValueData : data});
    if (status == errSecItemNotFound) {
        q[(__bridge id)kSecValueData] = data;
        q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
        status = SecItemAdd((__bridge CFDictionaryRef)q, NULL);
    }
    if (status != errSecSuccess && error)
        *error = HubError(status, @"无法保存合集设备令牌，请检查签名的钥匙串权限。", nil);
    return status == errSecSuccess;
}
static NSString *HubPath(NSURL *url) {
    if (!url)
        return @"";
    return [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES].percentEncodedPath ?: @"";
}
static NSString *HubRootPath(NSURL *url) {
    NSString *path = HubPath(url);
    return [path hasSuffix:@"/"] ? path : [path stringByAppendingString:@"/"];
}
BOOL TFAIPromptHubTrustedURL(NSURL *url, NSURL *base) {
    return [url.scheme.lowercaseString isEqual:@"https"] &&
           [url.host.lowercaseString isEqual:base.host.lowercaseString] &&
           [(url.port ?: @443) isEqual:(base.port ?: @443)] && !url.user.length && !url.password.length &&
           [HubPath(url) hasPrefix:HubRootPath(base)];
}
BOOL TFAIPromptHubTrustedMessage(WKScriptMessage *message, NSURL *page, NSURL *base) {
    WKSecurityOrigin *o = message.frameInfo.securityOrigin;
    NSURL *source = message.frameInfo.request.URL;
    return message.frameInfo.mainFrame && [o.protocol.lowercaseString isEqual:@"https"] &&
           [o.host.lowercaseString isEqual:base.host.lowercaseString] &&
           (o.port == 0 || o.port == (base.port ?: @443).integerValue) && TFAIPromptHubTrustedURL(source, base) &&
           [source.path isEqual:page.path];
}
// Bound response bytes during transfer, before JSON parsing; refuse redirects.
@interface TFHubTransfer : NSObject <NSURLSessionDataDelegate>
@property NSURLSession *session;
@property NSMutableData *data;
@property NSURLResponse *response;
@property NSError *failure;
@property(copy) void (^completion)(NSData *, NSURLResponse *, NSError *);
+ (void)start:(NSURLRequest *)request completion:(void (^)(NSData *, NSURLResponse *, NSError *))completion;
@end
@implementation TFHubTransfer
+ (void)start:(NSURLRequest *)request completion:(void (^)(NSData *, NSURLResponse *, NSError *))completion {
    TFHubTransfer *transfer = [self new];
    transfer.data = [NSMutableData new];
    transfer.completion = completion;
    NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    c.timeoutIntervalForRequest = 25;
    c.timeoutIntervalForResource = 40;
    c.HTTPShouldSetCookies = NO;
    c.URLCache = nil;
    transfer.session = [NSURLSession sessionWithConfiguration:c delegate:transfer delegateQueue:nil];
    [[transfer.session dataTaskWithRequest:request] resume];
}
- (void)URLSession:(NSURLSession *)s
                          task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response
                    newRequest:(NSURLRequest *)request
             completionHandler:(void (^)(NSURLRequest *))handler {
    handler(nil);
}
- (void)URLSession:(NSURLSession *)s
              dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response
     completionHandler:(void (^)(NSURLSessionResponseDisposition))handler {
    self.response = response;
    if (response.expectedContentLength > 524288) {
        self.failure = HubError(413, @"合集响应超过 512 KiB，已拒绝加载。", nil);
        handler(NSURLSessionResponseCancel);
    } else
        handler(NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (self.data.length + data.length > 524288) {
        self.failure = HubError(413, @"合集响应超过 512 KiB，已拒绝加载。", nil);
        [task cancel];
    } else
        [self.data appendData:data];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (self.completion)
        self.completion(self.data, self.response, self.failure ?: error);
    self.completion = nil;
    [self.session finishTasksAndInvalidate];
    self.session = nil;
}
@end
@interface TFAIPromptHubClient ()
@property NSURL *baseURL;
@property NSMutableArray *tokenWaiters;
@end
@implementation TFAIPromptHubClient
+ (instancetype)shared {
    static id client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      client = [[self alloc] initWithBaseURL:[NSURL URLWithString:TFAIPromptHubBaseURL]];
    });
    return client;
}
- (instancetype)initWithBaseURL:(NSURL *)url {
    if ((self = [super init]))
        _baseURL = url;
    return self;
}
- (void)raw:(NSString *)method
          path:(NSString *)path
          body:(NSDictionary *)body
         token:(NSString *)token
    completion:(TFHubCompletion)completion {
    NSURL *url = [NSURL URLWithString:[@"api/v1/" stringByAppendingString:path] relativeToURL:self.baseURL].absoluteURL;
    if (!TFAIPromptHubTrustedURL(url, self.baseURL)) {
        completion(nil, HubError(1, @"合集服务地址无效，必须使用同域 HTTPS。", nil));
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    r.HTTPMethod = method;
    r.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if (token.length)
        [r setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    if (body) {
        NSError *e = nil;
        r.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:&e];
        if (e) {
            completion(nil, e);
            return;
        }
        [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [TFHubTransfer
             start:r
        completion:^(NSData *data, NSURLResponse *response, NSError *error) {
          NSDictionary *result = nil;
          NSInteger status =
              [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
          NSError *e = error;
          if (!e && data.length > 524288)
              e = HubError(1, @"合集响应过大，已拒绝加载。", nil);
          if (!e) {
              id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
              if ([json isKindOfClass:NSDictionary.class])
                  result = json;
              if (status < 200 || status >= 300) {
                  NSString *message =
                      [result[@"message"] isKindOfClass:NSString.class]
                          ? result[@"message"]
                          : [NSString
                                stringWithFormat:@"合集服务请求失败（HTTP %ld）。请确认服务器已部署。", (long)status];
                  e = HubError(status, message, result);
              } else if (!result)
                  e = HubError(1, @"合集服务未返回有效 JSON，请检查服务器配置。", nil);
          }
          if (error && ![error.domain isEqual:@"Dylix.PromptHub"])
              e = HubError(error.code,
                           [NSString stringWithFormat:@"无法连接提示词合集：%@", error.localizedDescription], nil);
          dispatch_async(dispatch_get_main_queue(), ^{
            completion(result, e);
          });
        }];
}
- (void)token:(void (^)(NSString *, NSError *))completion {
    NSAssert(NSThread.isMainThread, @"Hub token state is main-thread confined");
    NSError *error = nil;
    NSDictionary *saved = HubReadKey(&error);
    if (error) {
        completion(nil, error);
        return;
    }
    NSString *token = [saved[@"token"] isKindOfClass:NSString.class] ? saved[@"token"] : nil;
    if (token.length && [saved[@"expires_at"] doubleValue] > NSDate.date.timeIntervalSince1970 + 60) {
        completion(token, nil);
        return;
    }
    if (self.tokenWaiters) {
        [self.tokenWaiters addObject:[completion copy]];
        return;
    }
    self.tokenWaiters = [NSMutableArray arrayWithObject:[completion copy]];
    NSString *device = [saved[@"device_id"] isKindOfClass:NSString.class] ? saved[@"device_id"] : nil;
    if (![[NSUUID alloc] initWithUUIDString:device])
        device = NSUUID.UUID.UUIDString;
    NSString *secret = [saved[@"device_secret"] isKindOfClass:NSString.class]
                           ? saved[@"device_secret"]
                           : [NSUUID.UUID.UUIDString stringByAppendingString:NSUUID.UUID.UUIDString];
    if (!HubWriteKey(@{@"device_id" : device, @"device_secret" : secret}, &error)) {
        NSArray *waiters = self.tokenWaiters;
        self.tokenWaiters = nil;
        for (void (^cb)(NSString *, NSError *) in waiters)
            cb(nil, error);
        return;
    }
    [self raw:@"POST"
              path:@"device/token"
              body:@{@"device_id" : device, @"device_secret" : secret}
             token:nil
        completion:^(NSDictionary *result, NSError *e) {
          NSString *t = [result[@"token"] isKindOfClass:NSString.class] ? result[@"token"] : nil;
          NSNumber *expiry = [result[@"expires_at"] isKindOfClass:NSNumber.class] ? result[@"expires_at"] : nil;
          if (!e && (!t.length || t.length > 256 || expiry.doubleValue <= NSDate.date.timeIntervalSince1970))
              e = HubError(1, @"服务端设备令牌无效。", nil);
          if (!e)
              HubWriteKey(@{@"device_id" : device, @"device_secret" : secret, @"token" : t, @"expires_at" : expiry},
                          &e);
          NSArray *waiters = self.tokenWaiters;
          self.tokenWaiters = nil;
          for (void (^cb)(NSString *, NSError *) in waiters)
              cb(e ? nil : t, e);
        }];
}
- (void)authorized:(NSString *)method
              path:(NSString *)path
              body:(NSDictionary *)body
             retry:(BOOL)retry
        completion:(TFHubCompletion)completion {
    [self token:^(NSString *token, NSError *error) {
      if (error) {
          completion(nil, error);
          return;
      }
      [self raw:method
                path:path
                body:body
               token:token
          completion:^(NSDictionary *result, NSError *e) {
            if (e.code == 401 && [e.domain isEqual:@"Dylix.PromptHub"] && retry) {
                NSError *ke = nil;
                NSMutableDictionary *key = [HubReadKey(&ke) mutableCopy];
                if (!ke) {
                    [key removeObjectForKey:@"token"];
                    [key removeObjectForKey:@"expires_at"];
                    HubWriteKey(key, &ke);
                }
                if (ke) {
                    completion(nil, ke);
                    return;
                }
                [self authorized:method path:path body:body retry:NO completion:completion];
            } else
                completion(result, e);
          }];
    }];
}
- (void)request:(NSString *)method
           path:(NSString *)path
           body:(NSDictionary *)body
     completion:(TFHubCompletion)completion {
    dispatch_async(dispatch_get_main_queue(), ^{
      [self authorized:method path:path body:body retry:YES completion:completion];
    });
}
- (void)openURL:(TFHubCompletion)completion {
    [self request:@"GET"
              path:@"hub/url"
              body:nil
        completion:^(NSDictionary *r, NSError *e) {
          if (e) {
              completion(nil, e);
              return;
          }
          NSURL *u = [r[@"url"] isKindOfClass:NSString.class] ? [NSURL URLWithString:r[@"url"]] : nil;
          NSString *path = HubPath(u), *root = HubRootPath(self.baseURL);
          NSString *tail = [path substringFromIndex:MIN(root.length, path.length)];
          NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"^[a-f0-9]{32}/$"
                                                                                 options:0
                                                                                   error:nil];
          if (!e && (!TFAIPromptHubTrustedURL(u, self.baseURL) || u.query.length || u.fragment.length ||
                     ![regex numberOfMatchesInString:tail options:0 range:NSMakeRange(0, tail.length)] ||
                     ![r[@"expires_at"] isKindOfClass:NSNumber.class] ||
                     [r[@"expires_at"] doubleValue] <= NSDate.date.timeIntervalSince1970))
              e = HubError(1, @"服务端返回了无效或已过期的合集地址。", nil);
          completion(e ? nil : r, e);
        }];
}
- (void)webCookie:(void (^)(NSHTTPCookie *, NSError *))completion {
    [self token:^(NSString *token, NSError *e) {
      if (e) {
          completion(nil, e);
          return;
      }
      NSHTTPCookie *cookie = [NSHTTPCookie cookieWithProperties:@{
          NSHTTPCookieName : @"dylix_hub",
          NSHTTPCookieValue : token,
          NSHTTPCookieDomain : self.baseURL.host,
          NSHTTPCookiePath : HubRootPath(self.baseURL),
          NSHTTPCookieSecure : @"TRUE",
          NSHTTPCookieSameSitePolicy : NSHTTPCookieSameSiteStrict,
          @"HttpOnly" : @"TRUE",
          NSHTTPCookieExpires : [NSDate dateWithTimeIntervalSinceNow:3600]
      }];
      completion(cookie, cookie ? nil : HubError(1, @"无法初始化合集访问凭据。", nil));
    }];
}
@end

static NSString *TFHubNormalize(NSString *body) {
    NSMutableString *s = [[(body ?: @"") stringByReplacingOccurrencesOfString:@"<!-- dylix-persona:begin -->"
                                                                   withString:@""] mutableCopy];
    [s replaceOccurrencesOfString:@"<!-- dylix-persona:end -->"
                       withString:@""
                          options:0
                            range:NSMakeRange(0, s.length)];
    for (NSString *z in @[ @"\u200b", @"\u200c", @"\u200d", @"\ufeff" ])
        [s replaceOccurrencesOfString:z withString:@"" options:0 range:NSMakeRange(0, s.length)];
    // Explicit, locale-independent rules shared with hub PHP; ASCII case only.
    NSMutableString *out = [NSMutableString new];
    NSString *from = @"，。！？；：、【】（）《》“”‘’", *to = @",.!?;:,[]()<>\"\"''";
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        NSRange r = [from rangeOfString:[NSString stringWithCharacters:&c length:1]];
        if (r.location != NSNotFound)
            c = [to characterAtIndex:r.location];
        else if (c == 0x3000)
            c = ' ';
        else if (c >= 0xff01 && c <= 0xff5e)
            c -= 0xfee0;
        if (c >= 'A' && c <= 'Z')
            c += 32;
        [out appendFormat:@"%C", c];
    }
    NSRegularExpression *ws = [NSRegularExpression regularExpressionWithPattern:@"[\\s\\p{Z}]+" options:0 error:nil];
    return [[ws stringByReplacingMatchesInString:out options:0 range:NSMakeRange(0, out.length) withTemplate:@" "]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static NSString *TFHubContentHash(NSString *body) {
    NSData *data = [TFHubNormalize(body) dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hash = [NSMutableString new];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++)
        [hash appendFormat:@"%02x", digest[i]];
    return hash;
}

static void HubAlert(UIViewController *vc, NSString *title, NSString *message) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}
static NSString *const HubNicknameKey = @"Dylix.PromptHub.Nickname";
static NSUInteger HubCharacters(NSString *s) {
    return [s lengthOfBytesUsingEncoding:NSUTF32LittleEndianStringEncoding] / 4;
}
static void HubNickname(UIViewController *vc, void (^completion)(NSString *)) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"上传昵称"
                                                               message:@"公开显示，最多 20 字。请勿填写个人敏感信息。"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
      f.text = [NSUserDefaults.standardUserDefaults stringForKey:HubNicknameKey];
      f.placeholder = @"昵称";
      f.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction
                     actionWithTitle:@"保存"
                               style:UIAlertActionStyleDefault
                             handler:^(UIAlertAction *action) {
                               NSString *name = [a.textFields.firstObject.text
                                   stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                               if (!name.length || HubCharacters(name) > 20) {
                                   HubAlert(vc, @"昵称无效", @"请填写 1–20 字的昵称。");
                                   return;
                               }
                               [NSUserDefaults.standardUserDefaults setObject:name forKey:HubNicknameKey];
                               if (completion)
                                   completion(name);
                             }]];
    [vc presentViewController:a animated:YES completion:nil];
}

static void HubPublish(UIViewController *vc, NSString *name, NSString *body, NSString *nickname, BOOL allowSimilar) {
    NSMutableDictionary *payload =
        [@{@"name" : name, @"summary" : @"", @"body" : body, @"nickname" : nickname} mutableCopy];
    if (allowSimilar)
        payload[@"allow_similar"] = @YES;
    [TFAIPromptHubClient.shared
           request:@"POST"
              path:@"prompts"
              body:payload
        completion:^(NSDictionary *result, NSError *error) {
          NSDictionary *response = error.userInfo[@"response"];
          if (!allowSimilar && error.code == 409 && [response[@"error"] isEqual:@"similar_confirmation_required"]) {
              UIAlertController *dialog = [UIAlertController alertControllerWithTitle:@"合集内已有相近的正文"
                                                                              message:@"仍要公开上传这份提示词吗？"
                                                                       preferredStyle:UIAlertControllerStyleAlert];
              [dialog addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
              [dialog addAction:[UIAlertAction actionWithTitle:@"仍要上传"
                                                         style:UIAlertActionStyleDestructive
                                                       handler:^(UIAlertAction *action) {
                                                         HubPublish(vc, name, body, nickname, YES);
                                                       }]];
              [vc presentViewController:dialog animated:YES completion:nil];
              return;
          }
          if (error) {
              HubAlert(vc, error.code == 409 ? @"合集内已有相同提示词" : @"上传失败", error.localizedDescription);
              return;
          }
          id identifier = result[@"id"];
          if ((!([identifier isKindOfClass:NSString.class] && [identifier length]) &&
               ![identifier isKindOfClass:NSNumber.class]) ||
              ![result[@"content_hash"] isEqual:TFHubContentHash(body)]) {
              HubAlert(vc, @"上传结果无效", @"服务端未返回有效记录或内容校验不一致。");
              return;
          }
          HubAlert(vc, @"已公开上传", @"提示词已加入合集。");
        }];
}

void TFAIPromptHubPublishDraft(UIViewController *vc, NSString *name, NSString *body) {
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length || HubCharacters(name) > 50 || [body lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 65536 ||
        !TFHubNormalize(body).length) {
        HubAlert(vc, @"无法上传", @"请填写名称和正文。名称最多 50 字，正文最多 64 KiB。");
        return;
    }
    void (^confirm)(NSString *) = ^(NSString *nickname) {
      NSString *message = [NSString
          stringWithFormat:@"公开显示名称和完整正文，上传昵称为「%@」。请确认正文不含密钥或私人信息。", nickname];
      UIAlertController *dialog =
          [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"上传「%@」？", name]
                                              message:message
                                       preferredStyle:UIAlertControllerStyleAlert];
      [dialog addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
      [dialog addAction:[UIAlertAction actionWithTitle:@"公开上传"
                                                 style:UIAlertActionStyleDestructive
                                               handler:^(UIAlertAction *action) {
                                                 HubPublish(vc, name, body, nickname, NO);
                                               }]];
      [vc presentViewController:dialog animated:YES completion:nil];
    };
    NSString *nickname = [NSUserDefaults.standardUserDefaults stringForKey:HubNicknameKey];
    if (nickname.length)
        confirm(nickname);
    else
        HubNickname(vc, confirm);
}

// A weak handler breaks WKUserContentController -> page ownership.
@interface TFHubBridge : NSObject <WKScriptMessageHandler>
@property(nonatomic, weak) id<WKScriptMessageHandler> target;
@end
@implementation TFHubBridge
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.target userContentController:controller didReceiveScriptMessage:message];
}
@end
@interface TFPromptHubPage : UIViewController <WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate>
@property WKWebView *web;
@property NSURL *pageURL;
@property UILabel *notice;
@property UIActivityIndicatorView *spinner;
@property BOOL loading, importing;
@property(copy) void (^imported)(NSString *, NSString *);
@end
@implementation TFPromptHubPage
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"提示词合集";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                      target:self
                                                      action:@selector(reloadHub)];
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    config.preferences.javaScriptCanOpenWindowsAutomatically = NO;
    TFHubBridge *bridge = [TFHubBridge new];
    bridge.target = self;
    [config.userContentController addScriptMessageHandler:bridge name:@"dylixPromptHub"];
    self.web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    self.web.navigationDelegate = self;
    self.web.UIDelegate = self;
    self.web.translatesAutoresizingMaskIntoConstraints = NO;
    self.web.opaque = NO;
    self.web.backgroundColor = UIColor.systemGroupedBackgroundColor;
    [self.view addSubview:self.web];
    self.notice = [UILabel new];
    self.notice.numberOfLines = 0;
    self.notice.textAlignment = NSTextAlignmentCenter;
    self.notice.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.notice.adjustsFontForContentSizeCategory = YES;
    self.notice.textColor = UIColor.secondaryLabelColor;
    self.notice.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.notice];
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.spinner];
    [NSLayoutConstraint activateConstraints:@[
        [self.web.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.web.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.web.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.web.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.notice.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [self.notice.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [self.notice.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.spinner.bottomAnchor constraintEqualToAnchor:self.notice.topAnchor constant:-16]
    ]];
    [self reloadHub];
}
- (void)dealloc {
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"dylixPromptHub"];
}
- (void)failed:(NSError *)error {
    self.loading = NO;
    [self.spinner stopAnimating];
    self.notice.hidden = NO;
    self.notice.text = [NSString stringWithFormat:@"%@\n\n点击右上角刷新重试。", error.localizedDescription];
    self.web.hidden = YES;
}
- (void)reloadHub {
    if (self.loading)
        return;
    self.loading = YES;
    self.notice.hidden = NO;
    self.notice.text = @"正在连接提示词合集…";
    self.web.hidden = YES;
    [self.spinner startAnimating];
    __weak typeof(self) weak = self;
    [TFAIPromptHubClient.shared openURL:^(NSDictionary *r, NSError *e) {
      if (!weak)
          return;
      if (e) {
          [weak failed:e];
          return;
      }
      weak.pageURL = [NSURL URLWithString:r[@"url"]];
      [TFAIPromptHubClient.shared webCookie:^(NSHTTPCookie *cookie, NSError *error) {
        if (error) {
            [weak failed:error];
            return;
        }
        [weak.web.configuration.websiteDataStore.httpCookieStore
                    setCookie:cookie
            completionHandler:^{
              [weak.web loadRequest:[NSURLRequest requestWithURL:weak.pageURL]];
            }];
      }];
    }];
}
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation {
    self.loading = NO;
    self.web.hidden = NO;
    self.notice.hidden = YES;
    [self.spinner stopAnimating];
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (error.code != NSURLErrorCancelled)
        [self failed:error];
}
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self failed:error];
}
- (void)webView:(WKWebView *)web
    decidePolicyForNavigationResponse:(WKNavigationResponse *)response
                      decisionHandler:(void (^)(WKNavigationResponsePolicy))handler {
    NSHTTPURLResponse *r = [response.response isKindOfClass:NSHTTPURLResponse.class] ? (id)response.response : nil;
    if (r.statusCode >= 400) {
        handler(WKNavigationResponsePolicyCancel);
        [self failed:[NSError errorWithDomain:@"Dylix.PromptHub"
                                         code:r.statusCode
                                     userInfo:@{
                                         NSLocalizedDescriptionKey : r.statusCode == 401 || r.statusCode == 410
                                             ? @"合集访问凭据或地址已过期，请刷新重新获取。"
                                             : @"合集网页加载失败，请稍后刷新。"
                                     }]];
    } else
        handler(WKNavigationResponsePolicyAllow);
}
- (void)webView:(WKWebView *)web
    decidePolicyForNavigationAction:(WKNavigationAction *)action
                    decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    BOOL allowed = TFAIPromptHubTrustedURL(action.request.URL, TFAIPromptHubClient.shared.baseURL) &&
                   action.targetFrame.mainFrame && [action.request.URL.path isEqual:self.pageURL.path] &&
                   [action.request.HTTPMethod isEqual:@"GET"] && !action.shouldPerformDownload;
    handler(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (WKWebView *)webView:(WKWebView *)web
    createWebViewWithConfiguration:(WKWebViewConfiguration *)config
               forNavigationAction:(WKNavigationAction *)action
                    windowFeatures:(WKWindowFeatures *)features {
    return nil;
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (self.importing || !TFAIPromptHubTrustedMessage(message, self.pageURL, TFAIPromptHubClient.shared.baseURL) ||
        ![message.body isKindOfClass:NSDictionary.class] || ![message.body[@"type"] isEqual:@"import"])
        return;
    NSString *remote = message.body[@"id"];
    if (![remote isKindOfClass:NSString.class] || !remote.length || remote.length > 20 ||
        [remote rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound)
        return;
    self.importing = YES;
    [TFAIPromptHubClient.shared
           request:@"GET"
              path:[@"prompts/" stringByAppendingString:remote]
              body:nil
        completion:^(NSDictionary *result, NSError *error) {
          self.importing = NO;
          if (error) {
              HubAlert(self, @"下载失败", error.localizedDescription);
              return;
          }
          NSString *name = [result[@"name"] isKindOfClass:NSString.class] ? result[@"name"] : @"";
          NSString *body = [result[@"body"] isKindOfClass:NSString.class] ? result[@"body"] : @"";
          NSString *digest = [result[@"content_hash"] isKindOfClass:NSString.class] ? result[@"content_hash"] : @"";
          if (!name.length || HubCharacters(name) > 50 || !body.length ||
              [body lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 65536 ||
              (digest.length && ![digest isEqualToString:TFHubContentHash(body)])) {
              HubAlert(self, @"下载失败", @"提示词内容无效或完整性校验失败。");
              return;
          }
          UIAlertController *preview = [UIAlertController
              alertControllerWithTitle:name
                               message:@"载入后可在编辑器查看完整正文，保存后才会生效。现有正文草稿将被替换。"
                        preferredStyle:UIAlertControllerStyleAlert];
          [preview addAction:[UIAlertAction actionWithTitle:@"继续浏览" style:UIAlertActionStyleCancel handler:nil]];
          [preview addAction:[UIAlertAction
                                 actionWithTitle:@"载入草稿"
                                           style:UIAlertActionStyleDefault
                                         handler:^(UIAlertAction *action) {
                                           [TFAIPromptHubClient.shared
                                                  request:@"POST"
                                                     path:[NSString stringWithFormat:@"prompts/%@/download", remote]
                                                     body:@{}
                                               completion:^(NSDictionary *count, NSError *reportError){
                                               }];
                                           if (self.imported)
                                               self.imported(name, body);
                                         }]];
          [self presentViewController:preview animated:YES completion:nil];
        }];
}
@end

UIViewController *TFAIPromptHubDraftController(void (^imported)(NSString *, NSString *)) {
    TFPromptHubPage *page = [TFPromptHubPage new];
    page.imported = imported;
    return page;
}
