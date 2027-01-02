// YouTubePro add-on dylib (Japanese edition).
// - Settings plist export/import buttons (YouTubePro.plist, old names
//   readable). 1.10.7: export/import limited to YouTubePro/tweak
//   domains and tweak keys only (never the container host's or other
//   apps' domains), and secret-key filtering is recursive so nested
//   dictionaries/arrays cannot smuggle tokens etc. through.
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
// - Seeds: video downloads auto-add to Photos, Shorts Ask/Save/Remix
//   hidden, Premium promos hidden
// - Audio downloads (1.10.3): pure AAC/m4a (no video track, no artwork
//   video conversion, never Photos); first audio download asks for a
//   Files folder (UIDocumentPicker) and later downloads auto-save
//   there via a security-scoped bookmark. Video stays Photos.
//   1.10.4: picking a folder test-writes a probe file immediately,
//   the picked URL is kept for the session and its path stored as a
//   fallback, and every save outcome (success folder / failure
//   reason) is shown instead of failing silently -- on device the
//   folder was chosen but nothing was saved and nothing was said.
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
    {"YTUHD", "高画質解放"},
    {"YTVideoOverlay", "動画オーバーレイ"},
    {"YouMute", "ミュートボタン"},
    {"YTGIFBar", "GIFバー"},
    {"Block Filter", "ブロックフィルター"},
    {"A/B settings", "A/Bテスト設定"},
    {"Content Keeper", "コンテンツ保持"},
    {"Video Overlay", "動画オーバーレイ"},
    {"UHD Unlock", "高画質解放"},
    {"Mute Button", "ミュートボタン"},
    {"Extra Tweaks", "追加機能"},
    {"Enable YTGIFBar", "GIFバーを有効にする"},
    {"Scrubber Size", "つまみの大きさ"},
    {"No image selected", "画像が選択されていません"},
    {"Restore Pikatchu Default", "既定のGIFに戻す"},
    {"Use Pikatchu GIF by Default", "既定のGIFを使う"},
    {NULL, NULL}
};
static const char *kReplace[][2] = {
    {"YTKACE", "YouTubePro"},
    {"itzzace", "夏村洋平"},
    {"YTABConfig", "A/Bテスト設定"},
    {"Gonerino", "ブロックフィルター"},
    {"YTweaks", "追加調整"},
    {"DontEatMyContent", "コンテンツ保持"},
    {"YTVideoOverlay tweak", "動画オーバーレイ設定"},
    {"YTVideoOverlay", "動画オーバーレイ"},
    {"YTGIFBar", "GIFバー"},
    {"Block Filter", "ブロックフィルター"},
    {"A/B settings", "A/Bテスト設定"},
    {"Content Keeper", "コンテンツ保持"},
    {"Video Overlay", "動画オーバーレイ"},
    {"UHD Unlock", "高画質解放"},
    {"Mute Button", "ミュートボタン"},
    {"Extra Tweaks", "追加機能"},
    {"YTUHD", "高画質解放"},
    {"YouMute", "ミュートボタン"},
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
    id ok = MSG3(CLS("UIAlertAction"), "actionWithTitle:style:handler:", STR("閉じる"), (id)(NSInteger)0, NULL);
    MSG1(alert, "addAction:", ok);
    MSG3(gVC, "presentViewController:animated:completion:", alert, (id)(NSInteger)YES, NULL);
}
static id defaults(void) { return MSG0(CLS("NSUserDefaults"), "standardUserDefaults"); }

// All-settings export (1.10.0), hardened in 1.10.7 after review:
// the 1.10.0 version enumerated EVERY persistent defaults domain and
// restored any domain name found in an imported file into its own
// suite, so inside a container host (AppNext) the host's own settings
// -- or another guest app's -- could be exported and overwritten.
// Secret-key filtering also only looked at top-level keys, so a
// nested dictionary/array could carry tokens through untouched.
// Now: domains are allow-listed to the YouTube app domain and
// tweak-named suites, keys are limited to tweak-looking keys --
// ALL tweak settings, not a hand-picked subset (the export stays
// "all settings" as requested) -- (all
// bundled tweaks store settings in the standard defaults, verified
// against the 1.10.6 dylibs), and sanitizing recurses into nested
// dictionaries and arrays on both export and import. Old flat-format
// plists (incl. old names) still import through the flat path, with
// the same key/domain limits applied.
static BOOL isSecretKey(id key) {
    id lower = MSG0(key, "lowercaseString");
    const char *t = CSTR(lower);
    static const char *bad[] = {
        "token", "password", "passwd", "cookie", "secret", "credential",
        "session", "auth", "apikey", "api_key", "privatekey", NULL
    };
    for (int i = 0; bad[i]; i++) if (strstr(t, bad[i])) return YES;
    // Audio save folder bookmark/name/path are device-specific
    // (1.10.3): never export or import them, so a plist from another
    // device cannot break this device's folder access.
    if (strstr(t, "audiofolder")) return YES;
    if (strncmp(t, "apple", 5) == 0) return YES;
    if (strncmp(t, "ns", 2) == 0 && strstr(t, "domain")) return YES;
    return NO;
}
// Keys the bundled tweaks actually use (from the 1.10.6 dylibs and
// this add-on's seeds). Anything else in the standard defaults --
// the host app's or YouTube's own keys -- is not ours to move.
static BOOL isTweakKey(id key) {
    const char *t = CSTR(key);
    static const char *marks[] = {
        "YTKACE", "YTP.", "YT", "You", "Gonerino", "DEMC",
        "fixCasting", "ytgifbar", "lowContrast", "fakeBrightness",
        "hideAISummaries", "virtualBezel", NULL
    };
    for (int i = 0; marks[i]; i++) if (strstr(t, marks[i])) return YES;
    return NO;
}
// Domains we may read from / write to: the YouTube app domain plus
// suites named after the bundled tweaks. The container host's domain
// and every other app's domain are refused in both directions.
static BOOL isAllowedDomain(id name) {
    if (!name || !isKind(name, "NSString")) return NO;
    if (strcmp(CSTR(name), "com.google.ios.youtube") == 0) return YES;
    id lower = MSG0(name, "lowercaseString");
    const char *t = CSTR(lower);
    static const char *marks[] = {
        "ytkace", "youtubepro", "ytabc", "ytweaks", "gonerino",
        "donteatmycontent", "ytvideooverlay", "ytuhd", "youmute",
        "ytgifbar", "yougroupsettings", NULL
    };
    for (int i = 0; marks[i]; i++) if (strstr(t, marks[i])) return YES;
    return NO;
}
// Deep-copy a plist value dropping secret-looking keys at every
// nesting level. Non-plist values and overly deep nesting are
// dropped (NULL) rather than passed through.
static id sanitizedValue(id v, int depth) {
    if (!v || depth > 8) return NULL;
    if (isKind(v, "NSDictionary")) {
        id out = MSG0(CLS("NSMutableDictionary"), "dictionary");
        id keys = MSG0(v, "allKeys");
        NSUInteger count = ((NSUInteger (*)(id, SEL))objc_msgSend)(keys, S("count"));
        for (NSUInteger i = 0; i < count; i++) {
            id k = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(keys, S("objectAtIndex:"), i);
            if (!isKind(k, "NSString") || isSecretKey(k)) continue;
            id sv = sanitizedValue(MSG1(v, "objectForKey:", k), depth + 1);
            if (sv) MSG2(out, "setObject:forKey:", sv, k);
        }
        return out;
    }
    if (isKind(v, "NSArray")) {
        id out = MSG0(CLS("NSMutableArray"), "array");
        NSUInteger count = ((NSUInteger (*)(id, SEL))objc_msgSend)(v, S("count"));
        for (NSUInteger i = 0; i < count; i++) {
            id item = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(v, S("objectAtIndex:"), i);
            id sv = sanitizedValue(item, depth + 1);
            if (sv) MSG1(out, "addObject:", sv);
        }
        return out;
    }
    if (isKind(v, "NSString") || isKind(v, "NSNumber") ||
        isKind(v, "NSData") || isKind(v, "NSDate"))
        return v;
    return NULL;
}
static id filteredSettings(id source) {
    id out = MSG0(CLS("NSMutableDictionary"), "dictionary");
    if (!source || !isKind(source, "NSDictionary")) return out;
    id keys = MSG0(source, "allKeys");
    NSUInteger count = ((NSUInteger (*)(id, SEL))objc_msgSend)(keys, S("count"));
    for (NSUInteger i = 0; i < count; i++) {
        id k = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(keys, S("objectAtIndex:"), i);
        if (!isKind(k, "NSString") || isSecretKey(k) || !isTweakKey(k)) continue;
        id v = sanitizedValue(MSG1(source, "objectForKey:", k), 0);
        if (v) MSG2(out, "setObject:forKey:", v, k);
    }
    return out;
}
static id allSettingsExport(void) {
    id d = defaults();
    id domains = MSG0(CLS("NSMutableDictionary"), "dictionary");
    id flat = MSG0(CLS("NSMutableDictionary"), "dictionary");
    // Only allow-listed domains (YouTube app domain + tweak suites);
    // the container host's and other apps' domains are never read.
    id names = NULL;
    if (responds(d, "persistentDomainNames"))
        names = MSG0(d, "persistentDomainNames");
    if (names && isKind(names, "NSArray")) {
        NSUInteger count = ((NSUInteger (*)(id, SEL))objc_msgSend)(names, S("count"));
        for (NSUInteger i = 0; i < count; i++) {
            id name = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(names, S("objectAtIndex:"), i);
            if (!isAllowedDomain(name)) continue;
            id dom = filteredSettings(MSG1(d, "persistentDomainForName:", name));
            if (((NSUInteger (*)(id, SEL))objc_msgSend)(dom, S("count")) == 0) continue;
            MSG2(domains, "setObject:forKey:", dom, name);
            MSG1(flat, "addEntriesFromDictionary:", dom);
        }
    }
    // Tweak settings live in the standard defaults (whose persistent
    // domain is the host's inside a container), so also take the
    // tweak-looking keys from dictionaryRepresentation. Host/YouTube
    // keys and registration/global values stay behind.
    id merged = filteredSettings(MSG0(d, "dictionaryRepresentation"));
    MSG1(flat, "addEntriesFromDictionary:", merged);
    id out = MSG0(CLS("NSMutableDictionary"), "dictionary");
    MSG2(out, "setObject:forKey:",
         ((id (*)(id, SEL, NSInteger))objc_msgSend)(CLS("NSNumber"), S("numberWithInteger:"), (NSInteger)3),
         STR("__YouTubeProSettingsVersion"));
    MSG2(out, "setObject:forKey:", flat, STR("settings"));
    MSG2(out, "setObject:forKey:", domains, STR("domains"));
    // Flat copy at top level too, so older builds can still read the
    // file as a plain settings dictionary.
    MSG1(out, "addEntriesFromDictionary:", flat);
    return out;
}

