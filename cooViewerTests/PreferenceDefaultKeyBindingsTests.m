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

- (void)testNewInstallationKeepsTheNewLayoutThroughLegacyMigrationsAndRelaunch
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	for (int launch = 0; launch < 2; launch++) {
		[PreferenceController installMissingKeyArraysInDefaults:settings];
		[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:settings];
		[PreferenceController migrateVerticalKeyBindingsIfNeededInDefaults:settings];
		[PreferenceController installHierarchyKeyBindingsIfNeededInDefaults:settings];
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
			[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:settings];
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

- (void)testMigrationAddsFullscreenBindingWhenFIsAvailable
{
	NSMutableArray *bindings = [NSMutableArray array];

	XCTAssertTrue([PreferenceController addDefaultFullscreenKeyBindingIfPossibleToArray:bindings]);
	XCTAssertEqualObjects([[bindings objectAtIndex:0] objectForKey:@"key"], @"f");
	XCTAssertEqual([[[bindings objectAtIndex:0] objectForKey:@"action"] intValue], 49);
}

- (void)testMigrationPreservesAnExistingFullscreenBinding
{
	NSMutableArray *bindings = [NSMutableArray arrayWithObject:
		@{@"action": @49, @"keyname": @"g", @"key": @"g", @"modifier": @0}];

	XCTAssertFalse([PreferenceController addDefaultFullscreenKeyBindingIfPossibleToArray:bindings]);
	XCTAssertEqual([bindings count], 1U);
	XCTAssertEqualObjects([[bindings objectAtIndex:0] objectForKey:@"key"], @"g");
}

- (void)testMigrationDoesNotOverrideAnotherActionAlreadyUsingF
{
	NSMutableArray *bindings = [NSMutableArray arrayWithObject:
		@{@"action": @12, @"keyname": @"f", @"key": @"f", @"modifier": @0}];

	XCTAssertFalse([PreferenceController addDefaultFullscreenKeyBindingIfPossibleToArray:bindings]);
	XCTAssertEqual([bindings count], 1U);
	XCTAssertEqual([[[bindings objectAtIndex:0] objectForKey:@"action"] intValue], 12);
}

- (void)testSwitchbackMigrationPreservesExistingKeysAndActionsAcrossModes
{
	for (NSString *group in @[@"KeyArray", @"KeyArrayMode2", @"KeyArrayMode3"]) {
		for (NSDictionary *binding in @[@{@"action":@12, @"key":@"B", @"modifier":@0},
									   @{@"action":@54, @"key":@"k", @"modifier":@0},
									   @{@"action":@12, @"key":@"b", @"modifier":@2},
									   @{@"action":@53, @"key":@"k", @"modifier":@0}]) {
			NSString *suite = NSUUID.UUID.UUIDString;
			NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
			[settings setObject:@[] forKey:@"KeyArray"];
			[settings setObject:@[binding] forKey:group];
			[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:settings];
			NSArray *common = [settings arrayForKey:@"KeyArray"];
			XCTAssertEqual(common.count, [group isEqualToString:@"KeyArray"] ? 2U : 1U);
			XCTAssertEqualObjects([settings arrayForKey:group].firstObject, binding);
			BOOL rememberTaken = [binding[@"action"] intValue] == 53 || [binding[@"modifier"] intValue] == 2;
			XCTAssertEqualObjects(common.lastObject[@"action"], rememberTaken ? @54 : @53);
			XCTAssertEqualObjects(common.lastObject[@"key"], @"b");
			XCTAssertEqualObjects(common.lastObject[@"modifier"], rememberTaken ? @0 : @2);
			[settings removePersistentDomainForName:suite];
		}
	}
}

- (void)testVerticalMigrationReplacesLegacyAliasesOnce
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	NSMutableArray *old = [NSMutableArray array];
	for (NSArray *row in @[@[@8,@6,@"c",@"\uF701",@35], @[@9,@7,@"d",@"\uF700",@36]]) {
		[old addObject:@{@"action":row[1], @"key":row[2], @"modifier":@0}];
		[old addObject:@{@"action":row[1], @"key":row[3], @"modifier":@0}];
		for (NSString *key in @[row[2],row[3]]) {
			[old addObject:@{@"action":row[0], @"key":key, @"modifier":@4}];
			[old addObject:@{@"action":row[4], @"key":key.uppercaseString, @"modifier":@5}];
		}
	}
	[settings setObject:old forKey:@"KeyArray"];
	[settings setObject:old forKey:@"KeyArrayMode2"];
	[PreferenceController migrateVerticalKeyBindingsIfNeededInDefaults:settings];
	NSArray *result = [settings arrayForKey:@"KeyArray"];
	XCTAssertEqualObjects([result valueForKey:@"action"], (@[@6,@8,@7,@9,@35,@36]));
	XCTAssertEqualObjects([result valueForKey:@"modifier"], (@[@0,@0,@0,@0,@1,@1]));
	XCTAssertEqualObjects([result valueForKey:@"key"], (@[@"c",@"\uF701",@"d",@"\uF700",@"\uF701",@"\uF700"]));
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArrayMode2"], old);
	[settings setObject:old forKey:@"KeyArray"];
	[PreferenceController migrateVerticalKeyBindingsIfNeededInDefaults:settings];
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], old);
	[settings removePersistentDomainForName:suite];
}

