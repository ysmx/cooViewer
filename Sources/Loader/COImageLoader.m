#import "XADWrapper.h"
#import "XADItem.h"
#import "Controller.h"
#import "COImageOrder.h"
#import "COSavedSearch.h"
#import "COSmartQuery.h"
#import "cooViewer-Swift.h"
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <sys/stat.h>

static NSError *COReadError(NSInteger code, NSString *path)
{
	return [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:path ? @{NSFilePathErrorKey:path} : nil];
}

@interface COImageLoader ()
@property (nonatomic, copy) NSArray *unfilteredBookmarks;
@property (nonatomic, copy) NSArray *unfilteredMarks;
@property (nonatomic, readwrite, copy) NSSet<NSString *> *listedFolders;
@end
static const NSUInteger COCoverSearchLimit = 4096;

typedef NS_ENUM(NSInteger, COFolderSearch) {
	COFolderEmpty, COFolderFound, COFolderIncomplete, COFolderUnavailable, COFolderCancelled
};

typedef NS_ENUM(NSInteger, COFileKind) {
	COFileUnknown, COFileDirectory, COFilePhoto, COFileArchive, COFilePDF, COFilePackage, COFileSavedSearch
};

// Normalize only the lookup key. The exact path identifies the file on disk,
// the entry inside an archive and the user's saved reading position.
static NSDictionary<NSString *, NSNumber *> *COFileKindsByExtension(void)
{
	static NSDictionary *kinds;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSMutableDictionary *types = [NSMutableDictionary dictionary];
		for (NSDictionary *type in [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleDocumentTypes"]) {
			COFileKind kind = [type[@"LSTypeIsPackage"] boolValue] ? COFilePackage : COFileArchive;
			for (NSString *extension in type[@"CFBundleTypeExtensions"]) types[extension.lowercaseString] = @(kind);
		}
		for (NSString *identifier in NSImage.imageTypes) {
			NSArray *tags = nil;
			if (@available(macOS 11.0, *)) {
				tags = [UTType typeWithIdentifier:identifier].tags[UTTagClassFilenameExtension];
#if __MAC_OS_X_VERSION_MIN_REQUIRED < 110000
			} else {
				tags = [(NSArray *)UTTypeCopyAllTagsWithClass((CFStringRef)identifier, kUTTagClassFilenameExtension) autorelease];
#endif
			}
			for (NSString *tag in tags) types[tag.lowercaseString] = @(COFilePhoto);
		}
		// AppKit also advertises PDF as an image. The reader needs all its pages.
		types[@"pdf"] = @(COFilePDF);
		types[@"savedsearch"] = @(COFileSavedSearch);
		kinds = [types copy];
	});
	return kinds;
}

static COFileKind COFileKindForPath(NSString *path)
{
	NSString *extension = path.pathExtension;
	return extension.length ? [COFileKindsByExtension()[extension.lowercaseString] integerValue] : COFileUnknown;
}

// A suffix describes a format only on a regular file. Use the directory
// listing's cached attributes, following links to files but never into folders.
static COFileKind COEntryKind(NSString *path, NSDictionary *info)
{
	if (!info[NSURLIsDirectoryKey] || !info[NSURLIsRegularFileKey]) {
		struct stat file;
		if (lstat(path.fileSystemRepresentation, &file) != 0) return COFileUnknown;
		if (S_ISDIR(file.st_mode)) return COFileDirectory;
		if (S_ISREG(file.st_mode)) return COFileKindForPath(path);
		if (!S_ISLNK(file.st_mode)) return COFileUnknown;
	} else if (![info[NSURLIsSymbolicLinkKey] boolValue]) {
		if ([info[NSURLIsDirectoryKey] boolValue]) return COFileDirectory;
		return [info[NSURLIsRegularFileKey] boolValue] ? COFileKindForPath(path) : COFileUnknown;
	}
	struct stat target;
	return stat(path.fileSystemRepresentation, &target) == 0 && S_ISREG(target.st_mode) ? COFileKindForPath(path) : COFileUnknown;
}

static BOOL COIsBook(COFileKind kind)
{
	return kind == COFileArchive || kind == COFilePDF;
}

static BOOL COIsListableFile(COFileKind kind)
{
	return kind == COFilePhoto || COIsBook(kind);
}

@implementation COImageLoader
{
	COFolderContent _folderContent;
}
@synthesize readSubFolder;

+ (NSArray<NSString *> *)openableFileExtensions
{
	return COFileKindsByExtension().allKeys;
}

+ (BOOL)isPhotoPath:(NSString *)path
{
	return COFileKindForPath(path) == COFilePhoto;
}

+ (BOOL)isBookPath:(NSString *)path
{
	return COIsBook(COFileKindForPath(path));
}

+ (BOOL)isArchivePath:(NSString *)path
{
	return COFileKindForPath(path) == COFileArchive;
}

- (NSString*)displayPath
{
	return displayPath;
}

- (id)initWithPath:(NSString *)path displayPath:(NSString *)dispPath readSubFolder:(BOOL)boo controller:(id)ctr
	folderContent:(COFolderContent)content previewOperation:(NSOperation *)operation
{
	if (!(self = [super init])) return nil;
	controller = ctr;
	_requests = [[COImageRequests alloc] initWithLoader:self];
	_folderContent = content;
	readSubFolder = boo;
	mode = COImageLoaderModeError;
	filePath = [path copy];
	displayPath = [(dispPath ?: path) copy];
	contentPathArray = [NSMutableArray new];

	previewOperation = operation;
	NSError *error = [self loadContents];
	if ([self shouldCancelContentLoad]) error = COReadError(NSUserCancelledError, displayPath);
	previewOperation = nil;
	controller = nil;
	if (error) {
		_loadError = [error retain];
		// An encrypted archive remains available for a password check.
		if (!self.crypted) mode = COImageLoaderModeError;
		[contentPathArray removeAllObjects];
		self.listedFolders = nil;
		_hasSubfolderContent = NO;
		[self removeTemporaryBooks];
	} else if (!contentPathArray.count) {
		_showsEmptyPlaceholder = YES;
		emptyDisplayPaths = [[NSMutableArray alloc] initWithObjects:@"", nil];
	}
	return self;
}

- (instancetype)initWithPath:(NSString *)path readSubFolder:(BOOL)recursive controller:(id)owner
			  folderContent:(COFolderContent)content
{
	return [self initWithPath:path displayPath:path readSubFolder:recursive controller:owner folderContent:content previewOperation:nil];
}

