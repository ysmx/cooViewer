#import <Cocoa/Cocoa.h>

@class COImageLoader;

// A folder remains one page. Only the view knows about these six samples.
@interface COFolderPreview : NSObject
@property (nonatomic, readonly) NSArray<NSImage *> *samples;
@property (nonatomic, readonly) NSSize size;
- (instancetype)initWithSamples:(NSArray<NSImage *> *)samples;
- (void)drawInRect:(NSRect)rect fallback:(NSImage *)image readFromLeft:(BOOL)ltr flipped:(BOOL)flipped;
@end

@interface COFolderPreviewCache : NSObject
- (COFolderPreview *)previewAtIndex:(int)index loader:(COImageLoader *)loader inView:(NSView *)view;
- (void)clear;
@end
