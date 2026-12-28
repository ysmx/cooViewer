#import "COReadingNavigation.h"
#import "COReadingNavigationInternal.h"
#import "COBookRecords.h"
#import "COImageOrder.h"
#import "COSavedSearch.h"
#import "COSmartQuery.h"
#import "COReadingPosition.h"
#import "COReadingSession.h"
#import "NSString_Compare.h"

@implementation COOpenIntent
+ (instancetype)open:(COOpenPurpose)purpose content:(COFolderContent)content recursive:(BOOL)recursive grid:(BOOL)grid
{
	COOpenIntent *intent = [self new];
	intent->_purpose = purpose;
	intent->_content = content;
	intent->_recursive = recursive;
	intent->_grid = grid;
	return intent;
}

- (BOOL)shouldListEmptyFolder:(COImageLoader *)loader
{
	// Sequential reading passes this candidate by. Restoration needs its exact target.
	return (_purpose == COOpenNew || _purpose == COOpenNamedSibling) && _content == COFolderPages &&
		loader.mode == COImageLoaderModeDirectory && loader.loadState == COImageLoadEmpty;
}

- (BOOL)browsesDocument:(COImageLoader *)loader
{
	return (_purpose == COOpenSequential || _purpose == COOpenNamedSibling) && _content == COFolderItems && loader.usesDocumentPages;
}

- (BOOL)showsGridForLoader:(COImageLoader *)loader
{
	return _grid || [self browsesDocument:loader];
}
@end

@implementation COPendingOpen
- (instancetype)initFrom:(COReadingPosition *)origin selectedImage:(NSString *)image closesWithGrid:(BOOL)close
{
	if ((self = [super init])) {
		_origin = origin;
		_selectedImage = [image copy];
		_closesWithGrid = close;
	}
	return self;
}

- (void)toggleThumbnails
{
	_view = _view == COViewThumbnails ? COViewReader : COViewThumbnails;
}

- (BOOL)dismissThumbnails
{
	if (_view != COViewThumbnails) return NO;
	_view = COViewReader;
	return YES;
}
@end

@implementation COViewerCommand
+ (instancetype)action:(int)action surface:(COInputSurface)surface waiting:(BOOL)waiting position:(COReadingPosition *)position
{
	COViewerCommand *command = [self new];
	command->_action = action;
	command->_surface = surface;
	command->_state = waiting ? COCommandWaiting : COCommandReady;
	command->_position = position;
	return command;
}
@end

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

// A folder lists its direct children. Match names so a rename of the root
// needs no path rewriting and the loader keeps the actual disk spellings.
NSArray<NSString *> *COFolderItemNames(NSArray<NSString *> *paths)
{
	NSMutableArray *names = [NSMutableArray arrayWithCapacity:paths.count];
	for (NSString *path in paths) [names addObject:path.lastPathComponent];
	return [names copy];
}

static NSArray *COPathsAtIndexes(NSArray *paths, NSArray<NSNumber *> *indexes)
{
	if (!indexes) return nil;
	NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:indexes.count];
	for (NSNumber *index in indexes) [ordered addObject:paths[index.unsignedIntegerValue]];
	return ordered;
}

static NSArray *COPathsInFolderShuffle(NSArray *paths, NSArray *names)
{
	return COPathsAtIndexes(paths, COIndexesInSavedOrder(COFolderItemNames(paths), names, YES));
}

@interface COSearchRoute ()
@property (nonatomic, readonly, copy) COSearchFilter filter;
@end

@implementation COSearchRoute {
	NSSet<NSString *> *_visible;
}

- (instancetype)initWithResults:(COSearchResults *)results items:(NSArray<NSString *> *)items
					   settings:(COReadingSettings)settings shuffled:(BOOL)shuffled
						 filter:(COSearchFilter)filter visibleItems:(NSSet *)confirmed operation:(NSOperation *)operation
{
	if (!(self = [super init])) return nil;
	_results = results;
	_orderedItems = [items copy];
	_filter = [filter copy];
	NSMutableArray *visible = filter ? [NSMutableArray array] : nil;

	_settings = settings;
	_shuffled = shuffled;
	NSMutableArray *volumes = [NSMutableArray array];
	for (NSString *path in _orderedItems) {
		if (operation.cancelled) return nil;
		if (confirmed ? ![confirmed containsObject:path] : (filter && !filter(path))) continue;
		[visible addObject:path];
		if ([results isVolume:path]) [volumes addObject:path];
	}
	_items = visible ? [visible copy] : _orderedItems;
	if (visible) _visible = confirmed ?: [NSSet setWithArray:_items];
	_volumes = [volumes copy];
	return self;
}

- (BOOL)isFiltered { return _filter != nil; }

- (BOOL)showsItem:(NSString *)path
{
	return path && (_visible ? [_visible containsObject:path] : [_orderedItems containsObject:path]);
}

// An already open volume can become hidden. Only new destinations need
// to be in the visible list. The two routes share the same result snapshot.
- (COSearchRoute *)withVolume:(NSString *)path
{
	if (_volume == path || [_volume isEqual:path]) return self;
	COSearchRoute *route = [COSearchRoute new];
	route->_orderedItems = _orderedItems;
	route->_visible = _visible;
	route->_filter = _filter;
	route->_results = _results;
	route->_items = _items;
	route->_volumes = _volumes;
	route->_volume = [path copy];
	route->_settings = _settings;
	route->_shuffled = _shuffled;
	return route;
}

