/* Controller */

#import <Cocoa/Cocoa.h>
#import "NSString_Compare.h"

#import "COImageLoader.h"
#import "COReadingPosition.h"
#import "COReaderLoad.h"

#import "AppleRemote.h"
#import "MultiClickRemoteBehavior.h"

// Forward-declared (not #import-ed) to avoid the circular #import these
// headers each have back to Controller.h: ThumbnailController.h/
// BookmarkController.h/PreferenceController.h all #import "Controller.h"
// themselves, and whichever of the two headers a given translation unit
// includes first "wins" the include-guard race, leaving the other's class
// undeclared at the point Controller's ivars need it. See Controller.m/
// Controller_input.m for the real #import of these headers.
@class RemoteControl;
@class MultiClickRemoteBehavior;
@class FullImagePanel;
@class FullImageView;
@class CustomImageView;
@class CustomWindow;
@class ThumbnailController;
@class BookmarkController;
@class PreferenceController;
@class ImageBufferCache;
@class COFolderPreview;
@class COParentListing;
@class COPositionKeyboard;

// Stored action numbers are part of the user's key and mouse preferences.
enum {
	COViewerNextFolder = 8,
	COViewerPreviousFolder = 9,
	COViewerRememberPosition = 53,
	COViewerSwitchback = 54,
	COViewerFirstFolder = 55,
	COViewerLastFolder = 56,
	COViewerOpenSelectedItem = 57,
	COViewerParentFolder = 58,
	COMouseRememberPosition = 65,
	COMouseSwitchback = 66,
	COMouseFirstFolder = 67,
	COMouseLastFolder = 68,
	COMouseOpenSelectedItem = 69,
	COMouseParentFolder = 70,
};

static inline BOOL COIsBookNavigation(NSInteger action)
{
	return action == COViewerNextFolder || action == COViewerPreviousFolder ||
		(action >= COViewerFirstFolder && action <= COViewerParentFolder);
}

typedef NS_ENUM(NSInteger, COInputSurface) {
	COInputReader, COInputThumbnails, COInputOriginal
};

// Stored as LoopCheck in the order of the preferences menu.
typedef NS_ENUM(int, COLoopMode) {
	COLoopWithinBook = 0,
	COLoopSiblingFirstPage = 1,
	COLoopContinueReading = 2,
	COLoopStop = 3,
};

typedef NS_ENUM(int, COSiblingStart) {
	COSiblingFirstPage, COSiblingResume, COSiblingLastPage
};

// Slots are numbered outwards from the selection, alternating left and right.
typedef int COShelfSlot;
enum {
	COShelfCenter = 0,
	COShelfLeft,
	COShelfRight,
	COShelfFarLeft,
	COShelfFarRight,
	COMaxShelfColumns,
};

static inline int COShelfOffsetForSlot(COShelfSlot slot)
{
	return slot % 2 ? -(slot + 1) / 2 : slot / 2;
}

static inline COShelfSlot COShelfSlotForOffset(int offset)
{
	return offset < 0 ? -2 * offset - 1 : 2 * offset;
}

static const NSSize COPageBarPreviewSize = {200, 200};

@interface Controller : NSObject
{
	RemoteControl *remoteControl;
	MultiClickRemoteBehavior* remoteControlBehavior;
	NSTimer *remoteRepeatTimer;
	
	NSMutableDictionary *currentBookSetting; // Per-book overrides changed since the last save.
	//NSMutableArray *recentItems;
	//NSMutableDictionary *bookSettings;
	
	
	int sortMode;
	int preShuffleSortMode;  // sort mode to restore when shuffle is deactivated
	BOOL sortDescending;
	int cacheSize;
	ImageBufferCache *cacheArray;
	int screenCache;
	ImageBufferCache *screenCacheArray;
	
	//NSWindow *accWindow;
	IBOutlet NSProgressIndicator *progressIndicator;
	int rotateMode;
	IBOutlet NSMenuItem *openRecentMenuItem;
	
