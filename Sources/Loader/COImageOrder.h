#import "COImageLoader.h"

// Changing a published order also requires a new COReadingSequence. Only
// the ordering code and the owners of unpublished loaders mutate the list.
@interface COImageLoader (Ordering)
// Use the same photo settings as opening a file, without enumerating its directory again.
- (instancetype)initWithImagesInListing:(COImageLoader *)listing recursive:(BOOL)recursive;
- (void)applyInitialSort:(NSInteger)mode descending:(BOOL)descending;
- (void)sortBy:(int)mode descending:(BOOL)descending;
- (void)applyReadingFilter:(COReadingFilter *)filter;
@property (nonatomic, copy) NSArray *unfilteredBookmarks;
@property (nonatomic, copy) NSArray *unfilteredMarks;
- (void)replaceOrder:(NSArray<NSString *> *)paths;
@end
