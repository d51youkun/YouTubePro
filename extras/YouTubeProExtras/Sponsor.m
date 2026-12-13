// Sponsor.m — YouTubePro 1.2.0 SponsorBlock module.
//
// Plain Objective-C runtime swizzling only: no CydiaSubstrate / ElleKit,
// no private headers. Built with -fobjc-arc, iOS 14+, and only
// UIKit / Foundation / AVFoundation.
//
// Integration (main tweak):
//   extern void YTProSponsorInstall(void);
//   extern NSArray<NSDictionary<NSString *, NSString *> *> *
//       YTProSponsorCategories(void);
//   Call YTProSponsorInstall() once from the tweak constructor.
//   The main tweak publishes the playing video's ID by writing it to the
//   com.dvntm.ytlite defaults suite under the key "ytproCurrentVideoID";
//   this module polls that key (0.5 s timer) and fetches segments when
//   it changes.
//
// Settings (suite com.dvntm.ytlite):
//   sponsorBlock              BOOL     default ON
//   sponsorBlockCategories    [String] default: all known categories
//                                      (see YTProSponsorCategories)
//   sponsorBlockMinDuration   double   default 0 (seconds; segments
//                                      shorter than this are not skipped)
// Defaults are supplied via -registerDefaults: plus in-code fallbacks,
// so a value already persisted by the settings UI / user plist wins.
//
// Segments come from the public SponsorBlock API
// (https://sponsor.ajay.app/api/skipSegments). All known categories are
// fetched in one request and filtered locally at skip time, so toggling
// categories in settings takes effect immediately without a refetch.
// Results are cached per videoID in memory and in the defaults suite
// (key "sponsorBlockCacheV1"); entries are fresh for 24 h (1 h when the
// video has no segments), after which they are refreshed in the
// background while the stale copy stays in use.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <math.h>

#pragma mark - Constants

static NSString *const kSponsorSuite = @"com.dvntm.ytlite";

static NSString *const kSponsorEnabledKey = @"sponsorBlock";
static NSString *const kSponsorCategoriesKey = @"sponsorBlockCategories";
static NSString *const kSponsorMinDurationKey = @"sponsorBlockMinDuration";
static NSString *const kSponsorCurrentVideoIDKey = @"ytproCurrentVideoID";
static NSString *const kSponsorCacheKey = @"sponsorBlockCacheV1";

static const NSTimeInterval kSponsorPollInterval = 0.5;
static const NSTimeInterval kSponsorCacheTTL = 24.0 * 60.0 * 60.0;
static const NSTimeInterval kSponsorEmptyCacheTTL = 60.0 * 60.0;
static const NSTimeInterval kSponsorFetchCooldown = 60.0;
static const NSTimeInterval kSponsorSkipGuardInterval = 5.0;
static const NSUInteger kSponsorMaxCacheEntries = 100;
static const NSUInteger kSponsorMaxSegments = 500;

#pragma mark - Categories

// Order matches the default value of sponsorBlockCategories.
NSArray<NSDictionary<NSString *, NSString *> *> *YTProSponsorCategories(void) {
    return @[
        @{@"key": @"sponsor",        @"titleJA": @"スポンサー"},
        @{@"key": @"selfpromo",      @"titleJA": @"自己宣伝"},
        @{@"key": @"interaction",    @"titleJA": @"いいね・登録の呼びかけ"},
        @{@"key": @"intro",          @"titleJA": @"イントロ"},
        @{@"key": @"outro",          @"titleJA": @"アウトロ"},
        @{@"key": @"preview",        @"titleJA": @"プレビュー"},
        @{@"key": @"music_offtopic", @"titleJA": @"音楽以外の部分"},
        @{@"key": @"filler",         @"titleJA": @"余談（フィラー）"},
        @{@"key": @"poi_highlight",  @"titleJA": @"ハイライト"},
    ];
}

