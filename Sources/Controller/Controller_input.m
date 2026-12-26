#import "Controller.h"
#import "cooViewer-Swift.h"
#import "CustomWindow.h"
#import "BookmarkController.h"
#import "CustomImageView.h"
#import "AccessoryView.h"
#import "FullImagePanel.h"
#import "FullImageView.h"
#import "ThumbnailController.h"
#import "PreferenceController.h"
#import "COPositionKeyboard.h"
#import <Carbon/Carbon.h>
#import <IOKit/pwr_mgt/IOPMLib.h>

@interface Controller (SortPrivate)
- (NSArray *)mappedShelfBookmarks:(NSArray *)bookmarks loader:(COImageLoader *)loader;
- (BOOL)commitBookmarkList:(NSArray *)displayed folder:(COFolderGrid *)folder;
- (NSDictionary *)shelfItemForPosition:(COReadingPosition *)position;
- (void)useSavedBookOrderDescending:(BOOL)descending;
- (BOOL)co_sortModeSupportsDescending:(int)mode;
- (void)trashPosition:(COReadingPosition *)position;
- (void)showOriginal:(COReadingPosition *)position onRight:(BOOL)right;
@end

@interface Controller (ViewerPageNavigationHostConformance) <ViewerPageNavigationHost>
@end
@implementation Controller (ViewerPageNavigationHostConformance)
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

- (void)co_performPageUp
{
	[imageView scrollUp];
}

- (void)co_performPageDown
{
	[imageView scrollDown];
}

- (void)co_performPageUpAndPrevPage
{
	if (![imageView prev]) return;
	useComposedImage = NO;
	[self moveBackwardHalfStep:NO scrollToEnd:prevPageMode == 1];
}

- (void)co_performPageDownAndNextPage
{
	if ([imageView next] == YES) {
		[self co_performNextPage];
	}
}

- (void)co_performScrollToTop
{
	[imageView scrollToTop];
}

- (void)co_performScrollToEnd
{
	[imageView scrollToLast];
}

- (void)co_performScrollWithValue:(int)value dx:(int)dx dy:(int)dy
{
	[imageView scrollTo:[ViewerScrollDelta pointWithValue:value dx:dx dy:dy]];
}

- (void)co_performFitScreenTransition:(int)direction
{
	[self setPageTextField];
	NSNumber *target = [ViewerFitScreenTransition targetWithCurrent:fitScreenMode direction:(ViewerFitScreenDirection)direction];
	if (!target) return;
	switch ([target intValue]) {
		case 0:
			[self fitToScreen:nil];
			break;
		case 1:
			[self fitToScreenWidth:nil];
			break;
		case 2:
			[self noScale:nil];
			break;
		case 3:
			[self fitToScreenWidthDivide:nil];
			break;
		default:
			break;
	}
}

- (void)co_performLoupeRatePlus:(float)value
{
	[defaults setFloat:[ViewerLoupeRate increasedWithCurrent:[defaults floatForKey:@"LoupeRate"] by:value] forKey:@"LoupeRate"];
	[imageView setLoupeRate];
}

- (void)co_performLoupeRateMinus:(float)value
{
	[defaults setFloat:[ViewerLoupeRate decreasedWithCurrent:[defaults floatForKey:@"LoupeRate"] by:value] forKey:@"LoupeRate"];
	[imageView setLoupeRate];
}

- (void)co_performSwitchSingle
{
	[self switchSingle:nil];
}

- (void)co_performShowNumber
{
	numberSwitch = !numberSwitch;
	[defaults setBool:numberSwitch forKey:@"ShowNumber"];
	[[imageView accessoryView] setPageString:[self pageTextFieldString] reveal:numberSwitch];
	[self refreshShortcutGuide];
}

- (void)co_performShowThumbnail
{
	[self showThumbnail];
}

- (void)co_performContextMenu
{
	[NSMenu popUpContextMenu:imageView.menu withEvent:NSApp.currentEvent forView:imageView];
}

- (void)co_performChangeReadMode
{
	[self collectReadyPages];
	[self changeReadMode:imageLoader.supportsSpreads ? [ViewerReadMode nextWithCurrent:readMode] : (readMode ^ 1)];
}

- (void)co_performShowPageBar
{
	pageBar = !pageBar;
	[defaults setBool:pageBar forKey:@"ShowPageBar"];
	[[imageView accessoryView] pageBarVisibilityDidChange];
	[self refreshShortcutGuide];
}

- (void)co_performOrigRight
{
	if ([self readFromLeft]) {
		[self viewAtOriginalSizeSecond:self];
	} else {
		[self viewAtOriginalSizeFirst:self];
	}
}

- (void)co_performOrigLeft
{
	if ([self readFromLeft]) {
		[self viewAtOriginalSizeFirst:self];
	} else {
		[self viewAtOriginalSizeSecond:self];
	}
}

- (void)co_performShowInFinderRight
{
	if ([self readFromLeft]) {
		[self showInFinderSecond:self];
	} else {
		[self showInFinderFirst:self];
	}
}

- (void)co_performShowInFinderLeft
{
	if ([self readFromLeft]) {
		[self showInFinderFirst:self];
	} else {
		[self showInFinderSecond:self];
	}
}

#pragma mark ViewerPageNavigationHost

- (void)setNextPageIndex:(int)page
{
	[self cancelInFlightLoad];
	nowPage = page;
}

- (int)navigationPageIndex
{
	NSRange target = readingSession.targetRange;
	return target.length ? (int)target.location : self.co_firstImagePageIndex;
}

- (BOOL)hasSecondImage
{
	return secondImage != nil;
}

- (int)bufferedImageCount
{
	return (int)[imageMutableArray count];
}

- (void)cancelInFlightLoad
{
	readingSession.targetRange = NSMakeRange(0, 0);
	[readerLoad cancel];
	[readerLoad release];
	readerLoad = nil;
}

- (void)cancelInFlightLoadAndClearBuffer
{
	[self cancelInFlightLoad];
	[imageMutableArray removeAllObjects];
}

- (void)clearBuffer
{
	[imageMutableArray removeAllObjects];
}

- (void)clearComposedImage
{
	[composedImage release];
	composedImage = nil;
	[composedImageKey release];
	composedImageKey = nil;
}

- (void)setInfoString:(NSString *)string
{
	[imageView setInfoString:string];
}

#pragma mark page navigation (nextpage/halfnext/toppage/skip/backskip)

- (void)co_performNextPage
{
	[self cancelSwitchback];
	if ([self stepShelfBy:1 scrollToEnd:NO]) return;
	if (readerLoad && !readerLoad.prefetch) {
		// Wait for a spread's width, or for the edge to be presented.
		if (self.readsSpreads || readerLoad.index + 1 == self.pageCount)
			[readerLoad deferStep:COReaderNext];
		else [self goTo:readerLoad.index + 1 array:nil];
		return;
	}
	[self collectReadyPages];
	useComposedImage = YES;
	[self imageDisplay];
}

- (void)co_performHalfNext
{
	[self cancelSwitchback];
	if (readerLoad && !readerLoad.prefetch) {
		if (readerLoad.backwardPair || readerLoad.step != COReaderStay)
			[readerLoad deferStep:COReaderHalfNext];
		else if (readerLoad.index + 1 < self.pageCount)
			[self goTo:readerLoad.index + 1 array:nil];
		else [self co_performNextPage];
		return;
	}
	if ([self stepShelfBy:1 scrollToEnd:NO]) return;
	[ViewerPageNavigation performHalfNextWithHost:self];
}

- (void)co_performTopPage
{
	[self cancelSwitchback];
	[ViewerPageNavigation performTopPageWithHost:self];
}

- (void)co_performSkip:(int)value
{
	[self cancelSwitchback];
	[ViewerPageNavigation performSkipWithHost:self value:value];
}

- (void)co_performBackskip:(int)value
{
	[self cancelSwitchback];
	[ViewerPageNavigation performBackskipWithHost:self value:value];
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

// Key code zero can also be supplied by events without a hardware code.
static NSNumber *COKeyIdentifier(NSEvent *event)
{
	NSString *text = event.charactersIgnoringModifiers;
	return event.keyCode || !text.length ? @(event.keyCode) : @(0x10000 + [text characterAtIndex:0]);
}

- (BOOL)acceptKeyEvent:(NSEvent *)event surface:(COInputSurface)surface
{
	if (!keyPresses) keyPresses = [NSMutableDictionary new];
	NSNumber *key = COKeyIdentifier(event);
	NSEventModifierFlags flags = event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagCommand |
		NSEventModifierFlagOption | NSEventModifierFlagControl);
	NSArray *owner = @[@(surface), @(flags), event.charactersIgnoringModifiers ?: @""];
	if (event.isARepeat) {
		id previous = keyPresses[key];
		if (self.isOpeningBook || (previous && ![previous isEqual:owner])) {
			keyPresses[key] = NSNull.null;
			return NO;
		}
	}
	keyPresses[key] = owner;
	if ([self handleShortcutGuideKey:event]) {
		[self endKeyPress:event];
		return NO;
	}
	return YES;
}

