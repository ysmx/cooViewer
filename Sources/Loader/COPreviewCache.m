#import "COPreviewCache.h"
#import <CommonCrypto/CommonDigest.h>
#import <sqlite3.h>
#import <unistd.h>
#import <stdlib.h>
#import <sys/stat.h>
#include <errno.h>

static NSString *const COStorePreviews = @"StorePreviewsOnDisk";
static NSString *const COPreviewLimit = @"PreviewCacheByteLimit";

// Paths and archive member names are needed only to identify an entry.
static NSData *COStorageKey(NSArray *components)
{
	NSData *data = [NSPropertyListSerialization dataWithPropertyList:components
		format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
	if (!data || data.length > UINT32_MAX) return nil;
	unsigned char digest[CC_SHA256_DIGEST_LENGTH];
	CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
	return [NSData dataWithBytes:digest length:sizeof(digest)];
}

@implementation COPreviewCache {
	NSURL *_directory;
	NSUserDefaults *_defaults;
	NSUInteger _limit;
	dispatch_queue_t _storage, _encoder;
	NSUInteger _pendingCost;
	sqlite3 *_db;
	BOOL _enabled, _corrupt;
	NSUInteger _clearing;
	NSObject *_generation;
	NSMapTable<NSOperation *, NSObject *> *_operations;
}

+ (instancetype)sharedCache
{
	static COPreviewCache *cache;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSURL *root = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
		NSURL *directory = [root URLByAppendingPathComponent:NSBundle.mainBundle.bundleIdentifier isDirectory:YES];
		cache = [[self alloc] initWithDirectory:directory defaults:NSUserDefaults.standardUserDefaults];
	});
	return cache;
}

- (instancetype)initWithDirectory:(NSURL *)directory defaults:(NSUserDefaults *)defaults
{
	return [self initWithDirectory:directory byteLimit:512 * COPreviewMegabyte defaults:defaults];
}

