#import <XCTest/XCTest.h>
#import "BookmarkController.h"
#import "CustomImageView.h"
#import "AccessoryView.h"
#import "PreferenceController.h"
#import "ThumbnailController.h"

@interface Controller (ReadingPositionTesting)
- (NSNumber *)savedPageForCurrentBook;
- (BOOL)confirmResumeAtPage:(int)page;
- (void)openPageLoadDidFinish:(NSDictionary *)info;
@end

@interface CoverCanvas : CustomImageView
@property int hover;
@end

@implementation CoverCanvas
- (int)displayedImageIndexAtCurrentMouseLocation { return self.hover; }
@end

@interface ReadingPositionViewer : Controller
@property (nonatomic, strong) XCTestExpectation *opened;
@property (nonatomic) int preparedPageCount;
@property (nonatomic) int resumePrompts;
@property (nonatomic) NSUInteger finishedLoads;
@end

@implementation ReadingPositionViewer
- (BOOL)confirmResumeAtPage:(int)page
{
	self.resumePrompts++;
	return YES;
}

- (void)setOpenRecentMenu {}
- (void)lookahead
{
	[super lookahead];
	self.preparedPageCount = self.bufferedImageCount;
}
- (void)openPageLoadDidFinish:(NSDictionary *)info
{
	[super openPageLoadDidFinish:info];
	self.finishedLoads++;
	[self.opened fulfill];
}
@end

@interface VisibleReadingWindow : NSObject
@property BOOL inBackground;
@property (nonatomic, strong) NSResponder *firstResponder;
@end

@implementation VisibleReadingWindow
- (BOOL)isVisible { return YES; }
- (BOOL)isKeyWindow { return !self.inBackground; }
- (void)performClose:(id)sender {}
- (void)wheelSetting:(float)value {}
@end

@interface KeyReadingWindow : NSWindow
@end

@implementation KeyReadingWindow
- (BOOL)isKeyWindow { return YES; }
@end

// Route a context-menu action to the sole cell without generating a mouse event.
@interface ReadingThumbnailMatrix : ThumbnailMatrix
@end

@implementation ReadingThumbnailMatrix
- (NSPoint)convertPoint:(NSPoint)point fromView:(NSView *)view { return NSMakePoint(60, 60); }
@end

@interface ThumbnailController (ReadingPositionTesting)
- (void)finishGridFill;
@end

@interface ReadingThumbnails : ThumbnailController
@property (nonatomic, strong) ReadingThumbnailMatrix *grid;
@property (nonatomic, strong) VisibleReadingWindow *visibleWindow;
@property (nonatomic, strong) NSTextField *status;
@property (nonatomic, strong) XCTestExpectation *filled;
@end

@implementation ReadingThumbnails
- (instancetype)initWithViewer:(Controller *)viewer
{
	if ((self = [super init])) {
		self.grid = [[ReadingThumbnailMatrix alloc] initWithFrame:NSMakeRect(0, 0, 210, 160)
			mode:NSRadioModeMatrix prototype:[NSButtonCell new] numberOfRows:1 numberOfColumns:1];
		self.grid.cellSize = NSMakeSize(210, 160);
		self.visibleWindow = [VisibleReadingWindow new];
		self.status = [NSTextField new];
		controller = viewer;
		matrix = self.grid;
		panel = (ThumbnailPanel *)self.visibleWindow;
		stateTextField = self.status;
		thumImageArray = [NSMutableArray array];
		[self setImageLoader:[viewer valueForKey:@"imageLoader"]];
		[self setmaxCacheCount:6];
		mangaMode = YES;
	}
	return self;
}

- (NSButtonCell *)cell { return [matrix cellAtRow:0 column:0]; }

- (void)showThumbnail:(int)page
{
	now = page - 1;
	[self setImageToCellAtRow:0 column:0 back:NO];
}

- (void)showThumbnailEndingAt:(int)page
{
	now = page - 1;
	[self setImageToCellAtRow:0 column:0 back:YES];
}

- (void)showBookmarkThumbnail
{
	bookmarkMode = YES;
	nowBookmarkPage = 1;
	[self setBookmarkImageCells:NO];
}

- (void)finishGridFill
{
	[super finishGridFill];
	[self.filled fulfill];
}
@end

// Keep the real tables, selection callbacks and edits, without running a modal event loop.
@interface ReadingPositionEditor : BookmarkController
@property (nonatomic, copy) BOOL (^interaction)(BookmarkController *editor, NSTableView *books, NSTableView *marks);
@end

@implementation ReadingPositionEditor
- (BOOL)runBookmarkPanel
{
	return self.interaction(self, allBookNameTableView, allBookmarkTableView);
}
@end

@interface ReadingPositionTests : XCTestCase
@property (nonatomic, strong) ReadingPositionViewer *viewer;
@property (nonatomic, strong) CustomImageView *canvas;
@property (nonatomic, strong) ReadingPositionEditor *editor;
@property (nonatomic, strong) NSTableView *books;
@property (nonatomic, strong) NSTableView *marks;
@property (nonatomic, strong) NSUserDefaults *preferences;
@property (nonatomic, copy) NSString *suite;
@property (nonatomic, copy) NSString *directory;
@property (nonatomic, copy) NSString *book;
@property (nonatomic, copy) NSString *other;
@property (nonatomic, strong) NSMenuItem *siblings;
@end

@implementation ReadingPositionTests

- (void)setUp
{
	[super setUp];
	self.suite = NSUUID.UUID.UUIDString;
	self.preferences = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
	self.viewer = [ReadingPositionViewer new];
	self.canvas = [[CustomImageView alloc] initWithFrame:NSMakeRect(0, 0, 800, 600)];
	[self.canvas setTarget:self.viewer];
	[self.viewer setValue:self.canvas forKey:@"imageView"];
	[self.viewer setValue:self.preferences forKey:@"defaults"];
	[self.viewer setValue:@1 forKey:@"goToLastPageMode"];
	[self.viewer setValue:@10 forKey:@"openRecentLimit"];
	[self.viewer setValue:@YES forKey:@"rememberBookSettings"];
	[self.viewer setValue:@1000 forKey:@"singleSetting"]; // Pair the square pages in sample.zip.
	[self.viewer setValue:@1 forKey:@"bufferingMode"];
	[self.viewer setValue:[NSMutableDictionary dictionary] forKey:@"currentBookSetting"];
	for (NSString *key in @[@"bookmarkArray", @"imageMutableArray", @"marksArray", @"archiveNavigationStack"]) {
		[self.viewer setValue:[NSMutableArray array] forKey:key];
	}
	NSOperationQueue *queue = [NSOperationQueue new];
	queue.maxConcurrentOperationCount = 1;
	[self.viewer setValue:queue forKey:@"lookaheadQueue"];

	self.editor = [ReadingPositionEditor new];
	self.books = [NSTableView new];
	self.marks = [NSTableView new];
	[self.books addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"folder"]];
	[self.marks addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"name"]];
	[self.editor setValue:self.books forKey:@"allBookNameTableView"];
	[self.editor setValue:self.marks forKey:@"allBookmarkTableView"];
	[self.editor setValue:self.viewer forKey:@"controller"];
	[self.editor setValue:self.preferences forKey:@"defaults"];
	[self.viewer setValue:self.editor forKey:@"bookmarkController"];

	self.directory = [NSTemporaryDirectory() stringByAppendingPathComponent:self.suite];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:self.directory withIntermediateDirectories:NO attributes:nil error:nil]);
	self.directory = [self.viewer pathFromAliasData:[self.viewer aliasDataFromPath:self.directory]];
	self.book = [self copyBook:@"A.zip"];
	self.other = [self copyBook:@"B.zip"];
}

- (NSString *)copyBook:(NSString *)name
{
	NSString *sample = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"zip"];
	NSString *path = [self.directory stringByAppendingPathComponent:name];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:sample toPath:path error:nil]);
	return path;
}

- (void)tearDown
{
	self.editor.interaction = nil;
	[self.viewer waitForInFlightLoad];
	[self.preferences removePersistentDomainForName:self.suite];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.directory error:nil]);
	[super tearDown];
}

- (void)loadBook:(void (^)(void))action
{
	[self loadBook:action expectedPages:3];
}

- (void)loadBook:(void (^)(void))action expectedPages:(int)count
{
	self.viewer.opened = [self expectationWithDescription:@"book opened"];
	action();
	[self waitForExpectationsWithTimeout:10 handler:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.pageCount, count);
	XCTAssertNotNil(self.canvas.image);
}

- (void)open:(NSString *)path
{
	[self open:path expectedPages:3];
}

- (void)open:(NSString *)path expectedPages:(int)count
{
	[self loadBook:^{ [self.viewer openBookAtPath:path page:nil last:NO]; } expectedPages:count];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], path);
}

- (NSEvent *)navigationKey:(unichar)key flags:(NSEventModifierFlags)flags
{
	NSString *string = [NSString stringWithFormat:@"%C", key];
	return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
		timestamp:0 windowNumber:0 context:nil characters:string charactersIgnoringModifiers:string isARepeat:NO keyCode:0];
}

- (void)navigate:(unichar)key flags:(NSEventModifierFlags)flags path:(NSString *)expected count:(int)count
{
	[self loadBook:^{ [self.viewer keyAction:[self navigationKey:key flags:flags]]; } expectedPages:count];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], expected);
}

