#import "COBookRecords.h"
#import "COSavedSearch.h"
#import <libkern/OSByteOrder.h>
#import <CoreServices/CoreServices.h>
#import "cooViewer-Swift.h"

NSData *COBookReferenceData(NSString *path)
{
	if (!path.isAbsolutePath) return nil;
	return [[NSURL fileURLWithPath:path] bookmarkDataWithOptions:NSURLBookmarkCreationWithoutImplicitSecurityScope
		includingResourceValuesForKeys:@[NSURLPathKey] relativeToURL:nil error:NULL];
}

// The only bridge from a pre-bookmark Carbon AliasRecord. Its stored byte
// count and version are big-endian. Reject truncated records before conversion.
BOOL COBookReferenceIsLegacy(NSData *data)
{
	if (![data isKindOfClass:NSData.class] || data.length < 8 || data.length > UINT16_MAX) return NO;
	const UInt8 *bytes = data.bytes;
	if (OSReadBigInt16(bytes, 4) != data.length) return NO;
	UInt16 version = OSReadBigInt16(bytes, 6);
	return version == 2 || version == 3;
}

static NSData *COConvertedAlias(NSData *data)
{
	if (!COBookReferenceIsLegacy(data)) return nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
	return CFBridgingRelease(CFURLCreateBookmarkDataFromAliasRecord(NULL, (__bridge CFDataRef)data));
#pragma clang diagnostic pop
}

