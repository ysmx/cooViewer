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

@interface COKeyBindingRow : NSObject
@property (nonatomic) BOOL isSection;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) int action;
@property (nonatomic, retain) id value;
@property (nonatomic, copy) NSArray<NSDictionary *> *bindings;
@end

@implementation COKeyBindingRow
- (void)dealloc
{
	[_title release];
	[_value release];
	[_bindings release];
	[super dealloc];
}
@end

@interface COKeyCapButton : NSButton
@property (nonatomic, retain) NSDictionary *binding;
@property (nonatomic) BOOL primary;
@end

@implementation COKeyCapButton
- (void)dealloc
{
	[_binding release];
	[super dealloc];
}

- (void)drawRect:(NSRect)dirtyRect
{
	NSRect bounds = NSInsetRect(self.bounds, 0.5, 0.5);
	NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:5.0 yRadius:5.0];
	CGFloat bgAlpha = self.isHighlighted ? 0.18 : (self.primary ? 0.08 : 0.03);
	CGFloat strokeAlpha = self.isHighlighted ? 0.45 : (self.primary ? 0.28 : 0.16);
	[[NSColor.labelColor colorWithAlphaComponent:bgAlpha] setFill];
	[path fill];
	[[NSColor.labelColor colorWithAlphaComponent:strokeAlpha] setStroke];
	path.lineWidth = 1.0;
	[path stroke];

	NSFont *font = [NSFont systemFontOfSize:12.0 weight:self.primary ? NSFontWeightMedium : NSFontWeightRegular];
	NSColor *textColor = self.primary ? NSColor.labelColor : NSColor.secondaryLabelColor;
	NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: textColor};
	NSSize size = [self.title sizeWithAttributes:attrs];
	NSPoint pt = NSMakePoint(round((NSWidth(self.bounds) - size.width) / 2.0),
							 round((NSHeight(self.bounds) - size.height) / 2.0));
	[self.title drawAtPoint:pt withAttributes:attrs];
}
@end

@interface COKeyAddButton : NSButton
@property (nonatomic) int actionTag;
@property (nonatomic, retain) id actionValue;
@end

@implementation COKeyAddButton
- (void)dealloc
{
	[_actionValue release];
	[super dealloc];
}

- (void)drawRect:(NSRect)dirtyRect
{
	NSRect bounds = NSInsetRect(self.bounds, 1.0, 1.0);
	if (self.isHighlighted) {
		NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:5.0 yRadius:5.0];
		[[NSColor.labelColor colorWithAlphaComponent:0.12] setFill];
		[bg fill];
	}
	NSFont *font = [NSFont systemFontOfSize:14.0 weight:NSFontWeightRegular];
	NSColor *color = self.isHighlighted ? NSColor.labelColor : NSColor.tertiaryLabelColor;
	NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: color};
	NSSize size = [@"+" sizeWithAttributes:attrs];
	NSPoint pt = NSMakePoint(round((NSWidth(self.bounds) - size.width) / 2.0),
							 round((NSHeight(self.bounds) - size.height) / 2.0));
	[@"+" drawAtPoint:pt withAttributes:attrs];
}
@end

@interface PreferenceController (KeyBindingsAdapter)
- (NSArray<COKeyBindingRow *> *)co_keyDisplayRows;
- (void)co_keyCapClicked:(COKeyCapButton *)sender;
- (void)co_keyAddClicked:(COKeyAddButton *)sender;
@end

@interface COKeyBindingsTableAdapter : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, assign) PreferenceController *owner;
@end

@implementation COKeyBindingsTableAdapter

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
	return (NSInteger)[self.owner co_keyDisplayRows].count;
}

- (BOOL)tableView:(NSTableView *)tableView isGroupRow:(NSInteger)row
{
	NSArray<COKeyBindingRow *> *rows = [self.owner co_keyDisplayRows];
	return row >= 0 && row < (NSInteger)rows.count && rows[row].isSection;
}

- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row
{
	NSArray<COKeyBindingRow *> *rows = [self.owner co_keyDisplayRows];
	if (row >= 0 && row < (NSInteger)rows.count && rows[row].isSection) return 26.0;
	return 32.0;
}

- (BOOL)tableView:(NSTableView *)tableView shouldSelectRow:(NSInteger)row
{
	return NO;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)rowIndex
{
	NSArray<COKeyBindingRow *> *rows = [self.owner co_keyDisplayRows];
	if (rowIndex < 0 || rowIndex >= (NSInteger)rows.count) return nil;
	COKeyBindingRow *row = rows[rowIndex];
	CGFloat width = NSWidth(tableView.bounds);
	if (width <= 0) width = 488.0;

	if (row.isSection) {
		NSView *header = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, 26.0)] autorelease];
		NSTextField *label = [NSTextField labelWithString:row.title ?: @""];
		label.font = [NSFont systemFontOfSize:11.0 weight:NSFontWeightSemibold];
		label.textColor = NSColor.secondaryLabelColor;
		label.frame = NSMakeRect(10.0, 4.0, width - 20.0, 15.0);
		label.autoresizingMask = NSViewWidthSizable;
		[header addSubview:label];
		return header;
	}

	NSView *cell = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, 32.0)] autorelease];
	CGFloat rightX = width - 10.0;

	COKeyAddButton *addBtn = [[[COKeyAddButton alloc] initWithFrame:NSMakeRect(rightX - 22.0, 5.0, 22.0, 22.0)] autorelease];
	addBtn.bordered = NO;
	addBtn.title = @"+";
	addBtn.actionTag = row.action;
	addBtn.actionValue = row.value;
	addBtn.target = self.owner;
	addBtn.action = @selector(co_keyAddClicked:);
	addBtn.toolTip = NSLocalizedString(@"Add Shortcut…", @"");
	addBtn.autoresizingMask = NSViewMinXMargin;
	[cell addSubview:addBtn];
	rightX -= 28.0;

	NSMutableArray<COKeyCapButton *> *buttons = [NSMutableArray arrayWithCapacity:row.bindings.count];
	for (NSUInteger i = 0; i < row.bindings.count; i++) {
		NSDictionary *binding = row.bindings[i];
		BOOL primary = (i == 0);
		BOOL reverses = [binding[@"switchAction"] boolValue];
		NSString *keyText = [binding co_displayKeyName];
		NSString *capTitle = reverses ? [NSString stringWithFormat:@"⇄ %@", keyText] : keyText;
		NSFont *font = [NSFont systemFontOfSize:12.0 weight:primary ? NSFontWeightMedium : NSFontWeightRegular];
		CGFloat textW = ceil([capTitle sizeWithAttributes:@{NSFontAttributeName: font}].width);
		CGFloat capW = MAX(28.0, textW + 14.0);
		COKeyCapButton *btn = [[[COKeyCapButton alloc] initWithFrame:NSMakeRect(0, 5.0, capW, 22.0)] autorelease];
		btn.bordered = NO;
		btn.title = capTitle;
		btn.binding = binding;
		btn.primary = primary;
		btn.target = self.owner;
		btn.action = @selector(co_keyCapClicked:);
		if (reverses) btn.toolTip = NSLocalizedString(@"Reverses when moving from left to right.", @"");
		btn.autoresizingMask = NSViewMinXMargin;
		[buttons addObject:btn];
	}
	CGFloat x = rightX;
	for (NSInteger i = (NSInteger)buttons.count - 1; i >= 0; i--) {
		COKeyCapButton *btn = buttons[i];
		CGFloat w = NSWidth(btn.frame);
		x -= w;
		btn.frame = NSMakeRect(x, 5.0, w, 22.0);
		[cell addSubview:btn];
		x -= 6.0;
	}

	CGFloat labelMaxW = MAX(80.0, x - 14.0);
	NSTextField *titleField = [NSTextField labelWithString:row.title ?: @""];
	titleField.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightRegular];
	titleField.textColor = NSColor.labelColor;
	titleField.lineBreakMode = NSLineBreakByTruncatingTail;
	titleField.frame = NSMakeRect(14.0, 7.0, labelMaxW, 18.0);
	titleField.autoresizingMask = NSViewWidthSizable;
	[cell addSubview:titleField];

	NSBox *divider = [[[NSBox alloc] initWithFrame:NSMakeRect(14.0, 0.0, width - 24.0, 1.0)] autorelease];
	divider.boxType = NSBoxSeparator;
	divider.alphaValue = 0.35;
	divider.autoresizingMask = NSViewWidthSizable;
	[cell addSubview:divider];

	return cell;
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
	COKeyBindingsTableAdapter *keyTableAdapter;
}
@property (retain) COSettingsCleanup *cleanup;
@property (retain) NSDictionary *bindingBeingEdited;
- (void)co_installReadingControls;
- (void)co_installAppearanceLayoutIfNeeded;
- (void)co_installPreviewCacheControls;
- (void)co_setPreviewFont:(NSFont *)font forTextField:(NSTextField *)textField;
- (NSTextField *)co_labelForControl:(NSView *)control minimumGap:(CGFloat)minimumGap maximumGap:(CGFloat)maximumGap;
- (NSTextField *)co_labelForControl:(NSView *)control maximumGap:(CGFloat)maximumGap;
- (NSButton *)co_buttonToLeftOfView:(NSView *)view minimumGap:(CGFloat)minimumGap maximumGap:(CGFloat)maximumGap;
- (NSButton *)co_buttonToLeftOfView:(NSView *)view maximumGap:(CGFloat)maximumGap;
- (BOOL)co_isStaticLabel:(NSView *)view;
- (void)co_sizeLabelToFit:(NSTextField *)label;
- (void)co_centerView:(NSView *)view onReferenceView:(NSView *)referenceView;
- (void)co_placeView:(NSView *)view afterView:(NSView *)previousView spacing:(CGFloat)spacing;
- (void)co_expandStaticLabelsInView:(NSView *)container minimumY:(CGFloat)minimumY maximumY:(CGFloat)maximumY rightMargin:(CGFloat)rightMargin;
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
		@{@"action": @(COViewerParentFolder), @"keyname": @"command+up arrow", @"key": @"\uF700", @"modifier": @(COKeyModifierCommand)},
		@{@"action": @(COViewerParentFolder), @"keyname": @"delete", @"key": @"\177", @"modifier": @0}
	];
}

