// The page: a web view inside Blood's window. It has no network and no direct file access. Every
// file it shows and every save goes through Blood.
#import "web_view.h"
#import <CoreServices/CoreServices.h>
#import <ImageIO/ImageIO.h>
#import <Quartz/Quartz.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <fcntl.h>
#include <stdint.h>
#include <unistd.h>

// From Blood's `ui` package.
extern void *blood_mac_nswindow(uint64_t host);

// Written in Blood, in main.blood.
extern void wiki_request(const uint8_t *path, size_t path_len, uint64_t task);
extern int32_t wiki_write(int32_t how, const uint8_t *path, size_t path_len, const uint8_t *opened, size_t opened_len, const uint8_t *text, size_t text_len);
extern uint64_t wiki_file(const uint8_t *path, size_t path_len, uint8_t *into, size_t cap);

static NSString *Str(const uint8_t *p, size_t n) {
    return [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding] ?: @"";
}

/// The file on disk for a path such as "/Models/scout-ship.blend", or nil if Blood refuses it.
static NSURL *FileFor(NSString *path) {
    NSData *utf8 = [path dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t into[4096];
    uint64_t n = wiki_file(utf8.bytes, utf8.length, into, sizeof into);
    return n ? [NSURL fileURLWithPath:Str(into, n)] : nil;
}

@interface PageView : WKWebView
@end

@interface Page : NSObject <WKURLSchemeHandler, WKScriptMessageHandlerWithReply, WKNavigationDelegate, NSMenuItemValidation, QLPreviewPanelDataSource, QLPreviewPanelDelegate>
@property (strong) PageView *web;
@property (strong) NSMutableDictionary<NSNumber *, id<WKURLSchemeTask>> *tasks;
@property (strong) NSCache<NSString *, NSData *> *thumbs;
@property (strong) NSOperationQueue *drawing;
/// What the menus act on: the selected file, and the file under the pointer while a context menu is
/// open. "path" is the file, "look" the file Quick Look shows, "link" its Markdown link.
@property (copy) NSDictionary<NSString *, NSString *> *picked, *pointed;
@property uint64_t nextTask;
@property int wake, wakeRead;
@property BOOL sidebar, sidebarPressed, folderChanged, inTable;
- (void)addTableCommands:(NSMenu *)menu;
@end

static Page *g_page;

@implementation PageView

- (BOOL)acceptsPreviewPanelControl:(QLPreviewPanel *)p { return YES; }
- (void)beginPreviewPanelControl:(QLPreviewPanel *)p { p.dataSource = g_page; p.delegate = g_page; }
- (void)endPreviewPanelControl:(QLPreviewPanel *)p {
    p.dataSource = nil;
    p.delegate = nil;
    // The keys go back to the page. macOS doesn't do that by itself here.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (p.visible) return;
        [self.window makeKeyWindow];
        [self.window makeFirstResponder:self];
    });
}

// A file gets the same commands as in the menu bar. Everywhere else, only the text commands stay.
- (void)willOpenMenu:(NSMenu *)menu withEvent:(NSEvent *)e {
    [super willOpenMenu:menu withEvent:e];
    if (g_page.pointed) {
        [menu removeAllItems];
        for (NSArray *i in @[ @[ @"Open", @"openFile:" ], @[ @"Quick Look", @"quickLook:" ], @[], @[ @"Show in Finder", @"showInFinder:" ], @[ @"Copy Markdown Link", @"copyLink:" ] ]) {
            if (!i.count) [menu addItem:NSMenuItem.separatorItem];
            else [menu addItemWithTitle:i[0] action:NSSelectorFromString(i[1]) keyEquivalent:@""].target = g_page;
        }
    } else {
        for (NSMenuItem *i in menu.itemArray.copy) {
            for (NSString *no in @[ @"Reload", @"GoBack", @"GoForward", @"NewWindow", @"Download", @"OpenLink", @"CopyImage", @"CopyLink", @"Font", @"Paragraph Direction", @"Selection Direction" ])
                // The last three would change how text looks in ways Markdown can't store. They have no identifier.
                if ([i.identifier containsString:no] || [i.title isEqualToString:no]) { [menu removeItem:i]; break; }
        }
        if (g_page.inTable) {
            [menu addItem:NSMenuItem.separatorItem];
            [g_page addTableCommands:menu];
        }
    }
    // Removing commands can leave two lines in a row.
    for (NSInteger i = menu.numberOfItems - 1; i >= 0; i--)
        if ([menu itemAtIndex:i].separatorItem && (i == 0 || i == menu.numberOfItems - 1 || [menu itemAtIndex:i - 1].separatorItem)) [menu removeItemAtIndex:i];
    if (Testing()) {
        printf("menu: %s\n", [[menu.itemArray valueForKey:@"title"] componentsJoinedByString:@", "].UTF8String);
        dispatch_async(dispatch_get_main_queue(), ^{ [menu cancelTrackingWithoutAnimation]; });
    }
}

