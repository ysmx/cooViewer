#import "PreferenceController.h"
#import "COPreviewCache.h"
#import "COColorPopUpButton.h"
#import "Controller.h"
#import "AccessorySettingView.h"
#import "cooViewer-Swift.h"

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

@interface COSettingsCleanup : NSObject
@property (copy) NSDictionary *books;
@property (retain) NSEnumerator *keys;
@property (copy) NSArray *pages;
@property (retain) NSMutableDictionary *keptBooks;
@property (retain) NSMutableArray *keptPages;
@property NSUInteger processed;
@end

@implementation COSettingsCleanup
- (void)dealloc
{
	[_books release];
	[_keys release];
	[_pages release];
	[_keptBooks release];
	[_keptPages release];
	[super dealloc];
}
@end

@interface PreferenceController ()
{
	NSPopUpButton *readingDirection, *sortField, *sortOrder;
	NSButton *showBookSpreads;
	BOOL didInstallAppearanceLayout;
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
@end

@implementation PreferenceController

static const int DIALOG_OK		= 128;
static const int DIALOG_CANCEL	= 129;

+ (NSDictionary *)defaultFullscreenKeyBinding
{
	return [NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:49], @"action",
			@"f", @"keyname",
			@"f", @"key",
			[NSNumber numberWithInt:0], @"modifier",
			nil];
}

+ (BOOL)addDefaultFullscreenKeyBindingIfPossibleToArray:(NSMutableArray *)bindings
{
	for (NSDictionary *binding in bindings) {
		if ([[binding objectForKey:@"action"] intValue] == 49) {
			return NO;
		}
		NSString *key = [binding objectForKey:@"key"];
		if ([[binding objectForKey:@"modifier"] intValue] == 0 &&
			([key isEqualToString:@"f"] || [key isEqualToString:@"F"])) {
			return NO;
		}
	}
	[bindings addObject:[self defaultFullscreenKeyBinding]];
	return YES;
}

