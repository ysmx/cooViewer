#import "COImageRequests.h"
#import "COImageLoader.h"
#include <sys/stat.h>

NSImage *COImageForRendering(NSImage *image)
{
	return [image isKindOfClass:COPDFImage.class] ? [(COPDFImage *)image previewImage] : [image copy];
}

NSArray *COFileVersion(NSString *path)
{
	struct stat file;
	if (!path.length || stat(path.fileSystemRepresentation, &file) || !(S_ISREG(file.st_mode) || S_ISDIR(file.st_mode))) return nil;
	return @[@(file.st_dev), @(file.st_ino), @(file.st_size), @(file.st_mtimespec.tv_sec),
		@(file.st_mtimespec.tv_nsec), @(file.st_ctimespec.tv_sec), @(file.st_ctimespec.tv_nsec)];
}

@interface COImageSource ()
@property (nonatomic, readwrite) NSImage *image;
@property (nonatomic, readwrite, copy) NSString *coverPath;
@property (nonatomic, readwrite) NSArray *version, *coverVersion;
@end
@implementation COImageSource
+ (instancetype)folderCover:(NSImage *)image path:(NSString *)path
{
	if (!image || !path) return nil;
	COImageSource *cover = [self new];
	cover.image = image;
	cover.coverPath = path;
	return cover;
}
@end

@interface COSharedRead : NSObject
@property (nonatomic) NSBlockOperation *operation;
@property (nonatomic) NSMutableArray<NSOperation *> *owners;
@property (nonatomic) COImageSource *result;
@end
@implementation COSharedRead
@end

@implementation COImageRequests {
	__weak COImageLoader *_loader;
	NSMutableDictionary<NSString *, COSharedRead *> *_pending;
	NSCache<NSString *, COImageSource *> *_recent;
}

- (instancetype)initWithLoader:(COImageLoader *)loader
{
	if ((self = [super init])) {
		_loader = loader;
		_pending = [NSMutableDictionary new];
		// A short handoff between the reader, shelf and reduced previews.
		// The reader's configured page cache remains separate.
		_recent = [NSCache new];
		_recent.countLimit = 8;
		_recent.totalCostLimit = 48 * 1024 * 1024;
	}
	return self;
}

+ (NSOperationQueue *)disk
{
	static NSOperationQueue *disk;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		disk = [NSOperationQueue new];
		disk.name = @"cooViewer.disk";
		disk.maxConcurrentOperationCount = 1;
		disk.qualityOfService = NSQualityOfServiceUserInitiated;
	});
	return disk;
}

+ (void)enqueueRead:(NSOperation *)operation priority:(COReadPriority)priority
{
	operation.queuePriority = (NSOperationQueuePriority)priority;
	[self.disk addOperation:operation];
}

+ (id)readWithPriority:(COReadPriority)priority owner:(NSOperation *)owner block:(id (^)(void))block
{
	if (owner.cancelled) return nil;
	if (NSOperationQueue.currentQueue == self.disk) return block();
	__block id result;
	NSBlockOperation *read = [NSBlockOperation blockOperationWithBlock:^{
		@autoreleasepool {
			if (!owner.cancelled) result = block();
		}
	}];
	[self enqueueRead:read priority:priority];
	[read waitUntilFinished];
	return result;
}

- (COImageSource *)readItem:(NSString *)item loader:(COImageLoader *)loader priority:(COReadPriority)priority
{
	NSString *path = loader.mode == COImageLoaderModeDirectory || loader.mode == COImageLoaderModeSavedSearch
		? item : loader.filePath;
	NSArray *version = COFileVersion(path);
	COImageSource *source = [_recent objectForKey:item];
	if ([version isEqual:source.version] &&
		(!source.coverPath || [source.coverVersion isEqual:COFileVersion(source.coverPath)])) return source;

	source = [COImageSource new];
	NSString *cover = nil;
	source.image = [loader originalForItem:item coverPath:&cover];
	source.coverPath = cover;
	source.coverVersion = COFileVersion(cover);
	source.version = version;
	if (version && ![version isEqual:COFileVersion(path)]) return nil;
	// Extra mosaic tiles live only as reduced bitmaps. Do not let five
	// full-size samples per folder evict the foreground pages and covers.
	BOOL folder = [loader.listedFolders containsObject:item];
	if (priority == COReadPreview && !folder) return source;
	if (source.image && version && (!folder || source.coverVersion)) {
		NSUInteger cost = 0;
		if (![source.image isKindOfClass:COPDFImage.class]) {
			NSImageRep *rep = source.image.representations.firstObject;
			cost = (NSUInteger)MAX(1, rep.pixelsWide) * MAX(1, rep.pixelsHigh) * 4;
		}
		[_recent setObject:source forKey:item cost:cost];
	}
	return source;
}

// Same-session handoff for navigation. Thumbnails and exact jumps check
// file versions separately, even if the reader still has the bitmap.
- (COImageSource *)recentSourceForItem:(NSString *)item
{
	return [_recent objectForKey:item];
}

- (COImageSource *)sourceForItem:(NSString *)item priority:(COReadPriority)priority owner:(NSOperation *)owner
{
	COImageLoader *loader = _loader;
	if (!loader || owner.cancelled || !item) return nil;
	if (NSOperationQueue.currentQueue == COImageRequests.disk) return [self readItem:item loader:loader priority:priority];
	COSharedRead *read;
	@synchronized (_pending) {
		read = _pending[item];
		if (!read) {
			read = [COSharedRead new];
			read.owners = [NSMutableArray array];
			_pending[item] = read;
			__weak COSharedRead *weakRead = read;
			read.operation = [NSBlockOperation blockOperationWithBlock:^{
				@autoreleasepool {
					COSharedRead *task = weakRead;
					@synchronized (self->_pending) {
						BOOL needed = NO;
						for (NSOperation *client in task.owners) {
							if (!client.cancelled) { needed = YES; break; }
						}
						if (!needed) {
							[self->_pending removeObjectForKey:item];
							return;
						}
					}
					// An executing read may still be adopted by a new selection.
					task.result = [self readItem:item loader:loader priority:(COReadPriority)task.operation.queuePriority];
					@synchronized (self->_pending) { [self->_pending removeObjectForKey:item]; }
				}
			}];
			[COImageRequests enqueueRead:read.operation priority:priority];
		} else if (read.operation.queuePriority < (NSOperationQueuePriority)priority) {
			read.operation.queuePriority = (NSOperationQueuePriority)priority;
		}
		[read.owners addObject:owner ?: [NSOperation new]];
	}
	[read.operation waitUntilFinished];
	return owner.cancelled ? nil : read.result;
}
@end
