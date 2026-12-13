#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

// YouTubePro own tweak (1.1.0): replaces YTLite. Plain ObjC runtime
// swizzling only; no CydiaSubstrate / ElleKit dependency.
extern void YTProDLPresentManager(UIViewController *from);
extern void YTProDLStartForVideoID(NSString *videoID, NSString *title, UIViewController *from);
extern void YTProSponsorInstall(void);
extern NSArray *YTProSponsorCategories(void);
extern void YTProMiscInstall(void);
extern NSArray *YTProMiscSettingsSpec(void);
extern void YTProShortsInstall(void);
extern NSArray *YTProShortsSettingsSpec(void);
// Settings live in the com.dvntm.ytlite suite so the user's plist
// defaults (36 keys) keep working.

static NSString *const kProSuite = @"com.dvntm.ytlite";
static NSUserDefaults *YTProDefaults(void) {
    return [[NSUserDefaults alloc] initWithSuiteName:kProSuite];
}
static BOOL YTProBool(NSString *key, BOOL fallback) {
    NSUserDefaults *d = YTProDefaults();
    return [d objectForKey:key] ? [d boolForKey:key] : fallback;
}
static void YTProSetBool(NSString *key, BOOL value) {
    NSUserDefaults *d = YTProDefaults();
    [d setBool:value forKey:key];
    [d synchronize];
}

#pragma mark - Current video capture (for download)

static NSString *gCurrentVideoID = nil;
static void YTProCaptureVideoIDFromRequest(NSURLRequest *request) {
    @try {
        NSString *url = request.URL.absoluteString;
        if (!url) return;
        if ([url containsString:@"youtubei"] || [url containsString:@"googlevideo"]) {
            NSData *body = request.HTTPBody;
            if (body.length > 0 && body.length < 200000) {
                NSString *s = [[NSString alloc] initWithData:body
                                                    encoding:NSUTF8StringEncoding];
                NSRange r = [s rangeOfString:@"\"videoId\":\""];
                if (r.location != NSNotFound && s.length > r.location + r.length + 11) {
                    NSString *vid = [s substringWithRange:
                        NSMakeRange(r.location + r.length, 11)];
                    if (vid.length == 11) { gCurrentVideoID = vid; [YTProDefaults() setObject:vid forKey:@"ytproCurrentVideoID"]; }
                }
            }
            NSURLComponents *c = [NSURLComponents componentsWithString:url];
            for (NSURLQueryItem *q in c.queryItems) {
                if (([q.name isEqualToString:@"v"] ||
                     [q.name isEqualToString:@"video_id"]) && q.value.length == 11) {
                    { gCurrentVideoID = q.value; [YTProDefaults() setObject:q.value forKey:@"ytproCurrentVideoID"]; }
                }
            }
        }
    } @catch (__unused NSException *e) {}
}

static id (*orig_dataTaskWithRequest)(id, SEL, NSURLRequest *);
static id ytpro_dataTaskWithRequest(id self, SEL _cmd, NSURLRequest *request) {
    YTProCaptureVideoIDFromRequest(request);
    return orig_dataTaskWithRequest(self, _cmd, request);
}
static id (*orig_dataTaskWithRequestCompletion)(id, SEL, NSURLRequest *, id);
static id ytpro_dataTaskWithRequestCompletion(id self, SEL _cmd, NSURLRequest *request, id completion) {
    YTProCaptureVideoIDFromRequest(request);
    return orig_dataTaskWithRequestCompletion(self, _cmd, request, completion);
}

#pragma mark - Download to Photos (InnerTube, muxed mp4)

static void YTProAlert(NSString *title, NSString *message) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = nil;
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if (!w.hidden) { window = w; break; }
        }
        UIViewController *top = window.rootViewController;
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top) return;
        UIAlertController *alert = [UIAlertController
            alertControllerWithTitle:title message:message
                      preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK"
                                                  style:UIAlertActionStyleDefault
                                                handler:nil]];
        [top presentViewController:alert animated:YES completion:nil];
    });
}

