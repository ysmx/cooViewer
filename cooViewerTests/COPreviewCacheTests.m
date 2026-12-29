#import <XCTest/XCTest.h>
#import "COPreviewCache.h"
#import "COImageLoader.h"
#import "COSmartQuery.h"
#import "PreferenceController.h"

@interface PreferenceController (PreviewTesting)
- (void)co_installAppearanceLayoutIfNeeded;
- (void)co_installPreviewCacheControls;
- (void)co_loadCacheSettings;
- (void)co_saveCacheSettings;
- (NSUInteger)co_previewByteLimit;
- (COPreviewCache *)co_previewCache;
@end

@interface COTestPreviewPreferences : PreferenceController
@property (nonatomic, strong) COPreviewCache *cache;
@property (nonatomic, strong) NSView *pane;
@end

@implementation COTestPreviewPreferences
- (COPreviewCache *)co_previewCache { return self.cache; }
@end

@interface COCountingPreviewLoader : COImageLoader
@property (atomic) NSUInteger reads;
@end

@implementation COCountingPreviewLoader
- (NSImage *)originalForItem:(NSString *)item coverPath:(NSString **)coverPath emptyBook:(BOOL *)emptyBook
{
	self.reads++;
	return [super originalForItem:item coverPath:coverPath emptyBook:emptyBook];
}
@end

@interface COPreviewCacheTests : XCTestCase
@property (nonatomic, strong) NSURL *root;
@property (nonatomic, strong) NSUserDefaults *settings;
@property (nonatomic, copy) NSString *suite;
@property (nonatomic, strong) COPreviewCache *cache;
@end

@implementation COPreviewCacheTests

- (void)setCache:(COPreviewCache *)cache
{
	if (cache == _cache) return;
	[_cache invalidate];
	_cache = cache;
}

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

