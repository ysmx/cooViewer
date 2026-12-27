

#import "FullImagePanel.h"
#import "FullImageView.h"
#import "cooViewer-Swift.h"

@implementation FullImagePanel
-(void)awakeFromNib
{
	keyArray = nil;
}
-(void)setTarget:(Controller *)tar
{
	target = tar;
}

- (void)performClose:(id)sender
{
	[target originalPanelEndedInput:self cancelMove:YES];
	[super performClose:sender];
}

-(void)resignKeyWindow
{
	[target endKeyRepeats];
	// A password or resume prompt can take focus during the move.
	[target originalPanelEndedInput:self cancelMove:NO];
	[super performClose:self];
	[super resignKeyWindow];
}


- (void)keyUp:(NSEvent *)event { [target endKeyPress:event]; }

- (void)keyDown:(NSEvent *)event
{
	id<COOriginalActions> actions = [target actionsForOriginalPanel:self];
	if (!actions || ![target acceptKeyEvent:event surface:COInputOriginal]) return;
	NSString *characters = [event charactersIgnoringModifiers];
	if (!characters.length) return;
	unichar character = [characters characterAtIndex:0];
	id view = [[[[self contentView] subviews] objectAtIndex:0] documentView];
	unsigned short  key=[event keyCode];
	if (key ==  0x7e){
		//up
		[view imageScroll:NSMakePoint(0,-20)];
	} else if (key ==  0x7c){
		//right
		[view imageScroll:NSMakePoint(20,0)];
	} else if (key ==  0x7d){
		//down
		[view imageScroll:NSMakePoint(0,20)];
	} else 	if (key ==  0x7b){
		//left
		[view imageScroll:NSMakePoint(-20,0)];
	} else if (key == 0x73) {
		// home
		//[view imageScroll:NSMakePoint(0,30000)];
		[view scrollToTop];
		//[view imageScroll:[[[[self contentView] subviews] objectAtIndex:0] pageScroll]];
	} else if (key == 0x77) {
		// end
		//[view imageScroll:NSMakePoint(0,-30000)];
		[view scrollToLast];
	} else if (key == 0x79) {
		// pgdn
		//[view imageScroll:NSMakePoint(0,30000)];
		[view scrollDown];
		//[view imageScroll:[[[[self contentView] subviews] objectAtIndex:0] pageScroll]];
	} else if (key == 0x74) {
		// pgup
		//[view imageScroll:NSMakePoint(0,-30000)];
		[view scrollUp];
	} else if ([ViewerActionResolver isPanelSpace:character]) {
		BOOL backwards = ([event modifierFlags] & NSEventModifierFlagShift) != 0;
		NSClipView *clip = [[view enclosingScrollView] contentView];
		NSRect visible = [clip documentVisibleRect];
		NSRect document = [clip documentRect];
		if (backwards) {
			if (NSMinY(visible) <= NSMinY(document)) [actions moveOriginalForward:NO];
			else [view scrollUp];
		} else {
			if (NSMaxY(visible) >= NSMaxY(document)) [actions moveOriginalForward:YES];
			else [view scrollDown];
		}
	} else {
		unsigned int cMod = [ViewerActionResolver keyboardMask:event.modifierFlags code:character];
		if (cMod == COKeyModifierCommand && character == 'w') {
			[self performClose:self];
			return;
		}
		
		ViewerActionResolution *binding = [ViewerActionResolver resolveKeyActionWithCharacter:character
			modifier:cMod bindings:keyArray ?: @[] readFromLeft:actions.context.readFromLeft surface:InputTriggerKindFullImagePanel];
		if (!binding) {
			[super keyDown:event];
			return;
		}
		switch (binding.action) {
			case 0: [actions moveOriginalForward:YES]; break;
			case 1: [actions moveOriginalForward:NO]; break;
			case 30: case 31: case 32: case 33: {
				id value = binding.binding[@"value"];
				if (![value respondsToSelector:@selector(intValue)]) return;
				CGFloat step = [value intValue];
				if (binding.action == 30 || binding.action == 32) step = -step;
				[view imageScroll:binding.action < 32 ? NSMakePoint(0, step) : NSMakePoint(step, 0)];
				break;
			}
			case 46: [self performClose:self]; return;
			default: return;
		}
	}
}

-(void)setSelfMaxSize
{
	NSRect fullscreenRect = [[NSScreen mainScreen] frame];
	id view = [[[[self contentView] subviews] objectAtIndex:0] documentView];
	
	NSScrollView *scrollView = [view enclosingScrollView];
    NSSize theScrollViewSize = [NSScrollView
                                frameSizeForContentSize:[view frame].size
                                horizontalScrollerClass:nil
                                  verticalScrollerClass:nil
                                             borderType:[scrollView borderType]
                                            controlSize:NSControlSizeRegular
                                          scrollerStyle:[scrollView scrollerStyle]
    ];
    NSRect theScrollViewRect;
	theScrollViewRect.origin = NSZeroPoint;
	theScrollViewRect.size = theScrollViewSize;
	NSRect theWindowMaxRect = [ NSWindow
				 frameRectForContentRect:theScrollViewRect
							   styleMask:[self styleMask]
		];
	if (theWindowMaxRect.size.width > fullscreenRect.size.width) {
		theWindowMaxRect.size.width = fullscreenRect.size.width;
	}
	if (theWindowMaxRect.size.height > fullscreenRect.size.height) {
		theWindowMaxRect.size.height = fullscreenRect.size.height;
	}
	[self setMaxSize:theWindowMaxRect.size];
	if (fitMode) {
		[self setContentSize:theScrollViewSize];
		if ([self frame].size.width + [self frame].origin.x > NSWidth(fullscreenRect)) {
			float x = NSWidth(fullscreenRect) - [self frame].size.width;
			float y = [self frame].origin.y;
			if (x<0) x=0;
			[self setFrameOrigin:NSMakePoint(x,y)];
		}
	}
}

-(void)setPageKey:(NSArray*)array
{
	[keyArray autorelease];
	keyArray = [array retain];
}

- (BOOL)windowShouldClose:(id)sender
{
	[[[[[self contentView] subviews] objectAtIndex:0] documentView] setImage:nil];
	return YES;
}

- (void)setFitMode:(BOOL)yes
{
	fitMode = yes;
}
/*
- (void)setLevel:(int)level
{
	//[super setLevel:NSNormalWindowLevel];
	
	NSMenu *viewMenu = [[[NSApp mainMenu] itemWithTitle:NSLocalizedString(@"View", @"")] submenu];
	if ([[viewMenu itemWithTitle:NSLocalizedString(@"Fullscreen", @"")] state] == NSControlStateValueOff){
		[super setLevel:NSNormalWindowLevel];
	} else {
		if (level == NSPopUpMenuWindowLevel) {
			[super setLevel:NSPopUpMenuWindowLevel];
			//[super setLevel:NSScreenSaverWindowLevel];
		} else {
			[super setLevel:level];
		}
	}
	
}
*/
/*
- (void)zoom:(id)sender
{
	[self setMaxSize:[[NSScreen mainScreen] frame]];
}
*/
@end
