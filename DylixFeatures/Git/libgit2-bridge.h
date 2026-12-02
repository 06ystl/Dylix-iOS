// DylixFeatures/Git/libgit2-bridge.h
//
// Single import point for libgit2 in the new project.
//
// Dylix's Git code does not use a bridge header of its own: GitService.m
// does `#import <git2.h>` + `#import <git2/sys/errors.h>` and GitDiffView.m
// does `#import <git2.h>` directly. New code should import this header
// instead, so the include path and the libgit2 version live in one place.
//
// Build: see GIT_BUILD.md. In short, libgit2 1.9.7 is vendored C source at
// Vendor/libgit2 (already in the new tree, byte-identical to Dylix
// v1.1.1/a5564965) and is compiled to a static libgit2.a per platform with
// CMake (scripts/build_git.py in the Dylix source). The app target then
// needs: Header Search Paths += Vendor/libgit2/include, link libgit2.a,
// -liconv, Security.framework, CoreFoundation.framework. There is no shell
// `git` executable in the IPA; all Git work goes through this library.

#ifndef Dylix_libgit2_bridge_h
#define Dylix_libgit2_bridge_h

#import <git2.h>
#import <git2/sys/errors.h>

#endif /* Dylix_libgit2_bridge_h */