NSString *COBookReferencePath(NSData *data)
{
	if (![data isKindOfClass:NSData.class] || !data.length) return nil;
	NSError *error = nil;
	NSURLBookmarkResolutionOptions options = NSURLBookmarkResolutionWithoutUI | NSURLBookmarkResolutionWithoutMounting;
	NSURL *url = [NSURL URLByResolvingBookmarkData:data options:options relativeToURL:nil bookmarkDataIsStale:NULL error:&error];
	if (!url && [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadCorruptFileError) {
		data = COConvertedAlias(data);
		if (!data) return nil;
		error = nil;
		url = [NSURL URLByResolvingBookmarkData:data options:options relativeToURL:nil bookmarkDataIsStale:NULL error:&error];
	}
	if (url) return url.fileURL ? url.path : nil;
	// Only an explicit "not found" qualifies for recovery. Inaccessible or
	// unresolvable records must never be interpreted as proof of absence.
	if (!([error.domain isEqual:NSCocoaErrorDomain] &&
			(error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError)) &&
		!([error.domain isEqual:NSOSStatusErrorDomain] && error.code == fnfErr)) return nil;
	NSString *missing = [NSURL resourceValuesForKeys:@[NSURLPathKey] fromBookmarkData:data][NSURLPathKey];
	return [missing isKindOfClass:NSString.class] && missing.isAbsolutePath ? missing : nil;
}

static BOOL COEqual(id a, id b) { return a == b || [a isEqual:b]; }

NSArray *COMapBookmarkPages(NSArray *bookmarks, NSUInteger count, NSUInteger (^map)(NSUInteger index))
{
	if (!bookmarks.count) return bookmarks;
	NSMutableArray *result = [bookmarks mutableCopy];
	for (NSUInteger i = 0; i < bookmarks.count; i++) {
		NSDictionary *mark = bookmarks[i];
		NSInteger page = [mark[@"page"] integerValue];
		if (page < 1 || page > count || [mark[@"unresolvedImagePage"] boolValue]) continue;
		NSMutableDictionary *mapped = [mark mutableCopy];
		NSNumber *number = @(map(page - 1) + 1);
		mapped[@"page"] = [mark[@"page"] isKindOfClass:NSString.class] ? number.stringValue : number;
		result[i] = mapped;
	}
	return result;
}

NSArray *COReversedBookmarks(NSArray *bookmarks, NSUInteger count)
{
	return COMapBookmarkPages(bookmarks, count, ^NSUInteger(NSUInteger index) {
		return count - 1 - index;
	});
}

NSArray *COReversedPairings(NSArray *pairings, NSUInteger count)
{
	if (!pairings.count || count < 2) return pairings;
	NSMutableArray *result = [pairings mutableCopy];
	for (NSUInteger i = 0; i < pairings.count; ++i) {
		NSString *mark = pairings[i];
		if (![mark isKindOfClass:NSString.class]) continue;
		NSInteger page = mark.integerValue;
		if (page < 1 || page > count) continue;
		NSUInteger other = count + 1 - page;
		if ([mark isEqual:@(page).stringValue]) result[i] = @(other).stringValue;
		else if (page < count && [mark isEqual:[NSString stringWithFormat:@"%ld-%ld", page, page + 1]])
			result[i] = [NSString stringWithFormat:@"%lu-%lu", other - 1, other];
	}
	return result;
}

@implementation COBookmarkRevision {
	NSDictionary *_identity;
	NSData *_alias;
	NSArray *_bookmarks;
	NSString *_searchPath;
}

+ (instancetype)revisionOfRecord:(NSDictionary *)record
{
	COBookmarkRevision *revision = [self new];
	if (record[@"smartFolder"] || COIsRegularSavedSearch(record[@"temppath"]))
		revision->_searchPath = [record[@"temppath"] copy];
	revision->_identity = [record[@"fileIdentity"] copy];
	revision->_alias = [record[@"alias"] copy];
	revision->_bookmarks = [record[@"bookmarks"] copy];
	return revision;
}

- (BOOL)matches:(NSDictionary *)record reference:(NSDictionary *)reference
{
	if (!COEqual(_bookmarks, record[@"bookmarks"])) return NO;
	// Saving or resetting an unrelated override can create or drop a
	// metadata-only record. Verify the book even when the list is absent.
	NSDictionary *target = record ?: reference;
	if (_searchPath) return [_searchPath isEqual:target[@"temppath"]] && COIsRegularSavedSearch(_searchPath);
	if (_identity) return [_identity isEqual:target[@"fileIdentity"]];
	if (_alias) return [_alias isEqual:target[@"alias"]];
	if (!record) return reference[@"alias"] != nil;
	if (reference[@"fileIdentity"]) return [reference[@"fileIdentity"] isEqual:record[@"fileIdentity"]];
	return [reference[@"alias"] isEqual:record[@"alias"]];
}
@end

@implementation COBookRecords {
	NSUserDefaults *_defaults;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults
{
	if ((self = [super init])) _defaults = defaults;
	return self;
}

// Pre-1.2b10 records have no version or normalized path. Resolve each
// occurrence in place, including duplicates, and leave unavailable books alone.
static id COMigratePath(id entry, COBookPathResolver resolve)
{
	if (![entry isKindOfClass:NSDictionary.class]) return entry;
	NSString *path = resolve(entry).precomposedStringWithCanonicalMapping;
	if (!path.isAbsolutePath || [entry[@"temppath"] isEqual:path]) return entry;
	NSMutableDictionary *updated = [entry mutableCopy];
	updated[@"temppath"] = path;
	return updated;
}

- (void)migrateLegacyPathsWithResolver:(COBookPathResolver)resolve
{
	NSAssert(NSThread.isMainThread, @"Path migration is a main-thread edit");
	if ([_defaults stringForKey:@"Version"]) return;
	NSDictionary *books = [_defaults dictionaryForKey:@"BookSettings"];
	NSMutableDictionary *updates = [NSMutableDictionary dictionary];
	for (NSString *key in books) {
		id migrated = COMigratePath(books[key], resolve);
		if (migrated != books[key]) updates[key] = migrated;
	}
	if (updates.count) {
		NSMutableDictionary *latest = [[_defaults dictionaryForKey:@"BookSettings"] mutableCopy];
		BOOL changed = NO;
		for (NSString *key in updates) {
			if (![latest[key] isEqual:books[key]]) continue;
			latest[key] = updates[key];
			changed = YES;
		}
		if (changed) [_defaults setObject:latest forKey:@"BookSettings"];
	}
	for (NSString *key in @[@"LastPages", @"RecentItems"]) {
		NSArray *items = [_defaults arrayForKey:key];
		if (!items.count) continue;
		NSMutableArray *updated = [NSMutableArray arrayWithCapacity:items.count];
		for (id entry in items) {
			// Legacy zero meant the first page, which needs no resume point.
			// A shelf selection can still have a meaningful item at index zero.
			if ([key isEqual:@"LastPages"] && [entry isKindOfClass:NSDictionary.class] && !entry[@"shelfItem"] &&
				([entry[@"page"] isEqual:@0] || [entry[@"page"] isEqual:@"0"])) continue;
			[updated addObject:COMigratePath(entry, resolve)];
		}
		if (![updated isEqual:items] && [items isEqual:[_defaults arrayForKey:key]])
			[_defaults setObject:updated forKey:key];
	}
}

// Keep the write capability here. The cleanup can offer only records whose
// absence it verified, once. Compare each original against the current store.
- (COSettingsCleanup *)settingsCleanup
{
	NSAssert(NSThread.isMainThread, @"Settings cleanup starts on the main thread");
	return [[COSettingsCleanup alloc] initWithBooks:[_defaults dictionaryForKey:@"BookSettings"]
		pages:[_defaults arrayForKey:@"LastPages"] apply:^NSUInteger(NSDictionary *missing, NSCountedSet *missingPages) {
			NSMutableDictionary *books = [[self->_defaults dictionaryForKey:@"BookSettings"] mutableCopy];
			NSUInteger removed = 0;
			for (NSString *key in missing) {
				if (![books[key] isEqual:missing[key]]) continue;
				[books removeObjectForKey:key];
				removed++;
			}
			if (removed) [self->_defaults setObject:books forKey:@"BookSettings"];
			if (!missingPages.count) return removed;
			NSArray *pages = [self->_defaults arrayForKey:@"LastPages"];
			NSIndexSet *matches = [pages indexesOfObjectsPassingTest:^BOOL(id entry, NSUInteger index, BOOL *stop) {
				if (![missingPages containsObject:entry]) return NO;
				[missingPages removeObject:entry];
				return YES;
			}];
			if (matches.count) {
				NSMutableArray *updated = [pages mutableCopy];
				[updated removeObjectsAtIndexes:matches];
				[self->_defaults setObject:updated forKey:@"LastPages"];
			}
			return removed + matches.count;
		}];
}

- (void)limitRecentsToCount:(NSUInteger)count
{
	NSAssert(NSThread.isMainThread, @"Recent items are trimmed on the main thread");
	if (!count) {
		[_defaults removeObjectForKey:@"RecentItems"];
		return;
	}
	NSArray *items = [_defaults arrayForKey:@"RecentItems"];
	if (items.count > count) [_defaults setObject:[items subarrayWithRange:NSMakeRange(0, count)] forKey:@"RecentItems"];
}

static void COSetReference(NSMutableDictionary *book, NSDictionary *reference)
{
	if (!reference) return;
	for (NSString *key in @[@"alias", @"temppath", @"fileIdentity", @"shelfReadSubFolder", @"photoSequence", @"directoryRecursive", @"imageFolderBook", @"smartFolder"])
		book[key] = reference[key];
}

- (void)saveOverrides:(NSDictionary *)changes reset:(BOOL)reset forKey:(NSString *)key
		reference:(NSDictionary *)reference reversingPages:(NSUInteger)count
{
	NSAssert(NSThread.isMainThread, @"Book records are committed on the main thread");
	NSDictionary *books = [_defaults dictionaryForKey:@"BookSettings"] ?: @{};
	NSDictionary *previous = books[key];
	if (!previous && !changes.count) return;
	NSMutableDictionary *book = [previous mutableCopy] ?: [NSMutableDictionary new];
	// Change the numbering and its order in one write, using the newest
	// bookmark names and pages, even if another viewer edited this book.
	if (count > 1) {
		book[@"bookmarks"] = COReversedBookmarks(previous[@"bookmarks"], count);
		book[@"marks"] = COReversedPairings(previous[@"marks"], count);
	}
	for (NSString *field in @[@"readMode", @"explicitImageMode", @"sortMode", @"sortDescending", @"marks", @"imagePairings"]) {
		if (reset || changes[field]) book[field] = reset ? nil : changes[field];
	}
	COSetReference(book, reference);
	if (!previous) book[@"pagesListFolders"] = @YES;
	// Dropping an override may leave a metadata-only record. Keep a
	// deliberately empty list, which still registers the book in the editor.
	NSDictionary *updated = [ViewerBookmarkBookList retainedBook:book];
	if (COEqual(previous, updated)) return;
	NSMutableDictionary *next = [books mutableCopy];
	next[key] = updated;
	[_defaults setObject:next forKey:@"BookSettings"];
}

- (BOOL)replaceBookmarks:(NSArray *)bookmarks basedOn:(COBookmarkRevision *)revision
				  forKey:(NSString *)key reference:(NSDictionary *)reference
{
	NSAssert(NSThread.isMainThread, @"Bookmark edits are committed on the main thread");
	NSDictionary *books = [_defaults dictionaryForKey:@"BookSettings"] ?: @{};
	NSDictionary *previous = books[key];
	if (![revision matches:previous reference:reference]) return NO;
	if (COEqual(previous[@"bookmarks"], bookmarks)) return YES;
	NSMutableDictionary *book = [previous mutableCopy] ?: [NSMutableDictionary new];
	COSetReference(book, reference);
	if (!previous) book[@"pagesListFolders"] = @YES;
	NSMutableDictionary *next = [books mutableCopy];
	next[key] = [ViewerBookmarkBookList book:book replacingBookmarks:bookmarks];
	[_defaults setObject:next forKey:@"BookSettings"];
	return YES;
}

- (void)migrateNumberingForKey:(NSString *)key fromRecord:(NSDictionary *)record
				bookmarkPages:(NSArray *)bookmarks pairings:(NSArray *)pairings
{
	NSAssert(NSThread.isMainThread, @"Numbering migration is a main-thread edit");
	NSDictionary *books = [_defaults dictionaryForKey:@"BookSettings"];
	if (!key || ![books[key] isEqual:record] || [record[@"pagesListFolders"] boolValue]) return;
	NSMutableDictionary *book = [record mutableCopy];
	if (record[@"bookmarks"]) book[@"bookmarks"] = bookmarks;
	if (record[@"marks"]) book[@"marks"] = pairings;
	book[@"pagesListFolders"] = @YES;
	NSMutableDictionary *next = [books mutableCopy];
	next[key] = book;
	[_defaults setObject:next forKey:@"BookSettings"];
}

- (void)splitRecordForKey:(NSString *)key fromRecord:(NSDictionary *)record
				  images:(NSDictionary *)images items:(NSDictionary *)items
{
	NSAssert(NSThread.isMainThread, @"Record migration is a main-thread edit");
	NSDictionary *books = [_defaults dictionaryForKey:@"BookSettings"];
	if (!key || ![books[key] isEqual:record]) return;
	NSMutableDictionary *next = [books mutableCopy];
	next[key] = [ViewerBookmarkBookList retainedBook:items];
	images = [ViewerBookmarkBookList retainedBook:images];
	if (images) next[[ViewerBookSettingsKey resolvedKeyWithExistingKeys:next.allKeys existingKey:nil
		baseName:[images[@"temppath"] lastPathComponent]]] = images;
	[_defaults setObject:next forKey:@"BookSettings"];
}

- (void)replaceHistoryEntry:(NSDictionary *)entry with:(NSDictionary *)updated inList:(NSString *)list
{
	NSAssert(NSThread.isMainThread, @"History migration is a main-thread edit");
	NSArray *entries = [_defaults arrayForKey:list];
	NSUInteger index = entry ? [entries indexOfObject:entry] : NSNotFound;
	if (!entries || index == NSNotFound) return;
	NSMutableArray *next = [entries mutableCopy];
	next[index] = updated;
	[_defaults setObject:next forKey:list];
}

static NSDictionary *CORepairReference(NSDictionary *current, NSDictionary *reference, NSDictionary *record)
{
	if (!current || !reference[@"alias"] || !COEqual(record[@"alias"], current[@"alias"]) ||
		!COEqual(record[@"fileIdentity"], current[@"fileIdentity"])) return nil;
	NSMutableDictionary *updated = [current mutableCopy];
	for (NSString *field in @[@"alias", @"temppath", @"fileIdentity"]) updated[field] = reference[field];
	return updated;
}

- (BOOL)repairReference:(NSDictionary *)reference forKey:(NSString *)key fromRecord:(NSDictionary *)record
{
	NSAssert(NSThread.isMainThread, @"Reference repair is a main-thread edit");
	NSDictionary *books = [_defaults dictionaryForKey:@"BookSettings"];
	NSDictionary *book = CORepairReference(books[key], reference, record);
	if (!book) return NO;
	NSMutableDictionary *next = [books mutableCopy];
	next[key] = book;
	[_defaults setObject:next forKey:@"BookSettings"];
	return YES;
}

- (void)repairHistoryReference:(NSDictionary *)reference inList:(NSString *)list
					  atIndex:(NSUInteger)index fromRecord:(NSDictionary *)record
{
	NSAssert(NSThread.isMainThread, @"History repair is a main-thread edit");
	if (![list isEqual:@"RecentItems"] && ![list isEqual:@"LastPages"]) return;
	NSArray *items = [_defaults arrayForKey:list];
	if (index >= items.count) return;
	NSDictionary *updated = CORepairReference(items[index], reference, record);
	if (!updated) return;
	NSMutableArray *next = [items mutableCopy];
	next[index] = updated;
	[_defaults setObject:next forKey:list];
}

- (void)recordPage:(NSDictionary *)entry replacingIndex:(NSNumber *)index
{
	NSAssert(NSThread.isMainThread, @"Reading progress is recorded on the main thread");
	NSArray *pages = [ViewerLastPages updatedWithItems:[_defaults arrayForKey:@"LastPages"] ?: @[]
		removingIndex:index newEntry:entry];
	[_defaults setObject:pages forKey:@"LastPages"];
}

- (void)recordSearch:(NSDictionary *)search replacingIndex:(NSNumber *)searchIndex
				book:(NSDictionary *)book replacingIndex:(NSNumber *)bookIndex limit:(int)limit
{
	NSAssert(NSThread.isMainThread, @"A search and its book share a single history update");
	NSMutableArray *items = [[_defaults arrayForKey:@"RecentItems"] mutableCopy] ?: [NSMutableArray array];
	NSMutableIndexSet *remove = [NSMutableIndexSet indexSet];
	if (searchIndex && searchIndex.unsignedIntegerValue < items.count) [remove addIndex:searchIndex.unsignedIntegerValue];
	if (bookIndex && bookIndex.unsignedIntegerValue < items.count) [remove addIndex:bookIndex.unsignedIntegerValue];
	[items removeObjectsAtIndexes:remove];
	if (book) [items insertObject:book atIndex:0];
	[items insertObject:search atIndex:0];
	if (limit >= 0 && items.count > limit) [items removeObjectsInRange:NSMakeRange(limit, items.count - limit)];
	[_defaults setObject:items forKey:@"RecentItems"];
}

- (void)recordRecent:(NSDictionary *)entry replacingIndex:(NSNumber *)index limit:(int)limit
{
	NSAssert(NSThread.isMainThread, @"Recent items are recorded on the main thread");
	NSArray *items = [ViewerRecentItems updatedWithItems:[_defaults arrayForKey:@"RecentItems"] ?: @[]
		removingIndex:index newEntry:entry cap:limit];
	[_defaults setObject:items forKey:@"RecentItems"];
}
@end
