#import "COReadingNavigation.h"

// Initializing the presentation applies the first sort in place. Only an
// unpublished loader can be handed to it, before a sequence owns the order.
@interface COBookPresentation ()
- (instancetype)initWithLoader:(COImageLoader *)loader settings:(NSDictionary *)settings defaults:(NSUserDefaults *)defaults
				  folderState:(COFolderViewState *)state;
@end

// A folder can be browsed over an open spread. Its item indexes, order and
// bookmarks belong to the directory, independently of the pages beneath it.
@interface COFolderGrid : NSObject <COReadingContext>
@property (nonatomic, readonly) COReadingSequence *readingSequence;
@property (nonatomic, readonly) int thumbnailAnchorPage;
@property (nonatomic) int readMode;
@property (nonatomic, readonly) int sortMode, unshuffledSortMode;
@property (nonatomic, readonly) BOOL sortDescending;
@property (nonatomic, copy) NSArray<NSDictionary *> *bookmarkArray;
@property (nonatomic, strong) COBookmarkRevision *revision;
@property (nonatomic, readonly) NSUndoManager *bookmarkUndoManager;
// Before publication the folder owns input but has no selectable positions.
- (void)publishLoader:(COImageLoader *)loader presentation:(COBookPresentation *)presentation
			bookmarks:(NSArray *)bookmarks record:(NSDictionary *)record;
- (BOOL)applySettings:(COReadingSettings)settings;
- (void)sortBy:(int)mode descending:(BOOL)descending;
@end
