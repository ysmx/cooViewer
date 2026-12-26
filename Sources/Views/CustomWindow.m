#import "CustomWindow.h"
#import "Controller.h"

NSRect COFitWindowFrameToVisibleFrame(NSRect windowFrame, NSRect visibleFrame)
{
	if (NSIsEmptyRect(visibleFrame)) {
		return windowFrame;
	}

	windowFrame.size.width = MIN(windowFrame.size.width, visibleFrame.size.width);
	windowFrame.size.height = MIN(windowFrame.size.height, visibleFrame.size.height);
	windowFrame.origin.x = MIN(MAX(windowFrame.origin.x, NSMinX(visibleFrame)), NSMaxX(visibleFrame) - windowFrame.size.width);
	windowFrame.origin.y = MIN(MAX(windowFrame.origin.y, NSMinY(visibleFrame)), NSMaxY(visibleFrame) - windowFrame.size.height);
	return windowFrame;
}

@implementation CustomWindow

- (BOOL)shouldAutoHideCursor
{
	if (fullscreen) {
		return YES;
	}
	if ([controller respondsToSelector:@selector(isSlideshowRunning)]) {
		return [controller isSlideshowRunning];
	}
	return NO;
}

- (void)clearCursorHideTimer
{
	if (cursorTimer == nil) {
		return;
	}
	// Nil cursorTimer before releasing to guard against reentrant calls
	// (e.g. via dealloc triggered by [timer release] releasing target:self)
	NSTimer *timer = cursorTimer;
	cursorTimer = nil;
	[timer invalidate];
	[timer release];
}

- (void)refreshCursorAutoHide
{
	[self clearCursorHideTimer];
	if ([self shouldAutoHideCursor] && [self isKeyWindow]) {
		[NSCursor setHiddenUntilMouseMoves:YES];
	}
}

- (void)updatePresentationForVisibleViewer:(BOOL)visible
{
	// The reader controls the menu bar. The grid always needs the whole display,
	// including the Dock area, without replacing the reader's presentation.
	BOOL automatic = visible && fullscreen && hideMenuBar;
	BOOL presenting = automatic || thumbnailsVisible;
	if (!presenting && !managesPresentation) return;
	NSApplicationPresentationOptions current = NSApp.presentationOptions;
	const NSApplicationPresentationOptions mask = NSApplicationPresentationAutoHideMenuBar |
		NSApplicationPresentationHideMenuBar | NSApplicationPresentationAutoHideDock | NSApplicationPresentationHideDock;
	if (!managesPresentation) savedMenuAndDockOptions = current & mask;
	managesPresentation = presenting;
	NSApplicationPresentationOptions desired = savedMenuAndDockOptions;
	if (automatic) desired = NSApplicationPresentationAutoHideMenuBar | NSApplicationPresentationHideDock;
	else if (thumbnailsVisible) desired = (desired & ~NSApplicationPresentationAutoHideDock) | NSApplicationPresentationHideDock;
	if ((current & mask) != desired) NSApp.presentationOptions = (current & ~mask) | desired;
}

- (void)setThumbnailsVisible:(BOOL)visible
{
	if (thumbnailsVisible == visible) return;
	thumbnailsVisible = visible;
	[self updatePresentationForVisibleViewer:self.isVisible && !self.isMiniaturized];
}

- (NSRect)fullscreenFrame
{
	return [[NSScreen mainScreen] frame];
}

- (void)updateWindowStyleForFullscreen
{
	if (fullscreen) {
		// Keep the window commands available without adding a title bar.
		[self setStyleMask:windowedStyleMask & (NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)];
		[self setOpaque:YES];
		[self setHasShadow:NO];
	} else {
		[self setStyleMask:windowedStyleMask];
		[self setOpaque:YES];
		[self setHasShadow:YES];
	}
}

- (NSScreen *)screenForWindowFrame:(NSRect)frame fallback:(NSScreen *)fallbackScreen
{
	NSScreen *targetScreen = nil;
	CGFloat largestIntersectionArea = 0;
	for (NSScreen *screen in [NSScreen screens]) {
		NSRect intersection = NSIntersectionRect(frame, [screen frame]);
		CGFloat area = intersection.size.width * intersection.size.height;
		if (area > largestIntersectionArea) {
			largestIntersectionArea = area;
			targetScreen = screen;
		}
	}
	return targetScreen ?: fallbackScreen;
}

