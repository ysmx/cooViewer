#import <Cocoa/Cocoa.h>

@class COImageLoader, COImageSource, COSmartQuery;

enum { COFolderPreviewMaxSamples = 6 };

typedef struct {
	NSRect bounds;
	NSRect tiles[COFolderPreviewMaxSamples];
} COFolderPreviewLayout;

// A folder remains one page. Only the view knows about these six samples.
@interface COFolderPreview : NSObject
@property (nonatomic, readonly) NSArray<NSImage *> *samples;
@property (nonatomic, readonly) NSSize size;
@property (nonatomic, readonly) NSNumber *itemCount;
- (instancetype)initWithSamples:(NSArray<NSImage *> *)samples;
- (CGImageRef)shelfImageAtSize:(NSSize)size scale:(CGFloat)scale fallback:(NSImage *)image
                  readFromLeft:(BOOL)ltr interpolation:(NSImageInterpolation)interpolation;
- (void)drawInRect:(NSRect)rect fallback:(NSImage *)image readFromLeft:(BOOL)ltr flipped:(BOOL)flipped;
// The visible tiles form one centred image in a thumbnail slot.
- (COFolderPreviewLayout)thumbnailLayoutInRect:(NSRect)rect fallback:(NSImage *)image readFromLeft:(BOOL)ltr flipped:(BOOL)flipped;
- (void)drawLayout:(COFolderPreviewLayout)layout fallback:(NSImage *)image flipped:(BOOL)flipped;
@end

@interface COFolderPreviewCache : NSObject
- (NSArray<COImageSource *> *)shelfTilesForItem:(NSString *)item;
- (void)restoreShelfTiles:(NSArray<COImageSource *> *)tiles forItem:(NSString *)item complete:(BOOL)complete;
- (COFolderPreview *)previewAtIndex:(int)index loader:(COImageLoader *)loader inView:(NSView *)view
							 cover:(COImageSource *)cover query:(COSmartQuery *)query start:(BOOL)start;
- (void)cancelOutsidePaths:(NSSet<NSString *> *)paths inView:(NSView *)view;
- (void)clear;
@end
