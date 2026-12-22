#import <Cocoa/Cocoa.h>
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

- (id)initWithPath:(NSString *)path readSubFolder:(BOOL)boo controller:(id)ctr;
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
- (void)applyInitialSort:(NSInteger)mode descending:(BOOL)descending;

- (int)itemCount;
// Empty books have a displayable placeholder, but no page to bookmark.
@property (nonatomic, readonly) BOOL showsEmptyPlaceholder;
// Child folders listed as pages when nested folders are not read; earlier versions numbered pages without them.
@property (nonatomic, readonly, copy) NSSet<NSString *> *listedFolders;
@property (nonatomic, readonly) BOOL readSubFolder;
// A child appears either as a mosaic or as its individual contents.
@property (nonatomic, readonly) BOOL hasSubfolderContent;
@property (nonatomic, readonly) BOOL isBookShelf;
- (BOOL)isCoverAtIndex:(int)index;
// Available after decoding a book cover. Zero means unknown or not a book.
- (int)coverPageCountAtIndex:(int)index;
// Path snapshots let previews finish independently of a sort or a change of book.
- (NSImage *)previewCoverAtPath:(NSString *)path;
- (NSArray<NSImage *> *)folderSamplesAtPath:(NSString *)directory pixelLimit:(NSInteger)limit
								 cancelled:(BOOL (^)(void))cancelled;
- (NSImage *)previewAtIndex:(int)index pixelLimit:(NSInteger)limit;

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
- (int)nextFolder:(int)now;
- (int)prevFolder:(int)now;

- (BOOL)isInTempDir;
- (void)setInTempDir:(BOOL)b;
/*
- (NSStringEncoding)nameEncoding;
- (void)setNameEncoding:(NSStringEncoding)enc;
*/
@end
