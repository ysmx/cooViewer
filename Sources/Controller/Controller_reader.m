#import "COReaderInternal.h"
#import "cooViewer-Swift.h"
#import "CustomWindow.h"
#import "CustomImageView.h"
#import "AccessoryView.h"
#import "FullImagePanel.h"
#import "FullImageView.h"
#import "ThumbnailController.h"
#import "PreferenceController.h"

@interface Controller (ReaderPrivate)
- (void)recordReadingChanges:(NSDictionary *)settings context:(id<COReadingContext>)source;
- (NSArray *)mappedShelfBookmarks:(NSArray *)bookmarks loader:(COImageLoader *)loader;
- (BOOL)commitBookmarkList:(NSArray *)displayed;
- (NSDictionary *)shelfItemForPosition:(COReadingPosition *)position;
- (void)trashPosition:(COReadingPosition *)position;
- (void)showOriginal:(COReadingPosition *)position onRight:(BOOL)right;
@end

@interface Controller (ViewerPageNavigationHostConformance) <ViewerPageNavigationHost>
@end
@implementation Controller (ViewerPageNavigationHostConformance)
@end

@implementation Controller (Reader)

- (void)performReaderCommand:(COViewerCommand *)command binding:(NSDictionary *)dic slideshow:(BOOL)slideshow
{
	int action = command.action;
	switch (action) {
		case COViewerRememberPosition:
			[self rememberCurrentPosition];
			break;
		case COViewerSwitchback:
			[self performSwitchback];
			break;
		case 0:
			//nextpage
			[self co_performNextPage];
			break;

		case 1:
			//prevpage
			[self prevPage];
			break;

		case COViewerForwardOnePage:
			[self co_performHalfNext];
			break;

		case COViewerBackOnePage:
			[self collectReadyPages];
			[self halfprevPage];
			break;

		case 4:
			//lastpage
			[self goToLast];
			break;

		case 5:
			//toppage
			[self co_performTopPage];
			break;

		case COViewerNextBookmark:
			[self collectReadyPages];
			[self nextBookmark];
			break;

		case COViewerPreviousBookmark:
			[self collectReadyPages];
			[self backBookmark];
			break;

		case 10:
			//add/removebookmark
			if (![self removeBookmark]) [self addBookmark];
			break;

		case 11:
			//switchSingle
			[self co_performSwitchSingle];
			break;

		case 12:
			//shownumber
			[self co_performShowNumber];
			break;

		case 13:
			//skip
			[self co_performSkip:[[dic objectForKey:@"value"] intValue]];
			break;

		case 14:
			//backskip
			[self co_performBackskip:[[dic objectForKey:@"value"] intValue]];
			break;

		case 15: case 16:
			[self showOriginal:command.position onRight:action == 15];
			break;

		case 17:
			//slideshow
			if (!slideshow) {
				[self slideshow:nil];
			}
			[self setPageTextField];
			break;

		case 18:
			//showThumbnail
			[self showThumbnail];
			break;

		case 20:
			//showPageBar
			[self co_performShowPageBar];
			break;
		case 21:
			if (![imageView pageMover]) {
				[imageView beginPageEntry];
			} else {
				int page = [imageView tempPageNum];
				[imageView cancelPageEntry];
				if (page > 0) [self goTo:page - 1 array:nil];
			}
			break;
		case 22: case 23:
			[self revealPosition:command.position];
			break;
		case 24:
			//PageUp
			[self co_performPageUp];
			break;
		case 25:
			//PageDown
			[self co_performPageDown];
			break;
		case 26:
			//PageUp + PrevPage
			[self co_performPageUpAndPrevPage];
			break;
		case 27:
			//PageDown + NextPage
			[self co_performPageDownAndNextPage];
			break;
		case 28:
			//ScrollToTop
			[self co_performScrollToTop];
			break;
		case 29:
			//ScrollToEnd
			[self co_performScrollToEnd];
			break;
		case 30:
			//ScrollUp
			[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:0 dy:-1];
			break;
		case 31:
			//ScrollDown
			[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:0 dy:1];
			break;
		case 32:
			//ScrollLeft
			[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:1 dy:0];
			break;
		case 33:
			//ScrollRight
			[self co_performScrollWithValue:[[dic objectForKey:@"value"] intValue] dx:-1 dy:0];
			break;
		case 34:
			//loupe
			[imageView setLoupe];
			break;
		case 35:
			//nextSubFolder
			[self nextSubFolder];
			break;
		case 36:
			//prevSubFolder
			[self prevSubFolder];
			break;
		case 37:
			//loupeRatePlus
			[self co_performLoupeRatePlus:[[dic objectForKey:@"value"] floatValue]];
			break;
		case 38:
			//loupeRateMinus
			[self co_performLoupeRateMinus:[[dic objectForKey:@"value"] floatValue]];
			break;
		case 39:
			//goto%
			[self goToPar:([[dic objectForKey:@"value"] floatValue]/100)];
			break;
		case 40:
			//rotateRight
			[self rotateRight:nil];
			break;
		case 41:
			//rotateLeft
			[self rotateLeft:nil];
			break;
		case 42:
			//changeViewMode
			[self co_performFitScreenTransition:ViewerFitScreenDirectionCycle];
			break;
		case 51:
			//enlargeViewMode
			[self co_performFitScreenTransition:ViewerFitScreenDirectionEnlarge];
			break;
		case 52:
			//reduceViewMode
			[self co_performFitScreenTransition:ViewerFitScreenDirectionReduce];
			break;
		case 43: case 44:
			[self trashPosition:command.position];
			break;
		case 46:
			//close
			[self cancelInFlightLoad];
			[window performClose:self];
			break;
		case COViewerResume:
			[self resumeLastPage];
			break;
		case 49:
			//switchFullScreen
			[Controller co_performMenuAction:@selector(fullscreen:) inMenu:NSApp.mainMenu];
			break;
		case 50:
			//minimizeWindow
			[Controller co_performMenuAction:@selector(performMiniaturize:) inMenu:NSApp.mainMenu];
			break;
		default:
			break;
	}
}

