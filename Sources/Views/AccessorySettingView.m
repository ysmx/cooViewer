//
//  AccessorySettingView.m
//  cooViewer
//
//  Created by coo on 08/02/15.
//  Copyright 2008 coo. All rights reserved.
//

#import "AccessorySettingView.h"
#import "cooViewer-Swift.h"
#import "NSBezierPath_Adding.h"
#import "NSAttributedString_Adding.h"
#import "Controller.h"

@interface AccessorySettingView ()
-(int)placementForPoint:(NSPoint)point;
@end

@implementation AccessorySettingView
-(void)setPreferences
{
	[super setPreferences];
	autoHidePageBar = NO;
	autoHidedPageBar = NO;
	autoHidePageString = NO;
	autoHidedPageString = NO;
}
-(void)setPageBarBGColor:(NSColor*)color
{
	if (pageBarBGColor == color) return;
	[pageBarBGColor release];
	pageBarBGColor = [color retain];
}
-(void)setPageBarBorderColor:(NSColor*)color
{
	if (pageBarBorderColor == color) return;
	[pageBarBorderColor release];
	pageBarBorderColor = [color retain];
}
-(void)setPageBarReadedColor:(NSColor*)color
{
	if (pageBarReadedColor == color) return;
	[pageBarReadedColor release];
	pageBarReadedColor = [color retain];
}

-(void)setTextFontColor:(NSColor*)color
{
	if (textFontColor == color) return;
	[textFontColor release];
	textFontColor = [color retain];
}
-(void)setTextBGColor:(NSColor*)color
{
	if (textBGColor == color) return;
	[textBGColor release];
	textBGColor = [color retain];
}
-(void)setTextBorderColor:(NSColor*)color
{
	if (textBorderColor == color) return;
	[textBorderColor release];
	textBorderColor = [color retain];
}
-(void)setTextFont:(NSFont*)font
{
	if (textFont == font) return;
	[textFont release];
	textFont = [font retain];
}


- (NSRect)widthHandleRect
{
	NSRect bar = self.pageBarRect;
	CGFloat x = [ViewerAccessoryGeometry placementIsRight:pageBarPosition] ? NSMinX(bar) : NSMaxX(bar) - 12;
	return NSMakeRect(x, NSMidY(bar) - 8, 12, 16);
}

- (void)resetCursorRects
{
	[super resetCursorRects];
	[self addCursorRect:self.widthHandleRect cursor:NSCursor.resizeLeftRightCursor];
}

- (void)updatePlacementGuide
{
	NSString *format = [ViewerAccessoryGeometry placementIsRight:pageBarPosition]
		? NSLocalizedString(@"Click to place, drag the left edge to resize the bar (%d pt)", @"")
		: NSLocalizedString(@"Click to place, drag the right edge to resize the bar (%d pt)", @"");
	self.window.title = [NSString localizedStringWithFormat:format, (int)pageBarWidth];
	[self.window invalidateCursorRectsForView:self];
}

