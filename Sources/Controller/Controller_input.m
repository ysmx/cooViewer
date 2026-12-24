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

@interface Controller (SortPrivate)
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
}

- (void)co_performShowThumbnail
{
	[self showThumbnail];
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
	return readerLoad && !readerLoad.prefetch ? readerLoad.index : self.co_firstImagePageIndex;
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
}

- (void)setInfoString:(NSString *)string
{
	[imageView setInfoString:string];
}

#pragma mark page navigation (nextpage/halfnext/toppage/skip/backskip)

- (void)co_performNextPage
{
	if ([self stepShelfBy:1]) return;
	if (readerLoad && !readerLoad.prefetch) {
		if (self.readsSpreads) {
			// A pair's width is unknown until both page sizes are available.
			[readerLoad deferStep:COReaderNext];
		} else if (readerLoad.index + 1 < self.pageCount) {
			[self goTo:readerLoad.index + 1 array:nil];
		} else if (self.wrapsWithinBook) [self goToFirst];
		else [self continueToSiblingForward:YES scrollToEnd:NO];
		return;
	}
	[self collectReadyPages];
	useComposedImage = YES;
	[self imageDisplay];
}

- (void)co_performHalfNext
{
	if (readerLoad && !readerLoad.prefetch) {
		if (readerLoad.backwardPair || readerLoad.step != COReaderStay)
			[readerLoad deferStep:COReaderHalfNext];
		else if (readerLoad.index + 1 < self.pageCount)
			[self goTo:readerLoad.index + 1 array:nil];
		else [self co_performNextPage];
		return;
	}
	if ([self stepShelfBy:1]) return;
	[ViewerPageNavigation performHalfNextWithHost:self];
}

- (void)co_performTopPage
{
	[ViewerPageNavigation performTopPageWithHost:self];
}

- (void)co_performSkip:(int)value
{
	[ViewerPageNavigation performSkipWithHost:self value:value];
}

- (void)co_performBackskip:(int)value
{
	[ViewerPageNavigation performBackskipWithHost:self value:value];
}

#pragma mark action

static BOOL COIgnoresKeyRepeat(NSInteger action)
{
	// Holding a position key must not toggle reader controls after the grid closes.
	return COIsBookNavigation(action) ||
		action == COViewerRememberPosition || action == COViewerSwitchback ||
		action == 10 || action == 12 || action == 18 || action == 20 || action == 34;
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
		if (openPageLoadPending || (previous && ![previous isEqual:owner])) {
			keyPresses[key] = NSNull.null;
			return NO;
		}
	}
	keyPresses[key] = owner;
	return YES;
}

- (void)endKeyPress:(NSEvent *)event
{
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
	return [prefController inKeyEdit] || (!NSApp.modalWindow &&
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
	UpdateSystemActivity( OverallAct );
	//UpdateSystemActivity(UsrActivity);
	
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
	
	if ([prefController inKeyEdit]) {
		[prefController setKeyCharacters:characters];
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

- (void)repeatRemoteButton:(NSTimer *)timer
{
	if (timer != remoteRepeatTimer) return;
	unichar key = [timer.userInfo unsignedIntValue] >> EVENT_TO_HOLD_EVENT_OFFSET;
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
	NSArray *mode = fitScreenMode == 1 ? keyArrayMode2 : (fitScreenMode >= 2 ? keyArrayMode3 : nil);
	for (NSArray *bindings in @[mode ?: @[], keyArray ?: @[]]) {
		ViewerActionResolution *binding = [ViewerActionResolver resolveKeyActionWithCharacter:key modifier:0 bindings:bindings
			readFromLeft:self.readFromLeft];
		if (binding && !(self.isBookShelf && key == 'l' && binding.action == 34)) return 0;
	}
	return key;
}

static unsigned short COShelfKeyCode(COShelfSlot slot)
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
		character = NSDeleteCharacter;
		if ([imageView pageMover]) {
			[imageView deletePageDigit];
			return;
		}
	} 
	
	unsigned int cMod = COKeyModifierMaskForEvent(sender, character, YES);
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
	int mode = MIN(fitScreenMode, 2);
	if (mode > 0 && [self getKeyAction:character mod:cMod mode:mode slideshow:slideshow repeating:repeating]) return;
	[self getKeyAction:character mod:cMod mode:0 slideshow:slideshow repeating:repeating];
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
		modifier:cMod bindings:bindings ?: @[] readFromLeft:[self readFromLeft]];
	if (!resolution) return NO;
	if (repeating && COIgnoresKeyRepeat(resolution.action)) return YES;
	[self performViewerAction:resolution.action binding:resolution.binding slideshow:slideshow];
	return YES;
}