+ (void)installBindings:(NSArray *)bindings once:(NSString *)installed inDefaults:(NSUserDefaults *)settings
{
	if ([settings boolForKey:installed]) return;
	NSMutableArray *common = [NSMutableArray arrayWithArray:[settings arrayForKey:@"KeyArray"]];
	// Compare against the original assignments so both parent shortcuts can be installed together.
	NSArray *groups = @[[NSArray arrayWithArray:common], [settings arrayForKey:@"KeyArrayMode2"] ?: @[], [settings arrayForKey:@"KeyArrayMode3"] ?: @[]];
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
	[self installBindings:[self defaultHierarchyKeyBindings] once:@"DidInstallHierarchyKeyBindings" inDefaults:settings];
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
	[keyPanelTextView setTarget:self];
    [keyPanelTextView setAction:@selector(keyConfigAction:)];
	[keyPanelTextView setAlignment:NSTextAlignmentCenter];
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

- (NSButton *)co_buttonToLeftOfView:(NSView *)view maximumGap:(CGFloat)maximumGap
{
	return [self co_buttonToLeftOfView:view minimumGap:0.0 maximumGap:maximumGap];
}

- (NSButton *)co_buttonToLeftOfView:(NSView *)view minimumGap:(CGFloat)minimumGap maximumGap:(CGFloat)maximumGap
{
	NSView *container = [view superview];
	NSRect sourceFrame = [view frame];
	CGFloat sourceMidY = NSMidY(sourceFrame);
	NSButton *bestButton = nil;
	CGFloat bestScore = CGFLOAT_MAX;

	for (NSView *candidate in [container subviews]) {
		NSRect frame;
		CGFloat gap;
		CGFloat midDelta;
		CGFloat score;

		if (![candidate isKindOfClass:[NSButton class]]) {
			continue;
		}
		if ([candidate isKindOfClass:[NSPopUpButton class]]) {
			continue;
		}

		frame = [candidate frame];
		gap = NSMinX(sourceFrame) - NSMaxX(frame);
		midDelta = fabs(NSMidY(frame) - sourceMidY);
		if (gap < minimumGap || gap > maximumGap || midDelta > 10.0) {
			continue;
		}

		score = midDelta * 100.0 + gap;
		if (score < bestScore) {
			bestScore = score;
			bestButton = (NSButton*)candidate;
		}
	}

	return bestButton;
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

- (void)co_expandStaticLabelsInView:(NSView *)container minimumY:(CGFloat)minimumY maximumY:(CGFloat)maximumY rightMargin:(CGFloat)rightMargin
{
	for (NSView *candidate in [container subviews]) {
		NSRect frame;

		if (![self co_isStaticLabel:candidate]) {
			continue;
		}

		frame = [candidate frame];
		if (NSMinY(frame) < minimumY || NSMinY(frame) > maximumY) {
			continue;
		}

		frame.size.width = MAX(frame.size.width, NSWidth([container bounds]) - rightMargin - NSMinX(frame));
		[candidate setFrame:frame];
	}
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
	NSTextField *inputPrevPageActionLabel;
	NSArray *appearanceColorPopUpButtons;
	NSButton *keyResetButton;
	NSButton *mouseResetButton;
	NSView *inputRootView;
	NSView *keyboardInputView;
	NSView *mouseInputView;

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
	inputPrevPageActionLabel = [self co_labelForControl:prevPageActionPopUpButton maximumGap:340.0];
	keyResetButton = [self co_buttonToLeftOfView:keyModePopUpButton minimumGap:-24.0 maximumGap:120.0];
	mouseResetButton = [self co_buttonToLeftOfView:mouseModePopUpButton minimumGap:-24.0 maximumGap:120.0];
	inputRootView = [inputTabView superview];
	keyboardInputView = [[inputTabView tabViewItemAtIndex:0] view];
	mouseInputView = [[inputTabView tabViewItemAtIndex:1] view];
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

	// Unlike the field blocks above, these three don't go through
	// co_placeView:/co_centerView: - the popup they anchor to sits at a
	// fixed distance from its container's trailing edge rather than
	// after another control, so the label/button on its other side has
	// to grow or shrink to fill whatever room is left. See #114.
	if (inputPrevPageActionLabel && inputRootView) {
		NSRect popupFrame = [prevPageActionPopUpButton frame];

		// Anchor the popup 17pt from the input tab's trailing edge...
		popupFrame.origin.x = NSWidth([inputRootView bounds]) - 17.0 - popupFrame.size.width;
		[prevPageActionPopUpButton setFrame:popupFrame];
		[self co_centerView:inputPrevPageActionLabel onReferenceView:prevPageActionPopUpButton];

		// ...then stretch the label (fixed at the tab's leading edge) to
		// fill the remaining space up to 8pt before the popup.
		popupFrame = [inputPrevPageActionLabel frame];
		popupFrame.size.width = NSMinX([prevPageActionPopUpButton frame]) - 8.0 - NSMinX(popupFrame);
		[inputPrevPageActionLabel setFrame:popupFrame];
	}

	if (keyResetButton) {
		[self co_installKeyboardBindingsLayoutInView:keyboardInputView resetButton:keyResetButton];
	}

	if (mouseResetButton) {
		NSRect popupFrame = [mouseModePopUpButton frame];
		// Same idea as keyModePopUpButton above, but the mouse popup is
		// always placed right after its reset button (unconditionally,
		// not just when it would otherwise overlap) - the two controls
		// were laid out closer together in the XIB for this tab.
		CGFloat minimumX = NSMaxX([mouseResetButton frame]) + 8.0;
		CGFloat maximumWidth = NSWidth([mouseInputView bounds]) - 12.0 - minimumX;

		popupFrame.origin.x = minimumX;
		popupFrame.size.width = MIN(popupFrame.size.width, maximumWidth);
		[mouseModePopUpButton setFrame:popupFrame];
	}

	[self co_expandStaticLabelsInView:mouseInputView minimumY:130.0 maximumY:150.0 rightMargin:12.0];

	didInstallAppearanceLayout = YES;
}

- (void)co_installKeyboardBindingsLayoutInView:(NSView *)container resetButton:(NSButton *)resetButton
{
	if (!container || !inputTableView) return;
	NSRect bounds = container.bounds;
	CGFloat margin = 20.0;
	CGFloat contentWidth = NSWidth(bounds) - margin * 2.0;

	keyModePopUpButton.hidden = YES;
	if (!keyModeSegmentedControl) {
		NSArray *labels = @[
			NSLocalizedString(@"Basic (Fit to Screen)", @""),
			NSLocalizedString(@"Fit to Screen Width", @""),
			NSLocalizedString(@"No Scale", @"")
		];
		keyModeSegmentedControl = [[NSSegmentedControl segmentedControlWithLabels:labels
																   trackingMode:NSSegmentSwitchTrackingSelectOne
																		 target:self
																		 action:@selector(co_keyModeSegmentChanged:)] retain];
		keyModeSegmentedControl.controlSize = NSControlSizeSmall;
		if (@available(macOS 10.13, *)) {
			keyModeSegmentedControl.segmentDistribution = NSSegmentDistributionFillEqually;
		}
		[container addSubview:keyModeSegmentedControl];
	}
	keyModeSegmentedControl.frame = NSMakeRect(margin, NSHeight(bounds) - 30.0, contentWidth, 24.0);
	keyModeSegmentedControl.selectedSegment = MAX(0, [keyModePopUpButton indexOfSelectedItem]);

	NSScrollView *scrollView = inputTableView.enclosingScrollView;
	if (scrollView) {
		scrollView.frame = NSMakeRect(margin, 38.0, contentWidth, NSHeight(bounds) - 76.0);
	}

	inputTableView.headerView = nil;
	inputTableView.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
	inputTableView.intercellSpacing = NSMakeSize(0.0, 0.0);
	inputTableView.usesAlternatingRowBackgroundColors = NO;
	while (inputTableView.tableColumns.count > 1) {
		[inputTableView removeTableColumn:inputTableView.tableColumns.lastObject];
	}
	if (inputTableView.tableColumns.count == 1) {
		NSTableColumn *col = inputTableView.tableColumns.firstObject;
		col.identifier = @"shortcutRow";
		col.width = contentWidth - 18.0;
		col.minWidth = 200.0;
	}
	if (!keyTableAdapter) {
		keyTableAdapter = [[COKeyBindingsTableAdapter alloc] init];
		keyTableAdapter.owner = self;
	}
	inputTableView.dataSource = keyTableAdapter;
	inputTableView.delegate = keyTableAdapter;

	NSButton *addButton = nil;
	for (NSView *subview in container.subviews) {
		if ([subview isKindOfClass:NSTextField.class]) {
			subview.hidden = YES;
		} else if ([subview isKindOfClass:NSButton.class]) {
			NSButton *btn = (NSButton *)subview;
			if (btn.action == @selector(keyConfigDelete:)) {
				btn.hidden = YES;
			} else if (btn.action == @selector(keyConfig:)) {
				addButton = btn;
			}
		}
	}
	if (addButton) {
		addButton.title = NSLocalizedString(@"Add Shortcut…", @"");
		[addButton sizeToFit];
		NSRect f = addButton.frame;
		f.origin = NSMakePoint(margin - 4.0, 4.0);
		f.size.width = MAX(f.size.width + 8.0, 110.0);
		addButton.frame = f;
	}
	if (resetButton) {
		[resetButton sizeToFit];
		NSRect f = resetButton.frame;
		f.size.width = MAX(f.size.width + 8.0, 82.0);
		f.origin = NSMakePoint(margin + contentWidth - f.size.width + 4.0, 4.0);
		resetButton.frame = f;
	}

	[self co_installKeyPanelLayout];
}

- (void)co_installKeyPanelLayout
{
	if (!keyConfigPanel) return;
	NSView *content = keyConfigPanel.contentView;
	if (!content) return;
	CGFloat w = NSWidth(content.bounds);

	NSScrollView *textScroll = keyPanelTextView.enclosingScrollView;
	if (textScroll) {
		textScroll.frame = NSMakeRect(20.0, 116.0, w - 40.0, 32.0);
		textScroll.borderType = NSBezelBorder;
	}
	keyPanelTextView.font = [NSFont systemFontOfSize:16.0 weight:NSFontWeightMedium];
	keyPanelTextView.alignment = NSTextAlignmentCenter;

	if (keyPanelPopUpButton) {
		keyPanelPopUpButton.frame = NSMakeRect(17.0, 76.0, 230.0, 26.0);
	}
	if (keyValueTextField) {
		keyValueTextField.frame = NSMakeRect(256.0, 79.0, 56.0, 20.0);
	}
	if (keyPanelSwitchActionCheck) {
		keyPanelSwitchActionCheck.frame = NSMakeRect(20.0, 48.0, w - 40.0, 18.0);
	}

	for (NSView *subview in content.subviews) {
		if (![subview isKindOfClass:NSButton.class]) continue;
		NSButton *btn = (NSButton *)subview;
		if (btn.action == @selector(keyPanelOk:)) {
			btn.frame = NSMakeRect(w - 96.0, 10.0, 82.0, 32.0);
		} else if (btn.action == @selector(keyPanelCancel:)) {
			btn.frame = NSMakeRect(w - 190.0, 10.0, 94.0, 32.0);
		}
	}

	if (!keyPanelDeleteButton) {
		keyPanelDeleteButton = [[NSButton buttonWithTitle:NSLocalizedString(@"Remove", @"")
												   target:self
												   action:@selector(keyPanelDelete:)] retain];
		keyPanelDeleteButton.bezelStyle = NSBezelStyleRounded;
		keyPanelDeleteButton.frame = NSMakeRect(14.0, 10.0, 82.0, 32.0);
		keyPanelDeleteButton.hidden = YES;
		[content addSubview:keyPanelDeleteButton];
	}
}

- (void)co_keyModeSegmentChanged:(NSSegmentedControl *)sender
{
	NSInteger index = sender.selectedSegment;
	if (index < 0 || index >= [keyModePopUpButton numberOfItems]) return;
	[keyModePopUpButton selectItemAtIndex:index];
	[self selectedKeyMode:keyModePopUpButton];
}

- (NSString *)co_displayTitleForKeyAction:(int)action value:(id)value
{
	NSString *valStr = value ? [NSString stringWithFormat:@"%@", value] : nil;
	switch (action) {
		case 0: return NSLocalizedString(@"NextPage", @"");
		case 1: return NSLocalizedString(@"PreviousPage", @"");
		case 2: return NSLocalizedString(@"HalfNextPage", @"");
		case 3: return NSLocalizedString(@"HalfPreviousPage", @"");
		case 4: return NSLocalizedString(@"Go to LastPage", @"");
		case 5: return NSLocalizedString(@"Go to FirstPage", @"");
		case 6: return NSLocalizedString(@"NextBookmark", @"");
		case 7: return NSLocalizedString(@"PreviousBookmark", @"");
		case 8: return NSLocalizedString(@"NextFolder(Archive)", @"");
		case 9: return NSLocalizedString(@"PreviousFolder(Archive)", @"");
		case 10: return NSLocalizedString(@"Add/RemoveBookmark", @"");
		case 11: return NSLocalizedString(@"SwitchSingle/Bind", @"");
		case 12: return NSLocalizedString(@"ShowNumber", @"");
		case 13: return valStr ? [NSString stringWithFormat:NSLocalizedString(@"Skip Forward %@", @""), valStr] : NSLocalizedString(@"Skip", @"");
		case 14: return valStr ? [NSString stringWithFormat:NSLocalizedString(@"Skip Backward %@", @""), valStr] : NSLocalizedString(@"BackSkip", @"");
		case 15: return NSLocalizedString(@"ViewOriginal(right)", @"");
		case 16: return NSLocalizedString(@"ViewOriginal(left)", @"");
		case 17: return NSLocalizedString(@"Slideshow", @"");
		case 18: return NSLocalizedString(@"Show Thumbnail", @"");
		case 19: return NSLocalizedString(@"ChangeReadMode", @"");
		case 20: return NSLocalizedString(@"ShowPageBar", @"");
		case 21: return NSLocalizedString(@"Go to Page", @"");
		case 22: return NSLocalizedString(@"Show in Finder(right)", @"");
		case 23: return NSLocalizedString(@"Show in Finder(left)", @"");
		case 24: return NSLocalizedString(@"PageUp", @"");
		case 25: return NSLocalizedString(@"PageDown", @"");
		case 26: return NSLocalizedString(@"PageUp + PrevPage", @"");
		case 27: return NSLocalizedString(@"PageDown + NextPage", @"");
		case 28: return NSLocalizedString(@"ScrollToTop", @"");
		case 29: return NSLocalizedString(@"ScrollToEnd", @"");
		case 30: return valStr ? [NSString stringWithFormat:@"%@ (%@)", NSLocalizedString(@"ScrollUp", @""), valStr] : NSLocalizedString(@"ScrollUp", @"");
		case 31: return valStr ? [NSString stringWithFormat:@"%@ (%@)", NSLocalizedString(@"ScrollDown", @""), valStr] : NSLocalizedString(@"ScrollDown", @"");
		case 32: return valStr ? [NSString stringWithFormat:@"%@ (%@)", NSLocalizedString(@"ScrollLeft", @""), valStr] : NSLocalizedString(@"ScrollLeft", @"");
		case 33: return valStr ? [NSString stringWithFormat:@"%@ (%@)", NSLocalizedString(@"ScrollRight", @""), valStr] : NSLocalizedString(@"ScrollRight", @"");
		case 34: return NSLocalizedString(@"ShowLoupe", @"");
		case 35: return NSLocalizedString(@"NextSubFolder(Archive)", @"");
		case 36: return NSLocalizedString(@"PreviousSubFolder(Archive)", @"");
		case 37: return valStr ? [NSString stringWithFormat:@"%@ (%@)", NSLocalizedString(@"LoupePower+", @""), valStr] : NSLocalizedString(@"LoupePower+", @"");
		case 38: return valStr ? [NSString stringWithFormat:@"%@ (%@)", NSLocalizedString(@"LoupePower-", @""), valStr] : NSLocalizedString(@"LoupePower-", @"");
		case 39: return valStr ? [NSString stringWithFormat:NSLocalizedString(@"Go to %@%%", @""), valStr] : NSLocalizedString(@"Go to %", @"");
		case 40: return NSLocalizedString(@"Rotate Right", @"");
		case 41: return NSLocalizedString(@"Rotate Left", @"");
		case 42: return NSLocalizedString(@"ChangeViewMode", @"");
		case 43: return NSLocalizedString(@"Move to Trash(right)", @"");
		case 44: return NSLocalizedString(@"Move to Trash(left)", @"");
		case 45: return NSLocalizedString(@"ChangeSortMode", @"");
		case 46: return NSLocalizedString(@"Close", @"");
		case 47: return NSLocalizedString(@"Shuffle", @"");
		case 48: return NSLocalizedString(@"Open the last page", @"");
		case 49: return NSLocalizedString(@"SwitchFullscreen", @"");
		case 50: return NSLocalizedString(@"MinimizeWindow", @"");
		case 51: return NSLocalizedString(@"EnlargeViewMode", @"");
		case 52: return NSLocalizedString(@"ReduceViewMode", @"");
		case COViewerRememberPosition: return NSLocalizedString(@"Remember This Position", @"");
		case COViewerSwitchback: return NSLocalizedString(@"Switchback", @"");
		case COViewerFirstFolder: return NSLocalizedString(@"First Folder", @"");
		case COViewerLastFolder: return NSLocalizedString(@"Last Folder", @"");
		case COViewerOpenSelectedItem: return NSLocalizedString(@"Open Selected Item", @"");
		case COViewerParentFolder: return NSLocalizedString(@"Enclosing Folder", @"");
		default: return NSLocalizedString(@"unknown", @"");
	}
}

- (NSString *)co_sectionTitleForKeyAction:(int)action isRemote:(BOOL)isRemote
{
	if (isRemote) return NSLocalizedString(@"Apple Remote", @"");
	switch (action) {
		case 0: case 1: case 2: case 3: case 4: case 5:
		case 13: case 14: case 21: case 35: case 36:
		case COViewerRememberPosition: case COViewerSwitchback:
			return NSLocalizedString(@"Navigation", @"");
		case COViewerOpenSelectedItem: case COViewerParentFolder:
		case 8: case 9: case COViewerFirstFolder: case COViewerLastFolder:
			return NSLocalizedString(@"Hierarchy & Books", @"");
		case 18: case 42: case 51: case 52: case 12: case 20: case 49:
			return NSLocalizedString(@"View", @"");
		case 40: case 41: case 15: case 16: case 34: case 37: case 38:
			return NSLocalizedString(@"Image", @"");
		case 19: case 11: case 45: case 47: case 17:
			return NSLocalizedString(@"Browse", @"");
		case 10: case 6: case 7:
			return NSLocalizedString(@"Bookmark", @"");
		case 24: case 25: case 26: case 27: case 28: case 29:
		case 30: case 31: case 32: case 33:
			return NSLocalizedString(@"Scroll", @"");
		case 39:
			return NSLocalizedString(@"Percentage Jumps", @"");
		default:
			return NSLocalizedString(@"File & Other", @"");
	}
}

- (void)co_rebuildKeyDisplayRows
{
	NSMutableArray *keyboardBindings = [NSMutableArray array];
	NSMutableArray *remoteBindings = [NSMutableArray array];
	for (NSDictionary *binding in currentKeyArray) {
		if ([binding[@"modifier"] intValue] == 100) [remoteBindings addObject:binding];
		else [keyboardBindings addObject:binding];
	}

	NSMutableArray<COKeyBindingRow *> *rows = [NSMutableArray array];
	void (^appendBindings)(NSArray *, BOOL) = ^(NSArray *list, BOOL isRemote) {
		NSString *currentSection = nil;
		COKeyBindingRow *currentRow = nil;
		NSMutableArray *currentGroup = nil;
		for (NSDictionary *binding in list) {
			int action = [binding[@"action"] intValue];
			id value = binding[@"value"];
			NSString *section = [self co_sectionTitleForKeyAction:action isRemote:isRemote];
			if (![section isEqualToString:currentSection]) {
				if (currentRow) {
					currentRow.bindings = currentGroup;
					currentRow = nil;
					currentGroup = nil;
				}
				COKeyBindingRow *header = [[[COKeyBindingRow alloc] init] autorelease];
				header.isSection = YES;
				header.title = section;
				[rows addObject:header];
				currentSection = section;
			}
			BOOL sameValue = (currentRow.value == value) || [currentRow.value isEqual:value];
			if (currentRow && currentRow.action == action && sameValue) {
				[currentGroup addObject:binding];
			} else {
				if (currentRow) currentRow.bindings = currentGroup;
				currentRow = [[[COKeyBindingRow alloc] init] autorelease];
				currentRow.action = action;
				currentRow.value = value;
				currentRow.title = [self co_displayTitleForKeyAction:action value:value];
				currentGroup = [NSMutableArray arrayWithObject:binding];
				[rows addObject:currentRow];
			}
		}
		if (currentRow) currentRow.bindings = currentGroup;
	};

	appendBindings(keyboardBindings, NO);
	appendBindings(remoteBindings, YES);

	[keyDisplayRows release];
	keyDisplayRows = [rows copy];
}

- (NSArray<COKeyBindingRow *> *)co_keyDisplayRows
{
	if (!keyDisplayRows) [self co_rebuildKeyDisplayRows];
	return keyDisplayRows;
}

- (void)co_reloadKeyBindingsTable
{
	[currentKeyArray sortUsingSelector:@selector(keyArrayCompare:)];
	[self co_rebuildKeyDisplayRows];
	if (keyModeSegmentedControl) {
		keyModeSegmentedControl.selectedSegment = MAX(0, [keyModePopUpButton indexOfSelectedItem]);
	}
	[inputTableView reloadData];
}

- (void)co_keyCapClicked:(COKeyCapButton *)sender
{
	NSDictionary *binding = sender.binding;
	if (!binding || ![currentKeyArray containsObject:binding]) return;
	self.bindingBeingEdited = binding;
	[lastInput release];
	lastInput = [[NSMutableDictionary dictionaryWithDictionary:binding] retain];
	int tag = [lastInput[@"action"] intValue];
	[self co_configureActionMenu:[keyPanelPopUpButton menu] action:@selector(keyPanelPopUpButtonAction:) tag:tag lastInput:lastInput valueTextField:keyValueTextField];
	keyPanelSwitchActionCheck.state = [lastInput[@"switchAction"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
	keyPanelPopUpButton.enabled = YES;
	keyPanelDeleteButton.hidden = NO;
	[keyPanelTextView setString:[lastInput co_displayKeyName]];
	[[NSApplication sharedApplication] beginSheet:keyConfigPanel
								   modalForWindow:preferences
									modalDelegate:self
								   didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:)
									  contextInfo:nil];
}

- (void)co_keyAddClicked:(COKeyAddButton *)sender
{
	self.bindingBeingEdited = nil;
	[lastInput release];
	lastInput = [[NSMutableDictionary alloc] initWithObjectsAndKeys:
		@(sender.actionTag), @"action",
		@"", @"keyname",
		@"", @"key",
		@0, @"modifier",
		nil];
	if (sender.actionValue) lastInput[@"value"] = sender.actionValue;
	[self co_configureActionMenu:[keyPanelPopUpButton menu] action:@selector(keyPanelPopUpButtonAction:) tag:sender.actionTag lastInput:lastInput valueTextField:keyValueTextField];
	keyPanelSwitchActionCheck.state = NSControlStateValueOff;
	keyPanelPopUpButton.enabled = YES;
	keyPanelDeleteButton.hidden = YES;
	[keyPanelTextView setString:@"Push any key..."];
	[[NSApplication sharedApplication] beginSheet:keyConfigPanel
								   modalForWindow:preferences
									modalDelegate:self
								   didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:)
									  contextInfo:nil];
}

- (IBAction)keyPanelDelete:(id)sender
{
	if (self.bindingBeingEdited) {
		[currentKeyArray removeObjectIdenticalTo:self.bindingBeingEdited];
		self.bindingBeingEdited = nil;
		[self co_reloadKeyBindingsTable];
	}
	if (lastInput) {
		[lastInput release];
		lastInput = nil;
	}
	[[NSApplication sharedApplication] endSheet:keyConfigPanel returnCode:DIALOG_OK];
}
#pragma mark Table Delegate:


- (BOOL)tableView:(NSTableView *)aTableView shouldSelectRow:(int)rowIndex
{
	return YES;
}
/*
- (void)tableView:(NSTableView *)aTableView willDisplayCell:(id)aCell forTableColumn:(NSTableColumn *)aTableColumn row:(int)rowIndex
{
	[aCell setDrawsBackground:YES];
	[aCell setBackgroundColor:[NSColor whiteColor]];
	
	if([[aTableColumn identifier] isEqualToString:@"action"]) {
		NSLog(@"%@",[aCell stringValue]);
		if (![[aCell stringValue] isEqualToString:@""]) {
			[aCell setBackgroundColor:[NSColor lightGrayColor]];
		}
	}
}
*/

#pragma mark tableDataSource
- (int)numberOfRowsInTableView:(NSTableView *)aTableView
{
	if (aTableView == inputTableView) {
		return (int)[currentKeyArray count];
	} else if (aTableView == mouseTableView) {
		return (int)[currentMouseArray count];
	}
	return 0;
}

- (id)tableView:(NSTableView *)aTableView
    objectValueForTableColumn:(NSTableColumn *)aTableColumn 
			row:(int)rowIndex
{
	if (aTableView == inputTableView) {
		if (rowIndex >= [currentKeyArray count]) {
			return @"error";
		}
		if([[aTableColumn identifier] isEqualToString:@"action"]) {
			NSString *string;
			int action = [[[currentKeyArray objectAtIndex:rowIndex] objectForKey:@"action"] intValue];
			if (rowIndex > 0) {
				if (action == [[[currentKeyArray objectAtIndex:rowIndex-1] objectForKey:@"action"] intValue]) {
					return @"";
				}
			}
			switch (action) {
				case 0: string = NSLocalizedString(@"NextPage", @""); break;
				case 1: string = NSLocalizedString(@"PreviousPage", @""); break;
				case 2: string = NSLocalizedString(@"HalfNextPage", @""); break;
				case 3: string = NSLocalizedString(@"HalfPreviousPage", @""); break;
				case 4: string = NSLocalizedString(@"Go to LastPage", @""); break;
				case 5: string = NSLocalizedString(@"Go to FirstPage", @""); break;
				case 6: string = NSLocalizedString(@"NextBookmark", @""); break;
				case 7: string = NSLocalizedString(@"PreviousBookmark", @""); break;
				case 8: string = NSLocalizedString(@"NextFolder(Archive)", @""); break;
				case 9: string = NSLocalizedString(@"PreviousFolder(Archive)", @""); break;
				case 10: string = NSLocalizedString(@"Add/RemoveBookmark", @""); break;
				case 11: string = NSLocalizedString(@"SwitchSingle/Bind", @""); break;
				case 12: string = NSLocalizedString(@"ShowNumber", @""); break;
				case 13: string = NSLocalizedString(@"Skip", @""); break;
				case 14: string = NSLocalizedString(@"BackSkip", @""); break;
				case 15: string = NSLocalizedString(@"ViewOriginal(right)", @""); break;
				case 16: string = NSLocalizedString(@"ViewOriginal(left)", @""); break;
				case 17: string = NSLocalizedString(@"Slideshow", @""); break;
				case 18: string = NSLocalizedString(@"Show Thumbnail", @""); break;
				case 19: string = NSLocalizedString(@"ChangeReadMode", @""); break;
				case 20: string = NSLocalizedString(@"ShowPageBar", @""); break;
				case 21: string = NSLocalizedString(@"Go to Page", @""); break;
				case 22: string = NSLocalizedString(@"Show in Finder(right)", @""); break;
				case 23: string = NSLocalizedString(@"Show in Finder(left)", @""); break;
				case 24: string = NSLocalizedString(@"PageUp", @""); break;
				case 25: string = NSLocalizedString(@"PageDown", @""); break;
				case 26: string = NSLocalizedString(@"PageUp + PrevPage", @""); break;
				case 27: string = NSLocalizedString(@"PageDown + NextPage", @""); break;
				case 28: string = NSLocalizedString(@"ScrollToTop", @""); break;
				case 29: string = NSLocalizedString(@"ScrollToEnd", @""); break;
				case 30: string = NSLocalizedString(@"ScrollUp", @""); break;
				case 31: string = NSLocalizedString(@"ScrollDown", @""); break;
				case 32: string = NSLocalizedString(@"ScrollLeft", @""); break;
				case 33: string = NSLocalizedString(@"ScrollRight", @""); break;
				case 34: string = NSLocalizedString(@"ShowLoupe", @""); break;
				case 35: string = NSLocalizedString(@"NextSubFolder(Archive)", @""); break;
				case 36: string = NSLocalizedString(@"PreviousSubFolder(Archive)", @""); break;
				case 37: string = NSLocalizedString(@"LoupePower+", @""); break;
				case 38: string = NSLocalizedString(@"LoupePower-", @""); break;
				case 39: string = NSLocalizedString(@"Go to %", @""); break;
				case 40: string = NSLocalizedString(@"Rotate Right", @""); break;
				case 41: string = NSLocalizedString(@"Rotate Left", @""); break;
				case 42: string = NSLocalizedString(@"ChangeViewMode", @""); break;
				case 43: string = NSLocalizedString(@"Move to Trash(right)", @""); break;
				case 44: string = NSLocalizedString(@"Move to Trash(left)", @""); break;
				case 45: string = NSLocalizedString(@"ChangeSortMode", @""); break;
				case 46: string = NSLocalizedString(@"Close", @""); break;
				case 47: string = NSLocalizedString(@"Shuffle", @""); break;
				case 48: string = NSLocalizedString(@"Open the last page", @""); break;
				case 49: string = NSLocalizedString(@"SwitchFullscreen", @""); break;
				case 50: string = NSLocalizedString(@"MinimizeWindow", @""); break;
				case 51: string = NSLocalizedString(@"EnlargeViewMode", @""); break;
				case 52: string = NSLocalizedString(@"ReduceViewMode", @""); break;
				case COViewerRememberPosition: string = NSLocalizedString(@"Remember This Position", @""); break;
				case COViewerSwitchback: string = NSLocalizedString(@"Switchback", @""); break;
				case COViewerFirstFolder: string = NSLocalizedString(@"First Folder", @""); break;
				case COViewerLastFolder: string = NSLocalizedString(@"Last Folder", @""); break;
				case COViewerOpenSelectedItem: string = NSLocalizedString(@"Open Selected Item", @""); break;
				case COViewerParentFolder: string = NSLocalizedString(@"Enclosing Folder", @""); break;
				default: string = NSLocalizedString(@"unknown", @""); break;
			}
			return string;
		} else if([[aTableColumn identifier] isEqualToString:@"keyname"]) {
			return [[currentKeyArray objectAtIndex:rowIndex] co_displayKeyName];
		} else if([[aTableColumn identifier] isEqualToString:@"value"]) {
			return [[currentKeyArray objectAtIndex:rowIndex] objectForKey:@"value"];
		} else if([[aTableColumn identifier] isEqualToString:@"switchAction"]) {
			if ([[[currentKeyArray objectAtIndex:rowIndex] objectForKey:@"switchAction"] boolValue] == YES) {
				return @"*";
			}
			return nil;
		}
	} else if (aTableView == mouseTableView) {
		if (rowIndex >= [currentMouseArray count]) {
			return @"error";
		}
		if([[aTableColumn identifier] isEqualToString:@"action"]) {
			NSString *string;
			int action = [[[currentMouseArray objectAtIndex:rowIndex] objectForKey:@"action"] intValue];
			if (rowIndex > 0) {
				if (action == [[[currentMouseArray objectAtIndex:rowIndex-1] objectForKey:@"action"] intValue]) {
					return @"";
				}
			}
			switch (action) {
				case 0: string = NSLocalizedString(@"Next/PrevPage**", @""); break;
				case 1: string = NSLocalizedString(@"HalfNext/PrevPage**", @""); break;
				case 2: string = NSLocalizedString(@"Last/TopPage**", @""); break;
				case 3: string = NSLocalizedString(@"Next/PrevBookmark**", @""); break;
				case 4: string = NSLocalizedString(@"Next/PrevFolder(Archive)**", @""); break;
				case 5: string = NSLocalizedString(@"Skip/BackSkip**", @""); break;
				case 6: string = NSLocalizedString(@"NextPage", @""); break;
				case 7: string = NSLocalizedString(@"PreviousPage", @""); break;
				case 8: string = NSLocalizedString(@"HalfNextPage", @""); break;
				case 9: string = NSLocalizedString(@"HalfPreviousPage", @""); break;
				case 10: string = NSLocalizedString(@"Go to LastPage", @""); break;
				case 11: string = NSLocalizedString(@"Go to FirstPage", @""); break;
				case 12: string = NSLocalizedString(@"NextBookmark", @""); break;
				case 13: string = NSLocalizedString(@"PreviousBookmark", @""); break;
				case 14: string = NSLocalizedString(@"NextFolder(Archive)", @""); break;
				case 15: string = NSLocalizedString(@"PreviousFolder(Archive)", @""); break;
				case 16: string = NSLocalizedString(@"Add/RemoveBookmark", @""); break;
				case 17: string = NSLocalizedString(@"SwitchSingle/Bind", @""); break;
				case 18: string = NSLocalizedString(@"ShowNumber", @""); break;
				case 19: string = NSLocalizedString(@"Skip", @""); break;
				case 20: string = NSLocalizedString(@"BackSkip", @""); break;
				case 21: string = NSLocalizedString(@"ViewOriginal(right)", @""); break;
				case 22: string = NSLocalizedString(@"ViewOriginal(left)", @""); break;
				case 23: string = NSLocalizedString(@"Slideshow", @""); break;
				case 24: string = NSLocalizedString(@"Show Thumbnail", @""); break;
				case 25: string = NSLocalizedString(@"ChangeReadMode", @""); break;
				case 26: string = NSLocalizedString(@"ShowPageBar", @""); break;
				case 27: string = NSLocalizedString(@"ViewOriginal(L/R)**", @""); break;
				case 28: string = NSLocalizedString(@"Show in Finder(left)", @""); break;
				case 29: string = NSLocalizedString(@"Show in Finder(right)", @""); break;
				case 30: string = NSLocalizedString(@"Show in Finder(L/R)**", @""); break;
				case 31: string = NSLocalizedString(@"PageUp", @""); break;
				case 32: string = NSLocalizedString(@"PageDown", @""); break;
				case 33: string = NSLocalizedString(@"PageUp + PrevPage", @""); break;
				case 34: string = NSLocalizedString(@"PageDown + NextPage", @""); break;
				case 35: string = NSLocalizedString(@"ScrollToTop", @""); break;
				case 36: string = NSLocalizedString(@"ScrollToEnd", @""); break;
				case 37: string = NSLocalizedString(@"ScrollUp", @""); break;
				case 38: string = NSLocalizedString(@"ScrollDown", @""); break;
				case 39: string = NSLocalizedString(@"ScrollLeft", @""); break;
				case 40: string = NSLocalizedString(@"ScrollRight", @""); break;
				case 41: string = NSLocalizedString(@"DragScroll", @""); break;
				case 42: string = NSLocalizedString(@"PageUp/Down + Prev/NextPage**", @""); break;
				case 43: string = NSLocalizedString(@"ShowLoupe", @""); break;
				case 44: string = NSLocalizedString(@"NextSubFolder(Archive)", @""); break;
				case 45: string = NSLocalizedString(@"PreviousSubFolder(Archive)", @""); break;
				case 46: string = NSLocalizedString(@"Next/PrevSubFolder(Archive)**", @""); break;
				case 47: string = NSLocalizedString(@"LoupePower+", @""); break;
				case 48: string = NSLocalizedString(@"LoupePower-", @""); break;
				case 49: string = NSLocalizedString(@"Rotate Right", @""); break;
				case 50: string = NSLocalizedString(@"Rotate Left", @""); break;
				case 51: string = NSLocalizedString(@"ChangeViewMode", @""); break;
				case 52: string = NSLocalizedString(@"Move to Trash(right)", @""); break;
				case 53: string = NSLocalizedString(@"Move to Trash(left)", @""); break;
				case 54: string = NSLocalizedString(@"Move to Trash(L/R)**", @""); break;
				case 55: string = NSLocalizedString(@"Rotate(L/R)**", @""); break;
				case 56: string = NSLocalizedString(@"ChangeSortMode", @""); break;
				case 57: string = NSLocalizedString(@"Close", @""); break;
				case 58: string = NSLocalizedString(@"Shuffle", @""); break;
				case 59: string = NSLocalizedString(@"ContextualMenu", @""); break;
				case 60: string = NSLocalizedString(@"Open the last page", @""); break;
				case 61: string = NSLocalizedString(@"SwitchFullscreen", @""); break;
				case 62: string = NSLocalizedString(@"MinimizeWindow", @""); break;
				case 63: string = NSLocalizedString(@"EnlargeViewMode", @""); break;
				case 64: string = NSLocalizedString(@"ReduceViewMode", @""); break;
				case COMouseRememberPosition: string = NSLocalizedString(@"Remember This Position", @""); break;
				case COMouseSwitchback: string = NSLocalizedString(@"Switchback", @""); break;
				case COMouseFirstFolder: string = NSLocalizedString(@"First Folder", @""); break;
				case COMouseLastFolder: string = NSLocalizedString(@"Last Folder", @""); break;
				case COMouseOpenSelectedItem: string = NSLocalizedString(@"Open Selected Item", @""); break;
				case COMouseParentFolder: string = NSLocalizedString(@"Enclosing Folder", @""); break;
				default: string = NSLocalizedString(@"unknown", @""); break;
			}
			return string;
		} else if([[aTableColumn identifier] isEqualToString:@"button"]) {
			NSString *mouseName = [[currentMouseArray objectAtIndex:rowIndex] objectForKey:@"button"];
			if ([mouseName intValue]>=1000) {
				switch ([mouseName intValue]) {
					case 1000:
						mouseName = @"swipe right";
						break;
					case 2000:
						mouseName = @"swipe left";
						break;
					case 3000:
						mouseName = @"swipe up";
						break;
					case 4000:
						mouseName = @"swipe down";
						break;
					case 5000:
						mouseName = @"pinch in";
						break;
					case 6000:
						mouseName = @"pinch out";
						break;
					case 7000:
						mouseName = @"rotate right";
						break;
					case 8000:
						mouseName = @"rotate left";
						break;
					default:
						break;
				}
			} else {
				mouseName = [NSString stringWithFormat:@"button%@",mouseName];
			}
			
			int temp = [[[currentMouseArray objectAtIndex:rowIndex] objectForKey:@"modifier"] intValue];
			if (temp >= 500) {
				mouseName = [NSString stringWithFormat:@"%@ drag down",mouseName];
				temp -= 500;
			} else if (temp >= 400) {
				mouseName = [NSString stringWithFormat:@"%@ drag up",mouseName];
				temp -= 400;
			} else if (temp >= 300) {
				mouseName = [NSString stringWithFormat:@"%@ drag right",mouseName];
				temp -= 300;
			} else if (temp >= 200) {
				mouseName = [NSString stringWithFormat:@"%@ drag left",mouseName];
				temp -= 200;
			} else if (temp >= 100) {
				mouseName = [NSString stringWithFormat:@"%@ drag",mouseName];
				temp -= 100;
			}
			
			switch (temp) {
				case 0: mouseName = [NSString stringWithFormat:@"%@",mouseName];
					break;
				case 1: mouseName = [NSString stringWithFormat:@"shift+%@",mouseName];
					break;
				case 2: mouseName = [NSString stringWithFormat:@"option+%@",mouseName];
					break;
				case 4: mouseName = [NSString stringWithFormat:@"control+%@",mouseName];
					break;
				case 3: mouseName = [NSString stringWithFormat:@"shift+option+%@",mouseName];
					break;
				case 5: mouseName = [NSString stringWithFormat:@"shift+control+%@",mouseName];
					break;
				case 6: mouseName = [NSString stringWithFormat:@"option+control+%@",mouseName];
					break;
				case 7: mouseName = [NSString stringWithFormat:@"shift+option+control+%@",mouseName];
					break;	
				default:break;				
			}
			return mouseName;
		} else if([[aTableColumn identifier] isEqualToString:@"value"]) {
			return [[currentMouseArray objectAtIndex:rowIndex] objectForKey:@"value"];
		} else if([[aTableColumn identifier] isEqualToString:@"switchAction"]) {
			if ([[[currentMouseArray objectAtIndex:rowIndex] objectForKey:@"switchAction"] boolValue] == YES) {
				return @"*";
			}
			return nil;
		}
	}
	return nil;
}

- (void)tableView:(NSTableView *)aTableView 
   setObjectValue:(id)anObject 
   forTableColumn:(NSTableColumn *)aTableColumn 
			  row:(int)rowIndex
{
}


#pragma mark preferences
// Shared by -preferences' DIALOG_CANCEL, DIALOG_OK, and NSRunAbortedResponse branches, which
// each released and nil'd out this same set of key/mouse binding arrays identically.
- (void)co_releaseInputArrays
{
	[keyArray release];
	keyArray = nil;
	[keyArrayMode2 release];
	keyArrayMode2 = nil;
	[keyArrayMode3 release];
	keyArrayMode3 = nil;
	[mouseArray release];
	mouseArray = nil;
	[mouseArrayMode2 release];
	mouseArrayMode2 = nil;
	[mouseArrayMode3 release];
	mouseArrayMode3 = nil;
	currentKeyArray = nil;
	currentMouseArray = nil;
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

- (void)co_loadInputSettings
{
	keyArray = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArray"]];
	keyArrayMode2 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArrayMode2"]];
	keyArrayMode3 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArrayMode3"]];
	mouseArray = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArray"]];
	mouseArrayMode2 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArrayMode2"]];
	mouseArrayMode3 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArrayMode3"]];
	switch ([keyModePopUpButton indexOfSelectedItem]) {
		case 0:
			currentKeyArray = keyArray;
			break;
		case 1:
			currentKeyArray = keyArrayMode2;
			break;
		case 2:
			currentKeyArray = keyArrayMode3;
			break;
		default:break;
	}
	switch ([mouseModePopUpButton indexOfSelectedItem]) {
		case 0:
			currentMouseArray = mouseArray;
			break;
		case 1:
			currentMouseArray = mouseArrayMode2;
			break;
		case 2:
			currentMouseArray = mouseArrayMode3;
			break;
		default:break;

	}
	[currentKeyArray sortUsingSelector:@selector(keyArrayCompare:)];
	[currentMouseArray sortUsingSelector:@selector(mouseArrayCompare:)];

	if (!keyTableAdapter) {
		keyTableAdapter = [[COKeyBindingsTableAdapter alloc] init];
		keyTableAdapter.owner = self;
	}
	[inputTableView setDataSource:keyTableAdapter];
	[inputTableView setDelegate:keyTableAdapter];
	[self co_reloadKeyBindingsTable];

	[mouseTableView setDataSource:(id)self];
	[mouseTableView setDelegate:(id)self];
	[mouseTableView reloadData];
}

- (void)co_saveInputSettings
{
	[defaults setObject:keyArray forKey:@"KeyArray"];
	[defaults setObject:keyArrayMode2 forKey:@"KeyArrayMode2"];
	[defaults setObject:keyArrayMode3 forKey:@"KeyArrayMode3"];
	[defaults setObject:mouseArray forKey:@"MouseArray"];
	[defaults setObject:mouseArrayMode2 forKey:@"MouseArrayMode2"];
	[defaults setObject:mouseArrayMode3 forKey:@"MouseArrayMode3"];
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
	[preferences orderOut:self];
	
	if(result == DIALOG_CANCEL) {
		[self co_releaseInputArrays];
        return;
    } else if(result == DIALOG_OK) {
		[self co_saveGeneralSettings];

		[self co_saveInputSettings];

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
		
		
		
		[self co_releaseInputArrays];
		
		
		if ([window isVisible]) {
			[[NSApp keyWindow] makeKeyAndOrderFront:self];
		}
		[controller setPreferences];
		return;
    } else if(result == NSRunAbortedResponse) {
		[self co_releaseInputArrays];
		[[NSApp keyWindow] makeKeyAndOrderFront:self];
		return;
    }
}

- (IBAction)sheetOk:(id)sender
{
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

- (BOOL)validateMenuItem:(NSMenuItem *)anItem
{
	if ([inputTabView indexOfTabViewItem:[inputTabView selectedTabViewItem]] == 0) {
		if ([keyModePopUpButton indexOfSelectedItem] == 0) {
			if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollToTop", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollToEnd", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageUp", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageDown", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageUp + PrevPage", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageDown + NextPage", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollUp", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollDown", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollLeft", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollRight", @"")] == YES) {
				return NO;
			}
		} else if ([keyModePopUpButton indexOfSelectedItem] == 1) {
			if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollLeft", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollRight", @"")] == YES) {
				return NO;
			}
		}
		return YES;
	} else {
		if ([mouseModePopUpButton indexOfSelectedItem] == 0) {
			if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollToTop", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollToEnd", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageUp", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageDown", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageUp + PrevPage", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageDown + NextPage", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollUp", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollDown", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollLeft", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollRight", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"PageUp/Down + Prev/NextPage", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"DragScroll", @"")] == YES) {
				return NO;
			}
		} else if ([mouseModePopUpButton indexOfSelectedItem] == 1) {
			if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollLeft", @"")] == YES) {
				return NO;
			} else if ([[anItem title] isEqualToString:NSLocalizedString(@"ScrollRight", @"")] == YES) {
				return NO;
			}
		}
		if ([mouseModePopUpButton indexOfSelectedItem] != 0) {
			if ([mousePanelClickPopUpButton indexOfSelectedItem] != 1) {
				if ([[anItem title] isEqualToString:NSLocalizedString(@"DragScroll", @"")] == YES) {
					return NO;
				}
			}
		}
		return YES;
	}
}

