/* ThumbnailMatrix */

#import <Cocoa/Cocoa.h>
@class COFolderPreview, COReadingPosition, COThumbnailCell;

typedef NS_ENUM(NSInteger, COThumbnailMenuAction) {
	COThumbnailReveal = 2,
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
@property (nonatomic) BOOL current, reading;
@property (nonatomic) BOOL firstBookmarked, secondBookmarked;
@property (nonatomic, readonly) int bookmarkPage;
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
- (void)resetGridOverlays;
- (COReadingPosition *)positionForContextItem:(NSMenuItem *)item;
- (COThumbnailCell *)cellForContextItem:(NSMenuItem *)item;
@end
