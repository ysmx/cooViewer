#import <XCTest/XCTest.h>
#import "COPreviewCache.h"
#import "COImageLoader.h"
#import "PreferenceController.h"

@interface PreferenceController (PreviewTesting)
- (void)co_installAppearanceLayoutIfNeeded;
- (void)co_installPreviewCacheControls;
- (void)co_loadCacheSettings;
- (void)co_saveCacheSettings;
- (COPreviewCache *)co_previewCache;
@end

@interface COTestPreviewPreferences : PreferenceController
@property (nonatomic, strong) COPreviewCache *cache;
@end

@implementation COTestPreviewPreferences
- (COPreviewCache *)co_previewCache { return self.cache; }
@end

@interface COCountingPreviewLoader : COImageLoader
@property (atomic) NSUInteger reads;
@end

@implementation COCountingPreviewLoader
- (NSImage *)originalForItem:(NSString *)item coverPath:(NSString **)coverPath
{
	self.reads++;
	return [super originalForItem:item coverPath:coverPath];
}
@end

@interface COPreviewCacheTests : XCTestCase
@property (nonatomic, strong) NSURL *root;
@property (nonatomic, strong) NSUserDefaults *settings;
@property (nonatomic, copy) NSString *suite;
@property (nonatomic, strong) COPreviewCache *cache;
@end

@implementation COPreviewCacheTests

- (void)setUp
{
	[super setUp];
	self.suite = NSUUID.UUID.UUIDString;
	self.root = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:self.suite];
	self.settings = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
	self.cache = [self newCache];
}

- (COPreviewCache *)newCache
{
	return [[COPreviewCache alloc] initWithDirectory:self.root byteLimit:512000 defaults:self.settings];
}

- (int64_t)size
{
	__block int64_t size = -1;
	XCTestExpectation *done = [self expectationWithDescription:@"preview writes finished"];
	[self.cache measureWithCompletion:^(int64_t bytes) {
		XCTAssertTrue(NSThread.isMainThread);
		size = bytes;
		[done fulfill];
	}];
	[self waitForExpectations:@[done] timeout:5];
	return size;
}

- (void)clear
{
	XCTestExpectation *cleared = [self expectationWithDescription:@"previews cleared"];
	[self.cache clearWithCompletion:^(BOOL success) {
		XCTAssertTrue(NSThread.isMainThread);
		XCTAssertTrue(success);
		[cleared fulfill];
	}];
	[self waitForExpectations:@[cleared] timeout:5];
}

- (void)tearDown
{
	[self size];
	self.cache = nil;
	[self.settings removePersistentDomainForName:self.suite];
	[NSFileManager.defaultManager removeItemAtURL:self.root error:nil];
	[super tearDown];
}

