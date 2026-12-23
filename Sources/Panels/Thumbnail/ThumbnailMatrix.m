#import "ThumbnailMatrix.h"
#import "COReadingPosition.h"
#import "NSBezierPath_Adding.h"
#import "NSAttributedString_Adding.h"
#import "COCoverDrawing.h"

static CGFloat COSectionHeight(NSSize cell)
{
	if (cell.width < 72 || cell.height < 82) return 0;
	return MIN(24, MAX(16, floor(cell.height * 0.075)));
}

@implementation COThumbnailCell

- (void)dealloc
{
	[_position release];
	[_pairedPosition release];
	[_folderPreview release];
	[_sectionName release];
	[super dealloc];
}

- (BOOL)hasPage
{
	// An image-only NSButtonCell can supply a placeholder even after
	// setImage:nil. Only populated cells have an actual page index.
	return self.alternateTitle.length && self.image;
}

// NSMatrix is flipped. Drawing, bookmark placement, clicks and hover all
// consult imageRectForBounds:, even when a caption takes up part of a cell.
- (NSRect)captionForFrame:(NSRect)frame imageRect:(NSRect *)imageRect fontSize:(CGFloat *)fontSize
{
	*imageRect = NSZeroRect;
	if (!self.hasPage) return NSZeroRect;
	if (self.sectionName.length) {
		CGFloat heading = COSectionHeight(frame.size);
		frame.origin.y += heading;
		frame.size.height -= heading;
	}
	CGFloat w = NSWidth(frame), h = NSHeight(frame);
	CGFloat font = MIN(13, MAX(9, floor(MIN(w, h) / 7)));
	BOOL cover = self.title.length > 0;
	BOOL caption = (cover || !self.hidesPositionKeys) && w >= 17 && h >= 16;
	BOOL beside = caption && h < 54 && w >= h + 20;
	CGFloat margin = cover ? MIN(12, floor(MIN(w, h) * 0.11)) : (caption ? MIN(6, floor(h * 0.04)) : 0);
	NSRect available = NSInsetRect(frame, margin, margin), label = NSZeroRect;
	CGFloat line = COCaptionHeight(font);
	CGFloat gap = cover ? margin + 4 : margin;
	if (beside) {
		// In a very short row, put the hint beside the image.
		available.size.width = MIN(available.size.width, h - margin * 2);
		label = NSMakeRect(NSMaxX(available) + margin + 1, NSMidY(frame) - line / 2,
			NSWidth(frame) - h - 2, line);
	} else if (caption && h >= 34) {
		available.size.height -= line + gap;
	}
	NSSize size = self.folderPreview ? self.folderPreview.size : self.image.size;
	if (size.width <= 0 || size.height <= 0 || NSIsEmptyRect(available)) return NSZeroRect;
	CGFloat fit = MIN(NSWidth(available) / size.width, NSHeight(available) / size.height);
	CGFloat width = MAX(1, floor(size.width * fit)), height = MAX(1, floor(size.height * fit));
	*imageRect = NSMakeRect(round(NSMidX(available) - width / 2), round(NSMidY(available) - height / 2), width, height);
	if (caption && !beside && h >= 34) {
		label = NSMakeRect(NSMinX(frame) + 1, NSMaxY(*imageRect) + gap, w - 2, line);
	}
	if (fontSize) *fontSize = font;
	return label;
}

- (NSRect)imageRectForBounds:(NSRect)bounds
{
	NSRect imageRect;
	[self captionForFrame:bounds imageRect:&imageRect fontSize:NULL];
	return imageRect;
}

- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
	ThumbnailMatrix *matrix = (ThumbnailMatrix *)view;
	NSRect imageRect;
	CGFloat fontSize;
	NSRect caption = [self captionForFrame:frame imageRect:&imageRect fontSize:&fontSize];
	if (NSIsEmptyRect(imageRect)) return;
	BOOL selected = self.position && self.position.index + 1 == matrix.selectedShelfPage;
	if (self.folderPreview) {
		[self.folderPreview drawInRect:imageRect fallback:self.image readFromLeft:matrix.readFromLeft flipped:YES];
	} else {
		[self.image drawInRect:imageRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
			fraction:1 respectFlipped:YES hints:nil];
		if (self.title.length) CODrawCoverFold(imageRect, self.coverPageCount, YES);
	}
	if (selected) {
		CGFloat inset = MIN(8, floor(MIN(NSWidth(frame), NSHeight(frame)) * 0.10));
		NSBezierPath *ring = [NSBezierPath bezierPathWithRect:NSInsetRect(imageRect, -inset, -inset)];
		[[NSColor colorWithWhite:0 alpha:0.7] setStroke];
		ring.lineWidth = inset > 4 ? 4 : 2;
		[ring stroke];
		[NSColor.whiteColor setStroke];
		ring.lineWidth = inset > 4 ? 2 : 1;
		[ring stroke];
	}
	CODrawCaption(self.title, self.hidesPositionKeys ? 0 : self.positionKey, caption, fontSize,
		NSColor.whiteColor, selected);
}

@end

@implementation ThumbnailMatrix

- (void)awakeFromNib
{
	lastPoint =  NSZeroPoint;
	mouseDownPoint =  NSZeroPoint;
	lastRect =  NSZeroRect;
	bmarray = [[NSMutableArray alloc] init];
	attrString = nil;
}

- (void)setBookmarkIconAtRow:(int)row column:(int)column left:(BOOL)b
{
	[bmarray addObject:[NSDictionary dictionaryWithObjectsAndKeys:
		NSStringFromRect([self cellFrameAtRow:row column:column]),@"frame",
		[NSNumber numberWithInt:row],@"row",
		[NSNumber numberWithInt:column],@"column",
		[NSNumber numberWithBool:b],@"left",
		nil]];
}
- (void)removeBookmarkIconAtRow:(int)row column:(int)column
{
	id object;
	int index;
	for (index = 0; index<[bmarray count]; index++) {
		object = [bmarray objectAtIndex:index];
		if ([[object objectForKey:@"row"] intValue] == row && [[object objectForKey:@"column"] intValue] == column) {
			[bmarray removeObject:object];
		}
	}
}

- (void)resetGridOverlays
{
	[bmarray removeAllObjects];
	[attrString release];
	attrString = nil;
	lastPoint = NSZeroPoint;
	lastRect = NSZeroRect;
}

- (NSRect)sectionStripInRow:(NSInteger)row
{
	NSRect frame = [self cellFrameAtRow:row column:0];
	return NSMakeRect(NSMinX(self.bounds), NSMinY(frame), NSWidth(self.bounds), COSectionHeight(frame.size));
}

- (void)invalidateSectionNamesInRow:(NSInteger)row
{
	[self setNeedsDisplayInRect:[self sectionStripInRow:row]];
}

// When continuous reading crosses a folder boundary, label each run once.
// A header is never a cell and cannot consume a page or a position key.
- (void)drawSectionNamesInRect:(NSRect)dirty
{
	if (!self.numberOfColumns || !COSectionHeight(self.cellSize)) return;
	for (NSInteger row = 0; row < self.numberOfRows; ++row) {
		NSRect strip = [self sectionStripInRow:row];
		if (!NSIntersectsRect(strip, dirty)) continue;
		for (NSInteger col = 0; col < self.numberOfColumns;) {
			COThumbnailCell *first = [self cellAtRow:row column:col];
			NSInteger start = col++;
			if (![first isKindOfClass:COThumbnailCell.class] || !first.sectionName.length) continue;
			while (col < self.numberOfColumns &&
				[first.sectionName isEqualToString:[[self cellAtRow:row column:col] sectionName]]) col++;
			NSRect group = NSUnionRect([self cellFrameAtRow:row column:start], [self cellFrameAtRow:row column:col - 1]);
			group.size.height = NSHeight(strip);
			CODrawCaption(first.sectionName, 0, NSInsetRect(group, 4, 0), MIN(13, floor(NSHeight(strip) / 1.5)),
				[NSColor colorWithWhite:0.78 alpha:1], NO);
		}
	}
}

