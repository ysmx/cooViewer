#import <Cocoa/Cocoa.h>

@class COFolderPreviewCache, COImageLoader, COImageSource, COShelfSnapshot;

// Artwork only. A hit does not make an offscreen book a selection target.
@interface COShelfCache : NSObject
@property (nonatomic) NSUInteger visibleColumns;
- (NSImage *)imageForItem:(NSString *)item;
- (CGImageRef)pdfCoverForImage:(NSImage *)image pixels:(NSSize)pixels interpolation:(NSImageInterpolation)interpolation;
- (COImageSource *)sourceForItem:(NSString *)item;
- (void)rememberImage:(NSImage *)image source:(COImageSource *)source forItem:(NSString *)item;
- (void)keepOnlyItems:(NSArray<NSString *> *)items;
- (COShelfSnapshot *)snapshotForLoader:(COImageLoader *)loader selection:(NSString *)selection
							  folders:(COFolderPreviewCache *)folders;
@end

// One parent shelf, detached from its loader, views and reading positions.
@interface COShelfSnapshot : NSObject
- (COShelfSnapshot *)validatedForLoader:(COImageLoader *)loader;
- (void)restoreToCache:(COShelfCache *)cache folders:(COFolderPreviewCache *)folders;
@end
