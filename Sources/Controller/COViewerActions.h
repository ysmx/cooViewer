#import <Cocoa/Cocoa.h>
#import "COReadingNavigation.h"
#import "COReadingPosition.h"

@class COFolderPreview, COPositionKeyboard, ThumbnailController, COFolderThumbnailLayout;

static const NSSize COPageBarPreviewSize = {200, 200};

// Stored action numbers are part of the user's key and mouse preferences.
enum {
	COViewerForwardOnePage = 2,
	COViewerBackOnePage = 3,
	COViewerNextBookmark = 6,
	COViewerPreviousBookmark = 7,
	COViewerResume = 48,
	COViewerRememberPosition = 53,
	COViewerSwitchback = 54,
	COViewerOpenSelectedItem = 57,
	COViewerParentFolder = 58,
	COMouseOpenSelectedItem = 69,
	COViewerShowFolderItems = 71, // Menu only. No new key or mouse binding.
};

static inline BOOL COIsBookNavigation(NSInteger action)
{
	return action == COViewerNextFolder || action == COViewerPreviousFolder ||
		(action >= COViewerFirstFolder && action <= COViewerParentFolder) || action == COViewerShowFolderItems;
}

// One input target. The controller binds it to the current surface, sequence
// and grid generation. Retaining it never retargets an action after a change.
@protocol COViewerActions <NSObject>
@property (nonatomic, readonly, getter=isCurrent) BOOL current;
@property (nonatomic, readonly) COInputSurface surface;
@property (nonatomic, readonly) id<COReadingContext> context;
- (COViewerCommand *)commandForAction:(int)action;
- (BOOL)performAction:(int)action repeating:(BOOL)repeating;
- (BOOL)performAction:(int)action binding:(NSDictionary *)binding slideshow:(BOOL)slideshow repeating:(BOOL)repeating;

- (void)performMouseAction:(int)mouse binding:(NSDictionary *)binding forward:(BOOL)forward primaryClick:(BOOL)primary
				  position:(COReadingPosition *)position;
- (void)selectReadingMode:(int)mode;
- (void)selectSort:(NSInteger)tag;
- (void)selectBookmarkItem:(NSMenuItem *)item;
- (void)selectSiblingItem:(NSMenuItem *)item;
- (void)resetSettings;
@end

// A hit on the canvas and a hit in a grid have different owners, even
// when both show the same sequence. Only the owner can authorize the hit.
@protocol COReaderActions <COViewerActions>
- (void)performContextAction:(int)action position:(COReadingPosition *)position slideshow:(BOOL)slideshow;
- (void)cancelOrClose;
- (void)jumpToFraction:(float)fraction;
- (BOOL)openReaderPosition:(COReadingPosition *)position;
@end

@protocol COGridActions <COViewerActions>
- (COReadingStep)stepFromRange:(NSRange)range count:(int)count forward:(BOOL)forward;
- (void)crossBoundary:(COReadingStep)step;
- (BOOL)readPosition:(COReadingPosition *)position;
- (BOOL)openPosition:(COReadingPosition *)position;
- (void)revealPosition:(COReadingPosition *)position;
- (void)toggleSpreadAtPosition:(COReadingPosition *)position;
@end

@protocol COOriginalActions <NSObject>
@property (nonatomic, readonly) id<COReadingContext> context;
- (void)moveOriginalForward:(BOOL)forward;
@end

// The grid may render its own context and request input for this panel.
// Reader state and its page-number operations are intentionally absent.
@protocol COThumbnailHost <NSObject>
- (BOOL)hasCustomCommandKey:(NSString *)key;
- (IBAction)showReadingFilter:(id)sender;
- (IBAction)clearReadingFilter:(id)sender;
@property (nonatomic, readonly) NSString *readingFilterQuery;
@property (nonatomic, readonly) id<COReadingContext> displayContext;
@property (nonatomic, readonly) COPositionKeyboard *positionKeyboard;
@property (nonatomic, readonly) NSString *parentBookName;
- (NSString *)displayNameForBookAtPath:(NSString *)path;
- (id<COGridActions>)actionsForGrid:(ThumbnailController *)grid;
- (void)thumbnailControllerWillBrowse:(ThumbnailController *)grid;
- (void)thumbnailControllerDidClose:(ThumbnailController *)grid;
- (BOOL)awaitingFolderItems;
- (BOOL)isOpeningBook;
- (BOOL)isReadingThumbnailItem:(NSString *)item;
- (COFolderThumbnailLayout *)folderThumbnailLayout;
- (BOOL)canPairThumbnailSize:(NSSize)size page:(int)page withPrevious:(BOOL)previous;
- (NSMenu *)openSameFolderMenuItem;
- (void)cancelFolderPreviewsInView:(NSView *)view;
- (COFolderPreview *)folderPreviewAtIndex:(int)index inView:(NSView *)view cover:(COImageSource *)cover;
- (BOOL)acceptKeyEvent:(NSEvent *)event surface:(COInputSurface)surface;
- (void)endKeyPress:(NSEvent *)event;
- (void)endKeyRepeats;
- (void)refreshShortcutGuide;
@end
