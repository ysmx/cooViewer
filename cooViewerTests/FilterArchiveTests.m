#import <XCTest/XCTest.h>
#import "FilterPanelController.h"
#import "HIDRemoteControlDevice.h"
#import <IOKit/hid/IOHIDKeys.h>

@interface FilterArchiveTests : XCTestCase
@end

@implementation FilterArchiveTests

- (NSArray<NSString *> *)offeredFilterNames
{
	NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
	for (NSString *category in @[kCICategoryColorAdjustment, kCICategoryColorEffect, kCICategorySharpen, kCICategoryBlur])
		[names addObjectsFromArray:[CIFilter filterNamesInCategories:@[category, kCICategoryStillImage]]];
	return names.array;
}

static id COComparableValue(id value)
{
	if ([value isKindOfClass:[CIColor class]]) return [value stringRepresentation];
	if ([value isKindOfClass:[CIVector class]]) return [value stringRepresentation];
	return value;
}

- (void)assertFilters:(NSDictionary *)restored match:(NSDictionary *)expected
{
	XCTAssertEqualObjects([NSSet setWithArray:restored.allKeys], [NSSet setWithArray:expected.allKeys]);
	for (NSString *name in expected) {
		CIFilter *original = expected[name];
		for (NSString *key in original.inputKeys) {
			if ([key isEqualToString:kCIInputImageKey]) continue;
			XCTAssertEqualObjects(COComparableValue([restored[name] valueForKey:key]), COComparableValue([original valueForKey:key]), @"%@ %@", name, key);
		}
	}
}

// What the previous release wrote and read back.
- (NSDictionary *)legacyRoundTrip:(NSDictionary *)filters
{
	NSData *data = [NSKeyedArchiver archivedDataWithRootObject:[filters mutableCopy] requiringSecureCoding:NO error:nil];
	return [NSKeyedUnarchiver unarchivedObjectOfClass:[NSObject class] fromData:data error:nil];
}

// Every filter the panel offers must survive a save and the next launch.
- (void)testEveryOfferedFilterRoundTrips
{
	NSArray *names = [self offeredFilterNames];
	XCTAssertGreaterThan(names.count, 0);
	for (NSString *name in names) {
		CIFilter *filter = [CIFilter filterWithName:name];
		[filter setDefaults];
		NSDictionary *saved = @{name: filter};
		NSData *data = [FilterPanelController archiveForFilters:saved];
		XCTAssertNotNil(data, @"%@", name);
		[self assertFilters:[FilterPanelController filtersFromArchive:data] match:[self legacyRoundTrip:saved]];
	}
}

// Settings saved by earlier versions were archived without secure coding.
- (void)testSettingsFromEarlierVersionsStillLoad
{
	CIFilter *controls = [CIFilter filterWithName:@"CIColorControls"];
	[controls setDefaults];
	[controls setValue:@0.3 forKey:kCIInputSaturationKey];
	CIFilter *sepia = [CIFilter filterWithName:@"CISepiaTone"];
	[sepia setDefaults];
	[sepia setValue:@0.6 forKey:kCIInputIntensityKey];
	NSDictionary *saved = @{@"CIColorControls": controls, @"CISepiaTone": sepia};
	NSData *legacy = [NSKeyedArchiver archivedDataWithRootObject:[saved mutableCopy] requiringSecureCoding:NO error:nil];
	[self assertFilters:[FilterPanelController filtersFromArchive:legacy] match:saved];
}

- (void)testUnexpectedDataIsIgnored
{
	XCTAssertNil([FilterPanelController filtersFromArchive:nil]);
	XCTAssertNil([FilterPanelController filtersFromArchive:(NSData *)@"text"]);
	NSData *foreign = [NSKeyedArchiver archivedDataWithRootObject:@{@"x": [NSURL URLWithString:@"https://example.com"]} requiringSecureCoding:YES error:nil];
	XCTAssertNil([FilterPanelController filtersFromArchive:foreign]);
	NSData *text = [NSKeyedArchiver archivedDataWithRootObject:@"CIColorControls" requiringSecureCoding:YES error:nil];
	XCTAssertNil([FilterPanelController filtersFromArchive:text]);
	NSData *names = [NSKeyedArchiver archivedDataWithRootObject:@{@"CIColorControls": @"CIColorControls"} requiringSecureCoding:YES error:nil];
	XCTAssertNil([FilterPanelController filtersFromArchive:names]);
}

@end

#pragma mark - HID connection lifecycle

