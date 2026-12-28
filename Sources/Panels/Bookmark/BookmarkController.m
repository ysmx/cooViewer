#import "BookmarkController.h"
#import "COSavedSearch.h"
#import "cooViewer-Swift.h"

// Each edit replaces the book's record. Row indexes are meaningful only
// within the draft and record that supplied them when the menu opened.
@interface COBookmarkTarget : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSIndexSet *rows;
- (instancetype)initWithDraft:(NSDictionary *)draft name:(NSString *)name rows:(NSIndexSet *)rows;
- (BOOL)isCurrentInDraft:(NSDictionary *)draft;
@end

@implementation COBookmarkTarget {
	__weak NSDictionary *_draft, *_record;
}

- (instancetype)initWithDraft:(NSDictionary *)draft name:(NSString *)name rows:(NSIndexSet *)rows
{
	if ((self = [super init])) {
		_draft = draft;
		_record = draft[name];
		_name = [name copy];
		_rows = [rows copy];
	}
	return self;
}

- (BOOL)isCurrentInDraft:(NSDictionary *)draft
{
	return draft && _draft == draft && _record && _record == draft[_name];
}

- (void)dealloc
{
	[_name release];
	[_rows release];
	[super dealloc];
}
@end

@interface BookmarkController () <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, copy) NSDictionary *searchNames;
@property (nonatomic, copy) NSString *displayedSearchKey;
- (COBookmarkTarget *)targetForTable:(NSTableView *)table row:(NSInteger)row;
@end

@interface COBookmarkTableView : NSTableView
@end

@implementation COBookmarkTableView
- (NSMenu *)menuForEvent:(NSEvent *)event
{
	NSMenu *menu = [super menuForEvent:event];
	if (!menu) return nil;
	NSInteger row = event.type == NSEventTypeRightMouseDown || event.type == NSEventTypeLeftMouseDown ?
		self.clickedRow : self.selectedRow;
	COBookmarkTarget *target = [(BookmarkController *)self.delegate targetForTable:self row:row];
	if (!target) return nil;
	NSMenu *context = [[menu copy] autorelease];
	for (NSMenuItem *item in context.itemArray) {
		if (item.isSeparatorItem) continue;
		item.representedObject = target;
		if (item.action == @selector(deleteRow:) && target.rows.count > 1)
			item.title = [NSString localizedStringWithFormat:NSLocalizedString(@"Delete %ld Bookmarks", @""), (long)target.rows.count];
	}
	return context;
}
@end

@implementation BookmarkController

static NSPasteboardType const COBookmarkRowType = @"jp.coo.cooviewer.bookmark-row";
static const int DIALOG_OK		= 128;
static const int DIALOG_CANCEL	= 129;

// -removingBookmarks:atIndices: (Swift) takes the same NSArray<NSNumber*>
// shape -selectedRowIndexes already needs converting to for any multi-row
// operation.
static NSArray<NSNumber *> *co_numbersFromIndexSet(NSIndexSet *indexSet)
{
	NSMutableArray<NSNumber *> *numbers = [NSMutableArray arrayWithCapacity:[indexSet count]];
	[indexSet enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
		[numbers addObject:@(idx)];
	}];
	return numbers;
}


-(void)awakeFromNib
{
	[allBookmarkTableView registerForDraggedTypes:@[COBookmarkRowType]];

	defaults = [NSUserDefaults standardUserDefaults];

	[allBookmarkPanel setFrameAutosaveName:@"AllBookmark"];
	if ([defaults stringForKey:@"AllBookmarkSplitPotision"]) {
		[self setSplitViewPosition:allBookmarkSplitView position:[defaults stringForKey:@"AllBookmarkSplitPotision"]];
	}
}

- (NSString *)splitViewPosition:(NSSplitView *)splitView
{
    NSArray *subViews = [splitView subviews];
    int     lenFirst, lenSecond;
	
    lenFirst = [[subViews objectAtIndex: 0] frame].size.width;
    lenSecond = [[subViews objectAtIndex: 1] frame].size.width;
	
	return [NSString stringWithFormat: @"%i %i", lenFirst, lenSecond];
}

