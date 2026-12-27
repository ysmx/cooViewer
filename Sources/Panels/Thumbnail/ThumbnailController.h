/* ThumbnailController */

#import <Cocoa/Cocoa.h>
#import "COImageLoader.h"
#import "COViewerActions.h"
#import "ThumbnailMatrix.h"
#import "COPopUpTextField.h"

// Forward-declared, not #import-ed: ThumbnailPanel.h #imports this header
// (for its own typed target ivar), so importing it back here would race
// the #import include guards. All of -panel's use sites only call
// inherited NSPanel/NSWindow methods, so the forward declaration alone is
// enough - no separate #import is needed in ThumbnailController.m either.
@class ThumbnailPanel;
@class ShortcutContext;
@class COThumbnailItem, COThumbnailPage;

typedef NS_ENUM(NSInteger, COGridFill) { COGridIdle, COGridPages, COGridBookmarks };
typedef NS_ENUM(NSInteger, COGridMove) { COGridStay, COGridForward, COGridBackward };

@class COFolderThumbnailBatch;
@interface ThumbnailController : NSObject <NSMenuItemValidation, COThumbnailCellActions>
{
	BOOL bookmarkMode;
	int deferredAction;
	int nowBookmarkPage;
		
	COImageLoader *imageLoader;
	
	
	COGridFill fillState;
	COGridMove pendingMove;
	int gridStart;
	int cellCount;
	BOOL hasDisplayedGrid;
	BOOL bookNameNeedsUpdate;
	NSMutableArray<COThumbnailItem *> *pendingItems;
	COReadingPosition *gridPosition;
	COFolderThumbnailBatch *incomingBatch;
	int bookmarkGridCount;
	NSDictionary<NSNumber *, COThumbnailCell *> *positionCells;
	
	IBOutlet id<COThumbnailHost> controller;
    IBOutlet ThumbnailMatrix *matrix;
    IBOutlet ThumbnailPanel *panel;

	NSArray<NSString *> *pathArray;
	int now;
    IBOutlet NSPopUpButton *sortPopUpButton;
	NSButton *sortDescendingButton;
    IBOutlet NSTextField *stateTextField;
    IBOutlet COPopUpTextField *nameTextField;
	IBOutlet NSButton *nextButton;
    IBOutlet NSButton *onlyBookmarkButton;
    IBOutlet NSButton *comicModeButton;
    IBOutlet NSMenu *contextMenu;
	
	NSArray *keyArray;
	
	NSMutableArray<COThumbnailPage *> *thumImageArray;
	NSOperationQueue *thumbnailQueue, *barQueue;
	NSOperation *gridRead;
	COReadingPosition *barPosition;
	COThumbnailPage *barPage;
	NSUInteger gridGeneration;
	NSDictionary<NSString *, COThumbnailPage *> *preparedPages;
	NSDictionary<NSString *, COThumbnailPage *> *incomingPages;
	int maxCacheCount;
	
	float wheelSensitivity;
	NSTimer *wheelTimer;
}
-(void)setmaxCacheCount:(int)size;
-(void)setImageLoader:(COImageLoader*)loader;

-(id)loadImage:(int)index;
- (NSImage *)barImageAtPosition:(COReadingPosition *)position inView:(NSView *)view;
- (void)cancelBarPreview;



@property (nonatomic, readonly) BOOL bookmarksOnly;
-(void)showBookmarkThumbnail;
- (void)setBookmarkImageCellsAroundPage:(int)page;



- (BOOL)isVisible;
@property (nonatomic, readonly) BOOL browsing;
@property (nonatomic, readonly) NSUInteger gridGeneration;
- (NSWindow *)thumbnailWindow;
- (void)panelDidClose;
- (void)endKeyPress:(NSEvent *)event;
- (void)endKeyRepeats;

- (void)applyRows:(int)rows columns:(int)columns;

-(void)showThumbnail:(int)nowPage;
- (void)prepareFolderGrid;
- (void)displayExplorationAtPage:(int)page prepared:(COBookPresentation *)prepared;
- (BOOL)awaitingFolderItems;
- (BOOL)deferMoveUntilListed:(void (^)(ThumbnailController *grid))move;
// Pressing the same nonzero action again runs it once more. Any other move replaces it.
- (BOOL)deferAction:(int)action untilListed:(void (^)(ThumbnailController *grid))move;
- (void)refreshGridAtPage:(int)page;
- (NSOperation *)prepareGridFor:(COReadingSequence *)sequence presentation:(COBookPresentation *)presentation
					  bookmarks:(NSArray<NSDictionary *> *)targets fromEnd:(BOOL)back
						 layout:(COFolderThumbnailLayout *)layout canPair:(BOOL (^)(NSSize, int, BOOL))canPair;
- (void)showThumbnail:(int)page prepared:(COBookPresentation *)presentation;
- (void)cancelDeferredMove;
-(void)setImageCells:(BOOL)back;

-(void)setThumbnailControlsVisible:(BOOL)visible;

-(void)clearCell;
- (void)imageSelected:(id)sender;
- (void)appleRemoteAction:(NSString *)characters repeating:(BOOL)repeating;
-(void)action:(NSEvent*)event;
-(void)wheelAction:(NSEvent*)event;
-(void)wheelSetting:(float)set;

-(void)setPageKey:(NSArray*)array;
- (void)refreshReadingSettings;
- (void)didChangePairingInRange:(NSRange)pages;
- (int)gridPage;
- (COReadingPosition *)selectedOpenPosition;
- (BOOL)canMoveBetweenSections;
- (BOOL)awaitingGridRange;
- (BOOL)canPerformGridAction:(NSInteger)action;
- (void)performGridAction:(NSInteger)action repeating:(BOOL)repeating;
- (void)refreshPositionKeys;
- (void)populateShortcutPositions:(ShortcutContext *)context;
-(IBAction)sort:(id)sender;
-(IBAction)next:(id)sender;
-(IBAction)prev:(id)sender;


-(IBAction)onlyBookmark:(id)sender;
-(IBAction)comicMode:(id)sender;

-(IBAction)contextAction:(id)sender;
@end
