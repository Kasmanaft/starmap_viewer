// New, renamed, moved and deleted pages, and pictures from outside. The Mac asks the questions
// here, organize.js decides what to do, and Blood changes the files.
#import "web_view.h"
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <sys/clonefile.h>
#include <unistd.h>

// Written in Blood, in main.blood. Adds a picture or a preview and writes its new path into `into`.
extern uint64_t wiki_add(int32_t how, const uint8_t *name, size_t name_len, const uint8_t *data, size_t data_len, uint8_t *into, size_t cap);
enum { kPicture = 0, kPreview = 1 };

static NSString *Add(int32_t how, NSString *name, NSData *data) {
    NSData *utf8 = [name dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t into[4096];
    uint64_t n = data.length ? wiki_add(how, utf8.bytes, utf8.length, data.bytes, data.length, into, sizeof into) : 0;
    return n ? [[NSString alloc] initWithBytes:into length:n encoding:NSUTF8StringEncoding] : nil;
}

static NSData *PNG(NSData *any) {
    CGImageSourceRef from = any ? CGImageSourceCreateWithData((__bridge CFDataRef)any, NULL) : NULL;
    if (!from) return nil;
    if ([(__bridge NSString *)CGImageSourceGetType(from) isEqualToString:UTTypePNG.identifier]) { CFRelease(from); return any; }
    CGImageRef image = CGImageSourceCreateImageAtIndex(from, 0, NULL);
    CFRelease(from);
    if (!image) return nil;
    NSData *png = [[[NSBitmapImageRep alloc] initWithCGImage:image] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    CGImageRelease(image);
    return png;
}

static NSString *Trimmed(NSString *s) { return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; }

/// A name that is also a good file name.
static BOOL GoodName(NSString *s) {
    s = Trimmed(s);
    return s.length && ![s hasPrefix:@"."] && [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/:\n"]].location == NSNotFound;
}

@implementation Page (Organize)

/// A standard Mac dialog. "name" adds a field for a name, and "groups" a menu with the groups. The
/// answer is null after Cancel. With "free", the text can be anything, also nothing.
- (void)ask:(NSDictionary *)q in:(NSWindow *)window reply:(Reply)reply {
    NSArray<NSString *> *groups = q[@"groups"];
    if (Testing()) {
        NSString *text = [@[ q[@"title"], q[@"info"] ?: @"" ] componentsJoinedByString:@" "];
        if (!q[@"ok"]) {
            printf("message: %s\n", text.UTF8String);
            reply(nil, nil);
            return;
        }
        NSString *answer = PreparedAnswer(text);
        if (answer) {
            NSArray<NSString *> *parts = [answer componentsSeparatedByString:@"|"];
            reply([answer isEqualToString:@"cancel"] ? nil : @{ @"name": parts[0], @"group": parts.count > 1 ? parts[1] : q[@"group"] ?: @"" }, nil);
            return;
        }
    }
    NSAlert *alert = [NSAlert new];
    alert.messageText = q[@"title"];
    alert.informativeText = q[@"info"] ?: @"";
    NSButton *ok = [alert addButtonWithTitle:q[@"ok"] ?: @"OK"];
    if (q[@"ok"]) [alert addButtonWithTitle:@"Cancel"];
    NSTextField *name;
    NSPopUpButton *group;
    id watch;
    if (q[@"name"]) {
        name = [NSTextField textFieldWithString:q[@"name"]];
        name.accessibilityLabel = @"Name";
        [name.widthAnchor constraintEqualToConstant:230].active = YES;
        NSMutableArray *rows = [NSMutableArray arrayWithObject:groups ? @[ [NSTextField labelWithString:@"Name:"], name ] : @[ name ]];
        if (groups) {
            group = [NSPopUpButton new];
            [group addItemWithTitle:@"None"];
            if (groups.count) [group.menu addItem:NSMenuItem.separatorItem];
            for (NSString *g in groups) [group addItemWithTitle:g];
            if ([groups containsObject:q[@"group"]]) [group selectItemWithTitle:q[@"group"]];
            [rows addObject:@[ [NSTextField labelWithString:@"Group:"], group ]];
        }
        NSGridView *grid = [NSGridView gridViewWithViews:rows];
        grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
        if (groups) [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        grid.frame = (NSRect){ .size = grid.fittingSize };
        alert.accessoryView = grid;
        alert.window.initialFirstResponder = name;
        // Return in the field presses the button.
        name.target = ok;
        name.action = @selector(performClick:);
        ((NSTextFieldCell *)name.cell).sendsActionOnEndEditing = NO;
        BOOL (^good)(void) = ^BOOL { return [q[@"free"] boolValue] || GoodName(name.stringValue); };
        ok.enabled = good();
        watch = [NSNotificationCenter.defaultCenter addObserverForName:NSControlTextDidChangeNotification object:name queue:nil usingBlock:^(NSNotification *n) { ok.enabled = good(); }];
    }
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse r) {
        if (watch) [NSNotificationCenter.defaultCenter removeObserver:watch];
        [self takeKeysBack];
        NSString *chosen = group.indexOfSelectedItem > 0 ? group.titleOfSelectedItem : @"";
        reply(r == NSAlertFirstButtonReturn ? @{ @"name": Trimmed(name.stringValue ?: @""), @"group": chosen } : nil, nil);
    }];
}

/// After a dialog closes, the keys go back to the page. macOS doesn't do that by itself here.
- (void)takeKeysBack {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.panel.keyWindow) { [self.panel makeFirstResponder:self.pad]; return; }
        if (self.web.window.attachedSheet || (NSApp.keyWindow && NSApp.keyWindow != self.web.window)) return;
        [self.web.window makeKeyWindow];
        [self.web.window makeFirstResponder:self.web];
    });
}

