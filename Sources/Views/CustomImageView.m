#import "CustomImageView.h"
#import "COCoverDrawing.h"
#import "NSBezierPath_Adding.h"
#import "NSAttributedString_Adding.h"
#import "AccessoryView.h"
#import "AccessoryWindow.h"
#import "cooViewer-Swift.h"

@interface CustomImageView ()
{
	id shelfClock;
	CFTimeInterval shelfStartTime;
	BOOL shelfRetargeted;
	BOOL showMovingShelfTitle;
	CGFloat shelfOrigin, shelfPosition;
	int shelfDestination;
	NSMutableDictionary<NSNumber *, NSImage *> *departingCovers;
	NSMutableDictionary<NSNumber *, COShelfSlideLayer *> *shelfLayers;
}
- (NSRect)shelfRectAtIndex:(int)index;
- (CGFloat)shelfCenter;
- (void)layoutMovingShelf;
@end

@interface CustomImageView(private)
-(void)setUrlRect;
-(NSURL*)urlWithPoint:(NSPoint)pt;
@end

@implementation CustomImageView
- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
		pendingDoubleClickRestorePage = -1;
        [self setWantsLayer:YES];
         
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(filterValueDidChange:)
                                                     name:@"FilterUIValueDidChange"
                                                   object:nil];
    }
    return self;
}
- (void)dealloc
{
	[pressedPosition release];
	[super dealloc];
}
- (void)setTarget:(id)tar
{
	[self finishShelfMotion];
	target = tar;
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
	if (newWindow != self.window) [self finishShelfMotion];
	[super viewWillMoveToWindow:newWindow];
}

- (void)viewWillStartLiveResize
{
	[self finishShelfMotion];
	[super viewWillStartLiveResize];
}

- (void)viewDidEndLiveResize
{
	[super viewDidEndLiveResize];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"ViewDidEndLiveResize" object:self];
}

#pragma mark preferences
- (void)setPreferences
{
	if (!didFirst) {
		didFirst = YES;
		[accessoryWindow setBackgroundColor:[NSColor clearColor]];
		//[accessoryWindow setBackgroundColor:[[NSColor grayColor] colorWithAlphaComponent:0.5]];
		[accessoryWindow setOpaque:NO];
		[accessoryWindow setIgnoresMouseEvents:YES];
		NSRect temp = [[[self window] contentView] frame];
		temp.origin = [[self window] frame].origin;
		[accessoryWindow setFrame:temp display:YES];
		[[self window] addChildWindow:accessoryWindow ordered:NSWindowAbove];
//		[accessoryWindow orderFront:self];
		
		dragScrollDic = [[NSMutableDictionary alloc] init];
		fitScreenMode = 0;
		setting = 0;
		
		rotateMode = 0;
		
		urlRectArray = [[NSMutableArray alloc] init];
	} else {
		[dragScrollDic removeAllObjects];
	}
	[accessoryView setPreferences];
	

	
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	
	
	maxEnlargement = [target maxEnlargement];
	
	
	lensSize=(int)[defaults integerForKey:@"LoupeSize"];
	lensRate=[defaults floatForKey:@"LoupeRate"];
	
	[self display];
}
-(void)setUseCalayer:(BOOL)use
{
    useCalayer = use;
}
-(void)setInterpolation:(int)index
{
	interpolation = index;
}
-(void)setDragScroll:(NSArray*)array mode:(int)mode
{
	[dragScrollDic setObject:array forKey:[NSString stringWithFormat:@"%i",mode]];
}


#pragma mark mouse
- (NSMenu *)menuForEvent:(NSEvent *)theEvent
{
	[self mouseDown:theEvent];
	return nil;
}

- (void)mouseMoved:(NSEvent *)theEvent
{	
	[self drawLoupe];
	if (!lensWindow && !NSContainsRect([[[self window] contentView] frame],[self frame]) && ![accessoryView isMouseInPageBar]) {
		[NSCursor pop];
	}
	[[self window] invalidateCursorRectsForView: self];
	[accessoryView mouseMoved:theEvent];
	//[self resetCursorRects];
	//[self resetCursorRects];
}


- (void)dragScroll:(NSEvent *)event
{
	float newY =  [event locationInWindow].y - oldPoint.y;
	float newX = [event locationInWindow].x - oldPoint.x;
	[self scrollTo:NSMakePoint(newX,newY)];
	oldPoint=[event locationInWindow];
}

- (void)otherMouseDragged:(NSEvent *)event
{
	[self mouseDragged:event];
}
- (void)otherMouseDown:(NSEvent *)event
{
	[self mouseDown:event];
}
- (void)otherMouseUp:(NSEvent *)event
{
	[self mouseUp:event];
}

- (int)shelfIndexAtPoint:(NSPoint)point
{
	if (!self.isShelfMoving) {
		for (int slot = 0; slot < target.shelfColumns; slot++) {
			if (NSPointInRect(point, [self shelfRectForSlot:slot])) return [target shelfIndexForSlot:slot];
		}
		return -1;
	}
	// An outgoing cover can still be on screen after the controller has
	// dropped it from the destination slots. Only hit drawn artwork.
	int hit = -1;
	for (NSNumber *index in shelfLayers) {
		CALayer *tile = shelfLayers[index];
		CALayer *shown = tile.presentationLayer ?: tile;
		if (!shown.contents || shown.hidden || shown.opacity <= 0 || !NSPointInRect(point, shown.frame)) continue;
		if (hit >= 0) return -1;
		hit = index.intValue;
	}
	return hit;
}

- (COReadingPosition *)positionForEvent:(NSEvent *)event
{
	// Preserve even an empty hit across a slide or a change of book.
	if (event.type == NSEventTypeLeftMouseUp || event.type == NSEventTypeRightMouseUp ||
		event.type == NSEventTypeOtherMouseUp) return pressedPosition;
	if (target.isBookShelf)
		return [target positionAtIndex:[self shelfIndexAtPoint:[self convertPoint:event.locationInWindow fromView:nil]]];
	return [target displayedPositionAtIndex:[self displayedImageIndexAtWindowPoint:event.locationInWindow]];
}

- (COShelfSlot)slotForSpreadImage:(int)index
{
	if (!target.hasSecondImage) return COShelfCenter;
	BOOL firstOnLeft = target.readFromLeft != self.reversesSpreadOrder;
	return ((index == 0) == firstOnLeft) ? COShelfLeft : COShelfRight;
}

- (COReadingPosition *)positionForSlot:(COShelfSlot)slot
{
	if (target.isBookShelf) return [target displayedPositionAtIndex:slot];
	// A single page occupies both sides. On a vertical spread H/K mean top/bottom.
	int index = target.hasSecondImage && [self slotForSpreadImage:0] != slot ? 1 : 0;
	return [target displayedPositionAtIndex:index];
}

- (int)displayedImageIndexAtWindowPoint:(NSPoint)pt
{
	NSPoint viewPoint = [self convertPoint:pt fromView:nil];
	if (target.isBookShelf) {
		for (int slot = 0; slot < target.shelfColumns; ++slot)
			if (NSPointInRect(viewPoint, [self shelfRectForSlot:slot])) return slot;
		return -1;
	}
	// fRect follows the page that was on the left before rotation.
	BOOL reversed = images && !target.readFromLeft;
	if (!NSIsEmptyRect(fRect) && NSPointInRect(viewPoint, fRect)) return reversed ? 1 : 0;
	if (!NSIsEmptyRect(sRect) && NSPointInRect(viewPoint, sRect)) return reversed ? 0 : 1;
	return -1;
}

- (int)displayedImageIndexAtCurrentMouseLocation
{
	if (!self.window) return -1;
	NSPoint point = self.window.mouseLocationOutsideOfEventStream;
	if (!NSPointInRect([self convertPoint:point fromView:nil], self.visibleRect)) return -1;
	return [self displayedImageIndexAtWindowPoint:point];
}

- (void)cancelPointerInteraction
{
	pointerPhase = COPointerIdle;
	[pressedPosition release];
	pressedPosition = nil;
	pendingDoubleClickRestorePage = -1;
	cursorMoved = NSZeroPoint;
}

