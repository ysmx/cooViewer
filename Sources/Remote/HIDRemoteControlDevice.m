/*****************************************************************************
 * HIDRemoteControlDevice.m
 * RemoteControlWrapper
 *
 * Created by Martin Kahr on 11.03.06 under a MIT-style license. 
 * Copyright (c) 2006 martinkahr.com. All rights reserved.
 *
 * Permission is hereby granted, free of charge, to any person obtaining a 
 * copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation
 * the rights to use, copy, modify, merge, publish, distribute, sublicense,
 * and/or sell copies of the Software, and to permit persons to whom the
 * Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included
 * in all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL 
 * THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 * THE SOFTWARE.
 *
 *****************************************************************************/

#import "HIDRemoteControlDevice.h"

#import <IOKit/IOKitLib.h>
#import <IOKit/IOCFPlugIn.h>
#import <IOKit/hid/IOHIDKeys.h>

typedef struct {
	IOHIDDeviceInterface122 **device;
	IOHIDQueueInterface **queue;
	CFRunLoopSourceRef source;
	BOOL opened;
	BOOL created;
	BOOL started;
} COHIDConnection;

static void COReleaseHIDConnection(COHIDConnection connection) {
	if (connection.source) {
		CFRunLoopSourceInvalidate(connection.source);
		CFRelease(connection.source);
	}
	if (connection.queue) {
		if (connection.started) (*connection.queue)->stop(connection.queue);
		if (connection.created) (*connection.queue)->dispose(connection.queue);
		(*connection.queue)->Release(connection.queue);
	}
	if (connection.device) {
		if (connection.opened) (*connection.device)->close(connection.device);
		(*connection.device)->Release(connection.device);
	}
}

@interface HIDRemoteControlDevice () {
	COHIDConnection connection;
	BOOL opening;
	BOOL waitingForRemote;
}
@end

@implementation HIDRemoteControlDevice

// This class acts as an abstract base class - therefore subclasses have to override this method
+ (const char*) remoteControlDeviceName {
	return "";
}

+ (BOOL) isRemoteAvailable {	
	io_object_t hidDevice = [self findRemoteDevice];
	if (hidDevice != 0) {
		IOObjectRelease(hidDevice);
		return YES;
	} else {
		return NO;		
	}
}

+ (io_object_t) findRemoteDevice {
	CFMutableDictionaryRef match = IOServiceMatching([self remoteControlDeviceName]);
	return match ? IOServiceGetMatchingService(CORemoteMainPort(), match) : IO_OBJECT_NULL;
}

- (id) initWithDelegate: (id) _remoteControlDelegate {
	self = [super initWithDelegate:_remoteControlDelegate];
	if (!self) return nil;
	if (![[self class] isRemoteAvailable]) {
		[self release];
		return nil;
	}
	openInExclusiveMode = YES;
	cookieToButtonMapping = [[NSMutableDictionary alloc] init];
	[self setCookieMappingInDictionary:cookieToButtonMapping];
	for (NSNumber *identifier in [cookieToButtonMapping objectEnumerator]) {
		supportedButtonEvents |= [identifier intValue];
	}
	return self;
}

- (void) dealloc {
	[self closeRemoteControlDevice:YES];
	[cookieToButtonMapping release];
	[super dealloc];
}

- (void) sendRemoteButtonEvent: (RemoteControlEventIdentifier) event pressedDown: (BOOL) pressedDown {
	[delegate sendRemoteButtonEvent: event pressedDown: pressedDown remoteControl:self];
}

- (void) setCookieMappingInDictionary: (NSMutableDictionary*) aCookieToButtonMapping {
	(void)aCookieToButtonMapping;
}
- (int) remoteIdSwitchCookie {
	return 0;
}

- (BOOL) sendsEventForButtonIdentifier: (RemoteControlEventIdentifier) identifier {
	return (supportedButtonEvents & identifier) == identifier;
}
	
- (BOOL) isListeningToRemote {
	return connection.started;
}

- (void) setListeningToRemote: (BOOL) value {
	if (value == NO) {
		[self stopListening:self];
	} else {
		[self startListening:self];
	}
}

- (BOOL) isOpenInExclusiveMode {
	return openInExclusiveMode;
}
- (void) setOpenInExclusiveMode: (BOOL) value {
	openInExclusiveMode = value;
}

- (BOOL) processesBacklog {
	return processesBacklog;
}
- (void) setProcessesBacklog: (BOOL) value {
	processesBacklog = value;
}

