// DylixCompilerEngine.h — non-UI build engine for the Dylix compiler core.
// Split out of Dylix App/main.m (a5564965): static helpers main.m:29-150 and
// the -runProof body main.m:559-856. The engine owns the whole pipeline —
// dlopen of the embedded toolchain, cc1/lld invocation, Logos (Perl),
// SDK selection (16.4 / 26.0 + C++ 16.4 header fallback), link, symbol
// stripping, ad-hoc signature verification, three-scheme .deb packaging —
// and reports progress/completion through blocks. It never touches UIKit:
// status text goes out through statusTextHandler, progress through
// buildProgress, the final report lands in lastReport (same dict as
// report.json). Call -build on the main thread; the work runs on a
// QOS_CLASS_USER_INITIATED queue, exactly as the original -runProof did.
// Do NOT port this engine to Swift (bridge decision (a), see TOOLCHAIN.md).

#import <Foundation/Foundation.h>

// main.m:83 — main-thread build-state guard. The controller checks this
// before wiring a build; the engine checks it again inside -build.
FOUNDATION_EXPORT BOOL TMCBuildIsRunning(void);

// Formerly static in main.m (projectConfig/sourcePaths, :135/:140), renamed
// and made visible so the thin controller can share project parsing.
FOUNDATION_EXPORT NSDictionary *DylixCompilerProjectConfig(NSString *root);
FOUNDATION_EXPORT NSArray<NSString *> *DylixCompilerSourcePaths(NSString *root);

@interface DylixCompilerEngine : NSObject

// Inputs (mirror the old CompilerController properties of the same names).
@property (nonatomic, copy) NSString *importedSource;
@property (nonatomic, copy) NSString *importedProject;
// nil keeps manual-build checkpoint behaviour; AI sets a session-only namespace.
@property (nonatomic, copy) NSString *checkpointCacheDirectory;

// Outputs / callbacks. buildProgress and statusTextHandler are always
// invoked on the main queue; buildCompletion is invoked once per build,
// on the main queue, except when a build is already running — then -build
// returns immediately through statusTextHandler and never calls it
// (same as the original -runProof early return).
@property (nonatomic, copy) void (^buildProgress)(NSString *label, double fraction);
@property (nonatomic, copy) void (^buildCompletion)(BOOL success);
@property (nonatomic, copy) void (^statusTextHandler)(NSString *text);

// Set from any thread (atomic); the worker loop polls it at the same
// boundaries the original did (before Logos, at each command boundary,
// before each packaging scheme).
@property (atomic) BOOL cancelRequested;

// State after a build. lastBuild is the Build-<uuid> directory,
// lastPackage the .deb path of the primary scheme (nil when unpackaged),
// lastReport the exact dictionary written to report.json.
@property (nonatomic, copy) NSString *lastBuild;
@property (nonatomic, copy) NSString *lastPackage;
@property (nonatomic) BOOL hasBuilt;
@property (nonatomic, copy) NSDictionary *lastReport;

// Starts a build. Safe to call only from the main thread.
- (void)build;

@end