-(void)mouseDown:(NSEvent *)event
{
	if (event.buttonNumber != 0 || event.clickCount != 2 || pointerPhase != COPointerIdle)
		[self cancelPointerInteraction];
	pressedButton = event.buttonNumber;
	pointerPhase = COPointerPressed;
	time = [event timestamp];
	cursorMoved = NSMakePoint(0,0);
	oldPoint=[event locationInWindow];
	
	int button = (int)[event buttonNumber];
	if (button != 0 || event.clickCount == 1) {
		pressedPosition = [[self positionForEvent:event] retain];
		pendingDoubleClickRestorePage = target.isBookShelf ? pressedPosition.index : [target restorePageForCurrentDisplay];
	}
	
	unsigned int cMod = 100;
	if (([event modifierFlags] & NSEventModifierFlagShift))
		cMod += 1;
	if (([event modifierFlags] & NSEventModifierFlagOption))
		cMod += 2;
	if (([event modifierFlags] & NSEventModifierFlagControl))
		cMod += 4;
	
	NSArray *array =[dragScrollDic objectForKey:[NSString stringWithFormat:@"%i",fitScreenMode]];
	NSEnumerator *enu = [array objectEnumerator];
	id object;
	while (object = [enu nextObject]) {
		if (button == [[object objectForKey:@"button"] intValue] && cMod == [[object objectForKey:@"modifier"] intValue]){
			pointerPhase = COPointerScrollArmed;
			if (!lensWindow && ![accessoryView isMouseInPageBar]) {
				[[NSCursor closedHandCursor] set];
			} 
		}
	}
}

- (void)mouseDragged:(NSEvent *)event
{	
	if (pointerPhase == COPointerIdle || event.buttonNumber != pressedButton) return;
	if (pointerPhase == COPointerScrollArmed || pointerPhase == COPointerScrolling) {
		pointerPhase = COPointerScrolling;
		[self dragScroll:event];
		return;
	}
	float newY = [event locationInWindow].y - oldPoint.y;
	float newX = [event locationInWindow].x - oldPoint.x;
	cursorMoved = NSMakePoint(newY,newX);
}

-(void)mouseUp:(NSEvent *)event
{	
	if (pointerPhase == COPointerIdle || event.buttonNumber != pressedButton) return;
	COPointerPhase phase = pointerPhase;
	pointerPhase = COPointerIdle;
	if (phase == COPointerScrollArmed || phase == COPointerScrolling)
		[[self window] invalidateCursorRectsForView:self];
	if (phase == COPointerScrolling || event.timestamp - time > 1) {
		[self cancelPointerInteraction];
		return;
	}

	int gestureCode = [ViewerMouseGesture gestureCodeWithMovedX:cursorMoved.x movedY:cursorMoved.y];
	if (gestureCode >= 0) {
		[target gestureAction:event moved:gestureCode];
		[self cancelPointerInteraction];
	} else {
		if (NSPointInRect([event locationInWindow], [accessoryView pageBarRect])){
			if ([target indicator] && ![lensWindow isVisible]) {
				[target goToPar:[ViewerMouseGesture pageBarFractionWithPointX:[event locationInWindow].x
																	  barRect:[accessoryView pageBarRect]
																 readFromLeft:[target readFromLeft]]];
			} else {
				[target mouseAction:event];
			}
			[self cancelPointerInteraction];
		} else {
			if ([event buttonNumber]==0) {
				NSURL *url = [self urlWithPoint:[event locationInWindow]];
				if (url!=nil) {
					[self cancelPointerInteraction];
					[target openLink:url];
					cursorMoved = NSMakePoint(0,0);
					return;
				}
				if (event.clickCount > 1 && pressedPosition.openPath) {
					COReadingPosition *position = [[pressedPosition retain] autorelease];
					int restorePage = pendingDoubleClickRestorePage;
					[self cancelPointerInteraction];
					[target openPosition:position restorePage:restorePage];
					return;
				}
			}
			[target mouseAction:event];
		}
	}
	cursorMoved = NSMakePoint(0,0);
}


-(void)rightMouseDown:(NSEvent *)event
{
	[self mouseDown:event];
	/*
	rightClick = YES;
	time = [event timestamp];
	cursorMoved = NSMakePoint(0,0);
	oldPoint=[event locationInWindow];
	
	[super rightMouseDown:event];
	*/
}

- (void)rightMouseDragged:(NSEvent *)theEvent
{
	[self mouseDragged:theEvent];
}
- (void)rightMouseUp:(NSEvent *)theEvent
{
	[self mouseUp:theEvent];
}

- (void)beginGestureWithEvent:(NSEvent *)event
{
//  NSLog(@"beginGestureWithEvent %@",event);
	mt_rotation = 0;
	mt_deltaZ = 0;
	mt_didAction = NO;
}
- (void)endGestureWithEvent:(NSEvent *)event
{
//	NSLog(@"endGestureWithEvent %@",event);
//	NSLog(@"mt_rotation = %f",mt_rotation);
//	NSLog(@"mt_deltaZ = %f",mt_deltaZ);
}

- (void)magnifyWithEvent:(NSEvent *)event
{
//  NSLog(@"magnification=%f",[event magnification]);
    if ([event phase] == NSEventPhaseBegan) {
        mt_rotation = 0;
        mt_deltaZ = 0;
        mt_didAction = NO;
    }
	if (mt_didAction == NO) {
		mt_deltaZ += [event magnification];
		if (mt_deltaZ<-0.2) {
			[target multiTouchAction:event action:4];
			mt_didAction = YES;
		} else if (mt_deltaZ>0.2) {
			[target multiTouchAction:event action:5];
			mt_didAction = YES;
		}
	}
}

- (void)rotateWithEvent:(NSEvent *)event
{
//  NSLog(@"rotation=%f",[event rotation]);
    if ([event phase] == NSEventPhaseBegan) {
        mt_rotation = 0;
        mt_deltaZ = 0;
        mt_didAction = NO;
    }
	if (mt_didAction == NO) {
		mt_rotation += [event rotation];
		if (mt_rotation<-15) {
			[target multiTouchAction:event action:6];
			mt_didAction = YES;
		} else if (mt_rotation>15) {
			[target multiTouchAction:event action:7];
			mt_didAction = YES;
		}
	}
	
}

- (void)swipeWithEvent:(NSEvent *)event
{
//  NSLog(@"deltaX=%f,deltaY=%f",[event deltaX],[event deltaY]);
    if ([event phase] == NSEventPhaseBegan) {
        mt_rotation = 0;
        mt_deltaZ = 0;
        mt_didAction = NO;
    }
	if ([event deltaX]<0) {
		[target multiTouchAction:event action:0];
	} else if ([event deltaX]>0) {
		[target multiTouchAction:event action:1];
	} else if ([event deltaY]<0) {
		[target multiTouchAction:event action:2];
	} else if ([event deltaY]>0) {
		[target multiTouchAction:event action:3];
	}
}

#pragma mark scroll

- (void)scrollWheel:(NSEvent *)theEvent
{
	[target wheelAction:theEvent];
}

-(void)wheelSetting:(float)set
{
	setting = set;
}


-(void)scrollToPoint:(NSPoint)newOrigin
{
	//scrollupとか。newOriginまで動かす。
	if (fitScreenMode == 0) return;
	NSScrollView *scrollView = [self enclosingScrollView];
	NSClipView *clipView = [scrollView contentView];
	if (NSEqualRects([clipView documentVisibleRect],[clipView documentRect])) return;
	
	float x = newOrigin.x;
	float y = newOrigin.y;
	if (x < 0) x = 0;
	if (y < 0) y = 0;
	if ((x + [clipView documentVisibleRect].size.width) > [clipView documentRect].size.width) {
		x = ([clipView documentRect].size.width - [clipView documentVisibleRect].size.width);
	}
	if ((y + [clipView documentVisibleRect].size.height) > [clipView documentRect].size.height) {
		y = ([clipView documentRect].size.height - [clipView documentVisibleRect].size.height);
	}
	if (x == [self visibleRect].origin.x && y == [self visibleRect].origin.y) {
		return;
	}
	[self _scrollToPoint:NSMakePoint(x,y)];
}


