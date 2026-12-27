#import <XCTest/XCTest.h>
#import "ThumbnailPanel.h"
#import "CustomWindow.h"
#import "FullImagePanel.h"
#import "PreferenceController.h"
#import <Carbon/Carbon.h>

@interface Controller (ThumbnailActivationTesting)
- (void)orderViewerWindows;
- (void)applicationDidBecomeActive:(NSNotification *)notification;
@end

@interface FocusTestWindow : CustomWindow
@property BOOL focused;
@end

@implementation FocusTestWindow
- (BOOL)isVisible { return self.focused; }
- (BOOL)isKeyWindow { return self.focused; }
- (void)saveFrameUsingName:(NSWindowFrameAutosaveName)name {}
- (void)miniaturize:(id)sender {}
@end

// XCTest may be in the background. Record which window is asked to take input.
@interface ActivationTestWindow : CustomWindow
@property BOOL showing;
@property BOOL requestedKey;
@end

@implementation ActivationTestWindow
- (BOOL)isVisible { return self.showing; }
- (void)orderFrontRegardless { self.showing = YES; }
- (void)makeMainWindow {}
- (void)makeKeyAndOrderFront:(id)sender { self.requestedKey = YES; }
- (void)makeKeyWindow { self.requestedKey = YES; }
@end

@interface FocusTestPanel : ThumbnailPanel
@property BOOL showing;
@end
@implementation FocusTestPanel
- (BOOL)isVisible { return self.showing; }
- (void)performClose:(id)sender { self.showing = NO; [super performClose:sender]; }
@end

@interface FocusRecordingViewer : Controller
@property int keyReturns;
@end

@implementation FocusRecordingViewer
- (void)returnKeyToViewer { self.keyReturns++; }
@end

@interface ThumbnailPanelFocusTests : XCTestCase
@property (nonatomic, strong) FocusRecordingViewer *viewer;
@property (nonatomic, strong) FocusTestWindow *window;
@property (nonatomic, strong) ThumbnailController *grid;
@property (nonatomic, strong) ThumbnailPanel *panel;
@property NSApplicationPresentationOptions originalOptions;
@end

@implementation ThumbnailPanelFocusTests