- (void)didCloseMenu:(NSMenu *)menu withEvent:(NSEvent *)e {
    [super didCloseMenu:menu withEvent:e];
    // The chosen command runs after the menu closes.
    dispatch_async(dispatch_get_main_queue(), ^{ g_page.pointed = nil; });
}
@end

@implementation Page

// Wakes Blood's window loop, which then calls web_news.
- (void)tell { (void)write(self.wake, "!", 1); }

- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x {
    if ([k isEqualToString:@"URL"]) {
        // Only a picture can be enlarged with a pinch.
        NSString *at = self.place;
        BOOL picture = at.pathExtension.length && ([at hasPrefix:@"/Pictures/"] || [at hasPrefix:@"/Reference/"]);
        if (self.web.magnification != 1) self.web.magnification = 1;
        self.web.allowsMagnification = picture;
    }
    [self tell];
}

/// What the web view shows, such as "/Pages/Home.md" or "/Models".
- (NSString *)place { return [NSURLComponents componentsWithURL:self.web.URL ?: [NSURL URLWithString:@"about:blank"] resolvingAgainstBaseURL:NO].fragment ?: @""; }

- (void)run:(NSString *)js with:(NSString *)path {
    [self.web callAsyncJavaScript:js arguments:@{ @"path": path } inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
}

#pragma mark Files for the page

- (void)webView:(WKWebView *)w startURLSchemeTask:(id<WKURLSchemeTask>)t {
    uint64_t id = self.nextTask++;
    self.tasks[@(id)] = t;
    NSData *path = [t.request.URL.path dataUsingEncoding:NSUTF8StringEncoding];
    wiki_request(path.bytes, path.length, id);
}

- (void)webView:(WKWebView *)w stopURLSchemeTask:(id<WKURLSchemeTask>)t {
    for (NSNumber *key in self.tasks.allKeys) if (self.tasks[key] == t) [self.tasks removeObjectForKey:key];
}

- (void)answer:(uint64_t)task type:(NSString *)type data:(NSData *)data status:(NSInteger)status {
    id<WKURLSchemeTask> t = self.tasks[@(task)];
    if (!t) return;
    [self.tasks removeObjectForKey:@(task)];
    // A plan may run its own script, but it can't reach the app, the other files or the network.
    NSString *policy = [t.request.URL.path hasPrefix:@"/Plans/"]
        ? @"sandbox allow-scripts; default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; font-src data:"
        : @"default-src 'none'; script-src starmap:; style-src starmap: 'unsafe-inline'; img-src starmap: data:; connect-src starmap:; frame-src starmap:";
    NSDictionary *headers = @{ @"Content-Type": type, @"Content-Length": @(data.length).stringValue, @"Cache-Control": @"no-store", @"Content-Security-Policy": policy };
    [t didReceiveResponse:[[NSHTTPURLResponse alloc] initWithURL:t.request.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:headers]];
    [t didReceiveData:data];
    [t didFinish];
}

// A small version of a picture, or the icon of any other file.
- (void)thumb:(uint64_t)task file:(NSURL *)file {
    // The address holds the time of the last change, so a changed picture gets a new thumbnail.
    NSString *key = self.tasks[@(task)].request.URL.absoluteString;
    if (!key) return;
    NSData *ready = [self.thumbs objectForKey:key];
    NSString *(^type)(NSData *) = ^(NSData *d) { return d.length && *(const uint8_t *)d.bytes == 0xFF ? @"image/jpeg" : @"image/png"; };
    if (ready) { [self answer:task type:type(ready) data:ready status:200]; return; }
    [self.drawing addOperationWithBlock:^{
        NSMutableData *out = [NSMutableData data];
        CGImageSourceRef from = CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL);
        CGImageRef small = from ? CGImageSourceCreateThumbnailAtIndex(from, 0, (__bridge CFDictionaryRef)@{
            (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (id)kCGImageSourceCreateThumbnailWithTransform: @YES, (id)kCGImageSourceThumbnailMaxPixelSize: @640 }) : NULL;
        if (!small) {
            NSRect box = NSMakeRect(0, 0, 128, 128);
            small = CGImageRetain([[NSWorkspace.sharedWorkspace iconForFile:file.path] CGImageForProposedRect:&box context:nil hints:nil]);
        }
        // JPEG is much faster to write, but only a PNG can have see-through parts.
        CGImageAlphaInfo alpha = small ? CGImageGetAlphaInfo(small) : kCGImageAlphaNone;
        BOOL solid = alpha == kCGImageAlphaNone || alpha == kCGImageAlphaNoneSkipFirst || alpha == kCGImageAlphaNoneSkipLast;
        CGImageDestinationRef to = small ? CGImageDestinationCreateWithData((__bridge CFMutableDataRef)out, (__bridge CFStringRef)(solid ? UTTypeJPEG : UTTypePNG).identifier, 1, NULL) : NULL;
        BOOL ok = NO;
        if (to) {
            CGImageDestinationAddImage(to, small, (__bridge CFDictionaryRef)@{ (id)kCGImageDestinationLossyCompressionQuality: @0.9 });
            ok = CGImageDestinationFinalize(to);
            CFRelease(to);
        }
        if (small) CGImageRelease(small);
        if (from) CFRelease(from);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) [self.thumbs setObject:out forKey:key];
            [self answer:task type:type(out) data:ok ? out : [NSData data] status:ok ? 200 : 404];
        });
    }];
}

