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
#import "COImageLoader.h"
#import "XADWrapper.h"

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
	COImageLoader *flat = [[COImageLoader alloc] initForPhotosInDirectory:root readSubFolder:YES controller:nil];
	XCTAssertTrue(flat.isPhotoSequence);
	XCTAssertFalse(flat.supportsSpreads);
	XCTAssertEqual(flat.itemCount, 6);
	XCTAssertFalse([flat.pathArray containsObject:child.stringByDeletingLastPathComponent]);
	XCTAssertTrue([flat.pathArray containsObject:[child stringByAppendingPathComponent:@"2.png"]]);
}

- (void)testPreviousFolderUsesThePageImmediatelyBeforeTheCurrentPage
{
	COImageLoader *loader = [[COImageLoader alloc] initForPhotosInDirectory:[self makeTempDirectoryWithSampleImages]
												 readSubFolder:YES controller:nil];
	[loader.pathArray setArray:@[@"A/1.png", @"A/2.png", @"B/3.png", @"C/4.png", @"C/5.png"]];
	XCTAssertEqual([loader prevFolder:1], 3);
	XCTAssertEqual([loader prevFolder:2], 0);
	XCTAssertEqual([loader prevFolder:3], 0);
	XCTAssertEqual([loader prevFolder:4], 2);
	XCTAssertEqual([loader prevFolder:5], 3);
	[loader.pathArray setArray:@[@"A/1.png", @"B/2.png"]];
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

- (void)testArchiveModeListsAllThreeImages
{
	NSString *archivePath = [self fixturePathForResource:@"sample" ofType:@"zip"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:archivePath readSubFolder:NO controller:nil];

	XCTAssertEqual([loader mode], COImageLoaderModeArchive, @"archive extension was not recognized - see #38's note on CFBundleDocumentTypes/mainBundle in Logic Test Bundles");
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

// A .savedSearch file's scope only makes sense as an absolute path fixed at
// test-run time, so it's synthesized here rather than checked in as a static
// fixture - the loader reads RawQuery/SearchCriteria.FXScopeArrayOfPaths
// straight out of the plist and hands them to MDQueryCreate/
// MDQuerySetSearchScope (see -[COImageLoader content:]'s savedSearch branch).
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

// Search the checked-in images. Temporary copies may never enter the Spotlight index.
- (void)testSavedSearchModeFindsScopedResults
{
	NSString *directory = [[@(__FILE__) stringByDeletingLastPathComponent]
						   stringByAppendingPathComponent:@"Fixtures/Directory"];
	if (![[NSFileManager defaultManager] fileExistsAtPath:directory]) {
		directory = [[self fixturePathForResource:@"01" ofType:@"png"] stringByDeletingLastPathComponent];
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
