//
//  ControllerMenuActionTests.m
//  cooViewerTests
//
//  Exercises Controller's co_performMenuAction:inMenu:
//  against a standalone menu tree (not NSApp.mainMenu), so the enable-check
//  and lookup logic shared by the key/mouse action switches (#28) can be
//  verified without depending on real application menu state.
//

#import <XCTest/XCTest.h>
#import "Controller.h"
#import "PreferenceController.h"

@interface ControllerMenuActionTracker : NSObject <NSMenuItemValidation>
@property (nonatomic) BOOL called;
@property (nonatomic) BOOL canPerform;
- (void)trigger:(id)sender;
@end

@implementation ControllerMenuActionTracker
- (void)trigger:(id)sender { self.called = YES; }
- (BOOL)validateMenuItem:(NSMenuItem *)item { return self.canPerform; }
@end

@interface Controller (OpenCompletionTesting)
- (void)openPageLoadDidFinish:(NSDictionary *)info;
@end

@interface ControlledBookViewer : Controller
@property NSUInteger displayCount;
@end
@implementation ControlledBookViewer
- (void)openPageLoadThread:(NSDictionary *)info {} // Completions are driven by the test.
- (void)imageDisplay { self.displayCount++; }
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

@interface MenuViewerStub : Controller
@property BOOL movedBack;
@end
@implementation MenuViewerStub
- (void)prevPage { self.movedBack = YES; }
@end

@interface MenuWindowStub : NSObject
@property (nonatomic) BOOL inBackground;
@end
@implementation MenuWindowStub
- (BOOL)isVisible { return YES; }
- (BOOL)isKeyWindow { return !self.inBackground; }
@end

@interface ControllerMenuActionTests : XCTestCase
@end

@implementation ControllerMenuActionTests

- (void)testViewerMenuLayoutAndNavigation
{
	NSMenu *root = NSApp.mainMenu;
	NSInteger viewIndex = [root indexOfItemWithTitle:NSLocalizedString(@"View", @"")];
	XCTAssertGreaterThan(viewIndex, 0);
	NSMenu *view = [root itemAtIndex:viewIndex].submenu;
	NSMenu *go = [root itemAtIndex:viewIndex + 1].submenu;
	XCTAssertEqualObjects([root itemAtIndex:viewIndex + 2].title, NSLocalizedString(@"Slideshow", @""));
	NSMutableArray *tags = [NSMutableArray array];
	for (NSMenuItem *item in go.itemArray) {
		if (item.isSeparatorItem) continue;
		XCTAssertEqual(item.action, @selector(performViewerMenuAction:));
		XCTAssertNotNil(item.target);
		[tags addObject:@(item.tag)];
	}
	XCTAssertEqualObjects(tags, (@[@0, @1, @5, @4, @21, @53, @54, @6, @7, @8, @9, @55, @56, @35, @36, @57, @58]));
	XCTAssertNil([go itemWithTag:59]);
	XCTAssertEqualObjects([go itemWithTag:COViewerRememberPosition].title, NSLocalizedString(@"Remember This Position", @""));
	XCTAssertEqualObjects([go itemWithTag:COViewerSwitchback].title, NSLocalizedString(@"Switchback", @""));
	for (NSNumber *tag in @[@18, @34, @12, @20]) {
		XCTAssertEqual([view itemWithTag:tag.integerValue].action, @selector(performViewerMenuAction:));
	}
	MenuViewerStub *viewer = [MenuViewerStub new];
	[viewer performViewerMenuAction:[go itemWithTag:1]];
	XCTAssertTrue(viewer.movedBack);
}