- (BOOL)scrollTo:(NSPoint)point
{
	//ドラッグスクロールとかキー操作。point分動かす
	if (fitScreenMode == 0) return YES;
	NSScrollView *scrollView = [self enclosingScrollView];
	NSClipView *clipView = [scrollView contentView];
	if (NSEqualRects([clipView documentVisibleRect],[clipView documentRect])) return YES;
	
	NSPoint visiblePoint = [clipView documentVisibleRect].origin;
	float newY = visiblePoint.y - point.y;
	float newX = visiblePoint.x - point.x;
	if (newY < 0) newY = 0;
	if (newX < 0) newX = 0;
	if (newX > [self bounds].size.width - [clipView documentVisibleRect].size.width){
		newX = [self bounds].size.width - [clipView documentVisibleRect].size.width;
	}
	if (newY > [self bounds].size.height - [clipView documentVisibleRect].size.height) {
		newY = [self bounds].size.height - [clipView documentVisibleRect].size.height;
	}
	if (newY < 0) newY = 0;
	if (newX < 0) newX = 0;
	newX = (int)newX;
	newY = (int)newY;
	
	if (point.x == 0 && newY == [self visibleRect].origin.y) {
		return YES;
	} else if (newX == [self visibleRect].origin.x && newY == [self visibleRect].origin.y) {
		return NO;
	}
	[self _scrollToPoint:NSMakePoint(newX,newY)];
	return NO;
}

- (void)_scrollToPoint:(NSPoint)point
{
	NSClipView *clipView = [[self enclosingScrollView] contentView];

	[clipView scrollToPoint:point];
	[self displayIfNeededInRect:[self visibleRect]];
}

/*
 Shared guard+setup for -scrollUp/-scrollDown/-scrollToTop/-scrollToLast/
 -next/-prev: returns nil when there's nothing to scroll (fitScreenMode
 disabled, or the visible rect already covers the whole document),
 otherwise the clip view to scroll. Callers interpret a nil result as
 their own "nothing to do" case (a plain return for the void methods,
 return YES for the BOOL-returning page-turn methods).
 */
- (NSClipView *)co_scrollableClipViewOrNil
{
	if (fitScreenMode == 0) {
		return nil;
	}
	NSScrollView *scrollView = [self enclosingScrollView];
	NSClipView *clipView = [scrollView contentView];
	if (NSEqualRects([clipView documentVisibleRect],[clipView documentRect])) {
		return nil;
	}
	return clipView;
}

// The visible origin as a fraction of the scrollable range, or nil when the whole image is visible.
- (NSValue *)scrollFraction
{
	NSClipView *clipView = [self co_scrollableClipViewOrNil];
	if (!clipView) return nil;
	NSRect visible = clipView.documentVisibleRect, document = clipView.documentRect;
	CGFloat width = NSWidth(document) - NSWidth(visible), height = NSHeight(document) - NSHeight(visible);
	return [NSValue valueWithPoint:NSMakePoint(width > 0 ? (NSMinX(visible) - NSMinX(document)) / width : 0,
		height > 0 ? (NSMinY(visible) - NSMinY(document)) / height : 0)];
}

- (void)scrollToFraction:(NSPoint)fraction
{
	NSClipView *clipView = [self co_scrollableClipViewOrNil];
	if (!clipView) return;
	NSRect visible = clipView.documentVisibleRect, document = clipView.documentRect;
	[self scrollToPoint:NSMakePoint(NSMinX(document) + fraction.x * (NSWidth(document) - NSWidth(visible)),
		NSMinY(document) + fraction.y * (NSHeight(document) - NSHeight(visible)))];
}

- (void)scrollUp
{
	NSClipView *clipView = [self co_scrollableClipViewOrNil];
	if (!clipView) return;
	float x = [clipView documentVisibleRect].origin.x;
	float y = [clipView documentVisibleRect].origin.y + [clipView documentVisibleRect].size.height;
	float max = [clipView documentRect].size.height - [clipView documentVisibleRect].size.height;
	if (y > max) {
		y = max;
	}
	[self scrollToPoint:NSMakePoint(x,y)];
}

- (void)scrollDown
{
	NSClipView *clipView = [self co_scrollableClipViewOrNil];
	if (!clipView) return;
	float x = [clipView documentVisibleRect].origin.x;
	float y = [clipView documentVisibleRect].origin.y - [clipView documentVisibleRect].size.height;
	if (y < 0) {
		y = 0;
	}
	[self scrollToPoint:NSMakePoint(x,y)];
}

- (void)scrollToTop
{
	NSClipView *clipView = [self co_scrollableClipViewOrNil];
	if (!clipView) return;

	float x,y;
	if ([target readFromLeft]) {
		x = 0;
		y = [clipView documentRect].size.height - [clipView documentVisibleRect].size.height;
	} else {
		x = [clipView documentRect].size.width - [clipView documentVisibleRect].size.width;
		y = [clipView documentRect].size.height - [clipView documentVisibleRect].size.height;
	}
	[self scrollToPoint:NSMakePoint(x,y)];
}

- (void)scrollToLast
{
	NSClipView *clipView = [self co_scrollableClipViewOrNil];
	if (!clipView) return;
	float x,y;
	if ([target readFromLeft]) {
		x = [clipView documentRect].size.width - [clipView documentVisibleRect].size.width;
		y = 0;
	} else {
		x = 0;
		y = 0;
	}
	[self scrollToPoint:NSMakePoint(x,y)];
}

- (BOOL)next
{
	NSClipView *clipView = [self co_scrollableClipViewOrNil];
	if (!clipView) return YES;
	if ([target readFromLeft]) {
		if ([clipView documentVisibleRect].origin.y == 0) {
			if ([clipView documentVisibleRect].origin.x == ([clipView documentRect].size.width - [clipView documentVisibleRect].size.width)) {
				return YES;
			} else {
				float x,y;
				x = [clipView documentVisibleRect].origin.x + [clipView documentVisibleRect].size.width;
				y = [clipView documentRect].size.height - [clipView documentVisibleRect].size.height;
				[self scrollToPoint:NSMakePoint(x,y)];
				return NO;
			}
		} else {
			[self scrollDown];
			return NO;
		}
	} else {
		if ([clipView documentVisibleRect].origin.y == 0) {
			if ([clipView documentVisibleRect].origin.x == 0) {
				return YES;
			} else {
				float x,y;
				x = [clipView documentVisibleRect].origin.x - [clipView documentVisibleRect].size.width;
				y = [clipView documentRect].size.height - [clipView documentVisibleRect].size.height;
				[self scrollToPoint:NSMakePoint(x,y)];
				return NO;
			}
		} else {
			[self scrollDown];
			return NO;
		}
	}
	return NO;
}

- (BOOL)prev
{
	NSClipView *clipView = [self co_scrollableClipViewOrNil];
	if (!clipView) return YES;
	if ([target readFromLeft]) {
		if ([clipView documentVisibleRect].origin.y == ([clipView documentRect].size.height - [clipView documentVisibleRect].size.height)) {
			if ([clipView documentVisibleRect].origin.x == 0) {
				return YES;
			} else {
				float x,y;
				x = [clipView documentVisibleRect].origin.x - [clipView documentVisibleRect].size.width;
				y = 0;
				[self scrollToPoint:NSMakePoint(x,y)];
				return NO;
			}
		} else {
			[self scrollUp];
			return NO;
		}
	} else {
		if ([clipView documentVisibleRect].origin.y == ([clipView documentRect].size.height - [clipView documentVisibleRect].size.height)) {
			if ([clipView documentVisibleRect].origin.x == ([clipView documentRect].size.width - [clipView documentVisibleRect].size.width)) {
				return YES;
			} else {
				float x,y;
				x = [clipView documentVisibleRect].origin.x + [clipView documentVisibleRect].size.width;
				y = 0;
				[self scrollToPoint:NSMakePoint(x,y)];
				return NO;
			}
		} else {
			[self scrollUp];
			return NO;
		}
	}
}




#pragma mark image
-(NSImage *)image
{
	return _image;
}
/*
 -(void)display
 {
	 [self displayRect:[self visibleRect]];
 }
 */

-(void)setImage:(NSImage *)image
{		
	[urlRectArray removeAllObjects];
	images = NO;
	[_image autorelease];
	_image = [image retain];
    if (image == nil) {
        [super setImage:_image];
        return;
    }
    [self imageDisplay];
}

-(void)setImages:(NSImage *)image
{
	images = YES;
	[_image autorelease];
	_image = [image retain];
    if (image == nil) {
        [super setImage:_image];
        return;
    }
    [self imageDisplay];
}