-(void)awakeFromNib
{
	id defaults = [NSUserDefaults standardUserDefaults];
	BOOL launchFullscreen = [defaults boolForKey:@"Fullscreen"];
	
	[self setLevel:NSNormalWindowLevel];
	[self setAcceptsMouseMovedEvents:YES];
	[self setTabbingMode:NSWindowTabbingModeDisallowed];
	if ([defaults boolForKey:@"DontHideMenuBar"]) {
		hideMenuBar = NO;
	} else {
		hideMenuBar = YES;
	}
	windowedStyleMask = [self styleMask];
	resizable = YES;
	if (![defaults objectForKey:@"NSWindow Frame NormalWindow"]) {
		[self saveFrameUsingName:@"NormalWindow"];
	} else {
		[self setFrameUsingName:@"NormalWindow"];
	}
	windowedFrame = [self frame];
	hasWindowedFrame = YES;
	fullscreen = launchFullscreen;
	[self setFullScreen:fullscreen];
	[self setShowsResizeIndicator:NO];
}
- (void)setFrame:(NSRect)windowFrame display:(BOOL)displayViews
{
	if (!resizable) {
		return;
	} else {
		[super setFrame:windowFrame display:displayViews];
        [view setAccessoryWindowFrame];
	}	
}
- (void)setFullScreen:(BOOL)b
{
	BOOL wasFullscreen = fullscreen;
	NSScreen *fallbackScreen = [self screen];
	if (!fallbackScreen) {
		fallbackScreen = [NSScreen mainScreen];
	}
	if (b && !wasFullscreen) {
		windowedFrame = [self frame];
		hasWindowedFrame = YES;
		[self saveFrameUsingName:@"NormalWindow"];
	} else if (!b && !wasFullscreen) {
		windowedFrame = [self frame];
		hasWindowedFrame = YES;
	}
	fullscreen = b;
	resizable = YES;
	[self updatePresentationForVisibleViewer:self.isVisible && !self.isMiniaturized];
	[self updateWindowStyleForFullscreen];
	if (!fullscreen) {
		if (!hasWindowedFrame) {
			[self setFrameUsingName:@"NormalWindow"];
			windowedFrame = [self frame];
			hasWindowedFrame = YES;
		}
		NSScreen *targetScreen = [self screenForWindowFrame:windowedFrame fallback:fallbackScreen];
		windowedFrame = COFitWindowFrameToVisibleFrame(windowedFrame, [targetScreen visibleFrame]);
		[self setFrame:windowedFrame display:YES];
		[self saveFrameUsingName:@"NormalWindow"];
		[self setHidesOnDeactivate:NO];
	} else {
		[self setFrame:[self fullscreenFrame] display:YES];
		[self setHidesOnDeactivate:YES];
		resizable = NO;
	}
}
- (BOOL)isFullScreen
{
	return fullscreen;
}

-(NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)aScreen
{
	if (fullscreen) {
		return [self fullscreenFrame];
	} else {
		NSScreen *fallbackScreen = [self screen] ?: [NSScreen mainScreen];
		NSScreen *screen = aScreen ?: [self screenForWindowFrame:frameRect fallback:fallbackScreen];
		NSRect result = [super constrainFrameRect:frameRect toScreen:screen];
		return COFitWindowFrameToVisibleFrame(result, [screen visibleFrame]);
	}
}
- (void)setHideMenuBar:(BOOL)b
{
	hideMenuBar = b;
	[self updatePresentationForVisibleViewer:self.isVisible && !self.isMiniaturized];
}



- (void)setTarget:(id)tar
{
	target = tar;
}

- (void)setAction:(SEL)sel
{
	selector = sel;
}

- (void)keyDown:(NSEvent *)theEvent
{
	NSString *characters;
	unichar character;
	BOOL command;

	characters = [theEvent charactersIgnoringModifiers];
	if ([characters length] > 0) {
		character = [characters characterAtIndex:0];
		command = (([theEvent modifierFlags] & NSEventModifierFlagCommand) != 0);
		if (command && (character == NSTabCharacter || character == NSBackTabCharacter)) {
			[super keyDown:theEvent];
			return;
		}
	}
	if ([self shouldAutoHideCursor]) [NSCursor setHiddenUntilMouseMoves:YES];
	[controller keyAction:theEvent];
}

- (void)keyUp:(NSEvent *)event
{
	[controller endKeyPress:event];
}

- (void)resignKeyWindow
{
	[controller endKeyRepeats];
	[super resignKeyWindow];
}

- (void)flagsChanged:(NSEvent *)theEvent
{
	[super flagsChanged:theEvent];
}

- (BOOL)canBecomeKeyWindow
{
	return YES;
}

- (BOOL)canBecomeMainWindow
{
	return YES;
}

- (void)performClose:(id)sender
{
	[self close];
}

- (void)close
{
	[self updatePresentationForVisibleViewer:NO];
	[super close];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
	// AppKit normally validates these commands against the title-bar buttons.
	if (fullscreen && (item.action == @selector(performClose:) || item.action == @selector(performMiniaturize:))) {
		NSWindowStyleMask required = item.action == @selector(performClose:) ? NSWindowStyleMaskClosable : NSWindowStyleMaskMiniaturizable;
		return (self.styleMask & required) && self.isKeyWindow && self.isVisible && !self.isMiniaturized && !self.attachedSheet;
	}
	return [super validateMenuItem:item];
}

- (void)performMiniaturize:(id)sender
{
	[self updatePresentationForVisibleViewer:NO];
	if (fullscreen) [self miniaturize:sender];
	else [super performMiniaturize:sender];
}

- (void)deminiaturize:(id)sender
{
	[super deminiaturize:sender];
	[self updatePresentationForVisibleViewer:self.isVisible && !self.isMiniaturized];
}


- (void)cursorHide
{
	if ([self shouldAutoHideCursor] && [self isKeyWindow]) {
		[NSCursor setHiddenUntilMouseMoves:YES];
	}
	[self clearCursorHideTimer];
}


- (void)mouseMoved:(NSEvent *)theEvent
{
	if ([self shouldAutoHideCursor] && !cursorTimer) {
		cursorTimer = [[NSTimer scheduledTimerWithTimeInterval:3
														target:self
													  selector:@selector(cursorHide)
													  userInfo:NULL
													   repeats:NO] retain];
	}
	[view mouseMoved:theEvent];
}

-(void)becomeKeyWindow
{
	[super becomeKeyWindow];
	[self refreshCursorAutoHide];
	[self updatePresentationForVisibleViewer:YES];
}

- (void)dealloc
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[self clearCursorHideTimer];
	[super dealloc];
}



@end