- (instancetype)initWithDirectory:(NSURL *)directory byteLimit:(NSUInteger)byteLimit defaults:(NSUserDefaults *)defaults
{
	if ((self = [super init])) {
		_directory = directory;
		id saved = [defaults objectForKey:COPreviewLimit];
		int64_t limit = [saved isKindOfClass:NSNumber.class] ? [saved longLongValue] : 0;
		_limit = limit >= (int64_t)COPreviewMegabyte ? (NSUInteger)limit : byteLimit;
		_defaults = defaults;
		[defaults registerDefaults:@{COStorePreviews: @YES}];
		_enabled = [defaults boolForKey:COStorePreviews];
		_generation = [NSObject new];
		_operations = [NSMapTable weakToStrongObjectsMapTable];
		_storage = dispatch_queue_create("cooViewer.previewStorage", DISPATCH_QUEUE_SERIAL);
		_encoder = dispatch_queue_create("cooViewer.previewEncoding",
			dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
		// A previous session may have quit before a requested reduction finished.
		if (_enabled && saved) [self scheduleTrim];
	}
	return self;
}

- (void)dealloc
{
	if (_db) sqlite3_close(_db);
}

- (void)invalidate
{
	@synchronized (self) {
		_generation = nil;
		_enabled = NO;
	}
	// Only the storage queue uses the connection. Do not wait for the
	// encoder, which may still be rendering a large, now unneeded image.
	dispatch_sync(_storage, ^{
		if (self->_db) sqlite3_close(self->_db);
		self->_db = NULL;
	});
}

- (BOOL)isEnabled
{
	@synchronized (self) { return _enabled; }
}

- (void)setEnabled:(BOOL)enabled
{
	@synchronized (self) {
		if (!_generation || _enabled == enabled) return;
		_enabled = enabled;
		_generation = [NSObject new];
		[_defaults setBool:enabled forKey:COStorePreviews];
	}
	if (enabled) [self scheduleTrim];
}

- (NSUInteger)byteLimit
{
	@synchronized (self) { return _limit; }
}

- (void)setByteLimit:(NSUInteger)limit
{
	if (limit < COPreviewMegabyte || limit > INT64_MAX) return;
	BOOL trim;
	@synchronized (self) {
		if (!_generation || _limit == limit) return;
		trim = _enabled && limit < _limit;
		_limit = limit;
		[_defaults setInteger:limit forKey:COPreviewLimit];
	}
	if (trim) [self scheduleTrim];
}

- (NSObject *)generation
{
	@synchronized (self) { return _enabled && !_clearing ? _generation : nil; }
}

- (NSObject *)generationForOperation:(NSOperation *)operation
{
	if (!operation) return self.generation;
	// All tiles in a grid or mosaic share one operation. Clearing during
	// its first read must also prevent its last tile from repopulating it.
	@synchronized (self) {
		NSObject *generation = [_operations objectForKey:operation];
		if (!generation) {
			generation = self.generation ?: NSNull.null;
			[_operations setObject:generation forKey:operation];
		}
		return generation == self.generation ? generation : nil;
	}
}

- (NSURL *)databaseURL
{
	return [_directory URLByAppendingPathComponent:@"Previews-v1.sqlite"];
}

// The connection is confined to _storage. A missing cache stays absent until
// there is actually a preview worth writing.
- (BOOL)openForWriting:(BOOL)writing
{
	_corrupt = NO;
	@synchronized (self) { if (!_generation) return NO; }
	if (_db) return YES;
	NSURL *url = self.databaseURL;
	if (!url.isFileURL) return NO;
	NSFileManager *files = NSFileManager.defaultManager;
	struct stat entry;
	if (lstat(url.fileSystemRepresentation, &entry) == 0) {
		if (!S_ISREG(entry.st_mode)) return NO;
	} else if (!writing || errno != ENOENT) {
		return NO;
	}
	if (writing && ![files createDirectoryAtURL:_directory withIntermediateDirectories:YES
		attributes:@{NSFilePosixPermissions:@0700} error:nil]) return NO;
	int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX | (writing ? SQLITE_OPEN_CREATE : 0);
#ifdef SQLITE_OPEN_NOFOLLOW
	flags |= SQLITE_OPEN_NOFOLLOW;
#endif
	// SQLite rejects symlinks in every component with NOFOLLOW. macOS
	// may hand us /var or /tmp, both aliases of paths under /private.
	char parent[PATH_MAX];
	if (!realpath(_directory.fileSystemRepresentation, parent)) return NO;
	NSURL *resolved = [NSURL fileURLWithFileSystemRepresentation:parent isDirectory:YES relativeToURL:nil];
	int status = sqlite3_open_v2([resolved URLByAppendingPathComponent:url.lastPathComponent].fileSystemRepresentation, &_db, flags, NULL);
	if (status == SQLITE_OK) {
		sqlite3_busy_timeout(_db, 50);
		status = sqlite3_exec(_db,
			"PRAGMA auto_vacuum=FULL;"
			"PRAGMA synchronous=NORMAL;"
			"PRAGMA foreign_keys=ON;"
			"CREATE TABLE IF NOT EXISTS preview (key BLOB PRIMARY KEY, data BLOB NOT NULL);"
			"CREATE TABLE IF NOT EXISTS recent (key BLOB PRIMARY KEY REFERENCES preview(key) ON DELETE CASCADE,"
			" used REAL NOT NULL) WITHOUT ROWID;"
			"CREATE INDEX IF NOT EXISTS oldest ON recent(used);", NULL, NULL, NULL);
	}
	if (status == SQLITE_OK) return YES;
	_corrupt = (status == SQLITE_CORRUPT || status == SQLITE_NOTADB);
	sqlite3_close(_db);
	_db = NULL;
	return NO;
}

- (int64_t)scalar:(const char *)sql
{
	sqlite3_stmt *statement = NULL;
	int64_t value = -1;
	if (sqlite3_prepare_v2(_db, sql, -1, &statement, NULL) == SQLITE_OK &&
		sqlite3_step(statement) == SQLITE_ROW) value = sqlite3_column_int64(statement, 0);
	sqlite3_finalize(statement);
	return value;
}

// Keep access times separate so touching a cover never has to materialize
// its multi-megabyte image a second time inside SQLite.
- (BOOL)touchKey:(NSData *)key
{
	sqlite3_stmt *touch = NULL;
	BOOL success = NO;
	if (sqlite3_prepare_v2(_db, "INSERT OR REPLACE INTO recent(key,used) VALUES(?1,?2)", -1, &touch, NULL) == SQLITE_OK) {
		sqlite3_bind_blob(touch, 1, key.bytes, (int)key.length, SQLITE_TRANSIENT);
		sqlite3_bind_double(touch, 2, NSDate.timeIntervalSinceReferenceDate);
		success = sqlite3_step(touch) == SQLITE_DONE;
	}
	sqlite3_finalize(touch);
	return success;
}

- (NSData *)readKey:(NSData *)key
{
	if (![self openForWriting:NO]) return nil;
	sqlite3_stmt *query = NULL;
	NSData *data = nil;
	if (sqlite3_prepare_v2(_db, "SELECT data FROM preview WHERE key=?1", -1, &query, NULL) == SQLITE_OK) {
		sqlite3_bind_blob(query, 1, key.bytes, (int)key.length, SQLITE_TRANSIENT);
		if (sqlite3_step(query) == SQLITE_ROW) {
			int length = sqlite3_column_bytes(query, 0);
			if (length > 0 && length <= self.byteLimit)
				data = [NSData dataWithBytes:sqlite3_column_blob(query, 0) length:length];
		}
	}
	sqlite3_finalize(query);
	if (data) [self touchKey:key];
	return data;
}

- (NSDictionary *)recordForKey:(NSArray *)key generation:(NSObject *)generation
{
	if (!generation || generation != self.generation) return nil;
	NSData *digest = COStorageKey(key);
	if (!digest) return nil;
	__block NSData *data;
	dispatch_sync(_storage, ^{
		if (generation == self.generation) data = [self readKey:digest];
	});
	if (!data || generation != self.generation) return nil;
	id record = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:nil];
	return [record isKindOfClass:NSDictionary.class] ? record : nil;
}

