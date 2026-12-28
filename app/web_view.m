// The page: a web view inside Blood's window. It has no network and no direct file access. Every
// file it shows and every save goes through Blood.
#import "web_view.h"
#import <CoreServices/CoreServices.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <fcntl.h>
#include <stdint.h>
#include <unistd.h>

// From Blood's `ui` package.
extern void *blood_mac_nswindow(uint64_t host);

// Written in Blood, in main.blood.
extern void wiki_request(const uint8_t *path, size_t path_len, uint64_t task);
extern int32_t wiki_write(int32_t how, const uint8_t *path, size_t path_len, const uint8_t *opened, size_t opened_len, const uint8_t *text, size_t text_len);
extern uint64_t wiki_for_copy(const uint8_t *text, size_t text_len, uint8_t *into, size_t cap);
extern uint64_t wiki_file(const uint8_t *path, size_t path_len, uint8_t *into, size_t cap);

static NSString *Str(const uint8_t *p, size_t n) {
    return [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding] ?: @"";
}

NSURL *FileFor(NSString *path) {
    NSData *utf8 = [path dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t into[4096];
    uint64_t n = wiki_file(utf8.bytes, utf8.length, into, sizeof into);
    return n ? [NSURL fileURLWithPath:Str(into, n)] : nil;
}

Page *g_page;

NSPasteboard *Clipboard(void) { return Testing() ? [NSPasteboard pasteboardWithName:@"starmap-wiki-test"] : NSPasteboard.generalPasteboard; }

void TidyMenu(NSMenu *menu) {
    for (NSInteger i = menu.numberOfItems - 1; i >= 0; i--)
        if ([menu itemAtIndex:i].separatorItem && (i == 0 || i == menu.numberOfItems - 1 || [menu itemAtIndex:i - 1].separatorItem)) [menu removeItemAtIndex:i];
}

/// Name, command and shortcut, for the Format menu and the context menu.
static NSArray<NSArray *> *ParagraphStyles(void) {
    NSNumber *option = @(NSEventModifierFlagOption);
    return @[ @[ @"Heading 1", @"h1", @"1", option ], @[ @"Heading 2", @"h2", @"2", option ], @[ @"Heading 3", @"h3", @"3", option ], @[ @"Heading 4", @"h4", @"4", option ], @[ @"Body", @"body", @"0", option ] ];
}

@implementation PageView

/// The scratchpad is used beside other apps, so its buttons work with the first click.
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return self == g_page.pad || [super acceptsFirstMouse:e]; }

- (BOOL)acceptsPreviewPanelControl:(QLPreviewPanel *)p { return YES; }
- (void)beginPreviewPanelControl:(QLPreviewPanel *)p { p.dataSource = g_page; p.delegate = g_page; }
- (void)endPreviewPanelControl:(QLPreviewPanel *)p {
    p.dataSource = nil;
    p.delegate = nil;
    [g_page takeKeysBack];
}

