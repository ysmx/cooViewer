#import <XCTest/XCTest.h>
#import "FilterPanelController.h"

@interface FilterArchiveTests : XCTestCase
@end

@implementation FilterArchiveTests

- (NSArray<NSString *> *)offeredFilterNames
{
	NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
	for (NSString *category in @[kCICategoryColorAdjustment, kCICategoryColorEffect, kCICategorySharpen, kCICategoryBlur])
		[names addObjectsFromArray:[CIFilter filterNamesInCategories:@[category, kCICategoryStillImage]]];
	return names.array;
}

static id COComparableValue(id value)
{
	if ([value isKindOfClass:[CIColor class]]) return [value stringRepresentation];
	if ([value isKindOfClass:[CIVector class]]) return [value stringRepresentation];
	return value;
}

- (void)assertFilters:(NSDictionary *)restored match:(NSDictionary *)expected
{
	XCTAssertEqualObjects([NSSet setWithArray:restored.allKeys], [NSSet setWithArray:expected.allKeys]);
	for (NSString *name in expected) {
		CIFilter *original = expected[name];
		for (NSString *key in original.inputKeys) {
			if ([key isEqualToString:kCIInputImageKey]) continue;
			XCTAssertEqualObjects(COComparableValue([restored[name] valueForKey:key]), COComparableValue([original valueForKey:key]), @"%@ %@", name, key);
		}
	}
}

// What the previous release wrote and read back.
- (NSDictionary *)legacyRoundTrip:(NSDictionary *)filters
{
	NSData *data = [NSKeyedArchiver archivedDataWithRootObject:[filters mutableCopy] requiringSecureCoding:NO error:nil];
	return [NSKeyedUnarchiver unarchivedObjectOfClass:[NSObject class] fromData:data error:nil];
}

// Every filter the panel offers must survive a save and the next launch.
- (void)testEveryOfferedFilterRoundTrips
{
	NSArray *names = [self offeredFilterNames];
	XCTAssertGreaterThan(names.count, 0);
	for (NSString *name in names) {
		CIFilter *filter = [CIFilter filterWithName:name];
		[filter setDefaults];
		NSDictionary *saved = @{name: filter};
		NSData *data = [FilterPanelController archiveForFilters:saved];
		XCTAssertNotNil(data, @"%@", name);
		[self assertFilters:[FilterPanelController filtersFromArchive:data] match:[self legacyRoundTrip:saved]];
	}
}

// Settings saved by earlier versions were archived without secure coding.
- (void)testSettingsFromEarlierVersionsStillLoad
{
	CIFilter *controls = [CIFilter filterWithName:@"CIColorControls"];
	[controls setDefaults];
	[controls setValue:@0.3 forKey:kCIInputSaturationKey];
	CIFilter *sepia = [CIFilter filterWithName:@"CISepiaTone"];
	[sepia setDefaults];
	[sepia setValue:@0.6 forKey:kCIInputIntensityKey];
	NSDictionary *saved = @{@"CIColorControls": controls, @"CISepiaTone": sepia};
	NSData *legacy = [NSKeyedArchiver archivedDataWithRootObject:[saved mutableCopy] requiringSecureCoding:NO error:nil];
	[self assertFilters:[FilterPanelController filtersFromArchive:legacy] match:saved];
}

- (void)testUnexpectedDataIsIgnored
{
	XCTAssertNil([FilterPanelController filtersFromArchive:nil]);
	XCTAssertNil([FilterPanelController filtersFromArchive:(NSData *)@"text"]);
	NSData *foreign = [NSKeyedArchiver archivedDataWithRootObject:@{@"x": [NSURL URLWithString:@"https://example.com"]} requiringSecureCoding:YES error:nil];
	XCTAssertNil([FilterPanelController filtersFromArchive:foreign]);
	NSData *text = [NSKeyedArchiver archivedDataWithRootObject:@"CIColorControls" requiringSecureCoding:YES error:nil];
	XCTAssertNil([FilterPanelController filtersFromArchive:text]);
	NSData *names = [NSKeyedArchiver archivedDataWithRootObject:@{@"CIColorControls": @"CIColorControls"} requiringSecureCoding:YES error:nil];
	XCTAssertNil([FilterPanelController filtersFromArchive:names]);
}

@end