static NSArray<NSString *> *YTProSponsorKnownKeys(void) {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSDictionary<NSString *, NSString *> *category in YTProSponsorCategories()) {
        [keys addObject:category[@"key"]];
    }
    return [keys copy];
}

#pragma mark - Settings

static NSUserDefaults *YTProSponsorDefaults(void) {
    static NSUserDefaults *defaults = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        defaults = [[NSUserDefaults alloc] initWithSuiteName:kSponsorSuite];
        // Volatile defaults only: never overwrites a persisted value.
        [defaults registerDefaults:@{
            kSponsorEnabledKey: @YES,
            kSponsorCategoriesKey: YTProSponsorKnownKeys(),
            kSponsorMinDurationKey: @0.0,
        }];
    });
    return defaults;
}

static BOOL YTProSponsorEnabled(void) {
    NSUserDefaults *defaults = YTProSponsorDefaults();
    if (![defaults objectForKey:kSponsorEnabledKey]) return YES; // default ON
    return [defaults boolForKey:kSponsorEnabledKey];
}

static NSSet<NSString *> *YTProSponsorEnabledCategories(void) {
    id stored = [YTProSponsorDefaults() objectForKey:kSponsorCategoriesKey];
    if (![stored isKindOfClass:[NSArray class]]) {
        // Absent or malformed: every known category is enabled.
        return [NSSet setWithArray:YTProSponsorKnownKeys()];
    }
    // An explicitly stored empty array means "skip nothing"; respect it.
    NSSet<NSString *> *known = [NSSet setWithArray:YTProSponsorKnownKeys()];
    NSMutableSet<NSString *> *enabled = [NSMutableSet set];
    for (id entry in (NSArray *)stored) {
        if ([entry isKindOfClass:[NSString class]] &&
            [known containsObject:entry]) {
            [enabled addObject:entry];
        }
    }
    return [enabled copy];
}

static double YTProSponsorMinDuration(void) {
    NSUserDefaults *defaults = YTProSponsorDefaults();
    if (![defaults objectForKey:kSponsorMinDurationKey]) return 0.0;
    double value = [defaults doubleForKey:kSponsorMinDurationKey];
    if (!isfinite(value) || value < 0.0) return 0.0;
    return value;
}

#pragma mark - State (main queue only, except gPlayers)

static NSHashTable<AVPlayer *> *gPlayers = nil; // weak; guarded by @synchronized
static NSTimer *gPollTimer = nil;

static NSString *gCurrentVideoID = nil;
// Canonical segment dicts: {start: NSNumber, end: NSNumber,
//                           category: NSString, uuid: NSString},
// sorted by start. Belongs to gSegmentsVideoID.
static NSArray<NSDictionary *> *gSegments = nil;
static NSString *gSegmentsVideoID = nil;
static NSTimeInterval gSegmentsFetchedAt = 0.0; // epoch seconds
static NSString *gCacheCheckedVideoID = nil;

static NSMutableDictionary<NSString *, NSDictionary *> *gMemoryCache = nil;
static NSMutableSet<NSString *> *gFetchInFlight = nil;
static NSMutableDictionary<NSString *, NSNumber *> *gLastFetchAttempt = nil;

// Seek-loop guard: the last segment we skipped, and when (wall clock).
static NSString *gLastSkippedUUID = nil;
static NSString *gLastSkippedVideoID = nil;
static NSTimeInterval gLastSkippedAt = 0.0;

#pragma mark - Segment sanitising

