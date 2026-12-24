#import "COReadingSession.h"
#import "COReadingNavigation.h"
#import "COReadingPosition.h"
#import "COImageLoader.h"

@implementation COReadingLocation {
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
	_path = sequence.root;
	_range = range;
	_order = shuffled ? sequence.items : nil;
	_items = [sequence.items subarrayWithRange:range];
}

- (BOOL)shuffled { return _order != nil; }

- (NSRange)labelRange
{
	return _canPair ? NSMakeRange(_range.location + (_backwardPair ? 1 : 0), 1) : _range;
}

- (NSRange)selectionInPages:(NSArray<NSImage *> *)pages
{
	if (pages.count != _range.length) return NSMakeRange(0, 0);
	if (_canPair && pages.count == 2 && !_canPair(pages[0], pages[1])) return NSMakeRange(_backwardPair ? 1 : 0, 1);
	return NSMakeRange(0, pages.count);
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

@implementation COSwitchbackMove
- (instancetype)initTo:(COReadingLocation *)destination from:(COReadingLocation *)origin
{
	if ((self = [super init])) {
		_destination = destination;
		_origin = origin;
	}
	return self;
}
@end

@implementation COReadingSession
- (NSRange)currentRange
{
	if (_displayedRange.length) return _displayedRange;
	// B may interrupt the very first read after a shuffle. Until B succeeds
	// that selection remains current, even if neither image has arrived.
	if (_pending) return (_pending.origin ?: _remembered).range;
	return _targetRange;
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
	[_pending.preparation cancel];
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