- (void)co_performPageUp
{
	[imageView scrollUp];
}

- (void)co_performPageDown
{
	[imageView scrollDown];
}

- (void)co_performPageUpAndPrevPage
{
	if (![imageView prev]) return;
	useComposedImage = NO;
	[self moveBackwardHalfStep:NO scrollToEnd:prevPageMode == 1];
}

- (void)co_performPageDownAndNextPage
{
	if ([imageView next] == YES) {
		[self co_performNextPage];
	}
}

- (void)co_performScrollToTop
{
	[imageView scrollToTop];
}

- (void)co_performScrollToEnd
{
	[imageView scrollToLast];
}

- (void)co_performScrollWithValue:(int)value dx:(int)dx dy:(int)dy
{
	[imageView scrollTo:[ViewerScrollDelta pointWithValue:value dx:dx dy:dy]];
}

- (void)co_performFitScreenTransition:(int)direction
{
	[self setPageTextField];
	NSNumber *target = [ViewerFitScreenTransition targetWithCurrent:fitScreenMode direction:(ViewerFitScreenDirection)direction];
	if (!target) return;
	switch ([target intValue]) {
		case 0:
			[self fitToScreen:nil];
			break;
		case 1:
			[self fitToScreenWidth:nil];
			break;
		case 2:
			[self noScale:nil];
			break;
		case 3:
			[self fitToScreenWidthDivide:nil];
			break;
		default:
			break;
	}
}

- (void)co_performLoupeRatePlus:(float)value
{
	[defaults setFloat:[ViewerLoupeRate increasedWithCurrent:[defaults floatForKey:@"LoupeRate"] by:value] forKey:@"LoupeRate"];
	[imageView setLoupeRate];
}

- (void)co_performLoupeRateMinus:(float)value
{
	[defaults setFloat:[ViewerLoupeRate decreasedWithCurrent:[defaults floatForKey:@"LoupeRate"] by:value] forKey:@"LoupeRate"];
	[imageView setLoupeRate];
}

- (void)co_performShowNumber
{
	numberSwitch = !numberSwitch;
	[defaults setBool:numberSwitch forKey:@"ShowNumber"];
	[[imageView accessoryView] setPageString:[self pageTextFieldString] reveal:numberSwitch];
	[self refreshShortcutGuide];
}

- (void)co_performContextMenu
{
	[NSMenu popUpContextMenu:imageView.menu withEvent:NSApp.currentEvent forView:imageView];
}

- (void)co_performShowPageBar
{
	pageBar = !pageBar;
	[defaults setBool:pageBar forKey:@"ShowPageBar"];
	[[imageView accessoryView] pageBarVisibilityDidChange];
	[self refreshShortcutGuide];
}

#pragma mark ViewerPageNavigationHost

- (void)setNextPageIndex:(int)page
{
	[self cancelInFlightLoad];
	nowPage = page;
}

- (int)navigationPageIndex
{
	NSRange target = readingSession.targetRange;
	return target.length ? (int)target.location : self.co_firstImagePageIndex;
}

- (BOOL)hasSecondImage
{
	return secondImage != nil;
}

- (int)bufferedImageCount
{
	return (int)[imageMutableArray count];
}

- (void)cancelInFlightLoad
{
	readingSession.targetRange = NSMakeRange(0, 0);
	[readerLoad cancel];
	[readerLoad release];
	readerLoad = nil;
}

- (void)cancelInFlightLoadAndClearBuffer
{
	[self cancelInFlightLoad];
	[imageMutableArray removeAllObjects];
}

- (void)clearBuffer
{
	[imageMutableArray removeAllObjects];
}

- (void)clearComposedImage
{
	[composedImage release];
	composedImage = nil;
	[composedImageKey release];
	composedImageKey = nil;
}

- (void)setInfoString:(NSString *)string
{
	[imageView setInfoString:string];
}

#pragma mark page navigation (nextpage/halfnext/toppage/skip/backskip)

- (void)co_performNextPage
{
	[self cancelSwitchback];
	if ([self stepShelfBy:1 scrollToEnd:NO]) return;
	if (readerLoad && !readerLoad.prefetch) {
		// Wait for a spread's width, or for the edge to be presented.
		if (self.readsSpreads || readerLoad.index + 1 == self.pageCount)
			[readerLoad deferStep:COReaderNext];
		else [self goTo:readerLoad.index + 1 array:nil];
		return;
	}
	[self collectReadyPages];
	useComposedImage = YES;
	[self imageDisplay];
}

- (void)co_performHalfNext
{
	[self cancelSwitchback];
	if (readerLoad && !readerLoad.prefetch) {
		if (readerLoad.backwardPair || readerLoad.step != COReaderStay)
			[readerLoad deferStep:COReaderHalfNext];
		else if (readerLoad.index + 1 < self.pageCount)
			[self goTo:readerLoad.index + 1 array:nil];
		else [self co_performNextPage];
		return;
	}
	if ([self stepShelfBy:1 scrollToEnd:NO]) return;
	[ViewerPageNavigation performHalfNextWithHost:self];
}

