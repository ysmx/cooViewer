#import <XCTest/XCTest.h>
#import "COReadingNavigation.h"

@interface ReadingNavigationTests : XCTestCase
@end

@implementation ReadingNavigationTests

- (void)testOnlyOpeningOrNamingAnEmptyDirectoryFallsBackToItsItems
{
	NSFileManager *files = NSFileManager.defaultManager;
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
	XCTAssertTrue([files createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:nil]);
	COImageLoader *empty = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil folderContent:COFolderPages];
	NSOperation *cancel = [NSBlockOperation new];
	[cancel cancel];
	COImageLoader *cancelled = [[COImageLoader alloc] initForParentPreview:path operation:cancel];
	XCTAssertTrue([files removeItemAtPath:path error:nil]);
	COImageLoader *missing = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil folderContent:COFolderPages];
	XCTAssertEqual(empty.loadState, COImageLoadEmpty);
	XCTAssertEqual(cancelled.loadState, COImageLoadCancelled);
	XCTAssertEqual(missing.loadState, COImageLoadFailed);
	for (COOpenPurpose purpose = COOpenNew; purpose <= COOpenRestore; ++purpose) {
		COOpenIntent *read = [COOpenIntent open:purpose content:COFolderPages recursive:NO grid:NO];
		XCTAssertEqual([read shouldListEmptyFolder:empty], purpose == COOpenNew || purpose == COOpenNamedSibling);
		XCTAssertFalse([read shouldListEmptyFolder:cancelled]);
		XCTAssertFalse([read shouldListEmptyFolder:missing]);
		COOpenIntent *selected = [COOpenIntent open:purpose content:COFolderPagesFromImage recursive:NO grid:NO];
		XCTAssertFalse([selected shouldListEmptyFolder:empty]);
	}
}

- (void)testEveryRangeAdvancesPastTheItemsItConsumedAndOnlyAppliesLoopAtAnEdge
{
	// Includes both partial grids and 5 x 3 grids of paired pages.
	for (int count = 0; count <= 32; count++) {
		for (int first = 0; first < MAX(count, 1); first++) {
			for (int end = first + (count > 0); end <= count; end++) {
				NSRange range = NSMakeRange(first, end - first);
				for (int direction = -1; direction <= 1; direction += 2) {
					BOOL forward = direction > 0;
					BOOL edge = forward ? end == count : first == 0;
					for (int loop = COLoopWithinBook; loop <= COLoopStop; loop++) {
						COReadingStep step = COStepFromRange(range, count, forward, loop);
						if (step.kind != COStay) XCTAssertEqual(step.forward, forward);
						if (!edge) {
							XCTAssertEqual(step.kind, COMoveWithin);
							XCTAssertEqual(step.index, forward ? end : first - 1);
						} else if (loop == COLoopStop || (loop == COLoopWithinBook && range.length == count)) {
							XCTAssertEqual(step.kind, COStay);
						} else if (loop == COLoopWithinBook) {
							XCTAssertEqual(step.kind, COMoveWithin);
							XCTAssertEqual(step.index, forward ? 0 : count - 1);
						} else {
							XCTAssertEqual(step.kind, COMoveToSibling);
							XCTAssertEqual(step.start, loop == COLoopSiblingFirstPage ? COSiblingFirstPage :
								forward ? COSiblingResume : COSiblingLastPage);
						}
					}
				}
			}
		}
	}
}

- (void)testIncompleteOrStaleRangesCannotBeMistakenForAnEdge
{
	for (NSValue *value in @[[NSValue valueWithRange:NSMakeRange(0, 0)],
							 [NSValue valueWithRange:NSMakeRange(6, 1)],
							 [NSValue valueWithRange:NSMakeRange(5, NSUIntegerMax)],
							 [NSValue valueWithRange:NSMakeRange(NSNotFound, 0)]]) {
		XCTAssertEqual(COStepFromRange(value.rangeValue, 6, YES, COLoopSiblingFirstPage).kind, COStay);
		XCTAssertEqual(COStepFromRange(value.rangeValue, 6, NO, COLoopContinueReading).kind, COStay);
	}
}

- (void)testSingleRemainingCandidateMayBeOpenedOnlyWhenItIsNotTheCurrentBook
{
	for (NSString *current in @[@"A", @"Empty"]) {
		COSiblingOrder *order = [[COSiblingOrder alloc] initWithPaths:@[@"A"] currentPath:current];
		for (NSNumber *action in @[@(COViewerNextFolder), @(COViewerPreviousFolder), @(COViewerFirstFolder), @(COViewerLastFolder)])
			XCTAssertEqual([order indexForAction:action.integerValue], [current isEqual:@"A"] ? NSNotFound : 0);
	}
}

- (void)testRejectedCandidatesUseTheOriginalOrderOnceAndNeverReopenTheSource
{
	COSiblingOrder *order = [[COSiblingOrder alloc] initWithPaths:@[@"C", @"B", @"A"] currentPath:@"B"];
	COSiblingOrder *updated = [[COSiblingOrder alloc] initWithPaths:@[@"D", @"C", @"B", @"A"] currentPath:@"B"];
	for (NSNumber *forward in @[@YES, @NO]) {
		COOpenIntent *read = [COOpenIntent open:COOpenSequential content:COFolderPages recursive:YES grid:NO];
		COSiblingMove *move = [[COSiblingMove alloc] initFrom:nil surface:COInputReader intent:read
			action:forward.boolValue ? COViewerNextFolder : COViewerPreviousFolder
			start:COSiblingFirstPage crossing:YES scrollToEnd:NO];
		XCTAssertEqualObjects([move takeNextCandidateInOrder:order], forward.boolValue ? @"A" : @"C");
		XCTAssertEqualObjects([move takeNextCandidateInOrder:updated], forward.boolValue ? @"C" : @"A");
		XCTAssertEqual(move.intent, read);
		XCTAssertNil([move takeNextCandidateInOrder:updated]);
	}
}

@end