- (COSearchRoute *)routeForVolume:(NSString *)path
{
	if (path && (![_results isVolume:path] || (_visible && ![_visible containsObject:path]))) return nil;
	return [self withVolume:path];
}

- (COSearchRoute *)keepingLocationOf:(COSearchRoute *)current
{
	if (current.results != _results && ![_results hasSameItem:current.volume as:current.results]) return nil;
	return [self withVolume:current.volume];
}

- (COSearchRoute *)routeByFiltering:(COSearchFilter)filter
{
	if (!filter && !_filter) return self;
	COSearchRoute *route = [[COSearchRoute alloc] initWithResults:_results items:_orderedItems
		settings:_settings shuffled:_shuffled filter:filter visibleItems:nil operation:nil];
	route->_volume = _volume;
	return route;
}

- (COSearchRoute *)routeWithSettings:(COReadingSettings)settings shuffled:(BOOL)shuffled sort:(BOOL)sort
{
	NSArray *order = _orderedItems;
	if (sort) {
		COImageLoader *all = [[COImageLoader alloc] initWithSearchResults:_results orderedPaths:order];
		[all sortBy:shuffled ? 1 : settings.sortMode descending:settings.descending];
		order = all.pathArray;
	}
	COSearchRoute *route = [[COSearchRoute alloc] initWithResults:_results items:order
		settings:settings shuffled:shuffled filter:_filter visibleItems:_visible operation:nil];
	route->_volume = _volume;
	return route;
}

- (NSString *)selectionForItem:(NSString *)path photos:(BOOL)photos
{
	if (!_items.count) return nil;
	NSUInteger index = path ? [_orderedItems indexOfObject:path] : NSNotFound;
	if (index == NSNotFound) index = 0;
	// Measure from the original slot even when both neighbours were hidden
	// by the last filter. A photo reader must not step into a volume.
	for (NSUInteger i = index; i < _orderedItems.count; ++i) {
		NSString *item = _orderedItems[i];
		if ((!_visible || [_visible containsObject:item]) && (!photos || ![_results isVolume:item])) return item;
	}
	for (NSUInteger i = index; i > 0; --i) {
		NSString *item = _orderedItems[i - 1];
		if ((!_visible || [_visible containsObject:item]) && (!photos || ![_results isVolume:item])) return item;
	}
	return nil;
}

- (BOOL)isVolumeRoot:(COImageLoader *)loader
{
	return _volume && [_volume.precomposedStringWithCanonicalMapping isEqual:loader.filePath.precomposedStringWithCanonicalMapping];
}

- (BOOL)volumeHasChanged
{
	return _volume && ![_results containsOriginalAtPath:_volume];
}

- (BOOL)returnsToSearch:(COImageLoader *)loader
{
	return loader.searchResults ? loader.isPhotoSequence : [self isVolumeRoot:loader] && !loader.isPhotoSequence;
}

- (COImageLoader *)listing
{
	return [[COImageLoader alloc] initWithSearchResults:_results orderedPaths:_items];
}

- (NSString *)selectionAfterReload:(COSearchResults *)results selected:(NSString *)path
{
	NSUInteger anchor = path ? [_orderedItems indexOfObject:path] : NSNotFound;
	if (anchor == NSNotFound) return nil;
	for (NSUInteger i = anchor; i < _orderedItems.count; ++i)
		if ([results hasSameItem:_orderedItems[i] as:_results]) return _orderedItems[i];
	for (NSUInteger i = anchor; i > 0; --i)
		if ([results hasSameItem:_orderedItems[i - 1] as:_results]) return _orderedItems[i - 1];
	return nil;
}

- (NSArray<NSString *> *)shuffleAfterReload:(COSearchResults *)results ordered:(NSArray *)ordered operation:(NSOperation *)operation
{
	NSMutableArray *paths = [NSMutableArray arrayWithCapacity:results.paths.count];
	for (NSString *item in _orderedItems) {
		if (operation.cancelled) return nil;
		if ([results hasSameItem:item as:_results]) [paths addObject:item];
	}
	for (NSString *item in ordered) {
		if (operation.cancelled) return nil;
		if (![results hasSameItem:item as:_results]) [paths addObject:item];
	}
	return paths;
}
@end

@implementation COSearchSelection
- (instancetype)initWithRoute:(COSearchRoute *)route anchor:(NSString *)anchor photos:(BOOL)photos
{
	if ((self = [super init])) {
		_anchor = [anchor copy];
		_wantsPhotos = photos;
		_item = [route selectionForItem:anchor photos:photos];
		_photos = photos && _item;
		if (photos && !_item) _item = [route selectionForItem:anchor photos:NO];
		_temporary = anchor && ![anchor isEqual:_item];
	}
	return self;
}
@end

@implementation COSearchOperation {
	NSString *_path;
	COSearchMatches _matches;
	COReadingSettings _settings;
	COSearchRoute *_previous;
	COSearchResults *_collected;
}

