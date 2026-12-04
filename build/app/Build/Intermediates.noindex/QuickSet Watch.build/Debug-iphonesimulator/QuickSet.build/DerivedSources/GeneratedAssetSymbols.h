#import <Foundation/Foundation.h>

#if __has_attribute(swift_private)
#define AC_SWIFT_PRIVATE __attribute__((swift_private))
#else
#define AC_SWIFT_PRIVATE
#endif

/// The resource bundle ID.
static NSString * const ACBundleID AC_SWIFT_PRIVATE = @"com.thiagoaugusto.gymset";

/// The "AccentColor" asset catalog color resource.
static NSString * const ACColorNameAccentColor AC_SWIFT_PRIVATE = @"AccentColor";

/// The "BrandBlue" asset catalog color resource.
static NSString * const ACColorNameBrandBlue AC_SWIFT_PRIVATE = @"BrandBlue";

/// The "LaunchBackground" asset catalog color resource.
static NSString * const ACColorNameLaunchBackground AC_SWIFT_PRIVATE = @"LaunchBackground";

/// The "BestForWatch" asset catalog image resource.
static NSString * const ACImageNameBestForWatch AC_SWIFT_PRIVATE = @"BestForWatch";

/// The "CassetteTape" asset catalog image resource.
static NSString * const ACImageNameCassetteTape AC_SWIFT_PRIVATE = @"CassetteTape";

/// The "HistoryRoom" asset catalog image resource.
static NSString * const ACImageNameHistoryRoom AC_SWIFT_PRIVATE = @"HistoryRoom";

/// The "HistorySocks" asset catalog image resource.
static NSString * const ACImageNameHistorySocks AC_SWIFT_PRIVATE = @"HistorySocks";

/// The "HistorySweat" asset catalog image resource.
static NSString * const ACImageNameHistorySweat AC_SWIFT_PRIVATE = @"HistorySweat";

/// The "HomeRoutineBanner" asset catalog image resource.
static NSString * const ACImageNameHomeRoutineBanner AC_SWIFT_PRIVATE = @"HomeRoutineBanner";

/// The "HomeSpeechTail" asset catalog image resource.
static NSString * const ACImageNameHomeSpeechTail AC_SWIFT_PRIVATE = @"HomeSpeechTail";

/// The "HomeWordmark" asset catalog image resource.
static NSString * const ACImageNameHomeWordmark AC_SWIFT_PRIVATE = @"HomeWordmark";

/// The "MakerIllustration" asset catalog image resource.
static NSString * const ACImageNameMakerIllustration AC_SWIFT_PRIVATE = @"MakerIllustration";

/// The "OnboardingBench" asset catalog image resource.
static NSString * const ACImageNameOnboardingBench AC_SWIFT_PRIVATE = @"OnboardingBench";

/// The "SessionRingBackground" asset catalog image resource.
static NSString * const ACImageNameSessionRingBackground AC_SWIFT_PRIVATE = @"SessionRingBackground";

/// The "ShareAppIcon" asset catalog image resource.
static NSString * const ACImageNameShareAppIcon AC_SWIFT_PRIVATE = @"ShareAppIcon";

/// The "ShareCharacter" asset catalog image resource.
static NSString * const ACImageNameShareCharacter AC_SWIFT_PRIVATE = @"ShareCharacter";

/// The "TubeSocksPair" asset catalog image resource.
static NSString * const ACImageNameTubeSocksPair AC_SWIFT_PRIVATE = @"TubeSocksPair";

/// The "TubeSweatDrop" asset catalog image resource.
static NSString * const ACImageNameTubeSweatDrop AC_SWIFT_PRIVATE = @"TubeSweatDrop";

/// The "WorkoutSceneAmsterdam" asset catalog image resource.
static NSString * const ACImageNameWorkoutSceneAmsterdam AC_SWIFT_PRIVATE = @"WorkoutSceneAmsterdam";

/// The "WorkoutSceneThailand" asset catalog image resource.
static NSString * const ACImageNameWorkoutSceneThailand AC_SWIFT_PRIVATE = @"WorkoutSceneThailand";

#undef AC_SWIFT_PRIVATE
