// YouTubePro 1.2.0 - Misc module.
//
// Plain Objective-C runtime swizzling only (no CydiaSubstrate / ElleKit),
// -fobjc-arc, iOS 14+, UIKit/Foundation only. Base: YouTube 21.24.3,
// settings keys mirror YTPlus 5.2.2 and live in the com.dvntm.ytlite
// suite. Every private class is resolved with NSClassFromString and
// every private selector is guarded (respondsToSelector / KVC in
// @try/@catch); a missing class or selector is a silent no-op, so this
// file is safe to load on a base where some names have moved.
//
// Strategy, in order of preference:
//   1. Config getters/setters on YTColdConfig / YTHotConfig /
//      YTSettings / YTUserDefaults and friends (exact, cheap).
//   2. Targeted method hooks on known player/overlay/menu classes.
//   3. A generic view sweep (accessibilityIdentifier / label / class
//      matching, Japanese + English) for buttons and cells whose
//      owning class is unknown. The sweep never touches the pivot /
//      tab bar subtree.
// Settings are re-read from the suite on every use, so toggles take
// effect without a relaunch (views already hidden by the sweep are
// restored when their toggle is turned back off).

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <sys/socket.h>
#import <string.h>
#import <stdlib.h>

void YTProMiscInstall(void);
NSArray *YTProMiscSettingsSpec(void);

static NSString *const kYPMSuite = @"com.dvntm.ytlite";
// Stable associated-object keys (never temporary strings).
static const void *kYPMKey_ypmEndTime = "ypmEndTime";
static const void *kYPMKey_ypmHiddenKey = "ypmHiddenKey";
static const void *kYPMKey_ypmKind = "ypmKind";
static const void *kYPMKey_ypmOrigTint = "ypmOrigTint";
static const void *kYPMKey_ypmRTLSet = "ypmRTLSet";
static const void *kYPMKey_ypmSleepLP = "ypmSleepLP";
static const void *kYPMKey_ypmSpeedLP = "ypmSpeedLP";
static const void *kYPMKey_ypmTapSaved = "ypmTapSaved";
static const void *kYPMKey_ypmTapWasEnabled = "ypmTapWasEnabled";
static const void *kYPMKey_ypmTintSaved = "ypmTintSaved";
static const void *kYPMKey_ypmWasHidden = "ypmWasHidden";
static const void *kYPMKey_ypmWasPlaying = "ypmWasPlaying";
static const void *kYPMKey_ypmLPFlags = "ypmLPFlags";
static const NSInteger kYPMCopyInfoTag = 0x59504D31; // "YPM1"
static const NSInteger kYPMToastTag = 0x59504D32;

#pragma mark - Settings access (re-read every time)

static NSUserDefaults *YPMDefaults(void) {
    return [[NSUserDefaults alloc] initWithSuiteName:kYPMSuite];
}
static BOOL YPMBool(NSString *key, BOOL fallback) {
    @try {
        NSUserDefaults *d = YPMDefaults();
        return [d objectForKey:key] ? [d boolForKey:key] : fallback;
    } @catch (__unused NSException *e) { return fallback; }
}
static NSInteger YPMInt(NSString *key, NSInteger fallback) {
    @try {
        NSUserDefaults *d = YPMDefaults();
        return [d objectForKey:key] ? [d integerForKey:key] : fallback;
    } @catch (__unused NSException *e) { return fallback; }
}
// Sensible defaults when a key has never been written. These match the
// shipped user plist where it defines the key.
static BOOL YPMKeyBool(NSString *key) {
    if ([key isEqualToString:@"hideAutoplay"] ||
        [key isEqualToString:@"autoGenCaps"] ||
        [key isEqualToString:@"noContentWarning"] ||
        [key isEqualToString:@"stockVolumeHUD"]) {
        return YPMBool(key, YES);
    }
    return YPMBool(key, NO);
}

#pragma mark - Swizzle registry

static NSMutableDictionary<NSString *, NSValue *> *gYPMOrigIMPs = nil;
static NSMutableSet<NSString *> *gYPMInstalled = nil;
static NSMutableDictionary<NSString *, NSDictionary *> *gYPMBoolGetterRules = nil;
static NSMutableDictionary<NSString *, NSDictionary *> *gYPMBoolSetterRules = nil;
static NSMutableDictionary<NSString *, NSDictionary *> *gYPMSkipRules = nil;

static void YPMEnsureRegistry(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gYPMOrigIMPs = [NSMutableDictionary dictionary];
        gYPMInstalled = [NSMutableSet set];
        gYPMBoolGetterRules = [NSMutableDictionary dictionary];
        gYPMBoolSetterRules = [NSMutableDictionary dictionary];
        gYPMSkipRules = [NSMutableDictionary dictionary];
    });
}
static NSString *YPMRegKey(NSString *cls, NSString *sel, BOOL isClass) {
    return [NSString stringWithFormat:@"%@|%@|%d", cls, sel, isClass ? 1 : 0];
}
// Walk the receiver's class chain so a hook installed on a superclass
// (or a rule registered for one) is found from subclass instances.
static id YPMRegistryLookup(NSDictionary *table, id self, SEL _cmd) {
    if (!table || !self || !_cmd) return nil;
    NSString *sel = NSStringFromSelector(_cmd);
    Class cls = [self class];
    while (cls) {
        NSString *name = NSStringFromClass(cls);
        id hit = table[YPMRegKey(name, sel, NO)] ?: table[YPMRegKey(name, sel, YES)];
        if (hit) return hit;
        cls = class_getSuperclass(cls);
    }
    return nil;
}
static IMP YPMOrigIMP(id self, SEL _cmd) {
    NSValue *v = YPMRegistryLookup(gYPMOrigIMPs, self, _cmd);
    return v ? (IMP)[v pointerValue] : NULL;
}
// Returns NO (no-op) when the class or selector does not exist on this
// base. Idempotent: a class+selector pair is swizzled at most once, so
// YTProMiscInstall may be called repeatedly (it retries late-loading
// classes) and chaining with other modules' hooks on the same selector
// keeps working in either install order.
static BOOL YPMSwizzle(NSString *clsName, NSString *selName, IMP imp, BOOL isClass) {
    YPMEnsureRegistry();
    if (!clsName || !selName || !imp) return NO;
    NSString *key = YPMRegKey(clsName, selName, isClass);
    if ([gYPMInstalled containsObject:key]) return YES;
    @try {
        Class cls = NSClassFromString(clsName);
        if (!cls) return NO;
        SEL sel = NSSelectorFromString(selName);
        Method m = isClass ? class_getClassMethod(cls, sel)
                           : class_getInstanceMethod(cls, sel);
        if (!m) return NO;
        IMP orig = method_getImplementation(m);
        if (orig == imp) { [gYPMInstalled addObject:key]; return YES; }
        Class target = isClass ? object_getClass(cls) : cls;
        // If the method is inherited, add an override on the target
        // class first so a shared superclass is never mutated.
        if (!class_addMethod(target, sel, imp, method_getTypeEncoding(m))) {
            method_setImplementation(m, imp);
        }
        gYPMOrigIMPs[key] = [NSValue valueWithPointer:(void *)orig];
        [gYPMInstalled addObject:key];
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static void YPMRegisterRule(NSMutableDictionary *table, NSString *cls,
                            NSString *sel, NSDictionary *rule) {
    YPMEnsureRegistry();
    table[YPMRegKey(cls, sel, NO)] = rule;
}

#pragma mark - Small KVC / selector helpers (all guarded)

static id YPMKVC(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try { return [obj valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}
static BOOL YPMSetKVC(id obj, NSString *key, id value) {
    if (!obj || !key) return NO;
    @try { [obj setValue:value forKey:key]; return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static BOOL YPMCallVoid0(id obj, NSString *selName) {
    if (!obj) return NO;
    SEL sel = NSSelectorFromString(selName);
    if (![obj respondsToSelector:sel]) return NO;
    @try { ((void (*)(id, SEL))objc_msgSend)(obj, sel); return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static NSString *YPMString(id v) {
    return [v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0
        ? (NSString *)v : nil;
}
static UIViewController *YPMTopVC(void) {
    @try {
        UIWindow *window = nil;
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if (!w.hidden && w.rootViewController) { window = w; break; }
        }
        UIViewController *top = window.rootViewController;
        while (top.presentedViewController) top = top.presentedViewController;
        return top;
    } @catch (__unused NSException *e) { return nil; }
}
static void YPMToast(NSString *message) {
    if (!message) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIWindow *window = nil;
            for (UIWindow *w in UIApplication.sharedApplication.windows) {
                if (!w.hidden) { window = w; break; }
            }
            if (!window) return;
            [[window viewWithTag:kYPMToastTag] removeFromSuperview];
            UILabel *label = [[UILabel alloc] init];
            label.tag = kYPMToastTag;
            label.text = message;
            label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
            label.textColor = [UIColor whiteColor];
            label.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.75];
            label.textAlignment = NSTextAlignmentCenter;
            label.layer.cornerRadius = 10;
            label.clipsToBounds = YES;
            [label sizeToFit];
            CGFloat w = MIN(label.bounds.size.width + 32, window.bounds.size.width - 40);
            label.frame = CGRectMake((window.bounds.size.width - w) / 2,
                                     window.bounds.size.height - 110, w, 38);
            label.alpha = 0;
            [window addSubview:label];
            [UIView animateWithDuration:0.2 animations:^{ label.alpha = 1; }
                             completion:^(__unused BOOL f) {
                [UIView animateWithDuration:0.3 delay:1.2 options:0
                                 animations:^{ label.alpha = 0; }
                                 completion:^(__unused BOOL f2) {
                                     [label removeFromSuperview];
                                 }];
            }];
        } @catch (__unused NSException *e) {}
    });
}
// actions: @[@{@"title": NSString, @"handler": copied block or NSNull}]
static void YPMPresentSheet(UIView *source, NSString *title, NSArray *actions) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIViewController *top = YPMTopVC();
            if (!top || [top isKindOfClass:[UIAlertController class]]) return;
            UIAlertController *sheet = [UIAlertController
                alertControllerWithTitle:title message:nil
                          preferredStyle:UIAlertControllerStyleActionSheet];
            for (NSDictionary *a in actions) {
                void (^handler)(void) = nil;
                id h = a[@"handler"];
                if (h && h != [NSNull null]) handler = h;
                [sheet addAction:[UIAlertAction
                    actionWithTitle:a[@"title"]
                              style:UIAlertActionStyleDefault
                            handler:^(__unused UIAlertAction *act) {
                                if (handler) handler();
                            }]];
            }
            [sheet addAction:[UIAlertAction actionWithTitle:@"キャンセル"
                                                      style:UIAlertActionStyleCancel
                                                    handler:nil]];
            UIPopoverPresentationController *pop = sheet.popoverPresentationController;
            if (pop) {
                UIView *anchor = (source && source.window) ? source : top.view;
                pop.sourceView = anchor;
                pop.sourceRect = CGRectMake(CGRectGetMidX(anchor.bounds),
                                            CGRectGetMidY(anchor.bounds), 1, 1);
                pop.permittedArrowDirections = UIPopoverArrowDirectionAny;
            }
            [top presentViewController:sheet animated:YES completion:nil];
        } @catch (__unused NSException *e) {}
    });
}
static void YPMGatherTextInto(UIView *view, NSMutableArray<NSString *> *out,
                              NSMutableSet<NSString *> *seen, int depth) {
    if (!view || depth > 8 || out.count > 40) return;
    @try {
        NSString *text = nil;
        if ([view isKindOfClass:[UILabel class]]) text = ((UILabel *)view).text;
        else if ([view isKindOfClass:[UIButton class]])
            text = [((UIButton *)view) titleForState:UIControlStateNormal];
        else if ([view isKindOfClass:[UITextView class]])
            text = ((UITextView *)view).text;
        text = [text stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length > 0 && ![seen containsObject:text]) {
            [seen addObject:text];
            [out addObject:text];
        }
        for (UIView *sub in view.subviews)
            YPMGatherTextInto(sub, out, seen, depth + 1);
    } @catch (__unused NSException *e) {}
}
static NSString *YPMGatherText(UIView *view) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    YPMGatherTextInto(view, out, [NSMutableSet set], 0);
    return [out componentsJoinedByString:@"\n"];
}
static UIImage *YPMSnapshot(UIView *view) {
    if (!view || view.bounds.size.width < 1 || view.bounds.size.height < 1)
        return nil;
    @try {
        UIGraphicsBeginImageContextWithOptions(view.bounds.size, NO, 0);
        [view drawViewHierarchyInRect:view.bounds afterScreenUpdates:NO];
        UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        return image;
    } @catch (__unused NSException *e) { return nil; }
}
static UIImage *YPMLargestImageIn(UIView *view, int depth) {
    if (!view || depth > 6) return nil;
    UIImage *best = nil;
    CGFloat bestArea = 0;
    @try {
        if ([view isKindOfClass:[UIImageView class]]) {
            UIImage *img = ((UIImageView *)view).image;
            if (img) return img;
        }
        for (UIView *sub in view.subviews) {
            UIImage *img = YPMLargestImageIn(sub, depth + 1);
            CGFloat area = img ? img.size.width * img.size.height : 0;
            if (area > bestArea) { bestArea = area; best = img; }
        }
    } @catch (__unused NSException *e) {}
    return best;
}

