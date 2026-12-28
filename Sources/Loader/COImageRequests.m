#import "COImageRequests.h"
#import "COImageLoader.h"
#import "COSavedSearch.h"
#import "COPreviewCache.h"
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <sys/vnode.h>

NSImage *COImageForRendering(NSImage *image)
{
	return [image isKindOfClass:COPDFImage.class] ? [(COPDFImage *)image previewImage] : [image copy];
}

NSArray *COFileVersion(NSString *path)
{
	if (!path.length) return nil;
	// Opening a document can update com.apple.lastuseddate#PS and hence ctime.
	// Read identity and the data write generation together, even when a writer
	// restores the previous modification time after a same-size edit.
	struct attrlist attributes = {
		.bitmapcount = ATTR_BIT_MAP_COUNT,
		.commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_DEVID | ATTR_CMN_OBJTYPE |
			ATTR_CMN_CRTIME | ATTR_CMN_MODTIME | ATTR_CMN_GEN_COUNT | ATTR_CMN_FILEID,
		.fileattr = ATTR_FILE_DATALENGTH
	};
	// getattrlist packs requested attributes in bitmap order on 4-byte boundaries.
	struct __attribute__((packed, aligned(4))) {
		uint32_t length;
		attribute_set_t returned;
		dev_t device;
		fsobj_type_t type;
		struct timespec created, modified;
		uint32_t generation;
		uint64_t fileID;
		off_t size;
	} data;
	const char *name = path.fileSystemRepresentation;
	if (getattrlist(name, &attributes, &data, sizeof(data), FSOPT_ATTR_CMN_EXTENDED) == 0 &&
		data.length == sizeof(data) && data.returned.commonattr == attributes.commonattr &&
		data.returned.fileattr == attributes.fileattr && data.type == VREG) {
		return @[@(data.device), @(data.fileID), @(data.size), @(data.modified.tv_sec),
			@(data.modified.tv_nsec), @(data.generation), @(data.created.tv_sec), @(data.created.tv_nsec)];
	}

	// Retain conservative invalidation for directories and volumes without write generations.
	struct stat file;
	if (stat(name, &file) || !(S_ISREG(file.st_mode) || S_ISDIR(file.st_mode))) return nil;
	return @[@(file.st_dev), @(file.st_ino), @(file.st_size), @(file.st_mtimespec.tv_sec),
		@(file.st_mtimespec.tv_nsec), @(file.st_ctimespec.tv_sec), @(file.st_ctimespec.tv_nsec),
		@(file.st_birthtimespec.tv_sec), @(file.st_birthtimespec.tv_nsec)];
}

@interface COImageSource ()
@property (nonatomic, readwrite) NSImage *image;
@property (nonatomic, readwrite) BOOL emptyBook;
@property (nonatomic, readwrite, copy) NSString *coverPath;
@property (nonatomic, readwrite) NSArray *version, *coverVersion;
@property (nonatomic, readwrite, copy) NSArray<NSArray *> *coverVersions;
@property (nonatomic, readwrite) NSSize originalSize;
@end
@implementation COImageSource
// The page buffer, the shelf and the grid each outlive individual read
// requests. Keep only the immutable stamp on the actual decoded image.
static char COImageVersionKey, COCoverVersionsKey;

+ (void)attachVersion:(NSArray *)version toImage:(NSImage *)image
{
	if (version && image) objc_setAssociatedObject(image, &COImageVersionKey, version, OBJC_ASSOCIATION_COPY);
}

+ (NSArray *)versionOfImage:(NSImage *)image
{
	return objc_getAssociatedObject(image, &COImageVersionKey);
}

+ (void)attachCoverVersions:(NSArray<NSArray *> *)versions toImage:(NSImage *)image
{
	if (versions.count && image) objc_setAssociatedObject(image, &COCoverVersionsKey, versions, OBJC_ASSOCIATION_COPY);
}

+ (NSArray<NSArray *> *)coverVersionsOfImage:(NSImage *)image
{
	return objc_getAssociatedObject(image, &COCoverVersionsKey);
}

+ (instancetype)folderCover:(NSImage *)image path:(NSString *)path
{
	return [self folderCover:image path:path version:nil];
}
+ (instancetype)folderCover:(NSImage *)image path:(NSString *)path version:(NSArray *)version
{
	if (!image || !path) return nil;
	COImageSource *cover = [self new];
	cover.image = image;
	cover.coverPath = path;
	cover.coverVersion = version;
	return cover;
}
@end

