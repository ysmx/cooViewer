#import "COFolderPreview.h"
#import "COImageLoader.h"

static const NSInteger COShelfTileLimit = 320;

@interface COFolderPreview ()
@property (nonatomic, copy) NSArray<NSImage *> *samples;
@property (nonatomic, copy) NSArray<COImageSource *> *tiles;
// Pending and paused previews accept observers. A complete one is immutable.
@property (nonatomic) NSHashTable<NSView *> *observers;
@property (nonatomic, weak) NSOperation *operation;
@end

@implementation COFolderPreview

- (instancetype)initWithSamples:(NSArray<NSImage *> *)samples
{
	if ((self = [super init])) {
		_samples = [samples copy];
		if (!samples) _observers = NSHashTable.weakObjectsHashTable;
	}
	return self;
}

- (NSSize)size
{
	BOOL portrait = YES, landscape = _samples.count > 0;
	for (NSImage *sample in _samples) {
		portrait &= sample.size.width < sample.size.height * 0.85;
		landscape &= sample.size.width > sample.size.height * 1.15;
	}
	return NSMakeSize(landscape ? 2.08 : portrait ? 1.02 : 1.52, 1);
}

- (void)setTiles:(NSArray<COImageSource *> *)tiles
{
	_tiles = [tiles copy];
	self.samples = [_tiles valueForKey:@"image"];
}