- (IBAction)selectedKeyMode:(id)sender
{
	switch ([sender indexOfSelectedItem]) {
		case 0:
			currentKeyArray = keyArray;
			break;
		case 1:
			currentKeyArray = keyArrayMode2;
			break;
		case 2:
			currentKeyArray = keyArrayMode3;
			break;
		default:break;
	}
	
	[self co_reloadKeyBindingsTable];
}

- (IBAction)selectedMouseMode:(id)sender
{
	
	switch ([sender indexOfSelectedItem]) {
		case 0:
			currentMouseArray = mouseArray;
			break;
		case 1:
			currentMouseArray = mouseArrayMode2;
			break;
		case 2:
			currentMouseArray = mouseArrayMode3;
			break;
		default:break;
	}
	[currentMouseArray sortUsingSelector:@selector(mouseArrayCompare:)];
	[mouseTableView reloadData];
}



- (IBAction)dummyAction:(id)sender
{
	if (sender == mousePanelButtonPopUpButton) {
		if ([mousePanelButtonPopUpButton selectedTag]>=1000) {
			[mousePanelClickPopUpButton setEnabled:NO];
		} else {
			[mousePanelClickPopUpButton setEnabled:YES];
		}
	}
	[[mousePanelActionPopUpButton menu] update];
	[[mousePanelButtonPopUpButton menu] update];
	[[mousePanelClickPopUpButton menu] update];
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
- (BOOL)commitInputToBindings:(NSMutableArray *)bindings
{
	if (!self.bindingBeingEdited) {
		[bindings addObject:lastInput];
	} else {
		NSUInteger index = [bindings indexOfObjectIdenticalTo:self.bindingBeingEdited];
		if (index == NSNotFound) {
			NSBeep();
			return NO;
		}
		[bindings replaceObjectAtIndex:index withObject:lastInput];
		self.bindingBeingEdited = nil;
	}
	return YES;
}

#pragma mark mouseConfig
- (IBAction)mouseConfig:(id)sender
{
	self.bindingBeingEdited = nil;
	NSArray *menuArray = [[mousePanelActionPopUpButton menu] itemArray];
	NSArray *subMenuArray;
	int i,ii;
	for (i=0;i<[menuArray count];i++) {
		if ([[menuArray objectAtIndex:i] hasSubmenu]) {
			subMenuArray = [[[menuArray objectAtIndex:i] submenu] itemArray];
			for (ii=0;ii<[subMenuArray count];ii++) {
				[[subMenuArray objectAtIndex:ii] setTarget:self];
				[[subMenuArray objectAtIndex:ii] setAction:@selector(mousePanelActionPopUpButtonAction:)];
			}
		} else {
			[[menuArray objectAtIndex:i] setTarget:self];
			[[menuArray objectAtIndex:i] setAction:@selector(mousePanelActionPopUpButtonAction:)];
		}
	}
	
	[mousePanelActionPopUpButton setTitle:@"Action"];
	[mousePanelClickPopUpButton selectItemAtIndex:0];
	[mousePanelButtonPopUpButton selectItemAtIndex:0];
	[mousePanelSwitchActionCheck setEnabled:NO];
	[mouseValueTextField setEnabled:NO];
	lastInput = nil;
	[[NSApplication sharedApplication] beginSheet:mouseConfigPanel 
								   modalForWindow:preferences 
									modalDelegate:self 
								   didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:) 
									  contextInfo:nil];
}


