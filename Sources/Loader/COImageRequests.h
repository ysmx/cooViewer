#import <Cocoa/Cocoa.h>

@class COImageLoader, COPreviewCache;

// Disk work is ordered across all presentation surfaces. A higher priority
// applies to the next read, never to a second copy of a read already in flight.
typedef NS_ENUM(NSInteger, COReadPriority) {
	COReadAhead = NSOperationQueuePriorityVeryLow,
	COReadPreview = NSOperationQueuePriorityLow,
	COReadNeighbor = NSOperationQueuePriorityNormal,
	COReadVisible = NSOperationQueuePriorityHigh,
	COReadSelected = NSOperationQueuePriorityVeryHigh,
};

FOUNDATION_EXPORT NSArray *COFileVersion(NSString *path);
FOUNDATION_EXPORT NSImage *COImageForRendering(NSImage *image);

// A disk preview can fill a shelf slot but never substitute for an original.
@interface COStoredCover : NSImage
@property (nonatomic, readonly, copy) NSString *coverPath;
@end

@interface COImageSource : NSObject
+ (void)attachVersion:(NSArray *)version toImage:(NSImage *)image;
+ (NSArray *)versionOfImage:(NSImage *)image;
+ (void)attachCoverVersions:(NSArray<NSArray *> *)versions toImage:(NSImage *)image;
+ (instancetype)folderCover:(NSImage *)image path:(NSString *)path;
+ (instancetype)folderCover:(NSImage *)image path:(NSString *)path version:(NSArray *)version;
@property (nonatomic, readonly) NSImage *image;
@property (nonatomic, readonly) BOOL emptyBook;
@property (nonatomic, readonly) NSString *coverPath;
@property (nonatomic, readonly) NSArray *version, *coverVersion;
@property (nonatomic, readonly) NSArray<NSArray *> *coverVersions;
@property (nonatomic, readonly) NSSize originalSize;
@end

@interface COImageRequests : NSObject
- (instancetype)initWithLoader:(COImageLoader *)loader;
@property (nonatomic, strong) COPreviewCache *previewCache;
// Capture the cache generation when scheduling work, including queued slots.
- (NSBlockOperation *)newPreviewOperation;
// Called on consumer workers. Only retrieval uses the serial queue. Each
// consumer prepares its own bitmap after the shared original is ready.
- (NSValue *)thumbnailLayoutSizeForItem:(NSString *)path owner:(NSOperation *)owner;
- (COImageSource *)recentSourceForItem:(NSString *)item;
- (COImageSource *)sourceForItem:(NSString *)item priority:(COReadPriority)priority owner:(NSOperation *)owner;
- (COImageSource *)previewForItem:(NSString *)item pixels:(NSSize)pixels priority:(COReadPriority)priority owner:(NSOperation *)owner;
- (COImageSource *)shelfCoverForItem:(NSString *)item priority:(COReadPriority)priority owner:(NSOperation *)owner;
+ (void)enqueueRead:(NSOperation *)operation priority:(COReadPriority)priority;
+ (id)readWithPriority:(COReadPriority)priority owner:(NSOperation *)owner block:(id (^)(void))block;
@end
