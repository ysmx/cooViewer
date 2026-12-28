#import "COInputInternal.h"
#import "COReadingSession.h"
#import "COReaderLoad.h"

// Implementation shared only by Controller.m and Controller_reader.m.
// UI code requests actions from Controller.h, including for delayed input.
@interface Controller () <COReadingContext>
{
@protected
	RemoteControl *remoteControl;
	NSMutableDictionary *currentBookSetting; // Per-book overrides changed since the last save.
	int cacheSize;
	ImageBufferCache *cacheArray;
	int screenCache;
	ImageBufferCache *screenCacheArray;
	IBOutlet NSProgressIndicator *progressIndicator;
	int rotateMode;
	int fitScreenMode, canScrollMode;
	BOOL useComposedImage;
	IBOutlet NSMenuItem *openRecentMenuItem;
	BOOL alwaysRememberLastPage;
	int goToLastPageMode;
	int openLinkMode;
	int openRecentLimit;
	int changeCurrentFolderMode;
	COImageLoader *imageLoader;
	int bufferingMode;
	int interpolation;
	NSMutableArray *marksArray;
	BOOL rememberBookSettings;
	BOOL pageBar;
	NSDictionary *lastInput;
	IBOutlet ThumbnailController *thumController;
	int singleSetting;
	IBOutlet BookmarkController *bookmarkController;
	BOOL readSubFolder;
	COLoopMode loopCheck;
	IBOutlet FullImagePanel *fullImagePanel;
	IBOutlet FullImageView *fullImageView;
	int originalPageIndex;
	NSBlockOperation *originalCoverLoad;
	COReadingSequence *readingSequence;
	IBOutlet NSMenuItem *openSameFolderMenuItem;
	IBOutlet NSPanel *passPanel;
	IBOutlet NSTextField *passTextField;
	int maxEnlargement;
	IBOutlet NSMenu *bookmarkMenuItem;
	IBOutlet NSMenu *readingDirectionMenu, *readingSortMenu, *intervalMenu;
	NSUserDefaults *defaults;
	id<NSObject> slideshowActivity;
	BOOL numberSwitch;
	BOOL fitMode;
	NSTimer *timer;
	NSTimeInterval slideshowIntervalOverride;
	int nowPage;
	int preservedCoverPage; // Positive saved index while browsing a sibling at its cover.
	COReadingSession *readingSession;
	NSDictionary *currentBookReference;
	NSString *currentBookPath;
	NSString *currentBookName;
	NSArray<NSString *> *completeMutableArray;
	NSMutableArray *imageMutableArray;
	NSMutableArray *bookmarkArray;
	NSOperationQueue *lookaheadQueue;
	COReaderLoad *readerLoad;
	NSImage *composedImage;
	NSString *composedImageKey;
	NSImage *firstImage,*secondImage;
	int prevPageMode;
	NSDate *lastSameFolderMenuUpdate;
	NSOperation *siblingScan;
	COSiblingOrder *siblingOrder;
	COSiblingMove *siblingMove;
	COFolderOrder *parentOrder;
	COReadingPosition *readingAnchor;
	BOOL pendingViewerActivation;
	BOOL restoreFullscreenDeactivateState;
	unsigned long openPageLoadSequence;
	BOOL openPageLoadPending;
	COPendingOpen *pendingOpen;
	NSMutableDictionary<NSNumber *, id> *keyPresses;
	ShortcutGuide *shortcutGuide;
	NSUndoManager *bookmarkUndoManager;
	NSMutableArray *archiveNavigationStack;
}
- (NSString *)readerItemNameAtIndex:(int)index;
- (COSearchRoute *)navigationRoute;
// Only a filter confirmed against the active route may update the reader. nil clears it.
- (BOOL)applySearchFilter:(COSearchFilter)filter toRoute:(COSearchRoute *)route;
- (void)moveToBookmarkForward:(BOOL)forward;
- (void)remapShelfPositions;
- (NSArray *)currentPagePairings;
- (void)beginBookShuffleFromPages:(NSArray *)pages pairings:(NSArray *)pairings;
- (void)endBookShuffle;
- (void)renewReadingSequence;
- (void)showThumbnail;
- (void)resumeLastPage;
- (BOOL)openPosition:(COReadingPosition *)position restorePage:(int)page;
- (void)cancelPendingNavigation;
- (COReadingStep)stepFromRange:(NSRange)range count:(int)count forward:(BOOL)forward;
- (void)crossBoundary:(COReadingStep)step from:(COInputSurface)surface scrollToEnd:(BOOL)scroll;
- (void)cancelNavigationFrom:(COInputSurface)surface;
- (void)requestSibling:(COSiblingAction)action start:(COSiblingStart)start surface:(COInputSurface)surface
			  crossing:(BOOL)crossing scrollToEnd:(BOOL)scroll;
