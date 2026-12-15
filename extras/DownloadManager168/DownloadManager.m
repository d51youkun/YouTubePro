#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>

// YouTubePro downloader (source implementation).
// Captures formats from the app's own playerResponse (same approach the
// closed 5.2.2 downloader used: streamingData/adaptiveFormats), with an
// Innertube fallback. Progressive formats save directly; adaptive mp4
// video+audio are muxed with AVFoundation. Result goes to Photos.

static NSString *gVideoID;
static NSString *gTitle;
static NSArray *gFormats; // dicts: url,label,height,mime,itag,audioOnly,hasAudio

static id safeKVC(id obj, NSString *key) {
    if (!obj) return nil;
    @try { return [obj valueForKey:key]; } @catch (NSException *e) { return nil; }
}

static NSDictionary *formatDict(id f) {
    NSString *url = safeKVC(f, @"url");
    if (![url isKindOfClass:[NSString class]] || url.length == 0) return nil;
    NSString *mime = safeKVC(f, @"mimeType") ?: @"";
    NSString *label = safeKVC(f, @"qualityLabel") ?: @"";
    NSNumber *height = safeKVC(f, @"height");
    NSNumber *itag = safeKVC(f, @"itag");
    BOOL audioOnly = [mime hasPrefix:@"audio/"];
    BOOL hasAudio = audioOnly || safeKVC(f, @"audioQuality") != nil ||
        [mime containsString:@"mp4a"];
    if (label.length == 0 && height) label = [NSString stringWithFormat:@"%@p", height];
    if (audioOnly) label = @"音声のみ";
    return @{@"url": url, @"label": label, @"height": height ?: @0,
             @"mime": mime, @"itag": itag ?: @0,
             @"audioOnly": @(audioOnly), @"hasAudio": @(hasAudio)};
}

static void captureFromPlayer(id playerVC) {
    @try {
        NSString *vid = safeKVC(playerVC, @"contentVideoID");
        if ([vid isKindOfClass:[NSString class]] && vid.length) gVideoID = vid;
        id resp = safeKVC(playerVC, @"playerResponse");
        id data = safeKVC(resp, @"playerData") ?: resp;
        id details = safeKVC(data, @"videoDetails");
        NSString *t = safeKVC(details, @"title");
        if ([t isKindOfClass:[NSString class]] && t.length) gTitle = t;
        id sd = safeKVC(data, @"streamingData");
        NSMutableArray *out = [NSMutableArray array];
        for (NSString *key in @[@"formatsArray", @"adaptiveFormatsArray", @"formats", @"adaptiveFormats"]) {
            id arr = safeKVC(sd, key);
            if ([arr isKindOfClass:[NSArray class]]) {
                for (id f in arr) {
                    NSDictionary *d = formatDict(f);
                    if (d) [out addObject:d];
                }
            }
        }
        if (out.count) gFormats = out;
    } @catch (NSException *e) {}
}

@interface YTPDL : NSObject <NSURLSessionDownloadDelegate>
@property (nonatomic, copy) void (^progress)(float);
@property (nonatomic, copy) void (^done)(NSURL *, NSError *);
@end
@implementation YTPDL
- (void)URLSession:(NSURLSession *)s downloadTask:(NSURLSessionDownloadTask *)t
        didWriteData:(int64_t)w totalBytesWritten:(int64_t)tw totalBytesExpectedToWrite:(int64_t)te {
    if (te > 0 && self.progress) self.progress((float)tw / te);
}
- (void)URLSession:(NSURLSession *)s downloadTask:(NSURLSessionDownloadTask *)t
        didFinishDownloadingToURL:(NSURL *)loc {
    NSURL *dst = [NSURL fileURLWithPath:[NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"ytpdl_%@.tmp", [[NSUUID UUID] UUIDString]]]];
    NSError *err = nil;
    [[NSFileManager defaultManager] moveItemAtURL:loc toURL:dst error:&err];
    if (self.done) self.done(err ? nil : dst, err);
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)e {
    if (e && self.done) { self.done(nil, e); self.done = nil; }
}
@end

static UIViewController *topVC(void) {
    UIViewController *vc = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)sc).windows)
                if (w.isKeyWindow) vc = w.rootViewController;
        }
    }
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

static void toast(NSString *msg) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *vc = topVC();
        if (!vc) return;
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"YouTubePro"
            message:msg preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:a animated:YES completion:nil];
    });
}

