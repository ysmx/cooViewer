#import <XCTest/XCTest.h>

@interface MenuLocalizationTests : XCTestCase
@end

@implementation MenuLocalizationTests

- (NSDictionary *)stringsNamed:(NSString *)name localization:(NSString *)localization
{
	NSString *path = [[NSBundle mainBundle] pathForResource:name
										 ofType:@"strings"
									inDirectory:nil
							 forLocalization:localization];
	XCTAssertNotNil(path);
	return [NSDictionary dictionaryWithContentsOfFile:path];
}

- (void)testViewLookupMatchesLocalizedMainMenuTitle
{
	NSDictionary *expectedTitles = @{@"ja": @"表示", @"en": @"View"};
	for (NSString *localization in expectedTitles) {
		NSDictionary *localizable = [self stringsNamed:@"Localizable" localization:localization];

		XCTAssertEqualObjects([localizable objectForKey:@"View"],
						  [expectedTitles objectForKey:localization],
						  @"%@ localization must let runtime menu lookup find the View menu", localization);
	}
}

- (void)testFullscreenLookupMatchesLocalizedMainMenuItemTitle
{
	NSDictionary *expectedTitles = @{
		@"ja": @"フルスクリーンにする",
		@"en": @"Enter Full Screen"
	};
	for (NSString *localization in expectedTitles) {
		NSDictionary *localizable = [self stringsNamed:@"Localizable" localization:localization];

		XCTAssertEqualObjects([localizable objectForKey:@"Fullscreen"],
						  [expectedTitles objectForKey:localization],
						  @"%@ localization must let runtime menu lookup find the fullscreen item", localization);
	}
}

- (void)testSwitchbackUsesTheSameActionNamesInNavigationAndBothInputEditors
{
	// English is in the base nib. Check the actual menus loaded for this test run.
	BOOL ja = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	NSString *remember = ja ? @"チェックポイントを置く" : @"Place Checkpoint";
	NSString *back = ja ? @"チェックポイントにスイッチバック" : @"Switch Back to Checkpoint";
	XCTAssertEqualObjects(NSLocalizedString(@"Place Checkpoint", @""), remember);
	XCTAssertEqualObjects(NSLocalizedString(@"Switch Back to Checkpoint", @""), back);
	XCTAssertEqualObjects(NSLocalizedString(@"Input.Switchback", @""), ja ? @"スイッチバック" : @"Switchback");
	id preferences = [(id)NSApp.delegate valueForKey:@"prefController"];
	for (NSString *outlet in @[@"keyActions", @"mouseActions"]) {
		NSMenu *menu = [preferences valueForKey:outlet];
		NSMenu *navigation = [menu itemAtIndex:1].submenu;
		NSInteger tag = [outlet isEqualToString:@"keyActions"] ? 53 : 65;
		XCTAssertEqualObjects([navigation itemWithTag:tag].title, remember);
		XCTAssertEqualObjects([navigation itemWithTag:tag + 1].title, back);
	}
}

@end
