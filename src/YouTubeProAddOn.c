// YouTubePro add-on dylib (Japanese edition).
// - Settings plist export/import buttons (YouTubePro.plist, old names readable)
// - Hides developer/credits/donate UI rows and the ABOUT section
// - Replaces visible upstream brand text with YouTubePro
// - Japanese display names for the bundled extra tweaks
// - Redirects in-app GitHub links to the YouTubePro repository and
//   neutralizes donate/community links
// - Declares the real YouTube version through every NSBundle path
//   (Info.plist carries the YouTubePro version for installers/sources)
// - Extends the playback speed menu to 0.25x-10x, preset chips
//   0.25 / 1.0 / 3 / 5 / 10
// - Holds Now Playing info back while the app is active so the Dynamic
//   Island stays empty while YouTube is open (restored on resign active)
// - Seeds: downloads auto-add to Photos, Shorts Ask/Save/Remix hidden,
//   Premium promos hidden
// - Download formats are limited to Photos-compatible ones
//   (H.264/HEVC video + AAC audio in mp4; VP9/AV1/Opus/webm excluded)
// The upstream tweak is free/open-source (MIT); license texts are kept in
// the repository. No download hooks, no gate hooks.
typedef void *id;
typedef void *Class;
typedef void *SEL;
typedef void *Method;
typedef void (*IMP)(void);
typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef double CGFloat;
typedef signed char BOOL;
#define YES 1
#define NO 0
#define NULL ((void*)0)

extern Class objc_getClass(const char *);
extern SEL sel_registerName(const char *);
extern id objc_msgSend(id, SEL, ...);
extern Method class_getInstanceMethod(Class, SEL);
extern Method class_getClassMethod(Class, SEL);
extern void method_exchangeImplementations(Method, Method);
extern IMP method_getImplementation(Method);
extern void method_getReturnType(Method, char *, unsigned long);
extern Class objc_allocateClassPair(Class, const char *, unsigned long);
extern void objc_registerClassPair(Class);
extern BOOL class_addMethod(Class, SEL, IMP, const char *);
extern const char *object_getClassName(id);
extern id object_getClass(id);
extern Class *objc_copyClassList(unsigned int *);
extern Method *class_copyMethodList(Class, unsigned int *);
extern SEL method_getName(Method);
extern const char *sel_getName(SEL);
extern int strcmp(const char *, const char *);
extern int strncmp(const char *, const char *, unsigned long);
extern char *strstr(const char *, const char *);
extern unsigned long strlen(const char *);
extern void free(void *);
extern id NSTemporaryDirectory(void);
extern id NSSearchPathForDirectoriesInDomains(unsigned long, unsigned long, BOOL);

static SEL S(const char *n) { return sel_registerName(n); }
static id CLS(const char *n) { return (id)objc_getClass(n); }
static id STR(const char *s) {
    return ((id (*)(id, SEL, const char *))objc_msgSend)(CLS("NSString"), S("stringWithUTF8String:"), s);
}
static const char *CSTR(id s) {
    if (!s) return "";
    const char *r = ((const char * (*)(id, SEL))objc_msgSend)(s, S("UTF8String"));
    return r ? r : "";
}
static id MSG0(id o, const char *sel) { return o ? ((id (*)(id, SEL))objc_msgSend)(o, S(sel)) : NULL; }
static id MSG1(id o, const char *sel, id a) { return o ? ((id (*)(id, SEL, id))objc_msgSend)(o, S(sel), a) : NULL; }
static id MSG2(id o, const char *sel, id a, id b) { return o ? ((id (*)(id, SEL, id, id))objc_msgSend)(o, S(sel), a, b) : NULL; }
static id MSG3(id o, const char *sel, id a, id b, id c) { return o ? ((id (*)(id, SEL, id, id, id))objc_msgSend)(o, S(sel), a, b, c) : NULL; }
static BOOL isKind(id o, const char *cls) {
    if (!o) return NO;
    Class c = objc_getClass(cls);
    return c && ((BOOL (*)(id, SEL, Class))objc_msgSend)(o, S("isKindOfClass:"), c);
}
static BOOL responds(id o, const char *sel) {
    return o && ((BOOL (*)(id, SEL, SEL))objc_msgSend)(o, S("respondsToSelector:"), S(sel));
}

