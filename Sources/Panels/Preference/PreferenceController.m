#import "PreferenceController.h"
#import "COAppearanceStore.h"
#import "COPreviewCache.h"
#import "COColorPopUpButton.h"
#import "Controller.h"
#import "AccessorySettingView.h"
#import "cooViewer-Swift.h"
#import "COBookRecords.h"

// The settings surface can hold focus without adding a stop to Tab / Shift-Tab.
@interface COSettingsContentView : NSView
@end

@implementation COSettingsContentView
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)canBecomeKeyView { return NO; }
@end

@interface COFontPreviewCell : NSTextFieldCell
@end

@implementation COFontPreviewCell
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
	[[self backgroundColor] setFill];
	NSRectFillUsingOperation(frame, NSCompositingOperationSourceOver);

	[[self attributedStringValue] co_drawCenteredInRect:frame];
}
@end

@interface PreferenceController () <NSTabViewDelegate, NSFontChanging, NSWindowDelegate>
{
	NSPopUpButton *readingDirection, *sortField, *sortOrder;
	NSButton *showBookSpreads;
	BOOL didInstallAppearanceLayout;
	PreferencesSession *session API_AVAILABLE(macos(13.0));
	NSButton *secondaryDisplayBackgroundSyncCheck;
	IBOutlet NSTabViewItem *advancedTab;
	NSButton *storePreviewsCheck, *clearPreviewsButton;
	NSTextField *previewUsage, *previewLimitField;
	NSUInteger previewUsageRequest;
	BOOL clearingPreviews;
}
@property (retain) COSettingsCleanup *cleanup;
- (void)co_installReadingControls;
- (void)co_installAppearanceLayoutIfNeeded;
- (void)co_installPreviewCacheControls;
- (void)co_setPreviewFont:(NSFont *)font forTextField:(NSTextField *)textField;
- (NSTextField *)co_labelForControl:(NSView *)control minimumGap:(CGFloat)minimumGap maximumGap:(CGFloat)maximumGap;
- (NSTextField *)co_labelForControl:(NSView *)control maximumGap:(CGFloat)maximumGap;
- (BOOL)co_isStaticLabel:(NSView *)view;
- (void)co_sizeLabelToFit:(NSTextField *)label;
- (void)co_centerView:(NSView *)view onReferenceView:(NSView *)referenceView;
- (void)co_placeView:(NSView *)view afterView:(NSView *)previousView spacing:(CGFloat)spacing;
- (void)co_installSecondaryDisplayControlsIfNeeded;
- (void)beginSettingsCleanup;
- (void)scheduleSettingsCleanup:(COSettingsCleanup *)job;
@end

@implementation PreferenceController
@synthesize keyActions;

+ (NSDictionary *)defaultFullscreenKeyBinding
{
	return [NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:49], @"action",
			@"f", @"keyname",
			@"f", @"key",
			[NSNumber numberWithInt:0], @"modifier",
			nil];
}

+ (NSArray *)defaultHierarchyKeyBindings
{
	return @[
		@{@"action": @(COViewerFirstFolder), @"keyname": @"option+up arrow", @"key": @"\uF700", @"modifier": @(COKeyModifierOption)},
		@{@"action": @(COViewerLastFolder), @"keyname": @"option+down arrow", @"key": @"\uF701", @"modifier": @(COKeyModifierOption)},
		@{@"action": @(COViewerOpenSelectedItem), @"keyname": @"command+down arrow", @"key": @"\uF701", @"modifier": @(COKeyModifierCommand)},
		@{@"action": @(COViewerParentFolder), @"keyname": @"command+up arrow", @"key": @"\uF700", @"modifier": @(COKeyModifierCommand)}
	];
}

static NSDictionary *COLetterKey(NSString *letter, int modifier, int action)
{
	NSString *prefix = modifier == COKeyModifierShift ? @"shift+" : modifier == COKeyModifierOption ? @"option+" : @"";
	return @{@"key": modifier == COKeyModifierShift ? letter.uppercaseString : letter,
			 @"keyname": [prefix stringByAppendingString:letter], @"modifier": @(modifier), @"action": @(action)};
}

// Expand factory shortcuts only. The two sets remain independently editable after that.
static NSArray *COWithNavigationLetters(NSArray *defaults)
{
	NSDictionary *directions = @{@"\uF700":@"w", @"\uF701":@"s", @"\uF702":@"a", @"\uF703":@"d"};
	NSMutableArray *result = [NSMutableArray arrayWithArray:defaults];
	for (NSDictionary *binding in defaults) {
		NSString *letter = directions[binding[@"key"]];
		int modifier = [binding[@"modifier"] intValue];
		if (!letter || (modifier != 0 && modifier != COKeyModifierShift && modifier != COKeyModifierOption)) continue;
		NSMutableDictionary *alias = [NSMutableDictionary dictionaryWithDictionary:binding];
		[alias addEntriesFromDictionary:COLetterKey(letter, modifier, [binding[@"action"] intValue])];
		[result addObject:alias];
	}
	return result;
}

+ (NSArray*)defaultKeyArray
{
	unichar plus = kRemoteButtonPlus;
	unichar minus = kRemoteButtonMinus;
	unichar menu = kRemoteButtonMenu;
	unichar play = kRemoteButtonPlay;
	unichar right = kRemoteButtonRight;
	unichar left = kRemoteButtonLeft;
	NSMutableArray *bindings = [NSMutableArray arrayWithObjects:
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:0],@"action",
				@"z",@"keyname", [NSString stringWithFormat:@"z"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:0],@"action",
				@"left arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSLeftArrowFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:0],@"action",
				@"space",@"keyname", [NSString stringWithFormat:@"%C",0x20],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:1],@"action",
				@"x",@"keyname", [NSString stringWithFormat:@"x"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:1],@"action",
				@"right arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSRightArrowFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:1],@"action",
				@"shift+space",@"keyname", [NSString stringWithFormat:@"%C",0x20],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:2],@"action",
				@"shift+z",@"keyname", [NSString stringWithFormat:@"Z"],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:2],@"action",
				@"shift+left arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSLeftArrowFunctionKey],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:3],@"action",
				@"shift+x",@"keyname", [NSString stringWithFormat:@"X"],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:3],@"action",
				@"shift+right arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSRightArrowFunctionKey],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:4],@"action",
				@"option+z",@"keyname", [NSString stringWithFormat:@"z"],@"key",
				[NSNumber numberWithInt:2],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:4],@"action",
				@"option+left arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSLeftArrowFunctionKey],@"key",
				[NSNumber numberWithInt:2],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:5],@"action",
				@"option+x",@"keyname", [NSString stringWithFormat:@"x"],@"key",
				[NSNumber numberWithInt:2],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:5],@"action",
				@"option+right arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSRightArrowFunctionKey],@"key",
				[NSNumber numberWithInt:2],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			
			COLetterKey(@"b", 0, 6),
			COLetterKey(@"b", COKeyModifierShift, 7),
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:8],@"action",
				@"down arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSDownArrowFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:9],@"action",
				@"up arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSUpArrowFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			COLetterKey(@"b", COKeyModifierOption, 10),
			COLetterKey(@"r", COKeyModifierShift, 11),
			COLetterKey(@"v", 0, 42),
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:12],@"action",
				@"p",@"keyname", [NSString stringWithFormat:@"p"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:13],@"action",
				@"tab",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSTabCharacter],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:10],@"value",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:14],@"action",
				@"shift+tab",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSBackTabCharacter],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				[NSNumber numberWithInt:10],@"value",
				nil],
			
			COLetterKey(@"e", COKeyModifierShift, 15),
			COLetterKey(@"q", COKeyModifierShift, 16),
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:17],@"action",
				@"g",@"keyname", [NSString stringWithFormat:@"g"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:18],@"action",
				@"t",@"keyname", [NSString stringWithFormat:@"t"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:19],@"action",
				@"r",@"keyname", [NSString stringWithFormat:@"r"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:20],@"action",
				@"o",@"keyname", [NSString stringWithFormat:@"o"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:34],@"action",
				@"l",@"keyname", [NSString stringWithFormat:@"l"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"0",@"keyname", [NSString stringWithFormat:@"0"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:0],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"1",@"keyname", [NSString stringWithFormat:@"1"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:10],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"2",@"keyname", [NSString stringWithFormat:@"2"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:20],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"3",@"keyname", [NSString stringWithFormat:@"3"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:30],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"4",@"keyname", [NSString stringWithFormat:@"4"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:40],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"5",@"keyname", [NSString stringWithFormat:@"5"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:50],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"6",@"keyname", [NSString stringWithFormat:@"6"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:60],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"7",@"keyname", [NSString stringWithFormat:@"7"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:70],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"8",@"keyname", [NSString stringWithFormat:@"8"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:80],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",
				@"9",@"keyname", [NSString stringWithFormat:@"9"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:90],@"value",
				nil],			
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:7],@"action",
				@"AppleRemote Volume up",@"keyname", [NSString stringWithCharacters:&plus length:1],@"key",
				[NSNumber numberWithInt:100],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:6],@"action",
				@"AppleRemote Volume down",@"keyname", [NSString stringWithCharacters:&minus length:1],@"key",
				[NSNumber numberWithInt:100],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:18],@"action",
				@"AppleRemote Menu",@"keyname", [NSString stringWithCharacters:&menu length:1],@"key",
				[NSNumber numberWithInt:100],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:17],@"action",
				@"AppleRemote Play",@"keyname", [NSString stringWithCharacters:&play length:1],@"key",
				[NSNumber numberWithInt:100],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:1],@"action",
				@"AppleRemote Right",@"keyname", [NSString stringWithCharacters:&right length:1],@"key",
				[NSNumber numberWithInt:100],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:0],@"action",
				@"AppleRemote Left",@"keyname", [NSString stringWithCharacters:&left length:1],@"key",
				[NSNumber numberWithInt:100],@"modifier",
				[NSNumber numberWithBool:YES],@"switchAction",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:35],@"action",
				@"shift+down arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSDownArrowFunctionKey],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:36],@"action",
				@"shift+up arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSUpArrowFunctionKey],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:21],@"action",
				@"num enter",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSEnterCharacter],@"key",
				[NSNumber numberWithInt:8],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:21],@"action",
				@"return",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSCarriageReturnCharacter],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],

			[PreferenceController defaultFullscreenKeyBinding],
			
			nil];
	[bindings addObject:COLetterKey(@"c", COKeyModifierOption, COViewerRememberPosition)];
	[bindings addObject:COLetterKey(@"c", 0, COViewerSwitchback)];
	[bindings addObjectsFromArray:[self defaultHierarchyKeyBindings]];
	[bindings addObject:COLetterKey(@"e", 0, COViewerOpenSelectedItem)];
	[bindings addObject:COLetterKey(@"q", 0, COViewerParentFolder)];
	return COWithNavigationLetters(bindings);
}

