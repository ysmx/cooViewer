#import "COFolderPreview.h"
#import "COCoverDrawing.h"
#import "COImageLoader.h"

static const NSInteger COShelfTileLimit = 320;

@interface COFolderPreview ()
@property (nonatomic) NSNumber *itemCount;
@property (nonatomic, copy) NSArray<NSImage *> *samples;
@property (nonatomic) BOOL filtered;
@property (nonatomic, copy) NSArray<COImageSource *> *tiles;
// Pending and paused previews accept observers. A complete one is immutable.
@property (nonatomic) NSHashTable<NSView *> *observers;
@property (nonatomic, weak) NSOperation *operation;
@end

@implementation COFolderPreview {
	id _shelfImage;
	__weak NSImage *_shelfFallback;
	NSSize _shelfSize;
	CGFloat _shelfScale;
	BOOL _shelfReadFromLeft;
	NSImageInterpolation _shelfInterpolation;
}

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
	if ([_tiles isEqualToArray:tiles]) return;
	_tiles = [tiles copy];
	self.samples = [_tiles valueForKey:@"image"];
	_shelfImage = nil;
}

// The same raster travels from a side slot to the center and back. Keep
// one per preview, without extending the lifetime of a full-size cover.
- (CGImageRef)shelfImageAtSize:(NSSize)size scale:(CGFloat)scale fallback:(NSImage *)image
                  readFromLeft:(BOOL)ltr interpolation:(NSImageInterpolation)interpolation
{
	if (size.width <= 0 || size.height <= 0) return NULL;
	NSImage *fallback = _samples.count ? nil : image;
	// A complete mosaic contains at most three 320-pixel tiles across.
	scale = MIN(scale, 3 * COShelfTileLimit / MAX(size.width, size.height));
	if (!_shelfImage || !NSEqualSizes(size, _shelfSize) || _shelfScale != scale ||
		_shelfReadFromLeft != ltr || _shelfFallback != fallback || _shelfInterpolation != interpolation) {
		_shelfImage = (__bridge id)COShelfBitmap(size, scale, ^(NSRect rect) {
			NSGraphicsContext.currentContext.imageInterpolation = interpolation;
			[self drawInRect:rect fallback:fallback readFromLeft:ltr flipped:NO];
		});
		_shelfSize = size;
		_shelfScale = scale;
		_shelfReadFromLeft = ltr;
		_shelfFallback = fallback;
		_shelfInterpolation = interpolation;
	}
	return (__bridge CGImageRef)_shelfImage;
}

// Both views use the same sample sizes. The thumbnail list also measures
// the visible rows so partial previews can be centred like single images.
static NSSize COFolderTileSize(NSSize canvas, NSInteger count, CGFloat gap)
{
	NSInteger columns = MIN(count, 3), rows = count > 3 ? 2 : 1;
	CGFloat w = (canvas.width - gap * (columns - 1)) / columns;
	CGFloat h = (canvas.height - gap * (rows - 1)) / rows;
	if (count == 1) { w *= 0.65; h *= 0.89; }
	if (count == 2) { w *= 0.93; h *= 0.78; }
	if (count == 3) h *= 0.5;
	return NSMakeSize(w, h);
}

static NSSize COFitFolderSample(NSSize sample, NSSize tile)
{
	if (sample.width <= 0 || sample.height <= 0 || tile.width <= 0 || tile.height <= 0) return NSZeroSize;
	CGFloat scale = MIN(tile.width / sample.width, tile.height / sample.height);
	return NSMakeSize(MAX(1, floor(sample.width * scale)), MAX(1, floor(sample.height * scale)));
}

- (COFolderPreviewLayout)thumbnailLayoutInRect:(NSRect)rect fallback:(NSImage *)image readFromLeft:(BOOL)ltr flipped:(BOOL)flipped
{
	if (_filtered && !_samples.count) image = [NSImage imageNamed:NSImageNameFolder];
	COFolderPreviewLayout layout = {0};
	NSInteger count = _samples.count ? MIN(COFolderPreviewMaxSamples, _samples.count) : (image ? 1 : 0);
	if (!count || NSIsEmptyRect(rect)) return layout;

	CGFloat aspect = self.size.width;
	CGFloat height = MIN(NSHeight(rect), NSWidth(rect) / aspect);
	NSSize canvas = NSMakeSize(floor(height * aspect), floor(height));
	CGFloat gap = MIN(6, MAX(1, floor(canvas.width * 0.018)));
	NSSize tile = COFolderTileSize(canvas, count, gap);

	// Measure the actual rows first. The representative image, a partial
	// row and the completed mosaic all share the same centre.
	NSSize rows[2] = {0};
	for (NSInteger i = 0; i < count; i++) {
		NSImage *sample = _samples.count ? _samples[i] : image;
		NSSize size = COFitFolderSample(sample.size, tile);
		layout.tiles[i].size = size;
		NSSize *row = &rows[i / 3];
		row->width += size.width + (i % 3 ? gap : 0);
		row->height = MAX(row->height, size.height);
	}
	CGFloat span = rows[0].height + (count > 3 ? gap + rows[1].height : 0);
	CGFloat top = round(NSMidY(rect) - span / 2);
	for (NSInteger start = 0; start < count; start += 3) {
		NSSize row = rows[start / 3];
		CGFloat x = round(NSMidX(rect) - row.width / 2) + (ltr ? 0 : row.width);
		for (NSInteger i = start; i < MIN(count, start + 3); i++) {
			NSRect *sample = &layout.tiles[i];
			sample->origin.x = ltr ? x : x - NSWidth(*sample);
			CGFloat y = top + round((row.height - NSHeight(*sample)) / 2);
			sample->origin.y = flipped ? y : 2 * NSMidY(rect) - y - NSHeight(*sample);
			layout.bounds = NSUnionRect(layout.bounds, *sample);
			x += (ltr ? 1 : -1) * (NSWidth(*sample) + gap);
		}
		top += row.height + gap;
	}
	return layout;
}

