//
//  ControllerMenuActionTests.m
//  cooViewerTests
//
//  Exercises Controller's co_performMenuActionInMenu:parentTitle:itemTitle:
//  against a standalone menu tree (not NSApp.mainMenu), so the enable-check
//  and lookup logic shared by the key/mouse action switches (#28) can be
//  verified without depending on real application menu state.
//

#import <XCTest/XCTest.h>
#import "Controller.h"

@interface ControllerMenuActionTracker : NSObject
@property (nonatomic) BOOL called;
- (void)trigger:(id)sender;
@end

@implementation ControllerMenuActionTracker
- (void)trigger:(id)sender { self.called = YES; }
@end

@interface Controller (OpenCompletionTesting)
- (void)openPageLoadDidFinish:(NSDictionary *)info;
@end

@interface ControlledBookViewer : Controller
@end
@implementation ControlledBookViewer
- (void)openPageLoadThread:(NSDictionary *)info {} // Completions are driven by the test.
@end

@interface RemoteEventRecorder : NSObject
@property NSUInteger events;
@property BOOL blocked;
@end
@implementation RemoteEventRecorder
- (BOOL)shouldReceiveRemoteInput { return !self.blocked; }
- (void)remoteButton:(RemoteControlEventIdentifier)button pressedDown:(BOOL)down clickCount:(unsigned int)count
{
	self.events++;
}
@end

@interface ControllerMenuActionTests : XCTestCase
@end

@implementation ControllerMenuActionTests

- (void)testRemoteHoldDuringModalKeyRegistration
{
	RemoteEventRecorder *recorder = [RemoteEventRecorder new];
	MultiClickRemoteBehavior *remote = [MultiClickRemoteBehavior new];
	[remote setDelegate:recorder];
	[remote setSimulateHoldEvent:YES];
	[remote sendRemoteButtonEvent:kRemoteButtonPlus pressedDown:YES remoteControl:nil];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1];
	while (!recorder.events && deadline.timeIntervalSinceNow > 0) {
		[[NSRunLoop currentRunLoop] runMode:NSModalPanelRunLoopMode
								beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
	}
	XCTAssertEqual(recorder.events, 1U);
	[remote sendRemoteButtonEvent:kRemoteButtonPlus pressedDown:NO remoteControl:nil];
	XCTAssertEqual(recorder.events, 2U);
	[remote cancelPendingEvents];
}

- (void)testBlockedRemotePressCannotBecomeAClickAfterDismissal
{
	RemoteEventRecorder *recorder = [RemoteEventRecorder new];
	MultiClickRemoteBehavior *remote = [MultiClickRemoteBehavior new];
	[remote setDelegate:recorder];
	[remote setSimulateHoldEvent:YES];
	recorder.blocked = YES;
	[remote sendRemoteButtonEvent:kRemoteButtonPlus pressedDown:YES remoteControl:nil];
	recorder.blocked = NO;
	[remote sendRemoteButtonEvent:kRemoteButtonPlus pressedDown:NO remoteControl:nil];
	XCTAssertEqual(recorder.events, 0U);
	[remote cancelPendingEvents];
}

- (void)testCancelledRemotePressDoesNotBecomeAClickOnRelease
{
	RemoteEventRecorder *recorder = [RemoteEventRecorder new];
	MultiClickRemoteBehavior *remote = [MultiClickRemoteBehavior new];
	[remote setDelegate:recorder];
	[remote setSimulateHoldEvent:YES];
	[remote sendRemoteButtonEvent:kRemoteButtonPlus pressedDown:YES remoteControl:nil];
	[remote cancelPendingEvents];
	[remote sendRemoteButtonEvent:kRemoteButtonPlus pressedDown:NO remoteControl:nil];
	XCTAssertEqual(recorder.events, 0U);
	[remote sendRemoteButtonEvent:kRemoteButtonPlus pressedDown:YES remoteControl:nil];
	[remote sendRemoteButtonEvent:kRemoteButtonPlus pressedDown:NO remoteControl:nil];
	XCTAssertEqual(recorder.events, 2U);
	[remote cancelPendingEvents];
}

- (void)testMissingDecodeDoesNotAdvanceOrWaitForAnotherImage
{
	Controller *viewer = [Controller new];
	[viewer setValue:[@[@"missing"] mutableCopy] forKey:@"completeMutableArray"];
	[viewer setValue:[NSMutableArray array] forKey:@"imageMutableArray"];
	[viewer setValue:[NSOperationQueue new] forKey:@"lookaheadQueue"];
	[viewer scheduleLookaheadComposing:YES];
	[viewer imageDisplay];
	XCTAssertEqual([viewer bufferedImageCount], 0);
	XCTAssertEqualObjects([viewer valueForKey:@"nowPage"], @0);
}