- (instancetype)initWithPath:(NSString *)path settings:(COReadingSettings)settings reloading:(COSearchRoute *)previous
					 matches:(COSearchMatches)matches
{
	if ((self = [super init])) {
		_path = [path copy];
		_matches = [matches copy];
		_settings = previous ? previous.settings : settings;
		_previous = previous;
		self.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	return self;
}

- (instancetype)initReorderingResults:(COSearchResults *)results reloading:(COSearchRoute *)previous
{
	if ((self = [self initWithPath:results.path settings:previous.settings reloading:previous matches:nil]))
		_collected = results;
	return self;
}

- (void)main
{
	@autoreleasepool {
		BOOL shuffled = _previous.shuffled;
		NSInteger sort = shuffled ? 0 : _settings.sortMode;
		BOOL descending = !shuffled && _settings.descending;
		COSearchResults *results = _collected;
		NSArray *paths;
		if (results) {
			paths = [results order:results.paths sort:sort descending:descending operation:self];
		} else {
			NSError *error = nil;
			NSArray *matches = _matches(self, &error);
			if (self.cancelled) return;
			if (!matches) {
				_error = error ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
				return;
			}
			results = [[COSearchResults alloc] initWithPath:_path matches:matches sort:sort descending:descending
				reloading:_previous.results operation:self];
			paths = results.paths;
		}
		if (!paths || self.cancelled) return;
		if (shuffled) paths = [_previous shuffleAfterReload:results ordered:paths operation:self];
		if (!self.cancelled)
			_route = [[COSearchRoute alloc] initWithResults:results items:paths settings:_settings shuffled:shuffled
				filter:_previous.filter visibleItems:nil operation:self];
	}
}
@end

@interface COSiblingOrder ()
- (instancetype)initWithOrderedPaths:(NSArray *)paths currentPath:(NSString *)path outer:(COSiblingOrder *)outer
	images:(NSArray *)images order:(COFolderOrder *)order operation:(NSOperation *)operation;
@end

@implementation COFolderOrder {
	NSArray<NSString *> *_items, *_shuffledNames;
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

- (instancetype)initWithPath:(NSString *)path defaults:(NSUserDefaults *)defaults folderState:(COFolderViewState *)state
{
	if ((self = [super init])) {
		_path = [path copy];
		NSString *normalized = path.precomposedStringWithCanonicalMapping;
		NSDictionary *settings = nil;
		for (NSDictionary *record in [defaults dictionaryForKey:@"BookSettings"].allValues) {
			if (![record[@"temppath"] isEqual:normalized] || [record[@"photoSequence"] boolValue] ||
				[record[@"imageFolderBook"] boolValue]) continue;
			if ([record[@"directoryRecursive"] boolValue] && !record[@"shelfReadSubFolder"]) continue;
			settings = record;
			break;
		}
		COReadingSettings values = COResolveViewSettings(defaults, settings, nil, state);
		_shuffledNames = state.shuffledNames;
		_sort = values.sortMode;
		_descending = values.descending;
		_readFromLeft = values.readMode & 1;
	}
	return self;
}

- (COFolderOrder *)orderWithSmartQuery:(COSmartQuery *)query
{
	if (_smartQuery == query) return self;
	COFolderOrder *order = [COFolderOrder new];
	order->_path = _path;
	order->_items = _items;
	order->_shuffledNames = _shuffledNames;
	order->_sort = _sort;
	order->_descending = _descending;
	order->_readFromLeft = _readFromLeft;
	order.smartQuery = query;
	return order;
}

- (NSArray<NSString *> *)visiblePaths:(NSArray<NSString *> *)paths index:(NSUInteger *)index
	unknown:(NSUInteger *)unknown operation:(NSOperation *)operation
{
	if (unknown) *unknown = 0;
	if (!_smartQuery) return paths;
	NSUInteger original = *index;
	NSMutableArray *visible = [NSMutableArray array];
	for (NSUInteger i = 0; i < paths.count; ++i) {
		if (operation.cancelled) return nil;
		if (i == original) *index = visible.count;
		NSInteger match = [_smartQuery matchPath:paths[i] operation:operation];
		if (match > 0) [visible addObject:paths[i]];
		else if (match < 0 && unknown) ++*unknown;
	}
	return operation.cancelled ? nil : visible.copy;
}

- (COSiblingOrder *)siblingOrderWithOrderedPaths:(NSArray<NSString *> *)paths currentPath:(NSString *)path
	outer:(COSiblingOrder *)outer images:(NSArray<NSString *> *)images operation:(NSOperation *)operation
{
	if (!_smartQuery) return [[COSiblingOrder alloc] initWithPaths:paths currentPath:path outer:outer images:images];
	return [[COSiblingOrder alloc] initWithOrderedPaths:paths currentPath:path outer:outer images:images order:self operation:operation];
}

- (NSArray<NSString *> *)orderedPaths:(NSArray<NSString *> *)paths
{
	if (_shuffledNames) return COPathsInFolderShuffle(paths, _shuffledNames);
	NSArray *ordered = _items ? COPathsInSavedOrder(paths, _items, _sort == 1) : nil;
	return ordered ?: [COImageLoader orderedPaths:paths sort:_sort descending:_descending];
}
@end

NSArray<NSString *> *COPathsInSavedOrder(NSArray<NSString *> *paths, NSArray<NSString *> *order, BOOL shuffle)
{
	return COPathsAtIndexes(paths, COIndexesInSavedOrder(paths, order, shuffle));
}

NSArray<NSNumber *> *COIndexesInSavedOrder(NSArray<NSString *> *paths, NSArray<NSString *> *order, BOOL shuffle)
{
	NSMutableDictionary<NSString *, NSMutableArray *> *remaining = [NSMutableDictionary dictionaryWithCapacity:paths.count];
	for (NSUInteger i = paths.count; i > 0; i--) {
		NSString *key = paths[i - 1].precomposedStringWithCanonicalMapping;
		if (!remaining[key]) remaining[key] = [NSMutableArray array];
		[remaining[key] addObject:@(i - 1)];
	}
	NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:paths.count];
	for (NSString *item in order) {
		NSMutableArray *matches = remaining[item.precomposedStringWithCanonicalMapping];
		if (!matches.count) continue;
		[ordered addObject:matches.lastObject];
		[matches removeLastObject];
	}
	if (ordered.count < paths.count) {
		if (!shuffle) return nil;
		for (NSUInteger i = 0; i < paths.count; i++) {
			NSMutableArray *matches = remaining[paths[i].precomposedStringWithCanonicalMapping];
			if (!matches.count || [matches.lastObject unsignedIntegerValue] != i) continue;
			[ordered addObject:matches.lastObject];
			[matches removeLastObject];
		}
	}
	return ordered;
}

static BOOL COBackwards(COSiblingAction action)
{
	return action == COViewerPreviousFolder || action == COViewerLastFolder;
}

// Replace only the slots occupied by image chapters. Other books keep
// their parent folder's order even when individual images are shuffled.
static NSArray *COChapterPaths(NSArray *paths, NSArray *images)
{
	if (!images.count || paths.count < 2) return paths;
	NSMutableDictionary *entries = [NSMutableDictionary dictionary];
	for (NSString *path in paths) entries[path.precomposedStringWithCanonicalMapping] = path;
	NSMutableOrderedSet *chapters = [NSMutableOrderedSet orderedSet];
	NSString *base = [paths.firstObject stringByDeletingLastPathComponent].precomposedStringWithCanonicalMapping;
	NSString *prefix = [base stringByAppendingString:@"/"];
	for (NSString *image in images) {
		NSString *item = image.precomposedStringWithCanonicalMapping;
		if (![item hasPrefix:prefix]) continue;
		NSRange slash = [item rangeOfString:@"/" options:0 range:NSMakeRange(prefix.length, item.length - prefix.length)];
		if (slash.location == NSNotFound) continue;
		NSString *chapter = entries[[item substringToIndex:slash.location]];
		if (chapter) [chapters addObject:chapter];
	}
	if (chapters.count < 2) return paths;
	NSMutableArray *ordered = paths.mutableCopy;
	NSUInteger next = 0;
	for (NSUInteger i = 0; i < paths.count; ++i)
		if ([chapters containsObject:paths[i]]) ordered[i] = chapters[next++];
	return ordered.copy;
}

@implementation COSiblingOrder {
	NSArray *_movement;
	NSUInteger _position, _hiddenSlot, _hiddenChapterSlot;
	BOOL _onlyVolume;
}

- (instancetype)initWithSearchRoute:(COSearchRoute *)route
{
	if ((self = [self initWithPaths:route.volume ? route.volumes : @[] currentPath:route.volume])) {
		if (route.volume && _current == NSNotFound && route.filtered) {
			// Count visible predecessors. The current book has no menu row,
			// but the next and previous commands still start on either side of it.
			NSUInteger slot = 0;
			for (NSString *path in route.orderedItems) {
				if ([path isEqual:route.volume]) { _hiddenSlot = slot; break; }
				if (slot < _paths.count && [path isEqual:_paths[slot]]) ++slot;
			}
		}
	}
	return self;
}

// A filter changes only the outermost level. Keep the published chapter
// order, including a recursive reader's ordering, without listing it again.
- (COSiblingOrder *)updatingSearchRoute:(COSearchRoute *)route
{
	if (!_outer) return [[COSiblingOrder alloc] initWithSearchRoute:route];
	COSiblingOrder *order = [COSiblingOrder new];
	order->_outer = [_outer updatingSearchRoute:route];
	order->_onlyVolume = order->_outer->_onlyVolume;
	order->_paths = _paths;
	order->_movement = _movement;
	order->_position = _position;
	order->_current = _current;
	order->_hiddenSlot = _hiddenSlot;
	order->_hiddenChapterSlot = _hiddenChapterSlot;
	return order;
}

- (instancetype)initWithPaths:(NSArray<NSString *> *)paths currentPath:(NSString *)path
{
	return [self initWithPaths:paths currentPath:path outer:nil images:nil];
}

- (instancetype)initWithPaths:(NSArray<NSString *> *)paths currentPath:(NSString *)path
	outer:(COSiblingOrder *)outer images:(NSArray<NSString *> *)images
{
	if ((self = [super init])) {
		_paths = [paths copy] ?: @[];
		_hiddenSlot = _hiddenChapterSlot = NSNotFound;
		_outer = outer;
		NSString *normalized = path.precomposedStringWithCanonicalMapping;
		_current = [_paths indexOfObjectPassingTest:^BOOL(NSString *item, NSUInteger i, BOOL *stop) {
			return [item.precomposedStringWithCanonicalMapping isEqual:normalized];
		}];
		_onlyVolume = outer ? outer->_onlyVolume : _paths.count == 1 && _current == 0;
		_movement = outer ? COChapterPaths(_paths, images) : _paths;
		_position = _current == NSNotFound ? NSNotFound : [_movement indexOfObject:_paths[_current]];
	}
	return self;
}

- (instancetype)initWithOrderedPaths:(NSArray *)paths currentPath:(NSString *)path outer:(COSiblingOrder *)outer
	images:(NSArray *)images order:(COFolderOrder *)order operation:(NSOperation *)operation
{
	if (!(self = [self initWithPaths:paths currentPath:path outer:outer images:images])) return nil;
	NSUInteger slot = _current;
	NSArray *visible = [order visiblePaths:_paths index:&slot unknown:NULL operation:operation];
	if (!visible) return nil;
	// Project the already ordered chapters. Removing a chapter before ordering
	// would move other books into different slots in a recursive reader.
	BOOL hidden = _current != NSNotFound && (slot >= visible.count || ![visible[slot] isEqual:_paths[_current]]);
	if (_movement == _paths) {
		_movement = visible;
		_position = slot;
	} else {
		NSUInteger original = _position;
		NSSet *matches = [NSSet setWithArray:visible];
		NSMutableArray *chapters = [NSMutableArray arrayWithCapacity:visible.count];
		for (NSUInteger i = 0; i < _movement.count; ++i) {
			if (operation.cancelled) return nil;
			if (i == original) _position = chapters.count;
			if ([matches containsObject:_movement[i]]) [chapters addObject:_movement[i]];
		}
		_movement = chapters.copy;
	}
	_paths = visible;
	_current = slot;
	if (hidden) {
		_hiddenSlot = slot;
		_hiddenChapterSlot = _position;
		_current = _position = NSNotFound;
	}
	if (!outer) _onlyVolume = _paths.count == 1 && _current == 0;
	return self;
}

static NSUInteger COSiblingIndex(NSUInteger count, NSUInteger position, COSiblingAction action)
{
	if (!count) return NSNotFound;
	NSUInteger index;
	if (action == COViewerFirstFolder) index = 0;
	else if (action == COViewerLastFolder) index = count - 1;
	else if (position == NSNotFound) index = COBackwards(action) ? count - 1 : 0;
	else index = (position + (COBackwards(action) ? count - 1 : 1)) % count;
	return index == position ? NSNotFound : index;
}

- (NSUInteger)indexForAction:(COSiblingAction)action
{
	if (_hiddenSlot != NSNotFound && _paths.count) {
		if (action == COViewerNextFolder) return _hiddenSlot % _paths.count;
		if (action == COViewerPreviousFolder) return (_hiddenSlot ?: _paths.count) - 1;
	}
	return COSiblingIndex(_paths.count, _current, action);
}

// Moving between siblings goes round the level listed in the menu, in the
// menu's order. An only child has nowhere to go.
- (NSString *)siblingForAction:(COSiblingAction)action offset:(NSUInteger)offset
{
	NSUInteger start = [self indexForAction:action], count = _paths.count;
	if (start == NSNotFound) return nil;
	BOOL back = COBackwards(action);
	NSUInteger length = _current == NSNotFound ? count : count - 1;
	if (_current != NSNotFound && (action == COViewerFirstFolder || action == COViewerLastFolder))
		length = back ? count - 1 - _current : _current;
	return offset < length ? _paths[(start + (back ? count - offset : offset)) % count] : nil;
}

// Reading past the end of a chapter continues outside it.
// Consume the requested offset in reading order, without materializing a
// second list of every book on each key press. Inner levels stop at the
// edge. Only a single-volume series may wrap back into its own chapters.
- (NSString *)candidateForAction:(COSiblingAction)action offset:(NSUInteger *)offset topLevel:(BOOL *)topLevel
{
	BOOL back = COBackwards(action);
	NSUInteger count = _movement.count;
	NSUInteger available = count - (_position != NSNotFound);
	NSUInteger start = _outer ? COSiblingIndex(count, _position, action) : [self indexForAction:action];
	NSUInteger length = available;
	if (_outer && _hiddenChapterSlot != NSNotFound) {
		length = back ? _hiddenChapterSlot : count - _hiddenChapterSlot;
		if (length) start = back ? _hiddenChapterSlot - 1 : _hiddenChapterSlot;
	} else if (start == NSNotFound) length = 0;
	else if (_position != NSNotFound && _outer) length = back ? _position : count - 1 - _position;
	if (*offset < length) {
		NSUInteger index = (start + (back ? count - *offset : *offset)) % count;
		*topLevel = !_outer;
		return _movement[index];
	}
	*offset -= length;
	NSString *path = [_outer candidateForAction:action offset:offset topLevel:topLevel];
	if (path || !_outer || !_onlyVolume) return path;
	NSUInteger remainder = available - length;
	if (*offset < remainder) return _movement[back ? count - 1 - *offset : *offset];
	*offset -= remainder;
	return nil;
}

- (BOOL)canMove:(COSiblingAction)action
{
	return [self indexForAction:action] != NSNotFound;
}
@end

@implementation COSiblingMove {
	COSiblingOrder *_order;
	NSUInteger _attempt;
}

- (instancetype)initFrom:(COReadingSequence *)sequence surface:(COInputSurface)surface intent:(COOpenIntent *)intent
				  action:(COSiblingAction)action start:(COSiblingStart)start crossing:(BOOL)crossing scrollToEnd:(BOOL)scroll
{
	if ((self = [super init])) {
		_source = sequence;
		_intent = intent;
		_surface = surface;
		_action = action;
		_start = start;
		_crossing = crossing;
		_scrollToEnd = scroll;
	}
	return self;
}

- (BOOL)countsRepeatedPresses
{
	return _surface == COInputThumbnails && !_crossing && (_action == COViewerNextFolder || _action == COViewerPreviousFolder);
}

- (void)skipCandidate { _attempt++; }

- (NSString *)takeNextCandidateInOrder:(COSiblingOrder *)order
{
	if (!_order) _order = order;
	NSUInteger offset = _attempt++;
	if (!_crossing) return [_order siblingForAction:_action offset:offset];
	_candidateAtTopLevel = NO;
	return [_order candidateForAction:_action offset:&offset topLevel:&_candidateAtTopLevel];
}
@end

static void COSortBookmarkBookNames(NSMutableArray<NSString *> *names)
{
	[names sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
		NSComparisonResult order = [a finderCompareS:b];
		// Equal Finder names must keep the same order across dictionary writes.
		return order ?: [a compare:b options:NSLiteralSearch];
	}];
}

