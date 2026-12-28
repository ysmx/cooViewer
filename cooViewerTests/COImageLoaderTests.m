//
//  COImageLoaderTests.m
//  cooViewerTests
//
//  Integration tests exercising COImageLoader's real directory/archive/PDF
//  decode paths against fixture files in cooViewerTests/Fixtures/. The
//  Xcode file-system-synchronized test target flattens resource folders, so
//  fixtures are located by filename via -pathForResource:ofType: rather than
//  by their source subfolder.
//

#import <XCTest/XCTest.h>
#import <CoreServices/CoreServices.h>
#include <sys/stat.h>
#include <unistd.h>
#import "COImageOrder.h"
#import "COSavedSearch.h"
#import "XADWrapper.h"
#import "XADItem.h"

// Supply Spotlight hits in a known order without waiting for a temporary folder to be indexed.
@interface COImageLoader (SearchFixture)
- (NSError *)collectSearchPaths:(NSArray<NSString *> *)paths;
@end

@interface COFixtureSearchLoader : COImageLoader
@end

@implementation COFixtureSearchLoader
- (NSError *)collectSavedSearch
{
	NSError *error = nil;
	NSArray *paths = [NSArray arrayWithContentsOfURL:[NSURL fileURLWithPath:self.filePath] error:&error];
	return paths ? [self collectSearchPaths:paths] : error;
}
@end

@interface COImageLoaderTests : XCTestCase
@property (nonatomic, copy) NSString *tempDirectoryPath;
@end

@implementation COImageLoaderTests

- (void)tearDown
{
	if (self.tempDirectoryPath) {
		[[NSFileManager defaultManager] removeItemAtPath:self.tempDirectoryPath error:nil];
		self.tempDirectoryPath = nil;
	}
	[super tearDown];
}

- (NSString *)fixturePathForResource:(NSString *)name ofType:(NSString *)type
{
	NSBundle *bundle = [NSBundle bundleForClass:[self class]];
	NSString *path = [bundle pathForResource:name ofType:type];
	XCTAssertNotNil(path, @"missing fixture %@.%@ in test bundle resources", name, type);
	return path;
}

