#import "ThumbnailController.h"
#import "Controller.h"
#import "ThumbnailMatrix.h"
#import "COCoverDrawing.h"
#import "cooViewer-Swift.h"

// A cached bitmap has no authority to select a page. Only the live grid
// attaches a reading position, after checking its generation and ordering.
@interface COThumbnailPage : NSObject
@property (nonatomic, copy) NSString *item;
@property (nonatomic, retain) NSArray *version, *coverVersion;
@property (nonatomic, copy) NSString *coverPath;
@property (nonatomic) NSSize cellSize, originalSize;
@property (nonatomic) CGFloat scale;
@property (nonatomic, retain) NSImage *bitmap;
@end

@implementation COThumbnailPage
- (void)dealloc
{
	[_item release];
	[_version release];
	[_coverPath release];
	[_coverVersion release];
	[_bitmap release];
	[super dealloc];
}

+ (instancetype)pageForPosition:(COReadingPosition *)position cellSize:(NSSize)size scale:(CGFloat)scale
						 cached:(COThumbnailPage *)cached priority:(COReadPriority)priority owner:(NSOperation *)owner
{
	if (cached.version) {
		NSNumber *hit = [COImageRequests readWithPriority:priority owner:owner block:^id{
			return @([cached.version isEqual:COFileVersion(position.originalPath)] &&
				(!position.folder || [cached.coverVersion isEqual:COFileVersion(
					[position.sequence.loader firstPreviewCandidateAtPath:position.item operation:owner])]));
		}];
		if (owner.cancelled) return nil;
		if (hit.boolValue) return cached;
	}
	COImageLoader *loader = position.sequence.loader;
	COImageSource *original = [loader.requests previewForItem:position.item
		pixels:NSMakeSize(size.width * scale, size.height * scale) priority:priority owner:owner];
	if (!original || owner.cancelled) return nil;
	COThumbnailPage *page = [[[self alloc] init] autorelease];
	page.item = position.item;
	page.cellSize = size;
	page.scale = scale;
	NSSize source = original.originalSize;
	page.bitmap = original.image;
	// The version must describe the bytes that were read, even if the
	// original changes again while the worker is resizing the bitmap.
	page.coverPath = original.coverPath;
	page.coverVersion = original.coverVersion;
	page.version = original.version;
	page.originalSize = source;
	if (source.width > 0 && source.height > 0) {
		CGFloat ratio = MIN(size.width / source.width, size.height / source.height);
		page.bitmap.size = NSMakeSize(source.width * ratio, source.height * ratio);
	}
	return page;
}
@end

// Keep decoded images independent of the live matrix until the whole grid is ready.
@interface COThumbnailItem : NSObject
@property (nonatomic) int row, column, firstIndex, lastIndex;
@property (nonatomic, retain) NSImage *image;
@property (nonatomic, retain) COImageSource *folderCover;
@property (nonatomic, retain) COReadingPosition *position, *pairedPosition;
@property (nonatomic, retain) NSDictionary *bookmark;
@end

@implementation COThumbnailItem
- (void)dealloc
{
	[_image release];
	[_folderCover release];
	[_position release];
	[_pairedPosition release];
	[_bookmark release];
	[super dealloc];
}
@end

@implementation ThumbnailController

- (void)dealloc
{
	[gridRead cancel];
	[gridRead release];
	[thumbnailQueue cancelAllOperations];
	[thumbnailQueue release];
	[self cancelBarPreview];
	[barQueue release];
	[gridPosition release];
	[positionCells release];
	[pendingItems release];
	[super dealloc];
}

// The panel browses this position without committing it to the reader.
- (int)gridPage
{
	return [gridPosition belongsTo:controller.readingSequence] ? gridPosition.index + 1 : 0;
}

- (void)setGridPage:(int)page
{
	[gridPosition release];
	gridPosition = [[controller positionAtIndex:page - 1] retain];
}

- (BOOL)usesSpreads
{
	return mangaMode && !imageLoader.isBookShelf;
}

- (void)awakeFromNib
{
	bookmarkMode = [[NSUserDefaults standardUserDefaults] boolForKey:@"ThumbnailOnlyBookmark"];	
	if (bookmarkMode) [onlyBookmarkButton setState:NSControlStateValueOn];
	
	mangaMode = [[NSUserDefaults standardUserDefaults] boolForKey:@"ThumbnailComicMode"];
	if (self.usesSpreads) [comicModeButton setState:NSControlStateValueOn];
	
	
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
	
	
}

- (void)showParent:(id)sender
{
	[controller openParentFolder];
}

- (void)updateBookName
{
	bookNameNeedsUpdate = NO;
	if (!nameTextField) return;
	CGFloat available = NSMinX(nextButton.frame) - NSMinX(nameTextField.frame) - 4;
	[nameTextField setParentName:controller.parentBookName currentName:imageLoader.displayPath.lastPathComponent
		maxWidth:available target:self action:@selector(showParent:)];
	[nameTextField setMenu:[controller openSameFolderMenuItem]];
}

- (void)updatePositionKeyVisibility
{
	BOOL hidden = !controller.showsPositionKeys;
	for (COThumbnailCell *cell in matrix.cells) cell.hidesPositionKeys = hidden;
	[matrix setNeedsDisplay:YES];
}

- (void)clearPositionKeys
{
	for (COThumbnailCell *cell in positionCells.allValues) cell.positionKey = 0;
	[positionCells release];
	positionCells = nil;
}

