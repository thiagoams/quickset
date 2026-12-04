#import <Foundation/Foundation.h>

#if __has_attribute(swift_private)
#define AC_SWIFT_PRIVATE __attribute__((swift_private))
#else
#define AC_SWIFT_PRIVATE
#endif

/// The resource bundle ID.
static NSString * const ACBundleID AC_SWIFT_PRIVATE = @"com.thiagoaugusto.gymset.watchkitapp";

/// The "AccentColor" asset catalog color resource.
static NSString * const ACColorNameAccentColor AC_SWIFT_PRIVATE = @"AccentColor";

/// The "HomeSpeechTail" asset catalog image resource.
static NSString * const ACImageNameHomeSpeechTail AC_SWIFT_PRIVATE = @"HomeSpeechTail";

/// The "HomeWordmark" asset catalog image resource.
static NSString * const ACImageNameHomeWordmark AC_SWIFT_PRIVATE = @"HomeWordmark";

/// The "SessionRingBackground" asset catalog image resource.
static NSString * const ACImageNameSessionRingBackground AC_SWIFT_PRIVATE = @"SessionRingBackground";

/// The "WorkoutSceneAmsterdam" asset catalog image resource.
static NSString * const ACImageNameWorkoutSceneAmsterdam AC_SWIFT_PRIVATE = @"WorkoutSceneAmsterdam";

/// The "WorkoutSceneThailand" asset catalog image resource.
static NSString * const ACImageNameWorkoutSceneThailand AC_SWIFT_PRIVATE = @"WorkoutSceneThailand";

#undef AC_SWIFT_PRIVATE
