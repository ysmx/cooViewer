#import "COSmartQuery.h"
#import "COImageLoader.h"
#import "XADWrapper.h"
#import "XADItem.h"
#import <sys/stat.h>
#import <sys/resource.h>

static NSString *COFold(NSString *text)
{
	return [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSWidthInsensitiveSearch
		locale:nil].precomposedStringWithCanonicalMapping;
}

@implementation COSmartQuery {
	NSArray<NSString *> *_required, *_excluded;
	NSSet<NSString *> *_archives, *_images, *_rejected;
	BOOL _pdf, _hasFormats, _unknownOnly;
}

- (instancetype)initWithString:(NSString *)query
{
	if (!(self = [super init])) return nil;
	NSMutableArray *required = [NSMutableArray array], *excluded = [NSMutableArray array];
	NSMutableSet *archives = [NSMutableSet set], *images = [NSMutableSet set], *rejected = [NSMutableSet set];
	NSString *input = COFold(query);
	BOOL quoted = NO, literal = NO;
	NSUInteger start = 0;
	for (NSUInteger i = 0; i <= input.length; i++) {
		if (i < input.length) {
			unichar c = [input characterAtIndex:i];
			if (c == '"') {
				quoted = !quoted;
				if (i == start || (i == start + 1 && [input characterAtIndex:start] == '-')) literal = YES;
			}
			if (quoted || ![NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:c]) continue;
		}
		NSString *token = [input substringWithRange:NSMakeRange(start, i - start)];
		start = i + 1;
		BOOL negative = token.length > 1 && [token hasPrefix:@"-"];
		NSString *word = [[token substringFromIndex:negative ? 1 : 0] stringByReplacingOccurrencesOfString:@"\"" withString:@""];
		BOOL format = !literal && [word hasPrefix:@"."];
		BOOL modifier = !literal && ([word isEqual:@"."] || [word isEqual:@"-"]);
		literal = NO;
		if (!word.length || modifier) continue;
		if (!format) {
			[(negative ? excluded : required) addObject:word];
			continue;
		}
		NSString *ext = [word substringFromIndex:1];
		if (negative) {
			[rejected addObject:ext];
			continue;
		}
		_hasFormats = YES;
		NSString *file = [@"item" stringByAppendingString:word];
		if ([ext isEqual:@"pdf"]) _pdf = YES;
		else if ([COImageLoader isArchivePath:file]) [archives addObject:ext];
		else if ([COImageLoader isPhotoPath:file]) [images addObject:ext];
	}
	_required = required.copy;
	_excluded = excluded.copy;
	_archives = archives.copy;
	_images = images.copy;
	_rejected = rejected.copy;
	_unknownOnly = _hasFormats && !_pdf && !_archives.count && !_images.count;
	return self;
}

- (BOOL)excludes:(NSString *)name directory:(BOOL)directory
{
	if (!directory && [_rejected containsObject:name.pathExtension]) return YES;
	for (NSString *word in _excluded) if ([name containsString:word]) return YES;
	return NO;
}

- (BOOL)includes:(NSString *)name
{
	for (NSString *word in _required) if (![name containsString:word]) return NO;
	return YES;
}

- (BOOL)allowsArchive:(NSString *)name
{
	if ([_rejected containsObject:name.pathExtension]) return NO;
	return _archives.count ? [_archives containsObject:name.pathExtension] : (!_hasFormats || _images.count);
}

- (BOOL)allowsDescentInto:(NSString *)path
{
	NSString *name = COFold(path.lastPathComponent);
	if (_unknownOnly || [self excludes:name directory:YES]) return NO;
	if (![COImageLoader isBookPath:path]) return YES;
	// A folder can itself be named "Album.zip".
	struct stat info;
	if (lstat(path.fileSystemRepresentation, &info) == 0 && S_ISDIR(info.st_mode)) return YES;
	if ([COImageLoader isArchivePath:path]) return [self allowsArchive:name];
	return [self matchesPage:path inBook:path];
}

- (BOOL)matchesPage:(NSString *)item inBook:(NSString *)book
{
	if (_unknownOnly) return NO;
	NSString *title = COFold(book.lastPathComponent);
	if (book && [title.pathExtension isEqual:@"pdf"])
		return (!_hasFormats || _pdf) && ![self excludes:title directory:NO] && [self includes:title];
	if (book && ![self allowsArchive:title]) return NO;
	if (book && [item.pathExtension caseInsensitiveCompare:@"pdf"] == NSOrderedSame) {
		// The loader flattens nested PDF pages as .../document.pdf/1.pdf.
		NSString *document = item.stringByDeletingLastPathComponent;
		return [document.pathExtension caseInsensitiveCompare:@"pdf"] == NSOrderedSame &&
			[self matchesPage:item inBook:document];
	}
	NSString *name = COFold(item.lastPathComponent);
	if (!book && (_archives.count || (_hasFormats && !_images.count))) return NO;
	if (_images.count && ![_images containsObject:name.pathExtension]) return NO;
	return ![self excludes:name directory:NO] && [self includes:name];
}

