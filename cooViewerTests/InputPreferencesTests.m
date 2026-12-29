#import <XCTest/XCTest.h>
#import "PreferenceController.h"
#import "RemoteControl.h"

@interface Controller (InputPreferencesTesting)
- (void)remoteButton:(RemoteControlEventIdentifier)button pressedDown:(BOOL)down clickCount:(unsigned int)count;
- (BOOL)shouldReceiveRemoteInput;
@end

@protocol ShortcutChoiceTesting
- (void)presentWithMenu:(NSMenu *)menu defaults:(NSUserDefaults *)defaults;
@end

@protocol InputEventRecording
- (BOOL)consume:(NSEvent *)event;
@end

@interface InputTestDefaults : NSUserDefaults
@property NSUInteger bindingWrites;
@end

@implementation InputTestDefaults
- (void)setObject:(id)value forKey:(NSString *)key
{
	if ([key hasPrefix:@"KeyArray"] || [key hasPrefix:@"MouseArray"]) self.bindingWrites++;
	[super setObject:value forKey:key];
}
@end

@interface InputPreferencesTests : XCTestCase
@property (strong) PreferenceController *preferences;
@property (strong) NSUserDefaults *original;
@property (strong) InputTestDefaults *settings;
@property (copy) NSString *suite;
@property (strong) NSTabViewItem *previousTab;
@property (strong) NSView *pane;
@end

@implementation InputPreferencesTests
- (void)setUp
{
	[super setUp];
	self.preferences = [(id)NSApp.delegate valueForKey:@"prefController"];
	self.original = [self.preferences valueForKey:@"defaults"];
	self.suite = NSUUID.UUID.UUIDString;
	self.settings = [[InputTestDefaults alloc] initWithSuiteName:self.suite];
	NSMutableDictionary *fixture = self.original.dictionaryRepresentation.mutableCopy;
	[fixture removeObjectsForKeys:@[@"KeyboardTransition18", @"PendingKeyboardTransition18", @"KeyboardBeforeNavigationShortcuts",
									@"DidCheckNavigationShortcuts", @"ShowNavigationShortcutChanges"]];
	[self.settings setPersistentDomain:fixture forName:self.suite];
	[self.preferences setValue:self.settings forKey:@"defaults"];
	NSTabViewItem *input = [self.preferences valueForKey:@"inputTab"];
	self.previousTab = input.tabView.selectedTabViewItem;
	[input.tabView selectTabViewItem:input];
	for (NSString *prefix in @[@"KeyArray", @"MouseArray"]) {
		for (NSString *suffix in @[@"", @"Mode2", @"Mode3"]) {
			[self.settings setObject:@[] forKey:[prefix stringByAppendingString:suffix]];
		}
	}
}

- (void)tearDown
{
	[self.preferences setValue:self.original forKey:@"defaults"];
	[self.previousTab.tabView selectTabViewItem:self.previousTab];
	[self.settings removePersistentDomainForName:self.suite];
	[super tearDown];
}

- (NSControl *)find:(NSString *)identifier in:(NSView *)root
{
	for (NSView *view in root.subviews) {
		if ([view.identifier isEqualToString:identifier]) return (NSControl *)view;
		NSControl *nested = [self find:identifier in:view];
		if (nested) return nested;
	}
	return nil;
}

- (id)control:(NSString *)identifier
{
	NSControl *control = [self find:identifier in:self.pane.window.attachedSheet.contentView] ?: [self find:identifier in:self.pane];
	XCTAssertNotNil(control, @"%@", identifier);
	return control;
}

- (NSPanel<InputEventRecording> *)sheet
{
	return (NSPanel<InputEventRecording> *)self.pane.window.attachedSheet;
}

- (void)waitFor:(BOOL (^)(void))ready
{
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1.5];
	while (!ready() && deadline.timeIntervalSinceNow > 0) {
		[NSRunLoop.currentRunLoop runMode:NSModalPanelRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
	}
	XCTAssertTrue(ready(), @"App active %d, key %@, sheet %@ (key %d, visible %d, canBecomeKey %d)", NSApp.active, NSApp.keyWindow, self.sheet, self.sheet.keyWindow, self.sheet.visible, self.sheet.canBecomeKeyWindow);
}

- (void)click:(NSString *)identifier
{
	NSButton *button = [self control:identifier];
	XCTAssertTrue(button.enabled, @"%@", identifier);
	[button performClick:nil];
}

- (void)open:(NSString *)identifier
{
	// Dispatch from the requested control before spinning the run loop. A
	// panel left open by another action must not satisfy this expectation.
	XCTAssertNil(self.sheet, @"Opening %@ with %@ already attached", identifier, self.sheet.title);
	NSButton *button = [self control:identifier];
	XCTAssertTrue(button.enabled, @"%@", identifier);
	if (!button.enabled || self.sheet) return;
	XCTAssertTrue([button sendAction:button.action to:button.target], @"%@", identifier);
	[self waitFor:^BOOL{ return self.sheet.visible; }];
	XCTAssertEqual(self.sheet.sheetParent, self.pane.window);
	XCTAssertTrue(self.sheet.worksWhenModal);
	XCTAssertEqual(NSApp.modalWindow, self.pane.window);
}

- (void)end:(NSString *)identifier
{
	[self click:identifier];
	[self waitFor:^BOOL{ return self.sheet == nil; }];
}

- (NSEvent *)key:(NSString *)key flags:(NSEventModifierFlags)flags window:(NSWindow *)window
{
	return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0
		windowNumber:window.windowNumber context:nil characters:key charactersIgnoringModifiers:key
		isARepeat:NO keyCode:[key isEqualToString:@"\e"] ? 53 : [key isEqualToString:@"\r"] ? 36 : 0];
}

- (void)setNumber:(NSString *)number
{
	NSTextField *value = [self control:@"parameter"];
	value.stringValue = number;
	[value.delegate controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:value]];
}

- (void)filter:(NSString *)value
{
	NSSearchField *search = [self control:@"search"];
	search.stringValue = value;
	[search.delegate controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:search]];
}

- (void)select:(NSString *)identifier segment:(NSInteger)index
{
	NSSegmentedControl *control = [self control:identifier];
	control.selectedSegment = index;
	XCTAssertTrue([control sendAction:control.action to:control.target], @"%@", identifier);
	[self.pane layoutSubtreeIfNeeded];
	XCTAssertEqual(control.selectedSegment, index, @"%@", identifier);
}

- (void)chooseAction:(NSInteger)tag
{
	NSPopUpButton *popup = [self control:@"action"];
	XCTAssertTrue([popup selectItemWithTag:tag]);
	[popup sendAction:popup.action to:popup.target];
}

// A modal loop can unwind before its first turn. Cancel both callbacks
// on exit so the next panel cannot receive this panel's test interaction.
- (void)runModal:(void (^)(void))present timeout:(NSTimeInterval)seconds interact:(void (^)(NSWindow *))interact
{
	__block BOOL entered = NO;
	NSTimer *action = [NSTimer timerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
		entered = YES;
		interact(NSApp.modalWindow);
	}];
	NSTimer *timeout = [NSTimer timerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer) {
		XCTFail(@"Modal window did not close: %@", NSApp.modalWindow);
		[NSApp abortModal];
	}];
	[NSRunLoop.currentRunLoop addTimer:action forMode:NSModalPanelRunLoopMode];
	[NSRunLoop.currentRunLoop addTimer:timeout forMode:NSModalPanelRunLoopMode];
	@try {
		present();
	} @finally {
		[action invalidate];
		[timeout invalidate];
	}
	XCTAssertTrue(entered);
}

- (void)modal:(void (^)(void))body save:(BOOL)save
{
	self.settings.bindingWrites = 0;
	[self runModal:^{ [self.preferences preferences]; } timeout:12 interact:^(NSWindow *panel) {
		self.pane = [self.preferences valueForKey:@"inputView"];
		XCTAssertEqual(panel, self.pane.window);
		@try {
			[self select:@"devices" segment:0];
			[self select:@"modes" segment:0];
			body();
		} @finally {
			if (self.sheet) {
				XCTFail(@"Unexpected sheet still open");
				[self.pane.window endSheet:self.sheet returnCode:NSModalResponseCancel];
				[self waitFor:^BOOL{ return self.sheet == nil; }];
			}
			if (save) [self.preferences sheetOk:nil];
			else [self.preferences sheetCancel:nil];
		}
	}];
}

- (void)testOpeningAndSwitchingPanesWaitsForExplicitTextInput
{
	NSTabViewItem *input = [self.preferences valueForKey:@"inputTab"];
	NSTabView *tabs = input.tabView;
	[self modal:^{
		NSWindow *panel = tabs.window;
		NSSearchField *search = [self control:@"search"];
		XCTAssertNil(search.currentEditor);
		for (NSTabViewItem *item in tabs.tabViewItems) {
			if (item == input) continue;
			[search selectText:nil];
			XCTAssertNotNil(search.currentEditor);
			[tabs selectTabViewItem:item];
			XCTAssertFalse([panel.firstResponder isKindOfClass:NSText.class], @"%@", item.label);
			NSResponder *start = panel.firstResponder;
			[panel selectNextKeyView:nil];
			if ([item.identifier isEqual:@"appearance"] && !NSApp.isFullKeyboardAccessEnabled) {
				// The two font samples are previews, not editable fields.
				XCTAssertFalse([panel.firstResponder isKindOfClass:NSText.class]);
			} else {
				XCTAssertNotEqual(panel.firstResponder, start, @"%@", item.label);
				if (!NSApp.isFullKeyboardAccessEnabled)
					XCTAssertTrue([panel.firstResponder isKindOfClass:NSText.class], @"%@", item.label);
			}
			[tabs selectTabViewItem:input];
			XCTAssertNil(search.currentEditor);
			start = panel.firstResponder;
			[panel selectPreviousKeyView:nil];
			XCTAssertNotEqual(panel.firstResponder, start);
			if (!NSApp.isFullKeyboardAccessEnabled) XCTAssertNotNil(search.currentEditor);
		}
		[search selectText:nil];
	} save:NO];
	[self modal:^{
		NSSearchField *search = [self control:@"search"];
		XCTAssertNil(search.currentEditor);
		NSResponder *start = tabs.window.firstResponder;
		[tabs.window selectNextKeyView:nil];
		XCTAssertNotEqual(tabs.window.firstResponder, start);
		if (!NSApp.isFullKeyboardAccessEnabled) XCTAssertNotNil(search.currentEditor);
	} save:NO];
}

- (void)testNumberEntryRequiresFocusAndSurvivesPaneChangesUntilCancel
{
	[self.settings setInteger:740 forKey:@"SingleSetting"];
	NSTabViewItem *input = [self.preferences valueForKey:@"inputTab"];
	NSTextField *number = [self.preferences valueForKey:@"singleSettingTextField"];
	[self modal:^{
		[input.tabView selectTabViewItemWithIdentifier:@"reading"];
		NSEvent *digit = [self key:@"5" flags:0 window:number.window];
		[number.window sendEvent:digit];
		XCTAssertEqualObjects(number.stringValue, @"740");
		[number selectText:nil];
		[number.window sendEvent:digit];
		[input.tabView selectTabViewItem:input];
		[input.tabView selectTabViewItemWithIdentifier:@"reading"];
		XCTAssertEqualObjects(number.stringValue, @"5");
		XCTAssertNil(number.currentEditor);
		[input.tabView selectTabViewItem:input];
	} save:NO];
	XCTAssertEqual([self.settings integerForKey:@"SingleSetting"], 740);
}

- (void)testCommandFFindsInputBindingsOnlyInTheActivePane
{
	[self loadKeyboardDefaults];
	[self modal:^{
		NSTabViewItem *input = [self.preferences valueForKey:@"inputTab"];
		NSWindow *panel = input.tabView.window;
		NSSearchField *search = [self control:@"search"];
		NSEvent *find = [self key:@"f" flags:NSEventModifierFlagCommand window:panel];
		[input.tabView selectFirstTabViewItem:nil];
		XCTAssertFalse([panel performKeyEquivalent:find]);
		[input.tabView selectTabViewItem:input];
		NSEvent *filters = [self key:@"f" flags:NSEventModifierFlagCommand | NSEventModifierFlagShift window:panel];
		XCTAssertFalse([panel performKeyEquivalent:filters]);
		XCTAssertTrue([panel performKeyEquivalent:find]);
		NSTextView *field = (NSTextView *)search.currentEditor;
		XCTAssertNotNil(field);
		[field insertText:@"d" replacementRange:field.selectedRange];
		[field doCommandBySelector:@selector(moveDown:)];
		XCTAssertEqual(panel.firstResponder, [self control:@"binding.0.100.0"]);
		XCTAssertTrue([panel performKeyEquivalent:find]);
		XCTAssertNotNil(search.currentEditor);
		XCTAssertEqualObjects(search.stringValue, @"d");
		XCTAssertTrue(NSEqualRanges(search.currentEditor.selectedRange, NSMakeRange(0, 1)));
		[(NSTextView *)search.currentEditor doCommandBySelector:@selector(insertNewline:)];
		XCTAssertEqual(panel.firstResponder, [self control:@"binding.0.100.0"]);
		[self open:@"binding.0.100.0"];
		XCTAssertFalse([panel performKeyEquivalent:find]);
		[self click:@"trigger"];
		XCTAssertTrue([self.sheet consume:[self key:@"f" flags:NSEventModifierFlagCommand window:self.sheet]]);
		XCTAssertEqualObjects([[self control:@"recorded"] stringValue], @"⌘F");
		[self end:@"cancel"];
	} save:NO];
}