	BOOL alwaysRememberLastPage;
	
	
	int goToLastPageMode;
	int openLinkMode;
	int openRecentLimit;
	int changeCurrentFolderMode;
	
	COImageLoader *imageLoader;
	
	IBOutlet PreferenceController *prefController;
	
	int bufferingMode;
	
	
	int interpolation;
	
	NSMutableArray *marksArray;
	BOOL rememberBookSettings;
	
	
	BOOL pageBar;
	
	NSDictionary *lastInput;
	
	NSMutableArray *keyArray;
	NSMutableArray *keyArrayMode2;
	NSMutableArray *keyArrayMode3;
	NSMutableArray *mouseArray;
	NSMutableArray *mouseArrayMode2;
	NSMutableArray *mouseArrayMode3;
	
	int readMode;
	
	
	
	
	IBOutlet ThumbnailController *thumController;
	
	float wheelSensitivity;

	
	int singleSetting;
	
	NSTimer *wheelTimer;
	IBOutlet BookmarkController *bookmarkController;
	BOOL readSubFolder;

	COLoopMode loopCheck;

	IBOutlet FullImagePanel *fullImagePanel;
	IBOutlet FullImageView *fullImageView;
	int originalPageIndex;
	NSBlockOperation *originalCoverLoad;
	COReadingSequence *readingSequence;
	COReadingPosition *pointerPosition; // Captured before a mouse action enters a menu tracking loop.


	IBOutlet NSMenuItem *openSameFolderMenuItem;


	IBOutlet NSPanel *passPanel;
    IBOutlet NSTextField *passTextField;

    //IBOutlet id pageTextField;

    IBOutlet CustomImageView *imageView;
    IBOutlet CustomWindow *window;

	int maxEnlargement;

    IBOutlet NSMenu *bookmarkMenuItem;
	
	
	NSUserDefaults *defaults;
	NSTimer *dontSleepTimer;
	//BOOL loopSwitch;
	BOOL numberSwitch;
	BOOL fitMode;
	
	
	NSTimer *timer;
	
	
	NSTimeInterval slideshowIntervalOverride;
	int nowPage;
	int preservedCoverPage; // Positive saved index while browsing a sibling at its cover.
	NSRange switchbackRange; // Zero-based first page and visible count. Zero length means unset.
	NSDictionary *switchbackBook; // The book, archive parents and page items that switchbackRange refers to.
	NSRange switchbackReturnRange; // Where B leads from the remembered position. Zero length means unset.
	NSDictionary *switchbackReturnBook;
	
	
	//NSRect fullscreenRect;
	//NSRect leftRect;
	//NSRect rightRect;
	NSDictionary *currentBookReference;
	NSString *currentBookPath;
	NSString *currentBookName;
	
	
	NSMutableArray *completeMutableArray;
	NSMutableArray *imageMutableArray;
	//id imageMutableArray;
	
	NSMutableArray *bookmarkArray;

	
	
	NSOperationQueue *lookaheadQueue;
	COReaderLoad *readerLoad;
	int displayedEnd;
	
	NSImage *composedImage;
	BOOL useComposedImage;
	
	NSImage *firstImage,*secondImage;
	
	int fitScreenMode;
	
	int prevPageMode;
	int canScrollMode;
	
	NSDate *lastSameFolderMenuUpdate;
	NSOperation *siblingScan;
	NSInteger pendingSiblingAction;
	COSiblingStart pendingSiblingStart;
	BOOL pendingSiblingScroll, pendingShelfBoundary;
	BOOL pendingViewerActivation;
	BOOL restoreFullscreenDeactivateState;
	unsigned long openPageLoadSequence;
	BOOL openPageLoadPending;
	COReadingPosition *openingFromPosition;
	NSMutableDictionary<NSNumber *, id> *keyPresses;
	NSMutableArray *archiveNavigationStack;
	
}
- (void)awakeFromNib;

