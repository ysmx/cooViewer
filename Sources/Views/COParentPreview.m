#import "COParentPreview.h"
#import "COCoverDrawing.h"
#import "Controller.h"
#import <Carbon/Carbon.h>

@interface COParentItem : NSObject
@property (nonatomic) NSImage *image;
@property (nonatomic) COFolderPreview *folder;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) int pageCount;
@end

@implementation COParentItem
@end

@implementation COParentListing {
	NSString *_child;
	NSDictionary *_archive;
	NSUserDefaults *_defaults;
	COImageLoader *_loader;
	NSUInteger _first;
}

- (instancetype)initWithChild:(NSString *)child archive:(NSDictionary *)archive defaults:(NSUserDefaults *)defaults
{
	if ((self = [super init])) {
		_child = [child copy];
		_archive = [archive copy];
		_defaults = defaults;
		_parentPath = archive[@"path"] ?: child.stringByDeletingLastPathComponent;
	}
	return self;
}

- (BOOL)prepareForOperation:(NSOperation *)operation
{
	if (operation.cancelled) return NO;
	_loader = _archive[@"owner"] ?: [COImageRequests readWithPriority:COReadPreview owner:operation block:^id{
		return [[COImageLoader alloc] initForParentPreview:self->_parentPath operation:operation];
	}];
	if (operation.cancelled || _loader.mode < 0 || _loader.showsEmptyPlaceholder) return NO;

	// The regular settings lookup can repair aliases and write preferences.
	// A preview reads a matching record only, without updating either history.
	NSDictionary *settings = nil;
	for (NSDictionary *record in [_defaults dictionaryForKey:@"BookSettings"].allValues) {
		if ([COReadingSequence settings:record matchLoader:_loader defaultRecursive:[_defaults boolForKey:@"ReadSubFolder"]] &&
			[record[@"temppath"] isEqual:_parentPath.precomposedStringWithCanonicalMapping]) {
			settings = record;
			break;
		}
	}
	NSInteger read = [settings[@"readMode"] ?: [_defaults objectForKey:@"ReadMode"] integerValue];
	_readFromLeft = read == 1 || read == 3;
	NSArray *entries = _loader.pathArray;
	NSUInteger index;
	if (_archive) {
		// The enclosing loader owns the extraction and already has its reading order.
		index = [_archive[@"page"] unsignedIntegerValue];
	} else {
		NSInteger sort = [settings[@"sortMode"] ?: [_defaults objectForKey:@"SortMode"] integerValue];
		BOOL descending = [settings[@"sortDescending"] ?: [_defaults objectForKey:@"SortDescending"] boolValue];
		[_loader applyInitialSort:sort descending:descending];
		NSString *normalized = _child.precomposedStringWithCanonicalMapping;
		index = [entries indexOfObjectPassingTest:^BOOL(NSString *entry, NSUInteger i, BOOL *stop) {
			return [entry.precomposedStringWithCanonicalMapping isEqual:normalized];
		}];
	}
	if (operation.cancelled || index >= entries.count) return NO;
	_first = index / 6 * 6;
	_selectedSlot = index - _first;
	_paths = [entries subarrayWithRange:NSMakeRange(_first, MIN(6, entries.count - _first))];
	return YES;
}

- (COParentItem *)itemAtSlot:(NSUInteger)slot operation:(NSOperation *)operation
{
	NSString *path = _paths[slot];
	COParentItem *item = [COParentItem new];
	int index = (int)(_first + slot);
	if ([_loader.listedFolders containsObject:path]) {
		NSArray *samples = [_loader folderSamplesAtPath:path cover:nil pixelLimit:240 operation:operation progress:nil];
		item.folder = [[COFolderPreview alloc] initWithSamples:samples];
	}
	if (!item.folder.samples.count && !operation.cancelled) {
		item.image = [_loader.requests previewForItem:path pixels:NSMakeSize(640, 640)
			priority:COReadPreview owner:operation].image ?: [NSImage imageNamed:@"broken"];
	}
	item.pageCount = [_loader coverPageCountAtIndex:index];
	if ([_loader isCoverAtIndex:index] || (_archive && slot == _selectedSlot))
		item.title = slot == _selectedSlot ? _child.lastPathComponent : path.lastPathComponent;
	return item;
}