// ---------- Info.plist values (real YouTube version declaration) ----------
static id infoValue(const char *key) {
    id bundle = MSG0(CLS("NSBundle"), "mainBundle");
    if (!bundle) return NULL;
    if (responds(bundle, "ytpOrigObjectForInfoKey:"))
        return MSG1(bundle, "ytpOrigObjectForInfoKey:", STR(key));
    return MSG1(bundle, "objectForInfoDictionaryKey:", STR(key));
}
static id myObjectForInfoKey(id self, SEL _cmd, id key) {
    const char *k = CSTR(key);
    if (strcmp(k, "CFBundleShortVersionString") == 0 || strcmp(k, "CFBundleVersion") == 0) {
        id real = ((id (*)(id, SEL, id))objc_msgSend)(
            self, S("ytpOrigObjectForInfoKey:"), STR("YTPEBaseVersion"));
        if (real) return real;
    }
    return ((id (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigObjectForInfoKey:"), key);
}
static id myInfoDictionary(id self, SEL _cmd) {
    id info = ((id (*)(id, SEL))objc_msgSend)(self, S("ytpOrigInfoDictionary"));
    id mainBundle = MSG0(CLS("NSBundle"), "mainBundle");
    if (!info || self != mainBundle) return info;
    id real = MSG1(info, "objectForKey:", STR("YTPEBaseVersion"));
    if (!real) return info;
    id copy = MSG0(info, "mutableCopy");
    MSG2(copy, "setObject:forKey:", real, STR("CFBundleShortVersionString"));
    MSG2(copy, "setObject:forKey:", real, STR("CFBundleVersion"));
    MSG2(copy, "setObject:forKey:", STR("com.google.ios.youtube"), STR("CFBundleIdentifier"));
    MSG2(copy, "setObject:forKey:", STR("YouTube"), STR("CFBundleDisplayName"));
    MSG2(copy, "setObject:forKey:", STR("YouTube"), STR("CFBundleName"));
    return copy;
}

// ---------- brand text replacement ----------
static const char *kExactJa[][2] = {
    {"YTABConfig", "A/Bテスト設定"},
    {"A/B", "A/Bテスト設定"},
    {"YTweaks", "追加調整"},
    {"DontEatMyContent", "コンテンツ保持"},
    {"Gonerino", "ブロックフィルター"},
    {"Gonerino（ブロック）", "ブロックフィルター"},
    {"Developer", "開発者"},
    {"Credits", "クレジット"},
    {"Return YouTube Dislike", "低評価数の復活"},
    {"Open in YTKACE", "YouTubeProで開く"},
    {NULL, NULL}
};
static const char *kReplace[][2] = {
    {"YTKACE", "YouTubePro"},
    {"itzzace", "夏村洋平"},
    {"YTABConfig", "A/Bテスト設定"},
    {"Gonerino", "ブロックフィルター"},
    {"YTweaks", "追加調整"},
    {"DontEatMyContent", "コンテンツ保持"},
    {NULL, NULL}
};
static id brandFixed(id text) {
    if (!text) return text;
    const char *t = CSTR(text);
    for (int i = 0; kExactJa[i][0]; i++)
        if (strcmp(t, kExactJa[i][0]) == 0) return STR(kExactJa[i][1]);
    if (strlen(t) > 600) return text;
    id r = text;
    for (int i = 0; kReplace[i][0]; i++) {
        if (strstr(CSTR(r), kReplace[i][0]))
            r = MSG2(r, "stringByReplacingOccurrencesOfString:withString:",
                     STR(kReplace[i][0]), STR(kReplace[i][1]));
    }
    // Settings footer: "YTKACE <upstream> • YouTube <version> • ... iOS <x>"
    // becomes "YouTubePro <mod version> • YouTube <real version> ...".
    if (strstr(t, "YTKACE") && strstr(t, "iOS")) {
        id upstream = infoValue("YTPEUpstreamVersion");
        id mod = infoValue("YTPEModVersion");
        if (upstream && mod && strstr(CSTR(r), CSTR(upstream)))
            r = MSG2(r, "stringByReplacingOccurrencesOfString:withString:", upstream, mod);
    }
    return r;
}
static BOOL isBadLabelText(const char *t) {
    if (!t || !t[0]) return NO;
    return strcmp(t, "itzzace") == 0 || strcmp(t, "夏村洋平") == 0 ||
           strcmp(t, "寄付") == 0 ||
           strcmp(t, "Ko-fiで寄付") == 0 ||
           strcmp(t, "Gonerinoの開発を支援") == 0 ||
           strcmp(t, "ブロックフィルターの開発を支援") == 0 ||
           strcmp(t, "Discord") == 0 ||
           strcmp(t, "Donate") == 0 || strcmp(t, "Donate on Ko-fi") == 0 ||
           strcmp(t, "Support Gonerino development") == 0 ||
           strcmp(t, "Support Block Filter development") == 0;
}
static void hideEnclosingCell(id view) {
    id v = view;
    for (int i = 0; v && i < 12; i++) {
        const char *cls = object_getClassName(v);
        if (isKind(v, "UITableViewCell") || isKind(v, "UICollectionViewCell") ||
            (cls && strstr(cls, "Cell"))) {
            MSG1(v, "setHidden:", (id)(NSInteger)YES);
            id content = MSG0(v, "contentView");
            if (content) MSG1(content, "setHidden:", (id)(NSInteger)YES);
            return;
        }
        v = MSG0(v, "superview");
    }
    MSG1(view, "setHidden:", (id)(NSInteger)YES);
    id parent = MSG0(view, "superview");
    if (parent && isKind(parent, "UIButton"))
        MSG1(parent, "setHidden:", (id)(NSInteger)YES);
}
static BOOL isPremiumPromoText(const char *t) {
    if (!t || !t[0]) return NO;
    return strncmp(t, "YouTube Premium を", 19) == 0 ||
           strncmp(t, "YouTube Premium for", 19) == 0 ||
           strcmp(t, "購入とメンバーシップ") == 0 ||
           strcmp(t, "Purchases and memberships") == 0;
}
static void myLabelSetText(id self, SEL _cmd, id text) {
    id fixed = brandFixed(text);
    ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigLabelSetText:"), fixed);
    // The settings sidebar heading slot is sized for the shorter
    // upstream name and truncates "YouTubePro" to "Yo...Pro"; let the
    // label shrink its font to fit instead.
    if (strcmp(CSTR(fixed), "YouTubePro") == 0) {
        MSG1(self, "setAdjustsFontSizeToFitWidth:", (id)(NSInteger)YES);
        ((void (*)(id, SEL, double))objc_msgSend)(
            self, S("setMinimumScaleFactor:"), 0.6);
    }
    if (isBadLabelText(CSTR(text)) || isPremiumPromoText(CSTR(text)))
        hideEnclosingCell(self);
}
static void myVCSetTitle(id self, SEL _cmd, id title) {
    ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigVCSetTitle:"), brandFixed(title));
}
static void myNavSetTitle(id self, SEL _cmd, id title) {
    ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigNavSetTitle:"), brandFixed(title));
}

// ---------- external link redirection ----------
static id redirectedURLString(id string) {
    if (!string) return string;
    const char *t = CSTR(string);
    if (strstr(t, "api.github.com/repos/castdrian") ||
        strstr(t, "ko-fi.com") || strstr(t, "discord.gg") ||
        strstr(t, "t.me/"))
        return STR("about:blank");
    if (strstr(t, "github.com/") && !strstr(t, "d51youkun")) {
        if (strstr(t, "/releases/latest"))
            return STR("https://github.com/d51youkun/YouTubePro/releases/latest");
        return STR("https://github.com/d51youkun/YouTubePro");
    }
    return string;
}
static id myURLWithString(id self, SEL _cmd, id string) {
    return ((id (*)(id, SEL, id))objc_msgSend)(
        self, S("ytpOrigURLWithString:"), redirectedURLString(string));
}
static id myURLWithStringRelative(id self, SEL _cmd, id string, id base) {
    return ((id (*)(id, SEL, id, id))objc_msgSend)(
        self, S("ytpOrigURLWithString:relativeToURL:"),
        redirectedURLString(string), base);
}

// ---------- old backup name compatibility ----------
static BOOL myHasPrefix(id self, SEL _cmd, id prefix) {
    const char *p = CSTR(prefix);
    if (p[0] == 'Y' && strcmp(p, "YouTubePro_") == 0) {
        const char *t = CSTR(self);
        if (strncmp(t, "YTKACE_Backup", 13) == 0) return YES;
    }
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigHasPrefix:"), prefix);
}
static BOOL myIsEqualToString(id self, SEL _cmd, id other) {
    const char *o = CSTR(other);
    if (o[0] == 'Y' && strcmp(o, "YouTubePro.zip") == 0) {
        if (strcmp(CSTR(self), "YTKACE_Backup.zip") == 0) return YES;
    }
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigIsEqualToString:"), other);
}

// ---------- plist export/import ----------
static id gHandler = NULL;
static id gVC = NULL;

static void showAlert(const char *msg) {
    if (!gVC) return;
    id alert = MSG3(CLS("UIAlertController"), "alertControllerWithTitle:message:preferredStyle:",
                    STR("YouTubePro"), STR(msg), (id)(NSInteger)1);
    id ok = MSG3(CLS("UIAlertAction"), "actionWithTitle:style:handler:", STR("OK"), (id)(NSInteger)0, NULL);
    MSG1(alert, "addAction:", ok);
    MSG3(gVC, "presentViewController:animated:completion:", alert, (id)(NSInteger)YES, NULL);
}
static id defaults(void) { return MSG0(CLS("NSUserDefaults"), "standardUserDefaults"); }
static id bundleID(void) { return MSG0(MSG0(CLS("NSBundle"), "mainBundle"), "bundleIdentifier"); }

static void exportTap(id self, SEL _cmd, id sender) {
    id dict = MSG1(defaults(), "persistentDomainForName:", bundleID());
    if (!dict) dict = MSG0(CLS("NSDictionary"), "dictionary");
    id data = ((id (*)(id, SEL, id, NSInteger, NSUInteger, id *))objc_msgSend)(
        CLS("NSPropertyListSerialization"), S("dataWithPropertyList:format:options:error:"),
        dict, (NSInteger)100, (NSUInteger)0, NULL);
    id path = MSG1(NSTemporaryDirectory(), "stringByAppendingPathComponent:", STR("YouTubePro.plist"));
    BOOL ok = data && ((BOOL (*)(id, SEL, id, BOOL))objc_msgSend)(data, S("writeToFile:atomically:"), path, YES);
    if (!ok) { showAlert("書き出しに失敗しました"); return; }
    id url = MSG1(CLS("NSURL"), "fileURLWithPath:", path);
    id items = MSG1(CLS("NSArray"), "arrayWithObject:", url);
    id share = MSG2(MSG0(CLS("UIActivityViewController"), "alloc"),
                    "initWithActivityItems:applicationActivities:", items, NULL);
    id pop = MSG0(share, "popoverPresentationController");
    if (pop) {
        MSG1(pop, "setSourceView:", MSG0(gVC, "view"));
        if (sender) MSG1(pop, "setSourceView:", sender);
    }
    MSG3(gVC, "presentViewController:animated:completion:", share, (id)(NSInteger)YES, NULL);
}
static void importTap(id self, SEL _cmd, id sender) {
    id types = MSG1(CLS("NSArray"), "arrayWithObject:", STR("com.apple.property-list"));
    id picker = ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(
        MSG0(CLS("UIDocumentPickerViewController"), "alloc"),
        S("initWithDocumentTypes:inMode:"), types, (NSInteger)0);
    MSG1(picker, "setDelegate:", gHandler);
    MSG3(gVC, "presentViewController:animated:completion:", picker, (id)(NSInteger)YES, NULL);
}
static void didPick(id self, SEL _cmd, id picker, id urls) {
    id url = MSG0(urls, "firstObject");
    if (!url) return;
    BOOL access = ((BOOL (*)(id, SEL))objc_msgSend)(url, S("startAccessingSecurityScopedResource"));
    id data = MSG1(CLS("NSData"), "dataWithContentsOfURL:", url);
    id dict = ((id (*)(id, SEL, id, NSUInteger, id, id *))objc_msgSend)(
        CLS("NSPropertyListSerialization"), S("propertyListWithData:options:format:error:"),
        data, (NSUInteger)0, NULL, NULL);
    if (access) MSG0(url, "stopAccessingSecurityScopedResource");
    if (!dict || !isKind(dict, "NSDictionary")) {
        showAlert("plistを読み込めませんでした");
        return;
    }
    id d = defaults();
    id keys = MSG0(dict, "allKeys");
    NSUInteger count = ((NSUInteger (*)(id, SEL))objc_msgSend)(keys, S("count"));
    for (NSUInteger i = 0; i < count; i++) {
        id k = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(keys, S("objectAtIndex:"), i);
        MSG2(d, "setObject:forKey:", MSG1(dict, "objectForKey:", k), k);
    }
    MSG0(d, "synchronize");
    showAlert("設定を読み込みました。再起動で反映されます。");
}

// ---------- swizzle helpers ----------
static void swizzle(Class cls, const char *origSel, const char *newSel, IMP imp, const char *types) {
    if (!cls) return;
    Method orig = class_getInstanceMethod(cls, S(origSel));
    if (!orig) return;
    if (!class_addMethod(cls, S(newSel), imp, types)) return;
    Method mine = class_getInstanceMethod(cls, S(newSel));
    if (mine) method_exchangeImplementations(orig, mine);
}
static void swizzleClassMethod(Class cls, const char *origSel, const char *newSel,
                               IMP imp, const char *types) {
    if (!cls) return;
    Class meta = (Class)object_getClass((id)cls);
    Method orig = class_getClassMethod(cls, S(origSel));
    if (!orig || !meta) return;
    if (!class_addMethod(meta, S(newSel), imp, types)) return;
    Method mine = class_getClassMethod(cls, S(newSel));
    if (mine) method_exchangeImplementations(orig, mine);
}
static BOOL methodDefinedInClass(Class cls, const char *sel) {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count; i++) {
        if (strcmp(sel_getName(method_getName(methods[i])), sel) == 0) {
            found = YES;
            break;
        }
    }
    if (methods) free(methods);
    return found;
}

// ---------- ABOUT (developer) section removal ----------
// Installed lazily: at constructor time the upstream tweak's classes may
// not be registered yet, which silently skipped this in 1.9.0.
static NSInteger myRootNumberOfSections(id self, SEL _cmd, id table) {
    NSInteger orig = ((NSInteger (*)(id, SEL, id))objc_msgSend)(
        self, S("ytpOrigRootNumberOfSections:"), table);
    return orig > 0 ? orig - 1 : orig;
}

static id myVarispeedInit(id self, SEL _cmd) {
    id controller = ((id (*)(id, SEL))objc_msgSend)(self, S("ytpOrigVarispeedInit"));
    if (!controller) return controller;
    Class optionClass = objc_getClass("YTVarispeedSwitchControllerOption");
    if (!optionClass) return controller;
    id probe = MSG0((id)optionClass, "alloc");
    if (!responds(probe, "initWithTitle:rate:")) return controller;
    id titles = MSG0(CLS("NSMutableDictionary"), "dictionary");
    id existing = MSG1(controller, "valueForKey:", STR("_options"));
    if (isKind(existing, "NSArray")) {
        NSUInteger n = ((NSUInteger (*)(id, SEL))objc_msgSend)(existing, S("count"));
        for (NSUInteger i = 0; i < n; i++) {
            id option = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
                existing, S("objectAtIndex:"), i);
            if (!responds(option, "rate")) continue;
            float rate = ((float (*)(id, SEL))objc_msgSend)(option, S("rate"));
            id title = responds(option, "title") ? MSG0(option, "title") : NULL;
            if (title) {
                id key = ((id (*)(id, SEL, double))objc_msgSend)(
                    CLS("NSNumber"), S("numberWithDouble:"), (double)rate);
                MSG2(titles, "setObject:forKey:", title, key);
            }
        }
    }
    static const float rates[] = {0.25f, 0.5f, 0.75f, 1.0f, 1.25f, 1.5f,
                                  1.75f, 2.0f, 2.5f, 3.0f, 3.5f, 4.0f,
                                  4.5f, 5.0f, 6.0f, 7.0f, 8.0f, 9.0f, 10.0f};
    id options = MSG0(CLS("NSMutableArray"), "array");
    for (unsigned long i = 0; i < sizeof(rates) / sizeof(rates[0]); i++) {
        id key = ((id (*)(id, SEL, double))objc_msgSend)(
            CLS("NSNumber"), S("numberWithDouble:"), (double)rates[i]);
        id title = MSG1(titles, "objectForKey:", key);
        if (!title) {
            title = ((id (*)(id, SEL, id, double))objc_msgSend)(
                CLS("NSString"), S("stringWithFormat:"), STR("%gx"), (double)rates[i]);
        }
        id option = ((id (*)(id, SEL, id, float))objc_msgSend)(
            MSG0((id)optionClass, "alloc"), S("initWithTitle:rate:"),
            title, rates[i]);
        if (option) MSG1(options, "addObject:", option);
    }
    NSUInteger built = ((NSUInteger (*)(id, SEL))objc_msgSend)(options, S("count"));
    if (built > 0)
        MSG2(controller, "setValue:forKey:", MSG0(options, "copy"), STR("_options"));
    return controller;
}

// ---------- Dynamic Island: hold Now Playing while app is active ----------
// While YouTube is open the Dynamic Island must stay empty. Now Playing
// info is held back (set to nil) whenever the app is active and handed
// back as soon as the app resigns active, so background playback and the
// lock screen keep working. The island hardware itself cannot be hidden
// by an app; this removes the playback content from it.
static id gHeldNowPlaying = NULL;
static BOOL gAppActive = YES;
static void holdNowPlaying(id info) {
    if (gHeldNowPlaying) MSG0(gHeldNowPlaying, "release");
    gHeldNowPlaying = info ? MSG0(info, "retain") : NULL;
}
static void mySetNowPlayingInfo(id self, SEL _cmd, id info) {
    if (gAppActive) {
        holdNowPlaying(info);
        ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigSetNowPlayingInfo:"), NULL);
        return;
    }
    ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigSetNowPlayingInfo:"), info);
}
static void appDidBecomeActive(id self, SEL _cmd, id note) {
    gAppActive = YES;
    Class centerCls = objc_getClass("MPNowPlayingInfoCenter");
    if (!centerCls) return;
    id center = MSG0((id)centerCls, "defaultCenter");
    if (!center) return;
    id current = MSG0(center, "nowPlayingInfo");
    if (current) {
        holdNowPlaying(current);
        if (responds(center, "ytpOrigSetNowPlayingInfo:"))
            ((void (*)(id, SEL, id))objc_msgSend)(center, S("ytpOrigSetNowPlayingInfo:"), NULL);
    }
}
static void appWillResignActive(id self, SEL _cmd, id note) {
    gAppActive = NO;
    if (!gHeldNowPlaying) return;
    Class centerCls = objc_getClass("MPNowPlayingInfoCenter");
    id center = centerCls ? MSG0((id)centerCls, "defaultCenter") : NULL;
    if (center && responds(center, "ytpOrigSetNowPlayingInfo:"))
        ((void (*)(id, SEL, id))objc_msgSend)(
            center, S("ytpOrigSetNowPlayingInfo:"), gHeldNowPlaying);
    holdNowPlaying(NULL);
}

// ---------- speed preset chips: 0.25 / 1.0 / 3 / 5 / 10 ----------
// The speed sheet (slider + 5 chips) is built by the upstream filler
// (YTBAPlaybackRateSelectorMenuSheetFillerBlock) from
// YTIGranularVariableSpeedConfig.defaultPlaybackRateOptionsArray, an
// NSMutableArray of YTIGranularVariableSpeedConfig_PlaybackRateOption
// (label NSString + value int, value = rate * 100). The hardcoded
// defaults are 25/100/125/150/200. YTIPlaybackRateSelectorMenuSheetViewModel
// carries the same options plus defaultPlaybackRateChipLabelsArray.
//
// Both classes are GPB (protobuf) messages: their accessors do not
// exist in the class method list at all and are resolved dynamically
// by GPBMessage on first use. The 1.9.2 hook scanned
// class_copyMethodList for these selectors, found nothing, and never
// installed -- that is why the chips stayed 0.25/1.0/1.25/1.5/2.0.
// Here we force GPB to resolve each accessor (by sending it to a
// throwaway instance), then swizzle the resolved method. The IMP
// rewrites the original array in place (label AND value), so tapping
// a chip applies 3x/5x/10x, not just relabels it. maximumPlaybackRate
// is raised the same way (int x100 on the config, float on the view
// model) so the slider keeps reaching 10x.
static const int kPresetValues[] = {25, 100, 300, 500, 1000};
static const float kPresetRates[] = {0.25f, 1.0f, 3.0f, 5.0f, 10.0f};
static const char *kPresetLabels[] = {"0.25", "1.0", "3", "5", "10"};
static id makePresetOption(int i) {
    Class cls = objc_getClass(
        "YTIGranularVariableSpeedConfig_PlaybackRateOption");
    if (!cls) return NULL;
    id option = MSG0(MSG0((id)cls, "alloc"), "init");
    if (!option) return NULL;
    MSG1(option, "setLabel:", STR(kPresetLabels[i]));
    ((void (*)(id, SEL, NSInteger))objc_msgSend)(
        option, S("setValue:"), (NSInteger)kPresetValues[i]);
    return option;
}
static id normalizePresetArray(id array, BOOL labelsOnly) {
    if (!isKind(array, "NSMutableArray")) return array;
    NSUInteger n = ((NSUInteger (*)(id, SEL))objc_msgSend)(array, S("count"));
    while (n > 5) {
        MSG0(array, "removeLastObject");
        n--;
    }
    for (int i = 0; i < 5; i++) {
        if ((NSUInteger)i < n) {
            id el = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
                array, S("objectAtIndex:"), (NSUInteger)i);
            if (labelsOnly || isKind(el, "NSString")) {
                ((void (*)(id, SEL, NSUInteger, id))objc_msgSend)(
                    array, S("replaceObjectAtIndex:withObject:"),
                    (NSUInteger)i, STR(kPresetLabels[i]));
            } else if (isKind(el, "NSNumber")) {
                id num = ((id (*)(id, SEL, double))objc_msgSend)(
                    CLS("NSNumber"), S("numberWithDouble:"),
                    (double)kPresetRates[i]);
                ((void (*)(id, SEL, NSUInteger, id))objc_msgSend)(
                    array, S("replaceObjectAtIndex:withObject:"),
                    (NSUInteger)i, num);
            } else if (responds(el, "setLabel:") && responds(el, "setValue:")) {
                MSG1(el, "setLabel:", STR(kPresetLabels[i]));
                ((void (*)(id, SEL, NSInteger))objc_msgSend)(
                    el, S("setValue:"), (NSInteger)kPresetValues[i]);
                if (responds(el, "setIsPremiumUpsell:"))
                    MSG1(el, "setIsPremiumUpsell:", (id)(NSInteger)NO);
            } else {
                id option = makePresetOption(i);
                if (option)
                    ((void (*)(id, SEL, NSUInteger, id))objc_msgSend)(
                        array, S("replaceObjectAtIndex:withObject:"),
                        (NSUInteger)i, option);
            }
        } else {
            id el = labelsOnly ? STR(kPresetLabels[i]) : makePresetOption(i);
            if (el) MSG1(array, "addObject:", el);
        }
    }
    return array;
}
static id myPresetOptions(id self, SEL _cmd) {
    id original = ((id (*)(id, SEL))objc_msgSend)(self, S("ytpOrigPresetOptions"));
    return normalizePresetArray(original, NO);
}
static id myPresetChipLabels(id self, SEL _cmd) {
    id original = ((id (*)(id, SEL))objc_msgSend)(self, S("ytpOrigPresetChipLabels"));
    return normalizePresetArray(original, YES);
}
static NSInteger myMaxRateInt(id self, SEL _cmd) {
    NSInteger orig = ((NSInteger (*)(id, SEL))objc_msgSend)(
        self, S("ytpOrigMaxRateInt"));
    return orig < 1000 ? 1000 : orig;
}
static float myMaxRateFloat(id self, SEL _cmd) {
    float orig = ((float (*)(id, SEL))objc_msgSend)(
        self, S("ytpOrigMaxRateFloat"));
    return orig < 10.0f ? 10.0f : orig;
}
// GPB accessors are resolved dynamically; sending the selector to a
// throwaway instance forces GPBMessage to install the real method on
// the class so it can be swizzled like any other method.
static void installGPBMethod(Class cls, const char *sel, const char *origSel,
                             IMP imp, const char *types) {
    if (!cls) return;
    if (class_getInstanceMethod(cls, S(origSel))) return;
    if (!class_getInstanceMethod(cls, S(sel))) {
        id probe = MSG0(MSG0((id)cls, "alloc"), "init");
        if (probe) {
            (void)((id (*)(id, SEL))objc_msgSend)(probe, S(sel));
            MSG0(probe, "release");
        }
    }
    if (class_getInstanceMethod(cls, S(sel)))
        swizzle(cls, sel, origSel, imp, types);
}
static BOOL gSpeedHooksInstalled = NO;
static void installSpeedHooks(void) {
    if (gSpeedHooksInstalled) return;
    Class granular = objc_getClass("YTIGranularVariableSpeedConfig");
    Class viewModel = objc_getClass("YTIPlaybackRateSelectorMenuSheetViewModel");
    if (!granular && !viewModel) return;
    installGPBMethod(granular, "defaultPlaybackRateOptionsArray",
                     "ytpOrigPresetOptions", (IMP)myPresetOptions, "@@:");
    installGPBMethod(granular, "maximumPlaybackRate",
                     "ytpOrigMaxRateInt", (IMP)myMaxRateInt, "i@:");
    installGPBMethod(viewModel, "defaultPlaybackRateOptionsArray",
                     "ytpOrigPresetOptions", (IMP)myPresetOptions, "@@:");
    installGPBMethod(viewModel, "defaultPlaybackRateChipLabelsArray",
                     "ytpOrigPresetChipLabels", (IMP)myPresetChipLabels, "@@:");
    installGPBMethod(viewModel, "maximumPlaybackRate",
                     "ytpOrigMaxRateFloat", (IMP)myMaxRateFloat, "f@:");
    if (granular && viewModel) gSpeedHooksInstalled = YES;
}