- (instancetype)initWithSearchResults:(COSearchResults *)results orderedPaths:(NSArray<NSString *> *)paths
{
	if (!(self = [super init])) return nil;
	_searchResults = [results retain];
	filePath = [results.path copy];
	displayPath = [filePath copy];
	mode = COImageLoaderModeSavedSearch;
	_folderContent = COFolderItems;
	self.listedFolders = results.folders;
	contentPathArray = [paths mutableCopy];
	if (!paths.count) {
		_showsEmptyPlaceholder = YES;
		emptyDisplayPaths = [[NSMutableArray alloc] initWithObjects:@"", nil];
	}
	_requests = [[COImageRequests alloc] initWithLoader:self];
	return self;
}

- (NSString *)displayNameForItem:(NSString *)item
{
	return _searchResults ? [_searchResults nameForPath:item] : item.lastPathComponent;
}

- (instancetype)initWithImagesInListing:(COImageLoader *)listing recursive:(BOOL)recursive
{
	if (!(self = [super init])) return nil;
	if (!listing.isBookShelf) { [self release]; return nil; }
	contentPathArray = [NSMutableArray new];
	for (int i = 0; i < listing.itemCount; ++i)
		if (![listing isCoverAtIndex:i]) [contentPathArray addObject:listing.pathArray[i]];
	if (!contentPathArray.count) { [self release]; return nil; }
	filePath = [listing.filePath copy];
	displayPath = [listing.displayPath copy];
	mode = listing.mode;
	_searchResults = [listing.searchResults retain];
	_folderContent = COFolderPagesFromImage;
	readSubFolder = !listing.searchResults && recursive;
	_requests = [[COImageRequests alloc] initWithLoader:self];
	return self;
}

- (instancetype)initForParentPreview:(NSString *)path operation:(NSOperation *)operation
{
	return [self initWithPath:path displayPath:path readSubFolder:NO controller:nil folderContent:COFolderItems previewOperation:operation];
}

- (id)initWithPath:(NSString *)path displayPath:(NSString *)dispPath readSubFolder:(BOOL)boo controller:(id)ctr
{
	return [self initWithPath:path displayPath:dispPath readSubFolder:boo controller:ctr folderContent:COFolderItems previewOperation:nil];
}

- (id)initWithPath:(NSString *)path readSubFolder:(BOOL)boo controller:(id)ctr
{
	return [self initWithPath:path displayPath:path readSubFolder:boo controller:ctr];
}

- (void)removeTemporaryBooks
{
	[nestedBooks release];
	nestedBooks = nil;
	if (tempDir) {
		[NSFileManager.defaultManager removeItemAtPath:tempDir error:NULL];
		[tempDir release];
		tempDir = nil;
	}
}

- (void)dealloc
{
	[self removeTemporaryBooks];
	[filePath release];
	[displayPath release];
	[password release];
	[archiveContainer release];
	[_readingFilter release];
	[_unfilteredBookmarks release];
	[_unfilteredMarks release];
	[contentPathArray release];
	[emptyDisplayPaths release];
	[coverPageCounts release];
	[folderItemCounts release];
	[privateCovers release];
	[_documentVersion release];
	[_loadError release];
	[pdfRep release];
	[_requests release];
	[_listedFolders release];
	[_searchResults release];
	[super dealloc];
}

#pragma mark -
- (NSString *)filePath
{
	return filePath;
}

- (int)itemCount
{
	return (int)self.pathArray.count;
}

- (COImageLoadState)loadState
{
	if ([_loadError.domain isEqual:NSCocoaErrorDomain] && _loadError.code == NSUserCancelledError) return COImageLoadCancelled;
	if (_loadError || mode == COImageLoaderModeError) return COImageLoadFailed;
	if (_showsEmptyPlaceholder) return COImageLoadEmpty;
	return self.realItemCount ? COImageLoadReady : COImageLoadFailed;
}

- (int)realItemCount
{
	return (int)contentPathArray.count;
}

- (BOOL)isCoverAtIndex:(int)index
{
	if (!self.isBookShelf || index < 0 || index >= self.itemCount) return NO;
	NSString *path = contentPathArray[index];
	return [self.listedFolders containsObject:path] || [COImageLoader isBookPath:path];
}

- (BOOL)listsFolderItems
{
	return (mode == COImageLoaderModeDirectory || _searchResults) && _folderContent == COFolderItems;
}

- (BOOL)isBookShelf
{
	return self.listsFolderItems && self.realItemCount > 0;
}

- (BOOL)usesImagePages
{
	return (mode == COImageLoaderModeDirectory || _searchResults) && (_folderContent == COFolderPages || _folderContent == COFolderPagesFromImage);
}

- (BOOL)isPhotoSequence
{
	return self.usesImagePages && _folderContent == COFolderPagesFromImage;
}

- (BOOL)isImageFolderBook
{
	return mode == COImageLoaderModeDirectory && _folderContent == COFolderPages;
}

- (BOOL)usesDocumentPages
{
	return mode == COImageLoaderModeArchive || mode == COImageLoaderModePDF;
}

- (BOOL)supportsSpreads
{
	return !_searchResults && (self.usesImagePages || self.usesDocumentPages);
}

- (int)coverPageCountAtIndex:(int)index
{
	if (!self.listsFolderItems || index < 0 || index >= self.realItemCount) return 0;
	return [self coverPageCountForItem:contentPathArray[index]];
}

- (int)coverPageCountForItem:(NSString *)item
{
	@synchronized (self) { return [coverPageCounts[item] intValue]; }
}

- (void)setCoverPageCount:(int)count forItem:(NSString *)item
{
	@synchronized (self) {
		if (count && !coverPageCounts) coverPageCounts = [NSMutableDictionary new];
		coverPageCounts[item] = count ? @(count) : nil;
	}
}

- (BOOL)allowsPersistentPreviewForItem:(NSString *)item
{
	if (self.loadError || self.showsEmptyPlaceholder || self.isInTempDir || protectedContents || password.length) return NO;
	@synchronized (self) { return ![privateCovers containsObject:item]; }
}

- (COImageLoaderMode)mode
{
	return mode;
}

// Finder and Trash must continue to target the real archive, never a temporary extraction.
- (NSString *)openablePathAtIndex:(int)index
{
	if (index < 0 || index >= self.realItemCount) return nil;
	return nestedBooks[contentPathArray[index]].filePath ?: [self itemPathAtIndex:index];
}

- (NSString *)itemPathAtIndex:(int)index
{
	if (index < 0 || index >= self.realItemCount) return nil;
	return mode == COImageLoaderModeDirectory || mode == COImageLoaderModeSavedSearch ? contentPathArray[index] : filePath;
}

- (NSString *)itemNameAtIndex:(int)index
{
	return index >= 0 && index < self.realItemCount ? contentPathArray[index] : nil;
}

