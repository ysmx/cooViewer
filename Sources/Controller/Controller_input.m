#import "COInputInternal.h"
#import "cooViewer-Swift.h"
#import "CustomWindow.h"
#import "CustomImageView.h"
#import "PreferenceController.h"
#import "COPositionKeyboard.h"
#import <Carbon/Carbon.h>
#import <IOKit/pwr_mgt/IOPMLib.h>

@interface Controller (RemoteInput)
- (void)timeredRemoteButtonEvent:(NSString *)characters repeating:(BOOL)repeating;
@end

@implementation Controller (Input)

+ (void)co_performMenuAction:(SEL)action inMenu:(NSMenu *)rootMenu
{
	// A translated title or a change of key window must not change the command.
	for (NSMenuItem *parent in rootMenu.itemArray) {
		NSMenu *menu = parent.submenu;
		for (NSMenuItem *item in menu.itemArray) {
			if (item.action != action) continue;
			[menu update];
			NSInteger index = [menu indexOfItem:item];
			if (index >= 0 && item.isEnabled) [menu performActionForItemAtIndex:index];
			return;
		}
	}
}

#pragma mark action

static BOOL COIgnoresKeyRepeat(NSInteger action)
{
	// Holding a position key must not toggle reader controls after the grid closes.
	return COIsBookNavigation(action) ||
		action == COViewerRememberPosition || action == COViewerSwitchback ||
		action == 10 || action == 11 || action == 12 || action == 18 || action == 19 ||
		action == 20 || action == 34 || action == 42;
}

- (void)cancelRemoteInput
{
	[remoteControlBehavior cancelPendingEvents];
	[remoteRepeatTimer invalidate];
	remoteRepeatTimer = nil;
}

- (BOOL)shouldReceiveRemoteInput
{
	return [prefController isRecordingRemote] || (!NSApp.modalWindow &&
		![[NSRunLoop currentRunLoop].currentMode isEqualToString:NSModalPanelRunLoopMode]);
}

- (void)remoteButton:(RemoteControlEventIdentifier)buttonIdentifier pressedDown: (BOOL) pressedDown clickCount: (unsigned int)clickCount
{
	if (![self shouldReceiveRemoteInput]) {
		[self cancelRemoteInput];
		return;
	}
	if (!pressedDown && [remoteRepeatTimer.userInfo unsignedIntValue] != buttonIdentifier) return;
	[remoteRepeatTimer invalidate];
	remoteRepeatTimer = nil;
	if (!pressedDown) {
		return;
	}
	// This assertion expires with the system display timer. Reuse its ID
	// across consecutive presses as required by IOPM.
	static IOPMAssertionID activity = kIOPMNullAssertionID;
	if (IOPMAssertionDeclareUserActivity(CFSTR("cooViewer remote input"), kIOPMUserActiveLocal, &activity) != kIOReturnSuccess)
		activity = kIOPMNullAssertionID;
	
    unichar character = buttonIdentifier;
	switch(buttonIdentifier) {
		case kRemoteButtonRight_Hold:
			character = kRemoteButtonRight;
			break;	
		case kRemoteButtonLeft_Hold:
			character = kRemoteButtonLeft;
			break;			
		case kRemoteButtonPlus_Hold:
			character = kRemoteButtonPlus;
			break;				
		case kRemoteButtonMinus_Hold:
			character = kRemoteButtonMinus;
			break;				
		case kRemoteButtonPlay_Hold:
			character = kRemoteButtonPlay;
			break;			
		case kRemoteButtonMenu_Hold:
			character = kRemoteButtonMenu;
			break;
		default:
			break;
	}
	NSString *characters = [NSString stringWithCharacters:&character length:1];
	
	if ([prefController isRecordingRemote]) {
		[prefController recordRemote:characters];
		return;
	}
	if (!window.isKeyWindow && self.displayActions.surface == COInputReader) return;
	if (character != buttonIdentifier) {
		remoteRepeatTimer = [NSTimer scheduledTimerWithTimeInterval:0.1 target:self
			selector:@selector(repeatRemoteButton:) userInfo:@(buttonIdentifier) repeats:YES];
	}
	[self timeredRemoteButtonEvent:characters repeating:NO];
}