/// Deleting always means the Trash, and only pages can be deleted. Returns why it failed, or nil.
- (NSString *)trash:(NSString *)path {
    NSURL *file = FileFor(path);
    if (!file || ![path hasPrefix:@"/Pages/"] || ![path.pathExtension.lowercaseString isEqualToString:@"md"]) return @"Only pages can be deleted.";
    NSError *error;
    NSString *test = NSProcessInfo.processInfo.environment[@"STARMAP_TRASH"];
    if (Testing() && test) return [NSFileManager.defaultManager moveItemAtURL:file toURL:[[NSURL fileURLWithPath:test] URLByAppendingPathComponent:file.lastPathComponent] error:&error] ? nil : error.localizedDescription;
    // If Documents is in iCloud Drive, macOS 27 refuses the Trash until the app has cloned a file
    // there, although the app may use the folder. Saving does that, but reading doesn't. The tests
    // can't notice this, because their folder isn't in Documents.
    NSString *clone = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if (clonefile(file.fileSystemRepresentation, clone.fileSystemRepresentation, 0) == 0) unlink(clone.fileSystemRepresentation);
    NSURL *there;
    BOOL ok = [NSFileManager.defaultManager trashItemAtURL:file resultingItemURL:&there error:&error];
    if (Testing()) printf("in the Trash: %s\n", there.path.UTF8String ?: "nothing");
    return ok ? nil : error.localizedDescription ?: @"";
}

/// The path inside the Starmap folder, or nil for a file that is somewhere else.
- (NSString *)pathOf:(NSURL *)url {
    NSString *file = url.URLByResolvingSymlinksInPath.path, *folder = [NSURL fileURLWithPath:self.folder].URLByResolvingSymlinksInPath.path;
    if (![file hasPrefix:[folder stringByAppendingString:@"/"]]) return nil;
    NSString *path = [file substringFromIndex:folder.length];
    return FileFor(path) ? path : nil;
}

/// The files that were dropped or pasted. A picture from outside is copied into Reference first.
- (NSArray<NSString *> *)takeFilesFrom:(NSPasteboard *)board {
    NSMutableArray *paths = [NSMutableArray array];
    NSArray<NSURL *> *urls = [board readObjectsForClasses:@[ NSURL.class ] options:@{ NSPasteboardURLReadingFileURLsOnlyKey: @YES }];
    for (NSURL *url in urls) {
        UTType *type;
        [url getResourceValue:&type forKey:NSURLContentTypeKey error:nil];
        NSString *path = [self pathOf:url];
        if (!path && [type conformsToType:UTTypeImage]) path = Add(kPicture, url.lastPathComponent, [NSData dataWithContentsOfURL:url]);
        if (path) [paths addObject:path];
    }
    if (!urls.count) {
        NSString *path = Add(kPicture, @"Picture.png", PNG([board dataForType:NSPasteboardTypePNG] ?: [board dataForType:NSPasteboardTypeTIFF]));
        if (path) [paths addObject:path];
    }
    if (!paths.count) NSBeep();
    return paths;
}

#pragma mark Commands