- (void)testNavigationMenuPrefersAvailableVerticalArrows
{
	NSMenu *root = NSApp.mainMenu;
	NSMenu *go = [root itemAtIndex:[root indexOfItemWithTitle:NSLocalizedString(@"View", @"")] + 1].submenu;
	Controller *viewer = [Controller new];
	MenuWindowStub *window = [MenuWindowStub new];
	[viewer setValue:window forKey:@"window"];
	NSMutableArray *bindings = [NSMutableArray array];
	NSArray *pairs = @[@[@8,@9], @[@35,@36], @[@56,@55], @[@57,@58]];
	NSArray *flags = @[@0, @(NSEventModifierFlagShift), @(NSEventModifierFlagOption), @(NSEventModifierFlagCommand)];
	for (NSArray *pair in pairs) {
		for (NSNumber *tag in pair)
			[bindings addObject:@{@"action":tag, @"modifier":@4, @"key":@(bindings.count).stringValue}];
	}
	[bindings addObjectsFromArray:[PreferenceController defaultKeyArray].reverseObjectEnumerator.allObjects];
	[viewer setValue:bindings forKey:@"keyArray"];
	for (NSUInteger i = 0; i < pairs.count; i++) {
		for (NSUInteger j = 0; j < 2; j++) {
			NSMenuItem *item = [[go itemWithTag:[pairs[i][j] integerValue]] copy];
			[viewer validateMenuItem:item];
			XCTAssertEqualObjects(item.keyEquivalent, j ? @"\uF700" : @"\uF701");
			XCTAssertEqual(item.keyEquivalentModifierMask, [flags[i] unsignedIntegerValue]);
		}
	}
}

- (void)testShortcutTargetsExistInTheLoadedLocalizedMenu
{
	NSMenu *root = NSApp.mainMenu;
	NSMenu *view = [root itemWithTitle:NSLocalizedString(@"View", @"")].submenu;
	NSMenu *file = [root itemWithTitle:NSLocalizedString(@"File", @"")].submenu;
	NSMenu *window = [root itemWithTitle:NSLocalizedString(@"Window", @"")].submenu;
	XCTAssertEqual([view itemWithTitle:NSLocalizedString(@"Fullscreen", @"")].action, @selector(fullscreen:));
	XCTAssertEqual([file itemWithTitle:NSLocalizedString(@"Open the last page", @"")].action, @selector(openTheLastPage:));
	XCTAssertEqual([window itemWithTitle:NSLocalizedString(@"Minimize", @"")].action, @selector(performMiniaturize:));
}

- (void)testBookmarkMenuRefreshPreservesCommandsAndUpdatesTitle
{
	Controller *viewer = [Controller new];
	MenuWindowStub *window = [MenuWindowStub new];
	[viewer setValue:window forKey:@"window"];
	NSMenu *menu = [NSMenu new];
	NSMenuItem *toggle = [menu addItemWithTitle:@"" action:@selector(performViewerMenuAction:) keyEquivalent:@""];
	toggle.tag = 10;
	toggle.target = viewer;
	[menu addItemWithTitle:@"Edit" action:@selector(editBookmark:) keyEquivalent:@""];
	[menu addItem:[NSMenuItem separatorItem]];
	[viewer setValue:menu forKey:@"bookmarkMenuItem"];
	NSMutableArray *entries = [@[@{@"name":@"Test", @"page":@3}] mutableCopy];
	[viewer setValue:entries forKey:@"bookmarkArray"];
	[viewer setValue:@3 forKey:@"nowPage"];
	[viewer setBookmarkMenu];
	[viewer setBookmarkMenu];
	[menu update];
	XCTAssertEqual(menu.numberOfItems, 4);
	XCTAssertEqualObjects(toggle.title, NSLocalizedString(@"Remove Bookmark", @""));
	[entries removeAllObjects];
	[viewer setBookmarkMenu];
	[menu update];
	XCTAssertEqual(menu.numberOfItems, 3);
	XCTAssertEqualObjects(toggle.title, NSLocalizedString(@"Add Bookmark", @""));
}

- (void)testBookmarkListsUseTheSystemBackgroundAndDoNotBounce
{
	id bookmarks = [(Controller *)NSApp.delegate valueForKey:@"bookmarkController"];
	[self assertBookmarkListAppearance:[bookmarks valueForKey:@"allBookNameTableView"]];
	[self assertBookmarkListAppearance:[bookmarks valueForKey:@"allBookmarkTableView"]];
}

- (void)assertBookmarkListAppearance:(NSTableView *)table
{
	XCTAssertNotNil(table);
	NSScrollView *scroll = table.enclosingScrollView;
	XCTAssertNotNil(scroll);
	XCTAssertEqual(scroll.verticalScrollElasticity, NSScrollElasticityNone, @"%@", table.tableColumns.firstObject.identifier);
	if (@available(macOS 11.0, *)) {
		for (NSAppearanceName name in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
			[[NSAppearance appearanceNamed:name] performAsCurrentDrawingAppearance:^{
				NSColorSpace *space = NSColorSpace.genericGrayColorSpace;
				CGFloat expected = [NSColor.controlBackgroundColor colorUsingColorSpace:space].whiteComponent;
				CGFloat actual = [table.backgroundColor colorUsingColorSpace:space].whiteComponent;
				XCTAssertEqualWithAccuracy(actual, expected, 0.01, @"%@", name);
			}];
		}
	}
}

