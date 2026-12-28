#import <XCTest/XCTest.h>
#import "COReaderInternal.h"
#import "PreferenceController.h"
#import "ThumbnailController.h"
#import "FullImagePanel.h"
#import "FullImageView.h"
#import "CustomImageView.h"
#import "cooViewer_Prefix.pch"

@interface Controller (KeyboardTesting)
- (void)applyInputBindings;
- (void)timeredRemoteButtonEvent:(NSString *)characters repeating:(BOOL)repeating;
- (void)openPageLoadDidFinish:(NSDictionary *)info;
@end

@protocol KeyboardRecording
+ (NSDictionary *)keyboardFields:(NSEvent *)event;
@end

@interface ShortcutImageView : CustomImageView
@property NSInteger scrollsToEnd;
@end

@implementation ShortcutImageView
- (BOOL)prev { return YES; }
- (void)scrollToLast { self.scrollsToEnd++; }
@end

@interface ShortcutOriginalView : FullImageView
@property NSPoint delta;
@end
@implementation ShortcutOriginalView
- (void)imageScroll:(NSPoint)point { self.delta = point; }
@end

// Record the dispatch while keeping real key handling, including mode overrides.
@interface ShortcutViewer : Controller
@property (nonatomic, strong) NSMutableArray<NSNumber *> *actions;
@property NSRange previousRange;
@property NSRange composedRange;
@end

@implementation ShortcutViewer
- (void)performViewerAction:(int)action binding:(NSDictionary *)binding slideshow:(BOOL)slideshow repeating:(BOOL)repeating
{
	[self.actions addObject:@(action)];
}
- (void)nextOriginal { [self.actions addObject:@0]; }
- (void)prevOriginal { [self.actions addObject:@1]; }
- (void)displayPreviousRange:(NSRange)range { self.previousRange = range; }
- (void)composeImage { self.composedRange = NSMakeRange([self co_firstImagePageIndex], 2); }
- (void)setSameFolderMenu {}
- (void)setOpenRecentMenu {}
@end

@interface ShortcutGrid : ThumbnailController
@property NSInteger lastAction;
@property NSInteger lastOrdinal;
@end

@implementation ShortcutGrid
- (BOOL)isVisible { return YES; }
- (void)browseGridAtOrdinal:(int)ordinal { self.lastOrdinal = ordinal; }
- (void)performGridAction:(NSInteger)action repeating:(BOOL)repeating
{
	self.lastAction = action;
}
@end

@interface KeyboardShortcutTests : XCTestCase
@property (nonatomic, strong) ShortcutViewer *viewer;
@property (nonatomic, strong) NSArray<NSArray<NSDictionary *> *> *groups;
@end

@implementation KeyboardShortcutTests

- (void)setUp
{
	[super setUp];
	self.viewer = [ShortcutViewer new];
	self.viewer.actions = [NSMutableArray array];
	self.groups = @[[PreferenceController defaultKeyArray], [PreferenceController defaultKeyArrayMode2],
					[PreferenceController defaultKeyArrayMode3]];
	[self.viewer setValue:self.groups[0] forKey:@"keyArray"];
	[self.viewer setValue:self.groups[1] forKey:@"keyArrayMode2"];
	[self.viewer setValue:self.groups[2] forKey:@"keyArrayMode3"];
}

- (NSEvent *)key:(NSString *)key flags:(NSEventModifierFlags)flags
{
	return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
		timestamp:0 windowNumber:0 context:nil characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:0];
}

- (NSEvent *)eventForBinding:(NSDictionary *)binding
{
	NSString *key = binding[@"key"];
	int mask = [binding[@"modifier"] intValue];
	NSEventModifierFlags flags = 0;
	if (mask & COKeyModifierShift) flags |= NSEventModifierFlagShift;
	if (mask & COKeyModifierOption) flags |= NSEventModifierFlagOption;
	if (mask & COKeyModifierControl) flags |= NSEventModifierFlagControl;
	if (mask & COKeyModifierCommand) flags |= NSEventModifierFlagCommand;
	if ((mask & COKeyModifierNumeric) || COKeyCharacterIsArrow([key characterAtIndex:0]))
		flags |= NSEventModifierFlagNumericPad;
	return [self key:key flags:flags];
}

