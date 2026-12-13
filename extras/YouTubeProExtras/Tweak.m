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
static NSString *YTPEModVersion(void) { return YTPEInfoValue(@"YTPEModVersion", @"1.4.3"); }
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
        NSString *marker = @"__ytpe_defaults_v6";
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

#pragma mark - Liquid Glass tab bar (visual only, no layout changes)

// Floating pill look like current official YouTube, implemented as a
// decorative background view inside the existing bar bounds. The bar
// itself is never moved/resized and its layout/taps/safe area are
// untouched (the 1.0.3 transform approach broke layout). On any
// unexpected structure this is a no-op.
static BOOL YTPEIsPivotItem(UIView *v) {
    NSString *cls = NSStringFromClass([v class]);
    return [cls containsString:@"PivotBarItem"] ||
           [cls containsString:@"PivotBarStackedAvatar"] ||
           [cls containsString:@"PivotBarIndicator"];
}

static UIView *gYTPEOwnBar = nil;
static __weak UIView *gYTPEOrigBar = nil;

static void YTPEForwardTap(UIView *item) {
    @try {
        if (!item) return;
        if ([item isKindOfClass:[UIControl class]]) {
            [(UIControl *)item sendActionsForControlEvents:UIControlEventTouchUpInside];
            return;
        }
        BOOL fired = NO;
        for (UIGestureRecognizer *gr in item.gestureRecognizers ?: @[]) {
            if (![gr isKindOfClass:[UITapGestureRecognizer class]]) continue;
            // Invoke recognizer targets/actions directly.
            @try {
                id targets = [gr valueForKey:@"_targets"];
                for (id t in targets) {
                    id target = [t valueForKey:@"_target"];
                    SEL action = NSSelectorFromString([t valueForKey:@"_action"] ?: @"");
                    if (target && action && [target respondsToSelector:action]) {
                        ((void (*)(id, SEL, id))objc_msgSend)(target, action, gr);
                        fired = YES;
                    }
                }
            } @catch (__unused NSException *e) {}
        }
        if (fired) return;
        // Delegate fallbacks used by pivot item views.
        for (NSString *selName in @[@"pivotBarItemViewDidTap:",
                                    @"didTapPivotBarItemView:",
                                    @"pivotBarItemViewWasTapped:"]) {
            SEL sel = NSSelectorFromString(selName);
            id delegate = nil;
            @try { delegate = [item valueForKey:@"delegate"]; } @catch (__unused NSException *e) {}
            if (delegate && [delegate respondsToSelector:sel]) {
                ((void (*)(id, SEL, id))objc_msgSend)(delegate, sel, item);
                return;
            }
        }
        // Last resort: accessibility activation.
        [item accessibilityActivate];
    } @catch (__unused NSException *e) {}
}

@interface YTPEOwnBarButton : UIButton
@property (nonatomic, weak) UIView *targetItem;
@end
@implementation YTPEOwnBarButton
- (void)ytpeTap { YTPEForwardTap(self.targetItem); }
@end

static void YTPEOwnBarTap(YTPEOwnBarButton *sender) {
    YTPEForwardTap(sender.targetItem);
}

static NSString *YTPEItemLabel(UIView *item, NSUInteger idx) {
    @try {
        if (item.accessibilityLabel.length) return item.accessibilityLabel;
        for (UIView *sub in item.subviews) {
            if ([sub isKindOfClass:[UILabel class]] &&
                [(UILabel *)sub text].length) return [(UILabel *)sub text];
        }
    } @catch (__unused NSException *e) {}
    NSArray *fallback = @[@"ホーム", @"ショート", @"作成", @"登録チャンネル", @"マイページ"];
    return idx < fallback.count ? fallback[idx] : @"";
}

static void YTPECollectPivotItems(UIView *view, NSMutableArray<UIView *> *out, int depth) {
    if (!view || depth > 8 || view == gYTPEOwnBar) return;
    NSString *cls = NSStringFromClass([view class]);
    BOOL isItem = [cls containsString:@"PivotBarItemView"] ||
                  [cls containsString:@"PivotBarStackedAvatar"];
    if (isItem && !view.hidden && view.bounds.size.width > 10) {
        [out addObject:view];
        return; // do not descend into an item
    }
    for (UIView *sub in view.subviews) YTPECollectPivotItems(sub, out, depth + 1);
}

static void YTPEGlassLog(NSString *msg) {
    @try {
        static NSString *last = nil;
        if ([last isEqualToString:msg]) return;
        last = [msg copy];
        NSString *dir = NSSearchPathForDirectoriesInDomains(
            NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *path = [dir stringByAppendingPathComponent:@"ytpe_glass.log"];
        NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], msg];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!fh) {
            [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        } else {
            [fh seekToEndOfFile];
            [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
            [fh closeFile];
        }
    } @catch (__unused NSException *e) {}
}

