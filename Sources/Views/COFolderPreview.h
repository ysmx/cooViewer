#import <Cocoa/Cocoa.h>

@class COImageLoader, COImageSource;

// A folder remains one page. Only the view knows about these six samples.
@interface COFolderPreview : NSObject
@property (nonatomic, readonly) NSArray<NSImage *> *samples;
@property (nonatomic, readonly) NSSize size;
- (instancetype)initWithSamples:(NSArray<NSImage *> *)samples;
- (void)drawInRect:(NSRect)rect fallback:(NSImage *)image readFromLeft:(BOOL)ltr flipped:(BOOL)flipped;
@end

@interface COFolderPreviewCache : NSObject
- (NSArray<COImageSource *> *)shelfTilesForItem:(NSString *)item;
- (void)restoreShelfTiles:(NSArray<COImageSource *> *)tiles forItem:(NSString *)item complete:(BOOL)complete;
- (COFolderPreview *)previewAtIndex:(int)index loader:(COImageLoader *)loader inView:(NSView *)view
							 cover:(COImageSource *)cover start:(BOOL)start;
- (void)cancelOutsidePaths:(NSSet<NSString *> *)paths inView:(NSView *)view;
- (void)clear;
@end
