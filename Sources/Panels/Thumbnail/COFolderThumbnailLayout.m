#import "COFolderThumbnailLayout.h"
#import "COReadingPosition.h"
#import "COReadingSettings.h"
#import "COImageLoader.h"

@implementation COThumbnailSlot
- (instancetype)initWithFirst:(int)first last:(int)last
{
	if ((self = [super init])) {
		_first = first;
		_last = last;
	}
	return self;
}
- (BOOL)containsIndex:(int)index { return index == _first || index == _last; }
@end

@implementation COFolderThumbnailBatch
- (instancetype)initWithSlots:(NSArray<COThumbnailSlot *> *)slots ordinal:(int)ordinal
		selected:(int)index more:(BOOL)more status:(NSString *)status
{
	if ((self = [super init])) {
		_slots = slots;
		_ordinal = ordinal;
		_selectedIndex = index;
		_hasNext = more;
		_status = status;
	}
	return self;
}
@end

@implementation COFolderThumbnailLayout {
	COThumbnailImageOrder _prepareOrder;
	NSArray *_marks;
	int _limit, _anchor;
	BOOL _onlyDisplayedPair;
	NSDictionary<NSNumber *, NSNumber *> *_itemForImage, *_imageForItem;
	NSMutableDictionary<NSNumber *, COThumbnailSlot *> *_resolved;
	NSMutableDictionary<NSNumber *, NSValue *> *_sizes;
	NSMutableArray<COThumbnailSlot *> *_slots;
	int _cursor;
}

- (instancetype)initWithListing:(COReadingSequence *)listing readMode:(int)mode threshold:(int)limit
		imageOrder:(COThumbnailImageOrder)order
{
	if (!(self = [super init]) || !listing.listing) return nil;
	_listing = listing;
	_readsSpreads = mode < 2;
	_limit = limit;
	_prepareOrder = [order copy];
	_resolved = [NSMutableDictionary new];
	_sizes = [NSMutableDictionary new];
	_slots = [NSMutableArray new];
	return self;
}

- (instancetype)initWithListing:(COReadingSequence *)listing reader:(COReadingSequence *)images
		readMode:(int)mode displayed:(NSRange)range marks:(NSArray *)marks threshold:(int)limit
{
	if (!(self = [self initWithListing:listing readMode:mode threshold:limit imageOrder:nil])) return nil;
	_followsReader = YES;
	_canEditPairs = _readsSpreads;
	[self indexImages:images.items marks:marks];
	if (!_imageForItem.count) return nil;
	// The exact pair on screen fixes the phase on both sides. A single
	// displayed image is a boundary too, including an unpaired final page.
	NSNumber *first = _itemForImage[@(range.location)];
	if (first && (_readsSpreads || range.length == 2)) {
		_anchor = (int)range.location;
		if (range.length == 1 || range.length == 2) {
			NSNumber *last = _itemForImage[@(NSMaxRange(range) - 1)];
			if (last) {
				_onlyDisplayedPair = !_readsSpreads;
				_readsSpreads = YES;
				[self assignFirst:first last:last];
			}
		}
	}
	return self;
}

- (void)indexImages:(NSArray<NSString *> *)images marks:(NSArray *)marks
{
	_marks = [marks copy];
	// Gaps in this mapping are chapter boundaries or absent files. They
	// cannot turn into pairs just because the listing has a different order.
	COItemLookup *lookup = [[COItemLookup alloc] initWithItems:images];
	NSMutableDictionary *entries = [NSMutableDictionary new], *pages = [NSMutableDictionary new];
	for (int i = 0; i < _listing.items.count; ++i) {
		if (_followsReader && [_listing.loader isCoverAtIndex:i]) continue;
		NSUInteger page = [lookup indexOfPath:_listing.items[i]];
		if (page == NSNotFound) continue;
		entries[@(page)] = @(i);
		pages[@(i)] = @(page);
	}
	_itemForImage = entries;
	_imageForItem = pages;
}

- (int)imageIndexForItem:(int)index
{
	NSNumber *image = _imageForItem[@(index)];
	return image ? image.intValue : -1;
}

- (BOOL)canPairItem:(int)index withPrevious:(BOOL)previous
{
	int image = [self imageIndexForItem:index];
	return image >= 0 && _itemForImage[@(image + (previous ? -1 : 1))] != nil;
}

- (void)assignFirst:(NSNumber *)first last:(NSNumber *)last
{
	COThumbnailSlot *slot = [[COThumbnailSlot alloc] initWithFirst:first.intValue last:last.intValue];
	_resolved[first] = slot;
	_resolved[last] = slot;
}

- (NSSize)sizeOfItem:(NSNumber *)item owner:(NSOperation *)owner
{
	NSValue *size = _sizes[item];
	if (!size) {
		NSString *path = _listing.items[item.intValue];
		// Ask AppKit for the same logical size as the reader. Referencing
		// the file only needs the header; pixels are requested for live cells.
		size = [COImageRequests readWithPriority:COReadVisible owner:owner block:^id{
			NSImage *image = [[NSImage alloc] initByReferencingFile:path];
			return [NSValue valueWithSize:image.size];
		}];
		if (!owner.cancelled && size) _sizes[item] = size;
	}
	return size.sizeValue;
}

