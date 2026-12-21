#import "ThumbnailController.h"
#import "Controller.h"
#import "ThumbnailMatrix.h"
#import "cooViewer-Swift.h"


@implementation ThumbnailController

- (void)awakeFromNib
{
	bookmarkMode = [[NSUserDefaults standardUserDefaults] boolForKey:@"ThumbnailOnlyBookmark"];	
	if (bookmarkMode) [onlyBookmarkButton setState:NSControlStateValueOn];
	
	mangaMode = [[NSUserDefaults standardUserDefaults] boolForKey:@"ThumbnailComicMode"];
	if (mangaMode) [comicModeButton setState:NSControlStateValueOn];
	
	
	fillState = COGridIdle;
	keyArray = nil;
	cellCount = 0;
	sortMode = 0;
	now = 0;
	maxCacheCount = 0;
	thumImageArray = [[NSMutableArray allocWithZone:NULL] init];
	
	[panel setBackgroundColor:[NSColor clearColor]];
	[panel setOpaque:NO];
	[panel setTarget:self];
		
	
    id	prototype;
	prototype = [matrix cellAtRow:0 column:0];
	
	[prototype setHighlightsBy:NSNoCellMask];
	[prototype setImagePosition:NSImageOnly];
	[prototype setFocusRingType:NSFocusRingTypeNone];
	
    [matrix setPrototype:prototype];
	[matrix setIntercellSpacing:NSMakeSize(3,3)];
	
	NSRect sortFrame = [sortPopUpButton frame];
	NSButton *button = [[[NSButton alloc] initWithFrame:NSMakeRect(sortFrame.origin.x, sortFrame.origin.y, 80, sortFrame.size.height)] autorelease];
	[button setButtonType:NSButtonTypeSwitch];
	[button setControlSize:NSControlSizeSmall];
	[button setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
	NSDictionary *titleAttrs = @{NSFontAttributeName: [button font], NSForegroundColorAttributeName: [NSColor whiteColor]};
	[button setAttributedTitle:[[[NSAttributedString alloc] initWithString:NSLocalizedString(@"Descending", @"") attributes:titleAttrs] autorelease]];
	[button setTarget:self];
	[button setAction:@selector(sortDescending:)];
	[button setAutoresizingMask:NSViewMinXMargin | NSViewMinYMargin];
	[button sizeToFit];
	NSRect buttonFrame = [button frame];
	buttonFrame.origin.x = NSMaxX(sortFrame) - buttonFrame.size.width;
	buttonFrame.origin.y = sortFrame.origin.y;
	buttonFrame.size.height = sortFrame.size.height;
	[button setFrame:buttonFrame];
	sortFrame.size.width = buttonFrame.origin.x - sortFrame.origin.x - 4;
	[sortPopUpButton setFrame:sortFrame];
	[[sortPopUpButton superview] addSubview:button];
	sortDescendingButton = button;
	
	
	NSSize max = [nameTextField frame].size;
	max = NSMakeSize([[NSScreen mainScreen] frame].size.width-497-33,max.height);
	[nameTextField setMaxSize:max];
	

}

- (void)cancelGridFill
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	fillState = COGridIdle;
	pendingMove = COGridStay;
}

- (void)finishGridFill
{
	COGridMove move = pendingMove;
	fillState = COGridIdle;
	pendingMove = COGridStay;
	if (move == COGridForward) [self next:nil];
	else if (move == COGridBackward) [self mangaModePrev];
}

-(void)setImageLoader:(COImageLoader*)loader
{
	[sortPopUpButton setEnabled:YES];
	sortMode = 0;
	//mangaMode = NO;
	[sortPopUpButton selectItemAtIndex:0];
	[sortDescendingButton setState:NSControlStateValueOff];
	if (loader != imageLoader) {
		[self cancelGridFill];
		cellCount = 0;
		[thumImageArray removeAllObjects];
	}
	pathArray = [loader pathArray];
	imageLoader = loader;
	now = 0;
}

-(void)setmaxCacheCount:(int)size
{
	if (maxCacheCount != size && size>=0) {
		maxCacheCount = size;
		while ([thumImageArray count] > maxCacheCount) [thumImageArray removeObjectAtIndex:0];
	}
}
#pragma mark -




-(id)loadImage:(int)index
{
	return [self loadImage:index originalSize:NULL];
}