// Directory mode needs a real folder on disk (the test bundle flattens all
// fixtures into one Resources folder), so copy the three sample images into
// a fresh temporary directory to get an isolated, well-defined listing.
- (NSString *)makeTempDirectoryWithSampleImages
{
	NSString *tempDir = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
	[[NSFileManager defaultManager] createDirectoryAtPath:tempDir withIntermediateDirectories:YES attributes:nil error:nil];
	for (NSString *name in @[@"01", @"02", @"03"]) {
		NSString *source = [self fixturePathForResource:name ofType:@"png"];
		NSString *destination = [tempDir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.png", name]];
		[[NSFileManager defaultManager] copyItemAtPath:source toPath:destination error:nil];
	}
	self.tempDirectoryPath = tempDir;
	return tempDir;
}

#pragma mark - Directory mode

- (void)testFolderPagesAndItemsRemainIndependentWhenOtherContentIsAdded
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSFileManager *files = NSFileManager.defaultManager;
	COImageLoader *(^openFolder)(void) = ^COImageLoader *{
		return [[COImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil folderContent:COFolderPages];
	};
	for (NSString *leaf in @[@"notes.txt", @".DS_Store"])
		XCTAssertTrue([NSData.data writeToFile:[root stringByAppendingPathComponent:leaf] atomically:YES]);
	NSString *source = [root stringByAppendingPathComponent:@"01.png"];
	for (int i = 4; i <= 8; i++) {
		NSString *leaf = [NSString stringWithFormat:@"%d.PNG", i];
		XCTAssertTrue([files copyItemAtPath:source toPath:[root stringByAppendingPathComponent:leaf] error:nil]);
	}

	COImageLoader *book = openFolder();
	XCTAssertEqual(book.mode, COImageLoaderModeDirectory);
	XCTAssertTrue(book.isImageFolderBook);
	XCTAssertTrue(book.supportsSpreads);
	XCTAssertFalse(book.isBookShelf);
	XCTAssertFalse(book.isPhotoSequence);
	XCTAssertFalse(book.readSubFolder);
	XCTAssertFalse(book.canSortByDate);
	XCTAssertNil(book.documentVersion);
	XCTAssertEqual(book.itemCount, 8);
	XCTAssertEqualObjects([book itemPathAtIndex:0], source);
	XCTAssertTrue([[COImageLoader alloc] initForParentPreview:root operation:nil].isBookShelf);
	XCTAssertTrue([[COImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil folderContent:COFolderItems].isBookShelf);

	for (NSString *leaf in @[@"z.cbz", @"z.pdf", @"z.jpg"]) {
		NSString *extra = [root stringByAppendingPathComponent:leaf];
		if ([leaf isEqual:@"z.jpg"]) {
			XCTAssertTrue([files createDirectoryAtPath:extra withIntermediateDirectories:NO attributes:nil error:nil]);
			XCTAssertTrue([files copyItemAtPath:source toPath:[extra stringByAppendingPathComponent:@"page.png"] error:nil]);
		} else {
			XCTAssertTrue([NSData.data writeToFile:extra atomically:YES]);
		}
		COImageLoader *mixed = openFolder();
		XCTAssertTrue(mixed.usesImagePages);
		XCTAssertTrue(mixed.supportsSpreads);
		XCTAssertEqualObjects(mixed.pathArray, book.pathArray);
		COImageLoader *items = [[COImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil folderContent:COFolderItems];
		XCTAssertTrue(items.isBookShelf);
		XCTAssertEqual(items.itemCount, 9);
		COImageLoader *recursive = [[COImageLoader alloc] initWithPath:root readSubFolder:YES controller:nil folderContent:COFolderPages];
		XCTAssertEqual(recursive.itemCount, [leaf isEqual:@"z.jpg"] ? 9 : 8);
		XCTAssertTrue([files removeItemAtPath:extra error:nil]);
	}
	for (NSString *page in book.pathArray) {
		if (![page isEqual:source]) XCTAssertTrue([files removeItemAtPath:page error:nil]);
	}
	XCTAssertTrue(openFolder().isImageFolderBook);
	XCTAssertTrue([files removeItemAtPath:source error:nil]);
	COImageLoader *empty = openFolder();
	XCTAssertEqual(empty.loadState, COImageLoadEmpty);
	XCTAssertEqual(empty.realItemCount, 0);
	XCTAssertFalse(empty.isBookShelf);
}

- (void)testUnreadableFolderCannotBecomeAnEmptyShelfOrPhotoSequence
{
	NSString *directory = [self makeTempDirectoryWithSampleImages];
	NSFileManager *manager = NSFileManager.defaultManager;
	XCTAssertTrue([manager setAttributes:@{NSFilePosixPermissions:@0000} ofItemAtPath:directory error:nil]);
	@try {
		XCTSkipIf([manager contentsOfDirectoryAtPath:directory error:nil] != nil, @"Account bypasses directory permissions");
		for (COImageLoader *loader in @[
			[[COImageLoader alloc] initWithPath:directory readSubFolder:NO controller:nil],
			[[COImageLoader alloc] initWithPath:directory readSubFolder:NO controller:nil folderContent:COFolderPages],
			[[COImageLoader alloc] initWithPath:directory readSubFolder:YES controller:nil folderContent:COFolderPagesFromImage]
		]) {
			XCTAssertEqual(loader.loadState, COImageLoadFailed);
			XCTAssertNotNil(loader.loadError);
			XCTAssertFalse(loader.showsEmptyPlaceholder);
			XCTAssertEqual(loader.itemCount, 0);
			XCTAssertNil([loader itemAtIndex:0]);
		}
	} @finally {
		XCTAssertTrue([manager setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:directory error:nil]);
	}
}

- (void)testCancelledParentPreviewHasNoDisplaySlots
{
	NSString *directory = [self makeTempDirectoryWithSampleImages];
	NSOperation *operation = [NSBlockOperation new];
	[operation cancel];
	COImageLoader *loader = [[COImageLoader alloc] initForParentPreview:directory operation:operation];
	XCTAssertEqual(loader.loadState, COImageLoadCancelled);
	XCTAssertEqual(loader.loadError.code, NSUserCancelledError);
	XCTAssertFalse(loader.showsEmptyPlaceholder);
	XCTAssertEqual(loader.itemCount, 0);
	XCTAssertNil([loader itemAtIndex:0]);
}

- (void)testChildCoversSkipHiddenPackagesCyclesAndBrokenFirstImage
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSFileManager *manager = NSFileManager.defaultManager;
	NSString *child = [root stringByAppendingPathComponent:@"Series/2"];
	for (NSString *name in @[@"Series/2", @"Series/10", @".Hidden", @"Skip.app", @"Empty"]) {
		NSString *path = [root stringByAppendingPathComponent:name];
		XCTAssertTrue([manager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil]);
		if ([name isEqual:@"Empty"]) continue;
		XCTAssertTrue([manager copyItemAtPath:[self fixturePathForResource:@"01" ofType:@"png"]
			toPath:[path stringByAppendingPathComponent:@"2.png"] error:nil]);
	}
	[@"broken" writeToFile:[child stringByAppendingPathComponent:@"1.png"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
	[manager createSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"Loop"] withDestinationPath:root error:nil];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil];
	XCTAssertEqual(loader.itemCount, 4);
	XCTAssertEqualObjects([loader itemPathAtIndex:3], child.stringByDeletingLastPathComponent);
	NSImage *thumbnail = nil;
	NSImage *image = [loader itemAtIndex:3 allowPlaceholder:NO thumbnailPixelSize:NSMakeSize(1, 1) thumbnail:&thumbnail];
	XCTAssertNotNil(image);
	XCTAssertNotNil(thumbnail);
	COImageLoader *shelf = [[COImageLoader alloc] initWithPath:root readSubFolder:YES controller:nil];
	XCTAssertTrue(shelf.isBookShelf);
	XCTAssertFalse(shelf.readSubFolder);
	XCTAssertEqualObjects(loader.pathArray, shelf.pathArray);
	COImageLoader *flat = [[COImageLoader alloc] initWithPath:root readSubFolder:YES controller:nil folderContent:COFolderPagesFromImage];
	XCTAssertTrue(flat.isPhotoSequence);
	XCTAssertTrue(flat.supportsSpreads);
	XCTAssertEqual(flat.itemCount, 6);
	XCTAssertFalse([flat.pathArray containsObject:child.stringByDeletingLastPathComponent]);
	XCTAssertTrue([flat.pathArray containsObject:[child stringByAppendingPathComponent:@"2.png"]]);
}

- (void)testPreviousFolderUsesThePageImmediatelyBeforeTheCurrentPage
{
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:[self makeTempDirectoryWithSampleImages]
												 readSubFolder:YES controller:nil folderContent:COFolderPagesFromImage];
	[loader replaceOrder:@[@"A/1.png", @"A/2.png", @"B/3.png", @"C/4.png", @"C/5.png"]];
	XCTAssertEqual([loader prevFolder:1], 3);
	XCTAssertEqual([loader prevFolder:2], 0);
	XCTAssertEqual([loader prevFolder:3], 0);
	XCTAssertEqual([loader prevFolder:4], 2);
	XCTAssertEqual([loader prevFolder:5], 3);
	[loader replaceOrder:@[@"A/1.png", @"B/2.png"]];
	XCTAssertEqual([loader prevFolder:1], 1);
	XCTAssertEqual([loader prevFolder:2], 0);
}

- (void)testDirectoryModeListsAllThreeImagesInSortedOrder
{
	NSString *directory = [self makeTempDirectoryWithSampleImages];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:directory readSubFolder:NO controller:nil];

	XCTAssertEqual([loader mode], COImageLoaderModeDirectory);
	XCTAssertEqual([loader itemCount], 3);
	XCTAssertEqualObjects([[loader itemPathAtIndex:0] lastPathComponent], @"01.png");
	XCTAssertEqualObjects([[loader itemPathAtIndex:1] lastPathComponent], @"02.png");
	XCTAssertEqualObjects([[loader itemPathAtIndex:2] lastPathComponent], @"03.png");
}

- (void)testPhotoSequenceFolderAndCaptionAgreeForEveryJPEGAndPNGExtensionCase
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSString *folder = [root stringByAppendingPathComponent:@"Photos"];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	NSData *png = [NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:@"01.png"]];
	NSData *jpeg = [[NSBitmapImageRep imageRepWithData:png] representationUsingType:NSBitmapImageFileTypeJPEG properties:@{}];
	NSMutableArray *expected = [NSMutableArray array];
	for (NSString *ext in @[@"jpg", @"jpeg", @"png"]) {
		for (NSUInteger mask = 0; mask < (1u << ext.length); mask++) {
			NSMutableString *suffix = [NSMutableString string];
			for (NSUInteger i = 0; i < ext.length; i++) {
				NSString *letter = [ext substringWithRange:NSMakeRange(i, 1)];
				[suffix appendString:mask & (1u << i) ? letter.uppercaseString : letter];
			}
			NSString *name = [NSString stringWithFormat:@"Case%02lu.%@", (unsigned long)expected.count, suffix];
			NSString *path = [folder stringByAppendingPathComponent:name];
			XCTAssertTrue([([ext isEqual:@"png"] ? png : jpeg) writeToFile:path atomically:YES]);
			[expected addObject:path];
		}
	}
	COImageLoader *photos = [[COImageLoader alloc] initWithPath:folder readSubFolder:NO controller:nil folderContent:COFolderPagesFromImage];
	COImageLoader *shelf = [[COImageLoader alloc] initWithPath:folder readSubFolder:NO controller:nil];
	XCTAssertEqualObjects(photos.pathArray, expected);
	XCTAssertEqualObjects(shelf.pathArray, expected);
	for (int index = 0; index < shelf.realItemCount; ++index) {
		XCTAssertFalse([shelf isCoverAtIndex:index]);
		XCTAssertNotNil([shelf itemAtIndex:index allowPlaceholder:NO]);
	}
	COImageLoader *parent = [[COImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil];
	COImageSource *cover = [parent.requests sourceForItem:folder priority:COReadSelected owner:nil];
	XCTAssertEqualObjects(cover.coverPath, expected.firstObject);
	NSArray *tiles = [parent folderTilesAtPath:folder cover:cover pixelLimit:48 operation:nil resuming:nil query:nil progress:nil];
	XCTAssertEqualObjects([tiles valueForKey:@"coverPath"], [expected subarrayWithRange:NSMakeRange(0, 6)]);
	XCTAssertEqualObjects([parent folderItemCountForItem:folder], @32);
}

