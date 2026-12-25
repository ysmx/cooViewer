#import "COReadingSession.h"
#import "COReadingNavigation.h"
#import "COReadingPosition.h"
#import "COImageLoader.h"

@implementation COBookShuffle {
	NSArray<NSNumber *> *_saved, *_display;
	BOOL _descending;
}

- (instancetype)initWithOrderedPages:(NSArray<NSString *> *)ordered descending:(BOOL)descending
					 displayedPages:(NSArray<NSString *> *)displayed pairings:(NSArray<NSString *> *)pairings
{
	if (!(self = [super init]) || !ordered.count || ordered.count != displayed.count) return nil;
	_descending = descending;
	_orderedPages = [ordered copy];
	_orderedPairings = [pairings copy];
	_saved = COIndexesInSavedOrder(ordered, displayed, NO);
	if (!_saved) return nil;
	NSMutableArray *inverse = [_saved mutableCopy];
	for (NSUInteger i = 0; i < _saved.count; i++) inverse[_saved[i].unsignedIntegerValue] = @(i);
	_display = inverse;
	return self;
}

- (int)savedIndexForDisplayIndex:(int)index
{
	return index >= 0 && index < _saved.count ? _saved[index].intValue : index;
}

- (int)displayIndexForSavedIndex:(int)index
{
	return index >= 0 && index < _display.count ? _display[index].intValue : index;
}

- (void)useSavedOrderDescending:(BOOL)descending
{
	if (_descending == descending) return;
	_descending = descending;
	_orderedPages = _orderedPages.reverseObjectEnumerator.allObjects;
	_display = _display.reverseObjectEnumerator.allObjects;
	NSMutableArray *saved = [NSMutableArray arrayWithCapacity:_saved.count];
	for (NSNumber *index in _saved) [saved addObject:@(_saved.count - 1 - index.unsignedIntegerValue)];
	_saved = saved;
}

- (NSArray *)bookmarks:(NSArray *)bookmarks usingIndexes:(NSArray<NSNumber *> *)indexes
{
	if (!bookmarks.count) return bookmarks;
	NSMutableArray *result = [bookmarks mutableCopy];
	for (NSUInteger i = 0; i < bookmarks.count; i++) {
		NSDictionary *mark = bookmarks[i];
		int page = [mark[@"page"] intValue];
		if (page < 1 || page > indexes.count || [mark[@"unresolvedImagePage"] boolValue]) continue;
		NSMutableDictionary *mapped = [mark mutableCopy];
		NSNumber *number = @(indexes[page - 1].intValue + 1);
		mapped[@"page"] = [mark[@"page"] isKindOfClass:NSString.class] ? number.stringValue : number;
		result[i] = mapped;
	}
	return result;
}

- (NSArray *)bookmarksForSaving:(NSArray *)bookmarks { return [self bookmarks:bookmarks usingIndexes:_saved]; }
- (NSArray *)bookmarksForDisplay:(NSArray *)bookmarks { return [self bookmarks:bookmarks usingIndexes:_display]; }
@end

@implementation COReadingLocation {
	__weak COReadingSequence *_boundSequence;
	COImageLoaderMode _mode;
	NSArray<NSString *> *_items;
	NSArray<NSString *> *_order;
}

- (instancetype)initWithSequence:(COReadingSequence *)sequence range:(NSRange)range shuffled:(BOOL)shuffled
{
	if (!(self = [super init]) || !range.length || range.location >= sequence.items.count ||
		range.length > sequence.items.count - range.location) return nil;
	_mode = sequence.loader.mode;
	_kind = COReadingKindForLoader(sequence.loader);
	_recursive = sequence.recursive;
	_photoSequence = sequence.loader.isPhotoSequence;
	[self bindToSequence:sequence range:range shuffled:shuffled];
	return self;
}

