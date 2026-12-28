#import "ThumbnailPanel.h"
#import "CustomWindow.h"
#import "cooViewer-Swift.h"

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

- (NSUndoManager *)undoManager { return nil; }

-(void)awakeFromNib
{
	self.backgroundColor = NSColor.blackColor;
	self.opaque = YES;
	self.hasShadow = NO;
	self.level = NSFloatingWindowLevel;

	// The backdrop fills the display even when the toolbar has to sit below the camera housing.
	NSView *grid = [self.contentView retain];
	// Center the nib's toolbar in the same band as the editor, before autoresizing.
	CGFloat toolbar = NSHeight(grid.bounds) - NSMaxY(matrix.frame);
	CGFloat offset = floor((COReadingFilterEditor.headerHeight - toolbar) / 2);
	for (NSView *control in grid.subviews) {
		if (control != matrix) control.frame = NSOffsetRect(control.frame, 0, -offset);
	}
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

// Cover the menu bar and the Dock instead of hiding them. When the grid closes,
// restoring NSApp.presentationOptions can send another app to the front.
- (void)becomeKeyWindow
{
	[super becomeKeyWindow];
	self.level = NSMainMenuWindowLevel + 1;
}

-(void)resignKeyWindow
{
	// Dialogs and settings opened from the grid have to appear above it.
	self.level = NSFloatingWindowLevel;
	[target endKeyRepeats];
	[super resignKeyWindow];
}

- (NSRect)cameraHousing
{
	if (@available(macOS 12.0, *)) {
		NSScreen *screen = viewerWindow.screen ?: NSScreen.mainScreen;
		NSRect left = screen.auxiliaryTopLeftArea, right = screen.auxiliaryTopRightArea;
		if (NSIsEmptyRect(left) || NSIsEmptyRect(right)) return NSZeroRect;
		return NSMakeRect(NSMaxX(left) - NSMinX(screen.frame), NSMinY(left) - NSMinY(screen.frame),
			NSMinX(right) - NSMaxX(left), NSHeight(left));
	}
	return NSZeroRect;
}

- (void)fitToViewer
{
	NSScreen *screen = viewerWindow.screen ?: NSScreen.mainScreen;
	if (!screen) return;
	[self setFrame:screen.frame display:NO];
	NSView *grid = matrix.superview;
	NSRect content = self.contentView.bounds, housing = self.cameraHousing;
	grid.frame = content;
	// The file name shortens beside the housing. Fixed-size controls can only move below it.
	for (NSView *control in grid.subviews) {
		if (control == matrix || (control.autoresizingMask & NSViewWidthSizable)) continue;
		if (!NSIntersectsRect([control convertRect:control.bounds toView:nil], housing)) continue;
		content.size.height = NSMinY(housing);
		grid.frame = content;
		break;
	}
	// Reserve the centered editor's safe area even when the toolbar fits beside the camera.
	CGFloat top = NSMaxY(self.contentView.bounds);
	if (!NSIsEmptyRect(housing)) top = MIN(top, NSMinY(housing));
	if (@available(macOS 11, *)) top = MIN(top, NSMaxY(self.contentView.bounds) - self.contentView.safeAreaInsets.top);
	NSRect frame = matrix.frame;
	frame.size.height = MAX(0, top - COReadingFilterEditor.headerHeight - NSMinY(frame));
	matrix.frame = frame;
}

- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)screen
{
	screen = screen ?: self.screen ?: NSScreen.mainScreen;
	return screen ? screen.frame : frameRect;
}

- (void)makeKeyAndOrderFront:(id)sender
{
	[self fitToViewer];
	[super makeKeyAndOrderFront:sender];
}

- (void)performClose:(id)sender
{
	[self close];
	[target panelDidClose];
}

- (void)sendEvent:(NSEvent *)theEvent
{
	if (target.editingReadingFilter && (theEvent.type == NSEventTypeKeyDown || theEvent.type == NSEventTypeKeyUp)) {
		[super sendEvent:theEvent];
	} else if ([theEvent type] == NSEventTypeKeyDown) {
		[target action:theEvent];
	} else if (theEvent.type == NSEventTypeKeyUp) {
		[target endKeyPress:theEvent];
	} else {
		[super sendEvent:theEvent];
	}
}

- (void)scrollWheel:(NSEvent *)theEvent
{
	if (target.editingReadingFilter || setting == 0) {
		return;
	}
	[target wheelAction:theEvent];
}

-(void)wheelSetting:(float)set
{
	setting = set;
}

@end
