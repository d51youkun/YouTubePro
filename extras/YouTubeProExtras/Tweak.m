#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>

extern NSDictionary<NSString *, NSString *> *YTPETranslations(void);

static NSString *const kSuite = @"com.dvntm.ytlite";

// Packaging injects YTPEBaseVersion / YTPEYTPlusVersion / YTPEModVersion
// into Info.plist so one extras build works on any base. Fallbacks are
// the 1.0.4 configuration (21.43.5 / YTPlus 5.2.2).
static NSString *YTPEInfoValue(NSString *key, NSString *fallback) {
    // Read Info.plist from disk (cached): going through
    // -[NSBundle infoDictionary] would recurse into our own hook.
    static NSDictionary *rawInfo = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @try {
            NSString *path = [NSBundle.mainBundle.bundlePath
                stringByAppendingPathComponent:@"Info.plist"];
            rawInfo = [NSDictionary dictionaryWithContentsOfFile:path] ?: @{};
        } @catch (__unused NSException *e) { rawInfo = @{}; }
    });
    id v = rawInfo[key];
    if ([v isKindOfClass:[NSString class]] && [v length] > 0) return v;
    return fallback;
}
static NSString *YTPEBaseVersion(void) { return YTPEInfoValue(@"YTPEBaseVersion", @"21.24.3"); }
static NSString *YTPEYTPlusVersion(void) { return YTPEInfoValue(@"YTPEYTPlusVersion", @"5.2.2"); }
static NSString *YTPEModVersion(void) { return YTPEInfoValue(@"YTPEModVersion", @"1.4.4"); }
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
            @"Watch later": @"後で見る",
            @"Save to Watch later": @"後で見るに保存",
            @"Save to playlist": @"再生リストに保存",
            @"Add to queue": @"キューに追加",
            @"Not interested": @"興味なし",
            @"Don't recommend channel": @"このチャンネルをおすすめしない",
            @"Report": @"報告",
            @"Block": @"ブロック",
            @"Copy link": @"リンクをコピー",
            @"Copy": @"コピー",
            @"Open in Safari": @"Safariで開く",
            @"Playback speed": @"再生速度",
            @"Captions": @"字幕",
            @"Loop": @"ループ",
            @"Loop video": @"動画をループ",
            @"Stats for nerds": @"詳細統計情報",
            @"Ambient mode": @"アンビエントモード",
            @"Stable volume": @"音量を安定化",
            @"Voice boost": @"音声ブースト",
            @"Sleep timer": @"スリープタイマー",
            @"Turn off": @"オフにする",
            @"On": @"オン",
            @"Off": @"オフ",
            @"More": @"その他",
            @"Less": @"閉じる",
            @"Show more": @"もっと見る",
            @"Show less": @"表示を減らす",
            @"Subscribe": @"チャンネル登録",
            @"Unsubscribe": @"登録解除",
            @"Join": @"メンバーになる",
            @"Thanks": @"Thanks",
            @"Clip": @"クリップ",
            @"Download video": @"動画をダウンロード",
            @"Download audio": @"音声をダウンロード",
            @"Download thumbnail": @"サムネイルをダウンロード",
            @"Copy video info": @"動画情報をコピー",
            @"Save post": @"投稿を保存",
            @"Save profile picture": @"プロフィール画像を保存",
            @"Save comment": @"コメントを保存",
            @"Translate": @"翻訳",
            @"Pin": @"固定",
            @"Unpin": @"固定解除",
            @"Edit": @"編集",
            @"Remove": @"削除",
            @"Remove from Watch later": @"後で見るから削除",
            @"Mark as watched": @"視聴済みにする",
            @"Mark as unwatched": @"未視聴にする",
            @"Play next in queue": @"次に再生",
            @"Save to queue": @"キューに保存",
            @"Clear queue": @"キューをクリア",
            @"Shuffle": @"シャッフル",
            @"Repeat": @"リピート",
            @"Autoplay": @"自動再生",
            @"Miniplayer": @"ミニプレイヤー",
            @"Picture in picture": @"ピクチャ・イン・ピクチャ",
            @"Background play": @"バックグラウンド再生",
            @"Notifications": @"通知",
            @"Account": @"アカウント",
            @"Privacy": @"プライバシー",
            @"Terms": @"利用規約",
            @"Help": @"ヘルプ",
            @"Feedback": @"フィードバック",
        };
    });
    return map[text] ?: YTPERebrand(text);
}