static void exportTap(id self, SEL _cmd, id sender) {
    id dict = allSettingsExport();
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
static BOOL audioFolderDidPick(id urls); // defined with audio folder code below
static void audioFolderPickerCancelled(void);
static void didPick(id self, SEL _cmd, id picker, id urls) {
    if (audioFolderDidPick(urls)) return;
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
    // New format: restore each allow-listed domain into its own
    // suite, then the merged flat settings into the standard
    // defaults. Domains outside the allow-list (container host,
    // other apps) are skipped entirely -- never redirected into the
    // standard defaults. Old format (flat dictionary, incl. old-name
    // plists) falls through to the flat path below, with the same
    // tweak-key and recursive secret filtering applied.
    NSUInteger imported = 0;
    id domains = MSG1(dict, "objectForKey:", STR("domains"));
    if (domains && isKind(domains, "NSDictionary")) {
        id names = MSG0(domains, "allKeys");
        NSUInteger dc = ((NSUInteger (*)(id, SEL))objc_msgSend)(names, S("count"));
        for (NSUInteger i = 0; i < dc; i++) {
            id name = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(names, S("objectAtIndex:"), i);
            id dom = MSG1(domains, "objectForKey:", name);
            if (!isAllowedDomain(name) || !isKind(dom, "NSDictionary")) continue;
            id suite = ((id (*)(id, SEL, id))objc_msgSend)(
                MSG0(CLS("NSUserDefaults"), "alloc"), S("initWithSuiteName:"), name);
            if (!suite) continue;
            id target = suite;
            id clean = filteredSettings(dom);
            id ks = MSG0(clean, "allKeys");
            NSUInteger kc = ((NSUInteger (*)(id, SEL))objc_msgSend)(ks, S("count"));
            for (NSUInteger j = 0; j < kc; j++) {
                id k = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(ks, S("objectAtIndex:"), j);
                MSG2(target, "setObject:forKey:", MSG1(clean, "objectForKey:", k), k);
                imported++;
            }
            MSG0(target, "synchronize");
        }
    }
    id flat = MSG1(dict, "objectForKey:", STR("settings"));
    id source = (flat && isKind(flat, "NSDictionary")) ? flat : dict;
    id clean = filteredSettings(source);
    id keys = MSG0(clean, "allKeys");
    NSUInteger count = ((NSUInteger (*)(id, SEL))objc_msgSend)(keys, S("count"));
    for (NSUInteger i = 0; i < count; i++) {
        id k = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(keys, S("objectAtIndex:"), i);
        if (strcmp(CSTR(k), "__YouTubeProSettingsVersion") == 0) continue;
        MSG2(d, "setObject:forKey:", MSG1(clean, "objectForKey:", k), k);
        imported++;
    }
    MSG0(d, "synchronize");
    if (imported == 0)
        showAlert("読み込める設定がありませんでした。");
    else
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
// The speed sheet (slider + 5 chips) is built by
// +[YTIPlaybackRateSelectorMenuSheetViewModel
// playbackRateSelectorMenuSheetViewModelWithConfig:] from a
// YTIGranularVariableSpeedConfig: it reads maximum/minimum/stepSize
// (ints, rate * 100) and enumerates defaultPlaybackRateOptionsArray
// (YTIGranularVariableSpeedConfig_PlaybackRateOption, label NSString +
// value int; hardcoded defaults 25/100/125/150/200 with labels
// "0.25"/"1.0"/"1.25"/"1.5"/"2.0" in
// +defaultGranularVariableSpeedConfig), building one
// YTIPlaybackRateOptionViewModel renderer per option. The chip value
// comes from option.value / 100, so rewriting label AND value makes
// tapping a chip apply 3x/5x/10x, not just relabel it.
//
// DO NOT hook the view model's own defaultPlaybackRateOptionsArray:
// despite the identical selector name, that array holds YTIRenderer
// objects the builder addObject:s into it one by one. 1.9.4/1.9.5
// hooked it and normalized it like the config array, which replaced
// renderers with PlaybackRateOption objects and removed renderers
// again on the next getter call; the sheet then never presented
// (gear menu closed, no sheet). The view model's maximumPlaybackRate
// is a float derived from config.maximumPlaybackRate / 100 in the
// builder, so raising the config int to 1000 keeps the slider at 10x
// without touching the view model at all. There is also no compiled
// call site for defaultPlaybackRateChipLabelsArray in the binary.
//
// The config class is a GPB (protobuf) message: its accessors do not
// exist in the class method list and are resolved dynamically by
// GPBMessage on first use (block IMPs capturing the field descriptor,
// so they do not depend on _cmd and swizzle like normal methods).
// The 1.9.2 hook scanned class_copyMethodList for these selectors,
// found nothing, and never installed -- that is why the chips stayed
// 0.25/1.0/1.25/1.5/2.0. Here we force GPB to resolve each accessor
// (by sending it to a throwaway instance), then swizzle it.
//
// The rewrite is deliberately narrow so the sheet always opens:
// only a complete list of exactly 5 PlaybackRateOption elements is
// rewritten, in place (label/value setters only, no add/remove/
// replace on the GPB array). During +defaultGranularVariableSpeedConfig
// construction the getter is called before each addObject: with
// 0..4 elements; those calls pass through untouched, and the
// builder's enumeration getter sees the finished 5 and rewrites
// them. Any other shape (server config with a different count or
// element type) is left exactly as upstream made it.
static const int kPresetValues[] = {25, 100, 300, 500, 1000};
static const char *kPresetLabels[] = {"0.25", "1.0", "3", "5", "10"};
static id myPresetOptions(id self, SEL _cmd) {
    id array = ((id (*)(id, SEL))objc_msgSend)(self, S("ytpOrigPresetOptions"));
    if (!array) return array;
    NSUInteger n = ((NSUInteger (*)(id, SEL))objc_msgSend)(array, S("count"));
    if (n != 5) return array;
    for (int i = 0; i < 5; i++) {
        id el = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
            array, S("objectAtIndex:"), (NSUInteger)i);
        const char *cls = el ? object_getClassName(el) : NULL;
        if (!cls || strcmp(cls, "YTIGranularVariableSpeedConfig_PlaybackRateOption") != 0)
            return array;
    }
    for (int i = 0; i < 5; i++) {
        id el = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
            array, S("objectAtIndex:"), (NSUInteger)i);
        MSG1(el, "setLabel:", STR(kPresetLabels[i]));
        ((void (*)(id, SEL, int))objc_msgSend)(
            el, S("setValue:"), kPresetValues[i]);
    }
    return array;
}
static int myMaxRateInt(id self, SEL _cmd) {
    int orig = ((int (*)(id, SEL))objc_msgSend)(self, S("ytpOrigMaxRateInt"));
    return orig < 1000 ? 1000 : orig;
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
    if (!granular) return;
    installGPBMethod(granular, "defaultPlaybackRateOptionsArray",
                     "ytpOrigPresetOptions", (IMP)myPresetOptions, "@@:");
    installGPBMethod(granular, "maximumPlaybackRate",
                     "ytpOrigMaxRateInt", (IMP)myMaxRateInt, "i@:");
    gSpeedHooksInstalled = YES;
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

// ---------- audio downloads: Files folder, pure m4a (1.10.3) ----------
// User instruction: audio goes to a folder chosen first in the Files
// app and auto-saves there afterwards; video stays Photos. Also
// reported: audio-only downloads contained video. Root cause in the
// upstream coordinator: with AudioSaveLocation = Photos (our 1.9.2
// seed), an audio-only job gets savesToPhotos=YES and
// prepareForPhotosJob: converts the m4a into an artwork video
// (videoFromAudioURL:) for Photos import -- that is the video track
// the user saw. The audio stream itself is audio-only: completeJob:
// remuxes only the audio URL to m4a (videoURL is ignored for
// audioOnly jobs) in both SABR and Direct paths.
//
// Fix, all in the add-on so auto-update rebuilds keep it:
// - resolveAudioDestinationFromView:then: and the audio branch of
//   resolvePlaylistDestinationFromView:audioOnly:then: are replaced:
//   they never consult AudioSaveLocation (a leftover Photos seed is
//   overridden), never set savesToPhotos/sharesFile, and when no
//   folder is stored yet they present a folder picker first, then
//   run the continuation. Cancelling proceeds with the download
//   kept in the in-app library only (file is not lost, not Photos),
//   and the next audio download asks again.
// - enqueueDownloadForResponse:... forces savesToPhotos/sharesFile
//   off for audioOnly jobs (playlist queue path).
// - saveCompletedURL:job:extension: for audioOnly jobs forces the
//   job flags off and copies the finished m4a (before upstream
//   metadata/artwork embedding touches the library copy) into the
//   chosen folder. If no folder is stored and the destination hooks
//   were bypassed, the picker is shown at completion instead and
//   the original save is delayed until it resolves.
// - prepareForPhotosJob:/deliverToPhotosJob: are guarded so an
//   audioOnly job can never enter the artwork-video conversion or
//   Photos delivery even if some other path sets the flag.
// - The chosen folder is kept as a security-scoped bookmark plus a
//   display name in defaults (YTP.AudioFolderBookmark/Name). Those
//   keys are excluded from plist export/import (device-specific).
//   A stale/invalid bookmark is dropped and the picker is shown
//   again on the next audio download.
// - Settings pages get an "音声フォルダ" button (current folder
//   name under the label) to re-choose at any time.
// The picker is a plain UIKit UIDocumentPickerViewController
// presented from the top view controller (no SwiftUI), which is the
// form that opens inside a container host; if no presenter exists
// the download still proceeds to the library.
extern void *_Block_copy(const void *);
extern void _Block_release(const void *);
extern void NSLog(id format, ...);
extern void *dlopen(const char *, int);
typedef struct {
    void *isa;
    int flags;
    int reserved;
    void *invoke;
} YTPBlockLayout;
static void invokeVoidBlock(void *block) {
    if (!block) return;
    void (*invoke)(void *) = (void (*)(void *))((YTPBlockLayout *)block)->invoke;
    if (invoke) invoke(block);
}
static void invokePlaylistHandler(void *block, BOOL photos, BOOL share) {
    if (!block) return;
    void (*invoke)(void *, BOOL, BOOL) =
        (void (*)(void *, BOOL, BOOL))((YTPBlockLayout *)block)->invoke;
    if (invoke) invoke(block, photos, share);
}
static void invokeURLHandler(void *block, id url) {
    if (!block) return;
    void (*invoke)(void *, id) =
        (void (*)(void *, id))((YTPBlockLayout *)block)->invoke;
    if (invoke) invoke(block, url);
}

static BOOL gAudioPickerActive = NO;
static int gAudioPendingKind = 0; // 0 none, 1 continuation, 2 playlist, 3 saveCompleted
static void *gAudioPendingBlock = NULL;
static id gAudioPendingCoordinator = NULL;
static id gAudioPendingJob = NULL;
static id gAudioPendingURL = NULL;
static id gAudioPendingExt = NULL;
static BOOL gAudioPendingPicked = NO;
static BOOL gAudioPromptDeclined = NO;

static id topViewController(void) {
    id app = MSG0(CLS("UIApplication"), "sharedApplication");
    if (!app) return NULL;
    id window = NULL;
    if (responds(app, "keyWindow")) window = MSG0(app, "keyWindow");
    if (!window && responds(app, "windows")) {
        id windows = MSG0(app, "windows");
        NSUInteger n = windows ?
            ((NSUInteger (*)(id, SEL))objc_msgSend)(windows, S("count")) : 0;
        for (NSUInteger i = 0; i < n; i++) {
            id w = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
                windows, S("objectAtIndex:"), i);
            if (((BOOL (*)(id, SEL))objc_msgSend)(w, S("isKeyWindow"))) {
                window = w;
                break;
            }
            if (!window) window = w;
        }
    }
    id vc = window ? MSG0(window, "rootViewController") : NULL;
    while (vc) {
        id presented = MSG0(vc, "presentedViewController");
        if (!presented) break;
        vc = presented;
    }
    return vc;
}
static id gAudioFolderURL = NULL;   // picked folder, kept for the session
static id gAudioLastError = NULL;   // NSString, last folder failure reason
static void showAlertString(id msgStr) {
    if (!msgStr) return;
    // Download completion can run off the main thread; presenting an
    // alert from there silently does nothing, which hid failures.
    id thread = MSG0(CLS("NSThread"), "currentThread");
    BOOL isMain = thread &&
        ((BOOL (*)(id, SEL))objc_msgSend)(thread, S("isMainThread"));
    if (!isMain && gHandler) {
        ((void (*)(id, SEL, SEL, id, BOOL))objc_msgSend)(
            gHandler, S("performSelectorOnMainThread:withObject:waitUntilDone:"),
            S("ytpShowAlert:"), msgStr, NO);
        return;
    }
    id vc = topViewController();
    if (!vc) vc = gVC;
    if (!vc) return;
    id alert = MSG3(CLS("UIAlertController"),
                    "alertControllerWithTitle:message:preferredStyle:",
                    STR("YouTubePro"), msgStr, (id)(NSInteger)1);
    id ok = MSG3(CLS("UIAlertAction"), "actionWithTitle:style:handler:",
                 STR("閉じる"), (id)(NSInteger)0, NULL);
    MSG1(alert, "addAction:", ok);
    MSG3(vc, "presentViewController:animated:completion:",
         alert, (id)(NSInteger)YES, NULL);
}
static void showAlertTop(const char *msg) { showAlertString(STR(msg)); }
static void ytpShowAlert(id self, SEL _cmd, id msgStr) {
    showAlertString(msgStr);
}
static id errorText(id err) {
    if (!err) return STR("不明なエラー");
    id desc = MSG0(err, "localizedDescription");
    NSInteger code = ((NSInteger (*)(id, SEL))objc_msgSend)(err, S("code"));
    id domain = MSG0(err, "domain");
    return ((id (*)(id, SEL, id, id, id, NSInteger))objc_msgSend)(
        CLS("NSString"), S("stringWithFormat:"),
        STR("%@ (%@ %ld)"), desc ? desc : STR(""), domain ? domain : STR(""),
        code);
}
static void setAudioLastError(id text) {
    if (gAudioLastError) MSG0(gAudioLastError, "release");
    gAudioLastError = text ? MSG0(text, "retain") : NULL;
    if (text) NSLog(STR("YouTubePro audio folder: %@"), text);
}

