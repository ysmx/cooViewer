#import "COPopUpTextField.h"

@implementation COPopUpTextField

- (void)dealloc
{
	[pb release];
	[super dealloc];
}

- (void)awakeFromNib
{
	[super awakeFromNib];
	pb = [[NSPopUpButton alloc] init];
	parentButton = [NSButton buttonWithTitle:@"" target:nil action:NULL];
	parentButton.bordered = NO;
	parentButton.focusRingType = NSFocusRingTypeNone;
	parentButton.font = self.font;
	[self addSubview:parentButton];
}

- (void)setMenu:(NSMenu *)aMenu
{
	[pb setMenu:aMenu];
}

static const CGFloat COPopupArrowWidth = 25;

- (void)setParentName:(NSString *)parent currentName:(NSString *)name maxWidth:(CGFloat)width
			   target:(id)target action:(SEL)action
{
	self.stringValue = name ?: @"";
	self.toolTip = parent.length ? [NSString stringWithFormat:@"%@  /  %@", parent, name] : name;
	parentButton.target = target;
	parentButton.action = action;
	parentButton.toolTip = parent;
	parentButton.accessibilityLabel = parent;

	NSDictionary *attrs = @{ NSFontAttributeName:self.font ?: [NSFont systemFontOfSize:NSFont.smallSystemFontSize],
		NSForegroundColorAttributeName:[NSColor colorWithWhite:1 alpha:0.68] };
	CGFloat nameWidth = ceil([self.stringValue sizeWithAttributes:attrs].width) + 6;
	CGFloat room = MAX(0, width - COPopupArrowWidth);
	CGFloat parentWidth = 0;
	if (parent.length) {
		for (NSString *prefix in @[parent, @"…"]) {
			NSString *label = [prefix stringByAppendingString:@"  / "];
			CGFloat needed = ceil([label sizeWithAttributes:attrs].width) + 4;
			if (needed + MIN(nameWidth, MAX(54, room * 0.5)) > room) continue;
			parentButton.attributedTitle = [[[NSAttributedString alloc] initWithString:label attributes:attrs] autorelease];
			parentWidth = needed;
			break;
		}
	}
	parentButton.hidden = parentWidth == 0;
	[self setFrameSize:NSMakeSize(MAX(0, MIN(width, parentWidth + nameWidth + COPopupArrowWidth)), 19)];
	parentButton.frame = NSMakeRect(0, 0, parentWidth, NSHeight(self.bounds));
	self.needsDisplay = YES;
}

- (NSRect)nameRect
{
	CGFloat left = NSMaxX(parentButton.frame);
	// The button centers its title, while NSTextFieldCell draws at the top.
	CGFloat height = MIN(NSHeight(self.bounds), ceil(self.cell.cellSize.height));
	return NSMakeRect(left, floor(NSMidY(self.bounds) - height / 2),
		MAX(0, NSWidth(self.bounds) - left - COPopupArrowWidth), height);
}

- (void)drawRect:(NSRect)dirtyRect
{
	NSRect name = self.nameRect;
	[self.cell drawWithFrame:name inView:self];
	NSRect arrow = NSMakeRect(NSMaxX(self.bounds) - COPopupArrowWidth, NSMinY(name) - 6, COPopupArrowWidth, 25);
	[[NSImage imageNamed:@"updown"] drawInRect:arrow fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
}

- (void)resetCursorRects
{
	[super resetCursorRects];
	if (!parentButton.hidden) [self addCursorRect:parentButton.frame cursor:NSCursor.pointingHandCursor];
}

- (void)mouseDown:(NSEvent *)event
{
	[[pb cell] performClickWithFrame:NSOffsetRect(self.nameRect, 8, 20) inView:self];
}

@end