- (void)drawLayout:(COFolderPreviewLayout)layout fallback:(NSImage *)image flipped:(BOOL)flipped
{
	if (_filtered && !_samples.count) image = [NSImage imageNamed:NSImageNameFolder];
	NSArray *items = _samples.count ? _samples : (image ? @[image] : @[]);
	for (NSInteger i = 0; i < MIN(COFolderPreviewMaxSamples, items.count); i++) {
		NSRect tile = layout.tiles[i];
		if (NSIsEmptyRect(tile)) continue;
		NSImage *sample = items[i];
		if (flipped) {
			[sample drawInRect:tile fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
		} else {
			[sample drawInRect:tile fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
		}
	}
}

- (void)drawInRect:(NSRect)rect fallback:(NSImage *)image readFromLeft:(BOOL)ltr flipped:(BOOL)flipped
{
	if (_filtered && !_samples.count) image = [NSImage imageNamed:NSImageNameFolder];
	NSInteger count = _samples.count ? MIN(COFolderPreviewMaxSamples, _samples.count) : (image ? 1 : 0);
	if (!count || NSIsEmptyRect(rect)) return;
	NSInteger columns = MIN(count, 3), rows = count > 3 ? 2 : 1;
	CGFloat gap = MIN(6, MAX(1, NSWidth(rect) * 0.018));
	NSSize tile = COFolderTileSize(rect.size, count, gap);
	COFolderPreviewLayout layout = {0};
	for (NSInteger i = 0; i < count; i++) {
		NSImage *sample = _samples.count ? _samples[i] : image;
		NSSize size = COFitFolderSample(sample.size, tile);
		CGFloat x = NSMidX(rect) + (ltr ? 1 : -1) * (i % columns - (columns - 1) / 2.0) * (tile.width + gap);
		CGFloat y = NSMidY(rect) + (flipped ? 1 : -1) * (i / columns - (rows - 1) / 2.0) * (tile.height + gap);
		layout.tiles[i] = NSMakeRect(round(x - size.width / 2), round(y - size.height / 2), size.width, size.height);
	}
	[self drawLayout:layout fallback:image flipped:flipped];
}

@end

@implementation COFolderPreviewCache {
	NSCache<NSArray *, COFolderPreview *> *_previews;
	NSMutableDictionary<NSArray *, COFolderPreview *> *_visibleShelf;
	NSOperationQueue *_queue;
	NSMutableDictionary<NSArray *, COFolderPreview *> *_loading;
}

- (instancetype)init
{
	if ((self = [super init])) {
		_previews = [NSCache new];
		_previews.countLimit = 24;
		_visibleShelf = [NSMutableDictionary new];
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
	[_visibleShelf removeAllObjects];
	[_previews removeAllObjects];
}

- (COFolderPreview *)previewForKey:(NSArray *)key
{
	return _loading[key] ?: _visibleShelf[key] ?: [_previews objectForKey:key];
}

- (NSArray<COImageSource *> *)shelfTilesForItem:(NSString *)item
{
	NSArray *key = @[item, @(COShelfTileLimit)];
	return [self previewForKey:key].tiles;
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
	if (view && ![view isKindOfClass:NSMatrix.class]) {
		for (NSArray *key in _visibleShelf.allKeys) {
			if (![paths containsObject:key.firstObject]) [_visibleShelf removeObjectForKey:key];
		}
	}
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
							 cover:(COImageSource *)cover query:(COSmartQuery *)query start:(BOOL)start
{
	if (!loader.listedFolders.count || index < 0 || index >= loader.itemCount) return nil;
	NSString *path = [loader itemNameAtIndex:index];
	if (![loader.listedFolders containsObject:path]) return nil;
	// A dense grid can keep hundreds of cells alive at once. Decode just
	// enough pixels for a tile, without lowering the resolution of the shelf.
	NSInteger limit = COShelfTileLimit;
	BOOL grid = [view isKindOfClass:NSMatrix.class];
	if (grid) {
		NSSize cell = [(NSMatrix *)view cellSize];
		CGFloat side = MAX(cell.width / 3, cell.height / 2) * MAX(1, view.window.backingScaleFactor);
		limit = MIN(COShelfTileLimit, MAX(48, ceil(side)));
	}
	NSArray *key = query ? @[path, @(limit), query] : @[path, @(limit)];
	COFolderPreview *preview = [self previewForKey:key];
	if (!preview) {
		preview = [[COFolderPreview alloc] initWithSamples:nil];
		[_previews setObject:preview forKey:key];
	}
	// Grid cells retain their own preview. The shelf draws directly, so its
	// visible row must survive NSCache eviction and a change of display order.
	if (view && !grid && start) _visibleShelf[key] = preview;
	preview.filtered = query != nil;
	preview.itemCount = [loader folderItemCountForItem:path];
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
				preview.itemCount = [loader folderItemCountForItem:path];
				for (NSView *observer in preview.observers) observer.needsDisplay = YES;
				if (finished) {
					[cache->_loading removeObjectForKey:key];
					[cache->_previews setObject:preview forKey:key];
					preview.observers = nil;
				}
			}];
		};
		// Keep the specific first sample across queueing and cache eviction.
		COImageSource *first = query ? nil : cover ?: [loader.requests recentSourceForItem:path];
		NSArray *row = preview.tiles;
		[load addExecutionBlock:^{
			@autoreleasepool {
				NSArray *tiles = [loader folderTilesAtPath:path cover:first pixelLimit:limit operation:request resuming:row query:query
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