- (void)newPage:(id)s { [self run:@"wiki.newPage()" with:@""]; }
- (void)renamePage:(id)s { [self run:@"wiki.rename(path)" with:self.file[@"path"]]; }
- (void)trashPage:(id)s { [self run:@"wiki.trash(path)" with:self.file[@"path"]]; }
- (void)movePage:(NSMenuItem *)s {
    NSString *group = s.representedObject;
    [self.web callAsyncJavaScript:@"wiki.moveTo(path, group)" arguments:@{ @"path": self.file[@"path"], @"group": group ?: NSNull.null } inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
}

- (void)setPreview:(id)s {
    NSString *model = self.file[@"path"];
    void (^use)(NSURL *) = ^(NSURL *url) {
        if (Add(kPreview, model, PNG([NSData dataWithContentsOfURL:url]))) return;
        [self ask:@{ @"title": @"This picture can’t be used" } in:self.web.window reply:^(id r, NSString *e) {}];
    };
    if (Testing()) {
        NSString *answer = PreparedAnswer([@"Preview picture for " stringByAppendingString:model]);
        if (answer) { use(FileFor(answer)); return; }
    }
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.directoryURL = [[NSURL fileURLWithPath:self.folder] URLByAppendingPathComponent:@"Pictures"];
    panel.allowedContentTypes = @[ UTTypeImage ];
    panel.prompt = @"Choose";
    [panel beginSheetModalForWindow:self.web.window completionHandler:^(NSModalResponse r) {
        [self takeKeysBack];
        if (r == NSModalResponseOK) use(panel.URL);
    }];
}

- (BOOL)canOrganize:(SEL)action {
    NSString *path = self.file[@"path"];
    if (action == @selector(newPage:)) return YES;
    if (action == @selector(setPreview:)) return [path.pathExtension.lowercaseString isEqualToString:@"blend"];
    // The app always opens with Home, so it stays where it is.
    return [path hasPrefix:@"/Pages/"] && ![path isEqualToString:@"/Pages/Home.md"];
}

- (NSMenuItem *)moveItem {
    NSMenuItem *move = [[NSMenuItem alloc] initWithTitle:@"Move To" action:@selector(movePage:) keyEquivalent:@""];
    move.target = self;
    move.submenu = [[NSMenu alloc] initWithTitle:@"Move To"];
    move.submenu.delegate = self;
    return move;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    NSArray<NSString *> *parts = self.file[@"path"].pathComponents;
    NSString *now = parts.count > 3 ? [[parts subarrayWithRange:NSMakeRange(2, parts.count - 3)] componentsJoinedByString:@"/"] : @"";
    void (^add)(NSString *, NSString *) = ^(NSString *title, NSString *group) {
        NSMenuItem *i = [menu addItemWithTitle:title action:[group isEqualToString:now] ? nil : @selector(movePage:) keyEquivalent:@""];
        i.representedObject = group;
        i.target = self;
        i.state = [group isEqualToString:now];
    };
    for (NSString *group in self.groups) add(group, group);
    add(@"No Group", @"");
    [menu addItem:NSMenuItem.separatorItem];
    add(@"New Group…", nil);
}

/// The commands for one file, for a context menu.
- (void)addFileCommands:(NSMenu *)menu {
    NSString *path = self.file[@"path"];
    BOOL page = [path hasPrefix:@"/Pages/"];
    void (^add)(NSString *, SEL) = ^(NSString *title, SEL action) { [menu addItemWithTitle:title action:action keyEquivalent:@""].target = self; };
    add(@"Open", @selector(openFile:));
    if (!page) add(@"Quick Look", @selector(quickLook:));
    if (self.picturePointed) add(@"Edit Caption…", @selector(editCaption:));
    [menu addItem:NSMenuItem.separatorItem];
    if ([self canOrganize:@selector(renamePage:)]) {
        add(@"Rename…", @selector(renamePage:));
        [menu addItem:self.moveItem];
    }
    if ([self canOrganize:@selector(setPreview:)]) add(@"Set Preview Picture…", @selector(setPreview:));
    [menu addItem:NSMenuItem.separatorItem];
    add(@"Show in Finder", @selector(showInFinder:));
    add(@"Copy Markdown Link", @selector(copyLink:));
    [menu addItem:NSMenuItem.separatorItem];
    if ([self canOrganize:@selector(trashPage:)]) add(@"Move to Trash", @selector(trashPage:));
    TidyMenu(menu);
}

/// The context menu for a page in the sidebar.
- (void)showMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    [self addFileCommands:menu];
    if (Testing()) { RememberMenu(menu); return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ self.pointed = nil; });
    });
}
@end