// ---------- download formats: Photos-compatible only ----------
// Downloads auto-add to Photos (1.9.2 seed), but the upstream format
// list also offers VP9/AV1 video and Opus audio (webm), which Photos
// rejects on import (PHPhotosErrorDomain 3302) and which then stay in
// the library as files Photos cannot play. Every download path
// (SABR / TV client / Direct, video / audio / Shorts / playlists)
// builds its choices from +[YTKACEStreamResolver
// optionsFromPlayerResponse:], so filtering that one list keeps every
// downloaded file H.264/HEVC + AAC in an mp4 container. YouTube only
// serves H.264 up to 1080p, so 1440p/2160p (VP9/AV1 only) no longer
// appear; at the same resolution H.264 was already preferred upstream.
// This is not a seed: it always applies, including for users updating
// from 1.9.2, and there is no setting that brings the excluded formats
// back. If a video somehow has no compatible video (or audio) format
// at all, the original list for that kind is kept so the download
// itself does not break.
static BOOL mimeIsPhotosCompatible(const char *mime) {
    if (!mime || !mime[0]) return NO;
    if (strstr(mime, "webm") || strstr(mime, "vp09") || strstr(mime, "vp9") ||
        strstr(mime, "av01") || strstr(mime, "opus"))
        return NO;
    if (strncmp(mime, "audio/mp4", 9) == 0) return YES;
    if (strncmp(mime, "video/mp4", 9) == 0) {
        if (!strstr(mime, "codecs=")) return YES;
        return strstr(mime, "avc1") || strstr(mime, "hvc1") ||
               strstr(mime, "hev1");
    }
    return NO;
}
static id myStreamOptions(id self, SEL _cmd, id playerResponse) {
    id options = ((id (*)(id, SEL, id))objc_msgSend)(
        self, S("ytpOrigStreamOptions:"), playerResponse);
    if (!isKind(options, "NSArray")) return options;
    NSUInteger n = ((NSUInteger (*)(id, SEL))objc_msgSend)(options, S("count"));
    if (n == 0) return options;
    id kept = MSG0(CLS("NSMutableArray"), "array");
    NSUInteger keptVideo = 0, keptAudio = 0, origVideo = 0, origAudio = 0;
    for (NSUInteger i = 0; i < n; i++) {
        id option = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
            options, S("objectAtIndex:"), i);
        id mime = responds(option, "mimeType") ? MSG0(option, "mimeType") : NULL;
        id lower = mime ? MSG0(mime, "lowercaseString") : NULL;
        const char *m = CSTR(lower);
        BOOL isAudio = strncmp(m, "audio/", 6) == 0;
        if (isAudio) origAudio++; else origVideo++;
        if (mimeIsPhotosCompatible(m)) {
            MSG1(kept, "addObject:", option);
            if (isAudio) keptAudio++; else keptVideo++;
        }
    }
    if ((origVideo == 0 || keptVideo > 0) && (origAudio == 0 || keptAudio > 0))
        return MSG0(kept, "copy");
    // No compatible format of one kind: keep the originals of that kind
    // (download still works; Photos import may fall back to the library).
    id out = MSG0(CLS("NSMutableArray"), "array");
    for (NSUInteger i = 0; i < n; i++) {
        id option = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
            options, S("objectAtIndex:"), i);
        id mime = responds(option, "mimeType") ? MSG0(option, "mimeType") : NULL;
        id lower = mime ? MSG0(mime, "lowercaseString") : NULL;
        const char *m = CSTR(lower);
        BOOL isAudio = strncmp(m, "audio/", 6) == 0;
        BOOL kindHasCompatible = isAudio ? keptAudio > 0 : keptVideo > 0;
        if (!kindHasCompatible || mimeIsPhotosCompatible(m))
            MSG1(out, "addObject:", option);
    }
    return MSG0(out, "copy");
}
static void installDownloadFormatHook(void) {
    Class resolver = objc_getClass("YTKACEStreamResolver");
    if (!resolver) return;
    if (responds((id)resolver, "ytpOrigStreamOptions:")) return;
    swizzleClassMethod(resolver, "optionsFromPlayerResponse:",
                       "ytpOrigStreamOptions:", (IMP)myStreamOptions, "@@:@");
}