static id audioFolderBookmarkData(void) {
    return MSG1(defaults(), "objectForKey:", STR("YTP.AudioFolderBookmark"));
}
static id audioFolderDisplayName(void) {
    id name = MSG1(defaults(), "objectForKey:", STR("YTP.AudioFolderName"));
    return isKind(name, "NSString") && strlen(CSTR(name)) > 0 ? name : NULL;
}
static void clearAudioFolder(void) {
    id d = defaults();
    MSG1(d, "removeObjectForKey:", STR("YTP.AudioFolderBookmark"));
    MSG1(d, "removeObjectForKey:", STR("YTP.AudioFolderName"));
    MSG1(d, "removeObjectForKey:", STR("YTP.AudioFolderPath"));
    MSG1(d, "removeObjectForKey:", STR("YTP.AudioFolderResolveOpt"));
    MSG0(d, "synchronize");
    if (gAudioFolderURL) MSG0(gAudioFolderURL, "release");
    gAudioFolderURL = NULL;
}
// Test-write a probe file into the folder right when it is picked,
// so a folder that cannot actually be written (container host
// quirks, provider root, stale scope) is reported on the spot
// instead of being stored and silently failing at download time.
static BOOL probeFolderWritable(id url, id *errTextOut) {
    if (!url) { if (errTextOut) *errTextOut = STR("フォルダがありません"); return NO; }
    BOOL access = ((BOOL (*)(id, SEL))objc_msgSend)(
        url, S("startAccessingSecurityScopedResource"));
    id fm = MSG0(CLS("NSFileManager"), "defaultManager");
    id probeName = ((id (*)(id, SEL, id, double))objc_msgSend)(
        CLS("NSString"), S("stringWithFormat:"),
        STR(".YouTubePro-probe-%.0f.tmp"),
        ((double (*)(id, SEL))objc_msgSend)(
            MSG0(CLS("NSDate"), "date"), S("timeIntervalSince1970")));
    id probe = MSG1(url, "URLByAppendingPathComponent:", probeName);
    id data = MSG1(STR("YouTubePro"), "dataUsingEncoding:", (id)(NSInteger)4);
    BOOL ok = ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(
        fm, S("createFileAtPath:contents:attributes:"),
        MSG0(probe, "path"), data, NULL);
    if (ok) {
        id err = NULL;
        ((BOOL (*)(id, SEL, id, id *))objc_msgSend)(
            fm, S("removeItemAtURL:error:"), probe, &err);
    } else if (errTextOut) {
        // createFileAtPath: gives no NSError; retry via NSData write
        // to surface the real reason.
        id err = NULL;
        ((BOOL (*)(id, SEL, id, NSUInteger, id *))objc_msgSend)(
            data, S("writeToURL:options:error:"), probe,
            (NSUInteger)0, &err);
        *errTextOut = errorText(err);
    }
    if (access) MSG0(url, "stopAccessingSecurityScopedResource");
    return ok;
}
// Stores the picked folder. Returns YES when a bookmark was stored
// (survives relaunch). Even when bookmark creation fails, the URL
// is kept for this session and its path stored as a fallback, so
// the current download can still save -- in 1.10.3 a bookmark
// failure silently turned into "library only" with no message.
// iOS bookmark option values (the WithSecurityScope pair is
// macOS-only and can fail or resolve to an unwritable URL on iOS,
// which is the likely 1.10.3 failure: folder chosen, bookmark
// round-trip silently unusable, copy denied, nothing shown):
//   creation  NSURLBookmarkCreationMinimalBookmark = 1 << 9
//   creation  NSURLBookmarkCreationWithSecurityScope = 1 << 11
//   resolve   NSURLBookmarkResolutionWithoutUI = 1 << 8
//   resolve   NSURLBookmarkResolutionWithSecurityScope = 1 << 10
// Each creation/resolution pair is round-trip tested here (resolve
// the bookmark back and probe-write the resolved URL) and only a
// pair that actually writes is stored, together with the resolve
// option that worked (YTP.AudioFolderResolveOpt).
static id resolveBookmark(id data, NSUInteger opt) {
    BOOL stale = NO;
    id err = NULL;
    return ((id (*)(id, SEL, id, NSUInteger, id, BOOL *, id *))objc_msgSend)(
        CLS("NSURL"),
        S("URLByResolvingBookmarkData:options:relativeToURL:bookmarkDataIsStale:error:"),
        data, opt, NULL, &stale, &err);
}
static BOOL saveAudioFolder(id url) {
    if (!url) return NO;
    if (gAudioFolderURL) MSG0(gAudioFolderURL, "release");
    gAudioFolderURL = MSG0(url, "retain");
    BOOL access = ((BOOL (*)(id, SEL))objc_msgSend)(
        url, S("startAccessingSecurityScopedResource"));
    static const NSUInteger createOpts[] = {1 << 9, 0, 1 << 11};
    static const NSUInteger resolveOpts[] = {1 << 8, 0, 1 << 10,
                                             (1 << 8) | (1 << 10)};
    id data = NULL;
    NSUInteger goodResolveOpt = 0;
    id err = NULL;
    for (int ci = 0; ci < 3 && !data; ci++) {
        id cand = ((id (*)(id, SEL, NSUInteger, id, id, id *))objc_msgSend)(
            url, S("bookmarkDataWithOptions:includingResourceValuesForKeys:relativeToURL:error:"),
            createOpts[ci], NULL, NULL, &err);
        if (!cand) continue;
        for (int ri = 0; ri < 4; ri++) {
            id resolved = resolveBookmark(cand, resolveOpts[ri]);
            if (resolved && probeFolderWritable(resolved, NULL)) {
                data = cand;
                goodResolveOpt = resolveOpts[ri];
                break;
            }
        }
    }
    id name = MSG0(url, "lastPathComponent");
    id path = MSG0(url, "path");
    if (access) MSG0(url, "stopAccessingSecurityScopedResource");
    id d = defaults();
    if (data) {
        MSG2(d, "setObject:forKey:", data, STR("YTP.AudioFolderBookmark"));
        id optNum = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
            CLS("NSNumber"), S("numberWithUnsignedLong:"), goodResolveOpt);
        MSG2(d, "setObject:forKey:", optNum,
             STR("YTP.AudioFolderResolveOpt"));
    }
    if (name) MSG2(d, "setObject:forKey:", name, STR("YTP.AudioFolderName"));
    if (path) MSG2(d, "setObject:forKey:", path, STR("YTP.AudioFolderPath"));
    MSG0(d, "synchronize");
    if (!data) setAudioLastError(err ? errorText(err)
        : STR("ブックマークを解決しても書き込めませんでした"));
    return data != NULL;
}
// Resolved folder URL, or NULL when unset/invalid (invalid stored
// bookmarks are cleared so the next audio download re-asks).
static BOOL folderURLUsable(id url) {
    if (!url) return NO;
    BOOL access = ((BOOL (*)(id, SEL))objc_msgSend)(
        url, S("startAccessingSecurityScopedResource"));
    BOOL isDir = NO;
    BOOL exists = ((BOOL (*)(id, SEL, id, BOOL *))objc_msgSend)(
        MSG0(CLS("NSFileManager"), "defaultManager"),
        S("fileExistsAtPath:isDirectory:"), MSG0(url, "path"), &isDir);
    if (access) MSG0(url, "stopAccessingSecurityScopedResource");
    return exists && isDir;
}
static id resolvedAudioFolderURL(void) {
    // 1) The folder picked this session (no bookmark round-trip).
    if (folderURLUsable(gAudioFolderURL)) return gAudioFolderURL;
    // 2) Stored bookmark (resolve option that round-tripped at
    // pick time first, then the other iOS/macOS variants; the
    // resolved URL must exist as a directory).
    id data = audioFolderBookmarkData();
    if (data && isKind(data, "NSData")) {
        id optNum = MSG1(defaults(), "objectForKey:",
                         STR("YTP.AudioFolderResolveOpt"));
        NSUInteger storedOpt = isKind(optNum, "NSNumber")
            ? ((NSUInteger (*)(id, SEL))objc_msgSend)(
                  optNum, S("unsignedLongValue"))
            : (NSUInteger)(1 << 8);
        NSUInteger tryOpts[5] = {storedOpt, 1 << 8, 0, 1 << 10,
                                 (1 << 8) | (1 << 10)};
        id url = NULL;
        for (int i = 0; i < 5 && !url; i++) {
            if (i > 0 && tryOpts[i] == storedOpt) continue;
            id cand = resolveBookmark(data, tryOpts[i]);
            if (cand && folderURLUsable(cand)) url = cand;
        }
        if (url) {
            if (gAudioFolderURL) MSG0(gAudioFolderURL, "release");
            gAudioFolderURL = MSG0(url, "retain");
            return url;
        }
        setAudioLastError(STR("保存先フォルダのブックマークを解決できませんでした"));
    }
    // 3) Stored plain path (same-install fallback; the container
    // host path can still be writable when bookmark resolution is
    // the part that fails).
    id path = MSG1(defaults(), "objectForKey:", STR("YTP.AudioFolderPath"));
    if (isKind(path, "NSString") && strlen(CSTR(path)) > 0) {
        id url = MSG1(CLS("NSURL"), "fileURLWithPath:", path);
        if (folderURLUsable(url)) {
            if (gAudioFolderURL) MSG0(gAudioFolderURL, "release");
            gAudioFolderURL = MSG0(url, "retain");
            return url;
        }
        setAudioLastError(STR("保存先フォルダのパスにアクセスできません"));
    }
    return NULL;
}
static BOOL presentAudioFolderPicker(void) {
    id vc = topViewController();
    if (!vc) vc = gVC;
    if (!vc) return NO;
    id picker = NULL;
    if (!objc_getClass("UTType"))
        dlopen("/System/Library/Frameworks/UniformTypeIdentifiers.framework/"
               "UniformTypeIdentifiers", 1);
    Class uttype = objc_getClass("UTType");
    if (uttype) {
        id folderType = MSG1((id)uttype, "typeWithIdentifier:", STR("public.folder"));
        if (folderType) {
            id types = MSG1(CLS("NSArray"), "arrayWithObject:", folderType);
            picker = ((id (*)(id, SEL, id, BOOL))objc_msgSend)(
                MSG0(CLS("UIDocumentPickerViewController"), "alloc"),
                S("initForOpeningContentTypes:asCopy:"), types, NO);
        }
    }
    if (!picker) {
        id types = MSG1(CLS("NSArray"), "arrayWithObject:", STR("public.folder"));
        picker = ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(
            MSG0(CLS("UIDocumentPickerViewController"), "alloc"),
            S("initWithDocumentTypes:inMode:"), types, (NSInteger)0);
    }
    if (!picker) return NO;
    if (responds(picker, "setAllowsMultipleSelection:"))
        MSG1(picker, "setAllowsMultipleSelection:", (id)(NSInteger)NO);
    MSG1(picker, "setDelegate:", gHandler);
    gAudioPickerActive = YES;
    MSG3(vc, "presentViewController:animated:completion:",
         picker, (id)(NSInteger)YES, NULL);
    return YES;
}