// Stand in for the two IOKit interfaces so setup failures need no infrared receiver.
typedef NS_ENUM(NSInteger, COHIDStep) {
	COHIDOpen, COHIDBusy, COHIDAllocate, COHIDCreate, COHIDCopyElements, COHIDAddElement,
	COHIDSource, COHIDCallout, COHIDStart, COHIDCancelDuringStart, COHIDSuccess
};

typedef struct {
	IOHIDQueueInterface *methods;
	COHIDStep step;
	int stops, disposals, releases, sourceReleases;
	CFRunLoopSourceRef source;
	void *target;
} COTestQueue;

typedef struct {
	IOHIDDeviceInterface122 *methods;
	COTestQueue queue;
	int opens, closes, releases;
	__weak NSArray *elements;
} COTestDevice;

static IOReturn COTestOpen(void *context, IOOptionBits options)
{
	COTestDevice *device = context;
	device->opens++;
	if (device->queue.step == COHIDBusy) return kIOReturnExclusiveAccess;
	return device->queue.step == COHIDOpen ? kIOReturnError : kIOReturnSuccess;
}

static IOReturn COTestCopyElements(void *context, CFDictionaryRef match, CFArrayRef *elements)
{
	COTestDevice *device = context;
	NSArray *values = [NSMutableArray arrayWithObject:@{
		@kIOHIDElementCookieKey: @7, @kIOHIDElementUsageKey: @1, @kIOHIDElementUsagePageKey: @1
	}];
	device->elements = values;
	*elements = CFBridgingRetain(values);
	return device->queue.step == COHIDCopyElements ? kIOReturnError : kIOReturnSuccess;
}

static IOHIDQueueInterface **COTestAllocate(void *context)
{
	COTestQueue *queue = &((COTestDevice *)context)->queue;
	return queue->step == COHIDAllocate ? NULL : &queue->methods;
}

static IOReturn COTestCreate(void *context, uint32_t flags, uint32_t depth)
{
	return ((COTestQueue *)context)->step == COHIDCreate ? kIOReturnError : kIOReturnSuccess;
}

static IOReturn COTestAdd(void *context, IOHIDElementCookie cookie, uint32_t flags)
{
	return ((COTestQueue *)context)->step == COHIDAddElement ? kIOReturnError : kIOReturnSuccess;
}

static void COTestReleaseSource(const void *context) { ((COTestQueue *)context)->sourceReleases++; }
static void COTestPerform(void *context) {}

static IOReturn COTestSource(void *context, CFRunLoopSourceRef *source)
{
	COTestQueue *queue = context;
	CFRunLoopSourceContext info = {.info = queue, .release = COTestReleaseSource, .perform = COTestPerform};
	queue->source = *source = CFRunLoopSourceCreate(NULL, 0, &info);
	return queue->step == COHIDSource ? kIOReturnError : kIOReturnSuccess;
}

static IOReturn COTestCallout(void *context, IOHIDCallbackFunction callback, void *target, void *refcon)
{
	COTestQueue *queue = context;
	queue->target = target;
	return queue->step == COHIDCallout ? kIOReturnError : kIOReturnSuccess;
}

static IOReturn COTestStart(void *context)
{
	COTestQueue *queue = context;
	if (queue->step == COHIDCancelDuringStart) [(__bridge HIDRemoteControlDevice *)queue->target stopListening:nil];
	return queue->step == COHIDStart ? kIOReturnError : kIOReturnSuccess;
}

static IOReturn COTestStop(void *context) { ((COTestQueue *)context)->stops++; return kIOReturnSuccess; }
static IOReturn COTestDispose(void *context) { ((COTestQueue *)context)->disposals++; return kIOReturnSuccess; }
static ULONG COTestReleaseQueue(void *context) { ((COTestQueue *)context)->releases++; return 0; }
static IOReturn COTestClose(void *context) { ((COTestDevice *)context)->closes++; return kIOReturnSuccess; }
static ULONG COTestReleaseDevice(void *context) { ((COTestDevice *)context)->releases++; return 0; }

@interface HIDRemoteControlDevice (TestAvailability)
- (void)remoteControlAvailable:(NSNotification *)notification;
@end

@interface COTestRemote : HIDRemoteControlDevice
@property(nonatomic) COTestDevice *device;
@end