// Continuous reading keeps the folder's single page sequence. Only the label changes.
- (NSString *)sectionAtIndex:(int)index
{
	if (!readSubFolder || mode != COImageLoaderModeDirectory || self.showsEmptyPlaceholder ||
		index < 0 || index >= self.itemCount) return nil;
	NSString *parent = [contentPathArray[index] stringByDeletingLastPathComponent];
	NSString *prefix = [filePath hasSuffix:@"/"] ? filePath : [filePath stringByAppendingString:@"/"];
	return [parent hasPrefix:prefix] && parent.length > prefix.length ? [parent substringFromIndex:prefix.length] : nil;
}

- (BOOL)canSortByDate
{
	return (mode == COImageLoaderModeDirectory && !self.isImageFolderBook) || mode == COImageLoaderModeSavedSearch;
}

// Fresh loaders already have natural order. Restoring saved order, including
// for a read-only parent preview, is not an interactive sort command.
+ (NSArray<NSString *> *)orderedPaths:(NSArray<NSString *> *)paths sort:(NSInteger)order descending:(BOOL)descending
{
	if (order == 2 || order == 3) {
		NSFileAttributeKey key = order == 2 ? NSFileCreationDate : NSFileModificationDate;
		paths = [ViewerFileSort paths:paths sortedByDate:key];
	}
	return descending ? paths.reverseObjectEnumerator.allObjects : paths;
}

- (int)originalIndex:(int)index
{
	return _readingFilter ? (int)[_readingFilter originalIndex:index] : index;
}

- (void)applyReadingFilter:(COReadingFilter *)filter
{
	if (!_readingFilter && !filter) return;
	NSMutableArray *visible = [(filter ? filter.paths : _readingFilter.source) mutableCopy];
	[contentPathArray release];
	contentPathArray = visible;
	[_readingFilter release];
	_readingFilter = [filter retain];
	_showsEmptyPlaceholder = visible.count == 0;
	[emptyDisplayPaths release];
	emptyDisplayPaths = _showsEmptyPlaceholder ? [[NSMutableArray alloc] initWithObjects:@"", nil] : nil;
}

- (void)replaceOrder:(NSArray<NSString *> *)paths
{
	if (paths != contentPathArray) [contentPathArray setArray:paths];
}

- (void)sortBy:(int)mode descending:(BOOL)descending
{
	NSMutableArray *paths = contentPathArray;
	if (mode == 1) {
		for (NSInteger i = (NSInteger)paths.count - 1; i > 0; i--) {
			[paths exchangeObjectAtIndex:i withObjectAtIndex:arc4random_uniform((uint32_t)(i + 1))];
		}
		return;
	}
	if (_searchResults) {
		[self replaceOrder:[_searchResults order:paths sort:mode descending:descending operation:nil]];
		return;
	}
	if (mode == 0) [paths sortUsingSelector:@selector(finderCompareS:)];
	[self replaceOrder:[COImageLoader orderedPaths:paths sort:mode descending:descending]];
}

- (void)applyInitialSort:(NSInteger)order descending:(BOOL)descending
{
	if (_searchResults && (order == 2 || order == 3)) {
		[self sortBy:(int)order descending:descending];
		return;
	}
	[self replaceOrder:[COImageLoader orderedPaths:contentPathArray sort:self.canSortByDate ? order : 0 descending:descending]];
}

- (NSString *)password
{
	return password;
}
- (NSArray<NSString *> *)pathArray
{
	return emptyDisplayPaths ?: contentPathArray;
}
#pragma mark -

- (id)itemAtIndex:(int)index
{
	return [self itemAtIndex:index allowPlaceholder:YES];
}

- (NSImage *)itemAtIndex:(int)index allowPlaceholder:(BOOL)allowPlaceholder
{
	return [self itemAtIndex:index allowPlaceholder:allowPlaceholder thumbnailPixelSize:NSZeroSize thumbnail:NULL];
}

static NSImage *COPNGThumbnail(NSImage *original, NSString *path, NSData *data, NSSize pixelSize)
{
	NSSize size = original.size;
	if (size.width <= 0 || size.height <= 0 || pixelSize.width <= 0 || pixelSize.height <= 0) return nil;
	CGFloat scale = MIN(pixelSize.width / size.width, pixelSize.height / size.height);
	CGFloat limit = ceil(MAX(size.width, size.height) * scale);
	NSImageRep *rep = original.representations.firstObject;
	if (limit >= MAX(rep.pixelsWide, rep.pixelsHigh)) return nil;

	CGImageSourceRef source = data ? CGImageSourceCreateWithData((CFDataRef)data, NULL)
		: CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
	if (!source) return nil;
	CGImageRef reduced = NULL;
	CFStringRef type = CGImageSourceGetType(source);
	if (type && CFEqual(type, CFSTR("public.png")) && CGImageSourceGetCount(source) == 1) {
		NSDictionary *options = @{
			(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
			(id)kCGImageSourceCreateThumbnailWithTransform: @YES,
			(id)kCGImageSourceThumbnailMaxPixelSize: @(limit),
			(id)kCGImageSourceShouldCacheImmediately: @YES
		};
		reduced = CGImageSourceCreateThumbnailAtIndex(source, 0, (CFDictionaryRef)options);
	}
	CFRelease(source);
	if (!reduced) return nil;
	// AppKit accounts for DPI and @2x names. Pairing must use the same size as the full page.
	NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithCGImage:reduced] autorelease];
	CGImageRelease(reduced);
	bitmap.size = size;
	NSImage *result = [[[NSImage alloc] initWithSize:size] autorelease];
	[result addRepresentation:bitmap];
	return result;
}

- (NSNumber *)folderItemCountForItem:(NSString *)item
{
	@synchronized (self) { return [[folderItemCounts[item] retain] autorelease]; }
}

// Use the same direct children for navigation and for the caption. A child
// folder contributes one entry regardless of where its cover was found.
- (NSArray *)filesInDirectory:(NSString *)directory entries:(NSArray *)entries folders:(NSMutableArray *)folders
					operation:(NSOperation *)operation
{
	NSMutableArray *files = [NSMutableArray array];
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey];
	for (NSURL *entry in entries) {
		if (operation.cancelled || [self shouldCancelContentLoad]) return nil;
		NSDictionary *info = [entry resourceValuesForKeys:keys error:nil];
		NSString *name = entry.lastPathComponent;
		NSString *path = [directory stringByAppendingPathComponent:name];
		COFileKind kind = COEntryKind(path, info);
		if (kind == COFileDirectory) {
			if (![name hasPrefix:@"."] && [self containsBookAtPath:path operation:operation]) [folders addObject:path];
		} else if (COIsListableFile(kind)) [files addObject:path];
	}
	if (operation.cancelled || [self shouldCancelContentLoad]) return nil;
	return files;
}

