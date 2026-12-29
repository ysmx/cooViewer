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
@property(nonatomic, retain) NSImage *sample;
@end

@implementation COFontPreviewCell
- (void)dealloc
{
	[_sample release];
	[super dealloc];
}

- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
	[_sample drawInRect:frame fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
			   fraction:1 respectFlipped:YES hints:nil];
}
@end

@interface PreferenceController () <NSTabViewDelegate, NSToolbarDelegate, NSFontChanging, NSWindowDelegate>
{
	NSPopUpButton *readingDirection, *sortField, *sortOrder, *placementMenu;
	NSArray<NSStepper *> *numberSteppers;
	NSButton *showBookSpreads;
	IBOutlet NSTextField *singlePageLabel, *singlePagePrefix, *singlePageSuffix;
	NSImageView *shelfSample, *thumbnailSample;
	BOOL didInstallAppearanceLayout;
	CGFloat fullPaneHeight;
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
	numberSteppers = [@[
		[self co_stepperFor:numberOfOpenRecentTextField title:NSLocalizedString(@"Recent history", @"") unit:NSLocalizedString(@"Recent item unit", @"") increment:1],
		[self co_stepperFor:slideshowTextField title:NSLocalizedString(@"Slideshow interval", @"") unit:NSLocalizedString(@"Seconds unit", @"") increment:0.1],
		[self co_stepperFor:loupeSizeTextField title:NSLocalizedString(@"Loupe size", @"") unit:@"pt" increment:1],
		[self co_stepperFor:loupeRateTextField title:NSLocalizedString(@"Loupe magnification", @"") unit:NSLocalizedString(@"Loupe magnification unit", @"") increment:0.1]
	] retain];
	for (NSTextField *field in @[screenCacheTextField, imageCacheTextField, thumbnailCacheTextField])
		[self co_addUnit:NSLocalizedString(@"Cached image unit", @"") after:field];
	[self co_installSettingsToolbar];
}

- (NSStepper *)co_stepperFor:(NSTextField *)field title:(NSString *)title unit:(NSString *)unit increment:(double)increment
{
	NSStepper *stepper = [[[NSStepper alloc] initWithFrame:NSZeroRect] autorelease];
	NSNumberFormatter *formatter = (NSNumberFormatter *)field.formatter;
	stepper.minValue = formatter.minimum.doubleValue;
	double maximum = formatter.maximum.doubleValue;
	stepper.maxValue = isfinite(maximum) && maximum > stepper.minValue ? maximum : INT_MAX;
	stepper.increment = increment;
	stepper.valueWraps = NO;
	stepper.accessibilityLabel = title;
	stepper.target = field;
	stepper.action = @selector(takeDoubleValueFrom:);
	[stepper sizeToFit];
	[self co_placeView:stepper afterView:field spacing:4];
	[self co_centerView:stepper onReferenceView:field];
	[field.superview addSubview:stepper];
	[self co_addUnit:unit after:stepper];
	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(co_numberEdited:)
		name:NSControlTextDidChangeNotification object:field];
	return stepper;
}

- (void)co_numberEdited:(NSNotification *)notification
{
	for (NSStepper *stepper in numberSteppers) {
		if (stepper.target == notification.object)
			stepper.doubleValue = [[notification.object stringValue] doubleValue];
	}
}

- (NSTextField *)co_addUnit:(NSString *)title after:(NSControl *)field
{
	NSTextField *unit = [NSTextField labelWithString:title];
	[unit sizeToFit];
	[self co_placeView:unit afterView:field spacing:5];
	[self co_centerView:unit onReferenceView:field];
	[field.superview addSubview:unit];
	return unit;
}

- (void)co_installSettingsToolbar
{
	NSTabView *tabs = inputTab.tabView;
	if (!tabs || preferences.toolbar) return;
	NSRect content = [tabs convertRect:tabs.contentRect toView:tabs.superview];
	tabs.tabViewType = NSNoTabsNoBorder;
	tabs.drawsBackground = NO;
	fullPaneHeight = NSHeight(content);
	[preferences setContentSize:NSMakeSize(NSWidth(preferences.contentView.bounds), fullPaneHeight + 56)];
	tabs.frame = NSMakeRect(NSMinX(content), 56, NSWidth(content), fullPaneHeight);

	NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier:@"ViewerSettings"] autorelease];
	toolbar.delegate = self;
	toolbar.displayMode = NSToolbarDisplayModeIconAndLabel;
	preferences.toolbarStyle = NSWindowToolbarStylePreference;
	preferences.toolbar = toolbar;
	[self tabView:tabs didSelectTabViewItem:tabs.selectedTabViewItem];
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
	return [inputTab.tabView.tabViewItems valueForKey:@"identifier"];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
	return [self toolbarDefaultItemIdentifiers:toolbar];
}