- (IBAction)mouseConfigDelete:(id)sender
{
	if ([mouseTableView selectedRow] >= 0) {
		[currentMouseArray removeObjectAtIndex:[mouseTableView selectedRow]];
		[currentMouseArray sortUsingSelector:@selector(mouseArrayCompare:)];
		[mouseTableView reloadData];
	} else {
		NSBeep();
	}
}

- (IBAction)mousePanelOk:(id)sender
{
	if (!lastInput) {
		NSBeep();
		return;
	}
	
	NSMutableDictionary *mouse = lastInput;
	int action = [[lastInput objectForKey:@"action"] intValue];
	if (action < 0) {
		NSBeep();
		return;
	}
	switch (action) {
		case 5: case 19: case 20: case 37: case 38: case 39: case 40:
			[mouse setObject:[NSNumber numberWithInt:[[mouseValueTextField stringValue] intValue]] forKey:@"value"];
			break;
		case 47: case 48:
			[mouse setObject:[NSNumber numberWithFloat:[[mouseValueTextField stringValue] floatValue]] forKey:@"value"];
			break;
		default:
			break;
			
	}
	
	[mouse setObject:[NSNumber numberWithInt:(int)[mousePanelButtonPopUpButton selectedTag]] forKey:@"button"];
	int cMod = 0;
	if ([mousePanelShiftCheck state] == NSControlStateValueOn) {
		cMod += 1;
	}
	if ([mousePanelOptionCheck state] == NSControlStateValueOn) {
		cMod += 2;
	}
	if ([mousePanelControlCheck state] == NSControlStateValueOn) {
		cMod += 4;
	}
	if ([mousePanelClickPopUpButton isEnabled]) {
		switch ([mousePanelClickPopUpButton indexOfSelectedItem]) {
			case 1:
				cMod += 100;
				break;
			case 2:
				cMod += 200;
				break;
			case 3:
				cMod += 300;
				break;
			case 4:
				cMod += 400;
				break;
			case 5:
				cMod += 500;
				break;
			case 6:
				cMod += 600;
				break;
			case 7:
				cMod += 700;
				break;
			case 8:
				cMod += 800;
				break;
			case 9:
				cMod += 900;
				break;
			case 10:
				cMod += 1000;
				break;
			default:break;
		}
	}
	[mouse setObject:[NSNumber numberWithInt:cMod] forKey:@"modifier"];
	
	if ([mousePanelSwitchActionCheck isEnabled] && [mousePanelSwitchActionCheck state] == NSControlStateValueOn) {
		[mouse setObject:[NSNumber numberWithBool:YES] forKey:@"switchAction"];
	} else {
		[mouse removeObjectForKey:@"switchAction"];
	}
	
	if (![self commitInputToBindings:currentMouseArray]) return;
	[currentMouseArray sortUsingSelector:@selector(mouseArrayCompare:)];
	[mouseTableView reloadData];
    [mouseTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:[currentMouseArray indexOfObject:mouse]] byExtendingSelection:NO];
	[mouseTableView scrollRowToVisible:[currentMouseArray indexOfObject:mouse]];
	[[NSApplication sharedApplication] endSheet:mouseConfigPanel returnCode:DIALOG_OK];
	[lastInput release];
	lastInput = nil;
}

