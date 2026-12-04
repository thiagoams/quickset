#import <Foundation/Foundation.h>

#if __has_attribute(swift_private)
#define AC_SWIFT_PRIVATE __attribute__((swift_private))
#else
#define AC_SWIFT_PRIVATE
#endif

/// The resource bundle ID.
static NSString * const ACBundleID AC_SWIFT_PRIVATE = @"com.thiagoaugusto.gymset.Clip";

/// The "AccentColor" asset catalog color resource.
static NSString * const ACColorNameAccentColor AC_SWIFT_PRIVATE = @"AccentColor";

/// The "CassetteTape" asset catalog image resource.
static NSString * const ACImageNameCassetteTape AC_SWIFT_PRIVATE = @"CassetteTape";

/// The "HomeSpeechTail" asset catalog image resource.
static NSString * const ACImageNameHomeSpeechTail AC_SWIFT_PRIVATE = @"HomeSpeechTail";

/// The "SessionRingBackground" asset catalog image resource.
static NSString * const ACImageNameSessionRingBackground AC_SWIFT_PRIVATE = @"SessionRingBackground";

/// The "ShareAppIcon" asset catalog image resource.
static NSString * const ACImageNameShareAppIcon AC_SWIFT_PRIVATE = @"ShareAppIcon";

/// The "ShareCharacter" asset catalog image resource.
static NSString * const ACImageNameShareCharacter AC_SWIFT_PRIVATE = @"ShareCharacter";

/// The "WorkoutSceneAmsterdam" asset catalog image resource.
static NSString * const ACImageNameWorkoutSceneAmsterdam AC_SWIFT_PRIVATE = @"WorkoutSceneAmsterdam";

/// The "WorkoutSceneThailand" asset catalog image resource.
static NSString * const ACImageNameWorkoutSceneThailand AC_SWIFT_PRIVATE = @"WorkoutSceneThailand";

#undef AC_SWIFT_PRIVATE