// ---------- native settings items: brand + developer row ----------
// The settings screen in the sidebar layout is YouTube's own settings
// UI, populated through YTSettingsSectionItem factory methods by the
// upstream tweak. Its footer ("YTKACE 1.2.2 • YouTube 21.50.4 • ...")
// and developer row ("夏村洋平 / 開発者") never pass through
// UILabel setText: in a form the label hook can fix, so both are
// handled at item creation: titles/descriptions are brand-fixed, and
// the developer item is dropped entirely (the factory returning nil
// is already handled by the caller). The export/import buttons are
// our own floating buttons and are unaffected.
static BOOL isDeveloperItem(id title, id description) {
    const char *t = CSTR(title);
    const char *d = CSTR(description);
    BOOL nameMatch = strcmp(t, "itzzace") == 0 || strcmp(t, "夏村洋平") == 0;
    BOOL descMatch = strcmp(d, "Developer") == 0 || strcmp(d, "開発者") == 0;
    return nameMatch && descMatch;
}
static id mySectionItemPlain(id self, SEL _cmd, id title, id identifier,
                             id detailBlock, id selectBlock) {
    if (isDeveloperItem(title, NULL)) return NULL;
    return ((id (*)(id, SEL, id, id, id, id))objc_msgSend)(
        self, S("ytpOrigSectionItemPlain:accessibilityIdentifier:detailTextBlock:selectBlock:"),
        brandFixed(title), identifier, detailBlock, selectBlock);
}
static id mySectionItemDescribed(id self, SEL _cmd, id title, id description,
                                 id identifier, id detailBlock, id selectBlock) {
    if (isDeveloperItem(title, description)) return NULL;
    return ((id (*)(id, SEL, id, id, id, id, id))objc_msgSend)(
        self, S("ytpOrigSectionItemDescribed:titleDescription:accessibilityIdentifier:detailTextBlock:selectBlock:"),
        brandFixed(title), brandFixed(description), identifier,
        detailBlock, selectBlock);
}
static id myGroupTitle(id self, SEL _cmd, NSUInteger type) {
    id title = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
        self, S("ytpOrigGroupTitle:"), type);
    return brandFixed(title);
}
static id myDeviceInfoText(id self, SEL _cmd) {
    id text = ((id (*)(id, SEL))objc_msgSend)(self, S("ytpOrigDeviceInfoText"));
    return brandFixed(text);
}
static void installNativeSettingsHooks(void) {
    Class item = objc_getClass("YTSettingsSectionItem");
    if (item && !responds((id)item,
            "ytpOrigSectionItemPlain:accessibilityIdentifier:detailTextBlock:selectBlock:")) {
        swizzleClassMethod(item,
            "itemWithTitle:accessibilityIdentifier:detailTextBlock:selectBlock:",
            "ytpOrigSectionItemPlain:accessibilityIdentifier:detailTextBlock:selectBlock:",
            (IMP)mySectionItemPlain, "@@:@@@");
        swizzleClassMethod(item,
            "itemWithTitle:titleDescription:accessibilityIdentifier:detailTextBlock:selectBlock:",
            "ytpOrigSectionItemDescribed:titleDescription:accessibilityIdentifier:detailTextBlock:selectBlock:",
            (IMP)mySectionItemDescribed, "@@:@@@@");
    }
    Class group = objc_getClass("YTSettingsGroupData");
    if (group && !responds(group, "ytpOrigGroupTitle:"))
        swizzle(group, "titleForSettingGroupType:", "ytpOrigGroupTitle:",
                (IMP)myGroupTitle, "@@:Q");
    Class root = objc_getClass("YTKACERootOptionsController");
    if (root && !responds(root, "ytpOrigDeviceInfoText"))
        swizzle(root, "deviceInformationText", "ytpOrigDeviceInfoText",
                (IMP)myDeviceInfoText, "@@:");
}