- (IBAction)mousePanelCancel:(id)sender
{
	self.bindingBeingEdited = nil;
	if (lastInput) {
		[lastInput release];
		lastInput = nil;
	}
	[[NSApplication sharedApplication] endSheet:mouseConfigPanel returnCode:DIALOG_CANCEL];
}

- (IBAction)mousePanelActionPopUpButtonAction:(id)sender
{
	NSNumberFormatter *fo = [mouseValueTextField formatter];
	switch ([sender tag]) {
		case 5: case 19: case 20:
			[fo setFormat:@"0;0;(0)"];
			[mouseValueTextField setEnabled:YES];
			[mouseValueTextField setStringValue:[NSString stringWithFormat:@"%i", 10]];
			break;
		case 37: case 38: case 39: case 40:
			[fo setFormat:@"0;0;(0)"];
			[mouseValueTextField setEnabled:YES];
			[mouseValueTextField setStringValue:[NSString stringWithFormat:@"%i", 20]];
			break;
		case 47: case 48:
			[fo setFormat:@"0.00;0.00;(0.00)"];
			//[fo setFormat:@"$#,###.00;0.00;($#,##0.00)"];
			[mouseValueTextField setEnabled:YES];
			[mouseValueTextField setStringValue:[NSString stringWithFormat:@"%f", 1.0]];
			break;
		default:
			[fo setFormat:@"0;0;(0)"];
			[mouseValueTextField setEnabled:NO];
			break;
	}
	switch ([sender tag]) {
		case 6: case 7:
		case 8: case 9:
		case 10: case 11:
		case 12: case 13:
		case 14: case 15:
		case 19: case 20:
		case 33: case 34:
		case 44: case 45:
			[mousePanelSwitchActionCheck setEnabled:YES];
			break;
		default:
			[mousePanelSwitchActionCheck setEnabled:NO];
			break;
	}
	
	[mousePanelActionPopUpButton setTitle:[sender title]];
	
	if (lastInput) {
		[lastInput setObject:[NSNumber numberWithInt:(int)[sender tag]] forKey:@"action"];
	} else {
		lastInput = [[NSMutableDictionary alloc] initWithObjectsAndKeys:
			[NSNumber numberWithInt:(int)[sender tag]],@"action",
			nil];
	}
}