- (void)testHorizontalTabsGroupRelatedControls
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	XCTAssertEqual(tabs.window.toolbarStyle, NSWindowToolbarStylePreference);
	XCTAssertEqual(tabs.tabViewType, NSNoTabsNoBorder);
	XCTAssertEqual(tabs.numberOfTabViewItems, 6);
	NSToolbar *toolbar = tabs.window.toolbar;
	XCTAssertEqualObjects([toolbar.items valueForKey:@"itemIdentifier"], [tabs.tabViewItems valueForKey:@"identifier"]);
	NSRect initial = tabs.window.frame;
	NSTabViewItem *previous = tabs.selectedTabViewItem;
	for (NSToolbarItem *item in toolbar.items) {
		XCTAssertNotNil(item.image);
		XCTAssertTrue(item.image.isTemplate);
		XCTAssertTrue([NSApp sendAction:item.action to:item.target from:item]);
		XCTAssertEqualObjects(tabs.selectedTabViewItem.identifier, item.itemIdentifier);
		XCTAssertEqualObjects(toolbar.selectedItemIdentifier, item.itemIdentifier);
		XCTAssertEqualObjects(tabs.window.title, item.label);
		XCTAssertEqualWithAccuracy(NSMaxY(tabs.window.frame), NSMaxY(initial), 1);
		XCTAssertEqual(NSWidth(tabs.window.frame), NSWidth(initial));
	}
	[tabs selectTabViewItem:previous];
	NSArray *groups = @[
		@[@"folderOpenPopUpButton", @"imageScopePopUpButton", @"showThumbnailCheck", @"numberOfOpenRecentTextField"],
		@[@"readingBox", @"singleSettingTextField", @"slideshowTextField", @"prevPageActionPopUpButton"],
		@[@"layoutBox", @"loupeSizeTextField", @"fitOriginalCheck", @"hideMenubarCheck"],
		@[@"viewBackGroundColor", @"pageNumberFontButton", @"pageBarFontButton", @"pageBarReadedColor"]
	];
	for (NSUInteger i = 0; i < groups.count; ++i)
		for (NSString *key in groups[i])
			XCTAssertTrue([[self.preferences valueForKey:key] isDescendantOf:[tabs tabViewItemAtIndex:i].view], @"%@", key);
}

- (void)testUneditedRoundTripAndGeneralScrollSettings
{
	NSArray *keys = [PreferenceController defaultKeyArray];
	[self.settings setObject:keys forKey:@"KeyArray"];
	[self.settings setFloat:0 forKey:@"WheelSensitivity"];
	[self modal:^{
		NSSlider *slider = [self.preferences valueForKey:@"wheelSlider"];
		NSPopUpButton *previous = [self.preferences valueForKey:@"prevPageActionPopUpButton"];
		XCTAssertTrue(slider.hidden);
		[self select:@"devices" segment:1];
		XCTAssertFalse(slider.hidden);
		XCTAssertEqual(slider.controlSize, NSControlSizeRegular);
		XCTAssertEqual(slider.floatValue, 0);
		slider.floatValue = 1.5;
		[previous selectItemAtIndex:1];
	} save:YES];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
	XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArray"], keys);
	XCTAssertEqualWithAccuracy([self.settings floatForKey:@"WheelSensitivity"], 0.6, 0.001);
	XCTAssertEqual([self.settings integerForKey:@"PrevPageMode"], 1);
	[self modal:^{
		NSSlider *slider = [self.preferences valueForKey:@"wheelSlider"];
		XCTAssertEqualWithAccuracy(slider.floatValue, 1.5, 0.001);
		slider.floatValue = 0;
	} save:YES];
	XCTAssertEqual([self.settings floatForKey:@"WheelSensitivity"], 0);
}

- (void)testLocalizedDisplayOptionsPreserveStoredIndexes
{
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	NSArray *buffering = japanese ? @[@"旧方式", @"新方式"] : @[@"Old", @"New"];
	NSArray *quality = japanese ? @[@"標準", @"なし", @"低", @"高"] : @[@"Default", @"None", @"Low", @"High"];
	NSArray *scroll = japanese ? @[@"先頭", @"末尾"] : @[@"Top", @"Bottom"];
	[self.settings setInteger:1 forKey:@"BufferingMode"];
	[self.settings setInteger:2 forKey:@"Interpolation"];
	[self.settings setInteger:0 forKey:@"PrevPageMode"];
	[self modal:^{
		NSPopUpButton *mode = [self.preferences valueForKey:@"bufferingModePopUpButton"];
		NSPopUpButton *interpolation = [self.preferences valueForKey:@"interpolationPopUpButton"];
		NSPopUpButton *previous = [self.preferences valueForKey:@"prevPageActionPopUpButton"];
		XCTAssertEqualObjects(mode.itemTitles, buffering);
		XCTAssertEqualObjects(interpolation.itemTitles, quality);
		XCTAssertEqualObjects(previous.itemTitles, scroll);
		XCTAssertEqualObjects(mode.titleOfSelectedItem, buffering[1]);
		XCTAssertEqualObjects(interpolation.titleOfSelectedItem, quality[2]);
		XCTAssertEqualObjects(previous.titleOfSelectedItem, scroll[0]);
		[mode selectItemWithTitle:buffering[0]];
		[interpolation selectItemWithTitle:quality[3]];
		[previous selectItemWithTitle:scroll[1]];
	} save:YES];
	XCTAssertEqual([self.settings integerForKey:@"BufferingMode"], 0);
	XCTAssertEqual([self.settings integerForKey:@"Interpolation"], 3);
	XCTAssertEqual([self.settings integerForKey:@"PrevPageMode"], 1);
}

- (void)testInvalidDraftStaysInSheetUntilExplicitCancellation
{
	NSArray *original = @[@{@"key":@"a", @"modifier":@0, @"action":@13, @"value":@4, @"extra":@1}];
	[self.settings setObject:original forKey:@"KeyArray"];
	[self modal:^{
		[self open:@"binding.0.97.0"];
		NSTextField *value = [self control:@"parameter"];
		[self setNumber:@"-1"];
		XCTAssertFalse([[self control:@"apply"] isEnabled]);
		[self.preferences sheetOk:nil];
		XCTAssertEqual(value, [self control:@"parameter"]);
		[self end:@"cancel"];
		[self select:@"modes" segment:1];
		XCTAssertNil([self find:@"parameter" in:self.pane]);
	} save:YES];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
	XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArray"], original);
}

- (void)testKeyboardRecordingAndParentCancellation
{
	for (NSNumber *save in @[@NO, @YES]) {
		[self modal:^{
			[self open:@"add.53"];
			XCTAssertEqual([[self control:@"action"] selectedTag], 53);
			NSEvent *event = [self key:@"b" flags:NSEventModifierFlagOption window:self.sheet];
			XCTAssertFalse([self.sheet consume:event]);
			[self click:@"trigger"];
			XCTAssertFalse([self.sheet consume:[self key:@"z" flags:0 window:self.pane.window]]);
			XCTAssertTrue([self.sheet consume:event]);
			XCTAssertFalse([self.sheet consume:event]);
			[self end:@"apply"];
			XCTAssertEqual(self.settings.bindingWrites, 0U);
		} save:save.boolValue];
		XCTAssertEqual(self.settings.bindingWrites, save.unsignedIntegerValue);
	}
	NSDictionary *binding = [self.settings arrayForKey:@"KeyArray"].firstObject;
	XCTAssertEqualObjects(binding[@"keyname"], @"option+b");
	XCTAssertEqualObjects(binding[@"action"], @53);
}

- (void)testEscapeStopsRecordingBeforeClosingTheEditorAndFixedKeysStayReserved
{
	[self modal:^{
		[self open:@"add.0"];
		[self click:@"trigger"];
		XCTAssertTrue([self.sheet consume:[self key:@"1" flags:NSEventModifierFlagCommand window:self.sheet]]);
		XCTAssertEqualObjects([[self control:@"recorded"] stringValue], @"⌘1");
		XCTAssertFalse([[self control:@"apply"] isEnabled]);
		XCTAssertFalse([[self control:@"note"] isHidden]);
		[self click:@"trigger"];
		XCTAssertTrue([self.sheet consume:[self key:@"\e" flags:0 window:self.sheet]]);
		XCTAssertTrue(self.sheet.visible);
		XCTAssertFalse([self.sheet consume:[self key:@"z" flags:0 window:self.sheet]]);
		XCTAssertEqualObjects([[self control:@"recorded"] stringValue], @"⌘1");
		[self.sheet cancelOperation:nil];
		[self waitFor:^BOOL{ return self.sheet == nil; }];
	} save:YES];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
}

- (void)testKeyboardEditorRejectsFixedApplicationMenuShortcuts
{
	[self modal:^{
		[self open:@"add.0"];
		for (NSString *key in @[@"o", @"q", @",", @"h", @"F", @"z", @"Z"]) {
			NSEventModifierFlags flags = NSEventModifierFlagCommand;
			if ([key isEqual:@"F"] || [key isEqual:@"Z"]) flags |= NSEventModifierFlagShift;
			[self click:@"trigger"];
			XCTAssertTrue([self.sheet consume:[self key:key flags:flags window:self.sheet]]);
			XCTAssertFalse([[self control:@"apply"] isEnabled], @"%@", key);
			XCTAssertFalse([[self control:@"note"] isHidden]);
		}
		[self click:@"trigger"];
		XCTAssertTrue([self.sheet consume:[self key:@"i" flags:NSEventModifierFlagCommand window:self.sheet]]);
		XCTAssertTrue([[self control:@"apply"] isEnabled]);
		[self end:@"cancel"];
	} save:YES];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
}

- (void)testMultipleSpecialKeysInOneColumnRetainIndependentSettings
{
	NSArray *inputs = @[@"\t", @"\r", @" ", @"\b"];
	NSArray *codes = @[@9, @13, @32, @127];
	[self modal:^{
		for (NSUInteger i = 0; i < inputs.count; i++) {
			[self open:@"add.0"];
			[self click:@"trigger"];
			XCTAssertTrue([self.sheet consume:[self key:inputs[i] flags:0 window:self.sheet]]);
			if (i == 2) [self click:@"reverse"];
			[self end:@"apply"];
		}
		for (NSNumber *code in codes) {
			NSButton *key = [self control:[NSString stringWithFormat:@"binding.0.%@.0", code]];
			XCTAssertTrue([key.title containsString:@"⇄"] == (code.intValue == 32));
		}
	} save:YES];
	NSArray *saved = [self.settings arrayForKey:@"KeyArray"];
	XCTAssertEqualObjects([saved valueForKey:@"key"], (@[@"\t", @"\r", @" ", @"\177"]));
	XCTAssertEqualObjects(saved[2][@"switchAction"], @YES);
}

- (void)testPercentageEntryRejectsInvalidValuesAndAcceptsBothEndpoints
{
	[self modal:^{
		[self open:@"add.39"];
		[self click:@"trigger"];
		XCTAssertTrue([self.sheet consume:[self key:@"9" flags:0 window:self.sheet]]);
		for (NSString *invalid in @[@"-1", @"0.5", @"101", @""]) {
			[self setNumber:invalid];
			XCTAssertFalse([[self control:@"apply"] isEnabled]);
		}
		[self setNumber:@"0"];
		XCTAssertTrue([[self control:@"apply"] isEnabled]);
		[self setNumber:@"100"];
		[self end:@"apply"];
	} save:YES];
	XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArray"].firstObject[@"value"], @100);
}