- (void)co_performTopPage
{
	[self cancelSwitchback];
	[ViewerPageNavigation performTopPageWithHost:self];
}

- (void)co_performSkip:(int)value
{
	[self cancelSwitchback];
	[ViewerPageNavigation performSkipWithHost:self value:value];
}

- (void)co_performBackskip:(int)value
{
	[self cancelSwitchback];
	[ViewerPageNavigation performBackskipWithHost:self value:value];
}

#pragma mark inAction

- (void)revealPosition:(COReadingPosition *)position
{
	if (!position.originalPath.length || ![position belongsTo:self.displayContext.readingSequence] ||
		self.navigationRoute.volumeHasChanged || (self.navigationRoute && position.displayedFileHasChanged)) return;
	[[NSWorkspace sharedWorkspace] selectFile:position.originalPath inFileViewerRootedAtPath:@""];
}

- (NSImage *)co_imageForFullSizeDisplay:(NSImage *)image
{
	if (![image isKindOfClass:[COPDFImage class]]) {
		return image;
	}
	NSSize size = [image size];
	NSImage *raster = [[[NSImage alloc] initWithSize:size] autorelease];
	[raster lockFocus];
	[image drawInRect:NSMakeRect(0, 0, size.width, size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
	[raster unlockFocus];
	return raster;
}

- (void)displayOriginalPageAtIndex:(int)index
{
	if (index < 0 || index >= [self pageCount]) return;
	[originalCoverLoad cancel];
	[originalCoverLoad release];
	originalCoverLoad = nil;
	if (readerLoad && !readerLoad.prefetch && NSLocationInRange(index, readingSession.targetRange)) {
		readerLoad.showOriginal = YES;
		readerLoad.originalAtEnd = index != readerLoad.index;
		originalPageIndex = index;
		return;
	}
	NSImage *source = nil;
	if (self.isBookShelf) {
		source = [imageView shelfImageAtIndex:index];
		if (!source && index == self.co_firstImagePageIndex) originalPageIndex = index;
	} else if (index == [self co_firstImagePageIndex]) source = firstImage;
	else if (index == [self co_secondImagePageIndex]) source = secondImage;
	if (!source) return;

	// PDF pages are rasterized for this view. Track the page, not the resulting bitmap.
	originalPageIndex = index;
	[fullImageView setImage:[self co_imageForFullSizeDisplay:source]];
	NSString *name = [self readerItemNameAtIndex:index];
	[fullImagePanel setTitle:[NSString localizedStringWithFormat:NSLocalizedString(@"Actual Size — %@", @""), name]];
	if ([fullImagePanel isVisible]) [fullImagePanel setSelfMaxSize];
	[fullImageView scrollToTop];
	if ([source isKindOfClass:COStoredCover.class]) {
		// Keep the panel's geometry and scroll position while Q/W fetches
		// the actual full-resolution cover, even on a slow volume.
		COReadingPosition *position = [self positionAtIndex:index];
		originalCoverLoad = [NSBlockOperation new];
		__block NSBlockOperation *owner = originalCoverLoad;
		[originalCoverLoad addExecutionBlock:^{
			@autoreleasepool {
				NSOperation *request = owner;
				NSImage *image = [position.sequence.loader.requests sourceForItem:position.item
					priority:COReadSelected owner:request].image;
				[NSOperationQueue.mainQueue addOperationWithBlock:^{
					if (originalCoverLoad != request) return;
					[originalCoverLoad release];
					originalCoverLoad = nil;
					if (![position belongsTo:readingSequence] || originalPageIndex != index || !fullImagePanel.isVisible) return;
					[fullImageView setImage:[self co_imageForFullSizeDisplay:image ?: [NSImage imageNamed:@"broken"]]];
					[fullImagePanel setSelfMaxSize];
				}];
			}
		}];
		[lookaheadQueue addOperation:originalCoverLoad];
	}
}

- (void)showOriginal:(COReadingPosition *)position onRight:(BOOL)right
{
	if ((!firstImage && !self.isBookShelf) || ![position belongsTo:readingSequence]) return;
	[self cancelSwitchback];
	[self endKeyRepeats];
	int index = position.index;
	[self stopSlideshow];
	[fullImageView setImageScaling:NSImageScaleNone];
	[self displayOriginalPageAtIndex:index];

	NSScrollView *scrollView = [fullImageView enclosingScrollView];
	NSSize size = [NSScrollView frameSizeForContentSize:[fullImageView frame].size
		horizontalScrollerClass:nil verticalScrollerClass:nil borderType:[scrollView borderType]
		controlSize:NSControlSizeRegular scrollerStyle:[scrollView scrollerStyle]];
	[fullImagePanel setContentSize:size];
	NSRect screen = [[NSScreen mainScreen] frame];
	NSSize maxSize = [fullImagePanel frameRectForContentRect:(NSRect){NSZeroPoint, size}].size;
	maxSize.width = MIN(maxSize.width, NSWidth(screen));
	[fullImagePanel setMaxSize:maxSize];
	[fullImagePanel setFrameOrigin:right ? NSMakePoint(NSMaxX(screen) - maxSize.width, NSMinY(screen))
		: NSMakePoint(NSMinX(screen), NSMinY(screen) + 5)];
	[fullImagePanel makeKeyAndOrderFront:self];
}

- (void)displayPreviousRange:(NSRange)range
{
	[self cancelInFlightLoadAndClearBuffer];
	nowPage = (int)range.location;
	[self clearComposedImage];
	[self lookahead];
	if (range.length == 2 && [imageMutableArray count] >= 2 && !self.bufferFormsPair) {
		[imageMutableArray removeObjectAtIndex:0];
		nowPage++;
	}
	// A backward turn must end before the spread we just left. In
	// particular the first image may be the only one before that spread.
	[self imageDisplayAllowingSpread:nowPage + 1 < NSMaxRange(range)];
	if (readerLoad && !readerLoad.prefetch)
		readerLoad.backwardPair = range.length == 2 && readerLoad.index == range.location;
	if (NSMaxRange(range) == self.pageCount) [self anchorLastPage];
}

- (void)displayPreviousRange:(NSRange)range scrollToEnd:(BOOL)scrollToEnd
{
	[self displayPreviousRange:range];
	if (readerLoad && !readerLoad.prefetch) readerLoad.scrollToEnd = scrollToEnd;
	else if (scrollToEnd) [imageView scrollToLast];
}

- (void)moveBackwardHalfStep:(BOOL)half scrollToEnd:(BOOL)scrollToEnd
{
	[self cancelSwitchback];
	if (![self pageCount]) return;
	if ([self stepShelfBy:-1 scrollToEnd:scrollToEnd]) return;
	BOOL pending = readerLoad && !readerLoad.prefetch;
	if (pending && (readerLoad.backwardPair || readerLoad.step != COReaderStay)) {
		[readerLoad deferStep:half ? COReaderHalfPrevious : COReaderPrevious];
		readerLoad.scrollToEnd = scrollToEnd;
		return;
	}
	int first = pending ? readerLoad.index : self.co_firstImagePageIndex;
	NSRange range = NSMakeRange(first, !pending && secondImage ? 2 : 1);
	COReadingStep step = [self stepFromRange:range count:self.pageCount forward:NO];
	if (step.kind == COMoveWithin) {
		if (half) [self goTo:step.index array:nil];
		else [self displayPreviousRange:[ViewerPageNavigation previousRangeEndingAt:step.index spread:self.readsSpreads]
			scrollToEnd:scrollToEnd];
	} else if (step.kind == COMoveToSibling) {
		if (pending) {
			[readerLoad deferStep:half ? COReaderHalfPrevious : COReaderPrevious];
			readerLoad.scrollToEnd = scrollToEnd;
		} else [self crossBoundary:step from:COInputReader scrollToEnd:scrollToEnd];
	}
}

- (void)prevPage { [self moveBackwardHalfStep:NO scrollToEnd:NO]; }
- (void)halfprevPage { [self moveBackwardHalfStep:YES scrollToEnd:NO]; }

- (void)goToLast
{
	NSUInteger count = self.pageCount;
	if (!count) return;
	[self cancelNavigationFrom:COInputReader];
	if (nowPage < count || (readerLoad && !readerLoad.prefetch)) {
		useComposedImage = NO;
		NSUInteger width = MIN(count, self.readsSpreads ? 2 : 1);
		[self displayPreviousRange:NSMakeRange(count - width, width)];
	} else [self anchorLastPage];
}

- (void)anchorLastPage
{
	// The last page remains the destination even if the reader pairs it with
	// the preceding page. Neither view has to guess which page will fit.
	[readingAnchor release];
	readingAnchor = [[self positionAtIndex:self.pageCount - 1] retain];
}

-(void)goToFirst
{
	[self cancelInFlightLoad];
	useComposedImage = NO;
	[imageMutableArray removeAllObjects];
	nowPage = 0;
	[self lookahead];
	[self imageDisplay];
}

- (NSString *)co_bookmarkTitleForPage:(int)page
{
	NSEnumerator *enumerator = [bookmarkArray objectEnumerator];
	id object;
	while (object = [enumerator nextObject]) {
		if ([self bookmark:object matchesPage:page]) {
			return [object objectForKey:@"name"];
		}
	}
	return nil;
}

- (void)co_jumpToBookmarkPage:(int)page
{
	[ViewerPageNavigation performBookmarkJumpWithHost:self page:page title:[self co_bookmarkTitleForPage:page]];
}

- (NSNumber *)bookmarkPageForward:(BOOL)forward
{
	NSDictionary *next = [self.readingSequence bookmarkIn:bookmarkArray
		afterPage:@(self.nowPage) forward:forward];
	return next ? @([next[@"page"] intValue]) : nil;
}

- (void)nextBookmark
{
	[self moveToBookmarkForward:YES];
}

- (void)backBookmark
{
	[self moveToBookmarkForward:NO];
}

- (void)nextSubFolder
{
	if (![imageLoader hasMultipleFolders]) return;
	[self collectReadyPages];
	int nextNow = [imageLoader nextFolder:nowPage];
	[self goTo:nextNow array:nil];
}

- (void)prevSubFolder
{
	if (![imageLoader hasMultipleFolders]) return;
	[self collectReadyPages];
	int prevNow;
	if (secondImage) {
		prevNow = [imageLoader prevFolder:nowPage-1];
	} else {
		prevNow = [imageLoader prevFolder:nowPage];
	}
	[self goTo:prevNow array:nil];
}

- (void)moveOriginalForward:(BOOL)forward
{
	if (!self.pageCount) return;
	// The original panel can be showing either side of a spread or a
	// neighboring cover. Its step consumes precisely that one item.
	COReadingStep step = [self stepFromRange:NSMakeRange(originalPageIndex, 1) count:self.pageCount forward:forward];
	if (step.kind == COMoveToSibling) {
		[self crossBoundary:step from:COInputOriginal scrollToEnd:NO];
		return;
	}
	if (step.kind != COMoveWithin) return;
	[self cancelNavigationFrom:COInputOriginal];
	int target = step.index;
	if (self.isBookShelf || target < self.co_firstImagePageIndex || target > self.co_secondImagePageIndex) {
		if (forward || self.isBookShelf) [self goTo:target array:nil];
		else [self displayPreviousRange:[ViewerPageNavigation previousRangeEndingAt:target spread:self.readsSpreads]];
	} else if (readerLoad && !readerLoad.prefetch) {
		// Returning to a visible original still supersedes the pending move.
		[self cancelInFlightLoad];
	}
	[self displayOriginalPageAtIndex:target];
}

- (void)nextOriginal { [self moveOriginalForward:YES]; }
- (void)prevOriginal { [self moveOriginalForward:NO]; }

- (void)cancelWheelMove
{
	[wheelTimer invalidate];
	wheelTimer = nil;
}

- (void)goTo:(int)page array:(NSArray*)array
{
	[ViewerPageNavigation performJumpWithHost:self index:page];
}

- (void)addBookmark
{
	if (imageLoader.showsEmptyPlaceholder) return;
	if (!secondImage) {
		[self addBookmarkWithPage:nowPage];
	} else {
		[self addBookmarkWithPage:nowPage-1];
	}
	[self setInfoString:NSLocalizedString(@"Add Bookmark", @"")];
}
- (BOOL)isBookmarkedPage:(int)page
{
	for (NSDictionary *bookmark in bookmarkArray)
		if ([self bookmark:bookmark matchesPage:page]) return YES;
	return NO;
}
- (BOOL)removeBookmark
{
	BOOL b = NO;
	if (!secondImage) {
		b = [self removeBookmarkWithPage:nowPage];
	} else {
		b = [self removeBookmarkWithPage:nowPage-1];
		if (!b) {
			b = [self removeBookmarkWithPage:nowPage];
		}
	}
	if (b) [self setInfoString:NSLocalizedString(@"Remove Bookmark", @"")];
	return b;
}

- (void)goToPar:(float)par
{
	[ViewerPageNavigation performGotoPercentWithHost:self percent:par];
}


static NSString *COPagePairingMark(int first, BOOL paired)
{
	return paired ? [NSString stringWithFormat:@"%d-%d", first, first + 1] : @(first).stringValue;
}

// Marks are appended in edit order. Older versions could leave both "4" and "3-4".
+ (void)removeSupersededPagePairingsFrom:(NSMutableArray *)marks
{
	if (marks.count < 2) return;
	NSMutableIndexSet *claimed = [NSMutableIndexSet indexSet];
	for (NSUInteger i = marks.count; i > 0; --i) {
		NSString *mark = marks[i - 1];
		if (![mark isKindOfClass:NSString.class]) continue;
		int first = mark.intValue;
		BOOL paired = [mark containsString:@"-"];
		if (first < 1 || first == INT_MAX || ![mark isEqualToString:COPagePairingMark(first, paired)]) continue;
		NSRange pages = NSMakeRange(first, paired ? 2 : 1);
		if ([claimed intersectsIndexesInRange:pages]) [marks removeObjectAtIndex:i - 1];
		[claimed addIndexesInRange:pages];
	}
}

+ (void)appendPairingAtPage:(int)first paired:(BOOL)paired toMarks:(NSMutableArray *)marks
{
	[marks addObject:COPagePairingMark(first, paired)];
	[self removeSupersededPagePairingsFrom:marks];
}

- (void)recordImagePairingAtPage:(int)first paired:(BOOL)paired
{
	NSDictionary *a = [self shelfItemAtIndex:first - 1], *b = paired ? [self shelfItemAtIndex:first] : nil;
	if (!a || (paired && !b)) return;
	NSArray *edit = paired ? @[a, b] : @[a];
	NSMutableArray *pairings = [NSMutableArray array];
	for (NSArray *pair in readingSession.imagePairings) {
		BOOL superseded = NO;
		for (NSDictionary *item in pair) {
			id key = item[@"fileIdentity"] ?: item[@"temppath"];
			if ([key isEqual:a[@"fileIdentity"] ?: a[@"temppath"]] ||
				[key isEqual:b[@"fileIdentity"] ?: b[@"temppath"]]) superseded = YES;
		}
		if (!superseded) [pairings addObject:pair];
	}
	[pairings addObject:edit];
	readingSession.imagePairings = pairings;
}

- (void)savePairingAtPage:(int)first paired:(BOOL)paired
{
	if (first < 1 || first > [self pageCount] - (paired ? 1 : 0)) return;
	if (paired && ![readingSequence canStartSpreadAtIndex:first - 1]) return;
	[Controller appendPairingAtPage:first paired:paired toMarks:marksArray];
	if (imageLoader.usesImagePages) [self recordImagePairingAtPage:first paired:paired];
	if (readingSession.bookShuffle) {
		[readingSession.remembered updatePairings:self.currentPagePairings inSequence:readingSequence];
		[readingSession.returnLocation updatePairings:self.currentPagePairings inSequence:readingSequence];
	} else if (rememberBookSettings) {
		NSString *key = imageLoader.usesImagePages ? @"imagePairings" : @"marks";
		[self recordReadingChanges:@{key:[NSArray arrayWithArray:self.currentPagePairings]} context:self];
	}
}

- (void)recordPairingAtPage:(int)first paired:(BOOL)paired
{
	[self savePairingAtPage:first paired:paired];
	[thumController didChangePairingInRange:NSMakeRange(first - 1, paired ? 2 : 1)];
}

- (void)co_performSwitchSingle
{
	if (!imageLoader.supportsSpreads) return;
	[self cancelSwitchback];
	if (readerLoad.pairingEnd) {
		[self cancelInFlightLoad];
		return;
	}
	[self collectReadyPages];
	if (readerLoad && !readerLoad.prefetch) {
		readerLoad.pairOnArrival = !readerLoad.pairOnArrival;
		return;
	}
	if (!firstImage) return;
	if (secondImage) {
		if (imageLoader.usesImagePages && ![readingSequence canPairImage:firstImage withImage:secondImage atIndex:nowPage - 2]) return;
		[imageMutableArray insertObject:secondImage atIndex:0];
		[secondImage release];
		secondImage = nil;
		[imageView setImage:firstImage];
		nowPage--;
		// The last page is no longer part of the visible range.
		[readingAnchor release];
		readingAnchor = nil;
		[self recordPairingAtPage:nowPage paired:NO];
	} else if (![readingSequence canStartSpreadAtIndex:nowPage - 1]) {
		[self pairWithPreviousPage];
		return;
	} else {
		if (!imageMutableArray.count) {
			if (!readerLoad) [self scheduleLookaheadComposing:NO];
			readerLoad.pairOnArrival = !readerLoad.pairOnArrival;
			return;
		}
		if (![readingSequence canPairImage:firstImage withImage:imageMutableArray.firstObject atIndex:nowPage - 1]) return;
		secondImage = [[imageMutableArray objectAtIndex:0] retain];
		[imageMutableArray removeObjectAtIndex:0];
		// The composed-image cache is keyed by the last page of the spread.
		nowPage++;
		[self recordPairingAtPage:nowPage - 1 paired:YES];
		[self composeImage];
	}
	preservedCoverPage = 0;
	[readingSession showRange:NSMakeRange(self.co_firstImagePageIndex, secondImage ? 2 : 1) inSequence:readingSequence];
	[self scheduleLookaheadComposing:self.readsSpreads];
	[self setPageTextField];
}

// Update both commands before AppKit validates the visible items in Go.
- (void)menuNeedsUpdate:(NSMenu *)menu
{
	NSMenuItem *forward = [menu itemWithTag:COViewerForwardOnePage];
	if (forward.action != @selector(performViewerMenuAction:)) return;
	COViewerCommand *command = [self.displayActions commandForAction:COViewerForwardOnePage];
	BOOL hidden = command.state == COCommandUnavailable || command.action != COViewerForwardOnePage;
	forward.hidden = hidden;
	[menu itemWithTag:COViewerBackOnePage].hidden = hidden;
}

static NSArray<NSNumber *> *COSlideshowPresets(void)
{
	return @[@1, @2, @3, @5, @10, @15, @30, @60];
}

static NSString *COIntervalTitle(double seconds)
{
	return [NSString localizedStringWithFormat:NSLocalizedString(@"%@ sec", @""), @(round(seconds * 10) / 10)];
}

- (void)installSlideshowIntervalsInMenu:(NSMenu *)menu
{
	menu.delegate = self;
	NSMenuItem *standard = [menu addItemWithTitle:@"" action:@selector(changeSlideshowInterval:) keyEquivalent:@""];
	standard.target = self;
	for (NSNumber *seconds in COSlideshowPresets()) {
		NSMenuItem *item = [menu addItemWithTitle:COIntervalTitle(seconds.doubleValue)
										   action:@selector(changeSlideshowInterval:) keyEquivalent:@""];
		item.representedObject = seconds;
		item.target = self;
	}
	NSMenuItem *custom = [menu addItemWithTitle:NSLocalizedString(@"Custom…", @"")
										 action:@selector(customSlideshowInterval:) keyEquivalent:@""];
	custom.target = self;
}

- (NSTimeInterval)slideshowInterval
{
	return COSlideshowDelay(slideshowIntervalOverride > 0 ? slideshowIntervalOverride : [defaults doubleForKey:@"SlideshowDelay"]);
}

- (void)validateSlideshowIntervalItem:(NSMenuItem *)item
{
	BOOL selected = NO;
	if (item.action == @selector(customSlideshowInterval:)) {
		selected = slideshowIntervalOverride > 0 && ![COSlideshowPresets() containsObject:@(slideshowIntervalOverride)];
		item.title = selected ? [NSString stringWithFormat:NSLocalizedString(@"Custom (%@)…", @""), COIntervalTitle(slideshowIntervalOverride)]
							  : NSLocalizedString(@"Custom…", @"");
	} else if (item.representedObject) {
		selected = slideshowIntervalOverride == [item.representedObject doubleValue];
	} else {
		selected = slideshowIntervalOverride == 0;
		item.title = [NSString stringWithFormat:NSLocalizedString(@"Default (%@)", @""),
					  COIntervalTitle(COSlideshowDelay([defaults doubleForKey:@"SlideshowDelay"]))];
	}
	item.state = selected ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)scheduleSlideshowTimer
{
	if (!slideshowActivity) {
		slideshowActivity = [[NSProcessInfo.processInfo beginActivityWithOptions:NSActivityIdleDisplaySleepDisabled
			reason:NSLocalizedString(@"Slideshow", @"")] retain];
	}
	[timer invalidate];
	timer = [NSTimer scheduledTimerWithTimeInterval:self.slideshowInterval target:self
										  selector:@selector(doSlideshow) userInfo:nil repeats:YES];
}

- (void)changeSlideshowInterval:(NSMenuItem *)sender
{
	slideshowIntervalOverride = [sender.representedObject doubleValue];
	if (timer) [self scheduleSlideshowTimer];
}

- (void)customSlideshowInterval:(NSMenuItem *)sender
{
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"Slide Interval", @"");
	alert.informativeText = NSLocalizedString(@"Enter a value from 0.1 to 300 seconds.", @"");
	[alert addButtonWithTitle:NSLocalizedString(@"OK", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
	NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)] autorelease];
	NSNumberFormatter *format = [[[NSNumberFormatter alloc] init] autorelease];
	format.numberStyle = NSNumberFormatterDecimalStyle;
	format.usesGroupingSeparator = NO;
	format.maximumFractionDigits = 1;
	field.stringValue = [format stringFromNumber:@(self.slideshowInterval)];
	alert.accessoryView = field;
	alert.window.initialFirstResponder = field;
	while ([alert runModal] == NSAlertFirstButtonReturn) {
		double seconds = [format numberFromString:field.stringValue].doubleValue;
		if (COIsValidSlideshowDelay(seconds)) {
			slideshowIntervalOverride = round(seconds * 10) / 10;
			if (timer) [self scheduleSlideshowTimer];
			break;
		}
		NSBeep();
		[field selectText:nil];
	}
}