static void YTProDownloadCurrentVideo(void) {
    NSString *videoID = gCurrentVideoID;
    if (videoID.length != 11) {
        YTProAlert(@"YouTubePro", @"動画を再生してからもう一度試してください。");
        return;
    }
    YTProAlert(@"YouTubePro", @"ダウンロードを開始しました。完了したら写真アプリに保存されます。");
    NSURL *endpoint = [NSURL URLWithString:
        @"https://www.youtube.com/youtubei/v1/player?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:endpoint];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSDictionary *payload = @{
        @"context": @{@"client": @{
            @"clientName": @"IOS", @"clientVersion": @"21.24.3",
            @"deviceMake": @"Apple", @"deviceModel": @"iPad",
            @"hl": @"ja", @"gl": @"JP"}},
        @"videoId": videoID,
        @"playbackContext": @{@"contentPlaybackContext": @{@"html5Preference": @"HTML5_PREF_WANTS"}},
    };
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        @try {
            NSDictionary *json = data ?
                [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSArray *formats = json[@"streamingData"][@"formats"];
            NSDictionary *best = nil;
            for (NSDictionary *f in formats) {
                NSString *mime = f[@"mimeType"];
                if ([mime containsString:@"video/mp4"] && f[@"url"]) {
                    if (!best || [f[@"height"] intValue] > [best[@"height"] intValue])
                        best = f;
                }
            }
            if (!best) {
                YTProAlert(@"YouTubePro", @"ダウンロードできる形式が見つかりませんでした。");
                return;
            }
            NSURL *fileURL = [NSURL URLWithString:best[@"url"]];
            [[[NSURLSession sharedSession] downloadTaskWithURL:fileURL
                completionHandler:^(NSURL *location, NSURLResponse *r, NSError *e) {
                if (!location) {
                    YTProAlert(@"YouTubePro", @"ダウンロードに失敗しました。");
                    return;
                }
                NSString *tmp = [NSTemporaryDirectory()
                    stringByAppendingPathComponent:
                        [NSString stringWithFormat:@"ytpro-%@.mp4", videoID]];
                [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
                [[NSFileManager defaultManager] moveItemAtURL:location
                    toURL:[NSURL fileURLWithPath:tmp] error:nil];
                [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                    [PHAssetChangeRequest
                        creationRequestForAssetFromVideoAtFileURL:
                            [NSURL fileURLWithPath:tmp]];
                } completionHandler:^(BOOL success, NSError *err) {
                    [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
                    YTProAlert(@"YouTubePro", success
                        ? @"写真アプリに保存しました。"
                        : @"写真アプリへの保存に失敗しました（写真の許可を確認してください）。");
                }];
            }] resume];
        } @catch (__unused NSException *e) {
            YTProAlert(@"YouTubePro", @"ダウンロードに失敗しました。");
        }
    }] resume];
}

#pragma mark - Settings UI (Japanese)

@interface YTProSettingsViewController : UITableViewController
@end

