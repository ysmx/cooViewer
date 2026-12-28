#import <XCTest/XCTest.h>
#import "COSmartQuery.h"

@interface COSmartQueryTests : XCTestCase
@property (nonatomic, copy) NSString *root;
@end

@implementation COSmartQueryTests

- (void)setUp
{
	[super setUp];
	self.root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:self.root
		withIntermediateDirectories:YES attributes:nil error:nil]);
}

- (void)tearDown
{
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.root error:nil]);
	[super tearDown];
}

- (COSmartQuery *)query:(NSString *)text
{
	return [[COSmartQuery alloc] initWithString:text];
}

- (void)testGrammar
{
	COSmartQuery *query = [self query:@"海辺　a ．ＪＰＧ .png -下書き -\"確認 用\""];
	XCTAssertTrue([query matchesPage:@"下書き/海辺Ａ.JPG" inBook:nil]);
	XCTAssertTrue([query matchesPage:@"海辺A.png" inBook:nil]);
	XCTAssertFalse([query matchesPage:@"海辺.png" inBook:nil]);
	XCTAssertFalse([query matchesPage:@"海辺A下書き.jpg" inBook:nil]);
	XCTAssertFalse([query matchesPage:@"海辺A確認 用.png" inBook:nil]);
	XCTAssertFalse([query matchesPage:@"海辺A.jpeg" inBook:nil]);
	XCTAssertTrue([[self query:@"ガ"] matchesPage:@"ｶﾞ.jpg" inBook:nil]);
	XCTAssertTrue([[self query:@"ガ"] matchesPage:@"カ\u3099.jpg" inBook:nil]);
	XCTAssertTrue([[self query:@"\"-犬\" \".jpg\""] matchesPage:@"-犬.jpg.png" inBook:nil]);
	XCTAssertTrue([[self query:@". -"] matchesPage:@"猫.png" inBook:nil]);
	XCTAssertFalse([[self query:@".*"] matchesPage:@"海.png" inBook:nil]);
	XCTAssertFalse([[self query:@".png -.png"] matchesPage:@"海.png" inBook:nil]);
}

- (void)testFormatsAndPageNames
{
	COSmartQuery *query = [self query:@"海 .zip .png"];
	XCTAssertTrue([query matchesPage:@"海.png" inBook:@"旅行.ZIP"]);
	XCTAssertFalse([query matchesPage:@"山.png" inBook:@"海.zip"]);
	XCTAssertFalse([query matchesPage:@"海.jpg" inBook:@"旅行.zip"]);
	XCTAssertFalse([query matchesPage:@"海.png" inBook:@"旅行.rar"]);
	XCTAssertFalse([query matchesPage:@"海.png" inBook:nil]);
	XCTAssertTrue([[self query:@".zip"] matchesPage:@"山.jpg" inBook:@"海.zip"]);
	XCTAssertFalse([[self query:@"-旅行"] allowsDescentInto:@"旅行.zip"]);
	XCTAssertTrue([[self query:@"-旅行"] matchesPage:@"海.png" inBook:@"旅行.zip"]);
	XCTAssertFalse([[self query:@"-.zip"] allowsDescentInto:@"旅行.zip"]);
	XCTAssertFalse([query allowsDescentInto:@"旅行.rar"]);
	XCTAssertTrue([query allowsDescentInto:@"旅行.zip"]);
}

- (void)testPDFUsesDocumentTitle
{
	COSmartQuery *query = [self query:@"海 .pdf .png"];
	XCTAssertTrue([query matchesPage:@"12.pdf" inBook:@"海.pdf"]);
	XCTAssertFalse([query matchesPage:@"海.pdf" inBook:@"山.pdf"]);
	XCTAssertTrue([query matchesPage:@"海.png" inBook:nil]);
	XCTAssertTrue([query matchesPage:@"旅行.zip/海.pdf/1.pdf" inBook:@"旅行.zip"]);
	XCTAssertFalse([[self query:@".png"] matchesPage:@"1.pdf" inBook:@"海.pdf"]);
}