NSArray<NSString *> *COBookmarkBookNames(NSDictionary *books)
{
	NSMutableArray *names = [NSMutableArray array];
	for (NSString *name in books)
		if (books[name][@"bookmarks"]) [names addObject:name];
	COSortBookmarkBookNames(names);
	return names;
}

@implementation COBookmarkMove {
	NSDictionary *_books;
	NSArray<NSString *> *_names;
	NSUInteger _index, _remaining;
}

+ (BOOL)hasCandidateInRecord:(NSDictionary *)record
{
	if (![record[@"alias"] length]) return NO;
	BOOL search = [record[@"smartFolder"] boolValue] || (COIsSavedSearchPath(record[@"temppath"]) &&
		!record[@"shelfReadSubFolder"] && !record[@"photoSequence"] && !record[@"imageFolderBook"]);
	for (NSDictionary *mark in record[@"bookmarks"]) {
		if ([mark[@"unresolvedImagePage"] boolValue] || mark[@"shelfItem"][@"searchSession"]) continue;
		if (mark[@"shelfItem"] || (!search && [mark[@"page"] intValue] > 0)) return YES;
	}
	return NO;
}

- (instancetype)initFrom:(COReadingSequence *)source books:(NSDictionary *)books currentKey:(NSString *)key forward:(BOOL)forward
{
	if ((self = [super init])) {
		_source = source;
		_forward = forward;
		_books = [books copy];
		// Insert the live book even when it has unsaved additions or deletions.
		NSMutableArray *names = [NSMutableArray array];
		if (key) [names addObject:key];
		for (NSString *name in books)
			if (![name isEqual:key] && [COBookmarkMove hasCandidateInRecord:books[name]]) [names addObject:name];
		COSortBookmarkBookNames(names);
		_names = names;
		_index = key ? [names indexOfObject:key] : NSNotFound;
		_remaining = names.count - (key ? 1 : 0);
	}
	return self;
}