@interface COStoredCover ()
@property (nonatomic, readwrite, copy) NSString *coverPath;
@end
@implementation COStoredCover
@end

@interface COSharedRead : NSObject
@property (nonatomic) NSBlockOperation *operation;
@property (nonatomic) NSMutableArray<NSOperation *> *owners;
@property (atomic) COImageSource *result;
@end
@implementation COSharedRead
@end

static NSString *COBackingPath(COImageLoader *loader, NSString *item)
{
	return loader.mode == COImageLoaderModeDirectory || loader.mode == COImageLoaderModeSavedSearch
		? item : loader.filePath;
}

// Only pixels and file versions go on disk. Resolve a folder cover's path
// from the current contents and never restore a reading position from here.
static const NSInteger COMaxPreviewSide = 4096;
static const NSInteger COShelfPreviewSide = 2048;
static const NSInteger COArchiveListingVersion = 1;

static BOOL COUsableSize(NSSize size)
{
	return size.width > 0 && size.height > 0 && size.width <= INT_MAX && size.height <= INT_MAX;
}

static NSDictionary *COPreviewRecord(NSBitmapImageRep *bitmap, NSSize size, COImageSource *source, int pages)
{
	if (!bitmap || !COUsableSize(size) || bitmap.pixelsWide > COMaxPreviewSide ||
		bitmap.pixelsHigh > COMaxPreviewSide) return nil;
	NSData *data = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
	if (!data.length) return nil;
	return @{@"png":data, @"width":@(size.width), @"height":@(size.height),
		@"version":source.version, @"candidates":source.coverVersions ?: @[], @"pages":@(pages),
		@"archiveListing":@(COArchiveListingVersion)};
}

static NSBitmapImageRep *COReadBitmap(NSData *data)
{
	if (![data isKindOfClass:NSData.class] || !data.length) return nil;
	CGImageSourceRef file = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
	if (!file) return nil;
	CGImageRef image = NULL;
	CFStringRef type = CGImageSourceGetType(file);
	if (type && CFEqual(type, CFSTR("public.png")) && CGImageSourceGetCount(file) == 1) {
		NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(file, 0, NULL));
		NSInteger w = [properties[(__bridge id)kCGImagePropertyPixelWidth] integerValue];
		NSInteger h = [properties[(__bridge id)kCGImagePropertyPixelHeight] integerValue];
		if (w > 0 && h > 0 && w <= COMaxPreviewSide && h <= COMaxPreviewSide &&
			CGImageSourceGetStatusAtIndex(file, 0) == kCGImageStatusComplete) {
			NSDictionary *options = @{(__bridge id)kCGImageSourceShouldCacheImmediately:@YES};
			image = CGImageSourceCreateImageAtIndex(file, 0, (__bridge CFDictionaryRef)options);
		}
	}
	CFRelease(file);
	if (!image) return nil;
	NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:image];
	CGImageRelease(image);
	return bitmap;
}

static COImageSource *CORestorePreview(NSDictionary *record, COImageLoader *loader, NSString *item,
									  BOOL shelf, COReadPriority priority, NSOperation *owner)
{
	if (!record || owner.cancelled || ![record[@"width"] isKindOfClass:NSNumber.class] ||
		![record[@"height"] isKindOfClass:NSNumber.class] || ![record[@"pages"] isKindOfClass:NSNumber.class]) return nil;
	NSSize size = NSMakeSize([record[@"width"] doubleValue], [record[@"height"] doubleValue]);
	if (!COUsableSize(size)) return nil;
	COImageSource *result = [COImageRequests readWithPriority:priority owner:owner block:^id{
		if ([loader.searchResults hasChangedHitAtPath:item]) return nil;
		NSArray *version = COFileVersion(COBackingPath(loader, item));
		if (![version isEqual:record[@"version"]] || (loader.documentVersion && ![version isEqual:loader.documentVersion])) return nil;
		COImageSource *preview = [COImageSource new];
		preview.version = version;
		if ([loader.listedFolders containsObject:item]) {
			preview.coverPath = [loader validatedPreviewPathsAtPath:item versions:record[@"candidates"]
				limit:1 operation:owner countItems:NO].firstObject;
			if (!preview.coverPath) return nil;
			preview.coverVersions = record[@"candidates"];
			preview.coverVersion = preview.coverVersions.lastObject;
		} else if (![@[] isEqual:record[@"candidates"]]) return nil;
		// Earlier listings counted Finder metadata. A folder may also have skipped
		// a readable archive before settling on a later cover.
		if (![record[@"archiveListing"] isEqual:@(COArchiveListingVersion)] &&
			(preview.coverVersions.count > 1 || [COImageLoader isArchivePath:preview.coverPath ?: item])) return nil;
		return preview;
	}];
	if (!result || owner.cancelled) return nil;
	NSBitmapImageRep *bitmap = COReadBitmap(record[@"png"]);
	if (!bitmap || owner.cancelled) return nil;
	result.originalSize = size;
	if (shelf) {
		COStoredCover *cover = [[COStoredCover alloc] initWithSize:size];
		cover.coverPath = result.coverPath;
		bitmap.size = size;
		result.image = cover;
	} else {
		result.image = [[NSImage alloc] initWithSize:NSMakeSize(bitmap.pixelsWide, bitmap.pixelsHigh)];
	}
	[result.image addRepresentation:bitmap];
	[COImageSource attachVersion:result.version toImage:result.image];
	int pages = [record[@"pages"] intValue];
	if (pages > 0 && !result.coverPath) [loader setCoverPageCount:pages forItem:item];
	return result;
}

