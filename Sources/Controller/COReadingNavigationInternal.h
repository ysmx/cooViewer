#import "COReadingNavigation.h"

@interface COSearchRoute (Presentation)
// A committed predicate is independent of UI state and can run on the search worker on reload.
- (COSearchRoute *)routeByFiltering:(COSearchFilter)filter;
- (COSearchRoute *)routeWithSettings:(COReadingSettings)settings shuffled:(BOOL)shuffled sort:(BOOL)sort;
- (COSearchRoute *)keepingLocationOf:(COSearchRoute *)current;
@end

@interface COFolderOrder (Projection)
// On return, index is the number of visible items preceding the original item.
- (NSArray<NSString *> *)visiblePaths:(NSArray<NSString *> *)paths index:(NSUInteger *)index
	unknown:(NSUInteger *)unknown operation:(NSOperation *)operation;
@end

@interface COSiblingOrder (Search)
- (COSiblingOrder *)updatingSearchRoute:(COSearchRoute *)route;
@end

// Only retained while the confirmed item is temporarily absent from the view.
@interface COSearchSelection : NSObject
@property (nonatomic, readonly) NSString *anchor, *item;
@property (nonatomic, readonly) BOOL wantsPhotos, photos, temporary;
- (instancetype)initWithRoute:(COSearchRoute *)route anchor:(NSString *)anchor photos:(BOOL)photos;
@end

// This runs on its own worker. No reader request or disk queue is held
// while Spotlight gathers paths, matches folders and orders the results.
typedef NSArray<NSString *> *(^COSearchMatches)(NSOperation *operation, NSError **error);
@interface COSearchOperation : NSOperation
@property (nonatomic, readonly) COSearchRoute *route;
@property (nonatomic, readonly) NSError *error;
- (instancetype)initWithPath:(NSString *)path settings:(COReadingSettings)settings reloading:(COSearchRoute *)previous
					 matches:(COSearchMatches)matches;
- (instancetype)initReorderingResults:(COSearchResults *)results reloading:(COSearchRoute *)previous;
@end

// Initializing the presentation applies the first sort in place. Only an
// unpublished loader can be handed to it, before a sequence owns the order.
@interface COBookPresentation ()
@property (nonatomic, copy) NSArray *shuffledPairings;
- (instancetype)initWithSearchRoute:(COSearchRoute *)route settings:(NSDictionary *)record atIndex:(int)index;
- (instancetype)initWithExploration:(id<COReadingContext>)context settings:(NSDictionary *)record
		orderedPages:(NSArray *)ordered atIndex:(int)index;
- (instancetype)initWithLoader:(COImageLoader *)loader settings:(NSDictionary *)settings defaults:(NSUserDefaults *)defaults
				  folderState:(COFolderViewState *)state;
- (void)useListing:(COBookPresentation *)listing forImages:(COImageLoader *)loader;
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
- (void)renewFilteredSequence;
@property (nonatomic, copy) NSDictionary *smartMatches;
@property (nonatomic, copy) NSArray<NSDictionary *> *parents;
@property (nonatomic, strong) COSearchRoute *searchRoute;
@property (nonatomic, copy) NSArray<NSString *> *pairings;
@property (nonatomic, readonly) COBookShuffle *shuffle;
- (COBookPresentation *)presentationAtIndex:(int)index settings:(NSDictionary *)record;
@property (nonatomic, copy) NSDictionary *reference;
@property (nonatomic, copy) NSString *root;
@property (nonatomic, readonly) COReadingSequence *readingSequence;
@property (nonatomic) int thumbnailAnchorPage;
@property (nonatomic) int readMode;
@property (nonatomic, readonly) int sortMode, unshuffledSortMode;
@property (nonatomic, readonly) BOOL sortDescending;
@property (nonatomic) BOOL savedPageOrderDescending;
@property (nonatomic) BOOL hasExplicitAnchor;
@property (nonatomic, readonly) BOOL canSortByDate;
@property (nonatomic, readonly) BOOL followsReader;
- (BOOL)followImages:(COReadingSequence *)images settings:(COReadingSettings)settings
			shuffled:(BOOL)shuffled keepAnchor:(BOOL)keepAnchor;
// Use stored marks and matching reader marks for display and filtering.
@property (nonatomic, copy) NSArray<NSDictionary *> *storedBookmarks;
@property (nonatomic, readonly) NSArray<NSDictionary *> *bookmarkArray;
- (void)projectBookmarksFrom:(id<COReadingContext>)reader;
- (void)projectBookmarks:(NSArray *)bookmarks fromSequence:(COReadingSequence *)pages;
// Before publication the folder owns input but has no selectable positions.
- (void)publishLoader:(COImageLoader *)loader presentation:(COBookPresentation *)presentation
			bookmarks:(NSArray *)bookmarks;
- (COGridSettingsChange)applySettings:(COReadingSettings)settings;
- (void)sortBy:(int)mode descending:(BOOL)descending;
@end
