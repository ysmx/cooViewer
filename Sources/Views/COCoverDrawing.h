#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "COFolderPreview.h"

@class COReadingPosition;

// The shelf, thumbnail grid and parent preview describe the same kinds of items.
NSString *COCoverAccessibilityLabel(NSString *name, BOOL folder, BOOL cover);
NSString *COPositionKeyHelp(unichar key);
NSString *COPageAccessibilityLabel(COReadingPosition *position, COReadingPosition *paired);

// Draw over the artwork, in the coordinate system of the host view.
void CODrawCoverFold(NSRect cover, int pageCount, BOOL flipped);
CGFloat COCaptionHeight(CGFloat fontSize);
void CODrawCaption(NSString *title, NSNumber *itemCount, unichar key, NSRect bounds, CGFloat fontSize, NSColor *ink, BOOL selected);
CGFloat COCoverLabelSpace(CGFloat width, BOOL selected);
// Match the resting geometry on the cover queue and on the main thread.
NSSize COShelfFittedSize(NSSize size, NSSize bounds, CGFloat factor);
CGFloat COShelfBitmapScale(NSSize size, CGFloat density);
CGImageRef COShelfBitmap(NSSize size, CGFloat scale, void (^draw)(NSRect));
// Both a PDF and a folder can have prepared pixels. Only books have a fold.
typedef struct {
	CGImageRef bitmap;
	BOOL folder;
	__unsafe_unretained NSNumber *itemCount;
	CGFloat foldRenderEdge; // Use the center resolution while zooming.
} COShelfArtwork;
void CODrawShelfCover(NSImage *image, COShelfArtwork artwork, int pageCount, NSRect rect, NSString *title, CGFloat labelWidth,
	unichar key, NSColor *ink, BOOL selected);
void CODrawPageOrCover(NSImage *image, COFolderPreview *folder, int pageCount, NSRect page, NSString *title, unichar key,
	NSColor *ink, BOOL readFromLeft, int turns);

// A visible cover keeps its layer across movement and rest.
@interface COShelfSlideLayer : CALayer
- (void)layoutImage:(NSImage *)image artwork:(COShelfArtwork)artwork pages:(int)pages inRect:(NSRect)rect
	title:(NSString *)title width:(CGFloat)width key:(unichar)key keyAlpha:(CGFloat)keyAlpha keySpace:(CGFloat)keySpace
	ink:(NSColor *)ink selected:(BOOL)selected;
@end
