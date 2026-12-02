// DylixCore.h — umbrella header for the Dylix compiler core.
// DylixApp-Bridging-Header.h imports this ONE header (L1 adds that line;
// this file does not touch the bridging header itself).
//
// Exposed: engine + thin controller + Theos parser + .deb packaging +
// SDK selection + the small pipeline helpers the engine needs
// (output naming, archive import, runtime diagnostics, link-argument
// shaping, text links, navigation controller).
//
// NOT visible to Swift (by design): DylibSignature.h and PackageLinking.h
// define static C functions, which do not bridge. Swift uses
// DylixCompilerEngine / DylixCompiler instead; the signature check stays
// inside the engine, called at exactly the two original sites.

#import <Foundation/Foundation.h>

#import "DylixCompilerEngine.h"
#import "DylixCompilerController.h"
#import "DylixCompilerDependencies.h"
#import "TheosMakefile.h"
#import "DebPackage.h"
#import "SDKResources.h"
#import "OutputNaming.h"
#import "ArchiveImport.h"
#import "RuntimeDiagnostics.h"
#import "PackageLinking.h"
#import "DylibSignature.h"
#import "LinkSupport.h"
#import "GlassSupport.h"