@implementation COImageRequests {
	__weak COImageLoader *_loader;
	NSMutableDictionary<NSString *, COSharedRead *> *_pending;
	NSCache<NSString *, COImageSource *> *_recent;
	NSMutableDictionary<NSString *, NSArray *> *_layoutSizes;
}

- (instancetype)initWithLoader:(COImageLoader *)loader
{
	if ((self = [super init])) {
		_loader = loader;
		_previewCache = COPreviewCache.sharedCache;
		_pending = [NSMutableDictionary new];
		// A short handoff between the reader, shelf and reduced previews.
		// The reader's configured page cache remains separate.
		_recent = [NSCache new];
		_layoutSizes = [NSMutableDictionary new];
		_recent.countLimit = 8;
		_recent.totalCostLimit = 48 * 1024 * 1024;
	}
	return self;
}

- (NSBlockOperation *)newPreviewOperation
{
	NSBlockOperation *operation = [NSBlockOperation new];
	[self.previewCache generationForOperation:operation];
	return operation;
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
	NSLock *handoff = [NSLock new];
	__block id result;
	NSBlockOperation *read = [NSBlockOperation blockOperationWithBlock:^{
		@autoreleasepool {
			if (owner.cancelled) return;
			id value = block();
			[handoff lock];
			result = value;
			[handoff unlock];
		}
	}];
	[self enqueueRead:read priority:priority];
	[read waitUntilFinished];
	[handoff lock];
	id value = result;
	[handoff unlock];
	return owner.cancelled ? nil : value;
}

