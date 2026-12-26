/* CustomWindow */

#import <Cocoa/Cocoa.h>
#import "CustomImageView.h"
#import "Controller.h"

@interface CustomWindow : NSWindow
{
	BOOL fullscreen;

	id target;
	SEL selector;

	IBOutlet Controller *controller;
	NSTimer *cursorTimer;
	BOOL hideMenuBar;
	BOOL thumbnailsVisible;
	BOOL managesPresentation;
	NSApplicationPresentationOptions savedMenuAndDockOptions;
	BOOL resizable;
	NSUInteger windowedStyleMask;
	NSRect windowedFrame;
	BOOL hasWindowedFrame;
	CustomImageView *view;
}

NSRect COFitWindowFrameToVisibleFrame(NSRect windowFrame, NSRect visibleFrame);

- (void)setFullScreen:(BOOL)b;
- (BOOL)isFullScreen;

- (void)setHideMenuBar:(BOOL)b;
- (void)setThumbnailsVisible:(BOOL)visible;
- (void)performMiniaturize:(id)sender;
- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)aScreen;
- (void)keyDown:(NSEvent *)theEvent;
- (void)flagsChanged:(NSEvent *)theEvent;
- (void)refreshCursorAutoHide;

@end