@end

// Painted over the accessory view or thumbnail panel. It never becomes first
// responder and never changes the active grid, reading buffer or window order.
@interface COParentPreviewView : NSView
@property (nonatomic) COParentListing *listing;
@property (nonatomic) NSMutableDictionary<NSNumber *, COParentItem *> *items;
@end

@implementation COParentPreviewView

- (NSView *)hitTest:(NSPoint)point { return nil; }

- (void)drawRect:(NSRect)dirtyRect
{
	[[NSColor colorWithWhite:0.055 alpha:1] setFill];
	NSRectFill(self.bounds);
	CGFloat width = NSWidth(self.bounds), height = NSHeight(self.bounds);
	CGFloat font = MIN(17, MAX(11, floor(width / 76)));
	CGFloat header = MIN(height * 0.16, 4 * font);
	CODrawCaption(_listing.parentPath.lastPathComponent, 0,
		NSMakeRect(width * 0.05, height - header, width * 0.9, header), font,
		[NSColor colorWithWhite:0.78 alpha:1], NO);

	NSUInteger count = _listing.paths.count, columns = MIN(count, 3), rows = count > 3 ? 2 : 1;
	if (!count) return;
	CGFloat column = width * 0.92 / 3;
	CGFloat row = MIN((height - header) * 0.94 / rows, column * 1.22);
	CGFloat label = COCoverLabelSpace(column, YES);
	if (row <= label + 4) return;
	for (NSUInteger i = 0; i < count; i++) {
		COParentItem *item = _items[@(i)];
		NSSize size = item.folder ? item.folder.size : item.image.size;
		if (size.width <= 0 || size.height <= 0) continue;
		CGFloat dx = i % columns - (columns - 1) / 2.0;
		CGFloat x = width / 2 + (_listing.readFromLeft ? dx : -dx) * column;
		CGFloat y = (height - header) / 2 + ((rows - 1) / 2.0 - i / columns) * row;
		CGFloat scale = MIN(column * 0.88 / size.width, (row * 0.94 - label) / size.height);
		if (scale <= 0) continue;
		CGFloat w = floor(size.width * scale), h = floor(size.height * scale);
		NSRect art = NSMakeRect(round(x - w / 2), round(y + (label - h) / 2), w, h);
		BOOL selected = i == _listing.selectedSlot;
		CGContextRef context = NSGraphicsContext.currentContext.CGContext;
		CGContextSaveGState(context);
		CGContextSetAlpha(context, selected ? 1 : 0.32);
		CGContextBeginTransparencyLayer(context, NULL);
		if (item.title.length) {
			CGImageRef mosaic = [item.folder shelfImageAtSize:art.size scale:MAX(1, self.window.backingScaleFactor)
				fallback:item.image readFromLeft:_listing.readFromLeft interpolation:NSImageInterpolationDefault];
			COShelfArtwork artwork = { .bitmap = mosaic, .folder = item.folder != nil };
			CODrawShelfCover(item.image, artwork, item.pageCount, art, item.title, column * 0.94,
				0, NSColor.whiteColor, selected);
		} else {
			[item.image drawInRect:art];
		}
		CGContextEndTransparencyLayer(context);
		CGContextRestoreGState(context);
	}
}

@end

@implementation COParentPreview {
	__weak Controller *_controller;
	__weak NSWindow *_source;
	NSOperationQueue *_queue;
	NSBlockOperation *_request;
	COParentPreviewView *_view;
	NSTimer *_delay;
	id _monitor;
}

