// Drives the real window with real mouse and key events, for tests and for checking the looks.
//
// STARMAP_STEPS holds one step per line:
//   wait 0.5        click 100,324      double .row .name  right .cell
//   key [ cmd       key space          js wiki.here()     shot /path/picture.png
//   type Some text  sh echo x >> "$STARMAP_ROOT/Pages/Home.md"   quit (as with Command-Q)
//   drop /path/to/picture.png 600,400 (as from Finder, $STARMAP_ROOT is known)
//   clip /Pictures/a.png (puts it on the clipboard of the test)
//   menu Rename…    answer Jump gates|Technology (for the next question, or "cancel")
//   menus View (one menu, or all)    speak (what VoiceOver finds around the page)    window (its size)
//   opened 1000 (how long the first page took, and the limit, in milliseconds)
//   size 700,500    focus (prints which window has the keys)    in scratchpad (or main, for the next steps)
// Points are measured from the top left of the window. Anything else is a CSS selector in the page.
// The app quits after the last step.
//
// STARMAP_SELFTEST runs the editor test in selftest.js instead.
#import "web_view.h"
#include <dlfcn.h>
#include <sys/sysctl.h>

static NSString *Env(NSString *name) { return NSProcessInfo.processInfo.environment[name]; }

BOOL Testing(void) { return Env(@"STARMAP_STEPS") || Env(@"STARMAP_SELFTEST"); }

static NSMutableArray<NSString *> *g_answers;
static NSMenu *g_menu;
static NSDictionary *g_pointed;

NSString *PreparedAnswer(NSString *question) {
    printf("question: %s\n", [question stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].UTF8String);
    NSString *answer = g_answers.firstObject;
    if (answer) [g_answers removeObjectAtIndex:0];
    return answer;
}

void RememberMenu(NSMenu *menu) {
    g_menu = menu;
    g_pointed = g_page.pointed;
    printf("menu: %s\n", [[menu.itemArray valueForKey:@"title"] componentsJoinedByString:@", "].UTF8String);
}

static NSMenuItem *Find(NSMenu *menu, NSString *title) {
    if ([menu.delegate respondsToSelector:@selector(menuNeedsUpdate:)]) [menu.delegate menuNeedsUpdate:menu];
    for (NSMenuItem *i in menu.itemArray) {
        // Some titles depend on what is shown, such as "Hide Sidebar".
        if ([i.target respondsToSelector:@selector(validateMenuItem:)]) [i.target validateMenuItem:i];
        if ([i.title isEqualToString:title]) return i;
        NSMenuItem *inside = i.submenu ? Find(i.submenu, title) : nil;
        if (inside) return inside;
    }
    return nil;
}

// Chooses a command from the last context menu, or else from the menu bar.
static void Choose(NSString *title) {
    if (g_menu) g_page.pointed = g_pointed;
    NSMenuItem *i = (g_menu ? Find(g_menu, title) : nil) ?: Find(NSApp.mainMenu, title);
    g_menu = nil;
    if (!i.action || ([i.target respondsToSelector:@selector(validateMenuItem:)] && ![i.target validateMenuItem:i])) printf("not available: %s\n", title.UTF8String);
    else [NSApp sendAction:i.action to:i.target from:i];
    g_page.pointed = nil;
}