- (void)bindToSequence:(COReadingSequence *)sequence range:(NSRange)range shuffled:(BOOL)shuffled
{
	// Reopening and reordering revalidate the range here. Live labels can
	// then identify its order without resolving aliases or retaining a loader.
	_boundSequence = sequence;
	_path = sequence.root;
	_range = range;
	_order = shuffled && !sequence.listing ? sequence.items : nil;
	_items = [sequence.items subarrayWithRange:range];
}

- (BOOL)isBoundToSequence:(COReadingSequence *)sequence
{
	return sequence && _boundSequence == sequence;
}

- (BOOL)shuffled { return _order != nil; }

- (void)updatePairings:(NSArray *)pairings inSequence:(COReadingSequence *)sequence
{
	if (_order && _order == sequence.items) self.shuffledPairings = pairings;
}

- (NSRange)labelRange
{
	return _canPair ? NSMakeRange(_range.location + (_backwardPair ? 1 : 0), 1) : _range;
}

- (BOOL)matchesModeOfLoader:(COImageLoader *)loader
{
	return loader && loader.mode == _mode && loader.isPhotoSequence == _photoSequence &&
		(loader.mode != COImageLoaderModeDirectory || loader.readSubFolder == _recursive);
}

// Some page names include the enclosing book's path. Only a move or rename
// needs to rewrite them, even when locating a spread in a very long list.
- (NSArray<NSString *> *)items:(NSArray<NSString *> *)items underRoot:(NSString *)root
{
	if ([_path isEqual:root]) return items;
	NSString *prefix = [_path stringByAppendingString:@"/"];
	NSMutableArray *renamed = [NSMutableArray arrayWithCapacity:items.count];
	for (NSString *item in items)
		[renamed addObject:[item hasPrefix:prefix] ? [root stringByAppendingString:[item substringFromIndex:_path.length]] : item];
	return renamed;
}

- (void)restoreOrderInLoader:(COImageLoader *)loader
{
	if (!_order) return;
	NSArray *order = [self items:_order underRoot:loader.filePath];
	[loader.pathArray setArray:COPathsInSavedOrder(loader.pathArray, order, YES)];
}

- (NSRange)rangeInLoader:(COImageLoader *)loader allowRelocation:(BOOL)relocate
{
	NSArray *paths = loader.pathArray;
	if (loader.showsEmptyPlaceholder || _range.length > paths.count) return NSMakeRange(0, 0);
	NSArray *items = [self items:_items underRoot:loader.filePath];
	if (NSMaxRange(_range) <= paths.count && [[paths subarrayWithRange:_range] isEqualToArray:items]) return _range;
	if (relocate) {
		for (NSUInteger i = 0; i + _range.length <= paths.count; i++) {
			if (![paths[i] isEqual:items.firstObject]) continue;
			NSRange candidate = NSMakeRange(i, _range.length);
			if ([[paths subarrayWithRange:candidate] isEqualToArray:items]) return candidate;
		}
	}
	return NSMakeRange(0, 0);
}
@end

