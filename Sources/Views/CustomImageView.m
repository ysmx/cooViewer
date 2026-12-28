#import "CustomImageView.h"
#import "COCoverDrawing.h"
#import "COSavedSearch.h"
#import "NSBezierPath_Adding.h"
#import "NSAttributedString_Adding.h"
#import "AccessoryView.h"
#import "AccessoryWindow.h"
#import "cooViewer-Swift.h"

// Distances are in slots, independent of the window width and reading direction.
typedef struct {
	CFTimeInterval start, duration;
	CGFloat origin, velocity;
	int destination;
	CGFloat initialEmphasis, targetEmphasis;
	CFTimeInterval hold;
} COShelfMotion;

@interface COShelfButton : NSAccessibilityElement <NSAccessibilityButton>
@property (nonatomic, weak) CustomImageView *view;
@property (nonatomic, weak) COReadingSequence *sequence;
@property (nonatomic) int index;
@end

@interface CustomImageView ()
{
	id shelfClock;
	COShelfMotion shelfMotion;
	BOOL showShelfTitle;
	CGFloat shelfPosition, shelfEmphasis;
	unichar shelfKeys[COMaxShelfColumns];
	NSMutableDictionary<NSNumber *, NSImage *> *departingCovers;
	NSMutableDictionary<NSNumber *, COShelfSlideLayer *> *shelfLayers;
	NSDictionary<NSNumber *, COShelfButton *> *shelfButtons;
}
- (NSRect)shelfRectAtIndex:(int)index;
- (CGFloat)shelfCenter;
- (void)layoutShelfLayers;
- (void)closeLoupe;
- (NSRect)visibleShelfRectAtIndex:(int)index;
- (COReadingPosition *)positionForShelfButton:(COShelfButton *)button;
- (BOOL)openShelfButton:(COShelfButton *)button;
@end

