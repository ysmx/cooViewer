#import "COCoverDrawing.h"
#import <CoreText/CoreText.h>

static void CODrawCoverTotal(CGContextRef context, int pageCount, CGFloat side)
{
	CGFloat size = MAX(10, side * 0.24);
	NSFont *font = [NSFont monospacedDigitSystemFontOfSize:size weight:NSFontWeightMedium];
	NSAttributedString *label = [[[NSAttributedString alloc] initWithString:@(pageCount).stringValue
		attributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:[NSColor colorWithWhite:0.12 alpha:1]}] autorelease];
	CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef)label);
	CGRect ink = CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds);
	// Fit the ink inside x + y = side, reserving space on all three sides of the digits.
	CGFloat span = CGRectGetWidth(ink) + CGRectGetHeight(ink);
	CGFloat scale = MIN(1, MAX(10 / size, side * 0.67 / span));
	CGFloat inset = (side - scale * span) / (2 + M_SQRT2);
	if (inset >= 2.5) {
		CGContextTranslateCTM(context, inset, MIN(inset, side * 0.14));
		CGContextScaleCTM(context, scale, scale);
		CGContextSetTextMatrix(context, CGAffineTransformIdentity);
		CGContextSetTextPosition(context, -CGRectGetMinX(ink), -CGRectGetMinY(ink));
		CTLineDraw(line, context);
	}
	CFRelease(line);
}

static void COFillPaper(CGContextRef context, CGGradientRef tones, CGFloat from, CGFloat to)
{
	CGContextSaveGState(context);
	CGContextClip(context);
	CGContextDrawLinearGradient(context, tones, CGPointMake(from, from), CGPointMake(to, to),
		kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
	CGContextRestoreGState(context);
}

// Cache just the paper, at the destination pixel density. The number stays live text.
static NSBitmapImageRep *COFoldPaper(NSInteger pixels)
{
	static NSCache<NSNumber *, NSBitmapImageRep *> *papers;
	static CGPathRef fold;
	static CGGradientRef page, reverse;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		papers = [NSCache new];
		papers.totalCostLimit = 8 * 1024 * 1024;
		papers.countLimit = 24;
		CGColorSpaceRef gray = CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);
		page = CGGradientCreateWithColorComponents(gray,
			(CGFloat[]){1,1, 0.99,1, 0.96,1, 0.91,1, 0.81,1, 0.66,1},
			(CGFloat[]){0, 0.23, 0.46, 0.65, 0.81, 1}, 6);
		reverse = CGGradientCreateWithColorComponents(gray,
			(CGFloat[]){0.89,1, 0.97,1, 1,1}, NULL, 3);
		CGColorSpaceRelease(gray);

		// Unit crease from (0,1) to (1,0). Round the lifted tip and the two points of contact.
		CGMutablePathRef path = CGPathCreateMutable();
		CGPathMoveToPoint(path, NULL, 0.048, 0.952);
		CGPathAddCurveToPoint(path, NULL, 0.08, 0.92, 0.11, 0.92, 0.15, 0.92);
		CGPathAddLineToPoint(path, NULL, 0.80, 0.92);
		CGPathAddArcToPoint(path, NULL, 0.92, 0.92, 0.92, 0.80, 0.12);
		CGPathAddLineToPoint(path, NULL, 0.92, 0.15);
		CGPathAddCurveToPoint(path, NULL, 0.92, 0.11, 0.92, 0.08, 0.952, 0.048);
		CGPathCloseSubpath(path);
		fold = path;
	});

	NSNumber *key = @(pixels);
	NSBitmapImageRep *paper = [papers objectForKey:key];
	if (paper) return paper;
	paper = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:pixels pixelsHigh:pixels
		bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
		bytesPerRow:0 bitsPerPixel:0] autorelease];
	CGContextRef context = [NSGraphicsContext graphicsContextWithBitmapImageRep:paper].CGContext;
	if (!context) return nil;
	CGContextClearRect(context, CGRectMake(0, 0, pixels, pixels));
	CGFloat side = pixels / 1.25;
	CGContextScaleCTM(context, side, side);

	// Only the raised tip casts onto the artwork. The next page shades toward the crease.
	if (side >= 20) {
		CGContextSaveGState(context);
		CGContextSetShadowWithColor(context, CGSizeZero, side * 0.125, [NSColor colorWithWhite:0 alpha:0.32].CGColor);
		CGContextAddPath(context, fold);
		CGContextSetGrayFillColor(context, 0.8, 1);
		CGContextFillPath(context);
		CGContextRestoreGState(context);
	}
	CGContextMoveToPoint(context, 0, 0);
	CGContextAddLineToPoint(context, 0, 1.08);
	CGContextAddCurveToPoint(context, 0, 1.016, 0.016, 0.984, 0.048, 0.952);
	CGContextAddLineToPoint(context, 0.55, 0.55); // Overlap under the crease to avoid a hairline gap.
	CGContextAddLineToPoint(context, 0.952, 0.048);
	CGContextAddCurveToPoint(context, 0.984, 0.016, 1.016, 0, 1.08, 0);
	CGContextClosePath(context);
	COFillPaper(context, page, 0.19, 0.52);
	CGContextAddPath(context, fold);
	COFillPaper(context, reverse, 0.50, 0.83);
	[papers setObject:paper forKey:key cost:paper.bytesPerRow * pixels];
	return paper;
}