- (NSArray *)toolbarSelectableItemIdentifiers:(NSToolbar *)toolbar
{
	return [self toolbarDefaultItemIdentifiers:toolbar];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)key willBeInsertedIntoToolbar:(BOOL)insert
{
	NSDictionary *symbols = @{@"general": @"gearshape", @"reading": @"book", @"window": @"macwindow",
		@"appearance": @"paintpalette", @"input": @"keyboard", @"advanced": @"slider.horizontal.3"};
	NSTabView *tabs = inputTab.tabView;
	NSInteger index = [tabs indexOfTabViewItemWithIdentifier:key];
	if (index == NSNotFound) return nil;
	NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier:key] autorelease];
	item.label = [tabs tabViewItemAtIndex:index].label;
	item.bordered = NO;
	item.image = [NSImage imageWithSystemSymbolName:symbols[key] accessibilityDescription:item.label];
	item.target = self;
	item.action = @selector(co_selectPane:);
	return item;
}

- (void)co_selectPane:(NSToolbarItem *)sender
{
	[inputTab.tabView selectTabViewItemWithIdentifier:sender.itemIdentifier];
	preferences.toolbar.selectedItemIdentifier = inputTab.tabView.selectedTabViewItem.identifier;
}

- (void)tabView:(NSTabView *)tabs didSelectTabViewItem:(NSTabViewItem *)item
{
	if (!preferences.toolbar || !item) return;
	if ([item.identifier isEqual:@"appearance"]) [self co_updateAppearancePreviews:nil];
	preferences.title = item.label;
	preferences.toolbar.selectedItemIdentifier = item.identifier;

	// Keep the toolbar still. The top-anchored groups determine the required depth.
	CGFloat height = fullPaneHeight;
	if (item != inputTab) {
		height = 0;
		for (NSView *group in item.view.subviews)
			height = MAX(height, NSHeight(item.view.bounds) - NSMinY(group.frame) + 16);
	}
	CGFloat delta = height - NSHeight(tabs.frame);
	if (fabs(delta) < 1) return;
	NSRect frame = preferences.frame;
	frame.origin.y -= delta;
	frame.size.height += delta;
	[preferences setFrame:frame display:YES animate:preferences.visible && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion];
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
	if (secondaryDisplayBackgroundSyncCheck || !viewBackGroundColor.superview) return;
	NSRect checkFrame = viewBackGroundColor.frame;
	checkFrame.origin.x = NSMaxX(checkFrame) + 16;
	secondaryDisplayBackgroundSyncCheck = [[NSButton alloc] initWithFrame:checkFrame];
	[secondaryDisplayBackgroundSyncCheck setButtonType:NSButtonTypeSwitch];
	[secondaryDisplayBackgroundSyncCheck setTitle:NSLocalizedString(@"Sync background with external display", @"Preference checkbox")];
	[secondaryDisplayBackgroundSyncCheck sizeToFit];
	[self co_centerView:secondaryDisplayBackgroundSyncCheck onReferenceView:viewBackGroundColor];

	[viewBackGroundColor.superview addSubview:secondaryDisplayBackgroundSyncCheck];
}

static NSPopUpButton *COCountMenu(NSString *label, int step, int maximum)
{
	NSPopUpButton *menu = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
	menu.accessibilityLabel = label;
	for (int n = 1; n <= maximum; n += step) {
		[menu addItemWithTitle:@(n).stringValue];
		menu.lastItem.tag = n;
	}
	[menu.widthAnchor constraintEqualToConstant:50].active = YES;
	return menu;
}

