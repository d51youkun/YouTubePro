// YouTubePro add-on dylib.
// - Settings plist export/import buttons (YouTubePro.plist, old names readable)
// - Hides developer/credits/special-thanks/other-projects sections and footer
// - Replaces visible upstream brand text with YouTubePro
// No download hooks, no license/gate hooks. License authentication is untouched.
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
static id brandFixed(id text) {
    if (!text) return text;
    const char *t = CSTR(text);
    if (!strstr(t, "YTKPlus") && !strstr(t, "YTKillerPlus")) return text;
    if (strlen(t) > 300) return text;
    id r = MSG2(text, "stringByReplacingOccurrencesOfString:withString:", STR("YTKillerPlus"), STR("YouTubePro"));
    r = MSG2(r, "stringByReplacingOccurrencesOfString:withString:", STR("YTKPlus"), STR("YouTubePro"));
    return r;
}
static void myLabelSetText(id self, SEL _cmd, id text) {
    ((void (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigLabelSetText:"), brandFixed(text));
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
        if (strncmp(t, "YTKPlus_Backup", 14) == 0) return YES;
    }
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigHasPrefix:"), prefix);
}
static BOOL myIsEqualToString(id self, SEL _cmd, id other) {
    const char *o = CSTR(other);
    if (o[0] == 'Y' && strcmp(o, "YouTubePro.zip") == 0) {
        if (strcmp(CSTR(self), "YTKPlus_Backup.zip") == 0) return YES;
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

// ---------- developer/credits section filtering ----------
static const char *kBadHeaders[] = {
    "Developer", "Credits", "Special Thanks", "Other Projects",
    "開発者", "クレジット", "特別感謝", "その他のプロジェクト",
    "Desarrollador", "Créditos", "Agradecimientos especiales", "Otros proyectos",
    "Développeur", "Crédits", "Remerciements spéciaux", "Autres projets",
    "Entwickler", "Besonderer Dank", "Weitere Projekte",
    "Sviluppatore", "Crediti", "Ringraziamenti Speciali", "Altri Progetti",
    "Deweloper", "Podziękowania", "Specjalne podziękowania", "Inne projekty",
    "Geliştirici", "Katkıda Bulunanlar", "Özel Teşekkürler", "Diğer Projeler",
    "Nhà phát triển", "Tác giả", "Đặc biệt cảm ơn", "Dự án khác",
    "Разработчик", "Авторы", "Особая благодарность", "Другие проекты",
    "المطور", "الاعتمادات", "شكر خاص", "مشاريع أخرى",
    "پەرەپێدەر", "پێزانینەکان", "سوپاسە تایبەتی", "پڕۆژەی تر",
    "开发者", "贡献者", "特别感谢", "其他项目",
    "開發者", "開發與貢獻", "特別鳴謝", "其他專案",
    "개발자", "크레딧", "특별 감사", "기타 프로젝트",
    NULL
};
static BOOL isBadHeader(const char *t) {
    if (!t || !t[0]) return NO;
    for (int i = 0; kBadHeaders[i]; i++)
        if (strcmp(t, kBadHeaders[i]) == 0) return YES;
    if (strstr(t, "iKarwan") || strstr(t, "ikghd")) return YES;
    return NO;
}
static BOOL isBadRowText(const char *t) {
    if (!t || !t[0]) return NO;
    if (isBadHeader(t)) return YES;
    if (strcmp(t, "iKarwan") == 0 || strcmp(t, "iKG Workspace") == 0 ||
        strcmp(t, "ikg") == 0) return YES;
    if (strstr(t, "repo.ikghd") || strstr(t, "twitter.com/ikg") ||
        strstr(t, "ikghd.me") || strstr(t, "ikghd.site")) return YES;
    return NO;
}
// Recursively check UILabel texts under a view.
static BOOL viewHasBadText(id view, int depth) {
    if (!view || depth > 8) return NO;
    if (isKind(view, "UILabel")) {
        if (isBadRowText(CSTR(MSG0(view, "text")))) return YES;
    }
    id subs = MSG0(view, "subviews");
    NSUInteger n = subs ? ((NSUInteger (*)(id, SEL))objc_msgSend)(subs, S("count")) : 0;
    for (NSUInteger i = 0; i < n; i++) {
        id sub = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(subs, S("objectAtIndex:"), i);
        if (viewHasBadText(sub, depth + 1)) return YES;
    }
    return NO;
}

static int gSectionMap[64];
static int gSectionMapCount = -1;
static int gOrigSectionCount = 0;
static id gMapOwner = NULL;

static void rebuildSectionMap(id self, id table) {
    NSInteger orig = ((NSInteger (*)(id, SEL, id))objc_msgSend)(self, S("ytpOrigNumberOfSections:"), table);
    gOrigSectionCount = (int)orig;
    gSectionMapCount = 0;
    gMapOwner = self;
    for (NSInteger s = 0; s < orig && gSectionMapCount < 64; s++) {
        id title = ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(
            self, S("ytpOrigTitleForHeader:section:"), table, s);
        if (isBadHeader(CSTR(title))) continue;
        gSectionMap[gSectionMapCount++] = (int)s;
    }
}
static int mapSection(id self, id table, NSInteger section) {
    if (gMapOwner != self || gSectionMapCount < 0) rebuildSectionMap(self, table);
    if (section < 0 || section >= gSectionMapCount) return (int)section;
    return gSectionMap[section];
}
static id makeIndexPath(NSInteger row, NSInteger section) {
    return ((id (*)(id, SEL, NSInteger, NSInteger))objc_msgSend)(
        CLS("NSIndexPath"), S("indexPathForRow:inSection:"), row, section);
}
static NSInteger ipRow(id ip) { return ((NSInteger (*)(id, SEL))objc_msgSend)(ip, S("row")); }
static NSInteger ipSection(id ip) { return ((NSInteger (*)(id, SEL))objc_msgSend)(ip, S("section")); }

static NSInteger myNumberOfSections(id self, SEL _cmd, id table) {
    rebuildSectionMap(self, table);
    return gSectionMapCount;
}
static NSInteger myNumberOfRows(id self, SEL _cmd, id table, NSInteger section) {
    return ((NSInteger (*)(id, SEL, id, NSInteger))objc_msgSend)(
        self, S("ytpOrigNumberOfRows:section:"), table, (NSInteger)mapSection(self, table, section));
}
static id myCellForRow(id self, SEL _cmd, id table, id ip) {
    id oip = makeIndexPath(ipRow(ip), mapSection(self, table, ipSection(ip)));
    id cell = ((id (*)(id, SEL, id, id))objc_msgSend)(self, S("ytpOrigCellForRow:indexPath:"), table, oip);
    if (cell && viewHasBadText(cell, 0)) {
        MSG1(cell, "setHidden:", (id)(NSInteger)YES);
        id content = MSG0(cell, "contentView");
        if (content) MSG1(content, "setHidden:", (id)(NSInteger)YES);
    }
    return cell;
}
static void myDidSelect(id self, SEL _cmd, id table, id ip) {
    id oip = makeIndexPath(ipRow(ip), mapSection(self, table, ipSection(ip)));
    ((void (*)(id, SEL, id, id))objc_msgSend)(self, S("ytpOrigDidSelect:indexPath:"), table, oip);
}
static id myTitleForHeader(id self, SEL _cmd, id table, NSInteger section) {
    return ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(
        self, S("ytpOrigTitleForHeader:section:"), table, (NSInteger)mapSection(self, table, section));
}
static BOOL footerIsBad(id self, id table, NSInteger origSection) {
    id view = ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(
        self, S("ytpOrigViewForFooter:section:"), table, origSection);
    if (!view) return NO;
    if (viewHasBadText(view, 0)) return YES;
    // Footer with "made in"/credit wording in any label.
    return NO;
}
static id myViewForFooter(id self, SEL _cmd, id table, NSInteger section) {
    NSInteger orig = mapSection(self, table, section);
    if (footerIsBad(self, table, orig)) return NULL;
    return ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(
        self, S("ytpOrigViewForFooter:section:"), table, orig);
}
static CGFloat myHeightForFooter(id self, SEL _cmd, id table, NSInteger section) {
    NSInteger orig = mapSection(self, table, section);
    if (footerIsBad(self, table, orig)) return 0;
    return ((CGFloat (*)(id, SEL, id, NSInteger))objc_msgSend)(
        self, S("ytpOrigHeightForFooter:section:"), table, orig);
}
static CGFloat myEstHeightForFooter(id self, SEL _cmd, id table, NSInteger section) {
    NSInteger orig = mapSection(self, table, section);
    if (footerIsBad(self, table, orig)) return 0;
    return ((CGFloat (*)(id, SEL, id, NSInteger))objc_msgSend)(
        self, S("ytpOrigEstHeightForFooter:section:"), table, orig);
}
static BOOL gHasOrigHeightForRow = NO;
static CGFloat myHeightForRow(id self, SEL _cmd, id table, id ip) {
    NSInteger origSection = mapSection(self, table, ipSection(ip));
    // Only probe rows near the end (developer/credits live there) to avoid
    // configuring every cell up front.
    if (origSection >= gOrigSectionCount - 2) {
        id oip = makeIndexPath(ipRow(ip), origSection);
        id cell = ((id (*)(id, SEL, id, id))objc_msgSend)(self, S("ytpOrigCellForRow:indexPath:"), table, oip);
        if (cell && viewHasBadText(cell, 0)) return 0;
    }
    if (gHasOrigHeightForRow) {
        id oip = makeIndexPath(ipRow(ip), origSection);
        return ((CGFloat (*)(id, SEL, id, id))objc_msgSend)(
            self, S("ytpOrigHeightForRow:indexPath:"), table, oip);
    }
    CGFloat rh = ((CGFloat (*)(id, SEL))objc_msgSend)(table, S("rowHeight"));
    return rh > 0 ? rh : -1; // -1 = UITableViewAutomaticDimension
}

// ---------- settings buttons ----------
static void myViewDidAppear(id self, SEL _cmd, BOOL animated) {
    ((void (*)(id, SEL, BOOL))objc_msgSend)(self, S("ytpOrigViewDidAppear:"), animated);
    const char *cls = object_getClassName(self);
    id title = MSG0(self, "title");
    const char *t = CSTR(title);
    int isSettings = (strstr(cls, "YTKsettings") || strstr(cls, "TabBarSettings") ||
                      strstr(t, "YouTubePro") || strstr(t, "YTK") || strstr(t, "Killer"));
    if (!isSettings) return;
    gVC = self;
    id nav = MSG0(self, "navigationItem");
    if (!nav) return;
    id existing = MSG0(nav, "rightBarButtonItems");
    NSUInteger count = existing ? ((NSUInteger (*)(id, SEL))objc_msgSend)(existing, S("count")) : 0;
    for (NSUInteger i = 0; i < count; i++) {
        id item = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(existing, S("objectAtIndex:"), i);
        if (strcmp(CSTR(MSG0(item, "title")), "書き出し") == 0) return;
    }
    id exp = ((id (*)(id, SEL, id, NSInteger, id, SEL))objc_msgSend)(
        MSG0(CLS("UIBarButtonItem"), "alloc"), S("initWithTitle:style:target:action:"),
        STR("書き出し"), (NSInteger)0, gHandler, S("ytpExport:"));
    id imp = ((id (*)(id, SEL, id, NSInteger, id, SEL))objc_msgSend)(
        MSG0(CLS("UIBarButtonItem"), "alloc"), S("initWithTitle:style:target:action:"),
        STR("読み込み"), (NSInteger)0, gHandler, S("ytpImport:"));
    id mut = MSG0(MSG0(CLS("NSMutableArray"), "alloc"), "init");
    MSG1(mut, "addObject:", exp);
    MSG1(mut, "addObject:", imp);
    for (NSUInteger i = 0; i < count; i++)
        MSG1(mut, "addObject:", ((id (*)(id, SEL, NSUInteger))objc_msgSend)(existing, S("objectAtIndex:"), i));
    MSG1(nav, "setRightBarButtonItems:", mut);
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

static void migrateDownloadFolder(void) {
    id dirs = NSSearchPathForDirectoriesInDomains(9, 1, YES); // Documents
    id docs = MSG0(dirs, "firstObject");
    if (!docs) return;
    id fm = MSG0(CLS("NSFileManager"), "defaultManager");
    if (!fm) return;
    id oldPath = MSG1(docs, "stringByAppendingPathComponent:", STR("YTKPlus"));
    id newPath = MSG1(docs, "stringByAppendingPathComponent:", STR("YTPro"));
    BOOL oldExists = ((BOOL (*)(id, SEL, id))objc_msgSend)(fm, S("fileExistsAtPath:"), oldPath);
    BOOL newExists = ((BOOL (*)(id, SEL, id))objc_msgSend)(fm, S("fileExistsAtPath:"), newPath);
    if (oldExists && !newExists)
        ((BOOL (*)(id, SEL, id, id, id *))objc_msgSend)(
            fm, S("moveItemAtPath:toPath:error:"), oldPath, newPath, NULL);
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

    Class settings = objc_getClass("iKarwanYTKsettings");
    if (settings) {
        swizzle(settings, "numberOfSectionsInTableView:", "ytpOrigNumberOfSections:",
                (IMP)myNumberOfSections, "q@:@");
        swizzle(settings, "tableView:numberOfRowsInSection:", "ytpOrigNumberOfRows:section:",
                (IMP)myNumberOfRows, "q@:@q");
        swizzle(settings, "tableView:cellForRowAtIndexPath:", "ytpOrigCellForRow:indexPath:",
                (IMP)myCellForRow, "@@:@@");
        swizzle(settings, "tableView:didSelectRowAtIndexPath:", "ytpOrigDidSelect:indexPath:",
                (IMP)myDidSelect, "v@:@@");
        swizzle(settings, "tableView:titleForHeaderInSection:", "ytpOrigTitleForHeader:section:",
                (IMP)myTitleForHeader, "@@:@q");
        swizzle(settings, "tableView:viewForFooterInSection:", "ytpOrigViewForFooter:section:",
                (IMP)myViewForFooter, "@@:@q");
        swizzle(settings, "tableView:heightForFooterInSection:", "ytpOrigHeightForFooter:section:",
                (IMP)myHeightForFooter, "d@:@q");
        swizzle(settings, "tableView:estimatedHeightForFooterInSection:", "ytpOrigEstHeightForFooter:section:",
                (IMP)myEstHeightForFooter, "d@:@q");
        Method hfr = class_getInstanceMethod(settings, S("tableView:heightForRowAtIndexPath:"));
        Class superCls = objc_getClass("UITableViewController");
        Method superHfr = superCls ? class_getInstanceMethod(superCls, S("tableView:heightForRowAtIndexPath:")) : NULL;
        if (hfr && (!superHfr || method_getImplementation(hfr) != method_getImplementation(superHfr))) {
            gHasOrigHeightForRow = YES;
            swizzle(settings, "tableView:heightForRowAtIndexPath:", "ytpOrigHeightForRow:indexPath:",
                    (IMP)myHeightForRow, "d@:@@");
        } else {
            class_addMethod(settings, S("tableView:heightForRowAtIndexPath:"),
                            (IMP)myHeightForRow, "d@:@@");
        }
    }
    migrateDownloadFolder();
}