- (void)testFailedReturnPreservesArchiveParentAndPage
{
	ControlledBookViewer *viewer = [ControlledBookViewer new];
	[viewer setValue:@"/child" forKey:@"currentBookPath"];
	NSDictionary *parent = @{@"path": NSTemporaryDirectory(), @"page": @7};
	NSMutableArray *parents = [NSMutableArray arrayWithObject:parent];
	[viewer setValue:parents forKey:@"archiveNavigationStack"];
	XCTAssertTrue([viewer restorePreviousArchiveNavigation]);
	[viewer openPageLoadDidFinish:@{@"sequence": @1, @"path": NSTemporaryDirectory()}];
	XCTAssertEqualObjects(parents.lastObject, parent);
	XCTAssertTrue([viewer restorePreviousArchiveNavigation]);
}

- (void)testSupersededAndFailedOpensKeepTheDisplayedBook
{
	ControlledBookViewer *viewer = [ControlledBookViewer new];
	[viewer setValue:@"/A" forKey:@"currentBookPath"];
	[viewer openBookAtPath:@"/B" page:0 last:NO];
	[viewer openBookAtPath:@"/C" page:0 last:NO];
	XCTAssertEqualObjects([viewer valueForKey:@"currentBookPath"], @"/A");
	[viewer openPageLoadDidFinish:@{@"sequence": @1, @"path": @"/B"}];
	[viewer openPageLoadDidFinish:@{@"sequence": @2, @"path": @"/C"}];
	XCTAssertEqualObjects([viewer valueForKey:@"currentBookPath"], @"/A");
	[viewer windowWillClose:nil];
	XCTAssertFalse([viewer isCurrentOpenPageLoadSequence:@2]);
}

- (void)testStoppingSlideshowReleasesBothTimersAndIsIdempotent
{
	Controller *viewer = [[Controller alloc] init];
	NSTimer *advance = [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *t) {}];
	NSTimer *activity = [NSTimer scheduledTimerWithTimeInterval:25 repeats:YES block:^(NSTimer *t) {}];
	[viewer setValue:advance forKey:@"timer"];
	[viewer setValue:activity forKey:@"dontSleepTimer"];
	XCTAssertTrue([viewer isSlideshowRunning]);
	XCTAssertTrue([viewer stopSlideshow]);
	XCTAssertFalse(advance.valid);
	XCTAssertFalse(activity.valid);
	XCTAssertFalse([viewer isSlideshowRunning]);
	XCTAssertFalse([viewer stopSlideshow]);
}

- (NSMenu *)menuWithItemEnabled:(BOOL)enabled tracker:(ControllerMenuActionTracker **)outTracker
{
	ControllerMenuActionTracker *tracker = [[ControllerMenuActionTracker alloc] init];
	*outTracker = tracker;

	NSMenu *root = [[NSMenu alloc] init];
	NSMenuItem *parent = [[NSMenuItem alloc] initWithTitle:@"Parent" action:NULL keyEquivalent:@""];
	NSMenu *submenu = [[NSMenu alloc] init];
	[parent setSubmenu:submenu];
	[root addItem:parent];

	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"Target" action:@selector(trigger:) keyEquivalent:@""];
	[item setTarget:tracker];
	[item setEnabled:enabled];
	[submenu addItem:item];

	return root;
}

- (void)testPerformsActionWhenItemIsEnabled
{
	ControllerMenuActionTracker *tracker;
	NSMenu *root = [self menuWithItemEnabled:YES tracker:&tracker];
	[Controller co_performMenuActionInMenu:root parentTitle:@"Parent" itemTitle:@"Target"];
	XCTAssertTrue(tracker.called);
}

- (void)testDoesNotPerformActionWhenItemIsDisabled
{
	ControllerMenuActionTracker *tracker;
	NSMenu *root = [self menuWithItemEnabled:NO tracker:&tracker];
	[Controller co_performMenuActionInMenu:root parentTitle:@"Parent" itemTitle:@"Target"];
	XCTAssertFalse(tracker.called);
}

- (void)testDoesNothingWhenParentTitleNotFound
{
	ControllerMenuActionTracker *tracker;
	NSMenu *root = [self menuWithItemEnabled:YES tracker:&tracker];
	[Controller co_performMenuActionInMenu:root parentTitle:@"NoSuchParent" itemTitle:@"Target"];
	XCTAssertFalse(tracker.called);
}

- (void)testDoesNothingWhenItemTitleNotFound
{
	ControllerMenuActionTracker *tracker;
	NSMenu *root = [self menuWithItemEnabled:YES tracker:&tracker];
	[Controller co_performMenuActionInMenu:root parentTitle:@"Parent" itemTitle:@"NoSuchItem"];
	XCTAssertFalse(tracker.called);
}

@end