static BOOL YTPEIsSupportTitle(NSString *title) {
    if (![title isKindOfClass:[NSString class]] || title.length == 0) return NO;
    // Settings import/export must always stay (user plist loading).
    for (NSString *keep in @[@"Import", @"Export", @"インポート", @"エクスポート",
                             @"読み込", @"書き出", @"設定ファイル", @"plist"]) {
        if ([title containsString:keep]) return NO;
    }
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

// Restricted label fix: only the settings footer and exact branding
// strings. Never rewrites arbitrary label text (video titles etc.).
static NSString *YTPEFixBrandingLabel(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return text;
    if ([text hasPrefix:@"YouTube Plus:"] || [text hasPrefix:@"YouTubePlus:"] ||
        [text hasPrefix:@"YTPlus:"] || [text hasPrefix:@"YTLite:"]) {
        return [NSString stringWithFormat:@"YouTubePro: %@ \u2022 YouTube: %@",
                YTPEModVersion(), YTPEBaseVersion()];
    }
    if ([text isEqualToString:@"YouTube Plus"] || [text isEqualToString:@"YouTubePlus"] ||
        [text isEqualToString:@"YouTube Plus 設定"] || [text isEqualToString:@"YouTubePlus 設定"]) {
        return YTPERebrand(text);
    }
    return text;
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
        // 1.4.7: speedIndex must stay 1 (official hold-to-2x
        // passthrough) even after the user imports their plist
        // (which carries speedIndex=3). Force on every launch.
        [defaults setInteger:1 forKey:@"speedIndex"];
        // 1.5.1: no UI tweaks. Neutralize UI-altering YTLite keys on
        // every launch (also after plist import) so the official
        // 21.50.4 UI stays exactly as stock.
        // 1.5.4: pin the official logged-in five-tab set including
        // create (FEuploads). The 1.5.2 four-tab pin was what kept
        // the bar in the old 4-tab (logged-out) form on device.
        [defaults setObject:@[@"FEwhat_to_watch", @"FEshorts",
                              @"FEuploads", @"FEsubscriptions",
                              @"FElibrary"]
                     forKey:@"activeTabs"];
        [defaults setInteger:0 forKey:@"logoIndex"];
        [defaults setInteger:0 forKey:@"startupAnimation"];
        for (NSString *uiKey in @[@"hideAutoplay", @"hideMixPlaylists",
                @"carouselNoShopping", @"carouselNoTrends",
                @"playerNoHype", @"playerNoRemix", @"playerNoReport",
                @"playerNoStopAds", @"playerNoThanks",
                @"shortsNoAudioButton", @"shortsNoProducts",
                @"shortsNoRemix", @"shortsNoSuggestion",
                @"noWatermarks", @"portraitFullscreen",
                @"ytlMuteButton", @"classicQuality",
                @"oldYTUI", @"hideTabBarLabels", @"tabBarLabels",
                @"floatingTabBar", @"oldPivotBar", @"classicTabBar"]) {
            [defaults setBool:NO forKey:uiKey];
        }
        if ([defaults floatForKey:@"playbackRate"] == 3.0f) {
            [defaults removeObjectForKey:@"playbackRate"];
        }
        NSString *marker = @"__ytpe_defaults_v6";
        if ([defaults boolForKey:marker]) {
            [defaults synchronize];
            return;
        }
        NSDictionary *values = @{
            @"adjustByFinger": @NO,
            @"autoGenCaps": @YES,
            @"cellQualityIndex": @1,
            @"classicQuality": @NO,
            @"hasShownWelcome": @YES,
            @"hideShortsPromoCards": @YES,
            @"keepSubsShorts": @YES,
            @"noContentWarning": @YES,
            @"noPromotionCards": @YES,
            @"shortsPlaybackIndex": @1,
            @"speedControls": @YES,
            @"speedIndex": @1,
            @"stockVolumeHUD": @YES,
            @"wiFiQualityIndex": @1,
            @"ytlSleepTimerIndex": @3,
        };
        for (NSString *key in values) {
            if ([defaults objectForKey:key] == nil) {
                [defaults setObject:values[key] forKey:key];
            }
        }
        // Shorts/feed ad removal settings (candidate key names across
        // YTPlus 5.2/6.0; unknown keys are harmless). Set only when
        // absent so manual user choices are respected.
        for (NSString *key in @[@"removeAds", @"noAds", @"hideAds", @"blockAds",
                                @"adBlock", @"removeShortsAds", @"shortsNoAds",
                                @"noShortsAds", @"hideShortsAds",
                                @"hideShortsAdsCards", @"shortsNoAdsCards"]) {
            if ([defaults objectForKey:key] == nil) {
                [defaults setBool:YES forKey:key];
            }
        }
        if ([defaults floatForKey:@"playbackRate"] == 3.0f) {
            [defaults removeObjectForKey:@"playbackRate"];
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


static id (*orig_objectForInfoDictionaryKey)(NSBundle *, SEL, NSString *);
static id ytpe_objectForInfoDictionaryKey(NSBundle *self, SEL _cmd, NSString *key) {
    @try {
        if (self == NSBundle.mainBundle &&
            ([key isEqualToString:@"CFBundleShortVersionString"] ||
             [key isEqualToString:@"CFBundleVersion"])) {
            return YTPEBaseVersion();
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
            copy[@"CFBundleShortVersionString"] = YTPEBaseVersion();
            copy[@"CFBundleVersion"] = YTPEBaseVersion();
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

static void YTPEScanForPromos(UIView *view, int depth) {
    if (!view || depth > 12 || view.hidden) return;
    @try {
        if ([view isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)view;
            NSString *text = label.text;
            NSString *fixed = YTPEFixBrandingLabel(text);
            if (fixed && ![fixed isEqualToString:text]) label.text = fixed;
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
            // Photos-only downloads: remove the in-app file only after a
            // successful Photos save. On failure keep it.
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
        // the in-app file on success. Audio files are not scanned and
        // remain in-app. Existing files are marked seen on first run.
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
    } @catch (__unused NSException *e) {}
    return NO;
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
static void YTPEDisableRemoteCommands(void) {
    @try {
        Class cls = NSClassFromString(@"MPRemoteCommandCenter");
        if (!cls) return;
        id center = [cls performSelector:@selector(sharedCommandCenter)];
        if (!center) return;
        NSArray<NSString *> *names = @[
            @"playCommand", @"pauseCommand", @"stopCommand",
            @"togglePlayPauseCommand", @"nextTrackCommand",
            @"previousTrackCommand", @"seekForwardCommand",
            @"seekBackwardCommand", @"skipForwardCommand",
            @"skipBackwardCommand", @"changePlaybackPositionCommand",
            @"changePlaybackRateCommand", @"changeRepeatModeCommand",
            @"changeShuffleModeCommand", @"ratingCommand",
            @"likeCommand", @"dislikeCommand", @"bookmarkCommand",
            @"enableLanguageOptionCommand", @"disableLanguageOptionCommand",
        ];
        for (NSString *name in names) {
            SEL sel = NSSelectorFromString(name);
            if (![center respondsToSelector:sel]) continue;
            id command = [center performSelector:sel];
            if (!command) continue;
            if ([command respondsToSelector:@selector(setEnabled:)]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(
                    command, @selector(setEnabled:), NO);
            }
            if ([command respondsToSelector:@selector(removeTarget:)]) {
                [command performSelector:@selector(removeTarget:)
                              withObject:nil];
            }
        }
    } @catch (__unused NSException *e) {}
}

static void YTPEEndLiveActivities(void) {
    @try {
        // ActivityKit is Swift-generic; best-effort runtime attempt only.
        Class cls = NSClassFromString(@"ActivityKit.Activity");
        if (!cls) return;
        if ([cls respondsToSelector:@selector(activities)]) {
            id activities = [cls performSelector:@selector(activities)];
            for (id activity in activities) {
                if ([activity respondsToSelector:@selector(endWithContent:dismissalPolicy:)]) {
                    ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(
                        activity,
                        @selector(endWithContent:dismissalPolicy:),
                        nil, 0);
                }
            }
        }
    } @catch (__unused NSException *e) {}
}

static void YTPESuppressNowPlaying(void) {
    @try {
        Class cls = NSClassFromString(@"MPNowPlayingInfoCenter");
        if (cls) {
            id center = [cls performSelector:@selector(defaultCenter)];
            // Clearing (nil info / unknown state) is allowed through
            // our hooks; everything else is dropped there.
            if ([center respondsToSelector:@selector(setNowPlayingInfo:)]) {
                [center performSelector:@selector(setNowPlayingInfo:)
                             withObject:nil];
            }
            if ([center respondsToSelector:@selector(setPlaybackState:)]) {
                ((void (*)(id, SEL, NSInteger))objc_msgSend)(
                    center, @selector(setPlaybackState:), 0);
            }
        }
    } @catch (__unused NSException *e) {}
    YTPEDisableRemoteCommands();
    YTPEEndLiveActivities();
}

#pragma clang diagnostic pop
#pragma mark - Runtime swizzling (no CydiaSubstrate / ElleKit)

// YouTubePro 1.1.0: extras rewritten from scratch with plain ObjC
// runtime swizzling only. The previous Logos build linked
// /Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate, which
// does not exist inside AppNext, so dlopen failed and the app crashed
// on open. This dylib links only system frameworks.

static IMP YTPESwizzle(Class cls, SEL sel, IMP replacement, BOOL isClassMethod) {
    if (!cls || !sel || !replacement) return NULL;
    Class target = isClassMethod ? object_getClass(cls) : cls;
    Method m = isClassMethod ? class_getClassMethod(cls, sel)
                             : class_getInstanceMethod(cls, sel);
    if (!m) return NULL;
    IMP orig = method_getImplementation(m);
    // If the method is inherited, add an override on the target class
    // first so we never mutate a superclass shared with other classes.
    if (!class_addMethod(target, sel, replacement, method_getTypeEncoding(m))) {
        method_setImplementation(m, replacement);
    }
    return orig;
}

#pragma mark - Playback speed hooks

static void (*orig_varispeedSetDelegateA)(id, SEL, id);
static void ytpe_varispeedSetDelegateA(id self, SEL _cmd, id delegate) {
    YTPEAddSpeedOptions(self);
    if (orig_varispeedSetDelegateA) orig_varispeedSetDelegateA(self, _cmd, delegate);
}
static id (*orig_varispeedOptionsA)(id, SEL);
static id ytpe_varispeedOptionsA(id self, SEL _cmd) {
    YTPEAddSpeedOptions(self);
    return orig_varispeedOptionsA ? orig_varispeedOptionsA(self, _cmd) : nil;
}
static void (*orig_varispeedSetDelegateB)(id, SEL, id);
static void ytpe_varispeedSetDelegateB(id self, SEL _cmd, id delegate) {
    YTPEAddSpeedOptions(self);
    if (orig_varispeedSetDelegateB) orig_varispeedSetDelegateB(self, _cmd, delegate);
}
static id (*orig_varispeedOptionsB)(id, SEL);
static id ytpe_varispeedOptionsB(id self, SEL _cmd) {
    YTPEAddSpeedOptions(self);
    return orig_varispeedOptionsB ? orig_varispeedOptionsB(self, _cmd) : nil;
}

#pragma mark - Settings: support removal

static NSArray *YTPEFilteredSectionItems(NSArray *items) {
    NSMutableArray *filtered = [NSMutableArray array];
    for (id item in items) {
        if (YTPEItemIsSupport(item)) continue;
        [filtered addObject:item];
    }
    return filtered;
}

static void (*orig_setSectionItemsIcon)(id, SEL, NSArray *, NSUInteger, NSString *, id, NSString *, BOOL);
static void ytpe_setSectionItemsIcon(id self, SEL _cmd, NSArray *items, NSUInteger category,
                                     NSString *title, id icon, NSString *titleDescription,
                                     BOOL headerHidden) {
    @try {
        if (YTPEIsSupportSection(title)) {
            orig_setSectionItemsIcon(self, _cmd, @[], category, @"", icon, titleDescription, YES);
            return;
        }
        orig_setSectionItemsIcon(self, _cmd, YTPEFilteredSectionItems(items), category,
                                 YTPEHardcodedJP(title), icon, titleDescription, headerHidden);
        return;
    } @catch (__unused NSException *e) {}
    orig_setSectionItemsIcon(self, _cmd, items, category, title, icon, titleDescription, headerHidden);
}

static void (*orig_setSectionItemsPlain)(id, SEL, NSArray *, NSUInteger, NSString *, NSString *, BOOL);
static void ytpe_setSectionItemsPlain(id self, SEL _cmd, NSArray *items, NSUInteger category,
                                      NSString *title, NSString *titleDescription,
                                      BOOL headerHidden) {
    @try {
        if (YTPEIsSupportSection(title)) {
            orig_setSectionItemsPlain(self, _cmd, @[], category, @"", titleDescription, YES);
            return;
        }
        orig_setSectionItemsPlain(self, _cmd, YTPEFilteredSectionItems(items), category,
                                  YTPEHardcodedJP(title), titleDescription, headerHidden);
        return;
    } @catch (__unused NSException *e) {}
    orig_setSectionItemsPlain(self, _cmd, items, category, title, titleDescription, headerHidden);
}

static BOOL (*orig_openURL)(id, SEL, NSURL *);
static BOOL ytpe_openURL(id self, SEL _cmd, NSURL *url) {
    @try {
        NSString *s = url.absoluteString.lowercaseString;
        if (s && ([s containsString:@"dayanch96"] || [s containsString:@"paypal.me"] ||
                  [s containsString:@"buymeacoffee"] || [s containsString:@"boosty.to"] ||
                  [s containsString:@"t.me/"] || [s containsString:@"telegram"] ||
                  [s containsString:@"github.com/sponsors"] || [s containsString:@"dvntm"])) {
            return orig_openURL(self, _cmd,
                [NSURL URLWithString:@"https://github.com/d51youkun/YouTubePro"]);
        }
    } @catch (__unused NSException *e) {}
    return orig_openURL(self, _cmd, url);
}

static id (*orig_actionWithTitle)(id, SEL, NSString *, id, id, NSString *, id);
static id ytpe_actionWithTitle(id self, SEL _cmd, NSString *title, id icon, id secondary,
                               NSString *identifier, id handler) {
    return orig_actionWithTitle(self, _cmd, YTPEHardcodedJP(title), icon, secondary,
                                identifier, handler);
}

#pragma mark - Ads: hide only

static void (*orig_layoutSubviews1)(id, SEL);
static void ytpe_layoutSubviews1(id self, SEL _cmd) {
    if (orig_layoutSubviews1) orig_layoutSubviews1(self, _cmd);
    ((UIView *)self).hidden = YES;
}
static void (*orig_layoutSubviews2)(id, SEL);
static void ytpe_layoutSubviews2(id self, SEL _cmd) {
    if (orig_layoutSubviews2) orig_layoutSubviews2(self, _cmd);
    ((UIView *)self).hidden = YES;
}
static void (*orig_layoutSubviews3)(id, SEL);
static void ytpe_layoutSubviews3(id self, SEL _cmd) {
    if (orig_layoutSubviews3) orig_layoutSubviews3(self, _cmd);
    ((UIView *)self).hidden = YES;
}
static void (*orig_layoutSubviews4)(id, SEL);
static void ytpe_layoutSubviews4(id self, SEL _cmd) {
    if (orig_layoutSubviews4) orig_layoutSubviews4(self, _cmd);
    ((UIView *)self).hidden = YES;
}


#pragma mark - Settings item factory: drop support/developer rows

static id (*orig_itemWithTitle)(id, SEL, NSString *, NSString *, id, id);
static id ytpe_itemWithTitle(id self, SEL _cmd, NSString *title, NSString *aid, id detail, id select) {
    if (YTPEIsSupportTitle(title)) {
        return orig_itemWithTitle(self, _cmd, nil, aid, nil, nil);
    }
    return orig_itemWithTitle(self, _cmd, YTPERebrand(title), aid, detail, select);
}

#pragma mark - Dynamic Island / Now Playing suppression (strong)

static void (*orig_npSetInfo)(id, SEL, id);
static void ytpe_npSetInfo(id self, SEL _cmd, id info) {
    if (!info && orig_npSetInfo) orig_npSetInfo(self, _cmd, nil);
}
static id ytpe_npInfo(id self, SEL _cmd) { return nil; }
static void (*orig_npSetState)(id, SEL, NSInteger);
static void ytpe_npSetState(id self, SEL _cmd, NSInteger state) {
    if (orig_npSetState) orig_npSetState(self, _cmd, 0);
}
static NSInteger ytpe_npState(id self, SEL _cmd) { return 0; }

static void (*orig_rcSetEnabled)(id, SEL, BOOL);
static void ytpe_rcSetEnabled(id self, SEL _cmd, BOOL enabled) {
    if (orig_rcSetEnabled) orig_rcSetEnabled(self, _cmd, NO);
}
static BOOL ytpe_rcIsEnabled(id self, SEL _cmd) { return NO; }

static void (*orig_setExternalMetadata)(id, SEL, NSArray *);
static void ytpe_setExternalMetadata(id self, SEL _cmd, NSArray *metadata) {
    if (!metadata && orig_setExternalMetadata)
        orig_setExternalMetadata(self, _cmd, nil);
}

static void (*orig_sessionSetInfo)(id, SEL, id);
static void ytpe_sessionSetInfo(id self, SEL _cmd, id info) {
    if (!info && orig_sessionSetInfo) orig_sessionSetInfo(self, _cmd, nil);
}
static void (*orig_sessionSetState)(id, SEL, NSInteger);
static void ytpe_sessionSetState(id self, SEL _cmd, NSInteger state) {
    if (orig_sessionSetState) orig_sessionSetState(self, _cmd, 0);
}
static BOOL ytpe_sessionCanBecomeActive(id self, SEL _cmd) { return NO; }
static void ytpe_sessionBecomeActive(id self, SEL _cmd,
                                     void (^completion)(BOOL, NSError *)) {
    if (completion) completion(NO, nil);
}

static void ytpe_ytUpdateNowPlaying(id self, SEL _cmd, id model, BOOL ignore, BOOL update) {
    // Never publish model / remote commands to the system or host.
}

#pragma mark - Settings root model: drop developer/credits sections

// 1.3.0 failure cause: YTLite 5.2.2 does not build its settings page
// through YTSettingsViewController setSectionItems:... (that path is
// only used to inject the entry row into YouTube's own settings).
// The page itself is a custom model built by YTPSettingsBuilder
// (rootTable / devSection / creditsSection, verified in the shipped
// YTLite.dylib ObjC metadata), so the section/item hooks never fired
// for the developer and credits sections. Filter the root model here.

static id YTPEKVC(id obj, NSString *key) {
    @try { return [obj valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}

static BOOL YTPEModelIsSupport(id obj, int depth) {
    if (!obj || depth > 4) return NO;
    @try {
        for (NSString *key in @[@"title", @"header", @"headerTitle", @"name",
                                @"text", @"subtitle", @"detailText"]) {
            id v = YTPEKVC(obj, key);
            if ([v isKindOfClass:[NSString class]] &&
                (YTPEIsSupportTitle(v) || YTPEIsSupportSection(v))) return YES;
            if ([v isKindOfClass:[NSAttributedString class]] &&
                YTPEIsSupportTitle([(NSAttributedString *)v string])) return YES;
        }
        // A section whose entries are all support rows is a support section.
        for (NSString *key in @[@"entries", @"items", @"rows", @"cells"]) {
            id list = YTPEKVC(obj, key);
            if ([list isKindOfClass:[NSArray class]] && [(NSArray *)list count] > 0) {
                BOOL all = YES;
                for (id entry in (NSArray *)list) {
                    if (!YTPEModelIsSupport(entry, depth + 1)) { all = NO; break; }
                }
                if (all) return YES;
            }
        }
    } @catch (__unused NSException *e) {}
    return NO;
}

static void YTPEFilterSettingsModel(id model, int depth) {
    if (!model || depth > 4) return;
    @try {
        for (NSString *key in @[@"sections", @"entries", @"items", @"rows", @"cells"]) {
            id list = YTPEKVC(model, key);
            if (![list isKindOfClass:[NSArray class]]) continue;
            NSMutableArray *kept = [NSMutableArray array];
            for (id entry in (NSArray *)list) {
                if (YTPEModelIsSupport(entry, 0)) continue;
                YTPEFilterSettingsModel(entry, depth + 1);
                [kept addObject:entry];
            }
            if (kept.count != [(NSArray *)list count]) {
                @try { [model setValue:[kept copy] forKey:key]; }
                @catch (__unused NSException *e) {
                    @try {
                        id mutable = YTPEKVC(model, key);
                        if ([mutable isKindOfClass:[NSMutableArray class]]) {
                            [(NSMutableArray *)mutable setArray:kept];
                        }
                    } @catch (__unused NSException *e2) {}
                }
            }
        }
    } @catch (__unused NSException *e) {}
}

static id (*orig_rootTable)(id, SEL);
static id ytpe_rootTable(id self, SEL _cmd) {
    id model = orig_rootTable ? orig_rootTable(self, _cmd) : nil;
    @try { YTPEFilterSettingsModel(model, 0); } @catch (__unused NSException *e) {}
    return model;
}

#pragma mark - Japanese for bundled tweak settings (exact-match label fix)

// Other tweaks' settings pages hardcode English. Replace exact label
// texts only (dictionary lookup), plus branding/credit patterns, so
// video titles and user content are never rewritten.
static NSString *YTPEFixTweakLabel(NSString *text) {
    if (![text isKindOfClass:[NSString class]] || text.length == 0) return text;
    static NSDictionary<NSString *, NSString *> *map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"Tweaks": @"調整",
            @"MaxTube Extras": @"YouTubePro",
            @"YouTubePro Extras": @"YouTubePro",
            @"Default": @"標準",
            @"Light": @"ライト",
            @"Almost White": @"ほぼ白",
            @"Softer": @"柔らかく",
            @"Slightly Lighter": @"少し明るく",
            @"Enable Low Contrast Mode": @"低コントラストモードを有効にする",
            @"Low Contrast Intensity": @"低コントラストの強さ",
            @"Restart YouTube after changing any option.": @"オプションを変更したらYouTubeを再起動してください。",
            @"Restart YouTube after changing this option.": @"このオプションを変更したらYouTubeを再起動してください。",
            @"Reduces UI contrast for a more comfortable viewing experience. Some UI elements are still unaffected due to legacy code and will be updated in a future release.": @"UIのコントラストを下げて見やすくします。一部のUI要素は旧コードのためまだ影響を受けず、今後のリリースで更新されます。",
            @"Enable Gonerino": @"Gonerinoを有効にする",
            @"Blocked Content": @"ブロック済みコンテンツ",
            @"Blocked Channels": @"ブロック済みチャンネル",
            @"Blocked Videos": @"ブロック済み動画",
            @"Blocked Words": @"ブロック済みワード",
            @"Add Channel": @"チャンネルを追加",
            @"Add Word": @"ワードを追加",
            @"Block channel": @"チャンネルをブロック",
            @"Block video": @"動画をブロック",
            @"Block a new channel": @"新しいチャンネルをブロック",
            @"Block a new word or phrase": @"新しいワードやフレーズをブロック",
            @"Channel Name": @"チャンネル名",
            @"Word or phrase": @"ワードまたはフレーズ",
            @"Enter a word or phrase to block": @"ブロックするワードやフレーズを入力",
            @"Enter the channel name to block": @"ブロックするチャンネル名を入力",
            @"Check for Updates": @"アップデートを確認",
            @"Check for Gonerino updates on launch": @"起動時にGonerinoのアップデートを確認",
            @"Display the quick toggle in the top navigation bar": @"上部ナビゲーションバーにクイック切り替えを表示",
            @"Show Gonerino Button": @"Gonerinoボタンを表示",
            @"Export Settings": @"設定を書き出す",
            @"Import Settings": @"設定を読み込む",
            @"Remove blocked content from YouTube feeds": @"YouTubeフィードからブロック済みコンテンツを削除",
            @"Block 'People also watched'": @"「他の人はこちらも視聴」をブロック",
            @"Block 'You might also like'": @"「こちらもおすすめ」をブロック",
            @"People also watched this video": @"他の人はこちらも視聴しています",
            @"You might also like this": @"こちらもおすすめ",
            @"Search channels": @"チャンネルを検索",
            @"Search videos": @"動画を検索",
            @"Search words": @"ワードを検索",
            @"No blocked videos": @"ブロック済み動画はありません",
            @"Unknown Channel": @"不明なチャンネル",
            @"What's New": @"新着情報",
            @"Enable VolumeBoostYT": @"音量ブーストを有効にする",
            @"Allow custom right-edge pan volume gesture": @"右端スワイプの音量ジェスチャーを許可",
            @"Toggle Loop": @"ループ切り替え",
            @"Play in PiP": @"PiPで再生",
            @"Decrease playback speed": @"再生速度を下げる",
            @"Increase playback speed": @"再生速度を上げる",
            @"Return YouTube Dislike": @"低評価数を表示",
            @"Add to Queue": @"キューに追加",
            @"Open Queue": @"キューを開く",
            @"Play Next": @"次に再生",
            @"Enable YTLocalQueue": @"ローカルキューを有効にする",
            @"Adds a local video queue with Add to Queue, Play Next and Queue controls.": @"「キューに追加」「次に再生」などのローカル動画キューを追加します。",
            @"Playback Client": @"再生クライアント",
            @"Playback Client Spoof": @"再生クライアント偽装",
            @"Spoof the YouTube playback client to fix playback issues.": @"再生の問題を直すためYouTube再生クライアントを偽装します。",
            @"Save to playlist": @"再生リストに保存",
            // Left settings menu tweak names
            @"YTLowContrastMode": @"低コントラスト",
            @"YouChooseQuality": @"画質選択",
            @"YTweaks": @"YTweaks調整",
            @"VolumeBoostYT": @"音量ブースト",
            @"DontEatMyContent": @"コンテンツ保持",
            @"YouPiP": @"PiP再生",
            @"YouQuality": @"画質固定",
            @"YouSpeed": @"速度調整",
            @"YouLoop": @"ループ再生",
            @"YouMute": @"ミュート",
            @"YouShare": @"共有拡張",
            @"YouGetCaption": @"字幕取得",
            @"YTUHD": @"高画質再生",
            @"YTABConfig": @"A/B設定",
            @"YTVideoOverlay": @"動画オーバーレイ",
            @"YTLocalQueue": @"ローカルキュー",
            @"YTPlaybackFix": @"再生修正",
            @"YouGroupSettings": @"設定グループ",
        };
    });
    NSString *hit = map[text];
    if (hit) return hit;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    hit = map[trimmed];
    if (hit) return hit;
    NSString *fixed = text;
    fixed = [fixed stringByReplacingOccurrencesOfString:@"MaxTube" withString:@"YouTubePro"];
    fixed = [fixed stringByReplacingOccurrencesOfString:@"by Mark02-2012" withString:@"by 夏村洋平"];
    fixed = [fixed stringByReplacingOccurrencesOfString:@"Mark02-2012" withString:@"夏村洋平"];
    for (NSString *key in map) {
        if (key.length >= 12 && [fixed containsString:key]) {
            fixed = [fixed stringByReplacingOccurrencesOfString:key
                                                     withString:map[key]];
        }
    }
    return YTPEFixBrandingLabel(fixed);
}

static void (*orig_labelSetText)(id, SEL, NSString *);
static void ytpe_labelSetText(id self, SEL _cmd, NSString *text) {
    if (orig_labelSetText) orig_labelSetText(self, _cmd, YTPEFixTweakLabel(text));
}
static void (*orig_labelSetAttributedText)(id, SEL, NSAttributedString *);
static void ytpe_labelSetAttributedText(id self, SEL _cmd, NSAttributedString *text) {
    @try {
        if ([text isKindOfClass:[NSAttributedString class]] && text.length) {
            NSString *fixed = YTPEFixTweakLabel(text.string);
            if (fixed && ![fixed isEqualToString:text.string]) {
                NSMutableAttributedString *m =
                    [[NSMutableAttributedString alloc] initWithString:fixed];
                [text enumerateAttributesInRange:NSMakeRange(0, text.length)
                                         options:0
                                      usingBlock:^(NSDictionary *attrs, NSRange r, BOOL *stop) {
                    NSRange nr = NSIntersectionRange(r, NSMakeRange(0, fixed.length));
                    if (nr.length) [m addAttributes:attrs range:nr];
                }];
                text = m;
            }
        }
    } @catch (__unused NSException *e) {}
    if (orig_labelSetAttributedText) orig_labelSetAttributedText(self, _cmd, text);
}


@interface YTPEBtnTapForwarder : NSObject
+ (instancetype)shared;
- (void)handleTap:(UITapGestureRecognizer *)tap;
@end
@implementation YTPEBtnTapForwarder
+ (instancetype)shared {
    static YTPEBtnTapForwarder *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [YTPEBtnTapForwarder new]; });
    return s;
}
- (void)handleTap:(UITapGestureRecognizer *)tap {
    @try {
        NSArray *info = objc_getAssociatedObject(tap, @selector(handleTap:));
        if (info.count != 2) return;
        id view = info[0];
        SEL action = NSSelectorFromString(info[1]);
        id target = objc_getAssociatedObject(view, action);
        if (target && [target respondsToSelector:action]) {
            ((void (*)(id, SEL, id))objc_msgSend)(target, action, view);
        }
    } @catch (__unused NSException *e) {}
}
@end

#pragma mark - 21.49.5 compatibility shims (YTVideoOverlay)
// YTVideoOverlay (built for 21.24.3) calls -enterFullscreenButton /
// -exitFullscreenButton on YTInlinePlayerBarContainerView; those were
// removed/renamed in 21.49.5 (now enterExitFullscreenButton), causing
// unrecognized-selector crash. Shim them back.
static id ytpe_enterFullscreenButton(id self, SEL _cmd) {
    SEL alt = NSSelectorFromString(@"enterExitFullscreenButton");
    if ([self respondsToSelector:alt]) {
        return ((id (*)(id, SEL))objc_msgSend)(self, alt);
    }
    return nil;
}
static id ytpe_exitFullscreenButton(id self, SEL _cmd) {
    SEL alt = NSSelectorFromString(@"enterExitFullscreenButton");
    if ([self respondsToSelector:alt]) {
        return ((id (*)(id, SEL))objc_msgSend)(self, alt);
    }
    return nil;
}
// 1.4.5: overlay then treats the returned button as a UIButton and calls
// -currentImage / -setImage:forState: on YTEnterExitFullscreenButtonView,
// which is a plain UIView in 21.49.5 (unrecognized-selector crash during
// playback). Shim the UIButton image/title/control surface it may touch:
// images are kept in an associated dictionary and mirrored onto the first
// UIImageView subview when one exists.
static const void *kYTPEBtnImages = &kYTPEBtnImages;
static const void *kYTPEBtnTitles = &kYTPEBtnTitles;
static NSMutableDictionary *ytpe_btnStore(id self, const void *key) {
    NSMutableDictionary *d = objc_getAssociatedObject(self, key);
    if (!d) {
        d = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(self, key, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return d;
}
static UIImageView *ytpe_btnImageView(id self) {
    if (![self isKindOfClass:[UIView class]]) return nil;
    for (UIView *v in [(UIView *)self subviews]) {
        if ([v isKindOfClass:[UIImageView class]]) return (UIImageView *)v;
    }
    for (UIView *v in [(UIView *)self subviews]) {
        UIImageView *iv = ytpe_btnImageView(v);
        if (iv) return iv;
    }
    return nil;
}
static id ytpe_currentImage(id self, SEL _cmd) {
    id img = ytpe_btnStore(self, kYTPEBtnImages)[@0];
    if (img) return img;
    return ytpe_btnImageView(self).image;
}
static id ytpe_imageForState(id self, SEL _cmd, NSUInteger state) {
    id img = ytpe_btnStore(self, kYTPEBtnImages)[@(state)];
    return img ?: ytpe_currentImage(self, _cmd);
}
static void ytpe_setImageForState(id self, SEL _cmd, id img, NSUInteger state) {
    NSMutableDictionary *d = ytpe_btnStore(self, kYTPEBtnImages);
    if (img) d[@(state)] = img; else [d removeObjectForKey:@(state)];
    if (state == 0 && [img isKindOfClass:[UIImage class]]) {
        ytpe_btnImageView(self).image = img;
    }
}
static id ytpe_currentTitle(id self, SEL _cmd) {
    return ytpe_btnStore(self, kYTPEBtnTitles)[@0];
}
static id ytpe_titleForState(id self, SEL _cmd, NSUInteger state) {
    return ytpe_btnStore(self, kYTPEBtnTitles)[@(state)] ?: ytpe_currentTitle(self, _cmd);
}
static void ytpe_setTitleForState(id self, SEL _cmd, id title, NSUInteger state) {
    NSMutableDictionary *d = ytpe_btnStore(self, kYTPEBtnTitles);
    if (title) d[@(state)] = title; else [d removeObjectForKey:@(state)];
}
static id ytpe_btnImageViewSel(id self, SEL _cmd) {
    return ytpe_btnImageView(self);
}
static void ytpe_addTarget(id self, SEL _cmd, id target, SEL action, NSUInteger events) {
    // Only installed when the view is not a UIControl. Approximate
    // touch-up-inside with a tap gesture forwarding to target/action.
    if (!target || !action || ![self isKindOfClass:[UIView class]]) return;
    if (!(events & (1 << 6))) return; // UIControlEventTouchUpInside
    UIView *v = self;
    v.userInteractionEnabled = YES;
    // Retain target via associated object keyed by action name.
    objc_setAssociatedObject(self, action, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
        initWithTarget:[YTPEBtnTapForwarder shared] action:@selector(handleTap:)];
    tap.cancelsTouchesInView = NO;
    objc_setAssociatedObject(tap, @selector(handleTap:),
        @[self, NSStringFromSelector(action)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [v addGestureRecognizer:tap];
}
static void YTPEInstallCompatShims(void) {
    Class cls = NSClassFromString(@"YTInlinePlayerBarContainerView");
    if (cls) {
        if (!class_getInstanceMethod(cls, @selector(enterFullscreenButton))) {
            class_addMethod(cls, @selector(enterFullscreenButton),
                (IMP)ytpe_enterFullscreenButton, "@@:");
        }
        if (!class_getInstanceMethod(cls, @selector(exitFullscreenButton))) {
            class_addMethod(cls, @selector(exitFullscreenButton),
                (IMP)ytpe_exitFullscreenButton, "@@:");
        }
    }
    Class btn = NSClassFromString(@"YTEnterExitFullscreenButtonView");
    if (!btn) return;
    struct { SEL sel; IMP imp; const char *types; } shims[] = {
        { @selector(currentImage), (IMP)ytpe_currentImage, "@@:" },
        { @selector(imageForState:), (IMP)ytpe_imageForState, "@@:Q" },
        { @selector(setImage:forState:), (IMP)ytpe_setImageForState, "v@:@Q" },
        { @selector(currentBackgroundImage), (IMP)ytpe_currentImage, "@@:" },
        { @selector(backgroundImageForState:), (IMP)ytpe_imageForState, "@@:Q" },
        { @selector(setBackgroundImage:forState:), (IMP)ytpe_setImageForState, "v@:@Q" },
        { @selector(currentTitle), (IMP)ytpe_currentTitle, "@@:" },
        { @selector(titleForState:), (IMP)ytpe_titleForState, "@@:Q" },
        { @selector(setTitle:forState:), (IMP)ytpe_setTitleForState, "v@:@Q" },
        { @selector(imageView), (IMP)ytpe_btnImageViewSel, "@@:" },
        { @selector(addTarget:action:forControlEvents:), (IMP)ytpe_addTarget, "v@:@:Q" },
    };
    for (size_t i = 0; i < sizeof(shims) / sizeof(shims[0]); i++) {
        if (!class_getInstanceMethod(btn, shims[i].sel)) {
            class_addMethod(btn, shims[i].sel, shims[i].imp, shims[i].types);
        }
    }
}

#pragma mark - Official hold-to-2x (disable YTLite speed gestures)
// Root cause (binary + YTLite source audit): YTLite hooks the official
// YTSpeedmasterController -speedmasterDidLongPressWithRecognizer: and
// gates it on its "speedIndex" setting (0 = swallow, 1 = official 2x
// passthrough, other = custom rate via now-renamed ivars, broken on
// 21.49.5). The shipped default speedIndex=3 therefore kills hold-to-2x.
// It also adds its own long-press recognizer (action speedmasterYtLite:,
// target = player overlay view) replacing the seek pan recognizer, and
// a Shorts long-press (DVNLongPressDelegate / reelSpeedmaster:).
// 1.4.5 only matched YTPSpeed* target classes, so the overlay-view
// recognizer survived. Fix: force speedIndex=1 (official passthrough),
// turn YTLite gesture-speed settings off, and disable recognizers by
// target ACTION name as well as class. Official recognizers (target
// YTSpeedmasterController / YTReelSpeedmasterControllerImpl, actions
// speedmasterDidLongPressWithRecognizer: / didLongPressForSpeedmaster:)
// are never touched. Speed menu (0.25-10x) is unaffected.
static void (*orig_addGestureRecognizer)(id, SEL, id);
static BOOL ytpe_isYTPSpeedObject(id obj) {
    if (!obj) return NO;
    NSString *name = NSStringFromClass([obj class]);
    return [name hasPrefix:@"YTPSpeed"] || [name isEqualToString:@"DVNLongPressDelegate"];
}
static BOOL ytpe_isOfficialSpeedObject(id obj) {
    if (!obj) return NO;
    NSString *name = NSStringFromClass([obj class]);
    return [name isEqualToString:@"YTSpeedmasterController"] ||
           [name isEqualToString:@"YTReelSpeedmasterControllerImpl"] ||
           [name hasPrefix:@"YTReelSpeedmaster"];
}
static BOOL ytpe_isYTLiteSpeedAction(NSString *action) {
    if (!action) return NO;
    // Official actions are speedmasterDidLongPressWithRecognizer: and
    // didLongPressForSpeedmaster: -- never match those.
    if ([action isEqualToString:@"speedmasterDidLongPressWithRecognizer:"] ||
        [action isEqualToString:@"didLongPressForSpeedmaster:"]) return NO;
    return [action isEqualToString:@"speedmasterYtLite:"] ||
           [action isEqualToString:@"reelSpeedmaster:"] ||
           [action isEqualToString:@"handleLongPress:"] ||
           [action isEqualToString:@"handlePanGesture:"] ||
           [action isEqualToString:@"handlePan:"];
}
static void ytpe_addGestureRecognizer(id self, SEL _cmd, id gr) {
    @try {
        if ([gr isKindOfClass:[UILongPressGestureRecognizer class]] ||
            [gr isKindOfClass:[UIPanGestureRecognizer class]]) {
            BOOL mine = ytpe_isYTPSpeedObject(gr) ||
                        ytpe_isYTPSpeedObject([(UIGestureRecognizer *)gr delegate]);
            BOOL official = ytpe_isOfficialSpeedObject(
                [(UIGestureRecognizer *)gr delegate]);
            if (!mine || !official) {
                NSArray *targets = nil;
                @try { targets = [gr valueForKey:@"_targets"]; } @catch (__unused NSException *e) {}
                for (id t in targets) {
                    id target = nil; id action = nil;
                    @try { target = [t valueForKey:@"_target"]; } @catch (__unused NSException *e) {}
                    @try { action = [t valueForKey:@"_action"]; } @catch (__unused NSException *e) {}
                    if (ytpe_isOfficialSpeedObject(target)) official = YES;
                    if (ytpe_isYTPSpeedObject(target)) mine = YES;
                    NSString *actionName = nil;
                    if ([action isKindOfClass:[NSString class]]) actionName = action;
                    else if ([action isKindOfClass:[NSValue class]]) {
                        SEL sel = (SEL)[action pointerValue];
                        if (sel) actionName = NSStringFromSelector(sel);
                    }
                    if (ytpe_isYTLiteSpeedAction(actionName)) mine = YES;
                }
            }
            if (mine && !official) [(UIGestureRecognizer *)gr setEnabled:NO];
        }
    } @catch (__unused NSException *e) {}
    if (orig_addGestureRecognizer) orig_addGestureRecognizer(self, _cmd, gr);
}
static void ytpe_speedGestureNoop(id self, SEL _cmd, id arg) {}
static void (*orig_defaultsSetInteger)(id, SEL, NSInteger, id);
static void ytpe_defaultsSetInteger(id self, SEL _cmd, NSInteger value, id key) {
    // 1.4.8: never let the guard itself crash or recurse at launch.
    static BOOL inGuard = NO;
    if (!inGuard) {
        inGuard = YES;
        @try {
            if ([key isKindOfClass:[NSString class]] &&
                [key isEqualToString:@"speedIndex"]) value = 1;
        } @catch (__unused NSException *e) {}
        inGuard = NO;
    }
    if (orig_defaultsSetInteger) orig_defaultsSetInteger(self, _cmd, value, key);
}
static void (*orig_defaultsSetObject)(id, SEL, id, id);
static void ytpe_defaultsSetObject(id self, SEL _cmd, id value, id key) {
    static BOOL inGuard = NO;
    if (!inGuard) {
        inGuard = YES;
        @try {
            if ([key isKindOfClass:[NSString class]] &&
                [key isEqualToString:@"speedIndex"]) value = @1;
            if ([key isKindOfClass:[NSString class]] &&
                [key isEqualToString:@"activeTabs"])
                value = @[@"FEwhat_to_watch", @"FEshorts", @"FEuploads",
                          @"FEsubscriptions", @"FElibrary"];
        } @catch (__unused NSException *e) {}
        inGuard = NO;
    }
    if (orig_defaultsSetObject) orig_defaultsSetObject(self, _cmd, value, key);
}
static void ytpe_setSeekAnywherePan(id self, SEL _cmd, id recognizer) {
    @try {
        if (recognizer && [self isKindOfClass:[UIView class]] &&
            [recognizer isKindOfClass:[UIGestureRecognizer class]] &&
            [(UIGestureRecognizer *)recognizer view] == nil) {
            [(UIView *)self addGestureRecognizer:recognizer];
        }
    } @catch (__unused NSException *e) {}
}
static void YTPEInstallSpeedGestureFix(void) {
    orig_addGestureRecognizer = (void *)YTPESwizzle([UIView class],
        @selector(addGestureRecognizer:), (IMP)ytpe_addGestureRecognizer, NO);
    for (NSString *name in @[@"YTPSpeedMaster", @"YTPSpeedControlView"]) {
        Class c = NSClassFromString(name);
        if (!c) continue;
        for (NSString *selName in @[@"speedmasterDidLongPressWithRecognizer:",
                                    @"handleLongPress:", @"handlePanGesture:",
                                    @"speedmasterYtLite:", @"reelSpeedmaster:"]) {
            SEL sel = NSSelectorFromString(selName);
            if (class_getInstanceMethod(c, sel)) {
                YTPESwizzle(c, sel, (IMP)ytpe_speedGestureNoop, NO);
            }
        }
    }
    // Force official hold-to-2x passthrough on EVERY launch (plist
    // import can re-write speedIndex=3 afterwards; the setter guard
    // below also blocks that at write time).
    @try {
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
        if (defaults) {
            [defaults setInteger:1 forKey:@"speedIndex"];
            for (NSString *key in @[@"adjustByFinger", @"adjustWithFinger",
                                    @"speedByLongTap", @"holdToSpeed",
                                    @"preserveSpeed"]) {
                [defaults setBool:NO forKey:key];
            }
            [defaults removeObjectForKey:@"playbackRate"];
            [defaults synchronize];
        }
    } @catch (__unused NSException *e) {}
    // Setter guard: any later write of speedIndex != 1 (plist import,
    // settings picker) is rewritten to 1.
    orig_defaultsSetInteger = (void *)YTPESwizzle([NSUserDefaults class],
        @selector(setInteger:forKey:), (IMP)ytpe_defaultsSetInteger, NO);
    orig_defaultsSetObject = (void *)YTPESwizzle([NSUserDefaults class],
        @selector(setObject:forKey:), (IMP)ytpe_defaultsSetObject, NO);
    // Neutralize YTLite's own long-press handlers directly (methods it
    // added via %new). Extras loads after YTLite, so these exist.
    for (NSString *name in @[@"YTMainAppVideoPlayerOverlayView",
                             @"YTReelWatchRootViewController",
                             @"DVNLongPressDelegate"]) {
        Class c = NSClassFromString(name);
        if (!c) continue;
        for (NSString *selName in @[@"speedmasterYtLite:", @"reelSpeedmaster:"]) {
            SEL sel = NSSelectorFromString(selName);
            if (class_getInstanceMethod(c, sel)) {
                YTPESwizzle(c, sel, (IMP)ytpe_speedGestureNoop, NO);
            }
        }
    }
    // Restore the official seek pan recognizer YTLite swallows in
    // setSeekAnywherePanGestureRecognizer: (it substitutes its own
    // long-press). Add the official recognizer ourselves and skip
    // YTLite's implementation entirely.
    Class overlay = NSClassFromString(@"YTMainAppVideoPlayerOverlayView");
    if (overlay && class_getInstanceMethod(overlay,
            @selector(setSeekAnywherePanGestureRecognizer:))) {
        YTPESwizzle(overlay, @selector(setSeekAnywherePanGestureRecognizer:),
                    (IMP)ytpe_setSeekAnywherePan, NO);
    }
}

#pragma mark - Keep first-launch UI (frosted pivot bar OFF)
// Device: stock 21.50.4 first launch shows the standard full-width
// bottom bar; from the second launch the server config enables the
// ModernIa frosted floating pill bar. User likes the initial UI and
// wants it fixed always. Force every frosted/modernIa pivot-bar
// BOOL getter OFF (optOutOfFrostedPivotBar -> YES), scanning all
// loaded classes for the classes that actually define them, with
// no-arg BOOL verification. Re-assert at 2s/6s in case config or
// another tweak re-hooks after our constructor.
static BOOL ytpe_frostedReturnYES(id self, SEL _cmd) { return YES; }
static BOOL ytpe_frostedReturnNO(id self, SEL _cmd) { return NO; }

static void YTPEInstallFrostedOff(void) {
    @try {
        static NSArray<NSString *> *noNames = nil;
        static NSArray<NSString *> *yesNames = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            noNames = @[
                @"mainAppCoreClientEnableModernIaFrostedPivotBar",
                @"mainAppCoreClientEnableModernIaFrostedBottomBar",
                @"mainAppCoreClientEnableModernIaTopAndBottomBarIconRefresh",
                @"mainAppCoreClientEnableModernIaBottomBarHeightChange",
                @"mainAppCoreClientEnableModernIaFrostedPivotBarClipped",
                @"mainAppCoreClientEnableModernIaFrostedPivotBarUpdatedBackdrop",
                @"mainAppCoreClientEnableModernIaFrostedPivotBarInvalidateOnMarginChange",
                @"mainAppCoreClientEnableModernIaOpacityPivotBar",
                @"mainAppCoreClientEnableModernIaBottomBarFabFix",
                @"mainAppCoreClientEnableModernIaBottomBarIncognitoModeFix",
                @"mainAppCoreClientEnableModernIaFeedStretchBottom",
                @"mainAppCoreClientEnableModernIaPostTransitionInsetFix",
                @"mainAppCoreClientIosEnableModernIaFrostedBottomBarFixForSearch",
                @"isFrostedPivotBarPermitted",
                @"enableModernIaFrostedBottomBar",
                @"enableModernIaBottomBarHeightChange",
                @"enableModernIaTopAndBottomBarIconRefresh",
                @"enableModernIaFrostedBottomBarFixForSearch",
            ];
            yesNames = @[@"optOutOfFrostedPivotBar"];
        });
        NSMutableDictionary<NSValue *, NSNumber *> *targets =
            [NSMutableDictionary dictionary];
        for (NSString *n in noNames)
            targets[[NSValue valueWithPointer:NSSelectorFromString(n)]] = @NO;
        for (NSString *n in yesNames)
            targets[[NSValue valueWithPointer:NSSelectorFromString(n)]] = @YES;

        unsigned int classCount = 0;
        Class *classes = objc_copyClassList(&classCount);
        if (!classes) return;
        for (unsigned int i = 0; i < classCount; i++) {
            Class c = classes[i];
            unsigned int methodCount = 0;
            Method *methods = class_copyMethodList(c, &methodCount);
            if (!methods) continue;
            for (unsigned int j = 0; j < methodCount; j++) {
                SEL sel = method_getName(methods[j]);
                NSNumber *want = targets[[NSValue valueWithPointer:sel]];
                if (!want) continue;
                const char *types = method_getTypeEncoding(methods[j]);
                if (!types || (types[0] != 'B' && types[0] != 'c') ||
                    method_getNumberOfArguments(methods[j]) != 2) continue;
                IMP imp = want.boolValue ? (IMP)ytpe_frostedReturnYES
                                         : (IMP)ytpe_frostedReturnNO;
                if (method_getImplementation(methods[j]) != imp) {
                    method_setImplementation(methods[j], imp);
                }
            }
            free(methods);
        }
        free(classes);
    } @catch (__unused NSException *e) {}
}


#pragma mark - 1.5.4 Settings plist export/import (footer buttons)

// YTLite settings page is a DVNTableViewController. Add a footer with
// export/import buttons below the last row (Discord RPC連携) instead
// of guessing its private model classes.
@interface YTPEPlistIO : NSObject <UIDocumentPickerDelegate>
+ (instancetype)shared;
- (void)exportSettings:(UIButton *)sender;
- (void)importSettings:(UIButton *)sender;
@end

static UIViewController *YTPEPresenter(UIView *view) {
    UIResponder *r = view;
    while (r && ![r isKindOfClass:[UIViewController class]])
        r = r.nextResponder;
    UIViewController *vc = (UIViewController *)r;
    if (!vc) {
        UIWindow *w = UIApplication.sharedApplication.keyWindow;
        vc = w.rootViewController;
    }
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

static void YTPEAlert(UIView *view, NSString *title, NSString *msg) {
    @try {
        UIAlertController *a = [UIAlertController
            alertControllerWithTitle:title message:msg
            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK"
            style:UIAlertActionStyleDefault handler:nil]];
        [YTPEPresenter(view) presentViewController:a animated:YES completion:nil];
    } @catch (__unused NSException *e) {}
}

@implementation YTPEPlistIO
+ (instancetype)shared {
    static YTPEPlistIO *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [YTPEPlistIO new]; });
    return s;
}
- (void)exportSettings:(UIButton *)sender {
    @try {
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
        NSDictionary *all = d.dictionaryRepresentation ?: @{};
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        for (NSString *k in all) {
            if ([k hasPrefix:@"__ytpe_"]) continue;
            id v = all[k];
            if ([v isKindOfClass:[NSString class]] ||
                [v isKindOfClass:[NSNumber class]] ||
                [v isKindOfClass:[NSArray class]] ||
                [v isKindOfClass:[NSDictionary class]] ||
                [v isKindOfClass:[NSDate class]] ||
                [v isKindOfClass:[NSData class]])
                out[k] = v;
        }
        NSData *data = [NSPropertyListSerialization
            dataWithPropertyList:out format:NSPropertyListXMLFormat_v1_0
            options:0 error:nil];
        if (!data) { YTPEAlert(sender, @"設定を書き出し", @"書き出しに失敗しました"); return; }
        NSString *path = [NSTemporaryDirectory()
            stringByAppendingPathComponent:@"com.dvntm.ytlite.plist"];
        [data writeToFile:path atomically:YES];
        UIActivityViewController *share = [[UIActivityViewController alloc]
            initWithActivityItems:@[[NSURL fileURLWithPath:path]]
            applicationActivities:nil];
        UIViewController *vc = YTPEPresenter(sender);
        share.popoverPresentationController.sourceView = sender;
        share.popoverPresentationController.sourceRect = sender.bounds;
        [vc presentViewController:share animated:YES completion:nil];
    } @catch (__unused NSException *e) {
        YTPEAlert(sender, @"設定を書き出し", @"書き出しに失敗しました");
    }
}
- (void)importSettings:(UIButton *)sender {
    @try {
        UIDocumentPickerViewController *picker = nil;
        Class ut = NSClassFromString(@"UTType");
        if (ut && [UIDocumentPickerViewController
                instancesRespondToSelector:@selector(initForOpeningContentTypes:)]) {
            id plistType = ((id (*)(id, SEL, NSString *))objc_msgSend)(
                ut, @selector(typeWithIdentifier:), @"public.property-list");
            id dataType = ((id (*)(id, SEL, NSString *))objc_msgSend)(
                ut, @selector(typeWithIdentifier:), @"public.data");
            picker = [[UIDocumentPickerViewController alloc]
                initForOpeningContentTypes:@[plistType, dataType]];
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            picker = [[UIDocumentPickerViewController alloc]
                initWithDocumentTypes:@[@"public.property-list", @"public.data"]
                inMode:UIDocumentPickerModeImport];
#pragma clang diagnostic pop
        }
        picker.delegate = self;
        picker.allowsMultipleSelection = NO;
        [YTPEPresenter(sender) presentViewController:picker
                                            animated:YES completion:nil];
    } @catch (__unused NSException *e) {
        YTPEAlert(sender, @"設定を読み込み", @"ファイル選択を開けませんでした");
    }
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    @try {
        NSURL *url = urls.firstObject;
        if (!url) return;
        BOOL scoped = [url startAccessingSecurityScopedResource];
        NSData *data = [NSData dataWithContentsOfURL:url];
        if (scoped) [url stopAccessingSecurityScopedResource];
        id parsed = data ? [NSPropertyListSerialization
            propertyListWithData:data options:0 format:nil error:nil] : nil;
        if (![parsed isKindOfClass:[NSDictionary class]]) {
            YTPEAlert(controller.view, @"設定を読み込み",
                      @"plistとして読み込めませんでした");
            return;
        }
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
        NSUInteger applied = 0;
        for (NSString *k in (NSDictionary *)parsed) {
            if (![k isKindOfClass:[NSString class]]) continue;
            if ([k hasPrefix:@"__ytpe_"]) continue;
            id v = ((NSDictionary *)parsed)[k];
            if ([v isKindOfClass:[NSString class]] ||
                [v isKindOfClass:[NSNumber class]] ||
                [v isKindOfClass:[NSArray class]] ||
                [v isKindOfClass:[NSDictionary class]] ||
                [v isKindOfClass:[NSDate class]] ||
                [v isKindOfClass:[NSData class]]) {
                [d setObject:v forKey:k];
                applied++;
            }
        }
        // Re-assert invariants the imported plist must not break.
        [d setInteger:1 forKey:@"speedIndex"];
        [d setObject:@[@"FEwhat_to_watch", @"FEshorts", @"FEuploads",
                       @"FEsubscriptions", @"FElibrary"]
              forKey:@"activeTabs"];
        [d synchronize];
        YTPEAlert(controller.view, @"設定を読み込み",
            [NSString stringWithFormat:
                @"%lu件の設定を読み込みました。アプリを再起動してください。",
                (unsigned long)applied]);
    } @catch (__unused NSException *e) {
        YTPEAlert(controller.view, @"設定を読み込み", @"読み込みに失敗しました");
    }
}
@end

static BOOL YTPEViewContainsText(UIView *view, NSString *needle, int depth) {
    if (!view || depth > 10) return NO;
    if ([view isKindOfClass:[UILabel class]] &&
        [((UILabel *)view).text containsString:needle]) return YES;
    for (UIView *sub in view.subviews)
        if (YTPEViewContainsText(sub, needle, depth + 1)) return YES;
    return NO;
}

static void YTPEInstallPlistFooter(UIViewController *vc) {
    @try {
        if (!vc || objc_getAssociatedObject(vc, @selector(exportSettings:))) return;
        UITableView *table = nil;
        if ([vc isKindOfClass:[UITableViewController class]])
            table = [(UITableViewController *)vc tableView];
        if (!table) {
            for (UIView *sub in vc.view.subviews)
                if ([sub isKindOfClass:[UITableView class]]) {
                    table = (UITableView *)sub; break;
                }
        }
        if (!table) return;
        // Only the YTLite/YouTubePro settings page (has Discord RPC row).
        if (!YTPEViewContainsText(table, @"Discord", 0) &&
            !YTPEViewContainsText(vc.view, @"Discord", 0)) return;
        objc_setAssociatedObject(vc, @selector(exportSettings:), @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        CGFloat width = table.bounds.size.width > 0
            ? table.bounds.size.width : UIScreen.mainScreen.bounds.size.width;
        UIView *footer = [[UIView alloc]
            initWithFrame:CGRectMake(0, 0, width, 132)];
        footer.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        NSArray *titles = @[@"設定を書き出し", @"設定を読み込み"];
        NSArray *sels = @[@"exportSettings:", @"importSettings:"];
        for (NSUInteger i = 0; i < 2; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.frame = CGRectMake(16, 12 + i * 56, width - 32, 48);
            b.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            [b setTitle:titles[i] forState:UIControlStateNormal];
            b.titleLabel.font = [UIFont systemFontOfSize:17];
            b.backgroundColor = [UIColor colorWithWhite:0.16 alpha:1.0];
            b.layer.cornerRadius = 10;
            [b addTarget:[YTPEPlistIO shared]
                  action:NSSelectorFromString(sels[i])
        forControlEvents:UIControlEventTouchUpInside];
            [footer addSubview:b];
        }
        table.tableFooterView = footer;
    } @catch (__unused NSException *e) {}
}

static void (*orig_dvnViewDidAppear)(id, SEL, BOOL);
static void ytpe_dvnViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_dvnViewDidAppear) orig_dvnViewDidAppear(self, _cmd, animated);
    YTPEInstallPlistFooter((UIViewController *)self);
}

#pragma mark - 1.5.4 Own hold-to-2x (independent of YTLite)

// Extras-only build had working official 2x; with YTLite it still
// fails, so implement it ourselves: intercept the official
// speedmaster long-press (extras loads last, so our IMP replaces
// YTLite's hook) and drive the current AVPlayer rate directly.
// Swipe down while holding locks 2x; next hold unlocks.
static __weak AVPlayer *ytpe_currentPlayer = nil;
static BOOL ytpe_2xLocked = NO;
static BOOL ytpe_2xActive = NO;
static float ytpe_rateBefore2x = 1.0f;
static CGPoint ytpe_2xStartPoint;

static void (*orig_avplayerPlay)(id, SEL);
static void ytpe_avplayerPlay(id self, SEL _cmd) {
    ytpe_currentPlayer = (AVPlayer *)self;
    if (orig_avplayerPlay) orig_avplayerPlay(self, _cmd);
}
static void (*orig_avplayerSetRate)(id, SEL, float);
static void ytpe_avplayerSetRate(id self, SEL _cmd, float rate) {
    if (rate > 0) ytpe_currentPlayer = (AVPlayer *)self;
    if (orig_avplayerSetRate) orig_avplayerSetRate(self, _cmd, rate);
}
static void YTPESetRate(float rate) {
    @try {
        AVPlayer *p = ytpe_currentPlayer;
        if (p && orig_avplayerSetRate)
            orig_avplayerSetRate(p, @selector(setRate:), rate);
    } @catch (__unused NSException *e) {}
}
static void YTPEHandleHold2x(UIGestureRecognizer *gr) {
    @try {
        if (![gr isKindOfClass:[UIGestureRecognizer class]]) return;
        switch (gr.state) {
            case UIGestureRecognizerStateBegan:
                ytpe_2xStartPoint = [gr locationInView:gr.view];
                if (ytpe_2xLocked) {
                    ytpe_2xLocked = NO;
                    ytpe_2xActive = NO;
                    YTPESetRate(ytpe_rateBefore2x > 0 ? ytpe_rateBefore2x : 1.0f);
                } else {
                    AVPlayer *p = ytpe_currentPlayer;
                    ytpe_rateBefore2x = p ? p.rate : 1.0f;
                    if (ytpe_rateBefore2x <= 0) ytpe_rateBefore2x = 1.0f;
                    ytpe_2xActive = YES;
                    YTPESetRate(2.0f);
                }
                break;
            case UIGestureRecognizerStateChanged:
                if (ytpe_2xActive && !ytpe_2xLocked) {
                    CGPoint now = [gr locationInView:gr.view];
                    if (now.y - ytpe_2xStartPoint.y > 60) ytpe_2xLocked = YES;
                }
                break;
            case UIGestureRecognizerStateEnded:
            case UIGestureRecognizerStateCancelled:
            case UIGestureRecognizerStateFailed:
                if (ytpe_2xActive && !ytpe_2xLocked) {
                    ytpe_2xActive = NO;
                    YTPESetRate(ytpe_rateBefore2x > 0 ? ytpe_rateBefore2x : 1.0f);
                }
                break;
            default: break;
        }
    } @catch (__unused NSException *e) {}
}
static void ytpe_speedmasterLongPress(id self, SEL _cmd, id gr) {
    YTPEHandleHold2x((UIGestureRecognizer *)gr);
}
static void YTPEInstallOwn2x(void) {
    if ((NSClassFromString(@"AVPlayer"))) {
        orig_avplayerPlay = (void *)YTPESwizzle([AVPlayer class],
            @selector(play), (IMP)ytpe_avplayerPlay, NO);
        orig_avplayerSetRate = (void *)YTPESwizzle([AVPlayer class],
            @selector(setRate:), (IMP)ytpe_avplayerSetRate, NO);
    }
    for (NSString *name in @[@"YTSpeedmasterController",
                             @"YTReelSpeedmasterControllerImpl"]) {
        Class c = NSClassFromString(name);
        if (!c) continue;
        for (NSString *selName in
                @[@"speedmasterDidLongPressWithRecognizer:",
                  @"didLongPressForSpeedmaster:"]) {
            SEL sel = NSSelectorFromString(selName);
            if (class_getInstanceMethod(c, sel)) {
                YTPESwizzle(c, sel, (IMP)ytpe_speedmasterLongPress, NO);
            }
        }
    }
    Class dvn = NSClassFromString(@"DVNTableViewController");
    if (dvn) {
        orig_dvnViewDidAppear = (void *)YTPESwizzle(dvn,
            @selector(viewDidAppear:), (IMP)ytpe_dvnViewDidAppear, NO);
    }
}

#pragma mark - Constructor

__attribute__((constructor))
static void YTPEInit(void) {
    @autoreleasepool {
        YTPEApplyDefaults();
        YTPEInstallCompatShims();
        YTPEInstallSpeedGestureFix();
        YTPEInstallFrostedOff();
        YTPEInstallOwn2x();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            YTPEInstallFrostedOff();
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            YTPEInstallFrostedOff();
        });

        Method m1 = class_getInstanceMethod([NSBundle class],
            @selector(localizedStringForKey:value:table:));
        if (m1) {
            orig_localizedString = (void *)method_getImplementation(m1);
            method_setImplementation(m1, (IMP)ytpe_localizedString);
        }
        Method m4 = class_getInstanceMethod([NSBundle class],
            @selector(objectForInfoDictionaryKey:));
        if (m4) {
            orig_objectForInfoDictionaryKey = (void *)method_getImplementation(m4);
            method_setImplementation(m4, (IMP)ytpe_objectForInfoDictionaryKey);
        }
        Method m5 = class_getInstanceMethod([NSBundle class], @selector(infoDictionary));
        if (m5) {
            orig_infoDictionary = (void *)method_getImplementation(m5);
            method_setImplementation(m5, (IMP)ytpe_infoDictionary);
        }

        Class cls;
        if ((cls = NSClassFromString(@"YTVarispeedSwitchController"))) {
            orig_varispeedSetDelegateA = (void *)YTPESwizzle(cls, @selector(setDelegate:),
                (IMP)ytpe_varispeedSetDelegateA, NO);
            orig_varispeedOptionsA = (void *)YTPESwizzle(cls, @selector(options),
                (IMP)ytpe_varispeedOptionsA, NO);
        }
        if ((cls = NSClassFromString(@"YTVarispeedSwitchControllerImpl"))) {
            orig_varispeedSetDelegateB = (void *)YTPESwizzle(cls, @selector(setDelegate:),
                (IMP)ytpe_varispeedSetDelegateB, NO);
            orig_varispeedOptionsB = (void *)YTPESwizzle(cls, @selector(options),
                (IMP)ytpe_varispeedOptionsB, NO);
        }
        if ((cls = NSClassFromString(@"YTSettingsViewController"))) {
            orig_setSectionItemsIcon = (void *)YTPESwizzle(cls,
                @selector(setSectionItems:forCategory:title:icon:titleDescription:headerHidden:),
                (IMP)ytpe_setSectionItemsIcon, NO);
            orig_setSectionItemsPlain = (void *)YTPESwizzle(cls,
                @selector(setSectionItems:forCategory:title:titleDescription:headerHidden:),
                (IMP)ytpe_setSectionItemsPlain, NO);
        }
        if ((cls = NSClassFromString(@"YTUIUtils"))) {
            orig_openURL = (void *)YTPESwizzle(cls, @selector(openURL:),
                (IMP)ytpe_openURL, YES);
        }
        if ((cls = NSClassFromString(@"YTActionSheetAction"))) {
            orig_actionWithTitle = (void *)YTPESwizzle(cls,
                @selector(actionWithTitle:iconImage:secondaryIconImage:accessibilityIdentifier:handler:),
                (IMP)ytpe_actionWithTitle, YES);
        }

        if ((cls = NSClassFromString(@"YTSettingsSectionItem"))) {
            orig_itemWithTitle = (void *)YTPESwizzle(cls,
                @selector(itemWithTitle:accessibilityIdentifier:detailTextBlock:selectBlock:),
                (IMP)ytpe_itemWithTitle, YES);
        }
        // Ads: hide only, no paging manipulation. No tab bar changes.
        if ((cls = NSClassFromString(@"YTShortsAdsContentPresenterView"))) {
            orig_layoutSubviews1 = (void *)YTPESwizzle(cls, @selector(layoutSubviews),
                (IMP)ytpe_layoutSubviews1, NO);
        }
        if ((cls = NSClassFromString(@"YTAppCompanionAdCell"))) {
            orig_layoutSubviews2 = (void *)YTPESwizzle(cls, @selector(layoutSubviews),
                (IMP)ytpe_layoutSubviews2, NO);
        }
        if ((cls = NSClassFromString(@"YTCompanionAdCell"))) {
            orig_layoutSubviews3 = (void *)YTPESwizzle(cls, @selector(layoutSubviews),
                (IMP)ytpe_layoutSubviews3, NO);
        }
        if ((cls = NSClassFromString(@"YTAdsWebViewCell"))) {
            orig_layoutSubviews4 = (void *)YTPESwizzle(cls, @selector(layoutSubviews),
                (IMP)ytpe_layoutSubviews4, NO);
        }
        if ((cls = NSClassFromString(@"MPNowPlayingInfoCenter"))) {
            orig_npSetInfo = (void *)YTPESwizzle(cls, @selector(setNowPlayingInfo:),
                (IMP)ytpe_npSetInfo, NO);
            YTPESwizzle(cls, @selector(nowPlayingInfo), (IMP)ytpe_npInfo, NO);
            orig_npSetState = (void *)YTPESwizzle(cls, @selector(setPlaybackState:),
                (IMP)ytpe_npSetState, NO);
            YTPESwizzle(cls, @selector(playbackState), (IMP)ytpe_npState, NO);
        }
        if ((cls = NSClassFromString(@"MPRemoteCommand"))) {
            orig_rcSetEnabled = (void *)YTPESwizzle(cls, @selector(setEnabled:),
                (IMP)ytpe_rcSetEnabled, NO);
            YTPESwizzle(cls, @selector(isEnabled), (IMP)ytpe_rcIsEnabled, NO);
        }
        if ((cls = NSClassFromString(@"AVPlayerItem"))) {
            orig_setExternalMetadata = (void *)YTPESwizzle(cls,
                @selector(setExternalMetadata:), (IMP)ytpe_setExternalMetadata, NO);
        }
        if ((cls = NSClassFromString(@"MPNowPlayingSession"))) {
            orig_sessionSetInfo = (void *)YTPESwizzle(cls, @selector(setNowPlayingInfo:),
                (IMP)ytpe_sessionSetInfo, NO);
            YTPESwizzle(cls, @selector(nowPlayingInfo), (IMP)ytpe_npInfo, NO);
            orig_sessionSetState = (void *)YTPESwizzle(cls, @selector(setPlaybackState:),
                (IMP)ytpe_sessionSetState, NO);
            YTPESwizzle(cls, @selector(playbackState), (IMP)ytpe_npState, NO);
            YTPESwizzle(cls, @selector(canBecomeActive),
                (IMP)ytpe_sessionCanBecomeActive, NO);
            YTPESwizzle(cls, @selector(becomeActiveWithCompletion:),
                (IMP)ytpe_sessionBecomeActive, NO);
        }
        if ((cls = NSClassFromString(@"YTNowPlayingInfoCenterPlaybackObserverImpl"))) {
            YTPESwizzle(cls,
                @selector(updateNowPlayingInfoCenterWithModel:ignoreElapsedPlaybackTimeForModelEquality:shouldUpdateRemoteControlCenter:),
                (IMP)ytpe_ytUpdateNowPlaying, NO);
        }

        if ((cls = NSClassFromString(@"YTPSettingsBuilder"))) {
            orig_rootTable = (void *)YTPESwizzle(cls, @selector(rootTable),
                (IMP)ytpe_rootTable, NO);
        }
        if ((cls = NSClassFromString(@"UILabel"))) {
            orig_labelSetText = (void *)YTPESwizzle(cls, @selector(setText:),
                (IMP)ytpe_labelSetText, NO);
            orig_labelSetAttributedText = (void *)YTPESwizzle(cls,
                @selector(setAttributedText:),
                (IMP)ytpe_labelSetAttributedText, NO);
        }

        YTPESuppressNowPlaying();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            YTPESuppressNowPlaying();
            [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES
                block:^(__unused NSTimer *timer) {
                    @try { YTPESuppressNowPlaying(); } @catch (__unused NSException *e) {}
                }];
        });

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:10.0 repeats:YES
                block:^(__unused NSTimer *timer) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    YTPEScanDownloads();
                });
            }];
        });
    }
}
