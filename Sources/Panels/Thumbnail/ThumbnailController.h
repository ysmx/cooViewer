/* ThumbnailController */

#import <Cocoa/Cocoa.h>
#import "COImageLoader.h"
#import "Controller.h"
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

@interface ThumbnailController : NSObject <NSMenuItemValidation, COThumbnailCellActions>
{
	BOOL bookmarkMode;
	int nowBookmarkPage;
		
	COImageLoader *imageLoader;
	
	
	COGridFill fillState;
	COGridMove pendingMove;
	int gridStart;
	NSMutableArray<NSNumber *> *spreadStarts;
	int gridsToSkip;
	int cellCount;
	BOOL hasDisplayedGrid;
	BOOL bookNameNeedsUpdate;
	NSMutableArray<COThumbnailItem *> *pendingItems;
	COReadingPosition *gridPosition;
	BOOL gridEndsAtAnchor;
	int bookmarkGridCount;
	NSDictionary<NSNumber *, COThumbnailCell *> *positionCells;
	NSInteger firstSlot, currentSlot;
	
    IBOutlet Controller *controller;
    IBOutlet ThumbnailMatrix *matrix;
    IBOutlet ThumbnailPanel *panel;

	NSMutableArray *pathArray;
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
- (NSImage *)barImageAtIndex:(int)index inView:(NSView *)view;
- (void)cancelBarPreview;



@property (nonatomic, readonly) BOOL bookmarksOnly;
-(void)showBookmarkThumbnail;
- (void)setBookmarkImageCellsAroundPage:(int)page;
-(void)setBookmarkImageCellWithInfo:(id)infoDic;



-(BOOL)isVisible;
- (NSWindow *)thumbnailWindow;
- (void)panelDidClose;
- (void)endKeyPress:(NSEvent *)event;
- (void)endKeyRepeats;

- (void)applyRows:(int)rows columns:(int)columns;

-(void)showThumbnail:(int)nowPage;
- (void)prepareFolderGrid;
- (void)displayFolderGrid;
- (BOOL)awaitingFolderItems;
- (BOOL)deferMoveUntilListed:(void (^)(ThumbnailController *grid))move;
- (void)refreshGridAtPage:(int)page;
- (NSOperation *)prepareGridFor:(COReadingSequence *)sequence presentation:(COBookPresentation *)presentation
					  bookmarks:(NSArray<NSDictionary *> *)targets fromEnd:(BOOL)back canPair:(BOOL (^)(NSSize, int, BOOL))canPair;
- (void)showThumbnail:(int)page prepared:(NSDictionary<NSString *, COThumbnailPage *> *)pages;
- (void)cancelDeferredMove;
-(void)setImageCells:(BOOL)back;
-(void)setImageCellWithInfo:(NSDictionary *)info;

-(void)setImageToCellAtRow:(int)row column:(int)col back:(BOOL)back;
-(void)setThumbnailControlsVisible:(BOOL)visible;

-(void)clearCell;
- (void)imageSelected:(id)sender;
-(void)appleRemoteAction:(NSString*)characters;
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
- (NSUndoManager *)bookmarkUndoManager;
- (void)refreshBookmarkIndicators;
-(IBAction)sort:(id)sender;
-(IBAction)next:(id)sender;
-(IBAction)prev:(id)sender;


-(IBAction)onlyBookmark:(id)sender;
-(IBAction)comicMode:(id)sender;

-(IBAction)contextAction:(id)sender;
@end
