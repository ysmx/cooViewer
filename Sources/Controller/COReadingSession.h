#import <Cocoa/Cocoa.h>
#import "COReadingSettings.h"

@class COReadingSequence, COReadingPosition, COImageLoader, COSearchRoute, COOriginalFile;

// A book's saved page numbers refer to its regular order. The reader and
// thumbnail grid use a temporary permutation of exactly those pages.
@interface COBookShuffle : NSObject
@property (nonatomic, readonly) NSArray<NSString *> *orderedPages;
// Documents use page-number marks, image folders use original file references.
@property (nonatomic, readonly) NSArray *orderedPairings;
- (instancetype)initWithOrderedPages:(NSArray<NSString *> *)ordered descending:(BOOL)descending
					 displayedPages:(NSArray<NSString *> *)displayed pairings:(NSArray *)pairings;
- (int)savedIndexForDisplayIndex:(int)index;
- (int)displayIndexForSavedIndex:(int)index;
- (BOOL)useSavedOrderDescending:(BOOL)descending;
- (NSArray *)bookmarksForSaving:(NSArray *)bookmarks;
- (NSArray *)bookmarksForDisplay:(NSArray *)bookmarks;
@end

// A place survives closing the loader. A book or photo shuffle belongs to
// the location. A folder always uses the viewer's current order for it.
@interface COReadingLocation : NSObject
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) COReadingKind kind;
@property (nonatomic, readonly) BOOL recursive, photoSequence, shuffled;
@property (nonatomic, readonly) NSRange range;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSDictionary *reference, *shelfItem;
@property (nonatomic, copy) NSArray<NSDictionary *> *parents;
@property (nonatomic, strong) COSearchRoute *searchRoute;
@property (nonatomic, copy) NSString *searchItem;
@property (nonatomic, strong) COOriginalFile *searchOriginal;
@property (nonatomic) int fitMode;
@property (nonatomic, copy) NSValue *scroll;
@property (nonatomic) BOOL targetsLastPage;
@property (nonatomic, copy) NSArray *shuffledPairings;
// Before the first decode the two candidate pages are known, but their
// aspect ratios can still make this a single page.
@property (nonatomic) BOOL backwardPair;
@property (nonatomic, copy) BOOL (^canPair)(NSSize size, int offset);
@property (nonatomic, readonly) NSRange labelRange;
- (instancetype)initWithSequence:(COReadingSequence *)sequence range:(NSRange)range shuffled:(BOOL)shuffled;
- (BOOL)matchesModeOfLoader:(COImageLoader *)loader;
- (void)restoreOrderInLoader:(COImageLoader *)loader;
- (void)updatePairings:(NSArray *)pairings inSequence:(COReadingSequence *)sequence;
- (NSRange)rangeInLoader:(COImageLoader *)loader allowRelocation:(BOOL)relocate;
- (void)bindToSequence:(COReadingSequence *)sequence range:(NSRange)range shuffled:(BOOL)shuffled;
- (BOOL)isBoundToSequence:(COReadingSequence *)sequence;
@end

// A proposal does not change the return address. Only a successful
// publication of this very proposal can do that.
@interface COSwitchbackMove : NSOperation
@property (nonatomic, readonly) COReadingLocation *destination, *origin;
// Folders can commit immediately. Images require a successful original read.
- (void)prepareInSequence:(COReadingSequence *)sequence atIndex:(int)index;
@property (nonatomic, readonly) COReadingSequence *sequence;
@property (atomic, readonly) int preparedIndex;
@property (atomic, copy, readonly) NSArray<NSImage *> *pages;
@end

// A window's temporary choices for a folder are shared by its row, item
// grid and parent preview. A worker may retain this immutable snapshot.
@interface COFolderViewState : NSObject
@property (nonatomic, readonly) NSArray<NSString *> *shuffledNames;
@end

FOUNDATION_EXPORT COReadingSettings COResolveViewSettings(NSUserDefaults *defaults, NSDictionary *record,
	COImageLoader *loader, COFolderViewState *state);

// Main-thread state for one viewer. Ranges are relative to the live order;
// saved locations carry their own identity across changes of order.
@interface COReadingSession : NSObject
@property (nonatomic, strong) COBookShuffle *bookShuffle;
// Each manual single or spread names its original file(s) in reading order.
@property (nonatomic, copy) NSArray<NSArray<NSDictionary *> *> *imagePairings;
@property (nonatomic) NSRange targetRange;
@property (nonatomic, readonly) NSRange displayedRange;
- (void)showRange:(NSRange)range inSequence:(COReadingSequence *)sequence;
- (COReadingPosition *)resumePositionInSequence:(COReadingSequence *)sequence;
@property (nonatomic, readonly) NSRange currentRange;
@property (nonatomic, readonly) COReadingLocation *remembered, *returnLocation;
@property (nonatomic, readonly) COSwitchbackMove *pending;
- (COFolderViewState *)stateForFolder:(NSString *)path reference:(NSDictionary *)reference;
- (void)setFolderAtPath:(NSString *)path reference:(NSDictionary *)reference shuffledNames:(NSArray<NSString *> *)names;
- (void)updateFolderAtPath:(NSString *)path reference:(NSDictionary *)reference changes:(NSDictionary *)changes saved:(BOOL)saved;
- (void)setFolderShuffled:(BOOL)shuffled sequence:(COReadingSequence *)sequence reference:(NSDictionary *)reference;
- (void)updateFolderSettings:(NSDictionary *)changes saved:(BOOL)saved sequence:(COReadingSequence *)sequence
				   reference:(NSDictionary *)reference;
- (void)resetViewport;
- (void)remember:(COReadingLocation *)location;
- (void)forget:(COReadingLocation *)location;
- (COSwitchbackMove *)beginSwitchbackFrom:(COReadingLocation *)origin returning:(BOOL)returning;
- (void)cancelSwitchback;
- (BOOL)commitSwitchback:(COSwitchbackMove *)move inSequence:(COReadingSequence *)sequence shuffled:(BOOL)shuffled;
@end
