#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <objc/runtime.h>
#import <objc/message.h>

extern NSDictionary<NSString *, NSString *> *YTPETranslations(void);

static NSString *const kSuite = @"com.dvntm.ytlite";
static NSString *const kDevName = @"夏村洋平";

#pragma mark - Developer name replacement

static NSString *YTPEReplaceDevName(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return text;
    NSArray<NSString *> *names = @[@"dayanch96", @"Dayanch96", @"DAYANCH96",
                                   @"Dan's Workshop", @"Dan’s Workshop",
                                   @"dvntm0", @"dvntm"];
    NSString *result = text;
    for (NSString *name in names) {
        if ([result containsString:name]) {
            result = [result stringByReplacingOccurrencesOfString:name withString:kDevName];
        }
    }
    return result;
}

#pragma mark - Default settings (user's plist)

static void YTPEApplyDefaults(void) {
    @try {
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
        if (!defaults) return;
        NSString *marker = @"__ytpe_defaults_v1";
        if ([defaults boolForKey:marker]) return;
        NSDictionary *values = @{
            @"activeTabs": @[@"FEwhat_to_watch", @"FEshorts", @"FEuploads", @"FEsubscriptions", @"FElibrary"],
            @"adjustByFinger": @NO,
            @"autoGenCaps": @YES,
            @"carouselNoShopping": @YES,
            @"carouselNoTrends": @NO,
            @"cellQualityIndex": @1,
            @"classicQuality": @NO,
            @"hasShownWelcome": @YES,
            @"hideAutoplay": @YES,
            @"hideMixPlaylists": @YES,
            @"hideShortsPromoCards": @YES,
            @"keepSubsShorts": @YES,
            @"logoIndex": @1,
            @"miniplayer": @YES,
            @"noContentWarning": @YES,
            @"noPromotionCards": @YES,
            @"noWatermarks": @YES,
            @"playbackRate": @3.0,
            @"playerNoHype": @YES,
            @"playerNoRemix": @YES,
            @"playerNoReport": @YES,
            @"playerNoStopAds": @YES,
            @"playerNoThanks": @YES,
            @"portraitFullscreen": @YES,
            @"shortsNoAudioButton": @NO,
            @"shortsNoProducts": @YES,
            @"shortsNoRemix": @YES,
            @"shortsNoSuggestion": @YES,
            @"shortsPlaybackIndex": @1,
            @"speedControls": @YES,
            @"speedIndex": @3,
            @"startupAnimation": @1,
            @"stockVolumeHUD": @YES,
            @"wiFiQualityIndex": @1,
            @"ytlMuteButton": @YES,
            @"ytlSleepTimerIndex": @3,
            // Extras: old tab UI, extended speed menu, download manager
            @"oldYTUI": @YES,
            @"extraSpeedOptions": @YES,
            @"downloadManager": @YES,
        };
        for (NSString *key in values) {
            if ([defaults objectForKey:key] == nil) {
                [defaults setObject:values[key] forKey:key];
            }
        }
        [defaults setBool:YES forKey:@"hasShownWelcome"];
        [defaults setBool:YES forKey:marker];
        [defaults synchronize];
    } @catch (__unused NSException *e) {}
}

#pragma mark - Japanese settings strings

static NSString *(*orig_localizedString)(NSBundle *, SEL, NSString *, NSString *, NSString *);
static NSString *ytpe_localizedString(NSBundle *self, SEL _cmd, NSString *key, NSString *value, NSString *table) {
    @try {
        NSString *translated = YTPETranslations()[key];
        if (translated) return YTPEReplaceDevName(translated);
    } @catch (__unused NSException *e) {}
    return YTPEReplaceDevName(orig_localizedString(self, _cmd, key, value, table));
}

#pragma mark - UILabel / UIButton developer name

static void (*orig_labelSetText)(UILabel *, SEL, NSString *);
static void ytpe_labelSetText(UILabel *self, SEL _cmd, NSString *text) {
    orig_labelSetText(self, _cmd, YTPEReplaceDevName(text));
}

static void (*orig_buttonSetTitle)(UIButton *, SEL, NSString *, UIControlState);
static void ytpe_buttonSetTitle(UIButton *self, SEL _cmd, NSString *title, UIControlState state) {
    orig_buttonSetTitle(self, _cmd, YTPEReplaceDevName(title), state);
}

#pragma mark - Premium promo hiding