// Validates canonical segment dicts from the network or the cache.
// Drops malformed entries, zero/near-zero-length segments (this also
// filters out poi_highlight points, which have start == end), unknown
// categories and duplicate UUIDs. Returns segments sorted by start.
static NSArray<NSDictionary *> *YTProSponsorSanitizeSegments(NSArray *raw) {
    if (![raw isKindOfClass:[NSArray class]]) return @[];
    NSSet<NSString *> *known = [NSSet setWithArray:YTProSponsorKnownKeys()];
    NSMutableArray<NSDictionary *> *segments = [NSMutableArray array];
    NSMutableSet<NSString *> *seenUUIDs = [NSMutableSet set];
    for (id entry in raw) {
        if (segments.count >= kSponsorMaxSegments) break;
        if (![entry isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *dict = (NSDictionary *)entry;
        id startValue = dict[@"start"];
        id endValue = dict[@"end"];
        id category = dict[@"category"];
        if (![startValue isKindOfClass:[NSNumber class]] ||
            ![endValue isKindOfClass:[NSNumber class]] ||
            ![category isKindOfClass:[NSString class]] ||
            ![known containsObject:category]) {
            continue;
        }
        double start = [startValue doubleValue];
        double end = [endValue doubleValue];
        if (!isfinite(start) || !isfinite(end) ||
            start < 0.0 || start > 7.0 * 24.0 * 60.0 * 60.0 ||
            end - start < 0.5 || end - start > 6.0 * 60.0 * 60.0) {
            continue;
        }
        id uuid = dict[@"uuid"];
        if (![uuid isKindOfClass:[NSString class]] ||
            [(NSString *)uuid length] == 0) {
            uuid = [NSString stringWithFormat:@"%@-%.3f", category, start];
        }
        if ([seenUUIDs containsObject:uuid]) continue;
        [seenUUIDs addObject:uuid];
        [segments addObject:@{
            @"start": @(start),
            @"end": @(end),
            @"category": category,
            @"uuid": uuid,
        }];
    }
    [segments sortUsingComparator:^NSComparisonResult(NSDictionary *a,
                                                       NSDictionary *b) {
        double aStart = [a[@"start"] doubleValue];
        double bStart = [b[@"start"] doubleValue];
        if (aStart < bStart) return NSOrderedAscending;
        if (aStart > bStart) return NSOrderedDescending;
        double aEnd = [a[@"end"] doubleValue];
        double bEnd = [b[@"end"] doubleValue];
        if (aEnd < bEnd) return NSOrderedAscending;
        if (aEnd > bEnd) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    return [segments copy];
}

#pragma mark - Cache (memory + defaults suite)

// Cache entry: {fetchedAt: NSNumber (epoch), segments: [canonical dicts]}.
// The defaults copy is one dict under kSponsorCacheKey mapping
// videoID -> entry, pruned to the newest kSponsorMaxCacheEntries videos.

static NSDictionary *YTProSponsorCacheEntryForVideoID(NSString *videoID) {
    NSDictionary *entry = gMemoryCache[videoID];
    if ([entry isKindOfClass:[NSDictionary class]]) return entry;
    @try {
        id stored = [YTProSponsorDefaults() objectForKey:kSponsorCacheKey];
        if ([stored isKindOfClass:[NSDictionary class]]) {
            id storedEntry = [(NSDictionary *)stored objectForKey:videoID];
            if ([storedEntry isKindOfClass:[NSDictionary class]]) {
                entry = (NSDictionary *)storedEntry;
                if (gMemoryCache) gMemoryCache[videoID] = entry;
                return entry;
            }
        }
    } @catch (__unused NSException *exception) {
    }
    return nil;
}

static void YTProSponsorStoreCacheEntry(NSString *videoID,
                                        NSArray<NSDictionary *> *segments,
                                        NSTimeInterval fetchedAt) {
    NSDictionary *entry = @{
        @"fetchedAt": @(fetchedAt),
        @"segments": segments ?: @[],
    };
    if (gMemoryCache) gMemoryCache[videoID] = entry;
    @try {
        NSUserDefaults *defaults = YTProSponsorDefaults();
        id stored = [defaults objectForKey:kSponsorCacheKey];
        NSMutableDictionary *cache = [stored isKindOfClass:[NSDictionary class]]
            ? [(NSDictionary *)stored mutableCopy]
            : [NSMutableDictionary dictionary];
        cache[videoID] = entry;
        if (cache.count > kSponsorMaxCacheEntries) {
            NSArray<NSString *> *byAge = [cache keysSortedByValueUsingComparator:
                ^NSComparisonResult(id a, id b) {
                    double aTime = [a isKindOfClass:[NSDictionary class]]
                        ? [a[@"fetchedAt"] doubleValue] : 0.0;
                    double bTime = [b isKindOfClass:[NSDictionary class]]
                        ? [b[@"fetchedAt"] doubleValue] : 0.0;
                    if (aTime < bTime) return NSOrderedAscending;
                    if (aTime > bTime) return NSOrderedDescending;
                    return NSOrderedSame;
                }];
            NSUInteger excess = cache.count - kSponsorMaxCacheEntries;
            for (NSUInteger i = 0; i < excess && i < byAge.count; i++) {
                [cache removeObjectForKey:byAge[i]];
                [gMemoryCache removeObjectForKey:byAge[i]];
            }
        }
        [defaults setObject:[cache copy] forKey:kSponsorCacheKey];
        [defaults synchronize];
    } @catch (__unused NSException *exception) {
    }
}

#pragma mark - Fetching segments

static NSString *YTProSponsorPercentEncode(NSString *string) {
    static NSCharacterSet *unreserved = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        unreserved = [NSCharacterSet characterSetWithCharactersInString:
            @"ABCDEFGHIJKLMNOPQRSTUVWXYZ"
            @"abcdefghijklmnopqrstuvwxyz"
            @"0123456789-._~"];
    });
    return [string stringByAddingPercentEncodingWithAllowedCharacters:unreserved]
        ?: @"";
}

static NSURLSession *YTProSponsorSession(void) {
    static NSURLSession *session = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSURLSessionConfiguration *configuration =
            [NSURLSessionConfiguration ephemeralSessionConfiguration];
        configuration.timeoutIntervalForRequest = 15.0;
        session = [NSURLSession sessionWithConfiguration:configuration];
    });
    return session;
}