- (BOOL)stopSlideshow
{
	if (!timer) return NO;
	[timer invalidate];
	timer = nil;
	if (slideshowActivity) {
		[NSProcessInfo.processInfo endActivity:slideshowActivity];
		[slideshowActivity release];
		slideshowActivity = nil;
	}
	[imageView setSlideshow:NO];
	if ([window respondsToSelector:@selector(refreshCursorAutoHide)]) {
		[(CustomWindow *)window refreshCursorAutoHide];
	}
	return YES;
}

- (IBAction)slideshow:(id)sender
{
	if (self.readerActions && window.isVisible) {
		[NSCursor setHiddenUntilMouseMoves:YES];
		if (![self stopSlideshow]) {
			[self scheduleSlideshowTimer];
			[imageView setSlideshow:YES];
		}
		if ([window respondsToSelector:@selector(refreshCursorAutoHide)]) {
			[(CustomWindow *)window refreshCursorAutoHide];
		}
	}
}

-(void)doSlideshow
{
	// Opening a sibling is asynchronous. A second request would cancel the first.
	if (self.isOpeningBook || !self.readerActions) return;
	[self collectReadyPages];
	useComposedImage = YES;
	[self imageDisplay];
}

- (void)switchSingleWithPage:(int)page
{
	if (!imageLoader.supportsSpreads) return;
	if (secondImage && page == [self nowPage]) {
		[self co_performSwitchSingle];
	} else if (secondImage && page == nowPage) {
		// The pointer can identify the second image of the visible spread.
		[self savePairingAtPage:page paired:NO];
		[self goTo:page - 1 array:nil];
		[thumController didChangePairingInRange:NSMakeRange(page - 1, 1)];
	} else {
		[self collectReadyPages];
		[self recordPairingAtPage:page paired:NO];
	}
}