- (void)testSlideshowShortcutFollowsActiveBindings
{
	Controller *viewer = [Controller new];
	MenuWindowStub *window = [MenuWindowStub new];
	[viewer setValue:window forKey:@"window"];
	NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Slideshow"];
	NSMenuItem *start = [menu addItemWithTitle:@"Start/Stop" action:@selector(slideshow:) keyEquivalent:@""];
	start.target = viewer;
	[viewer installSlideshowIntervalsInMenu:menu];
	[viewer setValue:@[@{@"action":@17, @"key":@"x", @"modifier":@100},
					   @{@"action":@17, @"key":@"g", @"modifier":@0}] forKey:@"keyArray"];
	[menu update];
	XCTAssertEqualObjects(start.keyEquivalent, @"g");
	XCTAssertEqual(start.keyEquivalentModifierMask, 0U);
	XCTAssertTrue(start.enabled);
	window.inBackground = YES;
	[menu update];
	XCTAssertFalse(start.enabled);
	window.inBackground = NO;
	[viewer setValue:@1 forKey:@"fitScreenMode"];
	[viewer setValue:@[@{@"action":@1, @"key":@"g", @"modifier":@0}] forKey:@"keyArrayMode2"];
	[menu update];
	XCTAssertEqualObjects(start.keyEquivalent, @"");
	[viewer setValue:@[@{@"action":@17, @"key":@"S", @"modifier":@17}] forKey:@"keyArrayMode2"];
	[menu update];
	XCTAssertEqualObjects(start.keyEquivalent, @"s");
	XCTAssertEqual(start.keyEquivalentModifierMask, NSEventModifierFlagCommand | NSEventModifierFlagShift);
}

- (void)testSlideshowMenuShowsCurrentInterval
{
	NSMenu *menu = [NSApp.mainMenu itemWithTitle:NSLocalizedString(@"Slideshow", @"")].submenu;
	[menu update];
	NSMenuItem *preset = [menu itemAtIndex:[menu indexOfItemWithRepresentedObject:@5]];
	XCTAssertTrue(preset.enabled);
	XCTAssertEqual(preset.action, @selector(changeSlideshowInterval:));
	NSMenuItem *standard = [menu itemAtIndex:[menu indexOfItemWithTarget:preset.target andAction:preset.action]];
	XCTAssertEqual(standard.state, NSControlStateValueOn);
	XCTAssertGreaterThan(standard.title.length, 0U);
	XCTAssertEqual(menu.itemArray.lastObject.action, @selector(customSlideshowInterval:));
}

- (void)testSlideshowUsesSafeIntervalForMissingOrZeroPreferences
{
	Controller *viewer = [Controller new];
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
	[viewer setValue:settings forKey:@"defaults"];
	XCTAssertEqual(viewer.slideshowInterval, 3);
	for (NSArray<NSNumber *> *pair in @[@[@0, @3], @[@(-1), @3], @[@0.01, @3], @[@301, @3],
			@[@0.1, @0.1], @[@2.5, @2.5], @[@300, @300]]) {
		[settings setDouble:pair.firstObject.doubleValue forKey:@"SlideshowDelay"];
		[viewer scheduleSlideshowTimer];
		NSTimer *timer = [viewer valueForKey:@"timer"];
		XCTAssertEqualWithAccuracy(timer.timeInterval, pair.lastObject.doubleValue, 0.00001);
		[viewer stopSlideshow];
	}
	[settings removeObjectForKey:@"SlideshowDelay"];
}

- (void)testSlideshowWaitsForTheLatestBookLoad
{
	ControlledBookViewer *viewer = [ControlledBookViewer new];
	[viewer setValue:@"/A" forKey:@"currentBookPath"];
	[viewer scheduleSlideshowTimer];
	NSTimer *timer = [viewer valueForKey:@"timer"];
	[viewer openBookAtPath:@"/B" page:nil last:NO];
	[timer fire];
	XCTAssertEqual(viewer.displayCount, 0U);
	[viewer openBookAtPath:@"/C" page:nil last:NO];
	[viewer openPageLoadDidFinish:@{@"sequence": @1, @"path": @"/B"}];
	[timer fire];
	XCTAssertEqual(viewer.displayCount, 0U);
	[viewer openPageLoadDidFinish:@{@"sequence": @2, @"path": @"/C"}];
	[timer fire];
	XCTAssertEqual(viewer.displayCount, 1U);
	[viewer stopSlideshow];
}