// Parses the API response [{segment:[start,end], category, UUID}, ...]
// into canonical segment dicts. Returns nil when the payload is unusable.
static NSArray<NSDictionary *> *YTProSponsorParseResponse(NSData *data) {
    if (data.length == 0) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:data
                                              options:0
                                                error:nil];
    if (![json isKindOfClass:[NSArray class]]) return nil;
    NSMutableArray<NSDictionary *> *canonical = [NSMutableArray array];
    for (id entry in (NSArray *)json) {
        if (![entry isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *dict = (NSDictionary *)entry;
        id segment = dict[@"segment"];
        if (![segment isKindOfClass:[NSArray class]] ||
            [(NSArray *)segment count] < 2) {
            continue;
        }
        id start = [(NSArray *)segment objectAtIndex:0];
        id end = [(NSArray *)segment objectAtIndex:1];
        if (![start isKindOfClass:[NSNumber class]] ||
            ![end isKindOfClass:[NSNumber class]]) {
            continue;
        }
        NSMutableDictionary *item = [NSMutableDictionary dictionary];
        item[@"start"] = start;
        item[@"end"] = end;
        if (dict[@"category"]) item[@"category"] = dict[@"category"];
        id uuid = dict[@"UUID"] ?: dict[@"uuid"];
        if (uuid) item[@"uuid"] = uuid;
        [canonical addObject:[item copy]];
    }
    return YTProSponsorSanitizeSegments(canonical);
}

// Main queue only. No-ops while a fetch for this video is in flight or
// the previous attempt was less than kSponsorFetchCooldown ago, so a
// failing network is never hammered by the 0.5 s poll.
static void YTProSponsorFetchSegments(NSString *videoID) {
    @try {
        if (!videoID || [gFetchInFlight containsObject:videoID]) return;
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        NSNumber *lastAttempt = gLastFetchAttempt[videoID];
        if (lastAttempt &&
            now - lastAttempt.doubleValue < kSponsorFetchCooldown) {
            return;
        }
        [gFetchInFlight addObject:videoID];
        gLastFetchAttempt[videoID] = @(now);

        // Fetch every known category; enabled ones are filtered locally.
        NSString *categoriesJSON = nil;
        NSData *categoriesData = [NSJSONSerialization
            dataWithJSONObject:YTProSponsorKnownKeys()
                       options:0
                         error:nil];
        if (categoriesData) {
            categoriesJSON = [[NSString alloc] initWithData:categoriesData
                                                   encoding:NSUTF8StringEncoding];
        }
        if (!categoriesJSON) {
            categoriesJSON = [NSString stringWithFormat:@"[\"%@\"]",
                [YTProSponsorKnownKeys() componentsJoinedByString:@"\",\""]];
        }
        NSString *urlString = [NSString stringWithFormat:
            @"https://sponsor.ajay.app/api/skipSegments"
            @"?videoID=%@&categories=%@",
            YTProSponsorPercentEncode(videoID),
            YTProSponsorPercentEncode(categoriesJSON)];
        NSURL *url = [NSURL URLWithString:urlString];
        if (!url) {
            [gFetchInFlight removeObject:videoID];
            return;
        }
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        request.HTTPMethod = @"GET";
        request.timeoutInterval = 15.0;
        [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        [request setValue:@"YouTubePro/1.2.0 (iOS; SponsorBlock)"
            forHTTPHeaderField:@"User-Agent"];

        NSURLSessionDataTask *task = [YTProSponsorSession()
            dataTaskWithRequest:request
              completionHandler:^(NSData *data, NSURLResponse *response,
                                  NSError *error) {
            // Hop to the main queue before touching any shared state.
            dispatch_async(dispatch_get_main_queue(), ^{
                @try {
                    [gFetchInFlight removeObject:videoID];
                    NSInteger status = 0;
                    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
                        status = [(NSHTTPURLResponse *)response statusCode];
                    }
                    NSArray<NSDictionary *> *segments = nil;
                    if (!error && status == 404) {
                        segments = @[]; // API: no segments for this video.
                    } else if (!error && status == 200) {
                        segments = YTProSponsorParseResponse(data);
                    }
                    if (!segments) return; // Failure: cooldown gates retry.
                    NSTimeInterval fetchedAt =
                        [NSDate date].timeIntervalSince1970;
                    YTProSponsorStoreCacheEntry(videoID, segments, fetchedAt);
                    if ([videoID isEqualToString:gCurrentVideoID]) {
                        gSegments = segments;
                        gSegmentsVideoID = videoID;
                        gSegmentsFetchedAt = fetchedAt;
                        gCacheCheckedVideoID = videoID;
                    }
                } @catch (__unused NSException *exception) {
                }
            });
        }];
        [task resume];
    } @catch (__unused NSException *exception) {
        [gFetchInFlight removeObject:videoID];
    }
}

#pragma mark - Toast

static UILabel *gToastLabel = nil;
static NSUInteger gToastGeneration = 0;

static UIWindow *YTProSponsorKeyWindow(void) {
    UIWindow *fallback = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *window in [(UIWindowScene *)scene windows]) {
            if (window.hidden) continue;
            if (window.isKeyWindow) return window;
            if (!fallback &&
                scene.activationState == UISceneActivationStateForegroundActive) {
                fallback = window;
            }
        }
    }
    return fallback;
}

