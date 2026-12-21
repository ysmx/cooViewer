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
		@"ja": @"フルスクリーン／ウィンドウ切替",
		@"en": @"Toggle Fullscreen / Window"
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
	NSString *remember = ja ? @"ここを覚える" : @"Remember This Position";
	NSString *back = ja ? @"スイッチバック" : @"Switchback";
	NSString *peek = ja ? @"覚えたページを一時表示" : @"Peek at Remembered Pages";
	XCTAssertEqualObjects(NSLocalizedString(@"Remember This Position", @""), remember);
	XCTAssertEqualObjects(NSLocalizedString(@"Switchback", @""), back);
	XCTAssertEqualObjects(NSLocalizedString(@"Peek at Remembered Pages", @""), peek);
	id preferences = [(id)NSApp.delegate valueForKey:@"prefController"];
	for (NSString *outlet in @[@"keyPanelPopUpButton", @"mousePanelActionPopUpButton"]) {
		NSPopUpButton *popup = [preferences valueForKey:outlet];
		NSMenu *navigation = [popup.menu itemAtIndex:1].submenu;
		NSInteger tag = [outlet isEqualToString:@"keyPanelPopUpButton"] ? 53 : 65;
		XCTAssertEqualObjects([navigation itemWithTag:tag].title, remember);
		XCTAssertEqualObjects([navigation itemWithTag:tag + 1].title, back);
		if (tag == 53) XCTAssertEqualObjects([navigation itemWithTag:55].title, peek);
	}
}

@end
