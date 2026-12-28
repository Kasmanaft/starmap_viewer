// The scratchpad window: a small editor that stays in front of other apps, for notes that aren't a
// page yet. Blood keeps its text, see core/scratchpad.blood.
#import "web_view.h"

/// Closing only hides it, and Escape does nothing, so the text stays at hand.
@interface ScratchpadPanel : NSPanel
@end
@implementation ScratchpadPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (void)cancelOperation:(id)s {}
- (void)close {
    [super close];
    if (NSApp.active) [g_page takeKeysBack];
    [g_page tell];
}
@end

@implementation Page (Scratchpad)

/// The menu command also puts it away again.
- (void)showScratchpad:(id)s {
    if (self.panel.keyWindow) { [self.panel close]; return; }
    if (!self.panel) [self makeScratchpad];
    [self.panel makeKeyAndOrderFront:nil];
    [self.panel makeFirstResponder:self.pad];
    [self run:@"wiki.begin()" with:@"" in:self.pad];
    [self tell];
}

- (void)makeScratchpad {
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView | NSWindowStyleMaskNonactivatingPanel;
    NSPanel *panel = [[ScratchpadPanel alloc] initWithContentRect:NSMakeRect(0, 0, 440, 520) styleMask:style backing:NSBackingStoreBuffered defer:YES];
    panel.title = @"Scratchpad";
    panel.titlebarAppearsTransparent = YES;
    panel.releasedWhenClosed = NO;
    panel.hidesOnDeactivate = NO;
    panel.floatingPanel = YES;
    panel.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenAuxiliary;
    panel.backgroundColor = NSColor.textBackgroundColor;
    panel.minSize = NSMakeSize(340, 260);
    PageView *web = [[PageView alloc] initWithFrame:NSZeroRect configuration:self.web.configuration];
    web.navigationDelegate = self;
    web.pageZoom = self.web.pageZoom;
    [web setValue:@NO forKey:@"drawsBackground"];
    web.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *all = panel.contentView;
    [all addSubview:web];
    [NSLayoutConstraint activateConstraints:@[
        [web.leadingAnchor constraintEqualToAnchor:all.leadingAnchor], [web.trailingAnchor constraintEqualToAnchor:all.trailingAnchor],
        [web.topAnchor constraintEqualToAnchor:((NSLayoutGuide *)panel.contentLayoutGuide).topAnchor], [web.bottomAnchor constraintEqualToAnchor:all.bottomAnchor] ]];
    self.pad = web;
    self.panel = panel;
    [panel center];
    if (!Testing()) [panel setFrameAutosaveName:@"Scratchpad"];
    [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"starmap://folder/editor/scratchpad.html"]]];
}
@end

/// The button in the toolbar. The menu command first brings an open scratchpad to the front.
void web_scratchpad(void) {
    if (g_page.panel.visible) [g_page.panel close]; else [g_page showScratchpad:nil];
}

uint32_t web_scratchpad_shown(void) { return g_page.panel.visible; }
