// What the app remembers: the window, the last page, the text size, light or dark, the inspector and
// the language for spelling.
#import "web_view.h"

/// Where choices are remembered. A test only remembers them if it names its own place for them.
static NSUserDefaults *Settings(void) {
    static NSUserDefaults *settings;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *test = NSProcessInfo.processInfo.environment[@"STARMAP_SETTINGS"];
        settings = !Testing() ? NSUserDefaults.standardUserDefaults : test ? [[NSUserDefaults alloc] initWithSuiteName:test] : nil;
    });
    return settings;
}

#pragma mark Light and dark

static BOOL SystemIsDark(void) {
    NSString *style = CFBridgingRelease(CFPreferencesCopyValue(CFSTR("AppleInterfaceStyle"), kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    return [style isEqual:@"Dark"] && ![NSUserDefaults.standardUserDefaults boolForKey:@"NSRequiresAquaSystemAppearance"];
}

/// The window follows the system, or it is the opposite of it. Once the system changes to the same
/// appearance, for example in the evening, the window follows it again.
static void SetAppearance(NSString *wanted) {
    NSString *system = SystemIsDark() ? @"dark" : @"light";
    if (![@[ @"dark", @"light" ] containsObject:wanted ?: @""] || [wanted isEqual:system]) wanted = nil;
    NSApp.appearance = wanted ? [NSAppearance appearanceNamed:[wanted isEqual:@"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua] : nil;
    if (wanted) [Settings() setObject:wanted forKey:@"Appearance"]; else [Settings() removeObjectForKey:@"Appearance"];
}

uint32_t web_opposite(void) { return NSApp.appearance != nil; }
void web_switch_theme(void) { SetAppearance(NSApp.appearance ? nil : SystemIsDark() ? @"light" : @"dark"); }

#pragma mark Text size

/// The text sizes, in percent.
static const int kSizes[] = { 85, 100, 115, 130, 150, 175, 200 };
enum { kSizeCount = sizeof kSizes / sizeof *kSizes, kNormalSize = 1 };
static int g_size = kNormalSize;

int32_t web_text_size(void) { return kSizes[g_size]; }

/// Whether the text can get bigger (1) or smaller (-1), or back to its normal size (0).
uint32_t web_can_resize(int32_t by) { return by ? g_size + by >= 0 && g_size + by < kSizeCount : g_size != kNormalSize; }

void web_resize(int32_t by) {
    if (!g_page || !web_can_resize(by)) return;
    g_size = by ? g_size + by : kNormalSize;
    g_page.web.pageZoom = g_page.pad.pageZoom = kSizes[g_size] / 100.0;
    [Settings() setInteger:kSizes[g_size] forKey:@"TextSize"];
    [g_page tell];
}

#pragma mark Window

/// The window as it was, if enough of it still fits on a screen.
static NSRect LastWindow(void) {
    NSRect r = NSRectFromString([Settings() stringForKey:@"Window"] ?: @"");
    for (NSScreen *screen in NSScreen.screens) {
        NSRect all = screen.visibleFrame, seen = NSIntersectionRect(r, all);
        // The top has to be reachable, because the window is moved with it.
        if (seen.size.width < 200 || NSMaxY(r) > NSMaxY(all) + 1 || NSMaxY(r) < NSMinY(all) + 100) continue;
        r.size = NSMakeSize(MIN(r.size.width, all.size.width), MIN(r.size.height, all.size.height));
        return r;
    }
    return NSZeroRect;
}

/// The left edge (0), the bottom edge (1), the width (2) and the height (3) of the last window. The width is 0 if there is none.
float web_window(uint32_t part) {
    static NSRect r;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ r = LastWindow(); });
    return part == 0 ? r.origin.x : part == 1 ? r.origin.y : part == 2 ? r.size.width : r.size.height;
}

uint32_t web_sidebar_hidden(void) { return [Settings() boolForKey:@"SidebarHidden"]; }
void web_keep_sidebar(uint32_t shown) { [Settings() setBool:!shown forKey:@"SidebarHidden"]; }

static BOOL g_inspector;
uint32_t web_inspector(void) { return g_inspector; }

@implementation Page (Settings)

/// Everything that is remembered comes back, and changes are noticed from now on.
- (void)restore {
    SetAppearance([Settings() stringForKey:@"Appearance"]);
    [NSDistributedNotificationCenter.defaultCenter addObserverForName:@"AppleInterfaceThemeChangedNotification" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { SetAppearance([Settings() stringForKey:@"Appearance"]); }];
    NSInteger size = [Settings() integerForKey:@"TextSize"];
    for (int i = 0; i < kSizeCount; i++) if (kSizes[i] == size) g_size = i;
    self.web.pageZoom = kSizes[g_size] / 100.0;
    g_inspector = [Settings() boolForKey:@"Inspector"];
    [self useLanguage:[Settings() stringForKey:@"Language"] ?: @"en_CA"];
    for (NSString *name in @[ NSWindowDidMoveNotification, NSWindowDidResizeNotification ])
        [NSNotificationCenter.defaultCenter addObserverForName:name object:self.web.window queue:nil usingBlock:^(NSNotification *n) {
            [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(keepWindow) object:nil];
            [self performSelector:@selector(keepWindow) withObject:nil afterDelay:0.3];
        }];
}

- (void)keepWindow {
    NSWindow *w = self.web.window;
    if (w.visible && !(w.styleMask & NSWindowStyleMaskFullScreen)) [Settings() setObject:NSStringFromRect(w.frame) forKey:@"Window"];
}

/// The last page and how far it was scrolled. A search starts empty the next time.
- (void)keepPlace:(NSString *)path scrolled:(double)y {
    if (![path hasPrefix:@"/"] || [path hasPrefix:@"/Search"]) return;
    [Settings() setObject:path forKey:@"Page"];
    [Settings() setDouble:y forKey:@"Scroll"];
}

/// The page to begin with, or nil if it is gone.
- (NSString *)lastPage {
    NSString *path = [Settings() stringForKey:@"Page"];
    if (!path) return nil;
    BOOL list = [@[ @"/Pictures", @"/Reference", @"/Models", @"/Plans" ] containsObject:path];
    return list || [NSFileManager.defaultManager fileExistsAtPath:FileFor(path).path ?: @""] ? path : nil;
}

- (double)lastScroll { return self.lastPage ? [Settings() doubleForKey:@"Scroll"] : 0; }

/// The inspector needs room, so a small window gets wider.
- (void)toggleInspector:(id)s {
    g_inspector = !g_inspector;
    [Settings() setBool:g_inspector forKey:@"Inspector"];
    NSWindow *w = self.web.window;
    NSRect r = w.frame, all = w.screen.visibleFrame;
    if (g_inspector && r.size.width < 920 && !(w.styleMask & NSWindowStyleMaskFullScreen)) {
        r.size.width = MIN(920, all.size.width);
        r.origin.x = MAX(NSMinX(all), MIN(r.origin.x, NSMaxX(all) - r.size.width));
        [w setFrame:r display:YES];
    }
    [self tell];
}

#pragma mark Spelling

static NSString *const kAnyLanguage = @"auto";

- (void)useLanguage:(NSString *)wanted {
    NSSpellChecker *checker = NSSpellChecker.sharedSpellChecker;
    checker.automaticallyIdentifiesLanguages = [wanted isEqual:kAnyLanguage];
    if (![wanted isEqual:kAnyLanguage]) [checker setLanguage:wanted];
    self.language = wanted;
}

- (void)chooseLanguage:(NSMenuItem *)s {
    [Settings() setObject:s.representedObject forKey:@"Language"];
    [self useLanguage:s.representedObject];
    // Off and on again, so that the page forgets the old underlines. As always, text is checked while it is edited.
    for (int i = 0; i < 2; i++) [NSApp sendAction:@selector(toggleContinuousSpellChecking:) to:self.web from:nil];
}

- (void)addSpellingMenusTo:(NSMenu *)edit {
    NSMenu *spelling = [[NSMenu alloc] initWithTitle:@"Spelling and Grammar"];
    // These belong to the Mac. The web view knows what they do and which ones are on.
    [spelling addItemWithTitle:@"Show Spelling and Grammar" action:@selector(showGuessPanel:) keyEquivalent:@":"];
    [spelling addItemWithTitle:@"Check Document Now" action:@selector(checkSpelling:) keyEquivalent:@";"];
    [spelling addItem:NSMenuItem.separatorItem];
    [spelling addItemWithTitle:@"Check Spelling While Typing" action:@selector(toggleContinuousSpellChecking:) keyEquivalent:@""];
    [spelling addItemWithTitle:@"Check Grammar With Spelling" action:@selector(toggleGrammarChecking:) keyEquivalent:@""];
    [spelling addItemWithTitle:@"Correct Spelling Automatically" action:@selector(toggleAutomaticSpellingCorrection:) keyEquivalent:@""];
    [spelling addItem:NSMenuItem.separatorItem];
    NSMenu *languages = [[NSMenu alloc] initWithTitle:@"Language"];
    NSMutableArray *known = [@[ @[ @"Canadian English", @"en_CA" ], @[ @"British English", @"en_GB" ], @[ @"U.S. English", @"en" ] ] mutableCopy];
    NSArray *available = NSSpellChecker.sharedSpellChecker.availableLanguages;
    for (NSString *mine in NSLocale.preferredLanguages) {
        NSString *code = [NSLocale componentsFromLocaleIdentifier:mine][NSLocaleLanguageCode];
        if (![code isEqual:@"en"] && [available containsObject:code]) [known addObject:@[ [[NSLocale localeWithLocaleIdentifier:@"en_CA"] localizedStringForLanguageCode:code], code ]];
    }
    [known addObjectsFromArray:@[ @[], @[ @"Automatic by Language", kAnyLanguage ] ]];
    for (NSArray *l in known) {
        if (!l.count) { [languages addItem:NSMenuItem.separatorItem]; continue; }
        NSMenuItem *i = [languages addItemWithTitle:l[0] action:@selector(chooseLanguage:) keyEquivalent:@""];
        i.representedObject = l[1];
        i.target = self;
    }
    [spelling addItemWithTitle:@"Language" action:nil keyEquivalent:@""].submenu = languages;
    [edit addItemWithTitle:@"Spelling and Grammar" action:nil keyEquivalent:@""].submenu = spelling;
    SEL tools = NSSelectorFromString(@"showWritingTools:");
    if ([self.web respondsToSelector:tools]) [edit addItemWithTitle:@"Show Writing Tools" action:tools keyEquivalent:@""];

    NSMenu *substitutions = [[NSMenu alloc] initWithTitle:@"Substitutions"];
    [substitutions addItemWithTitle:@"Smart Quotes" action:@selector(toggleAutomaticQuoteSubstitution:) keyEquivalent:@""];
    [substitutions addItemWithTitle:@"Smart Dashes" action:@selector(toggleAutomaticDashSubstitution:) keyEquivalent:@""];
    [substitutions addItemWithTitle:@"Text Replacement" action:@selector(toggleAutomaticTextReplacement:) keyEquivalent:@""];
    [edit addItemWithTitle:@"Substitutions" action:nil keyEquivalent:@""].submenu = substitutions;
}
@end

void web_toggle_inspector(void) { [g_page toggleInspector:nil]; }