static BOOL gYTPEGlassReady = NO;
static BOOL gYTPEBuildingBar = NO;
static void YTPEBuildOwnBar(UIView *origBar) {
    if (!gYTPEGlassReady || gYTPEBuildingBar) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    gYTPEBuildingBar = YES;
    @try {
        UIWindow *window = origBar.window;
        if (!window) window = UIApplication.sharedApplication.keyWindow;
        if (!window) {
            for (UIWindow *w in UIApplication.sharedApplication.windows)
                if (!w.hidden && w.bounds.size.width > 100) { window = w; break; }
        }
        if (!window || window.bounds.size.width < 100) { gYTPEBuildingBar = NO; return; }

        NSMutableArray<UIView *> *items = [NSMutableArray array];
        if (origBar) YTPECollectPivotItems(origBar, items, 0);
        if (items.count < 3) { // fallback: items anywhere in the window
            [items removeAllObjects];
            YTPECollectPivotItems(window, items, 0);
        }
        // Dedupe + sort by on-screen x.
        NSMutableArray<UIView *> *uniq = [NSMutableArray array];
        for (UIView *it in items) if (![uniq containsObject:it]) [uniq addObject:it];
        items = uniq;
        [items sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            CGFloat ax = [a convertRect:a.bounds toView:window].origin.x;
            CGFloat bx = [b convertRect:b.bounds toView:window].origin.x;
            return ax < bx ? NSOrderedAscending : NSOrderedDescending;
        }];
        if (items.count > 5) items = [[items subarrayWithRange:NSMakeRange(0, 5)] mutableCopy];
        if (items.count < 3) {
            YTPEGlassLog([NSString stringWithFormat:@"no items (orig=%@)",
                          origBar ? NSStringFromClass([origBar class]) : @"nil"]);
            gYTPEBuildingBar = NO; return;
        }

        // Hide our bar when the original is off-screen/hidden (fullscreen etc).
        CGRect origFrame = origBar ? [origBar convertRect:origBar.bounds toView:window]
                                   : CGRectZero;
        BOOL origGone = origBar && (origBar.hidden ||
            CGRectGetMinY(origFrame) > window.bounds.size.height ||
            CGRectGetMaxY(origFrame) < window.bounds.size.height * 0.5);
        if (origGone) {
            gYTPEOwnBar.hidden = YES;
            gYTPEBuildingBar = NO; return;
        }

        BOOL dark = window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        CGFloat height = 58.0;
        CGFloat width = MIN(window.bounds.size.width - 24.0,
                            MAX(320.0, items.count * 96.0));
        CGFloat x = (window.bounds.size.width - width) / 2.0;
        CGFloat bottomPad = MAX(10.0, window.safeAreaInsets.bottom > 0 ? 8.0 : 12.0);
        CGFloat y = window.bounds.size.height - height - bottomPad -
                    (window.safeAreaInsets.bottom > 0 ? window.safeAreaInsets.bottom - 12.0 : 0);
        if (origBar && origFrame.size.height > 20 &&
            CGRectGetMaxY(origFrame) <= window.bounds.size.height + 1) {
            // Sit where the original bar sits, floated slightly.
            y = MIN(y, CGRectGetMaxY(origFrame) - height - 6.0);
        }
        CGRect frame = CGRectMake(x, y, width, height);

        if (!gYTPEOwnBar) {
            UIVisualEffect *effect = nil;
            Class glassCls = NSClassFromString(@"UIGlassEffect");
            if (glassCls && [glassCls respondsToSelector:@selector(effectWithStyle:)]) {
                effect = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
                    glassCls, @selector(effectWithStyle:), 0);
            }
            if (!effect) {
                effect = [UIBlurEffect effectWithStyle:
                    dark ? UIBlurEffectStyleSystemMaterialDark
                         : UIBlurEffectStyleSystemMaterialLight];
            }
            UIVisualEffectView *bar = [[UIVisualEffectView alloc] initWithEffect:effect];
            bar.layer.cornerCurve = kCACornerCurveContinuous;
            bar.layer.borderWidth = 1.0;
            bar.layer.shadowColor = [UIColor blackColor].CGColor;
            bar.layer.shadowOpacity = 0.35;
            bar.layer.shadowRadius = 18;
            bar.layer.shadowOffset = CGSizeMake(0, 8);
            bar.layer.zPosition = 9999;
            gYTPEOwnBar = bar;
        }
        UIVisualEffectView *bar = (UIVisualEffectView *)gYTPEOwnBar;
        if (bar.superview != window) [window addSubview:bar];
        bar.hidden = NO;
        bar.alpha = 1.0;
        if (!CGRectEqualToRect(bar.frame, frame)) bar.frame = frame;
        bar.layer.cornerRadius = height / 2.0;
        bar.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:bar.bounds
                                                          cornerRadius:height / 2.0].CGPath;
        bar.layer.borderColor = (dark ? [UIColor colorWithWhite:1 alpha:0.45]
                                      : [UIColor colorWithWhite:0 alpha:0.18]).CGColor;
        if (window.subviews.lastObject != bar) [window bringSubviewToFront:bar];

        // Rebuild buttons when count/width changes; refresh frames always.
        static char kCountKey;
        NSNumber *prev = objc_getAssociatedObject(bar, &kCountKey);
        if (!prev || prev.unsignedIntegerValue != items.count ||
            bar.contentView.subviews.count != items.count) {
            for (UIView *sub in [bar.contentView.subviews copy]) [sub removeFromSuperview];
            NSArray *symbols = @[@"house.fill", @"play.rectangle.fill", @"plus.circle.fill",
                                 @"play.square.stack.fill", @"person.crop.circle.fill"];
            for (NSUInteger i = 0; i < items.count; i++) {
                YTPEOwnBarButton *btn = [YTPEOwnBarButton buttonWithType:UIButtonTypeCustom];
                btn.targetItem = items[i];
                NSString *label = YTPEItemLabel(items[i], i);
                UIImage *icon = nil;
                if (i < symbols.count && [UIImage respondsToSelector:@selector(systemImageNamed:)]) {
                    icon = [UIImage systemImageNamed:symbols[i]];
                }
                if (icon) [btn setImage:icon forState:UIControlStateNormal];
                [btn setTitle:label forState:UIControlStateNormal];
                btn.titleLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
                btn.tintColor = dark ? UIColor.whiteColor : UIColor.blackColor;
                [btn setTitleColor:btn.tintColor forState:UIControlStateNormal];
                btn.contentEdgeInsets = UIEdgeInsetsMake(6, 0, 14, 0);
                btn.titleEdgeInsets = UIEdgeInsetsMake(30, -28, 0, 0);
                btn.imageEdgeInsets = UIEdgeInsetsMake(-12, 8, 0, -8);
                UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
                    initWithTarget:btn action:@selector(ytpeTap)];
                [btn addGestureRecognizer:tap];
                [bar.contentView addSubview:btn];
            }
            objc_setAssociatedObject(bar, &kCountKey, @(items.count),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CGFloat bw = width / items.count;
        NSUInteger i = 0;
        for (UIView *sub in bar.contentView.subviews) {
            if (![sub isKindOfClass:[YTPEOwnBarButton class]]) continue;
            YTPEOwnBarButton *btn = (YTPEOwnBarButton *)sub;
            btn.frame = CGRectMake(i * bw, 0, bw, height);
            if (i < items.count) btn.targetItem = items[i];
            i++;
        }
        // Hide original bar visuals but keep it in hierarchy for taps/layout.
        if (origBar) {
            gYTPEOrigBar = origBar;
            if (origBar.alpha > 0.02) origBar.alpha = 0.01;
            if (origBar.userInteractionEnabled) origBar.userInteractionEnabled = NO;
        }
        YTPEGlassLog([NSString stringWithFormat:@"shown orig=%@ items=%lu frame=%@",
                      origBar ? NSStringFromClass([origBar class]) : @"fallback",
                      (unsigned long)items.count, NSStringFromCGRect(frame)]);
    } @catch (__unused NSException *e) {}
    gYTPEBuildingBar = NO;
}