// The whole menu bar with its shortcuts. A command in brackets can't be chosen now, and one with a check mark is on.
static void Menus(NSMenu *menu, int depth) {
    [menu update];
    for (NSMenuItem *i in menu.itemArray) {
        if (i.separatorItem || i.hidden) continue;
        NSMutableString *keys = [NSMutableString string];
        NSEventModifierFlags m = i.keyEquivalentModifierMask;
        if (i.keyEquivalent.length) {
            if (m & NSEventModifierFlagControl) [keys appendString:@"⌃"];
            if (m & NSEventModifierFlagOption) [keys appendString:@"⌥"];
            if (m & NSEventModifierFlagShift) [keys appendString:@"⇧"];
            if (m & NSEventModifierFlagCommand) [keys appendString:@"⌘"];
            unichar c = [i.keyEquivalent characterAtIndex:0];
            [keys appendString:c == NSUpArrowFunctionKey ? @"↑" : c == NSDownArrowFunctionKey ? @"↓" : i.keyEquivalent.uppercaseString];
        }
        NSString *title = i.submenu.title.length ? i.submenu.title : i.title;
        printf("%s%s%s%s %s\n", [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0].UTF8String, i.state ? "✓ " : "", (i.enabled || i.submenu ? title : [NSString stringWithFormat:@"(%@)", title]).UTF8String, "", keys.UTF8String);
        if (i.submenu && i.submenu != NSApp.servicesMenu) Menus(i.submenu, depth + 1);
    }
}

// What VoiceOver finds outside the page: the kind of each element, what it says, and whether it is chosen.
static void Speak(id element, int depth) {
    if ([element isKindOfClass:WKWebView.class] || depth > 12) return;
    NSMutableArray *said = [NSMutableArray array];
    for (id text in @[ [element accessibilityTitle] ?: @"", [element accessibilityLabel] ?: @"", [element accessibilityValue] ?: @"" ]) if ([text description].length && ![said containsObject:[text description]]) [said addObject:[text description]];
    printf("%s%s %s%s\n", [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0].UTF8String, [[element accessibilityRole] substringFromIndex:2].UTF8String, [said componentsJoinedByString:@" | "].UTF8String, [element isAccessibilitySelected] ? " (chosen)" : "");
    for (id child in [element accessibilityChildren]) Speak(child, depth + 1);
}

static void Mouse(NSWindow *w, NSPoint at, NSString *verb) {
    BOOL right = [verb isEqualToString:@"right"];
    NSPoint p = NSMakePoint(at.x, w.contentView.bounds.size.height - at.y);
    for (NSInteger n = 1; n <= ([verb isEqualToString:@"double"] ? 2 : 1); n++)
        for (NSNumber *type in right ? @[ @(NSEventTypeRightMouseDown), @(NSEventTypeRightMouseUp) ] : @[ @(NSEventTypeLeftMouseDown), @(NSEventTypeLeftMouseUp) ])
            [NSApp postEvent:[NSEvent mouseEventWithType:type.unsignedIntegerValue location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:n pressure:1] atStart:NO];
}

static void Key(NSWindow *w, NSString *name, NSString *mods) {
    NSNumber *code = @{ @"space": @49, @"a": @0, @"i": @34, @"u": @32, @"return": @36, @"escape": @53, @"left": @123, @"right": @124, @"down": @125, @"up": @126,
        @"[": @33, @"]": @30, @"c": @8, @"h": @4, @"r": @15, @"b": @11, @"=": @24, @"-": @27, @"0": @29, @"n": @45, @"o": @31, @"f": @3, @"g": @5, @"k": @40, @"z": @6, @"tab": @48, @"delete": @51, @"s": @1, @"y": @16 }[name];
    if (!code) { printf("unknown key: %s\n", name.UTF8String); return; }
    CGEventFlags flags = 0;
    if ([mods containsString:@"cmd"]) flags |= kCGEventFlagMaskCommand;
    if ([mods containsString:@"alt"]) flags |= kCGEventFlagMaskAlternate;
    if ([mods containsString:@"ctrl"]) flags |= kCGEventFlagMaskControl;
    if ([mods containsString:@"shift"]) flags |= kCGEventFlagMaskShift;
    for (NSNumber *down in @[ @YES, @NO ]) {
        // macOS works out the characters, as for a real keyboard.
        CGEventRef made = CGEventCreateKeyboardEvent(NULL, code.unsignedShortValue, down.boolValue);
        CGEventSetFlags(made, flags);
        NSEvent *e = [NSEvent eventWithCGEvent:made];
        // A copied event never matches a shortcut with Shift or a button in a dialog, and the original one has no window.
        if (flags & kCGEventFlagMaskShift || w.attachedSheet) [NSApp sendEvent:e];
        else [NSApp postEvent:[NSEvent keyEventWithType:e.type location:NSZeroPoint modifierFlags:e.modifierFlags timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:(NSApp.keyWindow ?: w).windowNumber context:nil characters:e.characters charactersIgnoringModifiers:e.charactersIgnoringModifiers isARepeat:NO keyCode:e.keyCode] atStart:NO];
        CFRelease(made);
    }
}

