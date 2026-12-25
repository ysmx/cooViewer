//
//  AccessoryView.m
//  cooViewer
//
//  Created by coo on 08/02/12.
//  Copyright 2008 coo. All rights reserved.
//

#import "AccessoryView.h"
#import "cooViewer-Swift.h"
#import "Controller.h"
#import "CustomImageView.h"
#import "NSBezierPath_Adding.h"
#import "NSAttributedString_Adding.h"


@implementation AccessoryView

- (void)setPreferences
{
	if (!didFirst) {
		didFirst = YES;
		
		pageBarBGColor = nil;
		pageBarBorderColor = nil;
		pageBarReadedColor = nil;
		pageBarFontColor = nil;
		pageBarFont = nil; 
		textFontColor = nil;
		textFont = nil;
		textBGColor = nil;
		textBorderColor = nil;
		
		autoHidePageBar = NO;
		autoHidedPageBar = NO;
		autoHidePageString = NO;
		autoHidedPageString = NO;
		pageString = nil;
		infoString = nil;
		
		pageBarRect = NSZeroRect;
		pageStringRect = NSZeroRect;
		infoStringRect = NSZeroRect;
		pageMoverRect = NSZeroRect;
		pageBarStringRect = NSZeroRect;
		
		pageStringPosition = 0;
		
		pageStringAttr = nil;
		//pageBarStringAttr = nil;
		
		accessoryTimer = nil;
	} else {
		[pageBarBGColor release];
		[pageBarBorderColor release];
		[pageBarReadedColor release];
		[pageBarFontColor release];
		[pageBarFont release];
		[textFontColor release];
		[textFont release];
		[textBGColor release];
		[textBorderColor release];
		
		[pageStringAttr release];
		//[pageBarStringAttr release];
	}
	
	
	
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	
	[accessoryTimer invalidate];
	accessoryTimer = nil;
	autoHidePageBar = [defaults boolForKey:@"PageBarAutoHide"];
	autoHidePageString = [defaults boolForKey:@"PageNumAutoHide"];
	pageBarShowThumbnail = (int)[defaults integerForKey:@"PageBarShowThumbnail"];
	pageBarPosition = (int)[defaults integerForKey:@"PageBarPosition"];
	
	
	NSDictionary *dic = [defaults dictionaryForKey:@"PageBarSize"];
	pageBarWidth = [[dic objectForKey:@"width"] intValue];
	pageBarHeight = [[dic objectForKey:@"height"] intValue];
	

	if ([defaults objectForKey:@"PageBarFontColor"]) {
		pageBarFontColor = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarFontColor"]] retain];
	} else {
		pageBarFontColor = [[NSColor whiteColor] retain];
	}
	if ([defaults objectForKey:@"PageBarTextFont"]) {
		pageBarFont = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarTextFont"]] retain];
	} else {
		pageBarFont = [[NSFont userFontOfSize:14] retain];
	}	
	if ([defaults objectForKey:@"PageBarBGColor"]) {
		pageBarBGColor = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarBGColor"]] retain];
	} else {
		pageBarBGColor = [[[NSColor blackColor] colorWithAlphaComponent:0.8] retain];
	}
	if ([defaults objectForKey:@"PageBarBorderColor"]) {
		pageBarBorderColor = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarBorderColor"]] retain];
	} else {
		pageBarBorderColor = [[NSColor whiteColor] retain];
	}
	if ([defaults objectForKey:@"PageBarReadedColor"]) {
		pageBarReadedColor = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarReadedColor"]] retain];
	} else {
		pageBarReadedColor = [[[NSColor whiteColor] colorWithAlphaComponent:0.5] retain];
	}
	

	if ([defaults objectForKey:@"TextFont"]) {
		textFont = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"TextFont"]] retain];
	} else {
		textFont = [[ViewerAccessoryGeometry defaultPageNumberFont] retain];
	}
	if ([defaults objectForKey:@"TextColor"]) {
		textFontColor = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"TextColor"]] retain];
	} else {
		textFontColor = [[NSColor whiteColor] retain];
	}
	if ([defaults objectForKey:@"TextBGColor"]) {
		textBGColor = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"TextBGColor"]] retain];
	} else {
		textBGColor = [[[NSColor blackColor] colorWithAlphaComponent:0.8] retain];
	}
	if ([defaults objectForKey:@"TextBorderColor"]) {
		textBorderColor = [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"TextBorderColor"]] retain];
	} else {
		textBorderColor = [[[NSColor blackColor] colorWithAlphaComponent:0.8] retain];
	}
	
	
	pageStringPosition = (int)[defaults integerForKey:@"PageNumPosition"];
	
	pageMargin = NSZeroPoint;
	if ([defaults dictionaryForKey:@"Margin_Page"]) {
		pageMargin.x=[[[defaults dictionaryForKey:@"Margin_Page"] objectForKey:@"x"] intValue];
		pageMargin.y=[[[defaults dictionaryForKey:@"Margin_Page"] objectForKey:@"y"] intValue];
	} else {
		[defaults setObject:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:0],@"x",[NSNumber numberWithInt:0],@"y",nil] 
					 forKey:@"Margin_Page"];
	}
	pageBarMargin=NSZeroPoint;
	if ([defaults dictionaryForKey:@"Margin_PageBar"]) {
		pageBarMargin.x=[[[defaults dictionaryForKey:@"Margin_PageBar"] objectForKey:@"x"] intValue];
		pageBarMargin.y=[[[defaults dictionaryForKey:@"Margin_PageBar"] objectForKey:@"y"] intValue];
	} else {
		[defaults setObject:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:0],@"x",[NSNumber numberWithInt:0],@"y",nil] 
					 forKey:@"Margin_PageBar"];
	}
	
	if ([textBGColor isEqualTo:[NSColor clearColor]]) {
		NSColor *shadowColor = [textFontColor colorUsingColorSpaceName:NSCalibratedWhiteColorSpace];
		CGFloat white,alpha;
		[shadowColor getWhite:&white alpha:&alpha];
		NSShadow *shadow = [[NSShadow alloc] init];
		[shadow setShadowBlurRadius:white];
		[shadow setShadowColor:textFontColor];
		pageStringAttr = [[NSDictionary dictionaryWithObjectsAndKeys:
			textFontColor,NSForegroundColorAttributeName,
			textFont,NSFontAttributeName,
			shadow,NSShadowAttributeName,
			nil] retain];
		[shadow release];
	} else {
		pageStringAttr = [[NSDictionary dictionaryWithObjectsAndKeys:
			textFontColor,NSForegroundColorAttributeName,
			textFont,NSFontAttributeName,
			nil] retain];
	}
	autoHidedPageBar = autoHidePageBar;
	autoHidedPageString = autoHidePageString;
	[self setPageString:[pageString string]];
	[self display];
}