// The budget bounds candidate decoding and descent. Unrelated files do not
// use it up. In particular, a partial search is never evidence of emptiness.
- (COFolderSearch)visitBookFiles:(NSString *)directory depth:(NSUInteger)depth remaining:(NSUInteger *)remaining
						  limit:(NSUInteger)limit operation:(NSOperation *)operation countItems:(BOOL)countItems reliable:(BOOL *)reliable
						  query:(COSmartQuery *)query match:(BOOL (^)(NSString *))match
{
	if (operation.cancelled || [self shouldCancelContentLoad]) return COFolderCancelled;
	countItems = countItems && ![self folderItemCountForItem:directory];
	NSURL *url = [NSURL fileURLWithPath:directory isDirectory:YES];
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey, NSURLIsPackageKey, NSURLIsHiddenKey, NSURLIsRegularFileKey];
	NSFileManager *manager = NSFileManager.defaultManager;
	NSArray *(^contents)(void) = ^NSArray *{
		NSDictionary *info = [url resourceValuesForKeys:keys error:nil];
		if (!info) return nil;
		if ([info[NSURLIsHiddenKey] boolValue] || [info[NSURLIsSymbolicLinkKey] boolValue] ||
			([info[NSURLIsPackageKey] boolValue] && COFileKindForPath(directory) != COFilePackage))
			return @[];
		if (!depth || !*remaining) return @[];
		return [manager contentsOfDirectoryAtURL:url includingPropertiesForKeys:keys
			options:countItems ? 0 : NSDirectoryEnumerationSkipsHiddenFiles error:nil];
	};
	// Background exploration yields after each directory, including inside
	// a deep, empty sibling. Opening a book is already on the disk queue.
	COReadPriority priority = match ? COReadPreview : COReadAhead;
	NSArray *entries = operation ? [COImageRequests readWithPriority:priority owner:operation block:contents] : contents();
	if (operation.cancelled) return COFolderCancelled;
	if (!entries || !depth || !*remaining) {
		if (reliable) *reliable = NO;
		return entries ? COFolderIncomplete : COFolderUnavailable;
	}
	if (countItems) {
		NSMutableArray *folders = [NSMutableArray array];
		NSArray *files = [self filesInDirectory:directory entries:entries folders:folders operation:operation];
		if (!files) return COFolderCancelled;
		@synchronized (self) {
			if (!folderItemCounts) folderItemCounts = [NSMutableDictionary new];
			folderItemCounts[directory] = @(files.count + folders.count);
		}
	}
	if (!limit) return COFolderEmpty;
	COFolderSearch result = COFolderEmpty;
	// Only the actual cover and mosaic need Finder order.
	if (match) entries = [entries sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
		return [a.lastPathComponent finderCompareS:b.lastPathComponent];
	}];
	for (NSURL *entry in entries) {
		if (operation.cancelled || [self shouldCancelContentLoad]) return COFolderCancelled;
		NSDictionary *values = [entry resourceValuesForKeys:keys error:nil];
		if (!values) {
			if (reliable) *reliable = NO;
			continue;
		}
		if ([values[NSURLIsSymbolicLinkKey] boolValue] || [values[NSURLIsHiddenKey] boolValue]) continue;
		// Keep the same root spelling as the listing, including aliased volume paths.
		NSString *path = [directory stringByAppendingPathComponent:entry.lastPathComponent];
		COFileKind kind = COEntryKind(path, values);
		if (kind != COFileDirectory && !COIsListableFile(kind)) continue;
		if (query && kind == COFileDirectory && ![query allowsDescentInto:path]) continue;
		if (!*remaining) return COFolderIncomplete;
		--*remaining;
		if (kind == COFileDirectory) {
			COFolderSearch child = [self visitBookFiles:path depth:depth - 1 remaining:remaining
				limit:1 operation:operation countItems:NO reliable:reliable query:query match:match];
			if (child == COFolderCancelled) return child;
			if (child == COFolderIncomplete) result = child;
			if (child != COFolderFound) continue;
		} else if (match) {
			if (!match(path)) continue;
		} else if (operation) {
			NSNumber *readable = [COImageRequests readWithPriority:priority owner:operation block:^id{
				return @([manager isReadableFileAtPath:path]);
			}];
			if (!readable.boolValue) continue;
		} else if (![manager isReadableFileAtPath:path]) continue;
		if (--limit == 0) return COFolderFound;
	}
	return result;
}

- (NSArray<NSString *> *)validatedPreviewPathsAtPath:(NSString *)path versions:(NSArray<NSArray *> *)versions
							limit:(NSUInteger)limit operation:(NSOperation *)operation countItems:(BOOL)countItems
{
	if (operation.cancelled || !limit || limit > COCoverSearchLimit || ![versions isKindOfClass:NSArray.class] ||
		!versions.count || versions.count > COCoverSearchLimit) return @[];
	NSUInteger budget = COCoverSearchLimit;
	NSMutableArray *paths = [NSMutableArray arrayWithCapacity:limit];
	__block BOOL reliable = YES;
	__block NSUInteger index = 0;
	// Reproduce cover selection, including failures inside the same child
	// directory. Only a successful cover consumes that child's mosaic slot.
	COFolderSearch result = [self visitBookFiles:path depth:32 remaining:&budget limit:limit
		operation:operation countItems:countItems reliable:&reliable query:nil match:^BOOL(NSString *candidate) {
			if (!reliable) return YES;
			if (index < versions.count) {
				if (![versions[index] isEqual:COFileVersion(candidate)]) {
					reliable = NO;
					return YES;
				}
				if (++index < versions.count) return NO;
			}
			[paths addObject:candidate];
			return YES;
		}];
	return reliable && index == versions.count && result != COFolderCancelled ? paths : @[];
}

- (BOOL)containsBookAtPath:(NSString *)directory operation:(NSOperation *)operation
{
	NSUInteger budget = COCoverSearchLimit;
	COFolderSearch state = [self visitBookFiles:directory depth:32 remaining:&budget limit:1 operation:operation countItems:NO reliable:NULL query:nil match:nil];
	// The directory is a real navigation target even if a preview cannot yet be found.
	return state == COFolderFound || state == COFolderIncomplete;
}

- (NSArray *)siblingBookPaths
{
	return [self siblingBookPathsForOperation:nil];
}

- (NSArray *)siblingBookPathsForOperation:(NSOperation *)operation
{
	return [self siblingBookPathsOf:filePath operation:operation];
}