- (void)testBooksAndDirectoriesWithMixedCaseExtensionsKeepTheirRoles
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSFileManager *manager = NSFileManager.defaultManager;
	NSArray *books = @[@"04.CbZ", @"05.ZIP", @"06.PdF"];
	for (NSString *name in books) {
		NSString *source = [self fixturePathForResource:@"sample" ofType:[name isEqual:@"06.PdF"] ? @"pdf" : @"zip"];
		XCTAssertTrue([manager copyItemAtPath:source toPath:[root stringByAppendingPathComponent:name] error:nil]);
	}
	NSString *directory = [root stringByAppendingPathComponent:@"07.JPG"];
	XCTAssertTrue([manager createDirectoryAtPath:directory withIntermediateDirectories:NO attributes:nil error:nil]);
	XCTAssertTrue([manager copyItemAtPath:[root stringByAppendingPathComponent:@"01.png"]
		toPath:[directory stringByAppendingPathComponent:@"Inside.PnG"] error:nil]);
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil];
	XCTAssertEqual(loader.realItemCount, 7);
	XCTAssertEqualObjects(loader.listedFolders, [NSSet setWithObject:directory]);
	for (int i = 0; i < 3; ++i) {
		XCTAssertEqualObjects([loader itemNameAtIndex:i + 3].lastPathComponent, books[i]);
		XCTAssertTrue([loader isCoverAtIndex:i + 3]);
		XCTAssertNotNil([loader itemAtIndex:i + 3 allowPlaceholder:NO]);
		XCTAssertEqual([loader coverPageCountAtIndex:i + 3], 3);
	}
	COImageLoader *photos = [[COImageLoader alloc] initWithPath:root readSubFolder:YES controller:nil folderContent:COFolderPagesFromImage];
	XCTAssertEqual(photos.realItemCount, 4);
	XCTAssertTrue([photos.pathArray containsObject:[directory stringByAppendingPathComponent:@"Inside.PnG"]]);
	COImageLoader *child = [[COImageLoader alloc] initWithPath:directory readSubFolder:NO controller:nil];
	XCTAssertEqualObjects(child.siblingBookPaths, [[root stringsByAppendingPaths:books] arrayByAddingObject:directory]);
}

- (void)testOnlyRegularFilesAndLinksToRegularFilesBecomePages
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSFileManager *manager = NSFileManager.defaultManager;
	NSString *pipe = [root stringByAppendingPathComponent:@"Pipe.PNG"];
	XCTAssertEqual(mkfifo(pipe.fileSystemRepresentation, 0600), 0);
	NSDictionary *links = @{@"Picture.PnG": @"01.png", @"Loop.JPG": @".", @"Missing.png": @"absent", @"PipeLink.png": @"Pipe.PNG"};
	for (NSString *name in links) {
		XCTAssertTrue([manager createSymbolicLinkAtPath:[root stringByAppendingPathComponent:name]
			withDestinationPath:links[name] error:nil]);
	}
	XCTAssertTrue([NSData.data writeToFile:[root stringByAppendingPathComponent:@"NotAPackage.CvBdL"] atomically:YES]);
	NSArray *expected = [root stringsByAppendingPaths:@[@"01.png", @"02.png", @"03.png", @"Picture.PnG"]];
	COImageLoader *shelf = [[COImageLoader alloc] initWithPath:root readSubFolder:NO controller:nil];
	COImageLoader *photos = [[COImageLoader alloc] initWithPath:root readSubFolder:YES controller:nil folderContent:COFolderPagesFromImage];
	XCTAssertEqualObjects(shelf.pathArray, expected);
	XCTAssertEqualObjects(photos.pathArray, expected);
}

- (void)testExactImageLoadingRejectsMissingBrokenAndPlaceholderPages
{
	NSString *directory = [self makeTempDirectoryWithSampleImages];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:directory readSubFolder:NO controller:nil];
	XCTAssertNotNil([loader itemAtIndex:0 allowPlaceholder:NO]);
	XCTAssertNil([loader itemAtIndex:-1 allowPlaceholder:NO]);
	XCTAssertNil([loader itemAtIndex:loader.itemCount allowPlaceholder:NO]);
	NSString *file = [loader itemPathAtIndex:0];
	XCTAssertTrue([@"broken" writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	XCTAssertNotNil([loader itemAtIndex:0]);
	XCTAssertNil([loader itemAtIndex:0 allowPlaceholder:NO]);
	for (NSString *path in loader.pathArray) {
		XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:path error:nil]);
	}
	XCTAssertNotNil([loader itemAtIndex:0]);
	XCTAssertNil([loader itemAtIndex:0 allowPlaceholder:NO]);
	COImageLoader *empty = [[COImageLoader alloc] initWithPath:directory readSubFolder:NO controller:nil];
	XCTAssertEqual(empty.loadState, COImageLoadEmpty);
	XCTAssertEqual(empty.realItemCount, 0);
	XCTAssertNil(empty.loadError);
	XCTAssertTrue(empty.showsEmptyPlaceholder);
	XCTAssertNotNil([empty itemAtIndex:0]);
	XCTAssertNil([empty itemAtIndex:0 allowPlaceholder:NO]);
}

#pragma mark - Thumbnails