// Main queue only.
static void YTProSponsorShowToast(void) {
    @try {
        UIWindow *window = YTProSponsorKeyWindow();
        if (!window) return;
        [gToastLabel removeFromSuperview];

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
        label.text = @"スポンサー区間をスキップ";
        label.accessibilityLabel = label.text;
        label.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
        label.textColor = [UIColor whiteColor];
        label.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.78];
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 1;
        label.layer.cornerRadius = 16.0;
        label.layer.masksToBounds = YES;
        label.userInteractionEnabled = NO;
        label.alpha = 0.0;
        label.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin |
                                 UIViewAutoresizingFlexibleRightMargin |
                                 UIViewAutoresizingFlexibleTopMargin;
        [label sizeToFit];
        CGRect frame = label.frame;
        frame.size.width += 32.0;
        frame.size.height = MAX(frame.size.height + 16.0, 32.0);
        frame.origin.x = (window.bounds.size.width - frame.size.width) / 2.0;
        frame.origin.y = window.bounds.size.height -
                         window.safeAreaInsets.bottom - 96.0 - frame.size.height;
        label.frame = frame;
        [window addSubview:label];
        gToastLabel = label;

        NSUInteger generation = ++gToastGeneration;
        [UIView animateWithDuration:0.2 animations:^{
            label.alpha = 1.0;
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                     (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (generation != gToastGeneration) return; // A newer toast won.
            [UIView animateWithDuration:0.25
                             animations:^{
                                 label.alpha = 0.0;
                             }
                             completion:^(__unused BOOL finished) {
                                 [label removeFromSuperview];
                                 if (gToastLabel == label) gToastLabel = nil;
                             }];
        });
    } @catch (__unused NSException *exception) {
    }
}