static void YTPEScanPivotBars(UIView *view, int depth) {
    // Find the widest pivot-bar-like container near the bottom; fall back
    // to building from items found anywhere in the window.
    @try {
        UIWindow *window = [view isKindOfClass:[UIWindow class]] ? (UIWindow *)view
                                                                 : view.window;
        if (!window || window.bounds.size.width < 100) return;
        __block UIView *best = nil;
        __block CGFloat bestScore = 0;
        void (^walk)(UIView *, int) = nil;
        void (^__weak weakWalk)(UIView *, int) = nil;
        walk = ^(UIView *v, int d) {
            if (!v || d > 16 || v == gYTPEOwnBar) return;
            NSString *cls = NSStringFromClass([v class]);
            if ([cls containsString:@"PivotBar"] &&
                ![cls containsString:@"Item"] &&
                ![cls containsString:@"Indicator"] &&
                ![cls containsString:@"Avatar"] &&
                ![cls containsString:@"Scrubber"] &&
                v.bounds.size.width > 200 && v.bounds.size.height > 20) {
                CGRect f = [v convertRect:v.bounds toView:window];
                if (CGRectGetMaxY(f) > window.bounds.size.height * 0.6) {
                    CGFloat score = v.bounds.size.width;
                    if (score > bestScore) { bestScore = score; best = v; }
                }
            }
            for (UIView *sub in v.subviews) weakWalk(sub, d + 1);
        };
        weakWalk = walk;
        walk(window, 0);
        YTPEBuildOwnBar(best);
    } @catch (__unused NSException *e) {}
}