// Walk out from the actual spread, or from the start of an independent
// section. This is a property of the image order, never of the arrow key.
- (COThumbnailSlot *)slotForItem:(int)index owner:(NSOperation *)owner
{
	NSNumber *item = @(index);
	if (_resolved[item]) return _resolved[item];
	int page = [self imageIndexForItem:index];
	if (page < 0 || _onlyDisplayedPair) {
		[self assignFirst:item last:item];
		return _resolved[item];
	}
	int step = page < _anchor ? -1 : 1;
	int start = page;
	while (!owner.cancelled) {
		NSNumber *prior = _itemForImage[@(start - step)];
		if (!prior || _resolved[prior] || (step > 0 && start == _anchor) || (step < 0 && start == _anchor - 1)) break;
		start -= step;
	}
	while (!_resolved[item] && !owner.cancelled) {
		NSNumber *a = _itemForImage[@(start)], *b = _itemForImage[@(start + step)];
		BOOL pair = b && !_resolved[b] &&
			COCanPair([self sizeOfItem:a owner:owner], start + 1, step < 0, _marks, _limit) &&
			COCanPair([self sizeOfItem:b owner:owner], start + step + 1, step > 0, _marks, _limit);
		if (owner.cancelled) return nil;
		[self assignFirst:pair && step < 0 ? b : a last:pair && step > 0 ? b : a];
		start += pair ? 2 * step : step;
	}
	return _resolved[item];
}

// Place a pair just once, at whichever member occurs earlier in the
// folder. Never advance by two folder items to consume a pair.
- (void)appendNextSlot:(NSOperation *)owner
{
	COThumbnailSlot *slot = [self slotForItem:_cursor owner:owner];
	if (!slot || owner.cancelled) return;
	[_slots addObject:slot];
	++_cursor;
	while (_cursor < _listing.items.count) {
		COThumbnailSlot *other = _resolved[@(_cursor)];
		if (!other || MIN(other.first, other.last) == _cursor) break;
		++_cursor;
	}
}

static NSString *COFolderItemRanges(NSArray<COThumbnailSlot *> *slots, NSUInteger total)
{
	NSMutableIndexSet *items = [NSMutableIndexSet new];
	for (COThumbnailSlot *slot in slots) {
		[items addIndex:slot.first];
		[items addIndex:slot.last];
	}
	NSMutableArray *ranges = [NSMutableArray new];
	[items enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
		[ranges addObject:[NSString stringWithFormat:@"%lu-%lu", range.location + 1, NSMaxRange(range)]];
	}];
	return [NSString stringWithFormat:@"%@/%lu", [ranges componentsJoinedByString:@", "], total];
}

- (COFolderThumbnailBatch *)batchWithCapacity:(int)capacity ordinal:(int)ordinal
		selected:(int)selected bookmarks:(NSArray *)bookmarks owner:(NSOperation *)owner
{
	if (capacity < 1 || owner.cancelled) return nil;
	if (_prepareOrder) {
		NSArray *marks = nil;
		NSArray *images = _prepareOrder(&marks);
		if (owner.cancelled) return nil;
		[self indexImages:images marks:marks];
		_prepareOrder = nil;
	}
	NSArray<COThumbnailSlot *> *slots = _slots;
	if (bookmarks) {
		NSMutableOrderedSet *marked = [NSMutableOrderedSet orderedSet];
		for (NSDictionary *mark in bookmarks) {
			int index = [mark[@"page"] intValue] - 1;
			if (index < 0 || index >= _listing.items.count) continue;
			COThumbnailSlot *slot = [self slotForItem:index owner:owner];
			if (!slot || owner.cancelled) return nil;
			[marked addObject:slot];
		}
		// Preserve registration order, collapsing a marked spread only once.
		slots = marked.array;
	}
	if (ordinal < 0) {
		if (!bookmarks) {
			while (_cursor <= selected && _cursor < _listing.items.count && !owner.cancelled) {
				[self appendNextSlot:owner];
				if (_resolved[@(selected)] && [_slots.lastObject containsIndex:selected]) break;
			}
		}
		COThumbnailSlot *target = _resolved[@(selected)];
		NSUInteger i = target ? [slots indexOfObjectIdenticalTo:target] : NSNotFound;
		ordinal = i == NSNotFound ? 0 : (int)(i / capacity);
	}
	if (!bookmarks) {
		NSUInteger needed = ((NSUInteger)ordinal + 1) * capacity;
		while (_slots.count < needed && _cursor < _listing.items.count && !owner.cancelled)
			[self appendNextSlot:owner];
	}
	if (owner.cancelled) return nil;
	int count = (int)slots.count;
	int grids = count ? 1 + (count - 1) / capacity : 0;
	ordinal = MIN(ordinal, MAX(0, grids - 1));
	int start = ordinal * capacity;
	NSArray<COThumbnailSlot *> *visible = [slots subarrayWithRange:NSMakeRange(start, MIN(capacity, count - start))];
	BOOL more = ordinal + 1 < grids || (!bookmarks && _cursor < _listing.items.count);
	COThumbnailSlot *first = visible.firstObject;
	if (!first) selected = -1;
	else if (!_resolved[@(selected)] || ![visible containsObject:_resolved[@(selected)]]) {
		selected = first.first;
	}
	if (bookmarks && selected >= 0) {
		// The visible member of a marked pair can itself be unmarked.
		// Keep the marked file when toggling the grid back to singles.
		COThumbnailSlot *slot = _resolved[@(selected)];
		int target = -1;
		for (NSDictionary *mark in bookmarks) {
			int index = [mark[@"page"] intValue] - 1;
			if (index == selected) { target = index; break; }
			if (target < 0 && [slot containsIndex:index]) target = index;
		}
		if (target >= 0) selected = target;
	}
	NSString *status = bookmarks ? (grids ? [NSString stringWithFormat:@"%i/%i", ordinal + 1, grids]
		: NSLocalizedString(@"No Bookmarks", @"")) : COFolderItemRanges(visible, _listing.items.count);
	return [[COFolderThumbnailBatch alloc] initWithSlots:visible ordinal:ordinal selected:selected more:more status:status];
}
@end