// Shared by -mouseReset:/-keyReset:, which differ only in which mode popup they read and in
// which of two already-localized message/title string pairs they use. The message/title
// NSLocalizedString calls stay in each caller (rather than being merged into one templated
// string here) since ja.lproj has separate translations keyed on the exact original English
// strings; templating them would silently fall back to English for existing translations.
- (NSString*)co_modeLabelForResetModeIndex:(int)mode
{
	switch (mode) {
		case 0: return NSLocalizedString(@"Fit to Screen",@"");
		case 1: return NSLocalizedString(@"Fit to Screen Width",@"");
		case 2: return NSLocalizedString(@"No Scale",@"");
		default: return nil;
	}
}

- (void)co_showResetConfirmationWithTitle:(NSString*)title message:(NSString*)message context:(NSString*)context
{
	NSBeginAlertSheet(title,
					  NSLocalizedString(@"OK",@""),
					  NSLocalizedString(@"Cancel",@""),
					  nil,
					  preferences,
					  self,
					  @selector(runAlertSheetDidEnd:returnCode:contextInfo:),
					  nil,
					  context,
                      @"%@", message);
}

- (IBAction)mouseReset:(id)sender
{
	int mode = (int)[mouseModePopUpButton indexOfSelectedItem];
	NSString *modeLabel = [self co_modeLabelForResetModeIndex:mode];
	if (!modeLabel) {
		NSBeep();
		return;
	}
	NSString *message = [NSString stringWithFormat:NSLocalizedString(@"Are you sure you want to reset the %@ mode mouse setting?",@""), modeLabel];
	NSString *title = [NSString stringWithFormat:NSLocalizedString(@"Reset mouse setting",@"")];
	[self co_showResetConfirmationWithTitle:title message:message context:@"mouse"];
}