@implementation YTProSettingsViewController {
    NSArray<NSDictionary *> *_sections;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"YouTubePro 設定";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                             target:self action:@selector(close)];
    _sections = @[
        @{@"title": @"広告", @"rows": @[
            @{@"title": @"広告を除去", @"key": @"noAds", @"def": @YES},
            @{@"title": @"ショート広告を除去", @"key": @"shortsNoAds", @"def": @YES},
            @{@"title": @"Premiumの宣伝を消す", @"key": @"noPromotionCards", @"def": @YES},
            @{@"title": @"ショートのおすすめカードを消す", @"key": @"hideShortsPromoCards", @"def": @YES},
        ]},
        @{@"title": @"再生", @"rows": @[
            @{@"title": @"バックグラウンド再生", @"key": @"ytproBackgroundPlay", @"def": @YES},
            @{@"title": @"ピクチャ・イン・ピクチャ", @"key": @"ytproPiP", @"def": @YES},
            @{@"title": @"再生速度コントロール（0.25〜10倍）", @"key": @"speedControls", @"def": @YES},
            @{@"title": @"自動再生ボタンを隠す", @"key": @"hideAutoplay", @"def": @YES},
            @{@"title": @"ミニプレイヤー", @"key": @"miniplayer", @"def": @YES},
        ]},
        @{@"title": @"ボタンの表示・非表示", @"rows": @[
            @{@"title": @"「Thanks」ボタンを隠す", @"key": @"playerNoThanks", @"def": @YES},
            @{@"title": @"リミックスボタンを隠す", @"key": @"playerNoRemix", @"def": @YES},
            @{@"title": @"報告ボタンを隠す", @"key": @"playerNoReport", @"def": @YES},
            @{@"title": @"Hypeボタンを隠す", @"key": @"playerNoHype", @"def": @YES},
            @{@"title": @"ミュートボタンを表示", @"key": @"ytlMuteButton", @"def": @YES},
            @{@"title": @"透かしを消す", @"key": @"noWatermarks", @"def": @YES},
        ]},
        @{@"title": @"表示", @"rows": @[
            @{@"title": @"ロゴを変更", @"key": @"__logo", @"def": @NO},
            @{@"title": @"ダイナミックアイランドを非表示", @"key": @"ytproHideDynamicIsland", @"def": @YES},
            @{@"title": @"ミックスプレイリストを隠す", @"key": @"hideMixPlaylists", @"def": @YES},
        ]},
        @{@"title": @"ダウンロード", @"rows": @[
            @{@"title": @"現在の動画をダウンロード（画質選択）", @"key": @"__download", @"def": @NO},
            @{@"title": @"ダウンロードマネージャ", @"key": @"__dlmanager", @"def": @NO},
        ]},
        @{@"title": @"SponsorBlock", @"rows": @[
            @{@"title": @"SponsorBlockを有効化", @"key": @"sponsorBlock", @"def": @YES},
        ]},
        @{@"title": @"情報", @"rows": @[
            @{@"title": @"YouTubePro 1.2.0（YouTube 21.24.3）", @"key": @"__info", @"def": @NO},
            @{@"title": @"開発者：夏村洋平", @"key": @"__info2", @"def": @NO},
        ]},
    ];
    NSMutableArray *all = [_sections mutableCopy];
    @try {
        for (NSDictionary *sec in YTProMiscSettingsSpec()) {
            NSMutableArray *rows = [NSMutableArray array];
            for (NSDictionary *it in sec[@"items"]) {
                if ([it[@"type"] isEqualToString:@"picker"]) {
                    [rows addObject:@{@"title": it[@"titleJA"] ?: it[@"key"],
                                      @"key": [@"__picker:" stringByAppendingString:it[@"key"]],
                                      @"options": it[@"options"] ?: @[], @"def": @NO}];
                } else {
                    [rows addObject:@{@"title": it[@"titleJA"] ?: it[@"key"],
                                      @"key": it[@"key"], @"def": it[@"def"] ?: @NO}];
                }
            }
            [all addObject:@{@"title": sec[@"title"] ?: @"その他", @"rows": rows}];
        }
        for (NSDictionary *sec in YTProShortsSettingsSpec()) {
            NSMutableArray *rows = [NSMutableArray array];
            for (NSDictionary *it in sec[@"items"]) {
                if ([it[@"type"] isEqualToString:@"picker"]) {
                    [rows addObject:@{@"title": it[@"titleJA"] ?: it[@"key"],
                                      @"key": [@"__picker:" stringByAppendingString:it[@"key"]],
                                      @"options": @[@"標準", @"Premium風", @"YouTubePro"],
                                      @"def": @NO}];
                } else if ([it[@"type"] isEqualToString:@"tabs"]) {
                    [rows addObject:@{@"title": it[@"titleJA"] ?: it[@"key"],
                                      @"key": @"__info", @"def": @NO}];
                } else {
                    [rows addObject:@{@"title": it[@"titleJA"] ?: it[@"key"],
                                      @"key": it[@"key"], @"def": it[@"def"] ?: @NO}];
                }
            }
            [all addObject:@{@"title": sec[@"title"] ?: @"ショート", @"rows": rows}];
        }
        NSMutableArray *sbRows = [NSMutableArray array];
        for (NSDictionary *c in YTProSponsorCategories()) {
            [sbRows addObject:@{@"title": c[@"titleJA"] ?: c[@"key"],
                                @"key": [@"__sbcat:" stringByAppendingString:c[@"key"]],
                                @"def": @YES}];
        }
        [all addObject:@{@"title": @"SponsorBlockカテゴリ", @"rows": sbRows}];
    } @catch (__unused NSException *e) {}
    _sections = all;
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return _sections.count; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    return _sections[s][@"title"];
}
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return [_sections[s][@"rows"] count];
}
- (UITableViewCell *)tableView:(UITableView *)tv
         cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"c"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
                               reuseIdentifier:@"c"];
    NSDictionary *row = _sections[ip.section][@"rows"][ip.row];
    NSString *key = row[@"key"];
    cell.textLabel.text = row[@"title"];
    cell.accessoryView = nil;
    cell.detailTextLabel.text = nil;
    if ([key hasPrefix:@"__picker:"]) {
        NSString *pk = [key substringFromIndex:9];
        NSInteger idx = [YTProDefaults() integerForKey:pk];
        NSArray *opts = row[@"options"];
        cell.detailTextLabel.text = (idx >= 0 && idx < (NSInteger)opts.count) ? opts[idx] : @"";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if ([key hasPrefix:@"__sbcat:"]) {
        NSString *cat = [key substringFromIndex:8];
        NSArray *cats = [YTProDefaults() arrayForKey:@"sponsorBlockCategories"];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = cats ? [cats containsObject:cat] : YES;
        sw.tag = ip.section * 1000 + ip.row;
        [sw addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.accessoryType = UITableViewCellAccessoryNone;
    } else if ([key isEqualToString:@"__logo"]) {
        NSInteger idx = [YTProDefaults() integerForKey:@"logoIndex"];
        cell.detailTextLabel.text = @[@"標準", @"Premium風", @"YouTubePro"][MIN(MAX(idx,0),2)];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if ([key hasPrefix:@"__"]) {
        cell.accessoryType = UITableViewCellAccessoryNone;
    } else {
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = YTProBool(key, [row[@"def"] boolValue]);
        sw.tag = ip.section * 1000 + ip.row;
        [sw addTarget:self action:@selector(toggle:)
            forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
    return cell;
}
- (void)toggle:(UISwitch *)sw {
    NSDictionary *row = _sections[sw.tag / 1000][@"rows"][sw.tag % 1000];
    NSString *key = row[@"key"];
    if ([key hasPrefix:@"__sbcat:"]) {
        NSString *cat = [key substringFromIndex:8];
        NSUserDefaults *d = YTProDefaults();
        NSMutableArray *cats = [[d arrayForKey:@"sponsorBlockCategories"] mutableCopy];
        if (!cats) {
            cats = [NSMutableArray array];
            for (NSDictionary *c in YTProSponsorCategories()) [cats addObject:c[@"key"]];
        }
        if (sw.on) { if (![cats containsObject:cat]) [cats addObject:cat]; }
        else [cats removeObject:cat];
        [d setObject:cats forKey:@"sponsorBlockCategories"];
        [d synchronize];
    } else {
        YTProSetBool(key, sw.on);
    }
}
- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *row = _sections[ip.section][@"rows"][ip.row];
    NSString *key = row[@"key"];
    if ([key hasPrefix:@"__picker:"]) {
        NSString *pk = [key substringFromIndex:9];
        NSInteger idx = [YTProDefaults() integerForKey:pk];
        NSArray *opts = row[@"options"];
        cell.detailTextLabel.text = (idx >= 0 && idx < (NSInteger)opts.count) ? opts[idx] : @"";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if ([key hasPrefix:@"__sbcat:"]) {
        NSString *cat = [key substringFromIndex:8];
        NSArray *cats = [YTProDefaults() arrayForKey:@"sponsorBlockCategories"];
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = cats ? [cats containsObject:cat] : YES;
        sw.tag = ip.section * 1000 + ip.row;
        [sw addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.accessoryType = UITableViewCellAccessoryNone;
    } else if ([key isEqualToString:@"__logo"]) {
        NSUserDefaults *d = YTProDefaults();
        NSInteger idx = ([d integerForKey:@"logoIndex"] + 1) % 3;
        [d setInteger:idx forKey:@"logoIndex"];
        [d synchronize];
        [tv reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
    } else if ([key hasPrefix:@"__picker:"]) {
        NSString *pk = [key substringFromIndex:9];
        NSArray *opts = row[@"options"];
        if (opts.count > 0) {
            NSUserDefaults *d = YTProDefaults();
            NSInteger idx = ([d integerForKey:pk] + 1) % (NSInteger)opts.count;
            [d setInteger:idx forKey:pk];
            [d synchronize];
            [tv reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
        }
    } else if ([key isEqualToString:@"__dlmanager"]) {
        YTProDLPresentManager(self);
    } else if ([key isEqualToString:@"__download"]) {
        NSString *vid = gCurrentVideoID ?: [YTProDefaults() stringForKey:@"ytproCurrentVideoID"];
        YTProDLStartForVideoID(vid, nil, self);
    }
}
@end

static void YTProPresentSettings(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = nil;
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if (!w.hidden) { window = w; break; }
        }
        UIViewController *top = window.rootViewController;
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top || [top isKindOfClass:[YTProSettingsViewController class]]) return;
        UINavigationController *nav = [[UINavigationController alloc]
            initWithRootViewController:[[YTProSettingsViewController alloc]
                initWithStyle:UITableViewStyleInsetGrouped]];
        [top presentViewController:nav animated:YES completion:nil];
    });
}

#pragma mark - Settings entry + logo + button hiding

static void (*orig_settingsViewDidAppear)(id, SEL, BOOL);
static void ytpro_settingsViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_settingsViewDidAppear) orig_settingsViewDidAppear(self, _cmd, animated);
    @try {
        UIViewController *vc = (UIViewController *)self;
        if (!vc.navigationItem.rightBarButtonItem) {
            vc.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
                initWithTitle:@"YouTubePro" style:UIBarButtonItemStylePlain
                       target:[YTProSettingsViewController class]
                       action:@selector(ytproOpenSettings)];
        }
    } @catch (__unused NSException *e) {}
}