- (void)testResetRequiresConfirmationAndRemainsPartOfTheParentDraft
{
	NSDictionary *remote = @{@"key":@"\010", @"modifier":@100, @"action":@53};
	NSDictionary *backspace = @{@"key":@"\177", @"modifier":@0, @"action":@58};
	[self.settings setObject:@[remote, backspace] forKey:@"KeyArray"];
	[self modal:^{
		XCTAssertEqualObjects([[self control:@"reset"] title], NSLocalizedString(@"Input.ResetShortcuts", @""));
		for (NSNumber *response in @[@(NSAlertSecondButtonReturn), @(NSAlertFirstButtonReturn)]) {
			[self click:@"reset"];
			[self waitFor:^BOOL{ return self.sheet.visible; }];
			XCTAssertEqual(self.sheet.sheetParent, self.pane.window);
			[self.pane.window endSheet:self.sheet returnCode:response.integerValue];
			[self waitFor:^BOOL{ return self.sheet == nil; }];
			XCTAssertEqual([self find:@"binding.0.122.0" in:self.pane] != nil, response.integerValue == NSAlertFirstButtonReturn);
			XCTAssertEqual([self find:@"binding.0.127.0" in:self.pane] != nil, response.integerValue == NSAlertSecondButtonReturn);
		}
		[self control:@"binding.0.63232.16"];
		[self control:@"binding.0.98.2"];
		[self control:@"binding.0.99.2"];
		[self control:@"binding.0.118.0"];
		[self select:@"modes" segment:3];
		[self control:@"binding.2.63234.0"];
		[self control:@"binding.2.97.0"];
		[self select:@"devices" segment:1];
		XCTAssertEqualObjects([[self control:@"reset"] title], NSLocalizedString(@"Input.ResetAssignments", @""));
		[self select:@"devices" segment:2];
		XCTAssertEqualObjects([[self control:@"reset"] title], NSLocalizedString(@"Input.ResetAssignments", @""));
		[self open:@"binding.0.8.100"];
		XCTAssertEqual([[self control:@"action"] selectedTag], 53);
		[self end:@"cancel"];
	} save:NO];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
	XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArray"], (@[remote, backspace]));
}

- (NSDictionary *)loadLegacyKeyboardWithAdditions:(NSArray *)additions
{
	NSURL *file = [[NSBundle bundleForClass:self.class] URLForResource:@"Keyboard-1.7.9" withExtension:@"json"];
	NSMutableDictionary *legacy = [[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:file] options:0 error:nil] mutableCopy];
	XCTAssertEqual(legacy.count, 3U);
	legacy[@"KeyArray"] = [legacy[@"KeyArray"] arrayByAddingObjectsFromArray:additions];
	for (NSString *key in legacy) [self.settings setObject:legacy[key] forKey:key];
	[self.settings setObject:@"1.7.9" forKey:@"Version"];
	for (NSString *key in @[@"DidCheckNavigationShortcuts", @"ShowNavigationShortcutChanges", @"KeyboardBeforeNavigationShortcuts",
		@"KeyboardTransition18", @"PendingKeyboardTransition18"]) [self.settings removeObjectForKey:key];
	return legacy;
}

- (void)presentLaunchChoice:(void (^)(NSWindow *panel))body
{
	self.settings.bindingWrites = 0;
	id<ShortcutChoiceTesting> choice = (id)[PreferenceController installMissingKeyArraysInDefaults:self.settings];
	XCTAssertNotNil(choice);
	if (!choice) return;
	XCTAssertEqual(self.settings.bindingWrites, 0U);
	[self runModal:^{
		[choice presentWithMenu:self.preferences.keyActions defaults:self.settings];
	} timeout:3 interact:^(NSWindow *panel) {
		XCTAssertEqualObjects(panel.identifier, @"shortcutMigration");
		// The XCTest host stays in the background. AppKit installs the default
		// button's Return equivalent in its key-window callback.
		if (!panel.isKeyWindow) [panel becomeKeyWindow];
		NSButton *apply = (id)[self find:@"migration.apply" in:panel.contentView];
		NSButton *keep = (id)[self find:@"migration.keep" in:panel.contentView];
		XCTAssertEqual(panel.defaultButtonCell, apply.cell);
		XCTAssertEqualObjects(apply.keyEquivalent, @"\r");
		XCTAssertNil(keep);
		XCTAssertEqualObjects(apply.title, NSLocalizedString(@"Input.Migrate", @""));
		XCTAssertEqualWithAccuracy(NSMidX(apply.frame), NSMidX(panel.contentView.bounds), 0.5);
		NSButton *box = (id)[self find:@"migration.carry" in:panel.contentView];
		NSView *group = (id)[self find:@"migration.customizations" in:panel.contentView];
		XCTAssertEqual(box.superview, group);
		if (box) {
			XCTAssertTrue(NSContainsRect(group.bounds, box.frame));
			XCTAssertLessThan(NSMinX(box.frame), 20);
		}
		XCTAssertTrue(NSContainsRect(panel.contentView.bounds, apply.frame));
		XCTAssertEqual(self.settings.bindingWrites, 0U);
		body(panel);
	}];
}

- (void)runLaunchChoice:(void (^)(NSWindow *panel))body
{
	[self presentLaunchChoice:body];
	XCTAssertNil([PreferenceController installMissingKeyArraysInDefaults:self.settings]);
}

- (void)restorePreviousKeyboardInSettings
{
	[self modal:^{
		[self open:@"restore"];
		[self.pane.window endSheet:self.sheet returnCode:NSAlertFirstButtonReturn];
		[self waitFor:^BOOL{ return self.sheet == nil; }];
	} save:YES];
}

- (NSDictionary *)loadMultipleConflicts
{
	NSArray *extras = @[@{@"key":@"n", @"modifier":@4, @"action":@0}, @{@"key":@"p", @"modifier":@4, @"action":@1},
						@{@"key":@"v", @"modifier":@0, @"action":@18}];
	NSMutableDictionary *legacy = [[self loadLegacyKeyboardWithAdditions:extras] mutableCopy];
	NSMutableArray *keys = [legacy[@"KeyArray"] mutableCopy];
	[keys filterUsingPredicate:[NSPredicate predicateWithFormat:@"key != 'w'"]];
	[keys addObject:@{@"key":@"w", @"modifier":@0, @"action":@54}];
	[self.settings setObject:keys forKey:@"KeyArray"];
	legacy[@"KeyArray"] = keys;
	return legacy;
}

- (void)assertOnlyNewDefaults
{
	NSDictionary *factory = PreferenceController.defaultKeyboardBindings;
	NSPredicate *keyboard = [NSPredicate predicateWithFormat:@"modifier != 100"];
	for (NSString *key in factory) {
		XCTAssertEqualObjects([[self.settings arrayForKey:key] filteredArrayUsingPredicate:keyboard],
		                      [factory[key] filteredArrayUsingPredicate:keyboard], @"%@", key);
	}
}

- (void)testCarryOffUsesFactoryForAllModesAndRetainsTheOriginalBackup
{
	NSDictionary *legacy = [self loadMultipleConflicts];
	[self runLaunchChoice:^(NSWindow *panel) {
		NSButton *box = (id)[self find:@"migration.carry" in:panel.contentView];
		NSButton *v = (id)[self find:@"migration.option.0.1" in:panel.contentView];
		NSButton *w = (id)[self find:@"migration.option.1.0" in:panel.contentView];
		XCTAssertEqual(box.state, NSControlStateValueOn);
		XCTAssertTrue(v && w && !v.hiddenOrHasHiddenAncestor && !w.hiddenOrHasHiddenAncestor);
		XCTAssertTrue([v isDescendantOf:box.superview]);
		XCTAssertTrue([w isDescendantOf:box.superview]);
		NSRect vBounds = [box.superview convertRect:v.bounds fromView:v];
		NSRect wBounds = [box.superview convertRect:w.bounds fromView:w];
		XCTAssertGreaterThan(NSMinY(vBounds), NSMaxY(box.frame));
		XCTAssertGreaterThan(NSMinY(wBounds), NSMaxY(vBounds));
		XCTAssertTrue(NSContainsRect(box.superview.bounds, wBounds));
		NSButton *wNew = (id)[self find:@"migration.option.1.1" in:panel.contentView];
		NSRect wNewBounds = [box.superview convertRect:wNew.bounds fromView:wNew];
		XCTAssertEqualWithAccuracy(NSMinX(vBounds), NSMinX(wNewBounds), 0.5);
		XCTAssertLessThan(NSMaxX(wBounds), NSMinX(wNewBounds));
		XCTAssertEqualWithAccuracy(NSMidY(wBounds), NSMidY(wNewBounds), 0.5);
		XCTAssertEqual([v hitTest:NSMakePoint(NSMidX(v.frame), NSMidY(v.frame))], v);
		NSRect before = [panel convertRectToScreen:[box convertRect:box.bounds toView:nil]];
		[v performClick:nil];
		[box performClick:nil];
		XCTAssertEqual(box.state, NSControlStateValueOff);
		XCTAssertTrue(v.hiddenOrHasHiddenAncestor && w.hiddenOrHasHiddenAncestor);
		XCTAssertLessThan(NSHeight(box.superview.bounds), NSMinY(vBounds));
		NSRect after = [panel convertRectToScreen:[box convertRect:box.bounds toView:nil]];
		XCTAssertEqualWithAccuracy(NSMidY(before), NSMidY(after), 1);
		[box performClick:nil];
		XCTAssertFalse(v.hiddenOrHasHiddenAncestor);
		XCTAssertEqual(v.state, NSControlStateValueOn);
		XCTAssertEqual(w.state, NSControlStateValueOn);
		[box performClick:nil];
		XCTAssertEqual(self.settings.bindingWrites, 0U);
		XCTAssertTrue([panel performKeyEquivalent:[self key:@"\r" flags:0 window:panel]]);
	}];
	[self assertOnlyNewDefaults];
	XCTAssertEqualObjects([self.settings dictionaryForKey:@"KeyboardTransition18"][@"original"], legacy);
	[self restorePreviousKeyboardInSettings];
	for (NSString *key in legacy)
		XCTAssertEqualObjects([self.settings arrayForKey:key], legacy[key]);
}

- (void)collectVisibleLabels:(NSView *)view into:(NSMutableArray *)labels
{
	if (view.hiddenOrHasHiddenAncestor) return;
	if ([view isKindOfClass:NSTextField.class]) [labels addObject:[(NSTextField *)view stringValue]];
	for (NSView *child in view.subviews) [self collectVisibleLabels:child into:labels];
}

- (void)testDroppingWidthOnlyCustomizationShowsKeyAndScopeBeforeApplying
{
	NSDictionary *legacy = [self loadLegacyKeyboardWithAdditions:@[]];
	NSDictionary *entry = @{@"key":@"j", @"modifier":@4, @"action":@13, @"value":@19};
	[self.settings setObject:[legacy[@"KeyArrayMode2"] arrayByAddingObject:entry] forKey:@"KeyArrayMode2"];
	[self runLaunchChoice:^(NSWindow *panel) {
		NSButton *box = (id)[self find:@"migration.carry" in:panel.contentView];
		XCTAssertEqual(box.state, NSControlStateValueOn);
		NSMutableArray *before = [NSMutableArray array], *after = [NSMutableArray array];
		[self collectVisibleLabels:panel.contentView into:before];
		[box performClick:nil];
		[self collectVisibleLabels:panel.contentView into:after];
		XCTAssertFalse([[before componentsJoinedByString:@" "] containsString:@"⌃J"]);
		XCTAssertTrue([[after componentsJoinedByString:@" "] containsString:@"⌃J"]);
		XCTAssertTrue([[after componentsJoinedByString:@" "] containsString:NSLocalizedString(@"Input.Width", @"")]);
		XCTAssertTrue([panel performKeyEquivalent:[self key:@"\r" flags:0 window:panel]]);
	}];
	XCTAssertFalse([[self.settings arrayForKey:@"KeyArrayMode2"] containsObject:entry]);
	[self restorePreviousKeyboardInSettings];
	XCTAssertTrue([[self.settings arrayForKey:@"KeyArrayMode2"] containsObject:entry]);
}