- (NSImage *)loadImage:(int)index originalSize:(NSSize *)originalSize
{
	if (originalSize) *originalSize = NSZeroSize;
	if (index < 0 || index >= pathArray.count) return nil;
	NSString *path = pathArray[index];
	NSSize cellSize = matrix.cellSize;
	if (cellSize.width <= 0 || cellSize.height <= 0) return nil;
	// lockFocus renders at the highest scale of the connected displays.
	CGFloat scale = 1;
	for (NSScreen *screen in NSScreen.screens) scale = MAX(scale, screen.backingScaleFactor);
	NSSize pixels = NSMakeSize(cellSize.width * scale, cellSize.height * scale);
	for (NSUInteger i = 0; i < thumImageArray.count; i++) {
		NSDictionary *entry = thumImageArray[i];
		if (![entry[@"path"] isEqualToString:path] || !NSEqualSizes([entry[@"cellSize"] sizeValue], cellSize)
			|| [entry[@"scale"] doubleValue] != scale) continue;
		[thumImageArray addObject:entry];
		[thumImageArray removeObjectAtIndex:i];
		if (originalSize) *originalSize = [entry[@"originalSize"] sizeValue];
		return entry[@"image"];
	}
	NSImage *image = [controller loadImage:index thumbnailPixelSize:pixels];
	NSSize sourceSize = image.size;
	if (originalSize) *originalSize = sourceSize;
	int widthValue = sourceSize.width;
	int heightValue = sourceSize.height;
	if (widthValue <= 0 || heightValue <= 0) return nil;
	float rate = MAX(widthValue / cellSize.width, heightValue / cellSize.height);
	float newWidth = widthValue / rate;
	float newHeight = heightValue / rate;
	NSImage *newImage = [[[NSImage alloc] initWithSize:NSMakeSize(newWidth, newHeight)] autorelease];
	[newImage lockFocus];
	// Already displayed or cached PNGs can be drawn without reading the file again.
	BOOL png = [path.pathExtension caseInsensitiveCompare:@"png"] == NSOrderedSame;
	[[NSGraphicsContext currentContext] setImageInterpolation:png ? NSImageInterpolationHigh : NSImageInterpolationLow];
	[image drawInRect:NSMakeRect(0, 0, (int)newWidth, (int)newHeight)
			 fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
	[newImage unlockFocus];
	if (maxCacheCount > 0) {
		// Page numbers can change on sort. Pairing is recomputed from the original dimensions.
		[thumImageArray addObject:@{@"image": newImage, @"path": path, @"scale": @(scale),
			@"cellSize": [NSValue valueWithSize:cellSize], @"originalSize": [NSValue valueWithSize:sourceSize]}];
		if (thumImageArray.count > maxCacheCount) [thumImageArray removeObjectAtIndex:0];
	}
	return newImage;
}

// -back and -!back used to be two ~90-line mirror-image blocks (same rate/
// size math, only the left/right draw order and index offsets swapped).
// Unified here, parameterized by back - the index/boundary/left-right
// decisions are pure functions of (index, back, readMode, count), so
// they're pulled out to ViewerThumbnailMangaLayout (Swift) where they're
// unit tested against all four (back, readMode) combinations the original
// branches covered.
//
// Note: the original back branch's "not small enough to pair" fallback
// (the final `else` below) leaked image2 - only the !back branch released
// it. Fixed here since unifying the two forced a single, explicit answer.
-(id)loadMangaImage:(int)index back:(BOOL)back
{
	NSImage *image,*image2;
	int otherIndex = [ViewerThumbnailMangaLayout pairIndexWithIndex:index back:back];
	int otherSmallCheckPage = [ViewerThumbnailMangaLayout smallCheckPageWithIndex:index back:back];
	BOOL atBoundary = [ViewerThumbnailMangaLayout isAtBoundaryWithIndex:index back:back count:(int)[pathArray count]];

	NSSize firstSize, otherSize;
	image = [[self loadImage:index originalSize:&firstSize] retain];
	if (atBoundary || [controller readMode] > 1 || ![controller isSmallImageOfSize:firstSize page:index+1]) {
		return [image autorelease];
	} else {
		image2 = [[self loadImage:otherIndex originalSize:&otherSize] retain];
		if ([controller isSmallImageOfSize:otherSize page:otherSmallCheckPage]) {
			int widthValue1 = [image size].width;
			int heightValue1 = [image size].height;
			int widthValue2 = [image2 size].width;
			int heightValue2 = [image2 size].height;
			float screenWidthValue = [matrix cellSize].width;
			float screenHeightValue = [matrix cellSize].height;
			screenWidthValue /= 2;
			float rate1 = screenWidthValue/widthValue1;
			float sRate1 = screenHeightValue/heightValue1;

			float rate2 = screenWidthValue/widthValue2;
			float sRate2 = screenHeightValue/heightValue2;

			if (rate1 > sRate1) {
				rate1 = sRate1;
			}
			if (rate2 > sRate2) {
				rate2 = sRate2;
			}

			widthValue1 = widthValue1*rate1;
			heightValue1 = heightValue1*rate1;

			widthValue2 = widthValue2*rate2;
			heightValue2 = heightValue2*rate2;

			if (widthValue1+widthValue2 < [matrix cellSize].width){
				if (heightValue1 != screenHeightValue) {
					rate1 = screenHeightValue/[image size].height;
					widthValue1 = [image size].width*rate1;
					heightValue1 = [image size].height*rate1;
				}
				if (heightValue2 != screenHeightValue) {
					rate2 = screenHeightValue/[image2 size].height;
					widthValue2 = [image2 size].width*rate2;
					heightValue2 = [image2 size].height*rate2;
				}
				if (widthValue1+widthValue2 > [matrix cellSize].width){
					float rates = [matrix cellSize].width/(widthValue1+widthValue2);

					widthValue1 = widthValue1*rates;
					heightValue1 = heightValue1*rates;
					widthValue2 = widthValue2*rates;
					heightValue2 = heightValue2*rates;
				}
			}
			int height;
			if (heightValue1 > heightValue2) {
				height = heightValue1;
			} else {
				height = heightValue2;
			}
			int center1 = (height-heightValue1)/2;
			int center2 = (height-heightValue2)/2;

			NSImage *newImage = [[[NSImage alloc] initWithSize:NSMakeSize(widthValue1+widthValue2,height)] autorelease];
			[ newImage lockFocus ];
			[[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationLow];
			BOOL imageOnLeft = [ViewerThumbnailMangaLayout imageOnLeftWithReadMode:[controller readMode] back:back];
			if (imageOnLeft) {
				[image drawInRect:NSMakeRect(0,(int)center1,(int)widthValue1,(int)heightValue1)
						 fromRect:NSMakeRect(0, 0, [image size].width, [image size].height)
						operation:NSCompositingOperationSourceOver fraction:1.0];
				[image2 drawInRect:NSMakeRect((int)widthValue1,(int)center2,(int)widthValue2,(int)heightValue2)
						  fromRect:NSMakeRect(0, 0, [image2 size].width, [image2 size].height)
						 operation:NSCompositingOperationSourceOver fraction:1.0];
			} else {
				[image2 drawInRect:NSMakeRect(0,(int)center2,(int)widthValue2,(int)heightValue2)
						  fromRect:NSMakeRect(0, 0, [image2 size].width, [image2 size].height)
						 operation:NSCompositingOperationSourceOver fraction:1.0];
				[image drawInRect:NSMakeRect((int)widthValue2,(int)center1,(int)widthValue1,(int)heightValue1)
						  fromRect:NSMakeRect(0, 0, [image size].width, [image size].height)
						 operation:NSCompositingOperationSourceOver fraction:1.0];
			}
			[ newImage unlockFocus ];
			[image release];
			[image2 release];

			if (back) {
				now--;
			} else {
				now++;
			}
			return newImage;
		} else {
			[image2 release];
			return [image autorelease];
		}
	}
}




#pragma mark -
-(void)showBookmarkThumbnail
{
	[self setThumbnailControlsVisible:NO];
	[self clearCell];
	nowBookmarkPage = 1;
	[panel makeKeyAndOrderFront:self];
	
	[nameTextField setStringValue:[[imageLoader displayPath] lastPathComponent]];
	[nameTextField setMenu:[controller openSameFolderMenuItem]];
	[nameTextField sizeToFit];
	
	[self setBookmarkImageCells:NO];
}

-(void)setBookmarkImageCells:(BOOL)back
{
	[self cancelGridFill];
	fillState = COGridBookmarks;
	[self performSelector:@selector(setBookmarkImageCellsMethod:) withObject:[NSNumber numberWithBool:back] afterDelay:0.001];
}

-(void)setBookmarkImageCellsMethod:(NSNumber*)backValue
{
	cellCount = 0;
	NSArray *cells = [matrix cells];
	NSEnumerator *enu = [cells objectEnumerator];
	id object;
	while (object = [enu nextObject]) {
		[object setImage:nil];
		[object setAlternateTitle:@""];
		[object setRepresentedObject:nil];
	}
	[matrix resetBookMarkIcon];
	if (![panel isVisible]) { [self cancelGridFill]; return; }
	
	int all = (int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
	// Keep the page number and name together throughout this asynchronous fill.
	NSArray *bookmarks = [controller availableBookmarks];
	if (!bookmarks.count || all <= 0) {
		nowBookmarkPage = 1;
		[stateTextField setStringValue:@"no bookmark"];
		[self setThumbnailControlsVisible:YES];
		[self finishGridFill];
		return;
	}
	int maxPage = 1 + ((int)bookmarks.count - 1) / all;
	if (nowBookmarkPage > maxPage) nowBookmarkPage = 1;
	if (nowBookmarkPage < 1) nowBookmarkPage = maxPage;
	[stateTextField setStringValue:[NSString stringWithFormat:@"%i/%i",nowBookmarkPage,maxPage]];
	
	int rowCount = 0;
	int colCount = 0;
	
	if (![controller readFromLeft]) {
		colCount = (int)[(NSMatrix*)matrix numberOfColumns]-1;
	}
	
	NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
		[NSNumber numberWithInt:colCount],@"colCount",
		[NSNumber numberWithInt:rowCount],@"rowCount",
		bookmarks, @"bookmarks",
		nil];
	[self setBookmarkImageCellWithInfo:info];	
}

-(void)setBookmarkImageCellWithInfo:(id)infoDic
{

	if (fillState != COGridBookmarks) return;
	
	int colCount = [[infoDic objectForKey:@"colCount"] intValue];
	int rowCount = [[infoDic objectForKey:@"rowCount"] intValue];
	int all = (int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
	int start = all * (nowBookmarkPage - 1);
	NSArray *bookmarks = infoDic[@"bookmarks"];
	NSDictionary *bookmark = bookmarks[start + cellCount];
	now = [bookmark[@"page"] intValue] - 1;
	[self setImageToCellAtRow:rowCount column:colCount back:NO bookmark:bookmark];

	// Same mirror-pair collapse as setImageCellWithInfo: - the
	// readFromLeft-dependent column walk lives in ViewerThumbnailGridStep.
	cellCount++;
	ViewerThumbnailGridStep *step = [ViewerThumbnailGridStep stepAfterColumn:colCount
																		 row:rowCount
																	 columns:(int)[(NSMatrix*)matrix numberOfColumns]
																		rows:(int)[matrix numberOfRows]
																		back:NO
																readFromLeft:[controller readFromLeft]];
	if ([step done]) {
		[self finishGridFill];
		return;
	}
	colCount = [step column];
	rowCount = [step row];
	if (cellCount < all && bookmarks.count > start + cellCount) {
		NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:colCount],@"colCount",
			[NSNumber numberWithInt:rowCount],@"rowCount",
			bookmarks, @"bookmarks",
			nil];
		[self performSelector:@selector(setBookmarkImageCellWithInfo:) withObject:info afterDelay:0.001];
		return;
	} else {
		[self finishGridFill];
		return;
	}
}


#pragma mark -
-(void)showThumbnail:(int)nowPage
{
	[self cancelGridFill];
	cellCount = 0;
	[self setThumbnailControlsVisible:NO];
	if ([controller sortMode] == 0) {
		sortMode = 0;
		[sortPopUpButton selectItemAtIndex:0];
	} else if ([controller sortMode] == 2) {
		sortMode = 1;
		[sortPopUpButton selectItemAtIndex:1];
	} else if ([controller sortMode] == 3) {
		sortMode = 2;
		[sortPopUpButton selectItemAtIndex:2];
	} else {
		sortMode = 0;
		[sortPopUpButton selectItemAtIndex:0];
	}
	[sortDescendingButton setState:[controller sortDescending] ? NSControlStateValueOn : NSControlStateValueOff];
	
	 if (bookmarkMode) {
		 [self showBookmarkThumbnail];
		 return;
	 }
	[self clearCell];
	if (mangaMode) {
		now = nowPage-1;
	} else {
		int all = (int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
		int temp = 0;
		int i;
		for (i = 0; i < [pathArray count]; i++) {
			temp = all*i;
			if (nowPage <= temp) {
				now = temp-all;
				break;
			}
		}
	}
	
	
	[panel makeKeyAndOrderFront:self];
	
	[nameTextField setStringValue:[[imageLoader displayPath] lastPathComponent]];	
	//[nameTextField setStringValue:[imageLoader itemPathAtIndex:0]]; //ながーい
	[nameTextField setMenu:[controller openSameFolderMenuItem]];
	[nameTextField sizeToFit];
	
	[self setImageCells:NO];
}


-(void)setImageCells:(BOOL)back
{
	[self cancelGridFill];
	fillState = COGridPages;
	[self performSelector:@selector(setImageCellsMethod:) withObject:[NSNumber numberWithBool:back] afterDelay:0.001];
}

-(void)setImageCellsMethod:(NSNumber*)backValue
{
	if (now < 0) now = 0;
	BOOL back = [backValue boolValue];
	cellCount = 0;
	NSArray *cells = [matrix cells];
	NSEnumerator *enu = [cells objectEnumerator];
	id object;
	while (object = [enu nextObject]) {
		[object setImage:nil];
		[object setAlternateTitle:@""];
		[object setRepresentedObject:nil];
	}
	[matrix resetBookMarkIcon];
	if (![panel isVisible]) { [self cancelGridFill]; return; }
	
    int rowCount = 0;
	int colCount = 0;
	
	int all = (int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
	int last = now+all;
	if (last > [pathArray count]) {
		last = (int)[pathArray count];
	}

	if (mangaMode) {
		if (!back) {
			[stateTextField setStringValue:[NSString stringWithFormat:@"%i-",now+1]];
			//[stateTextField display];
			if (![controller readFromLeft]) {
				colCount = (int)[(NSMatrix*)matrix numberOfColumns]-1;
			}
			NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:all],@"all",
				[NSNumber numberWithInt:last],@"last",
				[NSNumber numberWithInt:colCount],@"colCount",
				[NSNumber numberWithInt:rowCount],@"rowCount",
				[NSNumber numberWithBool:back],@"back",
				nil];
			[self setImageCellWithInfo:info];
		} else {
			[stateTextField setStringValue:[NSString stringWithFormat:@"-%i/%i",now,(int)[pathArray count]]];
			//[stateTextField display];
			int oldNow = now;
			if (![controller readFromLeft]) {
				rowCount = (int)[matrix numberOfRows]-1;
			} else {
				rowCount = (int)[matrix numberOfRows]-1;
				colCount = (int)[(NSMatrix*)matrix numberOfColumns]-1;
			}
			NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:all],@"all",
				[NSNumber numberWithInt:last],@"last",
				[NSNumber numberWithInt:colCount],@"colCount",
				[NSNumber numberWithInt:rowCount],@"rowCount",
				[NSNumber numberWithInt:oldNow],@"oldNow",
				[NSNumber numberWithBool:back],@"back",
				nil];
			[self setImageCellWithInfo:info];
		}
	} else {
		if (![controller readFromLeft]) {
			colCount = (int)[(NSMatrix*)matrix numberOfColumns]-1;
		}
		[stateTextField setStringValue:[NSString stringWithFormat:@"%i-%i/%i",now+1,last,(int)[pathArray count]]];
		//[stateTextField display];
		NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:all],@"all",
			[NSNumber numberWithInt:last],@"last",
			[NSNumber numberWithInt:colCount],@"colCount",
			[NSNumber numberWithInt:rowCount],@"rowCount",
			[NSNumber numberWithBool:back],@"back",
			nil];
		[self setImageCellWithInfo:info];
	}
}

