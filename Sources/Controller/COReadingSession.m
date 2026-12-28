#import "COReadingSession.h"
#import "COBookRecords.h"
#import "COReadingNavigation.h"
#import "COReadingPosition.h"
#import "COImageOrder.h"

@implementation COBookShuffle {
	NSArray<NSNumber *> *_saved, *_display;
	BOOL _descending;
}

- (instancetype)initWithOrderedPages:(NSArray<NSString *> *)ordered descending:(BOOL)descending
					 displayedPages:(NSArray<NSString *> *)displayed pairings:(NSArray *)pairings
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

- (BOOL)useSavedOrderDescending:(BOOL)descending
{
	if (_descending == descending) return NO;
	_descending = descending;
	_orderedPages = _orderedPages.reverseObjectEnumerator.allObjects;
	_orderedPairings = COReversedPairings(_orderedPairings, _orderedPages.count);
	_display = _display.reverseObjectEnumerator.allObjects;
	NSMutableArray *saved = [NSMutableArray arrayWithCapacity:_saved.count];
	for (NSNumber *index in _saved) [saved addObject:@(_saved.count - 1 - index.unsignedIntegerValue)];
	_saved = saved;
	return YES;
}

- (NSArray *)bookmarksForSaving:(NSArray *)bookmarks
{
	return COMapBookmarkPages(bookmarks, _saved.count, ^NSUInteger(NSUInteger index) {
		return self->_saved[index].unsignedIntegerValue;
	});
}

- (NSArray *)bookmarksForDisplay:(NSArray *)bookmarks
{
	return COMapBookmarkPages(bookmarks, _display.count, ^NSUInteger(NSUInteger index) {
		return self->_display[index].unsignedIntegerValue;
	});
}
@end

@implementation COReadingLocation {
	__weak COReadingSequence *_boundSequence;
	COImageLoaderMode _mode;
	NSArray<NSString *> *_items;
	NSArray *_imageIdentities;
	NSArray<NSString *> *_order;
}

- (instancetype)initWithSequence:(COReadingSequence *)sequence range:(NSRange)range shuffled:(BOOL)shuffled
{
	// An empty search can be the return side of a switchback. It has a
	// display placeholder but no page or original to bind to that slot.
	BOOL empty = sequence.loader.searchResults && sequence.loader.showsEmptyPlaceholder;
	if (!(self = [super init]) || (!range.length && !empty) || range.location > sequence.items.count ||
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
	if (sequence.loader.usesImagePages) {
		NSMutableArray *identities = [NSMutableArray arrayWithCapacity:range.length];
		for (NSString *path in _items) [identities addObject:COBookFileIdentity(path) ?: NSNull.null];
		_imageIdentities = identities;
	}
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
	return loader && loader.mode == _mode && COReadingKindForLoader(loader) == _kind &&
		(loader.mode != COImageLoaderModeDirectory || (loader.readSubFolder == _recursive && loader.isPhotoSequence == _photoSequence));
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
	[loader replaceOrder:COPathsInSavedOrder(loader.pathArray, order, YES)];
}

- (NSRange)rangeInLoader:(COImageLoader *)loader allowRelocation:(BOOL)relocate
{
	NSArray *paths = loader.pathArray;
	if (loader.showsEmptyPlaceholder || _range.length > paths.count) return NSMakeRange(0, 0);
	NSArray *items = [self items:_items underRoot:loader.filePath];
	// Replacing one side of a remembered spread can leave both names intact.
	for (NSUInteger i = 0; i < _imageIdentities.count; i++)
		if (_imageIdentities[i] != NSNull.null && ![_imageIdentities[i] isEqual:COBookFileIdentity(items[i])])
			return NSMakeRange(0, 0);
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

@interface COSwitchbackMove ()
@property (atomic, readwrite) int preparedIndex;
@property (atomic, copy, readwrite) NSArray<NSImage *> *pages;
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
				self.preparedIndex = _first;
				self.pages = _anchor ? @[other, anchor] : @[anchor, other];
				return;
			}
		}
		self.preparedIndex = _first + _anchor;
		self.pages = @[anchor];
	}
}
@end

@interface COFolderViewState ()
@property (nonatomic, copy) NSArray<NSString *> *shuffledNames;
@property (nonatomic, copy) NSDictionary *overrides;
@end

@implementation COFolderViewState
@end