static NSTextField *COSettingLabel(NSString *title)
{
	NSString *format = NSLocalizedString(@"Settings.LabelFormat", @"Setting label followed by a colon");
	return [NSTextField labelWithString:[NSString stringWithFormat:format, title]];
}

static NSImage *COLayoutSample(NSInteger columns, NSInteger rows, BOOL shelf)
{
	return [NSImage imageWithSize:NSMakeSize(54, 24) flipped:NO drawingHandler:^BOOL(NSRect bounds) {
		CGFloat width = floor((NSWidth(bounds) - (columns - 1) * 2) / columns);
		CGFloat height = floor((NSHeight(bounds) - (rows - 1) * 2) / rows);
		for (NSInteger row = 0; row < rows; row++) {
			for (NSInteger column = 0; column < columns; column++) {
				[(shelf && column == columns / 2 ? NSColor.controlAccentColor : NSColor.secondaryLabelColor) setFill];
				NSRect tile = NSMakeRect(column * (width + 2), row * (height + 2), width, height);
				[[NSBezierPath bezierPathWithRoundedRect:tile xRadius:1.5 yRadius:1.5] fill];
			}
		}
		return YES;
	}];
}

- (void)co_updateLayoutSamples:(id)sender
{
	shelfSample.image = COLayoutSample(shelfColumnsButton.selectedTag, 1, YES);
	thumbnailSample.image = COLayoutSample(thumbnailColumnsButton.selectedTag, thumbnailRowsButton.selectedTag, NO);
}

- (void)co_installLayoutMenus
{
	NSView *pane = layoutBox.contentView;
	if (!pane || shelfColumnsButton) return;
	shelfColumnsButton = COCountMenu(NSLocalizedString(@"Folder Browser slots", @""), 2, COMaxShelfColumns);
	thumbnailColumnsButton = COCountMenu(NSLocalizedString(@"Thumbnail columns", @""), 1, COMaxThumbnailColumns);
	thumbnailRowsButton = COCountMenu(NSLocalizedString(@"Thumbnail rows", @""), 1, COMaxThumbnailRows);
	for (NSPopUpButton *menu in @[shelfColumnsButton, thumbnailColumnsButton, thumbnailRowsButton]) {
		menu.target = self;
		menu.action = @selector(co_updateLayoutSamples:);
	}
	shelfSample = [NSImageView imageViewWithImage:COLayoutSample(1, 1, NO)];
	thumbnailSample = [NSImageView imageViewWithImage:COLayoutSample(1, 1, NO)];
	NSGridView *grid = [NSGridView gridViewWithViews:@[
		@[COSettingLabel(NSLocalizedString(@"Folder Browser", @"")), shelfColumnsButton,
		  [NSTextField labelWithString:NSLocalizedString(@"slots", @"")], shelfSample, NSGridCell.emptyContentView, NSGridCell.emptyContentView],
		@[COSettingLabel(NSLocalizedString(@"Thumbnails", @"")), thumbnailColumnsButton,
		  [NSTextField labelWithString:NSLocalizedString(@"cols ×", @"")], thumbnailRowsButton, [NSTextField labelWithString:NSLocalizedString(@"rows", @"")], thumbnailSample]
	]];
	grid.columnSpacing = 8;
	grid.rowSpacing = 9;
	grid.xPlacement = NSGridCellPlacementLeading;
	grid.yPlacement = NSGridCellPlacementCenter;
	[grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
	grid.translatesAutoresizingMaskIntoConstraints = NO;
	[pane addSubview:grid];
	[grid.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor].active = YES;
	[grid columnAtIndex:0].width = 182;
	[grid.centerYAnchor constraintEqualToAnchor:pane.centerYAnchor].active = YES;
}

- (void)co_loadLayoutSettings
{
	COLayoutSettings layout = COReadLayoutSettings(defaults);
	[shelfColumnsButton selectItemWithTag:layout.shelfColumns];
	[thumbnailColumnsButton selectItemWithTag:layout.thumbnailColumns];
	[thumbnailRowsButton selectItemWithTag:layout.thumbnailRows];
	[self co_updateLayoutSamples:nil];
}

- (void)co_saveLayoutSettings
{
	[defaults setInteger:shelfColumnsButton.selectedTag forKey:@"ShelfColumns"];
	[defaults setObject:@{@"column": @(thumbnailColumnsButton.selectedTag),
						  @"row": @(thumbnailRowsButton.selectedTag)} forKey:@"Thumbnail"];
}

- (void)co_installPlacementMenu
{
	placementMenu = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(110, 5, 138, 26) pullsDown:NO] autorelease];
	placementMenu.accessibilityLabel = NSLocalizedString(@"Shared position", @"");
	[placementMenu addItemsWithTitles:@[NSLocalizedString(@"Top left", @""), NSLocalizedString(@"Top center", @""),
		NSLocalizedString(@"Top right", @""), NSLocalizedString(@"Bottom left", @""),
		NSLocalizedString(@"Bottom center", @""), NSLocalizedString(@"Bottom right", @"")]];
	const int positions[] = {ViewerAccessoryGeometry.placementTopLeft, ViewerAccessoryGeometry.placementTopCenter,
		ViewerAccessoryGeometry.placementTopRight, ViewerAccessoryGeometry.placementBottomLeft,
		ViewerAccessoryGeometry.placementBottomCenter, ViewerAccessoryGeometry.placementBottomRight};
	for (NSInteger i = 0; i < placementMenu.numberOfItems; i++) [placementMenu itemAtIndex:i].tag = positions[i];
	placementMenu.target = self;
	placementMenu.action = @selector(co_changePlacement:);
	[barSizeButton.superview addSubview:placementMenu];
}

