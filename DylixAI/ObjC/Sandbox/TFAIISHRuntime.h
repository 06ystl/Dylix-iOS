#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
/// One persistent Linux filesystem shared by chats; process handles remain chat-owned.
/// No host subprocess, shell fallback, or live project mount.
///
/// v2.1: this class is a thin façade. The implementation forwards to
/// DylixSandboxBridge (Swift), which runs everything on the ONE live
/// execution chain (ISHExecutionCoordinator's kernel, the shared PTY
/// session table, DylixToolBatch/DylixToolTiers). The previous in-class kernel runtime was gated behind a
/// compile-time macro never defined for the app target, so it was
/// compiled out of this app entirely; it has been removed and
/// `available` is now the live-chain check.
///
/// Methods with no remaining callers were dropped from this header in
/// v2.1 (attachDirectory, the openTerminal/writeTerminal/resizeTerminal/
/// terminalReplay/closeTerminal terminal-job API — the base terminal is
/// the only terminal UI — scheduleRootVersion, environmentInventory,
/// scheduleMaintenance, deleteEnvironmentSnapshot, cancelMaintenance;
/// the Swift DylixISHEnvironment/DylixRootCatalog own those surfaces).
@interface TFAIISHRuntime : NSObject
+ (instancetype)shared;
+ (BOOL)available;
+ (NSDictionary *)executeSchema;
+ (NSDictionary *)importSchema;
+ (NSDictionary *)exportSchema;
+ (NSArray<NSDictionary *> *)processSchemas;
+ (BOOL)developerToolsAvailable;
+ (BOOL)reverseToolsAvailable;
- (void)installPackage:(NSString *)identifier session:(NSString *)session completion:(void(^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (void)toolInventory:(NSString *)session completion:(void(^)(NSDictionary *))completion;
- (void)uninstallTool:(NSString *)identifier session:(NSString *)session completion:(void(^)(NSDictionary *,NSError *))completion;
- (void)installReverseTools:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (void)analyzeBinaryFile:(NSURL *)file arguments:(NSDictionary *)arguments session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (void)installDeveloperTools:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (void)performProcess:(NSString *)operation arguments:(NSDictionary *)arguments session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (void)preview:(NSString *)processID port:(NSInteger)port path:(NSString *)path session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (BOOL)ownsPreviewURL:(NSURL *)url process:(NSString *)processID session:(NSString *)session;
- (NSArray<NSDictionary *> *)processes:(NSString *)session;
- (void)configureSessionTitle:(NSString *)title session:(NSString *)session;
- (void)terminalContext:(NSString *)session process:(nullable NSString *)processID completion:(void (^)(NSDictionary *))completion;
- (void)configureProject:(nullable NSString *)root session:(NSString *)session;
- (void)prepareSession:(NSString *)session completion:(void (^)(NSError *_Nullable))completion;
- (void)execute:(NSString *)command session:(NSString *)session timeout:(NSTimeInterval)timeout
        output:(void (^_Nullable)(NSData *))output completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (void)cancelCommands:(NSString *)session;
- (NSDictionary *)status:(NSString *)session;
/// Explicit UI import: bounded text-only project snapshot, no overwrite or host writes.
- (void)importProjectCopy:(NSString *)root session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
/// Copies only explicitly selected local files into guest /workspace/imports, through the VFS.
- (void)importFile:(NSURL *)file name:(NSString *)name session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (void)exportFile:(NSString *)path session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
/// VFS-only browsing and bounded UTF-8 editing. Never touches host project paths.
- (void)fileOperation:(NSString *)operation path:(NSString *)path arguments:(NSDictionary *)arguments session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
/// Structured guest executable, raw stdin/stdout/stderr, never a host subprocess.
- (void)openStdio:(NSString *)executable arguments:(NSArray<NSString *> *)arguments session:(NSString *)session completion:(void (^)(NSString *_Nullable,NSError *_Nullable))completion;
- (void)openStdio:(NSString *)executable arguments:(NSArray<NSString *> *)arguments environment:(NSDictionary<NSString *,NSString *> *)environment session:(NSString *)session completion:(void (^)(NSString *_Nullable,NSError *_Nullable))completion;
- (void)stdio:(NSString *)identifier input:(NSData *_Nullable)input session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable,NSError *_Nullable))completion;
- (BOOL)isStdioRunning:(NSString *)identifier session:(NSString *)session;
- (void)closeStdio:(NSString *)identifier session:(NSString *)session;
@end

FOUNDATION_EXPORT NSNotificationName const TFAIISHTerminalOutput;
FOUNDATION_EXPORT NSNotificationName const TFAIISHStatusChanged;
NS_ASSUME_NONNULL_END