- (void)setupRemoteControl;

- (IBAction)openTheLastPage:(id)sender;
- (BOOL)application:(NSApplication *)theApplication openFile:(NSString *)filename;
- (IBAction)open:(id)sender;
- (void)openFromSameDir:(id)sender;
- (void)openFromSameDir:(id)sender start:(COSiblingStart)start scrollToEnd:(BOOL)scrollToEnd step:(NSInteger)step;
- (void)openFromOpenRecent:(id)sender;
// A nil page follows the resume preference. @0 explicitly requests the first page.
- (void)openBookAtPath:(NSString *)path page:(NSNumber *)page last:(BOOL)last;
- (void)openBookmarkAtPath:(NSString *)path page:(int)page;
- (void)openDirectoryAtPath:(NSString *)path bookmark:(NSDictionary *)bookmark settings:(NSDictionary *)settings;
- (NSDictionary *)shelfItemAtIndex:(int)index;
- (void)remapShelfPositions;
- (void)renewReadingSequence;
@property (nonatomic, readonly) COReadingSequence *readingSequence;
- (COReadingPosition *)positionAtIndex:(int)index;
- (COReadingPosition *)displayedPositionAtIndex:(int)index;
- (BOOL)openPosition:(COReadingPosition *)position restorePage:(int)page;

- (BOOL)isCurrentOpenPageLoadSequence:(NSNumber *)sequenceNumber;
- (void)cancelPendingNavigation;

- (void)askInArchivePassword:(COImageLoader*)loader;
- (IBAction)sheetCancel:(id)sender;
- (IBAction)sheetOk:(id)sender;


- (NSImage*)loadThumbnailImage:(int)index;
- (void)cancelBarPreview;
- (void)scheduleLookaheadComposing:(BOOL)compose;
- (void)lookahead;
- (void)collectReadyPages;
- (void)lookaheadAndCompose;


- (BOOL)isSmallImage:(NSImage *)image page:(int)page;
- (BOOL)isSmallImageOfSize:(NSSize)originalSize page:(int)page;
- (NSImage *)returnComposeImage:(NSImage *)image1 and:(NSImage *)image2;
- (void)composeImage;


- (void)clearDisplayedPages;
- (void)imageDisplay;
- (void)rememberCurrentPosition;
- (void)performSwitchback;
- (void)clearSwitchback;
- (void)forgetSwitchbackPositionsInCurrentBook;


- (IBAction)preferences:(id)sender;
- (void)setPreferences;
- (void)applyBookmarkEdits:(NSDictionary *)edited original:(NSDictionary *)original;

- (BOOL)validateMenuItem:(NSMenuItem *)anItem;
- (void)setBookmarkMenu;
- (void)setSameFolderMenu;
- (void)setSameFolderMenu:(BOOL)force;
- (void)setOpenRecentMenu;
- (IBAction)clearRecent:(id)sender;


- (void)setPageTextField;
- (NSString*)pageTextFieldString;
- (IBAction)changeReadModeMenu:(id)sender;
- (IBAction)changeSortModeMenu:(id)sender;
- (void)goBookmark:(id)sender;
- (IBAction)editBookmark:(id)sender;
- (IBAction)deleteSettings:(id)sender;


- (IBAction)fitToScreen:(id)sender;
- (IBAction)fitToScreenWidth:(id)sender;
- (IBAction)fitToScreenWidthDivide:(id)sender;
- (IBAction)noScale:(id)sender;
- (IBAction)rotateRight:(id)sender;
- (IBAction)rotateLeft:(id)sender;
- (IBAction)showFilterPanel:(id)sender;


- (IBAction)fullscreen:(id)sender;
- (BOOL)isFullScreen;
- (BOOL)isSlideshowRunning;
- (void)refreshSecondaryDisplayCoverWindows;
- (void)viewSet;
- (void)windowWillClose:(NSNotification *)aNotofication;
- (void)returnKeyToViewer;
- (void)applicationWillTerminate:(NSNotification *)notification;


