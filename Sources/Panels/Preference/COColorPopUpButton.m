#import "COColorPopUpButton.h"
#import <math.h>

@interface COColorPopUpButton () <NSColorChanging, NSWindowDelegate>
@end

@implementation COColorPopUpButton
- (BOOL)co_color:(NSColor *)color matchesPresetColor:(NSColor *)presetColor
{
	if (!color || !presetColor) return NO;

	NSColorSpace *colorSpace = [NSColorSpace genericRGBColorSpace];
	NSColor *rgbColor = [color colorUsingColorSpace:colorSpace];
	NSColor *rgbPresetColor = [presetColor colorUsingColorSpace:colorSpace];
	if (!rgbColor || !rgbPresetColor) return [color isEqual:presetColor];

	CGFloat red, green, blue, alpha;
	CGFloat presetRed, presetGreen, presetBlue, presetAlpha;
	[rgbColor getRed:&red green:&green blue:&blue alpha:&alpha];
	[rgbPresetColor getRed:&presetRed green:&presetGreen blue:&presetBlue alpha:&presetAlpha];

	return (fabs(red-presetRed) < 0.001 &&
			fabs(green-presetGreen) < 0.001 &&
			fabs(blue-presetBlue) < 0.001 &&
			fabs(alpha-presetAlpha) < 0.001);
}

static NSImage *COColorSwatch(NSColor *color)
{
	return [NSImage imageWithSize:NSMakeSize(15, 12) flipped:NO drawingHandler:^BOOL(NSRect bounds) {
		bounds.size.width = 12;
		[NSColor.grayColor set];
		NSFrameRect(bounds);
		if ([color isEqual:NSColor.clearColor]) {
			[NSBezierPath strokeLineFromPoint:NSMakePoint(0, 0) toPoint:NSMakePoint(12, 12)];
			[NSBezierPath strokeLineFromPoint:NSMakePoint(12, 0) toPoint:NSMakePoint(0, 12)];
		} else {
			NSRect fill = NSInsetRect(bounds, 1, 1);
			if (color.alphaComponent < 1) {
				[NSColor.whiteColor setFill];
				NSRectFill(fill);
				[NSColor.darkGrayColor setFill];
				NSRectFill(NSMakeRect(1, 1, 5, 5));
				NSRectFill(NSMakeRect(6, 6, 5, 5));
			}
			[color setFill];
			NSRectFillUsingOperation(fill, NSCompositingOperationSourceOver);
		}
		return YES;
	}];
}

- (void)co_addItem:(NSString *)identifier title:(NSString *)title color:(NSColor *)color
{
	NSMenuItem *item = [self.menu addItemWithTitle:title action:@selector(co_chooseColor:) keyEquivalent:@""];
	item.identifier = identifier;
	item.target = self;
	item.representedObject = color;
	if (color) item.image = COColorSwatch(color);
}

- (void)co_configureMenuItems
{
	[self removeAllItems];
	[self co_addItem:@"white" title:NSLocalizedString(@"White", @"") color:NSColor.whiteColor];
	[self co_addItem:@"white50" title:NSLocalizedString(@"White 50%", @"") color:[NSColor.whiteColor colorWithAlphaComponent:0.5]];
	[self co_addItem:@"lightGray" title:NSLocalizedString(@"Light Gray", @"") color:NSColor.lightGrayColor];
	[self co_addItem:@"gray" title:NSLocalizedString(@"Gray", @"") color:NSColor.grayColor];
	[self co_addItem:@"darkGray" title:NSLocalizedString(@"Dark Gray", @"") color:NSColor.darkGrayColor];
	[self co_addItem:@"black" title:NSLocalizedString(@"Black", @"") color:NSColor.blackColor];
	[self co_addItem:@"black80" title:NSLocalizedString(@"Black 80%", @"") color:[NSColor.blackColor colorWithAlphaComponent:0.8]];
	[self co_addItem:@"blue" title:NSLocalizedString(@"Blue", @"") color:NSColor.blueColor];
	[self co_addItem:@"cyan" title:NSLocalizedString(@"Cyan", @"") color:NSColor.cyanColor];
	[self co_addItem:@"green" title:NSLocalizedString(@"Green", @"") color:NSColor.greenColor];
	[self co_addItem:@"magenta" title:NSLocalizedString(@"Magenta", @"") color:NSColor.magentaColor];
	[self co_addItem:@"orange" title:NSLocalizedString(@"Orange", @"") color:NSColor.orangeColor];
	[self co_addItem:@"purple" title:NSLocalizedString(@"Purple", @"") color:NSColor.purpleColor];
	[self co_addItem:@"red" title:NSLocalizedString(@"Red", @"") color:NSColor.redColor];
	[self co_addItem:@"yellow" title:NSLocalizedString(@"Yellow", @"") color:NSColor.yellowColor];
	[self co_addItem:@"clear" title:NSLocalizedString(@"Clear", @"Transparent color") color:NSColor.clearColor];
	[self co_addItem:@"other" title:NSLocalizedString(@"Other…", @"") color:nil];
}

- (instancetype)initWithFrame:(NSRect)frame pullsDown:(BOOL)flag
{
	self = [super initWithFrame:frame pullsDown:flag];
	if (self) [self co_configureMenuItems];
	return self;
}

- (void)awakeFromNib
{
	[super awakeFromNib];
	[self co_configureMenuItems];
}

- (void)dealloc
{
	[_currentColor release];
	[super dealloc];
}

- (void)setCurrentColor:(NSColor *)color
{
	[color retain];
	[_currentColor release];
	_currentColor = color;

	for (NSMenuItem *item in self.itemArray) {
		if ([self co_color:color matchesPresetColor:item.representedObject]) {
			self.lastItem.image = nil;
			[self selectItem:item];
			if (self.imagePosition == NSImageOnly) self.toolTip = item.title;
			return;
		}
	}
	self.lastItem.image = color ? COColorSwatch(color) : nil;
	[self selectItem:self.lastItem];
	if (self.imagePosition == NSImageOnly) self.toolTip = [NSString localizedStringWithFormat:@"%.0f%%", color.alphaComponent * 100];
}

- (void)co_chooseColor:(NSMenuItem *)item
{
	if (item.representedObject) {
		self.currentColor = item.representedObject;
		if (self.action) [self sendAction:self.action to:self.target];
		return;
	}
	NSColorPanel *panel = NSColorPanel.sharedColorPanel;
	panel.showsAlpha = YES;
	if (_currentColor) panel.color = _currentColor;
	panel.level = NSMainMenuWindowLevel;
	panel.continuous = NO;
	panel.delegate = self;
	[panel makeKeyAndOrderFront:self];
}

- (void)windowDidResignKey:(NSNotification *)notification
{
	NSColorPanel *panel = notification.object;
	panel.delegate = nil;
	[panel orderOut:self];
	[self changeColor:panel];
}

- (void)changeColor:(NSColorPanel *)sender
{
	self.currentColor = sender.color;
	if (self.action) [self sendAction:self.action to:self.target];
}

@end
