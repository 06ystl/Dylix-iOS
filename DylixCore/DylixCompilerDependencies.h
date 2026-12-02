// DylixCompilerDependencies.h — C functions the engine CALLS but does NOT own.
// These are declarations only, with signatures copied verbatim from the old
// tree. No stubs: the implementations must arrive with their owning lanes
// before DylixCore can link. Until then DylixCore compiles (headers only)
// but does not link — that is the honest state, not a silent gap.
//
//   TFScreenAwakeSet        — old: App/AI/Background/TFScreenAwake.h
//                             (main-thread, idempotent wake-lock ownership).
//   TFAIBuild*              — old: App/AI/Agent/TFAIBuildCheckpoint.h
//                             (object-checkpoint cache: fingerprint /
//                             restore / save). The engine only uses them for
//                             the checkpoint resume path; a build still
//                             completes without a cache hit, exactly as before.
// Neither file exists in dylix-new yet (verified 2026-11-11: no hits for
// TFScreenAwake / TFAIBuildCheckpoint / DXResourceStore in the new tree).

#import <Foundation/Foundation.h>

FOUNDATION_EXPORT void TFScreenAwakeSet(NSString *reason, BOOL active);

FOUNDATION_EXPORT NSString *TFAIBuildInputFingerprint(NSString *root, NSDictionary *config);
FOUNDATION_EXPORT BOOL TFAIBuildRestoreObject(NSString *fingerprint, NSArray *arguments,
                                             NSString *root, NSString *build,
                                             NSString *object, NSString *cache);
FOUNDATION_EXPORT void TFAIBuildSaveObject(NSString *fingerprint, NSArray *arguments,
                                          NSString *root, NSString *build,
                                          NSString *object, NSString *cache);