- (void)setSplitViewPosition:(NSSplitView *)splitView position:(NSString *)s
{
    NSArray *subViews = [splitView subviews];
    NSRect  newBounds;
    float   dividerWidth = [splitView dividerThickness];
    NSView  *viewZero = [subViews objectAtIndex: 0];
    NSView  *viewOne = [subViews objectAtIndex: 1];
    NSArray *stringComponents = [s componentsSeparatedByString: @" "];
    int     valueZero, valueOne;
	
    valueZero = [[stringComponents objectAtIndex: 0] intValue];
    valueOne = [[stringComponents objectAtIndex: 1] intValue];
	
    int left = valueZero;
    int right = valueOne;
	
    if ((left + right + dividerWidth) != [splitView frame].size.width)
        left = [splitView frame].size.width - dividerWidth - right;
	
    newBounds = [viewZero frame]; 
    newBounds.size.width = left;
    newBounds.origin.x = 0;
    [viewZero setFrame: newBounds];
	
    newBounds = [viewOne frame];
    newBounds.size.width = right;
    newBounds.origin.x = left + dividerWidth;
    [viewOne setFrame: newBounds];
}


- (IBAction)ok:(id)sender;
{
	if ([allBookmarkPanel makeFirstResponder:nil]) [NSApp stopModalWithCode:DIALOG_OK];
}


- (IBAction)cancel:(id)sender;
{
	[allBookmarkTableView abortEditing];
	[NSApp stopModalWithCode:DIALOG_CANCEL];
}

#pragma mark editAllBookmark

- (NSString *)bookNameAtRow:(NSInteger)row
{
	return row >= 0 && row < (NSInteger)bookNameArray.count ? bookNameArray[row] : nil;
}

- (NSDictionary *)selectedBook
{
	NSString *name = [self bookNameAtRow:allBookNameTableView.selectedRow];
	return name ? allBookmark[name] : nil;
}

- (NSDictionary *)bookmarkAtRow:(NSInteger)row
{
	NSArray *bookmarks = [self selectedBook][@"bookmarks"];
	return row >= 0 && row < (NSInteger)bookmarks.count ? bookmarks[row] : nil;
}

- (COBookmarkTarget *)targetForTable:(NSTableView *)table row:(NSInteger)row
{
	BOOL marks = table == allBookmarkTableView;
	NSString *name = [self bookNameAtRow:marks ? allBookNameTableView.selectedRow : row];
	if (!name) return nil;
	NSIndexSet *rows = nil;
	if (marks) {
		if (![self bookmarkAtRow:row]) return nil;
		rows = [table isRowSelected:row] ? table.selectedRowIndexes : [NSIndexSet indexSetWithIndex:row];
	}
	return [[[COBookmarkTarget alloc] initWithDraft:allBookmark name:name rows:rows] autorelease];
}

- (COBookmarkTarget *)targetForSender:(id)sender table:(NSTableView *)table
{
	if (![sender isKindOfClass:NSMenuItem.class])
		return [self targetForTable:table row:table.selectedRow];
	COBookmarkTarget *target = [sender representedObject];
	if (![target isKindOfClass:COBookmarkTarget.class] || ![target isCurrentInDraft:allBookmark]) return nil;
	if (table == allBookmarkTableView)
		return target.rows && [target.name isEqual:[self bookNameAtRow:allBookNameTableView.selectedRow]] ? target : nil;
	return target.rows ? nil : target;
}

- (BOOL)runBookmarkPanel
{
	[allBookmarkPanel setTarget:self];
	[allBookmarkPanel setAction:@selector(keyDownAll:)];
	NSModalResponse result = [NSApp runModalForWindow:allBookmarkPanel];
	[allBookmarkPanel orderOut:self];
	[defaults setObject:[self splitViewPosition:allBookmarkSplitView] forKey:@"AllBookmarkSplitPotision"];
	return result == DIALOG_OK;
}

