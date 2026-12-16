// YouTubePro add-on dylib (Japanese edition).
// - Settings plist export/import buttons (YouTubePro.plist, old names readable)
// - Hides developer/credits/donate UI rows and the ABOUT section
// - Replaces visible upstream brand text with YouTubePro
// - Japanese display names for the bundled extra tweaks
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
extern void method_exchangeImplementations(Method, Method);
extern IMP method_getImplementation(Method);
extern Class objc_allocateClassPair(Class, const char *, unsigned long);
extern void objc_registerClassPair(Class);
extern BOOL class_addMethod(Class, SEL, IMP, const char *);
extern const char *object_getClassName(id);
extern int strcmp(const char *, const char *);
extern int strncmp(const char *, const char *, unsigned long);
extern char *strstr(const char *, const char *);
extern unsigned long strlen(const char *);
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

// ---------- brand text replacement ----------
static const char *kExactJa[][2] = {
    {"YTABConfig", "A/Bテスト設定"},
    {"YTweaks", "追加調整"},
    {"DontEatMyContent", "コンテンツ保持"},
    {"Gonerino", "ブロックフィルター"},
    {"Developer", "開発者"},
    {"Credits", "クレジット"},
    {"Return YouTube Dislike", "低評価数の復活"},
    {"Open in YTKACE", "YouTubeProで開く"},
    {NULL, NULL}
};
static id brandFixed(id text) {
    if (!text) return text;
    const char *t = CSTR(text);
    for (int i = 0; kExactJa[i][0]; i++)
        if (strcmp(t, kExactJa[i][0]) == 0) return STR(kExactJa[i][1]);
    if (!strstr(t, "YTKACE") && !strstr(t, "itzzace")) return text;
    if (strlen(t) > 600) return text;
    id r = MSG2(text, "stringByReplacingOccurrencesOfString:withString:", STR("YTKACE"), STR("YouTubePro"));
    r = MSG2(r, "stringByReplacingOccurrencesOfString:withString:", STR("itzzace"), STR("夏村洋平"));
    return r;
}
static BOOL isBadLabelText(const char *t) {
    if (!t || !t[0]) return NO;
    return strcmp(t, "itzzace") == 0 || strcmp(t, "寄付") == 0 ||
           strcmp(t, "Ko-fiで寄付") == 0 ||
           strcmp(t, "Gonerinoの開発を支援") == 0 ||
           strcmp(t, "ブロックフィルターの開発を支援") == 0 ||
           strcmp(t, "Donate") == 0 || strcmp(t, "Donate on Ko-fi") == 0;
}
static void hideEnclosingCell(id view) {
    id v = view;
    for (int i = 0; v && i < 8; i++) {
        if (isKind(v, "UITableViewCell")) {
            MSG1(v, "setHidden:", (id)(NSInteger)YES);
            id content = MSG0(v, "contentView");
            if (content) MSG1(content, "setHidden:", (id)(NSInteger)YES);
            return;
        }
        v = MSG0(v, "superview");
    }
}
static void myLabelSetText(id self, SEL _cmd, id text) {
    ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigLabelSetText:"), brandFixed(text));
    if (isBadLabelText(CSTR(text))) hideEnclosingCell(self);
}
static void myVCSetTitle(id self, SEL _cmd, id title) {
    ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigVCSetTitle:"), brandFixed(title));
}
static void myNavSetTitle(id self, SEL _cmd, id title) {
    ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigNavSetTitle:"), brandFixed(title));
}

// ---------- old backup name compatibility ----------
// Creation/validation strings are patched to YouTubePro names at package time;
// accept the old backup filename as well so existing backups still restore.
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
    if (pop) MSG1(pop, "setSourceView:", MSG0(gVC, "view"));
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