- (void)testPNGThumbnailUsesRequestedPixelsAndKeepsTheOriginalPage
{
	NSString *folder = [self makeTempDirectoryWithSampleImages];
	NSString *zip = [self fixturePathForResource:@"sample" ofType:@"zip"];
	for (NSString *path in @[folder, zip]) {
		COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
		NSImage *thumbnail = nil;
		NSImage *original = [loader itemAtIndex:0 allowPlaceholder:NO
						   thumbnailPixelSize:NSMakeSize(16, 32) thumbnail:&thumbnail];
		XCTAssertEqual(original.representations.firstObject.pixelsWide, 64);
		XCTAssertEqual(thumbnail.representations.firstObject.pixelsWide, 16);
		XCTAssertEqual(thumbnail.representations.firstObject.pixelsHigh, 16);
		XCTAssertTrue(NSEqualSizes(thumbnail.size, original.size));
		XCTAssertNotNil([loader itemAtIndex:0 allowPlaceholder:YES thumbnailPixelSize:NSMakeSize(100, 100) thumbnail:&thumbnail]);
		XCTAssertNil(thumbnail);
	}
}

- (void)testThumbnailUsesAppKitSizeForRetinaNamesAndFallsBackForOtherFormats
{
	NSString *directory = [self makeTempDirectoryWithSampleImages];
	NSString *retina = [directory stringByAppendingPathComponent:@"01@2x.png"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:[directory stringByAppendingPathComponent:@"01.png"]
														toPath:retina error:nil]);
	NSString *misnamed = [directory stringByAppendingPathComponent:@"02.png"];
	NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:[NSData dataWithContentsOfFile:misnamed]];
	XCTAssertTrue([[rep representationUsingType:NSBitmapImageFileTypeJPEG properties:@{}] writeToFile:misnamed atomically:YES]);
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:directory readSubFolder:NO controller:nil];
	NSImage *thumbnail = nil;
	NSSize limit = NSMakeSize(12, 12);
	NSImage *original = [loader itemAtIndex:0 allowPlaceholder:NO thumbnailPixelSize:limit thumbnail:&thumbnail];
	XCTAssertTrue(NSEqualSizes(thumbnail.size, original.size));
	XCTAssertEqual(thumbnail.representations.firstObject.pixelsWide, 12);
	XCTAssertNotNil([loader itemAtIndex:1 allowPlaceholder:NO thumbnailPixelSize:limit thumbnail:&thumbnail]);
	XCTAssertNil(thumbnail);
	XCTAssertNil([loader itemAtIndex:-1 allowPlaceholder:NO thumbnailPixelSize:limit thumbnail:&thumbnail]);
	XCTAssertNil(thumbnail);
}

- (void)testPNGReductionKeepsTransparencyAndAveragesFineHalftones
{
	NSString *directory = [self makeTempDirectoryWithSampleImages];
	NSBitmapImageRep *page = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
		pixelsWide:320 pixelsHigh:320 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
		isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
	page.size = NSMakeSize(160, 320);
	memset(page.bitmapData, 0, page.bytesPerPlane);
	for (int y = 0; y < 320; y++) {
		for (int x = 160; x < 320; x++) {
			unsigned char *pixel = page.bitmapData + y * page.bytesPerRow + x * 4;
			pixel[0] = pixel[1] = pixel[2] = (x + y) % 2 ? 255 : 0;
			pixel[3] = 255;
		}
	}
	NSString *path = [directory stringByAppendingPathComponent:@"01.png"];
	XCTAssertTrue([[page representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES]);
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:directory readSubFolder:NO controller:nil];
	NSImage *thumbnail = nil;
	NSImage *original = [loader itemAtIndex:0 allowPlaceholder:NO
					   thumbnailPixelSize:NSMakeSize(32, 32) thumbnail:&thumbnail];
	XCTAssertTrue(NSEqualSizes(original.size, NSMakeSize(160, 320)));
	XCTAssertTrue(NSEqualSizes(original.size, thumbnail.size));
	NSBitmapImageRep *pixels = (NSBitmapImageRep *)thumbnail.representations.firstObject;
	// The source has twice the horizontal DPI. Sample the middle of each half after the transform.
	XCTAssertEqual(pixels.pixelsWide, 16);
	XCTAssertEqual(pixels.pixelsHigh, 32);
	NSInteger y = pixels.pixelsHigh / 2;
	XCTAssertEqual([pixels colorAtX:pixels.pixelsWide / 4 y:y].alphaComponent, 0);
	NSColor *tone = [[pixels colorAtX:3 * pixels.pixelsWide / 4 y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
	XCTAssertEqual(tone.alphaComponent, 1);
	XCTAssertGreaterThan(tone.redComponent, 0.2);
	XCTAssertLessThan(tone.redComponent, 0.8);
}

#pragma mark - Archive mode

- (NSString *)archiveInDirectory:(NSString *)directory paths:(NSArray<NSString *> *)paths
{
	NSString *path = [directory stringByAppendingPathComponent:@"outer.cbz"];
	NSTask *task = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/zip"]
		arguments:[@[@"-0qj", path] arrayByAddingObjectsFromArray:paths] error:nil terminationHandler:nil];
	XCTAssertNotNil(task);
	[task waitUntilExit];
	XCTAssertEqual(task.terminationStatus, 0);
	return path;
}

- (void)testArchiveKeepsMixedCaseEntryNamesAndIgnoresFinderMetadata
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSString *archive = [root stringByAppendingPathComponent:@"Album.CbZ"];
	NSFileManager *manager = NSFileManager.defaultManager;
	XCTAssertTrue([manager copyItemAtPath:[self fixturePathForResource:@"sample" ofType:@"zip"]
		toPath:[root stringByAppendingPathComponent:@"Book.ZiP"] error:nil]);
	XCTAssertTrue([manager copyItemAtPath:[self fixturePathForResource:@"sample" ofType:@"pdf"]
		toPath:[root stringByAppendingPathComponent:@"Document.PdF"] error:nil]);
	// Generate both spellings even on a case-insensitive volume.
	NSTask *task = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/tar"]
		arguments:@[@"--format=zip", @"-cf", archive, @"-C", root,
			@"-s", @",^01.png$,Page.PNG,", @"-s", @",^02.png$,Page.png,",
			@"-s", @",^03.png$,__MACOSX/._Document.PdF,",
			@"01.png", @"02.png", @"03.png", @"Book.ZiP", @"Document.PdF"]
		error:nil terminationHandler:nil];
	[task waitUntilExit];
	XCTAssertNotNil(task);
	XCTAssertEqual(task.terminationStatus, 0);
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:archive readSubFolder:NO controller:nil];
	XCTAssertEqual(loader.loadState, COImageLoadReady);
	XCTAssertEqual(loader.realItemCount, 8);
	NSArray *pages = @[@"Page.PNG", @"Page.png", @"Book.ZiP/01.png", @"Book.ZiP/02.png", @"Book.ZiP/03.png",
		@"Document.PdF/1.pdf", @"Document.PdF/2.pdf", @"Document.PdF/3.pdf"];
	XCTAssertEqualObjects([NSSet setWithArray:loader.pathArray], [NSSet setWithArray:[archive stringsByAppendingPaths:pages]]);
	for (int i = 0; i < loader.realItemCount; i++) XCTAssertNotNil([loader itemAtIndex:i allowPlaceholder:NO]);
}