COReadingSettings COResolveViewSettings(NSUserDefaults *defaults, NSDictionary *record, COImageLoader *loader,
										COFolderViewState *state)
{
	if (!state.overrides.count) return COResolveReadingSettings(defaults, record, loader);
	NSMutableDictionary *settings = [record mutableCopy] ?: [NSMutableDictionary new];
	[settings addEntriesFromDictionary:state.overrides];
	return COResolveReadingSettings(defaults, settings, loader);
}

@implementation COReadingSession {
	__weak COImageLoader *_displayedBook;
	NSMutableDictionary<id<NSCopying>, COFolderViewState *> *_folders;
}

// Use the identity captured at open, even if the folder has since been
// replaced at the same path. Some volumes only support path-based lookup.
static id<NSCopying> COFolderKey(NSString *path, NSDictionary *reference)
{
	NSDictionary *identity = reference ? reference[@"fileIdentity"] : COBookFileIdentity(path);
	return identity ?: path.precomposedStringWithCanonicalMapping;
}

- (COFolderViewState *)stateForFolder:(NSString *)path reference:(NSDictionary *)reference
{
	if (!_folders.count || !path.length) return nil;
	return _folders[COFolderKey(path, reference)];
}

- (void)storeFolder:(id<NSCopying>)key names:(NSArray *)names overrides:(NSDictionary *)overrides
{
	if (!names && !overrides.count) {
		[_folders removeObjectForKey:key];
		return;
	}
	COFolderViewState *state = [COFolderViewState new];
	state.shuffledNames = names;
	state.overrides = overrides;
	if (!_folders) _folders = [NSMutableDictionary dictionary];
	_folders[key] = state;
}

- (void)setFolderAtPath:(NSString *)path reference:(NSDictionary *)reference shuffledNames:(NSArray<NSString *> *)names
{
	if (!path.length || (!names && !_folders.count)) return;
	id<NSCopying> key = COFolderKey(path, reference);
	[self storeFolder:key names:names overrides:_folders[key].overrides];
}

- (void)updateFolderAtPath:(NSString *)path reference:(NSDictionary *)reference changes:(NSDictionary *)changes saved:(BOOL)saved
{
	if (!path.length || (saved && !_folders.count)) return;
	id<NSCopying> key = COFolderKey(path, reference);
	COFolderViewState *previous = _folders[key];
	NSMutableDictionary *overrides = [previous.overrides mutableCopy] ?: [NSMutableDictionary new];
	if (!changes) [overrides removeAllObjects];
	else {
		// Persisted edits supersede temporary choices for just those fields.
		for (NSString *field in changes) overrides[field] = saved ? nil : changes[field];
	}
	[self storeFolder:key names:previous.shuffledNames overrides:overrides];
}

- (void)setFolderShuffled:(BOOL)shuffled sequence:(COReadingSequence *)sequence reference:(NSDictionary *)reference
{
	if (!sequence.loader.listsFolderItems) return;
	[self setFolderAtPath:sequence.root reference:reference
			shuffledNames:shuffled ? COFolderItemNames(sequence.items) : nil];
}

- (void)updateFolderSettings:(NSDictionary *)changes saved:(BOOL)saved sequence:(COReadingSequence *)sequence
				   reference:(NSDictionary *)reference
{
	if (!sequence.loader.listsFolderItems) return;
	[self updateFolderAtPath:sequence.root reference:reference changes:changes saved:saved];
}

- (void)showRange:(NSRange)range inSequence:(COReadingSequence *)sequence
{
	_displayedRange = range;
	if (range.length && NSMaxRange(range) <= sequence.items.count) _displayedBook = sequence.loader;
}

// The initial decode may still fail. Once the book has been shown, a
// subsequent jump or re-sort selects a real item even before its pixels
// arrive. A different loader must establish its own first presentation.
- (COReadingPosition *)resumePositionInSequence:(COReadingSequence *)sequence
{
	if (!_displayedBook || _displayedBook != sequence.loader) return nil;
	NSRange selected = _targetRange.length ? _targetRange : _displayedRange;
	return selected.length ? [sequence positionAtIndex:(int)selected.location] : nil;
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
	NSRange range = sequence.loader.showsEmptyPlaceholder ? NSMakeRange(0, 0) : _displayedRange;
	[move.destination bindToSequence:sequence range:range shuffled:shuffled];
	move.destination.canPair = nil;
	if (move.origin) _returnLocation = move.origin;
	_pending = nil;
	return YES;
}
@end
