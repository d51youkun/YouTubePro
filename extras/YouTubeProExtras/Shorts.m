// Shorts.m — YouTubePro 1.2.0 module: Shorts / tab bar / logo.
//
// Plain Objective-C runtime swizzling only (no CydiaSubstrate / ElleKit),
// ARC, iOS 14+, UIKit/Foundation only. Base app: YouTube 21.24.3.
// Every private class is resolved with NSClassFromString and every hook
// is a no-op when the class/selector is absent, so a base-app update
// degrades features instead of crashing.
//
// Settings live in the com.dvntm.ytlite suite (shared with the user's
// plist defaults). Entry points (called by the integrator):
//   void     YTProShortsInstall(void);
//   NSArray *YTProShortsSettingsSpec(void);
//
// Strategy, in order of preference:
//   1. Targeted setter/visibility hooks on known Shorts classes
//      (skip-the-setter, force-hidden, progress-bar booleans, ...).
//   2. Renderer-level tab filtering (YTPivotBarView setRenderer:).
//   3. A periodic, budgeted view-tree sweep matching class names,
//      accessibility identifiers/labels and button titles (EN + JA).
//      Everything the sweep hides is marked and restored when the
//      corresponding setting is turned back off.

// IMP <-> typed function pointer casts are the standard swizzling idiom.
#if defined(__clang__) && __has_warning("-Wcast-function-type-mismatch")
#pragma clang diagnostic ignored "-Wcast-function-type-mismatch"
#endif

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

#pragma mark - Settings (com.dvntm.ytlite suite)

static NSString *const kYTPSuite = @"com.dvntm.ytlite";

static NSUserDefaults *YTPSDefaults(void) {
    static NSUserDefaults *defaults = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        defaults = [[NSUserDefaults alloc] initWithSuiteName:kYTPSuite];
    });
    return defaults;
}

// Fallbacks used only when the key is absent from the suite. The YES
// set mirrors the user's shipped plist defaults; everything else
// defaults to stock YouTube behaviour.
static BOOL YTPSDefaultForKey(NSString *key) {
    static NSSet<NSString *> *defaultOn = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        defaultOn = [NSSet setWithArray:@[
            @"hideShortsPromoCards", @"shortsNoRemix",
            @"shortsNoSuggestion", @"shortsNoProducts",
            @"keepSubsShorts",
        ]];
    });
    return [defaultOn containsObject:key];
}

static BOOL YTPSBool(NSString *key) {
    @try {
        NSUserDefaults *d = YTPSDefaults();
        if ([d objectForKey:key] != nil) return [d boolForKey:key];
    } @catch (__unused NSException *e) {}
    return YTPSDefaultForKey(key);
}

static void YTPSSetBool(NSString *key, BOOL value) {
    @try {
        NSUserDefaults *d = YTPSDefaults();
        [d setBool:value forKey:key];
        [d synchronize];
    } @catch (__unused NSException *e) {}
}

#pragma mark - Swizzle plumbing

// Registry for the generic IMPs below, keyed by "ClassName|selector".
static NSMutableDictionary<NSString *, NSValue *> *gYTPSOrigIMPs = nil;
static NSMutableDictionary<NSString *, NSString *> *gYTPSHookKeys = nil;
static NSMutableDictionary<NSString *, NSNumber *> *gYTPSBoolOnValues = nil;

static void YTPSRegistryInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gYTPSOrigIMPs = [NSMutableDictionary dictionary];
        gYTPSHookKeys = [NSMutableDictionary dictionary];
        gYTPSBoolOnValues = [NSMutableDictionary dictionary];
    });
}

static NSString *YTPSRegistryKey(Class cls, SEL sel) {
    return [NSString stringWithFormat:@"%@|%@",
            NSStringFromClass(cls), NSStringFromSelector(sel)];
}

// Swizzle one method; returns the original IMP or NULL when absent.
// If the method is inherited, an override is added on cls first so a
// shared superclass implementation is never mutated.
static IMP YTPSSwizzle(Class cls, SEL sel, IMP replacement, BOOL isClassMethod) {
    if (!cls || !sel || !replacement) return NULL;
    @try {
        Class target = isClassMethod ? object_getClass(cls) : cls;
        Method m = isClassMethod ? class_getClassMethod(cls, sel)
                                 : class_getInstanceMethod(cls, sel);
        if (!m) return NULL;
        IMP orig = method_getImplementation(m);
        if (orig == replacement) return orig;
        if (!class_addMethod(target, sel, replacement,
                             method_getTypeEncoding(m))) {
            method_setImplementation(m, replacement);
        }
        return orig;
    } @catch (__unused NSException *e) { return NULL; }
}

// Register + swizzle a hook handled by one of the generic IMPs.
// onValue is only used by the BOOL-returning generic IMP: the value to
// return while the setting is ON (the original runs while it is OFF).
static void YTPSHook(Class cls, SEL sel, IMP replacement,
                     NSString *settingKey, NSNumber *onValue) {
    if (!cls) return;
    YTPSRegistryInit();
    IMP orig = YTPSSwizzle(cls, sel, replacement, NO);
    if (!orig) return;
    NSString *regKey = YTPSRegistryKey(cls, sel);
    gYTPSOrigIMPs[regKey] = [NSValue valueWithPointer:(void *)orig];
    if (settingKey) gYTPSHookKeys[regKey] = settingKey;
    if (onValue) gYTPSBoolOnValues[regKey] = onValue;
}

static IMP YTPSOrigIMP(id self, SEL sel) {
    YTPSRegistryInit();
    for (Class c = object_getClass(self); c; c = class_getSuperclass(c)) {
        NSValue *v = gYTPSOrigIMPs[YTPSRegistryKey(c, sel)];
        if (v) return (IMP)[v pointerValue];
    }
    return NULL;
}

static NSString *YTPSHookSettingKey(id self, SEL sel) {
    YTPSRegistryInit();
    for (Class c = object_getClass(self); c; c = class_getSuperclass(c)) {
        NSString *k = gYTPSHookKeys[YTPSRegistryKey(c, sel)];
        if (k) return k;
    }
    return nil;
}

static NSNumber *YTPSHookOnValue(id self, SEL sel) {
    YTPSRegistryInit();
    for (Class c = object_getClass(self); c; c = class_getSuperclass(c)) {
        NSNumber *v = gYTPSBoolOnValues[YTPSRegistryKey(c, sel)];
        if (v) return v;
    }
    return nil;
}

#pragma mark - Small helpers

static id YTPSValueForKeySafe(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try { return [obj valueForKey:key]; }
    @catch (__unused NSException *e) { return nil; }
}

static id YTPSValueForKeyPathSafe(id obj, NSString *keyPath) {
    if (!obj || !keyPath) return nil;
    @try { return [obj valueForKeyPath:keyPath]; }
    @catch (__unused NSException *e) { return nil; }
}

static BOOL YTPSClassNameContains(id obj, NSArray<NSString *> *needles) {
    if (!obj) return NO;
    NSString *cls = NSStringFromClass([obj class]);
    for (NSString *n in needles) {
        if ([cls containsString:n]) return YES;
    }
    return NO;
}

