#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>

// YouTubePro downloader (source implementation).
// Captures formats from the app's own playerResponse (same approach the
// closed 6.0 downloader used: streamingData/adaptiveFormats), with an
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



// ---- substrate-free runtime swizzles (original YTLite 6.0 untouched) ----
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
// LINE-style version declaration: plist = 1.7.3, process = 21.47.6
static id (*orig_objectForInfoDictionaryKey)(NSBundle *, SEL, NSString *);
static id ytp_objectForInfoDictionaryKey(NSBundle *self, SEL _cmd, NSString *key) {
    if (self == NSBundle.mainBundle &&
        ([key isEqualToString:@"CFBundleShortVersionString"] ||
         [key isEqualToString:@"CFBundleVersion"]))
        return @"21.47.6";
    return orig_objectForInfoDictionaryKey(self, _cmd, key);
}
static NSDictionary *(*orig_infoDictionary)(NSBundle *, SEL);
static NSDictionary *ytp_infoDictionary(NSBundle *self, SEL _cmd) {
    NSDictionary *info = orig_infoDictionary(self, _cmd);
    if (self == NSBundle.mainBundle && info) {
        NSMutableDictionary *copy = [info mutableCopy];
        copy[@"CFBundleShortVersionString"] = @"21.47.6";
        copy[@"CFBundleVersion"] = @"21.47.6";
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
// ---- YTPlus settings modifications (official 6.0, in YTPSettingsBuilder/DVN) ----
// Developer/thanks/support sections are built by YTPSettingsBuilder
// (devSection/creditsSection/patreonSection:). Neutralize them there.
// 1.7.0 crashed: YTLite does [sections arrayByAddingObject:devSection]
// etc., so returning nil throws. Call the original builder, then clear
// the returned (fully initialized, non-nil) section in place.
static IMP gOrigDevSection, gOrigCreditsSection, gOrigPatreonSection;
static void ytp_clearSection(id section) {
    if (!section) return;
    for (NSString *key in @[@"title", @"header", @"headerTitle", @"footer",
                            @"footerTitle", @"name", @"subtitle"]) {
        @try { [section setValue:nil forKey:key]; } @catch (NSException *e) {}
    }
    for (NSString *key in @[@"items", @"cells", @"rows", @"entries",
                            @"children", @"models", @"cellModels", @"content"]) {
        @try {
            id v = [section valueForKey:key];
            if ([v isKindOfClass:[NSMutableArray class]]) [v removeAllObjects];
            [section setValue:@[] forKey:key];
        } @catch (NSException *e) {}
    }
}
static id ytp_makeEmptySection(void) {
    Class cls = NSClassFromString(@"DVNSection");
    if (!cls) return nil;
    id section = nil;
    @try { section = [[cls alloc] init]; } @catch (NSException *e) {}
    ytp_clearSection(section);
    return section;
}
static id ytp_devSection(id self, SEL _cmd) {
    id s = gOrigDevSection ? ((id (*)(id, SEL))gOrigDevSection)(self, _cmd) : nil;
    if (!s) s = ytp_makeEmptySection();
    ytp_clearSection(s);
    return s;
}
static id ytp_creditsSection(id self, SEL _cmd) {
    id s = gOrigCreditsSection ? ((id (*)(id, SEL))gOrigCreditsSection)(self, _cmd) : nil;
    if (!s) s = ytp_makeEmptySection();
    ytp_clearSection(s);
    return s;
}
static id ytp_patreonSection(id self, SEL _cmd, id arg) {
    id s = gOrigPatreonSection ? ((id (*)(id, SEL, id))gOrigPatreonSection)(self, _cmd, arg) : nil;
    if (!s) s = ytp_makeEmptySection();
    ytp_clearSection(s);
    return s;
}
static BOOL gSettingsHooked = NO;
static void installSettingsHooks(void) {
    if (gSettingsHooked) return;
    Class b = NSClassFromString(@"YTPSettingsBuilder");
    if (!b) return;
    if (!NSClassFromString(@"DVNSection")) return; // never return nil sections
    struct { NSString *name; IMP imp; IMP *orig; } hooks[] = {
        {@"devSection", (IMP)ytp_devSection, &gOrigDevSection},
        {@"creditsSection", (IMP)ytp_creditsSection, &gOrigCreditsSection},
    };
    for (int i = 0; i < 2; i++) {
        SEL sel = NSSelectorFromString(hooks[i].name);
        Method m = class_getInstanceMethod(b, sel) ?: class_getClassMethod(b, sel);
        if (m && method_getImplementation(m) != hooks[i].imp) {
            *hooks[i].orig = method_getImplementation(m);
            method_setImplementation(m, hooks[i].imp);
        }
    }
    SEL ps = NSSelectorFromString(@"patreonSection:");
    Method pm = class_getInstanceMethod(b, ps) ?: class_getClassMethod(b, ps);
    if (pm && method_getImplementation(pm) != (IMP)ytp_patreonSection) {
        gOrigPatreonSection = method_getImplementation(pm);
        method_setImplementation(pm, (IMP)ytp_patreonSection);
    }
    gSettingsHooked = YES;
}
// Branding / Japanese display-layer replacements
static NSString *ytp_rebrand(NSString *s) {
    if (![s isKindOfClass:[NSString class]] || !s.length) return s;
    static NSDictionary *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{@"YouTube Plus": @"YouTubePro", @"YTPlus": @"YouTubePro",
                @"YTLite": @"YouTubePro", @"MaxTube": @"YouTubePro",
                @"dvntm": @"夏村洋平", @"dayanch96": @"夏村洋平",
                @"Developer": @"開発者", @"Contributors": @"開発者",
                @"Support": @"サポート", @"Donate": @"サポート"};
    });
    NSString *exact = map[s];
    if (exact) return exact;
    NSString *out = s;
    for (NSString *k in @[@"YouTube Plus", @"YTPlus", @"MaxTube", @"dvntm", @"dayanch96"])
        out = [out stringByReplacingOccurrencesOfString:k withString:map[k]];
    return out;
}
static void (*orig_setText)(UILabel *, SEL, NSString *);
static void ytp_setText(UILabel *self, SEL _cmd, NSString *text) {
    orig_setText(self, _cmd, ytp_rebrand(text));
}
// plist export/import at bottom of DVN settings table
@interface YTPPlistHelper : NSObject <UIDocumentPickerDelegate>
@end
@implementation YTPPlistHelper
+ (instancetype)shared { static YTPPlistHelper *h; static dispatch_once_t o;
    dispatch_once(&o, ^{ h = [YTPPlistHelper new]; }); return h; }
