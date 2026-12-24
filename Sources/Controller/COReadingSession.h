#import <Cocoa/Cocoa.h>
#import "COReadingSettings.h"

@class COReadingSequence, COImageLoader;

// A place survives closing the loader. Keep the ordered item names only for
// temporary shuffles, never the image buffers or the loader's request queue.
@interface COReadingLocation : NSObject
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) COReadingKind kind;
@property (nonatomic, readonly) BOOL recursive, photoSequence, shuffled;
@property (nonatomic, readonly) NSRange range;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSDictionary *reference, *shelfItem;
@property (nonatomic, copy) NSArray<NSDictionary *> *parents;
@property (nonatomic) int fitMode;
@property (nonatomic, copy) NSValue *scroll;
// Before the first decode the two candidate pages are known, but their
// aspect ratios can still make this a single page.
@property (nonatomic) BOOL backwardPair;
@property (nonatomic, copy) BOOL (^canPair)(NSImage *, NSImage *);
@property (nonatomic, readonly) NSRange labelRange;
- (instancetype)initWithSequence:(COReadingSequence *)sequence range:(NSRange)range shuffled:(BOOL)shuffled;
- (BOOL)matchesModeOfLoader:(COImageLoader *)loader;
- (void)restoreOrderInLoader:(COImageLoader *)loader;
- (NSRange)rangeInLoader:(COImageLoader *)loader allowRelocation:(BOOL)relocate;
- (NSRange)selectionInPages:(NSArray<NSImage *> *)pages;
- (void)bindToSequence:(COReadingSequence *)sequence range:(NSRange)range shuffled:(BOOL)shuffled;
@end

// A proposal does not change the return address. Only a successful
// publication of this very proposal can do that.
@interface COSwitchbackMove : NSObject
@property (nonatomic, readonly) COReadingLocation *destination, *origin;
@property (nonatomic, weak) NSOperation *preparation;
@end

// Main-thread state for one viewer. Ranges are relative to the live order;
// saved locations carry their own identity across changes of order.
@interface COReadingSession : NSObject
@property (nonatomic) NSRange displayedRange, targetRange;
@property (nonatomic, readonly) NSRange currentRange;
@property (nonatomic, readonly) COReadingLocation *remembered, *returnLocation;
@property (nonatomic, readonly) COSwitchbackMove *pending;
- (void)resetViewport;
- (void)remember:(COReadingLocation *)location;
- (void)forget:(COReadingLocation *)location;
- (COSwitchbackMove *)beginSwitchbackFrom:(COReadingLocation *)origin returning:(BOOL)returning;
- (void)cancelSwitchback;
- (BOOL)commitSwitchback:(COSwitchbackMove *)move inSequence:(COReadingSequence *)sequence shuffled:(BOOL)shuffled;
@end
