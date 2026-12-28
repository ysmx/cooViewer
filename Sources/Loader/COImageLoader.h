@class COReadingFilter, COSmartQuery;
#import <Cocoa/Cocoa.h>
#import "COImageRequests.h"
#import "COPDFImage.h"
#import "COPDFImageRep.h"

@class XADWrapper, COSearchResults;

// Value 1 ("hetimazip") is reserved/disabled; nothing in this class ever sets it.
typedef NS_ENUM(NSInteger, COImageLoaderMode) {
	COImageLoaderModeError = -1,
	COImageLoaderModeDirectory = 0,
	COImageLoaderModeArchive = 2,
	COImageLoaderModeSavedSearch = 3,
	COImageLoaderModePDF = 4,
};

typedef NS_ENUM(NSInteger, COImageLoadState) {
	COImageLoadFailed,
	COImageLoadCancelled,
	COImageLoadEmpty,
	COImageLoadReady,
};

// Both page requests enumerate the same images. Their entry points
// distinguish saved settings, history and the destination of "Parent Folder".
typedef NS_ENUM(NSInteger, COFolderContent) {
	COFolderItems, COFolderPages, COFolderPagesFromImage,
	// Images and books at any depth, as v1.7.9 numbered a folder with
	// "Read Subfolders" on. Only resolves those numbers; never displayed.
	COFolderFlatItems
};

@interface COImageLoader : NSObject {
	BOOL inTempDir;
	BOOL passwordVerified;
	
	id controller;
	
	NSString *tempDir;
	NSDictionary<NSString *, COImageLoader *> *nestedBooks;
	
	NSString *filePath;
	NSString *displayPath;
	NSMutableArray *contentPathArray;
	NSMutableArray *emptyDisplayPaths;
	NSMutableDictionary<NSString *, NSNumber *> *coverPageCounts;
	NSMutableDictionary<NSString *, NSNumber *> *folderItemCounts;
	NSMutableSet<NSString *> *privateCovers;
	BOOL protectedContents;
	
	NSString *password;
	XADWrapper *archiveContainer;
	
	BOOL readSubFolder;
	NSOperation *previewOperation;
	COImageLoaderMode mode;
	COPDFImageRep *pdfRep;
}
+ (NSArray<NSString *> *)openableFileExtensions;
// Format lookups do not access the filesystem. Check for directories first.
+ (BOOL)isPhotoPath:(NSString *)path;
+ (BOOL)isBookPath:(NSString *)path;
+ (BOOL)isArchivePath:(NSString *)path;

- (id)initWithPath:(NSString *)path readSubFolder:(BOOL)boo controller:(id)ctr;
- (instancetype)initWithPath:(NSString *)path readSubFolder:(BOOL)recursive controller:(id)owner
			  folderContent:(COFolderContent)content;
- (instancetype)initWithSearchResults:(COSearchResults *)results orderedPaths:(NSArray<NSString *> *)paths;
@property (nonatomic, readonly) COSearchResults *searchResults;
- (NSString *)displayNameForItem:(NSString *)item;
- (instancetype)initForParentPreview:(NSString *)path operation:(NSOperation *)operation;
- (id)initWithPath:(NSString *)path displayPath:(NSString *)dispPath readSubFolder:(BOOL)boo controller:(id)ctr;

- (NSString*)filePath;
- (NSString*)displayPath;
- (NSString*)itemPathAtIndex:(int)index;
- (NSString *)openablePathAtIndex:(int)index;
- (NSString*)itemNameAtIndex:(int)index;
- (NSString *)sectionAtIndex:(int)index;
- (BOOL)canSortByDate;
+ (NSArray<NSString *> *)orderedPaths:(NSArray<NSString *> *)paths sort:(NSInteger)order descending:(BOOL)descending;