static void YTProScanButtonsAndLogo(UIView *view, int depth) {
    if (!view || depth > 12) return;
    @try {
        NSInteger logoIndex = [YTProDefaults() integerForKey:@"logoIndex"];
        NSString *cls = NSStringFromClass([view class]);
        if (logoIndex == 2 && [view isKindOfClass:[UIImageView class]] &&
            ([cls containsString:@"Logo"] || [view.accessibilityLabel containsString:@"YouTube"])) {
            if (view.bounds.size.width > 40 && view.bounds.size.width < 200 &&
                view.bounds.size.height < 60) {
                view.hidden = YES;
                UILabel *label = [view.superview viewWithTag:0x595450];
                if (!label) {
                    label = [[UILabel alloc] initWithFrame:view.frame];
                    label.tag = 0x595450;
                    label.text = @"YouTubePro";
                    label.font = [UIFont boldSystemFontOfSize:17];
                    label.textColor = [UIColor labelColor];
                    [view.superview addSubview:label];
                }
                label.frame = view.frame;
                label.hidden = NO;
            }
        }
        NSString *label = nil;
        if ([view isKindOfClass:[UILabel class]]) label = ((UILabel *)view).text;
        else if ([view isKindOfClass:[UIButton class]])
            label = [((UIButton *)view) titleForState:UIControlStateNormal];
        if (label.length > 0 && view.bounds.size.height < 80) {
            BOOL hide = NO;
            if (YTProBool(@"playerNoThanks", YES) &&
                ([label isEqualToString:@"Thanks"] || [label isEqualToString:@"サンクス"])) hide = YES;
            if (YTProBool(@"playerNoRemix", YES) &&
                ([label isEqualToString:@"Remix"] || [label isEqualToString:@"リミックス"])) hide = YES;
            if (YTProBool(@"playerNoHype", YES) && [label isEqualToString:@"Hype"]) hide = YES;
            if (hide) view.hidden = YES;
        }
        for (UIView *sub in view.subviews) YTProScanButtonsAndLogo(sub, depth + 1);
    } @catch (__unused NSException *e) {}
}