// ---------- late hook installation ----------
static BOOL gLateHooksInstalled = NO;
static void installLateHooks(void) {
    if (gLateHooksInstalled) return;
    gLateHooksInstalled = YES;
    Class root = objc_getClass("YTKACERootOptionsController");
    if (root) {
        swizzle(root, "numberOfSectionsInTableView:", "ytpOrigRootNumberOfSections:",
                (IMP)myRootNumberOfSections, "q@:@");
    }
    Class varispeed = objc_getClass("YTVarispeedSwitchControllerImpl");
    if (varispeed) {
        swizzle(varispeed, "init", "ytpOrigVarispeedInit",
                (IMP)myVarispeedInit, "@@:");
    }
    installSpeedHooks();
    installDownloadFormatHook();
    installNativeSettingsHooks();
}

// ---------- settings buttons / welcome link hiding ----------
typedef struct { double x, y, w, h; } YTPRect;
static void hideWelcomeLinks(id view, int depth) {
    if (!view || depth > 10) return;
    if (isKind(view, "UIButton")) {
        id title = ((id (*)(id, SEL, NSInteger))objc_msgSend)(view, S("titleForState:"), (NSInteger)0);
        const char *tt = CSTR(title);
        if (strstr(tt, "GitHub") || strstr(tt, "Telegram"))
            MSG1(view, "setHidden:", (id)(NSInteger)YES);
    }
    id subs = MSG0(view, "subviews");
    NSUInteger n = subs ? ((NSUInteger (*)(id, SEL))objc_msgSend)(subs, S("count")) : 0;
    for (NSUInteger i = 0; i < n; i++) {
        id sub = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(subs, S("objectAtIndex:"), i);
        hideWelcomeLinks(sub, depth + 1);
    }
}
static id makeFloatingButton(const char *title, SEL action, double x, double y) {
    id btn = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
        CLS("UIButton"), S("buttonWithType:"), (NSInteger)1); // System
    YTPRect frame = {x, y, 86, 40};
    ((void (*)(id, SEL, YTPRect))objc_msgSend)(btn, S("setFrame:"), frame);
    ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(btn, S("setTitle:forState:"), STR(title), (NSInteger)0);
    id font = ((id (*)(id, SEL, double, double))objc_msgSend)(
        CLS("UIFont"), S("systemFontOfSize:weight:"), 15.0, 0.3);
    id label = MSG0(btn, "titleLabel");
    if (label && font) MSG1(label, "setFont:", font);
    id white = MSG0(CLS("UIColor"), "whiteColor");
    ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(btn, S("setTitleColor:forState:"), white, (NSInteger)0);
    id bg = ((id (*)(id, SEL, double, double))objc_msgSend)(
        CLS("UIColor"), S("colorWithWhite:alpha:"), 0.22, 0.92);
    MSG1(btn, "setBackgroundColor:", bg);
    id layer = MSG0(btn, "layer");
    if (layer) {
        ((void (*)(id, SEL, double))objc_msgSend)(layer, S("setCornerRadius:"), 20.0);
        MSG1(layer, "setMasksToBounds:", (id)(NSInteger)YES);
    }
    ((void (*)(id, SEL, id, SEL, NSUInteger))objc_msgSend)(
        btn, S("addTarget:action:forControlEvents:"), gHandler, action, (NSUInteger)(1 << 6));
    MSG1(btn, "setAutoresizingMask:", (id)(NSInteger)(1 | 8));
    return btn;
}
static void myViewDidAppear(id self, SEL _cmd, BOOL animated) {
    ((void (*)(id, SEL, BOOL))objc_msgSend)(self, S("ytpOrigViewDidAppear:"), animated);
    installLateHooks();
    const char *cls = object_getClassName(self);
    if (strcmp(cls, "YTKACEWelcomeController") == 0) {
        hideWelcomeLinks(MSG0(self, "view"), 0);
        return;
    }
    // Show the export/import buttons on every settings page, not only
    // the root: in the sidebar layout the root may never be the visible
    // page, which made the buttons impossible to find in 1.9.1.
    BOOL isSettingsPage =
        strcmp(cls, "YTKACERootOptionsController") == 0 ||
        strcmp(cls, "YTKACEOptionsController") == 0 ||
        strcmp(cls, "YTKACEDownloadsController") == 0 ||
        strcmp(cls, "YTKACEExperimentsController") == 0 ||
        strcmp(cls, "YTKACETabEditorController") == 0;
    if (!isSettingsPage) return;
    gVC = self;
    id view = MSG0(self, "view");
    if (!view) return;
    id table = responds(self, "tableView") ? MSG0(self, "tableView") : NULL;
    if (table) MSG0(table, "reloadData");
    id existing = ((id (*)(id, SEL, NSInteger))objc_msgSend)(view, S("viewWithTag:"), (NSInteger)0x59545031);
    if (existing) {
        MSG1(view, "bringSubviewToFront:", existing);
        id second = ((id (*)(id, SEL, NSInteger))objc_msgSend)(view, S("viewWithTag:"), (NSInteger)0x59545032);
        if (second) MSG1(view, "bringSubviewToFront:", second);
        return;
    }
    YTPRect bounds = ((YTPRect (*)(id, SEL))objc_msgSend)(view, S("bounds"));
    double w = bounds.w > 0 ? bounds.w : 390;
    double h = bounds.h > 0 ? bounds.h : 700;
    double bx = w - 196;
    if (bx < 8) bx = 8;
    id exportBtn = makeFloatingButton("書き出し", S("ytpExport:"), bx, h - 170);
    MSG1(exportBtn, "setTag:", (id)(NSInteger)0x59545031);
    id importBtn = makeFloatingButton("読み込み", S("ytpImport:"), bx + 94, h - 170);
    MSG1(importBtn, "setTag:", (id)(NSInteger)0x59545032);
    MSG1(view, "addSubview:", exportBtn);
    MSG1(view, "addSubview:", importBtn);
    MSG1(view, "bringSubviewToFront:", exportBtn);
    MSG1(view, "bringSubviewToFront:", importBtn);
}