- (void)testLaunchEscapeLeavesThePanelAndDraftIntactUntilConfirmed
{
	for (NSInteger scenario = 0; scenario < 3; scenario++) {
		BOOL customized = scenario != 0, conflicts = scenario == 2;
		NSArray *extras = customized ? @[@{@"key":@"n", @"modifier":@4, @"action":@0}] : @[];
		NSDictionary *legacy = conflicts ? [self loadMultipleConflicts] : [self loadLegacyKeyboardWithAdditions:extras];
		__block BOOL confirmed = NO;
		__block NSTimer *confirmation;
		[self runLaunchChoice:^(NSWindow *panel) {
			NSButton *box = (id)[self find:@"migration.carry" in:panel.contentView];
			NSButton *standard = (id)[self find:@"migration.option.0.1" in:panel.contentView];
			NSButton *current = (id)[self find:@"migration.option.1.0" in:panel.contentView];
			XCTAssertEqual(box != nil, customized);
			XCTAssertEqual(standard != nil, conflicts);
			if (conflicts) [standard performClick:nil];
			else if (customized) [box performClick:nil];

			NSEvent *escape = [self key:@"\e" flags:0 window:panel];
			XCTAssertTrue([panel performKeyEquivalent:escape]);
			[panel sendEvent:escape];
			[panel cancelOperation:nil];
			// Give AppKit a chance to unwind the modal loop before pressing Return.
			confirmation = [NSTimer timerWithTimeInterval:0.03 repeats:NO block:^(NSTimer *timer) {
				XCTAssertEqual(NSApp.modalWindow, panel);
				XCTAssertTrue(panel.visible);
				XCTAssertEqual(self.settings.bindingWrites, 0U);
				XCTAssertNil([self.settings objectForKey:@"KeyboardTransition18"]);
				XCTAssertNil([self.settings objectForKey:@"PendingKeyboardTransition18"]);
				XCTAssertFalse([self.settings boolForKey:@"DidCheckNavigationShortcuts"]);
				if (customized) XCTAssertEqual(box.state, conflicts ? NSControlStateValueOn : NSControlStateValueOff);
				if (conflicts) {
					XCTAssertEqual(standard.state, NSControlStateValueOn);
					XCTAssertEqual(current.state, NSControlStateValueOn);
				}
				confirmed = YES;
				if (customized && !conflicts) [(NSButton *)[self find:@"migration.apply" in:panel.contentView] performClick:nil];
				else XCTAssertTrue([panel performKeyEquivalent:[self key:@"\r" flags:0 window:panel]]);
			}];
			[NSRunLoop.currentRunLoop addTimer:confirmation forMode:NSModalPanelRunLoopMode];
		}];
		[confirmation invalidate];
		XCTAssertTrue(confirmed, @"Esc dismissed the launch panel in scenario %ld", (long)scenario);
		if (!confirmed) continue;
		NSDictionary *history = [self.settings dictionaryForKey:@"KeyboardTransition18"];
		XCTAssertEqualObjects(history[@"original"], legacy);
		XCTAssertEqualObjects(history[@"usingPrevious"], @NO);
		if (conflicts) {
			NSArray *keys = [self.settings arrayForKey:@"KeyArray"];
			XCTAssertFalse(([keys containsObject:@{@"key":@"v", @"modifier":@0, @"action":@18}]));
			XCTAssertTrue(([keys containsObject:@{@"key":@"w", @"modifier":@0, @"action":@54}]));
			XCTAssertTrue([keys containsObject:extras.firstObject]);
		} else {
			[self assertOnlyNewDefaults];
		}
	}
}

- (void)testInterruptedLaunchLeavesTheMigrationAvailableOnNextLaunch
{
	for (NSNumber *response in @[@(NSModalResponseCancel), @(NSModalResponseAbort)]) {
		NSDictionary *legacy = [self loadMultipleConflicts];
		[self presentLaunchChoice:^(NSWindow *panel) {
			[(NSButton *)[self find:@"migration.carry" in:panel.contentView] performClick:nil];
			[NSApp stopModalWithCode:response.integerValue];
		}];
		XCTAssertEqual(self.settings.bindingWrites, 0U);
		XCTAssertNil([self.settings objectForKey:@"KeyboardTransition18"]);
		XCTAssertNil([self.settings objectForKey:@"PendingKeyboardTransition18"]);
		XCTAssertFalse([self.settings boolForKey:@"DidCheckNavigationShortcuts"]);
		for (NSString *key in legacy) XCTAssertEqualObjects([self.settings arrayForKey:key], legacy[key]);
		XCTAssertNotNil([PreferenceController installMissingKeyArraysInDefaults:self.settings]);
	}
}

- (void)testReapplyWithoutCustomizationsIsADraftUntilSettingsAreSaved
{
	NSDictionary *legacy = [self loadLegacyKeyboardWithAdditions:@[@{@"key":@"n", @"modifier":@4, @"action":@0}]];
	[self runLaunchChoice:^(NSWindow *panel) {
		XCTAssertTrue([panel performKeyEquivalent:[self key:@"\r" flags:0 window:panel]]);
	}];
	[self restorePreviousKeyboardInSettings];
	for (NSNumber *save in @[@NO, @YES]) {
		[self modal:^{
			[self open:@"restore"];
			[self click:@"migration.carry"];
			[self end:@"migration.apply"];
		} save:save.boolValue];
		if (!save.boolValue) {
			for (NSString *key in legacy) XCTAssertEqualObjects([self.settings arrayForKey:key], legacy[key]);
		}
	}
	[self assertOnlyNewDefaults];
}

- (void)testCarryToggleRestoresSelectedIndividualOverrides
{
	[self loadMultipleConflicts];
	[self runLaunchChoice:^(NSWindow *panel) {
		NSButton *box = (id)[self find:@"migration.carry" in:panel.contentView];
		[(NSButton *)[self find:@"migration.option.1.1" in:panel.contentView] performClick:nil];
		[box performClick:nil];
		[box performClick:nil];
		XCTAssertTrue([panel performKeyEquivalent:[self key:@"\r" flags:0 window:panel]]);
	}];
	NSArray *keys = [self.settings arrayForKey:@"KeyArray"];
	XCTAssertTrue(([keys containsObject:@{@"key":@"v", @"modifier":@0, @"action":@18}]));
	XCTAssertTrue(([keys containsObject:@{@"key":@"n", @"modifier":@4, @"action":@0}]));
	XCTAssertTrue(([keys containsObject:@{@"key":@"p", @"modifier":@4, @"action":@1}]));
	for (NSString *key in @[@"KeyArray", @"KeyArrayMode2", @"KeyArrayMode3"]) {
		NSPredicate *letter = [NSPredicate predicateWithFormat:@"key == 'w' AND modifier == 0"];
		NSArray *entries = [[self.settings arrayForKey:key] filteredArrayUsingPredicate:letter];
		XCTAssertEqual(entries.count, 1U);
		XCTAssertEqual([entries.firstObject[@"action"] intValue], [key isEqual:@"KeyArray"] ? 9 : 30);
	}
}

- (void)testReturnCarriesNonconflictingShortcutsAndOnlyReplacesExplicitConflicts
{
	NSArray *added = @[@{@"key":@"n",@"modifier":@4,@"action":@0}, @{@"key":@"p",@"modifier":@4,@"action":@1}];
	NSDictionary *custom = @{@"key":@"v",@"modifier":@0,@"action":@18};
	for (int scenario = 0; scenario < 3; scenario++) {
		BOOL collision = scenario > 0, useStandard = scenario == 2;
		NSArray *extras = collision ? [added arrayByAddingObject:custom] : added;
		NSDictionary *legacy = [self loadLegacyKeyboardWithAdditions:extras];
		[self runLaunchChoice:^(NSWindow *panel) {
			NSButton *current = (id)[self find:@"migration.option.0.0" in:panel.contentView];
			NSButton *standard = (id)[self find:@"migration.option.0.1" in:panel.contentView];
			XCTAssertEqual(current != nil, collision);
			XCTAssertNil([self find:@"migration.option.1.0" in:panel.contentView]);
			if (collision) {
				XCTAssertEqual(current.state, NSControlStateValueOn);
				XCTAssertEqual(standard.state, NSControlStateValueOff);
				if (useStandard) {
					[standard performClick:nil];
					XCTAssertEqual(current.state, NSControlStateValueOff);
					XCTAssertEqual(standard.state, NSControlStateValueOn);
				}
			}
			XCTAssertTrue([panel performKeyEquivalent:[self key:@"\r" flags:0 window:panel]]);
		}];
		NSArray *updated = [self.settings arrayForKey:@"KeyArray"];
		for (NSDictionary *extra in added) XCTAssertTrue([updated containsObject:extra]);
		XCTAssertEqual([updated containsObject:custom], collision && !useStandard);
		for (NSDictionary *row in updated) {
			if ([row[@"key"] isEqual:@"v"]) XCTAssertEqual([row[@"action"] intValue], collision && !useStandard ? 18 : 42);
		}
		XCTAssertTrue([[updated valueForKey:@"key"] containsObject:@"w"]);
		XCTAssertEqualObjects([self.settings dictionaryForKey:@"KeyboardTransition18"][@"original"], legacy);
	}
}

- (void)testSettingsEscapeCancelsReapplicationAndApplyRemainsADraftUntilOK
{
	NSDictionary *custom = @{@"key":@"v",@"modifier":@0,@"action":@18};
	NSDictionary *legacy = [self loadLegacyKeyboardWithAdditions:@[custom]];
	[self runLaunchChoice:^(NSWindow *panel) {
		XCTAssertTrue([panel performKeyEquivalent:[self key:@"\r" flags:0 window:panel]]);
	}];
	[self restorePreviousKeyboardInSettings];
	for (NSString *key in legacy) XCTAssertEqualObjects([self.settings arrayForKey:key], legacy[key]);
	for (NSNumber *save in @[@NO, @YES]) {
		[self modal:^{
			NSButton *restore = [self control:@"restore"];
			XCTAssertEqualObjects(restore.title, NSLocalizedString(@"Input.ApplyUpdate", @""));
			for (NSString *choice in @[@"escape", @"migration.keep", @"migration.apply"]) {
				[self open:@"restore"];
				NSButton *current = [self control:@"migration.option.0.0"];
				XCTAssertEqual(current.state, NSControlStateValueOn);
				if ([choice isEqual:@"escape"]) {
					[self click:@"migration.option.0.1"];
					XCTAssertTrue([self.sheet performKeyEquivalent:[self key:@"\e" flags:0 window:self.sheet]]);
					[self waitFor:^BOOL{ return self.sheet == nil; }];
				} else {
					[self end:choice];
				}
				BOOL applied = [choice isEqual:@"migration.apply"];
				XCTAssertEqualObjects(restore.title, NSLocalizedString(applied ? @"Input.RestorePrevious" : @"Input.ApplyUpdate", @""));
				XCTAssertEqual([self find:@"binding.0.99.2" in:self.pane] != nil, applied);
				XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArray"], legacy[@"KeyArray"]);
			}
		} save:save.boolValue];
		if (!save.boolValue) XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArray"], legacy[@"KeyArray"]);
	}
	NSArray *now = [self.settings arrayForKey:@"KeyArray"];
	XCTAssertNotEqualObjects(now, legacy[@"KeyArray"]);
	XCTAssertTrue([now containsObject:custom]);
	XCTAssertNil([PreferenceController installMissingKeyArraysInDefaults:self.settings]);
}

- (void)testMigratedKeyboardRestoresOnlyAfterSavingSettings
{
	NSDictionary *legacy = [self loadLegacyKeyboardWithAdditions:@[]];
	[self runLaunchChoice:^(NSWindow *panel) {
		XCTAssertNil([self find:@"migration.option.0.0" in:panel.contentView]);
		XCTAssertTrue([panel performKeyEquivalent:[self key:@"\r" flags:0 window:panel]]);
	}];
	XCTAssertEqualObjects([self.settings dictionaryForKey:@"KeyboardTransition18"][@"original"], legacy);
	NSArray *current = [self.settings arrayForKey:@"KeyArray"];
	XCTAssertNotEqualObjects(current, legacy[@"KeyArray"]);
	for (NSNumber *save in @[@NO, @YES]) {
		XCTAssertFalse([self.settings boolForKey:@"ShowNavigationShortcutChanges"]);
		[self modal:^{
			NSButton *restore = [self control:@"restore"];
			XCTAssertFalse(restore.hidden);
			NSButton *reset = [self control:@"reset"];
			for (NSButton *button in @[restore, reset]) {
				XCTAssertEqual(button.controlSize, NSControlSizeRegular);
				XCTAssertEqualWithAccuracy(button.font.pointSize, NSFont.systemFontSize, 0.01);
				XCTAssertTrue(NSContainsRect(self.pane.bounds, button.frame));
				XCTAssertGreaterThanOrEqual(NSWidth(button.frame), button.intrinsicContentSize.width);
				XCTAssertGreaterThanOrEqual(NSHeight(button.frame), button.intrinsicContentSize.height);
			}
			XCTAssertLessThan(NSMaxX(restore.frame), NSMinX(reset.frame));
			[self select:@"devices" segment:1];
			XCTAssertTrue(restore.hidden);
			[self select:@"devices" segment:2];
			XCTAssertTrue(restore.hidden);
			[self select:@"devices" segment:0];
			XCTAssertFalse(restore.hidden);
			for (NSNumber *response in @[@(NSAlertSecondButtonReturn), @(NSAlertFirstButtonReturn)]) {
				[self click:@"restore"];
				[self waitFor:^BOOL{ return self.sheet.visible; }];
				[self.pane.window endSheet:self.sheet returnCode:response.integerValue];
				[self waitFor:^BOOL{ return self.sheet == nil; }];
				BOOL restored = response.integerValue == NSAlertFirstButtonReturn;
				XCTAssertEqual([self find:@"binding.0.127.0" in:self.pane] != nil, restored);
				XCTAssertEqual([self find:@"binding.0.99.2" in:self.pane] != nil, !restored);
			}
			XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArray"], current);
		} save:save.boolValue];
		if (!save.boolValue) XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArray"], current);
	}
	XCTAssertFalse([self.settings boolForKey:@"ShowNavigationShortcutChanges"]);
	[PreferenceController installMissingKeyArraysInDefaults:self.settings];
	for (NSString *key in legacy) XCTAssertEqualObjects([self.settings arrayForKey:key], legacy[key]);
}