- (NSDictionary *)takeNextRecordWithKey:(NSString **)key
{
	if (!_remaining) return nil;
	_remaining--;
	if (_index == NSNotFound) _index = _forward ? 0 : _names.count - 1;
	else _index = (_index + (_forward ? 1 : _names.count - 1)) % _names.count;
	NSString *name = _names[_index];
	if (key) *key = name;
	return _books[name];
}

- (NSDictionary *)firstBookmarkIn:(NSArray<NSDictionary *> *)marks sequence:(COReadingSequence *)sequence
{
	return [sequence bookmarkIn:marks afterPage:nil forward:_forward];
}
@end

@implementation COBookPresentation
- (instancetype)initWithSearchRoute:(COSearchRoute *)route settings:(NSDictionary *)record atIndex:(int)index
{
	if ((self = [super init])) {
		_settings = [record copy];
		_unshuffledSortMode = route.settings.sortMode;
		_descending = route.settings.descending;
		_readMode = route.settings.readMode | 2;
		_folderShuffled = route.shuffled;
		_anchor = index;
	}
	return self;
}

- (instancetype)initWithExploration:(id<COReadingContext>)context settings:(NSDictionary *)record
		orderedPages:(NSArray *)ordered atIndex:(int)index
{
	if ((self = [super init])) {
		_settings = [record copy];
		_unshuffledSortMode = context.unshuffledSortMode;
		_descending = context.sortDescending;
		_readMode = context.readMode;
		_orderedBookPages = [ordered copy];
		_anchor = index;
	}
	return self;
}