static CGFloat COFoldSide(CGFloat edge)
{
	return MIN(edge * 0.45, MAX(44, edge * 0.235 + 20));
}

void CODrawCoverFold(NSRect cover, int pageCount, BOOL flipped)
{
	CGFloat edge = MIN(NSWidth(cover), NSHeight(cover));
	if (edge < 8) return;
	CGFloat side = COFoldSide(edge);
	CGFloat extent = side * 1.25; // Room for the soft edge around the raised tip.
	CGContextRef context = NSGraphicsContext.currentContext.CGContext;
	if (!context) return;
	CGAffineTransform transform = CGContextGetCTM(context);
	CGFloat scale = hypot(transform.a, transform.b);
	if (scale <= 0) return;
	NSInteger pixels = (NSInteger)ceil(extent * scale);
	extent = pixels / scale;
	CGImageRef paper = COFoldPaper(MIN(1024, pixels)).CGImage;
	if (!paper) return;

	CGContextSaveGState(context);
	CGContextTranslateCTM(context, NSMinX(cover), flipped ? NSMaxY(cover) : NSMinY(cover));
	if (flipped) CGContextScaleCTM(context, 1, -1);
	CGContextDrawImage(context, CGRectMake(0, 0, extent, extent), paper);
	if (pageCount > 0 && edge >= 84) CODrawCoverTotal(context, pageCount, side);
	CGContextRestoreGState(context);
}

CGFloat COCaptionHeight(CGFloat fontSize)
{
	return ceil(fontSize * 1.45);
}

// Center the visible mark, not the font's line box. In a small keycap a
// comma's tail must remain distinct from a period, in either coordinate system.
static void CODrawKeyLegend(unichar key, NSRect cap, CGFloat fontSize, NSColor *ink)
{
	NSString *label = [NSString stringWithFormat:@"%C", key];
	if (label.uppercaseString.length == 1) label = label.uppercaseString;
	BOOL punctuation = key == ',' || key == '.' || key == ';' || key == ':';
	NSFont *font = [NSFont systemFontOfSize:fontSize * (punctuation ? 1.5 : 0.91) weight:NSFontWeightSemibold];
	NSAttributedString *text = [[[NSAttributedString alloc] initWithString:label
		attributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:ink}] autorelease];
	CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef)text);
	CGRect bounds = CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds);
	if (!CGRectIsEmpty(bounds)) {
		CGFloat scale = MIN(1, MIN(NSWidth(cap) * 0.72 / CGRectGetWidth(bounds), NSHeight(cap) * 0.65 / CGRectGetHeight(bounds)));
		NSGraphicsContext *graphics = NSGraphicsContext.currentContext;
		CGContextRef context = graphics.CGContext;
		CGContextSaveGState(context);
		CGContextTranslateCTM(context, NSMidX(cap), NSMidY(cap));
		CGContextScaleCTM(context, scale, graphics.isFlipped ? -scale : scale);
		CGContextSetTextMatrix(context, CGAffineTransformIdentity);
		CGContextSetTextPosition(context, -CGRectGetMidX(bounds), -CGRectGetMidY(bounds));
		CTLineDraw(line, context);
		CGContextRestoreGState(context);
	}
	CFRelease(line);
}