#pragma mark Messages from the page

- (void)userContentController:(WKUserContentController *)u didReceiveScriptMessage:(WKScriptMessage *)m replyHandler:(void (^)(id, NSString *))reply {
    if (!m.frameInfo.isMainFrame || ![m.body isKindOfClass:NSDictionary.class]) { reply(nil, @"refused"); return; }
    NSDictionary *b = m.body;
    if ([m.name isEqualToString:@"write"]) {
        NSNumber *how = @{ @"save": @0, @"create": @1, @"aside": @2 }[b[@"how"] ?: @""];
        NSData *path = [b[@"path"] dataUsingEncoding:NSUTF8StringEncoding];
        NSData *opened = [b[@"opened"] ?: @"" dataUsingEncoding:NSUTF8StringEncoding];
        NSData *text = [b[@"text"] dataUsingEncoding:NSUTF8StringEncoding];
        if (!how || !path || !opened || !text) { reply(nil, @"bad message"); return; }
        reply(@(wiki_write(how.intValue, path.bytes, path.length, opened.bytes, opened.length, text.bytes, text.length)), nil);
        return;
    }
    NSString *what = b[@"do"];
    NSDictionary *file = b[@"file"] == NSNull.null ? nil : b[@"file"];
    if ([what isEqualToString:@"pick"]) {
        self.picked = file;
        if (QLPreviewPanel.sharedPreviewPanelExists && QLPreviewPanel.sharedPreviewPanel.visible) [QLPreviewPanel.sharedPreviewPanel reloadData];
    } else if ([what isEqualToString:@"point"]) {
        self.pointed = file;
        self.inTable = [b[@"table"] boolValue];
    }
    else if ([what isEqualToString:@"look"]) [self quickLook:nil];
    else if ([what isEqualToString:@"reveal"]) [self showInFinder:nil];
    else if ([what isEqualToString:@"copy"]) [self copyLink:nil];
    else if ([what isEqualToString:@"blender"]) [self openInBlender:file[@"path"]];
    else if ([what isEqualToString:@"browse"]) [self browse:[NSURL URLWithString:b[@"url"] ?: @""]];
    reply(nil, nil);
}