-(void)setImageCellWithInfo:(id)infoDic
{
	if (fillState != COGridPages) return;
	int all = [[infoDic objectForKey:@"all"] intValue];
	int last = [[infoDic objectForKey:@"last"] intValue];
	int colCount = [[infoDic objectForKey:@"colCount"] intValue];
	int rowCount = [[infoDic objectForKey:@"rowCount"] intValue];
	BOOL back = [[infoDic objectForKey:@"back"] boolValue];
	// The forward and backward halves each used to be two mirror-image
	// blocks (readFromLeft deciding the column direction and wrap
	// column). The walk itself is now ViewerThumbnailGridStep, which the
	// four original branches parameterize by (back, readFromLeft); what
	// remains here per half is the now bookkeeping, the state-text
	// format, and the reschedule payload.
	if (!back) {
		[self setImageToCellAtRow:rowCount column:colCount back:NO];
		now++;
		cellCount++;
		if (now == [pathArray count]) {
			if (mangaMode) [stateTextField setStringValue:[NSString stringWithFormat:@"%@%i/%i",[stateTextField stringValue],now,(int)[pathArray count]]];
			[self finishGridFill];
			return;
		}
		ViewerThumbnailGridStep *step = [ViewerThumbnailGridStep stepAfterColumn:colCount
																			 row:rowCount
																		 columns:(int)[(NSMatrix*)matrix numberOfColumns]
																			rows:(int)[matrix numberOfRows]
																			back:NO
																	readFromLeft:[controller readFromLeft]];
		if ([step done]) {
			if (mangaMode) [stateTextField setStringValue:[NSString stringWithFormat:@"%@%i/%i",[stateTextField stringValue],now,(int)[pathArray count]]];
			[self finishGridFill];
			return;
		}
		colCount = [step column];
		rowCount = [step row];
		if (cellCount < all) {
			NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:all],@"all",
				[NSNumber numberWithInt:last],@"last",
				[NSNumber numberWithInt:colCount],@"colCount",
				[NSNumber numberWithInt:rowCount],@"rowCount",
				[NSNumber numberWithBool:back],@"back",
				nil];
			[self performSelector:@selector(setImageCellWithInfo:) withObject:info afterDelay:0.001];
			return;
		}
	} else if (mangaMode && back) {
		int oldNow = [[infoDic objectForKey:@"oldNow"] intValue];
		now--;
		[self setImageToCellAtRow:rowCount column:colCount back:YES];
		cellCount++;
		if (now == 0) {
			[stateTextField setStringValue:[NSString stringWithFormat:@"%i%@",now+1,[stateTextField stringValue]]];
			now = oldNow;
			[self finishGridFill];
			return;
		}
		ViewerThumbnailGridStep *step = [ViewerThumbnailGridStep stepAfterColumn:colCount
																			 row:rowCount
																		 columns:(int)[(NSMatrix*)matrix numberOfColumns]
																			rows:(int)[matrix numberOfRows]
																			back:YES
																	readFromLeft:[controller readFromLeft]];
		if ([step done]) {
			[stateTextField setStringValue:[NSString stringWithFormat:@"%i%@",now+1,[stateTextField stringValue]]];
			now = oldNow;
			[self finishGridFill];
			return;
		}
		colCount = [step column];
		rowCount = [step row];
		if (cellCount < all) {
			NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:all],@"all",
				[NSNumber numberWithInt:last],@"last",
				[NSNumber numberWithInt:colCount],@"colCount",
				[NSNumber numberWithInt:rowCount],@"rowCount",
				[NSNumber numberWithInt:oldNow],@"oldNow",
				[NSNumber numberWithBool:back],@"back",
				nil];
			[self performSelector:@selector(setImageCellWithInfo:) withObject:info afterDelay:0.001];
			return;
		}
	}
	if (back) now = [[infoDic objectForKey:@"oldNow"] intValue];
	[self finishGridFill];
}