static NSArray *COScrollKeys(BOOL horizontal)
{
	NSArray *vertical = @[
		@{@"key":@"\uF72C", @"keyname":@"page up", @"modifier":@0, @"action":@24},
		@{@"key":@"\uF72D", @"keyname":@"page down", @"modifier":@0, @"action":@25},
		@{@"key":@" ", @"keyname":@"shift+space", @"modifier":@(COKeyModifierShift), @"action":@26},
		@{@"key":@" ", @"keyname":@"space", @"modifier":@0, @"action":@27},
		@{@"key":@"\uF729", @"keyname":@"home", @"modifier":@0, @"action":@28},
		@{@"key":@"\uF72B", @"keyname":@"end", @"modifier":@0, @"action":@29},
		@{@"key":@"\uF700", @"keyname":@"up arrow", @"modifier":@0, @"action":@30, @"value":@20},
		@{@"key":@"\uF701", @"keyname":@"down arrow", @"modifier":@0, @"action":@31, @"value":@20}
	];
	if (!horizontal) return vertical;
	return [vertical arrayByAddingObjectsFromArray:@[
		@{@"key":@"\uF702", @"keyname":@"left arrow", @"modifier":@0, @"action":@32, @"value":@20},
		@{@"key":@"\uF703", @"keyname":@"right arrow", @"modifier":@0, @"action":@33, @"value":@20}
	]];
}

+ (NSArray *)defaultKeyArrayMode2
{
	return COWithNavigationLetters(COScrollKeys(NO));
}

+ (NSArray *)defaultKeyArrayMode3
{
	return COWithNavigationLetters(COScrollKeys(YES));
}

+ (NSDictionary *)defaultKeyboardBindings
{
	return @{@"KeyArray": self.defaultKeyArray, @"KeyArrayMode2": self.defaultKeyArrayMode2,
			 @"KeyArrayMode3": self.defaultKeyArrayMode3};
}

+ (ShortcutMigration *)installMissingKeyArraysInDefaults:(NSUserDefaults *)settings
{
	NSDictionary *factory = self.defaultKeyboardBindings;
	ShortcutMigration *choice = [ShortcutMigration prepare:settings factory:factory];
	// A missing zoom table must not shadow letters from a saved common layout.
	BOOL newLayout = [settings arrayForKey:@"KeyArray"] == nil;
	if (newLayout) [settings setObject:factory[@"KeyArray"] forKey:@"KeyArray"];
	if (![settings arrayForKey:@"KeyArrayMode2"])
		[settings setObject:newLayout ? factory[@"KeyArrayMode2"] : COScrollKeys(NO) forKey:@"KeyArrayMode2"];
	if (![settings arrayForKey:@"KeyArrayMode3"])
		[settings setObject:newLayout ? factory[@"KeyArrayMode3"] : COScrollKeys(YES) forKey:@"KeyArrayMode3"];
	if (!choice) [ShortcutMigration adoptInstalledBindings:settings factory:factory];
	return choice;
}

+ (NSArray*)defaultMouseArray
{	
	return [NSMutableArray arrayWithObjects:
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:0],@"action",
			[NSNumber numberWithInt:0],@"button",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:1],@"action",
			[NSNumber numberWithInt:0],@"button",
			[NSNumber numberWithInt:1],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			 [NSNumber numberWithInt:6],@"action",
			 [NSNumber numberWithInt:2000],@"button",
			 [NSNumber numberWithInt:0],@"modifier",
			 [NSNumber numberWithBool:YES],@"switchAction",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			 [NSNumber numberWithInt:7],@"action",
			 [NSNumber numberWithInt:1000],@"button",
			 [NSNumber numberWithInt:0],@"modifier",
			 [NSNumber numberWithBool:YES],@"switchAction",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			 [NSNumber numberWithInt:14],@"action",
			 [NSNumber numberWithInt:4000],@"button",
			 [NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			 [NSNumber numberWithInt:15],@"action",
			 [NSNumber numberWithInt:3000],@"button",
			 [NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			 [NSNumber numberWithInt:49],@"action",
			 [NSNumber numberWithInt:7000],@"button",
			 [NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			 [NSNumber numberWithInt:50],@"action",
			 [NSNumber numberWithInt:8000],@"button",
			 [NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			 [NSNumber numberWithInt:63],@"action",
			 [NSNumber numberWithInt:6000],@"button",
			 [NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			 [NSNumber numberWithInt:64],@"action",
			 [NSNumber numberWithInt:5000],@"button",
			 [NSNumber numberWithInt:0],@"modifier",
			 nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:43],@"action",
			[NSNumber numberWithInt:2],@"button",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		nil];
}
+ (void)setDefaultMouseArray
{	
	[[NSUserDefaults standardUserDefaults] setObject:[PreferenceController defaultMouseArray] forKey:@"MouseArray"];
}

+ (NSArray*)defaultMouseArrayMode2
{	
	return [NSMutableArray arrayWithObjects:
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:41],@"action",
			[NSNumber numberWithInt:0],@"button",
			[NSNumber numberWithInt:100],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:42],@"action",
			[NSNumber numberWithInt:0],@"button",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		nil];
}
+ (void)setDefaultMouseArrayMode2
{
	[[NSUserDefaults standardUserDefaults] setObject:[PreferenceController defaultMouseArrayMode2] forKey:@"MouseArrayMode2"];
}

+ (NSArray*)defaultMouseArrayMode3
{	
	return [NSMutableArray arrayWithObjects:
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:41],@"action",
				[NSNumber numberWithInt:0],@"button",
				[NSNumber numberWithInt:100],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:42],@"action",
				[NSNumber numberWithInt:0],@"button",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			nil];
}
+ (void)setDefaultMouseArrayMode3
{
	[[NSUserDefaults standardUserDefaults] setObject:[PreferenceController defaultMouseArrayMode3] forKey:@"MouseArrayMode3"];
}

-(void)awakeFromNib
{		
	defaults = [NSUserDefaults standardUserDefaults];
	[self co_installReadingControls];
}

- (BOOL)co_isStaticLabel:(NSView *)view
{
	if (![view isKindOfClass:[NSTextField class]]) {
		return NO;
	}

	NSTextField *textField = (NSTextField*)view;
	return ![textField isEditable] && ![textField isBezeled] && ![textField drawsBackground];
}

- (NSTextField *)co_labelForControl:(NSView *)control maximumGap:(CGFloat)maximumGap
{
	return [self co_labelForControl:control minimumGap:0.0 maximumGap:maximumGap];
}

- (NSTextField *)co_labelForControl:(NSView *)control minimumGap:(CGFloat)minimumGap maximumGap:(CGFloat)maximumGap
{
	NSView *container = [control superview];
	NSRect controlFrame = [control frame];
	CGFloat controlMidY = NSMidY(controlFrame);
	NSTextField *bestLabel = nil;
	CGFloat bestScore = CGFLOAT_MAX;

	for (NSView *candidate in [container subviews]) {
		if (![self co_isStaticLabel:candidate]) {
			continue;
		}

		NSRect frame = [candidate frame];
		CGFloat gap = NSMinX(controlFrame) - NSMaxX(frame);
		CGFloat midDelta = fabs(NSMidY(frame) - controlMidY);
		CGFloat score;

		if (gap < minimumGap || gap > maximumGap || midDelta > 10.0) {
			continue;
		}

		score = midDelta * 100.0 + gap;
		if (score < bestScore) {
			bestScore = score;
			bestLabel = (NSTextField*)candidate;
		}
	}

	return bestLabel;
}

- (void)co_sizeLabelToFit:(NSTextField *)label
{
	NSRect frame;
	NSSize cellSize;

	if (!label) {
		return;
	}

	frame = [label frame];
	cellSize = [[label cell] cellSize];
	frame.size.width = ceil(cellSize.width);
	frame.size.height = MAX(frame.size.height, ceil(cellSize.height));
	[label setFrame:frame];
}

- (void)co_centerView:(NSView *)view onReferenceView:(NSView *)referenceView
{
	NSRect frame;
	CGFloat referenceMidY;

	if (!view || !referenceView) {
		return;
	}

	frame = [view frame];
	referenceMidY = NSMidY([referenceView frame]);
	frame.origin.y = round(referenceMidY - (frame.size.height / 2.0));
	[view setFrame:frame];
}

- (void)co_placeView:(NSView *)view afterView:(NSView *)previousView spacing:(CGFloat)spacing
{
	NSRect frame;

	if (!view || !previousView) {
		return;
	}

	frame = [view frame];
	frame.origin.x = NSMaxX([previousView frame]) + spacing;
	[view setFrame:frame];
}