- (NSInteger)inspectArchive:(NSString *)path operation:(NSOperation *)op
{
	XADWrapper *archive = [[XADWrapper alloc] initWithPath:path];
	if (!archive || op.cancelled) return -1;
	NSInteger result = 0;
	for (XADItem *entry in archive.contents) @autoreleasepool {
		if (op.cancelled) return -1;
		if (_didInspectItem) _didInspectItem();
		NSString *item = entry.path;
		if (entry.empty || [item.lastPathComponent hasPrefix:@"._"] ||
			[item hasPrefix:@"__MACOSX/"] || [item containsString:@"/__MACOSX/"]) continue;
		if ([COImageLoader isPhotoPath:item]) {
			if ([self matchesPage:item inBook:path]) return 2;
		} else if ([COImageLoader isArchivePath:item]) {
			// Nested page names would require extracting the entry.
			result = -1;
		} else if ([COImageLoader isBookPath:item] && [self matchesPage:item inBook:item]) return 2;
	}
	return result;
}

// A directory that still needs enumeration is internal to the walker.
static const NSInteger COScanChildren = 3;

- (NSInteger)inspect:(NSString *)path operation:(NSOperation *)op
{
	if (_didInspectItem) _didInspectItem();
	if (op.cancelled) return -1;
	struct stat info;
	if (lstat(path.fileSystemRepresentation, &info)) return -1;
	if (S_ISLNK(info.st_mode)) {
		if (stat(path.fileSystemRepresentation, &info)) return -1;
		if (!S_ISREG(info.st_mode)) return 0;
	}
	BOOL directory = S_ISDIR(info.st_mode);
	if (!directory && !S_ISREG(info.st_mode)) return 0;
	NSString *name = COFold(path.lastPathComponent);
	if ([self excludes:name directory:directory]) return 0;
	if (directory) {
		if (!_hasFormats && [self includes:name]) return 1;
		return (info.st_flags & SF_DATALESS) ? -1 : COScanChildren;
	}
	if ([COImageLoader isPhotoPath:path]) return [self matchesPage:path inBook:nil];
	if (![COImageLoader isBookPath:path]) return 0;
	if (![COImageLoader isArchivePath:path]) return [self matchesPage:path inBook:path];
	if (![self allowsArchive:name]) return 0;
	if (!_images.count && [self includes:name]) return 1;
	if ((info.st_flags & SF_DATALESS) || op.cancelled) return -1;
	return [self inspectArchive:path operation:op];
}

- (NSInteger)matchPath:(NSString *)path operation:(NSOperation *)op
{
	if (op.cancelled || !path.length) return -1;
	if (_unknownOnly) return 0;
	// Prevent eviction between stat and open from initiating a download.
	int type = IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES;
	int previous = getiopolicy_np(type, IOPOL_SCOPE_THREAD);
	BOOL changed = previous >= 0 && !setiopolicy_np(type, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF);
	@try {
		NSInteger root = [self inspect:path operation:op];
		if (root != COScanChildren) return root;
		__block NSInteger result = 0;
		NSDirectoryEnumerator *files = [NSFileManager.defaultManager enumeratorAtURL:[NSURL fileURLWithPath:path isDirectory:YES]
			includingPropertiesForKeys:@[] options:NSDirectoryEnumerationSkipsHiddenFiles
			errorHandler:^BOOL(NSURL *url, NSError *error) {
				result = -1;
				return !op.cancelled;
			}];
		if (!files) return -1;
		for (NSURL *url in files) @autoreleasepool {
			if (op.cancelled) return -1;
			NSInteger match = [self inspect:url.path operation:op];
			if (match == COScanChildren) continue;
			if (match > 0) return 2;
			if (match < 0) result = -1;
			// Calling skipDescendants on a leaf can prune the next directory.
			if (url.hasDirectoryPath) [files skipDescendants];
		}
		return op.cancelled ? -1 : result;
	} @finally {
		if (changed) setiopolicy_np(type, IOPOL_SCOPE_THREAD, previous);
	}
}

@end