// A file gets the same commands as in the menu bar. Everywhere else, only the text commands stay.
- (void)willOpenMenu:(NSMenu *)menu withEvent:(NSEvent *)e {
    [super willOpenMenu:menu withEvent:e];
    if (g_page.pointed) {
        [menu removeAllItems];
        [g_page addFileCommands:menu];
    } else {
        for (NSMenuItem *i in menu.itemArray.copy) {
            for (NSString *no in @[ @"Reload", @"GoBack", @"GoForward", @"NewWindow", @"Download", @"OpenLink", @"CopyImage", @"CopyLink", @"Font", @"Paragraph Direction", @"Selection Direction" ])
                // The last three would change how text looks in ways Markdown can't store. They have no identifier.
                if ([i.identifier containsString:no] || [i.title isEqualToString:no]) { [menu removeItem:i]; break; }
        }
        if (g_page.canStyle) {
            [menu addItem:NSMenuItem.separatorItem];
            NSMenu *styles = [[NSMenu alloc] initWithTitle:@"Paragraph Style"];
            for (NSArray *i in ParagraphStyles()) [g_page addFormat:i to:styles];
            [menu addItemWithTitle:@"Paragraph Style" action:nil keyEquivalent:@""].submenu = styles;
        }
        if (g_page.inTable) {
            [menu addItem:NSMenuItem.separatorItem];
            [g_page addTableCommands:menu];
        }
    }
    TidyMenu(menu);
    if (Testing()) {
        RememberMenu(menu);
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

/// The window that the commands for text go to.
- (PageView *)front { return self.panel.keyWindow ? self.pad : self.web; }

- (void)run:(NSString *)js with:(NSString *)path { [self run:js with:path in:self.web]; }
- (void)run:(NSString *)js with:(NSString *)path in:(PageView *)web {
    [web callAsyncJavaScript:js arguments:@{ @"path": path } inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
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

static void CopyText(NSString *text) {
    if (Testing()) { printf("would copy %s\n", text.UTF8String); return; }
    [Clipboard() clearContents];
    [Clipboard() setString:text forType:NSPasteboardTypeString];
}

/// The text of the scratchpad with links that count from the Starmap folder. They can get longer.
static NSString *ForCopy(NSString *text) {
    NSData *utf8 = [text dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *into = [NSMutableData dataWithLength:utf8.length * 3];
    uint64_t n = wiki_for_copy(utf8.bytes, utf8.length, into.mutableBytes, into.length);
    return n ? [[NSString alloc] initWithBytes:into.bytes length:n encoding:NSUTF8StringEncoding] : text;
}

- (void)userContentController:(WKUserContentController *)u didReceiveScriptMessage:(WKScriptMessage *)m replyHandler:(void (^)(id, NSString *))reply {
    if (!m.frameInfo.isMainFrame || ![m.body isKindOfClass:NSDictionary.class]) { reply(nil, @"refused"); return; }
    NSDictionary *b = m.body;
    if ([m.name isEqualToString:@"write"]) {
        NSNumber *how = @{ @"save": @0, @"create": @1, @"aside": @2, @"move": @3, @"new": @4, @"fill": @5 }[b[@"how"] ?: @""];
        NSData *path = [b[@"path"] dataUsingEncoding:NSUTF8StringEncoding];
        NSData *opened = [b[@"opened"] ?: @"" dataUsingEncoding:NSUTF8StringEncoding];
        NSData *text = [b[@"text"] dataUsingEncoding:NSUTF8StringEncoding];
        if (!how || !path || !opened || !text) { reply(nil, @"bad message"); return; }
        reply(@(wiki_write(how.intValue, path.bytes, path.length, opened.bytes, opened.length, text.bytes, text.length)), nil);
        return;
    }
    NSString *what = b[@"do"];
    NSDictionary *file = b[@"file"] == NSNull.null ? nil : b[@"file"];
    if ([what isEqualToString:@"ask"]) { [self ask:b in:m.webView.window reply:reply]; return; }
    if ([what isEqualToString:@"trash"]) { reply([self trash:b[@"path"] ?: @""], nil); return; }
    if ([what isEqualToString:@"take"]) {
        reply([self takeFilesFrom:[b[@"from"] isEqual:@"drop"] ? [NSPasteboard pasteboardWithName:NSPasteboardNameDrag] : Clipboard()], nil);
        return;
    }
    if ([what isEqualToString:@"start"]) { reply(@(self.lastScroll), nil); return; }
    if ([what isEqualToString:@"groups"]) self.groups = b[@"groups"];
    else if ([what isEqualToString:@"place"]) {
        // The first page sets the place only once it has been scrolled to where it was.
        [self keepPlace:self.place scrolled:[b[@"y"] doubleValue]];
    } else if ([what isEqualToString:@"details"]) {
        self.details = b[@"rows"];
        [self tell];
    } else if ([what isEqualToString:@"state"] && m.webView == self.pad) self.padSource = [b[@"source"] boolValue];
    else if ([what isEqualToString:@"state"]) {
        self.source = [b[@"source"] boolValue];
        self.pictureChosen = [b[@"picture"] boolValue];
    }
    else if ([what isEqualToString:@"menu"]) {
        self.pointed = file;
        [self showMenu];
    } else if ([what isEqualToString:@"pick"]) {
        self.picked = file;
        if (QLPreviewPanel.sharedPreviewPanelExists && QLPreviewPanel.sharedPreviewPanel.visible) [QLPreviewPanel.sharedPreviewPanel reloadData];
    } else if ([what isEqualToString:@"point"]) {
        // A right click alone doesn't bring a window to the front, and the commands need to know which one it is.
        [m.webView.window makeKeyWindow];
        self.pointed = file;
        self.inTable = [b[@"table"] boolValue];
        self.canStyle = [b[@"style"] boolValue];
        self.picturePointed = [b[@"picture"] boolValue];
    }
    else if ([what isEqualToString:@"look"]) [self quickLook:nil];
    else if ([what isEqualToString:@"reveal"]) [self showInFinder:nil];
    else if ([what isEqualToString:@"copy"]) [self copyLink:nil];
    // The last two are from the scratchpad. The main window shows the page.
    else if ([what isEqualToString:@"copyText"]) CopyText(ForCopy(b[@"text"]));
    else if ([what isEqualToString:@"show"]) {
        [self.web.window makeKeyAndOrderFront:nil];
        [self takeKeysBack];
        [self run:@"wiki.open(path)" with:b[@"path"]];
    }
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

- (void)copyLink:(id)s { CopyText(self.file[@"link"]); }

- (void)addFormat:(NSArray *)i to:(NSMenu *)menu {
    NSMenuItem *item = [menu addItemWithTitle:i[0] action:@selector(format:) keyEquivalent:i[2]];
    item.keyEquivalentModifierMask = NSEventModifierFlagCommand | [i[3] unsignedIntegerValue];
    item.representedObject = i[1];
    item.target = self;
}

- (void)format:(NSMenuItem *)s { [self run:@"wiki.format(path)" with:s.representedObject in:self.front]; }

- (void)addTableCommands:(NSMenu *)menu {
    for (NSArray *i in @[ @[ @"Add Row Above", @"rowAbove" ], @[ @"Add Row Below", @"rowBelow" ], @[ @"Add Column Before", @"columnBefore" ], @[ @"Add Column After", @"columnAfter" ], @[], @[ @"Delete Row", @"deleteRow" ], @[ @"Delete Column", @"deleteColumn" ], @[ @"Delete Table", @"deleteTable" ] ]) {
        if (!i.count) { [menu addItem:NSMenuItem.separatorItem]; continue; }
        NSMenuItem *item = [menu addItemWithTitle:i[0] action:@selector(format:) keyEquivalent:@""];
        item.representedObject = i[1];
        item.target = self;
    }
}

- (void)resizeText:(NSMenuItem *)s { web_resize((int32_t)s.tag); }
- (void)switchTheme:(id)s { web_switch_theme(); }
- (void)toggleSidebar:(id)s { self.sidebarPressed = YES; [self tell]; }
- (void)showSource:(id)s { [self run:@"wiki.source()" with:@"" in:self.front]; }
- (void)goBeside:(NSMenuItem *)s { [self run:@"wiki.beside(path)" with:s.tag > 0 ? @"next" : @"previous"]; }
/// The picture under the pointer, or else the selected one.
- (void)editCaption:(id)s { [self run:@"wiki.caption(path)" with:self.pointed ? @"pointed" : @"selected"]; }
- (void)goTo:(NSMenuItem *)s { [self run:@"wiki.go(path)" with:s.representedObject]; }

/// Commands that begin with typing: search, Quick Open and Find.
- (void)find:(NSMenuItem *)s {
    // Searching all pages and Quick Open are only in the main window.
    PageView *web = [@[ @"all", @"open" ] containsObject:s.representedObject] ? self.web : self.front;
    [web.window makeKeyWindow];
    [web.window makeFirstResponder:web];
    [self run:@"wiki.find(path)" with:s.representedObject in:web];
}

- (BOOL)validateMenuItem:(NSMenuItem *)i {
    BOOL pad = self.front == self.pad, source = pad ? self.padSource : self.source;
    // The open page behind the scratchpad must not be changed by mistake.
    if (pad && !self.pointed && [@[ @"openFile:", @"quickLook:", @"showInFinder:", @"copyLink:", @"renamePage:", @"movePage:", @"trashPage:", @"setPreview:", @"editCaption:" ] containsObject:NSStringFromSelector(i.action)]) return NO;
    if (i.action == @selector(showScratchpad:)) { i.title = pad ? @"Hide Scratchpad" : @"Show Scratchpad"; return YES; }
    if (i.action == @selector(toggleSidebar:)) i.title = self.sidebar ? @"Hide Sidebar" : @"Show Sidebar";
    if (i.action == @selector(switchTheme:)) i.title = web_opposite() ? @"Use System Appearance" : web_is_dark() ? @"Use Light Appearance" : @"Use Dark Appearance";
    if (i.action == @selector(resizeText:)) return web_can_resize((int32_t)i.tag);
    if (i.action == @selector(toggleInspector:)) i.title = web_inspector() ? @"Hide Inspector" : @"Show Inspector";
    if (i.action == @selector(showSource:)) {
        i.title = source ? @"Hide Markdown Source" : @"Show Markdown Source";
        return pad || [self.place hasPrefix:@"/Pages/"];
    }
    if (i.action == @selector(editCaption:)) return self.pointed ? self.picturePointed : self.pictureChosen;
    if (i.action == @selector(chooseLanguage:)) {
        i.state = [i.representedObject isEqual:self.language];
        return YES;
    }
    if (i.action == @selector(toggleSidebar:) || i.action == @selector(goTo:) || i.action == @selector(switchTheme:) || i.action == @selector(find:) || i.action == @selector(toggleInspector:) || i.action == @selector(goBeside:)) return !self.web.window.attachedSheet;
    if ([self respondsToSelector:i.action] && [@[ @"newPage:", @"renamePage:", @"movePage:", @"trashPage:", @"setPreview:" ] containsObject:NSStringFromSelector(i.action)]) return [self canOrganize:i.action];
    if (i.action == @selector(format:)) return (pad || [self.place hasPrefix:@"/Pages/"]) && !source;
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
    NSMenu *app = [bar itemAtIndex:0].submenu;
    [app insertItemWithTitle:@"About Starmap Wiki" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@"" atIndex:0];
    [app insertItem:NSMenuItem.separatorItem atIndex:1];
    NSMenu *file = [[NSMenu alloc] initWithTitle:@"File"];
    add(file, 0, @"New Page…", @selector(newPage:), @"n", 0);
    add(file, 1, @"Quick Open…", @selector(find:), @"o", 0).representedObject = @"open";
    [file addItem:NSMenuItem.separatorItem];
    add(file, 3, @"Open", @selector(openFile:), @"", 0);
    add(file, 4, @"Quick Look", @selector(quickLook:), @"y", 0);
    [file addItem:NSMenuItem.separatorItem];
    add(file, 6, @"Rename…", @selector(renamePage:), @"", 0);
    [file addItem:self.moveItem];
    add(file, 8, @"Set Preview Picture…", @selector(setPreview:), @"", 0);
    [file addItem:NSMenuItem.separatorItem];
    add(file, 10, @"Show in Finder", @selector(showInFinder:), @"r", NSEventModifierFlagShift);
    [file addItem:NSMenuItem.separatorItem];
    add(file, 12, @"Move to Trash", @selector(trashPage:), @"", 0);
    [bar insertItemWithTitle:@"" action:nil keyEquivalent:@"" atIndex:1].submenu = file;

    NSMenu *edit = [bar itemAtIndex:2].submenu, *view = [bar itemAtIndex:3].submenu;
    NSInteger copy = [edit indexOfItemWithTarget:nil andAction:@selector(copy:)];
    add(edit, copy + 1, @"Copy Markdown Link", @selector(copyLink:), @"c", NSEventModifierFlagOption);
    NSMenu *find = [[NSMenu alloc] initWithTitle:@"Find"];
    for (NSArray *i in @[ @[ @"Find…", @"page", @"f", @0 ], @[ @"Find Next", @"next", @"g", @0 ], @[ @"Find Previous", @"previous", @"g", @(NSEventModifierFlagShift) ], @[ @"Search All Pages…", @"all", @"f", @(NSEventModifierFlagShift) ] ])
        add(find, find.numberOfItems, i[0], @selector(find:), i[2], [i[3] unsignedIntegerValue]).representedObject = i[1];
    [edit addItem:NSMenuItem.separatorItem];
    [edit addItemWithTitle:@"Find" action:nil keyEquivalent:@""].submenu = find;
    [self addSpellingMenusTo:edit];
    add(view, 0, @"Hide Sidebar", @selector(toggleSidebar:), @"s", NSEventModifierFlagControl);
    add(view, 1, @"Show Inspector", @selector(toggleInspector:), @"i", NSEventModifierFlagOption);
    add(view, 2, @"Show Scratchpad", @selector(showScratchpad:), @"n", NSEventModifierFlagShift);
    [view insertItem:NSMenuItem.separatorItem atIndex:3];
    add(view, 4, @"Show Markdown Source", @selector(showSource:), @"u", NSEventModifierFlagOption);
    [view insertItem:NSMenuItem.separatorItem atIndex:5];
    add(view, 6, @"Make Text Bigger", @selector(resizeText:), @"+", 0).tag = 1;
    // Command-Plus also works without the Shift key.
    NSMenuItem *plus = add(view, 7, @"Make Text Bigger", @selector(resizeText:), @"=", 0);
    plus.tag = 1;
    plus.hidden = YES;
    plus.allowsKeyEquivalentWhenHidden = YES;
    add(view, 8, @"Make Text Smaller", @selector(resizeText:), @"-", 0).tag = -1;
    add(view, 9, @"Make Text Normal Size", @selector(resizeText:), @"0", 0).tag = 0;
    [view insertItem:NSMenuItem.separatorItem atIndex:10];
    add(view, 11, @"Use Dark Appearance", @selector(switchTheme:), @"", 0);
    [view insertItem:NSMenuItem.separatorItem atIndex:12];

    NSMenu *go = [[NSMenu alloc] initWithTitle:@"Go"];
    add(go, 0, @"Back", @selector(goBack:), @"[", 0);
    add(go, 1, @"Forward", @selector(goForward:), @"]", 0);
    [go addItem:NSMenuItem.separatorItem];
    add(go, 3, @"Home", @selector(goTo:), @"h", NSEventModifierFlagShift).representedObject = @"/Pages/Home.md";
    for (NSArray *place in @[ @[ @"Rendered", @"/Pictures" ], @[ @"Reference", @"/Reference" ], @[ @"Models", @"/Models" ], @[ @"Plans", @"/Plans" ] ])
        add(go, go.numberOfItems, place[0], @selector(goTo:), @"", 0).representedObject = place[1];
    [go addItem:NSMenuItem.separatorItem];
    // Through the sidebar, from top to bottom.
    add(go, go.numberOfItems, @"Next in Sidebar", @selector(goBeside:), @"\uF701", NSEventModifierFlagOption).tag = 1;
    add(go, go.numberOfItems, @"Previous in Sidebar", @selector(goBeside:), @"\uF700", NSEventModifierFlagOption).tag = -1;
    [bar insertItemWithTitle:@"" action:nil keyEquivalent:@"" atIndex:4].submenu = go;

    NSMenu *format = [[NSMenu alloc] initWithTitle:@"Format"];
    NSEventModifierFlags shift = NSEventModifierFlagShift;
    for (NSArray *i in [ParagraphStyles() arrayByAddingObjectsFromArray:@[ @[],
        @[ @"Bold", @"bold", @"b", @0 ], @[ @"Italic", @"italic", @"i", @0 ], @[ @"Strikethrough", @"strikethrough", @"x", @(shift) ], @[ @"Code", @"code", @"e", @0 ], @[ @"Add Link…", @"link", @"k", @0 ], @[],
        @[ @"Bulleted List", @"bullets", @"8", @(shift) ], @[ @"Numbered List", @"numbers", @"7", @(shift) ], @[ @"Checklist", @"checklist", @"l", @(shift) ], @[ @"Quote…", @"quote", @"", @0 ], @[ @"Divider", @"divider", @"", @0 ], @[],
    ]]) {
        if (i.count) [self addFormat:i to:format];
        else [format addItem:NSMenuItem.separatorItem];
    }
    add(format, format.numberOfItems, @"Edit Caption…", @selector(editCaption:), @"", 0);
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

    if (!g_page) g_page = [Page new];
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
    [g_page restore];
    for (NSString *key in @[ @"URL", @"canGoBack", @"canGoForward" ]) [web addObserver:g_page forKeyPath:key options:0 context:NULL];
    [NSApp addObserver:g_page forKeyPath:@"effectiveAppearance" options:0 context:NULL];
    // Blood's sidebar and inspector only know clicks. A right click becomes a click that asks for the menu.
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskRightMouseDown | NSEventMaskLeftMouseDown handler:^NSEvent *(NSEvent *e) {
        BOOL asks = e.type == NSEventTypeRightMouseDown || e.modifierFlags & NSEventModifierFlagControl;
        if (!asks || e.window != window || window.attachedSheet || NSPointInRect(e.locationInWindow, NSMakeRect(NSMinX(web.frame), 0, web.frame.size.width, window.frame.size.height)) || e.locationInWindow.y >= NSMaxY(web.frame)) return e;
        g_page.menuWanted = YES;
        for (NSNumber *type in @[ @(NSEventTypeLeftMouseDown), @(NSEventTypeLeftMouseUp) ])
            [NSApp postEvent:[NSEvent mouseEventWithType:type.unsignedIntegerValue location:e.locationInWindow modifierFlags:0 timestamp:e.timestamp windowNumber:e.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1] atStart:NO];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ g_page.menuWanted = NO; });
        return nil;
    }];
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

/// True once after a right click in the sidebar or the inspector.
uint32_t web_wants_menu(void) {
    BOOL wanted = g_page.menuWanted;
    g_page.menuWanted = NO;
    return wanted;
}

void web_menu(const uint8_t *path, size_t path_len) { [g_page run:@"wiki.menu(path)" with:Str(path, path_len)]; }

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
    if (g_page.pad) [g_page run:@"wiki.changed()" with:@"" in:g_page.pad];
}

/// Tells Blood and the page about every change in the folder, also those made by other apps.
void web_watch(const uint8_t *folder, size_t folder_len) {
    NSURL *url = [NSURL fileURLWithPath:Str(folder, folder_len)];
    g_page.folder = url.path;
    FSEventStreamRef s = FSEventStreamCreate(NULL, FolderChanged, NULL, (__bridge CFArrayRef)@[ url.path ], kFSEventStreamEventIdSinceNow, 0.2, kFSEventStreamCreateFlagNoDefer);
    if (!s) return;
    FSEventStreamSetDispatchQueue(s, dispatch_get_main_queue());
    FSEventStreamStart(s);
}

/// Runs JavaScript and waits for the answer, for at most five seconds.
static id Ask(WKWebView *web, NSString *js, NSDictionary *arguments) {
    __block id answer = nil;
    __block BOOL done = NO;
    [web callAsyncJavaScript:js arguments:arguments inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) {
        answer = r;
        done = YES;
    }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!done && limit.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    return answer;
}

/// Saves everything in one window, and asks about pages that can't be saved as they are.
static void Finish(WKWebView *web) {
    for (NSDictionary *page in Ask(web, @"return await wiki.finish()", nil)) {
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
        } while (![Ask(web, @"return await wiki.resolve(path, how)", @{ @"path": page[@"path"], @"how": failed ? @"save" : first ? @"keepMine" : @"useTheirs" }) boolValue] && first && !Testing());
    }
}

/// The app is about to quit.
void web_finish(void) {
    if (g_page.pad) Finish(g_page.pad);
    if (g_page) Finish(g_page.web);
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

/// The page to begin with, or 0 for Home.
uint64_t web_last_page(uint8_t *into, size_t cap) {
    if (!g_page) g_page = [Page new];
    return Give(g_page.lastPage ?: @"", into, cap);
}

/// The rows of the inspector, one per line: level, name and path. Level 0 is the name of a group.
uint64_t web_details(uint8_t *into, size_t cap) { return Give(g_page.details ?: @"", into, cap); }
void web_detail(uint32_t row) { [g_page.web callAsyncJavaScript:@"wiki.detail(row)" arguments:@{ @"row": @(row) } inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil]; }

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