- (void)testResetAndSaveReplacesOnlyTheKeyboardAcrossAllModes
{
	NSDictionary *remote = @{@"key":@"\010", @"modifier":@100, @"action":@53};
	NSArray *mouse = @[@{@"button":@2, @"modifier":@0, @"action":@12}];
	[self.settings setObject:@[remote, @{@"key":@"b", @"modifier":@2, @"action":@53}] forKey:@"KeyArray"];
	[self.settings setObject:mouse forKey:@"MouseArray"];
	[self modal:^{
		[self click:@"reset"];
		[self waitFor:^BOOL{ return self.sheet.visible; }];
		[self.pane.window endSheet:self.sheet returnCode:NSAlertFirstButtonReturn];
		[self waitFor:^BOOL{ return self.sheet == nil; }];
	} save:YES];
	NSPredicate *keyboard = [NSPredicate predicateWithFormat:@"modifier != 100"];
	NSArray *common = [self.settings arrayForKey:@"KeyArray"];
	XCTAssertEqualObjects([common filteredArrayUsingPredicate:keyboard],
		[[PreferenceController defaultKeyArray] filteredArrayUsingPredicate:keyboard]);
	XCTAssertEqualObjects([common filteredArrayUsingPredicate:[NSCompoundPredicate notPredicateWithSubpredicate:keyboard]], (@[remote]));
	XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArrayMode2"], [PreferenceController defaultKeyArrayMode2]);
	XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArrayMode3"], [PreferenceController defaultKeyArrayMode3]);
	XCTAssertEqualObjects([self.settings arrayForKey:@"MouseArray"], mouse);
}

