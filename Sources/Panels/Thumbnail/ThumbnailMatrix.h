/* ThumbnailMatrix */

#import <Cocoa/Cocoa.h>
@class COFolderPreview, COReadingPosition, COThumbnailCell;

// The template uses 1, 2 and 11. The bookmark action is fixed when the menu opens.
typedef NS_ENUM(NSInteger, COThumbnailMenuAction) {
	COThumbnailAddBookmark = 1,
	COThumbnailReveal = 2,
	COThumbnailRemoveBookmark = 3,
	COThumbnailToggleSpread = 11
};

@protocol COThumbnailCellActions <NSObject>
- (BOOL)canSelectCell:(COThumbnailCell *)cell;
- (BOOL)openCell:(COThumbnailCell *)cell;
@end

@interface COThumbnailCell : NSButtonCell
@property (nonatomic) unichar positionKey;
@property (nonatomic, retain) COFolderPreview *folderPreview;
@property (nonatomic) int coverPageCount;
@property (nonatomic, retain) NSImage *pairedImage;
@property (nonatomic) BOOL readFromLeft;
@property (nonatomic, readonly) BOOL paired;
@property (nonatomic, retain) COReadingPosition *position;
@property (nonatomic, retain) COReadingPosition *pairedPosition;
@property (nonatomic, readonly) BOOL hasPage;
@property (nonatomic) BOOL current;
@property (nonatomic) BOOL firstBookmarked, secondBookmarked;
@property (nonatomic, readonly) int bookmarkPage;
- (BOOL)isBookmarkedPosition:(COReadingPosition *)position;
@end

@interface ThumbnailMatrix : NSMatrix
{
	NSAttributedString *attrString;
	NSPoint lastPoint;
	
	NSRect lastRect;
	
	NSMutableArray *bmarray;
}
// One-based. Zero leaves the ordinary page grid unchanged.
@property (nonatomic) int selectedShelfPage;
@property (nonatomic, readonly) COReadingPosition *pressedPosition;
- (void)setBookmarkIconAtRow:(int)row column:(int)column left:(BOOL)b;
- (void)removeBookmarkIconAtRow:(int)row column:(int)column;
- (void)resetGridOverlays;
- (COReadingPosition *)positionForContextItem:(NSMenuItem *)item;
- (COThumbnailCell *)cellForContextItem:(NSMenuItem *)item;
@end