static BOOL YTPEIsPremiumPromoText(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return NO;
    NSString *lower = text.lowercaseString;
    BOOL premium = [lower containsString:@"premium"] || [text containsString:@"プレミアム"];
    if (!premium) return NO;
    NSArray<NSString *> *hints = @[@"無料", @"試す", @"試そう", @"トライアル", @"1か月", @"1ヶ月",
                                   @"trial", @"free", @"month", @"今すぐ", @"アップグレード", @"upgrade"];
    for (NSString *hint in hints) {
        if ([lower containsString:hint] || [text containsString:hint]) return YES;
    }
    return NO;
}

static void YTPEHidePromoContainer(UIView *view) {
    @try {
        UIView *candidate = view;
        UIView *fallback = nil;
        for (int i = 0; i < 8 && candidate; i++) {
            NSString *cls = NSStringFromClass([candidate class]);
            if ([cls containsString:@"Promo"] || [cls containsString:@"Upsell"] ||
                [cls containsString:@"Mealbar"] || [cls containsString:@"Banner"]) {
                candidate.hidden = YES;
                return;
            }
            if (i == 2) fallback = candidate;
            candidate = candidate.superview;
        }
        if (fallback && fallback.bounds.size.height < UIScreen.mainScreen.bounds.size.height * 0.4) {
            fallback.hidden = YES;
        }
    } @catch (__unused NSException *e) {}
}

static void YTPEScanForPromos(UIView *view, int depth) {
    if (!view || depth > 14) return;
    @try {
        if ([view isKindOfClass:[UILabel class]]) {
            NSString *text = [(UILabel *)view text];
            if (YTPEIsPremiumPromoText(text)) YTPEHidePromoContainer(view);
        }
        for (UIView *sub in view.subviews) YTPEScanForPromos(sub, depth + 1);
    } @catch (__unused NSException *e) {}
}

#pragma mark - Auto-save downloads to Photos

static NSMutableSet<NSString *> *YTPESeenFiles(void) {
    static NSMutableSet *seen = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
        seen = [NSMutableSet setWithArray:[d arrayForKey:@"__ytpe_photos_seen"] ?: @[]];
    });
    return seen;
}

static void YTPESaveSeen(void) {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    [d setObject:YTPESeenFiles().allObjects forKey:@"__ytpe_photos_seen"];
    [d synchronize];
}

static void YTPESaveVideoToPhotos(NSURL *url, NSString *signature) {
    void (^save)(void) = ^{
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:url];
        } completionHandler:^(BOOL success, NSError *error) {
            [YTPESeenFiles() addObject:signature];
            YTPESaveSeen();
        }];
    };
    PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
    if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
        save();
    } else if (status == PHAuthorizationStatusNotDetermined) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus s) {
            if (s == PHAuthorizationStatusAuthorized || s == PHAuthorizationStatusLimited) save();
        }];
    }
}