// A picture of the app's own windows as they are on screen. It needs no permission.
static void Shot(NSWindow *w, NSString *path) {
    uint32_t number = (uint32_t)w.windowNumber;
    if (w.attachedSheet) {
        // macOS draws a dialog with another window around it, which has no NSWindow.
        for (NSDictionary *i in CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID)))
            if ([i[(id)kCGWindowOwnerPID] intValue] == getpid() && [i[(id)kCGWindowNumber] unsignedIntValue] > number) { number = [i[(id)kCGWindowNumber] unsignedIntValue]; break; }
    }
    CGImageRef (*shot)(CGRect, uint32_t, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    CGImageRef image = shot ? shot(CGRectNull, 1u << 3, number, 1u << 0) : NULL;
    if (!image) { printf("no picture\n"); return; }
    [[[[NSBitmapImageRep alloc] initWithCGImage:image] representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
    CGImageRelease(image);
}

// Files dragged from Finder, as WebKit sees them.
@interface Drag : NSObject <NSDraggingInfo>
@property (strong) NSWindow *window;
@property NSPoint at;
@end
@implementation Drag
@synthesize draggingFormation, animatesToDestination, numberOfValidItemsForDrop, springLoadingHighlight;
- (NSWindow *)draggingDestinationWindow { return self.window; }
- (NSDragOperation)draggingSourceOperationMask { return NSDragOperationCopy | NSDragOperationGeneric; }
- (NSPoint)draggingLocation { return self.at; }
- (NSPoint)draggedImageLocation { return self.at; }
- (NSImage *)draggedImage { return nil; }
- (NSPasteboard *)draggingPasteboard { return [NSPasteboard pasteboardWithName:NSPasteboardNameDrag]; }
- (id)draggingSource { return nil; }
- (NSInteger)draggingSequenceNumber { return 1; }
- (void)slideDraggedImageTo:(NSPoint)p {}
- (void)enumerateDraggingItemsWithOptions:(NSDraggingItemEnumerationOptions)o forView:(NSView *)v classes:(NSArray<Class> *)c searchOptions:(NSDictionary *)s usingBlock:(void (^)(NSDraggingItem *, NSInteger, BOOL *))b {}
- (void)resetSpringLoading {}
@end

static void Drop(WKWebView *web, NSString *file, NSPoint at, void (^on)(double)) {
    NSPasteboard *board = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag];
    [board clearContents];
    [board writeObjects:@[ [NSURL fileURLWithPath:file] ]];
    Drag *drag = [Drag new];
    drag.window = web.window;
    drag.at = NSMakePoint(at.x, web.window.contentView.bounds.size.height - at.y);
    [web draggingEntered:drag];
    // WebKit asks the page in between, so it needs a moment before each step.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
        NSDragOperation may = [web draggingUpdated:drag];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
            BOOL took = may != NSDragOperationNone && [web prepareForDragOperation:drag] && [web performDragOperation:drag];
            if (took) [web concludeDragOperation:drag];
            else {
                printf("the page doesn't take it\n");
                [web draggingExited:drag];
            }
            on(0.4);
        });
    });
}

