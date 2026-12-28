#import "COReadingPosition.h"
#import "COImageLoader.h"
#import "COSavedSearch.h"
#import "cooViewer-Swift.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

@interface COReadingPosition ()
- (instancetype)initInSequence:(COReadingSequence *)sequence index:(int)index original:(NSString *)original;
@end

@interface COOriginalFile ()
- (instancetype)initWithPath:(NSString *)path expectedVersion:(NSArray *)version;
@end

@interface COReadingSequence ()
@property (nonatomic, readonly) NSArray *outerVersion;
@end

@implementation COReadingSequence {
	NSString *_outerArchive;
	NSNumber *_hasMultipleFolders;
}

- (instancetype)initWithLoader:(COImageLoader *)loader outerArchive:(COImageLoader *)archive
{
	if (!(self = [super init]) || !loader) return nil;
	_loader = loader;
	_root = loader.filePath;
	_recursive = loader.readSubFolder;
	_listing = loader.isBookShelf;
	_outerArchive = [archive.filePath copy];
	_outerVersion = archive.documentVersion;
	_items = loader.showsEmptyPlaceholder ? @[] : [loader.pathArray copy];
	return self;
}

+ (BOOL)settings:(NSDictionary *)settings matchLoader:(COImageLoader *)loader defaultRecursive:(BOOL)recursive
{
	if (loader.searchResults) return COIsSavedSearchPath(settings[@"temppath"]);
	if (loader.isImageFolderBook || [settings[@"imageFolderBook"] boolValue])
		return loader.isImageFolderBook && [settings[@"imageFolderBook"] boolValue] &&
			loader.readSubFolder == [settings[@"directoryRecursive"] boolValue];
	NSNumber *traversal = settings[@"directoryRecursive"];
	// The same directory can back a shelf and a separate sequence of photos.
	// Before b16 a recursive directory with no shelf flag was a continuous read.
	BOOL photos = [settings[@"photoSequence"] boolValue] || (traversal.boolValue && !settings[@"shelfReadSubFolder"]);
	if (photos != loader.isPhotoSequence) return NO;
	// A folder that temporarily has no displayable entries still owns its
	// shelf bookmarks, even while the viewer shows the empty placeholder.
	if (settings[@"shelfReadSubFolder"]) return loader.listsFolderItems;
	if (traversal) return loader.mode == COImageLoaderModeDirectory && loader.readSubFolder == traversal.boolValue;
	// Do not assign a legacy recursive page number to a child folder.
	return !(recursive && loader.listedFolders.count);
}

- (BOOL)hasMultipleFolders
{
	// Membership is fixed for a published sequence. A shortcut refresh must
	// not scan every path again when the selection or a grid cell changes.
	if (!_hasMultipleFolders) _hasMultipleFolders = @(_loader.hasMultipleFolders);
	return _hasMultipleFolders.boolValue;
}

- (COReadingPosition *)positionAtIndex:(int)index
{
	if (index < 0 || index >= _items.count || index >= _loader.itemCount ||
		![_items[index] isEqual:_loader.pathArray[index]]) return nil;
	return [[COReadingPosition alloc] initInSequence:self index:index
		original:_outerArchive ?: [_loader itemPathAtIndex:index]];
}

// Recursive reading keeps each folder's first and last page independent.
// Use the published order, including when a grid is prepared in the background.
- (BOOL)canStartSpreadAtIndex:(int)index
{
	if (!_loader.supportsSpreads || index < 0 || (NSUInteger)index + 1 >= _items.count) return NO;
	if ([_loader originalIndex:index + 1] != [_loader originalIndex:index] + 1) return NO;
	return !_recursive || !_loader.usesImagePages ||
		[_items[index].stringByDeletingLastPathComponent isEqual:_items[index + 1].stringByDeletingLastPathComponent];
}

- (int)pairingStartForIndex:(int)index
{
	if ([self canStartSpreadAtIndex:index]) return index;
	return index > 0 && [self canStartSpreadAtIndex:index - 1] ? index - 1 : -1;
}

// A temporary error image can be drawn but cannot stand in for a page
// in the reusable composite. This test never touches the disk.
- (NSArray *)spreadVersionForFirstImage:(NSImage *)first secondImage:(NSImage *)second
{
	NSArray *a = [COImageSource versionOfImage:first], *b = [COImageSource versionOfImage:second];
	if (!a || !b || !_loader.supportsSpreads) return nil;
	if (_loader.usesImagePages) return @[a, b];
	NSArray *version = _loader.documentVersion;
	return [version isEqual:a] && [version isEqual:b] ? version : nil;
}

