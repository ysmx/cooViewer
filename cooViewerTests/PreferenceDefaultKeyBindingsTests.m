#import <XCTest/XCTest.h>
#import "PreferenceController.h"

@class COSettingsCleanup;
@interface PreferenceController (CleanupTesting)
- (void)scheduleSettingsCleanup:(COSettingsCleanup *)job;
@end

@interface PreferenceController (LayoutTesting)
- (void)co_installAppearanceLayoutIfNeeded;
- (void)co_installLayoutMenus;
- (void)co_loadLayoutSettings;
- (void)co_saveLayoutSettings;
@end

@interface CleanupSchedulingProbe : PreferenceController
@property NSInteger steps;
@end

@implementation CleanupSchedulingProbe
- (void)disposeSettingMethod:(COSettingsCleanup *)job
{
	if (++self.steps == 1) [self scheduleSettingsCleanup:job];
}
@end

@interface PreferenceDefaultKeyBindingsTests : XCTestCase
@end

@implementation PreferenceDefaultKeyBindingsTests

- (void)testLayoutMenusFitTheAppearancePaneAndUseColumnFirstOrder
{
	PreferenceController *preferences = [(id)NSApp.delegate valueForKey:@"prefController"];
	[preferences co_installAppearanceLayoutIfNeeded];
	NSBox *box = [preferences valueForKey:@"layoutBox"];
	NSPopUpButton *shelf = [preferences valueForKey:@"shelfColumnsButton"];
	NSPopUpButton *columns = [preferences valueForKey:@"thumbnailColumnsButton"];
	NSPopUpButton *rows = [preferences valueForKey:@"thumbnailRowsButton"];
	XCTAssertEqualObjects([shelf.itemArray valueForKey:@"tag"], (@[@1, @3, @5]));
	XCTAssertEqualObjects([columns.itemArray valueForKey:@"tag"], (@[@1, @2, @3, @4, @5]));
	XCTAssertEqualObjects([rows.itemArray valueForKey:@"tag"], (@[@1, @2, @3]));
	if (!box || !shelf || !columns || !rows) return;
	[box layoutSubtreeIfNeeded];
	NSView *grid = shelf.superview;
	XCTAssertTrue(NSContainsRect(box.contentView.bounds, grid.frame), @"%@", NSStringFromRect(grid.frame));
	for (NSPopUpButton *menu in @[shelf, columns, rows]) {
		XCTAssertGreaterThan(menu.accessibilityLabel.length, 0U);
		XCTAssertFalse(NSIsEmptyRect(menu.frame));
		XCTAssertTrue(NSContainsRect(grid.bounds, menu.frame));
		for (NSMenuItem *item in menu.itemArray) XCTAssertEqualObjects(item.title, @(item.tag).stringValue);
		for (NSView *other in grid.subviews) {
			if (other != menu) XCTAssertFalse(NSIntersectsRect(other.frame, menu.frame));
		}
	}
	XCTAssertEqualWithAccuracy(NSMidX(shelf.frame), NSMidX(columns.frame), 1);
	XCTAssertLessThan(NSMaxX(columns.frame), NSMinX(rows.frame));
	XCTAssertEqualWithAccuracy(NSMidY(columns.frame), NSMidY(rows.frame), 1);
}

- (void)testLayoutDefaultsAndSavingPreserveIndependentDimensions
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	PreferenceController *preferences = [PreferenceController new];
	NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, 285, 87)];
	[preferences setValue:box forKey:@"layoutBox"];
	[preferences setValue:settings forKey:@"defaults"];
	[preferences co_installLayoutMenus];
	[preferences co_loadLayoutSettings];
	NSPopUpButton *shelf = [preferences valueForKey:@"shelfColumnsButton"];
	NSPopUpButton *columns = [preferences valueForKey:@"thumbnailColumnsButton"];
	NSPopUpButton *rows = [preferences valueForKey:@"thumbnailRowsButton"];
	XCTAssertEqual(shelf.selectedTag, 3);
	XCTAssertEqual(columns.selectedTag, 3);
	XCTAssertEqual(rows.selectedTag, 2);
	[settings setObject:@{@"column": @"4", @"row": @100} forKey:@"Thumbnail"];
	[settings setInteger:8 forKey:@"ShelfColumns"];
	[preferences co_loadLayoutSettings];
	XCTAssertEqual(shelf.selectedTag, 5);
	XCTAssertEqual(columns.selectedTag, 4);
	XCTAssertEqual(rows.selectedTag, 3);
	[shelf selectItemWithTag:5];
	[columns selectItemWithTag:2];
	[rows selectItemWithTag:3];
	XCTAssertEqualObjects([settings dictionaryForKey:@"Thumbnail"][@"row"], @100);
	[preferences co_saveLayoutSettings];
	[shelf selectItemWithTag:1];
	[columns selectItemWithTag:5];
	[rows selectItemWithTag:1];
	[preferences co_loadLayoutSettings];
	XCTAssertEqual(shelf.selectedTag, 5);
	XCTAssertEqual(columns.selectedTag, 2);
	XCTAssertEqual(rows.selectedTag, 3);
	XCTAssertEqualObjects([settings dictionaryForKey:@"Thumbnail"], (@{@"column": @2, @"row": @3}));
	[settings removePersistentDomainForName:suite];
}