- (void)exportPlist {
    @try {
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.dvntm.ytlite"];
        NSDictionary *dict = [d persistentDomainForName:@"com.dvntm.ytlite"] ?: @{};
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:dict
            format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"com.dvntm.ytlite.plist"];
        [data writeToFile:path atomically:YES];
        UIActivityViewController *sh = [[UIActivityViewController alloc]
            initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
        sh.popoverPresentationController.sourceView = topVC().view;
        [topVC() presentViewController:sh animated:YES completion:nil];
    } @catch (NSException *e) { toast(@"書き出しに失敗しました"); }
}
- (void)importPlist {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[] asCopy:YES];
    p.delegate = self;
    [topVC() presentViewController:p animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    @try {
        NSData *data = [NSData dataWithContentsOfURL:urls.firstObject];
        NSDictionary *dict = [NSPropertyListSerialization propertyListWithData:data
            options:0 format:nil error:nil];
        if (![dict isKindOfClass:[NSDictionary class]]) { toast(@"plistを読み込めませんでした"); return; }
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.dvntm.ytlite"];
        for (NSString *k in dict) [d setObject:dict[k] forKey:k];
        [d synchronize];
        toast(@"設定を読み込みました。再起動で反映されます。");
    } @catch (NSException *e) { toast(@"読み込みに失敗しました"); }
}
@end
static void (*orig_vcViewDidAppear)(id, SEL, BOOL);
static void ytp_vcViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_vcViewDidAppear) orig_vcViewDidAppear(self, _cmd, animated);
    installSettingsHooks();
    if (![NSStringFromClass([self class]) isEqualToString:@"DVNTableViewController"]) return;
    @try {
        UITableView *tv = safeKVC(self, @"tableView");
        if (![tv isKindOfClass:[UITableView class]]) return;
        if (tv.tableFooterView && tv.tableFooterView.tag == 987660) return;
        UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tv.bounds.size.width, 120)];
        footer.tag = 987660;
        UIButton *exp = [UIButton buttonWithType:UIButtonTypeSystem];
        [exp setTitle:@"設定を書き出し" forState:UIControlStateNormal];
        exp.frame = CGRectMake(16, 10, footer.bounds.size.width - 32, 44);
        [exp addTarget:[YTPPlistHelper shared] action:@selector(exportPlist)
            forControlEvents:UIControlEventTouchUpInside];
        UIButton *imp = [UIButton buttonWithType:UIButtonTypeSystem];
        [imp setTitle:@"設定を読み込み" forState:UIControlStateNormal];
        imp.frame = CGRectMake(16, 60, footer.bounds.size.width - 32, 44);
        [imp addTarget:[YTPPlistHelper shared] action:@selector(importPlist)
            forControlEvents:UIControlEventTouchUpInside];
        [footer addSubview:exp]; [footer addSubview:imp];
        tv.tableFooterView = footer;
    } @catch (NSException *e) {}
}
static void installSettingsUIHooks(void) {
    static BOOL done = NO; if (done) return; done = YES;
    swizzle(UILabel.class, @selector(setText:), (IMP)ytp_setText, (void **)&orig_setText);
    swizzle(UIViewController.class, @selector(viewDidAppear:),
        (IMP)ytp_vcViewDidAppear, (void **)&orig_vcViewDidAppear);
    installSettingsHooks();
}
// ---- subscription gate removal (official 6.0.1 Account required) ----
static void ytp_verifyAccess(id self, SEL _cmd, void (^completion)(BOOL)) {
    if (completion) completion(YES);
}
static BOOL ytp_yes(id self, SEL _cmd) { return YES; }
static void installGateHooks(void) {
    static BOOL done = NO; if (done) return;
    int count = objc_getClassList(NULL, 0);
    if (count <= 0) return;
    Class *classes = (__unsafe_unretained Class *)malloc(sizeof(Class) * count);
    objc_getClassList(classes, count);
    SEL verify = NSSelectorFromString(@"verifyAccessWithCompletion:");
    for (int i = 0; i < count; i++) {
        Class cls = classes[i];
        NSString *name = NSStringFromClass(cls);
        if (![name hasPrefix:@"DVN"] && ![name hasPrefix:@"YTP"]) continue;
        Method m = class_getInstanceMethod(cls, verify);
        if (m && method_getImplementation(m) != (IMP)ytp_verifyAccess)
            method_setImplementation(m, (IMP)ytp_verifyAccess);
        Method cm = class_getClassMethod(cls, verify);
        if (cm && method_getImplementation(cm) != (IMP)ytp_verifyAccess)
            method_setImplementation(cm, (IMP)ytp_verifyAccess);
    }
    free(classes);
    Class ctx = NSClassFromString(@"DVNPatreonContext");
    if (ctx) {
        unsigned int mc = 0;
        Method *methods = class_copyMethodList(ctx, &mc);
        for (unsigned int i = 0; i < mc; i++) {
            const char *types = method_getTypeEncoding(methods[i]);
            if (types && types[0] == 'B')
                method_setImplementation(methods[i], (IMP)ytp_yes);
        }
        free(methods);
        Class meta = object_getClass(ctx);
        methods = class_copyMethodList(meta, &mc);
        for (unsigned int i = 0; i < mc; i++) {
            const char *types = method_getTypeEncoding(methods[i]);
            if (types && types[0] == 'B')
                method_setImplementation(methods[i], (IMP)ytp_yes);
        }
        free(methods);
    }
    done = YES;
}

