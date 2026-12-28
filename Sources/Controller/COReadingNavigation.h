#import <Foundation/Foundation.h>
#import "COImageLoader.h"
#import "COReadingSettings.h"

@class COReadingSequence, COReadingPosition, COThumbnailPage, COFolderViewState;
@class COFolderThumbnailBatch, COSmartQuery, COSiblingOrder;

typedef NS_ENUM(NSInteger, COOpenPurpose) {
	COOpenNew, COOpenNamedSibling, COOpenSequential, COOpenRestore, COOpenExplore
};

// Capture the requested sequence and its presentation before disk access.
// A page grid and an item grid are both thumbnails, but follow different lists.
@interface COOpenIntent : NSObject
@property (nonatomic, readonly) COOpenPurpose purpose;
@property (nonatomic, readonly) COFolderContent content;
@property (nonatomic, readonly) BOOL recursive, grid;
+ (instancetype)open:(COOpenPurpose)purpose content:(COFolderContent)content recursive:(BOOL)recursive grid:(BOOL)grid;
- (BOOL)shouldListEmptyFolder:(COImageLoader *)loader;
- (BOOL)browsesDocument:(COImageLoader *)loader;
- (BOOL)showsGridForLoader:(COImageLoader *)loader;
@end

// Main-thread input during one open. It expires with the request, while
// the disk worker continues to use its original, immutable intent.
typedef NS_ENUM(NSInteger, CORequestedView) {
	COViewAsRequested, COViewReader, COViewThumbnails
};

@interface COPendingOpen : NSObject
@property (nonatomic, readonly) COReadingPosition *origin;
@property (nonatomic, readonly) NSString *selectedImage;
@property (nonatomic, readonly) BOOL closesWithGrid;
@property (nonatomic, readonly) CORequestedView view;
- (instancetype)initFrom:(COReadingPosition *)origin selectedImage:(NSString *)image closesWithGrid:(BOOL)close;
- (void)toggleThumbnails;
- (BOOL)dismissThumbnails;
@end

// Persisted key bindings use these action numbers.
typedef NS_ENUM(NSInteger, COSiblingAction) {
	COViewerNextFolder = 8,
	COViewerPreviousFolder = 9,
	COViewerFirstFolder = 55,
	COViewerLastFolder = 56,
};

typedef NS_ENUM(NSInteger, COInputSurface) {
	COInputReader, COInputThumbnails, COInputOriginal, COInputApplication
};

// A command is resolved against the current surface, independently of the key
// or menu item that requested it. A missing command has no target. Waiting
// commands are selectable and keep their intent while the data is prepared.
typedef NS_ENUM(NSInteger, COCommandState) {
	COCommandUnavailable, COCommandReady, COCommandWaiting
};

@interface COViewerCommand : NSObject
@property (nonatomic, readonly) int action;
@property (nonatomic, readonly) COInputSurface surface;
@property (nonatomic, readonly) COCommandState state;
@property (nonatomic, readonly) COReadingPosition *position;
+ (instancetype)action:(int)action surface:(COInputSurface)surface waiting:(BOOL)waiting position:(COReadingPosition *)position;
@end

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

// A range contains the items consumed by one step, in reading order.
// An adjacent index is the first item going forward or the last going back.
typedef NS_ENUM(int, COMoveKind) { COStay, COMoveWithin, COMoveToSibling };
typedef struct {
	COMoveKind kind;
	int index;
	BOOL forward;
	COSiblingStart start;
} COReadingStep;

FOUNDATION_EXPORT COReadingStep COStepFromRange(NSRange range, int count, BOOL forward, COLoopMode loop);

// Keep disk spellings and surviving occurrences. A regular sort with new
// entries must be recomputed; a shuffle appends them in their current order.
FOUNDATION_EXPORT NSArray<NSString *> *COPathsInSavedOrder(NSArray<NSString *> *paths, NSArray<NSString *> *order, BOOL shuffle);
FOUNDATION_EXPORT NSArray<NSNumber *> *COIndexesInSavedOrder(NSArray<NSString *> *paths, NSArray<NSString *> *order, BOOL shuffle);
FOUNDATION_EXPORT NSArray<NSString *> *COFolderItemNames(NSArray<NSString *> *paths);

// The parent of a search hit is a specific result set, independent of the
// original's enclosing directory and of any archive that owns extracted data.
typedef BOOL (^COSearchFilter)(NSString *path);

@interface COSearchRoute : NSObject
@property (nonatomic, readonly) COSearchResults *results;
// orderedItems includes hidden hits. items and volumes are the visible subsequences.
@property (nonatomic, readonly) NSArray<NSString *> *orderedItems, *items, *volumes;
@property (nonatomic, readonly, getter=isFiltered) BOOL filtered;
@property (nonatomic, readonly) NSString *volume;
@property (nonatomic, readonly) COReadingSettings settings;
@property (nonatomic, readonly) BOOL shuffled;
- (COSearchRoute *)routeForVolume:(NSString *)path;
- (NSString *)selectionForItem:(NSString *)path photos:(BOOL)photos;
- (BOOL)showsItem:(NSString *)path;
- (BOOL)isVolumeRoot:(COImageLoader *)loader;
- (BOOL)volumeHasChanged;
- (BOOL)returnsToSearch:(COImageLoader *)loader;
- (COImageLoader *)listing;
- (NSString *)selectionAfterReload:(COSearchResults *)results selected:(NSString *)path;
@end