- (void)restartAutoHideTimer
{
	[accessoryTimer invalidate];
	accessoryTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:NO block:^(NSTimer *timer) {
		if (timer == accessoryTimer) [self hideAccessory];
	}];
}

- (void)mouseMoved:(NSEvent *)theEvent
{
    NSDisableScreenUpdates();
    NSPoint lensOldPoint;
    if ([imageView image] && ![imageView loupeIsVisible]) {
        lensOldPoint = [[self window] mouseLocationOutsideOfEventStream];
		NSRect updateRect = NSZeroRect;
		BOOL shouldDisplayPageBar = NO;
		BOOL shouldDisplayPageString = NO;
		
        if ([controller indicator] && autoHidedPageBar) {
            autoHidedPageBar = NO;
			shouldDisplayPageBar = YES;
        }
    
        if (autoHidedPageString) {
            autoHidedPageString = NO;
			shouldDisplayPageString = YES;
        }
		
		if (shouldDisplayPageBar) {
			updateRect = [self pageBarRect];
		}
		if (shouldDisplayPageString) {
			NSRect rect = [self pageStringRect];
			updateRect = NSIsEmptyRect(updateRect) ? rect : NSUnionRect(updateRect,rect);
			[self setNeedsDisplayInRect:infoStringRect];
		}
		if (!NSIsEmptyRect(updateRect)) {
			[self displayRect:updateRect];
		}
        
        if (autoHidePageBar || autoHidePageString) {
            [self restartAutoHideTimer];
        }
        
		if ([controller indicator]) {
			NSRect tempPageBarRect = NSInsetRect([self pageBarRect],2,2);
			if (NSPointInRect(lensOldPoint, tempPageBarRect)) {
				[self display];
			} else {
				if (!NSIsEmptyRect(pageBarStringRect)) {
					[self display];
				}
			}
		}
    }
    NSEnableScreenUpdates();
}
- (void)drawPageBarBubble
{
	pageBarStringRect = NSZeroRect;
	if (!NSIsEmptyRect(pageBarRect) && ![imageView loupeIsVisible]) {
		NSPoint lensOldPoint = [[self window] mouseLocationOutsideOfEventStream];
		NSRect tempPageBarRect = NSInsetRect(pageBarRect,2,2);
		if (NSPointInRect(lensOldPoint, tempPageBarRect)) {
			[self resetCursorRects];
			NSPoint tempPoint = lensOldPoint;
			NSRect tempRect = tempPageBarRect;
			float temp = tempPoint.x - tempRect.origin.x;
			if (![controller readFromLeft]) {
				temp = tempRect.size.width - temp-1;
			}
			temp = temp/tempRect.size.width;
			
			float fPage = [(Controller *)controller pageCount]*temp;
			int page = (int)fPage;
			
			NSMutableDictionary* attr = [NSMutableDictionary dictionary];
			[attr setObject:pageBarFontColor forKey:NSForegroundColorAttributeName];
			[attr setObject:pageBarFont forKey:NSFontAttributeName];
			
			if ([pageBarBGColor isEqualTo:[NSColor clearColor]]) {
				NSColor *shadowColor = [pageBarFontColor colorUsingColorSpaceName:NSCalibratedWhiteColorSpace];
				CGFloat white,alpha;
				[shadowColor getWhite:&white alpha:&alpha];
				NSShadow *shadow = [[NSShadow alloc] init];
				[shadow setShadowBlurRadius:white];
				[shadow setShadowColor:pageBarFontColor];
				[attr setObject:shadow forKey:NSShadowAttributeName];
				[shadow release];
			}
			NSAttributedString *string = [[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" %i ",page+1] attributes:attr] autorelease];
			NSPoint mouseOrigin = [[[self window] contentView] convertPoint:lensOldPoint fromView:self];
			mouseOrigin.x = (int)mouseOrigin.x;
			mouseOrigin.y = (int)mouseOrigin.y;
			NSPoint pt = mouseOrigin;
			pt.y = tempRect.origin.y;
			
			
			int twidth = 6;
			int theight = 6;
			int tMargin = 10;
				int basemargin=7;
			NSImage *thumbnail = pageBarShowThumbnail ? [controller loadThumbnailImage:page] : nil;
			if (thumbnail.size.width >= 1 && thumbnail.size.height >= 1) {
					if ([ViewerAccessoryGeometry placementIsTop:pageBarPosition]) {
						pt.y+=tempRect.size.height/2;
					} else {
						pt.y-=5+tempRect.size.height/2;
					}
					twidth = 10;
					theight = 10;
				float rad = 10.0;
				
				NSInteger widthValue = [thumbnail size].width;
				NSInteger heightValue = [thumbnail size].height;
				float imageRectWidth = COPageBarPreviewSize.width;
				float imageRectHeight = COPageBarPreviewSize.height;
				float width,height;
				float rate = imageRectWidth/widthValue;
				
				width = widthValue*rate;
				height = heightValue*rate;
				if (height>imageRectHeight) {
					rate = imageRectHeight/heightValue;
					width = widthValue*rate;
					height = heightValue*rate;
				}
				width = (int)width;
				height = (int)height;
					
					NSRect thumbnailRect=NSMakeRect(pt.x,pt.y,width+4+4,height+5+1+1+[string size].height);
					NSRect imageRect = NSZeroRect;
					
					if ([ViewerAccessoryGeometry placementIsTop:pageBarPosition]) {
						thumbnailRect.origin.y -= thumbnailRect.size.height+theight;
					} else {
						thumbnailRect.origin.y += pageBarRect.size.height+theight;
					}
					if ([ViewerAccessoryGeometry placementIsRight:pageBarPosition]) {
						thumbnailRect.origin.x -= thumbnailRect.size.width-tMargin-rad-twidth/2+basemargin;
					} else if ([ViewerAccessoryGeometry placementIsCenter:pageBarPosition]) {
						thumbnailRect.origin.x -= thumbnailRect.size.width/2;
					} else {
						thumbnailRect.origin.x -= tMargin+rad+twidth/2-basemargin;
					}
					if ([string size].width > thumbnailRect.size.width) thumbnailRect.size.width=(int)[string size].width;
					if (thumbnailRect.origin.x < 5) thumbnailRect.origin.x = 5;
				if (thumbnailRect.origin.x+thumbnailRect.size.width+5 > [self frame].size.width) {
					float x = [self frame].size.width - (thumbnailRect.size.width+5);
					thumbnailRect.origin.x = x;
				}
				pt.x=thumbnailRect.origin.x+2;
				pt.y=thumbnailRect.origin.y+thumbnailRect.size.height-2-[string size].height;
				imageRect = thumbnailRect;
				imageRect.origin.x += 5;
				imageRect.origin.y += 5;
				imageRect.size.width = width;
				imageRect.size.height = height;
				
				
				NSBezierPath *bezier;				
				NSPoint tl,tt,tr;
				float arrowCenterX = mouseOrigin.x;
				float minArrowX = thumbnailRect.origin.x+rad+tMargin+twidth/2;
				float maxArrowX = thumbnailRect.origin.x+thumbnailRect.size.width-rad-tMargin-twidth/2;
				if (arrowCenterX < minArrowX) arrowCenterX = minArrowX;
				if (arrowCenterX > maxArrowX) arrowCenterX = maxArrowX;
				if ([ViewerAccessoryGeometry placementIsTop:pageBarPosition]) {
					bezier = [NSBezierPath bezierPathWithRectWithArc:thumbnailRect rad:rad open:1];		
					tt = NSMakePoint(mouseOrigin.x,thumbnailRect.origin.y+thumbnailRect.size.height+theight);	
					if ([ViewerAccessoryGeometry placementIsRight:pageBarPosition]) {
						tr = NSMakePoint(thumbnailRect.origin.x+thumbnailRect.size.width-rad-tMargin,tt.y-theight);
						tl = NSMakePoint(tr.x-twidth,tr.y);
					} else if ([ViewerAccessoryGeometry placementIsCenter:pageBarPosition]) {
						tl = NSMakePoint(arrowCenterX-twidth/2,tt.y-theight);
						tr = NSMakePoint(arrowCenterX+twidth/2,tl.y);
					} else {
						tl = NSMakePoint(thumbnailRect.origin.x+rad+tMargin,tt.y-theight);
						tr = NSMakePoint(tl.x+twidth,tl.y);
					}
					[bezier appendBezierPathWithPoints:&tr count:1];
					[bezier appendBezierPathWithPoints:&tt count:1];
					[bezier appendBezierPathWithPoints:&tl count:1];
				} else {
					bezier = [NSBezierPath bezierPathWithRectWithArc:thumbnailRect rad:rad open:3];	
					tt = NSMakePoint(mouseOrigin.x,thumbnailRect.origin.y-theight);
					if ([ViewerAccessoryGeometry placementIsRight:pageBarPosition]) {
						tr = NSMakePoint(thumbnailRect.origin.x+thumbnailRect.size.width-rad-tMargin,tt.y+theight);
						tl = NSMakePoint(tr.x-twidth,tr.y);
					} else if ([ViewerAccessoryGeometry placementIsCenter:pageBarPosition]) {
						tl = NSMakePoint(arrowCenterX-twidth/2,tt.y+theight);
						tr = NSMakePoint(arrowCenterX+twidth/2,tl.y);
					} else {
						tl = NSMakePoint(thumbnailRect.origin.x+rad+tMargin,tt.y+theight);
						tr = NSMakePoint(tl.x+twidth,tl.y);
					}
					[bezier appendBezierPathWithPoints:&tl count:1];
					[bezier appendBezierPathWithPoints:&tt count:1];
					[bezier appendBezierPathWithPoints:&tr count:1];
				}				
				[bezier closePath];
				pageBarStringRect = NSInsetRect([ViewerAccessoryGeometry intRect:[bezier bounds]],-3,-3);
				
                if (![pageBarBGColor isEqualTo:[NSColor clearColor]]) {
					[pageBarBGColor set];
					[bezier fill];
				}
				if (![pageBarBorderColor isEqualTo:[NSColor clearColor]]) {
					[pageBarBorderColor set];
					[bezier stroke];
				}
				[thumbnail drawInRect:imageRect
							 fromRect:NSMakeRect(0,0,widthValue,heightValue)
							operation:NSCompositingOperationSourceOver fraction:1.0];
				[string drawAtPoint:pt];
			} else {
				if ([ViewerAccessoryGeometry placementIsTop:pageBarPosition]) {
					pt.y+=tempRect.size.height/2;
				} else {
					pt.y-=tempRect.size.height/2;
				}
				int stringSize = [string size].width;
				if (stringSize < twidth+tMargin*2) tMargin = (stringSize-twidth)/2;
				if ([ViewerAccessoryGeometry placementIsTop:pageBarPosition]) {
					pt.y -= [string size].height+theight;
				} else {
					pt.y += pageBarRect.size.height+1;
				}
				if ([ViewerAccessoryGeometry placementIsRight:pageBarPosition]) {
					pt.x -= basemargin;
					pt.x += tMargin+twidth/2;
					pt.x -= stringSize;
				} else if ([ViewerAccessoryGeometry placementIsCenter:pageBarPosition]) {
					pt.x -= stringSize/2;
				} else {
					pt.x += basemargin;
					pt.x -= tMargin+twidth/2;
				}
				if (pt.x < 5) pt.x = 5;
				if (pt.x + stringSize + 5> [self frame].size.width) {
					float x = [self frame].size.width - (stringSize+5);
					pt.x = x;
				}
				
				NSBezierPath *bezier;
				NSRect temp = NSMakeRect(pt.x,pt.y,[string size].width,[string size].height);
				NSPoint tl,tt,tr;
				float arrowCenterX = mouseOrigin.x;
				float minArrowX = pt.x+tMargin+twidth/2;
				float maxArrowX = pt.x+stringSize-tMargin-twidth/2;
				if (arrowCenterX < minArrowX) arrowCenterX = minArrowX;
				if (arrowCenterX > maxArrowX) arrowCenterX = maxArrowX;
				if (![ViewerAccessoryGeometry placementIsTop:pageBarPosition]) {
					bezier = [NSBezierPath bezierPathWithRectWithArc:temp rad:0 open:3];
					tt = NSMakePoint(mouseOrigin.x,pt.y-theight);
					if ([ViewerAccessoryGeometry placementIsRight:pageBarPosition]) {
						tr = NSMakePoint(pt.x+stringSize-tMargin,tt.y+theight);
						tl = NSMakePoint(tr.x-twidth,tr.y);
					} else if ([ViewerAccessoryGeometry placementIsCenter:pageBarPosition]) {
						tl = NSMakePoint(arrowCenterX-twidth/2,tt.y+theight);
						tr = NSMakePoint(arrowCenterX+twidth/2,tl.y);
					} else {
						tl = NSMakePoint(pt.x+tMargin,tt.y+theight);
						tr = NSMakePoint(tl.x+twidth,tl.y);
					}
					[bezier appendBezierPathWithPoints:&tl count:1];
					[bezier appendBezierPathWithPoints:&tt count:1];
					[bezier appendBezierPathWithPoints:&tr count:1];
				} else {					
					bezier = [NSBezierPath bezierPathWithRectWithArc:temp rad:0 open:1];
					tt = NSMakePoint(mouseOrigin.x,pt.y+[string size].height+theight);
					if ([ViewerAccessoryGeometry placementIsRight:pageBarPosition]) {
						tr = NSMakePoint(pt.x+stringSize-tMargin,tt.y-theight);
						tl = NSMakePoint(tr.x-twidth,tr.y);
					} else if ([ViewerAccessoryGeometry placementIsCenter:pageBarPosition]) {
						tl = NSMakePoint(arrowCenterX-twidth/2,tt.y-theight);
						tr = NSMakePoint(arrowCenterX+twidth/2,tl.y);
					} else {
						tl = NSMakePoint(pt.x+tMargin,tt.y-theight);
						tr = NSMakePoint(tl.x+twidth,tl.y);
					}
					[bezier appendBezierPathWithPoints:&tr count:1];
					[bezier appendBezierPathWithPoints:&tt count:1];
					[bezier appendBezierPathWithPoints:&tl count:1];
				}
				
				[bezier closePath];
				pageBarStringRect = NSInsetRect([ViewerAccessoryGeometry intRect:[bezier bounds]],-5,-5);
				
                if (![pageBarBGColor isEqualTo:[NSColor clearColor]]) {
					[pageBarBGColor set];
					[bezier fill];
				}
				if (![pageBarBorderColor isEqualTo:[NSColor clearColor]]) {
					[pageBarBorderColor set];
					[bezier stroke];
				}
                [string drawAtPoint:pt];
			}
		} else {
			[self resetCursorRects];
		}
	}
	if (NSIsEmptyRect(pageBarStringRect) || !pageBarShowThumbnail) [controller cancelBarPreview];
}