- (void)testProgressCountsVisitedEntriesAndStopsOnCancellation
{
	for (int i = 0; i < 8; ++i) {
		NSString *name = [NSString stringWithFormat:@"%d.png", i];
		XCTAssertTrue([NSFileManager.defaultManager createFileAtPath:[self.root stringByAppendingPathComponent:name]
			contents:nil attributes:nil]);
	}
	NSOperation *operation = [NSBlockOperation new];
	COSmartQuery *query = [self query:@"absent"];
	__block NSInteger count = 0;
	query.didInspectItem = ^{
		if (++count == 4) [operation cancel];
	};
	XCTAssertEqual([query matchPath:self.root operation:operation], -1);
	XCTAssertEqual(count, 4);
	query.didInspectItem = nil;
	XCTAssertEqual([query matchPath:self.root operation:nil], 0);
	XCTAssertEqual(count, 4);
}

- (void)testDirectoryBoundariesAndCancellation
{
	NSFileManager *manager = NSFileManager.defaultManager;
	NSString *folder = [self.root stringByAppendingPathComponent:@"旅行.zip"];
	XCTAssertTrue([manager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	NSString *page = [folder stringByAppendingPathComponent:@"海.png"];
	XCTAssertTrue([manager createFileAtPath:page contents:nil attributes:nil]);
	XCTAssertTrue([manager createSymbolicLinkAtPath:[folder stringByAppendingPathComponent:@"loop"]
		withDestinationPath:self.root error:nil]);
	XCTAssertEqual([[self query:@"旅行"] matchPath:folder operation:nil], 1);
	XCTAssertEqual([[self query:@"海 .png"] matchPath:self.root operation:nil], 2);
	XCTAssertEqual([[self query:@"海 -旅行"] matchPath:self.root operation:nil], 0);
	XCTAssertEqual([[self query:@"海 -旅行"] matchPath:page operation:nil], 1);
	XCTAssertEqual([[self query:@".zip"] matchPath:folder operation:nil], 0);
	XCTAssertTrue([[self query:@"-.zip"] allowsDescentInto:folder]);
	NSOperation *op = [NSBlockOperation blockOperationWithBlock:^{}];
	[op cancel];
	XCTAssertEqual([[self query:@"海"] matchPath:self.root operation:op], -1);
}

- (void)testArchiveMetadata
{
	NSString *zip = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"zip"];
	XCTAssertNotNil(zip);
	XCTAssertEqual([[self query:@"sample .zip"] matchPath:zip operation:nil], 1);
	XCTAssertEqual([[self query:@"sample .zip .png"] matchPath:zip operation:nil], 0);
	XCTAssertEqual([[self query:@"02 .zip .png"] matchPath:zip operation:nil], 2);
	XCTAssertEqual([[self query:@".zip .jpg"] matchPath:zip operation:nil], 0);
	XCTAssertEqual([[self query:@"02 -.zip"] matchPath:zip operation:nil], 0);
}

- (void)testVisibleEncryptedNamesAndUnknownNestedContents
{
	NSString *encrypted = [[NSBundle bundleForClass:self.class] pathForResource:@"sample_encrypted" ofType:@"zip"];
	XCTAssertNotNil(encrypted);
	XCTAssertEqual([[self query:@"02 .png"] matchPath:encrypted operation:nil], 2);
	NSString *outer = [self.root stringByAppendingPathComponent:@"outer.zip"];
	NSTask *task = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/tar"]
		arguments:@[@"--format=zip", @"-cf", outer, @"-C", encrypted.stringByDeletingLastPathComponent,
			encrypted.lastPathComponent] error:nil terminationHandler:nil];
	[task waitUntilExit];
	XCTAssertNotNil(task);
	XCTAssertEqual(task.terminationStatus, 0);
	XCTAssertEqual([[self query:@"02 .png"] matchPath:outer operation:nil], -1);
	XCTAssertEqual([[self query:@"outer"] matchPath:outer operation:nil], 1);
}

- (void)testUnknownBranchDoesNotHideEvidence
{
	NSString *broken = [self.root stringByAppendingPathComponent:@"broken.zip"];
	XCTAssertTrue([NSFileManager.defaultManager createFileAtPath:broken contents:nil attributes:nil]);
	XCTAssertEqual([[self query:@"broken"] matchPath:broken operation:nil], 1);
	XCTAssertEqual([[self query:@".png"] matchPath:self.root operation:nil], -1);
	XCTAssertEqual([[self query:@".png -broken"] matchPath:self.root operation:nil], 0);
	XCTAssertTrue([NSFileManager.defaultManager createFileAtPath:[self.root stringByAppendingPathComponent:@"海.png"]
		contents:nil attributes:nil]);
	XCTAssertEqual([[self query:@".png"] matchPath:self.root operation:nil], 2);
}

@end