static void YTPEScanDownloads(void) {
    @try {
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
        BOOL initialized = [d boolForKey:@"__ytpe_photos_init"];
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        if (!docs) return;
        NSSet<NSString *> *exts = [NSSet setWithArray:@[@"mp4", @"mov", @"m4v", @"webm", @"mkv"]];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSDirectoryEnumerator *en = [fm enumeratorAtURL:[NSURL fileURLWithPath:docs]
                             includingPropertiesForKeys:@[NSURLFileSizeKey, NSURLContentModificationDateKey, NSURLIsDirectoryKey]
                                                options:NSDirectoryEnumerationSkipsHiddenFiles
                                           errorHandler:nil];
        BOOL changed = NO;
        for (NSURL *url in en) {
            if (en.level > 4) { [en skipDescendants]; continue; }
            if (![exts containsObject:url.pathExtension.lowercaseString]) continue;
            NSNumber *size = nil; NSDate *mtime = nil;
            [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
            [url getResourceValue:&mtime forKey:NSURLContentModificationDateKey error:nil];
            if (!size || size.unsignedLongLongValue == 0) continue;
            NSString *sig = [NSString stringWithFormat:@"%@|%@", url.lastPathComponent, size];
            if ([YTPESeenFiles() containsObject:sig]) continue;
            if (!initialized) {
                [YTPESeenFiles() addObject:sig];
                changed = YES;
                continue;
            }
            // Skip files still being written
            if (mtime && [[NSDate date] timeIntervalSinceDate:mtime] < 4) continue;
            YTPESaveVideoToPhotos(url, sig);
        }
        if (!initialized) {
            [d setBool:YES forKey:@"__ytpe_photos_init"];
            [d synchronize];
            changed = YES;
        }
        if (changed) YTPESaveSeen();
    } @catch (__unused NSException *e) {}
}

#pragma mark - Floating tab bar -> old style

%hook YTFloatingPivotBarView
- (void)layoutSubviews {
    %orig;
    @try {
        UIView *bar = (UIView *)self;
        bar.layer.cornerRadius = 0;
        bar.clipsToBounds = YES;
        for (UIView *sub in bar.subviews) {
            sub.layer.cornerRadius = 0;
        }
        UIView *superview = bar.superview;
        if (superview) {
            CGRect frame = bar.frame;
            CGFloat width = superview.bounds.size.width;
            CGFloat height = frame.size.height;
            CGFloat y = superview.bounds.size.height - height;
            if (fabs(frame.origin.x) > 0.5 || fabs(frame.size.width - width) > 0.5 ||
                fabs(frame.origin.y - y) > 0.5) {
                bar.frame = CGRectMake(0, y, width, height);
            }
        }
    } @catch (__unused NSException *e) {}
}
%end

#pragma mark - Playback speed 0.25x - 10x

static void YTPEAddSpeedOptions(id controller) {
    @try {
        if (!controller) return;
        if (objc_getAssociatedObject(controller, @selector(YTPEAddSpeedOptions))) return;
        NSArray *options = nil;
        @try { options = [controller valueForKey:@"_options"]; } @catch (__unused NSException *e) {}
        if (![options isKindOfClass:[NSArray class]]) return;
        Class optionClass = NSClassFromString(@"YTVarispeedSwitchControllerOption");
        if (!optionClass) return;
        NSMutableSet<NSNumber *> *existing = [NSMutableSet set];
        for (id option in options) {
            @try {
                id rate = [option valueForKey:@"rate"];
                if ([rate isKindOfClass:[NSNumber class]]) [existing addObject:rate];
            } @catch (__unused NSException *e) {}
        }
        NSMutableArray *copy = [options mutableCopy];
        for (float rate = 2.25f; rate <= 10.01f; rate += 0.25f) {
            NSNumber *rateNum = @(rate);
            BOOL present = NO;
            for (NSNumber *e in existing) {
                if (fabs(e.floatValue - rate) < 0.01f) { present = YES; break; }
            }
            if (present) continue;
            NSString *title = [NSString stringWithFormat:@"%g", rate];
            id option = nil;
            if ([optionClass instancesRespondToSelector:@selector(initWithTitle:rate:)]) {
                option = ((id (*)(id, SEL, NSString *, float))objc_msgSend)([optionClass alloc], @selector(initWithTitle:rate:), title, rate);
            }
            if (option) [copy addObject:option];
            (void)rateNum;
        }
        if (copy.count != options.count) {
            [controller setValue:[copy copy] forKey:@"_options"];
        }
        objc_setAssociatedObject(controller, @selector(YTPEAddSpeedOptions), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {}
}

%hook YTVarispeedSwitchController
- (void)setDelegate:(id)delegate {
    YTPEAddSpeedOptions(self);
    %orig;
}
- (id)options {
    YTPEAddSpeedOptions(self);
    return %orig;
}
%end

%hook YTVarispeedSwitchControllerImpl
- (void)setDelegate:(id)delegate {
    YTPEAddSpeedOptions(self);
    %orig;
}
- (id)options {
    YTPEAddSpeedOptions(self);
    return %orig;
}
%end

#pragma mark - Constructor

%ctor {
    @autoreleasepool {
        YTPEApplyDefaults();

        Method m1 = class_getInstanceMethod([NSBundle class], @selector(localizedStringForKey:value:table:));
        if (m1) {
            orig_localizedString = (void *)method_getImplementation(m1);
            method_setImplementation(m1, (IMP)ytpe_localizedString);
        }
        Method m2 = class_getInstanceMethod([UILabel class], @selector(setText:));
        if (m2) {
            orig_labelSetText = (void *)method_getImplementation(m2);
            method_setImplementation(m2, (IMP)ytpe_labelSetText);
        }
        Method m3 = class_getInstanceMethod([UIButton class], @selector(setTitle:forState:));
        if (m3) {
            orig_buttonSetTitle = (void *)method_getImplementation(m3);
            method_setImplementation(m3, (IMP)ytpe_buttonSetTitle);
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:3.0 repeats:YES block:^(__unused NSTimer *timer) {
                @try {
                    for (UIWindow *window in UIApplication.sharedApplication.windows) {
                        if (!window.hidden) YTPEScanForPromos(window, 0);
                    }
                } @catch (__unused NSException *e) {}
            }];
            [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES block:^(__unused NSTimer *timer) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    YTPEScanDownloads();
                });
            }];
        });
    }
}