static void YTPEScheduleGlassBuild(UIView *bar) {
    if (!gYTPEGlassReady) return;
    static BOOL pending = NO;
    if (pending) return;
    pending = YES;
    __weak UIView *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        pending = NO;
        @try { YTPEBuildOwnBar(weakBar); } @catch (__unused NSException *e) {}
    });
}
static void (*orig_pivotLayout)(id, SEL);
static void ytpe_pivotLayout(id self, SEL _cmd) {
    if (orig_pivotLayout) orig_pivotLayout(self, _cmd);
    YTPEScheduleGlassBuild((UIView *)self);
}

static void (*orig_pivotWindow)(id, SEL);
static void ytpe_pivotWindow(id self, SEL _cmd) {
    if (orig_pivotWindow) orig_pivotWindow(self, _cmd);
    YTPEScheduleGlassBuild((UIView *)self);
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
            @"MaxTube Extras": @"YouTubePro Extras",
            @"Default": @"標準",
            @"Light": @"ライト",
            @"Almost White": @"ほぼ白",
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
    NSString *fixed = text;
    fixed = [fixed stringByReplacingOccurrencesOfString:@"MaxTube" withString:@"YouTubePro"];
    fixed = [fixed stringByReplacingOccurrencesOfString:@"by Mark02-2012" withString:@"by 夏村洋平"];
    fixed = [fixed stringByReplacingOccurrencesOfString:@"Mark02-2012" withString:@"夏村洋平"];
    return YTPEFixBrandingLabel(fixed);
}

static void (*orig_labelSetText)(id, SEL, NSString *);
static void ytpe_labelSetText(id self, SEL _cmd, NSString *text) {
    if (orig_labelSetText) orig_labelSetText(self, _cmd, YTPEFixTweakLabel(text));
}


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
static void YTPEInstallCompatShims(void) {
    Class cls = NSClassFromString(@"YTInlinePlayerBarContainerView");
    if (!cls) return;
    if (!class_getInstanceMethod(cls, @selector(enterFullscreenButton))) {
        class_addMethod(cls, @selector(enterFullscreenButton),
            (IMP)ytpe_enterFullscreenButton, "@@:");
    }
    if (!class_getInstanceMethod(cls, @selector(exitFullscreenButton))) {
        class_addMethod(cls, @selector(exitFullscreenButton),
            (IMP)ytpe_exitFullscreenButton, "@@:");
    }
}

#pragma mark - Constructor

__attribute__((constructor))
static void YTPEInit(void) {
    @autoreleasepool {
        YTPEApplyDefaults();
        YTPEInstallCompatShims();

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
        // Swizzle only one pivot class: a single orig IMP pair shared by
        // two classes gets overwritten and can recurse/crash at launch.
        cls = NSClassFromString(@"YTPivotBarView") ?: NSClassFromString(@"FloatingPivotBarView");
        if (cls) {
            orig_pivotLayout = (void *)YTPESwizzle(cls, @selector(layoutSubviews),
                (IMP)ytpe_pivotLayout, NO);
            orig_pivotWindow = (void *)YTPESwizzle(cls, @selector(didMoveToWindow),
                (IMP)ytpe_pivotWindow, NO);
        }

        if ((cls = NSClassFromString(@"UILabel"))) {
            orig_labelSetText = (void *)YTPESwizzle(cls, @selector(setText:),
                (IMP)ytpe_labelSetText, NO);
        }

        YTPESuppressNowPlaying();
        // Glass bar: install only well after launch (1.4.2 crashed at
        // launch touching the hierarchy during startup), then re-apply
        // periodically at a slow interval.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            gYTPEGlassReady = YES;
            [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES
                block:^(__unused NSTimer *timer) {
                @try {
                    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
                    for (UIWindow *window in UIApplication.sharedApplication.windows) {
                        if (!window.hidden) YTPEScanPivotBars(window, 0);
                    }
                } @catch (__unused NSException *e) {}
            }];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            YTPESuppressNowPlaying();
            [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES
                block:^(__unused NSTimer *timer) { YTPESuppressNowPlaying(); }];
        });

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES
                block:^(__unused NSTimer *timer) {
                @try {
                    for (UIWindow *window in UIApplication.sharedApplication.windows) {
                        if (!window.hidden) YTPEScanForPromos(window, 0);
                    }
                } @catch (__unused NSException *e) {}
            }];
            [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES
                block:^(__unused NSTimer *timer) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                    YTPEScanDownloads();
                });
            }];
        });
    }
}
