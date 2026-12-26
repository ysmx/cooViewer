#import "COSettingsCleanup.h"
#import "COReadingPosition.h"
#include <errno.h>
#include <fcntl.h>
#include <sys/fsgetpath.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

typedef NS_ENUM(NSUInteger, COBookPresence) {
	COBookUnverified,
	COBookPresent,
	COBookMissing
};

// A lookup relative to an open, readable parent distinguishes a missing leaf
// from a missing ancestor. The file ID also follows moves outside that parent.
static COBookPresence COCheckBookPresence(COBookPathResolver resolve, NSDictionary *entry, NSDictionary **parent)
{
	if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"alias"] isKindOfClass:NSData.class] ||
		![entry[@"alias"] length]) return COBookUnverified;
	NSString *stored = entry[@"temppath"];
	NSDictionary *identity = entry[@"fileIdentity"];
	if ((stored && ![stored isKindOfClass:NSString.class]) ||
		(identity && (![identity isKindOfClass:NSDictionary.class] ||
			![identity[@"volume"] isKindOfClass:NSString.class] || ![identity[@"file"] isKindOfClass:NSNumber.class] ||
			![identity[@"created"] isKindOfClass:NSNumber.class] || ![identity[@"nanoseconds"] isKindOfClass:NSNumber.class])))
		return COBookUnverified;

	NSString *path = resolve(entry);
	if (![path hasPrefix:@"/"]) return COBookUnverified;
	if (access(path.fileSystemRepresentation, R_OK) == 0) return COBookPresent;
	if (errno != ENOENT || ![identity[@"file"] unsignedLongLongValue] ||
		![stored.precomposedStringWithCanonicalMapping isEqual:path.precomposedStringWithCanonicalMapping])
		return COBookUnverified;

	NSString *folder = path.stringByDeletingLastPathComponent;
	NSDictionary *directory = COBookFileIdentity(folder);
	if (![directory[@"volume"] isEqual:identity[@"volume"]]) return COBookUnverified;
	int fd = open(folder.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
	if (fd < 0) return COBookUnverified;
	struct stat info;
	struct statfs volume;
	char moved[PATH_MAX];
	BOOL missing = fstat(fd, &info) == 0 && info.st_ino == [directory[@"file"] unsignedLongLongValue] &&
		fstatfs(fd, &volume) == 0 && (volume.f_flags & MNT_LOCAL) &&
		fsgetpath(moved, sizeof(moved), &volume.f_fsid, [identity[@"file"] unsignedLongLongValue]) < 0 && errno == ENOENT &&
		fstatat(fd, path.lastPathComponent.fileSystemRepresentation, &info, AT_SYMLINK_NOFOLLOW) < 0 && errno == ENOENT;
	close(fd);
	if (!missing) return COBookUnverified;
	*parent = directory;
	return COBookMissing;
}

@implementation COSettingsCleanup {
	COApplyMissingRecords _apply;
	BOOL _finished;
	NSDictionary *_books;
	NSArray *_keys, *_pages;
	NSMutableDictionary<NSNumber *, NSDictionary *> *_missingParents;
}

- (instancetype)initWithBooks:(NSDictionary *)books pages:(NSArray *)pages apply:(COApplyMissingRecords)apply
{
	if (!(self = [super init])) return nil;
	_apply = [apply copy];
	_books = [books copy];
	_keys = [_books.allKeys copy];
	_pages = [pages copy];
	_count = _keys.count + _pages.count;
	_missingParents = [[NSMutableDictionary alloc] init];
	return self;
}

- (NSDictionary *)entryAtIndex:(NSUInteger)index
{
	return index < _keys.count ? _books[_keys[index]] : _pages[index - _keys.count];
}

- (void)scanNextWithResolver:(COBookPathResolver)resolve
{
	NSDictionary *parent = nil;
	COBookPresence state = COCheckBookPresence(resolve, [self entryAtIndex:_processed], &parent);
	if (state == COBookMissing) _missingParents[@(_processed)] = parent;
	if (state == COBookUnverified) _deferred++;
	_processed++;
}

- (void)cancel { _finished = YES; }

- (BOOL)advanceWithResolver:(COBookPathResolver)resolve
{
	NSAssert(NSThread.isMainThread, @"Settings cleanup runs on the main thread");
	if (_finished) return YES;
	if (_processed < _count) {
		[self scanNextWithResolver:resolve];
		return NO;
	}
	for (NSNumber *index in _missingParents.allKeys) {
		if (_finished) return YES;
		@autoreleasepool {
			NSDictionary *entry = [self entryAtIndex:index.unsignedIntegerValue];
			NSDictionary *parent = nil;
			if (COCheckBookPresence(resolve, entry, &parent) != COBookMissing ||
				![parent isEqual:_missingParents[index]]) {
				[_missingParents removeObjectForKey:index];
				_deferred++;
			}
		}
	}
	if (!_finished) {
		_finished = YES;
		[self commitConfirmedDeletions];
	}
	return YES;
}

- (void)commitConfirmedDeletions
{
	if (!_missingParents.count) return;
	NSMutableDictionary *books = [NSMutableDictionary dictionary];
	NSCountedSet *pages = [NSCountedSet set];
	for (NSNumber *candidate in _missingParents) {
		NSUInteger index = candidate.unsignedIntegerValue;
		if (index < _keys.count) books[_keys[index]] = [self entryAtIndex:index];
		else [pages addObject:[self entryAtIndex:index]];
	}
	_removed = _apply(books, pages);
	_deferred += _missingParents.count - _removed;
}
@end
