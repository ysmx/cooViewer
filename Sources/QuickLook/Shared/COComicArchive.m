#import "COComicArchive.h"
#import <XADMaster/XADArchive.h>
#import <XADMaster/CSHandle.h>
#import <XADMaster/CSFileHandle.h>
#import <ImageIO/ImageIO.h>
#import <limits.h>

static const NSUInteger COMaxEntryBytes = 32 * 1024 * 1024;
NSErrorDomain const COComicArchiveErrorDomain = @"jp.coo.cooViewer.QuickLook";
static NSError *COComicError(COComicArchiveError code) {
    NSString *key;
    switch (code) {
        case COComicArchiveUnavailable:          key = @"ArchiveUnavailable"; break;
        case COComicArchiveUnsupported:          key = @"UnsupportedArchive"; break;
        case COComicArchiveUnsupportedExtension: key = @"UnsupportedExtension"; break;
        case COComicArchiveNoImagePages:         key = @"NoImagePages"; break;
        case COComicArchiveReadFailed:           key = @"ArchiveReadFailed"; break;
        case COComicArchivePageOutOfRange:       key = @"PageOutOfRange"; break;
        case COComicArchiveChanged:              key = @"ArchiveChanged"; break;
        case COComicArchiveUnreadablePage:       key = @"UnreadablePage"; break;
        case COComicArchiveNoReadableCover:      key = @"NoReadableCover"; break;
    }
    NSBundle *bundle = [NSBundle bundleForClass:COComicArchive.class];
    NSString *message = [bundle localizedStringForKey:key value:nil table:@"QuickLook"];
    return [NSError errorWithDomain:COComicArchiveErrorDomain code:code
                          userInfo:@{NSLocalizedDescriptionKey: message}];
}
static BOOL COSafeImageName(NSString *name) {
    if (!name.length || [name hasPrefix:@"/"] || [name containsString:@"\\"] ||
        [name containsString:@":"]) return NO;
    for (NSString *component in name.pathComponents) {
        if ([component isEqualToString:@".."] || [component hasPrefix:@"."] ||
            [component isEqualToString:@"__MACOSX"]) return NO;
    }
    // ImageIO decodes these on the host OS; unsupported codecs are skipped.
    return [@[@"jpg", @"jpeg", @"png", @"gif", @"bmp", @"tif", @"tiff",
              @"heic", @"heif", @"webp", @"avif"] containsObject:name.pathExtension.lowercaseString];
}
@implementation COComicArchive {
    NSURL *_url;
    NSArray<NSNumber *> *_indices;
    NSDictionary *_fileAttributes;
}
+ (BOOL)canRetryError:(NSError *)error {
    return [error.domain isEqual:COComicArchiveErrorDomain] &&
        (error.code == COComicArchiveUnavailable || error.code == COComicArchiveReadFailed);
}
- (COComicArchive *)newPageReader {
    COComicArchive *reader = [[COComicArchive alloc] init];
    reader->_url = _url;
    reader->_fileAttributes = _fileAttributes;
    reader->_indices = _indices;
    reader->_pageNames = _pageNames;
    return reader;
}
- (XADArchive *)openArchive:(NSError **)error {
    NSString *path = _url.isFileURL ? _url.path : nil;
    NSDictionary *attributes = path ? [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL] : nil;
    if (![attributes[NSFileType] isEqual:NSFileTypeRegular]) {
        if (error) *error = COComicError(COComicArchiveUnavailable);
        return nil;
    }
    if (!_fileAttributes) {
        _fileAttributes = attributes;
    } else {
        for (NSString *key in @[NSFileSystemNumber, NSFileSystemFileNumber, NSFileSize, NSFileModificationDate]) {
            id original = _fileAttributes[key], current = attributes[key];
            if (original != current && ![original isEqual:current]) {
                if (error) *error = COComicError(COComicArchiveChanged);
                return nil;
            }
        }
    }
    XADError xadError = XADNoError;
    XADArchive *archive = [[XADArchive alloc] initWithFile:path error:&xadError];
    if (!archive && xadError == XADOpenFileError) {
        if (error) *error = COComicError(COComicArchiveUnavailable);
        return nil;
    }
    // A compressed TAR is a single compression-stream entry around a TAR.
    // Unwrap only that known container, once, with a bounded expanded size.
    if (archive && !archive.isEncrypted && archive.numberOfEntries == 1 &&
        [@[@"gz", @"gzip", @"tgz", @"tar-gz", @"bz2", @"bzip2", @"bz", @"tbz", @"tbz2", @"xz", @"txz", @"z", @"taz", @"tar-z", @"lzma", @"cpgz"] containsObject:_url.pathExtension.lowercaseString] &&
        [@[@"tar", @"cpio"] containsObject:[archive nameOfEntry:0].pathExtension.lowercaseString] &&
        ![archive entryIsLink:0] && ![archive entryIsEncrypted:0]) {
        CSHandle *stream = [archive handleForEntry:0];
        NSMutableData *container = [NSMutableData data];
        uint8_t buffer[32768];
        NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 3.0;
        BOOL complete = NO;
        while (stream && container.length <= COMaxEntryBytes) {
            if (NSProcessInfo.processInfo.systemUptime > deadline) {
                if (error) *error = COComicError(COComicArchiveReadFailed);
                return nil;
            }
            int count = [stream readAtMost:(int)MIN(sizeof(buffer), COMaxEntryBytes + 1 - container.length) toBuffer:buffer];
            if (count <= 0) { complete = YES; break; }
            [container appendBytes:buffer length:(NSUInteger)count];
        }
        archive = complete && container.length && container.length <= COMaxEntryBytes ?
            [[XADArchive alloc] initWithData:container error:&xadError] : nil;
    }
    if (!archive || archive.isEncrypted || archive.isSolid || archive.numberOfEntries > 10000 || archive.numberOfEntries < 0) {
        if (error) *error = COComicError(COComicArchiveUnsupported);
        return nil;
    }
    return archive;
}
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error {
    if (!(self = [super init])) return nil;
    NSTimeInterval started = NSProcessInfo.processInfo.systemUptime;
    _url = [url copy];
    if (![@[@"cbz", @"cbr", @"zip", @"rar", @"7z", @"lha", @"lzh", @"sit", @"sitx", @"hqx", @"bin", @"macbin", @"gz", @"gzip", @"tgz", @"tar-gz", @"bz2", @"bzip2", @"bz", @"tbz2", @"tbz", @"xz", @"txz", @"tar", @"gtar", @"z", @"taz", @"tar-z", @"lzma", @"xar", @"ace", @"arj", @"arc", @"pak", @"spk", @"zoo", @"lbr", @"lqr", @"lzr", @"cab", @"alz", @"dd", @"cpt", @"pit", @"now", @"sea", @"cpio", @"cpgz", @"pax", @"ha", @"nsa", @"sar", @"jar"] containsObject:url.pathExtension.lowercaseString]) {
        if (error) *error = COComicError(COComicArchiveUnsupportedExtension);
        return nil;
    }
    @try {
        XADArchive *archive = [self openArchive:error];
        if (!archive) return nil;
        NSMutableArray<NSDictionary *> *pages = [NSMutableArray array];
        for (int i = 0; i < archive.numberOfEntries; i++) {
            NSString *name = [archive nameOfEntry:i];
            if (!COSafeImageName(name) || [archive entryIsDirectory:i] || [archive entryIsLink:i] ||
                [archive entryIsEncrypted:i]) continue;
            off_t size = [archive uncompressedSizeOfEntry:i];
            if ([archive entryHasSize:i] && size != LLONG_MAX && (size <= 0 || size > (off_t)COMaxEntryBytes)) continue;
            [pages addObject:@{@"name": name, @"index": @(i)}];
        }
        [pages sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSComparisonResult result = [a[@"name"] localizedStandardCompare:b[@"name"]];
            return result == NSOrderedSame ? [a[@"index"] compare:b[@"index"]] : result;
        }];
        _pageNames = [pages valueForKey:@"name"];
        _indices = [pages valueForKey:@"index"];
        _enumerationSeconds = NSProcessInfo.processInfo.systemUptime - started;
        if (!_pageNames.count) {
            if (error) *error = COComicError(COComicArchiveNoImagePages);
            return nil;
        }
    } @catch (NSException *exception) {
        if (error) *error = COComicError(COComicArchiveReadFailed);
        return nil;
    }
    return self;
}
- (NSImage *)imageAtPage:(NSUInteger)page maxPixelSize:(NSUInteger)pixels error:(NSError **)error {
    if (page >= _indices.count) {
        if (error) *error = COComicError(COComicArchivePageOutOfRange);
        return nil;
    }
    _imageReadAttempts++;
    @try {
        XADArchive *archive = [self openArchive:error];
        if (!archive) return nil;
        int index = _indices[page].intValue;
        if (index >= archive.numberOfEntries || ![[archive nameOfEntry:index] isEqual:_pageNames[page]]) {
            if (error) *error = COComicError(COComicArchiveChanged);
            return nil;
        }
        CSHandle *handle = [archive handleForEntry:index];
        NSMutableData *data = [NSMutableData data];
        NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 3.0;
        uint8_t buffer[32768];
        while (handle && data.length <= COMaxEntryBytes) {
            if (NSProcessInfo.processInfo.systemUptime > deadline) {
                if (error) *error = COComicError(COComicArchiveReadFailed);
                return nil;
            }
            int count = [handle readAtMost:(int)MIN(sizeof(buffer), COMaxEntryBytes + 1 - data.length) toBuffer:buffer];
            if (count <= 0) {
                if (!data.length) break;
                NSTimeInterval decodeStarted = NSProcessInfo.processInfo.systemUptime;
                _imageDecodeAttempts++;
                CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
                NSDictionary *properties = source ? CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL)) : nil;
                double width = [properties[(id)kCGImagePropertyPixelWidth] doubleValue];
                double height = [properties[(id)kCGImagePropertyPixelHeight] doubleValue];
                if (width <= 0 || height <= 0 || width > 20000 || height > 20000 || width * height > 40000000) {
                    if (source) CFRelease(source);
                    _imageDecodeSeconds += NSProcessInfo.processInfo.systemUptime - decodeStarted;
                    break;
                }
                CGImageRef image = source ? CGImageSourceCreateThumbnailAtIndex(source, 0,
                    (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                       (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                       (id)kCGImageSourceThumbnailMaxPixelSize: @(MAX(1, MIN(pixels, 4096))),
                       (id)kCGImageSourceShouldCacheImmediately: @YES}) : NULL;
                if (source) CFRelease(source);
                _imageDecodeSeconds += NSProcessInfo.processInfo.systemUptime - decodeStarted;
                if (image) {
                    _decodedImageCount++;
                    NSImage *result = [[NSImage alloc] initWithCGImage:image size:NSZeroSize];
                    CGImageRelease(image);
                    return result;
                }
                break;
            }
            [data appendBytes:buffer length:(NSUInteger)count];
        }
    } @catch (NSException *exception) {
        if ([exception.name isEqual:NSFileHandleOperationException] ||
            [exception.name isEqual:CSCannotOpenFileException] || [exception.name isEqual:CSFileErrorException]) {
            if (error) *error = COComicError(COComicArchiveReadFailed);
            return nil;
        }
    }
    if (error) *error = COComicError(COComicArchiveUnreadablePage);
    return nil;
}
- (NSImage *)firstReadableImageWithMaxPixelSize:(NSUInteger)pixels page:(NSUInteger *)page error:(NSError **)error {
    return [self firstReadableImageWithMaxPixelSize:pixels page:page cancelled:nil error:error];
}
- (NSImage *)firstReadableImageWithMaxPixelSize:(NSUInteger)pixels page:(NSUInteger *)page
                                     cancelled:(BOOL (^)(void))cancelled error:(NSError **)error {
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 5.0;
    // Bound retries: corrupt or unsupported images must not scan an entire book.
    for (NSUInteger i = 0; i < MIN(_pageNames.count, 8); i++) {
        if (cancelled && cancelled()) {
            if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil];
            return nil;
        }
        NSError *failure = nil;
        @autoreleasepool {
            NSImage *image = [self imageAtPage:i maxPixelSize:pixels error:&failure];
            if (image) { if (page) *page = i; return image; }
        }
        if (failure.code != COComicArchiveUnreadablePage) {
            if (error) *error = failure;
            return nil;
        }
        if (NSProcessInfo.processInfo.systemUptime > deadline) break;
    }
    if (error) *error = COComicError(COComicArchiveNoReadableCover);
    return nil;
}
@end