- (void)drawRect:(NSRect)rect
{
	[super drawRect:rect];
	[self drawSectionNamesInRect:rect];

	id object;
	int index;
	for (index=0; index<[bmarray count]; index++) {
		object = [bmarray objectAtIndex:index];
		if (NSIntersectsRect(NSRectFromString([object objectForKey:@"frame"]),rect)) {
			int row = [[object objectForKey:@"row"] intValue];
			int col = [[object objectForKey:@"column"] intValue];
			id cell = [self cellAtRow:row column:col];
			NSRect imageRect = [cell imageRectForBounds:[self cellFrameAtRow:row column:col]];
			if (NSIsEmptyRect(imageRect)) continue;
			CGFloat side = MIN(24, floor(MIN(NSWidth(imageRect), NSHeight(imageRect)) * 0.4));
			if (side < 2) continue;
			CGFloat margin = floor(side / 6);
			CGFloat x = [object[@"left"] boolValue] ? NSMinX(imageRect) + margin : NSMaxX(imageRect) - margin - side;
			NSRect icon = NSMakeRect(x, NSMinY(imageRect) + margin, side, side);
			if (side < 8) {
				[NSColor.systemRedColor setFill];
				NSRectFill(icon);
				continue;
			}
			NSBezierPath *bezier = [NSBezierPath bezierPathWithRectWithArc:icon rad:side * 7 / 24 open:0];
			[bezier closePath];
			[[[NSColor blackColor] colorWithAlphaComponent:0.8] set];
			[bezier fill];
			
			NSImage *image = [NSImage imageNamed:@"bookmark_a"];
			icon.origin.y += 1;
			[image drawInRect:icon
					 fromRect:NSMakeRect(0,0,[image size].width,[image size].height)
					operation:NSCompositingOperationSourceOver
					 fraction:1.0
               respectFlipped:YES
                        hints:nil];
		}
	}
	
	id lastCell;
	NSInteger row,col;
	if (!NSEqualPoints(lastPoint,NSZeroPoint)&&[self getRow:&row column:&col forPoint:lastPoint]) {
		lastCell = [self cellAtRow:row column:col];
		if ([[lastCell alternateTitle] isEqualToString:@""]) return;
		if (!attrString) return;
		
		NSRect cellRect = [self convertRect:[self cellFrameAtRow:row column:col] fromView:self];
		float x = (cellRect.size.width-[attrString sizeWithBG].width)/2+cellRect.origin.x;
		float y = (cellRect.size.height-[attrString sizeWithBG].height)/2+cellRect.origin.y;
		x = (int)x;
		y = (int)y;
		[attrString drawInRect:NSMakeRect(x,y,0,0) bg:[[NSColor darkGrayColor] colorWithAlphaComponent:0.8]];
		lastRect = NSMakeRect(x,y,[attrString sizeWithBG].width,[attrString sizeWithBG].height);
		
		[attrString release];
		attrString = nil;
	}
}