- (BOOL)trimToLimitAfterInsert:(BOOL)inserting
{
	// SQLite already maintains page counts. Check them in constant time
	// instead of scanning every thumbnail on every insert.
	const char *usage = "SELECT (page_count-freelist_count)*page_size "
		"FROM pragma_page_count, pragma_freelist_count, pragma_page_size";
	int64_t bytes = [self scalar:usage];
	if (bytes < 0) return NO;
	int64_t limit = (int64_t)self.byteLimit;
	if (bytes <= limit) return YES;
	if (!inserting) {
		// A reduced limit may rule out whole covers. Discard those before
		// evicting smaller previews by age. SQLite reads only the blob lengths.
		sqlite3_stmt *oversized = NULL;
		if (sqlite3_prepare_v2(_db, "DELETE FROM preview WHERE length(data)>?1", -1, &oversized, NULL) != SQLITE_OK) return NO;
		sqlite3_bind_int64(oversized, 1, limit);
		BOOL success = sqlite3_step(oversized) == SQLITE_DONE;
		sqlite3_finalize(oversized);
		if (!success) return NO;
		bytes = [self scalar:usage];
		if (bytes <= limit) return bytes >= 0;
	}

	// Leave some headroom during normal writes. A setting change only
	// needs to reach the new limit, even when it is reduced by several GB.
	int64_t target = inserting ? limit - limit / 20 : limit;
	int64_t count = [self scalar:"SELECT count(*) FROM recent"];
	sqlite3_stmt *evict = NULL;
	if (sqlite3_prepare_v2(_db, "DELETE FROM preview WHERE key IN "
		"(SELECT key FROM recent ORDER BY used LIMIT ?1)", -1, &evict, NULL) != SQLITE_OK) return NO;
	while (bytes > target && count > 0) {
		// If the new preview cannot fit even by itself with the SQLite
		// metadata, roll back the insert and keep the previous contents.
		if (inserting && count == 1) break;
		sqlite3_bind_int64(evict, 1, MIN(16, MAX(1, count / 10)));
		if (sqlite3_step(evict) != SQLITE_DONE || sqlite3_changes(_db) == 0) {
			bytes = -1;
			break;
		}
		count -= sqlite3_changes(_db);
		sqlite3_reset(evict);
		bytes = [self scalar:usage];
	}
	sqlite3_finalize(evict);
	return bytes >= 0 && bytes <= limit;
}

- (void)scheduleTrim
{
	dispatch_async(_storage, ^{
		if (![self openForWriting:NO] || sqlite3_exec(self->_db, "BEGIN IMMEDIATE", NULL, NULL, NULL) != SQLITE_OK) return;
		if (![self trimToLimitAfterInsert:NO] || sqlite3_exec(self->_db, "COMMIT", NULL, NULL, NULL) != SQLITE_OK)
			sqlite3_exec(self->_db, "ROLLBACK", NULL, NULL, NULL);
	});
}