-(void)imageDisplay
{
    [[self layer] setDrawsAsynchronously:useCalayer];
    [[self layer] setFilters:nil];
    [[self layer] setFilters:filters];
    if (![accessoryWindow isVisible]) [accessoryWindow orderFront:self];
    if (fitScreenMode > 0) {
        if (images) {
            NSDictionary *infodic = [self getDrawImagesInfo:[target image1] and:[target image2]];
            NSSize frameSize = NSSizeFromString([infodic objectForKey:@"frameSize"]);
            [self setFrameSize:frameSize];
            [self scrollToTop];
            [self setNeedsDisplayInRect:[self frame]];
        } else {
            NSDictionary *infodic = [self getDrawImageInfo:_image];
            NSSize frameSize = NSSizeFromString([infodic objectForKey:@"frameSize"]);
            [self setFrameSize:frameSize];
            [self scrollToTop];
            [self setNeedsDisplayInRect:[self frame]];
        }
    } else {
        [self setNeedsDisplayInRect:[self visibleRect]];
    }
    [accessoryView drawAccessory];
//    [self displayIfNeededInRect:[self visibleRect]];
//    [accessoryView displayIfNeeded];
}

- (void)filterValueDidChange:(NSNotification *)aNotification
{
    [filters release];
    filters = [[[[aNotification object] objectForKey:@"filters"] allValues] retain];
    if ([self layer]) {
        [[self layer] setFilters:nil];
        [[self layer] setFilters:filters];
        [[self layer] display];
    }
}

#pragma mark draw

- (BOOL)reversesSpreadOrder
{
	// On a vertical spread, H is the top and K is the bottom.
	return rotateMode == 1 || rotateMode == 2;
}

// Scale the original three-column layout as a unit. The center, animation
// and hit tests use the same pitch regardless of the number of slots.
- (CGFloat)shelfColumnWidth
{
	return NSWidth(self.bounds) / target.shelfColumns;
}

- (CGFloat)shelfLabelWidth
{
	return self.shelfColumnWidth * 0.87;
}