static NSString *dlDir(void) {
    NSString *d = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
        stringByAppendingPathComponent:@"YouTubeProDownloads"];
    [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    return d;
}
static void saveToPhotos(NSURL *file, NSString *name) {
    // keep a copy in the download manager folder
    @try {
        NSString *safe = [[name ?: @"video" componentsSeparatedByCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|"]] componentsJoinedByString:@"_"];
        if (safe.length > 80) safe = [safe substringToIndex:80];
        NSString *dst = [dlDir() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@.%@", safe, file.pathExtension.length ? file.pathExtension : @"mp4"]];
        [[NSFileManager defaultManager] removeItemAtURL:[NSURL fileURLWithPath:dst] error:nil];
        [[NSFileManager defaultManager] copyItemAtURL:file toURL:[NSURL fileURLWithPath:dst] error:nil];
    } @catch (NSException *e) {}
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus st) {
        if (st != PHAuthorizationStatusAuthorized && st != PHAuthorizationStatusLimited) {
            toast(@"写真への保存が許可されていません。設定で許可してください。");
            return;
        }
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            [PHAssetCreationRequest creationRequestForAssetFromVideoAtFileURL:file];
        } completionHandler:^(BOOL ok, NSError *err) {
            toast(ok ? [NSString stringWithFormat:@"写真に保存しました\n%@", name ?: @""]
                     : [NSString stringWithFormat:@"保存に失敗しました: %@", err.localizedDescription ?: @""]);
        }];
    }];
}

static void downloadURL(NSString *urlStr, void (^progress)(float), void (^done)(NSURL *, NSError *)) {
    YTPDL *dl = [YTPDL new];
    dl.progress = progress; dl.done = done;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:
        [NSURLSessionConfiguration defaultSessionConfiguration] delegate:dl delegateQueue:nil];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    [[session downloadTaskWithRequest:req] resume];
    // keep session/delegate alive until done via associated storage
    static NSMutableArray *keep;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ keep = [NSMutableArray array]; });
    [keep addObject:session]; [keep addObject:dl];
}

static void muxAndSave(NSURL *videoFile, NSURL *audioFile, NSString *name) {
    AVMutableComposition *comp = [AVMutableComposition composition];
    NSError *err = nil;
    AVURLAsset *va = [AVURLAsset URLAssetWithURL:videoFile options:nil];
    AVURLAsset *aa = [AVURLAsset URLAssetWithURL:audioFile options:nil];
    AVMutableCompositionTrack *vt = [comp addMutableTrackWithMediaType:AVMediaTypeVideo
        preferredTrackID:kCMPersistentTrackID_Invalid];
    AVMutableCompositionTrack *at = [comp addMutableTrackWithMediaType:AVMediaTypeAudio
        preferredTrackID:kCMPersistentTrackID_Invalid];
    AVAssetTrack *vsrc = [va tracksWithMediaType:AVMediaTypeVideo].firstObject;
    AVAssetTrack *asrc = [aa tracksWithMediaType:AVMediaTypeAudio].firstObject;
    if (!vsrc || !asrc) { toast(@"この形式は結合できませんでした。別の画質を選んでください。"); return; }
    [vt insertTimeRange:CMTimeRangeMake(kCMTimeZero, va.duration) ofTrack:vsrc atTime:kCMTimeZero error:&err];
    [at insertTimeRange:CMTimeRangeMake(kCMTimeZero, va.duration) ofTrack:asrc atTime:kCMTimeZero error:&err];
    vt.preferredTransform = vsrc.preferredTransform;
    NSURL *out = [NSURL fileURLWithPath:[NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"ytp_%@.mp4", [[NSUUID UUID] UUIDString]]]];
    AVAssetExportSession *ex = [[AVAssetExportSession alloc] initWithAsset:comp
        presetName:AVAssetExportPresetPassthrough];
    ex.outputURL = out; ex.outputFileType = AVFileTypeMPEG4;
    [ex exportAsynchronouslyWithCompletionHandler:^{
        if (ex.status == AVAssetExportSessionStatusCompleted) saveToPhotos(out, name);
        else toast([NSString stringWithFormat:@"結合に失敗しました: %@", ex.error.localizedDescription ?: @""]);
    }];
}

