#import <Cocoa/Cocoa.h>

@class COImageLoader;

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

@interface COImageSource : NSObject
+ (instancetype)folderCover:(NSImage *)image path:(NSString *)path;
@property (nonatomic, readonly) NSImage *image;
@property (nonatomic, readonly) NSString *coverPath;
@property (nonatomic, readonly) NSArray *version, *coverVersion;
@end

@interface COImageRequests : NSObject
- (instancetype)initWithLoader:(COImageLoader *)loader;
// Called on consumer workers. Only retrieval uses the serial queue. Each
// consumer prepares its own bitmap after the shared original is ready.
- (COImageSource *)recentSourceForItem:(NSString *)item;
- (COImageSource *)sourceForItem:(NSString *)item priority:(COReadPriority)priority owner:(NSOperation *)owner;
+ (void)enqueueRead:(NSOperation *)operation priority:(COReadPriority)priority;
+ (id)readWithPriority:(COReadPriority)priority owner:(NSOperation *)owner block:(id (^)(void))block;
@end