- (void)testHierarchySiblingEndpointsAndDirectParentReturn
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	NSMenuItem *siblings = [NSMenuItem new];
	[self.viewer setValue:siblings forKey:@"openSameFolderMenuItem"];
	NSString *upper = [self.directory stringByAppendingPathComponent:@"Manga"];
	for (NSString *series in @[@"A", @"B", @"C", @"Empty", @".hidden"]) {
		NSString *folder = [upper stringByAppendingPathComponent:series];
		XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil]);
		if ([series isEqual:@"Empty"]) continue;
		[self copyBook:[NSString stringWithFormat:@"Manga/%@/1.cbz", series]];
	}
	NSString *second = [self copyBook:@"Manga/A/2.cbz"];
	NSString *a = [upper stringByAppendingPathComponent:@"A"];
	NSString *b = [upper stringByAppendingPathComponent:@"B"];
	NSString *c = [upper stringByAppendingPathComponent:@"C"];
	[self open:upper expectedPages:3];
	[self navigate:NSCarriageReturnCharacter flags:0 path:a count:2];
	[self navigate:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand path:[a stringByAppendingPathComponent:@"1.cbz"] count:3];
	[self navigate:NSDownArrowFunctionKey flags:0 path:second count:3];
	[self navigate:NSDeleteCharacter flags:0 path:a count:2];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self navigate:NSDownArrowFunctionKey flags:0 path:b count:1];
	[self navigate:NSDownArrowFunctionKey flags:NSEventModifierFlagOption path:c count:1];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagOption path:a count:2];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:upper count:3];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self open:second];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:a count:2];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self navigate:NSUpArrowFunctionKey flags:0 path:c count:1];
	[self navigate:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand path:[c stringByAppendingPathComponent:@"1.cbz"] count:3];
	[self.viewer goTo:2 array:nil];
	NSNumber *sequence = [self.viewer valueForKey:@"openPageLoadSequence"];
	for (NSNumber *flags in @[@0, @(NSEventModifierFlagOption), @(NSEventModifierFlagShift), @(NSEventModifierFlagCommand)]) {
		[self.viewer keyAction:[self navigationKey:NSDownArrowFunctionKey flags:flags.unsignedIntegerValue]];
		if (flags.unsignedIntegerValue != NSEventModifierFlagCommand)
			[self.viewer keyAction:[self navigationKey:NSUpArrowFunctionKey flags:flags.unsignedIntegerValue]];
	}
	XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], sequence);
	XCTAssertEqual(self.viewer.nowPage, 3);
	AccessoryView *overlay = [[AccessoryView alloc] initWithFrame:self.canvas.frame];
	[self.canvas setValue:overlay forKey:@"accessoryView"];
	[self.viewer keyAction:[self navigationKey:NSCarriageReturnCharacter flags:0]];
	XCTAssertTrue(self.canvas.pageMover);
	[self.canvas appendPageDigit:2];
	[self.viewer keyAction:[self navigationKey:NSDeleteCharacter flags:0]];
	XCTAssertEqual(self.canvas.tempPageNum, 0);
	XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], sequence);
}

- (NSString *)archiveWithoutImages:(NSString *)name
{
	NSString *text = [self.directory stringByAppendingPathComponent:@"readme"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:text withIntermediateDirectories:YES attributes:nil error:nil]);
	XCTAssertTrue([@"text" writeToFile:[text stringByAppendingPathComponent:@"readme.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	NSString *path = [self.directory stringByAppendingPathComponent:name];
	NSTask *task = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/ditto"]
		arguments:@[@"-c", @"-k", text, path] error:nil terminationHandler:nil];
	[task waitUntilExit];
	XCTAssertEqual(task.terminationStatus, 0);
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:text error:nil]);
	return path;
}

// Each rejected sibling finishes a load of its own before the move passes on.
- (void)navigate:(unichar)key flags:(NSEventModifierFlags)flags path:(NSString *)expected loads:(NSUInteger)loads
{
	self.viewer.opened = nil;
	self.viewer.finishedLoads = 0;
	[self.viewer keyAction:[self navigationKey:key flags:flags]];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
	while (self.viewer.finishedLoads < loads && deadline.timeIntervalSinceNow > 0)
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.finishedLoads, loads);
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], expected);
}

- (void)testSiblingKeysPassOverArchivesWithoutImages
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	[self.viewer setValue:[NSMenuItem new] forKey:@"openSameFolderMenuItem"];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.other error:nil]);
	[self archiveWithoutImages:@"B.zip"];
	XCTAssertTrue([[NSData dataWithBytes:"broken" length:6] writeToFile:[self.directory stringByAppendingPathComponent:@"BB.zip"] atomically:YES]);
	NSString *c = [self copyBook:@"C.zip"];
	[self archiveWithoutImages:@"Z.zip"];
	[self open:self.book];
	[self navigate:NSDownArrowFunctionKey flags:0 path:c loads:3];
	[self navigate:NSUpArrowFunctionKey flags:0 path:self.book loads:3];
	[self navigate:NSDownArrowFunctionKey flags:NSEventModifierFlagOption path:c loads:2];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagOption path:self.book loads:1];
	XCTAssertEqual(self.viewer.pageCount, 3);

	// A removed sibling is passed over too, and the move stops on coming back around.
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:c error:nil]);
	[self open:self.book];
	[self navigate:NSDownArrowFunctionKey flags:0 path:self.book loads:4];
	XCTAssertEqual(self.viewer.pageCount, 3);
}

- (void)testCoverSpreadSelectionAndHoverInBothDirections
{
	CoverCanvas *view = [[CoverCanvas alloc] initWithFrame:self.canvas.frame];
	self.canvas = view;
	[view setTarget:self.viewer];
	[self.viewer setValue:view forKey:@"imageView"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	for (int direction = 0; direction < 2; ++direction) {
		for (int hover = -1; hover <= 1; ++hover) {
			[self loadBook:^{ [self.viewer openBookAtPath:self.directory page:@0 last:NO]; } expectedPages:2];
			[self.viewer changeReadMode:direction];
			if (!self.viewer.hasSecondImage) [self.viewer switchSingle:nil];
			XCTAssertTrue(self.viewer.hasSecondImage);
			view.hover = hover;
			[self navigate:hover == 0 ? NSEnterCharacter : (hover == 1 ? NSCarriageReturnCharacter : NSDownArrowFunctionKey)
				flags:hover == 0 ? NSEventModifierFlagNumericPad : (hover == 1 ? 0 : NSEventModifierFlagCommand)
				path:hover == 1 ? self.other : self.book count:3];
		}
	}
}

- (void)testMixedSpreadFallsBackToTheOpenableHalfAndMouseReturnsToIt
{
	NSString *png = [[NSBundle bundleForClass:self.class] pathForResource:@"01" ofType:@"png"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:png toPath:[self.directory stringByAppendingPathComponent:@"0.png"] error:nil]);
	CoverCanvas *view = [[CoverCanvas alloc] initWithFrame:self.canvas.frame];
	view.hover = 0;
	self.canvas = view;
	[view setTarget:self.viewer];
	[self.viewer setValue:view forKey:@"imageView"];
	[self.viewer setValue:@[@{@"action":@69, @"button":@3, @"modifier":@0},
		@{@"action":@70, @"button":@4, @"modifier":@0}] forKey:@"mouseArray"];
	[self open:self.directory];
	if (!self.viewer.hasSecondImage) [self.viewer switchSingle:nil];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self loadBook:^{ XCTAssertTrue([self.viewer getMouseAction:3 mod:0 mode:0 left:YES]); }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	[self loadBook:^{ XCTAssertTrue([self.viewer getMouseAction:4 mod:0 mode:0 left:NO]); }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.directory);
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testEmptyParentCannotReplaceCurrentBook
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self open:self.book];
	[self.viewer goTo:2 array:nil];
	COImageLoader *loader = [self.viewer valueForKey:@"imageLoader"];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.book error:nil]);
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.other error:nil]);
	[self.viewer setValue:nil forKey:@"currentBookReference"];
	[self loadBook:^{ XCTAssertTrue([self.viewer openParentFolder]); }];
	XCTAssertEqual([self.viewer valueForKey:@"imageLoader"], loader);
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testNestedArchiveRestoresOuterPageWithBothParentKeys
{
	NSString *outer = [self.directory stringByAppendingPathComponent:@"outer.zip"];
	NSTask *zip = [NSTask new];
	zip.launchPath = @"/usr/bin/zip";
	zip.arguments = @[@"-qj", outer, self.book];
	[zip launch];
	[zip waitUntilExit];
	XCTAssertEqual(zip.terminationStatus, 0);
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	[self open:outer];
	for (NSNumber *key in @[@(NSDeleteCharacter), @(NSUpArrowFunctionKey)]) {
		[self.viewer goTo:1 array:nil];
		[self loadBook:^{ [self.viewer keyAction:[self navigationKey:NSCarriageReturnCharacter flags:0]]; }];
		NSString *inner = [self.viewer valueForKey:@"currentBookPath"];
		XCTAssertEqualObjects(inner.lastPathComponent, @"A.zip");
		XCTAssertTrue([NSFileManager.defaultManager fileExistsAtPath:inner]);
		[self navigate:key.intValue flags:key.intValue == NSDeleteCharacter ? 0 : NSEventModifierFlagCommand path:outer count:3];
		XCTAssertEqual(self.viewer.nowPage, 2);
	}
}