- (void)testLegacyArchiveCoverRecountsPagesWithoutDiscardingPhotoPreviews
{
	NSString *book = [self copyFixture:@"sample.zip" to:@"shelf/Book.CbZ"];
	NSString *photo = [self copyFixture:@"01.png" to:@"shelf/Photo.PNG"];
	NSString *folder = book.stringByDeletingLastPathComponent;
	NSData *bitmap = [NSData dataWithContentsOfFile:photo];
	// A legacy cover could count a metadata entry as a page or skip a book
	// entirely and show the next photo as the folder cover.
	for (NSString *item in @[book, photo, folder]) {
		NSArray *key = @[@(COImageLoaderModeDirectory), item, item, @2048.0, @2048.0, @YES];
		NSArray *candidates = [item isEqual:folder] ? @[COFileVersion(book), COFileVersion(photo)] : @[];
		NSDictionary *record = @{@"png":bitmap, @"width":@64, @"height":@64, @"candidates":candidates,
			@"version":COFileVersion(item), @"pages":[item isEqual:book] ? @4 : @0};
		[self.cache storeForKey:key generation:self.cache.generation cost:bitmap.length produce:^NSDictionary *{ return record; }];
	}
	XCTAssertGreaterThan(self.size, 0);
	for (int pass = 0; pass < 2; pass++) {
		self.cache = [self newCache];
		COCountingPreviewLoader *shelf = [self open:folder];
		XCTAssertNotNil([shelf.requests shelfCoverForItem:photo priority:COReadSelected owner:nil].image);
		XCTAssertEqual(shelf.reads, 0);
		XCTAssertNotNil([shelf.requests shelfCoverForItem:book priority:COReadSelected owner:nil].image);
		XCTAssertEqual([shelf coverPageCountForItem:book], 3);
		XCTAssertEqual(shelf.reads, pass == 0 ? 1 : 0);
		COCountingPreviewLoader *parent = [self open:folder.stringByDeletingLastPathComponent];
		COImageSource *cover = [parent.requests shelfCoverForItem:folder priority:COReadSelected owner:nil];
		XCTAssertEqualObjects(cover.coverPath, book);
		XCTAssertEqual(parent.reads, pass == 0 ? 1 : 0);
		XCTAssertGreaterThan(self.size, 0);
	}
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

- (void)testFilteredMosaicSelectsBeforeLimitingAndKeepsOrdinaryCover
{
	for (int i = 0; i < 8; ++i)
		[self copyFixture:@"01.png" to:[NSString stringWithFormat:@"shelf/album/%d.png", i]];
	NSString *hit = [self copyFixture:@"02.png" to:@"shelf/album/hit.png"];
	NSString *folder = hit.stringByDeletingLastPathComponent;
	NSString *nested = [self copyFixture:@"03.png" to:@"shelf/album/sub/hit2.png"];
	[self copyFixture:@"03.png" to:@"shelf/album/skip/hit3.png"];
	COImageLoader *loader = [self open:folder.stringByDeletingLastPathComponent];
	NSArray *(^tiles)(NSString *) = ^NSArray *(NSString *condition) {
		COSmartQuery *query = condition ? [[COSmartQuery alloc] initWithString:condition] : nil;
		return [loader folderTilesAtPath:folder cover:nil pixelLimit:48 operation:[NSOperation new]
			resuming:nil query:query progress:nil];
	};
	NSArray *ordinary = [tiles(nil) valueForKey:@"coverPath"];
	XCTAssertEqual(ordinary.count, 6);
	XCTAssertEqualObjects([tiles(@"hit -skip") valueForKey:@"coverPath"], (@[hit, nested]));
	XCTAssertEqual(tiles(@"album").count, 0);
	XCTAssertEqual(tiles(@".png").count, 6);
	XCTAssertEqualObjects([tiles(nil) valueForKey:@"coverPath"], ordinary);
}

- (void)testFilteredMosaicChecksPagesInsideBooks
{
	NSString *book = [self copyFixture:@"sample.zip" to:@"shelf/album/story.zip"];
	NSString *folder = book.stringByDeletingLastPathComponent;
	COImageLoader *loader = [self open:folder.stringByDeletingLastPathComponent];
	for (NSString *word in @[@"02", @"story"]) {
		NSArray *tiles = [loader folderTilesAtPath:folder cover:nil pixelLimit:48 operation:[NSOperation new]
			resuming:nil query:[[COSmartQuery alloc] initWithString:word] progress:nil];
		XCTAssertEqual(tiles.count, [word isEqual:@"02"] ? 1u : 0u);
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

- (void)testChangingTheLimitTrimsExistingPreviewsAndPersistsAcrossLaunches
{
	self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
	XCTAssertEqual(self.cache.byteLimit, 512 * COPreviewMegabyte);
	self.cache.byteLimit = 5000 * COPreviewMegabyte;
	XCTAssertFalse([NSFileManager.defaultManager fileExistsAtPath:self.root.path]);
	self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
	XCTAssertEqual(self.cache.byteLimit, 5000 * COPreviewMegabyte);
	NSData *tile = [NSMutableData dataWithLength:400000];
	for (int i = 0; i < 4; ++i) {
		[self.cache storeForKey:@[@(i)] generation:self.cache.generation cost:1 produce:^NSDictionary *{
			return @{@"image":tile};
		}];
	}
	XCTAssertGreaterThan(self.size, (int64_t)COPreviewMegabyte);
	XCTAssertNotNil([self.cache recordForKey:@[@0] generation:self.cache.generation]);
	self.cache.byteLimit = COPreviewMegabyte;
	XCTAssertLessThanOrEqual(self.size, (int64_t)COPreviewMegabyte);
	NSURL *database = [self.root URLByAppendingPathComponent:@"Previews-v1.sqlite"];
	XCTAssertLessThanOrEqual([NSFileManager.defaultManager attributesOfItemAtPath:database.path error:nil].fileSize, COPreviewMegabyte);
	XCTAssertNotNil([self.cache recordForKey:@[@0] generation:self.cache.generation]);
	XCTAssertNotNil([self.cache recordForKey:@[@3] generation:self.cache.generation]);
	XCTAssertNil([self.cache recordForKey:@[@1] generation:self.cache.generation]);
	XCTAssertNil([self.cache recordForKey:@[@2] generation:self.cache.generation]);
	self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
	XCTAssertEqual(self.cache.byteLimit, COPreviewMegabyte);
	XCTAssertNotNil([self.cache recordForKey:@[@3] generation:self.cache.generation]);
	[self clear];
	XCTAssertEqual(self.cache.byteLimit, COPreviewMegabyte);
}

- (void)testPendingWriteUsesTheNewLimitWithoutFlushingSmallerPreviews
{
	self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
	[self.cache storeForKey:@[@"small"] generation:self.cache.generation cost:1 produce:^NSDictionary *{ return @{@"a":@1}; }];
	int64_t saved = self.size;
	XCTAssertGreaterThan(saved, 0);
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	XCTestExpectation *encoding = [self expectationWithDescription:@"large preview encoding"];
	[self.cache storeForKey:@[@"large"] generation:self.cache.generation cost:1 produce:^NSDictionary *{
		[encoding fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
		return @{@"image":[NSMutableData dataWithLength:2 * COPreviewMegabyte]};
	}];
	[self waitForExpectations:@[encoding] timeout:2];
	self.cache.byteLimit = COPreviewMegabyte;
	dispatch_semaphore_signal(resume);
	XCTAssertEqual(self.size, saved);
	XCTAssertNotNil([self.cache recordForKey:@[@"small"] generation:self.cache.generation]);
	XCTAssertNil([self.cache recordForKey:@[@"large"] generation:self.cache.generation]);
}

- (void)testOversizedCoverDoesNotDisplaceSmallerPreviewsWhenShrinkingOrWriting
{
	self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
	[self.cache storeForKey:@[@"small"] generation:self.cache.generation cost:1 produce:^NSDictionary *{ return @{@"a":@1}; }];
	int64_t saved = self.size;
	XCTAssertGreaterThan(saved, 0);
	[self.cache storeForKey:@[@"large"] generation:self.cache.generation cost:1 produce:^NSDictionary *{
		return @{@"image":[NSMutableData dataWithLength:2 * COPreviewMegabyte]};
	}];
	XCTAssertGreaterThan(self.size, (int64_t)COPreviewMegabyte);
	self.cache.byteLimit = COPreviewMegabyte;
	XCTAssertEqual(self.size, saved);
	XCTAssertNil([self.cache recordForKey:@[@"large"] generation:self.cache.generation]);

	// The serialized image alone fits, but its SQLite pages and indexes do not.
	[self.cache storeForKey:@[@"nearLimit"] generation:self.cache.generation cost:1 produce:^NSDictionary *{
		return @{@"image":[NSMutableData dataWithLength:COPreviewMegabyte - 1000]};
	}];
	XCTAssertEqual(self.size, saved);
	XCTAssertNotNil([self.cache recordForKey:@[@"small"] generation:self.cache.generation]);
	XCTAssertNil([self.cache recordForKey:@[@"nearLimit"] generation:self.cache.generation]);
}

- (void)testSavedLimitIsEnforcedOnLaunchAndWhenStorageIsReenabled
{
	for (NSNumber *enabled in @[@YES, @NO]) {
		self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
		self.cache.byteLimit = 4 * COPreviewMegabyte;
		[self.cache storeForKey:@[@"big"] generation:self.cache.generation cost:1 produce:^NSDictionary *{
			return @{@"image":[NSMutableData dataWithLength:2 * COPreviewMegabyte]};
		}];
		XCTAssertGreaterThan(self.size, (int64_t)COPreviewMegabyte);
		self.cache.enabled = enabled.boolValue;
		self.cache = nil;
		// Simulate quitting after saving the limit but before the trim completes.
		[self.settings setInteger:COPreviewMegabyte forKey:@"PreviewCacheByteLimit"];
		self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
		if (!enabled.boolValue) {
			XCTAssertGreaterThan(self.size, (int64_t)COPreviewMegabyte);
			self.cache.enabled = YES;
		}
		XCTAssertEqual(self.size, 0);
	}
}

- (void)testAdvancedPreferencesPlaceDiskPreviewsBetweenBufferingAndPDFLinks
{
	PreferenceController *preferences = [(id)NSApp.delegate valueForKey:@"prefController"];
	[preferences co_installAppearanceLayoutIfNeeded];
	[preferences co_installAppearanceLayoutIfNeeded];
	NSButton *check = [preferences valueForKey:@"storePreviewsCheck"];
	NSButton *button = [preferences valueForKey:@"clearPreviewsButton"];
	NSTextField *usage = [preferences valueForKey:@"previewUsage"];
	NSTextField *limit = [preferences valueForKey:@"previewLimitField"];
	NSPopUpButton *field = [preferences valueForKey:@"bufferingModePopUpButton"];
	NSPopUpButton *links = [preferences valueForKey:@"openLinkPopUpButton"];
	XCTAssertNotNil(check);
	XCTAssertNotNil(button);
	XCTAssertNotNil(usage);
	XCTAssertNotNil(limit);
	if (!check || !button || !usage || !limit) return;
	NSTabViewItem *advanced = [preferences valueForKey:@"advancedTab"];
	XCTAssertTrue([field isDescendantOf:advanced.view]);
	XCTAssertTrue([links isDescendantOf:advanced.view]);
	NSButton *ok = nil;
	for (NSView *view in advanced.tabView.window.contentView.subviews)
		if ([view isKindOfClass:NSButton.class] && [(NSButton *)view action] == @selector(sheetOk:)) ok = (NSButton *)view;
	XCTAssertEqual(ok.target, preferences);
	XCTAssertEqual(check.superview, field.superview);
	XCTAssertTrue(limit.isEditable);
	XCTAssertGreaterThan(limit.accessibilityLabel.length, 0U);
	XCTAssertLessThan(NSMaxY(limit.frame), NSMinY(check.frame));
	XCTAssertEqualWithAccuracy(NSMinX(field.frame), NSMinX(limit.frame), 1);
	XCTAssertLessThan(NSMaxX(check.frame), NSMinX(usage.frame));
	XCTAssertEqualWithAccuracy(NSMidY(check.frame), NSMidY(usage.frame), 1);
	XCTAssertEqualWithAccuracy(NSMidY(check.frame), NSMidY(button.frame), 1);
	XCTAssertLessThan(NSMaxX(usage.frame), NSMinX(button.frame));
	for (NSView *view in @[check, limit, usage, button]) {
		XCTAssertTrue(NSContainsRect(field.superview.bounds, view.frame));
		XCTAssertLessThan(NSMaxY(view.frame), NSMinY(field.frame));
		XCTAssertGreaterThan(NSMinY([view convertRect:view.bounds toView:advanced.view]),
			NSMaxY([links convertRect:links.bounds toView:advanced.view]));
		for (NSView *other in field.superview.subviews)
			if (other != view && !other.hidden) XCTAssertFalse(NSIntersectsRect(view.frame, other.frame), @"%@", other);
	}
}

- (COTestPreviewPreferences *)previewPreferences
{
	COTestPreviewPreferences *preferences = [COTestPreviewPreferences new];
	preferences.cache = self.cache;
	[preferences setValue:self.settings forKey:@"defaults"];
	preferences.pane = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 587, 488)];
	NSPopUpButton *field = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(158, 307, 110, 26) pullsDown:NO];
	[preferences.pane addSubview:field];
	[preferences setValue:field forKey:@"bufferingModePopUpButton"];
	[preferences co_installPreviewCacheControls];
	[preferences co_loadCacheSettings];
	return preferences;
}

- (void)testPreviewLimitAcceptsOnlyWholeMegabytesOnSave
{
	self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
	COTestPreviewPreferences *preferences = [self previewPreferences];
	NSTextField *limit = [preferences valueForKey:@"previewLimitField"];
	XCTAssertEqualObjects(limit.stringValue, @"512");
	XCTAssertTrue(limit.isEnabled);
	limit.stringValue = @"1000";
	XCTAssertEqual(self.cache.byteLimit, 512 * COPreviewMegabyte);
	[preferences co_loadCacheSettings]; // Reopen after cancelling the edit.
	XCTAssertEqualObjects(limit.stringValue, @"512");
	for (NSString *invalid in @[@"", @"0", @"-2", @"1.5", @"2 GB", @"2,5", @"1e6", @"9223372036855", @"99999999999999999999999"]) {
		limit.stringValue = invalid;
		XCTAssertEqual(preferences.co_previewByteLimit, 0U, @"%@", invalid);
		[preferences co_saveCacheSettings];
		XCTAssertEqual(self.cache.byteLimit, 512 * COPreviewMegabyte);
	}
	limit.stringValue = @" １２３４ ";
	[preferences co_saveCacheSettings];
	XCTAssertEqual(self.cache.byteLimit, 1234 * COPreviewMegabyte);
	[preferences co_loadCacheSettings];
	XCTAssertEqualObjects(limit.stringValue, @"1234");
}

- (void)testPreferencesApplyOnSaveAndClearImmediatelyEvenWhenDisabled
{
	self.cache = [[COPreviewCache alloc] initWithDirectory:self.root defaults:self.settings];
	[self.cache storeForKey:@[@"a"] generation:self.cache.generation cost:1 produce:^NSDictionary *{ return @{@"a": @2}; }];
	int64_t saved = self.size;
	XCTAssertGreaterThan(saved, 0);
	COTestPreviewPreferences *preferences = [self previewPreferences];
	NSButton *check = [preferences valueForKey:@"storePreviewsCheck"];
	NSButton *button = [preferences valueForKey:@"clearPreviewsButton"];
	NSTextField *usage = [preferences valueForKey:@"previewUsage"];
	NSTextField *limit = [preferences valueForKey:@"previewLimitField"];
	XCTAssertEqual(check.state, NSControlStateValueOn);
	limit.stringValue = @"1";
	[check performClick:nil];
	XCTAssertFalse(limit.isEnabled);
	XCTAssertTrue(self.cache.isEnabled);
	[preferences co_saveCacheSettings];
	XCTAssertFalse(self.cache.isEnabled);
	[preferences co_loadCacheSettings];
	XCTAssertEqual(check.state, NSControlStateValueOff);
	XCTAssertFalse(limit.isEnabled);
	XCTAssertEqualObjects(limit.stringValue, @"512");
	XCTAssertEqual(self.size, saved);
	XCTAssertEqualObjects(usage.stringValue, [NSByteCountFormatter stringFromByteCount:saved countStyle:NSByteCountFormatterCountStyleFile]);
	XCTAssertTrue(button.enabled);
	[button performClick:nil];
	XCTAssertFalse(button.enabled);
	XCTAssertEqual(self.size, 0);
	XCTAssertEqualObjects(usage.stringValue, [NSByteCountFormatter stringFromByteCount:0 countStyle:NSByteCountFormatterCountStyleFile]);
	XCTAssertFalse(button.enabled);
	XCTAssertFalse(self.cache.isEnabled);
	[check performClick:nil];
	XCTAssertTrue(limit.isEnabled);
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

- (void)testDiscardedStoreCannotReopenOrRemoveItsReplacement
{
	COPreviewCache *old = self.cache;
	NSObject *before = old.generation;
	[old storeForKey:@[@"kept"] generation:before cost:1 produce:^NSDictionary *{ return @{@"a": @1}; }];
	XCTAssertGreaterThan(self.size, 0);
	XCTestExpectation *started = [self expectationWithDescription:@"late encoder"];
	dispatch_semaphore_t resume = dispatch_semaphore_create(0);
	[old storeForKey:@[@"late"] generation:before cost:1 produce:^NSDictionary *{
		[started fulfill];
		XCTAssertEqual(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)), 0);
		return @{@"a": @2};
	}];
	[self waitForExpectations:@[started] timeout:3];
	[old invalidate];
	dispatch_semaphore_signal(resume);
	XCTAssertNil(old.generation);
	old.enabled = YES;
	XCTAssertNil(old.generation);
	XCTAssertLessThan(self.size, 0);
	self.cache = [self newCache];
	XCTAssertTrue(self.cache.isEnabled);
	XCTestExpectation *rejected = [self expectationWithDescription:@"discarded clear"];
	[old clearWithCompletion:^(BOOL success) { XCTAssertFalse(success); [rejected fulfill]; }];
	[self waitForExpectations:@[rejected] timeout:3];
	XCTAssertNotNil([self.cache recordForKey:@[@"kept"] generation:self.cache.generation]);
	XCTAssertNil([self.cache recordForKey:@[@"late"] generation:self.cache.generation]);
}