- (void)repeatRemoteButton:(NSTimer *)repeatTimer
{
	if (repeatTimer != remoteRepeatTimer) return;
	if (![self shouldReceiveRemoteInput]) { [self cancelRemoteInput]; return; }
	unichar key = [repeatTimer.userInfo unsignedIntValue] >> EVENT_TO_HOLD_EVENT_OFFSET;
	[self timeredRemoteButtonEvent:[NSString stringWithCharacters:&key length:1] repeating:YES];
}

- (void)readerRemoteAction:(NSString *)characters repeating:(BOOL)repeating
{
	if (!characters.length) return;
	BOOL slideshow = [self beginViewerInputStoppingSlideshow:YES];
	[self dispatchKey:[characters characterAtIndex:0] mod:100 slideshow:slideshow repeating:repeating];
}

- (unichar)availablePositionKey:(unichar)key
{
	if (!key) return 0;
	int layer = [ViewerActionResolver layerForKind:InputTriggerKindKeyboard mode:self.fitScreenMode];
	NSArray *mode = layer == 1 ? keyArrayMode2 : (layer == 2 ? keyArrayMode3 : nil);
	for (NSArray *bindings in @[mode ?: @[], keyArray ?: @[]]) {
		ViewerActionResolution *binding = [ViewerActionResolver resolveKeyActionWithCharacter:key modifier:0 bindings:bindings
			readFromLeft:self.readFromLeft surface:InputTriggerKindKeyboard];
		if (binding && !(self.isBookShelf && key == 'l' && binding.action == 34)) return 0;
	}
	return key;
}

unsigned short COShelfKeyCode(COShelfSlot slot)
{
	switch (slot) {
		case COShelfFarLeft: return kVK_ANSI_H;
		case COShelfLeft: return kVK_ANSI_J;
		case COShelfCenter: return kVK_ANSI_K;
		case COShelfRight: return kVK_ANSI_L;
		case COShelfFarRight: return kVK_ANSI_Semicolon;
		default: return USHRT_MAX;
	}
}

- (unichar)positionKeyForShelfSlot:(COShelfSlot)slot
{
	if (slot < 0 || (self.isBookShelf && slot >= self.shelfColumns)) return 0;
	unsigned short code = COShelfKeyCode(slot);
	return [self availablePositionKey:[self.positionKeyboard characterForCode:code]];
}

- (unichar)positionKeyForDisplayedImageAtIndex:(int)index
{
	if (self.isBookShelf)
		return [imageView visibleShelfIndexForSlot:index] < 0 ? 0 : [self positionKeyForShelfSlot:index];
	if (![self displayedPositionAtIndex:index].cover) return 0;
	return [self positionKeyForShelfSlot:[imageView slotForSpreadImage:index]];
}

- (BOOL)handleCoverPositionKey:(NSEvent *)event
{
	unsigned short code = event.keyCode;
	BOOL shelf = self.isBookShelf;
	int last = shelf ? self.shelfColumns - 1 : (self.hasSecondImage ? 1 : 0);
	for (int index = 0; index <= last; index++) {
		COShelfSlot slot = shelf ? index : [imageView slotForSpreadImage:index];
		if (COShelfKeyCode(slot) != code || !(shelf ? [self positionKeyForShelfSlot:slot] :
			[self positionKeyForDisplayedImageAtIndex:index])) continue;
		if (!event.isARepeat) {
			COReadingPosition *position = [self displayedPositionAtIndex:index];
			[self.readerActions openReaderPosition:position];
		}
		return YES;
	}
	return NO;
}