- (void)testPDFPageUsesPageEntryAndCommandDownDoesNothing
{
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	AccessoryView *overlay = [[AccessoryView alloc] initWithFrame:self.canvas.frame];
	[self.canvas setValue:overlay forKey:@"accessoryView"];
	[self open:[[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"]];
	NSNumber *sequence = [self.viewer valueForKey:@"openPageLoadSequence"];
	[self.viewer keyAction:[self navigationKey:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand]];
	[self.viewer keyAction:[self navigationKey:NSEnterCharacter flags:NSEventModifierFlagNumericPad]];
	XCTAssertTrue(self.canvas.pageMover);
	XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], sequence);
}

- (void)testThumbnailPanelClimbsAndSwitchesBooks
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSMenuItem *siblings = [NSMenuItem new];
	[self.viewer setValue:siblings forKey:@"openSameFolderMenuItem"];
	[self open:self.book];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self.viewer setValue:thumb forKey:@"thumController"];
	for (NSNumber *flags in @[@0, @(NSEventModifierFlagOption)]) {
		[self loadBook:^{ [thumb action:[self navigationKey:NSDownArrowFunctionKey flags:flags.unsignedIntegerValue]]; }];
		XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
		[self loadBook:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:flags.unsignedIntegerValue]]; }];
		XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	}
	[self.viewer setValue:nil forKey:@"openSameFolderMenuItem"];
	[self loadBook:^{ [thumb action:[self navigationKey:NSDeleteCharacter flags:0]]; } expectedPages:2];
	XCTAssertTrue(thumb.isVisible);
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.directory);
	[self loadBook:^{ [thumb action:[self navigationKey:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand]]; }];
	[self loadBook:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand]]; } expectedPages:2];
	XCTAssertTrue(thumb.isVisible);
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.directory);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (NSString *)imageFolderWithWidths:(NSArray<NSNumber *> *)widths
{
	NSString *folder = [self.directory stringByAppendingPathComponent:@"A"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	int page = 0;
	for (NSNumber *width in widths) {
		NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
			pixelsWide:width.integerValue pixelsHigh:1000 bitsPerSample:8 samplesPerPixel:1 hasAlpha:NO
			isPlanar:NO colorSpaceName:NSCalibratedWhiteColorSpace bytesPerRow:0 bitsPerPixel:0];
		memset(image.bitmapData, ++page * 30, image.bytesPerPlane);
		NSString *file = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.png", page]];
		XCTAssertTrue([[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES]);
	}
	return folder;
}

- (void)closeBook
{
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	[self.viewer windowWillClose:nil];
	[self.viewer setValue:nil forKey:@"window"];
	XCTAssertNil(self.viewer.image1);
}

- (void)enableSiblingKeys
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	self.siblings = [NSMenuItem new];
	[self.viewer setValue:self.siblings forKey:@"openSameFolderMenuItem"];
}

- (NSDictionary *)historyFor:(NSString *)path page:(int)page
{
	return @{@"temppath": path, @"alias": [self.viewer aliasDataFromPath:path], @"page": @(page)};
}

- (void)testSiblingKeysBypassResumeInEveryModeButDirectSelectionStillAsks
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer goTo:1 array:nil];
	[self.preferences setObject:@[[self historyFor:self.other page:2]] forKey:@"RecentItems"];
	for (NSNumber *mode in @[@0, @1, @2]) {
		[self.viewer setValue:mode forKey:@"goToLastPageMode"];
		for (NSNumber *flags in @[@0, @(NSEventModifierFlagOption)]) {
			[self navigate:NSDownArrowFunctionKey flags:flags.unsignedIntegerValue path:self.other count:3];
			XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 0);
			XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @2);
			[self navigate:NSUpArrowFunctionKey flags:flags.unsignedIntegerValue path:self.book count:3];
			XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 0);
			XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @1);
		}
	}
	XCTAssertEqual(self.viewer.resumePrompts, 0);
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	[self loadBook:^{ [self.viewer openFromSameDir:self.siblings.submenu.itemArray.lastObject]; }];
	XCTAssertEqual(self.viewer.resumePrompts, 1);
	XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 2);
}

- (NSString *)visitSavedCoverRemembering:(BOOL)remember
{
	[self enableSiblingKeys];
	NSString *middle = [self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600, @600]];
	NSString *first = [self copyBook:@"1.zip"];
	[self.viewer setValue:@(remember) forKey:@"alwaysRememberLastPage"];
	[self open:first];
	NSArray *history = @[[self historyFor:middle page:4]];
	[self.preferences setObject:history forKey:@"LastPages"];
	if (!remember) [self.preferences setObject:history forKey:@"RecentItems"];
	[self navigate:NSDownArrowFunctionKey flags:0 path:middle count:7];
	XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 0);
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @4);
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @4);
	return middle;
}

- (void)checkPassingThroughRemembering:(BOOL)remember
{
	NSString *middle = [self visitSavedCoverRemembering:remember];
	[self navigate:NSDownArrowFunctionKey flags:0 path:self.book count:3];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @4);
	XCTAssertEqualObjects([self.viewer searchFromLastPages:middle index:NULL][@"page"], @4);
	[self navigate:NSUpArrowFunctionKey flags:0 path:middle count:7];
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @4);
	XCTAssertEqualObjects([self.viewer searchFromLastPages:middle index:NULL][@"page"], @4);
}

- (void)testPassingThroughWithLastPages { [self checkPassingThroughRemembering:YES]; }
- (void)testPassingThroughWithRecents { [self checkPassingThroughRemembering:NO]; }

- (void)testBookmarkAndRedisplayAtCoverPreservePosition
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	[self.viewer addBookmark];
	[self.viewer goToFirst];
	[self closeBook];
	[self open:middle expectedPages:7];
	XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 4);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testReorderingAtCoverStartsNewReadingPosition
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	[self.viewer setSortMode:0 descending:YES page:0];
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @0);
}

- (void)testChangingCoverPairingStartsNewReadingPosition
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	[self.viewer switchSingle:nil];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @0);
}

- (void)testSiblingPositionSurvivesEvictionWhileSavingDepartingBook
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer setValue:@1 forKey:@"openRecentLimit"];
	[self.preferences setObject:@[[self historyFor:self.other page:2]] forKey:@"RecentItems"];
	[self navigate:NSDownArrowFunctionKey flags:0 path:self.other count:3];
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @2);
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:self.other index:NULL][@"page"], @2);
}

- (void)testResumeFromSiblingCoverThenReadToEnd
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	[self.viewer openTheLastPage:nil];
	XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 4);
	[self.viewer goToLast];
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @6);
	XCTAssertEqualObjects([self.viewer searchFromLastPages:middle index:NULL][@"page"], @6);
}

- (void)testResumeThenReturnToCover
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	[self.viewer openTheLastPage:nil];
	[self.viewer goToFirst];
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @0);
	XCTAssertNil([self.viewer searchFromLastPages:middle index:NULL]);
}

- (void)testReadingFromSiblingCoverReplacesSavedPage
{
	NSString *middle = [self visitSavedCoverRemembering:NO];
	[self.viewer imageDisplay];
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @1);
	XCTAssertNil([self.viewer searchFromLastPages:middle index:NULL]);
}

- (void)testReadingFromSiblingCoverThenReturningSavesCover
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	[self.viewer imageDisplay];
	[self.viewer goToFirst];
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @0);
	XCTAssertNil([self.viewer searchFromLastPages:middle index:NULL]);
}

- (void)testReadingPastEitherEndFollowsResumeSetting
{
	[self enableSiblingKeys];
	[self.viewer setValue:@1 forKey:@"loopCheck"];
	for (NSNumber *mode in @[@1, @0]) {
		[self.viewer setValue:mode forKey:@"goToLastPageMode"];
		[self open:self.book];
		self.viewer.resumePrompts = 0;
		[self.preferences setObject:@[[self historyFor:self.other page:2]] forKey:@"RecentItems"];
		[self.viewer goToLast];
		[self loadBook:^{ [self.viewer imageDisplay]; }];
		XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
		XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 2);
		[self.viewer goToFirst];
		[self loadBook:^{ [self.viewer prevPage]; }];
		XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
		XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 2);
		XCTAssertEqual(self.viewer.resumePrompts, mode.intValue == 0 ? 2 : 0);
	}
}

- (void)testPreservedCoverPageDoesNotCarryToTheNextOpenedBook
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	NSMutableArray *recent = [[self.preferences arrayForKey:@"RecentItems"] mutableCopy];
	[recent addObject:[self historyFor:self.other page:1]];
	[self.preferences setObject:recent forKey:@"RecentItems"];
	[self open:self.other];
	XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 1);
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @4);
}

- (void)testDescendingIntoCoverResumesButBackwardContinuousReadingOpensEnd
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:4];
	[self navigate:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand path:middle count:7];
	XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 4);
	[self navigate:NSDownArrowFunctionKey flags:0 path:self.book count:3];
	[self.viewer setValue:@2 forKey:@"loopCheck"];
	[self loadBook:^{ [self.viewer prevPage]; } expectedPages:7];
	XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 6);
}