- (void)testClearCannotUnlinkASubstitutedSymlinkAfterAnEarlierCorruptRead
{
	NSURL *file = [self.root URLByAppendingPathComponent:@"Previews-v1.sqlite"];
	NSURL *other = [self.root URLByAppendingPathComponent:@"other-file"];
	NSFileManager *files = NSFileManager.defaultManager;
	XCTAssertTrue([files createDirectoryAtURL:self.root withIntermediateDirectories:YES attributes:nil error:nil]);
	XCTAssertTrue([@"invalid database" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	XCTAssertLessThan(self.size, 0);
	XCTAssertTrue([files moveItemAtURL:file toURL:other error:nil]);
	XCTAssertTrue([files createSymbolicLinkAtURL:file withDestinationURL:other error:nil]);
	XCTestExpectation *rejected = [self expectationWithDescription:@"preserve link"];
	[self.cache clearWithCompletion:^(BOOL success) { XCTAssertFalse(success); [rejected fulfill]; }];
	[self waitForExpectations:@[rejected] timeout:3];
	XCTAssertNotNil([files destinationOfSymbolicLinkAtPath:file.path error:nil]);
	XCTAssertEqualObjects([NSString stringWithContentsOfURL:other encoding:NSUTF8StringEncoding error:nil], @"invalid database");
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
