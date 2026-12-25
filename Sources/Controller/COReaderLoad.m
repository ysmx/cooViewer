#import "COReaderLoad.h"
#import "COReadingPosition.h"
#import "COImageLoader.h"

@implementation COReaderLoad {
	NSInteger _count;
}

- (instancetype)initWithSequence:(COReadingSequence *)sequence index:(int)index
							initial:(NSArray<NSImage *> *)initial count:(NSInteger)count prefetch:(BOOL)prefetch
{
	if ((self = [super init])) {
		_sequence = sequence;
		_index = index;
		_pages = [initial copy];
		_count = MIN(count, (NSInteger)sequence.items.count - index);
		_prefetch = prefetch;
		self.qualityOfService = prefetch ? NSQualityOfServiceUtility : NSQualityOfServiceUserInitiated;
	}
	return self;
}

- (instancetype)initPairingPreviousIn:(COReadingSequence *)sequence endingWith:(NSImage *)last
{
	if ((self = [self initWithSequence:sequence index:(int)sequence.items.count - 2 initial:@[] count:1 prefetch:YES])) {
		_pairingEnd = last;
		self.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	return self;
}

- (void)deferStep:(COReaderStep)step
{
	// Width is still unknown. Collapse repeats, and let an opposite key
	// retract the one outstanding step without overshooting the target.
	_step = _step == -step ? COReaderStay : step;
}

- (void)clearDeferredActions
{
	_step = COReaderStay;
	_pairOnArrival = _scrollToEnd = _showOriginal = NO;
}

- (void)main
{
	@autoreleasepool {
		NSMutableArray *pages = [_pages mutableCopy];
		COImageRequests *requests = _sequence.loader.requests;
		while (!self.cancelled && pages.count < _count) {
			NSString *item = _sequence.items[_index + pages.count];
			COImageSource *source = [requests sourceForItem:item
				priority:_prefetch && !_pairingEnd ? COReadAhead : COReadSelected owner:self];
			if (self.cancelled) return;
			if (_pairingEnd && !source.image) return;
			NSImage *image = source.image ?: [NSImage imageNamed:@"broken"];
			if (!image) break;
			[pages addObject:image];
		}
		_pages = [pages copy];
		if (!self.cancelled && _compose && pages.count >= 2) {
			_spread = _compose(pages[0], pages[1]);
		}
	}
}
@end