- (void)endKeyPress:(NSEvent *)event
{
	if (!keyPresses) keyPresses = [NSMutableDictionary new];
	keyPresses[COKeyIdentifier(event)] = NSNull.null;
}

- (void)endKeyRepeats
{
	// Keep ended presses until the next physical down. Returning focus cannot restart one.
	for (NSNumber *key in keyPresses.allKeys) keyPresses[key] = NSNull.null;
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
	if (![window isVisible] || ![window isKeyWindow]) {
		if (![thumController isVisible]) {
			return;
		}
	}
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

- (void)timeredRemoteButtonEvent:(NSString *)characters repeating:(BOOL)repeating
{	
	if ([thumController isVisible]) {
		[thumController appleRemoteAction:characters];
	} else {
		BOOL slideshow = [self stopSlideshow];
		useComposedImage = NO;
		[self dispatchKey:[characters characterAtIndex:0] mod:100 slideshow:slideshow repeating:repeating];
	}

}

- (unichar)availablePositionKey:(unichar)key
{
	if (!key) return 0;
	int layer = [ViewerActionResolver layerForKind:InputTriggerKindKeyboard mode:fitScreenMode];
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
	int last = shelf ? self.shelfColumns - 1 : (secondImage ? 1 : 0);
	for (int index = 0; index <= last; index++) {
		COShelfSlot slot = shelf ? index : [imageView slotForSpreadImage:index];
		if (COShelfKeyCode(slot) != code || !(shelf ? [self positionKeyForShelfSlot:slot] :
			[self positionKeyForDisplayedImageAtIndex:index])) continue;
		if (!event.isARepeat) {
			COReadingPosition *position = [self displayedPositionAtIndex:index];
			[self openPosition:position restorePage:shelf ? position.index : self.restorePageForCurrentDisplay];
		}
		return YES;
	}
	return NO;
}

- (void)keyAction:(NSEvent*)sender
{
	if (![self acceptKeyEvent:sender surface:COInputReader]) return;
	NSString *characters = [sender charactersIgnoringModifiers];
	if (!characters.length) return;
	unichar character = [characters characterAtIndex:0];
	BOOL slideshow = [self stopSlideshow];
	useComposedImage = NO;
	
	if ([[NSCharacterSet decimalDigitCharacterSet] characterIsMember:character]){
		if ([imageView pageMover]) {
			[imageView appendPageDigit:[characters intValue]];
			return;
		}
	} else if (character == 0x1B) {
		//esc
		if ([imageView pageMover]) {
			[imageView cancelPageEntry];
			return;
		} else {
			[self cancelInFlightLoad];
			[window performClose:self];
			return;
		}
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
		[window performClose:self];
		return;
	}
	if (![imageView pageMover] &&
		(character == NSCarriageReturnCharacter || character == NSEnterCharacter) &&
		(cMod == 0 || cMod == COKeyModifierNumeric)) {
		if (sender.isARepeat || [self openSelectedItem]) return;
	}
	
	[self dispatchKey:character mod:cMod slideshow:slideshow repeating:sender.isARepeat];
}

- (void)dispatchKey:(unichar)character mod:(int)cMod slideshow:(BOOL)slideshow repeating:(BOOL)repeating
{
	InputTriggerKind kind = cMod == 100 ? InputTriggerKindRemote : InputTriggerKindKeyboard;
	[ViewerActionResolver searchKind:kind mode:fitScreenMode modifier:cMod visit:^BOOL(int layer, int modifier) {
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
		modifier:cMod bindings:bindings ?: @[] readFromLeft:[self readFromLeft] surface:InputTriggerKindKeyboard];
	if (!resolution) return NO;
	if (!resolution.executable) return YES;
	if (repeating && COIgnoresKeyRepeat(resolution.action)) return YES;
	[self performViewerAction:resolution.action binding:resolution.binding slideshow:slideshow];
	return YES;
}

- (IBAction)performViewerMenuAction:(NSMenuItem *)sender
{
	NSEvent *event = NSApp.currentEvent;
	if ([self thumbnailMenuActive]) {
		if (event.type == NSEventTypeKeyDown && ![self acceptKeyEvent:event surface:COInputThumbnails]) return;
		[thumController performGridAction:sender.tag repeating:event.type == NSEventTypeKeyDown && event.isARepeat];
		return;
	}
	if (event.type == NSEventTypeKeyDown && (![self acceptKeyEvent:event surface:COInputReader] ||
		(COIgnoresKeyRepeat(sender.tag) && event.isARepeat))) return;
	[self stopSlideshow];
	useComposedImage = NO;
	[self performViewerAction:(int)sender.tag binding:nil slideshow:NO];
}

- (void)performViewerAction:(int)action binding:(NSDictionary *)dic slideshow:(BOOL)slideshow
{
	COViewerCommand *command = [self commandForAction:action grid:nil];
	if (command.state == COCommandUnavailable) return;
	action = command.action;
	if (COIsBookNavigation(action)) {
		[self performNavigationCommand:command];
		return;
	}
	switch (action) {
		case COViewerRememberPosition:
			[self rememberCurrentPosition];
			break;
		case COViewerSwitchback:
			[self performSwitchback];
			break;
		case 0:
			//nextpage
			[self co_performNextPage];
			break;

		case 1:
			//prevpage
			//[lock lock];
			//[lock unlock];
			[self prevPage];
			break;

		case COViewerForwardOnePage:
			[self co_performHalfNext];
			break;

		case COViewerBackOnePage:
			[self collectReadyPages];
			[self halfprevPage];
			break;

		case 4:
			//lastpage
			[self goToLast];
			break;

		case 5:
			//toppage
			[self co_performTopPage];
			break;

		case COViewerNextBookmark:
			[self collectReadyPages];
			[self nextBookmark];
			break;

		case COViewerPreviousBookmark:
			[self collectReadyPages];
			[self backBookmark];
			break;

		case 10:
			//add/removebookmark
			if ([self removeBookmark]) {
			} else {
				[self addBookmark];
			}
			break;

		case 11:
			//switchSingle
			[self co_performSwitchSingle];
			break;

		case 12:
			//shownumber
			[self co_performShowNumber];
			break;

		case 13:
			//skip
			[self co_performSkip:[[dic objectForKey:@"value"] intValue]];
			break;

		case 14:
			//backskip
			[self co_performBackskip:[[dic objectForKey:@"value"] intValue]];
			break;

		case 15: case 16:
			[self showOriginal:command.position onRight:action == 15];
			break;

		case 17:
			//slideshow
			if (!slideshow) {
				[self slideshow:nil];
			}
			[self setPageTextField];
			break;

		case 18:
			//showThumbnail
			[self co_performShowThumbnail];
			break;

		case 19:
			//changeReadMode
			[self co_performChangeReadMode];
			break;

		case 20:
			//showPageBar
			[self co_performShowPageBar];
			break;
		case 21:
			if (![imageView pageMover]) {
				[imageView beginPageEntry];
			} else {
				int page = [imageView tempPageNum];
				[imageView cancelPageEntry];
				if (page > 0) [self goTo:page - 1 array:nil];
			}
			break;
		case 22: case 23:
			[self revealPosition:command.position];
			break;
		case 24:
			//PageUp
			[self co_performPageUp];
			break;
		case 25:
			//PageDown
			[self co_performPageDown];
			break;
		case 26:
			//PageUp + PrevPage
			[self co_performPageUpAndPrevPage];
			break;
		case 27:
			//PageDown + NextPage
			[self co_performPageDownAndNextPage];
			break;
		case 28:
			//ScrollToTop
			[self co_performScrollToTop];
			break;
		case 29:
			//ScrollToEnd
			[self co_performScrollToEnd];
			break;
		case 30:
			//ScrollUp
			[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:0 dy:-1];
			break;
		case 31:
			//ScrollDown
			[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:0 dy:1];
			break;
		case 32:
			//ScrollLeft
			[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:1 dy:0];
			break;
		case 33:
			//ScrollRight
			[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:-1 dy:0];
			break;
		case 34:
			//loupe
			[imageView setLoupe];
			break;
		case 35:
			//nextSubFolder
			[self nextSubFolder];
			break;
		case 36:
			//prevSubFolder
			[self prevSubFolder];
			break;
		case 37:
			//loupeRatePlus
			[self co_performLoupeRatePlus:[[dic objectForKey:@"value"] floatValue]];
			break;
		case 38:
			//loupeRateMinus
			[self co_performLoupeRateMinus:[[dic objectForKey:@"value"] floatValue]];
			break;
		case 39:
			//goto%
			[self goToPar:([[dic objectForKey:@"value"] floatValue]/100)];
			break;
		case 40:
			//rotateRight
			[self rotateRight:nil];
			break;
		case 41:
			//rotateLeft
			[self rotateLeft:nil];
			break;
		case 42:
			//changeViewMode
			[self co_performFitScreenTransition:ViewerFitScreenDirectionCycle];
			break;
		case 51:
			//enlargeViewMode
			[self co_performFitScreenTransition:ViewerFitScreenDirectionEnlarge];
			break;
		case 52:
			//reduceViewMode
			[self co_performFitScreenTransition:ViewerFitScreenDirectionReduce];
			break;
		case 43: case 44:
			[self trashPosition:command.position];
			break;
		case 45:
			//changeSortMode
			[self setSortMode:[ViewerSortModeTransition nextWithCurrent:sortMode canSortByDate:[imageLoader canSortByDate]] page:0];
			break;
		case 46:
			//close
			[self cancelInFlightLoad];
			[window performClose:self];
			break;
		case 47:
			//randam
			[self setSortMode:1 page:0];
			break;
		case COViewerResume:
			[self openTheLastPage:self];
			break;
		case 49:
			//switchFullScreen
			[Controller co_performMenuAction:@selector(fullscreen:) inMenu:NSApp.mainMenu];
			break;
		case 50:
			//minimizeWindow
			[Controller co_performMenuAction:@selector(performMiniaturize:) inMenu:NSApp.mainMenu];
			break;
		default:
			break;
	}
}

- (void)mouseAction:(NSEvent*)sender
{
	[self stopSlideshow];
	
	int button = [ViewerActionResolver mouseButton:sender];
	pointerPosition = [[imageView positionForEvent:sender] retain];
	int cMod = [ViewerActionResolver clickMask:sender];
	
	useComposedImage = NO;
	NSRect left,right;
	switch (readMode) {
		case 0:
			NSDivideRect ([[window contentView] frame], &left, &right, [[window contentView] frame].size.width/2, NSMinXEdge);
			break;
		case 1:
			NSDivideRect ([[window contentView] frame], &right, &left, [[window contentView] frame].size.width/2, NSMinXEdge);
			break;
		case 2:
			NSDivideRect ([[window contentView] frame], &left, &right, [[window contentView] frame].size.width/2, NSMinXEdge);
			break;
		case 3:
			NSDivideRect ([[window contentView] frame], &right, &left, [[window contentView] frame].size.width/2, NSMinXEdge);
			break;
		default:
			NSDivideRect ([[window contentView] frame], &left, &right, [[window contentView] frame].size.width/2, NSMinXEdge);
			break;
	}
	BOOL leftBool = NSPointInRect([sender locationInWindow], left);
	[ViewerActionResolver searchKind:InputTriggerKindClick mode:fitScreenMode modifier:cMod visit:^BOOL(int layer, int modifier) {
		return [self getMouseAction:button mod:modifier mode:layer left:leftBool];
	}];
	[pointerPosition release];
	pointerPosition = nil;
}

- (void)multiTouchAction:(NSEvent*)sender action:(int)action
{
	pointerPosition = [[imageView positionForEvent:sender] retain];
	int cMod = [ViewerActionResolver mouseMask:sender];
	int button = 0;
	switch (action) {
		case 0:
			//swipe right
			button += 1000;
			break;
		case 1:
			//swipe left
			button += 2000;
			break;
		case 2:
			//swipe up
			button += 3000;
			break;
		case 3:
			//swipe down
			button += 4000;
			break;
		case 4:
			//pinch in
			button += 5000;
			break;
		case 5:
			//pinch out
			button += 6000;
			break;
		case 6:
			//rotate right
			button += 7000;
			break;
		case 7:
			//rotate left
			button += 8000;
			break;
		default:
			break;
	}

	useComposedImage = NO;
	NSRect left,right;
	switch (readMode) {
		case 0:
			NSDivideRect ([imageView frame], &left, &right, [imageView frame].size.width/2, NSMinXEdge);
			break;
		case 1:
			NSDivideRect ([imageView frame], &right, &left, [imageView frame].size.width/2, NSMinXEdge);
			break;
		case 2:
			NSDivideRect ([imageView frame], &left, &right, [imageView frame].size.width/2, NSMinXEdge);
			break;
		case 3:
			NSDivideRect ([imageView frame], &right, &left, [imageView frame].size.width/2, NSMinXEdge);
			break;
		default:
			NSDivideRect ([imageView frame], &left, &right, [imageView frame].size.width/2, NSMinXEdge);
			break;
	}
	BOOL leftBool = NSPointInRect([sender locationInWindow], left);
	[ViewerActionResolver searchKind:InputTriggerKindMultiTouch mode:fitScreenMode modifier:cMod visit:^BOOL(int layer, int modifier) {
		return [self getMouseAction:button mod:modifier mode:layer left:leftBool];
	}];
	[pointerPosition release];
	pointerPosition = nil;
}

- (void)gestureAction:(NSEvent*)sender moved:(int)moved
{
	int button = [ViewerActionResolver mouseButton:sender];
	pointerPosition = [[imageView positionForEvent:sender] retain];
	int cMod = [ViewerActionResolver mouseMask:sender];
	switch (moved) {
		case 0:
			//left
			cMod += 200;
			break;
		case 1:
			//right
			cMod += 300;
			break;
		case 2:
			//up
			cMod += 400;
			break;
		case 3:
			//down
			cMod += 500;
			break;
		default:
			break;
	}

	useComposedImage = NO;
	NSRect left,right;
	switch (readMode) {
		case 0:
			NSDivideRect ([imageView frame], &left, &right, [imageView frame].size.width/2, NSMinXEdge);
			break;
		case 1:
			NSDivideRect ([imageView frame], &right, &left, [imageView frame].size.width/2, NSMinXEdge);
			break;
		case 2:
			NSDivideRect ([imageView frame], &left, &right, [imageView frame].size.width/2, NSMinXEdge);
			break;
		case 3:
			NSDivideRect ([imageView frame], &right, &left, [imageView frame].size.width/2, NSMinXEdge);
			break;
		default:
			NSDivideRect ([imageView frame], &left, &right, [imageView frame].size.width/2, NSMinXEdge);
			break;
	}
	BOOL leftBool = NSPointInRect([sender locationInWindow], left);
	[ViewerActionResolver searchKind:InputTriggerKindDirectionalDrag mode:fitScreenMode modifier:cMod visit:^BOOL(int layer, int modifier) {
		return [self getMouseAction:button mod:modifier mode:layer left:leftBool];
	}];
	[pointerPosition release];
	pointerPosition = nil;
}

//- (void)getMouseAction:(int)button mod:(int)cMod left:(BOOL)left

- (BOOL)getMouseAction:(int)button mod:(int)cMod mode:(int)mode left:(BOOL)left
{
	NSArray *bindings = nil;
	switch (mode) {
		case 0:
			bindings = mouseArray;
			break;
		case 1:
			bindings = mouseArrayMode2;
			break;
		case 2:
			bindings = mouseArrayMode3;
			break;
		default:break;
	}
	{
		ViewerActionResolution *resolution = [ViewerActionResolver resolveMouseActionWithButton:button
																						 modifier:cMod
																						 bindings:bindings ?: @[]
																					 readFromLeft:[self readFromLeft]];
		if (resolution) {
			if (!resolution.executable) return YES;
			int action = resolution.action;
			NSDictionary *dic = resolution.binding;
			switch (action) {
				case COMouseFirstFolder: [self firstFolder]; break;
				case COMouseLastFolder: [self lastFolder]; break;
				case COMouseOpenSelectedItem:
					if (self.isBookShelf) [self openPosition:pointerPosition restorePage:pointerPosition.index];
					else [self openSelectedItem];
					break;
				case COMouseParentFolder: [self openParentFolder]; break;
				case COMouseRememberPosition:
					[self rememberCurrentPosition];
					break;
				case COMouseSwitchback:
					[self performSwitchback];
					break;
				case 0:
					//next/prevpage
					if (self.isBookShelf && button == 0 && !cMod) {
						if (![pointerPosition belongsTo:readingSequence]) break;
						int step = pointerPosition.index - self.co_firstImagePageIndex;
						if (step && ![self stepShelfBy:step scrollToEnd:NO]) [self goTo:pointerPosition.index array:nil];
						break;
					}
					if (left) {
						[self co_performNextPage];
					} else {
						//[lock lock];
						//[lock unlock];
						[self prevPage];
					}
						break;
				case 1:
					//halfnext/prevpage
					if (left) {
						[self co_performHalfNext];
					} else {
						[self collectReadyPages];
						[self halfprevPage];
					}
						break;
				case 2:
					//lastpage/toppage
					if (left) {
						[self goToLast];
					} else {
						[self co_performTopPage];
					}
					break;
				case 3:
					//next/prevbookmark
					[self collectReadyPages];
					if (left) {
						[self nextBookmark];
					} else {
						[self backBookmark];
					}
						break;
				case 4:
					//next/prevfolder
					[self collectReadyPages];
					if (left) {
						[self nextFolder];
					} else {
						[self backFolder];
					}
						break;
				case 5:
					//skip/backskip
					if (left) {
						[self co_performSkip:[[dic objectForKey:@"value"] intValue]];
					} else {
						[self co_performBackskip:[[dic objectForKey:@"value"] intValue]];
					}
					break;
				case 6:
					//nextpage
					[self co_performNextPage];
					break;
				case 7:
					//prevpage
					//[lock lock];
					//[lock unlock];
					[self prevPage];
					break;
				case 8:
					//halfnext
					[self co_performHalfNext];
					break;
				case 9:
					//halfprev
					[self collectReadyPages];
					[self halfprevPage];
					break;
				case 10:
					//lastpage
					[self goToLast];
					break;
				case 11:
					//toppage
					[self co_performTopPage];
					break;
				case 12:
					//nextbookmark	
					[self collectReadyPages];
					[self nextBookmark];
					break;
				case 13:
					//prevbookmark
					[self collectReadyPages];
					[self backBookmark];		
					break;
				case 14:
					//nextfolder	
					[self collectReadyPages];
					[self nextFolder];
					break;
				case 15:
					//prevfolder
					[self collectReadyPages];
					[self backFolder];
					break;
				case 16:
					//add/removebookmark
					if ([self removeBookmark]) {
					} else {
						[self addBookmark];
					}
					break;
				case 17:
					//switchSingle
					[self co_performSwitchSingle];
					break;
				case 18:
					//shownumber
					[self co_performShowNumber];
					break;
				case 19:
					//skip
					[self co_performSkip:[[dic objectForKey:@"value"] intValue]];
					break;
				case 20:
					//backskip
					[self co_performBackskip:[[dic objectForKey:@"value"] intValue]];
					break;
				case 21:
					//origRight
					[self co_performOrigRight];
					break;
				case 22:
					//origLeft
					[self co_performOrigLeft];
					break;
				case 23:
					//slideshow	
					[self slideshow:nil];
					[self setPageTextField];
					break;
				case 24:
					//showThumbnail
					[self co_performShowThumbnail];
					break;
				case 25:
					//changeReadMode
					[self co_performChangeReadMode];
					break;
				case 26:
					//showPageBar
					[self co_performShowPageBar];
					break;
				case 27:
					[self showOriginal:pointerPosition onRight:!left];
					break;
				case 28:
					//showInFinderR
					[self co_performShowInFinderRight];
					break;
				case 29:
					//showInFinderL
					[self co_performShowInFinderLeft];
					break;
				case 30:
					[self revealPosition:pointerPosition];
					break;
				case 31:
					//PageUp
					[self co_performPageUp];
					break;
				case 32:
					//PageDown
					[self co_performPageDown];
					break;
				case 33:
					//PageUp + PrevPage
					[self co_performPageUpAndPrevPage];
					break;
				case 34:
					//PageDown + NextPage
					[self co_performPageDownAndNextPage];
					break;
				case 35:
					//ScrollToTop
					[self co_performScrollToTop];
					break;
				case 36:
					//ScrollToEnd
					[self co_performScrollToEnd];
					break;
				case 37:
					//ScrollUp
					[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:0 dy:-1];
					break;
				case 38:
					//ScrollDown
					[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:0 dy:1];
					break;
				case 39:
					//ScrollLeft
					[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:1 dy:0];
					break;
				case 40:
					//ScrollRight
					[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:-1 dy:0];
					break;
				case 41:
					//DragScroll - intentionally a no-op. Selectable in Preferences
					//(see PreferenceController.m's action-name table), but actual
					//click-and-drag scrolling is handled entirely by
					//-[CustomImageView dragScroll:] via real-time mouse tracking,
					//not through this discrete action dispatch. No history exists
					//explaining why this action number is otherwise unimplemented.
					break;
				case 42:
					//PageUp/Down + Prev/NextPage
					if (left) {
						[self co_performPageDownAndNextPage];
					} else {
						[self co_performPageUpAndPrevPage];
					}
					break;
				case 43:
					//loupe
					[imageView setLoupe];
					break;
				case 44:
					//nextSubFolder
					[self nextSubFolder];
					break;
				case 45:
					//prevSubFolder
					[self prevSubFolder];
					break;
				case 46:
					//next/prevSubFolder
					if (left) {
						[self nextSubFolder];
					} else {
						[self prevSubFolder];
					}
					break;
				case 47:
					//loupeRatePlus
					[self co_performLoupeRatePlus:[[dic objectForKey:@"value"] floatValue]];
					break;
				case 48:
					//loupeRateMinus
					[self co_performLoupeRateMinus:[[dic objectForKey:@"value"] floatValue]];
					break;
				
				case 49:
					//rotateRight
					[self rotateRight:nil];
					break;
				case 50:
					//rotateLeft
					[self rotateLeft:nil];
					break;
				case 51:
					//changeViewMode
					[self co_performFitScreenTransition:ViewerFitScreenDirectionCycle];
					break;
				case 63:
					//enlargeViewMode
					[self co_performFitScreenTransition:ViewerFitScreenDirectionEnlarge];
					break;
				case 64:
					//reduceViewMode
					[self co_performFitScreenTransition:ViewerFitScreenDirectionReduce];
					break;
				case 52:
					//trashRight
					[self trashRight];
					break;
				case 53:
					//trashLeft
					[self trashLeft];
					break;
				case 54:
					[self trashPosition:pointerPosition];
					break;
				case 55:
					//rotateL/R
					if (left) {
						[self rotateLeft:nil];
					} else {
						[self rotateRight:nil];
					}
					break;
				case 56:
					//changeSortMode
					[self setSortMode:[ViewerSortModeTransition nextWithCurrent:sortMode canSortByDate:[imageLoader canSortByDate]] page:0];
					break;
				case 57:
					//close
					[self cancelInFlightLoad];
					[window performClose:self];
					break;
				case 58:
					//random
					[self setSortMode:1 page:0];
					break;
				case 59:
					[self co_performContextMenu];
					break;
				case 60:
					//openTheLastPage
					[Controller co_performMenuAction:@selector(openTheLastPage:) inMenu:NSApp.mainMenu];
					break;
				case 61:
					//switchFullScreen
					[Controller co_performMenuAction:@selector(fullscreen:) inMenu:NSApp.mainMenu];
					break;
				case 62:
					//minimizeWindow
					[Controller co_performMenuAction:@selector(performMiniaturize:) inMenu:NSApp.mainMenu];
					break;
				default:
					break;
			}
			return YES;
		}
	}
	return NO;
}

- (IBAction)contextAction:(id)sender
{
	BOOL wasPlaying = timer != nil;
	[self stopSlideshow];
	[self collectReadyPages];
	switch ([sender tag]) {
		case 4: [self goToLast]; break;
		case 5: [self goToFirst]; break;
		case 6: [self nextBookmark]; break;
		case 7: [self backBookmark]; break;
		case COViewerNextFolder: [self nextFolder]; break;
		case COViewerPreviousFolder: [self backFolder]; break;
		case 10: {
			if (![pointerPosition belongsTo:readingSequence]) return;
			int page = pointerPosition.index + 1;
			if ([self isBookmarkedPage:page]) [self removeBookmarkWithPage:page];
			else [self addBookmarkWithPage:page];
			break;
		}
		case 15: case 16: [self showOriginal:pointerPosition onRight:[sender tag] == 15]; break;
		case 17:
			if (wasPlaying) [self setPageTextField];
			else [self slideshow:self];
			break;
		case 18: [self showThumbnail]; break;
		case 22: [self revealPosition:pointerPosition]; break;
	}
}
/*
- (IBAction)nextFolder:(id)sender{
}
- (IBAction)addBookmark:(id)sender{
}
- (IBAction)backFolder:(id)sender{
}
- (IBAction)nextBookmark:(id)sender{
}
- (IBAction)backBookmark:(id)sender{
}
- (IBAction)showThumbnail:(id)sender{
}*/


- (void)wheelAction:(NSEvent*)event
{
	[self stopSlideshow];

	if (fitScreenMode > 0) {
		switch (canScrollMode) {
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
						[self co_performPageDownAndNextPage];
					} else if ([event deltaY] > 0) {
						[self co_performPageUpAndPrevPage];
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
		wheelTimer = nil;
		useComposedImage = delta < 0;
		if (delta < 0) [self co_performNextPage];
		else [self prevPage];
	}];
}


#pragma mark inAction

// The legacy first/second actions refer to the reading-start and reading-end
// sides. In a shelf these are the previous and next covers, including empty ends.
- (COReadingPosition *)positionForSecondSide:(BOOL)second
{
	return [imageView positionForSlot:second == self.readFromLeft ? COShelfRight : COShelfLeft];
}

- (void)revealPosition:(COReadingPosition *)position
{
	if (!position.originalPath.length || (![position belongsTo:readingSequence] && ![position belongsTo:self.folderGrid.sequence])) return;
	[[NSWorkspace sharedWorkspace] selectFile:position.originalPath inFileViewerRootedAtPath:@""];
}

- (IBAction)showInFinderSecond:(id)sender { [self revealPosition:[self positionForSecondSide:YES]]; }
- (IBAction)showInFinderFirst:(id)sender { [self revealPosition:[self positionForSecondSide:NO]]; }

- (NSImage *)co_imageForFullSizeDisplay:(NSImage *)image
{
	if (![image isKindOfClass:[COPDFImage class]]) {
		return image;
	}
	NSSize size = [image size];
	NSImage *raster = [[[NSImage alloc] initWithSize:size] autorelease];
	[raster lockFocus];
	[image drawInRect:NSMakeRect(0, 0, size.width, size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
	[raster unlockFocus];
	return raster;
}

- (void)displayOriginalPageAtIndex:(int)index
{
	if (index < 0 || index >= [self pageCount]) return;
	[originalCoverLoad cancel];
	[originalCoverLoad release];
	originalCoverLoad = nil;
	if (readerLoad && !readerLoad.prefetch && NSLocationInRange(index, readingSession.targetRange)) {
		readerLoad.showOriginal = YES;
		readerLoad.originalAtEnd = index != readerLoad.index;
		originalPageIndex = index;
		return;
	}
	NSImage *source = nil;
	if (self.isBookShelf) {
		source = [imageView shelfImageAtIndex:index];
		if (!source && index == self.co_firstImagePageIndex) originalPageIndex = index;
	} else if (index == [self co_firstImagePageIndex]) source = firstImage;
	else if (index == [self co_secondImagePageIndex]) source = secondImage;
	if (!source) return;

	// PDF pages are rasterized for this view. Track the page, not the resulting bitmap.
	originalPageIndex = index;
	[fullImageView setImage:[self co_imageForFullSizeDisplay:source]];
	[fullImagePanel setTitle:[NSString localizedStringWithFormat:NSLocalizedString(@"Actual Size — %@", @""), [completeMutableArray[index] lastPathComponent]]];
	if ([fullImagePanel isVisible]) [fullImagePanel setSelfMaxSize];
	[fullImageView scrollToTop];
	if ([source isKindOfClass:COStoredCover.class]) {
		// Keep the panel's geometry and scroll position while Q/W fetches
		// the actual full-resolution cover, even on a slow volume.
		COReadingPosition *position = [self positionAtIndex:index];
		originalCoverLoad = [NSBlockOperation new];
		__block NSBlockOperation *owner = originalCoverLoad;
		[originalCoverLoad addExecutionBlock:^{
			@autoreleasepool {
				NSOperation *request = owner;
				NSImage *image = [position.sequence.loader.requests sourceForItem:position.item
					priority:COReadSelected owner:request].image;
				[NSOperationQueue.mainQueue addOperationWithBlock:^{
					if (originalCoverLoad != request) return;
					[originalCoverLoad release];
					originalCoverLoad = nil;
					if (![position belongsTo:readingSequence] || originalPageIndex != index || !fullImagePanel.isVisible) return;
					[fullImageView setImage:[self co_imageForFullSizeDisplay:image ?: [NSImage imageNamed:@"broken"]]];
					[fullImagePanel setSelfMaxSize];
				}];
			}
		}];
		[lookaheadQueue addOperation:originalCoverLoad];
	}
}

- (void)showOriginal:(COReadingPosition *)position onRight:(BOOL)right
{
	if ((!firstImage && !self.isBookShelf) || ![position belongsTo:readingSequence]) return;
	[self cancelSwitchback];
	[self endKeyRepeats];
	int index = position.index;
	[self stopSlideshow];
	[fullImageView setImageScaling:NSImageScaleNone];
	[self displayOriginalPageAtIndex:index];

	NSScrollView *scrollView = [fullImageView enclosingScrollView];
	NSSize size = [NSScrollView frameSizeForContentSize:[fullImageView frame].size
		horizontalScrollerClass:nil verticalScrollerClass:nil borderType:[scrollView borderType]
		controlSize:NSControlSizeRegular scrollerStyle:[scrollView scrollerStyle]];
	[fullImagePanel setContentSize:size];
	NSRect screen = [[NSScreen mainScreen] frame];
	NSSize maxSize = [fullImagePanel frameRectForContentRect:(NSRect){NSZeroPoint, size}].size;
	maxSize.width = MIN(maxSize.width, NSWidth(screen));
	[fullImagePanel setMaxSize:maxSize];
	[fullImagePanel setFrameOrigin:right ? NSMakePoint(NSMaxX(screen) - maxSize.width, NSMinY(screen))
		: NSMakePoint(NSMinX(screen), NSMinY(screen) + 5)];
	[fullImagePanel makeKeyAndOrderFront:self];
}

- (IBAction)viewAtOriginalSizeFirst:(id)sender
{
	[self showOriginal:[self positionForSecondSide:NO] onRight:!self.readFromLeft];
}

- (IBAction)viewAtOriginalSizeSecond:(id)sender
{
	[self showOriginal:[self positionForSecondSide:YES] onRight:self.readFromLeft];
}

- (void)changeReadMode:(int)mode
{
	[self applyReadMode:mode rememberForBook:rememberBookSettings];
	[thumController refreshReadingSettings];
}

- (void)applyReadMode:(int)mode rememberForBook:(BOOL)remember
{
	if (imageLoader && !imageLoader.supportsSpreads && !self.isBookShelf) mode |= 2;
	if (readMode == mode) {
		return;
	}
	[self cancelSwitchback];
	if (remember && imageLoader.isPhotoSequence) currentBookSetting[@"explicitImageMode"] = @YES;
	if (self.isBookShelf) {
		// The shelf has a direction, but no single/spread switch of its own.
		[imageView finishShelfMotion];
		readMode = (readMode & 2) | (mode & 1);
		if (remember) currentBookSetting[@"readMode"] = @(readMode);
		[imageView setNeedsDisplay:YES];
		return;
	}
	readMode = mode;
	[self clearComposedImage];
	if (readerLoad && !readerLoad.prefetch) {
		if (remember) currentBookSetting[@"readMode"] = @(mode);
		[self viewSet];
		[self goTo:readerLoad.index array:nil];
		return;
	}

	if (secondImage){
		nowPage -= 2;
		[imageMutableArray insertObject:secondImage atIndex:0];
		[imageMutableArray insertObject:firstImage atIndex:0];
	} else if ([imageView image]) {
		nowPage--;
		[imageMutableArray insertObject:firstImage atIndex:0];
	} else {
		return;
	}
	
	
	if (remember) {
		[currentBookSetting setObject:[NSNumber numberWithInt:mode] forKey:@"readMode"];
	}
	
	[self viewSet];
	[self imageDisplay];
	
	
	COReadingKind kind = COReadingKindForLoader(imageLoader);
	[self setInfoString:COReadingModes(kind)[kind == COReadingBook ? readMode : readMode & 1]];
}
- (void)setSortMode:(int)mode page:(int)p
{
	[self setSortMode:mode descending:sortDescending page:p];
}

- (void)setSortMode:(int)mode descending:(BOOL)descending page:(int)p
{
	[self cancelSwitchback];
	// The reader and the grid can be looking at two different entries.
	COReadingPosition *selection = (readingSequence.listing || thumController.isVisible) && p >= 0 ?
		[self positionAtIndex:self.navigationPageIndex] : nil;
	[self cancelInFlightLoad];
	[imageView cancelPointerInteraction];
	if (mode == 1 && sortMode != 1) preShuffleSortMode = sortMode;
	BOOL orderChanged = mode == 1 || sortMode != mode || sortDescending != descending;
	// A date sort can produce a new order even when the same menu item was chosen.
	[self useSavedBookOrderDescending:descending];
	sortMode = mode;
	sortDescending = descending;
	int order = imageLoader.canSortByDate || mode == 1 ? mode : 0;
	[COImageLoader sortPaths:completeMutableArray mode:order descending:descending];
	NSString *title = imageLoader.canSortByDate ? NSLocalizedString(@"Name", @"") : NSLocalizedString(@"Page Order", @"");
	if (order == 2 || order == 3) {
		title = mode == 2 ? NSLocalizedString(@"Creation Date", @"") : NSLocalizedString(@"Modification Date", @"");
	}
	NSString *direction = sortDescending ? NSLocalizedString(@"Descending", @"") : NSLocalizedString(@"Ascending", @"");
	[self setInfoString:mode == 1 ? NSLocalizedString(@"Shuffle", @"") :
		[NSString stringWithFormat:NSLocalizedString(@"%@ (%@)", @""), title, direction]];
	if (orderChanged || ![readingSequence.items isEqualToArray:completeMutableArray]) {
		BOOL bookShuffleChanged = readingSession.bookShuffle || (mode == 1 && imageLoader.supportsSpreads);
		NSArray *orderedPages = nil;
		if (bookShuffleChanged) {
			orderedPages = [[(readingSession.bookShuffle.orderedPages ?: readingSequence.items) retain] autorelease];
			[self endBookShuffle];
		}
		// The old pixels no longer identify the same positions after a sort.
		// Drop them before exposing the new order to hit tests and file actions.
		if (!self.isBookShelf) [self clearDisplayedPages];
		[self renewReadingSequence];
		if (bookShuffleChanged) {
			if (mode == 1) [self beginBookShuffleFromPages:orderedPages pairings:nil];
			[self setBookmarkMenu];
		}
		preservedCoverPage = 0;
		if (imageLoader.mode == COImageLoaderModeDirectory) [self remapShelfPositions];
		if (selection) {
			NSUInteger index = [completeMutableArray indexOfObject:selection.item];
			if (index != NSNotFound) p = (int)index;
		}
		if (!self.isBookShelf) [self forgetSwitchbackPositionsInCurrentBook];
		[screenCacheArray removeAll];
	}
	// Never persist shuffle (mode==1) to book settings — shuffle is always started explicitly
	if (rememberBookSettings && p>-1 && mode != 1) {
		[currentBookSetting setObject:[NSNumber numberWithInt:mode] forKey:@"sortMode"];
		[currentBookSetting setObject:[NSNumber numberWithBool:sortDescending] forKey:@"sortDescending"];
	}
	
	if (p >= 0) [self goTo:p array:nil];
	[thumController refreshReadingSettings];
}

- (void)setSortDescending:(BOOL)descending page:(int)p
{
	if (![self co_sortModeSupportsDescending:sortMode]) {
		descending = NO;
	}
	[self setSortMode:sortMode descending:descending page:p];
}



- (void)displayPreviousRange:(NSRange)range
{
	[self cancelInFlightLoadAndClearBuffer];
	nowPage = (int)range.location;
	[self clearComposedImage];
	[self lookahead];
	if (range.length == 2 && [imageMutableArray count] >= 2 && !self.bufferFormsPair) {
		[imageMutableArray removeObjectAtIndex:0];
		nowPage++;
		[self lookahead];
	}
	[self imageDisplay];
	if (readerLoad && !readerLoad.prefetch)
		readerLoad.backwardPair = range.length == 2 && readerLoad.index == range.location;
	if (NSMaxRange(range) == self.pageCount) [self anchorLastPage];
}

- (void)displayPreviousRange:(NSRange)range scrollToEnd:(BOOL)scrollToEnd
{
	[self displayPreviousRange:range];
	if (readerLoad && !readerLoad.prefetch) readerLoad.scrollToEnd = scrollToEnd;
	else if (scrollToEnd) [imageView scrollToLast];
}

- (void)moveBackwardHalfStep:(BOOL)half scrollToEnd:(BOOL)scrollToEnd
{
	[self cancelSwitchback];
	if (![self pageCount]) return;
	if ([self stepShelfBy:-1 scrollToEnd:scrollToEnd]) return;
	BOOL pending = readerLoad && !readerLoad.prefetch;
	if (pending && (readerLoad.backwardPair || readerLoad.step != COReaderStay)) {
		[readerLoad deferStep:half ? COReaderHalfPrevious : COReaderPrevious];
		readerLoad.scrollToEnd = scrollToEnd;
		return;
	}
	int first = pending ? readerLoad.index : self.co_firstImagePageIndex;
	NSRange range = NSMakeRange(first, !pending && secondImage ? 2 : 1);
	COReadingStep step = [self stepFromRange:range count:self.pageCount forward:NO];
	if (step.kind == COMoveWithin) {
		[self displayPreviousRange:[ViewerPageNavigation previousRangeEndingAt:step.index spread:self.readsSpreads
			half:half] scrollToEnd:scrollToEnd];
	} else if (step.kind == COMoveToSibling) {
		if (pending) {
			[readerLoad deferStep:half ? COReaderHalfPrevious : COReaderPrevious];
			readerLoad.scrollToEnd = scrollToEnd;
		} else [self crossBoundary:step from:COInputReader scrollToEnd:scrollToEnd];
	}
}

- (void)prevPage { [self moveBackwardHalfStep:NO scrollToEnd:NO]; }
- (void)halfprevPage { [self moveBackwardHalfStep:YES scrollToEnd:NO]; }

- (void)goToLast
{
	NSUInteger count = self.pageCount;
	if (!count) return;
	[self cancelNavigationFrom:COInputReader];
	if (nowPage < count || (readerLoad && !readerLoad.prefetch)) {
		useComposedImage = NO;
		NSUInteger width = MIN(count, self.readsSpreads ? 2 : 1);
		[self displayPreviousRange:NSMakeRange(count - width, width)];
	} else [self anchorLastPage];
}

- (void)anchorLastPage
{
	// The last page remains the destination even if the reader pairs it with
	// the preceding page. Neither view has to guess which page will fit.
	[readingAnchor release];
	readingAnchor = [[self positionAtIndex:self.pageCount - 1] retain];
}

-(void)goToFirst
{
	[self cancelInFlightLoad];
	useComposedImage = NO;
	[imageMutableArray removeAllObjects];
	nowPage = 0;
	[self lookahead];
	[self imageDisplay];
}
- (BOOL)targetsLastPage { return [readingAnchor belongsTo:readingSequence]; }

- (int)thumbnailAnchorPage
{
	return self.targetsLastPage ? readingAnchor.index + 1 : self.nowPage;
}

- (void)showThumbnail
{
	[self endKeyRepeats];
	[self cancelNavigationFrom:COInputReader];
	readerLoad.step = COReaderStay;
	if (self.isBookShelf) [imageView finishShelfMotion];
	if ([self showFolderThumbnails]) return;
	[thumController showThumbnail:self.thumbnailAnchorPage];
}

- (NSString *)co_bookmarkTitleForPage:(int)page
{
	NSEnumerator *enumerator = [bookmarkArray objectEnumerator];
	id object;
	while (object = [enumerator nextObject]) {
		if ([self bookmark:object matchesPage:page]) {
			return [object objectForKey:@"name"];
		}
	}
	return nil;
}

- (void)co_jumpToBookmarkPage:(int)page
{
	[ViewerPageNavigation performBookmarkJumpWithHost:self page:page title:[self co_bookmarkTitleForPage:page]];
}

- (NSNumber *)bookmarkPageForward:(BOOL)forward
{
	NSDictionary *next = [COReadingSequence bookmarkIn:bookmarkArray items:completeMutableArray
		afterPage:@(self.nowPage) forward:forward];
	return next ? @([next[@"page"] intValue]) : nil;
}

- (void)nextBookmark
{
	[self moveToBookmarkForward:YES];
}

- (void)backBookmark
{
	[self moveToBookmarkForward:NO];
}

- (BOOL)isOpeningBook { return openPageLoadPending || siblingMove != nil; }

- (void)selectSibling:(COSiblingAction)action
{
	[self performNavigationCommand:[self commandForAction:(int)action grid:thumController.isVisible ? thumController : nil]];
}

- (void)firstFolder { [self selectSibling:COViewerFirstFolder]; }
- (void)lastFolder { [self selectSibling:COViewerLastFolder]; }
- (void)nextFolder { [self selectSibling:COViewerNextFolder]; }
- (void)backFolder { [self selectSibling:COViewerPreviousFolder]; }

- (void)nextSubFolder
{
	if (![imageLoader hasMultipleFolders]) return;
	[self collectReadyPages];
	int nextNow = [imageLoader nextFolder:nowPage];
	[self goTo:nextNow array:nil];
}

- (void)prevSubFolder
{
	if (![imageLoader hasMultipleFolders]) return;
	[self collectReadyPages];
	int prevNow;
	if (secondImage) {
		prevNow = [imageLoader prevFolder:nowPage-1];
	} else {
		prevNow = [imageLoader prevFolder:nowPage];
	}
	[self goTo:prevNow array:nil];
}

- (void)moveOriginalForward:(BOOL)forward
{
	if (!self.pageCount) return;
	// The original panel can be showing either side of a spread or a
	// neighboring cover. Its step consumes precisely that one item.
	COReadingStep step = [self stepFromRange:NSMakeRange(originalPageIndex, 1) count:self.pageCount forward:forward];
	if (step.kind == COMoveToSibling) {
		[self crossBoundary:step from:COInputOriginal scrollToEnd:NO];
		return;
	}
	if (step.kind != COMoveWithin) return;
	[self cancelNavigationFrom:COInputOriginal];
	int target = step.index;
	if (self.isBookShelf || target < self.co_firstImagePageIndex || target > self.co_secondImagePageIndex) {
		if (forward || self.isBookShelf) [self goTo:target array:nil];
		else [self displayPreviousRange:[ViewerPageNavigation previousRangeEndingAt:target spread:self.readsSpreads half:NO]];
	} else if (readerLoad && !readerLoad.prefetch) {
		// Returning to a visible original still supersedes the pending move.
		[self cancelInFlightLoad];
	}
	[self displayOriginalPageAtIndex:target];
}

- (void)nextOriginal { [self moveOriginalForward:YES]; }
- (void)prevOriginal { [self moveOriginalForward:NO]; }

- (void)cancelWheelMove
{
	[wheelTimer invalidate];
	wheelTimer = nil;
}

- (void)goTo:(int)page array:(NSArray*)array
{
	[ViewerPageNavigation performJumpWithHost:self index:page];
}

- (void)addBookmark
{
	if (imageLoader.showsEmptyPlaceholder) return;
	if (!secondImage) {
		[self addBookmarkWithPage:nowPage];
	} else {
		[self addBookmarkWithPage:nowPage-1];
	}
	[self setInfoString:NSLocalizedString(@"Add Bookmark", @"")];
}
- (BOOL)isBookmarkedPage:(int)page
{
	for (NSDictionary *bookmark in bookmarkArray)
		if ([self bookmark:bookmark matchesPage:page]) return YES;
	return NO;
}
- (BOOL)removeBookmark
{
	BOOL b = NO;
	if (!secondImage) {
		b = [self removeBookmarkWithPage:nowPage];
	} else {
		b = [self removeBookmarkWithPage:nowPage-1];
		if (!b) {
			b = [self removeBookmarkWithPage:nowPage];
		}
	}
	if (b) [self setInfoString:[NSLocalizedString(@"Remove Bookmark", @"") stringByAppendingString:@"   ⌘Z"]];
	return b;
}

- (void)goToPar:(float)par
{
	[ViewerPageNavigation performGotoPercentWithHost:self percent:par];
}


static NSString *COPagePairingMark(int first, BOOL paired)
{
	return paired ? [NSString stringWithFormat:@"%d-%d", first, first + 1] : @(first).stringValue;
}

// Marks are appended in edit order. Older versions could leave both "4" and "3-4".
+ (void)removeSupersededPagePairingsFrom:(NSMutableArray *)marks
{
	if (marks.count < 2) return;
	NSMutableIndexSet *claimed = [NSMutableIndexSet indexSet];
	for (NSUInteger i = marks.count; i > 0; --i) {
		NSString *mark = marks[i - 1];
		if (![mark isKindOfClass:NSString.class]) continue;
		int first = mark.intValue;
		BOOL paired = [mark containsString:@"-"];
		if (first < 1 || first == INT_MAX || ![mark isEqualToString:COPagePairingMark(first, paired)]) continue;
		NSRange pages = NSMakeRange(first, paired ? 2 : 1);
		if ([claimed intersectsIndexesInRange:pages]) [marks removeObjectAtIndex:i - 1];
		[claimed addIndexesInRange:pages];
	}
}

- (void)recordImagePairingAtPage:(int)first paired:(BOOL)paired
{
	NSDictionary *a = [self shelfItemAtIndex:first - 1], *b = paired ? [self shelfItemAtIndex:first] : nil;
	if (!a || (paired && !b)) return;
	NSArray *edit = paired ? @[a, b] : @[a];
	NSMutableArray *pairings = [NSMutableArray array];
	for (NSArray *pair in readingSession.imagePairings) {
		BOOL superseded = NO;
		for (NSDictionary *item in pair) {
			id key = item[@"fileIdentity"] ?: item[@"temppath"];
			if ([key isEqual:a[@"fileIdentity"] ?: a[@"temppath"]] ||
				[key isEqual:b[@"fileIdentity"] ?: b[@"temppath"]]) superseded = YES;
		}
		if (!superseded) [pairings addObject:pair];
	}
	[pairings addObject:edit];
	readingSession.imagePairings = pairings;
}

- (void)recordPairingAtPage:(int)first paired:(BOOL)paired
{
	if (first < 1 || first > [self pageCount] - (paired ? 1 : 0)) return;
	if (paired && ![readingSequence canStartSpreadAtIndex:first - 1]) return;
	[marksArray addObject:COPagePairingMark(first, paired)];
	[Controller removeSupersededPagePairingsFrom:marksArray];
	if (imageLoader.usesImagePages) [self recordImagePairingAtPage:first paired:paired];
	if (readingSession.bookShuffle) {
		[readingSession.remembered updatePairings:self.currentPagePairings inSequence:readingSequence];
		[readingSession.returnLocation updatePairings:self.currentPagePairings inSequence:readingSequence];
	} else if (rememberBookSettings) {
		currentBookSetting[imageLoader.usesImagePages ? @"imagePairings" : @"marks"] = [NSArray arrayWithArray:self.currentPagePairings];
	}
	[thumController didChangePairingInRange:NSMakeRange(first - 1, paired ? 2 : 1)];
}

- (IBAction)switchSingle:(id)sender
{
	if (!imageLoader.supportsSpreads) return;
	[self cancelSwitchback];
	if (readerLoad.pairingEnd) {
		[self cancelInFlightLoad];
		return;
	}
	[self collectReadyPages];
	if (readerLoad && !readerLoad.prefetch) {
		readerLoad.pairOnArrival = !readerLoad.pairOnArrival;
		return;
	}
	if (!firstImage) return;
	if (secondImage) {
		if (imageLoader.usesImagePages && ![readingSequence canPairImage:firstImage withImage:secondImage atIndex:nowPage - 2]) return;
		[imageMutableArray insertObject:secondImage atIndex:0];
		[secondImage release];
		secondImage = nil;
		[imageView setImage:firstImage];
		nowPage--;
		// The last page is no longer part of the visible range.
		[readingAnchor release];
		readingAnchor = nil;
		[self recordPairingAtPage:nowPage paired:NO];
	} else if (nowPage == [self pageCount]) {
		[self pairWithPreviousPage];
		return;
	} else {
		if (!imageMutableArray.count) {
			if (!readerLoad) [self scheduleLookaheadComposing:NO];
			readerLoad.pairOnArrival = !readerLoad.pairOnArrival;
			return;
		}
		if (![readingSequence canPairImage:firstImage withImage:imageMutableArray.firstObject atIndex:nowPage - 1]) return;
		secondImage = [[imageMutableArray objectAtIndex:0] retain];
		[imageMutableArray removeObjectAtIndex:0];
		// The composed-image cache is keyed by the last page of the spread.
		nowPage++;
		[self recordPairingAtPage:nowPage - 1 paired:YES];
		[self composeImage];
	}
	preservedCoverPage = 0;
	[readingSession showRange:NSMakeRange(self.co_firstImagePageIndex, secondImage ? 2 : 1) inSequence:readingSequence];
	[self scheduleLookaheadComposing:self.readsSpreads];
	[self setPageTextField];
}

// Update both commands before AppKit validates the visible items in Go.
- (void)menuNeedsUpdate:(NSMenu *)menu
{
	NSMenuItem *forward = [menu itemWithTag:COViewerForwardOnePage];
	if (forward.action != @selector(performViewerMenuAction:)) return;
	COViewerCommand *command = [self commandForAction:COViewerForwardOnePage grid:self.thumbnailMenuActive ? thumController : nil];
	BOOL hidden = command.state == COCommandUnavailable || command.action != COViewerForwardOnePage;
	forward.hidden = hidden;
	[menu itemWithTag:COViewerBackOnePage].hidden = hidden;
}

static NSArray<NSNumber *> *COSlideshowPresets(void)
{
	return @[@1, @2, @3, @5, @10, @15, @30, @60];
}

static NSString *COIntervalTitle(double seconds)
{
	return [NSString localizedStringWithFormat:NSLocalizedString(@"%@ sec", @""), @(round(seconds * 10) / 10)];
}

- (void)installSlideshowIntervalsInMenu:(NSMenu *)menu
{
	menu.delegate = self;
	NSMenuItem *standard = [menu addItemWithTitle:@"" action:@selector(changeSlideshowInterval:) keyEquivalent:@""];
	standard.target = self;
	for (NSNumber *seconds in COSlideshowPresets()) {
		NSMenuItem *item = [menu addItemWithTitle:COIntervalTitle(seconds.doubleValue)
										   action:@selector(changeSlideshowInterval:) keyEquivalent:@""];
		item.representedObject = seconds;
		item.target = self;
	}
	NSMenuItem *custom = [menu addItemWithTitle:NSLocalizedString(@"Custom…", @"")
										 action:@selector(customSlideshowInterval:) keyEquivalent:@""];
	custom.target = self;
}

- (NSTimeInterval)slideshowInterval
{
	return COSlideshowDelay(slideshowIntervalOverride > 0 ? slideshowIntervalOverride : [defaults doubleForKey:@"SlideshowDelay"]);
}

- (void)validateSlideshowIntervalItem:(NSMenuItem *)item
{
	BOOL selected = NO;
	if (item.action == @selector(customSlideshowInterval:)) {
		selected = slideshowIntervalOverride > 0 && ![COSlideshowPresets() containsObject:@(slideshowIntervalOverride)];
		item.title = selected ? [NSString stringWithFormat:NSLocalizedString(@"Custom (%@)…", @""), COIntervalTitle(slideshowIntervalOverride)]
							  : NSLocalizedString(@"Custom…", @"");
	} else if (item.representedObject) {
		selected = slideshowIntervalOverride == [item.representedObject doubleValue];
	} else {
		selected = slideshowIntervalOverride == 0;
		item.title = [NSString stringWithFormat:NSLocalizedString(@"Default (%@)", @""),
					  COIntervalTitle(COSlideshowDelay([defaults doubleForKey:@"SlideshowDelay"]))];
	}
	item.state = selected ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)scheduleSlideshowTimer
{
	if (!slideshowActivity) {
		slideshowActivity = [[NSProcessInfo.processInfo beginActivityWithOptions:NSActivityIdleDisplaySleepDisabled
			reason:NSLocalizedString(@"Slideshow", @"")] retain];
	}
	[timer invalidate];
	timer = [NSTimer scheduledTimerWithTimeInterval:self.slideshowInterval target:self
										  selector:@selector(doSlideshow) userInfo:nil repeats:YES];
}

- (void)changeSlideshowInterval:(NSMenuItem *)sender
{
	slideshowIntervalOverride = [sender.representedObject doubleValue];
	if (timer) [self scheduleSlideshowTimer];
}

- (void)customSlideshowInterval:(NSMenuItem *)sender
{
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"Slide Interval", @"");
	alert.informativeText = NSLocalizedString(@"Enter a value from 0.1 to 300 seconds.", @"");
	[alert addButtonWithTitle:NSLocalizedString(@"OK", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
	NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)] autorelease];
	NSNumberFormatter *format = [[[NSNumberFormatter alloc] init] autorelease];
	format.numberStyle = NSNumberFormatterDecimalStyle;
	format.usesGroupingSeparator = NO;
	format.maximumFractionDigits = 1;
	field.stringValue = [format stringFromNumber:@(self.slideshowInterval)];
	alert.accessoryView = field;
	alert.window.initialFirstResponder = field;
	while ([alert runModal] == NSAlertFirstButtonReturn) {
		double seconds = [format numberFromString:field.stringValue].doubleValue;
		if (COIsValidSlideshowDelay(seconds)) {
			slideshowIntervalOverride = round(seconds * 10) / 10;
			if (timer) [self scheduleSlideshowTimer];
			break;
		}
		NSBeep();
		[field selectText:nil];
	}
}

- (BOOL)stopSlideshow
{
	if (!timer) return NO;
	[timer invalidate];
	timer = nil;
	if (slideshowActivity) {
		[NSProcessInfo.processInfo endActivity:slideshowActivity];
		[slideshowActivity release];
		slideshowActivity = nil;
	}
	[imageView setSlideshow:NO];
	if ([window respondsToSelector:@selector(refreshCursorAutoHide)]) {
		[(CustomWindow *)window refreshCursorAutoHide];
	}
	return YES;
}

-(IBAction)slideshow:(id)sender
{
	if ([window isVisible]) {		
		[NSCursor setHiddenUntilMouseMoves:YES];
		if (![self stopSlideshow]) {
			[self scheduleSlideshowTimer];
			[imageView setSlideshow:YES];
		}
		if ([window respondsToSelector:@selector(refreshCursorAutoHide)]) {
			[(CustomWindow *)window refreshCursorAutoHide];
		}
	}
}

-(void)doSlideshow
{
	// Opening a sibling is asynchronous. A second request would cancel the first.
	if (self.isOpeningBook) return;
	[self collectReadyPages];
	useComposedImage = YES;
	[self imageDisplay];
}

- (void)switchSingleWithPage:(int)page
{
	if (!imageLoader.supportsSpreads) return;
	if (secondImage && page == [self nowPage]) {
		[self switchSingle:nil];
	} else {
		[self collectReadyPages];
		[self recordPairingAtPage:page paired:NO];
	}
}

- (void)switchBindWithPage:(int)page
{
	if (!imageLoader.supportsSpreads) return;
	int count = [self pageCount];
	if (page < 1 || page > count || count < 2) return;
	int first = page == count ? page - 1 : page;
	if (!secondImage && page == nowPage) {
		[self switchSingle:nil];
	} else {
		[self collectReadyPages];
		[self recordPairingAtPage:first paired:YES];
	}
}

// A deletion can remove several named entries at one position. Keep just
// those entries and their list indexes, never an entire book or a snapshot
// of unrelated marks. Sorting changes page numbers, not the item identity.
- (BOOL)changeBookmarkIndexes:(NSIndexSet *)indexes inserting:(NSArray *)marks item:(NSString *)item
					  action:(NSString *)name folder:(COFolderGrid *)folder
{
	NSArray *bookmarks = folder.bookmarks ?: bookmarkArray;
	COImageLoader *loader = folder.sequence.loader ?: imageLoader;
	NSUndoManager *manager = folder.undoManager ?: self.bookmarkUndoManager;
	BOOL replay = manager.isUndoing || manager.isRedoing;
	NSArray *inverse = nil;
	NSMutableArray *updated = [NSMutableArray arrayWithArray:bookmarks];
	if (marks) {
		if (indexes.lastIndex >= bookmarks.count + marks.count) return NO;
		if (replay && loader.mode == COImageLoaderModeDirectory) {
			marks = [self mappedShelfBookmarks:marks loader:loader];
		} else if (replay && item) {
			NSUInteger page = [completeMutableArray indexOfObject:item];
			if (page == NSNotFound) return NO;
			NSMutableArray *mapped = [NSMutableArray arrayWithCapacity:marks.count];
			for (NSDictionary *mark in marks) {
				NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithDictionary:mark];
				NSNumber *number = @(page + 1);
				copy[@"page"] = [mark[@"page"] isKindOfClass:NSString.class] ? number.stringValue : number;
				[mapped addObject:copy];
			}
			marks = mapped;
		}
		[updated insertObjects:marks atIndexes:indexes];
	} else {
		if (indexes.lastIndex >= bookmarks.count) return NO;
		inverse = [bookmarks objectsAtIndexes:indexes];
		[updated removeObjectsAtIndexes:indexes];
	}
	if (![self commitBookmarkList:updated.count ? updated : nil folder:folder]) return NO;
	BOOL begin = manager.groupingLevel == 0;
	if (begin) [manager beginUndoGrouping];
	__weak COFolderGrid *owner = folder;
	BOOL folderEdit = folder != nil;
	[manager registerUndoWithTarget:self handler:^(Controller *target) {
		if (folderEdit && (!owner || owner != target.folderGrid)) return;
		[target changeBookmarkIndexes:indexes inserting:inverse item:item action:name folder:owner];
	}];
	[manager setActionName:name];
	if (begin) [manager endUndoGrouping];
	[self setBookmarkMenu];
	if (replay && thumController.isVisible) [thumController refreshBookmarkIndicators];
	return YES;
}

- (BOOL)removeBookmarkWithPage:(int)page
{
	return [self removeBookmarkWithPage:page folder:nil];
}

- (BOOL)removeBookmarkWithPage:(int)page folder:(COFolderGrid *)folder
{
	COReadingSequence *sequence = folder.sequence ?: readingSequence;
	if (sequence.loader.showsEmptyPlaceholder) return NO;
	NSArray *bookmarks = folder.bookmarks ?: bookmarkArray;
	NSIndexSet *matches = [bookmarks indexesOfObjectsPassingTest:^BOOL(NSDictionary *mark, NSUInteger index, BOOL *stop) {
		if (folder) return [mark[@"page"] intValue] == page && [COReadingSequence bookmark:mark belongsToItems:sequence.items];
		return [self bookmark:mark matchesPage:page];
	}];
	if (!matches.count) return NO;
	NSString *item = [sequence positionAtIndex:page - 1].item;
	return [self changeBookmarkIndexes:matches inserting:nil item:item action:NSLocalizedString(@"Bookmark Removal", @"") folder:folder];
}

- (void)addBookmarkWithPage:(int)page
{
	[self addBookmarkWithPage:page folder:nil];
}

- (void)addBookmarkWithPage:(int)page folder:(COFolderGrid *)folder
{
	COReadingSequence *sequence = folder.sequence ?: readingSequence;
	COReadingPosition *position = [sequence positionAtIndex:page - 1];
	if (!position) return;
	NSUInteger count = (folder.bookmarks ?: bookmarkArray).count;
	NSString *name = position.cover ? position.item.lastPathComponent : [NSString stringWithFormat:@"bookmark%lu", count + 1];
	NSMutableDictionary *mark = [NSMutableDictionary dictionaryWithDictionary:@{@"name":name, @"page":@(page).stringValue}];
	if (sequence.loader.mode == COImageLoaderModeDirectory) {
		NSDictionary *item = [self shelfItemForPosition:position];
		if (!item) return;
		mark[@"shelfItem"] = item;
	}
	[self changeBookmarkIndexes:[NSIndexSet indexSetWithIndex:count] inserting:@[mark]
		item:position.item action:NSLocalizedString(@"Bookmark Addition", @"") folder:folder];
}
- (void)trashLeft
{
	[self trashPosition:[imageView positionForSlot:COShelfLeft]];
}

- (void)trashRight
{
	[self trashPosition:[imageView positionForSlot:COShelfRight]];
}

- (void)reportChangedOriginal
{
	if (!window || window.attachedSheet) { NSBeep(); return; }
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"The original file could not be verified.", @"");
	alert.informativeText = NSLocalizedString(@"Reopen the item and check its contents before moving it to the Trash.", @"");
	[alert beginSheetModalForWindow:window completionHandler:nil];
}