- (void)testPreferencesCanRecordAndSaveEveryDefaultKeyboardCombination
{
	Class<KeyboardRecording> recorder = NSClassFromString(@"cooViewer.InputBindingEditor");
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	for (NSArray *group in self.groups) {
		NSMutableArray *edited = [NSMutableArray array];
		for (NSDictionary *binding in group) {
			if ([binding[@"modifier"] intValue] == 100) continue;
			NSDictionary *fields = [recorder keyboardFields:[self eventForBinding:binding]];
			XCTAssertNotNil(fields);
			if (fields) [edited addObject:fields];
		}
		[settings setObject:edited forKey:@"KeyArray"];
		NSArray *saved = [settings arrayForKey:@"KeyArray"];
		NSUInteger index = 0;
		for (NSDictionary *binding in group) {
			if ([binding[@"modifier"] intValue] == 100) continue;
			NSDictionary *recorded = saved[index++];
			XCTAssertEqualObjects(recorded[@"key"], binding[@"key"]);
			XCTAssertEqualObjects(recorded[@"modifier"], binding[@"modifier"]);
			XCTAssertEqualObjects([recorded[@"keyname"] lowercaseString], [binding[@"keyname"] lowercaseString]);
		}
		XCTAssertEqual(index, saved.count);
	}
	[settings removePersistentDomainForName:suite];
}

- (void)testDefaultKeysExcludeControlBookAndSubfolderShortcuts
{
	for (NSArray *group in self.groups) {
		for (NSDictionary *binding in group) {
			int mask = [binding[@"modifier"] intValue];
			if (mask != 4 && mask != 5) continue;
			XCTAssertFalse(([@[@"c", @"d", @"\uF700", @"\uF701"] containsObject:[binding[@"key"] lowercaseString]]));
		}
	}
}

- (void)testVerticalDefaultsAndBookNavigationRepeatSuppression
{
	NSDictionary *expected = @{@"down arrow":@8, @"up arrow":@9, @"shift+down arrow":@35, @"shift+up arrow":@36,
		@"option+up arrow":@55, @"option+down arrow":@56, @"command+down arrow":@57, @"command+up arrow":@58};
	NSMutableDictionary *actual = [NSMutableDictionary dictionary];
	for (NSDictionary *binding in self.groups.firstObject) {
		NSString *name = binding[@"keyname"];
		if ([name hasSuffix:@"up arrow"] || [name hasSuffix:@"down arrow"]) {
			actual[name] = binding[@"action"];
			XCTAssertFalse([binding[@"switchAction"] boolValue]);
		}
		if (!COIsBookNavigation([binding[@"action"] integerValue])) continue;
		NSEvent *event = [self eventForBinding:binding];
		[self.viewer keyAction:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:event.modifierFlags
			timestamp:0 windowNumber:0 context:nil characters:event.characters charactersIgnoringModifiers:event.charactersIgnoringModifiers
			isARepeat:YES keyCode:0]];
	}
	XCTAssertEqualObjects(actual, expected);
	XCTAssertEqual(self.viewer.actions.count, 0U);
}

- (void)testWASDMatchesArrowsInEveryDisplayModeAndReadingDirection
{
	NSArray *pairs = @[@[@"w", @"\uF700"], @[@"a", @"\uF702"], @[@"s", @"\uF701"], @[@"d", @"\uF703"]];
	for (int fit = 0; fit < 4; ++fit) {
		[self.viewer setValue:@(fit) forKey:@"fitScreenMode"];
		for (int mode = 0; mode < 4; ++mode) {
			[self.viewer setValue:@(mode) forKey:@"readMode"];
			for (NSArray<NSString *> *pair in pairs) {
				for (NSNumber *flags in @[@0, @(NSEventModifierFlagShift), @(NSEventModifierFlagOption)]) {
					NSEventModifierFlags mask = flags.unsignedIntegerValue;
					NSString *letter = mask == NSEventModifierFlagShift ? pair[0].uppercaseString : pair[0];
					[self.viewer.actions removeAllObjects];
					[self.viewer keyAction:[self key:pair[1] flags:mask | NSEventModifierFlagNumericPad]];
					[self.viewer keyAction:[self key:letter flags:mask]];
					XCTAssertEqual(self.viewer.actions.count, 2U);
					XCTAssertEqualObjects(self.viewer.actions.firstObject, self.viewer.actions.lastObject,
						@"%@ flags=%@ fit=%d mode=%d", letter, flags, fit, mode);
				}
			}
			[self.viewer.actions removeAllObjects];
			for (NSString *letter in @[@"z", @"x"]) [self.viewer keyAction:[self key:letter flags:0]];
			XCTAssertEqualObjects(self.viewer.actions, (@[@(mode % 2), @(1 - mode % 2)]));
		}
	}
}