// Explicit pairing changes a saved preference. Only current originals
// can authorize the edit, including the enclosing book of a nested archive.
- (BOOL)canPairImage:(NSImage *)first withImage:(NSImage *)second atIndex:(int)index
{
	NSArray *version = [self spreadVersionForFirstImage:first secondImage:second];
	if (!version || ![self canStartSpreadAtIndex:index]) return NO;
	if (_loader.usesImagePages)
		return [version[0] isEqual:COFileVersion(_items[index])] && [version[1] isEqual:COFileVersion(_items[index + 1])];
	return [version isEqual:COFileVersion(_root)] &&
		(!_outerArchive || [_outerVersion isEqual:COFileVersion(_outerArchive)]);
}

- (BOOL)containsBookmark:(NSDictionary *)bookmark lookup:(COItemLookup *)lookup
{
	int page = [bookmark[@"page"] intValue];
	if (page < 1 || page > _items.count || [bookmark[@"unresolvedImagePage"] boolValue]) return NO;
	NSDictionary *item = bookmark[@"shelfItem"];
	NSString *path = _items[page - 1];
	COSearchResults *results = _loader.searchResults;
	if (results && (![item[@"temppath"] isEqual:path] || ![results containsOriginalAtPath:path])) return NO;
	if (item[@"searchSession"]) return [item[@"searchSession"] isEqual:[results sessionIdentityForPath:path]];
	NSDictionary *identity = item[@"fileIdentity"];
	if (!identity) return !results;
	return [identity isEqual:lookup ? [lookup identityAtIndex:page - 1] : COBookFileIdentity(path)];
}

- (BOOL)containsBookmark:(NSDictionary *)bookmark
{
	return [self containsBookmark:bookmark lookup:nil];
}

- (NSDictionary *)bookmarkIn:(NSArray<NSDictionary *> *)marks afterPage:(NSNumber *)current forward:(BOOL)forward
{
	if (!_items.count || !marks.count) return nil;
	NSMutableArray *pages = [NSMutableArray arrayWithCapacity:marks.count];
	for (NSDictionary *mark in marks) [pages addObject:@([mark[@"page"] intValue])];
	COItemLookup *lookup = [[COItemLookup alloc] initWithItems:_items];
	NSInteger index = [ViewerBookmarkSearch firstIndexInPages:pages afterPage:current forward:forward accepting:^BOOL(NSInteger i) {
		return [self containsBookmark:marks[i] lookup:lookup];
	}];
	return index == NSNotFound ? nil : marks[index];
}

- (NSArray<NSDictionary *> *)availableBookmarks:(NSArray<NSDictionary *> *)bookmarks
{
	COItemLookup *lookup = [[COItemLookup alloc] initWithItems:_items];
	NSMutableArray *available = [NSMutableArray arrayWithCapacity:bookmarks.count];
	for (NSDictionary *bookmark in bookmarks)
		if ([self containsBookmark:bookmark lookup:lookup]) [available addObject:bookmark];
	return available;
}
@end

@implementation COReadingPosition {
	NSArray *_displayedVersion;
}
- (instancetype)initInSequence:(COReadingSequence *)sequence index:(int)index original:(NSString *)original
{
	if (!(self = [super init])) return nil;
	_sequence = sequence;
	_index = index;
	_item = sequence.items[index];
	_originalPath = original;
	COImageLoader *loader = sequence.loader;
	_folder = [loader.listedFolders containsObject:_item];
	_cover = [loader isCoverAtIndex:index];
	NSString *path = [loader openablePathAtIndex:index];
	if (![path isEqual:sequence.root] && (loader.isBookShelf || [COImageLoader isBookPath:path]))
		_openPath = path;
	return self;
}

- (COReadingPosition *)positionForImage:(NSImage *)image
{
	NSArray *version = [COImageSource versionOfImage:image];
	if (!version) return self;
	// A nested book reads an extracted copy, but all file actions refer
	// to the archive that supplied the extraction.
	COReadingPosition *shown = [[COReadingPosition alloc] initInSequence:_sequence index:_index original:_originalPath];
	NSArray *document = _sequence.loader.documentVersion;
	if (!document || [document isEqual:version]) {
		shown->_displayedVersion = [_originalPath isEqual:_sequence.root] || !_sequence.loader.isInTempDir
			? version : _sequence.outerVersion;
	}
	return shown;
}

- (BOOL)displayedFileHasChanged
{
	if (_sequence.loader.searchResults && ![_sequence.loader.searchResults containsOriginalAtPath:_item]) return YES;
	return _displayedVersion && ![_displayedVersion isEqual:COFileVersion(_originalPath)];
}