- (void)testCorruptNestedBookRejectsThePartialArchive
{
	NSString *directory = [self makeTempDirectoryWithSampleImages];
	NSString *child = [directory stringByAppendingPathComponent:@"broken.cbz"];
	XCTAssertTrue([@"broken" writeToFile:child atomically:YES encoding:NSUTF8StringEncoding error:nil]);
	NSString *outer = [self archiveInDirectory:directory paths:@[[directory stringByAppendingPathComponent:@"01.png"], child]];
	for (NSString *path in @[child, outer]) {
		COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
		XCTAssertEqual(loader.loadState, COImageLoadFailed);
		XCTAssertNotNil(loader.loadError);
		XCTAssertFalse(loader.showsEmptyPlaceholder);
		XCTAssertEqual(loader.itemCount, 0);
		XCTAssertNil([loader itemAtIndex:0]);
	}
}

- (void)testArchiveIndexPreservesDuplicatesAndPrefersTheFirstNonemptyOccurrence
{
	NSString *directory = [self makeTempDirectoryWithSampleImages];
	NSString *archive = [directory stringByAppendingPathComponent:@"duplicate.cbz"];
	XCTAssertTrue([NSData.data writeToFile:[directory stringByAppendingPathComponent:@"00.png"] atomically:YES]);
	NSTask *zip = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/tar"]
		arguments:@[@"--format=zip", @"-cf", archive, @"-s", @",^0[012].png$,same.png,", @"-C", directory,
			@"00.png", @"01.png", @"02.png"] error:nil terminationHandler:nil];
	[zip waitUntilExit];
	XCTAssertNotNil(zip);
	XCTAssertEqual(zip.terminationStatus, 0);
	XADWrapper *reader = [[XADWrapper alloc] initWithPath:archive];
	XCTAssertEqual(reader.contents.count, 3U);
	NSData *first = [NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:@"01.png"]];
	NSData *last = [NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:@"02.png"]];
	XCTAssertNotEqualObjects(first, last);
	XCTAssertTrue(reader.contents.firstObject.empty);
	XCTAssertEqualObjects(reader.contents.lastObject.data, last);
	XCTAssertEqualObjects([reader itemForPath:@"same.png"], first);
	XCTAssertNil([reader itemForPath:@"01.png"]);
}

- (void)testArchiveModeListsAllThreeImages
{
	NSString *archivePath = [self fixturePathForResource:@"sample" ofType:@"zip"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:archivePath readSubFolder:NO controller:nil];

	XCTAssertEqual([loader mode], COImageLoaderModeArchive, @"archive extension was not recognized - see #38's note on CFBundleDocumentTypes/mainBundle in Logic Test Bundles");
	XCTAssertEqual(loader.loadState, COImageLoadReady);
	XCTAssertEqual(loader.realItemCount, 3);
	XCTAssertEqual([loader itemCount], 3);
	XCTAssertFalse([loader crypted]);
}

- (void)testConcurrentArchiveReadsAlwaysReturnTheRequestedPage
{
	XADWrapper *archive = [[XADWrapper alloc] initWithPath:[self fixturePathForResource:@"sample" ofType:@"zip"]];
	NSArray *names = @[@"01", @"02", @"03"];
	NSMutableArray *expected = [NSMutableArray array];
	for (NSString *name in names) {
		[expected addObject:[NSData dataWithContentsOfFile:[self fixturePathForResource:name ofType:@"png"]]];
	}
	dispatch_group_t group = dispatch_group_create();
	NSArray *results = @[[NSMutableArray array], [NSMutableArray array]];
	for (NSUInteger worker = 0; worker < results.count; ++worker) {
		NSMutableArray *pages = results[worker];
		dispatch_group_async(group, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
			for (NSUInteger i = 0; i < 100; ++i) {
				NSString *name = [names[(i + worker) % names.count] stringByAppendingPathExtension:@"png"];
				[pages addObject:[archive itemForPath:name] ?: NSNull.null];
			}
		});
	}
	dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
	for (NSUInteger worker = 0; worker < results.count; ++worker) {
		NSArray *pages = results[worker];
		XCTAssertEqual(pages.count, 100);
		for (NSUInteger i = 0; i < pages.count; ++i) {
			XCTAssertEqualObjects(pages[i], expected[(i + worker) % names.count]);
		}
	}
}

- (void)testEncryptedArchiveRequiresCorrectPassword
{
	NSString *archivePath = [self fixturePathForResource:@"sample_encrypted" ofType:@"zip"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:archivePath readSubFolder:NO controller:nil];

	XCTAssertEqual([loader mode], COImageLoaderModeArchive);
	XCTAssertTrue([loader crypted]);
	XCTAssertFalse([loader checkPassword], @"no password set yet");

	XCTAssertFalse([loader checkAndSetPassword:@"wrong-password"]);
	XCTAssertTrue([loader checkAndSetPassword:@"testpassword123"]);
	XCTAssertTrue([loader checkPassword]);
	[loader setPassword:nil];
	XCTAssertFalse([loader checkPassword]);
}

#pragma mark - PDF mode

- (void)testDamagedPDFHasNoDisplaySlots
{
	NSString *path = [[self makeTempDirectoryWithSampleImages] stringByAppendingPathComponent:@"damaged.pdf"];
	for (NSData *data in @[NSData.data, [@"%PDF-1.6\ntruncated" dataUsingEncoding:NSUTF8StringEncoding]]) {
		XCTAssertTrue([data writeToFile:path atomically:YES]);
		COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
		XCTAssertEqual(loader.loadState, COImageLoadFailed);
		XCTAssertNotNil(loader.loadError);
		XCTAssertFalse(loader.showsEmptyPlaceholder);
		XCTAssertEqual(loader.itemCount, 0);
		XCTAssertNil([loader itemAtIndex:0]);
	}
}

- (void)testBackgroundPageMeasurementDoesNotMoveTheDisplayedPDFPage
{
	NSString *path = [self fixturePathForResource:@"sample" ofType:@"pdf"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	NSImage *reading = [loader itemAtIndex:2 allowPlaceholder:NO];
	NSPDFImageRep *visible = (NSPDFImageRep *)reading.representations.firstObject;
	XCTAssertEqual(visible.currentPage, 2);
	XCTestExpectation *done = [self expectationWithDescription:@"measuring a neighboring page for a spread"];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		NSImage *neighbor = [loader.requests sourceForItem:loader.pathArray[1] priority:COReadSelected owner:nil].image;
		XCTAssertGreaterThan(neighbor.size.width, 0);
		XCTAssertNotEqual(visible, neighbor.representations.firstObject);
		[done fulfill];
	});
	[self waitForExpectationsWithTimeout:5 handler:nil];
	XCTAssertEqual(visible.currentPage, 2);
}