- (void)co_installSecondaryDisplayControlsIfNeeded
{
	NSView *container;
	NSRect referenceFrame;
	NSRect checkFrame;

	if (secondaryDisplayBackgroundSyncCheck != nil || viewBackGroundColor == nil) {
		return;
	}

	container = [viewBackGroundColor superview];
	if (container == nil) {
		return;
	}

	referenceFrame = [viewBackGroundColor frame];
	checkFrame = NSMakeRect(205.0, NSMinY(referenceFrame) + 1.0, 220.0, 18.0);

	secondaryDisplayBackgroundSyncCheck = [[NSButton alloc] initWithFrame:checkFrame];
	[secondaryDisplayBackgroundSyncCheck setButtonType:NSButtonTypeSwitch];
	[secondaryDisplayBackgroundSyncCheck setTitle:NSLocalizedString(@"Sync background with external display", @"Preference checkbox")];
	[secondaryDisplayBackgroundSyncCheck sizeToFit];

	[container addSubview:secondaryDisplayBackgroundSyncCheck];
}

static NSPopUpButton *COCountMenu(NSString *label, int step, int maximum)
{
	NSPopUpButton *menu = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
	menu.controlSize = NSControlSizeSmall;
	menu.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
	menu.accessibilityLabel = label;
	for (int n = 1; n <= maximum; n += step) {
		[menu addItemWithTitle:@(n).stringValue];
		menu.lastItem.tag = n;
	}
	[menu.widthAnchor constraintEqualToConstant:50].active = YES;
	return menu;
}

static NSTextField *COLayoutLabel(NSString *string)
{
	NSTextField *label = [NSTextField labelWithString:string];
	label.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
	return label;
}