static void CODrawCaptionWithKey(NSString *title, unichar key, NSRect bounds, CGFloat fontSize, NSColor *ink,
	BOOL selected, CGFloat keyAlpha, CGFloat keySpace)
{
	if ((!title.length && !key) || NSIsEmptyRect(bounds)) return;
	CGFloat height = MIN(NSHeight(bounds), COCaptionHeight(fontSize));
	CGFloat keyWidth = key || keySpace > 0 ? ceil(height * 1.1) : 0;
	if (keyWidth > NSWidth(bounds)) return;
	CGFloat gap = keyWidth && title.length ? ceil(fontSize * 0.45) : 0;
	CGFloat reserved = round((keyWidth + gap) * keySpace);
	NSFont *font = [NSFont systemFontOfSize:fontSize weight:selected ? NSFontWeightSemibold : NSFontWeightRegular];
	NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
	style.lineBreakMode = NSLineBreakByTruncatingMiddle;
	style.alignment = NSTextAlignmentCenter;
	NSDictionary *attributes = @{NSFontAttributeName:font, NSForegroundColorAttributeName:ink,
		NSParagraphStyleAttributeName:style};
	NSSize textSize = [title sizeWithAttributes:attributes];
	CGFloat textWidth = MIN(ceil(textSize.width), NSWidth(bounds) - reserved);
	// A lone ellipsis gives no information. Keep the key legible in a dense grid.
	if (textWidth < MIN(ceil(textSize.width), fontSize * 2.5)) textWidth = 0;
	CGFloat x = round(NSMidX(bounds) + (reserved - textWidth) / 2);
	// A truncated title can reach the left margin before the key has
	// completely faded. Keep the cap whole and clear of the text.
	if (key && keySpace < 1 && textWidth && gap) keyAlpha *= MIN(1, (x - NSMinX(bounds) - keyWidth) / gap);
	if (key && keyAlpha > 0) {
		CGContextRef context = NSGraphicsContext.currentContext.CGContext;
		if (keyAlpha < 1) {
			CGContextSaveGState(context);
			CGContextSetAlpha(context, keyAlpha);
		}
		CGFloat capX = textWidth ? MAX(NSMinX(bounds), x - keyWidth - gap) : round(NSMidX(bounds) - keyWidth / 2);
		NSRect cap = NSMakeRect(capX, round(NSMidY(bounds) - height / 2), keyWidth, height);
		NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(cap, 0.5, 0.5)
			xRadius:height * 0.21 yRadius:height * 0.21];
		BOOL number = key >= '1' && key <= '9';
		NSColor *text = ink;
		if (number) text = [ink colorUsingColorSpace:NSColorSpace.genericGrayColorSpace].whiteComponent > 0.5
			? NSColor.blackColor : NSColor.whiteColor;
		[[ink colorWithAlphaComponent:number ? 1 : 0.13] setFill];
		[path fill];
		[[text colorWithAlphaComponent:number ? 0.35 : 0.53] setStroke];
		[path stroke];
		CODrawKeyLegend(key, cap, fontSize, text);
		if (keyAlpha < 1) CGContextRestoreGState(context);
	}
	if (textWidth > 0) {
		[title drawInRect:NSMakeRect(x, round(NSMidY(bounds) - textSize.height / 2), textWidth, ceil(textSize.height))
			withAttributes:attributes];
	}
}

void CODrawCaption(NSString *title, unichar key, NSRect bounds, CGFloat fontSize, NSColor *ink, BOOL selected)
{
	CODrawCaptionWithKey(title, key, bounds, fontSize, ink, selected, 1, key ? 1 : 0);
}

static CGFloat COCoverFontSize(CGFloat width, BOOL selected)
{
	return MIN(selected ? 18 : 16, MAX(11, width * 0.044));
}

CGFloat COCoverLabelSpace(CGFloat width, BOOL selected)
{
	CGFloat gap = MIN(20, MAX(14, width * 0.05));
	return gap + COCaptionHeight(COCoverFontSize(width, selected));
}