-(void)drawRect:(NSRect)frameRect
{	
	if (positionSettingMode>=0) {
		NSColor *backgroundColor = [[self window] backgroundColor];
		if (!backgroundColor) backgroundColor = [NSColor blackColor];
		[backgroundColor set];
		NSRectFill([self bounds]);

		// Show the six click targets behind the full-size preview.
		NSRect area = self.visibleRect;
		NSBezierPath *grid = [NSBezierPath bezierPath];
		for (int column = 1; column < 3; column++) {
			CGFloat x = NSMinX(area) + NSWidth(area) * column / 3;
			[grid moveToPoint:NSMakePoint(x, NSMinY(area))];
			[grid lineToPoint:NSMakePoint(x, NSMaxY(area))];
		}
		[grid moveToPoint:NSMakePoint(NSMinX(area), NSMidY(area))];
		[grid lineToPoint:NSMakePoint(NSMaxX(area), NSMidY(area))];
		[[NSColor.grayColor colorWithAlphaComponent:0.55] setStroke];
		[grid setLineDash:(CGFloat[]){4, 4} count:2 phase:0];
		[grid stroke];
		
		pageBarRect = [self pageBarRect];
		[ViewerAccessoryGeometry drawPageBarInRect:pageBarRect background:pageBarBGColor border:pageBarBorderColor
										readColor:pageBarReadedColor progress:0.3 fromLeft:[controller readFromLeft]];
		NSRect handle = [self widthHandleRect];
		NSRect grip = NSMakeRect(round(NSMidX(handle)) - 1, NSMidY(handle) - 5, 2, 10);
		NSBezierPath *mark = [NSBezierPath bezierPathWithRoundedRect:grip xRadius:1 yRadius:1];
		[[NSColor.blackColor colorWithAlphaComponent:0.65] setStroke];
		mark.lineWidth = 2;
		[mark stroke];
		[NSColor.whiteColor setFill];
		[mark fill];

		NSBezierPath *path = [NSBezierPath bezierPath];
			switch (pageBarPosition) {
				case 0:
					[path moveToPoint:NSMakePoint(0,pageBarRect.origin.y+pageBarRect.size.height)];
					[path lineToPoint:NSMakePoint(pageBarRect.origin.x,pageBarRect.origin.y+pageBarRect.size.height)];
					[path moveToPoint:NSMakePoint(pageBarRect.origin.x,[self visibleRect].size.height)];
					[path lineToPoint:NSMakePoint(pageBarRect.origin.x,pageBarRect.origin.y+pageBarRect.size.height)];
					break;
				case 4:
					[path moveToPoint:NSMakePoint(NSMidX(pageBarRect),pageBarRect.origin.y+pageBarRect.size.height)];
					[path lineToPoint:NSMakePoint(NSMidX(pageBarRect),[self visibleRect].size.height)];
					break;
				case 1:
					[path moveToPoint:NSMakePoint([self visibleRect].size.width,pageBarRect.origin.y+pageBarRect.size.height)];
					[path lineToPoint:NSMakePoint(pageBarRect.origin.x+pageBarRect.size.width,pageBarRect.origin.y+pageBarRect.size.height)];
					[path moveToPoint:NSMakePoint(pageBarRect.origin.x+pageBarRect.size.width,[self visibleRect].size.height)];
					[path lineToPoint:NSMakePoint(pageBarRect.origin.x+pageBarRect.size.width,pageBarRect.origin.y+pageBarRect.size.height)];
				break;
				case 2:
					[path moveToPoint:NSMakePoint(0,pageBarRect.origin.y)];
					[path lineToPoint:NSMakePoint(pageBarRect.origin.x,pageBarRect.origin.y)];
					[path moveToPoint:NSMakePoint(pageBarRect.origin.x,0)];
					[path lineToPoint:NSMakePoint(pageBarRect.origin.x,pageBarRect.origin.y)];
					break;
				case 5:
					[path moveToPoint:NSMakePoint(NSMidX(pageBarRect),0)];
					[path lineToPoint:NSMakePoint(NSMidX(pageBarRect),pageBarRect.origin.y)];
					break;
				case 3:
					[path moveToPoint:NSMakePoint([self visibleRect].size.width,pageBarRect.origin.y)];
					[path lineToPoint:NSMakePoint(pageBarRect.origin.x+pageBarRect.size.width,pageBarRect.origin.y)];
					[path moveToPoint:NSMakePoint(pageBarRect.origin.x+pageBarRect.size.width,0)];
					[path lineToPoint:NSMakePoint(pageBarRect.origin.x+pageBarRect.size.width,pageBarRect.origin.y)];
				break;
			default:
				break;
		}
		[[[NSColor grayColor] colorWithAlphaComponent:0.8] set];
		CGFloat array[2];
		array[0] = 3.0;
		array[1] = 5.0;
		[path setLineDash:array count:2 phase:0.0];
		[path stroke];
		
		
		pageStringRect = [self pageStringRect];
		[ViewerAccessoryGeometry drawPageString:pageString atPoint:pageStringRect.origin background:textBGColor border:textBorderColor];
		path = [NSBezierPath bezierPath];
			switch (pageStringPosition) {
				case 0:
					[path moveToPoint:NSMakePoint(0,pageStringRect.origin.y+pageStringRect.size.height)];
					[path lineToPoint:NSMakePoint(pageStringRect.origin.x,pageStringRect.origin.y+pageStringRect.size.height)];
					[path moveToPoint:NSMakePoint(pageStringRect.origin.x,[self visibleRect].size.height)];
					[path lineToPoint:NSMakePoint(pageStringRect.origin.x,pageStringRect.origin.y+pageStringRect.size.height)];
					break;
				case 4:
					[path moveToPoint:NSMakePoint(NSMidX(pageStringRect),pageStringRect.origin.y+pageStringRect.size.height)];
					[path lineToPoint:NSMakePoint(NSMidX(pageStringRect),[self visibleRect].size.height)];
					break;
				case 1:
					[path moveToPoint:NSMakePoint([self visibleRect].size.width,pageStringRect.origin.y+pageStringRect.size.height)];
					[path lineToPoint:NSMakePoint(pageStringRect.origin.x+pageStringRect.size.width,pageStringRect.origin.y+pageStringRect.size.height)];
					[path moveToPoint:NSMakePoint(pageStringRect.origin.x+pageStringRect.size.width,[self visibleRect].size.height)];
					[path lineToPoint:NSMakePoint(pageStringRect.origin.x+pageStringRect.size.width,pageStringRect.origin.y+pageStringRect.size.height)];
				break;
				case 2:
					[path moveToPoint:NSMakePoint(0,pageStringRect.origin.y)];
					[path lineToPoint:NSMakePoint(pageStringRect.origin.x,pageStringRect.origin.y)];
					[path moveToPoint:NSMakePoint(pageStringRect.origin.x,0)];
					[path lineToPoint:NSMakePoint(pageStringRect.origin.x,pageStringRect.origin.y)];
					break;
				case 5:
					[path moveToPoint:NSMakePoint(NSMidX(pageStringRect),0)];
					[path lineToPoint:NSMakePoint(NSMidX(pageStringRect),pageStringRect.origin.y)];
					break;
				case 3:
					[path moveToPoint:NSMakePoint([self visibleRect].size.width,pageStringRect.origin.y)];
					[path lineToPoint:NSMakePoint(pageStringRect.origin.x+pageStringRect.size.width,pageStringRect.origin.y)];
					[path moveToPoint:NSMakePoint(pageStringRect.origin.x+pageStringRect.size.width,0)];
					[path lineToPoint:NSMakePoint(pageStringRect.origin.x+pageStringRect.size.width,pageStringRect.origin.y)];
				break;
			default:
				break;
		}
		[[[NSColor grayColor] colorWithAlphaComponent:0.8] set];
		[path setLineDash:array count:2 phase:0.0];
		[path stroke];
		
		
		return;
	}
	[super drawRect:frameRect];
}