- (void)testPersistenceAndClearingLeaveOtherFilesAndSettingsAlone
{
	XCTAssertTrue(self.cache.isEnabled);
	XCTAssertEqual(self.size, 0);
	XCTAssertFalse([NSFileManager.defaultManager fileExistsAtPath:self.root.path]);
	NSArray *key = @[@"book.cbz", @"chapter/a.png", @240];
	[self.cache storeForKey:key generation:self.cache.generation cost:1 produce:^NSDictionary *{
		XCTAssertFalse(NSThread.isMainThread);
		return @{@"size":@240};
	}];
	XCTAssertGreaterThan(self.size, 0);
	NSURL *other = [self.root URLByAppendingPathComponent:@"other-file"];
	XCTAssertTrue([@"keep" writeToURL:other atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	[self.settings setObject:@"keep" forKey:@"BookSettings"];
	self.cache = nil;
	self.cache = [self newCache];
	XCTAssertEqualObjects([self.cache recordForKey:key generation:self.cache.generation][@"size"], @240);
	[self clear];
	XCTAssertEqual(self.size, 0);
	self.cache = [self newCache];
	XCTAssertNil([self.cache recordForKey:key generation:self.cache.generation]);
	XCTAssertEqualObjects([NSString stringWithContentsOfURL:other encoding:NSUTF8StringEncoding error:nil], @"keep");
	XCTAssertEqualObjects([self.settings stringForKey:@"BookSettings"], @"keep");
	[self clear];
}

- (void)testClearingRevokesWorkAlreadyEncodingAndPendingSourceReads
{
	NSObject *before = self.cache.generation;
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	XCTestExpectation *entered = [self expectationWithDescription:@"encoding"];
	[self.cache storeForKey:@[@"busy"] generation:before cost:1 produce:^NSDictionary *{
		[entered fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
		return @{@"a":@1};
	}];
	[self waitForExpectations:@[entered] timeout:2];
	[self clear];
	[self.cache storeForKey:@[@"late"] generation:before cost:1 produce:^NSDictionary *{
		XCTFail(@"A late result from before the clear must be ignored");
		return @{};
	}];
	dispatch_semaphore_signal(resume);
	XCTAssertEqual(self.size, 0);
	[self.cache storeForKey:@[@"new"] generation:self.cache.generation cost:1 produce:^NSDictionary *{ return @{@"a":@2}; }];
	XCTAssertGreaterThan(self.size, 0);
	XCTAssertNil([self.cache recordForKey:@[@"busy"] generation:self.cache.generation]);
	XCTAssertNotNil([self.cache recordForKey:@[@"new"] generation:self.cache.generation]);
}

- (void)testDisablingSurvivesReopeningAndStillAllowsClearing
{
	[self.cache storeForKey:@[@"a"] generation:self.cache.generation cost:1 produce:^NSDictionary *{ return @{}; }];
	XCTAssertGreaterThan(self.size, 0);
	self.cache.enabled = NO;
	self.cache = [self newCache];
	XCTAssertFalse(self.cache.isEnabled);
	XCTAssertNil(self.cache.generation);
	XCTAssertNil([self.cache recordForKey:@[@"a"] generation:self.cache.generation]);
	[self clear];
	[self.cache storeForKey:@[@"b"] generation:self.cache.generation cost:1 produce:^NSDictionary *{ return @{}; }];
	XCTAssertEqual(self.size, 0);
	self.cache.enabled = YES;
	XCTAssertNotNil(self.cache.generation);
}

- (NSString *)copyFixture:(NSString *)name to:(NSString *)relativePath
{
	NSString *source = [[NSBundle bundleForClass:self.class] pathForResource:name.stringByDeletingPathExtension
		ofType:name.pathExtension];
	NSURL *path = [[self.root URLByAppendingPathComponent:@"library"] URLByAppendingPathComponent:relativePath];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtURL:path.URLByDeletingLastPathComponent
		withIntermediateDirectories:YES attributes:nil error:nil]);
	XCTAssertTrue([[NSData dataWithContentsOfFile:source] writeToURL:path atomically:YES]);
	return path.path;
}

- (COCountingPreviewLoader *)open:(NSString *)path
{
	COCountingPreviewLoader *loader = [[COCountingPreviewLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	loader.requests.previewCache = self.cache;
	return loader;
}

- (void)testReopeningReusesTheBitmapButFullSizeAlwaysReadsTheOriginal
{
	NSString *path = [self copyFixture:@"01.png" to:@"album/one.png"];
	COCountingPreviewLoader *loader = [self open:path.stringByDeletingLastPathComponent];
	NSSize small = NSMakeSize(24, 24), original = NSZeroSize;
	NSImage *first = [loader thumbnailForItem:path pixels:small originalSize:&original coverPath:NULL];
	XCTAssertEqual(first.size.width, 24);
	XCTAssertEqual(original.width, 64);
	XCTAssertEqual(loader.reads, 1);
	XCTAssertGreaterThan(self.size, 0);
	self.cache = [self newCache];
	loader = [self open:path.stringByDeletingLastPathComponent];
	NSSize fromDisk = NSZeroSize;
	NSImage *restored = [loader thumbnailForItem:path pixels:small originalSize:&fromDisk coverPath:NULL];
	XCTAssertTrue(NSEqualSizes(restored.size, first.size));
	XCTAssertTrue(NSEqualSizes(fromDisk, original));
	XCTAssertEqual(loader.reads, 0);
	XCTAssertNil([loader.requests recentSourceForItem:path]);
	XCTAssertEqual([loader.requests sourceForItem:path priority:COReadSelected owner:nil].image.size.width, 64);
	XCTAssertEqual(loader.reads, 1);
	loader = [self open:path.stringByDeletingLastPathComponent];
	XCTAssertEqual([loader thumbnailForItem:path pixels:NSMakeSize(32, 32) originalSize:NULL coverPath:NULL].size.width, 32);
	XCTAssertEqual(loader.reads, 1);
	[self clear];
	loader = [self open:path.stringByDeletingLastPathComponent];
	XCTAssertNotNil([loader thumbnailForItem:path pixels:small originalSize:NULL coverPath:NULL]);
	XCTAssertEqual(loader.reads, 1);
}

- (void)testOverwrittenAndDeletedFilesCannotReuseAStoredPreview
{
	NSString *path = [self copyFixture:@"01.png" to:@"book/01.png"];
	NSString *folder = path.stringByDeletingLastPathComponent;
	NSSize pixels = NSMakeSize(32, 32);
	COImageSource *first = [[self open:folder].requests previewForItem:path pixels:pixels priority:COReadVisible owner:nil];
	XCTAssertGreaterThan(self.size, 0);
	[self copyFixture:@"02.png" to:@"book/01.png"];
	COCountingPreviewLoader *loader = [self open:folder];
	COImageSource *changed = [loader.requests previewForItem:path pixels:pixels priority:COReadVisible owner:nil];
	XCTAssertEqual(loader.reads, 1);
	XCTAssertNotEqualObjects(first.version, changed.version);
	XCTAssertGreaterThan(self.size, 0);
	loader = [self open:folder];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:path error:nil]);
	COImageSource *missing = [loader.requests previewForItem:path pixels:pixels priority:COReadPreview owner:nil];
	XCTAssertNil(missing.image);
	XCTAssertEqual(loader.reads, 1);
}

- (void)testBookTotalsAndDifferentPagesSurviveReopeningPDFAndArchive
{
	for (NSString *name in @[@"sample.pdf", @"sample.zip"]) {
		NSString *path = [self copyFixture:name to:[name.pathExtension stringByAppendingPathComponent:name]];
		NSString *folder = path.stringByDeletingLastPathComponent;
		COCountingPreviewLoader *shelf = [self open:folder];
		COImageSource *cold = [shelf.requests shelfCoverForItem:path priority:COReadSelected owner:nil];
		XCTAssertNotNil(cold.image);
		XCTAssertEqual([shelf coverPageCountAtIndex:0], 3);
		XCTAssertGreaterThan(self.size, 0);

		self.cache = [self newCache];
		shelf = [self open:folder];
		COImageSource *warm = [shelf.requests shelfCoverForItem:path priority:COReadSelected owner:nil];
		XCTAssertTrue([warm.image isKindOfClass:COStoredCover.class]);
		XCTAssertTrue(NSEqualSizes(cold.image.size, warm.image.size));
		XCTAssertEqual(shelf.reads, 0);
		XCTAssertEqual([shelf coverPageCountAtIndex:0], 3);
		XCTAssertNil([shelf.requests recentSourceForItem:path]);

		COCountingPreviewLoader *book = [self open:path];
		NSSize pixels = NSMakeSize(48, 48);
		for (NSString *page in book.pathArray) {
			XCTAssertNotNil([book thumbnailForItem:page pixels:pixels originalSize:NULL coverPath:NULL]);
			XCTAssertGreaterThan(self.size, 0);
		}
		XCTAssertEqual(book.reads, 3);
		self.cache = [self newCache];
		book = [self open:path];
		for (NSString *page in book.pathArray.reverseObjectEnumerator)
			XCTAssertNotNil([book thumbnailForItem:page pixels:pixels originalSize:NULL coverPath:NULL]);
		XCTAssertEqual(book.reads, 0);
	}
}

- (void)testMosaicReusesItsTilesAndFindsANewFirstFileInANestedFolder
{
	NSString *path = [self copyFixture:@"01.png" to:@"shelf/series/chapter/01.png"];
	NSString *folder = path.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
	[self copyFixture:@"02.png" to:@"shelf/series/chapter2/02.png"];
	[self copyFixture:@"03.png" to:@"shelf/series/chapter3/03.png"];
	for (int pass = 0; pass < 2; pass++) {
		COCountingPreviewLoader *shelf = [self open:folder.stringByDeletingLastPathComponent];
		NSArray *samples = [shelf folderSamplesAtPath:folder cover:nil pixelLimit:32 operation:[NSOperation new] progress:nil];
		XCTAssertEqual(samples.count, 3);
		XCTAssertEqual(shelf.reads, pass ? 0 : 3);
		XCTAssertGreaterThan(self.size, 0);
		self.cache = [self newCache];
	}
	NSArray *version = COFileVersion(folder);
	NSString *newCover = [self copyFixture:@"02.png" to:@"shelf/series/chapter/00.png"];
	XCTAssertEqualObjects(COFileVersion(folder), version);
	COCountingPreviewLoader *shelf = [self open:folder.stringByDeletingLastPathComponent];
	COImageSource *updated = [shelf.requests previewForItem:folder pixels:NSMakeSize(32, 32)
		priority:COReadPreview owner:[NSOperation new]];
	XCTAssertEqualObjects(updated.coverPath.lastPathComponent, newCover.lastPathComponent);
	XCTAssertEqualObjects(updated.coverVersion, COFileVersion(newCover));
	XCTAssertEqual(shelf.reads, 1);
}

- (void)testProtectedAndBrokenFilesAreNeverWritten
{
	NSString *path = [self copyFixture:@"sample_encrypted.zip" to:@"shelf/book.zip"];
	COCountingPreviewLoader *book = [self open:path];
	XCTAssertTrue(book.crypted);
	XCTAssertTrue([book checkAndSetPassword:@"testpassword123"]);
	XCTAssertFalse([book allowsPersistentPreviewForItem:book.pathArray.firstObject]);
	COCountingPreviewLoader *shelf = [self open:path.stringByDeletingLastPathComponent];
	XCTAssertNil([shelf.requests shelfCoverForItem:path priority:COReadSelected owner:nil].image);
	XCTAssertEqual(self.size, 0);

	path = [self copyFixture:@"01.png" to:@"broken/tile.png"];
	XCTAssertTrue([@"not an image" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	COCountingPreviewLoader *album = [self open:path.stringByDeletingLastPathComponent];
	[album thumbnailForItem:path pixels:NSMakeSize(24, 24) originalSize:NULL coverPath:NULL];
	XCTAssertEqual(self.size, 0);
}

- (void)testSlowCoverEncodingDoesNotDropTheRestOfASixTileFolder
{
	// Hold the encoder while the view renders its row. This is also a
	// check that reading a preview never waits for bitmap compression.
	for (int i = 0; i < 6; i++)
		[self copyFixture:@"01.png" to:[NSString stringWithFormat:@"shelf/series/%i.png", i]];
	NSString *folder = [self.root URLByAppendingPathComponent:@"library/shelf/series"].path;
	COCountingPreviewLoader *loader = [self open:folder.stringByDeletingLastPathComponent];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	[self.cache storeForKey:@[@"busy"] generation:self.cache.generation cost:16 * 1024 * 1024 produce:^NSDictionary *{
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
		return nil;
	}];
	NSArray *samples = [loader folderSamplesAtPath:folder cover:nil pixelLimit:32 operation:[NSOperation new] progress:nil];
	dispatch_semaphore_signal(resume);
	XCTAssertEqual(samples.count, 6);
	XCTAssertEqual(loader.reads, 6);
	XCTAssertGreaterThan(self.size, 0);
	loader = [self open:folder.stringByDeletingLastPathComponent];
	samples = [loader folderSamplesAtPath:folder cover:nil pixelLimit:32 operation:[NSOperation new] progress:nil];
	XCTAssertEqual(samples.count, 6);
	XCTAssertEqual(loader.reads, 0);
}

- (void)testClearingInvalidatesAllRemainingTilesInTheSameOperation
{
	NSString *first = [self copyFixture:@"01.png" to:@"album/01.png"];
	NSString *second = [self copyFixture:@"02.png" to:@"album/02.png"];
	COCountingPreviewLoader *loader = [self open:first.stringByDeletingLastPathComponent];
	NSOperation *load = [loader.requests newPreviewOperation];
	NSOperation *queued = [loader.requests newPreviewOperation];
	NSSize pixels = NSMakeSize(32, 32);
	[loader.requests previewForItem:first pixels:pixels priority:COReadVisible owner:load];
	XCTAssertGreaterThan(self.size, 0);
	[self clear];
	[loader.requests previewForItem:second pixels:pixels priority:COReadVisible owner:load];
	[loader.requests previewForItem:first pixels:pixels priority:COReadVisible owner:queued];
	XCTAssertEqual(self.size, 0);
	[loader.requests previewForItem:second pixels:pixels priority:COReadVisible owner:[NSOperation new]];
	XCTAssertGreaterThan(self.size, 0);
}

- (void)testAdvancedPreferencesPlaceDiskPreviewsBetweenThumbnailsAndPDFLinks
{
	PreferenceController *preferences = [(id)NSApp.delegate valueForKey:@"prefController"];
	[preferences co_installAppearanceLayoutIfNeeded];
	[preferences co_installAppearanceLayoutIfNeeded];
	NSButton *check = [preferences valueForKey:@"storePreviewsCheck"];
	NSButton *button = [preferences valueForKey:@"clearPreviewsButton"];
	NSTextField *usage = [preferences valueForKey:@"previewUsage"];
	NSTextField *field = [preferences valueForKey:@"thumbnailCacheTextField"];
	NSPopUpButton *links = [preferences valueForKey:@"openLinkPopUpButton"];
	XCTAssertNotNil(check);
	XCTAssertNotNil(button);
	XCTAssertNotNil(usage);
	if (!check || !button || !usage) return;
	XCTAssertEqual(check.superview, field.superview);
	XCTAssertLessThan(NSMaxX(check.frame), NSMinX(usage.frame));
	XCTAssertLessThan(NSMaxX(usage.frame), NSMinX(button.frame));
	for (NSView *view in @[check, usage, button]) {
		XCTAssertTrue(NSContainsRect(field.superview.bounds, view.frame));
		XCTAssertLessThan(NSMaxY(view.frame), NSMinY(field.frame));
		XCTAssertGreaterThan(NSMinY(view.frame), NSMaxY(links.frame));
		for (NSView *other in field.superview.subviews)
			if (other != view && !other.hidden) XCTAssertFalse(NSIntersectsRect(view.frame, other.frame), @"%@", other);
	}
}

- (void)testPreferencesApplyOnSaveAndClearImmediatelyEvenWhenDisabled
{
	[self.cache storeForKey:@[@"a"] generation:self.cache.generation cost:1 produce:^NSDictionary *{ return @{@"a": @2}; }];
	int64_t saved = self.size;
	XCTAssertGreaterThan(saved, 0);
	COTestPreviewPreferences *preferences = [COTestPreviewPreferences new];
	preferences.cache = self.cache;
	[preferences setValue:self.settings forKey:@"defaults"];
	NSView *pane = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 587, 488)];
	NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(158, 307, 33, 19)];
	[pane addSubview:field];
	[preferences setValue:field forKey:@"thumbnailCacheTextField"];
	[preferences co_installPreviewCacheControls];
	[preferences co_loadCacheSettings];
	NSButton *check = [preferences valueForKey:@"storePreviewsCheck"];
	NSButton *button = [preferences valueForKey:@"clearPreviewsButton"];
	NSTextField *usage = [preferences valueForKey:@"previewUsage"];
	XCTAssertEqual(check.state, NSControlStateValueOn);
	check.state = NSControlStateValueOff;
	XCTAssertTrue(self.cache.isEnabled);
	[preferences co_saveCacheSettings];
	XCTAssertFalse(self.cache.isEnabled);
	[preferences co_loadCacheSettings];
	XCTAssertEqual(check.state, NSControlStateValueOff);
	XCTAssertEqual(self.size, saved);
	XCTAssertEqualObjects(usage.stringValue, [NSByteCountFormatter stringFromByteCount:saved countStyle:NSByteCountFormatterCountStyleFile]);
	XCTAssertTrue(button.enabled);
	[button performClick:nil];
	XCTAssertFalse(button.enabled);
	XCTAssertEqual(self.size, 0);
	XCTAssertEqualObjects(usage.stringValue, [NSByteCountFormatter stringFromByteCount:0 countStyle:NSByteCountFormatterCountStyleFile]);
	XCTAssertFalse(button.enabled);
	XCTAssertFalse(self.cache.isEnabled);
}

