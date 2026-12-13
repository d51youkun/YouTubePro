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

#pragma mark - Branding: YouTube Plus -> YouTubePro

static NSString *YTPERebrand(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return text;
    NSString *result = YTPEReplaceDevName(text);
    for (NSString *name in @[@"YouTube Plus", @"YouTubePlus", @"YTPlus", @"YTLite"]) {
        if ([result containsString:name]) {
            result = [result stringByReplacingOccurrencesOfString:name withString:@"YouTubePro"];
        }
    }
    return result;
}

// Exact-match Japanese for hardcoded (non-localized) UI strings.
static NSString *YTPEHardcodedJP(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return text;
    static NSDictionary<NSString *, NSString *> *map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"Quality": @"画質",
            @"Save in...": @"保存先",
            @"Save in…": @"保存先",
            @"Downloads": @"ダウンロード",
            @"Download later": @"後でダウンロード",
            @"Download": @"ダウンロード",
            @"Advanced": @"詳細設定",
            @"General": @"一般",
            @"About": @"情報",
            @"Version": @"バージョン",
            @"Settings": @"設定",
            @"Cancel": @"キャンセル",
            @"Done": @"完了",
            @"Delete": @"削除",
            @"Share": @"共有",
            @"Rename": @"名前を変更",
            @"Play": @"再生",
            @"Pause": @"一時停止",
            @"Resume": @"再開",
            @"Retry": @"再試行",
            @"Search": @"検索",
            @"History": @"履歴",
            @"Library": @"ライブラリ",
            @"Subscriptions": @"登録チャンネル",
            @"Home": @"ホーム",
            @"Shorts": @"ショート",
            @"Create": @"作成",
        };
    });
    return map[text] ?: YTPERebrand(text);
}

static BOOL YTPEIsSupportTitle(NSString *title) {
    if (![title isKindOfClass:[NSString class]] || title.length == 0) return NO;
    static NSArray<NSString *> *needles = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        needles = @[
            @"Support development", @"開発を支援",
            @"Contributors", @"貢献者",
            @"Open source libraries", @"オープンソースライブラリ",
            @"Telegram", @"Donate", @"寄付",
            @"Dayanch96", @"dayanch96", @"dvntm",
            @"GitHub リポジトリ", @"GitHub repository", @"GitHub Repository",
            @"特別な感謝", @"Special thanks", @"Special Thanks",
            @"謝辞", @"Acknowledgements", @"Acknowledgments",
        ];
    });
    for (NSString *n in needles) {
        if ([title containsString:n]) return YES;
    }
    return NO;
}

static BOOL YTPEIsSupportSection(NSString *title) {
    if (![title isKindOfClass:[NSString class]] || title.length == 0) return NO;
    for (NSString *n in @[@"開発者", @"謝辞", @"Developer", @"Acknowledgements",
                          @"Acknowledgments", @"Credits", @"About the developer"]) {
        if ([title containsString:n]) return YES;
    }
    return NO;
}

// Rebrand any label text: titles, footer, settings entry.
static NSString *YTPEFixLabelText(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return text;
    if ([text containsString:@"YouTube Plus:"] || [text containsString:@"YouTubePlus:"] ||
        [text containsString:@"YTPlus:"]) {
        return @"YouTubePro: 1.0.3 \u2022 YouTube: 21.43.5";
    }
    NSString *r = YTPERebrand(text);
    r = [r stringByReplacingOccurrencesOfString:@"YouTubePro 設定" withString:@"YouTubePro 設定"];
    return r;
}

#pragma mark - Default settings (user's plist)