- (void)openInBlender:(NSString *)path {
    NSURL *file = FileFor(path);
    if (![file.pathExtension.lowercaseString isEqualToString:@"blend"]) return;
    NSURL *blender = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"org.blenderfoundation.blender"];
    if (Testing()) { printf("would open %s with %s\n", path.UTF8String, blender.lastPathComponent.UTF8String ?: "the default app"); return; }
    if (blender) [NSWorkspace.sharedWorkspace openURLs:@[ file ] withApplicationAtURL:blender configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
    else [NSWorkspace.sharedWorkspace openURL:file];
}

#pragma mark Commands

- (NSDictionary<NSString *, NSString *> *)file { return self.pointed ?: self.picked; }

- (void)openFile:(id)s { [self run:@"wiki.open(path)" with:self.file[@"path"]]; }

- (void)quickLook:(id)s {
    if (self.pointed) self.picked = self.pointed;
    QLPreviewPanel *p = QLPreviewPanel.sharedPreviewPanel;
    if (p.visible && s == nil) [p orderOut:nil];
    else if (self.picked) {
        [self.web.window makeFirstResponder:self.web];
        [p makeKeyAndOrderFront:nil];
        [p reloadData];
    }
}

- (void)showInFinder:(id)s {
    NSURL *file = FileFor(self.file[@"path"]);
    if (Testing()) printf("would show %s in Finder\n", file.lastPathComponent.UTF8String);
    else if (file) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[ file ]];
}

- (void)copyLink:(id)s {
    if (Testing()) { printf("would copy %s\n", self.file[@"link"].UTF8String); return; }
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:self.file[@"link"] forType:NSPasteboardTypeString];
}

- (void)format:(NSMenuItem *)s { [self run:@"wiki.format(path)" with:s.representedObject]; }

- (void)addTableCommands:(NSMenu *)menu {
    for (NSArray *i in @[ @[ @"Add Row Above", @"rowAbove" ], @[ @"Add Row Below", @"rowBelow" ], @[ @"Add Column Before", @"columnBefore" ], @[ @"Add Column After", @"columnAfter" ], @[], @[ @"Delete Row", @"deleteRow" ], @[ @"Delete Column", @"deleteColumn" ], @[ @"Delete Table", @"deleteTable" ] ]) {
        if (!i.count) { [menu addItem:NSMenuItem.separatorItem]; continue; }
        NSMenuItem *item = [menu addItemWithTitle:i[0] action:@selector(format:) keyEquivalent:@""];
        item.representedObject = i[1];
        item.target = self;
    }
}

- (void)toggleSidebar:(id)s { self.sidebarPressed = YES; [self tell]; }
- (void)goTo:(NSMenuItem *)s { [self run:@"wiki.go(path)" with:s.representedObject]; }

- (BOOL)validateMenuItem:(NSMenuItem *)i {
    if (i.action == @selector(toggleSidebar:)) i.title = self.sidebar ? @"Hide Sidebar" : @"Show Sidebar";
    if (i.action == @selector(toggleSidebar:) || i.action == @selector(goTo:)) return YES;
    if (i.action == @selector(format:)) return [self.place hasPrefix:@"/Pages/"];
    return self.file != nil;
}