static void startDownload(NSDictionary *fmt, NSArray *all) {
    NSString *name = gTitle ?: @"YouTubePro";
    BOOL audioOnly = [fmt[@"audioOnly"] boolValue];
    BOOL hasAudio = [fmt[@"hasAudio"] boolValue];
    if (audioOnly || hasAudio) {
        toast(@"ダウンロード中…");
        downloadURL(fmt[@"url"], nil, ^(NSURL *file, NSError *err) {
            if (!file) { toast([NSString stringWithFormat:@"ダウンロード失敗: %@", err.localizedDescription ?: @""]); return; }
            if (audioOnly) {
                // audio: share sheet (Photos cannot store audio)
                dispatch_async(dispatch_get_main_queue(), ^{
                    NSURL *dst = [NSURL fileURLWithPath:[NSTemporaryDirectory()
                        stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"m4a"]]];
                    [[NSFileManager defaultManager] removeItemAtURL:dst error:nil];
                    [[NSFileManager defaultManager] moveItemAtURL:file toURL:dst error:nil];
                    UIActivityViewController *sh = [[UIActivityViewController alloc]
                        initWithActivityItems:@[dst] applicationActivities:nil];
                    sh.popoverPresentationController.sourceView = topVC().view;
                    [topVC() presentViewController:sh animated:YES completion:nil];
                });
            } else {
                NSURL *dst = [file URLByDeletingPathExtension];
                dst = [dst URLByAppendingPathExtension:@"mp4"];
                [[NSFileManager defaultManager] moveItemAtURL:file toURL:dst error:nil];
                saveToPhotos(dst, name);
            }
        });
        return;
    }
    // adaptive video: pair with best mp4 audio
    NSDictionary *bestAudio = nil;
    for (NSDictionary *f in all) {
        if ([f[@"audioOnly"] boolValue] && [f[@"mime"] containsString:@"mp4"]) bestAudio = f;
    }
    if (!bestAudio) { toast(@"音声形式が見つかりませんでした。"); return; }
    toast(@"ダウンロード中…");
    downloadURL(fmt[@"url"], nil, ^(NSURL *vfile, NSError *err) {
        if (!vfile) { toast(@"ダウンロード失敗"); return; }
        downloadURL(bestAudio[@"url"], nil, ^(NSURL *afile, NSError *err2) {
            if (!afile) { toast(@"音声のダウンロード失敗"); return; }
            muxAndSave(vfile, afile, name);
        });
    });
}

static void fetchInnertube(NSString *vid, void (^done)(NSArray *)) {
    NSDictionary *body = @{@"context": @{@"client": @{
        @"clientName": @"ANDROID_VR", @"clientVersion": @"1.60.19",
        @"deviceMake": @"Oculus", @"deviceModel": @"Quest 3",
        @"osName": @"Android", @"osVersion": @"12", @"hl": @"ja", @"gl": @"JP"}},
        @"videoId": vid, @"contentCheckOk": @YES, @"racyCheckOk": @YES};
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:@"https://www.youtube.com/youtubei/v1/player?prettyPrint=false"]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12)" forHTTPHeaderField:@"User-Agent"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        NSMutableArray *out = [NSMutableArray array];
        if (data) {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSString *t = json[@"videoDetails"][@"title"];
            if (t.length) gTitle = t;
            NSDictionary *sd = json[@"streamingData"];
            for (NSString *key in @[@"formats", @"adaptiveFormats"]) {
                for (NSDictionary *f in sd[key] ?: @[]) {
                    if (!f[@"url"]) continue;
                    NSMutableDictionary *d = [formatDict(f) mutableCopy];
                    if (d) [out addObject:d];
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(out); });
    }] resume];
}

static void showDownloadMenu(void) {
    void (^present)(NSArray *) = ^(NSArray *formats) {
        if (!formats.count) { toast(@"ダウンロード形式が見つかりませんでした。動画を再生してからもう一度試してください。"); return; }
        // sort: progressive/adaptive mp4 by height desc, audio last
        NSArray *sorted = [formats sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            if ([a[@"audioOnly"] boolValue] != [b[@"audioOnly"] boolValue])
                return [a[@"audioOnly"] boolValue] ? NSOrderedDescending : NSOrderedAscending;
            return [b[@"height"] compare:a[@"height"]];
        }];
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"ダウンロード"
            message:gTitle preferredStyle:UIAlertControllerStyleActionSheet];
        NSMutableSet *seen = [NSMutableSet set];
        for (NSDictionary *f in sorted) {
            NSString *mime = f[@"mime"];
            if (![f[@"audioOnly"] boolValue] && ![mime containsString:@"mp4"]) continue;
            NSString *key = [NSString stringWithFormat:@"%@-%@", f[@"label"], f[@"audioOnly"]];
            if ([seen containsObject:key]) continue;
            [seen addObject:key];
            NSString *title = [f[@"audioOnly"] boolValue] ? @"音声のみ (m4a)"
                : [NSString stringWithFormat:@"%@%@", f[@"label"],
                    [f[@"hasAudio"] boolValue] ? @"" : @" + 音声"];
            [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *a) { startDownload(f, sorted); }]];
            if (sheet.actions.count >= 10) break;
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = topVC().view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(topVC().view.bounds.size.width - 60, 60, 40, 40);
        [topVC() presentViewController:sheet animated:YES completion:nil];
    };
    if (gFormats.count) { present(gFormats); return; }
    if (gVideoID.length) { fetchInnertube(gVideoID, present); return; }
    toast(@"動画を再生してから試してください。");
}