static void CheckFocus(void) {
    static BOOL told;
    if (NSApp.active || told) return;
    told = YES;
    fprintf(stderr, "%s has the focus, so clicks and keys may have missed. Run the test again.\n", NSWorkspace.sharedWorkspace.frontmostApplication.localizedName.UTF8String ?: "Another app");
}

/// When the app was started, in milliseconds since 1970, as in the page.
static double Started(void) {
    struct kinfo_proc p;
    size_t size = sizeof p;
    int name[] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid() };
    return sysctl(name, 4, &p, &size, NULL, 0) ? 0 : p.kp_proc.p_starttime.tv_sec * 1000.0 + p.kp_proc.p_starttime.tv_usec / 1000.0;
}

static void Next(WKWebView *web, NSArray<NSString *> *steps, NSUInteger i) {
    fflush(stdout);
    if (i) CheckFocus();
    if (i == steps.count) exit(0);
    NSString *step = steps[i];
    NSRange gap = [step rangeOfString:@" "];
    NSString *verb = gap.length ? [step substringToIndex:gap.location] : step, *rest = gap.length ? [step substringFromIndex:gap.location + 1] : @"";
    NSArray<NSString *> *words = [rest componentsSeparatedByString:@" "];
    void (^on)(double) = ^(double s) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ Next(web, steps, i + 1); }); };
    if ([verb isEqualToString:@"wait"]) { on(rest.doubleValue); return; }
    if ([verb isEqualToString:@"in"]) {
        PageView *to = [rest isEqualToString:@"scratchpad"] ? g_page.pad : g_page.web;
        if (!to) printf("there is no %s\n", rest.UTF8String);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{ Next(to ?: web, steps, i + 1); });
        return;
    }
    if ([verb isEqualToString:@"js"]) {
        [web callAsyncJavaScript:[@"return JSON.stringify(await (" stringByAppendingFormat:@"%@)) ?? ''", rest] arguments:nil inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) {
            printf("%s\n", r ? [r UTF8String] : [e.userInfo[@"WKJavaScriptExceptionMessage"] description].UTF8String);
            on(0);
        }];
        return;
    }
    if ([verb isEqualToString:@"opened"]) {
        [web callAsyncJavaScript:@"return performance.timeOrigin + performance.getEntriesByName('shown')[0].startTime" arguments:nil inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) {
            printf("First page after the start %.0f %s\n", [r doubleValue] - Started(), rest.UTF8String);
            on(0);
        }];
        return;
    }
    if ([@[ @"click", @"double", @"right" ] containsObject:verb]) {
        NSArray<NSString *> *xy = [rest componentsSeparatedByString:@","];
        if (xy.count == 2 && xy[0].doubleValue > 0) { Mouse(web.window, NSMakePoint(xy[0].doubleValue, xy[1].doubleValue), verb); on(0.25); return; }
        [web callAsyncJavaScript:@"const e = document.querySelector(css); if (!e) return null; e.scrollIntoView({ block: 'nearest' }); const b = e.getClientRects()[0]; return [b.x + b.width / 2, b.y + b.height / 2]" arguments:@{ @"css": rest } inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) {
            if (![r isKindOfClass:NSArray.class]) printf("nothing matches %s\n", rest.UTF8String);
            else Mouse(web.window, NSMakePoint(web.frame.origin.x + [r[0] doubleValue], NSHeight(web.superview.bounds) - NSMaxY(web.frame) + [r[1] doubleValue]), verb);
            on(0.25);
        }];
        return;
    }
    if ([verb isEqualToString:@"drop"]) {
        NSRange last = [rest rangeOfString:@" " options:NSBackwardsSearch];
        NSArray<NSString *> *xy = [[rest substringFromIndex:last.location + 1] componentsSeparatedByString:@","];
        NSString *root = NSProcessInfo.processInfo.environment[@"STARMAP_ROOT"] ?: @"";
        Drop(web, [[rest substringToIndex:last.location] stringByReplacingOccurrencesOfString:@"$STARMAP_ROOT" withString:root], NSMakePoint(xy[0].doubleValue, xy[1].doubleValue), on);
        return;
    }
    if ([verb isEqualToString:@"type"] && web.window.attachedSheet) {
        [(NSText *)web.window.attachedSheet.firstResponder insertText:rest];
        on(0.1);
        return;
    }
    if ([verb isEqualToString:@"type"]) {
        // As from the keyboard, one letter after the other.
        [web callAsyncJavaScript:@"for (const c of text) { document.execCommand('insertText', false, c); await new Promise(r => setTimeout(r, 8)) }" arguments:@{ @"text": rest } inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) { on(0); }];
        return;
    }
    if ([verb isEqualToString:@"sh"]) {
        // Another app at work. Its output goes with the answers.
        NSTask *t = [NSTask new];
        t.launchPath = @"/bin/sh";
        t.arguments = @[ @"-c", rest ];
        t.terminationHandler = ^(NSTask *x) { dispatch_async(dispatch_get_main_queue(), ^{ on(0); }); };
        [t launch];
        return;
    }
    if ([verb isEqualToString:@"clip"]) {
        [Clipboard() clearContents];
        [Clipboard() setData:[NSData dataWithContentsOfFile:[NSProcessInfo.processInfo.environment[@"STARMAP_ROOT"] stringByAppendingString:rest]] forType:NSPasteboardTypePNG];
        on(0);
        return;
    }
    if ([verb isEqualToString:@"answer"]) {
        if (!g_answers) g_answers = [NSMutableArray array];
        [g_answers addObject:rest];
        on(0);
        return;
    }
    if ([verb isEqualToString:@"menu"]) { Choose(rest); on(0.25); return; }
    if ([verb isEqualToString:@"quit"]) { [NSApp sendAction:NSSelectorFromString(@"cmdQuit:") to:nil from:nil]; return; }
    if ([verb isEqualToString:@"size"]) [web.window setContentSize:NSMakeSize(words[0].doubleValue, [[rest componentsSeparatedByString:@","][1] doubleValue])];
    else if ([verb isEqualToString:@"key"]) Key(web.window, words[0], words.count > 1 ? words[1] : @"");
    else if ([verb isEqualToString:@"shot"]) Shot(web.window, rest);
    else if ([verb isEqualToString:@"speak"]) for (id child in web.window.contentView.accessibilityChildren) Speak(child, 0);
    else if ([verb isEqualToString:@"menus"]) {
        // One menu, or all of them.
        for (NSMenuItem *i in NSApp.mainMenu.itemArray) if (!rest.length || [i.submenu.title isEqualToString:rest]) Menus(i.submenu, 0);
    }
    else if ([verb isEqualToString:@"window"]) printf("%s\n", NSStringFromSize(web.window.frame.size).UTF8String);
    else if ([verb isEqualToString:@"focus"]) printf("focus: %s%s\n", NSApp.keyWindow == g_page.web.window ? "window" : NSApp.keyWindow && NSApp.keyWindow == g_page.panel ? "scratchpad" : web.window.attachedSheet ? "dialog" : NSApp.keyWindow ? "Quick Look" : "none", NSApp.active ? "" : ", app in the background");
    else if (step.length) printf("unknown step: %s\n", step.UTF8String);
    on(step.length ? 0.25 : 0);
}

void RunSteps(WKWebView *web) {
    static BOOL started;
    if (started) return;
    started = YES;
    if (Env(@"STARMAP_STEPS")) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ Next(web, [Env(@"STARMAP_STEPS") componentsSeparatedByString:@"\n"], 0); });
        return;
    }
    [web callAsyncJavaScript:@"return JSON.stringify(await wiki.selftest(), null, 1)" arguments:nil inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id r, NSError *e) {
        printf("%s\n", r ? [r UTF8String] : e.description.UTF8String);
        fflush(stdout);
        exit(r ? 0 : 1);
    }];
}