// All books share one continuously varying center in reading order. The
// controller has already committed the destination, even in the first frame.
- (BOOL)allowsShelfMotion
{
	return self.layer && self.window.isVisible && !self.inLiveResize &&
		!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

- (BOOL)isShelfMoving
{
	return shelfClock != nil;
}

- (CFTimeInterval)shelfTime
{
	return CACurrentMediaTime();
}

- (void)finishShelfMotion
{
	if (!shelfClock) return;
	[shelfClock invalidate];
	[shelfClock release];
	shelfClock = nil;
	showMovingShelfTitle = NO;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	for (CALayer *tile in shelfLayers.allValues) [tile removeFromSuperlayer];
	[CATransaction commit];
	[shelfLayers release];
	shelfLayers = nil;
	[departingCovers release];
	departingCovers = nil;
	self.needsDisplay = YES;
}

- (void)updateShelfAtTime:(CFTimeInterval)now
{
	if (!shelfClock) return;
	CFTimeInterval duration = shelfRetargeted ? 0.085 : 0.18;
	CGFloat progress = (now - shelfStartTime) / duration;
	if (progress >= 1 || !self.allowsShelfMotion) {
		[self finishShelfMotion];
		return;
	}
	// An isolated step eases in and out. During repeats we are already
	// moving, so only decelerate towards the latest destination.
	CGFloat t = MAX(0, progress);
	CGFloat travel = shelfRetargeted ? 1 - pow(1 - t, 3) : t * t * (3 - 2 * t);
	shelfPosition = shelfOrigin + (shelfDestination - shelfOrigin) * travel;
	[self layoutMovingShelf];
}

- (void)tickShelf:(id)sender
{
	if (sender != shelfClock) return;
	[self updateShelfAtTime:self.shelfTime];
}

- (void)transitionShelfBy:(int)step
{
	if (!step || !self.allowsShelfMotion) {
		[self finishShelfMotion];
		return;
	}
	int center = target.co_firstImagePageIndex;
	int previous = center - step;
	int radius = target.shelfColumns / 2;
	int exiting = previous - step * radius;
	NSImage *image = [target shelfCoverAtIndex:exiting];
	// Retarget from the displayed position, without queuing intermediate stops.
	shelfRetargeted = self.isShelfMoving;
	// Repeating through unloaded books only changes the title. No clock is needed.
	if (!shelfRetargeted) {
		int first = previous - radius, last = previous + radius;
		while (first <= last && ![target shelfCoverAtIndex:first]) ++first;
		if (first > last) return;
	}
	shelfOrigin = shelfRetargeted ? MIN(center + 2, MAX(center - 2, shelfPosition)) : previous;
	if (fabs(shelfOrigin - center) < 0.001) {
		[self finishShelfMotion];
		return;
	}
	shelfDestination = center;
	shelfPosition = shelfOrigin;
	if (!shelfRetargeted) {
		shelfLayers = [NSMutableDictionary new];
		departingCovers = [NSMutableDictionary new];
		if (@available(macOS 14.0, *)) {
			CADisplayLink *link = [self displayLinkWithTarget:self selector:@selector(tickShelf:)];
			shelfClock = [link retain];
			[link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
		} else {
			NSTimer *clock = [NSTimer timerWithTimeInterval:1.0/60 target:self selector:@selector(tickShelf:) userInfo:nil repeats:YES];
			shelfClock = [clock retain];
			[NSRunLoop.mainRunLoop addTimer:clock forMode:NSRunLoopCommonModes];
		}
	}
	// One more cover is visible at the trailing edge until it leaves the view.
	if (image) departingCovers[@(exiting)] = image;
	for (NSNumber *item in departingCovers.allKeys) {
		if (abs(item.intValue - center) > radius + 2) [departingCovers removeObjectForKey:item];
	}
	[self layoutMovingShelf];
	shelfStartTime = self.shelfTime;
}

- (CGFloat)shelfCenter
{
	return shelfClock ? shelfPosition : target.co_firstImagePageIndex;
}

- (NSImage *)shelfImageAtIndex:(int)index
{
	return [target shelfCoverAtIndex:index] ?: departingCovers[@(index)];
}

- (NSPoint)shelfAnchorAtOffset:(CGFloat)offset
{
	return NSMakePoint(NSMidX(self.bounds) + offset * self.shelfColumnWidth * 0.93,
		NSMidY(self.bounds) + NSHeight(self.bounds) * 0.027);
}

- (int)visibleShelfIndexForSlot:(COShelfSlot)slot
{
	if (slot < 0 || slot >= target.shelfColumns) return -1;
	if (!self.isShelfMoving) {
		int index = [target shelfIndexForSlot:slot];
		return [target shelfCoverAtIndex:index] ? index : -1;
	}
	// H/J/K stay in screen order even when the reading direction changes.
	// A key in the space between two covers must not open either one.
	return [self shelfIndexAtPoint:[self shelfAnchorAtOffset:COShelfOffsetForSlot(slot)]];
}

- (NSRect)shelfRectAtIndex:(int)index
{
	NSImage *image = [self shelfImageAtIndex:index];
	COFolderPreview *folder = image ? [target folderPreviewAtIndex:index inView:self] : nil;
	NSSize size = folder ? folder.size : image.size;
	if (size.width <= 0 || size.height <= 0) return NSZeroRect;
	CGFloat height = NSHeight(self.bounds);
	CGFloat label = COCoverLabelSpace(self.shelfLabelWidth, YES) + 4;
	CGFloat maxHeight = MIN(height * 0.76, MAX(0, height - label - 4));
	CGFloat distance = index - self.shelfCenter;
	CGFloat scale = MIN(self.shelfColumnWidth * 0.948 / size.width, maxHeight / size.height);
	scale *= 1 - MIN(1, fabs(distance)) * 0.315;
	NSPoint anchor = [self shelfAnchorAtOffset:target.readFromLeft ? distance : -distance];
	CGFloat w = floor(size.width * scale), h = floor(size.height * scale);
	CGFloat y = MAX(NSMinY(self.bounds) + label, anchor.y - h / 2);
	return NSMakeRect(round(anchor.x - w / 2), round(y), w, h);
}

- (NSRect)shelfRectForSlot:(COShelfSlot)slot
{
	return [self shelfRectAtIndex:[target shelfIndexForSlot:slot]];
}

- (NSColor *)coverInk
{
	NSColor *background = [self.window.backgroundColor colorUsingColorSpace:NSColorSpace.genericGrayColorSpace];
	return [NSColor colorWithWhite:background.whiteComponent > 0.55 ? 0.14 : 0.93 alpha:1];
}

- (NSRect)shelfTitleRect
{
	NSPoint anchor = [self shelfAnchorAtOffset:0];
	return NSMakeRect(anchor.x - self.shelfLabelWidth / 2, anchor.y - 12, self.shelfLabelWidth, 24);
}

- (void)drawSelectedShelfTitle
{
	// A filename is only a temporary cue while a photo is loading.
	NSString *title = [target positionAtIndex:target.co_firstImagePageIndex].item.lastPathComponent;
	CODrawCaption(title, 0, self.shelfTitleRect, MIN(18, MAX(11, self.shelfLabelWidth * 0.044)),
		[self.coverInk colorWithAlphaComponent:0.65], YES);
}

// The selection can outrun the artwork. Leave the middle clear for a passing
// cover, and let the incoming book carry its own title once it is in view.
- (BOOL)needsTitleInMovingShelf
{
	NSRect title = self.shelfTitleRect;
	for (NSNumber *index in shelfLayers) {
		COShelfSlideLayer *tile = shelfLayers[index];
		if (!tile.contents || tile.hidden || tile.opacity <= 0) continue;
		if (NSIntersectsRect(tile.frame, title)) return NO;
		if (index.intValue == shelfDestination && NSPointInRect(tile.position, self.bounds)) return NO;
	}
	return YES;
}

// Keep the normal, full-quality drawing path at rest. Only the moving
// shelf uses layers, so page rendering and the thumbnail matrix are unchanged.
- (void)layoutMovingShelf
{
	if (!self.layer) return;
	CGFloat position = self.shelfCenter;
	int radius = target.shelfColumns / 2;
	int first = (int)floor(position) - radius, last = (int)ceil(position) + radius;
	CGFloat keyAlpha = MAX(0, 1 - fabs(position - shelfDestination) * 45);
	NSColor *ink = self.coverInk;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	for (NSNumber *number in shelfLayers.allKeys) {
		if (number.intValue < first || number.intValue > last) {
			[shelfLayers[number] removeFromSuperlayer];
			[shelfLayers removeObjectForKey:number];
		}
	}
	for (int index = first; index <= last; ++index) {
		NSImage *image = [self shelfImageAtIndex:index];
		if (!image) continue;
		NSRect rect = [self shelfRectAtIndex:index];
		if (NSIsEmptyRect(rect)) continue;
		COShelfSlideLayer *tile = shelfLayers[@(index)];
		if (!tile) {
			tile = [COShelfSlideLayer layer];
			tile.contentsScale = MAX(1, self.window.backingScaleFactor);
			shelfLayers[@(index)] = tile;
			[self.layer addSublayer:tile];
		}
		CGFloat distance = fabs(index - position);
		tile.opacity = MIN(1, radius + 1 - distance);
		// Keys belong to slots, not individual books. Reveal the new key
		// only when the book is settling into its destination.
		int offset = target.readFromLeft ? index - shelfDestination : shelfDestination - index;
		unichar key = target.showsPositionKeys ? [target positionKeyForShelfSlot:COShelfSlotForOffset(offset)] : 0;
		[tile layoutImage:image folder:[target folderPreviewAtIndex:index inView:self] pages:[target coverPageCountAtIndex:index]
			inRect:rect title:[target coverNameAtIndex:index] width:self.shelfLabelWidth key:key keyAlpha:keyAlpha
			ink:ink readFromLeft:target.readFromLeft selected:distance < 0.5];
	}
	[CATransaction commit];
	if (!shelfLayers.count) {
		[self finishShelfMotion];
		return;
	}
	BOOL showTitle = [self needsTitleInMovingShelf];
	if (showTitle != showMovingShelfTitle) {
		showMovingShelfTitle = showTitle;
		[self setNeedsDisplayInRect:self.shelfTitleRect];
	}
}

- (void)drawShelf
{
	if (self.isShelfMoving) {
		if (showMovingShelfTitle) [self drawSelectedShelfTitle];
		return;
	}
	fRect = [self shelfRectForSlot:COShelfCenter];
	sRect = NSZeroRect;
	for (int slot = 0; slot < target.shelfColumns; ++slot) {
		int index = [target shelfIndexForSlot:slot];
		NSImage *image = [target shelfCoverAtIndex:index];
		if (!image) {
			if (slot == COShelfCenter) [self drawSelectedShelfTitle];
			continue;
		}
		unichar key = target.showsPositionKeys ? [target positionKeyForDisplayedImageAtIndex:slot] : 0;
		CODrawShelfCover(image, [target folderPreviewAtIndex:index inView:self], [target coverPageCountAtIndex:index], [self shelfRectForSlot:slot],
			[target coverNameAtIndex:index], self.shelfLabelWidth,
			key, self.coverInk, target.readFromLeft, slot == COShelfCenter);
	}
}

- (void)drawPage:(NSImage *)image atIndex:(int)index inRect:(NSRect)rect
{
	NSString *name = [target coverNameAtIndex:index];
	unichar key = name && target.showsPositionKeys ? [target positionKeyForDisplayedImageAtIndex:index - target.co_firstImagePageIndex] : 0;
	COFolderPreview *folder = name ? [target folderPreviewAtIndex:index inView:self] : nil;
	CODrawPageOrCover(image, folder, name ? [target coverPageCountAtIndex:index] : 0, rect, name, key,
		name ? self.coverInk : nil, target.readFromLeft, rotateMode);
}

-(void)drawRect:(NSRect)frameRect
{
    if (_image == nil && !target.isBookShelf) {
        [super drawRect:frameRect];
    } else {
        NSGraphicsContext *gc = [NSGraphicsContext currentContext];
        switch (interpolation) {
            case 1:
                [gc setImageInterpolation:NSImageInterpolationNone];
                break;
            case 2:
                [gc setImageInterpolation:NSImageInterpolationLow];
                break;
            case 3:
                [gc setImageInterpolation:NSImageInterpolationHigh];
                break;
            default:
                [gc setImageInterpolation:NSImageInterpolationDefault];
                break;
        }
        if (target.isBookShelf) {
            [self drawShelf];
        } else if ([target firstImage] && images) {
            [self drawImages:[target image1] and:[target image2]];
        } else {
            //single & oldscroll
            [self drawImage:_image];
        }
    }
    
	if (lensWindow) [self drawLoupe];
}

/*
 fitScreenMode 1's "fit full screen width, letterbox height" layout math -
 verified byte-identical to fitScreenMode 3's "small image or 90/270
 rotation" sub-branch in -getDrawImageInfo:, since a single small/rotated
 page in two-page mode lays out the same way as one full-screen
 fitScreenMode-1 page.
 */
- (void)co_applyFitWidthLayoutForWidthValue:(int)widthValue
								 heightValue:(int)heightValue
							screenWidthValue:(float)screenWidthValue
						   screenHeightValue:(float)screenHeightValue
									 infodic:(NSMutableDictionary *)infodic
										   x:(float *)x
										   y:(float *)y
									   width:(float *)width
									  height:(float *)height
{
	float rate = screenWidthValue/widthValue;
	if (maxEnlargement != 0 && rate > maxEnlargement) {
		rate = maxEnlargement;
	}
	*width = widthValue*rate;
	*height = heightValue*rate;
	*x = screenWidthValue-*width;
	*x = *x/2;
	*y = screenHeightValue-*height;
	*y = *y/2;
	if (*height < screenHeightValue) {
		[infodic setObject:NSStringFromSize(NSMakeSize(screenWidthValue,screenHeightValue)) forKey:@"frameSize"];
	} else {
		[infodic setObject:NSStringFromSize(NSMakeSize(screenWidthValue,(int)*height)) forKey:@"frameSize"];
		*y = 0;
	}
}

- (NSMutableDictionary *)getDrawImageInfo:(NSImage*)image
{
    NSMutableDictionary *infodic = [NSMutableDictionary dictionary];
    
    int widthValue,heightValue;
    if (rotateMode==1||rotateMode==3) {
        widthValue = [image size].height;
        heightValue = [image size].width;
    } else {
        widthValue = [image size].width;
        heightValue = [image size].height;
    }

    float screenWidthValue = NSWidth([[[self window] contentView] frame]);
    float screenHeightValue = NSHeight([[[self window] contentView] frame]);
    
    float x,y,width,height;
    if (fitScreenMode == 1) {
        [self co_applyFitWidthLayoutForWidthValue:widthValue
                                       heightValue:heightValue
                                  screenWidthValue:screenWidthValue
                                 screenHeightValue:screenHeightValue
                                           infodic:infodic
                                                 x:&x y:&y width:&width height:&height];
    } else if (fitScreenMode == 2) {
        width = widthValue;
        height = heightValue;
        x = screenWidthValue-width;
        x = x/2;
        y = screenHeightValue-height;
        y = y/2;
        
        if (height < screenHeightValue) {
            if (width < screenWidthValue) {
                [infodic setObject:NSStringFromSize(NSMakeSize(screenWidthValue,screenHeightValue)) forKey:@"frameSize"];
            } else {
                [infodic setObject:NSStringFromSize(NSMakeSize((int)width,screenHeightValue)) forKey:@"frameSize"];
                x = 0;
            }
            //y = 0;
        } else {
            if (width < screenWidthValue) {
                [infodic setObject:NSStringFromSize(NSMakeSize((int)screenWidthValue,(int)height)) forKey:@"frameSize"];
            } else {
                [infodic setObject:NSStringFromSize(NSMakeSize((int)width,(int)height)) forKey:@"frameSize"];
                x = 0;
            }
            y = 0;
        }
    } else if (fitScreenMode == 3) {
        if ([target isSmallImage:image page:-1] || (rotateMode==1||rotateMode==3)) {
            //(readmode:single && smallImage) || (90回転)
            //とりあえずfitScreenMode==1と同じ
            [self co_applyFitWidthLayoutForWidthValue:widthValue
                                           heightValue:heightValue
                                      screenWidthValue:screenWidthValue
                                     screenHeightValue:screenHeightValue
                                               infodic:infodic
                                                     x:&x y:&y width:&width height:&height];
        } else {
            float rate = screenWidthValue/(widthValue/2);
            if (maxEnlargement != 0 && rate > maxEnlargement) {
                rate = maxEnlargement;
            }
            width = widthValue*rate;
            height = heightValue*rate;
            x = screenWidthValue*2-width;
            x = x/2;
            y = screenHeightValue-height;
            y = y/2;
            if (height < screenHeightValue) {
                [infodic setObject:NSStringFromSize(NSMakeSize(screenWidthValue*2,screenHeightValue)) forKey:@"frameSize"];
            } else {
                [infodic setObject:NSStringFromSize(NSMakeSize(screenWidthValue*2,(int)height)) forKey:@"frameSize"];
                y = 0;
                x = 0;
            }
        }
    } else {
        float rate = screenWidthValue/widthValue;
        float sRate = screenHeightValue/heightValue;
        if (rate > sRate) {
            rate = sRate;
        }
        if (maxEnlargement != 0 && rate > maxEnlargement) {
            rate = maxEnlargement;
        }
        width = widthValue*rate;
        height = heightValue*rate;
        x = screenWidthValue-width;
        x = x/2;
        y = screenHeightValue-height;
        y = y/2;
    }
	infodic[@"drawRect"] = [NSValue valueWithRect:NSMakeRect((int)x, (int)y, (int)width, (int)height)];
	return infodic;
}

- (void)drawImage:(NSImage*)image
{
	fRect = [[self getDrawImageInfo:image][@"drawRect"] rectValue];
	sRect = NSZeroRect;
	[self drawPage:image atIndex:target.co_firstImagePageIndex inRect:fRect];
}

/*
 -getDrawImagesInfo:and:'s 90/270-rotation fitScreenMode 1 layout math -
 verified byte-identical to its fitScreenMode 3 sub-branch (the original
 marked this with a "とりあえずfitScreenMode==1と同じ" - "same as
 fitScreenMode 1 for now" - comment). The 0/180-rotation fitScreenMode
 1/3 sub-branches are NOT included here: their scaling divisor and
 frameSize width genuinely differ (fitScreenMode 3 halves the combined
 width and doubles the frame width, for the two-page spread), so
 unifying those would risk conflating two different layouts.
 */
- (void)co_applyRotatedSpreadFitWidthLayoutWithSRate1:(float)sRate1
												sRate2:(float)sRate2
										  widthValue01:(int)widthValue01
										 heightValue01:(int)heightValue01
										  widthValue02:(int)widthValue02
										 heightValue02:(int)heightValue02
										fullscreenSize:(NSSize)fullscreenSize
									   outFullscreenRect:(NSRect *)outFullscreenRect
										   infodic:(NSMutableDictionary *)infodic
										   widthValue1:(int *)widthValue1
										  heightValue1:(int *)heightValue1
										   widthValue2:(int *)widthValue2
										  heightValue2:(int *)heightValue2
{
	*widthValue1 = widthValue01*sRate1;
	*heightValue1 = heightValue01*sRate1;
	*widthValue2 = widthValue02*sRate2;
	*heightValue2 = heightValue02*sRate2;
	if (maxEnlargement != 0) {
		if (*widthValue1 > (widthValue01*maxEnlargement)) {
			*widthValue1 = widthValue01;
			*heightValue1 = heightValue01;
		}
		if (*heightValue1 > (heightValue01*maxEnlargement)) {
			*widthValue1 = widthValue01;
			*heightValue1 = heightValue01;
		}
		if (*widthValue2 > (widthValue02*maxEnlargement)) {
			*widthValue2 = widthValue02;
			*heightValue2 = heightValue02;
		}
		if (*heightValue2 > (heightValue02*maxEnlargement)) {
			*widthValue2 = widthValue02;
			*heightValue2 = heightValue02;
		}
	}
	[infodic setObject:NSStringFromSize(NSMakeSize((int)fullscreenSize.height,(int)(*widthValue1+*widthValue2))) forKey:@"frameSize"];
	NSRect newFullscreenRect = [self frame];
	*outFullscreenRect = NSMakeRect(newFullscreenRect.origin.x,newFullscreenRect.origin.y,newFullscreenRect.size.height,newFullscreenRect.size.width);
}

- (NSMutableDictionary *)getDrawImagesInfo:(NSImage*)image1 and:(NSImage*)image2
{
    NSMutableDictionary *infodic = [NSMutableDictionary dictionary];
    
    NSRect fullscreenRect,leftRect,rightRect;
    ViewerSpreadScreenSplit *screenSplit = [ViewerSpreadScreenSplit assignForContentViewFrame:[[[self window] contentView] frame] rotateMode:rotateMode];
    fullscreenRect = screenSplit.fullscreenRect;
    leftRect = screenSplit.leftRect;
    rightRect = screenSplit.rightRect;

    
    int widthValue01 = [image1 size].width;
    int heightValue01 = [image1 size].height;
    
    int widthValue02 = [image2 size].width;
    int heightValue02 = [image2 size].height;
    
    int widthValue1 = widthValue01;
    int heightValue1 = heightValue01;
    int widthValue2 = widthValue02;
    int heightValue2 = heightValue02;
    
    float screenWidthValue = leftRect.size.width;
    float screenHeightValue = leftRect.size.height;
    
    if (fitScreenMode == 2) {
        float highest = heightValue1;
        if (heightValue2 > heightValue1) highest=heightValue2;
        
        if (rotateMode==1||rotateMode==3) {
            if (((int)widthValue1+(int)widthValue2) < fullscreenRect.size.width) {
                if (highest < screenHeightValue) {
                    [infodic setObject:NSStringFromSize(NSMakeSize((int)fullscreenRect.size.height,(int)fullscreenRect.size.width)) forKey:@"frameSize"];
                } else {
                    [infodic setObject:NSStringFromSize(NSMakeSize((int)highest,(int)fullscreenRect.size.width)) forKey:@"frameSize"];
                }
            } else {
                if (highest < screenHeightValue) {
                    [infodic setObject:NSStringFromSize(NSMakeSize((int)fullscreenRect.size.height,((int)widthValue1+(int)widthValue2))) forKey:@"frameSize"];
                } else {
                    [infodic setObject:NSStringFromSize(NSMakeSize((int)highest,((int)widthValue1+(int)widthValue2))) forKey:@"frameSize"];
                }
            }
            fullscreenRect = [self frame];
            fullscreenRect = NSMakeRect(fullscreenRect.origin.x,fullscreenRect.origin.y,fullscreenRect.size.height,fullscreenRect.size.width);
        } else {
            if (((int)widthValue1+(int)widthValue2) < fullscreenRect.size.width) {
                if (highest < screenHeightValue) {
                    [infodic setObject:NSStringFromSize(NSMakeSize((int)fullscreenRect.size.width,(int)fullscreenRect.size.height)) forKey:@"frameSize"];
                } else {
                    [infodic setObject:NSStringFromSize(NSMakeSize((int)fullscreenRect.size.width,(int)highest)) forKey:@"frameSize"];
                }
            } else {
                if (highest < screenHeightValue) {
                    [infodic setObject:NSStringFromSize(NSMakeSize(((int)widthValue1+(int)widthValue2),(int)fullscreenRect.size.height)) forKey:@"frameSize"];
                } else {
                    [infodic setObject:NSStringFromSize(NSMakeSize(((int)widthValue1+(int)widthValue2),(int)highest)) forKey:@"frameSize"];
                }
            }
            fullscreenRect = [self frame];
        }
    } else {
        float sRate1 = screenHeightValue/heightValue01;
        float sRate2 = screenHeightValue/heightValue02;

        ViewerSpreadInitialFit *initialFit = [ViewerSpreadInitialFit assignForWidthValue01:widthValue01 heightValue01:heightValue01 widthValue02:widthValue02 heightValue02:heightValue02 screenWidth:screenWidthValue screenHeight:screenHeightValue maxEnlargement:maxEnlargement];
        widthValue1 = initialFit.widthValue1;
        heightValue1 = initialFit.heightValue1;
        widthValue2 = initialFit.widthValue2;
        heightValue2 = initialFit.heightValue2;

        if (rotateMode==1||rotateMode==3) {
            //90,270度回転
            if (fitScreenMode == 0){
                ViewerSpreadHeightFit *heightFit = [ViewerSpreadHeightFit assignForWidthValue01:widthValue01 heightValue01:heightValue01 widthValue02:widthValue02 heightValue02:heightValue02 currentWidthValue1:widthValue1 currentHeightValue1:heightValue1 currentWidthValue2:widthValue2 currentHeightValue2:heightValue2 screenHeight:screenHeightValue maxEnlargement:maxEnlargement fullscreenWidth:fullscreenRect.size.width];
                widthValue1 = heightFit.widthValue1;
                heightValue1 = heightFit.heightValue1;
                widthValue2 = heightFit.widthValue2;
                heightValue2 = heightFit.heightValue2;
            } else if (fitScreenMode == 1 || fitScreenMode == 3) {
                [self co_applyRotatedSpreadFitWidthLayoutWithSRate1:sRate1
                                                              sRate2:sRate2
                                                        widthValue01:widthValue01
                                                       heightValue01:heightValue01
                                                        widthValue02:widthValue02
                                                       heightValue02:heightValue02
                                                      fullscreenSize:fullscreenRect.size
                                                   outFullscreenRect:&fullscreenRect
                                                             infodic:infodic
                                                         widthValue1:&widthValue1
                                                        heightValue1:&heightValue1
                                                         widthValue2:&widthValue2
                                                        heightValue2:&heightValue2];
            }
        } else {
            //0,180度回転
            ViewerSpreadHeightFit *heightFit = [ViewerSpreadHeightFit assignForWidthValue01:widthValue01 heightValue01:heightValue01 widthValue02:widthValue02 heightValue02:heightValue02 currentWidthValue1:widthValue1 currentHeightValue1:heightValue1 currentWidthValue2:widthValue2 currentHeightValue2:heightValue2 screenHeight:screenHeightValue maxEnlargement:maxEnlargement fullscreenWidth:fullscreenRect.size.width];
            widthValue1 = heightFit.widthValue1;
            heightValue1 = heightFit.heightValue1;
            widthValue2 = heightFit.widthValue2;
            heightValue2 = heightFit.heightValue2;
            if (fitScreenMode == 1 || fitScreenMode == 3) {
                ViewerSpreadWidthFit *widthFit = [ViewerSpreadWidthFit assignForWidthValue01:widthValue01 heightValue01:heightValue01 widthValue02:widthValue02 heightValue02:heightValue02 currentWidthValue1:widthValue1 currentHeightValue1:heightValue1 currentWidthValue2:widthValue2 currentHeightValue2:heightValue2 fullscreenWidth:fullscreenRect.size.width fullscreenHeight:fullscreenRect.size.height screenHeight:screenHeightValue maxEnlargement:maxEnlargement isDivideMode:(fitScreenMode == 3)];
                widthValue1 = widthFit.widthValue1;
                heightValue1 = widthFit.heightValue1;
                widthValue2 = widthFit.widthValue2;
                heightValue2 = widthFit.heightValue2;
                [infodic setObject:NSStringFromSize(widthFit.frameSize) forKey:@"frameSize"];
                fullscreenRect = [self frame];
            }

        }
    }
    
    ViewerSpreadCenterOffsets *centerOffsets = [ViewerSpreadCenterOffsets assignForFullscreenWidth:(int)fullscreenRect.size.width
                                                                                             height:(int)fullscreenRect.size.height
                                                                                        widthValue1:widthValue1
                                                                                       heightValue1:heightValue1
                                                                                        widthValue2:widthValue2
                                                                                       heightValue2:heightValue2];
    int center1 = centerOffsets.center1;
    int center2 = centerOffsets.center2;
    int x = centerOffsets.x;

    ViewerSpreadDrawRects *spreadRects = [ViewerSpreadDrawRects assignForRotateMode:rotateMode
                                                                        readFromLeft:[target readFromLeft]
                                                                         widthValue1:widthValue1
                                                                        heightValue1:heightValue1
                                                                         widthValue2:widthValue2
                                                                        heightValue2:heightValue2
                                                                             center1:center1
                                                                             center2:center2
                                                                                   x:x];
    fRect = spreadRects.fRect;
    sRect = spreadRects.sRect;
	return infodic;
}

- (void)drawImages:(NSImage*)image1 and:(NSImage*)image2
{
	// Use the same on-screen rectangles as the click and link handlers.
	[self getDrawImagesInfo:image1 and:image2];
	[self drawPage:image2 atIndex:target.co_secondImagePageIndex inRect:target.readFromLeft ? sRect : fRect];
	[self drawPage:image1 atIndex:target.co_firstImagePageIndex inRect:target.readFromLeft ? fRect : sRect];
}
#pragma mark slideshow
-(void)setSlideshow:(BOOL)b
{
	[accessoryView setSlideshow:b];
}

#pragma mark infoString
-(void)setInfoString:(NSString*)string
{
	[accessoryView setInfoString:string];
}

#pragma mark pageString
-(void)setPageString:(NSString*)string
{
	[accessoryView setPageString:string];
}

-(NSString*)pageString
{
	return [accessoryView pageString];
}

#pragma mark accessory

-(void)drawLoupe
{
	if (lensWindow) {
		LoupeView *winContentView = [lensWindow contentView];
		lensOldPoint = [[self window] mouseLocationOutsideOfEventStream];
		if (!NSPointInRect([[[self window] contentView] convertPoint:lensOldPoint toView:self],[self visibleRect])) {
			[winContentView setHidden:YES];
			return;
		} else {
			[winContentView setHidden:NO];
		}
		lensOldPoint.x += [[self window] frame].origin.x;
		lensOldPoint.y += [[self window] frame].origin.y;
		
		NSRect selfContentRect = [[[self window] contentView] frame];
		selfContentRect.origin.x += [[self window] frame].origin.x;
		selfContentRect.origin.y += [[self window] frame].origin.y;
		
		NSRect lensWindowRect = NSMakeRect((int)(lensOldPoint.x-lensSize/2),(int)(lensOldPoint.y-lensSize/2),lensSize,lensSize);
		
		NSPoint mPoint;
		mPoint = [[[self window] contentView] convertPoint:[[self window] mouseLocationOutsideOfEventStream] toView:self];
		if (NSPointInRect(mPoint,fRect) || NSPointInRect(mPoint,sRect)) {
			[winContentView setHidden:NO];
		} else {
			[winContentView setHidden:YES];
			return;
		}
        
        [winContentView setTargetController:target];
        [winContentView setMPoint:mPoint];
        [winContentView setFRect:fRect];
        [winContentView setSRect:sRect];
        [winContentView setLensRate:lensRate];
        [winContentView setLensSize:lensSize];
        [winContentView setRotateMode:rotateMode];
        [winContentView setInterpolation:interpolation];
        [winContentView setParentFrame:[self frame]];
        [winContentView display];
        
        [lensWindow setFrame:lensWindowRect display:true];
    }
	
}

#pragma mark set
-(void)setScreenFitMode:(int)mode
{
	if (mode == 0) {
		fitScreenMode = mode;
		[self setFrameSize:NSMakeSize([[[self window] contentView] frame].size.width,[[[self window] contentView] frame].size.height)];
		return;
	}
	fitScreenMode = mode;
}
- (void)setFrame:(NSRect)frameRect
{
	[super setFrame:frameRect];
}
- (void)setAccessoryWindowFrame
{
    NSRect temp = [[[self window] contentView] frame];
    temp.origin = [[self window] frame].origin;
    [accessoryWindow setFrame:temp display:YES];
    //[self displayIfNeededInRect:[self visibleRect]];
    //[self setNeedsDisplayInRect:[self visibleRect]];
}
- (BOOL)isLoupeVisible
{
	return lensWindow != nil;
}

-(void)setLoupe
{
	if (lensWindow) {
		[[self window] removeChildWindow:lensWindow];
		[lensWindow close];
		lensWindow = nil;
		[self resetCursorRects];
	} else {
		lensWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,lensSize,lensSize)
												 styleMask:NSWindowStyleMaskBorderless
												   backing:NSBackingStoreBuffered
													 defer:NO];
		[lensWindow setReleasedWhenClosed:YES];
		[lensWindow setBackgroundColor:[NSColor clearColor]];
		[lensWindow setOpaque:NO];
		[lensWindow setIgnoresMouseEvents:YES];
        [lensWindow setContentView:[[[LoupeView alloc] init] autorelease]];
		lensOldPoint = [[self window] mouseLocationOutsideOfEventStream];
		lensOldPoint.x += [[self window] frame].origin.x;
		lensOldPoint.y += [[self window] frame].origin.y;
		[lensWindow setFrame:NSMakeRect((int)(lensOldPoint.x-lensSize/2),(int)(lensOldPoint.y-lensSize/2),lensSize,lensSize) display:YES];
		
		[[self window] addChildWindow:lensWindow ordered:NSWindowAbove];
		[self resetCursorRects];
		[lensWindow orderFront:self];
		[self drawLoupe];
	}
}
-(void)setLoupeRate
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if (lensRate != [defaults floatForKey:@"LoupeRate"] && lensWindow) {
		lensRate = [defaults floatForKey:@"LoupeRate"];
		
		[self drawLoupe];
        /*
		NSMutableDictionary* attr = [NSMutableDictionary dictionary];
		[attr setObject:[NSColor whiteColor] forKey:NSForegroundColorAttributeName];
		[attr setObject:[NSColor darkGrayColor] forKey:NSBackgroundColorAttributeName];
		
		NSAttributedString *string;
		if (lensRate == 1) {
			string = [[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" Original "] attributes:attr] autorelease];
		} else {
			string = [[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" x%1.2f ",lensRate] attributes:attr] autorelease];
		}
		
		NSView *winContentView = [lensWindow contentView];
		[winContentView lockFocus];
		[string drawAtPoint:NSMakePoint(1,1)];
		[winContentView unlockFocus];
		
		[winContentView displayIfNeeded];
		[lensWindow displayIfNeeded];
        */
	} else {
		lensRate = [defaults floatForKey:@"LoupeRate"];
	}
}
-(BOOL)loupeIsVisible
{
	return [lensWindow isVisible];
}
#pragma mark rotate
-(void)rotateRight
{
	rotateMode--;
	if (rotateMode < 0) {
		rotateMode = 3;
	}
	[self imageDisplay];
	//[self display];
}

