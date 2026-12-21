#import <XCTest/XCTest.h>
#import "ThumbnailPanel.h"

@interface FocusRecordingViewer : Controller
@property BOOL fullScreen;
@property int keyReturns;
@end

@implementation FocusRecordingViewer
- (BOOL)isFullScreen { return self.fullScreen; }
- (void)returnKeyToViewer { self.keyReturns++; }
@end

@interface ThumbnailPanelFocusTests : XCTestCase
@property (nonatomic, strong) FocusRecordingViewer *viewer;
@property (nonatomic, strong) ThumbnailController *grid;
@property (nonatomic, strong) ThumbnailPanel *panel;
@property BOOL menuBarWasVisible;
@end

@implementation ThumbnailPanelFocusTests

- (void)setUp
{
	[super setUp];
	self.menuBarWasVisible = [NSMenu menuBarVisible];
	[NSUserDefaults.standardUserDefaults removeObjectForKey:@"DontHideMenuBar"];
	self.viewer = [FocusRecordingViewer new];
	self.grid = [ThumbnailController new];
	[self.grid setValue:self.viewer forKey:@"controller"];
	self.panel = [[ThumbnailPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
		styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
	[self.panel setValue:self.grid forKey:@"target"];
}

- (void)tearDown
{
	[NSMenu setMenuBarVisible:self.menuBarWasVisible];
	[super tearDown];
}

// Over a window, hiding the menu bar and showing it again on close lets macOS hand
// the menu bar, and with it the front, to another app.
- (void)testGridKeepsTheMenuBarOverAWindowedViewer
{
	[NSMenu setMenuBarVisible:YES];
	self.viewer.fullScreen = NO;
	[self.panel becomeKeyWindow];
	XCTAssertTrue([NSMenu menuBarVisible]);
}

- (void)testGridHidesTheMenuBarOverAFullScreenViewer
{
	[NSMenu setMenuBarVisible:YES];
	self.viewer.fullScreen = YES;
	[self.panel becomeKeyWindow];
	XCTAssertFalse([NSMenu menuBarVisible]);
}

- (void)testClosingTheGridReturnsKeyToTheViewer
{
	[self.panel performClose:nil];
	XCTAssertEqual(self.viewer.keyReturns, 1);
}

@end
