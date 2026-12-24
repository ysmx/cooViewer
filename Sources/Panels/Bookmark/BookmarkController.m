#import "BookmarkController.h"
#import "cooViewer-Swift.h"

@interface BookmarkController () <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation BookmarkController

//const int ITEM_DELETE = 1;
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
	NSArray *tableRowTypes = [NSArray arrayWithObject:@"row"];
	[allBookmarkTableView registerForDraggedTypes:tableRowTypes];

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

- (BOOL)runBookmarkPanel
{
	[allBookmarkPanel setTarget:self];
	[allBookmarkPanel setAction:@selector(keyDownAll:)];
	NSModalResponse result = [NSApp runModalForWindow:allBookmarkPanel];
	[allBookmarkPanel orderOut:self];
	[defaults setObject:[self splitViewPosition:allBookmarkSplitView] forKey:@"AllBookmarkSplitPotision"];
	return result == DIALOG_OK;
}

- (void)editAllBookmark:(NSString *)currentBookPath
{
	// These tables outlive the draft. Clear the old selection before replacing its rows.
	[allBookNameTableView deselectAll:nil];
	[allBookmarkTableView deselectAll:nil];
	NSString *key = nil;
	if (currentBookPath) [controller searchFromBookSettings:currentBookPath key:&key];
	NSDictionary *original = [defaults dictionaryForKey:@"BookSettings"] ?: @{};
	allBookmark = [original mutableCopy];
	bookNameArray = [[NSMutableArray alloc] init];
	for (NSString *name in original) {
		if (original[name][@"bookmarks"]) [bookNameArray addObject:name];
	}
	[bookNameArray sortUsingSelector:@selector(finderCompareS:)];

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
		[controller applyBookmarkEdits:allBookmark original:original];
	}
	[allBookmark release];
	allBookmark = nil;
	[bookNameArray release];
	bookNameArray = nil;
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

- (IBAction)deleteBookRow:(id)sender
{
	int selectedRow = (int)[allBookNameTableView selectedRow];
	if (![self bookNameAtRow:selectedRow]) {
		NSBeep();
		return;
	}

	int result = (int)NSRunAlertPanel(NSLocalizedString(@"Unregister Book", @""),
									   NSLocalizedString(@"Unregistering will delete all of its bookmarks.", @""),
									   NSLocalizedString(@"Cancel", @""),
									   NSLocalizedString(@"Unregister", @""),
									   nil);
	if (result != NSAlertAlternateReturn && result != NSAlertSecondButtonReturn) {
		return;
	}

	ViewerBookmarkBookListResult *bookListResult = [ViewerBookmarkBookList removingBookNames:bookNameArray books:allBookmark atIndex:selectedRow];
	[allBookNameTableView deselectAll:nil];
	[bookNameArray setArray:bookListResult.names];
	[allBookmark setDictionary:bookListResult.books];

	[allBookNameTableView reloadData];
	[allBookmarkTableView reloadData];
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
	NSString *name = [self bookNameAtRow:allBookNameTableView.selectedRow];
	NSIndexSet *selectedRows = allBookmarkTableView.selectedRowIndexes;
	if (!name || !selectedRows.count) return;
	NSArray *bookmarks = allBookmark[name][@"bookmarks"];
	[self setBookmarks:[ViewerBookmarkList bookmarksByRemovingBookmarks:bookmarks atIndices:co_numbersFromIndexSet(selectedRows)]
		forBookNamed:name];
	[allBookmarkTableView reloadData];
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
	COReadingSequence *sequence = controller.readingSequence;
	if (sequence && sequence.loader.mode == COImageLoaderModeDirectory) {
		NSString *active = nil;
		[controller searchFromBookSettings:sequence.root key:&active];
		if ([name isEqual:active]) {
			NSDictionary *item = [controller shelfItemAtIndex:[bookmarks[row][@"page"] intValue] - 1];
			if (item) {
				NSMutableArray *entries = [[bookmarks mutableCopy] autorelease];
				NSMutableDictionary *mark = [[entries[row] mutableCopy] autorelease];
				mark[@"shelfItem"] = item;
				entries[row] = mark;
				bookmarks = entries;
			}
		}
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
    if( [[anItem title] isEqualToString:NSLocalizedString(@"Delete this Bookmark", @"")] == YES){
		return [self bookmarkAtRow:allBookmarkTableView.selectedRow] != nil;
    } else if ([[anItem title] isEqualToString:NSLocalizedString(@"Unregister...", @"")] == YES) {
		return [self selectedBook] != nil;
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Show in Finder", @"")] == YES) {
		return [self selectedBook] != nil;
	}
	return NO;

}


- (IBAction)openInFinder:(id)sender
{
	NSString *path = [controller pathForBookEntry:[self selectedBook]];
	if (path.isAbsolutePath) [[NSWorkspace sharedWorkspace] selectFile:path inFileViewerRootedAtPath:@""];
	else NSBeep();
}

- (IBAction)openInSelf:(id)sender
{
	NSString *path = [controller pathForBookEntry:[self selectedBook]];
	if (!path.isAbsolutePath) {
		NSBeep();
		return;
	}

	NSInteger row = allBookmarkTableView.selectedRow;
	if ([[self bookmarkAtRow:row][@"unresolvedImagePage"] boolValue]) { NSBeep(); return; }
	[controller stopSlideshow];
	NSDictionary *settings = [self selectedBook];
	if (settings[@"directoryRecursive"] || settings[@"shelfReadSubFolder"] || [self bookmarkAtRow:row][@"shelfItem"]) {
		[controller openDirectoryAtPath:path bookmark:[self bookmarkAtRow:row] settings:settings];
	} else if (row >= 0) {
		[controller openBookmarkAtPath:path page:[[self bookmarkAtRow:row][@"page"] intValue]];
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
		column.title = book ? COReadingNumberTitle(COReadingKindForRecord(book)) : NSLocalizedString(@"Position", @"");
		BOOL bookSelected = book != nil;
		[addAllBookmarkButton setEnabled:bookSelected];
		[openInSelfButton setEnabled:bookSelected];
	}

	if (table == allBookmarkTableView || table == allBookNameTableView) {
		BOOL bookmarkSelected = [self bookmarkAtRow:allBookmarkTableView.selectedRow] != nil;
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
		if ([aTableColumn.identifier isEqualToString:@"page"]) return bookmark[@"page"];
		if ([aTableColumn.identifier isEqualToString:@"name"]) text = bookmark[@"name"];
	} else if (aTableView == allBookNameTableView && [aTableColumn.identifier isEqualToString:@"folder"]) {
		text = [self bookNameAtRow:rowIndex];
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
	}
}

#pragma mark tableDataSource_drag&drop

- (BOOL)tableView:(NSTableView *)tv writeRowsWithIndexes:(NSIndexSet *)rowIndexes toPasteboard:(NSPasteboard *)pboard
{
    if (tv == allBookmarkTableView) {
        NSMutableArray *rows=[NSMutableArray array];
            [rowIndexes enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) {
                [rows addObject:[NSNumber numberWithInteger:idx]];
            }];
        
        [pboard declareTypes:[NSArray arrayWithObject:@"row"] owner:self];
        [pboard setPropertyList:rows forType:@"row"];
        return YES;
    }
    return NO;
}