+ (NSArray *)defaultSwitchbackKeyBindings
{
	return @[
		@{@"action": @(COViewerRememberPosition), @"keyname": @"option+b", @"key": @"b", @"modifier": @(COKeyModifierOption)},
		@{@"action": @(COViewerSwitchback), @"keyname": @"b", @"key": @"b", @"modifier": @0}
	];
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

+ (void)installBindings:(NSArray *)bindings once:(NSString *)installed inDefaults:(NSUserDefaults *)settings
{
	if ([settings boolForKey:installed]) return;
	NSArray *original = [settings arrayForKey:@"KeyArray"] ?: @[];
	NSMutableArray *common = [NSMutableArray arrayWithArray:original];
	NSArray *groups = @[original, [settings arrayForKey:@"KeyArrayMode2"] ?: @[], [settings arrayForKey:@"KeyArrayMode3"] ?: @[]];
	for (NSDictionary *candidate in bindings) {
		BOOL used = NO;
		for (NSArray *group in groups) {
			for (NSDictionary *binding in group) {
				NSString *key = [binding[@"key"] lowercaseString];
				if ([key isEqual:@"\b"]) key = @"\177";
				if ([binding[@"action"] intValue] == [candidate[@"action"] intValue] ||
					([binding[@"modifier"] intValue] == [candidate[@"modifier"] intValue] &&
					 [key isEqualToString:candidate[@"key"]])) {
					used = YES;
					break;
				}
			}
			if (used) break;
		}
		if (!used) [common addObject:candidate];
	}
	[settings setObject:common forKey:@"KeyArray"];
	[settings setBool:YES forKey:installed];
}

+ (void)installSwitchbackKeyBindingsIfNeededInDefaults:(NSUserDefaults *)settings
{
	[self installBindings:[self defaultSwitchbackKeyBindings] once:@"DidInstallSwitchbackKeyBindings" inDefaults:settings];
}

+ (void)installHierarchyKeyBindingsIfNeededInDefaults:(NSUserDefaults *)settings
{
	NSString *installed = @"DidInstallHierarchyKeyBindings";
	NSString *migrated = @"DidRemoveDefaultParentDeleteBinding";
	if ([settings boolForKey:migrated]) return;
	if (![settings boolForKey:installed]) {
		[self installBindings:[self defaultHierarchyKeyBindings] once:installed inDefaults:settings];
	} else {
		// The old installer appended these two entries together in the common table.
		NSArray *common = [settings arrayForKey:@"KeyArray"];
		NSIndexSet *parents = [common indexesOfObjectsPassingTest:^BOOL(NSDictionary *binding, NSUInteger index, BOOL *stop) {
			return [binding[@"action"] integerValue] == COViewerParentFolder;
		}];
		NSDictionary *up = @{@"action": @(COViewerParentFolder), @"keyname": @"command+up arrow", @"key": @"\uF700", @"modifier": @(COKeyModifierCommand)};
		NSDictionary *backspace = @{@"action": @(COViewerParentFolder), @"keyname": @"delete", @"key": @"\177", @"modifier": @0};
		if (parents.count == 2 && parents.lastIndex == parents.firstIndex + 1 &&
			[common[parents.firstIndex] isEqual:up] && [common[parents.lastIndex] isEqual:backspace]) {
			NSMutableArray *updated = [NSMutableArray arrayWithArray:common];
			[updated removeObjectAtIndex:parents.lastIndex];
			[settings setObject:updated forKey:@"KeyArray"];
		}
	}
	[settings setBool:YES forKey:migrated];
}

+ (void)migrateVerticalKeyBindingsIfNeededInDefaults:(NSUserDefaults *)settings
{
	NSString *flag = @"DidMigrateVerticalKeyBindings";
	if ([settings boolForKey:flag]) return;
	NSMutableArray *common = [NSMutableArray arrayWithArray:[settings arrayForKey:@"KeyArray"]];
	// Only the common table shipped these aliases. Mode-specific overrides are user choices.
	NSDictionary *letters = @{@8:@"c", @9:@"d", @35:@"c", @36:@"d"};
	for (NSDictionary *target in [self defaultKeyArray]) {
		NSNumber *action = target[@"action"];
		NSString *letter = letters[action];
		if (!letter || ![@[@"\uF700", @"\uF701"] containsObject:target[@"key"]]) continue;
		NSString *arrow = target[@"key"];
		int modifier = [target[@"modifier"] intValue];
		NSNumber *bookmark = [letter isEqual:@"c"] ? @6 : @7;
		BOOL hasBookmarkLetter = NO;
		NSDictionary *occupied = nil;
		NSMutableArray *aliases = [NSMutableArray array];
		for (NSDictionary *binding in common) {
			NSString *key = [binding[@"key"] lowercaseString];
			int mask = [binding[@"modifier"] intValue];
			if (mask == modifier && [key isEqual:arrow]) occupied = binding;
			if ([binding[@"switchAction"] boolValue]) continue;
			if (!mask && [key isEqual:letter] && [binding[@"action"] isEqual:bookmark]) hasBookmarkLetter = YES;
			if (mask == (modifier | COKeyModifierControl) && [binding[@"action"] isEqual:action] &&
				([key isEqual:letter] || [key isEqual:arrow])) [aliases addObject:binding];
		}
		if (!aliases.count) continue;
		[common removeObjectsInArray:aliases];
		// The original bare arrows duplicated C/D. Never take the only bookmark shortcut.
		if (!modifier && hasBookmarkLetter && [occupied[@"action"] isEqual:bookmark] && ![occupied[@"switchAction"] boolValue])
			[common replaceObjectAtIndex:[common indexOfObject:occupied] withObject:target];
		else if (!occupied) [common addObject:target];
	}
	[settings setObject:common forKey:@"KeyArray"];
	[settings setBool:YES forKey:flag];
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
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:6],@"action",
				@"c",@"keyname", [NSString stringWithFormat:@"c"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:7],@"action",
				@"d",@"keyname", [NSString stringWithFormat:@"d"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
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
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:10],@"action",
				@"a",@"keyname", [NSString stringWithFormat:@"a"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:11],@"action",
				@"s",@"keyname", [NSString stringWithFormat:@"s"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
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
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:15],@"action",
				@"w",@"keyname", [NSString stringWithFormat:@"w"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:16],@"action",
				@"q",@"keyname", [NSString stringWithFormat:@"q"],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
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
	[bindings addObjectsFromArray:[self defaultSwitchbackKeyBindings]];
	[bindings addObjectsFromArray:[self defaultHierarchyKeyBindings]];
	return bindings;
}
+ (void)setDefaultKeyArray
{
	[[NSUserDefaults standardUserDefaults] setObject:[PreferenceController defaultKeyArray] forKey:@"KeyArray"];
}