- (NSArray *)siblingBookPathsOf:(NSString *)child operation:(NSOperation *)operation
{
	NSString *parent = child.stringByDeletingLastPathComponent;
	NSFileManager *manager = NSFileManager.defaultManager;
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey, NSURLIsHiddenKey];
	NSArray *entries = [COImageRequests readWithPriority:COReadAhead owner:operation block:^id{
		return [manager contentsOfDirectoryAtURL:[NSURL fileURLWithPath:parent isDirectory:YES]
			includingPropertiesForKeys:keys options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
	}];
	NSMutableArray *paths = [NSMutableArray array];
	for (NSURL *entry in entries) {
		if (operation.cancelled || [self shouldCancelContentLoad]) return nil;
		NSDictionary *values = [entry resourceValuesForKeys:keys error:nil];
		if (!values || [values[NSURLIsHiddenKey] boolValue]) continue;
		NSString *path = [parent stringByAppendingPathComponent:entry.lastPathComponent];
		COFileKind kind = COEntryKind(path, values);
		if (kind == COFileDirectory) {
			// The open directory already proved it has content.
			if ((![path isEqual:child] || self.showsEmptyPlaceholder) &&
				![self containsBookAtPath:path operation:operation]) continue;
		} else if (!COIsBook(kind)) continue;
		[paths addObject:path];
	}
	[paths sortUsingSelector:@selector(finderCompareS:)];
	return paths;
}

- (NSImage *)coverAtPath:(NSString *)path pixelSize:(NSSize)size thumbnail:(NSImage **)thumbnail
			   pageCount:(NSNumber **)count retry:(BOOL *)retry query:(COSmartQuery *)query operation:(NSOperation *)operation
{
	if ([COImageLoader isBookPath:path]) {
		// Browsing a folder must not prompt for passwords for unopened books.
		COImageLoader *book = [[[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil] autorelease];
		if (!book || book.loadError) {
			if (retry && (![book.loadError.domain isEqual:NSCocoaErrorDomain] ||
				book.loadError.code != NSFileReadCorruptFileError)) *retry = YES;
			return nil;
		}
		if (book.loadState == COImageLoadEmpty) {
			if (count) *count = @0;
			return nil;
		}
		if (![book allowsPersistentPreviewForItem:path]) {
			@synchronized (self) {
				if (!privateCovers) privateCovers = [NSMutableSet new];
				[privateCovers addObject:path];
			}
		}
		for (int i = 0; i < MIN(book.realItemCount, (int)COCoverSearchLimit); ++i) {
			if (operation.cancelled || [self shouldCancelContentLoad]) break;
			if (query && ![query matchesPage:[book itemNameAtIndex:i] inBook:path]) continue;
			NSImage *image = [book itemAtIndex:i allowPlaceholder:NO thumbnailPixelSize:size thumbnail:thumbnail];
			if (image) {
				if (count) *count = @(book.realItemCount);
				return image;
			}
		}
		// The archive opened but none of its page reads succeeded.
		if (retry) *retry = YES;
		return nil;
	}
	NSImage *image = [[[NSImage alloc] initWithContentsOfFile:path] autorelease];
	if (!image.isValid || !image.representations.count) {
		if (retry && ![NSFileManager.defaultManager isReadableFileAtPath:path]) *retry = YES;
		return nil;
	}
	if (thumbnail && [path.pathExtension caseInsensitiveCompare:@"png"] == NSOrderedSame)
		*thumbnail = COPNGThumbnail(image, path, nil, size);
	return image;
}

- (NSImage *)coverForEntry:(NSString *)path pixelSize:(NSSize)size thumbnail:(NSImage **)thumbnail
				 coverPath:(NSString **)coverPath emptyBook:(BOOL *)emptyBook
{
	BOOL folder = NO;
	[NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&folder];
	if (!folder) {
		// Zero is an observed empty book. A missing count means no book
		// was read, so a failed image must remain retryable.
		NSNumber *pages = nil;
		NSImage *image = [self coverAtPath:path pixelSize:size thumbnail:thumbnail pageCount:&pages retry:NULL query:nil operation:nil];
		if (pages || !image) [self setCoverPageCount:pages.intValue forItem:path];
		if (emptyBook) *emptyBook = [pages isEqual:@0];
		return image;
	}

	NSMutableArray *versions = [NSMutableArray array];
	__block BOOL reliable = YES;
	__block NSImage *cover = nil;
	NSUInteger budget = COCoverSearchLimit;
	COFolderSearch result = [self visitBookFiles:path depth:32 remaining:&budget limit:1 operation:nil
		countItems:NO reliable:&reliable query:nil match:^BOOL(NSString *candidate) {
			NSArray *before = COFileVersion(candidate);
			BOOL retry = NO;
			cover = [self coverAtPath:candidate pixelSize:size thumbnail:thumbnail pageCount:NULL retry:&retry query:nil operation:nil];
			if (retry || ![before isEqual:COFileVersion(candidate)]) reliable = NO;
			if (reliable) [versions addObject:before];
			if (cover && coverPath) *coverPath = candidate;
			return cover != nil;
		}];
	if (cover && reliable && result == COFolderFound) {
		[COImageSource attachCoverVersions:versions toImage:cover];
		if (thumbnail && *thumbnail) [COImageSource attachCoverVersions:versions toImage:*thumbnail];
	}
	return cover;
}

- (NSImage *)originalForItem:(NSString *)item coverPath:(NSString **)coverPath emptyBook:(BOOL *)emptyBook
{
	if (coverPath) *coverPath = nil;
	if (emptyBook) *emptyBook = NO;
	if (self.loadError || !item.length) return nil;
	if (mode == COImageLoaderModeDirectory || mode == COImageLoaderModeSavedSearch) {
		return [self coverForEntry:item pixelSize:NSZeroSize thumbnail:NULL coverPath:coverPath emptyBook:emptyBook];
	}
	return [self imageForItem:item thumbnailPixelSize:NSZeroSize thumbnail:NULL];
}

// Keep only a reduced bitmap. In particular, a preview must not retain an open
// PDF or six full-size image representations, or share their mutable page state.
static NSImage *COReducedImage(NSImage *image, NSInteger limit)
{
	NSSize size = image.size;
	if (size.width <= 0 || size.height <= 0 || limit <= 0) return nil;
	// A PDF has no fixed pixel limit. A Retina bitmap can have more
	// pixels than points, so preserve the extra detail on a large shelf.
	CGFloat scale = MIN(limit, 4096) / MAX(size.width, size.height);
	if (![image isKindOfClass:COPDFImage.class]) {
		NSImageRep *rep = image.representations.firstObject;
		CGFloat pixels = MAX(rep.pixelsWide, rep.pixelsHigh);
		scale = MIN(scale, MAX(1, pixels / MAX(size.width, size.height)));
	}
	NSInteger w = MAX(1, round(size.width * scale)), h = MAX(1, round(size.height * scale));
	NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h
		bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
		bytesPerRow:0 bitsPerPixel:0] autorelease];
	if (!bitmap) return nil;
	[NSGraphicsContext saveGraphicsState];
	NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
	NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;
	[image drawInRect:NSMakeRect(0, 0, w, h) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
	[NSGraphicsContext restoreGraphicsState];
	NSImage *result = [[[NSImage alloc] initWithSize:NSMakeSize(w, h)] autorelease];
	[result addRepresentation:bitmap];
	return result;
}