- (void)viewDidEndLiveResize:(NSNotification *)aNotification;
- (void)windowDidResize:(NSNotification *)aNotification;

- (void)openLink:(NSURL *)url;
@property (nonatomic, readonly) BOOL isBookShelf;
@property (nonatomic, readonly) int shelfColumns;
@property (nonatomic, readonly) BOOL readsSpreads;
- (BOOL)stepShelfBy:(int)step;
- (int)shelfIndexForSlot:(COShelfSlot)slot;
- (NSImage *)shelfCoverAtIndex:(int)index;
- (CGImageRef)shelfBitmapForImage:(NSImage *)image pixelBounds:(NSSize)bounds interpolation:(NSImageInterpolation)interpolation;
- (void)cancelFolderPreviewsInView:(NSView *)view;
- (COFolderPreview *)folderPreviewAtIndex:(int)index inView:(NSView *)view;
- (COFolderPreview *)folderPreviewAtIndex:(int)index inView:(NSView *)view cover:(COImageSource *)cover;
- (NSString *)coverNameAtIndex:(int)index;
- (int)coverPageCountAtIndex:(int)index;
- (BOOL)openShelfBookAtIndex:(int)index;
- (void)readThumbnail:(COReadingPosition *)position pairedWith:(COReadingPosition *)other;
@property (nonatomic, readonly) BOOL showsPositionKeys;
@property (nonatomic, readonly) COPositionKeyboard *positionKeyboard;
- (IBAction)togglePositionKeys:(id)sender;
- (NSString*)archivePathForDisplayedImageAtIndex:(int)displayedImageIndex;
- (int)restorePageForCurrentDisplay;
- (BOOL)openSelectedItem;
@property (nonatomic, readonly) NSString *parentBookName;
- (NSView *)parentPreviewHostForWindow:(NSWindow *)keyWindow;
- (COParentListing *)parentListing;
- (BOOL)openParentFolder;
- (BOOL)openArchiveAtPath:(NSString*)path;
- (BOOL)openArchiveAtPath:(NSString*)path restorePage:(int)restorePage;
- (BOOL)restorePreviousArchiveNavigation;

- (int)maxEnlargement;
- (int)readMode;
- (BOOL)readFromLeft;
- (BOOL)firstImage;
- (id)image1;
- (id)image2;
- (BOOL)indicator;
- (float)nowPar;
- (int)nowPage;
- (int)co_firstImagePageIndex;
- (int)co_secondImagePageIndex;
- (int)pageCount;
- (NSArray*)bookmarkArray;
- (NSArray<NSDictionary *> *)availableBookmarks;
- (BOOL)bookmark:(NSDictionary *)bookmark matchesPage:(int)page;
- (id)openSameFolderMenuItem;
- (int)sortMode;
- (BOOL)sortDescending;
- (int)openLinkMode;



- (NSString *)pathForBookEntry:(NSDictionary *)entry;
- (NSString*)pathFromAliasData:(NSData*)data;
- (NSData*)aliasDataFromPath:(NSString*)path;

- (AliasHandle)aliasFromPath:(NSString *)fullPath;
- (NSData *)dataFromAlias:(AliasHandle)alias;
- (NSString *)pathFromAlias:(AliasHandle)alias;
- (AliasHandle)aliasFromData:(NSData*)data;


- (id)searchFromBookSettings:(NSString*)path key:(NSString**)key;
- (id)searchFromRecentItems:(NSString*)path index:(int*)index;
- (id)searchFromLastPages:(NSString*)path index:(int*)index;

- (id)searchFromBookSettings:(NSString*)path key:(NSString**)key more:(BOOL)b;
/*
- (id)searchFromRecentItems:(NSString*)path index:(int*)index more:(BOOL)b;
- (id)searchFromLastPages:(NSString*)path index:(int*)index more:(BOOL)b;
*/
@end