#pragma mark -
-(void)setImageToCellAtRow:(int)row column:(int)col back:(BOOL)back
{
	[self setImageToCellAtRow:row column:col back:back bookmark:nil];
}

- (void)setImageToCellAtRow:(int)row column:(int)col back:(BOOL)back bookmark:(NSDictionary *)bookmark
{
	if (![panel isVisible]) return;
	[matrix displayIfNeeded];
	
	int nowI = now;
	NSImage *image;
	NSString *string;
	
	if (mangaMode) {
		image = [[self loadMangaImage:nowI back:back] retain];
		if (nowI == now) {
			string = [NSString stringWithFormat:@"%@",
				[[imageLoader itemNameAtIndex:nowI] lastPathComponent]
				];
		} else {
			
			int leftI,rightI;
			if (back) {
				if ([controller readFromLeft]) {
					leftI = nowI-1;
					rightI = nowI;
				} else {
					leftI = nowI;
					rightI = nowI-1;
				}
			} else {
				if ([controller readFromLeft]) {
					leftI = nowI;
					rightI = nowI+1;
				} else {
					leftI = nowI+1;
					rightI = nowI;
				}
			}
			string = [NSString stringWithFormat:@"%@ | %@",
				[[imageLoader itemNameAtIndex:leftI] lastPathComponent],
				[[imageLoader itemNameAtIndex:rightI] lastPathComponent]
				];
		}
	} else {
		image = [[self loadImage:nowI] retain];
		string = [NSString stringWithFormat:@"%@",
			[[imageLoader itemNameAtIndex:nowI] lastPathComponent]
			];
	}
	if (bookmark) {
		string = [NSString stringWithFormat:@"%@\n%@", bookmark[@"name"], string];
		[matrix setBookmarkIconAtRow:row column:col left:[controller readFromLeft]];
	} else {
		NSString *bmName1 = nil;
		NSString *bmName2 = nil;
		id object;
		NSEnumerator *enu = [[controller bookmarkArray] objectEnumerator];
		while (object=[enu nextObject]) {
			if (mangaMode) {
				if (!back) {
					if (nowI == now) {
						if (nowI+1 == [[object objectForKey:@"page"] intValue]) {
							bmName1 = [object objectForKey:@"name"];
							break;
						}
					} else {
						if (nowI+1 == [[object objectForKey:@"page"] intValue]) {
							bmName1 = [object objectForKey:@"name"];
						} else if (nowI+2 == [[object objectForKey:@"page"] intValue]) {
							bmName2 = [object objectForKey:@"name"];
						}
						if (bmName1 && bmName2) break;
					}
				} else {
					if (nowI == now) {
						if (nowI+1 == [[object objectForKey:@"page"] intValue]) {
							bmName1 = [object objectForKey:@"name"];
							break;
						}
					} else {
						if (nowI == [[object objectForKey:@"page"] intValue]) {
							bmName1 = [object objectForKey:@"name"];
						} else if (nowI+1 == [[object objectForKey:@"page"] intValue]) {
							bmName2 = [object objectForKey:@"name"];
							//break;
						}
						if (bmName1 && bmName2) break;
					}
				}
			} else {
				if (nowI+1 == [[object objectForKey:@"page"] intValue]) {
					bmName1 = [object objectForKey:@"name"];
					break;
				}
			}
		}
		if (bmName1 && bmName2) {
			[matrix setBookmarkIconAtRow:row column:col left:NO];
			[matrix setBookmarkIconAtRow:row column:col left:YES];
			string = [NSString stringWithFormat:@"%@\n%@\n%@",bmName1,bmName2,string];
		} else if (bmName1) {
			if (![controller readFromLeft]) {
				[matrix setBookmarkIconAtRow:row column:col left:NO];
			} else {
				[matrix setBookmarkIconAtRow:row column:col left:YES];
			}
			string = [NSString stringWithFormat:@"%@\n%@",bmName1,string];
		} else if (bmName2) {
			if (![controller readFromLeft]) {
				[matrix setBookmarkIconAtRow:row column:col left:YES];
			} else {
				[matrix setBookmarkIconAtRow:row column:col left:NO];
			}
			string = [NSString stringWithFormat:@"%@\n%@",bmName2,string];
		}
	}	
	if (mangaMode) {
		if (back) {
			nowI = now;
		}
	}
	id cell = [matrix cellAtRow:row column:col];
	[cell setImage:image];
	[cell setTarget:self];
	[cell setAction:@selector(imageSelected:)];
	[cell setAlternateTitle:[NSString stringWithFormat:@"%i",nowI]];
	[cell setRepresentedObject:string];
	[self setThumbnailControlsVisible:YES];
	
	[matrix setNeedsDisplayInRect:[matrix cellFrameAtRow:row column:col]];
	[image release];
}