- (void)switchBindWithPage:(int)page
{
	if (!imageLoader.supportsSpreads) return;
	int count = [self pageCount];
	if (page < 1 || page > count || count < 2) return;
	int first = [readingSequence pairingStartForIndex:page - 1] + 1;
	if (!first) return;
	if (!secondImage && page == nowPage) {
		[self co_performSwitchSingle];
	} else if (firstImage && NSIntersectionRange(readingSession.displayedRange, NSMakeRange(first - 1, 2)).length) {
		// An explicit pair wins over a spread that used either neighbor.
		[self savePairingAtPage:first paired:YES];
		// Preserve the image that was being read, whether it now opens
		// alone or as the second half of the requested pair.
		[self goTo:MIN(first - 1, self.co_firstImagePageIndex) array:nil];
		[thumController didChangePairingInRange:NSMakeRange(first - 1, 2)];
	} else {
		[self collectReadyPages];
		[self recordPairingAtPage:first paired:YES];
	}
}

// A deletion can remove several named entries at one position. Keep just
// those entries and their list indexes, never an entire book or a snapshot
// of unrelated marks. Sorting changes page numbers, not the item identity.
- (BOOL)changeBookmarkIndexes:(NSIndexSet *)indexes inserting:(NSArray *)marks item:(NSString *)item
					  action:(NSString *)name
{
	if (self.activeGrid) return NO;
	NSArray *bookmarks = bookmarkArray;
	NSUndoManager *manager = self.bookmarkUndoManager;
	BOOL replay = manager.isUndoing || manager.isRedoing;
	NSArray *inverse = nil;
	NSMutableArray *updated = [NSMutableArray arrayWithArray:bookmarks];
	if (marks) {
		if (indexes.lastIndex >= bookmarks.count + marks.count) return NO;
		if (replay && (imageLoader.mode == COImageLoaderModeDirectory || imageLoader.searchResults)) {
			marks = [self mappedShelfBookmarks:marks loader:imageLoader];
		} else if (replay && item) {
			NSUInteger page = [readingSequence.items indexOfObject:item];
			if (page == NSNotFound) return NO;
			NSMutableArray *mapped = [NSMutableArray arrayWithCapacity:marks.count];
			for (NSDictionary *mark in marks) {
				NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithDictionary:mark];
				NSNumber *number = @(page + 1);
				copy[@"page"] = [mark[@"page"] isKindOfClass:NSString.class] ? number.stringValue : number;
				[mapped addObject:copy];
			}
			marks = mapped;
		}
		[updated insertObjects:marks atIndexes:indexes];
	} else {
		if (indexes.lastIndex >= bookmarks.count) return NO;
		inverse = [bookmarks objectsAtIndexes:indexes];
		[updated removeObjectsAtIndexes:indexes];
	}
	if (![self commitBookmarkList:updated.count ? updated : nil]) return NO;
	BOOL begin = manager.groupingLevel == 0;
	if (begin) [manager beginUndoGrouping];
	[manager registerUndoWithTarget:self handler:^(Controller *target) {
		[target changeBookmarkIndexes:indexes inserting:inverse item:item action:name];
	}];
	[manager setActionName:name];
	if (begin) [manager endUndoGrouping];
	[self setBookmarkMenu];
	return YES;
}

