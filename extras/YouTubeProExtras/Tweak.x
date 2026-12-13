#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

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
static NSString *YTPEModVersion(void) { return YTPEInfoValue(@"YTPEModVersion", @"1.0.6"); }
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
        return [NSString stringWithFormat:@"YouTubePro: %@ (YTPlus %@) \u2022 YouTube: %@",
                YTPEModVersion(), YTPEYTPlusVersion(), YTPEBaseVersion()];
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
        NSString *marker = @"__ytpe_defaults_v4";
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

#pragma mark - Shorts / feed ads (hide only, no paging manipulation)

// Hide-only: no auto-skip, no scroll/contentOffset changes (those were
// part of buggy 1.0.3). Class-existence guarded in the constructor.
%group YTPEAds
%hook YTShortsAdsContentPresenterView
- (void)layoutSubviews {
    %orig;
    ((UIView *)self).hidden = YES;
}
%end
%hook YTAppCompanionAdCell
- (void)layoutSubviews {
    %orig;
    ((UIView *)self).hidden = YES;
}
%end
%hook YTCompanionAdCell
- (void)layoutSubviews {
    %orig;
    ((UIView *)self).hidden = YES;
}
%end
%hook YTAdsWebViewCell
- (void)layoutSubviews {
    %orig;
    ((UIView *)self).hidden = YES;
}
%end
%end

#pragma mark - Dynamic Island / Now Playing suppression (strong, 1.0.6)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"

// Strong suppression: the guest runs inside AppNext2/3 and the host
// shows a Now Playing banner in its own name, fed by whatever the
// guest process declares. Block every path that hands playback info
// to the host/system: MPNowPlayingInfoCenter (info + playback state),
// MPNowPlayingSession, MPRemoteCommandCenter enablement, AVPlayerItem
// external metadata, and YouTube's own now-playing observer. Audio
// playback itself is untouched; remote-control commands are disabled
// (user prioritizes hiding over lock-screen controls).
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

%group YTPENowPlaying
%hook MPNowPlayingInfoCenter
- (void)setNowPlayingInfo:(id)info {
    // Only clearing is allowed; drop all real Now Playing updates.
    if (!info) %orig(nil);
}
- (id)nowPlayingInfo {
    return nil;
}
- (void)setPlaybackState:(NSInteger)state {
    // Force unknown state so the host never sees playing/paused.
    %orig(0);
}
- (NSInteger)playbackState {
    return 0;
}
%end

%hook MPRemoteCommand
- (void)setEnabled:(BOOL)enabled {
    %orig(NO);
}
- (BOOL)isEnabled {
    return NO;
}
%end

%hook AVPlayerItem
- (void)setExternalMetadata:(NSArray<AVMetadataItem *> *)metadata {
    if (!metadata) %orig(nil);
}
%end
%end

%group YTPENowPlayingSession
%hook MPNowPlayingSession
- (void)setNowPlayingInfo:(id)info {
    if (!info) %orig(nil);
}
- (id)nowPlayingInfo {
    return nil;
}
- (void)setPlaybackState:(NSInteger)state {
    %orig(0);
}
- (NSInteger)playbackState {
    return 0;
}
- (BOOL)canBecomeActive {
    return NO;
}
- (void)becomeActiveWithCompletion:(void (^)(BOOL, NSError *))completion {
    if (completion) completion(NO, nil);
}
%end
%end

%group YTPEYTNowPlaying
%hook YTNowPlayingInfoCenterPlaybackObserverImpl
- (void)updateNowPlayingInfoCenterWithModel:(id)model
    ignoreElapsedPlaybackTimeForModelEquality:(BOOL)ignore
    shouldUpdateRemoteControlCenter:(BOOL)update {
    // Never publish model / remote commands to the system or host.
    return;
}
%end
%end

#pragma clang diagnostic pop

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
        // No tab bar restyling (Liquid Glass removed per user request).
        if (NSClassFromString(@"YTShortsAdsContentPresenterView") ||
            NSClassFromString(@"YTAppCompanionAdCell")) {
            %init(YTPEAds);
        }
        if (NSClassFromString(@"MPNowPlayingInfoCenter")) {
            %init(YTPENowPlaying);
        }
        if (NSClassFromString(@"MPNowPlayingSession")) {
            %init(YTPENowPlayingSession);
        }
        {
            Class ytNP = NSClassFromString(
                @"YTNowPlayingInfoCenterPlaybackObserverImpl");
            SEL ytSel = @selector(updateNowPlayingInfoCenterWithModel:ignoreElapsedPlaybackTimeForModelEquality:shouldUpdateRemoteControlCenter:);
            if (ytNP && class_getInstanceMethod(ytNP, ytSel)) {
                %init(YTPEYTNowPlaying);
            }
        }
        // Clear anything declared before hooks installed, then keep
        // clearing: the host banner is fed continuously while playing.
        YTPESuppressNowPlaying();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                     (int64_t)(1 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            YTPESuppressNowPlaying();
            [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES
                block:^(__unused NSTimer *timer) {
                    YTPESuppressNowPlaying();
                }];
        });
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
