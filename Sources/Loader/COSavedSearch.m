#import "COSavedSearch.h"
#import "COImageLoader.h"
#import "cooViewer-Swift.h"
#import <CoreServices/CoreServices.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/mount.h>
#include <unistd.h>

BOOL COIsSavedSearchPath(NSString *path)
{
	return [path isKindOfClass:NSString.class] && path.length && [path.pathExtension caseInsensitiveCompare:@"savedSearch"] == NSOrderedSame;
}

BOOL COIsRegularSavedSearch(NSString *path)
{
	struct stat entry;
	return COIsSavedSearchPath(path) && !lstat(path.fileSystemRepresentation, &entry) && S_ISREG(entry.st_mode);
}

NSString *COBookDisplayName(NSString *path)
{
	return COIsRegularSavedSearch(path) ? path.lastPathComponent.stringByDeletingPathExtension : path.lastPathComponent;
}

// Grow the visible suffix only while another item has the same suffix.
NSDictionary<NSString *, NSString *> *CODistinctNames(NSArray<NSString *> *paths, NSOperation *operation)
{
	NSMutableDictionary *names = [NSMutableDictionary dictionary];
	NSCountedSet *counts = [NSCountedSet set];
	for (NSString *path in paths) {
		if (operation.cancelled) return nil;
		[counts addObject:COBookDisplayName(path)];
	}
	NSMutableDictionary *parents = [NSMutableDictionary dictionary];
	for (NSString *path in paths) {
		if (operation.cancelled) return nil;
		if ([counts countForObject:COBookDisplayName(path)] > 1) parents[path] = path.stringByDeletingLastPathComponent;
	}
	while (parents.count) {
		[counts removeAllObjects];
		for (NSString *path in parents) {
			if (operation.cancelled) return nil;
			NSString *parent = parents[path], *folder = path.stringByDeletingLastPathComponent;
			NSString *label = [parent isEqual:@"/"] ? folder :
				[folder substringFromIndex:parent.stringByDeletingLastPathComponent.length];
			if (![parent isEqual:@"/"] && [label hasPrefix:@"/"]) label = [label substringFromIndex:1];
			names[path] = [NSString stringWithFormat:@"%@ — %@", COBookDisplayName(path), label];
			[counts addObject:names[path]];
		}
		for (NSString *path in parents.allKeys) {
			if (operation.cancelled) return nil;
			NSString *parent = parents[path], *next = parent.stringByDeletingLastPathComponent;
			if ([counts countForObject:names[path]] > 1 && next.length && ![parent isEqual:next])
				parents[path] = next;
			else [parents removeObjectForKey:path];
		}
	}
	return names;
}

static NSError *COSearchError(NSInteger code, NSString *path, NSString *message)
{
	NSMutableDictionary *info = [NSMutableDictionary dictionary];
	if (path) info[NSFilePathErrorKey] = path;
	if (message) info[NSLocalizedDescriptionKey] = message;
	return [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:info];
}

static NSError *COLocationError(NSString *path, int cause)
{
	BOOL denied = cause == EACCES || cause == EPERM;
	NSString *format = denied ? NSLocalizedString(@"Access denied to “%@”.", @"") :
		NSLocalizedString(@"Search location unavailable: %@", @"");
	return COSearchError(denied ? NSFileReadNoPermissionError : NSFileReadNoSuchFileError,
		path, [NSString stringWithFormat:format, path]);
}

static NSDictionary *COReadSearch(NSString *path, NSError **error)
{
	int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
	if (fd < 0) {
		if (error) *error = COLocationError(path, errno);
		return nil;
	}
	struct stat file;
	NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
	if (fstat(fd, &file) || !S_ISREG(file.st_mode)) return nil;
	NSData *bytes;
	@try {
		bytes = handle.readDataToEndOfFile;
	} @catch (NSException *exception) {
		if (![exception.name isEqual:NSFileHandleOperationException]) @throw;
		if (error) *error = COSearchError(NSFileReadUnknownError, path, exception.reason);
		return nil;
	}
	id doc = [NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListImmutable format:NULL error:NULL];
	return [doc isKindOfClass:NSDictionary.class] ? doc : nil;
}

