#import "XADWrapper.h"
#import "XADItem.h"
#import "Controller.h"
#import "COImageLoader.h"
#import "cooViewer-Swift.h"
#import <ImageIO/ImageIO.h>

@interface COImageLoader(private)
-(void)content;
-(BOOL)shouldCancelContentLoad;
-(BOOL)checkArchiveContainer:(int)index;
-(BOOL)uncompressToTempDir:(NSString*)file;
//-(BOOL)uncompressAllFileToTempDir;
-(BOOL)co_appendFilteredPaths:(NSArray*)candidateArray toArray:(NSMutableArray*)pathArray pathPrefix:(NSString*)pathPrefix cancelContext:(NSString*)context;
-(BOOL)co_shouldAbortContentLoad:(NSString*)context;
@end
@interface COImageLoader ()
@property (nonatomic, readwrite, copy) NSSet<NSString *> *listedFolders;
@end
static const NSUInteger COCoverSearchLimit = 4096;

typedef NS_ENUM(NSInteger, COFolderSearch) {
	COFolderEmpty, COFolderFound, COFolderIncomplete, COFolderUnavailable, COFolderCancelled
};
static NSArray *_COImageLoader_fileTypes=nil;
static NSArray *_COImageLoader_archiveTypes=nil;
@implementation COImageLoader
@synthesize readSubFolder;
+(NSArray *)fileTypes
{
	//COImageLoaderで読み込める種類(スマートフォルダとフォルダ以外)
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		id types = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleDocumentTypes"];
		id object,inner;
		NSMutableArray *array = [NSMutableArray array];
		NSEnumerator *enu = [types objectEnumerator];
		while (object=[enu nextObject]) {
            if ((inner = [object objectForKey:@"CFBundleTypeExtensions"])) {
				[array addObjectsFromArray:inner];
			}
		}
		[array removeObjectsInArray:[NSImage imageFileTypes]];
		[array removeObjectsInArray:[NSArray arrayWithObjects:@"savedSearch",nil]];
		[array addObject:@"pdf"];
		_COImageLoader_fileTypes = [[NSArray arrayWithArray:array] retain];
	});
	return _COImageLoader_fileTypes;
	//return [NSArray arrayWithObjects:@"zip",@"cbz",@"rar",@"cbr",@"lzh",@"lha",@"7z",@"sit",@"pdf",@"cvbdl",nil];
}
+(NSArray *)archiveTypes
{
	//COImageLoaderで読み込めるアーカイブ
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSMutableArray *temp = [NSMutableArray arrayWithArray:[COImageLoader fileTypes]];
		[temp removeObjectsInArray:[NSArray arrayWithObjects:@"cvbdl",@"pdf",nil]];
		_COImageLoader_archiveTypes = [[NSArray arrayWithArray:temp] retain];
	});
	return _COImageLoader_archiveTypes;
	//return [NSArray arrayWithObjects:@"zip",@"cbz",@"rar",@"cbr",@"lzh",@"lha",@"7z",@"sit",nil];
}

- (NSString*)displayPath
{
	return displayPath;
}

- (id)initWithPath:(NSString *)path displayPath:(NSString *)dispPath readSubFolder:(BOOL)boo controller:(id)ctr
	photosOnly:(BOOL)photosOnly previewOperation:(NSOperation *)operation
{
	
	self = [super init];
    if (self) {
		rightPassward = NO;
		controller = ctr;
		_requests = [[COImageRequests alloc] initWithLoader:self];
		tempDir = nil;
		inTempDir = NO;
		inArchiveArray = [[NSMutableArray alloc] init];
		
		NSMutableArray *tempArray = [NSMutableArray arrayWithArray:[COImageLoader fileTypes]];
		[tempArray addObjectsFromArray:[NSImage imageFileTypes]];
		
		filterArray = [[NSArray arrayWithArray:tempArray] retain];
		_isPhotoSequence = photosOnly;
		readSubFolder=boo;
		mode=COImageLoaderModeError;
		password=nil;
		filePath=[path retain];
		displayPath = [dispPath retain];
		archiveContainer = nil;
		contentPathArray = [[NSMutableArray alloc] init];
		contentPathDic = [[NSMutableDictionary alloc] init];
		rawContentPathArray = [[NSMutableArray alloc] init];
		pdfRep = nil;
		
		previewOperation = operation;
		[self content];
		previewOperation = nil;
		_isBookShelf = mode == COImageLoaderModeDirectory && !photosOnly && contentPathArray.count > 0;
	}
	if ([self itemCount]==0) {
		_showsEmptyPlaceholder = YES;
		NSLog(@"cooViewer loader content empty placeholder: path=%@ mode=%ld readSubFolder=%d",
			  filePath,
			  (long)mode,
			  readSubFolder);
		// One display slot, with no document or filesystem path.
		[contentPathArray addObject:@""];
	}
    return self;	
}

- (instancetype)initForParentPreview:(NSString *)path operation:(NSOperation *)operation
{
	return [self initWithPath:path displayPath:path readSubFolder:NO controller:nil photosOnly:NO previewOperation:operation];
}

- (instancetype)initForPhotosInDirectory:(NSString *)path readSubFolder:(BOOL)recursive controller:(id)controller
{
	return [self initWithPath:path displayPath:path readSubFolder:recursive controller:controller photosOnly:YES previewOperation:nil];
}