- (void)testLeftHandShortcutsRemainAvailableAfterChangingDisplayMode
{
	for (int fit = 0; fit < 4; ++fit) {
		[self.viewer setValue:@(fit) forKey:@"fitScreenMode"];
		[self.viewer.actions removeAllObjects];
		for (NSString *key in @[@"q", @"e", @"Q", @"E", @"r", @"R", @"v", @"b", @"B", @"c"])
			[self.viewer keyAction:[self key:key flags:[key isEqual:key.uppercaseString] ? NSEventModifierFlagShift : 0]];
		for (NSString *key in @[@"b", @"c"])
			[self.viewer keyAction:[self key:key flags:NSEventModifierFlagOption]];
		XCTAssertEqualObjects(self.viewer.actions, (@[@58,@57,@16,@15,@19,@11,@42,@6,@7,@54,@10,@53]));
	}
}

- (void)testReadingModeAndSpreadChangesDoNotRepeat
{
	for (NSString *key in @[@"r", @"R", @"v"]) {
		NSEventModifierFlags flags = [key isEqual:@"R"] ? NSEventModifierFlagShift : 0;
		[self.viewer keyAction:[self key:key flags:flags]];
		[self.viewer keyAction:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
			timestamp:0 windowNumber:0 context:nil characters:key charactersIgnoringModifiers:key isARepeat:YES keyCode:0]];
	}
	XCTAssertEqualObjects(self.viewer.actions, (@[@19, @11, @42]));
}

- (void)testThumbnailNavigationUsesCommonKeysEvenWhenReaderIsZoomed
{
	ShortcutGrid *grid = [ShortcutGrid new];
	[grid setValue:self.viewer forKey:@"controller"];
	[self.viewer setValue:grid forKey:@"thumController"];
	[grid setPageKey:self.groups[0]];
	[self.viewer setValue:@2 forKey:@"fitScreenMode"];
	for (int mode = 0; mode < 2; ++mode) {
		[self.viewer setValue:@(mode) forKey:@"readMode"];
		NSDictionary *expected = @{@"a":@(mode), @"d":@(1-mode), @"w":@9, @"s":@8, @"q":@58, @"e":@57};
		for (NSString *key in expected) {
			grid.lastAction = -1;
			[grid action:[self key:key flags:0]];
			XCTAssertEqualObjects(@(grid.lastAction), expected[key], @"%@", key);
		}
	}
}

- (void)testGridDigitsUseTheKeypadFallbackOnlyWhenUnassigned
{
	ShortcutGrid *grid = [ShortcutGrid new];
	[grid setValue:self.viewer forKey:@"controller"];
	[self.viewer setValue:grid forKey:@"thumController"];
	[grid setPageKey:@[
		@{@"key":@"9", @"modifier":@0, @"action":@0},
		@{@"key":@"8", @"modifier":@8, @"action":@1},
		@{@"key":@"7", @"modifier":@8, @"action":@999},
		@{@"key":@"7", @"modifier":@8, @"action":@0},
		@{@"key":@"8", @"modifier":@2, @"action":@0}
	]];
	void (^check)(NSString *, NSEventModifierFlags, NSInteger, NSInteger) =
		^(NSString *key, NSEventModifierFlags flags, NSInteger ordinal, NSInteger action) {
			grid.lastOrdinal = grid.lastAction = -1;
			[grid action:[self key:key flags:flags]];
			XCTAssertEqual(grid.lastOrdinal, ordinal, @"%@ %lu", key, flags);
			XCTAssertEqual(grid.lastAction, action, @"%@ %lu", key, flags);
		};
	check(@"9", 0, 9, -1);
	check(@"9", NSEventModifierFlagNumericPad, 9, -1);
	check(@"8", NSEventModifierFlagNumericPad, -1, 1);
	check(@"7", NSEventModifierFlagNumericPad, -1, -1);
	check(@"9", NSEventModifierFlagOption, -1, -1);
	check(@"8", NSEventModifierFlagOption, -1, 0);
}