-(void)rotateLeft
{
	rotateMode++;
	if (rotateMode > 3) {
		rotateMode = 0;
	}
    [self imageDisplay];
	//[self display];
}


#pragma mark -
- (void)resetCursorRects
{
	[crossCursor release];
	crossCursor = nil;
	if (lensWindow || [accessoryView isMouseInPageBar]) {
		NSImage *cursorImage = [[[NSImage alloc] initWithContentsOfFile:
			[[NSBundle mainBundle] pathForResource:@"cross" ofType:@"tiff"]] autorelease];
		crossCursor = [[NSCursor alloc] initWithImage:cursorImage
											  hotSpot:NSMakePoint(7,8)];
		[crossCursor set];
		[self addCursorRect:[self visibleRect] cursor:crossCursor];
	} else {
		if (pointerPhase == COPointerScrollArmed || pointerPhase == COPointerScrolling) {
			[self addCursorRect:[self visibleRect] cursor:[NSCursor closedHandCursor]];
		} else {
			if (!lensWindow && !NSContainsRect([[[self window] contentView] frame],[self frame])) {
				[self addCursorRect:[self visibleRect] cursor:[NSCursor openHandCursor]];
			} else {
				[super resetCursorRects];
			}
			[self setUrlRect];
		}
	}
}