- (id)initWithPath:(NSString *)path displayPath:(NSString *)dispPath readSubFolder:(BOOL)boo controller:(id)ctr
{
	return [self initWithPath:path displayPath:dispPath readSubFolder:boo controller:ctr photosOnly:NO previewOperation:nil];
}

- (id)initWithPath:(NSString *)path readSubFolder:(BOOL)boo controller:(id)ctr;
{
	return [self initWithPath:path displayPath:path readSubFolder:boo controller:ctr];
}

- (void)dealloc
{
	if(tempDir) {
        [[NSFileManager defaultManager] removeItemAtURL:[NSURL fileURLWithPath:tempDir] error:nil];
		[tempDir release];
	}
	
	if(rawContentPathArray)[rawContentPathArray release];
	if(inArchiveArray)[inArchiveArray release];
	if(filePath)[filePath release];
	if(displayPath)[displayPath release];
	if(password)[password release];
	if(archiveContainer)[archiveContainer release];
	if(contentPathArray)[contentPathArray release];
	if(contentPathDic)[contentPathDic release];
	[coverPageCounts release];
	[folderItemCounts release];
	[privateCovers release];
	[_documentVersion release];
	if(filterArray)[filterArray release];
	if(pdfRep)[pdfRep release];
	[_requests release];
	[_listedFolders release];
	//if(mode==4)CGPDFDocumentRelease(pdfDocument);
	
	[super dealloc];
}

#pragma mark -
- (NSString *)filePath
{
	return filePath;
}

- (int)itemCount
{
	if(contentPathArray)	return (int)[contentPathArray count];
	return 0;
}

- (BOOL)isCoverAtIndex:(int)index
{
	if (!self.isBookShelf || index < 0 || index >= self.itemCount) return NO;
	NSString *path = contentPathArray[index];
	return [self.listedFolders containsObject:path] || [[COImageLoader fileTypes] containsObject:path.pathExtension.lowercaseString];
}

+ (BOOL)isPhotoPath:(NSString *)path
{
	static NSSet *extensions;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSMutableSet *types = [NSMutableSet setWithArray:[NSImage imageFileTypes]];
		[types minusSet:[NSSet setWithArray:[COImageLoader fileTypes]]];
		extensions = [types copy];
	});
	return path.length && [extensions containsObject:path.pathExtension.lowercaseString];
}

- (BOOL)supportsSpreads
{
	return mode == COImageLoaderModeArchive || mode == COImageLoaderModePDF;
}

- (int)coverPageCountAtIndex:(int)index
{
	if (mode != COImageLoaderModeDirectory || index < 0 || index >= self.itemCount) return 0;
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
	if (self.showsEmptyPlaceholder || self.isInTempDir || protectedContents || password.length) return NO;
	@synchronized (self) { return ![privateCovers containsObject:item]; }
}

- (COImageLoaderMode)mode
{
	return mode;
}

// Finder and Trash must continue to target the real archive, never a temporary extraction.
- (NSString *)openablePathAtIndex:(int)index
{
	if (self.showsEmptyPlaceholder || index < 0 || index >= self.itemCount) return nil;
	for (COImageLoader *nested in inArchiveArray) {
		if ([nested.pathArray containsObject:contentPathArray[index]]) return nested.filePath;
	}
	return [self itemPathAtIndex:index];
}

- (NSString*)itemPathAtIndex:(int)index
{
	if (self.showsEmptyPlaceholder || index < 0 || index >= self.itemCount) return nil;
	if ([inArchiveArray count] > 0) {
		NSString *fileName = [contentPathArray objectAtIndex:index];
		int i;
		for (i=0; i<[inArchiveArray count]; i++) {
			COImageLoader *inLoader = [inArchiveArray objectAtIndex:i];
			if (![inLoader isInTempDir] && [[inLoader pathArray] indexOfObject:fileName] != NSNotFound) {
				return [inLoader filePath];
			}
		}
	}
	if (mode==COImageLoaderModeDirectory || mode==COImageLoaderModeSavedSearch) {
		return [contentPathArray objectAtIndex:index];
	} else {
		return filePath;
	}
}

- (NSString*)itemNameAtIndex:(int)index
{
	return [contentPathArray objectAtIndex:index];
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
	if ([inArchiveArray count]>0) {
		return NO;
	}
	if (mode==COImageLoaderModeDirectory || mode==COImageLoaderModeSavedSearch) {
		return YES;
	}
	return NO;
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

- (void)applyInitialSort:(NSInteger)order descending:(BOOL)descending
{
	NSArray *sorted = [COImageLoader orderedPaths:contentPathArray sort:self.canSortByDate ? order : 0 descending:descending];
	if (sorted != contentPathArray) [contentPathArray setArray:sorted];
}

- (NSString *)password
{
	return password;
}
- (NSMutableArray*)pathArray
{
	return contentPathArray;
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
	NSFileManager *manager = NSFileManager.defaultManager;
	NSMutableArray *files = [NSMutableArray array];
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey];
	for (NSURL *entry in entries) {
		if (operation.cancelled || [self co_shouldAbortContentLoad:@"directory"]) return nil;
		NSDictionary *info = [entry resourceValuesForKeys:keys error:nil];
		NSString *name = entry.lastPathComponent;
		NSString *path = [directory stringByAppendingPathComponent:name];
		BOOL folder = [info[NSURLIsDirectoryKey] boolValue];
		if ((!info[NSURLIsDirectoryKey] || [info[NSURLIsSymbolicLinkKey] boolValue]) &&
			![manager fileExistsAtPath:path isDirectory:&folder]) continue;
		if (!folder) [files addObject:name];
		else if (![name hasPrefix:@"."] && [self containsBookAtPath:path operation:operation]) [folders addObject:path];
	}
	if (operation.cancelled || [self co_shouldAbortContentLoad:@"directory"]) return nil;
	return [files pathsMatchingExtensions:filterArray];
}