static BOOL audioFileHasVideoTrack(id url) {
    if (!objc_getClass("AVURLAsset"))
        dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation", 1);
    Class assetCls = objc_getClass("AVURLAsset");
    if (!assetCls || !url) return NO;
    id asset = MSG2((id)assetCls, "URLAssetWithURL:options:", url, NULL);
    if (!asset || !responds(asset, "tracksWithMediaType:")) return NO;
    id tracks = MSG1(asset, "tracksWithMediaType:", STR("vide"));
    NSUInteger n = tracks ?
        ((NSUInteger (*)(id, SEL))objc_msgSend)(tracks, S("count")) : 0;
    return n > 0;
}
static id safeAudioFilename(id title) {
    id name = isKind(title, "NSString") && strlen(CSTR(title)) > 0
        ? title : STR("YouTube Audio");
    const char *bad[] = {"/", "\\", ":", "?", "%", "*", "|", "\"", "<", ">", NULL};
    for (int i = 0; bad[i]; i++)
        name = MSG2(name, "stringByReplacingOccurrencesOfString:withString:",
                    STR(bad[i]), STR("-"));
    if (((NSUInteger (*)(id, SEL))objc_msgSend)(name, S("length")) > 120)
        name = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(
            name, S("substringToIndex:"), (NSUInteger)120);
    return name;
}
// Copy the finished audio file into the chosen folder. Returns YES
// when copied; on any failure the library copy remains (the caller
// always runs the original save), so the file is never lost.
static BOOL copyAudioToFolder(id sourceURL, id job) {
    id folder = resolvedAudioFolderURL();
    if (!folder || !sourceURL) {
        id why = gAudioLastError ? gAudioLastError : STR("保存先フォルダが未設定です");
        showAlertString(((id (*)(id, SEL, id, id))objc_msgSend)(
            CLS("NSString"), S("stringWithFormat:"),
            STR("音声をフォルダへ保存できませんでした（%@）。ファイルはライブラリに残っています。設定の「音声フォルダ」で選び直してください。"),
            why));
        return NO;
    }
    id fm = MSG0(CLS("NSFileManager"), "defaultManager");
    if (!((BOOL (*)(id, SEL, id))objc_msgSend)(
            fm, S("fileExistsAtPath:"), MSG0(sourceURL, "path"))) {
        showAlertTop("音声ファイルが見つからなかったため、フォルダへ保存できませんでした。");
        return NO;
    }
    if (audioFileHasVideoTrack(sourceURL)) {
        NSLog(STR("YouTubePro: audio file unexpectedly has a video track; "
                  "not copying to audio folder"));
        showAlertTop("音声ファイルに映像トラックが含まれていたため、"
                     "フォルダへは保存せずライブラリに残しました。");
        return NO;
    }
    BOOL access = ((BOOL (*)(id, SEL))objc_msgSend)(
        folder, S("startAccessingSecurityScopedResource"));
    id title = job && responds(job, "title") ? MSG0(job, "title") : NULL;
    id base = safeAudioFilename(title);
    id destName = MSG1(base, "stringByAppendingString:", STR(".m4a"));
    id dest = MSG1(folder, "URLByAppendingPathComponent:", destName);
    NSInteger suffix = 2;
    while (((BOOL (*)(id, SEL, id))objc_msgSend)(
               fm, S("fileExistsAtPath:"), MSG0(dest, "path"))) {
        destName = ((id (*)(id, SEL, id, id, NSInteger))objc_msgSend)(
            CLS("NSString"), S("stringWithFormat:"), STR("%@ %ld.m4a"),
            base, suffix++);
        dest = MSG1(folder, "URLByAppendingPathComponent:", destName);
    }
    id err = NULL;
    BOOL ok = ((BOOL (*)(id, SEL, id, id, id *))objc_msgSend)(
        fm, S("copyItemAtURL:toURL:error:"), sourceURL, dest, &err);
    if (!ok) {
        // Fallback: read + write the bytes (some providers accept a
        // plain write where a copy across volumes/scopes fails).
        id bytes = MSG1(CLS("NSData"), "dataWithContentsOfURL:", sourceURL);
        if (bytes) {
            id err2 = NULL;
            ok = ((BOOL (*)(id, SEL, id, NSUInteger, id *))objc_msgSend)(
                bytes, S("writeToURL:options:error:"), dest,
                (NSUInteger)0, &err2);
            if (!ok && err2) err = err2;
        }
    }
    BOOL destExists = ((BOOL (*)(id, SEL, id))objc_msgSend)(
        fm, S("fileExistsAtPath:"), MSG0(dest, "path"));
    if (access) MSG0(folder, "stopAccessingSecurityScopedResource");
    id folderName = audioFolderDisplayName();
    if (!folderName) folderName = MSG0(folder, "lastPathComponent");
    if (ok && destExists) {
        showAlertString(((id (*)(id, SEL, id, id, id))objc_msgSend)(
            CLS("NSString"), S("stringWithFormat:"),
            STR("音声を「%@」フォルダへ保存しました（%@）。"),
            folderName ? folderName : STR(""), destName));
        return YES;
    }
    setAudioLastError(errorText(err));
    showAlertString(((id (*)(id, SEL, id, id))objc_msgSend)(
        CLS("NSString"), S("stringWithFormat:"),
        STR("音声の保存先フォルダへコピーできませんでした（%@）。ファイルはライブラリに残っています。"),
        errorText(err)));
    return NO;
}