#pragma mark keyConfig

- (BOOL)inKeyEdit
{
	if ([keyConfigPanel isKeyWindow] && [[keyPanelTextView backgroundColor] isEqualTo:[NSColor lightGrayColor]]) {
		return YES;
	}
	return NO;
}
- (void)setKeyCharacters:(NSString*)characters
{
    unichar character = [characters characterAtIndex: 0];
	NSString *keyName;
	switch(character) {
		case kRemoteButtonPlus:
			keyName = @"AppleRemote Volume up";			
			break;
		case kRemoteButtonMinus:
			keyName = @"AppleRemote Volume down";
			break;			
		case kRemoteButtonMenu:
			keyName = @"AppleRemote Menu";
			break;			
		case kRemoteButtonPlay:
			keyName = @"AppleRemote Play";
			break;			
		case kRemoteButtonRight:	
			keyName = @"AppleRemote Right";
			break;			
		case kRemoteButtonLeft:
			keyName = @"AppleRemote Left";
			break;			
		case kRemoteButtonRight_Hold:
			//keyName = @"AppleRemote Right holding";	
			keyName = @"AppleRemote Right";
			break;	
		case kRemoteButtonLeft_Hold:
			//keyName = @"AppleRemote Left holding";	
			keyName = @"AppleRemote Left";	
			break;			
		case kRemoteButtonPlus_Hold:
			//keyName = @"AppleRemote Volume up holding";	
			keyName = @"AppleRemote Volume up";	
			break;				
		case kRemoteButtonMinus_Hold:			
			//keyName = @"AppleRemote Volume down holding";
			keyName = @"AppleRemote Volume down";	
			break;				
		case kRemoteButtonPlay_Hold:
			//keyName = @"AppleRemote Play (sleep mode)";
			keyName = @"AppleRemote Play";
			break;			
		case kRemoteButtonMenu_Hold:
			//keyName = @"AppleRemote Menu (long)";
			keyName = @"AppleRemote Menu";
			break;
		case kRemoteControl_Switched:
			keyName = @"AppleRemote Remote Control Switched";
			break;
		default:
			keyName = [NSString stringWithFormat:@"AppleRemote button%@",characters];
			break;
	}
	
	unsigned int cMod = 100;
	
	if (lastInput) {
		[lastInput setObject:keyName forKey:@"keyname"];
		[lastInput setObject:characters forKey:@"key"];
		[lastInput setObject:[NSNumber numberWithInt:cMod] forKey:@"modifier"];
	} else {
		lastInput = [[NSMutableDictionary alloc] initWithObjectsAndKeys:
			[NSNumber numberWithInt:-1],@"action",
			keyName,@"keyname",
			characters,@"key",
			[NSNumber numberWithInt:cMod],@"modifier",
			nil];
	}
	[keyPanelTextView setString:keyName];
	
	[keyPanelPopUpButton setEnabled:YES];
}

- (IBAction)keyConfig:(id)sender
{		
	self.bindingBeingEdited = nil;
	NSArray *menuArray = [[keyPanelPopUpButton menu] itemArray];
	NSArray *subMenuArray;
	int i,ii;
	for (i=0;i<[menuArray count];i++) {
		if ([[menuArray objectAtIndex:i] hasSubmenu]) {
			subMenuArray = [[[menuArray objectAtIndex:i] submenu] itemArray];
			for (ii=0;ii<[subMenuArray count];ii++) {
				[[subMenuArray objectAtIndex:ii] setTarget:self];
				[[subMenuArray objectAtIndex:ii] setAction:@selector(keyPanelPopUpButtonAction:)];
			}
		} else {
			[[menuArray objectAtIndex:i] setTarget:self];
			[[menuArray objectAtIndex:i] setAction:@selector(keyPanelPopUpButtonAction:)];
		}
	}
	
	[keyPanelPopUpButton setTitle:@"Action"];
	[keyValueTextField setEnabled:NO];
	[keyValueTextField setHidden:YES];
	[keyPanelPopUpButton setEnabled:NO];
	[keyPanelSwitchActionCheck setEnabled:NO];
	[keyPanelSwitchActionCheck setHidden:YES];
	keyPanelDeleteButton.hidden = YES;
	lastInput = nil;
	[keyPanelTextView setString:@"Push any key..."];
	[[NSApplication sharedApplication] beginSheet:keyConfigPanel 
								   modalForWindow:preferences 
									modalDelegate:self 
								   didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:) 
									  contextInfo:nil];
}




- (void)keyConfigAction:(id)sender
{
	NSString *keyName;
	NSString *characters = [sender charactersIgnoringModifiers];
	if (!characters.length) return;
	unichar character = [characters characterAtIndex:0];
	if (character == NSLeftArrowFunctionKey) {
		keyName = @"left arrow";
	} else if (character == NSRightArrowFunctionKey) {
		keyName = @"right arrow";
	} else if (character == NSUpArrowFunctionKey) {
		keyName = @"up arrow";
	} else if (character == NSDownArrowFunctionKey) {
		keyName = @"down arrow";
	} else if (character == NSPageUpFunctionKey) {
		keyName = @"page up";
	} else if (character == NSPageDownFunctionKey) {
		keyName = @"page down";
	} else if (character == NSHomeFunctionKey) {
		keyName = @"home";
	} else if (character == NSEndFunctionKey) {
		keyName = @"end";
	} else if (character == NSTabCharacter || character == NSBackTabCharacter) {
		keyName = @"tab";
	} else if (character == NSDeleteFunctionKey) {
		keyName = @"Fwd Delete";
	} else if (character == NSDeleteCharacter || character == NSBackspaceCharacter) {
		characters = @"\177";
		keyName = @"delete";
	} else if (character == NSHomeFunctionKey) {
		keyName = @"home";
	} else if (character == NSClearLineFunctionKey) {
		keyName = @"clear";
	} else if (character == NSHelpFunctionKey) {
		keyName = @"help";
	} else if (character == NSEnterCharacter) {
		keyName = @"enter";
	} else if (character == 0x20){
		keyName = @"space";
	} else if (character == NSCarriageReturnCharacter){
		keyName = @"return";
	} else if (character == NSF1FunctionKey) {
		keyName = @"F1";
	} else if (character == NSF2FunctionKey) {
		keyName = @"F2";
	} else if (character == NSF3FunctionKey) {
		keyName = @"F3";
	} else if (character == NSF4FunctionKey) {
		keyName = @"F4";
	} else if (character == NSF5FunctionKey) {
		keyName = @"F5";
	} else if (character == NSF6FunctionKey) {
		keyName = @"F6";
	} else if (character == NSF7FunctionKey) {
		keyName = @"F7";
	} else if (character == NSF8FunctionKey) {
		keyName = @"F8";
	} else if (character == NSF9FunctionKey) {
		keyName = @"F9";
	} else if (character == NSF10FunctionKey) {
		keyName = @"F10";
	} else if (character == NSF11FunctionKey) {
		keyName = @"F11";
	} else if (character == NSF12FunctionKey) {
		keyName = @"F12";
	} else if (character == NSF13FunctionKey) {
		keyName = @"F13";
	} else if (character == NSF14FunctionKey) {
		keyName = @"F14";
	} else if (character == NSF15FunctionKey) {
		keyName = @"F15";
	} else if (character == NSF16FunctionKey) {
		keyName = @"F16";
	} else if (character == 0x1B) {
		[self keyPanelCancel:self];
		return;
	} else {
		keyName = characters;
	}
	
	
	NSMutableString *tempKeyName = [NSMutableString string]; 
	unsigned int cMod = COKeyModifierMaskForEvent(sender, character, YES);
	if (cMod & COKeyModifierShift) {
		[tempKeyName appendString:@"shift+"];
	}
	if (cMod & COKeyModifierOption) {
		[tempKeyName appendString:@"option+"];
	}
	if (cMod & COKeyModifierControl) {
		[tempKeyName appendString:@"control+"];
	}
	if (cMod & COKeyModifierCommand) {
		[tempKeyName appendString:@"command+"];
	}
	if (cMod & COKeyModifierNumeric) {
		[tempKeyName appendString:@"num "];
	}
	keyName = [NSString stringWithFormat:@"%@%@",tempKeyName,keyName];
	
	if (lastInput) {
		[lastInput setObject:keyName forKey:@"keyname"];
		[lastInput setObject:characters forKey:@"key"];
		[lastInput setObject:[NSNumber numberWithInt:cMod] forKey:@"modifier"];
	} else {
		lastInput = [[NSMutableDictionary alloc] initWithObjectsAndKeys:
			[NSNumber numberWithInt:-1],@"action",
			keyName,@"keyname",
			characters,@"key",
			[NSNumber numberWithInt:cMod],@"modifier",
			nil];
	}
	[keyPanelTextView setString:[lastInput co_displayKeyName]];
	
	
	[keyPanelPopUpButton setEnabled:YES];
}

- (IBAction)keyPanelOk:(id)sender
{
	if (!lastInput || ![[lastInput objectForKey:@"key"] length]) {
		NSBeep();
		return;
	}
	int action = [[lastInput objectForKey:@"action"] intValue];
	if (action < 0) {
		NSBeep();
		return;
	}
	switch (action) {
		case 13: case 14: case 30: case 31: case 32: case 33: case 39:
			[lastInput setObject:[NSNumber numberWithInt:[[keyValueTextField stringValue] intValue]] forKey:@"value"];
			break;
		case 37: case 38:
			[lastInput setObject:[NSNumber numberWithFloat:[[keyValueTextField stringValue] floatValue]] forKey:@"value"];
			break;
		default:
			break;
			
	}
	if ([keyPanelSwitchActionCheck isEnabled] && [keyPanelSwitchActionCheck state] == NSControlStateValueOn) {
		[lastInput setObject:[NSNumber numberWithBool:YES] forKey:@"switchAction"];
	} else {
		[lastInput removeObjectForKey:@"switchAction"];
	}
	
	if (![self commitInputToBindings:currentKeyArray]) return;
	[self co_reloadKeyBindingsTable];
	for (NSUInteger idx = 0; idx < keyDisplayRows.count; idx++) {
		COKeyBindingRow *row = keyDisplayRows[idx];
		if (!row.isSection && [row.bindings containsObject:lastInput]) {
			[inputTableView scrollRowToVisible:(NSInteger)idx];
			break;
		}
	}
	[[NSApplication sharedApplication] endSheet:keyConfigPanel returnCode:DIALOG_OK];
	[lastInput release];
	lastInput = nil;
}

