#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^FLEXMCPCompletion)(NSDictionary * _Nullable result, NSString * _Nullable error);
typedef void (^FLEXMCPExecutor)(NSString *operation, NSDictionary *arguments, FLEXMCPCompletion completion);

/// Stateless Streamable HTTP MCP. The server and executor run on the main queue.
@interface FLEXMCPServer : NSObject
@property (nonatomic, readonly) NSString *state;
@property (nonatomic, readonly, nullable) NSString *endpoint;
@property (nonatomic, readonly, nullable) NSString *token;
@property (nonatomic) BOOL allowsControl;
@property (nonatomic) BOOL allowsAppDataRead;
@property (nonatomic) BOOL allowsMethodInvocation;
@property (nonatomic, copy) NSSet<NSString *> *enabledToolGroups;
@property (nonatomic, copy, nullable) dispatch_block_t cancelPendingOperations;
+ (NSArray<NSDictionary *> *)toolGroups;
- (NSArray<NSDictionary *> *)toolsForClient;
- (instancetype)initWithExecutor:(FLEXMCPExecutor)executor;
- (BOOL)startAddress:(NSString *)address port:(NSUInteger)port error:(NSError **)error;
/// Replace only after the caller has saved the token successfully.
- (void)useAccessToken:(NSString *)token;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