static void clearAudioPending(void) {
    if (gAudioPendingBlock) _Block_release(gAudioPendingBlock);
    gAudioPendingBlock = NULL;
    if (gAudioPendingCoordinator) MSG0(gAudioPendingCoordinator, "release");
    if (gAudioPendingJob) MSG0(gAudioPendingJob, "release");
    if (gAudioPendingURL) MSG0(gAudioPendingURL, "release");
    if (gAudioPendingExt) MSG0(gAudioPendingExt, "release");
    gAudioPendingCoordinator = NULL;
    gAudioPendingJob = NULL;
    gAudioPendingURL = NULL;
    gAudioPendingExt = NULL;
    gAudioPendingKind = 0;
}
// Runs after the picker has dismissed (scheduled from didPick/cancel)
// so continuations that present their own sheets do not collide with
// the picker dismissal.
static void finishPendingAudioPick(id self, SEL _cmd, id arg) {
    int kind = gAudioPendingKind;
    void *block = gAudioPendingBlock;
    id coordinator = gAudioPendingCoordinator;
    id job = gAudioPendingJob;
    id url = gAudioPendingURL;
    id ext = gAudioPendingExt;
    BOOL picked = gAudioPendingPicked;
    gAudioPendingKind = 0;
    gAudioPendingBlock = NULL;
    gAudioPendingCoordinator = NULL;
    gAudioPendingJob = NULL;
    gAudioPendingURL = NULL;
    gAudioPendingExt = NULL;
    if (kind == 1) {
        invokeVoidBlock(block);
    } else if (kind == 2) {
        invokePlaylistHandler(block, NO, NO);
    } else if (kind == 3) {
        if (picked) copyAudioToFolder(url, job);
        if (coordinator && responds(coordinator, "ytpOrigSaveCompletedURL:job:extension:"))
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(
                coordinator, S("ytpOrigSaveCompletedURL:job:extension:"),
                url, job, ext);
    } else if (picked) {
        // Settings-page re-choose: confirm the new folder by name.
        id name = audioFolderDisplayName();
        if (name) {
            id msg = MSG1(STR("音声の保存先フォルダ: "),
                          "stringByAppendingString:", name);
            // showAlertTop takes a C string; the name is UTF-8 safe.
            showAlertTop(CSTR(msg));
        }
    }
    if (block) _Block_release(block);
    if (coordinator) MSG0(coordinator, "release");
    if (job) MSG0(job, "release");
    if (url) MSG0(url, "release");
    if (ext) MSG0(ext, "release");
}
static void scheduleFinishPendingAudioPick(BOOL picked) {
    gAudioPendingPicked = picked;
    ((void (*)(id, SEL, SEL, id, double))objc_msgSend)(
        gHandler, S("performSelector:withObject:afterDelay:"),
        S("ytpFinishPendingAudioPick:"), NULL, 0.35);
}
static BOOL audioFolderDidPick(id urls) {
    if (!gAudioPickerActive) return NO;
    gAudioPickerActive = NO;
    id url = urls ? MSG0(urls, "firstObject") : NULL;
    id probeErr = NULL;
    BOOL writable = url && probeFolderWritable(url, &probeErr);
    if (!writable) {
        // Chosen but not writable: say so now, keep nothing stored.
        setAudioLastError(probeErr);
        showAlertString(((id (*)(id, SEL, id, id))objc_msgSend)(
            CLS("NSString"), S("stringWithFormat:"),
            STR("選んだフォルダに書き込めませんでした（%@）。別のフォルダを選んでください。音声はライブラリに残ります。"),
            probeErr ? probeErr : STR("不明なエラー")));
        if (gAudioPendingKind != 0) gAudioPromptDeclined = YES;
        scheduleFinishPendingAudioPick(NO);
        return YES;
    }
    BOOL bookmarked = saveAudioFolder(url);
    if (!bookmarked) {
        // Writable now, but may not be remembered after relaunch:
        // this download still saves via the session URL / path.
        showAlertString(((id (*)(id, SEL, id, id))objc_msgSend)(
            CLS("NSString"), S("stringWithFormat:"),
            STR("フォルダには書き込めますが、次回用に覚えられませんでした（%@）。今回はこのフォルダへ保存します。"),
            gAudioLastError ? gAudioLastError : STR("不明なエラー")));
    }
    scheduleFinishPendingAudioPick(YES);
    return YES;
}
static void audioFolderPickerCancelled(void) {
    if (!gAudioPickerActive) return;
    gAudioPickerActive = NO;
    if (gAudioPendingKind != 0) gAudioPromptDeclined = YES;
    scheduleFinishPendingAudioPick(NO);
}
static void audioFolderTap(id self, SEL _cmd, id sender) {
    clearAudioPending();
    if (!presentAudioFolderPicker())
        showAlertTop("フォルダ選択を開けませんでした。");
}