- (void)testOriginalImageUsesEditableActualSizeScrollKeysAndCommonPageKeys
{
	NSRect frame = NSMakeRect(0, 0, 300, 200);
	FullImagePanel *panel = [[FullImagePanel alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskTitled
		backing:NSBackingStoreBuffered defer:YES];
	NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
	ShortcutOriginalView *view = [[ShortcutOriginalView alloc] initWithFrame:frame];
	scroll.documentView = view;
	[panel.contentView addSubview:scroll];
	[panel setTarget:self.viewer];
	[self.viewer setValue:panel forKey:@"fullImagePanel"];
	[self.viewer applyInputBindings];
	for (NSArray *row in @[@[@"w",@0,@-20], @[@"a",@-20,@0], @[@"s",@0,@20], @[@"d",@20,@0]]) {
		view.delta = NSZeroPoint;
		[panel keyDown:[self key:row[0] flags:0]];
		XCTAssertTrue(NSEqualPoints(view.delta, NSMakePoint([row[1] intValue], [row[2] intValue])), @"%@", row[0]);
	}
	XCTAssertEqual(self.viewer.actions.count, 0U);
	[panel keyDown:[self key:@"z" flags:0]];
	[panel keyDown:[self key:@"x" flags:0]];
	XCTAssertEqualObjects(self.viewer.actions, (@[@0, @1]));
	[self.viewer setValue:@[@{@"key":@"j", @"modifier":@0, @"action":@31, @"value":@37}] forKey:@"keyArrayMode3"];
	[self.viewer applyInputBindings];
	[panel keyDown:[self key:@"j" flags:0]];
	XCTAssertTrue(NSEqualPoints(view.delta, NSMakePoint(0, 37)));
	[panel keyDown:[self key:@"a" flags:0]];
	XCTAssertEqualObjects(self.viewer.actions.lastObject, @0);
	XCTAssertEqual(self.viewer.actions.count, 3U);
	// A mode-only scroll override cannot take a common page key away from the separate window.
	[self.viewer setValue:@[@{@"key":@"z", @"modifier":@0, @"action":@31, @"value":@27}] forKey:@"keyArrayMode3"];
	[self.viewer applyInputBindings];
	view.delta = NSZeroPoint;
	[panel keyDown:[self key:@"z" flags:0]];
	XCTAssertTrue(NSEqualPoints(view.delta, NSZeroPoint));
	XCTAssertEqual(self.viewer.actions.count, 4U);
}

- (void)testDeleteAndBackspaceAreUnassignedUntilExplicitlyBound
{
	ShortcutGrid *grid = [ShortcutGrid new];
	[grid setValue:self.viewer forKey:@"controller"];
	[self.viewer setValue:grid forKey:@"thumController"];
	[grid setPageKey:self.groups[0]];
	grid.lastAction = -1;
	for (NSString *key in @[@"\177", @"\b"]) [grid action:[self key:key flags:0]];
	XCTAssertEqual(grid.lastAction, -1);
	[self.viewer setValue:nil forKey:@"thumController"];
	for (int fit = 0; fit < 4; fit++) {
		[self.viewer.actions removeAllObjects];
		[self.viewer setValue:@(fit) forKey:@"fitScreenMode"];
		for (NSString *key in @[@"\177", @"\b"]) [self.viewer keyAction:[self key:key flags:0]];
		XCTAssertEqual(self.viewer.actions.count, 0U, @"fit=%d", fit);
	}
	Class<KeyboardRecording> recorder = NSClassFromString(@"cooViewer.InputBindingEditor");
	NSMutableDictionary *binding = [[recorder keyboardFields:[self key:@"\177" flags:0]] mutableCopy];
	binding[@"action"] = @(COViewerParentFolder);
	NSArray *custom = [self.groups[0] arrayByAddingObject:binding];
	[self.viewer setValue:custom forKey:@"keyArray"];
	[grid setPageKey:custom];
	for (NSString *key in @[@"\177", @"\b"]) {
		[self.viewer keyAction:[self key:key flags:0]];
		[self.viewer setValue:grid forKey:@"thumController"];
		grid.lastAction = -1;
		[grid action:[self key:key flags:0]];
		XCTAssertEqual(grid.lastAction, COViewerParentFolder);
		[self.viewer setValue:nil forKey:@"thumController"];
	}
	XCTAssertEqualObjects(self.viewer.actions, (@[@(COViewerParentFolder), @(COViewerParentFolder)]));
}

- (void)testHoldingFourthColumnKeysDoesNotToggleReaderControlsAfterOpeningAPage
{
	for (NSString *key in @[@"o", @"l"]) {
		[self.viewer keyAction:[self key:key flags:0]];
		[self.viewer keyAction:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
			timestamp:0 windowNumber:0 context:nil characters:key charactersIgnoringModifiers:key isARepeat:YES keyCode:0]];
	}
	XCTAssertEqualObjects(self.viewer.actions, (@[@20, @34]));
}