- (void) openRemoteControlDevice {
	if (opening || waitingForRemote || connection.started) return;

	// Publish the connection only after start succeeds. A stop during setup
	// cancels the attempt without tearing down an IOKit call in progress.
	opening = YES;
	COHIDConnection pending = {0};
	pending.device = [self createDeviceInterface];
	IOReturn result = kIOReturnNoDevice;
	if (opening && pending.device) {
		IOHIDOptionsType mode = [self isOpenInExclusiveMode] ? kIOHIDOptionsTypeSeizeDevice : kIOHIDOptionsTypeNone;
		result = (*pending.device)->open(pending.device, mode);
		pending.opened = result == kIOReturnSuccess;
		if (opening && pending.opened) pending.started = [self startEventQueue:&pending];
	}

	if (opening && pending.started) {
		connection = pending;
		CFRunLoopAddSource(CFRunLoopGetCurrent(), connection.source, kCFRunLoopDefaultMode);
		CFRunLoopAddSource(CFRunLoopGetCurrent(), connection.source, (CFStringRef)NSModalPanelRunLoopMode);
	} else {
		COReleaseHIDConnection(pending);
	}
	BOOL wait = opening && result == kIOReturnExclusiveAccess;
	opening = NO;
	if (wait) {
		waitingForRemote = YES;
		[[NSDistributedNotificationCenter defaultCenter] addObserver:self selector:@selector(remoteControlAvailable:)
			name:FINISHED_USING_REMOTE_CONTROL_NOTIFICATION object:nil];
		[[self class] sendRequestForRemoteControlNotification];
	}
}

- (void) closeRemoteControlDevice: (BOOL) shallSendNotifications {
	opening = NO;
	[self cancelRemoteWait];
	COHIDConnection previous = connection;
	connection = (COHIDConnection){0};
	COReleaseHIDConnection(previous);
	if (previous.started && shallSendNotifications && [self isOpenInExclusiveMode]) {
		[[self class] sendFinishedNotifcationForAppIdentifier:nil];
	}
}

- (IBAction) startListening: (id) sender {
	(void)sender;
	if (opening || waitingForRemote || connection.started) return;
	[self willChangeValueForKey:@"listeningToRemote"];
	[self openRemoteControlDevice];
	[self didChangeValueForKey:@"listeningToRemote"];
}

- (IBAction) stopListening: (id) sender {
	(void)sender;
	BOOL listening = [self isListeningToRemote];
	if (listening) [self willChangeValueForKey:@"listeningToRemote"];
	[self closeRemoteControlDevice:YES];
	if (listening) [self didChangeValueForKey:@"listeningToRemote"];
}

- (NSDictionary*) cookieToButtonMapping {
	return cookieToButtonMapping;
}

- (NSString*) validCookieSubstring: (NSString*) cookieString {
	if (cookieString == nil || [cookieString length] == 0) return nil;
	NSEnumerator* keyEnum = [[self cookieToButtonMapping] keyEnumerator];
	NSString* key;
	
	// find the best match
	while( (key = [keyEnum nextObject]) ) {
		NSRange range = [cookieString rangeOfString:key];
		if (range.location == 0) return key; 
	}
	return nil;
}

- (void) handleEventWithCookieString: (NSString*) cookieString sumOfValues: (SInt32) sumOfValues {
	/*
	if (previousRemainingCookieString) {
		cookieString = [previousRemainingCookieString stringByAppendingString: cookieString];
		NSLog(@"New cookie string is %@", cookieString);
		[previousRemainingCookieString release], previousRemainingCookieString=nil;							
	}*/
	if (cookieString == nil || [cookieString length] == 0) return;
			
	NSNumber* buttonId = [[self cookieToButtonMapping] objectForKey: cookieString];
	if (buttonId != nil) {
		[self sendRemoteButtonEvent: [buttonId intValue] pressedDown: (sumOfValues>0)];
	} else {
		// let's see if this is the first event after a restart of the OS. 
		// In this case the event has a prefix that we can ignore and we just get the down event but no up event
		NSEnumerator* keyEnum = [[self cookieToButtonMapping] keyEnumerator];
		NSString* key;
		while( (key = [keyEnum nextObject]) ) {
			NSRange range = [cookieString rangeOfString:key];
			if (range.location != NSNotFound && range.location > 0) {
				buttonId = [[self cookieToButtonMapping] objectForKey: key];
				if (buttonId != nil) {
					[self sendRemoteButtonEvent: [buttonId intValue] pressedDown: YES];
					[self sendRemoteButtonEvent: [buttonId intValue] pressedDown: NO];
					return;
				}				
				return;
			}
		}					
		
		// let's see if a number of events are stored in the cookie string. this does
		// happen when the main thread is too busy to handle all incoming events in time.
		NSString* subCookieString;
		NSString* lastSubCookieString=nil;
		while( (subCookieString = [self validCookieSubstring: cookieString]) ) {
			cookieString = [cookieString substringFromIndex: [subCookieString length]];
			lastSubCookieString = subCookieString;
			if (processesBacklog) [self handleEventWithCookieString: subCookieString sumOfValues:sumOfValues];
		}
		if (processesBacklog == NO && lastSubCookieString != nil) {
			// process the last event of the backlog and assume that the button is not pressed down any longer.
			// The events in the backlog do not seem to be in order and therefore (in rare cases) the last event might be 
			// a button pressed down event while in reality the user has released it. 
			// NSLog(@"processing last event of backlog");
			[self handleEventWithCookieString: lastSubCookieString sumOfValues:0];
		}
		if ([cookieString length] > 0) {
			NSLog(@"Unknown button for cookiestring %@", cookieString);
		}		
	}
}

