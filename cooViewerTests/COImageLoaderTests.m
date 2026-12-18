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

- (void)testPreviousFolderUsesThePageImmediatelyBeforeTheCurrentPage
{
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:[self makeTempDirectoryWithSampleImages]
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

#pragma mark - Archive mode

- (void)testArchiveModeListsAllThreeImages
{
	NSString *archivePath = [self fixturePathForResource:@"sample" ofType:@"zip"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:archivePath readSubFolder:NO controller:nil];

	XCTAssertEqual([loader mode], COImageLoaderModeArchive, @"archive extension was not recognized - see #38's note on CFBundleDocumentTypes/mainBundle in Logic Test Bundles");
	XCTAssertEqual([loader itemCount], 3);
	XCTAssertFalse([loader crypted]);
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