- (void)co_installLayoutMenus
{
	NSView *pane = layoutBox.contentView;
	if (!pane || shelfColumnsButton) return;
	shelfColumnsButton = COCountMenu(NSLocalizedString(@"Folder Browser slots", @""), 2, COMaxShelfColumns);
	thumbnailColumnsButton = COCountMenu(NSLocalizedString(@"Thumbnail columns", @""), 1, COMaxThumbnailColumns);
	thumbnailRowsButton = COCountMenu(NSLocalizedString(@"Thumbnail rows", @""), 1, COMaxThumbnailRows);
	NSGridView *grid = [NSGridView gridViewWithViews:@[
		@[COLayoutLabel(NSLocalizedString(@"Folder Browser", @"")), shelfColumnsButton,
		  COLayoutLabel(NSLocalizedString(@"slots", @"")), NSGridCell.emptyContentView, NSGridCell.emptyContentView],
		@[COLayoutLabel(NSLocalizedString(@"Thumbnails", @"")), thumbnailColumnsButton,
		  COLayoutLabel(NSLocalizedString(@"cols ×", @"")), thumbnailRowsButton, COLayoutLabel(NSLocalizedString(@"rows", @""))]
	]];
	grid.columnSpacing = 6;
	grid.rowSpacing = 6;
	grid.xPlacement = NSGridCellPlacementLeading;
	grid.yPlacement = NSGridCellPlacementCenter;
	[grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
	grid.translatesAutoresizingMaskIntoConstraints = NO;
	[pane addSubview:grid];
	[grid.centerXAnchor constraintEqualToAnchor:pane.centerXAnchor].active = YES;
	[grid.centerYAnchor constraintEqualToAnchor:pane.centerYAnchor].active = YES;
}

- (void)co_loadLayoutSettings
{
	COLayoutSettings layout = COReadLayoutSettings(defaults);
	[shelfColumnsButton selectItemWithTag:layout.shelfColumns];
	[thumbnailColumnsButton selectItemWithTag:layout.thumbnailColumns];
	[thumbnailRowsButton selectItemWithTag:layout.thumbnailRows];
}

- (void)co_saveLayoutSettings
{
	[defaults setInteger:shelfColumnsButton.selectedTag forKey:@"ShelfColumns"];
	[defaults setObject:@{@"column": @(thumbnailColumnsButton.selectedTag),
						  @"row": @(thumbnailRowsButton.selectedTag)} forKey:@"Thumbnail"];
}

- (void)co_installAppearanceLayoutIfNeeded
{
	NSTextField *viewBackgroundLabel;
	NSTextField *pageNumberBorderLabel;
	NSTextField *pageNumberBackgroundLabel;
	NSTextField *pageBarBorderLabel;
	NSTextField *pageBarBackgroundLabel;
	NSTextField *pageBarReadLabel;
	NSTextField *loupeSizeLabel;
	NSTextField *loupePowerLabel;
	NSTextField *advancedBufferingLabel;
	NSTextField *advancedBufferingCacheLabel;
	NSTextField *advancedUseCalayerLabel;
	NSTextField *advancedInterpolationLabel;
	NSTextField *advancedImageCacheLabel;
	NSTextField *advancedThumbnailCacheLabel;
	NSTextField *advancedOpenLinkLabel;
	NSArray *appearanceColorPopUpButtons;

	if (didInstallAppearanceLayout) {
		return;
	}

	[self co_installSecondaryDisplayControlsIfNeeded];
	[self co_installLayoutMenus];

	NSRect fitFrame = [fitOriginalCheck frame];
	fitFrame.size.width = MAX(fitFrame.size.width, ceil([fitOriginalCheck intrinsicContentSize].width));
	[fitOriginalCheck setFrame:fitFrame];

	viewBackgroundLabel = [self co_labelForControl:viewBackGroundColor maximumGap:120.0];
	pageNumberBorderLabel = [self co_labelForControl:pageBorderColor maximumGap:120.0];
	pageNumberBackgroundLabel = [self co_labelForControl:pageBGColor maximumGap:120.0];
	pageBarBorderLabel = [self co_labelForControl:pageBarBorderColor maximumGap:120.0];
	pageBarBackgroundLabel = [self co_labelForControl:pageBarBGColor maximumGap:120.0];
	pageBarReadLabel = [self co_labelForControl:pageBarReadedColor maximumGap:120.0];
	loupeSizeLabel = [self co_labelForControl:loupeSizeTextField maximumGap:80.0];
	loupePowerLabel = [self co_labelForControl:loupeRateTextField maximumGap:80.0];
	advancedBufferingLabel = [self co_labelForControl:bufferingModePopUpButton maximumGap:140.0];
	advancedBufferingCacheLabel = [self co_labelForControl:screenCacheTextField maximumGap:120.0];
	advancedUseCalayerLabel = [self co_labelForControl:useCalayerCheck minimumGap:-12.0 maximumGap:140.0];
	advancedInterpolationLabel = [self co_labelForControl:interpolationPopUpButton maximumGap:260.0];
	advancedImageCacheLabel = [self co_labelForControl:imageCacheTextField minimumGap:-10.0 maximumGap:140.0];
	advancedThumbnailCacheLabel = [self co_labelForControl:thumbnailCacheTextField minimumGap:-30.0 maximumGap:200.0];
	advancedOpenLinkLabel = [self co_labelForControl:openLinkPopUpButton maximumGap:320.0];
	appearanceColorPopUpButtons = [NSArray arrayWithObjects:
								   viewBackGroundColor,
								   pageColor,
								   pageBGColor,
								   pageBorderColor,
								   pageBarFontColor,
								   pageBarBGColor,
								   pageBarBorderColor,
								   pageBarReadedColor,
								   nil];
	for (NSView *colorPopUpButton in appearanceColorPopUpButtons) {
		NSRect frame = [colorPopUpButton frame];
		frame.size.width = MAX(frame.size.width, 106.0);
		[colorPopUpButton setFrame:frame];
	}

		if (viewBackgroundLabel) {
			[self co_sizeLabelToFit:viewBackgroundLabel];
			[self co_centerView:viewBackgroundLabel onReferenceView:viewBackGroundColor];
			[self co_placeView:viewBackGroundColor afterView:viewBackgroundLabel spacing:6.0];
			if (secondaryDisplayBackgroundSyncCheck) {
				[self co_centerView:secondaryDisplayBackgroundSyncCheck onReferenceView:viewBackGroundColor];
				[self co_placeView:secondaryDisplayBackgroundSyncCheck afterView:viewBackGroundColor spacing:12.0];
			}
		}

	if (pageNumberBorderLabel && pageNumberBackgroundLabel) {
		[self co_sizeLabelToFit:pageNumberBorderLabel];
		[self co_centerView:pageNumberBorderLabel onReferenceView:pageBorderColor];
		[self co_placeView:pageBorderColor afterView:pageNumberBorderLabel spacing:6.0];
		[self co_sizeLabelToFit:pageNumberBackgroundLabel];
		[self co_centerView:pageNumberBackgroundLabel onReferenceView:pageBorderColor];
		[self co_placeView:pageNumberBackgroundLabel afterView:pageBorderColor spacing:10.0];
		[self co_placeView:pageBGColor afterView:pageNumberBackgroundLabel spacing:6.0];
		[self co_centerView:pageBGColor onReferenceView:pageBorderColor];
	}

	if (pageBarBorderLabel && pageBarBackgroundLabel && pageBarReadLabel) {
		[self co_sizeLabelToFit:pageBarBorderLabel];
		[self co_centerView:pageBarBorderLabel onReferenceView:pageBarBorderColor];
		[self co_placeView:pageBarBorderColor afterView:pageBarBorderLabel spacing:6.0];
		[self co_sizeLabelToFit:pageBarBackgroundLabel];
		[self co_centerView:pageBarBackgroundLabel onReferenceView:pageBarBorderColor];
		[self co_placeView:pageBarBackgroundLabel afterView:pageBarBorderColor spacing:10.0];
		[self co_placeView:pageBarBGColor afterView:pageBarBackgroundLabel spacing:6.0];
		[self co_centerView:pageBarBGColor onReferenceView:pageBarBorderColor];
		[self co_sizeLabelToFit:pageBarReadLabel];
		[self co_centerView:pageBarReadLabel onReferenceView:pageBarBorderColor];
		[self co_placeView:pageBarReadLabel afterView:pageBarBGColor spacing:10.0];
		[self co_placeView:pageBarReadedColor afterView:pageBarReadLabel spacing:6.0];
		[self co_centerView:pageBarReadedColor onReferenceView:pageBarBorderColor];
	}

	if (loupeSizeLabel && loupePowerLabel) {
		[self co_sizeLabelToFit:loupeSizeLabel];
		[self co_centerView:loupeSizeLabel onReferenceView:loupeSizeTextField];
		[self co_placeView:loupeSizeTextField afterView:loupeSizeLabel spacing:6.0];
		[self co_sizeLabelToFit:loupePowerLabel];
		[self co_centerView:loupePowerLabel onReferenceView:loupeSizeTextField];
		[self co_placeView:loupePowerLabel afterView:loupeSizeTextField spacing:12.0];
		[self co_placeView:loupeRateTextField afterView:loupePowerLabel spacing:6.0];
		[self co_centerView:loupeRateTextField onReferenceView:loupeSizeTextField];
	}

	if (advancedBufferingLabel && advancedBufferingCacheLabel) {
		[self co_sizeLabelToFit:advancedBufferingLabel];
		[self co_centerView:advancedBufferingLabel onReferenceView:bufferingModePopUpButton];
		[self co_placeView:bufferingModePopUpButton afterView:advancedBufferingLabel spacing:6.0];
		[self co_sizeLabelToFit:advancedBufferingCacheLabel];
		[self co_centerView:advancedBufferingCacheLabel onReferenceView:bufferingModePopUpButton];
		[self co_placeView:advancedBufferingCacheLabel afterView:bufferingModePopUpButton spacing:10.0];
		[self co_placeView:screenCacheTextField afterView:advancedBufferingCacheLabel spacing:6.0];
		[self co_centerView:screenCacheTextField onReferenceView:bufferingModePopUpButton];
	}

	if (advancedUseCalayerLabel) {
		[self co_sizeLabelToFit:advancedUseCalayerLabel];
		[self co_centerView:advancedUseCalayerLabel onReferenceView:useCalayerCheck];
		[self co_placeView:useCalayerCheck afterView:advancedUseCalayerLabel spacing:6.0];
	}

	if (advancedInterpolationLabel) {
		[self co_sizeLabelToFit:advancedInterpolationLabel];
		[self co_centerView:advancedInterpolationLabel onReferenceView:interpolationPopUpButton];
		[self co_placeView:interpolationPopUpButton afterView:advancedInterpolationLabel spacing:6.0];
	}

	if (advancedImageCacheLabel) {
		[self co_sizeLabelToFit:advancedImageCacheLabel];
		[self co_centerView:advancedImageCacheLabel onReferenceView:imageCacheTextField];
		[self co_placeView:imageCacheTextField afterView:advancedImageCacheLabel spacing:6.0];
		[self co_centerView:imageCacheTextField onReferenceView:imageCacheTextField];
	}

	if (advancedThumbnailCacheLabel) {
		[self co_sizeLabelToFit:advancedThumbnailCacheLabel];
		[self co_centerView:advancedThumbnailCacheLabel onReferenceView:thumbnailCacheTextField];
		[self co_placeView:thumbnailCacheTextField afterView:advancedThumbnailCacheLabel spacing:6.0];
		[self co_centerView:thumbnailCacheTextField onReferenceView:thumbnailCacheTextField];
	}

	[self co_installPreviewCacheControls];
	if (storePreviewsCheck && openLinkPopUpButton) {
		NSRect frame = openLinkPopUpButton.frame;
		frame.origin.y -= 26;
		openLinkPopUpButton.frame = frame;
	}
	if (advancedOpenLinkLabel) {
		[self co_sizeLabelToFit:advancedOpenLinkLabel];
		[self co_centerView:advancedOpenLinkLabel onReferenceView:openLinkPopUpButton];
		[self co_placeView:openLinkPopUpButton afterView:advancedOpenLinkLabel spacing:6.0];
	}

	didInstallAppearanceLayout = YES;
}

/*
 Load/save pairs for -preferences' self-contained settings domains,
 extracted one domain at a time to shrink the ~700-line method without
 touching its overall load -> runModal -> save/cancel shape (see #92).
 */
- (void)co_loadLoupeSettings
{
	int loupeSize = (int)[defaults integerForKey:@"LoupeSize"];
	[loupeSizeTextField setStringValue:[NSString stringWithFormat:@"%i", loupeSize]];
	float loupeRate = [defaults floatForKey:@"LoupeRate"];
	[loupeRateTextField setStringValue:[NSString stringWithFormat:@"%f", loupeRate]];
}

- (void)co_saveLoupeSettings
{
	int loupeSize = [[loupeSizeTextField stringValue] intValue];
	[defaults setInteger:loupeSize forKey:@"LoupeSize"];
	float loupeRate = [[loupeRateTextField stringValue] floatValue];
	[defaults setFloat:loupeRate forKey:@"LoupeRate"];
}

- (COPreviewCache *)co_previewCache
{
	return COPreviewCache.sharedCache;
}

- (void)co_installPreviewCacheControls
{
	NSView *pane = thumbnailCacheTextField.superview;
	if (!pane || storePreviewsCheck) return;
	CGFloat mid = NSMidY(thumbnailCacheTextField.frame) - 29;
	storePreviewsCheck = [NSButton checkboxWithTitle:NSLocalizedString(@"Save previews to disk", @"")
		target:self action:@selector(co_updatePreviewLimitEnabled:)];
	storePreviewsCheck.toolTip = NSLocalizedString(@"Preview storage details", @"");
	[storePreviewsCheck sizeToFit];
	[storePreviewsCheck setFrameOrigin:NSMakePoint(17, round(mid - NSHeight(storePreviewsCheck.frame) / 2))];
	[pane addSubview:storePreviewsCheck];

	NSTextField *limit = [NSTextField labelWithString:NSLocalizedString(@"Preview limit", @"")];
	[limit sizeToFit];
	[self co_placeView:limit afterView:storePreviewsCheck spacing:16];
	[self co_centerView:limit onReferenceView:storePreviewsCheck];
	[pane addSubview:limit];

	previewLimitField = [NSTextField textFieldWithString:@""];
	previewLimitField.controlSize = NSControlSizeSmall;
	previewLimitField.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
	previewLimitField.alignment = NSTextAlignmentRight;
	previewLimitField.usesSingleLineMode = YES;
	previewLimitField.frame = NSMakeRect(0, 0, 84, NSHeight(thumbnailCacheTextField.frame));
	[previewLimitField setAccessibilityLabel:NSLocalizedString(@"Preview storage limit in MB", @"")];
	[self co_placeView:previewLimitField afterView:limit spacing:5];
	[self co_centerView:previewLimitField onReferenceView:storePreviewsCheck];
	[pane addSubview:previewLimitField];

	NSTextField *unit = [NSTextField labelWithString:NSLocalizedString(@"MB", @"Preview storage unit")];
	[unit sizeToFit];
	[self co_placeView:unit afterView:previewLimitField spacing:4];
	[self co_centerView:unit onReferenceView:storePreviewsCheck];
	[pane addSubview:unit];

	previewUsage = [NSTextField labelWithString:@""];
	previewUsage.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
	previewUsage.textColor = NSColor.secondaryLabelColor;
	previewUsage.alignment = NSTextAlignmentRight;
	previewUsage.frame = NSMakeRect(NSMaxX(unit.frame) + 12, 0, 92, ceil(previewUsage.intrinsicContentSize.height));
	previewUsage.toolTip = NSLocalizedString(@"Preview storage used", @"");
	[previewUsage setAccessibilityLabel:previewUsage.toolTip];
	[self co_centerView:previewUsage onReferenceView:storePreviewsCheck];
	[pane addSubview:previewUsage];

	clearPreviewsButton = [NSButton buttonWithTitle:NSLocalizedString(@"Clear previews", @"")
		target:self action:@selector(co_clearPreviews:)];
	clearPreviewsButton.controlSize = NSControlSizeSmall;
	clearPreviewsButton.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
	clearPreviewsButton.toolTip = NSLocalizedString(@"Clear saved previews now", @"");
	[clearPreviewsButton setAccessibilityLabel:clearPreviewsButton.toolTip];
	[clearPreviewsButton sizeToFit];
	[self co_placeView:clearPreviewsButton afterView:previewUsage spacing:8];
	[self co_centerView:clearPreviewsButton onReferenceView:storePreviewsCheck];
	[pane addSubview:clearPreviewsButton];
}

- (void)co_updatePreviewLimitEnabled:(id)sender
{
	previewLimitField.enabled = storePreviewsCheck.state == NSControlStateValueOn;
}

- (NSUInteger)co_previewByteLimit
{
	// Reject partial numbers: interpreting “2 GB” as 2 MB would discard previews.
	NSString *text = [previewLimitField.stringValue stringByApplyingTransform:NSStringTransformFullwidthToHalfwidth reverse:NO];
	NSScanner *scanner = [NSScanner scannerWithString:text];
	long long megabytes;
	if (![scanner scanLongLong:&megabytes] || !scanner.isAtEnd || megabytes < 1 ||
		megabytes > INT64_MAX / (int64_t)COPreviewMegabyte) return 0;
	return (NSUInteger)megabytes * COPreviewMegabyte;
}

- (void)co_showPreviewUsage:(int64_t)bytes
{
	previewUsage.stringValue = bytes < 0 ? @"—" :
		[NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
	// If the database cannot be read, still allow the user to clear it.
	clearPreviewsButton.enabled = bytes != 0;
}

- (void)co_updatePreviewUsage
{
	if (clearingPreviews) return;
	NSUInteger request = ++previewUsageRequest;
	previewUsage.stringValue = @"…";
	clearPreviewsButton.enabled = NO;
	[[self co_previewCache] measureWithCompletion:^(int64_t bytes) {
		if (request == previewUsageRequest) [self co_showPreviewUsage:bytes];
	}];
}

- (void)co_clearPreviews:(id)sender
{
	if (clearingPreviews) return;
	clearingPreviews = YES;
	++previewUsageRequest;
	clearPreviewsButton.enabled = NO;
	previewUsage.stringValue = @"…";
	[[self co_previewCache] clearWithCompletion:^(BOOL success) {
		clearingPreviews = NO;
		if (success) [self co_showPreviewUsage:0];
		else {
			previewUsage.stringValue = NSLocalizedString(@"Clear failed", @"");
			clearPreviewsButton.enabled = YES;
		}
	}];
}

- (void)co_loadCacheSettings
{
	if (storePreviewsCheck) {
		storePreviewsCheck.state = self.co_previewCache.enabled ? NSControlStateValueOn : NSControlStateValueOff;
		previewLimitField.stringValue = [NSString stringWithFormat:@"%lu", self.co_previewCache.byteLimit / COPreviewMegabyte];
		[self co_updatePreviewLimitEnabled:nil];
		[self co_updatePreviewUsage];
	}
	int imageCache = (int)[defaults integerForKey:@"ImageCache"];
	[imageCacheTextField setStringValue:[NSString stringWithFormat:@"%i", imageCache]];
	int screenCache = (int)[defaults integerForKey:@"ScreenCache"];
	[screenCacheTextField setStringValue:[NSString stringWithFormat:@"%i", screenCache]];
	int thumbnailCache = (int)[defaults integerForKey:@"ThumbnailCache"];
	[thumbnailCacheTextField setStringValue:[NSString stringWithFormat:@"%i", thumbnailCache]];
}

- (void)co_saveCacheSettings
{
	if (storePreviewsCheck) {
		BOOL enabled = storePreviewsCheck.state == NSControlStateValueOn;
		if (enabled) self.co_previewCache.byteLimit = [self co_previewByteLimit];
		self.co_previewCache.enabled = enabled;
	}
	int imageCache = [[imageCacheTextField stringValue] intValue];
	[defaults setInteger:imageCache forKey:@"ImageCache"];
	int screenCache = [[screenCacheTextField stringValue] intValue];
	[defaults setInteger:screenCache forKey:@"ScreenCache"];
	int thumbnailCache = [[thumbnailCacheTextField stringValue] intValue];
	[defaults setInteger:thumbnailCache forKey:@"ThumbnailCache"];
}

- (void)co_loadViewSettings
{
	viewBackGroundColor.currentColor = COStoredColor(defaults, @"ViewBackGroundColor", NSColor.blackColor);
	if ([defaults objectForKey:@"SyncSecondaryDisplayBackground"] != nil) {
		[secondaryDisplayBackgroundSyncCheck setState:[defaults boolForKey:@"SyncSecondaryDisplayBackground"] ? NSControlStateValueOn : NSControlStateValueOff];
	} else {
		[secondaryDisplayBackgroundSyncCheck setState:([defaults integerForKey:@"SecondaryDisplayMode"] != 0) ? NSControlStateValueOn : NSControlStateValueOff];
	}
}

- (void)co_saveViewSettings
{
	COStoreAppearance(defaults, @"ViewBackGroundColor", viewBackGroundColor.currentColor);
	[defaults setBool:([secondaryDisplayBackgroundSyncCheck state] == NSControlStateValueOn) forKey:@"SyncSecondaryDisplayBackground"];
}

static NSPopUpButton *COReadingPopup(NSString *label, NSArray<NSString *> *titles, CGFloat width)
{
	NSPopUpButton *menu = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
	menu.controlSize = NSControlSizeSmall;
	menu.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
	menu.accessibilityLabel = label;
	[menu addItemsWithTitles:titles];
	[menu.widthAnchor constraintEqualToConstant:width].active = YES;
	return menu;
}

- (void)co_installReadingControls
{
	NSView *pane = readingBox.contentView;
	if (!pane || readingDirection) return;
	NSString *direction = NSLocalizedString(@"Reading Direction", @"");
	NSString *order = NSLocalizedString(@"Sort Order", @"");
	readingDirection = COReadingPopup(direction, COReadingDirections(), 152);
	showBookSpreads = [NSButton checkboxWithTitle:NSLocalizedString(@"Show books as spreads", @"") target:nil action:NULL];
	showBookSpreads.controlSize = NSControlSizeSmall;
	showBookSpreads.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
	sortField = COReadingPopup(NSLocalizedString(@"Sort By", @""), @[NSLocalizedString(@"Name", @""),
		NSLocalizedString(@"Creation Date", @""), NSLocalizedString(@"Modification Date", @"")], 152);
	[sortField itemAtIndex:1].tag = 2;
	[sortField itemAtIndex:2].tag = 3;
	sortOrder = COReadingPopup(order, @[NSLocalizedString(@"Ascending", @""), NSLocalizedString(@"Descending", @"")], 113);
	NSGridView *grid = [NSGridView gridViewWithViews:@[
		@[COLayoutLabel(direction), readingDirection, showBookSpreads],
		@[COLayoutLabel(order), sortField, sortOrder]
	]];
	grid.columnSpacing = 12;
	grid.rowSpacing = 9;
	grid.xPlacement = NSGridCellPlacementLeading;
	grid.yPlacement = NSGridCellPlacementCenter;
	grid.translatesAutoresizingMaskIntoConstraints = NO;
	[pane addSubview:grid];
	[grid.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor constant:14].active = YES;
	[grid.topAnchor constraintEqualToAnchor:pane.topAnchor constant:11].active = YES;
}

- (void)co_loadReadingSettings
{
	COReadingSettings values = COReadingDefaults(defaults);
	[readingDirection selectItemAtIndex:values.readMode & 1];
	showBookSpreads.state = (values.readMode & 2) ? NSControlStateValueOff : NSControlStateValueOn;
	[sortField selectItemWithTag:values.sortMode];
	[sortOrder selectItemAtIndex:values.descending ? 1 : 0];
}

- (void)co_saveReadingSettings
{
	COSaveReadingDefaults(defaults, (COReadingSettings){
		.readMode = (int)readingDirection.indexOfSelectedItem | (showBookSpreads.state == NSControlStateValueOn ? 0 : 2),
		.sortMode = (int)sortField.selectedTag,
		.descending = sortOrder.indexOfSelectedItem == 1
	});
}

- (void)co_loadHistorySettings
{
	if ([defaults boolForKey:@"AlwaysRememberLastPage"]) {
		[alwaysRememberLastCheck setState:NSControlStateValueOn];
	} else {
		[alwaysRememberLastCheck setState:NSControlStateValueOff];
	}

	[goToLastPopUpButton selectItemAtIndex:[defaults integerForKey:@"GoToLastPage"]];

	numberOfOpenRecentTextField.integerValue = [defaults integerForKey:@"OpenRecentLimit"];
}

- (void)co_saveHistorySettings
{
	if ([alwaysRememberLastCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"AlwaysRememberLastPage"];
	} else {
		[defaults setBool:NO forKey:@"AlwaysRememberLastPage"];
	}
	[defaults setInteger:[[numberOfOpenRecentTextField stringValue] intValue] forKey:@"OpenRecentLimit"];

	[defaults setInteger:[goToLastPopUpButton indexOfSelectedItem] forKey:@"GoToLastPage"];
}

- (void)co_loadPageNumberSettings
{
	showPageNumCheck.state = [defaults boolForKey:@"ShowNumber"] ? NSControlStateValueOn : NSControlStateValueOff;
	pageNumAutoHideCheck.state = [defaults boolForKey:@"PageNumAutoHide"] ? NSControlStateValueOn : NSControlStateValueOff;
	NSColor *backdrop = [NSColor.blackColor colorWithAlphaComponent:0.8];
	[self co_setPreviewFont:COStoredFont(defaults, @"TextFont", [ViewerAccessoryGeometry defaultPageNumberFont])
			   forTextField:fontTextField];
	pageColor.currentColor = COStoredColor(defaults, @"TextColor", NSColor.whiteColor);
	pageBGColor.currentColor = COStoredColor(defaults, @"TextBGColor", backdrop);
	pageBorderColor.currentColor = COStoredColor(defaults, @"TextBorderColor", backdrop);
	fontTextField.textColor = pageColor.currentColor;
	fontTextField.backgroundColor = pageBGColor.currentColor;
}

- (void)co_savePageNumberSettings
{
	[defaults setInteger:[accessorySettingView pageNumPosition] forKey:@"PageNumPosition"];
	[defaults setObject:@{@"x": @0, @"y": @0} forKey:@"Margin_Page"];
	COStoreAppearance(defaults, @"TextFont", fontTextField.font);
	COStoreAppearance(defaults, @"TextColor", pageColor.currentColor);
	COStoreAppearance(defaults, @"TextBGColor", pageBGColor.currentColor);
	COStoreAppearance(defaults, @"TextBorderColor", pageBorderColor.currentColor);
	[defaults setBool:showPageNumCheck.state == NSControlStateValueOn forKey:@"ShowNumber"];
	[defaults setBool:pageNumAutoHideCheck.state == NSControlStateValueOn forKey:@"PageNumAutoHide"];
}

- (void)co_loadPageBarSettings
{
	showPageBarCheck.state = [defaults boolForKey:@"ShowPageBar"] ? NSControlStateValueOn : NSControlStateValueOff;
	pageBarAutoHideCheck.state = [defaults boolForKey:@"PageBarAutoHide"] ? NSControlStateValueOn : NSControlStateValueOff;
	pageBarShowThumbCheck.state = [defaults boolForKey:@"PageBarShowThumbnail"] ? NSControlStateValueOn : NSControlStateValueOff;
	[self co_setPreviewFont:COStoredFont(defaults, @"PageBarTextFont", [NSFont userFontOfSize:14])
			   forTextField:pageBarFontTextField];
	pageBarBGColor.currentColor = COStoredColor(defaults, @"PageBarBGColor", [NSColor.blackColor colorWithAlphaComponent:0.8]);
	pageBarBorderColor.currentColor = COStoredColor(defaults, @"PageBarBorderColor", NSColor.whiteColor);
	pageBarReadedColor.currentColor = COStoredColor(defaults, @"PageBarReadedColor", [NSColor.whiteColor colorWithAlphaComponent:0.5]);
	pageBarFontColor.currentColor = COStoredColor(defaults, @"PageBarFontColor", NSColor.whiteColor);
	pageBarFontTextField.textColor = pageBarFontColor.currentColor;
	pageBarFontTextField.backgroundColor = pageBarBGColor.currentColor;
}

- (void)co_savePageBarSettings
{
	[defaults setInteger:[accessorySettingView pageNumPosition] forKey:@"PageBarPosition"];
	[defaults setObject:@{@"x": @0, @"y": @0} forKey:@"Margin_PageBar"];
	[defaults setObject:[accessorySettingView pageBarSize] forKey:@"PageBarSize"];
	COStoreAppearance(defaults, @"PageBarBGColor", pageBarBGColor.currentColor);
	COStoreAppearance(defaults, @"PageBarBorderColor", pageBarBorderColor.currentColor);
	COStoreAppearance(defaults, @"PageBarReadedColor", pageBarReadedColor.currentColor);
	COStoreAppearance(defaults, @"PageBarFontColor", pageBarFontColor.currentColor);
	COStoreAppearance(defaults, @"PageBarTextFont", pageBarFontTextField.font);
	[defaults setBool:showPageBarCheck.state == NSControlStateValueOn forKey:@"ShowPageBar"];
	[defaults setBool:pageBarAutoHideCheck.state == NSControlStateValueOn forKey:@"PageBarAutoHide"];
	[defaults setBool:pageBarShowThumbCheck.state == NSControlStateValueOn forKey:@"PageBarShowThumbnail"];
}

- (void)dealloc
{
	[secondaryDisplayBackgroundSyncCheck release];
	if (@available(macOS 13, *)) [session release];
	[inputView release];
	[inputEditor release];
	[_cleanup release];
	[super dealloc];
}

- (void)co_loadInputSettings
{
	[controller cancelRemoteInput];
	if (!inputEditor) {
		inputEditor = [[InputBindingEditor alloc] init];
		inputView = [[InputPreferencesView alloc] initWithFrame:inputTab.view.bounds];
		[inputTab.view addSubview:inputView];
		__block Controller *owner = controller; // Non-retaining under MRC.
		[inputView configure:inputEditor keys:keyActions mouse:mouseActions
			scroll:canScrollActionPopUpButton wheel:wheelSlider
			cancelRemote:^{ [owner cancelRemoteInput]; }];
	}
	NSDictionary *factory = @{
		@"KeyArray": [PreferenceController defaultKeyArray],
		@"KeyArrayMode2": [PreferenceController defaultKeyArrayMode2],
		@"KeyArrayMode3": [PreferenceController defaultKeyArrayMode3],
		@"MouseArray": [PreferenceController defaultMouseArray],
		@"MouseArrayMode2": [PreferenceController defaultMouseArrayMode2],
		@"MouseArrayMode3": [PreferenceController defaultMouseArrayMode3]
	};
	NSMutableDictionary *arrays = [NSMutableDictionary dictionaryWithDictionary:[ShortcutMigration activeBindings:defaults]];
	for (NSString *key in factory) if (!arrays[key]) arrays[key] = [defaults arrayForKey:key] ?: @[];
	[inputEditor begin:arrays];
	[inputView start:factory defaults:defaults];
}

- (BOOL)isRecordingRemote
{
	return NSApp.modalWindow == preferences && inputTab.tabView.selectedTabViewItem == inputTab && inputView.recordingRemote;
}

- (void)recordRemote:(NSString *)characters
{
	if ([self isRecordingRemote]) [inputView recordRemote:characters];
}

- (void)co_loadGeneralSettings
{
	BOOL fitOriginal = [defaults boolForKey:@"FitOriginal"];
	BOOL rememberBookSettings = [defaults boolForKey:@"RememberBookSettings"];
	double sliderValue = COSlideshowDelay([defaults doubleForKey:@"SlideshowDelay"]);
	int loopCheck = (int)[defaults integerForKey:@"LoopCheck"];

	int maxEnlargement = (int)[defaults integerForKey:@"MaxEnlargement"];
	int singleSetting = (int)[defaults integerForKey:@"SingleSetting"];
	BOOL readSubFolder = [defaults boolForKey:@"ReadSubFolder"];
	float wheelSensitivity = [defaults floatForKey:@"WheelSensitivity"];
	BOOL openLastFolder = [defaults boolForKey:@"OpenLastFolder"];
    BOOL useCalayer = [defaults boolForKey:@"UseCALayer"];

	int prevPageAction = (int)[defaults integerForKey:@"PrevPageMode"];
	int canScrollAction = (int)[defaults integerForKey:@"CanScrollMode"];

	[prevPageActionPopUpButton selectItemAtIndex:prevPageAction];
	[canScrollActionPopUpButton selectItemAtIndex:canScrollAction];

	[hideMenubarCheck setState:[defaults boolForKey:@"DontHideMenuBar"] ? NSControlStateValueOff : NSControlStateValueOn];
	if ([defaults boolForKey:@"ShowThumbnailWhenOpen"]) {
		[showThumbnailCheck setState:NSControlStateValueOn];
	} else {
		[showThumbnailCheck setState:NSControlStateValueOff];
	}

	/*pdf link*/
	[openLinkPopUpButton selectItemAtIndex:[defaults integerForKey:@"OpenLinkMode"]];

	/*change current folder*/
	[changeCurrentFolderPopUpButton selectItemAtIndex:[defaults integerForKey:@"ChangeCurrentFolder"]];

	[interpolationPopUpButton selectItemAtIndex:[defaults integerForKey:@"Interpolation"]];

	[bufferingModePopUpButton selectItemAtIndex:[defaults integerForKey:@"BufferingMode"]];
	if ([bufferingModePopUpButton indexOfSelectedItem]==1) {
		[screenCacheTextField setEnabled:NO];
	} else {
		[screenCacheTextField setEnabled:YES];
	}

	if (fitOriginal) {
		[fitOriginalCheck setState:NSControlStateValueOn];
	} else {
		[fitOriginalCheck setState:NSControlStateValueOff];
	}

	if (wheelSensitivity == 0.0) {
		[wheelSlider setFloatValue:0.0];
	} else {
		[wheelSlider setFloatValue:(2.1-wheelSensitivity)];
	}

	if (rememberBookSettings) {
		[rememberBookSettingsCheck setState:NSControlStateValueOn];
	} else {
		[rememberBookSettingsCheck setState:NSControlStateValueOff];
	}

	if (openLastFolder == YES) {
		[openLastFolderCheck setState:NSControlStateValueOn];
	} else {
		[openLastFolderCheck setState:NSControlStateValueOff];
	}

    if (useCalayer == YES) {
        [useCalayerCheck setState:NSControlStateValueOn];
    } else {
        [useCalayerCheck setState:NSControlStateValueOff];
    }

	[self co_loadLayoutSettings];

	[singleSettingTextField setStringValue:[NSString stringWithFormat:@"%i", singleSetting]];

	[imageScopePopUpButton selectItemAtIndex:readSubFolder ? 1 : 0];
	[folderOpenPopUpButton selectItemAtIndex:COStartsReadingFolders(defaults) ? 0 : 1];

	if (loopCheck == 0) {
		//loop
		[loopPopUpButton selectItemAtIndex:0];
	} else if (loopCheck == 1) {
		//folder first
		[loopPopUpButton selectItemAtIndex:1];
	} else if (loopCheck == 2) {
		//folder
		[loopPopUpButton selectItemAtIndex:2];
	} else if (loopCheck == 3) {
		//none
		[loopPopUpButton selectItemAtIndex:3];
	}

	if (maxEnlargement == 0) {
		[enlargePopUpButton selectItemAtIndex:5];
	} else if (maxEnlargement == 1) {
		[enlargePopUpButton selectItemAtIndex:0];
	} else if (maxEnlargement == 2) {
		[enlargePopUpButton selectItemAtIndex:1];
	} else if (maxEnlargement == 3) {
		[enlargePopUpButton selectItemAtIndex:2];
	} else if (maxEnlargement == 4) {
		[enlargePopUpButton selectItemAtIndex:3];
	} else if (maxEnlargement == 5) {
		[enlargePopUpButton selectItemAtIndex:4];
	}

	[slideshowSlider setDoubleValue:sliderValue];
	[slideshowTextField setStringValue:[NSString stringWithFormat:@"%.1f", sliderValue]];
}

- (void)co_saveGeneralSettings
{
	BOOL fitOriginal;
	if ([fitOriginalCheck state] == NSControlStateValueOn) {
		fitOriginal = YES;
	} else {
		fitOriginal = NO;
	}

	[defaults setBool:fitOriginal forKey:@"FitOriginal"];

	int bufferingMode = (int)[bufferingModePopUpButton indexOfSelectedItem];
	[defaults setInteger:bufferingMode forKey:@"BufferingMode"];

	BOOL rememberBookSettings;
	if ([rememberBookSettingsCheck state] == NSControlStateValueOn) {
		rememberBookSettings = YES;
	} else {
		rememberBookSettings = NO;
	}

	[defaults setBool:rememberBookSettings forKey:@"RememberBookSettings"];

	BOOL openLastFolder;
	if ([openLastFolderCheck state] == NSControlStateValueOn) {
		openLastFolder = YES;
	} else {
		openLastFolder = NO;
	}
	[defaults setBool:openLastFolder forKey:@"OpenLastFolder"];

	[defaults setBool:imageScopePopUpButton.indexOfSelectedItem == 1 forKey:@"ReadSubFolder"];
	[defaults setBool:folderOpenPopUpButton.indexOfSelectedItem == 0 forKey:COOpenImageFoldersAsBooksKey];

    BOOL useCalayer;
    if ([useCalayerCheck state] == NSControlStateValueOn) {
        useCalayer = YES;
    } else {
        useCalayer = NO;
    }
    [defaults setBool:useCalayer forKey:@"UseCALayer"];

	int loopCheck = 0;
	int loopIndex = (int)[loopPopUpButton indexOfSelectedItem];
	if (loopIndex == 0){
		loopCheck = 0;
	} else if (loopIndex == 1){
		loopCheck = 1;
	} else if (loopIndex == 2){
		loopCheck = 2;
	} else if (loopIndex == 3){
		loopCheck = 3;
	}
	[defaults setInteger:loopCheck forKey:@"LoopCheck"];

	int singleSetting = [[singleSettingTextField stringValue] intValue];
	[defaults setInteger:singleSetting forKey:@"SingleSetting"];

	int interpolationIndex = (int)[interpolationPopUpButton indexOfSelectedItem];
	[defaults setInteger:interpolationIndex forKey:@"Interpolation"];

	int maxEnlargement = 0;
	int enlargementIndex = (int)[enlargePopUpButton indexOfSelectedItem];
	if (enlargementIndex == 0){
		maxEnlargement = 1;
	} else if (enlargementIndex == 1){
		maxEnlargement = 2;
	} else if (enlargementIndex == 2){
		maxEnlargement = 3;
	} else if (enlargementIndex == 3){
		maxEnlargement = 4;
	} else if (enlargementIndex == 4){
		maxEnlargement = 5;
	} else if (enlargementIndex == 5){
		maxEnlargement = 0;
	}
	[defaults setInteger:maxEnlargement forKey:@"MaxEnlargement"];

	float wheelSensitivity;
	if ([wheelSlider floatValue] == 0.0) {
		wheelSensitivity = 0.0;
	} else {
		wheelSensitivity = (2.1-[wheelSlider floatValue]);
	}

	[defaults setFloat:wheelSensitivity forKey:@"WheelSensitivity"];

	[self co_saveLayoutSettings];

	[defaults setDouble:COSlideshowDelay(slideshowTextField.doubleValue) forKey:@"SlideshowDelay"];

	int prevPageAction = (int)[prevPageActionPopUpButton indexOfSelectedItem];
	int canScrollAction = (int)[canScrollActionPopUpButton indexOfSelectedItem];
	[defaults setInteger:prevPageAction forKey:@"PrevPageMode"];
	[defaults setInteger:canScrollAction forKey:@"CanScrollMode"];

	[defaults setBool:([hideMenubarCheck state] != NSControlStateValueOn) forKey:@"DontHideMenuBar"];
	if ([showThumbnailCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	} else {
		[defaults setBool:NO forKey:@"ShowThumbnailWhenOpen"];
	}

	[defaults setInteger:[openLinkPopUpButton indexOfSelectedItem] forKey:@"OpenLinkMode"];

	[defaults setInteger:[changeCurrentFolderPopUpButton indexOfSelectedItem] forKey:@"ChangeCurrentFolder"];
}

- (BOOL)tabView:(NSTabView *)tabView shouldSelectTabViewItem:(NSTabViewItem *)item
{
	// Move focus out of the outgoing pane before AppKit transfers it to the next field.
	NSWindow *panel = tabView.window;
	NSResponder *focus = panel.firstResponder;
	if (item == tabView.selectedTabViewItem || ![focus isKindOfClass:NSView.class] ||
		![(NSView *)focus isDescendantOf:tabView.selectedTabViewItem.view]) return YES;
	return [panel makeFirstResponder:panel.contentView];
}

- (void)tabView:(NSTabView *)tabView didSelectTabViewItem:(NSTabViewItem *)item
{
	if (@available(macOS 13, *)) [session selectionChanged];
}

- (void)preferences
{
	[accessorySettingView setPreferences];
	[self co_installAppearanceLayoutIfNeeded];

	[self co_loadInputSettings];
	[self co_loadGeneralSettings];
	[self co_loadReadingSettings];
	[self co_loadHistorySettings];
	[self co_loadPageBarSettings];
	[self co_loadLoupeSettings];
	[self co_loadViewSettings];
	[self co_loadCacheSettings];
	[self co_loadPageNumberSettings];

	if (@available(macOS 13, *)) {
		if (!session) {
			session = [[PreferencesSession alloc] init];
			session.tabs = inputTab.tabView;
			session.reopen = openLastFolderCheck;
			session.rememberPosition = alwaysRememberLastCheck;
			session.rememberChanges = rememberBookSettingsCheck;
			session.spreads = showBookSpreads;
			session.resume = goToLastPopUpButton;
			session.direction = readingDirection;
			session.sortField = sortField;
			session.sortOrder = sortOrder;
			session.enlargement = enlargePopUpButton;
			session.folderView = folderOpenPopUpButton;
			session.imageScope = imageScopePopUpButton;
			session.loop = loopPopUpButton;
			session.previous = prevPageActionPopUpButton;
			session.recentCount = numberOfOpenRecentTextField;
			session.singleWidth = singleSettingTextField;
			session.interval = slideshowTextField;
			session.slider = slideshowSlider;
			AppearanceControls *appearance = session.appearance;
			appearance.background = viewBackGroundColor;
			appearance.syncBackground = secondaryDisplayBackgroundSyncCheck;
			appearance.fitOriginal = fitOriginalCheck;
			appearance.hideMenu = hideMenubarCheck;
			appearance.showThumbnails = showThumbnailCheck;
			appearance.shelfColumns = shelfColumnsButton;
			appearance.thumbnailColumns = thumbnailColumnsButton;
			appearance.thumbnailRows = thumbnailRowsButton;
			appearance.loupeSize = loupeSizeTextField;
			appearance.loupeRate = loupeRateTextField;
			appearance.number.show = showPageNumCheck;
			appearance.number.autoHide = pageNumAutoHideCheck;
			appearance.number.preview = fontTextField;
			appearance.number.fontButton = pageNumberFontButton;
			appearance.number.textColor = pageColor;
			appearance.number.background = pageBGColor;
			appearance.number.border = pageBorderColor;
			appearance.bar.show = showPageBarCheck;
			appearance.bar.autoHide = pageBarAutoHideCheck;
			appearance.bar.preview = pageBarFontTextField;
			appearance.bar.fontButton = pageBarFontButton;
			appearance.bar.textColor = pageBarFontColor;
			appearance.bar.background = pageBarBGColor;
			appearance.bar.border = pageBarBorderColor;
			appearance.barThumbnails = pageBarShowThumbCheck;
			appearance.readColor = pageBarReadedColor;
			__block PreferenceController *owner = self; // Non-retaining under MRC.
			NSString *resetTitle = NSLocalizedString(@"Appearance.Reset", @"");
			appearance.number.resetButton = [NSButton buttonWithTitle:resetTitle target:self action:@selector(resetPageNumberAppearance:)];
			appearance.bar.resetButton = [NSButton buttonWithTitle:resetTitle target:self action:@selector(resetPageBarAppearance:)];
			appearance.position = ^{ [owner setPosition:nil]; };
			appearance.resetPosition = ^{ [owner resetPageBarPositionAndSize:nil]; };
			[session installIn:preferences];
		}
		[session refresh];
	}

	if (window.visible) preferences.level = NSModalPanelWindowLevel;
	[preferences makeFirstResponder:preferences.contentView];
	NSModalResponse result = [NSApp runModalForWindow:preferences];
	[inputView finish];
	[preferences orderOut:self];
	if (result != NSModalResponseOK) {
		[inputEditor cancel];
		if (result == NSModalResponseAbort) [NSApp.keyWindow makeKeyAndOrderFront:self];
		return;
	}

	[self co_saveGeneralSettings];
	if (inputEditor.hasChanges && ![inputEditor commitTo:defaults]) {
		NSAlert *alert = [[[NSAlert alloc] init] autorelease];
		alert.messageText = NSLocalizedString(@"Input.SaveFailed", @"");
		[alert runModal];
	}
	[inputEditor cancel];
	[self co_savePageNumberSettings];
	[self co_savePageBarSettings];
	[self co_saveLoupeSettings];
	[self co_saveCacheSettings];
	[self co_saveViewSettings];
	[self co_saveReadingSettings];
	[self co_saveHistorySettings];
	if (window.visible) [NSApp.keyWindow makeKeyAndOrderFront:self];
	[controller setPreferences];
}

- (IBAction)sheetOk:(id)sender
{
	if (preferences.attachedSheet) return;
	if (![preferences makeFirstResponder:nil]) return;
	if (storePreviewsCheck.state == NSControlStateValueOn && ![self co_previewByteLimit]) {
		[advancedTab.tabView selectTabViewItem:advancedTab];
		NSAlert *alert = [[[NSAlert alloc] init] autorelease];
		alert.messageText = NSLocalizedString(@"Enter a whole number of at least 1 MB for the preview limit.", @"");
		[alert runModal];
		[previewLimitField selectText:nil];
		return;
	}
	[NSApp stopModalWithCode:NSModalResponseOK];
}

- (IBAction)sheetCancel:(id)sender
{
	if (preferences.attachedSheet) return;
	[NSApp stopModalWithCode:NSModalResponseCancel];
}

- (IBAction)setValueToSlider:(id)sender
{
	slideshowSlider.doubleValue = COSlideshowDelay(slideshowTextField.doubleValue);
}

- (IBAction)sliderMoved:(id)sender
{
    [slideshowTextField setStringValue:[NSString stringWithFormat:@"%.1f", [slideshowSlider floatValue]]];
}

- (IBAction)changeBufferingMode:(id)sender
{
	if ([bufferingModePopUpButton indexOfSelectedItem]==1) {
		[screenCacheTextField setEnabled:NO];
	} else {
		[screenCacheTextField setEnabled:YES];
	}
}

- (IBAction)disposeSettings:(id)sender
{
	if (preferences.attachedSheet || self.cleanup) return;
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"Disposing of settings", @"");
	alert.informativeText = NSLocalizedString(@"Remove settings, bookmarks, and reading positions for deleted books?", @"");
	[alert addButtonWithTitle:NSLocalizedString(@"Remove", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
	[alert beginSheetModalForWindow:preferences completionHandler:^(NSModalResponse response) {
		if (response == NSAlertFirstButtonReturn) [self beginSettingsCleanup];
	}];
}

- (void)beginSettingsCleanup
{
	COBookRecords *records = [[[COBookRecords alloc] initWithDefaults:defaults] autorelease];
	COSettingsCleanup *job = [records settingsCleanup];
	self.cleanup = job;
	disposeSettingProgress.maxValue = job.count;
	disposeSettingProgress.doubleValue = 0;
	[preferences beginSheet:disposeSettingPanel completionHandler:^(NSModalResponse response) {
		[disposeSettingPanel orderOut:self];
		if (self.cleanup == job) self.cleanup = nil;
		NSAlert *result = [[[NSAlert alloc] init] autorelease];
		if (response == NSModalResponseOK) {
			result.messageText = NSLocalizedString(@"Disposing of settings was completed", @"");
			result.informativeText = [NSString localizedStringWithFormat:
				NSLocalizedString(@"Records removed: %lu. Deferred: %lu.", @""), (unsigned long)job.removed, (unsigned long)job.deferred];
		} else {
			result.messageText = NSLocalizedString(@"Disposing of settings was canceled", @"");
		}
		[result beginSheetModalForWindow:preferences completionHandler:nil];
	}];
	[self scheduleSettingsCleanup:job];
}

- (void)scheduleSettingsCleanup:(COSettingsCleanup *)job
{
	// Preferences runs a modal event loop while the progress sheet is open.
	[self performSelector:@selector(disposeSettingMethod:) withObject:job afterDelay:0
				  inModes:@[NSModalPanelRunLoopMode, NSDefaultRunLoopMode]];
}

- (void)disposeSettingMethod:(COSettingsCleanup *)job
{
	if (job != self.cleanup) return;
	BOOL finished = [job advanceWithResolver:^NSString *(NSDictionary *entry) {
		return [controller pathForBookEntry:entry];
	}];
	if (job != self.cleanup) return;
	disposeSettingProgress.doubleValue = job.processed;
	if (!finished) {
		[self scheduleSettingsCleanup:job];
		return;
	}
	self.cleanup = nil;
	[preferences endSheet:disposeSettingPanel returnCode:NSModalResponseOK];
}

- (IBAction)disposeSettingsCancel:(id)sender
{
	if (!self.cleanup) return;
	[self.cleanup cancel];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(disposeSettingMethod:) object:self.cleanup];
	self.cleanup = nil;
	[preferences endSheet:disposeSettingPanel returnCode:NSModalResponseCancel];
}

#pragma mark fontConfig
- (void)co_setPreviewFont:(NSFont *)font forTextField:(NSTextField *)textField
{
	[textField setFont:font];
	NSButton *button = textField == fontTextField ? pageNumberFontButton : pageBarFontButton;
	NSString *name = [font displayName] ?: [font fontName];
	[[button cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
	[button setTitle:name];
	[button setToolTip:[NSString localizedStringWithFormat:NSLocalizedString(@"%@ · %g pt", @"Font name and size"), name, font.pointSize]];
}

- (void)co_showFontPanelForTextField:(NSTextField *)textField changeAction:(SEL)changeAction
{
	NSFontPanel *fontPanel = [[NSFontManager sharedFontManager] fontPanel:YES];
	[[NSFontManager sharedFontManager] setSelectedFont:[textField font] isMultiple:NO];
	[fontPanel setLevel:NSMainMenuWindowLevel];
	[fontPanel setDelegate:self];
	[[NSFontManager sharedFontManager] setAction:changeAction];
	[fontPanel makeKeyAndOrderFront:self];
}

- (void)co_changeFont:(NSFontManager *)fontManager forTextField:(NSTextField *)textField
{
	NSFont *oldFont = [textField font];
	NSFont *newFont = [fontManager convertFont:oldFont];
	[self co_setPreviewFont:newFont forTextField:textField];
	if (@available(macOS 13, *)) [session refresh];
}

- (IBAction)showFontPanel:(id)sender
{
	[self co_showFontPanelForTextField:fontTextField changeAction:@selector(changeFont:)];
}
- (void)changeFont:(NSFontManager *)fontManager
{
	[self co_changeFont:fontManager forTextField:fontTextField];
}
- (IBAction)changeFontColor:(id)sender
{
	fontTextField.textColor = [sender currentColor];
}
- (IBAction)changeFontBGColor:(id)sender
{
	fontTextField.backgroundColor = [sender currentColor];
}

- (IBAction)showPageBarFontPanel:(id)sender
{
	[self co_showFontPanelForTextField:pageBarFontTextField changeAction:@selector(changePageBarFont:)];
}
- (void)changePageBarFont:(NSFontManager *)fontManager
{
	[self co_changeFont:fontManager forTextField:pageBarFontTextField];
}
- (IBAction)changePageBarFontColor:(id)sender
{
	pageBarFontTextField.textColor = [sender currentColor];
}
- (IBAction)changePageBarBGColor:(id)sender
{
	pageBarFontTextField.backgroundColor = [sender currentColor];
}

- (void)co_resetTextField:(NSTextField *)textField
					  font:(NSFont *)font
				 fontColor:(NSColor *)fontColor
		   fontColorSwatch:(id)fontColorSwatch
		   backgroundColor:(NSColor *)backgroundColor
	 backgroundColorSwatch:(id)backgroundColorSwatch
			   borderColor:(NSColor *)borderColor
		 borderColorSwatch:(id)borderColorSwatch
{
	[self co_setPreviewFont:font forTextField:textField];
	[fontColorSwatch setCurrentColor:fontColor];
	[textField setTextColor:fontColor];
	[backgroundColorSwatch setCurrentColor:backgroundColor];
	[textField setBackgroundColor:backgroundColor];
	[borderColorSwatch setCurrentColor:borderColor];
}

- (IBAction)resetPageNumberAppearance:(id)sender
{
	[showPageNumCheck setState:NSControlStateValueOn];
	[pageNumAutoHideCheck setState:NSControlStateValueOn];
	[self co_resetTextField:fontTextField
						font:[ViewerAccessoryGeometry defaultPageNumberFont]
				   fontColor:[NSColor whiteColor]
			 fontColorSwatch:pageColor
			 backgroundColor:[[NSColor blackColor] colorWithAlphaComponent:0.8]
	   backgroundColorSwatch:pageBGColor
				 borderColor:[[NSColor blackColor] colorWithAlphaComponent:0.8]
		   borderColorSwatch:pageBorderColor];
}

- (IBAction)resetPageBarAppearance:(id)sender
{
	[showPageBarCheck setState:NSControlStateValueOn];
	[pageBarAutoHideCheck setState:NSControlStateValueOn];
	[pageBarShowThumbCheck setState:NSControlStateValueOn];
	[self co_resetTextField:pageBarFontTextField
						font:[NSFont userFontOfSize:14]
				   fontColor:[NSColor whiteColor]
			 fontColorSwatch:pageBarFontColor
			 backgroundColor:[[NSColor blackColor] colorWithAlphaComponent:0.8]
	   backgroundColorSwatch:pageBarBGColor
				 borderColor:[NSColor whiteColor]
		   borderColorSwatch:pageBarBorderColor];
	[pageBarReadedColor setCurrentColor:[[NSColor whiteColor] colorWithAlphaComponent:0.5]];
}

- (NSFontPanelModeMask)validModesForFontPanel:(NSFontPanel *)fontPanel
{
	return NSFontPanelModeMaskFace | NSFontPanelModeMaskSize | NSFontPanelModeMaskCollection;
}

#pragma mark setPageString&PageBarPosition
- (IBAction)setPosition:(id)sender
{
	[accessorySettingPanel setWorksWhenModal:YES];
	[accessorySettingPanel setBackgroundColor:[viewBackGroundColor currentColor]];
	[accessorySettingPanel setLevel:NSMainMenuWindowLevel];
	[accessorySettingPanel setDelegate:self];

	[accessorySettingView setPageBarBGColor:[pageBarBGColor currentColor]];
	[accessorySettingView setPageBarBorderColor:[pageBarBorderColor currentColor]];
	[accessorySettingView setPageBarReadedColor:[pageBarReadedColor currentColor]];
	[accessorySettingView setTextFont:[fontTextField font]];
	[accessorySettingView setTextFontColor:[pageColor currentColor]];
	[accessorySettingView setTextBGColor:[pageBGColor currentColor]];
	[accessorySettingView setTextBorderColor:[pageBorderColor currentColor]];
	
	[accessorySettingView setPageString:@"#1-2/345 (67.jpg | 89.jpg)"];
	[accessorySettingView setPositionSettingMode:YES];
	[accessorySettingView drawAccessory];
	[accessorySettingView setNeedsDisplay:YES];
	[accessorySettingPanel makeKeyAndOrderFront:self];
}

- (IBAction)resetPageNumberPosition:(id)sender
{
	[accessorySettingView resetPageNumberPositionToDefaults];
}

- (IBAction)resetPageBarPositionAndSize:(id)sender
{
	[accessorySettingView resetPageBarPositionAndSizeToDefaults];
}

- (void)windowDidResignKey:(NSNotification *)aNotification
{
	//showFontPanelとsetPositionで使ってる
	[[aNotification object] orderOut:self];
}

@end
