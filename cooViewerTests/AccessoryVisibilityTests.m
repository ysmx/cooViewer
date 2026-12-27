#import <XCTest/XCTest.h>
#import "COReaderInternal.h"
#import "AccessoryView.h"
#import "PreferenceController.h"

@interface PageOverlayTestController : Controller
@end

@implementation PageOverlayTestController
- (NSImage *)loadThumbnailImage:(int)index
{
	return [[NSImage alloc] initWithSize:NSMakeSize(200, 80)];
}
@end

@interface PageOverlayTestWindow : NSWindow
@property NSPoint pointer;
@end

@implementation PageOverlayTestWindow
- (NSPoint)mouseLocationOutsideOfEventStream { return self.pointer; }
@end

// Keep the previous pixels outside AppKit's dirty rect. A fresh snapshot of the
// entire view would erase precisely the stale pixels we want to detect.
@interface PageOverlayTestView : AccessoryView
@property NSRect dirty;
@property (readonly) NSRect previewRect;
- (void)configureWithController:(Controller *)viewer image:(CustomImageView *)view;
@end

@implementation PageOverlayTestView
- (void)configureWithController:(Controller *)viewer image:(CustomImageView *)view
{
	controller = viewer;
	imageView = view;
	pageBarWidth = 200;
	pageBarHeight = 15;
	pageBarShowThumbnail = YES;
	pageBarBGColor = NSColor.blackColor;
	pageBarBorderColor = NSColor.whiteColor;
	pageBarReadedColor = NSColor.grayColor;
	pageBarFont = [NSFont systemFontOfSize:11];
	pageBarFontColor = NSColor.whiteColor;
	textBGColor = NSColor.blackColor;
	textBorderColor = NSColor.whiteColor;
	pageStringAttr = @{NSFontAttributeName:[NSFont systemFontOfSize:11]};
	autoHidePageString = autoHidePageBar = YES;
}
- (NSRect)previewRect { return pageBarStringRect; }
- (void)resetCursorRects {}
- (void)setNeedsDisplay:(BOOL)flag
{
	if (flag) [self setNeedsDisplayInRect:self.bounds];
}
- (void)setNeedsDisplayInRect:(NSRect)rect
{
	self.dirty = NSUnionRect(self.dirty, rect);
}
- (void)displayRect:(NSRect)rect
{
	[self setNeedsDisplayInRect:rect];
}
@end

@interface AccessoryVisibilityTests : XCTestCase
@property (nonatomic, strong) Controller *viewer;
@property (nonatomic, strong) PageOverlayTestView *overlay;
@property (nonatomic, strong) NSBitmapImageRep *bitmap;
@end

@implementation AccessoryVisibilityTests
- (void)setUp
{
	[super setUp];
	self.viewer = [PageOverlayTestController new];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	[self.viewer setValue:@[@"1.png", @"2.png"] forKey:@"completeMutableArray"];
	[self.viewer setNextPageIndex:1];
	NSRect frame = NSMakeRect(0, 0, 480, 160);
	CustomImageView *image = [[CustomImageView alloc] initWithFrame:frame];
	image.image = [[NSImage alloc] initWithSize:frame.size];
	self.overlay = [[PageOverlayTestView alloc] initWithFrame:frame];
	[self.overlay configureWithController:self.viewer image:image];
	[image setValue:self.overlay forKey:@"accessoryView"];
	[self.viewer setValue:image forKey:@"imageView"];
	self.bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
		pixelsWide:frame.size.width pixelsHigh:frame.size.height bitsPerSample:8 samplesPerPixel:4
		hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
}

- (void)tearDown
{
	[self.overlay resetTransientAccessories];
	[super tearDown];
}

- (void)press:(unichar)key
{
	XCTAssertTrue([self.viewer getKeyAction:key mod:0 mode:0 slideshow:NO]);
	[self drawChanges];
}

- (void)drawChanges
{
	NSRect rect = NSIntegralRect(self.overlay.dirty);
	self.overlay.dirty = NSZeroRect;
	if (NSIsEmptyRect(rect)) return;
	[NSGraphicsContext saveGraphicsState];
	NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:self.bitmap];
	NSRectClip(rect);
	NSRectFillUsingOperation(rect, NSCompositingOperationClear);
	[self.overlay drawRect:rect];
	[NSGraphicsContext restoreGraphicsState];
}

- (BOOL)hasInkAtCenter:(NSRect)rect
{
	return [self.bitmap colorAtX:NSMidX(rect) y:self.bitmap.pixelsHigh - 1 - floor(NSMidY(rect))].alphaComponent > 0;
}

- (void)testMovingBarErasesItsPreviousPosition
{
	[self press:'o'];
	NSRect bar = self.overlay.pageBarRect;
	XCTAssertTrue([self hasInkAtCenter:bar]);
	[self press:'p'];
	NSRect shifted = self.overlay.pageBarRect;
	XCTAssertFalse(NSIntersectsRect(shifted, bar));
	XCTAssertFalse([self hasInkAtCenter:bar]);
	XCTAssertTrue([self hasInkAtCenter:shifted]);
	[self press:'p'];
	XCTAssertFalse([self hasInkAtCenter:shifted]);
	XCTAssertTrue([self hasInkAtCenter:bar]);
	[self press:'o'];
	XCTAssertFalse([self hasInkAtCenter:bar]);
}