#pragma mark - Player capture (swizzles)

static void YTProSponsorCapturePlayer(AVPlayer *player) {
    if (!player || !gPlayers) return;
    @try {
        @synchronized (gPlayers) {
            [gPlayers addObject:player];
        }
    } @catch (__unused NSException *exception) {
    }
}

static id (*orig_AVPlayer_init)(id, SEL);
static id ytpro_AVPlayer_init(id self, SEL _cmd) {
    id player = orig_AVPlayer_init(self, _cmd);
    YTProSponsorCapturePlayer(player);
    return player;
}

static id (*orig_AVPlayer_initWithPlayerItem)(id, SEL, AVPlayerItem *);
static id ytpro_AVPlayer_initWithPlayerItem(id self, SEL _cmd,
                                            AVPlayerItem *item) {
    id player = orig_AVPlayer_initWithPlayerItem(self, _cmd, item);
    YTProSponsorCapturePlayer(player);
    return player;
}

static id (*orig_AVPlayer_initWithURL)(id, SEL, NSURL *);
static id ytpro_AVPlayer_initWithURL(id self, SEL _cmd, NSURL *url) {
    id player = orig_AVPlayer_initWithURL(self, _cmd, url);
    YTProSponsorCapturePlayer(player);
    return player;
}

static void (*orig_AVPlayer_play)(id, SEL);
static void ytpro_AVPlayer_play(id self, SEL _cmd) {
    YTProSponsorCapturePlayer(self);
    orig_AVPlayer_play(self, _cmd);
}

static void (*orig_AVPlayer_setRate)(id, SEL, float);
static void ytpro_AVPlayer_setRate(id self, SEL _cmd, float rate) {
    YTProSponsorCapturePlayer(self);
    orig_AVPlayer_setRate(self, _cmd, rate);
}

// Replaces cls's implementation of sel with newIMP, storing the previous
// implementation in *outOrig. If cls only inherits sel, an override is
// added to cls instead of mutating the superclass.
static BOOL YTProSponsorSwizzle(Class cls, SEL sel, IMP newIMP, IMP *outOrig) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NO;
    *outOrig = method_getImplementation(method);
    if (!class_addMethod(cls, sel, newIMP, method_getTypeEncoding(method))) {
        method_setImplementation(method, newIMP);
    }
    return YES;
}

#pragma mark - Polling / skipping

// YouTube IDs are 11 chars of [A-Za-z0-9_-]; accept a little slack but
// reject anything that could not be an ID (it would only waste a fetch).
static NSString *YTProSponsorValidatedVideoID(id value) {
    if (![value isKindOfClass:[NSString class]]) return nil;
    NSString *videoID = [(NSString *)value
        stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (videoID.length == 0 || videoID.length > 64) return nil;
    static NSCharacterSet *allowed = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        allowed = [NSCharacterSet characterSetWithCharactersInString:
            @"ABCDEFGHIJKLMNOPQRSTUVWXYZ"
            @"abcdefghijklmnopqrstuvwxyz"
            @"0123456789_-"];
    });
    if ([videoID rangeOfCharacterFromSet:[allowed invertedSet]].location !=
        NSNotFound) {
        return nil;
    }
    return videoID;
}