#pragma mark return
-(int)tempPageNum
{
	return [accessoryView tempPageNum];
}

-(BOOL)pageMover
{
	return [accessoryView pageMover];
}
- (void)beginPageEntry { [accessoryView beginPageEntry]; }
- (void)appendPageDigit:(int)digit { [accessoryView appendPageDigit:digit]; }
- (void)deletePageDigit { [accessoryView deletePageDigit]; }
- (void)cancelPageEntry { [accessoryView cancelPageEntry]; }

- (AccessoryView *)accessoryView
{
	return accessoryView;
}

@end

@implementation CustomImageView(private)
/*
 Builds the clickable link-rect list (and matching cursor rects) for one
 page's rect+image, shared by -setUrlRect's fRect/sRect handling below,
 which differed only in which rect/image pair they operated on.
 */
- (void)co_addUrlRectsForRect:(NSRect)rect image:(NSImage *)image
{
	if (image && [image respondsToSelector:@selector(linkList)]) {
		NSArray *linkList = [(COPDFImage*)image linkList];
		NSRect tempRect = rect;
		float rate;
		if (rotateMode==1 || rotateMode==3) {
			rate = [image size].width/tempRect.size.height;
		} else {
			rate = [image size].width/tempRect.size.width;
		}
		int i;
		NSRect linkRect,newLinkRect;
		int w,h,x,y;
		for (i=0;i<[linkList count];i++) {
			linkRect = [[(NSDictionary*)[linkList objectAtIndex:i] valueForKey:@"rect"] rectValue];
			w = linkRect.size.width/rate;
			h = linkRect.size.height/rate;
			x = linkRect.origin.x/rate;
			y = linkRect.origin.y/rate;
			newLinkRect = NSMakeRect(tempRect.origin.x+x,tempRect.origin.y+y,w,h);
			if (rotateMode==1) {
				newLinkRect = NSMakeRect(tempRect.origin.x+tempRect.size.width-y-h,tempRect.origin.y+x,h,w);
			} else if (rotateMode==2) {
				newLinkRect = NSMakeRect(tempRect.origin.x+tempRect.size.width-x-w,tempRect.origin.y+tempRect.size.height-y-h,w,h);
			} else if (rotateMode==3) {
				newLinkRect = NSMakeRect(tempRect.origin.x+y,tempRect.origin.y+tempRect.size.height-x-w,h,w);
			}
			[self addCursorRect:newLinkRect cursor:[NSCursor pointingHandCursor]];
			[urlRectArray addObject:[NSDictionary dictionaryWithObjectsAndKeys:[NSValue valueWithRect:newLinkRect],@"rect",[(NSDictionary*)[linkList objectAtIndex:i] valueForKey:@"url"],@"url",nil]];
		}
	}
}