-(NSRect)pageBarRect
{	
	NSRect contentFrame = [self frame];
	return [self pageBarLayoutRectForContentFrame:contentFrame avoidPageString:YES];
}

-(NSRect)pageStringRect
{
	NSRect contentFrame = [self frame];
	return [self pageStringLayoutRectForContentFrame:contentFrame];
}

-(void)resetPlacementToDefaults
{
	pageBarWidth = 200;
	pageBarHeight = 15;
	[self setAccessoryPlacement:[ViewerAccessoryGeometry placementTopLeft]];
	[self display];
}

-(void)setPositionSettingMode:(BOOL)b
{
	if (b) {
		positionSettingMode = 1;
		if (pageStringPosition < [ViewerAccessoryGeometry placementTopLeft] || pageStringPosition > [ViewerAccessoryGeometry placementBottomCenter]) {
			pageStringPosition = [ViewerAccessoryGeometry placementTopLeft];
		}
		[self setAccessoryPlacement:pageStringPosition];
		[self updatePlacementGuide];
	} else {
		positionSettingMode = 0;
	}
	[self updatePageStringAttributes];
}

-(BOOL)positionSettingMode
{
	if (positionSettingMode>0) {
		return YES;
	}
	return NO;
}


#pragma mark PositionSetting
-(int)placementForPoint:(NSPoint)point
{
	NSRect rect = [self visibleRect];
	CGFloat leftThird = NSMinX(rect)+NSWidth(rect)/3;
	CGFloat rightThird = NSMinX(rect)+NSWidth(rect)*2/3;
	BOOL top = (point.y >= NSMidY(rect));
	
	if (point.x < leftThird) {
		return top ? [ViewerAccessoryGeometry placementTopLeft] : [ViewerAccessoryGeometry placementBottomLeft];
	}
	if (point.x >= rightThird) {
		return top ? [ViewerAccessoryGeometry placementTopRight] : [ViewerAccessoryGeometry placementBottomRight];
	}
	return top ? [ViewerAccessoryGeometry placementTopCenter] : [ViewerAccessoryGeometry placementBottomCenter];
}