- (COImageSource *)readItem:(NSString *)item loader:(COImageLoader *)loader priority:(COReadPriority)priority
{
	if ([loader.searchResults hasChangedHitAtPath:item]) return nil;
	NSString *path = COBackingPath(loader, item);
	NSArray *version = COFileVersion(path);
	if (loader.documentVersion && ![version isEqual:loader.documentVersion]) return nil;
	COImageSource *source = [_recent objectForKey:item];
	if ([version isEqual:source.version] &&
		(!source.coverPath || [source.coverPath isEqual:[loader validatedPreviewPathsAtPath:item
			versions:source.coverVersions limit:1 operation:nil countItems:NO].firstObject])) return source;

	source = [COImageSource new];
	NSString *cover = nil;
	BOOL emptyBook = NO;
	source.image = [loader originalForItem:item coverPath:&cover emptyBook:&emptyBook];
	source.emptyBook = emptyBook;
	source.coverPath = cover;
	source.coverVersions = [COImageSource coverVersionsOfImage:source.image];
	source.coverVersion = source.coverVersions.lastObject;
	if (version && ![version isEqual:COFileVersion(path)]) return nil;
	// An empty listing is reusable, a failed decode is not. Only actual
	// page pixels carry the identity required for a file action.
	if (source.image || emptyBook) source.version = version;
	[COImageSource attachVersion:version toImage:source.image];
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

// Only the disk queue touches this cache. Keep dimensions independent of
// bitmap eviction and order, and validate loose images across relistings.
- (NSValue *)thumbnailLayoutSizeForItem:(NSString *)path owner:(NSOperation *)owner
{
	COImageLoader *loader = _loader;
	if (!loader) return nil;
	return [COImageRequests readWithPriority:COReadVisible owner:owner block:^id{
		NSArray *version = COFileVersion(COBackingPath(loader, path));
		if (loader.documentVersion && ![version isEqual:loader.documentVersion]) return nil;
		NSArray *entry = self->_layoutSizes[path];
		if ([version isEqual:entry.firstObject]) return entry.lastObject;
		NSImage *image = loader.usesDocumentPages ?
			[self readItem:path loader:loader priority:COReadVisible].image :
			[[NSImage alloc] initByReferencingFile:path];
		NSValue *size = [NSValue valueWithSize:image.size];
		if (version && !owner.cancelled && COUsableSize(size.sizeValue))
			self->_layoutSizes[path] = @[version, size];
		return size;
	}];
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

// The shelf can show a freshly decoded original immediately. Only the
// background encoder needs its reduced version. Grids already have a bitmap.
- (COImageSource *)previewForItem:(NSString *)item pixels:(NSSize)pixels shelf:(BOOL)shelf
						 priority:(COReadPriority)priority owner:(NSOperation *)owner
{
	COImageLoader *loader = _loader;
	if (!loader || !item.length || owner.cancelled || !COUsableSize(pixels)) return nil;
	COPreviewCache *cache = self.previewCache;
	NSObject *generation = [cache generationForOperation:owner];
	NSArray *key = nil;
	if (generation && [loader allowsPersistentPreviewForItem:item]) {
		key = @[@(loader.mode), COBackingPath(loader, item), item, @(pixels.width), @(pixels.height), @(shelf)];
		NSDictionary *record = [cache recordForKey:key generation:generation];
		COImageSource *hit = CORestorePreview(record, loader, item, shelf, priority, owner);
		if (hit && generation == cache.generation) return hit;
	}

	COImageSource *source = [self sourceForItem:item priority:priority owner:owner];
	if (!source || owner.cancelled || (!source.image && priority == COReadPreview)) return nil;
	COImageSource *result = source;
	if (!shelf) {
		result = [COImageSource new];
		NSSize size = NSZeroSize;
		result.image = [loader thumbnailForSource:source pixels:pixels originalSize:&size];
		result.originalSize = size;
		result.version = source.version;
		result.emptyBook = source.emptyBook;
		result.coverPath = source.coverPath;
		result.coverVersion = source.coverVersion;
		result.coverVersions = source.coverVersions;
		if (source.image) [COImageSource attachVersion:source.version toImage:result.image];
	}
	if (owner.cancelled) return nil;
	if (!key || !source.image || !source.version || !result.image ||
		(loader.documentVersion && ![loader.documentVersion isEqual:source.version]) ||
		([loader.listedFolders containsObject:item] && !source.coverVersion) ||
		![loader allowsPersistentPreviewForItem:source.coverPath ?: item]) return result;
	int pages = [loader coverPageCountForItem:item];
	if (shelf) {
		// Bound the number of retained originals to a shelf's worth.
		[cache storeForKey:key generation:generation cost:COShelfPreviewSide * COShelfPreviewSide * 4 produce:^NSDictionary *{
			NSSize size = NSZeroSize;
			NSImage *image = [loader thumbnailForSource:source pixels:pixels originalSize:&size];
			return COPreviewRecord((NSBitmapImageRep *)image.representations.firstObject, size, source, pages);
		}];
	} else {
		// The grid changes NSImage.size after this method returns. Keep
		// only the reduced pixels and metadata, never the original page.
		NSBitmapImageRep *bitmap = (NSBitmapImageRep *)result.image.representations.firstObject;
		if (![bitmap isKindOfClass:NSBitmapImageRep.class] || !bitmap.CGImage) return result;
		NSBitmapImageRep *snapshot = [[NSBitmapImageRep alloc] initWithCGImage:bitmap.CGImage];
		[cache storeForKey:key generation:generation cost:snapshot.bytesPerRow * snapshot.pixelsHigh produce:^NSDictionary *{
			return COPreviewRecord(snapshot, result.originalSize, result, pages);
		}];
	}
	return result;
}

- (COImageSource *)previewForItem:(NSString *)item pixels:(NSSize)pixels priority:(COReadPriority)priority owner:(NSOperation *)owner
{
	return [self previewForItem:item pixels:pixels shelf:NO priority:priority owner:owner];
}

- (COImageSource *)shelfCoverForItem:(NSString *)item priority:(COReadPriority)priority owner:(NSOperation *)owner
{
	return [self previewForItem:item pixels:NSMakeSize(COShelfPreviewSide, COShelfPreviewSide)
		shelf:YES priority:priority owner:owner];
}
@end