- (void)editBookmarksSelectingKey:(NSString *)key
{
	// These tables outlive the draft. Clear the old selection before replacing its rows.
	[allBookNameTableView deselectAll:nil];
	[allBookmarkTableView deselectAll:nil];
	NSDictionary *original = [defaults dictionaryForKey:@"BookSettings"] ?: @{};
	allBookmark = [original mutableCopy];
	bookNameArray = [COBookmarkBookNames(original) mutableCopy];
	NSMutableArray *searches = [NSMutableArray array];
	for (NSString *name in bookNameArray) {
		NSDictionary *record = original[name];
		if ([record[@"smartFolder"] boolValue] && record[@"temppath"]) [searches addObject:record[@"temppath"]];
	}
	self.searchNames = CODistinctNames(searches, nil);
	self.displayedSearchKey = controller.readingSequence.loader.searchResults ? key : nil;
	// Display and edit numbers in the same order. Keep the original record
	// untouched for conflict detection, including when only the order changed.
	NSArray *draft = key ? [controller bookmarkDraftForDisplayedRecord:original[key]] : nil;
	if (draft) [self setBookmarks:draft forBookNamed:key];

	[allBookNameTableView setDataSource:self];
	[allBookNameTableView setDelegate:self];
	[allBookmarkTableView setDataSource:self];
	[allBookmarkTableView setDelegate:self];
	[allBookmarkTableView setMenu:contextMenuItem];
	[allBookNameTableView reloadData];
	[allBookmarkTableView reloadData];
	[deleteAllBookmarkButton setEnabled:NO];
	[addAllBookmarkButton setEnabled:NO];
	[openInSelfButton setEnabled:NO];
	[openInSelfButton setTitle:NSLocalizedString(@"Open", @"")];

	NSUInteger row = key ? [bookNameArray indexOfObject:key] : NSNotFound;
	if (row != NSNotFound) {
		[allBookNameTableView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
		[allBookNameTableView scrollRowToVisible:row];
	}
	if ([self runBookmarkPanel]) {
		if (draft && [draft isEqual:allBookmark[key][@"bookmarks"]]) allBookmark[key] = original[key];
		[controller applyBookmarkEdits:allBookmark original:original];
	}
	[allBookmark release];
	allBookmark = nil;
	[bookNameArray release];
	bookNameArray = nil;
	self.searchNames = nil;
	self.displayedSearchKey = nil;
}

- (void)keyDownAll:(NSEvent *)theEvent
{
	// Delete only ever removes a bookmark here -- deleting a whole book is a
	// separate, more deliberate action reachable only via the "Unregister..."
	// context menu on allBookNameTableView (see -deleteBookRow:), never via
	// this key/button.
	if ([allBookmarkTableView selectedRow] > -1) {
		[self deleteRow:theEvent];
	} else {
		NSBeep();
	}
}

- (BOOL)confirmUnregisterBook:(NSString *)name
{
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = [NSString stringWithFormat:NSLocalizedString(@"Unregister “%@”?", @""), name];
	alert.informativeText = NSLocalizedString(@"Unregistering will delete all of its bookmarks.", @"");
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Unregister", @"")];
	return alert.runModal == NSAlertSecondButtonReturn;
}

- (IBAction)deleteBookRow:(id)sender
{
	COBookmarkTarget *target = [self targetForSender:sender table:allBookNameTableView];
	if (!target || ![self confirmUnregisterBook:target.name] || ![target isCurrentInDraft:allBookmark]) return;
	NSUInteger row = [bookNameArray indexOfObject:target.name];
	if (row == NSNotFound) return;
	ViewerBookmarkBookListResult *bookListResult = [ViewerBookmarkBookList removingBookNames:bookNameArray books:allBookmark atIndex:(int)row];
	if ([allBookNameTableView isRowSelected:row]) [allBookNameTableView deselectAll:nil];
	[allBookNameTableView beginUpdates];
	[bookNameArray setArray:bookListResult.names];
	[allBookmark setDictionary:bookListResult.books];
	[allBookNameTableView removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:row] withAnimation:NSTableViewAnimationEffectNone];
	[allBookNameTableView endUpdates];
}

