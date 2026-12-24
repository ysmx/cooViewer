#import <Cocoa/Cocoa.h>
#import "COImageRequests.h"
#import "COPDFImage.h"
#import "COPDFImageRep.h"

// Value 1 ("hetimazip") is reserved/disabled; nothing in this class ever sets it.
typedef NS_ENUM(NSInteger, COImageLoaderMode) {
	COImageLoaderModeError = -1,
	COImageLoaderModeDirectory = 0,
	COImageLoaderModeArchive = 2,
	COImageLoaderModeSavedSearch = 3,
	COImageLoaderModePDF = 4,
};

@interface COImageLoader : NSObject {
	BOOL inTempDir;
	BOOL rightPassward;
	
	NSMutableArray *thumbnailArray;
	
	id controller;
	
	NSString *tempDir;
	NSMutableArray *inArchiveArray;
	
	NSString *filePath;
	NSString *displayPath;
	NSMutableArray *contentPathArray;
	NSMutableArray *rawContentPathArray;
	NSMutableDictionary *contentPathDic;
	NSMutableDictionary<NSString *, NSNumber *> *coverPageCounts;
	NSMutableDictionary<NSString *, NSNumber *> *folderItemCounts;
	NSMutableSet<NSString *> *privateCovers;
	BOOL protectedContents;
	
	//NSStringEncoding	nameEncoding;
	NSString *password;
	id archiveContainer;
	NSArray *filterArray;
	
	BOOL readSubFolder;
	NSOperation *previewOperation;
	COImageLoaderMode mode;
	
	
	COPDFImageRep	*pdfRep;

}
+(NSArray *)fileTypes;
+(NSArray *)archiveTypes;
+ (BOOL)isPhotoPath:(NSString *)path;

- (id)initWithPath:(NSString *)path readSubFolder:(BOOL)boo controller:(id)ctr;
- (instancetype)initForPhotosInDirectory:(NSString *)path readSubFolder:(BOOL)recursive controller:(id)controller;
- (instancetype)initForParentPreview:(NSString *)path operation:(NSOperation *)operation;
- (id)initWithPath:(NSString *)path displayPath:(NSString *)dispPath readSubFolder:(BOOL)boo controller:(id)ctr;
//- (id)initWithPath:(NSString *)path readSubFolder:(BOOL)boo;
//- (id)initWithPath:(NSString *)path displayPath:(NSString *)dispPath readSubFolder:(BOOL)boo;

- (NSString*)filePath;
- (NSString*)displayPath;
- (NSString*)itemPathAtIndex:(int)index;
- (NSString *)openablePathAtIndex:(int)index;
- (NSString*)itemNameAtIndex:(int)index;
- (NSString *)sectionAtIndex:(int)index;
- (BOOL)canSortByDate;
+ (NSArray<NSString *> *)orderedPaths:(NSArray<NSString *> *)paths sort:(NSInteger)order descending:(BOOL)descending;
- (void)applyInitialSort:(NSInteger)mode descending:(BOOL)descending;

- (int)itemCount;
// Empty books have a displayable placeholder, but no page to bookmark.
@property (nonatomic, readonly) BOOL showsEmptyPlaceholder;
// A shelf always keeps each visible child folder in its own slot.
@property (nonatomic, readonly, copy) NSSet<NSString *> *listedFolders;
@property (nonatomic, readonly) BOOL readSubFolder;
// Only a photo sequence can include images below this folder.
@property (nonatomic, readonly) BOOL hasSubfolderContent;
@property (nonatomic, readonly) BOOL isBookShelf;
@property (nonatomic, readonly) BOOL isPhotoSequence;
@property (nonatomic, readonly) BOOL supportsSpreads;
- (BOOL)isCoverAtIndex:(int)index;
// Available after decoding a book cover. Zero means unknown or not a book.
- (int)coverPageCountAtIndex:(int)index;
- (NSNumber *)folderItemCountForItem:(NSString *)item;
- (int)coverPageCountForItem:(NSString *)item;
- (void)setCoverPageCount:(int)count forItem:(NSString *)item;
- (NSString *)firstPreviewCandidateAtPath:(NSString *)path operation:(NSOperation *)operation;
- (NSArray<NSString *> *)previewCandidatesAtPath:(NSString *)path limit:(NSUInteger)limit operation:(NSOperation *)operation countItems:(BOOL)countItems;
- (BOOL)allowsPersistentPreviewForItem:(NSString *)item;
@property (nonatomic, readonly) NSArray *documentVersion;
@property (nonatomic, readonly) COImageRequests *requests;
// Worker entry point for the disk queue. The order may change during the read.
- (NSImage *)originalForItem:(NSString *)item coverPath:(NSString **)coverPath;
- (NSArray<NSImage *> *)folderSamplesAtPath:(NSString *)directory cover:(COImageSource *)cover pixelLimit:(NSInteger)limit
								 operation:(NSOperation *)operation progress:(void (^)(NSArray<NSImage *> *))progress;
// Each tile retains its reduced pixels and the identity of the file they came from.
- (NSArray<COImageSource *> *)folderTilesAtPath:(NSString *)directory cover:(COImageSource *)cover pixelLimit:(NSInteger)limit
									operation:(NSOperation *)operation resuming:(NSArray<COImageSource *> *)row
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
- (NSMutableArray*)pathArray;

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
- (int)nextFolder:(int)now;
- (int)prevFolder:(int)now;

- (BOOL)isInTempDir;
- (void)setInTempDir:(BOOL)b;
/*
- (NSStringEncoding)nameEncoding;
- (void)setNameEncoding:(NSStringEncoding)enc;
*/
@end
