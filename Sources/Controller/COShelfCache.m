#import "COShelfCache.h"
#import "COCoverDrawing.h"
#import "COFolderPreview.h"
#import "COImageLoader.h"

@interface COShelfEntry : NSObject
@property (nonatomic, copy) NSString *item;
@property (nonatomic) NSImage *image;
@property (nonatomic) COImageSource *source;
@property (nonatomic) id pdfCover;
@property (nonatomic) NSImageInterpolation interpolation;
@end

@implementation COShelfEntry
@end

@interface COSavedCover : NSObject
@property (nonatomic) COImageSource *source;
@property (nonatomic) int pages;
@property (nonatomic, copy) NSArray<COImageSource *> *tiles;
@property (nonatomic) BOOL complete;
@end

@implementation COSavedCover
@end

@interface COShelfSnapshot ()
@property (nonatomic, copy) NSString *root;
@property (nonatomic, copy) NSDictionary<NSString *, COSavedCover *> *covers;
@end

@implementation COShelfCache {
	NSMutableArray<COShelfEntry *> *_entries;
}

- (instancetype)init
{
	if ((self = [super init])) _entries = [NSMutableArray array];
	return self;
}

- (COShelfEntry *)entryForItem:(NSString *)item
{
	for (COShelfEntry *entry in _entries) if ([entry.item isEqual:item]) return entry;
	return nil;
}

- (NSImage *)imageForItem:(NSString *)item
{
	return [self entryForItem:item].image;
}

// One display raster per recent cover. Its lifetime follows the original,
// including a short reversal, but it never enters the reader's page cache.
- (CGImageRef)pdfCoverForImage:(NSImage *)image pixels:(NSSize)pixels interpolation:(NSImageInterpolation)interpolation
{
	for (COShelfEntry *entry in _entries) {
		if (entry.image != image) continue;
		CGImageRef bitmap = (__bridge CGImageRef)entry.pdfCover;
		if (!bitmap || CGImageGetWidth(bitmap) != pixels.width || CGImageGetHeight(bitmap) != pixels.height ||
			entry.interpolation != interpolation) {
			bitmap = COShelfBitmap(pixels, 1, ^(NSRect bounds) {
				NSGraphicsContext.currentContext.imageInterpolation = interpolation;
				[image drawInRect:bounds fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
			});
			entry.pdfCover = (__bridge id)bitmap;
			entry.interpolation = interpolation;
		}
		return bitmap;
	}
	return NULL;
}

- (COImageSource *)sourceForItem:(NSString *)item
{
	return [self entryForItem:item].source;
}

- (void)rememberImage:(NSImage *)image source:(COImageSource *)source forItem:(NSString *)item
{
	if (!image || image == [NSImage imageNamed:@"broken"]) return;
	COShelfEntry *entry = [self entryForItem:item];
	if (entry) [_entries removeObjectIdenticalTo:entry];
	if (entry.image != image) {
		entry = [COShelfEntry new];
		entry.item = item;
		entry.image = image;
	}
	if (source.image == image) entry.source = source;
	[_entries addObject:entry];
	// Keep the visible shelf plus a reversal of up to three steps.
	while (_entries.count > _visibleColumns + 3) [_entries removeObjectAtIndex:0];
}

- (void)keepOnlyItems:(NSArray<NSString *> *)items
{
	for (COShelfEntry *entry in [_entries copy]) {
		if (![items containsObject:entry.item]) [_entries removeObjectIdenticalTo:entry];
	}
}

- (COShelfSnapshot *)snapshotForLoader:(COImageLoader *)loader selection:(NSString *)selection
							  folders:(COFolderPreviewCache *)folders
{
	// An outgoing cover can still be chosen after the next shelf is committed.
	// Save the neighborhood of the book that opened.
	NSArray<NSString *> *items = loader.pathArray;
	NSUInteger index = [items indexOfObject:selection];
	if (index == NSNotFound) return nil;
	NSMutableDictionary *covers = [NSMutableDictionary dictionary];
	NSUInteger radius = _visibleColumns / 2;
	for (NSUInteger i = index > radius ? index - radius : 0; i <= index + radius && i < items.count; ++i) {
		NSString *item = items[i];
		COShelfEntry *entry = [self entryForItem:item];
		if (!entry) continue;
		COImageSource *source = entry.source ?: [loader.requests recentSourceForItem:item];
		if (!source.version || source.image != entry.image || ![loader allowsPersistentPreviewForItem:source.coverPath ?: item]) continue;
		COSavedCover *cover = [COSavedCover new];
		cover.source = source;
		cover.pages = [loader coverPageCountForItem:item];
		cover.tiles = [folders shelfTilesForItem:item];
		for (COImageSource *tile in cover.tiles) {
			if (!tile.coverVersion || ![loader allowsPersistentPreviewForItem:tile.coverPath]) {
				cover.tiles = nil;
				break;
			}
		}
		covers[item] = cover;
	}
	if (!covers.count) return nil;
	COShelfSnapshot *snapshot = [COShelfSnapshot new];
	snapshot.root = loader.filePath;
	snapshot.covers = covers;
	return snapshot;
}

@end

@implementation COShelfSnapshot

// Run on the disk queue during the parent open. Return a separate result so
// a cancelled navigation cannot consume or mutate the saved covers.
- (COShelfSnapshot *)validatedForLoader:(COImageLoader *)loader
{
	if (!loader.isBookShelf || ![_root isEqual:loader.filePath]) return nil;
	NSMutableDictionary *matches = [NSMutableDictionary dictionary];
	for (NSString *item in _covers) {
		COSavedCover *saved = _covers[item];
		COImageSource *source = saved.source;
		if (![loader.pathArray containsObject:item] || ![source.version isEqual:COFileVersion(item)]) continue;
		COSavedCover *cover = [COSavedCover new];
		cover.source = source;
		if ([loader.listedFolders containsObject:item]) {
			// One extra candidate detects a new tile in a previously short row.
			NSUInteger limit = MIN(6, saved.tiles.count + 1);
			NSArray *paths = [loader previewCandidatesAtPath:item limit:limit operation:nil];
			if (![source.coverPath isEqual:paths.firstObject] ||
				![source.coverVersion isEqual:COFileVersion(source.coverPath)]) continue;
			// A rewrite inside a folder may leave the folder's own timestamps intact.
			NSUInteger valid = 0;
			for (COImageSource *tile in saved.tiles) {
				if (valid >= paths.count || ![tile.coverPath isEqual:paths[valid]] ||
					![tile.coverVersion isEqual:(valid ? COFileVersion(tile.coverPath) : source.coverVersion)]) break;
				++valid;
			}
			if (valid == paths.count && valid == saved.tiles.count) {
				cover.tiles = saved.tiles;
				cover.complete = YES;
			} else if (valid >= 3) {
				cover.tiles = [saved.tiles subarrayWithRange:NSMakeRange(0, 3)];
			}
		} else {
			if (source.coverPath) continue;
			if (saved.pages) [loader setCoverPageCount:saved.pages forItem:item];
		}
		matches[item] = cover;
	}
	if (!matches.count) return nil;
	COShelfSnapshot *snapshot = [COShelfSnapshot new];
	snapshot.covers = matches;
	return snapshot;
}

- (void)restoreToCache:(COShelfCache *)cache folders:(COFolderPreviewCache *)folders
{
	for (NSString *item in _covers) {
		COSavedCover *cover = _covers[item];
		[cache rememberImage:cover.source.image source:cover.source forItem:item];
		if (cover.tiles.count) [folders restoreShelfTiles:cover.tiles forItem:item complete:cover.complete];
	}
}

@end