- (void)testRemovingLastBookmarkOnSwitchKeepsSameNamedBookAndReadingPosition
{
	NSString *folder = [self.directory stringByAppendingPathComponent:@"another"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	NSString *other = [self copyBook:@"another/A.zip"];
	[self open:self.book];
	[self.viewer addBookmark];
	[self open:other];
	[self.viewer goTo:2 array:nil];
	[self.viewer addBookmark];
	[self open:self.book];
	XCTAssertTrue([self.viewer removeBookmark]);
	[self.viewer co_performHalfNext];
	[self open:other];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self open:self.book];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testRemovingLastBookmarkSurvivesCloseWithBookSettingsDisabled
{
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	[self open:self.book];
	[self.viewer addBookmark];
	[self closeBook];
	[self open:self.book];
	XCTAssertTrue([self.viewer removeBookmark]);
	[self closeBook];
	[self open:self.book];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
}

- (void)testCloseDoesNotCarryCoverOrReadingDirectionToNextBook
{
	[self open:self.book];
	[self.viewer changeReadMode:1];
	[self.viewer co_performSwitchSingle];
	[self closeBook];
	[self open:self.other];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertFalse(self.viewer.readFromLeft);
	[self open:self.book];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertTrue(self.viewer.readFromLeft);
}

- (void)testResetOnlyCoverRestoresSpreadImmediatelyAndAfterReopening
{
	[self open:self.book];
	[self.viewer co_performSwitchSingle];
	[self open:self.other];
	[self open:self.book];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer deleteSettings:nil];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self open:self.other];
	[self open:self.book];
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testResetPreservesBookmarksAndFollowsLaterDefaults
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self.viewer changeReadMode:1];
	[self.viewer deleteSettings:nil];
	XCTAssertFalse(self.viewer.readFromLeft);
	[self open:self.other];
	[self.preferences setInteger:3 forKey:@"ReadMode"];
	[self open:self.book];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testChangingGlobalReadingDirectionDoesNotCreateANewBookOverrideAfterReset
{
	[self.preferences setPersistentDomain:@{@"RememberBookSettings": @YES, @"OpenRecentLimit": @10,
		@"GoToLastPage": @1, @"BufferingMode": @1, @"SingleSetting": @1000} forName:self.suite];
	[self open:self.book];
	[self.viewer changeReadMode:1];
	[self.viewer addBookmark];
	[self.viewer deleteSettings:nil];
	[self.viewer waitForInFlightLoad];
	[self.preferences setInteger:1 forKey:@"ReadMode"];
	[self.viewer setPreferences];
	XCTAssertTrue(self.viewer.readFromLeft);
	[self open:self.other];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:self.book];
	XCTAssertFalse(self.viewer.readFromLeft);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testShiftedSpreadResumesFromLastPagesWithoutRecents
{
	[self.viewer setValue:@0 forKey:@"openRecentLimit"];
	[self.viewer setValue:@YES forKey:@"alwaysRememberLastPage"];
	[self open:self.book];
	[self.viewer co_performHalfNext];
	[self closeBook];
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer goToFirst];
	[self open:self.other];
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertNil([self.preferences arrayForKey:@"RecentItems"]);
}

- (void)testQuitWithBookOpenSavesTheCurrentSpreadAndBookmarks
{
	[self open:self.book];
	[self.viewer co_performHalfNext];
	[self.viewer addBookmark];
	[self.viewer applicationWillTerminate:nil];
	NSDictionary *saved = [self.viewer searchFromBookSettings:self.book key:NULL];
	XCTAssertEqualObjects([saved[@"bookmarks"] firstObject][@"page"], @"2");
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:self.book index:NULL][@"page"], @1);
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testEditorShowsNewBookmarkAndCancelDiscardsOnlyTheEdit
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self.viewer co_performSwitchSingle];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.selectedRow, 0);
		XCTAssertEqual(marks.numberOfRows, 1);
		[marks selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
		[editor deleteRow:nil];
		XCTAssertEqual(marks.numberOfRows, 0);
		return NO;
	};
	[self.viewer editBookmark:nil];
	[self open:self.other];
	[self open:self.book];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testEditorCommitsOnlyEditedBookmarksAgainstLatestSettings
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self open:self.other];
	[self.viewer changeReadMode:1];
	[self.viewer addBookmark];
	NSUserDefaults *preferences = self.preferences;
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.selectedRow, 1);
		XCTAssertEqual(marks.numberOfRows, 1);
		[marks.dataSource tableView:marks setObjectValue:@"new" forTableColumn:marks.tableColumns.firstObject row:0];
		// Simulate a save while the panel is open, e.g. opening another book.
		NSMutableDictionary *latest = [[preferences dictionaryForKey:@"BookSettings"] mutableCopy];
		NSMutableDictionary *first = [latest[@"A.zip"] mutableCopy];
		first[@"bookmarks"] = @[@{@"name": @"other", @"page": @"2"}];
		latest[@"A.zip"] = first;
		NSMutableDictionary *second = [latest[@"B.zip"] mutableCopy];
		second[@"sortDescending"] = @YES;
		latest[@"B.zip"] = second;
		[preferences setObject:latest forKey:@"BookSettings"];
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertEqualObjects(self.viewer.bookmarkArray.firstObject[@"name"], @"new");
	XCTAssertEqualObjects([self.viewer searchFromBookSettings:self.other key:NULL][@"sortDescending"], @YES);
	[self open:self.book];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self open:self.other];
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertEqualObjects([self.viewer valueForKey:@"sortDescending"], @YES);
	XCTAssertEqualObjects(self.viewer.bookmarkArray.firstObject[@"name"], @"new");
}

- (void)testDeletingLastRowInEditorKeepsBookRegisteredForAddingANewBookmark
{
	[self open:self.book];
	[self.viewer addBookmark];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		[marks selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
		[editor deleteRow:nil];
		return YES;
	};
	[self.viewer editBookmark:nil];
	[self closeBook];
	[self open:self.book];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.numberOfRows, 1);
		XCTAssertEqual(books.selectedRow, 0);
		XCTAssertEqual(marks.numberOfRows, 0);
		[editor addNewBookmark:nil];
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testEditorReselectsAfterListShrinksAndAfterFinalRemoval
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self open:self.other];
	[self.viewer addBookmark];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.selectedRow, 1);
		return NO;
	};
	[self.viewer editBookmark:nil];
	XCTAssertTrue([self.viewer removeBookmark]);
	[self open:self.book];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.numberOfRows, 1);
		XCTAssertEqual(books.selectedRow, 0);
		XCTAssertEqual(marks.numberOfRows, 1);
		return NO;
	};
	[self.viewer editBookmark:nil];
	XCTAssertTrue([self.viewer removeBookmark]);
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.numberOfRows, 0);
		XCTAssertEqual(books.selectedRow, -1);
		XCTAssertEqual(marks.numberOfRows, 0);
		XCTAssertNil([books.dataSource tableView:books objectValueForTableColumn:books.tableColumns.firstObject row:0]);
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
}

- (void)testFirstBookmarkOverridesHistoryWhileBookAloneResumes
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self.viewer goTo:2 array:nil];
	[self open:self.other];
	for (NSNumber *selectBookmark in @[@NO, @YES]) {
		self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
			[books selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
			if (selectBookmark.boolValue) [marks selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
			[editor openInSelf:nil];
			return NO;
		};
		[self loadBook:^{ [self.viewer editBookmark:nil]; }];
		XCTAssertEqual(self.viewer.nowPage, selectBookmark.boolValue ? 1 : 3);
		XCTAssertEqual(self.viewer.hasSecondImage, selectBookmark.boolValue);
		[self open:self.other];
	}
}

- (void)testRenamingTheBookAndReusingItsOldNameKeepsTheTwoBooksSeparate
{
	[self open:self.book];
	[self.viewer co_performHalfNext];
	[self.viewer addBookmark];
	[self closeBook];
	NSString *renamed = [self.directory stringByAppendingPathComponent:@"改名.zip"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:self.book toPath:renamed error:nil]);
	[self copyBook:@"A.zip"];

	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	[self.viewer addBookmark];
	[self open:renamed];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	[self open:self.book];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
}

- (void)testRenameCanRecoverPositionFromLastPagesAlone
{
	[self.viewer setValue:@0 forKey:@"openRecentLimit"];
	[self.viewer setValue:@YES forKey:@"alwaysRememberLastPage"];
	[self open:self.book];
	[self.viewer goTo:2 array:nil];
	[self open:self.other];
	NSString *renamed = [self.directory stringByAppendingPathComponent:@"改名.zip"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:self.book toPath:renamed error:nil]);
	[self open:renamed];
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (NSString *)addImage:(NSString *)name width:(int)width
{
	NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
		pixelsWide:width pixelsHigh:1000 bitsPerSample:8 samplesPerPixel:1 hasAlpha:NO
		isPlanar:NO colorSpaceName:NSCalibratedWhiteColorSpace bytesPerRow:0 bitsPerPixel:0];
	memset(image.bitmapData, 200, image.bytesPerPlane);
	NSString *file = [self.directory stringByAppendingPathComponent:name];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]);
	XCTAssertTrue([[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES]);
	return file;
}

