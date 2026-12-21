#import <XCTest/XCTest.h>
#import "PreferenceController.h"

@class COSettingsCleanup;
@interface PreferenceController (CleanupTesting)
- (void)scheduleSettingsCleanup:(COSettingsCleanup *)job;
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

- (void)testInvalidBindingEditPreservesOriginalEntry
{
	PreferenceController *preferences = [PreferenceController new];
	NSDictionary *original = @{@"action": @49};
	NSMutableArray *bindings = [NSMutableArray arrayWithObject:original];
	[preferences setValue:original forKey:@"bindingBeingEdited"];
	[preferences setValue:[@{@"action": @(-1)} mutableCopy] forKey:@"lastInput"];
	[preferences setValue:bindings forKey:@"currentKeyArray"];
	[preferences keyPanelOk:nil];
	XCTAssertEqualObjects(bindings, (@[original]));
	[preferences setValue:bindings forKey:@"currentMouseArray"];
	[preferences mousePanelOk:nil];
	XCTAssertEqualObjects(bindings, (@[original]));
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

- (void)testHierarchyMigrationHonorsAllModesAndInstallsBothParentKeysOnlyOnce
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
		XCTAssertEqualObjects([[common subarrayWithRange:NSMakeRange(start, common.count - start)] valueForKey:@"action"], (@[@57, @58, @58]));
		[settings setObject:@[] forKey:@"KeyArray"];
		[PreferenceController installHierarchyKeyBindingsIfNeededInDefaults:settings];
		XCTAssertEqual([settings arrayForKey:@"KeyArray"].count, 0U);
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
