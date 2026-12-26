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
#import "AccessoryView.h"

@interface PreferenceController (ReadingSettingsTests)
- (void)co_loadReadingSettings;
- (void)co_saveReadingSettings;
@end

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
@property BOOL navigationAvailable;
@end
@implementation MenuViewerStub
- (void)prevPage { self.movedBack = YES; }
- (COViewerCommand *)commandForAction:(int)action grid:(ThumbnailController *)grid
{
	if (!self.navigationAvailable) return [super commandForAction:action grid:grid];
	return [COViewerCommand action:action surface:COInputReader waiting:NO position:nil];
}
@end

@interface ContextClickViewer : Controller
@property NSUInteger menus, links, jumps, advances;
@end

@implementation ContextClickViewer
- (BOOL)indicator { return YES; }
- (void)goToPar:(float)position { self.jumps++; }
- (void)openLink:(NSURL *)url { self.links++; }
- (void)co_performContextMenu { self.menus++; }
- (void)co_performNextPage { self.advances++; }
@end

@interface ContextClickCanvas : CustomImageView
@end
@implementation ContextClickCanvas
- (NSURL *)urlWithPoint:(NSPoint)point
{
	return point.y == 50 ? [NSURL URLWithString:@"https://example.invalid/"] : nil;
}
@end

@interface ContextClickOverlay : AccessoryView
@end
@implementation ContextClickOverlay
- (NSRect)pageBarRect { return NSMakeRect(0, 0, 300, 20); }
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