@implementation COSwitchbackMove {
	int _first, _anchor;
	BOOL _twoPages;
	BOOL (^_canPair)(NSSize, int);
}
- (instancetype)initTo:(COReadingLocation *)destination from:(COReadingLocation *)origin
{
	if ((self = [super init])) {
		_destination = destination;
		_origin = origin;
		self.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	return self;
}

// Snapshot the pairing rules on the main thread. The worker never reads the
// live cursor or a location that can be rebound while it is reading.
- (void)prepareInSequence:(COReadingSequence *)sequence atIndex:(int)index
{
	_sequence = sequence;
	_first = index;
	_twoPages = _destination.range.length == 2;
	_canPair = _destination.canPair;
	_anchor = _canPair && _destination.backwardPair ? 1 : 0;
}

- (NSImage *)originalAtOffset:(int)offset
{
	NSInteger index = (NSInteger)_first + offset;
	if (index < 0 || index >= _sequence.items.count) return nil;
	NSString *item = _sequence.items[index];
	return [_sequence.loader.requests sourceForItem:item priority:COReadSelected owner:self].image;
}

- (void)main
{
	@autoreleasepool {
		// An undecoded selection can be a wide page at either end of the
		// candidate spread. A known spread always requires both originals.
		NSImage *anchor = [self originalAtOffset:_anchor];
		if (!anchor || self.cancelled) return;
		if (_twoPages && (!_canPair || _canPair(anchor.size, _anchor))) {
			NSImage *other = [self originalAtOffset:1 - _anchor];
			if (!other || self.cancelled) return;
			if (!_canPair || _canPair(other.size, 1 - _anchor)) {
				_preparedIndex = _first;
				_pages = _anchor ? @[other, anchor] : @[anchor, other];
				return;
			}
		}
		_preparedIndex = _first + _anchor;
		_pages = @[anchor];
	}
}
@end

@implementation COReadingSession {
	NSMutableDictionary<id<NSCopying>, NSArray<NSString *> *> *_folderShuffles;
}

// Use the identity captured at open, even if the folder has since been
// replaced at the same path. Some volumes only support path-based lookup.
static id<NSCopying> COFolderShuffleKey(NSString *path, NSDictionary *reference)
{
	NSDictionary *identity = reference ? reference[@"fileIdentity"] : COBookFileIdentity(path);
	return identity ?: path.precomposedStringWithCanonicalMapping;
}

- (NSArray<NSString *> *)shuffledNamesForFolder:(NSString *)path reference:(NSDictionary *)reference
{
	if (!_folderShuffles.count || !path.length) return nil;
	return _folderShuffles[COFolderShuffleKey(path, reference)];
}

- (void)setFolderShuffled:(BOOL)shuffled sequence:(COReadingSequence *)sequence reference:(NSDictionary *)reference
{
	if (COReadingKindForLoader(sequence.loader) != COReadingFolder || !sequence.root.length) return;
	if (!shuffled && !_folderShuffles.count) return;
	id<NSCopying> key = COFolderShuffleKey(sequence.root, reference);
	if (!shuffled) {
		[_folderShuffles removeObjectForKey:key];
		return;
	}
	if (!_folderShuffles) _folderShuffles = [NSMutableDictionary dictionary];
	// The immutable snapshot can also be read by sibling and preview workers.
	_folderShuffles[key] = COFolderItemNames(sequence.items);
}

- (NSRange)currentRange
{
	return _displayedRange.length ? _displayedRange : _targetRange;
}

- (void)resetViewport
{
	_displayedRange = _targetRange = NSMakeRange(0, 0);
}

- (void)remember:(COReadingLocation *)location
{
	[self cancelSwitchback];
	_remembered = location;
	_returnLocation = nil;
}

- (void)forget:(COReadingLocation *)location
{
	if (!location) return;
	if (location == _remembered) [self remember:nil];
	else if (location == _returnLocation) {
		[self cancelSwitchback];
		_returnLocation = nil;
	}
}

- (COSwitchbackMove *)beginSwitchbackFrom:(COReadingLocation *)origin returning:(BOOL)returning
{
	COReadingLocation *destination = returning ? _returnLocation : _remembered;
	if (!destination || _pending || (!returning && !origin)) return nil;
	_pending = [[COSwitchbackMove alloc] initTo:destination from:returning ? nil : origin];
	return _pending;
}

- (void)cancelSwitchback
{
	[_pending cancel];
	_pending = nil;
}

- (BOOL)commitSwitchback:(COSwitchbackMove *)move inSequence:(COReadingSequence *)sequence shuffled:(BOOL)shuffled
{
	if (!move || move != _pending || !_displayedRange.length) return NO;
	[move.destination bindToSequence:sequence range:_displayedRange shuffled:shuffled];
	move.destination.canPair = nil;
	if (move.origin) _returnLocation = move.origin;
	_pending = nil;
	return YES;
}
@end