- (void)testSlideshowIntervalOverrideAndReset
{
	Controller *viewer = [Controller new];
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
	[settings setDouble:10.5 forKey:@"SlideshowDelay"];
	[viewer setValue:settings forKey:@"defaults"];
	NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Slideshow"];
	[viewer installSlideshowIntervalsInMenu:menu];
	NSMenuItem *standard = [menu itemAtIndex:[menu indexOfItemWithTarget:viewer andAction:@selector(changeSlideshowInterval:)]];
	NSMenuItem *preset = [menu itemAtIndex:[menu indexOfItemWithRepresentedObject:@5]];
	XCTAssertTrue([viewer validateMenuItem:standard]);
	XCTAssertEqual(standard.state, NSControlStateValueOn);
	XCTAssertEqual(viewer.slideshowInterval, 10.5);
	[viewer changeSlideshowInterval:preset];
	XCTAssertFalse(viewer.isSlideshowRunning);
	[menu update];
	XCTAssertEqual(preset.state, NSControlStateValueOn);
	XCTAssertEqual(standard.state, NSControlStateValueOff);
	XCTAssertEqual(viewer.slideshowInterval, 5);
	XCTAssertEqual([settings doubleForKey:@"SlideshowDelay"], 10.5);
	[viewer scheduleSlideshowTimer];
	NSTimer *previous = [viewer valueForKey:@"timer"];
	[settings setDouble:7.5 forKey:@"SlideshowDelay"];
	XCTAssertEqual(viewer.slideshowInterval, 5);
	[viewer changeSlideshowInterval:standard];
	XCTAssertFalse(previous.valid);
	XCTAssertEqual([[viewer valueForKey:@"timer"] timeInterval], 7.5);
	[viewer stopSlideshow];
	[settings removeObjectForKey:@"SlideshowDelay"];
}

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
	[viewer openBookAtPath:@"/B" page:nil last:NO];
	[viewer openBookAtPath:@"/C" page:nil last:NO];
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
	submenu.autoenablesItems = NO;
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
	[Controller co_performMenuAction:@selector(trigger:) inMenu:root];
	XCTAssertTrue(tracker.called);
}

- (void)testShortcutRevalidatesMenuAfterKeyWindowChanges
{
	ControllerMenuActionTracker *tracker;
	NSMenu *root = [self menuWithItemEnabled:NO tracker:&tracker];
	NSMenu *menu = [root itemWithTitle:@"Parent"].submenu;
	menu.autoenablesItems = YES;
	[menu update];
	XCTAssertFalse([menu itemAtIndex:0].enabled);

	tracker.canPerform = YES;
	[Controller co_performMenuAction:@selector(trigger:) inMenu:root];
	XCTAssertTrue(tracker.called);

	tracker.called = NO;
	tracker.canPerform = NO;
	[Controller co_performMenuAction:@selector(trigger:) inMenu:root];
	XCTAssertFalse(tracker.called);
}

- (void)testDoesNotPerformActionWhenItemIsDisabled
{
	ControllerMenuActionTracker *tracker;
	NSMenu *root = [self menuWithItemEnabled:NO tracker:&tracker];
	[Controller co_performMenuAction:@selector(trigger:) inMenu:root];
	XCTAssertFalse(tracker.called);
}

- (void)testMenuShortcutSurvivesRenamedMenusAndItems
{
	ControllerMenuActionTracker *tracker;
	NSMenu *root = [self menuWithItemEnabled:YES tracker:&tracker];
	NSMenuItem *parent = [root itemAtIndex:0];
	parent.title = @"表示";
	[parent.submenu itemAtIndex:0].title = @"別の名前";
	[Controller co_performMenuAction:@selector(trigger:) inMenu:root];
	XCTAssertTrue(tracker.called);
}

- (void)testDoesNothingWhenMenuActionNotFound
{
	ControllerMenuActionTracker *tracker;
	NSMenu *root = [self menuWithItemEnabled:YES tracker:&tracker];
	[Controller co_performMenuAction:@selector(fullscreen:) inMenu:root];
	XCTAssertFalse(tracker.called);
}

@end