#pragma mark - Tracked player state

static __weak id gYPMPlayerVC = nil;
static NSString *gYPMVideoID = nil;
static NSDate *gYPMVideoIDDate = nil;
static void YPMTrackPlayer(id vc, NSString *videoID) {
    @try {
        if (vc) gYPMPlayerVC = vc;
        NSString *vid = YPMString(videoID);
        if (vid.length == 11) {
            gYPMVideoID = vid;
            gYPMVideoIDDate = [NSDate date];
        }
    } @catch (__unused NSException *e) {}
}
static NSString *YPMFreshVideoID(void) {
    if (gYPMVideoID.length == 11 && gYPMVideoIDDate &&
        [[NSDate date] timeIntervalSinceDate:gYPMVideoIDDate] < 600) {
        return gYPMVideoID;
    }
    return nil;
}
static BOOL YPMClassNameContains(id obj, NSString *needle) {
    if (!obj) return NO;
    return [NSStringFromClass([obj class]) containsString:needle];
}
static BOOL YPMAncestorClassContains(UIView *view, NSString *needle) {
    UIView *v = view;
    for (int i = 0; i < 12 && v; i++) {
        if ([NSStringFromClass([v class]) containsString:needle]) return YES;
        v = v.superview;
    }
    return NO;
}
// Watch-page context only: keeps feed/shorts inline players from being
// forced fullscreen, re-quality'd, or caption-toggled.
static BOOL YPMIsWatchContext(id playerVC) {
    @try {
        UIView *view = YPMKVC(playerVC, @"view");
        if ([view isKindOfClass:[UIView class]] &&
            YPMAncestorClassContains(view, @"WatchView")) return YES;
        id vc = playerVC;
        for (int i = 0; i < 6 && vc; i++) {
            NSString *name = NSStringFromClass([vc class]);
            if ([name containsString:@"WatchViewController"] ||
                [name containsString:@"WatchController"]) return YES;
            if ([name containsString:@"Shorts"] || [name containsString:@"Reel"])
                return NO;
            vc = YPMKVC(vc, @"parentViewController");
        }
    } @catch (__unused NSException *e) {}
    return NO;
}
static BOOL YPMIsShortsContext(id playerVC) {
    @try {
        id vc = playerVC;
        for (int i = 0; i < 6 && vc; i++) {
            NSString *name = NSStringFromClass([vc class]);
            if ([name containsString:@"Shorts"] || [name containsString:@"Reel"])
                return YES;
            vc = YPMKVC(vc, @"parentViewController");
        }
        UIView *view = YPMKVC(playerVC, @"view");
        if ([view isKindOfClass:[UIView class]] &&
            (YPMAncestorClassContains(view, @"Reel") ||
             YPMAncestorClassContains(view, @"Shorts"))) return YES;
    } @catch (__unused NSException *e) {}
    return NO;
}
static void YPMPlayerSetPlaying(BOOL play) {
    @try {
        id vc = gYPMPlayerVC;
        if (!vc) return;
        if (YPMCallVoid0(vc, play ? @"play" : @"pause")) return;
        id overlay = YPMKVC(vc, @"activeVideoPlayerOverlay");
        YPMCallVoid0(overlay, play ? @"play" : @"pause");
    } @catch (__unused NSException *e) {}
}

#pragma mark - Helper object (gesture / button / timer target)

@interface YPMMiscHelper : NSObject
+ (instancetype)shared;
- (void)longPress:(UILongPressGestureRecognizer *)gesture;
- (void)speedLongPress:(UILongPressGestureRecognizer *)gesture;
- (void)sleepLongPress:(UILongPressGestureRecognizer *)gesture;
- (void)copyInfoTap:(UIButton *)sender;
- (void)beginSpeedWithDelegate:(id)delegate;
- (void)endSpeed;
@property (nonatomic, strong) NSTimer *sleepTimer;
@property (nonatomic, assign) BOOL sleepEndArmed;
@end

static NSURL *YPMRewriteAlbumURL(NSURL *url); // defined below

@implementation YPMMiscHelper {
    __weak id _speedDelegate;
    float _rateBeforeSpeed;
    BOOL _speedActive;
}
+ (instancetype)shared {
    static YPMMiscHelper *shared = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[YPMMiscHelper alloc] init]; });
    return shared;
}
- (void)imageSaved:(UIImage *)image
    didFinishSavingWithError:(NSError *)error
                 contextInfo:(void *)contextInfo {
    YPMToast(error ? @"保存に失敗しました（写真の許可を確認してください）"
                   : @"写真アプリに保存しました");
}
- (void)saveImage:(UIImage *)image {
    if (!image) { YPMToast(@"画像が見つかりませんでした"); return; }
    UIImageWriteToSavedPhotosAlbum(image, self,
        @selector(imageSaved:didFinishSavingWithError:contextInfo:), NULL);
}
- (void)copyImage:(UIImage *)image {
    if (!image) { YPMToast(@"画像が見つかりませんでした"); return; }
    [UIPasteboard generalPasteboard].image = image;
    YPMToast(@"コピーしました");
}
- (void)copyText:(NSString *)text {
    if (text.length == 0) { YPMToast(@"テキストが見つかりませんでした"); return; }
    [UIPasteboard generalPasteboard].string = text;
    YPMToast(@"コピーしました");
}

// postManager / commentManager / saveProfilePhoto long-press sheets.
- (void)longPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    @try {
        UIView *view = gesture.view;
        NSString *kind = objc_getAssociatedObject(view, kYPMKey_ypmKind);
        if (!kind || !YPMKeyBool(kind)) return;
        __weak YPMMiscHelper *weakSelf = self;
        if ([kind isEqualToString:@"saveProfilePhoto"]) {
            UIImage *image = YPMLargestImageIn(view, 0);
            NSURL *url = nil;
            for (NSString *k in @[@"URL", @"imageURL", @"_URL", @"url"]) {
                id v = YPMKVC(view, k);
                if ([v isKindOfClass:[NSURL class]]) { url = v; break; }
                if (YPMString(v)) { url = [NSURL URLWithString:v]; break; }
            }
            // Ask for a large rendition when the URL carries a size.
            if (url) {
                NSString *s = url.absoluteString;
                NSRange r = [s rangeOfString:@"=s"];
                if (r.location != NSNotFound) {
                    NSRange dash = [s rangeOfString:@"-" options:0
                        range:NSMakeRange(r.location, s.length - r.location)];
                    if (dash.location != NSNotFound) {
                        s = [s stringByReplacingCharactersInRange:
                             NSMakeRange(r.location + 2,
                                         dash.location - r.location - 2)
                                                       withString:@"1024"];
                        url = [NSURL URLWithString:s] ?: url;
                    }
                }
                url = YPMRewriteAlbumURL(url) ?: url;
            }
            void (^withBestImage)(void (^)(UIImage *)) = ^(void (^use)(UIImage *)) {
                if (!url) { use(image); return; }
                [[[NSURLSession sharedSession] dataTaskWithURL:url
                    completionHandler:^(NSData *data, NSURLResponse *resp,
                                        NSError *err) {
                        UIImage *big = data ? [UIImage imageWithData:data] : nil;
                        dispatch_async(dispatch_get_main_queue(), ^{
                            use(big ?: image);
                        });
                    }] resume];
            };
            YPMPresentSheet(view, @"プロフィール画像", @[
                @{@"title": @"写真アプリに保存", @"handler": ^{
                    withBestImage(^(UIImage *img) { [weakSelf saveImage:img]; });
                }},
                @{@"title": @"画像をコピー", @"handler": ^{
                    withBestImage(^(UIImage *img) { [weakSelf copyImage:img]; });
                }},
            ]);
            return;
        }
        BOOL isPost = [kind isEqualToString:@"postManager"];
        NSString *text = YPMGatherText(view);
        UIImage *image = YPMLargestImageIn(view, 0);
        NSMutableArray *actions = [NSMutableArray array];
        [actions addObject:@{
            @"title": isPost ? @"投稿テキストをコピー" : @"コメントをコピー",
            @"handler": ^{ [weakSelf copyText:text]; }}];
        if (image) {
            [actions addObject:@{@"title": @"画像を写真アプリに保存",
                                 @"handler": ^{ [weakSelf saveImage:image]; }}];
            [actions addObject:@{@"title": @"画像をコピー",
                                 @"handler": ^{ [weakSelf copyImage:image]; }}];
        }
        [actions addObject:@{
            @"title": isPost ? @"投稿を画像として保存" : @"コメントを画像として保存",
            @"handler": ^{ [weakSelf saveImage:YPMSnapshot(view)]; }}];
        [actions addObject:@{
            @"title": isPost ? @"投稿を画像としてコピー" : @"コメントを画像としてコピー",
            @"handler": ^{ [weakSelf copyImage:YPMSnapshot(view)]; }}];
        YPMPresentSheet(view, isPost ? @"投稿" : @"コメント", actions);
    } @catch (__unused NSException *e) {}
}

// copyVideoInfo button in the description panel.
- (void)copyInfoTap:(UIButton *)sender {
    @try {
        if (!YPMKeyBool(@"copyVideoInfo")) return;
        NSString *title = nil, *desc = nil;
        id details = nil;
        id vc = gYPMPlayerVC;
        id response = YPMKVC(vc, @"playerResponse");
        id data = YPMKVC(response, @"playerData");
        details = YPMKVC(data, @"videoDetails");
        title = YPMString(YPMKVC(details, @"title"));
        desc = YPMString(YPMKVC(details, @"shortDescription"));
        UIView *panel = sender;
        while (panel && !YPMClassNameContains(panel, @"EngagementPanel"))
            panel = panel.superview;
        NSString *panelText = panel ? YPMGatherText(panel) : nil;
        __weak YPMMiscHelper *weakSelf = self;
        NSMutableArray *actions = [NSMutableArray array];
        if (title) [actions addObject:@{@"title": @"タイトルをコピー",
                                        @"handler": ^{ [weakSelf copyText:title]; }}];
        if (desc) [actions addObject:@{@"title": @"概要欄をコピー",
                                       @"handler": ^{ [weakSelf copyText:desc]; }}];
        if (title && desc) {
            NSString *both = [NSString stringWithFormat:@"%@\n\n%@", title, desc];
            [actions addObject:@{@"title": @"タイトル＋概要欄をコピー",
                                 @"handler": ^{ [weakSelf copyText:both]; }}];
        }
        if (actions.count == 0 && panelText.length > 0) {
            [actions addObject:@{@"title": @"表示中のテキストをコピー",
                                 @"handler": ^{ [weakSelf copyText:panelText]; }}];
        }
        if (actions.count == 0) {
            YPMToast(@"動画情報が見つかりませんでした");
            return;
        }
        YPMPresentSheet(sender, @"動画情報をコピー", actions);
    } @catch (__unused NSException *e) {}
}

// speedIndex: hold-to-speed. Index table matches YTPlus:
// 0=disabled, 1=default (native 2x), 2..12 = 0.25x .. 5.0x.
+ (NSArray<NSNumber *> *)speedTable {
    return @[@0, @2.0, @0.25, @0.5, @0.75, @1.0, @1.25, @1.5, @1.75,
             @2.0, @3.0, @4.0, @5.0];
}
- (void)beginSpeedWithDelegate:(id)delegate {
    @try {
        NSInteger idx = YPMInt(@"speedIndex", 3);
        if (idx <= 1 || !delegate || _speedActive) return;
        NSArray<NSNumber *> *table = [YPMMiscHelper speedTable];
        if (idx >= (NSInteger)table.count) idx = table.count - 1;
        float rate = table[idx].floatValue;
        SEL getSel = NSSelectorFromString(@"currentPlaybackRate");
        _rateBeforeSpeed = [delegate respondsToSelector:getSel]
            ? ((float (*)(id, SEL))objc_msgSend)(delegate, getSel) : 1.0f;
        if (_rateBeforeSpeed <= 0) _rateBeforeSpeed = 1.0f;
        SEL setSel = NSSelectorFromString(@"setPlaybackRate:");
        if (![delegate respondsToSelector:setSel]) return;
        ((void (*)(id, SEL, float))objc_msgSend)(delegate, setSel, rate);
        _speedDelegate = delegate;
        _speedActive = YES;
    } @catch (__unused NSException *e) {}
}
- (void)endSpeed {
    @try {
        if (!_speedActive) return;
        _speedActive = NO;
        id delegate = _speedDelegate;
        _speedDelegate = nil;
        SEL setSel = NSSelectorFromString(@"setPlaybackRate:");
        if (delegate && [delegate respondsToSelector:setSel]) {
            ((void (*)(id, SEL, float))objc_msgSend)(
                delegate, setSel, _rateBeforeSpeed);
        }
    } @catch (__unused NSException *e) {}
}
- (void)speedLongPress:(UILongPressGestureRecognizer *)gesture {
    @try {
        if (gesture.state == UIGestureRecognizerStateBegan) {
            id delegate = YPMKVC(gesture.view, @"delegate");
            if (!delegate) delegate = YPMKVC(gYPMPlayerVC,
                                             @"activeVideoPlayerOverlay");
            [self beginSpeedWithDelegate:delegate];
        } else if (gesture.state == UIGestureRecognizerStateEnded ||
                   gesture.state == UIGestureRecognizerStateCancelled ||
                   gesture.state == UIGestureRecognizerStateFailed) {
            [self endSpeed];
        }
    } @catch (__unused NSException *e) {}
}