-(NSDragOperation)tableView:(NSTableView*)tv validateDrop:(id <NSDraggingInfo>)info proposedRow:(NSInteger)row proposedDropOperation:(NSTableViewDropOperation)op
{
	NSPasteboard *pboard=[info draggingPasteboard];
	
	if (op == NSTableViewDropAbove && [pboard availableTypeFromArray:[NSArray arrayWithObject:@"row"]] != nil) {
		return NSDragOperationGeneric;
	} else {
		return NSDragOperationNone;
	}
}
#pragma mark -
// Splices the rows named in pboard's "row" property list out of array and reinserts them
// starting at row, then reflects the new order in tv's selection. Shared by both drag-drop
// destinations below, which differ only in where their backing array lives.
-(BOOL)co_reorderArray:(NSMutableArray*)array toRow:(int)row dropOperation:(NSTableViewDropOperation)op pasteboard:(NSPasteboard*)pboard tableView:(NSTableView*)tv
{
	if (op != NSTableViewDropAbove || [pboard availableTypeFromArray:[NSArray arrayWithObject:@"row"]] == nil) {
		return NO;
	}

	NSArray<NSNumber *> *draggedIndices = [pboard propertyListForType:@"row"];
	ViewerBookmarkMoveResult *result = [ViewerBookmarkList bookmarksByMovingBookmarks:array atIndices:draggedIndices toRow:row];
	[array setArray:result.bookmarks];

	[tv reloadData];
	[tv deselectAll:nil];

	NSUInteger i;
	for (i = result.selectedRange.location; i < NSMaxRange(result.selectedRange); i++) {
		[tv selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:[tv allowsMultipleSelection]];
	}

	return YES;
}

-(BOOL)tableView:(NSTableView*)tv acceptDrop:(id <NSDraggingInfo>)info row:(NSInteger)row dropOperation:(NSTableViewDropOperation)op
{
	NSPasteboard *pboard=[info draggingPasteboard];

	NSString *name = [self bookNameAtRow:allBookNameTableView.selectedRow];
	if (tv != allBookmarkTableView || !name) return NO;
	// The table reads the draft during the reload inside co_reorderArray:.
	NSMutableArray *bookmarks = [NSMutableArray arrayWithArray:allBookmark[name][@"bookmarks"]];
	[self setBookmarks:bookmarks forBookNamed:name];
	return [self co_reorderArray:bookmarks toRow:(int)row dropOperation:op pasteboard:pboard tableView:tv];
}
@end
