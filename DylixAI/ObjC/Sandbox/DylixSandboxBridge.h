//
//  DylixSandboxBridge.h
//  DylixApp
//
//  v2.1: hand-written declaration of the Swift @objc bridge
//  (Agent/ISH/DylixSandboxBridge.swift) for ObjC consumers that do not
//  import the generated Dylix-Swift.h (the TFAIISHRuntime façade and
//  DXRemoteWorkspace). If the generated header is already visible, it
//  wins and this declaration is skipped — same pattern as
//  DylixTerminalPresenter.h (U1).
//

#import <Foundation/Foundation.h>

#if __has_include("Dylix-Swift.h")
#import "Dylix-Swift.h"
#else

NS_ASSUME_NONNULL_BEGIN

@interface DylixSandboxBridge : NSObject
+ (void)wireUp;
+ (BOOL)available;
+ (void)prepareSession:(NSString *)session completion:(void (^)(NSError *_Nullable))completion;
+ (void)configureProject:(nullable NSString *)root session:(NSString *)session;
+ (void)configureSessionTitle:(nullable NSString *)title session:(NSString *)session;
+ (void)terminalContext:(NSString *)session process:(nullable NSString *)process completion:(void (^)(NSDictionary *))completion;
+ (NSDictionary *)status:(NSString *)session;
+ (void)cancelCommands:(NSString *)session;
+ (void)execute:(NSString *)command session:(NSString *)session timeout:(NSTimeInterval)timeout
         output:(void (^_Nullable)(NSData *))output completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (NSArray<NSDictionary *> *)processes:(NSString *)session;
+ (void)performProcess:(NSString *)operation arguments:(NSDictionary *)arguments session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)preview:(NSString *)process port:(NSInteger)port path:(NSString *)path session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (BOOL)ownsPreviewURL:(NSURL *)url process:(NSString *)process session:(NSString *)session;
+ (void)fileOperation:(NSString *)operation path:(NSString *)path arguments:(NSDictionary *)arguments session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)importFile:(NSURL *)file name:(NSString *)name session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)exportFile:(NSString *)path session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)importProjectCopy:(NSString *)root session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)analyzeBinaryFile:(NSURL *)file arguments:(NSDictionary *)arguments session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)installPackage:(NSString *)identifier session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)installDeveloperTools:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)installReverseTools:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)uninstallTool:(NSString *)identifier session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)toolInventory:(NSString *)session completion:(void (^)(NSDictionary *))completion;
+ (void)openStdio:(NSString *)executable arguments:(NSArray<NSString *> *)arguments environment:(NSDictionary<NSString *, NSString *> *)environment session:(NSString *)session completion:(void (^)(NSString *_Nullable, NSError *_Nullable))completion;
+ (void)stdio:(NSString *)identifier input:(nullable NSData *)input session:(NSString *)session completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (BOOL)isStdioRunning:(NSString *)identifier session:(NSString *)session;
+ (void)closeStdio:(NSString *)identifier session:(NSString *)session;
+ (void)remotePerform:(NSString *)operation arguments:(NSDictionary *)arguments session:(NSString *)session device:(NSString *)device completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
+ (void)remoteRevokeDevice:(nullable NSString *)device;
+ (BOOL)remoteAllowed:(NSString *)session;
+ (void)setRemoteAllowed:(BOOL)allowed session:(NSString *)session;
@end

NS_ASSUME_NONNULL_END

#endif