- (void)testVerticalMigrationPreservesReassignedKeys
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	NSArray *custom = @[@{@"action":@12, @"key":@"c", @"modifier":@4},
		@{@"action":@7, @"key":@"\uF700", @"modifier":@1}];
	[settings setObject:[custom arrayByAddingObject:@{@"action":@36, @"key":@"D", @"modifier":@5}] forKey:@"KeyArray"];
	[PreferenceController migrateVerticalKeyBindingsIfNeededInDefaults:settings];
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], custom);
	[settings removePersistentDomainForName:suite];
}

- (void)testHierarchyMigrationHonorsAllModesAndInstallsOnlyCommandUpForParent
{
	for (NSString *group in @[@"KeyArray", @"KeyArrayMode2", @"KeyArrayMode3"]) {
		NSString *suite = NSUUID.UUID.UUIDString;
		NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
		[settings setObject:@[] forKey:@"KeyArray"];
		NSArray *custom = @[@{@"action":@55, @"key":@"a", @"modifier":@0},
			@{@"action":@7, @"key":@"\uF701", @"modifier":@2}];
		[settings setObject:custom forKey:group];
		[PreferenceController installHierarchyKeyBindingsIfNeededInDefaults:settings];
		NSArray *common = [settings arrayForKey:@"KeyArray"];
		NSUInteger start = [group isEqual:@"KeyArray"] ? 2 : 0;
		XCTAssertEqualObjects([[settings arrayForKey:group] subarrayWithRange:NSMakeRange(0, 2)], custom);
		XCTAssertEqualObjects([[common subarrayWithRange:NSMakeRange(start, common.count - start)] valueForKey:@"action"], (@[@57, @58]));
		XCTAssertEqualObjects(common.lastObject[@"key"], @"\uF700");
		XCTAssertEqualObjects(common.lastObject[@"modifier"], @16);
		[settings setObject:@[] forKey:@"KeyArray"];
		[PreferenceController installHierarchyKeyBindingsIfNeededInDefaults:settings];
		XCTAssertEqual([settings arrayForKey:@"KeyArray"].count, 0U);
		[settings removePersistentDomainForName:suite];
	}
}

- (void)testHierarchyUpgradeRetiresOnlyTheOldCommonDeleteShortcutOnce
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	NSDictionary *up = @{@"action":@58, @"keyname":@"command+up arrow", @"key":@"\uF700", @"modifier":@16};
	NSDictionary *backspace = @{@"action":@58, @"keyname":@"delete", @"key":@"\177", @"modifier":@0};
	NSDictionary *custom = @{@"action":@7, @"key":@"k", @"modifier":@0};
	[settings setBool:YES forKey:@"DidInstallHierarchyKeyBindings"];
	[settings setObject:@[up, backspace, custom] forKey:@"KeyArray"];
	[settings setObject:@[up, backspace] forKey:@"KeyArrayMode2"];
	[settings setObject:@[backspace] forKey:@"KeyArrayMode3"];
	[PreferenceController installHierarchyKeyBindingsIfNeededInDefaults:settings];
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], (@[up, custom]));
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArrayMode2"], (@[up, backspace]));
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArrayMode3"], @[backspace]);
	[settings setObject:@[up, backspace] forKey:@"KeyArray"];
	[PreferenceController installHierarchyKeyBindingsIfNeededInDefaults:settings];
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], (@[up, backspace]));
	[settings removePersistentDomainForName:suite];
}

- (void)testHierarchyUpgradePreservesCustomizedParentAndDeleteShortcuts
{
	NSDictionary *up = @{@"action":@58, @"keyname":@"command+up arrow", @"key":@"\uF700", @"modifier":@16};
	NSDictionary *backspace = @{@"action":@58, @"keyname":@"delete", @"key":@"\177", @"modifier":@0};
	NSDictionary *custom = @{@"action":@58, @"keyname":@"k", @"key":@"k", @"modifier":@0};
	for (NSArray *bindings in @[@[backspace], @[custom, backspace], @[up, backspace, custom],
			@[up, @{@"action":@7, @"key":@"k", @"modifier":@0}, backspace],
			@[up, @{@"action":@7, @"keyname":@"delete", @"key":@"\177", @"modifier":@0}],
			@[up, @{@"action":@58, @"keyname":@"shift+delete", @"key":@"\177", @"modifier":@1}]]) {
		NSString *suite = NSUUID.UUID.UUIDString;
		NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
		[settings setBool:YES forKey:@"DidInstallHierarchyKeyBindings"];
		[settings setObject:bindings forKey:@"KeyArray"];
		[PreferenceController installHierarchyKeyBindingsIfNeededInDefaults:settings];
		XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], bindings);
		[settings removePersistentDomainForName:suite];
	}
}

- (void)testSwitchbackMigrationRunsOnceAndKeepsAUsersRemoval
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	NSArray *existing = @[@{@"action":@1, @"key":@"B", @"modifier":@1}];
	[settings setObject:existing forKey:@"KeyArray"];
	[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:settings];
	XCTAssertEqualObjects([[settings arrayForKey:@"KeyArray"] valueForKey:@"action"], (@[@1, @53, @54]));
	[settings setObject:existing forKey:@"KeyArray"];
	[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:settings];
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], existing);
	[settings removePersistentDomainForName:suite];
}

@end