-(void)setUrlRect
{
	[urlRectArray removeAllObjects];
	if (target.isBookShelf) return;
	if ([target openLinkMode]<2) {
		if (!NSIsEmptyRect(fRect)) {
			NSImage *image;
			if (images) {
				if ([target readFromLeft]) {
					image = [target image1];
				} else {
					image = [target image2];
				}
			} else {
				image = [target image1];
			}
			int index = images && !target.readFromLeft ? target.co_secondImagePageIndex : target.co_firstImagePageIndex;
			if (![target coverNameAtIndex:index]) [self co_addUrlRectsForRect:fRect image:image];
		}
		if (!NSIsEmptyRect(sRect)) {
			NSImage *image;
			if (images) {
				if ([target readFromLeft]) {
					image = [target image2];
				} else {
					image = [target image1];
				}
			} else {
				image = [target image1];
			}
			int index = images && !target.readFromLeft ? target.co_firstImagePageIndex : target.co_secondImagePageIndex;
			if (![target coverNameAtIndex:index]) [self co_addUrlRectsForRect:sRect image:image];
		}
	}
}
-(NSURL*)urlWithPoint:(NSPoint)pt
{
	if ([target openLinkMode]<2) {
		NSPoint mPoint;
		mPoint = [[[self window] contentView] convertPoint:pt toView:self];
		
		int i;
		for (i=0;i<[urlRectArray count];i++) {
			if (NSPointInRect(mPoint,[[[urlRectArray objectAtIndex:i] objectForKey:@"rect"] rectValue])) {
				return [[urlRectArray objectAtIndex:i] objectForKey:@"url"];
			}
		}
	}
	return nil;
}
@end