// ---------- ABOUT (developer) section removal ----------
// YTKACERootOptionsController appends one ABOUT section (developer row +
// device info) after the menu sections. Dropping the last section removes
// the developer/credits entry without touching the menu sections.
static NSInteger myRootNumberOfSections(id self, SEL _cmd, id table) {
    NSInteger orig = ((NSInteger (*)(id, SEL, id))objc_msgSend)(
        self, S("ytpOrigRootNumberOfSections:"), table);
    return orig > 0 ? orig - 1 : orig;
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
static id makeHeaderButton(const char *title, SEL action, double x, double width) {
    id btn = ((id (*)(id, SEL, NSInteger))objc_msgSend)(
        CLS("UIButton"), S("buttonWithType:"), (NSInteger)1); // System
    YTPRect frame = {x, 10, 78, 36};
    ((void (*)(id, SEL, YTPRect))objc_msgSend)(btn, S("setFrame:"), frame);
    ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(btn, S("setTitle:forState:"), STR(title), (NSInteger)0);
    id font = ((id (*)(id, SEL, double, double))objc_msgSend)(
        CLS("UIFont"), S("systemFontOfSize:weight:"), 14.0, 0.3);
    id label = MSG0(btn, "titleLabel");
    if (label && font) MSG1(label, "setFont:", font);
    ((void (*)(id, SEL, id, SEL, NSUInteger))objc_msgSend)(
        btn, S("addTarget:action:forControlEvents:"), gHandler, action, (NSUInteger)(1 << 6));
    MSG1(btn, "setTag:", (id)(NSInteger)0x59545031);
    (void)width;
    return btn;
}
static void myViewDidAppear(id self, SEL _cmd, BOOL animated) {
    ((void (*)(id, SEL, BOOL))objc_msgSend)(self, S("ytpOrigViewDidAppear:"), animated);
    const char *cls = object_getClassName(self);
    if (strcmp(cls, "YTKACEWelcomeController") == 0) {
        hideWelcomeLinks(MSG0(self, "view"), 0);
        return;
    }
    if (strcmp(cls, "YTKACERootOptionsController") != 0) return;
    gVC = self;
    id view = MSG0(self, "view");
    if (!view) return;
    id existing = ((id (*)(id, SEL, NSInteger))objc_msgSend)(view, S("viewWithTag:"), (NSInteger)0x59545031);
    if (existing) return;
    YTPRect bounds = ((YTPRect (*)(id, SEL))objc_msgSend)(view, S("bounds"));
    double w = bounds.w > 0 ? bounds.w : 390;
    MSG1(view, "addSubview:", makeHeaderButton("書き出し", S("ytpExport:"), 54, w));
    MSG1(view, "addSubview:", makeHeaderButton("読み込み", S("ytpImport:"), w - 132, w));
}

// ---------- real YouTube version declaration ----------
// Info.plist carries the YouTubePro version (1.8.0) so installers/sources
// show it, but the app and tweak must still see the real YouTube version
// for compatibility checks and server declaration.
static id myObjectForInfoKey(id self, SEL _cmd, id key) {
    const char *k = CSTR(key);
    if (strcmp(k, "CFBundleShortVersionString") == 0 || strcmp(k, "CFBundleVersion") == 0) {
        id real = ((id (*)(id, SEL, id))objc_msgSend)(
            self, S("ytpOrigObjectForInfoKey:"), STR("YTPEBaseVersion"));
        if (real) return real;
    }
    return ((id (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigObjectForInfoKey:"), key);
}

// ---------- swizzle helper ----------
static void swizzle(Class cls, const char *origSel, const char *newSel, IMP imp, const char *types) {
    if (!cls) return;
    Method orig = class_getInstanceMethod(cls, S(origSel));
    if (!orig) return;
    class_addMethod(cls, S(newSel), imp, types);
    Method mine = class_getInstanceMethod(cls, S(newSel));
    if (mine) method_exchangeImplementations(orig, mine);
}

__attribute__((constructor))
static void init(void) {
    Class handlerCls = objc_allocateClassPair(objc_getClass("NSObject"), "YTPAddOnHandler", 0);
    if (handlerCls) {
        class_addMethod(handlerCls, S("ytpExport:"), (IMP)exportTap, "v@:@");
        class_addMethod(handlerCls, S("ytpImport:"), (IMP)importTap, "v@:@");
        class_addMethod(handlerCls, S("documentPicker:didPickDocumentsAtURLs:"), (IMP)didPick, "v@:@@");
        objc_registerClassPair(handlerCls);
        gHandler = MSG0((id)handlerCls, "new");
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

    Class root = objc_getClass("YTKACERootOptionsController");
    if (root) {
        swizzle(root, "numberOfSectionsInTableView:", "ytpOrigRootNumberOfSections:",
                (IMP)myRootNumberOfSections, "q@:@");
    }
    // Do not prompt for upstream updates inside YouTubePro; updates are
    // delivered through the YouTubePro release/source instead.
    id d = defaults();
    if (d) {
        id key = STR("YTKACE.Preference.App.UpdateAlerts");
        if (!MSG1(d, "objectForKey:", key))
            MSG2(d, "setObject:forKey:", MSG1(CLS("NSNumber"), "numberWithBool:", (id)(NSInteger)NO), key);
    }
}