// ytlSleepTimerIndex: preselected duration only. The timer starts when
// the user long-presses the player bar and picks a duration; it never
// auto-starts on launch (a stored index must not pause playback by
// itself). Index: 0=off, 1=5m, 2=10m, 3=15m, 4=30m, 5=45m, 6=60m,
// 7=end of video.
+ (NSArray<NSNumber *> *)sleepMinutes {
    return @[@0, @5, @10, @15, @30, @45, @60, @-1];
}
- (void)startSleepMinutes:(NSInteger)minutes endOfVideo:(BOOL)endOfVideo {
    [self.sleepTimer invalidate];
    self.sleepTimer = nil;
    self.sleepEndArmed = endOfVideo;
    if (endOfVideo) {
        YPMToast(@"スリープタイマー：動画の終わりに一時停止します");
        return;
    }
    if (minutes <= 0) {
        YPMToast(@"スリープタイマーを解除しました");
        return;
    }
    __weak YPMMiscHelper *weakSelf = self;
    self.sleepTimer = [NSTimer scheduledTimerWithTimeInterval:minutes * 60
                                                      repeats:NO
                                                        block:^(__unused NSTimer *t) {
        weakSelf.sleepTimer = nil;
        YPMPlayerSetPlaying(NO);
    }];
    YPMToast([NSString stringWithFormat:@"スリープタイマー：%ld分後に一時停止します",
              (long)minutes]);
}
- (void)sleepLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    @try {
        NSInteger idx = YPMInt(@"ytlSleepTimerIndex", 3);
        if (idx == 0) return; // feature off
        NSArray<NSNumber *> *minutes = [YPMMiscHelper sleepMinutes];
        NSArray<NSString *> *labels = @[@"オフ", @"5分", @"10分", @"15分",
                                       @"30分", @"45分", @"60分", @"動画の終わり"];
        __weak YPMMiscHelper *weakSelf = self;
        NSMutableArray *actions = [NSMutableArray array];
        for (NSUInteger i = 0; i < labels.count; i++) {
            NSInteger mins = minutes[i].integerValue;
            NSString *label = (NSInteger)i == idx
                ? [labels[i] stringByAppendingString:@"（設定値）"] : labels[i];
            [actions addObject:@{@"title": label, @"handler": ^{
                [weakSelf startSleepMinutes:mins endOfVideo:(mins < 0)];
            }}];
        }
        YPMPresentSheet(gesture.view, @"スリープタイマー", actions);
    } @catch (__unused NSException *e) {}
}
@end

#pragma mark - fixAlbums URL rewrite

// Album / avatar images served from yt3.* fail for some accounts;
// yt4.* serves the same asset. Only rewrites those two hosts.
static NSURL *YPMRewriteAlbumURL(NSURL *url) {
    @try {
        if (!url || !YPMKeyBool(@"fixAlbums")) return url;
        NSDictionary<NSString *, NSString *> *hosts = @{
            @"yt3.ggpht.com": @"yt4.ggpht.com",
            @"yt3.googleusercontent.com": @"yt4.googleusercontent.com",
        };
        NSString *replacement = hosts[url.host ?: @""];
        if (!replacement) return url;
        NSURLComponents *c = [NSURLComponents componentsWithURL:url
                                        resolvingAgainstBaseURL:NO];
        c.host = replacement;
        return c.URL ?: url;
    } @catch (__unused NSException *e) { return url; }
}

#pragma mark - Generic view sweep