// Earlier versions numbered a folder's pages without its child folders.
- (void)testEarlierPageNumbersKeepTheirImagesWhenChildFoldersAreListed
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600]];
	[self addImage:@"A/0/1.png" width:600];
	NSData *alias = [self.viewer aliasDataFromPath:folder];
	[self.preferences setObject:@{@"A": @{@"alias": alias, @"temppath": folder, @"marks": @[@"2-3"],
		@"bookmarks": @[@{@"name": @"old", @"page": @"2"}]}} forKey:@"BookSettings"];
	[self.preferences setObject:@[@{@"alias": alias, @"temppath": folder, @"page": @2}] forKey:@"RecentItems"];
	for (int visit = 0; visit < 2; ++visit) {
		[self open:folder expectedPages:4];
		XCTAssertEqual(self.viewer.nowPage, 4);
		XCTAssertTrue([self.viewer isBookmarkedPage:3]);
		XCTAssertFalse([self.viewer isBookmarkedPage:2]);
		XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"3-4"]));
		[self closeBook];
	}
}

- (void)testEarlierPageNumbersOpenFromTheBookmarkEditorAndRecentMenu
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600]];
	[self addImage:@"A/0/1.png" width:600];
	NSData *alias = [self.viewer aliasDataFromPath:folder];
	NSDictionary *settings = @{@"A": @{@"alias": alias, @"temppath": folder, @"bookmarks": @[@{@"name": @"old", @"page": @2}]}};
	NSDictionary *recent = @{@"alias": alias, @"temppath": folder, @"page": @2};
	[self.preferences setObject:settings forKey:@"BookSettings"];
	[self loadBook:^{ [self.viewer openBookmarkAtPath:folder page:2]; } expectedPages:4];
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self closeBook];
	[self.preferences setObject:settings forKey:@"BookSettings"];
	NSMenuItem *item = [NSMenuItem new];
	item.representedObject = recent;
	[self loadBook:^{ [self.viewer openFromOpenRecent:item]; } expectedPages:4];
	XCTAssertEqual(self.viewer.nowPage, 4);
}

// The parent listing reached with ⌘↑ shows a folder differently from reading it with nested folders.
- (void)testParentListingLeavesTheNestedReadingOfThatFolderAlone
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *a = [self.directory stringByAppendingPathComponent:@"Shelf/A"];
	for (NSString *name in @[@"Shelf/A/1.png", @"Shelf/A/2.png", @"Shelf/B/1.png", @"Shelf/B/2.png"]) [self addImage:name width:600];
	NSString *shelf = a.stringByDeletingLastPathComponent;
	[self open:shelf expectedPages:4];
	[self.viewer goTo:2 array:nil];
	[self.viewer addBookmarkWithPage:3];
	[self open:a expectedPages:2];
	NSDictionary *saved = [self.preferences dictionaryForKey:@"BookSettings"];
	NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
	[self loadBook:^{ XCTAssertTrue([self.viewer openParentFolder]); } expectedPages:2];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], shelf);
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	[self open:a expectedPages:2];
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"], saved);
	NSPredicate *shelfEntry = [NSPredicate predicateWithFormat:@"temppath == %@", shelf];
	XCTAssertEqualObjects([[[self.preferences arrayForKey:@"RecentItems"] filteredArrayUsingPredicate:shelfEntry] valueForKey:@"page"],
		[[recent filteredArrayUsingPredicate:shelfEntry] valueForKey:@"page"]);
	[self open:shelf expectedPages:4];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
}

- (void)testOlderAliasOnlyRecordsStillOpen
{
	NSData *alias = [self.viewer aliasDataFromPath:self.book];
	NSDictionary *info = @{@"alias": alias, @"temppath": self.book, @"bookmarks": @[@{@"name": @"old", @"page": @"2"}]};
	[self.preferences setObject:@{@"legacy": info} forKey:@"BookSettings"];
	[self.preferences setObject:@[@{@"alias": alias, @"temppath": self.book, @"page": @1}] forKey:@"RecentItems"];
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self closeBook];
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"].allKeys, (@[@"legacy"]));
}

- (void)testTemporaryPairingDoesNotOverwriteRememberedCover
{
	[self open:self.book];
	[self.viewer co_performSwitchSingle];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	[self.viewer co_performSwitchSingle];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self closeBook];
	[self open:self.book];
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testLastPageSingleOverrideSurvivesReopening
{
	[self open:self.book];
	[self.viewer goTo:2 array:nil];
	[self.viewer co_performSwitchSingle];
	[self.viewer goTo:1 array:nil];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self open:self.other];
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testUnregisteringKeepsTheCoverAndDoesNotRestoreTheBookmarkAtClose
{
	[self open:self.book];
	[self.viewer co_performSwitchSingle];
	[self.viewer addBookmark];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) { return NO; };
	[self.viewer editBookmark:nil];
	NSDictionary *original = [self.preferences dictionaryForKey:@"BookSettings"];
	[self.viewer applyBookmarkEdits:@{} original:original];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	[self closeBook];
	[self open:self.book];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
}

- (void)testResumeAndOpenLastPageHonorARecentFirstPage
{
	NSData *alias = [self.viewer aliasDataFromPath:self.book];
	[self.preferences setObject:@[@{@"alias": alias, @"temppath": self.book, @"page": @0}] forKey:@"RecentItems"];
	[self.preferences setObject:@[@{@"alias": alias, @"temppath": self.book, @"page": @2}] forKey:@"LastPages"];
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer goTo:2 array:nil];
	[self.viewer openTheLastPage:nil];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testParentReturnUsesExplicitFirstPageEvenWithLaterHistory
{
	[self open:self.book];
	[self.viewer goTo:2 array:nil];
	[self loadBook:^{ XCTAssertTrue([self.viewer openArchiveAtPath:self.other restorePage:0]); }];
	[self loadBook:^{ XCTAssertTrue([self.viewer restorePreviousArchiveNavigation]); }];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testFailedOpenLeavesUnsavedBookmarksAndDisplayedSpreadIntact
{
	[self open:self.book];
	[self.viewer co_performHalfNext];
	[self.viewer addBookmark];
	NSString *missing = [self.directory stringByAppendingPathComponent:@"missing.zip"];
	[self loadBook:^{ [self.viewer openBookAtPath:missing page:nil last:NO]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self open:self.other];
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
}

- (void)openFirstBookmarkInEditorExpectingPages:(int)count
{
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		[books selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
		XCTAssertEqual(marks.numberOfRows, 1);
		[marks selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
		[editor openInSelf:nil];
		return NO;
	};
	[self loadBook:^{ [self.viewer editBookmark:nil]; } expectedPages:count];
}

- (void)testMissingEditorBookmarkKeepsCurrentSpreadAndResumePositionUntilPageReturns
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600]];
	NSString *last = [folder stringByAppendingPathComponent:@"6.png"];
	NSString *moved = [self.directory stringByAppendingPathComponent:@"outside.png"];
	[self open:folder expectedPages:6];
	[self.viewer goTo:5 array:nil];
	[self.viewer addBookmark];
	[self open:self.other];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:last toPath:moved error:nil]);

	[self open:folder expectedPages:5];
	[self.viewer goTo:2 array:nil];
	[self openFirstBookmarkInEditorExpectingPages:5];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue([self.viewer isBookmarkedPage:6]);
	[self open:self.other];
	[self open:folder expectedPages:5];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);

	[self open:self.other];
	[self.viewer co_performHalfNext];
	[self openFirstBookmarkInEditorExpectingPages:3];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:moved toPath:last error:nil]);
	[self openFirstBookmarkInEditorExpectingPages:6];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], folder);
	XCTAssertEqual(self.viewer.nowPage, 6);
}

- (void)fillBookmarks:(ReadingThumbnails *)thumb action:(void (^)(void))action
{
	thumb.filled = [self expectationWithDescription:@"bookmark thumbnails filled"];
	action();
	[self waitForExpectationsWithTimeout:5 handler:nil];
}

- (void)testEmptyFolderPlaceholderIsNotABookmarkDestination
{
	NSString *folder = [self imageFolderWithWidths:@[@600]];
	[self open:folder expectedPages:1];
	[self.viewer addBookmark];
	[self open:self.other];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:[folder stringByAppendingPathComponent:@"1.png"] error:nil]);
	[self openFirstBookmarkInEditorExpectingPages:3];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	[self open:folder expectedPages:1]; // Opening the folder itself still displays the empty placeholder.
	XCTAssertNil([self.viewer bookmarkPageForward:YES]);
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	XCTAssertNil(thumb.cell.image);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testBookmarkThumbnailsUseOnlyAvailablePagesForLabelsPagingAndSelection
{
	[self open:self.book];
	NSArray *saved = @[@{@"page": @"4", @"name": @"missing"}, @{@"page": @"3", @"name": @"end"},
		@{@"page": @"0", @"name": @"invalid"}, @{@"page": @"1", @"name": @"cover"}];
	[self.viewer setValue:[saved mutableCopy] forKey:@"bookmarkArray"];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1/2");
	XCTAssertTrue([thumb.cell.representedObject hasPrefix:@"end\n"]);
	XCTAssertEqualObjects(thumb.cell.alternateTitle, @"2");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"2/2");
	XCTAssertTrue([thumb.cell.representedObject hasPrefix:@"cover\n"]);
	XCTAssertEqualObjects(thumb.cell.alternateTitle, @"0");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1/2");
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"2/2");
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	[thumb.grid selectCellAtRow:0 column:0];
	[thumb imageSelected:thumb.grid];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqualObjects(self.viewer.bookmarkArray, saved);

	[self.viewer removeBookmarkWithPage:1];
	[self.viewer removeBookmarkWithPage:3];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	XCTAssertNil(thumb.cell.image);
	XCTAssertEqualObjects(thumb.cell.alternateTitle, @"");
	XCTAssertEqual(self.viewer.bookmarkArray.count, 2U);
}