- (void)mouseMoved:(NSEvent *)theEvent
{
	if (!NSPointInRect([theEvent locationInWindow],[self visibleRect])) {
		lastPoint = NSZeroPoint;
		if (!NSEqualRects(lastRect,NSZeroRect)) [self displayRect:lastRect];
		lastRect = NSZeroRect;
		return;
	}
	id lastCell;
	NSInteger row,col;
	NSPoint point = [self convertPoint:[theEvent locationInWindow] fromView:nil];
	if ([self getRow:&row column:&col forPoint:point]) {
		lastCell = [self cellAtRow:row column:col];
		NSRect imageRect =[lastCell imageRectForBounds:[self cellFrameAtRow:row column:col]];
		if (NSPointInRect([self convertPoint:[theEvent locationInWindow] fromView:nil],imageRect)){
			NSInteger rowS,colS;
			if ([self getRow:&rowS column:&colS forPoint:lastPoint] && rowS==row && colS==col) {
				if (NSPointInRect(lastPoint,imageRect)) {
					lastPoint = [self convertPoint:[theEvent locationInWindow] fromView:nil];
					return;
				}
			}
			lastPoint = [self convertPoint:[theEvent locationInWindow] fromView:nil];
			[self setNeedsDisplayInRect:lastRect];
			
			
			NSMutableParagraphStyle* style = [[[NSMutableParagraphStyle alloc] init] autorelease];
			[style setAlignment:NSTextAlignmentCenter];
			[style setLineBreakMode:NSLineBreakByTruncatingHead];
			
			NSMutableDictionary* attr = [NSMutableDictionary dictionary];
			[attr setObject:[NSColor whiteColor] forKey:NSForegroundColorAttributeName];
			[attr setObject:[NSFont userFontOfSize:15] forKey:NSFontAttributeName];
			[attr setObject:style forKey:NSParagraphStyleAttributeName];
			
			if ([lastCell representedObject]) {
				attrString = [[NSAttributedString alloc] initWithString:[lastCell representedObject] attributes:attr];
			} else {
				attrString = [[NSAttributedString alloc] initWithString:[[lastCell alternateTitle] lastPathComponent] attributes:attr];
			}
			NSRect cellRect = [self convertRect:[self cellFrameAtRow:row column:col] fromView:self];
			float x = (cellRect.size.width-[attrString sizeWithBG].width)/2+cellRect.origin.x;
			float y = (cellRect.size.height-[attrString sizeWithBG].height)/2+cellRect.origin.y;
			x = (int)x;
			y = (int)y;
			
			[self displayRect:NSMakeRect(x,y,[attrString sizeWithBG].width,[attrString sizeWithBG].height)];
		} else {
			lastPoint = NSZeroPoint;
			if (!NSEqualRects(lastRect,NSZeroRect)) [self displayRect:lastRect];
			lastRect = NSZeroRect;
		}
	}
}

- (void)mouseDown:(NSEvent *)theEvent
{
	id lastCell;
	NSInteger row,col;
	NSPoint point = [self convertPoint:[theEvent locationInWindow] fromView:nil];
	mouseDownPoint = point;
	if ([self getRow:&row column:&col forPoint:point]) {
		lastCell = [self cellAtRow:row column:col];
		NSRect imageRect =[lastCell imageRectForBounds:[self cellFrameAtRow:row column:col]];
		if (NSPointInRect([self convertPoint:[theEvent locationInWindow] fromView:nil],imageRect)){
			_pressedPosition = [[(COThumbnailCell *)lastCell position] retain];
			if (!_pressedPosition) return;
			[super mouseDown:theEvent];
			[_pressedPosition release];
			_pressedPosition = nil;
		}
	}
}

- (NSMenu *)menu
{
	id lastCell;
	NSInteger row,col;
	NSEvent *theEvent = [NSApp currentEvent];
	NSPoint point = [self convertPoint:[theEvent locationInWindow] fromView:nil];
	if ([self getRow:&row column:&col forPoint:point]) {
		lastCell = [self cellAtRow:row column:col];
		
		id menu = [super menu];
		id menuItem = [menu itemWithTitle:NSLocalizedString(@"Remove Bookmark",@"")];
		if (menuItem) {
			[menuItem setTitle:NSLocalizedString(@"Add Bookmark",@"")];
		} else {
			menuItem = [menu itemWithTitle:NSLocalizedString(@"Add Bookmark",@"")];
		}
		id object;
		int index;
		for (index=0; index<[bmarray count]; index++) {
			object = [bmarray objectAtIndex:index];
			if (NSEqualRects(NSRectFromString([object objectForKey:@"frame"]),[self cellFrameAtRow:row column:col])) {
				[menuItem setTitle:NSLocalizedString(@"Remove Bookmark",@"")];
				break;
			}
		}
		
		NSRect imageRect =[lastCell imageRectForBounds:[self cellFrameAtRow:row column:col]];
		if (NSPointInRect([self convertPoint:[theEvent locationInWindow] fromView:nil],imageRect)){
			COReadingPosition *position = [(COThumbnailCell *)lastCell position];
			if (!position) return nil;
			for (NSMenuItem *item in [menu itemArray]) item.representedObject = position;
			return menu;
		}	
	}
	return nil;
}

@end