// Rule fields: k=key, ids=exact accessibilityIdentifiers,
// idc=identifier substrings (lowercase), labels=exact label/title,
// classes=class-name substrings, btn=button-like only,
// maxW/maxH=size caps (0 = any), anc=required ancestor class substring,
// climb=hide the enclosing cell instead of the matched view.
static NSArray<NSDictionary *> *YPMSweepRules(void) {
    static NSArray *rules = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rules = @[
            @{@"k": @"noCast", @"ids": @[@"id.mdx.playbackroute.button"],
              @"idc": @[@"mdx.playbackroute", @"cast.button"],
              @"labels": @[@"キャスト", @"Cast"], @"btn": @YES,
              @"maxW": @80, @"maxH": @80},
            @{@"k": @"noNotifsButton", @"idc": @[@"notification.button",
                                                  @"id.notifications"],
              @"labels": @[@"通知", @"Notifications"], @"btn": @YES,
              @"maxW": @80, @"maxH": @80},
            @{@"k": @"noSearchButton", @"ids": @[@"id.search.button"],
              @"idc": @[@"search.button"],
              @"labels": @[@"検索", @"Search"], @"btn": @YES,
              @"maxW": @80, @"maxH": @80},
            @{@"k": @"noVoiceSearchButton",
              @"idc": @[@"voice.search", @"voicesearch", @"voice_search"],
              @"labels": @[@"音声検索", @"音声で検索", @"Voice search"],
              @"btn": @YES, @"maxW": @90, @"maxH": @90},
            @{@"k": @"hideAutoplay", @"idc": @[@"autoplay"],
              @"labels": @[@"自動再生", @"Autoplay"], @"btn": @YES,
              @"maxW": @140, @"maxH": @90},
            @{@"k": @"hideSubs",
              @"idc": @[@"captions.button", @"subtitles.button",
                        @"closedcaptions", @"cc.button"],
              @"labels": @[@"字幕", @"Captions", @"Subtitles"],
              @"btn": @YES, @"maxW": @90, @"maxH": @90},
            @{@"k": @"noHUDMsgs", @"classes": @[@"YTHUDMessageView"]},
            @{@"k": @"hidePrevNext",
              @"idc": @[@"previous.button", @"next.button", @"paddle"],
              @"labels": @[@"前の動画", @"次の動画", @"Previous video",
                           @"Next video"],
              @"btn": @YES, @"maxW": @100, @"maxH": @100},
            @{@"k": @"endScreenCards",
              @"classes": @[@"CreatorEndscreen", @"EndscreenView",
                            @"EndScreenView"]},
            @{@"k": @"noFullscreenActions",
              @"classes": @[@"FullscreenActionsView"]},
            @{@"k": @"noRelatedVids", @"classes": @[@"RelatedVideos"],
              @"idc": @[@"related.videos"]},
            @{@"k": @"noContinueWatching",
              @"classes": @[@"HorizontalCardListCell"],
              @"labels": @[@"続きを見る", @"Continue watching"],
              @"climb": @YES},
            @{@"k": @"hideSortComments",
              @"labels": @[@"新しい順", @"評価順", @"Top", @"Newest"],
              @"btn": @YES, @"maxW": @160, @"maxH": @80,
              @"anc": @"Comment"},
        ];
    });
    return rules;
}
static BOOL YPMIsButtonLike(UIView *view) {
    if ([view isKindOfClass:[UIButton class]]) return YES;
    if ([NSStringFromClass([view class]) containsString:@"Button"]) return YES;
    return (view.accessibilityTraits & UIAccessibilityTraitButton) != 0;
}
static NSString *YPMViewLabel(UIView *view) {
    @try {
        if ([view isKindOfClass:[UILabel class]]) {
            NSString *t = ((UILabel *)view).text;
            if (t.length) return t;
        }
        if ([view isKindOfClass:[UIButton class]]) {
            NSString *t = [((UIButton *)view)
                titleForState:UIControlStateNormal];
            if (t.length) return t;
        }
        return view.accessibilityLabel;
    } @catch (__unused NSException *e) { return nil; }
}
// Returns the settings key whose rule matches this view, or nil.
// `candidate` receives the view that should actually be hidden (the
// enclosing button/cell when a label inside it matched).
static NSString *YPMMatchKey(UIView *view, UIView **candidate) {
    if (candidate) *candidate = view;
    @try {
        NSString *cls = NSStringFromClass([view class]);
        // Never touch the bottom pivot/tab bar or our own views.
        if ([cls containsString:@"PivotBar"] ||
            [cls containsString:@"TabBar"] ||
            view.tag == kYPMToastTag || view.tag == kYPMCopyInfoTag) {
            return nil;
        }
        NSString *ident = view.accessibilityIdentifier ?: @"";
        NSString *identLower = ident.lowercaseString;
        NSString *label = YPMViewLabel(view) ?: @"";
        BOOL buttonLike = YPMIsButtonLike(view);
        for (NSDictionary *rule in YPMSweepRules()) {
            NSString *key = rule[@"k"];
            if (!YPMKeyBool(key)) continue;
            // hidePrevNext loses to replacePrevNext: when replacing,
            // the paddles become seek buttons and must stay visible.
            if ([key isEqualToString:@"hidePrevNext"] &&
                YPMKeyBool(@"replacePrevNext")) continue;
            if ([rule[@"btn"] boolValue] && !buttonLike &&
                ![view isKindOfClass:[UILabel class]]) continue;
            CGFloat maxW = [rule[@"maxW"] doubleValue];
            CGFloat maxH = [rule[@"maxH"] doubleValue];
            if (maxW > 0 && view.bounds.size.width > maxW) continue;
            if (maxH > 0 && view.bounds.size.height > maxH) continue;
            NSString *anc = rule[@"anc"];
            if (anc && !YPMAncestorClassContains(view, anc)) continue;
            BOOL matched = NO;
            for (NSString *exact in rule[@"ids"] ?: @[])
                if ([ident isEqualToString:exact]) { matched = YES; break; }
            if (!matched) for (NSString *sub in rule[@"idc"] ?: @[])
                if ([identLower containsString:sub]) { matched = YES; break; }
            if (!matched) for (NSString *sub in rule[@"classes"] ?: @[])
                if ([cls containsString:sub]) { matched = YES; break; }
            if (!matched && label.length > 0) {
                for (NSString *exact in rule[@"labels"] ?: @[])
                    if ([label isEqualToString:exact]) { matched = YES; break; }
            }
            if (!matched) continue;
            if (candidate) {
                UIView *target = view;
                if ([view isKindOfClass:[UILabel class]] &&
                    view.superview && YPMIsButtonLike(view.superview)) {
                    target = view.superview;
                } else if ([rule[@"climb"] boolValue]) {
                    UIView *v = view;
                    for (int i = 0; i < 5 && v.superview; i++) {
                        v = v.superview;
                        if ([NSStringFromClass([v class])
                                containsString:@"Cell"]) break;
                    }
                    if (v && ![v isKindOfClass:[UIWindow class]] &&
                        v.bounds.size.height < 420) target = v;
                }
                *candidate = target;
            }
            return key;
        }
        // noSubbar: chip cells only in a header/feed context, so
        // comment sort chips and filter chips elsewhere survive.
        if (YPMKeyBool(@"noSubbar") &&
            ([cls containsString:@"YTMySubsFilterHeaderView"] ||
             ([cls containsString:@"ChipCloudCell"] &&
              (YPMAncestorClassContains(view, @"Header") ||
               YPMAncestorClassContains(view, @"Feed") ||
               YPMAncestorClassContains(view, @"MySubs"))))) {
            return @"noSubbar";
        }
        // noDarkBg: scrim/gradient layers inside the player overlay.
        if (YPMKeyBool(@"noDarkBg") &&
            ([cls containsString:@"Gradient"] ||
             [cls containsString:@"Scrim"]) &&
            YPMAncestorClassContains(view, @"VideoPlayerOverlay")) {
            return @"noDarkBg";
        }
    } @catch (__unused NSException *e) {}
    return nil;
}
static BOOL YPMSubtreeStillMatches(UIView *view, NSString *key, int depth) {
    if (!view || depth > 3) return NO;
    UIView *candidate = nil;
    if ([YPMMatchKey(view, &candidate) isEqualToString:key]) return YES;
    for (UIView *sub in view.subviews)
        if (YPMSubtreeStillMatches(sub, key, depth + 1)) return YES;
    return NO;
}
static void YPMHideBySweep(UIView *candidate, NSString *key) {
    @try {
        if (!candidate || [candidate isKindOfClass:[UIWindow class]]) return;
        NSString *existing = objc_getAssociatedObject(candidate, kYPMKey_ypmHiddenKey);
        if (!existing) {
            objc_setAssociatedObject(candidate, kYPMKey_ypmWasHidden,
                                     @(candidate.hidden),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(candidate, kYPMKey_ypmHiddenKey, key,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        candidate.hidden = YES;
    } @catch (__unused NSException *e) {}
}
static void YPMRestoreIfNeeded(UIView *view) {
    @try {
        NSString *key = objc_getAssociatedObject(view, kYPMKey_ypmHiddenKey);
        if (!key) return;
        if (YPMSubtreeStillMatches(view, key, 0)) return;
        NSNumber *was = objc_getAssociatedObject(view, kYPMKey_ypmWasHidden);
        view.hidden = was ? was.boolValue : NO;
        objc_setAssociatedObject(view, kYPMKey_ypmHiddenKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, kYPMKey_ypmWasHidden, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *e) {}
}

static void YPMAddCopyInfoButtonIfNeeded(UIView *panel) {
    @try {
        if (!YPMKeyBool(@"copyVideoInfo")) return;
        if (!YPMClassNameContains(panel, @"EngagementPanel")) return;
        id panelID = YPMKVC(panel, @"panelIdentifier");
        NSString *idString = YPMString(YPMKVC(panelID, @"identifierString"));
        if (idString && ![idString containsString:@"description"]) return;
        UIView *header = YPMKVC(panel, @"headerView");
        BOOL hasHeader = [header isKindOfClass:[UIView class]];
        if (!hasHeader) header = panel;
        if ([header viewWithTag:kYPMCopyInfoTag]) return;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = kYPMCopyInfoTag;
        [button setTitle:@"コピー" forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:13
                                                   weight:UIFontWeightSemibold];
        button.accessibilityLabel = @"動画情報をコピー";
        [button addTarget:[YPMMiscHelper shared]
                   action:@selector(copyInfoTap:)
         forControlEvents:UIControlEventTouchUpInside];
        button.translatesAutoresizingMaskIntoConstraints = NO;
        [header addSubview:button];
        NSLayoutConstraint *vertical = hasHeader
            ? [button.centerYAnchor constraintEqualToAnchor:header.centerYAnchor]
            : [button.topAnchor constraintEqualToAnchor:header.topAnchor
                                               constant:8];
        [NSLayoutConstraint activateConstraints:@[
            [button.trailingAnchor constraintEqualToAnchor:header.trailingAnchor
                                                  constant:hasHeader ? -48 : -8],
            vertical,
            [button.widthAnchor constraintEqualToConstant:56],
            [button.heightAnchor constraintEqualToConstant:36],
        ]];
    } @catch (__unused NSException *e) {}
}
static void YPMAttachLongPressIfNeeded(UIView *view) {
    @try {
        NSString *cls = NSStringFromClass([view class]);
        if ([cls containsString:@"PivotBar"] || [cls containsString:@"TabBar"])
            return;
        NSString *ident = (view.accessibilityIdentifier ?: @"").lowercaseString;
        NSString *label = (view.accessibilityLabel ?: @"");
        NSString *kind = nil;
        if (YPMKeyBool(@"commentManager") &&
            ([ident containsString:@"comment_cell"] ||
             [cls containsString:@"CommentCell"] ||
             [cls containsString:@"YTCommentView"])) {
            kind = @"commentManager";
        } else if (YPMKeyBool(@"postManager") &&
                   ([ident containsString:@"backstage"] ||
                    [ident containsString:@"original_post"] ||
                    [cls containsString:@"BackstagePost"] ||
                    [cls containsString:@"CommunityPost"])) {
            kind = @"postManager";
        } else if (YPMKeyBool(@"saveProfilePhoto") &&
                   ([ident containsString:@"avatar"] ||
                    [ident containsString:@"profile"] ||
                    [cls containsString:@"Avatar"] ||
                    [cls containsString:@"ProfileImage"] ||
                    [label containsString:@"プロフィール"] ||
                    [label.lowercaseString containsString:@"profile picture"]) &&
                   view.bounds.size.width > 0 &&
                   view.bounds.size.width <= 120 &&
                   view.bounds.size.height <= 120) {
            kind = @"saveProfilePhoto";
        }
        if (!kind) return;
        NSMutableSet *lpFlags = objc_getAssociatedObject(view,
                                                        kYPMKey_ypmLPFlags);
        if ([lpFlags containsObject:kind]) return;
        if (!lpFlags) {
            lpFlags = [NSMutableSet set];
            objc_setAssociatedObject(view, kYPMKey_ypmLPFlags, lpFlags,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [lpFlags addObject:kind];
        objc_setAssociatedObject(view, kYPMKey_ypmKind, kind,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.userInteractionEnabled = YES;
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
            initWithTarget:[YPMMiscHelper shared]
                    action:@selector(longPress:)];
        lp.minimumPressDuration = 0.45;
        lp.cancelsTouchesInView = NO;
        [view addGestureRecognizer:lp];
    } @catch (__unused NSException *e) {}
}
// Per-view extras that are not simple hiding.
static void YPMApplyViewExtras(UIView *view) {
    @try {
        NSString *cls = NSStringFromClass([view class]);
        if ([cls containsString:@"InlinePlayerBarContainerView"]) {
            if (YPMKeyBool(@"persistentProgressBar") && view.alpha < 1.0)
                view.alpha = 1.0;
            if (YPMKeyBool(@"redProgressBar")) {
                if (!objc_getAssociatedObject(view, kYPMKey_ypmTintSaved)) {
                    objc_setAssociatedObject(view, kYPMKey_ypmTintSaved, @YES,
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    objc_setAssociatedObject(view, kYPMKey_ypmOrigTint,
                                             view.tintColor ?: [NSNull null],
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                view.tintColor = [UIColor redColor];
            } else if (objc_getAssociatedObject(view, kYPMKey_ypmTintSaved)) {
                id orig = objc_getAssociatedObject(view, kYPMKey_ypmOrigTint);
                view.tintColor = (orig && orig != [NSNull null]) ? orig : nil;
                objc_setAssociatedObject(view, kYPMKey_ypmTintSaved, nil,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            // Sleep timer entry: long-press the player bar.
            if (YPMInt(@"ytlSleepTimerIndex", 3) != 0 &&
                !objc_getAssociatedObject(view, kYPMKey_ypmSleepLP)) {
                objc_setAssociatedObject(view, kYPMKey_ypmSleepLP, @YES,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                UILongPressGestureRecognizer *lp =
                    [[UILongPressGestureRecognizer alloc]
                        initWithTarget:[YPMMiscHelper shared]
                                action:@selector(sleepLongPress:)];
                lp.minimumPressDuration = 0.6;
                lp.cancelsTouchesInView = NO;
                [view addGestureRecognizer:lp];
            }
        }
        if ([cls containsString:@"SegmentableInlinePlayerBarView"] &&
            YPMKeyBool(@"dontSnapToChapter")) {
            if (YPMKVC(view, @"enableSnapToChapter") != nil)
                YPMSetKVC(view, @"enableSnapToChapter", @NO);
        }
        if ([view isKindOfClass:[UIWindow class]]) {
            if (YPMKeyBool(@"disableRTL")) {
                if (!objc_getAssociatedObject(view, kYPMKey_ypmRTLSet)) {
                    objc_setAssociatedObject(view, kYPMKey_ypmRTLSet, @YES,
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                view.semanticContentAttribute =
                    UISemanticContentAttributeForceLeftToRight;
            } else if (objc_getAssociatedObject(view, kYPMKey_ypmRTLSet)) {
                view.semanticContentAttribute =
                    UISemanticContentAttributeUnspecified;
                objc_setAssociatedObject(view, kYPMKey_ypmRTLSet, nil,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        // noDoubleTapToSeek: disable double-tap recognizers inside the
        // player overlay only (shorts like-by-double-tap survives).
        if (YPMAncestorClassContains(view, @"VideoPlayerOverlayView")) {
            for (UIGestureRecognizer *gr in view.gestureRecognizers) {
                if (![gr isKindOfClass:[UITapGestureRecognizer class]])
                    continue;
                if (((UITapGestureRecognizer *)gr).numberOfTapsRequired != 2)
                    continue;
                if (YPMKeyBool(@"noDoubleTapToSeek")) {
                    if (!objc_getAssociatedObject(gr, kYPMKey_ypmTapSaved)) {
                        objc_setAssociatedObject(gr, kYPMKey_ypmTapSaved, @YES,
                            OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        objc_setAssociatedObject(gr, kYPMKey_ypmTapWasEnabled,
                            @(gr.enabled), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    gr.enabled = NO;
                } else if (objc_getAssociatedObject(gr, kYPMKey_ypmTapSaved)) {
                    NSNumber *was = objc_getAssociatedObject(
                        gr, kYPMKey_ypmTapWasEnabled);
                    gr.enabled = was ? was.boolValue : YES;
                    objc_setAssociatedObject(gr, kYPMKey_ypmTapSaved, nil,
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
        }
        YPMAddCopyInfoButtonIfNeeded(view);
        YPMAttachLongPressIfNeeded(view);
    } @catch (__unused NSException *e) {}
}
static void YPMScanTree(UIView *view, int depth, int *budget) {
    if (!view || depth > 14 || (budget && *budget <= 0)) return;
    if (budget) (*budget)--;
    @try {
        UIView *candidate = nil;
        NSString *key = YPMMatchKey(view, &candidate);
        if (key) YPMHideBySweep(candidate, key);
        else YPMRestoreIfNeeded(view);
        YPMApplyViewExtras(view);
        // Copy the subview list: hiding/adding during layout hooks can
        // mutate it under us.
        for (UIView *sub in [view.subviews copy])
            YPMScanTree(sub, depth + 1, budget);
    } @catch (__unused NSException *e) {}
}
static void YPMSweepAllWindows(void) {
    @try {
        for (UIWindow *window in UIApplication.sharedApplication.windows) {
            if (window.hidden) continue;
            int budget = 6000;
            YPMScanTree(window, 0, &budget);
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark - Playback helpers (quality / captions / fullscreen / end time)

static BOOL YPMIsOnWiFi(void) {
    // No Network framework (UIKit/Foundation only): en0 with an IPv4
    // address means Wi-Fi in practice; pdp_ip* is cellular. When in
    // doubt, prefer Wi-Fi so the (usually higher) Wi-Fi quality wins.
    struct ifaddrs *list = NULL;
    BOOL wifi = NO, cellular = NO;
    if (getifaddrs(&list) == 0) {
        for (struct ifaddrs *p = list; p; p = p->ifa_next) {
            if (!p->ifa_addr || p->ifa_addr->sa_family != AF_INET) continue;
            if (!(p->ifa_flags & IFF_UP) || (p->ifa_flags & IFF_LOOPBACK))
                continue;
            if (strcmp(p->ifa_name, "en0") == 0) wifi = YES;
            if (strncmp(p->ifa_name, "pdp_ip", 6) == 0) cellular = YES;
        }
        freeifaddrs(list);
    }
    return wifi || !cellular;
}
// cellQualityIndex / wiFiQualityIndex table (YTPlus order):
// 0=standard, 1=best, 2..11 = 2160p60 .. 360p.
static void YPMApplyAutoQuality(id playerVC) {
    @try {
        NSInteger idx = YPMIsOnWiFi() ? YPMInt(@"wiFiQualityIndex", 1)
                                      : YPMInt(@"cellQualityIndex", 1);
        if (idx == 0) return; // standard: leave YouTube's choice alone
        id activeVideo = YPMKVC(playerVC, @"activeVideo");
        NSArray *formats = YPMKVC(activeVideo, @"selectableVideoFormats");
        if (![formats isKindOfClass:[NSArray class]] || formats.count == 0)
            return;
        NSString *bestLabel = nil;
        NSInteger bestReso = 0;
        for (id format in formats) {
            NSInteger reso = [YPMKVC(format, @"singleDimensionResolution")
                              integerValue];
            NSString *label = YPMString(YPMKVC(format, @"qualityLabel"));
            if (label && reso > bestReso) { bestReso = reso; bestLabel = label; }
        }
        NSArray<NSString *> *labels = @[@"Default", bestLabel ?: @"",
            @"2160p60", @"2160p", @"1440p60", @"1440p", @"1080p60",
            @"1080p", @"720p60", @"720p", @"480p", @"360p"];
        if (idx < 0) idx = 0;
        if (idx >= (NSInteger)labels.count) idx = labels.count - 1;
        NSString *wanted = labels[idx];
        if (wanted.length == 0) return;
        // Closest available label when the exact one is missing.
        NSString *chosen = nil;
        NSInteger wantedReso = [wanted integerValue];
        NSInteger bestDiff = NSIntegerMax;
        for (id format in formats) {
            NSString *label = YPMString(YPMKVC(format, @"qualityLabel"));
            if (!label) continue;
            if ([label isEqualToString:wanted]) { chosen = label; break; }
            NSInteger diff = labs([label integerValue] - wantedReso);
            if (diff < bestDiff) { bestDiff = diff; chosen = label; }
        }
        if (!chosen) return;
        Class fcClass = NSClassFromString(
            @"MLQuickMenuVideoQualitySettingFormatConstraint");
        SEL initSel = NSSelectorFromString(
            @"initWithVideoQualitySetting:formatSelectionReason:qualityLabel:");
        SEL setSel = NSSelectorFromString(@"setVideoFormatConstraint:");
        if (!fcClass || ![fcClass instancesRespondToSelector:initSel] ||
            ![activeVideo respondsToSelector:setSel]) return;
        id constraint = ((id (*)(id, SEL, NSInteger, NSInteger, NSString *))
            objc_msgSend)([fcClass alloc], initSel, 3, 2, chosen);
        if (constraint)
            ((void (*)(id, SEL, id))objc_msgSend)(activeVideo, setSel,
                                                  constraint);
    } @catch (__unused NSException *e) {}
}
static void YPMApplyCaptions(id playerVC) {
    @try {
        SEL setSel = NSSelectorFromString(@"setActiveCaptionTrack:");
        if (![playerVC respondsToSelector:setSel]) return;
        if (YPMKeyBool(@"disableAutoCaptions")) {
            ((void (*)(id, SEL, id))objc_msgSend)(playerVC, setSel, nil);
            return;
        }
        if (!YPMKeyBool(@"autoGenCaps")) return;
        // Prefer an auto-generated (ASR) track, Japanese first.
        NSArray *tracks = nil;
        for (NSString *k in @[@"captionTracks", @"availableCaptionTracks",
                              @"captionsTracks", @"_captionTracks"]) {
            id v = YPMKVC(playerVC, k);
            if ([v isKindOfClass:[NSArray class]] && [v count] > 0) {
                tracks = v; break;
            }
        }
        if (!tracks) return;
        id best = nil;
        NSInteger bestScore = -1;
        for (id track in tracks) {
            BOOL isAuto = [YPMKVC(track, @"isAutoGenerated") boolValue] ||
                          [YPMKVC(track, @"isASR") boolValue];
            NSString *kind = YPMString(YPMKVC(track, @"kind")) ?: @"";
            NSString *vss = YPMString(YPMKVC(track, @"vssId")) ?: @"";
            if ([kind.lowercaseString containsString:@"asr"] ||
                [vss hasPrefix:@"a."]) isAuto = YES;
            if (!isAuto) continue;
            NSString *lang = YPMString(YPMKVC(track, @"languageCode")) ?: @"";
            NSInteger score = [lang hasPrefix:@"ja"] ? 2
                            : [lang hasPrefix:@"en"] ? 1 : 0;
            if (score > bestScore) { bestScore = score; best = track; }
        }
        if (best)
            ((void (*)(id, SEL, id))objc_msgSend)(playerVC, setSel, best);
    } @catch (__unused NSException *e) {}
}
static void YPMEnterFullscreen(id playerVC) {
    @try {
        id delegate = YPMKVC(playerVC, @"_UIDelegate");
        if (YPMCallVoid0(delegate, @"showFullScreen")) return;
        if (YPMCallVoid0(playerVC, @"showFullScreen")) return;
        if (YPMCallVoid0(playerVC, @"enterFullscreen")) return;
        id vc = YPMKVC(playerVC, @"parentViewController");
        for (int i = 0; i < 4 && vc; i++) {
            if (YPMCallVoid0(vc, @"showFullScreen")) return;
            SEL sel = NSSelectorFromString(@"setFullscreen:");
            if ([vc respondsToSelector:sel]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(vc, sel, YES);
                return;
            }
            vc = YPMKVC(vc, @"parentViewController");
        }
    } @catch (__unused NSException *e) {}
}
// Delayed work after a video loads (watch page only).
static void YPMHandleVideoLoad(id playerVC) {
    YPMTrackPlayer(playerVC, YPMString(YPMKVC(playerVC, @"contentVideoID")));
    __weak id weakVC = playerVC;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(0.75 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        id vc = weakVC;
        if (!vc) return;
        @try {
            if (YPMIsShortsContext(vc)) {
                // shortsPlaybackIndex 3 = do not autoplay shorts.
                if (YPMInt(@"shortsPlaybackIndex", 1) == 3)
                    YPMCallVoid0(vc, @"pause");
                return;
            }
            if (!YPMIsWatchContext(vc)) return;
            if (YPMKeyBool(@"autoFullscreen")) YPMEnterFullscreen(vc);
            YPMApplyCaptions(vc);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)(2.0 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (weakVC && YPMIsWatchContext(weakVC))
                    YPMApplyCaptions(weakVC);
            });
        } @catch (__unused NSException *e) {}
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        id vc = weakVC;
        if (vc && YPMIsWatchContext(vc)) YPMApplyAutoQuality(vc);
    });
}
static UILabel *YPMFindDurationLabel(UIView *view, int depth) {
    if (!view || depth > 8) return nil;
    @try {
        if (YPMClassNameContains(view, @"InlinePlayerBarContainerView")) {
            id label = YPMKVC(view, @"durationLabel");
            if ([label isKindOfClass:[UILabel class]]) return label;
        }
        for (UIView *sub in view.subviews) {
            UILabel *hit = YPMFindDurationLabel(sub, depth + 1);
            if (hit) return hit;
        }
    } @catch (__unused NSException *e) {}
    return nil;
}
static NSString *YPMEndTimeString(NSTimeInterval remaining) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:remaining];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    // 24hrFormat only shapes this string (as in YTPlus); without
    // videoEndTime it has no visible effect.
    fmt.dateFormat = YPMKeyBool(@"24hrFormat") ? @"HH:mm" : @"h:mm a";
    return [fmt stringFromDate:end];
}
static void YPMAppendEndTime(UILabel *label, NSString *endTime) {
    if (!label || !endTime) return;
    @try {
        NSString *text = label.text ?: @"";
        if ([text containsString:endTime]) return;
        // Replace a previous " • <time>" suffix instead of stacking.
        NSRegularExpression *re = [NSRegularExpression
            regularExpressionWithPattern:@"\\s*•\\s*\\d{1,2}:\\d{2}(\\s*[AP]M)?$"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
        NSString *base = [re stringByReplacingMatchesInString:text options:0
            range:NSMakeRange(0, text.length) withTemplate:@""];
        label.text = [base stringByAppendingFormat:@" • %@", endTime];
        [label sizeToFit];
    } @catch (__unused NSException *e) {}
}
static NSTimeInterval gYPMLastEndTimeUpdate = 0;
static NSTimeInterval gYPMLastShortsEndAction = 0;
static void YPMHandleTimeChange(id playerVC, id video, id time) {
    @try {
        YPMTrackPlayer(playerVC,
                       YPMString(YPMKVC(playerVC, @"contentVideoID")));
        double total = [YPMKVC(video, @"totalMediaTime") doubleValue];
        double current = [YPMKVC(time, @"time") doubleValue];
        if (total <= 0) {
            total = [YPMKVC(playerVC, @"totalMediaTime") doubleValue];
            current = [YPMKVC(playerVC, @"mediaTime") doubleValue];
        }
        if (total <= 0) return;
        double rate = [YPMKVC(video, @"playbackRate") doubleValue];
        if (rate <= 0) rate = 1.0;
        NSTimeInterval remaining = (total - current) / rate;
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];

        // Sleep timer "end of video" arm.
        YPMMiscHelper *helper = [YPMMiscHelper shared];
        if (helper.sleepEndArmed && remaining < 0.6 && remaining > -2) {
            helper.sleepEndArmed = NO;
            YPMPlayerSetPlaying(NO);
        }
        // shortsPlaybackIndex: 1=loop, 2=advance to next at the end.
        NSInteger shortsIdx = YPMInt(@"shortsPlaybackIndex", 1);
        if ((shortsIdx == 1 || shortsIdx == 2) &&
            YPMIsShortsContext(playerVC) &&
            remaining < (shortsIdx == 1 ? 0.12 : 0.35) && remaining > -2 &&
            now - gYPMLastShortsEndAction > 2.0) {
            gYPMLastShortsEndAction = now;
            if (shortsIdx == 1) {
                SEL seek = NSSelectorFromString(@"seekToTime:");
                if ([playerVC respondsToSelector:seek]) {
                    ((void (*)(id, SEL, double))objc_msgSend)(
                        playerVC, seek, 0.0);
                } else {
                    SEL seek2 = NSSelectorFromString(@"seekToMediaTime:");
                    if ([playerVC respondsToSelector:seek2])
                        ((void (*)(id, SEL, double))objc_msgSend)(
                            playerVC, seek2, 0.0);
                }
            } else {
                id vc = YPMKVC(playerVC, @"parentViewController");
                BOOL advanced = NO;
                for (int i = 0; i < 5 && vc && !advanced; i++) {
                    SEL adv = NSSelectorFromString(
                        @"reelContentViewRequestsAdvanceToNextVideo:");
                    if ([vc respondsToSelector:adv]) {
                        ((void (*)(id, SEL, id))objc_msgSend)(vc, adv, nil);
                        advanced = YES;
                    } else if (YPMCallVoid0(vc, @"advanceToNextVideo") ||
                               YPMCallVoid0(vc, @"showNextVideo")) {
                        advanced = YES;
                    }
                    vc = YPMKVC(vc, @"parentViewController");
                }
            }
        }
        // videoEndTime (+ 24hrFormat).
        if (!YPMKeyBool(@"videoEndTime")) return;
        if (now - gYPMLastEndTimeUpdate < 0.9) return;
        gYPMLastEndTimeUpdate = now;
        UIView *view = YPMKVC(playerVC, @"view");
        if (![view isKindOfClass:[UIView class]]) return;
        UILabel *label = YPMFindDurationLabel(view, 0);
        if (!label) {
            id overlayView = YPMKVC(view, @"overlayView");
            id bar = YPMKVC(overlayView, @"playerBar");
            id dl = YPMKVC(bar, @"durationLabel");
            if ([dl isKindOfClass:[UILabel class]]) label = dl;
            if (bar) {
                objc_setAssociatedObject(bar, kYPMKey_ypmEndTime,
                                         YPMEndTimeString(remaining),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        YPMAppendEndTime(label, YPMEndTimeString(remaining));
    } @catch (__unused NSException *e) {}
}

#pragma mark - Generic hook replacements

// Bool getter forced while its key is on; original value otherwise.
static BOOL ypm_boolGetter(id self, SEL _cmd) {
    @try {
        NSDictionary *rule = YPMRegistryLookup(gYPMBoolGetterRules, self, _cmd);
        if (rule && YPMBool(rule[@"k"], [rule[@"def"] boolValue]))
            return [rule[@"v"] boolValue];
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((BOOL (*)(id, SEL))orig)(self, _cmd) : NO;
}
static void ypm_boolSetter(id self, SEL _cmd, BOOL value) {
    @try {
        NSDictionary *rule = YPMRegistryLookup(gYPMBoolSetterRules, self, _cmd);
        if (rule && YPMBool(rule[@"k"], [rule[@"def"] boolValue]))
            value = [rule[@"v"] boolValue];
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, BOOL))orig)(self, _cmd, value);
}
static void ypm_skipVoid1(id self, SEL _cmd, id arg) {
    @try {
        NSDictionary *rule = YPMRegistryLookup(gYPMSkipRules, self, _cmd);
        if (rule && YPMKeyBool(rule[@"k"])) return;
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, arg);
}
static void ypm_skipVoid0(id self, SEL _cmd) {
    @try {
        NSDictionary *rule = YPMRegistryLookup(gYPMSkipRules, self, _cmd);
        if (rule && YPMKeyBool(rule[@"k"])) return;
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL))orig)(self, _cmd);
}
// layoutSubviews on specific container classes: original layout, then
// a bounded sweep of that subtree (plus KVC button hiding where the
// owning class exposes the buttons directly).
static void ypm_layoutSubviews(id self, SEL _cmd) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL))orig)(self, _cmd);
    @try {
        if (![self isKindOfClass:[UIView class]]) return;
        UIView *view = (UIView *)self;
        if (YPMClassNameContains(view, @"RightNavigationButtons")) {
            if (YPMKeyBool(@"noNotifsButton")) {
                id b = YPMKVC(view, @"notificationButton");
                if ([b isKindOfClass:[UIView class]])
                    ((UIView *)b).hidden = YES;
            }
            if (YPMKeyBool(@"noSearchButton")) {
                id b = YPMKVC(view, @"searchButton");
                if ([b isKindOfClass:[UIView class]])
                    ((UIView *)b).hidden = YES;
            }
        }
        int budget = [NSStringFromClass([view class])
                         containsString:@"Cell"] ? 200 : 1200;
        YPMScanTree(view, 0, &budget);
    } @catch (__unused NSException *e) {}
}

#pragma mark - Specific hook replacements

static void ypm_searchViewDidLoad(id self, SEL _cmd) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL))orig)(self, _cmd);
    @try {
        if (YPMKeyBool(@"noVoiceSearchButton"))
            YPMSetKVC(self, @"_isVoiceSearchAllowed", @NO);
    } @catch (__unused NSException *e) {}
}
static id ypm_activeCache(id self, SEL _cmd) {
    if (YPMKeyBool(@"noSearchHistory")) return nil;
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((id (*)(id, SEL))orig)(self, _cmd) : nil;
}
static void ypm_setFeedHeaderScrollMode(id self, SEL _cmd, int mode) {
    if (YPMKeyBool(@"noSubbar")) mode = 0;
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, int))orig)(self, _cmd, mode);
}
static void ypm_setBackgroundVisible(id self, SEL _cmd, BOOL visible,
                                     BOOL gradient) {
    if (YPMKeyBool(@"noDarkBg")) visible = NO;
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, BOOL, BOOL))orig)(self, _cmd, visible,
                                                    gradient);
}
static void ypm_endscreenSetHidden(id self, SEL _cmd, BOOL hidden) {
    if (YPMKeyBool(@"endScreenCards")) hidden = YES;
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, BOOL))orig)(self, _cmd, hidden);
}
static void ypm_setPlayerBarAlpha(id self, SEL _cmd, CGFloat alpha) {
    if (YPMKeyBool(@"persistentProgressBar")) alpha = 1.0;
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, CGFloat))orig)(self, _cmd, alpha);
}
static id ypm_quietProgressBarColor(id self, SEL _cmd) {
    if (YPMKeyBool(@"redProgressBar")) return [UIColor redColor];
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((id (*)(id, SEL))orig)(self, _cmd) : nil;
}
static void ypm_setBufferedProgressBarColor(id self, SEL _cmd, id color) {
    if (YPMKeyBool(@"redProgressBar")) {
        color = [UIColor colorWithRed:0.65 green:0.65 blue:0.65 alpha:0.60];
    }
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, color);
}
static void ypm_setPeekableViewVisible(id self, SEL _cmd, BOOL visible) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, BOOL))orig)(self, _cmd, visible);
    @try {
        if (!YPMKeyBool(@"videoEndTime")) return;
        NSString *endTime = objc_getAssociatedObject(self, kYPMKey_ypmEndTime);
        id label = YPMKVC(self, @"durationLabel");
        if (endTime && [label isKindOfClass:[UILabel class]])
            YPMAppendEndTime((UILabel *)label, endTime);
    } @catch (__unused NSException *e) {}
}
static void ypm_segmentableDidMoveToWindow(id self, SEL _cmd) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL))orig)(self, _cmd);
    @try {
        if (YPMKeyBool(@"dontSnapToChapter") &&
            YPMKVC(self, @"enableSnapToChapter") != nil) {
            YPMSetKVC(self, @"enableSnapToChapter", @NO);
        }
    } @catch (__unused NSException *e) {}
}
static id ypm_hudInit(id self, SEL _cmd, id message, id handler) {
    if (YPMKeyBool(@"noHUDMsgs")) {
        // Balance the caller's alloc; orig init never runs.
        CFRelease((__bridge CFTypeRef)self);
        return nil;
    }
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((id (*)(id, SEL, id, id))orig)(self, _cmd, message,
                                                  handler) : self;
}
static void ypm_setOverlayVisible(id self, SEL _cmd, BOOL visible) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, BOOL))orig)(self, _cmd, visible);
    @try {
        if (!YPMKeyBool(@"pauseOnOverlay")) return;
        id playerVC = YPMKVC(self, @"playerViewController");
        if (!playerVC) playerVC = gYPMPlayerVC;
        if (!playerVC) return;
        if (visible) {
            // Remember whether it was playing so hiding the overlay
            // does not resume a video the user paused on purpose.
            id playing = YPMKVC(playerVC, @"isPlaying");
            BOOL wasPlaying = playing ? [playing boolValue] : YES;
            objc_setAssociatedObject(self, kYPMKey_ypmWasPlaying, @(wasPlaying),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            YPMCallVoid0(playerVC, @"pause");
        } else {
            NSNumber *was = objc_getAssociatedObject(self, kYPMKey_ypmWasPlaying);
            if (!was || was.boolValue) YPMCallVoid0(playerVC, @"play");
        }
    } @catch (__unused NSException *e) {}
}
static void ypm_showConfirmAlert(id self, SEL _cmd) {
    @try {
        if (YPMKeyBool(@"noContentWarning") &&
            [self respondsToSelector:
                NSSelectorFromString(@"confirmAlertDidPressConfirm")]) {
            YPMCallVoid0(self, @"confirmAlertDidPressConfirm");
            return;
        }
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL))orig)(self, _cmd);
}
static id ypm_qualityController(id self, SEL _cmd, id responder) {
    @try {
        if (YPMKeyBool(@"classicQuality")) {
            Class original = NSClassFromString(
                @"YTVideoQualitySwitchOriginalController");
            SEL initSel = NSSelectorFromString(@"initWithParentResponder:");
            if (original && [original instancesRespondToSelector:initSel]) {
                return ((id (*)(id, SEL, id))objc_msgSend)(
                    [original alloc], initSel, responder);
            }
        }
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((id (*)(id, SEL, id))orig)(self, _cmd, responder) : nil;
}
static void ypm_loadWithTransition(id self, SEL _cmd, id transition,
                                   id config) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, id, id))orig)(self, _cmd, transition,
                                                config);
    YPMHandleVideoLoad(self);
}
static void ypm_timeDidChange(id self, SEL _cmd, id video, id time) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, id, id))orig)(self, _cmd, video, time);
    YPMHandleTimeChange(self, video, time);
}
static void ypm_didPressPause(id self, SEL _cmd, id arg) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, arg);
    @try {
        NSString *videoID = YPMString(YPMKVC(self, @"videoID"));
        YPMTrackPlayer(gYPMPlayerVC, videoID);
        if (!YPMKeyBool(@"copyWithTimestamp")) return;
        if (videoID.length != 11) videoID = YPMFreshVideoID();
        if (videoID.length != 11) return;
        NSInteger seconds = (NSInteger)[YPMKVC(self, @"mediaTime")
                                        doubleValue];
        if (seconds < 0) seconds = 0;
        [UIPasteboard generalPasteboard].string = [NSString
            stringWithFormat:@"https://www.youtube.com/watch?v=%@&t=%lds",
                             videoID, (long)seconds];
        YPMToast(@"タイムスタンプ付きリンクをコピーしました");
    } @catch (__unused NSException *e) {}
}
static void ypm_speedmasterLongPress(id self, SEL _cmd, id gesture) {
    @try {
        NSInteger idx = YPMInt(@"speedIndex", 3);
        if (idx == 0) return; // hold-to-speed disabled entirely
        if (idx > 1) {
            id delegate = YPMKVC(self, @"_delegate");
            if (!delegate) delegate = YPMKVC(self, @"delegate");
            UILongPressGestureRecognizer *lp = gesture;
            if ([lp isKindOfClass:[UILongPressGestureRecognizer class]]) {
                if (lp.state == UIGestureRecognizerStateBegan)
                    [[YPMMiscHelper shared] beginSpeedWithDelegate:delegate];
                else if (lp.state == UIGestureRecognizerStateEnded ||
                         lp.state == UIGestureRecognizerStateCancelled ||
                         lp.state == UIGestureRecognizerStateFailed)
                    [[YPMMiscHelper shared] endSpeed];
            }
            return;
        }
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd); // idx == 1: native behaviour
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, gesture);
}
static void ypm_setSeekAnywherePan(id self, SEL _cmd, id recognizer) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, recognizer);
    @try {
        // Custom hold speed needs our own recognizer on the overlay;
        // the native seek-anywhere pan stays installed either way.
        if (YPMInt(@"speedIndex", 3) <= 1) return;
        if (![self isKindOfClass:[UIView class]]) return;
        if (objc_getAssociatedObject(self, kYPMKey_ypmSpeedLP)) return;
        objc_setAssociatedObject(self, kYPMKey_ypmSpeedLP, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
            initWithTarget:[YPMMiscHelper shared]
                    action:@selector(speedLongPress:)];
        lp.minimumPressDuration = 0.3;
        lp.cancelsTouchesInView = NO;
        [(UIView *)self addGestureRecognizer:lp];
    } @catch (__unused NSException *e) {}
}
static void ypm_playlistMiniBarSetFrame(id self, SEL _cmd, CGRect frame) {
    if (YPMKeyBool(@"playlistOldMinibar") && frame.size.height > 0 &&
        frame.size.height < 54.0) {
        frame.size.height = 54.0;
    }
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, CGRect))orig)(self, _cmd, frame);
}
static NSInteger ypm_writingDirectionForLanguage(id self, SEL _cmd, id lang) {
    if (YPMKeyBool(@"disableRTL")) return NSWritingDirectionLeftToRight;
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((NSInteger (*)(id, SEL, id))orig)(self, _cmd, lang)
                : NSWritingDirectionNatural;
}
static NSInteger ypm_defaultWritingDirection(id self, SEL _cmd) {
    if (YPMKeyBool(@"disableRTL")) return NSWritingDirectionLeftToRight;
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((NSInteger (*)(id, SEL))orig)(self, _cmd)
                : NSWritingDirectionNatural;
}
static id ypm_imageURLsInit(id self, SEL _cmd, NSURL *selected,
                            NSURL *updated) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (!orig) return self;
    return ((id (*)(id, SEL, NSURL *, NSURL *))orig)(
        self, _cmd, YPMRewriteAlbumURL(selected),
        YPMRewriteAlbumURL(updated));
}