- (instancetype)initWithLoader:(COImageLoader *)loader settings:(NSDictionary *)settings defaults:(NSUserDefaults *)defaults
				  folderState:(COFolderViewState *)state
{
	if ((self = [super init])) {
		_settings = [settings copy];
		COReadingSettings values = COResolveViewSettings(defaults, settings, loader, state);
		_unshuffledSortMode = values.sortMode;
		_descending = values.descending;
		_readMode = values.readMode;
		_folderShuffled = state.shuffledNames != nil;
		// Resolve the order before choosing a resume index or preparing pixels.
		// Fresh directory entries are already in Finder order, including additions.
		if (_folderShuffled) [loader replaceOrder:COPathsInFolderShuffle(loader.pathArray, state.shuffledNames)];
		else [loader applyInitialSort:_unshuffledSortMode descending:_descending];
	}
	return self;
}
// A horizontal listing has a direction and an order, but no spread mode.
// Keep the image view's spread preference and the listing's actual shuffle.
- (void)useListing:(COBookPresentation *)listing forImages:(COImageLoader *)loader
{
	_readMode = (_readMode & 2) | (listing.readMode & 1);
	if (_unshuffledSortMode != listing.unshuffledSortMode || _descending != listing.descending)
		[loader sortBy:listing.unshuffledSortMode descending:listing.descending];
	_unshuffledSortMode = listing.unshuffledSortMode;
	_descending = listing.descending;
	if (listing.orderedBookPages) {
		_orderedBookPages = [loader.pathArray copy];
		[loader replaceOrder:COPathsInSavedOrder(_orderedBookPages, listing.orderedBookPages, YES)];
	}
}
@end

