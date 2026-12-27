#import <Cocoa/Cocoa.h>

@class COReadingSequence, COReadingLocation;

// The sign is the direction. A full step moves by the actual spread width.
typedef NS_ENUM(NSInteger, COReaderStep) {
	COReaderStay = 0,
	COReaderNext = 2, COReaderPrevious = -2,
	COReaderHalfNext = 1, COReaderHalfPrevious = -1
};

// A worker owns only its proposed pages, never the viewer's live cursor
// or buffer. A cancelled load can finish without touching either.
@interface COReaderLoad : NSOperation
@property (nonatomic, readonly) COReadingSequence *sequence;
@property (nonatomic, readonly) int index;
@property (nonatomic, readonly) BOOL prefetch;
@property (nonatomic, readonly) NSImage *pairingEnd;
@property (atomic, copy, readonly) NSArray<NSImage *> *pages;
@property (atomic, strong, readonly) NSImage *spread;
@property (nonatomic, copy) NSString *compositionKey;
@property (nonatomic, copy) NSImage *(^compose)(NSImage *, NSImage *, NSArray *version);
- (instancetype)initWithSequence:(COReadingSequence *)sequence index:(int)index
							initial:(NSArray<NSImage *> *)initial count:(NSInteger)count prefetch:(BOOL)prefetch;
// Fetch the missing neighbor without moving the cursor off the visible page.
- (instancetype)initPairingPreviousIn:(COReadingSequence *)sequence atIndex:(int)index endingWith:(NSImage *)last;
// Continuations owned and used exclusively by the main thread.
@property (nonatomic, weak) COReadingLocation *reservation;
@property (nonatomic) BOOL backwardPair, scrollToEnd, pairOnArrival;
@property (nonatomic) COReaderStep step;
- (void)deferStep:(COReaderStep)step;
- (void)clearDeferredActions;
@property (nonatomic) BOOL showOriginal, originalAtEnd;
@end
