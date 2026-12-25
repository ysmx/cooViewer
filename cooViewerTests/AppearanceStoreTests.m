#import <XCTest/XCTest.h>
#import "COAppearanceStore.h"

@interface AppearanceStoreTests : XCTestCase
@end

@implementation AppearanceStoreTests

- (void)testLegacyAppearanceIsMigratedOnlyAfterDecodingTheExpectedClass
{
	// Actual typed streams from the old writer, kept independent of the SDK.
	NSDictionary *streams = @{
		@"Color": @"BAtzdHJlYW10eXBlZIHoA4QBQISEhAdOU0NvbG9yAISECE5TT2JqZWN0AIWEAWMBhARmZmZmg35nfD8Ag0ux3DwBhg==",
		@"Font": @"BAtzdHJlYW10eXBlZIHoA4QBQISEhAZOU0ZvbnQehIQITlNPYmplY3QAhYQBaRyEBVsyOGNdBgAAABQAAAD//kgAZQBsAHYAZQB0AGkAYwBhAIQBZg2EAWMAmAGYAJgAhg==",
		@"Wrong": @"BAtzdHJlYW10eXBlZIHoA4QBQISEhAhOU1N0cmluZwGEhAhOU09iamVjdACFhAErDWludmFsaWQgY2xhc3OG"
	};
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:suite];
	@try {
		for (NSString *key in streams)
			[store setObject:[[NSData alloc] initWithBase64EncodedString:streams[key] options:0] forKey:key];
		NSData *oldColor = [store dataForKey:@"Color"];
		NSData *oldFont = [store dataForKey:@"Font"];
		NSColor *color = COStoredColor(store, @"Color", nil);
		NSFont *font = COStoredFont(store, @"Font", nil);
		XCTAssertTrue([color isKindOfClass:NSColor.class]);
		XCTAssertEqualObjects(font.fontName, @"Helvetica");
		XCTAssertEqual(font.pointSize, 13);
		XCTAssertNotEqualObjects(oldColor, [store dataForKey:@"Color"]);
		XCTAssertNotEqualObjects(oldFont, [store dataForKey:@"Font"]);
		XCTAssertEqualObjects(COStoredColor(store, @"Color", nil), color);
		XCTAssertEqualObjects(COStoredFont(store, @"Font", nil), font);
		XCTAssertEqualObjects(COStoredColor(store, @"Font", NSColor.blackColor), NSColor.blackColor);
		NSData *wrong = [store dataForKey:@"Wrong"];
		XCTAssertEqualObjects(COStoredColor(store, @"Wrong", NSColor.blackColor), NSColor.blackColor);
		XCTAssertEqualObjects([store dataForKey:@"Wrong"], wrong);
		for (NSNumber *size in @[@0, @5, @25]) {
			NSData *broken = [oldColor subdataWithRange:NSMakeRange(0, size.unsignedIntegerValue)];
			[store setObject:broken forKey:@"Color"];
			XCTAssertEqualObjects(COStoredColor(store, @"Color", NSColor.blueColor), NSColor.blueColor);
			XCTAssertEqualObjects([store dataForKey:@"Color"], broken);
		}
		XCTAssertFalse(COStoreAppearance(store, @"Font", @"Helvetica"));
		XCTAssertEqualObjects(COStoredFont(store, @"Font", nil), font);
	} @finally {
		[store removePersistentDomainForName:suite];
	}
}
@end