// Picks the player that most likely shows the main video: the one with
// the longest finite item duration (ads/previews are shorter). Returns
// nil unless that player is actually playing, so an ad playing while
// the main player is paused is never seeked.
static AVPlayer *YTProSponsorMainPlayer(double *outDuration) {
    NSArray<AVPlayer *> *players = nil;
    @synchronized (gPlayers) {
        players = [gPlayers allObjects];
    }
    AVPlayer *best = nil;
    double bestDuration = -1.0;
    BOOL bestPlaying = NO;
    for (AVPlayer *player in players) {
        @try {
            AVPlayerItem *item = player.currentItem;
            if (!item) continue;
            double duration = CMTimeGetSeconds(item.duration);
            if (!isfinite(duration) || duration <= 0.0) continue;
            BOOL playing = fabsf(player.rate) > 0.01f;
            if (duration > bestDuration + 1.0 ||
                (fabs(duration - bestDuration) <= 1.0 && playing &&
                 !bestPlaying)) {
                best = player;
                bestDuration = duration;
                bestPlaying = playing;
            }
        } @catch (__unused NSException *exception) {
        }
    }
    if (!best || !bestPlaying) return nil;
    if (outDuration) *outDuration = bestDuration;
    return best;
}

// Main queue only, every kSponsorPollInterval seconds.
static void YTProSponsorTick(void) {
    @try {
        NSString *videoID = YTProSponsorValidatedVideoID(
            [YTProSponsorDefaults() objectForKey:kSponsorCurrentVideoIDKey]);
        if (![videoID isEqualToString:gCurrentVideoID]) {
            gCurrentVideoID = [videoID copy];
            gSegments = nil;
            gSegmentsVideoID = nil;
            gSegmentsFetchedAt = 0.0;
            gCacheCheckedVideoID = nil;
            gLastSkippedUUID = nil;
            gLastSkippedVideoID = nil;
            gLastSkippedAt = 0.0;
        }
        if (!videoID || !YTProSponsorEnabled()) return;

        if (![gCacheCheckedVideoID isEqualToString:videoID]) {
            gCacheCheckedVideoID = [videoID copy];
            NSDictionary *entry = YTProSponsorCacheEntryForVideoID(videoID);
            id cachedSegments = entry[@"segments"];
            id fetchedAt = entry[@"fetchedAt"];
            if ([cachedSegments isKindOfClass:[NSArray class]] &&
                [fetchedAt isKindOfClass:[NSNumber class]]) {
                gSegments = YTProSponsorSanitizeSegments(cachedSegments);
                gSegmentsVideoID = [videoID copy];
                gSegmentsFetchedAt = [fetchedAt doubleValue];
            }
        }

        BOOL haveSegments = [gSegmentsVideoID isEqualToString:videoID];
        NSTimeInterval ttl = (haveSegments && gSegments.count == 0)
            ? kSponsorEmptyCacheTTL
            : kSponsorCacheTTL;
        BOOL fresh = haveSegments &&
            [NSDate date].timeIntervalSince1970 - gSegmentsFetchedAt < ttl;
        if (!fresh) {
            // Missing or stale: (re)fetch in the background. Stale
            // segments, if any, keep being used until it lands. This
            // also covers sponsorBlock being toggled ON mid-video.
            YTProSponsorFetchSegments(videoID);
        }
        if (!haveSegments || gSegments.count == 0) return;

        double duration = 0.0;
        AVPlayer *player = YTProSponsorMainPlayer(&duration);
        if (!player) return;
        CMTime currentTime = player.currentTime;
        if (!CMTIME_IS_NUMERIC(currentTime)) return;
        double time = CMTimeGetSeconds(currentTime);
        if (!isfinite(time) || time < 0.0) return;

        NSSet<NSString *> *enabledCategories =
            YTProSponsorEnabledCategories();
        if (enabledCategories.count == 0) return;
        double minDuration = YTProSponsorMinDuration();
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;

        for (NSDictionary *segment in gSegments) {
            double start = [segment[@"start"] doubleValue];
            double end = [segment[@"end"] doubleValue];
            if (time < start) break; // Sorted by start: nothing later fits.
            // Inside the segment, but not so close to its end that it
            // is about to finish on its own.
            if (time >= end - 0.35) continue;
            if (![enabledCategories containsObject:segment[@"category"]]) {
                continue;
            }
            if (end - start < minDuration) continue;
            // A segment ending past this item cannot belong to it
            // (e.g. an ad or preview item): never seek those.
            if (end > duration + 1.0) continue;

            NSString *uuid = segment[@"uuid"];
            if ([uuid isEqualToString:gLastSkippedUUID] &&
                [videoID isEqualToString:gLastSkippedVideoID] &&
                now - gLastSkippedAt < kSponsorSkipGuardInterval) {
                // We just seeked out of this segment; the seek may not
                // have landed yet. Do not seek (or toast) again.
                return;
            }
            gLastSkippedUUID = [uuid copy];
            gLastSkippedVideoID = [videoID copy];
            gLastSkippedAt = now;

            double target = MIN(end + 0.05, duration);
            if (target <= time) target = end;
            [player seekToTime:CMTimeMakeWithSeconds(target, 600)
                toleranceBefore:kCMTimeZero
                 toleranceAfter:CMTimeMakeWithSeconds(1.0, 600)
              completionHandler:nil];
            YTProSponsorShowToast();
            return; // One skip per tick; overlaps resolve next tick.
        }
    } @catch (__unused NSException *exception) {
    }
}