static void setPendingDestinationFlags(id coordinator) {
    if (responds(coordinator, "setPendingSavesToPhotos:"))
        ((void (*)(id, SEL, BOOL))objc_msgSend)(
            coordinator, S("setPendingSavesToPhotos:"), NO);
    if (responds(coordinator, "setPendingSharesFile:"))
        ((void (*)(id, SEL, BOOL))objc_msgSend)(
            coordinator, S("setPendingSharesFile:"), NO);
}
static void myResolveAudioDestination(id self, SEL _cmd, id sourceView,
                                      void *continuation) {
    setPendingDestinationFlags(self);
    if (resolvedAudioFolderURL()) {
        gAudioPromptDeclined = NO;
        invokeVoidBlock(continuation);
        return;
    }
    clearAudioPending();
    gAudioPendingKind = 1;
    gAudioPendingBlock = continuation ? _Block_copy(continuation) : NULL;
    if (!presentAudioFolderPicker()) {
        // No presenter (container quirk): proceed to the library so
        // the download is not lost; next time asks again.
        gAudioPromptDeclined = YES;
        void *block = gAudioPendingBlock;
        gAudioPendingBlock = NULL;
        gAudioPendingKind = 0;
        invokeVoidBlock(block);
        if (block) _Block_release(block);
    }
}
static void myResolvePlaylistDestination(id self, SEL _cmd, id sourceView,
                                         BOOL audioOnly, void *handler) {
    if (!audioOnly) {
        ((void (*)(id, SEL, id, BOOL, void *))objc_msgSend)(
            self, S("ytpOrigResolvePlaylistDestination:audioOnly:then:"),
            sourceView, audioOnly, handler);
        return;
    }
    if (resolvedAudioFolderURL()) {
        gAudioPromptDeclined = NO;
        invokePlaylistHandler(handler, NO, NO);
        return;
    }
    clearAudioPending();
    gAudioPendingKind = 2;
    gAudioPendingBlock = handler ? _Block_copy(handler) : NULL;
    if (!presentAudioFolderPicker()) {
        gAudioPromptDeclined = YES;
        void *block = gAudioPendingBlock;
        gAudioPendingBlock = NULL;
        gAudioPendingKind = 0;
        invokePlaylistHandler(block, NO, NO);
        if (block) _Block_release(block);
    }
}
static BOOL myEnqueueDownload(id self, SEL _cmd, id response,
                              NSInteger quality, BOOL audioOnly,
                              BOOL savesToPhotos, BOOL sharesFile) {
    if (audioOnly) { savesToPhotos = NO; sharesFile = NO; }
    return ((BOOL (*)(id, SEL, id, NSInteger, BOOL, BOOL, BOOL))objc_msgSend)(
        self, S("ytpOrigEnqueueDownload:quality:audioOnly:savesToPhotos:sharesFile:"),
        response, quality, audioOnly, savesToPhotos, sharesFile);
}
static BOOL jobIsAudioOnly(id job) {
    return job && responds(job, "audioOnly") &&
        ((BOOL (*)(id, SEL))objc_msgSend)(job, S("audioOnly"));
}
static void forceJobAudioFlags(id job) {
    if (responds(job, "setSavesToPhotos:"))
        ((void (*)(id, SEL, BOOL))objc_msgSend)(job, S("setSavesToPhotos:"), NO);
    if (responds(job, "setSharesFile:"))
        ((void (*)(id, SEL, BOOL))objc_msgSend)(job, S("setSharesFile:"), NO);
}
static void mySaveCompletedURL(id self, SEL _cmd, id url, id job, id ext) {
    if (!jobIsAudioOnly(job)) {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(
            self, S("ytpOrigSaveCompletedURL:job:extension:"), url, job, ext);
        return;
    }
    forceJobAudioFlags(job);
    if (resolvedAudioFolderURL()) {
        copyAudioToFolder(url, job);
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(
            self, S("ytpOrigSaveCompletedURL:job:extension:"), url, job, ext);
        return;
    }
    if (gAudioPromptDeclined) {
        // User cancelled the folder picker at download start: keep
        // this file in the library only, ask again next download.
        gAudioPromptDeclined = NO;
        showAlertTop("音声の保存先フォルダが選ばれていないため、ライブラリにだけ保存しました。");
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(
            self, S("ytpOrigSaveCompletedURL:job:extension:"), url, job, ext);
        return;
    }
    // Destination hooks were bypassed: ask now, delay the original
    // save until the picker resolves so the temp file stays put.
    clearAudioPending();
    gAudioPendingKind = 3;
    gAudioPendingCoordinator = MSG0(self, "retain");
    gAudioPendingJob = MSG0(job, "retain");
    gAudioPendingURL = MSG0(url, "retain");
    gAudioPendingExt = ext ? MSG0(ext, "retain") : NULL;
    if (!presentAudioFolderPicker()) {
        clearAudioPending();
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(
            self, S("ytpOrigSaveCompletedURL:job:extension:"), url, job, ext);
    }
}
static void myPrepareForPhotos(id self, SEL _cmd, id job, id destination,
                               void *handler) {
    if (jobIsAudioOnly(job)) {
        // Never convert audio into an artwork video for Photos.
        invokeURLHandler(handler, destination);
        return;
    }
    ((void (*)(id, SEL, id, id, void *))objc_msgSend)(
        self, S("ytpOrigPrepareForPhotos:destination:then:"),
        job, destination, handler);
}
static void myDeliverToPhotos(id self, SEL _cmd, id job, id importURL,
                              id libraryURL) {
    if (jobIsAudioOnly(job)) {
        // Audio never goes to Photos; the file stays in the library
        // (and in the chosen folder via saveCompletedURL:).
        NSLog(STR("YouTubePro: blocked audio delivery to Photos"));
        return;
    }
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(
        self, S("ytpOrigDeliverToPhotos:importURL:libraryURL:"),
        job, importURL, libraryURL);
}
static void installAudioFolderHooks(void) {
    Class coordinator = objc_getClass("YTKACEDownloadCoordinator");
    if (!coordinator) return;
    if (!responds((id)coordinator, "ytpOrigResolveAudioDestination:then:"))
        swizzle(coordinator, "resolveAudioDestinationFromView:then:",
                "ytpOrigResolveAudioDestination:then:",
                (IMP)myResolveAudioDestination, "v@:@@");
    if (!responds((id)coordinator,
                  "ytpOrigResolvePlaylistDestination:audioOnly:then:"))
        swizzle(coordinator,
                "resolvePlaylistDestinationFromView:audioOnly:then:",
                "ytpOrigResolvePlaylistDestination:audioOnly:then:",
                (IMP)myResolvePlaylistDestination, "v@:@c@");
    if (!responds((id)coordinator,
                  "ytpOrigEnqueueDownload:quality:audioOnly:savesToPhotos:sharesFile:"))
        swizzle(coordinator,
                "enqueueDownloadForResponse:quality:audioOnly:savesToPhotos:sharesFile:",
                "ytpOrigEnqueueDownload:quality:audioOnly:savesToPhotos:sharesFile:",
                (IMP)myEnqueueDownload, "c@:@qccc");
    if (!responds((id)coordinator, "ytpOrigSaveCompletedURL:job:extension:"))
        swizzle(coordinator, "saveCompletedURL:job:extension:",
                "ytpOrigSaveCompletedURL:job:extension:",
                (IMP)mySaveCompletedURL, "v@:@@@");
    if (!responds((id)coordinator, "ytpOrigPrepareForPhotos:destination:then:"))
        swizzle(coordinator, "prepareForPhotosJob:destination:then:",
                "ytpOrigPrepareForPhotos:destination:then:",
                (IMP)myPrepareForPhotos, "v@:@@@");
    if (!responds((id)coordinator,
                  "ytpOrigDeliverToPhotos:importURL:libraryURL:"))
        swizzle(coordinator, "deliverToPhotosJob:importURL:libraryURL:",
                "ytpOrigDeliverToPhotos:importURL:libraryURL:",
                (IMP)myDeliverToPhotos, "v@:@@@");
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
    installAudioFolderHooks();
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
    installAudioFolderHooks();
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
    id folderName = audioFolderDisplayName();
    id folderTitle = MSG1(STR("音声フォルダ\n"),
                          "stringByAppendingString:",
                          folderName ? folderName : STR("未設定"));
    id existing = ((id (*)(id, SEL, NSInteger))objc_msgSend)(view, S("viewWithTag:"), (NSInteger)0x59545031);
    if (existing) {
        MSG1(view, "bringSubviewToFront:", existing);
        id second = ((id (*)(id, SEL, NSInteger))objc_msgSend)(view, S("viewWithTag:"), (NSInteger)0x59545032);
        if (second) MSG1(view, "bringSubviewToFront:", second);
        id third = ((id (*)(id, SEL, NSInteger))objc_msgSend)(view, S("viewWithTag:"), (NSInteger)0x59545033);
        if (third) {
            ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(
                third, S("setTitle:forState:"), folderTitle, (NSInteger)0);
            MSG1(view, "bringSubviewToFront:", third);
        }
        return;
    }
    YTPRect bounds = ((YTPRect (*)(id, SEL))objc_msgSend)(view, S("bounds"));
    double w = bounds.w > 0 ? bounds.w : 390;
    double h = bounds.h > 0 ? bounds.h : 700;
    double bx = w - 290;
    if (bx < 8) bx = 8;
    id audioBtn = makeFloatingButton("音声フォルダ", S("ytpAudioFolder:"), bx, h - 170);
    MSG1(audioBtn, "setTag:", (id)(NSInteger)0x59545033);
    ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(
        audioBtn, S("setTitle:forState:"), folderTitle, (NSInteger)0);
    id audioLabel = MSG0(audioBtn, "titleLabel");
    if (audioLabel) {
        MSG1(audioLabel, "setNumberOfLines:", (id)(NSInteger)2);
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(
            audioLabel, S("setTextAlignment:"), (NSInteger)1);
        id small = ((id (*)(id, SEL, double, double))objc_msgSend)(
            CLS("UIFont"), S("systemFontOfSize:weight:"), 11.0, 0.3);
        if (small) MSG1(audioLabel, "setFont:", small);
    }
    id exportBtn = makeFloatingButton("書き出し", S("ytpExport:"), bx + 94, h - 170);
    MSG1(exportBtn, "setTag:", (id)(NSInteger)0x59545031);
    id importBtn = makeFloatingButton("読み込み", S("ytpImport:"), bx + 188, h - 170);
    MSG1(importBtn, "setTag:", (id)(NSInteger)0x59545032);
    MSG1(view, "addSubview:", audioBtn);
    MSG1(view, "addSubview:", exportBtn);
    MSG1(view, "addSubview:", importBtn);
    MSG1(view, "bringSubviewToFront:", audioBtn);
    MSG1(view, "bringSubviewToFront:", exportBtn);
    MSG1(view, "bringSubviewToFront:", importBtn);
}

