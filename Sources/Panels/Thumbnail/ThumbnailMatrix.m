#import "ThumbnailMatrix.h"
#import "COReadingPosition.h"
#import "NSBezierPath_Adding.h"
#import "NSAttributedString_Adding.h"
#import "COCoverDrawing.h"

typedef struct {
	NSRect bounds;
	COFolderPreviewLayout folder;
} COThumbnailArtwork;

typedef struct {
	COThumbnailArtwork first, second;
	NSRect image, caption;
	CGFloat fontSize, ringInset;
	BOOL keyOnly;
} COThumbnailLayout;

static NSRect COFitThumbnail(NSSize size, NSRect area)
{
	if (size.width <= 0 || size.height <= 0 || NSIsEmptyRect(area)) return NSZeroRect;
	CGFloat fit = MIN(NSWidth(area) / size.width, NSHeight(area) / size.height);
	CGFloat width = MAX(1, floor(size.width * fit)), height = MAX(1, floor(size.height * fit));
	return NSMakeRect(round(NSMidX(area) - width / 2), round(NSMidY(area) - height / 2), width, height);
}

static COThumbnailArtwork COThumbnailArt(NSImage *image, COFolderPreview *folder, NSRect area, BOOL ltr)
{
	COThumbnailArtwork art = {0};
	if (folder) {
		art.folder = [folder thumbnailLayoutInRect:area fallback:image readFromLeft:ltr flipped:YES];
		art.bounds = art.folder.bounds;
	} else {
		art.bounds = COFitThumbnail(image.size, area);
	}
	return art;
}

static void CODrawThumbnailArt(COThumbnailArtwork art, NSImage *image, COFolderPreview *folder, BOOL cover, int pages)
{
	if (NSIsEmptyRect(art.bounds)) return;
	if (folder) {
		[folder drawLayout:art.folder fallback:image flipped:YES];
	} else {
		[image drawInRect:art.bounds fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
			fraction:1 respectFlipped:YES hints:nil];
		if (cover) CODrawCoverFold(art.bounds, pages, YES);
	}
}

@implementation COThumbnailCell

- (void)dealloc
{
	[_position release];
	[_pairedPosition release];
	[_folderPreview release];
	[_pairedImage release];
	[super dealloc];
}

- (BOOL)hasPage
{
	// An image-only NSButtonCell can supply a placeholder even after
	// setImage:nil. Only populated cells have an actual page index.
	return self.alternateTitle.length && self.image;
}

- (BOOL)paired
{
	return self.pairedImage != nil;
}

// Pages meet at the spine. Give each side half the width when both pages fill it.
- (void)layoutSpread:(COThumbnailLayout *)layout inRect:(NSRect)area
{
	BOOL ltr = self.readFromLeft;
	NSSize first = self.image.size, second = self.pairedImage.size;
	if (first.height <= 0 || second.height <= 0) return;
	CGFloat a = first.width / first.height, b = second.width / second.height;
	if (a <= 0 || b <= 0) return;
	if (MIN(a, b) * NSHeight(area) >= NSWidth(area) / 2) {
		NSRect left, right;
		NSDivideRect(area, &left, &right, floor(NSWidth(area) / 2), NSMinXEdge);
		layout->first.bounds = COFitThumbnail(first, ltr ? left : right);
		layout->second.bounds = COFitThumbnail(second, ltr ? right : left);
	} else {
		NSRect pair = COFitThumbnail(NSMakeSize(a + b, 1), area);
		CGFloat split = round(NSWidth(pair) * a / (a + b));
		NSDivideRect(pair, &layout->first.bounds, &layout->second.bounds,
			MIN(NSWidth(pair) - 1, MAX(1, split)), ltr ? NSMinXEdge : NSMaxXEdge);
	}
	layout->image = NSUnionRect(layout->first.bounds, layout->second.bounds);
}

// NSMatrix is flipped. Measure the visible artwork first, then attach a
// single line to its lower edge. Drawing and hit testing use this same layout.
- (COThumbnailLayout)layoutForFrame:(NSRect)frame
{
	COThumbnailLayout layout = {0};
	if (!self.hasPage) return layout;
	CGFloat w = NSWidth(frame), h = NSHeight(frame);
	layout.fontSize = MIN(13, MAX(9, floor(MIN(w, h) / 7)));
	CGFloat line = COCaptionHeight(layout.fontSize);
	BOOL caption = (self.title.length || !self.hidesPositionKeys) && w >= 17 && h >= 16;
	CGFloat gap = MIN(8, MAX(2, floor(h * 0.04)));
	CGFloat margin = MIN(gap + 4, MAX(gap + 1, floor(h / 4) - line - gap));
	CGFloat inset = MIN(line + gap + margin, floor(h / 3));
	BOOL below = caption && inset > line + gap;
	NSRect available = frame;
	if (below) {
		available = NSInsetRect(frame, MIN(gap, floor(w * 0.1)), inset);
	} else if (caption && !self.hidesPositionKeys && w >= 32) {
		// In a very short row keep just the key beside the picture.
		CGFloat width = MIN(h, w - 20);
		CGFloat x = floor(NSMidX(frame) - (width + 20) / 2);
		available = NSInsetRect(NSMakeRect(x, NSMinY(frame), width, h), gap, gap);
		layout.caption = NSMakeRect(x + width + 1, NSMidY(frame) - line / 2, 18, line);
		layout.keyOnly = YES;
	}
	if (NSIsEmptyRect(available)) return (COThumbnailLayout){0};
	if (self.paired) {
		[self layoutSpread:&layout inRect:available];
	} else {
		layout.first = COThumbnailArt(self.image, self.folderPreview, available, self.readFromLeft);
		layout.image = layout.first.bounds;
	}
	if (NSIsEmptyRect(layout.image)) return (COThumbnailLayout){0};
	if (below) {
		layout.caption = NSMakeRect(NSMinX(frame) + 1, NSMaxY(layout.image) + gap, w - 2, line);
	}
	layout.ringInset = MAX(0, gap - 2);
	return layout;
}

- (NSRect)imageRectForBounds:(NSRect)bounds
{
	return [self layoutForFrame:bounds].image;
}

- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
	ThumbnailMatrix *matrix = (ThumbnailMatrix *)view;
	COThumbnailLayout layout = [self layoutForFrame:frame];
	if (NSIsEmptyRect(layout.image)) return;
	BOOL selected = self.position && self.position.index + 1 == matrix.selectedShelfPage;
	CODrawThumbnailArt(layout.first, self.image, self.folderPreview, self.position.cover, self.coverPageCount);
	if (self.paired) CODrawThumbnailArt(layout.second, self.pairedImage, nil, NO, 0);
	if (selected) {
		CGFloat inset = layout.ringInset;
		NSBezierPath *ring = [NSBezierPath bezierPathWithRect:NSInsetRect(layout.image, -inset, -inset)];
		[[NSColor colorWithWhite:0 alpha:0.7] setStroke];
		ring.lineWidth = inset > 4 ? 4 : 2;
		[ring stroke];
		[NSColor.whiteColor setStroke];
		ring.lineWidth = inset > 4 ? 2 : 1;
		[ring stroke];
	}
	unichar key = self.hidesPositionKeys ? 0 : self.positionKey;
	CODrawCaption(layout.keyOnly ? nil : self.title, key, layout.caption, layout.fontSize, NSColor.whiteColor, selected);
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

- (void)drawRect:(NSRect)rect
{
	[super drawRect:rect];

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
