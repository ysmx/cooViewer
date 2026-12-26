#import "XADItem.h"

@implementation XADItem {
	XADArchive *_archive;
	int _index;
}

- (instancetype)initWithArchive:(XADArchive *)source index:(int)entry
{
	if ((self = [super init])) {
		_archive = [source retain];
		_index = entry;
		_path = [[source nameOfEntry:entry] copy];
		_encrypted = [source entryIsEncrypted:entry];
		_empty = [source entryHasSize:entry] && [source uncompressedSizeOfEntry:entry] == 0;
	}
	return self;
}

- (void)dealloc
{
	[_path release];
	[_archive release];
	[super dealloc];
}

- (NSData *)data
{
	// All entries seek the same archive handle, including password probes.
	@synchronized (_archive) {
		@try {
			[_archive clearLastError];
			NSData *data = [_archive contentsOfEntry:_index];
			return _archive.lastError == XADNoError ? data : nil;
		} @catch (NSException *exception) {
			return nil;
		}
	}
}

- (BOOL)extractToPath:(NSString *)destination error:(NSError **)error
{
	XADError status;
	@synchronized (_archive) {
		@try {
			[_archive clearLastError];
			BOOL extracted = [_archive _extractEntry:_index as:destination deferDirectories:NO dataFork:YES resourceFork:YES];
			status = _archive.lastError;
			if (extracted && status == XADNoError) return YES;
		} @catch (NSException *exception) {
			status = [XADException parseException:exception];
		}
	}
	if (error) {
		NSError *cause = [NSError errorWithDomain:@"XADMaster" code:status ?: XADUnknownError userInfo:nil];
		*error = [NSError errorWithDomain:NSCocoaErrorDomain
			code:status == XADOutputError ? NSFileWriteUnknownError : NSFileReadCorruptFileError
			userInfo:@{NSFilePathErrorKey:_path, NSUnderlyingErrorKey:cause}];
	}
	return NO;
}

@end
