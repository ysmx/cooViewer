#import "COParentPreview.h"
#import "COReadingNavigationInternal.h"
#import "COCoverDrawing.h"
#import "Controller.h"
#import "COSavedSearch.h"
#import <Carbon/Carbon.h>

@interface COParentItem : NSObject
@property (nonatomic) NSImage *image;
@property (nonatomic) COFolderPreview *folder;
@property (nonatomic, copy) NSString *title;
@property (nonatomic) int pageCount;
@property (nonatomic) BOOL book;
@property (nonatomic) NSNumber *itemCount;
@end

@implementation COParentItem
@end

@implementation COParentListing {
	NSString *_child;
	NSDictionary *_archive;
	COFolderOrder *_order;
	COImageLoader *_loader;
	NSUInteger _first;
}

- (instancetype)initWithChild:(NSString *)child archive:(NSDictionary *)archive order:(COFolderOrder *)order
{
	if ((self = [super init])) {
		_child = [child copy];
		_archive = [archive copy];
		_order = order;
		_parentPath = archive[@"path"] ?: child.stringByDeletingLastPathComponent;
	}
	return self;
}

- (instancetype)initWithChild:(NSString *)child searchRoute:(COSearchRoute *)route
{
	if ((self = [super init])) {
		_child = [route selectionForItem:child photos:NO];
		_parentPath = route.results.path;
		_loader = route.listing;
		_readFromLeft = route.settings.readMode & 1;
	}
	return self;
}

- (BOOL)prepareForOperation:(NSOperation *)operation
{
	if (operation.cancelled) return NO;
	_loader = _loader ?: _archive[@"owner"] ?: [COImageRequests readWithPriority:COReadPreview owner:operation block:^id{
		return [[COImageLoader alloc] initForParentPreview:self->_parentPath operation:operation];
	}];
	if (operation.cancelled || _loader.mode < 0) return NO;
	if (_loader.showsEmptyPlaceholder) {
		if (!_loader.searchResults) return NO;
		_paths = @[];
		_selectedSlot = NSNotFound;
		return YES;
	}

	if (_order) _readFromLeft = _order.readFromLeft;
	NSArray *entries = _loader.pathArray;
	NSUInteger index;
	if (_archive) {
		// The enclosing loader owns the extraction and already has its reading order.
		index = [_archive[@"page"] unsignedIntegerValue];
	} else {
		if (_order) entries = [_order orderedPaths:entries];
		NSString *normalized = _child.precomposedStringWithCanonicalMapping;
		index = [entries indexOfObjectPassingTest:^BOOL(NSString *entry, NSUInteger i, BOOL *stop) {
			return [entry.precomposedStringWithCanonicalMapping isEqual:normalized];
		}];
		if (_order.smartQuery && index != NSNotFound) {
			entries = [_order visiblePaths:entries index:&index unknown:&_unknownCount operation:operation];
			if (!entries || operation.cancelled) return NO;
			if (!entries.count) {
				_paths = @[];
				_selectedSlot = NSNotFound;
				return YES;
			}
			index = MIN(index, entries.count - 1);
		}
	}
	if (operation.cancelled || index >= entries.count) return NO;
	_first = index / 6 * 6;
	_selectedSlot = index - _first;
	_paths = [entries subarrayWithRange:NSMakeRange(_first, MIN(6, entries.count - _first))];
	return YES;
}

- (NSString *)parentAccessibilityLabel
{
	NSString *format = _archive ? NSLocalizedString(@"AX.ParentBook", @"") : NSLocalizedString(@"AX.ParentFolder", @"");
	return [NSString stringWithFormat:format, COBookDisplayName(_parentPath)];
}