- (void)confirmTrashOfFile:(COOriginalFile *)file completion:(void (^)(BOOL))completion
{
	if (!window || window.attachedSheet) return;
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"Move to Trash", @"");
	alert.informativeText = [NSString localizedStringWithFormat:
		NSLocalizedString(@"Do you really want to move %@ to the trash?", @""), file.path.lastPathComponent];
	[alert addButtonWithTitle:NSLocalizedString(@"Move to Trash", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")].keyEquivalent = @"\e";
	[alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse result) {
		completion(result == NSAlertFirstButtonReturn);
	}];
}

- (BOOL)moveOriginalToTrash:(COOriginalFile *)file error:(NSError **)error
{
	return [NSFileManager.defaultManager trashItemAtURL:[NSURL fileURLWithPath:file.path] resultingItemURL:NULL error:error];
}

- (void)trashPosition:(COReadingPosition *)position
{
	if (![position belongsTo:readingSequence]) return;
	COOriginalFile *file = position.originalForFileAction;
	if (!file) { [self reportChangedOriginal]; return; }
	[self confirmTrashOfFile:file completion:^(BOOL confirmed) {
		if (!confirmed || ![position belongsTo:readingSequence]) return;
		if (!file.isUnchanged) { [self reportChangedOriginal]; return; }
		NSError *error = nil;
		if (![self moveOriginalToTrash:file error:&error] && error) [NSApp presentError:error];
	}];
}
@end