- (void)testBookmarkGridKeepsNamesAndDestinationsWhenChangingPagesDuringFill
{
	[self open:self.book];
	NSArray *saved = @[@{@"page": @"3", @"name": @"end"}, @{@"page": @"7", @"name": @"missing"},
		@{@"page": @"1", @"name": @"cover"}, @{@"page": @"2", @"name": @"middle"}];
	[self.viewer setValue:[saved mutableCopy] forKey:@"bookmarkArray"];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb.grid renewRows:1 columns:2];
	NSButtonCell *right = [thumb.grid cellAtRow:0 column:1];
	[self fillBookmarks:thumb action:^{
		[thumb showBookmarkThumbnail];
		[thumb next:nil];
	}];
	XCTAssertEqualObjects(thumb.status.stringValue, @"2/2");
	XCTAssertTrue([right.representedObject hasPrefix:@"middle\n"]);
	XCTAssertEqualObjects(right.alternateTitle, @"1");
	XCTAssertNil(thumb.cell.image);
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	XCTAssertTrue([right.representedObject hasPrefix:@"end\n"]);
	XCTAssertTrue([thumb.cell.representedObject hasPrefix:@"cover\n"]);
	XCTAssertEqualObjects(thumb.cell.alternateTitle, @"0");
	[thumb.grid selectCellAtRow:0 column:1];
	[thumb imageSelected:thumb.grid];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqualObjects(self.viewer.bookmarkArray, saved);
}

- (void)checkRebindingPagesFromThumbnailReadingFromLeft:(BOOL)left
{
	[self.preferences setInteger:left ? 1 : 0 forKey:@"ReadMode"];
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600]];
	[self open:folder expectedPages:6];
	[self.viewer goTo:5 array:nil];
	[self.viewer co_performSwitchSingle]; // A separate correction on page 6.
	[self.viewer addBookmark];
	[self.viewer goTo:2 array:nil];
	[self.viewer co_performSwitchSingle];
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performSwitchSingle];
	[self.viewer goToFirst];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb showThumbnail:3];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"3.png");
	NSMenuItem *toggle = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Switch Single/Bind", @"")
		action:@selector(contextAction:) keyEquivalent:@""];
	[thumb contextAction:toggle];
	XCTAssertEqualObjects(thumb.cell.representedObject, left ? @"3.png | 4.png" : @"4.png | 3.png");
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self open:self.other];
	[self open:folder expectedPages:6];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.readFromLeft, left);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertTrue([self.viewer isBookmarkedPage:6]);
}

- (void)testRebindFromAnotherSpreadRightToLeft { [self checkRebindingPagesFromThumbnailReadingFromLeft:NO]; }
- (void)testRebindFromAnotherSpreadLeftToRight { [self checkRebindingPagesFromThumbnailReadingFromLeft:YES]; }

- (void)testLatestPairWinsWhenReopeningConflictingLegacyOverridesWithoutRewritingThem
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600]];
	NSArray *saved = @[@"6", @"4", @"3-4"];
	NSDictionary *book = @{@"alias": [self.viewer aliasDataFromPath:folder], @"temppath": folder, @"marks": saved};
	[self.preferences setObject:@{@"legacy": book} forKey:@"BookSettings"];
	[self open:folder expectedPages:6];
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb showThumbnailEndingAt:4];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"4.png | 3.png");
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self closeBook];
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"][@"legacy"][@"marks"], saved);
}

- (void)testNewPairReplacesBothOverlappingPairsAndRestoresAutomaticLayoutOutsideIt
{
	[self open:[self imageFolderWithWidths:@[@600, @1200, @600, @600, @1200, @600]] expectedPages:6];
	[self.viewer switchBindWithPage:2];
	[self.viewer switchBindWithPage:4];
	[self.viewer switchBindWithPage:3];
	[self.viewer goTo:1 array:nil];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testMarkingLastPageSingleLeavesPreviousSingleIntact
{
	[self open:self.book];
	[self.viewer switchSingleWithPage:2];
	[self.viewer goTo:2 array:nil];
	[self.viewer co_performSwitchSingle];
	[self.viewer goToFirst];
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testThumbnailPairingMatchesOriginalImagesOnBothSidesOfThreshold
{
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *folder = [self imageFolderWithWidths:@[@741, @600, @740, @739, @741, @600]];
	[self open:folder expectedPages:6];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	for (NSNumber *scale in @[@1, @2]) {
		thumb.grid.cellSize = NSMakeSize(210 * scale.intValue, 160 * scale.intValue);
		[thumb setmaxCacheCount:0];
		[thumb setmaxCacheCount:6];
		for (int pass = 0; pass < 2; ++pass) {
			for (int page = 1; page <= 6; ++page) {
				[self.viewer goTo:page - 1 array:nil];
				BOOL paired = page == 2 || page == 3;
				XCTAssertEqual(self.viewer.hasSecondImage, paired);
				[thumb showThumbnail:page];
				NSString *label = paired ? [NSString stringWithFormat:@"%d.png | %d.png", page + 1, page]
					: [NSString stringWithFormat:@"%d.png", page];
				XCTAssertEqualObjects(thumb.cell.representedObject, label, @"cell scale %@, pass %d", scale, pass);
			}
			[thumb showThumbnailEndingAt:2];
			XCTAssertEqualObjects(thumb.cell.representedObject, @"2.png");
			[thumb showThumbnailEndingAt:4];
			XCTAssertEqualObjects(thumb.cell.representedObject, @"4.png | 3.png");
		}
	}
}

- (CGFloat)grayInImage:(NSImage *)image atFraction:(CGFloat)x
{
	// Compare rendered colors in one space, including Generic Gray pages and Display P3 thumbnails.
	NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
		pixelsWide:100 pixelsHigh:100 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
		isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
	[NSGraphicsContext saveGraphicsState];
	NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:pixels];
	[image drawInRect:NSMakeRect(0, 0, 100, 100) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
	[NSGraphicsContext restoreGraphicsState];
	NSColor *color = [pixels colorAtX:pixels.pixelsWide * x y:pixels.pixelsHigh / 2];
	XCTAssertNotNil(color);
	return [color colorUsingColorSpace:NSColorSpace.genericGrayColorSpace].whiteComponent;
}

- (void)testChangingThresholdShowsCurrentPairInsteadOfPrefetchedNextPair
{
	[self.preferences setPersistentDomain:@{@"RememberBookSettings": @YES, @"OpenRecentLimit": @10,
		@"GoToLastPage": @1, @"BufferingMode": @0, @"SingleSetting": @740} forName:self.suite];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	[self open:[self imageFolderWithWidths:@[@600, @600, @741, @600, @600]] expectedPages:5];
	[self.viewer switchBindWithPage:1];
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad]; // Pages 4 and 5 have been composed while page 3 is on screen.
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb showThumbnail:3];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"3.png");

	[self.preferences setInteger:741 forKey:@"SingleSetting"];
	[self.viewer setPreferences];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[thumb showThumbnail:3];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"4.png | 3.png");
	for (NSNumber *fraction in @[@0.25, @0.75]) {
		XCTAssertEqualWithAccuracy([self grayInImage:self.canvas.image atFraction:fraction.doubleValue],
			[self grayInImage:thumb.cell.image atFraction:fraction.doubleValue], 0.02);
	}

	[self.preferences setInteger:740 forKey:@"SingleSetting"];
	[self.viewer setPreferences];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[thumb showThumbnail:3];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"3.png");
}

- (void)testSinglePageModeStillPairsImmediatelyAndTemporarilyWithNextPage
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self open:self.book];
	XCTAssertEqual(self.viewer.preparedPageCount, 2);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performSwitchSingle];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testDateSortedFolderPreparesBothPagesForImmediatePairAndNavigation
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.preferences setInteger:3 forKey:@"SortMode"];
	NSString *folder = [self imageFolderWithWidths:@[@601, @602, @603, @604]];
	// The first two pages have the same date. Their names decide their order.
	for (int page = 1; page <= 4; page++) {
		NSString *file = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.png", page]];
		NSDate *date = [NSDate dateWithTimeIntervalSince1970:page == 1 ? 300 : page == 3 ? 200 : 100];
		XCTAssertTrue([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate: date} ofItemAtPath:file error:nil]);
	}
	[self open:folder expectedPages:4];
	XCTAssertEqual(self.viewer.preparedPageCount, 2);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performSwitchSingle];
	XCTAssertEqual([self.viewer.image1 size].width, 602);
	XCTAssertEqual([self.viewer.image2 size].width, 604);
	[self.viewer co_performNextPage];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual([self.viewer.image1 size].width, 603);
	[self.viewer prevPage];
	XCTAssertEqual([self.viewer.image1 size].width, 604);
	[self.viewer setSortDescending:YES page:0];
	XCTAssertEqual([self.viewer.image1 size].width, 601);
	COImageLoader *loader = [self.viewer valueForKey:@"imageLoader"];
	XCTAssertEqualObjects([loader.pathArray valueForKey:@"lastPathComponent"], (@[@"1.png", @"3.png", @"4.png", @"2.png"]));
}