- (COParentItem *)itemAtSlot:(NSUInteger)slot operation:(NSOperation *)operation
{
	NSString *path = _paths[slot];
	COParentItem *item = [COParentItem new];
	// The preview can be sorted independently of its source loader.
	NSUInteger source = _first + slot;
	NSArray *entries = _loader.pathArray;
	if (source >= entries.count || ![entries[source] isEqual:path]) source = [entries indexOfObject:path];
	if (source == NSNotFound) return nil;
	int index = (int)source;
	if ([_loader.listedFolders containsObject:path]) {
		NSArray *tiles = [_loader folderTilesAtPath:path cover:nil pixelLimit:240 operation:operation
			resuming:nil query:_order.smartQuery progress:nil];
		NSArray *samples = [tiles valueForKey:@"image"];
		item.itemCount = [_loader folderItemCountForItem:path];
		item.folder = [[COFolderPreview alloc] initWithSamples:samples];
	}
	if (item.folder && _order.smartQuery && !item.folder.samples.count) {
		item.image = [NSImage imageNamed:NSImageNameFolder];
	} else if (!item.folder.samples.count && !operation.cancelled) {
		item.image = [_loader.requests previewForItem:path pixels:NSMakeSize(640, 640)
			priority:COReadPreview owner:operation].image ?: [NSImage imageNamed:@"broken"];
	}
	item.pageCount = [_loader coverPageCountAtIndex:index];
	item.book = !item.folder && ([_loader isCoverAtIndex:index] || (_archive && slot == _selectedSlot));
	if (_loader.searchResults) item.title = [_loader displayNameForItem:path];
	else if (item.book || item.folder)
		item.title = slot == _selectedSlot && (_archive || !_order.smartQuery) ? _child.lastPathComponent : path.lastPathComponent;
	return item;
}

@end

// Painted over the accessory view or thumbnail panel. It never becomes first
// responder and never changes the active grid, reading buffer or window order.
@interface COParentPreviewView : NSView
@property (nonatomic) COParentListing *listing;
@property (nonatomic) NSMutableDictionary<NSNumber *, COParentItem *> *items;
@end

typedef struct {
	CGFloat font, header, column, row, label;
	NSUInteger columns, rows;
} COParentLayout;

@implementation COParentPreviewView {
	NSMutableDictionary<NSNumber *, NSAccessibilityElement *> *_elements;
}

- (NSView *)hitTest:(NSPoint)point { return nil; }

- (COParentLayout)previewLayout
{
	CGFloat width = NSWidth(self.bounds), height = NSHeight(self.bounds);
	COParentLayout layout = {0};
	layout.font = MIN(17, MAX(11, floor(width / 76)));
	layout.header = MIN(height * 0.16, 4 * layout.font);
	layout.columns = MIN(_listing.paths.count, 3);
	layout.rows = _listing.paths.count > 3 ? 2 : 1;
	layout.column = width * 0.92 / 3;
	layout.row = MIN((height - layout.header) * 0.94 / layout.rows, layout.column * 1.22);
	layout.label = COCoverLabelSpace(layout.column, YES);
	return layout;
}

- (NSRect)artworkAtSlot:(NSUInteger)slot layout:(COParentLayout)layout
{
	if (!layout.columns || layout.row <= layout.label + 4) return NSZeroRect;
	COParentItem *item = _items[@(slot)];
	NSSize size = item.folder ? item.folder.size : item.image.size;
	if (size.width <= 0 || size.height <= 0) return NSZeroRect;
	CGFloat dx = slot % layout.columns - (layout.columns - 1) / 2.0;
	CGFloat x = NSWidth(self.bounds) / 2 + (_listing.readFromLeft ? dx : -dx) * layout.column;
	CGFloat y = (NSHeight(self.bounds) - layout.header) / 2 + ((layout.rows - 1) / 2.0 - slot / layout.columns) * layout.row;
	CGFloat scale = MIN(layout.column * 0.88 / size.width, (layout.row * 0.94 - layout.label) / size.height);
	if (scale <= 0) return NSZeroRect;
	CGFloat w = floor(size.width * scale), h = floor(size.height * scale);
	return NSMakeRect(round(x - w / 2), round(y + (layout.label - h) / 2), w, h);
}

- (BOOL)isAccessibilityElement { return self.superview && !self.hidden; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityGroupRole; }
- (NSString *)accessibilityLabel { return self.isAccessibilityElement ? _listing.parentAccessibilityLabel : nil; }