// The budget bounds candidate decoding and descent. Unrelated files do not
// use it up. In particular, a partial search is never evidence of emptiness.
- (COFolderSearch)visitBookFiles:(NSString *)directory depth:(NSUInteger)depth remaining:(NSUInteger *)remaining
						  limit:(NSUInteger)limit operation:(NSOperation *)operation countItems:(BOOL)countItems match:(BOOL (^)(NSString *))match
{
	if (operation.cancelled || [self co_shouldAbortContentLoad:@"cover"]) return COFolderCancelled;
	countItems = countItems && ![self folderItemCountForItem:directory];
	NSURL *url = [NSURL fileURLWithPath:directory isDirectory:YES];
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey, NSURLIsPackageKey, NSURLIsHiddenKey, NSURLIsRegularFileKey];
	NSFileManager *manager = NSFileManager.defaultManager;
	NSArray *(^contents)(void) = ^NSArray *{
		NSDictionary *info = [url resourceValuesForKeys:keys error:nil];
		if (!info || [info[NSURLIsHiddenKey] boolValue] || [info[NSURLIsSymbolicLinkKey] boolValue] ||
			([info[NSURLIsPackageKey] boolValue] && ![[COImageLoader fileTypes] containsObject:directory.pathExtension.lowercaseString]))
			return nil;
		if (!depth || !*remaining) return @[];
		return [manager contentsOfDirectoryAtURL:url includingPropertiesForKeys:keys
			options:countItems ? 0 : NSDirectoryEnumerationSkipsHiddenFiles error:nil];
	};
	// Background exploration yields after each directory, including inside
	// a deep, empty sibling. Opening a book is already on the disk queue.
	COReadPriority priority = match ? COReadPreview : COReadAhead;
	NSArray *entries = operation ? [COImageRequests readWithPriority:priority owner:operation block:contents] : contents();
	if (operation.cancelled) return COFolderCancelled;
	if (!entries) return COFolderUnavailable;
	if (!depth || !*remaining) return COFolderIncomplete;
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
		if (operation.cancelled || [self co_shouldAbortContentLoad:@"cover"]) return COFolderCancelled;
		NSDictionary *values = [entry resourceValuesForKeys:keys error:nil];
		if (!values || [values[NSURLIsSymbolicLinkKey] boolValue] || [values[NSURLIsHiddenKey] boolValue]) continue;
		BOOL folder = [values[NSURLIsDirectoryKey] boolValue];
		if (!folder && (![values[NSURLIsRegularFileKey] boolValue] ||
			![filterArray containsObject:entry.pathExtension.lowercaseString])) continue;
		if (!*remaining) return COFolderIncomplete;
		--*remaining;
		if (folder) {
			COFolderSearch child = [self visitBookFiles:entry.path depth:depth - 1 remaining:remaining
				limit:1 operation:operation countItems:NO match:match];
			if (child == COFolderCancelled) return child;
			if (child == COFolderIncomplete) result = child;
			if (child != COFolderFound) continue;
		} else if (match) {
			if (!match(entry.path)) continue;
		} else if (operation) {
			NSNumber *readable = [COImageRequests readWithPriority:priority owner:operation block:^id{
				return @([manager isReadableFileAtPath:entry.path]);
			}];
			if (!readable.boolValue) continue;
		} else if (![manager isReadableFileAtPath:entry.path]) continue;
		if (--limit == 0) return COFolderFound;
	}
	return result;
}

- (NSString *)firstPreviewCandidateAtPath:(NSString *)path operation:(NSOperation *)operation
{
	return [self previewCandidatesAtPath:path limit:1 operation:operation countItems:NO].firstObject;
}

- (NSArray<NSString *> *)previewCandidatesAtPath:(NSString *)path limit:(NSUInteger)limit operation:(NSOperation *)operation countItems:(BOOL)countItems
{
	// Re-resolve in Finder order. A change inside a nested directory need
	// not change the version of the folder shown on the shelf.
	if (!limit) return @[];
	NSUInteger budget = COCoverSearchLimit;
	NSMutableArray *paths = [NSMutableArray arrayWithCapacity:limit];
	[self visitBookFiles:path depth:32 remaining:&budget limit:limit operation:operation countItems:countItems match:^BOOL(NSString *candidate) {
		[paths addObject:candidate];
		return YES;
	}];
	return paths;
}

- (BOOL)containsBookAtPath:(NSString *)directory operation:(NSOperation *)operation
{
	NSUInteger budget = COCoverSearchLimit;
	COFolderSearch state = [self visitBookFiles:directory depth:32 remaining:&budget limit:1 operation:operation countItems:NO match:nil];
	// The directory is a real navigation target even if a preview cannot yet be found.
	return state == COFolderFound || state == COFolderIncomplete;
}