- (void)testThumbnailAndFullPageCachesFollowTheImageThroughResortingAndResizing
{
	Class cache = NSClassFromString(@"cooViewer.ImageBufferCache");
	XCTAssertNotNil(cache);
	[self.viewer setValue:[cache new] forKey:@"cacheArray"];
	[self.viewer setValue:@6 forKey:@"cacheSize"];
	[self open:[self imageFolderWithWidths:@[@601, @602, @603, @604, @605, @606]] expectedPages:6];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	// Page 6 is not on screen or in the two-page lookahead.
	NSImage *last = [thumb loadImage:5];
	XCTAssertEqual([thumb loadImage:5], last);
	NSImage *full = [self.viewer loadImage:5];
	XCTAssertEqual(full.representations.firstObject.pixelsWide, 606);
	XCTAssertEqual(full.representations.firstObject.pixelsHigh, 1000);
	XCTAssertEqualWithAccuracy([self grayInImage:last atFraction:0.5], [self grayInImage:full atFraction:0.5], 0.02);
	[thumb showThumbnail:1];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"2.png | 1.png");
	[self.viewer setSortDescending:YES page:0];
	[self.viewer waitForInFlightLoad];
	[thumb showThumbnail:1];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"5.png | 6.png");
	XCTAssertEqual([thumb loadImage:0], last);
	XCTAssertEqualWithAccuracy([self grayInImage:thumb.cell.image atFraction:0.75],
		[self grayInImage:self.viewer.image1 atFraction:0.5], 0.02);
	XCTAssertEqualWithAccuracy([self grayInImage:thumb.cell.image atFraction:0.25],
		[self grayInImage:self.viewer.image2 atFraction:0.5], 0.02);
	thumb.grid.cellSize = NSMakeSize(105, 80);
	NSImage *smaller = [thumb loadImage:0];
	XCTAssertEqualWithAccuracy(smaller.size.height, 80, 0.01);
	XCTAssertEqualWithAccuracy(last.size.height, 160, 0.01);
}

#pragma mark - Switchback

- (void)invokeNavigationItem:(NSInteger)tag
{
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	item.tag = tag;
	[self.viewer performViewerMenuAction:item];
}

- (void)rememberHere { [self invokeNavigationItem:COViewerRememberPosition]; }
- (void)switchback { [self invokeNavigationItem:COViewerSwitchback]; }

- (void)testSwitchbackRestoresTheScrollPositionInTheSameDisplayMode
{
	[self open:[self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600]] expectedPages:6];
	KeyReadingWindow *window = [[KeyReadingWindow alloc] initWithContentRect:self.canvas.frame
		styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
	window.releasedWhenClosed = NO;
	[window.contentView addSubview:self.canvas];
	[self.viewer setValue:window forKey:@"window"];
	[self.viewer noScale:nil];
	NSClipView *clip = self.canvas.enclosingScrollView.contentView;
	XCTAssertNotNil(clip);
	[self.canvas scrollToFraction:NSMakePoint(0.25, 0.4)];
	NSPoint remembered = clip.documentVisibleRect.origin;
	[self rememberHere];
	[self.viewer goTo:4 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.canvas scrollToFraction:NSMakePoint(0.75, 0.1)];
	NSPoint left = clip.documentVisibleRect.origin;
	XCTAssertFalse(NSEqualPoints(remembered, left));
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(NSEqualPoints(clip.documentVisibleRect.origin, remembered));
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertTrue(NSEqualPoints(clip.documentVisibleRect.origin, left));
	// In another display mode the page opens from the top, as a page turn does.
	[self.viewer fitToScreenWidth:nil];
	clip = self.canvas.enclosingScrollView.contentView;
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	NSPoint shown = clip.documentVisibleRect.origin;
	[self.canvas scrollToTop];
	XCTAssertTrue(NSEqualPoints(clip.documentVisibleRect.origin, shown));
	[self.viewer setValue:nil forKey:@"window"];
	[window close];
}

- (void)testSwitchbackKeepsTheRememberedPositionAndReturnsToThePlaceLeft
{
	[self open:[self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600, @600, @600]] expectedPages:8];
	[self switchback]; // No remembered position yet.
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer co_performHalfNext];
	[self rememberHere]; // 2–3
	[self switchback]; // Nothing to return to yet.
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer goTo:5 array:nil]; // 6–7
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 6);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 8);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 8);
	XCTAssertFalse(self.viewer.hasSecondImage);
	// Reading on from the remembered pages, or before them, does not move them.
	[self switchback];
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 4);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(NSEqualRanges(self.rememberedRange, NSMakeRange(1, 2)));
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 4);
	[self.viewer goToFirst];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(NSEqualRanges(self.rememberedRange, NSMakeRange(1, 2)));
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self rememberHere]; // Replace 2–3 and forget the place left.
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer goTo:5 array:nil];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 6);
}

- (void)testSwitchbackDistinguishesSameFirstPageAndDoesNotRecordTemporaryPair
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	[self open:self.book];
	[self.viewer goTo:1 array:nil];
	[self.viewer co_performSwitchSingle];
	[self rememberHere]; // 2–3, even in single-page mode.
	[self.viewer goTo:1 array:nil]; // 2 only
	[self.viewer addBookmark];
	[self.viewer setValue:@YES forKey:@"rememberBookSettings"];
	NSArray *bookmarks = [self.viewer.bookmarkArray copy];
	NSDictionary *overrides = [[self.viewer valueForKey:@"currentBookSetting"] copy];
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookSetting"], overrides);
	XCTAssertEqualObjects(self.viewer.bookmarkArray, bookmarks);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
	[self.viewer co_performSwitchSingle];
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testSwitchbackRestoresBothImagesInTheCurrentDirectionWithCompositing
{
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	[self.viewer setValue:@YES forKey:@"numberSwitch"];
	[self open:[self imageFolderWithWidths:@[@1200, @600, @600, @600, @600]] expectedPages:5];
	[self.viewer co_performNextPage]; // 2–3
	[self rememberHere];
	[self.viewer goToFirst]; // Single landscape page.
	[self.viewer waitForInFlightLoad];
	[self.viewer changeReadMode:3];
	[self switchback];
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, @"#2-3/5 (2.png | 3.png)");
	XCTAssertLessThan([self grayInImage:self.canvas.image atFraction:0.25],
		[self grayInImage:self.canvas.image atFraction:0.75]);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 4);
	[self closeBook];
}

- (void)testSwitchbackHonorsTheRememberedSpreadOnceAfterTheThresholdChanges
{
	[self.preferences setPersistentDomain:@{@"RememberBookSettings": @YES, @"OpenRecentLimit": @10,
		@"GoToLastPage": @1, @"BufferingMode": @1, @"SingleSetting": @500} forName:self.suite];
	[self open:[self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600]] expectedPages:6];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self rememberHere];
	[self.viewer goTo:4 array:nil];
	[self.viewer setPreferences];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer goToFirst];
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testSwitchbackRestoresATemporaryPDFSpreadAndItsSinglePageReturn
{
	NSString *pdf = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"numberSwitch"];
	[self open:pdf];
	[self.viewer co_performSwitchSingle];
	[self rememberHere];
	[self.viewer co_performNextPage];
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, @"#3/3 (3.pdf)");
	[self switchback];
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, @"#1-2/3 (2.pdf | 1.pdf)");
	XCTAssertTrue([self.viewer.image1 isKindOfClass:COPDFImage.class]);
	XCTAssertTrue([self.viewer.image2 isKindOfClass:COPDFImage.class]);
	[self switchback];
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, @"#3/3 (3.pdf)");
}

- (void)testSwitchbackRequiresBothPagesEvenWhenTheSpreadIsCached
{
	Class cache = NSClassFromString(@"cooViewer.ImageBufferCache");
	XCTAssertNotNil(cache);
	[self.viewer setValue:[cache new] forKey:@"cacheArray"];
	[self.viewer setValue:[cache new] forKey:@"screenCacheArray"];
	[self.viewer setValue:@8 forKey:@"cacheSize"];
	[self.viewer setValue:@4 forKey:@"screenCache"];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600, @600]];
	[self open:folder expectedPages:7];
	[self.viewer co_performHalfNext];
	[self rememberHere]; // 2–3
	[self.viewer goTo:3 array:nil];
	[self.viewer waitForInFlightLoad];
	NSImage *display = self.canvas.image;
	NSString *file = [folder stringByAppendingPathComponent:@"3.png"];
	NSData *original = [NSData dataWithContentsOfFile:file];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:file error:nil]);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertEqual(self.canvas.image, display);
	XCTAssertTrue([@"broken" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertEqual(self.canvas.image, display);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 6);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue([original writeToFile:file atomically:YES]);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 6);
}

