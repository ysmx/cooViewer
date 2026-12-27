#import <XCTest/XCTest.h>
#import "COReadingNavigation.h"

@interface ReadingNavigationTests : XCTestCase
@end

@implementation ReadingNavigationTests

- (void)testAutomaticSinglePageRequiresWidthAboveNormalizedThreshold
{
	for (int scale = 1; scale <= 2; ++scale) {
		XCTAssertTrue(COCanPair(NSMakeSize(739 * scale, 1000 * scale), 1, NO, nil, 740));
		XCTAssertTrue(COCanPair(NSMakeSize(740 * scale, 1000 * scale), 1, NO, nil, 740));
		XCTAssertFalse(COCanPair(NSMakeSize(741 * scale, 1000 * scale), 1, NO, nil, 740));
	}
}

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
		COOpenIntent *grid = [COOpenIntent open:purpose content:COFolderPages recursive:NO grid:YES];
		XCTAssertEqual([grid shouldListEmptyFolder:empty], purpose == COOpenNew);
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

- (NSArray *)candidates:(COSiblingOrder *)order action:(COSiblingAction)action
{
	return [self candidates:order action:action crossing:YES];
}

- (NSArray *)candidates:(COSiblingOrder *)order action:(COSiblingAction)action crossing:(BOOL)crossing
{
	COSiblingMove *move = [[COSiblingMove alloc] initFrom:nil surface:COInputThumbnails intent:nil
		action:action start:COSiblingFirstPage crossing:crossing scrollToEnd:NO];
	NSMutableArray *result = [NSMutableArray array];
	NSString *path;
	while ((path = [move takeNextCandidateInOrder:order]) && result.count < 12) [result addObject:path];
	XCTAssertNil(path);
	if (!crossing) XCTAssertEqual([order canMove:action], result.count > 0);
	return result;
}

- (void)testChaptersExhaustTheirDirectionBeforeTryingOtherVolumes
{
	COSiblingOrder *series = [[COSiblingOrder alloc] initWithPaths:@[@"01", @"02", @"03"] currentPath:@"02"];
	COSiblingOrder *chapters = [[COSiblingOrder alloc] initWithPaths:@[@"A", @"B", @"C"] currentPath:@"B" outer:series images:nil];
	COSiblingOrder *leaf = [[COSiblingOrder alloc] initWithPaths:@[@"X"] currentPath:@"X" outer:chapters images:nil];
	XCTAssertEqualObjects([self candidates:leaf action:COViewerNextFolder], (@[@"C", @"03", @"01"]));
	XCTAssertEqualObjects([self candidates:leaf action:COViewerPreviousFolder], (@[@"A", @"01", @"03"]));
	COSiblingOrder *last = [[COSiblingOrder alloc] initWithPaths:@[@"A", @"B"] currentPath:@"B" outer:series images:nil];
	XCTAssertEqualObjects([self candidates:last action:COViewerNextFolder], (@[@"03", @"01"]));
	XCTAssertEqualObjects([self candidates:last action:COViewerPreviousFolder], (@[@"A", @"01", @"03"]));
}

- (void)testVerticalMovesStayOnTheirLevelAndFollowTheMenu
{
	COSiblingOrder *series = [[COSiblingOrder alloc] initWithPaths:@[@"/01", @"/02"] currentPath:@"/01"];
	NSArray *images = @[@"/01/C/1.jpg", @"/01/B/1.jpg", @"/01/A/1.jpg"];
	COSiblingOrder *last = [[COSiblingOrder alloc] initWithPaths:@[@"/01/A", @"/01/B", @"/01/C"] currentPath:@"/01/C" outer:series images:images];
	XCTAssertEqualObjects([self candidates:last action:COViewerNextFolder crossing:NO], (@[@"/01/A", @"/01/B"]));
	XCTAssertEqualObjects([self candidates:last action:COViewerPreviousFolder crossing:NO], (@[@"/01/B", @"/01/A"]));
	XCTAssertEqualObjects([self candidates:last action:COViewerFirstFolder crossing:NO], (@[@"/01/A", @"/01/B"]));
	XCTAssertEqualObjects([self candidates:last action:COViewerLastFolder crossing:NO], (@[]));
	COSiblingOrder *only = [[COSiblingOrder alloc] initWithPaths:@[@"/01/A"] currentPath:@"/01/A" outer:series images:nil];
	XCTAssertEqualObjects([self candidates:only action:COViewerNextFolder crossing:NO], (@[]));
	XCTAssertEqualObjects([self candidates:only action:COViewerNextFolder], (@[@"/02"]));
}

- (void)testOnlyVolumeWrapsChaptersButDoesNotReopenAnOnlyChild
{
	COSiblingOrder *series = [[COSiblingOrder alloc] initWithPaths:@[@"01"] currentPath:@"01"];
	COSiblingOrder *single = [[COSiblingOrder alloc] initWithPaths:@[@"A"] currentPath:@"A" outer:series images:nil];
	XCTAssertEqualObjects([self candidates:single action:COViewerPreviousFolder], (@[]));
	XCTAssertEqualObjects([self candidates:single action:COViewerNextFolder], (@[]));
	COSiblingOrder *last = [[COSiblingOrder alloc] initWithPaths:@[@"B", @"C", @"D"] currentPath:@"D" outer:single images:nil];
	XCTAssertEqualObjects([self candidates:last action:COViewerNextFolder], (@[@"B", @"C"]));
	XCTAssertEqualObjects([self candidates:last action:COViewerPreviousFolder], (@[@"C", @"B"]));
}

- (void)testChapterOrderFollowsFirstImageOccurrenceWithoutMovingArchiveSlotsOrMenuItems
{
	COSiblingOrder *series = [[COSiblingOrder alloc] initWithPaths:@[@"/01", @"/02"] currentPath:@"/01"];
	NSArray *menu = @[@"/01/A", @"/01/B.zip", @"/01/C", @"/01/D"];
	NSArray *images = @[@"/01/C/1.jpg", @"/01/D/nested/1.jpg", @"/01/C/2.jpg", @"/01/A/1.jpg"];
	COSiblingOrder *chapters = [[COSiblingOrder alloc] initWithPaths:menu currentPath:@"/01/C" outer:series images:images];
	XCTAssertEqualObjects(chapters.paths, menu);
	XCTAssertEqual(chapters.current, 2U);
	XCTAssertEqualObjects([self candidates:chapters action:COViewerNextFolder], (@[@"/01/B.zip", @"/01/D", @"/01/A", @"/02"]));
	XCTAssertEqualObjects([self candidates:chapters action:COViewerPreviousFolder], (@[@"/02"]));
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
