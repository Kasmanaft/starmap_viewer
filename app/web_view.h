#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

/// True while testing.m drives the app. Nothing outside the app is opened then.
BOOL Testing(void);
/// Performs the steps in STARMAP_STEPS.
void RunSteps(WKWebView *web);
