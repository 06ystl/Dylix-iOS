// Run the production MCP/HTTP implementation with a deterministic runtime fixture.
#import <Foundation/Foundation.h>
#import "FLEXMCPServer.h"

static void PrintConfig(FLEXMCPServer *server) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"url": server.endpoint, @"token": server.token} options:0 error:nil];
    printf("%s\n", [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
    fflush(stdout);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        __attribute__((objc_precise_lifetime)) FLEXMCPServer *server = [[FLEXMCPServer alloc] initWithExecutor:^(NSString *operation, NSDictionary *arguments, FLEXMCPCompletion complete) {
            NSCAssert(NSThread.isMainThread, @"Runtime executor must run on main thread");
            if ([operation isEqual:@"capture_screen"]) {
                complete(@{@"imageBase64": @"aW1hZ2U=", @"mime": @"image/jpeg", @"windowBounds": @"{{0, 0}, {390, 844}}"}, nil);
            } else if ([operation isEqual:@"hit_test"]) {
                complete(nil, @"fixture: no visible window");
            } else if ([operation isEqual:@"sandbox_read"] && [arguments[@"path"] isEqual:@"large.txt"]) {
                complete(@{@"text": [@"" stringByPaddingToLength:400000 withString:@"a" startingAtIndex:0]}, nil);
            } else {
                complete(@{@"operation": operation, @"arguments": arguments}, nil);
            }
        }];
        server.allowsControl = argc > 2 && strstr(argv[2], "control");
        server.allowsAppDataRead = argc > 2 && strstr(argv[2], "data");
        server.allowsMethodInvocation = argc > 2 && strstr(argv[2], "methods");
        NSError *error = nil;
        NSUInteger port = argc > 1 ? atoi(argv[1]) : 18788;
        if (![server startAddress:@"127.0.0.1" port:port error:&error]) {
            fprintf(stderr, "%s\n", error.localizedDescription.UTF8String); return 1;
        }
        PrintConfig(server);
        // Test-only manual controls, outside the production MCP surface.
        [NSFileHandle fileHandleWithStandardInput].readabilityHandler = ^(NSFileHandle *input) {
            NSData *data = input.availableData;
            if (!data.length) { input.readabilityHandler = nil; return; }
            NSString *command = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([command isEqual:@"restart"]) {
                    [server stop];
                    [server startAddress:@"127.0.0.1" port:port error:nil];
                    [NSTimer scheduledTimerWithTimeInterval:.01 repeats:YES block:^(NSTimer *timer) {
                        if ([server.state isEqual:@"running"]) { [timer invalidate]; PrintConfig(server); }
                        else if ([server.state isEqual:@"failed"]) { [timer invalidate]; puts("{\"error\":\"listener failed\"}"); fflush(stdout); }
                    }];
                    return;
                } else if ([command isEqual:@"rotate"]) {
                    [server useAccessToken:NSUUID.UUID.UUIDString];
                } else if ([command hasPrefix:@"groups:"]) {
                    NSString *names = [command substringFromIndex:7];
                    server.enabledToolGroups = names.length ? [NSSet setWithArray:[names componentsSeparatedByString:@","]] : [NSSet set];
                } else if ([command hasPrefix:@"permissions:"]) {
                    NSString *names = [command substringFromIndex:12];
                    server.allowsControl = [names containsString:@"control"];
                    server.allowsAppDataRead = [names containsString:@"data"];
                    server.allowsMethodInvocation = [names containsString:@"methods"];
                }
                PrintConfig(server);
            });
        };
        [NSRunLoop.mainRunLoop addPort:[NSMachPort port] forMode:NSDefaultRunLoopMode];
        [NSRunLoop.mainRunLoop run];
    }
}