// ---------- YTGIFBar bundled GIF path ----------
// YTGIFBar hardcodes /Library/Application Support/YTGIFBar/Pikatchu.gif
// (jailbreak layout). Inside the app bundle the GIF ships at
// Frameworks/YTGIFBar/Pikatchu.gif; redirect the exact hardcoded path.
static id gifRedirectedPath(id path) {
    if (!path || !isKind(path, "NSString")) return path;
    if (strcmp(CSTR(path), "/Library/Application Support/YTGIFBar/Pikatchu.gif") != 0)
        return path;
    id bundlePath = MSG0(MSG0(CLS("NSBundle"), "mainBundle"), "bundlePath");
    if (!bundlePath) return path;
    return MSG1(bundlePath, "stringByAppendingPathComponent:",
                STR("Frameworks/YTGIFBar/Pikatchu.gif"));
}
static id myDataWithContentsOfFile(id self, SEL _cmd, id path) {
    return ((id (*)(id, SEL, id))objc_msgSend)(
        self, S("ytpOrigDataWithContentsOfFile:"), gifRedirectedPath(path));
}
static id myImageWithContentsOfFile(id self, SEL _cmd, id path) {
    return ((id (*)(id, SEL, id))objc_msgSend)(
        self, S("ytpOrigImageWithContentsOfFile:"), gifRedirectedPath(path));
}
static BOOL myFileExistsAtPath(id self, SEL _cmd, id path) {
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(
        self, S("ytpOrigFileExistsAtPath:"), gifRedirectedPath(path));
}

