/* Controller */

#import <Cocoa/Cocoa.h>
#import "NSString_Compare.h"

#import "COImageLoader.h"
#import "COReadingPosition.h"
#import "COReadingNavigation.h"
#import "COViewerActions.h"
#import "COReadingSettings.h"

#import "AppleRemote.h"
#import "MultiClickRemoteBehavior.h"

// Outlets are connected by the main nib. Reader implementation state is private.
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
@class ShortcutGuide;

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

unsigned short COShelfKeyCode(COShelfSlot slot);

@interface Controller : NSObject <COThumbnailHost>
- (void)awakeFromNib;

- (void)setupRemoteControl;
- (void)keyAction:(NSEvent *)sender;
- (id<COOriginalActions>)actionsForOriginalPanel:(FullImagePanel *)panel;
- (void)originalPanelEndedInput:(FullImagePanel *)panel cancelMove:(BOOL)cancel;

- (IBAction)openTheLastPage:(id)sender;
- (BOOL)application:(NSApplication *)theApplication openFile:(NSString *)filename;
- (IBAction)open:(id)sender;
- (IBAction)openSmartFolder:(id)sender;
- (IBAction)reloadSmartFolder:(id)sender;
- (void)openFromSameDir:(id)sender;
- (void)openFromOpenRecent:(id)sender;
// A nil page follows the resume preference. @0 explicitly requests the first page.
- (void)openBookAtPath:(NSString *)path page:(NSNumber *)page last:(BOOL)last;
- (void)openBookAtPath:(NSString *)path bookmark:(NSDictionary *)bookmark settings:(NSDictionary *)settings;
- (NSDictionary *)shelfItemAtIndex:(int)index;
- (NSArray *)bookmarkDraftForDisplayedRecord:(NSDictionary *)record;
- (NSDictionary *)bookmarkItemForKey:(NSString *)key page:(int)page;
- (BOOL)canOpenBookmark:(NSDictionary *)bookmark inRecord:(NSDictionary *)record;
// The canvas continues to draw the reader underneath the panel.
@property (nonatomic, readonly) COReadingSequence *readingSequence;
- (BOOL)readFromLeft;
// Input uses the frontmost surface. Canvas-only hits are unavailable behind a grid.
@property (nonatomic, readonly) id<COViewerActions> displayActions;
@property (nonatomic, readonly) id<COReaderActions> readerActions;
- (COReadingPosition *)positionAtIndex:(int)index;
- (COReadingPosition *)displayedPositionAtIndex:(int)index;
- (BOOL)isCurrentOpenPageLoadSequence:(NSNumber *)sequenceNumber;
- (void)openPendingSiblingIfReady;
- (void)askInArchivePassword:(COImageLoader*)loader;
- (IBAction)sheetCancel:(id)sender;
- (IBAction)sheetOk:(id)sender;

- (NSImage*)loadThumbnailImage:(int)index;
- (void)cancelBarPreview;
- (BOOL)isSmallImage:(NSImage *)image page:(int)page;
- (IBAction)preferences:(id)sender;
- (IBAction)toggleShortcutGuide:(id)sender;
- (BOOL)handleShortcutGuideKey:(NSEvent *)event;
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
- (IBAction)changeReadModeMenu:(NSMenuItem *)sender;
- (IBAction)changeSortModeMenu:(NSMenuItem *)sender;
- (void)goBookmark:(id)sender;
- (IBAction)editBookmark:(id)sender;
- (IBAction)deleteSettings:(id)sender;
- (IBAction)confirmResetReadingSettings:(id)sender;
- (void)updateReadingMenus;
- (BOOL)thumbnailMenuActive;

- (IBAction)fitToScreen:(id)sender;
- (IBAction)fitToScreenWidth:(id)sender;
- (IBAction)fitToScreenWidthDivide:(id)sender;
- (IBAction)noScale:(id)sender;
- (IBAction)rotateRight:(id)sender;
- (IBAction)rotateLeft:(id)sender;
- (IBAction)showFilterPanel:(id)sender;

- (IBAction)fullscreen:(id)sender;
- (BOOL)isFullScreen;
@property (nonatomic, readonly) NSScreen *viewerScreen;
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
- (int)shelfIndexForSlot:(COShelfSlot)slot;
- (NSImage *)shelfCoverAtIndex:(int)index;
- (CGImageRef)shelfBitmapForImage:(NSImage *)image pixelBounds:(NSSize)bounds interpolation:(NSImageInterpolation)interpolation;
- (COFolderPreview *)folderPreviewAtIndex:(int)index inView:(NSView *)view;
- (NSString *)coverNameAtIndex:(int)index;
- (int)coverPageCountAtIndex:(int)index;
- (NSString*)archivePathForDisplayedImageAtIndex:(int)displayedImageIndex;
- (NSView *)parentPreviewHostForWindow:(NSWindow *)keyWindow;
- (COParentListing *)parentListing;
- (int)maxEnlargement;
- (BOOL)firstImage;
- (id)image1;
- (id)image2;
- (BOOL)indicator;
- (float)nowPar;
- (int)co_firstImagePageIndex;
- (int)co_secondImagePageIndex;
- (int)pageCount;
- (BOOL)bookmark:(NSDictionary *)bookmark matchesPage:(int)page;
- (int)openLinkMode;

- (NSString *)pathForBookEntry:(NSDictionary *)entry;
- (NSString*)pathFromAliasData:(NSData*)data;
- (NSData*)aliasDataFromPath:(NSString*)path;

- (id)searchFromBookSettings:(NSString*)path key:(NSString**)key;
- (id)searchFromRecentItems:(NSString*)path index:(int*)index;
- (id)searchFromLastPages:(NSString*)path index:(int*)index;

@end

@interface Controller (Input)
- (unichar)positionKeyForShelfSlot:(COShelfSlot)slot;
- (unichar)positionKeyForDisplayedImageAtIndex:(int)index;
- (void)cancelRemoteInput;
- (void)mouseAction:(NSEvent*)sender;
- (void)gestureAction:(NSEvent*)sender moved:(int)moved;
- (void)multiTouchAction:(NSEvent*)sender action:(int)action;
- (IBAction)contextAction:(id)sender;
- (void)wheelAction:(NSEvent*)event;
+ (void)co_performMenuAction:(SEL)action inMenu:(NSMenu *)rootMenu;
- (IBAction)performViewerMenuAction:(NSMenuItem *)sender;
@end

@interface Controller (Reader) <NSMenuDelegate>
- (BOOL)hasSecondImage;
- (void)changeSlideshowInterval:(NSMenuItem *)sender;
- (void)customSlideshowInterval:(NSMenuItem *)sender;
- (NSTimeInterval)slideshowInterval;
- (BOOL)stopSlideshow;
- (IBAction)slideshow:(id)sender;
@end