static void YTPEApplyDefaults(void) {
    @try {
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
        if (!defaults) return;
        // Keys written by 1.0.0 that do not exist in YTLite 6.0 (verified
        // against the shipped dylib): remove so they can never take effect.
        for (NSString *stale in @[@"oldYTUI", @"extraSpeedOptions", @"downloadManager"]) {
            [defaults removeObjectForKey:stale];
        }
        NSString *marker = @"__ytpe_defaults_v3";
        if ([defaults boolForKey:marker]) {
            [defaults synchronize];
            return;
        }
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
        };
        for (NSString *key in values) {
            if ([defaults objectForKey:key] == nil) {
                [defaults setObject:values[key] forKey:key];
            }
        }
        // Ad removal: force on (candidate key names; unknown keys harmless).
        for (NSString *key in @[@"removeAds", @"noAds", @"hideAds", @"blockAds",
                                @"adBlock", @"removeShortsAds", @"shortsNoAds",
                                @"noShortsAds", @"hideShortsAds"]) {
            [defaults setBool:YES forKey:key];
        }
        [defaults setBool:YES forKey:@"hasShownWelcome"];
        [defaults setBool:YES forKey:marker];
        [defaults synchronize];
    } @catch (__unused NSException *e) {}
}

#pragma mark - Japanese settings strings (YTLite bundle only)

static NSString *(*orig_localizedString)(NSBundle *, SEL, NSString *, NSString *, NSString *);
static NSString *ytpe_localizedString(NSBundle *self, SEL _cmd, NSString *key, NSString *value, NSString *table) {
    @try {
        // Only intercept YTLite's own bundle. Generic keys ("Account",
        // "Search", ...) must never leak into YouTube's own bundles.
        NSString *path = self.bundlePath;
        if (path && [path containsString:@"YTLite.bundle"]) {
            NSString *translated = YTPETranslations()[key];
            if (translated) return YTPERebrand(translated);
            return YTPERebrand(orig_localizedString(self, _cmd, key, value, table));
        }
    } @catch (__unused NSException *e) {}
    return orig_localizedString(self, _cmd, key, value, table);
}


#pragma mark - Version declaration (plist = mod version, process = real)

static NSString *const kRealVersion = @"21.43.5";
static id (*orig_objectForInfoDictionaryKey)(NSBundle *, SEL, NSString *);
static id ytpe_objectForInfoDictionaryKey(NSBundle *self, SEL _cmd, NSString *key) {
    @try {
        if (self == NSBundle.mainBundle &&
            ([key isEqualToString:@"CFBundleShortVersionString"] ||
             [key isEqualToString:@"CFBundleVersion"])) {
            return kRealVersion;
        }
    } @catch (__unused NSException *e) {}
    return orig_objectForInfoDictionaryKey(self, _cmd, key);
}
static NSDictionary *(*orig_infoDictionary)(NSBundle *, SEL);
static NSDictionary *ytpe_infoDictionary(NSBundle *self, SEL _cmd) {
    NSDictionary *info = orig_infoDictionary(self, _cmd);
    @try {
        if (self == NSBundle.mainBundle && info) {
            NSMutableDictionary *copy = [info mutableCopy];
            copy[@"CFBundleShortVersionString"] = kRealVersion;
            copy[@"CFBundleVersion"] = kRealVersion;
            return copy;
        }
    } @catch (__unused NSException *e) {}
    return info;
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
        CGFloat maxHeight = UIScreen.mainScreen.bounds.size.height * 0.35;
        UIView *candidate = view;
        UIView *fallback = nil;
        for (int i = 0; i < 8 && candidate; i++) {
            if ([candidate isKindOfClass:[UIWindow class]]) return;
            NSString *cls = NSStringFromClass([candidate class]);
            if (([cls containsString:@"Promo"] || [cls containsString:@"Upsell"] ||
                 [cls containsString:@"Mealbar"] || [cls containsString:@"Banner"]) &&
                candidate.bounds.size.height > 0 &&
                candidate.bounds.size.height < maxHeight) {
                candidate.hidden = YES;
                return;
            }
            if (i == 2) fallback = candidate;
            candidate = candidate.superview;
        }
        if (fallback && fallback.bounds.size.height > 0 &&
            fallback.bounds.size.height < maxHeight &&
            ![fallback isKindOfClass:[UIWindow class]]) {
            fallback.hidden = YES;
        }
    } @catch (__unused NSException *e) {}
}

