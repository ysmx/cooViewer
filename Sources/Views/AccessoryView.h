//
//  AccessoryView.h
//  cooViewer
//
//  Created by coo on 08/02/12.
//  Copyright 2008 coo. All rights reserved.
//

#import <Cocoa/Cocoa.h>
#import "Controller.h"
#import "CustomImageView.h"

@interface AccessoryView : NSView
{	
	NSTimer *infoStringTimer;
	NSTimer *accessoryTimer;
	NSDictionary*pageStringAttr;
	
	NSCursor *pageBarCursor;
	
	NSRect pageMoverRect;
	NSRect pageStringRect;
	NSRect infoStringRect;
	BOOL slideshow;
	
	
	BOOL drawAccessory;
	BOOL didFirst;
	
	IBOutlet Controller *controller;
	IBOutlet CustomImageView *imageView;
	
	
	NSPoint pageMargin;
	NSPoint pageBarMargin;
	BOOL pageMover;
	
	NSPoint mouseOldPoint;
	NSRect pageBarStringRect;
	BOOL pageBarShowThumbnail;
	NSRect pageBarRect;	
	float pageBarWidth;
	float pageBarHeight;
	int pageBarPosition;
	
	NSFont *pageBarFont; 
	NSColor *pageBarFontColor;	
	NSColor *pageBarBGColor;
	NSColor *pageBarBorderColor;
	NSColor *pageBarReadedColor;

	
	NSFont *textFont;
	NSColor *textFontColor;
	NSColor *textBGColor;
	NSColor *textBorderColor;
	
	BOOL autoHidePageBar;
	BOOL autoHidedPageBar;
	BOOL autoHidePageString;
	BOOL autoHidedPageString;
	NSAttributedString *pageString;
	NSAttributedString *infoString;
	BOOL hierarchyNotice;
	
	int tempPageNum;
	int pageStringPosition;
}
-(void)setPreferences;

-(void)drawAccessory;

-(void)mouseMoved:(NSEvent*)theEvent;
-(void)setSlideshow:(BOOL)b;
-(void)setInfoString:(NSString*)string;
- (void)showHierarchy:(NSArray<NSString *> *)names;
-(NSRect)infoStringRect;

- (void)resetTransientAccessories;
-(void)hideAccessory;

- (void)setPageString:(NSString *)string;
- (void)setPageString:(NSString *)string reveal:(BOOL)reveal;
-(NSString*)pageString;
-(NSRect)pageStringRect;
-(NSRect)pageStringLayoutRectForContentFrame:(NSRect)contentFrame;

-(void)drawPageBarBubble;
- (void)pageBarVisibilityDidChange;
-(NSRect)pageBarRect;
-(NSRect)pageBarLayoutRectForContentFrame:(NSRect)contentFrame avoidPageString:(BOOL)avoidPageString;
-(NSRect)pageMoverRect;
- (void)beginPageEntry;
- (void)appendPageDigit:(int)digit;
- (void)deletePageDigit;
- (void)cancelPageEntry;
-(BOOL)pageMover;
-(int)tempPageNum;

-(BOOL)isMouseInPageBar;
@property (nonatomic, readonly) BOOL showsBarPreview;



@end