#pragma mark -
- (void)setBookmarks:(NSArray *)bookmarks forBookNamed:(NSString *)name
{
	NSMutableDictionary *book = [NSMutableDictionary dictionaryWithDictionary:allBookmark[name]];
	book[@"bookmarks"] = bookmarks;
	allBookmark[name] = book;
}

- (IBAction)deleteRow:(id)sender
{
	COBookmarkTarget *target = [self targetForSender:sender table:allBookmarkTableView];
	if (!target) return;
	NSArray *bookmarks = allBookmark[target.name][@"bookmarks"];
	[allBookmarkTableView beginUpdates];
	[self setBookmarks:[ViewerBookmarkList bookmarksByRemovingBookmarks:bookmarks atIndices:co_numbersFromIndexSet(target.rows)]
		forBookNamed:target.name];
	[allBookmarkTableView removeRowsAtIndexes:target.rows withAnimation:NSTableViewAnimationEffectNone];
	[allBookmarkTableView endUpdates];
}

// New bookmarks no longer take a manually-entered page number up front --
// they start at this placeholder and the newly added row is immediately put
// into edit mode on its Page cell (see -co_beginEditingPageAtRow:tableView:),
// so the user types the real page directly into the list rather than a
// separate text field.
static const int kNewBookmarkPlaceholderPage = 1;

- (void)setBookmarks:(NSArray *)bookmarks forBookNamed:(NSString *)name assigningPageAtRow:(NSInteger)row
{
	// Only an explicit edit can attach an item to a formerly numeric entry.
	// A page number in another book must never use the active book's order.
	NSDictionary *item = [controller bookmarkItemForKey:name page:[bookmarks[row][@"page"] intValue]];
	if (item) {
		NSMutableArray *entries = [[bookmarks mutableCopy] autorelease];
		NSMutableDictionary *mark = [[entries[row] mutableCopy] autorelease];
		mark[@"shelfItem"] = item;
		entries[row] = mark;
		bookmarks = entries;
	}
	[self setBookmarks:bookmarks forBookNamed:name];
}

- (IBAction)addNewBookmark:(id)sender
{
	NSString *name = [self bookNameAtRow:allBookNameTableView.selectedRow];
	if (!name) {
		NSBeep();
		return;
	}
	NSArray *updated = [ViewerBookmarkList appendingBookmarks:allBookmark[name][@"bookmarks"] page:kNewBookmarkPlaceholderPage];
	if (!updated) {
		NSBeep();
		return;
	}
	[self setBookmarks:updated forBookNamed:name assigningPageAtRow:updated.count - 1];
	[self co_beginEditingPageAtRow:(int)updated.count - 1 tableView:allBookmarkTableView];
}

