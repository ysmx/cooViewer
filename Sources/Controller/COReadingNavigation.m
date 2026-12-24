#import "COReadingNavigation.h"
#import "COImageLoader.h"
#import "COReadingPosition.h"

COReadingStep COStepFromRange(NSRange range, int count, BOOL forward, COLoopMode loop)
{
	COReadingStep stay = { .kind = COStay };
	if (count < 0 || range.location > count || range.length > count - range.location ||
		(!range.length && count)) return stay;
	int next = forward ? (int)NSMaxRange(range) : (int)range.location - 1;
	if (next >= 0 && next < count)
		return (COReadingStep){ .kind = COMoveWithin, .index = next, .forward = forward };
	switch (loop) {
		case COLoopWithinBook:
			if (range.length == count) return stay;
			return (COReadingStep){ .kind = COMoveWithin, .index = forward ? 0 : count - 1, .forward = forward };
		case COLoopSiblingFirstPage:
			return (COReadingStep){ .kind = COMoveToSibling, .forward = forward, .start = COSiblingFirstPage };
		case COLoopContinueReading:
			return (COReadingStep){ .kind = COMoveToSibling, .forward = forward,
				.start = forward ? COSiblingResume : COSiblingLastPage };
		case COLoopStop: return stay;
	}
	return stay;
}

@implementation COFolderOrder {
	NSArray<NSString *> *_items;
	NSInteger _sort;
	BOOL _descending;
}

- (instancetype)initWithShelf:(COReadingSequence *)shelf sort:(NSInteger)sort descending:(BOOL)descending readFromLeft:(BOOL)left
{
	if ((self = [super init])) {
		_path = shelf.root;
		_items = shelf.items;
		_sort = sort;
		_descending = descending;
		_readFromLeft = left;
	}
	return self;
}

- (instancetype)initWithPath:(NSString *)path defaults:(NSUserDefaults *)defaults
{
	if ((self = [super init])) {
		_path = [path copy];
		NSString *normalized = path.precomposedStringWithCanonicalMapping;
		NSDictionary *settings = nil;
		for (NSDictionary *record in [defaults dictionaryForKey:@"BookSettings"].allValues) {
			if (![record[@"temppath"] isEqual:normalized] || [record[@"photoSequence"] boolValue]) continue;
			if ([record[@"directoryRecursive"] boolValue] && !record[@"shelfReadSubFolder"]) continue;
			settings = record;
			break;
		}
		_sort = [settings[@"sortMode"] ?: [defaults objectForKey:@"SortMode"] integerValue];
		_descending = [settings[@"sortDescending"] ?: [defaults objectForKey:@"SortDescending"] boolValue];
		NSInteger read = [settings[@"readMode"] ?: [defaults objectForKey:@"ReadMode"] integerValue];
		_readFromLeft = read == 1 || read == 3;
	}
	return self;
}

- (NSArray<NSString *> *)orderedPaths:(NSArray<NSString *> *)paths
{
	if (!_items) return [COImageLoader orderedPaths:paths sort:_sort descending:_descending];
	// Use only eligible, still present items, preserving the spelling from disk.
	NSMutableDictionary *remaining = [NSMutableDictionary dictionaryWithCapacity:paths.count];
	for (NSString *path in paths) remaining[path.precomposedStringWithCanonicalMapping] = path;
	NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:paths.count];
	for (NSString *item in _items) {
		NSString *key = item.precomposedStringWithCanonicalMapping;
		if (!remaining[key]) continue;
		[ordered addObject:remaining[key]];
		[remaining removeObjectForKey:key];
	}
	if (remaining.count) {
		// New entries have no slot in a temporary shuffle. Other sorts can
		// place them by the same rule as a freshly opened parent.
		if (_sort != 1) return [COImageLoader orderedPaths:paths sort:_sort descending:_descending];
		for (NSString *path in paths) if (remaining[path.precomposedStringWithCanonicalMapping]) [ordered addObject:path];
	}
	return ordered;
}
@end

static BOOL COBackwards(COSiblingAction action)
{
	return action == COViewerPreviousFolder || action == COViewerLastFolder;
}

@implementation COSiblingOrder
- (instancetype)initWithPaths:(NSArray<NSString *> *)paths currentPath:(NSString *)path
{
	if ((self = [super init])) {
		_paths = [paths copy] ?: @[];
		NSString *normalized = path.precomposedStringWithCanonicalMapping;
		_current = [_paths indexOfObjectPassingTest:^BOOL(NSString *item, NSUInteger i, BOOL *stop) {
			return [item.precomposedStringWithCanonicalMapping isEqual:normalized];
		}];
	}
	return self;
}

- (NSUInteger)indexForAction:(COSiblingAction)action
{
	NSUInteger count = _paths.count;
	if (!count) return NSNotFound;
	NSUInteger index;
	if (action == COViewerFirstFolder) index = 0;
	else if (action == COViewerLastFolder) index = count - 1;
	else if (_current == NSNotFound) index = COBackwards(action) ? count - 1 : 0;
	else index = (_current + (COBackwards(action) ? count - 1 : 1)) % count;
	return index == _current ? NSNotFound : index;
}
@end

@implementation COSiblingMove {
	COSiblingOrder *_order;
	NSUInteger _next, _remaining;
}

- (instancetype)initFrom:(COReadingSequence *)sequence surface:(COInputSurface)surface
				  action:(COSiblingAction)action start:(COSiblingStart)start crossing:(BOOL)crossing scrollToEnd:(BOOL)scroll
{
	if ((self = [super init])) {
		_source = sequence;
		_surface = surface;
		_action = action;
		_start = start;
		_crossing = crossing;
		_scrollToEnd = scroll;
	}
	return self;
}

- (NSString *)takeNextCandidateInOrder:(COSiblingOrder *)order
{
	if (!_order) {
		_order = order;
		_next = [order indexForAction:_action];
		_remaining = order.paths.count;
	}
	if (!_remaining || _next == NSNotFound || _next == _order.current) return nil;
	NSString *path = _order.paths[_next];
	NSUInteger count = _order.paths.count;
	_next = (_next + (COBackwards(_action) ? count - 1 : 1)) % count;
	_remaining--;
	return path;
}
@end

@implementation COBookPresentation
- (instancetype)initWithLoader:(COImageLoader *)loader settings:(NSDictionary *)settings defaults:(NSUserDefaults *)defaults
{
	if ((self = [super init])) {
		_settings = [settings copy];
		_sortMode = [settings[@"sortMode"] ?: [defaults objectForKey:@"SortMode"] intValue];
		if (_sortMode == 1) _sortMode = 0; // Shuffle is transient.
		_descending = [settings[@"sortDescending"] ?: [defaults objectForKey:@"SortDescending"] boolValue];
		_readMode = [settings[@"readMode"] ?: [defaults objectForKey:@"ReadMode"] intValue];
		if (!loader.supportsSpreads && !loader.isBookShelf) _readMode |= 2;
		[loader applyInitialSort:_sortMode descending:_descending];
	}
	return self;
}
@end