__attribute__((constructor))
static void init(void) {
    Class handlerCls = objc_allocateClassPair(objc_getClass("NSObject"), "YTPAddOnHandler", 0);
    if (handlerCls) {
        class_addMethod(handlerCls, S("ytpExport:"), (IMP)exportTap, "v@:@");
        class_addMethod(handlerCls, S("ytpImport:"), (IMP)importTap, "v@:@");
        class_addMethod(handlerCls, S("documentPicker:didPickDocumentsAtURLs:"), (IMP)didPick, "v@:@@");
        class_addMethod(handlerCls, S("ytpAppDidBecomeActive:"), (IMP)appDidBecomeActive, "v@:@");
        class_addMethod(handlerCls, S("ytpAppWillResignActive:"), (IMP)appWillResignActive, "v@:@");
        objc_registerClassPair(handlerCls);
        gHandler = MSG0((id)handlerCls, "new");
    }
    swizzle(objc_getClass("MPNowPlayingInfoCenter"), "setNowPlayingInfo:",
            "ytpOrigSetNowPlayingInfo:", (IMP)mySetNowPlayingInfo, "v@:@");
    {
        id app = MSG0(CLS("UIApplication"), "sharedApplication");
        if (app) {
            NSInteger state = ((NSInteger (*)(id, SEL))objc_msgSend)(app, S("applicationState"));
            gAppActive = state == 0;
        }
        id nc = MSG0(CLS("NSNotificationCenter"), "defaultCenter");
        if (nc && gHandler) {
            ((void (*)(id, SEL, id, SEL, id, id))objc_msgSend)(
                nc, S("addObserver:selector:name:object:"), gHandler,
                S("ytpAppDidBecomeActive:"),
                STR("UIApplicationDidBecomeActiveNotification"), NULL);
            ((void (*)(id, SEL, id, SEL, id, id))objc_msgSend)(
                nc, S("addObserver:selector:name:object:"), gHandler,
                S("ytpAppWillResignActive:"),
                STR("UIApplicationWillResignActiveNotification"), NULL);
        }
    }
    swizzle(objc_getClass("UIViewController"), "viewDidAppear:", "ytpOrigViewDidAppear:",
            (IMP)myViewDidAppear, "v@:c");
    swizzle(objc_getClass("UIViewController"), "setTitle:", "ytpOrigVCSetTitle:",
            (IMP)myVCSetTitle, "v@:@");
    swizzle(objc_getClass("UINavigationItem"), "setTitle:", "ytpOrigNavSetTitle:",
            (IMP)myNavSetTitle, "v@:@");
    swizzle(objc_getClass("UILabel"), "setText:", "ytpOrigLabelSetText:",
            (IMP)myLabelSetText, "v@:@");
    swizzle(objc_getClass("NSString"), "hasPrefix:", "ytpOrigHasPrefix:",
            (IMP)myHasPrefix, "c@:@");
    swizzle(objc_getClass("NSString"), "isEqualToString:", "ytpOrigIsEqualToString:",
            (IMP)myIsEqualToString, "c@:@");
    swizzle(objc_getClass("NSBundle"), "objectForInfoDictionaryKey:", "ytpOrigObjectForInfoKey:",
            (IMP)myObjectForInfoKey, "@@:@");
    swizzle(objc_getClass("NSBundle"), "infoDictionary", "ytpOrigInfoDictionary",
            (IMP)myInfoDictionary, "@@:");
    swizzleClassMethod(objc_getClass("NSURL"), "URLWithString:", "ytpOrigURLWithString:",
                       (IMP)myURLWithString, "@@:@");
    swizzleClassMethod(objc_getClass("NSURL"), "URLWithString:relativeToURL:",
                       "ytpOrigURLWithString:relativeToURL:",
                       (IMP)myURLWithStringRelative, "@@:@@");
    // The upstream dylib may already be loaded; if not, the late-hook
    // pass on first viewDidAppear installs this instead.
    installDownloadFormatHook();
    installNativeSettingsHooks();
    installSpeedHooks();

    id d = defaults();
    if (d) {
        id key = STR("YTKACE.Preference.App.UpdateAlerts");
        if (!MSG1(d, "objectForKey:", key))
            MSG2(d, "setObject:forKey:", MSG1(CLS("NSNumber"), "numberWithBool:", (id)(NSInteger)NO), key);
        // One-time safety seed (1.9.1): bundled extra tweaks start OFF so
        // their filtering / A/B-flag changes cannot break the home feed
        // or playback. The user can turn each one on in settings; this
        // seed never runs again after the marker is set.
        id marker = STR("YTP.Seeded191");
        if (!MSG1(d, "objectForKey:", marker)) {
            const char *offKeys[] = {
                "EnabledYTABC",
                "DEMC_enabled",
                "GonerinoEnabled",
                "GonerinoCheckForUpdates",
                "fixCasting_enabled",
                NULL
            };
            id no = MSG1(CLS("NSNumber"), "numberWithBool:", (id)(NSInteger)NO);
            for (int i = 0; offKeys[i]; i++)
                MSG2(d, "setObject:forKey:", no, STR(offKeys[i]));
            MSG2(d, "setObject:forKey:",
                 MSG1(CLS("NSNumber"), "numberWithBool:", (id)(NSInteger)YES), marker);
            MSG0(d, "synchronize");
        }
        // One-time seed (1.9.2): downloads auto-add to Photos
        // (SaveLocation 1 = Photos for video and audio), the Shorts
        // Ask (sparkle) / Save / Remix buttons start hidden, and
        // Premium promos start blocked. Runs once; every value can be
        // changed again in settings afterwards.
        id marker192 = STR("YTP.Seeded192");
        if (!MSG1(d, "objectForKey:", marker192)) {
            id photos = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
                CLS("NSNumber"), S("numberWithInteger:"), (NSInteger)1);
            MSG2(d, "setObject:forKey:", photos,
                 STR("YTKACE.Preference.Downloads.SaveLocation"));
            MSG2(d, "setObject:forKey:", photos,
                 STR("YTKACE.Preference.Downloads.AudioSaveLocation"));
            id yes = MSG1(CLS("NSNumber"), "numberWithBool:", (id)(NSInteger)YES);
            const char *onKeys[] = {
                "YTKACE.Preference.Shorts.TopAskHidden",
                "YTKACE.Preference.Shorts.AskHidden",
                "YTKACE.Preference.Shorts.SaveHidden",
                "YTKACE.Preference.Shorts.RemixHidden",
                "YTKACE.Preference.Ads.PremiumPromosHidden",
                NULL
            };
            for (int i = 0; onKeys[i]; i++)
                MSG2(d, "setObject:forKey:", yes, STR(onKeys[i]));
            MSG2(d, "setObject:forKey:", yes, marker192);
            MSG0(d, "synchronize");
        }
    }
}
