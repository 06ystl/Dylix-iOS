// Run the production MCP/HTTP implementation with a deterministic runtime fixture.
#import <Foundation/Foundation.h>
#import "FLEXMCPServer.h"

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
        NSError *error = nil;
        if (![server startAddress:@"127.0.0.1" port:argc > 1 ? atoi(argv[1]) : 18788 error:&error]) {
            fprintf(stderr, "%s\n", error.localizedDescription.UTF8String); return 1;
        }
        NSData *config = [NSJSONSerialization dataWithJSONObject:@{@"url": server.endpoint, @"token": server.token} options:0 error:nil];
        printf("%s\n", [[NSString alloc] initWithData:config encoding:NSUTF8StringEncoding].UTF8String);
        fflush(stdout);
        [NSRunLoop.mainRunLoop addPort:[NSMachPort port] forMode:NSDefaultRunLoopMode];
        [NSRunLoop.mainRunLoop run];
    }
}
