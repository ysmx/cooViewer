#import <XCTest/XCTest.h>
#import "ThumbnailPanel.h"
#import "CustomWindow.h"
#import "FullImagePanel.h"
#import "PreferenceController.h"
#import <Carbon/Carbon.h>

@interface Controller (ThumbnailActivationTesting)
- (void)orderViewerWindows;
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
	self.panel = [[ThumbnailPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
		styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
	self.panel.releasedWhenClosed = NO;
	[self.panel setValue:self.window forKey:@"viewerWindow"];
	[self.panel setTarget:self.grid];
	[self.grid setValue:self.panel forKey:@"panel"];
}

- (void)tearDown
{
	[self.panel close];
	self.window.focused = NO;
	[self.window close];
	NSApp.presentationOptions = self.originalOptions;
	[super tearDown];
}

- (void)testGridKeepsTheMenuBarOverAWindowedViewer
{
	self.window.focused = YES;
	[self.panel makeKeyAndOrderFront:nil];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationHideDock);
	[self.panel performClose:nil];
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

- (void)testThumbnailPanelCoversTheWholeTargetScreen
{
	for (NSScreen *screen in NSScreen.screens) {
		NSRect frame = [self.panel constrainFrameRect:self.panel.frame toScreen:screen];
		XCTAssertTrue(NSEqualRects(frame, screen.frame));
		XCTAssertTrue(NSEqualRects([self.panel constrainFrameRect:frame toScreen:screen], frame));
	}
}

- (void)testThumbnailBackdropCoversTheViewerAndItsPageBar
{
	Controller *viewer = (Controller *)NSApp.delegate;
	ThumbnailController *grid = [viewer valueForKey:@"thumController"];
	NSWindow *panel = grid.thumbnailWindow;
	NSWindow *reader = [viewer valueForKey:@"window"];
	XCTAssertEqual([panel valueForKey:@"viewerWindow"], reader);
	XCTAssertTrue(panel.opaque);
	XCTAssertEqual(panel.backgroundColor.alphaComponent, 1);
	XCTAssertGreaterThan(panel.level, reader.level);
	for (NSWindow *child in reader.childWindows) XCTAssertGreaterThan(panel.level, child.level);
}

- (void)testReopeningThumbnailsRestoresTheOriginalDockOptions
{
	self.window.focused = YES;
	NSApplicationPresentationOptions prior = NSApplicationPresentationAutoHideDock |
		NSApplicationPresentationDisableCursorLocationAssistance;
	NSApp.presentationOptions = prior;
	for (int pass = 0; pass < 2; pass++) {
		[self.panel makeKeyAndOrderFront:nil];
		XCTAssertTrue(NSEqualRects(self.panel.frame, self.viewer.viewerScreen.frame));
		XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationHideDock |
			NSApplicationPresentationDisableCursorLocationAssistance);
		[self.panel close];
		XCTAssertEqual(NSApp.presentationOptions, prior);
	}
}

- (void)testChangingTheFullscreenMenuPreferenceKeepsTheDockHiddenUntilTheGridCloses
{
	self.window.focused = YES;
	[self.window setFullScreen:YES];
	[self.panel makeKeyAndOrderFront:nil];
	[self.window setHideMenuBar:NO];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationHideDock);
	[self.window setHideMenuBar:YES];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationAutoHideMenuBar | NSApplicationPresentationHideDock);
	[self.window setHideMenuBar:NO];
	[self.panel performClose:nil];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationDefault);
}

- (void)testThumbnailToolbarClearsTheMenuBarWhenTheGridIsRebuilt
{
	Controller *viewer = (Controller *)NSApp.delegate;
	ThumbnailController *grid = [viewer valueForKey:@"thumController"];
	NSWindow *panel = grid.thumbnailWindow;
	NSMatrix *matrix = [grid valueForKey:@"matrix"];
	int rows = (int)matrix.numberOfRows, columns = (int)matrix.numberOfColumns;
	@try {
		for (NSNumber *options in @[@(NSApplicationPresentationDefault),
				@(NSApplicationPresentationAutoHideMenuBar | NSApplicationPresentationHideDock)]) {
			NSApp.presentationOptions = options.unsignedIntegerValue;
			[grid applyRows:3 columns:5];
			NSScreen *screen = viewer.viewerScreen;
			CGFloat top = MIN(NSMaxY(screen.visibleFrame), NSMaxY(screen.frame) - NSApp.mainMenu.menuBarHeight);
			top = MIN(top, NSMaxY(screen.frame) - screen.safeAreaInsets.top);
			XCTAssertTrue(NSEqualRects(panel.frame, screen.frame));
			NSRect gridFrame = [panel convertRectToScreen:[matrix convertRect:matrix.bounds toView:nil]];
			XCTAssertEqual(NSMinY(gridFrame), NSMinY(screen.frame));
			XCTAssertEqual(NSWidth(gridFrame), NSWidth(screen.frame));
			NSArray<NSView *> *controls = matrix.superview.subviews;
			XCTAssertTrue([controls containsObject:[grid valueForKey:@"sortPopUpButton"]]);
			for (NSView *control in controls) {
				if (control == matrix) continue;
				NSRect rect = [panel convertRectToScreen:[control convertRect:control.bounds toView:nil]];
				XCTAssertLessThanOrEqual(NSMaxY(rect), top, @"%@ with options %@", control, options);
				XCTAssertGreaterThanOrEqual(NSMinY(rect), NSMaxY(gridFrame), @"%@", control);
			}
			NSRect constrained = [panel constrainFrameRect:panel.frame toScreen:screen];
			XCTAssertTrue(NSEqualRects(panel.frame, constrained));
		}
	} @finally {
		NSApp.presentationOptions = self.originalOptions;
		[grid applyRows:rows columns:columns];
	}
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
	[self.panel makeKeyAndOrderFront:nil];
	XCTAssertEqual(NSApp.presentationOptions, automatic);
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
	[self.panel makeKeyAndOrderFront:nil];
	XCTAssertEqual(NSApp.presentationOptions, NSApplicationPresentationHideDock);
	[self.panel performClose:nil];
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
