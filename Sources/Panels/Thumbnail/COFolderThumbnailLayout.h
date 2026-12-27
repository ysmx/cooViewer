#import <Foundation/Foundation.h>

@class COReadingSequence;

// Indices always refer to the listing. The partner can be on either side
// of other items, and can precede the first image after a sort.
@interface COThumbnailSlot : NSObject
@property (nonatomic, readonly) int first, last;
- (BOOL)containsIndex:(int)index;
@end

@interface COFolderThumbnailBatch : NSObject
@property (nonatomic, readonly) NSArray<COThumbnailSlot *> *slots;
@property (nonatomic, readonly) int ordinal, selectedIndex;
@property (nonatomic, readonly) BOOL hasNext;
@property (nonatomic, readonly) NSString *status;
@end

// Resolving saved image order can require file dates and alias lookups.
// Only the thumbnail worker invokes this block.
typedef NSArray<NSString *> *(^COThumbnailImageOrder)(NSArray<NSString *> **marks);

// Immutable inputs. A serial thumbnail worker discovers the pairs needed
// by a viewport and reuses them for paging, resizing and filtering.
@interface COFolderThumbnailLayout : NSObject
@property (nonatomic, readonly) BOOL readsSpreads, followsReader, canEditPairs;
@property (nonatomic, readonly) COReadingSequence *listing;
- (BOOL)matchesDocumentLayout:(COFolderThumbnailLayout *)other;
- (instancetype)initWithDocument:(COReadingSequence *)sequence readMode:(int)mode marks:(NSArray *)marks threshold:(int)limit;
- (instancetype)initWithListing:(COReadingSequence *)listing reader:(COReadingSequence *)images
		readMode:(int)mode marks:(NSArray *)marks threshold:(int)limit;
- (instancetype)initWithListing:(COReadingSequence *)listing readMode:(int)mode threshold:(int)limit
		imageOrder:(COThumbnailImageOrder)order;
- (int)imageIndexForItem:(int)index;
- (BOOL)canPairItem:(int)index withPrevious:(BOOL)previous;
// A negative ordinal requests the grid containing the selection.
// INT_MAX selects the last grid. A nil bookmark list means all items.
- (COFolderThumbnailBatch *)batchWithCapacity:(int)capacity ordinal:(int)ordinal
		selected:(int)selected bookmarks:(NSArray *)bookmarks owner:(NSOperation *)owner;
@end
