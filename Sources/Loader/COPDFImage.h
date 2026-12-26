#import <Cocoa/Cocoa.h>
#import "COPDFImageRep.h"

@interface COPDFImage : NSImage
- (instancetype)initWithPDFRep:(COPDFImageRep *)rep page:(int)page;
- (COPDFImage *)previewImage;
- (NSArray *)linkList;
@end
