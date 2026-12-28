#import "ThumbnailController.h"
#import "ThumbnailPanel.h"
#import "COFolderThumbnailLayout.h"
#import "ThumbnailMatrix.h"
#import "COCoverDrawing.h"
#import "COSavedSearch.h"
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
@property (nonatomic) int firstIndex, lastIndex;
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
@property (nonatomic, readwrite) BOOL editingReadingFilter;
@property (nonatomic) BOOL controlsVisible;
@property (nonatomic, assign) NSButton *filterButton, *clearFilterButton;
@property (nonatomic, retain) COFolderThumbnailLayout *folderLayout, *documentLayout;
@property (nonatomic, retain) COFolderThumbnailBatch *folderBatch;
// nil follows the current book. A toolbar choice lasts only for this open grid.
@property (nonatomic, copy) NSNumber *spreadOverride;
// Keep the latest movement until the directory has an order and direction.
@property (nonatomic, copy) void (^moveWhenListed)(ThumbnailController *grid);
@end

@implementation ThumbnailController
@synthesize gridGeneration;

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
	[_folderLayout release];
	[_documentLayout release];
	[_folderBatch release];
	[_spreadOverride release];
	[_moveWhenListed release];
	[positionCells release];
	[pendingItems release];
	[super dealloc];
}

// The page bar always follows the reader. Only the panel can be browsing
// the items of a folder over a different, still-live sequence of images.
- (id<COGridActions>)actions { return [controller actionsForGrid:self]; }
- (COReadingSequence *)gridSequence { return controller.displayContext.readingSequence; }
- (int)readerPage { return controller.displayContext.nowPage; }
- (int)anchorPage { return controller.displayContext.thumbnailAnchorPage; }
- (BOOL)targetsLastPage { return controller.displayContext.targetsLastPage; }
- (BOOL)readFromLeft { return controller.displayContext.readFromLeft; }
- (int)sortMode { return controller.displayContext.sortMode; }
- (BOOL)sortDescending { return controller.displayContext.sortDescending; }
- (NSArray *)availableBookmarks { return controller.displayContext.availableBookmarks; }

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

- (BOOL)defaultSpreads
{
	return _folderLayout ? _folderLayout.readsSpreads : COReadsSpreads(imageLoader, controller.displayContext.readMode);
}

- (BOOL)usesSpreads
{
	return _spreadOverride ? (imageLoader.supportsSpreads || _folderLayout) && _spreadOverride.boolValue : self.defaultSpreads;
}

- (BOOL)usesSlotLayout { return _folderLayout && self.usesSpreads && (!bookmarkMode || imageLoader.isBookShelf); }

// Preserve the right edge and the gaps between tools. The filename uses
// the space remaining before the first right-aligned control.
static void COFitThumbnailTool(NSView *control, NSSize minimum)
{
	NSRect frame = control.frame;
	CGFloat extra = ceil(minimum.width) - NSWidth(frame);
	if (extra > 0) {
		for (NSView *tool in control.superview.subviews) {
			if ((tool.autoresizingMask & NSViewMinXMargin) && NSMaxX(tool.frame) <= NSMinX(frame))
				tool.frame = NSOffsetRect(tool.frame, -extra, 0);
		}
		frame.origin.x -= extra;
		frame.size.width += extra;
	}
	if (minimum.height > NSHeight(frame)) {
		frame.origin.y = floor(NSMidY(frame) - ceil(minimum.height) / 2);
		frame.size.height = ceil(minimum.height);
	}
	control.frame = frame;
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
	[sortPopUpButton setFrame:sortFrame];
	[[sortPopUpButton superview] addSubview:button];
	sortDescendingButton = button;
	COFitThumbnailTool(sortPopUpButton, sortPopUpButton.intrinsicContentSize);

	// Reserve space once so controls stay put when an empty search fills up.
	NSCell *sample = [[stateTextField.cell copy] autorelease];
	NSSize statusSize = stateTextField.frame.size;
	for (NSString *message in @[NSLocalizedString(@"No matching items.", @""), NSLocalizedString(@"No items to display.", @""),
		NSLocalizedString(@"No Bookmarks", @"")]) {
		sample.stringValue = message;
		NSSize size = sample.cellSize;
		statusSize.width = MAX(statusSize.width, size.width);
		statusSize.height = MAX(statusSize.height, size.height);
	}
	COFitThumbnailTool(stateTextField, statusSize);

	_filterButton = [NSButton buttonWithImage:COReadingFilterEditor.filterImage target:nil action:@selector(showReadingFilter:)];
	_clearFilterButton = [NSButton buttonWithTitle:@"×" target:nil action:@selector(clearReadingFilter:)];
	for (NSButton *control in @[_filterButton, _clearFilterButton]) {
		control.bordered = NO;
		control.hidden = YES;
		control.frame = NSMakeRect(NSMinX(nextButton.frame) - 32, NSMidY(nextButton.frame) - 12.5, 25, 25);
		control.appearance = sortPopUpButton.appearance;
		control.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
		[nextButton.superview addSubview:control];
	}
	_filterButton.font = [NSFont systemFontOfSize:13];
	_filterButton.cell.lineBreakMode = NSLineBreakByTruncatingTail;
	_clearFilterButton.font = [NSFont systemFontOfSize:18];
	_clearFilterButton.toolTip = NSLocalizedStringFromTable(@"flt-by-clr.title", @"MainMenu", @"");
	_clearFilterButton.accessibilityLabel = _clearFilterButton.toolTip;
	[self updateReadingFilter:controller.readingFilterQuery editing:NO target:controller];
}

- (void)showParent:(id)sender
{
	[self performGridAction:COViewerParentFolder repeating:NO];
}