#pragma mark - Background playback

static void YTProSetupBackgroundAudio(void) {
    if (!YTProBool(@"ytproBackgroundPlay", YES)) return;
    @try {
        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setCategory:AVAudioSessionCategoryPlayback error:nil];
        [session setActive:YES error:nil];
    } @catch (__unused NSException *e) {}
}

#pragma mark - Constructor

__attribute__((constructor))
static void YTProInit(void) {
    @autoreleasepool {
        // Settings entry in YouTube's own settings screen.
        Class settingsCls = NSClassFromString(@"YTSettingsViewController");
        if (settingsCls) {
            Method m = class_getInstanceMethod(settingsCls, @selector(viewDidAppear:));
            if (m) {
                orig_settingsViewDidAppear = (void *)method_getImplementation(m);
                class_addMethod(settingsCls, @selector(viewDidAppear:),
                                (IMP)ytpro_settingsViewDidAppear,
                                method_getTypeEncoding(m));
                Method added = class_getInstanceMethod(settingsCls, @selector(viewDidAppear:));
                if (added && method_getImplementation(added) != (IMP)ytpro_settingsViewDidAppear)
                    method_setImplementation(added, (IMP)ytpro_settingsViewDidAppear);
            }
        }
        // Capture current video ID for download.
        Class sessionCls = [NSURLSession class];
        Method m1 = class_getInstanceMethod(sessionCls, @selector(dataTaskWithRequest:));
        if (m1) {
            orig_dataTaskWithRequest = (void *)method_getImplementation(m1);
            method_setImplementation(m1, (IMP)ytpro_dataTaskWithRequest);
        }
        Method m2 = class_getInstanceMethod(sessionCls,
            @selector(dataTaskWithRequest:completionHandler:));
        if (m2) {
            orig_dataTaskWithRequestCompletion = (void *)method_getImplementation(m2);
            method_setImplementation(m2, (IMP)ytpro_dataTaskWithRequestCompletion);
        }
        YTProSetupBackgroundAudio();
        @try { YTProSponsorInstall(); } @catch (__unused NSException *e) {}
        @try { YTProMiscInstall(); } @catch (__unused NSException *e) {}
        @try { YTProShortsInstall(); } @catch (__unused NSException *e) {}
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil queue:nil
                    usingBlock:^(__unused NSNotification *n) {
                        YTProSetupBackgroundAudio();
                    }];
        // Button visibility / logo scan.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES
                block:^(__unused NSTimer *timer) {
                @try {
                    for (UIWindow *window in UIApplication.sharedApplication.windows) {
                        if (!window.hidden) YTProScanButtonsAndLogo(window, 0);
                    }
                } @catch (__unused NSException *e) {}
            }];
        });
    }
}

@implementation YTProSettingsViewController (Entry)
+ (void)ytproOpenSettings { YTProPresentSettings(); }
@end
