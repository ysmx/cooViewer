#import "COFolderPreview.h"
#import "COImageLoader.h"

@interface COFolderPreview ()
@property (nonatomic, copy) NSArray<NSImage *> *samples;
@property (nonatomic) NSHashTable<NSView *> *observers;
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
}

- (instancetype)init
{
	if ((self = [super init])) {
		_previews = [NSCache new];
		_previews.countLimit = 24;
		_queue = [NSOperationQueue new];
		_queue.maxConcurrentOperationCount = 2;
		_queue.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	return self;
}

- (void)clear
{
	[_queue cancelAllOperations];
	[_previews removeAllObjects];
}

- (COFolderPreview *)previewAtIndex:(int)index loader:(COImageLoader *)loader inView:(NSView *)view
{
	if (!loader.listedFolders.count || index < 0 || index >= loader.itemCount) return nil;
	NSString *path = [loader itemNameAtIndex:index];
	if (![loader.listedFolders containsObject:path]) return nil;
	// A dense grid can keep hundreds of cells alive at once. Decode just
	// enough pixels for a tile, without lowering the resolution of the shelf.
	NSInteger limit = 320;
	if ([view isKindOfClass:NSMatrix.class]) {
		NSSize cell = [(NSMatrix *)view cellSize];
		CGFloat side = MAX(cell.width / 3, cell.height / 2) * MAX(1, view.window.backingScaleFactor);
		limit = MIN(320, MAX(48, ceil(side)));
	}
	NSArray *key = @[path, @(limit)];
	COFolderPreview *preview = [_previews objectForKey:key];
	if (!preview) {
		preview = [[COFolderPreview alloc] initWithSamples:nil];
		[_previews setObject:preview forKey:key];
		// Use paths, not mutable page indices. Evicted entries with no visible
		// cell, and requests for a previous book, can be discarded mid-load.
		__weak COFolderPreview *pending = preview;
		NSBlockOperation *load = [NSBlockOperation new];
		__weak NSBlockOperation *request = load;
		[load addExecutionBlock:^{
			@autoreleasepool {
				if (!pending) return;
				NSArray *samples = [loader folderSamplesAtPath:path pixelLimit:limit cancelled:^BOOL{
					return request.cancelled || !pending;
				}];
				if (request.cancelled) return;
				[NSOperationQueue.mainQueue addOperationWithBlock:^{
					COFolderPreview *result = pending;
					result.samples = samples;
					for (NSView *observer in result.observers) observer.needsDisplay = YES;
					result.observers = nil;
				}];
			}
		}];
		[_queue addOperation:load];
	}
	if (view) [preview.observers addObject:view];
	return preview;
}

@end