@implementation COGridExploration

- (void)renewFilteredSequence
{
	_readingSequence = [[COReadingSequence alloc] initWithLoader:_readingSequence.loader outerArchive:[self outerArchive]];
}


- (COImageLoader *)outerArchive
{
	for (NSDictionary *entry in _parents) if (entry[@"owner"]) return entry[@"owner"];
	return nil;
}

- (COBookPresentation *)presentationAtIndex:(int)index settings:(NSDictionary *)record
{
	NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary:record ?: @{}];
	settings[@"marks"] = _shuffle ? _shuffle.orderedPairings : _pairings;
	COBookPresentation *presentation = [[COBookPresentation alloc] initWithExploration:self settings:settings
		orderedPages:_shuffle.orderedPages atIndex:index];
	if (_shuffle) presentation.shuffledPairings = _pairings;
	return presentation;
}

- (void)publishLoader:(COImageLoader *)loader presentation:(COBookPresentation *)presentation
			bookmarks:(NSArray *)bookmarks
{
	NSParameterAssert((loader.loadState == COImageLoadReady || loader.loadState == COImageLoadEmpty) && !_readingSequence);
	_readMode = presentation.readMode;
	_canSortByDate = loader.canSortByDate;
	_unshuffledSortMode = presentation.unshuffledSortMode;
	_sortMode = presentation.folderShuffled ? 1 : _unshuffledSortMode;
	_sortDescending = presentation.descending;
	_savedPageOrderDescending = presentation.descending;
	_readingSequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:[self outerArchive]];
	_thumbnailAnchorPage = presentation.anchor + 1;
	_storedBookmarks = [bookmarks copy];
}

- (BOOL)readFromLeft { return _readMode & 1; }
- (int)nowPage { return _thumbnailAnchorPage; }
- (BOOL)targetsLastPage { return NO; }

- (void)projectBookmarksFrom:(id<COReadingContext>)reader
{
	[self projectBookmarks:reader.bookmarkArray fromSequence:reader.readingSequence];
}

- (void)projectBookmarks:(NSArray *)bookmarks fromSequence:(COReadingSequence *)pages
{
	_bookmarkArray = _storedBookmarks ?: @[];
	if (!_readingSequence.listing || !pages.loader.usesImagePages || !bookmarks.count ||
		_readingSequence.loader.searchResults || pages.loader.searchResults) return;

	// Match paths in memory first. Checking every bookmarked file in a
	// recursive volume would also hit the disk for unrelated chapters.
	COItemLookup *lookup = [[COItemLookup alloc] initWithItems:_readingSequence.items];
	NSMutableArray *visible = [NSMutableArray array];
	for (NSDictionary *mark in bookmarks) {
		NSUInteger page = [mark[@"page"] integerValue];
		if (!page || page > pages.items.count) continue;
		NSUInteger index = [lookup indexOfPath:pages.items[page - 1]];
		if (index == NSNotFound || [_readingSequence.loader isCoverAtIndex:(int)index]) continue;
		NSMutableDictionary *projection = [mark mutableCopy];
		projection[@"page"] = @(index + 1).stringValue;
		[visible addObject:projection];
	}
	// Validate the original identities against the files in this listing.
	NSArray *valid = [_readingSequence availableBookmarks:visible];
	_bookmarkArray = [valid arrayByAddingObjectsFromArray:_bookmarkArray];
}

- (NSArray<NSDictionary *> *)availableBookmarks
{
	NSArray *marks = [_readingSequence availableBookmarks:_bookmarkArray];
	if (!_readingSequence.listing) return marks;
	// Multiple names and both records can address a single file. Keep the
	// names in the menu, but only one occurrence in the filtered grid.
	NSMutableIndexSet *seen = [NSMutableIndexSet indexSet];
	NSMutableArray *unique = [NSMutableArray array];
	for (NSDictionary *mark in marks) {
		NSUInteger page = [mark[@"page"] integerValue];
		if ([seen containsIndex:page]) continue;
		[seen addIndex:page];
		[unique addObject:mark];
	}
	return unique;
}

- (BOOL)adoptListingOrder:(NSArray *)order keepingAnchor:(BOOL)keep
{
	COImageLoader *loader = _readingSequence.loader;
	if (![loader.pathArray isEqualToArray:order]) [loader replaceOrder:order];
	if ([order isEqualToArray:_readingSequence.items]) return NO;
	NSString *anchor = keep && _thumbnailAnchorPage > 0 && _thumbnailAnchorPage <= _readingSequence.items.count
		? _readingSequence.items[_thumbnailAnchorPage - 1] : nil;
	_readingSequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:[self outerArchive]];
	NSUInteger index = anchor ? [order indexOfObject:anchor] : NSNotFound;
	_thumbnailAnchorPage = index == NSNotFound ? 1 : (int)index + 1;
	return YES;
}