- (void)testSettingsCleanupAdvancesInPreferencesModalLoop
{
	CleanupSchedulingProbe *probe = [CleanupSchedulingProbe new];
	[probe scheduleSettingsCleanup:nil];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1];
	while (probe.steps < 2 && deadline.timeIntervalSinceNow > 0) {
		[[NSRunLoop currentRunLoop] runMode:NSModalPanelRunLoopMode
								beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
	}
	XCTAssertEqual(probe.steps, 2);
}

- (void)testNewInstallationKeepsTheNewLayoutOnRelaunch
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	for (int launch = 0; launch < 2; launch++) {
		[PreferenceController installMissingKeyArraysInDefaults:settings];
		XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], [PreferenceController defaultKeyArray]);
		XCTAssertEqualObjects([settings arrayForKey:@"KeyArrayMode2"], [PreferenceController defaultKeyArrayMode2]);
		XCTAssertEqualObjects([settings arrayForKey:@"KeyArrayMode3"], [PreferenceController defaultKeyArrayMode3]);
	}
	[settings removePersistentDomainForName:suite];
}

- (void)testSavedShortcutsSurviveMissingOrEmptyZoomTables
{
	NSArray *saved = @[@{@"key":@"b", @"modifier":@0, @"action":@54},
		@{@"key":@"b", @"modifier":@2, @"action":@53},
		@{@"key":@"a", @"modifier":@0, @"action":@10},
		@{@"key":@"c", @"modifier":@0, @"action":@6},
		@{@"key":@"w", @"modifier":@0, @"action":@15},
		@{@"key":@"v", @"modifier":@0, @"action":@12}];
	for (NSString *empty in @[@"KeyArrayMode2", @"KeyArrayMode3"]) {
		NSString *suite = NSUUID.UUID.UUIDString;
		NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
		[settings setObject:saved forKey:@"KeyArray"];
		[settings setObject:@[] forKey:empty];
		NSString *missing = [empty isEqual:@"KeyArrayMode2"] ? @"KeyArrayMode3" : @"KeyArrayMode2";
		for (int launch = 0; launch < 2; launch++) {
			[PreferenceController installMissingKeyArraysInDefaults:settings];
			XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], saved);
			XCTAssertEqualObjects([settings arrayForKey:empty], @[]);
			NSArray *keys = [[settings arrayForKey:missing] valueForKey:@"key"];
			XCTAssertTrue([keys containsObject:@"\uF700"]);
			for (NSString *key in @[@"w",@"a",@"s",@"d"]) XCTAssertFalse([keys containsObject:key]);
		}
		[settings removePersistentDomainForName:suite];
	}
}

- (void)testDefaultBindingsContainFullscreenToggleOnF
{
	NSArray *bindings = [PreferenceController defaultKeyArray];
	NSPredicate *predicate = [NSPredicate predicateWithBlock:^BOOL(NSDictionary *binding, NSDictionary *bindingsByVariable) {
		return [[binding objectForKey:@"action"] intValue] == 49 &&
			[[binding objectForKey:@"key"] isEqualToString:@"f"] &&
			[[binding objectForKey:@"modifier"] intValue] == 0;
	}];

	XCTAssertEqual([[bindings filteredArrayUsingPredicate:predicate] count], 1U);
}

- (void)testIncompleteLayoutsDoNotAcquireUnrequestedKeysOnRelaunch
{
	for (NSString *key in @[@"f", @"c", @"b", @"v", @"\177", @"\uF700"]) {
		NSString *suite = NSUUID.UUID.UUIDString;
		NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
		NSArray *custom = @[@{@"key": key, @"action": @17, @"modifier": @0}];
		[settings setObject:@"1.7.9" forKey:@"Version"];
		[settings setObject:custom forKey:@"KeyArray"];
		[settings setObject:@[] forKey:@"KeyArrayMode2"];
		[settings setObject:@[] forKey:@"KeyArrayMode3"];
		for (int launch = 0; launch < 2; launch++) {
			[PreferenceController installMissingKeyArraysInDefaults:settings];
			XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], custom);
			XCTAssertNil([settings objectForKey:@"KeyboardBeforeNavigationShortcuts"]);
		}
		[settings removePersistentDomainForName:suite];
	}
}

@end