@implementation COTestRemote
+ (BOOL)isRemoteAvailable { return YES; }
+ (void)sendRequestForRemoteControlNotification {}
+ (void)sendFinishedNotifcationForAppIdentifier:(NSString *)identifier {}
- (IOHIDDeviceInterface122 **)createDeviceInterface
{
	static IOHIDDeviceInterface122 deviceMethods = {
		.open = COTestOpen, .close = COTestClose, .Release = COTestReleaseDevice,
		.copyMatchingElements = COTestCopyElements, .allocQueue = COTestAllocate
	};
	static IOHIDQueueInterface queueMethods = {
		.create = COTestCreate, .addElement = COTestAdd, .createAsyncEventSource = COTestSource,
		.setEventCallout = COTestCallout, .start = COTestStart, .stop = COTestStop,
		.dispose = COTestDispose, .Release = COTestReleaseQueue
	};
	_device->methods = &deviceMethods;
	_device->queue.methods = &queueMethods;
	return &_device->methods;
}
@end

@interface HIDRemoteControlDeviceTests : XCTestCase
@end

@implementation HIDRemoteControlDeviceTests

- (void)testEachFailureAndCancellationReleasesOnlyAcquiredResources
{
	for (COHIDStep step = COHIDOpen; step < COHIDSuccess; step++) {
		COTestDevice device = {.queue.step = step};
		@autoreleasepool {
			COTestRemote *remote = [[COTestRemote alloc] initWithDelegate:nil];
			remote.device = &device;
			[remote startListening:nil];
			XCTAssertFalse(remote.isListeningToRemote, @"step %ld", (long)step);
			XCTAssertEqual(device.releases, 1, @"step %ld", (long)step);
			[remote stopListening:nil];
			[remote stopListening:nil];
		}
		XCTAssertNil(device.elements);
		XCTAssertEqual(device.releases, 1);
		XCTAssertEqual(device.closes, step > COHIDBusy);
		XCTAssertEqual(device.queue.releases, step > COHIDAllocate);
		XCTAssertEqual(device.queue.disposals, step > COHIDCreate);
		XCTAssertEqual(device.queue.sourceReleases, step >= COHIDSource);
		XCTAssertEqual(device.queue.stops, step == COHIDCancelDuringStart);
	}
}

- (void)testStoppingWhileBusyCancelsTheRetryAndIgnoresLateNotifications
{
	COTestDevice device = {.queue.step = COHIDBusy};
	COTestRemote *remote = [[COTestRemote alloc] initWithDelegate:nil];
	remote.device = &device;
	[remote startListening:nil];
	[remote startListening:nil];
	XCTAssertEqual(device.opens, 1);
	XCTAssertEqual(device.releases, 1);
	[remote stopListening:nil];
	device.queue.step = COHIDSuccess;
	[remote remoteControlAvailable:nil];
	XCTAssertEqual(device.opens, 1);
	XCTAssertFalse(remote.isListeningToRemote);
	[remote startListening:nil];
	XCTAssertTrue(remote.isListeningToRemote);
	[remote stopListening:nil];
	[remote stopListening:nil];
	XCTAssertEqual(device.releases, 2);
	XCTAssertEqual(device.closes, 1);
	XCTAssertEqual(device.queue.stops, 1);
	XCTAssertEqual(device.queue.disposals, 1);
	XCTAssertEqual(device.queue.releases, 1);
	XCTAssertEqual(device.queue.sourceReleases, 1);
}

- (void)testAvailabilityRetriesOnceAndDeallocationStopsTheQueue
{
	COTestDevice device = {.queue.step = COHIDBusy};
	__weak COTestRemote *weakRemote;
	@autoreleasepool {
		COTestRemote *remote = [[COTestRemote alloc] initWithDelegate:nil];
		weakRemote = remote;
		remote.device = &device;
		[remote startListening:nil];
		device.queue.step = COHIDSuccess;
		[remote remoteControlAvailable:nil];
		[remote remoteControlAvailable:nil];
		[remote startListening:nil];
		XCTAssertEqual(device.opens, 2);
		XCTAssertTrue(remote.isListeningToRemote);
		XCTAssertTrue(CFRunLoopContainsSource(CFRunLoopGetCurrent(), device.queue.source, kCFRunLoopDefaultMode));
		XCTAssertTrue(CFRunLoopContainsSource(CFRunLoopGetCurrent(), device.queue.source, (__bridge CFStringRef)NSModalPanelRunLoopMode));
	}
	XCTAssertNil(weakRemote);
	XCTAssertEqual(device.queue.sourceReleases, 1);
	XCTAssertEqual(device.queue.stops, 1);
	XCTAssertEqual(device.releases, 2);
}

@end