- (NSArray *)accessibilityChildren
{
	if (!self.isAccessibilityElement) return @[];
	if (!_elements) _elements = [NSMutableDictionary dictionary];
	NSMutableArray *children = [NSMutableArray array];
	COParentLayout layout = self.previewLayout;
	for (NSUInteger i = 0; i < _listing.paths.count; ++i) {
		NSRect art = [self artworkAtSlot:i layout:layout];
		if (NSIsEmptyRect(art)) continue;
		NSAccessibilityElement *element = _elements[@(i)];
		if (!element) {
			COParentItem *item = _items[@(i)];
			NSString *name = item.title ?: _listing.paths[i].lastPathComponent;
			NSString *label = COCoverAccessibilityLabel(name, item.folder != nil, item.book);
			element = [NSAccessibilityElement accessibilityElementWithRole:NSAccessibilityImageRole
				frame:NSZeroRect label:label parent:self];
			element.accessibilitySelected = i == _listing.selectedSlot;
			_elements[@(i)] = element;
		}
		element.accessibilityFrameInParentSpace = art;
		[children addObject:element];
	}
	return children;
}

- (NSArray *)accessibilitySelectedChildren
{
	for (NSAccessibilityElement *child in self.accessibilityChildren)
		if (child.isAccessibilitySelected) return @[child];
	return @[];
}

- (id)accessibilityValue
{
	if (_listing.paths.count) return [self.accessibilitySelectedChildren.firstObject accessibilityLabel];
	if (_listing.unknownCount) return [NSString stringWithFormat:@"%@ %lu", NSLocalizedString(@"unknown", @""),
		(unsigned long)_listing.unknownCount];
	return NSLocalizedString(@"No matching items.", @"");
}

- (void)drawRect:(NSRect)dirtyRect
{
	[[NSColor colorWithWhite:0.055 alpha:1] setFill];
	NSRectFill(self.bounds);
	CGFloat width = NSWidth(self.bounds), height = NSHeight(self.bounds);
	COParentLayout layout = self.previewLayout;
	CODrawCaption(COBookDisplayName(_listing.parentPath), nil, 0,
		NSMakeRect(width * 0.05, height - layout.header, width * 0.9, layout.header), layout.font,
		[NSColor colorWithWhite:0.78 alpha:1], NO);
	if (!_listing.paths.count) {
		CODrawCaption(self.accessibilityValue, nil, 0, self.bounds, layout.font, NSColor.whiteColor, NO);
		return;
	}

	for (NSUInteger i = 0; i < _listing.paths.count; i++) {
		COParentItem *item = _items[@(i)];
		NSRect art = [self artworkAtSlot:i layout:layout];
		if (NSIsEmptyRect(art)) continue;
		BOOL selected = i == _listing.selectedSlot;
		CGContextRef context = NSGraphicsContext.currentContext.CGContext;
		CGContextSaveGState(context);
		CGContextSetAlpha(context, selected ? 1 : 0.32);
		CGContextBeginTransparencyLayer(context, NULL);
		if (item.title.length) {
			CGImageRef mosaic = [item.folder shelfImageAtSize:art.size scale:MAX(1, self.window.backingScaleFactor)
				fallback:item.image readFromLeft:_listing.readFromLeft interpolation:NSImageInterpolationDefault];
			COShelfArtwork artwork = { .bitmap = mosaic, .book = item.book, .itemCount = item.itemCount };
			CODrawShelfCover(item.image, artwork, item.pageCount, art, item.title, layout.column * 0.94,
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
	if (_view) {
		NSView *host = _view.superview;
		[_view removeFromSuperview];
		_view = nil;
		if (host) NSAccessibilityPostNotification(host, NSAccessibilityLayoutChangedNotification);
	}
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
	_request = [_controller.displayContext.readingSequence.loader.requests newPreviewOperation];
	__weak NSBlockOperation *weakRequest = _request;
	__weak typeof(self) weakSelf = self;
	[_request addExecutionBlock:^{
		@autoreleasepool {
			NSOperation *request = weakRequest;
			if (![listing prepareForOperation:request]) return;
			if (!listing.paths.count) {
				[NSOperationQueue.mainQueue addOperationWithBlock:^{
					[weakSelf present:nil slot:NSNotFound listing:listing request:request];
				}];
				return;
			}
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
	if (item) _view.items[@(slot)] = item;
	_view.needsDisplay = YES;
	NSAccessibilityPostNotification(slot == listing.selectedSlot ? host : _view, NSAccessibilityLayoutChangedNotification);
}

@end