- (NSImage *)thumbnailForItem:(NSString *)item pixels:(NSSize)pixels originalSize:(NSSize *)originalSize
				   coverPath:(NSString **)coverPath
{
	COImageSource *source = [_requests previewForItem:item pixels:pixels priority:COReadVisible owner:nil];
	if (coverPath) *coverPath = source.coverPath;
	if (originalSize) *originalSize = source.originalSize;
	return source.image;
}

- (NSImage *)thumbnailForSource:(COImageSource *)source pixels:(NSSize)pixels originalSize:(NSSize *)originalSize
{
	if (originalSize) *originalSize = NSZeroSize;
	if (!source || pixels.width <= 0 || pixels.height <= 0) return nil;
	NSImage *image = source.image ?: [NSImage imageNamed:source.emptyBook ? @"empty" : @"broken"];
	// A PDF thumbnail must not change the reader's current page. Rasterizing
	// a bitmap copy also keeps AppKit drawing off the disk queue.
	image = COImageForRendering(image);
	NSSize size = image.size;
	if (originalSize) *originalSize = size;
	if (size.width <= 0 || size.height <= 0) return nil;
	CGFloat ratio = MIN(pixels.width / size.width, pixels.height / size.height);
	return COReducedImage(image, MAX(1, ceil(MAX(size.width, size.height) * ratio)));
}

- (NSArray<NSImage *> *)folderSamplesAtPath:(NSString *)directory cover:(COImageSource *)cover pixelLimit:(NSInteger)limit
								 operation:(NSOperation *)operation progress:(void (^)(NSArray<NSImage *> *))progress
{
	NSArray *tiles = [self folderTilesAtPath:directory cover:cover pixelLimit:limit operation:operation resuming:nil query:nil
		progress:^(NSArray *row) { if (progress) progress([row valueForKey:@"image"]); }];
	return [tiles valueForKey:@"image"];
}

- (NSArray<COImageSource *> *)folderTilesAtPath:(NSString *)directory cover:(COImageSource *)cover pixelLimit:(NSInteger)limit
									operation:(NSOperation *)operation resuming:(NSArray<COImageSource *> *)row query:(COSmartQuery *)query
									 progress:(void (^)(NSArray<COImageSource *> *))progress
{
	if ([_searchResults hasChangedHitAtPath:directory]) return @[];
	NSMutableArray *tiles = [NSMutableArray arrayWithCapacity:6];
	NSSize pixels = NSMakeSize(limit, limit);
	// A normal cover may precede every matching page, even inside a book.
	COImageSource *first = query ? nil : cover ?: row.firstObject ?: [_requests previewForItem:directory pixels:pixels priority:COReadPreview owner:operation];
	if (operation.cancelled) return tiles;
	// Match the accepted cover, not the first filename. Unreadable images
	// and nested directories must count exactly as they did for the shelf.
	NSUInteger budget = COCoverSearchLimit;
	__block BOOL reachedCover = query != nil;
	[self visitBookFiles:directory depth:32 remaining:&budget limit:((query || first.coverPath) ? 6 : 0)
		operation:operation countItems:YES reliable:NULL query:query match:^BOOL(NSString *candidate) {
		@autoreleasepool {
			// Earlier candidates failed when the cover was chosen.
			if (!reachedCover && ![candidate isEqual:first.coverPath]) return NO;
			reachedCover = YES;
			COImageSource *tile = tiles.count < row.count ? row[tiles.count] : nil;
			if (![candidate isEqual:tile.coverPath]) {
				if (query && [COImageLoader isBookPath:candidate]) {
					if (![query allowsDescentInto:candidate]) return NO;
					tile = [COImageRequests readWithPriority:COReadPreview owner:operation block:^id{
						NSImage *thumb = nil;
						NSImage *page = [self coverAtPath:candidate pixelSize:pixels thumbnail:&thumb
							pageCount:NULL retry:NULL query:query operation:operation];
						return [COImageSource folderCover:thumb ?: COReducedImage(COImageForRendering(page), limit) path:candidate];
					}];
				} else if (query && ![query matchesPage:candidate inBook:nil]) {
					return NO;
				} else if ([candidate isEqual:first.coverPath]) {
					NSImage *image = cover ? COReducedImage(COImageForRendering(first.image), limit) : first.image;
					tile = [COImageSource folderCover:image path:candidate version:first.coverVersion];
				} else {
					COImageSource *sample = [_requests previewForItem:candidate pixels:pixels priority:COReadPreview owner:operation];
					tile = [COImageSource folderCover:sample.image path:candidate version:sample.version];
				}
			}
			if (!tile || operation.cancelled) return NO;
			[tiles addObject:tile];
			if (tiles.count == 3 && progress && ![tiles isEqual:row]) progress([NSArray arrayWithArray:tiles]);
			return YES;
		}
	}];
	return tiles;
}

- (NSImage *)itemAtIndex:(int)index allowPlaceholder:(BOOL)allowPlaceholder
	  thumbnailPixelSize:(NSSize)pixelSize thumbnail:(NSImage **)thumbnail
{
	if (thumbnail) *thumbnail = nil;
	if (index < 0 || index >= self.itemCount) return nil;
	if (self.showsEmptyPlaceholder && _readingFilter && allowPlaceholder)
		return [COReadingFilterEditor emptyImageForName:self.displayPath.lastPathComponent query:_readingFilter.query];
	if (self.showsEmptyPlaceholder) return allowPlaceholder ? [NSImage imageNamed:@"empty"] : nil;
	NSString *backing = [self itemPathAtIndex:index];
	NSArray *version = COFileVersion(backing);
	NSImage *image = nil;
	if (version && (!_documentVersion || [version isEqual:_documentVersion])) {
		image = [self imageForItem:contentPathArray[index] thumbnailPixelSize:pixelSize thumbnail:thumbnail];
		if (image && [version isEqual:COFileVersion(backing)]) {
			[COImageSource attachVersion:version toImage:image];
			if (thumbnail && *thumbnail) [COImageSource attachVersion:version toImage:*thumbnail];
			return image;
		}
	}
	if (thumbnail) *thumbnail = nil;
	return allowPlaceholder ? [NSImage imageNamed:@"broken"] : nil;
}