#pragma mark - Menu item filtering (remove*Menu)

static NSDictionary<NSString *, NSArray<NSString *> *> *YPMMenuTitles(void) {
    static NSDictionary *titles = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        titles = @{
            @"removePlayNext": @[@"次に再生", @"Play next in queue",
                                 @"Play next"],
            @"removeDownloadMenu": @[@"ダウンロード", @"Download",
                                     @"動画をダウンロード"],
            @"removeWatchLaterMenu": @[@"後で見る", @"後で見るに保存",
                                       @"Save to Watch later",
                                       @"Watch later"],
            @"removeSaveToPlaylistMenu": @[@"再生リストに保存",
                                           @"Save to playlist"],
            @"removeShareMenu": @[@"共有", @"Share"],
            @"removeNotInterestedMenu": @[@"興味なし", @"Not interested"],
            @"removeDontRecommendMenu": @[@"このチャンネルをおすすめしない",
                                          @"Don't recommend channel",
                                          @"おすすめしない"],
            @"removeReportMenu": @[@"報告", @"Report"],
        };
    });
    return titles;
}
static BOOL YPMMenuTitleRemoved(NSString *title) {
    if (title.length == 0) return NO;
    NSString *trimmed = [title stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    for (NSString *key in YPMMenuTitles()) {
        if (!YPMKeyBool(key)) continue;
        for (NSString *exact in YPMMenuTitles()[key]) {
            if ([trimmed isEqualToString:exact]) return YES;
        }
        // "Don't recommend" phrasing varies; contains-match only here.
        if ([key isEqualToString:@"removeDontRecommendMenu"] &&
            ([trimmed containsString:@"おすすめしない"] ||
             [trimmed.lowercaseString containsString:@"don't recommend"] ||
             [trimmed.lowercaseString containsString:@"don’t recommend"])) {
            return YES;
        }
    }
    return NO;
}
static void ypm_sheetAddAction(id self, SEL _cmd, id action) {
    @try {
        // Numeric accessibility identifiers used by YouTube's sheet
        // actions (stable across localizations), plus title matching.
        NSString *ident = nil;
        for (NSString *k in @[@"_accessibilityIdentifier",
                              @"accessibilityIdentifier"]) {
            ident = YPMString(YPMKVC(action, k));
            if (ident) break;
        }
        NSDictionary<NSString *, NSString *> *byID = @{
            @"7": @"removeDownloadMenu",
            @"1": @"removeWatchLaterMenu",
            @"3": @"removeSaveToPlaylistMenu",
            @"5": @"removeShareMenu",
            @"12": @"removeNotInterestedMenu",
            @"31": @"removeDontRecommendMenu",
            @"58": @"removeReportMenu",
        };
        NSString *key = ident ? byID[ident] : nil;
        if (key && YPMKeyBool(key)) return;
        NSString *title = nil;
        for (NSString *k in @[@"title", @"_title", @"accessibilityLabel"]) {
            title = YPMString(YPMKVC(action, k));
            if (title) break;
        }
        if (YPMMenuTitleRemoved(title)) return;
        if (YPMKeyBool(@"removePlayNext") &&
            ([title isEqualToString:@"次に再生"] ||
             [title isEqualToString:@"Play next in queue"])) return;
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, action);
}
static BOOL ypm_shouldShowServiceItem(id self, SEL _cmd, id renderer) {
    @try {
        if (YPMKeyBool(@"removePlayNext")) {
            id icon = YPMKVC(renderer, @"icon");
            NSInteger iconType = [YPMKVC(icon, @"iconType") integerValue];
            if (iconType == 251) return NO; // "play next in queue"
        }
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((BOOL (*)(id, SEL, id))orig)(self, _cmd, renderer) : YES;
}
static void ypm_alertAddAction(id self, SEL _cmd, UIAlertAction *action) {
    @try {
        // Action sheets only: never filter buttons out of real alerts
        // (including our own confirmation dialogs).
        if ([self isKindOfClass:[UIAlertController class]] &&
            ((UIAlertController *)self).preferredStyle ==
                UIAlertControllerStyleActionSheet &&
            YPMMenuTitleRemoved(action.title)) {
            return;
        }
    } @catch (__unused NSException *e) {}
    IMP orig = YPMOrigIMP(self, _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, action);
}

#pragma mark - nativeShare

static void ypm_presentViewController(id self, SEL _cmd, id presented,
                                      BOOL animated, id completion) {
    IMP orig = YPMOrigIMP(self, _cmd);
    @try {
        if (YPMKeyBool(@"nativeShare") && presented && orig &&
            ![presented isKindOfClass:[UIActivityViewController class]] &&
            ![presented isKindOfClass:[UIAlertController class]]) {
            NSString *cls = NSStringFromClass([presented class]);
            if ([cls containsString:@"Share"]) {
                NSString *shareURL = nil;
                for (NSString *k in @[@"shareURL", @"shareUrl", @"URL",
                                      @"link"]) {
                    id v = YPMKVC(presented, k);
                    if ([v isKindOfClass:[NSURL class]])
                        shareURL = [(NSURL *)v absoluteString];
                    else shareURL = YPMString(v);
                    if (shareURL.length > 0) break;
                }
                if (!shareURL) {
                    NSString *vid = nil;
                    for (NSString *k in @[@"videoID", @"contentVideoID",
                                          @"videoId"]) {
                        vid = YPMString(YPMKVC(presented, k));
                        if (vid.length == 11) break;
                        vid = nil;
                    }
                    if (!vid) vid = YPMFreshVideoID();
                    if (vid) shareURL = [NSString stringWithFormat:
                        @"https://www.youtube.com/watch?v=%@", vid];
                }
                if (shareURL.length > 0) {
                    UIActivityViewController *activity =
                        [[UIActivityViewController alloc]
                            initWithActivityItems:@[shareURL]
                            applicationActivities:nil];
                    UIPopoverPresentationController *pop =
                        activity.popoverPresentationController;
                    if (pop && [self isKindOfClass:[UIViewController class]]) {
                        UIView *anchor = ((UIViewController *)self).view;
                        pop.sourceView = anchor;
                        pop.sourceRect = CGRectMake(
                            CGRectGetMidX(anchor.bounds),
                            CGRectGetMidY(anchor.bounds), 1, 1);
                    }
                    ((void (*)(id, SEL, id, BOOL, id))orig)(
                        self, _cmd, activity, animated, completion);
                    return;
                }
            }
        }
    } @catch (__unused NSException *e) {}
    if (orig) ((void (*)(id, SEL, id, BOOL, id))orig)(self, _cmd, presented,
                                                       animated, completion);
}

#pragma mark - fixAlbums network rewrite

static id ypm_dataTaskWithURL(id self, SEL _cmd, NSURL *url) {
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((id (*)(id, SEL, NSURL *))orig)(
                      self, _cmd, YPMRewriteAlbumURL(url)) : nil;
}
static id ypm_dataTaskWithURLCompletion(id self, SEL _cmd, NSURL *url,
                                        id completion) {
    IMP orig = YPMOrigIMP(self, _cmd);
    return orig ? ((id (*)(id, SEL, NSURL *, id))orig)(
                      self, _cmd, YPMRewriteAlbumURL(url), completion) : nil;
}
static id ypm_dataTaskWithRequest(id self, SEL _cmd,
                                  NSURLRequest *request) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (!orig) return nil;
    @try {
        NSURL *rewritten = YPMRewriteAlbumURL(request.URL);
        if (rewritten && ![rewritten isEqual:request.URL]) {
            NSMutableURLRequest *copy = [request mutableCopy];
            copy.URL = rewritten;
            request = copy;
        }
    } @catch (__unused NSException *e) {}
    return ((id (*)(id, SEL, NSURLRequest *))orig)(self, _cmd, request);
}
static id ypm_dataTaskWithRequestCompletion(id self, SEL _cmd,
                                            NSURLRequest *request,
                                            id completion) {
    IMP orig = YPMOrigIMP(self, _cmd);
    if (!orig) return nil;
    @try {
        NSURL *rewritten = YPMRewriteAlbumURL(request.URL);
        if (rewritten && ![rewritten isEqual:request.URL]) {
            NSMutableURLRequest *copy = [request mutableCopy];
            copy.URL = rewritten;
            request = copy;
        }
    } @catch (__unused NSException *e) {}
    return ((id (*)(id, SEL, NSURLRequest *, id))orig)(
        self, _cmd, request, completion);
}

#pragma mark - startupAnimation

// 0=none, 1=standard (leave YouTube's launch alone), 2=fade, 3=zoom.
// Runs at most once and only right after install; if install happens
// long after launch the animation is skipped rather than replayed
// mid-session.
static void YPMRunStartupAnimation(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSInteger idx = YPMInt(@"startupAnimation", 1);
        if (idx == 1) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                     (int64_t)(0.35 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            @try {
                UIWindow *window = nil;
                for (UIWindow *w in UIApplication.sharedApplication.windows) {
                    if (!w.hidden && w.rootViewController) {
                        window = w; break;
                    }
                }
                UIView *root = window.rootViewController.view;
                if (!root || window.rootViewController.presentedViewController)
                    return;
                if (idx == 0) {
                    // Hide any splash/launch overlay still on screen.
                    int budget = 800;
                    (void)budget;
                    for (UIView *sub in [window.subviews copy]) {
                        NSString *cls = NSStringFromClass([sub class]);
                        if ([cls containsString:@"Splash"] ||
                            [cls containsString:@"Launch"]) {
                            sub.hidden = YES;
                        }
                    }
                } else if (idx == 2) {
                    root.alpha = 0;
                    [UIView animateWithDuration:0.55
                                     animations:^{ root.alpha = 1; }];
                } else if (idx == 3) {
                    root.transform = CGAffineTransformMakeScale(1.08, 1.08);
                    root.alpha = 0.4;
                    [UIView animateWithDuration:0.55 animations:^{
                        root.transform = CGAffineTransformIdentity;
                        root.alpha = 1;
                    }];
                }
            } @catch (__unused NSException *e) {}
        });
    });
}