@interface Controller (Input) <NSMenuDelegate>
- (unichar)positionKeyForShelfSlot:(COShelfSlot)slot;
- (unichar)positionKeyForDisplayedImageAtIndex:(int)index;
- (void)revealPosition:(COReadingPosition *)position;
- (BOOL)acceptKeyEvent:(NSEvent *)event surface:(COInputSurface)surface;
- (void)endKeyPress:(NSEvent *)event;
- (void)endKeyRepeats;
- (void)cancelRemoteInput;
- (void)keyAction:(NSEvent*)sender;
- (BOOL)getKeyAction:(unichar)character mod:(int)cMod mode:(int)mode slideshow:(BOOL)slideshow;
- (void)mouseAction:(NSEvent*)sender;
- (void)gestureAction:(NSEvent*)sender moved:(int)moved;
- (void)multiTouchAction:(NSEvent*)sender action:(int)action;
- (BOOL)getMouseAction:(int)button mod:(int)cMod mode:(int)mode left:(BOOL)left;
- (IBAction)contextAction:(id)sender;
- (void)wheelAction:(NSEvent*)event;

// Key and mouse shortcuts share the enabled menu command, in any localization.
+ (void)co_performMenuAction:(SEL)action inMenu:(NSMenu *)rootMenu;

// Shared by the key/mouse action switches' PageUp/PageDown/ScrollToTop/
// ScrollToEnd/Scroll*/boundary-triggered-page-turn cases.
- (void)co_performPageUp;
- (void)co_performPageDown;
- (void)co_performPageUpAndPrevPage;
- (void)co_performPageDownAndNextPage;
- (void)co_performScrollToTop;
- (void)co_performScrollToEnd;
- (void)co_performScrollWithValue:(int)value dx:(int)dx dy:(int)dy;

// Shared by the key/mouse action switches' changeViewMode/enlargeViewMode/
// reduceViewMode and loupeRatePlus/loupeRateMinus cases. direction matches
// ViewerFitScreenDirection's raw values (0=cycle, 1=enlarge, 2=reduce) -
// declared as a plain int here rather than the Swift enum type so this
// header stays importable from targets without cooViewer's generated
// Swift header (e.g. cooViewerTests).
- (void)co_performFitScreenTransition:(int)direction;
- (void)co_performLoupeRatePlus:(float)value;
- (void)co_performLoupeRateMinus:(float)value;

// Shared by the key/mouse action switches' switchSingle/shownumber/
// showThumbnail/changeReadMode/showPageBar/origRight/origLeft/
// showInFinderR/showInFinderL cases.
- (void)co_performSwitchSingle;
- (void)co_performShowNumber;
- (void)co_performShowThumbnail;
- (void)co_performChangeReadMode;
- (void)co_performShowPageBar;
- (void)co_performOrigRight;
- (void)co_performOrigLeft;
- (void)co_performShowInFinderRight;
- (void)co_performShowInFinderLeft;

// Backs the ViewerPageNavigationHost protocol (see
// ViewerPageNavigationHost.swift) - declared as plain ObjC methods here
// rather than importing the protocol type, for the same cooViewerTests
// reason as co_performFitScreenTransition:. Controller's actual conformance
// declaration lives in Controller_input.m, which does import the generated
// Swift header.
- (void)setNextPageIndex:(int)page;
- (BOOL)hasSecondImage;
- (int)bufferedImageCount;
- (void)cancelWheelMove;
- (void)cancelInFlightLoad;
- (void)cancelInFlightLoadAndClearBuffer;
- (int)navigationPageIndex;
- (void)clearBuffer;
- (void)clearComposedImage;
- (void)setInfoString:(NSString *)string;

