#import <XCTest/XCTest.h>
#import "COReaderInternal.h"
#import "COSavedSearch.h"
#import "BookmarkController.h"
#import "MenuTestSupport.h"
#import "CustomImageView.h"
#import "CustomWindow.h"
#import "AccessoryView.h"
#import "PreferenceController.h"
#import "ThumbnailController.h"
#import "ThumbnailPanel.h"
#import "COParentPreview.h"
#import "COFolderPreview.h"
#import "COFolderThumbnailLayout.h"
#import "COCoverDrawing.h"
#import "COPreviewCache.h"
#import "FullImagePanel.h"
#import "FullImageView.h"
#import "COPositionKeyboard.h"
#import <Carbon/Carbon.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <fcntl.h>

@interface COParentListing (ReadingPositionTesting)
- (id)itemAtSlot:(NSUInteger)slot operation:(NSOperation *)operation;
@end

@interface COVisibleOriginalPanel : FullImagePanel
@end
@implementation COVisibleOriginalPanel
- (BOOL)isVisible { return YES; }
- (void)setSelfMaxSize {}
@end

// Provide the two phases of a trackpad gesture without posting system events.
@interface COTestGesture : NSObject
@property NSEventPhase phase;
@property CGFloat magnification;
@end
@implementation COTestGesture
- (NSEventType)type { return NSEventTypeMagnify; }
- (NSEventModifierFlags)modifierFlags { return 0; }
- (NSPoint)locationInWindow { return NSMakePoint(50, 50); }
@end

@interface Controller (ReadingPositionTesting)
- (void)commitSmartQuery:(NSString *)text;
- (NSArray<NSString *> *)searchMatchesAtPath:(NSString *)path operation:(NSOperation *)operation error:(NSError **)error;
// Set up reader state explicitly, including tests for applying defaults behind a panel.
- (void)applyReaderSort:(int)mode descending:(BOOL)descending page:(int)page;
- (void)changeReaderMode:(int)mode;
- (void)trashPosition:(COReadingPosition *)position;
- (void)timeredRemoteButtonEvent:(NSString *)characters repeating:(BOOL)repeating;
- (void)changeFitMode:(int)mode message:(NSString *)message;
- (NSImage *)co_screenCacheEntryForPage:(int)page;
- (NSWindow *)shortcutHost;
- (void)configureShortcutGuide;
- (NSNumber *)savedPageForCurrentBook;
- (void)openRecentEntry:(NSDictionary *)book;
- (void)applyReadingDefaultsResettingOverrides:(BOOL)reset;
- (BOOL)confirmResumeAtPage:(int)page kind:(COReadingKind)kind;
- (NSArray *)marksForImagePairings:(NSArray *)pairings loader:(COImageLoader *)loader;
- (void)preparePresentation:(NSMutableDictionary *)info;
- (void)publishSwitchback:(COSwitchbackMove *)move opening:(NSMutableDictionary *)info;
- (void)openPageLoadDidFinish:(NSDictionary *)info;
- (void)co_insertImageCacheEntryForIndex:(int)index image:(NSImage *)image;
- (NSImage *)co_cachedImageForIndex:(int)index;
- (void)co_insertScreenCacheEntryForPage:(int)page composedImage:(NSImage *)image;
@end

@interface CoverCanvas : CustomImageView
@property int hover;
@end

@implementation CoverCanvas
- (int)displayedImageIndexAtCurrentMouseLocation { return self.hover; }
@end

@interface CustomImageView (ShelfMotionTesting)
- (void)updateShelfAtTime:(CFTimeInterval)now;
- (CGFloat)shelfCenter;
- (NSRect)shelfRectAtIndex:(int)index;
@end

// Advance the same animation as the display link, without sleeping in tests.
@interface MovingShelfCanvas : CustomImageView
@property CFTimeInterval clock;
@property BOOL reduceMotion;
@end

@implementation MovingShelfCanvas
- (BOOL)allowsShelfMotion { return !self.reduceMotion; }
- (CFTimeInterval)shelfTime { return self.clock; }
// A real display refresh while waiting for a cover must not advance the test clock.
- (void)tickShelf:(id)sender {}
- (void)advance:(CFTimeInterval)interval
{
	self.clock += interval;
	[self updateShelfAtTime:self.clock];
}
@end

@interface COBookmarkDrag : NSObject
@property (nonatomic, strong) NSPasteboard *draggingPasteboard;
@property (nonatomic, weak) NSTableView *draggingSource;
@end
@implementation COBookmarkDrag
@end

@interface ReadingPositionViewer : Controller
@property (atomic, copy) NSArray<NSString *> *searchMatches;
@property (atomic, copy) void (^beforeSearch)(NSOperation *);
@property (nonatomic) NSUInteger bookmarkChecks;
@property (nonatomic, weak) NSWindow *testShortcutHost;
@property (nonatomic, strong) COPositionKeyboard *testKeyboard;
@property (nonatomic, strong) XCTestExpectation *opened;
@property (nonatomic, strong) XCTestExpectation *preparing;
@property (nonatomic) int resumePrompts;
@property (nonatomic) int passwordPrompts;
@property (nonatomic, copy) void (^duringResume)(void);
@property (nonatomic) NSUInteger finishedLoads;
@property (nonatomic, copy) NSString *trashTarget;
@property (nonatomic, copy) void (^duringConfirmation)(void);
@property (nonatomic) NSUInteger confirmations;
@property (nonatomic, strong) NSError *openingFailure;
@property (nonatomic, copy) NSString *finderTarget;
@property (atomic, copy) void (^beforePairingLookup)(COImageLoader *);
@property (nonatomic, copy) void (^interceptLoad)(NSDictionary *);
@end

@implementation ReadingPositionViewer
- (NSArray<NSString *> *)searchMatchesAtPath:(NSString *)path operation:(NSOperation *)operation error:(NSError **)error
{
	void (^before)(NSOperation *) = self.beforeSearch;
	if (before) before(operation);
	NSArray *hits = self.searchMatches;
	return hits ?: [super searchMatchesAtPath:path operation:operation error:error];
}
- (void)arrangeReader:(int)mode page:(int)page
{
	[self applyReaderSort:mode descending:self.sortDescending page:page];
}
- (void)arrangeReaderDescending:(BOOL)descending page:(int)page
{
	[self applyReaderSort:self.sortMode descending:self.sortMode != 1 && descending page:page];
}
- (NSArray *)availableBookmarks
{
	self.bookmarkChecks++;
	return super.availableBookmarks;
}
- (NSWindow *)shortcutHost { return self.testShortcutHost ?: super.shortcutHost; }
- (COPositionKeyboard *)positionKeyboard { return self.testKeyboard ?: super.positionKeyboard; }
- (void)reportChangedOriginal {}
- (void)reportOpeningFailure:(NSError *)error atPath:(NSString *)path { self.openingFailure = error; }
- (void)confirmTrashOfFile:(COOriginalFile *)file completion:(void (^)(BOOL))completion
{
	self.confirmations++;
	if (self.duringConfirmation) self.duringConfirmation();
	completion(YES);
}
- (BOOL)moveOriginalToTrash:(COOriginalFile *)file error:(NSError **)error
{
	self.trashTarget = file.path;
	return YES;
}
- (NSString *)requestPasswordForBook:(NSString *)name
{
	self.passwordPrompts++;
	return nil;
}
- (void)revealPosition:(COReadingPosition *)position
{
	self.finderTarget = [position belongsTo:self.readingSequence] ? position.originalPath : nil;
}
- (BOOL)confirmResumeAtPage:(int)page kind:(COReadingKind)kind
{
	self.resumePrompts++;
	if (self.duringResume) self.duringResume();
	return YES;
}

// Drain the active proposal explicitly in tests. Input handlers only take
// completed results and never block the main thread on disk.
- (void)waitForInFlightLoad
{
	COSwitchbackMove *move = readingSession.pending;
	if (move.sequence && !self.isOpeningBook) {
		[move waitUntilFinished];
		[self publishSwitchback:move opening:nil];
	}
	while (readerLoad) {
		[readerLoad waitUntilFinished];
		[self collectReadyPages];
	}
}

- (NSArray *)marksForImagePairings:(NSArray *)pairings loader:(COImageLoader *)loader
{
	void (^lookup)(COImageLoader *) = self.beforePairingLookup;
	if (lookup) lookup(loader);
	return [super marksForImagePairings:pairings loader:loader];
}

- (void)setOpenRecentMenu
{
	if ([self valueForKey:@"openRecentMenuItem"]) [super setOpenRecentMenu];
}
- (void)preparePresentation:(NSMutableDictionary *)info
{
	COOpenIntent *intent = info[@"intent"];
	if (intent.purpose == COOpenExplore && self.interceptLoad) { self.interceptLoad(info); return; }
	[super preparePresentation:info];
	[self.preparing fulfill];
}

- (void)openPageLoadDidFinish:(NSDictionary *)info
{
	if (self.interceptLoad) { self.interceptLoad(info); return; }
	[super openPageLoadDidFinish:info];
	self.finishedLoads++;
	[self.opened fulfill];
}
@end

@interface VisibleReadingWindow : NSObject
@property BOOL inBackground;
@property NSUInteger closeCount;
@property BOOL closesPanel;
@property BOOL orderedOut;
@property (nonatomic, strong) NSResponder *firstResponder;
@end

@implementation VisibleReadingWindow
- (BOOL)isVisible { return !self.orderedOut && (!self.closesPanel || !self.closeCount); }
- (BOOL)isKeyWindow { return !self.inBackground; }
- (void)makeKeyAndOrderFront:(id)sender
{
	self.orderedOut = NO;
	if (self.closesPanel) self.closeCount = 0;
}
- (void)performClose:(id)sender
{
	self.closeCount++;
	if (self.closesPanel) [sender panelDidClose];
}
- (void)wheelSetting:(float)value {}
- (void)fitToViewer {}
@end

@interface KeyReadingWindow : NSWindow
@end

@implementation KeyReadingWindow
- (BOOL)isKeyWindow { return YES; }
@end

// XCTest can run in the background. Keep AppKit's normal menu and keyDown: paths.
@interface KeyReaderHost : CustomWindow
@end
@implementation KeyReaderHost
- (BOOL)isKeyWindow { return YES; }
@end

@interface BookmarkOpeningWindow : CustomWindow
@property NSUInteger presentations;
@end

@implementation BookmarkOpeningWindow
- (void)makeKeyAndOrderFront:(id)sender { self.presentations++; }
- (BOOL)isVisible { return self.presentations > 0; }
@end

// Exercise the actual context-menu hit test at a controlled point.
@interface ReadingThumbnailMatrix : ThumbnailMatrix
@property NSPoint contextPoint;
@end

@implementation ReadingThumbnailMatrix
- (NSPoint)convertPoint:(NSPoint)point fromView:(NSView *)view
{
	return NSEqualPoints(self.contextPoint, NSZeroPoint) ? NSMakePoint(60, 60) : self.contextPoint;
}
@end

static int COSetLastUsedDate(NSString *path)
{
	struct timespec now;
	clock_gettime(CLOCK_REALTIME, &now);
	return setxattr(path.fileSystemRepresentation, "com.apple.lastuseddate#PS", &now, sizeof(now), 0, 0);
}

@interface COImageLoader (ArchiveOpenTest)
- (NSError *)collectArchive;
@end

// Reproduce the Dock's metadata write between the two version checks.
@interface RecentlyOpenedArchive : COImageLoader
@end

@implementation RecentlyOpenedArchive
- (NSError *)collectArchive
{
	NSError *error = [super collectArchive];
	if (error || COSetLastUsedDate(self.filePath) == 0) return error;
	return [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
}
@end

// A controlled file read lets tests change destinations before a result
// arrives. The timeout makes accidentally blocking the main thread a failure.
@interface GatedImageLoader : COImageLoader
@property (nonatomic, copy) void (^beforeItem)(NSString *);
@property (nonatomic, copy) void (^beforeSiblings)(NSOperation *);
@property (nonatomic, copy) NSString *unreadableItem;
@end

@implementation GatedImageLoader
- (NSImage *)originalForItem:(NSString *)item coverPath:(NSString **)cover emptyBook:(BOOL *)emptyBook
{
	if (self.beforeItem) self.beforeItem(item);
	if ([item.lastPathComponent isEqual:self.unreadableItem]) return nil;
	return [super originalForItem:item coverPath:cover emptyBook:emptyBook];
}

- (NSArray *)siblingBookPathsForOperation:(NSOperation *)operation
{
	if (self.beforeSiblings) self.beforeSiblings(operation);
	return [super siblingBookPathsForOperation:operation];
}
@end

@interface DelayedThumbnailLoader : COImageLoader
@property (nonatomic, copy) void (^beforeFirstDecode)(void);
@end

@implementation DelayedThumbnailLoader
- (NSImage *)thumbnailForSource:(COImageSource *)source pixels:(NSSize)pixels originalSize:(NSSize *)size
{
	void (^block)(void) = self.beforeFirstDecode;
	self.beforeFirstDecode = nil;
	if (block) block();
	return [super thumbnailForSource:source pixels:pixels originalSize:size];
}
@end

@interface ThumbnailController (ReadingPositionTesting) <NSMenuItemValidation>
- (void)setImageCellWithInfo:(NSDictionary *)info;
- (void)addThumbnailBackwards:(BOOL)back bookmark:(NSDictionary *)bookmark;
- (void)finishGridFill;
@end

@interface ReadingThumbnails : ThumbnailController
@property (nonatomic, strong) ReadingThumbnailMatrix *grid;
@property (nonatomic, strong) VisibleReadingWindow *visibleWindow;
@property (nonatomic, strong) NSTextField *status;
@property (nonatomic, strong) NSPopUpButton *orderMenu;
@property (nonatomic, strong) NSButton *descending;
@property (nonatomic, strong) NSButton *spreadButton;
@property (nonatomic, strong) XCTestExpectation *filled;
@property (nonatomic) NSUInteger showCount;
@property (nonatomic) BOOL showFullGrid;
@property (nonatomic, copy) void (^afterFirstCell)(ReadingThumbnails *);
@end

@implementation ReadingThumbnails
- (instancetype)initWithViewer:(Controller *)viewer
{
	if ((self = [super init])) {
		self.grid = [[ReadingThumbnailMatrix alloc] initWithFrame:NSMakeRect(0, 0, 210, 160)
			mode:NSRadioModeMatrix prototype:[COThumbnailCell new] numberOfRows:1 numberOfColumns:1];
		self.grid.cellSize = NSMakeSize(210, 160);
		self.visibleWindow = [VisibleReadingWindow new];
		self.status = [NSTextField new];
		controller = viewer;
		matrix = self.grid;
		panel = (ThumbnailPanel *)self.visibleWindow;
		stateTextField = self.status;
		NSButton *button = [(id)NSApp.delegate valueForKeyPath:@"thumController.comicModeButton"];
		self.spreadButton = [[NSButton alloc] initWithFrame:button.frame];
		self.spreadButton.cell = [button.cell copy];
		self.spreadButton.target = self;
		comicModeButton = self.spreadButton;
		thumImageArray = [NSMutableArray array];
		[self setImageLoader:[viewer valueForKey:@"imageLoader"]];
		[self setmaxCacheCount:6];
	}
	return self;
}

- (COThumbnailCell *)cell { return [matrix cellAtRow:0 column:0]; }

- (void)installSortControls
{
	ThumbnailController *native = [(id)NSApp.delegate valueForKey:@"thumController"];
	NSPopUpButton *popup = [native valueForKey:@"sortPopUpButton"];
	self.orderMenu = [[NSPopUpButton alloc] initWithFrame:popup.frame pullsDown:NO];
	self.orderMenu.menu = [popup.menu copy];
	for (NSMenuItem *item in self.orderMenu.itemArray) {
		if (item.action == @selector(sort:)) item.target = self;
	}
	self.descending = [NSButton checkboxWithTitle:@"" target:nil action:NULL];
	sortPopUpButton = self.orderMenu;
	sortDescendingButton = self.descending;
}

- (NSImage *)renderedCell
{
	return [NSImage imageWithSize:matrix.cellSize flipped:YES drawingHandler:^BOOL(NSRect rect) {
		[self.cell drawWithFrame:rect inView:self.grid];
		return YES;
	}];
}

- (void)showThumbnail:(int)page
{
	self.showCount++;
	if (self.showFullGrid) {
		[super showThumbnail:page];
		return;
	}
	now = page - 1;
	[self addThumbnailBackwards:NO bookmark:nil];
}

- (void)showThumbnailEndingAt:(int)page
{
	now = page - 1;
	[self addThumbnailBackwards:YES bookmark:nil];
}

- (void)showBookmarkThumbnail
{
	bookmarkMode = YES;
	if (self.showFullGrid) { [super showBookmarkThumbnail]; return; }
	nowBookmarkPage = 1;
	[self setBookmarkImageCellsAroundPage:0];
}

- (void)setImageCellWithInfo:(NSDictionary *)info
{
	[super setImageCellWithInfo:info];
	if (cellCount == 1 && fillState == COGridPages && self.afterFirstCell) {
		void (^observe)(ReadingThumbnails *) = self.afterFirstCell;
		self.afterFirstCell = nil;
		observe(self);
	}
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
@property (nonatomic, copy) BOOL (^confirmUnregister)(NSString *);
@property (nonatomic, copy) NSString *revealedPath;
@end

@implementation ReadingPositionEditor
- (BOOL)confirmUnregisterBook:(NSString *)name { return self.confirmUnregister && self.confirmUnregister(name); }
- (void)revealBookAtPath:(NSString *)path { self.revealedPath = path; }
- (BOOL)runBookmarkPanel
{
	return self.interaction(self, allBookNameTableView, allBookmarkTableView);
}
@end

@interface ReadingPositionTests : XCTestCase
@property (nonatomic, strong) COPreviewCache *previewStore;
@property (nonatomic, strong) ReadingPositionViewer *viewer;
@property (nonatomic, strong) ReadingThumbnails *attachedGrid;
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

// Translate installed macOS layouts without changing the user's input source.
- (COPositionKeyboard *)keyboard:(NSString *)name type:(UInt32)type
{
	NSDictionary *query = @{(__bridge NSString *)kTISPropertyInputSourceID:
		[@"com.apple.keylayout." stringByAppendingString:name]};
	NSArray *layouts = CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)query, true));
	XCTAssertGreaterThan(layouts.count, 0U);
	if (!layouts.count) return nil;
	NSData *data = (__bridge NSData *)TISGetInputSourceProperty((__bridge TISInputSourceRef)layouts.firstObject,
		kTISPropertyUnicodeKeyLayoutData);
	XCTAssertNotNil(data);
	return [[COPositionKeyboard alloc] initWithLayoutData:data keyboardType:type];
}

- (void)setUp
{
	[super setUp];
	self.suite = NSUUID.UUID.UUIDString;
	self.preferences = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
	// Existing directory fixtures exercise the shelf, including folders of loose photos.
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	self.viewer = [ReadingPositionViewer new];
	static COPositionKeyboard *abc;
	if (!abc) abc = [self keyboard:@"ABC" type:gestaltThirdPartyANSIKbd];
	self.viewer.testKeyboard = abc;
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
	queue.maxConcurrentOperationCount = 2;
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
	self.editor.confirmUnregister = nil;
	[self.canvas finishShelfMotion];
	[self.viewer waitForInFlightLoad];
	[self.previewStore invalidate];
	[self.viewer setValue:nil forKey:@"imageView"];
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
	if (self.viewer.isBookShelf && !self.canvas.image) [self waitForShelf];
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
	return [self navigationKey:key flags:flags repeating:NO];
}

- (NSEvent *)navigationKey:(unichar)key flags:(NSEventModifierFlags)flags repeating:(BOOL)repeat
{
	NSString *labels = @"yuiophjkl;nm,./1234567890";
	const unsigned short codes[] = {kVK_ANSI_Y, kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_H, kVK_ANSI_J,
		kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_Semicolon, kVK_ANSI_N, kVK_ANSI_M, kVK_ANSI_Comma, kVK_ANSI_Period, kVK_ANSI_Slash,
		kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0};
	NSString *string = [NSString stringWithFormat:@"%C", key];
	NSUInteger index = [labels rangeOfString:string].location;
	unsigned short code = index == NSNotFound ? 0 : codes[index];
	return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
		timestamp:0 windowNumber:0 context:nil characters:string charactersIgnoringModifiers:string isARepeat:repeat keyCode:code];
}

- (NSEvent *)keyCode:(unsigned short)code text:(NSString *)text
{
	return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
		timestamp:0 windowNumber:0 context:nil characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
}

- (void)navigate:(unichar)key flags:(NSEventModifierFlags)flags path:(NSString *)expected count:(int)count
{
	[self loadBook:^{ [self.viewer keyAction:[self navigationKey:key flags:flags]]; } expectedPages:count];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], expected);
}

#pragma mark - Smart Folders

// Only the Spotlight hits are supplied here. Parsing Finder searches and
// executing a scoped query against indexed samples are covered by the loader.
- (NSString *)smartFolder:(NSString *)name matching:(NSArray *)paths
{
	NSString *file = [self.directory stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"savedSearch"]];
	XCTAssertTrue([@{} writeToFile:file atomically:YES]);
	self.viewer.searchMatches = paths;
	return file;
}

- (void)applySmartQuery:(NSString *)text
{
	[self.viewer commitSmartQuery:text];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
	while ([[self.viewer valueForKey:@"smartQueryPending"] boolValue]) {
		if (deadline.timeIntervalSinceNow <= 0) {
			XCTFail(@"Timed out applying query '%@'", text);
			return;
		}
		[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
	}
	[self.viewer waitForInFlightLoad];
	if (self.viewer.isBookShelf) [self waitForShelf];
}

- (void)testSmartQueryPhotoReprojectsFromOriginalOrderAfterEmptyResult
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *first = [self addImage:@"Photos/01-sea.png" width:600];
	NSString *anchor = [self addImage:@"Photos/02-hill.png" width:600];
	NSString *last = [self addImage:@"Photos/03-sea.png" width:600];
	[self openPhoto:anchor expectedPages:3];
	[self applySmartQuery:@"missing"];
	XCTAssertEqual(self.viewer.readingSequence.items.count, 0U);
	[self applySmartQuery:@"sea"];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, last]));
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, last);
	[self applySmartQuery:@""];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, anchor, last]));
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, anchor);
}

- (void)testSmartQuerySortPreservesHiddenPhotos
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *first = [self addImage:@"Photos/01-sea.png" width:600];
	NSString *anchor = [self addImage:@"Photos/02-hill.png" width:600];
	NSString *last = [self addImage:@"Photos/03-sea.png" width:600];
	[self openPhoto:anchor expectedPages:3];
	[self applySmartQuery:@"sea"];
	[self.viewer.displayActions selectSort:5];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[last, first]));
	[self applySmartQuery:@""];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[last, anchor, first]));
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, anchor);
}

- (void)testSmartQueryArchiveRestoresOriginalPageAfterEmptyAndSingleResult
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self open:self.book];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self applySmartQuery:@"missing"];
	XCTAssertEqual(self.viewer.readingSequence.items.count, 0U);
	XCTAssertFalse(self.viewer.isBookShelf);
	[self applySmartQuery:@"03"];
	XCTAssertEqual(self.viewer.readingSequence.items.count, 1U);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"03.png");
	[self applySmartQuery:@""];
	XCTAssertEqual(self.viewer.pageCount, 3);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"02.png");
}

- (void)testSmartQueryMixedFolderReturnsFromTemporaryShelfToPhotos
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *anchor = [self addImage:@"Mixed/hill.png" width:600];
	NSString *sea = [self addImage:@"Mixed/sea.png" width:600];
	NSString *child = [self addImage:@"Mixed/Trip/lake.png" width:600].stringByDeletingLastPathComponent;
	[self openPhoto:anchor expectedPages:2];
	[self applySmartQuery:@"missing"];
	XCTAssertTrue(self.viewer.readingSequence.loader.listsFolderItems);
	XCTAssertTrue(self.viewer.readingSequence.loader.showsEmptyPlaceholder);
	XCTAssertEqual(self.viewer.readingSequence.items.count, 0U);
	[self applySmartQuery:@"lake"];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, @[child]);
	[self applySmartQuery:@"sea"];
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, sea);
	[self applySmartQuery:@""];
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.pageCount, 2);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, anchor);
}

- (void)testSmartQueryReenterMixedFolder
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *first = [self addImage:@"Series/A/other.png" width:600].stringByDeletingLastPathComponent;
	NSString *child = [self addImage:@"Series/A/Trip/hit.png" width:600].stringByDeletingLastPathComponent;
	NSString *last = [self addImage:@"Series/C/hit.png" width:600].stringByDeletingLastPathComponent;
	[self open:last expectedPages:1];
	[self applySmartQuery:@"hit"];
	[self navigate:NSUpArrowFunctionKey flags:0 path:first count:1];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, @[child]);
	[self navigate:'q' flags:0 path:first.stringByDeletingLastPathComponent count:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:first count:1];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, @[child]);
	[self applySmartQuery:@"other"];
	XCTAssertEqualObjects(self.viewer.readingSequence.items.firstObject.lastPathComponent, @"other.png");
}

- (void)testSmartQueryFolderArrowsAndParentUseTheSameMatchingChildren
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *first = [self addImage:@"Series/01/sea.png" width:600].stringByDeletingLastPathComponent;
	NSString *hidden = [self addImage:@"Series/02/hill.png" width:600].stringByDeletingLastPathComponent;
	[self addImage:@"Series/03/lake.png" width:600];
	NSString *last = [self addImage:@"Series/04/sea.png" width:600].stringByDeletingLastPathComponent;
	[self open:hidden expectedPages:1];
	[self applySmartQuery:@"sea"];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, hidden);
	XCTAssertEqual(self.viewer.readingSequence.items.count, 0U);
	[self navigate:NSDownArrowFunctionKey flags:0 path:last count:1];
	[self navigate:NSUpArrowFunctionKey flags:0 path:first count:1];
	COParentListing *parent = self.viewer.parentListing;
	XCTAssertTrue([parent prepareForOperation:nil]);
	XCTAssertEqualObjects(parent.paths, (@[first, last]));
	[self navigate:'q' flags:0 path:first.stringByDeletingLastPathComponent count:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, last]));
	[self assertCenteredShelfIndex:0];
	[self applySmartQuery:@""];
	XCTAssertEqual(self.viewer.pageCount, 4);
	[self assertCenteredShelfIndex:0];
}

- (void)testSmartQueryClearingKeepsTheSavedSearchAndExcludesPhysicalNeighbors
{
	[self enableSiblingKeys];
	NSString *first = [self copyBook:@"01-hill.zip"];
	[self copyBook:@"02-sea.zip"];
	NSString *last = [self copyBook:@"03-sea.zip"];
	NSString *path = [self smartFolder:@"Unread" matching:@[last, first]];
	[self open:path expectedPages:2];
	COSearchRoute *original = self.viewer.navigationRoute;
	self.viewer.beforeSearch = ^(NSOperation *operation) { XCTFail(@"Repeated the Spotlight query"); };
	[self applySmartQuery:@"sea"];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, @[last]);
	[self applySmartQuery:@""];
	XCTAssertEqual(self.viewer.navigationRoute.results, original.results);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, last]));
	[self assertCenteredShelfIndex:0];
}

- (void)testSmartQueryReloadIncludesNewMatches
{
	[self enableSiblingKeys];
	NSString *first = [self copyBook:@"01-hill.zip"];
	NSString *last = [self copyBook:@"03-sea.zip"];
	NSString *path = [self smartFolder:@"Unread" matching:@[last, first]];
	[self open:path expectedPages:2];
	[self applySmartQuery:@"sea"];
	NSString *extra = [self copyBook:@"02-sea.zip"];
	self.viewer.searchMatches = @[first, extra, last];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[extra, last]));
	[self applySmartQuery:@""];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, extra, last]));
}

- (void)testSmartQueryGridUsesLatestProjectionAfterChangingCondition
{
	[self enableSiblingKeys];
	[self open:self.book];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self.viewer commitSmartQuery:@"missing"];
	[self applySmartQuery:@"03"];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	NSMutableArray *visiblePages = [NSMutableArray array];
	for (COThumbnailCell *cell in grid.grid.cells)
		if (cell.position) [visiblePages addObject:cell.position.item.lastPathComponent];
	XCTAssertEqualObjects(visiblePages, @[@"03.png"]);
	[self fillBookmarks:grid action:^{ [self applySmartQuery:@"02"]; }];
	[visiblePages removeAllObjects];
	for (COThumbnailCell *cell in grid.grid.cells)
		if (cell.position) [visiblePages addObject:cell.position.item.lastPathComponent];
	XCTAssertEqualObjects(visiblePages, @[@"02.png"]);
	[self fillBookmarks:grid action:^{ [self applySmartQuery:@""]; }];
	XCTAssertEqual(self.viewer.readingSequence.items.count, 3U);
	grid.filled = nil;
}

- (void)testSmartQuerySpreadRequiresAdjacentOriginalPages
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *first = [self addImage:@"Spread/01-sea.png" width:600];
	NSString *second = [self addImage:@"Spread/02-hill.png" width:600];
	NSString *third = [self addImage:@"Spread/03-sea.png" width:600];
	[self openPhoto:first expectedPages:3];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self applySmartQuery:@"sea"];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, third]));
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self applySmartQuery:@""];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, second);
}

- (void)testSmartFolderVolumesKeepTheirParentAndNaturalOrderAcrossRoots
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *first = [self imageVolume:@"1"];
	NSString *second = [self copyBook:@"2.cbz"];
	NSString *last = [self imageVolume:@"10"];
	NSString *photo = [self addImage:@"Elsewhere/5.png" width:620];
	NSString *path = [self smartFolder:@"Unread" matching:@[last, photo, first, second]];
	[self open:path expectedPages:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, second, photo, last]));
	XCTAssertNil(self.viewer.parentListing);
	XCTAssertEqual(self.siblings.submenu.numberOfItems, 0);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].originalForFileAction.path, first);
	[self navigate:NSCarriageReturnCharacter flags:0 path:first count:3];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[first, second, last]));
	COParentListing *preview = self.viewer.parentListing;
	XCTAssertTrue([preview prepareForOperation:nil]);
	XCTAssertEqualObjects(preview.parentPath, path);
	XCTAssertEqualObjects(preview.paths, (@[first, second, photo, last]));
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self navigate:NSDownArrowFunctionKey flags:0 path:second count:3];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalForFileAction.path, second);
	[self navigate:NSUpArrowFunctionKey flags:0 path:first count:3];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @2);
	[self.viewer openTheLastPage:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 3);
	self.viewer.searchMatches = @[];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:4];
	[self assertCenteredShelfIndex:0];
	[self loadBook:^{ [self.viewer openPosition:[self.viewer positionAtIndex:2] restorePage:2]; } expectedPages:1];
	XCTAssertFalse(self.viewer.readsSpreads);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, @[photo]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalPath, photo);
	XCTAssertEqual(self.siblings.submenu.numberOfItems, 0);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:4];
	[self assertCenteredShelfIndex:2];
}

- (void)testSmartFolderOneRecentRestoresVolumeButDirectOpeningStartsAtTheShelf
{
	[self enableSiblingKeys];
	[self.viewer setValue:@1 forKey:@"openRecentLimit"];
	[self.viewer setValue:@NO forKey:@"alwaysRememberLastPage"];
	NSString *path = [self smartFolder:@"Unread" matching:@[self.book, self.other]];
	[self open:path expectedPages:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self closeBook];
	NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
	XCTAssertEqual(recent.count, 1U);
	XCTAssertEqualObjects(recent.firstObject[@"temppath"], path);
	XCTAssertEqualObjects(recent.firstObject[@"searchBook"][@"page"], @2);
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	XCTAssertTrue([@{@"edited":@YES} writeToFile:path atomically:YES]);
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqual(self.viewer.resumePrompts, 0U);
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, path);
	[self closeBook];
	[self open:path expectedPages:2];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertNil(self.viewer.parentListing);
	[self open:self.book];
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, self.directory);
}

- (void)testSmartFolderReloadKeepsSurvivorsAndCanRecoverFromEmpty
{
	[self enableSiblingKeys];
	NSString *c = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Read" matching:@[c, self.book, self.other]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.viewer addBookmark];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	self.viewer.searchMatches = @[self.book, c];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:2];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects(self.viewer.readingSequence.items[1], c);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	self.viewer.searchMatches = @[];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:1];
	XCTAssertTrue(self.viewer.readingSequence.loader.showsEmptyPlaceholder);
	NSMenuItem *reload = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(reloadSmartFolder:) keyEquivalent:@""];
	XCTAssertTrue([self.viewer validateMenuItem:reload]);
	self.viewer.searchMatches = @[self.other, self.book];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:2];
	[self assertCenteredShelfIndex:0];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
}

- (void)testSmartFolderCheckpointKeepsItsOriginalRouteAfterAHitDisappears
{
	[self enableSiblingKeys];
	NSString *path = [self smartFolder:@"To read" matching:@[self.book, self.other]];
	[self open:path expectedPages:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self rememberHere];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:2];
	self.viewer.searchMatches = @[self.other];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:1];
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqual(self.siblings.submenu.numberOfItems, 2);
	[self loadBook:^{ [self switchback]; } expectedPages:1];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, @[self.other]);
}

- (void)testSmartFolderSpotlightIntegration
{
	NSString *root = NSProcessInfo.processInfo.environment[@"COOVIEWER_FINDER_SEARCHES"];
	XCTSkipUnless(root.length, @"Set COOVIEWER_FINDER_SEARCHES to a folder with Finder samples");
	[self enableSiblingKeys];
	NSString *path = [root stringByAppendingPathComponent:@"Saved/TestMac.savedSearch"];
	[self open:path expectedPages:8];
	XCTAssertTrue(self.viewer.isBookShelf);
	COImageLoader *loader = self.viewer.readingSequence.loader;
	XCTAssertNotEqualObjects([loader displayNameForItem:loader.pathArray[0]], [loader displayNameForItem:loader.pathArray[1]]);
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:6];
	XCTAssertFalse(self.viewer.readsSpreads);
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:8];
	[self assertCenteredShelfIndex:5];
}

- (void)testSmartFolderThumbnailExplorationReturnsToTheSameResultWithoutCommitting
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *volume = [self imageVolume:@"01"];
	NSString *path = [self smartFolder:@"Unread" matching:@[volume, self.other]];
	[self open:path expectedPages:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:volume count:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, volume);
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:2];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, path);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, volume);
	XCTAssertNil(self.viewer.parentListing);
	XCTAssertFalse([grid canPerformGridAction:COViewerNextFolder]);
	[self explore:grid action:^{ [grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; } count:3];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, volume);
	[self explore:grid action:^{ [grid action:[self navigationKey:NSDownArrowFunctionKey flags:0]]; } count:3];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, self.other);
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:2];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, self.other);
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, volume);
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, path);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSmartFolderImageGridContainsAllResultsAndKeepsSinglePages
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *a = [self addImage:@"First/1.png" width:500], *b = [self addImage:@"Second/2.png" width:520];
	NSString *path = [self smartFolder:@"Mixed" matching:@[self.book, b, a]];
	[self open:path];
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:2];
	XCTAssertFalse(self.viewer.readingSequence.loader.supportsSpreads);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items, (@[a, b, self.book]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, b);
	XCTAssertFalse(grid.spreadButton.enabled);
	XCTAssertFalse([grid canPerformGridAction:COViewerParentFolder]);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
	[self navigate:'q' flags:0 path:path count:3];
	[self assertCenteredShelfIndex:1];
}

- (void)testSmartFolderPhotoInVolumeHasTwoParentsAndMovesByVolume
{
	[self enableSiblingKeys];
	NSString *volume = [self imageVolume:@"01"];
	NSString *path = [self smartFolder:@"Unread" matching:@[self.other, volume]];
	[self open:path expectedPages:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:volume count:3];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self loadBook:^{ [self.viewer openPosition:[self.viewer positionAtIndex:1] restorePage:1]; }];
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, volume);
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[volume, self.other]));
	[self navigate:'q' flags:0 path:volume count:3];
	[self assertCenteredShelfIndex:1];
	[self navigate:'q' flags:0 path:path count:2];
	[self assertCenteredShelfIndex:0];
}

- (void)testSmartFolderArchiveKeepsOriginalTargetAndNeverStoresExtractionPaths
{
	[self enableSiblingKeys];
	NSString *outer = [self.directory stringByAppendingPathComponent:@"outer.zip"];
	NSTask *zip = [NSTask new];
	zip.launchPath = @"/usr/bin/zip";
	zip.arguments = @[@"-qj", outer, self.book, self.other];
	[zip launch];
	[zip waitUntilExit];
	XCTAssertEqual(zip.terminationStatus, 0);
	NSString *path = [self smartFolder:@"Books" matching:@[outer]];
	[self open:path expectedPages:1];
	[self navigate:NSCarriageReturnCharacter flags:0 path:outer count:6];
	[self loadBook:^{ [self.viewer openPosition:[self.viewer positionAtIndex:3] restorePage:3]; }];
	NSString *temporary = self.viewer.readingSequence.root;
	XCTAssertNotEqualObjects(temporary, outer);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalPath, outer);
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self closeBook];
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	XCTAssertEqualObjects(history[0][@"temppath"], path);
	XCTAssertEqualObjects(history[1][@"temppath"], outer);
	XCTAssertFalse([history.description containsString:temporary]);
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root.lastPathComponent, temporary.lastPathComponent);
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalPath, outer);
	[self navigate:'q' flags:0 path:outer count:6];
	[self navigate:'q' flags:0 path:path count:1];
}

- (void)testSmartFolderSearchIsIndependentOfPagingAndEscapeCancelsOnlyTheSearch
{
	[self enableSiblingKeys];
	[self open:self.book];
	NSString *path = [self smartFolder:@"Slow" matching:@[self.other]];
	NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
	XCTestExpectation *started = [self expectationWithDescription:@"search running independently"];
	dispatch_semaphore_t gate = dispatch_semaphore_create(0);
	self.viewer.beforeSearch = ^(NSOperation *operation) {
		[started fulfill];
		dispatch_semaphore_wait(gate, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
	};
	[self.viewer openBookAtPath:path page:nil last:NO];
	[self waitForExpectationsWithTimeout:3 handler:nil];
	NSOperation *operation = [self.viewer valueForKey:@"searchOperation"];
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(operation.cancelled);
	[self.viewer keyAction:[self navigationKey:0x1B flags:0]];
	XCTAssertTrue(operation.cancelled);
	XCTAssertNil([self.viewer valueForKey:@"searchOperation"]);
	XCTAssertFalse([self.viewer acceptKeyEvent:[self navigationKey:0x1B flags:0 repeating:YES] surface:COInputReader]);
	dispatch_semaphore_signal(gate);
	[operation waitUntilFinished];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], recent);
}

- (void)testSmartFolderPhotoResumeAndMissingMatchNeverOpenAnotherVolume
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *one = [self addImage:@"A/01.png" width:600], *two = [self addImage:@"B/02.png" width:600];
	NSString *path = [self smartFolder:@"Today" matching:@[two, one]];
	[self open:path expectedPages:2];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self closeBook];
	self.viewer.searchMatches = @[self.book, one, two];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:2];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self closeBook];
	self.viewer.searchMatches = @[self.other, self.book];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:2];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self assertCenteredShelfIndex:0];
}

- (void)testSmartFolderExplicitPositionTakesPrecedenceOverResume
{
	NSString *third = [self copyBook:@"C.zip"];
	NSString *path = [self smartFolder:@"Read" matching:@[third, self.book, self.other]];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	[self loadBook:^{ [self.viewer openBookAtPath:path page:@1 last:NO]; }];
	[self assertCenteredShelfIndex:1];
	[self closeBook];

	[self loadBook:^{ [self.viewer openBookAtPath:path page:@0 last:NO]; }];
	[self assertCenteredShelfIndex:0];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self closeBook];

	[self loadBook:^{ [self.viewer openBookAtPath:path page:nil last:YES]; }];
	[self assertCenteredShelfIndex:2];
	XCTAssertEqual(self.viewer.resumePrompts, 0U);
	[self closeBook];

	[self open:path];
	[self assertCenteredShelfIndex:2];
	XCTAssertEqual(self.viewer.resumePrompts, 1U);
}

- (void)testSmartFolderNewOpenWinsInsideResumeConfirmation
{
	NSString *path = [self smartFolder:@"Read" matching:@[self.book, self.other]];
	[self open:path expectedPages:2];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self closeBook];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	__weak ReadingPositionViewer *viewer = self.viewer;
	NSString *next = self.other;
	self.viewer.duringResume = ^{ [viewer openBookAtPath:next page:nil last:NO]; };
	[self loadBook:^{ [self.viewer openBookAtPath:path page:nil last:NO]; }];
	XCTAssertEqual(self.viewer.resumePrompts, 1);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, next);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"].firstObject[@"temppath"], next);
	XCTAssertNil([self.viewer valueForKey:@"searchOperation"]);
}

- (void)testSmartFolderFailedReloadKeepsTheVisibleShelfAndHistory
{
	NSString *path = [self smartFolder:@"Read" matching:@[self.book, self.other]];
	[self open:path expectedPages:2];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	COReadingSequence *shelf = self.viewer.readingSequence;
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	self.viewer.searchMatches = nil;
	NSFileManager *files = NSFileManager.defaultManager;
	for (NSString *type in @[@"malformed", @"directory", @"link", @"missing"]) {
		if (![type isEqual:@"malformed"]) XCTAssertTrue([files removeItemAtPath:path error:nil]);
		if ([type isEqual:@"directory"]) {
			XCTAssertTrue([files createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:nil]);
			XCTAssertTrue([files copyItemAtPath:self.book toPath:[path stringByAppendingPathComponent:@"Wrong.cbz"] error:nil]);
		}
		if ([type isEqual:@"link"]) XCTAssertTrue([files createSymbolicLinkAtPath:path withDestinationPath:self.other error:nil]);
		self.viewer.openingFailure = nil;
		[self expectationForPredicate:[NSPredicate predicateWithFormat:@"openingFailure != nil"] evaluatedWithObject:self.viewer handler:nil];
		[self.viewer reloadSmartFolder:nil];
		[self waitForExpectationsWithTimeout:3 handler:nil];
		XCTAssertEqual(self.viewer.readingSequence, shelf, @"%@", type);
		XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
		XCTAssertNil([self.viewer valueForKey:@"searchOperation"]);
		[self assertCenteredShelfIndex:1];
	}
}

- (void)testSmartFolderSameVolumeInTwoSearchesRestoresEachParent
{
	[self enableSiblingKeys];
	NSString *a = [self smartFolder:@"Unread" matching:@[self.book, self.other]];
	[self open:a expectedPages:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	[self rememberHere];
	NSString *b = [self smartFolder:@"Favorites" matching:@[self.book]];
	[self open:b expectedPages:1];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, b);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, a);
	XCTAssertEqual(self.siblings.submenu.numberOfItems, 2);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, b);
	XCTAssertEqual(self.siblings.submenu.numberOfItems, 1);
}

- (void)testSmartFolderReplacementIsNeverTrashedOpenedOrGivenTheOldBookmark
{
	[self enableSiblingKeys];
	NSString *path = [self smartFolder:@"Read" matching:@[self.book, self.other]];
	[self open:path expectedPages:2];
	[self.viewer addBookmark];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	COReadingPosition *item = [self.viewer displayedPositionAtIndex:COShelfCenter];
	NSString *original = self.book;
	NSData *zip = [NSData dataWithContentsOfFile:self.other];
	self.viewer.duringConfirmation = ^{ XCTAssertTrue([zip writeToFile:original atomically:YES]); };
	[self.viewer trashPosition:item];
	XCTAssertEqual(self.viewer.confirmations, 1U);
	XCTAssertNil(self.viewer.trashTarget);
	XCTAssertTrue(item.displayedFileHasChanged);
	XCTAssertNil(item.originalForFileAction);
	[self.viewer keyAction:[self navigationKey:NSCarriageReturnCharacter flags:0]];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, path);
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:2];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	XCTAssertEqual([[self.viewer valueForKey:@"bookmarkArray"] count], 1U);
}

- (void)testSmartFolderVolumeBoundarySkipsRemovedVolumesAndUnmatchedNeighbors
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *last = [self copyBook:@"D.zip"];
	[self copyBook:@"C.zip"];
	NSString *loose = [self addImage:@"Elsewhere/AA.png" width:600];
	NSString *path = [self smartFolder:@"Series" matching:@[self.book, self.other, last, loose]];
	[self open:path expectedPages:4];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.other error:nil]);
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:last count:3];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self navigate:NSRightArrowFunctionKey flags:0 path:self.book count:3];
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, path);
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:last error:nil]);
	[self.viewer keyAction:[self navigationKey:NSDownArrowFunctionKey flags:0]];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
}

- (void)testSmartFolderImageEndpointsAndLoopNeverEnterThePhysicalFolder
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	NSString *a = [self addImage:@"Alpha/1.png" width:610];
	NSString *b = [self addImage:@"Beta/3.png" width:612];
	[self addImage:@"Beta/4.png" width:613];
	NSString *path = [self smartFolder:@"Photos" matching:@[b, self.book, a]];
	[self open:path expectedPages:3];
	[self loadBook:^{ [self.viewer openPosition:[self.viewer positionAtIndex:0] restorePage:0]; } expectedPages:2];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalPath, b);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer setValue:@(COLoopWithinBook) forKey:@"loopCheck"];
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalPath, a);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, path);
	[self.viewer prevPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalPath, b);
}

- (void)testSmartFolderSortingAndReloadKeepOneOrderAndTheSelectedOriginal
{
	[self enableSiblingKeys];
	NSString *a = [self addImage:@"A/Series/2.png" width:620];
	NSString *b = [self addImage:@"B/Series/2.png" width:621];
	NSString *c = [self addImage:@"A/Series/10.png" width:622];
	NSDate *time = [NSDate dateWithTimeIntervalSince1970:100];
	for (NSString *file in @[a, b, c]) {
		NSDate *date = [file isEqual:c] ? [time dateByAddingTimeInterval:-1] : time;
		XCTAssertTrue([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:date} ofItemAtPath:file error:nil]);
	}
	NSString *path = [self smartFolder:@"Photos" matching:@[b, c, a]];
	[self open:path];
	COImageLoader *loader = self.viewer.readingSequence.loader;
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[a, b, c]));
	XCTAssertEqualObjects([loader displayNameForItem:a], @"2.png — A/Series");
	XCTAssertEqualObjects([loader displayNameForItem:b], @"2.png — B/Series");
	XCTAssertEqualObjects([loader displayNameForItem:c], @"10.png");
	[self.viewer arrangeReader:3 page:0];
	[self waitForShelf];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[c, a, b]));
	[self assertCenteredShelfIndex:1];
	[self.viewer arrangeReaderDescending:YES page:1];
	[self waitForShelf];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[b, a, c]));
	[self.viewer arrangeReader:1 page:1];
	[self waitForShelf];
	NSArray *before = self.viewer.readingSequence.items;
	NSString *extra = [self addImage:@"C/Series/1.png" width:623];
	self.viewer.searchMatches = @[b, c, a, extra];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, [before arrayByAddingObject:extra]);
	[self assertCenteredShelfIndex:(int)[before indexOfObject:a]];
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, [before arrayByAddingObject:extra]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalPath, a);
	[self.viewer arrangeReaderDescending:NO page:self.viewer.nowPage - 1];
	[self.viewer waitForInFlightLoad];
	[self.viewer arrangeReader:0 page:self.viewer.nowPage - 1];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].originalPath, a);
	NSArray *ordered = self.viewer.readingSequence.items;
	[self navigate:'q' flags:0 path:path count:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, ordered);
	[self assertCenteredShelfIndex:(int)[ordered indexOfObject:a]];
}

- (void)testSmartFolderTrashRejectsAReplacedVolumeEvenIfItContainsTheSamePage
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *volume = [self imageVolume:@"1"];
	NSString *path = [self smartFolder:@"Series" matching:@[volume]];
	[self open:path expectedPages:1];
	[self navigate:NSCarriageReturnCharacter flags:0 path:volume count:3];
	COReadingPosition *first = [self.viewer displayedPositionAtIndex:0];
	NSString *moved = [volume stringByAppendingString:@"-old"];
	self.viewer.duringConfirmation = ^{
		NSFileManager *files = NSFileManager.defaultManager;
		XCTAssertTrue([files moveItemAtPath:volume toPath:moved error:nil]);
		XCTAssertTrue([files createDirectoryAtPath:volume withIntermediateDirectories:NO attributes:nil error:nil]);
		XCTAssertTrue([files moveItemAtPath:[moved stringByAppendingPathComponent:first.item.lastPathComponent] toPath:first.item error:nil]);
	};
	[self.viewer trashPosition:first];
	XCTAssertEqual(self.viewer.confirmations, 1U);
	XCTAssertNil(self.viewer.trashTarget);
	self.viewer.duringConfirmation = nil;
	[self.viewer trashPosition:first];
	XCTAssertEqual(self.viewer.confirmations, 1U);
	XCTAssertNil(self.viewer.trashTarget);
}

- (void)testSmartFolderDistinguishesEmptyFromUnsupportedResults
{
	[self.viewer setValue:@YES forKey:@"numberSwitch"];
	NSString *path = [self smartFolder:@"Empty" matching:@[]];
	[self open:path expectedPages:1];
	XCTAssertEqualObjects(self.canvas.accessibilityLabel, NSLocalizedString(@"No matching items.", @""));
	XCTAssertNil(self.viewer.pageTextFieldString);
	NSString *other = [self.directory stringByAppendingPathComponent:@"Readme.txt"];
	XCTAssertTrue([@"plain text" writeToFile:other atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	self.viewer.searchMatches = @[other];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:1];
	XCTAssertEqualObjects(self.canvas.accessibilityLabel, NSLocalizedString(@"No items to display.", @""));
	XCTAssertFalse(self.viewer.readingSequence.loader.isBookShelf);
	XCTAssertNil(self.viewer.parentListing);
}

- (void)testSmartFolderIgnoresNumberOnlyBookmarksAndRecognizesEditedSearch
{
	[self enableSiblingKeys];
	NSString *path = [self smartFolder:@"Read" matching:@[self.book, self.other]];
	NSMutableDictionary *legacy = [[self historyFor:path page:1] mutableCopy];
	legacy[@"bookmarks"] = @[@{@"name":@"Legacy", @"page":@"2"}];
	[self.preferences setObject:@{path.lastPathComponent:legacy} forKey:@"BookSettings"];
	[self.preferences setObject:@[legacy] forKey:@"RecentItems"];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:2];
	[self assertCenteredShelfIndex:0];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
	[self.viewer addBookmark];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	[self closeBook];
	XCTAssertTrue([@{@"edited":@1} writeToFile:path atomically:YES]);
	[self open:path expectedPages:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.viewer addBookmark];
	NSDictionary *books = [self.preferences dictionaryForKey:@"BookSettings"];
	XCTAssertEqual(books.count, 1U);
	XCTAssertEqual([books[path.lastPathComponent][@"bookmarks"] count], 3U);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 2U);
	[self open:self.book];
	[self loadBook:^{ [self.viewer keyAction:[self navigationKey:'b' flags:0]]; } expectedPages:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, path);
	[self assertCenteredShelfIndex:0];
	[self followBookmarkForward:YES book:path page:2];
}

- (void)testSmartFolderPhotoBookmarkReturnsToTheSameFileAcrossViews
{
	[self enableSiblingKeys];
	NSString *one = [self addImage:@"A/1.png" width:620], *two = [self addImage:@"B/1.png" width:620];
	NSString *path = [self smartFolder:@"Mixed" matching:@[one, two, self.book]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.viewer addBookmark];
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmark];
	[self navigate:'q' flags:0 path:path count:3];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 2U);
	[self.viewer arrangeReaderDescending:YES page:0];
	[self waitForShelf];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	// Filtering keeps the current photo selected even after the order reverses.
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, one);
	NSMutableSet *displayed = [NSMutableSet set];
	for (COThumbnailCell *cell in grid.grid.cells)
		if (cell.position) [displayed addObject:cell.position.item];
	XCTAssertEqualObjects(displayed, ([NSSet setWithObjects:one, two, nil]));
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSmartFolderBookmarkSearchIsCancelledByPaging
{
	[self enableSiblingKeys];
	NSString *path = [self smartFolder:@"Slow" matching:@[self.other]];
	[self open:path expectedPages:1];
	[self.viewer addBookmark];
	[self open:self.book];
	XCTestExpectation *started = [self expectationWithDescription:@"bookmark search"];
	dispatch_semaphore_t gate = dispatch_semaphore_create(0);
	self.viewer.beforeSearch = ^(NSOperation *operation) {
		[started fulfill];
		dispatch_semaphore_wait(gate, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
	};
	[self.viewer keyAction:[self navigationKey:'b' flags:0]];
	[self waitForExpectationsWithTimeout:3 handler:nil];
	NSOperation *operation = [self.viewer valueForKey:@"searchOperation"];
	XCTAssertNotNil(operation);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(operation.cancelled);
	dispatch_semaphore_signal(gate);
	[operation waitUntilFinished];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testSmartFolderCanSwitchBackFromAndReturnToAnEmptyReload
{
	[self enableSiblingKeys];
	NSString *path = [self smartFolder:@"Read" matching:@[self.book]];
	[self open:path expectedPages:1];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	[self rememberHere];
	[self navigate:'q' flags:0 path:path count:1];
	self.viewer.searchMatches = @[];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:1];
	XCTAssertTrue(self.viewer.readingSequence.loader.showsEmptyPlaceholder);
	[self rememberHere];
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqualObjects(self.viewer.parentListing.parentPath, path);
	[self loadBook:^{ [self switchback]; } expectedPages:1];
	XCTAssertTrue(self.viewer.readingSequence.loader.showsEmptyPlaceholder);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, path);
	XCTAssertEqual(self.viewer.readingSequence.items.count, 0U);
}

- (void)testSmartFolderWithoutPersistentIdentityOnlySelectsTheMatchingSlot
{
	[self enableSiblingKeys];
	NSString *path = [self smartFolder:@"Removable" matching:@[self.book, self.other]];
	NSMutableDictionary *entry = [[self historyFor:path page:0] mutableCopy];
	entry[@"smartFolder"] = @YES;
	entry[@"searchReading"] = @YES;
	entry[@"shelfItem"] = @{@"temppath":self.other, @"searchSession":@[@"previous-session", @[]]};
	entry[@"searchBook"] = [self historyFor:self.other page:2];
	[self.preferences setObject:@[entry] forKey:@"RecentItems"];
	NSMutableDictionary *settings = [[self historyFor:path page:0] mutableCopy];
	settings[@"smartFolder"] = @YES;
	settings[@"bookmarks"] = @[@{@"name":@"Old mark", @"page":@2, @"shelfItem":entry[@"shelfItem"]}];
	[self.preferences setObject:@{path.lastPathComponent:settings} forKey:@"BookSettings"];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, path);
	[self assertCenteredShelfIndex:1];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
}

- (void)testSmartFolderReloadUsesTheOrderAndSelectionAtCompletion
{
	NSString *c = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Read" matching:@[self.book, self.other, c]];
	[self open:path];
	self.viewer.searchMatches = @[self.book, c];
	XCTestExpectation *started = [self expectationWithDescription:@"One Spotlight query"];
	dispatch_semaphore_t gate = dispatch_semaphore_create(0);
	self.viewer.beforeSearch = ^(NSOperation *operation) {
		[started fulfill];
		dispatch_semaphore_wait(gate, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
	};
	[self.viewer reloadSmartFolder:nil];
	[self waitForExpectationsWithTimeout:3 handler:nil];

	// A, B, C became C, B, A while the query was still gathering. B
	// disappeared, so the next surviving volume in the new order is A.
	[self.viewer arrangeReaderDescending:YES page:0];
	[self waitForShelf];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[c, self.other, self.book]));
	[self assertCenteredShelfIndex:1];
	[self loadBook:^{ dispatch_semaphore_signal(gate); } expectedPages:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[c, self.book]));
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, self.book);
}

- (void)testSmartFolderReadsUntaggedPagesOfTaggedVolumesViaSpotlight
{
	NSString *root = NSProcessInfo.processInfo.environment[@"COOVIEWER_FINDER_SEARCHES"];
	XCTSkipUnless(root.length, @"Set COOVIEWER_FINDER_SEARCHES to the indexed samples in docs/viewer-input.md");
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *path = [root stringByAppendingPathComponent:@"Saved/TaggedVolumes.savedSearch"];
	NSString *first = [root stringByAppendingPathComponent:@"Volumes/A/第1巻"];
	NSString *second = [root stringByAppendingPathComponent:@"Volumes/B/第2巻.cbz"];
	NSString *third = [root stringByAppendingPathComponent:@"Volumes/A/第3巻.pdf"];
	[self open:path];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, second, third]));
	[self navigate:NSCarriageReturnCharacter flags:0 path:first count:3];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	[self navigate:NSDownArrowFunctionKey flags:0 path:second count:3];
	XCTAssertEqual(self.viewer.readingSequence.loader.mode, COImageLoaderModeArchive);
	[self navigate:NSDownArrowFunctionKey flags:0 path:third count:3];
	XCTAssertEqual(self.viewer.readingSequence.loader.mode, COImageLoaderModePDF);
	[self navigate:'q' flags:0 path:path count:3];
	[self assertCenteredShelfIndex:2];
}

- (void)testSmartFolderOnVolumeWithoutPersistentIDsOnlyRemembersMarksWhileOpen
{
	NSString *root = NSProcessInfo.processInfo.environment[@"COOVIEWER_TRANSIENT_VOLUME"];
	XCTSkipUnless(root.length, @"Set COOVIEWER_TRANSIENT_VOLUME to the exFAT volume in docs/viewer-input.md");
	[self enableSiblingKeys];
	NSString *first = [root stringByAppendingPathComponent:@"01.cbz"];
	XCTAssertTrue([NSFileManager.defaultManager isReadableFileAtPath:first]);
	XCTAssertNil(COBookFileIdentity(first));
	NSString *search = [self smartFolder:@"Removable" matching:@[first, self.other]];
	[self open:search expectedPages:2];
	[self.viewer addBookmark];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self navigate:NSCarriageReturnCharacter flags:0 path:first count:3];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self rememberHere];
	[self navigate:NSDownArrowFunctionKey flags:0 path:self.other count:3];
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, first);
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self closeBook];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, search);
	[self assertCenteredShelfIndex:0];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
}

- (void)testSmartFolderSessionMarksRequireTheOriginalItemAndTheSameSearch
{
	NSString *path = [self smartFolder:@"Read" matching:@[self.book]];
	COSearchResults *original = [[COSearchResults alloc] initWithPath:path matches:@[self.book] operation:nil];
	NSArray *identity = [original sessionIdentityForPath:self.book];
	NSDictionary *item = @{@"temppath":self.book, @"searchSession":identity};
	NSDictionary *mark = @{@"shelfItem":item, @"page":@1};
	COImageLoader *loader = [[COImageLoader alloc] initWithSearchResults:original orderedPaths:original.paths];
	COReadingSequence *sequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:nil];
	XCTAssertTrue([sequence containsBookmark:mark]);
	COSearchResults *reload = [[COSearchResults alloc] initWithPath:path matches:@[self.book] sort:0
		descending:NO reloading:original operation:nil];
	XCTAssertEqualObjects([reload sessionIdentityForPath:self.book], identity);
	COSearchResults *reopened = [[COSearchResults alloc] initWithPath:path matches:@[self.book] operation:nil];
	XCTAssertNotEqualObjects([reopened sessionIdentityForPath:self.book], identity);
	COImageLoader *other = [[COImageLoader alloc] initWithSearchResults:reopened orderedPaths:reopened.paths];
	XCTAssertFalse([[[COReadingSequence alloc] initWithLoader:other outerArchive:nil] containsBookmark:mark]);
	NSFileManager *files = NSFileManager.defaultManager;
	XCTAssertTrue([files moveItemAtPath:self.book toPath:[self.book stringByAppendingString:@".old"] error:nil]);
	XCTAssertTrue([files copyItemAtPath:self.other toPath:self.book error:nil]);
	XCTAssertFalse([sequence containsBookmark:mark]);
	XCTAssertEqual([sequence availableBookmarks:@[mark]].count, 0U);
}

- (void)testSmartFolderStartsInThumbnailsWithoutListingThePhotoParent
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	NSString *a = [self addImage:@"A/1.png" width:620], *b = [self addImage:@"B/2.png" width:621];
	[self addImage:@"A/3.png" width:622];
	NSString *path = [self smartFolder:@"Photos" matching:@[a, b]];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	grid.filled = [self expectationWithDescription:@"Visible initial thumbnails"];
	[self open:path expectedPages:2];
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, path);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items, (@[a, b]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, a);
	XCTAssertFalse([grid canPerformGridAction:COViewerParentFolder]);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSmartFolderReversingPhotoGridKeepsItsOrderWhenAllPhotoSlotsBecomeBooks
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *a = [self addImage:@"A/02.png" width:620], *b = [self addImage:@"B/02.png" width:621];
	NSString *c = [self addImage:@"C/03.png" width:622];
	NSString *extra = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Mixed" matching:@[a, b, c, self.book, self.other, extra]];
	[self open:path expectedPages:6];
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:3];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items, (@[extra, self.other, self.book, c, b, a]));
	XCTAssertTrue(self.viewer.displayContext.sortDescending);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, c);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[c, b, a]));
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, c);
	[self navigate:'q' flags:0 path:path count:6];
	XCTAssertTrue(self.viewer.sortDescending);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[extra, self.other, self.book, c, b, a]));
	[self.viewer goTo:4 array:nil];
	[self waitForShelf];
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[c, b, a]));
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, b);
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, a);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSmartFolderOpeningPhotoAfterTwoStepsFromABookmarkedVolume
{
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *a = [self addImage:@"A/02.png" width:620], *b = [self addImage:@"B/02.png" width:621];
	NSString *photo = [self addImage:@"C/03.png" width:622];
	NSString *first = [self imageVolume:@"A/Vol1"], *second = [self imageVolume:@"B/Vol1"];
	NSString *path = [self smartFolder:@"Mixed" matching:@[a, b, photo, first, second,
		[self copyBook:@"Vol2.cbz"], [self copyBook:@"Vol3.cbz"], [self copyBook:@"Vol4.cbz"]]];
	[self open:path expectedPages:8];
	[self.viewer.displayActions selectSort:5];
	[self.viewer goTo:3 array:nil];
	[self waitForShelf];
	[self navigate:NSCarriageReturnCharacter flags:0 path:second count:3];
	[self navigate:'q' flags:0 path:path count:8];
	[self.viewer addBookmark];
	for (NSNumber *finish in @[@YES, @NO]) {
		[self.viewer goTo:3 array:nil];
		[self waitForShelf];
		for (NSString *target in @[first, photo]) {
			[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
			if (finish.boolValue) [view finishShelfMotion];
			XCTAssertEqualObjects([self.viewer positionAtIndex:self.viewer.co_firstImagePageIndex].item, target);
		}
		[self navigate:NSCarriageReturnCharacter flags:0 path:path count:3];
		XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[photo, b, a]));
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
		[self navigate:'q' flags:0 path:path count:8];
		[self assertCenteredShelfIndex:5];
	}
}

- (void)testSmartFolderBookmarkEditorUsesTheCurrentUnitAndOmitsUnavailableNumbers
{
	[self enableSiblingKeys];
	NSString *a = [self addImage:@"A/01.png" width:620], *b = [self addImage:@"B/03.png" width:621];
	NSString *book = [self copyBook:@"02.cbz"];
	NSString *path = [self smartFolder:@"Mixed" matching:@[a, b, book]];
	[self open:path];
	[self.viewer addBookmarkWithPage:2];
	[self.viewer addBookmarkWithPage:3];
	NSTableColumn *page = [[NSTableColumn alloc] initWithIdentifier:@"page"];
	[self.marks addTableColumn:page];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		NSAttributedString *name = [books.dataSource tableView:books objectValueForTableColumn:books.tableColumns.firstObject row:0];
		XCTAssertEqualObjects([marks.dataSource tableView:marks objectValueForTableColumn:page row:0], @"2");
		XCTAssertEqualObjects([marks.dataSource tableView:marks objectValueForTableColumn:page row:1], @"3");
		XCTAssertEqualObjects(name.string, @"Mixed");
		XCTAssertEqualObjects(page.title, COReadingNumberTitle(COReadingFolder));
		return NO;
	};
	[self.viewer editBookmark:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:2];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		id one = [marks.dataSource tableView:marks objectValueForTableColumn:page row:0];
		id two = [marks.dataSource tableView:marks objectValueForTableColumn:page row:1];
		XCTAssertEqualObjects(page.title, COReadingNumberTitle(COReadingImages));
		XCTAssertNil(one);
		XCTAssertEqualObjects(two, @"2");
		return NO;
	};
	[self.viewer editBookmark:nil];
}

- (void)testSmartFolderVolumeTitlesAreDistinctInReaderMenuAndHistory
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *a = [self imageVolume:@"A/01"], *b = [self imageVolume:@"B/01"];
	NSString *path = [self smartFolder:@"Unread" matching:@[a, b]];
	NSMenuItem *recent = [NSMenuItem new];
	recent.submenu = [NSMenu new];
	recent.submenu.autoenablesItems = NO;
	[recent.submenu addItem:NSMenuItem.separatorItem];
	[recent.submenu addItem:[NSMenuItem new]];
	[self.viewer setValue:recent forKey:@"openRecentMenuItem"];
	[self open:path expectedPages:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:a count:3];
	NSString *firstTitle = [self.viewer valueForKey:@"currentBookName"];
	[self navigate:NSDownArrowFunctionKey flags:0 path:b count:3];
	NSArray *rows = [recent.submenu.itemArray valueForKey:@"title"];
	XCTAssertEqualObjects(firstTitle, @"01 — A");
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookName"], @"01 — B");
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"title"], (@[@"01 — A", @"01 — B"]));
	XCTAssertTrue([rows[0] containsString:@"01 — B"]);
	XCTAssertTrue([rows[1] hasPrefix:@"01 — B"]);
	XCTAssertTrue([rows[2] hasPrefix:@"01 — A"]);
	[self.viewer setValue:nil forKey:@"openRecentMenuItem"];
}

- (void)testSmartFolderDuplicatePhotoNamesNeverTurnPhotosIntoCovers
{
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	NSString *a = [self addImage:@"First/1.png" width:500], *b = [self addImage:@"Second/1.png" width:520];
	NSString *path = [self smartFolder:@"Mixed" matching:@[self.book, b, a]];
	[self open:path];
	[self waitForShelf];
	[self shelfFrame];
	XCTAssertEqualObjects([self.viewer coverNameAtIndex:0], @"1.png — First");
	NSUInteger photos = 0;
	for (CALayer *layer in view.layer.sublayers) {
		if (![layer isKindOfClass:COShelfSlideLayer.class]) continue;
		++photos;
		XCTAssertTrue(layer.sublayers.firstObject.hidden);
	}
	XCTAssertEqual(photos, 2U);
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:2];
	XCTAssertFalse([self.viewer positionAtIndex:0].cover);
	XCTAssertNil([self.viewer coverNameAtIndex:0]);
	COParentListing *parent = self.viewer.parentListing;
	XCTAssertTrue([parent prepareForOperation:nil]);
	XCTAssertFalse([[[parent itemAtSlot:0 operation:nil] valueForKey:@"book"] boolValue]);
	XCTAssertTrue([[[parent itemAtSlot:2 operation:nil] valueForKey:@"book"] boolValue]);
}

- (void)filterSearch:(COSearchFilter)filter
{
	XCTAssertTrue([self.viewer applySearchFilter:filter toRoute:self.viewer.navigationRoute]);
	[self.viewer waitForInFlightLoad];
	if (self.viewer.isBookShelf) [self waitForShelf];
}

- (void)testSmartFolderNumberAndActualSizeIdentifyTheSamePhoto
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"numberSwitch"];
	[self.viewer setValue:@YES forKey:@"pageBar"];
	NSString *a = [self addImage:@"First/1.png" width:500], *b = [self addImage:@"Second/1.png" width:520];
	NSString *path = [self smartFolder:@"Photos" matching:@[self.book, b, a]];
	[self open:path];
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, @"#1/3 (1.png — First)");
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:2];
	COVisibleOriginalPanel *panel = [COVisibleOriginalPanel new];
	[self.viewer setValue:panel forKey:@"fullImagePanel"];
	[self.viewer displayOriginalPageAtIndex:0];
	XCTAssertTrue([panel.title containsString:@"1.png — First"], @"%@", panel.title);
	[self.viewer nextOriginal];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue([panel.title containsString:@"1.png — Second"], @"%@", panel.title);
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, @"#2/2 (1.png — Second)");
	[self.viewer setValue:nil forKey:@"fullImagePanel"];
	[self filterSearch:^BOOL(NSString *item) { return [item isEqual:b]; }];
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, @"#1/1 (1.png — Second)");
	XCTAssertTrue(self.viewer.indicator);
	[self filterSearch:^BOOL(NSString *item) { return NO; }];
	XCTAssertNil(self.viewer.pageTextFieldString);
	XCTAssertFalse(self.viewer.indicator);
	XCTAssertEqual(self.viewer.nowPar, 0);
	[self filterSearch:nil];
	XCTAssertTrue(self.viewer.indicator);
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, @"#2/2 (1.png — Second)");
}

- (void)testSmartFolderSwitchbackLabelKeepsTheParentOfSameNamedArchives
{
	[self enableSiblingKeys];
	[self addImage:@"Series.1/1.png" width:500];
	[self addImage:@"Series.2/1.png" width:520];
	NSString *a = [self copyBook:@"Series.1/01.cbz"], *b = [self copyBook:@"Series.2/01.cbz"];
	[self open:[self smartFolder:@"Books" matching:@[b, a]] expectedPages:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:a count:3];
	[self rememberHere];
	[self navigate:NSDownArrowFunctionKey flags:0 path:b count:3];
	XCTAssertTrue([self.switchbackMenuTitle containsString:@"01.cbz — Series.1"], @"%@", self.switchbackMenuTitle);
}

- (void)testSmartFolderFilteredVolumeOrderIsSharedByMenuArrowsPreviewAndReturn
{
	[self enableSiblingKeys];
	NSString *first = [self copyBook:@"01.cbz"], *second = [self copyBook:@"02.cbz"], *last = [self copyBook:@"03.cbz"];
	NSString *photo = [self addImage:@"Elsewhere/01.png" width:610];
	NSString *path = [self smartFolder:@"Unread" matching:@[last, photo, first, second]];
	[self open:path expectedPages:4];
	COSearchRoute *original = self.viewer.navigationRoute;
	XCTAssertEqualObjects(original.items, (@[first, photo, second, last]));
	self.viewer.beforeSearch = ^(NSOperation *operation) { XCTFail(@"Filtering repeated the Spotlight query"); };
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:second]; }];
	NSArray *visible = @[first, photo, last];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, visible);
	XCTAssertNil([self.viewer.navigationRoute routeForVolume:second]);
	XCTAssertFalse([self.viewer applySearchFilter:nil toRoute:original]);
	[self navigate:NSCarriageReturnCharacter flags:0 path:first count:3];
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[first, last]));
	[self navigate:NSDownArrowFunctionKey flags:0 path:last count:3];
	COParentListing *parent = self.viewer.parentListing;
	XCTAssertTrue([parent prepareForOperation:nil]);
	XCTAssertEqualObjects(parent.paths, visible);
	XCTAssertEqual(parent.selectedSlot, 2U);
	[self navigate:'q' flags:0 path:path count:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, visible);
	[self assertCenteredShelfIndex:2];
	[self filterSearch:nil];
	XCTAssertEqual(self.viewer.navigationRoute.results, original.results);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, original.items);
	[self assertCenteredShelfIndex:3];
}

- (void)testSmartFolderHiddenMiddleVolumePreservesItsPageAndBothDirections
{
	[self enableSiblingKeys];
	NSString *last = [self copyBook:@"C.cbz"], *photo = [self addImage:@"Elsewhere/A1.png" width:620];
	NSString *middle = self.other;
	NSString *path = [self smartFolder:@"Unread" matching:@[self.book, photo, middle, last]];
	[self open:path expectedPages:4];
	for (NSNumber *down in @[@YES, @NO]) {
		[self.viewer goTo:2 array:nil];
		[self waitForShelf];
		[self navigate:NSCarriageReturnCharacter flags:0 path:middle count:3];
		[self.viewer goToLast];
		[self.viewer waitForInFlightLoad];
		COReadingSequence *reader = self.viewer.readingSequence;
		[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
		XCTAssertEqual(self.viewer.readingSequence, reader);
		XCTAssertEqual(self.viewer.nowPage, 3);
		XCTAssertEqualObjects(self.viewer.navigationRoute.volume, middle);
		XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[self.book, last]));
		COParentListing *parent = self.viewer.parentListing;
		XCTAssertTrue([parent prepareForOperation:nil]);
		XCTAssertEqualObjects(parent.paths[parent.selectedSlot], last);
		[self navigate:down.boolValue ? NSDownArrowFunctionKey : NSUpArrowFunctionKey flags:0
			path:down.boolValue ? last : self.book count:3];
		[self navigate:'q' flags:0 path:path count:3];
		[self filterSearch:nil];
		[self assertCenteredShelfIndex:down.boolValue ? 3 : 0];
	}
}

- (void)testSmartFolderHiddenChildCanReturnToAnEmptyParentAndRecover
{
	[self enableSiblingKeys];
	NSString *last = [self copyBook:@"C.cbz"], *middle = self.other;
	NSString *path = [self smartFolder:@"Unread" matching:@[self.book, middle, last]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self navigate:NSCarriageReturnCharacter flags:0 path:middle count:3];
	[self filterSearch:^BOOL(NSString *item) { return NO; }];
	COParentListing *parent = self.viewer.parentListing;
	XCTAssertTrue([parent prepareForOperation:nil]);
	XCTAssertEqualObjects(parent.paths, @[]);
	XCTAssertEqual(parent.selectedSlot, NSNotFound);
	XCTAssertEqual(self.siblings.submenu.numberOfItems, 0);
	[self navigate:'q' flags:0 path:path count:1];
	XCTAssertNil([self.viewer positionAtIndex:0]);
	XCTAssertEqualObjects(self.canvas.accessibilityLabel, NSLocalizedString(@"No matching items.", @""));
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, last);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"].firstObject[@"shelfItem"][@"temppath"], middle);
	[self filterSearch:nil];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, middle);
}

- (void)testSmartFolderChangesAndClearsUseTheOriginalSelectionUntilUserMoves
{
	[self enableSiblingKeys];
	NSString *third = [self copyBook:@"C.cbz"], *fourth = [self copyBook:@"D.cbz"];
	NSString *first = self.book, *middle = self.other;
	NSString *path = [self smartFolder:@"Unread" matching:@[first, middle, third, fourth]];
	[self open:path expectedPages:4];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.viewer addBookmark];
	NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
	COSearchFilter hide = ^BOOL(NSString *item) { return ![item isEqual:middle]; };
	[self filterSearch:hide];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, third);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	[self filterSearch:^BOOL(NSString *item) { return [item isEqual:first]; }];
	[self assertCenteredShelfIndex:0];
	[self filterSearch:hide];
	[self assertCenteredShelfIndex:1];
	[self.viewer addBookmark];
	NSArray *marks = [self.viewer searchFromBookSettings:path key:NULL][@"bookmarks"];
	XCTAssertEqualObjects([marks valueForKey:@"page"], (@[@"2", @"3"]));
	[self filterSearch:nil];
	[self assertCenteredShelfIndex:1];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self filterSearch:hide];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	[self filterSearch:nil];
	[self assertCenteredShelfIndex:3];
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], recent);
}

- (void)testSmartFolderFilteredShuffleNeverDrawsAnotherOrder
{
	[self enableSiblingKeys];
	NSString *third = [self copyBook:@"C.cbz"], *fourth = [self copyBook:@"D.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[self.book, self.other, third, fourth]];
	[self open:path expectedPages:4];
	[self.viewer arrangeReader:1 page:0];
	[self waitForShelf];
	NSArray *order = self.viewer.readingSequence.items;
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.viewer addBookmark];
	[self filterSearch:^BOOL(NSString *item) { return [item isEqual:order[2]] || [item isEqual:order[0]]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[order[0], order[2]]));
	[self assertCenteredShelfIndex:1];
	XCTAssertTrue(self.viewer.navigationRoute.shuffled);
	XCTAssertEqualObjects(self.viewer.navigationRoute.orderedItems, order);
	NSString *newBook = [self copyBook:@"E.cbz"];
	self.viewer.searchMatches = [order arrayByAddingObject:newBook];
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:2];
	XCTAssertEqualObjects(self.viewer.navigationRoute.orderedItems, [order arrayByAddingObject:newBook]);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[order[0], order[2]]));
	[self filterSearch:nil];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, [order arrayByAddingObject:newBook]);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
}

- (void)testSmartFolderFiltersAndSortsWhileReloadingUseTheLatestSelectionAndOneQuery
{
	[self enableSiblingKeys];
	NSString *a = self.book, *middle = self.other, *c = [self copyBook:@"C.cbz"], *d = [self copyBook:@"D.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[a, middle, c]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	self.viewer.searchMatches = @[a, middle, c, d];
	XCTestExpectation *started = [self expectationWithDescription:@"Query started"];
	dispatch_semaphore_t gate = dispatch_semaphore_create(0);
	self.viewer.beforeSearch = ^(NSOperation *operation) {
		[started fulfill];
		dispatch_semaphore_wait(gate, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
	};
	[self.viewer reloadSmartFolder:nil];
	[self waitForExpectationsWithTimeout:3 handler:nil];
	self.viewer.beforeSearch = ^(NSOperation *operation) { XCTFail(@"A second query was started"); };
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	[self assertCenteredShelfIndex:1];
	COSearchRoute *ascending = self.viewer.navigationRoute;
	[self.viewer arrangeReaderDescending:YES page:0];
	[self waitForShelf];
	XCTAssertFalse([self.viewer applySearchFilter:nil toRoute:ascending]);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[c, a]));
	[self assertCenteredShelfIndex:1];
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle] && ![item isEqual:a]; }];
	[self assertCenteredShelfIndex:0];
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	[self.viewer goTo:0 array:nil];
	[self waitForShelf];
	[self loadBook:^{ dispatch_semaphore_signal(gate); } expectedPages:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[d, c, a]));
	[self assertCenteredShelfIndex:1];
	[self filterSearch:nil];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[d, c, middle, a]));
	[self assertCenteredShelfIndex:1];
}

- (void)testSmartFolderFilterCannotRestoreAnAnchorOrMarkToAReplacedFile
{
	[self enableSiblingKeys];
	NSString *middle = self.other, *last = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[self.book, middle, last]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.viewer addBookmark];
	COReadingPosition *previous = [self.viewer positionAtIndex:1];
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	XCTAssertTrue([[NSData dataWithContentsOfFile:self.book] writeToFile:middle atomically:YES]);
	XCTAssertTrue(previous.displayedFileHasChanged);
	XCTAssertFalse([self.viewer openPosition:previous restorePage:1]);
	[self loadBook:^{ [self.viewer reloadSmartFolder:nil]; } expectedPages:2];
	[self filterSearch:nil];
	[self assertCenteredShelfIndex:2];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
}

- (void)testSmartFolderPhotoSelectionReturnsAfterTheLastPhotoIsHidden
{
	[self enableSiblingKeys];
	NSString *a = [self addImage:@"A/01.png" width:620], *b = [self addImage:@"B/02.png" width:621];
	NSString *c = [self addImage:@"C/03.png" width:622], *book = self.book;
	NSString *path = [self smartFolder:@"Images" matching:@[a, b, c, book]];
	[self open:path expectedPages:4];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:3];
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:b]; }];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, c);
	[self filterSearch:^BOOL(NSString *item) { return [item isEqual:book]; }];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self assertCenteredShelfIndex:0];
	[self filterSearch:^BOOL(NSString *item) { return NO; }];
	XCTAssertNil([self.viewer positionAtIndex:0]);
	[self filterSearch:nil];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, b);
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:b]; }];
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	[self filterSearch:nil];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, a);
}

- (void)testSmartFolderFilteredGridAndReaderKeepSeparateAnchors
{
	[self enableSiblingKeys];
	NSString *a = [self addImage:@"A/01.png" width:620], *b = [self addImage:@"B/02.png" width:621];
	NSString *c = [self addImage:@"C/03.png" width:622], *book = self.book;
	NSString *path = [self smartFolder:@"Images" matching:@[a, b, c, book]];
	[self open:path expectedPages:4];
	[self navigate:NSCarriageReturnCharacter flags:0 path:path count:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid displayExplorationAtPage:3 prepared:nil]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, c);
	[self fillBookmarks:grid action:^{
		XCTAssertTrue([self.viewer applySearchFilter:^BOOL(NSString *item) {
			return [item isEqual:b] || [item isEqual:book];
		} toRoute:self.viewer.navigationRoute]);
	}];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items, (@[b, book]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, book);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, b);
	[self fillBookmarks:grid action:^{ XCTAssertTrue([self.viewer applySearchFilter:nil toRoute:self.viewer.navigationRoute]); }];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, c);
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, a);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSmartFolderClosingWithNoVisibleItemsResumesOnlyTheConfirmedPosition
{
	[self enableSiblingKeys];
	NSString *last = [self copyBook:@"C.cbz"], *middle = self.other;
	NSString *path = [self smartFolder:@"Unread" matching:@[self.book, middle, last]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	[self assertCenteredShelfIndex:1];
	[self filterSearch:^BOOL(NSString *item) { return NO; }];
	[self closeBook];
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	XCTAssertEqual(history.count, 1U);
	NSDictionary *entry = history.firstObject;
	XCTAssertEqualObjects(entry[@"temppath"], path);
	XCTAssertEqualObjects(entry[@"shelfItem"][@"temppath"], middle);
	XCTAssertNil(entry[@"page"]);
	XCTAssertNil(entry[@"shelfItem"][@"page"]);
	XCTAssertNil(entry[@"filter"]);
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; }];
	XCTAssertFalse(self.viewer.navigationRoute.filtered);
	[self assertCenteredShelfIndex:1];
}

- (void)testSmartFolderHiddenCheckpointDoesNotOpenAnotherVolumeAndSurvivesClearing
{
	[self enableSiblingKeys];
	NSString *first = self.book, *middle = self.other, *last = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[first, middle, last]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self navigate:NSCarriageReturnCharacter flags:0 path:middle count:3];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self rememberHere];
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	[self navigate:'q' flags:0 path:path count:2];
	[self assertCenteredShelfIndex:1];
	[self switchback];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, path);
	[self filterSearch:nil];
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, middle);
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testSmartFolderEditingMarksWhileFilteredKeepsTheHiddenOriginal
{
	[self enableSiblingKeys];
	NSString *middle = self.other, *last = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[self.book, middle, last]];
	[self open:path];
	[self.viewer addBookmarkWithPage:2];
	[self.viewer addBookmarkWithPage:3];
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	NSButton *move = [NSButton new];
	[self.editor setValue:move forKey:@"openInSelfButton"];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		[marks selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
		XCTAssertFalse(move.enabled);
		[marks selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
		XCTAssertTrue(move.enabled);
		[marks.dataSource tableView:marks setObjectValue:@"Last" forTableColumn:marks.tableColumns.firstObject row:1];
		return YES;
	};
	[self.viewer editBookmark:nil];
	NSDictionary *settings = [self.viewer searchFromBookSettings:path key:NULL];
	NSArray *saved = settings[@"bookmarks"];
	XCTAssertEqualObjects(saved[0][@"shelfItem"][@"temppath"], middle);
	XCTAssertEqualObjects(saved[1][@"name"], @"Last");
	XCTAssertEqualObjects([saved valueForKey:@"page"], (@[@"2", @"3"]));
	self.viewer.opened = nil;
	self.viewer.beforeSearch = ^(NSOperation *operation) { XCTFail(@"A hidden bookmark re-ran the search"); };
	[self.viewer openBookAtPath:path bookmark:saved[0] settings:settings];
	XCTAssertNil([self.viewer valueForKey:@"searchOperation"]);
	[self.viewer openBookAtPath:path bookmark:saved[1] settings:settings];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, last);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	[self filterSearch:nil];
	[self assertCenteredShelfIndex:2];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 2U);
}

- (void)testSmartFolderReloadKeepsTheGridSelectionIndependentOfTheReader
{
	[self enableSiblingKeys];
	NSString *a = self.book, *b = self.other, *c = [self copyBook:@"C.cbz"], *extra = [self copyBook:@"00.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[a, b, c]];
	[self open:path];
	self.viewer.searchMatches = @[extra, a, b, c];
	dispatch_semaphore_t gate = dispatch_semaphore_create(0);
	self.viewer.beforeSearch = ^(NSOperation *operation) {
		dispatch_semaphore_wait(gate, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
	};
	[self.viewer reloadSmartFolder:nil];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid displayExplorationAtPage:2 prepared:nil]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, b);
	[self fillBookmarks:grid action:^{
		XCTAssertTrue([self.viewer applySearchFilter:^BOOL(NSString *item) { return ![item isEqual:b]; }
			toRoute:self.viewer.navigationRoute]);
	}];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, c);
	grid.filled = nil;
	[self loadBook:^{ dispatch_semaphore_signal(gate); }];
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[extra, a, c]));
	XCTAssertEqual(grid.gridPage, 3);
	[self fillBookmarks:grid action:^{ XCTAssertTrue([self.viewer applySearchFilter:nil toRoute:self.viewer.navigationRoute]); }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, b);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, a);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSmartFolderGridSortReprojectsTheHiddenChildAndKeepsTheVolumeOpen
{
	[self enableSiblingKeys];
	NSString *a = self.book, *b = self.other, *c = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[a, b, c]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self navigate:NSCarriageReturnCharacter flags:0 path:b count:3];
	COReadingSequence *reader = self.viewer.readingSequence;
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	__block NSUInteger checks = 0;
	[self filterSearch:^BOOL(NSString *item) { ++checks; return ![item isEqual:b]; }];
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:2];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, c);
	[self explore:grid action:^{ [self.viewer.displayActions selectSort:5]; } count:2];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, a);
	XCTAssertEqual(checks, 3U);
	[self explore:grid action:^{
		XCTAssertTrue([self.viewer applySearchFilter:^BOOL(NSString *item) { return NO; } toRoute:self.viewer.navigationRoute]);
	} count:0];
	XCTAssertNil(grid.selectedOpenPosition);
	XCTAssertEqualObjects(grid.status.stringValue, NSLocalizedString(@"No matching items.", @""));
	for (COThumbnailCell *cell in grid.grid.cells) XCTAssertNil(cell.image);
	[self explore:grid action:^{ XCTAssertTrue([self.viewer applySearchFilter:nil toRoute:self.viewer.navigationRoute]); } count:3];
	XCTAssertEqualObjects(grid.status.stringValue, @"1-3/3");
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, b);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items, (@[c, b, a]));
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertEqualObjects(self.viewer.navigationRoute.volume, b);
	[self navigate:NSDownArrowFunctionKey flags:0 path:a count:3];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSmartFolderFilteringCancelsLateVolumeNavigationAndPreservesTheNextChoice
{
	[self enableSiblingKeys];
	NSString *first = self.book, *middle = self.other, *last = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[first, middle, last]];
	[self open:path];
	[self navigate:NSCarriageReturnCharacter flags:0 path:first count:3];
	NSDictionary *pending = [self holdCompletionForKey:NSDownArrowFunctionKey];
	XCTAssertEqualObjects(pending[@"path"], middle);
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer openPageLoadDidFinish:pending];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, first);
	[self navigate:NSDownArrowFunctionKey flags:0 path:last count:3];
	[self navigate:'q' flags:0 path:path count:2];
	[self assertCenteredShelfIndex:1];
	[self.viewer.displayActions selectSort:0];
	[self assertCenteredShelfIndex:1];
	[self filterSearch:nil];
	[self assertCenteredShelfIndex:2];
}

- (void)testSmartFolderFailedReloadPreservesTheFilterAndTheHiddenAnchor
{
	[self enableSiblingKeys];
	NSString *middle = self.other, *last = [self copyBook:@"C.cbz"];
	NSString *path = [self smartFolder:@"Unread" matching:@[self.book, middle, last]];
	[self open:path];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self filterSearch:^BOOL(NSString *item) { return ![item isEqual:middle]; }];
	COSearchRoute *previous = self.viewer.navigationRoute;
	NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
	self.viewer.searchMatches = nil;
	[self expectationForPredicate:[NSPredicate predicateWithFormat:@"openingFailure != nil"] evaluatedWithObject:self.viewer handler:nil];
	[self.viewer reloadSmartFolder:nil];
	[self waitForExpectationsWithTimeout:5 handler:nil];
	XCTAssertNotNil(self.viewer.openingFailure);
	XCTAssertEqual(self.viewer.navigationRoute, previous);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], recent);
	[self assertCenteredShelfIndex:1];
	[self filterSearch:nil];
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, middle);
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
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:a count:2];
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

- (void)testShelfKeyboardOpensCenterInBothDirectionsRegardlessOfHover
{
	CoverCanvas *view = [[CoverCanvas alloc] initWithFrame:self.canvas.frame];
	self.canvas = view;
	[view setTarget:self.viewer];
	[self.viewer setValue:view forKey:@"imageView"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	for (int direction = 0; direction < 2; ++direction) {
		for (int hover = -1; hover <= 1; ++hover) {
			[self loadBook:^{ [self.viewer openBookAtPath:self.directory page:@0 last:NO]; } expectedPages:2];
			[self.viewer changeReaderMode:direction];
			XCTAssertTrue(self.viewer.isBookShelf);
			[self.viewer co_performSwitchSingle];
			XCTAssertFalse(self.viewer.hasSecondImage);
			view.hover = hover;
			[self navigate:hover == 0 ? NSEnterCharacter : (hover == 1 ? NSCarriageReturnCharacter : NSDownArrowFunctionKey)
				flags:hover == 0 ? NSEventModifierFlagNumericPad : (hover == 1 ? 0 : NSEventModifierFlagCommand)
				path:self.book count:3];
		}
	}
}

- (void)testMixedShelfDoubleClickOpensThePhotoAndMouseReturnsToIt
{
	NSString *photo = [self addImage:@"0.png" width:600];
	[self.viewer setValue:@[@{@"action":@70, @"button":@4, @"modifier":@0}] forKey:@"mouseArray"];
	[self open:self.directory];
	[self.viewer co_performSwitchSingle];
	XCTAssertFalse(self.viewer.hasSecondImage);
	NSRect center = [self.canvas shelfRectForSlot:COShelfCenter];
	NSPoint hit = NSMakePoint(NSMidX(center), NSMidY(center));
	[self clickAt:hit count:1];
	[self loadBook:^{ [self clickAt:hit count:2]; } expectedPages:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	[self loadBook:^{ XCTAssertTrue([self.viewer getMouseAction:4 mod:0 mode:0 left:NO]); }];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects([self.viewer positionAtIndex:self.viewer.co_firstImagePageIndex].item, photo);
}

- (void)testReturningFromAnUppercasePhotoKeepsTheFileInItsFolderAndGrid
{
	NSString *path = [self addImage:@"Photos/旅行 01.PNG" width:615];
	[self openPhoto:path expectedPages:1];
	[self loadBook:^{ XCTAssertTrue([self.viewer openParentFolder]); } expectedPages:1];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, path);
	XCTAssertEqual([self.viewer shelfCoverAtIndex:0].size.width, 615);
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb showThumbnail:1];
	XCTAssertEqualObjects(thumb.cell.position.item, path);
	XCTAssertEqualObjects(thumb.cell.position.originalForFileAction.path, path);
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

- (void)testNestedArchiveRestoresOuterPageWithCommandUpAndCustomDelete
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
	for (NSNumber *useCustomDelete in @[@NO, @YES]) {
		[self.viewer goTo:1 array:nil];
		[self loadBook:^{ [self.viewer keyAction:[self navigationKey:NSCarriageReturnCharacter flags:0]]; }];
		NSString *inner = [self.viewer valueForKey:@"currentBookPath"];
		XCTAssertEqualObjects(inner.lastPathComponent, @"A.zip");
		XCTAssertTrue([NSFileManager.defaultManager fileExistsAtPath:inner]);
		COImageLoader *nested = self.viewer.readingSequence.loader;
		XCTAssertFalse([nested allowsPersistentPreviewForItem:nested.pathArray.firstObject]);
		XCTAssertEqualObjects([self.viewer positionAtIndex:0].originalPath, outer);
		COOriginalFile *file = [self.viewer displayedPositionAtIndex:0].originalForFileAction;
		XCTAssertEqualObjects(file.path, outer);
		XCTAssertTrue(file.isUnchanged);
		XCTAssertEqualObjects(self.viewer.parentBookName, @"outer.zip");
		COParentListing *peek = self.viewer.parentListing;
		XCTAssertTrue([peek prepareForOperation:[NSBlockOperation new]]);
		XCTAssertEqualObjects(peek.parentPath, outer);
		XCTAssertEqual(peek.selectedSlot, 1U);
		XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], inner);
		if (useCustomDelete.boolValue) {
			NSDictionary *custom = @{@"key":@"\177", @"modifier":@0, @"action":@(COViewerParentFolder)};
			[self.viewer setValue:[[PreferenceController defaultKeyArray] arrayByAddingObject:custom] forKey:@"keyArray"];
			[self navigate:NSDeleteCharacter flags:0 path:outer count:3];
		} else {
			[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:outer count:3];
		}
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

- (void)testNestedArchiveOpensFromTheBrowsedGridAndReturnsToThatPosition
{
	[self enableSiblingKeys];
	NSString *outer = [self.directory stringByAppendingPathComponent:@"outer.zip"];
	NSTask *zip = [NSTask new];
	zip.launchPath = @"/usr/bin/zip";
	zip.arguments = @[@"-qj", outer, self.book, self.other];
	[zip launch];
	[zip waitUntilExit];
	XCTAssertEqual(zip.terminationStatus, 0);
	[self open:outer expectedPages:6];
	for (NSEvent *event in @[[self navigationKey:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand],
			[self navigationKey:'e' flags:0], [self navigationKey:NSCarriageReturnCharacter flags:0]]) {
		[self.viewer goToFirst];
		[self.viewer waitForInFlightLoad];
		ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:3];
		[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
		XCTAssertEqual(thumb.gridPage, 4);
		XCTAssertEqual(self.viewer.nowPage, 1);
		NSString *inner = [self.viewer positionAtIndex:3].openPath.lastPathComponent;
		XCTAssertNotEqualObjects([self.viewer positionAtIndex:0].openPath.lastPathComponent, inner);
		XCTAssertTrue([thumb canPerformGridAction:COViewerOpenSelectedItem]);
		thumb.filled = nil;
		if (![thumb canPerformGridAction:COViewerOpenSelectedItem]) break;
		[self explore:thumb action:^{ [thumb action:event]; } count:3];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root.lastPathComponent, inner);
		XCTAssertTrue(thumb.isVisible);
		[self explore:thumb action:^{ [thumb action:[self navigationKey:'q' flags:0]]; } count:6];
		XCTAssertEqualObjects(self.viewer.readingSequence.root, outer);
		XCTAssertEqual(self.viewer.nowPage, 1);
		XCTAssertEqual(thumb.gridPage, 4);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
	[self.viewer setValue:nil forKey:@"thumController"];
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
		[self explore:thumb action:^{ [thumb action:[self navigationKey:NSDownArrowFunctionKey flags:flags.unsignedIntegerValue]]; } count:3];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, self.other);
		[self explore:thumb action:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:flags.unsignedIntegerValue]]; } count:3];
		XCTAssertEqual(self.viewer.displayContext.readingSequence, self.viewer.readingSequence);
	}
	[self.viewer setValue:nil forKey:@"openSameFolderMenuItem"];
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand]]; } count:2];
	XCTAssertTrue(thumb.isVisible);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, self.directory);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand]]; } count:3];
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand]]; } count:2];
	XCTAssertTrue(thumb.isVisible);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, self.directory);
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

// Archive fixtures and image-folder books use the same PNGs.
- (NSString *)imageBookWithWidths:(NSArray<NSNumber *> *)widths
{
	NSString *folder = [self imageFolderWithWidths:widths];
	NSString *path = [self.directory stringByAppendingPathComponent:@"2.cbz"];
	NSTask *zip = [NSTask new];
	zip.launchPath = @"/usr/bin/zip";
	zip.currentDirectoryPath = folder;
	zip.arguments = [@[@"-qj", path] arrayByAddingObjectsFromArray:
		[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil]];
	[zip launch];
	[zip waitUntilExit];
	XCTAssertEqual(zip.terminationStatus, 0);
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:folder error:nil]);
	return path;
}

- (void)testLastUsedDateDuringArchiveOpenKeepsTheFirstPageReadable
{
	NSString *path = [self imageBookWithWidths:@[@600, @610]];
	COImageLoader *book = [[RecentlyOpenedArchive alloc] initWithPath:path readSubFolder:NO controller:nil];
	XCTAssertNil(book.loadError);
	XCTAssertEqual(book.loadState, COImageLoadReady);
	XCTAssertEqual([book itemAtIndex:0 allowPlaceholder:NO].size.width, 600);
}

- (void)testLastUsedDateAfterArchiveOpenKeepsUnreadPagesAvailable
{
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	NSString *path = [self imageBookWithWidths:@[@600, @610, @620, @630, @640, @650]];
	[self open:path expectedPages:6];
	XCTAssertEqual(COSetLastUsedDate(path), 0);
	[self.viewer goTo:4 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual([(NSImage *)self.viewer.image1 size].width, 640);
}

- (void)testSameSizeRewriteWithRestoredModificationTimeInvalidatesArchive
{
	NSString *path = [self imageBookWithWidths:@[@600, @610]];
	COImageLoader *book = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	XCTAssertEqual(book.loadState, COImageLoadReady);
	struct stat before, after;
	if (stat(path.fileSystemRepresentation, &before)) { XCTFail(@"stat failed"); return; }
	struct timespec times[] = {before.st_atimespec, before.st_mtimespec};
	NSFileHandle *writer = [NSFileHandle fileHandleForWritingAtPath:path];
	XCTAssertNotNil(writer);
	[writer writeData:[@"XX" dataUsingEncoding:NSUTF8StringEncoding]];
	[writer closeFile];
	XCTAssertEqual(utimensat(AT_FDCWD, path.fileSystemRepresentation, times, 0), 0);
	if (stat(path.fileSystemRepresentation, &after)) { XCTFail(@"stat failed"); return; }
	XCTAssertEqual(before.st_ino, after.st_ino);
	XCTAssertEqual(before.st_size, after.st_size);
	XCTAssertEqual(before.st_mtimespec.tv_sec, after.st_mtimespec.tv_sec);
	XCTAssertEqual(before.st_mtimespec.tv_nsec, after.st_mtimespec.tv_nsec);
	XCTAssertNotEqualObjects(book.documentVersion, COFileVersion(path));
	XCTAssertNil([book itemAtIndex:0 allowPlaceholder:NO]);
}

- (void)openPhoto:(NSString *)path expectedPages:(int)count
{
	[self loadBook:^{ [self.viewer openBookAtPath:path page:nil last:NO]; } expectedPages:count];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertTrue(self.viewer.readingSequence.loader.supportsSpreads);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, path);
}

- (void)openRecursivePhotos:(NSString *)path expectedPages:(int)count
{
	[self loadBook:^{
		[self.viewer openBookAtPath:path bookmark:nil settings:@{@"photoSequence":@YES, @"directoryRecursive":@YES}];
	} expectedPages:count];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, path);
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

- (NSMenuItem *)siblingItemForPath:(NSString *)path
{
	NSMenu *menu = self.siblings.submenu;
	if (!menu) self.siblings.submenu = menu = [NSMenu new];
	for (NSMenuItem *item in menu.itemArray)
		if ([item.representedObject isEqual:path]) return item;
	// Simulate an item that was still present when the menu was populated.
	NSMenuItem *item = [menu addItemWithTitle:path.lastPathComponent action:@selector(openFromSameDir:) keyEquivalent:@""];
	item.target = self.viewer;
	item.representedObject = path;
	return item;
}

- (NSDictionary *)historyFor:(NSString *)path page:(int)page
{
	return @{@"temppath": path, @"alias": [self.viewer aliasDataFromPath:path], @"page": @(page)};
}

- (void)testCancellingDuringTheResumePromptLeavesThePreviousBookAndRecordsIntact
{
	[self open:self.book];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	[self.preferences setObject:@[[self historyFor:self.other page:2]] forKey:@"LastPages"];
	NSDictionary *before = [self.preferences persistentDomainForName:self.suite];
	COReadingSequence *displayed = self.viewer.readingSequence;
	NSImage *image = self.canvas.image;
	__weak ReadingPositionViewer *viewer = self.viewer;
	self.viewer.duringResume = ^{
		XCTAssertEqual(viewer.readingSequence, displayed);
		XCTAssertTrue(viewer.isOpeningBook);
		[viewer cancelPendingNavigation];
	};
	[self loadBook:^{ [self.viewer openBookAtPath:self.other page:nil last:NO]; }];
	XCTAssertEqual(self.viewer.resumePrompts, 1);
	XCTAssertEqual(self.viewer.readingSequence, displayed);
	XCTAssertEqual(self.canvas.image, image);
	XCTAssertFalse(self.viewer.isOpeningBook);
	for (NSString *key in @[@"LastPages", @"RecentItems", @"BookSettings"])
		XCTAssertEqualObjects([self.preferences objectForKey:key] ?: @[], before[key] ?: @[], @"%@", key);
}

- (void)testReopeningUsesUnsavedProgressButCommitsItOnlyAfterConfirmation
{
	[self open:self.book];
	[self.viewer co_performSwitchSingle];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	NSDictionary *before = [self.preferences persistentDomainForName:self.suite];
	COReadingSequence *old = self.viewer.readingSequence;
	__weak ReadingPositionViewer *viewer = self.viewer;
	self.viewer.duringResume = ^{ [viewer cancelPendingNavigation]; };
	[self open:self.book];
	XCTAssertEqual(self.viewer.resumePrompts, 1);
	XCTAssertEqual(self.viewer.readingSequence, old);
	for (NSString *key in @[@"LastPages", @"RecentItems", @"BookSettings"])
		XCTAssertEqualObjects([self.preferences objectForKey:key] ?: @[], before[key] ?: @[], @"%@", key);
	self.viewer.duringResume = nil;
	[self open:self.book];
	XCTAssertEqual(self.viewer.resumePrompts, 2);
	XCTAssertNotEqual(self.viewer.readingSequence, old);
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqualObjects([self.viewer searchFromBookSettings:self.book key:NULL][@"marks"], (@[@"1"]));
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testReplacingTheBookDuringTheResumePromptRejectsThePreparedOpen
{
	[self open:self.book];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	[self.preferences setObject:@[[self historyFor:self.other page:2]] forKey:@"LastPages"];
	COReadingSequence *displayed = self.viewer.readingSequence;
	NSString *source = self.book, *target = self.other;
	self.viewer.duringResume = ^{
		NSFileManager *manager = NSFileManager.defaultManager;
		XCTAssertTrue([manager moveItemAtPath:target toPath:[target stringByAppendingString:@".old"] error:nil]);
		XCTAssertTrue([manager copyItemAtPath:source toPath:target error:nil]);
	};
	[self loadBook:^{ [self.viewer openBookAtPath:self.other page:nil last:NO]; }];
	XCTAssertEqual(self.viewer.resumePrompts, 1);
	XCTAssertEqual(self.viewer.readingSequence, displayed);
	XCTAssertFalse(self.viewer.isOpeningBook);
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
	NSString *middle = [self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600, @600]];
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
	[self.viewer applyReaderSort:0 descending:YES page:0];
	[self closeBook];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:middle index:NULL][@"page"], @0);
}

- (void)testChangingCoverPairingStartsNewReadingPosition
{
	NSString *middle = [self visitSavedCoverRemembering:YES];
	[self.viewer co_performSwitchSingle];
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

- (void)testFirstPageLoopBypassesResumeAtBothEndsAndKeepsTheSavedPosition
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	for (NSNumber *mode in @[@1, @0, @2]) {
		[self.viewer setValue:mode forKey:@"goToLastPageMode"];
		[self open:self.book];
		self.viewer.resumePrompts = 0;
		[self.preferences setObject:@[[self historyFor:self.other page:2]] forKey:@"RecentItems"];
		[self.viewer goToLast];
		[self loadBook:^{ [self.viewer imageDisplay]; }];
		XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
		XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 0);
		XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @2);
		[self.viewer goToFirst];
		[self loadBook:^{ [self.viewer prevPage]; }];
		XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
		XCTAssertEqual(self.viewer.restorePageForCurrentDisplay, 0);
		XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @2);
		XCTAssertEqualObjects([self.viewer searchFromRecentItems:self.other index:NULL][@"page"], @2);
		XCTAssertEqual(self.viewer.resumePrompts, 0);
	}
}

- (void)testContinuousLoopResumesForwardAndOpensTheEndBackward
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	[self open:self.book];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	[self.preferences setObject:@[[self historyFor:self.other page:1]] forKey:@"RecentItems"];
	[self.viewer goToLast];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:self.other count:3];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer goToFirst];
	[self navigate:NSRightArrowFunctionKey flags:0 path:self.book count:3];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqual(self.viewer.resumePrompts, 1);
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
	[self.viewer changeReaderMode:1];
	[self.viewer co_performSwitchSingle];
	[self closeBook];
	[self open:self.other];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertFalse(self.viewer.readFromLeft);
	[self open:self.book];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertTrue(self.viewer.readFromLeft);
}

- (void)testOneReadingDefaultAppliesToFolderBookAndImagesUnlessOverridden
{
	NSString *folder = [self imageFolderWithWidths:@[@601, @602, @603]];
	NSString *photo = [folder stringByAppendingPathComponent:@"1.png"];
	COSaveReadingDefaults(self.preferences, (COReadingSettings){0, 0, YES});
	[self open:folder];
	XCTAssertFalse(self.viewer.readFromLeft);
	XCTAssertEqualObjects(self.viewer.readingSequence.items.firstObject.lastPathComponent, @"3.png");
	[self.viewer changeReaderMode:1];
	[self.viewer arrangeReaderDescending:NO page:0];

	[self openPhoto:photo expectedPages:3];
	XCTAssertEqual(self.viewer.readMode, 0);
	XCTAssertTrue(self.viewer.sortDescending);
	[self open:self.book];
	XCTAssertEqual(self.viewer.readMode, 0);
	XCTAssertTrue(self.viewer.sortDescending);

	[self open:folder];
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertFalse(self.viewer.sortDescending);
	[self.viewer goTo:0 array:nil];
	[self.viewer deleteSettings:nil];
	XCTAssertFalse(self.viewer.readFromLeft);
	XCTAssertTrue(self.viewer.sortDescending);
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqualObjects(self.viewer.readingSequence.items[self.viewer.nowPage - 1], photo);

	COSaveReadingDefaults(self.preferences, (COReadingSettings){3, 0, NO});
	[self openPhoto:photo expectedPages:3];
	XCTAssertEqual(self.viewer.readMode, 3);
	XCTAssertFalse(self.viewer.sortDescending);
	[self.viewer changeReaderMode:0];
	[self.viewer arrangeReaderDescending:YES page:0];
	[self open:self.book];
	XCTAssertEqual(self.viewer.readMode, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertFalse(self.viewer.sortDescending);
	[self open:folder];
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertFalse(self.viewer.sortDescending);
	[self openPhoto:photo expectedPages:3];
	XCTAssertEqual(self.viewer.readMode, 0);
	XCTAssertTrue(self.viewer.sortDescending);
	[self.viewer deleteSettings:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.readMode, 3);
	XCTAssertFalse(self.viewer.sortDescending);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
}

- (void)testMenusUseTheCurrentUnitAndCheckExactlyOneDirectionAfterReset
{
	NSMenu *directions = [[(id)NSApp.delegate valueForKey:@"readingDirectionMenu"] copy];
	NSMenu *sorts = [[(id)NSApp.delegate valueForKey:@"readingSortMenu"] copy];
	[self.viewer setValue:directions forKey:@"readingDirectionMenu"];
	[self.viewer setValue:sorts forKey:@"readingSortMenu"];
	NSString *folder = [self imageFolderWithWidths:@[@601, @602, @603]];
	NSArray *titles = @[
		@[@"Next Item", @"Go to Item…", @"Show Item Number", @"Reverse Layout Direction"],
		@[@"Next Page", @"Go to Page…", @"Show Page Number", @"Cycle Reading Mode"],
		@[@"Next Page", @"Go to Page…", @"Show Page Number", @"Cycle Reading Mode"]
	];
	NSArray *tags = @[@0, @21, @12, @19];
	[self.viewer setValue:@NO forKey:@"numberSwitch"];
	COSaveReadingDefaults(self.preferences, (COReadingSettings){1, 2, YES});
	for (NSUInteger i = 0; i < titles.count; ++i) {
		if (i == 0) [self open:folder];
		if (i == 1) [self open:self.book];
		if (i == 2) [self openPhoto:[folder stringByAppendingPathComponent:@"1.png"] expectedPages:3];
		[self.viewer changeReaderMode:0];
		[self.viewer deleteSettings:nil];
		[self.viewer waitForInFlightLoad];
		VisibleReadingWindow *window = [VisibleReadingWindow new];
		[self.viewer setValue:window forKey:@"window"];
		NSInteger checked = 0, visible = 0;
		for (NSMenuItem *item in directions.itemArray) {
			if (![self.viewer validateMenuItem:item]) continue;
			++visible;
			if (item.state == NSControlStateValueOn) {
				++checked;
				XCTAssertEqual(item.tag, 1);
			}
		}
		XCTAssertEqual(visible, i == 0 ? 2 : 4);
		XCTAssertEqual(checked, 1);
		XCTAssertEqual([sorts itemWithTag:2].hidden, i == 1);
		XCTAssertEqualObjects([sorts itemWithTag:4].title, i == 1 ?
			NSLocalizedString(@"Page Order (Ascending)", @"") : NSLocalizedString(@"Ascending", @""));
		XCTAssertEqual(self.viewer.sortMode, i == 1 ? 0 : 2);
		XCTAssertTrue(self.viewer.sortDescending);
		for (NSUInteger j = 0; j < tags.count; ++j) {
			NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
			item.tag = [tags[j] integerValue];
			[self.viewer validateMenuItem:item];
			XCTAssertEqualObjects(item.title, NSLocalizedString(titles[i][j], @""));
		}
		[self.viewer setValue:nil forKey:@"window"];
	}
}

- (void)testChangingTheSharedOrderWhileShuffledOnlyChangesTheReturnOrder
{
	NSString *folder = [self imageFolderWithWidths:@[@601, @602, @603]];
	[self open:folder];
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self.viewer changeSortModeMenu:shuffle];
	NSArray *randomOrder = [self.viewer.readingSequence.items copy];
	NSString *selected = randomOrder[self.viewer.nowPage - 1];
	COSaveReadingDefaults(self.preferences, (COReadingSettings){1, 3, YES});
	[self.viewer applyReadingDefaultsResettingOverrides:NO];
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqual(self.viewer.unshuffledSortMode, 3);
	XCTAssertEqualObjects(randomOrder, self.viewer.readingSequence.items);
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqual(self.viewer.sortMode, 3);
	XCTAssertTrue(self.viewer.sortDescending);
	XCTAssertEqualObjects(self.viewer.readingSequence.items[self.viewer.nowPage - 1], selected);
	XCTAssertNil([self.viewer valueForKey:@"currentBookSetting"][@"sortMode"]);
}

- (void)testTemporaryShuffleAndLegacyDefaultsAgreeOnOpenAndReset
{
	[self.preferences setInteger:1 forKey:@"SortMode"];
	[self.preferences setInteger:1 forKey:@"ReadMode"];
	[self.preferences setBool:YES forKey:@"SortDescending"];
	NSString *folder = [self imageFolderWithWidths:@[@601, @602, @603]];
	[self open:folder];
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertTrue(self.viewer.sortDescending);
	XCTAssertTrue(self.viewer.readFromLeft);
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqual(self.viewer.sortMode, 1);
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertNil([self.viewer valueForKey:@"currentBookSetting"][@"sortMode"]);
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqual(self.viewer.sortMode, 1);
	NSMenuItem *byDate = [NSMenuItem new];
	byDate.tag = 2;
	[self.viewer changeSortModeMenu:byDate];
	XCTAssertEqual(self.viewer.sortMode, 2);
	[self.viewer arrangeReader:1 page:0];
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqual(self.viewer.sortMode, 2);
	[self.viewer changeSortModeMenu:shuffle];
	NSArray *order = self.viewer.readingSequence.items;
	[self open:self.book];
	[self open:folder];
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	XCTAssertEqual(self.viewer.unshuffledSortMode, 2);
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqual(self.viewer.sortMode, 2);
	[self.viewer changeSortModeMenu:shuffle];
	[self.viewer deleteSettings:nil];
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertTrue(self.viewer.sortDescending);
	[self open:folder];
	XCTAssertEqual(self.viewer.sortMode, 0);
	[self openPhoto:[folder stringByAppendingPathComponent:@"3.png"] expectedPages:3];
	[self.viewer deleteSettings:nil];
	XCTAssertEqual(self.viewer.readMode, 1);
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertTrue(self.viewer.sortDescending);
}

- (void)testMenuSortAndResetKeepTheReaderAndGridOnTheirOwnItems
{
	NSString *path = [self shelfWithBooks:6];
	[self open:path expectedPages:6];
	[self.viewer goTo:1 array:nil];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb.grid renewRows:1 columns:3];
	thumb.showFullGrid = YES;
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self fillBookmarks:thumb action:^{ [thumb showThumbnail:5]; }];
	NSString *reader = self.viewer.readingSequence.items[1];
	NSString *grid = self.viewer.readingSequence.items[4];
	NSMenuItem *sort = [NSMenuItem new];
	sort.tag = 5;
	for (int i = 0; i < 2; ++i) {
		[self fillBookmarks:thumb action:^{
			if (i == 0) [self.viewer changeSortModeMenu:sort];
			else [self.viewer deleteSettings:nil];
		}];
		XCTAssertEqualObjects(self.viewer.readingSequence.items[self.viewer.nowPage - 1], reader);
		XCTAssertEqualObjects(self.viewer.readingSequence.items[thumb.gridPage - 1], grid);
		XCTAssertEqual(thumb.grid.cells.count, 3U);
		for (COThumbnailCell *cell in thumb.grid.cells)
			XCTAssertTrue([cell.position belongsTo:self.viewer.readingSequence]);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)chooseOrder:(int)mode inGrid:(ReadingThumbnails *)thumb
{
	NSMenu *menu = thumb.orderMenu.menu;
	[menu update];
	NSMenuItem *item = [menu itemWithTag:mode];
	XCTAssertTrue(item.enabled && !item.hidden);
	XCTAssertEqual(item.action, @selector(sort:));
	[self fillBookmarks:thumb action:^{ [menu performActionForItemAtIndex:[menu indexOfItem:item]]; }];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(thumb.orderMenu.selectedTag, self.viewer.sortMode);
}

- (void)testThumbnailShuffleSharesTheReaderOrderAndKeepsBothSelections
{
	[self open:[self shelfWithBooks:8] expectedPages:8];
	[self.viewer applyReaderSort:3 descending:YES page:0];
	[self.viewer goTo:1 array:nil];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:3];
	[thumb installSortControls];
	[self fillBookmarks:thumb action:^{ [thumb showThumbnail:6]; }];
	NSArray *original = self.viewer.readingSequence.items;
	XCTAssertEqual(thumb.orderMenu.selectedTag, 3);
	XCTAssertEqualObjects([thumb.orderMenu.menu itemWithTag:1].title, NSLocalizedString(@"Shuffle", @""));
	[self chooseOrder:1 inGrid:thumb];
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertTrue(thumb.orderMenu.enabled);
	XCTAssertFalse(thumb.descending.enabled);
	XCTAssertEqualObjects(self.viewer.readingSequence.items[self.viewer.co_firstImagePageIndex], original[1]);
	XCTAssertEqualObjects(self.viewer.readingSequence.items[thumb.gridPage - 1], original[5]);
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookSetting"][@"sortMode"], @3);
	[self chooseOrder:1 inGrid:thumb];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, original);
	XCTAssertTrue(thumb.descending.enabled);
	XCTAssertEqual(thumb.descending.state, NSControlStateValueOn);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertEqual(thumb.gridPage, 6);
	[self chooseOrder:1 inGrid:thumb];
	[self chooseOrder:2 inGrid:thumb];
	XCTAssertEqual(self.viewer.sortMode, 2);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testThumbnailShuffleForBooksHidesDateChoicesAndReflectsMenuChanges
{
	[self open:self.book];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:3];
	[thumb installSortControls];
	[self fillBookmarks:thumb action:^{ [thumb refreshReadingSettings]; }];
	XCTAssertTrue(thumb.orderMenu.enabled);
	XCTAssertEqualObjects(thumb.orderMenu.title, NSLocalizedString(@"Page Order", @""));
	XCTAssertTrue([thumb.orderMenu.menu itemWithTag:2].hidden);
	XCTAssertTrue([thumb.orderMenu.menu itemWithTag:3].hidden);
	[self chooseOrder:1 inGrid:thumb];
	XCTAssertEqual(self.viewer.sortMode, 1);
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self fillBookmarks:thumb action:^{ [self.viewer changeSortModeMenu:shuffle]; }];
	XCTAssertEqual(thumb.orderMenu.selectedTag, 0);
	XCTAssertTrue(thumb.descending.enabled);
	XCTAssertNil([self.viewer valueForKey:@"currentBookSetting"][@"sortMode"]);
	[self.viewer setValue:nil forKey:@"thumController"];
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

- (void)testFirstBookmarkAfterRemovingTheLastReadingOverrideIsSavedImmediately
{
	[self open:self.book];
	[self.viewer changeReaderMode:1];
	[self closeBook];
	[self open:self.book];
	XCTAssertTrue(self.viewer.readFromLeft);
	[self.viewer deleteSettings:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertNil([self.viewer searchFromBookSettings:self.book key:NULL]);
	[self.viewer addBookmarkWithPage:1];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertEqual([[self.viewer searchFromBookSettings:self.book key:NULL][@"bookmarks"] count], 1U);
}

- (void)testResetPreservesBookmarksAndFollowsLaterDefaults
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self.viewer changeReaderMode:1];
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
	[self.viewer changeReaderMode:1];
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

- (void)renameOnlyBookmarkInEditor:(NSString *)name
{
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.selectedRow, -1);
		XCTAssertEqual(books.numberOfRows, 1);
		[books selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
		XCTAssertEqual(marks.numberOfRows, 1);
		[marks.dataSource tableView:marks setObjectValue:name forTableColumn:marks.tableColumns.firstObject row:0];
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	NSArray *saved = [self.preferences dictionaryForKey:@"BookSettings"][@"A.zip"][@"bookmarks"];
	XCTAssertEqualObjects(saved.firstObject[@"name"], name);
}

- (void)testEditorSavesBookmarksWithoutACurrentSettingsRecord
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self closeBook];
	XCTAssertNil(self.viewer.readingSequence);
	[self renameOnlyBookmarkInEditor:@"closed"];
	[self open:self.other];
	XCTAssertNil([self.viewer searchFromBookSettings:self.other key:NULL]);
	[self renameOnlyBookmarkInEditor:@"other book open"];
	[self open:self.book];
	XCTAssertEqualObjects(self.viewer.bookmarkArray.firstObject[@"name"], @"other book open");
}

- (void)testEditorCommitsOnlyEditedBookmarksAgainstLatestSettings
{
	[self open:self.book];
	[self.viewer addBookmark];
	[self open:self.other];
	[self.viewer changeReaderMode:1];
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

- (void)testEditorRejectsAnOlderEditToTheSameListAndAdoptsTheLatestName
{
	[self open:self.book];
	[self.viewer addBookmark];
	NSUserDefaults *preferences = self.preferences;
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		[marks.dataSource tableView:marks setObjectValue:@"older" forTableColumn:marks.tableColumns.firstObject row:0];
		NSMutableDictionary *current = [[preferences dictionaryForKey:@"BookSettings"][@"A.zip"] mutableCopy];
		current[@"bookmarks"] = @[@{@"page": @"1", @"name": @"latest"}];
		[preferences setObject:@{@"A.zip": current} forKey:@"BookSettings"];
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertEqualObjects(self.viewer.bookmarkArray.firstObject[@"name"], @"latest");
	XCTAssertFalse(self.viewer.bookmarkUndoManager.canUndo);
	[self closeBook];
	XCTAssertEqualObjects([preferences dictionaryForKey:@"BookSettings"][@"A.zip"][@"bookmarks"][0][@"name"], @"latest");
}

// Exercise the table classes and menu connections from the nib with an isolated draft.
- (void)installBookmarkContextMenus
{
	BookmarkController *native = [(id)NSApp.delegate valueForKey:@"bookmarkController"];
	NSTableView *books = [native valueForKey:@"allBookNameTableView"];
	NSTableView *marks = [native valueForKey:@"allBookmarkTableView"];
	self.books = [[books class] new];
	self.marks = [[marks class] new];
	self.marks.allowsMultipleSelection = marks.allowsMultipleSelection;
	[self.books addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"folder"]];
	[self.marks addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"name"]];
	[self.editor setValue:self.books forKey:@"allBookNameTableView"];
	[self.editor setValue:self.marks forKey:@"allBookmarkTableView"];
	self.books.menu = [books.menu copy];
	NSMenu *markMenu = [[native valueForKey:@"contextMenuItem"] copy];
	for (NSMenu *menu in @[self.books.menu, markMenu]) {
		for (NSMenuItem *item in menu.itemArray) {
			if (!item.action) continue;
			XCTAssertEqual(item.target, native);
			item.target = self.editor;
		}
	}
	[self.editor setValue:markMenu forKey:@"contextMenuItem"];
}

- (NSMenu *)contextMenuInTable:(NSTableView *)table row:(NSInteger)row
{
	return [self contextMenuInTable:table row:row controlClick:NO];
}

- (NSMenu *)contextMenuInTable:(NSTableView *)table row:(NSInteger)row controlClick:(BOOL)control
{
	NSWindow *host = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 360, 220)
		styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
	host.releasedWhenClosed = NO;
	host.contentView = table;
	NSPoint point = NSMakePoint(30, row < 0 ? 200 : NSMidY([table rectOfRow:row]));
	XCTAssertEqual([table rowAtPoint:point], row);
	NSEvent *event = [NSEvent mouseEventWithType:control ? NSEventTypeLeftMouseDown : NSEventTypeRightMouseDown
		location:[table convertPoint:point toView:nil] modifierFlags:control ? NSEventModifierFlagControl : 0
		timestamp:1 windowNumber:host.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
	NSMenu *menu = [table menuForEvent:event];
	[menu update];
	host.contentView = nil;
	[host close];
	return menu;
}

- (void)exerciseBookmarkMenu:(BOOL (^)(BookmarkController *, NSTableView *, NSTableView *))interaction
{
	self.editor.interaction = interaction;
	@try {
		[self.viewer editBookmark:nil];
	} @finally {
		self.editor.interaction = nil;
		self.editor.confirmUnregister = nil;
	}
}

- (void)testBookmarkMenuActsOnTheClickedRowAndRejectsStaleRows
{
	[self installBookmarkContextMenus];
	[self open:self.book];
	for (int page = 1; page <= 3; ++page) [self.viewer addBookmarkWithPage:page];
	[self exerciseBookmarkMenu:^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		[marks selectRowIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)] byExtendingSelection:NO];
		XCTAssertNil([self contextMenuInTable:marks row:-1]);
		NSMenuItem *earlier = COTestMenuItem([self contextMenuInTable:marks row:0], editor, @selector(deleteRow:));
		XCTAssertTrue([editor validateMenuItem:earlier]);
		NSMenu *menu = [self contextMenuInTable:marks row:2];
		NSMenuItem *item = COTestMenuItem(menu, editor, @selector(deleteRow:));
		XCTAssertTrue(item.enabled);
		item.title = @"A changed translation";
		XCTAssertTrue([editor validateMenuItem:item]);
		if (item) [menu performActionForItemAtIndex:[menu indexOfItem:item]];
		XCTAssertEqual(marks.numberOfRows, 2);
		XCTAssertEqualObjects(marks.selectedRowIndexes, [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)]);
		XCTAssertFalse([editor validateMenuItem:earlier]);
		[editor deleteRow:earlier];
		return YES;
	}];
	XCTAssertEqualObjects([self.viewer.bookmarkArray valueForKey:@"page"], (@[@"1", @"2"]));
}

- (void)testBookmarkMenuPreservesTheClickedSelectionAndDeleteUsesTheLiveSelection
{
	[self installBookmarkContextMenus];
	[self open:self.book];
	for (int page = 1; page <= 3; ++page) [self.viewer addBookmarkWithPage:page];
	[self exerciseBookmarkMenu:^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		[marks selectRowIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 2)] byExtendingSelection:NO];
		NSMenuItem *item = COTestMenuItem([self contextMenuInTable:marks row:1], editor, @selector(deleteRow:));
		NSString *title = [NSString localizedStringWithFormat:NSLocalizedString(@"Delete %ld Bookmarks", @""), 2L];
		XCTAssertEqualObjects(item.title, title);
		[marks deselectAll:nil];
		XCTAssertTrue([editor validateMenuItem:item]);
		[editor deleteRow:item];
		XCTAssertEqual(marks.numberOfRows, 1);
		return YES;
	}];
	XCTAssertEqualObjects([self.viewer.bookmarkArray valueForKey:@"page"], (@[@"1"]));
	[self.viewer addBookmarkWithPage:2];
	[self exerciseBookmarkMenu:^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		[marks selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
		XCTAssertNotNil([self contextMenuInTable:marks row:1]);
		[editor deleteRow:nil];
		return YES;
	}];
	XCTAssertEqualObjects([self.viewer.bookmarkArray valueForKey:@"page"], (@[@"2"]));
}

- (void)testBookMenuRevealsAndUnregistersTheClickedBookOnly
{
	[self installBookmarkContextMenus];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:2];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:1];
	[self exerciseBookmarkMenu:^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.selectedRow, 0);
		XCTAssertNil([self contextMenuInTable:books row:-1]);
		NSMenu *menu = [self contextMenuInTable:books row:1];
		NSMenuItem *reveal = COTestMenuItem(menu, editor, @selector(openInFinder:));
		NSMenuItem *remove = COTestMenuItem(menu, editor, @selector(deleteBookRow:));
		XCTAssertTrue(reveal.enabled);
		XCTAssertTrue(remove.enabled);
		remove.title = @"A changed translation";
		XCTAssertTrue([editor validateMenuItem:remove]);
		[editor openInFinder:reveal];
		XCTAssertEqualObjects(self.editor.revealedPath, self.other);
		__block BOOL confirmed = NO;
		self.editor.confirmUnregister = ^BOOL(NSString *name) {
			XCTAssertEqualObjects(name, @"B.zip");
			confirmed = YES;
			return YES;
		};
		[editor deleteBookRow:remove];
		XCTAssertTrue(confirmed);
		XCTAssertEqual(books.numberOfRows, 1);
		XCTAssertEqual(books.selectedRow, 0);
		XCTAssertFalse([editor validateMenuItem:reveal]);
		XCTAssertFalse([editor validateMenuItem:remove]);
		[books deselectAll:nil];
		XCTAssertNotNil([self contextMenuInTable:books row:0]);
		return YES;
	}];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertNil([self.viewer searchFromBookSettings:self.other key:NULL][@"bookmarks"]);
}

- (void)testBookMenuRechecksChangesDuringConfirmationAndTracksTheRemainingBook
{
	[self installBookmarkContextMenus];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:1];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:2];
	[self exerciseBookmarkMenu:^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.selectedRow, 1);
		NSMenuItem *stale = COTestMenuItem([self contextMenuInTable:books row:1], editor, @selector(deleteBookRow:));
		self.editor.confirmUnregister = ^BOOL(NSString *name) {
			[marks.dataSource tableView:marks setObjectValue:@"Changed" forTableColumn:marks.tableColumns.firstObject row:0];
			return YES;
		};
		[editor deleteBookRow:stale];
		XCTAssertEqual(books.numberOfRows, 2);
		XCTAssertFalse([editor validateMenuItem:stale]);
		NSMenu *menu = [self contextMenuInTable:books row:0 controlClick:YES];
		NSMenuItem *remove = COTestMenuItem(menu, editor, @selector(deleteBookRow:));
		XCTAssertTrue(remove.enabled);
		self.editor.confirmUnregister = ^BOOL(NSString *name) { return [name isEqualToString:@"A.zip"]; };
		[editor deleteBookRow:remove];
		XCTAssertEqual(books.numberOfRows, 1);
		XCTAssertEqual(books.selectedRow, 0);
		XCTAssertEqual(marks.numberOfRows, 1);
		return YES;
	}];
	XCTAssertEqualObjects(self.viewer.bookmarkArray.firstObject[@"name"], @"Changed");
	XCTAssertNil([self.viewer searchFromBookSettings:self.book key:NULL][@"bookmarks"]);
}

- (void)testEditorReordersMultipleRowsFromItsOwnTableOnly
{
	[self open:self.book];
	for (int page = 1; page <= 3; ++page) [self.viewer addBookmarkWithPage:page];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		id<NSTableViewDataSource> source = marks.dataSource;
		COBookmarkDrag *drag = [COBookmarkDrag new];
		drag.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
		@try {
			XCTAssertNil([source tableView:books pasteboardWriterForRow:0]);
			XCTAssertNil([source tableView:marks pasteboardWriterForRow:3]);
			NSArray *writers = @[[source tableView:marks pasteboardWriterForRow:0],
				[source tableView:marks pasteboardWriterForRow:2]];
			XCTAssertTrue([drag.draggingPasteboard writeObjects:writers]);
			drag.draggingSource = books;
			XCTAssertFalse([source tableView:marks acceptDrop:(id)drag row:3 dropOperation:NSTableViewDropAbove]);
			drag.draggingSource = marks;
			XCTAssertFalse([source tableView:marks acceptDrop:(id)drag row:0 dropOperation:NSTableViewDropOn]);
			XCTAssertTrue([source tableView:marks acceptDrop:(id)drag row:3 dropOperation:NSTableViewDropAbove]);
			XCTAssertEqualObjects(marks.selectedRowIndexes, [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 2)]);
		} @finally {
			[drag.draggingPasteboard releaseGlobally];
		}
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertEqualObjects([self.viewer.bookmarkArray valueForKey:@"page"], (@[@"2", @"1", @"3"]));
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

- (void)testReopeningAReplacedBookWhileItIsDisplayedKeepsProgressAndOverridesSeparate
{
	[self open:self.book];
	[self.viewer co_performSwitchSingle];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmark];
	NSString *original = [self.directory stringByAppendingPathComponent:@"Original.zip"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:self.book toPath:original error:nil]);
	[self copyBook:@"A.zip"];
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[]);
	[self open:original];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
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

- (void)testMissingLegacyImageIsNotReplacedByANewlyListedFolderAtItsNumber
{
	[self enableSiblingKeys];
	NSString *root = [self imageFolderWithWidths:@[@600]];
	[self addImage:@"A/Z/1.png" width:600];
	NSData *alias = [self.viewer aliasDataFromPath:root];
	NSDictionary *legacy = @{@"alias": alias, @"temppath": root, @"bookmarks": @[@{@"page": @2, @"name": @"old"}]};
	[self.preferences setObject:@{@"A":legacy} forKey:@"BookSettings"];
	[self open:self.book];
	[self loadBook:^{ [self.viewer openBookAtPath:root bookmark:legacy[@"bookmarks"][0] settings:legacy]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	for (int visit = 0; visit < 2; ++visit) {
		[self open:root expectedPages:2];
		XCTAssertTrue([self.viewer positionAtIndex:1].folder);
		XCTAssertEqualObjects(self.viewer.bookmarkArray.firstObject[@"page"], @2);
		XCTAssertFalse([self.viewer isBookmarkedPage:2]);
		XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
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
	[self loadBook:^{ [self.viewer openBookAtPath:folder bookmark:settings[@"A"][@"bookmarks"][0] settings:settings[@"A"]]; } expectedPages:4];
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
	[self openRecursivePhotos:shelf expectedPages:4];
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
	[self openRecursivePhotos:shelf expectedPages:4];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
}

- (void)testLocationNoticeFollowsContinuousFoldersButDoesNotRepeatOnEveryPage
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	AccessoryView *overlay = [[AccessoryView alloc] initWithFrame:self.canvas.frame];
	[self.canvas setValue:overlay forKey:@"accessoryView"];
	NSString *first = [self addImage:@"作品集/朝/01.png" width:600];
	[self addImage:@"作品集/朝/02.png" width:600];
	[self addImage:@"作品集/夕/01.png" width:600];
	NSString *book = first.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
	[self openRecursivePhotos:book expectedPages:3];
	COImageLoader *loader = [self.viewer valueForKey:@"imageLoader"];
	NSString *section = [loader sectionAtIndex:0];
	XCTAssertTrue(section.length > 0);
	XCTAssertEqualObjects([[overlay valueForKey:@"infoString"] string],
		([NSString stringWithFormat:@"作品集  /  %@", section]));
	[overlay setInfoString:@""];
	[self.viewer nextSubFolder];
	[self.viewer waitForInFlightLoad];
	NSString *next = [loader sectionAtIndex:self.viewer.co_firstImagePageIndex];
	XCTAssertNotEqualObjects(section, next);
	XCTAssertEqualObjects([[overlay valueForKey:@"infoString"] string],
		([NSString stringWithFormat:@"作品集  /  %@", next]));
	int index = (int)[loader.pathArray indexOfObject:first];
	[self.viewer goTo:index array:nil];
	[self.viewer waitForInFlightLoad];
	[overlay setInfoString:@""];
	[self.viewer goTo:index + 1 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertNil([overlay valueForKey:@"infoString"]);
	XCTAssertEqual(self.viewer.pageCount, 3);
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], book);
	[self.canvas setValue:nil forKey:@"accessoryView"];
}

- (void)testParentPreviewExposesOnlyVisibleReadOnlyItemsAndSelection
{
	[self enableSiblingKeys];
	NSString *root = [self shelfWithBooks:3];
	[self open:[root stringByAppendingPathComponent:@"02"] expectedPages:1];
	COParentListing *listing = self.viewer.parentListing;
	NSOperation *read = [NSBlockOperation new];
	XCTAssertTrue([listing prepareForOperation:read]);
	NSView *preview = [[NSClassFromString(@"COParentPreviewView") alloc] initWithFrame:self.canvas.bounds];
	[preview setValue:listing forKey:@"listing"];
	NSMutableDictionary *tiles = [NSMutableDictionary dictionary];
	[preview setValue:tiles forKey:@"items"];
	[self.canvas addSubview:preview];
	XCTAssertTrue([preview.accessibilityLabel containsString:@"Shelf"]);
	XCTAssertEqual(preview.accessibilityChildren.count, 0u);
	for (NSUInteger i = 0; i < listing.paths.count; i++) {
		tiles[@(i)] = [listing itemAtSlot:i operation:read];
		XCTAssertEqual(preview.accessibilityChildren.count, i + 1);
	}
	XCTAssertEqual(preview.accessibilitySelectedChildren.count, 1u);
	id selected = preview.accessibilitySelectedChildren.firstObject;
	XCTAssertTrue([[selected accessibilityLabel] containsString:@"02"]);
	XCTAssertEqualObjects([selected accessibilityRole], NSAccessibilityImageRole);
	XCTAssertNil([preview hitTest:NSMakePoint(42, 42)]);
	[preview removeFromSuperview];
	XCTAssertEqual(preview.accessibilityChildren.count, 0u);
	XCTAssertNil(preview.accessibilityLabel);
}

- (void)testFolderAccessibilityExposesTheDisplayedChildrenAndRejectsAnOldButton
{
	[self enableSiblingKeys];
	NSString *root = [self shelfWithBooks:3];
	[self open:root];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.canvas finishShelfMotion];
	NSWindow *host = [[NSWindow alloc] initWithContentRect:self.canvas.frame styleMask:NSWindowStyleMaskTitled
		backing:NSBackingStoreBuffered defer:NO];
	host.releasedWhenClosed = NO;
	[host.contentView addSubview:self.canvas];
	NSArray *buttons = self.canvas.accessibilityChildren;
	XCTAssertEqualObjects(self.canvas.accessibilityRole, NSAccessibilityGroupRole);
	XCTAssertTrue([self.canvas.accessibilityLabel containsString:NSLocalizedString(@"Folder Browser", @"")]);
	XCTAssertTrue([self.canvas.accessibilityLabel containsString:root.lastPathComponent]);
	XCTAssertEqual(buttons.count, 3u);
	XCTAssertEqual(self.canvas.accessibilitySelectedChildren.count, 1u);
	id selected = self.canvas.accessibilitySelectedChildren.firstObject;
	XCTAssertTrue([[selected accessibilityLabel] containsString:@"02"]);
	for (id button in buttons) {
		XCTAssertEqualObjects([button accessibilityRole], NSAccessibilityButtonRole);
		XCTAssertTrue([button isAccessibilityEnabled]);
		XCTAssertFalse(NSIsEmptyRect([button accessibilityFrame]));
		NSPoint point = NSMakePoint(NSMidX([button accessibilityFrame]), NSMidY([button accessibilityFrame]));
		XCTAssertEqual([self.canvas accessibilityHitTest:point], button);
	}
	[self loadBook:^{ XCTAssertTrue([selected accessibilityPerformPress]); } expectedPages:1];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, [root stringByAppendingPathComponent:@"02"]);
	XCTAssertFalse([selected isAccessibilityEnabled]);
	XCTAssertFalse([selected accessibilityPerformPress]);
	[self.canvas removeFromSuperview];
	[host close];
}

- (void)testBookThumbnailAccessibilityNamesEachPageAndOpensTheChosenPage
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:2];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:3];
	thumb.visibleWindow.closesPanel = YES;
	[thumb.grid sizeToCells];
	NSArray *buttons = thumb.grid.accessibilityChildren;
	XCTAssertEqual(buttons.count, 3u);
	XCTAssertEqual(thumb.grid.accessibilitySelectedChildren.count, 1u);
	id second = nil;
	for (id button in buttons) {
		XCTAssertEqualObjects([button accessibilityRole], NSAccessibilityButtonRole);
		XCTAssertTrue([button isAccessibilityEnabled]);
		NSString *label = [button accessibilityLabel];
		XCTAssertTrue(label.length > 0);
		if ([label containsString:@"2"]) second = button;
	}
	XCTAssertTrue([[second accessibilityLabel] containsString:self.viewer.bookmarkArray.firstObject[@"name"]]);
	XCTAssertTrue([second accessibilityPerformPress]);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 1);
	XCTAssertFalse([second accessibilityPerformPress]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testPairedThumbnailNamesBothPagesAndWhichOneIsBookmarked
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:2];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	id button = thumb.grid.accessibilityChildren.firstObject;
	XCTAssertEqual(thumb.grid.accessibilityChildren.count, 1u);
	NSString *label = [button accessibilityLabel];
	XCTAssertTrue([label containsString:@"1–2"]);
	XCTAssertTrue([label containsString:self.viewer.bookmarkArray.firstObject[@"name"]]);
	XCTAssertFalse([label containsString:@"AX."]);
	[thumb.grid resetGridOverlays];
	thumb.cell.position = nil;
	XCTAssertFalse([button accessibilityPerformPress]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testParentPreviewIsReadOnlyAndMatchesCommandUpIncludingSiblingImages
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.preferences setBool:YES forKey:@"SortDescending"];
	[self.preferences setInteger:3 forKey:@"ReadMode"];
	NSString *path = [self shelfWithBooks:9];
	[self addImage:@"Shelf/09.png" width:600];
	[self addImage:@"Shelf/01/02.png" width:600];
	NSString *one = [path stringByAppendingPathComponent:@"01"];
	[self open:one expectedPages:2];
	[self.viewer goTo:1 array:nil];
	[self.viewer addBookmarkWithPage:2];
	[self rememberHere];
	NSDictionary *state = [self.preferences persistentDomainForName:self.suite];
	NSRange marked = self.rememberedRange;
	NSImage *page = self.viewer.image1;
	NSNumber *sequence = [self.viewer valueForKey:@"openPageLoadSequence"];
	COParentListing *listing = self.viewer.parentListing;
	XCTAssertEqualObjects(self.viewer.parentBookName, @"Shelf");
	XCTAssertTrue([listing prepareForOperation:[NSBlockOperation new]]);
	XCTAssertTrue(listing.readFromLeft);
	XCTAssertEqualObjects(listing.parentPath, path);
	XCTAssertEqualObjects(listing.paths[listing.selectedSlot], one);
	XCTAssertEqual(listing.selectedSlot, 3U);
	XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], sequence);
	XCTAssertEqual(self.viewer.image1, page);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(NSEqualRanges(marked, self.rememberedRange));
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	XCTAssertEqualObjects([self.preferences persistentDomainForName:self.suite], state);
	NSOperation *cancelled = [NSBlockOperation new];
	[cancelled cancel];
	XCTAssertFalse([self.viewer.parentListing prepareForOperation:cancelled]);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:10];
	XCTAssertEqual(self.viewer.nowPage, 10);
	XCTAssertEqualObjects([self.viewer valueForKey:@"completeMutableArray"][9], listing.paths[listing.selectedSlot]);
}

- (void)testParentPreviewUsesTheShelfsSavedOrderWithoutReplacingTheLocationNotice
{
	[self enableSiblingKeys];
	NSString *shelf = [self shelfWithBooks:4];
	NSString *first = [shelf stringByAppendingPathComponent:@"01"];
	[self open:shelf expectedPages:4];
	[self.viewer changeReaderMode:3];
	[self.viewer arrangeReaderDescending:YES page:0];
	[self navigate:NSCarriageReturnCharacter flags:0 path:first count:1];
	COParentListing *preview = self.viewer.parentListing;
	XCTAssertTrue([preview prepareForOperation:[NSBlockOperation new]]);
	XCTAssertEqual(preview.selectedSlot, 3U);
	XCTAssertTrue(preview.readFromLeft);
	XCTAssertEqualObjects(preview.paths.lastObject, first);

	AccessoryView *overlay = [[AccessoryView alloc] initWithFrame:self.canvas.frame];
	[self.canvas setValue:overlay forKey:@"accessoryView"];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:shelf count:4];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertEqualObjects([self.viewer valueForKey:@"completeMutableArray"], preview.paths);
	XCTAssertTrue([[overlay valueForKey:@"hierarchyNotice"] boolValue]);
	XCTAssertTrue([[[overlay valueForKey:@"infoString"] string] hasSuffix:@"Shelf"]);
	[self.canvas setValue:nil forKey:@"accessoryView"];
}

- (void)waitForSixSamples:(COFolderPreview *)preview
{
	XCTAssertNotNil(preview);
	XCTestExpectation *ready = [self expectationForPredicate:[NSPredicate predicateWithBlock:^BOOL(id value, NSDictionary *bindings) {
		return [(COFolderPreview *)value samples].count == 6;
	}] evaluatedWithObject:preview handler:nil];
	[self waitForExpectations:@[ready] timeout:5];
}

- (void)testFolderSamplesAreBoundedAndDoNotChangeOriginalPairingOrIndexes
{
	NSString *path = [self addImage:@"Mixed/01.png" width:600].stringByDeletingLastPathComponent;
	for (int i = 1; i <= 8; i++) {
		[self addImage:[NSString stringWithFormat:@"Mixed/02/%02d.png", i] width:i == 1 ? 600 : 1300];
	}
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	[self open:path expectedPages:2];
	COImageLoader *loader = [self.viewer valueForKey:@"imageLoader"];
	XCTAssertTrue(loader.isBookShelf);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertNil([self.viewer folderPreviewAtIndex:0 inView:self.canvas]);
	COFolderPreview *preview = [self.viewer folderPreviewAtIndex:1 inView:self.canvas];
	[self waitForSixSamples:preview];
	for (NSImage *sample in preview.samples) {
		XCTAssertLessThanOrEqual(MAX(sample.size.width, sample.size.height), 320);
	}
	XCTAssertGreaterThan(preview.size.width / preview.size.height, 1);
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb showThumbnail:1];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"01.png");
	XCTAssertEqualObjects(thumb.cell.title, @"");
	[thumb showThumbnail:2];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"02");
	XCTAssertEqualObjects(thumb.cell.title, @"02");
	XCTAssertEqual(self.viewer.pageCount, 2);
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer applyReaderSort:0 descending:YES page:0];
	XCTAssertEqual(preview, [self.viewer folderPreviewAtIndex:0 inView:self.canvas]);
	XCTAssertNil([self.viewer folderPreviewAtIndex:1 inView:self.canvas]);
}

- (void)testVisibleFolderPreviewSurvivesEvictionOnlyWhileOnTheShelf
{
	NSString *root = [self shelfWithBooks:5];
	NSString *folder = [root stringByAppendingPathComponent:@"01"];
	[self open:root expectedPages:5];
	[self waitForShelf];
	COFolderPreview *preview = [self.viewer folderPreviewAtIndex:0 inView:self.canvas];
	COFolderPreviewCache *cache = [self.viewer valueForKey:@"folderPreviews"];
	NSOperationQueue *queue = [cache valueForKey:@"queue"];
	[queue waitUntilAllOperationsAreFinished];
	[self waitForShelf];
	XCTAssertEqual(preview.samples.count, 1U);
	NSCache *reusable = [cache valueForKey:@"previews"];
	XCTAssertNotNil(reusable);
	[reusable removeAllObjects]; // NSCache may evict even below its count limit.
	[self.viewer applyReaderSort:0 descending:YES page:0];
	XCTAssertEqual([cache shelfTilesForItem:folder].count, 1U);
	XCTAssertEqual([self.viewer folderPreviewAtIndex:4 inView:self.canvas], preview);
	// Hiding the grid must not release a folder still shown in the reader.
	[self.viewer cancelFolderPreviewsInView:[[ReadingThumbnails alloc] initWithViewer:self.viewer].grid];
	XCTAssertEqual([cache shelfTilesForItem:folder].count, 1U);
	[self.viewer goTo:0 array:nil];
	[self waitForShelf];
	[reusable removeAllObjects];
	XCTAssertNil([cache shelfTilesForItem:folder]);
}

- (void)testContinuousGridLabelsDoNotChangePagesOrPositionKeys
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *shelf = [self shelfWithBooks:2];
	[self addImage:@"Shelf/01/02.png" width:600];
	[self addImage:@"Shelf/02/02.png" width:600];
	[self openRecursivePhotos:shelf expectedPages:4];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:2];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-4/4");
	for (int row = 0; row < 2; row++) {
		for (int col = 0; col < 2; col++) {
			COThumbnailCell *cell = [thumb.grid cellAtRow:row column:col];
			XCTAssertEqualObjects(cell.title, (row ? @"02" : @"01"));
			XCTAssertEqual(cell.positionKey, row ? "jl"[col] : "uo"[col]);
			XCTAssertEqual(cell.alternateTitle.intValue, row * 2 + 1 - col);
			XCTAssertFalse(cell.position.cover);
		}
	}
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqual(self.viewer.pageCount, 4);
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
	[self.viewer switchSingleWithPage:3];
	XCTAssertTrue([[self.viewer valueForKey:@"marksArray"] containsObject:@"3"]);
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

- (void)testMissingEditorBookmarkKeepsCurrentShelfSelectionAndResumePositionUntilPageReturns
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600]];
	NSString *last = [folder stringByAppendingPathComponent:@"6.png"];
	NSString *moved = [self.directory stringByAppendingPathComponent:@"outside.png"];
	[self open:folder expectedPages:6];
	[self.viewer goTo:5 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmark];
	[self open:self.other];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:last toPath:moved error:nil]);

	[self open:folder expectedPages:5];
	[self.viewer goTo:2 array:nil];
	[self openFirstBookmarkInEditorExpectingPages:5];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertTrue([self.viewer isBookmarkedPage:6]);
	[self open:self.other];
	[self open:folder expectedPages:5];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);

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

- (void)explore:(ReadingThumbnails *)grid action:(void (^)(void))action count:(NSUInteger)count
{
	COReadingSequence *reader = self.viewer.readingSequence;
	NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
	[self fillBookmarks:grid action:action];
	grid.filled = nil;
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqual(self.viewer.displayContext.readingSequence.items.count, count);
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], recent);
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
	ReadingThumbnails *thumb = [self attachTestGrid];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	XCTAssertNil(thumb.cell.image);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testUndoDeletionRestoresEveryNameAndIndexInTheCurrentBookOnly
{
	[self open:self.book];
	NSArray *marks = @[@{@"page":@"1", @"name":@"Cover"}, @{@"page":@2, @"name":@"Middle"},
		@{@"page":@"1", @"name":@"Opening", @"notes":@"Keep this"}, @{@"page":@"3", @"name":@"End"}];
	[self.viewer setValue:marks.mutableCopy forKey:@"bookmarkArray"];
	NSUndoManager *undo = self.viewer.bookmarkUndoManager;
	XCTAssertTrue([self.viewer removeBookmarkWithPage:1]);
	XCTAssertTrue(undo.canUndo);
	XCTAssertEqualObjects(self.viewer.bookmarkArray, (@[marks[1], marks[3]]));
	[undo undo];
	XCTAssertEqualObjects(self.viewer.bookmarkArray, marks);
	XCTAssertTrue(undo.canRedo);
	[undo redo];
	XCTAssertEqualObjects(self.viewer.bookmarkArray, (@[marks[1], marks[3]]));
	[self open:self.other];
	XCTAssertFalse(undo.canUndo);
	XCTAssertFalse(undo.canRedo);
	[self.viewer addBookmarkWithPage:2];
	[undo undo];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	[undo redo];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self closeBook];
	XCTAssertFalse(undo.canUndo);
}

- (void)testUndoBookmarkAfterFolderSortAndAfterShufflingBookPages
{
	for (NSString *path in @[self.directory, self.book]) {
		[self open:path expectedPages:[path isEqual:self.book] ? 3 : 2];
		NSString *item = self.viewer.readingSequence.items.firstObject;
		[self.viewer addBookmarkWithPage:1];
		NSString *name = self.viewer.bookmarkArray.firstObject[@"name"];
		XCTAssertTrue([self.viewer removeBookmarkWithPage:1]);
		[self.viewer applyReaderSort:self.viewer.isBookShelf ? 0 : 1 descending:YES page:0];
		[self.viewer waitForInFlightLoad];
		[self.viewer.bookmarkUndoManager undo];
		int page = (int)[self.viewer.readingSequence.items indexOfObject:item] + 1;
		XCTAssertTrue([self.viewer isBookmarkedPage:page]);
		XCTAssertEqualObjects(self.viewer.bookmarkArray.firstObject[@"name"], name);
		[self.viewer.bookmarkUndoManager redo];
		XCTAssertFalse([self.viewer isBookmarkedPage:page]);
	}
}

- (NSWindow *)makeShortcutWindow
{
	CustomWindow *host = [[CustomWindow alloc] initWithContentRect:NSMakeRect(20, 40, 900, 660)
		styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
	[host setValue:self.viewer forKey:@"controller"];
	host.releasedWhenClosed = NO;
	[self.viewer setValue:host forKey:@"window"];
	[self.viewer setValue:[(id)NSApp.delegate valueForKey:@"prefController"] forKey:@"prefController"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	[self.viewer setValue:[PreferenceController defaultKeyArrayMode2] forKey:@"keyArrayMode2"];
	[self.viewer setValue:[PreferenceController defaultKeyArrayMode3] forKey:@"keyArrayMode3"];
	host.delegate = (id)self.viewer;
	// A background XCTest host has no global key window. Drive the actual
	// reader window directly without taking focus away from another app.
	self.viewer.testShortcutHost = host;
	[host orderFront:nil];
	return host;
}

- (void)testReaderUndoAndRedoReachTheBookmarkManagerThroughTheResponderChain
{
	[self open:self.book];
	NSWindow *host = [self makeShortcutWindow];
	@try {
		[self.viewer addBookmarkWithPage:1];
		XCTAssertTrue([self.viewer removeBookmarkWithPage:1]);
		XCTAssertEqual(host.undoManager, self.viewer.bookmarkUndoManager);
		XCTAssertTrue([host.firstResponder tryToPerform:NSSelectorFromString(@"undo:") with:self]);
		XCTAssertTrue([self.viewer isBookmarkedPage:1]);
		XCTAssertTrue([host.firstResponder tryToPerform:NSSelectorFromString(@"redo:") with:self]);
		XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	} @finally {
		host.delegate = nil;
		[host close];
		[self.viewer setValue:nil forKey:@"window"];
	}
}

- (NSView *)shortcutGuideList
{
	NSView *guide = [self.viewer valueForKey:@"shortcutGuide"];
	for (NSView *view in guide.subviews) {
		if ([view isKindOfClass:NSScrollView.class]) return [(NSScrollView *)view documentView];
	}
	XCTFail(@"Missing shortcut list");
	return nil;
}

- (NSButton *)shortcutChangesButton
{
	NSView *guide = [self.viewer valueForKey:@"shortcutGuide"];
	NSButton *button = nil;
	for (NSView *view in guide.subviews) {
		if ([view.identifier isEqual:@"guide.changes"]) button = (NSButton *)view;
	}
	NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
	XCTAssertEqual(button != nil, [version isEqual:@"1.8"] || [version hasPrefix:@"1.8."]);
	return button;
}

- (void)testHelpShowsSavedShortcutsByDisplayModeWithoutOpeningABook
{
	[self.viewer setValue:[(id)NSApp.delegate valueForKey:@"prefController"] forKey:@"prefController"];
	[self.viewer setValue:@[@{@"key":@"k", @"modifier":@0, @"action":@18}] forKey:@"keyArray"];
	[self.viewer setValue:@[@{@"key":@"u", @"modifier":@0, @"action":@18}] forKey:@"keyArrayMode2"];
	[self.viewer setValue:@[@{@"key":@"i", @"modifier":@0, @"action":@18}] forKey:@"keyArrayMode3"];
	[self.viewer setValue:@2 forKey:@"fitScreenMode"];
	NSMenu *help = NSApp.helpMenu;
	NSMenuItem *item = COTestMenuItem(help, NSApp.delegate, @selector(toggleShortcutGuide:));
	XCTAssertNotNil(item);
	if (!item) return;
	XCTAssertEqualObjects(item.title, NSLocalizedString(@"Input.Guide", @""));
	id previousTarget = item.target;
	NSWindow *reference = nil;
	@try {
		item.target = self.viewer;
		[help update];
		XCTAssertTrue(item.enabled);
		[help performActionForItemAtIndex:[help indexOfItem:item]];
		NSView *guide = [self.viewer valueForKey:@"shortcutGuide"];
		reference = guide.window;
		XCTAssertTrue(reference.visible);
		XCTAssertEqualObjects(reference.title, item.title);
		if (!reference) return;
		XCTAssertNil(self.viewer.readingSequence);
		XCTAssertNil([self.viewer valueForKey:@"currentBookPath"]);
		XCTAssertTrue([self.viewer validateMenuItem:item]);
		XCTAssertEqual(item.state, NSControlStateValueOn);
		XCTAssertTrue(reference.styleMask & NSWindowStyleMaskClosable);
		XCTAssertFalse(reference.restorable);
		NSSegmentedControl *modes = nil;
		for (NSView *view in guide.subviews) {
			if ([view isKindOfClass:NSSegmentedControl.class]) modes = (NSSegmentedControl *)view;
		}
		XCTAssertEqual(modes.segmentCount, 4);
		XCTAssertEqual(modes.selectedSegment, 0);
		XCTAssertEqualObjects(modes.accessibilityLabel, NSLocalizedString(@"Input.DisplayMode", @""));
		NSArray *modeLabels = @[@"Input.Base", @"Input.Width", @"Input.Actual", @"Input.Divided"];
		[reference setContentSize:reference.contentMinSize];
		XCTAssertTrue(NSEqualRects(guide.frame, reference.contentView.bounds));
		XCTAssertTrue(NSContainsRect(guide.bounds, modes.frame));
		XCTAssertGreaterThanOrEqual(modes.frame.size.width, modes.intrinsicContentSize.width);
		for (NSInteger mode = 0; mode < 4; ++mode) {
			XCTAssertEqualObjects([modes labelForSegment:mode], NSLocalizedString(modeLabels[mode], @""));
			modes.selectedSegment = mode;
			[modes sendAction:modes.action to:modes.target];
			NSArray *labels = nil;
			for (NSView *row in self.shortcutGuideList.subviews) {
				if ([row.identifier isEqual:@"guide.action.18"]) labels = [row.subviews valueForKey:@"stringValue"];
			}
			XCTAssertTrue([labels containsObject:@"K"]);
			XCTAssertEqual([labels containsObject:@"U"], mode == 1);
			XCTAssertEqual([labels containsObject:@"I"], mode >= 2);
			XCTAssertFalse([labels containsObject:@"T"]);
		}
		XCTAssertEqualObjects([self.viewer valueForKey:@"fitScreenMode"], @2);
		NSButton *change = self.shortcutChangesButton;
		if (change) {
			[change performClick:nil];
			XCTAssertTrue(modes.hidden);
			[change performClick:nil];
		}
		XCTAssertFalse(modes.hidden);
		XCTAssertEqual(modes.selectedSegment, 3);
		[reference performClose:nil];
		XCTAssertFalse(reference.visible);
		XCTAssertNil(guide.superview);
		XCTAssertTrue([self.viewer validateMenuItem:item]);
		XCTAssertEqual(item.state, NSControlStateValueOff);
		[self.viewer toggleShortcutGuide:item];
		XCTAssertTrue(guide.window.visible);
		[self.viewer toggleShortcutGuide:item];
		XCTAssertFalse(reference.visible);
		XCTAssertNil(guide.superview);
	} @finally {
		[reference close];
		item.target = previousTarget;
		[help update];
	}
}

- (void)testWindowlessQuestionMarkRespectsCustomBindingsAndModalInput
{
	[self.viewer setValue:[(id)NSApp.delegate valueForKey:@"prefController"] forKey:@"prefController"];
	[self.viewer setValue:PreferenceController.defaultKeyArray forKey:@"keyArray"];
	NSMenu *help = NSApp.helpMenu;
	NSMenuItem *item = COTestMenuItem(help, NSApp.delegate, @selector(toggleShortcutGuide:));
	XCTAssertNotNil(item);
	id previousTarget = item.target;
	id previousDelegate = help.delegate;
	NSEvent *question = [self navigationKey:'?' flags:NSEventModifierFlagShift];
	@try {
		item.target = self.viewer;
		help.delegate = self.viewer;
		XCTAssertNil(NSApp.keyWindow);
		[NSApp sendEvent:question];
		NSView *guide = [self.viewer valueForKey:@"shortcutGuide"];
		NSWindow *reference = guide.window;
		XCTAssertTrue(reference.visible);
		[self.viewer menuWillOpen:help];
		XCTAssertEqualObjects(item.keyEquivalent, @"?");
		[self.viewer menuDidClose:help];
		[reference keyDown:[self navigationKey:'?' flags:NSEventModifierFlagShift repeating:YES]];
		XCTAssertTrue(reference.visible);
		[reference keyDown:question];
		XCTAssertNil(guide.window);
		XCTAssertFalse([help performKeyEquivalent:[self navigationKey:'?' flags:NSEventModifierFlagShift repeating:YES]]);
		XCTAssertFalse([help performKeyEquivalent:[self navigationKey:'?' flags:NSEventModifierFlagControl]]);
		NSPanel *settings = [NSPanel new];
		NSSearchField *field = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)];
		settings.contentView = field;
		NSModalSession session = [NSApp beginModalSessionForWindow:settings];
		@try {
			[settings makeFirstResponder:field];
			XCTAssertFalse([self.viewer validateMenuItem:item]);
			XCTAssertFalse([help performKeyEquivalent:question]);
		} @finally {
			[NSApp endModalSession:session];
			[settings orderOut:nil];
		}
		[self.viewer setValue:@[@{@"key":@"?", @"modifier":@1, @"action":@18}] forKey:@"keyArray"];
		[self.viewer configureShortcutGuide];
		[self.viewer menuWillOpen:help];
		XCTAssertEqualObjects(item.keyEquivalent, @"");
		[self.viewer menuDidClose:help];
		XCTAssertFalse([help performKeyEquivalent:question]);
		XCTAssertNil(guide.window);
		XCTAssertTrue([self.viewer validateMenuItem:item]);
		[self.viewer toggleShortcutGuide:item];
		XCTAssertTrue(guide.window.visible);
		[guide.window keyDown:question];
		XCTAssertTrue(guide.window.visible);
		[self.viewer setValue:PreferenceController.defaultKeyArray forKey:@"keyArray"];
		[self.viewer configureShortcutGuide];
		[self.viewer menuWillOpen:help];
		XCTAssertEqualObjects(item.keyEquivalent, @"?");
		[self.viewer menuDidClose:help];
		[guide.window keyDown:[self navigationKey:27 flags:0]];
		XCTAssertNil(guide.window);
	} @finally {
		[[[self.viewer valueForKey:@"shortcutGuide"] window] close];
		[self.viewer menuDidClose:help];
		item.target = previousTarget;
		help.delegate = previousDelegate;
		[help update];
	}
}

- (void)testShortcutReferenceFollowsTheFirstReaderWithoutLeavingASecondWindow
{
	[self.viewer setValue:[(id)NSApp.delegate valueForKey:@"prefController"] forKey:@"prefController"];
	[self.viewer setValue:PreferenceController.defaultKeyArray forKey:@"keyArray"];
	[self.viewer toggleShortcutGuide:nil];
	NSView *guide = [self.viewer valueForKey:@"shortcutGuide"];
	NSWindow *reference = guide.window;
	XCTAssertTrue(reference.visible);
	NSWindow *host = [self makeShortcutWindow];
	@try {
		[self open:self.book];
		[self.viewer refreshShortcutGuide];
		XCTestExpectation *refresh = [self expectationWithDescription:@"Reader takes over the open guide"];
		dispatch_async(dispatch_get_main_queue(), ^{
			XCTAssertFalse(reference.visible);
			XCTAssertEqual(guide.superview, host.contentView);
			XCTAssertTrue(NSContainsRect(host.contentView.bounds, guide.frame));
			for (NSView *view in guide.subviews) {
				XCTAssertFalse([view isKindOfClass:NSSegmentedControl.class]);
				if ([view.identifier isEqual:@"guide.close"]) XCTAssertFalse(view.hidden);
			}
			[refresh fulfill];
		});
		[self waitForExpectationsWithTimeout:2 handler:nil];
		[host close];
		self.viewer.testShortcutHost = nil;
		XCTAssertNil(guide.superview);
		[self.viewer toggleShortcutGuide:nil];
		XCTAssertTrue(guide.window.visible);
		XCTAssertNotEqual(guide.window, host);
	} @finally {
		[reference close];
		host.delegate = nil;
		[host close];
		[self.viewer setValue:nil forKey:@"window"];
	}
}

- (void)testTheFirstReaderDoesNotRepeatTheLaunchChoiceAndCanStillShowChanges
{
	NSURL *file = [[NSBundle bundleForClass:self.class] URLForResource:@"Keyboard-1.7.9" withExtension:@"json"];
	XCTAssertNotNil(file);
	if (!file) return;
	NSDictionary *legacy = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:file] options:0 error:nil];
	[self.preferences setObject:legacy forKey:@"KeyboardBeforeNavigationShortcuts"];
	[self.preferences setBool:YES forKey:@"DidCheckNavigationShortcuts"];
	[self open:self.book];
	NSWindow *host = [self makeShortcutWindow];
	@try {
		[self open:self.other];
		XCTAssertNil([[self.viewer valueForKey:@"shortcutGuide"] superview]);
		[self.viewer toggleShortcutGuide:nil];
		NSView *guide = [self.viewer valueForKey:@"shortcutGuide"];
		NSButton *change = self.shortcutChangesButton;
		[change performClick:nil];
		XCTAssertEqual([[guide valueForKey:@"showingChanges"] boolValue], change != nil);
		XCTAssertEqual(guide.superview, host.contentView);
		if (change) {
			NSMutableArray *labels = [NSMutableArray array];
			for (NSView *view in self.shortcutGuideList.subviews) {
				if ([view isKindOfClass:NSTextField.class]) [labels addObject:[(NSTextField *)view stringValue]];
			}
			XCTAssertTrue([labels containsObject:NSLocalizedString(@"Place Checkpoint", @"")]);
			XCTAssertTrue([labels containsObject:NSLocalizedString(@"Switch Back to Checkpoint", @"")]);
			XCTAssertTrue([labels containsObject:NSLocalizedString(@"Input.PreviousLayout", @"")]);
			XCTAssertFalse([labels containsObject:@"1.7.9"]);
			XCTAssertTrue([labels containsObject:@"⌥B"]);
			XCTAssertTrue([labels containsObject:@"⌥C"]);
			XCTAssertTrue([labels containsObject:@"C / D"]);
			XCTAssertTrue([labels containsObject:@"B / ⇧B"]);
			XCTAssertTrue([labels containsObject:@"⌘↑  ⌫"]);
		}
		XCTAssertFalse([self.preferences boolForKey:@"ShowNavigationShortcutChanges"]);
		[self.viewer keyAction:[self navigationKey:27 flags:0]];
		[self open:self.book];
		XCTAssertNil(guide.superview);
		[self.viewer toggleShortcutGuide:nil];
		XCTAssertFalse([[guide valueForKey:@"showingChanges"] boolValue]);
		[self.viewer toggleShortcutGuide:nil];
	} @finally {
		host.delegate = nil;
		[host close];
		[self.viewer setValue:nil forKey:@"window"];
	}
}

- (void)assertSwitchbackGuideTitle:(NSString *)title
{
	// Refreshes coalesce on the main queue after the reading position commits.
	XCTestExpectation *refresh = [self expectationWithDescription:title];
	dispatch_async(dispatch_get_main_queue(), ^{
		NSView *row = nil;
		for (NSView *view in self.shortcutGuideList.subviews) {
			if ([view.identifier isEqual:@"guide.action.54"]) row = view;
		}
		XCTAssertEqualObjects([(NSTextField *)row.subviews.firstObject stringValue], title);
		[refresh fulfill];
	});
	[self waitForExpectationsWithTimeout:2 handler:nil];
}

- (void)testOpenGuideTracksSwitchbackDirectionWithoutAddingPageNumbers
{
	[self open:self.book];
	KeyReadingWindow *host = [[KeyReadingWindow alloc] initWithContentRect:self.canvas.frame
		styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
	host.releasedWhenClosed = NO;
	self.viewer.testShortcutHost = host;
	[self.viewer setValue:host forKey:@"window"];
	[self.viewer setValue:[(id)NSApp.delegate valueForKey:@"prefController"] forKey:@"prefController"];
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	@try {
		[self rememberHere];
		[self.viewer goTo:2 array:nil];
		[self.viewer waitForInFlightLoad];
		[self.viewer toggleShortcutGuide:nil];
		[self assertSwitchbackGuideTitle:NSLocalizedString(@"Switch Back to Checkpoint", @"")];
		[self switchback];
		[self assertSwitchbackGuideTitle:NSLocalizedString(@"Switch Back to Previous Position", @"")];
		[self rememberHere];
		[self assertSwitchbackGuideTitle:NSLocalizedString(@"Switch Back to Checkpoint", @"")];
		[self.viewer toggleShortcutGuide:nil];
	} @finally {
		[self.viewer setValue:nil forKey:@"window"];
		[host close];
	}
}

- (void)testGuideUsesTheSameTargetsAsTheMenuAndShowsSingleStepAliases
{
	[self enableSiblingKeys];
	[self.viewer setValue:[(id)NSApp.delegate valueForKey:@"prefController"] forKey:@"prefController"];
	for (NSString *path in @[self.book, self.directory]) {
		BOOL shelf = [path isEqual:self.directory];
		[self open:path expectedPages:shelf ? 2 : 3];
		KeyReadingWindow *host = [[KeyReadingWindow alloc] initWithContentRect:self.canvas.frame
			styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
		host.releasedWhenClosed = NO;
		self.viewer.testShortcutHost = host;
		[self.viewer setValue:host forKey:@"window"];
		@try {
			[self.viewer toggleShortcutGuide:nil];
			NSMutableDictionary *rows = [NSMutableDictionary dictionary];
			for (NSView *row in self.shortcutGuideList.subviews) {
				if ([row.identifier hasPrefix:@"guide.action."])
					rows[@(row.identifier.pathExtension.intValue)] = [row.subviews valueForKey:@"stringValue"];
			}
			for (NSNumber *action in (shelf ? @[@6, @7, @15, @54] : @[@6, @7, @54])) {
				NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
				item.tag = action.integerValue;
				XCTAssertFalse([self.viewer validateMenuItem:item]);
				XCTAssertNil(rows[action], @"%@", action);
			}
			XCTAssertNotNil(rows[@53]);
			XCTAssertTrue([rows[@0] containsObject:@"⇧A"]);
			[self.viewer toggleShortcutGuide:nil];
			[self.viewer keyAction:[self navigationKey:'A' flags:NSEventModifierFlagShift]];
			[self.viewer waitForInFlightLoad];
			XCTAssertEqual(self.viewer.nowPage, 2);
		} @finally {
			[self.viewer setValue:nil forKey:@"window"];
			[host close];
		}
	}
}

- (void)testMenuRotationKeysShowTheActionThatAppKitActuallyInvokes
{
	[self open:self.book];
	KeyReaderHost *host = [[KeyReaderHost alloc] initWithContentRect:self.canvas.frame
		styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
	host.releasedWhenClosed = NO;
	[host setValue:self.viewer forKey:@"controller"];
	self.viewer.testShortcutHost = host;
	[self.viewer setValue:host forKey:@"window"];
	[self.viewer setValue:[(id)NSApp.delegate valueForKey:@"prefController"] forKey:@"prefController"];
	[self.viewer setValue:PreferenceController.defaultKeyArray forKey:@"keyArray"];
	NSMenuItem *left = COTestMainMenuItem(@selector(rotateLeft:));
	NSMenuItem *right = COTestMainMenuItem(@selector(rotateRight:));
	XCTAssertNotNil(left);
	XCTAssertNotNil(right);
	@try {
		if (!left || !right) return;
		left.target = right.target = self.viewer;
		[host orderFront:nil];
		[left.menu update];
		[self.viewer toggleShortcutGuide:nil];
		NSView *guide = [self.viewer valueForKey:@"shortcutGuide"];
		NSTextField *feedback = nil;
		for (NSView *view in guide.subviews)
			if ([view.identifier isEqual:@"guide.feedback"]) feedback = (NSTextField *)view;
		XCTAssertNotNil(feedback);
		for (NSMenuItem *item in @[left, right]) {
			NSString *digit = item == left ? @"5" : @"6";
			NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
				modifierFlags:NSEventModifierFlagCommand timestamp:1 windowNumber:host.windowNumber
				context:nil characters:digit charactersIgnoringModifiers:digit isARepeat:NO
				keyCode:item == left ? kVK_ANSI_5 : kVK_ANSI_6];
			// Menu notifications use NSApp.currentEvent, established by dequeueing.
			[NSApp postEvent:event atStart:YES];
			NSEvent *next = [NSApp nextEventMatchingMask:NSEventMaskKeyDown untilDate:NSDate.distantPast
				inMode:NSDefaultRunLoopMode dequeue:YES];
			XCTAssertNotNil(next);
			if (!next) return;
			XCTAssertEqual(next.windowNumber, host.windowNumber);
			XCTAssertEqual(next.keyCode, event.keyCode);
			XCTAssertEqualObjects(next.charactersIgnoringModifiers, digit);
			XCTAssertEqual(next.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask, NSEventModifierFlagCommand);
			// Exercise AppKit's menu dispatch even when another XCTest worker has focus.
			XCTAssertTrue([NSApp.mainMenu performKeyEquivalent:next], @"⌘%@", digit);
			XCTAssertEqualObjects([self.viewer valueForKey:@"rotateMode"], item == left ? @1 : @0);
			NSString *expected = [NSString stringWithFormat:@"⌘%@   %@", digit, item.title];
			XCTAssertEqualObjects(feedback.stringValue, expected, @"current event type %lu", (unsigned long)NSApp.currentEvent.type);
		}
	} @finally {
		left.target = right.target = NSApp.delegate;
		if ([[self.viewer valueForKey:@"shortcutGuide"] superview]) [self.viewer toggleShortcutGuide:nil];
		[self.viewer setValue:nil forKey:@"window"];
		[host close];
	}
}

- (void)testGuidePreservesFirstResponderNavigationAndCustomQuestionMark
{
	[self open:self.book];
	NSWindow *host = [self makeShortcutWindow];
	NSMenu *help = NSApp.helpMenu;
	NSMenuItem *item = COTestMenuItem(help, NSApp.delegate, @selector(toggleShortcutGuide:));
	XCTAssertNotNil(item);
	id previousTarget = item.target;
	@try {
		item.target = self.viewer;
		[self.viewer menuWillOpen:help];
		XCTAssertEqualObjects(item.keyEquivalent, @"?");
		XCTAssertEqual(item.keyEquivalentModifierMask, 0U);
		[self.viewer menuDidClose:help];
		XCTAssertEqualObjects(item.keyEquivalent, @"");
		NSResponder *first = host.firstResponder;
		NSEvent *question = [self navigationKey:'?' flags:NSEventModifierFlagShift];
		[self.viewer keyAction:question];
		NSView *guide = [self.viewer valueForKey:@"shortcutGuide"];
		XCTAssertEqual(guide.superview, host.contentView);
		NSButton *change = self.shortcutChangesButton;
		NSTextField *feedback = nil;
		for (NSView *view in guide.subviews) {
			if ([view.identifier isEqual:@"guide.feedback"]) feedback = (NSTextField *)view;
		}
		if (change) {
			[change performClick:nil];
			XCTAssertTrue([[guide valueForKey:@"showingChanges"] boolValue]);
			XCTAssertTrue([self.shortcutGuideList.subviews indexOfObjectPassingTest:^BOOL(NSView *view, NSUInteger i, BOOL *stop) {
				return [view isKindOfClass:NSTextField.class] && [[(NSTextField *)view stringValue] isEqual:@"1.7.9"];
			}] != NSNotFound);
			[change performClick:nil];
		}
		XCTAssertFalse([[guide valueForKey:@"showingChanges"] boolValue]);
		XCTAssertEqual(first, host.firstResponder);
		int firstPage = self.viewer.nowPage;
		[self.viewer keyAction:[self navigationKey:' ' flags:0]];
		[self.viewer waitForInFlightLoad];
		XCTAssertNotEqual(firstPage, self.viewer.nowPage);
		XCTAssertNotNil(guide.superview);
		XCTAssertTrue([feedback.stringValue hasPrefix:@"Space"]);
		[self.viewer keyAction:[self navigationKey:27 flags:0]];
		[self.viewer keyAction:[self navigationKey:27 flags:0 repeating:YES]];
		XCTAssertNil(guide.superview);
		XCTAssertTrue(host.visible);
		[self.viewer setValue:@[@{@"key":@"?", @"modifier":@1, @"action":@5}] forKey:@"keyArray"];
		[self.viewer menuWillOpen:help];
		XCTAssertEqualObjects(item.keyEquivalent, @"");
		[self.viewer menuDidClose:help];
		[self.viewer keyAction:question];
		[self.viewer waitForInFlightLoad];
		XCTAssertNil(guide.superview);
		XCTAssertEqual(self.viewer.co_firstImagePageIndex, 0);
		[self.viewer toggleShortcutGuide:nil];
		XCTAssertNotNil(guide.superview);
		[self.viewer toggleShortcutGuide:nil];
		XCTAssertNil(guide.superview);
	} @finally {
		[self.viewer menuDidClose:help];
		item.target = previousTarget;
		host.delegate = nil;
		[host close];
		[self.viewer setValue:nil forKey:@"window"];
	}
}

- (void)testBookmarkThumbnailsUseOnlyAvailablePagesForLabelsPagingAndSelection
{
	[self open:self.book];
	NSArray *saved = @[@{@"page": @"4", @"name": @"missing"}, @{@"page": @"3", @"name": @"end"},
		@{@"page": @"0", @"name": @"invalid"}, @{@"page": @"1", @"name": @"cover"}];
	[self.viewer setValue:[saved mutableCopy] forKey:@"bookmarkArray"];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1/2");
	XCTAssertTrue([thumb.cell.representedObject hasPrefix:@"end\n"]);
	XCTAssertEqualObjects(thumb.cell.alternateTitle, @"2");
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'9' flags:0]]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"2/2");
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'0' flags:0]]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1/2");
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
	thumb.visibleWindow.closeCount = 0;
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	XCTAssertFalse(thumb.cell.hasPage);
	XCTAssertNil(thumb.cell.position);
	XCTAssertEqual(thumb.cell.positionKey, 0);
	XCTAssertEqualObjects(thumb.cell.alternateTitle, @"");
	XCTAssertEqual(self.viewer.bookmarkArray.count, 2U);
}

- (void)testBookmarkGridKeepsNamesAndDestinationsWhenChangingPagesDuringFill
{
	[self open:self.book];
	NSArray *saved = @[@{@"page": @"3", @"name": @"end"}, @{@"page": @"7", @"name": @"missing"},
		@{@"page": @"1", @"name": @"cover"}, @{@"page": @"2", @"name": @"middle"}];
	[self.viewer setValue:[saved mutableCopy] forKey:@"bookmarkArray"];
	ReadingThumbnails *thumb = [self attachTestGrid];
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
	NSString *folder = [self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600]];
	[self open:folder expectedPages:6];
	[self.viewer goTo:5 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer switchSingleWithPage:6]; // A separate correction on page 6.
	[self.viewer addBookmark];
	[self.viewer goTo:2 array:nil];
	[self.viewer co_performSwitchSingle];
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performSwitchSingle];
	[self.viewer goToFirst];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb showThumbnail:3];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"3.png");
	NSMenuItem *toggle = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Switch Single/Bind", @"")
		action:@selector(contextAction:) keyEquivalent:@""];
	toggle.tag = 11;
	toggle.representedObject = thumb.cell.position;
	[self.viewer setValue:thumb forKey:@"thumController"];
	[thumb contextAction:toggle];
	[self.viewer setValue:nil forKey:@"thumController"];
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
	NSString *folder = [self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600]];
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
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self closeBook];
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"][@"legacy"][@"marks"], saved);
}

- (void)testNewPairReplacesBothOverlappingPairsAndRestoresAutomaticLayoutOutsideIt
{
	[self open:[self imageBookWithWidths:@[@600, @1200, @600, @600, @1200, @600]] expectedPages:6];
	[self.viewer switchBindWithPage:2];
	[self.viewer switchBindWithPage:4];
	[self.viewer switchBindWithPage:3];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testMarkingLastPageSingleLeavesPreviousSingleIntact
{
	[self open:self.book];
	[self.viewer switchSingleWithPage:2];
	[self.viewer goTo:2 array:nil];
	[self.viewer switchSingleWithPage:3];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"2", @"3"]));
	[self.viewer goToFirst];
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testPairingTheLastThumbnailIncludesItsNeighborOutsideTheGrid
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:self.book];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"3-3/3");
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(contextAction:) keyEquivalent:@""];
	item.tag = 11;
	item.representedObject = thumb.cell.position;
	XCTAssertTrue([thumb validateMenuItem:item]);
	[self fillBookmarks:thumb action:^{ [thumb contextAction:item]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"2-3/3");
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertTrue([[self.viewer valueForKey:@"marksArray"] containsObject:@"2-3"]);
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'1' flags:0]]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"2-3/3");
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testPairingTheLastThumbnailWaitsForTheReadersMissingPage
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:[self imageBookWithWidths:@[@600, @601, @602, @1300, @1500]] expectedPages:5];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	XCTAssertEqualObjects(thumb.status.stringValue, @"5-5/5");
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(contextAction:) keyEquivalent:@""];
	item.tag = 11;
	item.representedObject = thumb.cell.position;
	NSUInteger before = thumb.showCount;
	[self fillBookmarks:thumb action:^{
		[self whilePageReadsAreSuspended:^{
			[thumb contextAction:item];
			XCTAssertEqual(thumb.showCount, before);
			XCTAssertFalse(thumb.cell.paired);
			XCTAssertFalse(self.viewer.hasSecondImage);
		}];
	}];
	XCTAssertEqual(thumb.showCount, before + 1);
	XCTAssertEqualObjects(thumb.status.stringValue, @"4-5/5");
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.nowPage, 4);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testLastPagePairingPublishesTheSameSpreadItRemembers
{
	[self.viewer setValue:PreferenceController.defaultKeyArray forKey:@"keyArray"];
	[self open:self.book];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer keyAction:[self navigationKey:'R' flags:NSEventModifierFlagShift]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue([[self.viewer valueForKey:@"marksArray"] containsObject:@"2-3"]);
	[self open:self.other];
	[self open:self.book];
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testCachedPagesOfAReplacedBookCannotCommitANewPair
{
	[self.viewer setValue:[NSClassFromString(@"cooViewer.ImageBufferCache") new] forKey:@"cacheArray"];
	[self.viewer setValue:@5 forKey:@"cacheSize"];
	[self open:self.book];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertNotNil([self.viewer co_cachedImageForIndex:1]);
	NSImage *last = self.viewer.image1;
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:self.book toPath:[self.book stringByAppendingString:@".old"] error:nil]);
	[self copyBook:@"A.zip"];
	[self.viewer co_performSwitchSingle];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqual(self.viewer.image1, last);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[]);
}

- (void)testLastPagePairingIsAtomicAcrossFailureCancellationAndRetry
{
	NSString *path = [self imageBookWithWidths:@[@600, @601, @602, @1300, @1500]];
	GatedImageLoader *loader = [self gatedLoaderForPath:path];
	[self open:path expectedPages:5];
	[self.viewer switchSingleWithPage:4];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertFalse(self.viewer.hasSecondImage);
	NSImage *last = self.viewer.image1;
	NSArray *saved = [[self.viewer valueForKey:@"marksArray"] copy];
	loader.unreadableItem = @"4.png";
	[self whilePageReadsAreSuspended:^{
		[self.viewer co_performSwitchSingle];
		XCTAssertNotNil([self.viewer valueForKey:@"readerLoad"]);
		XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], saved);
		XCTAssertEqual(self.viewer.image1, last);
	}];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], saved);
	XCTAssertEqual(self.viewer.image1, last);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertTrue(self.viewer.targetsLastPage);
	loader.unreadableItem = nil;
	[self whilePageReadsAreSuspended:^{
		[self.viewer co_performSwitchSingle];
		[self.viewer co_performSwitchSingle];
	}];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], saved);
	XCTAssertEqual(self.viewer.nowPage, 5);
	[self whilePageReadsAreSuspended:^{
		[self.viewer co_performSwitchSingle];
		[self.viewer goToFirst];
	}];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], saved);
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self whilePageReadsAreSuspended:^{ [self.viewer co_performSwitchSingle]; }];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.thumbnailAnchorPage, 5);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"4-5"]));
	[self.viewer co_performSwitchSingle];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.thumbnailAnchorPage, 4);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"4"]));
}

- (void)testThumbnailPairingMatchesOriginalImagesOnBothSidesOfThreshold
{
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *folder = [self imageBookWithWidths:@[@741, @600, @740, @739, @741, @600]];
	[self open:folder expectedPages:6];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	for (NSNumber *scale in @[@1, @2]) {
		thumb.grid.cellSize = NSMakeSize(210 * scale.intValue, 160 * scale.intValue);
		[thumb setmaxCacheCount:0];
		[thumb setmaxCacheCount:6];
		for (int pass = 0; pass < 2; ++pass) {
			for (int page = 1; page <= 6; ++page) {
				// An uncached jump keeps the previous spread visible until its originals arrive.
				[self.viewer goTo:page - 1 array:nil];
				[self.viewer waitForInFlightLoad];
				XCTAssertEqual([self.viewer displayedPositionAtIndex:0].index, page - 1);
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

- (NSBitmapImageRep *)bitmapForImage:(NSImage *)image
{
	NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
		pixelsWide:100 pixelsHigh:100 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
		isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
	[NSGraphicsContext saveGraphicsState];
	NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:pixels];
	[image drawInRect:NSMakeRect(0, 0, 100, 100) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
	[NSGraphicsContext restoreGraphicsState];
	return pixels;
}

- (CGFloat)grayInImage:(NSImage *)image atFraction:(CGFloat)x
{
	// Compare rendered colors in one space, including Generic Gray pages and Display P3 thumbnails.
	NSBitmapImageRep *pixels = [self bitmapForImage:image];
	NSColor *color = [pixels colorAtX:pixels.pixelsWide * x y:pixels.pixelsHigh / 2];
	XCTAssertNotNil(color);
	return [color colorUsingColorSpace:NSColorSpace.genericGrayColorSpace].whiteComponent;
}

- (void)checkThumbnailSectionBoundaryFromLeft:(BOOL)left
{
	[self.preferences setInteger:left ? 1 : 0 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *root = [self imageFolderWithWidths:@[@600]]; // Dark page at the root.
	[self addImage:@"A/2/2.png" width:600];
	[self addImage:@"A/2/3.png" width:600];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	ReadingThumbnails *thumb = [self attachTestGrid];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertNil([self.viewer.displayActions commandForAction:11]);
	[self.viewer switchBindWithPage:1];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual([[self.viewer valueForKey:@"marksArray"] count], 0U);
	NSMenuItem *pair = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(contextAction:) keyEquivalent:@""];
	pair.tag = COThumbnailToggleSpread;
	XCTAssertTrue(thumb.spreadButton.enabled);
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOn);
	for (NSNumber *requested in @[@YES, @NO]) {
		NSButton *sender = [NSButton new];
		sender.state = requested.intValue;
		[thumb comicMode:sender];
		[thumb showThumbnail:1];
		pair.representedObject = thumb.cell.position;
		XCTAssertFalse([thumb validateMenuItem:pair]);
		XCTAssertFalse(thumb.cell.paired);
		XCTAssertEqualObjects(thumb.cell.title, @"");
		XCTAssertEqualObjects(thumb.cell.representedObject, @"1.png");
		[thumb showThumbnailEndingAt:2];
		XCTAssertFalse(thumb.cell.paired);
		XCTAssertFalse(thumb.cell.position.cover);
		XCTAssertEqualObjects(thumb.cell.title, @"2");
		XCTAssertEqualObjects(thumb.cell.representedObject, @"2.png");
		[thumb showThumbnail:2];
		pair.representedObject = thumb.cell.position;
		XCTAssertEqual([thumb validateMenuItem:pair], requested.boolValue);
		XCTAssertEqual(thumb.cell.paired, requested.boolValue);
		[thumb showThumbnail:3];
		XCTAssertEqualObjects(thumb.cell.title, @"2");
	}
}

- (void)testThumbnailSectionBoundaryRightToLeft { [self checkThumbnailSectionBoundaryFromLeft:NO]; }
- (void)testThumbnailSectionBoundaryLeftToRight { [self checkThumbnailSectionBoundaryFromLeft:YES]; }

- (void)testChangingThresholdShowsCurrentPairInsteadOfPrefetchedNextPair
{
	[self.preferences setPersistentDomain:@{@"RememberBookSettings": @YES, @"OpenRecentLimit": @10,
		@"GoToLastPage": @1, @"BufferingMode": @0, @"SingleSetting": @740} forName:self.suite];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	[self open:[self imageBookWithWidths:@[@600, @600, @741, @600, @600]] expectedPages:5];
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
			[self grayInImage:thumb.renderedCell atFraction:fraction.doubleValue], 0.02);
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
	XCTAssertNotNil(self.viewer.image1);
	XCTAssertGreaterThanOrEqual(self.viewer.bufferedImageCount, 1); // The next photo is ready.
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performSwitchSingle];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testDateSortedPhotosNavigateInOrderAndCanBePaired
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
	[self openPhoto:[folder stringByAppendingPathComponent:@"2.png"] expectedPages:4];
	XCTAssertNotNil(self.viewer.image1);
	XCTAssertGreaterThanOrEqual(self.viewer.bufferedImageCount, 1); // The next photo is ready.
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual([self.viewer.image1 size].width, 602);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual([self.viewer.image1 size].width, 604);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual([self.viewer.image1 size].width, 603);
	[self.viewer prevPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual([self.viewer.image1 size].width, 604);
	[self.viewer arrangeReaderDescending:YES page:0];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual([self.viewer.image1 size].width, 601);
	[self.viewer co_performSwitchSingle];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual([self.viewer.image2 size].width, 603);
	COImageLoader *loader = [self.viewer valueForKey:@"imageLoader"];
	XCTAssertEqualObjects([loader.pathArray valueForKey:@"lastPathComponent"], (@[@"1.png", @"3.png", @"4.png", @"2.png"]));
}

- (void)testThumbnailAndFullPageCachesFollowTheImageThroughResortingAndResizing
{
	Class cache = NSClassFromString(@"cooViewer.ImageBufferCache");
	XCTAssertNotNil(cache);
	[self.viewer setValue:[cache new] forKey:@"cacheArray"];
	[self.viewer setValue:@6 forKey:@"cacheSize"];
	[self open:[self imageBookWithWidths:@[@601, @602, @603, @604, @605, @606]] expectedPages:6];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	// Page 6 is not on screen or in the two-page lookahead.
	NSImage *last = [thumb loadImage:5];
	XCTAssertEqual([thumb loadImage:5], last);
	[self.viewer goTo:5 array:nil];
	[self.viewer waitForInFlightLoad];
	NSImage *full = self.viewer.image1;
	XCTAssertEqual(full.representations.firstObject.pixelsWide, 606);
	XCTAssertEqual(full.representations.firstObject.pixelsHigh, 1000);
	XCTAssertEqualWithAccuracy([self grayInImage:last atFraction:0.5], [self grayInImage:full atFraction:0.5], 0.02);
	[thumb showThumbnail:1];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"2.png | 1.png");
	[self.viewer arrangeReaderDescending:YES page:0];
	[self.viewer waitForInFlightLoad];
	[thumb showThumbnail:1];
	XCTAssertEqualObjects(thumb.cell.representedObject, @"5.png | 6.png");
	XCTAssertEqual([thumb loadImage:0], last);
	XCTAssertEqualWithAccuracy([self grayInImage:thumb.renderedCell atFraction:0.75],
		[self grayInImage:self.viewer.image1 atFraction:0.5], 0.02);
	XCTAssertEqualWithAccuracy([self grayInImage:thumb.renderedCell atFraction:0.25],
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

- (NSString *)switchbackMenuTitle
{
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	item.tag = COViewerSwitchback;
	[self.viewer validateMenuItem:item];
	return item.title;
}

- (void)rememberHere { [self invokeNavigationItem:COViewerRememberPosition]; }
- (void)switchback
{
	[self invokeNavigationItem:COViewerSwitchback];
	[self.viewer waitForInFlightLoad];
}

- (void)whilePageReadsAreSuspended:(void (^)(void))action
{
	[self.viewer waitForInFlightLoad];
	NSOperationQueue *queue = [self.viewer valueForKey:@"lookaheadQueue"];
	queue.suspended = YES;
	@try {
		[[self.viewer.readingSequence.loader.requests valueForKey:@"recent"] removeAllObjects];
		action();
	} @finally {
		queue.suspended = NO;
	}
	[self.viewer waitForInFlightLoad];
}

- (void)testPendingSwitchbackDoesNotBecomeTheBaseForASkipOrAChangeOfReadingMode
{
	[self open:[self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605,@606,@607]] expectedPages:8];
	[self rememberHere];
	[self.viewer goTo:3 array:nil];
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		XCTAssertEqual(self.viewer.navigationPageIndex, 3);
		[self.viewer co_performSkip:2];
	}];
	XCTAssertEqual(self.viewer.nowPage, 6);
	[self.viewer goTo:3 array:nil];
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		[self.viewer changeReaderMode:2];
	}];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 4);
}

- (void)testPairingWhileSwitchbackIsPendingActsOnTheVisibleSpread
{
	[self open:[self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]] expectedPages:6];
	[self rememberHere];
	[self.viewer goTo:2 array:nil];
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		[self.viewer co_performSwitchSingle];
	}];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testSwitchbackRestoresAnExplicitEndSelectionInBothDirections
{
	[self open:[self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]] expectedPages:6];
	[self rememberHere];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.thumbnailAnchorPage, 6);
	[self switchback];
	XCTAssertEqual(self.viewer.thumbnailAnchorPage, 1);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertTrue(self.viewer.targetsLastPage);
	XCTAssertEqual(self.viewer.thumbnailAnchorPage, 6);
	[self.viewer goToLast];
	[self rememberHere];
	[self open:self.other];
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertTrue(self.viewer.targetsLastPage);
	XCTAssertEqual(self.viewer.thumbnailAnchorPage, 6);
}

- (void)testLeavingShuffleWhileSwitchbackIsPendingKeepsTheVisibleItem
{
	[self open:[self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]] expectedPages:6];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	[self rememberHere];
	[self.viewer goTo:3 array:nil];
	[self.viewer waitForInFlightLoad];
	NSString *visible = [self.viewer displayedPositionAtIndex:0].item;
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		NSMenuItem *shuffle = [NSMenuItem new];
		shuffle.tag = 1;
		[self.viewer changeSortModeMenu:shuffle];
	}];
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, visible);
	XCTAssertEqual(self.rememberedRange.length, 0U);
}

- (void)testAnUncommittedSwitchbackIsNotSavedAsReadingProgress
{
	[self open:[self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]] expectedPages:6];
	[self rememberHere];
	[self.viewer goTo:3 array:nil];
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		XCTAssertEqual([self.viewer restorePageForCurrentDisplay], 3);
		[self invokeNavigationItem:COViewerSwitchback];
	}];
	XCTAssertEqual(self.viewer.nowPage, 4);
}

- (void)testSwitchbackBetweenBooksKeepsTheReaderWhenNormalOpensShowThumbnails
{
	[self open:self.book];
	[self rememberHere];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	thumb.visibleWindow.closesPanel = YES;
	thumb.visibleWindow.closeCount = 1;
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self.preferences setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	[self open:self.other];
	XCTAssertEqual(thumb.showCount, 1U);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqual(thumb.showCount, 1U);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	XCTAssertEqual(thumb.showCount, 1U);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSwitchbackRetractsADeferredStepAwayFromAnUnpaintedMark
{
	[self open:[self imageBookWithWidths:@[@600,@601,@602,@603]] expectedPages:4];
	[self whilePageReadsAreSuspended:^{
		[self.viewer arrangeReader:1 page:0];
		[self rememberHere];
		[self.viewer co_performNextPage];
		[self invokeNavigationItem:COViewerSwitchback];
	}];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue(NSEqualRanges(self.rememberedRange, NSMakeRange(0, 2)));
}

- (void)testSwitchbackToAnUnpaintedWidePageDoesNotRequireItsUnusedNeighbor
{
	NSString *root = [self imageBookWithWidths:@[@1200,@1201,@1202,@1203,@1204,@1205]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:6];
	for (NSNumber *fromEnd in @[@NO,@YES]) {
		loader.unreadableItem = nil;
		[self whilePageReadsAreSuspended:^{
			[self.viewer arrangeReader:1 page:0];
			if (fromEnd.boolValue) [self.viewer goToLast];
			[self rememberHere];
			[self.viewer goTo:2 array:nil];
		}];
		XCTAssertEqual(self.viewer.nowPage, 3);
		loader.unreadableItem = [self.viewer.readingSequence.items[fromEnd.boolValue ? 4 : 1] lastPathComponent];
		[[loader.requests valueForKey:@"recent"] removeAllObjects];
		[self switchback];
		XCTAssertEqual(self.viewer.nowPage, fromEnd.boolValue ? 6 : 1);
		XCTAssertFalse(self.viewer.hasSecondImage);
		XCTAssertEqual(self.rememberedRange.length, 1U);
		[self switchback];
		XCTAssertEqual(self.viewer.nowPage, 3);
	}
}

- (void)testSwitchbackKeyboardPublishesOnlyTheLatestRequestOnTheMainQueue
{
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	[self open:[self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]] expectedPages:6];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	[self.viewer keyAction:[self navigationKey:'c' flags:NSEventModifierFlagOption]];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	COReadingSession *session = [self.viewer valueForKey:@"readingSession"];
	[self.viewer keyAction:[self navigationKey:'c' flags:0]];
	XCTAssertNotNil(session.pending.sequence);
	[session.pending waitUntilFinished];
	// Supersede a successful decode before its queued publication runs.
	[self.viewer keyAction:[self navigationKey:'c' flags:NSEventModifierFlagOption]];
	[self.viewer goTo:4 array:nil];
	[self.viewer waitForInFlightLoad];
	for (NSNumber *target in @[@3, @5]) {
		[self.viewer keyAction:[self navigationKey:'c' flags:0]];
		XCTAssertNotNil(session.pending);
		XCTestExpectation *published = [self expectationForPredicate:[NSPredicate predicateWithBlock:^BOOL(id value, NSDictionary *bindings) {
			return ![(COReadingSession *)value pending];
		}] evaluatedWithObject:session handler:nil];
		[self waitForExpectations:@[published] timeout:5];
		XCTAssertEqual(self.viewer.nowPage, target.intValue);
		XCTAssertTrue(self.viewer.hasSecondImage);
	}
}

- (void)testShuffledBookHistoryUsesThePageInTheNormalReadingOrder
{
	NSString *book = [self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605,@606,@607]];
	[self open:book expectedPages:8];
	[self.viewer changeReaderMode:2];
	[self.viewer arrangeReaderDescending:YES page:0];
	[self.viewer waitForInFlightLoad];
	NSArray *normal = self.viewer.readingSequence.items;
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	NSArray *shuffled = self.viewer.readingSequence.items;
	int index = 0;
	while (index < 7 && [shuffled[index] isEqual:normal[index]]) index++;
	[self.viewer goTo:index array:nil];
	[self.viewer waitForInFlightLoad];
	NSString *selected = [self.viewer displayedPositionAtIndex:0].item;
	[self rememberHere];
	[self open:self.other];
	int page = (int)[normal indexOfObject:selected];
	XCTAssertEqualObjects([self.viewer searchFromRecentItems:book index:NULL][@"page"], @(page));
	[self loadBook:^{ [self switchback]; } expectedPages:8];
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @(index));
	[self open:self.other];
	[self open:book expectedPages:8];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, normal);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, selected);
}

- (void)testThumbnailShufflePreservesBookBookmarkDestinationsThroughSwitchbackAndReopen
{
	NSString *book = [self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605,@606,@607]];
	[self open:book expectedPages:8];
	NSArray *normal = self.viewer.readingSequence.items;
	for (int page = 1; page <= 8; page++) [self.viewer addBookmarkWithPage:page];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:3];
	[thumb installSortControls];
	[self chooseOrder:1 inGrid:thumb];
	NSArray *shuffled = self.viewer.readingSequence.items;
	for (int i = 0; i < 8; i++) {
		int index = [self.viewer.bookmarkArray[i][@"page"] intValue] - 1;
		XCTAssertEqualObjects(shuffled[index], normal[i]);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
	int destination = 0;
	while (destination < 7 && [normal[destination] isEqual:shuffled[destination]]) destination++;
	NSString *selected = shuffled[destination];
	for (int page = 1; page <= 8; page++) [self.viewer removeBookmarkWithPage:page];
	[self.viewer addBookmarkWithPage:destination + 1];
	[self rememberHere];
	[self open:self.other];
	NSDictionary *settings = [self.viewer searchFromBookSettings:book key:NULL];
	int page = [settings[@"bookmarks"][0][@"page"] intValue];
	XCTAssertEqualObjects(normal[page - 1], selected);
	[self loadBook:^{ [self switchback]; } expectedPages:8];
	XCTAssertTrue([self.viewer isBookmarkedPage:destination + 1]);
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertTrue([self.viewer isBookmarkedPage:(int)[normal indexOfObject:selected] + 1]);
	[self open:self.other];
	[self open:book expectedPages:8];
	XCTAssertTrue([self.viewer isBookmarkedPage:(int)[normal indexOfObject:selected] + 1]);
}

- (void)testTemporaryShufflePairingsCannotReplaceTheBooksSavedPairings
{
	NSString *book = [self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]];
	[self open:book expectedPages:6];
	[self.viewer co_performSwitchSingle];
	XCTAssertFalse(self.viewer.hasSecondImage);
	NSArray *original = [[self.viewer valueForKey:@"marksArray"] copy];
	[self.viewer arrangeReader:1 page:2];
	[self.viewer waitForInFlightLoad];
	[self.viewer co_performSwitchSingle];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self rememberHere];
	[self open:self.other];
	XCTAssertEqualObjects([self.viewer searchFromBookSettings:book key:NULL][@"marks"], original);
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], original);
	[self open:self.other];
	[self open:book expectedPages:6];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], original);
}

- (ReadingThumbnails *)browseMarkedArchiveFromItsFolder
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:1];
	[self open:self.directory expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *cover = [grid.grid cellAtRow:0 column:2];
	XCTAssertEqualObjects(cover.position.item, self.book);
	[self explore:grid action:^{ [grid action:[self navigationKey:cover.positionKey flags:0]]; } count:3];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"01.png", @"02.png", @"03.png"]));
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"03.png", @"02.png", @"01.png"]));
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"01.png"]));
	return grid;
}

- (void)testReversingAnExploredArchiveKeepsTheSameBookmarkInTheFilterAndOnReopen
{
	ReadingThumbnails *grid = [self browseMarkedArchiveFromItsFolder];
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self open:self.book];
	XCTAssertTrue(self.viewer.sortDescending);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertEqualObjects(self.viewer.readingSequence.items.lastObject.lastPathComponent, @"01.png");
}

- (void)testAReversedExploredBookCanBeOpenedWithoutRememberingTheOrder
{
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	ReadingThumbnails *grid = [self browseMarkedArchiveFromItsFolder];
	COThumbnailCell *marked = [grid.grid cellAtRow:0 column:2];
	[self loadBook:^{ [grid action:[self navigationKey:marked.positionKey flags:0]]; } expectedPages:3];
	[self.viewer setValue:nil forKey:@"thumController"];
	XCTAssertTrue(self.viewer.sortDescending);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"01.png");
	[self.viewer addBookmarkWithPage:1];
	[self open:self.other];
	[self open:self.book];
	XCTAssertFalse(self.viewer.sortDescending);
	XCTAssertEqualObjects([self.viewer.bookmarkArray valueForKey:@"page"], (@[@"1", @"3"]));
}

- (void)testPDFBookmarkAndUndoKeepTheSamePageAcrossTemporaryDescendingAndShuffle
{
	NSString *pdf = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	[self open:pdf];
	NSArray *normal = self.viewer.readingSequence.items;
	[self.viewer addBookmarkWithPage:1];
	[self.viewer.displayActions selectSort:5];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertTrue([self.viewer removeBookmarkWithPage:3]);
	[self.viewer.bookmarkUndoManager undo];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self.viewer.displayActions selectSort:1];
	[self.viewer waitForInFlightLoad];
	int page = (int)[self.viewer.readingSequence.items indexOfObject:normal.firstObject] + 1;
	XCTAssertTrue([self.viewer isBookmarkedPage:page]);
	[self.viewer.displayActions selectSort:1];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self.viewer goTo:0 array:nil];
	[self.viewer waitForInFlightLoad];
	[self open:self.other];
	[self open:pdf];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, normal.lastObject);
}

- (void)testArchiveBookmarkReversedInPlaceTracksTheFileThroughUndoResetAndReopen
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:1];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"01.png"]));
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self.viewer.bookmarkUndoManager undo];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	[self.viewer.bookmarkUndoManager redo];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self open:self.other];
	[self open:self.book];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self.viewer deleteSettings:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self open:self.other];
	[self open:self.book];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testChangingSavedOrderDuringShuffleKeepsPendingSingleAndPairOnTheSameFiles
{
	NSString *book = [self imageBookWithWidths:@[@600,@601,@602,@1001,@1002,@605]];
	[self open:book expectedPages:6];
	NSArray *normal = self.viewer.readingSequence.items;
	[self.viewer switchBindWithPage:4];
	[self.viewer switchSingleWithPage:6];
	[self.viewer.displayActions selectSort:1];
	[self.viewer waitForInFlightLoad];
	COSaveReadingDefaults(self.preferences, (COReadingSettings){0, 0, YES});
	[self.viewer applyReadingDefaultsResettingOverrides:NO];
	[self.viewer.displayActions selectSort:1];
	[self.viewer waitForInFlightLoad];
	[self checkReversedSpreadAndSingle:normal];
	[self open:self.other];
	[self open:book expectedPages:6];
	[self checkReversedSpreadAndSingle:normal];
}

- (void)checkReversedSpreadAndSingle:(NSArray *)normal
{
	XCTAssertTrue(self.viewer.sortDescending);
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, normal[5]);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, normal[4]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, normal[3]);
}

- (void)testTemporaryDocumentReversalDoesNotRenumberTheSavedSpread
{
	NSString *book = [self imageBookWithWidths:@[@600,@601,@602,@1001,@1002,@605]];
	[self open:book expectedPages:6];
	NSArray *normal = self.viewer.readingSequence.items;
	[self.viewer switchBindWithPage:4];
	[self.viewer switchSingleWithPage:6];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	[self.viewer.displayActions selectSort:5];
	[self.viewer waitForInFlightLoad];
	[self checkReversedSpreadAndSingle:normal];
	[self open:self.other];
	[self open:book expectedPages:6];
	XCTAssertFalse(self.viewer.sortDescending);
	[self.viewer goTo:3 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, normal[3]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, normal[4]);
}

- (void)testChangingTheNormalBookOrderDuringShufflePreservesBookmarksAndReadingProgress
{
	NSString *book = [self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]];
	[self open:book expectedPages:6];
	NSArray *normal = self.viewer.readingSequence.items;
	[self.viewer addBookmarkWithPage:2];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	NSArray *shuffled = self.viewer.readingSequence.items;
	[self.viewer goTo:(int)[shuffled indexOfObject:normal[3]] array:nil];
	[self.viewer waitForInFlightLoad];
	COSaveReadingDefaults(self.preferences, (COReadingSettings){0, 0, YES});
	[self.viewer applyReadingDefaultsResettingOverrides:NO];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, shuffled);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, normal[3]);
	[self open:self.other];
	[self open:book expectedPages:6];
	XCTAssertTrue(self.viewer.sortDescending);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, normal[3]);
	XCTAssertTrue([self.viewer isBookmarkedPage:5]);
}

- (void)testReversingTheSameDocumentInTwoWindowsKeepsTheLatestBookmarkOnItsPage
{
	[self open:self.book];
	[self.viewer addBookmarkWithPage:2];
	NSMutableDictionary *record = [[self.preferences dictionaryForKey:@"BookSettings"][@"A.zip"] mutableCopy];
	record[@"sortDescending"] = @YES;
	record[@"bookmarks"] = @[@{@"page": @"3", @"name": @"01.png"}];
	[self.preferences setObject:@{@"A.zip": record} forKey:@"BookSettings"];
	[self.viewer.displayActions selectSort:5];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.bookmarkArray, record[@"bookmarks"]);
	XCTAssertFalse(self.viewer.bookmarkUndoManager.canUndo);
	[self open:self.other];
	[self open:self.book];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertEqualObjects(self.viewer.readingSequence.items.lastObject.lastPathComponent, @"01.png");
}

- (void)testReversingSavedOrderDuringShuffleUsesTheLatestBookmarkNamesAndPages
{
	[self open:self.book];
	NSArray *order = self.viewer.readingSequence.items;
	[self.viewer addBookmarkWithPage:2];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	NSMutableDictionary *current = [[self.preferences dictionaryForKey:@"BookSettings"][@"A.zip"] mutableCopy];
	current[@"bookmarks"] = @[@{@"page": @"1", @"name": @"latest"}, @{@"page": @"50", @"name": @"missing"}];
	[self.preferences setObject:@{@"A.zip": current} forKey:@"BookSettings"];
	COSaveReadingDefaults(self.preferences, (COReadingSettings){0, 0, YES});
	[self.viewer applyReadingDefaultsResettingOverrides:NO];
	NSArray *saved = [self.preferences dictionaryForKey:@"BookSettings"][@"A.zip"][@"bookmarks"];
	XCTAssertEqualObjects(saved[0], (@{@"page": @"3", @"name": @"latest"}));
	XCTAssertEqualObjects(saved[1], current[@"bookmarks"][1]);
	XCTAssertTrue([self.viewer isBookmarkedPage:(int)[self.viewer.readingSequence.items indexOfObject:order.firstObject] + 1]);
	XCTAssertEqualObjects(self.viewer.bookmarkArray.firstObject[@"name"], @"latest");
	[self open:self.other];
	[self open:self.book];
	XCTAssertEqualObjects(self.viewer.bookmarkArray, saved);
}

- (void)testShuffleReflectsBookmarkEditsInTheGridAndResetsWithoutStaleNumbers
{
	[self open:self.book];
	NSArray *normal = self.viewer.readingSequence.items;
	[self.viewer addBookmarkWithPage:1];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	NSTableColumn *page = [[NSTableColumn alloc] initWithIdentifier:@"page"];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(marks.numberOfRows, 1);
		[marks.dataSource tableView:marks setObjectValue:@2 forTableColumn:page row:0];
		return YES;
	};
	[self.viewer editBookmark:nil];
	int shown = (int)[self.viewer.readingSequence.items indexOfObject:normal[1]];
	XCTAssertTrue([self.viewer isBookmarkedPage:shown + 1]);
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	shown = (int)[self.viewer.readingSequence.items indexOfObject:normal[1]];
	XCTAssertTrue([self.viewer isBookmarkedPage:shown + 1]);
	[self.viewer deleteSettings:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, normal);
}

- (void)testSwitchbackRestoresPairingsMadeAfterRememberingInTheSameShuffle
{
	NSString *book = [self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]];
	[self open:book expectedPages:6];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	[self rememberHere];
	[self.viewer goTo:3 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer co_performSwitchSingle];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self open:self.other];
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	[self.viewer goTo:3 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer deleteSettings:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual([[self.viewer valueForKey:@"marksArray"] count], 0U);
}

- (void)testBookShuffleMapsEveryOccurrenceAndPreservesUnavailableBookmarks
{
	NSArray *pages = @[@"A", @"B", @"A", @"C"];
	NSArray *display = @[@"B", @"A", @"C", @"A"];
	COBookShuffle *shuffle = [[COBookShuffle alloc] initWithOrderedPages:pages descending:NO displayedPages:display pairings:@[]];
	NSArray *marks = @[@{@"page": @1}, @{@"page": @"2"}, @{@"page": @"3"}, @{@"page": @4},
		@{@"page": @"5"}, @{@"page": @"2", @"unresolvedImagePage": @YES}];
	NSArray *mapped = [shuffle bookmarksForDisplay:marks];
	XCTAssertEqualObjects([mapped valueForKey:@"page"], (@[@2, @"1", @"4", @3, @"5", @"2"]));
	XCTAssertEqualObjects([shuffle bookmarksForSaving:mapped], marks);
	XCTAssertEqualObjects(COPathsInSavedOrder(pages, @[@"A"], YES), pages);
}

- (void)testShuffledPDFSavedProgressIgnoresAnUnrememberedDescendingOrder
{
	NSString *pdf = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	[self.viewer setValue:@YES forKey:@"alwaysRememberLastPage"];
	[self.viewer setValue:@0 forKey:@"openRecentLimit"];
	[self open:pdf];
	NSArray *normal = self.viewer.readingSequence.items;
	[self.viewer arrangeReaderDescending:YES page:0];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	int index = (int)[self.viewer.readingSequence.items indexOfObject:normal.lastObject];
	[self.viewer goTo:index array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmarkWithPage:index + 1];
	[self closeBook];
	[self open:pdf];
	XCTAssertFalse(self.viewer.sortDescending);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, normal.lastObject);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
}

- (void)testSwitchbackRemembersTheFirstShuffledSpreadBeforeDecodingAndBeforeADeferredStep
{
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	[self open:[self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]] expectedPages:6];
	[self whilePageReadsAreSuspended:^{
		[self.viewer arrangeReader:1 page:0];
		XCTAssertNil(self.viewer.image1);
		[self.viewer keyAction:[self navigationKey:'c' flags:NSEventModifierFlagOption]];
		[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	}];
	NSArray *order = self.viewer.readingSequence.items;
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.viewer keyAction:[self navigationKey:'c' flags:0]];
	// A repeat from the left arrow pressed before switchback cannot cancel the jump.
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0 repeating:YES]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, order[0]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, order[1]);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 5);
}

- (void)testSwitchbackResolvesAnInterruptedShuffledSpreadUsingTheOriginalPairingRules
{
	[self open:[self imageBookWithWidths:@[@1200,@1201,@1202,@1203,@1204]] expectedPages:5];
	[self whilePageReadsAreSuspended:^{
		[self.viewer arrangeReader:1 page:0];
		XCTAssertNil(self.viewer.image1);
		[self rememberHere];
		[self.viewer goTo:3 array:nil];
	}];
	XCTAssertEqual(self.viewer.nowPage, 4);
	[self.viewer setValue:@1500 forKey:@"singleSetting"];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertTrue(NSEqualRanges(self.rememberedRange, NSMakeRange(0, 1)));
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 4);
}

- (void)testSwitchbackAcceptsTheKeyboardAndMenuBeforeShuffledPhotoPixelsArrive
{
	[self enableSiblingKeys];
	NSString *root = [self imageFolderWithWidths:@[@610,@620,@630,@640]];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:4];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	item.target = self.viewer;
	[self whilePageReadsAreSuspended:^{
		[self.viewer arrangeReader:1 page:0];
		XCTAssertNil(self.viewer.image1);
		item.tag = COViewerRememberPosition;
		XCTAssertTrue([self.viewer validateMenuItem:item]);
		[self.viewer keyAction:[self navigationKey:'c' flags:NSEventModifierFlagOption]];
		item.tag = COViewerSwitchback;
		XCTAssertTrue([self.viewer validateMenuItem:item]);
		[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	}];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer keyAction:[self navigationKey:'c' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, self.viewer.readingSequence.items.firstObject);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testSwitchbackCannotOverwriteANewerMarkOrNavigationDuringARead
{
	[self open:self.book];
	[self rememberHere];
	[self.viewer goTo:2 array:nil];
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		[self rememberHere];
	}];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(NSEqualRanges(self.rememberedRange, NSMakeRange(2, 1)));
	[self.viewer goToFirst];
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		[self invokeNavigationItem:COViewerSwitchback];
	}];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		[self.viewer co_performHalfNext];
	}];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testSwitchbackRecordsTheVisibleShelfCenterAtBothEndsOfAMove
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:10];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer goTo:3 array:nil];
	[self waitForShelf];
	[self.viewer co_performNextPage];
	[view advance:0.035];
	XCTAssertTrue(view.isShelfMoving);
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 4);
	XCTAssertEqual([view visibleShelfIndexForSlot:COShelfCenter], 3);
	[self rememberHere];
	[view advance:0.3];
	[self waitForShelf];
	[self.viewer co_performNextPage];
	[view advance:0.035];
	XCTAssertEqual([view visibleShelfIndexForSlot:COShelfCenter], 4);
	[self switchback];
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 3);
	[self switchback];
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 4);
}

- (void)testSwitchbackFindsTheSelectedItemThroughALinkedParentWithoutWaitingForTheCover
{
	NSString *root = [self shelfWithBooks:5];
	NSString *link = [self.directory stringByAppendingPathComponent:@"Linked"];
	XCTAssertTrue([NSFileManager.defaultManager createSymbolicLinkAtPath:link withDestinationPath:self.directory error:nil]);
	[self open:[link stringByAppendingPathComponent:root.lastPathComponent] expectedPages:5];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer goTo:1 array:nil];
	[self rememberHere];
	[self.viewer goTo:4 array:nil];
	[self whilePageReadsAreSuspended:^{
		[self invokeNavigationItem:COViewerSwitchback];
		XCTAssertEqual(self.viewer.co_firstImagePageIndex, 1);
	}];
	[self switchback];
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 4);
}

- (void)testSwitchbackPreservesBothShuffledOrdersAndSpreadsAcrossAnArchiveAndAPDF
{
	NSString *pdf = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	[self open:self.book];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	NSArray *bookOrder = self.viewer.readingSequence.items;
	[self rememberHere];
	[self open:pdf];
	[self.viewer arrangeReader:1 page:1];
	[self.viewer waitForInFlightLoad];
	NSArray *pdfOrder = self.viewer.readingSequence.items;
	for (int i = 0; i < 2; i++) {
		[self loadBook:^{ [self switchback]; }];
		XCTAssertEqual(self.viewer.sortMode, 1);
		XCTAssertEqualObjects(self.viewer.readingSequence.items, bookOrder);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, bookOrder[0]);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, bookOrder[1]);
		[self loadBook:^{ [self switchback]; }];
		XCTAssertEqual(self.viewer.sortMode, 1);
		XCTAssertEqualObjects(self.viewer.readingSequence.items, pdfOrder);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, pdfOrder[1]);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, pdfOrder[2]);
	}
	[self open:self.book];
	XCTAssertEqual(self.viewer.sortMode, 0);
}

- (void)testSwitchbackKeepsFolderAndPhotoShuffleSeparateAndAppendsNewItems
{
	NSString *root = [self imageFolderWithWidths:@[@601,@602,@603,@604,@605]];
	[self open:root expectedPages:5];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer goTo:2 array:nil];
	NSArray *shelf = self.viewer.readingSequence.items;
	[self rememberHere];
	[self openPhoto:shelf[2] expectedPages:5];
	XCTAssertEqual(self.viewer.sortMode, 0);
	[self.viewer arrangeReader:1 page:3];
	[self.viewer waitForInFlightLoad];
	NSArray *photos = self.viewer.readingSequence.items;
	NSString *extra = [root stringByAppendingPathComponent:@"0.png"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:photos[0] toPath:extra error:nil]);
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, [shelf arrayByAddingObject:extra]);
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 2);
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, [photos arrayByAddingObject:extra]);
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 3);
	[self openPhoto:extra expectedPages:6];
	XCTAssertEqual(self.viewer.sortMode, 0);
	[self open:root expectedPages:6];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, [shelf arrayByAddingObject:extra]);
}

- (void)testSwitchbackRejectsAnUnreadableShuffledSpreadBeforeReplacingTheBookOrHistory
{
	NSString *book = [self imageBookWithWidths:@[@600,@601,@602,@603]];
	[self open:book expectedPages:4];
	[self.viewer arrangeReader:1 page:0];
	[self.viewer waitForInFlightLoad];
	NSArray *order = self.viewer.readingSequence.items;
	[self rememberHere];
	[self open:self.other];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	NSImage *visible = self.canvas.image;
	NSDictionary *settings = [self.preferences persistentDomainForName:self.suite];
	NSData *original = [NSData dataWithContentsOfFile:book];
	// Rewrite in place with the same names and file ID. Only the second
	// remembered page is unreadable; the book can still be opened normally.
	NSString *damaged = [self.directory stringByAppendingPathComponent:@"damaged.cbz"];
	XCTAssertTrue([original writeToFile:damaged atomically:NO]);
	NSString *page = [self.directory stringByAppendingPathComponent:[order[1] lastPathComponent]];
	XCTAssertTrue([@"broken" writeToFile:page atomically:NO encoding:NSUTF8StringEncoding error:nil]);
	NSTask *zip = [NSTask new];
	zip.launchPath = @"/usr/bin/zip";
	zip.arguments = @[@"-qj", damaged, page];
	[zip launch];
	[zip waitUntilExit];
	XCTAssertEqual(zip.terminationStatus, 0);
	NSDictionary *identity = COBookFileIdentity(book);
	XCTAssertTrue([[NSData dataWithContentsOfFile:damaged] writeToFile:book atomically:NO]);
	XCTAssertEqualObjects(COBookFileIdentity(book), identity);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	XCTAssertEqual(self.canvas.image, visible);
	XCTAssertEqualObjects([self.preferences persistentDomainForName:self.suite], settings);
	XCTAssertTrue([original writeToFile:book atomically:NO]);
	[self loadBook:^{ [self switchback]; } expectedPages:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testSwitchbackRejectsAStalePreparedBookAfterRememberingAgain
{
	[self open:self.book];
	[self rememberHere];
	[self open:self.other];
	XCTestExpectation *ready = [self expectationWithDescription:@"prepared jump"];
	__block NSDictionary *stale = nil;
	self.viewer.interceptLoad = ^(NSDictionary *info) {
		stale = info;
		[ready fulfill];
	};
	[self invokeNavigationItem:COViewerSwitchback];
	[self waitForExpectationsWithTimeout:5 handler:nil];
	self.viewer.interceptLoad = nil;
	self.viewer.opened = nil;
	XCTAssertTrue(self.viewer.isOpeningBook);
	[self rememberHere];
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer openPageLoadDidFinish:stale];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	[self switchback];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testSwitchbackDoesNotReplaceAnUnpaintedSourceWhenItsJumpIsRetracted
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageFolderWithWidths:@[@601,@602,@603,@604]];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:4];
	[self whilePageReadsAreSuspended:^{
		[self.viewer arrangeReader:1 page:0];
		[self rememberHere];
		[self.viewer goTo:2 array:nil];
		[self invokeNavigationItem:COViewerSwitchback];
		// While both reads are still blocked, a newer mark belongs to
		// the current selection, never the pending switchback destination.
		[self rememberHere];
	}];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(NSEqualRanges(self.rememberedRange, NSMakeRange(2, 1)));
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testSwitchbackRetractsAMovingShelfBeforeTheCenterChanges
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:8];
	[self.viewer goTo:3 array:nil];
	[self waitForShelf];
	[self rememberHere];
	[self.viewer co_performNextPage];
	[view advance:0.035];
	XCTAssertEqual([view visibleShelfIndexForSlot:COShelfCenter], 3);
	[self switchback];
	[view advance:0.3];
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 3);
}

- (void)testSwitchbackDoesNotClearTheLastPageAnchorWhenTheDestinationCannotBeRead
{
	NSString *root = [self imageBookWithWidths:@[@600,@601,@602,@603,@604,@605]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:6];
	[self rememberHere];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(self.viewer.targetsLastPage);
	loader.unreadableItem = @"2.png";
	[[loader.requests valueForKey:@"recent"] removeAllObjects];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertTrue(self.viewer.targetsLastPage);
	XCTAssertEqual(self.viewer.thumbnailAnchorPage, 6);
	loader.unreadableItem = nil;
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertFalse(self.viewer.targetsLastPage);
}

- (void)testLegacyShelfBookmarkUsesItsAliasWhenAReplacementOccupiesTheStoredPath
{
	NSString *root = [self shelfWithBooks:3];
	[self open:root];
	NSMutableDictionary *legacy = [[self.viewer shelfItemAtIndex:1] mutableCopy];
	NSString *original = legacy[@"temppath"];
	// On volumes without a persistent file number, only the alias knows
	// that the item has moved. The old path is now a different book.
	[legacy removeObjectForKey:@"fileIdentity"];
	legacy[@"temppath"] = [self.viewer shelfItemAtIndex:0][@"temppath"];
	[self loadBook:^{
		[self.viewer openBookAtPath:root bookmark:@{@"shelfItem":legacy} settings:@{@"shelfReadSubFolder":@NO}];
	}];
	XCTAssertEqualObjects(self.viewer.readingSequence.items[self.viewer.co_firstImagePageIndex], original);
}

- (void)testSwitchbackCanSelectAnUnloadedFolderItemEvenWhenItsCoverIsBroken
{
	NSString *root = [self shelfWithBooks:6];
	NSString *broken = [root stringByAppendingPathComponent:@"07.cbz"];
	XCTAssertTrue([@"broken" writeToFile:broken atomically:NO encoding:NSUTF8StringEncoding error:nil]);
	[self open:root expectedPages:7];
	[self waitForShelf];
	NSOperationQueue *queue = [self.viewer valueForKey:@"coverQueue"];
	queue.suspended = YES;
	@try {
		[self.viewer goTo:6 array:nil];
		XCTAssertNil(self.viewer.image1);
		[self rememberHere];
		[self.viewer goToFirst];
		[self switchback];
		XCTAssertEqual(self.viewer.co_firstImagePageIndex, 6);
		XCTAssertNil(self.viewer.image1);
		[self switchback];
		XCTAssertEqual(self.viewer.co_firstImagePageIndex, 0);
	} @finally { queue.suspended = NO; }
	[self waitForShelf];
}

- (void)testSwitchbackRebasesShuffledPageNamesWhenThePDFIsRenamed
{
	NSString *sample = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	NSString *path = [self.directory stringByAppendingPathComponent:@"reader.pdf"];
	NSString *moved = [self.directory stringByAppendingPathComponent:@"renamed.pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:sample toPath:path error:nil]);
	[self open:path];
	[self.viewer arrangeReader:1 page:1];
	[self.viewer waitForInFlightLoad];
	NSArray *order = [self.viewer.readingSequence.items valueForKey:@"lastPathComponent"];
	[self rememberHere];
	[self open:self.other];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:path toPath:moved error:nil]);
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:sample toPath:path error:nil]);
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, moved);
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects([self.viewer.readingSequence.items valueForKey:@"lastPathComponent"], order);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testSwitchbackRestoresTheScrollPositionInTheSameDisplayMode
{
	[self open:[self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600]] expectedPages:6];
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
	[self open:[self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600, @600, @600]] expectedPages:8];
	[self switchback]; // No remembered position yet.
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer co_performHalfNext];
	[self rememberHere]; // 2–3
	[self switchback]; // Nothing to return to yet.
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer goTo:5 array:nil]; // 6–7
	[self.viewer waitForInFlightLoad];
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
	[self open:[self imageBookWithWidths:@[@1200, @600, @600, @600, @600]] expectedPages:5];
	[self.viewer co_performNextPage]; // 2–3
	[self rememberHere];
	[self.viewer goToFirst]; // Single landscape page.
	[self.viewer waitForInFlightLoad];
	[self.viewer changeReaderMode:3];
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
	[self open:[self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600]] expectedPages:6];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self rememberHere];
	[self.viewer goTo:4 array:nil];
	[self.viewer setPreferences];
	[self.viewer waitForInFlightLoad];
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
	NSString *folder = [self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600, @600]];
	GatedImageLoader *loader = [self gatedLoaderForPath:folder];
	[self open:folder expectedPages:7];
	[self.viewer co_performHalfNext];
	[self rememberHere]; // 2–3
	[self.viewer goTo:3 array:nil];
	[self.viewer waitForInFlightLoad];
	NSImage *display = self.canvas.image;
	// Simulate a transient extraction failure without changing the archive
	// version. The screen cache still has the old spread.
	loader.unreadableItem = @"3.png";
	[[loader.requests valueForKey:@"recent"] removeAllObjects];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertEqual(self.canvas.image, display);
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 6);
	XCTAssertTrue(self.viewer.hasSecondImage);
	loader.unreadableItem = nil;
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 6);
}

- (void)testSwitchbackCannotUseCachedOriginalsFromAChangedArchive
{
	NSString *book = [self imageBookWithWidths:@[@500, @501, @502, @503]];
	[self open:book expectedPages:4];
	[self rememberHere];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	NSImage *display = self.canvas.image;
	XCTAssertTrue([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSince1970:1000]}
		ofItemAtPath:book error:nil]);
	[self switchback];
	XCTAssertEqual(self.canvas.image, display);
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 2);
	XCTAssertNil([self.viewer displayedPositionAtIndex:0].originalForFileAction);
}

- (void)testSwitchbackToOnePageNeedsOnlyThatPage
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600]];
	[self openPhoto:[folder stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	[self rememberHere];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	NSString *first = [folder stringByAppendingPathComponent:@"1.png"];
	NSData *original = [NSData dataWithContentsOfFile:first];
	XCTAssertTrue([@"broken" writeToFile:first atomically:NO encoding:NSUTF8StringEncoding error:nil]);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue([original writeToFile:first atomically:NO]);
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
	[self loadBook:^{ [self.viewer openBookAtPath:self.other bookmark:@{@"page":@4} settings:@{}]; }];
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
	COReadingSession *session = [self.viewer valueForKey:@"readingSession"];
	return session.remembered.range;
}

- (void)testSwitchbackReturnsToTheRememberedBookAfterReadingIntoAnother
{
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	[self open:self.book];
	[self.viewer co_performHalfNext];
	[self rememberHere]; // A 2–3
	[self open:self.other]; // Reading past the end of A opens the next book.
	int otherPage = self.viewer.nowPage;
	BOOL otherPair = self.viewer.hasSecondImage;
	XCTAssertEqualObjects(self.switchbackMenuTitle, japanese ?
		@"チェックポイントにスイッチバック（A・2–3ページ）" : @"Switch Back to Checkpoint (A, Pages 2–3)");
	[self loadBook:^{ [self switchback]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqualObjects(self.switchbackMenuTitle, japanese ?
		@"元の位置にスイッチバック（B・1–2ページ）" : @"Switch Back to Previous Position (B, Pages 1–2)");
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
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600]];
	[self openPhoto:[folder stringByAppendingPathComponent:@"1.png"] expectedPages:4];
	[self.viewer co_performHalfNext];
	[self.viewer waitForInFlightLoad];
	[self rememberHere]; // Second photo in the folder.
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
	XCTAssertFalse(self.viewer.hasSecondImage);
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
	[self openPhoto:[folder stringByAppendingPathComponent:@"1.png"] expectedPages:4];
	[self.viewer co_performHalfNext];
	[self rememberHere];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:[folder stringByAppendingPathComponent:@"1.png"] error:nil]);
	[self loadBook:^{ [self.viewer openBookAtPath:folder bookmark:@{@"page":@1} settings:@{@"photoSequence":@YES}]; }];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testSwitchbackIsClearedWhenChangingOrderOrReshuffling
{
	[self open:[self imageBookWithWidths:@[@600, @600, @600, @600]] expectedPages:4];
	[self.viewer co_performHalfNext];
	[self rememberHere];
	[self.viewer arrangeReader:0 page:0]; // Same sort order.
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self rememberHere];
	[self.viewer arrangeReaderDescending:YES page:0];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
	for (NSNumber *order in @[@2, @1, @1, @0]) {
		[self.viewer goTo:2 array:nil];
		[self rememberHere];
		[self.viewer arrangeReader:order.intValue page:0];
		[self switchback];
		XCTAssertEqual(self.viewer.nowPage, 1, @"sort mode %@", order);
	}
}

- (void)testReapplyingTheSameDateSortCannotJumpToDifferentImages
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600]];
	[self openPhoto:[folder stringByAppendingPathComponent:@"1.png"] expectedPages:4];
	[self.viewer arrangeReader:3 page:1];
	[self rememberHere]; // Pages 2–3.
	[self.viewer arrangeReader:3 page:0];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self rememberHere];
	[self.viewer waitForInFlightLoad];
	NSString *second = [folder stringByAppendingPathComponent:@"2.png"];
	XCTAssertTrue([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970:1000]}
		ofItemAtPath:second error:nil]);
	[self.viewer arrangeReader:3 page:0]; // The same menu item now produces a different order.
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testSwitchbackSurvivesReopeningTheSameBookAtABookmarkWithDescendingOrder
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @600, @600, @600]];
	[self.viewer setValue:@YES forKey:@"numberSwitch"];
	[self openPhoto:[folder stringByAppendingPathComponent:@"1.png"] expectedPages:4];
	[self.viewer applyReaderSort:3 descending:YES page:1];
	[self.viewer waitForInFlightLoad];
	[self rememberHere];
	NSString *remembered = self.viewer.pageTextFieldString;
	[self loadBook:^{ [self.viewer openBookAtPath:folder bookmark:@{@"page":@1} settings:@{@"photoSequence":@YES}]; } expectedPages:4];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self switchback];
	XCTAssertEqualObjects(self.viewer.pageTextFieldString, remembered);
}

- (NSMenu *)onePageMenu
{
	NSMenu *go = COTestViewerMenu(COViewerForwardOnePage);
	NSMenu *menu = [NSMenu new];
	menu.delegate = self.viewer;
	for (NSNumber *tag in @[@(COViewerForwardOnePage), @(COViewerBackOnePage)]) {
		NSMenuItem *item = [[go itemWithTag:tag.integerValue] copy];
		XCTAssertEqual(item.action, @selector(performViewerMenuAction:));
		XCTAssertEqual(item.target, NSApp.delegate);
		if (!item) return nil;
		item.target = self.viewer;
		[menu addItem:item];
	}
	[self.viewer setValue:[PreferenceController defaultKeyArray] forKey:@"keyArray"];
	[menu.delegate menuNeedsUpdate:menu];
	return menu;
}

- (void)testOnePageMenuShiftsTheSpreadInBothReadingDirections
{
	[self open:self.book];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	NSMenu *menu = [self onePageMenu];
	NSMenuItem *forward = [menu itemWithTag:COViewerForwardOnePage], *back = [menu itemWithTag:COViewerBackOnePage];
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	XCTAssertEqualObjects(forward.title, japanese ? @"1ページ進む" : @"Forward One Page");
	XCTAssertEqualObjects(back.title, japanese ? @"1ページ戻る" : @"Back One Page");
	for (int mode = 0; mode <= 1; ++mode) {
		[self.viewer changeReaderMode:mode];
		[self.viewer waitForInFlightLoad];
		[menu update];
		XCTAssertTrue(forward.enabled && !forward.hidden);
		XCTAssertTrue(back.enabled && !back.hidden);
		XCTAssertEqualObjects(forward.keyEquivalent, mode ? @"\uF703" : @"\uF702");
		XCTAssertEqualObjects(back.keyEquivalent, mode ? @"\uF702" : @"\uF703");
		XCTAssertEqual(forward.keyEquivalentModifierMask, NSEventModifierFlagShift);
		XCTAssertEqual(back.keyEquivalentModifierMask, NSEventModifierFlagShift);
		XCTAssertEqual(self.viewer.nowPage, 1);
		XCTAssertTrue(self.viewer.hasSecondImage);
		for (NSNumber *useKey in @[@NO, @YES]) {
			for (NSMenuItem *item in menu.itemArray) {
				if (useKey.boolValue) {
					unichar key = [item.keyEquivalent characterAtIndex:0];
					[self.viewer keyAction:[self navigationKey:key flags:item.keyEquivalentModifierMask]];
				} else {
					[menu performActionForItemAtIndex:[menu indexOfItem:item]];
				}
				[self.viewer waitForInFlightLoad];
				XCTAssertEqual(self.viewer.nowPage, item == forward ? 2 : 1);
				XCTAssertTrue(self.viewer.hasSecondImage);
			}
		}
	}
	AccessoryView *overlay = [[AccessoryView alloc] initWithFrame:self.canvas.frame];
	[self.canvas setValue:overlay forKey:@"accessoryView"];
	[self.canvas beginPageEntry];
	[menu update];
	XCTAssertFalse(forward.enabled || back.enabled);
	XCTAssertEqualObjects(forward.keyEquivalent, @"");
	XCTAssertEqualObjects(back.keyEquivalent, @"");
	[self.canvas cancelPageEntry];
	window.firstResponder = [NSTextView new];
	[menu update];
	XCTAssertFalse(forward.enabled || back.enabled);
	XCTAssertEqualObjects(forward.keyEquivalent, @"");
	XCTAssertEqualObjects(back.keyEquivalent, @"");
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testOnePageMenuOnlyAppearsWhenReadingABook
{
	NSMenu *menu = [self onePageMenu];
	// AppKit calls the delegate before validation when opening the menu.
	void (^openMenu)(void) = ^{
		[menu.delegate menuNeedsUpdate:menu];
		[menu update];
	};
	NSString *folder = [self imageFolderWithWidths:@[@601, @602, @603]];
	[self open:folder];
	openMenu();
	for (NSMenuItem *item in menu.itemArray) XCTAssertTrue(item.hidden);
	[self openPhoto:[folder stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	openMenu();
	for (NSMenuItem *item in menu.itemArray) XCTAssertFalse(item.hidden);
	[self open:self.book];
	[self.viewer co_performSwitchSingle];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	openMenu();
	for (NSMenuItem *item in menu.itemArray) XCTAssertTrue(!item.hidden && item.enabled);
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[self.viewer setValue:thumb forKey:@"thumController"];
	openMenu();
	for (NSMenuItem *item in menu.itemArray) {
		XCTAssertTrue(item.hidden);
		XCTAssertEqualObjects(item.keyEquivalent, @"");
	}
	[self.viewer setValue:nil forKey:@"thumController"];
	openMenu();
	for (NSMenuItem *item in menu.itemArray) XCTAssertTrue(!item.hidden && item.enabled);
	[self.viewer changeReaderMode:2];
	[self.viewer waitForInFlightLoad];
	openMenu();
	for (NSMenuItem *item in menu.itemArray) XCTAssertTrue(item.hidden && !item.enabled);
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	[self.viewer co_performSwitchSingle];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(self.viewer.hasSecondImage);
	openMenu();
	for (NSMenuItem *item in menu.itemArray) XCTAssertTrue(!item.hidden && item.enabled);
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testSwitchbackMenuTracksTheDestinationAndProtectsTextInput
{
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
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
	XCTAssertEqualObjects(back.title, japanese ? @"チェックポイントにスイッチバック" : @"Switch Back to Checkpoint");
	XCTAssertEqualObjects(remember.keyEquivalent, @"c");
	XCTAssertEqual(remember.keyEquivalentModifierMask, NSEventModifierFlagOption);
	[self.viewer co_performHalfNext];
	[menu performActionForItemAtIndex:0];
	XCTAssertEqualObjects([[overlay valueForKey:@"infoString"] string], japanese ?
		@"2–3ページにチェックポイントを置きました" : @"Checkpoint placed (Pages 2–3)");
	[overlay setInfoString:@""];
	[self.viewer goTo:2 array:nil];
	[menu update];
	XCTAssertTrue(back.enabled);
	XCTAssertEqualObjects(back.keyEquivalent, @"c");
	XCTAssertEqual(back.keyEquivalentModifierMask, 0U);
	NSString *toCheckpoint = japanese ? @"チェックポイントにスイッチバック（2–3ページ）" : @"Switch Back to Checkpoint (Pages 2–3)";
	XCTAssertEqualObjects(back.title, toCheckpoint);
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
	[self.viewer waitForInFlightLoad];
	[menu update];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqualObjects(back.title, japanese ? @"元の位置にスイッチバック（3ページ）" : @"Switch Back to Previous Position (Page 3)");
	XCTAssertNil([overlay valueForKey:@"infoString"]);
	[self switchback];
	[menu update];
	XCTAssertEqualObjects(back.title, toCheckpoint);
	[self rememberHere];
	[menu update];
	XCTAssertEqualObjects(back.title, japanese ? @"チェックポイントにスイッチバック（3ページ）" : @"Switch Back to Checkpoint (Page 3)");
	XCTAssertEqualObjects([[overlay valueForKey:@"infoString"] string], japanese ?
		@"3ページにチェックポイントを置きました" : @"Checkpoint placed (Page 3)");
	[overlay resetTransientAccessories];
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testCheckpointLabelsDistinguishFolderItemsAndImagePages
{
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	NSString *root = [self imageFolderWithWidths:@[@600, @610, @620]];
	[self open:root expectedPages:3];
	[self.viewer goTo:1 array:nil];
	[self rememberHere];
	XCTAssertEqualObjects(self.switchbackMenuTitle, japanese ?
		@"チェックポイントにスイッチバック（2番目の項目）" : @"Switch Back to Checkpoint (Item 2)");
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	[self rememberHere];
	XCTAssertEqualObjects(self.switchbackMenuTitle, japanese ?
		@"チェックポイントにスイッチバック（1–2ページ）" : @"Switch Back to Checkpoint (Pages 1–2)");
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	[self switchback];
	XCTAssertEqualObjects(self.switchbackMenuTitle, japanese ?
		@"元の位置にスイッチバック（3ページ）" : @"Switch Back to Previous Position (Page 3)");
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
	[self.viewer changeReaderMode:1];
	XCTAssertTrue([self.viewer getMouseAction:4 mod:0 mode:0 left:YES]);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue([self.viewer getMouseAction:4 mod:0 mode:0 left:NO]);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 3);
}

#pragma mark - Shelf

- (NSString *)imageVolume:(NSString *)name
{
	NSString *volume = [@"Series" stringByAppendingPathComponent:name];
	for (NSNumber *page in @[@10, @2, @1]) {
		NSString *leaf = [NSString stringWithFormat:@"%@.png", page];
		[self addImage:[volume stringByAppendingPathComponent:leaf] width:600 + page.intValue];
	}
	return [self.directory stringByAppendingPathComponent:volume];
}

- (NSString *)portraitVolume:(NSString *)name count:(int)count
{
	NSString *folder = [self.directory stringByAppendingPathComponent:[@"Series" stringByAppendingPathComponent:name]];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil]);
	NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
		pixelsWide:900 pixelsHigh:1280 bitsPerSample:8 samplesPerPixel:1 hasAlpha:NO
		isPlanar:NO colorSpaceName:NSCalibratedWhiteColorSpace bytesPerRow:0 bitsPerPixel:0];
	memset(image.bitmapData, 140, image.bytesPerPlane);
	NSData *jpeg = [image representationUsingType:NSBitmapImageFileTypeJPEG properties:@{}];
	for (int index = 1; index <= count; ++index) {
		NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%03d.jpg", index]];
		XCTAssertTrue([jpeg writeToFile:path atomically:YES]);
	}
	return folder;
}

- (void)testReadingContinuesAcrossMixedFoldersRegardlessOfOpeningPreference
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self portraitVolume:@"01" count:4], *b = [self portraitVolume:@"02" count:37];
	[self addImage:@"Series/02/extra/one.png" width:600];
	[self addImage:@"Series/02/bonus/one.png" width:600];
	[self open:a expectedPages:4];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:b count:37];
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"001.jpg");
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"003.jpg");
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	[self navigate:NSRightArrowFunctionKey flags:0 path:a count:4];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self open:b expectedPages:39];
	[self assertCenteredShelfIndex:0];
	XCTAssertEqual(self.viewer.readingSequence.loader.listedFolders.count, 2U);
}

- (void)testSelectedJPEGUsesTheSameSpreadThresholdFromFinderAndShelf
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *root = [self portraitVolume:@"01" count:4];
	NSString *first = [root stringByAppendingPathComponent:@"001.jpg"];
	[self loadBook:^{ [self.viewer openBookAtPath:first page:nil last:NO]; } expectedPages:4];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"002.jpg");
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:4];
	[self assertCenteredShelfIndex:0];
	[self navigate:NSCarriageReturnCharacter flags:0 path:root count:4];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer setValue:@700 forKey:@"singleSetting"];
	[self loadBook:^{ [self.viewer openBookAtPath:first page:nil last:NO]; } expectedPages:4];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:4];
	[self navigate:NSCarriageReturnCharacter flags:0 path:root count:4];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, first);
}

- (void)testReadingSkipsAFolderOfDocumentsButNamingItOpensItsItems
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *first = [self imageVolume:@"01"];
	NSString *documents = [self portraitVolume:@"02" count:0];
	NSString *pdf = [documents stringByAppendingPathComponent:@"notes.pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:[[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"]
		toPath:pdf error:nil]);
	NSString *next = [self copyBook:@"Series/03.cbz"];
	[self open:first];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:next loads:2];
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self navigate:NSRightArrowFunctionKey flags:0 path:first loads:2];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertFalse([[[self.preferences arrayForKey:@"RecentItems"] valueForKey:@"temppath"] containsObject:documents]);

	NSMenuItem *named = [self siblingItemForPath:documents];
	[self loadBook:^{ [self.viewer openFromSameDir:named]; } expectedPages:1];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, documents);
	[self assertCenteredShelfIndex:0];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].openPath, pdf);
	[self navigate:NSCarriageReturnCharacter flags:0 path:pdf count:3];
	XCTAssertEqual(self.viewer.readingSequence.loader.mode, COImageLoaderModePDF);
	[self open:documents expectedPages:1];
	[self assertCenteredShelfIndex:0];
}

- (void)testReadingStaysAtTheSameSpreadWhenNoOtherFolderHasPages
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	[self addImage:@"Series/01/nested/page.png" width:600];
	NSString *only = [self portraitVolume:@"02" count:2];
	[self portraitVolume:@"03" count:0];
	[self copyBook:@"Series/03/notes.cbz"];
	[self open:only expectedPages:2];
	COReadingSequence *sequence = self.viewer.readingSequence;
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	NSImage *spread = self.canvas.image;
	for (NSNumber *key in @[@(NSLeftArrowFunctionKey), @(NSRightArrowFunctionKey)]) {
		[self navigate:key.intValue flags:0 path:only loads:2];
		XCTAssertFalse(self.viewer.isOpeningBook);
		XCTAssertEqual(self.viewer.readingSequence, sequence);
		XCTAssertEqual(self.canvas.image, spread);
		XCTAssertTrue(self.viewer.hasSecondImage);
		XCTAssertNil(self.viewer.openingFailure);
		XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
	}
}

- (void)testFolderItemsCommandSelectsTheActualImageInItsImmediateFolder
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *root = [self imageVolume:@"01"];
	NSString *nested = [self addImage:@"Series/01/Extra/Pages/001.png" width:600];
	NSString *archive = [self copyBook:@"Series/01/book.cbz"];
	[self open:root];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self loadBook:^{ [self invokeNavigationItem:COViewerShowFolderItems]; } expectedPages:5];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, root);
	[self assertCenteredShelfIndex:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item.lastPathComponent, @"2.png");
	XCTAssertNil([self.viewer.displayActions commandForAction:COViewerShowFolderItems]);
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self open:root expectedPages:4];
	int index = (int)[self.viewer.readingSequence.items indexOfObject:nested];
	[self.viewer goTo:index array:nil];
	[self.viewer waitForInFlightLoad];
	[self loadBook:^{ [self invokeNavigationItem:COViewerShowFolderItems]; } expectedPages:1];
	[self assertCenteredShelfIndex:0];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, nested);
	[self navigate:'q' flags:0 path:nested.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent count:1];
	[self navigate:'q' flags:0 path:root count:5];
	[self assertCenteredShelfIndex:4];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item.lastPathComponent, @"Extra");
	XCTAssertFalse(self.viewer.readingSequence.recursive);
	[self.viewer goTo:3 array:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:archive count:3];
	XCTAssertNil([self.viewer.displayActions commandForAction:COViewerShowFolderItems]);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:5];
	[self assertCenteredShelfIndex:3];
}

// An input-producing grid must be the one installed on this window.
- (ReadingThumbnails *)attachTestGrid
{
	self.attachedGrid = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	self.attachedGrid.visibleWindow.closesPanel = YES;
	[self.viewer setValue:self.attachedGrid forKey:@"thumController"];
	return self.attachedGrid;
}

- (ReadingThumbnails *)installClosedGrid
{
	ReadingThumbnails *grid = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	grid.showFullGrid = YES;
	grid.visibleWindow.closesPanel = YES;
	grid.visibleWindow.orderedOut = YES;
	[grid setPageKey:[PreferenceController defaultKeyArray]];
	[self.viewer setValue:grid forKey:@"thumController"];
	return grid;
}

- (void)testThumbnailItemsFromADroppedImageMatchReenteringItsFolder
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *root = [self portraitVolume:@"01" count:3];
	NSString *photo = [root stringByAppendingPathComponent:@"002.jpg"];
	NSString *archive = [self copyBook:@"Series/01/000.cbz"];
	NSString *pdf = [root stringByAppendingPathComponent:@"004.pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:[[NSBundle bundleForClass:self.class]
		pathForResource:@"sample" ofType:@"pdf"] toPath:pdf error:nil]);
	NSString *child = [self addImage:@"Series/01/extra/1.png" width:600].stringByDeletingLastPathComponent;
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self loadBook:^{ [self.viewer application:NSApp openFile:photo]; } expectedPages:3];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	XCTAssertTrue(self.viewer.hasSecondImage);
	COReadingSequence *reader = self.viewer.readingSequence;
	NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
	[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:'t' flags:0]]; }];
	NSArray *listing = grid.cell.position.sequence.items;
	XCTAssertEqualObjects(listing, (@[archive, reader.items[0], photo, reader.items[2], pdf, child]));
	XCTAssertEqualObjects(grid.status.stringValue, @"1-6/6");
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	XCTAssertEqual(grid.grid.selectedShelfPage, 3);
	XCTAssertTrue(((COThumbnailCell *)[grid.grid cellAtRow:0 column:1]).current);
	XCTAssertTrue(grid.spreadButton.enabled);
	XCTAssertTrue(((COThumbnailCell *)[grid.grid cellAtRow:0 column:1]).paired);
	for (COThumbnailCell *cell in grid.grid.cells) {
		XCTAssertEqual(cell.paired, [cell.position.item isEqual:reader.items[0]]);
		if ([cell.position.item isEqual:child]) XCTAssertNotNil(cell.folderPreview);
		if ([cell.position.item isEqual:archive] || [cell.position.item isEqual:pdf]) XCTAssertTrue(cell.position.cover);
	}
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], recent);
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:1];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, root);
	[self explore:grid action:^{ [grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; } count:6];
	XCTAssertEqualObjects(grid.cell.position.sequence.items, listing);
	XCTAssertTrue(((COThumbnailCell *)[grid.grid cellAtRow:0 column:1]).paired);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

// The reader owns continuous navigation. A grid explores one directory
// at a time, even when the reader was opened recursively several levels up.
- (NSArray<NSString *> *)folderSlots:(ReadingThumbnails *)grid
{
	NSMutableArray *slots = [NSMutableArray array];
	for (int row = 0; row < grid.grid.numberOfRows; ++row) {
		for (int slot = 0; slot < grid.grid.numberOfColumns; ++slot) {
			int column = self.viewer.displayContext.readFromLeft ? slot : (int)grid.grid.numberOfColumns - 1 - slot;
			COThumbnailCell *cell = [grid.grid cellAtRow:row column:column];
			if (!cell.hasPage) continue;
			NSString *name = cell.position.item.lastPathComponent;
			if (cell.paired) name = [NSString stringWithFormat:@"%@+%@", name, cell.pairedPosition.item.lastPathComponent];
			[slots addObject:name];
		}
	}
	return slots;
}

- (void)testOpeningPreferenceKeepsFixedSlotsAndHighlightsBothVisibleImages
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *root = [self portraitVolume:@"01" count:3];
	[self copyBook:@"Series/01/004.zip"];
	NSString *pdf = [root stringByAppendingPathComponent:@"005.pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:[[NSBundle bundleForClass:self.class]
		pathForResource:@"sample" ofType:@"pdf"] toPath:pdf error:nil]);
	[self portraitVolume:@"01/006" count:6];
	NSString *start = [root stringByAppendingPathComponent:@"002.jpg"];
	[self openPhoto:start expectedPages:3];
	XCTAssertTrue(self.viewer.hasSecondImage);
	for (NSNumber *setting in @[@YES, @NO]) {
		[self.preferences setBool:setting.boolValue forKey:COOpenImageFoldersAsBooksKey];
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:2 columns:3];
		[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:'t' flags:0]]; }];
		XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg", @"004.zip", @"005.pdf", @"006"]));
		XCTAssertEqual(grid.gridPage, 2);
		XCTAssertTrue(grid.spreadButton.enabled);
		XCTAssertEqualObjects(grid.selectedOpenPosition.item, start);
		COThumbnailCell *pair = [grid.grid cellAtRow:0 column:2];
		COThumbnailCell *single = [grid.grid cellAtRow:0 column:1];
		XCTAssertTrue(pair.reading && single.reading);
		XCTAssertTrue([pair.accessibilityLabel containsString:@"002.jpg"]);
		XCTAssertTrue([single.accessibilityLabel containsString:@"003.jpg"]);
		COThumbnailCell *child = [grid.grid cellAtRow:1 column:1];
		if (child.folderPreview) [self waitForSixSamples:child.folderPreview];
		XCTAssertNotNil(child.folderPreview);
		[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
		XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg", @"002.jpg", @"003.jpg", @"004.zip", @"005.pdf", @"006"]));
		XCTAssertTrue(self.viewer.hasSecondImage);
		[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
		XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg", @"004.zip", @"005.pdf", @"006"]));
		[grid action:[self navigationKey:0x1B flags:0]];
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, start);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)checkNextVolumeAfterOpeningArchiveFromGrid:(BOOL)atEnd
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *volume = [self portraitVolume:@"02/Chapter" count:1].stringByDeletingLastPathComponent;
	[self portraitVolume:@"03" count:2];
	NSString *book = [self copyBook:@"Series/01.cbz"];
	[self open:volume.stringByDeletingLastPathComponent expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:'t' flags:0]]; }];
	[self explore:grid action:^{ [grid action:[self navigationKey:'o' flags:0]]; } count:3];
	[self loadBook:^{ [grid action:[self navigationKey:'o' flags:0]]; } expectedPages:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, book);
	XCTAssertFalse(grid.isVisible);
	if (atEnd) {
		[self.viewer goToLast];
		[self.viewer waitForInFlightLoad];
	}
	[self navigate:atEnd ? NSLeftArrowFunctionKey : NSDownArrowFunctionKey flags:0 path:volume count:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [volume stringByAppendingPathComponent:@"Chapter/001.jpg"]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testArchiveOpenedFromGridKeepsRecursiveReadingForNextVolume
{
	[self checkNextVolumeAfterOpeningArchiveFromGrid:NO];
}

- (void)testArchiveOpenedFromGridKeepsRecursiveReadingAtTheLastPage
{
	[self checkNextVolumeAfterOpeningArchiveFromGrid:YES];
}

- (void)testNextVolumeGridStartsAtTheFirstItemAndClosesAtTheFirstImage
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self portraitVolume:@"01" count:1];
	NSString *b = [self portraitVolume:@"02" count:2];
	NSString *first = [self copyBook:@"Series/02/000.zip"];
	[self open:a expectedPages:1];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:1];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	grid.filled = [self expectationWithDescription:@"First item of the next folder"];
	[self loadBook:^{ [grid next:nil]; } expectedPages:2];
	XCTAssertEqualObjects(grid.cell.position.item, first);
	XCTAssertEqualObjects(grid.status.stringValue, @"1-1/3");
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [b stringByAppendingPathComponent:@"001.jpg"]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridSortChangesTheNextImageAfterEscapeAndAfterOpeningAPositionKey
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:6];
	[self openPhoto:[root stringByAppendingPathComponent:@"004.jpg"] expectedPages:6];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:'t' flags:0]]; }];
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"006.jpg", @"005.jpg", @"004.jpg", @"003.jpg", @"002.jpg", @"001.jpg"]));
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"004.jpg");
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"003.jpg");
	[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:'t' flags:0]]; }];
	[grid action:[self navigationKey:'k' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"002.jpg");
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"001.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testLeadingSingleBeforeADroppedSpreadOpensAloneAndTurnsBackToTheSamePair
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:3];
	// A landscape first page leaves 002 and 003 together in either order.
	[self addImage:@"Series/01/001.jpg" width:1400];
	[self copyBook:@"Series/01/002.zip"];
	for (int fromGrid = 0; fromGrid <= 1; ++fromGrid) {
		[self openPhoto:[root stringByAppendingPathComponent:@"002.jpg"] expectedPages:3];
		XCTAssertTrue(self.viewer.hasSecondImage);
		if (fromGrid) {
			ReadingThumbnails *grid = [self installClosedGrid];
			[grid.grid renewRows:2 columns:3];
			[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
			XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg", @"002.jpg+003.jpg", @"002.zip"]));
			[grid action:[self navigationKey:'o' flags:0]];
			XCTAssertFalse(grid.isVisible);
			[self.viewer setValue:nil forKey:@"thumController"];
		} else [self.viewer keyAction:[self navigationKey:NSRightArrowFunctionKey flags:0]];
		[self.viewer waitForInFlightLoad];
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"001.jpg");
		XCTAssertFalse(self.viewer.hasSecondImage);
		[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
		[self.viewer waitForInFlightLoad];
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"002.jpg");
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"003.jpg");
	}
}

- (void)testFilteringWhileWaitingForTheNextVolumeRejectsItsOldGridAndAcceptsAPositionKey
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *first = [self portraitVolume:@"01" count:4];
	[self portraitVolume:@"02" count:3];
	[self open:first expectedPages:4];
	[self.viewer addBookmarkWithPage:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	NSDictionary *ready = [self holdCompletion:^{ [grid action:[self navigationKey:NSDownArrowFunctionKey flags:0]]; }];
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	[self.viewer openPageLoadDidFinish:ready];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, first);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"003.jpg"]));
	COThumbnailCell *marked = [grid.grid cellAtRow:0 column:2];
	XCTAssertNotEqual(marked.positionKey, 0);
	[grid action:[self navigationKey:marked.positionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [first stringByAppendingPathComponent:@"003.jpg"]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testDismissingBeforeTheNextImageGridAppearsPreservesTheOriginalImageAndHistory
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *first = [self portraitVolume:@"01" count:4];
	[self portraitVolume:@"02" count:3];
	[self open:first expectedPages:4];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	COReadingSequence *original = self.viewer.readingSequence;
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	for (NSNumber *key in @[@(0x1B), @('t')]) {
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		NSDictionary *ready = [self holdCompletion:^{ [grid action:[self navigationKey:NSLeftArrowFunctionKey flags:0]]; }];
		COBookPresentation *view = ready[@"gridPresentation"];
		XCTAssertEqual(view.grid.count, 3U);
		XCTAssertEqualObjects(grid.selectedOpenPosition.sequence.root, first);
		XCTAssertEqual(self.viewer.readingSequence, original);
		XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
		[grid action:[self navigationKey:key.intValue flags:0]];
		[self.viewer openPageLoadDidFinish:ready];
		XCTAssertFalse(grid.isVisible);
		XCTAssertEqual(self.viewer.readingSequence, original);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"003.jpg");
		XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testImageAndThumbnailShuffleUseTheSamePermutationInBothDirections
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *root = [self portraitVolume:@"01" count:9];
	[self open:root expectedPages:9];
	NSArray *normal = self.viewer.readingSequence.items;
	[self.viewer.displayActions selectSort:1];
	[self.viewer waitForInFlightLoad];
	NSArray *shuffled = self.viewer.readingSequence.items;
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[grid installSortControls];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], [shuffled valueForKey:@"lastPathComponent"]);
	XCTAssertEqual(grid.orderMenu.selectedTag, 1);
	XCTAssertFalse(grid.descending.enabled);
	XCTAssertTrue([grid.orderMenu.menu itemWithTag:2].hidden);
	[self chooseOrder:1 inGrid:grid];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, normal);
	XCTAssertEqualObjects([self folderSlots:grid], [normal valueForKey:@"lastPathComponent"]);
	[self chooseOrder:1 inGrid:grid];
	NSArray *slots = [self folderSlots:grid];
	[grid action:[self navigationKey:'o' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, slots[0]);
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, slots[1]);
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], slots);
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridDirectionMatchesTheSpreadsAndSurvivesEscape
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:6];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:6];
	[self.viewer keyAction:[self navigationKey:'r' flags:0]];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertTrue(grid.cell.readFromLeft);
	XCTAssertEqualObjects(grid.cell.representedObject, @"001.jpg | 002.jpg");
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:'r' flags:0]]; }];
	XCTAssertFalse(grid.cell.readFromLeft);
	XCTAssertEqualObjects(grid.cell.representedObject, @"006.jpg | 005.jpg");
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.readFromLeft);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"003.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testReturnFromTheShuffledRowOpensTheSameImagesInTheSameOrder
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:5];
	NSString *book = [self copyBook:@"Series/01/002.zip"];
	[self open:root expectedPages:6];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:1]; }];
	NSArray *order = self.viewer.displayContext.readingSequence.items;
	XCTAssertEqualObjects([self folderSlots:grid], [order valueForKey:@"lastPathComponent"]);
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	NSMutableArray *images = [order mutableCopy];
	[images removeObject:book];
	XCTAssertEqual(images.count, 5U);
	[self.viewer goTo:(int)[order indexOfObject:images[1]] array:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:root count:5];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, images[1]);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, images);
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, images[2]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testReturnFromTheRowFollowsTheOrderChosenInThumbnails
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:6];
	[self open:root expectedPages:6];
	[self.viewer goTo:1 array:nil];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
	[grid action:[self navigationKey:0x1B flags:0]];
	[self navigate:NSCarriageReturnCharacter flags:0 path:root count:6];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"002.jpg");
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"001.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testAnExplicitPairReplacesAnOverlappingSpreadInBothViews
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:3];
	[self openPhoto:[root stringByAppendingPathComponent:@"002.jpg"] expectedPages:3];
	[self.viewer switchBindWithPage:2];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg", @"002.jpg+003.jpg"]));
	COThumbnailCell *single = [grid.grid cellAtRow:0 column:2];
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(contextAction:) keyEquivalent:@""];
	item.tag = COThumbnailToggleSpread;
	item.representedObject = single.position;
	XCTAssertTrue([grid validateMenuItem:item]);
	[self fillBookmarks:grid action:^{ [grid contextAction:item]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg"]));
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"001.jpg");
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"002.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testTemporaryArchiveSpreadOpensTheSelectedLastPageInSingleMode
{
	[self enableSiblingKeys];
	[self open:[self imageBookWithWidths:@[@600,@600,@600,@600]] expectedPages:4];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:NSLeftArrowFunctionKey flags:NSEventModifierFlagOption]]; }];
	XCTAssertTrue(grid.cell.paired);
	XCTAssertEqual(grid.gridPage, 4);
	[grid action:[self navigationKey:grid.cell.positionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFilteredSpreadsKeepRegistrationOrderAndTheMarkedMemberWhenShownAsSingles
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:6];
	[self open:root expectedPages:6];
	for (NSNumber *page in @[@6, @2, @4]) [self.viewer addBookmarkWithPage:page.intValue];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"005.jpg+006.jpg", @"001.jpg+002.jpg", @"003.jpg+004.jpg"]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"004.jpg");
	[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"006.jpg", @"002.jpg", @"004.jpg"]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"004.jpg");
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"003.jpg");
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testRecursiveGridExploresTheImageDirectoryWithoutChangingReadingScopeOrHistory
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *chapter = [self portraitVolume:@"01/01" count:4];
	NSString *other = [self portraitVolume:@"01/02" count:2];
	NSString *volume = chapter.stringByDeletingLastPathComponent;
	NSString *next = [self portraitVolume:@"02" count:3];
	[self copyBook:@"Series/01/01/005.cbz"];
	[self open:volume expectedPages:6];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	COReadingSequence *reader = self.viewer.readingSequence;
	NSImage *first = self.viewer.image1, *second = self.viewer.image2;
	XCTAssertNotNil(second);
	NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:'t' flags:0]]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, chapter);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg+004.jpg", @"005.cbz"]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"003.jpg");
	XCTAssertEqualObjects(self.viewer.parentBookName, volume.lastPathComponent);
	COParentListing *parent = self.viewer.parentListing;
	XCTAssertTrue([parent prepareForOperation:[NSBlockOperation new]]);
	XCTAssertEqualObjects(parent.paths, (@[chapter, other]));
	[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
	[self waitForShelf];
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[chapter, other]));
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, volume);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, chapter);
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], recent);
	if ([grid.selectedOpenPosition.item isEqual:chapter]) {
		[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; }];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, chapter);
		XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg+004.jpg", @"005.cbz"]));
	}
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertEqual(self.viewer.image1, first);
	XCTAssertEqual(self.viewer.image2, second);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], recent);
	[self navigate:NSDownArrowFunctionKey flags:0 path:next count:3];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testRecursiveGridLeavesNestedOnlyChapterForSameNamedArchive
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *leaf = [self portraitVolume:@"作品/本編/画像" count:2];
	NSString *archive = [self copyBook:@"Series/作品.zip"];
	[self open:archive expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	for (NSNumber *key in @[@(NSLeftArrowFunctionKey), @(NSRightArrowFunctionKey), @('a'), @('d')]) {
		BOOL entering = [self.viewer.readingSequence.root isEqual:archive];
		grid.filled = [self expectationWithDescription:@"Cross recursive volume boundary"];
		[self loadBook:^{ [grid action:[self navigationKey:key.intValue flags:0]]; } expectedPages:entering ? 2 : 3];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, entering ? leaf : archive);
		if (!entering) continue;
		[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
		[self waitForShelf];
		XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[leaf]));
		NSNumber *serial = [self.viewer valueForKey:@"openPageLoadSequence"];
		for (NSNumber *vertical in @[@(NSUpArrowFunctionKey), @(NSDownArrowFunctionKey), @('w'), @('s')])
			[grid action:[self navigationKey:vertical.intValue flags:0]];
		XCTAssertNil([self.viewer.displayActions commandForAction:COViewerNextFolder]);
		XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], serial);
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, leaf);
		XCTAssertTrue(grid.isVisible);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testRecursiveGridAdvancesPastLastChapterInsteadOfWrapping
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *first = [self portraitVolume:@"01/01" count:2];
	NSString *second = [self portraitVolume:@"01/02" count:2];
	NSString *next = [self portraitVolume:@"02" count:4];
	[self open:first.stringByDeletingLastPathComponent expectedPages:4];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	for (NSString *target in @[second, next]) {
		grid.filled = [self expectationWithDescription:target];
		[self loadBook:^{ [grid action:[self navigationKey:NSLeftArrowFunctionKey flags:0]]; } expectedPages:4];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, target);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (NSString *)archiveVolume:(NSString *)name
{
	NSString *folder = [[self.directory stringByAppendingPathComponent:@"Series"] stringByAppendingPathComponent:name];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil]);
	[self copyBook:[NSString stringWithFormat:@"Series/%@/extra.zip", name]];
	return folder;
}

// A move may replace the reader or only list a folder. Either ends in a grid.
- (void)moveGrid:(ReadingThumbnails *)grid key:(unichar)key flags:(NSEventModifierFlags)flags
{
	self.viewer.opened = nil;
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:key flags:flags]]; }];
	grid.filled = nil;
}

// The vertical axis follows the folder tree, whichever way it was opened and
// however far the first image lies below the destination.
- (void)testVerticalKeysListTheNeighborItselfForEveryReadingRange
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *flat = [self portraitVolume:@"00" count:2];
	NSString *deep = [self portraitVolume:@"01/child/grandchild" count:2];
	NSString *start = [self portraitVolume:@"02" count:2];
	NSString *middle = deep.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
	NSString *books = [self archiveVolume:@"03"];
	for (NSNumber *recursive in @[@YES, @NO]) for (NSNumber *photo in @[@YES, @NO]) {
		[self.viewer setValue:recursive forKey:@"readSubFolder"];
		[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
		if (photo.boolValue) [self openPhoto:[start stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
		else [self open:start expectedPages:2];
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:3 columns:3];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		NSArray *steps = @[
			@[@(NSUpArrowFunctionKey), middle, @[@"child"]], @[@('w'), flat, @[@"001.jpg", @"002.jpg"]],
			@[@(NSDownArrowFunctionKey), middle, @[@"child"]], @[@('s'), start, @[@"001.jpg", @"002.jpg"]],
			@[@('s'), books, @[@"extra.zip"]], @[@(NSDownArrowFunctionKey), flat, @[@"001.jpg", @"002.jpg"]],
			@[@(NSUpArrowFunctionKey), books, @[@"extra.zip"]]];
		for (NSArray *step in steps) {
			[self moveGrid:grid key:[step[0] intValue] flags:0];
			XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, step[1]);
			XCTAssertEqualObjects([[self folderSlots:grid] componentsJoinedByString:@"+"], [step[2] componentsJoinedByString:@"+"]);
			XCTAssertTrue(grid.isVisible);
			XCTAssertFalse(self.viewer.isOpeningBook);
			XCTAssertFalse(self.viewer.isBookShelf);
			[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
			[self waitForShelf];
			XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[flat, middle, start, books]));
		}
		[grid action:[self navigationKey:0x1B flags:0]];
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testVerticalBrowsingLeavesTheReaderAsItWas
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self portraitVolume:@"01/child/leaf" count:3];
	NSString *start = [self portraitVolume:@"02" count:12], *next = [self portraitVolume:@"03" count:3];
	for (NSNumber *photo in @[@YES, @NO]) {
		[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
		if (photo.boolValue) [self openPhoto:[start stringByAppendingPathComponent:@"001.jpg"] expectedPages:12];
		else [self open:start expectedPages:12];
		[self.viewer goTo:8 array:nil];
		[self.viewer waitForInFlightLoad];
		if (photo.boolValue) [self.viewer addBookmarkWithPage:9];
		COReadingSequence *reader = self.viewer.readingSequence;
		NSString *image = [self.viewer displayedPositionAtIndex:0].item;
		NSArray *recent = [self.preferences arrayForKey:@"RecentItems"];
		NSArray *marks = [self.viewer.bookmarkArray copy];
		int sort = self.viewer.sortMode;
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:1 columns:2];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		NSArray *screen = [self folderSlots:grid];
		NSString *selected = grid.selectedOpenPosition.item;
		for (NSArray *trip in @[@[@(NSDownArrowFunctionKey), @(NSUpArrowFunctionKey)], @[@(NSUpArrowFunctionKey), @(NSDownArrowFunctionKey)]]) {
			for (NSNumber *key in trip) [self explore:grid action:^{ [grid action:[self navigationKey:key.intValue flags:0]]; }
				count:key == trip[1] ? 12 : key.intValue == NSDownArrowFunctionKey ? 3 : 1];
			XCTAssertEqualObjects([self folderSlots:grid], screen);
			XCTAssertEqualObjects(grid.selectedOpenPosition.item, selected);
		}
		[self explore:grid action:^{ [grid action:[self navigationKey:NSDownArrowFunctionKey flags:0]]; } count:3];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, next);
		[grid action:[self navigationKey:0x1B flags:0]];
		XCTAssertFalse(grid.isVisible);
		XCTAssertEqual(self.viewer.readingSequence, reader);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, image);
		XCTAssertTrue(self.viewer.hasSecondImage);
		XCTAssertEqual(self.viewer.sortMode, sort);
		XCTAssertEqualObjects(self.viewer.bookmarkArray, marks);
		XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], recent);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)waitForGrid:(ReadingThumbnails *)grid atPath:(NSString *)path
{
	NSPredicate *listed = [NSPredicate predicateWithBlock:^BOOL(ReadingPositionViewer *viewer, NSDictionary *bindings) {
		return !viewer.isOpeningBook && [viewer.displayContext.readingSequence.root isEqual:path] &&
			grid.selectedOpenPosition.sequence == viewer.displayContext.readingSequence;
	}];
	[self expectationForPredicate:listed evaluatedWithObject:self.viewer handler:nil];
	[self waitForExpectationsWithTimeout:5 handler:nil];
}

- (void)testEveryVerticalPressAdvancesOneFolder
{
	[self enableSiblingKeys];
	NSMutableArray *folders = [NSMutableArray array];
	for (int i = 1; i <= 5; ++i) [folders addObject:[self portraitVolume:[NSString stringWithFormat:@"%02d", i] count:2]];
	[self openPhoto:[folders[0] stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	void (^press)(int) = ^(int count) {
		for (int i = 0; i < count; ++i) [grid action:[self navigationKey:NSDownArrowFunctionKey flags:0]];
	};
	// The first listing, the sibling menu and the destination can each still be loading.
	[self.viewer showThumbnail];
	XCTAssertTrue(grid.awaitingFolderItems);
	press(3);
	[self waitForGrid:grid atPath:folders[3]];
	[grid action:[self navigationKey:NSUpArrowFunctionKey flags:NSEventModifierFlagOption]];
	[self waitForGrid:grid atPath:folders[0]];
	[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
	[self waitForShelf];
	press(3);
	[self waitForGrid:grid atPath:folders[3]];
	// A full circle is the folder already on screen.
	[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
	[self waitForShelf];
	press(5);
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, folders[3]);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testDecliningAPasswordPassesOverLockedBooks
{
	[self enableSiblingKeys];
	NSString *start = [self portraitVolume:@"01" count:2], *next = [self portraitVolume:@"04" count:2];
	NSString *locked = [[NSBundle bundleForClass:self.class] pathForResource:@"sample_encrypted" ofType:@"zip"];
	for (NSString *name in @[@"02.zip", @"03.zip"])
		XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:locked
			toPath:[start.stringByDeletingLastPathComponent stringByAppendingPathComponent:name] error:nil]);
	[self openPhoto:[start stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self moveGrid:grid key:NSDownArrowFunctionKey flags:0];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, next);
	XCTAssertEqual(self.viewer.passwordPrompts, 1U);
	XCTAssertNil(self.viewer.openingFailure);
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [start stringByAppendingPathComponent:@"001.jpg"]);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self.viewer keyAction:[self navigationKey:NSDownArrowFunctionKey flags:0]];
	NSPredicate *moved = [NSPredicate predicateWithBlock:^BOOL(id viewer, NSDictionary *bindings) {
		return [[viewer valueForKey:@"currentBookPath"] isEqual:next];
	}];
	[self expectationForPredicate:moved evaluatedWithObject:self.viewer handler:nil];
	[self waitForExpectationsWithTimeout:5 handler:nil];
	XCTAssertEqual(self.viewer.passwordPrompts, 2U);
}

- (void)testBrowsingAFolderWithoutImagesKeepsTheReaderHistoryAndNextVolume
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *start = [self portraitVolume:@"01" count:2];
	NSString *books = [self archiveVolume:@"02"];
	NSString *next = [self portraitVolume:@"03" count:2];
	for (NSNumber *named in @[@NO, @YES]) {
		[self openPhoto:[start stringByAppendingPathComponent:@"002.jpg"] expectedPages:2];
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:3 columns:3];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		void (^browse)(void) = ^{
			self.viewer.opened = nil;
			if (named.boolValue) [self.viewer openFromSameDir:[self siblingItemForPath:books]];
			else [grid action:[self navigationKey:NSDownArrowFunctionKey flags:0]];
		};
		[self explore:grid action:browse count:1];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, books);
		[grid action:[self navigationKey:'t' flags:0]];
		XCTAssertFalse(grid.isVisible);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [start stringByAppendingPathComponent:@"002.jpg"]);
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		[self explore:grid action:browse count:1];
		[self moveGrid:grid key:NSDownArrowFunctionKey flags:0];
		[grid action:[self navigationKey:'t' flags:0]];
		[self.viewer waitForInFlightLoad];
		XCTAssertFalse(self.viewer.isBookShelf);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [start stringByAppendingPathComponent:@"002.jpg"]);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
	[self openPhoto:[start stringByAppendingPathComponent:@"002.jpg"] expectedPages:2];
	[self navigate:NSDownArrowFunctionKey flags:0 path:next loads:2];
}

- (void)testVerticalKeysWrapWithinChaptersInFolderOrder
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *a = [self portraitVolume:@"01/A" count:2], *b = [self portraitVolume:@"01/B" count:2], *c = [self portraitVolume:@"01/C" count:2];
	[self copyBook:@"Series/02.zip"];
	[self open:a.stringByDeletingLastPathComponent expectedPages:6];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	for (NSNumber *descending in @[@NO, @YES]) {
		if (descending.boolValue) [self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
		for (NSString *target in @[b, c, a]) {
			[self moveGrid:grid key:NSDownArrowFunctionKey flags:0];
			XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, target);
		}
		[self moveGrid:grid key:NSUpArrowFunctionKey flags:0];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, c);
		[self moveGrid:grid key:NSUpArrowFunctionKey flags:NSEventModifierFlagOption];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, a);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testRecursiveGridReentryAndReversalDiscardDelayedVolume
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *chapter = [self portraitVolume:@"02/only" count:2];
	NSString *previous = [self copyBook:@"Series/01.zip"];
	NSString *next = [self copyBook:@"Series/03.zip"];
	[self open:chapter.stringByDeletingLastPathComponent expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:1];
	[self explore:grid action:^{ [grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; } count:2];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, chapter);
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	NSDictionary *held = [self holdCompletion:^{ [grid next:nil]; }];
	XCTAssertEqualObjects(held[@"path"], next);
	[grid prev:nil];
	[self.viewer openPageLoadDidFinish:held];
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
	grid.filled = [self expectationWithDescription:@"Only the reversal may publish"];
	[self loadBook:^{} expectedPages:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, previous);
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testDescendingRecursiveGridLeavesAtFirstChapterInFilenameOrder
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *first = [self portraitVolume:@"01/A" count:2];
	[self portraitVolume:@"01/B" count:2];
	NSString *next = [self copyBook:@"Series/02.zip"];
	[self open:first.stringByDeletingLastPathComponent expectedPages:4];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, first);
	XCTAssertEqualObjects(self.viewer.readingSequence.items.lastObject.stringByDeletingLastPathComponent, first);
	grid.filled = [self expectationWithDescription:@"A is the last chapter in descending order"];
	[self loadBook:^{ [grid action:[self navigationKey:'a' flags:0]]; } expectedPages:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, next);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testRecursiveGridSkipsRejectedChaptersBeforeNextVolume
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *chapter = [self portraitVolume:@"01/A" count:2];
	[self archiveWithoutImages:@"Series/01/B.zip"];
	NSString *broken = [self.directory stringByAppendingPathComponent:@"Series/01/C.zip"];
	XCTAssertTrue([@"broken" writeToFile:broken atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	NSString *next = [self copyBook:@"Series/02.zip"];
	[self open:chapter.stringByDeletingLastPathComponent expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	grid.filled = nil;
	[self navigate:NSLeftArrowFunctionKey flags:0 path:next loads:3];
	XCTAssertTrue(grid.isVisible);
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridSiblingUsesChapterScopeAndClosesOntoImagesWhenReading
{
	[self checkChapterNavigationWithKey:'t'];
}

- (void)testGoingBackOneGridToThePreviousChapterOpensItsLastSpreadWithoutChangingVolume
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	NSString *first = [self portraitVolume:@"01/01" count:3];
	NSString *second = [self portraitVolume:@"01/02" count:2];
	[self open:first.stringByDeletingLastPathComponent expectedPages:5];
	[self.viewer goTo:3 array:nil];
	[self.viewer waitForInFlightLoad];
	COReadingSequence *volume = self.viewer.readingSequence;
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, second);
	grid.filled = [self expectationWithDescription:@"Previous chapter"];
	[self loadBook:^{ [grid action:[self navigationKey:NSRightArrowFunctionKey flags:0]]; } expectedPages:5];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, first);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg"]));
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqual(self.viewer.readingSequence, volume);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, volume.items[1]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, volume.items[2]);
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, volume.items[3]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, volume.items[4]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testOpeningTheFirstSpreadOfTheNextChapterKeepsTheSameNextVolume
{
	[self checkChapterNavigationWithKey:'o'];
}

- (void)checkChapterNavigationWithKey:(unichar)key
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *chapter = [self portraitVolume:@"01/01" count:2];
	NSString *other = [self portraitVolume:@"01/02" count:3];
	NSString *next = [self portraitVolume:@"02" count:3];
	[self copyBook:@"Series/01/02/004.zip"];
	[self open:chapter.stringByDeletingLastPathComponent expectedPages:5];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self moveGrid:grid key:NSDownArrowFunctionKey flags:0];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, chapter.stringByDeletingLastPathComponent);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, other);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg", @"004.zip"]));
	[grid action:[self navigationKey:key flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(grid.isVisible);
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [key == 't' ? chapter : other stringByAppendingPathComponent:@"001.jpg"]);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self navigate:NSDownArrowFunctionKey flags:0 path:next count:3];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFolderPairsKeepBothFilesAcrossAnInterveningArchiveAndReverseSort
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:3];
	// A landscape first page leaves 002 and 003 together in either order.
	[self addImage:@"Series/01/001.jpg" width:1400];
	NSString *start = [root stringByAppendingPathComponent:@"002.jpg"];
	NSString *end = [root stringByAppendingPathComponent:@"003.jpg"];
	NSString *archive = [self copyBook:@"Series/01/002.zip"];
	[self openPhoto:start expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.sequence.items, (@[[root stringByAppendingPathComponent:@"001.jpg"], start, archive, end]));
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg", @"002.jpg+003.jpg", @"002.zip"]));
	NSMenuItem *reverse = [NSMenuItem new];
	reverse.tag = 5;
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:reverse]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"003.jpg+002.jpg", @"002.zip", @"001.jpg"]));
	COThumbnailCell *pair = [grid.grid cellAtRow:0 column:2];
	XCTAssertEqualObjects(pair.position.item, end);
	XCTAssertEqualObjects(pair.pairedPosition.item, start);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, start);
	[grid action:[self navigationKey:pair.positionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, end);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, start);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBothFilesInOneGridSlotKeepTheirBookmarkIndicatorsThroughFilterSortAndUndo
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:3];
	// A landscape first page leaves 002 and 003 together in either order.
	[self addImage:@"Series/01/001.jpg" width:1400];
	NSString *photo = [root stringByAppendingPathComponent:@"002.jpg"];
	NSString *other = [root stringByAppendingPathComponent:@"003.jpg"];
	[self copyBook:@"Series/01/002.zip"];
	[self openPhoto:photo expectedPages:3];
	[self.viewer addBookmarkWithPage:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *pair = [grid.grid cellAtRow:0 column:1];
	XCTAssertEqualObjects(pair.pairedPosition.item, other);
	XCTAssertFalse(pair.firstBookmarked);
	XCTAssertTrue(pair.secondBookmarked);
	XCTAssertEqual(pair.bookmarkPage, 4);
	XCTAssertTrue([pair.accessibilityLabel containsString:@"bookmark1"]);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer addBookmarkWithPage:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	pair = [grid.grid cellAtRow:0 column:1];
	XCTAssertTrue(pair.firstBookmarked && pair.secondBookmarked);
	NSString *label = pair.accessibilityLabel;
	XCTAssertTrue([label rangeOfString:@"002.jpg"].location < [label rangeOfString:@"bookmark2"].location);
	XCTAssertTrue([label rangeOfString:@"bookmark2"].location < [label rangeOfString:@"003.jpg"].location);
	XCTAssertTrue([label rangeOfString:@"003.jpg"].location < [label rangeOfString:@"bookmark1"].location);
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
	pair = [grid.grid cellAtRow:0 column:2];
	XCTAssertEqualObjects(pair.position.item, other);
	XCTAssertEqualObjects(pair.pairedPosition.item, photo);
	XCTAssertTrue(pair.firstBookmarked && pair.secondBookmarked);
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"003.jpg+002.jpg"]));
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer waitForInFlightLoad];
	[self.viewer.bookmarkUndoManager undo];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
	[self.viewer.bookmarkUndoManager redo];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self open:root expectedPages:4];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	[self openPhoto:photo expectedPages:3];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
}

- (void)testTwoBookmarksOnTheSameFileAppearOnceInTheFilterAndKeepSeparateHistories
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *photo = [root stringByAppendingPathComponent:@"2.png"];
	[self open:root expectedPages:3];
	[self.viewer addBookmarkWithPage:2];
	[self openPhoto:photo expectedPages:3];
	[self.viewer addBookmarkWithPage:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqual(self.viewer.displayContext.bookmarkArray.count, 2U);
	XCTAssertEqual(self.viewer.displayContext.availableBookmarks.count, 1U);
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"2.png"]));
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer.bookmarkUndoManager undo];
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self open:root expectedPages:3];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
}

- (void)testRecursivePageBookmarkTracksTheFileAfterAListingChangesAndRejectsAReplacement
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *child = [self portraitVolume:@"01/Chapter" count:3];
	NSString *outside = [self addImage:@"Series/01/001.png" width:600];
	NSString *path = [child stringByAppendingPathComponent:@"002.jpg"];
	[self open:child.stringByDeletingLastPathComponent expectedPages:4];
	int index = (int)[self.viewer.readingSequence.items indexOfObject:path];
	int other = (int)[self.viewer.readingSequence.items indexOfObject:outside];
	[self.viewer addBookmarkWithPage:other + 1];
	[self.viewer goTo:index array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmarkWithPage:index + 1];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 2U);
	NSString *archive = [self copyBook:@"Series/01/Chapter/000.cbz"];
	for (int pass = 0; pass < 3; ++pass) {
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:2 columns:3];
		self.viewer.bookmarkChecks = 0;
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		XCTAssertEqual(self.viewer.bookmarkChecks, 0U, @"A chapter grid must not scan bookmarked files in the entire volume");
		XCTAssertEqualObjects(grid.selectedOpenPosition.item, path);
		XCTAssertEqual(self.viewer.displayContext.bookmarkArray.count, pass == 2 ? 0U : 1U);
		XCTAssertEqual(self.viewer.displayContext.availableBookmarks.count, pass == 2 ? 0U : 1U);
		if (pass < 2) XCTAssertEqual([self.viewer.displayContext.availableBookmarks.firstObject[@"page"] intValue], pass ? 2 : 3);
		[grid action:[self navigationKey:'t' flags:0]];
		[self.viewer setValue:nil forKey:@"thumController"];
		if (pass == 0) XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:archive error:nil]);
		if (pass == 1) {
			XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:path error:nil]);
			[self addImage:@"Series/01/Chapter/002.jpg" width:710];
		}
	}
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	XCTAssertEqual([self.viewer.availableBookmarks.firstObject[@"page"] intValue], other + 1);
	XCTAssertEqual(self.viewer.bookmarkArray.count, 2U);
}

- (void)testBrowserSelectionOnTheSecondImageOpensTheSameSpreadWithReturnPositionKeyAndClick
{
	[self enableSiblingKeys];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *root = [self portraitVolume:@"01" count:4];
	NSString *archive = [self copyBook:@"Series/01/001.zip"];
	for (int command = 0; command < 3; ++command) {
		[self open:root expectedPages:5];
		[self.viewer goTo:2 array:nil];
		[self waitForShelf];
		NSString *photo = [root stringByAppendingPathComponent:@"002.jpg"];
		[self assertCenteredShelfIndex:2];
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, photo);
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:1 columns:3];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"001.zip", @"003.jpg+004.jpg"]));
		XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
		XCTAssertEqualObjects([(COThumbnailCell *)[grid.grid cellAtRow:0 column:1] position].item, archive);
		COThumbnailCell *cell = [grid.grid cellAtRow:0 column:2];
		XCTAssertTrue(cell.current);
		XCTAssertEqual(grid.gridPage, 3);
		grid.filled = nil;
		[self loadBook:^{
			if (command == 2) {
				[grid.grid selectCellAtRow:0 column:2];
				[grid imageSelected:grid.grid];
			} else {
				[grid action:[self navigationKey:command ? cell.positionKey : NSCarriageReturnCharacter flags:0]];
			}
		} expectedPages:4];
		XCTAssertFalse(grid.isVisible);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"001.jpg");
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, photo);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testTemporaryGridSpreadOpensTheSelectedSecondImageInSinglePageMode
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:4];
	[self open:root expectedPages:4];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqual([self folderSlots:grid].count, 4U);
	[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg+004.jpg"]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"002.jpg");
	grid.filled = nil;
	[self loadBook:^{ [grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; } expectedPages:4];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"002.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testManualPairingFromMixedGridUsesTheReaderIndexAndBothImageVersions
{
	[self enableSiblingKeys];
	[self.preferences setInteger:1 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:3];
	[self copyBook:@"Series/01/000.zip"];
	[self copyBook:@"Series/01/002.zip"];
	[self openPhoto:[root stringByAppendingPathComponent:@"002.jpg"] expectedPages:3];
	[self.viewer switchBindWithPage:2];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *spread = [grid.grid cellAtRow:0 column:2];
	XCTAssertTrue(spread.readFromLeft);
	XCTAssertEqualObjects(spread.position.item.lastPathComponent, @"002.jpg");
	XCTAssertEqualObjects(spread.pairedPosition.item.lastPathComponent, @"003.jpg");
	NSMenuItem *toggle = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(contextAction:) keyEquivalent:@""];
	toggle.tag = COThumbnailToggleSpread;
	toggle.representedObject = spread.position;
	XCTAssertTrue([grid validateMenuItem:toggle]);
	[self fillBookmarks:grid action:^{ [grid contextAction:toggle]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"000.zip", @"001.jpg", @"002.jpg", @"002.zip", @"003.jpg"]));
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"2"]));
	XCTAssertFalse([grid validateMenuItem:toggle]);
	spread = [grid.grid cellAtRow:0 column:2];
	toggle.representedObject = spread.position;
	[self fillBookmarks:grid action:^{ [grid contextAction:toggle]; }];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"000.zip", @"001.jpg", @"002.jpg+003.jpg", @"002.zip"]));
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"2-3"]));
	[self addImage:@"Series/01/003.jpg" width:901];
	[grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]];
	XCTAssertTrue(grid.isVisible);
	XCTAssertFalse(self.viewer.isOpeningBook);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridExploresArchiveAndPDFWithoutChangingReaderUntilPageConfirmation
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:2];
	[self copyBook:@"Series/01/003.zip"];
	NSString *pdf = [root stringByAppendingPathComponent:@"004.pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:[[NSBundle bundleForClass:self.class]
		pathForResource:@"sample" ofType:@"pdf"] toPath:pdf error:nil]);
	[self openPhoto:[root stringByAppendingPathComponent:@"002.jpg"] expectedPages:2];
	COReadingSequence *reader = self.viewer.readingSequence;
	NSImage *image = self.viewer.image1;
	for (int pass = 0; pass < 3; ++pass) {
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:2 columns:3];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		COThumbnailCell *cover = pass == 0 ? [grid.grid cellAtRow:0 column:0] : [grid.grid cellAtRow:1 column:2];
		NSString *book = cover.position.item;
		XCTAssertEqualObjects(book.lastPathComponent, pass == 0 ? @"003.zip" : @"004.pdf");
		[self explore:grid action:^{ [grid action:[self navigationKey:cover.positionKey flags:0]]; } count:3];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, book);
		XCTAssertFalse(self.viewer.displayContext.readingSequence.listing);
		if (pass == 2) {
			COThumbnailCell *page = [grid.grid cellAtRow:0 column:1];
			[self loadBook:^{ [grid action:[self navigationKey:page.positionKey flags:0]]; } expectedPages:3];
			XCTAssertEqualObjects(self.viewer.readingSequence.root, pdf);
			XCTAssertEqual(self.viewer.nowPage, 2);
			XCTAssertFalse(grid.isVisible);
			XCTAssertEqual(grid.visibleWindow.closeCount, 1U);
		} else {
			[grid action:[self navigationKey:0x1B flags:0]];
			XCTAssertEqual(self.viewer.readingSequence, reader);
			XCTAssertEqual(self.viewer.image1, image);
		}
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)checkMixedGridReturningToLastImage:(int)mode
{
	[self enableSiblingKeys];
	[self.preferences setInteger:mode forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	BOOL left = mode & 1, pairs = mode < 2;
	for (NSNumber *slots in @[@3, @9, @10]) {
		@autoreleasepool {
			int count = (slots.intValue - 1) * (pairs ? 2 : 1);
			NSString *prefix = [NSString stringWithFormat:@"Cases%@/", slots];
			NSString *root = [self portraitVolume:[prefix stringByAppendingString:@"01"] count:count];
			[self copyBook:[NSString stringWithFormat:@"Series/%@01/001.zip", prefix]];
			NSString *other = [self portraitVolume:[prefix stringByAppendingString:@"02"] count:2];
			[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:count];
			ReadingThumbnails *grid = [self installClosedGrid];
			[grid.grid renewRows:3 columns:3];
			[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
			NSArray *initial = [self folderSlots:grid];
			XCTAssertEqual(initial.count, MIN(9, slots.intValue));
			XCTAssertEqualObjects(initial.firstObject, pairs ? @"001.jpg+002.jpg" : @"001.jpg");
			XCTAssertEqualObjects(initial[1], @"001.zip");
			COThumbnailCell *first = [grid.grid cellAtRow:0 column:left ? 0 : 2];
			XCTAssertEqualObjects(first.position.item.lastPathComponent, @"001.jpg");
			XCTAssertTrue(first.current);
			XCTAssertEqual(first.positionKey, left ? 'u' : 'o');
			if (slots.intValue > 9) [self fillBookmarks:grid action:^{ [grid next:nil]; }];
			NSArray *last = [self folderSlots:grid];
			grid.filled = [self expectationWithDescription:@"Next volume"];
			[self loadBook:^{ [grid next:nil]; } expectedPages:2];
			XCTAssertEqualObjects(self.viewer.readingSequence.root, other);
			grid.filled = [self expectationWithDescription:@"Previous volume, last image"];
			[self loadBook:^{ [grid prev:nil]; } expectedPages:count];
			XCTAssertEqualObjects(self.viewer.readingSequence.root, root);
			XCTAssertEqualObjects([self folderSlots:grid], last);
			XCTAssertEqual(grid.gridPage, count + 1);
			XCTAssertEqualObjects(grid.selectedOpenPosition.item, self.viewer.readingSequence.items.lastObject);
			int slot = (slots.intValue - 1) % 9;
			COThumbnailCell *end = [grid.grid cellAtRow:slot / 3 column:left ? slot % 3 : 2 - slot % 3];
			XCTAssertTrue(end.current);
			XCTAssertEqual(end.paired, pairs);
			XCTAssertNotEqual(end.positionKey, 0);
			if (slots.intValue > 9) {
				[self fillBookmarks:grid action:^{ [grid prev:nil]; }];
				XCTAssertEqualObjects([self folderSlots:grid], initial);
				for (NSString *digit in @[@"1", @"0", @"9"]) {
					[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:[digit characterAtIndex:0] flags:0]]; }];
					XCTAssertEqualObjects([self folderSlots:grid], digit.intValue ? last : initial);
				}
			}
			[grid action:[self navigationKey:'t' flags:0]];
			XCTAssertFalse(grid.isVisible);
			XCTAssertTrue(self.viewer.readingSequence.loader.usesImagePages);
			XCTAssertEqual(self.viewer.co_secondImagePageIndex, count - 1);
			[self.viewer setValue:nil forKey:@"thumController"];
		}
	}
}

- (void)testMixedGridReturnsRightToLeftInSpreads { [self checkMixedGridReturningToLastImage:0]; }
- (void)testMixedGridReturnsLeftToRightInSpreads { [self checkMixedGridReturningToLastImage:1]; }
- (void)testMixedGridReturnsRightToLeftInSingles { [self checkMixedGridReturningToLastImage:2]; }
- (void)testMixedGridReturnsLeftToRightInSingles { [self checkMixedGridReturningToLastImage:3]; }

- (void)testShuffledMixedGridShowsTheActualReadingOrderAndKeepsTheOtherItems
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:8];
	[self copyBook:@"Series/01/003.zip"];
	[self copyBook:@"Series/01/006.zip"];
	[self portraitVolume:@"01/Bonus" count:6];
	[self openPhoto:[root stringByAppendingPathComponent:@"003.jpg"] expectedPages:8];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	NSArray *normal = [self folderSlots:grid];
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:shuffle]; }];
	NSArray *expected = [self folderSlots:grid];
	NSMutableArray *files = [NSMutableArray array];
	for (NSString *slot in expected) {
		if ([slot.pathExtension isEqual:@"jpg"]) [files addObjectsFromArray:[slot componentsSeparatedByString:@"+"]];
	}
	XCTAssertEqualObjects(files, [self.viewer.readingSequence.items valueForKey:@"lastPathComponent"]);
	XCTAssertTrue([expected containsObject:@"003.zip"]);
	XCTAssertTrue([expected containsObject:@"006.zip"]);
	XCTAssertTrue([expected containsObject:@"Bonus"]);
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"003.jpg");
	[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
	XCTAssertFalse(grid.spreadButton.state);
	[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
	XCTAssertEqualObjects([self folderSlots:grid], expected);
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:shuffle]; }];
	XCTAssertEqualObjects([self folderSlots:grid], normal);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testEditingAnExploredArchiveSpreadUsesItsOwnModeAndRecordBeforeConfirmation
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:2];
	NSString *book = [self copyBook:@"Series/01/003.zip"];
	NSDictionary *record = @{@"alias":[self.viewer aliasDataFromPath:book], @"temppath":book, @"readMode":@0};
	[self.preferences setObject:@{@"archive":record} forKey:@"BookSettings"];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	XCTAssertFalse(self.viewer.readsSpreads);
	COReadingSequence *reader = self.viewer.readingSequence;
	NSImage *image = self.viewer.image1;
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *cover = [grid.grid cellAtRow:0 column:0];
	[self explore:grid action:^{ [grid action:[self navigationKey:cover.positionKey flags:0]]; } count:3];
	COThumbnailCell *page = [grid.grid cellAtRow:0 column:2];
	XCTAssertTrue(page.paired);
	NSMenuItem *toggle = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(contextAction:) keyEquivalent:@""];
	toggle.tag = COThumbnailToggleSpread;
	toggle.representedObject = page.position;
	XCTAssertTrue([grid validateMenuItem:toggle]);
	[self fillBookmarks:grid action:^{ [grid contextAction:toggle]; }];
	XCTAssertFalse(page.paired);
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertEqual(self.viewer.image1, image);
	XCTAssertEqual([[self.viewer valueForKey:@"marksArray"] count], 0U);
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"][@"archive"][@"marks"], (@[@"1"]));
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
	[self loadBook:^{ [grid action:[self navigationKey:page.positionKey flags:0]]; } expectedPages:3];
	XCTAssertEqual(grid.visibleWindow.closeCount, 1U);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, book);
	XCTAssertTrue(self.viewer.readsSpreads);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"1"]));
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSiblingKeyWhileListingAChapterUsesTheChapterEvenInTheOnlyVolume
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *chapter = [self portraitVolume:@"01/01" count:2];
	NSString *other = [self portraitVolume:@"01/02" count:3];
	NSString *volume = chapter.stringByDeletingLastPathComponent;
	[self open:volume expectedPages:5];
	[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
	[self waitForShelf];
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[volume]));
	XCTAssertNil([self.viewer.displayActions commandForAction:COViewerNextFolder]);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self.viewer showThumbnail];
	XCTAssertTrue(grid.awaitingFolderItems);
	XCTAssertEqual(self.siblings.submenu.numberOfItems, 0);
	XCTAssertNotNil([self.viewer.displayActions commandForAction:COViewerNextFolder]);
	[grid action:[self navigationKey:NSDownArrowFunctionKey flags:0]];
	[self waitForGrid:grid atPath:other];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, volume);
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [chapter stringByAppendingPathComponent:@"001.jpg"]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testClosingAnUnpublishedChapterOrItsParentRestoresTheVolumeAndRejectsOldResults
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *chapter = [self portraitVolume:@"01/01" count:4];
	NSString *volume = chapter.stringByDeletingLastPathComponent;
	NSString *next = [self portraitVolume:@"02" count:3];
	[self open:volume expectedPages:4];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	COReadingSequence *reader = self.viewer.readingSequence;
	NSImage *a = self.viewer.image1, *b = self.viewer.image2;
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	for (int pass = 0; pass < 2; ++pass) {
		[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
		[self waitForShelf];
		NSMenuItem *stale = [self siblingItemForPath:next];
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:2 columns:3];
		if (pass) [self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		NSDictionary *ready = [self holdCompletion:^{
			if (pass) [grid action:[self navigationKey:'q' flags:0]];
			else [self.viewer showThumbnail];
		}];
		XCTAssertNil(stale.menu);
		[self.viewer openFromSameDir:stale];
		[grid action:[self navigationKey:0x1B flags:0]];
		[self.viewer preparePresentation:[ready mutableCopy]];
		[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
		[self waitForShelf];
		XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], (@[volume, next]));
		XCTAssertFalse(grid.isVisible);
		XCTAssertFalse(self.viewer.isOpeningBook);
		XCTAssertEqual(self.viewer.readingSequence, reader);
		XCTAssertEqual(self.viewer.displayContext.readingSequence, reader);
		XCTAssertEqual(self.viewer.image1, a);
		XCTAssertEqual(self.viewer.image2, b);
		XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testExplorationRejectsDirectoryReplacementAfterEnumerationBeforePublication
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:2];
	NSString *child = [self portraitVolume:@"01/003" count:2];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COReadingSequence *listing = self.viewer.displayContext.readingSequence;
	COThumbnailCell *folder = [grid.grid cellAtRow:0 column:0];
	NSDictionary *ready = [self holdCompletion:^{ [grid action:[self navigationKey:folder.positionKey flags:0]]; }];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:child toPath:[child stringByAppendingString:@"-old"] error:nil]);
	[self portraitVolume:@"01/003" count:3];
	[self.viewer preparePresentation:[ready mutableCopy]];
	XCTAssertEqual(self.viewer.displayContext.readingSequence, listing);
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertTrue(grid.isVisible);
	XCTAssertNotNil(self.viewer.openingFailure);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testTemporaryReaderPairInSinglePageModeLeavesTheMixedGridInSingles
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:5];
	[self copyBook:@"Series/01/002.zip"];
	[self openPhoto:[root stringByAppendingPathComponent:@"002.jpg"] expectedPages:5];
	[self.viewer co_performSwitchSingle];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertFalse(self.viewer.readsSpreads);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg", @"002.jpg", @"002.zip", @"003.jpg", @"004.jpg", @"005.jpg"]));
	COThumbnailCell *current = [grid.grid cellAtRow:0 column:1];
	[grid action:[self navigationKey:current.positionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(grid.isVisible);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse(self.viewer.readsSpreads);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testPairWithPreviousAtTheEndOfAChapterDoesNotConsumeTheNextChapter
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *chapter = [self portraitVolume:@"01/01" count:3];
	NSString *next = [self portraitVolume:@"01/02" count:2];
	[self open:chapter.stringByDeletingLastPathComponent expectedPages:5];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	item.tag = 11;
	XCTAssertTrue([self.viewer validateMenuItem:item]);
	XCTAssertEqualObjects(item.title, NSLocalizedString(@"Pair with Previous Page", @""));
	[self.viewer setValue:nil forKey:@"window"];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"003.jpg"]));
	COThumbnailCell *last = [grid.grid cellAtRow:0 column:1];
	NSMenuItem *toggle = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(contextAction:) keyEquivalent:@""];
	toggle.tag = COThumbnailToggleSpread;
	toggle.representedObject = last.position;
	XCTAssertTrue([grid validateMenuItem:toggle]);
	[self fillBookmarks:grid action:^{ [grid contextAction:toggle]; }];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg", @"002.jpg+003.jpg"]));
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"2-3"]));
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [next stringByAppendingPathComponent:@"001.jpg"]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testAutoGridAndManualGridShareTheJPEGThresholdAndInterveningItems
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	for (NSNumber *limit in @[@740, @700]) {
		[self.viewer setValue:limit forKey:@"singleSetting"];
		NSString *root = [self portraitVolume:limit.stringValue count:3];
		[self copyBook:[NSString stringWithFormat:@"Series/%@/001.zip", limit]];
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:2 columns:3];
		grid.filled = [self expectationWithDescription:@"Automatic folder grid"];
		[self open:root expectedPages:3];
		grid.filled = nil;
		NSArray *expected = limit.intValue == 740 ? @[@"001.jpg+002.jpg", @"001.zip", @"003.jpg"] :
			@[@"001.jpg", @"001.zip", @"002.jpg", @"003.jpg"];
		XCTAssertTrue(grid.isVisible);
		XCTAssertEqualObjects([self folderSlots:grid], expected);
		XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"001.jpg");
		[grid action:[self navigationKey:0x1B flags:0]];
		XCTAssertEqual(self.viewer.hasSecondImage, limit.intValue == 740);
		grid = [self installClosedGrid];
		[grid.grid renewRows:2 columns:3];
		[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:'t' flags:0]]; }];
		XCTAssertEqualObjects([self folderSlots:grid], expected);
		[grid action:[self navigationKey:0x1B flags:0]];
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testBrowserGridDistinguishesForcedLegacySingleFromExplicitPhotoMode
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *root = [self portraitVolume:@"01" count:3];
	[self copyBook:@"Series/01/001.zip"];
	[self open:root expectedPages:4];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	for (NSNumber *explicit in @[@NO, @YES]) {
		NSMutableDictionary *mode = [@{@"temppath":root, @"alias":[self.viewer aliasDataFromPath:root],
			@"photoSequence":@YES, @"directoryRecursive":@NO, @"readMode":@3} mutableCopy];
		if (explicit.boolValue) mode[@"explicitImageMode"] = @YES;
		[self.preferences setObject:@{@"photo":mode} forKey:@"BookSettings"];
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:2 columns:3];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		NSArray *expected = explicit.boolValue ? @[@"001.jpg", @"001.zip", @"002.jpg", @"003.jpg"] :
			@[@"001.jpg+002.jpg", @"001.zip", @"003.jpg"];
		XCTAssertEqualObjects([self folderSlots:grid], expected);
		XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"002.jpg");
		if (!explicit.boolValue) XCTAssertFalse([(COThumbnailCell *)[grid.grid cellAtRow:0 column:2] readFromLeft]);
		[grid action:[self navigationKey:0x1B flags:0]];
		XCTAssertTrue(self.viewer.isBookShelf);
		XCTAssertEqual(self.viewer.nowPage, 3);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testSpreadContextMenuTargetsTheImageUnderThePointerInBothDirections
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:2];
	[self copyBook:@"Series/01/001.zip"];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	for (int left = 0; left < 2; ++left) {
		for (int half = 0; half < 2; ++half) {
			[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
			[self.viewer changeReaderMode:left];
			[self.viewer waitForInFlightLoad];
			ReadingThumbnails *grid = [self installClosedGrid];
			[grid.grid renewRows:1 columns:3];
			NSMenu *menu = [[(id)NSApp.delegate valueForKeyPath:@"thumController.contextMenu"] copy];
			XCTAssertEqual(menu.numberOfItems, 3);
			XCTAssertNil([menu itemWithTag:1]);
			XCTAssertNil([menu itemWithTag:3]);
			grid.grid.menu = menu;
			[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
			int column = left ? 0 : 2;
			COThumbnailCell *spread = [grid.grid cellAtRow:0 column:column];
			XCTAssertTrue(spread.paired);
			XCTAssertEqual(spread.readFromLeft, left);
			NSRect image = [spread imageRectForBounds:[grid.grid cellFrameAtRow:0 column:column]];
			grid.grid.contextPoint = NSMakePoint(NSMinX(image) + NSWidth(image) * (half ? 0.75 : 0.25), NSMidY(image));
			NSMenuItem *action = [grid.grid.menu itemWithTag:COThumbnailToggleSpread];
			COReadingPosition *file = left == half ? spread.pairedPosition : spread.position;
			XCTAssertNotNil(file);
			XCTAssertEqual([grid.grid positionForContextItem:action], file);
			XCTAssertTrue([grid validateMenuItem:action]);
			[self fillBookmarks:grid action:^{ [grid contextAction:action]; }];
			[grid action:[self navigationKey:0x1B flags:0]];
			[self.viewer waitForInFlightLoad];
			XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, file.item);
			XCTAssertFalse(self.viewer.hasSecondImage);
			XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[left == half ? @"2" : @"1"]));
			[self.viewer setValue:nil forKey:@"thumController"];
		}
	}
}

- (void)testOpenGridUpdatesTheReaderSpreadAfterAChangeToDefaults
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.preferences setInteger:740 forKey:@"SingleSetting"];
	[self.preferences setInteger:1 forKey:@"GoToLastPage"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *root = [self portraitVolume:@"01" count:3];
	[self copyBook:@"Series/01/002.zip"];
	[self openPhoto:[root stringByAppendingPathComponent:@"002.jpg"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	NSArray *pairs = @[@"001.jpg+002.jpg", @"002.zip", @"003.jpg"];
	NSArray *singles = @[@"001.jpg", @"002.jpg", @"002.zip", @"003.jpg"];
	XCTAssertEqualObjects([self folderSlots:grid], pairs);
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self fillBookmarks:grid action:^{ [self.viewer applyReadingDefaultsResettingOverrides:NO]; }];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self folderSlots:grid], singles);
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self fillBookmarks:grid action:^{ [self.viewer applyReadingDefaultsResettingOverrides:NO]; }];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self folderSlots:grid], pairs);
	[self.preferences setInteger:700 forKey:@"SingleSetting"];
	[self fillBookmarks:grid action:^{ [self.viewer setPreferences]; }];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self folderSlots:grid], singles);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"002.jpg");
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testExploredBookKeepsItsOwnShuffledMarksAndRestoresNormalPairings
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:2];
	NSString *book = [self copyBook:@"Series/01/000.zip"];
	NSDictionary *record = @{@"alias":[self.viewer aliasDataFromPath:book], @"temppath":book, @"marks":@[@"3"]};
	[self.preferences setObject:@{@"archive":record} forKey:@"BookSettings"];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *cell = [grid.grid cellAtRow:0 column:2];
	[self explore:grid action:^{ [grid action:[self navigationKey:cell.positionKey flags:0]]; } count:3];
	NSArray *ordered = self.viewer.displayContext.readingSequence.items;
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:shuffle]; }];
	NSArray *shuffled = self.viewer.displayContext.readingSequence.items;
	// Sorting retains the selected file at its new index. Start at the first page explicitly.
	[self fillBookmarks:grid action:^{ [grid performGridAction:5 repeating:NO]; }];
	XCTAssertEqual(cell.position.index, 0);
	XCTAssertTrue(cell.paired);
	NSMenuItem *toggle = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(contextAction:) keyEquivalent:@""];
	toggle.tag = COThumbnailToggleSpread;
	toggle.representedObject = cell.position;
	[self fillBookmarks:grid action:^{ [grid contextAction:toggle]; }];
	XCTAssertFalse(cell.paired);
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"][@"archive"][@"marks"], (@[@"3"]));
	XCTAssertEqual([[self.viewer valueForKey:@"marksArray"] count], 0U);
	XCTAssertFalse(self.viewer.availableBookmarks.count);
	[self loadBook:^{ [grid action:[self navigationKey:cell.positionKey flags:0]]; } expectedPages:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, shuffled);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"1"]));
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	[self.viewer addBookmarkWithPage:1];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self.viewer changeSortModeMenu:shuffle];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, ordered);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"3"]));
	XCTAssertTrue([self.viewer isBookmarkedPage:(int)[ordered indexOfObject:shuffled.firstObject] + 1]);
}

- (void)testAChildThatEmptiesDuringOpeningKeepsItsParentAndNoActionablePage
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:2];
	NSString *child = [self portraitVolume:@"01/003" count:1];
	NSString *page = [child stringByAppendingPathComponent:@"001.jpg"];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *cell = [grid.grid cellAtRow:0 column:0];
	XCTAssertEqualObjects(cell.position.item, child);
	// Empty directories are normally omitted. Empty this one on the disk
	// queue between accepting the key and enumerating its contents.
	dispatch_semaphore_t selected = dispatch_semaphore_create(0);
	XCTestExpectation *busy = [self expectationWithDescription:@"Disk occupied"];
	[COImageRequests enqueueRead:[NSBlockOperation blockOperationWithBlock:^{
		[busy fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(selected, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
		XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:page error:nil]);
	}] priority:COReadSelected];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	[self explore:grid action:^{
		[grid action:[self navigationKey:cell.positionKey flags:0]];
		dispatch_semaphore_signal(selected);
	} count:0];
	XCTAssertTrue(self.viewer.displayContext.readingSequence.loader.showsEmptyPlaceholder);
	XCTAssertNil(grid.selectedOpenPosition);
	XCTAssertNil(self.viewer.openingFailure);
	XCTAssertEqualObjects(self.viewer.parentBookName, root.lastPathComponent);
	[self portraitVolume:@"01/003" count:1];
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:3];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, child);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testDismissDuringPhotoDateOrderAndPairingLookupCannotReplaceTheNewGrid
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:3];
	[self copyBook:@"Series/01/002.zip"];
	// The saved photo sort is different from the active folder browser order.
	int time = 100;
	for (NSString *name in @[@"003.jpg", @"001.jpg", @"002.jpg"]) {
		NSDate *date = [NSDate dateWithTimeIntervalSince1970:time++];
		XCTAssertTrue([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:date}
			ofItemAtPath:[root stringByAppendingPathComponent:name] error:nil]);
	}
	NSDictionary *saved = @{@"temppath":root, @"alias":[self.viewer aliasDataFromPath:root],
		@"photoSequence":@YES, @"directoryRecursive":@NO, @"sortMode":@3};
	[self.preferences setObject:@{@"photo":saved} forKey:@"BookSettings"];
	[self open:root expectedPages:4];
	[self.viewer.displayActions selectSort:0];
	[self waitForShelf];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	dispatch_semaphore_t release = dispatch_semaphore_create(0);
	XCTestExpectation *started = [self expectationWithDescription:@"Photo order resolved off the main thread"];
	self.viewer.beforePairingLookup = ^(COImageLoader *photos) {
		XCTAssertFalse(NSThread.isMainThread);
		XCTAssertEqualObjects([photos.pathArray valueForKey:@"lastPathComponent"], (@[@"001.jpg", @"002.jpg", @"003.jpg"]));
		[started fulfill];
		if (!NSThread.isMainThread)
			XCTAssertEqual(dispatch_semaphore_wait(release, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer showThumbnail];
	[self waitForExpectationsWithTimeout:5 handler:nil];
	self.viewer.beforePairingLookup = nil;
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqual(self.viewer.nowPage, 1);
	grid.visibleWindow.closeCount = 0;
	grid.visibleWindow.orderedOut = YES;
	[self fillBookmarks:grid action:^{
		[self.viewer showThumbnail];
		dispatch_semaphore_signal(release);
	}];
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"002.zip", @"003.jpg"]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"001.jpg");
	[self loadBook:^{ [grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; } expectedPages:3];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"001.jpg");
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"002.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testResetInAnExploredBookClearsItsManualPairingAndLeavesTheReaderIntact
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:2];
	NSString *book = [self copyBook:@"Series/01/000.zip"];
	NSDictionary *record = @{@"alias":[self.viewer aliasDataFromPath:book], @"temppath":book, @"marks":@[@"1"]};
	[self.preferences setObject:@{@"archive":record} forKey:@"BookSettings"];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	[self.viewer co_performSwitchSingle];
	XCTAssertFalse(self.viewer.hasSecondImage);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *cell = [grid.grid cellAtRow:0 column:2];
	[self explore:grid action:^{ [grid action:[self navigationKey:cell.positionKey flags:0]]; } count:3];
	XCTAssertFalse(cell.paired);
	[self fillBookmarks:grid action:^{ [self.viewer deleteSettings:nil]; }];
	XCTAssertTrue(cell.paired);
	XCTAssertNil([self.preferences dictionaryForKey:@"BookSettings"][@"archive"][@"marks"]);
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"1"]));
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testDismissingTheItemGridKeepsBothOriginalImagesAndReadingHistory
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:6];
	[self copyBook:@"Series/01/000.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"003.jpg"];
	[self openPhoto:photo expectedPages:6];
	COReadingSequence *reader = self.viewer.readingSequence;
	NSImage *first = self.viewer.image1, *second = self.viewer.image2;
	XCTAssertNotNil(second);
	NSDictionary *before = [self.preferences persistentDomainForName:self.suite];
	for (NSNumber *key in @[@('t'), @(0x1B)]) {
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:1 columns:2];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
		XCTAssertEqualObjects(grid.status.stringValue, @"4-7/7");
		[self fillBookmarks:grid action:^{ [grid prev:nil]; }];
		XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"000.cbz");
		[grid action:[self navigationKey:key.unsignedShortValue flags:0]];
		XCTAssertFalse(grid.isVisible);
		XCTAssertEqual(self.viewer.readingSequence, reader);
		XCTAssertEqual(self.viewer.image1, first);
		XCTAssertEqual(self.viewer.image2, second);
		XCTAssertEqualObjects([self.preferences persistentDomainForName:self.suite], before);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"005.jpg");
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)assertExpiredTarget:(id<COViewerActions>)target
{
	XCTAssertNotNil(target);
	XCTAssertFalse(target.current);
	XCTAssertNil(target.context);
	XCTAssertNil([target commandForAction:0]);
	XCTAssertFalse([target performAction:0 repeating:NO]);
}

- (void)testAReaderActionCannotReviveAfterClosingTheGridOrOpeningAnotherBook
{
	[self enableSiblingKeys];
	[self open:self.book];
	ReadingThumbnails *grid = [self installClosedGrid];
	id<COViewerActions> reader = self.viewer.displayActions;
	XCTAssertEqual(reader.surface, COInputReader);
	XCTAssertTrue(reader.current);
	XCTAssertNil([reader commandForAction:-1]);
	XCTAssertNil([reader commandForAction:COMouseOpenSelectedItem]);
	XCTAssertFalse([reader performAction:COViewerShowFolderItems + 1 repeating:NO]);
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self assertExpiredTarget:reader];
	id<COViewerActions> panel = self.viewer.displayActions;
	XCTAssertEqual(panel.surface, COInputThumbnails);
	XCTAssertEqual(panel.context, self.viewer);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self assertExpiredTarget:reader];
	[self assertExpiredTarget:panel];
	XCTAssertNil([self.viewer actionsForGrid:grid]);
	id<COViewerActions> reopened = self.viewer.displayActions;
	XCTAssertTrue(reopened.current);
	[self open:self.other];
	[self assertExpiredTarget:reopened];
	[reopened selectReadingMode:1];
	[reopened selectSort:1];
	XCTAssertEqual(self.viewer.readMode, 2);
	XCTAssertEqual(self.viewer.sortMode, 0);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testAReusedPanelRejectsActionsAndCellsFromItsPreviousGrid
{
	[self enableSiblingKeys];
	[self open:self.book];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	id<COGridActions> first = [self.viewer actionsForGrid:grid];
	COReadingPosition *old = grid.cell.position;
	[self fillBookmarks:grid action:^{ [grid next:nil]; }];
	[self assertExpiredTarget:first];
	XCTAssertEqual([first stepFromRange:NSMakeRange(0, 1) count:2 forward:YES].kind, COStay);
	id<COGridActions> second = [self.viewer actionsForGrid:grid];
	XCTAssertEqual(old.sequence, second.context.readingSequence);
	XCTAssertEqual(grid.cell.position.index, 1);
	XCTAssertFalse([first readPosition:old]);
	XCTAssertFalse([second readPosition:old]);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	XCTAssertFalse(self.viewer.bookmarkUndoManager.canUndo);
	[grid action:[self navigationKey:0x1B flags:0]];
	grid.visibleWindow.closeCount = 0;
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self assertExpiredTarget:second];
	XCTAssertEqual(grid.cell.position.index, old.index);
	XCTAssertNotEqual(grid.cell.position, old);
	XCTAssertFalse([[self.viewer actionsForGrid:grid] readPosition:old]);
	XCTAssertFalse(self.viewer.bookmarkUndoManager.canUndo);
	id<COViewerActions> beforeReplacement = self.viewer.displayActions;
	ReadingThumbnails *replacement = [self attachTestGrid];
	[self assertExpiredTarget:beforeReplacement];
	XCTAssertNil([self.viewer actionsForGrid:grid]);
	XCTAssertTrue([self.viewer actionsForGrid:replacement].current);
	[grid action:[self navigationKey:0x1B flags:0]];
	[grid performGridAction:18 repeating:NO];
	[beforeReplacement performAction:18 repeating:NO];
	XCTAssertTrue(replacement.isVisible);
	XCTAssertEqual(replacement.visibleWindow.closeCount, 0U);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testRetainingAnInputTargetDoesNotRetainTheClosedBookOrItsLoader
{
	__weak COReadingSequence *sequence;
	__weak COImageLoader *loader;
	id<COViewerActions> actions;
	@autoreleasepool {
		COImageLoader *source = [[COImageLoader alloc] initWithPath:self.book readSubFolder:NO controller:nil];
		COReadingSequence *order = [[COReadingSequence alloc] initWithLoader:source outerArchive:nil];
		[self.viewer setValue:order forKey:@"readingSequence"];
		actions = self.viewer.displayActions;
		sequence = order;
		loader = source;
		XCTAssertEqual(actions.context.readingSequence.loader, source);
		[self.viewer setValue:nil forKey:@"readingSequence"];
	}
	XCTAssertNil(sequence);
	XCTAssertNil(loader);
	[self assertExpiredTarget:actions];
}

- (void)testDelayedScrollCannotAdvanceTheGridThatReplacedItsTarget
{
	[self enableSiblingKeys];
	[self open:self.book];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	CGEventRef scroll = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, -1);
	NSEvent *event = [NSEvent eventWithCGEvent:scroll];
	CFRelease(scroll);
	[grid wheelAction:event];
	NSTimer *old = [grid valueForKey:@"wheelTimer"];
	XCTAssertTrue(old.isValid);
	__block NSTimer *fresh;
	[self fillBookmarks:grid action:^{
		[grid next:nil];
		[grid wheelAction:event];
		fresh = [grid valueForKey:@"wheelTimer"];
		XCTAssertNotEqual(fresh, old);
		fresh.fireDate = NSDate.distantFuture;
		[old fire];
	}];
	XCTAssertEqual(grid.cell.position.index, 1);
	[self fillBookmarks:grid action:^{ [fresh fire]; }];
	XCTAssertEqual(grid.cell.position.index, 2);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGestureStartedBeforeBrowsingCannotFinishOnTheRestoredReader
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer setValue:@[@{@"action":@16, @"button":@6000, @"modifier":@0}] forKey:@"mouseArray"];
	ReadingThumbnails *grid = [self installClosedGrid];
	COTestGesture *gesture = [COTestGesture new];
	gesture.phase = NSEventPhaseBegan;
	gesture.magnification = 0.15;
	[self.canvas magnifyWithEvent:(NSEvent *)gesture];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[grid action:[self navigationKey:0x1B flags:0]];
	gesture.phase = NSEventPhaseChanged;
	[self.canvas magnifyWithEvent:(NSEvent *)gesture];
	XCTAssertFalse(self.viewer.bookmarkUndoManager.canUndo);
	gesture.phase = NSEventPhaseBegan;
	[self.canvas magnifyWithEvent:(NSEvent *)gesture];
	gesture.phase = NSEventPhaseChanged;
	[self.canvas magnifyWithEvent:(NSEvent *)gesture];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testRemoteRepeatCanPageButCannotCloseOrReorderTheGrid
{
	[self enableSiblingKeys];
	[self open:self.book];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid setPageKey:@[@{@"key":@"a", @"modifier":@100, @"action":@0},
		@{@"key":@"b", @"modifier":@100, @"action":@46},
		@{@"key":@"c", @"modifier":@100, @"action":@47}]];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self.viewer timeredRemoteButtonEvent:@"b" repeating:YES];
	[self.viewer timeredRemoteButtonEvent:@"c" repeating:YES];
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqual(self.viewer.displayContext.sortMode, 0);
	[self fillBookmarks:grid action:^{ [self.viewer timeredRemoteButtonEvent:@"a" repeating:YES]; }];
	XCTAssertEqual(grid.cell.position.index, 1);
	[self.viewer timeredRemoteButtonEvent:@"b" repeating:NO];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBookmarkEditsAndUndoAreUnavailableUntilTheGridCloses
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	NSWindow *host = [self makeShortcutWindow];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	@try {
		[self.viewer addBookmarkWithPage:1];
		NSUndoManager *reader = host.undoManager;
		XCTAssertTrue(reader.canUndo);
		NSMenuItem *edit = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(editBookmark:) keyEquivalent:@""];
		XCTAssertTrue([self.viewer validateMenuItem:edit]);
		self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
			XCTFail(@"The thumbnail panel must not open the bookmark editor");
			return NO;
		};
		[self fillBookmarks:grid action:^{
			[self.viewer showThumbnail];
			XCTAssertTrue(self.viewer.awaitingFolderItems);
			XCTAssertNotEqual(host.undoManager, reader);
			XCTAssertFalse([self.viewer validateMenuItem:edit]);
			XCTAssertNil([self.viewer.displayActions commandForAction:10]);
			[self.viewer editBookmark:nil];
			XCTAssertFalse(host.undoManager.canUndo);
		}];
		COThumbnailCell *cover = [grid.grid cellAtRow:0 column:3];
		XCTAssertTrue(cover.position.cover);
		XCTAssertEqual(self.viewer.displayContext.availableBookmarks.count, 1U);
		ThumbnailPanel *panel = [(id)NSApp.delegate valueForKeyPath:@"thumController.thumbnailWindow"];
		XCTAssertNotNil(panel);
		XCTAssertNil(panel.undoManager);
		XCTAssertFalse(host.undoManager.canUndo);
		XCTAssertFalse([self.viewer validateMenuItem:edit]);
		XCTAssertNil([self.viewer.displayActions commandForAction:10]);
		[self.viewer editBookmark:nil];
		[self.viewer addBookmarkWithPage:2];
		XCTAssertFalse([self.viewer removeBookmarkWithPage:1]);
		XCTAssertEqual(self.viewer.displayContext.availableBookmarks.count, 1U);
		XCTAssertFalse([self.viewer isBookmarkedPage:2]);
		XCTAssertEqualObjects(self.viewer.displayContext.availableBookmarks.firstObject[@"shelfItem"][@"temppath"], [root stringByAppendingPathComponent:@"1.png"]);
		XCTAssertTrue(reader.canUndo);
		[grid action:[self navigationKey:0x1B flags:0]];
		XCTAssertEqual(host.undoManager, reader);
		XCTAssertTrue([self.viewer isBookmarkedPage:1]);
		[host.undoManager undo];
		XCTAssertFalse([self.viewer isBookmarkedPage:1]);
		XCTAssertTrue([self.viewer validateMenuItem:edit]);
		XCTAssertTrue(host.undoManager.canRedo);
		[host.undoManager redo];
		XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	} @finally {
		[self.viewer setValue:nil forKey:@"thumController"];
		host.delegate = nil;
		[host close];
		[self.viewer setValue:nil forKey:@"window"];
	}
}

- (void)testFolderDiscoveryAndSortingExpireThePreviousInputTarget
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"2.png"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	__block id<COViewerActions> waiting;
	[self fillBookmarks:grid action:^{
		[self.viewer showThumbnail];
		waiting = self.viewer.displayActions;
		XCTAssertEqual(waiting.surface, COInputThumbnails);
		XCTAssertNil(waiting.context.readingSequence);
		XCTAssertNil([waiting commandForAction:10]);
		XCTAssertNil([waiting commandForAction:45]);
		[waiting selectSort:5];
		[waiting selectReadingMode:1];
		[waiting resetSettings];
		XCTAssertFalse(self.viewer.sortDescending);
		XCTAssertEqual(self.viewer.readMode, 2);
	}];
	[self assertExpiredTarget:waiting];
	id<COGridActions> ascending = [self.viewer actionsForGrid:grid];
	COReadingPosition *position = grid.cell.position;
	[self fillBookmarks:grid action:^{ [ascending selectSort:5]; }];
	[self assertExpiredTarget:ascending];
	[ascending resetSettings];
	[ascending selectSort:4];
	XCTAssertFalse([ascending readPosition:position]);
	XCTAssertTrue(self.viewer.displayContext.sortDescending);
	XCTAssertEqual(self.viewer.displayContext.availableBookmarks.count, 0U);
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertTrue(self.viewer.sortDescending);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testMixedFolderMouseAndKeyboardCommandsStayWithTheVisibleOrder
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:6];
	[self copyBook:@"Series/01/000.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"003.jpg"] expectedPages:6];
	NSImage *first = self.viewer.image1, *second = self.viewer.image2;
	XCTAssertNotNil(second);
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self.viewer setValue:@[@{@"action":@25, @"button":@3, @"modifier":@0},
		@{@"action":@56, @"button":@4, @"modifier":@0}, @{@"action":@58, @"button":@5, @"modifier":@0},
		@{@"action":@16, @"button":@6, @"modifier":@0}, @{@"action":@17, @"button":@7, @"modifier":@0}]
		forKey:@"mouseArray"];
	for (int button = 3; button <= 5; ++button) {
		[self fillBookmarks:grid action:^{ XCTAssertTrue([self.viewer getMouseAction:button mod:0 mode:0 left:NO]); }];
		XCTAssertTrue(self.viewer.displayContext.readFromLeft);
		XCTAssertEqual(self.viewer.displayContext.sortMode, button == 3 ? 0 : button == 4 ? 2 : 1);
	}
	for (int button = 6; button <= 7; ++button)
		XCTAssertTrue([self.viewer getMouseAction:button mod:0 mode:0 left:NO]);
	NSMenuItem *menu = [NSMenuItem new];
	menu.tag = 45;
	[self fillBookmarks:grid action:^{ [self.viewer performViewerMenuAction:menu]; }];
	XCTAssertEqual(self.viewer.displayContext.sortMode, 0);
	[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:NSRightArrowFunctionKey flags:0]]; }];
	XCTAssertEqualObjects(grid.status.stringValue, @"1-3/7");
	[self.viewer keyAction:[self navigationKey:0x1B flags:0]];
	XCTAssertFalse(grid.isVisible);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"003.jpg");
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"004.jpg");
	XCTAssertEqual(self.viewer.image1, first);
	XCTAssertEqual(self.viewer.image2, second);
	XCTAssertEqual(self.viewer.readMode, 1);
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertFalse(self.viewer.bookmarkUndoManager.canUndo);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testClosingTheGridInvalidatesAReaderFileConfirmation
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	__weak ReadingPositionViewer *viewer = self.viewer;
	self.viewer.duringConfirmation = ^{
		[viewer showThumbnail];
		[grid.visibleWindow performClose:grid];
	};
	[self.viewer trashPosition:[self.viewer displayedPositionAtIndex:0]];
	XCTAssertEqual(self.viewer.confirmations, 1U);
	XCTAssertNil(self.viewer.trashTarget);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testImageAndBookKeysInTheOverlayResolveTheVisibleItemByPath
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:4];
	NSString *archive = [self copyBook:@"Series/01/000.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:4];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid next:nil]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"003.jpg");
	[grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"003.jpg");
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"004.jpg");
	grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *book = [grid.grid cellAtRow:0 column:2];
	XCTAssertEqualObjects(book.position.item, archive);
	XCTAssertNotEqual(book.positionKey, 0);
	[self explore:grid action:^{ [grid action:[self navigationKey:book.positionKey flags:0]]; } count:3];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, archive);
	XCTAssertTrue(grid.isVisible);
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:5];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, archive);
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testClickingAnArchiveInTheOverlayCentersItsCoverInTheFolder
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[grid.grid selectCellAtRow:0 column:1];
	XCTAssertEqualObjects([(COThumbnailCell *)grid.grid.keyCell position].item, archive);
	[self loadBook:^{ [grid imageSelected:grid.grid]; } expectedPages:4];
	XCTAssertFalse(grid.isVisible);
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, archive);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testCancellingFolderThumbnailsOnASlowDriveCannotReopenThePanel
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	COReadingSequence *reader = self.viewer.readingSequence;
	ReadingThumbnails *grid = [self installClosedGrid];
	XCTestExpectation *started = [self expectationWithDescription:@"Disk queue busy"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	[COImageRequests enqueueRead:[NSBlockOperation blockOperationWithBlock:^{
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	}] priority:COReadSelected];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	[self.viewer keyAction:[self navigationKey:'t' flags:0]];
	XCTAssertTrue(grid.isVisible);
	XCTAssertTrue(self.viewer.isOpeningBook);
	[grid action:[self navigationKey:'1' flags:0]];
	XCTAssertTrue(self.viewer.isOpeningBook);
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertFalse(grid.isVisible);
	XCTAssertFalse(self.viewer.isOpeningBook);
	dispatch_semaphore_signal(resume);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse(grid.isVisible);
	grid.visibleWindow.closeCount = 0;
	grid.visibleWindow.orderedOut = YES;
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"2.png");
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridNavigationBeforeFolderEnumerationDoesNotCancelItsOwnListing
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:6];
	[self copyBook:@"Series/01/000.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"001.jpg"];
	[self openPhoto:photo expectedPages:6];
	NSArray *keys = @[[self navigationKey:'1' flags:0], [self navigationKey:NSLeftArrowFunctionKey flags:NSEventModifierFlagOption],
		[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	NSArray *ranges = @[@"3-4/7", @"7-7/7", @"3-4/7"];
	for (NSUInteger i = 0; i < keys.count; i++) {
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:1 columns:2];
		// The disk result cannot have reached the main queue yet.
		[self.viewer showThumbnail];
		[grid action:keys[i]];
		[grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]];
		XCTAssertTrue(self.viewer.isOpeningBook);
		XCTAssertNil(grid.selectedOpenPosition);
		[self fillBookmarks:grid action:^{}];
		XCTAssertEqualObjects(grid.status.stringValue, ranges[i]);
		XCTAssertTrue(grid.selectedOpenPosition.sequence.listing);
		[grid action:[self navigationKey:'t' flags:0]];
		XCTAssertFalse(grid.isVisible);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testThumbnailKeyBeforeTheDroppedImageHasDecodedUsesItsPath
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:5];
	NSString *photo = [root stringByAppendingPathComponent:@"004.jpg"];
	[self copyBook:@"Series/01/000.cbz"];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	NSOperationQueue *reader = [self.viewer valueForKey:@"lookaheadQueue"];
	reader.suspended = YES;
	@try {
		self.viewer.opened = [self expectationWithDescription:@"Image selected before its pixels arrive"];
		[self.viewer application:NSApp openFile:photo];
		[self waitForExpectationsWithTimeout:5 handler:nil];
		XCTAssertNil(self.viewer.image1);
		[self fillBookmarks:grid action:^{ [self.viewer keyAction:[self navigationKey:'t' flags:0]]; }];
		XCTAssertEqualObjects([self folderSlots:grid], (@[@"003.jpg+004.jpg", @"005.jpg"]));
		XCTAssertEqualObjects(grid.status.stringValue, @"4-6/6");
		XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
		[grid action:[self navigationKey:'t' flags:0]];
	} @finally {
		reader.suspended = NO;
	}
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testEarlyArrowUsesTheImageDirectionAndDoesNotOpenAnUnseenItem
{
	[self enableSiblingKeys];
	NSString *root = [self portraitVolume:@"01" count:5];
	[self copyBook:@"Series/01/000.cbz"];
	[self open:root expectedPages:6];
	[self.viewer changeReaderMode:3];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:5];
	XCTAssertFalse(self.viewer.readFromLeft);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{
		[self.viewer showThumbnail];
		[grid action:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
		[grid action:[self navigationKey:'j' flags:0]];
	}];
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqualObjects(grid.status.stringValue, @"3-4/6");
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"002.jpg");
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testParentKeyBeforeTheFolderGridArrivesUsesTheFolderAsItsOrigin
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self explore:grid action:^{
		[self.viewer showThumbnail];
		[grid action:[self navigationKey:'q' flags:0]];
	} count:1];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, root.stringByDeletingLastPathComponent);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items, (@[root]));
	XCTAssertTrue(grid.isVisible);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFolderGridCannotSubstituteAReplacementDirectoryOrMissingImage
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *photo = [root stringByAppendingPathComponent:@"2.png"];
	[self openPhoto:photo expectedPages:3];
	COReadingSequence *reader = self.viewer.readingSequence;
	NSImage *image = self.viewer.image1;
	NSFileManager *files = NSFileManager.defaultManager;
	for (NSUInteger action = 0; action < 2; action++) {
		if (!action) {
			XCTAssertTrue([files removeItemAtPath:photo error:nil]);
		} else {
			XCTAssertTrue([files moveItemAtPath:root toPath:[root stringByAppendingString:@"-old"] error:nil]);
			[self imageVolume:@"01"];
			[self copyBook:@"Series/01/0.cbz"];
		}
		ReadingThumbnails *grid = [self installClosedGrid];
		self.viewer.openingFailure = nil;
		self.viewer.preparing = [self expectationWithDescription:@"Folder checked"];
		[self.viewer showThumbnail];
		[self waitForExpectationsWithTimeout:5 handler:nil];
		XCTAssertFalse(grid.isVisible);
		XCTAssertFalse(self.viewer.isOpeningBook);
		XCTAssertEqual(self.viewer.displayContext.readingSequence, self.viewer.readingSequence);
		XCTAssertNotNil(self.viewer.openingFailure);
		XCTAssertEqual(self.viewer.readingSequence, reader);
		XCTAssertEqual(self.viewer.image1, image);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testResetFromImageThumbnailsResetsReadingOrderAndDirectionAndKeepsBookmarks
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"1.png"];
	[self openPhoto:photo expectedPages:3];
	[self.viewer changeReaderMode:3];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmarkWithPage:1];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:'r' flags:0]]; }];
	NSMenuItem *descending = [NSMenuItem new];
	descending.tag = 5;
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:descending]; }];
	XCTAssertTrue(self.viewer.displayContext.sortDescending);
	[self fillBookmarks:grid action:^{ [self.viewer deleteSettings:nil]; }];
	XCTAssertFalse(self.viewer.displayContext.sortDescending);
	XCTAssertFalse(self.viewer.displayContext.readFromLeft);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	XCTAssertEqualObjects(self.viewer.readingSequence.items.firstObject, photo);
	XCTAssertFalse(self.viewer.readFromLeft);
	XCTAssertFalse(self.viewer.sortDescending);
	COThumbnailCell *marked = [grid.grid cellAtRow:0 column:2];
	XCTAssertEqualObjects(marked.position.item, photo);
	XCTAssertEqual(marked.bookmarkPage, 2);
	[self.viewer applyBookmarkEdits:@{} original:[self.preferences dictionaryForKey:@"BookSettings"]];
	XCTAssertEqual(marked.bookmarkPage, 2);
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertTrue(self.viewer.bookmarkUndoManager.canUndo);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self open:root expectedPages:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertFalse(self.viewer.sortDescending);
	XCTAssertFalse(self.viewer.readFromLeft);
	XCTAssertEqualObjects(self.viewer.readingSequence.items.firstObject.lastPathComponent, @"0.cbz");
	[self openPhoto:photo expectedPages:3];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testResetFromImageViewAfterGridSortAlsoResetsFolderBrowser
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"1.png"];
	[self openPhoto:photo expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:'r' flags:0]]; }];
	[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:5]; }];
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer waitForInFlightLoad];
	[self.viewer deleteSettings:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer setValue:nil forKey:@"thumController"];
	[self open:root expectedPages:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertFalse(self.viewer.sortDescending);
	XCTAssertFalse(self.viewer.readFromLeft);
	XCTAssertEqualObjects(self.viewer.readingSequence.items.firstObject.lastPathComponent, @"0.cbz");
}

- (void)testEnteringAnotherChapterFromParentGridInDescendingOrderStartsAtFirstGrid
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *first = [self portraitVolume:@"01/01" count:8];
	NSString *second = [self portraitVolume:@"01/02" count:8];
	NSString *volume = first.stringByDeletingLastPathComponent;
	[self open:volume expectedPages:16];
	[self.viewer.displayActions selectSort:5];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; }];
	COThumbnailCell *target = nil;
	for (COThumbnailCell *cell in grid.grid.cells) {
		if ([cell.position.item isEqualToString:second]) { target = cell; break; }
	}
	XCTAssertNotNil(target);
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:target.positionKey flags:0]]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, second);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"008.jpg", @"007.jpg", @"006.jpg", @"005.jpg", @"004.jpg", @"003.jpg"]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"008.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridSpreadOverrideCrossingVolumePopulatesAllThumbnails
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	NSString *first = [self portraitVolume:@"01" count:10];
	[self addImage:@"Series/01/011.jpg" width:1600];
	[self addImage:@"Series/01/012.jpg" width:1600];
	NSString *second = [self portraitVolume:@"02" count:2];
	[self open:second expectedPages:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:2 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	// Toggle to temporary single-page grid and move backward to the end of volume 01.
	[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
	XCTAssertEqual(grid.spreadButton.state, NSControlStateValueOff);
	grid.filled = [self expectationWithDescription:@"Previous volume grid"];
	[self loadBook:^{ [grid action:[self navigationKey:NSRightArrowFunctionKey flags:0]]; } expectedPages:12];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, first);
	XCTAssertEqual(grid.spreadButton.state, NSControlStateValueOn);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"012.jpg"]));
	for (COThumbnailCell *cell in grid.grid.cells) {
		if (cell.hasPage) XCTAssertNotNil(cell.image, @"Missing thumbnail image for %@", cell.position.item.lastPathComponent);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBookmarkFilteredFolderSpreadGridGoingBackToPreviousVolumeOpensLastBookmarkScreen
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	NSString *first = [self portraitVolume:@"01" count:10];
	NSString *second = [self portraitVolume:@"02" count:2];
	[self open:first expectedPages:10];
	for (NSNumber *page in @[@1, @3, @5, @7, @9]) [self.viewer addBookmarkWithPage:page.intValue];
	[self open:second expectedPages:2];
	[self.viewer addBookmarkWithPage:1];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	grid.filled = [self expectationWithDescription:@"Previous volume last bookmark screen"];
	[self loadBook:^{ [grid action:[self navigationKey:NSRightArrowFunctionKey flags:0]]; } expectedPages:10];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, first);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"009.jpg+010.jpg"]));
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"009.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBookmarkMenuFollowsTheVisibleFolderAndRestoresTheReaderOnClose
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	[self open:root expectedPages:4];
	[self.viewer addBookmarkWithPage:1];
	NSString *photo = [root stringByAppendingPathComponent:@"10.png"];
	[self openPhoto:photo expectedPages:3];
	[self.viewer addBookmarkWithPage:2];
	NSMenu *menu = [self bookmarkMenu];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	[self.viewer setBookmarkMenu];
	NSMenuItem *readerMark = menu.itemArray.lastObject;
	XCTAssertTrue([self.viewer validateMenuItem:readerMark]);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{
		[self.viewer showThumbnail];
		XCTAssertFalse([self.viewer validateMenuItem:readerMark]);
	}];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	NSMenuItem *folderMark = menu.itemArray.lastObject;
	XCTAssertEqualObjects(folderMark.title, archive.lastPathComponent);
	XCTAssertTrue([self.viewer validateMenuItem:folderMark]);
	XCTAssertFalse([self.viewer validateMenuItem:readerMark]);
	[self fillBookmarks:grid action:^{ [self.viewer goBookmark:folderMark]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, archive);
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	XCTAssertFalse([self.viewer validateMenuItem:folderMark]);
	XCTAssertEqual(menu.itemArray.lastObject.representedObject, self.viewer.bookmarkArray.firstObject);
	// The same bookmark is back, but the item from the old menu is gone.
	XCTAssertEqual(menu.itemArray.lastObject.representedObject, readerMark.representedObject);
	XCTAssertTrue([self.viewer validateMenuItem:menu.itemArray.lastObject]);
	XCTAssertFalse([self.viewer validateMenuItem:readerMark]);
	[self.viewer goBookmark:readerMark];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self.viewer setValue:nil forKey:@"bookmarkMenuItem"];
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testEnteringAnArchiveUsesTheTransientOrderOfTheFolderGrid
{
	[self enableSiblingKeys];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	[self copyBook:@"Series/01/3.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:5];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:'r' flags:0]]; }];
	NSMenuItem *descending = [NSMenuItem new];
	descending.tag = 5;
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:descending]; }];
	NSArray *items = grid.cell.position.sequence.items;
	COThumbnailCell *last = [grid.grid cellAtRow:0 column:4];
	XCTAssertEqualObjects(last.position.item, archive);
	XCTAssertNotEqual(last.positionKey, 0);
	[self explore:grid action:^{ [grid action:[self navigationKey:last.positionKey flags:0]]; } count:3];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, archive);
	COParentListing *preview = self.viewer.parentListing;
	XCTAssertTrue([preview prepareForOperation:[NSBlockOperation new]]);
	XCTAssertTrue(preview.readFromLeft);
	XCTAssertEqualObjects(preview.paths, items);
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:5];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, archive);
	XCTAssertEqualObjects(grid.selectedOpenPosition.sequence.items, items);
	XCTAssertTrue(self.viewer.displayContext.readFromLeft);
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testAnImageGridShowsTheCurrentOrderAndProjectsMarksFromBothViews
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:3];
	NSString *archive = [self copyBook:@"Series/01/000.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"001.jpg"];
	[self open:root expectedPages:4];
	[self.viewer addBookmarkWithPage:1];
	[self.viewer arrangeReaderDescending:YES page:0];
	[self openPhoto:photo expectedPages:3];
	[self.viewer addBookmarkWithPage:2];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[grid installSortControls];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"000.cbz", @"001.jpg+002.jpg", @"003.jpg"]));
	COThumbnailCell *cover = [grid.grid cellAtRow:0 column:3];
	XCTAssertEqualObjects(cover.position.item, archive);
	XCTAssertEqual(cover.bookmarkPage, 1);
	XCTAssertEqual(grid.descending.state, NSControlStateValueOff);
	COThumbnailCell *image = [grid.grid cellAtRow:0 column:2];
	XCTAssertEqualObjects(image.position.item, photo);
	XCTAssertEqual(image.bookmarkPage, 3);
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:'r' flags:0]]; }];
	XCTAssertEqualObjects(grid.cell.position.item, archive);
	XCTAssertEqual(grid.cell.bookmarkPage, 1);
	[self fillBookmarks:grid action:^{ [grid showBookmarkThumbnail]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"002.jpg");
	XCTAssertEqualObjects([self folderSlots:grid], (@[@"001.jpg+002.jpg", @"000.cbz"]));
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self open:root expectedPages:4];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1U);
	XCTAssertEqualObjects(self.viewer.readingSequence.items[[self.viewer.availableBookmarks.firstObject[@"page"] intValue] - 1], archive);
}

- (void)testRecursivePhotoGridSelectsTheDirectFolderWithoutFlatteningIt
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *first = [self addImage:@"Mixed/1.png" width:600];
	NSString *child = [self addImage:@"Mixed/2/1.png" width:600];
	NSString *book = [self copyBook:@"Mixed/3.cbz"];
	[self openPhoto:first expectedPages:2];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, child);
	XCTAssertEqualObjects(grid.selectedOpenPosition.sequence.items, (@[child]));
	[self explore:grid action:^{ [grid action:[self navigationKey:'q' flags:0]]; } count:3];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, child.stringByDeletingLastPathComponent);
	XCTAssertEqualObjects(grid.cell.position.sequence.items, (@[first, child.stringByDeletingLastPathComponent, book]));
	XCTAssertFalse(grid.canMoveBetweenSections);
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, child);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testChoosingAPhotoBeforeDecodingUsesTheSameParentAndHistory
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *first = [self addImage:@"Mixed/1.png" width:600];
	NSString *child = [self addImage:@"Mixed/2.png" width:600];
	[self openPhoto:first expectedPages:2];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *target = [grid.grid cellAtRow:0 column:1];
	XCTAssertEqualObjects(target.position.item, first);
	NSOperationQueue *reader = [self.viewer valueForKey:@"lookaheadQueue"];
	[self loadBook:^{
		reader.suspended = YES;
		@try {
			[grid action:[self navigationKey:target.positionKey flags:0]];
			XCTAssertFalse(grid.isVisible);
			XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, child);
			[self.viewer keyAction:[self navigationKey:'q' flags:0]];
		} @finally {
			reader.suspended = NO;
		}
	} expectedPages:2];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, first);
	NSDictionary *history = [self.viewer searchFromRecentItems:first.stringByDeletingLastPathComponent index:NULL];
	XCTAssertEqualObjects(history[@"pageItem"][@"temppath"], first);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testChoosingAPhotoFromTheItemGridAfterChangingVolumesReturnsToItsOwnFolder
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *a = [self portraitVolume:@"01" count:2];
	NSString *b = [self portraitVolume:@"02" count:4];
	[self copyBook:@"Series/02/000.cbz"];
	[self openPhoto:[a stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	[self navigate:NSDownArrowFunctionKey flags:0 path:b count:4];
	XCTAssertTrue(self.viewer.hasSecondImage);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid next:nil]; }];
	NSString *chosen = [b stringByAppendingPathComponent:@"003.jpg"];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, chosen);
	COReadingSequence *reader = self.viewer.readingSequence;
	[grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertFalse(grid.isVisible);
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, chosen);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self loadBook:^{ [self invokeNavigationItem:COViewerShowFolderItems]; } expectedPages:5];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, chosen);
	NSDictionary *entry = [self.preferences arrayForKey:@"RecentItems"].firstObject;
	XCTAssertEqualObjects(entry[@"imageFolderPage"][@"temppath"], chosen);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBrowserBeforeTheConfirmedPhotoDecodesUsesTheSelectedFileAfterChangingVolumes
{
	[self enableSiblingKeys];
	NSString *a = [self imageVolume:@"01"], *b = [self imageVolume:@"02"];
	[self copyBook:@"Series/02/0.cbz"];
	[self openPhoto:[a stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	[self navigate:NSDownArrowFunctionKey flags:0 path:b count:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *selected = [grid.grid cellAtRow:0 column:1];
	NSString *photo = [b stringByAppendingPathComponent:@"2.png"];
	XCTAssertEqualObjects(selected.position.item, photo);
	[self loadBook:^{
		[grid action:[self navigationKey:selected.positionKey flags:0]];
		XCTAssertFalse(self.viewer.isOpeningBook);
		XCTAssertFalse(grid.isVisible);
		[self invokeNavigationItem:COViewerShowFolderItems];
	} expectedPages:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, photo);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBookmarkMenuMovesTheItemGridWithoutMovingTheShelfBehindIt
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/9.cbz"];
	[self open:root expectedPages:4];
	NSString *before = [self.viewer displayedPositionAtIndex:COShelfCenter].item;
	[self.viewer addBookmarkWithPage:3];
	NSMenu *menu = [self bookmarkMenu];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	[self.viewer setBookmarkMenu];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	NSMenuItem *mark = menu.itemArray.lastObject;
	XCTAssertEqualObjects(mark.title, archive.lastPathComponent);
	XCTAssertTrue([self.viewer validateMenuItem:mark]);
	[self fillBookmarks:grid action:^{ [self.viewer goBookmark:mark]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, archive);
	COThumbnailCell *marked = [grid.grid cellAtRow:0 column:1];
	XCTAssertEqualObjects(marked.position.item, archive);
	XCTAssertEqual(marked.bookmarkPage, 3);
	[self.viewer applyBookmarkEdits:@{} original:[self.preferences dictionaryForKey:@"BookSettings"]];
	XCTAssertEqual(marked.bookmarkPage, 3);
	XCTAssertTrue(self.viewer.bookmarkUndoManager.canUndo);
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, before);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self.viewer setValue:nil forKey:@"bookmarkMenuItem"];
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testBookmarkMenuBrowsesPagesWithoutChangingTheOpenSpread
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:[self imageBookWithWidths:@[@500, @501, @502, @503]] expectedPages:4];
	NSImage *first = self.viewer.image1, *second = self.viewer.image2;
	XCTAssertNotNil(second);
	[self.viewer addBookmarkWithPage:3];
	NSMenu *menu = [self bookmarkMenu];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	[self.viewer setBookmarkMenu];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [self.viewer goBookmark:menu.itemArray.lastObject]; }];
	XCTAssertEqual(grid.cell.position.index, 2);
	XCTAssertEqual(grid.cell.bookmarkPage, 3);
	[self.viewer applyBookmarkEdits:@{} original:[self.preferences dictionaryForKey:@"BookSettings"]];
	XCTAssertEqual(grid.cell.bookmarkPage, 3);
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertTrue(self.viewer.bookmarkUndoManager.canUndo);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertEqual(self.viewer.image1, first);
	XCTAssertEqual(self.viewer.image2, second);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self.viewer setValue:nil forKey:@"bookmarkMenuItem"];
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testClickingACoverKeepsTheItemGridsTemporaryDirectionAndOrderInTheRow
{
	[self enableSiblingKeys];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:'r' flags:0]]; }];
	NSMenuItem *descending = [NSMenuItem new];
	descending.tag = 5;
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:descending]; }];
	NSArray *order = grid.cell.position.sequence.items;
	XCTAssertEqualObjects(order.lastObject, archive);
	[grid.grid selectCellAtRow:0 column:3];
	[self loadBook:^{ [grid imageSelected:grid.grid]; } expectedPages:4];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, archive);
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertTrue(self.viewer.sortDescending);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	XCTAssertFalse([self.preferences dictionaryForKey:@"BookSettings"].count);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testTheRowAndItemGridShareTemporarySettingsOnlyUntilTheWindowCloses
{
	[self enableSiblingKeys];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	[self open:root expectedPages:4];
	NSArray *initial = self.viewer.readingSequence.items;
	[self.viewer changeReaderMode:1];
	[self.viewer arrangeReaderDescending:YES page:0];
	NSArray *temporary = self.viewer.readingSequence.items;
	[self.viewer goTo:1 array:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:root count:3];
	NSString *photo = [self.viewer displayedPositionAtIndex:0].item;
	for (int visit = 0; visit < 2; visit++) {
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:1 columns:4];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		XCTAssertEqualObjects(grid.selectedOpenPosition.sequence.items, temporary);
		XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
		XCTAssertTrue(self.viewer.displayContext.readFromLeft);
		[grid action:[self navigationKey:0x1B flags:0]];
		[self.viewer setValue:nil forKey:@"thumController"];
	}
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertTrue(self.viewer.sortDescending);
	[self navigate:'q' flags:0 path:root count:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, temporary);
	XCTAssertTrue(self.viewer.readFromLeft);
	[self closeBook];
	XCTAssertFalse([self.preferences dictionaryForKey:@"BookSettings"].count);
	[self open:root expectedPages:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, initial);
	XCTAssertFalse(self.viewer.readFromLeft);
}

- (void)testRememberingAnExistingDirectionOnlySavesThatFolderSetting
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	NSString *root = [self imageVolume:@"01"];
	[self open:root];
	NSArray *initial = self.viewer.readingSequence.items;
	NSMenuItem *direction = [NSMenuItem new];
	direction.tag = 1;
	[self.viewer changeReadModeMenu:direction];
	[self.viewer arrangeReaderDescending:YES page:0];
	[self.viewer setValue:@YES forKey:@"rememberBookSettings"];
	[self.viewer changeReadModeMenu:direction];
	[self.viewer applyReadingDefaultsResettingOverrides:NO];
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertTrue(self.viewer.sortDescending);
	[self closeBook];
	[self open:root];
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, initial);
}

- (void)testSharedDefaultsApplyToTheItemGridAndItsShuffleReturnOrder
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"2.png"];
	[self openPhoto:photo expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COSaveReadingDefaults(self.preferences, (COReadingSettings){3, 0, YES});
	[self fillBookmarks:grid action:^{ [self.viewer applyReadingDefaultsResettingOverrides:NO]; }];
	XCTAssertTrue(self.viewer.displayContext.readFromLeft);
	XCTAssertTrue(self.viewer.displayContext.sortDescending);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items.lastObject, archive);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:shuffle]; }];
	NSArray *randomOrder = self.viewer.displayContext.readingSequence.items;
	COSaveReadingDefaults(self.preferences, (COReadingSettings){2, 0, NO});
	[self fillBookmarks:grid action:^{ [self.viewer applyReadingDefaultsResettingOverrides:NO]; }];
	XCTAssertFalse(self.viewer.displayContext.readFromLeft);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items, randomOrder);
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:shuffle]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items.firstObject, archive);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testApplyingPreferencesDuringFolderEnumerationStillPublishesTheSelectedItem
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"1.png"];
	[self openPhoto:photo expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self.preferences setObject:@{@"column":@4, @"row":@1} forKey:@"Thumbnail"];
	[self fillBookmarks:grid action:^{
		[self.viewer showThumbnail];
		COSaveReadingDefaults(self.preferences, (COReadingSettings){3, 0, YES});
		[self.viewer setPreferences];
		XCTAssertTrue(self.viewer.isOpeningBook);
	}];
	XCTAssertTrue(self.viewer.displayContext.readFromLeft);
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.items.lastObject, archive);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testOrderChangeBetweenFolderEnumerationAndPublicationRemapsTheBookmarkAndSelection
{
	[self enableSiblingKeys];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	COSaveReadingDefaults(self.preferences, (COReadingSettings){2, 0, NO});
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"1.png"];
	[self open:root expectedPages:4];
	[self.viewer addBookmarkWithPage:1];
	[self openPhoto:photo expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	// The worker finished in ascending order. Change the defaults before
	// the main thread hands the new sequence to any cells that could retain it.
	NSDictionary *ready = [self holdCompletion:^{ [self.viewer showThumbnail]; }];
	COImageLoader *loader = ready[@"loader"];
	XCTAssertEqualObjects(loader.pathArray.firstObject, archive);
	COSaveReadingDefaults(self.preferences, (COReadingSettings){3, 0, YES});
	[self.viewer setPreferences];
	[self fillBookmarks:grid action:^{ [self.viewer preparePresentation:[ready mutableCopy]]; }];
	id<COReadingContext> display = self.viewer.displayContext;
	XCTAssertTrue(display.readFromLeft);
	XCTAssertEqualObjects(display.readingSequence.items.lastObject, archive);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	XCTAssertEqual(display.availableBookmarks.count, 1U);
	XCTAssertEqual([display.availableBookmarks.firstObject[@"page"] intValue], 4);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testThumbnailKeyBeforeInitialEnumerationSurvivesTheFirstOpen
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"2.png"];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self.viewer application:NSApp openFile:photo];
	XCTAssertNil(self.viewer.readingSequence);
	[self.viewer keyAction:[self navigationKey:'t' flags:0]];
	XCTAssertTrue(self.viewer.isOpeningBook);
	[self fillBookmarks:grid action:^{}];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	XCTAssertEqualObjects(grid.status.stringValue, @"1-4/4");
	[grid action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testAnEarlyThumbnailRequestCanBeDismissedWithoutClosingTheOpeningReader
{
	[self enableSiblingKeys];
	NSString *photo = [[self imageVolume:@"01"] stringByAppendingPathComponent:@"2.png"];
	for (NSNumber *key in @[@('t'), @(0x1B)]) {
		ReadingThumbnails *grid = [self installClosedGrid];
		VisibleReadingWindow *window = [VisibleReadingWindow new];
		[self loadBook:^{
			[self.viewer application:NSApp openFile:photo];
			[self.viewer setValue:window forKey:@"window"];
			[self.viewer keyAction:[self navigationKey:'t' flags:0]];
			[self.viewer keyAction:[self navigationKey:key.unsignedShortValue flags:0]];
			[self.viewer setValue:nil forKey:@"window"];
		} expectedPages:3];
		XCTAssertEqual(window.closeCount, 0U);
		XCTAssertFalse(grid.isVisible);
		XCTAssertFalse(self.viewer.isOpeningBook);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
		[self closeBook];
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testAnEarlyThumbnailRequestCannotFollowASupersedingOpen
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self.viewer application:NSApp openFile:[root stringByAppendingPathComponent:@"1.png"]];
	[self.viewer keyAction:[self navigationKey:'t' flags:0]];
	[self open:self.other];
	XCTAssertFalse(grid.isVisible);
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertNotNil(self.viewer.image1);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testADetachedSiblingMenuItemCannotChangeTheCurrentGrid
{
	[self enableSiblingKeys];
	[self open:self.book];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	NSMenuItem *previous = [self siblingItemForPath:self.other];
	[previous.menu removeItem:previous];
	[self.viewer openFromSameDir:previous];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects(grid.cell.position.sequence.root, self.book);
	[grid action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testNamedSiblingDuringEnumerationBrowsesTheSameItemsAsTheArrow
{
	[self enableSiblingKeys];
	NSString *a = [self imageVolume:@"01"], *b = [self imageVolume:@"02"];
	NSString *archive = [self copyBook:@"Series/02/0.cbz"];
	[self addImage:@"Series/02/bonus/1.png" width:600];
	[self openPhoto:[a stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	[self.viewer addBookmarkWithPage:1];
	XCTAssertTrue(self.viewer.bookmarkUndoManager.canUndo);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:5];
	NSMenuItem *item = [self siblingItemForPath:b];
	COReadingSequence *reader = self.viewer.readingSequence;
	[self.viewer showThumbnail];
	XCTAssertNil([self.viewer.displayActions commandForAction:10]);
	[self.viewer openFromSameDir:item];
	[self waitForGrid:grid atPath:b];
	XCTAssertEqual(self.viewer.readingSequence, reader);
	XCTAssertTrue(self.viewer.bookmarkUndoManager.canUndo);
	XCTAssertTrue(self.viewer.displayContext.readingSequence.listing);
	XCTAssertEqualObjects(grid.status.stringValue, @"1-5/5");
	XCTAssertEqualObjects(grid.selectedOpenPosition.sequence.items.firstObject, archive);
	XCTAssertTrue(grid.isVisible);
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testRejectedNamedSiblingLeavesThePendingItemGridUsable
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self copyBook:@"Series/01/0.cbz"];
	NSString *photo = [root stringByAppendingPathComponent:@"2.png"];
	[self openPhoto:photo expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:2];
	NSMenuItem *item = [self siblingItemForPath:[self.directory stringByAppendingPathComponent:@"Series/missing.pdf"]];
	grid.filled = [self expectationWithDescription:@"Original item grid still available"];
	[self.viewer showThumbnail];
	[self.viewer openFromSameDir:item];
	[self expectationForPredicate:[NSPredicate predicateWithFormat:@"openingFailure != nil"] evaluatedWithObject:self.viewer handler:nil];
	[self waitForExpectationsWithTimeout:5 handler:nil];
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item, photo);
	[self fillBookmarks:grid action:^{ [grid prev:nil]; }];
	XCTAssertEqualObjects(grid.status.stringValue, @"1-2/4");
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFolderBookmarkEditorUsesTheDisplayedOrderAndTracksTheChosenFile
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	[self open:root expectedPages:4];
	[self.viewer addBookmarkWithPage:1];
	NSTableColumn *page = [[NSTableColumn alloc] initWithIdentifier:@"page"];
	[self.marks addTableColumn:page];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		NSAttributedString *selected = [marks.dataSource tableView:marks objectValueForTableColumn:marks.tableColumns.firstObject row:0];
		XCTAssertEqualObjects(selected.string, archive.lastPathComponent);
		[marks.dataSource tableView:marks setObjectValue:@3 forTableColumn:page row:0];
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	[self.viewer addBookmarkWithPage:1];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	NSMenuItem *descending = [NSMenuItem new];
	descending.tag = 5;
	[self fillBookmarks:grid action:^{ [self.viewer changeSortModeMenu:descending]; }];
	COThumbnailCell *target = [grid.grid cellAtRow:0 column:2];
	XCTAssertEqualObjects(target.position.item.lastPathComponent, @"2.png");
	XCTAssertEqual(target.bookmarkPage, 2);
	XCTAssertEqual(grid.cell.bookmarkPage, 0);
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFolderBookmarkEditorDisplaysTheSameOrderItAcceptsWithoutWritingOnOpen
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/01/0.cbz"];
	[self open:root expectedPages:4];
	[self.viewer addBookmarkWithPage:1];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	[self.viewer.displayActions selectSort:5];
	[self waitForShelf];
	XCTAssertTrue([self.viewer isBookmarkedPage:4]);
	NSTableColumn *page = [[NSTableColumn alloc] initWithIdentifier:@"page"];
	[self.marks addTableColumn:page];
	NSDictionary *before = [self.preferences dictionaryForKey:@"BookSettings"];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		NSString *number = [marks.dataSource tableView:marks objectValueForTableColumn:page row:0];
		XCTAssertEqual(number.intValue, 4);
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"], before);
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		NSString *number = [marks.dataSource tableView:marks objectValueForTableColumn:page row:0];
		[marks.dataSource tableView:marks setObjectValue:@2 forTableColumn:page row:0];
		[marks.dataSource tableView:marks setObjectValue:number forTableColumn:page row:0];
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"], before);
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(grid.cell.position.item, archive);
	XCTAssertEqual(grid.cell.bookmarkPage, 4);
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFolderGridCannotOpenAReplacementAtTheSamePath
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	COThumbnailCell *cell = [grid.grid cellAtRow:0 column:1];
	XCTAssertEqualObjects(cell.position.item.lastPathComponent, @"2.png");
	XCTAssertNotNil(cell.position.originalForFileAction);
	[self addImage:@"Series/01/2.png" width:704];
	XCTAssertNil(cell.position.originalForFileAction);
	XCTAssertFalse([[self.viewer actionsForGrid:grid] readPosition:cell.position]);
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"1.png");
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testReopeningAShuffledItemGridAppendsEachNewBatchInDiscoveryOrder
{
	[self enableSiblingKeys];
	NSString *root = [self imageVolume:@"01"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	NSArray *order = nil;
	for (NSString *leaf in @[@"", @"9.png", @"0.png"]) {
		if (leaf.length) {
			NSString *newImage = [self addImage:[@"Series/01" stringByAppendingPathComponent:leaf] width:601];
			order = [order arrayByAddingObject:newImage];
		}
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:1 columns:5];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		if (!order) {
			[self fillBookmarks:grid action:^{ [self.viewer.displayActions selectSort:1]; }];
			order = grid.selectedOpenPosition.sequence.items;
		}
		XCTAssertEqualObjects(grid.selectedOpenPosition.sequence.items, order);
		[grid action:[self navigationKey:'t' flags:0]];
		[self.viewer setValue:nil forKey:@"thumController"];
	}
	[self navigate:'q' flags:0 path:root count:5];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
}

- (void)testChoosingAnOlderBookmarkFromTheMenuTargetsTheImageInTheMixedGrid
{
	[self enableSiblingKeys];
	NSString *root = [self imageFolderWithWidths:@[@600, @600, @600]];
	[self addImage:@"A/0/1.png" width:600];
	NSDictionary *record = @{@"temppath":root, @"alias":[self.viewer aliasDataFromPath:root],
		@"bookmarks":@[@{@"page":@"2", @"name":@"old"}]};
	[self.preferences setObject:@{@"A":record} forKey:@"BookSettings"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	NSMenu *menu = [self bookmarkMenu];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	[self.viewer setBookmarkMenu];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:1 columns:4];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	NSMenuItem *mark = menu.itemArray.lastObject;
	XCTAssertEqualObjects(mark.title, @"old");
	[self fillBookmarks:grid action:^{ [self.viewer goBookmark:mark]; }];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqual(grid.selectedOpenPosition.index, 2);
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"2.png");
	[grid action:[self navigationKey:'t' flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
	[self.viewer setValue:nil forKey:@"bookmarkMenuItem"];
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testVisitingTheGridAndEditingAnOlderFolderBookmarkCountsChildFoldersOnlyOnce
{
	[self enableSiblingKeys];
	NSString *root = [self imageFolderWithWidths:@[@600, @600, @600]];
	[self addImage:@"A/0/1.png" width:600];
	NSDictionary *record = @{@"temppath":root, @"alias":[self.viewer aliasDataFromPath:root],
		@"bookmarks":@[@{@"page":@"2", @"name":@"old"}], @"marks":@[@"2-3"]};
	[self.preferences setObject:@{@"A":record} forKey:@"BookSettings"];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	for (int visit = 0; visit < 2; ++visit) {
		ReadingThumbnails *grid = [self installClosedGrid];
		[grid.grid renewRows:1 columns:4];
		[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
		COThumbnailCell *old = [grid.grid cellAtRow:0 column:1];
		XCTAssertEqualObjects(old.position.item.lastPathComponent, @"2.png");
		XCTAssertEqual(old.bookmarkPage, 3);
		[grid action:[self navigationKey:'t' flags:0]];
		[self.viewer setValue:nil forKey:@"thumController"];
	}
	[self open:root expectedPages:4];
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	[self.viewer addBookmarkWithPage:1];
	[self open:root expectedPages:4];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"3-4"]));
}

- (void)testReadingPreferenceKeepsFolderItemsForAnImageInAMixedFolder
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self portraitVolume:@"01" count:4];
	[self copyBook:@"Series/01/000.cbz"];
	[self openPhoto:[root stringByAppendingPathComponent:@"001.jpg"] expectedPages:4];
	ReadingThumbnails *grid = [self showFolderGridWithRows:1 columns:1];
	XCTAssertTrue(grid.cell.paired);
	XCTAssertTrue(grid.cell.position.sequence.listing);
	XCTAssertEqualObjects([grid.cell.position.sequence.items.firstObject lastPathComponent], @"000.cbz");
	XCTAssertEqualObjects(grid.status.stringValue, @"2-3/5");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testChoosingImagesByNameDoesNotReopenTheGridAtTheNextVolume
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.preferences setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self portraitVolume:@"01" count:2];
	NSString *b = [self portraitVolume:@"02" count:2];
	[self addImage:@"Series/02/notes/01.png" width:600];
	ReadingThumbnails *grid = [self installClosedGrid];
	[self openPhoto:[a stringByAppendingPathComponent:@"001.jpg"] expectedPages:2];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self navigate:NSLeftArrowFunctionKey flags:0 path:b count:2];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqual(grid.showCount, 0U);
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue(grid.cell.paired);
	XCTAssertEqualObjects([grid.cell.position.sequence.items valueForKey:@"lastPathComponent"], (@[@"001.jpg", @"002.jpg", @"notes"]));
	grid.filled = [self expectationWithDescription:@"Previous volume items"];
	[self loadBook:^{ [grid action:[self navigationKey:NSRightArrowFunctionKey flags:0]]; } expectedPages:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertTrue(grid.isVisible);
	XCTAssertTrue(grid.cell.position.sequence.listing);
	XCTAssertTrue(grid.cell.paired);
	XCTAssertEqualObjects(grid.cell.position.item.lastPathComponent, @"001.jpg");
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertFalse(grid.isVisible);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testHorizontalBrowsingUsesTheDocumentGridAndReturnsToTheRow
{
	[self enableSiblingKeys];
	NSString *a = [self imageVolume:@"01"];
	NSString *document = [self copyBook:@"Series/02.cbz"];
	NSString *b = [self imageVolume:@"03"];
	[self open:a];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	ReadingThumbnails *grid = [self installClosedGrid];
	grid.filled = [self expectationWithDescription:@"Document pages in the grid"];
	[self navigate:NSDownArrowFunctionKey flags:0 path:document count:3];
	XCTAssertTrue(grid.isVisible);
	XCTAssertEqualObjects(grid.cell.position.sequence.root, document);
	grid.filled = nil;
	[self loadBook:^{ [grid action:[self navigationKey:NSDownArrowFunctionKey flags:0]]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	XCTAssertFalse(grid.isVisible);
	[self assertCenteredShelfIndex:0];
	grid = [self installClosedGrid];
	grid.filled = [self expectationWithDescription:@"Browse document again"];
	[self navigate:NSUpArrowFunctionKey flags:0 path:document count:3];
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertFalse(grid.isVisible);
	[self navigate:NSDownArrowFunctionKey flags:0 path:b count:3];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertFalse(grid.isVisible);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testItemGridSurvivesADocumentAndClosingCancelsANamedDestination
{
	[self enableSiblingKeys];
	NSString *a = [self imageVolume:@"01"];
	NSString *document = [self copyBook:@"Series/02.cbz"];
	NSString *b = [self imageVolume:@"03"];
	[self.preferences setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	ReadingThumbnails *grid = [self installClosedGrid];
	grid.filled = [self expectationWithDescription:@"Initial folder items"];
	[self open:a];
	XCTAssertTrue(grid.isVisible);
	XCTAssertTrue(self.viewer.isBookShelf);
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setBool:NO forKey:@"ShowThumbnailWhenOpen"];
	for (NSString *path in @[document, b]) {
		[self moveGrid:grid key:NSDownArrowFunctionKey flags:0];
		XCTAssertTrue(grid.isVisible);
		XCTAssertEqualObjects(grid.cell.position.sequence.root, path);
	}
	XCTAssertTrue(self.viewer.isBookShelf);
	grid.filled = nil;
	NSMenuItem *named = [self siblingItemForPath:document];
	NSDictionary *pending = [self holdCompletion:^{ [self.viewer openFromSameDir:named]; }];
	[grid action:[self navigationKey:'t' flags:0]];
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer preparePresentation:[pending mutableCopy]];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testLeavingAnItemGridInAnArchivePreservesRecursiveReadingForTheNextVolume
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *a = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/02.cbz"];
	NSString *first = [self addImage:@"Series/03/Chapter/1.png" width:600];
	[self addImage:@"Series/04/1.png" width:610];
	[self openPhoto:[a stringByAppendingPathComponent:@"1.png"] expectedPages:3];
	ReadingThumbnails *grid = [self installClosedGrid];
	[grid.grid renewRows:3 columns:3];
	[self fillBookmarks:grid action:^{ [self.viewer showThumbnail]; }];
	XCTAssertFalse(grid.selectedOpenPosition.sequence.recursive);
	[self moveGrid:grid key:NSDownArrowFunctionKey flags:0];
	[self loadBook:^{ [grid action:[self navigationKey:'o' flags:0]]; } expectedPages:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, archive);
	XCTAssertFalse(grid.isVisible);
	[self navigate:NSDownArrowFunctionKey flags:0 path:first.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent count:1];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, first);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBookmarkInAnArchiveKeepsRecursiveReadingForTheNextVolume
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *first = [self addImage:@"Series/02/Chapter/1.png" width:600];
	NSString *archive = [self copyBook:@"Series/01.cbz"];
	[self addImage:@"Series/03/1.png" width:610];
	[self open:archive];
	[self.viewer addBookmark];
	for (int visit = 0; visit < 2; visit++) {
		[self open:self.other];
		if (visit == 0) [self openFirstBookmarkInEditorExpectingPages:3];
		else [self followBookmarkForward:YES book:archive page:1];
		XCTAssertEqualObjects(self.viewer.readingSequence.root, archive);
		[self navigate:NSDownArrowFunctionKey flags:0 path:first.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent count:1];
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, first);
	}
}

- (void)testRecursiveReadingSurvivesAnArchiveAndAChangeToTheOpeningSettings
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *a = [self imageVolume:@"01"];
	NSString *archive = [self copyBook:@"Series/02.cbz"];
	NSString *first = [self addImage:@"Series/03/Chapter/1.png" width:600];
	NSString *b = first.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
	[self addImage:@"Series/03/Chapter/2.png" width:600];
	[self copyBook:@"Series/03/Chapter/supplement.cbz"];
	[self open:a];
	[self navigate:NSDownArrowFunctionKey flags:0 path:archive count:3];
	NSDictionary *pending = [self holdCompletionForKey:NSDownArrowFunctionKey];
	[self.viewer setValue:@NO forKey:@"readSubFolder"];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer openPageLoadDidFinish:pending];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(self.viewer.readingSequence.recursive);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	XCTAssertEqual(self.viewer.pageCount, 2);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, first);
	[self navigate:NSUpArrowFunctionKey flags:0 path:archive count:3];
	[self navigate:NSDownArrowFunctionKey flags:0 path:b count:2];
	XCTAssertTrue(self.viewer.readingSequence.recursive);
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmark];
	[self closeBook];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:2];
	XCTAssertTrue(self.viewer.readingSequence.recursive);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self open:b expectedPages:1];
	[self assertCenteredShelfIndex:0];
	XCTAssertTrue([self.viewer displayedPositionAtIndex:COShelfCenter].folder);
}

- (void)testDirectImageReadingIgnoresLegacyForcedSingleAndRemembersAnExplicitChoice
{
	NSString *folder = [self portraitVolume:@"01" count:4];
	NSString *first = [folder stringByAppendingPathComponent:@"001.jpg"];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.preferences setObject:@{@"legacy":@{@"temppath":folder, @"alias":[self.viewer aliasDataFromPath:folder],
		@"photoSequence":@YES, @"directoryRecursive":@NO, @"readMode":@3}} forKey:@"BookSettings"];
	[self openPhoto:first expectedPages:4];
	XCTAssertEqual(self.viewer.readMode, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer changeReaderMode:3];
	[self.viewer waitForInFlightLoad];
	[self open:self.book];
	[self openPhoto:first expectedPages:4];
	XCTAssertEqual(self.viewer.readMode, 3);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer deleteSettings:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.readMode, 0);
	XCTAssertTrue(self.viewer.hasSecondImage);
}

- (void)testItemGridStartsARealSpreadAtTheSelectedJPEG
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *root = [self portraitVolume:@"01" count:4];
	[self copyBook:@"Series/01/Extra.cbz"];
	[self open:root expectedPages:5];
	ReadingThumbnails *grid = [self showFolderGridWithRows:1 columns:3];
	[self fillBookmarks:grid action:^{ [grid.spreadButton performClick:nil]; }];
	grid.filled = nil;
	grid.visibleWindow.closesPanel = YES;
	COThumbnailCell *second = [grid.grid cellAtRow:0 column:1];
	XCTAssertEqualObjects(second.position.item.lastPathComponent, @"002.jpg");
	[self loadBook:^{ [grid action:[self navigationKey:second.positionKey flags:0]]; } expectedPages:4];
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqual(grid.visibleWindow.closeCount, 1U);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"002.jpg");
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"003.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testNamedMixedFolderOpensTheFirstSpreadEvenWhenNewFoldersOpenInAGrid
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSString *a = [self portraitVolume:@"01" count:4];
	NSString *b = [self portraitVolume:@"02" count:4];
	[self addImage:@"Series/02/bonus/image.png" width:600];
	[self copyBook:@"Series/02/notes.cbz"];
	[self openPhoto:[a stringByAppendingPathComponent:@"004.jpg"] expectedPages:4];
	[self.preferences setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	ReadingThumbnails *grid = [self installClosedGrid];
	NSMenuItem *item = [self siblingItemForPath:b];
	[self loadBook:^{ [self.viewer openFromSameDir:item]; } expectedPages:4];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertFalse(grid.isVisible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"001.jpg");
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"002.jpg");
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"003.jpg");
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item.lastPathComponent, @"004.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testImageFolderLoopOpensTheNextVolumeWithoutAnExtraSelection
{
	[self enableSiblingKeys];
	[self.preferences removeObjectForKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self imageVolume:@"01"], *b = [self imageVolume:@"02"];
	[self open:b];
	XCTAssertEqualObjects([self.viewer.readingSequence.items valueForKey:@"lastPathComponent"], (@[@"1.png", @"2.png", @"10.png"]));
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self open:a];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self navigate:NSLeftArrowFunctionKey flags:0 path:b count:3];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"1.png");
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @1);
	[self navigate:NSRightArrowFunctionKey flags:0 path:a count:3];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @2);
	[self.viewer openTheLastPage:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 3);

	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:b count:3];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	[self navigate:NSRightArrowFunctionKey flags:0 path:a count:3];
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:b count:3];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self open:b];
	[self assertCenteredShelfIndex:0];
	[self navigate:NSCarriageReturnCharacter flags:0 path:b count:3];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
}

- (void)testImageFolderSpreadsRespectAllFourLoopModesAndNeverCrossVolumes
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *a = [self imageVolume:@"01"], *b = [self imageVolume:@"02"];
	[self open:a];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.viewer setValue:@(COLoopStop) forKey:@"loopCheck"];
	[self.viewer co_performNextPage];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.viewer setValue:@(COLoopWithinBook) forKey:@"loopCheck"];
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:b count:3];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [b stringByAppendingPathComponent:@"1.png"]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, [b stringByAppendingPathComponent:@"2.png"]);
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	[self navigate:NSRightArrowFunctionKey flags:0 path:a count:3];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, [a stringByAppendingPathComponent:@"2.png"]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, [a stringByAppendingPathComponent:@"10.png"]);
	XCTAssertTrue(self.viewer.targetsLastPage);
}

- (void)testImageFolderLoopFromADirectPhotoContinuesThroughBooksAndPDFs
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self imageVolume:@"01"], *b = [self imageVolume:@"02"];
	NSString *archive = [self copyBook:@"Series/03.cbz"];
	NSString *pdf = [self.directory stringByAppendingPathComponent:@"Series/04.pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:[[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"]
		toPath:pdf error:nil]);
	[self openPhoto:[a stringByAppendingPathComponent:@"10.png"] expectedPages:3];
	for (NSString *path in @[b, archive, pdf, a]) {
		[self navigate:NSLeftArrowFunctionKey flags:0 path:path count:3];
		XCTAssertEqual(COReadingKindForLoader(self.viewer.readingSequence.loader), COReadingBook);
		XCTAssertEqual(self.viewer.nowPage, 1);
		[self.viewer goToLast];
		[self.viewer waitForInFlightLoad];
	}
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	for (NSString *path in @[pdf, archive, b, a]) {
		[self navigate:NSRightArrowFunctionKey flags:0 path:path count:3];
		XCTAssertEqual(COReadingKindForLoader(self.viewer.readingSequence.loader), COReadingBook);
		XCTAssertEqual(self.viewer.nowPage, 1);
	}
}

- (void)testImageFolderSiblingSelectionResumesButArrowKeysStartAtTheCover
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *a = [self imageVolume:@"01"], *b = [self imageVolume:@"02"];
	[self open:b];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self openPhoto:[a stringByAppendingPathComponent:@"10.png"] expectedPages:3];
	for (NSNumber *flags in @[@0, @(NSEventModifierFlagOption)]) {
		[self navigate:NSDownArrowFunctionKey flags:flags.unsignedIntegerValue path:b count:3];
		XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
		XCTAssertEqual(self.viewer.nowPage, 1);
		XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @2);
		[self navigate:NSUpArrowFunctionKey flags:flags.unsignedIntegerValue path:a count:3];
		XCTAssertEqual(self.viewer.nowPage, 1);
	}
	NSMenuItem *item = [self siblingItemForPath:b];
	[self loadBook:^{ [self.viewer openFromSameDir:item]; }];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testImageFolderBookAndDirectPhotoReturnToTheirOwnParentSelection
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self imageVolume:@"01"];
	NSString *b = [self imageVolume:@"02"], *series = b.stringByDeletingLastPathComponent;
	[self open:b];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual(COReadingKindForLoader(self.viewer.readingSequence.loader), COReadingBook);
	for (int i = 0; i < 2; i++) {
		COReadingPosition *page = [self.viewer displayedPositionAtIndex:i];
		XCTAssertEqualObjects(page.originalForFileAction.path, self.viewer.readingSequence.items[i]);
		XCTAssertNil(page.openPath);
	}
	[self.viewer.displayActions performAction:44 repeating:NO];
	XCTAssertEqualObjects(self.viewer.trashTarget, [b stringByAppendingPathComponent:@"2.png"]);
	[self.viewer.displayActions performAction:43 repeating:NO];
	XCTAssertEqualObjects(self.viewer.trashTarget, [b stringByAppendingPathComponent:@"1.png"]);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:series count:2];
	[self assertCenteredShelfIndex:1];
	COReadingPosition *volume = [self.viewer displayedPositionAtIndex:COShelfCenter];
	XCTAssertTrue(volume.folder);
	XCTAssertEqualObjects(volume.originalForFileAction.path, b);
	[self navigate:NSCarriageReturnCharacter flags:0 path:b count:3];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self openPhoto:[b stringByAppendingPathComponent:@"2.png"] expectedPages:3];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:b count:3];
	[self assertCenteredShelfIndex:1];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:series count:2];
	[self assertCenteredShelfIndex:1];
}

- (void)testImageFolderUsesOneSixImagePreviewOnAllParentSurfacesWithEitherPreference
{
	[self enableSiblingKeys];
	NSString *volume = [self imageVolume:@"01"];
	for (int page = 3; page <= 7; page++)
		[self addImage:[NSString stringWithFormat:@"Series/01/%d.png", page] width:600];
	[self addImage:@"Series/01/Extras/001.png" width:600];
	[self copyBook:@"Series/01/supplement.cbz"];
	for (NSNumber *enabled in @[@YES, @NO]) {
		[self.preferences setBool:enabled.boolValue forKey:COOpenImageFoldersAsBooksKey];
		[self open:volume expectedPages:enabled.boolValue ? 8 : 10];
		XCTAssertEqual(self.viewer.readingSequence.loader.isImageFolderBook, enabled.boolValue);
		COParentListing *listing = self.viewer.parentListing;
		NSOperation *read = [NSBlockOperation new];
		XCTAssertTrue([listing prepareForOperation:read]);
		XCTAssertEqualObjects(listing.paths, @[volume]);
		id item = [listing itemAtSlot:listing.selectedSlot operation:read];
		COFolderPreview *peek = [item valueForKey:@"folder"];
		XCTAssertEqual(peek.samples.count, 6U);
		[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:volume.stringByDeletingLastPathComponent count:1];
		[self assertCenteredShelfIndex:0];
		[self waitForSixSamples:[self.viewer folderPreviewAtIndex:0 inView:self.canvas]];
		ReadingThumbnails *grid = [self showFolderGridWithRows:1 columns:1];
		XCTAssertEqualObjects(grid.cell.position.openPath, volume);
		[self waitForSixSamples:grid.cell.folderPreview];
		XCTAssertFalse(grid.cell.paired);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testImageFolderBookGridPairsPagesButItsParentKeepsOneFolderCell
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *a = [self imageVolume:@"01"], *b = [self imageVolume:@"02"];
	[self open:a.stringByDeletingLastPathComponent expectedPages:2];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	XCTAssertTrue(thumb.cell.position.folder);
	XCTAssertEqualObjects(thumb.cell.position.openPath, a);
	XCTAssertFalse(thumb.cell.paired);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:'k' flags:0]]; } count:3];
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertEqual(thumb.cell.pairedPosition.index, 1);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSDownArrowFunctionKey flags:0]]; } count:3];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, b);
	XCTAssertTrue(thumb.isVisible);
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertEqual(thumb.visibleWindow.closeCount, 0U);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testImageFolderPositionsSettingsAndBookmarksStaySeparateAcrossAllThreeViews
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"alwaysRememberLastPage"];
	NSString *root = [self imageFolderWithWidths:@[@601, @602, @603, @604, @605]];
	[self open:root expectedPages:5];
	[self.viewer changeReaderMode:3];
	[self.viewer goTo:4 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmark];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self open:root expectedPages:5];
	[self assertCenteredShelfIndex:0];
	XCTAssertFalse(self.viewer.readFromLeft);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.viewer addBookmark];
	NSString *photo = [root stringByAppendingPathComponent:@"3.png"];
	[self openPhoto:photo expectedPages:5];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	[self.viewer addBookmark];
	[self closeBook];
	XCTAssertEqual([self.preferences dictionaryForKey:@"BookSettings"].count, 3U);
	XCTAssertEqual([self.preferences arrayForKey:@"RecentItems"].count, 1U);
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:5];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self open:root expectedPages:5];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertTrue(self.viewer.readFromLeft);
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertTrue([self.viewer isBookmarkedPage:5]);
	[self closeBook];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:5];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqual(self.viewer.nowPage, 5);
	[self open:root expectedPages:5];
	[self assertCenteredShelfIndex:1];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self closeBook];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:5];
	[self assertCenteredShelfIndex:1];
	[self closeBook];
	[self.preferences removeObjectForKey:@"RecentItems"];
	[self open:root expectedPages:5];
	XCTAssertEqual(self.viewer.nowPage, 5);
}

- (void)testAddingAnArchiveKeepsTheImagePagesAndShelfSelectionIndependent
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageVolume:@"01"];
	[self open:root];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	NSString *extra = [self copyBook:@"Series/01/extra.cbz"];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	[self open:root];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self open:root expectedPages:4];
	[self assertCenteredShelfIndex:0];
	[self.viewer goTo:1 array:nil];
	[self assertCenteredShelfIndex:1];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:extra error:nil]);
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self open:root];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self open:root];
	[self assertCenteredShelfIndex:1];
}

- (void)testImageFolderReplacementCannotInheritTheDisplayedPageBeforeClose
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageVolume:@"01"];
	[self open:root];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self addImage:@"Series/01/2.png" width:660];
	[self.viewer addBookmark];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	[self rememberHere];
	XCTAssertNil([[self.viewer valueForKey:@"readingSession"] valueForKey:@"remembered"]);
	[self closeBook];
	[self open:root];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
}

#pragma mark - v1.7.9 folder records

// Only numbers, in the list of images, books and child folders.
- (void)saveEarlierFolder:(NSString *)root page:(int)page settings:(NSDictionary *)settings
{
	NSMutableDictionary *record = [@{@"alias":[self.viewer aliasDataFromPath:root], @"temppath":root, @"pagesListFolders":@YES} mutableCopy];
	[record addEntriesFromDictionary:settings];
	[self.preferences setObject:@{root.lastPathComponent:record} forKey:@"BookSettings"];
	NSMutableDictionary *entry = [[self historyFor:root page:page] mutableCopy];
	if (record[@"pagesListFolders"]) entry[@"pagesListFolders"] = record[@"pagesListFolders"];
	[self.preferences setObject:@[entry] forKey:@"RecentItems"];
	[self.preferences setObject:@[entry] forKey:@"LastPages"];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:@1 forKey:@"goToLastPageMode"];
	[self.viewer setValue:@YES forKey:@"alwaysRememberLastPage"];
}

- (NSString *)displayedName
{
	return [self.viewer displayedPositionAtIndex:0].item.lastPathComponent;
}

- (NSArray<NSDictionary *> *)folderRecordsForImages:(BOOL)images
{
	return [[self.preferences dictionaryForKey:@"BookSettings"].allValues filteredArrayUsingPredicate:
		[NSPredicate predicateWithBlock:^BOOL(NSDictionary *book, NSDictionary *values) {
			return [book[@"imageFolderBook"] boolValue] == images;
		}]];
}

// 001 … 008 with a child folder first and a book between 002 and 003.
- (NSString *)mixedVolume
{
	NSString *root = [self portraitVolume:@"01" count:8];
	[self copyBook:@"Series/01/002a.zip"];
	[self addImage:@"Series/01/000/1.png" width:610];
	return root;
}

- (void)testEarlierFolderRecordContinuesInItsImages
{
	NSString *root = [self mixedVolume];
	[self saveEarlierFolder:root page:5 settings:@{@"readMode":@1, @"marks":@[@"3", @"6-7"], @"bookmarks":@[
		@{@"name":@"child", @"page":@"1"}, @{@"name":@"book", @"page":@"4"}, @{@"name":@"image", @"page":@"6"}, @{@"name":@"gone", @"page":@"40"}]}];
	[self open:root expectedPages:8];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqualObjects(self.displayedName, @"004.jpg");
	XCTAssertEqualObjects([self.viewer valueForKey:@"readMode"], @1);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], (@[@"2", @"4-5"]));
	NSArray *marks = [self.viewer valueForKey:@"bookmarkArray"];
	XCTAssertEqualObjects([marks valueForKey:@"name"], @[@"image"]);
	XCTAssertTrue([self.viewer isBookmarkedPage:4]);

	NSArray *images = [self folderRecordsForImages:YES], *items = [self folderRecordsForImages:NO];
	XCTAssertEqual(images.count, 1);
	XCTAssertEqual(items.count, 1);
	XCTAssertEqualObjects([items[0][@"bookmarks"] valueForKey:@"name"], (@[@"child", @"book", @"gone"]));
	[self closeBook];

	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self open:root expectedPages:10];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertTrue([self.viewer isBookmarkedPage:4]);
	XCTAssertFalse([self.viewer isBookmarkedPage:6]);
}

- (void)testEarlierFolderNumbersWithoutChildFoldersAndInReverseOrder
{
	NSString *root = [self mixedVolume];
	// 008 … 003, 002a, 002, 001. The child folder was not in the list.
	[self saveEarlierFolder:root page:2 settings:@{@"pagesListFolders":@NO, @"sortDescending":@YES, @"bookmarks":@[
		@{@"name":@"image", @"page":@8}, @{@"name":@"book", @"page":@7}]}];
	[self open:root expectedPages:8];
	XCTAssertEqualObjects(self.displayedName, @"006.jpg");
	XCTAssertEqualObjects([self.viewer valueForKey:@"sortDescending"], @YES);
	XCTAssertTrue([self.viewer isBookmarkedPage:7]);
	XCTAssertEqual([[self.viewer valueForKey:@"bookmarkArray"] count], 1);
}

- (void)testDeletedEarlierBookmarksStayDeleted
{
	NSString *root = [self portraitVolume:@"01" count:8];
	[self saveEarlierFolder:root page:4 settings:@{@"bookmarks":@[@{@"name":@"old", @"page":@5}]}];
	[self open:root expectedPages:8];
	XCTAssertTrue([self.viewer isBookmarkedPage:5]);
	XCTAssertEqual([self folderRecordsForImages:NO].count, 0);
	[self.viewer removeBookmarkWithPage:5];
	[self closeBook];
	[self open:root expectedPages:8];
	XCTAssertEqual([[self.viewer valueForKey:@"bookmarkArray"] count], 0);
}

- (void)testEarlierRecursiveFolderNumbersFollowTheFlatList
{
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *root = [self mixedVolume];
	// 000/1, 001, 002, 002a.zip, 003 …
	[self saveEarlierFolder:root page:4 settings:@{@"bookmarks":@[
		@{@"name":@"nested", @"page":@1}, @{@"name":@"book", @"page":@4}, @{@"name":@"image", @"page":@5}]}];
	[self open:root expectedPages:9];
	XCTAssertEqualObjects(self.displayedName, @"003.jpg");
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertTrue([self.viewer isBookmarkedPage:4]);
	XCTAssertEqual([[self.viewer valueForKey:@"bookmarkArray"] count], 2);
}

- (void)testEarlierRecentFolderOpensTheRecordedImage
{
	NSString *root = [self mixedVolume];
	[self saveEarlierFolder:root page:5 settings:@{@"readMode":@3}];
	NSDictionary *entry = [self.preferences arrayForKey:@"RecentItems"][0];
	[self.viewer setValue:@2 forKey:@"goToLastPageMode"];
	[self loadBook:^{ [self.viewer openRecentEntry:entry]; } expectedPages:8];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqualObjects(self.displayedName, @"004.jpg");
	XCTAssertEqualObjects([self.viewer valueForKey:@"readMode"], @3);
	[self closeBook];

	// A number that names a book has no image to open.
	[self saveEarlierFolder:root page:3 settings:@{}];
	entry = [self.preferences arrayForKey:@"RecentItems"][0];
	[self loadBook:^{ [self.viewer openRecentEntry:entry]; } expectedPages:10];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects(self.displayedName, @"002a.zip");
	[self closeBook];

	[self saveEarlierFolder:root page:5 settings:@{}];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	entry = [self.preferences arrayForKey:@"RecentItems"][0];
	[self loadBook:^{ [self.viewer openRecentEntry:entry]; } expectedPages:10];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects(self.displayedName, @"004.jpg");
}

- (void)testEarlierBookmarkInTheEditorOpensTheRecordedImage
{
	NSString *root = [self mixedVolume];
	[self saveEarlierFolder:root page:0 settings:@{@"bookmarks":@[@{@"name":@"image", @"page":@"6"}]}];
	[self openFirstBookmarkInEditorExpectingPages:8];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqualObjects(self.displayedName, @"004.jpg");
	XCTAssertTrue([self.viewer isBookmarkedPage:4]);
}

- (void)testEarlierImagePageSurvivesOpeningTheVolumeFromItsStart
{
	[self enableSiblingKeys];
	NSString *first = [self portraitVolume:@"00" count:3];
	NSString *root = [self portraitVolume:@"01" count:8];
	[self saveEarlierFolder:root page:4 settings:@{}];
	[self.preferences setObject:@[] forKey:@"RecentItems"];
	[self open:first expectedPages:3];
	[self navigate:NSDownArrowFunctionKey flags:0 path:root count:8];
	XCTAssertEqualObjects(self.displayedName, @"001.jpg");
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @4);
}

- (void)testImageFolderFirstResumeMigratesOnlyAnOpenedDirectChild
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageVolume:@"01"];
	NSString *photo = [root stringByAppendingPathComponent:@"10.png"];
	NSDictionary *item = @{@"alias":[self.viewer aliasDataFromPath:photo], @"temppath":photo, @"photoSequence":@YES};
	NSMutableDictionary *legacy = [[self historyFor:root page:1] mutableCopy];
	legacy[@"lastWasShelf"] = @YES;
	legacy[@"shelfItem"] = @{@"temppath":[root stringByAppendingPathComponent:@"2.png"]};
	[self.preferences setObject:@[legacy] forKey:@"RecentItems"];
	[self open:root];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self closeBook];
	legacy[@"pageItem"] = item;
	[self.preferences setObject:@[legacy] forKey:@"RecentItems"];
	[self open:root];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
}

- (void)testImageFolderBookmarksAndPairingsFollowOnlyTheOriginalNeighbors
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@300 forKey:@"singleSetting"];
	NSString *root = [self imageVolume:@"01"];
	[self open:root];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer co_performSwitchSingle];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer addBookmarkWithPage:2];
	[self closeBook];
	[self addImage:@"Series/01/0.png" width:620];
	[self open:root expectedPages:4];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self.viewer arrangeReaderDescending:YES page:0];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[]);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self.viewer arrangeReaderDescending:NO page:2];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self closeBook];
	NSString *insert = [self addImage:@"Series/01/3.png" width:621];
	[self open:root expectedPages:5];
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self closeBook];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:insert error:nil]);
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self open:root expectedPages:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self openFirstBookmarkInEditorExpectingPages:4];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self closeBook];
	[self addImage:@"Series/01/2.png" width:622];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self open:root expectedPages:4];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[]);
}

- (void)testImageFolderSwitchbackAndShuffleKeepTheOriginalPageAcrossShelfAndBook
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageFolderWithWidths:@[@601, @602, @603, @604, @605, @606]];
	[self open:root expectedPages:6];
	[self.viewer arrangeReader:1 page:2];
	[self.viewer waitForInFlightLoad];
	NSArray *order = self.viewer.readingSequence.items;
	NSString *page = order[2];
	[self.viewer addBookmark];
	[self rememberHere];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self open:root expectedPages:6];
	[self.viewer goTo:1 array:nil];
	[self assertCenteredShelfIndex:1];
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	XCTAssertTrue(self.viewer.readingSequence.loader.isImageFolderBook);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @2);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	[self assertCenteredShelfIndex:1];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self open:root expectedPages:6];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, page);
	XCTAssertTrue([self.viewer isBookmarkedPage:self.viewer.nowPage]);
}

- (void)testImageFolderSwitchbackRejectsAReplacementOnEitherSideOfTheSpread
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	NSString *root = [self imageFolderWithWidths:@[@601, @602, @603]];
	for (NSString *name in @[@"A/2.png", @"A/1.png"]) {
		[self open:root];
		XCTAssertTrue(self.viewer.hasSecondImage);
		[self rememberHere];
		[self open:self.other];
		NSImage *visible = self.canvas.image;
		NSDictionary *settings = [self.preferences persistentDomainForName:self.suite];
		[self addImage:name width:650];
		[self loadBook:^{ [self switchback]; }];
		XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
		XCTAssertEqual(self.canvas.image, visible);
		XCTAssertEqualObjects([self.preferences persistentDomainForName:self.suite], settings);
	}
}

- (void)testImageFolderShuffledPairingsFollowTheOriginalsWithoutReplacingTheRegularPairings
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@300 forKey:@"singleSetting"];
	NSString *root = [self imageFolderWithWidths:@[@601, @602, @603, @604, @605, @606]];
	[self open:root expectedPages:6];
	NSArray *regular = [self.viewer.readingSequence.items subarrayWithRange:NSMakeRange(0, 2)];
	[self.viewer co_performSwitchSingle];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self.viewer arrangeReader:1 page:4];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[]);
	NSArray *order = self.viewer.readingSequence.items;
	[self.viewer co_performSwitchSingle];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[@"5-6"]);
	[self rememberHere];
	[self open:self.other];
	// Shift the shuffled pair one place earlier without touching either pair.
	for (NSString *file in order) {
		if ([regular containsObject:file]) continue;
		XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:file error:nil]);
		break;
	}
	[self loadBook:^{ [self switchback]; } expectedPages:5];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[@"4-5"]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, order[4]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, order[5]);
	[self.viewer arrangeReader:0 page:0];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[@"1-2"]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, regular[0]);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:1].item, regular[1]);
}

- (void)testImageFolderSpreadCacheChecksBothOriginalsAndRejectsStaleEdits
{
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	Class cache = NSClassFromString(@"cooViewer.ImageBufferCache");
	[self.viewer setValue:[cache new] forKey:@"cacheArray"];
	[self.viewer setValue:[cache new] forKey:@"screenCacheArray"];
	[self.viewer setValue:@4 forKey:@"cacheSize"];
	[self.viewer setValue:@4 forKey:@"screenCache"];
	NSString *root = [self imageFolderWithWidths:@[@601, @602, @603, @604]];
	[self open:root expectedPages:4];
	for (int side = 0; side < 2; ++side) {
		NSImage *cached = [self.viewer co_screenCacheEntryForPage:2];
		XCTAssertEqual(self.canvas.image, cached);
		[self addImage:side ? @"A/2.png" : @"A/1.png" width:650 + side];
		[self.viewer co_performSwitchSingle];
		XCTAssertTrue(self.viewer.hasSecondImage);
		XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[]);
		[self.viewer goTo:2 array:nil];
		[self.viewer waitForInFlightLoad];
		[self.viewer goToFirst];
		[self.viewer waitForInFlightLoad];
		XCTAssertNotEqual(self.canvas.image, cached);
		XCTAssertEqual([side ? self.viewer.image2 : self.viewer.image1 size].width, 650 + side);
	}
	// The next spread has already been decoded and composed by read-ahead.
	NSImage *prefetched = [self.viewer co_screenCacheEntryForPage:4];
	XCTAssertNotNil(prefetched);
	[self addImage:@"A/4.png" width:660];
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertNotEqual(self.canvas.image, prefetched);
	XCTAssertEqual([self.viewer.image2 size].width, 660);
}

- (void)testLooseImagesOpenAtTheSelectionAndRespectManualPairing
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self imageFolderWithWidths:@[@601, @602, @603, @604]];
	[self open:root expectedPages:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	for (int slot = COShelfCenter; slot <= COShelfRight; ++slot) {
		COReadingPosition *photo = [self.viewer displayedPositionAtIndex:slot];
		XCTAssertNotNil(photo);
		XCTAssertEqualObjects(photo.item, photo.openPath);
		XCTAssertFalse(photo.cover);
		XCTAssertNil([self.viewer coverNameAtIndex:photo.index]);
		XCTAssertEqual([self.viewer coverPageCountAtIndex:photo.index], 0);
	}
	[self navigate:NSCarriageReturnCharacter flags:0 path:root count:4];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqual([self.viewer.image1 size].width, 602);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual([self.viewer.image2 size].width, 603);
	[self.viewer switchBindWithPage:2];
	[self.viewer keyAction:[self navigationKey:'R' flags:NSEventModifierFlagShift]];
	[self.viewer changeReaderMode:0];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.readMode, 0);
	[self.viewer keyAction:[self navigationKey:'r' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.readMode, 1);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer keyAction:[self navigationKey:NSRightArrowFunctionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual([self.viewer.image1 size].width, 603);
	XCTAssertEqual([self.viewer.image2 size].width, 604);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self waitForShelf];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item.lastPathComponent, @"3.png");
	[self navigate:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:4];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqual([self.viewer.image1 size].width, 603);
	XCTAssertEqual([self.viewer.image2 size].width, 604);
}

- (void)testDirectImageAndGridClickSkipArchivesPDFsAndSubfolders
{
	[self enableSiblingKeys];
	[self.preferences setBool:YES forKey:COOpenImageFoldersAsBooksKey];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *first = [self addImage:@"0.png" width:601];
	NSString *last = [self addImage:@"Z.png" width:602];
	[self addImage:@"D/child.png" width:603];
	NSString *pdf = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:pdf
		toPath:[self.directory stringByAppendingPathComponent:@"C.pdf"] error:nil]);
	[self openPhoto:last expectedPages:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[first, last]));
	[self.viewer prevPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, first);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:6];
	XCTAssertTrue(self.viewer.isBookShelf);
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-6/6");
	for (COThumbnailCell *cell in thumb.grid.cells) XCTAssertFalse(cell.paired);
	[thumb.grid selectCellAtRow:1 column:0];
	XCTAssertEqualObjects([(COThumbnailCell *)thumb.grid.keyCell position].item, last);
	[self loadBook:^{ [thumb imageSelected:thumb.grid]; } expectedPages:2];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, last);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:6];
	XCTAssertEqual(self.viewer.nowPage, 6);
}

- (void)testBookShelfDoesNotExpandAChildContainingPhotosWhenOpenedDirectly
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self addImage:@"Pictures/1.png" width:600];
	[self addImage:@"Pictures/2.png" width:600];
	[self open:self.directory];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertFalse(self.viewer.readingSequence.recursive);
	NSArray *items = self.viewer.readingSequence.items;
	XCTAssertEqualObjects([items valueForKey:@"lastPathComponent"], (@[@"A.zip", @"B.zip", @"Pictures"]));
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.other count:3];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:3];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, items);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse(self.viewer.hasSecondImage);
}

- (void)testRecentAndBookmarkEditorRestoreThePhotoAndKeepTheShelfSelection
{
	[self enableSiblingKeys];
	NSString *root = [self imageFolderWithWidths:@[@601, @602, @603]];
	[self copyBook:@"A/0.cbz"];
	[self open:root expectedPages:4];
	[self.viewer goTo:1 array:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:root count:3];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmark];
	[self closeBook];
	NSDictionary *entry = [self.preferences arrayForKey:@"RecentItems"].firstObject;
	XCTAssertEqualObjects([entry[@"shelfItem"][@"temppath"] lastPathComponent], @"1.png");
	XCTAssertEqualObjects([entry[@"pageItem"][@"temppath"] lastPathComponent], @"3.png");
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; }];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"3.png");
	[self open:root expectedPages:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	[self openFirstBookmarkInEditorExpectingPages:3];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"3.png");
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:4];
	[self closeBook];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; } expectedPages:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.nowPage, 4);
}

- (void)testPhotoGridReturnFollowsTheVisibleSelectionAndLeavesBookPairingAlone
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self imageFolderWithWidths:@[@600, @601, @602, @603, @604, @605, @606]];
	[self open:root expectedPages:7];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqual(thumb.grid.selectedShelfPage, 7);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self loadBook:^{ [thumb action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; } expectedPages:7];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"7.png");
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	[thumb setImageLoader:self.viewer.readingSequence.loader];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	NSUInteger pairs = 0;
	for (COThumbnailCell *cell in thumb.grid.cells) if (cell.paired) ++pairs;
	XCTAssertEqual(pairs, 3U);
	NSMenuItem *toggle = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Switch Single/Bind", @"")
		action:@selector(contextAction:) keyEquivalent:@""];
	toggle.tag = 11;
	XCTAssertFalse([thumb validateMenuItem:toggle]);
	[self open:self.book];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue(self.viewer.readingSequence.loader.supportsSpreads);
}

- (void)testLegacyFlattenedShelfResumesAtTheVisibleChildInsteadOfSkippingALevel
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *nested = [self.directory stringByAppendingPathComponent:@"Series/Vol"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:nested withIntermediateDirectories:YES attributes:nil error:nil]);
	NSString *book = [self copyBook:@"Series/Vol/1.cbz"];
	NSDictionary *entry = @{@"temppath":self.directory, @"alias":[self.viewer aliasDataFromPath:self.directory],
		@"lastWasShelf":@YES, @"shelfItem":@{@"temppath":book, @"recursive":@YES}};
	[self.preferences setObject:@[entry] forKey:@"RecentItems"];
	[self loadBook:^{ [self.viewer openTheLastPage:nil]; }];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.directory);
	XCTAssertEqualObjects([self.viewer positionAtIndex:self.viewer.co_firstImagePageIndex].item.lastPathComponent, @"Series");
	[self navigate:NSCarriageReturnCharacter flags:0 path:nested.stringByDeletingLastPathComponent count:1];
	XCTAssertEqualObjects([self.viewer positionAtIndex:0].item, nested);
}

- (NSString *)shelfWithBooks:(int)count
{
	for (int i = 1; i <= count; i++)
		[self addImage:[NSString stringWithFormat:@"Shelf/%02d/01.png", i] width:600 + i];
	return [self.directory stringByAppendingPathComponent:@"Shelf"];
}

- (NSString *)loopFolder:(NSString *)name
{
	NSString *folder = [@"Siblings" stringByAppendingPathComponent:name];
	[self addImage:[folder stringByAppendingPathComponent:@"03.png"] width:600];
	[self addImage:[folder stringByAppendingPathComponent:@"04/01.png"] width:620];
	for (int i = 1; i <= 8; ++i) {
		if (i != 3 && i != 4) [self copyBook:[NSString stringWithFormat:@"%@/%02d.cbz", folder, i]];
	}
	return [self.directory stringByAppendingPathComponent:folder];
}

- (void)assertCenteredShelfIndex:(int)index
{
	[self waitForShelf];
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, index);
	XCTAssertEqual([self.canvas visibleShelfIndexForSlot:COShelfCenter], index);
	NSRect center = [self.canvas shelfRectForSlot:COShelfCenter];
	XCTAssertEqualWithAccuracy(NSMidX(center), NSMidX(self.canvas.bounds), 0.5);
}

- (void)testFolderLoopCentersBothEndsAndStartsAtTheFirstSortedItemForEveryWidth
{
	[self enableSiblingKeys];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self.preferences setInteger:1 forKey:@"LoopCheck"];
	[self.preferences setInteger:1 forKey:@"GoToLastPage"];
	[self.preferences setInteger:10 forKey:@"OpenRecentLimit"];
	[self.preferences setObject:[PreferenceController defaultKeyArray] forKey:@"KeyArray"];
	for (NSNumber *width in @[@1, @3, @5]) {
		BOOL descending = width.intValue == 3, leftToRight = width.intValue == 5;
		[self.preferences setBool:descending forKey:@"SortDescending"];
		[self.preferences setInteger:leftToRight ? 1 : 0 forKey:@"ReadMode"];
		[self.preferences setInteger:width.intValue forKey:@"ShelfColumns"];
		[self.viewer setPreferences];
		XCTAssertEqual(self.viewer.shelfColumns, width.intValue);
		unichar forward = leftToRight ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey;
		unichar backward = leftToRight ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey;
		[self open:b expectedPages:8];
		[self.viewer goTo:6 array:nil];
		[self open:a expectedPages:8];
		[self.viewer goTo:6 array:nil];
		[self.viewer keyAction:[self navigationKey:forward flags:0]];
		[self assertCenteredShelfIndex:7];
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item.lastPathComponent,
			descending ? @"01.cbz" : @"08.cbz");
		[self navigate:forward flags:0 path:b count:8];
		[self assertCenteredShelfIndex:0];
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item.lastPathComponent,
			descending ? @"08.cbz" : @"01.cbz");
		XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @6);
		[self navigate:backward flags:0 path:a count:8];
		[self assertCenteredShelfIndex:0];
		XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @7);
		[self.viewer openTheLastPage:nil];
		[self assertCenteredShelfIndex:7];
	}
}

- (void)waitForShelf
{
	NSOperationQueue *queue = [self.viewer valueForKey:@"coverQueue"];
	[queue waitUntilAllOperationsAreFinished];
	XCTestExpectation *complete = [self expectationWithDescription:@"Visible covers installed"];
	[NSOperationQueue.mainQueue addOperationWithBlock:^{ [complete fulfill]; }];
	[self waitForExpectationsWithTimeout:5 handler:nil];
}

- (MovingShelfCanvas *)installMovingShelfCanvas
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	MovingShelfCanvas *view = [[MovingShelfCanvas alloc] initWithFrame:self.canvas.frame];
	if (!view.layer) view.layer = [CALayer layer];
	self.canvas = view;
	[view setTarget:self.viewer];
	[self.viewer setValue:view forKey:@"imageView"];
	return view;
}

- (MovingShelfCanvas *)movingShelfWithBooks:(int)count
{
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	[self open:[self shelfWithBooks:count] expectedPages:count];
	return view;
}

- (void)testShelfWidthsKeepTheSelectionAndMapEveryVisibleItemInBothDirections
{
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	[self open:[self shelfWithBooks:11] expectedPages:11];
	XCTAssertEqual(self.viewer.shelfColumns, 5);
	[self.viewer goTo:5 array:nil];
	[self waitForShelf];
	NSImage *selected = self.canvas.image;
	COReadingSequence *sequence = self.viewer.readingSequence;
	for (NSNumber *count in @[@5, @1, @3]) {
		[self.preferences setInteger:count.intValue forKey:@"ShelfColumns"];
		[self.viewer setPreferences];
		[self waitForShelf];
		XCTAssertEqual(self.viewer.readingSequence, sequence);
		XCTAssertEqual(self.viewer.nowPage, 6);
		XCTAssertEqual(self.canvas.image, selected);
		XCTAssertEqual(self.viewer.shelfColumns, count.intValue);
		int radius = count.intValue / 2;
		for (int direction = 0; direction < 2; ++direction) {
			[self.viewer changeReaderMode:direction];
			NSRect previous = NSZeroRect;
			for (int offset = -3; offset <= 3; ++offset) {
				int index = 5 + (direction ? offset : -offset);
				NSRect rect = [self.canvas shelfRectAtIndex:index];
				if (abs(offset) > radius) {
					XCTAssertTrue(NSIsEmptyRect(rect));
					XCTAssertNil([self.viewer shelfCoverAtIndex:index]);
					continue;
				}
				XCTAssertFalse(NSIsEmptyRect(rect));
				XCTAssertTrue(NSContainsRect(self.canvas.bounds, rect));
				XCTAssertLessThan(NSMaxX(previous), NSMinX(rect));
				if (!offset) XCTAssertEqualWithAccuracy(NSMidX(rect), NSMidX(self.canvas.bounds), 1);
				int hit = [self.canvas displayedImageIndexAtWindowPoint:NSMakePoint(NSMidX(rect), NSMidY(rect))];
				XCTAssertEqual([self.viewer displayedPositionAtIndex:hit].index, index);
				XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:hit], "hjkl;"[offset + 2]);
				previous = rect;
			}
			XCTAssertEqual([self.viewer shelfIndexForSlot:count.intValue], -1);
		}
	}
}

- (void)testFiveSlotShelfKeepsItsOuterCoverOnASlideAndClickOpensTheCorrectFolder
{
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self movingShelfWithBooks:14];
	[self.viewer setValue:[PreferenceController defaultMouseArray] forKey:@"mouseArray"];
	[self.viewer goTo:5 array:nil];
	[self waitForShelf];
	NSRect trailing = [view shelfRectAtIndex:3];
	NSRect leading = [view shelfRectAtIndex:7];
	[self.viewer co_performNextPage];
	XCTAssertTrue(view.isShelfMoving);
	XCTAssertTrue(NSEqualRects([view shelfRectAtIndex:3], trailing));
	XCTAssertTrue(NSEqualRects([view shelfRectAtIndex:7], leading));
	[view advance:0.25];
	[self waitForShelf];
	XCTAssertTrue(NSIsEmptyRect([view shelfRectAtIndex:3]));
	NSRect outer = [view shelfRectAtIndex:8];
	XCTAssertTrue(NSEqualRects(outer, leading));
	NSPoint point = NSMakePoint(NSMidX(outer), NSMidY(outer));
	[self clickAt:point count:1];
	XCTAssertEqual(self.viewer.nowPage, 9);
	[self waitForShelf];
	[self loadBook:^{ [self clickAt:point count:2]; } expectedPages:1];
	XCTAssertEqualObjects(self.viewer.readingSequence.root.lastPathComponent, @"09");
}

// Composite the view and its moving layers into the same coordinates.
// Compare neighboring frames of one run, independent of installed fonts.
- (NSData *)shelfFrame
{
	NSRect bounds = self.canvas.bounds;
	NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
		pixelsWide:NSWidth(bounds) pixelsHigh:NSHeight(bounds) bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
		isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:4 * NSWidth(bounds) bitsPerPixel:32];
	[NSGraphicsContext saveGraphicsState];
	NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:pixels];
	CGContextRef context = NSGraphicsContext.currentContext.CGContext;
	[NSColor.blackColor setFill];
	NSRectFill(bounds);
	[self.canvas drawRect:bounds];
	for (CALayer *tile in self.canvas.layer.sublayers) {
		if (![tile isKindOfClass:COShelfSlideLayer.class]) continue;
		CGContextSaveGState(context);
		CGContextTranslateCTM(context, NSMinX(tile.frame), NSMinY(tile.frame));
		[tile renderInContext:context];
		CGContextRestoreGState(context);
	}
	[NSGraphicsContext restoreGraphicsState];
	return [NSData dataWithBytes:pixels.bitmapData length:pixels.bytesPerPlane];
}

- (COShelfSlideLayer *)shelfLayerAtIndex:(int)index
{
	NSRect rect = [self.canvas shelfRectAtIndex:index];
	for (CALayer *tile in self.canvas.layer.sublayers) {
		if ([tile isKindOfClass:COShelfSlideLayer.class] && NSEqualRects(tile.frame, rect))
			return (COShelfSlideLayer *)tile;
	}
	return nil;
}

- (void)testFiveCoversKeepTheirLayersAndPixelsAcrossRepeatedReversals
{
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	[view setFrameSize:NSMakeSize(1440, 720)];
	[self open:[self imageFolderWithWidths:@[@680, @680, @680, @680, @680]] expectedPages:5];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	NSData *still = [self shelfFrame];
	NSMutableArray<CALayer *> *tiles = [NSMutableArray array];
	NSMutableArray *contents = [NSMutableArray array];
	for (int i = 0; i < 5; ++i) {
		CALayer *tile = [self shelfLayerAtIndex:i];
		XCTAssertNotNil(tile.contents);
		if (!tile.contents) return;
		[tiles addObject:tile];
		[contents addObject:tile.contents];
	}
	for (int step = 0; step < 12; ++step) {
		if (step % 2) [self.viewer prevPage];
		else [self.viewer co_performNextPage];
		for (int frame = 0; frame < 7; ++frame) {
			[view advance:1.0 / 60];
			XCTAssertTrue(view.isShelfMoving);
			for (int i = 0; i < 5; ++i) {
				CALayer *tile = [self shelfLayerAtIndex:i];
				XCTAssertEqual(tile, tiles[i]);
				XCTAssertEqual(tile.contents, contents[i]);
				if (i != 0) XCTAssertEqual(tile.opacity, 1);
				if (i != 2 && i != 3)
					XCTAssertEqualWithAccuracy(NSMinX(tile.frame), round(NSMinX(tile.frame)), 0.00001);
			}
		}
	}
	[view advance:0.25];
	XCTAssertFalse(view.isShelfMoving);
	// Inspect the layer tree before AppKit has a chance to redraw the view.
	for (int i = 0; i < 5; ++i) {
		XCTAssertEqual([self shelfLayerAtIndex:i], tiles[i]);
		XCTAssertEqual(tiles[i].contents, contents[i]);
		XCTAssertEqual(tiles[i].opacity, 1);
	}
	XCTAssertEqualObjects([self shelfFrame], still);
}

- (void)testShelfRestoresPreparedPixelsAndDropsLayersWhileReadingABook
{
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	NSString *shelf = [self.directory stringByAppendingPathComponent:@"Covers"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:shelf withIntermediateDirectories:YES attributes:nil error:nil]);
	for (int i = 1; i <= 5; ++i) [self copyBook:[NSString stringWithFormat:@"Covers/%02d.cbz", i]];
	[self open:shelf expectedPages:5];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	[self shelfFrame];
	NSSize size = [view shelfRectAtIndex:2].size;
	NSMutableArray *pixels = [NSMutableArray array];
	for (int i = 0; i < 5; ++i) {
		id bitmap = [self shelfLayerAtIndex:i].contents;
		XCTAssertNotNil(bitmap);
		if (!bitmap) return;
		[pixels addObject:bitmap];
	}
	[self navigate:NSCarriageReturnCharacter flags:0 path:[shelf stringByAppendingPathComponent:@"03.cbz"] count:3];
	for (CALayer *tile in view.layer.sublayers) XCTAssertFalse([tile isKindOfClass:COShelfSlideLayer.class]);
	[self returnToShelf:shelf count:5 firstFrame:^(ReadingPositionViewer *viewer) {
		for (int i = 0; i < 5; ++i) {
			NSImage *image = [viewer shelfCoverAtIndex:i];
			XCTAssertEqual((__bridge id)[viewer shelfBitmapForImage:image pixelBounds:size
				interpolation:NSImageInterpolationDefault], pixels[i]);
		}
	}];
	[self shelfFrame];
	for (int i = 0; i < 5; ++i) XCTAssertEqual([self shelfLayerAtIndex:i].contents, pixels[i]);
}

- (void)assertFolderSlideMatchesStillFramesWithColumns:(int)columns width:(CGFloat)width
{
	[self.preferences setInteger:columns forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	[view setFrameSize:NSMakeSize(width, 500)];
	NSString *root = [self shelfWithBooks:10];
	for (int i = 1; i <= 10; ++i) {
		NSString *folder = [root stringByAppendingPathComponent:[NSString stringWithFormat:@"%02d", i]];
		for (int j = 2; j <= 6; ++j) {
			NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%02d.png", j]];
			XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:[folder stringByAppendingPathComponent:@"01.png"]
				toPath:path error:nil]);
		}
	}
	[self open:root expectedPages:10];
	[self.viewer goTo:4 array:nil];
	[self waitForShelf];
	for (int slot = 0; slot < columns; ++slot)
		[self.viewer folderPreviewAtIndex:[self.viewer shelfIndexForSlot:slot] inView:view];
	NSOperationQueue *queue = [self.viewer valueForKeyPath:@"folderPreviews.queue"];
	[queue waitUntilAllOperationsAreFinished];
	[self waitForShelf];
	for (int step = 0; step < 2; ++step) {
		NSData *before = [self shelfFrame];
		if (step % 2) [self.viewer prevPage];
		else [self.viewer co_performNextPage];
		XCTAssertTrue(view.isShelfMoving);
		XCTAssertTrue([before isEqualToData:[self shelfFrame]]);
		[self waitForShelf];
		[queue waitUntilAllOperationsAreFinished];
		[self waitForShelf];
		for (int slot = 0; slot < columns; ++slot) {
			int index = [self.viewer shelfIndexForSlot:slot];
			XCTAssertEqual([self.viewer folderPreviewAtIndex:index inView:view].samples.count, 6U);
		}
		[view advance:0.12];
		XCTAssertFalse([before isEqualToData:[self shelfFrame]]);
		[view advance:0.119];
		NSData *last = [self shelfFrame];
		[view advance:0.002];
		XCTAssertFalse(view.isShelfMoving);
		XCTAssertTrue([last isEqualToData:[self shelfFrame]]);
	}
}

- (void)testFiveSlotFolderSlideMatchesTheStillFrameAtBothEnds
{
	[self assertFolderSlideMatchesStillFramesWithColumns:5 width:1440];
}

- (void)testFolderSlideWithFractionalLabelSpacingMatchesTheStillFrame
{
	[self assertFolderSlideMatchesStillFramesWithColumns:3 width:1201];
}

- (void)testShelfMosaicReusesOnlyMatchingArtworkAndRenderingSettings
{
	NSImage *tall = [self solidThumbnailWithWidth:60], *wide = [self solidThumbnailWithWidth:180];
	COFolderPreview *preview = [[COFolderPreview alloc] initWithSamples:nil];
	NSSize size = NSMakeSize(180, 120);
	id (^mosaic)(NSImage *, CGFloat, BOOL, NSImageInterpolation) =
		^id(NSImage *cover, CGFloat scale, BOOL ltr, NSImageInterpolation quality) {
			return (__bridge id)[preview shelfImageAtSize:size scale:scale fallback:cover readFromLeft:ltr interpolation:quality];
		};
	id first = mosaic(tall, 1, NO, NSImageInterpolationDefault);
	XCTAssertNotNil(first);
	XCTAssertEqual(first, mosaic(tall, 1, NO, NSImageInterpolationDefault));
	XCTAssertNotEqual(first, mosaic(wide, 1, NO, NSImageInterpolationDefault));

	NSArray *tiles = @[[COImageSource folderCover:tall path:@"01"], [COImageSource folderCover:wide path:@"02"]];
	[preview setValue:tiles forKey:@"tiles"];
	id row = mosaic(wide, 1, NO, NSImageInterpolationDefault);
	XCTAssertEqual(row, mosaic(tall, 1, NO, NSImageInterpolationDefault));
	id mirrored = mosaic(tall, 1, YES, NSImageInterpolationDefault);
	XCTAssertNotEqual(row, mirrored);
	id precise = mosaic(tall, 1, YES, NSImageInterpolationHigh);
	XCTAssertNotEqual(mirrored, precise);
	id retina = mosaic(tall, 2, YES, NSImageInterpolationHigh);
	XCTAssertEqual(CGImageGetWidth((__bridge CGImageRef)retina), 360U);
	[preview setValue:[tiles arrayByAddingObjectsFromArray:tiles] forKey:@"tiles"];
	XCTAssertNotEqual(retina, mosaic(tall, 2, YES, NSImageInterpolationHigh));
}

- (void)testSwitchingToOneSlotDuringMotionHidesBothSidesAndKeepsReturnOnTarget
{
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self movingShelfWithBooks:12];
	[self.viewer goTo:5 array:nil];
	[self waitForShelf];
	[self.viewer co_performNextPage];
	[view advance:0.02];
	XCTAssertTrue(view.isShelfMoving);
	[self.preferences setInteger:1 forKey:@"ShelfColumns"];
	[self.viewer setPreferences];
	XCTAssertFalse(view.isShelfMoving);
	XCTAssertEqual(self.viewer.nowPage, 7);
	[self assertSide:COShelfLeft displaysIndex:-1];
	[self assertSide:COShelfRight displaysIndex:-1];
	XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:COShelfCenter], 'k');
	[self.viewer co_performNextPage];
	[view advance:0.25];
	[self waitForShelf];
	XCTAssertNil([self.viewer shelfCoverAtIndex:6]);
	XCTAssertNotNil([self.viewer shelfCoverAtIndex:7]);
	[self navigate:NSCarriageReturnCharacter flags:0
		path:[self.directory stringByAppendingPathComponent:@"Shelf/08"] count:1];
}

- (void)testShelfStepKeepsBothBooksInMotionAndCommitsTheSelectionImmediately
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:6];
	for (int mode = 0; mode <= 1; mode++) {
		[self.viewer changeReaderMode:mode];
		[self.viewer goTo:2 array:nil];
		[self waitForShelf];
		int incoming = mode ? COShelfRight : COShelfLeft;
		int outgoing = mode ? COShelfLeft : COShelfRight;
		NSRect side = [view shelfRectForSlot:incoming];
		NSRect center = [view shelfRectForSlot:COShelfCenter];
		NSRect last = [view shelfRectForSlot:outgoing];
		[self.viewer keyAction:[self navigationKey:mode ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey flags:0]];
		XCTAssertEqual(self.viewer.nowPage, 4);
		XCTAssertEqualObjects([self.viewer archivePathForDisplayedImageAtIndex:COShelfCenter].lastPathComponent, @"04");
		XCTAssertTrue(NSEqualRects([view shelfRectForSlot:COShelfCenter], side));
		XCTAssertTrue(NSEqualRects([view shelfRectForSlot:outgoing], center));
		XCTAssertTrue(NSEqualRects([view shelfRectAtIndex:1], last));
		[view advance:0.04];
		NSRect growing = [view shelfRectForSlot:COShelfCenter];
		NSRect shrinking = [view shelfRectForSlot:outgoing];
		CGFloat signedStep = mode ? -1 : 1;
		XCTAssertGreaterThan(signedStep * (NSMidX(growing) - NSMidX(side)), 0);
		XCTAssertGreaterThan(signedStep * (NSMidX(center) - NSMidX(growing)), 0);
		XCTAssertGreaterThan(signedStep * (NSMidX(shrinking) - NSMidX(center)), 0);
		XCTAssertGreaterThan(NSHeight(growing), NSHeight(side));
		XCTAssertLessThan(NSHeight(growing), NSHeight(center));
		XCTAssertLessThan(NSHeight(shrinking), NSHeight(center));
		XCTAssertGreaterThan(NSHeight(shrinking), NSHeight(side));
		XCTAssertEqual([view displayedImageIndexAtWindowPoint:NSMakePoint(NSMidX(growing), NSMidY(growing))], COShelfCenter);
		BOOL sawIncoming = NO, sawOutgoing = NO;
		for (CALayer *tile in view.layer.sublayers) {
			if (![tile isKindOfClass:COShelfSlideLayer.class]) continue;
			XCTAssertNotNil(tile.contents);
			sawIncoming |= NSEqualRects(tile.frame, growing);
			sawOutgoing |= NSEqualRects(tile.frame, shrinking);
		}
		XCTAssertTrue(sawIncoming && sawOutgoing);
		CALayer *selected = [self shelfLayerAtIndex:3];
		CALayer *departing = [self shelfLayerAtIndex:1];
		[view advance:0.21];
		XCTAssertFalse(view.isShelfMoving);
		XCTAssertEqual([self shelfLayerAtIndex:3], selected);
		XCTAssertEqual(selected.superlayer, view.layer);
		XCTAssertNil(departing.superlayer);
		XCTAssertEqualWithAccuracy(view.shelfCenter, 3, 0.00001);
		XCTAssertEqualWithAccuracy(NSMidX([view shelfRectForSlot:COShelfCenter]), NSMidX(center), 1);
		XCTAssertTrue(NSIsEmptyRect([view shelfRectAtIndex:1]));
	}
}

- (void)testShelfMotionRetargetsWithoutQueueingSteps
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:9];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	[self.viewer co_performNextPage];
	[view advance:0.05];
	CGFloat position = view.shelfCenter;
	XCTAssertTrue(position > 2 && position < 3);
	[self.viewer prevPage];
	XCTAssertEqualWithAccuracy(view.shelfCenter, position, 0.0001);
	[view advance:0.03];
	XCTAssertLessThan(view.shelfCenter, position);
	for (int i = 0; i < 4; i++) {
		[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0 repeating:YES]];
		[view advance:0.02];
	}
	XCTAssertEqual(self.viewer.nowPage, 7);
	[view advance:0.10];
	XCTAssertEqual(view.shelfCenter, 6);
	[view advance:2];
	XCTAssertEqual(self.viewer.nowPage, 7);
	XCTAssertEqual(view.shelfCenter, 6);
}

- (void)testShelfSlideInterpolatesTheAlignedEndpointsWithoutVerticalJitter
{
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	[view setFrameSize:NSMakeSize(1440, 720)];
	[self open:[self imageFolderWithWidths:@[@680, @680, @680, @680, @680, @680]] expectedPages:6];
	const CFTimeInterval duration = 0.24;
	NSMutableArray<NSNumber *> *at60 = [NSMutableArray arrayWithObject:@0];
	for (int hz = 60; hz <= 120; hz += 60) {
		[self.viewer goTo:2 array:nil];
		[self waitForShelf];
		NSRect side = [view shelfRectAtIndex:3], center = [view shelfRectAtIndex:2];
		XCTAssertGreaterThan(NSWidth(center), NSWidth(side));
		[self.viewer co_performNextPage];
		CGFloat last = 0;
		for (int frame = 1; frame <= floor(duration * hz); ++frame) {
			[view advance:1.0 / hz];
			CGFloat t = view.shelfCenter - 2;
			NSRect rect = [view shelfRectAtIndex:3];
			XCTAssertGreaterThan(t, last);
			XCTAssertLessThan(t - last, 0.11 * 60 / hz);
			if (hz == 60) [at60 addObject:@(t)];
			else if (frame % 2 == 0) XCTAssertEqualWithAccuracy(t, at60[frame / 2].doubleValue, 0.000001);
			XCTAssertEqualWithAccuracy(NSMidX(rect), NSMidX(side) + t * (NSMidX(center) - NSMidX(side)), 0.001);
			XCTAssertEqualWithAccuracy(NSMidY(rect), NSMidY(side) + t * (NSMidY(center) - NSMidY(side)), 0.001);
			XCTAssertEqualWithAccuracy(NSWidth(rect), NSWidth(side) + t * (NSWidth(center) - NSWidth(side)), 0.001);
			last = t;
		}
		XCTAssertTrue(view.isShelfMoving);
		[view advance:1.0 / hz];
		XCTAssertFalse(view.isShelfMoving);
		XCTAssertTrue(NSEqualRects([view shelfRectAtIndex:3], center));
	}
}

- (void)testRepeatingShelfKeysKeepAnEvenPaceAndRestoreTheSelectedCover
{
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	[self.viewer setValue:[NSClassFromString(@"cooViewer.ImageBufferCache") new] forKey:@"cacheArray"];
	[self.viewer setValue:@20 forKey:@"cacheSize"];
	NSMutableArray *widths = [NSMutableArray array];
	for (int i = 0; i < 18; ++i) [widths addObject:@680];
	[self open:[self imageFolderWithWidths:widths] expectedPages:18];
	[self waitForShelf];
	NSImage *sample = [self.viewer shelfCoverAtIndex:0];
	XCTAssertNotNil(sample);
	for (int i = 0; i < 18; ++i) [self.viewer co_insertImageCacheEntryForIndex:i image:sample];

	[self assertShelfPace:view atRate:60];
	[self assertShelfPace:view atRate:120];
}

- (void)assertShelfPace:(MovingShelfCanvas *)view atRate:(double)hz
{
	// 30 repeats per second, at different points within a refresh.
	int framesPerKey = hz / 30;
	for (NSNumber *phase in @[@0.05, @0.5, @0.95]) {
		[self.viewer goTo:3 array:nil];
		[self waitForShelf];
		CGFloat full = NSWidth([view shelfRectAtIndex:3]), side = NSWidth([view shelfRectAtIndex:4]);
		XCTAssertGreaterThan(full, side);
		CFTimeInterval start = view.clock;
		for (int frame = 0; frame < 12 * framesPerKey; ++frame) {
			CGFloat previous = view.shelfCenter;
			if (frame % framesPerKey == 0) {
				view.clock = start + (frame + phase.doubleValue) / hz;
				[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0 repeating:frame > 0]];
				XCTAssertEqual(view.shelfCenter, previous);
			}
			[view advance:start + (frame + 1) / hz - view.clock];
			if (frame < 6 * framesPerKey) continue;
			XCTAssertEqualWithAccuracy(view.shelfCenter - previous, 1.0 / framesPerKey, 0.035);
			CGFloat width = NSWidth([view shelfRectAtIndex:(int)round(view.shelfCenter)]);
			XCTAssertGreaterThanOrEqual(width, side);
			XCTAssertLessThan(width, side + 0.15 * (full - side));
		}
		XCTAssertEqual(self.viewer.co_firstImagePageIndex, 15);
		[view advance:0.06];
		XCTAssertEqual(view.shelfCenter, 15);
		CGFloat growing = NSWidth([view shelfRectAtIndex:15]);
		XCTAssertGreaterThan(growing, side);
		XCTAssertLessThan(growing, full);
		[view advance:0.10];
		XCTAssertFalse(view.isShelfMoving);
		XCTAssertEqual(NSWidth([view shelfRectAtIndex:15]), full);
	}
}

- (void)testReversingAShortStepRestoresTheOriginalCoverWithoutAnotherShrink
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:6];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	NSRect original = [view shelfRectAtIndex:2];
	[self.viewer co_performNextPage];
	[self.viewer prevPage];
	XCTAssertFalse(view.isShelfMoving);
	XCTAssertTrue(NSEqualRects([view shelfRectAtIndex:2], original));

	[self.viewer co_performNextPage];
	[view advance:0.04];
	CGFloat width = NSWidth([view shelfRectAtIndex:2]);
	XCTAssertLessThan(width, NSWidth(original));
	[self.viewer prevPage];
	for (int i = 0; i < 6; ++i) {
		[view advance:1.0 / 60];
		CGFloat next = NSWidth([view shelfRectAtIndex:2]);
		XCTAssertGreaterThanOrEqual(next, width);
		width = next;
	}
	XCTAssertFalse(view.isShelfMoving);
	XCTAssertTrue(NSEqualRects([view shelfRectAtIndex:2], original));
}

- (void)testShelfZoomAndKeyFadeReusePixelsUntilTheContentOrScaleChanges
{
	COShelfSlideLayer *tile = [COShelfSlideLayer layer];
	NSImage *image = [self solidThumbnailWithWidth:120];
	void (^layout)(CGFloat, unichar, CGFloat, CGFloat, int) =
		^(CGFloat width, unichar key, CGFloat alpha, CGFloat space, int pages) {
			[tile layoutImage:image artwork:(COShelfArtwork){ .book = YES, .foldRenderEdge = 220 } pages:pages
				inRect:NSMakeRect(20, 80, width, width * 1.5) title:@"雪の庭" width:240
				key:key keyAlpha:alpha keySpace:space ink:NSColor.whiteColor selected:NO];
		};
	layout(160, 'j', 1, 1, 128);
	CALayer *fold = tile.sublayers.firstObject, *title = tile.sublayers[1], *cap = tile.sublayers.lastObject;
	id digits = fold.contents, text = title.contents, legend = cap.contents;
	XCTAssertNotNil(digits);
	XCTAssertNotNil(text);
	XCTAssertNotNil(legend);
	CGFloat side = NSWidth(fold.frame), x = NSMinX(title.frame);
	layout(175.5, 'j', 0.45, 0.8, 128);
	XCTAssertGreaterThan(NSWidth(fold.frame), side);
	XCTAssertNotEqual(NSMinX(title.frame), x);
	XCTAssertEqualWithAccuracy(cap.opacity, 0.45, 0.001);
	XCTAssertEqual(fold.contents, digits);
	XCTAssertEqual(title.contents, text);
	XCTAssertEqual(cap.contents, legend);
	layout(180, 'k', 0.7, 1, 129);
	XCTAssertNotEqual(fold.contents, digits);
	XCTAssertNotEqual(cap.contents, legend);
	XCTAssertEqual(title.contents, text);
	tile.contentsScale = 2;
	layout(180, 'k', 1, 1, 129);
	for (CALayer *part in tile.sublayers) {
		XCTAssertEqual(part.contentsScale, 2);
		XCTAssertGreaterThanOrEqual(CGImageGetWidth((__bridge CGImageRef)part.contents), 2 * NSWidth(part.bounds));
	}
}

- (void)testShelfReusesTheCenterSizedPDFBitmapDuringMotionAndReversal
{
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	NSString *pdf = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:pdf
		toPath:[self.directory stringByAppendingPathComponent:@"C.pdf"] error:nil]);
	[self open:self.directory expectedPages:3];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	NSImage *original = [self.viewer shelfCoverAtIndex:2];
	XCTAssertTrue([original isKindOfClass:COPDFImage.class]);
	NSSize size = [view shelfRectAtIndex:2].size;
	[self shelfFrame];
	id bitmap = (__bridge id)[self.viewer shelfBitmapForImage:original pixelBounds:size interpolation:NSImageInterpolationDefault];
	XCTAssertNotNil(bitmap);
	[self.viewer prevPage];
	for (int pass = 0; pass < 2; ++pass) {
		if (pass) [self.viewer co_performNextPage];
		[view advance:0.08];
		NSRect rect = [view shelfRectAtIndex:2];
		BOOL found = NO;
		for (CALayer *tile in view.layer.sublayers) {
			if (![tile isKindOfClass:COShelfSlideLayer.class] || tile.contents != bitmap) continue;
			found = YES;
			XCTAssertEqualWithAccuracy(NSMidX(tile.frame), NSMidX(rect), 0.000001);
			XCTAssertEqualWithAccuracy(NSMidY(tile.frame), NSMidY(rect), 0.000001);
			XCTAssertTrue(NSEqualSizes(tile.frame.size, rect.size));
			XCTAssertFalse(tile.sublayers.firstObject.hidden);
		}
		XCTAssertTrue(found);
		XCTAssertEqual([self.viewer shelfCoverAtIndex:2], original);
	}
	[view advance:0.25];
	XCTAssertEqual(self.viewer.image1, original);
	id high = (__bridge id)[self.viewer shelfBitmapForImage:original pixelBounds:size interpolation:NSImageInterpolationHigh];
	XCTAssertNotEqual(high, bitmap);
	NSSize doubleSize = NSMakeSize(2 * size.width, 2 * size.height);
	CGImageRef retina = [self.viewer shelfBitmapForImage:original pixelBounds:doubleSize interpolation:NSImageInterpolationHigh];
	XCTAssertEqual(CGImageGetWidth(retina), doubleSize.width);
	XCTAssertEqual(CGImageGetHeight(retina), doubleSize.height);
}

// The view draws the pending title, while moving covers live in separate layers.
// Sample the center of the view without compositing those layers.
- (NSData *)shelfCenterDrawing
{
	NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
		pixelsWide:100 pixelsHigh:100 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
		isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:400 bitsPerPixel:32];
	[NSGraphicsContext saveGraphicsState];
	NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:pixels];
	CGContextRef context = NSGraphicsContext.currentContext.CGContext;
	CGContextClearRect(context, CGRectMake(0, 0, 100, 100));
	CGContextTranslateCTM(context, 50 - NSMidX(self.canvas.bounds), 50 - NSMidY(self.canvas.bounds));
	[self.canvas drawRect:self.canvas.bounds];
	[NSGraphicsContext restoreGraphicsState];
	NSData *drawing = [NSData dataWithBytes:pixels.bitmapData length:pixels.bytesPerPlane];
	return [drawing isEqualToData:[NSMutableData dataWithLength:drawing.length]] ? nil : drawing;
}

- (void)testShelfTitleTracksRepeatedArrowsUntilCoversCatchUp
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:19];
	for (int step = -1; step <= 1; step += 2) {
		[self.viewer goTo:9 array:nil];
		[self waitForShelf];
		NSOperationQueue *queue = [self.viewer valueForKey:@"coverQueue"];
		queue.suspended = YES;
		@try {
			unichar key = step > 0 ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey;
			NSData *previous = nil;
			for (int n = 1; n <= 6; n++) {
				[self.viewer keyAction:[self navigationKey:key flags:0 repeating:n > 1]];
				[view advance:n == 1 ? 0.25 : 1.0 / 30];
				if (n < 3) continue;
				XCTAssertEqual(self.viewer.co_firstImagePageIndex, 9 + n * step);
				XCTAssertNil([self.viewer displayedPositionAtIndex:COShelfCenter]);
				NSData *title = [self shelfCenterDrawing];
				XCTAssertNotNil(title);
				XCTAssertFalse([title isEqualToData:previous]);
				previous = title;
			}
			[view advance:0.25];
			XCTAssertTrue([previous isEqualToData:[self shelfCenterDrawing]]);
			NSNumber *before = [self.viewer valueForKey:@"openPageLoadSequence"];
			for (int i = 0; i < 3; ++i) [self.viewer keyAction:[self navigationKey:"jkl"[i] flags:0]];
			XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], before);
		} @finally { queue.suspended = NO; }
		[self waitForShelf];
		XCTAssertEqual([self.viewer displayedPositionAtIndex:COShelfCenter].index, 9 + 6 * step);
	}
}

- (void)testShelfTitleClearsWhenTheIncomingCoverArrivesDuringMotion
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:10];
	[self.viewer goTo:3 array:nil];
	[self waitForShelf];
	NSOperationQueue *queue = [self.viewer valueForKey:@"coverQueue"];
	queue.suspended = YES;
	@try {
		[self.viewer co_performNextPage];
		[view advance:0.25];
		[self.viewer co_performNextPage];
		[view advance:1.0 / 30];
		XCTAssertNil([self shelfCenterDrawing]); // The previous cover is still in the middle.
		[self.viewer co_performNextPage];
		[view advance:1.0 / 30];
		XCTAssertTrue(view.isShelfMoving);
		XCTAssertNotNil([self shelfCenterDrawing]); // Only the trailing cover is left.
	} @finally { queue.suspended = NO; }
	[self waitForShelf];
	[view advance:1.0 / 60];
	XCTAssertTrue(view.isShelfMoving);
	XCTAssertNil([self shelfCenterDrawing]);
	XCTAssertEqual([self.viewer displayedPositionAtIndex:COShelfCenter].index, 6);
}

- (void)testShelfKeepsTheSameCoversAcrossReversalsWithNoNewReads
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:15];
	[self.viewer goTo:7 array:nil];
	[self waitForShelf];
	NSArray *initial = @[[self.viewer shelfCoverAtIndex:6], [self.viewer shelfCoverAtIndex:7], [self.viewer shelfCoverAtIndex:8]];
	NSOperationQueue *queue = [self.viewer valueForKey:@"coverQueue"];
	queue.suspended = YES;
	@try {
		for (int direction = 0; direction < 2; ++direction) {
			unichar out = direction ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey;
			unichar back = direction ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey;
			for (NSNumber *interval in @[@0.04, @0.25]) {
				for (int steps = 1; steps <= 3; ++steps) {
					for (int n = 0; n < steps * 2; ++n) {
						[self.viewer keyAction:[self navigationKey:n < steps ? out : back flags:0]];
						[view advance:interval.doubleValue];
					}
					[view advance:0.2];
					XCTAssertEqual(self.viewer.nowPage, 8);
					for (int i = 0; i < 3; ++i) XCTAssertEqual([self.viewer shelfCoverAtIndex:6+i], initial[i]);
					XCTAssertEqual([view visibleShelfIndexForSlot:COShelfLeft], 8);
					XCTAssertEqual([view visibleShelfIndexForSlot:COShelfRight], 6);
				}
			}
		}
	} @finally { queue.suspended = NO; }
	[self waitForShelf];
}

- (void)testShelfKeepsSixRecentCoversButOnlyExposesVisibleSlots
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:12];
	[self.viewer goTo:3 array:nil];
	[self waitForShelf];
	NSImage *oldest = [self.viewer shelfCoverAtIndex:2];
	for (int i = 0; i < 3; ++i) {
		[self.viewer co_performNextPage];
		[view advance:0.25];
		[self waitForShelf];
	}
	XCTAssertNil([self.viewer shelfCoverAtIndex:2]);
	XCTAssertNil([view shelfImageAtIndex:2]);
	NSOperationQueue *queue = [self.viewer valueForKey:@"coverQueue"];
	queue.suspended = YES;
	@try {
		for (int i = 0; i < 3; ++i) {
			[self.viewer prevPage];
			[view advance:0.25];
		}
		XCTAssertEqual([self.viewer shelfCoverAtIndex:2], oldest);
		[self.viewer prevPage];
		[view advance:0.25];
		XCTAssertNil([self.viewer shelfCoverAtIndex:1]);
		XCTAssertNil([self.viewer displayedPositionAtIndex:COShelfRight]);
	} @finally { queue.suspended = NO; }
	[self waitForShelf];
	// The seventh distinct cover (index 1) displaced the least recent one (7).
	XCTAssertNotNil([self.viewer shelfCoverAtIndex:1]);
	queue.suspended = YES;
	@try {
		for (int i = 0; i < 4; ++i) {
			[self.viewer co_performNextPage];
			[view advance:0.25];
		}
		XCTAssertNotNil([self.viewer shelfCoverAtIndex:5]);
		XCTAssertNotNil([self.viewer shelfCoverAtIndex:6]);
		XCTAssertNil([self.viewer shelfCoverAtIndex:7]);
		XCTAssertNil([self.viewer displayedPositionAtIndex:COShelfLeft]);
	} @finally { queue.suspended = NO; }
	[self waitForShelf];
}

// Inspect the main-thread handoff before a newly queued cover can arrive.
- (void)returnToShelf:(NSString *)shelf count:(int)count firstFrame:(void (^)(ReadingPositionViewer *))check
{
	__weak ReadingPositionViewer *viewer = self.viewer;
	self.viewer.interceptLoad = ^(NSDictionary *info) {
		viewer.interceptLoad = nil;
		[viewer openPageLoadDidFinish:info];
		check(viewer);
	};
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:shelf count:count];
	[self waitForShelf];
}

- (void)testParentRestoresTheVisibleBooksByPathAndKeepsTheirPageCounts
{
	[self enableSiblingKeys];
	NSString *shelf = [self.directory stringByAppendingPathComponent:@"Books"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:shelf withIntermediateDirectories:YES attributes:nil error:nil]);
	for (int i = 1; i <= 5; ++i) [self copyBook:[NSString stringWithFormat:@"Books/%02d.cbz", i]];
	[self open:shelf expectedPages:5];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	NSArray *covers = @[[self.viewer shelfCoverAtIndex:1], [self.viewer shelfCoverAtIndex:2], [self.viewer shelfCoverAtIndex:3]];
	[self navigate:NSCarriageReturnCharacter flags:0 path:[shelf stringByAppendingPathComponent:@"03.cbz"] count:3];
	[self copyBook:@"Books/00.cbz"];
	[self returnToShelf:shelf count:6 firstFrame:^(ReadingPositionViewer *viewer) {
		XCTAssertEqual(viewer.nowPage, 4);
		for (int i = 0; i < 3; ++i) {
			XCTAssertEqual([viewer shelfCoverAtIndex:2+i], covers[i]);
			XCTAssertEqual([viewer coverPageCountAtIndex:2+i], 3);
		}
		XCTAssertEqualObjects([viewer displayedPositionAtIndex:COShelfCenter].item.lastPathComponent, @"03.cbz");
		XCTAssertEqual(viewer.image1, covers[1]);
	}];
}

- (void)testParentReusesTheFolderRowButRejectsChangedCoversAndSamples
{
	[self enableSiblingKeys];
	NSString *shelf = [self shelfWithBooks:5];
	for (int i = 2; i <= 6; ++i) [self addImage:[NSString stringWithFormat:@"Shelf/03/%02d.png",i] width:600+i];
	[self open:shelf expectedPages:5];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	NSImage *middle = [self.viewer shelfCoverAtIndex:2];
	NSImage *unchanged = [self.viewer shelfCoverAtIndex:1];
	COFolderPreview *preview = [self.viewer folderPreviewAtIndex:2 inView:self.canvas];
	[[self.viewer valueForKeyPath:@"folderPreviews.queue"] waitUntilAllOperationsAreFinished];
	[self waitForShelf];
	XCTAssertEqual(preview.samples.count, 6U);
	NSString *child = [shelf stringByAppendingPathComponent:@"03"];
	NSString *neighbor = [shelf stringByAppendingPathComponent:@"04"];
	NSArray *neighborVersion = COFileVersion(neighbor);
	NSView *canvas = self.canvas;
	[self navigate:NSCarriageReturnCharacter flags:0 path:child count:6];
	NSData *replacement = [NSData dataWithContentsOfFile:[self addImage:@"other.png" width:944]];
	XCTAssertTrue([replacement writeToFile:[neighbor stringByAppendingPathComponent:@"01.png"] atomically:NO]);
	XCTAssertEqualObjects(COFileVersion(neighbor), neighborVersion);
	[self returnToShelf:shelf count:5 firstFrame:^(ReadingPositionViewer *viewer) {
		XCTAssertEqual([viewer shelfCoverAtIndex:1], unchanged);
		XCTAssertEqual([viewer shelfCoverAtIndex:2], middle);
		XCTAssertEqualObjects([viewer folderPreviewAtIndex:2 inView:canvas].samples, preview.samples);
		XCTAssertNil([viewer shelfCoverAtIndex:3]);
	}];
	XCTAssertEqual([self.viewer shelfCoverAtIndex:3].size.width, 944);
	[self navigate:NSCarriageReturnCharacter flags:0 path:child count:6];
	NSArray *version = COFileVersion(child);
	replacement = [NSData dataWithContentsOfFile:[self addImage:@"other.png" width:1200]];
	XCTAssertTrue([replacement writeToFile:[child stringByAppendingPathComponent:@"05.png"] atomically:NO]);
	XCTAssertEqualObjects(COFileVersion(child), version);
	[self returnToShelf:shelf count:5 firstFrame:^(ReadingPositionViewer *viewer) {
		XCTAssertEqualObjects([viewer folderPreviewAtIndex:2 inView:canvas].samples,
			[preview.samples subarrayWithRange:NSMakeRange(0, 3)]);
	}];
	[[self.viewer valueForKeyPath:@"folderPreviews.queue"] waitUntilAllOperationsAreFinished];
	[self waitForShelf];
	COFolderPreview *updated = [self.viewer folderPreviewAtIndex:2 inView:canvas];
	XCTAssertEqual(updated.samples.count, 6U);
	XCTAssertEqual(updated.samples[4].size.width, 320);
	XCTAssertEqual(updated.samples.firstObject, preview.samples.firstObject);
}

- (void)testParentRestoresTheDepartingBookSelectedDuringMotion
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:8];
	NSString *shelf = self.viewer.readingSequence.root;
	[self.viewer goTo:3 array:nil];
	[self waitForShelf];
	NSArray *covers = @[[self.viewer shelfCoverAtIndex:2], [self.viewer shelfCoverAtIndex:3], [self.viewer shelfCoverAtIndex:4]];
	[self.viewer co_performNextPage];
	[view advance:0.25];
	[self waitForShelf];
	[self.viewer co_performNextPage];
	[view advance:0.02];
	XCTAssertNil([self.viewer shelfCoverAtIndex:3]);
	XCTAssertEqual([view visibleShelfIndexForSlot:COShelfRight], 3);
	[self navigate:'l' flags:0 path:[shelf stringByAppendingPathComponent:@"04"] count:1];
	[self returnToShelf:shelf count:8 firstFrame:^(ReadingPositionViewer *viewer) {
		XCTAssertEqual(viewer.nowPage, 4);
		for (int i = 0; i < 3; ++i) XCTAssertEqual([viewer shelfCoverAtIndex:2+i], covers[i]);
	}];
}

- (void)testFolderLoopLetsTheLastCoverReachCenterBeforeLeavingAndReversalCancelsTheMove
{
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self open:a expectedPages:8];
	[self.viewer goTo:6 array:nil];
	[self waitForShelf];
	NSEvent *forward = [self navigationKey:NSLeftArrowFunctionKey flags:0];
	NSEvent *repeat = [self navigationKey:NSLeftArrowFunctionKey flags:0 repeating:YES];
	NSNumber *sequence = [self.viewer valueForKey:@"openPageLoadSequence"];
	for (int pass = 0; pass < 2; ++pass) {
		[self.viewer keyAction:forward];
		[view advance:0.04];
		XCTAssertLessThan(view.shelfCenter, 7);
		for (int i = 0; i < 3; ++i) [self.viewer keyAction:repeat];
		XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], sequence);
		if (!pass) {
			[self.viewer keyAction:[self navigationKey:NSRightArrowFunctionKey flags:0]];
			[view advance:0.25];
			[self assertCenteredShelfIndex:6];
			XCTAssertFalse(self.viewer.isOpeningBook);
		}
	}
	[self loadBook:^{
		[view advance:0.25];
		XCTAssertEqual([view visibleShelfIndexForSlot:COShelfCenter], 7);
	} expectedPages:8];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	[self assertCenteredShelfIndex:0];
	[self.viewer keyAction:repeat];
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testFolderLoopWaitsForTheLastCoverWhenTheDriveIsSlow
{
	[self.preferences setInteger:1 forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self open:a expectedPages:8];
	[self.viewer goTo:6 array:nil];
	[self waitForShelf];
	NSOperationQueue *queue = [self.viewer valueForKey:@"coverQueue"];
	NSNumber *sequence = [self.viewer valueForKey:@"openPageLoadSequence"];
	queue.suspended = YES;
	@try {
		[self.viewer co_performNextPage];
		[self.viewer co_performNextPage];
		[view advance:0.25];
		XCTAssertNil([self.viewer displayedPositionAtIndex:COShelfCenter]);
		XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], sequence);
	} @finally {
		queue.suspended = NO;
	}
	[self loadBook:^{ [queue waitUntilAllOperationsAreFinished]; } expectedPages:8];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	[self assertCenteredShelfIndex:0];
}

- (void)testShelfMotionSkipsJumpsWrapAndReducedMotion
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:2];
	[self.viewer setValue:@0 forKey:@"loopCheck"];
	[self waitForShelf];
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:NSEventModifierFlagOption]];
	XCTAssertEqual(view.shelfCenter, 1);
	[self.viewer co_performNextPage];
	XCTAssertEqual(view.shelfCenter, 0);
	[self.viewer prevPage];
	XCTAssertEqual(view.shelfCenter, 1);
	[self.viewer prevPage];
	[view advance:0.04];
	XCTAssertTrue(view.shelfCenter > 0 && view.shelfCenter < 1);
	[self.viewer goTo:1 array:nil];
	XCTAssertEqual(view.shelfCenter, 1);
	view.reduceMotion = YES;
	[self.viewer prevPage];
	XCTAssertEqual(view.shelfCenter, 0);
	view.reduceMotion = NO;
	[self.viewer co_performNextPage];
	[view advance:0.04];
	[self.viewer changeReaderMode:1];
	XCTAssertEqual(view.shelfCenter, 1);
}

- (void)testShelfClickTracksTheCoverPressedDuringTheSlide
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:6];
	[self.viewer setValue:[PreferenceController defaultMouseArray] forKey:@"mouseArray"];
	for (int index = 1; index <= 3; index++) {
		[self.viewer goTo:2 array:nil];
		[self waitForShelf];
		[self.viewer co_performNextPage];
		[view advance:0.015];
		NSRect book = [view shelfRectAtIndex:index];
		NSPoint point = NSMakePoint(NSMidX(book), NSMidY(book));
		XCTAssertTrue(NSPointInRect(point, view.bounds));
		[view mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:point modifierFlags:0
			timestamp:0.1 windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:1]];
		[view advance:0.24];
		[view mouseUp:[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:point modifierFlags:0
			timestamp:0.34 windowNumber:0 context:nil eventNumber:0 clickCount:1 pressure:0]];
		XCTAssertEqual(self.viewer.nowPage, index + 1);
	}
}

- (void)testShelfPositionKeysFollowTheVisibleCoversInBothDirections
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:6];
	NSString *path = [self.viewer valueForKey:@"currentBookPath"];
	for (int mode = 0; mode <= 1; mode++) {
		for (int i = 0; i < 3; i++) {
			[self.viewer changeReaderMode:mode];
			[self.viewer goTo:2 array:nil];
			[self waitForShelf];
			[self.viewer co_performNextPage];
			[view advance:0.03];
			XCTAssertTrue(view.isShelfMoving);
			XCTAssertEqual(self.viewer.nowPage, 4);
			int visible = mode ? 2 + i : 4 - i;
			NSString *book = [path stringByAppendingPathComponent:[NSString stringWithFormat:@"%02d", visible]];
			[self navigate:"jkl"[i] flags:0 path:book count:1];
			[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:6];
			XCTAssertEqual(self.viewer.nowPage, visible);
			XCTAssertEqual(view.shelfCenter, visible - 1);
		}
	}
}

- (void)assertSide:(COShelfSlot)slot displaysIndex:(int)index
{
	COReadingPosition *position = [self.viewer positionAtIndex:index];
	self.viewer.trashTarget = nil;
	self.viewer.finderTarget = nil;
	[self.viewer setValue:@(-1) forKey:@"originalPageIndex"];
	if (slot == COShelfRight) {
		[self.viewer.displayActions performAction:15 repeating:NO];
		[self.viewer.displayActions performAction:22 repeating:NO];
		[self.viewer.displayActions performAction:43 repeating:NO];
	} else {
		[self.viewer.displayActions performAction:16 repeating:NO];
		[self.viewer.displayActions performAction:23 repeating:NO];
		[self.viewer.displayActions performAction:44 repeating:NO];
	}
	XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], @(index));
	XCTAssertEqualObjects(self.viewer.trashTarget, position.originalPath);
	XCTAssertEqualObjects(self.viewer.finderTarget, position.originalPath);
}

- (void)testSlideFileActionsFollowThePresentedCoverThenTheSettledCover
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:18];
	[self.viewer goTo:15 array:nil];
	[self waitForShelf];
	[self.viewer prevPage];
	[self.viewer prevPage];
	[view advance:0.002];
	XCTAssertEqual(self.viewer.nowPage, 14);
	[self assertSide:COShelfRight displaysIndex:14];
	[view advance:0.20];
	[self waitForShelf];
	[self assertSide:COShelfRight displaysIndex:12];
}

- (void)testShelfRightKeyAfterRepeatedStepsOpensVisibleFolder15InsteadOfDestination13
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:18];
	NSString *path = [self.viewer valueForKey:@"currentBookPath"];
	[self.viewer goTo:15 array:nil];
	[self waitForShelf];
	[self.viewer prevPage];
	[self.viewer prevPage];
	[view advance:0.002];
	XCTAssertEqual([self.viewer shelfIndexForSlot:COShelfRight] + 1, 13);
	NSPoint right = NSMakePoint(0.81 * NSWidth(view.bounds), 0.527 * NSHeight(view.bounds));
	XCTAssertTrue(NSPointInRect(right, [view shelfRectAtIndex:14]));
	[self navigate:'l' flags:0 path:[path stringByAppendingPathComponent:@"15"] count:1];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:18];
	XCTAssertEqual(self.viewer.nowPage, 15);
}

- (void)testShelfPositionKeysIgnoreGapsAndDoNotQueueAnOpenForAnUnloadedCover
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:6];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	NSOperationQueue *queue = [self.viewer valueForKey:@"coverQueue"];
	NSNumber *before = [self.viewer valueForKey:@"openPageLoadSequence"];
	queue.suspended = YES;
	@try {
		[self.viewer prevPage];
		[view advance:0.12];
		// Halfway across, all three slot centers fall between covers.
		[self assertSide:COShelfRight displaysIndex:-1];
		[self assertSide:COShelfLeft displaysIndex:-1];
		for (int i = 0; i < 3; i++) [self.viewer keyAction:[self navigationKey:"jkl"[i] flags:0]];
		XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], before);
		[view advance:0.08];
		XCTAssertTrue(view.isShelfMoving);
		XCTAssertNil([self.viewer shelfCoverAtIndex:0]);
		[self assertSide:COShelfRight displaysIndex:-1];
		[self.viewer keyAction:[self navigationKey:'l' flags:0]];
		XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], before);
	} @finally {
		queue.suspended = NO;
	}
	[self waitForShelf];
	[view advance:0.01];
	XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], before);
	NSString *path = [self.viewer valueForKey:@"currentBookPath"];
	[self navigate:'l' flags:0 path:[path stringByAppendingPathComponent:@"01"] count:1];
}

- (void)testShelfPositionKeyCanStillOpenTheCoverLeavingTheLastSlot
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:4];
	NSString *path = [self.viewer valueForKey:@"currentBookPath"];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	[self.viewer prevPage];
	[view advance:0.02];
	XCTAssertEqual([self.viewer shelfIndexForSlot:COShelfRight], -1);
	[self navigate:'l' flags:0 path:[path stringByAppendingPathComponent:@"01"] count:1];
}

- (void)testReturnWhileSlidingOpensTheIncomingBookAndRestoresIt
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:6];
	NSString *shelf = [self.viewer valueForKey:@"currentBookPath"];
	[self.viewer goTo:2 array:nil];
	[self waitForShelf];
	[self.viewer co_performNextPage];
	[view advance:0.015];
	XCTAssertLessThan(view.shelfCenter, 2.5);
	[self navigate:NSCarriageReturnCharacter flags:0 path:[shelf stringByAppendingPathComponent:@"04"] count:1];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:shelf count:6];
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertEqual(view.shelfCenter, 3);
}

- (void)testShelfHasOnePositionAndEmptyEndsInEveryReadingMode
{
	[self enableSiblingKeys];
	[self.viewer setValue:@3 forKey:@"loopCheck"];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	for (int count = 1; count <= 5; count++) {
		NSString *path = [self shelfWithBooks:count];
		for (int mode = 0; mode < 4; mode++) {
			[self.preferences setInteger:mode forKey:@"ReadMode"];
			[self open:path expectedPages:count];
			XCTAssertTrue(self.viewer.isBookShelf);
			XCTAssertEqual(self.viewer.readMode, mode);
			BOOL ltr = mode & 1;
			for (int i = 0; i < count; i++) {
				[self.viewer goTo:i array:nil];
				XCTAssertEqual(self.viewer.nowPage, i + 1);
				XCTAssertEqualWithAccuracy(self.viewer.nowPar, (double)(i + 1) / count, 0.00001);
				XCTAssertFalse(self.viewer.hasSecondImage);
				XCTAssertEqual([self.viewer shelfIndexForSlot:COShelfCenter], i);
				XCTAssertEqual([self.viewer shelfIndexForSlot:ltr ? COShelfLeft : COShelfRight], i - 1);
				XCTAssertEqual([self.viewer shelfIndexForSlot:ltr ? COShelfRight : COShelfLeft], i + 1 < count ? i + 1 : -1);
				XCTAssertEqualObjects([[self.viewer archivePathForDisplayedImageAtIndex:0] lastPathComponent],
					([NSString stringWithFormat:@"%02d", i + 1]));
				[self.viewer keyAction:[self navigationKey:ltr ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey flags:0]];
				XCTAssertEqual(self.viewer.nowPage, MIN(i + 2, count));
				[self.viewer goTo:i array:nil];
				[self.viewer keyAction:[self navigationKey:ltr ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey flags:0]];
				XCTAssertEqual(self.viewer.nowPage, MAX(i, 1));
			}
			[self.viewer goToLast];
			XCTAssertEqual(self.viewer.nowPage, count);
		}
	}
}

- (void)testShelfPreviewsCannotReplaceNewerSelectionAndMirrorWithDirection
{
	[self enableSiblingKeys];
	[self open:[self shelfWithBooks:12] expectedPages:12];
	for (NSNumber *index in @[@10, @0, @8, @3, @5]) [self.viewer goTo:index.intValue array:nil];
	[self waitForShelf];
	XCTAssertEqual(self.viewer.nowPage, 6);
	XCTAssertEqual([self.viewer shelfCoverAtIndex:5].size.width, 606);
	XCTAssertEqual([self.viewer shelfCoverAtIndex:6].size.width, 607);
	XCTAssertEqual([self.viewer shelfCoverAtIndex:4].size.width, 605);
	XCTAssertNil([self.viewer shelfCoverAtIndex:3]);
	NSRect center = [self.canvas shelfRectForSlot:COShelfCenter];
	NSRect left = [self.canvas shelfRectForSlot:COShelfLeft];
	NSRect right = [self.canvas shelfRectForSlot:COShelfRight];
	XCTAssertEqualWithAccuracy(NSMidX(center), NSMidX(self.canvas.bounds), 1);
	XCTAssertLessThan(NSMaxX(left), NSMinX(center));
	XCTAssertGreaterThan(NSMinX(right), NSMaxX(center));
	XCTAssertEqualWithAccuracy(NSHeight(left) / NSHeight(center), 0.685, 0.01);
	[self.viewer keyAction:[self navigationKey:'r' flags:0]];
	XCTAssertEqual([self.viewer shelfIndexForSlot:COShelfLeft], 4);
	XCTAssertEqual([self.viewer shelfIndexForSlot:COShelfRight], 6);
	[self.viewer goToFirst];
	[self waitForShelf];
	XCTAssertTrue(NSIsEmptyRect([self.canvas shelfRectForSlot:COShelfLeft]));
	XCTAssertEqualWithAccuracy(NSMidX([self.canvas shelfRectForSlot:COShelfCenter]), NSMidX(center), 1);
}

- (void)testPositionKeysOpenTheVisibleShelfSlotAndReturnToThatExactBook
{
	[self enableSiblingKeys];
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	NSString *path = [self shelfWithBooks:7];
	[self open:path expectedPages:7];
	for (int direction = 0; direction < 2; direction++) {
		[self.viewer changeReaderMode:direction];
		for (int i = 0; i < 5; i++) {
			[self.viewer goTo:3 array:nil];
			[self waitForShelf];
			int index = 3 + (direction ? i - 2 : 2 - i);
			NSString *book = [path stringByAppendingPathComponent:[NSString stringWithFormat:@"%02d", index + 1]];
			[self navigate:"hjkl;"[i] flags:0 path:book count:1];
			[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:7];
			XCTAssertEqual(self.viewer.nowPage, index + 1);
		}
	}
}

- (void)testPositionKeysRespectEmptySlotsBindingsPageEntryAndRepeat
{
	[self enableSiblingKeys];
	[self open:[self shelfWithBooks:3]];
	[self waitForShelf];
	NSNumber *before = [self.viewer valueForKey:@"openPageLoadSequence"];
	XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:COShelfRight], 0);
	[self.viewer keyAction:[self navigationKey:'l' flags:0]];
	[self.viewer keyAction:[self navigationKey:'j' flags:NSEventModifierFlagShift]];
	[self.viewer keyAction:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
		timestamp:0 windowNumber:0 context:nil characters:@"j" charactersIgnoringModifiers:@"j" isARepeat:YES keyCode:kVK_ANSI_J]];
	AccessoryView *overlay = [[AccessoryView alloc] initWithFrame:self.canvas.frame];
	[self.canvas setValue:overlay forKey:@"accessoryView"];
	[self.canvas beginPageEntry];
	[self.viewer keyAction:[self navigationKey:'k' flags:0]];
	XCTAssertTrue(self.canvas.pageMover);
	[self.canvas cancelPageEntry];
	[self.viewer setValue:@[@{@"key":@"j", @"modifier":@0, @"action":@0}] forKey:@"keyArray"];
	XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:COShelfLeft], 0);
	[self.viewer keyAction:[self navigationKey:'j' flags:0]];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], before);
}

- (void)testPositionKeysOnAMixedShelfOpenTheSameSlotsInBothDirections
{
	[self enableSiblingKeys];
	NSString *photo = [self addImage:@"0.png" width:600];
	for (int direction = 0; direction < 2; direction++) {
		[self open:self.directory];
		[self.viewer changeReaderMode:direction];
		[self.viewer goTo:1 array:nil];
		[self waitForShelf];
		[self.viewer co_performSwitchSingle];
		XCTAssertFalse(self.viewer.hasSecondImage);
		XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:COShelfCenter], 'k');
		XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:COShelfLeft], 'j');
		XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:COShelfRight], 'l');
		[self navigate:direction ? 'j' : 'l' flags:0 path:self.directory count:1];
		XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
		XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
		XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:0], 0);
		[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:3];
		XCTAssertEqual(self.viewer.nowPage, 1);
		[self waitForShelf];
		[self navigate:direction ? 'l' : 'j' flags:0 path:self.book count:3];
	}
}

- (void)clickAt:(NSPoint)point count:(NSInteger)count
{
	NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:point modifierFlags:0
		timestamp:count * 0.1 windowNumber:0 context:nil eventNumber:0 clickCount:count pressure:1];
	NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:point modifierFlags:0
		timestamp:down.timestamp + 0.05 windowNumber:0 context:nil eventNumber:0 clickCount:count pressure:0];
	[self.canvas mouseDown:down];
	[self.canvas mouseUp:up];
}

- (void)testShelfClickSelectsAndDoubleClickOpensFirstTarget
{
	[self enableSiblingKeys];
	[self.viewer setValue:[PreferenceController defaultMouseArray] forKey:@"mouseArray"];
	NSString *path = [self shelfWithBooks:5];
	for (int mode = 0; mode <= 1; ++mode) {
		[self.preferences setInteger:mode forKey:@"ReadMode"];
		[self open:path expectedPages:5];
		[self.viewer goTo:2 array:nil];
		[self waitForShelf];
		NSRect center = [self.canvas shelfRectForSlot:COShelfCenter];
		[self clickAt:NSMakePoint(NSMidX(center), NSMidY(center)) count:1];
		XCTAssertEqual(self.viewer.nowPage, 3);
		NSRect side = [self.canvas shelfRectForSlot:mode ? COShelfRight : COShelfLeft];
		NSPoint hit = NSMakePoint(NSMidX(side), NSMidY(side));
		[self clickAt:hit count:1];
		XCTAssertEqual(self.viewer.nowPage, 4);
		[self waitForShelf];
		[self loadBook:^{ [self clickAt:hit count:2]; } expectedPages:1];
		XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], [path stringByAppendingPathComponent:@"04"]);
		[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:path count:5];
		XCTAssertEqual(self.viewer.nowPage, 4);
	}
}

- (void)testMixedShelfHitTestingMatchesAllThreeSlotsInBothDirections
{
	NSString *photo = [self addImage:@"Z.png" width:600];
	[self open:self.directory];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	for (int direction = 0; direction <= 1; ++direction) {
		[self.viewer changeReaderMode:direction];
		[self waitForShelf];
		for (int slot = COShelfCenter; slot <= COShelfRight; ++slot) {
			NSRect rect = [self.canvas shelfRectForSlot:slot];
			int hit = [self.canvas displayedImageIndexAtWindowPoint:NSMakePoint(NSMidX(rect), NSMidY(rect))];
			XCTAssertEqual(hit, slot);
			NSString *expected = slot == COShelfCenter ? self.other : (slot == COShelfLeft) == direction ? self.book : photo;
			XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:hit].item, expected);
			XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:hit], "kjl"[slot]);
		}
	}
}

- (void)testShelfFileActionsNeverSubstituteCenterForEmptySides
{
	[self open:[self shelfWithBooks:3]];
	for (int direction = 0; direction <= 1; ++direction) {
		[self.viewer changeReaderMode:direction];
		[self.viewer goTo:1 array:nil];
		[self waitForShelf];
		[self.viewer.displayActions performAction:44 repeating:NO];
		XCTAssertEqualObjects(self.viewer.trashTarget.lastPathComponent, direction ? @"01" : @"03");
		[self.viewer.displayActions performAction:43 repeating:NO];
		XCTAssertEqualObjects(self.viewer.trashTarget.lastPathComponent, direction ? @"03" : @"01");
		[self.viewer.displayActions performAction:16 repeating:NO];
		XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], direction ? @0 : @2);
		[self.viewer.displayActions performAction:15 repeating:NO];
		XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], direction ? @2 : @0);
		self.viewer.trashTarget = nil;
		[self.viewer goToFirst];
		if (direction) [self.viewer.displayActions performAction:44 repeating:NO]; else [self.viewer.displayActions performAction:43 repeating:NO];
		XCTAssertNil(self.viewer.trashTarget);
		[self.viewer goToLast];
		if (direction) [self.viewer.displayActions performAction:43 repeating:NO]; else [self.viewer.displayActions performAction:44 repeating:NO];
		XCTAssertNil(self.viewer.trashTarget);
	}
}

- (void)testOriginalSizeMovesFromTheSideCoverAtBothEnds
{
	[self open:[self shelfWithBooks:3]];
	for (NSNumber *loop in @[@0, @3]) {
		[self.viewer setValue:loop forKey:@"loopCheck"];
		[self.viewer goTo:1 array:nil];
		[self waitForShelf];
		[self.viewer displayOriginalPageAtIndex:2];
		[self.viewer nextOriginal];
		XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], loop.intValue ? @2 : @0);
		XCTAssertEqual(self.viewer.nowPage, loop.intValue ? 2 : 1);
		[self.viewer goTo:1 array:nil];
		[self waitForShelf];
		[self.viewer displayOriginalPageAtIndex:0];
		[self.viewer prevOriginal];
		XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], loop.intValue ? @0 : @2);
		XCTAssertEqual(self.viewer.nowPage, loop.intValue ? 2 : 3);
	}
}

- (void)testLeftHandKeysOpenAndReturnToTheSameBookAcrossDisplayModes
{
	[self enableSiblingKeys];
	[self.viewer setValue:[PreferenceController defaultKeyArrayMode2] forKey:@"keyArrayMode2"];
	[self.viewer setValue:[PreferenceController defaultKeyArrayMode3] forKey:@"keyArrayMode3"];
	[self open:self.directory expectedPages:2];
	[self.viewer keyAction:[self navigationKey:'a' flags:0]];
	[self waitForShelf];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self navigate:'e' flags:0 path:self.other count:3];
	for (NSNumber *expected in @[@1,@3,@2,@0,@1]) {
		[self.viewer keyAction:[self navigationKey:'v' flags:0]];
		[self.viewer keyAction:[self navigationKey:'v' flags:0 repeating:YES]];
		XCTAssertEqualObjects([self.viewer valueForKey:@"fitScreenMode"], expected);
		XCTAssertEqualObjects([self.canvas valueForKey:@"fitScreenMode"], expected);
	}
	[self navigate:'q' flags:0 path:self.directory count:2];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer keyAction:[self navigationKey:'v' flags:0]];
	XCTAssertEqualObjects([self.viewer valueForKey:@"fitScreenMode"], @0);
	[self navigate:'e' flags:0 path:self.other count:3];
	XCTAssertEqualObjects([self.viewer valueForKey:@"fitScreenMode"], @1);
}

- (void)testBookmarksAndSwitchbackUseIndependentLetterFamilies
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer keyAction:[self navigationKey:'b' flags:NSEventModifierFlagOption]];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer keyAction:[self navigationKey:'c' flags:NSEventModifierFlagOption]];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self.viewer keyAction:[self navigationKey:'b' flags:NSEventModifierFlagOption]];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self.viewer keyAction:[self navigationKey:'B' flags:NSEventModifierFlagShift]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer keyAction:[self navigationKey:'b' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.viewer keyAction:[self navigationKey:'b' flags:NSEventModifierFlagOption]];
	XCTAssertFalse([self.viewer isBookmarkedPage:3]);
	[self.viewer keyAction:[self navigationKey:'c' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer keyAction:[self navigationKey:'c' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testShelfTemporarilyFitsThenRestoresTheReaderZoom
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer noScale:nil];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:2];
	XCTAssertEqualObjects([self.viewer valueForKey:@"fitScreenMode"], @0);
	[self.viewer fitToScreenWidth:nil];
	XCTAssertEqualObjects([self.viewer valueForKey:@"fitScreenMode"], @0);
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	XCTAssertEqualObjects([self.viewer valueForKey:@"fitScreenMode"], @2);
	XCTAssertEqualObjects([self.canvas valueForKey:@"fitScreenMode"], @2);
}

- (void)testShelfMissingBookDoesNotOpenItsNeighborOrChangeTheSelection
{
	NSString *path = [self shelfWithBooks:3];
	[self open:path];
	[self waitForShelf];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:[path stringByAppendingPathComponent:@"02"] error:nil]);
	XCTAssertFalse([self.viewer.readerActions openReaderPosition:[self.viewer positionAtIndex:1]]);
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], path);
}

- (void)testShelfIgnoresPairEditingAndOnlyAdvancesOneBook
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	[self open:[self shelfWithBooks:12] expectedPages:12];
	[self.viewer goTo:5 array:nil];
	[self rememberHere];
	XCTAssertTrue(NSEqualRanges(self.rememberedRange, NSMakeRange(5, 1)));
	for (int i = 0; i < 2; i++) {
		[self.viewer keyAction:[self navigationKey:'R' flags:NSEventModifierFlagShift]];
		[self.viewer switchBindWithPage:6];
		[self.viewer switchSingleWithPage:6];
		XCTAssertFalse(self.viewer.hasSecondImage);
		XCTAssertEqualObjects([self.viewer valueForKey:@"marksArray"], @[]);
		[self.viewer keyAction:[self navigationKey:' ' flags:0]];
		XCTAssertEqual(self.viewer.nowPage, 7);
		[self.viewer prevPage];
		XCTAssertEqual(self.viewer.nowPage, 6);
		[self.viewer keyAction:[self navigationKey:'r' flags:0]];
	}
	[self.viewer goToLast];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 6);
	[self.viewer goToPar:0.0];
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer keyAction:[self navigationKey:'\t' flags:0]];
	XCTAssertEqual(self.viewer.nowPage, 11);
	[self.viewer co_performHalfNext];
	XCTAssertEqual(self.viewer.nowPage, 12);
}

- (void)testShelfThumbnailSpreadsStaySingleAndOpenTheVisibleBook
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *path = [self shelfWithBooks:12];
	for (NSNumber *command in @[@NO, @YES]) {
		[self open:path expectedPages:12];
		[self.viewer goTo:5 array:nil];
		ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
		[thumb.grid renewRows:2 columns:3];
		[thumb setPageKey:[PreferenceController defaultKeyArray]];
		[self.viewer setValue:thumb forKey:@"thumController"];
		thumb.filled = [self expectationWithDescription:@"First six covers"];
		[thumb setImageCells:NO];
		[self waitForExpectationsWithTimeout:5 handler:nil];
		XCTAssertEqualObjects(thumb.status.stringValue, @"1-6/12");
		XCTAssertEqual(thumb.grid.selectedShelfPage, 6);
		for (NSButtonCell *cell in thumb.grid.cells) XCTAssertFalse([cell.representedObject containsString:@" | "]);
		thumb.filled = [self expectationWithDescription:@"Last six covers"];
		[thumb action:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
		[self waitForExpectationsWithTimeout:5 handler:nil];
		thumb.filled = nil;
		XCTAssertEqualObjects(thumb.status.stringValue, @"7-12/12");
		XCTAssertEqual(thumb.grid.selectedShelfPage, 7);
		XCTAssertEqualObjects([[thumb.grid cellAtRow:0 column:2] alternateTitle], @"6");
		XCTAssertEqual(self.viewer.nowPage, 6);
		[self explore:thumb action:^{
			[thumb action:[self navigationKey:command.boolValue ? NSDownArrowFunctionKey : NSCarriageReturnCharacter
				flags:command.boolValue ? NSEventModifierFlagCommand : 0]];
		} count:1];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, [path stringByAppendingPathComponent:@"07"]);
		XCTAssertTrue(self.viewer.isBookShelf);
		XCTAssertEqualObjects(thumb.selectedOpenPosition.sequence.root.lastPathComponent, @"07");
		[self explore:thumb action:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand]]; } count:12];
		XCTAssertTrue(thumb.isVisible);
		XCTAssertEqual(self.viewer.nowPage, 6);
		XCTAssertEqual(thumb.grid.selectedShelfPage, 7);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (NSImage *)solidThumbnailWithWidth:(CGFloat)width
{
	return [NSImage imageWithSize:NSMakeSize(width, 100) flipped:NO drawingHandler:^BOOL(NSRect rect) {
		[NSColor.redColor setFill];
		NSRectFill(rect);
		return YES;
	}];
}

// Separate the red artwork from the neutral label in the actual flipped
// cell. This also checks that clicks and bookmarks use the painted bounds.
- (NSRect)labelInThumbnailCell:(COThumbnailCell *)cell matrix:(ThumbnailMatrix *)matrix
{
	NSRect frame = NSMakeRect(0, 0, 100, 100);
	NSImage *render = [NSImage imageWithSize:frame.size flipped:YES drawingHandler:^BOOL(NSRect rect) {
		[cell drawWithFrame:rect inView:matrix];
		return YES;
	}];
	NSBitmapImageRep *pixels = [self bitmapForImage:render];
	NSRect artwork = NSZeroRect, label = NSZeroRect;
	for (int y = 0; y < 100; y++) {
		for (int x = 0; x < 100; x++) {
			NSColor *pixel = [pixels colorAtX:x y:y];
			if (pixel.alphaComponent < 0.35) continue;
			NSRect point = NSMakeRect(x, y, 1, 1);
			if (pixel.greenComponent > 0.4) label = NSUnionRect(label, point);
			else artwork = NSUnionRect(artwork, point);
		}
	}
	XCTAssertTrue(NSEqualRects(artwork, [cell imageRectForBounds:frame]), @"%@", NSStringFromRect(artwork));
	return label;
}

- (void)testSectionNameIsDrawnBesideTheKeyBelowEachCenteredPhoto
{
	ThumbnailMatrix *grid = [[ThumbnailMatrix alloc] initWithFrame:NSMakeRect(0, 0, 202, 100)
		mode:NSRadioModeMatrix prototype:[COThumbnailCell new] numberOfRows:1 numberOfColumns:2];
	NSRect frame = NSMakeRect(0, 0, 100, 100);
	COThumbnailCell *right = [grid cellAtRow:0 column:1];
	COThumbnailCell *left = [grid cellAtRow:0 column:0];
	for (COThumbnailCell *cell in @[right, left]) {
		cell.imagePosition = NSImageOnly;
		cell.title = @"";
		cell.alternateTitle = cell == right ? @"0" : @"1";
		cell.image = [self solidThumbnailWithWidth:cell == right ? 250 : 60];
	}
	left.title = @"";
	XCTAssertTrue(NSIsEmptyRect([self labelInThumbnailCell:left matrix:grid]));
	right.title = @"海辺";
	NSRect initial = [self labelInThumbnailCell:right matrix:grid];
	left.title = right.title;
	XCTAssertTrue(NSEqualRects(initial, [self labelInThumbnailCell:right matrix:grid]));
	for (COThumbnailCell *cell in @[right, left]) {
		cell.positionKey = 'j';
		NSRect label = [self labelInThumbnailCell:cell matrix:grid];
		NSRect photo = [cell imageRectForBounds:frame];
		XCTAssertFalse(NSIsEmptyRect(label));
		XCTAssertEqualWithAccuracy(NSMidX(label), NSMidX(photo), 2);
		XCTAssertEqualWithAccuracy(NSMidY(photo), NSMidY(frame), 0.5);
		XCTAssertGreaterThan(NSMinY(label), NSMaxY(photo));
		XCTAssertLessThan(NSMinY(label) - NSMaxY(photo), NSMaxY(frame) - NSMaxY(label) + 3);
		XCTAssertLessThanOrEqual(NSHeight(label), 19);
		XCTAssertGreaterThan(NSWidth(label), NSWidth(initial));
		cell.positionKey = 0;
	}
}

- (void)testFolderPreviewStaysCenteredWithItsCaptionBelowAsSamplesArrive
{
	ThumbnailMatrix *grid = [[ThumbnailMatrix alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)
		mode:NSRadioModeMatrix prototype:[COThumbnailCell new] numberOfRows:1 numberOfColumns:1];
	COThumbnailCell *cell = [grid cellAtRow:0 column:0];
	cell.imagePosition = NSImageOnly;
	cell.alternateTitle = @"0";
	cell.title = @"海辺";
	cell.positionKey = 'k';
	NSImage *tall = [self solidThumbnailWithWidth:60], *wide = [self solidThumbnailWithWidth:180];
	cell.image = tall;
	NSArray *samples = @[wide, wide, wide, tall, wide, tall];
	NSRect frame = NSMakeRect(0, 0, 100, 100);
	CGFloat initialGap = -1;
	for (NSInteger n = 0; n <= samples.count; n++) {
		cell.folderPreview = [[COFolderPreview alloc] initWithSamples:[samples subarrayWithRange:NSMakeRange(0, n)]];
		for (NSNumber *ltr in @[@NO, @YES]) {
			cell.readFromLeft = ltr.boolValue;
			NSRect label = [self labelInThumbnailCell:cell matrix:grid];
			NSRect tiles = [cell imageRectForBounds:frame];
			XCTAssertFalse(NSIsEmptyRect(label));
			XCTAssertEqualWithAccuracy(NSMidX(tiles), NSMidX(frame), 0.5);
			XCTAssertEqualWithAccuracy(NSMidY(tiles), NSMidY(frame), 0.5);
			CGFloat gap = NSMinY(label) - NSMaxY(tiles);
			if (initialGap < 0) initialGap = gap;
			XCTAssertGreaterThan(gap, 0);
			XCTAssertEqual(gap, initialGap);
			XCTAssertLessThan(gap, NSMaxY(frame) - NSMaxY(label));
		}
	}
}

- (void)testPartialFolderRowsStayCenteredInBothReadingDirections
{
	NSImage *tall = [self solidThumbnailWithWidth:55], *wide = [self solidThumbnailWithWidth:190];
	NSRect frame = NSMakeRect(123, 45, 300, 200);
	for (NSArray *samples in @[@[tall, wide, tall, wide], @[wide, wide, wide, tall, wide]]) {
		COFolderPreview *folder = [[COFolderPreview alloc] initWithSamples:samples];
		for (NSNumber *flipped in @[@YES, @NO]) {
			for (NSNumber *ltr in @[@YES, @NO]) {
				COFolderPreviewLayout layout = [folder thumbnailLayoutInRect:frame fallback:tall
					readFromLeft:ltr.boolValue flipped:flipped.boolValue];
				XCTAssertTrue(NSContainsRect(frame, layout.bounds));
				XCTAssertEqual(NSMidX(layout.tiles[0]) < NSMidX(layout.tiles[1]), ltr.boolValue);
				NSRect last = NSZeroRect;
				for (NSInteger i = 3; i < samples.count; i++) {
					NSRect tile = layout.tiles[i];
					XCTAssertEqualWithAccuracy(NSMidY(tile), NSMidY(layout.tiles[3]), 0.5);
					XCTAssertEqual(NSMidY(tile) > NSMidY(layout.tiles[0]), flipped.boolValue);
					last = NSUnionRect(last, tile);
				}
				XCTAssertEqualWithAccuracy(NSMidX(last), NSMidX(frame), 0.5);
				XCTAssertEqualWithAccuracy(NSMidY(layout.bounds), NSMidY(frame), 0.5);
				XCTAssertEqualWithAccuracy(NSMidY(layout.tiles[0]), NSMidY(layout.tiles[1]), 0.5);
			}
		}
	}
}

- (void)testDenseRowsKeepPhotosAndFolderPreviewsOnTheSameVerticalCenter
{
	COThumbnailCell *cell = [COThumbnailCell new];
	cell.imagePosition = NSImageOnly;
	cell.image = [self solidThumbnailWithWidth:60];
	cell.alternateTitle = @"0";
	cell.positionKey = 'h';
	NSImage *wide = [self solidThumbnailWithWidth:190];
	COFolderPreview *preview = [[COFolderPreview alloc] initWithSamples:@[wide, cell.image, wide]];
	for (NSNumber *height in @[@26, @34, @48, @51, @54, @75, @100, @160]) {
		NSRect frame = NSMakeRect(71, 31, 96, height.doubleValue);
		for (int variant = 0; variant < 3; ++variant) {
			cell.title = variant ? @"海辺" : @"";
			cell.folderPreview = variant ? preview : nil;
			cell.pairedImage = variant == 2 ? wide : nil;
			NSRect image = [cell imageRectForBounds:frame];
			XCTAssertTrue(NSContainsRect(frame, image));
			XCTAssertEqualWithAccuracy(NSMidY(image), NSMidY(frame), 0.5);
		}
	}
}

- (void)testThumbnailHintsReserveSpaceAndEmptySlotsHaveNoHitTarget
{
	COThumbnailCell *cell = [COThumbnailCell new];
	cell.imagePosition = NSImageOnly;
	XCTAssertFalse(cell.hasPage);
	cell.image = [[NSImage alloc] initWithSize:NSMakeSize(600, 900)];
	cell.title = @"1";
	NSRect frame = NSMakeRect(0, 0, 320, 240);
	XCTAssertTrue(NSIsEmptyRect([cell imageRectForBounds:frame]));
	cell.alternateTitle = @"0";
	XCTAssertTrue(cell.hasPage);
	cell.positionKey = 'i';
	NSRect cover = [cell imageRectForBounds:frame];
	XCTAssertFalse(NSIsEmptyRect(cover));
	XCTAssertGreaterThan(NSMaxY(frame) - NSMaxY(cover), 24);
	NSRect shortRow = NSMakeRect(0, 0, 72, 26);
	XCTAssertLessThan(NSMaxX([cell imageRectForBounds:shortRow]), 36);
	cell.title = @"";
	XCTAssertEqual(NSHeight([cell imageRectForBounds:frame]), NSHeight(cover));
	cell.alternateTitle = @"";
	XCTAssertFalse(cell.hasPage);
	XCTAssertTrue(NSIsEmptyRect([cell imageRectForBounds:frame]));
}

- (void)testPhysicalPositionsTranslateAcrossKeyboardsAndYieldToCommands
{
	[self enableSiblingKeys];
	[self open:[self shelfWithBooks:12] expectedPages:12];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:3 columns:4];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	thumb.filled = nil;
	NSArray *positions = [thumb.grid.cells valueForKey:@"position"];
	for (NSArray *example in @[
		@[@"ABC", @(gestaltThirdPartyJISKbd), @"yuiohjklnm,."],
		@[@"German", @(gestaltThirdPartyISOKbd), @"-uiohjklnm,."],
		@[@"Dvorak", @(gestaltThirdPartyANSIKbd), @"-----h-n-m-v"],
		@[@"French", @(gestaltThirdPartyISOKbd), @"yuiohjkln,;:"]
	]) {
		self.viewer.testKeyboard = [self keyboard:example[0] type:[example[1] unsignedIntValue]];
		[thumb refreshPositionKeys];
		XCTAssertEqualObjects(positions, [thumb.grid.cells valueForKey:@"position"]);
		for (NSInteger index = 0; index < 12; ++index) {
			unichar label = [example[2] characterAtIndex:index];
			COThumbnailCell *cell = (COThumbnailCell *)thumb.grid.cells[index];
			XCTAssertEqual(cell.positionKey, label == '-' ? 0 : label, @"%@ slot %ld", example[0], (long)index);
		}
	}
	// On AZERTY the comma is on the physical US M, not US comma.
	[self explore:thumb action:^{ [thumb action:[self keyCode:kVK_ANSI_M text:@","]]; } count:1];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root.lastPathComponent, @"11");
}

- (void)testDvorakPositionYieldsToNavigationButNotToDisplayModeCycling
{
	[self enableSiblingKeys];
	self.viewer.testKeyboard = [self keyboard:@"Dvorak" type:gestaltThirdPartyANSIKbd];
	[self open:[self shelfWithBooks:12] expectedPages:12];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:3 columns:4];
	[thumb setPageKey:@[@{@"key":@"v", @"modifier":@0, @"action":@0}]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	COThumbnailCell *cell = [thumb.grid cellAtRow:2 column:3];
	XCTAssertEqual(cell.positionKey, 0);
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	XCTAssertEqual(cell.positionKey, 'v');
	NSString *book = cell.position.openPath;
	[self explore:thumb action:^{ [thumb action:[self keyCode:kVK_ANSI_Period text:@"v"]]; } count:1];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, book);
}

- (void)testPositionKeysOpenNonselectedBookFromGridAndPreserveParent
{
	[self enableSiblingKeys];
	NSString *path = [self shelfWithBooks:15];
	[self open:path expectedPages:15];
	[self.viewer goToLast];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb.grid renewRows:3 columns:5];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	thumb.filled = nil;
	XCTAssertEqual(thumb.grid.selectedShelfPage, 15);
	for (int row = 0; row < 3; row++) {
		for (int col = 0; col < 5; col++) {
			COThumbnailCell *cell = [thumb.grid cellAtRow:row column:col];
			XCTAssertEqualObjects(cell.title, ([NSString stringWithFormat:@"%02d", (row + 1) * 5 - col]));
			unichar key = (row == 0 ? "yuiop" : row == 1 ? "hjkl;" : "nm,./")[col];
			XCTAssertEqual(cell.positionKey, key);
		}
	}
	[self explore:thumb action:^{ [thumb action:[self navigationKey:'/' flags:0]]; } count:1];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, [path stringByAppendingPathComponent:@"11"]);
	XCTAssertEqual(thumb.visibleWindow.closeCount, 0U);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand]]; } count:15];
	XCTAssertEqual(thumb.gridPage, 11);
	XCTAssertEqual(self.viewer.nowPage, 15);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testPositionKeysUseTheVisiblePageCellAndHonorCustomBindings
{
	[self enableSiblingKeys];
	[self open:[self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600, @600, @600, @600]] expectedPages:9];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:4];
	[thumb setPageKey:@[@{@"key":@"h", @"modifier":@0, @"action":@0},
		@{@"key":@"o", @"modifier":@0, @"action":@20}, @{@"key":@"l", @"modifier":@0, @"action":@34}]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	XCTAssertEqual(((COThumbnailCell *)[thumb.grid cellAtRow:1 column:0]).positionKey, 0);
	XCTAssertEqualObjects(thumb.cell.title, @"");
	[self fillBookmarks:thumb action:^{
		[thumb action:[self navigationKey:'h' flags:0]];
		[thumb action:[self navigationKey:'y' flags:0]]; // The previous grid must no longer respond.
	}];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 0U);
	XCTAssertNil(thumb.cell.image);
	[thumb action:[self navigationKey:'l' flags:0]];
	[thumb action:[self navigationKey:'o' flags:NSEventModifierFlagCommand]];
	[thumb action:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
		timestamp:0 windowNumber:0 context:nil characters:@"o" charactersIgnoringModifiers:@"o" isARepeat:YES keyCode:31]];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 0U);
	[self loadBook:^{ [thumb action:[self navigationKey:'o' flags:0]]; } expectedPages:9];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	XCTAssertEqual(self.viewer.nowPage, 9);
}

- (void)testPositionKeysFollowSpreadAndFilteredBookmarkDestinations
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:[self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600]] expectedPages:6];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	XCTAssertEqualObjects([[thumb.grid cellAtRow:0 column:1] alternateTitle], @"2");
	[thumb action:[self navigationKey:'i' flags:0]];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	thumb.visibleWindow.closeCount = 0;
	[self.viewer setValue:[@[@{@"page":@"5", @"name":@"end"}, @{@"page":@"1", @"name":@"start"}] mutableCopy] forKey:@"bookmarkArray"];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	[thumb action:[self navigationKey:'o' flags:0]];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
}

- (void)testThumbnailPagingKeepsTheDisplayedGridUntilTheLastCellAndDropsRepeats
{
	[self enableSiblingKeys];
	[self open:[self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600, @600, @600]] expectedPages:8];
	[self.viewer setValue:[@[@{@"page": @"2", @"name": @"mark"}] mutableCopy] forKey:@"bookmarkArray"];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid awakeFromNib];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	NSArray *images = [thumb.grid.cells valueForKey:@"image"];
	NSArray *keys = [thumb.grid.cells valueForKey:@"positionKey"];
	NSEvent *repeat = [self navigationKey:NSLeftArrowFunctionKey flags:0 repeating:YES];
	thumb.afterFirstCell = ^(ReadingThumbnails *grid) {
		XCTAssertEqualObjects(grid.status.stringValue, @"1-6/8");
		XCTAssertEqualObjects([grid.grid.cells valueForKey:@"image"], images);
		XCTAssertEqualObjects([grid.grid.cells valueForKey:@"positionKey"], keys);
		XCTAssertEqual([[grid.grid valueForKey:@"bmarray"] count], 1U);
		for (int i = 0; i < 5; i++) [grid action:repeat];
		[grid action:[self navigationKey:'i' flags:0]];
		[grid.grid selectCellAtRow:0 column:2];
		[grid imageSelected:grid.grid];
		XCTAssertEqual(grid.visibleWindow.closeCount, 0U);
	};
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:NSLeftArrowFunctionKey flags:0]]; }];
	XCTAssertNil(thumb.afterFirstCell);
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-8/8");
	XCTAssertEqualObjects([thumb.grid.cells valueForKey:@"alternateTitle"], (@[@"", @"7", @"6", @"", @"", @""]));
	XCTAssertEqual([[thumb.grid valueForKey:@"bmarray"] count], 0U);
	XCTAssertEqual(((COThumbnailCell *)thumb.cell).positionKey, 0);
	[self fillBookmarks:thumb action:^{ [thumb action:repeat]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-6/8");
}

- (ReadingThumbnails *)showFolderGridWithRows:(int)rows columns:(int)columns
{
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	thumb.showFullGrid = YES;
	[thumb.grid renewRows:rows columns:columns];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	return thumb;
}

- (void)testThumbnailButtonFollowsTheReadersSpreadSettingInBothDirections
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:self.book];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	XCTAssertTrue(thumb.spreadButton.enabled);
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOn);
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-2/3");
	for (NSNumber *mode in @[@2,@1,@3,@0]) {
		[self.preferences setInteger:mode.intValue forKey:@"ReadMode"];
		[self fillBookmarks:thumb action:^{ [self.viewer applyReadingDefaultsResettingOverrides:NO]; }];
		[self.viewer waitForInFlightLoad];
		BOOL paired = mode.intValue < 2;
		XCTAssertEqual(thumb.spreadButton.state, paired ? NSControlStateValueOn : NSControlStateValueOff);
		XCTAssertEqual(thumb.cell.paired, paired);
		XCTAssertEqualObjects(thumb.status.stringValue, paired ? @"1-2/3" : @"1-1/3");
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testThumbnailSpreadSwitchIsLocalAndKeepsTheBrowsedPage
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:[self imageBookWithWidths:@[@600,@600,@600,@600,@600,@600]] expectedPages:6];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	thumb.visibleWindow.closesPanel = YES;
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"3-4/6");
	[self fillBookmarks:thumb action:^{ [thumb.spreadButton performClick:nil]; }];
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOff);
	XCTAssertEqualObjects(thumb.status.stringValue, @"3-3/6");
	XCTAssertFalse(thumb.cell.paired);
	[self fillBookmarks:thumb action:^{ [thumb applyRows:1 columns:2]; }];
	XCTAssertEqual(thumb.gridPage, 3);
	XCTAssertFalse(thumb.cell.paired);
	XCTAssertTrue(self.viewer.readsSpreads);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[thumb action:[self navigationKey:'t' flags:0]];
	XCTAssertFalse(thumb.isVisible);
	thumb.visibleWindow.closeCount = 0;
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOn);
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-4/6");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testThumbnailSpreadPreviewLeavesSinglePagePDFReadingUnchanged
{
	[self.preferences setInteger:3 forKey:@"ReadMode"];
	[self open:[[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"]];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	thumb.visibleWindow.closesPanel = YES;
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOff);
	XCTAssertFalse(thumb.cell.paired);
	[self fillBookmarks:thumb action:^{ [thumb.spreadButton performClick:nil]; }];
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOn);
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertTrue(thumb.cell.readFromLeft);
	XCTAssertFalse(self.viewer.readsSpreads);
	XCTAssertFalse(self.viewer.hasSecondImage);
	[thumb action:[self navigationKey:0x1B flags:0]];
	thumb.visibleWindow.closeCount = 0;
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOff);
	XCTAssertFalse(thumb.cell.paired);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testThumbnailCrossingPreparesTheDestinationBooksOwnLayout
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:self.other];
	[self.viewer changeReaderMode:2];
	[self open:self.book];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	XCTAssertTrue(thumb.cell.paired);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSDownArrowFunctionKey flags:0]]; } count:3];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, self.other);
	XCTAssertFalse(thumb.cell.paired);
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOff);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:0]]; } count:3];
	XCTAssertEqual(self.viewer.displayContext.readingSequence, self.viewer.readingSequence);
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOn);
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertNotNil(thumb.cell.pairedImage);
	XCTAssertEqual(thumb.cell.pairedPosition.index, 1);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testThumbnailPositionKeyOpensSpreadsAndParentRestoresSingleCovers
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:self.directory expectedPages:2];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	XCTAssertFalse(thumb.spreadButton.enabled);
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOff);
	XCTAssertFalse(thumb.cell.paired);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:'k' flags:0]]; } count:3];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, self.book);
	XCTAssertTrue(thumb.spreadButton.enabled);
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOn);
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertEqual(thumb.cell.pairedPosition.index, 1);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand]]; } count:2];
	XCTAssertEqualObjects(thumb.cell.position.openPath, self.book);
	XCTAssertFalse(thumb.spreadButton.enabled);
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOff);
	XCTAssertFalse(thumb.cell.paired);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testOpeningThumbnailsDuringTheLastSlideStaysInTheCurrentFolder
{
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	NSString *a = [self loopFolder:@"A"];
	[self loopFolder:@"B"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self open:a expectedPages:8];
	[self.viewer goTo:6 array:nil];
	[self waitForShelf];
	[self.viewer co_performNextPage];
	[view advance:0.04];
	[self.viewer co_performNextPage];
	XCTAssertTrue(self.viewer.isOpeningBook);
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	[view advance:0.25];
	[self assertCenteredShelfIndex:7];
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-8/8");
	XCTAssertEqual(thumb.grid.selectedShelfPage, 8);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFolderGridFinishesTheLastRowBeforeCrossingAndCanReverseDuringTheFill
{
	[self enableSiblingKeys];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self open:a expectedPages:8];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	for (int pass = 0; pass < 2; ++pass) {
		thumb.afterFirstCell = ^(ReadingThumbnails *grid) {
			XCTAssertEqualObjects(grid.status.stringValue, @"1-6/8");
			[grid next:nil];
			[grid next:nil];
			XCTAssertFalse(self.viewer.isOpeningBook);
			if (!pass) [grid prev:nil];
		};
		if (!pass) {
			[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
			XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
		} else {
			thumb.filled = [self expectationWithDescription:@"Last grid and first grid of the next folder"];
			thumb.filled.expectedFulfillmentCount = 2;
			[self loadBook:^{ [thumb next:nil]; } expectedPages:8];
			XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
		}
		XCTAssertNil(thumb.afterFirstCell);
		XCTAssertEqualObjects(thumb.status.stringValue, @"1-6/8");
		XCTAssertEqual(thumb.grid.selectedShelfPage, 1);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFolderGridCrossingAPartialEndStartsAtTheFirstItemAndKeepsThePanelOpen
{
	[self enableSiblingKeys];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self open:b expectedPages:8];
	[self.viewer goTo:7 array:nil];
	[self open:a expectedPages:8];
	[self.viewer goTo:3 array:nil];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	XCTAssertEqual(thumb.grid.selectedShelfPage, 4);
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-8/8");
	XCTAssertEqual(self.viewer.nowPage, 4);
	for (int pass = 0; pass < 2; ++pass) {
		thumb.filled = [self expectationWithDescription:@"Destination grid displayed"];
		[self loadBook:^{
			[thumb action:[self navigationKey:pass ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey flags:0]];
		} expectedPages:8];
		XCTAssertEqualObjects(self.viewer.readingSequence.root, pass ? a : b);
		XCTAssertEqualObjects(thumb.status.stringValue, @"1-6/8");
		XCTAssertEqual(thumb.grid.selectedShelfPage, 1);
		XCTAssertEqual(thumb.visibleWindow.closeCount, 0U);
		[self assertCenteredShelfIndex:0];
		XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, pass ? @3 : @7);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSingleGridCanChangeDirectionWhileDiscoveringSiblings
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self loopFolder:@"C"];
	GatedImageLoader *loader = [self gatedLoaderForPath:b];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeSiblings = ^(NSOperation *operation) {
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self open:b expectedPages:8];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:3 columns:3];
	[thumb next:nil];
	XCTAssertTrue(self.viewer.isOpeningBook);
	[thumb prev:nil];
	thumb.filled = [self expectationWithDescription:@"Previous folder's first grid"];
	[self loadBook:^{ dispatch_semaphore_signal(resume); } expectedPages:8];
	loader.beforeSiblings = nil;
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqual(thumb.grid.selectedShelfPage, 1);
	[self assertCenteredShelfIndex:0];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testThumbnailEdgesRespectStopFirstPageAndPreviousBookEndEvenWithOneGrid
{
	[self enableSiblingKeys];
	[self open:self.book];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb.grid renewRows:1 columns:2];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self.viewer setValue:@3 forKey:@"loopCheck"];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	[thumb prev:nil];
	XCTAssertEqualObjects([thumb valueForKey:@"fillState"], @(COGridIdle));
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	[thumb next:nil];
	XCTAssertEqualObjects(thumb.status.stringValue, @"3-3/3");
	XCTAssertEqualObjects([thumb valueForKey:@"fillState"], @(COGridIdle));
	XCTAssertFalse(self.viewer.isOpeningBook);

	[self.viewer setValue:@1 forKey:@"loopCheck"];
	[self.preferences setObject:@[[self historyFor:self.other page:1]] forKey:@"RecentItems"];
	[self loadBook:^{
		[thumb next:nil];
		XCTAssertTrue(self.viewer.isOpeningBook);
		NSNumber *request = [self.viewer valueForKey:@"openPageLoadSequence"];
		for (int i = 0; i < 5; i++) [thumb action:[self navigationKey:NSLeftArrowFunctionKey flags:0 repeating:YES]];
		XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], request);
	}];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @1);
	[thumb.grid renewRows:2 columns:3];
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'0' flags:0]]; }];
	[self.viewer setValue:@2 forKey:@"loopCheck"];
	[self loadBook:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.viewer setValue:nil forKey:@"thumController"];
}

// Cell ranges use the same one-based page numbers as the status field.
- (void)checkThreeByThree:(ReadingThumbnails *)thumb fromPage:(int)page
		ends:(NSArray<NSNumber *> *)ends left:(BOOL)left
{
	XCTAssertEqualObjects(thumb.status.stringValue,
		([NSString stringWithFormat:@"%d-%d/%d", page, ends.lastObject.intValue, (int)self.viewer.pageCount]));
	for (int slot = 0; slot < 9; ++slot) {
		int row = slot / 3, column = left ? slot % 3 : 2 - slot % 3;
		COThumbnailCell *cell = [thumb.grid cellAtRow:row column:column];
		XCTAssertEqual(cell.hasPage, slot < ends.count, @"row %d column %d", row, column);
		if (slot >= ends.count) {
			XCTAssertNil(cell.position);
			XCTAssertNil(cell.pairedPosition);
			XCTAssertFalse(cell.current);
			XCTAssertEqual(cell.positionKey, 0);
			continue;
		}
		int last = ends[slot].intValue;
		XCTAssertEqual(cell.position.index, page - 1, @"row %d column %d", row, column);
		XCTAssertEqual(cell.paired, last != page);
		if (last != page) XCTAssertEqual(cell.pairedPosition.index, last - 1);
		XCTAssertEqual(cell.current, cell.reading || (page <= thumb.gridPage && thumb.gridPage <= last));
		XCTAssertEqual(cell.positionKey, "uiojklm,."[row * 3 + column]);
		page = last + 1;
	}
}

- (void)checkShortGridAcrossBooks:(int)mode
{
	[self enableSiblingKeys];
	[self.preferences setInteger:mode forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	[self open:self.book];
	BOOL left = mode & 1, spreads = mode < 2;
	ReadingThumbnails *thumb = [self showFolderGridWithRows:3 columns:3];
	NSArray *forward = spreads ? @[@2, @3] : @[@1, @2, @3];
	[self checkThreeByThree:thumb fromPage:1 ends:forward left:left];
	thumb.filled = [self expectationWithDescription:@"Next book from the first page"];
	[self loadBook:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	[self checkThreeByThree:thumb fromPage:1 ends:forward left:left];
	thumb.filled = [self expectationWithDescription:@"Previous book at the last page"];
	[self loadBook:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqual(self.viewer.co_secondImagePageIndex, 2);
	XCTAssertEqual(self.viewer.hasSecondImage, spreads);
	XCTAssertEqual(thumb.gridPage, 3);
	[self checkThreeByThree:thumb fromPage:1 ends:forward left:left];
	[thumb.grid selectCellAtRow:0 column:left ? 0 : 2];
	[thumb imageSelected:thumb.grid];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 0);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testShortGridCrossesBooksRightToLeft { [self checkShortGridAcrossBooks:2]; }
- (void)testShortGridCrossesBooksLeftToRight { [self checkShortGridAcrossBooks:3]; }
- (void)testShortSpreadGridCrossesBooksRightToLeft { [self checkShortGridAcrossBooks:0]; }
- (void)testShortSpreadGridCrossesBooksLeftToRight { [self checkShortGridAcrossBooks:1]; }

- (void)checkUnpairedPagesInSpreadGrid:(int)mode
{
	[self enableSiblingKeys];
	[self.preferences setInteger:mode forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	NSString *wide = [self imageBookWithWidths:@[@1200, @1300, @1400]];
	[self open:wide];
	BOOL left = mode & 1;
	ReadingThumbnails *thumb = [self showFolderGridWithRows:3 columns:3];
	[self checkThreeByThree:thumb fromPage:1 ends:@[@1,@2,@3] left:left];
	thumb.filled = [self expectationWithDescription:@"Next book"];
	[self loadBook:^{ [thumb action:[self navigationKey:left ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey flags:0]]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	thumb.filled = [self expectationWithDescription:@"Same three wide pages from the end"];
	[self loadBook:^{ [thumb action:[self navigationKey:left ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey flags:0]]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, wide);
	XCTAssertEqual(thumb.gridPage, 3);
	[self checkThreeByThree:thumb fromPage:1 ends:@[@1,@2,@3] left:left];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testWidePagesStayInTheTopRowRightToLeft { [self checkUnpairedPagesInSpreadGrid:0]; }
- (void)testWidePagesStayInTheTopRowLeftToRight { [self checkUnpairedPagesInSpreadGrid:1]; }

- (void)checkFixedThumbnailGridsForFolder:(BOOL)folder
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.preferences setBool:NO forKey:COOpenImageFoldersAsBooksKey];
	[self.viewer setValue:@740 forKey:@"singleSetting"];
	NSMutableArray *widths = [NSMutableArray array];
	for (int i = 0; i < 72; ++i) [widths addObject:@600];
	NSString *path = folder ? [[self portraitVolume:@"01" count:72] stringByAppendingPathComponent:@"030.jpg"]
		: [self imageBookWithWidths:widths];
	[self loadBook:^{ [self.viewer openBookAtPath:path page:nil last:NO]; } expectedPages:72];
	[self.viewer goTo:29 array:nil];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:3 columns:5];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-30/72");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"31-60/72");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"61-72/72");
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"31-60/72");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testFixedArchiveGrids { [self checkFixedThumbnailGridsForFolder:NO]; }
- (void)testFixedFolderGrids { [self checkFixedThumbnailGridsForFolder:YES]; }

- (void)testArchiveLayoutReadsOnlyTheNeededPrefixAndReusesSizesAfterReflow
{
	NSMutableArray *widths = [NSMutableArray array];
	for (int i = 0; i < 32; ++i) [widths addObject:@600];
	GatedImageLoader *loader = [[GatedImageLoader alloc] initWithPath:[self imageBookWithWidths:widths]
		readSubFolder:NO controller:nil];
	COReadingSequence *sequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:nil];
	NSMutableArray *reads = [NSMutableArray array];
	loader.beforeItem = ^(NSString *item) {
		XCTAssertFalse(NSThread.isMainThread);
		[reads addObject:item];
	};
	NSOperation *owner = [NSOperation new];
	COFolderThumbnailLayout *layout = [[COFolderThumbnailLayout alloc] initWithDocument:sequence readMode:0 marks:nil threshold:740];
	COFolderThumbnailBatch *batch = [layout batchWithCapacity:3 ordinal:-1 selected:9 bookmarks:nil owner:owner];
	XCTAssertEqualObjects(batch.status, @"7-12/32");
	XCTAssertEqualObjects(reads, [sequence.items subarrayWithRange:NSMakeRange(0, 12)]);
	[reads removeAllObjects];
	batch = [layout batchWithCapacity:2 ordinal:-1 selected:9 bookmarks:nil owner:owner];
	XCTAssertEqualObjects(batch.status, @"9-12/32");
	layout = [[COFolderThumbnailLayout alloc] initWithDocument:sequence readMode:0 marks:@[@"1"] threshold:740];
	batch = [layout batchWithCapacity:3 ordinal:0 selected:0 bookmarks:nil owner:owner];
	XCTAssertEqualObjects(batch.status, @"1-5/32");
	XCTAssertEqual(reads.count, 0U);
	[owner cancel];
	XCTAssertNil([layout batchWithCapacity:3 ordinal:INT_MAX selected:0 bookmarks:nil owner:owner]);
	XCTAssertEqual(reads.count, 0U);
}

- (void)testFixedPDFGridHighlightsOverlappingSlotsAndOpensTheChosenPair
{
	NSString *path = [self.directory stringByAppendingPathComponent:@"500.pdf"];
	CGRect box = CGRectMake(0, 0, 600, 1000);
	CGContextRef pdf = CGPDFContextCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], &box, NULL);
	XCTAssertNotEqual(pdf, NULL);
	if (!pdf) return;
	for (int page = 0; page < 500; ++page) {
		CGPDFContextBeginPage(pdf, NULL);
		CGContextFillRect(pdf, box);
		CGPDFContextEndPage(pdf);
	}
	CGPDFContextClose(pdf);
	CGContextRelease(pdf);
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:path expectedPages:500];
	[self.viewer goTo:99 array:nil];
	[self.viewer waitForInFlightLoad];
	ReadingThumbnails *thumb = [self installClosedGrid];
	[thumb.grid renewRows:3 columns:5];
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"91-120/500");
	COThumbnailCell *first = [thumb.grid cellAtRow:0 column:0];
	COThumbnailCell *next = [thumb.grid cellAtRow:1 column:4];
	XCTAssertTrue(first.reading && next.reading);
	XCTAssertEqual(first.position.index, 98);
	XCTAssertEqual(next.position.index, 100);
	[thumb action:[self navigationKey:0x1B flags:0]];
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 99);
	XCTAssertEqual(self.viewer.co_secondImagePageIndex, 100);
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	first = [thumb.grid cellAtRow:0 column:0];
	[thumb action:[self navigationKey:first.positionKey flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, 98);
	XCTAssertEqual(self.viewer.co_secondImagePageIndex, 99);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)checkThreeGridsBackwards:(int)mode
{
	[self enableSiblingKeys];
	[self.preferences setInteger:mode forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	BOOL left = mode & 1, spreads = mode < 2;
	int count = spreads ? 40 : 22;
	NSMutableArray *widths = [NSMutableArray array];
	for (int i = 0; i < count; ++i) [widths addObject:@600];
	NSString *previous = [self imageBookWithWidths:widths];
	[self open:self.book];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:3 columns:3];
	thumb.filled = [self expectationWithDescription:@"Last grid of previous book"];
	[self loadBook:^{ [thumb prev:nil]; } expectedPages:count];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, previous);
	XCTAssertEqual(thumb.gridPage, count);
	[self checkThreeByThree:thumb fromPage:spreads ? 37 : 19
		ends:spreads ? @[@38,@40] : @[@19,@20,@21,@22] left:left];
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	NSArray *middle = spreads ? @[@20,@22,@24,@26,@28,@30,@32,@34,@36] : @[@10,@11,@12,@13,@14,@15,@16,@17,@18];
	[self checkThreeByThree:thumb fromPage:spreads ? 19 : 10 ends:middle left:left];
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	NSArray *first = spreads ? @[@2,@4,@6,@8,@10,@12,@14,@16,@18] : @[@1,@2,@3,@4,@5,@6,@7,@8,@9];
	[self checkThreeByThree:thumb fromPage:1 ends:first left:left];
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	[self checkThreeByThree:thumb fromPage:spreads ? 19 : 10 ends:middle left:left];
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	[self checkThreeByThree:thumb fromPage:1 ends:first left:left];
	XCTAssertEqual(self.viewer.co_secondImagePageIndex, count - 1);
	[thumb action:[self navigationKey:'i' flags:0]];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	XCTAssertEqual(self.viewer.co_firstImagePageIndex, spreads ? 2 : 1);
	XCTAssertEqual(self.viewer.hasSecondImage, spreads);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testThreeGridsBackwardsRightToLeft { [self checkThreeGridsBackwards:2]; }
- (void)testThreeGridsBackwardsLeftToRight { [self checkThreeGridsBackwards:3]; }
- (void)testThreeSpreadGridsBackwardsRightToLeft { [self checkThreeGridsBackwards:0]; }
- (void)testThreeSpreadGridsBackwardsLeftToRight { [self checkThreeGridsBackwards:1]; }

- (void)testSpreadThumbnailsUseTheActualPairedRangeAtBothEnds
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self open:[self imageBookWithWidths:@[@600, @600, @600, @600, @600]] expectedPages:5];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:1 columns:2];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-4/5");
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"5-5/5");
	[self.viewer setValue:@3 forKey:@"loopCheck"];
	[thumb next:nil];
	XCTAssertEqualObjects([thumb valueForKey:@"fillState"], @(COGridIdle));
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-4/5");
	COThumbnailCell *first = [thumb.grid cellAtRow:0 column:1];
	XCTAssertEqualObjects(first.alternateTitle, @"0");
	XCTAssertEqual(first.positionKey, 'l');
	XCTAssertTrue(thumb.cell.hasPage);
	[thumb prev:nil];
	XCTAssertEqualObjects([thumb valueForKey:@"fillState"], @(COGridIdle));
	thumb.afterFirstCell = ^(ReadingThumbnails *grid) {
		[grid action:[self navigationKey:NSRightArrowFunctionKey flags:0 repeating:YES]];
	};
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"5-5/5");
	XCTAssertEqualObjects([thumb valueForKey:@"fillState"], @(COGridIdle));
}

- (void)checkThumbnailDigitsWithReadMode:(int)mode mixed:(BOOL)mixed
{
	[self.preferences setInteger:mode forKey:@"ReadMode"];
	NSMutableArray *widths = [NSMutableArray array];
	for (int i = 0; i < 30; i++) [widths addObject:mixed && i % 5 == 0 ? @1500 : @600];
	[self open:[self imageBookWithWidths:widths] expectedPages:30];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	NSString *first = thumb.status.stringValue;
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:' ' flags:0]]; }];
	NSString *second = thumb.status.stringValue;
	XCTAssertEqualObjects(second, mode == 2 ? @"7-12/30" : mixed ? @"11-20/30" : @"13-24/30");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	NSString *third = thumb.status.stringValue;
	for (NSString *digit in @[@"1", @"0", @"2", @"9"]) {
		[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:[digit characterAtIndex:0] flags:0]]; }];
		NSArray *expected = @[first, second, third, mode == 2 ? @"25-30/30" : third];
		XCTAssertEqualObjects(thumb.status.stringValue, expected[MIN(3, digit.intValue)]);
	}
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridDigitsFollowSpreads { [self checkThumbnailDigitsWithReadMode:0 mixed:NO]; }
- (void)testGridDigitsFollowMixedSpreads { [self checkThumbnailDigitsWithReadMode:1 mixed:YES]; }
- (void)testGridDigitsFollowSinglePages { [self checkThumbnailDigitsWithReadMode:2 mixed:NO]; }

- (void)testGridDigitsSkipUnseenRangesAndRespectManualPairsInBothDirections
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self open:[self imageBookWithWidths:@[@600,@600,@600,@600,@600,@600,@600,@1300,@1400,@600,@1500,@600,@600]]
		expectedPages:13];
	[self.viewer switchBindWithPage:2];
	[self.viewer switchSingleWithPage:6];
	[self.viewer switchBindWithPage:8];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:2];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-3/13");
	NSArray *first = [thumb.grid.cells valueForKey:@"position"];
	__block BOOL interrupted = NO;
	thumb.afterFirstCell = ^(ReadingThumbnails *grid) {
		XCTAssertEqualObjects(grid.status.stringValue, @"1-3/13");
		XCTAssertEqualObjects([grid.grid.cells valueForKey:@"position"], first);
		XCTAssertEqual([self.viewer.displayActions commandForAction:0].state, COCommandWaiting);
		interrupted = YES;
		[grid action:[self navigationKey:'2' flags:0]];
	};
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'3' flags:0]]; }];
	XCTAssertTrue(interrupted);
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-9/13");
	XCTAssertEqual([self.viewer.displayActions commandForAction:0].state, COCommandReady);
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"4-6/13");
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-3/13");
	for (NSString *range in @[@"4-6/13", @"7-9/13", @"10-11/13", @"12-13/13"]) {
		[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:' ' flags:0]]; }];
		XCTAssertEqualObjects(thumb.status.stringValue, range);
	}
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'9' flags:0]]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"12-13/13");
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridLeavesModifiedDigitsForTheConfiguredAction
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self open:[self imageBookWithWidths:@[@600,@600,@600,@600,@600,@600,@600]] expectedPages:7];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:3];
	[thumb setPageKey:@[@{@"key":@"1", @"modifier":@2, @"action":@4}]];
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'1' flags:NSEventModifierFlagOption]]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-7/7");
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'1' flags:0]]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"4-6/7");
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'0' flags:NSEventModifierFlagNumericPad]]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-3/7");
	[thumb setPageKey:@[@{@"key":@"1", @"modifier":@8, @"action":@4}]];
	[self fillBookmarks:thumb action:^{ [thumb action:[self navigationKey:'1' flags:NSEventModifierFlagNumericPad]]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-7/7");
	[self.viewer setValue:nil forKey:@"thumController"];
}

#pragma mark - Slow storage

- (GatedImageLoader *)gatedLoaderForPath:(NSString *)path
{
	return [self interceptLoader:[[GatedImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil]];
}

- (GatedImageLoader *)interceptLoader:(GatedImageLoader *)loader
{
	__weak ReadingPositionViewer *viewer = self.viewer;
	self.viewer.interceptLoad = ^(NSDictionary *info) {
		NSMutableDictionary *result = info.mutableCopy;
		result[@"loader"] = loader;
		viewer.interceptLoad = nil;
		[viewer openPageLoadDidFinish:result];
	};
	return loader;
}

- (void)testDiskWorkStartsWithTheSelectedPageAndDropsCancelledReads
{
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	XCTestExpectation *started = [self expectationWithDescription:@"reading one file"];
	NSBlockOperation *first = [NSBlockOperation blockOperationWithBlock:^{
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	}];
	[COImageRequests enqueueRead:first priority:COReadAhead];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	NSMutableArray *order = [NSMutableArray array];
	NSMutableArray<NSOperation *> *work = [NSMutableArray array];
	for (NSNumber *priority in @[@(COReadAhead), @(COReadPreview), @(COReadNeighbor), @(COReadVisible), @(COReadSelected)]) {
		NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{
			XCTAssertFalse(NSThread.isMainThread);
			[order addObject:priority];
		}];
		[work addObject:operation];
		[COImageRequests enqueueRead:operation priority:priority.integerValue];
	}
	[work.firstObject cancel];
	dispatch_semaphore_signal(resume);
	for (NSOperation *read in work) [read waitUntilFinished];
	XCTAssertEqualObjects(order, (@[@(COReadSelected), @(COReadVisible), @(COReadNeighbor), @(COReadPreview)]));
}

- (GatedImageLoader *)loaderWithStoredCoversAtPath:(NSString *)path
{
	NSURL *cacheURL = [NSURL fileURLWithPath:[self.directory stringByAppendingPathComponent:@".cache"]];
	COPreviewCache *cache = [[COPreviewCache alloc] initWithDirectory:cacheURL byteLimit:8000000 defaults:self.preferences];
	self.previewStore = cache;
	COImageLoader *cold = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	cold.requests.previewCache = cache;
	for (NSString *entry in cold.pathArray)
		XCTAssertNotNil([cold.requests shelfCoverForItem:entry priority:COReadVisible owner:nil].image);
	XCTestExpectation *saved = [self expectationWithDescription:@"reduced covers saved"];
	[cache measureWithCompletion:^(int64_t bytes) { XCTAssertGreaterThan(bytes, 0); [saved fulfill]; }];
	[self waitForExpectations:@[saved] timeout:5];
	GatedImageLoader *loader = [self gatedLoaderForPath:path];
	loader.requests.previewCache = cache;
	return loader;
}

- (void)testShelfUsesPreparedPixelsWithoutReplacingTheStoredCover
{
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	[view setFrameSize:NSMakeSize(1200, 720)];
	NSString *root = [self imageFolderWithWidths:@[@680, @680, @680]];
	[self loaderWithStoredCoversAtPath:root];
	[self open:root expectedPages:3];
	[self waitForShelf];
	NSImage *cover = [self.viewer shelfCoverAtIndex:1];
	XCTAssertTrue([cover isKindOfClass:COStoredCover.class]);
	NSSize size = [view shelfRectAtIndex:0].size;
	CGImageRef bitmap = [self.viewer shelfBitmapForImage:cover pixelBounds:size interpolation:NSImageInterpolationDefault];
	XCTAssertTrue(bitmap != NULL);
	if (!bitmap) return;
	XCTAssertEqual(CGImageGetUTType(bitmap), NULL);
	XCTAssertEqual(CGImageGetWidth(bitmap), size.width);
	XCTAssertEqual(CGImageGetHeight(bitmap), size.height);
	XCTAssertGreaterThan(cover.representations.firstObject.pixelsWide, size.width);
	[self.viewer co_performNextPage];
	[view advance:0.08];
	XCTAssertTrue([[view.layer.sublayers valueForKey:@"contents"] containsObject:(__bridge id)bitmap]);
	[self.viewer prevPage];
	[view advance:0.25];
	XCTAssertEqual([self.viewer shelfCoverAtIndex:1], cover);
	XCTAssertEqual([self.viewer shelfBitmapForImage:cover pixelBounds:size interpolation:NSImageInterpolationDefault], bitmap);
	XCTAssertEqual([self.viewer shelfBitmapForImage:cover pixelBounds:size interpolation:NSImageInterpolationHigh], NULL);
	NSSize larger = NSMakeSize(2 * size.width, 2 * size.height);
	XCTAssertEqual([self.viewer shelfBitmapForImage:cover pixelBounds:larger interpolation:NSImageInterpolationDefault], NULL);
}

- (void)testParentRestoresStoredCoversAndRejectsAReplacedArchive
{
	[self enableSiblingKeys];
	NSString *pdf = [self.directory stringByAppendingPathComponent:@"C.pdf"];
	NSString *sample = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:sample toPath:pdf error:nil]);
	[self loaderWithStoredCoversAtPath:self.directory];
	[self open:self.directory expectedPages:3];
	[self.viewer goTo:1 array:nil];
	[self waitForShelf];
	NSImage *book = [self.viewer shelfCoverAtIndex:1];
	NSImage *pdfCover = [self.viewer shelfCoverAtIndex:2];
	XCTAssertTrue([book isKindOfClass:COStoredCover.class]);
	XCTAssertTrue([pdfCover isKindOfClass:COStoredCover.class]);
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.other count:3];
	XCTAssertTrue([[NSData dataWithContentsOfFile:self.other] writeToFile:self.book atomically:YES]);
	[self returnToShelf:self.directory count:3 firstFrame:^(ReadingPositionViewer *viewer) {
		XCTAssertNil([viewer shelfCoverAtIndex:0]);
		XCTAssertEqual([viewer coverPageCountAtIndex:0], 0);
		XCTAssertEqual([viewer shelfCoverAtIndex:1], book);
		XCTAssertEqual([viewer shelfCoverAtIndex:2], pdfCover);
		XCTAssertEqual([viewer coverPageCountAtIndex:2], 3);
	}];
	XCTAssertEqual([self.viewer coverPageCountAtIndex:0], 3);
}

- (void)testFullSizeReplacesOnlyTheSelectedDiskCoverWhenThePreviousReadArrivesLate
{
	[self addImage:@"Large/01/cover.png" width:3000];
	[self addImage:@"Large/02/cover.png" width:2600];
	NSString *path = [self.directory stringByAppendingPathComponent:@"Large"];
	GatedImageLoader *loader = [self loaderWithStoredCoversAtPath:path];
	[self open:path expectedPages:2];
	[self waitForShelf];
	for (int i = 0; i < 2; i++) {
		NSImage *image = [self.viewer shelfCoverAtIndex:i];
		XCTAssertTrue([image isKindOfClass:COStoredCover.class]);
		XCTAssertLessThan(image.representations.firstObject.pixelsWide, image.size.width);
	}

	COVisibleOriginalPanel *panel = [COVisibleOriginalPanel new];
	FullImageView *full = [[FullImageView alloc] initWithFrame:NSZeroRect];
	[self.viewer setValue:panel forKey:@"fullImagePanel"];
	[self.viewer setValue:full forKey:@"fullImageView"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	XCTestExpectation *reading = [self expectationWithDescription:@"first original on slow volume"];
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"01"]) return;
		[reading fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer displayOriginalPageAtIndex:0];
	[self waitForExpectations:@[reading] timeout:3];
	[self.viewer displayOriginalPageAtIndex:1];
	XCTAssertEqual(full.image.size.width, 2600);
	dispatch_semaphore_signal(resume);
	[[self.viewer valueForKey:@"lookaheadQueue"] waitUntilAllOperationsAreFinished];
	XCTestExpectation *done = [self expectationWithDescription:@"full size installed"];
	[NSOperationQueue.mainQueue addOperationWithBlock:^{ [done fulfill]; }];
	[self waitForExpectations:@[done] timeout:5];
	XCTAssertFalse([full.image isKindOfClass:COStoredCover.class]);
	XCTAssertEqual(full.image.representations.firstObject.pixelsWide, 2600);
	XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], @1);
	loader.beforeItem = nil;
	[self.viewer setValue:nil forKey:@"fullImagePanel"];
	[self.viewer setValue:nil forKey:@"fullImageView"];
}

- (void)testShelfAdoptsAnInFlightNeighborWithoutExposingAnEmptySlot
{
	[self enableSiblingKeys];
	NSString *root = [self shelfWithBooks:7];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:7];
	[self waitForShelf];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	XCTestExpectation *started = [self expectationWithDescription:@"third book is still on disk"];
	__block int thirdReads = 0;
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"03"]) return;
		XCTAssertFalse(NSThread.isMainThread);
		if (++thirdReads > 1) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer co_performNextPage];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	[self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertNil([self.viewer displayedPositionAtIndex:COShelfCenter]);
	XCTAssertEqual([self.viewer positionKeyForDisplayedImageAtIndex:COShelfCenter], 0);
	XCTAssertEqualObjects([self.viewer archivePathForDisplayedImageAtIndex:COShelfCenter].lastPathComponent, @"03");
	NSNumber *before = [self.viewer valueForKey:@"openPageLoadSequence"];
	[self.viewer keyAction:[self navigationKey:'k' flags:0]];
	XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], before);
	dispatch_semaphore_signal(resume);
	[self waitForShelf];
	XCTAssertEqual(thirdReads, 1);
	XCTAssertEqual([self.viewer displayedPositionAtIndex:COShelfCenter].index, 2);
	XCTAssertEqual([self.viewer.image1 size].width, 603);
	loader.beforeItem = nil;
}

- (void)testEnteringFolderStartsDuringSlideAndResumesAfterReversingOnSlowStorage
{
	[self.preferences setInteger:5 forKey:@"ShelfColumns"];
	MovingShelfCanvas *view = [self installMovingShelfCanvas];
	NSString *root = [self shelfWithBooks:10];
	for (int i = 2; i <= 6; ++i) [self addImage:[NSString stringWithFormat:@"Shelf/08/%02d.png", i] width:600+i];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:10];
	[self.viewer goTo:4 array:nil];
	[self waitForShelf];
	NSString *entering = [root stringByAppendingPathComponent:@"08"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	XCTestExpectation *started = [self expectationWithDescription:@"second row started before the slide ends"];
	NSMutableArray *reads = [NSMutableArray array];
	loader.beforeItem = ^(NSString *item) {
		if (![item.stringByDeletingLastPathComponent isEqual:entering]) return;
		[reads addObject:item.lastPathComponent];
		if (reads.count != 3) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer co_performNextPage];
	[self waitForExpectationsWithTimeout:3 handler:nil];
	[self waitForShelf];
	COFolderPreviewCache *cache = [self.viewer valueForKey:@"folderPreviews"];
	NSOperationQueue *queue = [cache valueForKey:@"queue"];
	NSArray *row = [cache shelfTilesForItem:entering];
	XCTAssertEqual(row.count, 3U);
	XCTAssertTrue(view.isShelfMoving);
	[view advance:0.06];
	[self.viewer prevPage];
	[view advance:0.01]; // The departing folder is drawn but must not restart sampling.
	dispatch_semaphore_signal(resume);
	[queue waitUntilAllOperationsAreFinished];
	[self waitForShelf];
	XCTAssertEqualObjects(reads, (@[@"02.png", @"03.png", @"04.png"]));
	XCTAssertNil([self.viewer shelfCoverAtIndex:7]);
	XCTAssertEqualObjects([cache shelfTilesForItem:entering], row);
	[view advance:0.2];
	[self.viewer co_performNextPage];
	[queue waitUntilAllOperationsAreFinished];
	[self waitForShelf];
	XCTAssertTrue(view.isShelfMoving);
	NSArray *complete = [cache shelfTilesForItem:entering];
	XCTAssertEqual(complete.count, 6U);
	if (complete.count >= 3) XCTAssertEqualObjects([complete subarrayWithRange:NSMakeRange(0, 3)], row);
	XCTAssertEqualObjects(reads, (@[@"02.png", @"03.png", @"04.png", @"04.png", @"05.png", @"06.png"]));
	loader.beforeItem = nil;
}

- (void)testFolderShowsOneRowAndStopsSamplingWhenItLeavesTheShelf
{
	NSString *root = [self shelfWithBooks:5];
	for (int i = 2; i <= 6; i++)
		[self addImage:[NSString stringWithFormat:@"Shelf/01/%02d.png", i] width:600 + i];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:5];
	[self waitForShelf];
	NSMutableArray *samples = [NSMutableArray array];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	XCTestExpectation *started = [self expectationWithDescription:@"reading the second row"];
	loader.beforeItem = ^(NSString *item) {
		if (![item.stringByDeletingLastPathComponent.lastPathComponent isEqual:@"01"]) return;
		[samples addObject:item.lastPathComponent];
		if (![item.lastPathComponent isEqual:@"04.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	COFolderPreview *preview = [self.viewer folderPreviewAtIndex:0 inView:self.canvas];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	XCTestExpectation *row = [self expectationWithDescription:@"first row visible"];
	[NSOperationQueue.mainQueue addOperationWithBlock:^{ [row fulfill]; }];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	XCTAssertEqual(preview.samples.count, 3U);
	XCTAssertEqualObjects(samples, (@[@"02.png", @"03.png", @"04.png"]));
	[self.viewer goTo:4 array:nil];
	dispatch_semaphore_signal(resume);
	[self waitForShelf];
	NSOperationQueue *queue = [self.viewer valueForKeyPath:@"folderPreviews.queue"];
	[queue waitUntilAllOperationsAreFinished];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertEqual(samples.count, 3U);
	XCTAssertEqual(preview.samples.count, 3U);
	loader.beforeItem = ^(NSString *item) {
		if ([item.stringByDeletingLastPathComponent.lastPathComponent isEqual:@"01"])
			XCTAssertGreaterThanOrEqual(item.lastPathComponent.intValue, 4);
	};
	[self.viewer goTo:0 array:nil];
	COFolderPreview *resumed = [self.viewer folderPreviewAtIndex:0 inView:self.canvas];
	XCTAssertEqualObjects(resumed.samples, preview.samples);
	[queue waitUntilAllOperationsAreFinished];
	// A redraw can run after the worker finishes but before its main-queue delivery.
	queue.suspended = YES;
	@try {
		XCTAssertEqual([self.viewer folderPreviewAtIndex:0 inView:self.canvas], resumed);
		XCTAssertEqual(queue.operationCount, 0U);
	} @finally { queue.suspended = NO; }
	[self waitForShelf];
	XCTAssertEqual(resumed.samples.count, 6U);
	XCTAssertEqualObjects([resumed.samples subarrayWithRange:NSMakeRange(0, 3)], preview.samples);
	loader.beforeItem = nil;
}

- (void)testFastReaderSkipsPendingPagesAndStopsOnTheFinalDestination
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageFolderWithWidths:@[@601,@602,@603,@604,@605,@606,@607,@608]];
	GatedImageLoader *loader = [self interceptLoader:[[GatedImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil folderContent:COFolderPagesFromImage]];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:8];
	XCTestExpectation *started = [self expectationWithDescription:@"page four is still on disk"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	NSMutableArray *reads = [NSMutableArray array];
	loader.beforeItem = ^(NSString *item) {
		XCTAssertFalse(NSThread.isMainThread);
		[reads addObject:item.lastPathComponent];
		if (![item.lastPathComponent isEqual:@"4.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer goTo:3 array:nil];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	for (int i = 0; i < 4; i++) [self.viewer co_performNextPage];
	XCTAssertEqual(self.viewer.navigationPageIndex, 7);
	XCTAssertEqual([self.viewer displayedPositionAtIndex:0].index, 0);
	dispatch_semaphore_signal(resume);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(reads, (@[@"4.png", @"8.png"]));
	XCTAssertEqual(self.viewer.nowPage, 8);
	XCTAssertEqual([self.viewer.image1 size].width, 608);
	loader.beforeItem = nil;
}

- (void)testBarAndGridShareAReadAndAnOldHoverCannotReappear
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageFolderWithWidths:@[@601,@602,@603,@604,@605,@606,@607,@608]];
	GatedImageLoader *loader = [self interceptLoader:[[GatedImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil folderContent:COFolderPagesFromImage]];
	[self openPhoto:[root stringByAppendingPathComponent:@"1.png"] expectedPages:8];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[self.viewer setValue:thumb forKey:@"thumController"];
	[thumb setmaxCacheCount:0];
	XCTestExpectation *started = [self expectationWithDescription:@"page bar request started"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	NSMutableArray *reads = [NSMutableArray array];
	loader.beforeItem = ^(NSString *item) {
		XCTAssertFalse(NSThread.isMainThread);
		[reads addObject:item.lastPathComponent];
		if (![item.lastPathComponent isEqual:@"8.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	XCTAssertNil([self.viewer loadThumbnailImage:7]);
	[self waitForExpectationsWithTimeout:2 handler:nil];
	[self fillBookmarks:thumb action:^{
		[thumb setValue:@7 forKey:@"now"];
		[thumb setImageCells:NO];
		XCTAssertNil([self.viewer loadThumbnailImage:5]);
		XCTAssertNil([self.viewer loadThumbnailImage:4]);
		XCTAssertNil([self.viewer loadThumbnailImage:6]);
		dispatch_semaphore_signal(resume);
	}];
	NSOperationQueue *bar = [thumb valueForKey:@"barQueue"];
	[bar waitUntilAllOperationsAreFinished];
	XCTestExpectation *paint = [self expectationWithDescription:@"hover installed"];
	[NSOperationQueue.mainQueue addOperationWithBlock:^{ [paint fulfill]; }];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	NSImage *image = [self.viewer loadThumbnailImage:6];
	XCTAssertEqualWithAccuracy(image.size.height, COPageBarPreviewSize.height, 0.001);
	XCTAssertEqualWithAccuracy(image.size.width / image.size.height, 0.607, 0.001);
	XCTAssertEqualObjects(reads, (@[@"8.png", @"7.png"]));
	XCTAssertEqual([(COThumbnailCell *)thumb.cell position].index, 7);
	loader.beforeItem = nil;
	[self.viewer cancelBarPreview];
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testSiblingNavigationIssuedDuringDiscoverySurvivesTheFirstPage
{
	[self enableSiblingKeys];
	GatedImageLoader *loader = [self gatedLoaderForPath:self.book];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeSiblings = ^(NSOperation *operation) {
		XCTAssertFalse(NSThread.isMainThread);
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self open:self.book];
	XCTAssertNotNil(self.viewer.image1);
	XCTAssertEqual(self.siblings.submenu.numberOfItems, 0);
	[self loadBook:^{
		[self.viewer.displayActions performAction:COViewerNextFolder repeating:NO];
		XCTAssertTrue(self.viewer.isOpeningBook);
		dispatch_semaphore_signal(resume);
	}];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	loader.beforeSiblings = nil;
}

- (void)checkSiblingInputsDuringDiscoveryInGrid:(BOOL)grid
{
	[self enableSiblingKeys];
	GatedImageLoader *loader = [self gatedLoaderForPath:self.book];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeSiblings = ^(NSOperation *operation) {
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)), 0);
	};
	[self open:self.book];
	self.viewer.opened = nil;
	NSRect frame = NSMakeRect(10, 10, 440, 326);
	KeyReaderHost *host = [[KeyReaderHost alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskTitled
		backing:NSBackingStoreBuffered defer:NO];
	host.releasedWhenClosed = NO;
	[host setValue:self.viewer forKey:@"controller"];
	[self.viewer setValue:host forKey:@"window"];
	[host makeKeyAndOrderFront:nil];
	[host makeFirstResponder:host];
	ReadingThumbnails *thumb = nil;
	ThumbnailPanel *panel = nil;
	if (grid) {
		thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
		[thumb.grid renewRows:1 columns:3];
		[thumb setPageKey:PreferenceController.defaultKeyArray];
		panel = [[ThumbnailPanel alloc] initWithContentRect:frame styleMask:0 backing:NSBackingStoreBuffered defer:NO];
		panel.releasedWhenClosed = NO;
		[panel setTarget:thumb];
		[thumb setValue:panel forKey:@"panel"];
		[panel makeKeyAndOrderFront:nil];
		[panel makeFirstResponder:panel];
		[self.viewer setValue:thumb forKey:@"thumController"];
		[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
		thumb.filled = nil;
	}
	NSWindow *receiver = grid ? (NSWindow *)panel : host;
	void (^send)(unichar, unsigned short, NSEventModifierFlags) = ^(unichar c, unsigned short code, NSEventModifierFlags flags) {
		NSString *key = [NSString stringWithFormat:@"%C", c];
		[NSApp sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
			timestamp:1 windowNumber:receiver.windowNumber context:nil characters:key charactersIgnoringModifiers:key
			isARepeat:NO keyCode:code]];
	};
	NSMenuItem *parent = nil;
	for (NSMenuItem *item in NSApp.mainMenu.itemArray) {
		if ([item.submenu itemWithTag:COViewerNextFolder].action == @selector(performViewerMenuAction:)) parent = item;
	}
	NSMenu *original = parent.submenu;
	NSMenu *menu = [NSMenu new];
	for (NSNumber *tag in @[@8, @9, @55, @56]) {
		NSMenuItem *item = [[original itemWithTag:tag.integerValue] copy];
		item.target = self.viewer;
		[menu addItem:item];
	}
	@try {
		parent.submenu = menu;
		[menu update];
		XCTAssertNil([self.viewer valueForKey:@"siblingOrder"]);
		XCTAssertNotNil([self.viewer valueForKey:@"siblingScan"]);
		NSEventModifierFlags arrows = NSEventModifierFlagNumericPad | NSEventModifierFlagFunction;
		for (NSMenuItem *item in menu.itemArray) {
			BOOL up = item.tag == COViewerPreviousFolder || item.tag == COViewerFirstFolder;
			NSEventModifierFlags flags = item.tag >= COViewerFirstFolder ? NSEventModifierFlagOption : 0;
			XCTAssertTrue(item.enabled);
			XCTAssertEqual([self.viewer.displayActions commandForAction:(int)item.tag].state, COCommandWaiting);
			for (int route = 0; route < 3; route++) {
				if (route == 0) send(up ? NSUpArrowFunctionKey : NSDownArrowFunctionKey, up ? kVK_UpArrow : kVK_DownArrow, arrows | flags);
				if (route == 1) send(up ? 'w' : 's', up ? kVK_ANSI_W : kVK_ANSI_S, flags);
				if (route == 2) [menu performActionForItemAtIndex:[menu indexOfItem:item]];
				COSiblingMove *move = [self.viewer valueForKey:@"siblingMove"];
				XCTAssertEqual(move.action, item.tag, @"route %i", route);
				XCTAssertEqual(move.surface, grid ? COInputThumbnails : COInputReader);
				[self.viewer cancelNavigationFrom:move.surface];
				XCTAssertFalse(self.viewer.isOpeningBook);
			}
		}
		NSUInteger before = self.viewer.finishedLoads;
		send(NSUpArrowFunctionKey, kVK_UpArrow, arrows);
		send(NSDownArrowFunctionKey, kVK_DownArrow, arrows);
		COSiblingMove *latest = [self.viewer valueForKey:@"siblingMove"];
		XCTAssertEqual(latest.action, COViewerNextFolder);
		XCTAssertTrue(self.viewer.isOpeningBook);
		if (grid) {
			[self explore:thumb action:^{ dispatch_semaphore_signal(resume); } count:3];
			XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, self.other);
		} else if (self.viewer.isOpeningBook) {
			[self loadBook:^{ dispatch_semaphore_signal(resume); }];
			XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
			XCTAssertEqual(self.viewer.finishedLoads, before + 1);
		}
	} @finally {
		dispatch_semaphore_signal(resume);
		loader.beforeSiblings = nil;
		parent.submenu = original;
		[self.viewer setValue:nil forKey:@"thumController"];
		[panel setTarget:nil];
		[panel close];
		[self.viewer setValue:nil forKey:@"window"];
		[host close];
	}
}

- (void)testReaderAcceptsArrowsLettersAndMenuDuringDiscovery { [self checkSiblingInputsDuringDiscoveryInGrid:NO]; }
- (void)testGridAcceptsArrowsLettersAndMenuDuringDiscovery { [self checkSiblingInputsDuringDiscoveryInGrid:YES]; }

- (void)testOppositeKeysCancelADeferredStepWithoutLeavingTheRequestedSpread
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self imageBookWithWidths:@[@601,@602,@603,@604,@605,@606,@607,@608]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:8];
	XCTestExpectation *started = [self expectationWithDescription:@"first half of the target spread"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"5.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer goTo:4 array:nil];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	for (int i = 0; i < 5; i++) [self.viewer co_performNextPage];
	[self.viewer prevPage];
	dispatch_semaphore_signal(resume);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertEqual([self.viewer.image1 size].width, 605);
	XCTAssertEqual([self.viewer.image2 size].width, 606);
	loader.beforeItem = nil;
}

- (void)testTwoBackwardStepsRespectASingleLandscapePageWhileLoading
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self imageBookWithWidths:@[@601,@602,@603,@604,@1305,@606,@607,@608]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:8];
	[self.viewer goTo:6 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTestExpectation *started = [self expectationWithDescription:@"previous spread width unknown"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"5.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer prevPage];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	[self.viewer prevPage];
	dispatch_semaphore_signal(resume);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqual([self.viewer.image1 size].width, 1305);
	loader.beforeItem = nil;
}

- (void)testCachedSpreadAndItsPositionsAreInstalledTogether
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:[NSClassFromString(@"cooViewer.ImageBufferCache") new] forKey:@"screenCacheArray"];
	[self.viewer setValue:@4 forKey:@"screenCache"];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	NSString *root = [self imageBookWithWidths:@[@601,@602,@603,@604,@605,@606,@607,@608]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:8];
	[self.viewer goTo:6 array:nil];
	[self.viewer waitForInFlightLoad];
	NSImage *visible = self.canvas.image;
	NSImage *cached = [[NSImage alloc] initWithSize:NSMakeSize(1211, 1000)];
	[self.viewer co_insertScreenCacheEntryForPage:6 composedImage:cached];
	XCTestExpectation *started = [self expectationWithDescription:@"reading page five"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"5.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer prevPage];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	XCTAssertEqual(self.canvas.image, visible);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"7.png");
	dispatch_semaphore_signal(resume);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.canvas.image, cached);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"5.png");
	loader.beforeItem = nil;
}

- (void)testResortingCannotAssignOldPixelsToANewFileDuringALoad
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageBookWithWidths:@[@601,@602,@603,@604,@605]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:5];
	XCTestExpectation *started = [self expectationWithDescription:@"new first page not ready"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"5.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer arrangeReaderDescending:YES page:0];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	XCTAssertNil([self.viewer displayedPositionAtIndex:0]);
	XCTAssertNil(self.canvas.image);
	dispatch_semaphore_signal(resume);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual([self.viewer.image1 size].width, 605);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"5.png");
	loader.beforeItem = nil;
}

- (void)testNewBookWinsOverAPageReadThatStartedEarlier
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageBookWithWidths:@[@601,@602,@603,@604,@605]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:5];
	XCTestExpectation *started = [self expectationWithDescription:@"old page still reading"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"5.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer goToLast];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	[self loadBook:^{
		[self.viewer openBookAtPath:self.other page:nil last:NO];
		dispatch_semaphore_signal(resume);
	}];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	XCTAssertEqual(self.viewer.nowPage, 1);
	loader.beforeItem = nil;
}

- (void)testDeferredSpreadAdvanceCannotCancelANewerBook
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *root = [self imageBookWithWidths:@[@601,@602,@603,@604,@605,@606,@607,@608]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:8];
	XCTestExpectation *started = [self expectationWithDescription:@"waiting for a spread"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"5.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer goTo:4 array:nil];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	[self.viewer co_performNextPage];
	[self loadBook:^{
		[self.viewer openBookAtPath:self.other page:nil last:NO];
		dispatch_semaphore_signal(resume);
		[self.viewer waitForInFlightLoad];
		XCTAssertTrue(self.viewer.isOpeningBook);
	}];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	loader.beforeItem = nil;
}

- (void)testDelayedDecodeDoesNotBlockNavigationOrOverwriteANewerGrid
{
	NSString *root = [self imageFolderWithWidths:@[@600, @630, @650, @690]];
	DelayedThumbnailLoader *loader = [[DelayedThumbnailLoader alloc] initWithPath:root readSubFolder:NO controller:nil];
	__weak ReadingPositionViewer *viewer = self.viewer;
	self.viewer.interceptLoad = ^(NSDictionary *info) {
		NSMutableDictionary *result = info.mutableCopy;
		result[@"loader"] = loader;
		viewer.interceptLoad = nil;
		[viewer openPageLoadDidFinish:result];
	};
	[self open:root expectedPages:4];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:1 columns:2];
	XCTestExpectation *started = [self expectationWithDescription:@"first grid waiting for a slow drive"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeFirstDecode = ^{
		XCTAssertFalse(NSThread.isMainThread);
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[thumb setImageCells:NO];
	[self waitForExpectationsWithTimeout:3 handler:nil];
	[self fillBookmarks:thumb action:^{
		[thumb next:nil];
		XCTAssertEqualObjects([thumb valueForKey:@"gridStart"], @2);
		XCTAssertNil([(COThumbnailCell *)thumb.cell position]);
		dispatch_semaphore_signal(resume);
	}];
	XCTAssertEqualObjects(thumb.status.stringValue, @"3-4/4");
	XCTAssertEqualObjects([thumb.grid.cells valueForKeyPath:@"position.index"], (@[@3, @2]));
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testTemporarilyHiddenGridFinishesPagingAndAcceptsKeysWhenItReturns
{
	[self enableSiblingKeys];
	[self open:[self portraitVolume:@"01" count:6] expectedPages:6];
	ReadingThumbnails *grid = [self showFolderGridWithRows:1 columns:2];
	// NSPanel hides on deactivation. Only closing the panel cancels its fill.
	grid.afterFirstCell = ^(ReadingThumbnails *filling) { filling.visibleWindow.orderedOut = YES; };
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:NSLeftArrowFunctionKey flags:0]]; }];
	XCTAssertFalse(grid.isVisible);
	XCTAssertNil(self.viewer.readerActions);
	XCTAssertEqual(self.viewer.displayActions.surface, COInputThumbnails);
	XCTAssertNil([self.viewer.displayActions commandForAction:10]);
	grid.visibleWindow.orderedOut = NO;
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"003.jpg");
	[self fillBookmarks:grid action:^{ [grid action:[self navigationKey:NSLeftArrowFunctionKey flags:0]]; }];
	XCTAssertEqualObjects(grid.selectedOpenPosition.item.lastPathComponent, @"005.jpg");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testImageThumbnailsPageBeforeAndBetweenAsynchronousFills
{
	[self open:[self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600]] expectedPages:6];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:1 columns:2];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"5-6/6");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"3-4/6");
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"5-6/6");
}

- (void)testImageThumbnailsKeepThePartialLastGridInBothDirections
{
	[self open:[self imageFolderWithWidths:@[@600, @600, @600, @600, @600, @600, @600]] expectedPages:7];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{
		[thumb action:[self navigationKey:'0' flags:0]];
		[thumb prev:nil];
	}];
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-7/7");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; [thumb prev:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-7/7");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-6/7");
}

- (void)testResizingThumbnailGridKeepsItsOwnSelectionFromFiveByThreeToOneByOne
{
	NSString *first = [self addImage:@"Grid/01.png" width:400];
	NSString *path = first.stringByDeletingLastPathComponent;
	for (int i = 2; i <= 20; ++i) {
		NSString *name = [NSString stringWithFormat:@"%02d.png", i];
		XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:first toPath:[path stringByAppendingPathComponent:name] error:nil]);
	}
	[self open:path expectedPages:20];
	[self.viewer goTo:10 array:nil];
	[self waitForShelf];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb.grid setFrameSize:NSMakeSize(1350, 810)];
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self.preferences setObject:@{@"column":@9, @"row":@9} forKey:@"Thumbnail"];
	[self fillBookmarks:thumb action:^{ [self.viewer setPreferences]; }];
	XCTAssertEqual(thumb.grid.numberOfColumns, 5);
	XCTAssertEqual(thumb.grid.numberOfRows, 3);
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-15/20");
	XCTAssertEqual(thumb.grid.selectedShelfPage, 11);
	int keys = 0;
	for (COThumbnailCell *cell in thumb.grid.cells) {
		XCTAssertTrue(cell.hasPage);
		if (cell.positionKey) ++keys;
	}
	XCTAssertEqual(keys, 15);
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqual(thumb.grid.selectedShelfPage, 16);
	XCTAssertEqualObjects(thumb.status.stringValue, @"16-20/20");
	[self.preferences setObject:@{@"column":@1, @"row":@1} forKey:@"Thumbnail"];
	[self fillBookmarks:thumb action:^{ [self.viewer setPreferences]; }];
	XCTAssertEqual(thumb.grid.cells.count, 1U);
	XCTAssertEqual(thumb.cell.position.index, 15);
	XCTAssertEqual(thumb.cell.positionKey, 'k');
	[self.preferences setObject:@{@"column":@2, @"row":@5} forKey:@"Thumbnail"];
	[self fillBookmarks:thumb action:^{ [self.viewer setPreferences]; }];
	XCTAssertEqual(thumb.grid.numberOfColumns, 2);
	XCTAssertEqual(thumb.grid.numberOfRows, 3);
	XCTAssertEqual(thumb.grid.selectedShelfPage, 16);
	XCTAssertEqualObjects(thumb.status.stringValue, @"13-18/20");
	XCTAssertEqual(self.viewer.nowPage, 11);
	XCTAssertEqual(self.viewer.shelfColumns, 3);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBookmarkGridResizeKeepsTheSelectedBookmarkInsteadOfTheReaderPage
{
	[self open:[self shelfWithBooks:12] expectedPages:12];
	for (int i = 1; i < 12; i += 2) {
		[self.viewer goTo:i array:nil];
		[self.viewer addBookmark];
	}
	[self.viewer goTo:1 array:nil];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:1 columns:2];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	self.viewer.bookmarkChecks = 0;
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqual(self.viewer.bookmarkChecks, 1U);
	int selected = thumb.grid.selectedShelfPage;
	XCTAssertNotEqual(selected, self.viewer.nowPage);
	[self fillBookmarks:thumb action:^{ [thumb applyRows:2 columns:3]; }];
	XCTAssertEqual(thumb.grid.selectedShelfPage, selected);
	XCTAssertEqualObjects(thumb.status.stringValue, @"1/1");
	[self fillBookmarks:thumb action:^{ [thumb applyRows:1 columns:1]; }];
	XCTAssertEqual(thumb.cell.position.index + 1, selected);
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testShelfThumbnailSelectionStaysWithTheDisplayedGridDuringRapidPaging
{
	[self enableSiblingKeys];
	[self open:[self shelfWithBooks:14] expectedPages:14];
	[self.viewer goTo:4 array:nil];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	thumb.afterFirstCell = ^(ReadingThumbnails *grid) {
		XCTAssertEqual(grid.grid.selectedShelfPage, 5);
		XCTAssertEqualObjects(grid.cell.title, @"03");
		[grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]];
		XCTAssertFalse(self.viewer.isOpeningBook);
		[grid next:nil]; // A second press supersedes the incomplete middle grid.
	};
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"13-14/14");
	XCTAssertEqual(thumb.grid.selectedShelfPage, 13);
	XCTAssertEqualObjects([[thumb.grid cellAtRow:0 column:2] title], @"13");
	XCTAssertEqual(self.viewer.nowPage, 5);
	[self.viewer setValue:@3 forKey:@"loopCheck"];
	[thumb next:nil];
	XCTAssertEqualObjects([thumb valueForKey:@"fillState"], @(COGridIdle));
	XCTAssertEqual(thumb.grid.selectedShelfPage, 13);
}

- (void)testFilteredThumbnailBoundariesRespectStopAndContinueWithNoBookmarks
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer setValue:[@[@{@"page": @"1", @"name": @"first"}, @{@"page": @"3", @"name": @"end"}] mutableCopy]
		forKey:@"bookmarkArray"];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[self.viewer setValue:@3 forKey:@"loopCheck"];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	[thumb prev:nil];
	XCTAssertEqualObjects([thumb valueForKey:@"fillState"], @(COGridIdle));
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"2/2");
	[thumb next:nil];
	XCTAssertEqualObjects([thumb valueForKey:@"fillState"], @(COGridIdle));
	[self.viewer setValue:@1 forKey:@"loopCheck"];
	[self loadBook:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.other);
	[thumb setImageLoader:[self.viewer valueForKey:@"imageLoader"]];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, NSLocalizedString(@"No Bookmarks", @""));
	XCTAssertFalse(((COThumbnailCell *)thumb.cell).hasPage);
	[self loadBook:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], self.book);
}

- (void)testShelfThumbnailRapidPagingWrapsAtThePartialGridAndClickCommits
{
	[self open:[self shelfWithBooks:14] expectedPages:14];
	[self.viewer goTo:4 array:nil];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"13-14/14");
	XCTAssertEqual(thumb.grid.selectedShelfPage, 13);
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqual(thumb.grid.selectedShelfPage, 5);
	[self fillBookmarks:thumb action:^{ [thumb prev:nil]; }];
	XCTAssertEqual(thumb.grid.selectedShelfPage, 13);
	[thumb.grid selectCellAtRow:0 column:1];
	[thumb imageSelected:thumb.grid];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.nowPage, 14);
}

- (void)testBrowsingEndsAndChaptersInTheGridLeavesTheReaderOnItsOriginalPage
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	for (int section = 1; section <= 3; ++section)
		for (int i = 1; i <= 3; ++i)
			[self addImage:[NSString stringWithFormat:@"Chapters/%d/%d.png", section, i] width:600];
	[self openRecursivePhotos:[self.directory stringByAppendingPathComponent:@"Chapters"] expectedPages:9];
	[self.viewer goTo:4 array:nil];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[thumb.grid renewRows:1 columns:3];
	[thumb setValue:@3 forKey:@"now"];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	for (NSArray *step in @[
		@[@(NSLeftArrowFunctionKey), @(NSEventModifierFlagOption), @"7-9/9"],
		@[@(NSRightArrowFunctionKey), @(NSEventModifierFlagOption), @"1-3/9"],
		@[@(NSDownArrowFunctionKey), @(NSEventModifierFlagShift), @"4-6/9"],
		@[@(NSDownArrowFunctionKey), @(NSEventModifierFlagShift), @"7-9/9"],
		@[@(NSUpArrowFunctionKey), @(NSEventModifierFlagShift), @"4-6/9"]
	]) {
		[self fillBookmarks:thumb action:^{
			[thumb action:[self navigationKey:[step[0] unsignedShortValue] flags:[step[1] unsignedIntegerValue]]];
		}];
		XCTAssertEqualObjects(thumb.status.stringValue, step[2]);
		XCTAssertEqual(self.viewer.nowPage, 5);
	}
	[thumb action:[self navigationKey:'t' flags:0]];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	XCTAssertEqual(self.viewer.nowPage, 5);
}

- (void)testShelfThumbnailCancelLeavesCenterUnchanged
{
	[self open:[self shelfWithBooks:12] expectedPages:12];
	[self.viewer goTo:5 array:nil];
	for (NSNumber *key in @[@('t'), @(0x1B)]) {
		ReadingThumbnails *thumb = [self attachTestGrid];
		[thumb.grid renewRows:2 columns:3];
		[thumb setPageKey:[PreferenceController defaultKeyArray]];
		thumb.filled = [self expectationWithDescription:@"Browse without committing"];
		[thumb action:[self navigationKey:'1' flags:0]];
		[self waitForExpectationsWithTimeout:5 handler:nil];
		XCTAssertEqual(thumb.grid.selectedShelfPage, 7);
		[thumb action:[self navigationKey:key.unsignedShortValue flags:0]];
		XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
		XCTAssertEqual(self.viewer.nowPage, 6);
	}
}

- (void)testOpeningAMosaicAndDirectOpeningBothShowDirectChildrenAndTheSameSelection
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *root = [self.directory stringByAppendingPathComponent:@"Library"];
	NSString *set = [root stringByAppendingPathComponent:@"01Set"];
	for (NSString *part in @[@"A", @"B"]) {
		NSString *path = [set stringByAppendingPathComponent:part];
		XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil]);
		for (int n = 1; n <= 3; n++) [self copyBook:[NSString stringWithFormat:@"Library/01Set/%@/%d.cbz", part, n]];
	}
	[self copyBook:@"Library/01Set/C.cbz"];
	[self addImage:@"Library/02Other/page.png" width:600];
	[self open:set expectedPages:3];
	[self.viewer goTo:0 array:nil];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:2];

	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self.viewer setValue:thumb forKey:@"thumController"];
	for (NSNumber *key in @[@('o'), @(NSCarriageReturnCharacter), @(NSDownArrowFunctionKey)]) {
		if (!thumb.gridPage) [self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
		thumb.filled = nil;
		COThumbnailCell *cell = [thumb.grid cellAtRow:0 column:2];
		XCTAssertNotNil(cell.folderPreview);
		XCTAssertEqualObjects(cell.title, @"01Set");
		NSEventModifierFlags flags = key.intValue == NSDownArrowFunctionKey ? NSEventModifierFlagCommand : 0;
		[self explore:thumb action:^{ [thumb action:[self navigationKey:key.intValue flags:flags]]; } count:3];
		XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, set);
		XCTAssertEqualObjects([self folderSlots:thumb], (@[@"A", @"B", @"C.cbz"]));
		XCTAssertEqual(thumb.visibleWindow.closeCount, 0U);
		[self explore:thumb action:^{ [thumb action:[self navigationKey:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand]]; } count:2];
		XCTAssertEqual(thumb.gridPage, 1);
	}
	[self.viewer setValue:nil forKey:@"thumController"];
	[self navigate:'k' flags:0 path:set count:3];
	[self navigate:NSCarriageReturnCharacter flags:0 path:[set stringByAppendingPathComponent:@"A"] count:3];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:set count:3];
	[self.viewer goTo:1 array:nil];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:2];
	[self open:set expectedPages:3];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:set count:3];
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testReturningToTheSameFlatShelfUsesItsLatestSelection
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self open:self.directory expectedPages:2];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:2];
	[self.viewer goTo:1 array:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.other count:3];
	[self open:self.directory expectedPages:2];
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testBookmarksRemainVisibleWhenReturningToAMixedFolderWithoutSubfolders
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self addImage:@"C.png" width:600];
	[self open:self.directory expectedPages:3];
	[self.viewer addBookmarkWithPage:3];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:3];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
}

- (void)testMixedGridCanDescendAndReadALeafWithoutLosingItsProgress
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *photo = [self addImage:@"Mixed/02.png" width:600];
	NSString *leaf = [self addImage:@"Mixed/01/1.png" width:600].stringByDeletingLastPathComponent;
	[self addImage:@"Mixed/01/2.png" width:600];
	[self open:leaf expectedPages:2];
	[self.viewer goTo:1 array:nil];
	[self.viewer addBookmarkWithPage:2];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:photo.stringByDeletingLastPathComponent count:2];
	XCTAssertTrue(self.viewer.isBookShelf);
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	thumb.filled = nil;
	[self explore:thumb action:^{ [thumb action:[self navigationKey:'o' flags:0]]; } count:2];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root, leaf);
	XCTAssertEqual(thumb.visibleWindow.closeCount, 0U);
	XCTAssertEqual(thumb.gridPage, 2);
	XCTAssertEqualObjects(self.viewer.displayContext.availableBookmarks.firstObject[@"page"], @"2");
	thumb.visibleWindow.closesPanel = YES;
	[thumb action:[self navigationKey:0x1B flags:0]];
	[self.viewer setValue:nil forKey:@"thumController"];
	[self open:leaf expectedPages:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self.viewer goToFirst];
	[self.viewer addBookmarkWithPage:1];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:photo.stringByDeletingLastPathComponent count:2];
	[self open:leaf expectedPages:2];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testReadingAnImageFromADirectListingExpandsFoldersByPathAndCanSwitchBack
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *photo = [self addImage:@"Mix/02.png" width:600];
	NSString *leaf = [self addImage:@"Mix/01/1.png" width:600].stringByDeletingLastPathComponent;
	[self addImage:@"Mix/01/2.png" width:600];
	[self open:leaf expectedPages:2];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:photo.stringByDeletingLastPathComponent count:2];
	[self rememberHere];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	[self loadBook:^{ [thumb action:[self navigationKey:'i' flags:0]]; } expectedPages:3];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqualObjects([[self.viewer valueForKey:@"completeMutableArray"] lastObject], photo);
	[self loadBook:^{ [self switchback]; } expectedPages:2];
	XCTAssertEqualObjects([self.viewer coverNameAtIndex:0], @"01");
	[self loadBook:^{ [self switchback]; } expectedPages:3];
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testMixedThumbnailsSeparateThePhotoFromTheFolderAndOpenTheSelectedImage
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *root = [self addImage:@"Pair/01.png" width:600].stringByDeletingLastPathComponent;
	NSString *leaf = [self addImage:@"Pair/02/1.png" width:600].stringByDeletingLastPathComponent;
	[self addImage:@"Pair/02/2.png" width:600];
	[self open:leaf expectedPages:2];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:2];
	[self.viewer goToFirst];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	COThumbnailCell *cell = [thumb.grid cellAtRow:0 column:2];
	XCTAssertEqualObjects(cell.representedObject, @"01.png");
	XCTAssertEqualObjects(cell.title, @"");
	XCTAssertEqual(cell.positionKey, 'o');
	XCTAssertFalse(cell.paired);
	XCTAssertNil(cell.folderPreview);
	COThumbnailCell *folder = [thumb.grid cellAtRow:0 column:1];
	XCTAssertNotNil(folder.folderPreview);
	XCTAssertEqualObjects(folder.title, @"02");
	XCTAssertEqual(folder.positionKey, 'i');
	[self loadBook:^{ [thumb action:[self navigationKey:'o' flags:0]]; } expectedPages:3];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	XCTAssertFalse(self.viewer.hasSecondImage);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"01.png");
	[self.viewer co_performNextPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.parentBookName, @"02");
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:leaf count:2];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testParentShelfKeepsSwitchbackAndBookmarksSeparateFromRecursivePages
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *shelf = [self shelfWithBooks:2];
	[self addImage:@"Shelf/01/02.png" width:600];
	[self addImage:@"Shelf/02/02.png" width:600];
	NSString *a = [shelf stringByAppendingPathComponent:@"01"];
	[self openRecursivePhotos:shelf expectedPages:4];
	XCTAssertFalse(self.viewer.isBookShelf);
	[self.viewer goTo:2 array:nil];
	[self.viewer addBookmarkWithPage:3];
	[self open:a expectedPages:2];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:shelf count:2];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self.viewer addBookmarkWithPage:1];
	[self rememberHere];
	[self navigate:NSCarriageReturnCharacter flags:0 path:a count:2];
	[self loadBook:^{ [self switchback]; } expectedPages:2];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], shelf);
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self loadBook:^{ [self switchback]; } expectedPages:2];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], a);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:shelf count:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self openRecursivePhotos:shelf expectedPages:4];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testShelfBookmarkHistoryAndSwitchbackTrackTheFileAfterSortAndRename
{
	[self enableSiblingKeys];
	NSString *shelf = [self shelfWithBooks:4];
	[self open:shelf expectedPages:4];
	[self.viewer goTo:1 array:nil];
	[self.viewer addBookmarkWithPage:2];
	[self rememberHere];
	[self.viewer arrangeReaderDescending:YES page:0];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	XCTAssertFalse([self.viewer isBookmarkedPage:2]);
	[self.viewer goToFirst];
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 3);
	[self.viewer applyReaderSort:0 descending:NO page:-1];
	[self.viewer goToFirst];
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self switchback];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer arrangeReaderDescending:YES page:0];
	[self closeBook];
	NSString *moved = [shelf stringByAppendingPathComponent:@"05"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:[shelf stringByAppendingPathComponent:@"02"] toPath:moved error:nil]);
	[self open:shelf expectedPages:4];
	XCTAssertEqualObjects([self.viewer archivePathForDisplayedImageAtIndex:0], moved);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self closeBook];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:moved error:nil]);
	[self open:shelf];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
}

- (void)testShelfMarksAndReadingProgressSurviveOpeningDirectlyAndViaParent
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	[self open:self.directory expectedPages:2];
	[self.viewer addBookmarkWithPage:1];
	[self navigate:NSCarriageReturnCharacter flags:0 path:self.book count:3];
	[self.viewer goTo:1 array:nil];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self navigate:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand path:self.book count:3];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self navigate:NSDownArrowFunctionKey flags:0 path:self.other count:3];
	[self navigate:NSUpArrowFunctionKey flags:0 path:self.book count:3];
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @1);
	[self open:self.directory expectedPages:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
}

- (void)testCoverFoldStaysInsideTheLowerLeftCornerInBothCoordinateSystems
{
	for (int flipped = 0; flipped <= 1; ++flipped) {
		for (NSNumber *edge in @[@88, @40]) {
			CGFloat side = edge.doubleValue;
			NSRect cover = NSMakeRect(6, flipped ? 94 - side : 6, side, side);
			for (NSNumber *pages in @[@248, @0]) {
				NSImage *fold = [NSImage imageWithSize:NSMakeSize(100, 100) flipped:flipped drawingHandler:^BOOL(NSRect frame) {
					CODrawCoverFold(cover, pages.intValue, flipped);
					return YES;
				}];
				NSBitmapImageRep *pixels = [self bitmapForImage:fold];
				// Bitmap rows run from the top. Check the painted area without relying on a specific font raster.
				XCTAssertGreaterThan([pixels colorAtX:7 y:92].alphaComponent, 0.9);
				BOOL outside = NO, hasDigits = NO;
				for (int y = 0; y < 100; y++) {
					for (int x = 0; x < 100; x++) {
						NSColor *pixel = [pixels colorAtX:x y:y];
						if (pixel.alphaComponent < 0.5) continue;
						if (x < 6 || x >= 6 + side / 2 || y < 94 - side / 2 || y >= 94) outside = YES;
						if (pixel.redComponent < 0.45) hasDigits = YES;
					}
				}
				XCTAssertFalse(outside);
				XCTAssertEqual(hasDigits, side == 88 && pages.intValue > 0);
			}
		}
	}
}

- (void)testShelfFoldScalesWithTheCoverAndKeepsItsShapeAcrossPageCounts
{
	// Compare normalized silhouettes. The same paper can be reused, but its number must change.
	for (NSNumber *edge in @[@280, @960]) {
		NSSize size = NSMakeSize(edge.doubleValue, edge.doubleValue);
		NSRect silhouette = NSZeroRect;
		for (NSNumber *pages in @[@8, @1024, @0]) {
			NSImage *image = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect frame) {
				CODrawCoverFold(frame, pages.intValue, NO);
				return YES;
			}];
			NSBitmapImageRep *pixels = [self bitmapForImage:image];
			NSRect bounds = NSZeroRect;
			BOOL digits = NO;
			for (int y = 0; y < 100; y++) {
				for (int x = 0; x < 100; x++) {
					NSColor *pixel = [pixels colorAtX:x y:y];
					if (pixel.alphaComponent < 0.8) continue;
					bounds = NSUnionRect(bounds, NSMakeRect(x, y, 1, 1));
					if (pixel.redComponent < 0.45) digits = YES;
				}
			}
			if (NSIsEmptyRect(silhouette)) silhouette = bounds;
			XCTAssertTrue(NSEqualRects(silhouette, bounds));
			XCTAssertEqualWithAccuracy(bounds.size.width, bounds.size.height, 1);
			XCTAssertGreaterThan(bounds.size.width, 20);
			XCTAssertLessThan(bounds.size.width, 36);
			XCTAssertEqual(digits, pages.intValue > 0);
		}
	}
}

- (void)testCoverTotalsAreTheBooksPagesAndFollowTheirPathsAcrossSorts
{
	[self enableSiblingKeys];
	NSString *pdf = [self.directory stringByAppendingPathComponent:@"C.pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:[[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"]
		toPath:pdf error:nil]);
	NSString *photo = [self addImage:@"D.png" width:600];
	[self archiveWithoutImages:@"E.zip"];
	[self addImage:@"F/01.png" width:600];
	[self copyBook:@"F/02.cbz"];
	for (NSArray *args in @[@[@"G.cbz", photo], @[@"H.zip", pdf, self.book, photo]]) {
		NSString *path = [self.directory stringByAppendingPathComponent:args.firstObject];
		NSArray *files = [args subarrayWithRange:NSMakeRange(1, args.count - 1)];
		NSTask *zip = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/zip"]
			arguments:[@[@"-qj", path] arrayByAddingObjectsFromArray:files] error:nil terminationHandler:nil];
		[zip waitUntilExit];
		XCTAssertEqual(zip.terminationStatus, 0);
	}
	[self open:self.directory expectedPages:8];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	[thumb setmaxCacheCount:8];
	NSArray *counts = @[@3, @3, @3, @0, @0, @0, @1, @7];
	NSMutableArray *images = [NSMutableArray array];
	for (int i = 0; i < 8; i++) {
		[thumb showThumbnail:i+1];
		[images addObject:thumb.cell.image];
		XCTAssertEqual([(COThumbnailCell *)thumb.cell coverPageCount], [counts[i] intValue]);
		XCTAssertEqual([self.viewer coverPageCountAtIndex:i], [counts[i] intValue]);
	}
	[self.viewer arrangeReaderDescending:YES page:0];
	[self.viewer waitForInFlightLoad];
	for (int i = 0; i < 8; i++) {
		[thumb showThumbnail:i+1];
		XCTAssertEqual(thumb.cell.image, images[7-i], @"%@", thumb.cell.position.item);
		if ([thumb.cell.position.item.lastPathComponent isEqual:@"E.zip"]) {
			XCTAssertNil(thumb.cell.position.originalForFileAction);
		}
		XCTAssertEqual([(COThumbnailCell *)thumb.cell coverPageCount], [counts[7-i] intValue]);
	}
	[self open:pdf];
	XCTAssertEqual([self.viewer coverPageCountAtIndex:0], 0);
	XCTAssertNil([self.viewer coverNameAtIndex:0]);
}

- (void)testShelfChangesToReadingInsidePDFAndKeepsMixedImagesInOrder
{
	[self enableSiblingKeys];
	NSString *pdf = [self.directory stringByAppendingPathComponent:@"C.pdf"];
	NSString *source = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:source toPath:pdf error:nil]);
	[self open:self.directory];
	[self.viewer goToLast];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self waitForShelf];
	XCTAssertTrue([self.viewer.image1 isKindOfClass:COPDFImage.class]);
	[self navigate:NSCarriageReturnCharacter flags:0 path:pdf count:3];
	XCTAssertFalse(self.viewer.isBookShelf);
	XCTAssertTrue([self.viewer.image1 isKindOfClass:COPDFImage.class]);
	[self addImage:@"0.png" width:600];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:self.directory count:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	XCTAssertEqual(self.viewer.nowPage, 4);
	XCTAssertNil([self.viewer coverNameAtIndex:0]);
	XCTAssertEqualObjects([self.viewer coverNameAtIndex:3], @"C.pdf");
}

#pragma mark - Input and navigation lifetimes

- (NSDictionary *)holdCompletionForKey:(unichar)key
{
	return [self holdCompletion:^{ [self.viewer keyAction:[self navigationKey:key flags:0]]; }];
}

- (NSDictionary *)holdCompletion:(void (^)(void))action
{
	self.viewer.opened = nil;
	XCTestExpectation *ready = [self expectationWithDescription:@"Load finished before display"];
	__block NSDictionary *result;
	self.viewer.interceptLoad = ^(NSDictionary *info) {
		result = info;
		[ready fulfill];
	};
	action();
	[self waitForExpectationsWithTimeout:5 handler:nil];
	self.viewer.interceptLoad = nil;
	XCTAssertNotNil(result);
	return result;
}

- (void)checkReversalAfterDiscoveryInGrid:(BOOL)grid
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	for (NSString *name in @[@"A", @"B", @"C"]) {
		if (grid) [self loopFolder:name];
		else [self addImage:[NSString stringWithFormat:@"Siblings/%@/01.png", name] width:600];
	}
	NSString *b = [self.directory stringByAppendingPathComponent:@"Siblings/B"];
	int count = grid ? 8 : 1;
	[self open:b expectedPages:count];
	if (grid) [self.viewer goTo:3 array:nil];
	ReadingThumbnails *thumb = grid ? [self showFolderGridWithRows:3 columns:3] : nil;
	thumb.filled = nil;
	NSDictionary *held = [self holdCompletion:^{
		if (grid) [thumb next:nil];
		else [self.viewer co_performNextPage];
	}];
	XCTAssertEqualObjects([held[@"path"] lastPathComponent], @"C");
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	if (grid) XCTAssertEqual(thumb.grid.selectedShelfPage, 4);
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	if (grid) [thumb prev:nil];
	else [self.viewer prevPage];
	[self.viewer openPageLoadDidFinish:held];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
	if (self.viewer.isOpeningBook) {
		if (grid) thumb.filled = [self expectationWithDescription:@"Previous grid"];
		[self loadBook:^{} expectedPages:count];
	}
	XCTAssertEqualObjects(self.viewer.readingSequence.root.lastPathComponent, @"A");
	XCTAssertFalse(self.viewer.isOpeningBook);
	if (grid) XCTAssertEqual(thumb.grid.selectedShelfPage, 1);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testReversingWhileOpeningFromSingleGrid { [self checkReversalAfterDiscoveryInGrid:YES]; }
- (void)testReversingWhileOpeningFromSingleItemShelf { [self checkReversalAfterDiscoveryInGrid:NO]; }

- (void)testReversingWhilePreparingTheFirstGridCancelsTheReadAndPublishesTheNewGridAtOnce
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self loopFolder:@"C"];
	[self open:b expectedPages:8];
	[self.viewer goTo:3 array:nil];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:3 columns:3];
	thumb.filled = nil;
	thumb.visibleWindow.closesPanel = YES;
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	NSArray *positions = [thumb.grid.cells valueForKey:@"position"];
	NSOperationQueue *queue = [self.viewer valueForKey:@"lookaheadQueue"];
	queue.suspended = YES;
	self.viewer.opened = nil;
	self.viewer.preparing = [self expectationWithDescription:@"First grid queued"];
	[thumb next:nil];
	[self waitForExpectationsWithTimeout:5 handler:nil];
	self.viewer.preparing = nil;
	NSOperation *attempt = [self.viewer valueForKeyPath:@"siblingMove.preparation"];
	XCTAssertNotNil(attempt);
	XCTAssertFalse(attempt.finished);
	[thumb prev:nil];
	XCTAssertTrue(attempt.cancelled);
	queue.suspended = NO;
	NSDictionary *held = [self holdCompletion:^{}];
	XCTAssertEqualObjects(held[@"path"], a);
	XCTAssertEqualObjects([thumb.grid.cells valueForKey:@"position"], positions);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	XCTAssertEqual(thumb.grid.selectedShelfPage, 4);
	[self.viewer openPageLoadDidFinish:held];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqual(thumb.grid.selectedShelfPage, 1);
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-8/8");
	int displayed = 0;
	for (COThumbnailCell *cell in thumb.grid.cells) {
		if (!cell.position) continue;
		XCTAssertTrue([cell.position belongsTo:self.viewer.readingSequence]);
		XCTAssertNotNil(cell.image);
		XCTAssertNotEqual(cell.positionKey, 0);
		displayed++;
	}
	XCTAssertEqual(displayed, 8);
	[thumb action:[self navigationKey:'t' flags:0]];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqual(self.viewer.nowPage, 1);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testChoosingAVisiblePhotoSupersedesThePreparedSiblingEvenThoughSelectionClosesThePanel
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"];
	[self loopFolder:@"B"];
	[self open:a expectedPages:8];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:3 columns:3];
	thumb.filled = nil;
	thumb.visibleWindow.closesPanel = YES;
	NSDictionary *old = [self holdCompletion:^{ [thumb next:nil]; }];
	COThumbnailCell *photo = thumb.cell;
	XCTAssertEqualObjects(photo.position.item.lastPathComponent, @"03.png");
	XCTAssertNotEqual(photo.positionKey, 0);
	NSDictionary *selection = [self holdCompletion:^{ [thumb action:[self navigationKey:photo.positionKey flags:0]]; }];
	XCTAssertFalse(thumb.isVisible);
	[self.viewer openPageLoadDidFinish:old];
	XCTAssertTrue(self.viewer.isOpeningBook);
	[self.viewer openPageLoadDidFinish:selection];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"03.png");
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testClosingOriginalSizeRevokesOnlyTheMoveFromThatPanel
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self open:self.book];
	[self.viewer goToLast];
	[self.viewer waitForInFlightLoad];
	[self.viewer displayOriginalPageAtIndex:2];
	FullImagePanel *panel = [FullImagePanel new];
	panel.releasedWhenClosed = NO;
	NSScrollView *scroll = [NSScrollView new];
	scroll.documentView = [FullImageView new];
	[panel.contentView addSubview:scroll];
	[panel setTarget:self.viewer];
	[self.viewer setValue:panel forKey:@"fullImagePanel"];
	id<COOriginalActions> beforePrompt = [self.viewer actionsForOriginalPanel:panel];
	XCTAssertNotNil(beforePrompt.context);
	XCTAssertNil([self.viewer actionsForOriginalPanel:[FullImagePanel new]]);
	NSDictionary *old = [self holdCompletion:^{ [beforePrompt moveOriginalForward:YES]; }];
	[panel resignKeyWindow];
	XCTAssertNil(beforePrompt.context);
	XCTAssertTrue(self.viewer.isOpeningBook);
	id<COOriginalActions> original = [self.viewer actionsForOriginalPanel:panel];
	XCTAssertNotNil(original.context);
	[panel performClose:self];
	XCTAssertNil(original.context);
	[original moveOriginalForward:YES];
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer openPageLoadDidFinish:old];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	NSDictionary *reader = [self holdCompletion:^{ [self.viewer co_performNextPage]; }];
	[panel performClose:self];
	XCTAssertTrue(self.viewer.isOpeningBook);
	[self.viewer openPageLoadDidFinish:reader];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testPagingTheVisibleGridSupersedesAnExplicitOpenThatHasNotFinished
{
	[self enableSiblingKeys];
	NSString *root = [self loopFolder:@"A"];
	[self open:root expectedPages:8];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	thumb.filled = nil;
	NSDictionary *old = [self holdCompletion:^{ [thumb action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; }];
	XCTAssertEqualObjects([old[@"path"] lastPathComponent], @"01.cbz");
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	thumb.filled = nil;
	[self.viewer preparePresentation:[old mutableCopy]];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, root);
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-8/8");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testChoosingAnotherVisibleBookReplacesAnUnfinishedSelection
{
	[self enableSiblingKeys];
	[self open:[self loopFolder:@"A"] expectedPages:8];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	thumb.filled = nil;
	NSDictionary *old = [self holdCompletion:^{ [thumb action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; }];
	COThumbnailCell *second = [thumb.grid cellAtRow:0 column:1];
	XCTAssertEqualObjects(second.position.item.lastPathComponent, @"02.cbz");
	NSDictionary *chosen = [self holdCompletion:^{ [thumb action:[self navigationKey:second.positionKey flags:0]]; }];
	[self.viewer preparePresentation:[old mutableCopy]];
	XCTAssertTrue(self.viewer.isOpeningBook);
	[self fillBookmarks:thumb action:^{ [self.viewer preparePresentation:[chosen mutableCopy]]; }];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root.lastPathComponent, @"02.cbz");
	XCTAssertTrue(thumb.isVisible);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testResizingDuringACrossingKeepsTheVisibleSelectionAndDiscardsTheOldLayout
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"];
	[self loopFolder:@"B"];
	[self open:a expectedPages:8];
	[self.viewer goTo:3 array:nil];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:3 columns:3];
	NSDictionary *old = [self holdCompletion:^{ [thumb next:nil]; }];
	[self fillBookmarks:thumb action:^{ [thumb applyRows:1 columns:1]; }];
	[self.viewer openPageLoadDidFinish:old];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqualObjects(thumb.status.stringValue, @"4-4/8");
	XCTAssertEqual(thumb.grid.selectedShelfPage, 4);
	XCTAssertEqualObjects(thumb.cell.position.item.lastPathComponent, @"04");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testClosingTheGridCancelsAnUncommittedCrossingAndPreservesHistory
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"];
	[self loopFolder:@"B"];
	[self open:a expectedPages:8];
	[self.viewer goTo:3 array:nil];
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	for (NSNumber *key in @[@('t'), @0x1B]) {
		ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
		thumb.visibleWindow.closesPanel = YES;
		[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
		thumb.filled = nil;
		NSDictionary *held = [self holdCompletion:^{ [thumb next:nil]; }];
		[thumb action:[self navigationKey:key.intValue flags:0]];
		XCTAssertFalse(thumb.isVisible);
		XCTAssertFalse(self.viewer.isOpeningBook);
		[self.viewer openPageLoadDidFinish:held];
		XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
		XCTAssertEqual(self.viewer.nowPage, 4);
		XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
}

- (void)testCancellingAnOpenDoesNotRepairTheRenamedDestinationsHistoryOrSettings
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	[self open:self.other];
	[self.viewer goTo:1 array:nil];
	[self.viewer addBookmarkWithPage:2];
	[self closeBook];
	NSString *renamed = [self.directory stringByAppendingPathComponent:@"Renamed.zip"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:self.other toPath:renamed error:nil]);
	[self open:self.book];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	thumb.visibleWindow.closesPanel = YES;
	thumb.filled = nil;
	NSDictionary *before = [self.preferences persistentDomainForName:self.suite];
	NSDictionary *held = [self holdCompletion:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(held[@"path"], renamed);
	[thumb action:[self navigationKey:'t' flags:0]];
	[self.viewer openPageLoadDidFinish:held];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	for (NSString *key in @[@"RecentItems", @"LastPages", @"BookSettings"])
		XCTAssertTrue([before[key] ?: @[] isEqual:[self.preferences objectForKey:key] ?: @[]], @"%@", key);
	[self.viewer setValue:nil forKey:@"thumController"];
	[self.viewer goToLast];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:renamed count:3];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"].firstObject[@"temppath"], renamed);
}

- (void)testClosingTheGridWhileSearchingNeverStartsTheDelayedOpen
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"];
	[self loopFolder:@"B"];
	GatedImageLoader *loader = [self gatedLoaderForPath:a];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeSiblings = ^(NSOperation *operation) {
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self open:a expectedPages:8];
	[self.viewer goTo:3 array:nil];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	thumb.visibleWindow.closesPanel = YES;
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	NSNumber *attempt = [self.viewer valueForKey:@"openPageLoadSequence"];
	self.viewer.opened = nil;
	thumb.filled = nil;
	[thumb next:nil];
	XCTAssertTrue(self.viewer.isOpeningBook);
	[thumb action:[self navigationKey:'t' flags:0]];
	NSOperation *scan = [self.viewer valueForKey:@"siblingScan"];
	dispatch_semaphore_signal(resume);
	[scan waitUntilFinished];
	[self waitForShelf];
	loader.beforeSiblings = nil;
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects([self.viewer valueForKey:@"openPageLoadSequence"], attempt);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqual(self.viewer.nowPage, 4);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testDescendingParentOrdersTheMenuAndNavigationEvenWhenItsMenuIsRearranged
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"], *c = [self loopFolder:@"C"];
	[self addImage:@"Siblings/B1.png" width:600];
	[self open:b.stringByDeletingLastPathComponent expectedPages:4];
	[self.viewer arrangeReaderDescending:YES page:1];
	[self.viewer goTo:2 array:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:b count:8];
	COParentListing *parent = self.viewer.parentListing;
	XCTAssertTrue([parent prepareForOperation:[NSBlockOperation new]]);
	XCTAssertEqualObjects([parent.paths valueForKey:@"lastPathComponent"], (@[@"C", @"B1.png", @"B", @"A"]));
	[[self.viewer valueForKey:@"siblingScan"] waitUntilFinished];
	[self waitForShelf];
	NSArray *paths = [self.siblings.submenu.itemArray valueForKey:@"representedObject"];
	XCTAssertEqualObjects(paths, (@[c, b, a]));
	[self.siblings.submenu removeAllItems];
	[self.viewer goToLast];
	[self waitForShelf];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:a count:8];
	[self navigate:NSUpArrowFunctionKey flags:0 path:b count:8];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagOption path:c count:8];
}

- (void)testTransientParentOrderAndReadingDirectionSurviveEnteringAChildWithoutSavingSettings
{
	[self enableSiblingKeys];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	NSString *parent = [self shelfWithBooks:5];
	[self addImage:@"Shelf/03.png" width:600];
	[self open:parent expectedPages:6];
	[self.viewer changeReaderMode:3];
	[self.viewer arrangeReader:1 page:0];
	NSArray *items = self.viewer.readingSequence.items;
	NSMutableArray *folders = [items mutableCopy];
	[folders removeObject:[parent stringByAppendingPathComponent:@"03.png"]];
	NSString *selected = folders[1];
	[self.viewer goTo:(int)[items indexOfObject:selected] array:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:selected count:1];
	COParentListing *preview = self.viewer.parentListing;
	XCTAssertTrue([preview prepareForOperation:[NSBlockOperation new]]);
	XCTAssertTrue(preview.readFromLeft);
	XCTAssertEqualObjects(preview.paths, items);
	[self navigate:NSDownArrowFunctionKey flags:0 path:folders[2] count:1];
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], folders);
}

- (void)testOpeningAChildDirectlyUsesTheParentsSavedDateOrderForDiscoveryAndPreview
{
	[self enableSiblingKeys];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"], *c = [self loopFolder:@"C"];
	NSString *parent = a.stringByDeletingLastPathComponent;
	NSArray *byDate = @[b, a, c];
	for (int index = 0; index < byDate.count; ++index) {
		NSDate *date = [NSDate dateWithTimeIntervalSince1970:10000 + index * 100];
		XCTAssertTrue([NSFileManager.defaultManager setAttributes:@{NSFileModificationDate:date}
			ofItemAtPath:byDate[index] error:nil]);
	}
	[self open:parent expectedPages:3];
	[self.viewer arrangeReader:3 page:0];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, byDate);
	[self closeBook];
	[self open:b expectedPages:8];
	COParentListing *preview = self.viewer.parentListing;
	XCTAssertTrue([preview prepareForOperation:[NSBlockOperation new]]);
	XCTAssertEqualObjects(preview.paths, byDate);
	[self navigate:NSDownArrowFunctionKey flags:0 path:a count:8];
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], byDate);
}

- (void)checkLastPageInGridWithWidth:(int)width pairs:(BOOL)pairs
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	NSString *previous = [self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600, @(width)]];
	[self open:self.book];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	thumb.visibleWindow.closesPanel = YES;
	thumb.showFullGrid = YES;
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	if (!pairs) [self fillBookmarks:thumb action:^{ [thumb.spreadButton performClick:nil]; }];
	XCTAssertEqual(thumb.spreadButton.state, pairs ? NSControlStateValueOn : NSControlStateValueOff);
	thumb.filled = [self expectationWithDescription:@"Last page of previous book"];
	[self loadBook:^{ [thumb prev:nil]; } expectedPages:7];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, previous);
	XCTAssertEqual(self.viewer.co_secondImagePageIndex, 6);
	XCTAssertEqual(self.viewer.hasSecondImage, width < 1000);
	NSString *initial = thumb.status.stringValue;
	XCTAssertEqual(thumb.spreadButton.state, NSControlStateValueOn);
	XCTAssertTrue([initial hasSuffix:@"-7/7"], @"%@", initial);
	[thumb action:[self navigationKey:'t' flags:0]];
	XCTAssertFalse(thumb.isVisible);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, previous);
	thumb.visibleWindow.closeCount = 0;
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, initial);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testGridArrivesAtLastLandscapePage { [self checkLastPageInGridWithWidth:1500 pairs:NO]; }
- (void)testGridArrivesAtLastPairedPage { [self checkLastPageInGridWithWidth:600 pairs:NO]; }
- (void)testSpreadGridArrivesAtLastLandscapePage { [self checkLastPageInGridWithWidth:1500 pairs:YES]; }
- (void)testSpreadGridArrivesAtLastPairedPage { [self checkLastPageInGridWithWidth:600 pairs:YES]; }

- (void)testFilteredGridKeepsTheSpreadWhenArrivingAtTheFirstBookmark
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:1];
	[self open:self.book];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, NSLocalizedString(@"No Bookmarks", @""));
	thumb.filled = [self expectationWithDescription:@"First filtered spread"];
	[self loadBook:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	XCTAssertEqualObjects(thumb.status.stringValue, @"1/1");
	XCTAssertTrue(thumb.cell.paired);
	XCTAssertEqual(thumb.cell.pairedPosition.index, 1);
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	XCTAssertTrue(thumb.cell.paired);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testPreviousFilteredGridArrivesAtTheLastBookmarkInItsOwnOrder
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:3];
	[self.viewer addBookmarkWithPage:1];
	[self open:self.other];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:1 columns:1];
	[self fillBookmarks:thumb action:^{ [thumb showBookmarkThumbnail]; }];
	thumb.filled = [self expectationWithDescription:@"Previous book, last filtered grid"];
	[self loadBook:^{ [thumb prev:nil]; }];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqualObjects(thumb.status.stringValue, @"2/2");
	XCTAssertEqual(thumb.cell.position.index, [self.viewer.availableBookmarks.lastObject[@"page"] intValue] - 1);
	[self fillBookmarks:thumb action:^{ [self.viewer showThumbnail]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"2/2");
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testWrappingToTheLastPairKeepsFixedSlotsAndFollowsItsFirstImage
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@(COLoopWithinBook) forKey:@"loopCheck"];
	[self open:[self imageBookWithWidths:@[@600, @600, @600, @600, @600, @600, @600]] expectedPages:7];
	[self.viewer prevPage];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertEqual(self.viewer.co_secondImagePageIndex, 6);
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-7/7");
	[self fillBookmarks:thumb action:^{ [thumb.spreadButton performClick:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-6/7");
	[self fillBookmarks:thumb action:^{ [thumb.spreadButton performClick:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"1-7/7");
	COThumbnailCell *last = [thumb.grid cellAtRow:1 column:2];
	XCTAssertEqual(last.position.index, 6);
	XCTAssertFalse(last.paired);
	XCTAssertTrue(last.reading);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testAcceptedMoveSupersedesAnOpenWhileTheOldArrowRepeatAndZoomDoNot
{
	MovingShelfCanvas *view = [self movingShelfWithBooks:10];
	NSString *shelf = self.viewer.readingSequence.root;
	[self.viewer goTo:4 array:nil];
	[self waitForShelf];
	NSDictionary *first = [self holdCompletionForKey:'l'];
	XCTAssertEqualObjects([first[@"path"] lastPathComponent], @"04");
	[self.viewer keyAction:[self navigationKey:NSLeftArrowFunctionKey flags:0]];
	XCTAssertEqual(self.viewer.nowPage, 6);
	XCTAssertFalse(self.viewer.isOpeningBook);
	NSArray *history = [self.preferences arrayForKey:@"RecentItems"];
	[self.viewer openPageLoadDidFinish:first];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, shelf);
	XCTAssertEqual(self.viewer.nowPage, 6);
	XCTAssertEqualObjects([self.preferences arrayForKey:@"RecentItems"], history);

	[view advance:0.25];
	[self.viewer keyAction:[self navigationKey:NSRightArrowFunctionKey flags:0]];
	[view advance:0.25];
	[self waitForShelf];
	NSDictionary *second = [self holdCompletionForKey:'l'];
	[self.viewer keyAction:[self navigationKey:NSRightArrowFunctionKey flags:0 repeating:YES]];
	XCTAssertEqual(self.viewer.nowPage, 5);
	XCTAssertTrue(self.viewer.isOpeningBook);
	[self.viewer openPageLoadDidFinish:second];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, first[@"path"]);
	[self.viewer waitForInFlightLoad];
	[self open:self.book];
	NSDictionary *sibling = [self holdCompletionForKey:NSDownArrowFunctionKey];
	[self.viewer noScale:nil];
	XCTAssertTrue(self.viewer.isOpeningBook);
	[self.viewer openPageLoadDidFinish:sibling];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
}

- (void)testReopeningTheSameChildOnlyAcceptsTheNewestRequestAndCloseRevokesIt
{
	[self movingShelfWithBooks:10];
	[self.viewer goTo:4 array:nil];
	[self waitForShelf];
	NSDictionary *first = [self holdCompletionForKey:'l'];
	NSDictionary *second = [self holdCompletionForKey:'j'];
	NSDictionary *third = [self holdCompletionForKey:'l'];
	XCTAssertEqualObjects(first[@"path"], third[@"path"]);
	XCTAssertNotEqualObjects(first[@"sequence"], third[@"sequence"]);
	[self.viewer openPageLoadDidFinish:first];
	XCTAssertTrue(self.viewer.isOpeningBook);
	XCTAssertEqual(self.viewer.nowPage, 5);
	[self.viewer openPageLoadDidFinish:third];
	COReadingSequence *accepted = self.viewer.readingSequence;
	[self.viewer openPageLoadDidFinish:third];
	XCTAssertEqual(self.viewer.readingSequence, accepted);
	[self.viewer openPageLoadDidFinish:second];
	XCTAssertEqual(self.viewer.readingSequence.loader, third[@"loader"]);
	[self.viewer waitForInFlightLoad];
	NSDictionary *pending = [self holdCompletionForKey:NSDownArrowFunctionKey];
	[self closeBook];
	[self.viewer openPageLoadDidFinish:pending];
	XCTAssertNil(self.viewer.readingSequence);
	XCTAssertNil(self.viewer.image1);
}

- (void)testChangingTheChosenDirectoryDuringAnOpenCannotSubstituteAnotherChild
{
	[self movingShelfWithBooks:10];
	[self.viewer goTo:4 array:nil];
	[self waitForShelf];
	COReadingSequence *shelf = self.viewer.readingSequence;
	NSDictionary *request = [self holdCompletionForKey:'l'];
	NSString *chosen = request[@"path"];
	XCTAssertEqualObjects(chosen.lastPathComponent, @"04");
	NSString *moved = [self.directory stringByAppendingPathComponent:@"moved"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:chosen toPath:moved error:nil]);
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:moved toPath:chosen error:nil]);
	[self.viewer openPageLoadDidFinish:request];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqual(self.viewer.readingSequence, shelf);
	XCTAssertEqual(self.viewer.nowPage, 5);
}

- (void)testGridArrowRepeatEndsAtPanelCloseAndCanBePressedAgain
{
	[self enableSiblingKeys];
	[self open:[self shelfWithBooks:12] expectedPages:12];
	[self.viewer goTo:3 array:nil];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	NSEvent *press = [self navigationKey:NSLeftArrowFunctionKey flags:0];
	NSEvent *repeat = [self navigationKey:NSLeftArrowFunctionKey flags:0 repeating:YES];
	[self fillBookmarks:thumb action:^{ [thumb action:press]; }];
	[thumb action:[self navigationKey:'t' flags:0 repeating:YES]];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 0U);
	[thumb action:[self navigationKey:'t' flags:0]];
	XCTAssertEqual(thumb.visibleWindow.closeCount, 1U);
	for (int i = 0; i < 3; ++i) [self.viewer keyAction:repeat];
	XCTAssertEqual(self.viewer.nowPage, 4);
	[self.viewer keyAction:press];
	[self.viewer keyAction:repeat];
	XCTAssertEqual(self.viewer.nowPage, 6);
	[self.viewer endKeyPress:press];
	[self.viewer keyAction:repeat];
	XCTAssertEqual(self.viewer.nowPage, 6);
	[self.viewer keyAction:press];
	[self.viewer endKeyRepeats];
	[self.viewer keyAction:repeat];
	XCTAssertEqual(self.viewer.nowPage, 7);
	[self.viewer keyAction:[self navigationKey:'b' flags:NSEventModifierFlagOption]];
	[self.viewer keyAction:[self navigationKey:'b' flags:NSEventModifierFlagOption repeating:YES]];
	XCTAssertTrue([self.viewer isBookmarkedPage:7]);
}

- (void)testGridDoesNotOpenAHiddenSelectionOrAnUndrawnCell
{
	[self enableSiblingKeys];
	NSString *root = [self addImage:@"Mixed/01/page.png" width:600].stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
	for (int n = 2; n <= 12; ++n) [self addImage:[NSString stringWithFormat:@"Mixed/%02d.png", n] width:600];
	[self open:root expectedPages:12];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	[self fillBookmarks:thumb action:^{ [thumb next:nil]; }];
	XCTAssertEqualObjects(thumb.status.stringValue, @"7-12/12");
	XCTAssertEqual(thumb.grid.selectedShelfPage, 7);
	thumb.grid.selectedShelfPage = 1; // A stale selection outside the visible grid.
	[thumb action:[self navigationKey:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand]];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, root);
	thumb.grid.selectedShelfPage = 7;
	[self loadBook:^{ [thumb action:[self navigationKey:NSDownArrowFunctionKey flags:NSEventModifierFlagCommand]]; } expectedPages:11];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item.lastPathComponent, @"07.png");

	[self open:[self shelfWithBooks:12] expectedPages:12];
	[self.viewer goTo:5 array:nil];
	thumb = [self attachTestGrid];
	[thumb.grid renewRows:2 columns:3];
	[thumb setPageKey:[PreferenceController defaultKeyArray]];
	thumb.afterFirstCell = ^(ReadingThumbnails *grid) {
		XCTAssertEqual(grid.grid.selectedShelfPage, 6);
		XCTAssertNil(((COThumbnailCell *)[grid.grid cellAtRow:1 column:0]).position);
		[grid action:[self navigationKey:NSCarriageReturnCharacter flags:0]];
		XCTAssertFalse(self.viewer.isOpeningBook);
	};
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	XCTAssertNil(thumb.afterFirstCell);
	[self explore:thumb action:^{ [thumb action:[self navigationKey:NSCarriageReturnCharacter flags:0]]; } count:1];
	XCTAssertEqualObjects(self.viewer.displayContext.readingSequence.root.lastPathComponent, @"06");
}

- (void)testRetainingAContextMenuDoesNotKeepItsPositionOrBookAlive
{
	NSMenu *menu = [NSMenu new];
	[menu addItemWithTitle:@"Reveal" action:@selector(contextAction:) keyEquivalent:@""].tag = COThumbnailReveal;
	__weak COImageLoader *releasedLoader;
	__weak COReadingPosition *releasedPosition;
	NSMenu *tracking;
	@autoreleasepool {
		COImageLoader *loader = [[COImageLoader alloc] initWithPath:self.book readSubFolder:NO controller:nil];
		COReadingSequence *sequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:nil];
		COReadingPosition *position = [sequence positionAtIndex:0];
		releasedLoader = loader;
		releasedPosition = position;
		ReadingThumbnailMatrix *grid = [[ReadingThumbnailMatrix alloc] initWithFrame:NSMakeRect(0, 0, 210, 160)
			mode:NSRadioModeMatrix prototype:[COThumbnailCell new] numberOfRows:1 numberOfColumns:1];
		grid.cellSize = grid.frame.size;
		grid.menu = menu;
		COThumbnailCell *cell = [grid cellAtRow:0 column:0];
		cell.alternateTitle = @"0";
		cell.position = position;
		cell.image = [[NSImage alloc] initWithSize:NSMakeSize(160, 160)];
		tracking = grid.menu;
		XCTAssertNotNil(tracking);
		XCTAssertEqual([grid cellForContextItem:tracking.itemArray.firstObject], cell);
		cell.position = [sequence positionAtIndex:1];
		XCTAssertNil([grid cellForContextItem:tracking.itemArray.firstObject]);
		cell.position = nil;
		[grid resetGridOverlays];
	}
	XCTAssertNotNil(tracking.itemArray.firstObject.representedObject);
	XCTAssertNil(menu.itemArray.firstObject.representedObject);
	XCTAssertNil(releasedLoader);
	XCTAssertNil(releasedPosition);
}

- (void)testDestroyingViewsReleasesTheLastImageAndPresentationState
{
	__weak NSImage *last;
	__weak NSDictionary *drag;
	__weak NSArray *urls;
	__weak NSDictionary *appearance;
	__weak NSString *label;
	__weak AccessoryView *overlay;
	__weak CustomImageView *canvas;
	@autoreleasepool {
		CustomImageView *view = [[CustomImageView alloc] initWithFrame:NSMakeRect(0, 0, 800, 600)];
		canvas = view;
		[view setPreferences];
		drag = [view valueForKey:@"dragScrollDic"];
		urls = [view valueForKey:@"urlRectArray"];
		view.image = [[NSImage alloc] initWithSize:NSMakeSize(217, 311)];
		last = view.image;
		AccessoryView *info = [[AccessoryView alloc] initWithFrame:view.frame];
		overlay = info;
		[info setPreferences];
		[info setPageString:[NSString stringWithFormat:@"Reading %@", self.suite]];
		appearance = [info valueForKey:@"pageStringAttr"];
		label = info.pageString;
		XCTAssertNotNil(last);
		XCTAssertNotNil(drag);
		XCTAssertNotNil(urls);
		XCTAssertNotNil(appearance);
		XCTAssertNotNil(label);
	}
	XCTAssertNil(canvas);
	XCTAssertNil(overlay);
	XCTAssertNil(last);
	XCTAssertNil(drag);
	XCTAssertNil(urls);
	XCTAssertNil(appearance);
	XCTAssertNil(label);
}

- (void)testStalePositionAndContextMenuCannotActOnTheSortedOrReopenedGrid
{
	NSString *root = [self shelfWithBooks:3];
	[self open:root];
	ReadingThumbnails *thumb = [self attachTestGrid];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	COReadingPosition *old = [(COThumbnailCell *)thumb.cell position];
	XCTAssertNotNil(old);
	NSMenuItem *menu = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Add Bookmark", @"")
		action:@selector(contextAction:) keyEquivalent:@""];
	menu.representedObject = old;
	[self.viewer arrangeReaderDescending:YES page:0];
	[self fillBookmarks:thumb action:^{ [thumb setImageCells:NO]; }];
	[thumb contextAction:menu];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	XCTAssertFalse([self.viewer openPosition:old restorePage:old.index]);
	[self open:root];
	[thumb action:[self navigationKey:'h' flags:0]];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertFalse([old belongsTo:self.viewer.readingSequence]);
}

#pragma mark - Traversal and durable item identity

- (void)testDirectAndRecursivePositionsRemainIndependentInAMixedFolder
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	NSString *leaf = [self addImage:@"Mix/01/a.png" width:600].stringByDeletingLastPathComponent;
	NSString *folder = leaf.stringByDeletingLastPathComponent;
	[self addImage:@"Mix/01/b.png" width:605];
	[self addImage:@"Mix/02.png" width:610];
	[self openRecursivePhotos:folder expectedPages:3];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer addBookmark];
	[self open:leaf expectedPages:2];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:folder count:2];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	[self.viewer addBookmark];
	[self.viewer goTo:1 array:nil];
	[self.viewer addBookmark];
	[self open:leaf expectedPages:2];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:folder count:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @1);
	[self openRecursivePhotos:folder expectedPages:3];
	XCTAssertTrue(self.viewer.readingSequence.recursive);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	XCTAssertTrue([self.viewer isBookmarkedPage:2]);
	[self.viewer setValue:@NO forKey:@"readSubFolder"];
	[self open:folder expectedPages:2];
	XCTAssertFalse(self.viewer.readingSequence.recursive);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 2U);
}

- (void)followBookmarkForward:(BOOL)forward book:(NSString *)path page:(int)page
{
	self.viewer.opened = nil;
	[self.viewer keyAction:[self navigationKey:forward ? 'b' : 'B' flags:forward ? 0 : NSEventModifierFlagShift]];
	[self waitForBookmarkInBook:path page:page];
}

- (void)waitForBookmarkInBook:(NSString *)path page:(int)page
{
	// An unavailable candidate can finish a load without publishing a book.
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
	while (self.viewer.isOpeningBook && deadline.timeIntervalSinceNow > 0)
		[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
	XCTAssertFalse(self.viewer.isOpeningBook);
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, path);
	XCTAssertEqual(self.viewer.nowPage, page);
}

- (NSMenu *)bookmarkMenu
{
	self.viewer.opened = nil;
	NSMenu *menu = [[(id)NSApp.delegate valueForKey:@"bookmarkMenuItem"] copy];
	menu.delegate = self.viewer;
	for (NSMenuItem *item in menu.itemArray) {
		if (item.action == @selector(performViewerMenuAction:)) {
			item.target = self.viewer;
			item.keyEquivalent = @"";
		}
	}
	[self.viewer setValue:menu forKey:@"bookmarkMenuItem"];
	return menu;
}

- (void)testWindowlessBookmarkKeysStartAtEitherEndBeforeTheMenuHasOpened
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:3];
	[self.viewer addBookmarkWithPage:2];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:3];
	[self.viewer addBookmarkWithPage:1];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	NSWindow *host = [self makeShortcutWindow];
	[host close];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	NSMenu *menu = [self bookmarkMenu];
	NSMenu *original = [(id)NSApp.delegate valueForKey:@"bookmarkMenuItem"];
	NSMenuItem *parent = COTestParentItem(original);
	XCTAssertNotNil(parent);
	if (!parent) return;
	@try {
		parent.submenu = menu;
		XCTAssertFalse(host.visible);
		XCTAssertNil(NSApp.keyWindow);
		[NSApp sendEvent:[self navigationKey:'b' flags:0]];
		[self waitForBookmarkInBook:self.book page:2];
		XCTAssertTrue(host.visible);
		[host keyDown:[self navigationKey:'b' flags:0 repeating:YES]];
		XCTAssertEqual(self.viewer.nowPage, 2);
		[self followBookmarkForward:YES book:self.book page:3];
		[self followBookmarkForward:YES book:self.other page:1];
		[host close];
		XCTAssertFalse(host.visible);
		[NSApp sendEvent:[self navigationKey:'B' flags:NSEventModifierFlagShift]];
		[self waitForBookmarkInBook:self.other page:3];
		XCTAssertTrue(host.visible);
		[self followBookmarkForward:NO book:self.other page:1];
		XCTAssertEqual(self.viewer.resumePrompts, 0);
	} @finally {
		[host close];
		parent.submenu = original;
		[self.viewer setValue:nil forKey:@"window"];
		[self.viewer setValue:nil forKey:@"bookmarkMenuItem"];
	}
}

- (void)testWindowlessResumeUsesAdditionalKeysBeforeOpeningAnyMenu
{
	[self enableSiblingKeys];
	[self open:self.book];
	NSWindow *host = [self makeShortcutWindow];
	[host close];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	[self.viewer setValue:@[@{@"key":@"u", @"modifier":@0, @"action":@48}] forKey:@"keyArray"];
	NSMenu *menu = [self bookmarkMenu];
	NSMenu *original = [(id)NSApp.delegate valueForKey:@"bookmarkMenuItem"];
	NSMenuItem *parent = COTestParentItem(original);
	XCTAssertNotNil(parent);
	if (!parent) return;
	@try {
		parent.submenu = menu;
		XCTAssertNil(NSApp.keyWindow);
		COViewerCommand *resume = [self.viewer.displayActions commandForAction:COViewerResume];
		XCTAssertEqual(resume.surface, COInputApplication);
		XCTAssertEqual(resume.state, COCommandReady);
		NSPanel *settings = [NSPanel new];
		NSSearchField *field = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)];
		settings.contentView = field;
		NSModalSession session = [NSApp beginModalSessionForWindow:settings];
		@try {
			[settings makeFirstResponder:field];
			XCTAssertEqual([self.viewer.displayActions commandForAction:COViewerResume].state, COCommandUnavailable);
			XCTAssertFalse([menu performKeyEquivalent:[self navigationKey:'u' flags:0]]);
			XCTAssertFalse(self.viewer.isOpeningBook);
		} @finally {
			[NSApp endModalSession:session];
			[settings orderOut:nil];
		}
		XCTAssertFalse([menu performKeyEquivalent:[self navigationKey:'u' flags:0 repeating:YES]]);
		[NSApp sendEvent:[self navigationKey:'u' flags:0]];
		XCTAssertTrue(self.viewer.isOpeningBook);
		if (self.viewer.isOpeningBook) {
			[self waitForBookmarkInBook:self.book page:1];
			XCTAssertTrue(host.visible);
		}
	} @finally {
		[host close];
		parent.submenu = original;
		[self.viewer setValue:nil forKey:@"window"];
		[self.viewer setValue:nil forKey:@"bookmarkMenuItem"];
	}
}

- (void)testWindowlessBookmarkMenuOpensOnlyTheFirstAvailablePageAndNeverShowsAnEmptyWindow
{
	[self enableSiblingKeys];
	NSMenu *menu = [self bookmarkMenu];
	NSMenuItem *next = [menu itemWithTag:COViewerNextBookmark];
	NSMenuItem *previous = [menu itemWithTag:COViewerPreviousBookmark];
	XCTAssertFalse([self.viewer validateMenuItem:next]);
	XCTAssertFalse([self.viewer validateMenuItem:previous]);
	XCTAssertFalse([menu performKeyEquivalent:[self navigationKey:'b' flags:0]]);
	NSMutableDictionary *books = [NSMutableDictionary dictionary];
	for (NSString *path in @[self.book, self.other]) {
		books[path.lastPathComponent] = @{@"alias":[self.viewer aliasDataFromPath:path], @"temppath":path,
			@"bookmarks":@[@{@"name":@"saved", @"page":@2}]};
	}
	[self.preferences setObject:books forKey:@"BookSettings"];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.book error:nil]);
	BookmarkOpeningWindow *window = [BookmarkOpeningWindow new];
	[self.viewer setValue:window forKey:@"window"];
	[menu update];
	XCTAssertTrue(next.enabled);
	XCTAssertTrue(previous.enabled);
	XCTAssertFalse([menu itemWithTag:10].enabled);
	[self.viewer menuWillOpen:menu];
	XCTAssertEqualObjects(next.keyEquivalent, @"b");
	XCTAssertEqual(next.keyEquivalentModifierMask, 0U);
	XCTAssertEqualObjects(previous.keyEquivalent, @"b");
	XCTAssertEqual(previous.keyEquivalentModifierMask, NSEventModifierFlagShift);
	[self.viewer menuDidClose:menu];
	[menu performActionForItemAtIndex:[menu indexOfItem:next]];
	[self waitForBookmarkInBook:self.other page:2];
	XCTAssertEqual(window.presentations, 1U);
	XCTAssertEqual(menu.itemArray.lastObject.action, @selector(goBookmark:));
	[self closeBook];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.other error:nil]);
	window.presentations = 0;
	[self.viewer setValue:window forKey:@"window"];
	[menu update];
	NSUInteger before = self.viewer.finishedLoads;
	[menu performActionForItemAtIndex:[menu indexOfItem:previous]];
	[self waitForBookmarkInBook:nil page:self.viewer.nowPage];
	XCTAssertEqual(self.viewer.finishedLoads - before, 2U);
	XCTAssertEqual(window.presentations, 0U);
	XCTAssertNil(self.viewer.image1);
	[self.viewer setValue:nil forKey:@"window"];
	[self.viewer setValue:nil forKey:@"bookmarkMenuItem"];
}

- (void)testWindowlessBookmarkShortcutsUseCommonBindingsAndRespectOtherWindows
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:2];
	[self closeBook];
	NSArray *bindings = @[@{@"key":@"x", @"modifier":@0, @"action":@6}, @{@"key":@"y", @"modifier":@0, @"action":@6}];
	[self.viewer setValue:bindings forKey:@"keyArray"];
	[self.viewer setValue:@[@{@"key":@"x", @"modifier":@0, @"action":@7}] forKey:@"keyArrayMode2"];
	[self.viewer setValue:@1 forKey:@"fitScreenMode"];
	NSMenu *menu = [self bookmarkMenu];
	NSMenuItem *next = [menu itemWithTag:COViewerNextBookmark];
	XCTAssertTrue([self.viewer validateMenuItem:next]);
	[self.viewer menuWillOpen:menu];
	XCTAssertEqualObjects(next.keyEquivalent, @"x");
	[self.viewer menuDidClose:menu];
	XCTAssertEqualObjects(next.keyEquivalent, @"");
	XCTAssertFalse([menu performKeyEquivalent:[self navigationKey:'b' flags:0]]);
	XCTAssertFalse([menu performKeyEquivalent:[self navigationKey:'x' flags:0 repeating:YES]]);
	NSPanel *panel = [NSPanel new];
	NSModalSession session = [NSApp beginModalSessionForWindow:panel];
	@try {
		XCTAssertFalse([self.viewer validateMenuItem:next]);
		[self.viewer menuWillOpen:menu];
		XCTAssertEqualObjects(next.keyEquivalent, @"");
		[self.viewer menuDidClose:menu];
		XCTAssertFalse([menu performKeyEquivalent:[self navigationKey:'y' flags:0]]);
		XCTAssertFalse(self.viewer.isOpeningBook);
	} @finally {
		[NSApp endModalSession:session];
		[panel orderOut:nil];
	}
	XCTAssertTrue([menu performKeyEquivalent:[self navigationKey:'y' flags:0]]);
	[self waitForBookmarkInBook:self.book page:2];
	[self.viewer setValue:nil forKey:@"bookmarkMenuItem"];
}

- (void)testWindowlessBookmarkDoesNotReplaceANewerOpen
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:3];
	[self closeBook];
	NSDictionary *pending = [self holdCompletionForKey:'b'];
	XCTAssertEqualObjects(pending[@"path"], self.book);
	[self open:self.other];
	self.viewer.opened = nil;
	[self.viewer openPageLoadDidFinish:pending];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testBookmarkKeysCycleThroughBooksInEditorOrderAndPagesInReadingOrder
{
	[self enableSiblingKeys];
	NSString *two = [self copyBook:@"Book 2.zip"];
	NSString *ten = [self.directory stringByAppendingPathComponent:@"Elsewhere/Book 10.pdf"];
	NSString *sample = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:ten.stringByDeletingLastPathComponent
		withIntermediateDirectories:YES attributes:nil error:nil]);
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:sample toPath:ten error:nil]);
	[self open:ten];
	[self.viewer addBookmarkWithPage:2];
	[self open:two];
	[self.viewer addBookmarkWithPage:3];
	[self.viewer addBookmarkWithPage:1];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:2];
	[self.viewer setValue:@(COLoopStop) forKey:@"loopCheck"];
	[self.viewer setValue:@0 forKey:@"goToLastPageMode"];
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	thumb.visibleWindow.closesPanel = YES;
	thumb.visibleWindow.closeCount = 1;
	[self.viewer setValue:thumb forKey:@"thumController"];
	[self.preferences setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	[self followBookmarkForward:YES book:self.book page:2];
	[self followBookmarkForward:YES book:two page:1];
	[self followBookmarkForward:YES book:two page:3];
	[self followBookmarkForward:YES book:ten page:2];
	[self followBookmarkForward:YES book:self.book page:2];
	[self followBookmarkForward:NO book:ten page:2];
	[self followBookmarkForward:NO book:two page:3];
	[self followBookmarkForward:NO book:two page:1];
	[self followBookmarkForward:NO book:self.book page:2];
	XCTAssertEqual(self.viewer.resumePrompts, 0);
	XCTAssertEqual(thumb.showCount, 0U);
	[self.viewer setValue:nil forKey:@"thumController"];
}

- (void)testBookmarkKeysWrapLocallyAndIgnoreDeletedSavedMarks
{
	[self enableSiblingKeys];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:3];
	[self.viewer addBookmarkWithPage:1];
	[self open:self.other];
	[self open:self.book];
	COReadingSequence *sequence = self.viewer.readingSequence;
	[self followBookmarkForward:NO book:self.book page:3];
	[self followBookmarkForward:YES book:self.book page:1];
	[self.viewer removeBookmarkWithPage:3];
	[self followBookmarkForward:YES book:self.book page:1];
	[self followBookmarkForward:NO book:self.book page:1];
	[self.viewer removeBookmarkWithPage:1];
	[self.viewer goTo:1 array:nil];
	[self.viewer waitForInFlightLoad];
	[self followBookmarkForward:NO book:self.book page:2];
	XCTAssertEqual(sequence, self.viewer.readingSequence);
}

- (void)testBookmarkCycleSkipsUnavailableBooksAndPagesWithoutChangingThem
{
	[self enableSiblingKeys];
	NSString *missing = [self copyBook:@"C.zip"], *last = [self copyBook:@"D.zip"];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:2];
	[self open:missing];
	[self.viewer addBookmarkWithPage:1];
	[self open:last];
	[self.viewer addBookmarkWithPage:2];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:1];
	NSMutableDictionary *books = [[self.preferences dictionaryForKey:@"BookSettings"] mutableCopy];
	NSMutableDictionary *invalid = [books[@"B.zip"] mutableCopy];
	invalid[@"bookmarks"] = @[@{@"name":@"past end", @"page":@9}, @{@"name":@"lost", @"page":@1, @"unresolvedImagePage":@YES}];
	books[@"B.zip"] = invalid;
	[self.preferences setObject:books forKey:@"BookSettings"];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:missing error:nil]);
	[self followBookmarkForward:YES book:last page:2];
	[self followBookmarkForward:NO book:self.book page:1];
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"][@"B.zip"], invalid);
	XCTAssertEqualObjects([self.preferences dictionaryForKey:@"BookSettings"][@"C.zip"], books[@"C.zip"]);
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:last error:nil]);
	COReadingSequence *sequence = self.viewer.readingSequence;
	[self followBookmarkForward:YES book:self.book page:1];
	XCTAssertEqual(self.viewer.readingSequence, sequence);
}

- (void)testBookmarkMenusEnableBothDirectionsFromAnUnmarkedBook
{
	[self enableSiblingKeys];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:2];
	[self open:self.book];
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	for (int tag = 6; tag <= 7; tag++) {
		item.tag = tag;
		XCTAssertTrue([self.viewer validateMenuItem:item]);
	}
	[self.viewer setValue:nil forKey:@"window"];
	[self followBookmarkForward:YES book:self.other page:2];
	[self.viewer setValue:window forKey:@"window"];
	for (int tag = 6; tag <= 7; tag++) {
		item.tag = tag;
		XCTAssertFalse([self.viewer validateMenuItem:item]);
	}
	[self.viewer setValue:nil forKey:@"window"];
}

- (void)testBookmarkCycleDistinguishesAFolderFromItsPhotosAndFollowsMovedItems
{
	[self enableSiblingKeys];
	NSString *folder = [self imageFolderWithWidths:@[@600, @610, @620]];
	NSString *photo = [folder stringByAppendingPathComponent:@"2.png"];
	[self open:folder];
	[self.viewer addBookmarkWithPage:3];
	[self.viewer addBookmarkWithPage:1];
	[self openPhoto:photo expectedPages:3];
	[self.viewer addBookmark];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:1];
	// A new first image invalidates all stored numbers in both lists.
	[self addImage:@"A/0.png" width:590];
	[self followBookmarkForward:YES book:folder page:2];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self assertCenteredShelfIndex:1];
	[self followBookmarkForward:YES book:folder page:4];
	[self followBookmarkForward:YES book:folder page:3];
	XCTAssertTrue(self.viewer.readingSequence.loader.isPhotoSequence);
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:0].item, photo);
	[self followBookmarkForward:NO book:folder page:4];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self assertCenteredShelfIndex:3];
	[self followBookmarkForward:NO book:folder page:2];
	[self followBookmarkForward:NO book:self.other page:1];
}

- (void)testBookmarkCycleChecksTheIdentityOfTheDestinationBeforeDisplayingIt
{
	[self enableSiblingKeys];
	NSString *folder = [self imageFolderWithWidths:@[@600, @610, @620]];
	[self open:folder];
	[self.viewer addBookmarkWithPage:2];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:3];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:1];
	[self followBookmarkForward:YES book:self.other page:3];
	NSDictionary *pending = [self holdCompletionForKey:'b'];
	XCTAssertEqualObjects(pending[@"path"], folder);
	NSString *item = [folder stringByAppendingPathComponent:@"2.png"];
	NSString *away = [self.directory stringByAppendingPathComponent:@"away.png"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:item toPath:away error:nil]);
	[self addImage:@"A/2.png" width:650];
	[self.viewer openPageLoadDidFinish:pending];
	[self waitForBookmarkInBook:self.book page:1];
}

- (void)testBookmarkCycleUsesTheRestoredFolderShuffleAndPreservesBookSpreads
{
	[self enableSiblingKeys];
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	NSString *folder = [self loopFolder:@"Shelf"];
	[self open:folder expectedPages:8];
	[self.viewer arrangeReader:1 page:0];
	NSArray *order = self.viewer.readingSequence.items;
	[self.viewer addBookmarkWithPage:6];
	[self.viewer addBookmarkWithPage:2];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:2];
	[self followBookmarkForward:YES book:self.book page:2];
	[self followBookmarkForward:YES book:folder page:2];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	[self assertCenteredShelfIndex:1];
	[self followBookmarkForward:NO book:self.book page:2];
	XCTAssertTrue(self.viewer.hasSecondImage);
	[self followBookmarkForward:NO book:folder page:6];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	[self assertCenteredShelfIndex:5];
}

- (void)testLateBookmarkArrivalCannotOverrideReversalOrAnotherSelection
{
	[self enableSiblingKeys];
	NSString *third = [self copyBook:@"C.zip"];
	[self open:third];
	[self.viewer addBookmarkWithPage:3];
	[self open:self.other];
	[self.viewer addBookmarkWithPage:2];
	[self open:self.book];
	[self.viewer addBookmarkWithPage:1];
	NSDictionary *old = [self holdCompletionForKey:'b'];
	XCTAssertEqualObjects(old[@"path"], self.other);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.book);
	[self followBookmarkForward:NO book:third page:3];
	[self.viewer openPageLoadDidFinish:old];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, third);
	old = [self holdCompletionForKey:'b'];
	[self.viewer goTo:1 array:nil];
	[self.viewer openPageLoadDidFinish:old];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, third);
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse(self.viewer.isOpeningBook);
}

- (void)testMixedBookmarksFollowTheChildThroughSortEditorRenameAndReplacement
{
	[self enableSiblingKeys];
	NSString *child = [self addImage:@"Mix/01/a.png" width:600].stringByDeletingLastPathComponent;
	NSString *folder = child.stringByDeletingLastPathComponent;
	[self addImage:@"Mix/02.png" width:605];
	[self addImage:@"Mix/03/b.png" width:610];
	[self open:folder];
	[self.viewer addBookmark];
	[self.viewer arrangeReaderDescending:YES page:0];
	XCTAssertEqualObjects([self.viewer positionAtIndex:self.viewer.nowPage - 1].item, child);
	[self.viewer goTo:1 array:nil];
	XCTAssertNil([self.viewer bookmarkPageForward:NO]);
	[self.viewer nextBookmark];
	XCTAssertEqual(self.viewer.nowPage, 3);
	XCTAssertEqualObjects([self.viewer coverNameAtIndex:2], @"01");
	[self open:self.book];
	NSString *renamed = [folder stringByAppendingPathComponent:@"04"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:child toPath:renamed error:nil]);
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self openFirstBookmarkInEditorExpectingPages:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, folder);
	XCTAssertFalse(self.viewer.readingSequence.recursive);
	XCTAssertEqual(self.viewer.nowPage, 1);
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	[self open:self.other];
	NSString *outside = [self.directory stringByAppendingPathComponent:@"Original"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:renamed toPath:outside error:nil]);
	[self addImage:@"Mix/04/replacement.png" width:600];
	[self openFirstBookmarkInEditorExpectingPages:3];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, self.other);
	[self.viewer setValue:@NO forKey:@"readSubFolder"];
	[self open:folder];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	XCTAssertEqual(self.viewer.bookmarkArray.count, 1U);
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
}

- (void)testAnExplicitBookmarkPageEditFollowsTheNewItemAndRejectsItsReplacement
{
	[self enableSiblingKeys];
	NSString *root = [self imageFolderWithWidths:@[@600, @610, @620]];
	[self open:root];
	[self.viewer addBookmark];
	NSTableColumn *page = [[NSTableColumn alloc] initWithIdentifier:@"page"];
	[self.marks addTableColumn:page];
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		[marks.dataSource tableView:marks setObjectValue:@3 forTableColumn:page row:0];
		return YES;
	};
	[self.viewer editBookmark:nil];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self.viewer arrangeReaderDescending:YES page:0];
	XCTAssertTrue([self.viewer isBookmarkedPage:1]);
	XCTAssertFalse([self.viewer isBookmarkedPage:3]);
	NSString *original = [root stringByAppendingPathComponent:@"3.png"];
	NSString *moved = [self.directory stringByAppendingPathComponent:@"elsewhere.png"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:original toPath:moved error:nil]);
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:moved toPath:original error:nil]);
	[self.viewer goTo:1 array:nil];
	[self.viewer backBookmark];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
	XCTAssertFalse([self.viewer removeBookmarkWithPage:1]);
	XCTAssertEqual(self.viewer.availableBookmarks.count, 0U);
	XCTAssertEqual(self.viewer.bookmarkArray.count, 1U);
}

- (void)testDirectTraversalSurvivesSiblingRetryAndBothContinuousReadingModes
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	for (NSString *series in @[@"A", @"B"]) for (NSString *part in @[@"X", @"Y"]) {
		for (int n = 1; n <= 3; ++n)
			[self addImage:[NSString stringWithFormat:@"Lib/%@/%@/%d.png", series, part, n] width:600];
	}
	[self archiveWithoutImages:@"Lib/Ab.zip"];
	NSString *root = [self.directory stringByAppendingPathComponent:@"Lib"];
	NSString *a = [root stringByAppendingPathComponent:@"A"], *b = [root stringByAppendingPathComponent:@"B"];
	[self open:a expectedPages:2];
	[self navigate:NSDownArrowFunctionKey flags:0 path:b loads:2];
	XCTAssertEqual(self.viewer.pageCount, 2);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:3];
	[self.viewer goToFirst];
	[self navigate:NSCarriageReturnCharacter flags:0 path:a count:2];
	[self navigate:NSDownArrowFunctionKey flags:0 path:b loads:2];
	XCTAssertEqual(self.viewer.pageCount, 2);
	[self navigate:NSUpArrowFunctionKey flags:0 path:a loads:2];
	for (int mode = 1; mode <= 2; ++mode) {
		[self.viewer setValue:@(mode) forKey:@"loopCheck"];
		[self.viewer goToLast];
		[self navigate:NSLeftArrowFunctionKey flags:0 path:b loads:2];
		XCTAssertEqual(self.viewer.pageCount, 2);
		[self.viewer goToFirst];
		[self navigate:NSRightArrowFunctionKey flags:0 path:a loads:2];
		XCTAssertEqual(self.viewer.pageCount, 2);
		XCTAssertFalse(self.viewer.readingSequence.recursive);
	}
}

- (void)testAnEmptyDrawingHasNoFileOrBookmarkAndDoesNotMarkTheFirstRealImage
{
	[self enableSiblingKeys];
	NSString *folder = [self.directory stringByAppendingPathComponent:@"Empty"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	[self open:folder expectedPages:1];
	XCTAssertEqual(self.viewer.readingSequence.items.count, 0U);
	XCTAssertNil([self.viewer.readingSequence.loader itemPathAtIndex:0]);
	XCTAssertNil([self.viewer.readingSequence.loader openablePathAtIndex:0]);
	[self assertSide:COShelfLeft displaysIndex:-1];
	[self assertSide:COShelfRight displaysIndex:-1];
	[self.viewer keyAction:[self navigationKey:'b' flags:NSEventModifierFlagOption]];
	[self.viewer addBookmarkWithPage:1];
	XCTAssertEqual(self.viewer.bookmarkArray.count, 0U);
	[self open:self.book];
	[self addImage:@"Empty/new.png" width:600];
	[self open:folder expectedPages:1];
	XCTAssertFalse([self.viewer isBookmarkedPage:1]);
}

- (void)testTrashConfirmationRejectsAReplacementAtTheSamePath
{
	COOriginalFile *original = [[COOriginalFile alloc] initWithPath:self.book];
	XCTAssertTrue(original.isUnchanged);
	NSString *moved = [self.directory stringByAppendingPathComponent:@"original.zip"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:self.book toPath:moved error:nil]);
	XCTAssertFalse(original.isUnchanged);
	[self copyBook:@"A.zip"];
	XCTAssertFalse(original.isUnchanged);
	XCTAssertTrue([NSFileManager.defaultManager fileExistsAtPath:self.book]);
}

- (void)testSparseAndDeepChildrenAreNotLostWhenThePreviewSearchIsBounded
{
	[self enableSiblingKeys];
	NSString *child = [self addImage:@"Library/Z/zz.png" width:600].stringByDeletingLastPathComponent;
	NSString *root = child.stringByDeletingLastPathComponent;
	NSFileManager *manager = NSFileManager.defaultManager;
	for (int i = 0; i < 4096; ++i) {
		@autoreleasepool {
			NSString *path = [child stringByAppendingPathComponent:[NSString stringWithFormat:@"%04d.txt", i]];
			if (![manager createFileAtPath:path contents:NSData.data attributes:nil]) { XCTFail(@"fixture"); return; }
		}
	}
	NSString *deep = @"Library/A";
	for (int i = 0; i < 34; ++i) deep = [deep stringByAppendingPathComponent:@"X"];
	[self addImage:[deep stringByAppendingPathComponent:@"z.png"] width:600];
	[self open:child expectedPages:1];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:2];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertEqualObjects([self.viewer positionAtIndex:1].item, child);
	XCTAssertNotNil([self.viewer.readingSequence.loader itemAtIndex:1 allowPlaceholder:NO]);
	[self.viewer goToFirst];
	[self navigate:NSCarriageReturnCharacter flags:0 path:[root stringByAppendingPathComponent:@"A"] count:1];
}

- (void)testSubfolderSettingKeepsAllShelfLevelsAndRespectsLoopAndSiblingOrder
{
	[self enableSiblingKeys];
	[self.viewer setValue:@YES forKey:@"readSubFolder"];
	[self.viewer setValue:@1 forKey:@"loopCheck"];
	NSString *root = [self.directory stringByAppendingPathComponent:@"Books"];
	NSString *a = [root stringByAppendingPathComponent:@"A"], *b = [root stringByAppendingPathComponent:@"B"];
	for (NSString *folder in @[a, b]) {
		XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil]);
		for (int i = 1; i <= 3; i++) [self copyBook:[NSString stringWithFormat:@"Books/%@/%d.cbz", folder.lastPathComponent, i]];
	}
	[self open:root expectedPages:2];
	XCTAssertTrue(self.viewer.isBookShelf);
	[self navigate:NSCarriageReturnCharacter flags:0 path:a count:3];
	[self.viewer goTo:1 array:nil];
	[self navigate:NSCarriageReturnCharacter flags:0 path:[a stringByAppendingPathComponent:@"2.cbz"] count:3];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:a count:3];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer goToLast];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:b count:3];
	[self navigate:NSUpArrowFunctionKey flags:0 path:a count:3];
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:root count:2];
	XCTAssertEqual(self.viewer.nowPage, 1);
}

- (void)testSubfolderItemCountMatchesDirectEntriesAndStaysOffBooksAndImages
{
	NSFileManager *manager = NSFileManager.defaultManager;
	NSString *root = [self.directory stringByAppendingPathComponent:@"ShelfCount"];
	NSString *sub = [root stringByAppendingPathComponent:@"SubA"];
	XCTAssertTrue([manager createDirectoryAtPath:sub withIntermediateDirectories:YES attributes:nil error:nil]);
	[self addImage:@"ShelfCount/SubA/01.png" width:600];
	[self addImage:@"ShelfCount/SubA/02.png" width:600];
	[self copyBook:@"ShelfCount/SubA/03.cbz"];
	[self addImage:@"ShelfCount/SubA/Nested/a.png" width:600];
	[self addImage:@"ShelfCount/SubA/Nested/b.png" width:600];
	[self addImage:@"ShelfCount/SubA/Nested/c.png" width:600];
	[self addImage:@"ShelfCount/SubA/.hidden/h.png" width:600];
	XCTAssertTrue([manager createDirectoryAtPath:[sub stringByAppendingPathComponent:@"Empty"]
		withIntermediateDirectories:YES attributes:nil error:nil]);
	XCTAssertTrue([manager createFileAtPath:[sub stringByAppendingPathComponent:@"note.txt"]
		contents:NSData.data attributes:nil]);
	[self copyBook:@"ShelfCount/Book.cbz"];
	[self addImage:@"ShelfCount/Photo.png" width:600];

	[self open:root expectedPages:3];
	NSArray *items = self.viewer.readingSequence.items;
	NSUInteger subIndex = [items indexOfObject:sub];
	NSUInteger bookIndex = [items indexOfObject:[root stringByAppendingPathComponent:@"Book.cbz"]];
	NSUInteger photoIndex = [items indexOfObject:[root stringByAppendingPathComponent:@"Photo.png"]];
	XCTAssertNotEqual(subIndex, NSNotFound);
	XCTAssertNotEqual(bookIndex, NSNotFound);
	XCTAssertNotEqual(photoIndex, NSNotFound);

	COFolderPreview *folder = [self.viewer folderPreviewAtIndex:(int)subIndex inView:self.canvas];
	XCTAssertNotNil(folder);
	XCTAssertNil([self.viewer folderPreviewAtIndex:(int)bookIndex inView:self.canvas]);
	XCTAssertNil([self.viewer folderPreviewAtIndex:(int)photoIndex inView:self.canvas]);
	NSOperationQueue *queue = [self.viewer valueForKeyPath:@"folderPreviews.queue"];
	[queue waitUntilAllOperationsAreFinished];
	[self waitForShelf];
	XCTAssertEqualObjects(folder.itemCount, @4);

	[self open:sub expectedPages:4];
	XCTAssertEqual(self.viewer.pageCount, 4);
}

- (void)testSubfolderCaptionDrawsCountAndDropsItInNarrowBounds
{
	COShelfSlideLayer *tile = [COShelfSlideLayer layer];
	NSImage *image = [self solidThumbnailWithWidth:120];
	void (^layout)(NSString *, NSNumber *, CGFloat) = ^(NSString *name, NSNumber *count, CGFloat width) {
		[tile layoutImage:image artwork:(COShelfArtwork){ .itemCount = count } pages:0
			inRect:NSMakeRect(20, 80, 160, 200) title:name width:width
			key:'k' keyAlpha:1 keySpace:1 ink:NSColor.whiteColor selected:NO];
	};
	layout(@"旅行2025", @24, 240);
	CALayer *title = tile.sublayers[1], *count = tile.sublayers[2], *cap = tile.sublayers.lastObject;
	XCTAssertFalse(title.hidden);
	XCTAssertFalse(count.hidden);
	XCTAssertNotNil(count.contents);
	XCTAssertGreaterThan(NSMinX(count.frame), NSMaxX(title.frame));
	XCTAssertLessThan(NSMaxX(cap.frame), NSMinX(title.frame));

	id cached = count.contents;
	layout(@"とても長いサブフォルダの名前で中央が省略されるケース", @24, 240);
	XCTAssertFalse(count.hidden);
	XCTAssertEqual(count.contents, cached);

	layout(@"空フォルダ", @0, 240);
	XCTAssertFalse(count.hidden);
	XCTAssertNotNil(count.contents);
	XCTAssertNotEqual(count.contents, cached);

	layout(@"旅行2025", nil, 240);
	XCTAssertTrue(count.hidden);
	XCTAssertNil(count.contents);

	layout(@"旅行2025", @24, 52);
	XCTAssertTrue(count.hidden);

	tile.contentsScale = 2;
	layout(@"旅行2025", @24, 240);
	XCTAssertFalse(count.hidden);
	XCTAssertEqual(count.contentsScale, 2);
	XCTAssertGreaterThanOrEqual(CGImageGetWidth((__bridge CGImageRef)count.contents), 2 * NSWidth(count.bounds));
}

- (void)testSiblingFoldersKeepIndependentShufflesUntilTheViewerCloses
{
	[self enableSiblingKeys];
	[self.viewer setValue:@NO forKey:@"rememberBookSettings"];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"], *c = [self loopFolder:@"C"];
	[self open:a expectedPages:8];
	NSArray *regular = self.viewer.readingSequence.items;
	[self.viewer arrangeReader:1 page:0];
	NSArray *first = self.viewer.readingSequence.items;
	[self.viewer goTo:4 array:nil];
	[self navigate:NSDownArrowFunctionKey flags:0 path:b count:8];
	XCTAssertEqual(self.viewer.sortMode, 0);
	NSArray *regularB = self.viewer.readingSequence.items;
	[self.viewer arrangeReader:1 page:0];
	NSArray *second = self.viewer.readingSequence.items;
	[self navigate:NSDownArrowFunctionKey flags:0 path:c count:8];
	XCTAssertEqual(self.viewer.sortMode, 0);
	[self navigate:NSDownArrowFunctionKey flags:0 path:a count:8];
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, first);
	[self assertCenteredShelfIndex:0];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, first[0]);
	XCTAssertEqualObjects(self.viewer.savedPageForCurrentBook, @4);

	[self.viewer arrangeReader:0 page:0];
	[self open:b expectedPages:8];
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, second);
	[self open:a expectedPages:8];
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, regular);
	[self.viewer arrangeReader:1 page:0];
	[self closeBook];
	for (NSString *path in @[a, b]) {
		[self open:path expectedPages:8];
		XCTAssertEqual(self.viewer.sortMode, 0);
		XCTAssertEqualObjects(self.viewer.readingSequence.items, [path isEqual:a] ? regular : regularB);
	}
}

- (void)testContinuousLoopUsesTheResumeItemAndTheEndOfTheShuffledFolder
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopContinueReading) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self open:b expectedPages:8];
	[self.viewer arrangeReader:1 page:0];
	NSArray *order = self.viewer.readingSequence.items;
	[self.viewer goTo:5 array:nil];
	[self open:a expectedPages:8];
	[self.viewer goToLast];
	[self waitForShelf];
	[self navigate:NSLeftArrowFunctionKey flags:0 path:b count:8];
	[self assertCenteredShelfIndex:5];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, order[5]);
	[self open:a expectedPages:8];
	[self.viewer goToFirst];
	[self waitForShelf];
	[self navigate:NSRightArrowFunctionKey flags:0 path:b count:8];
	[self assertCenteredShelfIndex:7];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, order[7]);
}

- (void)testFolderShuffleUpdatesAfterEachVisitAndTracksTheSelectedItem
{
	NSString *folder = [self imageFolderWithWidths:@[@600, @601, @602, @603, @604]];
	[self open:folder expectedPages:5];
	[self.viewer arrangeReader:1 page:0];
	NSMutableArray *order = [self.viewer.readingSequence.items mutableCopy];
	[self.viewer goTo:3 array:nil];
	[self.viewer addBookmarkWithPage:4];
	[self rememberHere];
	[self open:self.book];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:order[0] error:nil]);
	[order removeObjectAtIndex:0];
	[order addObject:[self addImage:@"A/9.png" width:609]];
	[self open:folder expectedPages:5];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	[self assertCenteredShelfIndex:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	[self open:self.book];
	// This new file sorts before the previous addition, but must follow it.
	[order addObject:[self addImage:@"A/0.png" width:610]];
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	[self assertCenteredShelfIndex:2];
	XCTAssertTrue([self.viewer isBookmarkedPage:3]);
	NSString *selected = order[2];
	[self.viewer arrangeReader:0 page:0];
	NSArray *normal = self.viewer.readingSequence.items;
	[self open:self.other];
	[self loadBook:^{ [self switchback]; } expectedPages:6];
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, normal);
	XCTAssertEqualObjects(self.viewer.readingSequence.items[self.viewer.co_firstImagePageIndex], selected);
}

- (void)testAnEmptyVisitDropsRemovedNamesWithoutRememberingThePlaceholder
{
	NSString *folder = [self imageFolderWithWidths:@[@601, @602, @603]];
	[self open:folder];
	[self.viewer arrangeReader:1 page:0];
	NSArray *original = self.viewer.readingSequence.items;
	[self open:self.book];
	for (NSString *path in original) XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:path error:nil]);
	[self open:folder expectedPages:1];
	XCTAssertTrue(self.viewer.readingSequence.loader.showsEmptyPlaceholder);
	XCTAssertEqual(self.viewer.readingSequence.items.count, 0U);
	[self open:self.book];
	NSString *one = [self addImage:@"A/1.png" width:611];
	NSString *zero = [self addImage:@"A/0.png" width:610];
	[self open:folder expectedPages:2];
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, (@[zero, one]));
}

- (void)testRenamedFolderRetainsItsShuffleButAReplacementAtTheOldPathDoesNot
{
	NSString *original = [self imageFolderWithWidths:@[@601, @602, @603]];
	XCTSkipUnless(COBookFileIdentity(original), @"This volume does not provide persistent file identities");
	[self open:original];
	[self.viewer arrangeReader:1 page:0];
	NSArray *names = [self.viewer.readingSequence.items valueForKey:@"lastPathComponent"];
	[self open:self.book];
	NSString *renamed = [self.directory stringByAppendingPathComponent:@"Renamed"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:original toPath:renamed error:nil]);
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:renamed toPath:original error:nil]);
	[self open:original];
	XCTAssertEqual(self.viewer.sortMode, 0);
	[self open:renamed];
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects([self.viewer.readingSequence.items valueForKey:@"lastPathComponent"], names);
}

- (void)testCancelledSiblingReadCannotRewriteTheFoldersShuffle
{
	[self enableSiblingKeys];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self open:a expectedPages:8];
	[self.viewer arrangeReader:1 page:0];
	NSArray *order = self.viewer.readingSequence.items;
	[self open:b expectedPages:8];
	NSString *absent = order[0];
	NSString *away = [self.directory stringByAppendingPathComponent:@"Away"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:absent toPath:away error:nil]);
	NSDictionary *old = [self holdCompletionForKey:NSUpArrowFunctionKey];
	XCTAssertEqualObjects(old[@"path"], a);
	COImageLoader *pending = old[@"loader"];
	XCTAssertEqual(pending.itemCount, 7);
	[self.viewer goTo:2 array:nil];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:away toPath:absent error:nil]);
	[self.viewer openPageLoadDidFinish:old];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	[self open:a expectedPages:8];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
}

- (void)testFolderShuffleRestoresTheFirstGridBeforePreparingThumbnails
{
	[self enableSiblingKeys];
	[self.viewer setValue:@(COLoopSiblingFirstPage) forKey:@"loopCheck"];
	NSString *a = [self loopFolder:@"A"], *b = [self loopFolder:@"B"];
	[self open:b expectedPages:8];
	ReadingThumbnails *thumb = [self showFolderGridWithRows:2 columns:3];
	[thumb installSortControls];
	[self chooseOrder:1 inGrid:thumb];
	NSArray *order = self.viewer.readingSequence.items;
	[self fillBookmarks:thumb action:^{ [thumb showThumbnail:7]; }];
	thumb.filled = [self expectationWithDescription:@"Regular folder"];
	[self loadBook:^{ [thumb next:nil]; } expectedPages:8];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	XCTAssertEqual(thumb.orderMenu.selectedTag, 0);
	thumb.filled = nil;
	NSDictionary *held = [self holdCompletion:^{ [thumb prev:nil]; }];
	COBookPresentation *prepared = held[@"presentation"];
	NSSet *expected = [NSSet setWithArray:[order subarrayWithRange:NSMakeRange(0, 6)]];
	XCTAssertEqualObjects([NSSet setWithArray:prepared.grid.allKeys], expected);
	XCTAssertEqualObjects(self.viewer.readingSequence.root, a);
	thumb.filled = [self expectationWithDescription:@"Shuffled folder"];
	[self loadBook:^{ [self.viewer openPageLoadDidFinish:held]; } expectedPages:8];
	XCTAssertEqualObjects(self.viewer.readingSequence.root, b);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	XCTAssertEqual(thumb.orderMenu.selectedTag, 1);
	XCTAssertFalse(thumb.descending.enabled);
	XCTAssertEqual(thumb.grid.selectedShelfPage, 1);
	[self assertCenteredShelfIndex:0];
	XCTAssertEqualObjects([self.viewer displayedPositionAtIndex:COShelfCenter].item, order[0]);
	XCTAssertEqual(thumb.grid.cells.count, 6U);
	for (int i = 0; i < 6; i++) {
		COThumbnailCell *cell = [thumb.grid cellAtRow:i / 3 column:2 - i % 3];
		XCTAssertTrue([cell.position belongsTo:self.viewer.readingSequence]);
		XCTAssertEqualObjects(cell.position.item, order[i]);
		XCTAssertNotNil(cell.image);
	}
	[self chooseOrder:1 inGrid:thumb];
	[self.viewer setValue:nil forKey:@"thumController"];
	[self open:b expectedPages:8];
	XCTAssertEqual(self.viewer.sortMode, 0);
}

- (void)testDirectlyOpenedChildUsesTheFoldersShuffleForPreviewAndSiblingKeys
{
	[self enableSiblingKeys];
	NSString *parent = [self shelfWithBooks:6];
	[self open:parent expectedPages:6];
	[self.viewer arrangeReader:1 page:0];
	NSArray *order = self.viewer.readingSequence.items;
	[self open:self.book];
	[self open:order[1] expectedPages:1];
	COParentListing *preview = self.viewer.parentListing;
	XCTAssertTrue([preview prepareForOperation:[NSBlockOperation new]]);
	XCTAssertEqualObjects(preview.paths, order);
	XCTAssertEqual(preview.selectedSlot, 1U);
	[self navigate:NSDownArrowFunctionKey flags:0 path:order[2] count:1];
	XCTAssertEqualObjects([self.siblings.submenu.itemArray valueForKey:@"representedObject"], order);
	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:parent count:6];
	XCTAssertEqualObjects(self.viewer.readingSequence.items, order);
	[self assertCenteredShelfIndex:2];
}

- (void)testReturningToParentFolderPreservesTemporaryShuffleOrder
{
	[self enableSiblingKeys];
	NSString *shelf = [self shelfWithBooks:6];
	[self open:shelf expectedPages:6];
	NSMenuItem *shuffle = [NSMenuItem new];
	shuffle.tag = 1;
	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqual(self.viewer.sortMode, 1);
	NSArray *shuffled = [self.viewer.readingSequence.items copy];

	[self.viewer goTo:1 array:nil];
	NSString *firstBook = shuffled[1];
	[self navigate:NSCarriageReturnCharacter flags:0 path:firstBook count:1];
	NSString *secondBook = shuffled[2];
	[self navigate:NSDownArrowFunctionKey flags:0 path:secondBook count:1];

	[self navigate:NSUpArrowFunctionKey flags:NSEventModifierFlagCommand path:shelf count:6];
	XCTAssertEqual(self.viewer.sortMode, 1);
	XCTAssertEqualObjects(self.viewer.readingSequence.items, shuffled);
	XCTAssertEqualObjects(self.viewer.readingSequence.items[self.viewer.nowPage - 1], secondBook);

	[self.viewer changeSortModeMenu:shuffle];
	XCTAssertEqual(self.viewer.sortMode, 0);
	XCTAssertEqualObjects(self.viewer.readingSequence.items[self.viewer.nowPage - 1], secondBook);
}


- (void)testSiblingPresentationUsesBookmarkEditsCommittedDuringTheRead
{
	[self enableSiblingKeys];
	[self open:self.other];
	[self.viewer addBookmark];
	[self open:self.book];
	[self.viewer addBookmark];
	NSDictionary *held = [self holdCompletion:^{
		[self.viewer keyAction:[self navigationKey:NSDownArrowFunctionKey flags:0]];
	}];
	XCTAssertNotNil(held[@"presentation"]);
	XCTAssertEqualObjects([held[@"loader"] filePath], self.other);
	self.editor.interaction = ^BOOL(BookmarkController *editor, NSTableView *books, NSTableView *marks) {
		XCTAssertEqual(books.numberOfRows, 2);
		[books selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
		XCTAssertEqual(marks.numberOfRows, 1);
		[marks.dataSource tableView:marks setObjectValue:@"EditedWhileLoading" forTableColumn:marks.tableColumns.firstObject row:0];
		return YES;
	};
	[self.viewer editBookmark:nil];
	NSDictionary *confirmed = [self.viewer searchFromBookSettings:self.other key:NULL];
	XCTAssertEqualObjects(confirmed[@"bookmarks"][0][@"name"], @"EditedWhileLoading");
	[self.viewer openPageLoadDidFinish:held];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqualObjects(self.viewer.bookmarkArray, confirmed[@"bookmarks"]);
	[self open:self.book];
	XCTAssertEqualObjects([self.viewer searchFromBookSettings:self.other key:NULL][@"bookmarks"], confirmed[@"bookmarks"]);
	[self open:self.other];
	XCTAssertEqualObjects(self.viewer.bookmarkArray, confirmed[@"bookmarks"]);
}

- (void)testOriginalReversalCancelsColdReadEvenWhenReturningToDisplayedPage
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSString *root = [self imageBookWithWidths:@[@601,@602,@603,@604,@605,@606,@607,@608]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:8];
	[self.viewer goTo:6 array:nil];
	[self.viewer waitForInFlightLoad];
	COVisibleOriginalPanel *panel = [COVisibleOriginalPanel new];
	FullImageView *full = [[FullImageView alloc] initWithFrame:NSZeroRect];
	[self.viewer setValue:panel forKey:@"fullImagePanel"];
	[self.viewer setValue:full forKey:@"fullImageView"];
	[self.viewer displayOriginalPageAtIndex:6];
	XCTestExpectation *started = [self expectationWithDescription:@"cold previous page"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"6.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer prevOriginal];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], @5);
	[self.viewer nextOriginal];
	XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], @6);
	dispatch_semaphore_signal(resume);
	[self.viewer waitForInFlightLoad];
	loader.beforeItem = nil;
	XCTAssertEqualObjects([self.viewer valueForKey:@"originalPageIndex"], @6);
	XCTAssertEqual([self.viewer displayedPositionAtIndex:0].index, 6);
	XCTAssertEqual(full.image.size.width, 607);
	[self.viewer setValue:nil forKey:@"fullImagePanel"];
	[self.viewer setValue:nil forKey:@"fullImageView"];
}

- (void)testTrashRequiresTheDisplayedOriginalEvenBeforeConfirmation
{
	NSString *photo = [self addImage:@"Shots/1.png" width:601];
	[self openPhoto:photo expectedPages:1];
	COReadingPosition *position = [self.viewer displayedPositionAtIndex:0];
	XCTAssertEqualObjects(position.originalPath, photo);
	[self.viewer trashPosition:position];
	XCTAssertEqualObjects(self.viewer.trashTarget, photo);
	self.viewer.trashTarget = nil;
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:photo
		toPath:[self.directory stringByAppendingPathComponent:@"moved.png"] error:nil]);
	[self addImage:@"Shots/1.png" width:790];
	[self.viewer trashPosition:position];
	XCTAssertNil(self.viewer.trashTarget);
	[self.viewer trashPosition:[self.viewer displayedPositionAtIndex:0]];
	XCTAssertNil(self.viewer.trashTarget);
	XCTAssertEqual(self.viewer.confirmations, 1u);
}

- (void)testTrashRechecksTheDisplayedVersionAfterConfirmation
{
	NSString *photo = [self addImage:@"Shots/1.png" width:601];
	[self openPhoto:photo expectedPages:1];
	self.viewer.duringConfirmation = ^{
		XCTAssertTrue([NSData.data writeToFile:photo atomically:NO]);
	};
	[self.viewer trashPosition:[self.viewer displayedPositionAtIndex:0]];
	XCTAssertEqual(self.viewer.confirmations, 1u);
	XCTAssertNil(self.viewer.trashTarget);
	self.viewer.duringConfirmation = nil;
}

- (void)testBackgroundPairingDoesNotMoveTheDisplayedPDFCursor
{
	NSString *path = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	COReadingSequence *sequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:nil];
	COReadingLocation *mark = [[COReadingLocation alloc] initWithSequence:sequence range:NSMakeRange(0, 2) shuffled:NO];
	mark.canPair = ^BOOL(NSSize size, int index) { return YES; };
	COReadingSession *session = [COReadingSession new];
	[session remember:mark];
	COReadingLocation *current = [[COReadingLocation alloc] initWithSequence:sequence range:NSMakeRange(2, 1) shuffled:NO];
	COSwitchbackMove *move = [session beginSwitchbackFrom:current returning:NO];
	[move prepareInSequence:sequence atIndex:0];
	NSImage *displayed = [loader itemAtIndex:2 allowPlaceholder:NO];
	NSPDFImageRep *rep = (id)displayed.representations.firstObject;
	XCTAssertEqual(rep.currentPage, 2);
	NSOperationQueue *queue = [NSOperationQueue new];
	[queue addOperations:@[move] waitUntilFinished:YES];
	XCTAssertEqual(move.pages.count, 2u);
	XCTAssertEqual(rep.currentPage, 2);
}

- (void)testChangingFitWhileComposingUsesCurrentSizeForDisplayAndCache
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:[NSClassFromString(@"cooViewer.ImageBufferCache") new] forKey:@"screenCacheArray"];
	[self.viewer setValue:@5 forKey:@"screenCache"];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	NSString *root = [self imageBookWithWidths:@[@501,@502,@503,@504,@505,@506,@507,@508]];
	GatedImageLoader *loader = [self gatedLoaderForPath:root];
	[self open:root expectedPages:8];
	[self.viewer goTo:6 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTestExpectation *started = [self expectationWithDescription:@"reading previous spread"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	loader.beforeItem = ^(NSString *item) {
		if (![item.lastPathComponent isEqual:@"5.png"]) return;
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
	};
	[self.viewer prevPage];
	[self waitForExpectationsWithTimeout:2 handler:nil];
	[self.viewer changeFitMode:2 message:@"No Scale"];
	dispatch_semaphore_signal(resume);
	[self.viewer waitForInFlightLoad];
	loader.beforeItem = nil;
	NSSize expected = NSMakeSize(1011, 1000);
	XCTAssertTrue(NSEqualSizes(self.canvas.image.size, expected));
	XCTAssertTrue(NSEqualSizes([self.viewer co_screenCacheEntryForPage:6].size, expected));
	[self.viewer goTo:6 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer goTo:4 array:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertTrue(NSEqualSizes(self.canvas.image.size, expected));
}

- (void)testSelectingAnUnreadableNeighborRetriesItsCover
{
	NSString *path = [self shelfWithBooks:3];
	GatedImageLoader *loader = [self gatedLoaderForPath:path];
	loader.unreadableItem = @"02";
	[self open:path];
	[self waitForShelf];
	XCTAssertEqual([self.viewer shelfCoverAtIndex:1], [NSImage imageNamed:@"broken"]);
	loader.unreadableItem = nil;
	[self.viewer co_performNextPage];
	[self waitForShelf];
	XCTAssertEqual(self.viewer.nowPage, 2);
	XCTAssertEqual([self.viewer shelfCoverAtIndex:1].size.width, 602);
}

- (void)testUnreadablePageHasNoOriginalAndCannotPoisonTheGridOrSpread
{
	[self.preferences setInteger:0 forKey:@"ReadMode"];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	[self.viewer setValue:[NSClassFromString(@"cooViewer.ImageBufferCache") new] forKey:@"screenCacheArray"];
	[self.viewer setValue:@4 forKey:@"screenCache"];
	NSString *path = [self imageBookWithWidths:@[@600, @610, @620, @630]];
	GatedImageLoader *loader = [self gatedLoaderForPath:path];
	loader.unreadableItem = @"2.png";
	[self open:path expectedPages:4];
	XCTAssertEqual(self.viewer.image2, [NSImage imageNamed:@"broken"]);
	XCTAssertNil([self.viewer co_screenCacheEntryForPage:2]);
	ReadingThumbnails *thumb = [[ReadingThumbnails alloc] initWithViewer:self.viewer];
	thumb.spreadButton.state = NSControlStateValueOff;
	[thumb showThumbnail:2];
	NSImage *placeholder = thumb.cell.image;
	XCTAssertNotNil(placeholder);
	XCTAssertNotNil(thumb.cell.position);
	XCTAssertNil(thumb.cell.position.originalForFileAction);
	loader.unreadableItem = nil;
	[thumb showThumbnail:2];
	XCTAssertNotEqual(thumb.cell.image, placeholder);
	XCTAssertEqualObjects(thumb.cell.position.originalForFileAction.path, path);
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	[self.viewer goToFirst];
	[self.viewer waitForInFlightLoad];
	NSImage *second = self.viewer.image2;
	XCTAssertEqual(second.size.width, 610);
	XCTAssertEqual([self.viewer co_screenCacheEntryForPage:2], self.canvas.image);
}

- (void)testTransientReadFailuresDoNotOccupyTheImageCache
{
	[self open:self.book];
	[self.viewer setValue:[NSClassFromString(@"cooViewer.ImageBufferCache") new] forKey:@"cacheArray"];
	[self.viewer setValue:@5 forKey:@"cacheSize"];
	NSImage *failed = [NSImage imageNamed:@"broken"];
	XCTAssertNotNil(failed);
	[self.viewer co_insertImageCacheEntryForIndex:1 image:failed];
	XCTAssertNil([self.viewer co_cachedImageForIndex:1]);
}

- (void)testDisablingPageCachesReleasesBothKindsOfReusableImage
{
	[self.preferences setInteger:0 forKey:@"ScreenCache"];
	[self.preferences setInteger:0 forKey:@"ImageCache"];
	[self.viewer setValue:@0 forKey:@"bufferingMode"];
	[self open:self.book];
	Class cache = NSClassFromString(@"cooViewer.ImageBufferCache");
	[self.viewer setValue:[cache new] forKey:@"screenCacheArray"];
	[self.viewer setValue:[cache new] forKey:@"cacheArray"];
	[self.viewer setValue:@5 forKey:@"screenCache"];
	[self.viewer setValue:@5 forKey:@"cacheSize"];
	__weak NSImage *spread;
	__weak NSImage *original;
	@autoreleasepool {
		NSImage *screen = [[NSImage alloc] initWithSize:NSMakeSize(100, 100)];
		NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(100, 100)];
		spread = screen;
		original = image;
		[self.viewer co_insertImageCacheEntryForIndex:2 image:image];
		[self.viewer co_insertScreenCacheEntryForPage:3 composedImage:screen];
	}
	@autoreleasepool {
		XCTAssertNotNil(spread);
		XCTAssertNotNil(original);
	}
	@autoreleasepool { [self.viewer setPreferences]; }
	XCTAssertEqualObjects([self.viewer valueForKey:@"cacheSize"], @0);
	XCTAssertEqualObjects([self.viewer valueForKey:@"screenCache"], @0);
	XCTAssertNil(spread);
	XCTAssertNil(original);
	XCTAssertNotNil(self.canvas.image);
}

- (void)testClosingBeforeTheFirstDecodeKeepsTheLastConfirmedPosition
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	NSArray *history = @[[self historyFor:self.book page:2]];
	[self.preferences setObject:history forKey:@"LastPages"];
	NSOperationQueue *queue = [self.viewer valueForKey:@"lookaheadQueue"];
	XCTAssertNotNil(queue);
	queue.suspended = YES;
	@try {
		self.viewer.opened = [self expectationWithDescription:@"folder and page names loaded"];
		[self.viewer openBookAtPath:self.book page:@0 last:NO];
		[self waitForExpectationsWithTimeout:5 handler:nil];
		XCTAssertNotNil([self.viewer valueForKey:@"readerLoad"]);
		XCTAssertNil([self.viewer displayedPositionAtIndex:0]);
		[self closeBook];
	} @finally {
		queue.suspended = NO;
	}
	[queue waitUntilAllOperationsAreFinished];
	XCTAssertEqualObjects([self.preferences arrayForKey:@"LastPages"], history);
	[self open:self.book];
	XCTAssertEqual(self.viewer.nowPage, 3);
}

- (void)testFirstOpenFailureReportsTheReasonWithoutCreatingAReadingPosition
{
	NSString *path = [self.directory stringByAppendingPathComponent:@"Damaged.pdf"];
	XCTAssertTrue([NSData.data writeToFile:path atomically:YES]);
	self.viewer.opened = [self expectationWithDescription:@"damaged book rejected"];
	[self.viewer openBookAtPath:path page:nil last:NO];
	[self waitForExpectationsWithTimeout:5 handler:nil];
	XCTAssertFalse(self.viewer.isOpeningBook);
	XCTAssertNotNil(self.viewer.openingFailure.localizedDescription);
	XCTAssertNil(self.viewer.readingSequence);
	XCTAssertEqual(self.viewer.pageCount, 0);
	XCTAssertEqual([self.preferences arrayForKey:@"LastPages"].count, 0u);
	XCTAssertEqual([self.preferences arrayForKey:@"RecentItems"].count, 0u);
	[self open:self.book];
	XCTAssertNotNil(self.canvas.image);
}

- (void)testUnreadableFolderCannotReplaceCurrentBookWithAnEmptyListing
{
	NSString *folder = [self addImage:@"PrivateFolder/1.png" width:607].stringByDeletingLastPathComponent;
	[self open:self.book];
	NSFileManager *fm = NSFileManager.defaultManager;
	@try {
		XCTAssertTrue([fm setAttributes:@{NSFilePosixPermissions:@0000} ofItemAtPath:folder error:nil]);
		NSError *error = nil;
		XCTAssertNil([fm contentsOfDirectoryAtPath:folder error:&error]);
		XCTAssertNotNil(error);
		self.viewer.opened = nil;
		[self.viewer openBookAtPath:folder page:nil last:NO];
		[self waitForBookmarkInBook:self.book page:self.viewer.nowPage];
	} @finally {
		XCTAssertTrue([fm setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:folder error:nil]);
	}
}

- (void)testDamagedPDFPreservesCurrentBookAndLastRealPage
{
	[self.preferences setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:@YES forKey:@"alwaysRememberLastPage"];
	NSString *path = [self.directory stringByAppendingPathComponent:@"Book.pdf"];
	NSString *sample = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	XCTAssertTrue([NSFileManager.defaultManager copyItemAtPath:sample toPath:path error:nil]);
	[self open:path expectedPages:3];
	[self.viewer goTo:2 array:nil];
	[self.viewer waitForInFlightLoad];
	[self open:self.book];
	NSDictionary *identity = COBookFileIdentity(path);
	NSArray *before = [self.preferences arrayForKey:@"LastPages"];
	XCTAssertEqualObjects(before.firstObject[@"page"], @2);
	XCTAssertTrue([NSData.data writeToFile:path atomically:NO]);
	XCTAssertEqualObjects(identity, COBookFileIdentity(path));
	self.viewer.opened = nil;
	[self.viewer openBookAtPath:path page:nil last:NO];
	[self waitForBookmarkInBook:self.book page:self.viewer.nowPage];
	[self open:self.other];
	XCTAssertEqualObjects([self.preferences arrayForKey:@"LastPages"], before);
}

- (void)testReturningToParentReusesANestedFallbackUntilTheSkippedImageChanges
{
	[self enableSiblingKeys];
	NSString *good = [self addImage:@"Shelf/A/child/02.png" width:520];
	NSString *bad = [good.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"01.png"];
	XCTAssertTrue([NSData.data writeToFile:bad atomically:NO]);
	[self addImage:@"Shelf/A/second.png" width:640];
	[self addImage:@"Shelf/A/third.png" width:600];
	NSString *shelf = [self.directory stringByAppendingPathComponent:@"Shelf"];
	NSString *folder = [shelf stringByAppendingPathComponent:@"A"];
	[self open:shelf expectedPages:1];
	[self waitForShelf];
	NSImage *cover = [self.viewer shelfCoverAtIndex:0];
	XCTAssertEqual(cover.size.width, 520);
	COFolderPreview *preview = [self.viewer folderPreviewAtIndex:0 inView:self.canvas];
	[[self.viewer valueForKeyPath:@"folderPreviews.queue"] waitUntilAllOperationsAreFinished];
	[self waitForShelf];
	XCTAssertEqual(preview.samples.count, 3U);
	[self navigate:NSCarriageReturnCharacter flags:0 path:folder count:3];
	[self returnToShelf:shelf count:1 firstFrame:^(ReadingPositionViewer *viewer) {
		XCTAssertEqual([viewer shelfCoverAtIndex:0], cover);
		XCTAssertEqualObjects([viewer folderPreviewAtIndex:0 inView:self.canvas].samples, preview.samples);
	}];
	[self navigate:NSCarriageReturnCharacter flags:0 path:folder count:3];
	NSData *replacement = [NSData dataWithContentsOfFile:[self addImage:@"new.png" width:812]];
	XCTAssertTrue([replacement writeToFile:bad atomically:NO]);
	[self returnToShelf:shelf count:1 firstFrame:^(ReadingPositionViewer *viewer) {
		XCTAssertNil([viewer shelfCoverAtIndex:0]);
	}];
	XCTAssertEqual([self.viewer shelfCoverAtIndex:0].size.width, 812);
}

- (void)testBulkShelfValidationDetectsReplacementOnTheNextPass
{
	NSData *data = [NSData dataWithContentsOfFile:[[NSBundle bundleForClass:self.class] pathForResource:@"01" ofType:@"png"]];
	NSString *folder = [self.directory stringByAppendingPathComponent:@"Pictures"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	NSMutableArray *bookmarks = [NSMutableArray array];
	for (int i = 0; i < 1000; i++) @autoreleasepool {
		NSString *path = [folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%05d.png", i]];
		XCTAssertTrue([data writeToFile:path atomically:NO]);
		NSDictionary *identity = COBookFileIdentity(path);
		XCTSkipUnless(identity, @"This volume does not provide persistent file identities");
		[bookmarks addObject:@{@"page": @(i+1), @"name": path.lastPathComponent, @"shelfItem": @{@"fileIdentity": identity}}];
	}
	[self open:folder expectedPages:1000];
	[self.viewer setValue:bookmarks forKey:@"bookmarkArray"];
	XCTAssertEqual(self.viewer.availableBookmarks.count, 1000U);
	NSString *old = [folder stringByAppendingPathComponent:@"00500.png"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:old toPath:[self.directory stringByAppendingPathComponent:@"moved.png"] error:nil]);
	XCTAssertTrue([data writeToFile:old atomically:NO]);
	NSArray *available = self.viewer.availableBookmarks;
	XCTAssertEqual(available.count, 999U);
	XCTAssertEqualObjects(available[500][@"page"], @502);
}

- (void)testFolderCoverReusesTheFirstWorkingCandidateUntilAPredecessorChanges
{
	NSString *file = [self addImage:@"parent/child/2.png" width:520];
	NSString *folder = file.stringByDeletingLastPathComponent;
	NSString *first = [folder stringByAppendingPathComponent:@"1.png"];
	XCTAssertTrue([NSData.data writeToFile:first atomically:YES]);
	GatedImageLoader *loader = [[GatedImageLoader alloc] initWithPath:folder.stringByDeletingLastPathComponent
		readSubFolder:NO controller:nil];
	__block NSUInteger reads = 0;
	loader.beforeItem = ^(NSString *item) { reads++; };
	for (int i = 0; i < 5; i++) {
		COImageSource *source = [loader.requests sourceForItem:folder priority:COReadVisible owner:nil];
		XCTAssertNotNil(source.image);
		XCTAssertEqualObjects(source.coverPath, file);
	}
	XCTAssertEqual(reads, 1u);
	XCTAssertTrue([[NSData dataWithContentsOfFile:file] writeToFile:first atomically:NO]);
	XCTAssertEqualObjects([loader.requests sourceForItem:folder priority:COReadVisible owner:nil].coverPath, first);
	XCTAssertEqual(reads, 2u);
}

- (void)testPersistentCoverRevalidatesTheFailedCandidatesAndTheChosenImage
{
	NSString *file = [self addImage:@"parent/child/2.png" width:600];
	NSString *folder = file.stringByDeletingLastPathComponent;
	NSString *first = [folder stringByAppendingPathComponent:@"1.png"];
	XCTAssertTrue([NSData.data writeToFile:first atomically:YES]);
	NSURL *cacheFolder = [NSURL fileURLWithPath:[self.directory stringByAppendingPathComponent:@"cache"] isDirectory:YES];
	__block NSUInteger reads = 0;
	for (int n = 0; n < 4; n++) @autoreleasepool {
		if (n == 3) XCTAssertTrue([[NSData dataWithContentsOfFile:file] writeToFile:first atomically:NO]);
		COPreviewCache *cache = [[COPreviewCache alloc] initWithDirectory:cacheFolder byteLimit:1048576 defaults:self.preferences];
		GatedImageLoader *loader = [[GatedImageLoader alloc] initWithPath:folder.stringByDeletingLastPathComponent
			readSubFolder:NO controller:nil];
		loader.requests.previewCache = cache;
		loader.beforeItem = ^(NSString *item) { reads++; };
		COImageSource *source = [loader.requests previewForItem:folder pixels:NSMakeSize(48, 48)
			priority:COReadPreview owner:[NSOperation new]];
		XCTAssertNotNil(source.image);
		XCTAssertEqualObjects(source.coverPath, n < 3 ? file : first);
		XCTAssertEqual(reads, n < 3 ? 1u : 2u);
		XCTestExpectation *written = [self expectationWithDescription:@"cover committed"];
		[cache measureWithCompletion:^(int64_t bytes) { XCTAssertGreaterThan(bytes, 0); [written fulfill]; }];
		[self waitForExpectationsWithTimeout:3 handler:nil];
		[cache invalidate];
	}
}

@end