- (void)scheduleLookaheadComposing:(BOOL)compose;
- (void)lookahead;
- (void)collectReadyPages;
- (void)lookaheadAndCompose;
- (void)pairWithPreviousPage;
- (BOOL)bufferFormsPair;
- (NSImage *)returnComposeImage:(NSImage *)image1 and:(NSImage *)image2;
- (void)composeImage;
- (void)clearDisplayedPages;
- (void)imageDisplay;
- (void)imageDisplayAllowingSpread:(BOOL)allowSpread;
- (void)rememberCurrentPosition;
- (void)performSwitchback;
- (void)cancelSwitchback;
- (void)forgetSwitchbackPositionsInCurrentBook;
- (BOOL)stepShelfBy:(int)step scrollToEnd:(BOOL)scroll;
- (BOOL)readThumbnail:(COReadingPosition *)position pairedWith:(COReadingPosition *)other;
- (int)restorePageForCurrentDisplay;
- (BOOL)openParentFolder;
- (BOOL)openArchiveAtPath:(NSString*)path;
- (BOOL)openArchiveAtPath:(NSString*)path restorePage:(int)restorePage;
- (BOOL)restorePreviousArchiveNavigation;
@end

@interface Controller (ReaderInternal)
- (void)recordPairingAtPage:(int)first paired:(BOOL)paired;
- (void)revealPosition:(COReadingPosition *)position;
- (void)co_performPageUp;
- (void)co_performPageDown;
- (void)co_performPageUpAndPrevPage;
- (void)co_performPageDownAndNextPage;
- (void)co_performScrollToTop;
- (void)co_performScrollToEnd;
- (void)co_performScrollWithValue:(int)value dx:(int)dx dy:(int)dy;
- (void)co_performFitScreenTransition:(int)direction;
- (void)co_performLoupeRatePlus:(float)value;
- (void)co_performLoupeRateMinus:(float)value;
- (void)co_performSwitchSingle;
- (void)co_performShowNumber;
- (void)co_performShowPageBar;
- (void)setNextPageIndex:(int)page;
- (int)bufferedImageCount;
- (void)cancelWheelMove;
- (void)cancelInFlightLoad;
- (void)cancelInFlightLoadAndClearBuffer;
- (int)navigationPageIndex;
- (void)clearBuffer;
- (void)clearComposedImage;
- (void)setInfoString:(NSString *)string;
- (void)co_performNextPage;
- (void)displayPreviousRange:(NSRange)range scrollToEnd:(BOOL)scrollToEnd;
- (void)moveBackwardHalfStep:(BOOL)half scrollToEnd:(BOOL)scrollToEnd;
- (void)co_performHalfNext;
- (void)co_performTopPage;
- (void)co_performSkip:(int)value;
- (void)co_performBackskip:(int)value;
- (NSImage *)co_imageForFullSizeDisplay:(NSImage *)image;
- (void)goToPar:(float)par;
- (ThumbnailController *)activeGrid;
- (NSUndoManager *)bookmarkUndoManager;
- (void)addBookmark;
- (BOOL)isBookmarkedPage:(int)page;
- (BOOL)removeBookmark;
- (void)goTo:(int)page array:(NSArray*)array;
- (NSNumber *)bookmarkPageForward:(BOOL)forward;
- (void)co_jumpToBookmarkPage:(int)page;
- (void)nextBookmark;
- (void)backBookmark;
- (void)prevPage;
- (void)halfprevPage;
- (void)goToLast;
- (void)anchorLastPage;
- (void)goToFirst;
+ (void)appendPairingAtPage:(int)first paired:(BOOL)paired toMarks:(NSMutableArray *)marks;
+ (void)removeSupersededPagePairingsFrom:(NSMutableArray *)marks;
- (void)switchBindWithPage:(int)page;
- (void)switchSingleWithPage:(int)page;
- (void)addBookmarkWithPage:(int)page;
- (BOOL)removeBookmarkWithPage:(int)page;
- (void)addBookmarkAtPosition:(COReadingPosition *)position;
- (BOOL)removeBookmarkAtPosition:(COReadingPosition *)position;
- (void)nextSubFolder;
- (void)prevSubFolder;
- (void)installSlideshowIntervalsInMenu:(NSMenu *)menu;
- (void)validateSlideshowIntervalItem:(NSMenuItem *)item;
- (void)scheduleSlideshowTimer;
- (void)displayOriginalPageAtIndex:(int)index;
- (void)nextOriginal;
- (void)prevOriginal;
@end

@interface Controller (FolderUpdates)
- (void)checkCurrentFolderUpdated;
@end