-(void)setThumbnailControlsVisible:(BOOL)visible
{
	BOOL hidden = !visible;
	[sortPopUpButton setHidden:hidden];
	[sortDescendingButton setHidden:hidden];
	[stateTextField setHidden:hidden];
	[nameTextField setHidden:hidden];
	[onlyBookmarkButton setHidden:hidden];
	[comicModeButton setHidden:hidden];
}



#pragma mark -
-(void)clearCell
{
	[wheelTimer invalidate];
	wheelTimer = nil;
	[self cancelGridFill];
	NSArray *cells = [matrix cells];
	NSEnumerator *enu = [cells objectEnumerator];
	id object;
	while (object = [enu nextObject]) {
		[object setImage:nil];
		[object setAlternateTitle:@""];
		[object setRepresentedObject:nil];
	}
	
	int colCount = (int)[(NSMatrix*)matrix numberOfColumns];
	int rowCount = (int)[matrix numberOfRows];
	int num = (int)[matrix numberOfRows];
    while (num--) {
        [matrix removeRow:0];
    }
	[self setCellRow:rowCount column:colCount];
	
	now = 0;
}

-(void)setCellRow:(int)rowI column:(int)columnI
{	
	int num = (int)[matrix numberOfRows];
    while (num--) {
        [matrix removeRow:0];
    }
	
	[panel setFrame:[[NSScreen mainScreen] frame] display:NO];
	[matrix renewRows:rowI columns:columnI];
	
	NSRect rect = [matrix frame];
	[matrix sizeToFit];
	[matrix setFrame:rect];
}