// Shared by the key/mouse action switches' nextpage/halfnext/toppage/
// skip/backskip cases (and goToPar:/goto%, via ViewerPageNavigation.swift).
- (void)co_performNextPage;
- (void)displayPreviousRange:(NSRange)range scrollToEnd:(BOOL)scrollToEnd;
- (void)moveBackwardHalfStep:(BOOL)half scrollToEnd:(BOOL)scrollToEnd;
- (void)co_performHalfNext;
- (void)co_performTopPage;
- (void)co_performSkip:(int)value;
- (void)co_performBackskip:(int)value;

// Materializes a COPDFImage into a plain bitmap-backed NSImage for
// -[FullImageView setImage:] (a bare NSImageView) - its default drawing
// pipeline doesn't invoke COPDFImage's custom NSImage overrides, so PDF
// pages render blank there otherwise. Returns the input unchanged for
// any other image (already draws fine as-is). See #52.
- (NSImage *)co_imageForFullSizeDisplay:(NSImage *)image;

- (void)goToPar:(float)par;
- (void)addBookmark;
- (BOOL)isBookmarkedPage:(int)page;
- (BOOL)removeBookmark;
- (void)goTo:(int)page array:(NSArray*)array;
- (void)nextFolder;
- (void)firstFolder;
- (void)lastFolder;
// Reader, original-size view and thumbnail grids share the boundary policy.
- (NSMenuItem *)siblingForAction:(NSInteger)action;
- (void)openPendingSiblingIfReady;
- (BOOL)isOpeningBook;
- (BOOL)wrapsWithinBook;
- (BOOL)continueToSiblingForward:(BOOL)forward scrollToEnd:(BOOL)scrollToEnd;
- (void)backFolder;
- (NSNumber *)bookmarkPageForward:(BOOL)forward;
- (void)nextBookmark;
- (void)backBookmark;
- (void)showThumbnail;
- (void)prevPage;
- (void)halfprevPage;
- (void)goToLast;
- (void)goToFirst;
- (void)changeReadMode:(int)mode;
- (void)applyReadMode:(int)mode rememberForBook:(BOOL)remember;
- (void)removeSupersededPagePairings;
- (void)setSortMode:(int)mode page:(int)p;
- (void)setSortMode:(int)mode descending:(BOOL)descending page:(int)p;
- (void)setSortDescending:(BOOL)descending page:(int)p;
- (IBAction)switchSingle:(id)sender;

- (IBAction)viewAtOriginalSizeFirst:(id)sender;
- (IBAction)viewAtOriginalSizeSecond:(id)sender;
- (IBAction)showInFinderFirst:(id)sender;
- (IBAction)showInFinderSecond:(id)sender;

- (void)switchBindWithPage:(int)page;
- (void)switchSingleWithPage:(int)page;
- (void)addBookmarkWithPage:(int)page;
- (BOOL)removeBookmarkWithPage:(int)page;

- (void)nextSubFolder;
- (void)prevSubFolder;

- (void)trashLeft;
- (void)trashRight;
- (void)trashFile:(NSString*)path;

/*
- (IBAction)nextFolder:(id)sender;
- (IBAction)addBookmark:(id)sender;
- (IBAction)backFolder:(id)sender;
- (IBAction)nextBookmark:(id)sender;
- (IBAction)backBookmark:(id)sender;
- (IBAction)showThumbnail:(id)sender;
*/

- (IBAction)performViewerMenuAction:(NSMenuItem *)sender;
- (void)installSlideshowIntervalsInMenu:(NSMenu *)menu;
- (void)validateSlideshowIntervalItem:(NSMenuItem *)item;
- (void)changeSlideshowInterval:(NSMenuItem *)sender;
- (void)customSlideshowInterval:(NSMenuItem *)sender;
- (NSTimeInterval)slideshowInterval;
- (void)scheduleSlideshowTimer;
- (BOOL)stopSlideshow;
- (IBAction)slideshow:(id)sender;

- (void)displayOriginalPageAtIndex:(int)index;
- (void)nextOriginal;
- (void)prevOriginal;
@end

@interface Controller(private)
-(void)checkCurrentFolderUpdated;
@end