static UIViewController *YTPSTopViewController(void) {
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

static BOOL YTPSIsShortsViewController(UIViewController *vc) {
    if (!vc) return NO;
    for (UIViewController *c = vc; c; c = c.parentViewController) {
        if (YTPSClassNameContains(c, @[@"YTShortsPlayer", @"YTReelWatch",
                                        @"YTReelPlayer", @"YTShortsWatch"])) {
            return YES;
        }
    }
    return NO;
}

// Associated-object markers so sweep changes are reversible.
static const char kYTPSHiddenByKey = 0;   // NSString: setting key(s), "|"-joined
static const char kYTPSOrigImageKey = 0;  // UIImage: pre-swap logo image
static const char kYTPSOrigTextKey = 0;   // NSString: pre-blank tab label
static const char kYTPSGestureKey = 0;    // NSNumber: gestures installed

static void YTPSMarkHidden(UIView *view, NSString *marker) {
    objc_setAssociatedObject(view, &kYTPSHiddenByKey, marker,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.hidden = YES;
    view.userInteractionEnabled = NO;
}

static void YTPSUnmarkHidden(UIView *view) {
    objc_setAssociatedObject(view, &kYTPSHiddenByKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.hidden = NO;
    view.userInteractionEnabled = YES;
}

// A marker stays active while any of its keys is ON. The Shorts shelf
// is special: keepSubsShorts rescues it inside the subscriptions tab.
static BOOL YTPSMarkerActive(NSString *marker, BOOL inSubscriptions) {
    if (!marker) return NO;
    for (NSString *key in [marker componentsSeparatedByString:@"|"]) {
        if ([key isEqualToString:@"shortsOnlyMode"]) {
            if (YTPSBool(key)) return YES;
            continue;
        }
        if ([key isEqualToString:@"hideShorts"]) {
            if (YTPSBool(key) &&
                !(inSubscriptions && YTPSBool(@"keepSubsShorts"))) return YES;
            continue;
        }
        if ([key isEqualToString:@"reExplore"]) {
            if (YTPSBool(key) && !YTPSBool(@"shortsOnlyMode")) return YES;
            continue;
        }
        if (YTPSBool(key)) return YES;
    }
    return NO;
}

#pragma mark - Logo images (generated at runtime, no bundled assets)

// Effective logo style: 0 standard, 1 Premium-style, 2 YouTubePro.
// noYTLogo hides instead; premiumYTLogo forces style 1.
static NSInteger YTPSEffectiveLogoStyle(void) {
    if (YTPSBool(@"premiumYTLogo")) return 1;
    NSInteger idx = 0;
    @try { idx = [YTPSDefaults() integerForKey:@"logoIndex"]; }
    @catch (__unused NSException *e) {}
    return MIN(MAX(idx, 0), 2);
}

static UIImage *YTPSGeneratedLogo(NSInteger style, BOOL dark) {
    static NSMutableDictionary<NSString *, UIImage *> *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSString *cacheKey = [NSString stringWithFormat:@"%ld-%d",
                          (long)style, (int)dark];
    UIImage *cached = cache[cacheKey];
    if (cached) return cached;

    UIImage *image = nil;
    @try {
        NSString *mainText = @"YouTube";
        NSString *tailText = (style == 1) ? @"Premium" : @"Pro";
        UIFont *mainFont = [UIFont systemFontOfSize:19
                                             weight:UIFontWeightBold];
        UIFont *tailFont = [UIFont systemFontOfSize:19
            weight:(style == 1) ? UIFontWeightRegular : UIFontWeightBold];
        UIColor *textColor = dark ? UIColor.whiteColor : UIColor.blackColor;
        UIColor *tailColor = (style == 1) ? textColor
                                          : UIColor.systemRedColor;
        NSDictionary *mainAttrs = @{NSFontAttributeName: mainFont,
                                    NSForegroundColorAttributeName: textColor,
                                    NSKernAttributeName: @(-0.5)};
        NSDictionary *tailAttrs = @{NSFontAttributeName: tailFont,
                                    NSForegroundColorAttributeName: tailColor,
                                    NSKernAttributeName: @(-0.5)};
        CGFloat mainW = [mainText sizeWithAttributes:mainAttrs].width;
        CGFloat tailW = [tailText sizeWithAttributes:tailAttrs].width;
        CGFloat badgeW = 34, badgeH = 24, gap = 6, height = 28;
        CGFloat width = badgeW + gap + mainW + 3 + tailW + 2;
        CGSize size = CGSizeMake(ceil(width), height);

        UIGraphicsImageRendererFormat *format =
            [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 3.0;
        format.opaque = NO;
        UIGraphicsImageRenderer *renderer =
            [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
        image = [renderer imageWithActions:
            ^(UIGraphicsImageRendererContext *ctx) {
            // Red rounded-rect play badge with a white triangle.
            CGRect badge = CGRectMake(0, (height - badgeH) / 2, badgeW, badgeH);
            UIBezierPath *badgePath =
                [UIBezierPath bezierPathWithRoundedRect:badge cornerRadius:6];
            [UIColor.systemRedColor setFill];
            [badgePath fill];
            UIBezierPath *triangle = [UIBezierPath bezierPath];
            CGFloat cx = badgeW / 2, cy = height / 2;
            [triangle moveToPoint:CGPointMake(cx - 4.5, cy - 6)];
            [triangle addLineToPoint:CGPointMake(cx - 4.5, cy + 6)];
            [triangle addLineToPoint:CGPointMake(cx + 6, cy)];
            [triangle closePath];
            [UIColor.whiteColor setFill];
            [triangle fill];
            // Wordmark.
            CGFloat textY = (height - mainFont.lineHeight) / 2;
            [mainText drawAtPoint:CGPointMake(badgeW + gap, textY)
                   withAttributes:mainAttrs];
            [tailText drawAtPoint:CGPointMake(badgeW + gap + mainW + 3, textY)
                   withAttributes:tailAttrs];
            (void)ctx;
        }];
    } @catch (__unused NSException *e) { image = nil; }
    if (image) cache[cacheKey] = image;
    return image;
}

static BOOL YTPSIsGeneratedLogo(UIImage *image) {
    if (!image) return NO;
    for (NSInteger style = 1; style <= 2; style++) {
        for (int dark = 0; dark <= 1; dark++) {
            if (YTPSGeneratedLogo(style, dark == 1) == image) return YES;
        }
    }
    return NO;
}

// Does this image look like the stock YouTube / Premium wordmark?
static BOOL YTPSImageLooksLikeLogo(UIImage *image) {
    if (!image || YTPSIsGeneratedLogo(image)) return NO;
    @try {
        NSString *desc = [image description].lowercaseString;
        return [desc containsString:@"youtube_logo"] ||
               [desc containsString:@"youtube_premium_logo"] ||
               [desc containsString:@"yt_logo"] ||
               [desc containsString:@"logo_youtube"];
    } @catch (__unused NSException *e) { return NO; }
}

static BOOL YTPSViewLooksLikeLogo(UIImageView *view) {
    if (![view isKindOfClass:[UIImageView class]]) return NO;
    if (YTPSImageLooksLikeLogo(view.image)) return YES;
    if (YTPSClassNameContains(view, @[@"Logo"])) return YES;
    NSString *label = view.accessibilityLabel;
    if (label && ([label isEqualToString:@"YouTube"] ||
                  [label isEqualToString:@"YouTube Premium"])) return YES;
    NSString *ident = view.accessibilityIdentifier.lowercaseString;
    return ident && [ident containsString:@"logo"];
}

static BOOL YTPSViewIsDark(UIView *view, UIImage *image) {
    @try {
        if (view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark)
            return YES;
        NSString *desc = [image description].lowercaseString;
        return [desc containsString:@"dark"] || [desc containsString:@"white"];
    } @catch (__unused NSException *e) { return NO; }
}

// Apply the current logo setting to one image view (sweep + setImage:).
static void YTPSApplyLogoToView(UIImageView *view, UIImage *incoming) {
    @try {
        UIImage *original =
            objc_getAssociatedObject(view, &kYTPSOrigImageKey);
        if (YTPSBool(@"noYTLogo")) {
            if (!original && incoming && !YTPSIsGeneratedLogo(incoming)) {
                objc_setAssociatedObject(view, &kYTPSOrigImageKey, incoming,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            YTPSMarkHidden(view, @"noYTLogo");
            return;
        }
        NSString *marker = objc_getAssociatedObject(view, &kYTPSHiddenByKey);
        if ([marker isEqualToString:@"noYTLogo"]) YTPSUnmarkHidden(view);

        NSInteger style = YTPSEffectiveLogoStyle();
        if (style == 0) {
            // Restore the stock image if we swapped it earlier.
            if (original && view.image != original) {
                view.image = original;
                objc_setAssociatedObject(view, &kYTPSOrigImageKey, nil,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            return;
        }
        UIImage *base = original ?: incoming ?: view.image;
        UIImage *generated = YTPSGeneratedLogo(style,
                                               YTPSViewIsDark(view, base));
        if (!generated) return;
        if (!original && base && !YTPSIsGeneratedLogo(base)) {
            objc_setAssociatedObject(view, &kYTPSOrigImageKey, base,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (view.image != generated) {
            view.contentMode = UIViewContentModeScaleAspectFit;
            view.image = generated;
        }
    } @catch (__unused NSException *e) {}
}

static void (*orig_ytps_setImage)(id, SEL, UIImage *);
static void ytps_setImage(id self, SEL _cmd, UIImage *image) {
    @try {
        BOOL logoWork = YTPSBool(@"noYTLogo") ||
                        YTPSEffectiveLogoStyle() != 0;
        CGSize imageSize = image ? image.size : CGSizeZero;
        if (logoWork && image && !YTPSIsGeneratedLogo(image) &&
            imageSize.height > 0 && imageSize.height <= 60 &&
            imageSize.width >= 40 && imageSize.width <= 320 &&
            !YTPSClassNameContains(self, @[@"Shorts", @"Reel"]) &&
            (YTPSImageLooksLikeLogo(image) ||
             YTPSClassNameContains(self, @[@"Logo"]))) {
            if (orig_ytps_setImage) orig_ytps_setImage(self, _cmd, image);
            YTPSApplyLogoToView((UIImageView *)self, image);
            return;
        }
    } @catch (__unused NSException *e) {}
    if (orig_ytps_setImage) orig_ytps_setImage(self, _cmd, image);
}

// YTHeaderView: noYTLogo also clears the custom title view / title.
static void (*orig_ytps_setCustomTitleView)(id, SEL, UIView *);
static void ytps_setCustomTitleView(id self, SEL _cmd, UIView *view) {
    if (YTPSBool(@"noYTLogo")) return;
    if (orig_ytps_setCustomTitleView)
        orig_ytps_setCustomTitleView(self, _cmd, view);
}
static void (*orig_ytps_setHeaderTitle)(id, SEL, NSString *);
static void ytps_setHeaderTitle(id self, SEL _cmd, NSString *title) {
    if (orig_ytps_setHeaderTitle) {
        orig_ytps_setHeaderTitle(self, _cmd,
                                 YTPSBool(@"noYTLogo") ? @"" : title);
    }
}

#pragma mark - Generic hook IMPs

// - (void)setX:(id)arg  — skipped entirely while the setting is ON.
static void ytps_skipSetter(id self, SEL _cmd, id arg) {
    NSString *key = YTPSHookSettingKey(self, _cmd);
    // shortsNoRemix / shortsNoAudioButton are aliases of the hide* keys
    // at this layer (the sweep honours both spellings directly).
    if (key && (YTPSBool(key) ||
                ([key isEqualToString:@"hideShortsRemix"] &&
                 YTPSBool(@"shortsNoRemix")) ||
                ([key isEqualToString:@"hideShortsAudioTrack"] &&
                 YTPSBool(@"shortsNoAudioButton")))) return;
    void (*orig)(id, SEL, id) = (void (*)(id, SEL, id))YTPSOrigIMP(self, _cmd);
    if (orig) orig(self, _cmd, arg);
}

// - (BOOL)flag  — forced value while ON, original behaviour while OFF.
static BOOL ytps_boolHook(id self, SEL _cmd) {
    NSString *key = YTPSHookSettingKey(self, _cmd);
    NSNumber *onValue = YTPSHookOnValue(self, _cmd);
    if (key && onValue && YTPSBool(key)) return onValue.boolValue;
    BOOL (*orig)(id, SEL) = (BOOL (*)(id, SEL))YTPSOrigIMP(self, _cmd);
    return orig ? orig(self, _cmd) : NO;
}

// - (void)setVisible:(BOOL)v animated:(BOOL)a — forced hidden while ON.
static void ytps_visibleAnimated(id self, SEL _cmd, BOOL visible, BOOL animated) {
    NSString *key = YTPSHookSettingKey(self, _cmd);
    if (key && YTPSBool(key)) visible = NO;
    void (*orig)(id, SEL, BOOL, BOOL) =
        (void (*)(id, SEL, BOOL, BOOL))YTPSOrigIMP(self, _cmd);
    if (orig) orig(self, _cmd, visible, animated);
}

// YTShortsStartupCoordinator evaluateResumeToShorts: resumeShorts ON
// means "do not resume into Shorts at startup" (nil = no resume).
static id ytps_evaluateResumeToShorts(id self, SEL _cmd) {
    if (YTPSBool(@"resumeShorts")) return nil;
    id (*orig)(id, SEL) = (id (*)(id, SEL))YTPSOrigIMP(self, _cmd);
    return orig ? orig(self, _cmd) : nil;
}

// YTIElementRenderer elementData: drop Shorts shelf elements from the
// feed model. Skipped when keepSubsShorts is ON because this layer has
// no tab context; the view sweep then handles it per-tab instead.
static NSData *(*orig_ytps_elementData)(id, SEL);
static NSData *ytps_elementData(id self, SEL _cmd) {
    @try {
        if (YTPSBool(@"hideShorts") && !YTPSBool(@"keepSubsShorts")) {
            NSString *desc = [self description];
            if (desc && ![desc containsString:@"history"] &&
                ([desc containsString:@"shorts_shelf.eml"] ||
                 [desc containsString:@"shorts_video_cell.eml"] ||
                 [desc containsString:@"eml.shorts-shelf"] ||
                 [desc containsString:@"eml.shorts-grid"] ||
                 [desc containsString:@"6Shorts"])) {
                return nil;
            }
        }
    } @catch (__unused NSException *e) {}
    return orig_ytps_elementData ? orig_ytps_elementData(self, _cmd) : nil;
}

// YTPivotBarIndicatorView colours: clear while removeIndicators is ON.
static void (*orig_ytps_setFillColor)(id, SEL, id);
static void ytps_setFillColor(id self, SEL _cmd, id color) {
    if (orig_ytps_setFillColor) {
        orig_ytps_setFillColor(self, _cmd,
            YTPSBool(@"removeIndicators") ? (id)UIColor.clearColor : color);
    }
}
static void (*orig_ytps_setBorderColor)(id, SEL, id);
static void ytps_setBorderColor(id self, SEL _cmd, id color) {
    if (orig_ytps_setBorderColor) {
        orig_ytps_setBorderColor(self, _cmd,
            YTPSBool(@"removeIndicators") ? (id)UIColor.clearColor : color);
    }
}

#pragma mark - Tab bar (pivot bar) renderer filtering

static NSString *YTPSPivotIdentifierOfItem(id item) {
    @try {
        for (NSString *rendererKey in @[@"pivotBarItemRenderer",
                                        @"pivotBarIconOnlyItemRenderer"]) {
            id renderer = YTPSValueForKeySafe(item, rendererKey);
            id ident = YTPSValueForKeySafe(renderer, @"pivotIdentifier");
            if ([ident isKindOfClass:[NSString class]] &&
                [ident length] > 0) return ident;
        }
        id ident = YTPSValueForKeySafe(item, @"pivotIdentifier");
        if ([ident isKindOfClass:[NSString class]]) return ident;
    } @catch (__unused NSException *e) {}
    return nil;
}

static id YTPSMakeExploreTabItem(void) {
    @try {
        NSString *browseID = @"FEexplore";
        Class requestCls = NSClassFromString(@"YTIBrowseRequest");
        if (requestCls &&
            [requestCls respondsToSelector:@selector(browseIDForExploreTab)]) {
            id bid = ((id (*)(id, SEL))objc_msgSend)(
                requestCls, @selector(browseIDForExploreTab));
            if ([bid isKindOfClass:[NSString class]] && [bid length] > 0)
                browseID = bid;
        }
        Class rendererCls = NSClassFromString(@"YTIPivotBarRenderer");
        SEL sel = @selector(pivotSupportedRenderersWithBrowseId:title:iconType:);
        if (rendererCls && [rendererCls respondsToSelector:sel]) {
            return ((id (*)(id, SEL, NSString *, NSString *, NSInteger))objc_msgSend)(
                rendererCls, sel, browseID, @"Explore", 292);
        }
    } @catch (__unused NSException *e) {}
    return nil;
}

// Identifiers that must not appear, honouring shortsOnlyMode precedence
// (it wins over removeShorts / reExplore without mutating settings).
static NSSet<NSString *> *YTPSRemovedTabIdentifiers(void) {
    NSMutableSet<NSString *> *removed = [NSMutableSet set];
    BOOL shortsOnly = YTPSBool(@"shortsOnlyMode");
    if ((YTPSBool(@"removeShorts") || YTPSBool(@"reExplore")) && !shortsOnly)
        [removed addObject:@"FEshorts"];
    if (YTPSBool(@"removeSubscriptions"))
        [removed addObject:@"FEsubscriptions"];
    if (YTPSBool(@"removeUploads"))
        [removed addObject:@"FEuploads"];
    if (YTPSBool(@"removeLibrary"))
        [removed addObject:@"FElibrary"];
    return removed;
}

static NSArray<NSString *> *YTPSActiveTabs(void) {
    @try {
        id tabs = [YTPSDefaults() objectForKey:@"activeTabs"];
        if (![tabs isKindOfClass:[NSArray class]]) return nil;
        NSMutableArray<NSString *> *result = [NSMutableArray array];
        for (id t in (NSArray *)tabs) {
            if ([t isKindOfClass:[NSString class]] && [t length] > 0 &&
                ![result containsObject:t]) {
                [result addObject:t];
            }
        }
        return result.count > 0 ? result : nil;
    } @catch (__unused NSException *e) { return nil; }
}

static void (*orig_ytps_setPivotRenderer)(id, SEL, id);
static void ytps_setPivotRenderer(id self, SEL _cmd, id renderer) {
    @try {
        id itemsObj = YTPSValueForKeySafe(renderer, @"itemsArray");
        if ([itemsObj isKindOfClass:[NSArray class]]) {
            NSMutableArray *items = [itemsObj isKindOfClass:[NSMutableArray class]]
                ? (NSMutableArray *)itemsObj
                : [itemsObj mutableCopy];
            NSSet<NSString *> *removed = YTPSRemovedTabIdentifiers();
            NSArray<NSString *> *activeTabs = YTPSActiveTabs();
            BOOL wantExplore = YTPSBool(@"reExplore") || YTPSBool(@"addExplore");

            // activeTabs is an allowlist + order, with two safety
            // exceptions: Home is never dropped, and an explicitly
            // requested Explore / Shorts-only tab stays allowed.
            NSMutableSet<NSString *> *allowed = nil;
            if (activeTabs) {
                allowed = [NSMutableSet setWithArray:activeTabs];
                [allowed addObject:@"FEwhat_to_watch"];
                if (wantExplore) [allowed addObject:@"FEexplore"];
                if (YTPSBool(@"shortsOnlyMode")) [allowed addObject:@"FEshorts"];
            }

            NSMutableArray *kept = [NSMutableArray array];
            BOOL hasExplore = NO;
            for (id item in items) {
                NSString *ident = YTPSPivotIdentifierOfItem(item);
                if ([ident isEqualToString:@"FEexplore"]) hasExplore = YES;
                if (ident && [removed containsObject:ident]) continue;
                if (allowed && ident && ![allowed containsObject:ident])
                    continue;
                [kept addObject:item];
            }
            if (wantExplore && !hasExplore) {
                id explore = YTPSMakeExploreTabItem();
                if (explore) {
                    [kept insertObject:explore
                               atIndex:MIN((NSUInteger)1, kept.count)];
                }
            }
            // Reorder to match activeTabs; unlisted items keep their
            // relative order at the end. Never empty the bar.
            if (activeTabs && kept.count > 1) {
                NSMutableArray *ordered = [NSMutableArray array];
                for (NSString *ident in activeTabs) {
                    for (id item in kept) {
                        if ([YTPSPivotIdentifierOfItem(item)
                                isEqualToString:ident] &&
                            ![ordered containsObject:item]) {
                            [ordered addObject:item];
                        }
                    }
                }
                for (id item in kept) {
                    if (![ordered containsObject:item]) [ordered addObject:item];
                }
                kept = ordered;
            }
            if (kept.count > 0) {
                if (items == itemsObj) {
                    [items removeAllObjects];
                    [items addObjectsFromArray:kept];
                } else {
                    @try { [renderer setValue:[kept copy] forKey:@"itemsArray"]; }
                    @catch (__unused NSException *e) {}
                }
            }
        }
    } @catch (__unused NSException *e) {}
    if (orig_ytps_setPivotRenderer)
        orig_ytps_setPivotRenderer(self, _cmd, renderer);
}

#pragma mark - Shorts playback behaviours

static __weak UIViewController *gYTPSShortsVC = nil;
static NSString *gYTPSCurrentTabID = nil;

static UIView *YTPSFindPivotBar(UIView *root, int depth) {
    if (!root || depth > 14) return nil;
    if (YTPSClassNameContains(root, @[@"YTPivotBarView"])) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = YTPSFindPivotBar(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

static void YTPSSetPivotBarHidden(BOOL hidden) {
    @try {
        for (UIWindow *window in UIApplication.sharedApplication.windows) {
            if (window.hidden) continue;
            UIView *bar = YTPSFindPivotBar(window, 0);
            if (!bar) continue;
            if (hidden) {
                YTPSMarkHidden(bar, @"shortsOnlyMode");
            } else {
                NSString *marker =
                    objc_getAssociatedObject(bar, &kYTPSHiddenByKey);
                if ([marker isEqualToString:@"shortsOnlyMode"])
                    YTPSUnmarkHidden(bar);
            }
        }
        // Also ask the app controller, when it exposes the selector.
        UIViewController *root = YTPSTopViewController();
        for (UIViewController *c = root; c; c = c.parentViewController) {
            SEL sel = hidden ? @selector(hidePivotBar)
                             : @selector(showPivotBar);
            if ([c respondsToSelector:sel] &&
                YTPSClassNameContains(c, @[@"YTAppViewController",
                                            @"YTPivotBarViewController"])) {
                ((void (*)(id, SEL))objc_msgSend)(c, sel);
            }
        }
    } @catch (__unused NSException *e) {}
}

static void YTPSSelectShortsTab(void) {
    @try {
        UIViewController *top = YTPSTopViewController();
        NSMutableArray<UIViewController *> *queue =
            [NSMutableArray arrayWithObject:top ?: (id)NSNull.null];
        while (queue.count > 0) {
            UIViewController *vc = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if (![vc isKindOfClass:[UIViewController class]]) continue;
            SEL sel = @selector(selectItemWithPivotIdentifier:);
            if ([vc respondsToSelector:sel] &&
                YTPSClassNameContains(vc, @[@"PivotBar"])) {
                ((void (*)(id, SEL, NSString *))objc_msgSend)(
                    vc, sel, @"FEshorts");
                return;
            }
            [queue addObjectsFromArray:vc.childViewControllers ?: @[]];
            if (vc.presentedViewController)
                [queue addObject:vc.presentedViewController];
        }
    } @catch (__unused NSException *e) {}
}

static void YTPSSetOverlayAlpha(UIView *root, CGFloat alpha, int depth) {
    if (!root || depth > 12) return;
    if (YTPSClassNameContains(root, @[@"PlaybackOverlay",
                                       @"ReelWatchPlaybackOverlay"])) {
        [UIView animateWithDuration:0.25 animations:^{
            root.alpha = alpha;
        }];
        return;
    }
    for (UIView *sub in root.subviews)
        YTPSSetOverlayAlpha(sub, alpha, depth + 1);
}

static void YTPSApplyPinch(UIView *shortsView, CGFloat scale) {
    @try {
        if (scale > 1.05) {
            // Pinch out: clean full-screen (overlay + tab bar away).
            if (shortsView) YTPSSetOverlayAlpha(shortsView, 0, 0);
            if (!YTPSBool(@"shortsOnlyMode")) YTPSSetPivotBarHidden(YES);
        } else if (scale < 0.95) {
            if (shortsView) YTPSSetOverlayAlpha(shortsView, 1, 0);
            if (!YTPSBool(@"shortsOnlyMode")) YTPSSetPivotBarHidden(NO);
        }
    } @catch (__unused NSException *e) {}
}

@interface YTPSGestureTarget : NSObject
+ (instancetype)shared;
- (void)ytpsPinch:(UIPinchGestureRecognizer *)gesture;
- (void)ytpsTwoFingerLongPress:(UILongPressGestureRecognizer *)gesture;
@end

@implementation YTPSGestureTarget
+ (instancetype)shared {
    static YTPSGestureTarget *shared = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[YTPSGestureTarget alloc] init]; });
    return shared;
}
- (void)ytpsPinch:(UIPinchGestureRecognizer *)gesture {
    if (!YTPSBool(@"pinchToFullscreenShorts")) return;
    if (gesture.state == UIGestureRecognizerStateChanged ||
        gesture.state == UIGestureRecognizerStateEnded) {
        YTPSApplyPinch(gesture.view, gesture.scale);
    }
}
- (void)ytpsTwoFingerLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    if (!YTPSBool(@"shortsOnlyMode")) return;
    YTPSSetBool(@"shortsOnlyMode", NO);
    YTPSSetPivotBarHidden(NO);
    @try {
        UIViewController *top = YTPSTopViewController();
        if (!top || top.presentedViewController) return;
        UIAlertController *alert = [UIAlertController
            alertControllerWithTitle:@"YouTubePro"
                             message:@"ショートのみモードをオフにしました。"
                      preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK"
                                                  style:UIAlertActionStyleDefault
                                                handler:nil]];
        [top presentViewController:alert animated:YES completion:nil];
    } @catch (__unused NSException *e) {}
}
@end

static void YTPSInstallShortsGestures(UIView *view) {
    if (!view) return;
    @try {
        if (objc_getAssociatedObject(view, &kYTPSGestureKey)) return;
        objc_setAssociatedObject(view, &kYTPSGestureKey, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc]
            initWithTarget:[YTPSGestureTarget shared]
                    action:@selector(ytpsPinch:)];
        pinch.cancelsTouchesInView = NO;
        [view addGestureRecognizer:pinch];
        UILongPressGestureRecognizer *longPress =
            [[UILongPressGestureRecognizer alloc]
                initWithTarget:[YTPSGestureTarget shared]
                        action:@selector(ytpsTwoFingerLongPress:)];
        longPress.numberOfTouchesRequired = 2;
        longPress.minimumPressDuration = 0.5;
        longPress.cancelsTouchesInView = NO;
        [view addGestureRecognizer:longPress];
    } @catch (__unused NSException *e) {}
}

// autoSkipShorts: at the natural end of a Short, advance to the next
// one instead of looping. Debounced so it fires once per video.
static NSDate *gYTPSLastAdvance = nil;
static void YTPSMaybeAdvanceShorts(UIViewController *playerVC,
                                   id video, id time) {
    if (!YTPSBool(@"autoSkipShorts")) return;
    @try {
        UIViewController *parent = playerVC.parentViewController;
        if (!YTPSIsShortsViewController(parent ?: playerVC)) return;
        NSNumber *current = YTPSValueForKeySafe(time, @"time");
        if (![current isKindOfClass:[NSNumber class]])
            current = [time isKindOfClass:[NSNumber class]] ? time : nil;
        NSNumber *total = YTPSValueForKeySafe(video, @"totalMediaTime");
        if (![total isKindOfClass:[NSNumber class]])
            total = YTPSValueForKeySafe(video, @"duration");
        if (!current || !total || total.doubleValue <= 0) return;
        if (current.doubleValue < total.doubleValue - 0.35) return;
        if (gYTPSLastAdvance &&
            [[NSDate date] timeIntervalSinceDate:gYTPSLastAdvance] < 2.0)
            return;
        gYTPSLastAdvance = [NSDate date];
        UIViewController *shortsVC = parent ?: playerVC;
        for (NSString *selName in
             @[@"reelContentViewRequestsAdvanceToNextVideo:",
               @"advanceToNextVideo", @"scrollToNextVideo", @"nextVideo"]) {
            SEL sel = NSSelectorFromString(selName);
            if (![shortsVC respondsToSelector:sel]) continue;
            if ([selName hasSuffix:@":"]) {
                ((void (*)(id, SEL, id))objc_msgSend)(shortsVC, sel, nil);
            } else {
                ((void (*)(id, SEL))objc_msgSend)(shortsVC, sel);
            }
            return;
        }
    } @catch (__unused NSException *e) {}
}

static void (*orig_ytps_timeChangedA)(id, SEL, id, id);
static void ytps_timeChangedA(id self, SEL _cmd, id video, id time) {
    if (orig_ytps_timeChangedA) orig_ytps_timeChangedA(self, _cmd, video, time);
    YTPSMaybeAdvanceShorts((UIViewController *)self, video, time);
}
static void (*orig_ytps_timeChangedB)(id, SEL, id, id);
static void ytps_timeChangedB(id self, SEL _cmd, id video, id time) {
    if (orig_ytps_timeChangedB) orig_ytps_timeChangedB(self, _cmd, video, time);
    YTPSMaybeAdvanceShorts((UIViewController *)self, video, time);
}

// shortsToRegular: reopen the Short in the regular watch player.
// Once per video ID per minute, so it can never loop.
static NSMutableDictionary<NSString *, NSDate *> *gYTPSRedirected = nil;
static void YTPSMaybeRedirectToRegular(UIViewController *playerVC) {
    if (!YTPSBool(@"shortsToRegular")) return;
    @try {
        if (!YTPSIsShortsViewController(playerVC.parentViewController))
            return;
        id vid = YTPSValueForKeySafe(playerVC, @"contentVideoID");
        if (![vid isKindOfClass:[NSString class]] ||
            [(NSString *)vid length] != 11) return;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            gYTPSRedirected = [NSMutableDictionary dictionary];
        });
        NSDate *last = gYTPSRedirected[vid];
        if (last && [[NSDate date] timeIntervalSinceDate:last] < 60.0) return;
        gYTPSRedirected[vid] = [NSDate date];
        NSURL *url = [NSURL URLWithString:
            [NSString stringWithFormat:@"vnd.youtube://%@", vid]];
        if (url && [UIApplication.sharedApplication canOpenURL:url]) {
            [UIApplication.sharedApplication openURL:url options:@{}
                                   completionHandler:nil];
        }
    } @catch (__unused NSException *e) {}
}

static void (*orig_ytps_loadTransition)(id, SEL, id, id);
static void ytps_loadTransition(id self, SEL _cmd, id transition, id config) {
    if (orig_ytps_loadTransition)
        orig_ytps_loadTransition(self, _cmd, transition, config);
    __weak UIViewController *weakVC = (UIViewController *)self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(0.75 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (weakVC) YTPSMaybeRedirectToRegular(weakVC);
    });
}

// YTPlayerView didPinch: (when present) drives the same fullscreen
// behaviour as our own pinch recognizer on the Shorts view.
static void (*orig_ytps_didPinch)(id, SEL, UIPinchGestureRecognizer *);
static void ytps_didPinch(id self, SEL _cmd, UIPinchGestureRecognizer *gesture) {
    if (orig_ytps_didPinch) orig_ytps_didPinch(self, _cmd, gesture);
    @try {
        if (!YTPSBool(@"pinchToFullscreenShorts")) return;
        if (!YTPSIsShortsViewController(YTPSTopViewController()) &&
            !gYTPSShortsVC) return;
        YTPSApplyPinch(gYTPSShortsVC.view ?: (UIView *)self, gesture.scale);
    } @catch (__unused NSException *e) {}
}

static void YTPSSweepSoon(void);  // defined with the sweep below

static void ytps_shortsViewDidAppear(id self, SEL _cmd, BOOL animated) {
    void (*orig)(id, SEL, BOOL) =
        (void (*)(id, SEL, BOOL))YTPSOrigIMP(self, _cmd);
    if (orig) orig(self, _cmd, animated);
    @try {
        UIViewController *vc = (UIViewController *)self;
        gYTPSShortsVC = vc;
        YTPSInstallShortsGestures(vc.view);
        if (YTPSBool(@"shortsOnlyMode")) YTPSSetPivotBarHidden(YES);
        YTPSSweepSoon();
    } @catch (__unused NSException *e) {}
}

static void (*orig_ytps_pivotViewDidAppear)(id, SEL, BOOL);
static void ytps_pivotViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_ytps_pivotViewDidAppear)
        orig_ytps_pivotViewDidAppear(self, _cmd, animated);
    @try {
        if (YTPSBool(@"shortsOnlyMode")) {
            YTPSSelectShortsTab();
            YTPSSetPivotBarHidden(YES);
        }
        YTPSSweepSoon();
    } @catch (__unused NSException *e) {}
}

#pragma mark - View-tree sweep (fallback / complement to the hooks)

static NSString *YTPSHaystack(UIView *view) {
    NSMutableString *s = [NSMutableString stringWithFormat:@"|%@|",
                          NSStringFromClass([view class])];
    if (view.accessibilityIdentifier)
        [s appendFormat:@"%@|", view.accessibilityIdentifier];
    if (view.accessibilityLabel)
        [s appendFormat:@"%@|", view.accessibilityLabel];
    if ([view isKindOfClass:[UILabel class]] && ((UILabel *)view).text)
        [s appendFormat:@"%@|", ((UILabel *)view).text];
    if ([view isKindOfClass:[UIButton class]]) {
        NSString *title = [((UIButton *)view)
            titleForState:UIControlStateNormal];
        if (title) [s appendFormat:@"%@|", title];
    }
    return s.lowercaseString;
}

static NSNumber *YTPSIconType(UIView *view) {
    id iconType = YTPSValueForKeyPathSafe(view, @"buttonRenderer.icon.iconType");
    return [iconType isKindOfClass:[NSNumber class]] ? iconType : nil;
}

static BOOL YTPSLooksLikeButton(UIView *view) {
    if ([view isKindOfClass:[UIControl class]]) return YES;
    if (YTPSClassNameContains(view, @[@"Button"])) return YES;
    return (view.accessibilityTraits & UIAccessibilityTraitButton) != 0;
}

// Hide the matched view, climbing to a small button-stack container
// (icon + caption) when asked, so no orphan caption is left behind.
static void YTPSHideMatched(UIView *view, NSString *marker, BOOL climb) {
    UIView *candidate = view;
    if (climb) {
        for (int i = 0; i < 3; i++) {
            UIView *parent = candidate.superview;
            if (!parent || [parent isKindOfClass:[UIWindow class]]) break;
            if ([parent isKindOfClass:[UICollectionViewCell class]] ||
                [parent isKindOfClass:[UITableViewCell class]]) break;
            if (parent.bounds.size.height > 115 ||
                parent.bounds.size.width > 130) break;
            if (parent.subviews.count > 4) break;
            candidate = parent;
        }
    }
    YTPSMarkHidden(candidate, marker);
}

static void YTPSHideShelf(UIView *view) {
    UIView *candidate = view;
    for (int i = 0; i < 5; i++) {
        if ([candidate isKindOfClass:[UICollectionViewCell class]] ||
            [candidate isKindOfClass:[UITableViewCell class]]) break;
        UIView *parent = candidate.superview;
        if (!parent || [parent isKindOfClass:[UIWindow class]]) break;
        candidate = parent;
        if ([candidate isKindOfClass:[UICollectionViewCell class]] ||
            [candidate isKindOfClass:[UITableViewCell class]]) break;
        // Only climb through plain container views.
        if (![NSStringFromClass([candidate class]) hasPrefix:@"UIView"] &&
            !YTPSClassNameContains(candidate, @[@"Container", @"Shelf",
                                                 @"Section", @"Cell"])) {
            candidate = view;
            break;
        }
    }
    YTPSMarkHidden(candidate, @"hideShorts");
}

// Shorts overlay rules: setting key(s), match tokens (EN + JA),
// optional buttonRenderer icon type, climb-to-container, button-only.
static NSArray<NSDictionary *> *YTPSShortsRules(void) {
    static NSArray<NSDictionary *> *rules = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rules = @[
            @{@"key": @"hideShortsDislike", @"button": @YES, @"climb": @YES,
              @"tokens": @[@"dislike", @"低評価", @"reel.dislike"]},
            @{@"key": @"hideShortsLike", @"button": @YES, @"climb": @YES,
              @"tokens": @[@"like", @"高評価", @"reel.like"]},
            @{@"key": @"hideShortsComments", @"button": @YES, @"climb": @YES,
              @"tokens": @[@"comment", @"コメント", @"reel.comment"]},
            @{@"key": @"hideShortsRemix|shortsNoRemix",
              @"button": @YES, @"climb": @YES,
              @"tokens": @[@"remix", @"リミックス"]},
            @{@"key": @"hideShortsShare", @"button": @YES, @"climb": @YES,
              @"tokens": @[@"share", @"共有", @"reel.share"]},
            @{@"key": @"hideShortsSearch", @"button": @YES, @"climb": @YES,
              @"icon": @1045, @"tokens": @[@"search", @"検索"]},
            @{@"key": @"hideShortsCamera", @"button": @YES, @"climb": @YES,
              @"icon": @1046, @"tokens": @[@"camera", @"カメラ"]},
            @{@"key": @"hideShortsMore", @"button": @YES, @"climb": @YES,
              @"icon": @1047,
              @"tokens": @[@"more options", @"その他のオプション",
                           @"reel.more", @"overflow", @"morebutton"]},
            @{@"key": @"hideShortsAvatars", @"climb": @YES,
              @"tokens": @[@"nativepivotbutton", @"pivotbutton",
                           @"avatarbutton", @"channelavatar",
                           @"チャンネルアイコン", @"アバター"]},
            @{@"key": @"hideShortsThanks", @"climb": @YES,
              @"tokens": @[@"thanks", @"サンクス", @"superthanks"]},
            @{@"key": @"hideShortsSource",
              @"tokens": @[@"multiformatlink", @"出典", @"元動画",
                           @"original video", @"sourcelink"]},
            @{@"key": @"hideShortsChannelName",
              @"tokens": @[@"channelbar", @"channelname", @"チャンネル名"]},
            @{@"key": @"hideShortsDescription",
              @"tokens": @[@"shortsvideotitle", @"videotitleelement",
                           @"reeldescription", @"shortsdescription",
                           @"headerdescription"]},
            @{@"key": @"hideShortsAudioTrack|shortsNoAudioButton",
              @"climb": @YES,
              @"tokens": @[@"soundmetadata", @"audiotrack", @"soundbutton",
                           @"audiobutton", @"音源", @"使用楽曲"]},
            @{@"key": @"hideShortsPromoCards",
              @"tokens": @[@"promotioncard", @"promoaction",
                           @"actionelement", @"プロモーション"]},
            @{@"key": @"shortsNoSuggestion",
              @"tokens": @[@"suggestion", @"recommendedshorts",
                           @"おすすめの動画", @"次のおすすめ"]},
            @{@"key": @"shortsNoProducts",
              @"tokens": @[@"productcard", @"shopping", @"productbutton",
                           @"商品", @"ショッピング", @"購入する"]},
            @{@"key": @"hideShortsSubscriptions",
              @"tokens": @[@"pausedstatecarousel", @"subscriptioncarousel"]},
            @{@"key": @"hideShortsLogo",
              @"tokens": @[@"shortslogo", @"shorts logo",
                           @"ショートのロゴ"]},
        ];
    });
    return rules;
}