- (void)recordClickWithRightButton:(BOOL)right flags:(NSEventModifierFlags)flags
{
	[self click:@"trigger"];
	NSControl *pad = [self control:@"recorded"];
	NSPoint point = [pad convertPoint:NSMakePoint(8, 8) toView:nil];
	NSArray *types = right ? @[@(NSEventTypeRightMouseDown), @(NSEventTypeRightMouseUp)] :
		@[@(NSEventTypeLeftMouseDown), @(NSEventTypeLeftMouseUp)];
	for (NSNumber *type in types) {
		NSEvent *event = [NSEvent mouseEventWithType:type.integerValue location:point modifierFlags:flags
			timestamp:0 windowNumber:self.sheet.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
		XCTAssertTrue([self.sheet consume:event]);
	}
}

- (void)testContextClicksStayLockedAcrossModesAndAllowAnAdditionalShortcut
{
	NSArray *legacy = @[@{@"button":@1, @"modifier":@0, @"action":@59},
						@{@"button":@0, @"modifier":@4, @"action":@6}];
	[self.settings setObject:legacy forKey:@"MouseArray"];
	[self.settings setObject:legacy forKey:@"MouseArrayMode2"];
	NSString *secondary = NSLocalizedString(@"Input.SecondaryClick", @"");
	NSString *control = NSLocalizedString(@"Input.ControlClick", @"");
	[self modal:^{
		[self select:@"devices" segment:1];
		for (int layer = 0; layer < 3; layer++) {
			[self select:@"modes" segment:layer];
			NSTextField *right = [self control:[@"fixed." stringByAppendingString:secondary]];
			NSTextField *ctrl = [self control:[@"fixed." stringByAppendingString:control]];
			XCTAssertTrue([right isKindOfClass:NSTextField.class]);
			XCTAssertTrue([ctrl isKindOfClass:NSTextField.class]);
			XCTAssertTrue([right.accessibilityLabel containsString:NSLocalizedString(@"Input.Fixed", @"")]);
			CGFloat center = NSMidY([[self control:@"label.59"] frame]);
			for (NSTextField *label in @[right, ctrl]) {
				XCTAssertEqualWithAccuracy(NSMinY(label.frame) + label.intrinsicContentSize.height / 2, center, 1);
				XCTAssertGreaterThanOrEqual(NSWidth(label.frame), label.intrinsicContentSize.width);
			}
			XCTAssertFalse(NSIntersectsRect(right.frame, ctrl.frame));
			XCTAssertFalse(NSIntersectsRect(ctrl.frame, [[self control:@"add.59"] frame]));
			XCTAssertNil(([self find:[NSString stringWithFormat:@"binding.%d.1.0", layer] in:self.pane]));
			XCTAssertNil(([self find:[NSString stringWithFormat:@"binding.%d.0.4", layer] in:self.pane]));
		}
		[self filter:@"control"];
		[self control:[@"fixed." stringByAppendingString:control]];
		XCTAssertNil([self find:[@"fixed." stringByAppendingString:secondary] in:self.pane]);
		[self filter:@""];
		[self select:@"modes" segment:1];
		[self open:@"add.6"];
		[self recordClickWithRightButton:YES flags:0];
		XCTAssertFalse([[self control:@"apply"] isEnabled]);
		XCTAssertTrue([[self control:@"conflict"] isHidden]);
		NSString *message = [NSString stringWithFormat:NSLocalizedString(@"Input.Reserved", @""), secondary];
		XCTAssertEqualObjects([[self control:@"note"] stringValue], message);
		[self recordClickWithRightButton:YES flags:NSEventModifierFlagCommand];
		XCTAssertTrue([[self control:@"apply"] isEnabled]);
		XCTAssertEqualObjects([[self control:@"recorded"] stringValue], [@"⌘" stringByAppendingString:secondary]);
		XCTAssertEqualObjects([[self control:@"apply"] title], NSLocalizedString(@"Input.New", @""));
		[self end:@"apply"];
		[self open:@"binding.1.1.16"];
		XCTAssertEqualObjects([[self control:@"remove"] title], NSLocalizedString(@"Input.Delete", @""));
		[self end:@"remove"];
		[self open:@"add.59"];
		[self recordClickWithRightButton:NO flags:NSEventModifierFlagControl];
		XCTAssertFalse([[self control:@"apply"] isEnabled]);
		XCTAssertTrue([[self control:@"conflict"] isHidden]);
		[self recordClickWithRightButton:YES flags:NSEventModifierFlagOption];
		[self end:@"apply"];
		[self open:@"binding.1.1.2"];
		XCTAssertEqual([[self control:@"action"] selectedTag], 59);
		[self recordClickWithRightButton:YES flags:0];
		XCTAssertFalse([[self control:@"apply"] isEnabled]);
		[self end:@"cancel"];
	} save:YES];
	XCTAssertEqualObjects([self.settings arrayForKey:@"MouseArray"], legacy);
	NSArray *updated = [self.settings arrayForKey:@"MouseArrayMode2"];
	XCTAssertEqualObjects(updated, ([legacy arrayByAddingObject:@{@"button":@1, @"modifier":@2, @"action":@59}]));
	XCTAssertEqual(self.settings.bindingWrites, 1U);
}

- (void)testMouseRecordingAndInvalidValuePreservesOriginal
{
	[self modal:^{
		[self select:@"devices" segment:1];
		[self open:@"add.5"];
		[self recordClickWithRightButton:NO flags:0];
		[self end:@"apply"];
	} save:YES];
	NSArray *original = [self.settings arrayForKey:@"MouseArray"];
	XCTAssertEqualObjects(original.firstObject[@"button"], @0);
	XCTAssertEqualObjects(original.firstObject[@"value"], @10);
	[self modal:^{
		[self select:@"devices" segment:1];
		[self open:@"binding.0.0.0"];
		[self setNumber:@"1.5"];
		XCTAssertFalse([[self control:@"apply"] isEnabled]);
		[self end:@"cancel"];
		[self select:@"devices" segment:0];
	} save:YES];
	XCTAssertEqualObjects([self.settings arrayForKey:@"MouseArray"], original);
}

- (void)testRemoteButtonOverridesRecordingAndRestore
{
	Controller *viewer = (Controller *)NSApp.delegate;
	[self.settings setObject:@[@{@"key":@"\010", @"modifier":@100, @"action":@1}] forKey:@"KeyArray"];
	[self modal:^{
		[self select:@"devices" segment:2];
		for (NSNumber *code in @[@2, @4, @64, @32, @8, @16]) {
			for (int layer = 1; layer <= 2; layer++) {
				[self control:[NSString stringWithFormat:@"add.%d.%@", layer, code]];
			}
		}
		[self open:@"add.2.8"];
		[self chooseAction:1];
		[self end:@"apply"];
		[self open:@"binding.2.8.100"];
		XCTAssertFalse([viewer shouldReceiveRemoteInput]);
		[[self control:@"trigger"] performClick:nil];
		XCTAssertTrue([viewer shouldReceiveRemoteInput]);
		[viewer remoteButton:kRemoteButtonMenu pressedDown:YES clickCount:1];
		XCTAssertFalse([viewer shouldReceiveRemoteInput]);
		[self end:@"cancel"];
	} save:YES];
	XCTAssertEqualObjects([self.settings arrayForKey:@"KeyArrayMode3"].firstObject[@"key"], @"\010");
	[self modal:^{
		[self select:@"devices" segment:2];
		[self open:@"binding.2.8.100"];
		[self end:@"remove"];
	} save:YES];
	XCTAssertEqual([self.settings arrayForKey:@"KeyArrayMode3"].count, 0U);
	XCTAssertEqual([self.settings arrayForKey:@"KeyArray"].count, 1U);
}

- (void)testReplacementOnlyChangesSelectedDuplicate
{
	NSDictionary *first = @{@"key":@"a", @"modifier":@0, @"action":@0, @"other":@"first"};
	NSDictionary *second = @{@"key":@"a", @"modifier":@0, @"action":@1, @"other":@"second"};
	[self.settings setObject:@[first, second] forKey:@"KeyArray"];
	[self modal:^{
		[self open:@"add.53"];
		[self click:@"trigger"];
		XCTAssertTrue([self.sheet consume:[self key:@"a" flags:0 window:self.sheet]]);
		XCTAssertFalse([[self control:@"apply"] isEnabled]);
		NSPopUpButton *conflict = [self control:@"conflict"];
		XCTAssertEqual(conflict.numberOfItems, 4);
		[conflict selectItemAtIndex:3];
		[conflict sendAction:conflict.action to:conflict.target];
		[self end:@"apply"];
	} save:YES];
	NSArray *saved = [self.settings arrayForKey:@"KeyArray"];
	XCTAssertEqual(saved.count, 2U);
	XCTAssertEqualObjects(saved.firstObject, first);
	XCTAssertEqualObjects(saved.lastObject[@"other"], @"second");
	XCTAssertEqualObjects(saved.lastObject[@"action"], @53);
}

- (void)testAlternativesWrapAndKeepDraftOnResize
{
	NSMutableArray *rows = [NSMutableArray array];
	for (int code = 97; code <= 122; code++) {
		[rows addObject:@{@"key":[NSString stringWithFormat:@"%c", code], @"modifier":@17, @"action":@13, @"value":@5}];
	}
	[self.settings setObject:rows forKey:@"KeyArray"];
	[self modal:^{
		NSButton *first = [self control:@"binding.0.97.17"];
		NSButton *last = [self control:@"binding.0.122.17"];
		XCTAssertGreaterThan(NSMinY(last.frame), NSMinY(first.frame));
		[self open:@"binding.0.97.17"];
		NSTextField *parameter = [self control:@"parameter"];
		parameter.stringValue = @"11";
		NSSize size = self.pane.frame.size;
		[self.pane setFrameSize:NSMakeSize(size.width - 80, size.height)];
		[self.pane layoutSubtreeIfNeeded];
		XCTAssertEqual(parameter, [self control:@"parameter"]);
		XCTAssertEqualObjects(parameter.stringValue, @"11");
		XCTAssertEqual(parameter.window, self.sheet);
		[self.pane setFrameSize:size];
		[last performClick:nil];
		XCTAssertEqualObjects([[self control:@"parameter"] stringValue], @"11");
		[self end:@"cancel"];
		[self open:@"binding.0.122.17"];
		XCTAssertEqualObjects([[self control:@"parameter"] stringValue], @"5");
		[self end:@"cancel"];
	} save:YES];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
}

- (void)loadKeyboardDefaults
{
	[self.settings setObject:PreferenceController.defaultKeyArray forKey:@"KeyArray"];
	[self.settings setObject:PreferenceController.defaultKeyArrayMode2 forKey:@"KeyArrayMode2"];
	[self.settings setObject:PreferenceController.defaultKeyArrayMode3 forKey:@"KeyArrayMode3"];
}

- (void)testLetterSearchFiltersTheWholeListByKeyIncludingFixedShortcuts
{
	[self loadKeyboardDefaults];
	[self modal:^{
		[self filter:@"B"];
		NSView *list = [[self control:@"binding.0.98.0"] superview];
		[self control:@"binding.0.98.2"];
		[self control:@"binding.0.66.1"];
		NSUInteger rows = 0;
		for (NSView *view in list.subviews) {
			if ([view.identifier hasPrefix:@"label."]) rows++;
			XCTAssertFalse([view.identifier hasPrefix:@"fixed."]);
		}
		XCTAssertEqual(rows, 3U);
		[self filter:@"C"];
		[self control:@"binding.0.99.0"];
		[self control:@"binding.0.99.2"];
		XCTAssertNil([self find:@"binding.0.98.0" in:self.pane]);
		XCTAssertNil([self find:@"binding.0.9.0" in:self.pane]);
		XCTAssertNil([self find:@"binding.0.25.1" in:self.pane]);
		[self filter:@"Tab"];
		[self control:@"binding.0.9.0"];
		[self control:@"binding.0.25.1"];
		[self filter:@"ｗ"];
		[self control:@"fixed.⌘W"];
		[self control:@"binding.0.119.0"];
	} save:NO];
}

- (void)testCheckpointCommandsFitBothInputLists
{
	[self loadKeyboardDefaults];
	[self modal:^{
		for (NSInteger device = 0; device <= 1; device++) {
			[self select:@"devices" segment:device];
			NSTextField *place = [self control:device ? @"label.65" : @"label.53"];
			NSTextField *go = [self control:device ? @"label.66" : @"label.54"];
			XCTAssertEqualObjects(place.stringValue, NSLocalizedString(@"Place Checkpoint", @""));
			XCTAssertEqualObjects(go.stringValue, NSLocalizedString(@"Switch Back to Checkpoint", @""));
			for (NSTextField *label in @[place, go]) {
				XCTAssertGreaterThanOrEqual(NSWidth(label.frame), label.cell.cellSize.width, @"%@", label.stringValue);
			}
		}
	} save:NO];
}

- (void)testViewModeSearchShowsTheCycleKeyAndAllFourDirectShortcuts
{
	[self loadKeyboardDefaults];
	[self modal:^{
		NSSegmentedControl *modes = [self control:@"modes"];
		NSString *term = NSLocalizedString(@"Input.DisplayMode", @"");
		XCTAssertEqualObjects(modes.accessibilityLabel, term);
		[self filter:term];
		[self control:@"binding.0.118.0"];
		NSArray *labels = @[@"Input.Base", @"Input.Width", @"Input.Actual", @"Input.Divided"];
		NSArray *names = @[@"Fit to Screen", @"Fit to Screen Width", @"No Scale", @"Fit to Screen Width(divide)"];
		for (NSInteger i = 0; i < 4; i++) {
			NSString *key = [NSString stringWithFormat:@"⌘%ld", (long)i + 1];
			XCTAssertTrue([[modes labelForSegment:i] containsString:NSLocalizedString(labels[i], @"")]);
			NSTextField *shortcut = [self control:[@"fixed." stringByAppendingString:key]];
			XCTAssertTrue([shortcut.accessibilityLabel containsString:NSLocalizedString(names[i], @"")]);
		}
		for (NSInteger device = 0; device <= 1; device++) {
			[self select:@"devices" segment:device];
			NSPopUpButton *sections = [self control:@"section.0"];
			NSInteger modesIndex = [sections indexOfItemWithTitle:term];
			XCTAssertGreaterThanOrEqual(modesIndex, 0);
			XCTAssertEqual([sections indexOfItemWithTitle:NSLocalizedString(@"Input.Display", @"")], modesIndex + 1);
			[self filter:term];
			NSTextField *cycle = [self control:device ? @"label.51" : @"label.42"];
			XCTAssertEqualObjects(cycle.stringValue, NSLocalizedString(@"ChangeViewMode", @""));
			XCTAssertGreaterThanOrEqual(NSWidth(cycle.frame), cycle.cell.cellSize.width);
			XCTAssertEqualObjects([[self control:device ? @"label.63" : @"label.51"] stringValue], NSLocalizedString(@"EnlargeViewMode", @""));
			XCTAssertEqualObjects([[self control:device ? @"label.64" : @"label.52"] stringValue], NSLocalizedString(@"ReduceViewMode", @""));
			XCTAssertNil([self find:device ? @"label.24" : @"label.18" in:self.pane]);
			if (device) XCTAssertNil([self find:@"fixed.⌘1" in:self.pane]);
		}
	} save:NO];
}

- (void)testCycleKeySearchIncludesDirectChoicesButDirectKeySearchIsSpecific
{
	[self loadKeyboardDefaults];
	[self modal:^{
		[self filter:@"V"];
		[self control:@"binding.0.118.0"];
		XCTAssertEqualObjects([[self control:@"section.0"] titleOfSelectedItem], NSLocalizedString(@"Input.DisplayMode", @""));
		CGFloat y = NSMinY([[self control:@"label.42"] frame]);
		for (NSString *key in @[@"⌘1", @"⌘2", @"⌘3", @"⌘4"]) {
			NSView *choice = [self control:[@"fixed." stringByAppendingString:key]];
			XCTAssertGreaterThan(NSMinY(choice.frame), y);
			y = NSMinY(choice.frame);
		}
		for (NSString *identifier in @[@"label.51", @"label.52", @"label.18", @"fixed.⌘5"]) {
			XCTAssertNil([self find:identifier in:self.pane]);
		}
		for (NSString *term in @[@"⌘2", @"cmd+2"]) {
			[self filter:term];
			[self control:@"fixed.⌘2"];
			for (NSString *identifier in @[@"label.42", @"fixed.⌘1", @"fixed.⌘3", @"fixed.⌘4"]) {
				XCTAssertNil([self find:identifier in:self.pane]);
			}
		}
	} save:NO];
}

- (void)testChangingTheCycleKeyUpdatesTheSearchBeforeSaving
{
	[self loadKeyboardDefaults];
	[self modal:^{
		[self filter:@"V"];
		[self open:@"binding.0.118.0"];
		[self click:@"trigger"];
		XCTAssertTrue([self.sheet consume:[self key:@"y" flags:0 window:self.sheet]]);
		[self end:@"apply"];
		XCTAssertEqualObjects([[self control:@"search"] stringValue], @"V");
		XCTAssertNil([self find:@"fixed.⌘1" in:self.pane]);
		[self filter:@"Y"];
		[self control:@"binding.0.121.0"];
		[self control:@"fixed.⌘1"];
	} save:NO];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
}

- (void)testDirectChoicesFollowTheActiveCustomizedCycleKey
{
	NSDictionary *cycle = @{@"key":@"y", @"modifier":@0, @"action":@42};
	NSDictionary *other = @{@"key":@"v", @"modifier":@0, @"action":@18};
	NSDictionary *override = @{@"key":@"y", @"modifier":@0, @"action":@12};
	[self.settings setObject:@[cycle, other] forKey:@"KeyArray"];
	[self.settings setObject:@[override, cycle] forKey:@"KeyArrayMode2"];
	[self.settings setObject:@[@{@"key":@"j", @"modifier":@4, @"action":@42}] forKey:@"KeyArrayMode3"];
	[self modal:^{
		[self filter:@"V"];
		[self control:@"binding.0.118.0"];
		XCTAssertNil([self find:@"fixed.⌘1" in:self.pane]);
		[self filter:@"Ｙ"];
		[self control:@"binding.0.121.0"];
		[self control:@"fixed.⌘1"];
		[self select:@"modes" segment:1];
		[self control:@"label.12"];
		XCTAssertNil([self find:@"fixed.⌘1" in:self.pane]);
		[self select:@"modes" segment:2];
		[self control:@"binding.0.121.0"];
		[self control:@"fixed.⌘1"];
		[self filter:@"ctrl+j"];
		[self control:@"binding.2.106.4"];
		[self control:@"fixed.⌘4"];
		[self select:@"modes" segment:3];
		[self control:@"fixed.⌘4"];
		[self select:@"modes" segment:0];
		XCTAssertNil([self find:@"fixed.⌘4" in:self.pane]);
	} save:NO];
}

- (void)testActionOrderColumnsAndFixedOperations
{
	[self loadKeyboardDefaults];
	[self modal:^{
		NSSegmentedControl *modes = [self control:@"modes"];
		XCTAssertEqual(modes.segmentCount, 4);
		for (int i = 0; i < 4; i++) {
			NSString *key = [NSString stringWithFormat:@"⌘%d", i + 1];
			XCTAssertTrue([[modes labelForSegment:i] containsString:key]);
			XCTAssertTrue([[self control:[@"fixed." stringByAppendingString:key]] isKindOfClass:NSTextField.class]);
		}
		for (int i = 0; i < 59; i++) [self control:[NSString stringWithFormat:@"label.%d", i]];
		NSButton *arrow = [self control:@"binding.0.63234.0"];
		NSButton *letter = [self control:@"binding.0.122.0"];
		NSButton *alias = [self control:@"binding.0.97.0"];
		NSButton *space = [self control:@"binding.0.32.0"];
		XCTAssertLessThan(NSMaxX(alias.frame), NSMinX(letter.frame));
		XCTAssertLessThan(NSMaxX(letter.frame), NSMinX(arrow.frame));
		XCTAssertLessThan(NSMaxX(arrow.frame), NSMinX(space.frame));
		if ([self find:@"diagram.characters" in:self.pane]) {
			XCTAssertEqualWithAccuracy(NSMidX(alias.frame), NSMidX([[self control:@"binding.0.119.0"] frame]), 1);
		}
		XCTAssertEqualWithAccuracy(NSMidY(arrow.frame), NSMidY(letter.frame), 1);
		XCTAssertEqualWithAccuracy(NSMidY(arrow.frame), NSMidY(alias.frame), 1);
		XCTAssertEqualWithAccuracy(NSMidY(arrow.frame), NSMidY(space.frame), 1);
		XCTAssertEqualWithAccuracy(NSMidX(arrow.frame), NSMidX([[self control:@"binding.0.63235.1"] frame]), 1);
		NSRect first = [[self control:@"binding.0.120.2"] frame], second = [[self control:@"binding.0.100.2"] frame];
		XCTAssertEqualWithAccuracy(NSMidY(first), NSMidY(second), 1);
		XCTAssertEqualWithAccuracy(NSMidX(NSUnionRect(letter.frame, alias.frame)), NSMidX(NSUnionRect(first, second)), 1);
		XCTAssertEqualWithAccuracy(NSMidX(space.frame), NSMidX([[self control:@"binding.0.32.1"] frame]), 1);
		XCTAssertLessThan(NSMidX([[self control:@"binding.0.13.0"] frame]), NSMidX([[self control:@"binding.0.3.8"] frame]));
		CGFloat y = -1;
		for (NSNumber *code in @[@0,@1,@9,@8,@58,@57,@2,@3,@13,@14,@5,@4,@55,@56,@35,@36,@30,@21,@39,@10,@6,@7,@53,@54,@42,@51,@52,@18,@12,@20,@49,@41,@19,@48]) {
			NSControl *label = [self control:[@"label." stringByAppendingString:code.stringValue]];
			XCTAssertGreaterThan(NSMinY(label.frame), y, @"%@", code);
			y = NSMinY(label.frame);
		}
		XCTAssertNotEqualObjects([[self control:@"label.51"] stringValue], [[self control:@"label.52"] stringValue]);
		[self filter:@"⌘"];
		NSString *hold = NSLocalizedString(@"Input.HoldCommand", @"");
		XCTAssertFalse([[self control:[@"fixed." stringByAppendingString:hold]] isKindOfClass:NSButton.class]);
		XCTAssertNil([self find:@"binding.0.122.0" in:self.pane]);
		[self filter:@"shift+left"];
		[self control:@"binding.0.63234.1"];
		XCTAssertNil([self find:@"binding.0.63234.0" in:self.pane]);
		[self filter:@""];
		[self open:@"binding.0.63234.0"];
		NSPopUpButton *picker = [self control:@"action"];
		XCTAssertEqual(picker.selectedTag, 0);
		XCTAssertEqualObjects(picker.titleOfSelectedItem, [[self control:@"label.0"] stringValue]);
		XCTAssertFalse(picker.selectedItem.isSeparatorItem);
		[self end:@"cancel"];
	} save:YES];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
}

- (void)testFourModesProjectTheCurrentKeysWithoutChangingTheirOrder
{
	[self loadKeyboardDefaults];
	[self modal:^{
		for (int mode = 0; mode < 4; mode++) {
			[self select:@"modes" segment:mode];
			NSView *list = [[self control:@"label.0"] superview];
			NSUInteger count = 0;
			for (NSView *view in list.subviews) if ([view.identifier hasPrefix:@"binding."]) count++;
			XCTAssertEqual(count, mode == 0 ? 66 : 70, @"mode %d", mode);
			[self control:[NSString stringWithFormat:@"binding.%d.119.0", MIN(mode, 2)]];
			[self control:mode >= 2 ? @"binding.2.97.0" : @"binding.0.97.0"];
			[self control:@"binding.0.82.1"];
			[self control:@"binding.0.118.0"];
			[self control:@"binding.0.63232.16"];
			XCTAssertNil([self find:@"binding.0.127.0" in:self.pane]);
			[self control:mode >= 2 ? @"binding.2.63234.0" : @"binding.0.63234.0"];
			[self control:[NSString stringWithFormat:@"binding.%d.32.0", MIN(mode, 2)]];
			[self control:@"binding.0.122.0"];
			[self control:@"add.42"];
			for (int digit = 0; digit <= 9; digit++) {
				[self control:[NSString stringWithFormat:@"binding.0.%d.0", 48 + digit]];
			}
		}
	} save:YES];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
}

- (void)testEditInheritedShortcutAndRestoreItFromTheOtherSharedMode
{
	[self loadKeyboardDefaults];
	[self modal:^{
		[self select:@"modes" segment:3];
		[self open:@"binding.0.122.0"];
		XCTAssertEqualObjects([[self control:@"recorded"] stringValue], @"Z");
		XCTAssertEqual([[self control:@"action"] selectedTag], 0);
		XCTAssertTrue([self.sheet.title containsString:NSLocalizedString(@"Input.Divided", @"")], @"%@", self.sheet.title);
		XCTAssertTrue([[[self control:@"note"] stringValue] containsString:NSLocalizedString(@"Input.KeyScope", @"")]);
		XCTAssertTrue([[self control:@"remove"] isHidden]);
		[self chooseAction:31];
		NSString *prefix = [NSLocalizedString(@"Input.OriginalFallback", @"") componentsSeparatedByString:@"%@"].firstObject;
		XCTAssertTrue([[[self control:@"note"] stringValue] hasPrefix:prefix]);
		[self chooseAction:54];
		XCTAssertFalse([[[self control:@"note"] stringValue] hasPrefix:prefix]);
		[self end:@"apply"];
		[self select:@"modes" segment:2];
		[self open:@"binding.2.122.0"];
		XCTAssertEqual([[self control:@"action"] selectedTag], 54);
		XCTAssertEqualObjects([[self control:@"remove"] title], NSLocalizedString(@"Input.Restore", @""));
		[self end:@"remove"];
		[self control:@"binding.0.122.0"];
	} save:YES];
	XCTAssertEqual(self.settings.bindingWrites, 0U);
}
@end

@implementation InputPreferencesTests (Appearance)

- (void)testLocalizedColorMenuUsesPresetValuesEvenWhenTitlesChange
{
	COColorPopUpButton *button = [[COColorPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 28) pullsDown:NO];
	NSDictionary *colors = @{
		@"white":NSColor.whiteColor, @"white50":[NSColor.whiteColor colorWithAlphaComponent:0.5],
		@"lightGray":NSColor.lightGrayColor, @"gray":NSColor.grayColor, @"darkGray":NSColor.darkGrayColor,
		@"black":NSColor.blackColor, @"black80":[NSColor.blackColor colorWithAlphaComponent:0.8],
		@"blue":NSColor.blueColor, @"cyan":NSColor.cyanColor, @"green":NSColor.greenColor,
		@"magenta":NSColor.magentaColor, @"orange":NSColor.orangeColor, @"purple":NSColor.purpleColor,
		@"red":NSColor.redColor, @"yellow":NSColor.yellowColor, @"clear":NSColor.clearColor
	};
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	XCTAssertEqual(button.numberOfItems, 17);
	XCTAssertEqualObjects(button.itemArray.firstObject.title, japanese ? @"白" : @"White");
	XCTAssertEqualObjects(button.lastItem.title, japanese ? @"その他…" : @"Other…");
	XCTAssertEqualObjects(button.lastItem.identifier, @"other");
	XCTAssertNil(button.lastItem.representedObject);
	NSMutableSet *seen = [NSMutableSet set];
	for (NSMenuItem *item in button.itemArray) {
		if (item == button.lastItem) continue;
		XCTAssertTrue(item.title.length > 0);
		XCTAssertNotNil(item.image);
		XCTAssertEqualObjects(item.representedObject, colors[item.identifier]);
		[seen addObject:item.identifier];
		item.title = @"Translated";
		XCTAssertTrue([NSApp sendAction:item.action to:item.target from:item]);
		XCTAssertEqualObjects(button.currentColor, colors[item.identifier]);
		XCTAssertEqualObjects(button.selectedItem.identifier, item.identifier);
	}
	XCTAssertEqualObjects(seen, [NSSet setWithArray:colors.allKeys]);
}

- (void)testColorMenuReleasesTheLastCustomColor
{
	__weak NSColor *color;
	__weak COColorPopUpButton *popup;
	@autoreleasepool {
		COColorPopUpButton *button = [[COColorPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 28) pullsDown:NO];
		popup = button;
		button.currentColor = [NSColor colorWithCalibratedRed:0.135 green:0.247 blue:0.39 alpha:0.631];
		color = button.currentColor;
		XCTAssertNotNil(color);
		XCTAssertEqual(button.selectedItem, button.lastItem);
		XCTAssertNotNil(button.lastItem.image);
	}
	XCTAssertNil(popup);
	XCTAssertNil(color);
}

- (void)testAppearanceCentersLocalizedLabelsAndControls
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	[self modal:^{
		[tabs selectTabViewItemWithIdentifier:@"appearance"];
		NSView *pane = tabs.selectedTabViewItem.view;
		NSView *menu = [self.preferences valueForKey:@"pageBarFontTextField"];
		CGFloat right = NSWidth(pane.bounds) - NSMaxX([menu convertRect:menu.bounds toView:pane]);
		CGFloat left = NSWidth(pane.bounds);
		for (NSView *group in pane.subviews) {
			for (NSView *view in group.subviews) {
				if (![view isKindOfClass:NSTextField.class]) continue;
				NSTextField *label = (NSTextField *)view;
				if (label.alignment != NSTextAlignmentRight) continue;
				NSRect text = [label.cell drawingRectForBounds:label.bounds];
				NSRect rect = [label convertRect:text toView:pane];
				left = MIN(left, NSMaxX(rect) - label.attributedStringValue.size.width);
			}
		}
		XCTAssertEqualWithAccuracy(left, right, 2);
	} save:NO];
}