- (void)addMenus {
    NSMenu *bar = NSApp.mainMenu;
    NSMenuItem *(^add)(NSMenu *, NSInteger, NSString *, SEL, NSString *, NSEventModifierFlags) = ^(NSMenu *to, NSInteger at, NSString *title, SEL action, NSString *key, NSEventModifierFlags flags) {
        NSMenuItem *i = [to insertItemWithTitle:title action:action keyEquivalent:key atIndex:at];
        i.keyEquivalentModifierMask = NSEventModifierFlagCommand | flags;
        i.target = action == @selector(goBack:) || action == @selector(goForward:) ? self.web : self;
        return i;
    };
    NSMenu *file = [[NSMenu alloc] initWithTitle:@"File"];
    add(file, 0, @"Open", @selector(openFile:), @"", 0);
    add(file, 1, @"Quick Look", @selector(quickLook:), @"y", 0);
    [file addItem:NSMenuItem.separatorItem];
    add(file, 3, @"Show in Finder", @selector(showInFinder:), @"r", NSEventModifierFlagShift);
    [bar insertItemWithTitle:@"" action:nil keyEquivalent:@"" atIndex:1].submenu = file;

    NSMenu *edit = [bar itemAtIndex:2].submenu, *view = [bar itemAtIndex:3].submenu;
    NSInteger copy = [edit indexOfItemWithTarget:nil andAction:@selector(copy:)];
    add(edit, copy + 1, @"Copy Markdown Link", @selector(copyLink:), @"c", NSEventModifierFlagOption);
    add(view, 0, @"Hide Sidebar", @selector(toggleSidebar:), @"s", NSEventModifierFlagControl);
    [view insertItem:NSMenuItem.separatorItem atIndex:1];

    NSMenu *go = [[NSMenu alloc] initWithTitle:@"Go"];
    add(go, 0, @"Back", @selector(goBack:), @"[", 0);
    add(go, 1, @"Forward", @selector(goForward:), @"]", 0);
    [go addItem:NSMenuItem.separatorItem];
    add(go, 3, @"Home", @selector(goTo:), @"h", NSEventModifierFlagShift).representedObject = @"/Pages/Home.md";
    for (NSArray *place in @[ @[ @"Rendered", @"/Pictures" ], @[ @"Reference", @"/Reference" ], @[ @"Models", @"/Models" ], @[ @"Plans", @"/Plans" ] ])
        add(go, go.numberOfItems, place[0], @selector(goTo:), @"", 0).representedObject = place[1];
    [bar insertItemWithTitle:@"" action:nil keyEquivalent:@"" atIndex:4].submenu = go;

    NSMenu *format = [[NSMenu alloc] initWithTitle:@"Format"];
    NSEventModifierFlags shift = NSEventModifierFlagShift, option = NSEventModifierFlagOption;
    for (NSArray *i in @[
        @[ @"Title", @"title", @"1", @(option) ], @[ @"Heading", @"heading", @"2", @(option) ], @[ @"Subheading", @"subheading", @"3", @(option) ], @[ @"Body", @"body", @"0", @(option) ], @[],
        @[ @"Bold", @"bold", @"b", @0 ], @[ @"Italic", @"italic", @"i", @0 ], @[ @"Strikethrough", @"strikethrough", @"x", @(shift) ], @[ @"Code", @"code", @"e", @0 ], @[ @"Add Link…", @"link", @"k", @0 ], @[],
        @[ @"Bulleted List", @"bullets", @"8", @(shift) ], @[ @"Numbered List", @"numbers", @"7", @(shift) ], @[ @"Checklist", @"checklist", @"l", @(shift) ], @[ @"Quote", @"quote", @"", @0 ], @[ @"Divider", @"divider", @"", @0 ], @[],
    ]) {
        if (i.count) add(format, format.numberOfItems, i[0], @selector(format:), i[2], [i[3] unsignedIntegerValue]).representedObject = i[1];
        else [format addItem:NSMenuItem.separatorItem];
    }
    NSMenu *table = [[NSMenu alloc] initWithTitle:@"Table"];
    add(table, 0, @"Insert Table", @selector(format:), @"", 0).representedObject = @"table";
    [table addItem:NSMenuItem.separatorItem];
    [self addTableCommands:table];
    [format addItemWithTitle:@"Table" action:nil keyEquivalent:@""].submenu = table;
    [bar insertItemWithTitle:@"" action:nil keyEquivalent:@"" atIndex:3].submenu = format;
}

#pragma mark Quick Look

- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)p { return self.picked ? 1 : 0; }
- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)p previewItemAtIndex:(NSInteger)i { return FileFor(self.picked[@"look"]); }

// As in Finder, the arrow keys choose the next file while Quick Look is open.
- (BOOL)previewPanel:(QLPreviewPanel *)p handleEvent:(NSEvent *)e {
    if (e.type != NSEventTypeKeyDown || e.keyCode < 123 || e.keyCode > 126) return NO;
    [self run:@"wiki.arrow(path)" with:@[ @"ArrowLeft", @"ArrowRight", @"ArrowDown", @"ArrowUp" ][e.keyCode - 123]];
    return YES;
}

#pragma mark Navigation