- (void)testSwitchbackToOnePageNeedsOnlyThatPage
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600]];
	[self open:folder expectedPages:3];
	[self rememberHere];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	NSString *first = [folder stringByAppendingPathComponent:@"1.png"];
	NSData *original = [NSData dataWithContentsOfFile:first];
	XCTAssertTrue([@"broken" writeToFile:first atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue([original writeToFile:first atomically:YES]);
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:[folder stringByAppendingPathComponent:@"2.png"] error:nil]);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testSwitchbackSurvivesAnEditorJumpInTheSameBookAndFailedOrStaleOpens
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self.viewer co_performHalfNext];
	[self rememberHere];
	[self openFirstBookmarkInEditorExpectingPages:3];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self loadBook:^{ [self.viewer openBookmarkAtPath:self.other page:4]; }];
	[self loadBook:^{ [self.viewer openBookAtPath:[self.directory stringByAppendingPathComponent:@"missing.zip"] page:nil last:NO]; }];
	self.viewer.opened = nil;
	COImageLoader *stale = [[COImageLoader alloc] initWithPath:self.other readSubFolder:NO controller:nil];
	[self.viewer openPageLoadDidFinish:@{@"path": self.other, @"loader": stale, @"sequence": @1, @"parents": @[]}];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self closeBook];
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (NSRange)rememberedRange
{
	return [[self.viewer valueForKey:@"switchbackRange"] rangeValue];
}

- (void)testSwitchbackReturnsToTheRememberedBookAfterReadingIntoAnother
{
	[self open:self.book];
	[self.viewer co_performHalfNext];
	[self rememberHere]; // A 2–3
	[self open:self.other]; // Reading past the end of A opens the next book.
	int otherPage = self.viewer.nowPage;
	BOOL otherPair = self.viewer.hasSecondImage;
	XCTAssertTrue([[self.viewer valueForKey:@"switchbackMenuTitle"] containsString:@"A"]);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue([[self.viewer valueForKey:@"switchbackMenuTitle"] containsString:@"B"]);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	XCTAssertEqual(self.viewer.nowPage, otherPage);
	XCTAssertEqual(self.viewer.hasSecondImage, otherPair);
	[self.viewer goToFirst]; // Reading elsewhere in B does not move the position in A.
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(NSEqualRanges(self.rememberedRange, NSMakeRange(1, 2)));
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self rememberHere]; // Remembering again in A forgets the place left in B.
	[self.viewer goToFirst];
	[self switchback];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testSwitchbackKeepsTheCurrentBookWhenTheRememberedOneIsGoneOrChanged
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600]];
	[self open:folder expectedPages:4];
	[self.viewer co_performHalfNext];
	[self rememberHere]; // 2–3 of the folder.
	NSRange remembered = [self rememberedRange];
	[self open:self.other];
	int page = self.viewer.nowPage;
	[self.viewer waitForInFlightLoad];
	NSString *second = [folder stringByAppendingPathComponent:@"2.png"];
	NSString *aside = [self.directory stringByAppendingPathComponent:@"2.png"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:second toPath:aside error:nil]);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	XCTAssertEqual(self.viewer.nowPage, page);
	XCTAssertTrue(NSEqualRanges([self rememberedRange], remembered));
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:aside toPath:second error:nil]);
	[self loadBook:^{ [self switchback]; } expectedPages:4];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], folder);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testSwitchbackFollowsTheRememberedBookRatherThanAReplacementAtItsPath
{
	[self open:self.book];
	[self.viewer co_performHalfNext];
	[self rememberHere];
	[self.viewer waitForInFlightLoad];
	NSString *moved = [self.directory stringByAppendingPathComponent:@"old.zip"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:self.book toPath:moved error:nil]);
	[self open:[self copyBook:@"A.zip"]]; // A different file now has the remembered name.
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], moved);
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testSwitchbackIsClearedIfPagesMovedWithinTheSameFolder
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600]];
	[self open:folder expectedPages:4];
	[self.viewer co_performHalfNext];
	[self rememberHere];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:[folder stringByAppendingPathComponent:@"1.png"] error:nil]);
	[self loadBook:^{ [self.viewer openBookmarkAtPath:folder page:1]; }];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testSwitchbackIsClearedWhenChangingOrderOrReshuffling
{
	[self open:[self imageFolderWithWidths:@[@600, @600, @600, @600]] expectedPages:4];
	[self.viewer co_performHalfNext];
	[self rememberHere];
	[self.viewer setSortMode:0 page:0]; // Same sort order.
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self rememberHere];
	[self.viewer setSortDescending:YES page:0];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	for (NSNumber *order in @[@2, @1, @1, @0]) {
		[self.viewer goTo:2 array:nil];
		[self rememberHere];
		[self.viewer setSortMode:order.intValue page:0];
		[self switchback];
		XCTAssertEqual(self.viewer.nowPage, 1, @"sort mode %@", order);
	}
}

- (void)testReapplyingTheSameDateSortCannotJumpToDifferentImages
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600]];
	[self open:folder expectedPages:4];
	[self.viewer setSortMode:3 page:1];
	[self rememberHere]; // Pages 2–3.
	[self.viewer setSortMode:3 page:0];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self rememberHere];
	[self.viewer waitForInFlightLoad];
	NSString *second = [folder stringByAppendingPathComponent:@"2.png"];
	XCTAssertTrue([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970:1000]}
		ofItemAtPath:second error:nil]);
	[self.viewer setSortMode:3 page:0]; // The same menu item now produces a different order.
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testSwitchbackSurvivesReopeningTheSameBookAtABookmarkWithDescendingOrder
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600]];
	[self.viewer setValue:@YES forKey:@"numberSwitch"];
	[self open:folder expectedPages:4];
	[self.viewer setSortMode:3 descending:YES page:1];
	[self rememberHere];
	NSString *remembered = self.viewer.pageTextFieldString;
	[self loadBook:^{ [self.viewer openBookmarkAtPath:folder page:1]; } expectedPages:4];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self switchback];
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, remembered);
}

- (void)testSwitchbackMenuTracksTheDestinationAndProtectsTextInput
{
	[self open:self.book];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	AccessoryView *overlay = [[AccessoryView alloc] initWithFrame:self.canvas.frame];
	[self.canvas setValue:overlay forKey:@"accessoryView"];
	NSMenu *menu = [NSMenu new];
	NSMenuItem *remember = [menu addItemWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	NSMenuItem *back = [menu addItemWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	remember.tag = COViewerRememberPosition;
	back.tag = COViewerSwitchback;
	remember.target = self.viewer;
	back.target = self.viewer;
	[menu update];
	XCTAssertTrue(remember.enabled);
	XCTAssertFalse(back.enabled);
	XCTAssertEqualObjects(remember.keyEquivalent, @"b");
	XCTAssertEqual(remember.keyEquivalentModifierMask, NSEventModifierFlagOption);
	[self.viewer co_performHalfNext];
	[menu performActionForItemAtIndex:0];
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	XCTAssertEqualObjects([[overlay valueForKey:@"infoString"] string], japanese ? @"2–3ページを覚えました" : @"Remembered pages 2–3");
	[overlay setInfoString:@""];
	[self.viewer goTo:2 array:nil];
	[menu update];
	XCTAssertTrue(back.enabled);
	XCTAssertEqualObjects(back.keyEquivalent, @"b");
	XCTAssertEqual(back.keyEquivalentModifierMask, 0U);
	XCTAssertEqualObjects(back.title, japanese ? @"スイッチバック（2–3ページ）" : @"Switchback (Pages 2–3)");
	[self.canvas beginPageEntry];
	[menu update];
	XCTAssertFalse(remember.enabled);
	XCTAssertFalse(back.enabled);
	XCTAssertEqualObjects(back.keyEquivalent, @"");
	[self rememberHere];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.canvas cancelPageEntry];
	window.inBackground = YES;
	[menu update];
	XCTAssertFalse(back.enabled);
	XCTAssertFalse(remember.enabled);
	window.inBackground = NO;
	window.firstResponder = [NSTextView new];
	[menu update];
	XCTAssertFalse(back.enabled);
	XCTAssertEqualObjects(remember.keyEquivalent, @"");
	window.firstResponder = nil;
	[menu update];
	[menu performActionForItemAtIndex:1];
	[menu update];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqualObjects(back.title, japanese ? @"スイッチバック（3ページ）" : @"Switchback (Page 3)");
	XCTAssertNil([overlay valueForKey:@"infoString"]);
	[self switchback];
	[self rememberHere];
	XCTAssertEqualObjects([[overlay valueForKey:@"infoString"] string], japanese ? @"3ページを覚えました" : @"Remembered page 3");
	[overlay resetTransientAccessories];
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testEmptyFolderDisablesBothSwitchbackCommands
{
	[self open:[self imageFolderWithWidths:@[]] expectedPages:1];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	item.tag = COViewerRememberPosition;
	XCTAssertFalse([self.viewer validateMenuItem:item]);
	[self rememberHere];
	item.tag = COViewerSwitchback;
	XCTAssertFalse([self.viewer validateMenuItem:item]);
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testCustomMouseBindingsRememberAndExchangeInEitherReadingDirection
{
	[self open:self.book];
	[self.viewer setValue:@[@{@"action":@65, @"button":@3, @"modifier":@0},
						    @{@"action":@66, @"button":@4, @"modifier":@0}] forKey:@"mouseArray"];
	XCTAssertTrue([self.viewer getMouseAction:3 mod:0 mode:0 left:NO]);
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer changeReadMode:1];
	XCTAssertTrue([self.viewer getMouseAction:4 mod:0 mode:0 left:YES]);
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue([self.viewer getMouseAction:4 mod:0 mode:0 left:NO]);
	XCTAssertEqual(self.viewer.nowPage, 3);
}

@end
