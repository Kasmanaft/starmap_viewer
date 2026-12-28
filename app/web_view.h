#import <Cocoa/Cocoa.h>
#import <Quartz/Quartz.h>
#import <WebKit/WebKit.h>

typedef void (^Reply)(id, NSString *);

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
/// The Starmap folder on disk, and the folders inside Pages.
@property (copy) NSString *folder;
@property (copy) NSArray<NSString *> *groups;
@property uint64_t nextTask;
@property int wake, wakeRead;
@property BOOL sidebar, sidebarPressed, folderChanged, inTable, canStyle, menuWanted;
- (NSDictionary<NSString *, NSString *> *)file;
- (NSString *)place;
- (void)run:(NSString *)js with:(NSString *)path;
- (void)addTableCommands:(NSMenu *)menu;
- (void)addFormat:(NSArray *)i to:(NSMenu *)menu;
@end

/// Commands that change the folder, in organize.m.
@interface Page (Organize) <NSMenuDelegate>
- (void)ask:(NSDictionary *)question reply:(Reply)reply;
- (BOOL)trash:(NSString *)path;
- (NSArray<NSString *> *)takeFilesFrom:(NSPasteboard *)board;
- (void)addFileCommands:(NSMenu *)menu;
- (NSMenuItem *)moveItem;
- (BOOL)canOrganize:(SEL)action;
- (void)showMenu;
- (void)takeKeysBack;
- (void)newPage:(id)s;
- (void)renamePage:(id)s;
- (void)trashPage:(id)s;
- (void)setPreview:(id)s;
@end

extern Page *g_page;
/// The file on disk for a path such as "/Models/scout-ship.blend", or nil if Blood refuses it.
NSURL *FileFor(NSString *path);
/// The clipboard. Tests have their own, so they never replace what someone copied.
NSPasteboard *Clipboard(void);
/// Lines at the ends of a menu, and two lines in a row, are removed.
void TidyMenu(NSMenu *menu);

// testing.m
/// True while testing.m drives the app. Nothing outside the app is opened then.
BOOL Testing(void);
/// Performs the steps in STARMAP_STEPS.
void RunSteps(WKWebView *web);
/// The answer that a test prepared for the next question, or nil to really ask.
NSString *PreparedAnswer(NSString *question);
/// A context menu for the next "menu" step. It isn't shown in a test.
void RememberMenu(NSMenu *menu);
