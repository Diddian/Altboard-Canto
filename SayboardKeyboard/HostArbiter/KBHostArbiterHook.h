// KBHostArbiterHook -- captures the host app's bundle ID from inside the keyboard
// extension on iOS 26.4+ by swizzling the private `_UIKeyboardArbiterClient`.
//
// Adapted from KeyboardHostBundleID by Muskupecli (MIT):
// https://github.com/Muskupecli/KeyboardHostBundleID
//
// Installs via `+load` at dyld image-load time -- strictly before the first
// keyboard-arbiter dispatch. Installing any later misses the initial
// destination change that carries the host bundle identifier.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface KBHostArbiterHook : NSObject

+ (nullable NSString *)lastCapturedHostBundleId;

+ (NSTimeInterval)lastCapturedAt;

+ (void)activeArbiterCheck;

@end

NS_ASSUME_NONNULL_END
