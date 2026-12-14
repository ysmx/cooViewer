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

@end