// ---- latest UI: frosted floating pill / native Liquid Glass tab bar ----
// 1.7.0 showed the old full-width bar. Force every gate that decides it:
// YTLite's isNativeTabBarEnabled (native iOS 26 tab bar = floating glass
// pill), YouTube's isFrostedPivotBarPermitted + ModernIa/frosted config
// getters, and the matching YTPlus defaults keys.
static BOOL ytp_yesUI(id self, SEL _cmd) { return YES; }
static BOOL ytp_noUI(id self, SEL _cmd) { return NO; }
static BOOL (*orig_boolForKey)(NSUserDefaults *, SEL, NSString *);
static BOOL ytp_boolForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    NSString *k = key.lowercaseString;
    if ([k containsString:@"optout"] && [k containsString:@"frosted"]) return NO;
    if ([k containsString:@"speedbylongtap"] || [k containsString:@"longtapspeed"] ||
        [k containsString:@"shortsspeed"]) return YES;
    if ([k containsString:@"liquidglass"] || [k containsString:@"nativetabbar"] ||
        [k containsString:@"frostedpivot"] || [k containsString:@"modernia"] || [k containsString:@"cairo"])
        return YES;
    return orig_boolForKey(self, _cmd, key);
}
static void seedLatestUIDefaults(void) {
    @try {
        NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.dvntm.ytlite"];
        for (NSString *k in @[@"nativeTabBar", @"liquidGlass", @"translucentBar",
                              @"enableLiquidGlass", @"useNativeTabBar",
                              @"isNativeTabBarEnabled", @"frostedPivotBar"])
            [d setBool:YES forKey:k];
        // User-specified 4 tabs, no Downloads / create tab.
        [d setObject:@[@"FEwhat_to_watch", @"FEshorts", @"FEsubscriptions",
                       @"FElibrary"] forKey:@"activeTabs"];
        [d setObject:@[@"FEuploads", @"FEytp_downloads"] forKey:@"inactiveTabs"];
        // Shorts / player long-press 2x: speedIndex 1 = official passthrough.
        [d setInteger:1 forKey:@"speedIndex"];
        [d setInteger:1 forKey:@"holdToSpeedIndex"];
        [d setBool:YES forKey:@"speedByLongTap"];
        [d setBool:YES forKey:@"SpeedByLongTap"];
        [d synchronize];
    } @catch (NSException *e) {}
}
static void installLatestUIHooks(void) {
    static BOOL done = NO; if (done) return; done = YES;
    seedLatestUIDefaults();
    swizzle(NSUserDefaults.class, @selector(boolForKey:),
        (IMP)ytp_boolForKey, (void **)&orig_boolForKey);
    int count = objc_getClassList(NULL, 0);
    if (count <= 0) return;
    Class *classes = (__unsafe_unretained Class *)malloc(sizeof(Class) * count);
    objc_getClassList(classes, count);
    for (int i = 0; i < count; i++) {
        for (int meta = 0; meta < 2; meta++) {
            Class cls = meta ? object_getClass(classes[i]) : classes[i];
            unsigned int mc = 0;
            Method *methods = class_copyMethodList(cls, &mc);
            for (unsigned int j = 0; j < mc; j++) {
                SEL sel = method_getName(methods[j]);
                NSString *name = NSStringFromSelector(sel);
                const char *types = method_getTypeEncoding(methods[j]);
                if (!types || types[0] != 'B') continue;
                BOOL isGate = [name isEqualToString:@"isFrostedPivotBarPermitted"] ||
                              [name isEqualToString:@"isNativeTabBarEnabled"] ||
                              [name containsString:@"FrostedPivotBar"] ||
                              [name containsString:@"ModernIa"] || [name containsString:@"Cairo"];
                if (!isGate) continue;
                NSString *ln = name.lowercaseString;
                BOOL optOut = [ln containsString:@"optout"] || [ln containsString:@"disable"] || [ln containsString:@"legacy"];
                method_setImplementation(methods[j], optOut ? (IMP)ytp_noUI : (IMP)ytp_yesUI);
            }
            free(methods);
        }
    }
    free(classes);
}