// Finder writes a nested scope array with a /System/Volumes/Data path
// alongside the user-facing path. Compare the actual directories, never
// silently broaden a missing, invalid or conflicting scope to the whole Mac.
static NSSet *COScopeKeys(NSArray *scopes, NSError **error)
{
	if (![scopes isKindOfClass:NSArray.class] || !scopes.count) return nil;
	NSMutableSet *keys = [NSMutableSet set];
	for (id scope in scopes) {
		if (![scope isKindOfClass:NSString.class]) return nil;
		if ([scope isEqual:(__bridge NSString *)kMDQueryScopeComputer] && scopes.count == 1) return [NSSet setWithObject:scope];
		if (![scope hasPrefix:@"/"]) {
			if ([scope hasPrefix:@"kMDQueryScope"] && error)
				*error = COSearchError(NSFileReadUnsupportedSchemeError, scope, NSLocalizedString(@"Unsupported Smart Folder scope.", @""));
			return nil;
		}
		struct stat dir;
		const char *directory = [scope fileSystemRepresentation];
		int cause = 0;
		if (stat(directory, &dir)) cause = errno;
		else if (!S_ISDIR(dir.st_mode)) cause = ENOTDIR;
		else if (access(directory, R_OK | X_OK)) cause = errno;
		if (cause) {
			if (error) *error = COLocationError(scope, cause);
			return nil;
		}
		[keys addObject:@[@(dir.st_dev), @(dir.st_ino)]];
	}
	return keys;
}

