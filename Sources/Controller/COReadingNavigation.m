#import "COReadingNavigation.h"
#import "COBookRecords.h"
#import "COImageLoader.h"
#import "COReadingPosition.h"
#import "COReadingSettings.h"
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
	return (_purpose == COOpenSequential || _purpose == COOpenNamedSibling) && _content == COFolderItems &&
		(loader.mode == COImageLoaderModeArchive || loader.mode == COImageLoaderModePDF);
}

- (BOOL)showsGridForLoader:(COImageLoader *)loader
{
	return _grid || [self browsesDocument:loader];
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

- (instancetype)initWithPath:(NSString *)path defaults:(NSUserDefaults *)defaults shuffledNames:(NSArray<NSString *> *)names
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
		COReadingSettings values = COResolveReadingSettings(defaults, settings, nil);
		_shuffledNames = [names copy];
		_sort = values.sortMode;
		_descending = values.descending;
		_readFromLeft = values.readMode & 1;
	}
	return self;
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
	for (NSDictionary *mark in record[@"bookmarks"])
		if (![mark[@"unresolvedImagePage"] boolValue] && (mark[@"shelfItem"] || [mark[@"page"] intValue] > 0)) return YES;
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

- (NSDictionary *)firstBookmarkIn:(NSArray<NSDictionary *> *)marks items:(NSArray<NSString *> *)items
{
	return [COReadingSequence bookmarkIn:marks items:items afterPage:nil forward:_forward];
}
@end

@implementation COBookPresentation
- (instancetype)initWithLoader:(COImageLoader *)loader settings:(NSDictionary *)settings defaults:(NSUserDefaults *)defaults
				folderShuffle:(NSArray<NSString *> *)names
{
	if ((self = [super init])) {
		_settings = [settings copy];
		COReadingSettings values = COResolveReadingSettings(defaults, settings, loader);
		_unshuffledSortMode = values.sortMode;
		_descending = values.descending;
		_readMode = values.readMode;
		_folderShuffled = names != nil;
		// Resolve the order before choosing a resume index or preparing pixels.
		// Fresh directory entries are already in Finder order, including additions.
		if (_folderShuffled) [loader.pathArray setArray:COPathsInFolderShuffle(loader.pathArray, names)];
		else [loader applyInitialSort:_unshuffledSortMode descending:_descending];
	}
	return self;
}
@end

@implementation COFolderGrid

- (instancetype)initWithLoader:(COImageLoader *)loader presentation:(COBookPresentation *)presentation bookmarks:(NSArray *)bookmarks
{
	if (!(self = [super init]) || !loader.isBookShelf) return nil;
	_readMode = presentation.readMode;
	_unshuffledSortMode = presentation.unshuffledSortMode;
	_sortMode = presentation.folderShuffled ? 1 : _unshuffledSortMode;
	_descending = presentation.descending;
	_undoManager = [NSUndoManager new];
	_undoManager.groupsByEvent = NO;
	_sequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:nil];
	_anchorPage = presentation.anchor + 1;
	_bookmarks = [bookmarks copy];
	_revision = [COBookmarkRevision revisionOfRecord:presentation.settings];
	return self;
}

- (void)sortBy:(int)mode descending:(BOOL)descending
{
	NSString *child = _sequence.items[_anchorPage - 1];
	COImageLoader *loader = _sequence.loader;
	[COImageLoader sortPaths:loader.pathArray mode:mode descending:descending];
	_sequence = [[COReadingSequence alloc] initWithLoader:loader outerArchive:nil];
	_anchorPage = (int)[_sequence.items indexOfObject:child] + 1;
	_sortMode = mode;
	if (mode != 1) _unshuffledSortMode = mode;
	_descending = descending;
}
@end
