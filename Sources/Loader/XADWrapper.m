#import "XADWrapper.h"
#import "XADItem.h"
#import <errno.h>

@implementation XADWrapper {
	XADArchive *_archive;
	NSDictionary<NSString *, XADItem *> *_firstEntryByPath;
	XADItem *_passwordEntry;
}

- (instancetype)initWithPath:(NSString *)path
{
	return [self initWithPath:path error:NULL];
}

- (instancetype)initWithPath:(NSString *)path error:(NSError **)error
{
	if (!(self = [super init])) return nil;
	FILE *file = fopen(path.fileSystemRepresentation, "rb");
	if (!file) {
		if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSFilePathErrorKey:path}];
		[self release];
		return nil;
	}
	fclose(file);

	XADError status = XADNoError;
	@try {
		_archive = [[XADArchive alloc] initWithFile:path error:&status];
		// XAD can return a partial archive as well as an error.
		if (_archive && status == XADNoError && !_archive.isCorrupted && _archive.numberOfEntries >= 0) {
			_crypted = _archive.isEncrypted;
			NSMutableArray *entries = [NSMutableArray array];
			NSMutableDictionary *firstByPath = [NSMutableDictionary dictionary];
			for (int i = 0; i < _archive.numberOfEntries; i++) {
				if ([_archive entryIsDirectory:i] || [_archive entryIsLink:i]) continue;
				XADItem *entry = [[[XADItem alloc] initWithArchive:_archive index:i] autorelease];
				if (!entry.path.length) {
					status = XADEncodingError;
					break;
				}
				[entries addObject:entry];
				// Preserve every occurrence in archive order. A lookup by name has
				// always preferred the first non-empty entry with that exact name.
				if (!entry.empty && !firstByPath[entry.path]) firstByPath[entry.path] = entry;
				if (entry.encrypted && !entry.empty && !_passwordEntry) _passwordEntry = entry;
			}
			if (status == XADNoError) {
				_contents = [entries copy];
				_firstEntryByPath = [firstByPath copy];
				return self;
			}
		}
	} @catch (NSException *exception) {
		status = [XADException parseException:exception];
	}
	if (error) {
		NSError *cause = [NSError errorWithDomain:@"XADMaster" code:status ?: XADIllegalDataError userInfo:nil];
		*error = [NSError errorWithDomain:NSCocoaErrorDomain
			code:status == XADPasswordError ? NSFileReadNoPermissionError : NSFileReadCorruptFileError
			userInfo:@{NSFilePathErrorKey:path, NSUnderlyingErrorKey:cause}];
	}
	[self release];
	return nil;
}

- (void)dealloc
{
	[_firstEntryByPath release];
	[_contents release];
	[_archive release];
	[super dealloc];
}

- (NSData *)itemForPath:(NSString *)path
{
	return path ? [_firstEntryByPath[path] data] : nil;
}

- (void)setPassword:(NSString *)password
{
	@synchronized (_archive) { [_archive setPassword:password]; }
}

- (BOOL)checkPassword
{
	return !_crypted || _passwordEntry.data.length > 0;
}

@end