@implementation COShelfButton
- (id)accessibilityParent { return _view; }
- (NSRect)accessibilityFrame
{
	CustomImageView *view = _view;
	if (!view || !_sequence) return NSZeroRect;
	return NSAccessibilityFrameInView(view, [view visibleShelfRectAtIndex:_index]);
}
- (NSString *)accessibilityLabel
{
	COReadingPosition *position = [_sequence positionAtIndex:_index];
	return position ? COCoverAccessibilityLabel([position.sequence.loader displayNameForItem:position.item], position.folder, position.cover) : nil;
}
- (BOOL)isAccessibilityEnabled { return [_view positionForShelfButton:self].openPath.length > 0; }
- (BOOL)accessibilityPerformPress { return [_view openShelfButton:self]; }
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
	[NSNotificationCenter.defaultCenter removeObserver:self];
	[self clearShelfLayers];
	[self closeLoupe];
	[pressedPosition release];
	[pressedActions release];
	[gestureActions release];
	[_image release];
	[dragScrollDic release];
	[urlRectArray release];
	[filters release];
	[crossCursor release];
	[super dealloc];
}
- (void)setTarget:(id)tar
{
	if (target != tar) {
		[self cancelPointerInteraction];
		[self finishGesture];
		[self clearShelfLayers];
	}
	target = tar;
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
	if (newWindow != self.window) {
		[self clearShelfLayers];
		[self closeLoupe];
	}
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
	
	[self refreshShelfKeys];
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
	if (target.isBookShelf) {
		int index = [self shelfIndexAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
		return [[target positionAtIndex:index] positionForImage:[self shelfImageAtIndex:index]];
	}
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
	[pressedActions release];
	pressedActions = nil;
	cursorMoved = NSZeroPoint;
}

-(void)mouseDown:(NSEvent *)event
{
	int button = [ViewerActionResolver mouseButton:event];
	BOOL contextClick = [ViewerActionResolver isContextMenuClick:event];
	if (button != 0 || event.clickCount != 2 || pointerPhase != COPointerIdle || contextClick)
		[self cancelPointerInteraction];
	if (!pressedActions) pressedActions = [target.readerActions retain];
	if (!pressedActions.current) { [self cancelPointerInteraction]; return; }
	pressedButton = button;
	pointerPhase = COPointerPressed;
	time = [event timestamp];
	cursorMoved = NSMakePoint(0,0);
	oldPoint=[event locationInWindow];
	
	if (button != 0 || event.clickCount == 1 || contextClick) {
		pressedPosition = [[self positionForEvent:event] retain];
	}
	
	unsigned int cMod = 100 + [ViewerActionResolver mouseMask:event];
	
	NSArray *array = dragScrollDic[@(fitScreenMode).stringValue];
	if ([ViewerActionResolver armsScroll:array ?: @[] button:button modifier:cMod mode:fitScreenMode]) {
		pointerPhase = COPointerScrollArmed;
		if (!lensWindow && ![accessoryView isMouseInPageBar]) [[NSCursor closedHandCursor] set];
	}
}

- (void)mouseDragged:(NSEvent *)event
{	
	if (pointerPhase == COPointerIdle || [ViewerActionResolver mouseButton:event] != pressedButton) return;
	if (!pressedActions.current) { [self cancelPointerInteraction]; return; }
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
	if (pointerPhase == COPointerIdle || [ViewerActionResolver mouseButton:event] != pressedButton) return;
	if (!pressedActions.current) { [self cancelPointerInteraction]; return; }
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
	} else if ([ViewerActionResolver isContextMenuClick:event]) {
		// Resolve after drag detection, before page bar, link and double-click actions.
		[target mouseAction:event];
		[self cancelPointerInteraction];
	} else {
		if (NSPointInRect([event locationInWindow], [accessoryView pageBarRect])){
			if ([target indicator] && ![lensWindow isVisible]) {
				[pressedActions jumpToFraction:[ViewerMouseGesture pageBarFractionWithPointX:[event locationInWindow].x
																	  barRect:[accessoryView pageBarRect]
																 readFromLeft:[target readFromLeft]]];
			} else {
				[target mouseAction:event];
			}
			[self cancelPointerInteraction];
		} else {
			if (pressedButton == 0) {
				NSURL *url = [self urlWithPoint:[event locationInWindow]];
				if (url!=nil) {
					[self cancelPointerInteraction];
					[target openLink:url];
					cursorMoved = NSMakePoint(0,0);
					return;
				}
				if (event.clickCount > 1 && pressedPosition.openPath) {
					COReadingPosition *position = [[pressedPosition retain] autorelease];
					id<COReaderActions> actions = [[pressedActions retain] autorelease];
					[self cancelPointerInteraction];
					[actions openReaderPosition:position];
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
	[gestureActions release];
	gestureActions = [target.readerActions retain];
	trackingGesture = YES;
	mt_rotation = 0;
	mt_deltaZ = 0;
	mt_didAction = NO;
}

- (void)finishGesture
{
	[gestureActions release];
	gestureActions = nil;
	trackingGesture = NO;
}

- (void)endGestureWithEvent:(NSEvent *)event { [self finishGesture]; }

// AppKit delivers both phased gestures and single, unphased swipes.
- (BOOL)acceptGestureEvent:(NSEvent *)event
{
	if (event.phase == NSEventPhaseBegan) [self beginGestureWithEvent:event];
	BOOL current = trackingGesture ? gestureActions.current : event.phase == NSEventPhaseNone && target.readerActions != nil;
	if (event.phase == NSEventPhaseEnded || event.phase == NSEventPhaseCancelled) [self finishGesture];
	return current && event.phase != NSEventPhaseCancelled;
}

- (void)magnifyWithEvent:(NSEvent *)event
{
	if (![self acceptGestureEvent:event]) return;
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
	if (![self acceptGestureEvent:event]) return;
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
	if (![self acceptGestureEvent:event]) return;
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

- (void)setImage:(NSImage *)image
{
	[self setImage:image spread:NO];
}

- (void)setImages:(NSImage *)image
{
	[self setImage:image spread:YES];
}

- (void)setImage:(NSImage *)image spread:(BOOL)spread
{
	[urlRectArray removeAllObjects];
	images = spread;
	if (_image != image) {
		[_image release];
		_image = [image retain];
	}
	if (image) [self imageDisplay];
	else [super setImage:nil];
	if (self.window && shelfButtons && !self.isShelfMoving)
		NSAccessibilityPostNotification(self, NSAccessibilityLayoutChangedNotification);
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

- (CGFloat)shelfPitch
{
	return self.shelfColumnWidth * 0.93;
}

- (CGFloat)shelfLabelWidth
{
	// Text and moving caption bitmaps must agree on the last pixel.
	return round(self.shelfColumnWidth * 0.87);
}

- (NSSize)shelfCoverBounds
{
	CGFloat height = NSHeight(self.bounds);
	CGFloat available = height - COCoverLabelSpace(self.shelfLabelWidth, YES) - 8;
	return NSMakeSize(self.shelfColumnWidth * 0.948, MIN(height * 0.76, MAX(0, available)));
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

// Cubic Hermite interpolation with zero terminal velocity. Sample the same
// curve at key time and at display time, even when they fall between frames.
static CGFloat COShelfPosition(COShelfMotion motion, CFTimeInterval now, CGFloat *velocity)
{
	CGFloat t = MIN(1, MAX(0, (now - motion.start) / motion.duration));
	CGFloat distance = motion.destination - motion.origin;
	if (velocity) {
		*velocity = distance * 6 * t * (1 - t) / motion.duration +
			motion.velocity * (1 - t) * (1 - 3 * t);
	}
	return motion.origin + distance * t * t * (3 - 2 * t) +
		motion.velocity * motion.duration * t * (1 - t) * (1 - t);
}

// Wait just beyond the next expected repeat before restoring the center.
// Sampling by elapsed time also handles a display link that skipped frames.
static CGFloat COShelfEmphasis(COShelfMotion motion, CFTimeInterval now)
{
	CFTimeInterval elapsed = MAX(0, now - motion.start);
	CGFloat change = MIN(elapsed, motion.hold) / 0.10;
	CGFloat held = motion.initialEmphasis + MIN(change, MAX(-change, motion.targetEmphasis - motion.initialEmphasis));
	CGFloat t = MIN(1, MAX(0, (elapsed - motion.hold) / 0.10));
	return held + (1 - held) * t * t * (3 - 2 * t);
}

- (void)aimShelfAt:(int)center from:(int)previous atTime:(CFTimeInterval)now
{
	const CFTimeInterval singleStep = 0.24;
	COShelfMotion next = { .start = now, .origin = previous, .destination = center, .duration = singleStep,
		.initialEmphasis = 1, .targetEmphasis = 1 };
	if (self.isShelfMoving) {
		CFTimeInterval interval = now - shelfMotion.start;
		CGFloat velocity;
		CGFloat position = COShelfPosition(shelfMotion, now, &velocity);
		// Keep at most two trailing slots, even after a burst of queued key events.
		next.origin = MIN(center + 2, MAX(center - 2, position));
		next.duration = MIN(singleStep, MAX(0.05, 2 * interval));
		CGFloat remaining = center - next.origin;
		// Stop on reversal. This slope bound keeps the cubic monotone.
		if (velocity * remaining > 0)
			next.velocity = copysign(MIN(fabs(velocity), 3 * fabs(remaining) / next.duration), velocity);
		next.initialEmphasis = COShelfEmphasis(shelfMotion, now);
		// Soften the zoom only when crossing another slot. A quick undo
		// should just return the original cover to full size.
		if (fabs(remaining) >= 1) {
			// Keep a small cue at 30 repeats/s and full emphasis at 150 ms.
			next.targetEmphasis = MIN(1, MAX(0.08, (interval - 0.03) / 0.12));
			next.hold = MIN(0.16, MAX(0.05, interval + 0.01));
		}
	}
	shelfMotion = next;
}

// A view display link follows its window, but its requested range is ours.
// Keep the same timeline when crossing between fixed and variable rate screens.
- (void)shelfScreenDidChange:(NSNotification *)notification API_AVAILABLE(macos(14.0))
{
	float peak = MIN(120, self.window.screen.maximumFramesPerSecond);
	CADisplayLink *link = shelfClock;
	link.preferredFrameRateRange = peak > 0 ? CAFrameRateRangeMake(MIN(60, peak), peak, peak) : CAFrameRateRangeDefault;
}

- (void)stopShelfClock
{
	if (!shelfClock) return;
	[NSNotificationCenter.defaultCenter removeObserver:self name:NSWindowDidChangeScreenNotification object:self.window];
	[shelfClock invalidate];
	[shelfClock release];
	shelfClock = nil;
	[departingCovers release];
	departingCovers = nil;
}

// The clock owns only the trajectory and trailing covers. Visible layers
// belong to the folder, including the first and last frames of a slide.
- (void)clearShelfLayers
{
	[self stopShelfClock];
	[shelfButtons release];
	shelfButtons = nil;
	showShelfTitle = NO;
	if (!shelfLayers) return;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	for (CALayer *tile in shelfLayers.allValues) [tile removeFromSuperlayer];
	[CATransaction commit];
	[shelfLayers release];
	shelfLayers = nil;
}

- (void)finishShelfMotion
{
	if (!shelfClock) return;
	[self stopShelfClock];
	[self layoutShelfLayers];
	if (self.window && shelfButtons) NSAccessibilityPostNotification(self, NSAccessibilityLayoutChangedNotification);
	[target refreshShortcutGuide];
	[target openPendingSiblingIfReady];
}

- (void)updateShelfAtTime:(CFTimeInterval)now
{
	if (!shelfClock) return;
	shelfEmphasis = COShelfEmphasis(shelfMotion, now);
	if ((now - shelfMotion.start >= shelfMotion.duration && shelfEmphasis >= 1) || !self.allowsShelfMotion) {
		[self finishShelfMotion];
		return;
	}
	shelfPosition = COShelfPosition(shelfMotion, now, NULL);
	if (fabs(shelfPosition - shelfMotion.destination) * self.shelfPitch * MAX(1, self.window.backingScaleFactor) < 0.5)
		shelfPosition = shelfMotion.destination;
	[self layoutShelfLayers];
}

- (void)tickShelf:(id)sender
{
	if (sender != shelfClock) return;
	if (@available(macOS 14.0, *)) {
		[self updateShelfAtTime:((CADisplayLink *)sender).timestamp];
	} else {
		[self updateShelfAtTime:self.shelfTime];
	}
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
	BOOL moving = self.isShelfMoving;
	// Repeating through unloaded books only changes the title. No clock is needed.
	if (!moving) {
		int first = previous - radius, last = previous + radius;
		while (first <= last && ![target shelfCoverAtIndex:first]) ++first;
		if (first > last) return;
	}
	[self aimShelfAt:center from:previous atTime:self.shelfTime];
	if (moving && shelfMotion.origin == center && shelfPosition == center && shelfEmphasis == 1) {
		[self finishShelfMotion];
		return;
	}
	if (!moving) {
		shelfPosition = previous;
		shelfEmphasis = 1;
		departingCovers = [NSMutableDictionary new];
		if (@available(macOS 14.0, *)) {
			CADisplayLink *link = [self displayLinkWithTarget:self selector:@selector(tickShelf:)];
			shelfClock = [link retain];
			if (self.window) {
				[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(shelfScreenDidChange:)
					name:NSWindowDidChangeScreenNotification object:self.window];
				[self shelfScreenDidChange:nil];
			}
			[link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
		} else {
			NSTimer *clock = [NSTimer timerWithTimeInterval:1.0/60 target:self selector:@selector(tickShelf:) userInfo:nil repeats:YES];
			shelfClock = [clock retain];
			[NSRunLoop.mainRunLoop addTimer:clock forMode:NSRunLoopCommonModes];
		}
		[self refreshShelfKeys];
	}
	// One more cover is visible at the trailing edge until it leaves the view.
	if (image) departingCovers[@(exiting)] = image;
	for (NSNumber *item in departingCovers.allKeys) {
		if (abs(item.intValue - center) > radius + 2) [departingCovers removeObjectForKey:item];
	}
	// Later key events only retarget the next display refresh.
	if (!moving) [self layoutShelfLayers];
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
	return NSMakePoint(NSMidX(self.bounds) + offset * self.shelfPitch,
		NSMidY(self.bounds) + NSHeight(self.bounds) * 0.027);
}

- (int)visibleShelfIndexForSlot:(COShelfSlot)slot
{
	if (slot < 0 || slot >= target.shelfColumns) return -1;
	if (!self.isShelfMoving) {
		int index = [target shelfIndexForSlot:slot];
		return [target shelfCoverAtIndex:index] ? index : -1;
	}
	// Position keys stay in screen order even when the reading direction changes.
	// A key in the space between two covers must not open either one.
	return [self shelfIndexAtPoint:[self shelfAnchorAtOffset:COShelfOffsetForSlot(slot)]];
}

- (NSImageInterpolation)imageInterpolation
{
	switch (interpolation) {
		case 1: return NSImageInterpolationNone;
		case 2: return NSImageInterpolationLow;
		case 3: return NSImageInterpolationHigh;
		default: return NSImageInterpolationDefault;
	}
}

// Snap the resting frames once. Rounding intermediate widths and origins
// independently makes the center bounce by half a point as a cover grows.
static NSRect COShelfRestingRect(NSPoint anchor, NSSize size, CGFloat bottom)
{
	return NSMakeRect(round(anchor.x - size.width / 2), round(MAX(bottom, anchor.y - size.height / 2)),
		size.width, size.height);
}

// Geometry and hit testing never create a bitmap. Keep the center-sized
// artwork even while the cover is in a side slot.
- (NSRect)shelfRectAtIndex:(int)index image:(NSImage *)image artwork:(COShelfArtwork *)artwork
{
	COFolderPreview *folder = image ? [target folderPreviewAtIndex:index inView:self] : nil;
	if (artwork) {
		COImageLoader *loader = target.readingSequence.loader;
		BOOL book = [loader isCoverAtIndex:index] && ![loader.listedFolders containsObject:loader.pathArray[index]];
		*artwork = (COShelfArtwork){ .book = book, .itemCount = folder.itemCount };
	}
	NSSize size = folder ? folder.size : image.size;
	if (size.width <= 0 || size.height <= 0) return NSZeroRect;
	CGFloat label = COCoverLabelSpace(self.shelfLabelWidth, YES) + 4;
	NSSize bounds = self.shelfCoverBounds;
	CGFloat offset = (index - self.shelfCenter) * (target.readFromLeft ? 1 : -1);
	NSSize center = COShelfFittedSize(size, bounds, 1);
	if (artwork && center.width > 0 && center.height > 0) {
		CGFloat density = MAX(1, self.window.backingScaleFactor);
		if (folder) {
			artwork->bitmap = [folder shelfImageAtSize:center scale:density fallback:image
				readFromLeft:target.readFromLeft interpolation:self.imageInterpolation];
		} else {
			CGFloat limit = COShelfBitmapScale(center, density);
			NSSize pixels = NSMakeSize(ceil(center.width * limit), ceil(center.height * limit));
			artwork->bitmap = [target shelfBitmapForImage:image pixelBounds:pixels interpolation:self.imageInterpolation];
		}
	}
	NSSize side = COShelfFittedSize(size, bounds, 0.685);
	CGFloat bottom = NSMinY(self.bounds) + label;
	if (!self.isShelfMoving) return COShelfRestingRect([self shelfAnchorAtOffset:offset], offset == 0 ? center : side, bottom);

	CGFloat left = floor(offset), right = ceil(offset);
	NSRect a = COShelfRestingRect([self shelfAnchorAtOffset:left], left == 0 ? center : side, bottom);
	NSRect b = COShelfRestingRect([self shelfAnchorAtOffset:right], right == 0 ? center : side, bottom);
	CGFloat x = NSMidX(a) + (NSMidX(b) - NSMidX(a)) * (offset - left);
	if (fabs(offset) >= 1) {
		// Keep the sample grid fixed during translation. Snapping a zooming
		// cover would make its center wobble as its width changes.
		CGFloat density = MAX(1, self.window.backingScaleFactor);
		a.origin.x = round((x - side.width / 2) * density) / density;
		return a;
	}
	// The horizontal path stays fixed when rapid repeats soften the zoom.
	CGFloat weight = shelfEmphasis * MAX(0, 1 - fabs(offset));
	if (artwork && weight > 0) artwork->foldRenderEdge = MIN(center.width, center.height);
	CGFloat w = side.width + (center.width - side.width) * weight;
	CGFloat h = side.height + (center.height - side.height) * weight;
	NSPoint anchor = [self shelfAnchorAtOffset:0];
	CGFloat y0 = NSMinY(COShelfRestingRect(anchor, side, bottom));
	CGFloat y1 = NSMinY(COShelfRestingRect(anchor, center, bottom));
	return NSMakeRect(x - w / 2, y0 + (y1 - y0) * weight, w, h);
}

- (NSRect)shelfRectAtIndex:(int)index
{
	return [self shelfRectAtIndex:index image:[self shelfImageAtIndex:index] artwork:NULL];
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

- (NSString *)emptySearchMessage
{
	COImageLoader *loader = target.readingSequence.loader;
	if (!loader.showsEmptyPlaceholder || !loader.searchResults) return nil;
	return loader.searchResults.hadMatches ? NSLocalizedString(@"No items to display.", @"") :
		NSLocalizedString(@"No matching items.", @"");
}

#pragma mark Accessibility

- (BOOL)isAccessibilityElement
{
	return target.isBookShelf || self.emptySearchMessage || super.isAccessibilityElement;
}

- (NSAccessibilityRole)accessibilityRole
{
	if (self.emptySearchMessage) return NSAccessibilityStaticTextRole;
	return target.isBookShelf ? NSAccessibilityGroupRole : super.accessibilityRole;
}

- (NSString *)accessibilityLabel
{
	if (self.emptySearchMessage) return self.emptySearchMessage;
	if (target.isBookShelf) return [NSString stringWithFormat:NSLocalizedString(@"AX.FolderBrowser", @""),
		COBookDisplayName(target.readingSequence.root)];
	return COPageAccessibilityLabel([target displayedPositionAtIndex:0], [target displayedPositionAtIndex:1])
		?: super.accessibilityLabel;
}

// Buttons follow the actual cover during a slide, including the outgoing
// cover. An unloaded selection has a caption but no clickable bitmap yet.
- (NSRect)visibleShelfRectAtIndex:(int)index
{
	if (!target.isBookShelf) return NSZeroRect;
	int center = target.co_firstImagePageIndex;
	NSRect rect = NSZeroRect;
	if (self.isShelfMoving) {
		CALayer *tile = shelfLayers[@(index)];
		CALayer *shown = tile.presentationLayer ?: tile;
		if (shown.contents && !shown.hidden && shown.opacity > 0) rect = shown.frame;
	} else if (abs(index - center) <= target.shelfColumns / 2) {
		rect = [self shelfRectAtIndex:index];
	}
	if (NSIsEmptyRect(rect) && index == center && (!self.isShelfMoving || showShelfTitle)) rect = self.shelfTitleRect;
	return NSIntersectionRect(rect, self.bounds);
}

- (COReadingPosition *)positionForShelfButton:(COShelfButton *)button
{
	// Reloading the same folder or changing its order creates a new sequence.
	if (!button.sequence || button.sequence != target.readingSequence || shelfButtons[@(button.index)] != button ||
		NSIsEmptyRect([self visibleShelfRectAtIndex:button.index])) return nil;
	return [[target positionAtIndex:button.index] positionForImage:[self shelfImageAtIndex:button.index]];
}

- (BOOL)openShelfButton:(COShelfButton *)button
{
	COReadingPosition *position = [self positionForShelfButton:button];
	return position.openPath && [target.readerActions openReaderPosition:position];
}

- (NSArray *)accessibilityChildren
{
	if (!target.isBookShelf) return super.accessibilityChildren;
	COReadingSequence *sequence = target.readingSequence;
	int center = target.co_firstImagePageIndex;
	int radius = target.shelfColumns / 2;
	int first = (int)floor(self.shelfCenter) - radius, last = (int)ceil(self.shelfCenter) + radius;
	NSMutableDictionary *visible = [NSMutableDictionary dictionary];
	NSMutableArray *children = [NSMutableArray array];
	for (int index = MAX(0, MIN(first, center)); index <= MAX(last, center) && index < sequence.items.count; ++index) {
		if (NSIsEmptyRect([self visibleShelfRectAtIndex:index])) continue;
		COShelfButton *button = shelfButtons[@(index)];
		if (button.sequence != sequence) {
			button = [[[COShelfButton alloc] init] autorelease];
			button.view = self;
			button.sequence = sequence;
			button.index = index;
			button.accessibilityRole = NSAccessibilityButtonRole;
		}
		button.accessibilitySelected = index == center;
		unichar key = 0;
		for (int slot = 0; slot < target.shelfColumns; ++slot) {
			if ([self visibleShelfIndexForSlot:slot] == index) {
				key = [target positionKeyForShelfSlot:slot];
				break;
			}
		}
		button.accessibilityHelp = COPositionKeyHelp(key);
		visible[@(index)] = button;
		[children addObject:button];
	}
	[shelfButtons release];
	shelfButtons = [visible copy];
	return children;
}

- (NSArray *)accessibilityVisibleChildren
{
	return target.isBookShelf ? self.accessibilityChildren : super.accessibilityVisibleChildren;
}

- (NSArray *)accessibilityChildrenInNavigationOrder
{
	return target.isBookShelf ? self.accessibilityChildren : super.accessibilityChildrenInNavigationOrder;
}

- (NSArray *)accessibilitySelectedChildren
{
	if (!target.isBookShelf) return super.accessibilitySelectedChildren;
	for (COShelfButton *button in self.accessibilityChildren)
		if (button.isAccessibilitySelected) return @[button];
	return @[];
}

- (id)accessibilityHitTest:(NSPoint)point
{
	if (!target.isBookShelf) return [super accessibilityHitTest:point];
	for (COShelfButton *button in self.accessibilityChildren)
		if (NSPointInRect(point, button.accessibilityFrame)) return button;
	return self;
}

#pragma mark Shelf drawing

- (void)drawSelectedShelfTitle
{
	// A filename is only a temporary cue while a photo is loading.
	COReadingPosition *position = [target positionAtIndex:target.co_firstImagePageIndex];
	NSString *title = [position.sequence.loader displayNameForItem:position.item];
	NSNumber *count = position.folder ?
		[target folderPreviewAtIndex:target.co_firstImagePageIndex inView:self].itemCount : nil;
	CODrawCaption(title, count, 0, self.shelfTitleRect, MIN(18, MAX(11, self.shelfLabelWidth * 0.044)),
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
		if (index.intValue == shelfMotion.destination && NSPointInRect(tile.position, self.bounds)) return NO;
	}
	return YES;
}

// Keep the key on the item over the slot's anchor. As it moves off the
// anchor, fade it out before the gap, then fade in the next item's key.
- (CGFloat)shelfKeyAlphaForRect:(NSRect)rect offset:(int)offset travel:(CGFloat)travel
{
	NSPoint anchor = [self shelfAnchorAtOffset:offset];
	if (!NSPointInRect(anchor, rect)) return 0;
	CGFloat t = MIN(1, 2 * travel * self.shelfPitch / NSWidth(rect));
	return 1 - t * t * (3 - 2 * t);
}

// Resolving the shortcut table is independent of the animation frame.
- (void)refreshShelfKeys
{
	if (!target.isBookShelf) return;
	for (int slot = 0; slot < COMaxShelfColumns; ++slot)
		shelfKeys[slot] = [target positionKeyForShelfSlot:slot];
}

- (void)layoutShelfLayers
{
	if (!self.layer) return;
	if (!shelfLayers) shelfLayers = [NSMutableDictionary new];
	BOOL moving = self.isShelfMoving;
	if (!moving) {
		[self refreshShelfKeys];
		fRect = sRect = NSZeroRect;
	}
	CGFloat position = self.shelfCenter;
	int radius = target.shelfColumns / 2;
	int first = (int)floor(position) - radius, last = (int)ceil(position) + radius;
	int nearest = (int)round(position);
	CGFloat travel = fabs(position - nearest);
	int direction = target.readFromLeft ? 1 : -1;
	const unichar *keys = shelfKeys;
	CGFloat density = MAX(1, self.window.backingScaleFactor);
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
		COShelfArtwork artwork = {0};
		NSRect rect = image ? [self shelfRectAtIndex:index image:image artwork:&artwork] : NSZeroRect;
		COShelfSlideLayer *tile = shelfLayers[@(index)];
		if (NSIsEmptyRect(rect)) {
			[tile removeFromSuperlayer];
			[shelfLayers removeObjectForKey:@(index)];
			continue;
		}
		if (!moving && index == nearest) fRect = rect;
		if (!tile) {
			tile = [COShelfSlideLayer layer];
			shelfLayers[@(index)] = tile;
		}
		if (tile.superlayer != self.layer) [self.layer addSublayer:tile];
		if (tile.contentsScale != density) {
			tile.contentsScale = density;
			tile.contents = nil;
		}
		CGFloat distance = fabs(index - position);
		tile.opacity = MIN(1, radius + 1 - distance);
		int offset = (index - nearest) * direction;
		int slot = COShelfSlotForOffset(offset);
		int other = COShelfSlotForOffset(offset + (position < nearest ? direction : -direction));
		unichar key = slot < COMaxShelfColumns ? keys[slot] : 0;
		CGFloat keyAlpha = key ? [self shelfKeyAlphaForRect:rect offset:offset travel:travel] : 0;
		// Keep the title still between two keyed slots. At the outside
		// boundary let the space beside the title open or close gradually.
		CGFloat keySpace = (key ? 1 - travel : 0) + (other < COMaxShelfColumns && keys[other] ? travel : 0);
		[tile layoutImage:image artwork:artwork pages:[target coverPageCountAtIndex:index]
			inRect:rect title:[target coverNameAtIndex:index] width:self.shelfLabelWidth key:key keyAlpha:keyAlpha keySpace:keySpace
			ink:ink selected:index == nearest];
	}
	[CATransaction commit];
	if (moving && !shelfLayers.count) {
		[self finishShelfMotion];
		return;
	}
	BOOL showTitle = moving ? [self needsTitleInMovingShelf] : !shelfLayers[@(nearest)];
	if (showTitle != showShelfTitle) {
		showShelfTitle = showTitle;
		[self setNeedsDisplayInRect:self.shelfTitleRect];
	}
}

- (void)drawShelf
{
	if (self.layer) {
		if (!self.isShelfMoving) [self layoutShelfLayers];
		if (showShelfTitle) [self drawSelectedShelfTitle];
		return;
	}
	// An unbacked view has no layer tree to composite the covers.
	fRect = NSZeroRect;
	sRect = NSZeroRect;
	for (int slot = 0; slot < target.shelfColumns; ++slot) {
		int index = [target shelfIndexForSlot:slot];
		NSImage *image = [target shelfCoverAtIndex:index];
		if (!image) {
			if (slot == COShelfCenter) [self drawSelectedShelfTitle];
			continue;
		}
		unichar key = [target positionKeyForDisplayedImageAtIndex:slot];
		COShelfArtwork artwork = {0};
		NSRect rect = [self shelfRectAtIndex:index image:image artwork:&artwork];
		if (slot == COShelfCenter) fRect = rect;
		CODrawShelfCover(image, artwork, [target coverPageCountAtIndex:index], rect,
			[target coverNameAtIndex:index], self.shelfLabelWidth, key, self.coverInk, slot == COShelfCenter);
	}
}

- (void)drawPage:(NSImage *)image atIndex:(int)index inRect:(NSRect)rect
{
	NSString *name = [target coverNameAtIndex:index];
	unichar key = name ? [target positionKeyForDisplayedImageAtIndex:index - target.co_firstImagePageIndex] : 0;
	COFolderPreview *folder = name ? [target folderPreviewAtIndex:index inView:self] : nil;
	CODrawPageOrCover(image, folder, name ? [target coverPageCountAtIndex:index] : 0, rect, name, key,
		name ? self.coverInk : nil, target.readFromLeft, rotateMode);
}

-(void)drawRect:(NSRect)frameRect
{
	NSString *message = self.emptySearchMessage;
	if (message) {
		NSRect bounds = NSInsetRect(self.bounds, 12, 0);
		bounds.origin.y = NSMidY(bounds) - 15;
		bounds.size.height = 30;
		CODrawCaption(message, nil, 0, bounds, 17, self.coverInk, NO);
		return;
	}
    if (_image == nil && !target.isBookShelf) {
        [super drawRect:frameRect];
    } else {
        NSGraphicsContext.currentContext.imageInterpolation = self.imageInterpolation;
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
    
    NSRect fullscreenRect,leftRect;
    ViewerSpreadScreenSplit *screenSplit = [ViewerSpreadScreenSplit assignForContentViewFrame:[[[self window] contentView] frame] rotateMode:rotateMode];
    fullscreenRect = screenSplit.fullscreenRect;
    leftRect = screenSplit.leftRect;

    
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

- (void)closeLoupe
{
	if (!lensWindow) return;
	[lensWindow.parentWindow removeChildWindow:lensWindow];
	[lensWindow close];
	[lensWindow release];
	lensWindow = nil;
}

-(void)setLoupe
{
	if (lensWindow) {
		[self closeLoupe];
		[self resetCursorRects];
	} else {
		lensWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,lensSize,lensSize)
												 styleMask:NSWindowStyleMaskBorderless
												   backing:NSBackingStoreBuffered
													 defer:NO];
		[lensWindow setReleasedWhenClosed:NO];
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
	[target refreshShortcutGuide];
}
- (void)setLoupeRate
{
	float rate = [NSUserDefaults.standardUserDefaults floatForKey:@"LoupeRate"];
	if (lensRate == rate) return;
	lensRate = rate;
	if (lensWindow) [self drawLoupe];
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
