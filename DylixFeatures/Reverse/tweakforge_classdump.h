// DylixFeatures/Reverse/tweakforge_classdump.h
//
// C ABI header for REipa's in-process class-dump static library
// (libtweakforge_classdump.a, crate `tweakforge-classdump`).
//
// Dylix has no such header: App/AI/ClassDump/TFAIClassDump.m declares the
// functions inline with `extern`. This header is transcribed from those
// declarations plus the Rust definitions in
// DylixFeatures/Reverse/REipa/bridge/src/lib.rs (now Vendor/REipa/bridge/src/lib.rs), so callers have one typed
// header instead of per-file externs. Signatures are unchanged.
//
//   int tf_classdump_visit_bytes(const unsigned char *data, size_t len,
//       void *context,
//       int (*emit)(const unsigned char *chunk, size_t chunk_len, void *context),
//       char **error);
//     Streams one @interface/@end declaration per emit() call. Returns 1 on
//     success, 0 on failure (with *error set; free with tf_classdump_free).
//     emit() must return non-zero to continue, 0 to stop.
//   char *tf_classdump_bytes(const unsigned char *data, size_t len,
//       char **error);
//     Whole-output variant. Returns NULL on failure (*error set).
//     Caller frees a non-NULL return with tf_classdump_free.
//   void tf_classdump_free(char *value);
//     Frees strings returned by the two functions above (and *error).
//     Safe to call with NULL.
//
// Limits enforced by the Rust side (bridge/src/lib.rs): input 32 bytes to
// 4 GB; encrypted images rejected (cryptid != 0); at most 1,000,000
// declarations; one declaration at most 4 MB; whole output at most 256 MB.
// The parser only recovers Objective-C metadata; it never loads or executes
// the image. Standalone protocol definitions and Swift-only declarations are
// not emitted.

#ifndef Dylix_tweakforge_classdump_h
#define Dylix_tweakforge_classdump_h

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

int tf_classdump_visit_bytes(const unsigned char *data, size_t len,
    void *context,
    int (*emit)(const unsigned char *chunk, size_t chunk_len, void *context),
    char **error);
char *tf_classdump_bytes(const unsigned char *data, size_t len, char **error);
void tf_classdump_free(char *value);

#ifdef __cplusplus
}
#endif

#endif /* Dylix_tweakforge_classdump_h */
