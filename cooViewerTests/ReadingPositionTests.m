#import <XCTest/XCTest.h>
#import "BookmarkController.h"
#import "CustomImageView.h"

@interface Controller (ReadingPositionTesting)
- (void)openPageLoadDidFinish:(NSDictionary *)info;
@end

@interface ReadingPositionViewer : Controller
@property (nonatomic, strong) XCTestExpectation *opened;
@end

@implementation ReadingPositionViewer
- (void)setSameFolderMenu {}
- (void)setOpenRecentMenu {}
- (void)openPageLoadDidFinish:(NSDictionary *)info
{
	[super openPageLoadDidFinish:info];
	[self.opened fulfill];
}
@end

@interface VisibleReadingWindow : NSObject
@end

@implementation VisibleReadingWindow
- (BOOL)isVisible { return YES; }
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
	self.viewer.opened = [self expectationWithDescription:@"book opened"];
	action();
	[self waitForExpectationsWithTimeout:10 handler:nil];
	[self.viewer waitForInFlightLoad];
	XCTAssertEqual(self.viewer.pageCount, 3);
	XCTAssertNotNil(self.canvas.image);
}

- (void)open:(NSString *)path
{
	[self loadBook:^{ [self.viewer openBookAtPath:path page:nil last:NO]; }];
	XCTAssertEqualObjects([self.viewer valueForKey:@"currentBookPath"], path);
}

- (void)closeBook
{
	VisibleReadingWindow *window = [VisibleReadingWindow new];
	[self.viewer setValue:window forKey:@"window"];
	[self.viewer windowWillClose:nil];
	[self.viewer setValue:nil forKey:@"window"];
	XCTAssertNil(self.viewer.image1);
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

@end
