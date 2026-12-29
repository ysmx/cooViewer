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
#import "COReaderInternal.h"
#import "PreferenceController.h"
#import "AccessoryView.h"
#import "MenuTestSupport.h"

@interface PreferenceController (ReadingSettingsTests)
- (void)co_loadGeneralSettings;
- (void)co_loadHistorySettings;
- (void)co_saveGeneralSettings;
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

@interface Controller (CommandTesting)
- (COViewerCommand *)commandForAction:(int)action;
@end

@interface MenuViewerStub : Controller
@property BOOL movedBack;
@property BOOL navigationAvailable;
@end
@implementation MenuViewerStub
- (void)prevPage { self.movedBack = YES; }
- (COViewerCommand *)commandForAction:(int)action
{
	if (!self.navigationAvailable) return [super commandForAction:action];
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
@property (nonatomic, getter=isFullScreen) BOOL fullScreen;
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

- (void)testFolderOpeningPreferenceInheritsThePreviousChoiceIndependentlyOfRecursionAndLoop
{
	PreferenceController *editor = [(id)NSApp.delegate valueForKey:@"prefController"];
	NSPopUpButton *opening = [editor valueForKey:@"folderOpenPopUpButton"];
	NSPopUpButton *scope = [editor valueForKey:@"imageScopePopUpButton"];
	XCTAssertNotNil(opening);
	XCTAssertNotNil(scope);
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	XCTAssertEqualObjects(opening.itemTitles, (japanese ? @[@"先頭の画像から表示", @"フォルダブラウザを表示"] : @[@"Start at First Image", @"Show Folder Browser"]));
	XCTAssertEqualObjects(scope.itemTitles, (japanese ? @[@"フォルダ直下の画像のみ", @"サブフォルダ内の画像も含む"] : @[@"Top-level images only", @"Include subfolders"]));
	NSButton *automatic = [editor valueForKey:@"showThumbnailCheck"];
	XCTAssertNotNil(automatic);
	XCTAssertEqualObjects(automatic.title, japanese ? @"開くときにサムネイル一覧を表示" : @"Show thumbnails on open");
	XCTAssertLessThanOrEqual(automatic.intrinsicContentSize.width, NSWidth(automatic.frame));
	if (!scope || !opening) return;
	XCTAssertEqual(opening.superview, scope.superview);
	XCTAssertEqual(NSMinX(opening.frame), NSMinX(scope.frame));
	XCTAssertFalse(NSIntersectsRect(opening.frame, scope.frame));
	for (NSPopUpButton *popup in @[opening, scope]) {
		NSInteger selected = popup.indexOfSelectedItem;
		for (NSInteger i = 0; i < popup.numberOfItems; ++i) {
			[popup selectItemAtIndex:i];
			XCTAssertLessThanOrEqual(popup.intrinsicContentSize.width, NSWidth(popup.frame), @"%@", popup.title);
		}
		[popup selectItemAtIndex:selected];
		NSString *title = popup == opening ? (japanese ? @"フォルダの初期表示：" : @"Initial folder view:")
			: (japanese ? @"画像の閲覧範囲：" : @"Image range:");
		NSTextField *label = nil;
		for (NSTextField *field in popup.superview.subviews)
			if ([field isKindOfClass:NSTextField.class] && [field.stringValue isEqual:title]) label = field;
		XCTAssertNotNil(label);
		if (!label) return;
		XCTAssertEqualWithAccuracy(NSMidY(label.frame), NSMidY(popup.frame), 1);
		XCTAssertFalse(NSIntersectsRect(label.frame, popup.frame));
		XCTAssertTrue(NSContainsRect(popup.superview.bounds, popup.frame));
		XCTAssertLessThanOrEqual(label.intrinsicContentSize.width, NSWidth(label.frame));
	}
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	NSUserDefaults *original = [editor valueForKey:@"defaults"];
	[editor setValue:settings forKey:@"defaults"];
	@try {
		[settings setInteger:COLoopContinueReading forKey:@"LoopCheck"];
		[settings setBool:YES forKey:@"ReadSubFolder"];
		[editor co_loadGeneralSettings];
		XCTAssertEqual(opening.indexOfSelectedItem, 0);
		for (NSNumber *legacy in @[@YES, @NO]) {
			for (NSNumber *nested in @[@NO, @YES]) {
				[settings setBool:legacy.boolValue forKey:@"OpenImageFoldersAsBooks"];
				[settings setBool:nested.boolValue forKey:@"ReadSubFolder"];
				[editor co_loadGeneralSettings];
				XCTAssertEqual(opening.indexOfSelectedItem, legacy.boolValue ? 0 : 1);
				XCTAssertEqual(scope.indexOfSelectedItem, nested.boolValue ? 1 : 0);
				[scope selectItemAtIndex:nested.boolValue ? 0 : 1];
				[editor co_saveGeneralSettings];
				XCTAssertEqual(COStartsReadingFolders(settings), legacy.boolValue);
				XCTAssertEqual([settings boolForKey:@"ReadSubFolder"], !nested.boolValue);
				[opening selectItemAtIndex:legacy.boolValue ? 1 : 0];
				[editor co_saveGeneralSettings];
				XCTAssertEqual(COStartsReadingFolders(settings), !legacy.boolValue);
				XCTAssertEqual([settings boolForKey:@"ReadSubFolder"], !nested.boolValue);
				XCTAssertEqual([settings integerForKey:@"LoopCheck"], COLoopContinueReading);
			}
		}
	} @finally {
		[editor setValue:original forKey:@"defaults"];
		[editor co_loadGeneralSettings];
		[settings removePersistentDomainForName:suite];
	}
}

- (void)testReopeningHistoryDiscardsAnEditWhenRecentItemsAreDisabled
{
	PreferenceController *editor = [(id)NSApp.delegate valueForKey:@"prefController"];
	NSUserDefaults *original = [editor valueForKey:@"defaults"];
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	@try {
		[editor setValue:settings forKey:@"defaults"];
		[settings setInteger:0 forKey:@"OpenRecentLimit"];
		NSTextField *count = [editor valueForKey:@"numberOfOpenRecentTextField"];
		count.integerValue = 33;
		[editor co_loadHistorySettings];
		XCTAssertEqualObjects(count.stringValue, @"0");
	} @finally {
		[editor setValue:original forKey:@"defaults"];
		[editor co_loadHistorySettings];
		[settings removePersistentDomainForName:suite];
	}
}

- (void)testGeneralSettingsGroupNavigationAndHistoryWithoutOverlaps
{
	PreferenceController *editor = [(id)NSApp.delegate valueForKey:@"prefController"];
	NSView *opening = [[editor valueForKey:@"folderOpenPopUpButton"] superview];
	NSView *movement = [[editor valueForKey:@"loopPopUpButton"] superview];
	NSView *history = [[editor valueForKey:@"numberOfOpenRecentTextField"] superview];
	NSView *resume = [[editor valueForKey:@"goToLastPopUpButton"] superview];
	XCTAssertNotEqual(opening, movement);
	XCTAssertEqual([[editor valueForKey:@"imageScopePopUpButton"] superview], opening);
	XCTAssertEqual([[editor valueForKey:@"prevPageActionPopUpButton"] superview], movement);
	XCTAssertEqual([[editor valueForKey:@"openLastFolderCheck"] superview], history);
	XCTAssertEqual([[editor valueForKey:@"alwaysRememberLastCheck"] superview], resume);
	if (!opening || !history || !movement || !resume) return;
	for (NSView *group in @[opening, movement, history, resume]) {
		NSArray<NSView *> *views = group.subviews;
		for (NSUInteger i = 0; i < views.count; ++i) {
			NSView *control = views[i];
			XCTAssertTrue(NSContainsRect(group.bounds, control.frame), @"%@", control);
			for (NSUInteger j = 0; j < i; ++j)
				XCTAssertFalse(NSIntersectsRect(control.frame, views[j].frame), @"%@ / %@", control, views[j]);
			if (![control isKindOfClass:NSTextField.class]) continue;
			NSTextField *label = (NSTextField *)control;
			if (label.editable) continue;
			NSSize size = [label.cell cellSizeForBounds:NSMakeRect(0, 0, NSWidth(label.frame), CGFLOAT_MAX)];
			XCTAssertLessThanOrEqual(ceil(size.height), NSHeight(label.frame), @"%@", label.stringValue);
		}
	}
}

- (void)testGeneralSettingsShareOneDirectionAndSortOrderWithoutShuffle
{
	PreferenceController *editor = [(id)NSApp.delegate valueForKey:@"prefController"];
	NSBox *box = [editor valueForKey:@"readingBox"];
	[box layoutSubtreeIfNeeded];
	NSView *pane = box.contentView;
	NSGridView *grid = nil;
	for (NSView *view in pane.subviews) if ([view isKindOfClass:NSGridView.class]) grid = (NSGridView *)view;
	XCTAssertNotNil(grid);
	XCTAssertEqual(grid.numberOfRows, 3);
	XCTAssertEqual(grid.numberOfColumns, 3);
	NSButton *keep = [editor valueForKey:@"rememberBookSettingsCheck"];
	XCTAssertTrue(NSContainsRect(pane.bounds, grid.frame));
	XCTAssertFalse(NSIntersectsRect(grid.frame, keep.frame));
	NSTextField *threshold = [editor valueForKey:@"singleSettingTextField"];
	XCTAssertTrue([threshold isDescendantOf:[grid cellAtColumnIndex:1 rowIndex:1].contentView]);
	NSPoint point = NSMakePoint(NSMidX(threshold.bounds), NSMidY(threshold.bounds));
	XCTAssertEqual([pane hitTest:[threshold convertPoint:point toView:pane.superview]], threshold);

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
		NSPopUpButton *sort = (id)[grid cellAtColumnIndex:1 rowIndex:2].contentView;
		NSPopUpButton *order = (id)[grid cellAtColumnIndex:2 rowIndex:2].contentView;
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
	NSMenuItem *settings = COTestMenuItem(app, NSApp.delegate, @selector(preferences:));
	XCTAssertNotNil(settings);
	XCTAssertEqualObjects(settings.keyEquivalent, @",");
	XCTAssertEqual(settings.keyEquivalentModifierMask, NSEventModifierFlagCommand);
	NSInteger preferences = [app indexOfItem:settings];
	XCTAssertTrue(preferences >= 0 && preferences + 1 < app.numberOfItems && [app itemAtIndex:preferences + 1].isSeparatorItem);
	XCTAssertNotNil(COTestMenuItem(NSApp.helpMenu, NSApp.delegate, @selector(toggleShortcutGuide:)));
	XCTAssertEqual((id)NSApp.helpMenu.delegate, (id)NSApp.delegate);
	NSMenu *view = COTestViewerMenu(42);
	NSMenu *image = COTestViewerMenu(16);
	NSMenu *browse = COTestViewerMenu(19);
	NSMenu *go = COTestViewerMenu(COViewerForwardOnePage);
	NSMenu *bookmarks = COTestViewerMenu(COViewerNextBookmark);
	XCTAssertNotNil(view);
	XCTAssertNotNil(image);
	XCTAssertNotNil(browse);
	XCTAssertNotNil(go);
	XCTAssertNotNil(bookmarks);
	if (!view || !image || !browse || !go || !bookmarks) return;
	// Order is a separate layout assertion, never how we find a command.
	NSInteger viewIndex = [root indexOfItemWithSubmenu:view];
	XCTAssertGreaterThan(viewIndex, 0);
	XCTAssertEqual([root indexOfItemWithSubmenu:image], viewIndex + 1);
	XCTAssertEqual([root indexOfItemWithSubmenu:browse], viewIndex + 2);
	XCTAssertEqual([root indexOfItemWithSubmenu:go], viewIndex + 3);
	XCTAssertEqual([root indexOfItemWithSubmenu:bookmarks], viewIndex + 4);
	NSMutableArray *tags = [NSMutableArray array];
	for (NSMenuItem *item in go.itemArray) {
		if (item.isSeparatorItem || item.submenu) continue;
		XCTAssertEqual(item.action, @selector(performViewerMenuAction:));
		XCTAssertEqual(item.target, NSApp.delegate);
		[tags addObject:@(item.tag)];
	}
	XCTAssertEqualObjects(tags, (@[@0, @1, @2, @3, @5, @4, @21, @35, @36, @53, @54, @57, @(COViewerShowFolderItems), @58, @8, @9, @55, @56]));
	XCTAssertEqualObjects(go.delegate, NSApp.delegate);
	XCTAssertEqualObjects(bookmarks.delegate, NSApp.delegate);
	XCTAssertNil([go itemWithTag:59]);
	NSMenuItem *items = [go itemWithTag:COViewerShowFolderItems];
	XCTAssertEqualObjects(items.keyEquivalent, @"");
	XCTAssertEqualObjects(items.title, [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"]
		? @"フォルダブラウザを表示" : @"Show Folder Browser");
	XCTAssertNotNil(COTestMenuItem(view, NSApp.delegate, @selector(fitToScreen:)));
	XCTAssertNotNil(COTestMenuItem(view, NSApp.delegate, @selector(fitToScreenWidth:)));
	XCTAssertNotNil(COTestMenuItem(view, NSApp.delegate, @selector(noScale:)));
	XCTAssertNotNil(COTestMenuItem(view, NSApp.delegate, @selector(fitToScreenWidthDivide:)));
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
	NSMenu *go = COTestViewerMenu(COViewerForwardOnePage);
	XCTAssertNotNil(go);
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
	NSMenu *view = COTestViewerMenu(42);
	NSMenu *file = COTestMainMenuItem(@selector(open:)).menu;
	XCTAssertNotNil(COTestMenuItem(view, NSApp.delegate, @selector(fullscreen:)));
	XCTAssertNotNil(COTestMenuItem(file, NSApp.delegate, @selector(openTheLastPage:)));
	XCTAssertNotNil(COTestMenuItem(NSApp.windowsMenu, nil, @selector(performMiniaturize:)));
}

- (void)testMenuTitlesFollowTheViewerStateIndependentlyOfTheRunningApp
{
	Controller *viewer = [Controller new];
	MenuWindowStub *window = [MenuWindowStub new];
	[viewer setValue:window forKey:@"window"];
	NSMenuItem *fullscreen = [COTestMainMenuItem(@selector(fullscreen:)) copy];
	NSMenuItem *resume = [COTestMainMenuItem(@selector(openTheLastPage:)) copy];
	NSMenuItem *back = [[COTestViewerMenu(COViewerSwitchback) itemWithTag:COViewerSwitchback] copy];
	window.fullScreen = YES;
	[viewer setValue:@"/A.zip" forKey:@"currentBookPath"];
	[viewer validateMenuItem:fullscreen];
	[viewer validateMenuItem:resume];
	XCTAssertEqualObjects(fullscreen.title, NSLocalizedString(@"Exit Full Screen", @""));
	XCTAssertEqualObjects(resume.title, NSLocalizedString(@"Open the last page", @""));
	window.fullScreen = NO;
	[viewer setValue:nil forKey:@"currentBookPath"];
	[viewer validateMenuItem:fullscreen];
	[viewer validateMenuItem:resume];
	[viewer validateMenuItem:back];
	XCTAssertEqualObjects(fullscreen.title, NSLocalizedString(@"Enter Full Screen", @""));
	XCTAssertEqualObjects(resume.title, NSLocalizedString(@"Open Previous Item", @""));
	XCTAssertEqualObjects(back.title, NSLocalizedString(@"Switch Back to Checkpoint", @""));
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

static NSMenuItem *intervalItem(NSMenu *menu, id target, NSNumber *seconds)
{
	for (NSMenuItem *item in menu.itemArray) {
		if (item.target != target || item.action != @selector(changeSlideshowInterval:)) continue;
		if (seconds ? [item.representedObject isEqual:seconds] : !item.representedObject) return item;
	}
	return nil;
}

- (void)testSlideshowMenuConnectsIntervalCommandsInBrowse
{
	NSMenu *menu = [(id)NSApp.delegate valueForKey:@"intervalMenu"];
	XCTAssertEqual(menu.supermenu, COTestViewerMenu(19));
	XCTAssertNotNil(intervalItem(menu, NSApp.delegate, nil));
	XCTAssertNotNil(intervalItem(menu, NSApp.delegate, @5));
	NSMenuItem *custom = COTestMenuItem(menu, NSApp.delegate, @selector(customSlideshowInterval:));
	XCTAssertNotNil(custom);
	XCTAssertEqual(menu.itemArray.lastObject, custom);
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
	NSMenuItem *standard = intervalItem(menu, viewer, nil);
	NSMenuItem *preset = intervalItem(menu, viewer, @5);
	[menu update];
	XCTAssertTrue(standard.enabled);
	XCTAssertTrue(preset.enabled);
	XCTAssertGreaterThan(standard.title.length, 0U);
	XCTAssertEqual(standard.state, NSControlStateValueOn);
	XCTAssertEqual(preset.state, NSControlStateValueOff);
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