static void YTPEHideAncestorCell(UIView *view) {
    UIView *candidate = view;
    for (int i = 0; i < 10 && candidate; i++) {
        if ([candidate isKindOfClass:[UITableViewCell class]] ||
            [candidate isKindOfClass:[UICollectionViewCell class]]) {
            candidate.hidden = YES;
            candidate.alpha = 0;
            return;
        }
        candidate = candidate.superview;
    }
}

static void YTPEScanForPromos(UIView *view, int depth) {
    if (!view || depth > 14) return;
    @try {
        if ([view isKindOfClass:[UILabel class]] && !view.hidden) {
            UILabel *label = (UILabel *)view;
            NSString *text = label.text;
            if ([text isKindOfClass:[NSString class]] && text.length > 0) {
                if (YTPEIsSupportTitle(text) ||
                    [text isEqualToString:@"開発者"] || [text isEqualToString:@"謝辞"]) {
                    YTPEHideAncestorCell(view);
                } else {
                    NSString *fixed = YTPEFixLabelText(text);
                    if (fixed && ![fixed isEqualToString:text]) label.text = fixed;
                    if (YTPEIsPremiumPromoText(text)) YTPEHidePromoContainer(view);
                }
            }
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
            // Photos-only downloads: remove the in-app file only after a
            // successful Photos save. On failure keep it (retry/manual).
            if (success) {
                [[NSFileManager defaultManager] removeItemAtURL:url error:nil];
            }
        }];
    };
    PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
    if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
        save();
    } else if (status == PHAuthorizationStatusNotDetermined) {
        // Requesting AddOnly access without NSPhotoLibraryAddUsageDescription
        // TCC-crashes. Packaging adds the key; only request when it exists.
        NSString *usage = NSBundle.mainBundle.infoDictionary[@"NSPhotoLibraryAddUsageDescription"];
        if (![usage isKindOfClass:[NSString class]] || usage.length == 0) return;
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly
                                                   handler:^(PHAuthorizationStatus granted) {
            if (granted == PHAuthorizationStatusAuthorized || granted == PHAuthorizationStatusLimited) {
                save();
            } else {
                [YTPESeenFiles() addObject:signature];
                YTPESaveSeen();
            }
        }];
    }
}