// Entry tables and page names are independent of the mutable display order.
- (NSImage *)imageForItem:(NSString *)path thumbnailPixelSize:(NSSize)pixelSize thumbnail:(NSImage **)thumbnail
{
	COImageLoader *child = nestedBooks[path];
	if (child) return [child imageForItem:path thumbnailPixelSize:pixelSize thumbnail:thumbnail];
	if (mode == COImageLoaderModePDF) {
		int page = path.lastPathComponent.intValue - 1;
		return [[[COPDFImage alloc] initWithPDFRep:pdfRep page:page] autorelease];
	}
	if (mode == COImageLoaderModeArchive) {
		if (path.length <= displayPath.length || ![path hasPrefix:displayPath] ||
			[path characterAtIndex:displayPath.length] != '/') return nil;
		NSData *data = [archiveContainer itemForPath:[path substringFromIndex:displayPath.length + 1]];
		NSImage *image = data.length ? [[[NSImage alloc] initWithData:data] autorelease] : nil;
		if (!image.isValid || !image.representations.count) return nil;
		if (thumbnail && [path.pathExtension caseInsensitiveCompare:@"png"] == NSOrderedSame)
			*thumbnail = COPNGThumbnail(image, path, data, pixelSize);
		return image;
	}
	return [self coverForEntry:path pixelSize:pixelSize thumbnail:thumbnail coverPath:NULL emptyBook:NULL];
}

#pragma mark -
- (BOOL)hasMultipleFolders
{
	if (_searchResults) return NO;
	NSString *first = [contentPathArray.firstObject stringByDeletingLastPathComponent];
	for (NSString *path in contentPathArray) {
		if (![first isEqualToString:path.stringByDeletingLastPathComponent]) return YES;
	}
	return NO;
}

- (int)nextFolder:(int)now
{
	int count = self.realItemCount;
	if (now < 1 || now > count) return 0;
	NSString *folder = [contentPathArray[now - 1] stringByDeletingLastPathComponent];
	for (int i = now; i < count; ++i) {
		if (![folder isEqualToString:[contentPathArray[i] stringByDeletingLastPathComponent]]) return i;
	}
	for (int i = 0; i < now - 1; ++i) {
		if (![folder isEqualToString:[contentPathArray[i] stringByDeletingLastPathComponent]]) return i;
	}
	return 0;
}
- (int)prevFolder:(int)now
{
	// now is one-based. Jump to the start of the folder containing the
	// preceding page, wrapping from the first page to the last folder.
	int count = (int)contentPathArray.count;
	if (now < 1 || now > count) return 0;
	int index = now == 1 ? count - 1 : now - 2;
	NSString *folder = [contentPathArray[index] stringByDeletingLastPathComponent];
	while (index > 0 && [folder isEqualToString:[contentPathArray[index - 1] stringByDeletingLastPathComponent]]) {
		index--;
	}
	return index;
}
#pragma mark -

- (BOOL)crypted
{
	return archiveContainer.crypted;
}

- (void)setPassword:(NSString *)inStr
{
	if (!archiveContainer) return;
	passwordVerified = NO;
	NSString *candidate = [inStr copy];
	[password release];
	password = candidate;
	[archiveContainer setPassword:password];
}

- (BOOL)checkPassword
{
	if (!self.crypted || passwordVerified) return YES;
	if (!password) return NO;
	passwordVerified = [archiveContainer checkPassword];
	return passwordVerified;
}

- (BOOL)checkAndSetPassword:(NSString *)newPassword
{
	[self setPassword:newPassword];
	return [self checkPassword];
}

- (BOOL)isInTempDir
{
	return inTempDir;
}

- (void)setInTempDir:(BOOL)b
{
	inTempDir = b;
}

#pragma mark - Enumeration

- (BOOL)shouldCancelContentLoad
{
	if (previewOperation.cancelled) return YES;
	NSNumber *sequenceNumber = [[[NSThread currentThread] threadDictionary] objectForKey:@"COOpenPageLoadSequence"];
	if (!sequenceNumber || !controller || ![controller respondsToSelector:@selector(isCurrentOpenPageLoadSequence:)]) {
		return NO;
	}
	return ![controller isCurrentOpenPageLoadSequence:sequenceNumber];
}

// Image sequences collect photos. Legacy flat numbering also counts books.
// A folder with a file extension is still a directory.
- (NSError *)collectFilesInDirectory:(NSString *)directory
{
	NSURL *root = [NSURL fileURLWithPath:directory isDirectory:YES];
	BOOL imagesOnly = self.usesImagePages;
	NSDirectoryEnumerationOptions options = imagesOnly ? NSDirectoryEnumerationSkipsPackageDescendants : 0;
	if (!readSubFolder) options |= NSDirectoryEnumerationSkipsSubdirectoryDescendants;
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey];
	__block NSError *failure = nil;
	NSDirectoryEnumerator *files = [NSFileManager.defaultManager enumeratorAtURL:root
		includingPropertiesForKeys:keys options:options errorHandler:^BOOL(NSURL *url, NSError *error) {
			failure = [error retain];
			return NO;
		}];
	if (!files) return [failure autorelease] ?: COReadError(NSFileReadUnknownError, directory);
	for (NSURL *entry in files) {
		if ([self shouldCancelContentLoad]) return COReadError(NSUserCancelledError, displayPath);
		NSError *error = nil;
		NSDictionary *info = [entry resourceValuesForKeys:keys error:&error];
		if (!info) return error ?: COReadError(NSFileReadUnknownError, entry.path);
		COFileKind kind = COEntryKind(entry.path, info);
		if (kind == COFileDirectory) {
			if (imagesOnly && [entry.lastPathComponent hasPrefix:@"."]) [files skipDescendants];
			continue;
		}
		if (imagesOnly ? kind != COFilePhoto : !COIsListableFile(kind)) continue;
		// NSURL may resolve a prefix such as /var to /private/var. Keep
		// the same root spelling as the shelf and its saved positions.
		NSString *relative = entry.lastPathComponent;
		NSUInteger depth = files.level;
		if (depth > 1) {
			if (imagesOnly) _hasSubfolderContent = YES;
			NSArray *components = entry.pathComponents;
			relative = [NSString pathWithComponents:[components subarrayWithRange:NSMakeRange(components.count - depth, depth)]];
		}
		[contentPathArray addObject:[directory stringByAppendingPathComponent:relative]];
	}
	return [failure autorelease];
}

- (NSError *)collectShelf
{
	readSubFolder = NO;
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey];
	NSURL *root = [NSURL fileURLWithPath:filePath isDirectory:YES];
	NSError *error = nil;
	NSArray *entries = [NSFileManager.defaultManager contentsOfDirectoryAtURL:root
		includingPropertiesForKeys:keys options:0 error:&error];
	if (!entries) return error ?: COReadError(NSFileReadUnknownError, filePath);
	NSMutableArray *folders = [NSMutableArray array];
	NSArray *files = [self filesInDirectory:filePath entries:entries folders:folders operation:nil];
	if (!files) return COReadError(NSUserCancelledError, displayPath);
	self.listedFolders = [NSSet setWithArray:folders];
	_hasSubfolderContent = folders.count > 0;
	[contentPathArray addObjectsFromArray:folders];
	[contentPathArray addObjectsFromArray:files];
	return nil;
}