-(void)setAccessoryPlacement:(int)placement
{
	pageStringPosition = placement;
	pageBarPosition = placement;
	pageMargin = NSZeroPoint;
	pageBarMargin = NSZeroPoint;
	pageStringRect = [self pageStringRect];
	pageBarRect = [self pageBarRect];
}

-(void)mouseDown:(NSEvent*)event
{
	mouseOldPoint = [self convertPoint:[event locationInWindow] fromView:nil];
	if (NSPointInRect(mouseOldPoint, self.widthHandleRect)) {
		positionSettingMode = 3;
	} else {
		positionSettingMode = 2;
		[self setAccessoryPlacement:[self placementForPoint:mouseOldPoint]];
		[self updatePlacementGuide];
		[self display];
	}
	
	//NSLog(@"mouseDown %i",positionSettingMode);
}
-(void)mouseDragged:(NSEvent *)theEvent
{
	NSPoint newMousePoint = [self convertPoint:[theEvent locationInWindow] fromView:nil];
	if (!NSPointInRect(newMousePoint,[self visibleRect])) return;
	float xMoved = newMousePoint.x-mouseOldPoint.x;
	switch (positionSettingMode) {
		case 3:
			if ([ViewerAccessoryGeometry placementIsRight:pageBarPosition]) xMoved = -xMoved;
			if ([ViewerAccessoryGeometry placementIsCenter:pageBarPosition]) xMoved *= 2;
			pageBarWidth = MAX(pageBarHeight, pageBarWidth + xMoved);
			break;
		default:
			[self setAccessoryPlacement:[self placementForPoint:newMousePoint]];
			break;
	}
	pageStringRect = [self pageStringRect];
	pageBarRect = [self pageBarRect];
	[self updatePlacementGuide];
	[self display];
	
	mouseOldPoint = newMousePoint;
	//NSLog(@"mouseDragged %i",positionSettingMode);
}
-(void)mouseUp:(NSEvent *)theEvent
{
	positionSettingMode = 0;
	//NSLog(@"mouseUp %i",positionSettingMode);
}


#pragma mark return
-(int)pageBarPosition
{
	return pageBarPosition;
}
-(int)pageNumPosition
{
	return pageStringPosition;
}
-(NSDictionary*)pageMargin
{
	NSDictionary *dic = [NSDictionary dictionaryWithObjectsAndKeys:
		[NSNumber numberWithInt:pageMargin.x],@"x",
		[NSNumber numberWithInt:pageMargin.y],@"y",nil];
	return dic;
}
-(NSDictionary*)pageBarMargin
{
	NSDictionary *dic = [NSDictionary dictionaryWithObjectsAndKeys:
		[NSNumber numberWithInt:pageBarMargin.x],@"x",
		[NSNumber numberWithInt:pageBarMargin.y],@"y",nil];
	return dic;
}
-(NSDictionary*)pageBarSize
{
	NSDictionary *dic = [NSDictionary dictionaryWithObjectsAndKeys:
		[NSNumber numberWithInt:pageBarWidth],@"width",
		[NSNumber numberWithInt:pageBarHeight],@"height",nil];
	return dic;
}
@end
