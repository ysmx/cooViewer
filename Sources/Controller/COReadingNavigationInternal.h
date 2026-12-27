#import "COReadingNavigation.h"

// Initializing the presentation applies the first sort in place. Only an
// unpublished loader can be handed to it, before a sequence owns the order.
@interface COBookPresentation ()
@property (nonatomic, copy) NSArray *shuffledPairings;
- (instancetype)initWithExploration:(id<COReadingContext>)context settings:(NSDictionary *)record
		orderedPages:(NSArray *)ordered atIndex:(int)index;
- (instancetype)initWithLoader:(COImageLoader *)loader settings:(NSDictionary *)settings defaults:(NSUserDefaults *)defaults
				  folderState:(COFolderViewState *)state;
@end

@class COBookShuffle;

// Applying an order can immediately dispose of the previous sequence.
// Callers use this result to remap positions against the published order.
typedef NS_ENUM(NSInteger, COGridSettingsChange) {
	COGridSettingsUnchanged, COGridSettingsChanged, COGridOrderChanged
};

// Browsing a directory or the pages in one of its documents never replaces
// the reader. A position becomes a reading destination only on confirmation.
@interface COGridExploration : NSObject <COReadingContext>
@property (nonatomic, copy) NSArray<NSDictionary *> *parents;
@property (nonatomic, copy) NSArray<NSString *> *pairings;
@property (nonatomic, readonly) COBookShuffle *shuffle;
- (COBookPresentation *)presentationAtIndex:(int)index settings:(NSDictionary *)record;
@property (nonatomic, copy) NSDictionary *reference;
@property (nonatomic, copy) NSString *root;
@property (nonatomic, readonly) COReadingSequence *readingSequence;
@property (nonatomic, readonly) int thumbnailAnchorPage;
@property (nonatomic) int readMode;
@property (nonatomic, readonly) int sortMode, unshuffledSortMode;
@property (nonatomic, readonly) BOOL sortDescending;
// Only storedBookmarks may be written to this record. The combined list
// is for display, filtering and menu commands, never for persistence.
@property (nonatomic, copy) NSArray<NSDictionary *> *storedBookmarks;
@property (nonatomic, readonly) NSArray<NSDictionary *> *bookmarkArray;
- (void)projectBookmarksFrom:(id<COReadingContext>)reader;
@property (nonatomic, strong) COBookmarkRevision *revision;
@property (nonatomic, readonly) NSUndoManager *bookmarkUndoManager;
// Before publication the folder owns input but has no selectable positions.
- (void)publishLoader:(COImageLoader *)loader presentation:(COBookPresentation *)presentation
			bookmarks:(NSArray *)bookmarks record:(NSDictionary *)record;
- (COGridSettingsChange)applySettings:(COReadingSettings)settings;
- (void)sortBy:(int)mode descending:(BOOL)descending;
@end