- (void)readerKeyAction:(NSEvent *)sender
{
	if (![self acceptKeyEvent:sender surface:COInputReader]) return;
	NSString *characters = [sender charactersIgnoringModifiers];
	if (!characters.length) return;
	unichar character = [characters characterAtIndex:0];
	BOOL slideshow = [self beginViewerInputStoppingSlideshow:YES];
	
	if ([[NSCharacterSet decimalDigitCharacterSet] characterIsMember:character]){
		if ([imageView pageMover]) {
			[imageView appendPageDigit:[characters intValue]];
			return;
		}
	} else if (character == 0x1B) {
		[self.readerActions cancelOrClose];
		return;
	} else if (character == NSDeleteCharacter || character == NSBackspaceCharacter) {
		character = [ViewerActionResolver keyboardCode:character surface:InputTriggerKindKeyboard];
		if ([imageView pageMover]) {
			[imageView deletePageDigit];
			return;
		}
	} 
	
	unsigned int cMod = [ViewerActionResolver keyboardMask:sender.modifierFlags code:character];
	if (!cMod && ![imageView pageMover] && [self handleCoverPositionKey:sender]) return;
	if (cMod == COKeyModifierCommand && character == 'w') {
		[self.readerActions performAction:46 repeating:NO];
		return;
	}
	if (![imageView pageMover] &&
		(character == NSCarriageReturnCharacter || character == NSEnterCharacter) &&
		(cMod == 0 || cMod == COKeyModifierNumeric)) {
		if (sender.isARepeat || [self.readerActions performAction:COViewerOpenSelectedItem repeating:NO]) return;
	}
	
	[self dispatchKey:character mod:cMod slideshow:slideshow repeating:sender.isARepeat];
}

- (void)dispatchKey:(unichar)character mod:(int)cMod slideshow:(BOOL)slideshow repeating:(BOOL)repeating
{
	InputTriggerKind kind = cMod == 100 ? InputTriggerKindRemote : InputTriggerKindKeyboard;
	[ViewerActionResolver searchKind:kind mode:self.fitScreenMode modifier:cMod visit:^BOOL(int layer, int modifier) {
		return [self getKeyAction:character mod:modifier mode:layer slideshow:slideshow repeating:repeating];
	}];
}

- (BOOL)getKeyAction:(unichar)character mod:(int)cMod mode:(int)mode slideshow:(BOOL)slideshow
{
	return [self getKeyAction:character mod:cMod mode:mode slideshow:slideshow repeating:NO];
}

- (BOOL)getKeyAction:(unichar)character mod:(int)cMod mode:(int)mode slideshow:(BOOL)slideshow repeating:(BOOL)repeating
{
	NSArray *bindings = nil;
	switch (mode) {
		case 0:
			bindings = keyArray;
			break;
		case 1:
			bindings = keyArrayMode2;
			break;
		case 2:
			bindings = keyArrayMode3;
			break;
		default:break;
	}
	ViewerActionResolution *resolution = [ViewerActionResolver resolveKeyActionWithCharacter:character
		modifier:cMod bindings:bindings ?: @[] readFromLeft:self.displayContext.readFromLeft surface:InputTriggerKindKeyboard];
	if (!resolution) return NO;
	if (!resolution.executable) return YES;
	if (repeating && COIgnoresKeyRepeat(resolution.action)) return YES;
	[self performViewerAction:resolution.action binding:resolution.binding slideshow:slideshow repeating:repeating];
	return YES;
}

- (IBAction)performViewerMenuAction:(NSMenuItem *)sender
{
	NSEvent *event = NSApp.currentEvent;
	id<COViewerActions> target = self.displayActions;
	BOOL repeating = event.type == NSEventTypeKeyDown && event.isARepeat;
	if (event.type == NSEventTypeKeyDown && (![self acceptKeyEvent:event surface:target.surface] ||
		(repeating && COIgnoresKeyRepeat(sender.tag)))) return;
	[self beginViewerInputStoppingSlideshow:YES];
	[target performAction:(int)sender.tag repeating:repeating];
}

- (void)performViewerAction:(int)action binding:(NSDictionary *)binding slideshow:(BOOL)slideshow repeating:(BOOL)repeating
{
	[self.displayActions performAction:action binding:binding slideshow:slideshow repeating:repeating];
}