- (BOOL)removeBookmarkWithPage:(int)page
{
	return [self removeBookmarkAtPosition:[self positionAtIndex:page - 1]];
}

- (BOOL)removeBookmarkAtPosition:(COReadingPosition *)position
{
	if (self.activeGrid || ![position belongsTo:readingSequence] || position.displayedFileHasChanged) return NO;
	NSIndexSet *matches = [bookmarkArray indexesOfObjectsPassingTest:^BOOL(NSDictionary *mark, NSUInteger index, BOOL *stop) {
		return [mark[@"page"] intValue] == position.index + 1 && [position.sequence containsBookmark:mark];
	}];
	if (!matches.count) return NO;
	return [self changeBookmarkIndexes:matches inserting:nil item:position.item action:NSLocalizedString(@"Bookmark Removal", @"")];
}

- (void)addBookmarkWithPage:(int)page
{
	[self addBookmarkAtPosition:[self positionAtIndex:page - 1]];
}

- (void)addBookmarkAtPosition:(COReadingPosition *)position
{
	if (self.activeGrid || ![position belongsTo:readingSequence] || position.displayedFileHasChanged) return;
	NSUInteger count = bookmarkArray.count;
	NSString *name = position.cover ? [position.sequence.loader displayNameForItem:position.item] : [NSString stringWithFormat:@"bookmark%lu", count + 1];
	NSMutableDictionary *mark = [NSMutableDictionary dictionaryWithDictionary:@{@"name":name, @"page":@(position.index + 1).stringValue}];
	if (position.sequence.loader.mode == COImageLoaderModeDirectory || position.sequence.loader.searchResults) {
		NSDictionary *item = [self shelfItemForPosition:position];
		if (!item) return;
		mark[@"shelfItem"] = item;
	}
	[self changeBookmarkIndexes:[NSIndexSet indexSetWithIndex:count] inserting:@[mark]
		item:position.item action:NSLocalizedString(@"Bookmark Addition", @"")];
}
- (void)reportChangedOriginal
{
	if (!window || window.attachedSheet) { NSBeep(); return; }
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"The original file could not be verified.", @"");
	alert.informativeText = NSLocalizedString(@"Reopen the item and check its contents before moving it to the Trash.", @"");
	[alert beginSheetModalForWindow:window completionHandler:nil];
}