// Selects the newly added row and puts its Page cell straight into edit
// mode, so the user types the real page directly rather than needing a
// separate "add" step followed by a second edit step.
-(void)co_beginEditingPageAtRow:(int)row tableView:(NSTableView *)tableView
{
	[tableView reloadData];

	NSInteger column = [tableView columnWithIdentifier:@"page"];
	if (column == -1) {
		return;
	}
	[tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
	[tableView editColumn:column row:row withEvent:nil select:YES];
}

- (BOOL)validateMenuItem:(NSMenuItem *)anItem
{
	if (anItem.action == @selector(deleteRow:)) return [self targetForSender:anItem table:allBookmarkTableView] != nil;
	if (anItem.action == @selector(deleteBookRow:) || anItem.action == @selector(openInFinder:))
		return [self targetForSender:anItem table:allBookNameTableView] != nil;
	return NO;
}

- (void)revealBookAtPath:(NSString *)path
{
	if (path.isAbsolutePath) [[NSWorkspace sharedWorkspace] selectFile:path inFileViewerRootedAtPath:@""];
	else NSBeep();
}

- (IBAction)openInFinder:(id)sender
{
	COBookmarkTarget *target = [self targetForSender:sender table:allBookNameTableView];
	if (target) [self revealBookAtPath:[controller pathForBookEntry:allBookmark[target.name]]];
}

- (IBAction)openInSelf:(id)sender
{
	NSString *path = [controller pathForBookEntry:[self selectedBook]];
	if (!path.isAbsolutePath) {
		NSBeep();
		return;
	}

	NSDictionary *bookmark = [self bookmarkAtRow:allBookmarkTableView.selectedRow];
	if ([bookmark[@"unresolvedImagePage"] boolValue]) { NSBeep(); return; }
	[controller stopSlideshow];
	NSDictionary *settings = [self selectedBook];
	if (bookmark || settings[@"directoryRecursive"] || settings[@"shelfReadSubFolder"] || [settings[@"imageFolderBook"] boolValue]) {
		[controller openBookAtPath:path bookmark:bookmark settings:settings];
	} else {
		[controller openBookAtPath:path page:nil last:NO];
	}
	[allBookmarkPanel makeKeyAndOrderFront:self];
}

#pragma mark -
- (void)tableViewSelectionDidChange:(NSNotification *)aNotification
{
	NSTableView *table = [aNotification object];
	if (table == allBookNameTableView) {
		[allBookmarkTableView deselectAll:nil];
		[allBookmarkTableView reloadData];

		NSDictionary *book = [self selectedBook];
		NSTableColumn *column = [allBookmarkTableView tableColumnWithIdentifier:@"page"];
		COReadingKind kind = [self.displayedSearchKey isEqual:[self bookNameAtRow:table.selectedRow]]
			? COReadingKindForLoader(controller.readingSequence.loader) : COReadingKindForRecord(book);
		column.title = book ? COReadingNumberTitle(kind) : NSLocalizedString(@"Position", @"");
		BOOL bookSelected = book != nil;
		[addAllBookmarkButton setEnabled:bookSelected];
	}

	if (table == allBookmarkTableView || table == allBookNameTableView) {
		NSDictionary *mark = [self bookmarkAtRow:allBookmarkTableView.selectedRow];
		BOOL bookmarkSelected = mark != nil;
		[openInSelfButton setEnabled:[controller canOpenBookmark:mark inRecord:self.selectedBook]];
		[deleteAllBookmarkButton setEnabled:bookmarkSelected];
		// -openInSelf: jumps straight to the selected bookmark's page instead
		// of just opening the book when one is selected -- reflect that
		// distinction in the button's own label rather than overloading "Open".
		[openInSelfButton setTitle:bookmarkSelected ? NSLocalizedString(@"Move to Bookmark", @"") : NSLocalizedString(@"Open", @"")];
	}
}

#pragma mark Table Delegate

- (BOOL)tableView:(NSTableView *)table shouldEditTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	return table == allBookmarkTableView && [self bookmarkAtRow:row] != nil;
}

#pragma mark tableDataSource

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
	if (table == allBookmarkTableView) return [[self selectedBook][@"bookmarks"] count];
	if (table == allBookNameTableView) return bookNameArray.count;
	return 0;
}

- (id)tableView:(NSTableView *)aTableView objectValueForTableColumn:(NSTableColumn *)aTableColumn row:(NSInteger)rowIndex
{
	[[aTableColumn dataCell] setWraps:YES];
	static NSDictionary *info = nil;
    if (nil == info) {
        NSMutableParagraphStyle *style = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
        [style setLineBreakMode:NSLineBreakByTruncatingMiddle];
        info = [[NSDictionary alloc] initWithObjectsAndKeys:style, NSParagraphStyleAttributeName, nil];
        [style release];
    }
	// The "page" column's cell has its own numberFormatter and right alignment
	// declared in MainMenu.xib -- wrapping its value in a custom NSAttributedString
	// (as the other columns do for line-break/alignment styling) fights that
	// formatter and renders the value permanently dimmed, no matter what color is
	// stated explicitly. Returning the plain string lets the cell's own formatter
	// and declared textColor render it normally.

	NSString *text = nil;
	if (aTableView == allBookmarkTableView) {
		NSDictionary *bookmark = [self bookmarkAtRow:rowIndex];
		if ([aTableColumn.identifier isEqualToString:@"page"]) {
			// A volume has no image number while looking through just the photos.
			if (bookmark[@"shelfItem"] && [bookmark[@"page"] intValue] <= 0) return nil;
			return bookmark[@"page"];
		}
		if ([aTableColumn.identifier isEqualToString:@"name"]) text = bookmark[@"name"];
	} else if (aTableView == allBookNameTableView && [aTableColumn.identifier isEqualToString:@"folder"]) {
		text = [self bookNameAtRow:rowIndex];
		NSDictionary *book = text ? allBookmark[text] : nil;
		NSString *path = book[@"temppath"];
		if ([book[@"smartFolder"] boolValue] && path.length)
			text = self.searchNames[path] ?: path.lastPathComponent.stringByDeletingPathExtension;
	}
	return text ? [[[NSAttributedString alloc] initWithString:text attributes:info] autorelease] : nil;
}