- (void)testDamagedDatabaseDoesNotPreventReadingOrClearing
{
	NSString *path = [self copyFixture:@"01.png" to:@"album/01.png"];
	NSURL *file = [self.root URLByAppendingPathComponent:@"Previews-v1.sqlite"];
	XCTAssertTrue([@"invalid database" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	COCountingPreviewLoader *loader = [self open:path.stringByDeletingLastPathComponent];
	XCTAssertNotNil([loader thumbnailForItem:path pixels:NSMakeSize(32, 32) originalSize:NULL coverPath:NULL]);
	XCTAssertEqual(loader.reads, 1);
	XCTAssertLessThan(self.size, 0);
	[self clear];
	XCTAssertEqual(self.size, 0);
	XCTAssertNotNil([loader thumbnailForItem:path pixels:NSMakeSize(32, 32) originalSize:NULL coverPath:NULL]);
	XCTAssertGreaterThan(self.size, 0);
}

- (void)testLimitKeepsTheRecentlyUsedEntries
{
	NSData *tile = [NSMutableData dataWithLength:100000];
	for (int i = 0; i < 5; i++) {
		if (i == 4) XCTAssertNotNil([self.cache recordForKey:@[@0] generation:self.cache.generation]);
		[self.cache storeForKey:@[@(i)] generation:self.cache.generation cost:1 produce:^NSDictionary *{ return @{@"image":tile}; }];
		XCTAssertGreaterThan(self.size, 0);
		XCTAssertLessThanOrEqual(self.size, 512000);
	}
	XCTAssertNotNil([self.cache recordForKey:@[@0] generation:self.cache.generation]);
	XCTAssertNotNil([self.cache recordForKey:@[@4] generation:self.cache.generation]);
	XCTAssertNil([self.cache recordForKey:@[@1] generation:self.cache.generation]);
}

@end