- (void)testContextClicksPrecedePageBarAndLinksWithoutTakingOverRightDrags
{
	ContextClickViewer *viewer = [ContextClickViewer new];
	ContextClickCanvas *canvas = [[ContextClickCanvas alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
	[canvas setTarget:viewer];
	[canvas setValue:[ContextClickOverlay new] forKey:@"accessoryView"];
	[viewer setValue:canvas forKey:@"imageView"];
	NSArray *bindings = @[@{@"button":@1, @"modifier":@0, @"action":@6},
						  @{@"button":@0, @"modifier":@4, @"action":@6},
						  @{@"button":@1, @"modifier":@2, @"action":@6},
						  @{@"button":@1, @"modifier":@16, @"action":@6},
						  @{@"button":@1, @"modifier":@300, @"action":@6}];
	for (NSString *key in @[@"mouseArray", @"mouseArrayMode2", @"mouseArrayMode3"])
		[viewer setValue:bindings forKey:key];
	NSEvent *(^mouse)(NSEventType, CGFloat, CGFloat, NSEventModifierFlags) =
		^NSEvent *(NSEventType type, CGFloat x, CGFloat y, NSEventModifierFlags flags) {
			return [NSEvent mouseEventWithType:type location:NSMakePoint(x, y) modifierFlags:flags
				timestamp:0 windowNumber:0 context:nil eventNumber:1 clickCount:1 pressure:1];
		};
	for (int mode = 0; mode < 4; mode++) {
		[viewer setValue:@(mode) forKey:@"fitScreenMode"];
		[canvas rightMouseDown:mouse(NSEventTypeRightMouseDown, 80, 10, 0)];
		[canvas rightMouseUp:mouse(NSEventTypeRightMouseUp, 80, 10, 0)];
		[canvas mouseDown:mouse(NSEventTypeLeftMouseDown, 80, 50, NSEventModifierFlagControl)];
		[canvas mouseUp:mouse(NSEventTypeLeftMouseUp, 80, 50, NSEventModifierFlagControl)];
		XCTAssertEqual(viewer.menus, 2 * (mode + 1));
	}
	XCTAssertEqual(viewer.jumps + viewer.links + viewer.advances, 0U);
	for (NSNumber *y in @[@10, @50]) {
		[canvas mouseDown:mouse(NSEventTypeLeftMouseDown, 80, y.doubleValue, 0)];
		[canvas mouseUp:mouse(NSEventTypeLeftMouseUp, 80, y.doubleValue, 0)];
	}
	XCTAssertEqual(viewer.jumps, 1U);
	XCTAssertEqual(viewer.links, 1U);
	[canvas rightMouseDown:mouse(NSEventTypeRightMouseDown, 80, 100, NSEventModifierFlagOption)];
	[canvas rightMouseUp:mouse(NSEventTypeRightMouseUp, 80, 100, NSEventModifierFlagOption)];
	XCTAssertEqual(viewer.advances, 1U);
	[canvas rightMouseDown:mouse(NSEventTypeRightMouseDown, 80, 100, NSEventModifierFlagCommand)];
	[canvas rightMouseUp:mouse(NSEventTypeRightMouseUp, 80, 100, NSEventModifierFlagCommand)];
	XCTAssertEqual(viewer.advances, 2U);
	[canvas rightMouseDown:mouse(NSEventTypeRightMouseDown, 80, 100, 0)];
	[canvas rightMouseDragged:mouse(NSEventTypeRightMouseDragged, 160, 100, 0)];
	[canvas rightMouseUp:mouse(NSEventTypeRightMouseUp, 160, 100, 0)];
	XCTAssertEqual(viewer.advances, 3U);
	XCTAssertEqual(viewer.menus, 8U);
}

- (void)testGeneralSettingsShareOneDirectionAndSortOrderWithoutShuffle
{
	PreferenceController *editor = [(id)NSApp.delegate valueForKey:@"prefController"];
	NSBox *box = [editor valueForKey:@"readingBox"];
	[box.window.contentView layoutSubtreeIfNeeded];
	NSView *pane = box.contentView;
	NSGridView *grid = nil;
	for (NSView *view in pane.subviews) if ([view isKindOfClass:NSGridView.class]) grid = (NSGridView *)view;
	XCTAssertNotNil(grid);
	XCTAssertEqual(grid.numberOfRows, 2);
	XCTAssertEqual(grid.numberOfColumns, 3);
	NSButton *keep = [editor valueForKey:@"rememberBookSettingsCheck"];
	XCTAssertTrue(NSContainsRect(pane.bounds, grid.frame));
	XCTAssertFalse(NSIntersectsRect(grid.frame, keep.frame));

	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	NSUserDefaults *original = [editor valueForKey:@"defaults"];
	[editor setValue:settings forKey:@"defaults"];
	@try {
		[settings setInteger:1 forKey:@"SortMode"];
		[settings setInteger:3 forKey:@"ReadMode"];
		[editor co_loadReadingSettings];
		NSPopUpButton *direction = (id)[grid cellAtColumnIndex:1 rowIndex:0].contentView;
		NSButton *spreads = (id)[grid cellAtColumnIndex:2 rowIndex:0].contentView;
		NSPopUpButton *sort = (id)[grid cellAtColumnIndex:1 rowIndex:1].contentView;
		NSPopUpButton *order = (id)[grid cellAtColumnIndex:2 rowIndex:1].contentView;
		XCTAssertEqual(direction.numberOfItems, 2);
		XCTAssertEqual(direction.indexOfSelectedItem, 1);
		XCTAssertEqual(spreads.state, NSControlStateValueOff);
		XCTAssertEqual(order.numberOfItems, 2);
		XCTAssertEqual(sort.numberOfItems, 3);
		XCTAssertEqual(sort.selectedTag, 0);
		XCTAssertFalse([sort.itemTitles containsObject:NSLocalizedString(@"Shuffle", @"")]);
		[direction selectItemAtIndex:0];
		spreads.state = NSControlStateValueOn;
		[sort selectItemAtIndex:2];
		[order selectItemAtIndex:1];
		XCTAssertEqual([settings integerForKey:@"ReadMode"], 3);
		XCTAssertEqual([settings integerForKey:@"SortMode"], 1);
		[editor co_saveReadingSettings];
		XCTAssertEqual([settings integerForKey:@"ReadMode"], 0);
		XCTAssertEqual([settings integerForKey:@"SortMode"], 3);
		XCTAssertTrue([settings boolForKey:@"SortDescending"]);
		[editor co_loadReadingSettings];
		XCTAssertEqual(direction.indexOfSelectedItem, 0);
		XCTAssertEqual(spreads.state, NSControlStateValueOn);
		XCTAssertEqual(sort.indexOfSelectedItem, 2);
		XCTAssertEqual(order.indexOfSelectedItem, 1);
		NSDictionary *saved = [settings persistentDomainForName:suite];
		XCTAssertEqualObjects(saved, (@{@"ReadMode":@0, @"SortMode":@3, @"SortDescending":@YES}));
		// A stale, transient per-item shuffle cannot mask a shared date sort.
		COReadingSettings legacy = COResolveReadingSettings(settings,
			@{@"sortMode": @1, @"sortDescending": @NO}, nil);
		XCTAssertEqual(legacy.sortMode, 3);
		XCTAssertTrue(legacy.descending);
	} @finally {
		[editor setValue:original forKey:@"defaults"];
		[editor co_loadReadingSettings];
		[settings removePersistentDomainForName:suite];
	}
}

- (void)testViewerMenuLayoutAndNavigation
{
	NSMenu *root = NSApp.mainMenu;
	NSMenu *app = root.itemArray.firstObject.submenu;
	NSInteger preferences = [app indexOfItemWithTarget:NSApp.delegate andAction:@selector(preferences:)];
	XCTAssertNotEqual(preferences, -1);
	NSMenuItem *settings = [app itemAtIndex:preferences];
	XCTAssertEqualObjects(settings.keyEquivalent, @",");
	XCTAssertEqual(settings.keyEquivalentModifierMask, NSEventModifierFlagCommand);
	XCTAssertTrue([app itemAtIndex:preferences + 1].isSeparatorItem);
	XCTAssertNotEqual([NSApp.helpMenu indexOfItemWithTarget:NSApp.delegate andAction:@selector(toggleShortcutGuide:)], -1);
	XCTAssertEqual((id)NSApp.helpMenu.delegate, (id)NSApp.delegate);
	NSInteger viewIndex = [root indexOfItemWithTitle:NSLocalizedString(@"View", @"")];
	XCTAssertGreaterThan(viewIndex, 0);
	NSMenu *view = [root itemAtIndex:viewIndex].submenu;
	NSMenu *image = [root itemAtIndex:viewIndex + 1].submenu;
	NSMenu *browse = [root itemAtIndex:viewIndex + 2].submenu;
	NSMenu *go = [root itemAtIndex:viewIndex + 3].submenu;
	NSMenu *bookmarks = [root itemAtIndex:viewIndex + 4].submenu;
	XCTAssertEqualObjects(image.title, NSLocalizedString(@"Image", @""));
	XCTAssertEqualObjects(browse.title, NSLocalizedString(@"Browse", @""));
	XCTAssertNil([root itemWithTitle:@"設定"]);
	XCTAssertNil([root itemWithTitle:@"Setting"]);
	NSMutableArray *tags = [NSMutableArray array];
	for (NSMenuItem *item in go.itemArray) {
		if (item.isSeparatorItem || item.submenu) continue;
		XCTAssertEqual(item.action, @selector(performViewerMenuAction:));
		XCTAssertNotNil(item.target);
		[tags addObject:@(item.tag)];
	}
	XCTAssertEqualObjects(tags, (@[@0, @1, @2, @3, @5, @4, @21, @35, @36, @53, @54, @57, @58, @8, @9, @55, @56]));
	XCTAssertEqualObjects(go.delegate, NSApp.delegate);
	XCTAssertEqualObjects(bookmarks.delegate, NSApp.delegate);
	XCTAssertNil([go itemWithTag:59]);
	XCTAssertEqualObjects([go itemWithTag:COViewerRememberPosition].title, NSLocalizedString(@"Place Checkpoint", @""));
	XCTAssertEqualObjects([go itemWithTag:COViewerSwitchback].title, NSLocalizedString(@"Switch Back to Checkpoint", @""));
	XCTAssertEqualObjects([view itemWithTag:42].title, NSLocalizedString(@"ChangeViewMode", @""));
	for (NSString *name in @[@"Fit to Screen", @"Fit to Screen Width", @"No Scale"]) {
		XCTAssertNotNil([view itemWithTitle:NSLocalizedString(name, @"")]);
	}
	for (NSNumber *tag in @[@18, @42, @12, @20])
		XCTAssertEqual([view itemWithTag:tag.integerValue].action, @selector(performViewerMenuAction:));
	for (NSNumber *tag in @[@15, @16, @34])
		XCTAssertEqual([image itemWithTag:tag.integerValue].action, @selector(performViewerMenuAction:));
	XCTAssertEqual([browse itemWithTag:19].action, @selector(performViewerMenuAction:));
	XCTAssertEqual([browse itemWithTag:11].action, @selector(performViewerMenuAction:));
	for (NSNumber *tag in @[@6, @7, @10])
		XCTAssertEqual([bookmarks itemWithTag:tag.integerValue].action, @selector(performViewerMenuAction:));
	XCTAssertNotEqual([browse indexOfItemWithTarget:NSApp.delegate andAction:@selector(confirmResetReadingSettings:)], -1);
	XCTAssertNotEqual([browse indexOfItemWithTarget:NSApp.delegate andAction:@selector(slideshow:)], -1);
	MenuViewerStub *viewer = [MenuViewerStub new];
	[viewer performViewerMenuAction:[go itemWithTag:1]];
	XCTAssertTrue(viewer.movedBack);
}

- (void)testNavigationMenuPrefersAvailableVerticalArrows
{
	NSMenu *root = NSApp.mainMenu;
	NSMenu *go = [root itemAtIndex:[root indexOfItemWithTitle:NSLocalizedString(@"View", @"")] + 3].submenu;
	MenuViewerStub *viewer = [MenuViewerStub new];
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
			viewer.navigationAvailable = YES;
			XCTAssertTrue([viewer validateMenuItem:item]);
			XCTAssertEqualObjects(item.keyEquivalent, j ? @"\uF700" : @"\uF701");
			XCTAssertEqual(item.keyEquivalentModifierMask, [flags[i] unsignedIntegerValue]);
			viewer.navigationAvailable = NO;
			XCTAssertFalse([viewer validateMenuItem:item]);
			XCTAssertEqualObjects(item.keyEquivalent, @"");
			XCTAssertEqual(item.keyEquivalentModifierMask, 0U);
		}
	}
}