static void showDownloadManager(void);
@interface YTPDLButtonTarget : NSObject
@end
@implementation YTPDLButtonTarget
- (void)tap { showDownloadMenu(); }
- (void)manager { showDownloadManager(); }
@end
static YTPDLButtonTarget *gTarget;
static YTPDLButtonTarget *dlTarget(void) { if (!gTarget) gTarget = [YTPDLButtonTarget new]; return gTarget; }

// ---- Download manager (replaces offline-save on normal/landscape videos) ----
@interface YTPDownloadManagerVC : UITableViewController
@end
@implementation YTPDownloadManagerVC
- (NSArray<NSString *> *)files {
    NSArray *f = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dlDir() error:nil] ?: @[];
    return [f sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"ダウンロードマネージャ";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"閉じる" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"この動画をダウンロード" style:UIBarButtonItemStylePlain target:self action:@selector(dl)];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)dl { showDownloadMenu(); }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return [self files].count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"c"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    NSString *name = [self files][ip.row];
    NSString *path = [dlDir() stringByAppendingPathComponent:name];
    NSNumber *size = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil][NSFileSize];
    c.textLabel.text = name;
    c.detailTextLabel.text = [NSString stringWithFormat:@"%.1f MB", size.doubleValue / 1048576.0];
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    NSURL *url = [NSURL fileURLWithPath:[dlDir() stringByAppendingPathComponent:[self files][ip.row]]];
    UIActivityViewController *sh = [[UIActivityViewController alloc]
        initWithActivityItems:@[url] applicationActivities:nil];
    sh.popoverPresentationController.sourceView = self.view;
    [self presentViewController:sh animated:YES completion:nil];
}
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style
    forRowAtIndexPath:(NSIndexPath *)ip {
    if (style == UITableViewCellEditingStyleDelete) {
        [[NSFileManager defaultManager] removeItemAtPath:
            [dlDir() stringByAppendingPathComponent:[self files][ip.row]] error:nil];
        [t reloadData];
    }
}
@end

static void showDownloadManager(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *vc = topVC(); if (!vc) return;
        UINavigationController *nav = [[UINavigationController alloc]
            initWithRootViewController:[YTPDownloadManagerVC new]];
        nav.modalPresentationStyle = UIModalPresentationPageSheet;
        [vc presentViewController:nav animated:YES completion:nil];
    });
}

// Find the offline-save button view and overlay it so taps open the manager.
static UIView *findOfflineView(UIView *v) {
    if ([v.accessibilityIdentifier isEqualToString:@"id.ui.add_to.offline.button"]) return v;
    for (UIView *sub in v.subviews) {
        UIView *r = findOfflineView(sub);
        if (r) return r;
    }
    return nil;
}
static void installOfflineOverlay(void) {
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            UIView *off = findOfflineView(w);
            if (!off || !off.superview || off.bounds.size.width < 10) continue;
            UIButton *b = [off.superview viewWithTag:987655];
            if (!b) {
                b = [UIButton buttonWithType:UIButtonTypeCustom];
                b.tag = 987655;
                [b addTarget:dlTarget() action:@selector(manager)
                    forControlEvents:UIControlEventTouchUpInside];
                [off.superview addSubview:b];
            }
            b.frame = off.frame;
            [off.superview bringSubviewToFront:b];
            return;
        }
    }
}
static NSTimer *gOverlayTimer;