- (int)itemCount;
// Only a successful, empty listing has a display slot without a real item.
// Failed and cancelled loads have neither display slots nor real items.
@property (nonatomic, readonly) NSError *loadError;
@property (nonatomic, readonly) COImageLoadState loadState;
@property (nonatomic, readonly) int realItemCount;
@property (nonatomic, readonly) BOOL showsEmptyPlaceholder;
@property (nonatomic, readonly) COReadingFilter *readingFilter;
- (int)originalIndex:(int)index;
// A shelf always keeps each visible child folder in its own slot.
@property (nonatomic, readonly, copy) NSSet<NSString *> *listedFolders;
@property (nonatomic, readonly) BOOL readSubFolder;
@property (nonatomic, readonly) BOOL hasSubfolderContent;
// An empty directory still represents a listing, but has no selectable shelf.
@property (nonatomic, readonly) BOOL listsFolderItems;
@property (nonatomic, readonly) BOOL isBookShelf;
// Use usesImagePages for rendering and original-file identity.
@property (nonatomic, readonly) BOOL usesImagePages;
// Only archives and PDFs address saved pages by number in page order.
@property (nonatomic, readonly) BOOL usesDocumentPages;
// The following two distinguish existing history records and return paths.
@property (nonatomic, readonly) BOOL isPhotoSequence;
@property (nonatomic, readonly) BOOL isImageFolderBook;
@property (nonatomic, readonly) BOOL supportsSpreads;
- (BOOL)isCoverAtIndex:(int)index;
// Available after decoding a book cover. Zero means unknown or not a book.
- (int)coverPageCountAtIndex:(int)index;
- (NSNumber *)folderItemCountForItem:(NSString *)item;
- (int)coverPageCountForItem:(NSString *)item;
- (void)setCoverPageCount:(int)count forItem:(NSString *)item;
// Returns the accepted cover first, then one candidate per remaining slot.
- (NSArray<NSString *> *)validatedPreviewPathsAtPath:(NSString *)path versions:(NSArray<NSArray *> *)versions
							limit:(NSUInteger)limit operation:(NSOperation *)operation countItems:(BOOL)countItems;
- (BOOL)allowsPersistentPreviewForItem:(NSString *)item;
@property (nonatomic, readonly) NSArray *documentVersion;
@property (nonatomic, readonly) COImageRequests *requests;
// Worker entry point for the disk queue. The order may change during the read.
- (NSImage *)originalForItem:(NSString *)item coverPath:(NSString **)coverPath emptyBook:(BOOL *)emptyBook;
- (NSArray<NSImage *> *)folderSamplesAtPath:(NSString *)directory cover:(COImageSource *)cover pixelLimit:(NSInteger)limit
								 operation:(NSOperation *)operation progress:(void (^)(NSArray<NSImage *> *))progress;
// Each tile retains its reduced pixels and the identity of the file they came from.
- (NSArray<COImageSource *> *)folderTilesAtPath:(NSString *)directory cover:(COImageSource *)cover pixelLimit:(NSInteger)limit
									operation:(NSOperation *)operation resuming:(NSArray<COImageSource *> *)row query:(COSmartQuery *)query
									 progress:(void (^)(NSArray<COImageSource *> *))progress;
// Uses the captured item, never the mutable sort order or the reader's PDF cursor.
- (NSImage *)thumbnailForItem:(NSString *)item pixels:(NSSize)pixels originalSize:(NSSize *)originalSize
				   coverPath:(NSString **)coverPath;
- (NSImage *)thumbnailForSource:(COImageSource *)source pixels:(NSSize)pixels originalSize:(NSSize *)originalSize;

//NSImageを返す
- (id)itemAtIndex:(int)index;
// Exact navigation must distinguish a missing page from an error illustration.
- (NSImage *)itemAtIndex:(int)index allowPlaceholder:(BOOL)allowPlaceholder;
// The return value is always the original. The optional thumbnail shares its logical size.
- (NSImage *)itemAtIndex:(int)index allowPlaceholder:(BOOL)allowPlaceholder
	  thumbnailPixelSize:(NSSize)pixelSize thumbnail:(NSImage **)thumbnail;

//file名のsort済みarray
- (NSArray<NSString *> *)pathArray;

//pass付きか否か
- (BOOL)crypted;
- (NSString *)password;
- (void)setPassword:(NSString *)inStr;

//間違ってたらNO
- (BOOL)checkPassword;
- (BOOL)checkAndSetPassword:(NSString *)newPassword;

- (COImageLoaderMode)mode;

- (BOOL)hasMultipleFolders;
- (NSArray *)siblingBookPaths;
- (NSArray *)siblingBookPathsForOperation:(NSOperation *)operation;
- (NSArray *)siblingBookPathsOf:(NSString *)child operation:(NSOperation *)operation;
- (int)nextFolder:(int)now;
- (int)prevFolder:(int)now;

- (BOOL)isInTempDir;
- (void)setInTempDir:(BOOL)b;
@end