- (void)testNoticeFollowsManualLayoutChangesButStaysStillDuringAutoHide
{
	[self press:'o'];
	[self.overlay setInfoString:@"stop slideshow"];
	[self press:'p'];
	NSRect notice = self.overlay.infoStringRect;
	XCTAssertFalse(NSIntersectsRect(notice, self.overlay.pageBarRect));
	XCTAssertFalse(NSIntersectsRect(notice, self.overlay.pageStringRect));
	[self.overlay hideAccessory];
	XCTAssertTrue(NSEqualRects(notice, self.overlay.infoStringRect));
}

- (void)testExplicitEnableRevealsOnlyTheRequestedIndicatorAfterAutoHide
{
	[self.overlay hideAccessory];
	[self press:'p'];
	NSRect label = self.overlay.pageStringRect;
	XCTAssertTrue([self hasInkAtCenter:label]);
	[self.overlay hideAccessory];
	[self press:'o'];
	XCTAssertFalse([self hasInkAtCenter:label]);
	XCTAssertTrue([self hasInkAtCenter:self.overlay.pageBarRect]);
}

- (void)testHierarchyYieldsToPreviewEntryAndOtherNotices
{
	PageOverlayTestWindow *window = [[PageOverlayTestWindow alloc] initWithContentRect:self.overlay.frame
		styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
	window.contentView = self.overlay;
	NSArray *names = @[@"作品集", @"海辺の旅"];
	[self press:'o'];
	[self.overlay showHierarchy:names];
	XCTAssertFalse(NSIsEmptyRect(self.overlay.infoStringRect));
	window.pointer = NSMakePoint(NSMidX(self.overlay.pageBarRect), NSMidY(self.overlay.pageBarRect));
	XCTAssertTrue(NSIsEmptyRect(self.overlay.infoStringRect));
	window.pointer = NSZeroPoint;
	[self.overlay setInfoString:@"sort:name"];
	[self.overlay showHierarchy:names];
	XCTAssertEqualObjects([[self.overlay valueForKey:@"infoString"] string], @"sort:name");
	[self.overlay setInfoString:@""];
	[self.overlay showHierarchy:names];
	[self.overlay beginPageEntry];
	[self.overlay showHierarchy:names];
	XCTAssertNil([self.overlay valueForKey:@"infoString"]);
	[self.overlay cancelPageEntry];
	window.contentView = nil;
}

- (void)testHierarchyAvoidsAllBarAndNumberPlacements
{
	for (int bar = 0; bar < 6; bar++) {
		[self.overlay setValue:@(bar) forKey:@"pageBarPosition"];
		for (int number = 0; number < 6; number++) {
			[self.overlay setValue:@(number) forKey:@"pageStringPosition"];
			for (int flags = 0; flags < 4; flags++) {
				[self.viewer setValue:@((flags & 1) != 0) forKey:@"pageBar"];
				[self.overlay setPageString:(flags & 2) ? @"#3/42 (03.png)" : nil];
				[self.overlay showHierarchy:@[@"作品集", @"海辺の旅", @"取材写真"]];
				NSRect info = self.overlay.infoStringRect;
				XCTAssertFalse(NSIsEmptyRect(info), @"bar=%d number=%d flags=%d", bar, number, flags);
				XCTAssertFalse(NSIntersectsRect(info, self.overlay.pageBarRect));
				XCTAssertFalse(NSIntersectsRect(info, self.overlay.pageStringRect));
			}
		}
	}
}

- (void)testStationaryPointerPreviewDisappearsWithBar
{
	PageOverlayTestWindow *window = [[PageOverlayTestWindow alloc] initWithContentRect:self.overlay.frame
		styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
	window.contentView = self.overlay;
	NSRect bar = [self.overlay pageBarLayoutRectForContentFrame:self.overlay.frame avoidPageString:YES];
	window.pointer = NSMakePoint(NSMidX(bar), NSMidY(bar));
	self.overlay.dirty = NSZeroRect;
	[self press:'o'];
	NSRect preview = self.overlay.previewRect;
	XCTAssertFalse(NSIsEmptyRect(preview));
	XCTAssertTrue([self hasInkAtCenter:preview]);

	[self.overlay hideAccessory];
	[self drawChanges];
	XCTAssertFalse([self hasInkAtCenter:preview]);
	[self press:'o'];
	[self press:'o'];
	XCTAssertTrue([self hasInkAtCenter:preview]);
	[self press:'p'];
	XCTAssertTrue([self hasInkAtCenter:self.overlay.pageBarRect]);
	XCTAssertFalse([self hasInkAtCenter:preview]);
	[self press:'p'];
	XCTAssertTrue([self hasInkAtCenter:preview]);
	[self press:'o'];
	XCTAssertFalse([self hasInkAtCenter:preview]);
	window.contentView = nil;
}
@end