- (void)dispatchMouseEvent:(NSEvent *)event kind:(InputTriggerKind)kind button:(int)button modifier:(int)modifier
{
	id<COReaderActions> target = self.readerActions;
	if (!target) return;
	[self beginViewerInputStoppingSlideshow:kind == InputTriggerKindClick];
	NSRect bounds = kind == InputTriggerKindClick ? window.contentView.frame : imageView.frame;
	NSRect forward, back;
	NSDivideRect(bounds, &forward, &back, NSWidth(bounds) / 2, target.context.readFromLeft ? NSMaxXEdge : NSMinXEdge);
	BOOL advances = NSPointInRect(event.locationInWindow, forward);
	// Context menus run a nested event loop. Keep both the original hit and
	// its owner until tracking ends, even if a different book has arrived.
	COReadingPosition *previous = pointerPosition;
	id<COReaderActions> previousTarget = pointerActions;
	pointerPosition = [[imageView positionForEvent:event] retain];
	pointerActions = [target retain];
	[ViewerActionResolver searchKind:kind mode:self.fitScreenMode modifier:modifier visit:^BOOL(int layer, int mask) {
		return [self getMouseAction:button mod:mask mode:layer left:advances];
	}];
	[pointerPosition release];
	[pointerActions release];
	pointerPosition = previous;
	pointerActions = previousTarget;
}

- (void)mouseAction:(NSEvent *)event
{
	[self dispatchMouseEvent:event kind:InputTriggerKindClick button:[ViewerActionResolver mouseButton:event]
		modifier:[ViewerActionResolver clickMask:event]];
}

- (void)multiTouchAction:(NSEvent *)event action:(int)action
{
	int button = action >= 0 && action <= 7 ? (action + 1) * 1000 : 0;
	[self dispatchMouseEvent:event kind:InputTriggerKindMultiTouch button:button modifier:[ViewerActionResolver mouseMask:event]];
}

- (void)gestureAction:(NSEvent *)event moved:(int)moved
{
	int modifier = [ViewerActionResolver mouseMask:event];
	if (moved >= 0 && moved <= 3) modifier += (moved + 2) * 100;
	[self dispatchMouseEvent:event kind:InputTriggerKindDirectionalDrag button:[ViewerActionResolver mouseButton:event] modifier:modifier];
}

- (BOOL)getMouseAction:(int)button mod:(int)cMod mode:(int)mode left:(BOOL)forward
{
	NSArray *bindings = mode == 0 ? mouseArray : mode == 1 ? mouseArrayMode2 : mode == 2 ? mouseArrayMode3 : nil;
	id<COViewerActions> target = pointerActions ?: self.displayActions;
	ViewerActionResolution *resolution = [ViewerActionResolver resolveMouseActionWithButton:button
		modifier:cMod bindings:bindings ?: @[] readFromLeft:target.context.readFromLeft];
	if (!resolution) return NO;
	if (resolution.executable)
		[target performMouseAction:resolution.action binding:resolution.binding forward:forward
			primaryClick:button == 0 && !cMod position:pointerPosition];
	return YES;
}

- (IBAction)contextAction:(id)sender
{
	id<COReaderActions> target = pointerActions ?: self.readerActions;
	if (!target.current) return;
	[target performContextAction:(int)[sender tag] position:pointerPosition slideshow:[self stopSlideshow]];
}

- (void)wheelAction:(NSEvent*)event
{
	id<COReaderActions> target = self.readerActions;
	if (!target) return;
	[self stopSlideshow];

	if (self.fitScreenMode > 0) {
		switch (self.canScrollMode) {
			case 0:
				[imageView scrollTo:NSMakePoint(([event deltaX]*10),([event deltaY]*10*-1))];
				return;
			case 1:
				if (![imageView scrollTo:NSMakePoint(([event deltaX]*10),([event deltaY]*10*-1))]) {
					return;
				} else {
					if ([event deltaY] < 0) {
						[imageView next];
					} else if ([event deltaY] > 0) {
						[imageView prev];
					}
				}
				return;
			case 2:
				if (![imageView scrollTo:NSMakePoint(([event deltaX]*10),([event deltaY]*10*-1))]) {
					return;
				} else {
					if ([event deltaY] < 0) {
						[target performAction:27 repeating:NO];
					} else if ([event deltaY] > 0) {
						[target performAction:26 repeating:NO];
					}
				}
				return;
			case 3:
				break;
			default:break;
		}
	}
	
	CGFloat delta = event.deltaY;
	if (wheelTimer || delta == 0 || fabs(delta) < wheelSensitivity || wheelSensitivity == 0) return;
	wheelTimer = [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
		if (timer != wheelTimer) return;
		wheelTimer = nil;
		if (!target.current) return;
		[self beginViewerInputStoppingSlideshow:NO];
		[target performAction:delta < 0 ? 0 : 1 repeating:NO];
	}];
}
@end