#pragma mark -
- (BOOL)isViewerFullScreen
{
	return [controller isFullScreen];
}

// Closing the grid inside a click's tracking loop can leave no key window; macOS then activates another app.
- (void)panelDidClose
{
	[self clearCell];
	[controller returnKeyToViewer];
}

-(BOOL)isVisible
{
	if ([panel isVisible]) return YES;
	return NO;
}

- (BOOL)validateMenuItem:(NSMenuItem *)anItem
{
	if ([[anItem title] isEqualToString:NSLocalizedString(@"Creation Date", @"")] == YES) {
		if (![imageLoader canSortByDate]) {
			return NO;
		} else {
			return YES;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Modification Date", @"")] == YES) {
		if (![imageLoader canSortByDate]) {
			return NO;
		} else {
			return YES;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Switch Single/Bind", @"")] == YES) {
		if (mangaMode && [controller readMode]<2) {
			return YES;
		} else {
			return NO;
		}
	} else {
		return YES;
	}
}
#pragma mark -
#pragma mark action
-(IBAction)contextAction:(id)sender
{
	id lastCell;
    int row,col;
	NSInteger tmprow,tmpcol;
	NSEvent *theEvent = [NSApp currentEvent];
	NSPoint point = [matrix convertPoint:[theEvent locationInWindow] fromView:nil];
	if (![matrix getRow:&tmprow column:&tmpcol forPoint:point]) return;
	lastCell = [matrix cellAtRow:tmprow column:tmpcol];
	if (![lastCell image]) return;
    row = (int)tmprow;
    col = (int)tmpcol;
	
	if ([[sender title] isEqualToString:NSLocalizedString(@"Remove Bookmark", @"")]){
		if (bookmarkMode) {
			int page = [[lastCell alternateTitle] intValue];
			page++;
			if (![controller removeBookmarkWithPage:page]) {
				page++;
				[controller removeBookmarkWithPage:page];
				page--;
			}
			[matrix removeBookmarkIconAtRow:row column:col];
			[self showBookmarkThumbnail];
		} else {
			int page = [[lastCell alternateTitle] intValue];
			page++;
			if (![controller removeBookmarkWithPage:page]) {
				page++;
				[controller removeBookmarkWithPage:page];
				page--;
			}
			[matrix removeBookmarkIconAtRow:row column:col];
			int tempNow = now;
			now = page-1;
			[self setImageToCellAtRow:row column:col back:NO];
			now = tempNow;
		}
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Add Bookmark", @"")]){
		int page = [[lastCell alternateTitle] intValue];
		page++;
		[controller addBookmarkWithPage:page];
		int tempNow = now;
		now = page-1;
		[self setImageToCellAtRow:row column:col back:NO];
		now = tempNow;
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Switch Single/Bind", @"")]){
		int page = [[lastCell alternateTitle] intValue];
		if ([[[[lastCell representedObject] componentsSeparatedByString:@"\n"] lastObject] isEqualToString:[[imageLoader itemNameAtIndex:page] lastPathComponent]]) {
			//NSLog(@"single %@ %@",[lastCell representedObject],[lastCell alternateTitle]);
			[controller switchBindWithPage:page+1];
		} else {
			//NSLog(@"bind %@ %@",[lastCell representedObject],[lastCell alternateTitle]);
			[controller switchSingleWithPage:page+1];
		}
		page++;
		
		
		NSMutableArray *mArray = [NSMutableArray array];
		NSEnumerator *enu = [[matrix cells] objectEnumerator];
		id object;
		while (object = [enu nextObject]) {
			if ([object image]) [mArray addObject:[object alternateTitle]];
		}
		
		if (![mArray count]) return;
	[mArray sortUsingSelector:@selector(finderCompareS:)];
		page = [[mArray objectAtIndex:0] intValue]+1;
		
		
		[self showThumbnail:page];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Show in Finder", @"")]){
		int page = [[lastCell alternateTitle] intValue];
		[[NSWorkspace sharedWorkspace] selectFile:[imageLoader itemPathAtIndex:page] inFileViewerRootedAtPath:@""];
		[panel performClose:self];
	}
}


-(IBAction)next:(id)sender
{
	if (![panel isVisible]) return; 
	if (bookmarkMode) {
		nowBookmarkPage++;
		[self setBookmarkImageCells:NO];
		return;
	}
	
	int all = (int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
	if ([pathArray count] <= all) return;
	
	if (mangaMode) {
		if (fillState != COGridIdle) {
			pendingMove = COGridForward;
			return;
		}
	} else {
		now = now-cellCount+(int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
	}
	
	if (now >= [pathArray count]) now = 0;
	
	[self setImageCells:NO];
}

-(IBAction)prev:(id)sender
{
	if (![panel isVisible]) return; 
	if (bookmarkMode) {
		nowBookmarkPage--;
		[self setBookmarkImageCells:NO];
		return;
	}
	if (mangaMode) {
		[self mangaModePrev];
		return;
	}	
	int all = (int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
	
	if ([pathArray count] <= all) return;
	
	now -= cellCount;
	if (now == 0) {
		now = (int)[pathArray count];
		if (now%all > 0) {
			now -= now%all;
		} else {
			now -= cellCount;
		}
		now += all;
	} 
	now -= [(NSMatrix*)matrix numberOfColumns]*[matrix numberOfRows];
	if (now < 0) now = 0;
	
	[self setImageCells:NO];
}


-(void)mangaModePrev
{
	if (![panel isVisible]) return;
	if (fillState != COGridIdle) {
		pendingMove = COGridBackward;
		return;
	}
	NSMutableArray *mArray = [NSMutableArray array];
	NSArray *cells = [matrix cells];
	NSEnumerator *enu = [cells objectEnumerator];
	id object;
	while (object = [enu nextObject]) {
		if ([[object alternateTitle] isEqualToString:@"0"]) {
			now = (int)[pathArray count];
			[self setImageCells:YES];
			
			return;
		}
		if ([object image]) {
			[mArray addObject:[object alternateTitle]];
		}
	}
	
	if (![mArray count]) return;
	[mArray sortUsingSelector:@selector(finderCompareS:)];
	now = [[mArray objectAtIndex:0] intValue];
	[self setImageCells:YES];
	
}


- (void)imageSelected:(id)sender
{
	if (![[sender keyCell] image]) {
		return;
	}
	int temp = now;
	temp -= cellCount;
	[controller goTo:[[[sender keyCell] alternateTitle] intValue] array:pathArray];
	[panel performClose:self];
	now = temp;
}






- (void)co_performThumbnailKeyAction:(unichar)character modifier:(int)cMod repeating:(BOOL)repeating
{
	ViewerActionResolution *binding = [ViewerActionResolver resolveKeyActionWithCharacter:character
		modifier:cMod bindings:keyArray ?: @[] readFromLeft:[controller readFromLeft]];
	if (!binding || (repeating && COIsBookNavigation(binding.action))) return;
	switch (binding.action) {
		case 0:
			[self next:self];
			break;
		case 1:
			[self prev:self];
			break;
		case 4:
			[controller goToLast];
			[self showThumbnail:[controller nowPage]];
			break;
		case 5:
			[controller goToFirst];
			[self showThumbnail:[controller nowPage]];
			break;
		case 35:
			[controller nextSubFolder];
			[self showThumbnail:[controller nowPage]];
			break;
		case 36:
			[controller prevSubFolder];
			[self showThumbnail:[controller nowPage]];
			break;
		case COViewerFirstFolder: [controller firstFolder]; break;
		case COViewerLastFolder: [controller lastFolder]; break;
		case COViewerOpenSelectedItem: [controller openSelectedItem]; break;
		case COViewerParentFolder: [controller openParentFolder]; break;
		case 8:
			[controller nextFolder];
			break;
		case 9:
			[controller backFolder];
			break;
		case 18: case 46:
			[panel performClose:self];
			break;
		default:
			break;
	}
}

-(void)appleRemoteAction:(NSString*)characters
{
    unichar character = [characters characterAtIndex:0];
	[self co_performThumbnailKeyAction:character modifier:100 repeating:NO];
}

-(void)action:(NSEvent*)event
{
	NSString *string = [event charactersIgnoringModifiers];
	if (!string.length) return;
	unichar character = [string characterAtIndex:0];

	if (character == 0x1B) {
		/*esc*/
		now -= cellCount;
		[panel performClose:self];

	} else if ([[NSCharacterSet decimalDigitCharacterSet] characterIsMember:character]){
		int page = [string intValue];
		if (bookmarkMode) {
			nowBookmarkPage = page + 1;
			[self setBookmarkImageCells:NO];
			return;
		}
		int all = (int)[matrix numberOfRows]*(int)[(NSMatrix*)matrix numberOfColumns];
		now = page*all;
		if (now < 1) {
			now = 0;
		} else if (now >= [pathArray count]) {
			now = (int)[pathArray count];
			if (now%all == 0) {
				now -=all;
			}else {
				now -= now%all;
			}
		}

		[self setImageCells:NO];
	} else {
		unsigned int cMod = COKeyModifierMaskForEvent(event, character, YES);
		if (cMod == COKeyModifierCommand && character == 'w') {
			[panel performClose:self];
			return;
		}
		if (character == NSBackspaceCharacter) character = NSDeleteCharacter;
		[self co_performThumbnailKeyAction:character modifier:cMod repeating:event.isARepeat];
	}
}


-(void)wheelSetting:(float)set
{
	wheelSensitivity = set;
	[panel wheelSetting:set];
}


- (void)wheelAction:(NSEvent*)event
{
	CGFloat delta = event.deltaY;
	if (wheelTimer || delta == 0 || fabs(delta) < wheelSensitivity) return;
	wheelTimer = [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *timer) {
		wheelTimer = nil;
		if (delta < 0) [self next:nil];
		else [self prev:nil];
	}];
}

- (void)setPageKey:(NSArray*)array
{
	[keyArray autorelease];
	keyArray = [array retain];
}


-(IBAction)onlyBookmark:(id)sender
{
	if ([sender state] == NSControlStateValueOn) {
		bookmarkMode = YES;
		[self showBookmarkThumbnail];
	} else {
		bookmarkMode = NO;
		[self showThumbnail:[controller nowPage]];
	}
	[[NSUserDefaults standardUserDefaults] setBool:bookmarkMode forKey:@"ThumbnailOnlyBookmark"];
}
-(IBAction)comicMode:(id)sender
{
	if ([sender state] == NSControlStateValueOn) {
		mangaMode = YES;
		[self showThumbnail:[controller nowPage]];
	} else {
		mangaMode = NO;
		[self showThumbnail:[controller nowPage]];
	}
	[[NSUserDefaults standardUserDefaults] setBool:mangaMode forKey:@"ThumbnailComicMode"];
}

#pragma mark sort
-(IBAction)sort:(id)sender
{
	int oldSortMode = sortMode;
	sortMode = (int)[sortPopUpButton indexOfItem:sender];
	if (oldSortMode!=sortMode) {
		[thumImageArray removeAllObjects];
	} else {
		sortMode = oldSortMode;
		return;
	}
	now = 0;
	nowBookmarkPage = 1;
	if (![imageLoader canSortByDate]) {
		now = [controller nowPage];
		[self showThumbnail:now];
	} else {
		switch (sortMode) {
			case 0:
				[controller setSortMode:0 page:0];
				[self showThumbnail:now];
				break;
			case 1:
				[controller setSortMode:2 page:0];
				[self showThumbnail:now];
				break;
			case 2:
				[controller setSortMode:3 page:0];
				[self showThumbnail:now];
				break;
			default:
				[controller goTo:0 array:pathArray];
				[self showThumbnail:now];
				break;
		}
	}
}

-(IBAction)sortDescending:(id)sender
{
	[thumImageArray removeAllObjects];
	[controller setSortDescending:([sender state] == NSControlStateValueOn) page:0];
	now = 0;
	nowBookmarkPage = 1;
	[self showThumbnail:[controller nowPage]];
}
@end
