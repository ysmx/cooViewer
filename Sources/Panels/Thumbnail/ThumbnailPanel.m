#import "ThumbnailPanel.h"
#import "CustomWindow.h"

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
	self.backgroundColor = NSColor.blackColor;
	self.opaque = YES;
	self.hasShadow = NO;
	self.level = NSFloatingWindowLevel;

	// Size the existing toolbar and matrix together inside the full-screen backdrop.
	NSView *grid = [self.contentView retain];
	self.contentView = [[[NSView alloc] initWithFrame:grid.bounds] autorelease];
	grid.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
	[self.contentView addSubview:grid];
	[grid release];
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

- (void)fitToViewer
{
	NSScreen *screen = viewerWindow.screen ?: NSScreen.mainScreen;
	if (!screen) return;
	[self setFrame:screen.frame display:NO];
	NSRect content = self.contentView.bounds;
	CGFloat topInset = MAX(NSMaxY(screen.frame) - NSMaxY(screen.visibleFrame), NSApp.mainMenu.menuBarHeight);
	if (@available(macOS 12.0, *)) topInset = MAX(topInset, screen.safeAreaInsets.top);
	content.size.height -= topInset;
	matrix.superview.frame = content;
}

- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)screen
{
	screen = screen ?: self.screen ?: NSScreen.mainScreen;
	return screen ? screen.frame : frameRect;
}

- (void)makeKeyAndOrderFront:(id)sender
{
	[viewerWindow setThumbnailsVisible:YES];
	[self fitToViewer];
	[super makeKeyAndOrderFront:sender];
}

- (void)close
{
	[super close];
	[viewerWindow setThumbnailsVisible:NO];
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