static NSString *YTPSMatchShortsRule(UIView *view, NSString *haystack) {
    NSNumber *iconType = nil;
    BOOL iconChecked = NO;
    for (NSDictionary *rule in YTPSShortsRules()) {
        NSString *marker = rule[@"key"];
        if (!YTPSMarkerActive(marker, NO)) continue;
        if ([rule[@"button"] boolValue] && !YTPSLooksLikeButton(view))
            continue;
        BOOL matched = NO;
        NSNumber *wantIcon = rule[@"icon"];
        if (wantIcon) {
            if (!iconChecked) { iconType = YTPSIconType(view); iconChecked = YES; }
            if (iconType && [iconType isEqualToNumber:wantIcon]) matched = YES;
        }
        if (!matched) {
            for (NSString *token in rule[@"tokens"]) {
                if ([haystack containsString:token]) { matched = YES; break; }
            }
        }
        if (matched) return marker;
    }
    return nil;
}

#pragma mark Tab items in the sweep

static NSString *YTPSTabIDForHaystack(NSString *haystack) {
    if ([haystack containsString:@"fewhat_to_watch"] ||
        [haystack containsString:@"|home|"] ||
        [haystack containsString:@"ホーム"]) return @"FEwhat_to_watch";
    if ([haystack containsString:@"feshorts"] ||
        [haystack containsString:@"|shorts|"] ||
        [haystack containsString:@"ショート"]) return @"FEshorts";
    if ([haystack containsString:@"fesubscriptions"] ||
        [haystack containsString:@"subscriptions"] ||
        [haystack containsString:@"登録チャンネル"]) return @"FEsubscriptions";
    if ([haystack containsString:@"feuploads"] ||
        [haystack containsString:@"|create|"] ||
        [haystack containsString:@"作成"]) return @"FEuploads";
    if ([haystack containsString:@"felibrary"] ||
        [haystack containsString:@"library"] ||
        [haystack containsString:@"ライブラリ"] ||
        [haystack containsString:@"マイページ"]) return @"FElibrary";
    if ([haystack containsString:@"feexplore"] ||
        [haystack containsString:@"explore"] ||
        [haystack containsString:@"探索"]) return @"FEexplore";
    return nil;
}

