#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "COFolderPreview.h"

// Draw over the artwork, in the coordinate system of the host view.
void CODrawCoverFold(NSRect cover, int pageCount, BOOL flipped);
CGFloat COCaptionHeight(CGFloat fontSize);
void CODrawCaption(NSString *title, unichar key, NSRect bounds, CGFloat fontSize, NSColor *ink, BOOL selected);
CGFloat COCoverLabelSpace(CGFloat width, BOOL selected);
void CODrawShelfCover(NSImage *image, COFolderPreview *folder, int pageCount, NSRect rect, NSString *title, CGFloat labelWidth,
	unichar key, NSColor *ink, BOOL readFromLeft, BOOL selected);
void CODrawPageOrCover(NSImage *image, COFolderPreview *folder, int pageCount, NSRect page, NSString *title, unichar key,
	NSColor *ink, BOOL readFromLeft, int turns);

// Temporary, unfiltered artwork in the image view's coordinate system.
@interface COShelfSlideLayer : CALayer
- (void)layoutImage:(NSImage *)image folder:(COFolderPreview *)folder pages:(int)pages inRect:(NSRect)rect
	title:(NSString *)title width:(CGFloat)width key:(unichar)key keyAlpha:(CGFloat)keyAlpha
	ink:(NSColor *)ink readFromLeft:(BOOL)ltr selected:(BOOL)selected;
@end