static void YTPEScanDownloads(void) {
    @try {
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
        BOOL initialized = [d boolForKey:@"__ytpe_photos_init"];
        // Photos-only downloads: save each new video to Photos, then delete
        // the in-app file on success (see completion handler). Audio files
        // are not scanned and remain in-app.
        // Scan Documents and Library/Application Support: download storage
        // location varies by YTPlus version/method (AV1 vs other).
        NSMutableArray<NSString *> *roots = [NSMutableArray array];
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        if (docs) [roots addObject:docs];
        NSString *appSup = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
        if (appSup) [roots addObject:appSup];
        if (roots.count == 0) return;
        NSSet<NSString *> *exts = [NSSet setWithArray:@[@"mp4", @"mov", @"m4v", @"webm", @"mkv"]];
        NSFileManager *fm = [NSFileManager defaultManager];
        BOOL changed = NO;
        for (NSString *root in roots) {
        NSDirectoryEnumerator *en = [fm enumeratorAtURL:[NSURL fileURLWithPath:root]
                             includingPropertiesForKeys:@[NSURLFileSizeKey, NSURLContentModificationDateKey, NSURLIsDirectoryKey]
                                                options:NSDirectoryEnumerationSkipsHiddenFiles
                                           errorHandler:nil];
        for (NSURL *url in en) {
            if (en.level > 4) { [en skipDescendants]; continue; }
            if (![exts containsObject:url.pathExtension.lowercaseString]) continue;
            NSNumber *size = nil; NSDate *mtime = nil;
            [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
            [url getResourceValue:&mtime forKey:NSURLContentModificationDateKey error:nil];
            if (!size || size.unsignedLongLongValue == 0) continue;
            NSString *sig = [NSString stringWithFormat:@"%@|%@", url.path, size];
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
        }
        if (!initialized) {
            [d setBool:YES forKey:@"__ytpe_photos_init"];
            [d synchronize];
            changed = YES;
        }
        if (changed) YTPESaveSeen();
    } @catch (__unused NSException *e) {}
}

#pragma mark - Tab bar -> floating Liquid Glass pill

static void YTPEHideBarLabels(UIView *view, int depth) {
    if (!view || depth > 6) return;
    if ([view isKindOfClass:[UILabel class]]) {
        ((UILabel *)view).hidden = YES;
        return;
    }
    // Hide hairline separators.
    if (view.bounds.size.height > 0 && view.bounds.size.height <= 1.0 &&
        view.bounds.size.width > 100) {
        view.hidden = YES;
    }
    for (UIView *sub in view.subviews) YTPEHideBarLabels(sub, depth + 1);
}

static void YTPEGlassifyBar(UIView *bar) {
    @try {
        static BOOL adjusting = NO;
        if (adjusting) return;
        UIView *superview = bar.superview;
        if (!superview) return;
        CGFloat h = bar.bounds.size.height;
        CGFloat w = bar.bounds.size.width;
        if (h < 36 || h > 110 || w < 200) return;
        CGFloat screenWidth = UIScreen.mainScreen.bounds.size.width;
        BOOL fullWidth = (w >= screenWidth * 0.9);
        adjusting = YES;
        CGFloat radius = h / 2.0;
        bar.backgroundColor = [UIColor clearColor];
        bar.layer.cornerRadius = radius;
        bar.layer.cornerCurve = kCACornerCurveContinuous;
        bar.layer.borderWidth = 0.5;
        BOOL dark = (bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        bar.layer.borderColor = [UIColor colorWithWhite:(dark ? 1.0 : 0.0)
                                                  alpha:(dark ? 0.35 : 0.18)].CGColor;
        bar.layer.shadowColor = [UIColor blackColor].CGColor;
        bar.layer.shadowOpacity = dark ? 0.35 : 0.18;
        bar.layer.shadowRadius = 18.0;
        bar.layer.shadowOffset = CGSizeMake(0, 8);
        bar.clipsToBounds = NO;
        static const void *kGlassKey = &kGlassKey;
        UIView *glass = objc_getAssociatedObject(bar, kGlassKey);
        if (!glass || glass.superview != bar) {
            UIVisualEffect *effect = nil;
            Class glassCls = NSClassFromString(@"UIGlassEffect");
            if (glassCls && [glassCls instancesRespondToSelector:@selector(initWithStyle:)]) {
                effect = [[glassCls alloc] initWithStyle:0];
            }
            if (!effect) {
                effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
            }
            UIVisualEffectView *ev = [[UIVisualEffectView alloc] initWithEffect:effect];
            ev.userInteractionEnabled = NO;
            ev.clipsToBounds = YES;
            [bar insertSubview:ev atIndex:0];
            objc_setAssociatedObject(bar, kGlassKey, ev, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            glass = ev;
        }
        glass.frame = bar.bounds;
        glass.layer.cornerRadius = radius;
        glass.layer.cornerCurve = kCACornerCurveContinuous;
        glass.clipsToBounds = YES;
        [bar sendSubviewToBack:glass];
        // Icon-only like current real YouTube.
        for (UIView *sub in bar.subviews) {
            if (sub != glass) YTPEHideBarLabels(sub, 0);
        }
        // Old full-width bar -> floating pill via transform (no constraint
        // fighting; taps follow the transform). Inset sides + lift up.
        if (fullWidth) {
            CGFloat targetWidth = MIN(screenWidth - 32.0, 560.0);
            CGFloat scaleX = targetWidth / w;
            if (scaleX < 0.7) scaleX = 0.7;
            if (scaleX > 1.0) scaleX = 1.0;
            CGAffineTransform t = CGAffineTransformMakeScale(scaleX, 1.0);
            t = CGAffineTransformTranslate(t, 0, -12.0);
            if (!CGAffineTransformEqualToTransform(bar.transform, t)) {
                bar.transform = t;
            }
        }
        adjusting = NO;
    } @catch (__unused NSException *e) {}
}

%group YTPEFloatingBar
%hook YTFloatingPivotBarView
- (void)layoutSubviews {
    %orig;
    YTPEGlassifyBar((UIView *)self);
}
%end
%end

%group YTPEPivotBar
%hook YTPivotBarView
- (void)layoutSubviews {
    %orig;
    YTPEGlassifyBar((UIView *)self);
}
%end
%end

#pragma mark - Shorts / feed ads

static void YTPEHideAdView(UIView *view) {
    @try {
        view.hidden = YES;
        view.alpha = 0;
        view.userInteractionEnabled = NO;
    } @catch (__unused NSException *e) {}
}

static void YTPESkipShortsAd(UIView *view) {
    @try {
        static const void *kSkippedKey = &kSkippedKey;
        if (objc_getAssociatedObject(view, kSkippedKey)) return;
        UIView *candidate = view.superview;
        UIScrollView *scroll = nil;
        for (int i = 0; i < 12 && candidate; i++) {
            if ([candidate isKindOfClass:[UIScrollView class]]) {
                scroll = (UIScrollView *)candidate;
                break;
            }
            candidate = candidate.superview;
        }
        if (!scroll || !scroll.pagingEnabled) return;
        objc_setAssociatedObject(view, kSkippedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            @try {
                CGFloat pageH = scroll.bounds.size.height;
                if (pageH <= 0) return;
                CGFloat maxY = scroll.contentSize.height - pageH;
                CGFloat nextY = scroll.contentOffset.y + pageH;
                if (nextY <= maxY + 1.0) {
                    [scroll setContentOffset:CGPointMake(scroll.contentOffset.x, nextY)
                                    animated:YES];
                }
            } @catch (__unused NSException *e) {}
        });
    } @catch (__unused NSException *e) {}
}

%group YTPEAds
%hook YTShortsAdsContentPresenterView
- (void)layoutSubviews {
    %orig;
    YTPEHideAdView((UIView *)self);
    YTPESkipShortsAd((UIView *)self);
}
%end
%hook YTAppCompanionAdCell
- (void)layoutSubviews {
    %orig;
    YTPEHideAdView((UIView *)self);
}
%end
%hook YTCompanionAdCell
- (void)layoutSubviews {
    %orig;
    YTPEHideAdView((UIView *)self);
}
%end
%hook YTAdsWebViewCell
- (void)layoutSubviews {
    %orig;
    YTPEHideAdView((UIView *)self);
}
%end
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
        }
        if (copy.count != options.count) {
            [controller setValue:[copy copy] forKey:@"_options"];
        }
        objc_setAssociatedObject(controller, @selector(YTPEAddSpeedOptions), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {}
}

%group YTPEVarispeedA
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
%end

%group YTPEVarispeedB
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
%end

static BOOL YTPEItemIsSupport(id item) {
    @try {
        for (NSString *key in @[@"title", @"text", @"name", @"accessibilityLabel",
                                @"detailText", @"subtitle", @"headerTitle"]) {
            id v = nil;
            @try { v = [item valueForKey:key]; } @catch (__unused NSException *e) {}
            if ([v isKindOfClass:[NSString class]] && YTPEIsSupportTitle(v)) return YES;
            if ([v isKindOfClass:[NSAttributedString class]] &&
                YTPEIsSupportTitle([(NSAttributedString *)v string])) return YES;
        }
        NSString *desc = [item description];
        if ([desc isKindOfClass:[NSString class]] && desc.length < 500 &&
            YTPEIsSupportTitle(desc)) return YES;
    } @catch (__unused NSException *e) {}
    return NO;
}

#pragma mark - Support menu removal / account links / hardcoded JP

%group YTPESettings
%hook YTSettingsViewController
- (void)setSectionItems:(NSArray *)items forCategory:(NSUInteger)category title:(NSString *)title icon:(id)icon titleDescription:(NSString *)titleDescription headerHidden:(BOOL)headerHidden {
    @try {
        if (YTPEIsSupportSection(title)) {
            %orig(@[], category, @"", icon, titleDescription, YES);
            return;
        }
        NSMutableArray *filtered = [NSMutableArray array];
        for (id item in items) {
            if (YTPEItemIsSupport(item)) continue;
            [filtered addObject:item];
        }
        %orig(filtered, category, YTPEHardcodedJP(title), icon, titleDescription, headerHidden);
        return;
    } @catch (__unused NSException *e) {}
    %orig;
}
- (void)setSectionItems:(NSArray *)items forCategory:(NSUInteger)category title:(NSString *)title titleDescription:(NSString *)titleDescription headerHidden:(BOOL)headerHidden {
    @try {
        if (YTPEIsSupportSection(title)) {
            %orig(@[], category, @"", titleDescription, YES);
            return;
        }
        NSMutableArray *filtered = [NSMutableArray array];
        for (id item in items) {
            if (YTPEItemIsSupport(item)) continue;
            [filtered addObject:item];
        }
        %orig(filtered, category, YTPEHardcodedJP(title), titleDescription, headerHidden);
        return;
    } @catch (__unused NSException *e) {}
    %orig;
}
%end

%hook YTUIUtils
+ (BOOL)openURL:(NSURL *)url {
    @try {
        NSString *s = url.absoluteString.lowercaseString;
        if (s && ([s containsString:@"dayanch96"] || [s containsString:@"paypal.me"] ||
                  [s containsString:@"buymeacoffee"] || [s containsString:@"boosty.to"] ||
                  [s containsString:@"t.me/"] || [s containsString:@"telegram"] ||
                  [s containsString:@"github.com/sponsors"] || [s containsString:@"dvntm"])) {
            return %orig([NSURL URLWithString:@"https://github.com/d51youkun/YouTubePro"]);
        }
    } @catch (__unused NSException *e) {}
    return %orig;
}
%end

%hook YTActionSheetAction
+ (id)actionWithTitle:(NSString *)title iconImage:(id)icon secondaryIconImage:(id)secondary accessibilityIdentifier:(NSString *)identifier handler:(id)handler {
    return %orig(YTPEHardcodedJP(title), icon, secondary, identifier, handler);
}
%end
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
        // No global UILabel/UIButton swizzles: developer-name replacement
        // happens only through the YTLite-bundle string path above.
        Method m4 = class_getInstanceMethod([NSBundle class], @selector(objectForInfoDictionaryKey:));
        if (m4) {
            orig_objectForInfoDictionaryKey = (void *)method_getImplementation(m4);
            method_setImplementation(m4, (IMP)ytpe_objectForInfoDictionaryKey);
        }
        Method m5 = class_getInstanceMethod([NSBundle class], @selector(infoDictionary));
        if (m5) {
            orig_infoDictionary = (void *)method_getImplementation(m5);
            method_setImplementation(m5, (IMP)ytpe_infoDictionary);
        }

        // Optional-class hooks: only install when the class exists in
        // this YouTube version (e.g. no floating tab bar on older bases).
        if (NSClassFromString(@"YTFloatingPivotBarView")) {
            %init(YTPEFloatingBar);
        }
        if (NSClassFromString(@"YTPivotBarView")) {
            %init(YTPEPivotBar);
        }
        if (NSClassFromString(@"YTShortsAdsContentPresenterView") ||
            NSClassFromString(@"YTAppCompanionAdCell")) {
            %init(YTPEAds);
        }
        if (NSClassFromString(@"YTVarispeedSwitchController")) {
            %init(YTPEVarispeedA);
        }
        if (NSClassFromString(@"YTVarispeedSwitchControllerImpl")) {
            %init(YTPEVarispeedB);
        }
        if (NSClassFromString(@"YTSettingsViewController") &&
            NSClassFromString(@"YTUIUtils") &&
            NSClassFromString(@"YTActionSheetAction")) {
            %init(YTPESettings);
        }

        // Delay background work well past launch.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES block:^(__unused NSTimer *timer) {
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