static void YTPSCollectText(UIView *view, int depth, NSMutableString *out) {
    if (!view || depth > 3) return;
    [out appendString:YTPSHaystack(view)];
    // removeLabels blanks the visible text; the stored original keeps
    // tab identification (and selected-tab tracking) working.
    NSString *original = objc_getAssociatedObject(view, &kYTPSOrigTextKey);
    if (original) [out appendFormat:@"|%@|", original];
    for (UIView *sub in view.subviews) YTPSCollectText(sub, depth + 1, out);
}

static void YTPSApplyTabLabels(UIView *view, int depth) {
    if (!view || depth > 4) return;
    @try {
        BOOL blank = YTPSBool(@"removeLabels");
        if ([view isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)view;
            NSString *original =
                objc_getAssociatedObject(label, &kYTPSOrigTextKey);
            if (blank && label.text.length > 0) {
                if (!original) {
                    objc_setAssociatedObject(label, &kYTPSOrigTextKey,
                                             label.text,
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                label.text = @"";
            } else if (!blank && original && label.text.length == 0) {
                label.text = original;
                objc_setAssociatedObject(label, &kYTPSOrigTextKey, nil,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        for (UIView *sub in view.subviews)
            YTPSApplyTabLabels(sub, depth + 1);
    } @catch (__unused NSException *e) {}
}

static void YTPSHandlePivotItem(UIView *view) {
    @try {
        NSMutableString *text = [NSMutableString string];
        YTPSCollectText(view, 0, text);
        NSString *tabID = YTPSTabIDForHaystack(text.lowercaseString);
        // Track the selected tab (drives keepSubsShorts context).
        BOOL selected =
            (view.accessibilityTraits & UIAccessibilityTraitSelected) != 0;
        if (!selected && [view isKindOfClass:[UIButton class]])
            selected = ((UIButton *)view).selected;
        if (selected && tabID) gYTPSCurrentTabID = tabID;

        YTPSApplyTabLabels(view, 0);
        if (!tabID) return;
        NSSet<NSString *> *removed = YTPSRemovedTabIdentifiers();
        NSArray<NSString *> *activeTabs = YTPSActiveTabs();
        BOOL wantExplore = YTPSBool(@"reExplore") || YTPSBool(@"addExplore");
        BOOL hide = [removed containsObject:tabID];
        NSString *marker = nil;
        if ([tabID isEqualToString:@"FEshorts"] && hide) {
            marker = YTPSBool(@"reExplore") && !YTPSBool(@"removeShorts")
                ? @"reExplore" : @"removeShorts";
        } else if ([tabID isEqualToString:@"FEsubscriptions"] && hide) {
            marker = @"removeSubscriptions";
        } else if ([tabID isEqualToString:@"FEuploads"] && hide) {
            marker = @"removeUploads";
        } else if ([tabID isEqualToString:@"FElibrary"] && hide) {
            marker = @"removeLibrary";
        } else if (activeTabs && ![activeTabs containsObject:tabID] &&
                   ![tabID isEqualToString:@"FEwhat_to_watch"] &&
                   !([tabID isEqualToString:@"FEexplore"] && wantExplore) &&
                   !([tabID isEqualToString:@"FEshorts"] &&
                     YTPSBool(@"shortsOnlyMode"))) {
            // View-level activeTabs: hide only; ordering is done at
            // the renderer level. Marker uses a key that is "on"
            // exactly while activeTabs excludes this tab — handled by
            // re-checking every sweep, so use removeShorts-style
            // restore via the generic marker pass below.
            hide = YES;
            marker = @"__activeTabs";
        }
        if (hide && marker) YTPSMarkHidden(view, marker);
    } @catch (__unused NSException *e) {}
}

#pragma mark Sweep core

typedef struct {
    BOOL inShorts;
    BOOL inPivot;
    BOOL inSubscriptions;
    int depth;
    int *budget;
} YTPSContext;

static void YTPSSweepView(UIView *view, YTPSContext ctx) {
    if (!view || ctx.depth > 14 || *ctx.budget <= 0) return;
    (*ctx.budget)--;
    @try {
        NSString *cls = NSStringFromClass([view class]);
        BOOL inSubscriptions = ctx.inSubscriptions ||
            [cls containsString:@"Subscription"] ||
            [gYTPSCurrentTabID isEqualToString:@"FEsubscriptions"];

        // Restore anything we hid whose setting is now off.
        NSString *marker = objc_getAssociatedObject(view, &kYTPSHiddenByKey);
        if (marker) {
            BOOL active = [marker isEqualToString:@"__activeTabs"]
                ? NO  // re-evaluated below every sweep
                : YTPSMarkerActive(marker, inSubscriptions);
            if (!active) {
                YTPSUnmarkHidden(view);
                marker = nil;
            } else if (view.hidden) {
                return;  // still correctly hidden; skip subtree
            }
        }
        if (view.hidden && ![view isKindOfClass:[UIWindow class]]) return;

        BOOL inShorts = ctx.inShorts ||
            (gYTPSShortsVC && view == gYTPSShortsVC.view) ||
            [cls containsString:@"YTReelWatch"] ||
            [cls containsString:@"YTShortsPlayer"] ||
            [cls containsString:@"YTReelContentView"] ||
            [cls containsString:@"YTReelPlayer"] ||
            [cls containsString:@"YTShortsWatch"];
        BOOL inPivot = ctx.inPivot || [cls containsString:@"YTPivotBar"];

        // Tab bar container: shortsOnlyMode hides the whole bar.
        if ([cls containsString:@"YTPivotBarView"]) {
            if (YTPSBool(@"shortsOnlyMode")) {
                YTPSMarkHidden(view, @"shortsOnlyMode");
                return;
            }
        }
        // Tab items + indicator.
        if (inPivot && ([cls containsString:@"PivotBarItem"] ||
                        [cls containsString:@"PivotBarIconOnlyItem"])) {
            YTPSHandlePivotItem(view);
            if (view.hidden) return;
        }
        if ([cls containsString:@"PivotBarIndicator"]) {
            if (YTPSBool(@"removeIndicators")) {
                view.alpha = 0;
                YTPSMarkHidden(view, @"removeIndicators");
                return;
            }
            if (view.alpha == 0) view.alpha = 1;
        }

        NSString *haystack = nil;

        // Feed Shorts shelf (never inside the Shorts player itself,
        // never in the tab bar).
        if (!inShorts && !inPivot && YTPSBool(@"hideShorts") &&
            !(inSubscriptions && YTPSBool(@"keepSubsShorts"))) {
            haystack = YTPSHaystack(view);
            if ([haystack containsString:@"shortsshelf"] ||
                [haystack containsString:@"reelshelf"] ||
                [haystack containsString:@"shortsgrid"] ||
                [haystack containsString:@"eml.shorts-shelf"] ||
                [haystack containsString:@"eml.shorts-grid"] ||
                [haystack containsString:@"shorts_shelf"] ||
                [haystack containsString:@"shorts_video_cell"]) {
                YTPSHideShelf(view);
                return;
            }
        }

        // Shorts player overlay elements.
        if (inShorts && !inPivot) {
            // Shorts wordmark in the header (small, near the top).
            if (YTPSBool(@"hideShortsLogo")) {
                CGRect inWindow = [view convertRect:view.bounds toView:nil];
                BOOL nearTop = inWindow.origin.y < 170 &&
                               view.bounds.size.height < 70;
                if (nearTop && [view isKindOfClass:[UILabel class]]) {
                    NSString *text = ((UILabel *)view).text;
                    if ([text isEqualToString:@"Shorts"] ||
                        [text isEqualToString:@"ショート"]) {
                        YTPSMarkHidden(view, @"hideShortsLogo");
                        return;
                    }
                }
                if (nearTop &&
                    ([cls containsString:@"ReelHeader"] ||
                     [cls containsString:@"ShortsHeader"]) &&
                    !YTPSLooksLikeButton(view)) {
                    // Hide the header container only when it holds no
                    // buttons, so search/camera/more keep their own
                    // independent settings.
                    BOOL hasButton = NO;
                    NSMutableArray<UIView *> *stack =
                        [NSMutableArray arrayWithArray:view.subviews ?: @[]];
                    while (stack.count > 0 && !hasButton) {
                        UIView *v = stack.lastObject;
                        [stack removeLastObject];
                        if (YTPSLooksLikeButton(v)) hasButton = YES;
                        else [stack addObjectsFromArray:v.subviews ?: @[]];
                    }
                    if (!hasButton) {
                        YTPSMarkHidden(view, @"hideShortsLogo");
                        return;
                    }
                }
            }
            haystack = haystack ?: YTPSHaystack(view);
            NSString *ruleMarker = YTPSMatchShortsRule(view, haystack);
            if (ruleMarker) {
                BOOL climb = NO;
                for (NSDictionary *rule in YTPSShortsRules()) {
                    if ([rule[@"key"] isEqualToString:ruleMarker]) {
                        climb = [rule[@"climb"] boolValue];
                        break;
                    }
                }
                // Never hide a near-full-screen container by mistake.
                CGFloat screenH = UIScreen.mainScreen.bounds.size.height;
                if (view.bounds.size.height < screenH * 0.6) {
                    YTPSHideMatched(view, ruleMarker, climb);
                    return;
                }
            }
        }

        // Main logo swap / hide (header area, outside Shorts player).
        if (!inShorts && [view isKindOfClass:[UIImageView class]]) {
            UIImageView *imageView = (UIImageView *)view;
            BOOL swapped = objc_getAssociatedObject(
                imageView, &kYTPSOrigImageKey) != nil;
            if (swapped || YTPSViewLooksLikeLogo(imageView)) {
                CGRect inWindow = [view convertRect:view.bounds toView:nil];
                if (swapped || (inWindow.origin.y < 180 &&
                                view.bounds.size.width >= 40 &&
                                view.bounds.size.width <= 260 &&
                                view.bounds.size.height >= 10 &&
                                view.bounds.size.height <= 60)) {
                    YTPSApplyLogoToView(imageView, imageView.image);
                    if (view.hidden) return;
                }
            }
        }

        YTPSContext child = ctx;
        child.inShorts = inShorts;
        child.inPivot = inPivot;
        child.inSubscriptions = inSubscriptions;
        child.depth = ctx.depth + 1;
        for (UIView *sub in view.subviews) {
            if (*ctx.budget <= 0) break;
            YTPSSweepView(sub, child);
        }
    } @catch (__unused NSException *e) {}
}

static void YTPSSweepNow(void) {
    @try {
        int budget = 6000;
        YTPSContext ctx = {NO, NO, NO, 0, &budget};
        for (UIWindow *window in UIApplication.sharedApplication.windows) {
            if (!window.hidden) YTPSSweepView(window, ctx);
        }
    } @catch (__unused NSException *e) {}
}

static void YTPSSweepSoon(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(0.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ YTPSSweepNow(); });
}

#pragma mark - Install

void YTProShortsInstall(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @autoreleasepool {
            @try {
                YTPSRegistryInit();
                Class cls;

                // --- Logo ---
                orig_ytps_setImage = (void *)YTPSSwizzle(
                    [UIImageView class], @selector(setImage:),
                    (IMP)ytps_setImage, NO);
                if ((cls = NSClassFromString(@"YTHeaderView"))) {
                    orig_ytps_setCustomTitleView = (void *)YTPSSwizzle(
                        cls, @selector(setCustomTitleView:),
                        (IMP)ytps_setCustomTitleView, NO);
                    orig_ytps_setHeaderTitle = (void *)YTPSSwizzle(
                        cls, @selector(setTitle:),
                        (IMP)ytps_setHeaderTitle, NO);
                }

                // --- Shorts overlay setter-skips ---
                // selector -> setting key, per owning class. Any class
                // or selector missing on this base version is skipped.
                NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *>
                *setterHooks = @{
                    @"YTReelWatchPlaybackOverlayView": @{
                        @"setReelLikeButton:": @"hideShortsLike",
                        @"setReelDislikeButton:": @"hideShortsDislike",
                        @"setViewCommentButton:": @"hideShortsComments",
                        @"setRemixButton:": @"hideShortsRemix",
                        @"setShareButton:": @"hideShortsShare",
                        @"setNativePivotButton:": @"hideShortsAvatars",
                        @"setPivotButtonElementRenderer:": @"hideShortsAvatars",
                    },
                    @"YTReelWatchHeaderView": @{
                        @"setChannelBarElementRenderer:": @"hideShortsChannelName",
                        @"setHeaderRenderer:": @"hideShortsDescription",
                        @"setShortsVideoTitleElementRenderer:": @"hideShortsDescription",
                        @"setSoundMetadataElementRenderer:": @"hideShortsAudioTrack",
                        @"setActionElement:": @"hideShortsPromoCards",
                        @"setBadgeRenderer:": @"hideShortsThanks",
                        @"setMultiFormatLinkElementRenderer:": @"hideShortsSource",
                    },
                };
                for (NSString *className in setterHooks) {
                    cls = NSClassFromString(className);
                    if (!cls) continue;
                    for (NSString *selName in setterHooks[className]) {
                        YTPSHook(cls, NSSelectorFromString(selName),
                                 (IMP)ytps_skipSetter,
                                 setterHooks[className][selName], nil);
                    }
                }
                // --- Visibility-forcing hooks ---
                if ((cls = NSClassFromString(@"YTReelPausedStateCarouselView"))) {
                    YTPSHook(cls,
                        @selector(setPausedStateCarouselVisible:animated:),
                        (IMP)ytps_visibleAnimated,
                        @"hideShortsSubscriptions", nil);
                }
                if ((cls = NSClassFromString(@"YTReelHeaderView"))) {
                    YTPSHook(cls, @selector(setTitleLabelVisible:animated:),
                             (IMP)ytps_visibleAnimated,
                             @"hideShortsLogo", nil);
                }

                // --- Shorts progress bar booleans ---
                NSDictionary<NSString *, NSDictionary<NSString *, NSNumber *> *>
                *progressHooks = @{
                    @"YTReelPlayerViewController": @{
                        @"shouldEnablePlayerBar": @YES,
                        @"shouldAlwaysEnablePlayerBar": @YES,
                        @"shouldEnablePlayerBarOnlyOnPause": @NO,
                    },
                    @"YTReelPlayerViewControllerSub": @{
                        @"shouldEnablePlayerBar": @YES,
                        @"shouldAlwaysEnablePlayerBar": @YES,
                        @"shouldEnablePlayerBarOnlyOnPause": @NO,
                    },
                    @"YTShortsPlayerViewController": @{
                        @"shouldAlwaysEnablePlayerBar": @YES,
                        @"shouldEnablePlayerBarOnlyOnPause": @NO,
                    },
                    @"YTColdConfig": @{
                        @"iosEnableVideoPlayerScrubber": @YES,
                        @"mobileShortsTabInlined": @YES,
                    },
                    @"YTHotConfig": @{
                        @"enablePlayerBarForVerticalVideoWhenControlsHiddenInFullscreen": @YES,
                    },
                };
                for (NSString *className in progressHooks) {
                    cls = NSClassFromString(className);
                    if (!cls) continue;
                    for (NSString *selName in progressHooks[className]) {
                        YTPSHook(cls, NSSelectorFromString(selName),
                                 (IMP)ytps_boolHook, @"shortsProgress",
                                 progressHooks[className][selName]);
                    }
                }

                // --- Startup resume / feed shelf data layer ---
                if ((cls = NSClassFromString(@"YTShortsStartupCoordinator"))) {
                    YTPSHook(cls, @selector(evaluateResumeToShorts),
                             (IMP)ytps_evaluateResumeToShorts,
                             @"resumeShorts", nil);
                }
                if ((cls = NSClassFromString(@"YTIElementRenderer"))) {
                    orig_ytps_elementData = (void *)YTPSSwizzle(
                        cls, @selector(elementData),
                        (IMP)ytps_elementData, NO);
                }

                // --- Tab bar ---
                if ((cls = NSClassFromString(@"YTPivotBarView"))) {
                    orig_ytps_setPivotRenderer = (void *)YTPSSwizzle(
                        cls, @selector(setRenderer:),
                        (IMP)ytps_setPivotRenderer, NO);
                }
                if ((cls = NSClassFromString(@"YTPivotBarIndicatorView"))) {
                    orig_ytps_setFillColor = (void *)YTPSSwizzle(
                        cls, @selector(setFillColor:),
                        (IMP)ytps_setFillColor, NO);
                    orig_ytps_setBorderColor = (void *)YTPSSwizzle(
                        cls, @selector(setBorderColor:),
                        (IMP)ytps_setBorderColor, NO);
                }
                if ((cls = NSClassFromString(@"YTPivotBarViewController"))) {
                    orig_ytps_pivotViewDidAppear = (void *)YTPSSwizzle(
                        cls, @selector(viewDidAppear:),
                        (IMP)ytps_pivotViewDidAppear, NO);
                }

                // --- Player behaviours ---
                if ((cls = NSClassFromString(@"YTPlayerViewController"))) {
                    orig_ytps_timeChangedA = (void *)YTPSSwizzle(
                        cls, @selector(singleVideo:currentVideoTimeDidChange:),
                        (IMP)ytps_timeChangedA, NO);
                    orig_ytps_timeChangedB = (void *)YTPSSwizzle(
                        cls,
                        @selector(potentiallyMutatedSingleVideo:currentVideoTimeDidChange:),
                        (IMP)ytps_timeChangedB, NO);
                    orig_ytps_loadTransition = (void *)YTPSSwizzle(
                        cls, @selector(loadWithPlayerTransition:playbackConfig:),
                        (IMP)ytps_loadTransition, NO);
                }
                if ((cls = NSClassFromString(@"YTPlayerView"))) {
                    orig_ytps_didPinch = (void *)YTPSSwizzle(
                        cls, @selector(didPinch:),
                        (IMP)ytps_didPinch, NO);
                }
                for (NSString *className in
                     @[@"YTShortsPlayerViewController",
                       @"YTReelWatchViewController",
                       @"YTReelWatchRootViewController",
                       @"YTReelPlayerViewController"]) {
                    cls = NSClassFromString(className);
                    if (!cls) continue;
                    YTPSHook(cls, @selector(viewDidAppear:),
                             (IMP)ytps_shortsViewDidAppear, nil, nil);
                }

                // --- Periodic sweep + lifecycle ---
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                             (int64_t)(2 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    YTPSSweepNow();
                    [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES
                        block:^(__unused NSTimer *timer) { YTPSSweepNow(); }];
                    if (YTPSBool(@"shortsOnlyMode")) {
                        YTPSSelectShortsTab();
                        YTPSSetPivotBarHidden(YES);
                    }
                });
                [[NSNotificationCenter defaultCenter]
                    addObserverForName:UIApplicationDidBecomeActiveNotification
                                object:nil
                                 queue:NSOperationQueue.mainQueue
                            usingBlock:^(__unused NSNotification *note) {
                                YTPSSweepSoon();
                            }];
            } @catch (__unused NSException *e) {}
        }
    });
}

#pragma mark - Settings spec (Japanese)

static NSDictionary *YTPSItem(NSString *key, NSString *titleJA, NSString *type) {
    return @{@"key": key, @"titleJA": titleJA, @"type": type};
}

NSArray *YTProShortsSettingsSpec(void) {
    return @[
        @{@"title": @"ショート再生", @"items": @[
            YTPSItem(@"shortsOnlyMode", @"ショートのみモード（二本指長押しで解除）", @"bool"),
            YTPSItem(@"autoSkipShorts", @"ショートを最後まで見たら自動で次へ", @"bool"),
            YTPSItem(@"hideShorts", @"ホーム等のショート棚を隠す", @"bool"),
            YTPSItem(@"keepSubsShorts", @"登録チャンネルではショートを残す", @"bool"),
            YTPSItem(@"shortsProgress", @"ショートにプログレスバーを表示", @"bool"),
            YTPSItem(@"pinchToFullscreenShorts", @"ピンチでショートを全画面表示", @"bool"),
            YTPSItem(@"shortsToRegular", @"ショートを通常プレイヤーで開く", @"bool"),
            YTPSItem(@"resumeShorts", @"起動時にショートを再開しない", @"bool"),
        ]},
        @{@"title": @"ショート画面の表示", @"items": @[
            YTPSItem(@"hideShortsLogo", @"ショートのロゴを隠す", @"bool"),
            YTPSItem(@"hideShortsSearch", @"検索ボタンを隠す", @"bool"),
            YTPSItem(@"hideShortsCamera", @"カメラボタンを隠す", @"bool"),
            YTPSItem(@"hideShortsMore", @"その他ボタンを隠す", @"bool"),
            YTPSItem(@"hideShortsSubscriptions", @"登録チャンネルのカルーセルを隠す", @"bool"),
            YTPSItem(@"hideShortsChannelName", @"チャンネル名を隠す", @"bool"),
            YTPSItem(@"hideShortsDescription", @"説明・タイトルを隠す", @"bool"),
            YTPSItem(@"hideShortsAudioTrack", @"音源表示を隠す", @"bool"),
            YTPSItem(@"shortsNoAudioButton", @"音源ボタンを隠す", @"bool"),
            YTPSItem(@"hideShortsAvatars", @"チャンネルアイコンを隠す", @"bool"),
            YTPSItem(@"hideShortsThanks", @"Thanksバッジを隠す", @"bool"),
            YTPSItem(@"hideShortsSource", @"出典リンクを隠す", @"bool"),
            YTPSItem(@"hideShortsPromoCards", @"プロモーションカードを隠す", @"bool"),
            YTPSItem(@"shortsNoSuggestion", @"おすすめカードを隠す", @"bool"),
            YTPSItem(@"shortsNoProducts", @"商品カードを隠す", @"bool"),
        ]},
        @{@"title": @"ショートのボタン", @"items": @[
            YTPSItem(@"hideShortsLike", @"高評価ボタンを隠す", @"bool"),
            YTPSItem(@"hideShortsDislike", @"低評価ボタンを隠す", @"bool"),
            YTPSItem(@"hideShortsComments", @"コメントボタンを隠す", @"bool"),
            YTPSItem(@"hideShortsRemix", @"リミックスボタンを隠す", @"bool"),
            YTPSItem(@"shortsNoRemix", @"リミックスボタンを無効化（隠す）", @"bool"),
            YTPSItem(@"hideShortsShare", @"共有ボタンを隠す", @"bool"),
        ]},
        @{@"title": @"タブバー", @"items": @[
            YTPSItem(@"removeLabels", @"タブのラベルを消す", @"bool"),
            YTPSItem(@"removeIndicators", @"タブのインジケーターを消す", @"bool"),
            YTPSItem(@"reExplore", @"ショートタブを探検タブに置き換える", @"bool"),
            YTPSItem(@"addExplore", @"探検タブを追加する", @"bool"),
            YTPSItem(@"removeShorts", @"ショートタブを隠す", @"bool"),
            YTPSItem(@"removeSubscriptions", @"登録チャンネルタブを隠す", @"bool"),
            YTPSItem(@"removeUploads", @"作成ボタンを隠す", @"bool"),
            YTPSItem(@"removeLibrary", @"ライブラリタブを隠す", @"bool"),
            YTPSItem(@"activeTabs", @"表示するタブ（並び順）", @"tabs"),
        ]},
        @{@"title": @"ロゴ", @"items": @[
            YTPSItem(@"logoIndex", @"ロゴ（0:標準 / 1:Premium風 / 2:YouTubePro）", @"picker"),
            YTPSItem(@"noYTLogo", @"YouTubeロゴを隠す", @"bool"),
            YTPSItem(@"premiumYTLogo", @"Premium風ロゴに強制する", @"bool"),
        ]},
    ];
}