- (NSArray *)siblingBookPaths
{
	return [self siblingBookPathsForOperation:nil];
}

- (NSArray *)siblingBookPathsForOperation:(NSOperation *)operation
{
	NSString *parent = filePath.stringByDeletingLastPathComponent;
	NSFileManager *manager = NSFileManager.defaultManager;
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey, NSURLIsHiddenKey];
	NSArray *entries = [COImageRequests readWithPriority:COReadAhead owner:operation block:^id{
		return [manager contentsOfDirectoryAtURL:[NSURL fileURLWithPath:parent isDirectory:YES]
			includingPropertiesForKeys:keys options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
	}];
	NSMutableArray *paths = [NSMutableArray array];
	for (NSURL *entry in entries) {
		if (operation.cancelled || [self shouldCancelContentLoad]) return nil;
		NSDictionary *values = [entry resourceValuesForKeys:keys error:nil];
		if (!values || [values[NSURLIsHiddenKey] boolValue]) continue;
		NSString *path = entry.path;
		if ([values[NSURLIsDirectoryKey] boolValue]) {
			if ([values[NSURLIsSymbolicLinkKey] boolValue]) continue;
			// The open directory already proved it has content.
			if ((![path isEqual:filePath] || self.showsEmptyPlaceholder) &&
				![self containsBookAtPath:path operation:operation]) continue;
		} else if (![[COImageLoader fileTypes] containsObject:path.pathExtension.lowercaseString]) continue;
		[paths addObject:path];
	}
	[paths sortUsingSelector:@selector(finderCompareS:)];
	return paths;
}

