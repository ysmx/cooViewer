#import "COPDFImageRep.h"

@implementation COPDFImageRep {
	NSArray<NSArray *> *_linksByPage;
}

- (instancetype)initWithData:(NSData *)data
{
	if ((self = [super initWithData:data])) _documentData = [data copy];
	return self;
}

- (void)dealloc
{
	[_linksByPage release];
	[_documentData release];
	[super dealloc];
}

- (BOOL)drawInRect:(NSRect)rect
{
	[[NSColor whiteColor] set];
	NSRectFill(rect);
	return [super drawInRect:rect];
}

- (BOOL)drawInRect:(NSRect)dstSpacePortionRect fromRect:(NSRect)srcSpacePortionRect operation:(NSCompositingOperation)op fraction:(CGFloat)requestedAlpha respectFlipped:(BOOL)respectContextIsFlipped hints:(nullable NSDictionary *)hints
{
	[[NSColor whiteColor] set];
	NSRectFill(dstSpacePortionRect);
	return [super drawInRect:dstSpacePortionRect fromRect:srcSpacePortionRect operation:NSCompositingOperationSourceOver fraction:requestedAlpha respectFlipped:respectContextIsFlipped hints:hints];
}

- (NSInteger)pixelsWide { return self.size.width; }
- (NSInteger)pixelsHigh { return self.size.height; }

+ (instancetype)imageRepWithContentsOfFile:(NSString *)filename
{
	return [self imageRepWithContentsOfFile:filename error:NULL];
}

+ (instancetype)imageRepWithContentsOfFile:(NSString *)filename error:(NSError **)error
{
	NSData *data = [NSData dataWithContentsOfFile:filename options:0 error:error];
	if (!data) return nil;
	PDFDocument *pdf = data.length ? [[[PDFDocument alloc] initWithData:data] autorelease] : nil;
	NSUInteger count = pdf.isLocked ? 0 : pdf.pageCount;
	COPDFImageRep *rep = count && count <= INT_MAX ? [[[self alloc] initWithData:data] autorelease] : nil;
	if (!rep || rep.pageCount != (NSInteger)count) {
		if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain
			code:pdf.isLocked ? NSFileReadNoPermissionError : NSFileReadCorruptFileError
			userInfo:@{NSFilePathErrorKey:filename}];
		return nil;
	}

	NSMutableArray *linksByPage = [NSMutableArray arrayWithCapacity:count];
	for (NSUInteger i = 0; i < count; i++) {
		@autoreleasepool {
			PDFPage *page = [pdf pageAtIndex:i];
			if (!page) break;
			NSMutableArray *links = [NSMutableArray array];
			for (PDFAnnotation *annotation in page.annotations) {
				if (![annotation.type isEqualToString:@"Link"]) continue;
				NSURL *url = annotation.URL;
				if (url) [links addObject:@{@"rect":[NSValue valueWithRect:annotation.bounds], @"url":url}];
			}
			[linksByPage addObject:[NSArray arrayWithArray:links]];
		}
	}
	if (linksByPage.count != count) {
		if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError
			userInfo:@{NSFilePathErrorKey:filename}];
		return nil;
	}
	rep->_linksByPage = [linksByPage copy];
	rep->_encrypted = pdf.isEncrypted;
	return rep;
}

// NSPDFImageRep has one mutable page cursor. Share only immutable bytes and
// annotation values across the reader, spread measurements and previews.
- (COPDFImageRep *)representationForPage:(NSInteger)page
{
	if (page < 0 || !_documentData) return nil;
	COPDFImageRep *rep = [[[COPDFImageRep alloc] initWithData:_documentData] autorelease];
	if (!rep || page >= rep.pageCount) return nil;
	rep.currentPage = page;
	rep->_linksByPage = [_linksByPage retain];
	rep->_encrypted = _encrypted;
	return rep;
}

- (NSArray *)linkListAtPage:(NSInteger)page
{
	return page >= 0 && (NSUInteger)page < _linksByPage.count ? _linksByPage[page] : nil;
}

@end