#pragma mark - Install

void YTProSponsorInstall(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        @try {
            gPlayers = [NSHashTable weakObjectsHashTable];
            gMemoryCache = [NSMutableDictionary dictionary];
            gFetchInFlight = [NSMutableSet set];
            gLastFetchAttempt = [NSMutableDictionary dictionary];
            (void)YTProSponsorDefaults(); // Register setting defaults.

            Class playerClass = [AVPlayer class];
            YTProSponsorSwizzle(playerClass, @selector(init),
                                (IMP)(void *)ytpro_AVPlayer_init,
                                (IMP *)&orig_AVPlayer_init);
            YTProSponsorSwizzle(playerClass,
                                @selector(initWithPlayerItem:),
                                (IMP)(void *)ytpro_AVPlayer_initWithPlayerItem,
                                (IMP *)&orig_AVPlayer_initWithPlayerItem);
            YTProSponsorSwizzle(playerClass, @selector(initWithURL:),
                                (IMP)(void *)ytpro_AVPlayer_initWithURL,
                                (IMP *)&orig_AVPlayer_initWithURL);
            YTProSponsorSwizzle(playerClass, @selector(play),
                                (IMP)(void *)ytpro_AVPlayer_play,
                                (IMP *)&orig_AVPlayer_play);
            YTProSponsorSwizzle(playerClass, @selector(setRate:),
                                (IMP)(void *)ytpro_AVPlayer_setRate,
                                (IMP *)&orig_AVPlayer_setRate);

            dispatch_async(dispatch_get_main_queue(), ^{
                @try {
                    if (!gPollTimer) {
                        gPollTimer = [NSTimer
                            timerWithTimeInterval:kSponsorPollInterval
                                          repeats:YES
                                            block:^(__unused NSTimer *timer) {
                                                YTProSponsorTick();
                                            }];
                        [[NSRunLoop mainRunLoop] addTimer:gPollTimer
                                                  forMode:NSRunLoopCommonModes];
                    }
                    YTProSponsorTick();
                } @catch (__unused NSException *exception) {
                }
            });
        } @catch (__unused NSException *exception) {
        }
    });
}