// Only the images common to both views share a reading order. Covers and
// child folders retain their places in the directory, including in shuffle.
- (BOOL)followImages:(COReadingSequence *)images settings:(COReadingSettings)settings
			shuffled:(BOOL)shuffled keepAnchor:(BOOL)keepAnchor
{
	if (!_readingSequence.listing || !images.loader.usesImagePages ||
		_readingSequence.loader.searchResults != images.loader.searchResults) return NO;
	COImageLoader *loader = _readingSequence.loader;
	// Both views of a search already have one authoritative order. A slot
	// can change from photo to book when that entire order is reversed.
	if (loader.searchResults) {
		_followsReader = YES;
		_canSortByDate = images.loader.canSortByDate;
		_readMode = settings.readMode;
		_unshuffledSortMode = settings.sortMode;
		_sortMode = shuffled ? 1 : settings.sortMode;
		_sortDescending = settings.descending;
		return [self adoptListingOrder:_searchRoute.items keepingAnchor:keepAnchor];
	}
	COItemLookup *lookup = [[COItemLookup alloc] initWithItems:_readingSequence.items];
	NSMutableArray *files = [NSMutableArray array];
	NSMutableSet *remaining = [NSMutableSet set];
	for (NSString *image in images.items) {
		NSUInteger index = [lookup indexOfPath:image];
		if (index == NSNotFound || [loader isCoverAtIndex:(int)index]) continue;
		NSString *file = _readingSequence.items[index];
		if ([remaining containsObject:file]) continue;
		[remaining addObject:file];
		[files addObject:file];
	}
	if (!files.count) return NO;
	_followsReader = YES;
	_canSortByDate = images.loader.canSortByDate;
	_readMode = settings.readMode;
	if (!shuffled && (_sortMode != settings.sortMode || _sortDescending != settings.descending))
		[loader sortBy:settings.sortMode descending:settings.descending];
	_unshuffledSortMode = settings.sortMode;
	_sortMode = shuffled ? 1 : settings.sortMode;
	_sortDescending = settings.descending;
	NSMutableArray *order = [loader.pathArray mutableCopy];
	// Consume each matched directory entry once, using its actual spelling.
	NSUInteger next = 0;
	for (NSUInteger i = 0; i < order.count && remaining.count; ++i) {
		if (![remaining containsObject:order[i]]) continue;
		[remaining removeObject:order[i]];
		order[i] = files[next++];
	}
	return [self adoptListingOrder:order keepingAnchor:keepAnchor];
}

- (COGridSettingsChange)applySettings:(COReadingSettings)settings
{
	BOOL order = _unshuffledSortMode != settings.sortMode || _sortDescending != settings.descending;
	if (!order && _readMode == settings.readMode) return COGridSettingsUnchanged;
	_readMode = settings.readMode;
	if (_sortMode == 1) {
		// The new defaults take effect when the user leaves shuffle.
		[_shuffle useSavedOrderDescending:settings.descending];
		_unshuffledSortMode = settings.sortMode;
		_sortDescending = settings.descending;
	} else if (order && _readingSequence.items.count) {
		[self sortBy:settings.sortMode descending:settings.descending];
		return COGridOrderChanged;
	}
	return COGridSettingsChanged;
}

- (void)sortBy:(int)mode descending:(BOOL)descending
{
	if (!_readingSequence.items.count) return;
	NSString *child = _readingSequence.items[_thumbnailAnchorPage - 1];
	COImageLoader *loader = _readingSequence.loader;
	NSArray *ordered = _shuffle.orderedPages ?: _readingSequence.items;
	if (_shuffle) {
		_storedBookmarks = [_shuffle bookmarksForSaving:_storedBookmarks];
		_pairings = _shuffle.orderedPairings;
		_shuffle = nil;
	}
	if (loader.usesDocumentPages && _sortDescending != descending) {
		_storedBookmarks = COReversedBookmarks(_storedBookmarks, ordered.count);
		_pairings = COReversedPairings(_pairings, ordered.count);
		ordered = ordered.reverseObjectEnumerator.allObjects;
	}
	if (loader.searchResults) {
		COReadingSettings settings = {_readMode, mode == 1 ? _unshuffledSortMode : mode, descending};
		_searchRoute = [_searchRoute routeWithSettings:settings shuffled:mode == 1 sort:YES];
		[loader replaceOrder:_searchRoute.items];
	} else [loader sortBy:mode descending:descending];
	if (mode == 1 && loader.supportsSpreads) {
		_shuffle = [[COBookShuffle alloc] initWithOrderedPages:ordered descending:descending
			displayedPages:loader.pathArray pairings:_pairings];
		_storedBookmarks = [_shuffle bookmarksForDisplay:_storedBookmarks];
		_pairings = nil;
	}
	_readingSequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:[self outerArchive]];
	_thumbnailAnchorPage = (int)[_readingSequence.items indexOfObject:child] + 1;
	_sortMode = mode;
	if (mode != 1) _unshuffledSortMode = mode;
	_sortDescending = descending;
}
@end
