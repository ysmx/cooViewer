/* ThumbnailMatrix */

#import <Cocoa/Cocoa.h>
@class COFolderPreview, COReadingPosition;

@interface COThumbnailCell : NSButtonCell
@property (nonatomic) unichar positionKey;
@property (nonatomic) BOOL hidesPositionKeys;
@property (nonatomic, retain) COFolderPreview *folderPreview;
@property (nonatomic) int coverPageCount;
@property (nonatomic) BOOL paired;
@property (nonatomic, retain) COReadingPosition *position;
@property (nonatomic, retain) COReadingPosition *pairedPosition;
@property (nonatomic, copy) NSString *sectionName;
@property (nonatomic, readonly) BOOL hasPage;
@end

@interface ThumbnailMatrix : NSMatrix
{
	NSAttributedString *attrString;
	NSPoint lastPoint;
	NSPoint mouseDownPoint;
	
	NSRect lastRect;
	
	NSMutableArray *bmarray;
}
// One-based. Zero leaves the ordinary page grid unchanged.
@property (nonatomic) int selectedShelfPage;
@property (nonatomic, readonly) COReadingPosition *pressedPosition;
@property (nonatomic) BOOL readFromLeft;
- (void)invalidateSectionNamesInRow:(NSInteger)row;
- (void)setBookmarkIconAtRow:(int)row column:(int)column left:(BOOL)b;
- (void)removeBookmarkIconAtRow:(int)row column:(int)column;
- (void)resetGridOverlays;
@end