- (void)co_changePlacement:(NSPopUpButton *)sender
{
	[accessorySettingView setAccessoryPlacement:(int)sender.selectedTag];
	[accessorySettingView setNeedsDisplay:YES];
	[self co_updateAppearancePreviews:nil];
}

- (void)co_centerAppearanceColumns
{
	// The XIB reserves room for the longest translation. Center only the occupied columns.
	NSView *pane = viewBackGroundColor.superview.superview;
	CGFloat labelEdge = NSMinX(viewBackGroundColor.frame);
	CGFloat left = labelEdge;
	CGFloat right = labelEdge;
	for (NSView *group in pane.subviews) {
		if ([group isKindOfClass:NSBox.class]) continue;
		for (NSView *view in group.subviews) {
			right = MAX(right, NSMaxX(view.frame));
			if (NSMaxX(view.frame) > labelEdge || ![view isKindOfClass:NSTextField.class]) continue;
			NSTextField *label = (NSTextField *)view;
			NSRect text = [label.cell drawingRectForBounds:label.frame];
			left = MIN(left, NSMaxX(text) - label.attributedStringValue.size.width);
		}
	}
	CGFloat origin = round(NSMidX(pane.bounds) - (left + right) / 2);
	for (NSView *group in pane.subviews) {
		if (![group isKindOfClass:NSBox.class])
			[group setFrameOrigin:NSMakePoint(origin, NSMinY(group.frame))];
	}
}

- (void)co_installAppearanceLayoutIfNeeded
{
	if (didInstallAppearanceLayout) return;
	[self co_installSecondaryDisplayControlsIfNeeded];
	[self co_installPlacementMenu];
	for (NSPopUpButton *color in @[pageColor, pageBGColor, pageBorderColor, pageBarFontColor, pageBarBGColor, pageBarBorderColor, pageBarReadedColor])
		color.imagePosition = NSImageOnly;
	[self co_centerAppearanceColumns];
	[self co_installLayoutMenus];
	[self co_installPreviewCacheControls];
	for (NSControl *control in @[viewBackGroundColor, pageBorderColor, pageBarBorderColor, pageBarReadedColor,
									pageBarShowThumbCheck]) {
		control.target = self;
		control.action = @selector(co_updateAppearancePreviews:);
	}
	didInstallAppearanceLayout = YES;
}