- (void)testPageNumberPreviewReflectsBorderWithoutChangingBar
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	[self modal:^{
		[tabs selectTabViewItemWithIdentifier:@"appearance"];
		NSTextField *number = [self.preferences valueForKey:@"fontTextField"];
		NSTextField *bar = [self.preferences valueForKey:@"pageBarFontTextField"];
		COColorPopUpButton *border = [self.preferences valueForKey:@"pageBorderColor"];
		[self.preferences resetPageNumberAppearance:nil];
		NSData *original = [[number.cell valueForKey:@"sample"] TIFFRepresentation];
		NSData *other = [[bar.cell valueForKey:@"sample"] TIFFRepresentation];
		border.currentColor = NSColor.redColor;
		XCTAssertTrue([border sendAction:border.action to:border.target]);
		XCTAssertNotEqualObjects(original, [[number.cell valueForKey:@"sample"] TIFFRepresentation]);
		XCTAssertEqualObjects(other, [[bar.cell valueForKey:@"sample"] TIFFRepresentation]);
	} save:NO];
}

- (void)testSharedPlacementChangesBothAccessoriesOnlyOnSave
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	[self.settings setInteger:0 forKey:@"PageNumPosition"];
	[self.settings setInteger:0 forKey:@"PageBarPosition"];
	for (NSNumber *save in @[@NO, @YES]) {
		[tabs selectTabViewItem:[self.preferences valueForKey:@"inputTab"]];
		[self modal:^{
			[tabs selectTabViewItemWithIdentifier:@"appearance"];
			NSButton *button = [self.preferences valueForKey:@"placementButton"];
			XCTAssertNotEqual(button.superview, [[self.preferences valueForKey:@"pageBarFontTextField"] superview]);
			XCTAssertNotEqual(button.superview, [[self.preferences valueForKey:@"viewBackGroundColor"] superview]);
			[button performClick:nil];
			AccessorySettingView *view = [self.preferences valueForKey:@"accessorySettingView"];
			XCTAssertTrue(view.window.visible);
			NSDictionary *size = view.pageBarSize;
			for (NSInteger tag = 0; tag < 6; tag++) {
				BOOL top = tag == 0 || tag == 1 || tag == 4;
				CGFloat column = tag >= 4 ? 1 : tag % 2 ? 2 : 0;
				NSPoint point = NSMakePoint(NSWidth(view.bounds) * (column + 0.5) / 3,
					NSHeight(view.bounds) * (top ? 0.75 : 0.25));
				NSPoint location = [view convertPoint:point toView:nil];
				XCTAssertEqual([view.window.contentView hitTest:location], view);
				[view mouseDown:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:location
					modifierFlags:0 timestamp:0 windowNumber:view.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
				[view mouseUp:[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:location
					modifierFlags:0 timestamp:0 windowNumber:view.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:0]];
				XCTAssertEqual(view.pageNumPosition, tag);
				XCTAssertEqual(view.pageBarPosition, tag);
				XCTAssertEqualObjects(view.pageBarSize, size);
			}
			[view.window orderOut:nil];
			XCTAssertEqual([self.settings integerForKey:@"PageNumPosition"], 0);
		} save:save.boolValue];
		XCTAssertEqual([self.settings integerForKey:@"PageNumPosition"], save.boolValue ? 5 : 0);
		XCTAssertEqual([self.settings integerForKey:@"PageBarPosition"], save.boolValue ? 5 : 0);
	}
}

- (void)testFontMenus
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	[self.settings removeObjectForKey:@"PageBarTextFont"];
	[self modal:^{
		[tabs selectTabViewItemWithIdentifier:@"appearance"];
		NSTextField *bar = [self.preferences valueForKey:@"pageBarFontTextField"];
		XCTAssertEqualObjects(bar.font, [NSFont systemFontOfSize:14]);
		[self.preferences resetPageNumberAppearance:nil];
		for (NSString *key in @[@"pageNumberFontButton", @"pageBarFontButton"]) {
			BOOL number = [key isEqual:@"pageNumberFontButton"];
			NSPopUpButton *button = [self.preferences valueForKey:key];
			NSTextField *field = number ? [self.preferences valueForKey:@"fontTextField"] : bar;
			XCTAssertTrue(button.pullsDown);
			XCTAssertEqual(button.numberOfItems, 3);
			XCTAssertEqual([button itemAtIndex:1].state, NSControlStateValueOn);
			XCTAssertEqual([button itemAtIndex:2].action, number ? @selector(showFontPanel:) : @selector(showPageBarFontPanel:));
			field.font = [NSFont fontWithName:@"Helvetica" size:17];
			field.textColor = NSColor.orangeColor;
			[button.menu performActionForItemAtIndex:1];
			XCTAssertEqualObjects(field.font, [NSFont systemFontOfSize:17]);
			XCTAssertEqualObjects(field.textColor, NSColor.orangeColor);
			XCTAssertTrue([button.title containsString:@"17"]);
		}
	} save:YES];
	[tabs selectTabViewItem:[self.preferences valueForKey:@"inputTab"]];
	[self modal:^{
		NSTextField *bar = [self.preferences valueForKey:@"pageBarFontTextField"];
		XCTAssertEqualObjects(bar.font, [NSFont systemFontOfSize:17]);
		[self.preferences resetPageBarAppearance:nil];
		XCTAssertEqualObjects(bar.font, [NSFont systemFontOfSize:14]);
	} save:NO];
}

