// The page: a web view inside Blood's window. It has no network and no direct file access. Every
// file it shows and every save goes through Blood.
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <stdint.h>
#include <unistd.h>

// From Blood's `ui` package.
extern void *blood_mac_nswindow(uint64_t host);

// Written in Blood, in main.blood.
extern void wiki_request(const uint8_t *path, size_t path_len, uint64_t task);
extern int32_t wiki_save(const uint8_t *path, size_t path_len, const uint8_t *opened, size_t opened_len, const uint8_t *text, size_t text_len);

static NSString *Str(const uint8_t *p, size_t n) {
    return [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding] ?: @"";
}

@interface Page : NSObject <WKURLSchemeHandler, WKScriptMessageHandlerWithReply, WKNavigationDelegate>
@property (strong) WKWebView *web;
@property (strong) NSMutableDictionary<NSNumber *, id<WKURLSchemeTask>> *tasks;
@property uint64_t nextTask;
@property int wake;
@property int wakeRead;
@end

static Page *g_page;

@implementation Page

// Wakes Blood's window loop, which then calls web_news.
- (void)tell { (void)write(self.wake, "!", 1); }

- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x { [self tell]; }

- (void)webView:(WKWebView *)w startURLSchemeTask:(id<WKURLSchemeTask>)t {
    uint64_t id = self.nextTask++;
    self.tasks[@(id)] = t;
    NSData *path = [t.request.URL.path dataUsingEncoding:NSUTF8StringEncoding];
    wiki_request(path.bytes, path.length, id);
}

- (void)webView:(WKWebView *)w stopURLSchemeTask:(id<WKURLSchemeTask>)t {
    for (NSNumber *key in self.tasks.allKeys) if (self.tasks[key] == t) [self.tasks removeObjectForKey:key];
}

- (void)userContentController:(WKUserContentController *)u didReceiveScriptMessage:(WKScriptMessage *)m replyHandler:(void (^)(id, NSString *))reply {
    NSData *path = [m.body[@"path"] dataUsingEncoding:NSUTF8StringEncoding];
    NSData *opened = [m.body[@"opened"] dataUsingEncoding:NSUTF8StringEncoding];
    NSData *text = [m.body[@"text"] dataUsingEncoding:NSUTF8StringEncoding];
    if (!path || !opened || !text) { reply(nil, @"bad message"); return; }
    reply(@(wiki_save(path.bytes, path.length, opened.bytes, opened.length, text.bytes, text.length)), nil);
}

// Web links open in the browser. The web view itself never leaves the app.
- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSURL *url = a.request.URL;
    if ([url.scheme isEqualToString:@"starmap"] && [url.path hasPrefix:@"/editor/"]) { decide(WKNavigationActionPolicyAllow); return; }
    decide(WKNavigationActionPolicyCancel);
    if (a.navigationType == WKNavigationTypeLinkActivated && [@[@"http", @"https"] containsObject:url.scheme]) [NSWorkspace.sharedWorkspace openURL:url];
}

- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n {
    if (NSProcessInfo.processInfo.environment[@"STARMAP_CAPTURE"]) { [self capture]; return; }
    if (!NSProcessInfo.processInfo.environment[@"STARMAP_SELFTEST"]) return;
    [w callAsyncJavaScript:@"return JSON.stringify(await wiki.selftest(), null, 1)" arguments:nil inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) {
        printf("%s\n", r ? [r UTF8String] : e.description.UTF8String);
        printf("web view: %s in %s\n", NSStringFromRect(w.frame).UTF8String, NSStringFromRect(w.superview.bounds).UTF8String);
        fflush(stdout);
        exit(r ? 0 : 1);
    }];
}

// For checking the looks: saves a picture of the app's own window, as it is on screen, and quits.
// With STARMAP_EDIT it first types a sentence with two mistakes, and with STARMAP_CLICK=x,y it
// first clicks there, measured from the top left.
- (void)capture {
    static BOOL started;
    if (started) return;
    started = YES;
    NSWindow *window = self.web.window;
    NSArray<NSString *> *at = [NSProcessInfo.processInfo.environment[@"STARMAP_CLICK"] componentsSeparatedByString:@","];
    if (at.count == 2) {
        NSPoint p = NSMakePoint(at[0].doubleValue, window.contentView.bounds.size.height - at[1].doubleValue);
        for (NSNumber *type in @[@(NSEventTypeLeftMouseDown), @(NSEventTypeLeftMouseUp)]) {
            [NSApp postEvent:[NSEvent mouseEventWithType:type.unsignedIntegerValue location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1] atStart:NO];
        }
    }
    NSString *js = @"await new Promise(r => setTimeout(r, 1500));"
        "const p = document.querySelector('.ProseMirror[contenteditable=true] > p'); if (!p) return;"
        "p.parentNode.focus(); getSelection().selectAllChildren(p); getSelection().collapseToEnd();"
        "for (const c of ' This sentance are wrong. Next. ') { document.execCommand('insertText', false, c); await new Promise(r => setTimeout(r, 30)) }";
    [window makeFirstResponder:self.web];
    [self.web callAsyncJavaScript:js arguments:nil inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        CGImageRef (*shot)(CGRect, uint32_t, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
        CGImageRef image = shot ? shot(CGRectNull, 1u << 3, (uint32_t)window.windowNumber, 1u << 0) : NULL;
        if (!image) { printf("no picture (function %s)\n", shot ? "refused" : "missing"); exit(1); }
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:image];
        [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:NSProcessInfo.processInfo.environment[@"STARMAP_CAPTURE"] atomically:YES];
        printf("page at %s, picture %ldx%ld, key window %d, mistake found by macOS at %ld\n", NSStringFromRect(self.web.frame).UTF8String, (long)rep.pixelsWide, (long)rep.pixelsHigh, window.isKeyWindow, (long)[NSSpellChecker.sharedSpellChecker checkSpellingOfString:@"This sentance" startingAt:0].location);
        exit(0);
    });
}
@end

