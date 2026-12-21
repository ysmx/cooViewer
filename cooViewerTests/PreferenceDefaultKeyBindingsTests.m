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
			XCTAssertEqual(common.count, [group isEqualToString:@"KeyArray"] ? 3U : 2U);
			XCTAssertEqualObjects([settings arrayForKey:group].firstObject, binding);
			BOOL rememberTaken = [binding[@"action"] intValue] == 53 || [binding[@"modifier"] intValue] == 2;
			NSDictionary *added = common[common.count - 2];
			XCTAssertEqualObjects(added[@"action"], rememberTaken ? @54 : @53);
			XCTAssertEqualObjects(added[@"key"], @"b");
			XCTAssertEqualObjects(added[@"modifier"], rememberTaken ? @0 : @2);
			XCTAssertEqualObjects(common.lastObject[@"action"], @55);
			[settings removePersistentDomainForName:suite];
		}
	}
}

- (void)testPeekMigrationAddsOnlyShiftBToAnExistingInstallationAndRespectsRemoval
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	[settings setBool:YES forKey:@"DidInstallSwitchbackKeyBindings"];
	[settings setObject:@[] forKey:@"KeyArray"]; // Both earlier bindings were removed.
	[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:settings];
	NSDictionary *peek = @{@"action": @55, @"keyname": @"shift+B", @"key": @"B", @"modifier": @1};
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], @[peek]);
	XCTAssertTrue([[PreferenceController defaultKeyArray] containsObject:peek]);
	[settings setObject:@[] forKey:@"KeyArray"];
	[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:settings];
	XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], @[]);
	[settings removePersistentDomainForName:suite];
}

- (void)testPeekMigrationHonorsCustomShortcutsInEveryMode
{
	for (NSString *group in @[@"KeyArray", @"KeyArrayMode2", @"KeyArrayMode3"]) {
		for (NSDictionary *binding in @[@{@"action":@1, @"key":@"B", @"modifier":@1},
									   @{@"action":@1, @"key":@"b", @"modifier":@1},
									   @{@"action":@55, @"key":@"k", @"modifier":@0}]) {
			NSString *suite = NSUUID.UUID.UUIDString;
			NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
			[settings setBool:YES forKey:@"DidInstallSwitchbackKeyBindings"];
			[settings setObject:@[] forKey:@"KeyArray"];
			[settings setObject:@[binding] forKey:group];
			NSArray *original = [settings arrayForKey:@"KeyArray"];
			[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:settings];
			XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], original);
			XCTAssertEqualObjects([settings arrayForKey:group], @[binding]);
			[settings removePersistentDomainForName:suite];
		}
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
