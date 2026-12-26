#import <Cocoa/Cocoa.h>

@class COFolderPreviewCache, COImageLoader, COImageSource, COShelfSnapshot;

// Created on the cover queue before the image reaches a layer.
@interface COShelfRaster : NSObject
+ (instancetype)prepareImage:(NSImage *)image bounds:(NSSize)bounds scale:(CGFloat)scale interpolation:(NSImageInterpolation)interpolation;
@end

// Artwork only. A hit does not make an offscreen book a selection target.
@interface COShelfCache : NSObject
@property (nonatomic) NSUInteger visibleColumns;
- (NSImage *)imageForItem:(NSString *)item;
- (CGImageRef)bitmapForImage:(NSImage *)image pixelBounds:(NSSize)bounds interpolation:(NSImageInterpolation)interpolation;
- (COImageSource *)sourceForItem:(NSString *)item;
- (void)rememberImage:(NSImage *)image source:(COImageSource *)source raster:(COShelfRaster *)raster forItem:(NSString *)item;
- (void)keepOnlyItems:(NSArray<NSString *> *)items;
- (COShelfSnapshot *)snapshotForLoader:(COImageLoader *)loader selection:(NSString *)selection
							  folders:(COFolderPreviewCache *)folders;
@end

// One parent shelf, detached from its loader, views and reading positions.
@interface COShelfSnapshot : NSObject
- (COShelfSnapshot *)validatedForLoader:(COImageLoader *)loader;
- (void)restoreToCache:(COShelfCache *)cache folders:(COFolderPreviewCache *)folders;
@end