// Only the artwork rotates. The paper, title and key stay in screen coordinates.
static void CODrawArtwork(NSImage *image, NSRect rect, int turns)
{
	if (turns) {
		[NSGraphicsContext saveGraphicsState];
		NSAffineTransform *rotation = [NSAffineTransform transform];
		[rotation translateXBy:NSMidX(rect) yBy:NSMidY(rect)];
		[rotation rotateByDegrees:90 * turns];
		[rotation concat];
		CGFloat w = turns % 2 ? NSHeight(rect) : NSWidth(rect);
		CGFloat h = turns % 2 ? NSWidth(rect) : NSHeight(rect);
		rect = NSMakeRect(-w / 2, -h / 2, w, h);
	}
	[image drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
	if (turns) [NSGraphicsContext restoreGraphicsState];
}

static NSRect COCoverCaptionRect(NSRect rect, CGFloat width, BOOL selected)
{
	return NSMakeRect(round(NSMidX(rect) - width / 2), round(NSMinY(rect) - COCoverLabelSpace(width, selected)),
		width, COCaptionHeight(COCoverFontSize(width, selected)));
}

void CODrawShelfCover(NSImage *image, COShelfArtwork artwork, int pageCount, NSRect rect, NSString *title, CGFloat width,
	unichar key, NSColor *ink, BOOL selected)
{
	if (NSIsEmptyRect(rect)) return;
	if (artwork.bitmap) {
		CGContextDrawImage(NSGraphicsContext.currentContext.CGContext, rect, artwork.bitmap);
	} else {
		CODrawArtwork(image, rect, 0);
	}
	if (!artwork.folder && title.length) CODrawCoverFold(rect, pageCount, NO);
	CODrawCaption(title, key, COCoverCaptionRect(rect, width, selected), COCoverFontSize(width, selected), ink, selected);
}

void CODrawPageOrCover(NSImage *image, COFolderPreview *folder, int pageCount, NSRect rect, NSString *title, unichar key,
	NSColor *ink, BOOL readFromLeft, int turns)
{
	if (!title.length) {
		CODrawArtwork(image, rect, turns);
		return;
	}
	CGFloat width = NSWidth(rect) * 0.96;
	CGFloat label = COCoverLabelSpace(width, NO) + 4;
	if (NSHeight(rect) > label + 8) {
		CGFloat height = NSHeight(rect);
		CGFloat h = MIN(height * 0.82, height - label - 4);
		CGFloat w = NSWidth(rect) * h / height;
		if (folder) {
			CGFloat scale = MIN(h, NSWidth(rect) * 0.92 / folder.size.width);
			w = scale * folder.size.width;
			h = scale;
		}
		CGFloat y = MAX(NSMinY(rect) + label, NSMidY(rect) + height * 0.035 - h / 2);
		NSRect inset = NSMakeRect(round(NSMidX(rect) - w / 2), round(y), floor(w), floor(h));
		if (NSIsEmptyRect(inset)) return;
		if (folder) [folder drawInRect:inset fallback:image readFromLeft:readFromLeft flipped:NO];
		else {
			CODrawArtwork(image, inset, turns);
			CODrawCoverFold(inset, pageCount, NO);
		}
		CODrawCaption(title, key, COCoverCaptionRect(inset, width, NO), COCoverFontSize(width, NO), ink, NO);
	} else if (folder) {
		[folder drawInRect:rect fallback:image readFromLeft:readFromLeft flipped:NO];
	} else {
		CODrawArtwork(image, rect, turns);
		CODrawCoverFold(rect, pageCount, NO);
	}
}

CGImageRef COShelfBitmap(NSSize size, CGFloat scale, void (^draw)(NSRect))
{
	if (size.width <= 0 || size.height <= 0) return NULL;
	NSInteger w = MAX(1, ceil(size.width * scale)), h = MAX(1, ceil(size.height * scale));
	NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
		bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
		bytesPerRow:0 bitsPerPixel:0] autorelease];
	NSGraphicsContext *graphics = rep ? [NSGraphicsContext graphicsContextWithBitmapImageRep:rep] : nil;
	if (!graphics.CGContext) return NULL;
	[NSGraphicsContext saveGraphicsState];
	NSGraphicsContext.currentContext = graphics;
	CGContextRef context = graphics.CGContext;
	CGContextClearRect(context, CGRectMake(0, 0, w, h));
	CGContextScaleCTM(context, w / size.width, h / size.height);
	draw((NSRect){NSZeroPoint, size});
	[NSGraphicsContext restoreGraphicsState];
	return rep.CGImage;
}