- (void)confirmTrashOfFile:(COOriginalFile *)file completion:(void (^)(BOOL))completion
{
	if (!window || window.attachedSheet) return;
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"Move to Trash", @"");
	alert.informativeText = [NSString localizedStringWithFormat:
		NSLocalizedString(@"Do you really want to move %@ to the trash?", @""), file.path.lastPathComponent];
	if (self.navigationRoute)
		alert.informativeText = [alert.informativeText stringByAppendingFormat:@"\n%@", file.path.stringByDeletingLastPathComponent];
	[alert addButtonWithTitle:NSLocalizedString(@"Move to Trash", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")].keyEquivalent = @"\e";
	[alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse result) {
		completion(result == NSAlertFirstButtonReturn);
	}];
}

- (BOOL)moveOriginalToTrash:(COOriginalFile *)file error:(NSError **)error
{
	return [NSFileManager.defaultManager trashItemAtURL:[NSURL fileURLWithPath:file.path] resultingItemURL:NULL error:error];
}

- (void)trashPosition:(COReadingPosition *)position
{
	id<COReaderActions> target = self.readerActions;
	if (!target || ![position belongsTo:target.context.readingSequence]) return;
	COOriginalFile *file = position.originalForFileAction;
	if (!file || self.navigationRoute.volumeHasChanged) { [self reportChangedOriginal]; return; }
	[self confirmTrashOfFile:file completion:^(BOOL confirmed) {
		if (!confirmed || !target.current) return;
		if (!file.isUnchanged || self.navigationRoute.volumeHasChanged) { [self reportChangedOriginal]; return; }
		NSError *error = nil;
		if (![self moveOriginalToTrash:file error:&error] && error) [NSApp presentError:error];
	}];
}
@end
