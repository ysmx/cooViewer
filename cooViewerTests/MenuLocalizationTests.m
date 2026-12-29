#import <XCTest/XCTest.h>
#import "MenuTestSupport.h"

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

- (void)testInitialMenuTitlesMatchBothLocalizations
{
	// English ships in the base nib. Inspect the source before AppKit can
	// replace any title through menu validation, even during app launch.
	NSString *root = @(__FILE__).stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
	NSURL *url = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"Resources/Base.lproj/MainMenu.xib"]];
	NSError *error = nil;
	NSXMLDocument *base = [[NSXMLDocument alloc] initWithContentsOfURL:url options:0 error:&error];
	XCTAssertNotNil(base, @"%@", error);
	if (!base) return;
	NSDictionary *ja = [self stringsNamed:@"MainMenu" localization:@"ja"];
	NSDictionary *english = [self stringsNamed:@"Localizable" localization:@"en"];
	NSDictionary *japanese = [self stringsNamed:@"Localizable" localization:@"ja"];
	NSDictionary *en = [NSDictionary dictionaryWithContentsOfFile:[root stringByAppendingPathComponent:@"Resources/en.lproj/MainMenu.strings"]];
	XCTAssertNotNil(en);
	for (NSArray<NSString *> *choice in @[
		@[@"folder-open-label-cell", @"Initial folder view:", @"フォルダの初期表示："],
		@[@"image-scope-label-cell", @"Image range:", @"画像の閲覧範囲："],
		@[@"image-scope-direct", @"Top-level images only", @"フォルダ直下の画像のみ"],
		@[@"image-scope-recursive", @"Include subfolders", @"サブフォルダ内の画像も含む"],
		@[@"folder-open-read", @"Start at First Image", @"先頭の画像から表示"],
		@[@"folder-open-browse", @"Show Folder Browser", @"フォルダブラウザを表示"],
		@[@"nav-item-71", @"Show Folder Browser", @"フォルダブラウザを表示"],
		@[@"4317", @"Show thumbnails on open", @"開くときにサムネイル一覧を表示"]
	]) {
		NSString *xpath = [NSString stringWithFormat:@"//*[@id='%@']/@title", choice[0]];
		NSString *key = [choice[0] stringByAppendingString:@".title"];
		XCTAssertEqualObjects([[base nodesForXPath:xpath error:&error] firstObject].stringValue, choice[1]);
		XCTAssertEqualObjects(en[key], choice[1]);
		XCTAssertEqualObjects(ja[key], choice[2]);
	}
	NSArray<NSXMLNode *> *popup = [base nodesForXPath:@"//*[@id='folder-open-cell']/@title" error:&error];
	XCTAssertEqualObjects(popup.firstObject.stringValue, @"Start at First Image");
	// XIB identifier, runtime string key, English, Japanese.
	for (NSArray<NSString *> *expected in @[
		@[@"1665", @"View", @"View", @"表示"],
		@[@"image-tools", @"Image", @"Image", @"画像"],
		@[@"1525", @"Browse", @"Browse", @"閲覧"],
		@[@"23", @"Minimize", @"Minimize", @"しまう"],
		@[@"1667", @"Fit to Screen", @"Fit to Screen", @"全体表示"],
		@[@"1668", @"Fit to Screen Width", @"Fit to Width", @"幅に合わせる"],
		@[@"1746", @"No Scale", @"Actual Size", @"実寸表示"],
		@[@"nav-item-42", @"ChangeViewMode", @"Cycle View Modes", @"ビューモードを切り替える"],
		@[@"nav-item-53", @"Place Checkpoint", @"Place Checkpoint", @"チェックポイントを置く"],
		@[@"nav-item-54", @"Switch Back to Checkpoint", @"Switch Back to Checkpoint", @"チェックポイントにスイッチバック"],
		@[@"interval-top", @"Slide Interval", @"Slide Interval", @"スライドの間隔"],
		@[@"1513", @"Open the last page", @"Return to Last Position", @"前回の位置に戻る"],
		@[@"926", @"Enter Full Screen", @"Enter Full Screen", @"フルスクリーンにする"],
	]) {
		NSString *xpath = [NSString stringWithFormat:@"//menuItem[@id='%@']/@title", expected[0]];
		NSArray<NSXMLNode *> *titles = [base nodesForXPath:xpath error:&error];
		XCTAssertEqual(titles.count, 1U, @"%@ %@", xpath, error);
		XCTAssertEqualObjects(titles.firstObject.stringValue, expected[2], @"Base %@", expected[0]);
		XCTAssertEqualObjects(ja[[expected[0] stringByAppendingString:@".title"]], expected[3], @"ja %@", expected[0]);
		XCTAssertEqualObjects(english[expected[1]], expected[2], @"en %@", expected[1]);
		XCTAssertEqualObjects(japanese[expected[1]], expected[3], @"ja %@", expected[1]);
	}
	XCTAssertNil([NSApp.mainMenu itemWithTitle:@"設定"]);
	XCTAssertNil([NSApp.mainMenu itemWithTitle:@"Setting"]);
}

- (void)testAlternativeMenuTitlesInBothLanguages
{
	NSDictionary *titles = @{
		@"Exit Full Screen": @"フルスクリーンを解除",
		@"Open Previous Item": @"前回の項目を開く",
		@"Switch Back to Previous Position": @"元の位置にスイッチバック",
		@"Unregister “%@”?": @"「%@」の登録を解除しますか？",
		@"Delete %ld Bookmarks": @"%ld件のブックマークを削除",
	};
	NSDictionary *english = [self stringsNamed:@"Localizable" localization:@"en"];
	NSDictionary *japanese = [self stringsNamed:@"Localizable" localization:@"ja"];
	for (NSString *key in titles) {
		XCTAssertEqualObjects(english[key], key, @"en %@", key);
		XCTAssertEqualObjects(japanese[key], titles[key], @"ja %@", key);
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
		NSInteger tag = [outlet isEqualToString:@"keyActions"] ? 53 : 65;
		NSMenu *navigation = nil;
		for (NSMenuItem *section in menu.itemArray) {
			if ([section.submenu itemWithTag:tag]) { navigation = section.submenu; break; }
		}
		XCTAssertNotNil(navigation);
		XCTAssertEqualObjects([navigation itemWithTag:tag].title, remember);
		XCTAssertEqualObjects([navigation itemWithTag:tag + 1].title, back);
	}
}

@end
