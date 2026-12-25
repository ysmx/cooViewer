#import "COPDFImage.h"

@implementation COPDFImage {
	COPDFImageRep *_pdfRep;
}

- (instancetype)initWithPDFRep:(COPDFImageRep *)rep page:(int)page
{
	COPDFImageRep *representation = [rep representationForPage:page];
	if (!representation) {
		[self release];
		return nil;
	}
	if ((self = [super initWithSize:representation.size])) {
		_pdfRep = [representation retain];
		[self addRepresentation:representation];
	}
	return self;
}

- (void)dealloc
{
	[_pdfRep release];
	[super dealloc];
}

- (COPDFImage *)previewImage
{
	return [[[COPDFImage alloc] initWithPDFRep:_pdfRep page:(int)_pdfRep.currentPage] autorelease];
}

- (NSArray *)linkList
{
	return [_pdfRep linkListAtPage:_pdfRep.currentPage];
}

- (void)setSize:(NSSize)size
{
	// The logical page size is defined by the PDF.
}

- (NSSize)size
{
	return _pdfRep.size;
}

- (void)drawInRect:(NSRect)dstRect
{
	[self drawInRect:dstRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
}

- (void)drawInRect:(NSRect)dstRect fromRect:(NSRect)srcRect operation:(NSCompositingOperation)op fraction:(CGFloat)alpha
{
	if (NSIsEmptyRect(srcRect) || NSEqualRects(srcRect, (NSRect){NSZeroPoint, self.size})) {
		[_pdfRep drawInRect:dstRect];
	} else {
		[_pdfRep drawInRect:dstRect fromRect:srcRect operation:op fraction:alpha respectFlipped:NO hints:nil];
	}
}

- (void)drawAtPoint:(NSPoint)point fromRect:(NSRect)srcRect operation:(NSCompositingOperation)op fraction:(CGFloat)alpha
{
	NSSize size = NSIsEmptyRect(srcRect) ? self.size : srcRect.size;
	[self drawInRect:(NSRect){point, size} fromRect:srcRect operation:op fraction:alpha];
}

@end
