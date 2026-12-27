#import <Foundation/Foundation.h>

@class COImageLoader, COReadingPosition, COOriginalFile, NSImage;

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
- (instancetype)initWithLoader:(COImageLoader *)loader outerArchive:(COImageLoader *)archive;
- (COReadingPosition *)positionAtIndex:(int)index;
- (BOOL)canStartSpreadAtIndex:(int)index;
// Manual pairing prefers the next image, then the previous one in this section.
- (int)pairingStartForIndex:(int)index;
- (NSArray *)spreadVersionForFirstImage:(NSImage *)first secondImage:(NSImage *)second;
- (BOOL)canPairImage:(NSImage *)first withImage:(NSImage *)second atIndex:(int)index;
+ (NSDictionary *)bookmarkIn:(NSArray<NSDictionary *> *)marks items:(NSArray<NSString *> *)items
					afterPage:(NSNumber *)current forward:(BOOL)forward;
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
// An undisplayed slot can be opened, but cannot authorize deleting a file.
- (COReadingPosition *)positionForImage:(NSImage *)image;
// Check only on an explicit file operation, never when validating the UI.
- (BOOL)displayedFileHasChanged;
- (COOriginalFile *)originalForFileAction;
- (BOOL)belongsTo:(COReadingSequence *)sequence;
@end

// A single mapping or display update can share path and volume lookups.
// Never retain this across user input, file changes, or asynchronous work.
@interface COItemLookup : NSObject
- (instancetype)initWithItems:(NSArray<NSString *> *)items;
- (NSUInteger)indexOfPath:(NSString *)path;
- (NSDictionary *)identityAtIndex:(NSUInteger)index;
@end

// Durable identity for bookmarks, where supported by the volume.
FOUNDATION_EXPORT NSDictionary *COBookFileIdentity(NSString *path);
// Short-lived identity while opening or confirming a file action.
@interface COOriginalFile : NSObject
@property (nonatomic, readonly) NSString *path;
- (instancetype)initWithPath:(NSString *)path;
- (BOOL)isUnchanged;
@end