- (void)testPDFModeListsOnePagePerPage
{
	NSString *pdfPath = [self fixturePathForResource:@"sample" ofType:@"pdf"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:pdfPath readSubFolder:NO controller:nil];

	XCTAssertEqual([loader mode], COImageLoaderModePDF);
	XCTAssertEqual([loader itemCount], 3);
	XCTAssertTrue([[loader itemAtIndex:1 allowPlaceholder:NO] isKindOfClass:COPDFImage.class]);
}

- (void)testBackgroundPDFThumbnailHasIndependentPageAndBitmap
{
	NSString *path = [self fixturePathForResource:@"sample" ofType:@"pdf"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	NSImage *reading = [loader itemAtIndex:1 allowPlaceholder:NO];
	NSPDFImageRep *visible = (NSPDFImageRep *)reading.representations.firstObject;
	XCTAssertEqual(visible.currentPage, 1);
	NSString *first = loader.pathArray.firstObject;
	XCTestExpectation *done = [self expectationWithDescription:@"rendering the first page"];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		NSSize size = NSZeroSize;
		NSImage *thumbnail = [loader thumbnailForItem:first pixels:NSMakeSize(48, 48) originalSize:&size coverPath:NULL];
		XCTAssertGreaterThan(size.width, 0);
		XCTAssertTrue([thumbnail.representations.firstObject isKindOfClass:NSBitmapImageRep.class]);
		XCTAssertLessThanOrEqual(MAX(thumbnail.size.width, thumbnail.size.height), 48);
		[done fulfill];
	});
	[self waitForExpectationsWithTimeout:5 handler:nil];
	XCTAssertEqual(visible.currentPage, 1);
}

#pragma mark - savedSearch mode

