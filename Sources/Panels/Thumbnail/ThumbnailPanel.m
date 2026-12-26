#import "ThumbnailPanel.h"

@implementation ThumbnailPanel

- (id)initWithContentRect:(NSRect)contentRect styleMask:(NSWindowStyleMask)styleMask backing:(NSBackingStoreType)bufferingType defer:(BOOL)deferCreation
{
	self = [super initWithContentRect:contentRect
							styleMask:NSWindowStyleMaskBorderless
							  backing:bufferingType
								defer:deferCreation
		];
	return self;
}

- (id)initWithContentRect:(NSRect)contentRect styleMask:(NSWindowStyleMask)styleMask backing:(NSBackingStoreType)bufferingType defer:(BOOL)deferCreation screen:(NSScreen *)screen
{
	self = [super initWithContentRect:contentRect
							styleMask:NSWindowStyleMaskBorderless
							  backing:bufferingType
								defer:deferCreation
							   screen:screen
		];
	return self;
}

-(BOOL)canBecomeKeyWindow{return YES;}

- (NSUndoManager *)undoManager { return target.bookmarkUndoManager ?: super.undoManager; }

-(void)awakeFromNib
{
	[self setAcceptsMouseMovedEvents:YES];
	[self makeFirstResponder:matrix];
}

- (void)setTarget:(ThumbnailController *)tar
{
	target = tar;
}

-(void)resignKeyWindow
{
	[target endKeyRepeats];
	[super resignKeyWindow];
}

+ (NSRect)frameForScreen:(NSScreen *)screen
{
	NSRect frame = screen.frame;
	// Keep the toolbar below the menu even when it only appears at the top edge.
	CGFloat topInset = MAX(NSMaxY(frame) - NSMaxY(screen.visibleFrame), NSApp.mainMenu.menuBarHeight);
	if (@available(macOS 12.0, *)) topInset = MAX(topInset, screen.safeAreaInsets.top);
	frame.size.height -= topInset;
	return frame;
}

- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)screen
{
	screen = screen ?: self.screen ?: NSScreen.mainScreen;
	return screen ? [ThumbnailPanel frameForScreen:screen] : frameRect;
}

- (void)performClose:(id)sender
{
	[self close];
	[target panelDidClose];
}

- (void)sendEvent:(NSEvent *)theEvent
{
	if ([theEvent type] == NSEventTypeKeyDown) {
		[target action:theEvent];
	} else if (theEvent.type == NSEventTypeKeyUp) {
		[target endKeyPress:theEvent];
	} else {
		[super sendEvent:theEvent];
	}
}

- (void)scrollWheel:(NSEvent *)theEvent
{
	if (setting == 0) {
		return;
	}
	[target wheelAction:theEvent];
}

-(void)wheelSetting:(float)set
{
	setting = set;
}

@end