- (void)cancelRemoteWait {
	if (!waitingForRemote) return;
	waitingForRemote = NO;
	[[NSDistributedNotificationCenter defaultCenter] removeObserver:self
		name:FINISHED_USING_REMOTE_CONTROL_NOTIFICATION object:nil];
}

- (void)remoteControlAvailable:(NSNotification *)notification {
	(void)notification;
	if (!waitingForRemote) return;
	[self cancelRemoteWait];
	[self startListening:self];
}

- (void)drainQueue:(IOHIDQueueInterface **)queue {
	if (!queue || connection.queue != queue) return;
	NSMutableString *cookieString = [NSMutableString string];
	SInt32 sumOfValues = 0;
	AbsoluteTime zeroTime = {0, 0};
	while (connection.queue == queue) {
		IOHIDEventStruct event = {0};
		if ((*queue)->getNextEvent(queue, &event, zeroTime, 0) != kIOReturnSuccess) break;
		if (event.elementCookie != 5) {
			sumOfValues += event.value;
			[cookieString appendFormat:@"%u_", event.elementCookie];
		}
		free(event.longValue);
	}
	[self handleEventWithCookieString:cookieString sumOfValues:sumOfValues];
}

static void QueueCallbackFunction(void *target, IOReturn result, void *refcon, void *sender) {
	(void)sender;
	if (result != kIOReturnSuccess) return;
	@autoreleasepool {
		[(HIDRemoteControlDevice *)target drainQueue:refcon];
	}
}

- (IOHIDDeviceInterface122 **)createDeviceInterface {
	io_object_t service = [[self class] findRemoteDevice];
	if (!service) return NULL;
	IOCFPlugInInterface **plugin = NULL;
	SInt32 score = 0;
	IOReturn result = IOCreatePlugInInterfaceForService(service, kIOHIDDeviceUserClientTypeID,
		kIOCFPlugInInterfaceID, &plugin, &score);
	IOObjectRelease(service);
	if (!plugin) return NULL;

	IOHIDDeviceInterface122 **device = NULL;
	if (result == kIOReturnSuccess) {
		HRESULT status = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOHIDDeviceInterfaceID122), (LPVOID)&device);
		if (status != S_OK && device) {
			(*device)->Release(device);
			device = NULL;
		}
	}
	(*plugin)->Release(plugin);
	return device;
}

- (BOOL)addElementsToQueue:(IOHIDQueueInterface **)queue device:(IOHIDDeviceInterface122 **)device {
	CFArrayRef elements = NULL;
	IOReturn result = (*device)->copyMatchingElements(device, NULL, &elements);
	BOOL added = NO;
	if (result == kIOReturnSuccess) {
		// Collections and duplicate elements may be present but cannot be queued.
		for (NSDictionary *element in (NSArray *)elements) {
			NSNumber *cookie = element[@kIOHIDElementCookieKey];
			if (![cookie isKindOfClass:[NSNumber class]] || CFGetTypeID(cookie) != CFNumberGetTypeID()) continue;
			if (![element[@kIOHIDElementUsageKey] isKindOfClass:[NSNumber class]] ||
				![element[@kIOHIDElementUsagePageKey] isKindOfClass:[NSNumber class]]) continue;
			if ((*queue)->addElement(queue, cookie.unsignedIntValue, 0) == kIOReturnSuccess) added = YES;
		}
	}
	if (elements) CFRelease(elements);
	return added;
}

- (BOOL)startEventQueue:(COHIDConnection *)pending {
	IOHIDQueueInterface **queue = (*pending->device)->allocQueue(pending->device);
	pending->queue = queue;
	if (!queue || !opening) return NO;
	pending->created = (*queue)->create(queue, 0, 12) == kIOReturnSuccess;
	if (!pending->created || !opening || ![self addElementsToQueue:queue device:pending->device]) return NO;
	if (!opening || (*queue)->createAsyncEventSource(queue, &pending->source) != kIOReturnSuccess || !pending->source) return NO;
	if (!opening || (*queue)->setEventCallout(queue, QueueCallbackFunction, self, queue) != kIOReturnSuccess) return NO;
	return opening && (*queue)->start(queue) == kIOReturnSuccess;
}

@end