static void CODrawBarLabel(NSAttributedString *text, NSPoint tip, NSColor *background, NSColor *border, CGFloat thumbnailHeight)
{
	NSSize size = text.size;
	CGFloat width = MAX(ceil(size.width) + 10, thumbnailHeight);
	NSRect box = NSMakeRect(round(tip.x - width / 2), tip.y + 6, width, ceil(size.height) + 2 + thumbnailHeight);
	NSBezierPath *path = [NSBezierPath bezierPath];
	[path moveToPoint:tip];
	[path lineToPoint:NSMakePoint(tip.x + 4, NSMinY(box))];
	[path lineToPoint:NSMakePoint(NSMaxX(box), NSMinY(box))];
	[path lineToPoint:NSMakePoint(NSMaxX(box), NSMaxY(box))];
	[path lineToPoint:NSMakePoint(NSMinX(box), NSMaxY(box))];
	[path lineToPoint:box.origin];
	[path lineToPoint:NSMakePoint(tip.x - 4, NSMinY(box))];
	[path closePath];
	[background setFill];
	[path fill];
	[border setStroke];
	[path stroke];
	if (thumbnailHeight > 0) {
		// A sample page avoids loading a book or touching the reader's thumbnail cache.
		CGFloat h = thumbnailHeight - 4;
		NSRect page = NSMakeRect(floor(NSMidX(box) - h / 3), NSMinY(box) + 4, floor(h * 2 / 3), h);
		[NSColor.whiteColor setFill];
		NSRectFill(page);
		[[NSColor colorWithWhite:0.45 alpha:1] setFill];
		NSRectFill(NSInsetRect(NSMakeRect(NSMinX(page), NSMidY(page), NSWidth(page), h / 2), 2, 2));
		[[NSColor colorWithWhite:0.75 alpha:1] setFill];
		NSRectFill(NSInsetRect(NSMakeRect(NSMinX(page), NSMinY(page), NSWidth(page), h / 2), 2, 2));
		box.origin.y += thumbnailHeight;
		box.size.height -= thumbnailHeight;
	}
	[text co_drawCenteredInRect:box];
}