- (void)testDefaultKeyboardBindingsAreUniqueWithinEachGroup
{
	for (NSArray *group in self.groups) {
		NSMutableSet *keys = [NSMutableSet set];
		for (NSDictionary *binding in group) {
			if ([binding[@"modifier"] intValue] == 100) continue;
			XCTAssertEqual([binding[@"key"] length], 1U);
			NSArray *pair = @[binding[@"key"], binding[@"modifier"]];
			XCTAssertFalse([keys containsObject:pair], @"Duplicate shortcut %@", binding[@"keyname"]);
			[keys addObject:pair];
		}
	}
}

- (void)testEveryDefaultShortcutDispatchesOnceInEachReadingAndFitMode
{
	for (int fit = 0; fit < 4; fit++) {
		[self.viewer setValue:@(fit) forKey:@"fitScreenMode"];
		NSArray *overrides = fit == 0 ? @[] : self.groups[MIN(fit, 2)];
		NSMutableDictionary *effective = [NSMutableDictionary dictionary];
		for (NSDictionary *binding in [self.groups[0] arrayByAddingObjectsFromArray:overrides]) {
			if ([binding[@"modifier"] intValue] == 100) continue;
			effective[@[binding[@"key"], binding[@"modifier"]]] = binding;
		}
		for (int mode = 0; mode < 4; mode++) {
			[self.viewer setValue:@(mode) forKey:@"readMode"];
			for (NSDictionary *binding in effective.allValues) {
				int action = [binding[@"action"] intValue];
				// Default mirrored pairs are next/previous, half steps and last/first.
				if (mode % 2 && [binding[@"switchAction"] boolValue]) action ^= 1;
				[self.viewer.actions removeAllObjects];
				[self.viewer keyAction:[self eventForBinding:binding]];
				XCTAssertEqualObjects(self.viewer.actions, @[@(action)], @"%@ fit=%d mode=%d", binding[@"keyname"], fit, mode);
			}
		}
	}
}