- (IBAction)keyPanelCancel:(id)sender
{
	self.bindingBeingEdited = nil;
	if (lastInput) {
		[lastInput release];
		lastInput = nil;
	}
	[[NSApplication sharedApplication] endSheet:keyConfigPanel returnCode:DIALOG_CANCEL];
}

- (IBAction)keyConfigDelete:(id)sender
{
	if ([inputTableView selectedRow] >= 0) {
		[currentKeyArray removeObjectAtIndex:[inputTableView selectedRow]];
		[currentKeyArray sortUsingSelector:@selector(keyArrayCompare:)];
		[inputTableView reloadData];
	} else {
		NSBeep();
	}
}

- (IBAction)keyPanelPopUpButtonAction:(id)sender
{
	NSNumberFormatter *fo = [keyValueTextField formatter];
	switch ([sender tag]) {
		case 13: case 14: case 39:
			[fo setFormat:@"0;0;(0)"];
			[keyValueTextField setEnabled:YES];
			[keyValueTextField setHidden:NO];
			[keyValueTextField setStringValue:[NSString stringWithFormat:@"%i", 10]];
			break;
		case 30: case 31: case 32: case 33:
			[fo setFormat:@"0;0;(0)"];
			[keyValueTextField setEnabled:YES];
			[keyValueTextField setHidden:NO];
			[keyValueTextField setStringValue:[NSString stringWithFormat:@"%i", 20]];
			break;
		case 37: case 38:
			[fo setFormat:@"0.00;0.00;(0.00)"];
			[keyValueTextField setEnabled:YES];
			[keyValueTextField setHidden:NO];
			[keyValueTextField setStringValue:[NSString stringWithFormat:@"%f", 1.0]];
			break;
		default:
			[fo setFormat:@"0;0;(0)"];
			[keyValueTextField setEnabled:NO];
			[keyValueTextField setHidden:YES];
			break;
	}
	switch ([sender tag]) {
		case 0: case 1: case 2:
		case 3: case 4: case 5:
		case 6: case 7: case 8:
		case 9: case 13: case 14:
		case 26: case 27:
		case 35: case 36:
			[keyPanelSwitchActionCheck setEnabled:YES];
			[keyPanelSwitchActionCheck setHidden:NO];
			break;
		default:
			[keyPanelSwitchActionCheck setEnabled:NO];
			[keyPanelSwitchActionCheck setHidden:YES];
			break;
	}
	[keyPanelPopUpButton setTitle:[sender title]];
	
	if (lastInput) {
		[lastInput setObject:[NSNumber numberWithInt:(int)[sender tag]] forKey:@"action"];
	}
}

- (IBAction)keyReset:(id)sender
{
	int mode = (int)[keyModePopUpButton indexOfSelectedItem];
	NSString *modeLabel = [self co_modeLabelForResetModeIndex:mode];
	if (!modeLabel) {
		NSBeep();
		return;
	}
	NSString *message = [NSString stringWithFormat:NSLocalizedString(@"Are you sure you want to reset the %@ mode key setting?",@""), modeLabel];
	NSString *title = [NSString stringWithFormat:NSLocalizedString(@"Reset key setting",@"")];
	[self co_showResetConfirmationWithTitle:title message:message context:@"key"];
}
#pragma mark key&mouseEdit
/*
 Walks an input-config popup's menu (and one level of submenu), wiring
 every item's target/action and, for the item whose tag matches the
 stored action, performing it and restoring its saved value into
 valueTextField. Shared by the key/mouse branches of
 -tableView:shouldEditTableColumn:row:, which differed only in which
 popup, action selector, and value field they used.
 */
- (void)co_configureActionMenu:(NSMenu *)menu action:(SEL)action tag:(int)tag lastInput:(NSDictionary *)lastInput valueTextField:(NSTextField *)valueTextField
{
	NSArray *menuArray = [menu itemArray];
	NSArray *subMenuArray;
	int i,ii;
	for (i=0;i<[menuArray count];i++) {
		if ([[menuArray objectAtIndex:i] hasSubmenu]) {
			subMenuArray = [[[menuArray objectAtIndex:i] submenu] itemArray];
			for (ii=0;ii<[subMenuArray count];ii++) {
				[[subMenuArray objectAtIndex:ii] setTarget:self];
				[[subMenuArray objectAtIndex:ii] setAction:action];
				if ([[subMenuArray objectAtIndex:ii] tag] == tag) {
					if (![[[subMenuArray objectAtIndex:ii] title] isEqualToString:@""]) {
						[[[menuArray objectAtIndex:i] submenu] performActionForItemAtIndex:ii];
						if ([lastInput objectForKey:@"value"]) [valueTextField setStringValue:[[lastInput objectForKey:@"value"] stringValue]];
					}
				}
			}
		} else {
			[[menuArray objectAtIndex:i] setTarget:self];
			[[menuArray objectAtIndex:i] setAction:action];
		}
	}
}

- (BOOL)tableView:(NSTableView *)aTableView shouldEditTableColumn:(NSTableColumn *)aTableColumn row:(int)rowIndex
{
	if (aTableView == inputTableView) {
		if (rowIndex < 0 || rowIndex >= currentKeyArray.count) return NO;
		self.bindingBeingEdited = currentKeyArray[rowIndex];

		lastInput = [[NSMutableDictionary dictionaryWithDictionary:[currentKeyArray objectAtIndex:rowIndex]] retain];

		int tag = [[lastInput objectForKey:@"action"] intValue];

		[self co_configureActionMenu:[keyPanelPopUpButton menu] action:@selector(keyPanelPopUpButtonAction:) tag:tag lastInput:lastInput valueTextField:keyValueTextField];
		if ([[lastInput objectForKey:@"switchAction"] boolValue] == YES) {
			[keyPanelSwitchActionCheck setState:NSControlStateValueOn];
		} else {
			[keyPanelSwitchActionCheck setState:NSControlStateValueOff];
		}

		[keyPanelPopUpButton setEnabled:YES];
		[keyPanelTextView setString:[lastInput co_displayKeyName]];
		[[NSApplication sharedApplication] beginSheet:keyConfigPanel
									   modalForWindow:preferences
										modalDelegate:self
									   didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:)
										  contextInfo:nil];
	} else if (aTableView == mouseTableView) {
		if (rowIndex < 0 || rowIndex >= currentMouseArray.count) return NO;
		self.bindingBeingEdited = currentMouseArray[rowIndex];

		lastInput = [[NSMutableDictionary dictionaryWithDictionary:[currentMouseArray objectAtIndex:rowIndex]] retain];
		int tag = [[lastInput objectForKey:@"action"] intValue];

		[self co_configureActionMenu:[mousePanelActionPopUpButton menu] action:@selector(mousePanelActionPopUpButtonAction:) tag:tag lastInput:lastInput valueTextField:mouseValueTextField];

		ViewerMouseBinding *binding = [ViewerMouseBinding decodeModifier:[[lastInput objectForKey:@"modifier"] intValue]];
		[mousePanelClickPopUpButton selectItemAtIndex:[binding clickIndex]];
		[mousePanelShiftCheck setState:[binding shift] ? NSControlStateValueOn : NSControlStateValueOff];
		[mousePanelOptionCheck setState:[binding option] ? NSControlStateValueOn : NSControlStateValueOff];
		[mousePanelControlCheck setState:[binding control] ? NSControlStateValueOn : NSControlStateValueOff];

		[mousePanelButtonPopUpButton selectItemWithTag:[[lastInput objectForKey:@"button"] intValue]];
		if ([mousePanelButtonPopUpButton selectedTag]>=1000) {
			[mousePanelClickPopUpButton setEnabled:NO];
		} else {
			[mousePanelClickPopUpButton setEnabled:YES];
		}
		if ([[lastInput objectForKey:@"switchAction"] boolValue] == YES) {
			[mousePanelSwitchActionCheck setState:NSControlStateValueOn];
		} else {
			[mousePanelSwitchActionCheck setState:NSControlStateValueOff];
		}
		[[NSApplication sharedApplication] beginSheet:mouseConfigPanel
									   modalForWindow:preferences
										modalDelegate:self
									   didEndSelector:@selector(sheetDidEnd:returnCode:contextInfo:)
										  contextInfo:nil];

	}
    return NO;
}

#pragma mark key&mouseConfig
- (void)sheetDidEnd:(NSWindow*)sheet returnCode:(int)returnCode contextInfo:(void*)contextInfo
{
	if (sheet == keyConfigPanel) [controller cancelRemoteInput];
	if ([keyConfigPanel isVisible]) {
		[keyConfigPanel orderOut:self];
	} else if ([mouseConfigPanel isVisible]) {
		[mouseConfigPanel orderOut:self];
	}
	
	if(returnCode == DIALOG_OK) {
    }
}

- (void)runAlertSheetDidEnd:(NSWindow*)sheet returnCode:(int)returnCode contextInfo:(void*)contextInfo
{
	[sheet orderOut:self];
	
	if(returnCode == NSAlertDefaultReturn) {
		if ([(NSString*)contextInfo isEqualToString:@"mouse"]) {
			int mode = (int)[mouseModePopUpButton indexOfSelectedItem];
			switch (mode) {
				case 0:
					[mouseArray removeAllObjects];
					[mouseArray addObjectsFromArray:[PreferenceController defaultMouseArray]];
					currentMouseArray = mouseArray;
					break;
				case 1:
					[mouseArrayMode2 removeAllObjects];
					[mouseArrayMode2 addObjectsFromArray:[PreferenceController defaultMouseArrayMode2]];
					currentMouseArray = mouseArrayMode2;
					break;
				case 2:
					[mouseArrayMode3 removeAllObjects];
					[mouseArrayMode3 addObjectsFromArray:[PreferenceController defaultMouseArrayMode3]];
					currentMouseArray = mouseArrayMode3;
					break;
				default:
					break;
			}
			[currentMouseArray sortUsingSelector:@selector(mouseArrayCompare:)];
			[mouseTableView reloadData];
		} else if ([(NSString*)contextInfo isEqualToString:@"key"]) {
			int mode = (int)[keyModePopUpButton indexOfSelectedItem];	
			switch (mode) {
				case 0:
					[keyArray removeAllObjects];
					[keyArray addObjectsFromArray:[PreferenceController defaultKeyArray]];
					currentKeyArray = keyArray;
					break;
				case 1:
					[keyArrayMode2 removeAllObjects];
					[keyArrayMode2 addObjectsFromArray:[PreferenceController defaultKeyArrayMode2]];
					currentKeyArray = keyArrayMode2;
					break;
				case 2:
					[keyArrayMode3 removeAllObjects];
					[keyArrayMode3 addObjectsFromArray:[PreferenceController defaultKeyArrayMode3]];
					currentKeyArray = keyArrayMode3;
					break;
				default:
					break;
			}
			[self co_reloadKeyBindingsTable];
		}
    }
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