@implementation COShelfSlideLayer {
	CALayer *corner;
	CALayer *caption;
	NSString *captionTitle;
	NSColor *captionInk;
	unichar captionKey;
	CGFloat captionAlpha, captionSpace;
	BOOL captionSelected;
	int pageCount;
}

- (instancetype)init
{
	if ((self = [super init])) {
		corner = [CALayer layer];
		caption = [CALayer layer];
		[self addSublayer:corner];
		[self addSublayer:caption];
	}
	return self;
}

- (void)dealloc
{
	[captionTitle release];
	[captionInk release];
	[super dealloc];
}

- (void)layoutImage:(NSImage *)image artwork:(COShelfArtwork)artwork pages:(int)pages inRect:(NSRect)rect
	title:(NSString *)title width:(CGFloat)width key:(unichar)key keyAlpha:(CGFloat)keyAlpha keySpace:(CGFloat)keySpace
	ink:(NSColor *)ink selected:(BOOL)selected
{
	self.frame = rect;
	CGFloat scale = self.contentsScale;
	if (artwork.bitmap) {
		if (self.contents != (id)artwork.bitmap) self.contents = (id)artwork.bitmap;
	} else if (!self.contents) {
		// A PDF needs its page-specific drawing method.
		CGImageRef art = NULL;
		NSImageRep *rep = image.representations.firstObject;
		if ([rep isKindOfClass:NSBitmapImageRep.class] && MAX(rep.pixelsWide, rep.pixelsHigh) <= 4096)
			art = [(NSBitmapImageRep *)rep CGImage];
		if (!art) {
			CGFloat limit = MIN(scale, 1600 / MAX(NSWidth(rect), NSHeight(rect)));
			art = COShelfBitmap(rect.size, limit, ^(NSRect bounds) {
				CODrawArtwork(image, bounds, 0);
			});
		}
		self.contents = (id)art;
	}
	corner.hidden = artwork.folder || !title.length;
	if (!corner.hidden) {
		CGFloat edge = MIN(NSWidth(rect), NSHeight(rect));
		CGFloat extent = ceil(COFoldSide(edge) * 1.25);
		if (extent != NSWidth(corner.bounds) || pages != pageCount) {
			pageCount = pages;
			corner.frame = NSMakeRect(0, 0, extent, extent);
			corner.contents = (id)COShelfBitmap(corner.bounds.size, scale, ^(NSRect bounds) {
				CODrawCoverFold(NSMakeRect(0, 0, edge, edge), pages, NO);
			});
		}
	}
	// Moving the same label does not require another pass through Core Text.
	NSRect frame = NSOffsetRect(COCoverCaptionRect(rect, width, selected), -NSMinX(rect), -NSMinY(rect));
	BOOL sameSize = NSEqualSizes(frame.size, caption.bounds.size) && caption.contentsScale == scale;
	caption.frame = frame;
	if (sameSize && caption.contents && captionSelected == selected && captionKey == key &&
		captionAlpha == keyAlpha && captionSpace == keySpace && [captionInk isEqual:ink] &&
		(captionTitle == title || [captionTitle isEqualToString:title])) return;
	if (captionTitle != title) {
		[captionTitle release];
		captionTitle = [title copy];
	}
	if (captionInk != ink) {
		[captionInk release];
		captionInk = [ink retain];
	}
	captionSelected = selected;
	captionKey = key;
	captionAlpha = keyAlpha;
	captionSpace = keySpace;
	caption.contentsScale = scale;
	CGFloat fontSize = COCoverFontSize(width, selected);
	caption.contents = (id)COShelfBitmap(caption.bounds.size, scale, ^(NSRect bounds) {
		CODrawCaptionWithKey(title, key, bounds, fontSize, ink, selected, keyAlpha, keySpace);
	});
}

@end
