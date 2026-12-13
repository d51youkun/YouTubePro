#import <UIKit/UIKit.h>

// YouTubePro 1.2.0 download module (Download.m).
// Plain ObjC only: no CydiaSubstrate / ElleKit, no private headers.
// Settings/history live in the com.dvntm.ytlite suite.

NS_ASSUME_NONNULL_BEGIN

/// Present the download manager (job list, progress, cancel, delete).
/// `from` may be nil, in which case the current top view controller is used.
extern void YTProDLPresentManager(UIViewController * _Nullable from);

/// Fetch formats for `videoID` from the InnerTube player API, present a
/// quality/format picker (最高画質 / 1080p / 720p / 480p / 360p / 音声のみ),
/// then download, mux video+audio when needed, and save to Photos
/// (audio-only is saved to Documents with a share-sheet option).
/// `title` and `from` may be nil.
extern void YTProDLStartForVideoID(NSString * _Nullable videoID,
                                   NSString * _Nullable title,
                                   UIViewController * _Nullable from);

NS_ASSUME_NONNULL_END