int32_t web_open(uint64_t host) {
    NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(host);
    if (!window) return -1;
    int ends[2];
    if (pipe(ends) != 0) return -1;
    for (int i = 0; i < 2; i++) {
        fcntl(ends[i], F_SETFL, O_NONBLOCK);
        fcntl(ends[i], F_SETFD, FD_CLOEXEC);
    }
    [NSUserDefaults.standardUserDefaults registerDefaults:@{ @"WebContinuousSpellCheckingEnabled": @YES, @"WebGrammarCheckingEnabled": @YES }];

    g_page = [Page new];
    g_page.tasks = [NSMutableDictionary dictionary];
    g_page.nextTask = 1;
    g_page.wake = ends[1];
    g_page.wakeRead = ends[0];
    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    [cfg setURLSchemeHandler:g_page forURLScheme:@"starmap"];
    [cfg.userContentController addScriptMessageHandlerWithReply:g_page contentWorld:WKContentWorld.pageWorld name:@"save"];
    if (@available(macOS 15.0, *)) cfg.writingToolsBehavior = NSWritingToolsBehaviorComplete;
    WKWebView *web = [[WKWebView alloc] initWithFrame:NSZeroRect configuration:cfg];
    web.navigationDelegate = g_page;
    web.hidden = YES;
    // While a window edge is dragged, AppKit keeps the margins, so the page follows without a frame of delay.
    web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [window.contentView addSubview:web];
    g_page.web = web;
    [NSApp addObserver:g_page forKeyPath:@"effectiveAppearance" options:0 context:NULL];
    [NSNotificationCenter.defaultCenter addObserverForName:NSSystemColorsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n) { [g_page tell]; }];
    return ends[0];
}

// Blood measures from the top left, AppKit from the bottom left.
void web_place(float x, float y, float w, float h, uint32_t visible) {
    if (!g_page) return;
    NSRect r = NSMakeRect(x, g_page.web.superview.bounds.size.height - y - h, w, h);
    if (!NSEqualRects(g_page.web.frame, r)) g_page.web.frame = r;
    if (g_page.web.hidden == (visible != 0)) g_page.web.hidden = visible == 0;
}

void web_show(const uint8_t *path, size_t path_len) {
    if (!g_page) return;
    NSURLComponents *c = [NSURLComponents new];
    c.scheme = @"starmap";
    c.host = @"folder";
    BOOL test = NSProcessInfo.processInfo.environment[@"STARMAP_SELFTEST"] != nil;
    c.path = test ? @"/editor/selftest.html" : @"/editor/index.html";
    NSURLQueryItem *page = [NSURLQueryItem queryItemWithName:@"page" value:Str(path, path_len)];
    // Editing is off until milestone 2, except to try spelling and Writing Tools.
    BOOL edit = NSProcessInfo.processInfo.environment[@"STARMAP_EDIT"] != nil;
    c.queryItems = edit ? @[ page, [NSURLQueryItem queryItemWithName:@"edit" value:@"1"] ] : @[ page ];
    [g_page.web loadRequest:[NSURLRequest requestWithURL:c.URL]];
}

void web_reply(uint64_t task, const uint8_t *mime, size_t mime_len, const uint8_t *data, size_t data_len, int32_t status) {
    id<WKURLSchemeTask> t = g_page.tasks[@(task)];
    if (!t) return;
    [g_page.tasks removeObjectForKey:@(task)];
    NSDictionary *headers = @{
        @"Content-Type": Str(mime, mime_len),
        @"Content-Length": @(data_len).stringValue,
        @"Cache-Control": @"no-store",
        @"Content-Security-Policy": @"default-src 'none'; script-src starmap:; style-src starmap: 'unsafe-inline'; img-src starmap: data:; connect-src starmap:",
    };
    [t didReceiveResponse:[[NSHTTPURLResponse alloc] initWithURL:t.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:headers]];
    [t didReceiveData:[NSData dataWithBytes:data length:data_len]];
    [t didFinish];
}

uint32_t web_news(void) {
    uint32_t n = 0;
    char c;
    while (g_page && read(g_page.wakeRead, &c, 1) == 1) n++;
    return n;
}

// The folder with the page's own files inside the app, or 0 when there is none.
uint64_t web_resources(uint8_t *into, size_t cap) {
    NSString *dir = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"editor"];
    if (![NSFileManager.defaultManager fileExistsAtPath:dir]) return 0;
    const char *path = dir.fileSystemRepresentation;
    size_t n = strlen(path);
    if (n > cap) return 0;
    memcpy(into, path, n);
    return n;
}

uint32_t web_is_dark(void) {
    NSAppearance *a = NSApplication.sharedApplication.effectiveAppearance;
    return [[a bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
}

uint32_t web_accent(void) {
    __block NSColor *c;
    [NSApplication.sharedApplication.effectiveAppearance performAsCurrentDrawingAppearance:^{
        c = [NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    }];
    return ((uint32_t)lround(c.redComponent * 255) << 16) | ((uint32_t)lround(c.greenComponent * 255) << 8) | (uint32_t)lround(c.blueComponent * 255);
}
