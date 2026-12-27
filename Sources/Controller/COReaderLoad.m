#import "COReaderLoad.h"
#import "COReadingPosition.h"
#import "COImageLoader.h"

// NSOperation completion schedules delivery. Publish the payload through
// synchronized accessors as well, including when the main thread collects early.
@interface COReaderLoad ()
@property (atomic, copy, readwrite) NSArray<NSImage *> *pages;
@property (atomic, strong, readwrite) NSImage *spread;
@end

@implementation COReaderLoad {
	NSInteger _count;
}

- (instancetype)initWithSequence:(COReadingSequence *)sequence index:(int)index
							initial:(NSArray<NSImage *> *)initial count:(NSInteger)count prefetch:(BOOL)prefetch
{
	if ((self = [super init])) {
		_sequence = sequence;
		_index = index;
		_count = index < 0 ? 0 : MAX(0, MIN(count, (NSInteger)sequence.items.count - index));
		_pages = initial.count > _count ? [initial subarrayWithRange:NSMakeRange(0, _count)] : [initial copy];
		_prefetch = prefetch;
		self.qualityOfService = prefetch ? NSQualityOfServiceUtility : NSQualityOfServiceUserInitiated;
	}
	return self;
}

- (instancetype)initPairingPreviousIn:(COReadingSequence *)sequence atIndex:(int)index endingWith:(NSImage *)last
{
	if ((self = [self initWithSequence:sequence index:index initial:@[] count:1 prefetch:YES])) {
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
		NSMutableArray *pages = [self.pages mutableCopy];
		COImageRequests *requests = _sequence.loader.requests;
		// Cached folder pages can change independently. Validate hits on the
		// worker before considering a composite made from these two originals.
		if (_sequence.loader.usesImagePages) {
			for (NSUInteger i = 0; i < pages.count; i++) {
				if ([[COImageSource versionOfImage:pages[i]] isEqual:COFileVersion(_sequence.items[_index + i])]) continue;
				[pages removeObjectsInRange:NSMakeRange(i, pages.count - i)];
				break;
			}
		}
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
		self.pages = pages;
		if (!self.cancelled && _compose && pages.count >= 2) {
			NSArray *version = [_sequence spreadVersionForFirstImage:pages[0] secondImage:pages[1]];
			if (version) self.spread = _compose(pages[0], pages[1], version);
		}
	}
}
@end