- (void)testOverlappingSearchResultsIncludeEachFileOnceAndNeverTreatFoldersAsImages
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSString *folder = [root stringByAppendingPathComponent:@"Album"];
	NSString *child = [folder stringByAppendingPathComponent:@"Folder.PNG"];
	NSString *photo = [child stringByAppendingPathComponent:@"Image.PnG"];
	NSString *book = [folder stringByAppendingPathComponent:@"Book.CbZ"];
	NSString *other = [root stringByAppendingPathComponent:@"Album.PDF"];
	NSFileManager *manager = NSFileManager.defaultManager;
	XCTAssertTrue([manager createDirectoryAtPath:child withIntermediateDirectories:YES attributes:nil error:nil]);
	XCTAssertTrue([manager copyItemAtPath:[self fixturePathForResource:@"01" ofType:@"png"] toPath:photo error:nil]);
	XCTAssertTrue([manager copyItemAtPath:[self fixturePathForResource:@"sample" ofType:@"zip"] toPath:book error:nil]);
	XCTAssertTrue([manager copyItemAtPath:[self fixturePathForResource:@"sample" ofType:@"pdf"] toPath:other error:nil]);
	NSString *path = [root stringByAppendingPathComponent:@"query.SaVeDsEaRcH"];
	for (NSArray *hits in @[@[photo, child, other, folder], @[folder, other, child, photo]]) {
		XCTAssertTrue([hits writeToFile:path atomically:YES]);
		COImageLoader *flat = [[COFixtureSearchLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
		COImageLoader *recursive = [[COFixtureSearchLoader alloc] initWithPath:path readSubFolder:YES controller:nil];
		for (COImageLoader *loader in @[flat, recursive]) {
			XCTAssertEqual(loader.realItemCount, 3);
			XCTAssertTrue(loader.isBookShelf);
			XCTAssertEqualObjects(loader.listedFolders, ([NSSet setWithObjects:folder, child, nil]));
			XCTAssertEqualObjects([NSSet setWithArray:loader.pathArray], ([NSSet setWithObjects:folder, child, other, nil]));
			for (int i = 0; i < loader.itemCount; ++i) XCTAssertTrue([loader isCoverAtIndex:i]);
		}
		XCTAssertTrue(([[hits arrayByAddingObjectsFromArray:@[book, photo, book]] writeToFile:path atomically:YES]));
		COImageLoader *mixed = [[COFixtureSearchLoader alloc] initWithPath:path readSubFolder:YES controller:nil];
		XCTAssertEqual(mixed.realItemCount, 4);
		XCTAssertTrue([mixed.pathArray containsObject:book]);
	}
}

// Use the actual absolute path of this test's directory for the Spotlight scope.
- (NSString *)makeSavedSearchFileScopedToDirectory:(NSString *)directory
{
	NSDictionary *doc = @{
		@"RawQuery": @"kMDItemFSName = '*.png'",
		@"SearchCriteria": @{@"FXScopeArrayOfPaths": @[directory]},
	};
	self.tempDirectoryPath = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
	XCTAssertTrue([[NSFileManager defaultManager] createDirectoryAtPath:self.tempDirectoryPath
										 withIntermediateDirectories:YES attributes:nil error:nil]);
	NSString *path = [self.tempDirectoryPath stringByAppendingPathComponent:@"query.savedSearch"];
	XCTAssertTrue([doc writeToFile:path atomically:YES], @"failed to write .savedSearch fixture");
	return path;
}

- (void)testFinderSavedSearchPreservesScopeAndRejectsContradictions
{
	NSString *path = [self makeSavedSearchFileScopedToDirectory:NSTemporaryDirectory()];
	NSString *scope = self.tempDirectoryPath;
	NSString *query = @"kMDItemFSName = '*.png'";
	NSMutableDictionary *parameters = [@{@"RawQuery":query, @"SearchScopes":@[@[scope.stringByResolvingSymlinksInPath]],
		@"FinderFilesOnly":@NO, @"UserFilesOnly":@YES} mutableCopy];
	NSDictionary *doc = @{@"RawQuery":query, @"RawQueryDict":parameters, @"SearchCriteria":@{@"FXScopeArrayOfPaths":@[scope]}};
	XCTAssertTrue([doc writeToFile:path atomically:YES]);
	COSavedSearch *search = [[COSavedSearch alloc] initWithPath:path error:nil];
	XCTAssertEqualObjects(search.query, query);
	XCTAssertEqualObjects(search.scopes, @[scope]);
	for (NSDictionary *change in @[@{@"SearchScopes":@[@"/"]}, @{@"SearchScopes":@[@"kMDQueryScopeComputer"]},
		@{@"SearchScopes":@[@"kMDQueryScopeMyFiles"]}, @{@"SearchScopes":@[scope, [scope stringByAppendingPathComponent:@"absent"]]},
		@{@"RawQuery":@"kMDItemFSName = '*'"}, @{@"FinderFilesOnly":@YES}, @{@"UserFilesOnly":@NO}]) {
		NSDictionary *original = parameters.copy;
		[parameters addEntriesFromDictionary:change];
		XCTAssertTrue([doc writeToFile:path atomically:YES]);
		NSError *error;
		XCTAssertNil([[COSavedSearch alloc] initWithPath:path error:&error], @"%@", change);
		XCTAssertNotNil(error);
		[parameters setDictionary:original];
	}
	NSString *link = [scope stringByAppendingPathComponent:@"link.savedSearch"];
	XCTAssertTrue([NSFileManager.defaultManager createSymbolicLinkAtPath:link withDestinationPath:path error:nil]);
	XCTAssertFalse(COIsRegularSavedSearch(link));
	XCTAssertNil([[COSavedSearch alloc] initWithPath:link error:nil]);
}

- (void)testDistinctSearchNamesUseTheVisibleSuffixEvenAtTheVolumeRoot
{
	NSString *shorter = @"/Books/1.cbz", *longer = @"/Volumes/Data/Books/1.cbz";
	NSDictionary *names = CODistinctNames(@[shorter, longer, @"/Other/1.cbz", @"/Other/2.cbz"], nil);
	XCTAssertEqualObjects(names[shorter], @"1.cbz — /Books");
	XCTAssertEqualObjects(names[longer], @"1.cbz — Data/Books");
	XCTAssertEqualObjects(names[@"/Other/1.cbz"], @"1.cbz — Other");
	XCTAssertNil(names[@"/Other/2.cbz"]);
}

- (void)testSearchGroupsImagesOnlyThroughReadableParents
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSString *folder = [root stringByAppendingPathComponent:@"Nested"];
	NSString *inside = [folder stringByAppendingPathComponent:@"page.png"];
	NSString *visible = [root stringByAppendingPathComponent:@"01.png"];
	NSFileManager *files = NSFileManager.defaultManager;
	XCTAssertTrue([files createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	XCTAssertTrue([files copyItemAtPath:visible toPath:inside error:nil]);
	NSArray *hits = @[inside, visible, folder, root];
	NSString *path = [root stringByAppendingPathComponent:@"Unread.savedSearch"];
	XCTAssertEqual(chmod(folder.fileSystemRepresentation, 0111), 0);
	@try {
		XCTSkipIf(access(folder.fileSystemRepresentation, R_OK) == 0, @"Process bypasses directory permissions");
		COSearchResults *results = [[COSearchResults alloc] initWithPath:path matches:hits operation:nil];
		XCTAssertEqualObjects(results.inaccessiblePath, folder);
		XCTAssertEqualObjects(results.folders, [NSSet setWithObject:root]);
		XCTAssertEqualObjects([NSSet setWithArray:results.paths], ([NSSet setWithObjects:root, inside, nil]));
	} @finally {
		XCTAssertEqual(chmod(folder.fileSystemRepresentation, 0700), 0);
	}
	COSearchResults *readable = [[COSearchResults alloc] initWithPath:path matches:hits operation:nil];
	XCTAssertNil(readable.inaccessiblePath);
	XCTAssertEqualObjects([NSSet setWithArray:readable.paths], ([NSSet setWithObjects:root, folder, nil]));
}

- (void)testSearchAcceptsOnlyReadableDirectoriesAcrossAllScopes
{
	NSString *path = [self makeSavedSearchFileScopedToDirectory:NSTemporaryDirectory()];
	NSString *root = self.tempDirectoryPath;
	NSString *other = [root stringByAppendingPathComponent:@"Books"];
	NSFileManager *files = NSFileManager.defaultManager;
	XCTAssertTrue([files createDirectoryAtPath:other withIntermediateDirectories:NO attributes:nil error:nil]);
	NSMutableDictionary *criteria = [@{@"FXScopeArrayOfPaths":@[root, other]} mutableCopy];
	NSDictionary *doc = @{@"RawQuery":@"kMDItemFSName = '*.png'", @"SearchCriteria":criteria,
		@"RawQueryDict":@{@"SearchScopes":@[@[other, root]]}};
	XCTAssertTrue([doc writeToFile:path atomically:YES]);
	COSavedSearch *search = [[COSavedSearch alloc] initWithPath:path error:nil];
	XCTAssertEqualObjects(search.scopes, (@[root, other]));
	for (NSString *invalid in @[path, [root stringByAppendingPathComponent:@"Unplugged"]]) {
		criteria[@"FXScopeArrayOfPaths"] = @[root, invalid];
		XCTAssertTrue([doc writeToFile:path atomically:YES]);
		NSError *error = nil;
		XCTAssertNil([[COSavedSearch alloc] initWithPath:path error:&error]);
		XCTAssertEqual(error.code, NSFileReadNoSuchFileError);
		XCTAssertEqualObjects(error.userInfo[NSFilePathErrorKey], invalid);
	}
}

- (void)testSavedSearchExtensionOnADirectoryKeepsTheDirectory
{
	NSString *root = [self makeTempDirectoryWithSampleImages];
	NSString *folder = [root stringByAppendingPathComponent:@"Photos.savedSearch"];
	NSString *photo = [folder stringByAppendingPathComponent:@"Inside.png"];
	NSFileManager *files = NSFileManager.defaultManager;
	XCTAssertTrue([files createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	XCTAssertTrue([files copyItemAtPath:[root stringByAppendingPathComponent:@"01.png"] toPath:photo error:nil]);
	XCTAssertFalse(COIsRegularSavedSearch(folder));
	XCTAssertEqualObjects(COBookDisplayName(folder), @"Photos.savedSearch");
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:folder readSubFolder:NO controller:nil];
	XCTAssertEqual(loader.mode, COImageLoaderModeDirectory);
	XCTAssertNil(loader.searchResults);
	XCTAssertEqualObjects(loader.pathArray, @[photo]);
}

- (void)testFinderSavedSearchFilesMatchIndexedSamples
{
	NSString *root = NSProcessInfo.processInfo.environment[@"COOVIEWER_FINDER_SEARCHES"];
	XCTSkipUnless(root.length, @"Set COOVIEWER_FINDER_SEARCHES to a directory with Finder samples");
	for (NSString *name in @[@"TestMac", @"TestBooks"]) {
		NSString *path = [root stringByAppendingFormat:@"/Saved/%@.savedSearch", name];
		NSError *error;
		COSavedSearch *search = [[COSavedSearch alloc] initWithPath:path error:&error];
		XCTAssertNotNil(search, @"%@", error);
		NSArray *hits = [search matchesForOperation:nil error:&error];
		NSMutableSet *expected = [NSMutableSet set];
		NSArray *folders = [name isEqual:@"TestMac"] ? @[@"Books", @"Other"] : @[@"Books"];
		for (NSString *folder in folders) {
			NSString *directory = [root stringByAppendingPathComponent:folder];
			for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:nil])
				if ([file hasPrefix:root.lastPathComponent]) [expected addObject:[directory stringByAppendingPathComponent:file]];
		}
		XCTAssertEqual(expected.count, [name isEqual:@"TestMac"] ? 8 : 5);
		XCTAssertEqualObjects([NSSet setWithArray:hits], expected, @"%@", error);
		COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
		XCTAssertEqualObjects([NSSet setWithArray:loader.pathArray], expected, @"%@", loader.loadError);
	}
}

// Keep the Finder-authored scopes and flags. Constrain all variants to the
// unique fixture name so even a computer-wide search reads only the samples.
- (void)testFinderScopesWithTagsTypesDatesAndCompoundConditions
{
	NSString *root = NSProcessInfo.processInfo.environment[@"COOVIEWER_FINDER_SEARCHES"];
	XCTSkipUnless(root.length, @"Set COOVIEWER_FINDER_SEARCHES to the indexed samples in docs/viewer-input.md");
	NSString *path = [self makeSavedSearchFileScopedToDirectory:root];
	NSString *tag = [NSString stringWithFormat:@"kMDItemUserTags == 'Test-%@'cd", [root.lastPathComponent componentsSeparatedByString:@"-"].lastObject];
	NSString *images = @"kMDItemContentTypeTree == 'public.image'";
	NSString *recent = @"kMDItemFSContentChangeDate >= $time.today(-7)";
	NSDictionary *cases = @{tag:@[@"02.png"], images:@[@"01.png", @"02.png", @"03.png"],
		recent:@[@"01.png", @"02.png", @"4.zip", @"5.pdf"],
		[NSString stringWithFormat:@"%@ && %@", images, recent]:@[@"01.png", @"02.png"]};
	for (NSString *name in @[@"TestMac", @"TestBooks"]) {
		NSURL *url = [NSURL fileURLWithPath:[root stringByAppendingFormat:@"/Saved/%@.savedSearch", name]];
		NSMutableDictionary *doc = [[NSDictionary dictionaryWithContentsOfURL:url error:nil] mutableCopy];
		NSMutableDictionary *raw = [doc[@"RawQueryDict"] mutableCopy];
		doc[@"RawQueryDict"] = raw;
		NSString *base = doc[@"RawQuery"];
		XCTAssertTrue([base containsString:root.lastPathComponent]);
		if (![base containsString:root.lastPathComponent]) return;
		for (NSString *condition in cases) {
			doc[@"RawQuery"] = raw[@"RawQuery"] = [NSString stringWithFormat:@"(%@) && (%@)", base, condition];
			XCTAssertTrue([doc writeToFile:path atomically:YES]);
			NSMutableSet *expected = [NSMutableSet set];
			for (NSString *suffix in cases[condition]) {
				NSString *leaf = [root.lastPathComponent stringByAppendingFormat:@"-%@", suffix];
				[expected addObject:[root stringByAppendingFormat:@"/Books/%@", leaf]];
				if ([name isEqual:@"TestMac"] && [suffix hasSuffix:@".png"])
					[expected addObject:[root stringByAppendingFormat:@"/Other/%@", leaf]];
			}
			COImageLoader *listing = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
			XCTAssertEqualObjects([NSSet setWithArray:listing.pathArray], expected, @"%@ %@ %@", name, condition, listing.loadError);
		}
	}
}

- (void)testMalformedSavedSearchFailsWithoutQueryingAnUnintendedScope
{
	NSString *path = [self makeSavedSearchFileScopedToDirectory:NSTemporaryDirectory()];
	NSDictionary *valid = [NSDictionary dictionaryWithContentsOfURL:[NSURL fileURLWithPath:path] error:nil];
	for (NSDictionary *invalid in @[
		@{@"RawQuery":@""}, @{@"RawQuery":@"(("}, @{@"RawQuery":@1},
		@{@"SearchCriteria":@[]}, @{@"SearchCriteria":@{@"FXScopeArrayOfPaths":@[]}},
		@{@"SearchCriteria":@{@"FXScopeArrayOfPaths":@[@1]}},
		@{@"SearchCriteria":@{@"FXScopeArrayOfPaths":@[@"relative"]}}
	]) {
		NSMutableDictionary *doc = [valid mutableCopy];
		[doc addEntriesFromDictionary:invalid];
		XCTAssertTrue([doc writeToFile:path atomically:YES]);
		COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
		XCTAssertEqual(loader.loadState, COImageLoadFailed, @"%@", invalid);
		XCTAssertEqual(loader.loadError.code, NSFileReadCorruptFileError);
		XCTAssertEqual(loader.itemCount, 0);
		XCTAssertFalse(loader.showsEmptyPlaceholder);
	}
}

// Cloud checkouts and temporary directories may be excluded from Spotlight.
// An indexed copy must contain the same three fixtures as the checkout.
- (void)testSavedSearchModeFindsScopedResults
{
	NSString *directory = [[@(__FILE__) stringByDeletingLastPathComponent]
						   stringByAppendingPathComponent:@"Fixtures/Directory"];
	if (![[NSFileManager defaultManager] fileExistsAtPath:directory]) {
		directory = [[self fixturePathForResource:@"01" ofType:@"png"] stringByDeletingLastPathComponent];
	}
	NSString *indexed = NSProcessInfo.processInfo.environment[@"COOVIEWER_SPOTLIGHT_FIXTURES"];
	if (indexed.length) {
		XCTAssertTrue(indexed.isAbsolutePath);
		for (NSString *name in @[@"01.png", @"02.png", @"03.png"]) {
			NSData *expected = [NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:name]];
			XCTAssertNotNil(expected);
			XCTAssertEqualObjects([NSData dataWithContentsOfFile:[indexed stringByAppendingPathComponent:name]], expected);
		}
		directory = indexed;
	}

	// Check the index independently so a loader regression cannot cause a skip.
	MDQueryRef query = MDQueryCreate(NULL, CFSTR("kMDItemFSName = '*.png'"), NULL, NULL);
	XCTAssertNotEqual(query, NULL);
	if (!query) return;
	MDQuerySetSearchScope(query, (__bridge CFArrayRef)@[directory], 0);
	BOOL executed = MDQueryExecute(query, kMDQuerySynchronous);
	CFIndex count = MDQueryGetResultCount(query);
	CFRelease(query);
	XCTAssertTrue(executed);
	if (!executed) return;
	XCTSkipIf(count < 3, @"Spotlight indexed only %ld of 3 PNG fixtures in %@", (long)count, directory);

	NSString *savedSearchPath = [self makeSavedSearchFileScopedToDirectory:directory];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:savedSearchPath readSubFolder:NO controller:nil];
	XCTAssertEqual([loader mode], COImageLoaderModeSavedSearch);
	XCTAssertEqual([loader itemCount], 3);
	NSMutableSet *paths = [NSMutableSet set];
	for (int i = 0; i < [loader itemCount]; i++) {
		[paths addObject:[loader itemPathAtIndex:i]];
	}
	NSSet *expected = [NSSet setWithArray:[directory stringsByAppendingPaths:@[@"01.png", @"02.png", @"03.png"]]];
	XCTAssertEqualObjects(paths, expected);
}

@end