- (void)testOriginalImageKeepsBackspaceSeparateAndReservesSpaceInBothDirections
{
	NSRect frame = NSMakeRect(0, 0, 300, 200);
	FullImagePanel *panel = [[FullImagePanel alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskTitled
		backing:NSBackingStoreBuffered defer:YES];
	NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
	scroll.documentView = [[FullImageView alloc] initWithFrame:scroll.contentView.bounds];
	[panel.contentView addSubview:scroll];
	[panel setTarget:self.viewer];
	[self.viewer setValue:panel forKey:@"fullImagePanel"];
	[panel setPageKey:@[
		@{@"key":@"\b", @"modifier":@0, @"action":@0},
		@{@"key":@"\177", @"modifier":@0, @"action":@1},
		@{@"key":@" ", @"modifier":@0, @"action":@1},
		@{@"key":@" ", @"modifier":@1, @"action":@0}
	]];
	[panel keyDown:[self key:@"\b" flags:0]];
	[panel keyDown:[self key:@"\177" flags:0]];
	[panel keyDown:[self key:@" " flags:0]];
	[panel keyDown:[self key:@" " flags:NSEventModifierFlagShift]];
	XCTAssertEqualObjects(self.viewer.actions, (@[@0, @1, @0, @1]));
}

- (void)testThumbnailRemoteMenuUsesBaseAndKeepsItsButtonCode
{
	ShortcutGrid *grid = [ShortcutGrid new];
	[grid setValue:self.viewer forKey:@"controller"];
	[self.viewer setValue:grid forKey:@"thumController"];
	[grid setPageKey:@[
		@{@"key":@"\177", @"modifier":@100, @"action":@1},
		@{@"key":@"\b", @"modifier":@0, @"action":@5},
		@{@"key":@"\b", @"modifier":@100, @"action":@4}
	]];
	[grid appleRemoteAction:@"\b" repeating:NO];
	XCTAssertEqual(grid.lastAction, 4);
	XCTAssertFalse([grid canPerformGridAction:34]);
}

- (void)testDividedWidthRemoteMenuAndKeyboardBackspaceUseDifferentBindings
{
	[self.viewer setValue:@3 forKey:@"fitScreenMode"];
	[self.viewer setValue:@[
		@{@"key":@"\b", @"modifier":@100, @"action":@4},
		@{@"key":@"\177", @"modifier":@100, @"action":@5},
		@{@"key":@"\177", @"modifier":@0, @"action":@1}
	] forKey:@"keyArrayMode3"];
	[self.viewer timeredRemoteButtonEvent:@"\b" repeating:NO];
	[self.viewer keyAction:[self key:@"\b" flags:0]];
	XCTAssertEqualObjects(self.viewer.actions, (@[@4, @1]));
}

- (void)testOriginalImageUsesTheSameReadingDirectionAsTheViewer
{
	NSRect frame = NSMakeRect(0, 0, 300, 200);
	FullImagePanel *panel = [[FullImagePanel alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskTitled
		backing:NSBackingStoreBuffered defer:YES];
	NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
	scroll.documentView = [[FullImageView alloc] initWithFrame:frame];
	[panel.contentView addSubview:scroll];
	[panel setTarget:self.viewer];
	[self.viewer setValue:panel forKey:@"fullImagePanel"];
	[panel setPageKey:self.groups[0]];
	for (int mode = 0; mode < 4; mode++) {
		[self.viewer setValue:@(mode) forKey:@"readMode"];
		[self.viewer.actions removeAllObjects];
		[panel keyDown:[self key:@"z" flags:0]];
		[panel keyDown:[self key:@"x" flags:0]];
		XCTAssertEqualObjects(self.viewer.actions, (@[@(mode % 2), @(1 - mode % 2)]));
	}
}

- (void)testSwitchbackShortcutsIgnoreKeyRepeatsWithoutFallingThroughToOtherBindings
{
	NSEvent *(^press)(NSString *, NSEventModifierFlags, BOOL) = ^NSEvent *(NSString *key, NSEventModifierFlags flags, BOOL repeat) {
		return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
			timestamp:0 windowNumber:0 context:nil characters:flags ? @"ç" : key
			charactersIgnoringModifiers:key isARepeat:repeat keyCode:0];
	};
	for (int mode = 0; mode < 4; mode++) {
		[self.viewer setValue:@(mode) forKey:@"readMode"];
		[self.viewer.actions removeAllObjects];
		[self.viewer keyAction:press(@"c", NSEventModifierFlagOption, NO)];
		[self.viewer keyAction:press(@"c", NSEventModifierFlagOption, YES)];
		[self.viewer keyAction:press(@"c", 0, NO)];
		[self.viewer keyAction:press(@"c", 0, YES)];
		[self.viewer keyAction:press(@"c", 0, NO)];
		[self.viewer keyAction:press(@" ", 0, YES)];
		XCTAssertEqualObjects(self.viewer.actions, (@[@53, @54, @54, @0]));
	}
	[self.viewer.actions removeAllObjects];
	[self.viewer setValue:@1 forKey:@"fitScreenMode"];
	[self.viewer setValue:@[@{@"action":@54, @"key":@"z", @"modifier":@0}] forKey:@"keyArrayMode2"];
	[self.viewer keyAction:press(@"z", 0, NO)];
	[self.viewer keyAction:press(@"z", 0, YES)];
	XCTAssertEqualObjects(self.viewer.actions, (@[@54]));
}

- (void)testOriginalPDFNavigationTracksThePageThroughRasterizationAndStopsAtBothEnds
{
	NSString *path = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"pdf"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	Controller *viewer = [Controller new];
	FullImageView *view = [FullImageView new];
	FullImagePanel *panel = [FullImagePanel new];
	[viewer setValue:view forKey:@"fullImageView"];
	[viewer setValue:panel forKey:@"fullImagePanel"];
	[viewer setValue:@[@"1.pdf", @"2.pdf"] forKey:@"completeMutableArray"];
	[viewer setValue:[loader itemAtIndex:0] forKey:@"firstImage"];
	[viewer setValue:[loader itemAtIndex:1] forKey:@"secondImage"];
	[viewer setValue:@3 forKey:@"loopCheck"];
	[viewer setNextPageIndex:2];
	NSString *format = NSLocalizedString(@"Actual Size — %@", @"");
	NSString *first = [NSString localizedStringWithFormat:format, @"1.pdf"];
	NSString *second = [NSString localizedStringWithFormat:format, @"2.pdf"];
	[viewer displayOriginalPageAtIndex:1];
	XCTAssertEqualObjects(panel.title, second);
	XCTAssertNotNil(view.image);
	XCTAssertFalse([view.image isKindOfClass:COPDFImage.class]);
	[viewer nextOriginal];
	XCTAssertEqualObjects(panel.title, second);
	[viewer prevOriginal];
	XCTAssertEqualObjects(panel.title, first);
	XCTAssertFalse([view.image isKindOfClass:COPDFImage.class]);
	[viewer prevOriginal];
	XCTAssertEqualObjects(panel.title, first);
	[viewer nextOriginal];
	XCTAssertEqualObjects(panel.title, second);
	XCTAssertFalse([view.image isKindOfClass:COPDFImage.class]);
}

- (COImageLoader *)installSampleBook
{
	NSString *path = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"zip"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	[self.viewer setValue:loader forKey:@"imageLoader"];
	[self.viewer setValue:loader.pathArray forKey:@"completeMutableArray"];
	[self.viewer renewReadingSequence];
	XCTAssertEqual(self.viewer.readingSequence.items.count, 3U);
	return loader;
}

- (void)testBookmarksOutsideTheBookDoNotChangeThePageOrEnableNavigation
{
	[self installSampleBook];
	[self.viewer setNextPageIndex:2];
	[self.viewer setValue:@[@{@"page":@0}, @{@"page":@4}] forKey:@"bookmarkArray"];
	XCTAssertNil([self.viewer bookmarkPageForward:YES]);
	XCTAssertNil([self.viewer bookmarkPageForward:NO]);
	[self.viewer nextBookmark];
	[self.viewer backBookmark];
	NSMenuItem *item = [NSMenuItem new];
	item.representedObject = @4;
	[self.viewer goBookmark:item];
	XCTAssertEqual(self.viewer.nowPage, 2);
	[self.viewer setValue:@[@{@"page":@4}, @{@"page":@3}, @{@"page":@0}, @{@"page":@1}] forKey:@"bookmarkArray"];
	XCTAssertEqualObjects([self.viewer bookmarkPageForward:YES], @3);
	XCTAssertEqualObjects([self.viewer bookmarkPageForward:NO], @1);
}

- (void)testKeyEventsWithoutCharactersAreIgnored
{
	NSEvent *event = [self key:@"" flags:0];
	[self.viewer keyAction:event];
	XCTAssertEqual(self.viewer.actions.count, 0U);
	[[ThumbnailController new] action:event];
	[[FullImagePanel new] keyDown:event];
	Class<KeyboardRecording> recorder = NSClassFromString(@"cooViewer.InputBindingEditor");
	XCTAssertNil([recorder keyboardFields:event]);
}

- (void)testPageNumberBeforeTheFirstImageIsReady
{
	[self.viewer setValue:@YES forKey:@"numberSwitch"];
	[self.viewer setValue:@[@"first.png"] forKey:@"completeMutableArray"];
	XCTAssertNil([self.viewer pageTextFieldString]);
	[self.viewer setNextPageIndex:1];
	XCTAssertEqualObjects([self.viewer pageTextFieldString], @"#1/1 (first.png)");
}

- (void)testRestoringASpreadComposesTheSamePagesThatAreDisplayed
{
	COImageLoader *loader = [self installSampleBook];
	NSImage *first = [loader itemAtIndex:1 allowPlaceholder:NO];
	NSImage *second = [loader itemAtIndex:2 allowPlaceholder:NO];
	XCTAssertNotNil(first);
	XCTAssertNotNil(second);
	[self.viewer setValue:first forKey:@"firstImage"];
	[self.viewer setValue:second forKey:@"secondImage"];
	[self.viewer setValue:[NSMutableArray array] forKey:@"imageMutableArray"];
	[self.viewer setNextPageIndex:3];
	[self.viewer co_performSwitchSingle];
	XCTAssertFalse(self.viewer.hasSecondImage);
	[self.viewer co_performSwitchSingle];
	XCTAssertTrue(self.viewer.hasSecondImage);
	XCTAssertTrue(NSEqualRanges(self.viewer.composedRange, NSMakeRange(1, 2)));
	XCTAssertEqual(self.viewer.image1, first);
	XCTAssertEqual(self.viewer.image2, second);
	XCTAssertEqual(self.viewer.nowPage, 2);
}

- (void)testShiftSpaceOnlyScrollsToTheEndWhenAPageTurnSucceeds
{
	ShortcutImageView *view = [ShortcutImageView new];
	[self.viewer setValue:view forKey:@"imageView"];
	[self.viewer setValue:@[@"1.png", @"2.png"] forKey:@"completeMutableArray"];
	[self.viewer setValue:@2 forKey:@"readMode"];
	[self.viewer setValue:@3 forKey:@"loopCheck"];
	[self.viewer setValue:@1 forKey:@"prevPageMode"];
	[self.viewer setNextPageIndex:1];
	[self.viewer co_performPageUpAndPrevPage];
	XCTAssertEqual(view.scrollsToEnd, 0);
	[self.viewer setNextPageIndex:2];
	[self.viewer co_performPageUpAndPrevPage];
	XCTAssertTrue(NSEqualRanges(self.viewer.previousRange, NSMakeRange(0, 1)));
	XCTAssertEqual(view.scrollsToEnd, 1);
}

- (void)testOpeningThePreviousBookAtItsEndUsesTheDestinationReadingMode
{
	NSString *path = [[NSBundle bundleForClass:self.class] pathForResource:@"sample" ofType:@"zip"];
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil];
	XCTAssertEqual(loader.itemCount, 3);
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
	[settings setInteger:2 forKey:@"ReadMode"];
	[self.viewer setValue:settings forKey:@"defaults"];
	[self.viewer setValue:@0 forKey:@"readMode"];
	// Simulate the pending request whose result is about to arrive.
	[self.viewer setValue:@1 forKey:@"openPageLoadSequence"];
	[self.viewer setValue:@YES forKey:@"openPageLoadPending"];
	[self.viewer openPageLoadDidFinish:@{@"sequence":@1, @"path":path, @"loader":loader, @"parents":@[], @"last":@YES}];
	XCTAssertTrue(NSEqualRanges(self.viewer.previousRange, NSMakeRange(2, 1)));
	[settings removeObjectForKey:@"ReadMode"];
}
@end