- (void)resetGridContent
{
	[self clearPositionKeys];
	matrix.readFromLeft = controller.readFromLeft;
	for (COThumbnailCell *cell in matrix.cells) {
		cell.image = nil;
		cell.folderPreview = nil;
		cell.coverPageCount = 0;
		cell.paired = NO;
		cell.position = nil;
		cell.pairedPosition = nil;
		cell.sectionName = nil;
		cell.title = @"";
		cell.alternateTitle = @"";
		cell.representedObject = nil;
	}
	[matrix resetGridOverlays];
	[matrix setNeedsDisplay:YES];
}

- (void)assignPositionKeysFrom:(NSInteger)first count:(NSInteger)count current:(NSInteger)current
{
	[self clearPositionKeys];
	if (imageLoader.showsEmptyPlaceholder || count <= 0) return;
	NSInteger columns = matrix.numberOfColumns;
	NSDictionary *slots = [ViewerThumbnailKeys positionsWithColumns:columns rows:matrix.numberOfRows
		first:first count:count current:current readFromLeft:controller.readFromLeft];
	NSMutableDictionary *assigned = [NSMutableDictionary dictionaryWithCapacity:slots.count];
	for (NSString *key in slots) {
		unichar character = [key characterAtIndex:0];
		ViewerActionResolution *binding = [ViewerActionResolver resolveKeyActionWithCharacter:character
			modifier:0 bindings:keyArray ?: @[] readFromLeft:controller.readFromLeft];
		// O and L normally toggle the page bar and loupe in the reader only.
		if (binding && !(character == 'o' && binding.action == 20) && !(character == 'l' && binding.action == 34)) continue;
		NSInteger index = [slots[key] integerValue];
		COThumbnailCell *cell = [matrix cellAtRow:index / columns column:index % columns];
		cell.positionKey = character;
		assigned[key] = cell;
	}
	positionCells = [assigned copy];
	[matrix setNeedsDisplay:YES];
}

- (void)cancelGridFill
{
	++gridGeneration;
	[gridRead cancel];
	[gridRead release];
	gridRead = nil;
	[controller cancelFolderPreviewsInView:matrix];
	[thumbnailQueue cancelAllOperations];
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[pendingItems release];
	pendingItems = nil;
	cellCount = 0;
	firstSlot = 0;
	currentSlot = -1;
	fillState = COGridIdle;
	pendingMove = COGridStay;
}

- (void)beginGridFill:(COGridFill)state
{
	[self cancelGridFill];
	fillState = state;
	// A grid is one cancellable read even though its cells are prepared
	// sequentially. A clear halfway through also applies to later cells.
	gridRead = [imageLoader.requests newPreviewOperation];
	// On the first open there is no previous grid. Large grids can start
	// showing images immediately, then page as a unit on subsequent moves.
	if (hasDisplayedGrid) pendingItems = [[NSMutableArray alloc] init];
	else {
		[self resetGridContent];
		stateTextField.stringValue = @"";
	}
}

- (void)displayGridDetailsForCells:(NSInteger)count endingAt:(int)end
{
	matrix.selectedShelfPage = imageLoader.isBookShelf ? self.gridPage : 0;
	[self assignPositionKeysFrom:firstSlot count:count current:currentSlot];
	if (fillState == COGridBookmarks) {
		stateTextField.stringValue = bookmarkGridCount
			? [NSString stringWithFormat:@"%i/%i", nowBookmarkPage, bookmarkGridCount] : @"no bookmark";
	} else {
		stateTextField.stringValue = [NSString stringWithFormat:@"%i-%i/%i", gridStart + 1, end, (int)pathArray.count];
	}
}

- (void)finishGridFill
{
	if (fillState == COGridIdle) return;
	COGridMove move = pendingMove;
	if (pendingItems) {
		[self resetGridContent];
		for (COThumbnailItem *item in pendingItems) [self displayThumbnailItem:item];
		[pendingItems release];
		pendingItems = nil;
	}
	[self displayGridDetailsForCells:cellCount endingAt:now];
	if (bookNameNeedsUpdate) [self updateBookName];
	[self setThumbnailControlsVisible:YES];
	hasDisplayedGrid = YES;
	[gridRead release];
	gridRead = nil;
	fillState = COGridIdle;
	pendingMove = COGridStay;
	if (move == COGridForward) [self next:nil];
	else if (move == COGridBackward) [self prev:nil];
}

