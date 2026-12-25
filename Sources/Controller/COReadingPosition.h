#import <Foundation/Foundation.h>

@class COImageLoader, COReadingPosition;

// One window's ordering of a book. Reopening (even the same book) or
// changing order creates a new sequence. Scrolling and zooming do not.
@interface COReadingSequence : NSObject
@property (nonatomic, readonly) COImageLoader *loader;
@property (nonatomic, readonly) NSString *root;
@property (nonatomic, readonly) BOOL recursive;
@property (nonatomic, readonly) BOOL listing;
@property (nonatomic, readonly) BOOL hasMultipleFolders;
+ (BOOL)settings:(NSDictionary *)settings matchLoader:(COImageLoader *)loader defaultRecursive:(BOOL)recursive;
@property (nonatomic, readonly) NSArray<NSString *> *items;
- (instancetype)initWithLoader:(COImageLoader *)loader outerArchive:(NSString *)archive;
- (COReadingPosition *)positionAtIndex:(int)index;
+ (BOOL)bookmark:(NSDictionary *)bookmark belongsToItems:(NSArray<NSString *> *)items;
+ (NSArray<NSDictionary *> *)availableBookmarks:(NSArray<NSDictionary *> *)bookmarks inItems:(NSArray<NSString *> *)items;
@end

// Index distinguishes occurrences within this sequence only. A page, the
// item it opens, and the file Finder can reveal need not have the same path.
@interface COReadingPosition : NSObject
@property (nonatomic, readonly) COReadingSequence *sequence;
@property (nonatomic, readonly) int index;
@property (nonatomic, readonly) NSString *item;
@property (nonatomic, readonly) NSString *originalPath;
@property (nonatomic, readonly) NSString *openPath;
@property (nonatomic, readonly) BOOL folder;
@property (nonatomic, readonly) BOOL cover;
- (BOOL)belongsTo:(COReadingSequence *)sequence;
@end

// Durable identity for bookmarks, where supported by the volume.
FOUNDATION_EXPORT NSDictionary *COBookFileIdentity(NSString *path);
// Short-lived identity while opening or confirming a file action.
@interface COOriginalFile : NSObject
@property (nonatomic, readonly) NSString *path;
- (instancetype)initWithPath:(NSString *)path;
- (BOOL)isUnchanged;
@end