+ (NSArray*)defaultKeyArrayMode2
{		
	return [NSMutableArray arrayWithObjects:
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:24],@"action",
			@"page up",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSPageUpFunctionKey],@"key",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:25],@"action",
			@"page down",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSPageDownFunctionKey],@"key",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:26],@"action",
			@"shift+space",@"keyname", [NSString stringWithFormat:@"%C",(unichar)0x20],@"key",
			[NSNumber numberWithInt:1],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:27],@"action",
			@"space",@"keyname", [NSString stringWithFormat:@"%C",0x20],@"key",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:28],@"action",
			@"home",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSHomeFunctionKey],@"key",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:29],@"action",
			@"end",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSEndFunctionKey],@"key",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:30],@"action",
			@"up arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSUpArrowFunctionKey],@"key",
			[NSNumber numberWithInt:0],@"modifier",
			[NSNumber numberWithInt:20],@"value",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:31],@"action",
			@"down arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSDownArrowFunctionKey],@"key",
			[NSNumber numberWithInt:0],@"modifier",
			[NSNumber numberWithInt:20],@"value",
			nil],
		
		nil];
}
+ (void)setDefaultKeyArrayMode2
{	
	[[NSUserDefaults standardUserDefaults] setObject:[PreferenceController defaultKeyArrayMode2] forKey:@"KeyArrayMode2"];
}

+ (NSArray*)defaultKeyArrayMode3
{		
	return [NSMutableArray arrayWithObjects:
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:24],@"action",
				@"page up",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSPageUpFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:25],@"action",
				@"page down",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSPageDownFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:26],@"action",
				@"shift+space",@"keyname", [NSString stringWithFormat:@"%C",(unichar)0x20],@"key",
				[NSNumber numberWithInt:1],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:27],@"action",
				@"space",@"keyname", [NSString stringWithFormat:@"%C",0x20],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:28],@"action",
				@"home",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSHomeFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:29],@"action",
				@"end",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSEndFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				nil],
			
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:30],@"action",
				@"up arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSUpArrowFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:20],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:31],@"action",
				@"down arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSDownArrowFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:20],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:32],@"action",
				@"left arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSLeftArrowFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:20],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:33],@"action",
				@"right arrow",@"keyname", [NSString stringWithFormat:@"%C",(unichar)NSRightArrowFunctionKey],@"key",
				[NSNumber numberWithInt:0],@"modifier",
				[NSNumber numberWithInt:20],@"value",
				nil],
			nil];
}
+ (void)setDefaultKeyArrayMode3
{
	[[NSUserDefaults standardUserDefaults] setObject:[PreferenceController defaultKeyArrayMode3] forKey:@"KeyArrayMode3"];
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
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:59],@"action",
			[NSNumber numberWithInt:1],@"button",
			[NSNumber numberWithInt:0],@"modifier",
			nil],
		[NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:59],@"action",
			[NSNumber numberWithInt:0],@"button",
			[NSNumber numberWithInt:4],@"modifier",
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
	shelfColumnsButton = COCountMenu(NSLocalizedString(@"Folder slots", @""), 2, COMaxShelfColumns);
	thumbnailColumnsButton = COCountMenu(NSLocalizedString(@"Thumbnail columns", @""), 1, COMaxThumbnailColumns);
	thumbnailRowsButton = COCountMenu(NSLocalizedString(@"Thumbnail rows", @""), 1, COMaxThumbnailRows);
	NSGridView *grid = [NSGridView gridViewWithViews:@[
		@[COLayoutLabel(NSLocalizedString(@"Folder", @"")), shelfColumnsButton,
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

	NSTextField *unit = [NSTextField labelWithString:@"MB"];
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
	NSColor *viewBackGround;
	if ([defaults objectForKey:@"ViewBackGroundColor"]) {
		viewBackGround = [NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"ViewBackGroundColor"]];
	} else {
		viewBackGround = [NSColor blackColor];
	}
	[viewBackGroundColor setCurrentColor:viewBackGround];
	if ([defaults objectForKey:@"SyncSecondaryDisplayBackground"] != nil) {
		[secondaryDisplayBackgroundSyncCheck setState:[defaults boolForKey:@"SyncSecondaryDisplayBackground"] ? NSControlStateValueOn : NSControlStateValueOff];
	} else {
		[secondaryDisplayBackgroundSyncCheck setState:([defaults integerForKey:@"SecondaryDisplayMode"] != 0) ? NSControlStateValueOn : NSControlStateValueOff];
	}
}

- (void)co_saveViewSettings
{
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[viewBackGroundColor currentColor]] forKey:@"ViewBackGroundColor"];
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

	if ([defaults integerForKey:@"OpenRecentLimit"]) {
		[numberOfOpenRecentTextField setStringValue:[NSString stringWithFormat:@"%i",(int)[defaults integerForKey:@"OpenRecentLimit"] ]];
	}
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
	if ([defaults boolForKey:@"ShowNumber"]) {
		[showPageNumCheck setState:NSControlStateValueOn];
	} else {
		[showPageNumCheck setState:NSControlStateValueOff];
	}

	if ([defaults boolForKey:@"PageNumAutoHide"]) {
		[pageNumAutoHideCheck setState:NSControlStateValueOn];
	} else {
		[pageNumAutoHideCheck setState:NSControlStateValueOff];
	}

	if ([defaults objectForKey:@"TextFont"]) {
		[self co_setPreviewFont:[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"TextFont"]] forTextField:fontTextField];
	} else {
		[self co_setPreviewFont:[ViewerAccessoryGeometry defaultPageNumberFont] forTextField:fontTextField];
	}

	NSColor *textColor;
	if ([defaults objectForKey:@"TextColor"]) {
		textColor = [NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"TextColor"]];
	} else {
		textColor = [NSColor whiteColor];
	}
	[pageColor setCurrentColor:textColor];
	[fontTextField setTextColor:textColor];
	NSColor *textBGColor;
	if ([defaults objectForKey:@"TextBGColor"]) {
		textBGColor = [NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"TextBGColor"]];
	} else {
		textBGColor = [[NSColor blackColor] colorWithAlphaComponent:0.8];
	}
	[pageBGColor setCurrentColor:textBGColor];
	[fontTextField setBackgroundColor:textBGColor];
	NSColor *textBorderColor;
	if ([defaults objectForKey:@"TextBorderColor"]) {
		textBorderColor = [NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"TextBorderColor"]];
	} else {
		textBorderColor = [[NSColor blackColor] colorWithAlphaComponent:0.8];
	}
	[pageBorderColor setCurrentColor:textBorderColor];
}

