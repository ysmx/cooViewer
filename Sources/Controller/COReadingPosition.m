#import "COReadingPosition.h"
#import "COImageLoader.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

@interface COReadingPosition ()
- (instancetype)initInSequence:(COReadingSequence *)sequence index:(int)index original:(NSString *)original;
@end

@implementation COReadingSequence {
	NSString *_outerArchive;
	NSNumber *_hasMultipleFolders;
}

- (instancetype)initWithLoader:(COImageLoader *)loader outerArchive:(NSString *)archive
{
	if (!(self = [super init]) || !loader) return nil;
	_loader = loader;
	_root = loader.filePath;
	_recursive = loader.readSubFolder;
	_listing = loader.isBookShelf;
	_outerArchive = [archive copy];
	_items = loader.showsEmptyPlaceholder ? @[] : [loader.pathArray copy];
	return self;
}

+ (BOOL)settings:(NSDictionary *)settings matchLoader:(COImageLoader *)loader defaultRecursive:(BOOL)recursive
{
	NSNumber *traversal = settings[@"directoryRecursive"];
	// The same directory can back a shelf and a separate sequence of photos.
	// Before b16 a recursive directory with no shelf flag was a continuous read.
	BOOL photos = [settings[@"photoSequence"] boolValue] || (traversal.boolValue && !settings[@"shelfReadSubFolder"]);
	if (photos != loader.isPhotoSequence) return NO;
	// A folder that temporarily has no displayable entries still owns its
	// shelf bookmarks, even while the viewer shows the empty placeholder.
	if (settings[@"shelfReadSubFolder"]) return loader.mode == COImageLoaderModeDirectory && !loader.isPhotoSequence;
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

+ (BOOL)bookmark:(NSDictionary *)bookmark belongsToItems:(NSArray<NSString *> *)items
{
	int page = [bookmark[@"page"] intValue];
	if (page < 1 || page > items.count || [bookmark[@"unresolvedImagePage"] boolValue]) return NO;
	NSDictionary *identity = bookmark[@"shelfItem"][@"fileIdentity"];
	return !identity || [identity isEqual:COBookFileIdentity(items[page - 1])];
}

+ (NSArray<NSDictionary *> *)availableBookmarks:(NSArray<NSDictionary *> *)bookmarks inItems:(NSArray<NSString *> *)items
{
	NSMutableArray *available = [NSMutableArray arrayWithCapacity:bookmarks.count];
	for (NSDictionary *bookmark in bookmarks)
		if ([self bookmark:bookmark belongsToItems:items]) [available addObject:bookmark];
	return available;
}
@end

@implementation COReadingPosition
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
	if (![path isEqual:sequence.root] && (loader.isBookShelf || [[COImageLoader fileTypes] containsObject:path.pathExtension.lowercaseString]))
		_openPath = path;
	return self;
}

- (BOOL)belongsTo:(COReadingSequence *)sequence
{
	return sequence && _sequence == sequence && _index < sequence.loader.itemCount &&
		[_item isEqual:sequence.loader.pathArray[_index]];
}
@end

// Carbon aliases can follow a replacement at the old path. Only use file
// numbers on volumes advertising persistent IDs and guard against ID reuse.
NSDictionary *COBookFileIdentity(NSString *path)
{
	struct stat file;
	if (!path.length || stat(path.fileSystemRepresentation, &file) != 0 || !file.st_birthtimespec.tv_sec) return nil;
	NSURL *url = [NSURL fileURLWithPath:path];
	NSDictionary *volume = [url resourceValuesForKeys:@[NSURLVolumeIsLocalKey, NSURLVolumeSupportsPersistentIDsKey,
		NSURLVolumeUUIDStringKey] error:NULL];
	if (![volume[NSURLVolumeIsLocalKey] boolValue] || ![volume[NSURLVolumeSupportsPersistentIDsKey] boolValue] ||
		!volume[NSURLVolumeUUIDStringKey]) return nil;
	return @{@"volume": volume[NSURLVolumeUUIDStringKey], @"file": @(file.st_ino),
		@"created": @(file.st_birthtimespec.tv_sec), @"nanoseconds": @(file.st_birthtimespec.tv_nsec)};
}

@implementation COOriginalFile {
	int _descriptor;
}

// During a single action an open descriptor pins the file even on volumes
// without persistent IDs. Compare the entry itself, never a substituted link.
- (instancetype)initWithPath:(NSString *)path
{
	if (!(self = [super init])) return nil;
	_descriptor = -1;
	if (!path.isAbsolutePath) return nil;
	_path = [path copy];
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
		original.st_dev == entry.st_dev && original.st_ino == entry.st_ino;
}
@end