- (IBAction)performViewerMenuAction:(NSMenuItem *)sender
{
	NSEvent *event = NSApp.currentEvent;
	if (event.type == NSEventTypeKeyDown && (![self acceptKeyEvent:event surface:COInputReader] ||
		(COIgnoresKeyRepeat(sender.tag) && event.isARepeat))) return;
	[self stopSlideshow];
	useComposedImage = NO;
	[self performViewerAction:(int)sender.tag binding:nil slideshow:NO];
}

- (void)performViewerAction:(int)action binding:(NSDictionary *)dic slideshow:(BOOL)slideshow
{
	switch (action) {
		case COViewerFirstFolder: [self firstFolder]; break;
		case COViewerLastFolder: [self lastFolder]; break;
		case COViewerOpenSelectedItem: [self openSelectedItem]; break;
		case COViewerParentFolder: [self openParentFolder]; break;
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

		case 2:
			//halfnext
			[self co_performHalfNext];
			break;

		case 3:
			//halfprev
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

		case 6:
			//nextbookmark
			[self collectReadyPages];
			[self nextBookmark];
			break;

		case 7:
			//prevbookmark
			[self collectReadyPages];
			[self backBookmark];
			break;

		case COViewerNextFolder:
			//nextfolder
			[self collectReadyPages];
			[self nextFolder];
			break;

		case COViewerPreviousFolder:
			//prevfolder
			[self collectReadyPages];
			[self backFolder];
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

		case 15:
			//origRight
			[self co_performOrigRight];
			break;

		case 16:
			//origLeft
			[self co_performOrigLeft];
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
		case 22:
			//show in finder R
			[self co_performShowInFinderRight];
			break;
		case 23:
			//showInFinderL
			[self co_performShowInFinderLeft];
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
		case 43:
			//trashRight
			[self trashRight];
			break;
		case 44:
			//trashLeft
			[self trashLeft];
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
		case 48:
			//openTheLastPage
			[Controller co_performMenuAction:@selector(openTheLastPage:) inMenu:NSApp.mainMenu];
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
	
	int button = (int)[sender buttonNumber];
	pointerPosition = [[imageView positionForEvent:sender] retain];
	unsigned int cMod = 0;
	BOOL shift = ([sender modifierFlags] & NSEventModifierFlagShift) ? YES : NO;
	BOOL option = ([sender modifierFlags] & NSEventModifierFlagOption) ? YES : NO;
	BOOL control = ([sender modifierFlags] & NSEventModifierFlagControl) ? YES : NO;
	
	if (shift) {
		cMod += 1;
	}
	if (option) {
		cMod += 2;
	}
	if (control) {
		cMod += 4;
	}
	
	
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
	if (fitScreenMode == 0) {
		[self getMouseAction:button mod:cMod mode:0 left:leftBool];
	} else if (fitScreenMode == 1 || fitScreenMode == 3) {
		if (![self getMouseAction:button mod:cMod mode:1 left:leftBool]) {
			[self getMouseAction:button mod:cMod mode:0 left:leftBool];
		}
	} else if (fitScreenMode == 2) {
		if (![self getMouseAction:button mod:cMod mode:2 left:leftBool]) {
			[self getMouseAction:button mod:cMod mode:0 left:leftBool];
		}
	}
	[pointerPosition release];
	pointerPosition = nil;
}

- (void)multiTouchAction:(NSEvent*)sender action:(int)action
{
	pointerPosition = [[imageView positionForEvent:sender] retain];
	unsigned int cMod = 0;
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
	BOOL shift = ([sender modifierFlags] & NSEventModifierFlagShift) ? YES : NO;
	BOOL option = ([sender modifierFlags] & NSEventModifierFlagOption) ? YES : NO;
	BOOL control = ([sender modifierFlags] & NSEventModifierFlagControl) ? YES : NO;
	
	if (shift) {
		cMod += 1;
	}
	if (option) {
		cMod += 2;
	}
	if (control) {
		cMod += 4;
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
	if (fitScreenMode == 0) {
		[self getMouseAction:button mod:cMod mode:0 left:leftBool];
	} else if (fitScreenMode == 1) {
		if (![self getMouseAction:button mod:cMod mode:1 left:leftBool]) {
			[self getMouseAction:button mod:cMod mode:0 left:leftBool];
		}
	} else if (fitScreenMode == 2 || fitScreenMode == 3) {
		if (![self getMouseAction:button mod:cMod mode:2 left:leftBool]) {
			[self getMouseAction:button mod:cMod mode:0 left:leftBool];
		}
	}
	[pointerPosition release];
	pointerPosition = nil;
}

- (void)gestureAction:(NSEvent*)sender moved:(int)moved
{
	int button = (int)[sender buttonNumber];
	pointerPosition = [[imageView positionForEvent:sender] retain];
	unsigned int cMod = 0;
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
	BOOL shift = ([sender modifierFlags] & NSEventModifierFlagShift) ? YES : NO;
	BOOL option = ([sender modifierFlags] & NSEventModifierFlagOption) ? YES : NO;
	BOOL control = ([sender modifierFlags] & NSEventModifierFlagControl) ? YES : NO;
	
	if (shift) {
		cMod += 1;
	}
	if (option) {
		cMod += 2;
	}
	if (control) {
		cMod += 4;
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
	if (fitScreenMode == 0) {
		if (![self getMouseAction:button mod:cMod mode:0 left:leftBool]) {
			[self getMouseAction:button mod:100 mode:0 left:leftBool];
		}
	} else if (fitScreenMode == 1) {
		if (![self getMouseAction:button mod:cMod mode:1 left:leftBool]) {
			if (![self getMouseAction:button mod:cMod mode:0 left:leftBool]) {
				if (![self getMouseAction:button mod:100 mode:1 left:leftBool]) {
					[self getMouseAction:button mod:100 mode:0 left:leftBool];
				}
			}
		}
	} else if (fitScreenMode == 2 || fitScreenMode == 3) {
		if (![self getMouseAction:button mod:cMod mode:2 left:leftBool]) {
			if (![self getMouseAction:button mod:cMod mode:0 left:leftBool]) {
				if (![self getMouseAction:button mod:100 mode:2 left:leftBool]) {
					[self getMouseAction:button mod:100 mode:0 left:leftBool];
				}
			}
		}
	}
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
						if (step && ![self stepShelfBy:step]) [self goTo:pointerPosition.index array:nil];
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
					//ContextualMenu
					[NSMenu popUpContextMenu:[imageView menu] withEvent:[NSApp currentEvent] forView:imageView];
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
	[self stopSlideshow];
	[self collectReadyPages];
	if ([[sender title] isEqualToString:NSLocalizedString(@"Add Bookmark", @"")]) {
		if ([pointerPosition belongsTo:readingSequence]) [self addBookmarkWithPage:pointerPosition.index + 1];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Remove Bookmark", @"")]) {
		if ([pointerPosition belongsTo:readingSequence]) [self removeBookmarkWithPage:pointerPosition.index + 1];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Go to LastPage", @"")]){
		[self goToLast];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Go to FirstPage", @"")]){
		[self goToFirst];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Next Bookmark", @"")]){
		[self nextBookmark];	
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Previous Bookmark", @"")]){
		[self backBookmark];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Previous Folder", @"")]){
		[self backFolder];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Next Folder", @"")]){
		[self nextFolder];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Show Thumbnail", @"")]){
		[self showThumbnail];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"View at Original Size", @"")]){
		[self showOriginal:pointerPosition onRight:[sender tag] == self.readFromLeft];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Show in Finder", @"")]){
		[self revealPosition:pointerPosition];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Start Slideshow", @"")]) {
		[self slideshow:self];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Stop Slideshow", @"")]) {
		[self setPageTextField];
		/*既に止まってる*/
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
	if (![position belongsTo:readingSequence] || !position.originalPath.length) return;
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
	if (readerLoad && !readerLoad.prefetch && (index == readerLoad.index || index == readerLoad.index + 1)) {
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
	[fullImagePanel setTitle:[NSString stringWithFormat:@"original %@", [completeMutableArray[index] lastPathComponent]]];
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
}

- (void)applyReadMode:(int)mode rememberForBook:(BOOL)remember
{
	if (imageLoader && !imageLoader.supportsSpreads && !self.isBookShelf) mode |= 2;
	if (readMode == mode) {
		return;
	}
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
	
	
	if (readMode == 1) {
		[imageView setInfoString:[NSString stringWithFormat:@"read:left to right"]];
	} else if (readMode == 2) {
		[imageView setInfoString:[NSString stringWithFormat:@"read:right to left(single)"]];
	} else if (readMode == 3) {
		[imageView setInfoString:[NSString stringWithFormat:@"read:left to right(single)"]];
	} else if (readMode == 0) {
		[imageView setInfoString:[NSString stringWithFormat:@"read:right to left"]];
	}
}
- (void)setSortMode:(int)mode page:(int)p
{
	[self setSortMode:mode descending:sortDescending page:p];
}

- (void)setSortMode:(int)mode descending:(BOOL)descending page:(int)p
{
	// A completed proposal belongs to the old ordering.
	[self cancelInFlightLoad];
	[imageView cancelPointerInteraction];

	// A folder listing can mix covers and images. Keep its selected entry.
	COReadingPosition *selection = readingSequence.listing && (firstImage || self.isBookShelf)
		? [self positionAtIndex:self.co_firstImagePageIndex] : nil;
	BOOL orderChanged = mode == 1 || sortMode != mode || sortDescending != descending;
	// A date sort can produce a new order even when the same menu item was chosen.
	sortMode = mode;
	sortDescending = descending;
	NSString *direction = sortDescending ? @"(desc)" : @"(asc)";
	if ((mode == 2 || mode == 3) && [imageLoader canSortByDate]) {
		NSFileAttributeKey key = mode == 2 ? NSFileCreationDate : NSFileModificationDate;
		[completeMutableArray setArray:[ViewerFileSort paths:completeMutableArray sortedByDate:key]];
		NSString *title = mode == 2 ? @"Creation Date" : @"Modification Date";
		[imageView setInfoString:[NSString stringWithFormat:@"sort:%@%@", title, direction]];
	} else if (mode == 1) {
		// Fisher-Yates shuffle
		for (NSInteger i = (NSInteger)[completeMutableArray count] - 1; i > 0; i--) {
			NSInteger j = (NSInteger)arc4random_uniform((uint32_t)(i + 1));
			[completeMutableArray exchangeObjectAtIndex:(NSUInteger)i withObjectAtIndex:(NSUInteger)j];
		}
		[imageView setInfoString:@"sort:shuffle"];
	} else {
		[completeMutableArray sortUsingSelector:@selector(finderCompareS:)];
		if (mode == 0) [imageView setInfoString:[@"sort:name" stringByAppendingString:direction]];
	}
	if ([self co_sortModeSupportsDescending:sortMode] && sortDescending) {
		NSArray *reversedArray = [[completeMutableArray reverseObjectEnumerator] allObjects];
		[completeMutableArray setArray:reversedArray];
	}
	if (orderChanged || ![readingSequence.items isEqualToArray:completeMutableArray]) {
		// The old pixels no longer identify the same positions after a sort.
		// Drop them before exposing the new order to hit tests and file actions.
		if (!self.isBookShelf) [self clearDisplayedPages];
		[self renewReadingSequence];
		preservedCoverPage = 0;
		if (imageLoader.mode == COImageLoaderModeDirectory) [self remapShelfPositions];
		if (selection && p >= 0) p = (int)[completeMutableArray indexOfObject:selection.item];
		if (!self.isBookShelf) [self forgetSwitchbackPositionsInCurrentBook];
		[screenCacheArray removeAll];
	}
	// Never persist shuffle (mode==1) to book settings — shuffle is always started explicitly
	if (rememberBookSettings && p>-1 && mode != 1) {
		[currentBookSetting setObject:[NSNumber numberWithInt:mode] forKey:@"sortMode"];
		[currentBookSetting setObject:[NSNumber numberWithBool:sortDescending] forKey:@"sortDescending"];
	}
	
	if (p >= 0) [self goTo:p array:nil];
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
	if (range.length == 2 && [imageMutableArray count] >= 2 &&
		(![self isSmallImage:[imageMutableArray objectAtIndex:0] page:nowPage+1] ||
		 ![self isSmallImage:[imageMutableArray objectAtIndex:1] page:nowPage+2])) {
		[imageMutableArray removeObjectAtIndex:0];
		nowPage++;
		[self lookahead];
	}
	[self imageDisplay];
	if (readerLoad && !readerLoad.prefetch)
		readerLoad.backwardPair = range.length == 2 && readerLoad.index == range.location;
}

- (void)displayPreviousRange:(NSRange)range scrollToEnd:(BOOL)scrollToEnd
{
	[self displayPreviousRange:range];
	if (readerLoad && !readerLoad.prefetch) readerLoad.scrollToEnd = scrollToEnd;
	else if (scrollToEnd) [imageView scrollToLast];
}

- (void)moveBackwardHalfStep:(BOOL)half scrollToEnd:(BOOL)scrollToEnd
{
	if (![self pageCount]) return;
	if ([self stepShelfBy:-1]) return;
	BOOL pending = readerLoad && !readerLoad.prefetch;
	if (pending && (readerLoad.backwardPair || readerLoad.step != COReaderStay)) {
		[readerLoad deferStep:half ? COReaderHalfPrevious : COReaderPrevious];
		readerLoad.scrollToEnd = scrollToEnd;
		return;
	}
	NSRange range = [ViewerPageNavigation previousRangeForEnd:pending ? readerLoad.index + 1 : nowPage count:[self pageCount]
		paired:!pending && secondImage != nil spread:self.readsSpreads half:half wrap:self.wrapsWithinBook];
	if (range.length) {
		[self displayPreviousRange:range scrollToEnd:scrollToEnd];
	} else {
		[self continueToSiblingForward:NO scrollToEnd:scrollToEnd];
	}
}

- (void)prevPage { [self moveBackwardHalfStep:NO scrollToEnd:NO]; }
- (void)halfprevPage { [self moveBackwardHalfStep:YES scrollToEnd:NO]; }

- (void)goToLast
{
	if (nowPage >= [self pageCount] && (!readerLoad || readerLoad.prefetch)) return;
	useComposedImage = NO;
	NSUInteger count = [self pageCount];
	NSUInteger width = MIN(count, self.readsSpreads ? 2 : 1);
	[self displayPreviousRange:NSMakeRange(count - width, width)];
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
-(void)showThumbnail
{	
	[self endKeyRepeats];
	if (pendingSiblingAction && pendingShelfBoundary) [self cancelPendingNavigation];
	if (self.isBookShelf) [imageView finishShelfMotion];
	if (secondImage) {
		int temp = nowPage;
		temp--;
		[thumController showThumbnail:temp];
	} else {
		[thumController showThumbnail:nowPage];
	}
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
	NSMutableArray *pages = [NSMutableArray arrayWithCapacity:bookmarkArray.count];
	for (NSDictionary *bookmark in [self availableBookmarks]) {
		[pages addObject:@([bookmark[@"page"] intValue])];
	}
	int current = [self nowPage];
	return forward ? [ViewerBookmarkSearch nextBookmarkPageWithBookmarkPages:pages currentEffectivePage:current]
		: [ViewerBookmarkSearch previousBookmarkPageWithBookmarkPages:pages currentEffectivePage:current];
}

- (void)nextBookmark
{
	NSNumber *target = [self bookmarkPageForward:YES];
	if (target) [self co_jumpToBookmarkPage:target.intValue];
}

- (void)backBookmark
{
	NSNumber *target = [self bookmarkPageForward:NO];
	if (target) [self co_jumpToBookmarkPage:target.intValue];
}

- (NSMenuItem *)siblingForAction:(NSInteger)action
{
	NSMutableArray *enabled = [NSMutableArray array];
	NSUInteger current = NSNotFound;
	for (NSMenuItem *item in openSameFolderMenuItem.submenu.itemArray) {
		if (!item.enabled || !item.representedObject) continue;
		if (item.state == NSControlStateValueOn) current = enabled.count;
		[enabled addObject:item];
	}
	NSUInteger count = enabled.count;
	if (!count || (count == 1 && (action == COViewerNextFolder || action == COViewerPreviousFolder))) return nil;
	NSUInteger target = 0;
	if (action == COViewerLastFolder) target = count - 1;
	else if (action == COViewerNextFolder) target = current == NSNotFound ? 0 : (current + 1) % count;
	else if (action == COViewerPreviousFolder) target = current == NSNotFound || current == 0 ? count - 1 : current - 1;
	NSMenuItem *item = enabled[target];
	if (target == current || [item.representedObject isEqual:currentBookPath]) return nil;
	return item;
}

- (void)openPendingSiblingIfReady
{
	if (!pendingSiblingAction || siblingScan) return;
	if (pendingShelfBoundary && (imageView.isShelfMoving || !firstImage)) return;
	NSInteger action = pendingSiblingAction;
	pendingSiblingAction = 0;
	NSMenuItem *item = [self siblingForAction:action];
	// The ends step inward past a sibling that cannot be shown.
	NSInteger step = action == COViewerPreviousFolder || action == COViewerLastFolder ? -1 : 1;
	if (item) [self openFromSameDir:item start:pendingSiblingStart scrollToEnd:pendingSiblingScroll step:step];
}

// Sibling discovery, the slide and its center cover can finish in any order.
// Only a move off the visible shelf needs that cover. The grid has its own
// endpoint and can be several rows away from the reader behind it.
- (void)requestSibling:(NSInteger)action crossingEdge:(BOOL)crossing scrollToEnd:(BOOL)scrollToEnd
{
	pendingSiblingAction = action;
	pendingShelfBoundary = crossing && self.isBookShelf && !thumController.isVisible && !fullImagePanel.isVisible;
	pendingSiblingStart = COSiblingFirstPage;
	if (crossing && loopCheck == COLoopContinueReading)
		pendingSiblingStart = action == COViewerPreviousFolder ? COSiblingLastPage : COSiblingResume;
	pendingSiblingScroll = scrollToEnd;
	[self openPendingSiblingIfReady];
}

- (BOOL)isOpeningBook { return openPageLoadPending || pendingSiblingAction != 0; }
- (BOOL)wrapsWithinBook { return loopCheck == COLoopWithinBook; }

// Explicit first-page navigation also preserves the destination's saved
// position for a later resume. Only ordinary forward continuation resumes.
- (BOOL)continueToSiblingForward:(BOOL)forward scrollToEnd:(BOOL)scrollToEnd
{
	if (loopCheck != COLoopSiblingFirstPage && loopCheck != COLoopContinueReading) return NO;
	// A single grid can be both ends. Let the latest direction replace a
	// pending move during discovery, but never restart a load on key repeat.
	if (!openPageLoadPending) {
		if (!forward) [self collectReadyPages];
		[self requestSibling:forward ? COViewerNextFolder : COViewerPreviousFolder crossingEdge:YES scrollToEnd:scrollToEnd];
	}
	return YES;
}

- (void)firstFolder { [self requestSibling:COViewerFirstFolder crossingEdge:NO scrollToEnd:NO]; }
- (void)lastFolder { [self requestSibling:COViewerLastFolder crossingEdge:NO scrollToEnd:NO]; }
- (void)nextFolder { [self requestSibling:COViewerNextFolder crossingEdge:NO scrollToEnd:NO]; }
- (void)backFolder { [self requestSibling:COViewerPreviousFolder crossingEdge:NO scrollToEnd:NO]; }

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

- (void)moveShelfOriginalToIndex:(int)target
{
	// The original-size panel may have opened on either neighbor of the center.
	int count = self.pageCount;
	if (!count) return;
	if (target < 0 || target >= count) {
		if (self.wrapsWithinBook) target = target < 0 ? count - 1 : 0;
		else {
			[self continueToSiblingForward:target >= count scrollToEnd:NO];
			return;
		}
	}
	[self goTo:target array:nil];
	[self displayOriginalPageAtIndex:target];
}

- (void)nextOriginal
{
	int target = originalPageIndex + 1;
	if (self.isBookShelf) {
		[self moveShelfOriginalToIndex:target];
		return;
	}
	if (target > [self co_secondImagePageIndex]) {
		[self imageDisplay];
		if (target >= [self pageCount]) {
			// Either stay here or let the asynchronous book load update the panel.
			if (!self.wrapsWithinBook) return;
			target = 0;
		}
	}
	[self displayOriginalPageAtIndex:target];
}

- (void)prevOriginal
{
	int target = originalPageIndex - 1;
	if (self.isBookShelf) {
		[self moveShelfOriginalToIndex:target];
		return;
	}
	if (target < [self co_firstImagePageIndex]) {
		[self prevPage];
		if (target < 0) {
			if (!self.wrapsWithinBook) return;
			target = [self pageCount] - 1;
		}
	}
	[self displayOriginalPageAtIndex:target];
}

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
	[imageView setInfoString:@"Add bookmark"];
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
	if (b) [imageView setInfoString:[NSString stringWithFormat:@"Remove bookmark"]];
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
- (void)removeSupersededPagePairings
{
	if (marksArray.count < 2) return;
	NSMutableIndexSet *claimed = [NSMutableIndexSet indexSet];
	for (NSUInteger i = marksArray.count; i > 0; --i) {
		NSString *mark = marksArray[i - 1];
		if (![mark isKindOfClass:NSString.class]) continue;
		int first = mark.intValue;
		BOOL paired = [mark containsString:@"-"];
		if (first < 1 || first == INT_MAX || ![mark isEqualToString:COPagePairingMark(first, paired)]) continue;
		NSRange pages = NSMakeRange(first, paired ? 2 : 1);
		if ([claimed intersectsIndexesInRange:pages]) [marksArray removeObjectAtIndex:i - 1];
		[claimed addIndexesInRange:pages];
	}
}

- (void)recordPairingAtPage:(int)first paired:(BOOL)paired
{
	if (first < 1 || first > [self pageCount] - (paired ? 1 : 0)) return;
	[marksArray addObject:COPagePairingMark(first, paired)];
	[self removeSupersededPagePairings];
	if (rememberBookSettings) currentBookSetting[@"marks"] = [NSArray arrayWithArray:marksArray];
}

- (IBAction)switchSingle:(id)sender
{
	if (!imageLoader.supportsSpreads) return;
	[self collectReadyPages];
	if (readerLoad && !readerLoad.prefetch) {
		readerLoad.pairOnArrival = !readerLoad.pairOnArrival;
		return;
	}
	if (!firstImage) return;
	if (secondImage) {
		[imageMutableArray insertObject:secondImage atIndex:0];
		[secondImage release];
		secondImage = nil;
		[imageView setImage:firstImage];
		nowPage--;
		[self recordPairingAtPage:nowPage paired:NO];
	} else if (nowPage == [self pageCount]) {
		// The last page can only pair with its predecessor.
		if (nowPage < 2) return;
		BOOL pair = ![self isSmallImage:firstImage page:nowPage];
		[self recordPairingAtPage:pair ? nowPage - 1 : nowPage paired:pair];
		return;
	} else {
		if (!imageMutableArray.count) {
			if (!readerLoad) [self scheduleLookaheadComposing:NO];
			readerLoad.pairOnArrival = !readerLoad.pairOnArrival;
			return;
		}
		secondImage = [[imageMutableArray objectAtIndex:0] retain];
		[imageMutableArray removeObjectAtIndex:0];
		// The composed-image cache is keyed by the last page of the spread.
		nowPage++;
		[self recordPairingAtPage:nowPage - 1 paired:YES];
		[self composeImage];
	}
	preservedCoverPage = 0;
	displayedEnd = nowPage;
	[self scheduleLookaheadComposing:self.readsSpreads];
	[self setPageTextField];
}

// Leave key handling to the viewer so text fields and other panels keep their input.
- (BOOL)menuHasKeyEquivalent:(NSMenu *)menu forEvent:(NSEvent *)event target:(id *)target action:(SEL *)action
{
	return NO;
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
	[menu addItem:[NSMenuItem separatorItem]];
	[menu addItemWithTitle:NSLocalizedString(@"Slide Interval", @"") action:NULL keyEquivalent:@""];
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
	[dontSleepTimer invalidate];
	dontSleepTimer = nil;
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
			if (dontSleepTimer == nil) {
				dontSleepTimer = [NSTimer scheduledTimerWithTimeInterval:25.0
																  target:self
																selector:@selector(dontSleep)
																userInfo:NULL
																 repeats:YES];
			}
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
	if (openPageLoadPending) return;
	[self collectReadyPages];
	useComposedImage = YES;
	[self imageDisplay];
}

-(void)dontSleep
{
	UpdateSystemActivity( OverallAct );
	//UpdateSystemActivity( UsrActivity );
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
	if (!secondImage && first == nowPage) {
		[self switchSingle:nil];
	} else {
		[self collectReadyPages];
		[self recordPairingAtPage:first paired:YES];
	}
}

- (BOOL)removeBookmarkWithPage:(int)page
{
	if (imageLoader.showsEmptyPlaceholder) return NO;
	NSIndexSet *matches = [bookmarkArray indexesOfObjectsPassingTest:^BOOL(NSDictionary *mark, NSUInteger index, BOOL *stop) {
		return [self bookmark:mark matchesPage:page];
	}];
	if (!matches.count) return NO;
	[bookmarkArray removeObjectsAtIndexes:matches];
	[self setBookmarkMenu];
	return YES;
}

- (void)addBookmarkWithPage:(int)page
{
	if (imageLoader.showsEmptyPlaceholder || page < 1 || page > self.pageCount) return;
	int bookmarkCount = (int)[bookmarkArray count];
	NSString *bookmarkCountName = [NSString stringWithFormat:@"bookmark%d",bookmarkCount + 1];
	NSString *bookmarkNowPageString = [NSString stringWithFormat:@"%d",page];
	
	NSDictionary *bookmarkDic = [NSDictionary dictionaryWithObjectsAndKeys:
		bookmarkCountName, @"name",
		bookmarkNowPageString, @"page",
		nil];
	
	
	if (imageLoader.mode == COImageLoaderModeDirectory) {
		NSDictionary *item = [self shelfItemAtIndex:page - 1];
		if (!item) return;
		bookmarkDic = @{@"name": [self coverNameAtIndex:page - 1] ?: bookmarkCountName, @"page":bookmarkNowPageString, @"shelfItem":item};
	}
	[bookmarkArray addObject:bookmarkDic];
	[self setBookmarkMenu];
}
- (void)trashPosition:(COReadingPosition *)position
{
	if ([position belongsTo:readingSequence] && position.originalPath.length) [self trashFile:position.originalPath];
}

- (void)trashLeft
{
	[self trashPosition:[imageView positionForSlot:COShelfLeft]];
}

- (void)trashRight
{
	[self trashPosition:[imageView positionForSlot:COShelfRight]];
}

- (void)trashFile:(NSString *)path
{
	COOriginalFile *file = [[[COOriginalFile alloc] initWithPath:path] autorelease];
	if (!file) { NSBeep(); return; }
	int result = (int)NSRunAlertPanel(NSLocalizedString(@"Move to Trash",@""),
								 NSLocalizedString(@"Do you really want to move %@ to the trash?",@""),
								 NSLocalizedString(@"OK",@""), 
								 NSLocalizedString(@"Cancel",@""), 
								 nil,
                                 [path lastPathComponent]);
	
	if (result == NSAlertDefaultReturn || result == NSAlertFirstButtonReturn) {
		if (!file.isUnchanged) { NSBeep(); return; }
		NSError *error = nil;
		if (![NSFileManager.defaultManager trashItemAtURL:[NSURL fileURLWithPath:file.path] resultingItemURL:NULL error:&error]) {
			[NSApp presentError:error];
		}
	}
}
@end