// Web links open in the browser. The web view itself never leaves the app, and a frame can only hold a plan.
- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSURL *url = a.request.URL;
    NSString *inside = !a.targetFrame || a.targetFrame.isMainFrame ? @"/editor/" : @"/Plans/";
    if ([url.scheme isEqualToString:@"starmap"] && [url.path hasPrefix:inside]) { decide(WKNavigationActionPolicyAllow); return; }
    decide(WKNavigationActionPolicyCancel);
    if (a.navigationType == WKNavigationTypeLinkActivated) [self browse:url];
}

- (void)browse:(NSURL *)url {
    if (![@[ @"http", @"https", @"mailto" ] containsObject:url.scheme.lowercaseString ?: @""]) return;
    if (Testing()) printf("would open %s in the browser\n", url.absoluteString.UTF8String);
    else [NSWorkspace.sharedWorkspace openURL:url];
}

- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n { if (Testing()) RunSteps(w); }
@end

#pragma mark Called from Blood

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
    g_page.thumbs = [NSCache new];
    g_page.drawing = [NSOperationQueue new];
    g_page.drawing.maxConcurrentOperationCount = 4;
    g_page.drawing.qualityOfService = NSQualityOfServiceUserInitiated;
    g_page.nextTask = 1;
    g_page.wake = ends[1];
    g_page.wakeRead = ends[0];
    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    [cfg setURLSchemeHandler:g_page forURLScheme:@"starmap"];
    for (NSString *name in @[ @"write", @"act" ]) [cfg.userContentController addScriptMessageHandlerWithReply:g_page contentWorld:WKContentWorld.pageWorld name:name];
    if (@available(macOS 15.0, *)) cfg.writingToolsBehavior = NSWritingToolsBehaviorComplete;
    PageView *web = [[PageView alloc] initWithFrame:NSZeroRect configuration:cfg];
    web.navigationDelegate = g_page;
    web.hidden = YES;
    web.allowsBackForwardNavigationGestures = YES;
    // Blood's own background shows until the first page is ready.
    [web setValue:@NO forKey:@"drawsBackground"];
    // While a window edge is dragged, AppKit keeps the margins, so the page follows without a frame of delay.
    web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [window.contentView addSubview:web];
    g_page.web = web;
    [g_page addMenus];
    for (NSString *key in @[ @"URL", @"canGoBack", @"canGoForward" ]) [web addObserver:g_page forKeyPath:key options:0 context:NULL];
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
    // The arrow keys and Space go to the page, also after a click in the sidebar.
    [g_page.web.window makeFirstResponder:g_page.web];
    if (g_page.web.URL) { [g_page run:@"wiki.go(path)" with:Str(path, path_len)]; return; }
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    NSURLComponents *c = [NSURLComponents new];
    c.scheme = @"starmap";
    c.host = @"folder";
    c.path = env[@"STARMAP_SELFTEST"] ? @"/editor/selftest.html" : @"/editor/index.html";
    c.fragment = Str(path, path_len);
    [g_page.web loadRequest:[NSURLRequest requestWithURL:c.URL]];
}

void web_step(int32_t by) {
    if (by < 0) [g_page.web goBack]; else [g_page.web goForward];
}

uint32_t web_can_step(int32_t by) { return by < 0 ? g_page.web.canGoBack : g_page.web.canGoForward; }

void web_reply(uint64_t task, const uint8_t *mime, size_t mime_len, const uint8_t *data, size_t data_len, int32_t status) {
    [g_page answer:task type:Str(mime, mime_len) data:[NSData dataWithBytes:data length:data_len] status:status];
}

void web_thumb(uint64_t task, const uint8_t *file, size_t file_len) { [g_page thumb:task file:[NSURL fileURLWithPath:Str(file, file_len)]]; }

static void FolderChanged(ConstFSEventStreamRef s, void *x, size_t n, void *paths, const FSEventStreamEventFlags *flags, const FSEventStreamEventId *ids) {
    g_page.folderChanged = YES;
    [g_page tell];
    [g_page run:@"wiki.changed()" with:@""];
}

