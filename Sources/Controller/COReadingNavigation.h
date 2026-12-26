#import <Foundation/Foundation.h>
#import "COImageLoader.h"

@class COReadingSequence, COReadingPosition, COThumbnailPage, COBookmarkRevision;

typedef NS_ENUM(NSInteger, COOpenPurpose) {
	COOpenNew, COOpenNamedSibling, COOpenSequential, COOpenRestore, COOpenFolderGrid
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

// An immutable parent snapshot for the preview and sibling discovery workers.
@interface COFolderOrder : NSObject
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) BOOL readFromLeft;
- (instancetype)initWithPath:(NSString *)path defaults:(NSUserDefaults *)defaults shuffledNames:(NSArray<NSString *> *)names;
- (instancetype)initWithShelf:(COReadingSequence *)shelf sort:(NSInteger)sort descending:(BOOL)descending readFromLeft:(BOOL)left;
- (NSArray<NSString *> *)orderedPaths:(NSArray<NSString *> *)paths;
@end

// The menu and the navigation keys consume the same immutable list.
@interface COSiblingOrder : NSObject
@property (nonatomic, readonly) NSArray<NSString *> *paths;
@property (nonatomic, readonly) NSUInteger current;
- (instancetype)initWithPaths:(NSArray<NSString *> *)paths currentPath:(NSString *)path;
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
@property (nonatomic, readonly) BOOL scrollToEnd;
@property (nonatomic, weak) NSOperation *preparation;
- (instancetype)initFrom:(COReadingSequence *)sequence surface:(COInputSurface)surface intent:(COOpenIntent *)intent
				  action:(COSiblingAction)action start:(COSiblingStart)start crossing:(BOOL)crossing scrollToEnd:(BOOL)scroll;
- (NSString *)takeNextCandidateInOrder:(COSiblingOrder *)order;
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
- (NSDictionary *)firstBookmarkIn:(NSArray<NSDictionary *> *)marks items:(NSArray<NSString *> *)items;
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
- (instancetype)initWithLoader:(COImageLoader *)loader settings:(NSDictionary *)settings defaults:(NSUserDefaults *)defaults
				folderShuffle:(NSArray<NSString *> *)names;
@end

// A folder can be browsed over an open spread. Its item indexes, order and
// bookmarks belong to the directory, independently of the pages beneath it.
@interface COFolderGrid : NSObject
@property (nonatomic, readonly) COReadingSequence *sequence;
@property (nonatomic, readonly) int anchorPage;
@property (nonatomic) int readMode;
@property (nonatomic, readonly) int sortMode, unshuffledSortMode;
@property (nonatomic, readonly) BOOL descending;
@property (nonatomic, copy) NSArray<NSDictionary *> *bookmarks;
@property (nonatomic, strong) COBookmarkRevision *revision;
@property (nonatomic, readonly) NSUndoManager *undoManager;
- (instancetype)initWithLoader:(COImageLoader *)loader presentation:(COBookPresentation *)presentation bookmarks:(NSArray *)bookmarks;
- (void)sortBy:(int)mode descending:(BOOL)descending;
@end