- (COOriginalFile *)originalForFileAction
{
	if (!_displayedVersion || (_sequence.loader.searchResults && ![_sequence.loader.searchResults containsOriginalAtPath:_item])) return nil;
	return [[COOriginalFile alloc] initWithPath:_originalPath expectedVersion:_displayedVersion];
}

- (BOOL)belongsTo:(COReadingSequence *)sequence
{
	return sequence && _sequence == sequence && _index < sequence.loader.itemCount &&
		[_item isEqual:sequence.loader.pathArray[_index]];
}
@end

// An alias can follow a replacement at the old path. Only use file
// numbers on volumes advertising persistent IDs and guard against ID reuse.
static NSDictionary *COIdentity(NSString *path, NSMutableDictionary *volumes)
{
	struct stat file;
	if (!path.length || stat(path.fileSystemRepresentation, &file) != 0 || !file.st_birthtimespec.tv_sec) return nil;
	NSString *uuid = volumes[@(file.st_dev)];
	if (!uuid) {
		NSURL *url = [NSURL fileURLWithPath:path isDirectory:S_ISDIR(file.st_mode)];
		NSDictionary *volume = [url resourceValuesForKeys:@[NSURLVolumeIsLocalKey, NSURLVolumeSupportsPersistentIDsKey,
			NSURLVolumeUUIDStringKey] error:NULL];
		if (![volume[NSURLVolumeIsLocalKey] boolValue] || ![volume[NSURLVolumeSupportsPersistentIDsKey] boolValue]) return nil;
		uuid = volume[NSURLVolumeUUIDStringKey];
		if (!uuid) return nil;
		volumes[@(file.st_dev)] = uuid;
	}
	return @{@"volume":uuid, @"file":@(file.st_ino), @"created":@(file.st_birthtimespec.tv_sec),
		@"nanoseconds":@(file.st_birthtimespec.tv_nsec)};
}

NSDictionary *COBookFileIdentity(NSString *path)
{
	return COIdentity(path, nil);
}

@implementation COItemLookup {
	NSArray<NSString *> *_items;
	NSMutableDictionary *_volumes, *_identities, *_indexes;
}

- (instancetype)initWithItems:(NSArray<NSString *> *)items
{
	if ((self = [super init])) _items = items;
	return self;
}

- (NSUInteger)indexOfPath:(NSString *)path
{
	if (!path.length) return NSNotFound;
	if (!_indexes) {
		_indexes = [NSMutableDictionary dictionaryWithCapacity:_items.count];
		NSUInteger i = 0;
		for (NSString *item in _items) {
			NSString *key = item.precomposedStringWithCanonicalMapping;
			if (!_indexes[key]) _indexes[key] = @(i);
			++i;
		}
	}
	NSNumber *index = _indexes[path.precomposedStringWithCanonicalMapping];
	return index ? index.unsignedIntegerValue : NSNotFound;
}

- (NSDictionary *)identityAtIndex:(NSUInteger)index
{
	if (index >= _items.count) return nil;
	if (!_volumes) {
		_volumes = [NSMutableDictionary dictionary];
		_identities = [NSMutableDictionary dictionary];
	}
	NSDictionary *identity = _identities[@(index)];
	if (!identity) {
		identity = COIdentity(_items[index], _volumes);
		if (identity) _identities[@(index)] = identity;
	}
	return identity;
}
@end

@implementation COOriginalFile {
	int _descriptor;
	NSArray *_expectedVersion;
}

// During a single action an open descriptor pins the file even on volumes
// without persistent IDs. Compare the entry itself, never a substituted link.
- (instancetype)initWithPath:(NSString *)path
{
	return [self initWithPath:path expectedVersion:nil];
}

- (instancetype)initWithPath:(NSString *)path expectedVersion:(NSArray *)version
{
	if (!(self = [super init])) return nil;
	_descriptor = -1;
	if (!path.isAbsolutePath) return nil;
	_path = [path copy];
	_expectedVersion = [version copy];
	_descriptor = open(_path.fileSystemRepresentation, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW);
	return [self isUnchanged] ? self : nil;
}

- (void)dealloc
{
	if (_descriptor >= 0) close(_descriptor);
}

- (BOOL)isUnchanged
{
	struct stat original, entry;
	return _descriptor >= 0 && !fstat(_descriptor, &original) && !lstat(_path.fileSystemRepresentation, &entry) &&
		(S_ISREG(entry.st_mode) || S_ISDIR(entry.st_mode)) &&
		original.st_dev == entry.st_dev && original.st_ino == entry.st_ino &&
		(!_expectedVersion || [_expectedVersion isEqual:COFileVersion(_path)]);
}
@end
