#import <Cocoa/Cocoa.h>

@class COReadingSequence;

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
@property (nonatomic, readonly) NSArray<NSImage *> *pages;
@property (nonatomic, readonly) NSImage *spread;
@property (nonatomic, copy) NSImage *(^compose)(NSImage *, NSImage *);
- (instancetype)initWithSequence:(COReadingSequence *)sequence index:(int)index
							initial:(NSArray<NSImage *> *)initial count:(NSInteger)count prefetch:(BOOL)prefetch;
// Exact (switchback) moves reject missing pages instead of displaying an
// error illustration. The caller supplies the required width before enqueue.
@property (nonatomic) NSUInteger exactCount;
@property (nonatomic, copy) void (^exactCompletion)(BOOL success);
// Continuations owned and used exclusively by the main thread.
@property (nonatomic) BOOL backwardPair, scrollToEnd, pairOnArrival;
@property (nonatomic) COReaderStep step;
- (void)deferStep:(COReaderStep)step;
@property (nonatomic) BOOL showOriginal, originalAtEnd;
@end