- (void)co_savePageNumberSettings
{
	int accessoryPlacement = [accessorySettingView pageNumPosition];
	NSDictionary *zeroAccessoryMargin = [NSDictionary dictionaryWithObjectsAndKeys:
										[NSNumber numberWithInt:0],@"x",
										[NSNumber numberWithInt:0],@"y",nil];
	[defaults setInteger:accessoryPlacement forKey:@"PageNumPosition"];
	[defaults setObject:zeroAccessoryMargin forKey:@"Margin_Page"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[fontTextField font]] forKey:@"TextFont"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[pageColor currentColor]] forKey:@"TextColor"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[pageBGColor currentColor]] forKey:@"TextBGColor"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[pageBorderColor currentColor]] forKey:@"TextBorderColor"];
	if ([showPageNumCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"ShowNumber"];
	} else {
		[defaults setBool:NO forKey:@"ShowNumber"];
	}

	if ([pageNumAutoHideCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"PageNumAutoHide"];
	} else {
		[defaults setBool:NO forKey:@"PageNumAutoHide"];
	}
}

- (void)co_loadPageBarSettings
{
	if ([defaults boolForKey:@"ShowPageBar"]) {
		[showPageBarCheck setState:NSControlStateValueOn];
	} else {
		[showPageBarCheck setState:NSControlStateValueOff];
	}

	if ([defaults boolForKey:@"PageBarAutoHide"]) {
		[pageBarAutoHideCheck setState:NSControlStateValueOn];
	} else {
		[pageBarAutoHideCheck setState:NSControlStateValueOff];
	}
	if ([defaults boolForKey:@"PageBarShowThumbnail"]) {
		[pageBarShowThumbCheck setState:NSControlStateValueOn];
	} else {
		[pageBarShowThumbCheck setState:NSControlStateValueOff];
	}

	NSColor *pageBarBG;
	if ([defaults objectForKey:@"PageBarBGColor"]) {
		pageBarBG = [NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarBGColor"]];
	} else {
		pageBarBG = [[NSColor blackColor] colorWithAlphaComponent:0.8];
	}
	[pageBarBGColor setCurrentColor:pageBarBG];
	[pageBarFontTextField setBackgroundColor:pageBarBG];
	NSColor *pageBarBorder;
	if ([defaults objectForKey:@"PageBarBorderColor"]) {
		pageBarBorder = [NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarBorderColor"]];
	} else {
		pageBarBorder = [NSColor whiteColor];
	}
	[pageBarBorderColor setCurrentColor:pageBarBorder];
	NSColor *pageBarReaded;
	if ([defaults objectForKey:@"PageBarReadedColor"]) {
		pageBarReaded = [NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarReadedColor"]];
	} else {
		pageBarReaded = [[NSColor whiteColor] colorWithAlphaComponent:0.5];
	}
	[pageBarReadedColor setCurrentColor:pageBarReaded];
	NSColor *pageBarFont;
	if ([defaults objectForKey:@"PageBarFontColor"]) {
		pageBarFont = [NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarFontColor"]];
	} else {
		pageBarFont = [NSColor whiteColor];
	}
	[pageBarFontColor setCurrentColor:pageBarFont];
	[pageBarFontTextField setTextColor:pageBarFont];
	if ([defaults objectForKey:@"PageBarTextFont"]) {
		[self co_setPreviewFont:[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarTextFont"]] forTextField:pageBarFontTextField];
	} else {
		[self co_setPreviewFont:[NSFont userFontOfSize:14] forTextField:pageBarFontTextField];
	}
}

- (void)co_savePageBarSettings
{
	int accessoryPlacement = [accessorySettingView pageNumPosition];
	NSDictionary *zeroAccessoryMargin = [NSDictionary dictionaryWithObjectsAndKeys:
										[NSNumber numberWithInt:0],@"x",
										[NSNumber numberWithInt:0],@"y",nil];
	[defaults setInteger:accessoryPlacement forKey:@"PageBarPosition"];
	[defaults setObject:zeroAccessoryMargin forKey:@"Margin_PageBar"];
	[defaults setObject:[accessorySettingView pageBarSize] forKey:@"PageBarSize"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[pageBarBGColor currentColor]] forKey:@"PageBarBGColor"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[pageBarBorderColor currentColor]] forKey:@"PageBarBorderColor"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[pageBarReadedColor currentColor]] forKey:@"PageBarReadedColor"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[pageBarFontColor currentColor]] forKey:@"PageBarFontColor"];
	[defaults setObject:[NSArchiver archivedDataWithRootObject:[pageBarFontTextField font]] forKey:@"PageBarTextFont"];
	if ([showPageBarCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"ShowPageBar"];
	} else {
		[defaults setBool:NO forKey:@"ShowPageBar"];
	}

	if ([pageBarAutoHideCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"PageBarAutoHide"];
	} else {
		[defaults setBool:NO forKey:@"PageBarAutoHide"];
	}
	if ([pageBarShowThumbCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"PageBarShowThumbnail"];
	} else {
		[defaults setBool:NO forKey:@"PageBarShowThumbnail"];
	}
}

- (void)dealloc
{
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
	NSMutableDictionary *arrays = [NSMutableDictionary dictionary];
	for (NSString *key in factory) arrays[key] = [defaults arrayForKey:key] ?: @[];
	[inputEditor begin:arrays];
	[inputView start:factory];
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
	//int skipPage = [defaults integerForKey:@"SkipPage"];
	int singleSetting = (int)[defaults integerForKey:@"SingleSetting"];
	BOOL readSubFolder = [defaults boolForKey:@"ReadSubFolder"];
	float wheelSensitivity = [defaults floatForKey:@"WheelSensitivity"];
	BOOL openLastFolder = [defaults boolForKey:@"OpenLastFolder"];
    BOOL useCalayer = [defaults boolForKey:@"UseCALayer"];

	int prevPageAction = (int)[defaults integerForKey:@"PrevPageMode"];
	int canScrollAction = (int)[defaults integerForKey:@"CanScrollMode"];

	[prevPageActionPopUpButton selectItemAtIndex:prevPageAction];
	[canScrollActionPopUpButton selectItemAtIndex:canScrollAction];

	if ([defaults boolForKey:@"ChangeOpenWith"]) {
		[changeOpenWithCheck setState:NSControlStateValueOn];
	} else {
		[changeOpenWithCheck setState:NSControlStateValueOff];
	}
	if ([defaults boolForKey:@"ChangeCreator"]) {
		[changeCreatorCheck setState:NSControlStateValueOn];
	} else {
		[changeCreatorCheck setState:NSControlStateValueOff];
	}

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

	//[skipPageTextField setStringValue:[NSString stringWithFormat:@"%d", skipPage]];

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

	if (readSubFolder == YES) {
		[readSubFolderCheck setState:NSControlStateValueOn];
	} else {
		[readSubFolderCheck setState:NSControlStateValueOff];
	}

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

	BOOL readSubFolder;
	if ([readSubFolderCheck state] == NSControlStateValueOn) {
		readSubFolder = YES;
	} else {
		readSubFolder = NO;
	}
	[defaults setBool:readSubFolder forKey:@"ReadSubFolder"];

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

	//skipPage = [[skipPageTextField stringValue] intValue];
	//[defaults setInteger:skipPage forKey:@"SkipPage"];

	[self co_saveLayoutSettings];

	[defaults setDouble:COSlideshowDelay(slideshowTextField.doubleValue) forKey:@"SlideshowDelay"];

	int prevPageAction = (int)[prevPageActionPopUpButton indexOfSelectedItem];
	int canScrollAction = (int)[canScrollActionPopUpButton indexOfSelectedItem];
	[defaults setInteger:prevPageAction forKey:@"PrevPageMode"];
	[defaults setInteger:canScrollAction forKey:@"CanScrollMode"];

	if ([changeOpenWithCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"ChangeOpenWith"];
	} else {
		[defaults setBool:NO forKey:@"ChangeOpenWith"];
	}
	if ([changeCreatorCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"ChangeCreator"];
	} else {
		[defaults setBool:NO forKey:@"ChangeCreator"];
	}

	[defaults setBool:([hideMenubarCheck state] != NSControlStateValueOn) forKey:@"DontHideMenuBar"];
	if ([showThumbnailCheck state]==NSControlStateValueOn) {
		[defaults setBool:YES forKey:@"ShowThumbnailWhenOpen"];
	} else {
		[defaults setBool:NO forKey:@"ShowThumbnailWhenOpen"];
	}

	[defaults setInteger:[openLinkPopUpButton indexOfSelectedItem] forKey:@"OpenLinkMode"];

	[defaults setInteger:[changeCurrentFolderPopUpButton indexOfSelectedItem] forKey:@"ChangeCurrentFolder"];
}

- (void)preferences
{
	[accessorySettingView setPreferences];
	[self co_installAppearanceLayoutIfNeeded];

	[self co_loadInputSettings];
	[self co_loadGeneralSettings];
	[self co_loadReadingSettings];

	/*history*/
	[self co_loadHistorySettings];

	/*pageBar*/
	[self co_loadPageBarSettings];

	[self co_loadLoupeSettings];
	[self co_loadViewSettings];
	[self co_loadCacheSettings];

	/*pagenumber*/
	[self co_loadPageNumberSettings];

	if ([window isVisible]) {
		[preferences setLevel:NSModalPanelWindowLevel];
	}
	int result;
	result = (int)[[NSApplication sharedApplication] runModalForWindow:preferences];
	[inputView finish];
	if (result != DIALOG_OK) [inputEditor cancel];
	[preferences orderOut:self];
	
	if (result == DIALOG_CANCEL) return;
	if (result == DIALOG_OK) {
		[self co_saveGeneralSettings];

		if (inputEditor.hasChanges) [inputEditor commitTo:defaults];
		[inputEditor cancel];

		/*
		[accessorySettingView pageBarPosition];
		[accessorySettingView pageBarMargin];
		[accessorySettingView pageBarSize];
		[accessorySettingView pageStringPosition];
		[accessorySettingView pageMargin];
		*/

		/*pageNum*/
		[self co_savePageNumberSettings];
		/*pageBar*/
		[self co_savePageBarSettings];

		[self co_saveLoupeSettings];
		[self co_saveCacheSettings];
		[self co_saveViewSettings];

		[self co_saveReadingSettings];

		[self co_saveHistorySettings];

		[defaults synchronize];

		if ([window isVisible]) {
			[[NSApp keyWindow] makeKeyAndOrderFront:self];
		}
		[controller setPreferences];
		return;
	} else if (result == NSRunAbortedResponse) {
		[[NSApp keyWindow] makeKeyAndOrderFront:self];
		return;
    }
}

- (IBAction)sheetOk:(id)sender
{
	if (preferences.attachedSheet) return;
	if (previewLimitField.currentEditor && ![preferences makeFirstResponder:nil]) return;
	if (storePreviewsCheck.state == NSControlStateValueOn && ![self co_previewByteLimit]) {
		[advancedTab.tabView selectTabViewItem:advancedTab];
		NSAlert *alert = [[[NSAlert alloc] init] autorelease];
		alert.messageText = NSLocalizedString(@"Enter a whole number of at least 1 MB for the preview limit.", @"");
		[alert runModal];
		[previewLimitField selectText:nil];
		return;
	}
	[[NSApplication sharedApplication] stopModalWithCode:DIALOG_OK];
}

- (IBAction)sheetCancel:(id)sender
{
	if (preferences.attachedSheet) return;
	[[NSApplication sharedApplication] stopModalWithCode:DIALOG_CANCEL];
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
    NSBeginAlertSheet(NSLocalizedString(@"Disposing of settings",@""),
					  NSLocalizedString(@"OK",@""), 
					  NSLocalizedString(@"Cancel",@""), 
					  nil, 
					  preferences, 
					  self, 
					  @selector(sureDisposeSettingAlertSheetDidEnd:returnCode:contextInfo:), 
					  nil, 
					  nil, 
					  NSLocalizedString(@"Are you sure you want to delete the setting which file is not found?",@""));
}
- (void)sureDisposeSettingAlertSheetDidEnd:(NSWindow*)sheet returnCode:(int)returnCode contextInfo:(void*)contextInfo
{
    [sheet orderOut:self];
	
	if(returnCode == NSAlertDefaultReturn) {
		[[NSApplication sharedApplication] beginSheet:disposeSettingPanel 
									   modalForWindow:preferences 
										modalDelegate:self 
									   didEndSelector:@selector(disposeSettingSheetDidEnd:returnCode:contextInfo:) 
										  contextInfo:nil];
		
		COSettingsCleanup *job = [[[COSettingsCleanup alloc] init] autorelease];
		job.books = [defaults dictionaryForKey:@"BookSettings"];
		job.keys = job.books.keyEnumerator;
		job.pages = [defaults arrayForKey:@"LastPages"];
		job.keptBooks = [NSMutableDictionary dictionary];
		job.keptPages = [NSMutableArray array];
		self.cleanup = job;
		[disposeSettingProgress setMaxValue:job.books.count + job.pages.count];
		[disposeSettingProgress setDoubleValue:0];
		[self scheduleSettingsCleanup:job];
	}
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
	NSUInteger total = job.books.count + job.pages.count;
	if (job.processed < total) {
		id key = [job.keys nextObject];
		NSDictionary *entry = key ? job.books[key] : job.pages[job.processed - job.books.count];
		NSString *path = [controller pathForBookEntry:entry];
		if (path && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
			if (key) job.keptBooks[key] = entry;
			else [job.keptPages addObject:entry];
		}
		job.processed++;
		[disposeSettingProgress setDoubleValue:job.processed];
		if (job != self.cleanup) return;
		[self scheduleSettingsCleanup:job];
		return;
	}
	self.cleanup = nil;
	[defaults setObject:job.keptBooks forKey:@"BookSettings"];
	[defaults setObject:job.keptPages forKey:@"LastPages"];
	[defaults synchronize];
	[[NSApplication sharedApplication] endSheet:disposeSettingPanel returnCode:DIALOG_OK];
}

- (IBAction)disposeSettingsCancel:(id)sender
{
	if (!self.cleanup) return;
	self.cleanup = nil;
	[[NSApplication sharedApplication] endSheet:disposeSettingPanel returnCode:DIALOG_CANCEL];
}

- (void)disposeSettingSheetDidEnd:(NSWindow*)sheet returnCode:(int)returnCode contextInfo:(void*)contextInfo
{
	self.cleanup = nil;
	[disposeSettingPanel orderOut:self];
	
	NSString *message;
	if (returnCode==DIALOG_CANCEL) {
		message = NSLocalizedString(@"Disposing of settings was canceled",@"");
	} else {
		message = NSLocalizedString(@"Disposing of settings was completed",@"");
	}
	
    NSBeginAlertSheet(NSLocalizedString(@"Disposing of settings",@""),
					  NSLocalizedString(@"OK",@""), 
					  nil, 
					  nil, 
					  preferences, 
					  self, 
					  @selector(completeDisposeSettingAlertSheetDidEnd:returnCode:contextInfo:), 
					  nil, 
					  nil, 
                      @"%@", message);
}
- (void)completeDisposeSettingAlertSheetDidEnd:(NSWindow*)sheet returnCode:(int)returnCode contextInfo:(void*)contextInfo
{
    [sheet orderOut:self];
}

#pragma mark fontConfig
- (void)co_setPreviewFont:(NSFont *)font forTextField:(NSTextField *)textField
{
	[textField setFont:font];
	NSButton *button = textField == fontTextField ? pageNumberFontButton : pageBarFontButton;
	NSString *name = [font displayName] ?: [font fontName];
	[[button cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
	[button setTitle:name];
	[button setToolTip:[NSString localizedStringWithFormat:@"%@ · %g pt", name, [font pointSize]]];
}

/*
 The Page Number and Page Bar font-panel controls (-showFontPanel:/
 -showPageBarFontPanel:, -changeFont:/-changePageBarFont:, and the color
 setters below) are structurally identical, differing only in which text
 field they target - and, for the panel-opening pair, which selector
 NSFontManager should call back on. Shared here rather than duplicated.
 */
- (void)co_showFontPanelForTextField:(NSTextField *)textField changeAction:(SEL)changeAction
{
	NSFontPanel *fontPanel = [[NSFontManager sharedFontManager] fontPanel:YES];
	[[NSFontManager sharedFontManager] setSelectedFont:[textField font] isMultiple:NO];
	[fontPanel setLevel:NSMainMenuWindowLevel];
	[fontPanel setDelegate:(id)self];
	[[NSFontManager sharedFontManager] setAction:changeAction];
	[fontPanel makeKeyAndOrderFront:self];
}

- (void)co_changeFont:(id)fontManager forTextField:(NSTextField *)textField
{
	NSFont *oldFont = [textField font];
	NSFont *newFont = [fontManager convertFont:oldFont];
	[self co_setPreviewFont:newFont forTextField:textField];
}

- (void)co_setTextColor:(NSColor *)color forTextField:(NSTextField *)textField
{
	[textField setTextColor:color];
}

- (void)co_setBackgroundColor:(NSColor *)color forTextField:(NSTextField *)textField
{
	[textField setBackgroundColor:color];
}

- (IBAction)showFontPanel:(id)sender
{
	[self co_showFontPanelForTextField:fontTextField changeAction:@selector(changeFont:)];
}
- (void)changeFont:(id)fontManager
{
	[self co_changeFont:fontManager forTextField:fontTextField];
}
- (IBAction)changeFontColor:(id)sender
{
	[self co_setTextColor:[sender currentColor] forTextField:fontTextField];
}
- (IBAction)changeFontBGColor:(id)sender
{
	[self co_setBackgroundColor:[sender currentColor] forTextField:fontTextField];
}

- (IBAction)showPageBarFontPanel:(id)sender
{
	[self co_showFontPanelForTextField:pageBarFontTextField changeAction:@selector(changePageBarFont:)];
}
- (void)changePageBarFont:(id)fontManager
{
	[self co_changeFont:fontManager forTextField:pageBarFontTextField];
}
- (IBAction)changePageBarFontColor:(id)sender
{
	[self co_setTextColor:[sender currentColor] forTextField:pageBarFontTextField];
}
- (IBAction)changePageBarBGColor:(id)sender
{
	[self co_setBackgroundColor:[sender currentColor] forTextField:pageBarFontTextField];
}

/*
 Shared reset-to-defaults plumbing for -resetPageNumberAppearance:/
 -resetPageBarAppearance:: set a font on a text field, then restore its
 text/background colors along with the matching color-swatch buttons,
 and a separate border-color swatch. The two callers differ in which
 checkboxes they flip on, which font/colors they reset to, and (Page
 Bar only) an extra "read" color swatch, so those stay in each
 IBAction - only this text-field/color-swatch part is identical.
 */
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

- (NSFontPanelModeMask) validModesForFontPanel : (NSFontPanel *) fontPanel
{
#if MAC_OS_X_VERSION_MAX_ALLOWED >= 1040
	if([NSObject respondsToSelector:@selector(finalize)]){
		return (NSFontPanelAllModesMask - NSFontPanelAllEffectsModeMask);
	}
#endif
	
	return NSFontPanelStandardModesMask;
}
#pragma mark setPageString&PageBarPosition
- (IBAction)setPosition:(id)sender
{
	[accessorySettingPanel setWorksWhenModal:YES];
	[accessorySettingPanel setBackgroundColor:[viewBackGroundColor currentColor]];
	[accessorySettingPanel setLevel:NSMainMenuWindowLevel];
	[accessorySettingPanel setDelegate:(id)self];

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