-(void)drawAccessory
{
	if (!NSIsEmptyRect(pageBarStringRect)) {
		[self setNeedsDisplayInRect:pageBarStringRect];
		pageBarStringRect = NSZeroRect;
	}
	if (!autoHidedPageBar) [self setNeedsDisplayInRect:[self pageBarRect]];
	if (!autoHidedPageString) [self setNeedsDisplayInRect:[self pageStringRect]];
	/*
	if (!slideshow) {
		[infoString release];
		infoString = nil;
		[self setNeedsDisplayInRect:infoStringRect];
	}*/
}

-(void)drawRect:(NSRect)frameRect
{
	// Keep the painted bounds until the next draw so we can erase the old layout.
	BOOL hasImage = [imageView image] != nil || [controller isBookShelf];
	pageBarRect = hasImage && !autoHidedPageBar ? [self pageBarRect] : NSZeroRect;
	if (!NSIsEmptyRect(pageBarRect)) {
		NSRect innerRect = NSInsetRect(pageBarRect, 1, 1);
		NSBezierPath *base = [ViewerAccessoryGeometry pageCapsule:innerRect];
		if (![pageBarBGColor isEqualTo:[NSColor clearColor]]) {
			[pageBarBGColor set];
			[base fill];
		}
		if (![pageBarReadedColor isEqualTo:[NSColor clearColor]]) {
			NSRect slice, remainder;
			CGFloat now = pageBarRect.size.width * [controller nowPar];
			NSDivideRect(innerRect, &slice, &remainder, now, [controller readFromLeft] ? NSMinXEdge : NSMaxXEdge);
			[NSGraphicsContext saveGraphicsState];
			[base addClip];
			[pageBarReadedColor set];
			NSRectFillUsingOperation(slice, NSCompositingOperationSourceOver);
			[NSGraphicsContext restoreGraphicsState];
		}
		if (![pageBarBorderColor isEqualTo:[NSColor clearColor]]) {
			[pageBarBorderColor set];
			[base stroke];
		}
	}
	
	if (pageMover && tempPageNum>=0) {
		pageMoverRect = [self pageMoverRect];
		pageMoverRect = NSInsetRect(pageMoverRect,4,4);
		float rad = 10.0;
		NSBezierPath *bezier = [NSBezierPath bezierPathWithRectWithArc:pageMoverRect rad:rad open:0];
		[bezier closePath];
		if (![pageBarBGColor isEqualTo:[NSColor clearColor]]) {
			[pageBarBGColor set];
			[bezier fill];
		}
		if (![pageBarBorderColor isEqualTo:[NSColor clearColor]]) {
			[pageBarBorderColor set];
			[bezier stroke];
		}
		pageMoverRect = NSInsetRect([bezier bounds],-4,-4);
		if (tempPageNum != 0) {
			NSMutableDictionary* attr = [NSMutableDictionary dictionary];
			[attr setObject:pageBarFontColor forKey:NSForegroundColorAttributeName];
			[attr setObject:[NSFont fontWithName:[pageBarFont fontName] size:[pageBarFont pointSize]+10] forKey:NSFontAttributeName];
			
			NSAttributedString *string = [[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%i",tempPageNum] attributes:attr] autorelease];
			
			NSRect tempRect = pageMoverRect;
			NSPoint pt;
			pt = NSMakePoint((tempRect.size.width-[string size].width)/2+tempRect.origin.x,tempRect.origin.y+(tempRect.size.height-[string size].height)/2);
			[string drawAtPoint:pt];
		}
	} else if (!pageMover) {
		pageMoverRect = NSZeroRect;
	}
	
	pageStringRect = hasImage && pageString && !autoHidedPageString ? [self pageStringRect] : NSZeroRect;
	if (!NSIsEmptyRect(pageStringRect)) {
		[ViewerAccessoryGeometry drawPageString:pageString atPoint:pageStringRect.origin background:textBGColor border:textBorderColor];
	}
	infoStringRect = hasImage && infoString ? [self infoStringRect] : NSZeroRect;
	if (!NSIsEmptyRect(infoStringRect)) {
		[infoString drawAtPoint:infoStringRect.origin bg:textBGColor border:textBorderColor];
	}

	[self drawPageBarBubble];
}

#pragma mark infoString
- (void)resetTransientAccessories
{
	[controller cancelBarPreview];
	[self hideAccessory];
	[self setZeroInfoString];
}

-(void)setZeroInfoString
{
	hierarchyNotice = NO;
	[infoStringTimer invalidate];
	infoStringTimer = nil;
	NSRect oldRect=NSUnionRect(infoStringRect,pageStringRect);
	[infoString release];
	infoString = nil;
	[self displayRect:NSUnionRect(NSUnionRect([self infoStringRect],[self pageStringRect]),oldRect)];
}

-(void)setSlideshow:(BOOL)b
{
	slideshow = b;
	if (slideshow == NO) {
		[self setInfoString:@"stop slideshow"];
		[self displayRect:NSUnionRect([self infoStringRect],[self pageStringRect])];
		/*
		NSRect temp = NSUnionRect(infoStringRect,[self pageStringRect]);
		[infoString release];
		infoString = nil;
		infoStringRect = NSZeroRect;
		[self displayRect:temp];
		 */
	} else {
		[self setInfoString:@"start slideshow"];
		[self displayRect:NSUnionRect([self infoStringRect],[self pageStringRect])];
	}
}

-(void)setInfoString:(NSString*)string
{
	[self setNotice:string hierarchy:NO];
}

- (void)showHierarchy:(NSArray<NSString *> *)names
{
	if (pageMover || slideshow || (infoString && !hierarchyNotice)) return;
	NSString *label = [ViewerAccessoryGeometry hierarchyNoticeWithNames:names
		attributes:pageStringAttr ?: @{} width:NSWidth(self.bounds)];
	if (label) [self setNotice:label hierarchy:YES];
}

- (void)setNotice:(NSString *)string hierarchy:(BOOL)hierarchy
{
	if (!string) {
		return;
	}
	if (!string.length) {
		[self setZeroInfoString];
		return;
	}
	NSRect oldRect = NSUnionRect(infoStringRect, pageStringRect);
	NSAttributedString *notice = [[NSAttributedString alloc] initWithString:string attributes:pageStringAttr];
	[infoString release];
	infoString = notice;
	hierarchyNotice = hierarchy;
	[infoStringTimer invalidate];
	infoStringTimer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:NO block:^(NSTimer *timer) {
		if (timer == infoStringTimer) [self setZeroInfoString];
	}];

	if (NSIsEmptyRect(oldRect)) {
		[self displayRect:NSUnionRect([self infoStringRect],[self pageStringRect])];
	} else {
		[self displayRect:NSUnionRect(NSUnionRect([self infoStringRect],[self pageStringRect]),oldRect)];
	}
}

-(NSRect)infoStringRect
{
	if (!infoString) return NSZeroRect;
	if (hierarchyNotice && (pageMover || imageView.isLoupeVisible || self.showsBarPreview)) return NSZeroRect;

	NSRect contentFrame = [self frame];
	NSRect rect = NSMakeRect(0,0,[infoString sizeWithBG].width,[infoString sizeWithBG].height);
	rect.size.width = (int)rect.size.width + 1;
	rect.size.height = (int)rect.size.height + 1;

	// Use the same slot as the bar, even when it is temporarily hidden.
	NSRect barRect = [self pageBarLayoutRectForContentFrame:contentFrame avoidPageString:YES];
	CGFloat gap = 4;

	if ([ViewerAccessoryGeometry placementIsRight:pageBarPosition]) {
		rect.origin.x = NSMaxX(barRect)-rect.size.width;
	} else if ([ViewerAccessoryGeometry placementIsCenter:pageBarPosition]) {
		rect.origin.x = NSMidX(barRect)-rect.size.width/2;
	} else {
		rect.origin.x = NSMinX(barRect);
	}

	if ([ViewerAccessoryGeometry placementIsTop:pageBarPosition]) {
		rect.origin.y = NSMinY(barRect)-rect.size.height-gap;
	} else {
		rect.origin.y = NSMaxY(barRect)+gap;
	}

	if (rect.origin.x < 2) rect.origin.x = 2;
	if (NSMaxX(rect) > contentFrame.size.width-2) rect.origin.x = contentFrame.size.width-rect.size.width-2;
	if (rect.origin.y < 2) rect.origin.y = 2;
	if (NSMaxY(rect) > contentFrame.size.height-2) rect.origin.y = contentFrame.size.height-rect.size.height-2;

	rect = [ViewerAccessoryGeometry intRect:rect];
	if (hierarchyNotice && (!NSContainsRect(self.bounds, rect) || NSIntersectsRect(rect, [self pageBarRect]) ||
		(pageString && NSIntersectsRect(rect, self.pageStringRect)))) return NSZeroRect;
	return rect;
}

#pragma mark accessory
-(void)hideAccessory
{
	[accessoryTimer invalidate];
	accessoryTimer = nil;
	
	if (autoHidePageBar) {
		autoHidedPageBar = YES;
		[self invalidatePageBar];
	}
	if (autoHidePageString) {
		autoHidedPageString = YES;
		[self setNeedsDisplayInRect:pageStringRect];
	}
}

#pragma mark pageString
- (void)setPageString:(NSString *)string
{
	[self setPageString:string reveal:NO];
}

- (void)setPageString:(NSString *)string reveal:(BOOL)reveal
{
	if (!string && !pageString) return;
	NSAttributedString *updated = string ? [[NSAttributedString alloc] initWithString:string attributes:pageStringAttr] : nil;
	[pageString release];
	pageString = updated;
	if (reveal && pageString && autoHidePageString) {
		autoHidedPageString = NO;
		[self restartAutoHideTimer];
	}

	[self setNeedsDisplayInRect:pageStringRect];
	if (!autoHidedPageString && pageString) {
		[self setNeedsDisplayInRect:[self pageStringRect]];
	}

	// Changing the number can move both the bar and a live notice.
	if (!autoHidedPageBar && [controller indicator] && !NSEqualRects(pageBarRect, [self pageBarRect])) {
		[self invalidatePageBar];
	}
	if (infoString) {
		[self setNeedsDisplayInRect:infoStringRect];
		[self setNeedsDisplayInRect:[self infoStringRect]];
	}
}

-(NSString*)pageString
{
	return [pageString string];
}
-(NSRect)pageStringRect
{
	NSRect contentFrame = [self frame];
	return [self pageStringLayoutRectForContentFrame:contentFrame];
}

-(NSRect)pageStringLayoutRectForContentFrame:(NSRect)contentFrame
{
	return [ViewerAccessoryGeometry pageStringLayoutRectWithContentFrame:contentFrame string:pageString margin:pageMargin position:pageStringPosition];
}

#pragma mark pageBar
- (void)invalidatePageBar
{
	[self setNeedsDisplayInRect:NSIntegralRect(pageBarRect)];
	[self setNeedsDisplayInRect:pageBarStringRect];
	if (!autoHidedPageBar && [controller indicator]) {
		[self setNeedsDisplayInRect:NSIntegralRect([self pageBarRect])];
		if ([self isMouseInPageBar]) [self setNeedsDisplay:YES];
	}
}

- (void)pageBarVisibilityDidChange
{
	if ([controller indicator] && autoHidePageBar) {
		autoHidedPageBar = NO;
		[self restartAutoHideTimer];
	}
	[self invalidatePageBar];
}

-(NSRect)pageBarRect
{
	if ([controller indicator]) {		
		NSRect contentFrame = [self frame];
		return [self pageBarLayoutRectForContentFrame:contentFrame avoidPageString:YES];
	}
	return NSZeroRect;
}

-(NSRect)pageBarLayoutRectForContentFrame:(NSRect)contentFrame avoidPageString:(BOOL)avoidPageString
{
	NSRect rect = [ViewerAccessoryGeometry pageBarLayoutRectWithContentFrame:contentFrame margin:pageBarMargin widthValue:pageBarWidth heightValue:pageBarHeight position:pageBarPosition];
	// Auto-hide preserves the number's slot so the bar and notices stay put.
	if (avoidPageString && pageString) {
		NSRect stringRect = [ViewerAccessoryGeometry pageStringLayoutRectWithContentFrame:contentFrame string:pageString margin:pageMargin position:pageStringPosition];
		BOOL samePosition = pageStringPosition == pageBarPosition;
		if (!NSIsEmptyRect(stringRect) && (samePosition || NSIntersectsRect(rect, stringRect))) {
			NSRect outer = [ViewerAccessoryGeometry pageStringOuterRect:pageString at:stringRect.origin border:textBorderColor];
			int placement = pageBarPosition;
			if (!samePosition) {
				placement = [ViewerAccessoryGeometry placementIsTop:pageBarPosition]
					? [ViewerAccessoryGeometry placementTopLeft] : [ViewerAccessoryGeometry placementBottomLeft];
			}
			rect = [ViewerAccessoryGeometry alignedPageBar:rect with:outer border:pageBarBorderColor position:placement];
		}
	}
	return rect;
}

-(NSRect)pageMoverRect
{
	if (pageMover == YES) {
		NSRect contentFrame = [self frame];
        NSDictionary* attr = [NSDictionary dictionaryWithObjectsAndKeys:pageBarFontColor,NSForegroundColorAttributeName,
			[NSFont fontWithName:[pageBarFont fontName] size:[pageBarFont pointSize]+10],NSFontAttributeName,nil];
		NSAttributedString *string = [[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%i",tempPageNum] attributes:attr] autorelease];
		
		
		NSRect rect = NSMakeRect(0,0,[string size].width+50,[string size].height+20);
		float width = rect.size.width;
		float height = rect.size.height;
		
		rect = NSMakeRect((int)(((contentFrame.size.width-width)/2)+contentFrame.origin.x),
						  (int)(((contentFrame.size.height-height)/2)+contentFrame.origin.y),
						  (int)width,(int)height);
		
		return rect;
	}
	return NSZeroRect;
	
}

- (void)updatePageEntry:(int)value active:(BOOL)active
{
	if (pageMover != active) [controller refreshShortcutGuide];
	if (active && hierarchyNotice) [self setZeroInfoString];
	NSRect previous = pageMoverRect;
	pageMover = active;
	tempPageNum = value;
	pageMoverRect = [self pageMoverRect];
	[self setNeedsDisplayInRect:NSUnionRect(previous, pageMoverRect)];
}

- (void)beginPageEntry { [self updatePageEntry:0 active:YES]; }
- (void)appendPageDigit:(int)digit
{
	if (pageMover && digit >= 0 && digit <= 9 && tempPageNum <= 99999)
		[self updatePageEntry:tempPageNum * 10 + digit active:YES];
}
- (void)deletePageDigit
{
	if (pageMover) [self updatePageEntry:tempPageNum / 10 active:YES];
}
- (void)cancelPageEntry
{
	if (pageMover) [self updatePageEntry:0 active:NO];
}
-(BOOL)pageMover
{
	return pageMover;
}
-(int)tempPageNum
{
	return tempPageNum;
}
#pragma mark -
- (void)resetCursorRects
{
	[imageView resetCursorRects];
	/*
	[pageBarCursor release];
	pageBarCursor = nil;
	if (NSPointInRect([[self window] mouseLocationOutsideOfEventStream], [self pageBarRect])) {
		NSImage *cursorImage = [[[NSImage alloc] initWithContentsOfFile:
			[[NSBundle mainBundle] pathForResource:@"cross" ofType:@"tiff"]] autorelease];
		pageBarCursor = [[NSCursor alloc] initWithImage:cursorImage
											  hotSpot:NSMakePoint(7,8)];
		[pageBarCursor set];
		//[imageView addCursorRect:[imageView bounds] cursor:pageBarCursor];
	} else {
		[[NSCursor arrowCursor] set];
		//[super resetCursorRects];
	}*/
}
- (BOOL)isMouseInPageBar
{
	return NSPointInRect([[self window] mouseLocationOutsideOfEventStream], [self pageBarRect]);
}

- (BOOL)showsBarPreview
{
	return !autoHidedPageBar && [self isMouseInPageBar];
}
@end