- (void)setUp
{
	[super setUp];
	self.originalOptions = NSApp.presentationOptions;
	NSApp.presentationOptions = NSApplicationPresentationDefault;
	self.viewer = [FocusRecordingViewer new];
	self.window = [[FocusTestWindow alloc] initWithContentRect:NSMakeRect(50, 50, 640, 480)
		styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
		backing:NSBackingStoreBuffered defer:YES];
	self.window.releasedWhenClosed = NO;
	[self.window setValue:@(self.window.styleMask) forKey:@"windowedStyleMask"];
	[self.window setHideMenuBar:YES];
	[self.viewer setValue:self.window forKey:@"window"];
	self.grid = [ThumbnailController new];
	[self.grid setValue:self.viewer forKey:@"controller"];
	[self.viewer setValue:self.grid forKey:@"thumController"];
	self.panel = [[FocusTestPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
		styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
	[self.panel setValue:self.grid forKey:@"target"];
	[self.grid setValue:self.panel forKey:@"panel"];
}

- (void)tearDown
{
	self.window.focused = NO;
	[self.window close];
	NSApp.presentationOptions = self.originalOptions;
	[super tearDown];
}

- (void)testGridKeepsTheMenuBarOverAWindowedViewer
{
	[self.panel becomeKeyWindow];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationDefault);
}

- (void)testDelayedFileActivationGivesInputToTheAlreadyOpenGrid
{
	ActivationTestWindow *reader = [ActivationTestWindow new];
	ActivationTestWindow *thumbnails = [ActivationTestWindow new];
	[self.viewer setValue:reader forKey:@"window"];
	[self.viewer setValue:self.grid forKey:@"thumController"];
	[self.grid setValue:thumbnails forKey:@"panel"];
	thumbnails.showing = YES;
	[self.viewer orderViewerWindows];
	XCTAssertTrue(reader.showing);
	XCTAssertFalse(reader.requestedKey);
	XCTAssertTrue(thumbnails.requestedKey);

	thumbnails.showing = NO;
	thumbnails.requestedKey = NO;
	[self.viewer orderViewerWindows];
	XCTAssertTrue(reader.requestedKey);
	XCTAssertFalse(thumbnails.requestedKey);
}

- (void)testSortControlsUseLightTextOnTheDarkThumbnailToolbar
{
	ThumbnailController *grid = [(Controller *)NSApp.delegate valueForKey:@"thumController"];
	NSWindow *panel = grid.thumbnailWindow;
	XCTAssertNotNil(panel);
	NSAppearance *original = panel.appearance;
	@try {
		for (NSAppearanceName name in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
			panel.appearance = [NSAppearance appearanceNamed:name];
			for (NSString *outlet in @[@"sortPopUpButton", @"sortDescendingButton"]) {
				NSControl *control = [grid valueForKey:outlet];
				XCTAssertEqual(control.window, panel);
				[control.effectiveAppearance performAsCurrentDrawingAppearance:^{
					NSColor *text = [NSColor.controlTextColor colorUsingColorSpace:NSColorSpace.genericGrayColorSpace];
					XCTAssertGreaterThan(text.whiteComponent, 0.75, @"%@ in %@", outlet, name);
				}];
			}
		}
	} @finally {
		panel.appearance = original;
	}
}

- (void)testReactivationReturnsKeysToTheGridOnlyWhenTheReaderTookFocus
{
	ActivationTestWindow *thumbnails = [ActivationTestWindow new];
	[self.viewer setValue:self.grid forKey:@"thumController"];
	[self.grid setValue:thumbnails forKey:@"panel"];
	thumbnails.showing = YES;
	[self.viewer applicationDidBecomeActive:nil];
	XCTAssertFalse(thumbnails.requestedKey);
	self.window.focused = YES;
	[self.viewer applicationDidBecomeActive:nil];
	XCTAssertTrue(thumbnails.requestedKey);
	thumbnails.showing = NO;
	thumbnails.requestedKey = NO;
	[self.viewer applicationDidBecomeActive:nil];
	XCTAssertFalse(thumbnails.requestedKey);
}

- (void)testReactivationReturnsKeysToVisibleGridWhenNoWindowIsKey
{
	ActivationTestWindow *reader = [ActivationTestWindow new];
	reader.showing = YES;
	ActivationTestWindow *thumbnails = [ActivationTestWindow new];
	thumbnails.showing = YES;
	[self.viewer setValue:reader forKey:@"window"];
	[self.viewer setValue:self.grid forKey:@"thumController"];
	[self.grid setValue:thumbnails forKey:@"panel"];
	[self.viewer applicationDidBecomeActive:nil];
	XCTAssertTrue(thumbnails.requestedKey);
}

- (void)testThumbnailSortMenuFitsItsLongestLocalizedTitleBesideDescending
{
	ThumbnailController *grid = [(Controller *)NSApp.delegate valueForKey:@"thumController"];
	NSPopUpButton *popup = [grid valueForKey:@"sortPopUpButton"];
	NSButton *descending = [grid valueForKey:@"sortDescendingButton"];
	XCTAssertGreaterThanOrEqual(NSWidth(popup.frame), popup.intrinsicContentSize.width);
	XCTAssertLessThanOrEqual(NSMaxX(popup.frame), NSMinX(descending.frame));
}

- (void)testFullscreenMenuStaysAutomaticAtTheTopEdgeAfterClosingThumbnailsWithT
{
	[self.window setFullScreen:YES];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationDefault);
	self.window.focused = YES;
	[self.window becomeKeyWindow];
	NSApplicationPresentationOptions automatic = NSApplicationPresentationAutoHideMenuBar | NSApplicationPresentationHideDock;
	XCTAssertEqual(NSApp.presentationOptions, automatic);
	[self.panel becomeKeyWindow];
	XCTAssertEqual(NSApp.presentationOptions, automatic);
	[(FocusTestPanel *)self.panel setShowing:YES];
	[self.grid setPageKey:[PreferenceController defaultKeyArray]];
	[self.panel sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
		timestamp:0 windowNumber:self.panel.windowNumber context:nil characters:@"t" charactersIgnoringModifiers:@"t"
		isARepeat:NO keyCode:kVK_ANSI_T]];
	XCTAssertEqual(self.viewer.keyReturns, 1);
	XCTAssertEqual(NSApp.presentationOptions, automatic);
	[self.window becomeKeyWindow];
	XCTAssertEqual(NSApp.presentationOptions, automatic);
	// Reaching the top edge used to replace the application's presentation options.
	NSEvent *edge = [NSEvent enterExitEventWithType:NSEventTypeMouseExited
		location:NSMakePoint(100, NSHeight(self.window.frame) - 1) modifierFlags:0 timestamp:0
		windowNumber:self.window.windowNumber context:nil eventNumber:0 trackingNumber:0 userData:NULL];
	[self.window mouseExited:edge];
	XCTAssertEqual(NSApp.presentationOptions, automatic);
	[self.window setFullScreen:NO];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationDefault);
}

- (void)testPanelsRespectTheViewersAlwaysVisibleMenuBar
{
	self.window.focused = YES;
	[self.window setFullScreen:YES];
	[self.window setHideMenuBar:NO];
	[self.panel becomeKeyWindow];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationDefault);
	FullImagePanel *original = [[FullImagePanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
		styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
	[original setTarget:self.viewer];
	[original becomeKeyWindow];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationDefault);
}

- (void)testFullscreenRestoresPriorPresentationWhenMinimizedOrClosed
{
	NSApplicationPresentationOptions previous = NSApplicationPresentationAutoHideDock;
	NSApp.presentationOptions = previous;
	self.window.focused = YES;
	[self.window setFullScreen:YES];
	[self.window setHideMenuBar:YES];
	XCTAssertTrue(NSApp.presentationOptions & NSApplicationPresentationAutoHideMenuBar);
	[self.window performMiniaturize:nil];
	XCTAssertEqual(NSApp.presentationOptions, previous);
	[self.window becomeKeyWindow];
	XCTAssertTrue(NSApp.presentationOptions & NSApplicationPresentationAutoHideMenuBar);
	[self.window performClose:nil];
	XCTAssertEqual(NSApp.presentationOptions, previous);
}

- (void)testClosingTheGridReturnsKeyToTheViewer
{
	[self.panel performClose:nil];
	XCTAssertEqual(self.viewer.keyReturns, 1);
}

@end