// ---- Liquid glass bottom menu (own implementation, free) ----
// Floating translucent pill (UIVisualEffectView blur) replacing the
// original pivot bar visually; taps forward to the original
// YTPivotBarItemView items so navigation stays the app's own.
static UIWindow *keyWindow(void) {
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        if (sc.activationState != UISceneActivationStateForegroundActive &&
            sc.activationState != UISceneActivationStateForegroundInactive) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows)
            if (w.isKeyWindow) return w;
    }
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows)
            if (!w.hidden && w.windowLevel == UIWindowLevelNormal) return w;
    }
    return nil;
}
static void collectPivotItems(UIView *v, NSMutableArray *out) {
    if ([NSStringFromClass(v.class) isEqualToString:@"YTPivotBarItemView"])
        [out addObject:v];
    for (UIView *sub in v.subviews) collectPivotItems(sub, out);
}
static NSArray *pivotItems(UIWindow *w) {
    NSMutableArray *all = [NSMutableArray array];
    collectPivotItems(w, all);
    NSMutableArray *vis = [NSMutableArray array];
    for (UIView *item in all) {
        CGRect f = [item convertRect:item.bounds toView:w];
        if (f.size.width >= 24 && f.size.height >= 24 &&
            CGRectGetMidY(f) > w.bounds.size.height * 0.65 &&
            CGRectGetMinY(f) < w.bounds.size.height)
            [vis addObject:item];
    }
    [vis sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat ax = CGRectGetMidX([a convertRect:a.bounds toView:w]);
        CGFloat bx = CGRectGetMidX([b convertRect:b.bounds toView:w]);
        return ax < bx ? NSOrderedAscending : NSOrderedDescending;
    }];
    return vis;
}
static NSString *browseIdOf(id obj, int depth) {
    if (!obj || depth < 0) return nil;
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *s = obj;
        if ([s hasPrefix:@"FE"] && s.length < 40) return s;
        return nil;
    }
    for (NSString *key in @[@"browseId", @"browseIdentifier", @"identifier",
                            @"renderer", @"itemRenderer", @"navigationEndpoint",
                            @"endpoint", @"command", @"pivotIdentifier"]) {
        id v = safeKVC(obj, key);
        NSString *r = browseIdOf(v, depth - 1);
        if (r) return r;
    }
    return nil;
}
static UIView *itemForTab(NSArray *items, NSInteger tab) {
    // tab: 0 home, 1 shorts, 2 subscriptions, 3 profile/library
    static NSArray *ids = nil;
    if (!ids) ids = @[@"FEwhat_to_watch", @"FEshorts", @"FEsubscriptions", @"FElibrary"];
    for (UIView *item in items) {
        NSString *bid = browseIdOf(item, 2);
        if (bid && [bid isEqualToString:ids[tab]]) return item;
    }
    // order fallback: 5 items = home/shorts/create/subs/library
    if (items.count >= 5) return items[[@[@0, @1, @3, @4][tab] integerValue]];
    if (items.count == 4) return items[tab];
    if (tab < (NSInteger)items.count) return items[tab];
    return nil;
}
static BOOL activateItem(UIView *item) {
    if (!item) return NO;
    @try {
        if ([item isKindOfClass:[UIControl class]]) {
            [(UIControl *)item sendActionsForControlEvents:UIControlEventTouchUpInside];
            return YES;
        }
        id delegate = safeKVC(item, @"delegate");
        for (NSString *name in @[@"didTapItemView:", @"didTapItem:",
                                 @"pivotBarItemViewDidTap:", @"itemViewDidTap:"]) {
            SEL sel = NSSelectorFromString(name);
            if (delegate && [delegate respondsToSelector:sel]) {
                ((void (*)(id, SEL, id))objc_msgSend)(delegate, sel, item);
                return YES;
            }
        }
        for (UIGestureRecognizer *g in item.gestureRecognizers) {
            for (id t in [g valueForKey:@"_targets"] ?: @[]) {
                id target = safeKVC(t, @"target");
                NSString *action = safeKVC(t, @"action");
                SEL sel = action ? NSSelectorFromString(action) : NULL;
                if (target && sel && [target respondsToSelector:sel]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(target, sel, g);
                    return YES;
                }
            }
        }
        if ([item accessibilityActivate]) return YES;
    } @catch (NSException *e) {}
    return NO;
}

// Real Liquid Glass (iOS 26): UIGlassContainerEffect wrapping individual
// UIGlassEffect elements, shaped with UICornerConfiguration capsule.
// NOTE: a glass effect view ignores layer.cornerRadius and clipping it
// (clipsToBounds / border) destroys the refraction edge -- that is why
// 1.6.7 looked like flat blur. No clips, no border, no layer radius here.
static UIVisualEffect *makeGlassEffect(NSInteger style, BOOL interactive) {
    Class cls = NSClassFromString(@"UIGlassEffect");
    if (!cls) return nil;
    id glass = nil;
    @try {
        if ([cls instancesRespondToSelector:@selector(initWithStyle:)])
            glass = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
                [cls alloc], @selector(initWithStyle:), style); // 0 regular, 1 clear
        else
            glass = [[cls alloc] init];
        if ([glass respondsToSelector:@selector(setIsInteractive:)])
            ((void (*)(id, SEL, BOOL))objc_msgSend)(glass, @selector(setIsInteractive:), interactive);
    } @catch (NSException *e) { return nil; }
    return glass;
}
static void applyCapsuleCorners(UIView *v) {
    @try {
        Class cc = NSClassFromString(@"UICornerConfiguration");
        if (cc && [v respondsToSelector:@selector(setCornerConfiguration:)]) {
            id cfg = ((id (*)(id, SEL))objc_msgSend)(cc, @selector(capsuleConfiguration));
            if (cfg) ((void (*)(id, SEL, id))objc_msgSend)(
                v, @selector(setCornerConfiguration:), cfg);
            return;
        }
    } @catch (NSException *e) {}
    v.layer.cornerRadius = v.bounds.size.height / 2; // pre-26 fallback
    v.clipsToBounds = YES;
}

