#import <UIKit/UIKit.h>

// [merge-v2 U1 / J1] ObjC declaration for the Swift terminal presenter
// (iSH/DylixTerminalPresenter.swift): the one bridge from ObjC surfaces
// to the base ISHTerminalView and the Swift Linux management pages.
// Prefer the generated Swift interface header when it is available;
// the hand declaration below mirrors the same @objc class and is only
// used when the generated header is not on the search path.
#if __has_include("Dylix-Swift.h")
#import "Dylix-Swift.h"
#else
NS_ASSUME_NONNULL_BEGIN
@interface DylixTerminalPresenter : NSObject
+ (UIViewController *)terminalControllerWithSessionID:(nullable NSString *)sessionID projectRoot:(nullable NSString *)projectRoot initCommand:(nullable NSString *)initCommand;
+ (UIViewController *)environmentController;
+ (UIViewController *)rootVersionController;
+ (UIViewController *)toolInstallController;
+ (UIViewController *)personaListController;
@end
NS_ASSUME_NONNULL_END
#endif