// ---- 1.7.3: bottom bar label clipping + Shorts 2x long-press ----
// Native tab bar is placed inside the pivot-bar container, whose height
// is too short for icon+label, so labels (ホーム etc.) are cut off at the
// bottom. Expand bar height upward, keep it inside the window/safe area,
// and stop ancestors clipping it.
//
// 1.7.4: show/hide must match real YouTube. Official hides the bar in
// Shorts/video/modal by sliding it down (transform/frame), fading it, or
// hiding an ancestor container. 1.7.3 only checked bar.hidden/alpha, so
// its "lift if past safe area" resurrected a slid-down hidden bar over
// Shorts. Now: bail out on ANY hidden/faded/transformed ancestor, on a
// bar that is mostly off-screen, and on overshoot beyond a small
// clipping margin -- only a legitimately visible bar gets the fix, and
// we never touch hidden/alpha/transform ourselves.
static BOOL gFixingBar = NO;
static void ytp_unclip(UIView *v, int depth) {
    if (!v || depth < 0) return;
    v.clipsToBounds = NO;
    v.layer.masksToBounds = NO;
    for (UIView *sub in v.subviews) ytp_unclip(sub, depth - 1);
}
// YES only if bar and every ancestor are visibly presented in place:
// not hidden, not faded, no slide/scale transform applied by the app.
static BOOL ytp_barLegitimatelyVisible(UIView *bar) {
    for (UIView *v = bar; v; v = v.superview) {
        if (v.hidden || v.alpha < 0.1) return NO;
        CGAffineTransform t = v.transform;
        // Identity (within epsilon) only. A hide animation translates
        // ty downward (or scales); any of that means "app hid it".
        if (fabs(t.ty) > 2.0 || fabs(t.tx) > 2.0 ||
            fabs(t.a - 1.0) > 0.01 || fabs(t.d - 1.0) > 0.01 ||
            fabs(t.b) > 0.01 || fabs(t.c) > 0.01) return NO;
        if ([v isKindOfClass:[UIWindow class]]) break;
    }
    return YES;
}
static void ytp_fixOneBar(UIView *bar) {
    if (!bar || !bar.window) return;
    if (!ytp_barLegitimatelyVisible(bar)) return;
    UIWindow *win = bar.window;
    CGRect wf = [bar convertRect:bar.bounds toView:win];
    CGFloat H = win.bounds.size.height;
    if (wf.size.width < 200 || wf.size.height < 30 || wf.size.height > 110) return;
    if (CGRectGetMaxY(wf) < H - 180) return; // not a bottom bar
    // Slid-down / off-screen = intentionally hidden (Shorts, video,
    // modal). A visible bar sits fully in the window; label clipping
    // overshoots the safe area by only a few points.
    if (CGRectGetMinY(wf) > H - 40) return;          // mostly below screen
    if (CGRectGetMidY(wf) > H - 8) return;           // center at/past bottom
    if (CGRectGetMaxY(wf) > H + 24) return;          // slid down to hide
    CGFloat maxBottom = H - MAX(win.safeAreaInsets.bottom, 10.0);
    if (CGRectGetMaxY(wf) - maxBottom > 24) return;  // hide, not clipping
    CGFloat targetH = 68.0;
    CGRect f = bar.frame;
    BOOL changed = NO;
    if (f.size.height < targetH) {
        f.origin.y -= (targetH - f.size.height);
        f.size.height = targetH;
        changed = YES;
    }
    // Recompute in window coords and lift only a small clipping overshoot.
    CGRect wf2 = [bar.superview convertRect:f toView:win];
    CGFloat overshoot = CGRectGetMaxY(wf2) - maxBottom;
    if (overshoot > 0 && overshoot <= 24) {
        f.origin.y -= overshoot;
        changed = YES;
    }
    ytp_unclip(bar, 3);
    UIView *anc = bar.superview;
    for (int i = 0; anc && i < 3; i++, anc = anc.superview) {
        anc.clipsToBounds = NO;
        anc.layer.masksToBounds = NO;
    }
    if (changed && !gFixingBar) {
        gFixingBar = YES;
        bar.frame = f;
        [bar setNeedsLayout];
        gFixingBar = NO;
    }
}
static void ytp_scanBars(UIView *v) {
    if (!v || v.hidden || v.alpha < 0.1) return; // never enter hidden subtrees
    NSString *cn = NSStringFromClass([v class]);
    if ([v isKindOfClass:[UITabBar class]] ||
        [cn containsString:@"PivotBar"] || [cn containsString:@"FrostedPivot"])
        ytp_fixOneBar(v);
    for (UIView *sub in v.subviews) ytp_scanBars(sub);
}
static void ytp_fixBars(void) {
    @try {
        for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
            if (![sc isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)sc).windows) ytp_scanBars(w);
        }
    } @catch (NSException *e) {}
}
static void (*orig_tabBarLayoutSubviews)(id, SEL);
static void ytp_tabBarLayoutSubviews(id self, SEL _cmd) {
    if (orig_tabBarLayoutSubviews) orig_tabBarLayoutSubviews(self, _cmd);
    if (!gFixingBar) ytp_fixOneBar((UIView *)self);
}
// Lock speedIndex=1 (official 2x passthrough) against imported plists.
static NSInteger (*orig_integerForKey)(NSUserDefaults *, SEL, NSString *);
static NSInteger ytp_integerForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if ([key isEqualToString:@"speedIndex"] || [key isEqualToString:@"holdToSpeedIndex"])
        return 1;
    return orig_integerForKey(self, _cmd, key);
}
static id (*orig_objectForKey)(NSUserDefaults *, SEL, NSString *);
static id ytp_objectForKey(NSUserDefaults *self, SEL _cmd, NSString *key) {
    if ([key isEqualToString:@"speedIndex"] || [key isEqualToString:@"holdToSpeedIndex"])
        return @1;
    return orig_objectForKey(self, _cmd, key);
}
static void (*orig_setIntegerForKey)(NSUserDefaults *, SEL, NSInteger, NSString *);
static void ytp_setIntegerForKey(NSUserDefaults *self, SEL _cmd, NSInteger v, NSString *key) {
    if ([key isEqualToString:@"speedIndex"] || [key isEqualToString:@"holdToSpeedIndex"])
        v = 1;
    orig_setIntegerForKey(self, _cmd, v, key);
}
static NSTimer *gBarTimer;
static void installBarAndSpeedFixes(void) {
    static BOOL done = NO; if (done) return; done = YES;
    swizzle(UITabBar.class, @selector(layoutSubviews),
        (IMP)ytp_tabBarLayoutSubviews, (void **)&orig_tabBarLayoutSubviews);
    swizzle(NSUserDefaults.class, @selector(integerForKey:),
        (IMP)ytp_integerForKey, (void **)&orig_integerForKey);
    swizzle(NSUserDefaults.class, @selector(objectForKey:),
        (IMP)ytp_objectForKey, (void **)&orig_objectForKey);
    swizzle(NSUserDefaults.class, @selector(setInteger:forKey:),
        (IMP)ytp_setIntegerForKey, (void **)&orig_setIntegerForKey);
    dispatch_async(dispatch_get_main_queue(), ^{
        ytp_fixBars();
        gBarTimer = [NSTimer scheduledTimerWithTimeInterval:0.7 repeats:YES
            block:^(NSTimer *t) { ytp_fixBars(); }];
    });
}

__attribute__((constructor)) static void ytp_init(void) {
    installOpenURLFix();
    installHooks();
    installSettingsUIHooks(); installGateHooks(); installLatestUIHooks(); installBarAndSpeedFixes();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{ installOpenURLFix(); installHooks(); installSettingsUIHooks(); installGateHooks(); installSettingsHooks(); seedLatestUIDefaults(); });
}