- (void)testShortcutTargetsExistInTheLoadedLocalizedMenu
{
	NSMenu *root = NSApp.mainMenu;
	NSMenu *view = [root itemWithTitle:NSLocalizedString(@"View", @"")].submenu;
	NSMenu *file = [root itemWithTitle:NSLocalizedString(@"File", @"")].submenu;
	NSMenu *window = [root itemWithTitle:NSLocalizedString(@"Window", @"")].submenu;
	NSInteger fullscreenIndex = [view indexOfItemWithTarget:NSApp.delegate andAction:@selector(fullscreen:)];
	XCTAssertNotEqual(fullscreenIndex, -1);
	NSMenuItem *fullscreen = [[view itemAtIndex:fullscreenIndex] copy];
	[[Controller new] validateMenuItem:fullscreen];
	XCTAssertEqualObjects(fullscreen.title, NSLocalizedString(@"Enter Full Screen", @""));
	NSInteger resumeIndex = [file indexOfItemWithTarget:NSApp.delegate andAction:@selector(openTheLastPage:)];
	XCTAssertNotEqual(resumeIndex, -1);
	NSMenuItem *resume = [[file itemAtIndex:resumeIndex] copy];
	[[Controller new] validateMenuItem:resume];
	XCTAssertEqualObjects(resume.title, NSLocalizedString(@"Open Previous Item", @""));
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
	NSMenu *browse = [NSApp.mainMenu itemWithTitle:NSLocalizedString(@"Browse", @"")].submenu;
	NSMenu *menu = [browse itemWithTitle:NSLocalizedString(@"Slide Interval", @"")].submenu;
	XCTAssertNotNil(menu);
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

- (void)testOpeningPreferencesCancelsRemoteRepeatBeforeModalLoop
{
	Controller *viewer = [Controller new];
	NSTimer *repeat = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {}];
	[viewer setValue:repeat forKey:@"remoteRepeatTimer"];
	// A standalone controller has no nib owner, so this exercises the transition only.
	[viewer preferences:nil];
	XCTAssertFalse(repeat.valid);
	XCTAssertNil([viewer valueForKey:@"remoteRepeatTimer"]);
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

- (void)testSlideshowReschedulingReusesTheActivityAndStoppingReleasesItOnce
{
	Controller *viewer = [Controller new];
	[viewer scheduleSlideshowTimer];
	NSTimer *first = [viewer valueForKey:@"timer"];
	id activity = [viewer valueForKey:@"slideshowActivity"];
	XCTAssertNotNil(activity);
	[viewer scheduleSlideshowTimer];
	XCTAssertFalse(first.valid);
	XCTAssertEqual([viewer valueForKey:@"slideshowActivity"], activity);
	NSTimer *advance = [viewer valueForKey:@"timer"];
	XCTAssertTrue([viewer isSlideshowRunning]);
	XCTAssertTrue([viewer stopSlideshow]);
	XCTAssertFalse(advance.valid);
	XCTAssertNil([viewer valueForKey:@"slideshowActivity"]);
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