#pragma mark - Install

static void YPMInstallOnce(void) {
    YPMEnsureRegistry();

    // --- Config bool getters: forced value while the key is on. ---
    // rule: k=key, v=forced value, def=default when key absent.
    NSArray *getterRules = @[
        @[@"MDXPlaybackRouteButtonController",
          @"isPersistentCastIconEnabled", @"noCast", @NO],
        @[@"YTHeaderView", @"stickyNavHeaderEnabled", @"stickyNavbar", @YES],
        @[@"YTHeaderContentComboView", @"stickyNavHeaderEnabled",
          @"stickyNavbar", @YES],
        @[@"YTColdConfig", @"removeNextPaddleForSingletonVideos",
          @"hidePrevNext", @YES],
        @[@"YTColdConfig", @"removePreviousPaddleForSingletonVideos",
          @"hidePrevNext", @YES],
        @[@"YTColdConfig",
          @"replaceNextPaddleWithFastForwardButtonForSingletonVods",
          @"replacePrevNext", @YES],
        @[@"YTColdConfig",
          @"replacePreviousPaddleWithRewindButtonForSingletonVods",
          @"replacePrevNext", @YES],
        @[@"YTColdConfig", @"videoZoomFreeZoomEnabledGlobalConfig",
          @"noFreeZoom", @NO],
        @[@"YTColdConfig", @"enableHideChipsInTheCommentsHeaderOnScrollIos",
          @"stickSortComments", @NO],
        @[@"YTColdConfig", @"enableChipsInTheCommentsHeaderIos",
          @"hideSortComments", @NO],
        @[@"YTColdConfig",
          @"queueClientGlobalConfigEnableFloatingPlaylistMinibar",
          @"playlistOldMinibar", @NO],
        @[@"YTColdConfig", @"iosUseSystemVolumeControlInFullscreen",
          @"stockVolumeHUD", @YES],
        @[@"YTHotConfig", @"iosUseSystemVolumeControlInFullscreen",
          @"stockVolumeHUD", @YES],
        @[@"YTSettings", @"areHintsDisabled", @"noHints", @YES],
        @[@"YTUserDefaults", @"areHintsDisabled", @"noHints", @YES],
        @[@"YTFullscreenActionsView", @"enabled", @"noFullscreenActions",
          @NO],
        @[@"YTWatchFlowController", @"shouldExitFullScreenOnFinish",
          @"exitFullscreen", @YES],
        @[@"YTWatchViewController", @"shouldExitFullScreenOnFinish",
          @"exitFullscreen", @YES],
        @[@"YTMainAppVideoPlayerOverlayViewController",
          @"allowDoubleTapToSeekGestureRecognizer", @"noDoubleTapToSeek",
          @NO],
    ];
    for (NSArray *r in getterRules) {
        YPMRegisterRule(gYPMBoolGetterRules, r[0], r[1],
                        @{@"k": r[2], @"v": r[3],
                          @"def": @([r[2] isEqualToString:@"stockVolumeHUD"])});
        YPMSwizzle(r[0], r[1], (IMP)ypm_boolGetter, NO);
    }
    // --- Config bool setters. ---
    NSArray *setterRules = @[
        @[@"YTSettings", @"setDisableMDXDeviceDiscovery:", @"noCast", @YES],
        @[@"YTMainAppControlsOverlayView",
          @"setClosedCaptionsOrSubtitlesButtonAvailable:", @"hideSubs", @NO],
        @[@"YTSettings", @"setHintsDisabled:", @"noHints", @YES],
        @[@"YTUserDefaults", @"setHintsDisabled:", @"noHints", @YES],
        @[@"YTFullscreenActionsView", @"setEnabled:",
          @"noFullscreenActions", @NO],
        @[@"YTPlaybackConfig", @"setStartPlayback:", @"disableAutoplay",
          @NO],
        @[@"YTFullscreenEngagementOverlayController",
          @"setRelatedVideosVisible:", @"noRelatedVids", @NO],
    ];
    for (NSArray *r in setterRules) {
        YPMRegisterRule(gYPMBoolSetterRules, r[0], r[1],
                        @{@"k": r[2], @"v": r[3], @"def": @NO});
        YPMSwizzle(r[0], r[1], (IMP)ypm_boolSetter, NO);
    }
    // --- Void methods skipped while the key is on. ---
    NSArray *skip1 = @[
        @[@"MDXPlaybackRouteButtonController", @"updateRouteButton:",
          @"noCast"],
        @[@"YTMySubsFilterHeaderView", @"setChipFilterView:", @"noSubbar"],
        @[@"YTHeaderContentComboView", @"enableSubheaderBarWithView:",
          @"noSubbar"],
        @[@"YTMainAppControlsOverlayView",
          @"setAutoplaySwitchButtonRenderer:", @"hideAutoplay"],
        @[@"YTSearchViewController", @"setSuggestions:", @"noSearchHistory"],
    ];
    for (NSArray *r in skip1) {
        YPMRegisterRule(gYPMSkipRules, r[0], r[1], @{@"k": r[2]});
        YPMSwizzle(r[0], r[1], (IMP)ypm_skipVoid1, NO);
    }
    YPMRegisterRule(gYPMSkipRules, @"MDXPlaybackRouteButtonController",
                    @"updateAllRouteButtons", @{@"k": @"noCast"});
    YPMSwizzle(@"MDXPlaybackRouteButtonController", @"updateAllRouteButtons",
               (IMP)ypm_skipVoid0, NO);

    // --- layoutSubviews sweeps on known containers. ---
    for (NSString *cls in @[@"YTRightNavigationButtons", @"YTHeaderView",
                            @"YTMainAppControlsOverlayView",
                            @"YTMainAppVideoPlayerOverlayView",
                            @"YTInlinePlayerBarContainerView",
                            @"YTChipCloudCell", @"YTEngagementPanelView",
                            @"YTFullscreenActionsView",
                            @"YTHorizontalCardListCell"]) {
        YPMSwizzle(cls, @"layoutSubviews", (IMP)ypm_layoutSubviews, NO);
    }

    // --- Specific hooks. ---
    YPMSwizzle(@"YTSearchViewController", @"viewDidLoad",
               (IMP)ypm_searchViewDidLoad, NO);
    YPMSwizzle(@"YTPersonalizedSuggestionsCacheProvider", @"activeCache",
               (IMP)ypm_activeCache, NO);
    YPMSwizzle(@"YTHeaderContentComboView", @"setFeedHeaderScrollMode:",
               (IMP)ypm_setFeedHeaderScrollMode, NO);
    YPMSwizzle(@"YTMainAppVideoPlayerOverlayView",
               @"setBackgroundVisible:isGradientBackground:",
               (IMP)ypm_setBackgroundVisible, NO);
    YPMSwizzle(@"YTCreatorEndscreenView", @"setHidden:",
               (IMP)ypm_endscreenSetHidden, NO);
    YPMSwizzle(@"YTInlinePlayerBarContainerView", @"setPlayerBarAlpha:",
               (IMP)ypm_setPlayerBarAlpha, NO);
    YPMSwizzle(@"YTInlinePlayerBarContainerView", @"quietProgressBarColor",
               (IMP)ypm_quietProgressBarColor, NO);
    YPMSwizzle(@"YTInlinePlayerBarContainerView", @"setPeekableViewVisible:",
               (IMP)ypm_setPeekableViewVisible, NO);
    YPMSwizzle(@"YTSegmentableInlinePlayerBarView",
               @"setBufferedProgressBarColor:",
               (IMP)ypm_setBufferedProgressBarColor, NO);
    YPMSwizzle(@"YTSegmentableInlinePlayerBarView", @"didMoveToWindow",
               (IMP)ypm_segmentableDidMoveToWindow, NO);
    YPMSwizzle(@"YTHUDMessageView", @"initWithMessage:dismissHandler:",
               (IMP)ypm_hudInit, NO);
    YPMSwizzle(@"YTMainAppControlsOverlayView", @"setOverlayVisible:",
               (IMP)ypm_setOverlayVisible, NO);
    YPMSwizzle(@"YTPlayabilityResolutionUserActionUIController",
               @"showConfirmAlert", (IMP)ypm_showConfirmAlert, NO);
    YPMSwizzle(@"YTVideoQualitySwitchControllerFactory",
               @"videoQualitySwitchControllerWithParentResponder:",
               (IMP)ypm_qualityController, NO);
    YPMSwizzle(@"YTPlayerViewController",
               @"loadWithPlayerTransition:playbackConfig:",
               (IMP)ypm_loadWithTransition, NO);
    YPMSwizzle(@"YTPlayerViewController",
               @"singleVideo:currentVideoTimeDidChange:",
               (IMP)ypm_timeDidChange, NO);
    YPMSwizzle(@"YTPlayerViewController",
               @"potentiallyMutatedSingleVideo:currentVideoTimeDidChange:",
               (IMP)ypm_timeDidChange, NO);
    YPMSwizzle(@"YTMainAppVideoPlayerOverlayViewController",
               @"didPressPause:", (IMP)ypm_didPressPause, NO);
    YPMSwizzle(@"YTSpeedmasterController",
               @"speedmasterDidLongPressWithRecognizer:",
               (IMP)ypm_speedmasterLongPress, NO);
    YPMSwizzle(@"YTMainAppVideoPlayerOverlayView",
               @"setSeekAnywherePanGestureRecognizer:",
               (IMP)ypm_setSeekAnywherePan, NO);
    YPMSwizzle(@"YTPlaylistMiniBarView", @"setFrame:",
               (IMP)ypm_playlistMiniBarSetFrame, NO);
    YPMSwizzle(@"NSParagraphStyle", @"defaultWritingDirectionForLanguage:",
               (IMP)ypm_writingDirectionForLanguage, YES);
    YPMSwizzle(@"NSParagraphStyle", @"_defaultWritingDirection",
               (IMP)ypm_defaultWritingDirection, YES);
    YPMSwizzle(@"YTImageSelectionStrategyImageURLs",
               @"initWithSelectedImageURL:updatedImageURL:",
               (IMP)ypm_imageURLsInit, NO);
    YPMSwizzle(@"YTDefaultSheetController", @"addAction:",
               (IMP)ypm_sheetAddAction, NO);
    YPMSwizzle(@"YTMenuItemVisibilityHandler",
               @"shouldShowServiceItemRenderer:",
               (IMP)ypm_shouldShowServiceItem, NO);
    YPMSwizzle(@"UIAlertController", @"addAction:",
               (IMP)ypm_alertAddAction, NO);
    YPMSwizzle(@"UIViewController",
               @"presentViewController:animated:completion:",
               (IMP)ypm_presentViewController, NO);
    YPMSwizzle(@"NSURLSession", @"dataTaskWithURL:",
               (IMP)ypm_dataTaskWithURL, NO);
    YPMSwizzle(@"NSURLSession", @"dataTaskWithURL:completionHandler:",
               (IMP)ypm_dataTaskWithURLCompletion, NO);
    YPMSwizzle(@"NSURLSession", @"dataTaskWithRequest:",
               (IMP)ypm_dataTaskWithRequest, NO);
    YPMSwizzle(@"NSURLSession", @"dataTaskWithRequest:completionHandler:",
               (IMP)ypm_dataTaskWithRequestCompletion, NO);
}