/// Tells Blood and the page about every change in the folder, also those made by other apps.
void web_watch(const uint8_t *folder, size_t folder_len) {
    NSURL *url = [NSURL fileURLWithPath:Str(folder, folder_len)];
    FSEventStreamRef s = FSEventStreamCreate(NULL, FolderChanged, NULL, (__bridge CFArrayRef)@[ url.path ], kFSEventStreamEventIdSinceNow, 0.2, kFSEventStreamCreateFlagNoDefer);
    if (!s) return;
    FSEventStreamSetDispatchQueue(s, dispatch_get_main_queue());
    FSEventStreamStart(s);
}

/// Runs JavaScript and waits for the answer, for at most five seconds.
static id Ask(NSString *js, NSDictionary *arguments) {
    __block id answer = nil;
    __block BOOL done = NO;
    [g_page.web callAsyncJavaScript:js arguments:arguments inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) {
        answer = r;
        done = YES;
    }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!done && limit.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    return answer;
}

/// The app is about to quit: saves everything, and asks about pages that can't be saved as they are.
void web_finish(void) {
    if (!g_page) return;
    for (NSDictionary *page in Ask(@"return await wiki.finish()", nil)) {
        BOOL failed = [page[@"trouble"] isEqual:@"failed"];
        NSAlert *alert = [NSAlert new];
        alert.messageText = [NSString stringWithFormat:failed ? @"“%@” couldn’t be saved" : [page[@"trouble"] isEqual:@"deleted"] ? @"“%@” was deleted by another app" : @"“%@” was changed by another app", [[page[@"path"] lastPathComponent] stringByDeletingPathExtension]];
        alert.informativeText = failed ? @"Your last changes are not on disk." : @"The version you don’t choose is kept in the backups.";
        [alert addButtonWithTitle:failed ? @"Try Again" : @"Keep Mine"];
        [alert addButtonWithTitle:failed ? @"Quit Anyway" : @"Use Theirs"];
        BOOL first;
        do {
            if (Testing()) printf("question: %s\n", alert.messageText.UTF8String);
            first = Testing() ? !failed : [alert runModal] == NSAlertFirstButtonReturn;
        } while (![Ask(@"return await wiki.resolve(path, how)", @{ @"path": page[@"path"], @"how": failed ? @"save" : first ? @"keepMine" : @"useTheirs" }) boolValue] && first && !Testing());
    }
}

/// Empties the pipe that woke the window. Returns 1 if the sidebar command was chosen, plus 2 if the folder changed.
uint32_t web_news(uint32_t sidebar) {
    char c;
    while (g_page && read(g_page.wakeRead, &c, 1) == 1) {}
    BOOL pressed = g_page.sidebarPressed;
    g_page.sidebarPressed = NO;
    g_page.sidebar = pressed ? !sidebar : sidebar;
    BOOL changed = g_page.folderChanged;
    g_page.folderChanged = NO;
    return (pressed ? 1 : 0) | (changed ? 2 : 0);
}

static uint64_t Give(NSString *s, uint8_t *into, size_t cap) {
    NSData *utf8 = [s dataUsingEncoding:NSUTF8StringEncoding];
    if (utf8.length > cap) return 0;
    memcpy(into, utf8.bytes, utf8.length);
    return utf8.length;
}

/// The path that is shown now.
uint64_t web_at(uint8_t *into, size_t cap) { return Give(g_page.place, into, cap); }

/// The folder with the page's own files inside the app, or 0 when there is none.
uint64_t web_resources(uint8_t *into, size_t cap) {
    NSString *dir = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"editor"];
    return [NSFileManager.defaultManager fileExistsAtPath:dir] ? Give(dir, into, cap) : 0;
}

uint32_t web_is_dark(void) {
    NSAppearance *a = NSApplication.sharedApplication.effectiveAppearance;
    return [[a bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]] isEqualToString:NSAppearanceNameDarkAqua];
}

uint32_t web_accent(void) {
    __block NSColor *c;
    [NSApplication.sharedApplication.effectiveAppearance performAsCurrentDrawingAppearance:^{
        c = [NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    }];
    return ((uint32_t)lround(c.redComponent * 255) << 16) | ((uint32_t)lround(c.greenComponent * 255) << 8) | (uint32_t)lround(c.blueComponent * 255);
}