- (NSError *)collectSearchPaths:(NSArray<NSString *> *)paths
{
	_searchResults = [[COSearchResults alloc] initWithPath:filePath matches:paths operation:previewOperation];
	if (!_searchResults) return COReadError(NSUserCancelledError, displayPath);
	self.listedFolders = _searchResults.folders;
	[contentPathArray addObjectsFromArray:_searchResults.paths];
	return nil;
}

- (NSError *)collectSavedSearch
{
	NSError *error = nil;
	COSavedSearch *search = [[[COSavedSearch alloc] initWithPath:filePath error:&error] autorelease];
	NSArray *paths = [search matchesForOperation:previewOperation error:&error];
	return paths ? [self collectSearchPaths:paths] : error;
}

- (NSError *)collectPDF
{
	NSError *error = nil;
	pdfRep = [[COPDFImageRep imageRepWithContentsOfFile:filePath error:&error] retain];
	if (!pdfRep) return error ?: COReadError(NSFileReadCorruptFileError, displayPath);
	protectedContents = pdfRep.encrypted;
	for (NSInteger i = 0; i < pdfRep.pageCount; ++i) {
		if ([self shouldCancelContentLoad]) return COReadError(NSUserCancelledError, displayPath);
		[contentPathArray addObject:[NSString stringWithFormat:@"%@/%ld.pdf", displayPath, (long)i + 1]];
	}
	return nil;
}

// Each nested book gets its own directory. Archive paths are display names,
// never parent directories to create in the filesystem.
- (NSString *)extractBook:(XADItem *)entry error:(NSError **)error
{
	NSFileManager *manager = NSFileManager.defaultManager;
	NSDictionary *attributes = @{NSFilePosixPermissions:@0700};
	if (!tempDir) {
		NSString *name = [@"cooViewer." stringByAppendingString:NSUUID.UUID.UUIDString];
		NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
		if (![manager createDirectoryAtPath:root withIntermediateDirectories:NO attributes:attributes error:error]) return nil;
		tempDir = [root copy];
	}
	NSString *directory = [tempDir stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
	if (![manager createDirectoryAtPath:directory withIntermediateDirectories:NO attributes:attributes error:error]) return nil;
	NSString *destination = [directory stringByAppendingPathComponent:entry.path.lastPathComponent];
	if (![entry extractToPath:destination error:error]) return nil;
	return destination;
}

- (NSError *)collectArchive
{
	NSError *error = nil;
	archiveContainer = [[XADWrapper alloc] initWithPath:filePath error:&error];
	if (!archiveContainer) return error ?: COReadError(NSFileReadCorruptFileError, displayPath);
	protectedContents = self.crypted;
	if (![self checkPassword]) {
		if (![controller respondsToSelector:@selector(askInArchivePassword:)])
			return COReadError(NSFileReadNoPermissionError, displayPath);
		[controller askInArchivePassword:self];
		if (![self checkPassword]) return COReadError(NSUserCancelledError, displayPath);
	}

	NSMutableDictionary *children = [NSMutableDictionary dictionary];
	for (XADItem *entry in archiveContainer.contents) {
		if ([self shouldCancelContentLoad]) return COReadError(NSUserCancelledError, displayPath);
		NSString *name = entry.path;
		// Finder metadata can have the same extension as a page or a nested book.
		NSString *leaf = name.lastPathComponent;
		if ([leaf hasPrefix:@"._"] || [name hasPrefix:@"__MACOSX/"] || [name containsString:@"/__MACOSX/"]) continue;
		COFileKind kind = COFileKindForPath(leaf);
		if (COIsBook(kind)) {
			NSString *path = [self extractBook:entry error:&error];
			NSString *label = [displayPath stringByAppendingPathComponent:name];
			if (!path) return error ?: COReadError(NSFileReadCorruptFileError, label);
			COImageLoader *child = [[[COImageLoader alloc] initWithPath:path displayPath:label
				readSubFolder:NO controller:controller folderContent:COFolderItems previewOperation:previewOperation] autorelease];
			if (!child || child.loadError) return child.loadError ?: COReadError(NSFileReadCorruptFileError, label);
			[child setInTempDir:YES];
			if (child->protectedContents) protectedContents = YES;
			for (NSString *page in child->contentPathArray) {
				if (!children[page]) children[page] = child;
				[contentPathArray addObject:page];
			}
		} else if (!entry.empty && kind == COFilePhoto) {
			[contentPathArray addObject:[NSString stringWithFormat:@"%@/%@", displayPath, name]];
		}
	}
	nestedBooks = [children copy];
	return nil;
}

- (NSError *)loadContents
{
	if ([self shouldCancelContentLoad]) return COReadError(NSUserCancelledError, displayPath);
	if (!filePath.length) return COReadError(NSFileReadInvalidFileNameError, filePath);
	struct stat file;
	if (stat(filePath.fileSystemRepresentation, &file) != 0) {
		int cause = errno;
		NSInteger code = cause == ENOENT || cause == ENOTDIR ? NSFileReadNoSuchFileError :
			cause == EACCES || cause == EPERM ? NSFileReadNoPermissionError : NSFileReadUnknownError;
		return [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:@{NSFilePathErrorKey:filePath,
			NSUnderlyingErrorKey:[NSError errorWithDomain:NSPOSIXErrorDomain code:cause userInfo:nil]}];
	}
	NSError *error = nil;
	COFileKind kind = COFileKindForPath(filePath);
	if (S_ISDIR(file.st_mode)) {
		mode = COImageLoaderModeDirectory;
		error = _folderContent == COFolderItems ? [self collectShelf] : [self collectFilesInDirectory:filePath];
	} else if (_folderContent == COFolderPagesFromImage || !S_ISREG(file.st_mode)) {
		return COReadError(NSFileReadInvalidFileNameError, displayPath);
	} else if (kind == COFileSavedSearch) {
		mode = COImageLoaderModeSavedSearch;
		readSubFolder = NO;
		_folderContent = COFolderItems;
		error = [self collectSavedSearch];
	} else if (COIsBook(kind)) {
		_documentVersion = [COFileVersion(filePath) retain];
		mode = kind == COFilePDF ? COImageLoaderModePDF : COImageLoaderModeArchive;
		error = mode == COImageLoaderModePDF ? [self collectPDF] : [self collectArchive];
		if (!error && ![_documentVersion isEqual:COFileVersion(filePath)])
			return COReadError(NSFileReadUnknownError, displayPath);
	} else {
		return COReadError(NSFileReadInvalidFileNameError, displayPath);
	}
	if (!error && mode != COImageLoaderModePDF && !_searchResults) [contentPathArray sortUsingSelector:@selector(finderCompareS:)];
	return error;
}

@end