- (void)updateReadingFilter:(NSString *)query editing:(BOOL)editing target:(id)target
{
	_filterButton.target = _clearFilterButton.target = target;
	if (!editing) {
		_filterButton.imagePosition = query.length ? NSImageLeft : NSImageOnly;
		_filterButton.title = query ?: @"";
		_filterButton.contentTintColor = NSColor.whiteColor;
		_filterButton.toolTip = query.length ? query : NSLocalizedStringFromTable(@"flt-by-nam.title", @"MainMenu", @"");
		_filterButton.accessibilityLabel = _filterButton.toolTip;
	}
	if (_editingReadingFilter != editing) {
		_editingReadingFilter = editing;
		if (editing) [self endKeyRepeats];
		// The nib also contains a static sort label and a button background.
		for (NSView *tool in matrix.superview.subviews) {
			if (tool != matrix) tool.hidden = editing;
		}
		[self refreshPositionKeys];
	}
	[self setThumbnailControlsVisible:_controlsVisible];
	if (!editing && panel.visible) [self updateBookName];
}

- (void)updateBookName
{
	bookNameNeedsUpdate = NO;
	if (!nameTextField || _editingReadingFilter) return;
	CGFloat edge = NSMinX(nextButton.frame);
	NSRect housing = [nameTextField.superview convertRect:panel.cameraHousing fromView:nil];
	if (NSMinY(housing) < NSMaxY(nameTextField.frame) && NSMinX(housing) > NSMinX(nameTextField.frame))
		edge = MIN(edge, NSMinX(housing));
	// Only use the title's available space. Paging and sort controls stay fixed.
	BOOL active = _filterButton.title.length != 0;
	CGFloat room = MAX(25, edge - NSMinX(nameTextField.frame) - 60);
	CGFloat width = active ? MIN(MIN(200, room), ceil([_filterButton.title sizeWithAttributes:@{NSFontAttributeName:_filterButton.font}].width) + 38) : 25;
	CGFloat x = edge - width - (active ? 25 : 0) - 8;
	CGFloat y = NSMidY(nextButton.frame) - 12.5;
	_filterButton.frame = NSMakeRect(x, y, width, 25);
	_clearFilterButton.frame = NSMakeRect(x + width, y, active ? 25 : 0, 25);
	CGFloat available = MAX(0, x - NSMinX(nameTextField.frame) - 4);
	COReadingSequence *sequence = self.gridSequence;
	NSString *name = sequence.loader.isPhotoSequence ?
		[sequence.loader displayNameForItem:[sequence positionAtIndex:self.readerPage - 1].item]
		: [controller displayNameForBookAtPath:sequence.loader.displayPath];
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
		cell.reading = NO;
		cell.firstBookmarked = cell.secondBookmarked = NO;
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
		positionCells[code].positionKey = _editingReadingFilter ? 0 : [self positionLabelForCode:code.unsignedShortValue];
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

- (void)assignPositionKeysForCount:(NSInteger)count
{
	[self clearPositionKeys];
	if (imageLoader.showsEmptyPlaceholder || count <= 0) {
		[controller refreshShortcutGuide];
		return;
	}
	NSInteger columns = matrix.numberOfColumns;
	NSDictionary *slots = [ViewerThumbnailGrid positionsWithColumns:columns rows:matrix.numberOfRows
		count:count readFromLeft:self.readFromLeft];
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
	[wheelTimer invalidate];
	wheelTimer = nil;
	[gridRead cancel];
	[gridRead release];
	gridRead = nil;
	[controller cancelFolderPreviewsInView:matrix];
	[thumbnailQueue cancelAllOperations];
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[pendingItems release];
	pendingItems = nil;
	cellCount = 0;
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
	[controller thumbnailControllerWillBrowse:self];
	[self cancelGridFill];
	self.folderBatch = nil;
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
	[self assignPositionKeysForCount:count];
	if ((imageLoader.searchResults || imageLoader.readingFilter) && imageLoader.showsEmptyPlaceholder) {
		stateTextField.stringValue = imageLoader.searchResults.emptyMessage ?: NSLocalizedString(@"No matching items.", @"");
	} else if (_folderBatch) {
		stateTextField.stringValue = _folderBatch.status;
	} else if (fillState == COGridBookmarks) {
		stateTextField.stringValue = bookmarkGridCount
			? [NSString stringWithFormat:@"%i/%i", nowBookmarkPage, bookmarkGridCount] : NSLocalizedString(@"No Bookmarks", @"");
	} else {
		stateTextField.stringValue = [NSString stringWithFormat:@"%i-%i/%i", gridStart + 1, end, (int)imageLoader.pathArray.count];
	}
}

- (void)finishGridFill
{
	if (fillState == COGridIdle) return;
	COGridMove move = pendingMove;
	if (pendingItems) {
		[self resetGridContent];
		int slot = 0;
		for (COThumbnailItem *item in pendingItems) [self displayThumbnailItem:item atSlot:slot++];
		[pendingItems release];
		pendingItems = nil;
	}
	[self displayGridDetailsForCells:cellCount endingAt:now];
	// Paging may replace the grid without reopening the panel.
	if (!_editingReadingFilter && controller.readingFilterQuery.length)
		[self updateReadingFilter:controller.readingFilterQuery editing:NO target:controller];
	else if (bookNameNeedsUpdate) [self updateBookName];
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
		self.documentLayout = nil;
		self.spreadOverride = nil;
		[self cancelBarPreview];
		[self cancelGridFill];
		bookNameNeedsUpdate = YES;
		[thumImageArray removeAllObjects];
	}
	imageLoader = loader;
	self.folderLayout = nil;
	self.folderBatch = nil;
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
	if (index < 0 || index >= imageLoader.pathArray.count) return nil;
	if (imageLoader.showsEmptyPlaceholder) return [imageLoader itemAtIndex:index];
	COThumbnailPage *page = preparedPages[imageLoader.pathArray[index]];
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
- (NSImage *)barImageAtPosition:(COReadingPosition *)position inView:(NSView *)view
{
	if (barPosition.index == position.index && [barPosition belongsTo:position.sequence]) return barPage.bitmap;
	[self cancelBarPreview];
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
				if (position != barPosition) return;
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
	if (info[@"slots"]) [self setImageCellWithInfo:info];
	else if (fillState == COGridBookmarks) [self setBookmarkImageCellWithInfo:info];
	else [self setImageCellWithInfo:info];
	preparedPages = nil;
}

- (NSOperationQueue *)serialThumbnailQueue
{
	if (!thumbnailQueue) {
		thumbnailQueue = [NSOperationQueue new];
		thumbnailQueue.maxConcurrentOperationCount = 1;
		thumbnailQueue.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	return thumbnailQueue;
}

// Only immutable positions and image parameters cross to the worker. The
// matrix, pairing decisions, cache and navigation cursor stay on the main thread.
- (void)prepareCell:(NSDictionary *)info
{
	// AppKit hides this panel while the app is inactive. Only a close or a
	// replacement fill invalidates the generation and its pending selection.
	if (fillState == COGridIdle) return;
	BOOL back = [info[@"back"] boolValue];
	COThumbnailSlot *slot = info[@"slots"][cellCount];
	int index = slot ? slot.first : fillState == COGridBookmarks ?
		[info[@"bookmarks"][cellCount][@"page"] intValue] - 1 : now - (back ? 1 : 0);
	COReadingPosition *first = [self.gridSequence positionAtIndex:index];
	if (!first) { [self renderCell:info pages:@{}]; return; }
	int partner = slot ? slot.last : [ViewerThumbnailMangaLayout pairIndexWithIndex:index back:back];
	COReadingPosition *other = self.usesSpreads && partner != index ? [self.gridSequence positionAtIndex:partner] : nil;
	NSArray *positions = other ? @[first, other] : @[first];
	if (incomingPages) {
		BOOL ready = YES;
		for (COReadingPosition *position in positions) {
			if (!incomingPages[position.item]) { ready = NO; break; }
		}
		if (ready) { [self renderCell:info pages:incomingPages]; return; }
	}
	NSSize size = matrix.cellSize;
	CGFloat scale = COThumbnailScale();
	NSMutableDictionary *available = [NSMutableDictionary dictionary];
	for (COReadingPosition *position in positions)
		available[position.item] = [self cachedPage:position.item cellSize:size scale:scale];
	NSUInteger generation = gridGeneration;
	NSOperation *owner = gridRead;
	[self.serialThumbnailQueue addOperationWithBlock:^{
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
	if (![panel isVisible] || !hasDisplayedGrid) {
		[self setThumbnailControlsVisible:NO];
		[self clearCell];
		[self updateBookName];
	}
	[panel makeKeyAndOrderFront:self];
}

- (BOOL)bookmarksOnly { return bookmarkMode; }

- (BOOL)awaitingFolderItems { return controller.awaitingFolderItems; }

- (BOOL)deferMoveUntilListed:(void (^)(ThumbnailController *))move
{
	return [self deferAction:0 untilListed:move];
}

- (BOOL)deferAction:(int)action untilListed:(void (^)(ThumbnailController *))move
{
	if (!self.awaitingFolderItems) return NO;
	void (^earlier)(ThumbnailController *) = action && action == deferredAction ? _moveWhenListed : nil;
	self.moveWhenListed = !earlier ? move : ^(ThumbnailController *grid) {
		earlier(grid);
		move(grid);
	};
	deferredAction = action;
	return YES;
}

- (void)prepareFolderGrid
{
	[self setImageLoader:nil];
	[self prepareThumbnailPanel];
}

- (void)displayExplorationAtPage:(int)page prepared:(COBookPresentation *)prepared
{
	if (![panel isVisible]) [self prepareThumbnailPanel];
	void (^move)(ThumbnailController *) = [[_moveWhenListed copy] autorelease];
	[self setImageLoader:self.gridSequence.loader];
	[self updateReadingControlsForGrid];
	[self updateBookName];
	incomingPages = prepared.grid;
	for (COThumbnailPage *item in incomingPages.allValues) [self cachePage:item];
	if (prepared.folderBatch && self.usesSlotLayout) {
		[self beginGridFill:bookmarkMode ? COGridBookmarks : COGridPages];
		[self displayFolderBatch:prepared.folderBatch];
	} else if (bookmarkMode) {
		[self beginGridFill:COGridBookmarks];
		self.gridPage = page;
		[self fillBookmarkGrid:@YES];
	} else [self browsePage:page];
	incomingPages = nil;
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
	if (self.usesSlotLayout) {
		int ordinal = opening || self.gridPage ? -1 : nowBookmarkPage - 1;
		[self prepareFolderBatchAtOrdinal:ordinal selected:self.gridPage - 1 bookmarks:bookmarks];
		return;
	}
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
	if (!pendingItems) [self displayGridDetailsForCells:count endingAt:0];
	[self prepareCell:@{@"bookmarks": [bookmarks subarrayWithRange:NSMakeRange(start, count)]}];
}

- (void)setBookmarkImageCellWithInfo:(NSDictionary *)info
{
	if (fillState != COGridBookmarks) return;
	NSArray *bookmarks = info[@"bookmarks"];
	NSDictionary *bookmark = bookmarks[cellCount];
	now = [bookmark[@"page"] intValue] - 1;
	[self addThumbnailBackwards:NO bookmark:bookmark];
	if (++cellCount < bookmarks.count) [self prepareCell:info];
	else [self finishGridFill];
}

#pragma mark -
- (void)refreshReadingSettings
{
	if (!self.browsing || !imageLoader) return;
	int page = self.gridPage;
	if (!page) {
		// After a reorder the item survives, but its old spread does not.
		NSUInteger index = gridPosition ? [self.gridSequence.items indexOfObject:gridPosition.item] : NSNotFound;
		page = index == NSNotFound ? self.anchorPage : (int)index + 1;
	}
	[self refreshGridAtPage:page];
}

- (void)refreshGridAtPage:(int)page
{
	[self updateReadingControlsForGrid];
	if (bookmarkMode) [self setBookmarkImageCellsAroundPage:page];
	else [self browsePage:page];
}

- (void)updateReadingControlsForGrid
{
	COFolderThumbnailLayout *layout = controller.folderThumbnailLayout;
	if (imageLoader.usesDocumentPages) {
		if (![_documentLayout matchesDocumentLayout:layout]) self.documentLayout = layout;
		layout = _documentLayout;
	}
	self.folderLayout = layout;
	self.folderBatch = nil;
	[self updateReadingControls];
}

- (void)updateReadingControls
{
	// Reordering, a different book or a pairing change starts a new layout.
	if (_spreadOverride && _spreadOverride.boolValue == self.defaultSpreads) self.spreadOverride = nil;
	comicModeButton.enabled = imageLoader.supportsSpreads || _folderLayout;
	comicModeButton.state = self.usesSpreads ? NSControlStateValueOn : NSControlStateValueOff;
	BOOL shuffled = self.sortMode == 1;
	BOOL available = imageLoader && !imageLoader.showsEmptyPlaceholder;
	sortPopUpButton.enabled = available;
	sortDescendingButton.enabled = available && !shuffled;
	BOOL dates = controller.displayContext.canSortByDate;
	[sortPopUpButton.menu itemWithTag:0].title = dates ?
		NSLocalizedString(@"Name", @"") : NSLocalizedString(@"Page Order", @"");
	[sortPopUpButton.menu itemWithTag:2].hidden = !dates;
	[sortPopUpButton.menu itemWithTag:3].hidden = !dates;
	[sortPopUpButton selectItemWithTag:self.sortMode];
	sortDescendingButton.state = !shuffled && self.sortDescending ? NSControlStateValueOn : NSControlStateValueOff;
}

// Prepare only the first viewport. It is independent of the current matrix,
// so reversing direction or dismissing the panel can still act on that matrix.
- (NSOperation *)prepareGridFor:(COReadingSequence *)sequence presentation:(COBookPresentation *)presentation
					  bookmarks:(NSArray<NSDictionary *> *)targets fromEnd:(BOOL)back
						 layout:(COFolderThumbnailLayout *)layout canPair:(BOOL (^)(NSSize, int, BOOL))canPair
{
	int capacity = MAX(1, (int)(matrix.numberOfColumns * matrix.numberOfRows));
	NSSize size = matrix.cellSize;
	CGFloat scale = COThumbnailScale();
	BOOL bookmarks = bookmarkMode;
	// A sibling's first grid must agree with its reader before the loader is published.
	BOOL spreads = layout ? layout.readsSpreads : COReadsSpreads(sequence.loader, presentation.readMode);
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
			NSArray *marks = bookmarks ? [sequence availableBookmarks:targets] : nil;
			if (layout && spreads && (!bookmarks || sequence.listing)) {
				int selected = bookmarks && back && marks.count ? [marks.lastObject[@"page"] intValue] - 1 : presentation.anchor;
				COFolderThumbnailBatch *batch = [layout batchWithCapacity:capacity ordinal:bookmarks && back ? INT_MAX : -1
					selected:selected bookmarks:marks owner:owner];
				NSSize original;
				for (COThumbnailSlot *slot in batch.slots) {
					if (owner.cancelled) return;
					fetch(slot.first, &original);
					if (slot.first != slot.last) fetch(slot.last, &original);
				}
				presentation.folderBatch = batch;
				presentation.grid = pages;
				return;
			}
			NSUInteger firstMark = bookmarks ? COInitialBookmarkIndex(marks, presentation.anchor + 1, back) / capacity * capacity : 0;
			int index = start, count = (int)sequence.items.count;
			for (int cell = 0; cell < capacity && !owner.cancelled; ++cell) {
				if (bookmarks) {
					if (firstMark + cell >= marks.count) break;
					index = [marks[firstMark + cell][@"page"] intValue] - 1;
				}
				if (index < 0 || index >= count) break;
				index = COReadThumbnailCell(nil, index, count, NO, spreads, fetch, canPair) + 1;
			}
			presentation.grid = pages;
		}
	}];
	return [read autorelease];
}

- (void)showThumbnail:(int)page prepared:(COBookPresentation *)presentation
{
	// Use the normal cell layout, labels and key mapping without another disk pass.
	incomingBatch = presentation.folderBatch;
	incomingPages = presentation.grid;
	for (COThumbnailPage *item in incomingPages.allValues) [self cachePage:item];
	[self showThumbnail:page];
	incomingBatch = nil;
	incomingPages = nil;
}

- (void)showThumbnail:(int)nowPage
{
	[self updateReadingControlsForGrid];
	if (bookmarkMode) {
		[self showBookmarkThumbnail];
		return;
	}
	[self prepareThumbnailPanel];
	[self browsePage:nowPage];
}

// The ordinal addresses a fixed group of slots. Its item numbers remain
// those of the sequence, even when a pair straddles a book cover.
- (void)browseFolderAtOrdinal:(int)ordinal selected:(int)selected
{
	[self beginGridFill:bookmarkMode ? COGridBookmarks : COGridPages];
	[self prepareFolderBatchAtOrdinal:ordinal selected:selected bookmarks:bookmarkMode ? self.availableBookmarks : nil];
}

- (void)prepareFolderBatchAtOrdinal:(int)ordinal selected:(int)selected bookmarks:(NSArray *)bookmarks
{
	int capacity = MAX(1, (int)(matrix.numberOfRows * matrix.numberOfColumns));
	COFolderThumbnailLayout *layout = _folderLayout;
	NSUInteger generation = gridGeneration;
	NSOperation *owner = gridRead;
	[self.serialThumbnailQueue addOperationWithBlock:^{
		@autoreleasepool {
			COFolderThumbnailBatch *batch = [layout batchWithCapacity:capacity ordinal:ordinal
				selected:selected bookmarks:bookmarks owner:owner];
			if (!batch || owner.cancelled) return;
			[NSOperationQueue.mainQueue addOperationWithBlock:^{
				if (generation != gridGeneration || _folderLayout != layout || self.gridSequence != layout.listing) return;
				[self displayFolderBatch:batch];
			}];
		}
	}];
}

- (void)displayFolderBatch:(COFolderThumbnailBatch *)batch
{
	self.folderBatch = batch;
	if (batch.slots.count && !imageLoader.isBookShelf) {
		gridStart = batch.slots.firstObject.first;
		now = batch.slots.lastObject.last + 1;
	}
	self.gridPage = batch.selectedIndex + 1;
	nowBookmarkPage = batch.ordinal + 1;
	if (!batch.slots.count) { [self finishGridFill]; return; }
	if (!pendingItems) [self displayGridDetailsForCells:batch.slots.count endingAt:0];
	[self prepareCell:@{@"slots":batch.slots}];
}

- (void)setFolderCellWithInfo:(NSDictionary *)info
{
	NSArray *slots = info[@"slots"];
	COThumbnailSlot *slot = slots[cellCount];
	COThumbnailItem *item = [[[COThumbnailItem alloc] init] autorelease];
	item.firstIndex = slot.first;
	item.lastIndex = slot.last;
	item.image = [self loadImage:slot.first];
	if (slot.first != slot.last) item.pairedImage = [self loadImage:slot.last];
	[self appendThumbnail:item backwards:NO];
	if (++cellCount < slots.count) [self prepareCell:info];
	else [self finishGridFill];
}

- (void)moveFolderGridForward:(BOOL)forward
{
	if (!_folderBatch) return;
	int ordinal = _folderBatch.ordinal;
	// Knowing that another grid exists is enough to resolve a boundary.
	// A wrap to the end resolves the final grid on the thumbnail queue.
	COReadingStep step = [self.actions stepFromRange:NSMakeRange(ordinal, 1)
		count:ordinal + 1 + _folderBatch.hasNext forward:forward];
	if (step.kind == COMoveToSibling) [self.actions crossBoundary:step];
	else if (step.kind == COMoveWithin)
		[self browseFolderAtOrdinal:!forward && ordinal == 0 ? INT_MAX : step.index selected:self.readerPage - 1];
}

- (void)browsePage:(int)page
{
	int all = MAX(1, (int)(matrix.numberOfColumns * matrix.numberOfRows));
	int index = MAX(0, MIN(page - 1, (int)imageLoader.pathArray.count - 1));
	self.gridPage = index + 1;
	if (self.usesSlotLayout) {
		if (incomingBatch) {
			[self beginGridFill:COGridPages];
			[self displayFolderBatch:incomingBatch];
		} else [self browseFolderAtOrdinal:-1 selected:index];
		return;
	}
	now = (index / all) * all;
	[self setImageCells:NO];
}

-(void)setImageCells:(BOOL)back
{
	if (self.usesSpreads && !_folderLayout) [self updateReadingControlsForGrid];
	if (self.usesSlotLayout) {
		[self browseFolderAtOrdinal:-1 selected:MAX(0, now - (back ? 1 : 0))];
		return;
	}
	[self beginGridFill:COGridPages];
	gridStart = now;
	int capacity = (int)(matrix.numberOfColumns * matrix.numberOfRows);
	int selected = self.gridPage ?: self.readerPage;
	if (selected <= now || selected > now + capacity) {
		int current = self.readerPage;
		selected = current > now && current <= now + capacity ? current : now + 1;
	}
	self.gridPage = selected;
	if (incomingPages) [self fillPageGrid];
	else [self performSelector:@selector(fillPageGrid) withObject:nil afterDelay:0.001];
}

- (void)fillPageGrid
{
	if (fillState != COGridPages) return;
	// The reader's empty-state image is not a search hit or a thumbnail.
	if ((imageLoader.searchResults || imageLoader.readingFilter) && imageLoader.showsEmptyPlaceholder) {
		[self finishGridFill];
		return;
	}
	int columns = (int)matrix.numberOfColumns, rows = (int)matrix.numberOfRows;
	if (columns < 1 || rows < 1 || !imageLoader.pathArray.count) {
		[self cancelGridFill];
		return;
	}
	now = MAX(0, MIN(now, (int)imageLoader.pathArray.count - 1));
	gridStart = now;
	if (!pendingItems) {
		int end = MIN((int)imageLoader.pathArray.count, now + rows * columns);
		[self displayGridDetailsForCells:end - now endingAt:end];
	}
	[self prepareCell:@{}];
}

-(void)setImageCellWithInfo:(NSDictionary *)info
{
	if (info[@"slots"]) { [self setFolderCellWithInfo:info]; return; }
	if (fillState != COGridPages) return;
	[self addThumbnailBackwards:NO bookmark:nil];
	now++;
	if (++cellCount >= matrix.numberOfColumns * matrix.numberOfRows || now >= imageLoader.pathArray.count)
		[self finishGridFill];
	else [self prepareCell:info];
}

#pragma mark -
- (void)addThumbnailBackwards:(BOOL)back bookmark:(NSDictionary *)bookmark
{
	if (fillState == COGridIdle && ![panel isVisible]) return;
	int index = now;
	COThumbnailItem *item = [[[COThumbnailItem alloc] init] autorelease];
	item.bookmark = bookmark;
	now = COReadThumbnailCell(item, index, (int)imageLoader.pathArray.count, back, self.usesSpreads,
		^NSImage *(int page, NSSize *size) { return [self loadImage:page originalSize:size]; },
		^BOOL(NSSize size, int page, BOOL previous) { return [controller canPairThumbnailSize:size page:page withPrevious:previous]; });
	item.firstIndex = MIN(index, now);
	item.lastIndex = MAX(index, now);
	[self appendThumbnail:item backwards:back];
}

- (void)appendThumbnail:(COThumbnailItem *)item backwards:(BOOL)back
{
	if (item.image) {
		item.position = [[self.gridSequence positionAtIndex:item.firstIndex] positionForImage:item.image];
		item.folderCover = [self preparedCoverForPosition:item.position];
		if (item.pairedImage) item.pairedPosition = [[self.gridSequence positionAtIndex:item.lastIndex] positionForImage:item.pairedImage];
	}
	// Keep the buffer in reading order regardless of the scan direction.
	if (back && pendingItems) {
		[pendingItems insertObject:item atIndex:0];
	} else if (pendingItems) {
		[pendingItems addObject:item];
	} else {
		if (imageLoader.isBookShelf && !matrix.selectedShelfPage) matrix.selectedShelfPage = self.gridPage ?: item.firstIndex + 1;
		[self displayThumbnailItem:item atSlot:cellCount];
		[self setThumbnailControlsVisible:YES];
	}
}

// A slot has one key and one caption. Photos only identify their
// containing section when the directory is being read continuously.
- (NSString *)thumbnailNameAtIndex:(int)index
{
	if (imageLoader.searchResults && index >= 0 && index < imageLoader.realItemCount)
		return [imageLoader displayNameForItem:imageLoader.pathArray[index]];
	return [imageLoader isCoverAtIndex:index] ? [imageLoader.pathArray[index] lastPathComponent] : [imageLoader sectionAtIndex:index];
}

static NSString *COThumbnailLabel(COThumbnailItem *item, NSString *firstMark, NSString *lastMark)
{
	// Listing indexes may include a book between the two images. Announce
	// each filename next to its own bookmark, never as a page number.
	if (item.position.sequence.listing && item.pairedPosition) {
		NSString *a = COPageAccessibilityLabel(item.position, nil);
		NSString *b = COPageAccessibilityLabel(item.pairedPosition, nil);
		if (firstMark) a = [NSString stringWithFormat:NSLocalizedString(@"AX.Bookmark", @""), a, firstMark];
		if (lastMark) b = [NSString stringWithFormat:NSLocalizedString(@"AX.Bookmark", @""), b, lastMark];
		if (@available(macOS 10.15, *)) return [NSListFormatter localizedStringByJoiningStrings:@[a, b]];
		return [@[a, b] componentsJoinedByString:@", "];
	}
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

- (void)displayThumbnailItem:(COThumbnailItem *)item atSlot:(int)slot
{
	NSInteger columns = matrix.numberOfColumns;
	NSInteger index = [ViewerThumbnailGrid indexForSlot:slot columns:columns readFromLeft:self.readFromLeft];
	[self displayThumbnailItem:item row:(int)(index / columns) column:(int)(index % columns)];
}

- (void)displayThumbnailItem:(COThumbnailItem *)item row:(int)row column:(int)col
{
	int first = item.firstIndex, last = item.lastIndex;
	BOOL paired = first != last;
	BOOL left = self.readFromLeft;
	NSString *string = [imageLoader displayNameForItem:[imageLoader itemNameAtIndex:first]];
	NSString *title = [self thumbnailNameAtIndex:first];
	if (paired) {
		NSString *otherName = [imageLoader displayNameForItem:[imageLoader itemNameAtIndex:last]];
		string = [NSString stringWithFormat:@"%@ | %@", left ? string : otherName, left ? otherName : string];
	}
	NSString *firstMark = nil, *lastMark = nil;
	if (item.bookmark) firstMark = item.bookmark[@"name"] ?: @"";
	if (!firstMark || paired) {
		for (NSDictionary *mark in controller.displayContext.bookmarkArray) {
			int page = [mark[@"page"] intValue] - 1;
			if (page != first && !(paired && page == last)) continue;
			if (![self.gridSequence containsBookmark:mark]) continue;
			if (page == first) firstMark = firstMark ?: mark[@"name"] ?: @"";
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
	cell.firstBookmarked = firstMark != nil;
	cell.secondBookmarked = lastMark != nil;
	int selected = self.gridPage ?: self.readerPage;
	cell.reading = !bookmarkMode && !item.position.cover &&
		([controller isReadingThumbnailItem:item.position.item] || [controller isReadingThumbnailItem:item.pairedPosition.item]);
	cell.current = cell.reading || (item.position && (selected == first + 1 || (!item.bookmark && paired && selected == last + 1)));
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
	_controlsVisible = visible;
	BOOL hidden = !visible || _editingReadingFilter;
	_filterButton.hidden = _editingReadingFilter || (!visible && !_filterButton.title.length);
	_clearFilterButton.hidden = _editingReadingFilter || !_filterButton.title.length;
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
	BOOL visible = self.browsing;
	int page = self.gridPage ?: self.readerPage;
	[self resetMatrixWithRows:rows columns:columns];
	if (!visible || !imageLoader) return;
	// Changing capacity only repartitions the existing slots.
	if (bookmarkMode) [self setBookmarkImageCellsAroundPage:page];
	else [self browsePage:page];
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
	
	[panel fitToViewer];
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
	self.folderLayout = nil;
	self.folderBatch = nil;
	[self clearCell];
	[controller thumbnailControllerDidClose:self];
}

- (BOOL)isVisible { return [panel isVisible]; }

// A panel ordered out by macOS is still browsing. Only closing it clears
// the layout and returns input to the window underneath.
- (BOOL)browsing { return self.isVisible || hasDisplayedGrid || fillState != COGridIdle; }

- (NSWindow *)thumbnailWindow
{
	return (NSWindow *)panel;
}

// A listing index can point between the two files in a spread. A manual
// edit is only available for an image belonging to the live reader.
- (int)pairingPageForCell:(COThumbnailCell *)cell
{
	if (!self.usesSpreads || !self.defaultSpreads || ![self canSelectCell:cell]) return 0;
	int index = cell.position.index;
	if (imageLoader.isBookShelf && _folderLayout) {
		if (!_folderLayout.canEditPairs) return 0;
		if (!cell.paired && ![_folderLayout canPairItem:index withPrevious:NO] &&
			![_folderLayout canPairItem:index withPrevious:YES]) return 0;
		return [_folderLayout imageIndexForItem:index] + 1;
	}
	if (imageLoader.pathArray.count < 2 || (!cell.paired && [cell.position.sequence pairingStartForIndex:index] < 0)) return 0;
	return index + 1;
}

// Opening a real spread starts at its first image. A temporary spread
// over a single-page book keeps the selected member, including the second.
- (COReadingPosition *)readingPositionForCell:(COThumbnailCell *)cell
{
	if (![self canSelectCell:cell] || cell.position.displayedFileHasChanged ||
		cell.pairedPosition.displayedFileHasChanged) return nil;
	if (cell.paired && !self.defaultSpreads && cell.pairedPosition.index + 1 == self.gridPage)
		return cell.pairedPosition;
	return cell.position;
}

- (BOOL)validateMenuItem:(NSMenuItem *)anItem
{
	if (anItem.action == @selector(sort:)) {
		return sortPopUpButton.enabled && !anItem.hidden;
	} else if (anItem.tag == COThumbnailToggleSpread) {
		COThumbnailCell *cell = [matrix cellForContextItem:anItem];
		BOOL enabled = [self pairingPageForCell:cell] > 0;
		if (!enabled) {
			anItem.title = NSLocalizedString(@"Toggle Spread", @"");
		} else if (cell.paired) {
			anItem.title = NSLocalizedString(@"Show This Page Alone", @"");
		} else if (imageLoader.isBookShelf && _folderLayout ? ![_folderLayout canPairItem:cell.position.index withPrevious:NO] :
			![cell.position.sequence canStartSpreadAtIndex:cell.position.index]) {
			anItem.title = NSLocalizedString(@"Pair with Previous Page", @"");
		} else {
			anItem.title = NSLocalizedString(@"Pair with Next Page", @"");
		}
		return enabled;
	}
	return anItem.action != @selector(contextAction:) ||
		(anItem.tag == COThumbnailReveal && [self canSelectCell:[matrix cellForContextItem:anItem]]);
}
#pragma mark -
#pragma mark action
// During a swap the visible indexes may still belong to the previous book
// or sort order. A click and a position key must use the same mapping.
- (BOOL)canSelectDisplayedItem
{
	return imageLoader && !pendingItems && !imageLoader.showsEmptyPlaceholder && [panel isVisible] && self.actions != nil;
}

- (BOOL)canSelectCell:(COThumbnailCell *)cell
{
	NSInteger row, column;
	return self.canSelectDisplayedItem && cell.hasPage && [cell.position belongsTo:self.gridSequence] &&
		(!cell.paired || [cell.pairedPosition belongsTo:self.gridSequence]) &&
		[matrix getRow:&row column:&column ofCell:cell];
}

- (COThumbnailCell *)cellForPosition:(COReadingPosition *)position
{
	if (!position) return nil;
	for (COThumbnailCell *cell in matrix.cells) {
		if (cell.position == position || cell.pairedPosition == position)
			return [self canSelectCell:cell] ? cell : nil;
	}
	return nil;
}

// The reader commits a pairing only after both pages are ready. The grid
// may have moved in the meantime, or the new pair may cross its first edge.
- (void)didChangePairingInRange:(NSRange)pages
{
	if (!self.usesSpreads || !self.canSelectDisplayedItem || controller.isOpeningBook) return;
	if (self.usesSlotLayout) {
		if (imageLoader.usesDocumentPages) [self showThumbnail:self.gridPage];
		else if (_folderLayout.followsReader) [self refreshReadingSettings];
		return;
	}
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
	if (![self canSelectCell:lastCell]) return;
	COReadingPosition *target = [matrix positionForContextItem:sender];
	if (!target) return;
	switch ([sender tag]) {
		case COThumbnailToggleSpread:
			if (![self pairingPageForCell:lastCell]) return;
			[self.actions toggleSpreadAtPosition:target];
			break;
		case COThumbnailReveal:
			[self.actions revealPosition:target];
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
	int count = (int)imageLoader.pathArray.count;
	if (capacity < 1 || !count) return;
	BOOL forward = command.action == 0;
	COGridMove intent = forward ? COGridForward : COGridBackward;
	// A partially decoded spread has no known end yet.
	if (command.state == COCommandWaiting) { pendingMove = intent; return; }
	if (self.usesSlotLayout) {
		[self moveFolderGridForward:forward];
		return;
	}
	// One validation pass supplies both the limits and this exact grid.
	NSArray *bookmarks = bookmarkMode ? self.availableBookmarks : nil;
	if (bookmarkMode) count = (int)bookmarks.count;
	int first = bookmarkMode ? (nowBookmarkPage - 1) * capacity : gridStart;
	first = MAX(0, MIN(first, count));
	int end = MIN(first + capacity, count);
	id<COGridActions> target = self.actions;
	if (!target) return;
	COReadingStep step = [target stepFromRange:NSMakeRange(first, end - first) count:count forward:forward];
	if (step.kind == COStay) return;
	if (step.kind == COMoveToSibling) {
		// Do not leave until the last grid is complete. A later input can
		// replace this intent or dispose of the whole fill.
		if (fillState != COGridIdle) { pendingMove = intent; return; }
		[target crossBoundary:step];
		return;
	}
	if (bookmarkMode) {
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
	if (![self.actions readPosition:cell.position]) return NO;
	// Committing an already prepared document can close the panel synchronously.
	if ([panel isVisible]) [panel performClose:self];
	return YES;
}

- (BOOL)openCell:(COThumbnailCell *)cell
{
	if (!cell.position.cover) return [self showPageInCell:cell];
	return [self canSelectCell:cell] && [self.actions openPosition:cell.position];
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
- (BOOL)awaitingGridRange { return (!bookmarkMode || self.usesSlotLayout) && self.usesSpreads && fillState != COGridIdle; }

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
		[self deferMoveUntilListed:^(ThumbnailController *grid) {
			[grid co_performThumbnailKeyAction:character modifier:cMod repeating:NO];
		}];
		return;
	}
	[self performGridAction:binding.action repeating:repeating];
}

- (BOOL)canPerformGridAction:(NSInteger)action
{
	return [self.actions commandForAction:(int)action].state != COCommandUnavailable;
}

- (void)performGridAction:(NSInteger)action repeating:(BOOL)repeating
{
	[self.actions performAction:(int)action repeating:repeating];
}

- (void)performGridCommand:(COViewerCommand *)command repeating:(BOOL)repeating
{
	int action = command.action;
	// A held key can advance again after the current grid is complete.
	if (repeating && fillState != COGridIdle && (action == 0 || action == 1)) return;
	switch (action) {
		case 0: case 1: [self moveGridWithCommand:command]; break;
		case 4: case 5: {
			BOOL last = action == 4;
			if (self.usesSlotLayout) {
				int selected = bookmarkMode ? -1 : last ? (int)imageLoader.pathArray.count - 1 : 0;
				[self browseFolderAtOrdinal:last ? INT_MAX : 0 selected:selected];
			} else if (bookmarkMode) {
				int target = last ? MAX(1, bookmarkGridCount) : 1;
				nowBookmarkPage = target;
				[self setBookmarkImageCellsAroundPage:0];
			} else {
				int target = last ? (int)imageLoader.pathArray.count : 1;
				[self browsePage:target];
			}
			break;
		}
		case 35: case 36: {
			int page = self.gridPage;
			int index = action == 35 ? [imageLoader nextFolder:page] : [imageLoader prevFolder:page];
			[self browsePage:index + 1];
			break;
		}
		case 18:
			[panel performClose:self];
			break;
		default:
			break;
	}
}

- (void)appleRemoteAction:(NSString *)characters repeating:(BOOL)repeating
{
	if (!self.actions || !characters.length) return;
	[self co_performThumbnailKeyAction:[characters characterAtIndex:0] modifier:100 repeating:repeating];
}

- (void)browseGridAtOrdinal:(int)ordinal
{
	if (!imageLoader) {
		[self deferMoveUntilListed:^(ThumbnailController *grid) { [grid browseGridAtOrdinal:ordinal]; }];
		return;
	}
	if (self.usesSlotLayout) {
		[self browseFolderAtOrdinal:ordinal selected:-1];
		return;
	}
	if (bookmarkMode) {
		nowBookmarkPage = MIN(ordinal + 1, MAX(1, bookmarkGridCount));
		[self setBookmarkImageCellsAroundPage:0];
		return;
	}
	int capacity = MAX(1, (int)(matrix.numberOfRows * matrix.numberOfColumns));
	now = MIN(ordinal, MAX(0, (int)imageLoader.pathArray.count - 1) / capacity) * capacity;
	self.gridPage = now + 1;
	[self setImageCells:NO];
}

- (void)endKeyPress:(NSEvent *)event { [controller endKeyPress:event]; }
- (void)endKeyRepeats { [controller endKeyRepeats]; }

-(void)action:(NSEvent*)event
{
	if (!self.actions || ![controller acceptKeyEvent:event surface:COInputThumbnails]) return;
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
		if (cMod == (COKeyModifierCommand | COKeyModifierShift) && (character == 'F' || character == 'f')) {
			if (!event.isARepeat && controller.readingFilterQuery.length) [controller clearReadingFilter:self];
			return;
		}
		if (cMod == COKeyModifierCommand && character == 'f' && ![controller hasCustomCommandKey:@"f"]) {
			if (!event.isARepeat) [controller showReadingFilter:self];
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
	id<COGridActions> target = self.actions;
	if (!target) return;
	__weak ThumbnailController *weakSelf = self;
	wheelTimer = [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *timer) {
		ThumbnailController *grid = weakSelf;
		if (!grid || grid->wheelTimer != timer) return;
		grid->wheelTimer = nil;
		[target performAction:delta < 0 ? 0 : 1 repeating:NO];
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
	if (!self.actions || !imageLoader) return;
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
	if (!self.actions || !imageLoader) return;
	if (!imageLoader.supportsSpreads && !_folderLayout) return;
	self.spreadOverride = @([sender state] == NSControlStateValueOn);
	[self refreshReadingSettings];
}

#pragma mark sort
-(IBAction)sort:(id)sender
{
	NSMenuItem *item = sender == sortPopUpButton ? sortPopUpButton.selectedItem : sender;
	if (item.menu != sortPopUpButton.menu || item.hidden || !sortPopUpButton.enabled) return;
	if (item.tag != 1 && item.tag == self.sortMode) return;
	[self.actions selectSort:item.tag];
}

-(IBAction)sortDescending:(id)sender
{
	if (self.sortMode == 1) return;
	[self.actions selectSort:[sender state] == NSControlStateValueOn ? 5 : 4];
}
@end