@interface YTPGlassBar : UIView
@property (nonatomic, strong) UIVisualEffectView *container; // glass container / blur
@property (nonatomic, strong) UIVisualEffectView *pill;      // main glass element
@property (nonatomic, strong) UIVisualEffectView *lens;      // selected-tab glass lens
@property (nonatomic, strong) NSMutableArray<UIButton *> *buttons;
@property (nonatomic) NSInteger selectedTab;
@property (nonatomic) BOOL realGlass;
- (void)moveLensAnimated;
- (void)refreshColors;
@end
@implementation YTPGlassBar
- (instancetype)init {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.selectedTab = 0;
    self.backgroundColor = UIColor.clearColor;
    UIVisualEffect *pillEffect = makeGlassEffect(1, YES); // clear, interactive
    self.realGlass = pillEffect != nil;
    if (self.realGlass) {
        // container so pill + lens render as one combined glass shape
        UIVisualEffect *containerEffect = nil;
        @try {
            Class ccls = NSClassFromString(@"UIGlassContainerEffect");
            if (ccls) {
                id c = [[ccls alloc] init];
                if ([c respondsToSelector:@selector(setSpacing:)])
                    ((void (*)(id, SEL, CGFloat))objc_msgSend)(c, @selector(setSpacing:), 6.0);
                containerEffect = c;
            }
        } @catch (NSException *e) {}
        self.container = [[UIVisualEffectView alloc] initWithEffect:containerEffect];
        self.container.backgroundColor = UIColor.clearColor;
        [self addSubview:self.container];
        UIView *host = containerEffect ? self.container.contentView : (UIView *)self;
        self.pill = [[UIVisualEffectView alloc] initWithEffect:nil];
        self.pill.backgroundColor = UIColor.clearColor;
        self.pill.userInteractionEnabled = NO;
        [host addSubview:self.pill];
        self.lens = [[UIVisualEffectView alloc] initWithEffect:nil];
        self.lens.backgroundColor = UIColor.clearColor;
        self.lens.userInteractionEnabled = NO;
        [host addSubview:self.lens];
        // materialize with animation, as Apple prescribes
        UIVisualEffect *lensEffect = makeGlassEffect(0, NO); // regular lens
        dispatch_async(dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.35 animations:^{
                self.pill.effect = pillEffect;
                self.lens.effect = lensEffect;
            }];
        });
    } else {
        self.container = [[UIVisualEffectView alloc] initWithEffect:
            [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        [self addSubview:self.container];
        self.pill = self.container;
        self.lens = [[UIVisualEffectView alloc] initWithEffect:
            [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        [self.container.contentView addSubview:self.lens];
    }
    NSArray *symbols = @[@"house.fill", @"play.rectangle.fill",
                         @"rectangle.stack.fill", @"person.crop.circle.fill"];
    NSArray *labels = @[@"ホーム", @"ショート", @"登録チャンネル", @"マイページ"];
    self.buttons = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.tag = 100 + i;
        UIImage *img = [UIImage systemImageNamed:symbols[i]];
        if (img) [b setImage:img forState:UIControlStateNormal];
        [b setTitle:labels[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:9 weight:UIFontWeightMedium];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.titleLabel.minimumScaleFactor = 0.7;
        [b addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:b]; // above glass, receives touches
        [self.buttons addObject:b];
    }
    [self refreshColors];
    return self;
}
- (void)refreshColors {
    for (NSInteger i = 0; i < (NSInteger)self.buttons.count; i++) {
        BOOL sel = (i == self.selectedTab);
        UIColor *c = sel ? UIColor.labelColor
                         : [UIColor.labelColor colorWithAlphaComponent:0.55];
        self.buttons[i].tintColor = c;
        [self.buttons[i] setTitleColor:c forState:UIControlStateNormal];
    }
}
- (CGRect)lensFrame {
    CGFloat bw = self.bounds.size.width / 4;
    return CGRectInset(CGRectMake(self.selectedTab * bw, 0, bw,
                                   self.bounds.size.height), 4, 5);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.container.frame = self.bounds;
    if (self.realGlass) {
        self.pill.frame = self.bounds;
        applyCapsuleCorners(self.pill);
        if (!CGRectEqualToRect(self.lens.frame, [self lensFrame]) &&
            !self.lens.layer.animationKeys.count)
            self.lens.frame = [self lensFrame];
        applyCapsuleCorners(self.lens);
    } else {
        applyCapsuleCorners(self.container);
        self.lens.frame = [self lensFrame];
        applyCapsuleCorners(self.lens);
    }
    CGFloat bw = self.bounds.size.width / 4;
    for (NSInteger i = 0; i < 4; i++) {
        UIButton *b = self.buttons[i];
        b.frame = CGRectMake(i * bw, 0, bw, self.bounds.size.height);
        CGFloat iw = b.imageView.image.size.width;
        CGFloat tw = [b.titleLabel.text sizeWithAttributes:
            @{NSFontAttributeName: b.titleLabel.font}].width;
        b.imageEdgeInsets = UIEdgeInsetsMake(-14, tw / 2, 0, -tw / 2);
        b.titleEdgeInsets = UIEdgeInsetsMake(22, -iw, 0, 0);
    }
}
- (void)moveLensAnimated {
    [UIView animateWithDuration:0.45 delay:0
        usingSpringWithDamping:0.82 initialSpringVelocity:0.4
        options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self.lens.frame = [self lensFrame];
            applyCapsuleCorners(self.lens);
        } completion:nil];
}
- (void)tap:(UIButton *)sender {
    NSInteger i = sender.tag - 100;
    self.selectedTab = i;
    [self refreshColors];
    [self moveLensAnimated];
    UIWindow *w = keyWindow();
    UIView *item = w ? itemForTab(pivotItems(w), i) : nil;
    if (activateItem(item)) return;
    NSArray *urls = @[@"youtube://", @"youtube://shorts",
                      @"youtube://feed/subscriptions", @"youtube://feed/library"];
    NSURL *url = [NSURL URLWithString:urls[i]];
    if (url) [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}
@end

static YTPGlassBar *gGlassBar;
static void maintainGlassBar(void) {
    @try {
        UIWindow *w = keyWindow();
        if (!w || !w.rootViewController) return;
        BOOL phoneLandscape = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
            w.bounds.size.width > w.bounds.size.height;
        BOOL modal = w.rootViewController.presentedViewController != nil;
        NSArray *items = pivotItems(w);
        if (phoneLandscape || modal || items.count < 4) {
            gGlassBar.hidden = YES;
            return;
        }
        // hide original pivot bar container (keep items for tap forwarding)
        UIView *container = nil;
        for (UIView *a = items.firstObject; a && a != w; a = a.superview) {
            CGRect f = [a convertRect:a.bounds toView:w];
            if (f.size.width >= w.bounds.size.width * 0.85 &&
                f.size.height >= 36 && f.size.height <= 140 &&
                CGRectGetMaxY(f) >= w.bounds.size.height - 160)
                container = a;
        }
        if (container) {
            CGRect cf = [container convertRect:container.bounds toView:w];
            if (CGRectGetMinY(cf) > w.bounds.size.height - 8) { // app slid it away (watch/fullscreen)
                gGlassBar.hidden = YES;
                return;
            }
            container.alpha = 0;
            container.userInteractionEnabled = NO;
        }
        if (!gGlassBar) gGlassBar = [YTPGlassBar new];
        if (gGlassBar.superview != w) [w addSubview:gGlassBar];
        CGFloat width = MIN(w.bounds.size.width - 24, 560);
        CGFloat height = 64;
        CGFloat bottom = MAX(w.safeAreaInsets.bottom, 8);
        gGlassBar.frame = CGRectMake((w.bounds.size.width - width) / 2,
            w.bounds.size.height - bottom - height - 4, width, height);
        gGlassBar.hidden = NO;
        [w bringSubviewToFront:gGlassBar];
        // sync selection from original items
        for (NSInteger tab = 0; tab < 4; tab++) {
            UIView *item = itemForTab(items, tab);
            id sel = safeKVC(item, @"selected") ?: safeKVC(item, @"isSelected");
            if ([sel respondsToSelector:@selector(boolValue)] && [sel boolValue]) {
                if (gGlassBar.selectedTab != tab) {
                    gGlassBar.selectedTab = tab;
                    [gGlassBar refreshColors];
                    [gGlassBar moveLensAnimated];
                }
                break;
            }
        }
    } @catch (NSException *e) {}
}
static NSTimer *gGlassTimer;
static void startGlassBar(void) {
    if (gGlassTimer) return;
    gGlassTimer = [NSTimer timerWithTimeInterval:0.6 repeats:YES
        block:^(NSTimer *t) { maintainGlassBar(); }];
    [NSRunLoop.mainRunLoop addTimer:gGlassTimer forMode:NSRunLoopCommonModes];
    maintainGlassBar();
}

// ---- substrate-free runtime swizzles (original YTLite 5.2.2 untouched) ----
static void (*orig_viewDidAppear)(id, SEL, BOOL);
static void (*orig_viewDidDisappear)(id, SEL, BOOL);
static void ytp_viewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_viewDidAppear) orig_viewDidAppear(self, _cmd, animated);
    captureFromPlayer(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{ captureFromPlayer(self); installOfflineOverlay(); });
    [gOverlayTimer invalidate];
    gOverlayTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES
        block:^(NSTimer *t) { installOfflineOverlay(); }];
}
static void ytp_viewDidDisappear(id self, SEL _cmd, BOOL animated) {
    if (orig_viewDidDisappear) orig_viewDidDisappear(self, _cmd, animated);
    [gOverlayTimer invalidate]; gOverlayTimer = nil;
}
// LINE-style version declaration: plist = 1.6.8, process = 21.24.3
static id (*orig_objectForInfoDictionaryKey)(NSBundle *, SEL, NSString *);
static id ytp_objectForInfoDictionaryKey(NSBundle *self, SEL _cmd, NSString *key) {
    if (self == NSBundle.mainBundle &&
        ([key isEqualToString:@"CFBundleShortVersionString"] ||
         [key isEqualToString:@"CFBundleVersion"]))
        return @"21.24.3";
    return orig_objectForInfoDictionaryKey(self, _cmd, key);
}
static NSDictionary *(*orig_infoDictionary)(NSBundle *, SEL);
static NSDictionary *ytp_infoDictionary(NSBundle *self, SEL _cmd) {
    NSDictionary *info = orig_infoDictionary(self, _cmd);
    if (self == NSBundle.mainBundle && info) {
        NSMutableDictionary *copy = [info mutableCopy];
        copy[@"CFBundleShortVersionString"] = @"21.24.3";
        copy[@"CFBundleVersion"] = @"21.24.3";
        return copy;
    }
    return info;
}
static void swizzle(Class cls, SEL sel, IMP imp, void **orig) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    *orig = (void *)method_getImplementation(m);
    method_setImplementation(m, imp);
}
static void installHooks(void) {
    static BOOL done = NO;
    if (done) return;
    Class player = NSClassFromString(@"YTPlayerViewController");
    if (!player) return;
    swizzle(player, @selector(viewDidAppear:), (IMP)ytp_viewDidAppear, (void **)&orig_viewDidAppear);
    swizzle(player, @selector(viewDidDisappear:), (IMP)ytp_viewDidDisappear, (void **)&orig_viewDidDisappear);
    swizzle(NSBundle.class, @selector(objectForInfoDictionaryKey:), (IMP)ytp_objectForInfoDictionaryKey, (void **)&orig_objectForInfoDictionaryKey);
    swizzle(NSBundle.class, @selector(infoDictionary), (IMP)ytp_infoDictionary, (void **)&orig_infoDictionary);
    done = YES;
}
// ---- document-open fix ----
// Info.plist sets LSSupportsOpeningDocumentsInPlace=YES (file sharing),
// but YTAppDelegate does not implement application:openURL:options:,
// so UIKit throws when a document is opened into the app. Add the
// method at runtime (constructor runs before UIApplicationMain).
static BOOL ytp_application_openURL_options(id self, SEL _cmd,
        UIApplication *app, NSURL *url, NSDictionary *options) {
    @try {
        if (!url.isFileURL) return NO;
        BOOL scoped = [url startAccessingSecurityScopedResource];
        @try {
            NSFileManager *fm = NSFileManager.defaultManager;
            if ([fm fileExistsAtPath:url.path]) {
                NSString *docs = NSSearchPathForDirectoriesInDomains(
                    NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
                NSString *dir = [docs stringByAppendingPathComponent:@"YouTubeProDownloads"];
                [fm createDirectoryAtPath:dir withIntermediateDirectories:YES
                               attributes:nil error:nil];
                NSString *dst = [dir stringByAppendingPathComponent:url.lastPathComponent];
                if (![dst isEqualToString:url.path]) {
                    [fm removeItemAtPath:dst error:nil];
                    [fm copyItemAtPath:url.path toPath:dst error:nil];
                }
            }
        } @finally {
            if (scoped) [url stopAccessingSecurityScopedResource];
        }
    } @catch (NSException *e) {}
    return YES;
}
static void installOpenURLFix(void) {
    Class delegate = NSClassFromString(@"YTAppDelegate");
    if (!delegate) return;
    SEL sel = @selector(application:openURL:options:);
    if (class_getInstanceMethod(delegate, sel)) return; // already implemented
    class_addMethod(delegate, sel, (IMP)ytp_application_openURL_options,
                    "B@:@@@");
}
__attribute__((constructor)) static void ytp_init(void) {
    installOpenURLFix();
    installHooks();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{ installOpenURLFix(); installHooks(); startGlassBar(); });
}