- (NSImage *)coverAtPath:(NSString *)path pixelSize:(NSSize)size thumbnail:(NSImage **)thumbnail pageCount:(int *)count
{
	if ([[COImageLoader fileTypes] containsObject:path.pathExtension.lowercaseString]) {
		// Browsing a folder must not prompt for passwords for unopened books.
		COImageLoader *book = [[[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:nil] autorelease];
		if (!book || book.mode < 0 || book.showsEmptyPlaceholder) return nil;
		if (![book allowsPersistentPreviewForItem:path]) {
			@synchronized (self) {
				if (!privateCovers) privateCovers = [NSMutableSet new];
				[privateCovers addObject:path];
			}
		}
		for (int i = 0; i < MIN(book.itemCount, (int)COCoverSearchLimit); ++i) {
			if ([self shouldCancelContentLoad]) break;
			NSImage *image = [book itemAtIndex:i allowPlaceholder:NO thumbnailPixelSize:size thumbnail:thumbnail];
			if (image) {
				if (count) *count = book.itemCount;
				return image;
			}
		}
		return nil;
	}
	NSImage *image = [[[NSImage alloc] initWithContentsOfFile:path] autorelease];
	if (!image.isValid || !image.representations.count) return nil;
	if (thumbnail && [path.pathExtension caseInsensitiveCompare:@"png"] == NSOrderedSame)
		*thumbnail = COPNGThumbnail(image, path, nil, size);
	return image;
}

- (NSImage *)coverForEntry:(NSString *)path pixelSize:(NSSize)size thumbnail:(NSImage **)thumbnail
				 coverPath:(NSString **)coverPath
{
	BOOL folder = NO;
	[[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder];
	if (!folder) {
		int pages = 0;
		NSImage *image = [self coverAtPath:path pixelSize:size thumbnail:thumbnail pageCount:&pages];
		// Lookahead and shelf previews share this loader. Key by path so a sort cannot
		// move a count to another book, and never register a folder's sample as its total.
		if (pages || !image) [self setCoverPageCount:pages forItem:path];
		return image;
	}
	__block NSImage *cover = nil;
	NSUInteger budget = COCoverSearchLimit;
	[self visitBookFiles:path depth:32 remaining:&budget limit:1 operation:nil countItems:NO match:^BOOL(NSString *candidate) {
		cover = [self coverAtPath:candidate pixelSize:size thumbnail:thumbnail pageCount:NULL];
		if (cover && coverPath) *coverPath = candidate;
		return cover != nil;
	}];
	return cover;
}

- (NSImage *)originalForItem:(NSString *)item coverPath:(NSString **)coverPath
{
	if ([self.listedFolders containsObject:item]) {
		return [self coverForEntry:item pixelSize:NSZeroSize thumbnail:NULL coverPath:coverPath];
	}
	return [self imageForItem:item allowPlaceholder:NO thumbnailPixelSize:NSZeroSize thumbnail:NULL];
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
	NSImage *image = source.image ?: [NSImage imageNamed:@"broken"];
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
	NSArray *tiles = [self folderTilesAtPath:directory cover:cover pixelLimit:limit operation:operation resuming:nil
		progress:^(NSArray *row) { if (progress) progress([row valueForKey:@"image"]); }];
	return [tiles valueForKey:@"image"];
}

- (NSArray<COImageSource *> *)folderTilesAtPath:(NSString *)directory cover:(COImageSource *)cover pixelLimit:(NSInteger)limit
									operation:(NSOperation *)operation resuming:(NSArray<COImageSource *> *)row
									 progress:(void (^)(NSArray<COImageSource *> *))progress
{
	NSMutableArray *tiles = [NSMutableArray arrayWithCapacity:6];
	NSSize pixels = NSMakeSize(limit, limit);
	COImageSource *first = cover ?: row.firstObject ?: [_requests previewForItem:directory pixels:pixels priority:COReadPreview owner:operation];
	if (operation.cancelled) return tiles;
	// Match the accepted cover, not the first filename. Unreadable images
	// and nested directories must count exactly as they did for the shelf.
	NSUInteger budget = COCoverSearchLimit;
	__block BOOL reachedCover = NO;
	[self visitBookFiles:directory depth:32 remaining:&budget limit:(first.coverPath ? 6 : 0) operation:operation countItems:YES match:^BOOL(NSString *candidate) {
		@autoreleasepool {
			// Earlier candidates failed when the cover was chosen.
			if (!reachedCover && ![candidate isEqual:first.coverPath]) return NO;
			reachedCover = YES;
			COImageSource *tile = tiles.count < row.count ? row[tiles.count] : nil;
			if (![candidate isEqual:tile.coverPath]) {
				if ([candidate isEqual:first.coverPath]) {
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
	if (self.showsEmptyPlaceholder) return allowPlaceholder ? [NSImage imageNamed:@"empty"] : nil;
	return [self imageForItem:contentPathArray[index] allowPlaceholder:allowPlaceholder
		thumbnailPixelSize:pixelSize thumbnail:thumbnail];
}

// An archive's entry tables are immutable after opening. They can be read by
// name while the controller reorders its separate presentation array.
- (NSImage *)imageForItem:(NSString *)path allowPlaceholder:(BOOL)allowPlaceholder
	  thumbnailPixelSize:(NSSize)pixelSize thumbnail:(NSImage **)thumbnail
{
	if ([inArchiveArray count] > 0) {
		for (COImageLoader *inLoader in inArchiveArray) {
			NSUInteger nested = [inLoader.pathArray indexOfObject:path];
			if (nested != NSNotFound) {
				return [inLoader itemAtIndex:(int)nested allowPlaceholder:allowPlaceholder
						  thumbnailPixelSize:pixelSize thumbnail:thumbnail];
			}
		}
	}
	NSImage *image = nil;
	NSData *data = nil;
	if (mode==COImageLoaderModePDF) {
		int page = path.lastPathComponent.intValue - 1;
		return page >= 0 && page < pdfRep.pageCount ? [[[COPDFImage alloc] initWithPDFRep:pdfRep page:page] autorelease] : nil;
	} else if(mode==COImageLoaderModeArchive) {
		NSUInteger entry = [rawContentPathArray indexOfObject:contentPathDic[path]];
		if (entry != NSNotFound) {
			@synchronized (archiveContainer) { data = [[[archiveContainer contents] objectAtIndex:entry] data]; }
		}
		if (data.length) image = [[[NSImage alloc] initWithData:data] autorelease];
	} else {
		NSImage *cover = [self coverForEntry:path pixelSize:pixelSize thumbnail:thumbnail coverPath:NULL];
		if (cover) return cover;
	}
	if (image.isValid && image.representations) {
		if (thumbnail && [path.pathExtension caseInsensitiveCompare:@"png"] == NSOrderedSame) {
			*thumbnail = COPNGThumbnail(image, path, data, pixelSize);
		}
		return image;
	}
	if (!allowPlaceholder) return nil;
	return [[[NSImage allocWithZone:NULL] initWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"broken" ofType:@"png"]] autorelease];
}

#pragma mark -
- (BOOL)hasMultipleFolders
{
	NSString *first = [contentPathArray.firstObject stringByDeletingLastPathComponent];
	for (NSString *path in contentPathArray) {
		if (![first isEqualToString:path.stringByDeletingLastPathComponent]) return YES;
	}
	return NO;
}

- (int)nextFolder:(int)now
{
	int i = now-1;
	//NSLog(@"next startAt  %@",[contentPathArray objectAtIndex:now-1]);
	NSString *currentFolder = [[contentPathArray objectAtIndex:i] stringByDeletingLastPathComponent];
	for (i+=1;i<[contentPathArray count];i++) {
		NSString *nextFolder = [[contentPathArray objectAtIndex:i] stringByDeletingLastPathComponent];
		//NSLog(@"%@",[contentPathArray objectAtIndex:i]);
		if (![currentFolder isEqualToString:nextFolder]) {
			//NSLog(@"found1");
			return i;
		}
	}
	for (i=0;i<[contentPathArray count];i++) {
		if (i==now-1) {
			//NSLog(@"notFound");
			return 0;
		}
		NSString *nextFolder = [[contentPathArray objectAtIndex:i] stringByDeletingLastPathComponent];
		//NSLog(@"%@",[contentPathArray objectAtIndex:i]);
		if (![currentFolder isEqualToString:nextFolder]) {
			//NSLog(@"found2");
			return i;
		}
	}
	return 0;
	//NSLog(@"next end");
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
	if (mode==COImageLoaderModeArchive)
		return [archiveContainer crypted];

	return NO;
}

- (void)setPassword:(NSString *)inStr
{
	if (mode==COImageLoaderModeArchive) {
		rightPassward = NO;
		NSString *candidate = [inStr copy];
		[password release];
		password = candidate;
		if (password) {
			[archiveContainer setPassword:password];
		}
	}
}

- (BOOL)checkPassword
{
	if (rightPassward || !(mode==COImageLoaderModeArchive) || ![self crypted]) return YES;
	if (password == nil || ![[archiveContainer contents] count]) return NO;
	
	NSData *tempData = [[[archiveContainer contents] objectAtIndex:0] data];
	//tempData = nil;
	if (!tempData || [tempData length]<=0 || [[[archiveContainer contents] objectAtIndex:0] path]==nil) {
		if (mode == COImageLoaderModeArchive) {
			if (![[archiveContainer archive] describeLastError]) {
				rightPassward = YES;
				return YES;
			}
		}
	} else {
		rightPassward = YES;
		return YES;
	}
	return NO;
}

- (BOOL)checkAndSetPassword:(NSString *)newPassword
{
	[self setPassword:newPassword];
	return [self checkPassword];
}

- (BOOL)isInTempDir
{
	if (inTempDir) return YES;
	return NO;
}

- (void)setInTempDir:(BOOL)b
{
	inTempDir = b;
}
@end

@implementation COImageLoader(private)
- (BOOL)shouldCancelContentLoad
{
	if (previewOperation.cancelled) return YES;
	NSNumber *sequenceNumber = [[[NSThread currentThread] threadDictionary] objectForKey:@"COOpenPageLoadSequence"];
	if (!sequenceNumber || !controller || ![controller respondsToSelector:@selector(isCurrentOpenPageLoadSequence:)]) {
		return NO;
	}
	return ![controller isCurrentOpenPageLoadSequence:sequenceNumber];
}

// Shared by every enumeration loop in -content and -checkArchiveContainer: that walks a
// (potentially large) candidate list and must bail out mid-enumeration if the load has been
// superseded. Returns YES if the caller should abort, in which case mode has already been reset
// to COImageLoaderModeError; context is only used for the NSLog trail.
- (BOOL)co_shouldAbortContentLoad:(NSString*)context
{
	if (![self shouldCancelContentLoad]) {
		return NO;
	}
	NSLog(@"cooViewer loader content cancelled in %@: path=%@", context, filePath);
	mode = COImageLoaderModeError;
	return YES;
}

// A photo opens a sequence of individual images, never the books next to it.
// Only this view of a directory can descend into its subfolders.
- (void)collectPhotos
{
	NSURL *root = [NSURL fileURLWithPath:filePath isDirectory:YES];
	NSDirectoryEnumerationOptions options = NSDirectoryEnumerationSkipsPackageDescendants;
	if (!readSubFolder) options |= NSDirectoryEnumerationSkipsSubdirectoryDescendants;
	NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey];
	NSDirectoryEnumerator *files = [NSFileManager.defaultManager enumeratorAtURL:root
		includingPropertiesForKeys:keys options:options errorHandler:nil];
	for (NSURL *entry in files) {
		if ([self co_shouldAbortContentLoad:@"photos"]) return;
		NSDictionary *info = [entry resourceValuesForKeys:keys error:nil];
		if ([info[NSURLIsDirectoryKey] boolValue]) {
			if ([entry.lastPathComponent hasPrefix:@"."]) [files skipDescendants];
			continue;
		}
		if (![COImageLoader isPhotoPath:entry.path]) continue;
		if (![info[NSURLIsRegularFileKey] boolValue]) {
			BOOL directory = NO;
			if (![info[NSURLIsSymbolicLinkKey] boolValue] ||
				![NSFileManager.defaultManager fileExistsAtPath:entry.path isDirectory:&directory] || directory) continue;
		}
		// NSURL may resolve a prefix such as /var to /private/var. Keep
		// the same root spelling as the shelf and its saved positions.
		NSString *relative = entry.lastPathComponent;
		NSUInteger depth = files.level;
		if (depth > 1) {
			_hasSubfolderContent = YES;
			NSArray *components = entry.pathComponents;
			relative = [NSString pathWithComponents:[components subarrayWithRange:NSMakeRange(components.count - depth, depth)]];
		}
		[contentPathArray addObject:[filePath stringByAppendingPathComponent:relative]];
	}
}

- (BOOL)co_appendFilteredPaths:(NSArray*)candidateArray toArray:(NSMutableArray*)pathArray pathPrefix:(NSString*)pathPrefix cancelContext:(NSString*)context
{
	NSEnumerator *enu = [candidateArray objectEnumerator];
	id path;
	while (path = [enu nextObject]) {
		if ([self co_shouldAbortContentLoad:context]) {
			return NO;
		}
		if (pathPrefix) path = [pathPrefix stringByAppendingPathComponent:path];
		[pathArray addObject:path];
	}
	return YES;
}

- (void)content
{
	NSTimeInterval contentStartTime = [NSDate timeIntervalSinceReferenceDate];
	NSLog(@"cooViewer loader content begin: path=%@ ext=%@ readSubFolder=%d",
		  filePath,
		  [[filePath pathExtension] lowercaseString],
		  readSubFolder);
	BOOL directory = NO;
	if (![[NSFileManager defaultManager] fileExistsAtPath:filePath isDirectory:&directory]) {
		NSLog(@"cooViewer loader content missing path: path=%@", filePath);
		return;
	}
	if (_isPhotoSequence && !directory) return;
	if ([self shouldCancelContentLoad]) {
		NSLog(@"cooViewer loader content cancelled before load: path=%@", filePath);
		return;
	}
	
	NSMutableArray *pathArray = [NSMutableArray array];
	if (!directory && [[filePath pathExtension] compare:@"pdf" options:NSCaseInsensitiveSearch] == NSOrderedSame) {
		NSLog(@"cooViewer loader content branch: pdf path=%@", filePath);
		mode=COImageLoaderModePDF;
		_documentVersion = [COFileVersion(filePath) retain];
		pdfRep = [(COPDFImageRep *)[COPDFImageRep imageRepWithContentsOfFile:filePath] retain];
		CGDataProviderRef provider = pdfRep.documentData ? CGDataProviderCreateWithCFData((CFDataRef)pdfRep.documentData) : NULL;
		CGPDFDocumentRef document = provider ? CGPDFDocumentCreateWithProvider(provider) : NULL;
		protectedContents = !document || CGPDFDocumentIsEncrypted(document);
		if (document) CGPDFDocumentRelease(document);
		if (provider) CGDataProviderRelease(provider);
		int pages = (int)[pdfRep pageCount];
		
		int i;
		for (i=0;pages>i;i++) {
			[contentPathArray addObject:[NSString stringWithFormat:@"%@/%i.pdf",filePath,i+1]];
		}
		NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - contentStartTime;
		if (elapsed >= 1.0) {
			NSLog(@"cooViewer loader content slow: branch=pdf path=%@ elapsed=%.3f count=%lu",
				  filePath,
				  elapsed,
				  (unsigned long)[contentPathArray count]);
		}
		return;
		
	} else if (!directory && [[COImageLoader archiveTypes] containsObject:[[filePath pathExtension] lowercaseString]]) {
		NSLog(@"cooViewer loader content branch: archive path=%@", filePath);
		mode=COImageLoaderModeArchive;
		_documentVersion = [COFileVersion(filePath) retain];
        archiveContainer=[[XADWrapper alloc] initWithPath:filePath];
		if (!archiveContainer) {
			mode = COImageLoaderModeError;
			return;
		}
		[self checkArchiveContainer:0];
		protectedContents = [self crypted] || password.length;
		for (COImageLoader *child in inArchiveArray)
			if (child->protectedContents) protectedContents = YES;
		NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - contentStartTime;
		if (elapsed >= 1.0) {
			NSLog(@"cooViewer loader content slow: branch=archive path=%@ elapsed=%.3f count=%lu raw=%lu",
				  filePath,
				  elapsed,
				  (unsigned long)[contentPathArray count],
				  (unsigned long)[rawContentPathArray count]);
		}
		return;
		
	} else if (!directory && [[filePath pathExtension] compare:@"savedSearch" options:NSCaseInsensitiveSearch] == NSOrderedSame){
		NSLog(@"cooViewer loader content branch: savedSearch path=%@", filePath);
		mode=COImageLoaderModeError;
#if MAC_OS_X_VERSION_MAX_ALLOWED >= 1040
		if([NSObject respondsToSelector:@selector(finalize)]){
			mode=COImageLoaderModeSavedSearch;
			NSDictionary *doc = [NSDictionary dictionaryWithContentsOfFile:filePath];
			NSString *raw = [doc objectForKey:@"RawQuery"];
			NSArray *scope = [[doc objectForKey:@"SearchCriteria"] objectForKey:@"FXScopeArrayOfPaths"];
			
			MDQueryRef query = MDQueryCreate(kCFAllocatorDefault, (CFStringRef)raw, NULL, NULL);
			MDQuerySetSearchScope (query,(CFArrayRef)scope,0);
			
			MDQueryExecute(query, kMDQuerySynchronous);
			
			CFIndex count = MDQueryGetResultCount(query);
			int i;
			NSMutableArray *temp = [NSMutableArray array];
			for (i = 0; i < count; i++) {
				MDItemRef item = (MDItemRef)MDQueryGetResultAtIndex(query,i);
				CFStringRef itemPath = MDItemCopyAttribute(item,kMDItemPath);
				
				BOOL isDir;
				[[NSFileManager defaultManager] fileExistsAtPath:((NSString *) itemPath) isDirectory:&isDir];
				if (isDir && readSubFolder) {
					NSArray *ar = [[NSFileManager defaultManager] subpathsAtPath:((NSString *) itemPath)];
					int ii;
					for (ii=0; ii<[ar count]; ii++) {
						[temp addObject:[((NSString *) itemPath) stringByAppendingPathComponent:[ar objectAtIndex:ii]]];
					}
				} else {
					[temp addObject:((NSString *) itemPath)];
				} 
				CFRelease(itemPath);
			}
			CFRelease(query);
			NSArray *completeArray;
			completeArray = [temp pathsMatchingExtensions:filterArray];

			if (![self co_appendFilteredPaths:completeArray toArray:pathArray pathPrefix:nil cancelContext:@"savedSearch"]) {
				return;
			}
			[contentPathArray addObjectsFromArray:pathArray];
		}
#endif
	} else {
		mode=COImageLoaderModeDirectory;
		if (directory && _isPhotoSequence) {
			[self collectPhotos];
		} else if (directory) {
			readSubFolder = NO;
			NSLog(@"cooViewer loader content branch: directory path=%@ readSubFolder=%d", filePath, readSubFolder);
			NSArray *keys = @[NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey];
			NSURL *root = [NSURL fileURLWithPath:filePath isDirectory:YES];
			NSArray *entries = [NSFileManager.defaultManager contentsOfDirectoryAtURL:root includingPropertiesForKeys:keys options:0 error:nil];
			NSArray *files = [self filesInDirectory:filePath entries:entries folders:pathArray operation:nil];
			if (!files) return;
			self.listedFolders = [NSSet setWithArray:pathArray];
			_hasSubfolderContent = pathArray.count > 0;
			if (![self co_appendFilteredPaths:files toArray:pathArray pathPrefix:filePath cancelContext:@"directory"]) return;
			[contentPathArray addObjectsFromArray:pathArray];
		} else {
			NSLog(@"cooViewer loader content branch: unsupported path=%@", filePath);
			mode=COImageLoaderModeError;
		}
	}
	[contentPathArray sortUsingSelector:@selector(finderCompareS:)];
	NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - contentStartTime;
	if (elapsed >= 1.0) {
		NSLog(@"cooViewer loader content slow: path=%@ mode=%ld elapsed=%.3f count=%lu raw=%lu",
			  filePath,
			  (long)mode,
			  elapsed,
			  (unsigned long)[contentPathArray count],
			  (unsigned long)[rawContentPathArray count]);
	}
}

- (BOOL)checkArchiveContainer:(int)index
{
	if ([[archiveContainer contents] count] == 0) {
        return NO;
	}
	if ([[[archiveContainer contents] objectAtIndex:index] path] == nil) {
		if (password) [archiveContainer setPassword:password];
	}
	
	if (![self checkPassword]) [controller askInArchivePassword:self];	//pass聞きに行く
	if (![self checkPassword]) return NO;	//諦めた
	
	if ([self crypted] && !rightPassward) {
		NSData* tempData = [[[archiveContainer contents] objectAtIndex:index] data];
		//tempData = nil;
		if (!tempData || [tempData length]<=0 || [[[archiveContainer contents] objectAtIndex:0] path]==nil) {
			if (mode == COImageLoaderModeArchive) {
				if (![[archiveContainer archive] describeLastError]) {
					rightPassward = YES;
				}
			}
			if (!rightPassward || [[[archiveContainer contents] objectAtIndex:index] path]==nil) {
				//NSLog(@"noPassArchive_no");
				mode = COImageLoaderModeError;
				return NO;
			}
		}
	}
	
	[rawContentPathArray removeAllObjects];
	[contentPathArray removeAllObjects];
	[contentPathDic removeAllObjects];

	NSMutableArray *pathArray = [NSMutableArray array];
	NSArray *items=[archiveContainer contents];
	NSEnumerator *enu = [items objectEnumerator];
	id object;
	while (object = [enu nextObject]) {
		if ([self co_shouldAbortContentLoad:@"archive"]) {
			return NO;
		}
		NSString *path = [object path];
		if (path) {
			[rawContentPathArray addObject:path];
			if([[COImageLoader fileTypes] containsObject:[[path pathExtension] lowercaseString]]){
				if ([self checkPassword]) {
					if (![self uncompressToTempDir:path]) {
						return NO;
					}
					COImageLoader *inLoader = [[[COImageLoader alloc] initWithPath:[tempDir stringByAppendingPathComponent:path]
																	   displayPath:[displayPath stringByAppendingPathComponent:path]
																	 readSubFolder:NO
																		controller:controller] autorelease];
					if (inLoader && [inLoader mode] >= 0) {
						[inLoader setInTempDir:YES];
						[pathArray addObjectsFromArray:[inLoader pathArray]];
						[inArchiveArray addObject:inLoader];
					}
				}
			} else {
				NSString *inPath = [NSString stringWithFormat:@"%@/%@",displayPath,path];
				[pathArray addObject:inPath];
				[contentPathDic setObject:path forKey:inPath];
			}
		} else {
		}
	}
	
	
	
	[contentPathArray addObjectsFromArray:[pathArray pathsMatchingExtensions:filterArray]];
	[contentPathArray sortUsingSelector:@selector(finderCompareS:)];
	//NSLog(@"%@",contentPathDic);
	return YES;
}

- (void)createDir:(NSString*)dir
{
	NSFileManager *manager = [NSFileManager defaultManager];
	if (![manager fileExistsAtPath:dir]) {
		if (![manager fileExistsAtPath:[dir stringByDeletingLastPathComponent]]) {
			[self createDir:[dir stringByDeletingLastPathComponent]];
		}
        [manager createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:nil];
	}
}

- (BOOL)uncompressToTempDir:(NSString*)fileName
{
	if (!tempDir) {
        const char *buffer = [[NSString stringWithFormat:@"%@/%@",NSTemporaryDirectory(),@"cooViewer.XXXXXX"] fileSystemRepresentation];
        mkdtemp((char *)buffer);
        tempDir = [[NSString stringWithFormat:@"%s", buffer] retain];
	}
	
	NSArray* items=[archiveContainer contents];
	NSData* data;
	if ([rawContentPathArray indexOfObject:fileName] != NSNotFound) {
		[self createDir:[[tempDir stringByAppendingPathComponent:fileName] stringByDeletingLastPathComponent]];
		
		if (mode == COImageLoaderModeArchive) {
			return [archiveContainer uncompress:(int)[rawContentPathArray indexOfObject:fileName] as:[tempDir stringByAppendingPathComponent:fileName]];
		}
	} else {
		//NSLog(@"notFound");
	}
	return YES;
}
@end
