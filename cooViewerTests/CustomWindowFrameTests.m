#import <XCTest/XCTest.h>
#import "CustomWindow.h"

// Exercise the titleless viewer without changing a user's saved frame or Dock.
@interface WindowCommandTestWindow : CustomWindow
@property BOOL focused;
@property NSUInteger miniaturizations;
@end

@implementation WindowCommandTestWindow
- (BOOL)isVisible { return self.focused; }
- (BOOL)isKeyWindow { return self.focused; }
- (void)saveFrameUsingName:(NSWindowFrameAutosaveName)name {}
- (void)miniaturize:(id)sender { self.miniaturizations++; }
@end

@interface DisplayCoverSpy : NSObject
@property BOOL orderedOut;
@property BOOL closed;
@end

@implementation DisplayCoverSpy
- (void)orderOut:(id)sender { self.orderedOut = YES; }
- (void)close { self.closed = YES; }
@end

@interface CustomWindowFrameTests : XCTestCase
@end

@implementation CustomWindowFrameTests

- (void)testMinimizingRemovesSecondaryDisplayCovers
{
	Controller *viewer = [Controller new];
	DisplayCoverSpy *cover = [DisplayCoverSpy new];
	NSMutableArray *covers = [NSMutableArray arrayWithObject:cover];
	[viewer setValue:covers forKey:@"secondaryDisplayCoverWindows"];
	id<NSWindowDelegate> delegate = (id)viewer;
	[delegate windowDidMiniaturize:[NSNotification notificationWithName:NSWindowDidMiniaturizeNotification object:nil]];
	XCTAssertTrue(cover.orderedOut);
	XCTAssertTrue(cover.closed);
	XCTAssertEqual(covers.count, 0U);
}

- (void)testFullscreenKeepsCloseAndMinimizeAvailableWithoutTitleBarButtons
{
	NSWindowStyleMask commands = NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable;
	NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskResizable | commands;
	WindowCommandTestWindow *window = [[WindowCommandTestWindow alloc] initWithContentRect:NSMakeRect(50, 100, 640, 480)
		styleMask:style backing:NSBackingStoreBuffered defer:YES];
	[window setValue:@(style) forKey:@"windowedStyleMask"];
	[window setFullScreen:YES];
	XCTAssertEqual(window.styleMask & commands, commands);
	XCTAssertEqual(window.styleMask & (NSWindowStyleMaskTitled | NSWindowStyleMaskResizable), 0U);

	NSMenuItem *close = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performClose:) keyEquivalent:@"w"];
	NSMenuItem *minimize = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
	XCTAssertFalse([window validateMenuItem:close]);
	XCTAssertFalse([window validateMenuItem:minimize]);
	window.focused = YES;
	XCTAssertTrue([window validateMenuItem:close]);
	XCTAssertTrue([window validateMenuItem:minimize]);
	[window performMiniaturize:minimize];
	XCTAssertEqual(window.miniaturizations, 1U);

	window.focused = NO;
	[window setFullScreen:NO];
	XCTAssertEqual(window.styleMask, style);
}

- (void)testFrameSmallerThanVisibleFrameIsPreserved
{
	NSRect frame = NSMakeRect(100, 120, 800, 600);
	NSRect visibleFrame = NSMakeRect(0, 25, 1440, 875);

	XCTAssertTrue(NSEqualRects(COFitWindowFrameToVisibleFrame(frame, visibleFrame), frame));
}

- (void)testOversizedFrameIsReducedToVisibleFrame
{
	NSRect frame = NSMakeRect(-100, -100, 2000, 1200);
	NSRect visibleFrame = NSMakeRect(0, 25, 1440, 875);

	NSRect result = COFitWindowFrameToVisibleFrame(frame, visibleFrame);

	XCTAssertTrue(NSEqualRects(result, visibleFrame));
}

- (void)testOnlyOversizedDimensionIsReduced
{
	NSRect frame = NSMakeRect(100, 100, 1800, 600);
	NSRect visibleFrame = NSMakeRect(0, 25, 1440, 875);

	NSRect result = COFitWindowFrameToVisibleFrame(frame, visibleFrame);

	XCTAssertEqual(result.size.width, 1440);
	XCTAssertEqual(result.size.height, 600);
	XCTAssertEqual(result.origin.x, 0);
	XCTAssertEqual(result.origin.y, 100);
}

- (void)testFrameIsMovedInsideVisibleFrameAfterSizing
{
	NSRect frame = NSMakeRect(1200, 700, 800, 600);
	NSRect visibleFrame = NSMakeRect(0, 25, 1440, 875);

	NSRect result = COFitWindowFrameToVisibleFrame(frame, visibleFrame);

	XCTAssertEqual(NSMaxX(result), NSMaxX(visibleFrame));
	XCTAssertEqual(NSMaxY(result), NSMaxY(visibleFrame));
}

@end