@implementation COSavedSearch
- (instancetype)initWithPath:(NSString *)path error:(NSError **)error
{
	if (!(self = [super init])) return nil;
	NSError *failure = nil;
	NSDictionary *doc = COReadSearch(path, &failure);
	NSDictionary *raw = doc[@"RawQueryDict"], *criteria = doc[@"SearchCriteria"];
	BOOL valid = doc && (!raw || [raw isKindOfClass:NSDictionary.class]) &&
		(!criteria || [criteria isKindOfClass:NSDictionary.class]);
	if (valid) {
		_query = doc[@"RawQuery"] ?: raw[@"RawQuery"];
		valid = [_query isKindOfClass:NSString.class] &&
			[_query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length &&
			(!raw[@"RawQuery"] || [_query isEqual:raw[@"RawQuery"]]);
	}
	if (valid && ((raw[@"FinderFilesOnly"] && ![raw[@"FinderFilesOnly"] isEqual:@NO]) ||
		(raw[@"UserFilesOnly"] && ![raw[@"UserFilesOnly"] isEqual:@YES]))) {
		valid = NO;
		failure = COSearchError(NSFileReadUnsupportedSchemeError, path, NSLocalizedString(@"Unsupported Smart Folder filters.", @""));
	}
	if (valid) {
		NSArray *secondary = raw[@"SearchScopes"];
		if ([secondary isKindOfClass:NSArray.class] && secondary.count == 1 &&
			[secondary.firstObject isKindOfClass:NSArray.class]) secondary = secondary.firstObject;
		_scopes = criteria[@"FXScopeArrayOfPaths"] ?: secondary;
		NSSet *keys = COScopeKeys(_scopes, &failure);
		valid = keys && (!secondary || secondary == _scopes || [keys isEqual:COScopeKeys(secondary, &failure)]);
	}
	if (!valid) {
		if (error) *error = failure ?: COSearchError(NSFileReadCorruptFileError, path,
			NSLocalizedString(@"Invalid Smart Folder conditions or locations.", @""));
		return nil;
	}
	_path = [path copy];
	return self;
}

- (NSArray<NSString *> *)matchesForOperation:(NSOperation *)operation error:(NSError **)error
{
	MDQueryRef query = MDQueryCreate(NULL, (__bridge CFStringRef)_query, NULL, NULL);
	if (!query) {
		if (error) *error = COSearchError(NSFileReadCorruptFileError, _path, NSLocalizedString(@"Invalid Spotlight query.", @""));
		return nil;
	}
	MDQuerySetSearchScope(query, (__bridge CFArrayRef)_scopes, 0);
	NSMutableArray *matches = nil;
	if (!operation.cancelled && MDQueryExecute(query, 0)) {
		// Run only the search worker's loop. A stopped query never sends a
		// finish notification, so cancellation must also exit this loop.
		while (!operation.cancelled && !MDQueryIsGatheringComplete(query))
			CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
		if (!operation.cancelled) {
			CFIndex count = MDQueryGetResultCount(query);
			matches = [NSMutableArray arrayWithCapacity:count];
			for (CFIndex i = 0; i < count && !operation.cancelled; i++) @autoreleasepool {
				MDItemRef item = (MDItemRef)MDQueryGetResultAtIndex(query, i);
				NSString *path = item ? CFBridgingRelease(MDItemCopyAttribute(item, kMDItemPath)) : nil;
				if ([path isKindOfClass:NSString.class] && path.isAbsolutePath) [matches addObject:path];
			}
		}
		MDQueryStop(query);
	}
	CFRelease(query);
	if (operation.cancelled) {
		if (error) *error = COSearchError(NSUserCancelledError, _path, nil);
		return nil;
	}
	if (!matches && error) *error = COSearchError(NSFileReadUnknownError, _path, NSLocalizedString(@"Spotlight search failed.", @""));
	return matches;
}
@end

// Keep a session identity even on volumes that don't support persistent IDs.
// Modifying tags or adding a page must not change the identity of a volume.
static NSArray *COEntryIdentity(const struct stat *entry)
{
	return @[@(entry->st_dev), @(entry->st_ino), @(entry->st_birthtimespec.tv_sec), @(entry->st_birthtimespec.tv_nsec)];
}

static BOOL COExcludedDirectory(NSString *path, NSMutableDictionary *cache)
{
	// macOS aliases /var and /tmp, and hides /Volumes and ~/Library.
	// Those prefixes also contain visible external disks and iCloud Drive.
	if (path.length < 2 || [path isEqual:@"/var"] || [path isEqual:@"/tmp"]) return NO;
	if (cache[path]) return [cache[path] boolValue];
	struct stat entry;
	NSNumber *package = nil;
	if (!lstat(path.fileSystemRepresentation, &entry)) {
		if (S_ISLNK(entry.st_mode)) return YES;
		NSURL *url = [NSURL fileURLWithPath:path isDirectory:YES];
		[url getResourceValue:&package forKey:NSURLIsPackageKey error:nil];
	}
	BOOL excluded = [path.lastPathComponent hasPrefix:@"."] || package.boolValue ||
		COExcludedDirectory(path.stringByDeletingLastPathComponent, cache);
	cache[path] = @(excluded);
	return excluded;
}

static BOOL COContainedImage(NSString *path, NSSet *folders, NSMutableDictionary *reachable)
{
	NSString *parent = path.stringByDeletingLastPathComponent;
	if (parent.length < 2) return [folders containsObject:parent];
	if (reachable[parent]) return [reachable[parent] boolValue];
	BOOL grouped = [folders containsObject:parent] || (!access(parent.fileSystemRepresentation, R_OK | X_OK) &&
		COContainedImage(parent, folders, reachable));
	reachable[parent] = @(grouped);
	return grouped;
}

// An exFAT image can regain the same device, inode and creation time
// immediately after being ejected. One event-only descriptor per mount
// becomes invalid on eject without preventing it. A reload shares these
// references, including while a search has no matching items.
@interface COSearchMount : NSObject
@property (nonatomic, readonly) NSString *session;
@property (nonatomic, readonly) BOOL connected;
- (instancetype)initWithItem:(NSString *)path device:(dev_t)device;
@end

@implementation COSearchMount {
	int _descriptor;
	dev_t _device;
}

- (instancetype)initWithItem:(NSString *)path device:(dev_t)device
{
	if (!(self = [super init])) return nil;
	_device = device;
	struct statfs volume;
	int flags = O_EVTONLY | O_NOFOLLOW | O_CLOEXEC;
	_descriptor = statfs(path.fileSystemRepresentation, &volume) ? -1 : open(volume.f_mntonname, flags);
	if (!self.connected) {
		// The user may have access to the item but not the root directory.
		if (_descriptor >= 0) close(_descriptor);
		_descriptor = open(path.fileSystemRepresentation, flags);
		if (!self.connected) return nil;
	}
	_session = NSUUID.UUID.UUIDString;
	return self;
}

- (BOOL)connected
{
	struct stat entry;
	return _descriptor >= 0 && !fstat(_descriptor, &entry) && entry.st_dev == _device;
}

- (void)dealloc
{
	if (_descriptor >= 0) close(_descriptor);
}
@end

@implementation COSearchResults {
	NSDictionary<NSString *, NSArray *> *_identities;
	NSDictionary<NSString *, NSString *> *_names;
	NSDictionary<NSNumber *, COSearchMount *> *_mounts;
}

- (instancetype)initWithPath:(NSString *)path matches:(NSArray<NSString *> *)matches operation:(NSOperation *)operation
{
	return [self initWithPath:path matches:matches sort:0 descending:NO reloading:nil operation:operation];
}

- (instancetype)initWithPath:(NSString *)path matches:(NSArray<NSString *> *)matches sort:(NSInteger)sort
				  descending:(BOOL)descending reloading:(COSearchResults *)previous operation:(NSOperation *)operation
{
	if (!(self = [super init])) return nil;
	_path = [path copy];
	NSMutableDictionary<NSNumber *, COSearchMount *> *mounts = [NSMutableDictionary dictionary];
	if ([previous.path isEqual:path]) {
		for (NSNumber *device in previous->_mounts) {
			COSearchMount *mount = previous->_mounts[device];
			if (mount.connected) mounts[device] = mount;
		}
	}
	_hadMatches = matches.count != 0;
	NSMutableDictionary *identities = [NSMutableDictionary dictionary], *excluded = [NSMutableDictionary dictionary];
	NSMutableSet *folders = [NSMutableSet set];
	for (NSString *item in matches) @autoreleasepool {
		if (operation.cancelled) return nil;
		if (![item isKindOfClass:NSString.class] || ![item hasPrefix:@"/"] || identities[item] ||
			[item.lastPathComponent hasPrefix:@"."]) continue;
		struct stat entry;
		if (lstat(item.fileSystemRepresentation, &entry)) {
			if (!_inaccessiblePath && (errno == EPERM || errno == EACCES)) _inaccessiblePath = item;
			continue;
		}
		BOOL folder = S_ISDIR(entry.st_mode);
		if (!folder && (!S_ISREG(entry.st_mode) || (![COImageLoader isPhotoPath:item] && ![COImageLoader isBookPath:item]))) continue;
		if ((entry.st_flags & UF_HIDDEN) || COExcludedDirectory(folder ? item : item.stringByDeletingLastPathComponent, excluded)) continue;
		if (access(item.fileSystemRepresentation, folder ? R_OK | X_OK : R_OK)) {
			if (!_inaccessiblePath) _inaccessiblePath = item;
			continue;
		}
		NSNumber *device = @(entry.st_dev);
		if (!mounts[device]) mounts[device] = [[COSearchMount alloc] initWithItem:item device:entry.st_dev];
		if (!mounts[device]) {
			if (!_inaccessiblePath) _inaccessiblePath = item;
			continue;
		}
		if (folder) [folders addObject:item];
		identities[item] = COEntryIdentity(&entry);
	}
	// Decide membership after all readable folders are known. Only images
	// can be reached as pages of those volumes. Matched books keep a slot.
	if (folders.count) {
		NSMutableDictionary *reachable = [NSMutableDictionary dictionary];
		for (NSString *item in identities.allKeys) @autoreleasepool {
			if (operation.cancelled) return nil;
			if (![folders containsObject:item] && [COImageLoader isPhotoPath:item] &&
				COContainedImage(item, folders, reachable)) [identities removeObjectForKey:item];
		}
	}
	_folders = [folders copy];
	_identities = identities;
	_mounts = mounts;
	_paths = [self order:identities.allKeys sort:sort descending:descending operation:operation];
	if (!_paths || operation.cancelled) return nil;
	_names = CODistinctNames(_paths, operation);
	return operation.cancelled ? nil : self;
}

- (NSString *)emptyMessage
{
	return _hadMatches && !_paths.count ? NSLocalizedString(@"No items to display.", @"") :
		NSLocalizedString(@"No matching items.", @"");
}

- (NSString *)nameForPath:(NSString *)path
{
	return path ? _names[path] ?: path.lastPathComponent : nil;
}

- (BOOL)containsOriginalAtPath:(NSString *)path
{
	NSArray *identity = path ? _identities[path] : nil;
	struct stat entry;
	return identity && _mounts[identity.firstObject].connected && !lstat(path.fileSystemRepresentation, &entry) &&
		(S_ISREG(entry.st_mode) || S_ISDIR(entry.st_mode)) && [identity isEqual:COEntryIdentity(&entry)];
}

// Preview workers also request sample pages that weren't Spotlight hits.
- (BOOL)hasChangedHitAtPath:(NSString *)path
{
	return path && _identities[path] && ![self containsOriginalAtPath:path];
}

- (NSArray *)sessionIdentityForPath:(NSString *)path
{
	NSArray *identity = path ? _identities[path] : nil;
	COSearchMount *mount = identity ? _mounts[identity.firstObject] : nil;
	return mount.connected ? @[mount.session, identity] : nil;
}

- (BOOL)hasSameItem:(NSString *)path as:(COSearchResults *)other
{
	NSArray *identity = path ? _identities[path] : nil;
	if (!other || ![identity isEqual:other->_identities[path]]) return NO;
	COSearchMount *a = _mounts[identity.firstObject], *b = other->_mounts[identity.firstObject];
	return a == b || (a.connected && b.connected);
}

- (BOOL)isVolume:(NSString *)path
{
	return path && _identities[path] && ([_folders containsObject:path] || [COImageLoader isBookPath:path]);
}

- (NSArray<NSString *> *)order:(NSArray<NSString *> *)paths sort:(NSInteger)sort descending:(BOOL)descending
					operation:(NSOperation *)operation
{
	return [ViewerFileSort searchPaths:paths sort:sort descending:descending operation:operation];
}
@end