void YTProMiscInstall(void) {
    @autoreleasepool {
        @try {
            YPMInstallOnce();
            YPMRunStartupAnimation();
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                // Retry for classes that load after the dylib, then
                // keep a light sweep running so late-appearing views
                // (menus, overlays, cells) pick up the settings.
                for (NSNumber *delay in @[@1, @4, @10]) {
                    dispatch_after(dispatch_time(
                        DISPATCH_TIME_NOW,
                        (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                        dispatch_get_main_queue(), ^{
                            YPMInstallOnce();
                            YPMSweepAllWindows();
                        });
                }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                             (int64_t)(2 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    YPMSweepAllWindows();
                    [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES
                        block:^(__unused NSTimer *timer) {
                            YPMSweepAllWindows();
                        }];
                });
            });
        } @catch (__unused NSException *e) {}
    }
}

__attribute__((constructor))
static void YTProMiscConstructor(void) {
    // Idempotent: an explicit YTProMiscInstall() from the tweak entry
    // point afterwards is harmless and retries any missing classes.
    YTProMiscInstall();
}

#pragma mark - Settings spec for the settings UI

static NSDictionary *YPMSwitch(NSString *key, NSString *titleJA) {
    return @{@"key": key, @"titleJA": titleJA, @"type": @"switch"};
}
static NSDictionary *YPMPicker(NSString *key, NSString *titleJA,
                               NSArray<NSString *> *options) {
    return @{@"key": key, @"titleJA": titleJA, @"type": @"picker",
             @"options": options};
}
NSArray *YTProMiscSettingsSpec(void) {
    NSArray<NSString *> *qualityOptions = @[
        @"標準", @"最高画質", @"2160p60", @"2160p", @"1440p60", @"1440p",
        @"1080p60", @"1080p", @"720p60", @"720p", @"480p", @"360p"];
    return @[
        @{@"title": @"ナビゲーション", @"items": @[
            YPMSwitch(@"noCast", @"キャストボタンを隠す"),
            YPMSwitch(@"noNotifsButton", @"通知ボタンを隠す"),
            YPMSwitch(@"noSearchButton", @"検索ボタンを隠す"),
            YPMSwitch(@"noVoiceSearchButton", @"音声検索ボタンを隠す"),
            YPMSwitch(@"stickyNavbar", @"ナビゲーションバーを固定する"),
            YPMSwitch(@"noSubbar", @"サブバー（チップバー）を隠す"),
        ]},
        @{@"title": @"プレイヤー表示", @"items": @[
            YPMSwitch(@"hideAutoplay", @"自動再生スイッチを隠す"),
            YPMSwitch(@"hideSubs", @"字幕ボタンを隠す"),
            YPMSwitch(@"noHUDMsgs", @"HUDメッセージを隠す"),
            YPMSwitch(@"hidePrevNext", @"前へ／次へボタンを隠す"),
            YPMSwitch(@"replacePrevNext",
                      @"前へ／次へを巻き戻し／早送りに置き換える"),
            YPMSwitch(@"noDarkBg", @"オーバーレイの暗い背景を消す"),
            YPMSwitch(@"endScreenCards", @"終了画面カードを隠す"),
            YPMSwitch(@"noFullscreenActions", @"全画面アクションを無効にする"),
            YPMSwitch(@"persistentProgressBar",
                      @"プログレスバーを常時表示する"),
            YPMSwitch(@"stockVolumeHUD", @"iOS標準の音量HUDを使う"),
            YPMSwitch(@"noRelatedVids", @"終了時の関連動画を隠す"),
            YPMSwitch(@"videoEndTime", @"動画の終了時刻を表示する"),
            YPMSwitch(@"24hrFormat", @"終了時刻を24時間表記にする"),
            YPMSwitch(@"redProgressBar", @"プログレスバーを赤くする"),
            YPMSwitch(@"noHints", @"ヒント表示を無効にする"),
        ]},
        @{@"title": @"再生", @"items": @[
            YPMSwitch(@"copyWithTimestamp",
                      @"一時停止時にタイムスタンプ付きリンクをコピー"),
            YPMSwitch(@"disableAutoplay", @"自動再生を無効にする"),
            YPMSwitch(@"disableAutoCaptions", @"字幕の自動表示を無効にする"),
            YPMSwitch(@"autoGenCaps", @"自動生成字幕を優先する"),
            YPMSwitch(@"noContentWarning", @"コンテンツ警告をスキップする"),
            YPMSwitch(@"classicQuality", @"旧式の画質選択を使う"),
            YPMSwitch(@"dontSnapToChapter", @"チャプターに吸着しない"),
            YPMSwitch(@"pauseOnOverlay",
                      @"オーバーレイ表示中は一時停止する"),
            YPMSwitch(@"noFreeZoom", @"フリーズームを無効にする"),
            YPMSwitch(@"autoFullscreen", @"自動で全画面にする"),
            YPMSwitch(@"exitFullscreen", @"再生終了時に全画面を抜ける"),
            YPMSwitch(@"noDoubleTapToSeek",
                      @"ダブルタップシークを無効にする"),
        ]},
        @{@"title": @"メニュー・共有", @"items": @[
            YPMSwitch(@"copyVideoInfo", @"動画情報をコピーできるようにする"),
            YPMSwitch(@"postManager", @"投稿マネージャー（長押し）"),
            YPMSwitch(@"saveProfilePhoto",
                      @"プロフィール画像を保存（長押し）"),
            YPMSwitch(@"commentManager", @"コメントマネージャー（長押し）"),
            YPMSwitch(@"fixAlbums", @"アルバム・アイコン画像を修正する"),
            YPMSwitch(@"nativeShare", @"iOS標準の共有シートを使う"),
            YPMSwitch(@"removePlayNext", @"「次に再生」をメニューから消す"),
            YPMSwitch(@"removeDownloadMenu",
                      @"「ダウンロード」をメニューから消す"),
            YPMSwitch(@"removeWatchLaterMenu",
                      @"「後で見る」をメニューから消す"),
            YPMSwitch(@"removeSaveToPlaylistMenu",
                      @"「再生リストに保存」をメニューから消す"),
            YPMSwitch(@"removeShareMenu", @"「共有」をメニューから消す"),
            YPMSwitch(@"removeNotInterestedMenu",
                      @"「興味なし」をメニューから消す"),
            YPMSwitch(@"removeDontRecommendMenu",
                      @"「おすすめしない」をメニューから消す"),
            YPMSwitch(@"removeReportMenu", @"「報告」をメニューから消す"),
        ]},
        @{@"title": @"フィード・検索・コメント", @"items": @[
            YPMSwitch(@"noContinueWatching", @"「続きを見る」を隠す"),
            YPMSwitch(@"noSearchHistory", @"検索履歴・候補を表示しない"),
            YPMSwitch(@"stickSortComments",
                      @"コメントの並び替えボタンを固定する"),
            YPMSwitch(@"hideSortComments",
                      @"コメントの並び替えボタンを隠す"),
            YPMSwitch(@"playlistOldMinibar",
                      @"旧式の再生リストミニバーを使う"),
            YPMSwitch(@"disableRTL", @"右から左への書字方向を無効にする"),
        ]},
        @{@"title": @"画質・速度・その他", @"items": @[
            YPMPicker(@"cellQualityIndex", @"モバイル通信時の画質",
                      qualityOptions),
            YPMPicker(@"wiFiQualityIndex", @"Wi-Fi接続時の画質",
                      qualityOptions),
            YPMPicker(@"shortsPlaybackIndex", @"ショートの再生方法",
                      @[@"標準", @"ループ再生", @"終わったら次へ",
                        @"自動再生しない"]),
            YPMPicker(@"speedIndex", @"長押し再生速度",
                      @[@"無効", @"標準（2倍）", @"0.25倍", @"0.5倍",
                        @"0.75倍", @"1.0倍", @"1.25倍", @"1.5倍",
                        @"1.75倍", @"2.0倍", @"3.0倍", @"4.0倍", @"5.0倍"]),
            YPMPicker(@"ytlSleepTimerIndex", @"スリープタイマー",
                      @[@"オフ", @"5分", @"10分", @"15分", @"30分", @"45分",
                        @"60分", @"動画の終わり"]),
            YPMPicker(@"startupAnimation", @"起動アニメーション",
                      @[@"なし", @"標準", @"フェード", @"ズーム"]),
            YPMSwitch(@"advancedMode", @"詳細モード"),
        ]},
    ];
}