// Configure before handing the parent snapshot to a preview or sibling worker.
@interface COFolderOrder : NSObject
@property (nonatomic, strong) COSmartQuery *smartQuery;
- (COFolderOrder *)orderWithSmartQuery:(COSmartQuery *)query;
- (COSiblingOrder *)siblingOrderWithOrderedPaths:(NSArray<NSString *> *)paths currentPath:(NSString *)path
	outer:(COSiblingOrder *)outer images:(NSArray<NSString *> *)images operation:(NSOperation *)operation;
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) BOOL readFromLeft;
- (instancetype)initWithPath:(NSString *)path defaults:(NSUserDefaults *)defaults folderState:(COFolderViewState *)state;
- (instancetype)initWithShelf:(COReadingSequence *)shelf sort:(NSInteger)sort descending:(BOOL)descending readFromLeft:(BOOL)left;
- (NSArray<NSString *> *)orderedPaths:(NSArray<NSString *> *)paths;
@end

// The menu and the sibling commands stay on this level. Only reading past an
// edge can continue outside a chapter.
@interface COSiblingOrder : NSObject
- (instancetype)initWithSearchRoute:(COSearchRoute *)route;
@property (nonatomic, readonly) NSArray<NSString *> *paths;
@property (nonatomic, readonly) NSUInteger current;
- (instancetype)initWithPaths:(NSArray<NSString *> *)paths currentPath:(NSString *)path;
@property (nonatomic, readonly) COSiblingOrder *outer;
- (instancetype)initWithPaths:(NSArray<NSString *> *)paths currentPath:(NSString *)path
	outer:(COSiblingOrder *)outer images:(NSArray<NSString *> *)images;
- (BOOL)canMove:(COSiblingAction)action;
- (NSUInteger)indexForAction:(COSiblingAction)action;
@end

// One object identifies a move across discovery, opening and retries. Each
// disk attempt still has its own serial so a late result cannot win a retry.
@interface COSiblingMove : NSObject
@property (nonatomic, readonly) COReadingSequence *source;
@property (nonatomic, readonly) COOpenIntent *intent;
@property (nonatomic, readonly) COInputSurface surface;
@property (nonatomic, readonly) COSiblingAction action;
@property (nonatomic, readonly) COSiblingStart start;
@property (nonatomic, readonly) BOOL crossing;
@property (nonatomic, readonly) BOOL candidateAtTopLevel;
@property (nonatomic, readonly) BOOL scrollToEnd;
@property (nonatomic, weak) NSOperation *preparation;
- (instancetype)initFrom:(COReadingSequence *)sequence surface:(COInputSurface)surface intent:(COOpenIntent *)intent
				  action:(COSiblingAction)action start:(COSiblingStart)start crossing:(BOOL)crossing scrollToEnd:(BOOL)scroll;
- (NSString *)takeNextCandidateInOrder:(COSiblingOrder *)order;
// Pressing a grid's sibling key again while its listing loads moves on by one more.
@property (nonatomic, readonly) BOOL countsRepeatedPresses;
- (void)skipCandidate;
// One refusal answers for every locked book this move passes.
@property (nonatomic) BOOL passwordDeclined;
@end

// The editor includes registered books with an empty list. A traversal
// visits each candidate once, starting at either end if no book is open.
FOUNDATION_EXPORT NSArray<NSString *> *COBookmarkBookNames(NSDictionary *books);

@interface COBookmarkMove : NSObject
@property (nonatomic, readonly) COReadingSequence *source;
@property (nonatomic, readonly) BOOL forward;
@property (nonatomic, weak) NSOperation *preparation;
+ (BOOL)hasCandidateInRecord:(NSDictionary *)record;
- (instancetype)initFrom:(COReadingSequence *)source books:(NSDictionary *)books currentKey:(NSString *)key forward:(BOOL)forward;
- (NSDictionary *)takeNextRecordWithKey:(NSString **)key;
- (NSDictionary *)firstBookmarkIn:(NSArray<NSDictionary *> *)marks sequence:(COReadingSequence *)sequence;
@end

// The incoming book owns its ordering and prepared pixels until the viewer
// can publish them together. The old book remains fully interactive meanwhile.
@interface COBookPresentation : NSObject
@property (nonatomic, readonly) NSDictionary *settings;
// An alias repair or confirmed migration is applied only on publication.
@property (nonatomic, copy) NSString *settingsKeyToRepair, *recoveryPath;
@property (nonatomic, readonly) int unshuffledSortMode, readMode;
@property (nonatomic, readonly) BOOL descending, folderShuffled;
@property (nonatomic) int anchor;
@property (nonatomic, copy) NSArray<NSString *> *orderedBookPages;
@property (atomic, strong) COImageSource *cover;
@property (nonatomic, copy) NSArray *pages;
@property (atomic, copy) NSDictionary<NSString *, COThumbnailPage *> *grid;
@property (atomic, strong) COFolderThumbnailBatch *folderBatch;
@end

// A position, its order and its bookmarks must come from the same sequence.
// Both a row and a grid can browse folder items. A grid can also browse pages.
@protocol COReadingContext <NSObject>
- (COReadingSequence *)readingSequence;
- (int)nowPage;
- (int)thumbnailAnchorPage;
- (BOOL)targetsLastPage;
- (int)readMode;
- (BOOL)readFromLeft;
- (int)sortMode;
- (int)unshuffledSortMode;
- (BOOL)sortDescending;
- (BOOL)canSortByDate;
- (NSArray<NSDictionary *> *)bookmarkArray;
- (NSArray<NSDictionary *> *)availableBookmarks;
@end