- (void)co_updateAppearancePreviews:(id)sender
{
	if (!didInstallAppearanceLayout) return;
	BOOL fromLeft = readingDirection.indexOfSelectedItem == 1;
	NSDictionary *size = accessorySettingView.pageBarSize;
	[placementMenu selectItemWithTag:accessorySettingView.pageNumPosition];
	barSizeButton.title = [NSString localizedStringWithFormat:NSLocalizedString(@"Bar %d × %d…", @""),
		[size[@"width"] intValue], [size[@"height"] intValue]];
	BOOL showThumbnail = pageBarShowThumbCheck.state == NSControlStateValueOn;
	NSColor *readColor = pageBarReadedColor.currentColor;
	NSColor *canvas = viewBackGroundColor.currentColor;
	for (NSTextField *field in @[fontTextField, pageBarFontTextField]) {
		BOOL isBar = field == pageBarFontTextField;
		NSColor *border = (isBar ? pageBarBorderColor : pageBorderColor).currentColor;
		NSColor *background = field.backgroundColor;
		// Fit large fonts in the sample without modifying the chosen font or point size.
		NSFont *font = field.font;
		CGFloat available = NSHeight(field.bounds) - (isBar ? [size[@"height"] doubleValue] + 19 : 8);
		CGFloat lineHeight = font.ascender - font.descender;
		if (lineHeight > available)
			font = [NSFontManager.sharedFontManager convertFont:font toSize:MAX(8, floor(font.pointSize * available / lineHeight))];
		NSAttributedString *text = [[[NSAttributedString alloc] initWithString:field.stringValue
			attributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:field.textColor}] autorelease];
		COFontPreviewCell *cell = field.cell;
		cell.sample = [NSImage imageWithSize:field.bounds.size flipped:NO drawingHandler:^BOOL(NSRect bounds) {
			NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:5 yRadius:5];
			[clip addClip];
			[canvas setFill];
			[clip fill];
			// A neutral spread makes transparent fills and borders visible against the viewer backdrop.
			NSRect paper = NSInsetRect(bounds, 10, 0);
			[[NSColor colorWithWhite:0.88 alpha:1] setFill];
			NSRectFill(paper);
			[[NSColor colorWithWhite:0.74 alpha:1] setFill];
			NSRectFill(NSMakeRect(NSMidX(paper), 0, 1, NSHeight(paper)));
			if (isBar) {
				CGFloat width = MIN([size[@"width"] doubleValue] + 1, NSWidth(bounds) - 16);
				CGFloat height = MIN([size[@"height"] doubleValue] + 1, NSHeight(bounds) - 8);
				CGFloat space = NSHeight(bounds) - height - text.size.height - 12;
				CGFloat thumbnail = showThumbnail && space >= 24 ? MIN(26, space - 8) : 0;
				CGFloat y = MAX(4, floor((space - thumbnail) / 2));
				NSRect bar = NSMakeRect(floor((NSWidth(bounds) - width) / 2), y, width, height);
				[ViewerAccessoryGeometry drawPageBarInRect:bar background:background border:border
												readColor:readColor progress:0.3 fromLeft:fromLeft];
				CODrawBarLabel(text, NSMakePoint(round(NSMidX(bar)), NSMaxY(bar) + 3), background, border, thumbnail);
			} else {
				NSAttributedString *caption = text;
				NSRect pill = [ViewerAccessoryGeometry pageStringOuterRect:caption at:NSZeroPoint border:border];
				NSInteger split = [text.string rangeOfString:@" "].location;
				if (NSWidth(pill) > NSWidth(bounds) - 8 && split != NSNotFound) {
					caption = [text attributedSubstringFromRange:NSMakeRange(0, split)];
					pill = [ViewerAccessoryGeometry pageStringOuterRect:caption at:NSZeroPoint border:border];
				}
				NSPoint origin = NSMakePoint(round(NSMidX(bounds) - NSMidX(pill)), round(NSMidY(bounds) - NSMidY(pill)));
				[ViewerAccessoryGeometry drawPageString:caption atPoint:origin background:background border:border];
			}
			return YES;
		}];
		field.needsDisplay = YES;
	}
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
	NSRect field = thumbnailCacheTextField.frame;
	CGFloat rowSpacing = 32;
	CGFloat mid = NSMidY(field) - rowSpacing;
	storePreviewsCheck = [NSButton checkboxWithTitle:NSLocalizedString(@"Save previews to disk", @"")
		target:self action:@selector(co_updatePreviewLimitEnabled:)];
	storePreviewsCheck.toolTip = NSLocalizedString(@"Preview storage details", @"");
	[storePreviewsCheck sizeToFit];
	storePreviewsCheck.frame = NSMakeRect(NSMinX(field) - 1, round(mid - 10), NSWidth(storePreviewsCheck.frame), 20);
	[pane addSubview:storePreviewsCheck];

	previewLimitField = [NSTextField textFieldWithString:@""];
	previewLimitField.alignment = NSTextAlignmentCenter;
	previewLimitField.usesSingleLineMode = YES;
	previewLimitField.frame = NSOffsetRect(field, 0, -2 * rowSpacing);
	[previewLimitField setAccessibilityLabel:NSLocalizedString(@"Preview storage limit in MB", @"")];
	[pane addSubview:previewLimitField];

	NSTextField *limit = COSettingLabel(NSLocalizedString(@"Preview limit", @""));
	limit.alignment = NSTextAlignmentRight;
	limit.frame = NSMakeRect(0, 0, NSMinX(field) - 9, 18);
	[self co_centerView:limit onReferenceView:previewLimitField];
	[pane addSubview:limit];

	[self co_addUnit:NSLocalizedString(@"MB", @"Preview storage unit") after:previewLimitField];

	clearPreviewsButton = [NSButton buttonWithTitle:NSLocalizedString(@"Clear previews", @"")
		target:self action:@selector(co_clearPreviews:)];
	clearPreviewsButton.toolTip = NSLocalizedString(@"Clear saved previews now", @"");
	[clearPreviewsButton setAccessibilityLabel:clearPreviewsButton.toolTip];
	clearPreviewsButton.frame = NSMakeRect(NSWidth(pane.bounds) - 81, 0, 80, 28);
	[self co_centerView:clearPreviewsButton onReferenceView:storePreviewsCheck];

	previewUsage = [NSTextField labelWithString:@""];
	previewUsage.textColor = NSColor.secondaryLabelColor;
	previewUsage.alignment = NSTextAlignmentRight;
	CGFloat start = NSMaxX(storePreviewsCheck.frame) + 6;
	previewUsage.frame = NSMakeRect(start, 0, NSMinX(clearPreviewsButton.frame) - start - 8, 18);
	previewUsage.toolTip = NSLocalizedString(@"Preview storage used", @"");
	[previewUsage setAccessibilityLabel:previewUsage.toolTip];
	[self co_centerView:previewUsage onReferenceView:storePreviewsCheck];
	[pane addSubview:previewUsage];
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
	readingDirection = COReadingPopup(direction, COReadingDirections(), 180);
	showBookSpreads = [NSButton checkboxWithTitle:NSLocalizedString(@"Show books as spreads", @"") target:nil action:NULL];
	sortField = COReadingPopup(NSLocalizedString(@"Sort By", @""), @[NSLocalizedString(@"Name", @""),
		NSLocalizedString(@"Creation Date", @""), NSLocalizedString(@"Modification Date", @"")], 180);
	[sortField itemAtIndex:1].tag = 2;
	[sortField itemAtIndex:2].tag = 3;
	sortOrder = COReadingPopup(order, @[NSLocalizedString(@"Ascending", @""), NSLocalizedString(@"Descending", @"")], 132);
	NSStackView *threshold = [NSStackView stackViewWithViews:@[singlePagePrefix, singleSettingTextField, singlePageSuffix]];
	threshold.spacing = 5;
	threshold.alignment = NSLayoutAttributeCenterY;
	[singleSettingTextField.widthAnchor constraintEqualToConstant:54].active = YES;
	NSGridView *grid = [NSGridView gridViewWithViews:@[
		@[COSettingLabel(direction), readingDirection, showBookSpreads],
		@[singlePageLabel, threshold, NSGridCell.emptyContentView],
		@[COSettingLabel(order), sortField, sortOrder]
	]];
	grid.columnSpacing = 8;
	[[grid rowAtIndex:1] mergeCellsInRange:NSMakeRange(1, 2)];
	grid.rowSpacing = 9;
	grid.xPlacement = NSGridCellPlacementLeading;
	grid.yPlacement = NSGridCellPlacementCenter;
	grid.translatesAutoresizingMaskIntoConstraints = NO;
	[pane addSubview:grid];
	[grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
	[grid columnAtIndex:0].width = 182;
	[grid.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor].active = YES;
	[grid.topAnchor constraintEqualToAnchor:pane.topAnchor constant:2].active = YES;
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
	[NSNotificationCenter.defaultCenter removeObserver:self];
	[numberSteppers release];
	[secondaryDisplayBackgroundSyncCheck release];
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
	double delaySeconds = COSlideshowDelay([defaults doubleForKey:@"SlideshowDelay"]);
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

	[slideshowTextField setStringValue:[NSString stringWithFormat:@"%.1f", delaySeconds]];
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
	for (NSStepper *stepper in numberSteppers) stepper.doubleValue = [stepper.target doubleValue];
	[self co_updateAppearancePreviews:nil];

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
	NSString *name = [font isEqual:[NSFont systemFontOfSize:font.pointSize]]
		? NSLocalizedString(@"System font", @"") : (font.displayName ?: font.fontName);
	[[button cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
	button.title = [NSString localizedStringWithFormat:NSLocalizedString(@"%@ · %g pt", @"Font name and size"), name, font.pointSize];
	button.toolTip = button.title;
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
	[self co_updateAppearancePreviews:nil];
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
	[self co_updateAppearancePreviews:nil];
}
- (IBAction)changeFontBGColor:(id)sender
{
	fontTextField.backgroundColor = [sender currentColor];
	[self co_updateAppearancePreviews:nil];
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
	[self co_updateAppearancePreviews:nil];
}
- (IBAction)changePageBarBGColor:(id)sender
{
	pageBarFontTextField.backgroundColor = [sender currentColor];
	[self co_updateAppearancePreviews:nil];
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
	[self co_updateAppearancePreviews:nil];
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
	[self co_updateAppearancePreviews:nil];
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
	[self co_updateAppearancePreviews:nil];
}

- (IBAction)resetPageBarPositionAndSize:(id)sender
{
	[accessorySettingView resetPageBarPositionAndSizeToDefaults];
	[self co_updateAppearancePreviews:nil];
}

- (void)windowDidResignKey:(NSNotification *)aNotification
{
	//showFontPanelとsetPositionで使ってる
	if (aNotification.object == accessorySettingPanel) [self co_updateAppearancePreviews:nil];
	[[aNotification object] orderOut:self];
}

@end