__attribute__((constructor))
static void init(void) {
    Class handlerCls = objc_allocateClassPair(objc_getClass("NSObject"), "YTPAddOnHandler", 0);
    if (handlerCls) {
        class_addMethod(handlerCls, S("ytpExport:"), (IMP)exportTap, "v@:@");
        class_addMethod(handlerCls, S("ytpImport:"), (IMP)importTap, "v@:@");
        class_addMethod(handlerCls, S("documentPicker:didPickDocumentsAtURLs:"), (IMP)didPick, "v@:@@");
        class_addMethod(handlerCls, S("documentPickerWasCancelled:"), (IMP)audioFolderPickerCancelled, "v@:@");
        class_addMethod(handlerCls, S("ytpAudioFolder:"), (IMP)audioFolderTap, "v@:@");
        class_addMethod(handlerCls, S("ytpFinishPendingAudioPick:"), (IMP)finishPendingAudioPick, "v@:@");
        class_addMethod(handlerCls, S("ytpShowAlert:"), (IMP)ytpShowAlert, "v@:@");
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
    swizzleClassMethod(objc_getClass("NSData"), "dataWithContentsOfFile:",
                       "ytpOrigDataWithContentsOfFile:",
                       (IMP)myDataWithContentsOfFile, "@@:@");
    swizzleClassMethod(objc_getClass("UIImage"), "imageWithContentsOfFile:",
                       "ytpOrigImageWithContentsOfFile:",
                       (IMP)myImageWithContentsOfFile, "@@:@");
    swizzle(objc_getClass("NSFileManager"), "fileExistsAtPath:",
            "ytpOrigFileExistsAtPath:", (IMP)myFileExistsAtPath, "c@:@");
    // The upstream dylib may already be loaded; if not, the late-hook
    // pass on first viewDidAppear installs this instead.
    installDownloadFormatHook();
    installNativeSettingsHooks();
    installSpeedHooks();
    installAudioFolderHooks();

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
        // One-time seed (1.10.0): reset caption intervention to the
        // stock path (mode = follow YouTube, no forced language, legacy
        // always-on/disabled flags and the remembered user-off state
        // cleared) after the caption loading failure report, and start
        // the newly bundled MaxTube extras OFF so they cannot break
        // home/playback. Everything can be changed again in settings.
        id marker1100 = STR("YTP.Seeded1100");
        if (!MSG1(d, "objectForKey:", marker1100)) {
            id no = MSG1(CLS("NSNumber"), "numberWithBool:", (id)(NSInteger)NO);
            id zero = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
                CLS("NSNumber"), S("numberWithInteger:"), (NSInteger)0);
            MSG2(d, "setObject:forKey:", zero,
                 STR("YTKACE.Preference.Playback.CaptionsMode"));
            MSG2(d, "setObject:forKey:", STR(""),
                 STR("YTKACE.Preference.Playback.CaptionLanguage"));
            const char *offKeys1100[] = {
                "YTKACE.Preference.Playback.CaptionsAlwaysOn",
                "YTKACE.Preference.Playback.CaptionsDisabled",
                "YTKACE.State.CaptionsUserOff",
                "YTUHDEnableSWVP9orSWAV1",
                "YTVideoOverlay-YouMute-Enabled",
                "YTVideoOverlay-YTUHDReloadButton-Enabled",
                "YTGIFBarEnabled",
                "ytgifbar.enabled",
                NULL
            };
            for (int i = 0; offKeys1100[i]; i++)
                MSG2(d, "setObject:forKey:", no, STR(offKeys1100[i]));
            MSG2(d, "setObject:forKey:",
                 MSG1(CLS("NSNumber"), "numberWithBool:", (id)(NSInteger)YES),
                 marker1100);
            MSG0(d, "synchronize");
        }
        // One-time seed (1.10.3): audio no longer goes to Photos.
        // Reset AudioSaveLocation to the library so the settings UI
        // agrees; the add-on hooks override it regardless and route
        // audio to the chosen Files folder. Video SaveLocation
        // (Photos) is untouched.
        id marker1103 = STR("YTP.Seeded1103");
        if (!MSG1(d, "objectForKey:", marker1103)) {
            id zero = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
                CLS("NSNumber"), S("numberWithInteger:"), (NSInteger)0);
            MSG2(d, "setObject:forKey:", zero,
                 STR("YTKACE.Preference.Downloads.AudioSaveLocation"));
            MSG2(d, "setObject:forKey:",
                 MSG1(CLS("NSNumber"), "numberWithBool:", (id)(NSInteger)YES),
                 marker1103);
            MSG0(d, "synchronize");
        }
    }
}