- (instancetype)initWithController:(Controller *)controller
{
	if ((self = [super init])) {
		_controller = controller;
		_queue = [NSOperationQueue new];
		_queue.maxConcurrentOperationCount = 1;
		_queue.qualityOfService = NSQualityOfServiceUserInitiated;
		__weak typeof(self) weakSelf = self;
		NSEventMask mask = NSEventMaskFlagsChanged | NSEventMaskKeyDown | NSEventMaskLeftMouseDown |
			NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown | NSEventMaskScrollWheel |
			NSEventMaskBeginGesture | NSEventMaskMagnify | NSEventMaskSwipe | NSEventMaskRotate;
		_monitor = [NSEvent addLocalMonitorForEventsMatchingMask:mask handler:^NSEvent *(NSEvent *event) {
			[weakSelf handleEvent:event];
			return event; // In particular, the viewer still owns ⌘↑ and all menu equivalents.
		}];
		for (NSString *name in @[NSApplicationWillResignActiveNotification, NSWindowDidResignKeyNotification,
								NSMenuDidBeginTrackingNotification]) {
			[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interrupted:) name:name object:nil];
		}
	}
	return self;
}

- (void)dealloc
{
	if (_monitor) [NSEvent removeMonitor:_monitor];
	[NSNotificationCenter.defaultCenter removeObserver:self];
	[self cancel];
}

- (void)interrupted:(NSNotification *)note
{
	if (![note.name isEqual:NSWindowDidResignKeyNotification] || note.object == _source) [self cancel];
}

- (void)cancel
{
	[_delay invalidate];
	_delay = nil;
	[_request cancel];
	_request = nil;
	[_view removeFromSuperview];
	_view = nil;
	_source = nil;
}

- (void)handleEvent:(NSEvent *)event
{
	if (_delay || _request) [self cancel];
	if (event.type != NSEventTypeFlagsChanged || (event.keyCode != kVK_Command && event.keyCode != kVK_RightCommand)) return;
	NSEventModifierFlags modifiers = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask & ~NSEventModifierFlagCapsLock;
	if (modifiers != NSEventModifierFlagCommand || NSEvent.pressedMouseButtons) return;
	NSWindow *key = NSApp.keyWindow;
	if (![_controller parentPreviewHostForWindow:key]) return;
	_source = key;
	__weak typeof(self) weakSelf = self;
	_delay = [NSTimer scheduledTimerWithTimeInterval:0.33 repeats:NO block:^(NSTimer *timer) {
		[weakSelf showIfHeld];
	}];
}

- (void)showIfHeld
{
	_delay = nil;
	if (!_source || NSApp.keyWindow != _source || ![_controller parentPreviewHostForWindow:_source]) return;
	COParentListing *listing = [_controller parentListing];
	if (!listing) return;
	_request = [_controller.readingSequence.loader.requests newPreviewOperation];
	__weak NSBlockOperation *weakRequest = _request;
	__weak typeof(self) weakSelf = self;
	[_request addExecutionBlock:^{
		@autoreleasepool {
			NSOperation *request = weakRequest;
			if (![listing prepareForOperation:request]) return;
			// Present the current child first. Neighbours can follow at their own pace.
			NSMutableIndexSet *remaining = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, listing.paths.count)];
			for (NSUInteger slot = listing.selectedSlot; remaining.count && !request.cancelled; slot = remaining.firstIndex) {
				[remaining removeIndex:slot];
				COParentItem *item = [listing itemAtSlot:slot operation:request];
				[NSOperationQueue.mainQueue addOperationWithBlock:^{
					[weakSelf present:item slot:slot listing:listing request:request];
				}];
			}
		}
	}];
	[_queue addOperation:_request];
}

- (void)present:(COParentItem *)item slot:(NSUInteger)slot listing:(COParentListing *)listing request:(NSOperation *)request
{
	if (_request != request || request.cancelled) return;
	NSView *host = [_controller parentPreviewHostForWindow:_source];
	if (!host || _source != NSApp.keyWindow) {
		[self cancel];
		return;
	}
	if (!_view) {
		_view = [[COParentPreviewView alloc] initWithFrame:host.bounds];
		_view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
		_view.listing = listing;
		_view.items = [NSMutableDictionary dictionary];
		[host addSubview:_view];
	}
	_view.items[@(slot)] = item;
	_view.needsDisplay = YES;
}

@end