-(void)setImageLoader:(COImageLoader*)loader
{
	[sortPopUpButton setEnabled:YES];
	sortMode = 0;
	//mangaMode = NO;
	[sortPopUpButton selectItemAtIndex:0];
	[sortDescendingButton setState:NSControlStateValueOff];
	if (loader != imageLoader) {
		[self cancelBarPreview];
		[self cancelGridFill];
		bookNameNeedsUpdate = YES;
		[thumImageArray removeAllObjects];
	}
	pathArray = [loader pathArray];
	imageLoader = loader;
	self.gridPage = 0;
	if (!hasDisplayedGrid) matrix.selectedShelfPage = 0;
	gridStart = 0;
	[comicModeButton setEnabled:!loader.isBookShelf];
	[comicModeButton setState:self.usesSpreads ? NSControlStateValueOn : NSControlStateValueOff];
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

static CGFloat COThumbnailScale(void)
{
	CGFloat scale = 1;
	for (NSScreen *screen in NSScreen.screens) scale = MAX(scale, screen.backingScaleFactor);
	return scale;
}

- (COThumbnailPage *)cachedPage:(NSString *)item cellSize:(NSSize)size scale:(CGFloat)scale
{
	for (COThumbnailPage *page in thumImageArray.reverseObjectEnumerator) {
		if ([page.item isEqual:item] && NSEqualSizes(page.cellSize, size) && page.scale == scale) return page;
	}
	return nil;
}

- (void)cachePage:(COThumbnailPage *)page
{
	if (!maxCacheCount || !page.bitmap || !page.version) return;
	COThumbnailPage *old = [self cachedPage:page.item cellSize:page.cellSize scale:page.scale];
	if (old) [thumImageArray removeObjectIdenticalTo:old];
	[thumImageArray addObject:page];
	if (thumImageArray.count > maxCacheCount) [thumImageArray removeObjectAtIndex:0];
}

- (NSImage *)loadImage:(int)index originalSize:(NSSize *)originalSize
{
	if (originalSize) *originalSize = NSZeroSize;
	if (index < 0 || index >= pathArray.count) return nil;
	if (imageLoader.showsEmptyPlaceholder) return [imageLoader itemAtIndex:index];
	COThumbnailPage *page = preparedPages[pathArray[index]];
	// Synchronous callers can still request a single bitmap outside a grid fill.
	if (!preparedPages) {
		NSSize size = matrix.cellSize;
		CGFloat scale = COThumbnailScale();
		COReadingPosition *position = [controller positionAtIndex:index];
		if (!position || size.width <= 0 || size.height <= 0) return nil;
		page = [COThumbnailPage pageForPosition:position cellSize:size scale:scale
			cached:[self cachedPage:position.item cellSize:size scale:scale] priority:COReadVisible owner:nil];
		[self cachePage:page];
	}
	if (originalSize) *originalSize = page.originalSize;
	return page.bitmap;
}

- (void)cancelBarPreview
{
	[barQueue cancelAllOperations];
	[barPosition release];
	barPosition = nil;
	[barPage release];
	barPage = nil;
}

// Drawing only consults the current hover. Never return the previous page
// while a new one is in flight, even when the thumbnail cache is disabled.
- (NSImage *)barImageAtIndex:(int)index inView:(NSView *)view
{
	if (barPosition.index == index && [barPosition belongsTo:controller.readingSequence]) return barPage.bitmap;
	[self cancelBarPreview];
	COReadingPosition *position = [controller positionAtIndex:index];
	if (!position) return nil;
	NSSize size = matrix.cellSize;
	if (size.width <= 0 || size.height <= 0) size = NSMakeSize(200, 200);
	CGFloat scale = COThumbnailScale();
	COThumbnailPage *cached = [self cachedPage:position.item cellSize:size scale:scale];
	barPosition = [position retain];
	if (!barQueue) {
		barQueue = [NSOperationQueue new];
		barQueue.maxConcurrentOperationCount = 1;
		barQueue.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	NSBlockOperation *operation = [position.sequence.loader.requests newPreviewOperation];
	__block NSBlockOperation *owner = operation;
	[operation addExecutionBlock:^{
		@autoreleasepool {
			COThumbnailPage *page = [COThumbnailPage pageForPosition:position cellSize:size scale:scale
				cached:cached priority:COReadVisible owner:owner];
			if (owner.cancelled) return;
			[NSOperationQueue.mainQueue addOperationWithBlock:^{
				if (position != barPosition || ![position belongsTo:controller.readingSequence]) return;
				barPage = [page retain];
				[self cachePage:page];
				[view setNeedsDisplay:YES];
			}];
		}
	}];
	[barQueue addOperation:operation];
	[operation release];
	return nil;
}

- (void)renderCell:(NSDictionary *)info pages:(NSDictionary *)pages
{
	preparedPages = pages;
	if (fillState == COGridBookmarks) [self setBookmarkImageCellWithInfo:info];
	else [self setImageCellWithInfo:info];
	preparedPages = nil;
}

// Only immutable positions and image parameters cross to the worker. The
// matrix, pairing decisions, cache and navigation cursor stay on the main thread.
- (void)prepareCell:(NSDictionary *)info
{
	if (fillState == COGridIdle || ![panel isVisible]) return;
	BOOL back = [info[@"back"] boolValue];
	int index = fillState == COGridBookmarks ? [info[@"bookmarks"][cellCount][@"page"] intValue] - 1 : now - (back ? 1 : 0);
	COReadingPosition *first = [controller positionAtIndex:index];
	if (!first) { [self renderCell:info pages:@{}]; return; }
	COReadingPosition *other = self.usesSpreads && controller.readMode < 2 ?
		[controller positionAtIndex:[ViewerThumbnailMangaLayout pairIndexWithIndex:index back:back]] : nil;
	NSArray *positions = other ? @[first, other] : @[first];
	NSSize size = matrix.cellSize;
	CGFloat scale = COThumbnailScale();
	NSMutableDictionary *available = [NSMutableDictionary dictionary];
	for (COReadingPosition *position in positions)
		available[position.item] = [self cachedPage:position.item cellSize:size scale:scale];
	NSUInteger generation = gridGeneration;
	if (!thumbnailQueue) {
		thumbnailQueue = [NSOperationQueue new];
		thumbnailQueue.maxConcurrentOperationCount = 1;
		thumbnailQueue.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	NSOperation *owner = gridRead;
	[thumbnailQueue addOperationWithBlock:^{
		@autoreleasepool {
			NSMutableDictionary *pages = [NSMutableDictionary dictionary];
			for (COReadingPosition *position in positions) {
				if (owner.cancelled) return;
				pages[position.item] = [COThumbnailPage pageForPosition:position cellSize:size scale:scale
					cached:available[position.item] priority:COReadVisible owner:owner];
			}
			[[NSOperationQueue mainQueue] addOperationWithBlock:^{
				if (generation != gridGeneration || ![panel isVisible]) return;
				if (![first belongsTo:controller.readingSequence] || !NSEqualSizes(size, matrix.cellSize) ||
					scale != COThumbnailScale()) {
					[self cancelGridFill];
					return;
				}
				for (COThumbnailPage *page in pages.allValues) [self cachePage:page];
				[self renderCell:info pages:pages];
			}];
		}
	}];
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
	if (!image || atBoundary || [controller readMode] > 1 || ![controller isSmallImageOfSize:firstSize page:index+1]) {
		return [image autorelease];
	} else {
		image2 = [[self loadImage:otherIndex originalSize:&otherSize] retain];
		if (image2 && [controller isSmallImageOfSize:otherSize page:otherSmallCheckPage]) {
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

			BOOL imageOnLeft = [ViewerThumbnailMangaLayout imageOnLeftWithReadMode:[controller readMode] back:back];
			// A mixed spread keeps its two page positions and one shortcut.
			// Decorate only the halves that are themselves books.
			NSRect firstRect = NSMakeRect(imageOnLeft ? 0 : widthValue2, center1, widthValue1, heightValue1);
			NSRect otherRect = NSMakeRect(imageOnLeft ? widthValue1 : 0, center2, widthValue2, heightValue2);
			COFolderPreview *folder = [controller folderPreviewAtIndex:index inView:matrix];
			COFolderPreview *otherFolder = [controller folderPreviewAtIndex:otherIndex inView:matrix];
			NSString *name = [controller coverNameAtIndex:index], *otherName = [controller coverNameAtIndex:otherIndex];
			int pages = name ? [imageLoader coverPageCountAtIndex:index] : 0;
			int otherPages = otherName ? [imageLoader coverPageCountAtIndex:otherIndex] : 0;
			BOOL ltr = controller.readFromLeft;
			NSSize size = NSMakeSize(widthValue1 + widthValue2, height);
			BOOL (^drawPair)(NSRect) = ^BOOL(NSRect frame) {
				NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationLow;
				CODrawPageOrCover(image, folder, pages, firstRect, name, 0, NSColor.whiteColor, ltr, 0);
				CODrawPageOrCover(image2, otherFolder, otherPages, otherRect, otherName, 0, NSColor.whiteColor, ltr, 0);
				return YES;
			};
			NSImage *newImage;
			if (folder || otherFolder) {
				// Folder samples arrive asynchronously. Redraw just the artwork,
				// without pairing pages again or advancing the grid cursor.
				newImage = [NSImage imageWithSize:size flipped:NO drawingHandler:drawPair];
				newImage.cacheMode = NSImageCacheNever;
			} else {
				newImage = [[[NSImage alloc] initWithSize:size] autorelease];
				[newImage lockFocus];
				drawPair(NSZeroRect);
				[newImage unlockFocus];
			}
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
- (void)prepareThumbnailPanel
{
	[wheelTimer invalidate];
	wheelTimer = nil;
	if (![panel isVisible] || !hasDisplayedGrid) {
		[self setThumbnailControlsVisible:NO];
		[self clearCell];
		[self updateBookName];
	}
	[panel makeKeyAndOrderFront:self];
}

-(void)showBookmarkThumbnail
{
	[self prepareThumbnailPanel];
	nowBookmarkPage = 1;
	[self setBookmarkImageCells:NO];
}

-(void)setBookmarkImageCells:(BOOL)back
{
	[self beginGridFill:COGridBookmarks];
	self.gridPage = 0;
	[self performSelector:@selector(setBookmarkImageCellsMethod:) withObject:[NSNumber numberWithBool:back] afterDelay:0.001];
}

-(void)setBookmarkImageCellsMethod:(NSNumber*)backValue
{
	if (![panel isVisible]) { [self cancelGridFill]; return; }
	
	int all = (int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
	// Keep the page number and name together throughout this asynchronous fill.
	NSArray *bookmarks = [controller availableBookmarks];
	if (!bookmarks.count || all <= 0) {
		nowBookmarkPage = 1;
		bookmarkGridCount = 0;
		[self finishGridFill];
		return;
	}
	bookmarkGridCount = 1 + ((int)bookmarks.count - 1) / all;
	if (nowBookmarkPage > bookmarkGridCount) nowBookmarkPage = 1;
	if (nowBookmarkPage < 1) nowBookmarkPage = bookmarkGridCount;
	NSUInteger start = (nowBookmarkPage - 1) * all;
	NSUInteger count = MIN((NSUInteger)all, bookmarks.count - start);
	NSUInteger current = 0;
	for (NSUInteger i = 0; i < count; i++) {
		if ([bookmarks[start + i][@"page"] intValue] == controller.nowPage) current = i;
	}
	self.gridPage = [bookmarks[start + current][@"page"] intValue];
	currentSlot = current;
	if (!pendingItems) [self displayGridDetailsForCells:count endingAt:0];
	
	int rowCount = 0;
	int colCount = 0;
	
	if (![controller readFromLeft]) {
		colCount = (int)[(NSMatrix*)matrix numberOfColumns]-1;
	}
	
	NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
		[NSNumber numberWithInt:colCount],@"colCount",
		[NSNumber numberWithInt:rowCount],@"rowCount",
		[bookmarks subarrayWithRange:NSMakeRange(start, count)], @"bookmarks",
		nil];
	[self prepareCell:info];
}

-(void)setBookmarkImageCellWithInfo:(id)infoDic
{

	if (fillState != COGridBookmarks) return;
	
	int colCount = [[infoDic objectForKey:@"colCount"] intValue];
	int rowCount = [[infoDic objectForKey:@"rowCount"] intValue];
	NSArray *bookmarks = infoDic[@"bookmarks"];
	NSDictionary *bookmark = bookmarks[cellCount];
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
	if (bookmarks.count > cellCount) {
		NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
			[NSNumber numberWithInt:colCount],@"colCount",
			[NSNumber numberWithInt:rowCount],@"rowCount",
			bookmarks, @"bookmarks",
			nil];
		[self prepareCell:info];
		return;
	} else {
		[self finishGridFill];
		return;
	}
}


#pragma mark -
-(void)showThumbnail:(int)nowPage
{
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
	[self prepareThumbnailPanel];
	[self browsePage:nowPage endingAtPage:NO];
}

- (void)browsePage:(int)page endingAtPage:(BOOL)ending
{
	int all = MAX(1, (int)(matrix.numberOfColumns * matrix.numberOfRows));
	int index = MAX(0, MIN(page - 1, (int)pathArray.count - 1));
	self.gridPage = index + 1;
	BOOL back = self.usesSpreads && ending;
	now = self.usesSpreads ? index + (back ? 1 : 0) : (index / all) * all;
	[self setImageCells:back];
}

-(void)setImageCells:(BOOL)back
{
	[self beginGridFill:COGridPages];
	gridStart = now;
	if (!self.usesSpreads) {
		int capacity = (int)(matrix.numberOfColumns * matrix.numberOfRows);
		int selected = self.gridPage ?: controller.nowPage;
		if (selected <= now || selected > now + capacity) {
			int current = controller.nowPage;
			selected = current > now && current <= now + capacity ? current : now + 1;
		}
		self.gridPage = selected;
	} else if (!self.gridPage) self.gridPage = controller.nowPage;
	[self performSelector:@selector(setImageCellsMethod:) withObject:[NSNumber numberWithBool:back] afterDelay:0.001];
}

-(void)setImageCellsMethod:(NSNumber *)backValue
{
	int columns = (int)matrix.numberOfColumns, rows = (int)matrix.numberOfRows;
	if (![panel isVisible] || columns < 1 || rows < 1 || !pathArray.count) {
		[self cancelGridFill];
		return;
	}
	BOOL back = self.usesSpreads && backValue.boolValue;
	now = MAX(back ? 1 : 0, MIN(now, (int)pathArray.count - (back ? 0 : 1)));
	gridStart = now;
	if (!self.usesSpreads) {
		currentSlot = (self.gridPage ?: controller.nowPage) - 1 - now;
		if (!pendingItems) {
			int end = MIN((int)pathArray.count, now + rows * columns);
			[self displayGridDetailsForCells:end - now endingAt:end];
		}
	}
	[self prepareCell:@{@"rowCount": @(back ? rows - 1 : 0),
		@"colCount": @(controller.readFromLeft != back ? 0 : columns - 1),
		@"back": @(back), @"end": @(now)}];
}

-(void)setImageCellWithInfo:(NSDictionary *)info
{
	if (fillState != COGridPages) return;
	int col = [info[@"colCount"] intValue], row = [info[@"rowCount"] intValue];
	BOOL back = [info[@"back"] boolValue];
	// A spread can consume two pages. Keep the actual half-open range
	// [gridStart, now) for paging in either direction, even on a short row.
	if (back) now--;
	[self setImageToCellAtRow:row column:col back:back];
	if (back) gridStart = now;
	else now++;
	cellCount++;

	ViewerThumbnailGridStep *step = [ViewerThumbnailGridStep stepAfterColumn:col row:row
		columns:(int)matrix.numberOfColumns rows:(int)matrix.numberOfRows back:back readFromLeft:controller.readFromLeft];
	if (step.done || (back ? now <= 0 : now >= pathArray.count)) {
		if (back) {
			now = [info[@"end"] intValue];
			firstSlot = matrix.numberOfColumns * matrix.numberOfRows - cellCount;
		}
		[self finishGridFill];
		return;
	}
	NSDictionary *next = @{@"colCount": @(step.column), @"rowCount": @(step.row),
		@"back": info[@"back"], @"end": info[@"end"]};
	[self prepareCell:next];
}

#pragma mark -
-(void)setImageToCellAtRow:(int)row column:(int)col back:(BOOL)back
{
	[self setImageToCellAtRow:row column:col back:back bookmark:nil];
}

- (void)setImageToCellAtRow:(int)row column:(int)col back:(BOOL)back bookmark:(NSDictionary *)bookmark
{
	if (![panel isVisible]) return;
	int index = now;
	COThumbnailItem *item = [[[COThumbnailItem alloc] init] autorelease];
	item.row = row;
	item.column = col;
	item.bookmark = bookmark;
	item.image = self.usesSpreads ? [self loadMangaImage:index back:back] : [self loadImage:index];
	item.firstIndex = MIN(index, now);
	item.lastIndex = MAX(index, now);
	if (item.image) {
		item.position = [controller positionAtIndex:item.firstIndex];
		if (item.position.folder && item.firstIndex == item.lastIndex) {
			COThumbnailPage *page = preparedPages[item.position.item];
			item.folderCover = [COImageSource folderCover:page.bitmap path:page.coverPath];
		}
		if (item.firstIndex != item.lastIndex) item.pairedPosition = [controller positionAtIndex:item.lastIndex];
	}
	if (self.usesSpreads && fillState == COGridPages) {
		int page = (self.gridPage ?: controller.nowPage) - 1;
		if (page >= item.firstIndex && page <= item.lastIndex) {
			currentSlot = row * matrix.numberOfColumns + (controller.readFromLeft ? col : matrix.numberOfColumns - 1 - col);
		}
	}
	if (pendingItems) {
		[pendingItems addObject:item];
	} else {
		if (imageLoader.isBookShelf && !matrix.selectedShelfPage) matrix.selectedShelfPage = self.gridPage ?: index + 1;
		[self displayThumbnailItem:item];
		[self setThumbnailControlsVisible:YES];
	}
}

- (void)displayThumbnailItem:(COThumbnailItem *)item
{
	int row = item.row, col = item.column;
	int first = item.firstIndex, last = item.lastIndex;
	BOOL paired = first != last;
	BOOL left = controller.readFromLeft;
	NSString *string = [imageLoader itemNameAtIndex:first].lastPathComponent;
	NSString *section = [imageLoader sectionAtIndex:first];
	if (paired) {
		NSString *otherName = [imageLoader itemNameAtIndex:last].lastPathComponent;
		string = [NSString stringWithFormat:@"%@ | %@", left ? string : otherName, left ? otherName : string];
		NSString *other = [imageLoader sectionAtIndex:last];
		if ((section || other) && ![section isEqualToString:other]) {
			NSString *root = imageLoader.displayPath.lastPathComponent;
			section = [NSString stringWithFormat:@"%@   ·   %@", (left ? section : other) ?: root,
				(left ? other : section) ?: root];
		}
	}
	if (item.bookmark) {
		string = [NSString stringWithFormat:@"%@\n%@", item.bookmark[@"name"], string];
		[matrix setBookmarkIconAtRow:row column:col left:left];
	} else {
		NSString *firstMark = nil, *lastMark = nil;
		for (NSDictionary *mark in controller.bookmarkArray) {
			int page = [mark[@"page"] intValue] - 1;
			if (page != first && !(paired && page == last)) continue;
			if (![controller bookmark:mark matchesPage:page + 1]) continue;
			if (page == first) firstMark = mark[@"name"];
			else lastMark = mark[@"name"];
			if (firstMark && (!paired || lastMark)) break;
		}
		if (lastMark) {
			[matrix setBookmarkIconAtRow:row column:col left:!left];
			string = [NSString stringWithFormat:@"%@\n%@", lastMark, string];
		}
		if (firstMark) {
			[matrix setBookmarkIconAtRow:row column:col left:left];
			string = [NSString stringWithFormat:@"%@\n%@", firstMark, string];
		}
	}
	COThumbnailCell *cell = [matrix cellAtRow:row column:col];
	if (cell.sectionName || section) {
		cell.sectionName = section;
		[matrix invalidateSectionNamesInRow:row];
	}
	cell.hidesPositionKeys = !controller.showsPositionKeys;
	cell.paired = paired;
	cell.position = item.position;
	cell.pairedPosition = item.pairedPosition;
	cell.title = paired ? @"" : ([controller coverNameAtIndex:first] ?: @"");
	cell.folderPreview = paired ? nil : [controller folderPreviewAtIndex:first inView:matrix cover:item.folderCover];
	cell.coverPageCount = cell.title.length ? [imageLoader coverPageCountAtIndex:first] : 0;
	cell.image = item.image;
	cell.target = self;
	cell.action = @selector(imageSelected:);
	cell.alternateTitle = item.image ? @(first).stringValue : @"";
	cell.representedObject = string;
	[matrix setNeedsDisplayInRect:[matrix cellFrameAtRow:row column:col]];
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
	[self setCellRow:(int)matrix.numberOfRows column:(int)matrix.numberOfColumns];
	gridStart = 0;
	cellCount = 0;
	now = 0;
}

-(void)setCellRow:(int)rowI column:(int)columnI
{	
	[self cancelGridFill];
	[self clearPositionKeys];
	[matrix resetGridOverlays];
	hasDisplayedGrid = NO;
	self.gridPage = 0;
	matrix.selectedShelfPage = 0;
	stateTextField.stringValue = @"";
	COThumbnailCell *prototype = [[[COThumbnailCell alloc] init] autorelease];
	prototype.title = @"";
	prototype.highlightsBy = NSNoCellMask;
	prototype.imagePosition = NSImageOnly;
	prototype.focusRingType = NSFocusRingTypeNone;
	[matrix setPrototype:prototype];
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
	[controller endKeyRepeats];
	[self clearCell];
	matrix.selectedShelfPage = 0;
	[controller returnKeyToViewer];
}

-(BOOL)isVisible
{
	if ([panel isVisible]) return YES;
	return NO;
}

- (NSWindow *)thumbnailWindow
{
	return (NSWindow *)panel;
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
		if (self.usesSpreads && [controller readMode]<2) {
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
// During a swap the visible indexes may still belong to the previous book
// or sort order. A click and a position key must use the same mapping.
- (BOOL)canSelectDisplayedItem
{
	return !pendingItems && !controller.isOpeningBook && !imageLoader.showsEmptyPlaceholder && [panel isVisible];
}

- (BOOL)canSelectCell:(COThumbnailCell *)cell
{
	NSInteger row, column;
	return self.canSelectDisplayedItem && cell.hasPage && [cell.position belongsTo:controller.readingSequence] &&
		(!cell.paired || [cell.pairedPosition belongsTo:controller.readingSequence]) &&
		[matrix getRow:&row column:&column ofCell:cell];
}

// Changing bookmark metadata must not synchronously read the same page
// again, nor consume another page from an in-progress grid fill.
- (void)refreshBookmarkForCell:(COThumbnailCell *)cell row:(int)row column:(int)column
{
	COThumbnailItem *item = [[[COThumbnailItem alloc] init] autorelease];
	item.row = row;
	item.column = column;
	item.position = cell.position;
	item.pairedPosition = cell.pairedPosition;
	item.firstIndex = cell.position.index;
	item.lastIndex = cell.pairedPosition ? cell.pairedPosition.index : item.firstIndex;
	item.image = cell.image;
	[self displayThumbnailItem:item];
}

-(IBAction)contextAction:(id)sender
{
	if (!self.canSelectDisplayedItem) return;
	COThumbnailCell *lastCell = nil;
	NSInteger tmprow, tmpcol;
	COReadingPosition *pressed = [sender representedObject];
	if (pressed) {
		// NSMenu can run a nested event loop. Never resolve its old point in a new grid.
		for (COThumbnailCell *cell in matrix.cells) if (cell.position == pressed) { lastCell = cell; break; }
		if (!lastCell || ![matrix getRow:&tmprow column:&tmpcol ofCell:lastCell]) return;
	} else {
		NSPoint point = [matrix convertPoint:NSApp.currentEvent.locationInWindow fromView:nil];
		if (![matrix getRow:&tmprow column:&tmpcol forPoint:point]) return;
		lastCell = [matrix cellAtRow:tmprow column:tmpcol];
	}
	if (![self canSelectCell:lastCell]) return;
	int row = (int)tmprow, col = (int)tmpcol;
	if ([[sender title] isEqualToString:NSLocalizedString(@"Remove Bookmark", @"")]){
		int page = lastCell.position.index + 1;
		if (![controller removeBookmarkWithPage:page] && lastCell.pairedPosition)
			[controller removeBookmarkWithPage:lastCell.pairedPosition.index + 1];
		[matrix removeBookmarkIconAtRow:row column:col];
		if (bookmarkMode) [self showBookmarkThumbnail];
		else [self refreshBookmarkForCell:lastCell row:row column:col];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Add Bookmark", @"")]){
		int page = lastCell.position.index + 1;
		[controller addBookmarkWithPage:page];
		[self refreshBookmarkForCell:lastCell row:row column:col];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Switch Single/Bind", @"")]){
		if (!self.usesSpreads) return;
		int page = lastCell.position.index;
		if (!lastCell.paired) {
			//NSLog(@"single %@ %@",[lastCell representedObject],[lastCell alternateTitle]);
			[controller switchBindWithPage:page+1];
		} else {
			//NSLog(@"bind %@ %@",[lastCell representedObject],[lastCell alternateTitle]);
			[controller switchSingleWithPage:page+1];
		}
		int first = INT_MAX;
		for (COThumbnailCell *cell in matrix.cells) {
			if (cell.position) first = MIN(first, cell.position.index);
		}
		if (first != INT_MAX) [self showThumbnail:first + 1];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Show in Finder", @"")]){
		[controller revealPosition:lastCell.position];
		[panel performClose:self];
	}
}


// Fixed-size grids advance as soon as input arrives. The decoding cursor
// can still be anywhere in the previous grid while the new fill is pending.
- (void)moveGridBy:(int)delta
{
	if (![panel isVisible]) return;
	int capacity = (int)(matrix.numberOfColumns * matrix.numberOfRows);
	int count = (int)pathArray.count;
	if (capacity < 1 || !count) return;
	BOOL forward = delta > 0;
	BOOL spreads = !bookmarkMode && self.usesSpreads;
	if (spreads && fillState != COGridIdle) {
		// Only the finished pairs tell us which page starts the next grid.
		pendingMove = forward ? COGridForward : COGridBackward;
		return;
	}
	if (bookmarkMode) count = MAX(1, (int)controller.availableBookmarks.count);
	int lastGrid = (count - 1) / capacity;
	int grid = bookmarkMode ? nowBookmarkPage - 1 : gridStart / capacity;
	BOOL atEdge = spreads ? (forward ? now >= count : gridStart == 0)
		: (forward ? grid >= lastGrid : grid <= 0);
	if (atEdge && !controller.wrapsWithinBook) {
		[controller continueToSiblingForward:forward scrollToEnd:NO];
		return;
	}
	if (spreads) {
		if (atEdge && gridStart == 0 && now == count) return;
		[controller cancelPendingNavigation];
		now = forward ? (atEdge ? 0 : now) : (atEdge ? count : gridStart);
		self.gridPage = forward ? now + 1 : now;
		[self setImageCells:!forward];
		return;
	}
	int target = atEdge ? (forward ? 0 : lastGrid) : grid + delta;
	if (target == grid) return;
	[controller cancelPendingNavigation];
	if (bookmarkMode) {
		nowBookmarkPage = target + 1;
		[self setBookmarkImageCells:NO];
	} else {
		now = target * capacity;
		[self setImageCells:NO];
	}
}

- (IBAction)next:(id)sender { [self moveGridBy:1]; }
- (IBAction)prev:(id)sender { [self moveGridBy:-1]; }


- (void)imageSelected:(id)sender
{
	COThumbnailCell *cell = [sender keyCell];
	if (matrix.pressedPosition && matrix.pressedPosition != cell.position) return;
	[self showPageInCell:cell];
}

- (void)showPageInCell:(COThumbnailCell *)cell
{
	if (![self canSelectCell:cell]) return;
	[controller readThumbnail:cell.position pairedWith:cell.pairedPosition];
	[panel performClose:self];
}


- (void)openSelectedCell
{
	if (!imageLoader.isBookShelf || !matrix.selectedShelfPage) return;
	for (COThumbnailCell *cell in matrix.cells) {
		if (!cell.position || cell.position.index + 1 != matrix.selectedShelfPage) continue;
		if ([self canSelectCell:cell]) [controller openPosition:cell.position restorePage:cell.position.index];
		return;
	}
}

- (void)co_performThumbnailKeyAction:(unichar)character modifier:(int)cMod repeating:(BOOL)repeating
{
	if (cMod == 0) {
		COThumbnailCell *cell = positionCells[[NSString stringWithFormat:@"%C", character]];
		if (cell) {
			if (repeating || ![self canSelectCell:cell]) return;
			if (imageLoader.isBookShelf || cell.position.folder)
				[controller openPosition:cell.position restorePage:cell.position.index];
			else [self showPageInCell:cell];
			return;
		}
	}
	if (imageLoader.isBookShelf && (character == NSCarriageReturnCharacter || character == NSEnterCharacter) &&
		(cMod == 0 || cMod == COKeyModifierNumeric)) {
		if (!repeating) [self openSelectedCell];
		return;
	}
	ViewerActionResolution *binding = [ViewerActionResolver resolveKeyActionWithCharacter:character
		modifier:cMod bindings:keyArray ?: @[] readFromLeft:[controller readFromLeft]];
	if (!binding || (repeating && (binding.action == 18 || COIsBookNavigation(binding.action)))) return;
	// A held key can advance again after the current grid is complete.
	// Independent presses still move the requested position immediately.
	if (repeating && fillState != COGridIdle && (binding.action == 0 || binding.action == 1)) return;
	if (binding.action == COViewerOpenSelectedItem) {
		[self openSelectedCell];
		return;
	}
	if (binding.action == 19 && imageLoader.isBookShelf) {
		[controller co_performChangeReadMode];
		[self showThumbnail:self.gridPage];
		return;
	}
	switch (binding.action) {
		case 0: [self next:self]; break;
		case 1: [self prev:self]; break;
		case 4: case 5: {
			BOOL last = binding.action == 4;
			if (bookmarkMode) {
				int target = last ? MAX(1, bookmarkGridCount) : 1;
				if (nowBookmarkPage != target) [controller cancelPendingNavigation];
				nowBookmarkPage = target;
				[self setBookmarkImageCells:NO];
			} else {
				int target = last ? (int)pathArray.count : 1;
				if (target != self.gridPage) [controller cancelPendingNavigation];
				[self browsePage:target endingAtPage:last];
			}
			break;
		}
		case 35: case 36: {
			int page = self.gridPage;
			if (bookmarkMode || !imageLoader.hasMultipleFolders || !page) return;
			int index = binding.action == 35 ? [imageLoader nextFolder:page] : [imageLoader prevFolder:page];
			if (index + 1 != page) [controller cancelPendingNavigation];
			[self browsePage:index + 1 endingAtPage:NO];
			break;
		}
		case COViewerFirstFolder: [controller firstFolder]; break;
		case COViewerLastFolder: [controller lastFolder]; break;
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

- (void)endKeyPress:(NSEvent *)event { [controller endKeyPress:event]; }
- (void)endKeyRepeats { [controller endKeyRepeats]; }

-(void)action:(NSEvent*)event
{
	if (![controller acceptKeyEvent:event surface:COInputThumbnails]) return;
	NSString *string = [event charactersIgnoringModifiers];
	if (!string.length) return;
	unichar character = [string characterAtIndex:0];

	if (character == 0x1B) {
		/*esc*/
		[panel performClose:self];

	} else if ([[NSCharacterSet decimalDigitCharacterSet] characterIsMember:character]){
		int page = [string intValue];
		if (bookmarkMode) {
			int target = page + 1 <= bookmarkGridCount ? page + 1 : 1;
			if (target != nowBookmarkPage) [controller cancelPendingNavigation];
			nowBookmarkPage = target;
			[self setBookmarkImageCells:NO];
			return;
		}
		int all = MAX(1, (int)(matrix.numberOfRows * matrix.numberOfColumns));
		int lastGrid = MAX(0, (int)pathArray.count - 1) / all;
		int start = MIN(page, lastGrid) * all;
		if (start != gridStart) [controller cancelPendingNavigation];
		now = start;
		self.gridPage = now + 1;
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
	if (imageLoader.isBookShelf) return;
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
		[self showThumbnail:[controller nowPage]];
	} else {
		switch (sortMode) {
			case 0:
				[controller setSortMode:0 page:0];
				[self showThumbnail:[controller nowPage]];
				break;
			case 1:
				[controller setSortMode:2 page:0];
				[self showThumbnail:[controller nowPage]];
				break;
			case 2:
				[controller setSortMode:3 page:0];
				[self showThumbnail:[controller nowPage]];
				break;
			default:
				[controller goTo:0 array:pathArray];
				[self showThumbnail:[controller nowPage]];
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