- (void)testAppearancePreviewCanvas
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	[self modal:^{
		[tabs selectTabViewItemWithIdentifier:@"appearance"];
		COColorPopUpButton *canvas = [self.preferences valueForKey:@"viewBackGroundColor"];
		canvas.currentColor = NSColor.blackColor;
		XCTAssertTrue([canvas sendAction:canvas.action to:canvas.target]);
		for (NSString *key in @[@"fontTextField", @"pageBarFontTextField"]) {
			NSTextField *field = [self.preferences valueForKey:key];
			NSImage *image = [field.cell valueForKey:@"sample"];
			NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:image.TIFFRepresentation];
			XCTAssertNotNil(rep);
			for (NSInteger x = rep.pixelsWide / 4; x <= rep.pixelsWide / 2 && x > 0; x++) {
				NSColor *pixel = [[rep colorAtX:x y:1] colorUsingColorSpace:NSColorSpace.genericGrayColorSpace];
				XCTAssertEqualWithAccuracy(pixel.whiteComponent, 0, 0.01, @"%@", key);
			}
		}
	} save:NO];
}

- (void)testBarWidthHandle
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	[self modal:^{
		[tabs selectTabViewItemWithIdentifier:@"appearance"];
		[self.preferences resetPlacement:nil];
		[self.preferences resetPageBarAppearance:nil];
		AccessorySettingView *view = [self.preferences valueForKey:@"accessorySettingView"];
		[self.preferences setPosition:nil];
		for (int tag = 0; tag < 6; tag++) {
			[view setAccessoryPlacement:tag];
			BOOL right = tag == 1 || tag == 3;
			NSRect bar = view.pageBarRect;
			NSPoint start = NSMakePoint(right ? NSMinX(bar) + 5 : NSMaxX(bar) - 5, NSMaxY(bar) - 3);
			NSEvent *(^event)(NSEventType, CGFloat) = ^(NSEventType type, CGFloat dx) {
				NSPoint point = [view convertPoint:NSMakePoint(start.x + dx, start.y) toView:nil];
				return [NSEvent mouseEventWithType:type location:point modifierFlags:0 timestamp:0
					windowNumber:view.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
			};
			int width = [view.pageBarSize[@"width"] intValue] + (tag >= 4 ? 20 : 10);
			[view mouseDown:event(NSEventTypeLeftMouseDown, 0)];
			[view mouseDragged:event(NSEventTypeLeftMouseDragged, right ? -10 : 10)];
			[view mouseUp:event(NSEventTypeLeftMouseUp, right ? -10 : 10)];
			XCTAssertEqual(view.pageBarPosition, tag);
			XCTAssertEqualObjects(view.pageBarSize, (@{@"width":@(width), @"height":@15}));
			XCTAssertTrue([view.window.title containsString:@(width).stringValue]);
		}
		[view.window orderOut:nil];
		NSDictionary *size = view.pageBarSize;
		[self.preferences resetPageBarAppearance:nil];
		XCTAssertEqualObjects(view.pageBarSize, size);
		XCTAssertEqual(view.pageBarPosition, 5);
		[self.preferences resetPlacement:nil];
		XCTAssertEqual(view.pageNumPosition, 0);
		XCTAssertEqual(view.pageBarPosition, 0);
		XCTAssertEqualObjects(view.pageBarSize[@"width"], @200);
	} save:NO];
}

- (void)testPageBarPreview
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	[self modal:^{
		[tabs selectTabViewItemWithIdentifier:@"appearance"];
		[self.preferences resetPlacement:nil];
		[self.preferences resetPageBarAppearance:nil];
		NSTextField *preview = [self.preferences valueForKey:@"pageBarFontTextField"];
		XCTAssertEqual(preview.window, tabs.window);
		NSImage *(^sample)(void) = ^{ return (NSImage *)[preview.cell valueForKey:@"sample"]; };
		for (NSString *key in @[@"pageBarBGColor", @"pageBarBorderColor", @"pageBarReadedColor", @"viewBackGroundColor"]) {
			NSImage *before = sample();
			COColorPopUpButton *menu = [self.preferences valueForKey:key];
			menu.currentColor = [key isEqual:@"pageBarReadedColor"]
				? [NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1] : NSColor.blackColor;
			XCTAssertTrue([menu sendAction:menu.action to:menu.target]);
			XCTAssertNotEqual(before, sample());
		}
		NSButton *thumbnail = [self.preferences valueForKey:@"pageBarShowThumbCheck"];
		NSData *original = sample().TIFFRepresentation;
		[thumbnail performClick:nil];
		XCTAssertNotEqualObjects(original, sample().TIFFRepresentation);
		thumbnail.state = NSControlStateValueOff;
		for (NSInteger direction = 0; direction < 2; direction++) {
			[tabs selectTabViewItemWithIdentifier:@"reading"];
			[[self.preferences valueForKey:@"readingDirection"] selectItemAtIndex:direction];
			[tabs selectTabViewItemWithIdentifier:@"appearance"];
			NSBitmapImageRep *pixels = [NSBitmapImageRep imageRepWithData:sample().TIFFRepresentation];
			// Locate the red read segment independently of the thumbnail and preview height.
			NSInteger dx = pixels.pixelsWide / 5;
			NSInteger redX = pixels.pixelsWide / 2 + (direction ? -dx : dx);
			NSInteger darkX = pixels.pixelsWide - redX;
			NSInteger matches = 0;
			for (NSInteger y = 0; y < pixels.pixelsHigh; y++) {
				NSColor *read = [[pixels colorAtX:redX y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
				NSColor *unread = [[pixels colorAtX:darkX y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
				if (read.redComponent > 0.95 && read.blueComponent < 0.05 && unread.redComponent < 0.05) matches++;
			}
			XCTAssertGreaterThan(matches, 5);
		}
		NSImage *edited = sample();
		[self.preferences resetPageBarAppearance:nil];
		XCTAssertNotEqual(edited, sample());
	} save:NO];
}

- (void)testAppearanceLoupeAndSlideshowKeepEditsUntilOK
{
	NSTabView *tabs = [[self.preferences valueForKey:@"inputTab"] tabView];
	[self.settings setDouble:3 forKey:@"SlideshowDelay"];
	[self.settings setInteger:400 forKey:@"LoupeSize"];
	for (NSNumber *save in @[@NO, @YES]) {
		[tabs selectTabViewItem:[self.preferences valueForKey:@"inputTab"]];
		[self modal:^{
			[tabs selectTabViewItemWithIdentifier:@"reading"];
			[tabs.window.contentView layoutSubtreeIfNeeded];
			NSTextField *delay = [self.preferences valueForKey:@"slideshowTextField"];
			NSStepper *stepper = nil;
			for (NSStepper *control in [self.preferences valueForKey:@"numberSteppers"])
				if (control.target == delay) stepper = control;
			XCTAssertEqual(stepper.window, tabs.window);
			XCTAssertEqualWithAccuracy(stepper.doubleValue, 3, 0.01);
			XCTAssertEqualWithAccuracy(stepper.increment, 0.1, 0.001);
			XCTAssertEqualWithAccuracy(stepper.maxValue, 300, 0.001);
			delay.stringValue = @"12.2";
			[NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:delay];
			stepper.doubleValue += stepper.increment;
			[stepper sendAction:stepper.action to:stepper.target];
			XCTAssertEqualWithAccuracy(delay.doubleValue, 12.3, 0.01);
			[tabs selectTabViewItemWithIdentifier:@"window"];
			[tabs.window.contentView layoutSubtreeIfNeeded];
			NSTextField *size = [self.preferences valueForKey:@"loupeSizeTextField"];
			XCTAssertEqual(size.window, tabs.window);
			XCTAssertEqual(size.integerValue, 400);
			size.integerValue = 320;
		} save:save.boolValue];
		XCTAssertEqualWithAccuracy([self.settings doubleForKey:@"SlideshowDelay"], save.boolValue ? 12.3 : 3, 0.01);
		XCTAssertEqual([self.settings integerForKey:@"LoupeSize"], save.boolValue ? 320 : 400);
	}
}

- (void)testAppearanceSettingsRejectWrongTypesAndSaveAllColorsAndFonts
{
	NSDictionary *outlets = @{
		@"ViewBackGroundColor":@"viewBackGroundColor", @"TextColor":@"pageColor",
		@"TextBGColor":@"pageBGColor", @"TextBorderColor":@"pageBorderColor",
		@"PageBarBGColor":@"pageBarBGColor", @"PageBarBorderColor":@"pageBarBorderColor",
		@"PageBarReadedColor":@"pageBarReadedColor", @"PageBarFontColor":@"pageBarFontColor"
	};
	NSDictionary *fonts = @{@"TextFont":@"fontTextField", @"PageBarTextFont":@"pageBarFontTextField"};
	NSData *wrong = [NSKeyedArchiver archivedDataWithRootObject:@"invalid type" requiringSecureCoding:YES error:nil];
	[self.settings setObject:wrong forKey:@"ViewBackGroundColor"];
	[self.settings setObject:wrong forKey:@"TextFont"];
	[self.settings setObject:[wrong subdataWithRange:NSMakeRange(0, 5)] forKey:@"PageBarBGColor"];
	[self modal:^{
		COColorPopUpButton *background = [self.preferences valueForKey:@"viewBackGroundColor"];
		COColorPopUpButton *bar = [self.preferences valueForKey:@"pageBarBGColor"];
		XCTAssertEqualObjects(background.currentColor, NSColor.blackColor);
		XCTAssertEqualObjects(bar.currentColor, [NSColor.blackColor colorWithAlphaComponent:0.8]);
		NSTextField *preview = [self.preferences valueForKey:@"fontTextField"];
		XCTAssertTrue([preview.font isKindOfClass:NSFont.class]);
		background.currentColor = NSColor.orangeColor;
	} save:NO];
	XCTAssertEqualObjects([self.settings dataForKey:@"ViewBackGroundColor"], wrong);
	XCTAssertEqualObjects([self.settings dataForKey:@"TextFont"], wrong);

	NSMutableDictionary *expected = [NSMutableDictionary dictionary];
	[self modal:^{
		NSUInteger index = 0;
		for (NSString *key in outlets) {
			COColorPopUpButton *button = [self.preferences valueForKey:outlets[key]];
			button.currentColor = [NSColor colorWithCalibratedRed:0.125 green:0.375 blue:0.625 alpha:++index / 8.0];
			expected[key] = button.currentColor;
		}
		for (NSString *key in fonts) {
			NSTextField *field = [self.preferences valueForKey:fonts[key]];
			field.font = [NSFont fontWithName:@"Helvetica" size:++index];
			expected[key] = field.font;
		}
	} save:YES];
	for (NSString *key in expected) {
		NSData *data = [self.settings dataForKey:key];
		id value = [NSKeyedUnarchiver unarchivedObjectOfClass:fonts[key] ? NSFont.class : NSColor.class fromData:data error:nil];
		XCTAssertEqualObjects(value, expected[key], @"%@", key);
	}
	[self modal:^{
		for (NSString *key in outlets) {
			COColorPopUpButton *button = [self.preferences valueForKey:outlets[key]];
			XCTAssertEqualObjects(button.currentColor, expected[key], @"%@", key);
		}
		for (NSString *key in fonts) {
			NSTextField *field = [self.preferences valueForKey:fonts[key]];
			XCTAssertEqualObjects(field.font, expected[key], @"%@", key);
			NSPopUpButton *menu = [self.preferences valueForKey:[key isEqual:@"TextFont"] ? @"pageNumberFontButton" : @"pageBarFontButton"];
			XCTAssertEqual([menu itemAtIndex:1].state, NSControlStateValueOff);
			XCTAssertTrue([menu.title containsString:field.font.displayName]);
		}
	} save:NO];
}
@end