- (void)writeData:(NSData *)data key:(NSData *)key
{
	if (![self openForWriting:YES] || sqlite3_exec(_db, "BEGIN IMMEDIATE", NULL, NULL, NULL) != SQLITE_OK) return;
	sqlite3_stmt *insert = NULL;
	BOOL success = NO;
	if (sqlite3_prepare_v2(_db, "INSERT OR REPLACE INTO preview(key,data) VALUES (?1,?2)",
		-1, &insert, NULL) == SQLITE_OK) {
		sqlite3_bind_blob(insert, 1, key.bytes, (int)key.length, SQLITE_TRANSIENT);
		sqlite3_bind_blob(insert, 2, data.bytes, (int)data.length, SQLITE_TRANSIENT);
		success = sqlite3_step(insert) == SQLITE_DONE;
	}
	sqlite3_finalize(insert);
	if (!success || ![self touchKey:key] || ![self trimToLimitAfterInsert:YES] || sqlite3_exec(_db, "COMMIT", NULL, NULL, NULL) != SQLITE_OK)
		sqlite3_exec(_db, "ROLLBACK", NULL, NULL, NULL);
}

- (void)storeForKey:(NSArray *)key generation:(NSObject *)generation cost:(NSUInteger)cost produce:(NSDictionary *(^)(void))produce
{
	// Never back-pressure the reader. Charge for pixels, with a minimum
	// per job so even a very dense grid cannot enqueue unbounded work.
	static const NSUInteger budget = 64 * 1024 * 1024;
	cost = MAX(cost, 512 * 1024);
	@synchronized (self) {
		if (!generation || generation != self.generation || cost > budget - _pendingCost) return;
		_pendingCost += cost;
	}
	dispatch_async(_encoder, ^{
		@autoreleasepool {
			NSDictionary *record = generation == self.generation ? produce() : nil;
			if (record && generation == self.generation) {
				NSData *digest = COStorageKey(key);
				NSData *data = [NSPropertyListSerialization dataWithPropertyList:record
					format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
				if (digest && data.length && data.length <= INT_MAX)
					dispatch_sync(self->_storage, ^{
						if (generation == self.generation && data.length <= self.byteLimit) [self writeData:data key:digest];
					});
			}
			@synchronized (self) { self->_pendingCost -= cost; }
		}
	});
}

- (void)measureWithCompletion:(void (^)(int64_t))completion
{
	dispatch_async(_encoder, ^{
		dispatch_async(self->_storage, ^{
			int64_t bytes = 0;
			if ([self openForWriting:NO]) bytes = [self scalar:"SELECT coalesce(sum(length(data)),0) FROM preview"];
			else if ([NSFileManager.defaultManager fileExistsAtPath:self.databaseURL.path]) bytes = -1;
			dispatch_async(dispatch_get_main_queue(), ^{ completion(bytes); });
		});
	});
}

- (void)clearWithCompletion:(void (^)(BOOL))completion
{
	@synchronized (self) {
		if (!_generation) {
			dispatch_async(dispatch_get_main_queue(), ^{ completion(NO); });
			return;
		}
		_generation = [NSObject new];
		_clearing++;
	}
	dispatch_async(_storage, ^{
		// FULL auto-vacuum reclaims the payload pages on commit. Keep the
		// connection usable by other windows and other running instances.
		NSURL *url = self.databaseURL;
		struct stat before, current;
		BOOL regular = url.isFileURL && lstat(url.fileSystemRepresentation, &before) == 0 && S_ISREG(before.st_mode);
		BOOL success;
		if ([self openForWriting:NO]) {
			success = sqlite3_exec(self->_db, "DELETE FROM preview", NULL, NULL, NULL) == SQLITE_OK;
		} else {
			// A failed open proves corruption only for that specific file.
			// Never remove a link, replacement or inaccessible store.
			if (!url.isFileURL) success = NO;
			else if (lstat(url.fileSystemRepresentation, &current) != 0) success = errno == ENOENT;
			else success = self->_corrupt && regular && S_ISREG(current.st_mode) &&
				before.st_dev == current.st_dev && before.st_ino == current.st_ino &&
				before.st_ctimespec.tv_sec == current.st_ctimespec.tv_sec &&
				before.st_ctimespec.tv_nsec == current.st_ctimespec.tv_nsec &&
				unlink(url.fileSystemRepresentation) == 0;
		}
		@synchronized (self) { self->_clearing--; }
		dispatch_async(dispatch_get_main_queue(), ^{ completion(success); });
	});
}
@end
