#import "ThumbnailController.h"
#import "Controller.h"
#import "ThumbnailMatrix.h"
#import "COCoverDrawing.h"
#import "COPositionKeyboard.h"
#import "cooViewer-Swift.h"

// A cached bitmap has no authority to select a page. Only the live grid
// attaches a reading position, after checking its generation and ordering.
@interface COThumbnailPage : NSObject
@property (nonatomic, copy) NSString *item;
@property (nonatomic, retain) NSArray *version;
@property (nonatomic, copy) NSArray<NSArray *> *coverVersions;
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
	[_coverVersions release];
	[_bitmap release];
	[super dealloc];
}

+ (instancetype)pageForPosition:(COReadingPosition *)position cellSize:(NSSize)size scale:(CGFloat)scale
						 cached:(COThumbnailPage *)cached priority:(COReadPriority)priority owner:(NSOperation *)owner
{
	if (cached.version) {
		NSNumber *hit = [COImageRequests readWithPriority:priority owner:owner block:^id{
			return @([cached.version isEqual:COFileVersion(position.originalPath)] &&
				(!position.folder || [cached.coverPath isEqual:[position.sequence.loader validatedPreviewPathsAtPath:position.item
					versions:cached.coverVersions limit:1 operation:owner countItems:NO].firstObject]));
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
	page.coverVersions = original.coverVersions;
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
@property (nonatomic, retain) NSImage *image, *pairedImage;
@property (nonatomic, retain) COImageSource *folderCover;
@property (nonatomic, retain) COReadingPosition *position, *pairedPosition;
@property (nonatomic, retain) NSDictionary *bookmark;
@end

@implementation COThumbnailItem
- (void)dealloc
{
	[_image release];
	[_pairedImage release];
	[_folderCover release];
	[_position release];
	[_pairedPosition release];
	[_bookmark release];
	[super dealloc];
}
@end

@interface ThumbnailController ()
// nil follows the current book. A toolbar choice lasts only for this open grid.
@property (nonatomic, copy) NSNumber *spreadOverride;
// Keep the latest movement until the directory has an order and direction.
@property (nonatomic, copy) void (^moveWhenListed)(ThumbnailController *grid);
@end

@implementation ThumbnailController

- (void)dealloc
{
	[wheelTimer invalidate];
	[keyArray release];
	[thumImageArray release];
	[gridRead cancel];
	[gridRead release];
	[thumbnailQueue cancelAllOperations];
	[thumbnailQueue release];
	[self cancelBarPreview];
	[barQueue release];
	[gridPosition release];
	[_spreadOverride release];
	[_moveWhenListed release];
	[positionCells release];
	[pendingItems release];
	[spreadStarts release];
	[super dealloc];
}

// The page bar always follows the reader. Only the panel can be browsing
// the items of a folder over a different, still-live sequence of images.
- (COReadingSequence *)gridSequence { return controller.folderGrid.sequence ?: controller.readingSequence; }
- (int)readerPage { return controller.folderGrid ? controller.folderGrid.anchorPage : controller.nowPage; }
- (int)anchorPage { return controller.folderGrid ? controller.folderGrid.anchorPage : controller.thumbnailAnchorPage; }
- (BOOL)targetsLastPage { return !controller.folderGrid && controller.targetsLastPage; }
- (BOOL)readFromLeft { return controller.folderGrid ? controller.folderGrid.readMode & 1 : controller.readFromLeft; }
- (int)sortMode { return controller.folderGrid ? controller.folderGrid.sortMode : controller.sortMode; }
- (BOOL)sortDescending { return controller.folderGrid ? controller.folderGrid.descending : controller.sortDescending; }

- (NSArray *)availableBookmarks
{
	COFolderGrid *folder = controller.folderGrid;
	return folder ? [COReadingSequence availableBookmarks:folder.bookmarks inItems:folder.sequence.items] : controller.availableBookmarks;
}

// The panel browses this position without committing it to the reader.
- (int)gridPage
{
	return [gridPosition belongsTo:self.gridSequence] ? gridPosition.index + 1 : 0;
}

- (void)setGridPage:(int)page
{
	[gridPosition release];
	gridPosition = [[self.gridSequence positionAtIndex:page - 1] retain];
}

- (BOOL)usesSpreads
{
	if (_spreadOverride) return imageLoader.supportsSpreads && _spreadOverride.boolValue;
	return COReadsSpreads(imageLoader, controller.readMode);
}

- (void)awakeFromNib
{
	bookmarkMode = [[NSUserDefaults standardUserDefaults] boolForKey:@"ThumbnailOnlyBookmark"];	
	if (bookmarkMode) [onlyBookmarkButton setState:NSControlStateValueOn];
	
	fillState = COGridIdle;
	keyArray = nil;
	cellCount = 0;
	now = 0;
	maxCacheCount = 0;
	thumImageArray = [[NSMutableArray allocWithZone:NULL] init];
	
	[panel setBackgroundColor:[NSColor clearColor]];
	[panel setOpaque:NO];
	[panel setTarget:self];
	onlyBookmarkButton.accessibilityLabel = NSLocalizedString(@"AX.BookmarksOnly", @"");
	comicModeButton.accessibilityLabel = NSLocalizedString(@"AX.ShowSpreads", @"");
	for (NSButton *button in nextButton.superview.subviews) {
		if (![button isKindOfClass:NSButton.class]) continue;
		if (button.action == @selector(next:)) button.accessibilityLabel = NSLocalizedString(@"AX.NextThumbnails", @"");
		else if (button.action == @selector(prev:)) button.accessibilityLabel = NSLocalizedString(@"AX.PreviousThumbnails", @"");
		else if (button.action == @selector(performClose:)) button.accessibilityLabel = NSLocalizedString(@"Close Thumbnails", @"");
	}
		
	
	[matrix setIntercellSpacing:NSMakeSize(3,3)];
	
	// The thumbnail toolbar has a dark backdrop in both system appearances.
	sortPopUpButton.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
	NSRect sortFrame = [sortPopUpButton frame];
	NSButton *button = [[[NSButton alloc] initWithFrame:NSMakeRect(sortFrame.origin.x, sortFrame.origin.y, 80, sortFrame.size.height)] autorelease];
	button.appearance = sortPopUpButton.appearance;
	[button setButtonType:NSButtonTypeSwitch];
	[button setControlSize:NSControlSizeSmall];
	[button setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
	[button setTitle:NSLocalizedString(@"Descending", @"")];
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
	// Leave room for the longest sort title beside the localized checkbox.
	// The filename already fits the space up to the first right-aligned tool.
	CGFloat extra = ceil(sortPopUpButton.intrinsicContentSize.width - NSWidth(sortFrame));
	if (extra > 0) {
		for (NSView *tool in sortPopUpButton.superview.subviews) {
			if ((tool.autoresizingMask & NSViewMinXMargin) && NSMaxX(tool.frame) <= NSMinX(sortFrame))
				tool.frame = NSOffsetRect(tool.frame, -extra, 0);
		}
		sortFrame.origin.x -= extra;
		sortFrame.size.width += extra;
	}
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
	NSString *name = imageLoader.isPhotoSequence ? [self.gridSequence positionAtIndex:controller.co_firstImagePageIndex].item.lastPathComponent
		: imageLoader.displayPath.lastPathComponent;
	[nameTextField setParentName:controller.parentBookName currentName:name
		maxWidth:available target:self action:@selector(showParent:)];
	[nameTextField setMenu:[controller openSameFolderMenuItem]];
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
	for (COThumbnailCell *cell in matrix.cells) {
		cell.image = nil;
		cell.folderPreview = nil;
		cell.coverPageCount = 0;
		cell.pairedImage = nil;
		cell.position = nil;
		cell.pairedPosition = nil;
		cell.current = NO;
		cell.bookmarkPage = 0;
		cell.accessibilityLabel = nil;
		cell.title = @"";
		cell.alternateTitle = @"";
		cell.representedObject = nil;
	}
	[matrix resetGridOverlays];
	[matrix setNeedsDisplay:YES];
}

- (unichar)positionLabelForCode:(unsigned short)code
{
	COPositionKeyboard *keyboard = controller.positionKeyboard;
	unichar key = [keyboard characterForCode:code];
	if (!key || [NSCharacterSet.decimalDigitCharacterSet characterIsMember:key]) return 0;
	ViewerActionResolution *binding = [ViewerActionResolver resolveKeyActionWithCharacter:key
		modifier:0 bindings:keyArray ?: @[] readFromLeft:self.readFromLeft surface:InputTriggerKindThumbnail];
	// Default reader display shortcuts yield to a grid position. A navigation
	// command on the same letter must still win, including on non-US layouts.
	if (!binding || (key == 'p' && binding.action == 12) ||
		(key == 'o' && binding.action == 20) || (key == 'l' && binding.action == 34) ||
		(key == 'v' && binding.action == 42)) return key;
	return 0;
}

- (void)refreshPositionKeys
{
	// A layout change updates the legends and conflicts of the displayed
	// cells, even during a fill. Never derive them from the decoding cursor.
	for (NSNumber *code in positionCells)
		positionCells[code].positionKey = [self positionLabelForCode:code.unsignedShortValue];
	[matrix setNeedsDisplay:YES];
	[controller refreshShortcutGuide];
}

- (void)populateShortcutPositions:(ShortcutContext *)context
{
	for (NSInteger row = 0; row < matrix.numberOfRows; ++row) {
		[context beginPositionRow];
		for (NSInteger column = 0; column < matrix.numberOfColumns; ++column) {
			COThumbnailCell *cell = [matrix cellAtRow:row column:column];
			NSNumber *code = cell.positionKey ? [positionCells allKeysForObject:cell].firstObject : nil;
			[context addPositionCode:code.unsignedShortValue character:cell.positionKey visible:code != nil];
		}
	}
}

- (void)assignPositionKeysFrom:(NSInteger)first count:(NSInteger)count current:(NSInteger)current
{
	[self clearPositionKeys];
	if (imageLoader.showsEmptyPlaceholder || count <= 0) {
		[controller refreshShortcutGuide];
		return;
	}
	NSInteger columns = matrix.numberOfColumns;
	NSDictionary *slots = [ViewerThumbnailKeys positionsWithColumns:columns rows:matrix.numberOfRows
		first:first count:count current:current readFromLeft:self.readFromLeft];
	NSMutableDictionary *assigned = [NSMutableDictionary dictionaryWithCapacity:slots.count];
	for (NSNumber *key in slots) {
		NSInteger index = [slots[key] integerValue];
		assigned[key] = [matrix cellAtRow:index / columns column:index % columns];
	}
	positionCells = [assigned copy];
	[self refreshPositionKeys];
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
	gridsToSkip = 0;
	cellCount = 0;
	firstSlot = 0;
	currentSlot = -1;
	fillState = COGridIdle;
	pendingMove = COGridStay;
}

- (void)cancelDeferredMove
{
	pendingMove = COGridStay;
	self.moveWhenListed = nil;
}

- (void)beginGridFill:(COGridFill)state
{
	// Browsing a new grid supersedes both an edge crossing and a book
	// chosen in the previous grid. Merely closing the panel is different.
	[controller cancelPendingNavigation];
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
			? [NSString stringWithFormat:@"%i/%i", nowBookmarkPage, bookmarkGridCount] : NSLocalizedString(@"No Bookmarks", @"");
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
	if (matrix.window) NSAccessibilityPostNotification(matrix, NSAccessibilityLayoutChangedNotification);
	if (move == COGridForward) [self next:nil];
	else if (move == COGridBackward) [self prev:nil];
}

-(void)setImageLoader:(COImageLoader*)loader
{
	self.moveWhenListed = nil;
	if (loader != imageLoader) {
		self.spreadOverride = nil;
		[self cancelBarPreview];
		[self cancelGridFill];
		bookNameNeedsUpdate = YES;
		[thumImageArray removeAllObjects];
	}
	pathArray = [loader pathArray];
	imageLoader = loader;
	[self updateReadingControls];
	self.gridPage = 0;
	if (!hasDisplayedGrid) matrix.selectedShelfPage = 0;
	gridStart = 0;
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
		COReadingPosition *position = [self.gridSequence positionAtIndex:index];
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
	// The page bar has a fixed preview area, independent of the T grid.
	NSSize size = COPageBarPreviewSize;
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
	// AppKit hides this panel while the app is inactive. Only a close or a
	// replacement fill invalidates the generation and its pending selection.
	if (fillState == COGridIdle) return;
	if (incomingPages) { [self renderCell:info pages:incomingPages]; return; }
	BOOL back = [info[@"back"] boolValue];
	int index = fillState == COGridBookmarks ? [info[@"bookmarks"][cellCount][@"page"] intValue] - 1 : now - (back ? 1 : 0);
	COReadingPosition *first = [self.gridSequence positionAtIndex:index];
	if (!first) { [self renderCell:info pages:@{}]; return; }
	COReadingPosition *other = self.usesSpreads ?
		[self.gridSequence positionAtIndex:[ViewerThumbnailMangaLayout pairIndexWithIndex:index back:back]] : nil;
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
				if (generation != gridGeneration) return;
				if (![first belongsTo:self.gridSequence] || !NSEqualSizes(size, matrix.cellSize) ||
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

// Preparation and live cells consume the same pages, including a spread
// attached to a single bookmark. Only the live pass needs the cell object.
static int COReadThumbnailCell(COThumbnailItem *item, int index, int count, BOOL back, BOOL pairs,
		NSImage *(^fetch)(int, NSSize *), BOOL (^canPair)(NSSize, int, BOOL))
{
	NSSize size;
	NSImage *first = fetch(index, &size);
	item.image = first;
	if (!first || !pairs || [ViewerThumbnailMangaLayout isAtBoundaryWithIndex:index back:back count:count] ||
		!canPair(size, index + 1, back)) return index;
	int next = [ViewerThumbnailMangaLayout pairIndexWithIndex:index back:back];
	NSImage *other = fetch(next, &size);
	if (!other || !canPair(size, [ViewerThumbnailMangaLayout smallCheckPageWithIndex:index back:back], !back)) return index;
	item.pairedImage = back ? first : other;
	if (back) item.image = other;
	return next;
}

static NSUInteger COInitialBookmarkIndex(NSArray *bookmarks, int page, BOOL ending)
{
	if (ending && bookmarks.count) return bookmarks.count - 1;
	if (page <= 1) return 0;
	NSUInteger index = [bookmarks indexOfObjectPassingTest:^BOOL(NSDictionary *mark, NSUInteger i, BOOL *stop) {
		return [mark[@"page"] intValue] == page;
	}];
	return index == NSNotFound ? 0 : index;
}

- (COImageSource *)preparedCoverForPosition:(COReadingPosition *)position
{
	if (!position.folder) return nil;
	COThumbnailPage *page = preparedPages[position.item];
	return [COImageSource folderCover:page.bitmap path:page.coverPath];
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

- (BOOL)bookmarksOnly { return bookmarkMode; }

- (BOOL)awaitingFolderItems { return !imageLoader && controller.isOpeningBook; }

- (void)prepareFolderGrid
{
	[self setImageLoader:nil];
	[self prepareThumbnailPanel];
}

- (void)displayFolderGrid
{
	void (^move)(ThumbnailController *) = [[_moveWhenListed copy] autorelease];
	[self setImageLoader:self.gridSequence.loader];
	[self updateBookName];
	if (bookmarkMode) {
		[self beginGridFill:COGridBookmarks];
		self.gridPage = self.anchorPage;
		[self fillBookmarkGrid:@YES];
	} else [self browsePage:self.anchorPage endingAtPage:self.targetsLastPage];
	if (move) move(self);
}

-(void)showBookmarkThumbnail
{
	[self prepareThumbnailPanel];
	nowBookmarkPage = 1;
	[self scheduleBookmarkGridAroundPage:self.anchorPage opening:YES];
}

- (void)setBookmarkImageCellsAroundPage:(int)page
{
	[self scheduleBookmarkGridAroundPage:page opening:NO];
}

- (void)scheduleBookmarkGridAroundPage:(int)page opening:(BOOL)opening
{
	[self beginGridFill:COGridBookmarks];
	self.gridPage = page;
	if (incomingPages) [self fillBookmarkGrid:@(opening)];
	else [self performSelector:@selector(fillBookmarkGrid:) withObject:@(opening) afterDelay:0.001];
}

- (void)fillBookmarkGrid:(NSNumber *)opening
{
	[self fillBookmarkGridOpening:opening.boolValue bookmarks:self.availableBookmarks];
}

- (void)fillBookmarkGridOpening:(BOOL)opening bookmarks:(NSArray *)bookmarks
{
	if (fillState != COGridBookmarks) return;
	
	int all = (int)[(NSMatrix*)matrix numberOfColumns]*(int)[matrix numberOfRows];
	// Keep the page number and name together throughout this asynchronous fill.
	if (!bookmarks.count || all <= 0) {
		nowBookmarkPage = 1;
		bookmarkGridCount = 0;
		[self finishGridFill];
		return;
	}
	bookmarkGridCount = 1 + ((int)bookmarks.count - 1) / all;
	int anchor = self.gridPage;
	if (opening) {
		NSUInteger index = COInitialBookmarkIndex(bookmarks, anchor, self.targetsLastPage);
		anchor = [bookmarks[index][@"page"] intValue];
		nowBookmarkPage = (int)(index / all) + 1;
	} else if (anchor) {
		NSUInteger index = [bookmarks indexOfObjectPassingTest:^BOOL(NSDictionary *mark, NSUInteger i, BOOL *stop) {
			return [mark[@"page"] intValue] == anchor;
		}];
		if (index != NSNotFound) nowBookmarkPage = (int)(index / all) + 1;
	}
	if (nowBookmarkPage > bookmarkGridCount) nowBookmarkPage = 1;
	if (nowBookmarkPage < 1) nowBookmarkPage = bookmarkGridCount;
	NSUInteger start = (nowBookmarkPage - 1) * all;
	NSUInteger count = MIN((NSUInteger)all, bookmarks.count - start);
	NSUInteger current = 0;
	for (NSUInteger i = 0; i < count; i++) {
		if ([bookmarks[start + i][@"page"] intValue] == (anchor ?: self.readerPage)) current = i;
	}
	self.gridPage = [bookmarks[start + current][@"page"] intValue];
	currentSlot = current;
	if (!pendingItems) [self displayGridDetailsForCells:count endingAt:0];
	
	int rowCount = 0;
	int colCount = 0;
	
	if (!self.readFromLeft) {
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
																readFromLeft:self.readFromLeft];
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
- (void)refreshReadingSettings
{
	if (!self.isVisible || !imageLoader) return;
	int page = self.gridPage;
	if (!page) {
		// After a reorder the item survives, but its old spread does not.
		NSUInteger index = gridPosition ? [self.gridSequence.items indexOfObject:gridPosition.item] : NSNotFound;
		page = index == NSNotFound ? self.anchorPage : (int)index + 1;
		gridEndsAtAnchor = index == NSNotFound && self.targetsLastPage;
	}
	[self refreshGridAtPage:page];
}

- (void)refreshGridAtPage:(int)page
{
	[self updateReadingControls];
	if (bookmarkMode) [self setBookmarkImageCellsAroundPage:page];
	else [self browsePage:page endingAtPage:gridEndsAtAnchor];
}

- (void)updateReadingControls
{
	// Reordering, a different book or a pairing change starts a new layout.
	[spreadStarts removeAllObjects];
	if (_spreadOverride && _spreadOverride.boolValue == controller.readsSpreads) self.spreadOverride = nil;
	comicModeButton.enabled = imageLoader.supportsSpreads;
	comicModeButton.state = self.usesSpreads ? NSControlStateValueOn : NSControlStateValueOff;
	BOOL shuffled = self.sortMode == 1;
	BOOL available = imageLoader && !imageLoader.showsEmptyPlaceholder;
	sortPopUpButton.enabled = available;
	sortDescendingButton.enabled = available && !shuffled;
	[sortPopUpButton.menu itemWithTag:0].title = imageLoader.canSortByDate ?
		NSLocalizedString(@"Name", @"") : NSLocalizedString(@"Page Order", @"");
	[sortPopUpButton.menu itemWithTag:2].hidden = !imageLoader.canSortByDate;
	[sortPopUpButton.menu itemWithTag:3].hidden = !imageLoader.canSortByDate;
	[sortPopUpButton selectItemWithTag:self.sortMode];
	sortDescendingButton.state = !shuffled && self.sortDescending ? NSControlStateValueOn : NSControlStateValueOff;
}

// Prepare only the first viewport. It is independent of the current matrix,
// so reversing direction or dismissing the panel can still act on that matrix.
- (NSOperation *)prepareGridFor:(COReadingSequence *)sequence presentation:(COBookPresentation *)presentation
					  bookmarks:(NSArray<NSDictionary *> *)targets fromEnd:(BOOL)back canPair:(BOOL (^)(NSSize, int, BOOL))canPair
{
	int capacity = MAX(1, (int)(matrix.numberOfColumns * matrix.numberOfRows));
	NSSize size = matrix.cellSize;
	CGFloat scale = COThumbnailScale();
	BOOL bookmarks = bookmarkMode;
	// A sibling's first grid must agree with its reader before the loader is published.
	BOOL spreads = COReadsSpreads(sequence.loader, presentation.readMode);
	BOOL reverse = !bookmarks && spreads && back;
	int start = spreads ? presentation.anchor : presentation.anchor / capacity * capacity;
	NSBlockOperation *read = [sequence.loader.requests newPreviewOperation];
	__block NSOperation *owner = read;
	[read addExecutionBlock:^{
		@autoreleasepool {
			NSMutableDictionary *pages = [NSMutableDictionary dictionary];
			NSImage *(^fetch)(int, NSSize *) = ^NSImage *(int index, NSSize *originalSize) {
				COReadingPosition *position = [sequence positionAtIndex:index];
				if (!position || owner.cancelled) return nil;
				COThumbnailPage *page = pages[position.item];
				if (!page) {
					page = [COThumbnailPage pageForPosition:position cellSize:size scale:scale
						cached:nil priority:COReadVisible owner:owner];
					pages[position.item] = page;
				}
				*originalSize = page.originalSize;
				return page.bitmap;
			};
			NSArray *marks = bookmarks ? [COReadingSequence availableBookmarks:targets inItems:sequence.items] : nil;
			NSUInteger firstMark = bookmarks ? COInitialBookmarkIndex(marks, presentation.anchor + 1, back) / capacity * capacity : 0;
			int index = start, count = (int)sequence.items.count;
			for (int cell = 0; cell < capacity && !owner.cancelled; ++cell) {
				if (bookmarks) {
					if (firstMark + cell >= marks.count) break;
					index = [marks[firstMark + cell][@"page"] intValue] - 1;
				}
				if (index < 0 || index >= count) break;
				index = COReadThumbnailCell(nil, index, count, reverse, spreads, fetch, canPair) + (reverse ? -1 : 1);
			}
			presentation.grid = pages;
		}
	}];
	return [read autorelease];
}

- (void)showThumbnail:(int)page prepared:(NSDictionary<NSString *, COThumbnailPage *> *)pages
{
	// Use the normal cell layout, labels and key mapping without another disk pass.
	incomingPages = pages;
	for (COThumbnailPage *item in pages.allValues) [self cachePage:item];
	[self showThumbnail:page];
	incomingPages = nil;
}

- (void)showThumbnail:(int)nowPage
{
	[self updateReadingControls];
	if (bookmarkMode) {
		[self showBookmarkThumbnail];
		return;
	}
	[self prepareThumbnailPanel];
	[self browsePage:nowPage endingAtPage:nowPage == (int)pathArray.count && self.targetsLastPage];
}

- (void)browsePage:(int)page endingAtPage:(BOOL)ending
{
	int all = MAX(1, (int)(matrix.numberOfColumns * matrix.numberOfRows));
	int index = MAX(0, MIN(page - 1, (int)pathArray.count - 1));
	self.gridPage = index + 1;
	now = self.usesSpreads ? index + (ending ? 1 : 0) : (index / all) * all;
	[self setImageCells:ending];
}

-(void)setImageCells:(BOOL)back
{
	[self setImageCells:back skipping:0];
}

- (void)setImageCells:(BOOL)back skipping:(int)skip
{
	[self beginGridFill:COGridPages];
	gridsToSkip = skip;
	if (skip && !pendingItems) pendingItems = [NSMutableArray new];
	// A grid reached backwards pairs the anchor with the preceding page.
	// Keep that edge even while temporarily showing individual pages.
	gridEndsAtAnchor = back;
	gridStart = now;
	if (!self.usesSpreads) {
		int capacity = (int)(matrix.numberOfColumns * matrix.numberOfRows);
		int selected = self.gridPage ?: self.readerPage;
		if (selected <= now || selected > now + capacity) {
			int current = self.readerPage;
			selected = current > now && current <= now + capacity ? current : now + 1;
		}
		self.gridPage = selected;
	} else if (!self.gridPage) self.gridPage = self.readerPage;
	if (incomingPages) [self fillPageGrid];
	else [self performSelector:@selector(fillPageGrid) withObject:nil afterDelay:0.001];
}

- (void)fillPageGrid
{
	if (fillState != COGridPages) return;
	int columns = (int)matrix.numberOfColumns, rows = (int)matrix.numberOfRows;
	if (columns < 1 || rows < 1 || !pathArray.count) {
		[self cancelGridFill];
		return;
	}
	BOOL back = self.usesSpreads && gridEndsAtAnchor;
	now = MAX(back ? 1 : 0, MIN(now, (int)pathArray.count - (back ? 0 : 1)));
	gridStart = now;
	if (!self.usesSpreads) {
		currentSlot = (self.gridPage ?: self.readerPage) - 1 - now;
		if (!pendingItems) {
			int end = MIN((int)pathArray.count, now + rows * columns);
			[self displayGridDetailsForCells:end - now endingAt:end];
		}
	}
	[self prepareCell:@{@"rowCount": @(back ? rows - 1 : 0),
		@"colCount": @(self.readFromLeft != back ? 0 : columns - 1),
		@"back": @(back), @"end": @(now)}];
}

- (void)rememberForwardGridBoundary
{
	// Only a forward pass starting at a known boundary can extend the
	// prefix used by 0…9. A reverse grid may have different pairings.
	if (!spreadStarts) spreadStarts = [NSMutableArray new];
	if (!spreadStarts.count) [spreadStarts addObject:@0];
	NSUInteger i = [spreadStarts indexOfObject:@(gridStart)];
	if (i != NSNotFound && i < 9) {
		if (i + 1 < spreadStarts.count && spreadStarts[i + 1].intValue != now)
			[spreadStarts removeObjectsInRange:NSMakeRange(i + 1, spreadStarts.count - i - 1)];
		if (i + 1 == spreadStarts.count && now < pathArray.count) [spreadStarts addObject:@(now)];
	}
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
		columns:(int)matrix.numberOfColumns rows:(int)matrix.numberOfRows back:back readFromLeft:self.readFromLeft];
	if (step.done || (back ? now <= 0 : now >= pathArray.count)) {
		if (back) {
			now = [info[@"end"] intValue];
			firstSlot = matrix.numberOfColumns * matrix.numberOfRows - cellCount;
		} else if (self.usesSpreads) {
			[self rememberForwardGridBoundary];
			if (gridsToSkip && now < pathArray.count) {
				// Keep the same cancellable read. Only its destination is published.
				--gridsToSkip;
				[pendingItems removeAllObjects];
				cellCount = 0;
				currentSlot = -1;
				if (!gridsToSkip) self.gridPage = now + 1;
				[self fillPageGrid];
				return;
			}
			if (gridsToSkip) {
				// An ordinal beyond the end selects the last actual grid.
				self.gridPage = gridStart + 1;
				currentSlot = 0;
				gridsToSkip = 0;
			}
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
	if (fillState == COGridIdle && ![panel isVisible]) return;
	int index = now;
	COThumbnailItem *item = [[[COThumbnailItem alloc] init] autorelease];
	item.row = row;
	item.column = col;
	item.bookmark = bookmark;
	now = COReadThumbnailCell(item, index, (int)pathArray.count, back, self.usesSpreads,
		^NSImage *(int page, NSSize *size) { return [self loadImage:page originalSize:size]; },
		^BOOL(NSSize size, int page, BOOL previous) { return [controller canPairSize:size page:page withPrevious:previous]; });
	item.firstIndex = MIN(index, now);
	item.lastIndex = MAX(index, now);
	if (item.image) {
		item.position = [[self.gridSequence positionAtIndex:item.firstIndex] positionForImage:item.image];
		item.folderCover = [self preparedCoverForPosition:item.position];
		if (item.pairedImage) item.pairedPosition = [[self.gridSequence positionAtIndex:item.lastIndex] positionForImage:item.pairedImage];
	}
	if (self.usesSpreads && fillState == COGridPages) {
		int page = (self.gridPage ?: self.readerPage) - 1;
		if (page >= item.firstIndex && page <= item.lastIndex) {
			currentSlot = row * matrix.numberOfColumns + (self.readFromLeft ? col : matrix.numberOfColumns - 1 - col);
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

// A slot has one key and one caption. Photos only identify their
// containing section when the directory is being read continuously.
- (NSString *)thumbnailNameAtIndex:(int)index
{
	return [imageLoader isCoverAtIndex:index] ? [pathArray[index] lastPathComponent] : [imageLoader sectionAtIndex:index];
}

static NSString *COThumbnailLabel(COThumbnailItem *item, NSString *firstMark, NSString *lastMark)
{
	NSString *label = COPageAccessibilityLabel(item.position, item.pairedPosition);
	if (!label) return nil;
	int first = item.firstIndex + 1, last = item.lastIndex + 1;
	if (firstMark) {
		label = first == last ? [NSString stringWithFormat:NSLocalizedString(@"AX.Bookmark", @""), label, firstMark] :
			[NSString stringWithFormat:NSLocalizedString(@"AX.PageBookmark", @""), label, first, firstMark];
	}
	if (lastMark) label = [NSString stringWithFormat:NSLocalizedString(@"AX.PageBookmark", @""), label, last, lastMark];
	return label;
}

- (void)displayThumbnailItem:(COThumbnailItem *)item
{
	int row = item.row, col = item.column;
	int first = item.firstIndex, last = item.lastIndex;
	BOOL paired = first != last;
	BOOL left = self.readFromLeft;
	NSString *string = [imageLoader itemNameAtIndex:first].lastPathComponent;
	NSString *title = [self thumbnailNameAtIndex:first];
	if (paired) {
		NSString *otherName = [imageLoader itemNameAtIndex:last].lastPathComponent;
		string = [NSString stringWithFormat:@"%@ | %@", left ? string : otherName, left ? otherName : string];
	}
	NSString *firstMark = nil, *lastMark = nil;
	if (item.bookmark) {
		firstMark = item.bookmark[@"name"] ?: @"";
	} else {
		for (NSDictionary *mark in (controller.folderGrid.bookmarks ?: controller.bookmarkArray)) {
			int page = [mark[@"page"] intValue] - 1;
			if (page != first && !(paired && page == last)) continue;
			if (![COReadingSequence bookmark:mark belongsToItems:self.gridSequence.items]) continue;
			if (page == first) firstMark = mark[@"name"] ?: @"";
			else lastMark = mark[@"name"] ?: @"";
			if (firstMark && (!paired || lastMark)) break;
		}
	}
	if (lastMark) {
		[matrix setBookmarkIconAtRow:row column:col left:!left];
		string = [NSString stringWithFormat:@"%@\n%@", lastMark, string];
	}
	if (firstMark) {
		[matrix setBookmarkIconAtRow:row column:col left:left];
		string = [NSString stringWithFormat:@"%@\n%@", firstMark, string];
	}
	COThumbnailCell *cell = [matrix cellAtRow:row column:col];
	cell.bookmarkPage = firstMark ? first + 1 : (lastMark ? last + 1 : 0);
	int selected = self.gridPage ?: self.readerPage;
	cell.current = item.position && (selected == first + 1 || (!item.bookmark && paired && selected == last + 1));
	cell.accessibilityLabel = COThumbnailLabel(item, firstMark, lastMark);
	cell.title = title ?: @"";
	cell.readFromLeft = left;
	cell.position = item.position;
	cell.pairedPosition = item.pairedPosition;
	cell.folderPreview = item.position.folder ? [controller folderPreviewAtIndex:first inView:matrix cover:item.folderCover] : nil;
	cell.coverPageCount = item.position.cover ? [imageLoader coverPageCountAtIndex:first] : 0;
	cell.image = item.image;
	cell.pairedImage = item.pairedImage;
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
- (void)applyRows:(int)rows columns:(int)columns
{
	// The panel may have paged independently of the reader. Anchor the
	// replacement grid on that item, including in a filtered bookmark list.
	BOOL visible = self.isVisible;
	int page = self.gridPage ?: self.readerPage;
	[self resetMatrixWithRows:rows columns:columns];
	if (visible && imageLoader) [self refreshGridAtPage:page];
}

-(void)clearCell
{
	[self resetMatrixWithRows:(int)matrix.numberOfRows columns:(int)matrix.numberOfColumns];
	gridStart = 0;
	cellCount = 0;
	now = 0;
}

- (void)resetMatrixWithRows:(int)rows columns:(int)columns
{
	[spreadStarts removeAllObjects];
	[wheelTimer invalidate];
	wheelTimer = nil;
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
	while (matrix.numberOfRows) [matrix removeRow:0];
	
	[panel setFrame:[[NSScreen mainScreen] frame] display:NO];
	[matrix renewRows:rows columns:columns];
	
	NSRect rect = [matrix frame];
	[matrix sizeToFit];
	[matrix setFrame:rect];
}





#pragma mark -
// Closing the grid inside a click's tracking loop can leave no key window; macOS then activates another app.
- (void)panelDidClose
{
	self.spreadOverride = nil;
	[controller cancelNavigationFrom:COInputThumbnails];
	if (imageLoader != controller.readingSequence.loader) [self setImageLoader:controller.readingSequence.loader];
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
	if (anItem.action == @selector(sort:)) {
		return sortPopUpButton.enabled && !anItem.hidden;
	} else if (anItem.tag == COThumbnailToggleSpread) {
		BOOL enabled = self.usesSpreads && controller.readsSpreads && pathArray.count > 1;
		COThumbnailCell *cell = [matrix cellForContextItem:anItem];
		enabled = enabled && [self canSelectCell:cell];
		if (enabled && !cell.paired)
			enabled = [cell.position.sequence canStartSpreadAtIndex:MIN(cell.position.index, (int)pathArray.count - 2)];
		if (!enabled) {
			anItem.title = NSLocalizedString(@"Toggle Spread", @"");
		} else if (cell.paired) {
			anItem.title = NSLocalizedString(@"Show This Page Alone", @"");
		} else if (cell.position.index + 1 >= (int)pathArray.count) {
			anItem.title = NSLocalizedString(@"Pair with Previous Page", @"");
		} else {
			anItem.title = NSLocalizedString(@"Pair with Next Page", @"");
		}
		return enabled;
	}
	return anItem.action != @selector(contextAction:) || [self canSelectCell:[matrix cellForContextItem:anItem]];
}
#pragma mark -
#pragma mark action
// During a swap the visible indexes may still belong to the previous book
// or sort order. A click and a position key must use the same mapping.
- (BOOL)canSelectDisplayedItem
{
	return imageLoader && !pendingItems && !imageLoader.showsEmptyPlaceholder && [panel isVisible];
}

- (BOOL)canSelectCell:(COThumbnailCell *)cell
{
	NSInteger row, column;
	return self.canSelectDisplayedItem && cell.hasPage && [cell.position belongsTo:self.gridSequence] &&
		(!cell.paired || [cell.pairedPosition belongsTo:self.gridSequence]) &&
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
	item.pairedImage = cell.pairedImage;
	[self displayThumbnailItem:item];
	if (matrix.window) NSAccessibilityPostNotification(matrix, NSAccessibilityLayoutChangedNotification);
}

- (NSUndoManager *)bookmarkUndoManager { return controller.folderGrid.undoManager ?: controller.bookmarkUndoManager; }

- (void)refreshBookmarkIndicators
{
	if (bookmarkMode) {
		[self setBookmarkImageCellsAroundPage:self.gridPage];
		return;
	}
	for (COThumbnailCell *cell in matrix.cells) {
		NSInteger row, column;
		if (![cell.position belongsTo:self.gridSequence] || ![matrix getRow:&row column:&column ofCell:cell]) continue;
		[matrix removeBookmarkIconAtRow:(int)row column:(int)column];
		[self refreshBookmarkForCell:cell row:(int)row column:(int)column];
	}
}

// The reader commits a pairing only after both pages are ready. The grid
// may have moved in the meantime, or the new pair may cross its first edge.
- (void)didChangePairingInRange:(NSRange)pages
{
	[spreadStarts removeAllObjects];
	if (!self.usesSpreads || !self.canSelectDisplayedItem || controller.isOpeningBook) return;
	NSUInteger first = NSNotFound;
	BOOL affected = NO;
	for (COThumbnailCell *cell in matrix.cells) {
		if (![cell.position belongsTo:self.gridSequence]) continue;
		first = MIN(first, cell.position.index);
		if (NSIntersectionRange(pages, NSMakeRange(cell.position.index, cell.paired ? 2 : 1)).length)
			affected = YES;
	}
	if (!affected) return;
	if (bookmarkMode) [self setBookmarkImageCellsAroundPage:self.gridPage];
	else [self showThumbnail:(int)MIN(first, pages.location) + 1];
}

-(IBAction)contextAction:(id)sender
{
	COThumbnailCell *lastCell = [matrix cellForContextItem:sender];
	NSInteger tmprow, tmpcol;
	if (![self canSelectCell:lastCell] || ![matrix getRow:&tmprow column:&tmpcol ofCell:lastCell]) return;
	int row = (int)tmprow, col = (int)tmpcol;
	switch ([sender tag]) {
		case COThumbnailRemoveBookmark:
			if (!lastCell.bookmarkPage || ![controller removeBookmarkWithPage:lastCell.bookmarkPage folder:controller.folderGrid]) return;
			[matrix removeBookmarkIconAtRow:row column:col];
			if (bookmarkMode) [self showBookmarkThumbnail];
			else [self refreshBookmarkForCell:lastCell row:row column:col];
			break;
		case COThumbnailAddBookmark:
			if (lastCell.bookmarkPage) return;
			[controller addBookmarkWithPage:lastCell.position.index + 1 folder:controller.folderGrid];
			[self refreshBookmarkForCell:lastCell row:row column:col];
			break;
		case COThumbnailToggleSpread:
			if (!self.usesSpreads || !controller.readsSpreads) return;
			if (lastCell.paired) [controller switchSingleWithPage:lastCell.position.index + 1];
			else [controller switchBindWithPage:lastCell.position.index + 1];
			break;
		case COThumbnailReveal:
			[controller revealPosition:lastCell.position];
			[panel performClose:self];
			break;
	}
}


// Fixed-size grids advance as soon as input arrives. The decoding cursor
// can still be anywhere in the previous grid while the new fill is pending.
- (void)moveGridWithCommand:(COViewerCommand *)command
{
	if (![panel isVisible]) return;
	int capacity = (int)(matrix.numberOfColumns * matrix.numberOfRows);
	int count = (int)pathArray.count;
	if (capacity < 1 || !count) return;
	BOOL forward = command.action == 0;
	BOOL spreads = !bookmarkMode && self.usesSpreads;
	COGridMove intent = forward ? COGridForward : COGridBackward;
	// A partially decoded spread has no known end yet.
	if (command.state == COCommandWaiting) { pendingMove = intent; return; }
	// One validation pass supplies both the limits and this exact grid.
	NSArray *bookmarks = bookmarkMode ? self.availableBookmarks : nil;
	if (bookmarkMode) count = (int)bookmarks.count;
	int first = bookmarkMode ? (nowBookmarkPage - 1) * capacity : gridStart;
	first = MAX(0, MIN(first, count));
	int end = spreads ? now : MIN(first + capacity, count);
	COReadingStep step = [controller stepFromRange:NSMakeRange(first, end - first) count:count forward:forward];
	if (step.kind == COStay) return;
	if (step.kind == COMoveToSibling) {
		// Do not leave until the last grid is complete. A later input can
		// replace this intent or dispose of the whole fill.
		if (fillState != COGridIdle) { pendingMove = intent; return; }
		[controller crossBoundary:step from:COInputThumbnails scrollToEnd:NO];
		return;
	}
	if (spreads) {
		[self browsePage:step.index + 1 endingAtPage:!forward];
	} else if (bookmarkMode) {
		nowBookmarkPage = step.index / capacity + 1;
		[self beginGridFill:COGridBookmarks];
		self.gridPage = 0;
		[self fillBookmarkGridOpening:NO bookmarks:bookmarks];
	} else {
		now = step.index / capacity * capacity;
		[self setImageCells:NO];
	}
}

- (IBAction)next:(id)sender { [self performGridAction:0 repeating:NO]; }
- (IBAction)prev:(id)sender { [self performGridAction:1 repeating:NO]; }


- (void)imageSelected:(id)sender
{
	COThumbnailCell *cell = [sender keyCell];
	if (matrix.pressedPosition && matrix.pressedPosition != cell.position) return;
	[self showPageInCell:cell];
}

- (BOOL)showPageInCell:(COThumbnailCell *)cell
{
	if (![self canSelectCell:cell]) return NO;
	[controller readThumbnail:cell.position pairedWith:cell.pairedPosition];
	[panel performClose:self];
	return YES;
}

- (BOOL)openCell:(COThumbnailCell *)cell
{
	if (!cell.position.cover) return [self showPageInCell:cell];
	return [self canSelectCell:cell] && [controller openPosition:cell.position restorePage:cell.position.index];
}

- (COReadingPosition *)selectedOpenPosition
{
	int page = imageLoader.isBookShelf ? matrix.selectedShelfPage : self.gridPage;
	if (!page || !self.canSelectDisplayedItem) return nil;
	for (COThumbnailCell *cell in matrix.cells) {
		if (![self canSelectCell:cell]) continue;
		if (cell.position.index + 1 == page && cell.position.openPath) return cell.position;
		if (cell.pairedPosition.index + 1 == page && cell.pairedPosition.openPath) return cell.pairedPosition;
	}
	return nil;
}

- (BOOL)canMoveBetweenSections { return !bookmarkMode && self.gridPage && self.gridSequence.hasMultipleFolders; }
- (BOOL)awaitingGridRange { return !bookmarkMode && self.usesSpreads && fillState != COGridIdle; }

- (void)co_performThumbnailKeyAction:(unichar)character modifier:(int)cMod repeating:(BOOL)repeating
{
	if ((character == NSCarriageReturnCharacter || character == NSEnterCharacter) &&
		(cMod == 0 || cMod == COKeyModifierNumeric) && (imageLoader.isBookShelf || self.selectedOpenPosition)) {
		if (!repeating) [self performGridAction:COViewerOpenSelectedItem repeating:NO];
		return;
	}
	ViewerActionResolution *binding = [ViewerActionResolver resolveKeyActionWithCharacter:character
		modifier:cMod bindings:keyArray ?: @[] readFromLeft:self.readFromLeft surface:InputTriggerKindThumbnail];
	if ([ViewerActionResolver selectsGridNumber:character modifier:cMod hasBinding:binding != nil]) {
		[self browseGridAtOrdinal:character - '0'];
		return;
	}
	if (!binding.executable) return;
	// A folder can have the opposite direction to the pages underneath.
	if (self.awaitingFolderItems && !repeating &&
		(binding.action == 0 || binding.action == 1 || binding.action == 4 || binding.action == 5 || binding.action == 19)) {
		self.moveWhenListed = ^(ThumbnailController *grid) {
			[grid co_performThumbnailKeyAction:character modifier:cMod repeating:NO];
		};
		return;
	}
	[self performGridAction:binding.action repeating:repeating];
}

- (BOOL)canPerformGridAction:(NSInteger)action
{
	return [controller commandForAction:(int)action grid:self].state != COCommandUnavailable;
}

- (void)performGridAction:(NSInteger)action repeating:(BOOL)repeating
{
	COViewerCommand *command = [controller commandForAction:(int)action grid:self];
	if (command.state == COCommandUnavailable) return;
	action = command.action;
	if (repeating && (action == 18 || action == 19 || COIsBookNavigation(action))) return;
	if (!imageLoader && action != 18) {
		if (!repeating && self.awaitingFolderItems && action != COViewerOpenSelectedItem)
			self.moveWhenListed = ^(ThumbnailController *grid) { [grid performGridAction:action repeating:NO]; };
		return;
	}
	// A held key can advance again after the current grid is complete.
	// Independent presses still move the requested position immediately.
	if (repeating && fillState != COGridIdle && (action == 0 || action == 1)) return;
	if (COIsBookNavigation(action)) {
		BOOL accepted = [controller performNavigationCommand:command];
		if (accepted && action == COViewerOpenSelectedItem && imageLoader.isBookShelf && !command.position.cover)
			[panel performClose:self];
		return;
	}
	if (action == 19) {
		if (controller.folderGrid) [controller changeFolderGridDirection:!self.readFromLeft];
		else [controller co_performChangeReadMode];
		return;
	}
	switch (action) {
		case 0: case 1: [self moveGridWithCommand:command]; break;
		case 4: case 5: {
			BOOL last = action == 4;
			if (bookmarkMode) {
				int target = last ? MAX(1, bookmarkGridCount) : 1;
				nowBookmarkPage = target;
				[self setBookmarkImageCellsAroundPage:0];
			} else {
				int target = last ? (int)pathArray.count : 1;
				[self browsePage:target endingAtPage:last];
			}
			break;
		}
		case 35: case 36: {
			int page = self.gridPage;
			int index = action == 35 ? [imageLoader nextFolder:page] : [imageLoader prevFolder:page];
			[self browsePage:index + 1 endingAtPage:NO];
			break;
		}
		case 18:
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

- (void)browseGridAtOrdinal:(int)ordinal
{
	if (!imageLoader) {
		if (self.awaitingFolderItems)
			self.moveWhenListed = ^(ThumbnailController *grid) { [grid browseGridAtOrdinal:ordinal]; };
		return;
	}
	if (bookmarkMode) {
		nowBookmarkPage = MIN(ordinal + 1, MAX(1, bookmarkGridCount));
		[self setBookmarkImageCellsAroundPage:0];
		return;
	}
	int skip = 0;
	if (self.usesSpreads) {
		int known = MIN(ordinal, MAX(0, (int)spreadStarts.count - 1));
		now = known ? spreadStarts[known].intValue : 0;
		skip = ordinal - known;
	} else {
		int capacity = MAX(1, (int)(matrix.numberOfRows * matrix.numberOfColumns));
		now = MIN(ordinal, MAX(0, (int)pathArray.count - 1) / capacity) * capacity;
	}
	if (!skip) self.gridPage = now + 1;
	[self setImageCells:NO skipping:skip];
}

- (void)endKeyPress:(NSEvent *)event { [controller endKeyPress:event]; }
- (void)endKeyRepeats { [controller endKeyRepeats]; }

-(void)action:(NSEvent*)event
{
	if (![controller acceptKeyEvent:event surface:COInputThumbnails]) return;
	NSString *string = [event charactersIgnoringModifiers];
	if (!string.length) return;
	unichar character = [string characterAtIndex:0];
	unsigned int cMod = [ViewerActionResolver keyboardMask:event.modifierFlags code:character];

	if (character == 0x1B) {
		/*esc*/
		[panel performClose:self];

	} else {
		COThumbnailCell *cell = cMod == 0 ? positionCells[@(event.keyCode)] : nil;
		if (cell.positionKey) {
			if (!event.isARepeat) [self openCell:cell];
			return;
		}
		if (cMod == COKeyModifierCommand && character == 'w') {
			[panel performClose:self];
			return;
		}
		character = [ViewerActionResolver keyboardCode:character surface:InputTriggerKindThumbnail];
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
	__weak ThumbnailController *weakSelf = self;
	wheelTimer = [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *timer) {
		ThumbnailController *grid = weakSelf;
		if (!grid || grid->wheelTimer != timer) return;
		grid->wheelTimer = nil;
		if (delta < 0) [grid next:nil];
		else [grid prev:nil];
	}];
}

- (void)setPageKey:(NSArray*)array
{
	if (keyArray != array) {
		[keyArray release];
		keyArray = [array retain];
	}
	[self refreshPositionKeys];
}


-(IBAction)onlyBookmark:(id)sender
{
	if ([sender state] == NSControlStateValueOn) {
		bookmarkMode = YES;
		[self showBookmarkThumbnail];
	} else {
		bookmarkMode = NO;
		[self showThumbnail:self.anchorPage];
	}
	[[NSUserDefaults standardUserDefaults] setBool:bookmarkMode forKey:@"ThumbnailOnlyBookmark"];
}
-(IBAction)comicMode:(id)sender
{
	if (!imageLoader.supportsSpreads) return;
	self.spreadOverride = @([sender state] == NSControlStateValueOn);
	[self refreshReadingSettings];
}

#pragma mark sort
-(IBAction)sort:(id)sender
{
	NSMenuItem *item = sender == sortPopUpButton ? sortPopUpButton.selectedItem : sender;
	if (item.menu != sortPopUpButton.menu || item.hidden || !sortPopUpButton.enabled) return;
	if (item.tag != 1 && item.tag == self.sortMode) return;
	[controller changeSortModeMenu:item];
}

-(IBAction)sortDescending:(id)sender
{
	if (self.sortMode == 1) return;
	BOOL descending = [sender state] == NSControlStateValueOn;
	if (controller.folderGrid) [controller sortFolderGrid:self.sortMode descending:descending remember:YES];
	else [controller setSortDescending:descending page:0];
}
@end