- (void)drawInRect:(NSRect)rect fallback:(NSImage *)image readFromLeft:(BOOL)ltr flipped:(BOOL)flipped
{
	NSArray *items = _samples.count ? _samples : (image ? @[image] : @[]);
	NSInteger count = MIN(6, items.count);
	if (!count || NSIsEmptyRect(rect)) return;
	NSInteger columns = MIN(count, 3), rows = count > 3 ? 2 : 1;
	CGFloat gap = MIN(6, MAX(1, NSWidth(rect) * 0.018));
	CGFloat w = (NSWidth(rect) - gap * (columns - 1)) / columns;
	CGFloat h = (NSHeight(rect) - gap * (rows - 1)) / rows;
	if (count == 1) { w *= 0.65; h *= 0.89; }
	if (count == 2) { w *= 0.93; h *= 0.78; }
	if (count == 3) h *= 0.5;
	if (w <= 0 || h <= 0) return;
	for (NSInteger i = 0; i < count; i++) {
		NSImage *sample = items[i];
		NSSize size = sample.size;
		if (size.width <= 0 || size.height <= 0) continue;
		CGFloat scale = MIN(w / size.width, h / size.height);
		CGFloat x = NSMidX(rect) + (ltr ? 1 : -1) * (i % columns - (columns - 1) / 2.0) * (w + gap);
		CGFloat y = NSMidY(rect) + (flipped ? 1 : -1) * (i / columns - (rows - 1) / 2.0) * (h + gap);
		CGFloat width = MAX(1, floor(size.width * scale)), height = MAX(1, floor(size.height * scale));
		NSRect tile = NSMakeRect(round(x - width / 2), round(y - height / 2), width, height);
		if (flipped) {
			[sample drawInRect:tile fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
		} else {
			[sample drawInRect:tile fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
		}
	}
}

@end

@implementation COFolderPreviewCache {
	NSCache<NSArray *, COFolderPreview *> *_previews;
	NSOperationQueue *_queue;
	NSMutableDictionary<NSArray *, COFolderPreview *> *_loading;
}

- (instancetype)init
{
	if ((self = [super init])) {
		_previews = [NSCache new];
		_previews.countLimit = 24;
		_loading = [NSMutableDictionary new];
		_queue = [NSOperationQueue new];
		_queue.maxConcurrentOperationCount = 2;
		_queue.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	return self;
}

- (void)clear
{
	[_queue cancelAllOperations];
	[_loading removeAllObjects];
	[_previews removeAllObjects];
}

- (NSArray<COImageSource *> *)shelfTilesForItem:(NSString *)item
{
	NSArray *key = @[item, @(COShelfTileLimit)];
	return (_loading[key] ?: [_previews objectForKey:key]).tiles;
}

- (void)storeTiles:(NSArray<COImageSource *> *)tiles forKey:(NSArray *)key complete:(BOOL)complete
{
	COFolderPreview *preview = [[COFolderPreview alloc] initWithSamples:nil];
	preview.tiles = tiles;
	if (complete) preview.observers = nil;
	[_previews setObject:preview forKey:key];
}

- (void)restoreShelfTiles:(NSArray<COImageSource *> *)tiles forItem:(NSString *)item complete:(BOOL)complete
{
	[self storeTiles:tiles forKey:@[item, @(COShelfTileLimit)] complete:complete];
}

- (void)cancelOutsidePaths:(NSSet<NSString *> *)paths inView:(NSView *)view
{
	for (NSArray *key in _loading.allKeys) {
		if ([paths containsObject:key.firstObject]) continue;
		COFolderPreview *preview = _loading[key];
		[preview.observers removeObject:view];
		if (!preview.observers.count) {
			[preview.operation cancel];
			[_loading removeObjectForKey:key];
			// Reject any late deliveries by identity, retaining only the reduced row.
			if (preview.tiles.count) [self storeTiles:preview.tiles forKey:key complete:NO];
			else [_previews removeObjectForKey:key];
		}
	}
}

- (COFolderPreview *)previewAtIndex:(int)index loader:(COImageLoader *)loader inView:(NSView *)view
							 cover:(COImageSource *)cover start:(BOOL)start
{
	if (!loader.listedFolders.count || index < 0 || index >= loader.itemCount) return nil;
	NSString *path = [loader itemNameAtIndex:index];
	if (![loader.listedFolders containsObject:path]) return nil;
	// A dense grid can keep hundreds of cells alive at once. Decode just
	// enough pixels for a tile, without lowering the resolution of the shelf.
	NSInteger limit = COShelfTileLimit;
	if ([view isKindOfClass:NSMatrix.class]) {
		NSSize cell = [(NSMatrix *)view cellSize];
		CGFloat side = MAX(cell.width / 3, cell.height / 2) * MAX(1, view.window.backingScaleFactor);
		limit = MIN(COShelfTileLimit, MAX(48, ceil(side)));
	}
	NSArray *key = @[path, @(limit)];
	COFolderPreview *preview = _loading[key] ?: [_previews objectForKey:key];
	if (!preview) {
		preview = [[COFolderPreview alloc] initWithSamples:nil];
		[_previews setObject:preview forKey:key];
	}
	// The worker can be released before the main queue accepts its last row.
	if (start && !_loading[key] && preview.observers) {
		NSBlockOperation *load = [loader.requests newPreviewOperation];
		preview.operation = load;
		_loading[key] = preview;
		__weak typeof(self) weakSelf = self;
		__weak NSBlockOperation *request = load;
		// Keep the representative cover while building a row, then publish
		// the remaining samples together to avoid resizing every tile six times.
		void (^publish)(NSArray *, BOOL) = ^(NSArray *tiles, BOOL finished) {
			[NSOperationQueue.mainQueue addOperationWithBlock:^{
				typeof(self) cache = weakSelf;
				if (!cache || cache->_loading[key] != preview) return;
				preview.tiles = tiles;
				for (NSView *observer in preview.observers) observer.needsDisplay = YES;
				if (finished) {
					[cache->_loading removeObjectForKey:key];
					[cache->_previews setObject:preview forKey:key];
					preview.observers = nil;
				}
			}];
		};
		// Keep the specific first sample across queueing and cache eviction.
		COImageSource *first = cover ?: [loader.requests recentSourceForItem:path];
		NSArray *row = preview.tiles;
		[load addExecutionBlock:^{
			@autoreleasepool {
				NSArray *tiles = [loader folderTilesAtPath:path cover:first pixelLimit:limit operation:request resuming:row
					progress:^(NSArray *ready) { publish(ready, NO); }];
				if (!request.cancelled) publish(tiles, YES);
			}
		}];
		[_queue addOperation:load];
	}
	if (view) [preview.observers addObject:view];
	return preview;
}

@end