- (void)tableView:(NSTableView *)table setObjectValue:(id)value forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	if (table != allBookmarkTableView || !value || ![self bookmarkAtRow:row]) return;
	NSString *name = [self bookNameAtRow:allBookNameTableView.selectedRow];
	NSArray *bookmarks = allBookmark[name][@"bookmarks"];
	if ([column.identifier isEqualToString:@"name"]) {
		[self setBookmarks:[ViewerBookmarkList bookmarksWithNameBookmarks:bookmarks atIndex:(int)row updatedTo:value] forBookNamed:name];
	} else if ([column.identifier isEqualToString:@"page"]) {
		NSArray *updated = [ViewerBookmarkList bookmarksWithPageBookmarks:bookmarks atIndex:(int)row updatedTo:[value description]];
		[self setBookmarks:updated forBookNamed:name assigningPageAtRow:row];
		if (row == table.selectedRow)
			[openInSelfButton setEnabled:[controller canOpenBookmark:[self bookmarkAtRow:row] inRecord:self.selectedBook]];
	}
}

#pragma mark tableDataSource_drag&drop

- (id<NSPasteboardWriting>)tableView:(NSTableView *)table pasteboardWriterForRow:(NSInteger)row
{
	if (table != allBookmarkTableView || ![self bookmarkAtRow:row]) return nil;
	NSPasteboardItem *item = [[[NSPasteboardItem alloc] init] autorelease];
	[item setPropertyList:@(row) forType:COBookmarkRowType];
	return item;
}

- (NSDragOperation)tableView:(NSTableView *)table validateDrop:(id<NSDraggingInfo>)info
				 proposedRow:(NSInteger)row proposedDropOperation:(NSTableViewDropOperation)operation
{
	if (table != allBookmarkTableView || info.draggingSource != table || operation != NSTableViewDropAbove ||
		row < 0 || row > (NSInteger)[self.selectedBook[@"bookmarks"] count]) return NSDragOperationNone;
	return [info.draggingPasteboard availableTypeFromArray:@[COBookmarkRowType]] ? NSDragOperationMove : NSDragOperationNone;
}

- (BOOL)tableView:(NSTableView *)table acceptDrop:(id<NSDraggingInfo>)info
			  row:(NSInteger)row dropOperation:(NSTableViewDropOperation)operation
{
	if (![self tableView:table validateDrop:info proposedRow:row proposedDropOperation:operation]) return NO;
	NSString *name = [self bookNameAtRow:allBookNameTableView.selectedRow];
	if (!name) return NO;
	NSArray *marks = allBookmark[name][@"bookmarks"];
	NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
	for (NSPasteboardItem *item in info.draggingPasteboard.pasteboardItems) {
		NSNumber *index = [item propertyListForType:COBookmarkRowType];
		if (![index isKindOfClass:NSNumber.class] || index.unsignedIntegerValue >= marks.count) return NO;
		[rows addIndex:index.unsignedIntegerValue];
	}
	if (!rows.count) return NO;
	ViewerBookmarkMoveResult *result = [ViewerBookmarkList bookmarksByMovingBookmarks:marks
		atIndices:co_numbersFromIndexSet(rows) toRow:(int)row];
	[self setBookmarks:result.bookmarks forBookNamed:name];
	[table reloadData];
	[table selectRowIndexes:[NSIndexSet indexSetWithIndexesInRange:result.selectedRange] byExtendingSelection:NO];
	return YES;
}
@end
