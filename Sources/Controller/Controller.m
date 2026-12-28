#import "COReaderInternal.h"
#import "COReadingNavigationInternal.h"
#import "COImageOrder.h"
#import "COSavedSearch.h"
#import "COSmartQuery.h"
#import "COAppearanceStore.h"
#import "COBookRecords.h"
#import "COPreviewCache.h"
#import "cooViewer-Swift.h"
#import "CustomWindow.h"
#import "BookmarkController.h"
#import "CustomImageView.h"
#import "AccessoryView.h"
#import "COFolderThumbnailLayout.h"
#import "COFolderPreview.h"
#import "COShelfCache.h"
#import "COParentPreview.h"
#import "COPositionKeyboard.h"
#import "FullImagePanel.h"
#import "FullImageView.h"
#import "ThumbnailController.h"
#import "PreferenceController.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <sys/fsgetpath.h>
#include <sys/mount.h>
#include <sys/stat.h>

static NSImage *COComposeSpread(NSImage *image1, NSImage *image2, NSRect fullscreenRect,
	int fitScreenMode, int maxEnlargement, int interpolation, int readMode);

static BOOL COConfirm(NSString *title, NSString *message)
{
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = title;
	alert.informativeText = message;
	[alert addButtonWithTitle:NSLocalizedString(@"OK", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")];
	return alert.runModal == NSAlertFirstButtonReturn;
}

static NSString *COPathForHistoryLookup(NSString *path)
{
	if (path == nil) {
		return nil;
	}
	return [path precomposedStringWithCanonicalMapping];
}

static BOOL COPathsEqualForHistoryLookup(NSString *a, NSString *b)
{
	NSString *normalizedA = COPathForHistoryLookup(a);
	NSString *normalizedB = COPathForHistoryLookup(b);
	return (normalizedA != nil && normalizedB != nil && [normalizedA isEqualToString:normalizedB]);
}

// Finder and an enumerated directory can use different Unicode spellings.
// Keep the spelling from the loader for selection, sorting and cache keys.
static NSUInteger COIndexOfPath(NSArray<NSString *> *paths, NSString *path)
{
	if (!path.length) return NSNotFound;
	NSUInteger exactIndex = [paths indexOfObject:path];
	if (exactIndex != NSNotFound) return exactIndex;
	NSString *normalized = COPathForHistoryLookup(path);
	return [paths indexOfObjectPassingTest:^BOOL(NSString *candidate, NSUInteger index, BOOL *stop) {
		return [COPathForHistoryLookup(candidate) isEqualToString:normalized];
	}];
}

static NSString *CORenamedBookPath(NSDictionary *entry)
{
	NSString *folder = [entry[@"temppath"] stringByDeletingLastPathComponent];
	NSDictionary *identity = entry[@"fileIdentity"];
	struct statfs volume;
	if (!folder.length || ![identity[@"file"] isKindOfClass:NSNumber.class] || statfs(folder.fileSystemRepresentation, &volume) != 0 || !(volume.f_flags & MNT_LOCAL)) return nil;

	char buffer[PATH_MAX];
	if (fsgetpath(buffer, sizeof(buffer), &volume.f_fsid, [identity[@"file"] unsignedLongLongValue]) <= 0) return nil;
	NSString *candidate = [NSFileManager.defaultManager stringWithFileSystemRepresentation:buffer length:strlen(buffer)];
	// A move to another directory still uses the existing alias / confirmation flow.
	if (!COPathsEqualForHistoryLookup(candidate.stringByDeletingLastPathComponent.stringByStandardizingPath,
									 folder.stringByStandardizingPath)) return nil;
	return [identity isEqual:COBookFileIdentity(candidate)] ? candidate : nil;
}

@interface COBoundViewerActions : NSObject <COReaderActions, COGridActions, COOriginalActions>
@property (nonatomic, readonly) COInputSurface surface;
- (instancetype)initWithController:(Controller *)controller grid:(ThumbnailController *)grid original:(FullImagePanel *)panel;
@end

// These are the two execution endpoints of a resolved command.
@interface Controller (ReaderCommands)
- (void)readerKeyAction:(NSEvent *)event;
- (void)readerRemoteAction:(NSString *)characters repeating:(BOOL)repeating;
- (void)co_performContextMenu;
- (void)showOriginal:(COReadingPosition *)position onRight:(BOOL)right;
- (void)trashPosition:(COReadingPosition *)position;
- (void)performReaderCommand:(COViewerCommand *)command binding:(NSDictionary *)binding slideshow:(BOOL)slideshow;
@end
@interface ThumbnailController (GridCommands)
- (COThumbnailCell *)cellForPosition:(COReadingPosition *)position;
- (BOOL)usesSpreads;
- (BOOL)defaultSpreads;
- (int)pairingPageForCell:(COThumbnailCell *)cell;
- (COReadingPosition *)readingPositionForCell:(COThumbnailCell *)cell;
- (void)performGridCommand:(COViewerCommand *)command repeating:(BOOL)repeating;
@end

@interface Controller ()
{
	NSMutableArray *secondaryDisplayCoverWindows;
	NSOperationQueue *coverQueue;
	int shelfColumns;
	int shelfStep;
	int suspendedFitScreenMode;
	NSMutableDictionary<NSString *, NSImage *> *shelfCovers;
	COShelfCache *recentShelf;
	COShelfSnapshot *parentShelf;
	NSString *lastReadingLocation;
	COFolderPreviewCache *folderPreviews;
	COParentPreview *parentPreview;
	// While choosing items across a document, its page grid stands in for
	// the folder listing. Closing the grid starts reading that document.
	COOpenIntent *documentBrowser;
	COGridExploration *exploration;
	COSearchRoute *searchRoute;
	COSearchOperation *searchOperation;
	BOOL explicitOpenAtLaunch;
	COReadingFilterEditor *filterEditor;
	NSString *readingQuery;
	COSmartQuery *smartQuery;
	NSOperation *queryOperation;
	COImageLoader *photoOrigin;
	int photoOriginAnchor;
	NSDictionary *progressBeforeEmpty;
	NSUInteger originalInputGeneration;
	int sortMode;
	int preShuffleSortMode;  // sort mode to restore when shuffle is deactivated
	BOOL sortDescending;
	BOOL savedPageOrderDescending;
	int readMode;
	COBookmarkMove *bookmarkMove;
	COBookRecords *bookRecords;
	COBookmarkRevision *bookmarkRevision;
	COPositionKeyboard *positionKeyboard;
	ShortcutReferenceWindow *shortcutReferenceWindow;
	ShortcutMigration *shortcutMigration;
	BOOL shortcutRefreshPending;
}
@property (nonatomic, retain) COSearchSelection *temporarySelection, *temporaryGridSelection;
- (COBookRecords *)bookRecords;
- (void)cancelSearch;
- (void)startSearch:(NSMutableDictionary *)request;
- (void)finishSearch:(COSearchOperation *)operation request:(NSMutableDictionary *)request;
- (NSDictionary *)bookReferenceForPath:(NSString *)path;
- (BOOL)showSearch:(COSearchRoute *)route selecting:(NSString *)child asGrid:(BOOL)grid;
- (COViewerCommand *)commandForAction:(int)action;
- (BOOL)performNavigationCommand:(COViewerCommand *)command;
- (void)clearShelfCovers;
- (COBookPresentation *)presentationForLoader:(COImageLoader *)loader overrides:(NSDictionary *)overrides;
- (COBookPresentation *)presentationForLoader:(COImageLoader *)loader settings:(NSDictionary *)settings
										 key:(NSString *)key recovery:(NSString *)recovery;
- (void)commitSettingsForPresentation:(COBookPresentation *)presentation;
- (NSDictionary *)historyEntry:(NSString *)list path:(NSString *)path loader:(COImageLoader *)loader index:(int *)index;
- (void)openPageLoadDidFinish:(NSDictionary *)loadInfo;
- (void)finishExploration:(NSDictionary *)info;
- (COGridExploration *)explorationForListing:(NSDictionary *)info record:(NSDictionary *)record;
- (void)publishExploration:(COGridExploration *)grid prepared:(COBookPresentation *)prepared;
- (void)prepareImageGridForOpening:(NSMutableDictionary *)info read:(COReaderLoad *)read last:(BOOL)last;
- (void)dismissExploration;
- (NSRange)rangeForLocation:(COReadingLocation *)location loader:(COImageLoader *)loader relocating:(BOOL)relocate;
- (void)applyLayoutSettings;
- (void)loadKeyboardBindings;
- (void)configureShortcutGuide;
- (COReadingSettings)readingSettingsForCurrentBook;
- (void)applyReadingDefaultsResettingOverrides:(BOOL)reset;
- (void)updateReadingLocation;
- (void)setDisplayFitMode:(int)mode;
- (void)setCurrentBookPath:(NSString *)path;
- (BOOL)co_syncSecondaryDisplayBackground;
- (NSColor *)co_viewBackgroundColor;
- (NSColor *)co_effectiveSecondaryDisplayColor;
- (BOOL)co_shouldShowSecondaryDisplayCover;
- (void)co_removeSecondaryDisplayCoverWindows;
- (void)co_updateSecondaryDisplayCoverWindows;
- (void)co_applicationDidChangeScreenParameters:(NSNotification *)notification;
@end

@implementation Controller
@synthesize fitScreenMode, canScrollMode;
static const int DIALOG_OK		= 128;
static const int DIALOG_CANCEL	= 129;
// Saved page numbers that count the child folders listed among a folder's pages.
static NSString *const COPagesListFoldersKey = @"pagesListFolders";

+ (void)initialize
{
	if (self == [Controller class]) {
		[NSWindow setAllowsAutomaticWindowTabbing:NO];
	}
}

- (BOOL)co_syncSecondaryDisplayBackground
{
	if ([defaults objectForKey:@"SyncSecondaryDisplayBackground"] != nil) {
		return [defaults boolForKey:@"SyncSecondaryDisplayBackground"];
	}
	return ([defaults integerForKey:@"SecondaryDisplayMode"] != 0);
}

- (NSColor *)co_viewBackgroundColor
{
	return COStoredColor(defaults, @"ViewBackGroundColor", NSColor.blackColor);
}

- (NSColor *)co_effectiveSecondaryDisplayColor
{
	if ([self co_syncSecondaryDisplayBackground]) {
		return [[self co_viewBackgroundColor] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace] ?: NSColor.blackColor;
	}
	return nil;
}

- (BOOL)co_shouldShowSecondaryDisplayCover
{
	if (![self co_syncSecondaryDisplayBackground]) {
		return NO;
	}
	if (![window isFullScreen]) {
		return NO;
	}
	if (![NSApp isActive]) {
		return NO;
	}
	if (![window isVisible]) {
		return NO;
	}
	if (![window isKeyWindow] && ![window isMainWindow]) {
		return NO;
	}
	return ([[NSScreen screens] count] > 1);
}



- (void)co_removeSecondaryDisplayCoverWindows
{
	for (NSWindow *coverWindow in secondaryDisplayCoverWindows) {
		[coverWindow orderOut:self];
		[coverWindow close];
	}
	[secondaryDisplayCoverWindows removeAllObjects];
}

- (NSScreen *)viewerScreen
{
	return window.screen ?: NSScreen.mainScreen;
}

- (void)co_updateSecondaryDisplayCoverWindows
{
	NSScreen *primaryScreen;
	NSColor *coverColor;

	[self co_removeSecondaryDisplayCoverWindows];

	if (![self co_shouldShowSecondaryDisplayCover]) {
		return;
	}

	coverColor = [self co_effectiveSecondaryDisplayColor];
	if (coverColor == nil) {
		return;
	}

	primaryScreen = self.viewerScreen;
	if (primaryScreen == nil) {
		return;
	}

	if (secondaryDisplayCoverWindows == nil) {
		secondaryDisplayCoverWindows = [[NSMutableArray alloc] init];
	}

	// Cover every non-active display while the viewer window is in use.
	for (NSScreen *screen in [NSScreen screens]) {
		NSWindow *coverWindow;
		NSRect screenRect;
		BOOL isOpaque;

		if (screen == primaryScreen) {
			continue;
		}

		screenRect = [screen frame];
		screenRect.origin = NSZeroPoint;
		isOpaque = ([coverColor alphaComponent] >= 0.999);
		coverWindow = [[[NSWindow alloc] initWithContentRect:screenRect
													 styleMask:NSWindowStyleMaskBorderless
													   backing:NSBackingStoreBuffered
														 defer:NO
														screen:screen] autorelease];
		[coverWindow setReleasedWhenClosed:NO];
		[coverWindow setOpaque:isOpaque];
		[coverWindow setBackgroundColor:coverColor];
		[coverWindow setHasShadow:NO];
		[coverWindow setLevel:(NSMainMenuWindowLevel + 1)];
		[coverWindow setHidesOnDeactivate:NO];
		[coverWindow setIgnoresMouseEvents:YES];
		[coverWindow setCollectionBehavior:(NSWindowCollectionBehaviorCanJoinAllSpaces |
												 NSWindowCollectionBehaviorStationary |
											 NSWindowCollectionBehaviorFullScreenAuxiliary |
											 NSWindowCollectionBehaviorIgnoresCycle)];
		[coverWindow setExcludedFromWindowsMenu:YES];
		[coverWindow orderFront:self];
		[secondaryDisplayCoverWindows addObject:coverWindow];
	}
}

- (void)co_applicationDidChangeScreenParameters:(NSNotification *)notification
{
	[self co_updateSecondaryDisplayCoverWindows];
	if (secondImage) [self composeImage];
}

- (void)restoreViewerDeactivateBehavior
{
	if (!restoreFullscreenDeactivateState || window == nil) {
		return;
	}
	restoreFullscreenDeactivateState = NO;
	if ([window isFullScreen]) {
		[window setHidesOnDeactivate:YES];
	}
}

- (void)returnKeyToViewer
{
	if ([NSApp isActive] && [window isVisible] && ![fullImagePanel isVisible]) [window makeKeyAndOrderFront:self];
	[self updateReadingLocation];
}

- (void)cancelViewerActivation
{
	pendingViewerActivation = NO;
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(bringViewerToFront) object:nil];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restoreViewerDeactivateBehavior) object:nil];
	[self restoreViewerDeactivateBehavior];
}

- (void)scheduleBringViewerToFront
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restoreViewerDeactivateBehavior) object:nil];
	pendingViewerActivation = YES;
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(bringViewerToFront) object:nil];
	[self performSelector:@selector(bringViewerToFront) withObject:nil afterDelay:0.0];
	[self performSelector:@selector(bringViewerToFront) withObject:nil afterDelay:0.15];
}

- (void)orderViewerWindows
{
	// File opening can finish and present the grid before activation runs.
	NSWindow *front = thumController.isVisible ? thumController.thumbnailWindow : window;
	[window orderFrontRegardless];
	[front makeKeyAndOrderFront:self];
	[window makeMainWindow];
	[front makeKeyWindow];
}

- (void)bringViewerToFront
{
	if (!pendingViewerActivation || window == nil || NSApp.modalWindow) {
		return;
	}
	if ([window isFullScreen] && [window hidesOnDeactivate]) {
		[window setHidesOnDeactivate:NO];
		restoreFullscreenDeactivateState = YES;
	}
	[NSApp unhide:self];
	if ([NSRunningApplication respondsToSelector:@selector(currentApplication)]) {
		[[NSRunningApplication currentApplication] activateWithOptions:(NSApplicationActivateAllWindows | NSApplicationActivateIgnoringOtherApps)];
	} else {
		[NSApp activateIgnoringOtherApps:YES];
	}
	[self orderViewerWindows];
	if (pendingViewerActivation && [NSApp isActive]) {
		pendingViewerActivation = NO;
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(bringViewerToFront) object:nil];
	}
	if (restoreFullscreenDeactivateState) {
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(restoreViewerDeactivateBehavior) object:nil];
		[self performSelector:@selector(restoreViewerDeactivateBehavior) withObject:nil afterDelay:0.2
					  inModes:@[NSDefaultRunLoopMode, NSModalPanelRunLoopMode]];
	}
}

- (BOOL)isSlideshowRunning
{
	return timer != nil;
}

- (void)refreshSecondaryDisplayCoverWindows
{
	if ([NSApp isActive]) {
		[self co_updateSecondaryDisplayCoverWindows];
	}
}

// Older settings stored a single skip distance. Supply it at read time so
// opening the app never rewrites a customized binding or an Apple Remote.
static NSMutableArray *COCommonKeys(NSArray *rows, NSUserDefaults *settings)
{
	NSMutableArray *bindings = [rows mutableCopy];
	for (NSUInteger i = 0; i < bindings.count; ++i) {
		NSDictionary *row = bindings[i];
		int action = [row[@"action"] intValue];
		if ((action == 13 || action == 14) && !row[@"value"]) {
			NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:row];
			entry[@"value"] = @([settings integerForKey:@"SkipPage"] ?: 10);
			bindings[i] = entry;
		}
	}
	return [bindings autorelease];
}

-(void)awakeFromNib
{	
	imageLoader = nil;
	openPageLoadSequence = 0;
	archiveNavigationStack = [[NSMutableArray alloc] init];
	
	lookaheadQueue = [NSOperationQueue new];
	// One foreground worker can join or supersede a prefetch even while
	// that worker is waiting for a lower-priority disk request.
	lookaheadQueue.maxConcurrentOperationCount = 2;
	//composeLock = [[NSLock allocWithZone:NULL] init];
	
	[imageView setTarget:self];
	parentPreview = [[COParentPreview alloc] initWithController:self];
	
	
	
	defaults = [NSUserDefaults standardUserDefaults];	
	
#pragma mark default
	BOOL openLastFolder;
	BOOL fullscreen;
	
	NSMutableDictionary *appDefault = [NSMutableDictionary dictionary];
	
	if([NSObject respondsToSelector:@selector(finalize)]){
		bufferingMode = 1;
		[appDefault setObject:[NSNumber numberWithInt:bufferingMode] forKey:@"BufferingMode"];
	}
	openLastFolder = YES;
	fullscreen = YES;
	wheelSensitivity = 1.0;
	
	[appDefault setObject:[NSNumber numberWithBool:openLastFolder] forKey:@"OpenLastFolder"];
	[appDefault setObject:[NSNumber numberWithBool:fullscreen] forKey:@"Fullscreen"];

	appDefault[@"SlideshowDelay"] = @(CODefaultSlideshowDelay);
	[appDefault setObject:[NSNumber numberWithFloat:wheelSensitivity] forKey:@"WheelSensitivity"];
	[appDefault setObject:[NSNumber numberWithBool:NO] forKey:@"SortDescending"];
	
	[appDefault setObject:[NSNumber numberWithInt:0] forKey:@"PrevPageMode"];
	[appDefault setObject:[NSNumber numberWithInt:0] forKey:@"CanScrollMode"];
	[appDefault setObject:[NSNumber numberWithInt:2] forKey:@"PrevPagePageBarPositionMode"];
		
	[appDefault setObject:[NSNumber numberWithBool:YES] forKey:@"ShowPageBar"];
	[appDefault setObject:[NSNumber numberWithBool:YES] forKey:@"ShowNumber"];
	[appDefault setObject:[NSNumber numberWithBool:YES] forKey:@"PageNumAutoHide"];
	[appDefault setObject:[NSNumber numberWithBool:YES] forKey:@"PageBarAutoHide"];
	[appDefault setObject:[NSNumber numberWithBool:YES] forKey:@"PageBarShowThumbnail"];
	[appDefault setObject:[NSNumber numberWithBool:NO] forKey:@"DontHideMenuBar"];
	[appDefault setObject:[NSNumber numberWithInt:400] forKey:@"LoupeSize"];
	[appDefault setObject:[NSNumber numberWithFloat:4.0] forKey:@"LoupeRate"];
	
	[appDefault setObject:[NSNumber numberWithInt:10] forKey:@"OpenRecentLimit"];
	
	[defaults registerDefaults:appDefault];
	if (!COIsValidSlideshowDelay([defaults doubleForKey:@"SlideshowDelay"])) {
		[defaults setDouble:CODefaultSlideshowDelay forKey:@"SlideshowDelay"];
	}
	[self updateReadingMenus];
	[self installSlideshowIntervalsInMenu:intervalMenu];
	
	fitScreenMode = 0;
	rotateMode=0;
	
	shortcutMigration = [[PreferenceController installMissingKeyArraysInDefaults:defaults] retain];
	[self loadKeyboardBindings];
	
	if (![defaults arrayForKey:@"MouseArray"]) [PreferenceController setDefaultMouseArray];
	if (![defaults arrayForKey:@"MouseArrayMode2"]) [PreferenceController setDefaultMouseArrayMode2];
	if (![defaults arrayForKey:@"MouseArrayMode3"]) [PreferenceController setDefaultMouseArrayMode3];
	mouseArray = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArray"]];
	mouseArrayMode2 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArrayMode2"]];
	mouseArrayMode3 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArrayMode3"]];
	
	
	int skipPage = (int)[defaults integerForKey:@"SkipPage"];
	if (skipPage == 0) {
		skipPage = 10;
	}
	
	NSEnumerator *enu = [mouseArray objectEnumerator];
	id dic;
	id newDic;
	while (dic = [enu nextObject]) {
		if (![dic valueForKey:@"value"]) {
			switch ([[dic objectForKey:@"action"] intValue]) {
				case 5: case 19: case 20:
					newDic = [NSMutableDictionary dictionaryWithDictionary:dic];
					[newDic setObject:[NSNumber numberWithInt:skipPage] forKey:@"value"];
					[mouseArray replaceObjectAtIndex:[mouseArray indexOfObject:dic] withObject:newDic];
					break;
				default:
					break;
			}
		}
	}
	[defaults setObject:mouseArray forKey:@"MouseArray"];
	
#pragma mark normal
	interpolation = (int)[defaults integerForKey:@"Interpolation"];
	[imageView setInterpolation:interpolation];
	[defaults setInteger:interpolation forKey:@"Interpolation"];
    BOOL useCalayer = [defaults boolForKey:@"UseCALayer"];
    [imageView setUseCalayer:useCalayer];
    [defaults setBool:useCalayer forKey:@"UseCALayer"];
	
	
	cacheSize = MAX(0, (int)[defaults integerForKey:@"ImageCache"]);
	[defaults setInteger:cacheSize forKey:@"ImageCache"];
	screenCache = MAX(0, (int)[defaults integerForKey:@"ScreenCache"]);
	[defaults setInteger:screenCache forKey:@"ScreenCache"];
	int thumbnailCache = (int)[defaults integerForKey:@"ThumbnailCache"];
	[defaults setInteger:thumbnailCache forKey:@"ThumbnailCache"];
	
	/*history*/
	alwaysRememberLastPage = [defaults boolForKey:@"AlwaysRememberLastPage"];
	[defaults setBool:alwaysRememberLastPage forKey:@"AlwaysRememberLastPage"];
	
	goToLastPageMode = (int)[defaults integerForKey:@"GoToLastPage"];
	[defaults setInteger:goToLastPageMode forKey:@"GoToLastPage"];
	openRecentLimit = (int)[defaults integerForKey:@"OpenRecentLimit"];
	
	/*loupe*/
	int loupeSize = (int)[defaults integerForKey:@"LoupeSize"];
	if (!loupeSize) loupeSize = 400;
	[defaults setInteger:loupeSize forKey:@"LoupeSize"];
	float loupeRate = [defaults floatForKey:@"LoupeRate"];
	if (!loupeRate) loupeRate = 4.0;
	[defaults setFloat:loupeRate forKey:@"LoupeRate"];
	/*view*/
	NSColor *viewBackGround = [self co_viewBackgroundColor];
	[window setBackgroundColor:viewBackGround];

	fullscreen = [defaults boolForKey:@"Fullscreen"];

	bufferingMode = (int)[defaults integerForKey:@"BufferingMode"];
	[defaults setInteger:bufferingMode forKey:@"BufferingMode"];
	
	BOOL fitOriginal = [defaults boolForKey:@"FitOriginal"];
	[fullImagePanel setFitMode:fitOriginal];
	[defaults setBool:fitOriginal forKey:@"FitOriginal"];
	
	
	readMode = COReadingDefaults(defaults).readMode;
	

	
	
	rememberBookSettings = [defaults boolForKey:@"RememberBookSettings"];
	[defaults setBool:rememberBookSettings forKey:@"RememberBookSettings"];
	
	
	[self applyLayoutSettings];

	
	
	
	loopCheck = (int)[defaults integerForKey:@"LoopCheck"];
	
	
	pageBar = [defaults boolForKey:@"ShowPageBar"];
	if (![defaults dictionaryForKey:@"PageBarSize"]) {
		[defaults setObject:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:200],@"width",[NSNumber numberWithInt:15],@"height",nil]
					 forKey:@"PageBarSize"];
	}
	
	numberSwitch = [defaults boolForKey:@"ShowNumber"];
	maxEnlargement = (int)[defaults integerForKey:@"MaxEnlargement"];
	
	
	singleSetting = (int)[defaults integerForKey:@"SingleSetting"];
	if (!singleSetting) {
		singleSetting = 740;
	}
	[defaults setInteger:singleSetting forKey:@"SingleSetting"];
	
	
	readSubFolder = [defaults boolForKey:@"ReadSubFolder"];
	
	wheelSensitivity = [defaults floatForKey:@"WheelSensitivity"];
		[imageView wheelSetting:wheelSensitivity];
		[thumController wheelSetting:wheelSensitivity];
	
	prevPageMode = (int)[defaults integerForKey:@"PrevPageMode"];
	canScrollMode = (int)[defaults integerForKey:@"CanScrollMode"];

	
	[defaults setFloat:wheelSensitivity forKey:@"WheelSensitivity"];
	
	[defaults setInteger:loopCheck forKey:@"LoopCheck"];
	[defaults setBool:numberSwitch forKey:@"ShowNumber"];
	[defaults setInteger:maxEnlargement forKey:@"MaxEnlargement"];
	[defaults setBool:fullscreen forKey:@"Fullscreen"];
	[defaults setBool:readSubFolder forKey:@"ReadSubFolder"];

	
	
	screenCacheArray = [[ImageBufferCache alloc] init];
	cacheArray = [[ImageBufferCache alloc] init];
	imageMutableArray = [[NSMutableArray allocWithZone:NULL] init];
	bookmarkArray = [[NSMutableArray allocWithZone:NULL] init];
	currentBookSetting = [[NSMutableDictionary allocWithZone:NULL] init];
	marksArray = [[NSMutableArray allocWithZone:NULL] init];
	openLastFolder = [defaults boolForKey:@"OpenLastFolder"];
	[defaults setBool:openLastFolder forKey:@"OpenLastFolder"];
	[self.bookRecords migrateLegacyPathsWithResolver:^NSString *(NSDictionary *entry) {
		return [self pathForBookEntry:entry];
	}];
	[self setOpenRecentMenu];
	
	if ([defaults boolForKey:@"DontHideMenuBar"]) {
		[window setHideMenuBar:NO];
	} else {
		[window setHideMenuBar:YES];
	}
	[[NSNotificationCenter defaultCenter] addObserver:self 
											 selector:@selector(viewDidEndLiveResize:) 
												 name:@"ViewDidEndLiveResize"
											   object:imageView];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(co_applicationDidChangeScreenParameters:)
												 name:NSApplicationDidChangeScreenParametersNotification
											   object:nil];
	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(positionKeyboardChanged:)
		name:NSTextInputContextKeyboardSelectionDidChangeNotification object:nil];
	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(shortcutFocusChanged:)
		name:NSWindowDidBecomeKeyNotification object:nil];
    

    openLinkMode = (int)[defaults integerForKey:@"OpenLinkMode"];
	[defaults setInteger:openLinkMode forKey:@"OpenLinkMode"];

	changeCurrentFolderMode = (int)[defaults integerForKey:@"ChangeCurrentFolder"];
	[defaults setInteger:changeCurrentFolderMode forKey:@"ChangeCurrentFolder"];
	
	
	NSString *oldVersion = [defaults stringForKey:@"Version"];
#pragma mark only under 1.2b14
	if ([@"1.2b14" versionCompare:oldVersion] == NSOrderedDescending && [defaults stringForKey:@"Version"]) {
		NSColor *color = COStoredColor(defaults, @"PageBarBGColor", nil);
		if (color) COStoreAppearance(defaults, @"PageBarBGColor", [color colorWithAlphaComponent:0.8]);
	}
	if ([@"1.2b23" versionCompare:oldVersion] == NSOrderedDescending && [defaults stringForKey:@"Version"]) {
		NSArray *multiTouchMouseArray = [NSArray arrayWithObjects:
		 [NSDictionary dictionaryWithObjectsAndKeys:
		  [NSNumber numberWithInt:6],@"action",
		  [NSNumber numberWithInt:2000],@"button",
		  [NSNumber numberWithInt:0],@"modifier",
		  [NSNumber numberWithBool:YES],@"switchAction",
		  nil],
		 [NSDictionary dictionaryWithObjectsAndKeys:
		  [NSNumber numberWithInt:7],@"action",
		  [NSNumber numberWithInt:1000],@"button",
		  [NSNumber numberWithInt:0],@"modifier",
		  [NSNumber numberWithBool:YES],@"switchAction",
		  nil],
		 [NSDictionary dictionaryWithObjectsAndKeys:
		  [NSNumber numberWithInt:14],@"action",
		  [NSNumber numberWithInt:4000],@"button",
		  [NSNumber numberWithInt:0],@"modifier",
		  nil],
		 [NSDictionary dictionaryWithObjectsAndKeys:
		  [NSNumber numberWithInt:15],@"action",
		  [NSNumber numberWithInt:3000],@"button",
		  [NSNumber numberWithInt:0],@"modifier",
		  nil],
		 [NSDictionary dictionaryWithObjectsAndKeys:
		  [NSNumber numberWithInt:49],@"action",
		  [NSNumber numberWithInt:7000],@"button",
		  [NSNumber numberWithInt:0],@"modifier",
		  nil],
		 [NSDictionary dictionaryWithObjectsAndKeys:
		  [NSNumber numberWithInt:50],@"action",
		  [NSNumber numberWithInt:8000],@"button",
		  [NSNumber numberWithInt:0],@"modifier",
		  nil],
		 [NSDictionary dictionaryWithObjectsAndKeys:
		  [NSNumber numberWithInt:63],@"action",
		  [NSNumber numberWithInt:6000],@"button",
		  [NSNumber numberWithInt:0],@"modifier",
		  nil],
		 [NSDictionary dictionaryWithObjectsAndKeys:
		  [NSNumber numberWithInt:64],@"action",
		  [NSNumber numberWithInt:5000],@"button",
		  [NSNumber numberWithInt:0],@"modifier",
		  nil],
		nil];
		[mouseArray addObjectsFromArray:multiTouchMouseArray];
		[defaults setObject:mouseArray forKey:@"MouseArray"];
	}
	[self setupRemoteControl];
	
	[imageView setPreferences];
}


- (void)applyInputBindings
{
	[self configureShortcutGuide];
	NSMutableArray *base = [NSMutableArray arrayWithArray:keyArray];
	[fullImagePanel setPageKey:[ViewerActionResolver originalImageBindings:base actualSize:keyArrayMode3 ?: @[]]];
	[thumController setPageKey:base];
	NSArray *width = [ViewerActionResolver scrollBindings:mouseArrayMode2 ?: @[]];
	NSArray *actual = [ViewerActionResolver scrollBindings:mouseArrayMode3 ?: @[]];
	for (int mode = 1; mode <= 3; ++mode) {
		int layer = [ViewerActionResolver layerForKind:InputTriggerKindDragScroll mode:mode];
		[imageView setDragScroll:(layer == 1 ? width : actual) mode:mode];
	}
}

- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)application
{
	return YES;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
	// All menu titles are now localized. Resolve the choice before resuming a book.
	if (shortcutMigration) {
		[shortcutMigration presentWithMenu:prefController.keyActions defaults:defaults];
		[shortcutMigration release];
		shortcutMigration = nil;
		[self loadKeyboardBindings];
	}
	NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"];
	if ([ShortcutMigration isComplete:defaults] && [version versionCompare:[defaults stringForKey:@"Version"]] == NSOrderedDescending)
		[defaults setObject:version forKey:@"Version"];
	[self applyInputBindings];
	
	if (!explicitOpenAtLaunch && !searchOperation && !openPageLoadPending && [defaults boolForKey:@"OpenLastFolder"]) {
		if (![window isVisible]) {
			[self resumeLastPage];
		}
	}
	if (currentBookPath != nil && [window isVisible]) {
		[self scheduleBringViewerToFront];
	}
 }
 
#pragma mark appleRemote
- (void)setupRemoteControl
{
	remoteControl = [[AppleRemote alloc] initWithDelegate: self];
	[remoteControl setDelegate: self];	
	
	// OPTIONAL CODE 
	// The MultiClickRemoteBehavior adds extra functionality.
	// It works like a middle man between the delegate and the remote control
	remoteControlBehavior = [MultiClickRemoteBehavior new];		
	[remoteControlBehavior setDelegate: self];
	[remoteControlBehavior setSimulateHoldEvent:YES];
	[remoteControl setOpenInExclusiveMode:YES];
	[remoteControl setDelegate: remoteControlBehavior];
    [remoteControl startListening: self];
}
- (void)applicationWillBecomeActive:(NSNotification *)aNotification {
    [remoteControl startListening: self];
}
- (void)applicationWillResignActive:(NSNotification *)aNotification {
	[self endKeyRepeats];
	[self cancelRemoteInput];
	[remoteControl stopListening: self];
	[self co_removeSecondaryDisplayCoverWindows];
}

#pragma mark openFromAny
// A replacement at the same path must not inherit the visible page's history or bookmark.
- (BOOL)canRecordPageAtIndex:(NSUInteger)index
{
	NSRange range = readingSession.displayedRange;
	if (!imageLoader.usesImagePages || !NSLocationInRange(index, range)) return YES;
	NSImage *shown = index == range.location ? firstImage : secondImage;
	return [[COImageSource versionOfImage:shown] isEqual:COFileVersion(readingSequence.items[index])];
}

// A shelf selection, a directly opened photo and a book page can share a directory.
- (NSDictionary *)shelfItemAtIndex:(int)index
{
	return [self shelfItemForPosition:[self positionAtIndex:index]];
}

- (NSDictionary *)searchItemAtPath:(NSString *)path results:(COSearchResults *)results
{
	if (![results containsOriginalAtPath:path]) return nil;
	NSDictionary *identity = COBookFileIdentity(path);
	return identity ? @{@"temppath":path, @"fileIdentity":identity} :
		@{@"temppath":path, @"searchSession":[results sessionIdentityForPath:path]};
}

- (NSDictionary *)shelfItemForPosition:(COReadingPosition *)position
{
	COImageLoader *loader = position.sequence.loader;
	if (!position || (loader.mode != COImageLoaderModeDirectory && !loader.searchResults)) return nil;
	NSString *path = position.item;
	if (loader.searchResults) {
		if (position.displayedFileHasChanged || (loader == imageLoader && ![self canRecordPageAtIndex:position.index])) return nil;
		return [self searchItemAtPath:path results:loader.searchResults];
	}
	NSMutableDictionary *item = [NSMutableDictionary dictionaryWithDictionary:
		[self bookReferenceForPath:path] ?: @{@"temppath":path}];
	if (position.displayedFileHasChanged || (loader == imageLoader && ![self canRecordPageAtIndex:position.index])) return nil;
	item[@"recursive"] = @(position.sequence.recursive);
	if (loader.isPhotoSequence) item[@"photoSequence"] = @YES;
	return item;
}

- (int)indexForShelfItem:(NSDictionary *)item loader:(COImageLoader *)loader
{
	return [self indexForShelfItem:item loader:loader lookup:nil];
}

- (int)indexForShelfItem:(NSDictionary *)item loader:(COImageLoader *)loader lookup:(COItemLookup *)lookup
{
	if (!item || loader.showsEmptyPlaceholder) return -1;
	if (loader.searchResults) {
		NSString *path = item[@"temppath"];
		NSUInteger index = lookup ? [lookup indexOfPath:path] : COIndexOfPath(loader.pathArray, path);
		if (index == NSNotFound) return -1;
		NSString *hit = loader.pathArray[index];
		if (![loader.searchResults containsOriginalAtPath:hit]) return -1;
		NSDictionary *identity = item[@"fileIdentity"];
		BOOL same = identity ? [identity isEqual:lookup ? [lookup identityAtIndex:index] : COBookFileIdentity(hit)] :
			[item[@"searchSession"] isEqual:[loader.searchResults sessionIdentityForPath:hit]];
		return same ? (int)index : -1;
	}
	if (loader.mode != COImageLoaderModeDirectory) return -1;
	if ([item[@"photoSequence"] boolValue] && !loader.isPhotoSequence) return -1;
	if (loader.isPhotoSequence && item[@"recursive"] && [item[@"recursive"] boolValue] != loader.readSubFolder) return -1;
	// An alias can canonicalize an ancestor (e.g. /var). Keep the original
	// spelling when the file ID confirms it. Older records rely on the alias.
	NSDictionary *identity = item[@"fileIdentity"];
	NSString *stored = item[@"temppath"];
	if (identity && stored.isAbsolutePath) {
		NSUInteger index = lookup ? [lookup indexOfPath:stored] : COIndexOfPath(loader.pathArray, stored);
		if (index != NSNotFound && [identity isEqual:lookup ? [lookup identityAtIndex:index] : COBookFileIdentity(loader.pathArray[index])]) return (int)index;
	}
	NSString *path = item[@"alias"] ? [self pathForBookEntry:item] : stored;
	if (!path.isAbsolutePath) return -1;
	NSUInteger found = lookup ? [lookup indexOfPath:path] : COIndexOfPath(loader.pathArray, path);
	if (found == NSNotFound && (loader.isBookShelf || loader.isImageFolderBook)) {
		NSString *listed = [loader.filePath stringByAppendingPathComponent:path.lastPathComponent];
		if (identity || COPathsEqualForHistoryLookup(listed.stringByResolvingSymlinksInPath, path.stringByResolvingSymlinksInPath))
			found = lookup ? [lookup indexOfPath:listed] : COIndexOfPath(loader.pathArray, listed);
	}
	if (found == NSNotFound) return -1;
	NSString *candidate = loader.pathArray[found];
	if (identity) return [identity isEqual:lookup ? [lookup identityAtIndex:found] : COBookFileIdentity(candidate)] ? (int)found : -1;
	return [NSFileManager.defaultManager fileExistsAtPath:candidate] ? (int)found : -1;
}

- (NSArray *)mappedShelfBookmarks:(NSArray *)bookmarks
{
	return [self mappedShelfBookmarks:bookmarks loader:imageLoader];
}

// Numeric marks are only valid in the current order. Keep unavailable
// pairs in the record so restoring the two neighbors restores their pairing.
- (NSArray *)marksForImagePairings:(NSArray *)pairings loader:(COImageLoader *)loader
{
	if (!pairings.count) return @[];
	COItemLookup *lookup = [[[COItemLookup alloc] initWithItems:loader.pathArray] autorelease];
	NSMutableArray *marks = [NSMutableArray arrayWithCapacity:pairings.count];
	for (NSArray *pair in pairings) {
		if (![pair isKindOfClass:NSArray.class] || !pair.count || pair.count > 2) continue;
		int index = [self indexForShelfItem:pair[0] loader:loader lookup:lookup];
		if (index < 0) continue;
		if (pair.count == 1) [marks addObject:@(index + 1).stringValue];
		else if ([self indexForShelfItem:pair[1] loader:loader lookup:lookup] == index + 1)
			[marks addObject:[NSString stringWithFormat:@"%d-%d", index + 1, index + 2]];
	}
	return marks;
}

- (void)updateSourcePairingAtPage:(int)page paired:(BOOL)paired loader:(COImageLoader *)loader
{
	if (!loader.readingFilter) return;
	NSMutableArray *marks = [NSMutableArray arrayWithArray:loader.unfilteredMarks ?: @[]];
	[Controller appendPairingAtPage:[loader originalIndex:page - 1] + 1 paired:paired toMarks:marks];
	loader.unfilteredMarks = marks;
}

- (NSArray *)currentPagePairings
{
	return imageLoader.usesImagePages ? readingSession.imagePairings : (imageLoader.unfilteredMarks ?: marksArray);
}

- (void)installPagePairings:(NSArray *)pairings
{
	readingSession.imagePairings = imageLoader.usesImagePages ? pairings : nil;
	[marksArray setArray:imageLoader.usesImagePages ? [self marksForImagePairings:pairings loader:imageLoader] : pairings ?: @[]];
	[Controller removeSupersededPagePairingsFrom:marksArray];
}

- (NSArray *)mappedShelfBookmarks:(NSArray *)bookmarks loader:(COImageLoader *)loader
{
	COItemLookup *lookup = bookmarks.count > 1 ? [[[COItemLookup alloc] initWithItems:loader.pathArray] autorelease] : nil;
	NSMutableArray *result = [NSMutableArray arrayWithCapacity:bookmarks.count];
	for (NSDictionary *bookmark in bookmarks) {
		NSMutableDictionary *mark = [NSMutableDictionary dictionaryWithDictionary:bookmark];
		NSDictionary *item = mark[@"shelfItem"];
		if (loader.searchResults && !item) mark[@"unresolvedImagePage"] = @YES;
		if (item) {
			// A missing entry remains editable. An old number can only remain
			// if it is outside the current sequence, so it can never select a replacement.
			int index = [self indexForShelfItem:item loader:loader lookup:lookup];
			int page = [mark[@"page"] intValue];
			if (loader.searchResults || index >= 0 || (page > 0 && page <= loader.itemCount && !loader.showsEmptyPlaceholder))
				mark[@"page"] = @(index + 1).stringValue;
		}
		[result addObject:mark];
	}
	return result;
}

// Before image-folder books, only a photo that was actually opened has a
// pageItem. A shelf selection or a bare page number cannot identify a page.
static NSDictionary *COImageFolderPage(NSDictionary *entry)
{
	if (entry[@"imageFolderBook"] || entry[@"imageFolderPage"]) return entry[@"imageFolderPage"];
	NSDictionary *photo = entry[@"pageItem"];
	NSString *path = photo[@"temppath"];
	if (!path.isAbsolutePath || ![COImageLoader isPhotoPath:path] ||
		!COPathsEqualForHistoryLookup(path.stringByDeletingLastPathComponent, entry[@"temppath"])) return nil;
	NSMutableDictionary *page = [NSMutableDictionary dictionaryWithDictionary:photo];
	[page removeObjectForKey:@"photoSequence"];
	page[@"page"] = entry[@"page"];
	return page;
}

- (NSDictionary *)positionRecordForPath:(NSString *)path field:(NSString *)field loader:(COImageLoader *)loader
{
	if (!path) return nil;
	for (NSString *list in @[@"RecentItems", @"LastPages"]) {
		NSDictionary *entry = [self historyEntry:list path:path loader:loader index:NULL];
		if (entry[field] || ([field isEqual:@"imageFolderPage"] && COImageFolderPage(entry)))
			return [self bookEntry:entry updatedForPath:path];
	}
	// When the history limit evicts a volume, its search can still hold
	// the last reading position. A separate book record takes precedence.
	for (NSDictionary *search in [defaults arrayForKey:@"RecentItems"]) {
		NSDictionary *entry = search[@"searchBook"];
		if (entry && COPathsEqualForHistoryLookup(entry[@"temppath"], path) &&
			(entry[field] || ([field isEqual:@"imageFolderPage"] && COImageFolderPage(entry))) &&
			[self bookEntry:entry matchesPath:path loader:loader]) return entry;
	}
	return nil;
}

// Earlier versions numbered a folder's pages without the child folders now listed among them.
- (int)pageCountingFolders:(int)earlier loader:(COImageLoader *)loader
{
	NSSet *folders = loader.listedFolders;
	if (!folders.count || earlier < 0) return earlier;
	int seen = 0;
	for (int i = 0; i < loader.itemCount; ++i) {
		if ([folders containsObject:loader.pathArray[i]]) continue;
		if (seen++ == earlier) return i;
	}
	return -1;
}

- (int)savedPage:(int)page from:(NSDictionary *)record
{
	return [record[COPagesListFoldersKey] boolValue] ? page : [self pageCountingFolders:page loader:imageLoader];
}

- (NSArray *)bookmarksCountingFolders:(NSArray *)bookmarks loader:(COImageLoader *)loader
{
	NSMutableArray *converted = [NSMutableArray array];
	for (NSDictionary *bookmark in bookmarks) {
		NSMutableDictionary *entry = [[bookmark mutableCopy] autorelease];
		int page = [bookmark[@"page"] intValue];
		if (page > 0) {
			int moved = [self pageCountingFolders:page - 1 loader:loader] + 1;
			if (moved) entry[@"page"] = [bookmark[@"page"] isKindOfClass:NSString.class] ? @(moved).stringValue : @(moved);
			// A newly listed child may occupy the old number of a now-missing photo.
			// Keep the number for editing without assigning the bookmark to that child.
			else entry[@"unresolvedImagePage"] = @YES;
		}
		[converted addObject:entry];
	}
	return converted;
}

- (NSArray *)marksCountingFolders:(NSArray *)marks loader:(COImageLoader *)loader
{
	NSMutableArray *converted = [NSMutableArray array];
	for (id mark in marks) {
		int first = [mark isKindOfClass:NSString.class] ? [mark intValue] : 0;
		if (first < 1) { [converted addObject:mark]; continue; }
		int moved = [self pageCountingFolders:first - 1 loader:loader] + 1;
		if (!moved) continue;
		BOOL paired = [mark containsString:@"-"];
		[converted addObject:paired ? [NSString stringWithFormat:@"%d-%d", moved, moved + 1] : @(moved).stringValue];
	}
	return converted;
}

// Publish the same numbering for every view of a folder. Persist the
// conversion and its marker together, only after the request has won.
- (NSDictionary *)publishNumberingForLoader:(COImageLoader *)loader key:(NSString *)key record:(NSDictionary *)record
{
	if (loader.searchResults || !key || !record || [record[COPagesListFoldersKey] boolValue] || !loader.realItemCount) return record;
	[self.bookRecords migrateNumberingForKey:key fromRecord:record
		bookmarkPages:[self bookmarksCountingFolders:record[@"bookmarks"] loader:loader]
		pairings:[self marksCountingFolders:record[@"marks"] loader:loader]];
	return [defaults dictionaryForKey:@"BookSettings"][key];
}

// v1.7.9 kept one record for a folder. Its images, books and child folders
// shared one numbering, and nothing in the record names the files.
static BOOL COSharesFolderNumbering(NSDictionary *record)
{
	for (NSString *key in @[@"imageFolderBook", @"imageFolderPage", @"photoSequence", @"pageItem",
		@"shelfReadSubFolder", @"shelfItem", @"lastWasShelf", @"directoryRecursive"]) if (record[key]) return NO;
	return record != nil;
}

- (COImageLoader *)numberedItemsForImages:(COImageLoader *)loader settings:(NSDictionary *)settings
{
	// The numbers follow the subfolder preference, not the depth of this request.
	if (!loader.isImageFolderBook || loader.loadState != COImageLoadReady || loader.readSubFolder != readSubFolder) return nil;
	COImageLoader *items = [[[COImageLoader alloc] initWithPath:loader.filePath readSubFolder:loader.readSubFolder
		controller:self folderContent:loader.readSubFolder ? COFolderFlatItems : COFolderItems] autorelease];
	if (items.loadState != COImageLoadReady) return nil;
	COReadingSettings order = COResolveReadingSettings(defaults, settings, items);
	[items applyInitialSort:order.sortMode descending:order.descending];
	return items;
}

- (NSString *)itemForSavedPage:(int)page record:(NSDictionary *)record numbering:(COImageLoader *)items
{
	if (![record[COPagesListFoldersKey] boolValue]) page = [self pageCountingFolders:page loader:items];
	return page >= 0 && page < items.realItemCount ? items.pathArray[page] : nil;
}

- (NSMutableDictionary *)referenceForItem:(NSString *)path recursive:(BOOL)recursive
{
	NSMutableDictionary *item = [NSMutableDictionary dictionaryWithDictionary:[self bookReferenceForPath:path] ?: @{@"temppath":path}];
	item[@"recursive"] = @(recursive);
	return item;
}

- (NSDictionary *)imagePageForSavedPage:(int)page record:(NSDictionary *)record images:(NSArray *)images
							 numbering:(COImageLoader *)items loader:(COImageLoader *)loader
{
	NSString *path = [self itemForSavedPage:page record:record numbering:items];
	NSUInteger index = path ? [images indexOfObject:path] : NSNotFound;
	if (index == NSNotFound) return nil;
	NSMutableDictionary *item = [self referenceForItem:path recursive:loader.readSubFolder];
	item[@"page"] = @(index);
	return item;
}

static NSArray *COImagesInNumbering(COImageLoader *items, COImageLoader *loader)
{
	NSSet *paths = [NSSet setWithArray:loader.pathArray];
	return [items.pathArray filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *path, NSDictionary *values) {
		return [paths containsObject:path];
	}]];
}

// The numbered list needs the disk. The records are written on the main
// thread, and only if they still match the ones read here.
- (NSDictionary *)migrationForImages:(COImageLoader *)loader
{
	if (!loader.isImageFolderBook) return nil;
	NSString *root = loader.filePath, *key = nil;
	NSDictionary *record = [self bookSettingsAtPath:root key:&key loader:nil];
	if (!COSharesFolderNumbering(record)) record = nil;
	NSDictionary *saved = [self bookSettingsAtPath:root key:NULL loader:loader];
	NSMutableDictionary *entries = [NSMutableDictionary dictionary];
	for (NSString *list in @[@"RecentItems", @"LastPages"]) {
		NSDictionary *entry = [self historyEntry:list path:root loader:loader index:NULL];
		if (entry[@"page"] && COSharesFolderNumbering(entry)) entries[list] = entry;
	}
	if ((!record || saved) && !entries.count) return nil;
	COImageLoader *items = [self numberedItemsForImages:loader settings:record ?: saved];
	if (!items) return nil;
	NSArray *images = COImagesInNumbering(items, loader);

	NSMutableDictionary *migration = [NSMutableDictionary dictionary];
	NSMutableArray *history = [NSMutableArray array];
	for (NSString *list in entries) {
		NSDictionary *entry = entries[list];
		NSDictionary *page = [self imagePageForSavedPage:[entry[@"page"] intValue] record:entry images:images numbering:items loader:loader];
		if (!page) continue;
		NSMutableDictionary *updated = [NSMutableDictionary dictionaryWithDictionary:entry];
		updated[@"imageFolderPage"] = page;
		[history addObject:@{@"list":list, @"from":entry, @"to":updated}];
	}
	migration[@"history"] = history;
	if (!record || saved) return migration;

	NSMutableArray *imageMarks = [NSMutableArray array], *itemMarks = [NSMutableArray array];
	for (NSDictionary *bookmark in record[@"bookmarks"]) {
		NSMutableDictionary *mark = [NSMutableDictionary dictionaryWithDictionary:bookmark];
		int number = [bookmark[@"page"] intValue];
		if (bookmark[@"shelfItem"] || [bookmark[@"unresolvedImagePage"] boolValue]) { [itemMarks addObject:mark]; continue; }
		NSString *path = [self itemForSavedPage:number - 1 record:record numbering:items];
		NSUInteger index = path ? [images indexOfObject:path] : NSNotFound;
		if (!path) mark[@"unresolvedImagePage"] = @YES;
		else mark[@"shelfItem"] = [self referenceForItem:path recursive:index != NSNotFound && loader.readSubFolder];
		NSUInteger page = index != NSNotFound ? index : path ? [items.pathArray indexOfObject:path] : number - 1;
		mark[@"page"] = [bookmark[@"page"] isKindOfClass:NSString.class] ? @(page + 1).stringValue : @(page + 1);
		[(index != NSNotFound ? imageMarks : itemMarks) addObject:mark];
	}
	NSMutableArray *pairings = [NSMutableArray array];
	for (id mark in record[@"marks"]) {
		if (![mark isKindOfClass:NSString.class]) continue;
		NSMutableArray *pair = [NSMutableArray array];
		int first = [mark intValue] - 1, count = [mark containsString:@"-"] ? 2 : 1;
		for (int page = first; page < first + count; ++page) {
			NSMutableDictionary *item = [[[self imagePageForSavedPage:page record:record images:images
				numbering:items loader:loader] mutableCopy] autorelease];
			if (!item) break;
			[item removeObjectForKey:@"page"];
			[pair addObject:item];
		}
		if (pair.count == count) [pairings addObject:pair];
	}
	NSMutableDictionary *forImages = [NSMutableDictionary dictionaryWithDictionary:[self bookReferenceForPath:root] ?: @{}];
	forImages[@"temppath"] = COPathForHistoryLookup(root);
	forImages[@"imageFolderBook"] = @YES;
	forImages[@"directoryRecursive"] = @(loader.readSubFolder);
	forImages[COPagesListFoldersKey] = @YES;
	forImages[@"readMode"] = record[@"readMode"];
	// Pages are read by name. A direction chosen for dates says nothing about them.
	if (![record[@"sortMode"] intValue]) {
		forImages[@"sortMode"] = record[@"sortMode"];
		forImages[@"sortDescending"] = record[@"sortDescending"];
	}
	if (imageMarks.count) forImages[@"bookmarks"] = imageMarks;
	if (pairings.count) forImages[@"imagePairings"] = pairings;
	NSMutableDictionary *forItems = [NSMutableDictionary dictionaryWithDictionary:record];
	[forItems removeObjectForKey:@"marks"];
	// An empty list that was already there still registers the folder in the editor.
	if (itemMarks.count) forItems[@"bookmarks"] = itemMarks;
	else if (imageMarks.count) [forItems removeObjectForKey:@"bookmarks"];
	forItems[@"shelfReadSubFolder"] = @NO;
	forItems[COPagesListFoldersKey] = @YES;
	[migration addEntriesFromDictionary:@{@"key":key, @"record":record, @"images":forImages, @"items":forItems}];
	return migration;
}

- (void)applyMigration:(NSDictionary *)migration
{
	for (NSDictionary *entry in migration[@"history"])
		[self.bookRecords replaceHistoryEntry:entry[@"from"] with:entry[@"to"] inList:entry[@"list"]];
	if (migration[@"record"]) [self.bookRecords splitRecordForKey:migration[@"key"] fromRecord:migration[@"record"]
		images:migration[@"images"] items:migration[@"items"]];
}

// A number chosen from recents or the bookmark editor opens the image it
// names. Books and child folders still open in the folder browser.
- (COImageLoader *)newImageLoaderForSavedPage:(NSMutableDictionary *)info path:(NSString *)path
{
	COOpenIntent *intent = info[@"intent"];
	NSDictionary *record = info[@"pageRecord"];
	if (!path || !info[@"page"] || intent.content != COFolderItems || !COStartsReadingFolders(defaults) ||
		!COSharesFolderNumbering(record)) return nil;
	BOOL directory = NO;
	if (![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory] || !directory) return nil;
	COImageLoader *loader = [[COImageLoader alloc] initWithPath:path readSubFolder:intent.recursive controller:self folderContent:COFolderPages];
	NSDictionary *settings = record;
	if (record[@"page"]) {
		settings = [self bookSettingsAtPath:path key:NULL loader:nil];
		if (!COSharesFolderNumbering(settings)) settings = nil;
	}
	COImageLoader *items = [self numberedItemsForImages:loader settings:settings];
	NSDictionary *page = !items ? nil : [self imagePageForSavedPage:[info[@"page"] intValue] record:record
		images:COImagesInNumbering(items, loader) numbering:items loader:loader];
	if (!page) { [loader release]; return nil; }
	info[@"intent"] = [COOpenIntent open:intent.purpose content:COFolderPages recursive:intent.recursive grid:intent.grid];
	info[@"shelfItem"] = page;
	[info removeObjectsForKeys:@[@"page", @"pageRecord"]];
	return loader;
}

static NSString *CODirectChild(NSString *root, NSString *item)
{
	NSString *path = COPathForHistoryLookup(item);
	NSString *prefix = [COPathForHistoryLookup(root) stringByAppendingString:@"/"];
	if (!prefix.length || ![path hasPrefix:prefix]) return nil;
	NSString *child = [path substringFromIndex:prefix.length].pathComponents.firstObject;
	return child.length ? [root stringByAppendingPathComponent:child] : nil;
}

// Older shelves could flatten whole subtrees. A direct shelf remembers
// the first child on that route, never a page number from the flat list.
- (NSDictionary *)shelfSelectionFromRecord:(NSDictionary *)record root:(NSString *)root
{
	NSDictionary *item = record[@"shelfItem"];
	if (![item[@"recursive"] boolValue]) return item;
	if (record[@"alternateShelfItem"]) return record[@"alternateShelfItem"];
	NSString *child = CODirectChild(root, item[@"temppath"]);
	if (!child || COPathsEqualForHistoryLookup(child, item[@"temppath"])) return item;
	return @{@"temppath":child, @"recursive":@NO};
}

- (int)savedShelfIndexFromRecord:(NSDictionary *)record
{
	return [self indexForShelfItem:[self shelfSelectionFromRecord:record root:currentBookPath] loader:imageLoader];
}

- (NSNumber *)savedPageForLoader:(COImageLoader *)loader historyPath:(NSString *)path progress:(NSDictionary *)progress
{
	if (!path) path = loader.filePath;
	if (loader.searchResults) {
		NSDictionary *item = progress[@"shelfItem"] ?: [self positionRecordForPath:path field:@"shelfItem" loader:loader][@"shelfItem"];
		int index = [self indexForShelfItem:item loader:loader];
		return index < 0 ? nil : @(index);
	}
	if (loader.isImageFolderBook) {
		NSDictionary *item = COImageFolderPage(progress) ?:
			COImageFolderPage([self positionRecordForPath:path field:@"imageFolderPage" loader:loader]);
		int index = [self indexForShelfItem:item loader:loader];
		return index < 0 ? nil : @(index);
	}
	if (loader.isBookShelf) {
		NSDictionary *record = progress[@"shelfItem"] ? progress : [self positionRecordForPath:path field:@"shelfItem" loader:loader];
		int index = [self indexForShelfItem:[self shelfSelectionFromRecord:record root:path] loader:loader];
		if (index >= 0) return @(index);
		if (record || (readSubFolder && loader.hasSubfolderContent)) return nil;
	}
	NSDictionary *record = progress[@"page"] ? progress : [self positionRecordForPath:path field:@"page" loader:loader];
	if (record[@"pageItem"]) {
		int index = [self indexForShelfItem:record[@"pageItem"] loader:loader];
		return index < 0 ? nil : @(index);
	}
	if (!record) return nil;
	int page = [record[@"page"] intValue];
	return @([record[COPagesListFoldersKey] boolValue] ? page : [self pageCountingFolders:page loader:loader]);
}

- (NSNumber *)savedPageForCurrentBook
{
	if (preservedCoverPage) return @(preservedCoverPage);
	NSNumber *page = [self savedPageForLoader:imageLoader historyPath:nil progress:nil];
	// File references have already been located in the displayed order.
	if (!page || !imageLoader.usesDocumentPages) return page;
	int index = [self translatePageOrder:page.intValue];
	if (readingSession.bookShuffle) index = [readingSession.bookShuffle displayIndexForSavedIndex:index];
	return imageLoader.readingFilter ? @([imageLoader.readingFilter nearestIndex:index]) : @(index);
}

- (int)resumeIndexForLoader:(COImageLoader *)loader historyPath:(NSString *)path progress:(NSDictionary *)progress
{
	if (goToLastPageMode >= 2) return 0;
	int page = [self savedPageForLoader:loader historyPath:path progress:progress].intValue;
	if (page <= 0 || page >= loader.itemCount) return 0;
	return goToLastPageMode == 0 && ![self confirmResumeAtPage:page kind:COReadingKindForLoader(loader)] ? 0 : page;
}

- (NSArray *)bookmarksForLoader:(COImageLoader *)loader settings:(NSDictionary *)settings
{
	NSArray *bookmarks = settings[@"bookmarks"] ?: @[];
	if (loader.searchResults) return [self mappedShelfBookmarks:bookmarks loader:loader];
	if (![settings[COPagesListFoldersKey] boolValue]) bookmarks = [self bookmarksCountingFolders:bookmarks loader:loader];
	return loader.mode == COImageLoaderModeDirectory ? [self mappedShelfBookmarks:bookmarks loader:loader] : bookmarks;
}

- (BOOL)confirmResumeAtPage:(int)page kind:(COReadingKind)kind
{
	NSString *question = kind == COReadingImages ? NSLocalizedString(@"Resume at image %i?", @"") :
		kind == COReadingFolder ? NSLocalizedString(@"Resume at item %i?", @"") : NSLocalizedString(@"Resume at page %i?", @"");
	return COConfirm(NSLocalizedString(@"Resume Reading", @""), [NSString localizedStringWithFormat:question, page + 1]);
}

- (IBAction)openTheLastPage:(id)sender
{
	[self.displayActions performAction:COViewerResume repeating:NO];
}

- (void)resumeLastPage
{
	if (currentBookPath) {
		NSNumber *page = [self savedPageForCurrentBook];
		if (page) [self goTo:page.intValue array:nil];
	} else {
		NSDictionary *book = [defaults arrayForKey:@"RecentItems"].firstObject;
		if (book) [self openRecentEntry:book];
	}
}

- (BOOL)application:(NSApplication *)theApplication openFile:(NSString *)filename
{
	explicitOpenAtLaunch = YES;
	[self stopSlideshow];
	
	[self openBookAtPath:filename page:nil last:NO];
	[self scheduleBringViewerToFront];
	return YES;
}


- (IBAction)openSmartFolder:(id)sender
{
	[self stopSlideshow];
	NSString *directory = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Saved Searches"];
	BOOL standard = YES;
	for (;;) {
		NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL];
		NSMutableArray *paths = [NSMutableArray array];
		for (NSString *name in files) {
			NSString *path = [directory stringByAppendingPathComponent:name];
			if (![name hasPrefix:@"."] && COIsRegularSavedSearch(path)) [paths addObject:path];
		}
		if (paths.count || !standard) {
			NSAlert *alert = [[[NSAlert alloc] init] autorelease];
			alert.messageText = NSLocalizedString(@"Open Smart Folder", @"");
			NSPopUpButton *choices = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 300, 26) pullsDown:NO] autorelease];
			if (paths.count) {
				[paths sortUsingSelector:@selector(finderCompareS:)];
				for (NSString *path in paths) [choices addItemWithTitle:COBookDisplayName(path)];
				alert.accessoryView = choices;
				[alert addButtonWithTitle:NSLocalizedString(@"Open", @"")];
			} else {
				alert.informativeText = [NSString stringWithFormat:NSLocalizedString(@"No Smart Folders in “%@”.", @""), directory.lastPathComponent];
			}
			[alert addButtonWithTitle:NSLocalizedString(@"Other…", @"")];
			[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")].keyEquivalent = @"\e";
			NSModalResponse choice = [alert runModal];
			if (paths.count && choice == NSAlertFirstButtonReturn) {
				[self openBookAtPath:paths[choices.indexOfSelectedItem] page:nil last:NO];
				return;
			}
			if (choice != (paths.count ? NSAlertSecondButtonReturn : NSAlertFirstButtonReturn)) return;
		}
		NSOpenPanel *panel = NSOpenPanel.openPanel;
		panel.message = NSLocalizedString(@"Choose a folder containing Smart Folders.", @"");
		panel.canChooseDirectories = YES;
		panel.canChooseFiles = NO;
		if (files) panel.directoryURL = [NSURL fileURLWithPath:directory isDirectory:YES];
		if (panel.runModal != NSModalResponseOK) return;
		directory = panel.URL.path;
		standard = NO;
	}
}

- (IBAction)reloadSmartFolder:(id)sender
{
	if (!imageLoader.searchResults || !imageLoader.listsFolderItems || self.activeGrid) return;
	[self startOpeningBookAtPath:currentBookPath request:[NSMutableDictionary dictionaryWithDictionary:@{
		@"reload":searchRoute, @"parents":@[], @"intent":[COOpenIntent open:COOpenRestore content:COFolderItems recursive:NO grid:NO]
	}]];
}

-(IBAction)open:(id)sender
{
	[self stopSlideshow];
	NSOpenPanel *openPanel = [NSOpenPanel openPanel];
	NSModalResponse openPanelResult;
	
	[openPanel setCanChooseDirectories:YES];
	NSArray *extensions = COImageLoader.openableFileExtensions;
	if (@available(macOS 11.0, *)) {
		NSMutableOrderedSet<UTType *> *types = [NSMutableOrderedSet orderedSet];
		for (NSString *extension in extensions) {
			UTType *type = [UTType typeWithFilenameExtension:extension];
			if (type) [types addObject:type];
		}
		openPanel.allowedContentTypes = types.array;
#if __MAC_OS_X_VERSION_MIN_REQUIRED < 110000
	} else {
		openPanel.allowedFileTypes = extensions;
#endif
	}
	openPanelResult = [openPanel runModal];
	
	if (openPanelResult == NSModalResponseCancel) {
		return;
	}
	if (openPanelResult == NSModalResponseOK) {
		[self stopSlideshow];
		[self openBookAtPath:[[openPanel URL] path] page:nil last:NO];
	}
}


- (COReadingStep)stepFromRange:(NSRange)range count:(int)count forward:(BOOL)forward
{
	COLoopMode loop = self.navigationSequence.loader.searchResults && loopCheck != COLoopWithinBook ? COLoopStop : loopCheck;
	return COStepFromRange(range, count, forward, loop);
}

- (void)crossBoundary:(COReadingStep)step from:(COInputSurface)surface scrollToEnd:(BOOL)scroll
{
	if (step.kind != COMoveToSibling || self.navigationSequence.loader.searchResults) return;
	[self requestSibling:step.forward ? COViewerNextFolder : COViewerPreviousFolder start:step.start
		surface:surface crossing:YES scrollToEnd:scroll];
}

// Browsing changes which siblings a command can reach. The screen to
// resume after a committed move belongs to the reader beneath the grid.
- (COReadingSequence *)navigationSequence
{
	return exploration.readingSequence ?: readingSequence;
}

- (BOOL)readsSubfolders
{
	// A shelf only enumerates direct children. Opening a document from it
	// still needs the reading depth for the next volume.
	return imageLoader.listsFolderItems ? readSubFolder : readingSequence.recursive;
}

- (COOpenIntent *)siblingIntent:(COOpenPurpose)purpose
{
	BOOL items = imageLoader.listsFolderItems || documentBrowser;
	BOOL grid = documentBrowser ? documentBrowser.grid : self.activeGrid != nil;
	return [COOpenIntent open:purpose content:items ? COFolderItems : COFolderPages
		recursive:self.readsSubfolders grid:grid];
}

- (void)requestSibling:(COSiblingAction)action start:(COSiblingStart)start surface:(COInputSurface)surface
			  crossing:(BOOL)crossing scrollToEnd:(BOOL)scroll
{
	COReadingSequence *source = self.navigationSequence;
	if (!source || source.loader.searchResults) return;
	if (siblingMove.source == source && siblingMove.action == action && siblingMove.surface == surface &&
		siblingMove.start == start && siblingMove.crossing == crossing) {
		if (!siblingMove.countsRepeatedPresses) return;
		if (!openPageLoadPending) { [siblingMove skipCandidate]; return; }
		NSString *path = [siblingMove takeNextCandidateInOrder:siblingOrder];
		if (path) [self openSiblingPath:path move:siblingMove];
		else [self cancelPendingNavigation];
		return;
	}
	[self cancelSwitchback];
	[self cancelPendingNavigation];
	[thumController cancelDeferredMove];
	readerLoad.step = COReaderStay;
	[self endKeyRepeats];
	siblingMove = [[COSiblingMove alloc] initFrom:source surface:surface
		intent:[self siblingIntent:COOpenSequential] action:action
		start:start crossing:crossing scrollToEnd:scroll];
	if (!siblingOrder && !siblingScan) [self setSameFolderMenu:YES];
	[self openPendingSiblingIfReady];
}

- (COSearchRoute *)routeForSiblingPath:(NSString *)path move:(COSiblingMove *)move
{
	COSearchRoute *route = self.navigationRoute;
	if (!route) return nil;
	if ([route isVolumeRoot:self.navigationSequence.loader] ||
		(move.candidateAtTopLevel && [route.results isVolume:path]))
		return [route routeForVolume:path];
	return route;
}

- (void)openSiblingPath:(NSString *)path move:(COSiblingMove *)move
{
	COSearchRoute *route = [self routeForSiblingPath:path move:move];
	while (self.navigationRoute && (!route || route.volumeHasChanged)) {
		if (!move) {
			[self setInfoString:NSLocalizedString(@"The original has changed. Reload the Smart Folder.", @"")];
			return;
		}
		path = [move takeNextCandidateInOrder:siblingOrder];
		if (!path) { [self cancelPendingNavigation]; return; }
		route = [self routeForSiblingPath:path move:move];
	}
	if (!move && ![self.navigationRoute isVolumeRoot:self.navigationSequence.loader]) {
		NSString *root = self.navigationSequence.root;
		if (COPathsEqualForHistoryLookup(path, root) ||
			!COPathsEqualForHistoryLookup(path.stringByDeletingLastPathComponent, root.stringByDeletingLastPathComponent)) return;
	}
	NSArray *parents = [self enclosingArchive] ? (exploration ? exploration.parents : archiveNavigationStack) : @[];
	COOpenIntent *intent = move.intent ?: [self siblingIntent:COOpenNamedSibling];
	if (self.activeGrid && !move.crossing && (exploration || intent.grid)) {
		// Choosing a neighbor in a grid only browses it, like going up or in.
		// A document reached from the folder browser still moves along its row.
		// Returning to the folder being read finds the image being read.
		NSString *reading = imageLoader.usesImagePages ? [self positionAtIndex:self.co_firstImagePageIndex].item : nil;
		NSString *child = reading ? CODirectChild(path, reading) : nil;
		BOOL first = move && !child && !COPathsEqualForHistoryLookup(path, readingSequence.root);
		[self explorePath:path selecting:child parents:parents page:first ? @0 : nil move:move];
		return;
	}
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": [[parents copy] autorelease], @"requireContent": @(move != nil),
		@"intent": intent
	}];
	if (move) request[@"move"] = move;
	request[@"searchRoute"] = route;
	[self startOpeningBookAtPath:path request:request];
}

- (void)openFromSameDir:(id)sender
{
	[self.displayActions selectSiblingItem:sender];
}

// Discovery and the last cover can finish in either order. Only the active
// move may start a read. A reversal replaces it even after a read has begun.
- (void)openPendingSiblingIfReady
{
	if (!siblingMove || siblingScan || openPageLoadPending) return;
	if (siblingMove.source != self.navigationSequence) { [self cancelPendingNavigation]; return; }
	if (siblingMove.crossing && siblingMove.surface == COInputReader && self.isBookShelf &&
		(imageView.isShelfMoving || !firstImage)) return;
	NSString *path = [siblingMove takeNextCandidateInOrder:siblingOrder];
	if (path) [self openSiblingPath:path move:siblingMove];
	else [self cancelPendingNavigation];
}

- (BOOL)openSiblingAfterRejected:(NSDictionary *)request
{
	COSiblingMove *move = request[@"move"];
	if (!move || move.source != self.navigationSequence) return NO;
	NSString *path = [move takeNextCandidateInOrder:siblingOrder];
	if (!path) return NO;
	siblingMove = [move retain];
	[self openSiblingPath:path move:move];
	return YES;
}

-(void)openFromOpenRecent:(id)sender
{	
	[self openRecentEntry:[sender representedObject]];
}

- (void)openRecentEntry:(NSDictionary *)book
{
	if (COIsSavedSearchPath(book[@"temppath"]) && (book[@"smartFolder"] || ![self isDirectoryAtPath:book[@"temppath"]])) {
		[self startOpeningBookAtPath:book[@"temppath"] request:[NSMutableDictionary dictionaryWithDictionary:@{
			@"parents":@[], @"searchHistory":book,
			@"intent":[COOpenIntent open:COOpenRestore content:COFolderItems recursive:NO grid:NO]
		}]];
		return;
	}
	NSString *path = [self pathForBookEntry:book];
	if (!path.isAbsolutePath) return;
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{@"parents": @[], @"last": @NO, @"scrollToEnd": @NO}];
	COFolderContent content = COFolderItems;
	BOOL recursive = readSubFolder;
	if ([book[@"imageFolderBook"] boolValue]) {
		content = COFolderPages;
		request[@"shelfItem"] = book[@"imageFolderPage"];
		recursive = [book[@"imageFolderPage"][@"recursive"] boolValue];
	} else if ([book[@"lastWasShelf"] boolValue]) {
		request[@"shelfItem"] = [self shelfSelectionFromRecord:book root:path];
	} else if (book[@"pageItem"]) {
		request[@"shelfItem"] = book[@"pageItem"];
		recursive = [book[@"pageItem"][@"recursive"] boolValue];
		if ([book[@"pageItem"][@"photoSequence"] boolValue] || [COImageLoader isPhotoPath:book[@"pageItem"][@"temppath"]])
			content = COFolderPagesFromImage;
		else if ([book[@"pageItem"][@"recursive"] boolValue])
			request[@"shelfItem"] = [self shelfSelectionFromRecord:@{@"shelfItem":book[@"pageItem"]} root:path];
	} else if (book[@"page"]) [request addEntriesFromDictionary:@{@"page": book[@"page"], @"pageRecord": book}];
	request[@"intent"] = [COOpenIntent open:COOpenRestore content:content recursive:recursive grid:NO];
	[self startOpeningBookAtPath:path request:request];
}



#pragma mark openning
- (void)openBookAtPath:(NSString *)path page:(NSNumber *)page last:(BOOL)last
{
	[self openBookAtPath:path page:page last:last parents:@[] scrollToEnd:NO];
}

- (void)openBookAtPath:(NSString *)path page:(NSNumber *)page last:(BOOL)last parents:(NSArray *)parents scrollToEnd:(BOOL)scrollToEnd
{
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": parents, @"last": @(last), @"scrollToEnd": @(scrollToEnd)
	}];
	if (page) request[@"page"] = page;
	[self startOpeningBookAtPath:path request:request];
}

- (BOOL)canOpenBookmark:(NSDictionary *)bookmark inRecord:(NSDictionary *)record
{
	if (!record || [bookmark[@"unresolvedImagePage"] boolValue]) return NO;
	if (!bookmark || !searchRoute.filtered || !COPathsEqualForHistoryLookup(record[@"temppath"], searchRoute.results.path)) return YES;
	return [searchRoute showsItem:bookmark[@"shelfItem"][@"temppath"]];
}

- (void)openBookAtPath:(NSString *)path bookmark:(NSDictionary *)bookmark settings:(NSDictionary *)settings
{
	if (bookmark && searchRoute.filtered && COPathsEqualForHistoryLookup(path, searchRoute.results.path)) {
		// The bookmark editor can also target a hidden row. Use this view's
		// identities and order instead of opening a fresh, unfiltered search.
		NSDictionary *item = bookmark[@"shelfItem"];
		int index = imageLoader.searchResults ? [self indexForShelfItem:item loader:imageLoader] : -1;
		if (index >= 0) {
			self.temporarySelection = nil;
			[self goTo:index array:nil];
		} else if ([self indexForShelfItem:item loader:searchRoute.listing] >= 0) {
			[self showSearch:searchRoute selecting:item[@"temppath"] asGrid:NO];
		} else NSBeep();
		return;
	}
	NSMutableDictionary *request = [self requestForBookmark:bookmark settings:settings];
	if (bookmark[@"shelfItem"]) request[@"shelfItem"] = bookmark[@"shelfItem"];
	else if (bookmark) {
		if (COIsSavedSearchPath(path) && (settings[@"smartFolder"] || ![self isDirectoryAtPath:path])) return;
		// A number belongs to the record selected in the editor. A lookup
		// by path alone could find the pages behind a folder listing.
		if ([bookmark[@"page"] intValue] < 1) return;
		request[@"requirePage"] = @YES;
		request[@"page"] = @([bookmark[@"page"] intValue] - 1);
		request[@"pageRecord"] = settings;
	}
	[self startOpeningBookAtPath:path request:request];
}

- (NSMutableDictionary *)requestForBookmark:(NSDictionary *)bookmark settings:(NSDictionary *)settings
{
	NSDictionary *item = bookmark[@"shelfItem"];
	NSNumber *recursive = item[@"recursive"] ?: settings[@"directoryRecursive"] ?: settings[@"shelfReadSubFolder"];
	BOOL photos = [item[@"photoSequence"] boolValue] || [settings[@"photoSequence"] boolValue] ||
		(recursive.boolValue && !settings[@"imageFolderBook"] && !settings[@"shelfReadSubFolder"] &&
			(!item || [COImageLoader isPhotoPath:item[@"temppath"]]));
	COFolderContent content = photos ? COFolderPagesFromImage : [settings[@"imageFolderBook"] boolValue] ? COFolderPages : COFolderItems;
	// Documents have no directory depth in their record. Carry the reading
	// preference through them, as when opening the document directly.
	BOOL depth = recursive ? recursive.boolValue : (content == COFolderItems && readSubFolder);
	return [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": @[], @"intent": [COOpenIntent open:COOpenRestore content:content recursive:depth grid:self.activeGrid != nil]
	}];
}

// Menu validation works from the open file's captured identity. Resolving
// other books' aliases (including offline volumes) belongs to the disk worker.
- (BOOL)isCurrentBookmarkRecord:(NSDictionary *)record
{
	if (!readingSequence) return NO;
	if (![COReadingSequence settings:record matchLoader:imageLoader defaultRecursive:readSubFolder]) return NO;
	if (imageLoader.searchResults) return COPathsEqualForHistoryLookup(record[@"temppath"], currentBookPath);
	NSDictionary *identity = record[@"fileIdentity"];
	if (identity && currentBookReference[@"fileIdentity"]) return [identity isEqual:currentBookReference[@"fileIdentity"]];
	return COPathsEqualForHistoryLookup(record[@"temppath"], currentBookPath);
}

- (BOOL)canStartWithoutWindow
{
	return !readingSequence && !imageLoader && !currentBookPath && (!openPageLoadPending || bookmarkMove) &&
		!window.isVisible && !thumController.isVisible && !fullImagePanel.isVisible && !NSApp.keyWindow && !NSApp.modalWindow;
}

- (BOOL)canMoveToBookmark
{
	// The published list already maps shelf entries to pages. Revalidate file
	// identities on the actual jump, never on every menu/guide refresh.
	for (NSDictionary *mark in bookmarkArray) {
		int page = [mark[@"page"] intValue];
		if (page != self.nowPage && [self canGoToBookmarkPage:page] && ![mark[@"unresolvedImagePage"] boolValue]) return YES;
	}
	for (NSDictionary *record in [defaults dictionaryForKey:@"BookSettings"].allValues)
		if ([COBookmarkMove hasCandidateInRecord:record] && ![self isCurrentBookmarkRecord:record]) return YES;
	return NO;
}

- (void)continueBookmarkMove
{
	NSString *key = nil;
	NSDictionary *record = [bookmarkMove takeNextRecordWithKey:&key];
	if (!record) {
		int page = bookmarkMove.source ? [[bookmarkMove firstBookmarkIn:bookmarkArray sequence:readingSequence][@"page"] intValue] : 0;
		[self cancelPendingNavigation];
		if (page && page != self.nowPage) [self co_jumpToBookmarkPage:page];
		return;
	}
	NSMutableDictionary *request = [self requestForBookmark:nil settings:record];
	request[@"bookmarkMove"] = bookmarkMove;
	request[@"bookmarkKey"] = key;
	request[@"bookmarkRecord"] = record;
	[self startOpeningBookWithRequest:request];
}

- (void)moveToBookmarkForward:(BOOL)forward
{
	if (bookmarkMove && bookmarkMove.forward == forward) return;
	if (!readingSequence && ![self canStartWithoutWindow]) return;
	NSNumber *page = readingSequence ? [self bookmarkPageForward:forward] : nil;
	if (page) {
		[self co_jumpToBookmarkPage:page.intValue];
		return;
	}
	NSDictionary *books = [defaults dictionaryForKey:@"BookSettings"] ?: @{};
	NSString *current = nil;
	if (readingSequence) {
		if (!currentBookName) return;
		for (NSString *name in books) {
			if ([self isCurrentBookmarkRecord:books[name]]) { current = name; break; }
		}
		current = [ViewerBookSettingsKey resolvedKeyWithExistingKeys:books.allKeys existingKey:current baseName:currentBookPath.lastPathComponent];
	}
	[self cancelSwitchback];
	[self cancelPendingNavigation];
	[readerLoad clearDeferredActions];
	bookmarkMove = [[COBookmarkMove alloc] initFrom:readingSequence books:books currentKey:current forward:forward];
	[self continueBookmarkMove];
}

- (void)endPendingNavigation
{
	@synchronized (self) { openPageLoadPending = NO; }
	[pendingOpen release];
	pendingOpen = nil;
	[siblingMove.preparation cancel];
	[siblingMove release];
	siblingMove = nil;
	[bookmarkMove.preparation cancel];
	[bookmarkMove release];
	bookmarkMove = nil;
}

- (void)cancelPendingNavigation
{
	if (bookmarkMove) [self cancelSearch];
	if (openPageLoadPending) {
		[progressIndicator stopAnimation:self];
		[readingSession cancelSwitchback];
	}
	[self endPendingNavigation];
}

- (void)cancelNavigationFrom:(COInputSurface)surface
{
	if (surface == COInputThumbnails) {
		if (pendingOpen.closesWithGrid) [self cancelPendingNavigation];
		[documentBrowser release];
		documentBrowser = nil;
		[self dismissExploration];
	}
	if ((siblingMove && siblingMove.surface == surface) || (bookmarkMove && surface == COInputReader))
		[self cancelPendingNavigation];
	if (surface == COInputReader) [self cancelSwitchback];
}

- (void)discardReaderLoader
{
	[self cancelInFlightLoad];
	[self clearShelfCovers];
	[cacheArray removeAll];
	[screenCacheArray removeAll];
	[completeMutableArray release];
	completeMutableArray = nil;
	[imageMutableArray removeAllObjects];
	[imageLoader release];
	imageLoader = nil;
}

- (void)adoptReaderPaths
{
	if (self.isBookShelf && fitScreenMode) {
		suspendedFitScreenMode = fitScreenMode;
		[self setDisplayFitMode:0];
	} else if (!self.isBookShelf && suspendedFitScreenMode) {
		[self setDisplayFitMode:suspendedFitScreenMode];
		suspendedFitScreenMode = 0;
	}
	completeMutableArray = [[imageLoader pathArray] retain];
}

#pragma mark - Smart Folders

- (COSearchRoute *)navigationRoute
{
	return exploration ? exploration.searchRoute : searchRoute;
}

// The user can browse a different item in T while the reader remains underneath it.
- (NSString *)searchGridAnchor
{
	NSString *item = thumController.selectedOpenPosition.item;
	if (_temporaryGridSelection && (!item || [_temporaryGridSelection.item isEqual:item]))
		return _temporaryGridSelection.anchor;
	if (item) return item;
	int page = thumController.gridPage ?: self.displayContext.thumbnailAnchorPage;
	return [self.navigationSequence positionAtIndex:page - 1].item;
}

- (void)displaySearchSelection:(COSearchSelection *)selection
{
	COImageLoader *loader = searchRoute.listing;
	if (selection.photos) loader = [[[COImageLoader alloc] initWithImagesInListing:loader recursive:NO] autorelease];
	// This is the same open book, including its settings, history, and undo stack.
	[imageView cancelPointerInteraction];
	[imageView cancelPageEntry];
	[self cancelWheelMove];
	[self discardReaderLoader];
	[self clearDisplayedPages];
	[self clearComposedImage];
	imageLoader = [loader retain];
	[self adoptReaderPaths];
	self.temporarySelection = selection.temporary ? selection : nil;
	nowPage = selection.item ? (int)[completeMutableArray indexOfObject:selection.item] : 0;
	[self renewReadingSequence];
	[self remapShelfPositions];
	if (!exploration) [thumController setImageLoader:imageLoader];
	[imageView setPageString:nil];
	[self updateReadingMenus];
	[self viewSet];
	[self imageDisplay];
}

- (BOOL)applySearchFilter:(COSearchFilter)filter toRoute:(COSearchRoute *)route
{
	NSAssert(NSThread.isMainThread, @"Publish a search filter on the main thread");
	if (!route || route != self.navigationRoute || route.results != searchRoute.results || self.awaitingFolderItems) return NO;
	COSearchRoute *next = [route routeByFiltering:filter];
	if (route != self.navigationRoute) return NO;
	if (next == route) return YES;
	BOOL changed = ![next.items isEqualToArray:route.items];
	BOOL grid = changed && self.activeGrid && self.navigationSequence.loader.searchResults;
	NSString *gridAnchor = grid ? [[[self searchGridAnchor] retain] autorelease] : nil;
	[parentPreview cancel];
	[thumController cancelDeferredMove];
	[self cancelPendingNavigation];
	[self cancelSwitchback];
	COSearchRoute *reader = [[next keepingLocationOf:searchRoute] retain];
	[searchRoute release];
	searchRoute = reader;
	if (exploration) exploration.searchRoute = next;
	if (changed && imageLoader.searchResults) {
		NSString *anchor = _temporarySelection.anchor ?: [self positionAtIndex:self.navigationPageIndex].item;
		BOOL photos = _temporarySelection ? _temporarySelection.wantsPhotos : imageLoader.isPhotoSequence;
		COSearchSelection *selection = [[[COSearchSelection alloc] initWithRoute:reader anchor:anchor photos:photos] autorelease];
		[self displaySearchSelection:selection];
	} else {
		[self revalidateLocation:readingSession.remembered];
		[self revalidateLocation:readingSession.returnLocation];
	}
	if (grid) [self showSearch:next selecting:gridAnchor asGrid:YES];
	if (self.navigationSequence.loader.searchResults || [next isVolumeRoot:self.navigationSequence.loader])
		[self setSameFolderMenu];
	else if (siblingOrder.outer) [self installSiblingOrder:[siblingOrder updatingSearchRoute:next]];
	return YES;
}

- (void)cancelSearch
{
	if (!searchOperation) return;
	COSearchOperation *operation = searchOperation;
	searchOperation = nil;
	if (!operation.finished) [operation cancel];
	[operation release];
	[progressIndicator stopAnimation:self];
}

- (NSArray<NSString *> *)searchMatchesAtPath:(NSString *)path operation:(NSOperation *)operation error:(NSError **)error
{
	COSavedSearch *search = [[[COSavedSearch alloc] initWithPath:path error:error] autorelease];
	return [search matchesForOperation:operation error:error];
}

- (void)startSearch:(NSMutableDictionary *)request
{
	[self cancelSearch];
	if (!request[@"bookmarkMove"]) [self cancelPendingNavigation];
	[self cancelSwitchback];
	NSString *path = request[@"path"];
	NSDictionary *record = request[@"bookmarkRecord"] ?: [self bookSettingsAtPath:path key:NULL loader:nil];
	COReadingSettings settings = COResolveViewSettings(defaults, record, nil, [readingSession stateForFolder:path reference:nil]);
	COSearchOperation *operation = [[[COSearchOperation alloc] initWithPath:path settings:settings reloading:request[@"reload"]
		matches:^NSArray *(NSOperation *owner, NSError **error) {
			return [self searchMatchesAtPath:path operation:owner error:error];
		}] autorelease];
	if (!request[@"bookmarkMove"] && !self.activeGrid && !fullImagePanel.isKeyWindow) [window makeKeyAndOrderFront:self];
	[progressIndicator startAnimation:self];
	[progressIndicator displayIfNeeded];
	[self runSearch:operation request:request];
}

- (void)runSearch:(COSearchOperation *)operation request:(NSMutableDictionary *)request
{
	[searchOperation release];
	searchOperation = [operation retain];
	COSmartQuery *condition = smartQuery;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		[operation start];
		NSDictionary *results = COMatchItems(condition, operation.route.orderedItems, YES, nil, operation);
		[NSOperationQueue.mainQueue addOperationWithBlock:^{
			if (searchOperation != operation || operation.cancelled) return;
			if (condition != smartQuery && operation.route) {
				[self runSearch:[[[COSearchOperation alloc] initReorderingResults:operation.route.results
					reloading:request[@"reload"] ?: operation.route] autorelease] request:request];
				return;
			}
			request[@"queryResults"] = results;
			[self finishSearch:operation request:request];
			if (searchOperation == operation) [self cancelSearch];
		}];
	});
}

- (void)resumeSearchVolume:(COSearchRoute *)route history:(NSDictionary *)history
{
	NSString *path = route.volume;
	BOOL complete = YES;
	// A previously reachable chapter may have disappeared or been replaced.
	// Stop at the last verified ancestor and show that folder's contents.
	for (NSDictionary *step in history[@"searchTrail"]) {
		NSString *next = step[@"temppath"];
		struct stat entry;
		if (!COPathsEqualForHistoryLookup(next.stringByDeletingLastPathComponent, path) ||
			lstat(next.fileSystemRepresentation, &entry) || S_ISLNK(entry.st_mode) ||
			![step[@"fileIdentity"] isEqual:COBookFileIdentity(next)]) {
			complete = NO;
			break;
		}
		path = next;
	}
	NSDictionary *book = history[@"searchBook"];
	complete = complete && COPathsEqualForHistoryLookup(book[@"temppath"], path);
	COFolderContent content = COFolderItems;
	BOOL recursive = readSubFolder;
	if (complete && [book[@"imageFolderBook"] boolValue]) {
		content = COFolderPages;
		recursive = [book[@"imageFolderPage"][@"recursive"] boolValue];
	} else if (complete && ![book[@"lastWasShelf"] boolValue] && book[@"pageItem"]) {
		content = COFolderPagesFromImage;
		recursive = [book[@"pageItem"][@"recursive"] boolValue];
	}
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents":@[], @"searchRoute":route, @"searchRestore":history,
		@"intent":[COOpenIntent open:COOpenRestore content:content recursive:recursive grid:NO]
	}];
	if (!complete) request[@"page"] = @0;
	[self startOpeningBookAtPath:path request:request];
}

- (void)finishSearch:(COSearchOperation *)operation request:(NSMutableDictionary *)request
{
	COSearchRoute *route = operation.route;
	COSearchRoute *old = request[@"reload"];
	COBookmarkMove *move = request[@"bookmarkMove"];
	if (move && move != bookmarkMove) return;
	if (!route) {
		if (move) [self continueBookmarkMove];
		else [self reportOpeningFailure:operation.error atPath:request[@"path"]];
		return;
	}
	NSDictionary *results = request[@"queryResults"];
	if (results) route = [route routeByFiltering:^BOOL(NSString *item) { return [results[item] integerValue] > 0; }];
	COImageLoader *listing = route.listing;
	COOpenIntent *intent = request[@"intent"];
	NSDictionary *record = request[@"searchHistory"];
	NSString *child = nil;
	if (old) {
		if (imageLoader.searchResults != old.results || self.navigationSequence.loader.searchResults != old.results) return;
		if (old != searchRoute) {
			// The order or filter changed while Spotlight was gathering.
			// Reuse the query and only reapply the latest presentation.
			request[@"reload"] = searchRoute;
			[self runSearch:[[[COSearchOperation alloc] initReorderingResults:route.results
				reloading:searchRoute] autorelease] request:request];
			return;
		}
		NSString *selected = _temporarySelection.anchor ?: [self positionAtIndex:self.navigationPageIndex].item;
		child = [old selectionAfterReload:route.results selected:selected];
		if (self.activeGrid) request[@"reloadGridChild"] = [old selectionAfterReload:route.results selected:self.searchGridAnchor];
	} else if (record) {
		NSDictionary *item = record[@"shelfItem"] ?: record[@"pageItem"];
		int index = [self indexForShelfItem:item loader:listing];
		if (item[@"fileIdentity"] && index >= 0) {
			child = route.items[index];
			if ([record[@"searchReading"] boolValue] && [route.results isVolume:child]) {
				[self resumeSearchVolume:[route routeForVolume:child] history:record];
				return;
			}
		} else if (item && !item[@"fileIdentity"]) {
			NSUInteger selection = COIndexOfPath(route.items, item[@"temppath"]);
			if (selection != NSNotFound) child = route.items[selection];
		}
	} else if (!move && !request[@"shelfItem"] && intent.purpose == COOpenNew && ![request[@"last"] boolValue]) {
		NSNumber *page = request[@"page"];
		int index = page ? page.intValue : [self resumeIndexForLoader:listing historyPath:nil progress:nil];
		// A new open can supersede this search inside the resume dialog.
		if (operation != searchOperation) return;
		if (index >= 0 && index < listing.realItemCount) child = route.items[index];
	}
	BOOL photos = listing.realItemCount && !route.volumes.count && COStartsReadingFolders(defaults) &&
		!record && !old && !move && !request[@"shelfItem"];
	if (record[@"shelfItem"][@"fileIdentity"] && child && [record[@"searchPhoto"] boolValue] && ![route.results isVolume:child]) photos = YES;
	if (old && child && ![route.results isVolume:child] && (_temporarySelection.wantsPhotos || imageLoader.isPhotoSequence)) photos = YES;
	request[@"loader"] = listing;
	[self openSearch:route selecting:child photos:photos request:request];
}

- (void)openSearch:(COSearchRoute *)route selecting:(NSString *)child photos:(BOOL)photos request:(NSMutableDictionary *)request
{
	if (child && ![route showsItem:child]) {
		COSearchSelection *selection = [[[COSearchSelection alloc] initWithRoute:route anchor:child photos:photos] autorelease];
		request[@"searchSelection"] = selection;
		child = selection.item;
		photos = selection.photos;
	}
	COImageLoader *loader = request[@"loader"] ?: route.listing;
	if (photos) loader = [[[COImageLoader alloc] initWithImagesInListing:loader recursive:NO] autorelease];
	if (!loader) return;
	COOpenIntent *intent = request[@"intent"];
	BOOL grid = loader.realItemCount && intent.grid;
	request[@"intent"] = [COOpenIntent open:intent.purpose content:photos ? COFolderPagesFromImage : COFolderItems recursive:NO grid:grid];
	request[@"path"] = route.results.path;
	request[@"searchRoute"] = route;
	request[@"loader"] = loader;
	request[@"child"] = child;
	NSDictionary *settings = [self bookSettingsAtPath:loader.filePath key:NULL loader:loader];
	request[@"presentation"] = [[[COBookPresentation alloc] initWithSearchRoute:route settings:settings atIndex:0] autorelease];
	[self startOpeningBookWithRequest:request];
}

- (BOOL)showSearch:(COSearchRoute *)route selecting:(NSString *)child asGrid:(BOOL)grid
{
	if (!route || (child && ![route.orderedItems containsObject:child]) || (!child && !grid)) return NO;
	route = [route routeForVolume:nil];
	if (grid) {
		COSearchSelection *selection = [[[COSearchSelection alloc] initWithRoute:route anchor:child photos:NO] autorelease];
		NSUInteger index = selection.item ? [route.items indexOfObject:selection.item] : 0;
		if (!imageLoader.searchResults || imageLoader.isPhotoSequence) {
			if (!self.activeGrid) [thumController prepareFolderGrid];
			COImageLoader *listing = route.listing;
			NSDictionary *record = [self bookSettingsAtPath:listing.filePath key:NULL loader:listing];
			COGridExploration *gridView = [[[COGridExploration alloc] init] autorelease];
			gridView.root = listing.filePath;
			gridView.reference = [self bookReferenceForPath:listing.filePath];
			gridView.parents = @[];
			gridView.searchRoute = route;
			gridView.hasExplicitAnchor = YES;
			COBookPresentation *presentation = [[[COBookPresentation alloc] initWithSearchRoute:route settings:record atIndex:(int)index] autorelease];
			[gridView publishLoader:listing presentation:presentation bookmarks:[self bookmarksForLoader:listing settings:record]];
			[self publishExploration:gridView prepared:nil];
		} else {
			[self dismissExploration];
			[thumController displayExplorationAtPage:(int)index + 1 prepared:nil];
		}
		self.temporaryGridSelection = selection.temporary ? selection : nil;
		return YES;
	}
	[self openSearch:route selecting:child photos:NO request:[NSMutableDictionary dictionaryWithDictionary:@{
		@"parents":@[], @"intent":[COOpenIntent open:COOpenRestore content:COFolderItems recursive:NO grid:NO]
	}]];
	return YES;
}

#pragma mark - Opening

- (void)startOpeningBookAtPath:(NSString *)path request:(NSMutableDictionary *)loadInfo
{
	if (!path.length) return;
	// Retain what was chosen before a single image is resolved to its parent folder.
	NSString *target = loadInfo[@"selectedImage"] ?: loadInfo[@"child"] ?: path;
	loadInfo[@"original"] = [[[COOriginalFile alloc] initWithPath:target] autorelease];
	BOOL directory = NO;
	[NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory];
	if (!directory && [COImageLoader isPhotoPath:path]) {
		loadInfo[@"selectedImage"] = path;
		path = [path stringByDeletingLastPathComponent];
	}
	if (loadInfo[@"selectedImage"]) {
		loadInfo[@"intent"] = [COOpenIntent open:COOpenNew content:COFolderPagesFromImage recursive:readSubFolder grid:NO];
	} else if (!loadInfo[@"intent"]) {
		COFolderContent content = COStartsReadingFolders(defaults) ? COFolderPages : COFolderItems;
		BOOL grid = self.activeGrid || [defaults boolForKey:@"ShowThumbnailWhenOpen"];
		loadInfo[@"intent"] = [COOpenIntent open:COOpenNew content:content recursive:readSubFolder grid:grid];
	}
	loadInfo[@"path"] = path;
	[self startOpeningBookWithRequest:loadInfo];
}

- (BOOL)isDirectoryAtPath:(NSString *)path
{
	struct stat entry;
	return !lstat(path.fileSystemRepresentation, &entry) && S_ISDIR(entry.st_mode);
}

- (void)startOpeningBookWithRequest:(NSMutableDictionary *)loadInfo
{
	COOpenIntent *intent = loadInfo[@"intent"];
	NSString *searchPath = loadInfo[@"path"] ?: loadInfo[@"bookmarkRecord"][@"temppath"];
	if (!loadInfo[@"loader"] && COIsSavedSearchPath(searchPath) && (loadInfo[@"searchHistory"] || loadInfo[@"reload"] ||
		loadInfo[@"bookmarkRecord"][@"smartFolder"] || ![self isDirectoryAtPath:searchPath])) {
		loadInfo[@"path"] = searchPath;
		if (loadInfo[@"bookmarkMove"]) loadInfo[@"original"] = [[[COOriginalFile alloc] initWithPath:searchPath] autorelease];
		[self startSearch:loadInfo];
		return;
	}
	if (intent.purpose != COOpenExplore) [self cancelSearch];
	[self cancelSmartEvaluation];
	if (smartQuery) loadInfo[@"smartQuery"] = smartQuery;
	// An unrelated open supersedes an unfinished panel. Never leave a
	// panel waiting for the result of a request that can no longer publish.
	if (self.awaitingFolderItems && intent.purpose != COOpenExplore)
		[thumController.thumbnailWindow performClose:thumController];
	if (readingSession.pending && readingSession.pending != loadInfo[@"switchback"]) [self cancelSwitchback];
	if ((siblingMove && siblingMove != loadInfo[@"move"]) || (bookmarkMove && bookmarkMove != loadInfo[@"bookmarkMove"]))
		[self cancelPendingNavigation];
	[thumController cancelDeferredMove];
	[parentPreview cancel];
	NSTimeInterval openPageStartTime = [NSDate timeIntervalSinceReferenceDate];
	unsigned long sequence;
	@synchronized (self) {
		sequence = ++openPageLoadSequence;
		openPageLoadPending = YES;
	}
	// A folder listing is anchored to its child path, independently of
	// changes to the order or pairing of the pages in the reader.
	COReadingPosition *origin = intent.purpose == COOpenExplore ? nil : [self positionAtIndex:self.co_firstImagePageIndex];
	// Confirming a thumbnail can close the panel as part of the command itself.
	BOOL closing = loadInfo[@"selectedImage"] || (loadInfo[@"child"] && !intent.grid);
	[pendingOpen release];
	pendingOpen = [[COPendingOpen alloc] initFrom:origin selectedImage:loadInfo[@"selectedImage"]
		closesWithGrid:intent.purpose == COOpenExplore || (self.activeGrid && !closing)];
	[self endKeyRepeats];
	// Resolve a saved bookmark before presenting a new window. Every candidate may be offline.
	if (!(bookmarkMove && !bookmarkMove.source) && !fullImagePanel.isKeyWindow && !thumController.isVisible)
		[window makeKeyAndOrderFront:self];
	[progressIndicator startAnimation:self];
	[progressIndicator displayIfNeeded];

	loadInfo[@"sequence"] = @(sequence);
	if (loadInfo[@"child"] && parentShelf) loadInfo[@"parentShelf"] = parentShelf;
	loadInfo[@"startTime"] = @(openPageStartTime);
	if (loadInfo[@"loader"] && loadInfo[@"presentation"]) {
		if (loadInfo[@"bookmarkMove"] || loadInfo[@"switchback"]) [self preparePresentation:loadInfo];
		else [self openPageLoadDidFinish:loadInfo];
		return;
	}
	NSBlockOperation *open = [NSBlockOperation blockOperationWithBlock:^{
		if ([self isCurrentOpenPageLoadSequence:loadInfo[@"sequence"]]) [self openPageLoadThread:loadInfo];
	}];
	[COImageRequests enqueueRead:open priority:COReadSelected];
}

// Only scan the current level for places when its photos cannot answer the query.
static COImageLoader *COAlternativeShelf(COImageLoader *reader)
{
	COImageLoader *listing = [[[COImageLoader alloc] initWithPath:reader.filePath readSubFolder:NO
		controller:nil folderContent:COFolderItems] autorelease];
	for (int i = 0; i < listing.realItemCount; ++i)
		if ([listing isCoverAtIndex:i]) return listing;
	return nil;
}

- (void)openPageLoadThread:(NSDictionary *)loadInfo
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	[[[NSThread currentThread] threadDictionary] setObject:[loadInfo objectForKey:@"sequence"] forKey:@"COOpenPageLoadSequence"];
	NSMutableDictionary *resultInfo = [NSMutableDictionary dictionaryWithDictionary:loadInfo];
	NSString *path = [loadInfo objectForKey:@"path"];
	if (loadInfo[@"bookmarkMove"]) {
		NSDictionary *record = loadInfo[@"bookmarkRecord"];
		COOriginalFile *file = [[[COOriginalFile alloc] initWithPath:[self pathForBookEntry:record]] autorelease];
		NSDictionary *identity = record[@"fileIdentity"];
		if (file && (!identity || [identity isEqual:COBookFileIdentity(file.path)])) {
			path = file.path;
			resultInfo[@"original"] = file;
			resultInfo[@"path"] = path;
		}
	}
	COImageLoader *newImageLoader = [self newImageLoaderForSavedPage:resultInfo path:path];
	COOpenIntent *intent = resultInfo[@"intent"];
	if (path && !newImageLoader) newImageLoader = [[COImageLoader alloc] initWithPath:path
		readSubFolder:intent.recursive controller:self folderContent:intent.content];
	if ([intent shouldListEmptyFolder:newImageLoader]) {
		[newImageLoader release];
		newImageLoader = [[COImageLoader alloc] initWithPath:path readSubFolder:NO controller:self folderContent:COFolderItems];
	}
	COSmartQuery *condition = loadInfo[@"smartQuery"];
	COSiblingMove *step = loadInfo[@"move"];
	if (condition && !intent.recursive && !step.crossing && intent.content == COFolderPages &&
		intent.purpose != COOpenRestore && !loadInfo[@"searchRoute"] && newImageLoader.usesImagePages) {
		BOOL found = NO;
		for (NSString *item in newImageLoader.pathArray) {
			if ([condition matchesPage:item inBook:nil]) { found = YES; break; }
		}
		COImageLoader *listing = found ? nil : COAlternativeShelf(newImageLoader);
		if (listing) {
			resultInfo[@"photoOrigin"] = newImageLoader;
			[newImageLoader release];
			newImageLoader = [listing retain];
		}
	}
	NSArray *nested = loadInfo[@"searchRestore"][@"searchArchives"];
	if (nested.count && !loadInfo[@"page"]) {
		NSMutableArray *parents = [NSMutableArray array];
		for (NSString *name in nested) {
			if (newImageLoader.mode != COImageLoaderModeArchive || ![name isKindOfClass:NSString.class]) break;
			NSString *label = [newImageLoader.displayPath stringByAppendingPathComponent:name];
			NSUInteger index = [newImageLoader.pathArray indexOfObject:label];
			if (index == NSNotFound) break;
			NSString *child = [newImageLoader openablePathAtIndex:(int)index];
			if (!child || [child isEqual:newImageLoader.filePath]) break;
			COImageLoader *inner = [[COImageLoader alloc] initWithPath:child readSubFolder:NO controller:self];
			if (inner.loadState != COImageLoadReady) { [inner release]; break; }
			[parents addObject:@{@"path":newImageLoader.filePath, @"page":@(index), @"owner":newImageLoader,
				@"readSubFolder":@(newImageLoader.readSubFolder)}];
			[newImageLoader release];
			newImageLoader = inner;
			resultInfo[@"path"] = child;
		}
		resultInfo[@"parents"] = parents;
		resultInfo[@"page"] = parents.count == nested.count ? loadInfo[@"searchRestore"][@"nestedPage"] : @0;
	}
	// An explicitly opened nested book gets a new loader for a temporary
	// extraction, potentially from a password-protected outer archive.
	for (NSDictionary *parent in resultInfo[@"parents"]) {
		if (parent[@"owner"]) { [newImageLoader setInTempDir:YES]; break; }
	}
	if (newImageLoader) {
		[resultInfo setObject:newImageLoader forKey:@"loader"];
		resultInfo[@"migration"] = [self migrationForImages:newImageLoader];
		if (loadInfo[@"smartQuery"] && !newImageLoader.searchResults && newImageLoader.listsFolderItems)
			resultInfo[@"smartMatches"] = COMatchItems(loadInfo[@"smartQuery"], COOriginalOrder(newImageLoader), YES, nil, nil);
		if (intent.purpose == COOpenExplore && [self isCurrentOpenPageLoadSequence:loadInfo[@"sequence"]])
			[self prepareExploration:resultInfo];
		if (loadInfo[@"parentShelf"]) {
			resultInfo[@"validatedShelf"] = [loadInfo[@"parentShelf"] validatedForLoader:newImageLoader];
			[resultInfo removeObjectForKey:@"parentShelf"];
		}
	}
	// The disk worker is reused by thumbnails and other books. It must
	// neither inherit this open's cancellation context nor wait on the UI.
	[NSThread.currentThread.threadDictionary removeObjectForKey:@"COOpenPageLoadSequence"];
	[NSOperationQueue.mainQueue addOperationWithBlock:^{ [self preparePresentation:resultInfo]; }];
	[newImageLoader release];
	[pool release];
}

// A loader is only a list of candidates. Until the requested viewport is
// ready, the visible book still owns its selection, controls and history.
- (void)preparePresentation:(NSMutableDictionary *)info
{
	COOpenIntent *intent = info[@"intent"];
	BOOL named = intent.purpose == COOpenNamedSibling;
	COSiblingMove *move = info[@"move"];
	COSwitchbackMove *jump = info[@"switchback"];
	COBookmarkMove *bookmarks = info[@"bookmarkMove"];
	COImageLoader *loader = info[@"loader"];
	if (move && (move != siblingMove || move.source != self.navigationSequence)) return;
	if (bookmarks && (bookmarks != bookmarkMove || bookmarks.source != readingSequence)) return;
	if (jump && jump != readingSession.pending) return;
	if (![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
	// Only the form of the records changes. Convert them before settings,
	// bookmarks and progress are looked up for this folder.
	[self applyMigration:info[@"migration"]];
	if (intent.purpose == COOpenExplore) {
		[self finishExploration:info];
		return;
	}
	if ((!move && !jump && !bookmarks && !named) || loader.loadState != COImageLoadReady) {
		[self openPageLoadDidFinish:info];
		return;
	}
	COOriginalFile *original = info[@"original"];
	if (bookmarks && (!original.isUnchanged ||
		![COReadingSequence settings:info[@"bookmarkRecord"] matchLoader:loader defaultRecursive:readSubFolder])) {
		[info removeObjectForKey:@"presentation"];
		[self openPageLoadDidFinish:info];
		return;
	}
	if (original && !original.isUnchanged) { [self cancelPendingNavigation]; return; }
	NSDictionary *identity = jump.destination.reference[@"fileIdentity"];
	if (!loader.searchResults && identity && ![identity isEqual:COBookFileIdentity(loader.filePath)]) {
		[info removeObjectForKey:@"presentation"];
		[self openPageLoadDidFinish:info];
		return;
	}

	// The grid can move between chapters inside the already open volume.
	// Resolve that destination in the existing order, just like a position key.
	BOOL last = move.start == COSiblingLastPage;
	if (intent.grid && move && loader.usesImagePages && imageLoader.usesImagePages &&
		readingSequence.recursive && !COPathsEqualForHistoryLookup(loader.filePath, readingSequence.root)) {
		NSSet *chapter = [NSSet setWithArray:loader.pathArray];
		NSUInteger index = [readingSequence.items indexOfObjectWithOptions:last ? NSEnumerationReverse : 0
			passingTest:^BOOL(NSString *path, NSUInteger i, BOOL *stop) { return [chapter containsObject:path]; }];
		if (index != NSNotFound) {
			info[@"volume"] = readingSequence;
			info[@"presentation"] = [[[COBookPresentation alloc] initWithExploration:self settings:nil
				orderedPages:nil atIndex:(int)index] autorelease];
		}
	}
	// An explicit bookmark already identified its settings. Never ask to
	// adopt another book's settings or resume its last page during a cycle.
	COBookPresentation *incoming = info[@"presentation"] ?: (bookmarks ? [self presentationForLoader:loader settings:info[@"bookmarkRecord"]
		key:info[@"bookmarkKey"] recovery:nil] : [self presentationForLoader:loader overrides:nil]);
	if (![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
	NSDictionary *settings = incoming.settings;
	if (!info[@"volume"]) incoming.anchor = last ? loader.itemCount - 1 : (named || move.start == COSiblingResume) ?
		[self resumeIndexForLoader:loader historyPath:incoming.recoveryPath progress:nil] : 0;
	// Restoring settings or asking to resume can run a nested event loop.
	if (move != siblingMove || (jump && jump != readingSession.pending) || ![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
	if (jump) {
		if (jump.destination.shuffled && loader.supportsSpreads) {
			incoming.orderedBookPages = loader.pathArray;
			incoming.shuffledPairings = jump.destination.shuffledPairings;
		}
		if (!loader.searchResults) [jump.destination restoreOrderInLoader:loader];
		NSRange range = [self rangeForLocation:jump.destination loader:loader relocating:YES];
		if (!range.length) {
			[info removeObjectForKey:@"presentation"];
			[self openPageLoadDidFinish:info];
			return;
		}
		incoming.anchor = (int)range.location;
	}
	// A directory of images needs the reader's actual spread before its
	// containing folder can be shown. Its pages are not a folder grid.
	BOOL grid = thumController && !loader.usesImagePages && [intent showsGridForLoader:loader];
	BOOL gridNeedsBookmarks = grid && thumController.bookmarksOnly;
	NSArray *targets = bookmarks || gridNeedsBookmarks ? [self bookmarksForLoader:loader settings:settings] : nil;
	COReadingSequence *sequence = info[@"volume"] ?: [[[COReadingSequence alloc] initWithLoader:loader outerArchive:nil] autorelease];
	if (bookmarks) {
		NSDictionary *mark = [bookmarks firstBookmarkIn:targets sequence:sequence];
		if (!mark) {
			[info removeObjectForKey:@"presentation"];
			[self openPageLoadDidFinish:info];
			return;
		}
		incoming.anchor = [mark[@"page"] intValue] - 1;
		info[@"bookmark"] = mark;
		info[@"bookmarkSequence"] = sequence;
	}
	info[@"presentation"] = incoming;
	if (smartQuery && !loader.searchResults && !jump && !info[@"volume"]) {
		[self openPageLoadDidFinish:info];
		return;
	}
	if (jump && loader.isBookShelf) {
		[self openPageLoadDidFinish:info];
		return;
	}
	if (jump) {
		[self prepareSwitchback:jump sequence:sequence index:incoming.anchor opening:info];
		return;
	}
	NSOperation *read;
	if (grid) {
		NSMutableArray *marks = [NSMutableArray arrayWithArray:settings[@"marks"] ?: @[]];
		[Controller removeSupersededPagePairingsFrom:marks];
		int limit = singleSetting;
		COFolderThumbnailLayout *layout = [[[COFolderThumbnailLayout alloc] initWithDocument:sequence
			readMode:incoming.readMode marks:marks threshold:limit] autorelease];
		read = [thumController prepareGridFor:sequence presentation:incoming bookmarks:targets fromEnd:last layout:layout canPair:^BOOL(NSSize size, int page, BOOL previous) {
			return [sequence canStartSpreadAtIndex:page - (previous ? 2 : 1)] && COCanPair(size, page, previous, marks, limit);
		}];
	} else if (loader.isBookShelf) {
		NSBlockOperation *cover = [loader.requests newPreviewOperation];
		__block NSOperation *owner = cover;
		[cover addExecutionBlock:^{
			incoming.cover = [loader.requests shelfCoverForItem:sequence.items[incoming.anchor] priority:COReadSelected owner:owner];
		}];
		read = [cover autorelease];
	} else {
		NSUInteger width = COReadsSpreads(loader, incoming.readMode) ? MIN(2, loader.itemCount) : 1;
		if (last && ![sequence canStartSpreadAtIndex:incoming.anchor - 1]) width = 1;
		int first = last ? incoming.anchor + 1 - (int)width : incoming.anchor;
		read = [[[COReaderLoad alloc] initWithSequence:sequence index:first initial:@[] count:width prefetch:NO] autorelease];
	}
	move.preparation = read;
	bookmarks.preparation = read;
	// Keep the read alive until its result is consumed, including when the
	// operation was cancelled between decoding and the next main-loop turn.
	NSBlockOperation *publish = [NSBlockOperation blockOperationWithBlock:^{
		if (read.cancelled || move != siblingMove || ![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
		if ([read isKindOfClass:COReaderLoad.class]) {
			incoming.pages = ((COReaderLoad *)read).pages;
			if (thumController && intent.grid && loader.usesImagePages && incoming.pages.count) {
				[self prepareImageGridForOpening:info read:(COReaderLoad *)read last:last];
				return;
			}
		}
		[self openPageLoadDidFinish:info];
	}];
	[publish addDependency:read];
	[NSOperationQueue.mainQueue addOperation:publish];
	[lookaheadQueue addOperation:read];
}

// Keep the old directory, history and keyboard targets together until the
// first screen of the destination directory can replace them in one turn.
- (void)prepareImageGridForOpening:(NSMutableDictionary *)info read:(COReaderLoad *)read last:(BOOL)last
{
	COReadingSequence *images = read.sequence;
	COBookPresentation *incoming = info[@"presentation"];
	COSiblingMove *move = info[@"move"];
	NSArray *marks = info[@"volume"] ? [[marksArray copy] autorelease] :
		[self marksForImagePairings:incoming.settings[@"imagePairings"] loader:images.loader];
	NSString *child = images.items[incoming.anchor], *path = child.stringByDeletingLastPathComponent;
	NSMutableDictionary *listing = [NSMutableDictionary dictionaryWithDictionary:@{
		@"path":path, @"gridChild":child, @"defaultRecursive":@(readSubFolder)
	}];
	listing[@"folderState"] = [readingSession stateForFolder:path reference:nil];
	listing[@"searchRoute"] = info[@"searchRoute"];
	NSBlockOperation *enumerate = [NSBlockOperation blockOperationWithBlock:^{
		if (![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
		NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
		thread[@"COOpenPageLoadSequence"] = info[@"sequence"];
		@try {
			listing[@"loader"] = [[[COImageLoader alloc] initWithPath:path readSubFolder:NO
				controller:self folderContent:COFolderItems] autorelease];
			if (![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
			[self prepareExploration:listing];
		} @finally {
			[thread removeObjectForKey:@"COOpenPageLoadSequence"];
		}
		[NSOperationQueue.mainQueue addOperationWithBlock:^{
			if (![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
			COImageLoader *loader = listing[@"loader"];
			COBookPresentation *view = listing[@"presentation"];
			if (!view) {
				[self cancelPendingNavigation];
				if (![self openSiblingAfterRejected:info]) [self reportOpeningFailure:loader.loadError atPath:path];
				return;
			}
			COGridExploration *grid = [self explorationForListing:listing record:view.settings];
			COReadingSettings settings = {incoming.readMode, incoming.unshuffledSortMode, incoming.descending};
			if ([grid followImages:images settings:settings shuffled:info[@"volume"] && sortMode == 1 keepAnchor:YES])
				grid.storedBookmarks = [self mappedShelfBookmarks:grid.storedBookmarks loader:loader];
			grid.hasExplicitAnchor = YES;
			if (move && move.start == COSiblingFirstPage) grid.thumbnailAnchorPage = 1;
			else if (last) grid.thumbnailAnchorPage = loader.itemCount;
			view.anchor = grid.thumbnailAnchorPage - 1;
			if (thumController.bookmarksOnly) {
				NSArray *saved = info[@"volume"] ? bookmarkArray : [self bookmarksForLoader:images.loader settings:incoming.settings];
				[grid projectBookmarks:saved fromSequence:images];
			}
			COFolderThumbnailLayout *layout = [[[COFolderThumbnailLayout alloc] initWithListing:grid.readingSequence
				reader:images readMode:incoming.readMode marks:marks threshold:singleSetting] autorelease];
			NSOperation *preview = [thumController prepareGridFor:grid.readingSequence presentation:view
				bookmarks:grid.availableBookmarks fromEnd:last layout:layout canPair:nil];
			move.preparation = preview;
			NSBlockOperation *publish = [NSBlockOperation blockOperationWithBlock:^{
				if (preview.cancelled || ![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
				info[@"imageGrid"] = grid;
				info[@"gridPresentation"] = view;
				[self openPageLoadDidFinish:info];
			}];
			[publish addDependency:preview];
			[NSOperationQueue.mainQueue addOperation:publish];
			[lookaheadQueue addOperation:preview];
		}];
	}];
	move.preparation = enumerate;
	[COImageRequests enqueueRead:enumerate priority:COReadSelected];
}

- (BOOL)isCurrentOpenPageLoadSequence:(NSNumber *)sequenceNumber
{
	if (!sequenceNumber) return YES;
	@synchronized (self) { return openPageLoadPending && sequenceNumber.unsignedLongValue == openPageLoadSequence; }
}

- (COBookRecords *)bookRecords
{
	if (!bookRecords) bookRecords = [[COBookRecords alloc] initWithDefaults:defaults];
	return bookRecords;
}

- (NSDictionary *)referenceForCurrentSettings
{
	return [self referenceForSettingsWithLoader:imageLoader];
}

- (NSDictionary *)referenceForLoader:(COImageLoader *)loader
{
	if (loader == imageLoader) return currentBookReference;
	return loader == exploration.readingSequence.loader ? exploration.reference : nil;
}

- (NSDictionary *)referenceForSettingsWithLoader:(COImageLoader *)loader
{
	NSDictionary *original = [self referenceForLoader:loader];
	if (!original) return nil;
	NSMutableDictionary *reference = [NSMutableDictionary dictionaryWithDictionary:original];
	if (loader.searchResults) return reference;
	if (loader.isImageFolderBook) reference[@"imageFolderBook"] = @YES;
	else if (loader.listsFolderItems) reference[@"shelfReadSubFolder"] = @NO;
	if (loader.isPhotoSequence) reference[@"photoSequence"] = @YES;
	if (loader.hasSubfolderContent || loader.usesImagePages)
		reference[@"directoryRecursive"] = @(loader.readSubFolder);
	return reference;
}

- (NSString *)keyForCurrentSettings
{
	return [self keyForSettingsWithLoader:imageLoader];
}

- (NSString *)keyForSettingsWithLoader:(COImageLoader *)loader
{
	NSString *key = nil;
	[self bookSettingsAtPath:loader.filePath key:&key loader:loader];
	return key ?: [ViewerBookSettingsKey resolvedKeyWithExistingKeys:[defaults dictionaryForKey:@"BookSettings"].allKeys ?: @[]
		existingKey:nil baseName:loader.filePath.lastPathComponent];
}

- (void)setBookmarkRevisionFromRecord:(NSDictionary *)record
{
	[bookmarkRevision release];
	bookmarkRevision = [[COBookmarkRevision revisionOfRecord:record] retain];
}

// A temporary reversal changes the screen but leaves the numbers on disk
// in the order used when the document is next opened. A shuffle is applied
// *after* this conversion and removed before converting back.
- (int)translatePageOrder:(int)index
{
	return imageLoader.usesDocumentPages && savedPageOrderDescending != sortDescending &&
		index >= 0 && index < (imageLoader.readingFilter.source.count ?: self.pageCount) ? (int)(imageLoader.readingFilter.source.count ?: self.pageCount) - 1 - index : index;
}

- (NSArray *)translateBookmarkOrder:(NSArray *)bookmarks
{
	return imageLoader.usesDocumentPages && savedPageOrderDescending != sortDescending ?
		COReversedBookmarks(bookmarks, imageLoader.readingFilter.source.count ?: readingSequence.items.count) : bookmarks;
}

- (void)adoptBookmarksFromRecord:(NSDictionary *)record
{
	[self setBookmarkRevisionFromRecord:record];
	NSArray *saved = [self translateBookmarkOrder:[self bookmarksForLoader:imageLoader settings:record]];
	if (readingSession.bookShuffle && imageLoader.usesDocumentPages)
		saved = [readingSession.bookShuffle bookmarksForDisplay:saved];
	if (imageLoader.readingFilter && imageLoader.usesDocumentPages) {
		imageLoader.unfilteredBookmarks = saved;
		saved = [imageLoader.readingFilter visibleBookmarks:saved];
	}
	[bookmarkArray setArray:saved];
}

- (void)reloadBookmarksFromRecord:(NSDictionary *)record
{
	[bookmarkUndoManager removeAllActions];
	[self adoptBookmarksFromRecord:record];
	[self setBookmarkMenu];
}

// The editor and the menu use numbers in the current view. Store search
// marks against their originals, including marks hidden by the filter.
- (NSArray *)searchBookmarksForSaving:(NSArray *)marks
{
	COSearchResults *results = imageLoader.searchResults;
	if (!marks.count || !results || [readingSequence.items isEqualToArray:results.paths]) return marks;
	COImageLoader *full = [[[COImageLoader alloc] initWithSearchResults:results orderedPaths:results.paths] autorelease];
	return [self mappedShelfBookmarks:marks loader:full];
}

// Only edits in the image window and its horizontal folder browser reach
// this point. Check the saved revision again before updating the record.
- (BOOL)commitBookmarkList:(NSArray *)displayed
{
	if (self.activeGrid || !currentBookReference || !readingSequence.items.count) return NO;
	NSString *key = self.keyForCurrentSettings;
	COBookShuffle *shuffle = readingSession.bookShuffle;
	NSArray *all = imageLoader.readingFilter ? [imageLoader.readingFilter mergedBookmarks:displayed original:imageLoader.unfilteredBookmarks ?: @[]] : displayed;
	NSArray *saved = [self translateBookmarkOrder:shuffle && imageLoader.usesDocumentPages ?
		[shuffle bookmarksForSaving:all] : all];
	saved = [self searchBookmarksForSaving:saved];
	BOOL changed = [self.bookRecords replaceBookmarks:saved basedOn:bookmarkRevision forKey:key
		reference:self.referenceForCurrentSettings];
	NSDictionary *record = [defaults dictionaryForKey:@"BookSettings"][key];
	if (!changed) {
		[self reloadBookmarksFromRecord:record];
		[self setInfoString:NSLocalizedString(@"Bookmarks changed. Check the updated list.", @"")];
		return NO;
	}
	[self setBookmarkRevisionFromRecord:record];
	if (imageLoader.readingFilter) imageLoader.unfilteredBookmarks = all;
	[bookmarkArray setArray:displayed ?: @[]];
	return YES;
}

// A document's bookmark numbers change only when its regular page order
// is saved. A temporary reversal and a shuffle leave the record untouched.
- (void)saveOverrides:(NSDictionary *)changes reset:(BOOL)reset context:(id<COReadingContext>)source
{
	COImageLoader *loader = source.readingSequence.loader;
	NSDictionary *reference = [self referenceForSettingsWithLoader:loader];
	if (!reference) return;
	// A nil change set without a reset means the shared defaults just changed.
	BOOL updateOrder = loader.usesDocumentPages && (reset || !changes || changes[@"sortDescending"]);
	BOOL saved = source == self ? savedPageOrderDescending : exploration.savedPageOrderDescending;
	if (!changes && !reset && (!updateOrder || saved == source.sortDescending)) return;
	NSString *key = [self keyForSettingsWithLoader:loader];
	NSDictionary *previous = updateOrder ? [defaults dictionaryForKey:@"BookSettings"][key] : nil;
	// Another window may already have numbered these pages in the new order.
	BOOL numberedDescending = previous[@"sortDescending"] ? [previous[@"sortDescending"] boolValue] : saved;
	BOOL reverse = updateOrder && numberedDescending != source.sortDescending;
	BOOL edited = updateOrder && source == self && ![bookmarkRevision matches:previous reference:reference];
	[self.bookRecords saveOverrides:changes reset:reset forKey:key reference:reference
		reversingPages:reverse ? source.readingSequence.items.count : 0];
	if (!updateOrder || (!reverse && !edited && saved == source.sortDescending)) return;
	NSDictionary *record = [defaults dictionaryForKey:@"BookSettings"][key];
	if (source == self) {
		// Pending manual pairs use the saved order even while the window is shuffled.
		if (saved != sortDescending && currentBookSetting[@"marks"])
			currentBookSetting[@"marks"] = COReversedPairings(currentBookSetting[@"marks"], readingSequence.items.count);
		savedPageOrderDescending = sortDescending;
		if (edited) [bookmarkUndoManager removeAllActions];
		[self adoptBookmarksFromRecord:record];
		[self setBookmarkMenu];
	} else {
		exploration.savedPageOrderDescending = source.sortDescending;
		NSArray *marks = [self bookmarksForLoader:loader settings:record];
		exploration.storedBookmarks = exploration.shuffle ? [exploration.shuffle bookmarksForDisplay:marks] : marks;
	}
}

- (void)saveCurrentBookSettingsResettingOverrides:(BOOL)reset
{
	if (!currentBookPath || !currentBookReference || (!reset && !currentBookSetting.count)) return;
	[self saveOverrides:currentBookSetting reset:reset context:self];
	[currentBookSetting removeAllObjects];
}

- (NSDictionary *)currentProgressSelectingIndex:(NSUInteger)selected
{
	if (!currentBookReference) return nil;
	if (_temporarySelection && selected == NSNotFound) {
		NSDictionary *item = [self searchItemAtPath:_temporarySelection.anchor results:searchRoute.results];
		if (!item) return nil;
		NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:currentBookReference];
		entry[@"shelfItem"] = item;
		entry[@"searchPhoto"] = @(_temporarySelection.wantsPhotos);
		entry[@"lastWasShelf"] = @(!_temporarySelection.wantsPhotos);
		return entry;
	}
	if (imageLoader.loadState != COImageLoadReady) return nil;
	COReadingPosition *position = selected != NSNotFound ? [self positionAtIndex:(int)selected] :
		[readingSession resumePositionInSequence:readingSequence];
	if (!position) return nil;
	int page = selected == NSNotFound && preservedCoverPage ? preservedCoverPage : position.index;
	if (page < 0 || page >= readingSequence.items.count) return nil;
	if (imageLoader.searchResults) {
		NSDictionary *item = [self shelfItemForPosition:position];
		if (!item) return nil;
		NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:currentBookReference];
		entry[@"shelfItem"] = item;
		entry[@"searchPhoto"] = @(imageLoader.isPhotoSequence);
		entry[@"lastWasShelf"] = @(imageLoader.listsFolderItems);
		return entry;
	}
	int displayed = page;
	if (imageLoader.readingFilter) {
		page = selected == NSNotFound ? (int)imageLoader.readingFilter.anchor : [imageLoader originalIndex:page];
		if ([imageLoader.readingFilter displayIndex:page] < 0) return progressBeforeEmpty;
		displayed = (int)[imageLoader.readingFilter displayIndex:page];
	}
	if (readingSession.bookShuffle) page = [readingSession.bookShuffle savedIndexForDisplayIndex:page];
	page = [self translatePageOrder:page];
	NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:currentBookReference];
	NSDictionary *shelf = [self positionRecordForPath:currentBookPath field:@"shelfItem" loader:imageLoader];
	entry[@"alternateShelfItem"] = shelf[@"alternateShelfItem"];
	entry[@"shelfItem"] = shelf[@"shelfItem"];
	if (imageLoader.mode == COImageLoaderModeDirectory) {
		entry[@"imageFolderBook"] = @(imageLoader.isImageFolderBook);
		if (imageLoader.isImageFolderBook && !preservedCoverPage) {
			NSDictionary *original = [self shelfItemAtIndex:displayed];
			if (!original) return nil;
			NSMutableDictionary *item = [NSMutableDictionary dictionaryWithDictionary:original];
			item[@"page"] = @(page);
			entry[@"imageFolderPage"] = item;
		} else {
			entry[@"imageFolderPage"] = COImageFolderPage([self positionRecordForPath:currentBookPath field:@"imageFolderPage" loader:imageLoader]);
		}
	}
	if (readingSequence.listing || imageLoader.isImageFolderBook) {
		NSDictionary *reading = [self positionRecordForPath:currentBookPath field:@"page" loader:imageLoader];
		entry[@"pageItem"] = reading[@"pageItem"];
		entry[@"page"] = reading[@"page"];
		entry[COPagesListFoldersKey] = reading[COPagesListFoldersKey];
	} else {
		entry[@"page"] = @(page);
		entry[@"pageItem"] = [self shelfItemAtIndex:displayed];
		entry[COPagesListFoldersKey] = @YES;
	}
	if (readingSequence.listing) {
		// Recents reopen the last view. A direct shelf and a recursive shelf can
		// have completely different entries at the same directory path.
		if (!imageLoader.hasSubfolderContent)
			[entry removeObjectForKey:@"alternateShelfItem"];
		else if (shelf && [shelf[@"shelfItem"][@"recursive"] boolValue] != imageLoader.readSubFolder)
			entry[@"alternateShelfItem"] = shelf[@"shelfItem"];
		entry[@"shelfItem"] = [self shelfItemAtIndex:displayed];
		entry[@"lastWasShelf"] = @YES;
	}
	return entry;
}

// Only confirmed positions are recorded. A nested archive is addressed by
// its entry names inside the outer book, never by an extraction directory.
- (void)recordSearchProgress:(NSDictionary *)entry
{
	if (!searchRoute || openRecentLimit <= 0) return;
	NSString *path = searchRoute.results.path;
	int searchIndex = -1, bookIndex = -1;
	NSDictionary *previous = [self searchFromRecentItems:path index:&searchIndex];
	if (_temporarySelection && [previous[@"shelfItem"] isEqual:entry[@"shelfItem"]]) return;
	NSDictionary *reference = imageLoader.searchResults ? currentBookReference : [self bookReferenceForPath:path];
	if (!reference) return;
	NSMutableDictionary *search = [NSMutableDictionary dictionaryWithDictionary:reference];
	NSDictionary *book = nil;
	if (searchRoute.volume) {
		NSDictionary *hit = [self searchItemAtPath:searchRoute.volume results:searchRoute.results];
		if (!hit) return;
		search[@"shelfItem"] = hit;
		search[@"searchReading"] = @YES;
		book = entry ?: currentBookReference;
		NSMutableArray *archives = [NSMutableArray array];
		for (NSDictionary *parent in archiveNavigationStack) {
			COImageLoader *owner = parent[@"owner"];
			if (!owner) continue;
			int index = [parent[@"page"] intValue];
			NSString *name = [owner itemNameAtIndex:index];
			if (!name || name.length <= owner.displayPath.length) return;
			if (!archives.count) {
				NSDictionary *original = [self bookReferenceForPath:owner.filePath];
				if (!original) return;
				NSMutableDictionary *outer = [NSMutableDictionary dictionaryWithDictionary:original];
				outer[@"page"] = @(index);
				outer[COPagesListFoldersKey] = @YES;
				book = outer;
			}
			[archives addObject:[name substringFromIndex:owner.displayPath.length + 1]];
		}
		if (archives.count) {
			search[@"searchArchives"] = archives;
			search[@"nestedPage"] = entry[@"page"] ?: @0;
		}
		if (!book || (imageLoader.isInTempDir && !archives.count)) return;
		NSString *destination = book[@"temppath"];
		if (!COPathsEqualForHistoryLookup(searchRoute.volume, destination)) {
			if (!CODirectChild(searchRoute.volume, destination)) return;
			NSMutableArray *trail = [NSMutableArray array];
			while (!COPathsEqualForHistoryLookup(destination, searchRoute.volume)) {
				NSDictionary *identity = COBookFileIdentity(destination);
				[trail insertObject:@{@"temppath":destination, @"fileIdentity":identity ?: @{}} atIndex:0];
				destination = destination.stringByDeletingLastPathComponent;
			}
			search[@"searchTrail"] = trail;
		}
		search[@"searchBook"] = book;
		[self searchFromRecentItems:book[@"temppath"] index:&bookIndex];
	} else {
		if (entry) [search addEntriesFromDictionary:entry];
		search[@"searchBook"] = previous[@"searchBook"];
	}
	[self.bookRecords recordSearch:search replacingIndex:searchIndex < 0 ? nil : @(searchIndex)
		book:book replacingIndex:bookIndex < 0 ? nil : @(bookIndex) limit:openRecentLimit];
}

- (void)saveCurrentBookSelectingPath:(NSString *)selectedPath
{
	if (!currentBookPath || !currentBookReference || (!_temporarySelection && imageLoader.loadState != COImageLoadReady)) return;
	if (photoOrigin) return;
	if (!imageLoader.readingFilter && (!searchRoute || !imageLoader.isInTempDir)) [self saveCurrentBookSettingsResettingOverrides:NO];
	// A confirmed thumbnail may be in a different row from the cover behind the panel.
	NSUInteger selected = readingSequence.listing && selectedPath ? [completeMutableArray indexOfObject:selectedPath] : NSNotFound;
	NSDictionary *entry = [self currentProgressSelectingIndex:selected];
	if (!entry) return;
	int index;
	if (searchRoute && openRecentLimit > 0) {
		[self recordSearchProgress:entry];
	} else if (openRecentLimit > 0) {
		NSNumber *existing = [self searchFromRecentItems:currentBookPath index:&index] ? @(index) : nil;
		[self.bookRecords recordRecent:entry replacingIndex:existing limit:openRecentLimit];
	} else {
		[self.bookRecords limitRecentsToCount:0];
	}

	if (imageLoader.searchResults || (searchRoute && imageLoader.isInTempDir)) return;
	if (selected == NSNotFound && preservedCoverPage && !alwaysRememberLastPage) return;
	NSNumber *existing = [self searchFromLastPages:currentBookPath index:&index] ? @(index) : nil;
	[self.bookRecords recordPage:alwaysRememberLastPage && ([entry[@"page"] intValue] > 0 || entry[@"shelfItem"] || entry[@"imageFolderPage"]) ? entry : nil
		replacingIndex:existing];
}

- (void)reportOpeningFailure:(NSError *)error atPath:(NSString *)path
{
	NSString *message = [NSString localizedStringWithFormat:NSLocalizedString(@"Could not open “%@”.", @""),
		path.lastPathComponent ?: @""];
	if (COIsSavedSearchPath(path)) message = NSLocalizedString(@"The Smart Folder could not be opened.", @"");
	if (currentBookPath) {
		[self setInfoString:COIsSavedSearchPath(path) && error ? error.localizedDescription : message];
		return;
	}
	if (![window isKindOfClass:NSWindow.class] || window.attachedSheet) return;
	unsigned long request = openPageLoadSequence;
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = message;
	alert.informativeText = [NSString localizedStringWithFormat:
		NSLocalizedString(@"%@ Check the file and try opening it again.", @""),
		error.localizedDescription ?: NSLocalizedString(@"The contents could not be read.", @"")];
	[alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
		if (request == openPageLoadSequence && !currentBookPath && !searchOperation) [window performClose:self];
	}];
}

- (void)openPageLoadDidFinish:(NSDictionary *)loadInfo
{
	unsigned long loadSequence = [[loadInfo objectForKey:@"sequence"] unsignedLongValue];
	if (!loadInfo[@"sequence"] || ![self isCurrentOpenPageLoadSequence:loadInfo[@"sequence"]]) {
		NSLog(@"cooViewer openPage ignore stale loader: path=%@ sequence=%lu current=%lu",
			  [loadInfo objectForKey:@"path"],
			  loadSequence,
			  openPageLoadSequence);
		return;
	}
	COSiblingMove *move = loadInfo[@"move"];
	COSwitchbackMove *jump = loadInfo[@"switchback"];
	COBookmarkMove *bookmarks = loadInfo[@"bookmarkMove"];
	if (move && (move != siblingMove || move.source != self.navigationSequence)) return;
	if (bookmarks && (bookmarks != bookmarkMove || bookmarks.source != readingSequence)) return;
	if (jump && jump != readingSession.pending) return;
	COImageLoader *candidate = loadInfo[@"loader"];
	if (candidate.loadState == COImageLoadCancelled) {
		[self cancelPendingNavigation];
		// Declining a password passes over the locked books, not the whole move.
		if ([self openSiblingAfterRejected:loadInfo]) return;
		if (!currentBookPath && !bookmarks) [window performClose:self];
		return;
	}
	if (jump && !loadInfo[@"presentation"]) {
		[self cancelPendingNavigation];
		NSBeep();
		return;
	}
	COOriginalFile *original = loadInfo[@"original"];
	if (bookmarks) {
		if (!bookmarks.source && ![self canStartWithoutWindow]) { [self cancelPendingNavigation]; return; }
		NSDictionary *record = [defaults dictionaryForKey:@"BookSettings"][loadInfo[@"bookmarkKey"]];
		if (candidate.loadState != COImageLoadReady || !loadInfo[@"presentation"] || !original.isUnchanged || ![record isEqual:loadInfo[@"bookmarkRecord"]] ||
			![loadInfo[@"bookmarkSequence"] containsBookmark:loadInfo[@"bookmark"]]) {
			[self continueBookmarkMove];
			return;
		}
	}
	if (original && !original.isUnchanged) {
		[self cancelPendingNavigation];
		if (!currentBookPath) [window performClose:self];
		return;
	}
	int page = [[loadInfo objectForKey:@"page"] intValue];
	BOOL last = move ? move.start == COSiblingLastPage : [loadInfo[@"last"] boolValue];
	NSString *selectedImage = loadInfo[@"selectedImage"];
	NSTimeInterval openPageStartTime = [[loadInfo objectForKey:@"startTime"] doubleValue];
	NSTimeInterval openPageElapsed = [NSDate timeIntervalSinceReferenceDate] - openPageStartTime;
	if (openPageElapsed >= 1.0) {
		NSLog(@"cooViewer openPage slow loader: path=%@ elapsed=%.3f mode=%ld count=%d",
			  [loadInfo objectForKey:@"path"],
			  openPageElapsed,
			  candidate ? (long)candidate.mode : -1L,
			  candidate ? [candidate itemCount] : 0);
	}

	if (candidate.loadState == COImageLoadFailed) {
		[progressIndicator stopAnimation:self];
		[self endPendingNavigation];
		if ([self openSiblingAfterRejected:loadInfo]) return;
		if (loadInfo[@"searchRestore"]) {
			COSearchRoute *route = loadInfo[@"searchRoute"];
			[self showSearch:route selecting:route.volume asGrid:NO];
		}
		[self reportOpeningFailure:candidate.loadError atPath:loadInfo[@"path"]];
		return;
	}

	// A bookmark requires its exact destination. Ordinary opens may fall back to the first page.
	NSDictionary *shelfItem = loadInfo[@"shelfItem"];
	int shelfIndex = [self indexForShelfItem:shelfItem loader:candidate];
	NSString *child = loadInfo[@"child"];
	NSString *target = selectedImage ?: child;
	NSUInteger targetIndex = COIndexOfPath(candidate.pathArray, target);
	BOOL olderNumbering = loadInfo[@"pageRecord"] && ![loadInfo[@"pageRecord"][COPagesListFoldersKey] boolValue];
	int availablePages = candidate.realItemCount - (olderNumbering ? (int)candidate.listedFolders.count : 0);
	if ((shelfItem && shelfIndex < 0) ||
		(target && targetIndex == NSNotFound) ||
		([loadInfo[@"requireContent"] boolValue] && candidate.showsEmptyPlaceholder) ||
		([loadInfo[@"requirePage"] boolValue] && (candidate.showsEmptyPlaceholder || (!shelfItem && (page < 0 || page >= availablePages))))) {
		BOOL empty = candidate.showsEmptyPlaceholder;
		[self endPendingNavigation];
		[progressIndicator stopAnimation:self];
		if (empty && [self openSiblingAfterRejected:loadInfo]) return;
		if (empty && move) return;
		if (!currentBookPath) [window performClose:self];
		NSBeep();
		return;
	}

	if (selectedImage) selectedImage = candidate.pathArray[targetIndex];
	else if (child) child = candidate.pathArray[targetIndex];

	// Resolve the destination while the outgoing session is still valid.
	// Either confirmation can run a nested event loop, including a new open.
	BOOL siblingCover = move && move.start == COSiblingFirstPage;
	NSDictionary *parent = [loadInfo[@"parents"] lastObject];
	BOOL enteringChild = [parent[@"path"] isEqual:currentBookPath] ||
		(self.isBookShelf && loadInfo[@"fromShelf"] && [loadInfo[@"path"] isEqual:currentBookPath]);
	NSString *selection = enteringChild ? selectedImage ?: loadInfo[@"path"] : nil;
	COBookPresentation *incoming = loadInfo[@"presentation"];
	if (incoming) page = incoming.anchor;
	else {
		// A reopen can preview unsaved settings and progress. No record is
		// written until the destination survives both confirmations.
		BOOL reopening = currentBookReference && [candidate.filePath isEqual:currentBookPath] &&
			(!currentBookReference[@"fileIdentity"] || [currentBookReference[@"fileIdentity"] isEqual:COBookFileIdentity(candidate.filePath)]);
		BOOL sameView = reopening && [COReadingSequence settings:self.referenceForCurrentSettings
			matchLoader:candidate defaultRecursive:readSubFolder];
		incoming = [self presentationForLoader:candidate overrides:sameView ? currentBookSetting : nil];
		if (![self isCurrentOpenPageLoadSequence:loadInfo[@"sequence"]]) return;
		if (loadInfo[@"fromShelf"]) [incoming useListing:loadInfo[@"fromShelf"] forImages:candidate];
		if (loadInfo[@"searchRestore"] && !loadInfo[@"page"]) {
			NSDictionary *fallback = loadInfo[@"searchRestore"][@"searchBook"];
			NSNumber *saved = [self savedPageForLoader:candidate historyPath:nil progress:nil] ?:
				[self savedPageForLoader:candidate historyPath:nil progress:fallback];
			page = saved.intValue;
		} else if (siblingCover) page = 0;
		else if (!last && !target && !shelfItem && !loadInfo[@"page"]) {
			NSDictionary *progress = reopening && (openRecentLimit > 0 || alwaysRememberLastPage)
				? [self currentProgressSelectingIndex:NSNotFound] : nil;
			page = [self resumeIndexForLoader:candidate historyPath:incoming.recoveryPath progress:progress];
		}
		if (![self isCurrentOpenPageLoadSequence:loadInfo[@"sequence"]]) return;
	}
	if (shelfItem) page = [self indexForShelfItem:shelfItem loader:candidate];
	if ([loadInfo[@"searchRoute"] volumeHasChanged]) {
		[self cancelPendingNavigation];
		if ([self openSiblingAfterRejected:loadInfo]) return;
		COSearchRoute *route = loadInfo[@"searchRoute"];
		if (loadInfo[@"searchRestore"]) [self showSearch:route selecting:route.volume asGrid:NO];
		[self setInfoString:NSLocalizedString(@"The original has changed. Reload the Smart Folder.", @"")];
		return;
	}
	if ((shelfItem && page < 0) || (original && !original.isUnchanged) ||
		(candidate.documentVersion && ![candidate.documentVersion isEqual:COFileVersion(candidate.filePath)])) {
		[self cancelPendingNavigation];
		if (!currentBookPath) [window performClose:self];
		return;
	}

	NSDictionary *matches = loadInfo[@"smartMatches"];
	if (smartQuery && !candidate.searchResults && !matches)
		matches = COMatchItems(smartQuery, COOriginalOrder(candidate), NO, candidate.usesDocumentPages ? candidate.displayPath : nil, nil);
	COReadingFilter *projection = COProjection(candidate, readingQuery, matches);
	if (projection && ((!projection.displayCount && (move.crossing || bookmarks)) ||
		(jump && [projection displayIndex:page] < 0))) {
		[self cancelPendingNavigation];
		[self openSiblingAfterRejected:loadInfo];
		return;
	}
	// Only the winning request may replace the displayed book.
	CORequestedView requestedView = pendingOpen.view;
	[self endPendingNavigation];
	if (loadInfo[@"volume"]) {
		[progressIndicator stopAnimation:self];
		if (loadInfo[@"volume"] != readingSequence) return;
		[self cancelInFlightLoadAndClearBuffer];
		[self clearComposedImage];
		nowPage = last ? incoming.anchor + 1 - (int)incoming.pages.count : incoming.anchor;
		[imageMutableArray setArray:incoming.pages];
		if (last && incoming.pages.count == 2 && !self.bufferFormsPair) {
			[imageMutableArray removeObjectAtIndex:0];
			++nowPage;
		}
		[self acceptMoveToPage:nowPage];
		[self displayBufferedPages:self.bufferFormsPair ? 2 : 1 composed:nil];
		[self publishExploration:loadInfo[@"imageGrid"] prepared:loadInfo[@"gridPresentation"]];
		return;
	}
	id<COReadingContext> source = self.displayContext;
	if (enteringChild && source.readingSequence.listing) {
		[parentOrder release];
		parentOrder = [[COFolderOrder alloc] initWithShelf:source.readingSequence sort:source.sortMode
			descending:source.sortDescending readFromLeft:source.readFromLeft];
	}
	[self dismissExploration];
	[self cancelRemoteInput];
	[imageView cancelPointerInteraction];
	[imageView cancelPageEntry];
	[self cancelWheelMove];
	[[imageView accessoryView] resetTransientAccessories];
	// Saving the departing book can evict the destination from a short recent list.
	NSString *field = candidate.isBookShelf ? @"shelfItem" : candidate.isImageFolderBook ? @"imageFolderPage" : @"page";
	NSDictionary *priorRecord = siblingCover ? [self positionRecordForPath:loadInfo[@"path"] field:field loader:candidate] : nil;
	int priorPage = [priorRecord[@"page"] intValue];
	if (imageLoader) {
		[self saveCurrentBookSelectingPath:selection];
		[parentShelf release];
		parentShelf = enteringChild ? [[recentShelf snapshotForLoader:imageLoader selection:selection
			folders:folderPreviews] retain] : nil;
		[self discardReaderLoader];
	}
	preservedCoverPage = 0;
	[archiveNavigationStack setArray:[loadInfo objectForKey:@"parents"]];
	if (searchRoute || loadInfo[@"searchRoute"]) [self invalidateSiblingMenu];
	[searchRoute release];
	searchRoute = [loadInfo[@"searchRoute"] retain];
	self.temporarySelection = loadInfo[@"searchSelection"];
	self.temporaryGridSelection = nil;
	[self setCurrentBookPath:[loadInfo objectForKey:@"path"]];

	[photoOrigin release]; photoOrigin = [loadInfo[@"photoOrigin"] retain];
	photoOriginAnchor = 0;
	[progressBeforeEmpty release]; progressBeforeEmpty = nil;
	imageLoader = [candidate retain];
	COOpenIntent *intent = loadInfo[@"intent"];
	[documentBrowser release];
	documentBrowser = [intent browsesDocument:candidate] ? [intent retain] : nil;
	[self clearDisplayedPages];
	[currentBookSetting removeAllObjects];
	[self commitSettingsForPresentation:incoming];
	NSDictionary *settings = incoming.settings;
	if (openRecentLimit > 0 && currentBookReference && !searchRoute) {
		int index;
		NSDictionary *recent = [self searchFromRecentItems:currentBookPath index:&index];
		NSDictionary *entry = recent;
		if (!entry && alwaysRememberLastPage) entry = [self searchFromLastPages:currentBookPath index:NULL];
		if (!entry) entry = currentBookReference;
		if (priorRecord && !recent) entry = priorRecord;
		else if (!candidate.isBookShelf && !candidate.isImageFolderBook && priorPage > 0 && !recent[@"page"]) {
			NSMutableDictionary *restored = [NSMutableDictionary dictionaryWithDictionary:currentBookReference];
			restored[@"page"] = @(priorPage);
			restored[@"pageItem"] = priorRecord[@"pageItem"];
			if (priorRecord[COPagesListFoldersKey]) restored[COPagesListFoldersKey] = priorRecord[COPagesListFoldersKey];
			entry = restored;
		}
		[self.bookRecords recordRecent:entry replacingIndex:recent ? @(index) : nil limit:-1];
	} else if (openRecentLimit <= 0) {
		[self.bookRecords limitRecentsToCount:0];
	}
	if (!searchRoute) {
		[self setOpenRecentMenu];
		[defaults synchronize];
	}

	[self adoptReaderPaths];
	
	preShuffleSortMode = incoming.unshuffledSortMode;
	sortMode = incoming.folderShuffled || incoming.orderedBookPages || jump.destination.shuffled ? 1 : preShuffleSortMode;
	sortDescending = incoming.descending;
	readMode = incoming.readMode;
	[self renewReadingSequence];
	if (incoming.cover.image) {
		recentShelf = [COShelfCache new];
		recentShelf.visibleColumns = self.shelfColumns;
		[recentShelf rememberImage:incoming.cover.image source:incoming.cover raster:nil forItem:completeMutableArray[page]];
	} else if (child && loadInfo[@"validatedShelf"]) {
		recentShelf = [COShelfCache new];
		recentShelf.visibleColumns = self.shelfColumns;
		if (imageLoader.listedFolders.count) folderPreviews = [COFolderPreviewCache new];
		[loadInfo[@"validatedShelf"] restoreToCache:recentShelf folders:folderPreviews];
	}
	preservedCoverPage = !priorRecord ? 0 : MAX(0, readingSequence.listing ? [self savedShelfIndexFromRecord:priorRecord]
		: imageLoader.isImageFolderBook ? [self indexForShelfItem:COImageFolderPage(priorRecord) loader:imageLoader]
		: priorRecord[@"pageItem"] ? [self indexForShelfItem:priorRecord[@"pageItem"] loader:imageLoader]
		: [self savedPage:priorPage from:priorRecord]);
	if (loadInfo[@"pageRecord"]) page = [self savedPage:page from:loadInfo[@"pageRecord"]];
	if (!jump) {
		[self revalidateLocation:readingSession.remembered];
		[self revalidateLocation:readingSession.returnLocation];
	}

	if (child) page = (int)[completeMutableArray indexOfObject:child];
	if (selectedImage) page = (int)[completeMutableArray indexOfObject:selectedImage];
	nowPage = !last && page >= 0 && page < [self pageCount] ? page : 0;
	if (searchRoute && !_temporarySelection) {
		int index = preservedCoverPage ?: (last ? imageLoader.realItemCount - 1 : nowPage);
		NSDictionary *progress = imageLoader.realItemCount ? [self currentProgressSelectingIndex:index] : nil;
		[self recordSearchProgress:progress];
	}
	if (searchRoute) [self setOpenRecentMenu];
	[self updateReadingMenus];
	BOOL earlier = ![settings[COPagesListFoldersKey] boolValue];
	[self installPagePairings:imageLoader.usesImagePages ? settings[@"imagePairings"] :
		earlier ? [self marksCountingFolders:settings[@"marks"] loader:imageLoader] : settings[@"marks"]];
	[bookmarkUndoManager removeAllActions];
	// The pending presentation owns pixels and its target, never a bookmark edit.
	NSString *key = nil;
	NSDictionary *latest = [self bookSettingsAtPath:currentBookPath key:&key loader:imageLoader];
	readingSession.bookShuffle = nil;
	savedPageOrderDescending = COResolveReadingSettings(defaults, latest, imageLoader).descending;
	[self adoptBookmarksFromRecord:[self publishNumberingForLoader:imageLoader key:key record:latest]];
	[self beginBookShuffleFromPages:incoming.orderedBookPages pairings:incoming.shuffledPairings];

	[imageView setPageString:nil];
	if (readingQuery.length) [self updateReadingFilterUI];
	else [window setTitle:currentBookName];
	
	[self clearComposedImage];

	if (bookmarks && !bookmarks.source) [window makeKeyAndOrderFront:self];
	[self setBookmarkMenu];
	
	[thumController setImageLoader:imageLoader];
	[thumController setmaxCacheCount:(int)[defaults integerForKey:@"ThumbnailCache"]];
	
	
	[progressIndicator stopAnimation:self];
	//[imageView displayRect:rect];
	[self viewSet];
	if (projection) {
		int selected = [self projectFilter:projection onGrid:nil anchor:last ? self.pageCount - 1 : nowPage display:!jump];
		if (jump) [self displayPreparedPages:incoming.pages ?: @[] atIndex:selected switchback:jump last:NO];
		incoming = nil;
		[self setBookmarkMenu];
	} else if (jump || incoming.pages.count) {
		int start = last ? self.pageCount - (int)incoming.pages.count : incoming.anchor;
		[self displayPreparedPages:incoming.pages ?: @[] atIndex:start switchback:jump last:last];
	} else if (last) {
		// The destination book's reading mode and pairing overrides are now available.
		[self goToLast];
	} else {
		[self lookahead];
		[self imageDisplayAllowingSpread:![loadInfo[@"singleImage"] boolValue]];
	}
	[self setSameFolderMenu];
	BOOL scrollToEnd = move ? move.scrollToEnd : [loadInfo[@"scrollToEnd"] boolValue];
	if (readerLoad && !readerLoad.prefetch) {
		readerLoad.scrollToEnd = scrollToEnd;
		readerLoad.showOriginal = fullImagePanel.isVisible;
		readerLoad.originalAtEnd = last;
	} else if (scrollToEnd) [imageView scrollToLast];
	if ((!readerLoad || readerLoad.prefetch) && [fullImagePanel isVisible]) {
		[self displayOriginalPageAtIndex:last ? [self co_secondImagePageIndex] : [self co_firstImagePageIndex]];
	}
	
	if (imageLoader.searchResults.inaccessiblePath)
		[self setInfoString:[NSString stringWithFormat:NSLocalizedString(@"Access denied to “%@”.", @""), imageLoader.searchResults.inaccessiblePath]];
	if (bookmarks) [self setInfoString:loadInfo[@"bookmark"][@"name"]];
	if (loadInfo[@"reload"] && self.activeGrid)
		[self showSearch:searchRoute selecting:loadInfo[@"reloadGridChild"] asGrid:YES];
	else if (loadInfo[@"imageGrid"] && requestedView != COViewReader)
		[self publishExploration:loadInfo[@"imageGrid"] prepared:loadInfo[@"gridPresentation"]];
	else if (requestedView == COViewThumbnails ||
		(requestedView == COViewAsRequested && [intent showsGridForLoader:imageLoader]))
		[self presentThumbnailsWithPreparedPages:incoming];
	else if (self.activeGrid)
		[thumController.thumbnailWindow performClose:thumController];
	[self refreshShortcutGuide];
	[self co_updateSecondaryDisplayCoverWindows];
}
- (NSString *)requestPasswordForBook:(NSString *)name
{
	[passPanel setTitle:name];
	NSInteger result = [NSApp runModalForWindow:passPanel];
	[passPanel orderOut:self];
	[passPanel setTitle:NSLocalizedString(@"Password", @"")];
	return result == DIALOG_OK ? passTextField.stringValue : nil;
}

- (void)askInArchivePassword:(COImageLoader *)loader
{
	NSNumber *sequence = [[[NSThread currentThread] threadDictionary] objectForKey:@"COOpenPageLoadSequence"];
	void (^prompt)(void) = ^{
		while ([self isCurrentOpenPageLoadSequence:sequence] && !siblingMove.passwordDeclined) {
			NSString *password = [self requestPasswordForBook:loader.displayPath.lastPathComponent];
			if (![self isCurrentOpenPageLoadSequence:sequence]) break;
			if (!password) { siblingMove.passwordDeclined = YES; break; }
			if ([loader checkAndSetPassword:password]) break;
		}
	};
	if ([NSThread isMainThread]) prompt();
	else dispatch_sync(dispatch_get_main_queue(), prompt);
}
- (IBAction)sheetOk:(id)sender{[NSApp stopModalWithCode:DIALOG_OK];}
- (IBAction)sheetCancel:(id)sender{[NSApp stopModalWithCode:DIALOG_CANCEL];}


#pragma mark dock
- (NSMenu *)applicationDockMenu:(NSApplication *)sender
{
	NSMenu *menu=[[[NSMenu alloc] init] autorelease];
	
	if (!currentBookPath) {
		NSMenuItem *menuItem;
		menuItem=[[NSMenuItem alloc] init];
		[menuItem setTitle:NSLocalizedString(@"Open Previous Item", @"")];
		[menuItem setAction:@selector(openTheLastPage:)];
		[menu addItem:menuItem];
		[menuItem release];
	}
	return menu;
}


#pragma mark -
#pragma mark load
- (NSString*)pathAtIndex:(int)index
{
	return [completeMutableArray objectAtIndex:index];
}

- (BOOL)isOpenableArchiveItemPath:(NSString*)path
{
	if (path == nil) return NO;
	if (currentBookPath != nil && COPathsEqualForHistoryLookup(path, currentBookPath)) return NO;
	BOOL isDirectory = NO;
	if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDirectory]) return NO;
	if (imageLoader.searchResults) return [imageLoader.searchResults isVolume:path] &&
		[imageLoader.searchResults containsOriginalAtPath:path];
	if (isDirectory) return imageLoader.mode == COImageLoaderModeDirectory &&
		COPathsEqualForHistoryLookup(path.stringByDeletingLastPathComponent, currentBookPath);
	return [COImageLoader isBookPath:path];
}

- (void)publishFolderOrder:(id<COReadingContext>)source
{
	if (source.readingSequence.loader.readingFilter) return;
	COSearchResults *results = source.readingSequence.loader.searchResults;
	if (results) {
		COSearchRoute *previous = source == self ? searchRoute : exploration.searchRoute;
		COReadingSettings settings = {source.readMode, source.unshuffledSortMode, source.sortDescending};
		COSearchRoute *route = previous;
		if (settings.sortMode != previous.settings.sortMode ||
			settings.descending != previous.settings.descending || settings.readMode != previous.settings.readMode ||
			previous.shuffled != (source.sortMode == 1))
			route = [previous routeWithSettings:settings shuffled:source.sortMode == 1 sort:NO];
		if (searchRoute.results == results && route != searchRoute) {
			COSearchRoute *updated = [[route keepingLocationOf:searchRoute] retain];
			[searchRoute release];
			searchRoute = updated;
		}
		if (exploration.searchRoute.results == results) exploration.searchRoute = [route keepingLocationOf:exploration.searchRoute];
		return;
	}
	[readingSession setFolderShuffled:source.sortMode == 1 sequence:source.readingSequence reference:[self referenceForLoader:source.readingSequence.loader]];
}

- (void)renewReadingSequence
{
	if (!self.awaitingFolderItems) [self cancelPendingNavigation];
	if (!readingSession) readingSession = [COReadingSession new];
	[readingSession resetViewport];
	[readingAnchor release];
	readingAnchor = nil;
	[self endKeyRepeats];
	COImageLoader *outer = nil;
	for (NSDictionary *entry in archiveNavigationStack) {
		if (entry[@"owner"]) { outer = entry[@"owner"]; break; }
	}
	[thumController cancelBarPreview];
	[readingSequence release];
	readingSequence = [[COReadingSequence alloc] initWithLoader:imageLoader outerArchive:outer];
	// Only a published listing or an explicit re-sort can update the session.
	[self publishFolderOrder:self];
}

- (COReadingSequence *)readingSequence { return readingSequence; }

- (BOOL)targetsLastPage { return [readingAnchor belongsTo:readingSequence]; }

- (int)thumbnailAnchorPage
{
	return self.targetsLastPage ? readingAnchor.index + 1 : self.navigationPageIndex + 1;
}

// The reader remains alive underneath a folder grid. While the folder is
// loading there is no published target for item commands or undo.
- (id<COReadingContext>)displayContext
{
	if (exploration) return exploration;
	return self;
}

- (ThumbnailController *)activeGrid
{
	// The panel owns input before the first directory entry arrives, too.
	return exploration || thumController.browsing ? thumController : nil;
}

// The installed panel also advances its generation when it closes. A
// reader action captured before the panel opened must stay expired after it.
- (NSUInteger)inputGeneration { return thumController.gridGeneration; }

- (COBoundViewerActions *)boundActions
{
	return [[[COBoundViewerActions alloc] initWithController:self grid:self.activeGrid original:nil] autorelease];
}

- (id<COViewerActions>)displayActions { return self.boundActions; }

- (id<COReaderActions>)readerActions
{
	return self.activeGrid ? nil : self.boundActions;
}

- (BOOL)beginViewerInputStoppingSlideshow:(BOOL)stop
{
	if (self.activeGrid) return NO;
	useComposedImage = NO;
	return stop && [self stopSlideshow];
}

- (BOOL)dismissReaderEntry
{
	if ([pendingOpen dismissThumbnails]) return YES;
	if (!imageView.pageMover) return NO;
	[imageView cancelPageEntry];
	return YES;
}

- (void)keyAction:(NSEvent *)event
{
	ThumbnailController *grid = self.activeGrid;
	if (grid) [grid action:event];
	else [self readerKeyAction:event];
}

- (NSUInteger)generationForOriginalPanel:(FullImagePanel *)panel
{
	return panel && panel == fullImagePanel ? originalInputGeneration : NSNotFound;
}

- (id<COOriginalActions>)actionsForOriginalPanel:(FullImagePanel *)panel
{
	if ([self generationForOriginalPanel:panel] == NSNotFound || self.activeGrid) return nil;
	return [[[COBoundViewerActions alloc] initWithController:self grid:nil original:panel] autorelease];
}

- (void)originalPanelEndedInput:(FullImagePanel *)panel cancelMove:(BOOL)cancel
{
	if (panel != fullImagePanel) return;
	++originalInputGeneration;
	if (cancel) [self cancelNavigationFrom:COInputOriginal];
}

- (void)timeredRemoteButtonEvent:(NSString *)characters repeating:(BOOL)repeating
{
	ThumbnailController *grid = self.activeGrid;
	if (grid) [grid appleRemoteAction:characters repeating:repeating];
	else [self readerRemoteAction:characters repeating:repeating];
}

- (id<COGridActions>)actionsForGrid:(ThumbnailController *)grid
{
	return grid && grid == self.activeGrid ? self.boundActions : nil;
}

- (void)thumbnailControllerWillBrowse:(ThumbnailController *)grid
{
	if (grid == self.activeGrid) [self cancelPendingNavigation];
}

- (void)thumbnailControllerDidClose:(ThumbnailController *)grid
{
	if (grid != thumController) return;
	imageLoader.readingFilter.gridAnchor = -1;
	[filterEditor dismiss];
	self.temporaryGridSelection = nil;
	[self cancelRemoteInput];
	[self cancelNavigationFrom:COInputThumbnails];
	[grid setImageLoader:readingSequence.loader];
	[self endKeyRepeats];
	[self returnKeyToViewer];
}

- (BOOL)awaitingFolderItems { return exploration && !exploration.readingSequence; }

#pragma mark - Smart Filter

- (int)readerFilterAnchor
{
	return imageLoader.readingFilter ? (int)imageLoader.readingFilter.anchor : MAX(0, self.navigationPageIndex);
}

- (int)filterAnchor
{
	int index = self.activeGrid ? MAX(0, thumController.gridPage - 1) : MAX(0, self.navigationPageIndex);
	COReadingFilter *filter = self.displayContext.readingSequence.loader.readingFilter;
	if (!filter) return index;
	if (self.activeGrid && filter.gridAnchor >= 0 &&
		(!filter.displayCount || [filter nearestIndex:filter.gridAnchor] == index)) return (int)filter.gridAnchor;
	return self.activeGrid ? (int)[filter anchorForDisplayIndex:index] : (int)filter.anchor;
}

- (int)projectFilter:(COReadingFilter *)filter onGrid:(COGridExploration *)grid anchor:(int)anchor display:(BOOL)display
{
	COImageLoader *loader = grid ? grid.readingSequence.loader : imageLoader;
	COReadingFilter *previous = loader.readingFilter;
	if (!filter.query.length) filter = nil;
	int selected = filter ? MAX(0, (int)[filter nearestIndex:anchor]) : anchor;
	if (previous == filter && (grid || completeMutableArray == loader.pathArray)) return selected;
	filter.anchor = MAX(0, MIN(anchor, (int)filter.source.count - 1));
	if (!grid) {
		if (filter && !previous && !progressBeforeEmpty && readingSession.displayedRange.length)
			progressBeforeEmpty = [[self currentProgressSelectingIndex:NSNotFound] copy];
		if (!filter) {
			[progressBeforeEmpty release];
			progressBeforeEmpty = nil;
		}
		[self cancelInFlightLoad];
		[imageView cancelPointerInteraction];
		[self clearDisplayedPages];
		[self clearShelfCovers];
		[imageMutableArray removeAllObjects];
		[screenCacheArray removeAll];
		[cacheArray removeAll];
		[bookmarkUndoManager removeAllActions];
		preservedCoverPage = 0;
	}
	if (!previous) {
		loader.unfilteredBookmarks = grid ? grid.storedBookmarks : bookmarkArray;
		loader.unfilteredMarks = grid ? grid.pairings : marksArray;
	}
	[loader applyReadingFilter:filter];
	NSArray *bookmarks = loader.unfilteredBookmarks ?: @[];
	NSArray *marks = loader.unfilteredMarks ?: @[];
	if (filter) {
		bookmarks = [filter visibleBookmarks:bookmarks];
		marks = [filter visibleMarks:marks];
	}
	if (grid) {
		[grid renewFilteredSequence];
		grid.thumbnailAnchorPage = selected + 1;
		grid.storedBookmarks = bookmarks;
		grid.pairings = marks;
		[grid projectBookmarksFrom:self];
	} else {
		if (completeMutableArray != loader.pathArray) {
			[completeMutableArray release];
			completeMutableArray = [loader.pathArray retain];
		}
		[self renewReadingSequence];
		[bookmarkArray setArray:bookmarks];
		[marksArray setArray:marks];
		if (display) [self goTo:selected array:nil];
	}
	if (!filter) {
		loader.unfilteredBookmarks = nil;
		loader.unfilteredMarks = nil;
	}
	return selected;
}


- (NSString *)readingFilterQuery { return readingQuery; }
- (BOOL)smartQueryPending { return queryOperation != nil; }
- (BOOL)canFilterReading { return self.navigationSequence && !openPageLoadPending && !self.awaitingFolderItems; }

- (void)cancelSmartEvaluation
{
	[queryOperation cancel];
	[queryOperation release];
	queryOperation = nil;
}

- (void)resetSmartFilter
{
	[self cancelSmartEvaluation];
	[filterEditor dismiss];
	[readingQuery release]; readingQuery = nil;
	[smartQuery release]; smartQuery = nil;
	[photoOrigin release]; photoOrigin = nil;
	[progressBeforeEmpty release]; progressBeforeEmpty = nil;
}

- (void)updateReadingFilterUI
{
	if (currentBookName && [window isKindOfClass:NSWindow.class]) window.title = readingQuery.length ?
		[NSString stringWithFormat:@"%@   ·   %@", currentBookName, readingQuery] : currentBookName;
	[imageView.accessoryView setReadingFilter:readingQuery];
	[thumController updateReadingFilter:readingQuery editing:filterEditor.isVisible target:self];
}

static NSArray *COOriginalOrder(COImageLoader *loader)
{
	return loader.readingFilter.source ?: (loader.showsEmptyPlaceholder ? @[] : loader.pathArray);
}

// A search result can contain volumes. Reading those volumes is a separate
// operation: their entry names are evaluated again in their own order.
static NSDictionary *COMatchItems(COSmartQuery *query, NSArray *items, BOOL listing, NSString *book, NSOperation *owner)
{
	if (!query) return nil;
	NSMutableDictionary *matches = [NSMutableDictionary dictionaryWithCapacity:items.count];
	for (NSString *item in items) {
		if (owner.cancelled) return nil;
		matches[item] = listing ? @([query matchPath:item operation:owner]) : @([query matchesPage:item inBook:book]);
	}
	return [[matches copy] autorelease];
}

static COReadingFilter *COProjection(COImageLoader *loader, NSString *text, NSDictionary *matches)
{
	if (!text.length || loader.searchResults || !COOriginalOrder(loader).count) return nil;
	return [[[COReadingFilter alloc] initWithQuery:text source:COOriginalOrder(loader) matches:matches] autorelease];
}

- (void)showQueryStatus:(NSDictionary *)matches total:(NSUInteger)total
{
	NSUInteger direct = 0, paths = 0, unknown = 0;
	for (NSNumber *value in matches.allValues) {
		if (value.intValue == 1) ++direct;
		else if (value.intValue == 2) ++paths;
		else if (value.intValue < 0) ++unknown;
	}
	BOOL ja = [NSBundle.mainBundle.preferredLocalizations.firstObject isEqual:@"ja"];
	NSString *name = self.navigationSequence.root.lastPathComponent ?: @"";
	NSString *count = [NSString stringWithFormat:ja ? @"%lu件中%lu件" : @"%2$lu of %1$lu",
		(unsigned long)total, (unsigned long)(matches ? direct : total)];
	if (paths) count = [count stringByAppendingFormat:ja ? @"・経路%lu" : @" · %lu routes", (unsigned long)paths];
	if (unknown) count = [count stringByAppendingFormat:ja ? @"・未確認%lu" : @" · %lu unchecked", (unsigned long)unknown];
	[filterEditor updateStatus:[NSString stringWithFormat:@"%@　%@",name,count]];
	if (unknown && !filterEditor.isVisible) [self setInfoString:count];
}

- (void)commitSmartQuery:(NSString *)text
{
	[self cancelSmartEvaluation];
	text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	COSmartQuery *query = text.length ? [[[COSmartQuery alloc] initWithString:text] autorelease] : nil;
	COSearchRoute *route = self.navigationRoute;
	COGridExploration *grid = exploration;
	COImageLoader *reader = photoOrigin ?: imageLoader;
	COImageLoader *panel = grid.readingSequence.loader;
	COImageLoader *original = imageLoader;
	if (!reader) return;
	int anchor = photoOrigin ? photoOriginAnchor : self.readerFilterAnchor;
	int gridIndex = self.filterAnchor;
	BOOL shared = self.activeGrid && !grid;
	BOOL mayList = (!self.activeGrid || photoOrigin) && !route && reader.usesImagePages && !reader.readSubFolder;
	NSArray *pages = [[COOriginalOrder(reader) copy] autorelease];
	NSArray *cells = [[COOriginalOrder(panel) copy] autorelease];
	BOOL shelf = reader.listsFolderItems;
	BOOL gridShelf = panel.listsFolderItems;
	NSString *book = reader.usesDocumentPages ? reader.displayPath : nil;
	NSString *gridBook = panel.usesDocumentPages ? panel.displayPath : nil;
	NSBlockOperation *operation = [NSBlockOperation new];
	queryOperation = operation;
	__block NSOperation *owner = operation;
	__weak Controller *viewer = self;
	[operation addExecutionBlock:^{
		@autoreleasepool {
			__block NSUInteger visited = 0;
			__block CFAbsoluteTime nextReport = CFAbsoluteTimeGetCurrent() + 0.25;
			query.didInspectItem = ^{
				++visited;
				CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
				if (now < nextReport || owner.cancelled) return;
				nextReport = now + 0.25;
				NSUInteger total = visited;
				NSOperation *request = owner;
				[NSOperationQueue.mainQueue addOperationWithBlock:^{
					Controller *target = viewer;
					if (target && target->queryOperation == request)
						[target->filterEditor updateCheckedCount:total];
				}];
			};
			NSDictionary *volumes = COMatchItems(query, route.orderedItems, YES, nil, owner);
			NSDictionary *pageMatches = reader.searchResults ? volumes : COMatchItems(query, pages, shelf, book, owner);
			NSDictionary *gridMatches = panel.searchResults ? volumes :
				(gridShelf && shelf && [cells isEqualToArray:pages]) ? pageMatches :
				COMatchItems(query, cells, gridShelf, gridBook, owner);
			COImageLoader *replacement = nil;
			if (query && mayList && !owner.cancelled && ![pageMatches.allValues containsObject:@1]) {
				replacement = COAlternativeShelf(reader);
				if (replacement) pageMatches = COMatchItems(query, replacement.pathArray, YES, nil, owner);
			}
			query.didInspectItem = nil;
			if (owner.cancelled) return;
			NSOperation *completed = owner;
			[NSOperationQueue.mainQueue addOperationWithBlock:^{
				Controller *target = viewer;
				if (!target || target->queryOperation != completed) return;
				[target cancelSmartEvaluation];
				if (original != target->imageLoader || grid != target->exploration || route != target.navigationRoute) {
					if (target->filterEditor.isVisible) [target commitSmartQuery:text];
					return;
				}
				if (route) {
					COSearchFilter predicate = nil;
					if (query) predicate = ^BOOL(NSString *path) { return [volumes[path] integerValue] > 0; };
					if (![target applySearchFilter:predicate toRoute:route]) {
						[target->filterEditor finishChecking];
						return;
					}
				}
				[target->readingQuery release]; target->readingQuery = [text copy];
				[target->smartQuery release]; target->smartQuery = [query retain];
				// A saved search may keep the same folders while their matching pages change.
				if (route && target.navigationSequence.loader.listedFolders.count &&
					target.navigationSequence.loader.searchResults) {
					[target clearShelfCovers];
					if (target.activeGrid) [target->thumController refreshGridAtPage:target.filterAnchor + 1];
					else [target->imageView setNeedsDisplay:YES];
				}
				[target->parentPreview cancel];
				[target invalidateSiblingMenu];
				COImageLoader *next = replacement ?: reader;
				int selected = anchor;
				if (!reader.searchResults) {
					if (next != original) {
						if (!target->photoOrigin) {
							target->photoOrigin = [reader retain];
							target->photoOriginAnchor = anchor;
						}
						[target cancelInFlightLoad];
						[target->imageLoader release];
						target->imageLoader = [next retain];
						if (!grid) [target->thumController setImageLoader:next];
						if (!replacement) {
							[target->photoOrigin release]; target->photoOrigin = nil;
						}
					}
					int base = anchor;
					if (replacement && (NSUInteger)anchor < pages.count) {
						NSUInteger idx = [replacement.pathArray indexOfObject:pages[anchor]];
						base = idx == NSNotFound ? 0 : (int)idx;
					}
					COReadingFilter *projection = COProjection(next,text,pageMatches);
					selected = [target projectFilter:projection onGrid:nil anchor:base display:YES];
					if (shared) {
						projection.gridAnchor = gridIndex;
						selected = projection ? MAX(0,(int)[projection nearestIndex:gridIndex]) : gridIndex;
					}
				}
				if (panel && !panel.searchResults)
					selected = [target projectFilter:COProjection(panel,text,gridMatches) onGrid:grid anchor:gridIndex display:NO];
				COImageLoader *active = panel ?: next;
				if (target.activeGrid && !active.searchResults) {
					[target->thumController setImageLoader:active];
					[target->thumController refreshGridAtPage:selected + 1];
				}
				[target showQueryStatus:panel ? gridMatches : pageMatches total:active.searchResults ?
					route.orderedItems.count : COOriginalOrder(active).count];
				[target setBookmarkMenu];
				if (!target->filterEditor.isVisible) [target setSameFolderMenu:YES];
				[target updateReadingFilterUI];
				[target->filterEditor finishChecking];
			}];
		}
	}];
	static NSOperationQueue *queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		queue = [NSOperationQueue new];
		queue.maxConcurrentOperationCount = 2;
		queue.qualityOfService = NSQualityOfServiceUserInitiated;
	});
	// Superseded keystrokes never start a filesystem walk.
	if (filterEditor.isVisible && query) {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 180 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
			if (!operation.cancelled) [queue addOperation:operation];
		});
	} else [queue addOperation:operation];
}

- (BOOL)hasCustomCommandKey:(NSString *)key
{
	int layer = [ViewerActionResolver layerForKind:self.activeGrid ? InputTriggerKindThumbnail : InputTriggerKindKeyboard mode:fitScreenMode];
	NSArray *mode = layer == 1 ? keyArrayMode2 : layer == 2 ? keyArrayMode3 : nil;
	for (NSArray *bindings in @[mode ?: @[], keyArray ?: @[]])
		for (NSDictionary *binding in bindings)
			if ([binding[@"modifier"] intValue] == COKeyModifierCommand &&
				[[binding[@"key"] lowercaseString] isEqual:key]) return YES;
	return NO;
}

- (IBAction)showReadingFilter:(id)sender
{
	if (filterEditor.isVisible) { [filterEditor selectAll]; return; }
	if (!self.canFilterReading) return;
	[parentPreview cancel];
	[self stopSlideshow];
	[self endKeyRepeats];
	[self cancelWheelMove];
	if (!filterEditor) filterEditor = [COReadingFilterEditor new];
	NSString *initial = readingQuery ?: @"";
	__weak Controller *viewer = self;
	[filterEditor presentInWindow:self.activeGrid ? thumController.thumbnailWindow : window query:readingQuery ?: @""
		changed:^(NSString *query) {
			Controller *target = viewer;
			if (!target) return;
			[target->filterEditor beginChecking];
			[target commitSmartQuery:query];
		} finished:^(BOOL commit) {
			Controller *target = viewer;
			if (!target) return;
			BOOL changed = ![initial isEqualToString:target->readingQuery ?: @""];
			if (!commit) [target cancelSmartEvaluation];
			[target->filterEditor dismiss];
			if (changed && !commit) [target commitSmartQuery:initial];
			else if (changed || !target->siblingOrder) [target setSameFolderMenu:YES];
			[target updateReadingFilterUI];
		}];
	COImageLoader *loader = self.navigationSequence.loader;
	[filterEditor updateStatus:[NSString stringWithFormat:@"%@　%d",loader.filePath.lastPathComponent,loader.realItemCount]];
	[self updateReadingFilterUI];
}

- (IBAction)clearReadingFilter:(id)sender
{
	[filterEditor dismiss];
	[self commitSmartQuery:@""];
}


- (void)showThumbnail
{
	[self presentThumbnailsWithPreparedPages:nil];
}

- (void)presentThumbnailsWithPreparedPages:(COBookPresentation *)prepared
{
	if (!thumController || exploration) return;
	if (!readingSequence || pendingOpen.selectedImage) {
		[pendingOpen toggleThumbnails];
		return;
	}
	[self endKeyRepeats];
	[self cancelRemoteInput];
	[self cancelWheelMove];
	[imageView cancelPointerInteraction];
	[self cancelNavigationFrom:COInputReader];
	readerLoad.step = COReaderStay;
	if (self.isBookShelf) [imageView finishShelfMotion];
	// A temporary spread can cross a fixed grid boundary. Reopening the
	// grid follows its first image. A prepared volume jump keeps its target.
	int pageNumber = !prepared && secondImage && !thumController.bookmarksOnly ?
		self.navigationPageIndex + 1 : self.thumbnailAnchorPage;
	if (!imageLoader.usesImagePages) {
		self.temporaryGridSelection = _temporarySelection;
		[thumController showThumbnail:pageNumber prepared:prepared];
		return;
	}
	COReadingPosition *page = [self positionAtIndex:pageNumber - 1];
	if (imageLoader.searchResults) [self showSearch:searchRoute selecting:_temporarySelection.anchor ?: page.item asGrid:YES];
	else [self exploreFolder:page.item.stringByDeletingLastPathComponent ?: readingSequence.root selecting:page.item];
}

// Moving up and down inside the panel publishes only a new grid. It
// cannot replace the reader, its history, or its pending return position.
- (BOOL)exploreFolder:(NSString *)path selecting:(NSString *)child
{
	return [self explorePath:path selecting:child parents:@[] page:nil];
}

- (BOOL)explorePath:(NSString *)path selecting:(NSString *)child parents:(NSArray *)parents page:(NSNumber *)page
{
	return [self explorePath:path selecting:child parents:parents page:page move:nil];
}

- (BOOL)explorePath:(NSString *)path selecting:(NSString *)child parents:(NSArray *)parents page:(NSNumber *)page
			   move:(COSiblingMove *)move
{
	if (!path.length || !thumController) return NO;
	COSearchRoute *route = self.navigationRoute;
	if (self.navigationSequence.loader.searchResults || move.candidateAtTopLevel ||
		([route isVolumeRoot:self.navigationSequence.loader] && [route.results isVolume:path] &&
		(move || !CODirectChild(route.volume, path)))) route = [route routeForVolume:path];
	if (self.navigationRoute && (!route || route.volumeHasChanged)) return NO;
	if (exploration && !imageLoader.usesImagePages && COPathsEqualForHistoryLookup(path, readingSequence.root)) {
		NSUInteger index = child ? COIndexOfPath(readingSequence.items, child) : page ? page.unsignedIntegerValue : self.thumbnailAnchorPage - 1;
		if (index < readingSequence.items.count) {
			[self cancelPendingNavigation];
			[self dismissExploration];
			[thumController displayExplorationAtPage:(int)index + 1 prepared:nil];
			return YES;
		}
	}
	if (!child && imageLoader.usesImagePages) {
		NSString *anchor = [self positionAtIndex:self.thumbnailAnchorPage - 1].item;
		if (COPathsEqualForHistoryLookup(path, anchor.stringByDeletingLastPathComponent)) child = anchor;
	}
	if (!self.activeGrid || (imageLoader.usesImagePages && !exploration)) {
		exploration = [COGridExploration new];
		exploration.root = path;
		exploration.searchRoute = route;
		// A chapter may have siblings even when its volume has none.
		if (!COPathsEqualForHistoryLookup(path, readingSequence.root)) [self invalidateSiblingMenu];
		[thumController prepareFolderGrid];
	}
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"path":path, @"defaultRecursive":@(readSubFolder),
		@"intent":[COOpenIntent open:COOpenExplore content:COFolderItems recursive:self.readsSubfolders grid:YES]
	}];
	request[@"original"] = [[[COOriginalFile alloc] initWithPath:path] autorelease];
	request[@"gridChild"] = child;
	request[@"searchRoute"] = route;
	request[@"parents"] = parents;
	request[@"page"] = page;
	request[@"move"] = move;
	BOOL same = COPathsEqualForHistoryLookup(path, readingSequence.root);
	NSDictionary *reference = same ? currentBookReference : nil;
	request[@"identity"] = reference[@"fileIdentity"];
	request[@"folderState"] = [readingSession stateForFolder:path reference:reference];
	[self startOpeningBookWithRequest:request];
	return YES;
}

// Resolve aliases, file dates and bookmark identities on the disk queue.
// This listing must still belong to the directory being read.
- (void)prepareExploration:(NSMutableDictionary *)info
{
	COImageLoader *loader = info[@"loader"];
	NSDictionary *identity = info[@"identity"];
	if ((loader.loadState != COImageLoadReady && loader.loadState != COImageLoadEmpty) ||
		(identity && ![identity isEqual:COBookFileIdentity(loader.filePath)])) return;
	NSString *key = nil;
	NSDictionary *settings = [self bookSettingsAtPath:loader.filePath key:&key loader:loader
		recursive:[info[@"defaultRecursive"] boolValue] identity:identity];
	COBookPresentation *presentation = [[[COBookPresentation alloc] initWithLoader:loader settings:settings
		defaults:defaults folderState:info[@"folderState"]] autorelease];
	NSUInteger index = info[@"gridChild"] ? COIndexOfPath(loader.pathArray, info[@"gridChild"]) : [info[@"page"] unsignedIntegerValue];
	if (index >= loader.itemCount) return;
	presentation.anchor = (int)index;
	info[@"presentation"] = presentation;
	info[@"folderReference"] = [self bookReferenceForPath:loader.filePath];
	info[@"folderKey"] = key;
	info[@"bookmarks"] = [self bookmarksForLoader:loader settings:settings];
}

- (BOOL)applySettingsFromRecord:(NSDictionary *)record toGrid:(COGridExploration *)grid
{
	COImageLoader *loader = grid.readingSequence.loader;
	COFolderViewState *state = [readingSession stateForFolder:grid.root reference:grid.reference];
	COGridSettingsChange change = [grid applySettings:COResolveViewSettings(defaults, record, loader, state)];
	if (change == COGridOrderChanged && grid.readingSequence.listing)
		grid.storedBookmarks = [self mappedShelfBookmarks:grid.storedBookmarks loader:loader];
	return change != COGridSettingsUnchanged;
}

- (BOOL)synchronizeImageListing
{
	COReadingSettings settings = {readMode, self.unshuffledSortMode, sortDescending};
	BOOL changed = exploration.readMode != readMode || exploration.sortMode != sortMode ||
		exploration.sortDescending != sortDescending;
	BOOL reordered = [exploration followImages:readingSequence settings:settings shuffled:sortMode == 1
									keepAnchor:exploration.hasExplicitAnchor];
	exploration.hasExplicitAnchor = YES;
	if (reordered)
		exploration.storedBookmarks = [self mappedShelfBookmarks:exploration.storedBookmarks loader:exploration.readingSequence.loader];
	return reordered || (exploration.followsReader && changed);
}

- (void)finishExploration:(NSDictionary *)info
{
	COImageLoader *loader = info[@"loader"];
	COBookPresentation *presentation = info[@"presentation"];
	// Moving along a level passes over what cannot be opened.
	if (info[@"move"] && loader.loadState != COImageLoadReady) presentation = nil;
	if (presentation && !info[@"gridChild"] && !info[@"page"]) {
		presentation.anchor = [self resumeIndexForLoader:loader historyPath:nil progress:nil];
		if (![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
	}
	COOriginalFile *original = info[@"original"];
	BOOL changed = [info[@"searchRoute"] volumeHasChanged] || (original && !original.isUnchanged) ||
		(loader.documentVersion && ![loader.documentVersion isEqual:COFileVersion(loader.filePath)]);
	[self endPendingNavigation];
	[progressIndicator stopAnimation:self];
	if (!presentation || changed) {
		if ([self openSiblingAfterRejected:info]) return;
		if (info[@"move"]) return;
		if (self.awaitingFolderItems) [thumController.thumbnailWindow performClose:thumController];
		NSError *error = loader.loadError ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:nil];
		[self reportOpeningFailure:error atPath:info[@"path"]];
		return;
	}
	NSString *key = info[@"folderKey"];
	NSDictionary *latest = key ? [defaults dictionaryForKey:@"BookSettings"][key] : nil;
	latest = [self publishNumberingForLoader:loader key:key record:latest];
	COGridExploration *grid = [self explorationForListing:info record:latest];
	// Preferences may have changed while the directory was being read.
	[self applySettingsFromRecord:latest toGrid:grid];
	[self publishExploration:grid prepared:nil];
}

- (COGridExploration *)explorationForListing:(NSDictionary *)info record:(NSDictionary *)latest
{
	COBookPresentation *presentation = info[@"presentation"];
	COImageLoader *loader = info[@"loader"];
	NSArray *marks = info[@"bookmarks"];
	if (latest != presentation.settings && ![latest isEqual:presentation.settings])
		marks = [self bookmarksForLoader:loader settings:latest];
	COGridExploration *grid = [[[COGridExploration alloc] init] autorelease];
	grid.root = loader.filePath;
	grid.smartMatches = info[@"smartMatches"];
	grid.reference = info[@"folderReference"];
	grid.parents = info[@"parents"];
	grid.searchRoute = info[@"searchRoute"];
	NSMutableArray *pairings = [NSMutableArray arrayWithArray:latest[@"marks"] ?: @[]];
	[Controller removeSupersededPagePairingsFrom:pairings];
	grid.pairings = pairings;
	grid.hasExplicitAnchor = info[@"gridChild"] != nil || info[@"page"] != nil || presentation.anchor > 0;
	[grid publishLoader:loader presentation:presentation bookmarks:marks];
	return grid;
}

- (void)publishExploration:(COGridExploration *)grid prepared:(COBookPresentation *)prepared
{
	self.temporaryGridSelection = nil;
	BOOL changedFolder = !COPathsEqualForHistoryLookup(self.navigationSequence.root, grid.root);
	[exploration release];
	exploration = [grid retain];
	if (!prepared) [self synchronizeImageListing];
	COImageLoader *listed = grid.readingSequence.loader;
	if (smartQuery && !listed.searchResults && !listed.readingFilter) {
		NSDictionary *matches = grid.smartMatches ?: COMatchItems(smartQuery, COOriginalOrder(listed), NO,
			listed.usesDocumentPages ? listed.displayPath : nil, nil);
		[self projectFilter:COProjection(listed,readingQuery,matches) onGrid:grid anchor:grid.thumbnailAnchorPage - 1 display:NO];
		prepared = nil;
	}
	if (readingQuery.length) [self updateReadingFilterUI];
	if (changedFolder) [self setSameFolderMenu];
	[self publishFolderOrder:exploration];
	[self updateReadingMenus];
	[self setBookmarkMenu];
	[thumController displayExplorationAtPage:exploration.thumbnailAnchorPage prepared:prepared];
}

- (void)dismissExploration
{
	if (!exploration) return;
	BOOL restore = !COPathsEqualForHistoryLookup(exploration.root, readingSequence.root);
	[exploration release];
	exploration = nil;
	if (restore) [self setSameFolderMenu];
	[self updateReadingMenus];
	[self setBookmarkMenu];
}

- (void)recordReadingChanges:(NSDictionary *)settings context:(id<COReadingContext>)source
{
	[readingSession updateFolderSettings:settings saved:rememberBookSettings sequence:source.readingSequence
		reference:[self referenceForLoader:source.readingSequence.loader]];
	if (!rememberBookSettings) return;
	if (settings[@"marks"] && source.readingSequence.loader.usesDocumentPages &&
		source.sortDescending != (source == self ? savedPageOrderDescending : exploration.savedPageOrderDescending)) {
		NSMutableDictionary *saved = [NSMutableDictionary dictionaryWithDictionary:settings];
		saved[@"marks"] = COReversedPairings(settings[@"marks"], source.readingSequence.items.count);
		settings = saved;
	}
	if (source == self && !(imageLoader.usesDocumentPages && settings[@"sortDescending"]))
		[currentBookSetting addEntriesFromDictionary:settings];
	else
		[self saveOverrides:settings reset:NO context:source];
}

- (NSString *)shelfSettingsKeyForPath:(NSString *)path identity:(NSDictionary *)identity
{
	NSDictionary *books = [defaults dictionaryForKey:@"BookSettings"];
	for (int pass = 0; pass < 2; pass++) {
		for (NSString *name in books) {
			NSDictionary *book = books[name];
			if (!book[@"shelfReadSubFolder"] || [book[@"imageFolderBook"] boolValue] || [book[@"photoSequence"] boolValue]) continue;
			if (COPathsEqualForHistoryLookup(book[@"temppath"], path) != (pass == 0)) continue;
			if ([self bookEntry:book matchesPath:path identity:identity]) return name;
		}
	}
	return nil;
}

- (NSString *)currentImageFolderReference:(NSDictionary **)reference
{
	if (exploration.followsReader) {
		if (reference) *reference = exploration.reference;
		return exploration.root;
	}
	if (!imageLoader.usesImagePages || imageLoader.searchResults) return nil;
	NSString *item = [self positionAtIndex:self.navigationPageIndex].item;
	NSString *folder = item.stringByDeletingLastPathComponent ?: currentBookPath;
	if (!folder.length) return nil;
	if (reference)
		*reference = COPathsEqualForHistoryLookup(folder, currentBookPath) ? currentBookReference : [self bookReferenceForPath:folder];
	return folder;
}

- (void)resetFolderListingSettings
{
	NSDictionary *reference = nil;
	NSString *folder = [self currentImageFolderReference:&reference];
	if (!folder.length) return;
	[readingSession updateFolderAtPath:folder reference:reference changes:nil saved:YES];
	[readingSession setFolderAtPath:folder reference:reference shuffledNames:nil];
	if (exploration.followsReader) {
		[self saveOverrides:nil reset:YES context:exploration];
		return;
	}
	if (!reference) return;
	NSString *key = [self shelfSettingsKeyForPath:folder identity:reference[@"fileIdentity"]];
	if (!key) return;
	NSMutableDictionary *shelfReference = [NSMutableDictionary dictionaryWithDictionary:reference];
	shelfReference[@"shelfReadSubFolder"] = @NO;
	[self.bookRecords saveOverrides:nil reset:YES forKey:key reference:shelfReference reversingPages:0];
}

- (void)changeReaderMode:(int)mode
{
	int previous = readMode;
	[self applyReaderMode:mode];
	if (readingSequence.listing || readMode != previous) {
		NSDictionary *changes = imageLoader.isPhotoSequence ?
			@{@"readMode":@(readMode), @"explicitImageMode":@YES} : @{@"readMode":@(readMode)};
		[self recordReadingChanges:changes context:self];
	}
	if (exploration.followsReader) exploration.readMode = readMode;
	if (imageLoader.searchResults) [self publishFolderOrder:self];
	[thumController refreshReadingSettings];
}

- (void)applyReaderMode:(int)mode
{
	if (imageLoader && !imageLoader.supportsSpreads && !self.isBookShelf) mode |= 2;
	if (readMode == mode) {
		return;
	}
	[self cancelSwitchback];
	if (self.isBookShelf) {
		// The shelf has a direction, but no single/spread switch of its own.
		[imageView finishShelfMotion];
		readMode = (readMode & 2) | (mode & 1);
		[imageView setNeedsDisplay:YES];
		return;
	}
	readMode = mode;
	[self clearComposedImage];
	if (readerLoad && !readerLoad.prefetch) {
		[self viewSet];
		[self goTo:readerLoad.index array:nil];
		return;
	}

	if (secondImage){
		nowPage -= 2;
		[imageMutableArray insertObject:secondImage atIndex:0];
		[imageMutableArray insertObject:firstImage atIndex:0];
	} else if ([imageView image]) {
		nowPage--;
		[imageMutableArray insertObject:firstImage atIndex:0];
	} else {
		return;
	}

	[self viewSet];
	[self imageDisplay];


	COReadingKind kind = COReadingKindForLoader(imageLoader);
	[self setInfoString:COReadingModes(kind)[kind == COReadingBook ? readMode : readMode & 1]];
}

- (void)refreshSortedGrid
{
	if (_temporaryGridSelection && self.activeGrid && self.navigationSequence.loader.searchResults) {
		[self showSearch:self.navigationRoute selecting:_temporaryGridSelection.anchor asGrid:YES];
	} else [thumController refreshReadingSettings];
}

- (void)applyReaderSort:(int)mode descending:(BOOL)descending page:(int)p
{
	[self cancelSwitchback];
	// The reader and the grid can be looking at two different entries.
	COReadingPosition *selection = (readingSequence.listing || imageLoader.searchResults || self.activeGrid) && p >= 0 ?
		[self positionAtIndex:self.navigationPageIndex] : nil;
	COReadingPosition *partner = selection && secondImage && sortMode == mode && sortDescending != descending &&
		!readingSession.targetRange.length ?
		[self positionAtIndex:selection.index + 1] : nil;
	[self cancelInFlightLoad];
	[imageView cancelPointerInteraction];
	if (mode == 1 && sortMode != 1) preShuffleSortMode = sortMode;
	BOOL orderChanged = mode == 1 || sortMode != mode || sortDescending != descending;
	// A date sort can produce a new order even when the same menu item was chosen.
	BOOL reverse = imageLoader.usesDocumentPages && sortDescending != descending;
	sortMode = mode;
	sortDescending = descending;
	int order = imageLoader.canSortByDate || mode == 1 ? mode : 0;
	if (imageLoader.searchResults) {
		COReadingSettings settings = {readMode, self.unshuffledSortMode, descending};
		COSearchRoute *route = [[searchRoute routeWithSettings:settings shuffled:order == 1 sort:YES] retain];
		// A volume can change slots while every visible photo stays in place.
		orderChanged = orderChanged || ![route.orderedItems isEqualToArray:searchRoute.orderedItems];
		NSArray *paths = route.items;
		if (imageLoader.isPhotoSequence) {
			COImageLoader *images = [[[COImageLoader alloc] initWithImagesInListing:route.listing recursive:NO] autorelease];
			paths = images.pathArray;
		}
		[imageLoader replaceOrder:paths];
		[searchRoute release];
		searchRoute = route;
	} else [imageLoader sortBy:order descending:descending];
	NSString *title = imageLoader.canSortByDate ? NSLocalizedString(@"Name", @"") : NSLocalizedString(@"Page Order", @"");
	if (order == 2 || order == 3) {
		title = mode == 2 ? NSLocalizedString(@"Creation Date", @"") : NSLocalizedString(@"Modification Date", @"");
	}
	NSString *direction = sortDescending ? NSLocalizedString(@"Descending", @"") : NSLocalizedString(@"Ascending", @"");
	[self setInfoString:mode == 1 ? NSLocalizedString(@"Shuffle", @"") :
		[NSString stringWithFormat:NSLocalizedString(@"%@ (%@)", @""), title, direction]];
	if (orderChanged || ![readingSequence.items isEqualToArray:completeMutableArray]) {
		BOOL bookShuffleChanged = readingSession.bookShuffle || (mode == 1 && imageLoader.supportsSpreads);
		NSArray *orderedPages = nil;
		if (bookShuffleChanged) {
			orderedPages = [[(readingSession.bookShuffle.orderedPages ?: readingSequence.items) retain] autorelease];
			[self endBookShuffle];
		}
		if (reverse) {
			[bookmarkArray setArray:COReversedBookmarks(bookmarkArray, readingSequence.items.count)];
			[marksArray setArray:COReversedPairings(marksArray, readingSequence.items.count)];
			orderedPages = orderedPages.reverseObjectEnumerator.allObjects;
		}
		// The old pixels no longer identify the same positions after a sort.
		// Drop them before exposing the new order to hit tests and file actions.
		if (!self.isBookShelf) [self clearDisplayedPages];
		[self renewReadingSequence];
		if (bookShuffleChanged && mode == 1) [self beginBookShuffleFromPages:orderedPages pairings:nil];
		if (bookShuffleChanged || reverse) [self setBookmarkMenu];
		preservedCoverPage = 0;
		if (imageLoader.mode == COImageLoaderModeDirectory || imageLoader.searchResults) [self remapShelfPositions];
		if (selection) {
			NSUInteger index = [completeMutableArray indexOfObject:selection.item];
			// Reversing a spread also reverses its two members. Start at the
			// earlier one if they still touch, keeping both images on screen.
			if (partner && index != NSNotFound && index && [completeMutableArray[index - 1] isEqual:partner.item] &&
				[readingSequence canStartSpreadAtIndex:(int)index - 1]) --index;
			if (index != NSNotFound) p = (int)index;
		}
		if (!self.isBookShelf && !imageLoader.searchResults) [self forgetSwitchbackPositionsInCurrentBook];
		[screenCacheArray removeAll];
	} else if (selection && imageLoader.searchResults) p = selection.index;
	if (_temporarySelection) {
		self.temporarySelection = [[[COSearchSelection alloc] initWithRoute:searchRoute
			anchor:_temporarySelection.anchor photos:_temporarySelection.wantsPhotos] autorelease];
		if (p >= 0 && _temporarySelection.item) p = (int)[completeMutableArray indexOfObject:_temporarySelection.item];
	}
	// Never persist shuffle (mode==1) to book settings — shuffle is always started explicitly
	if (p >= 0 && mode != 1) {
		NSDictionary *changes = @{@"sortMode":@(mode), @"sortDescending":@(sortDescending)};
		[self recordReadingChanges:changes context:self];
	}

	if (p >= 0) [self goTo:p array:nil];
	if (self.displayContext == self) [self refreshSortedGrid];
}

- (void)cycleDisplayedReadMode
{
	id<COReadingContext> source = self.displayContext;
	if (!source.readingSequence) return;
	// R reverses a folder grid without changing how many images open together.
	int mode = source.readingSequence.loader.supportsSpreads ?
		[ViewerReadMode nextWithCurrent:source.readMode] : !source.readFromLeft;
	if (exploration.followsReader) mode |= source.readMode & 2;
	[self changeDisplayedReadMode:mode];
}

- (void)changeDisplayedReadMode:(int)mode
{
	id<COReadingContext> source = self.displayContext;
	if (exploration.followsReader) {
		if (mode < 0 || mode > 3) return;
		BOOL directionChanged = (mode & 1) != source.readFromLeft;
		[self changeReaderMode:mode];
		if (directionChanged) [self recordReadingChanges:@{@"readMode":@(mode)} context:exploration];
		return;
	}
	if (!source.readingSequence || mode < 0 || mode >= (source.readingSequence.loader.supportsSpreads ? 4 : 2)) return;
	if (source == self) {
		[self changeReaderMode:mode];
		return;
	}
	exploration.readMode = source.readingSequence.listing ? (exploration.readMode & 2) | mode : mode;
	if (source.readingSequence.loader.searchResults) [self publishFolderOrder:source];
	[self recordReadingChanges:@{@"readMode":@(source.readMode)} context:source];
	[thumController refreshReadingSettings];
}

- (void)refreshExplorationOrder
{
	if (exploration.readingSequence.listing && !exploration.followsReader)
		exploration.storedBookmarks = [self mappedShelfBookmarks:exploration.storedBookmarks loader:exploration.readingSequence.loader];
	[self setBookmarkMenu];
	[self publishFolderOrder:exploration];
	if (exploration.followsReader && readingSequence.recursive) [self setSameFolderMenu];
	[self refreshSortedGrid];
}

- (COReadingPosition *)positionAtIndex:(int)index
{
	return [readingSequence positionAtIndex:index];
}

- (COReadingPosition *)displayedPositionAtIndex:(int)index
{
	if (self.isBookShelf) {
		int shown = [imageView visibleShelfIndexForSlot:index];
		return [[self positionAtIndex:shown] positionForImage:[imageView shelfImageAtIndex:shown]];
	}
	if (!firstImage) return nil;
	if (index < 0 || index > (secondImage ? 1 : 0)) return nil;
	return [[self positionAtIndex:self.co_firstImagePageIndex + index] positionForImage:index ? secondImage : firstImage];
}

- (NSString *)archivePathForDisplayedImageAtIndex:(int)index
{
	// This accessor describes the committed layout (including the moving destination).
	if (self.isBookShelf) return [self positionAtIndex:[self shelfIndexForSlot:index]].openPath;
	return [self displayedPositionAtIndex:index].openPath;
}

- (COReadingPosition *)selectedPosition
{
	// Return commits the destination selected by arrows, even while covers slide.
	if (self.isBookShelf) return [self positionAtIndex:self.co_firstImagePageIndex];
	COReadingPosition *hover = [self displayedPositionAtIndex:[imageView displayedImageIndexAtCurrentMouseLocation]];
	if (hover.openPath) return hover;
	COReadingPosition *first = [self displayedPositionAtIndex:0];
	return first.openPath ? first : [self displayedPositionAtIndex:1];
}

- (BOOL)openPosition:(COReadingPosition *)position restorePage:(int)page
{
	if (![position belongsTo:self.displayContext.readingSequence] || !position.openPath) return NO;
	BOOL single = NO;
	if (position.sequence.listing && !position.cover && self.activeGrid) {
		COThumbnailCell *cell = [self.activeGrid cellForPosition:position];
		position = [self.activeGrid readingPositionForCell:cell];
		if (!position) return NO;
		single = !cell.paired && self.activeGrid.usesSpreads && self.activeGrid.defaultSpreads;
	}
	COSearchRoute *route = self.navigationRoute;
	if (route.volumeHasChanged || position.displayedFileHasChanged) {
		if (route) [self setInfoString:NSLocalizedString(@"The original has changed. Reload the Smart Folder.", @"")];
		return NO;
	}
	if (position.sequence.loader.searchResults) {
		if (position.cover) {
			if (self.activeGrid) return [self explorePath:position.item selecting:nil parents:@[] page:nil];
			return [self openArchiveAtPath:position.item restorePage:page];
		}
		[self openSearch:route selecting:position.item photos:YES request:[NSMutableDictionary dictionaryWithDictionary:@{
			@"parents":@[], @"intent":[COOpenIntent open:COOpenNew content:COFolderPagesFromImage recursive:NO grid:NO]
		}]];
		return YES;
	}
	if (self.activeGrid && (position.cover || !position.sequence.listing)) {
		if (position.folder) return [self exploreFolder:position.item selecting:nil];
		COReadingSequence *source = position.sequence;
		NSMutableDictionary *parent = [NSMutableDictionary dictionaryWithDictionary:@{
			@"path":source.root, @"page":@(page), @"readSubFolder":@(source.recursive)
		}];
		if (source.loader.mode == COImageLoaderModeArchive) parent[@"owner"] = source.loader;
		NSArray *parents = source.listing ? @[] : (exploration.parents ?: archiveNavigationStack ?: @[]);
		return [self explorePath:position.openPath selecting:nil parents:[parents arrayByAddingObject:parent] page:nil];
	}
	if (position.sequence.listing && !position.cover) {
		// A file that already belongs to the current run stays in that run.
		NSUInteger index = imageLoader.usesImagePages ? COIndexOfPath(readingSequence.items, position.item) : NSNotFound;
		if (index != NSNotFound) {
			// Reuse the displayed pixels only when the chosen cell has the same extent.
			if (firstImage && index == self.co_firstImagePageIndex && !readingSession.targetRange.length &&
				(!self.activeGrid || (secondImage != nil) == (self.readsSpreads && !single)) &&
				![self displayedPositionAtIndex:0].displayedFileHasChanged &&
				![self displayedPositionAtIndex:1].displayedFileHasChanged) return YES;
			[self openImageAtIndex:(int)index alone:single];
			return YES;
		}
		id<COReadingContext> source = self.displayContext;
		COBookPresentation *listing = [[[COBookPresentation alloc] initWithExploration:source settings:nil
			orderedPages:source.sortMode == 1 ? position.sequence.items : nil atIndex:position.index] autorelease];
		NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
			@"parents": @[], @"selectedImage": position.item, @"fromShelf": listing, @"singleImage": @(single)
		}];
		request[@"searchRoute"] = route;
		[self startOpeningBookAtPath:position.sequence.root request:request];
		return YES;
	}
	return [self openArchiveAtPath:position.openPath restorePage:page];
}

// A single cell in a spread grid is a boundary for this jump only.
// It must not create a saved pairing or change the reading preference.
- (void)openImageAtIndex:(int)index alone:(BOOL)single
{
	if (!single) {
		[self goTo:index array:completeMutableArray];
		return;
	}
	[self cancelInFlightLoadAndClearBuffer];
	[self clearComposedImage];
	nowPage = index;
	[self imageDisplayAllowingSpread:NO];
}

// A folder cell addresses the live image run by file. A page in an
// explored document belongs to that document, including during shuffle.
- (void)changeThumbnailPairingAtPage:(int)page paired:(BOOL)pair
{
	if (!exploration || exploration.readingSequence.listing) {
		if (!self.readsSpreads) return;
		if (pair) [self switchBindWithPage:page];
		else [self switchSingleWithPage:page];
		return;
	}
	COReadingSequence *sequence = exploration.readingSequence;
	if (!COReadsSpreads(sequence.loader, exploration.readMode) || page < 1 || page > sequence.items.count) return;
	int first = pair ? [sequence pairingStartForIndex:page - 1] + 1 : page;
	if (!first) return;
	NSMutableArray *marks = [NSMutableArray arrayWithArray:exploration.pairings ?: @[]];
	[Controller appendPairingAtPage:first paired:pair toMarks:marks];
	exploration.pairings = marks;
	[self updateSourcePairingAtPage:first paired:pair loader:sequence.loader];
	if (!exploration.shuffle) [self recordReadingChanges:@{@"marks":sequence.loader.unfilteredMarks ?: exploration.pairings} context:exploration];
	[thumController didChangePairingInRange:NSMakeRange(first - 1, pair ? 2 : 1)];
}

- (BOOL)readThumbnail:(COReadingPosition *)position pairedWith:(COReadingPosition *)other
{
	COReadingSequence *sequence = self.displayContext.readingSequence;
	if (filterEditor.isVisible) return NO;
	if (![position belongsTo:sequence] || (other && ![other belongsTo:sequence]) ||
		position.displayedFileHasChanged || other.displayedFileHasChanged) return NO;
	[self cancelPendingNavigation];
	if (sequence.listing && !position.cover) return [self openPosition:position restorePage:position.index];
	if (!sequence.listing && other) {
		position = [self.activeGrid readingPositionForCell:[self.activeGrid cellForPosition:position]];
		if (!position) return NO;
	}
	BOOL single = !other && self.activeGrid.usesSpreads && self.activeGrid.defaultSpreads;
	if (sequence != readingSequence) {
		if (sequence.loader.searchResults) return [self showSearch:self.navigationRoute selecting:position.item asGrid:NO];
		if (sequence.listing) return [self showFolderContainingItem:position.item grid:NO];
		// The user confirmed a page in an explored document. Adopt the exact
		// order the grid already decoded, including its transient shuffle.
		NSString *path = sequence.root;
		NSDictionary *record = [self bookSettingsAtPath:path key:NULL loader:sequence.loader];
		int originalIndex = position.index;
		if (sequence.loader.readingFilter) {
			originalIndex = (int)[sequence.loader.readingFilter originalIndex:position.index];
			[self projectFilter:nil onGrid:exploration anchor:originalIndex display:NO];
		}
		COBookPresentation *presentation = [exploration presentationAtIndex:originalIndex settings:record];
		NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
			@"path":path, @"parents":exploration.parents ?: @[], @"loader":sequence.loader,
			@"presentation":presentation, @"singleImage":@(single),
			@"intent":[COOpenIntent open:COOpenRestore content:COFolderPages recursive:sequence.recursive grid:NO]
		}];
		request[@"searchRoute"] = exploration.searchRoute;
		[self startOpeningBookWithRequest:request];
		return YES;
	}
	if (imageLoader.readingFilter)
		imageLoader.readingFilter.anchor = [imageLoader.readingFilter originalIndex:position.index];
	[self openImageAtIndex:position.index alone:single];
	return YES;
}

- (COPositionKeyboard *)positionKeyboard
{
	if (!positionKeyboard) positionKeyboard = [COPositionKeyboard new];
	return positionKeyboard;
}

- (void)dealloc
{
	[self resetSmartFilter];
	[filterEditor release];
	[searchOperation cancel];
	[searchOperation release];
	[_temporarySelection release];
	[_temporaryGridSelection release];
	[searchRoute release];
	[pendingOpen release];
	[documentBrowser release];
	[exploration release];
	[readingSession release];
	[lastSameFolderMenuUpdate release];
	[siblingOrder release];
	[parentOrder release];
	[siblingMove release];
	[bookmarkMove release];
	[readingAnchor release];
	[positionKeyboard release];
	[shortcutGuide dismiss];
	[shortcutMigration release];
	[shortcutReferenceWindow release];
	[shortcutGuide release];
	[bookmarkUndoManager release];
	[bookRecords release];
	[bookmarkRevision release];
	[super dealloc];
}

- (void)positionKeyboardChanged:(NSNotification *)notification
{
	[self endKeyRepeats];
	[positionKeyboard release];
	positionKeyboard = nil;
	[self configureShortcutGuide];
	[thumController refreshPositionKeys];
	[imageView refreshShelfKeys];
	[imageView setNeedsDisplay:YES];
}

- (int)restorePageForCurrentDisplay
{
	return MAX(0, self.navigationPageIndex);
}

- (BOOL)openArchiveAtPath:(NSString*)path
{
	return [self openArchiveAtPath:path restorePage:[self restorePageForCurrentDisplay]];
}

- (BOOL)openArchiveAtPath:(NSString*)path restorePage:(int)restorePage
{
	if (![self isOpenableArchiveItemPath:path]) return NO;
	NSLog(@"cooViewer open displayed archive item: path=%@", path);
	if (!currentBookPath) return NO;
	if (imageLoader.searchResults) {
		COSearchRoute *route = [searchRoute routeForVolume:path];
		if (!route) return NO;
		[self startOpeningBookAtPath:path request:[NSMutableDictionary dictionaryWithDictionary:@{
			@"parents":@[], @"searchRoute":route
		}]];
		return YES;
	}
	NSMutableDictionary *parent = [NSMutableDictionary dictionaryWithDictionary:@{@"path": currentBookPath, @"page": @(restorePage), @"readSubFolder": @(readingSequence.recursive)}];
	// The outer loader owns the temporary files of nested archives.
	if (imageLoader.mode == COImageLoaderModeArchive) parent[@"owner"] = imageLoader;
	NSArray *parents = [(archiveNavigationStack ?: @[]) arrayByAddingObject:parent];
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": parents, @"requireContent": @YES
	}];
	request[@"searchRoute"] = searchRoute;
	[self startOpeningBookAtPath:path request:request];
	return YES;
}

- (NSDictionary *)enclosingArchive
{
	NSDictionary *entry = exploration ? exploration.parents.lastObject : archiveNavigationStack.lastObject;
	BOOL directory = NO;
	return entry && [NSFileManager.defaultManager fileExistsAtPath:entry[@"path"] isDirectory:&directory] && !directory ? entry : nil;
}

- (NSString *)selectedPhotoPath
{
	if (pendingOpen.selectedImage) return pendingOpen.selectedImage;
	if (!self.displayContext.readingSequence.loader.isPhotoSequence) return nil;
	return [self positionAtIndex:self.navigationPageIndex].item;
}

- (NSString *)searchParentSelection
{
	COImageLoader *loader = self.navigationSequence.loader;
	COSearchRoute *route = self.navigationRoute;
	if (![route returnsToSearch:loader]) return nil;
	return loader.searchResults ? _temporarySelection.anchor ?: [self positionAtIndex:self.navigationPageIndex].item : route.volume;
}

- (NSString *)parentChildPath
{
	if (self.navigationSequence.loader.searchResults) return nil;
	if (exploration) return exploration.root;
	NSString *photo = self.selectedPhotoPath;
	if (photo) return photo;
	NSString *path = [self pathForBookEntry:currentBookReference] ?: currentBookPath;
	NSString *parent = path.stringByDeletingLastPathComponent;
	BOOL directory = NO;
	if (archiveNavigationStack.lastObject[@"owner"] || !path.isAbsolutePath || !parent.length || [parent isEqualToString:@"/"] || [parent isEqualToString:path] ||
		![NSFileManager.defaultManager fileExistsAtPath:parent isDirectory:&directory] || !directory) return nil;
	return path;
}

- (NSString *)displayNameForBookAtPath:(NSString *)path
{
	COSearchRoute *route = self.navigationRoute;
	if (route.volume && COPathsEqualForHistoryLookup(route.volume, path)) return [route.results nameForPath:route.volume];
	return COBookDisplayName(path);
}

- (NSString *)parentBookName
{
	if (self.searchParentSelection) return COBookDisplayName(self.navigationRoute.results.path);
	if (self.navigationSequence.loader.searchResults) return nil;
	if (exploration) return [[self enclosingArchive][@"path"] lastPathComponent] ?:
		[self displayNameForBookAtPath:exploration.root.stringByDeletingLastPathComponent];
	NSString *photo = self.selectedPhotoPath;
	if (photo) return [self displayNameForBookAtPath:photo.stringByDeletingLastPathComponent];
	// A nested archive lives in a temporary directory owned by the enclosing book.
	NSDictionary *entry = archiveNavigationStack.lastObject;
	if (entry[@"owner"]) return [entry[@"path"] lastPathComponent];
	NSString *parent = currentBookPath.stringByDeletingLastPathComponent;
	return currentBookPath.isAbsolutePath && ![parent isEqualToString:@"/"] ? [self displayNameForBookAtPath:parent] : nil;
}

- (NSView *)parentPreviewHostForWindow:(NSWindow *)keyWindow
{
	if (!keyWindow || !imageLoader || filterEditor.isVisible || openPageLoadPending || self.isSlideshowRunning ||
		keyWindow.attachedSheet || [keyWindow.firstResponder isKindOfClass:NSTextView.class]) return nil;
	if (self.activeGrid) return keyWindow == thumController.thumbnailWindow ? keyWindow.contentView : nil;
	if (keyWindow != window || imageView.pageMover || imageView.isLoupeVisible || imageView.accessoryView.showsBarPreview) return nil;
	return imageView.accessoryView;
}

- (COFolderOrder *)folderOrderForPath:(NSString *)path
{
	return [[[COFolderOrder alloc] initWithPath:path defaults:defaults
		folderState:[readingSession stateForFolder:path reference:nil]] autorelease];
}

- (COParentListing *)parentListing
{
	NSString *selection = self.searchParentSelection;
	if (selection) return [[[COParentListing alloc] initWithChild:selection searchRoute:self.navigationRoute] autorelease];
	NSDictionary *archive = [self enclosingArchive];
	NSString *child = archive ? self.navigationSequence.root : [self parentChildPath];
	if (!child) return nil;
	NSString *path = archive[@"path"] ?: child.stringByDeletingLastPathComponent;
	COFolderOrder *order = COPathsEqualForHistoryLookup(path, parentOrder.path) ? parentOrder : [self folderOrderForPath:path];
	return [[[COParentListing alloc] initWithChild:child archive:archive order:[order orderWithSmartQuery:smartQuery]] autorelease];
}

- (void)updateReadingLocation
{
	if (!currentBookPath || imageLoader.showsEmptyPlaceholder || thumController.isVisible) return;
	NSString *section = [imageLoader sectionAtIndex:self.co_firstImagePageIndex];
	NSString *location = section ?: @"";
	if ([location isEqualToString:lastReadingLocation]) return;
	[lastReadingLocation release];
	lastReadingLocation = [location copy];
	if (self.isSlideshowRunning || imageView.isLoupeVisible) return;
	NSMutableArray *names = [NSMutableArray array];
	NSString *parent = self.parentBookName;
	if (!section && !imageLoader.isPhotoSequence && parent.length) [names addObject:parent];
	[names addObject:currentBookName];
	if (section) [names addObjectsFromArray:section.pathComponents];
	[imageView.accessoryView showHierarchy:names];
}

- (BOOL)openParentFolder
{
	if ([thumController deferMoveUntilListed:^(ThumbnailController *grid) { [self openParentFolder]; }]) return YES;
	NSString *selection = self.searchParentSelection;
	if (selection) return [self showSearch:self.navigationRoute selecting:selection asGrid:self.activeGrid != nil];
	if (self.navigationSequence.loader.searchResults) return NO;
	NSDictionary *archive = pendingOpen.selectedImage ? nil : [self enclosingArchive];
	if (archive) {
		if (!self.activeGrid) return [self restorePreviousArchiveNavigation];
		NSArray *parents = exploration ? exploration.parents : archiveNavigationStack;
		return [self explorePath:archive[@"path"] selecting:nil
			parents:[parents subarrayWithRange:NSMakeRange(0, parents.count - 1)] page:archive[@"page"]];
	}
	NSString *child = self.parentChildPath;
	if (self.activeGrid) return [self exploreFolder:child.stringByDeletingLastPathComponent selecting:child];
	return [self showFolderContainingItem:child];
}

- (BOOL)showFolderContainingItem:(NSString *)child
{
	return [self showFolderContainingItem:child grid:self.activeGrid != nil];
}

- (BOOL)showFolderContainingItem:(NSString *)child grid:(BOOL)grid
{
	if (!child) return NO;
	if (self.navigationSequence.loader.searchResults) return [self showSearch:self.navigationRoute selecting:child asGrid:grid];
	NSString *parentPath = child.stringByDeletingLastPathComponent;
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": @[], @"child": child, @"page": @0, @"requireContent": @YES,
		@"intent": [COOpenIntent open:COOpenRestore content:COFolderItems recursive:NO grid:grid]
	}];
	request[@"searchRoute"] = self.navigationRoute;
	[self startOpeningBookAtPath:parentPath request:request];
	return YES;
}

- (BOOL)restorePreviousArchiveNavigation
{
	for (NSUInteger depth = [archiveNavigationStack count]; depth > 0; --depth) {
		NSDictionary *entry = [archiveNavigationStack objectAtIndex:depth - 1];
		NSString *path = [entry objectForKey:@"path"];
		if (![[NSFileManager defaultManager] fileExistsAtPath:path]) continue;
		NSArray *parents = [archiveNavigationStack subarrayWithRange:NSMakeRange(0, depth - 1)];
		NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
			@"parents": parents, @"page": entry[@"page"] ?: @0, @"requirePage": @YES,
			@"intent": [COOpenIntent open:COOpenRestore content:COFolderPages
				recursive:[entry[@"readSubFolder"] boolValue] grid:self.activeGrid != nil]
		}];
		request[@"searchRoute"] = searchRoute;
		[self startOpeningBookAtPath:path request:request];
		return YES;
	}
	return NO;
}

- (NSImage*)loadThumbnailImage:(int)index
{
	return [thumController barImageAtPosition:[self positionAtIndex:index] inView:imageView.accessoryView];
}

- (void)cancelBarPreview
{
	[thumController cancelBarPreview];
}

#pragma mark - Folder covers

- (BOOL)isBookShelf
{
	return imageLoader.isBookShelf;
}

- (BOOL)readsSpreads
{
	return COReadsSpreads(imageLoader, readMode);
}

// Only deliberate neighbor steps slide. Even an adjacent destination can be
// a bookmark, a jump to the end, or a wrap in a two-book folder.
- (BOOL)stepShelfBy:(int)step scrollToEnd:(BOOL)scroll
{
	if (!self.isBookShelf || abs(step) != 1) return NO;
	int center = self.co_firstImagePageIndex;
	COReadingStep move = [self stepFromRange:NSMakeRange(center, 1) count:self.pageCount forward:step > 0];
	if (move.kind == COMoveWithin) {
		shelfStep = move.index == center + step ? step : 0;
		[self goTo:move.index array:nil];
		shelfStep = 0;
	} else if (move.kind == COMoveToSibling) {
		[self crossBoundary:move from:COInputReader scrollToEnd:scroll];
	} else if (step > 0) [self stopSlideshow];
	return YES;
}

- (NSString *)coverNameAtIndex:(int)index
{
	if ([imageLoader isCoverAtIndex:index]) return [imageLoader displayNameForItem:completeMutableArray[index]];
	if (!imageLoader.isBookShelf || !imageLoader.searchResults || index < 0 || index >= imageLoader.realItemCount) return nil;
	NSString *path = completeMutableArray[index], *name = [imageLoader displayNameForItem:path];
	return [name isEqual:path.lastPathComponent] ? nil : name;
}

- (int)coverPageCountAtIndex:(int)index
{
	return [imageLoader coverPageCountAtIndex:index];
}

- (int)shelfColumns
{
	if (!shelfColumns) shelfColumns = COReadLayoutSettings(defaults).shelfColumns;
	return shelfColumns;
}

- (int)shelfIndexForSlot:(COShelfSlot)slot
{
	if (!self.isBookShelf || slot < 0 || slot >= self.shelfColumns) return -1;
	int offset = COShelfOffsetForSlot(slot);
	int index = self.co_firstImagePageIndex + (self.readFromLeft ? offset : -offset);
	return index >= 0 && index < self.pageCount ? index : -1;
}

- (NSImage *)shelfCoverAtIndex:(int)index
{
	return index >= 0 && index < self.pageCount ? shelfCovers[completeMutableArray[index]] : nil;
}

- (CGImageRef)shelfBitmapForImage:(NSImage *)image pixelBounds:(NSSize)bounds interpolation:(NSImageInterpolation)quality
{
	return [recentShelf bitmapForImage:image pixelBounds:bounds interpolation:quality];
}

// Only the display pass can promote a recent image to a visible cover.
- (NSImage *)readyShelfCoverAtIndex:(int)index
{
	if (!self.isBookShelf || index < 0 || index >= self.pageCount) return nil;
	NSString *item = completeMutableArray[index];
	NSImage *visible = shelfCovers[item];
	if (visible == [NSImage imageNamed:@"broken"]) return nil;
	if (shelfCovers && !shelfStep) return visible;
	return visible ?: [recentShelf imageForItem:item];
}

- (COFolderPreview *)folderPreviewAtIndex:(int)index inView:(NSView *)view
{
	return [self folderPreviewAtIndex:index inView:view cover:nil];
}

- (COFolderPreview *)folderPreviewAtIndex:(int)index inView:(NSView *)view cover:(COImageSource *)cover
{
	COImageLoader *loader = view == imageView ? imageLoader : self.displayContext.readingSequence.loader;
	if (!loader.listedFolders.count) return nil;
	if (!folderPreviews) folderPreviews = [COFolderPreviewCache new];
	if (!cover && view == imageView) {
		NSImage *image = [self shelfCoverAtIndex:index];
		if (image) cover = [recentShelf sourceForItem:completeMutableArray[index]];
		if (!cover && [image isKindOfClass:COStoredCover.class])
			cover = [COImageSource folderCover:image path:((COStoredCover *)image).coverPath];
	}
	// An outgoing cover can still be drawn for a few frames. Never restart
	// its cancelled request just because it is passing through the view.
	BOOL start = view != imageView || (![thumController isVisible] &&
		(!imageView.isShelfMoving || abs(index - self.co_firstImagePageIndex) <= self.shelfColumns / 2));
	return [folderPreviews previewAtIndex:index loader:loader inView:view cover:cover query:smartQuery start:start];
}

- (void)cancelFolderPreviewsInView:(NSView *)view
{
	[folderPreviews cancelOutsidePaths:nil inView:view];
}

- (void)clearShelfCovers
{
	[originalCoverLoad cancel];
	[originalCoverLoad release];
	originalCoverLoad = nil;
	[imageView clearShelfLayers];
	[folderPreviews clear];
	[folderPreviews release];
	folderPreviews = nil;
	[coverQueue cancelAllOperations];
	[coverQueue release];
	coverQueue = nil;
	[shelfCovers release];
	shelfCovers = nil;
	[recentShelf release];
	recentShelf = nil;
}

// Only the center enters the reading buffer. Read its neighbors from the
// inside out, reusing the artwork still on screen after a step or resize.
- (void)displayShelfCovers
{
	if (!coverQueue) {
		coverQueue = [NSOperationQueue new];
		coverQueue.maxConcurrentOperationCount = 3;
		coverQueue.qualityOfService = NSQualityOfServiceUserInitiated;
	}
	[coverQueue cancelAllOperations];
	if (!recentShelf) recentShelf = [COShelfCache new];
	int columns = self.shelfColumns;
	recentShelf.visibleColumns = columns;
	NSSize coverBounds = imageView.shelfCoverBounds;
	CGFloat density = MAX(1, imageView.window.backingScaleFactor);
	NSImageInterpolation coverQuality = imageView.imageInterpolation;
	int center = self.co_firstImagePageIndex;
	int incoming = shelfStep ? center + shelfStep * (columns / 2) : -1;
	NSMutableDictionary *visible = [NSMutableDictionary dictionaryWithCapacity:columns];
	NSMutableSet *folders = folderPreviews ? [NSMutableSet set] : nil;
	NSOperation *centerRead = nil;
	for (int slot = 0; slot < columns; ++slot) {
		int index = [self shelfIndexForSlot:slot];
		COReadingPosition *position = [self positionAtIndex:index];
		if (!position) continue;
		NSString *path = position.item;
		if (folders && position.folder) [folders addObject:path];
		NSImage *cached = index == center ? firstImage : [self readyShelfCoverAtIndex:index] ?: [self co_cachedImageForIndex:index];
		if (cached) {
			visible[path] = cached;
			[recentShelf rememberImage:cached source:nil raster:nil forItem:path];
			continue;
		}
		NSBlockOperation *load = [[position.sequence.loader.requests newPreviewOperation] autorelease];
		__block NSBlockOperation *owner = load;
		[load addExecutionBlock:^{
			@autoreleasepool {
				COImageSource *source = [position.sequence.loader.requests shelfCoverForItem:path
					priority:index == center ? COReadSelected : COReadNeighbor owner:owner];
				if (owner.cancelled) return;
				NSImage *cover = source.image ?: [NSImage imageNamed:source.emptyBook ? @"empty" : @"broken"];
				COShelfRaster *raster = position.folder ? nil : [COShelfRaster prepareImage:source.image
					bounds:coverBounds scale:density interpolation:coverQuality];
				if (owner.cancelled) return;
				[NSOperationQueue.mainQueue addOperationWithBlock:^{
					if (visible != shelfCovers || ![position belongsTo:readingSequence] || !cover) return;
					visible[path] = cover;
					[recentShelf rememberImage:cover source:source raster:raster forItem:path];
					// Start sampling as soon as the entering cover is accepted,
					// without waiting for the next display link or the end of the slide.
					if (index == incoming && position.folder && source.image)
						[self folderPreviewAtIndex:index inView:imageView cover:source];
					if (index == center) {
						[firstImage release];
						firstImage = [cover retain];
						[imageView setImage:cover];
						[self co_insertImageCacheEntryForIndex:index image:cover];
						if (fullImagePanel.isVisible && originalPageIndex == index) [self displayOriginalPageAtIndex:index];
					}
					[imageView setNeedsDisplay:YES];
					[self refreshShortcutGuide];
					if (index == center) [self openPendingSiblingIfReady];
				}];
			}
		}];
		if (index == center) centerRead = load;
		else if (centerRead) [load addDependency:centerRead];
		[coverQueue addOperation:load];
	}
	[folderPreviews cancelOutsidePaths:folders inView:imageView];
	if (!shelfStep) [recentShelf keepOnlyItems:visible.allKeys];
	// The view still has access to the outgoing cover until the swap.
	[imageView transitionShelfBy:shelfStep];
	[shelfCovers release];
	shelfCovers = [visible retain];
	// A recent cover can outlive its mosaic or have a paused second row.
	if ([self shelfCoverAtIndex:incoming]) [self folderPreviewAtIndex:incoming inView:imageView];
}

/*
 Searches cacheArray for an entry matching completeMutableArray[index] and,
 if found, touches it to the end of the array (LRU) before returning its
 cached image. Returns nil on no match or when caching is disabled.
 */
- (NSImage *)co_cachedImageForIndex:(int)index
{
	if (cacheSize == 0) return nil;
	NSString *name = [completeMutableArray objectAtIndex:index];
	return [cacheArray imageForKey:name];
}

- (void)co_insertImageCacheEntryForIndex:(int)index image:(NSImage *)image
{
	if (!image || !cacheSize || image == [NSImage imageNamed:@"broken"] || [image isKindOfClass:COStoredCover.class]) return;
	[cacheArray insert:image forKey:completeMutableArray[index] capacity:cacheSize];
}

// A spread belongs to the sequence's pair ending at page and the exact
// rendering inputs used by COComposeSpread. Pair eligibility is checked
// separately, against the current marks and the original images.
- (NSString *)co_screenCacheKeyForPage:(int)page
{
	if (readMode < 0 || readMode > 3 || bufferingMode != 0) return nil;
	NSSize size = NSScreen.mainScreen.frame.size;
	return [NSString stringWithFormat:@"%d/%d/%d/%d/%d/%g/%g", page, readMode,
		fitScreenMode, maxEnlargement, interpolation, size.width, size.height];
}

- (NSImage *)co_screenCacheEntryForPage:(int)page
{
	NSString *key = screenCache ? [self co_screenCacheKeyForPage:page] : nil;
	return key ? [screenCacheArray imageForKey:key] : nil;
}

- (void)co_insertScreenCacheEntryForPage:(int)page composedImage:(NSImage *)image
{
	NSString *key = screenCache ? [self co_screenCacheKeyForPage:page] : nil;
	if (!key || !image) return;
	// A document has one version for every page. A folder composite must
	// already carry the two versions captured at composition time.
	if (imageLoader.documentVersion) [COImageSource attachVersion:imageLoader.documentVersion toImage:image];
	[screenCacheArray insert:image forKey:key capacity:screenCache];
}

// The buffer and cursor belong to the main thread. Workers receive a
// sequence snapshot and return a proposal that can be dropped without a join.
- (void)lookahead
{
	// Folder-book cache hits need per-file validation by COReaderLoad.
	if (imageLoader.usesImagePages) return;
	NSUInteger capacity = self.isBookShelf ? 1 : 2;
	while (imageMutableArray.count < capacity) {
		int index = nowPage + (int)imageMutableArray.count;
		if (index < 0 || index >= self.pageCount) break;
		NSImage *image = [self readyShelfCoverAtIndex:index] ?: [self co_cachedImageForIndex:index];
		if (imageLoader.showsEmptyPlaceholder) image = [imageLoader itemAtIndex:index];
		else if (!image && !self.isBookShelf) image = [imageLoader.requests recentSourceForItem:completeMutableArray[index]].image;
		if (!image) break;
		[imageMutableArray addObject:image];
	}
}

- (void)requestPages:(NSUInteger)count prefetch:(BOOL)prefetch compose:(BOOL)compose
{
	[self cancelInFlightLoad];
	if (nowPage < 0 || nowPage >= readingSequence.items.count) return;
	NSMutableArray *initial = imageMutableArray;
	if (imageLoader.usesImagePages && cacheSize > 0) {
		// Keep unverified hits out of the live buffer while a prefetch runs.
		initial = [NSMutableArray arrayWithArray:imageMutableArray];
		while (initial.count < count && nowPage + initial.count < readingSequence.items.count) {
			NSImage *cached = [self co_cachedImageForIndex:nowPage + (int)initial.count];
			if (!cached) break;
			[initial addObject:cached];
		}
	}
	readerLoad = [[COReaderLoad alloc] initWithSequence:readingSequence index:nowPage
		initial:initial count:count prefetch:prefetch];
	if (compose && bufferingMode == 0 && self.readsSpreads && [readingSequence canStartSpreadAtIndex:nowPage]) {
		int page = nowPage + 1, limit = singleSetting, fit = fitScreenMode, enlargement = maxEnlargement;
		int quality = interpolation, mode = readMode;
		NSRect screen = NSScreen.mainScreen.frame;
		NSArray *pairings = [[marksArray copy] autorelease];
		readerLoad.compositionKey = [self co_screenCacheKeyForPage:page + 1];
		NSImage *cached = imageLoader.usesImagePages && [composedImageKey isEqual:readerLoad.compositionKey]
			? composedImage : [self co_screenCacheEntryForPage:page + 1];
		readerLoad.compose = ^NSImage *(NSImage *first, NSImage *second, NSArray *version) {
			if ([version isEqual:[COImageSource versionOfImage:cached]]) return cached;
			NSImage *left = COImageForRendering(first), *right = COImageForRendering(second);
			if (!COCanPair(left.size, page, NO, pairings, limit) || !COCanPair(right.size, page + 1, YES, pairings, limit)) return nil;
			NSImage *spread = COComposeSpread(right, left, screen, fit, enlargement, quality, mode);
			[COImageSource attachVersion:version toImage:spread];
			return spread;
		};
	}
	if (!prefetch) {
		// Preserve the visible page's identity (including hit tests) until
		// the new originals arrive. A newly opened book has no previous page.
		if (nowPage > 0) preservedCoverPage = 0;
		readingSession.targetRange = NSMakeRange(nowPage, MIN(count, self.pageCount - nowPage));
		nowPage = (int)NSMaxRange(readingSession.displayedRange) ?: nowPage + 1;
		[imageMutableArray removeAllObjects];
	}
	[self startReaderLoad];
}

- (void)startReaderLoad
{
	readerLoad.completionBlock = ^{
		[NSOperationQueue.mainQueue addOperationWithBlock:^{ [self collectReadyPages]; }];
	};
	[lookaheadQueue addOperation:readerLoad];
}

- (void)displayPreparedPages:(NSArray *)pages atIndex:(int)index switchback:(COSwitchbackMove *)jump last:(BOOL)last
{
	[self clearComposedImage];
	nowPage = index;
	[imageMutableArray setArray:pages];
	for (NSUInteger i = 0; i < pages.count; i++)
		[self co_insertImageCacheEntryForIndex:index + (int)i image:pages[i]];
	if (jump) {
		[self acceptMoveToPage:index];
		// A folder selection can be published before its artwork arrives.
		BOOL listing = self.isBookShelf || imageLoader.showsEmptyPlaceholder;
		if (listing) [self lookahead];
		[self displayBufferedPages:listing ? 1 : pages.count composed:nil];
		[self finishSwitchback:jump];
		return;
	}
	if (last && pages.count == 2 && ![self bufferFormsPair]) {
		[imageMutableArray removeObjectAtIndex:0];
		nowPage++;
	}
	[self imageDisplay];
	if (last) [self goToLast];
}

- (void)displayPairEndingHereWithImage:(NSImage *)previous
{
	if (![readingSequence canPairImage:previous withImage:firstImage atIndex:nowPage - 2]) return;
	[self clearComposedImage];
	nowPage -= 2;
	[imageMutableArray setArray:@[previous, firstImage]];
	[self co_insertImageCacheEntryForIndex:nowPage image:previous];
	[self recordPairingAtPage:nowPage + 1 paired:YES];
	[self displayBufferedPages:2 composed:nil];
}

- (void)pairWithPreviousPage
{
	if (nowPage < 2 || ![readingSequence canStartSpreadAtIndex:nowPage - 2] || !firstImage || secondImage ||
		firstImage == [NSImage imageNamed:@"broken"]) return;
	[self cancelInFlightLoad];
	NSImage *previous = [self co_cachedImageForIndex:nowPage - 2] ?:
		[imageLoader.requests recentSourceForItem:readingSequence.items[nowPage - 2]].image;
	if (previous && previous != [NSImage imageNamed:@"broken"]) {
		[self displayPairEndingHereWithImage:previous];
		return;
	}
	readerLoad = [[COReaderLoad alloc] initPairingPreviousIn:readingSequence atIndex:nowPage - 2 endingWith:firstImage];
	[self startReaderLoad];
}

- (void)collectReadyPages
{
	if (!readerLoad.finished) return;
	COReaderLoad *load = [readerLoad autorelease];
	readerLoad = nil;
	readingSession.targetRange = NSMakeRange(0, 0);
	if (load.cancelled || load.sequence != readingSequence) return;
	if (load.pairingEnd) {
		if (!self.isOpeningBook && load.pairingEnd == firstImage && !secondImage && load.index + 2 == nowPage)
			[self displayPairEndingHereWithImage:load.pages.firstObject];
		return;
	}
	if (load.prefetch && load.index != nowPage) return;
	// A book chosen while a spread was loading supersedes any deferred
	// keystrokes. Keep the page itself available if opening that book fails.
	if (self.isOpeningBook) [load clearDeferredActions];
	[self clearComposedImage];
	[imageMutableArray setArray:load.pages];
	for (NSUInteger i = 0; i < load.pages.count; i++)
		[self co_insertImageCacheEntryForIndex:load.index + (int)i image:load.pages[i]];
	if (load.spread && [load.compositionKey isEqual:[self co_screenCacheKeyForPage:load.index + 2]]) {
		composedImageKey = [load.compositionKey copy];
		composedImage = [load.spread retain];
		[self co_insertScreenCacheEntryForPage:load.index + 2 composedImage:load.spread];
	}
	if (!load.prefetch) {
		if (!imageMutableArray.count) { [self stopSlideshow]; return; }
		nowPage = load.index;
		if (load.backwardPair && imageMutableArray.count >= 2 && !self.bufferFormsPair) {
			[imageMutableArray removeObjectAtIndex:0];
			nowPage++;
			[self clearComposedImage];
		}
		NSUInteger width = [self bufferFormsPair] ? 2 : 1;
		if (load.reservation && load.reservation == readingSession.remembered) {
			[load.reservation bindToSequence:readingSequence range:NSMakeRange(nowPage, width) shuffled:sortMode == 1];
			load.reservation.canPair = nil;
		}
		// Resolve a deferred step once, using the actual spread. Publish the
		// edge before leaving so a rejected move keeps the right page.
		COReadingStep step = { .kind = COStay };
		if (load.step && !load.pairOnArrival) {
			NSRange range = NSMakeRange(nowPage, load.step == COReaderHalfNext ? 1 : width);
			step = [self stepFromRange:range count:self.pageCount forward:load.step > 0];
			if (step.kind == COMoveWithin) {
				if (step.forward || load.step == COReaderHalfPrevious) [self goTo:step.index array:nil];
				else [self displayPreviousRange:[ViewerPageNavigation previousRangeEndingAt:step.index
					spread:self.readsSpreads] scrollToEnd:load.scrollToEnd];
				return;
			}
		}
		[self displayBufferedPages:width composed:composedImage];
		if (load.scrollToEnd) [imageView scrollToLast];
		if (load.showOriginal && fullImagePanel.isVisible)
			[self displayOriginalPageAtIndex:load.originalAtEnd ? self.co_secondImagePageIndex : self.co_firstImagePageIndex];
		if (load.pairOnArrival) [self co_performSwitchSingle];
		if (step.kind == COMoveToSibling)
			[self crossBoundary:step from:COInputReader scrollToEnd:load.scrollToEnd];
	} else if (load.pairOnArrival && imageMutableArray.count) {
		[self co_performSwitchSingle];
	}
}

- (void)scheduleLookaheadComposing:(BOOL)compose
{
	if (self.isBookShelf || (readerLoad && !readerLoad.prefetch)) return;
	[self cancelInFlightLoad];
	if (nowPage >= self.pageCount || imageLoader.showsEmptyPlaceholder) return;
	[self lookahead];
	if (imageMutableArray.count < MIN(2, self.pageCount - nowPage) ||
		(compose && bufferingMode == 0 && imageMutableArray.count >= 2))
		[self requestPages:2 prefetch:YES compose:compose];
}

- (void)lookaheadAndCompose
{
	[self scheduleLookaheadComposing:YES];
}

#pragma mark image

-(BOOL)isSmallImage:(NSImage *)image page:(int)page
{
	return [self canPairSize:image.size page:page withPrevious:NO];
}

- (BOOL)isReadingThumbnailItem:(NSString *)item
{
	if (!firstImage || readingSession.targetRange.length || self.isBookShelf || !item) return NO;
	return [item isEqual:[self positionAtIndex:self.co_firstImagePageIndex].item] ||
		(secondImage && [item isEqual:[self positionAtIndex:self.co_secondImagePageIndex].item]);
}

- (COFolderThumbnailLayout *)folderThumbnailLayout
{
	COReadingSequence *listing = self.displayContext.readingSequence;
	if (!listing.listing) {
		return [[[COFolderThumbnailLayout alloc] initWithDocument:listing readMode:self.displayContext.readMode
			marks:exploration ? exploration.pairings : marksArray threshold:singleSetting] autorelease];
	}
	if (listing.loader.searchResults) return nil;
	if (imageLoader.usesImagePages && !imageLoader.searchResults) {
		COFolderThumbnailLayout *layout = [[[COFolderThumbnailLayout alloc] initWithListing:listing
			reader:readingSequence readMode:readMode marks:marksArray threshold:singleSetting] autorelease];
		if (layout) return layout;
	}
	COImageLoader *photos = [[[COImageLoader alloc] initWithImagesInListing:listing.loader recursive:readSubFolder] autorelease];
	if (!photos) return nil;
	NSDictionary *record = [self bookSettingsAtPath:listing.root key:NULL loader:photos
		recursive:readSubFolder identity:[self referenceForLoader:listing.loader][@"fileIdentity"]];
	COReadingSettings settings = COResolveReadingSettings(defaults, record, photos);
	// The copy already has the listing's image order. Resolving saved
	// pairings may still require file access, even for the first cell.
	__weak Controller *viewer = self;
	NSArray *pairs = self.displayContext.sortMode == 1 ? nil : record[@"imagePairings"];
	return [[[COFolderThumbnailLayout alloc] initWithListing:listing readMode:settings.readMode threshold:singleSetting
		imageOrder:^NSArray *(NSArray **marks) {
			*marks = [viewer marksForImagePairings:pairs loader:photos];
			return photos.pathArray;
		}] autorelease];
}

- (BOOL)canPairThumbnailSize:(NSSize)size page:(int)page withPrevious:(BOOL)previous
{
	if (!exploration) return [self canPairSize:size page:page withPrevious:previous];
	return [exploration.readingSequence canStartSpreadAtIndex:page - (previous ? 2 : 1)] &&
		COCanPair(size, page, previous, exploration.pairings, singleSetting);
}

- (BOOL)canPairSize:(NSSize)size page:(int)page withPrevious:(BOOL)previous
{
	return [readingSequence canStartSpreadAtIndex:page - (previous ? 2 : 1)] &&
		COCanPair(size, page, previous, marksArray, singleSetting);
}

-(NSImage *)returnComposeImage:(NSImage *)image1 and:(NSImage *)image2
{
	if (bufferingMode == 1) return nil;
	return COComposeSpread(image1, image2, NSScreen.mainScreen.frame, fitScreenMode, maxEnlargement, interpolation, readMode);
}

static NSImage *COComposeSpread(NSImage *image1, NSImage *image2, NSRect fullscreenRect,
	int fitScreenMode, int maxEnlargement, int interpolation, int readMode)
{
	int widthValue01 = (int)[image1 size].width;
	int heightValue01 = (int)[image1 size].height;
	int widthValue02 = (int)[image2 size].width;
	int heightValue02 = (int)[image2 size].height;
	
	int widthValue1 = widthValue01;
	int heightValue1 = heightValue01;
	int widthValue2 = widthValue02;
	int heightValue2 = heightValue02;
	
	float screenWidthValue = fullscreenRect.size.width/2;
	float screenHeightValue = fullscreenRect.size.height;
	if (fitScreenMode != 2) {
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
		
		if (maxEnlargement != 0 && rate1 > maxEnlargement) {
			rate1 = maxEnlargement;
		}
		if (maxEnlargement != 0 && rate2 > maxEnlargement){
			rate2 = maxEnlargement;
		}
		
		widthValue1 = widthValue1*rate1;
		heightValue1 = heightValue1*rate1;
		
		widthValue2 = widthValue2*rate2;
		heightValue2 = heightValue2*rate2;
		
		
		if (widthValue1+widthValue2 < fullscreenRect.size.width){
			if (fitScreenMode == 1) {
				float rates = fullscreenRect.size.width/(widthValue1+widthValue2);
				
				widthValue1 = widthValue1*rates;
				heightValue1 = heightValue1*rates;
				widthValue2 = widthValue2*rates;
				heightValue2 = heightValue2*rates;
				
				if (maxEnlargement != 0) {
					if (widthValue1 > (widthValue01*maxEnlargement)) {
						widthValue1 = widthValue01;
						heightValue1 = heightValue01;
					}
					if (heightValue1 > (heightValue01*maxEnlargement)) {
						widthValue1 = widthValue01;
						heightValue1 = heightValue01;
					}
					if (widthValue2 > (widthValue02*maxEnlargement)) {
						widthValue2 = widthValue02;
						heightValue2 = heightValue02;
					}
					if (heightValue2 > (heightValue02*maxEnlargement)) {
						widthValue2 = widthValue02;
						heightValue2 = heightValue02;
					}
				}
			}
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
	NSGraphicsContext *gc = [NSGraphicsContext currentContext];
	[gc saveGraphicsState];
	//[gc setShouldAntialias:NO];
	switch (interpolation) {
		case 1:
			[gc setImageInterpolation:NSImageInterpolationNone];
			break;
		case 2:
			[gc setImageInterpolation:NSImageInterpolationLow];
			break;
		case 3:
			[gc setImageInterpolation:NSImageInterpolationHigh];
			break;
		default:
			[gc setImageInterpolation:NSImageInterpolationDefault];
			break;
	}
	switch (readMode) {
		//2,3=only from singleModeKeyCode
		case 0: case 2:
            [image1 drawInRect:NSMakeRect(0,center1,widthValue1,heightValue1)
                      fromRect:NSMakeRect(0, 0, [image1 size].width, [image1 size].height)
                     operation:NSCompositingOperationSourceOver fraction:1.0];
            [image2 drawInRect:NSMakeRect(widthValue1,center2,widthValue2,heightValue2)
                      fromRect:NSMakeRect(0, 0, [image2 size].width, [image2 size].height)
                     operation:NSCompositingOperationSourceOver fraction:1.0];
			break;
		case 1: case 3:
            [image2 drawInRect:NSMakeRect(0,center2,widthValue2,heightValue2)
                      fromRect:NSMakeRect(0, 0, [image2 size].width, [image2 size].height)
                     operation:NSCompositingOperationSourceOver fraction:1.0];
            [image1 drawInRect:NSMakeRect(widthValue2,center1,widthValue1,heightValue1)
                      fromRect:NSMakeRect(0, 0, [image1 size].width, [image1 size].height)
                     operation:NSCompositingOperationSourceOver fraction:1.0];
			break;
		default:
			break;
	}
	[gc restoreGraphicsState];
	[newImage unlockFocus];
	//NSLog(@"load %@ \n %@",[completeMutableArray objectAtIndex:index],image);
	
	return newImage;
}

-(void)composeImage
{
	if (bufferingMode == 1) {
		[imageView setImages:secondImage];
	} else {
		NSArray *version = screenCache > 0 ? [readingSequence spreadVersionForFirstImage:firstImage secondImage:secondImage] : nil;
		if (version) {
			NSImage *cached = [self co_screenCacheEntryForPage:nowPage];
			if ([version isEqual:[COImageSource versionOfImage:cached]]) {
				[imageView setImage:cached];
				return;
			}
		}
		id image = [self returnComposeImage:secondImage and:firstImage];
		[imageView setImage:image];
		if (version) {
			[COImageSource attachVersion:version toImage:image];
			[self co_insertScreenCacheEntryForPage:nowPage composedImage:image];
		}
	}
}

#pragma mark display

- (void)clearDisplayedPages
{
	[readingSession resetViewport];
	[firstImage release];
	firstImage = nil;
	[secondImage release];
	secondImage = nil;
	[imageView setImage:nil];
	[self clearComposedImage];
}

// Only the main thread commits a prepared page or spread.
// nowPage advances from the first index to the next unread index.
- (void)displayBufferedPages:(NSUInteger)count composed:(NSImage *)spread
{
	[imageView setImage:nil];
	[firstImage release];
	[secondImage release];
	// A shelf selection exists before its artwork. No placeholder enters
	// either the reading buffer or the view's hit-testable cover map.
	firstImage = [imageMutableArray.firstObject retain];
	secondImage = count == 2 ? [imageMutableArray[1] retain] : nil;
	if (nowPage > 0) preservedCoverPage = 0;
	nowPage += (int)count;
	[readingSession showRange:NSMakeRange(nowPage - count, count) inSequence:readingSequence];
	COReadingFilter *filter = imageLoader.readingFilter;
	if (filter && filter.paths.count && !NSLocationInRange([filter nearestIndex:filter.anchor], readingSession.displayedRange))
	{
		filter.anchor = [filter originalIndex:nowPage - count];
		[photoOrigin release]; photoOrigin = nil;
	}
	[self setPageTextField];
	if (folderPreviews && !self.isBookShelf) {
		int start = MAX(0, self.co_firstImagePageIndex);
		int end = MIN(self.pageCount, nowPage);
		NSArray *visible = [completeMutableArray subarrayWithRange:NSMakeRange(start, end - start)];
		[folderPreviews cancelOutsidePaths:[NSSet setWithArray:visible] inView:imageView];
	}
	if (self.isBookShelf) {
		[self displayShelfCovers];
		[imageView setNeedsDisplay:YES];
	}
	if (!secondImage) {
		[imageView setImage:firstImage];
	} else if (spread && [composedImageKey isEqual:[self co_screenCacheKeyForPage:nowPage]] &&
		[[readingSequence spreadVersionForFirstImage:firstImage secondImage:secondImage] isEqual:[COImageSource versionOfImage:spread]]) {
		[imageView setImage:spread];
	} else {
		[self composeImage];
	}
	[self updateReadingLocation];
	[self clearComposedImage];
	if (imageMutableArray.count) [imageMutableArray removeObjectsInRange:NSMakeRange(0, count)];
	if (!self.isBookShelf) [self scheduleLookaheadComposing:self.readsSpreads];
}

- (BOOL)bufferFormsPair
{
	return self.readsSpreads && imageMutableArray.count >= 2 &&
		[self canPairSize:[imageMutableArray[0] size] page:nowPage + 1 withPrevious:NO] &&
		[self canPairSize:[imageMutableArray[1] size] page:nowPage + 2 withPrevious:YES];
}

- (void)acceptMoveToPage:(int)index
{
	// Compare intentions here. A delayed decode must never cancel an open
	// issued after that decode was scheduled.
	[readingAnchor release];
	readingAnchor = nil;
	if (_temporarySelection && index >= 0 && index < readingSequence.items.count &&
		![_temporarySelection.item isEqual:readingSequence.items[index]]) self.temporarySelection = nil;
	COReadingPosition *origin = pendingOpen.origin;
	if (siblingMove || bookmarkMove || (origin && (![origin belongsTo:readingSequence] || index != origin.index)))
		[self cancelPendingNavigation];
}

- (void)imageDisplay
{
	[self imageDisplayAllowingSpread:YES];
}

- (void)imageDisplayAllowingSpread:(BOOL)allowSpread
{
	if (readerLoad && !readerLoad.prefetch) return;
	if (!completeMutableArray.count || nowPage < 0) {
		[self stopSlideshow];
		return;
	}
	if (nowPage < completeMutableArray.count) {
		[self cancelSwitchback];
		[self acceptMoveToPage:nowPage];
		[self lookahead];
		NSUInteger required = MIN(self.pageCount - nowPage, allowSpread && self.readsSpreads ? 2 : 1);
		// A ready page may have been prefetched long before the reader turned
		// the page. Recheck its file on the worker, keeping the current spread visible.
		BOOL recheck = imageLoader.usesImagePages && readingSession.displayedRange.length;
		if (!self.isBookShelf && (imageMutableArray.count < required || recheck) && !imageLoader.showsEmptyPlaceholder) {
			[self requestPages:required prefetch:NO compose:required == 2];
			return;
		}
		if (!self.isBookShelf && !imageMutableArray.count) { [self stopSlideshow]; return; }
	}
	if (nowPage == completeMutableArray.count) {
		NSUInteger width = secondImage ? 2 : 1;
		COReadingStep step = [self stepFromRange:NSMakeRange(nowPage - width, width) count:self.pageCount forward:YES];
		if (step.kind == COMoveWithin) [self goTo:step.index array:nil];
		else if (step.kind == COMoveToSibling) [self crossBoundary:step from:COInputReader scrollToEnd:NO];
		else [self stopSlideshow];
		return;
	}
	if (nowPage > completeMutableArray.count) return;
	[self displayBufferedPages:allowSpread && self.bufferFormsPair ? 2 : 1 composed:useComposedImage ? composedImage : nil];
}

#pragma mark Switchback

static NSString *COSwitchbackLocationLabel(COReadingLocation *location)
{
	NSRange range = location.labelRange;
	if (!range.length && location.searchRoute)
		return location.searchRoute.results.emptyMessage;
	NSString *numbers = range.length == 1 ? @(range.location + 1).stringValue :
		[NSString stringWithFormat:@"%lu–%lu", (unsigned long)range.location + 1, (unsigned long)NSMaxRange(range)];
	NSString *format = location.kind == COReadingImages ? NSLocalizedString(@"Image %@", @"") :
		location.kind == COReadingFolder ? NSLocalizedString(@"Item %@", @"") :
		range.length == 2 ? NSLocalizedString(@"Pages %@", @"") : NSLocalizedString(@"Page %@", @"");
	return [NSString stringWithFormat:format, numbers];
}

- (BOOL)canUseReadingPosition
{
	return imageLoader && !imageView.pageMover &&
		(!window || (window.isKeyWindow && ![window.firstResponder isKindOfClass:NSText.class]));
}

- (NSRange)currentDisplayRange
{
	if (!self.canUseReadingPosition || imageLoader.showsEmptyPlaceholder) return NSMakeRange(0, 0);
	if (self.isBookShelf && imageView.isShelfMoving) {
		int center = [imageView visibleShelfIndexForSlot:COShelfCenter];
		if (center >= 0) return NSMakeRange(center, 1);
	}
	// A selection exists even when the first frame of a new order is still
	// decoding. Once pixels are visible, they take precedence over a target.
	NSRange range = readingSession.currentRange;
	return NSMaxRange(range) <= readingSequence.items.count ? range : NSMakeRange(0, 0);
}

static NSArray *COArchiveParentPaths(NSArray *parents)
{
	NSMutableArray *paths = [NSMutableArray arrayWithCapacity:parents.count];
	for (NSDictionary *parent in parents) [paths addObject:parent[@"path"] ?: @""];
	return paths;
}

static NSString *COShortBookTitle(NSString *name)
{
	NSString *title = name.stringByDeletingPathExtension;
	if (title.length <= 24) return title;
	NSRange end = [title rangeOfComposedCharacterSequenceAtIndex:23];
	return [[title substringToIndex:end.location] stringByAppendingString:@"…"];
}

- (COReadingLocation *)locationForRange:(NSRange)range
{
	COReadingLocation *location = [[[COReadingLocation alloc] initWithSequence:readingSequence
		range:range shuffled:sortMode == 1] autorelease];
	if (!location) return nil;
	for (NSUInteger i = range.location; i < NSMaxRange(range); ++i)
		if (![self canRecordPageAtIndex:i]) return nil;
	// A search label can end with a distinguishing folder such as “Series.1”.
	// Only abbreviate plain filenames, where a suffix really is an extension.
	NSString *name = currentBookName ?: currentBookPath.lastPathComponent;
	location.name = searchRoute && ![name isEqual:currentBookPath.lastPathComponent] ? name : COShortBookTitle(name);
	location.reference = currentBookReference;
	location.parents = archiveNavigationStack;
	if (searchRoute) {
		COReadingPosition *position = [self positionAtIndex:(int)range.location];
		location.searchRoute = searchRoute;
		if (imageLoader.showsEmptyPlaceholder) return location;
		location.searchItem = searchRoute.volume ?: position.item;
		location.searchOriginal = [[[COOriginalFile alloc] initWithPath:position.originalPath] autorelease];
		if (!location.searchOriginal || ![searchRoute.results containsOriginalAtPath:location.searchItem]) return nil;
	}
	if (self.isBookShelf) location.shelfItem = [self shelfItemAtIndex:(int)range.location];
	location.fitMode = fitScreenMode;
	if (readingSession.bookShuffle) location.shuffledPairings = self.currentPagePairings;
	location.targetsLastPage = self.targetsLastPage && NSMaxRange(range) == self.pageCount;
	if (readingSession.displayedRange.length) location.scroll = [imageView scrollFraction];
	else if (range.length == 2) {
		// A later jump may cancel this read before its width is known. Keep
		// the original pairing rules so switchback can still resolve the same spread.
		NSArray *marks = [[marksArray copy] autorelease];
		int first = (int)range.location + 1, limit = singleSetting;
		BOOL sameSection = [readingSequence canStartSpreadAtIndex:first - 1];
		location.backwardPair = readerLoad.backwardPair;
		location.canPair = ^BOOL(NSSize size, int offset) {
			return sameSection && COCanPair(size, first + offset, offset == 1, marks, limit);
		};
	}
	return location;
}

- (BOOL)isCurrentLocationBook:(COReadingLocation *)location
{
	if (![location matchesModeOfLoader:imageLoader] || !currentBookPath) return NO;
	if (location.searchRoute.results != searchRoute.results ||
		(location.searchRoute.volume != searchRoute.volume && ![location.searchRoute.volume isEqual:searchRoute.volume])) return NO;
	if (imageLoader.searchResults) return YES;
	if (![COArchiveParentPaths(location.parents) isEqualToArray:COArchiveParentPaths(archiveNavigationStack)]) return NO;
	return location.reference ? [self bookEntry:location.reference matchesPath:currentBookPath loader:imageLoader] :
		[location.path isEqualToString:currentBookPath];
}

- (NSRange)rangeForLocation:(COReadingLocation *)location loader:(COImageLoader *)loader relocating:(BOOL)relocate
{
	if (![location matchesModeOfLoader:loader]) return NSMakeRange(0, 0);
	if (location.searchRoute && (!location.searchOriginal.isUnchanged ||
		![location.searchRoute.results containsOriginalAtPath:location.searchItem])) return NSMakeRange(0, 0);
	if (loader.searchResults) {
		NSUInteger index = COIndexOfPath(loader.pathArray, location.searchItem);
		return index == NSNotFound ? NSMakeRange(0, 0) : NSMakeRange(index, 1);
	}
	if (!loader.isBookShelf) return [location rangeInLoader:loader allowRelocation:relocate];
	int index = [self indexForShelfItem:location.shelfItem loader:loader];
	return index < 0 ? NSMakeRange(0, 0) : NSMakeRange(index, 1);
}

- (void)revalidateLocation:(COReadingLocation *)location
{
	if (location.searchRoute && COPathsEqualForHistoryLookup(location.searchRoute.results.path, searchRoute.results.path) &&
		[searchRoute.results hasSameItem:location.searchItem as:location.searchRoute.results])
		location.searchRoute = location.searchRoute.volume ? [searchRoute keepingLocationOf:location.searchRoute] :
			[searchRoute routeForVolume:nil];
	if (![self isCurrentLocationBook:location]) return;
	NSRange range = [self rangeForLocation:location loader:imageLoader relocating:NO];
	if (!range.length && location.searchRoute) return;
	if (!range.length) [readingSession forget:location];
	else [location bindToSequence:readingSequence range:range shuffled:sortMode == 1];
}

- (void)remapShelfPositions
{
	if (imageLoader.usesImagePages && !readingSession.bookShuffle)
		[marksArray setArray:[self marksForImagePairings:readingSession.imagePairings loader:imageLoader]];
	[bookmarkArray setArray:[self mappedShelfBookmarks:bookmarkArray]];
	[self setBookmarkMenu];
	[self revalidateLocation:readingSession.remembered];
	[self revalidateLocation:readingSession.returnLocation];
}

- (void)beginBookShuffleFromPages:(NSArray *)pages pairings:(NSArray *)pairings
{
	readingSession.bookShuffle = pages ? [[[COBookShuffle alloc] initWithOrderedPages:pages
		descending:sortDescending displayedPages:readingSequence.items pairings:self.currentPagePairings] autorelease] : nil;
	if (!readingSession.bookShuffle) return;
	if (imageLoader.usesDocumentPages)
		[bookmarkArray setArray:[readingSession.bookShuffle bookmarksForDisplay:bookmarkArray]];
	// A pair joins neighbors in one order only. Never apply it to two
	// unrelated pages that happen to have the same numbers in a shuffle.
	[self installPagePairings:pairings];
}

- (void)endBookShuffle
{
	COBookShuffle *shuffle = readingSession.bookShuffle;
	if (!shuffle) return;
	if (imageLoader.usesDocumentPages) [bookmarkArray setArray:[shuffle bookmarksForSaving:bookmarkArray]];
	[self installPagePairings:shuffle.orderedPairings];
	readingSession.bookShuffle = nil;
}

- (void)forgetSwitchbackPositionsInCurrentBook
{
	if ([self isCurrentLocationBook:readingSession.remembered]) [readingSession remember:nil];
	else if ([self isCurrentLocationBook:readingSession.returnLocation]) [readingSession forget:readingSession.returnLocation];
}

- (NSString *)pathForSwitchbackLocation:(COReadingLocation *)location
{
	// Keep the original spelling for the same file (including linked
	// ancestors). Resolve the alias only to follow a move or rename.
	if (location.parents.count || !location.reference) return location.path;
	NSDictionary *identity = location.reference[@"fileIdentity"];
	if (identity && [identity isEqual:COBookFileIdentity(location.path)]) return location.path;
	NSString *path = [self pathForBookEntry:location.reference];
	return [NSFileManager.defaultManager fileExistsAtPath:path] ? path : location.path;
}

- (void)cancelSwitchback
{
	if (!readingSession.pending) return;
	if (openPageLoadPending) [self cancelPendingNavigation];
	else [readingSession cancelSwitchback];
}

- (void)prepareSwitchback:(COSwitchbackMove *)move sequence:(COReadingSequence *)sequence
					index:(int)index opening:(NSMutableDictionary *)info
{
	[move prepareInSequence:sequence atIndex:index];
	NSBlockOperation *publish = [NSBlockOperation blockOperationWithBlock:^{
		[self publishSwitchback:move opening:info];
	}];
	[publish addDependency:move];
	[NSOperationQueue.mainQueue addOperation:publish];
	[lookaheadQueue addOperation:move];
}

- (void)publishSwitchback:(COSwitchbackMove *)move opening:(NSMutableDictionary *)info
{
	if (move != readingSession.pending || !move.finished || move.cancelled) return;
	if (info ? ![self isCurrentOpenPageLoadSequence:info[@"sequence"]] : move.sequence != readingSequence) return;
	if (info) {
		COBookPresentation *incoming = info[@"presentation"];
		if (!move.pages.count) [info removeObjectForKey:@"presentation"];
		else {
			incoming.anchor = move.preparedIndex;
			incoming.pages = move.pages;
		}
		[self openPageLoadDidFinish:info];
	} else if (move.pages.count) {
		[self cancelInFlightLoad];
		[self cancelWheelMove];
		[self displayPreparedPages:move.pages atIndex:move.preparedIndex switchback:move last:NO];
	} else {
		[readingSession cancelSwitchback];
		NSBeep();
	}
}

- (void)rememberCurrentPosition
{
	NSRange current = [self currentDisplayRange];
	if (!current.length) return;
	[self cancelSwitchback];
	COReadingLocation *location = [self locationForRange:current];
	if (!location) return;
	[readingSession remember:location];
	if (location.canPair) readerLoad.reservation = location;
	[self refreshShortcutGuide];
	[self setInfoString:[NSString stringWithFormat:NSLocalizedString(@"Checkpoint.Placed", @""), COSwitchbackLocationLabel(location)]];
}

- (BOOL)isAtSwitchbackPosition
{
	COReadingLocation *remembered = readingSession.remembered;
	return [remembered isBoundToSequence:readingSequence] && NSEqualRanges([self currentDisplayRange], remembered.range);
}

- (NSString *)switchbackTitleIncludingDestination:(BOOL)includeDestination
{
	BOOL returning = readingSession.returnLocation && [self isAtSwitchbackPosition];
	NSString *action = returning ? NSLocalizedString(@"Switch Back to Previous Position", @"") :
		NSLocalizedString(@"Switch Back to Checkpoint", @"");
	COReadingLocation *location = returning ? readingSession.returnLocation : readingSession.remembered;
	if (!includeDestination || !location) return action;
	NSString *destination = COSwitchbackLocationLabel(location);
	if (location.name.length && ![location isBoundToSequence:readingSequence]) {
		destination = [NSString stringWithFormat:NSLocalizedString(@"Switchback.OtherBook", @""), location.name, destination];
	}
	return [NSString stringWithFormat:NSLocalizedString(@"%@ (%@)", @""), action, destination];
}

- (void)finishSwitchback:(COSwitchbackMove *)move
{
	COReadingLocation *location = move.destination;
	if (![readingSession commitSwitchback:move inSequence:readingSequence shuffled:sortMode == 1]) return;
	[self refreshShortcutGuide];
	if (location.targetsLastPage && NSMaxRange(location.range) == self.pageCount) [self anchorLastPage];
	if (location.scroll && location.fitMode == fitScreenMode) [imageView scrollToFraction:location.scroll.pointValue];
}

- (BOOL)canSwitchBack
{
	if (!readingSession.remembered) return NO;
	if (imageLoader.searchResults && imageLoader.showsEmptyPlaceholder) return self.canUseReadingPosition;
	return [self currentDisplayRange].length > 0;
}

- (void)performSwitchback
{
	if (!self.canSwitchBack) return;
	NSRange current = [self currentDisplayRange];
	[self endKeyRepeats];
	[self cancelRemoteInput];
	[self cancelWheelMove];
	if (readingSession.pending) {
		[self cancelSwitchback];
		return;
	}
	[self cancelPendingNavigation];
	BOOL back = [self isAtSwitchbackPosition];
	// Switchback supersedes older input, including a step waiting for the width of
	// the very first spread. Keep its read alive if no page is visible yet.
	if (readingSession.displayedRange.length && readerLoad && !readerLoad.prefetch) [self cancelInFlightLoad];
	[readerLoad clearDeferredActions];
	if (back && !readingSession.returnLocation) {
		if (self.isBookShelf && imageView.isShelfMoving) [self goTo:(int)current.location array:nil];
		return;
	}
	COReadingLocation *origin = back ? nil : [self locationForRange:current];
	COSwitchbackMove *move = [readingSession beginSwitchbackFrom:origin returning:back];
	if (!move) return;
	COReadingLocation *destination = move.destination;
	if (destination.searchItem && (!destination.searchOriginal.isUnchanged ||
		![destination.searchRoute.results containsOriginalAtPath:destination.searchItem])) {
		[readingSession cancelSwitchback];
		[self setInfoString:NSLocalizedString(@"The original has changed. Reload the Smart Folder.", @"")];
		return;
	}
	if (destination.searchItem && ![destination.searchRoute showsItem:destination.searchItem] &&
		![self isCurrentLocationBook:destination]) {
		[readingSession cancelSwitchback];
		NSBeep();
		return;
	}
	if ([self isCurrentLocationBook:destination]) {
		NSRange range = [self rangeForLocation:destination loader:imageLoader relocating:NO];
		if (!range.length) {
			[readingSession cancelSwitchback];
			NSBeep();
			return;
		}
		if (self.isBookShelf) {
			[self displayPreparedPages:@[] atIndex:(int)range.location switchback:move last:NO];
		} else {
			[self prepareSwitchback:move sequence:readingSequence index:(int)range.location opening:nil];
		}
		return;
	}
	COFolderContent content = destination.photoSequence ? COFolderPagesFromImage :
		destination.kind == COReadingBook ? COFolderPages : COFolderItems;
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": destination.parents ?: @[], @"switchback": move,
		@"intent": [COOpenIntent open:COOpenRestore content:content recursive:destination.recursive grid:self.activeGrid != nil]
	}];
	if (destination.searchRoute && !destination.searchRoute.volume) {
		[self openSearch:destination.searchRoute selecting:destination.searchItem photos:destination.photoSequence request:request];
		return;
	}
	request[@"searchRoute"] = destination.searchRoute;
	[self startOpeningBookAtPath:[self pathForSwitchbackLocation:destination] request:request];
}

#pragma mark preferences
- (void)applyLayoutSettings
{
	COLayoutSettings layout = COReadLayoutSettings(defaults);
	BOOL resizeShelf = shelfColumns != layout.shelfColumns;
	shelfColumns = layout.shelfColumns;
	if (resizeShelf && self.isBookShelf) {
		[imageView finishShelfMotion];
		[self displayShelfCovers];
		[imageView setNeedsDisplay:YES];
	}
	[thumController applyRows:layout.thumbnailRows columns:layout.thumbnailColumns];
}

- (IBAction)preferences:(id)sender
{
	[self cancelRemoteInput];
	[prefController preferences];
}

- (NSWindow *)shortcutHost
{
	NSWindow *host = NSApp.keyWindow;
	if (!host || !imageLoader || host.attachedSheet || NSApp.modalWindow ||
		[host.firstResponder isKindOfClass:NSTextView.class]) return nil;
	if (self.activeGrid) return host == thumController.thumbnailWindow ? host : nil;
	return host == window || host == fullImagePanel ? host : nil;
}

- (BOOL)canShowShortcutReference
{
	NSWindow *key = NSApp.keyWindow;
	if (!prefController.keyActions || NSApp.modalWindow || key.attachedSheet ||
		[key.firstResponder isKindOfClass:NSTextView.class]) return NO;
	return shortcutReferenceWindow.isVisible || (!imageLoader && !currentBookPath && (!key || key == window));
}

- (NSDictionary *)shortcutBindings
{
	return @{@"KeyArray":keyArray ?: @[], @"KeyArrayMode2":keyArrayMode2 ?: @[], @"KeyArrayMode3":keyArrayMode3 ?: @[]};
}

- (void)configureShortcutGuide
{
	if (!shortcutGuide) return;
	[shortcutGuide configure:prefController.keyActions arrays:self.shortcutBindings
		previous:[ShortcutMigration previousKeyboard:defaults] standard:PreferenceController.defaultKeyboardBindings];
	if (shortcutReferenceWindow.isVisible)
		[shortcutReferenceWindow updateWithReadFromLeft:(COReadingDefaults(defaults).readMode & 1)];
	[self refreshShortcutGuide];
}

- (void)populateReaderPositions:(ShortcutContext *)context
{
	[context beginPositionRow];
	if (self.isBookShelf) {
		int span = self.shelfColumns / 2;
		for (int n = -span; n <= span; n++) {
			COShelfSlot slot = COShelfSlotForOffset(n);
			// Empty positions consume the same physical keys until a cover arrives.
			[context addPositionCode:COShelfKeyCode(slot) character:[self positionKeyForShelfSlot:slot]
				visible:[imageView visibleShelfIndexForSlot:slot] >= 0];
		}
	} else {
		int last = secondImage ? 1 : 0;
		for (int n = 0; n <= last; ++n) {
			int i = self.readFromLeft ? n : last - n;
			unichar key = [self positionKeyForDisplayedImageAtIndex:i];
			if (key) [context addPositionCode:COShelfKeyCode([imageView slotForSpreadImage:i]) character:key visible:YES];
		}
	}
}

- (ShortcutContext *)shortcutContextForWindow:(NSWindow *)host
{
	ShortcutContext *context = [[[ShortcutContext alloc] init] autorelease];
	context.mode = fitScreenMode;
	context.grid = self.activeGrid != nil;
	id<COReadingContext> source = self.displayContext;
	context.readFromLeft = source.readFromLeft;
	context.original = host == fullImagePanel;
	context.shelf = !context.original && source.readingSequence.listing;
	context.enteringNumber = host == window && imageView.pageMover;
	COReadingKind kind = context.original ? COReadingImages : COReadingKindForLoader(source.readingSequence.loader);
	context.images = kind == COReadingImages;
	NSMutableDictionary *titles = [NSMutableDictionary dictionary];
	for (NSNumber *action in @[@0, @1, @4, @5, @12, @19, @21])
		titles[action] = COReadingActionTitle(kind, action.intValue, context.grid, numberSwitch);
	if (context.original) {
		titles[@26] = NSLocalizedString(@"Input.OriginalUp", @"");
		titles[@27] = NSLocalizedString(@"Input.OriginalDown", @"");
		titles[@28] = NSLocalizedString(@"Input.OriginalStart", @"");
		titles[@29] = NSLocalizedString(@"Input.OriginalEnd", @"");
		titles[@46] = NSLocalizedString(@"Input.CloseOriginal", @"");
	} else {
		// Use the published hierarchy. Resolving aliases and checking the disk
		// belong to the actual preview request, not to each arrow-key repeat.
		context.preview = [self parentPreviewHostForWindow:host] && self.parentBookName.length > 0;
		NSUndoManager *undo = context.grid ? nil : bookmarkUndoManager;
		if (undo.canUndo) context.undoTitle = undo.undoMenuItemTitle;
		if (undo.canRedo) context.redoTitle = undo.redoMenuItemTitle;
		NSMutableIndexSet *available = [NSMutableIndexSet indexSet];
		NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
		for (int i = 0; i <= COViewerParentFolder; ++i) {
			COViewerCommand *command = [self commandForAction:i];
			if (command.state == COCommandUnavailable) continue;
			[available addIndex:i];
			if (command.action != i) aliases[@(i)] = @(command.action);
		}
		context.aliases = aliases;
		context.opensSelection = [available containsIndex:COViewerOpenSelectedItem];
		if (context.grid) {
			context.gridActions = available;
			[thumController populateShortcutPositions:context];
			titles[@18] = NSLocalizedString(@"Close Thumbnails", @"");
		} else {
			if (!context.enteringNumber) [self populateReaderPositions:context];
			NSMutableIndexSet *unavailable = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, COViewerParentFolder + 1)];
			[unavailable removeIndexes:available];
			if (context.shelf) {
				titles[@15] = NSLocalizedString(@"Show Right Neighbor at Actual Size", @"");
				titles[@16] = NSLocalizedString(@"Show Left Neighbor at Actual Size", @"");
			}
			if (context.enteringNumber) titles[@21] = NSLocalizedString(@"Input.ConfirmNumber", @"");
			context.splitTitle = imageLoader.supportsSpreads ? NSLocalizedString(@"Split Spread", @"") : NSLocalizedString(@"Split Image", @"");
			titles[@18] = NSLocalizedString(@"Show Thumbnails", @"");
			titles[@20] = pageBar ? NSLocalizedString(@"Hide Navigation Bar", @"") : NSLocalizedString(@"Show Navigation Bar", @"");
			titles[@34] = imageView.isLoupeVisible ? NSLocalizedString(@"Hide Loupe", @"") : NSLocalizedString(@"Show Loupe", @"");
			titles[@46] = NSLocalizedString(@"Input.CloseViewer", @"");
			titles[@(COViewerSwitchback)] = [self switchbackTitleIncludingDestination:NO];
			context.unavailable = unavailable;
		}
	}
	context.titles = titles;
	return context;
}

- (void)prepareShortcutGuide
{
	if (shortcutGuide) return;
	shortcutGuide = [[ShortcutGuide alloc] initWithFrame:NSZeroRect];
	[self configureShortcutGuide];
	[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(shortcutMenuAction:)
		name:NSMenuWillSendActionNotification object:nil];
}

- (void)presentShortcutGuide:(NSWindow *)host changes:(BOOL)changes
{
	if (!host.contentView || !prefController.keyActions) return;
	[self prepareShortcutGuide];
	[shortcutGuide presentIn:host.contentView context:[self shortcutContextForWindow:host] changes:changes];
}

- (void)shortcutMenuAction:(NSNotification *)notification
{
	// AppKit consumes fixed equivalents (e.g. Command-1 and Undo) before keyDown:.
	// Observe the actual menu action without intercepting any event.
	if (!shortcutGuide.visible || shortcutGuide.showingChanges) return;
	NSEvent *event = NSApp.currentEvent;
	if (event.type != NSEventTypeKeyDown || !(event.modifierFlags & NSEventModifierFlagCommand) ||
		shortcutGuide.window != [self shortcutHost]) return;
	NSMenuItem *item = notification.userInfo[@"MenuItem"];
	if (item.action == @selector(performViewerMenuAction:)) return;
	[shortcutGuide highlight:event];
	[self refreshShortcutGuide];
}

- (void)refreshShortcutGuide
{
	if (!shortcutGuide.visible || shortcutRefreshPending) return;
	shortcutRefreshPending = YES;
	dispatch_async(dispatch_get_main_queue(), ^{
		self->shortcutRefreshPending = NO;
		if (self->shortcutGuide.visible)
			[self presentShortcutGuide:[self shortcutHost] changes:self->shortcutGuide.showingChanges];
	});
}

- (void)shortcutFocusChanged:(NSNotification *)notification
{
	if (notification.object != window && notification.object != thumController.thumbnailWindow &&
		notification.object != fullImagePanel) return;
	[self refreshShortcutGuide];
}

- (IBAction)toggleShortcutGuide:(id)sender
{
	if (shortcutGuide.visible) {
		[shortcutGuide dismiss];
		return;
	}
	NSWindow *host = [self shortcutHost];
	if (host) {
		[self presentShortcutGuide:host changes:NO];
	} else if ([self canShowShortcutReference]) {
		[self prepareShortcutGuide];
		if (!shortcutReferenceWindow) shortcutReferenceWindow = [[ShortcutReferenceWindow alloc] initWithGuide:shortcutGuide];
		[shortcutReferenceWindow updateWithReadFromLeft:(COReadingDefaults(defaults).readMode & 1)];
		[shortcutReferenceWindow makeKeyAndOrderFront:nil];
	}
}

- (void)menuWillOpen:(NSMenu *)menu
{
	if (menu == bookmarkMenuItem) {
		for (NSNumber *tag in @[@(COViewerNextBookmark), @(COViewerPreviousBookmark)]) {
			NSMenuItem *item = [menu itemWithTag:tag.intValue];
			if ([self validateMenuItem:item]) [self updateShortcut:item action:tag.intValue];
		}
		return;
	}
	if (menu != NSApp.helpMenu) return;
	NSInteger index = [menu indexOfItemWithTarget:self andAction:@selector(toggleShortcutGuide:)];
	NSWindow *host = [self shortcutHost];
	if (index < 0) return;
	// Only show the equivalent while tracking. A permanent menu equivalent
	// would also match text fields, the capture sheet and customized profiles.
	NSMenuItem *item = [menu itemAtIndex:index];
	BOOL available = NO;
	if (host) {
		available = [ShortcutGuide canUseQuestionMark:[self shortcutContextForWindow:host] arrays:self.shortcutBindings event:nil];
	} else if ([self canShowShortcutReference]) {
		available = shortcutReferenceWindow.isVisible ? shortcutGuide.canToggleWithQuestionMark :
			[self canStartWithoutWindow] && [ShortcutGuide canUseQuestionMark:nil arrays:self.shortcutBindings event:nil];
	}
	item.keyEquivalentModifierMask = 0;
	item.keyEquivalent = available ? @"?" : @"";
}

- (void)menuDidClose:(NSMenu *)menu
{
	// An equivalent left on a closed menu can still match after the delegate declines a key.
	if (menu == bookmarkMenuItem) {
		[menu itemWithTag:COViewerNextBookmark].keyEquivalent = @"";
		[menu itemWithTag:COViewerPreviousBookmark].keyEquivalent = @"";
		return;
	}
	if (menu != NSApp.helpMenu) return;
	NSInteger index = [menu indexOfItemWithTarget:self andAction:@selector(toggleShortcutGuide:)];
	if (index >= 0) [menu itemAtIndex:index].keyEquivalent = @"";
}

- (BOOL)handleShortcutGuideKey:(NSEvent *)event
{
	NSString *text = event.charactersIgnoringModifiers;
	if (shortcutGuide.visible && [text isEqual:@"\033"]) {
		if (!event.isARepeat) [shortcutGuide dismiss];
		return YES;
	}
	if ([text isEqual:@"?"]) {
		NSWindow *host = [self shortcutHost];
		if (!host) return NO;
		// Dispatch a saved question-mark shortcut (or a physical position) first.
		if ([ShortcutGuide canUseQuestionMark:[self shortcutContextForWindow:host] arrays:self.shortcutBindings event:event]) {
			if (!event.isARepeat) [self toggleShortcutGuide:nil];
			return YES;
		}
	}
	if (shortcutGuide.visible) {
		[shortcutGuide highlight:event];
		[self refreshShortcutGuide];
	}
	return NO;
}

- (void)loadKeyboardBindings
{
	[keyArray release];
	[keyArrayMode2 release];
	[keyArrayMode3 release];
	NSDictionary *bindings = [ShortcutMigration activeBindings:defaults];
	keyArray = [COCommonKeys(bindings[@"KeyArray"], defaults) retain];
	keyArrayMode2 = [[NSMutableArray alloc] initWithArray:bindings[@"KeyArrayMode2"] ?: @[]];
	keyArrayMode3 = [[NSMutableArray alloc] initWithArray:bindings[@"KeyArrayMode3"] ?: @[]];
}

- (void)setPreferences
{
	[self loadKeyboardBindings];
	[mouseArray release];
	[mouseArrayMode2 release];
	[mouseArrayMode3 release];
	mouseArray = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArray"]];
	mouseArrayMode2 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArrayMode2"]];
	mouseArrayMode3 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"MouseArrayMode3"]];
	
	rememberBookSettings = [defaults boolForKey:@"RememberBookSettings"];
	readSubFolder = [defaults boolForKey:@"ReadSubFolder"];
	loopCheck = (int)[defaults integerForKey:@"LoopCheck"];
	if (timer && !slideshowIntervalOverride && timer.timeInterval != self.slideshowInterval) {
		[self scheduleSlideshowTimer];
	}
	
	prevPageMode = (int)[defaults integerForKey:@"PrevPageMode"];
	canScrollMode = (int)[defaults integerForKey:@"CanScrollMode"];
	
	
	alwaysRememberLastPage = [defaults boolForKey:@"AlwaysRememberLastPage"];
	goToLastPageMode = (int)[defaults integerForKey:@"GoToLastPage"];
	
	openLinkMode = (int)[defaults integerForKey:@"OpenLinkMode"];
	
	changeCurrentFolderMode = (int)[defaults integerForKey:@"ChangeCurrentFolder"];
	
	int oldOpenRecentLimit = openRecentLimit;
	openRecentLimit = (int)[defaults integerForKey:@"OpenRecentLimit"];
	if (oldOpenRecentLimit != openRecentLimit) {
		BOOL showingCurrentBook = openRecentLimit > 0 && imageView.image;
		[self.bookRecords limitRecentsToCount:(NSUInteger)MAX(0, openRecentLimit) + showingCurrentBook];
		[self setOpenRecentMenu];
	}

	/*cache*/
	cacheSize = MAX(0, (int)[defaults integerForKey:@"ImageCache"]);
	[cacheArray trimToCapacity:cacheSize];
	screenCache = MAX(0, (int)[defaults integerForKey:@"ScreenCache"]);
	[screenCacheArray trimToCapacity:screenCache];
	[thumController setmaxCacheCount:(int)[defaults integerForKey:@"ThumbnailCache"]];
	
	[fullImagePanel setFitMode:[defaults boolForKey:@"FitOriginal"]];
	
	int buffering = (int)[defaults integerForKey:@"BufferingMode"];
	int quality = (int)[defaults integerForKey:@"Interpolation"];
	int enlargement = (int)[defaults integerForKey:@"MaxEnlargement"];
	BOOL renderChanged = buffering != bufferingMode || quality != interpolation || enlargement != maxEnlargement;
	bufferingMode = buffering;
	maxEnlargement = enlargement;
	if (interpolation != quality) [imageView setInterpolation:quality];
	interpolation = quality;
	
    BOOL useCalayer = [defaults boolForKey:@"UseCALayer"];
    [imageView setUseCalayer:useCalayer];
	
	if ([defaults boolForKey:@"DontHideMenuBar"]) {
		[window setHideMenuBar:NO];
	} else {
		[window setHideMenuBar:YES];
	}
    
    NSColor *viewBackGround = [[self co_viewBackgroundColor] colorWithAlphaComponent:1];
    [window setBackgroundColor:viewBackGround];
    if (fitScreenMode > 0) {
        [[imageView enclosingScrollView] setBackgroundColor:viewBackGround];
    }
	
	BOOL thresholdChanged = singleSetting != [defaults integerForKey:@"SingleSetting"];
	if (thresholdChanged) {
		[self cancelSwitchback];
		[self collectReadyPages];
		singleSetting = (int)[defaults integerForKey:@"SingleSetting"];
		if (readerLoad && !readerLoad.prefetch) {
			[self goTo:readerLoad.index array:nil];
		} else if (firstImage && self.readsSpreads) {
			// Re-evaluate from the displayed page. The prefetched spread starts after it.
			[self clearComposedImage];
			nowPage = [self co_firstImagePageIndex];
			if (secondImage) [imageMutableArray insertObject:secondImage atIndex:0];
			[imageMutableArray insertObject:firstImage atIndex:0];
			[self imageDisplay];
		}
	}
	
	if (imageLoader && currentBookPath) [self applyReadingDefaultsResettingOverrides:NO];
	if (thresholdChanged) [thumController refreshReadingSettings];

	if (renderChanged && firstImage && !self.isBookShelf) {
		[self clearComposedImage];
		if (secondImage) [self composeImage];
		else [imageView setImage:firstImage];
		[self lookaheadAndCompose];
	}

	pageBar = [defaults boolForKey:@"ShowPageBar"];
	if (numberSwitch != [defaults boolForKey:@"ShowNumber"]) {
		if (numberSwitch) {
			[imageView setPageString:nil];
			numberSwitch = NO;
		} else {
			numberSwitch = YES;
			[self setPageTextField];
		}
	}
	
	[self applyLayoutSettings];
	[imageView setPreferences];
	[self co_updateSecondaryDisplayCoverWindows];
	
	
	
	wheelSensitivity = [defaults floatForKey:@"WheelSensitivity"];
		[imageView wheelSetting:wheelSensitivity];
		[thumController wheelSetting:wheelSensitivity];
	
	[self applyInputBindings];
}

#pragma mark Commands

- (BOOL)isOpeningBook { return openPageLoadPending || siblingMove != nil; }

// Key code zero can also be supplied by events without a hardware code.
static NSNumber *COKeyIdentifier(NSEvent *event)
{
	NSString *text = event.charactersIgnoringModifiers;
	return event.keyCode || !text.length ? @(event.keyCode) : @(0x10000 + [text characterAtIndex:0]);
}

- (BOOL)acceptKeyEvent:(NSEvent *)event surface:(COInputSurface)surface
{
	if (!keyPresses) keyPresses = [NSMutableDictionary new];
	NSNumber *key = COKeyIdentifier(event);
	NSEventModifierFlags flags = event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagCommand |
		NSEventModifierFlagOption | NSEventModifierFlagControl);
	NSArray *owner = @[@(surface), @(flags), event.charactersIgnoringModifiers ?: @""];
	if (event.isARepeat) {
		id previous = keyPresses[key];
		if (self.isOpeningBook || (previous && ![previous isEqual:owner])) {
			keyPresses[key] = NSNull.null;
			return NO;
		}
	}
	keyPresses[key] = owner;
	if (searchOperation && [event.charactersIgnoringModifiers isEqual:@"\e"]) {
		[self endKeyPress:event];
		[self cancelSearch];
		if (bookmarkMove) [self cancelPendingNavigation];
		if (!currentBookPath && !openPageLoadPending) [window performClose:self];
		return NO;
	}
	if ([self handleShortcutGuideKey:event]) {
		[self endKeyPress:event];
		return NO;
	}
	return YES;
}

- (void)endKeyPress:(NSEvent *)event
{
	if (!keyPresses) keyPresses = [NSMutableDictionary new];
	keyPresses[COKeyIdentifier(event)] = NSNull.null;
}

- (void)endKeyRepeats
{
	// Keep ended presses until the next physical down. Returning focus cannot restart one.
	for (NSNumber *key in keyPresses.allKeys) keyPresses[key] = NSNull.null;
}

// Use the published history, without resolving an alias or touching an offline
// volume when a menu or the shortcut guide asks about the command.
- (BOOL)hasResumeCandidate
{
	if (!currentBookPath) return [defaults arrayForKey:@"RecentItems"].count > 0;
	if (preservedCoverPage) return YES;
	for (NSString *list in @[@"RecentItems", @"LastPages"]) {
		for (NSDictionary *record in [defaults arrayForKey:list]) {
			if (record[@"fileIdentity"] && currentBookReference[@"fileIdentity"]) {
				if (![record[@"fileIdentity"] isEqual:currentBookReference[@"fileIdentity"]]) continue;
			} else if (!COPathsEqualForHistoryLookup(record[@"temppath"], currentBookPath)) continue;
			if (imageLoader.isImageFolderBook ? COImageFolderPage(record) != nil :
				(record[@"page"] || (self.isBookShelf && record[@"shelfItem"]))) return YES;
		}
	}
	return NO;
}

// Menu validation, shortcut hints and execution all resolve the same selection.
- (COViewerCommand *)commandForAction:(int)action
{
	if (action < 0 || (action > COViewerParentFolder && action != COViewerShowFolderItems)) return nil;
	ThumbnailController *grid = self.activeGrid;
	COInputSurface surface = grid ? COInputThumbnails : COInputReader;
	BOOL waiting = NO;
	COReadingPosition *position = nil;
	if (grid && !COIsBookNavigation(action)) {
		switch (action) {
			case 0: case 1: waiting = grid.awaitingGridRange; break;
			case 4: case 5: case 18: break;
			case 19: if (!self.awaitingFolderItems && !self.displayContext.readingSequence.listing) return nil; break;
			case 45: case 47:
				if (!self.displayContext.readingSequence || self.displayContext.readingSequence.loader.showsEmptyPlaceholder) return nil;
				break;
			case 35: case 36: if (!grid.canMoveBetweenSections) return nil; break;
			case 46: action = 18; break;
			default: return nil;
		}
	} else {
		switch (action) {
			case COViewerNextFolder: case COViewerPreviousFolder: case COViewerFirstFolder: case COViewerLastFolder:
				if (!currentBookPath || !readingSequence || self.navigationSequence.loader.searchResults) return nil;
				waiting = self.awaitingFolderItems || !siblingOrder;
				if (!waiting && ![siblingOrder canMove:action]) return nil;
				break;
			case COViewerOpenSelectedItem:
				if (!grid && imageView.pageMover) return nil;
				position = grid ? grid.selectedOpenPosition : self.selectedPosition;
				if (!position.openPath) return nil;
				break;
			case COViewerParentFolder:
				if ((!grid && imageView.pageMover) || !self.parentBookName.length) return nil;
				break;
			case COViewerShowFolderItems:
				if (grid || imageView.pageMover || !imageLoader.usesImagePages) return nil;
				position = [self positionAtIndex:self.navigationPageIndex];
				if (!position) return nil;
				break;
			case COViewerNextBookmark: case COViewerPreviousBookmark: case COViewerResume:
				if (!readingSequence) {
					if (![self canStartWithoutWindow]) return nil;
					surface = COInputApplication;
				}
				if (action == COViewerResume ? ![self hasResumeCandidate] : ![self canMoveToBookmark]) return nil;
				break;
			case COViewerForwardOnePage: case COViewerBackOnePage:
				if (![self currentDisplayRange].length) return nil;
				// On a single page a one-page shortcut is another way to advance.
				if (!imageLoader.supportsSpreads || (readMode >= 2 && !secondImage))
					action = action == COViewerForwardOnePage ? 0 : 1;
				break;
			case COViewerRememberPosition: case COViewerSwitchback:
				if (action == COViewerSwitchback ? !self.canSwitchBack : ![self currentDisplayRange].length) return nil;
				break;
			case 10: if (imageLoader.showsEmptyPlaceholder) return nil; break;
			case 11:
				if (!imageLoader.supportsSpreads || self.pageCount < 2) return nil;
				if (!secondImage && firstImage && (!readerLoad || readerLoad.prefetch) &&
					[readingSequence pairingStartForIndex:nowPage - 1] < 0) return nil;
				waiting = readerLoad && (!readerLoad.prefetch || readerLoad.pairingEnd || !imageMutableArray.count);
				break;
			case 15: case 22: case 43:
				position = [imageView positionForSlot:COShelfRight];
				if (!position) return nil;
				break;
			case 16: case 23: case 44:
				position = [imageView positionForSlot:COShelfLeft];
				if (!position) return nil;
				break;
			case 35: case 36: if (!readingSequence.hasMultipleFolders) return nil; break;
			case 40: case 41: case 42: case 51: case 52: if (self.isBookShelf) return nil; break;
			default: break;
		}
	}
	return [COViewerCommand action:action surface:surface waiting:waiting position:position];
}

- (BOOL)performNavigationCommand:(COViewerCommand *)command
{
	if (command.state == COCommandUnavailable) return NO;
	switch (command.action) {
		case COViewerOpenSelectedItem:
			return [self openPosition:command.position restorePage:command.surface == COInputThumbnails ?
				command.position.index : self.restorePageForCurrentDisplay];
		case COViewerParentFolder: [self openParentFolder]; return YES;
		case COViewerShowFolderItems:
			if (![command.position belongsTo:readingSequence]) return NO;
			return [self showFolderContainingItem:command.position.item];
		case COViewerNextFolder: case COViewerPreviousFolder: case COViewerFirstFolder: case COViewerLastFolder:
			[self requestSibling:command.action start:COSiblingFirstPage surface:command.surface crossing:NO scrollToEnd:NO];
			return YES;
		default: return NO;
	}
}

#pragma mark menu



- (BOOL)thumbnailMenuActive
{
	ThumbnailController *grid = self.activeGrid;
	return grid.isVisible && (!NSApp.keyWindow || grid.thumbnailWindow == NSApp.keyWindow || window.isKeyWindow);
}

- (void)openFirstBookmark:(id)sender
{
	[self.displayActions performAction:COViewerNextBookmark repeating:NO];
}

- (void)openLastBookmark:(id)sender
{
	[self.displayActions performAction:COViewerPreviousBookmark repeating:NO];
}

// With no key window there is no keyDown: responder. AppKit asks the menu
// delegate even before the menu has been opened and its shortcuts displayed.
- (BOOL)menuHasKeyEquivalent:(NSMenu *)menu forEvent:(NSEvent *)event target:(id *)target action:(SEL *)action
{
	if ((menu != bookmarkMenuItem && menu != NSApp.helpMenu) || ![self canStartWithoutWindow] || event.window ||
		event.type != NSEventTypeKeyDown || event.isARepeat || !event.charactersIgnoringModifiers.length) return NO;
	if (menu == NSApp.helpMenu) {
		if (![event.charactersIgnoringModifiers isEqual:@"?"] || ![self canShowShortcutReference] ||
			![ShortcutGuide canUseQuestionMark:nil arrays:self.shortcutBindings event:event]) return NO;
		*target = self;
		*action = @selector(toggleShortcutGuide:);
		return YES;
	}
	unichar code = [ViewerActionResolver keyboardCode:[event.charactersIgnoringModifiers characterAtIndex:0]
		surface:InputTriggerKindKeyboard];
	ViewerActionResolution *match = [ViewerActionResolver resolveKeyActionWithCharacter:code
		modifier:[ViewerActionResolver keyboardMask:event.modifierFlags code:code] bindings:keyArray ?: @[]
		readFromLeft:(COReadingDefaults(defaults).readMode & 1) surface:InputTriggerKindKeyboard];
	if (!match.executable) return NO;
	COViewerCommand *command = [self commandForAction:match.action];
	if (command.surface != COInputApplication) return NO;
	switch (command.action) {
		case COViewerNextBookmark: *action = @selector(openFirstBookmark:); break;
		case COViewerPreviousBookmark: *action = @selector(openLastBookmark:); break;
		case COViewerResume: *action = @selector(openTheLastPage:); break;
		default: return NO;
	}
	// The first keyDown belongs to the menu. Its repeats must not move the newly opened reader.
	[self endKeyPress:event];
	*target = self;
	return YES;
}

- (void)updateShortcut:(NSMenuItem *)item action:(int)action
{
	// Even a disabled menu shortcut can consume a panel's keystroke.
	BOOL grid = self.activeGrid != nil;
	BOOL start = !readingSequence && (action == COViewerNextBookmark || action == COViewerPreviousBookmark);
	if (grid ? !self.thumbnailMenuActive : NSApp.keyWindow && !window.isKeyWindow) {
		item.keyEquivalent = @"";
		item.keyEquivalentModifierMask = 0;
		return;
	}
	int layer = start ? 0 : [ViewerActionResolver layerForKind:(grid ? InputTriggerKindThumbnail : InputTriggerKindKeyboard) mode:fitScreenMode];
	NSArray *modeBindings = layer == 1 ? keyArrayMode2 : (layer == 2 ? keyArrayMode3 : nil);
	NSArray *bindings = modeBindings ? [modeBindings arrayByAddingObjectsFromArray:keyArray] : keyArray;
	id<COReadingContext> source = self.displayContext;
	NSUndoManager *undo = grid ? nil : bookmarkUndoManager;
	NSDictionary *binding = [ViewerActionResolver menuBindingWithAction:action bindings:bindings ?: @[]
		readFromLeft:start ? (COReadingDefaults(defaults).readMode & 1) : source.readFromLeft
		canUndo:undo.canUndo canRedo:undo.canRedo grid:grid];
	int modifier = [binding[@"modifier"] intValue];
	NSEventModifierFlags flags = 0;
	if (modifier & COKeyModifierShift) flags |= NSEventModifierFlagShift;
	if (modifier & COKeyModifierOption) flags |= NSEventModifierFlagOption;
	if (modifier & COKeyModifierControl) flags |= NSEventModifierFlagControl;
	if (modifier & COKeyModifierCommand) flags |= NSEventModifierFlagCommand;
	if (modifier & COKeyModifierNumeric) flags |= NSEventModifierFlagNumericPad;
	item.keyEquivalent = [binding[@"key"] lowercaseString] ?: @"";
	item.keyEquivalentModifierMask = flags;
	if (action == 34 && self.isBookShelf && !flags && item.keyEquivalent.length == 1) {
		for (int slot = 0; slot < self.shelfColumns; ++slot) {
			if ([self positionKeyForShelfSlot:slot] == [item.keyEquivalent characterAtIndex:0]) {
				item.keyEquivalent = @"";
				break;
			}
		}
	}
}

- (BOOL)currentSpreadHasBookmark
{
	return [self isBookmarkedPage:nowPage] || (secondImage && [self isBookmarkedPage:nowPage - 1]);
}

- (NSString *)subfolderTitleForward:(BOOL)forward grid:(BOOL)grid
{
	NSString *title = forward ? NSLocalizedString(@"Start of Next Subfolder", @"") : NSLocalizedString(@"Start of Previous Subfolder", @"");
	id<COReadingContext> source = self.displayContext;
	COReadingSequence *sequence = source.readingSequence;
	COImageLoader *loader = sequence.loader;
	int page = grid ? thumController.gridPage : nowPage - (!forward && secondImage ? 1 : 0);
	if (page < 1 || page > sequence.items.count || !sequence.hasMultipleFolders) return title;
	int target = forward ? [loader nextFolder:page] : [loader prevFolder:page];
	if (target < 0 || target >= sequence.items.count) return title;
	NSString *path = sequence.items[target];
	NSString *folder = path.stringByDeletingLastPathComponent;
	NSString *prefix = [loader.filePath stringByAppendingString:@"/"];
	if (source.sortMode != 0 || !folder.length || [folder isEqual:loader.filePath]) {
		NSString *relative = [path hasPrefix:prefix] ? [path substringFromIndex:prefix.length] : path;
		return [NSString stringWithFormat:forward ? NSLocalizedString(@"Forward to %@", @"") : NSLocalizedString(@"Back to %@", @""), relative];
	}
	if (!forward && target < page - 1 && [folder isEqual:[sequence.items[page - 1] stringByDeletingLastPathComponent]])
		return NSLocalizedString(@"Start of This Subfolder", @"");
	return title;
}

- (BOOL)validateMenuItem:(NSMenuItem *)anItem
{
	id<COReadingContext> source = self.displayContext;
	COImageLoader *loader = source.readingSequence.loader;
	COReadingKind kind = COReadingKindForLoader(loader);
	BOOL grid = self.activeGrid != nil;
	if (anItem.action == @selector(showReadingFilter:)) {
		anItem.keyEquivalent = [self hasCustomCommandKey:@"f"] ? @"" : @"f";
		return self.canFilterReading && (!NSApp.keyWindow || (grid ? self.thumbnailMenuActive : window.isKeyWindow));
	}
	if (anItem.action == @selector(clearReadingFilter:)) return readingQuery.length && !filterEditor.isVisible;
	if (filterEditor.isVisible) return NO;
	if (anItem.action == @selector(openSmartFolder:)) return YES;
	if (anItem.action == @selector(reloadSmartFolder:)) return !grid && imageLoader.searchResults && imageLoader.listsFolderItems;
	if (anItem.action == @selector(toggleShortcutGuide:)) {
		anItem.state = shortcutGuide.visible ? NSControlStateValueOn : NSControlStateValueOff;
		return [self shortcutHost] != nil || [self canShowShortcutReference];
	}
	if (anItem.action == @selector(goBookmark:)) {
		return window.isVisible && [self pageForBookmarkMenuItem:anItem] > 0;
	}
	if (anItem.action == @selector(performViewerMenuAction:)) {
		COViewerCommand *command = [self commandForAction:(int)anItem.tag];
		NSString *label = COReadingActionTitle(kind, anItem.tag, grid, numberSwitch);
		if (anItem.tag == 10) label = !grid && [self currentSpreadHasBookmark] ? NSLocalizedString(@"Remove Bookmark", @"") : NSLocalizedString(@"Add Bookmark", @"");
		if (anItem.tag == 11) label = !command ? NSLocalizedString(@"Toggle Spread", @"") :
			secondImage ? NSLocalizedString(@"Show This Page Alone", @"") :
			[readingSequence canStartSpreadAtIndex:nowPage - 1] ? NSLocalizedString(@"Pair with Next Page", @"") : NSLocalizedString(@"Pair with Previous Page", @"");
		if (anItem.tag == COViewerSwitchback) label = [self switchbackTitleIncludingDestination:!grid];
		if (anItem.tag == 18) label = grid ? NSLocalizedString(@"Close Thumbnails", @"") : NSLocalizedString(@"Show Thumbnails", @"");
		if (anItem.tag == 20) label = pageBar ? NSLocalizedString(@"Hide Navigation Bar", @"") : NSLocalizedString(@"Show Navigation Bar", @"");
		if (anItem.tag == 34) label = [imageView isLoupeVisible] ? NSLocalizedString(@"Hide Loupe", @"") : NSLocalizedString(@"Show Loupe", @"");
		if (anItem.tag == 15 || anItem.tag == 16) {
			BOOL left = anItem.tag == 16;
			if (self.isBookShelf) label = left ? NSLocalizedString(@"Show Left Neighbor at Actual Size", @"") : NSLocalizedString(@"Show Right Neighbor at Actual Size", @"");
			else if (secondImage) label = left ? NSLocalizedString(@"Show Left Image at Actual Size", @"") : NSLocalizedString(@"Show Right Image at Actual Size", @"");
			else label = left ? NSLocalizedString(@"Show at Actual Size on Left", @"") : NSLocalizedString(@"Show at Actual Size on Right", @"");
		}
		if (anItem.tag == 35 || anItem.tag == 36) label = [self subfolderTitleForward:anItem.tag == 35 grid:grid];
		if (label) anItem.title = label;
		BOOL enabled = command.state != COCommandUnavailable && command.action == anItem.tag &&
			(grid ? self.thumbnailMenuActive : command.surface == COInputApplication || window.isKeyWindow);
		if (!enabled) {
			anItem.keyEquivalent = @"";
			anItem.keyEquivalentModifierMask = 0;
			return NO;
		}
		// Bookmark equivalents are installed only while the menu is tracking.
		if (anItem.tag != COViewerNextBookmark && anItem.tag != COViewerPreviousBookmark)
			[self updateShortcut:anItem action:command.action];
		// Leave Return to the selection. The menu can still start page entry.
		if (anItem.tag == 21 && !imageView.pageMover && self.selectedPosition.openPath &&
			([anItem.keyEquivalent isEqual:@"\r"] || [anItem.keyEquivalent isEqual:@"\003"]))
			anItem.keyEquivalent = @"";
		return YES;
	}
	if (anItem.action == @selector(fullscreen:)) {
		BOOL enabled = window.isVisible ? window.isKeyWindow : !window.isMiniaturized;
		if (enabled && !grid) [self updateShortcut:anItem action:49];
		else anItem.keyEquivalent = @"";
		anItem.title = self.isFullScreen ? NSLocalizedString(@"Exit Full Screen", @"") : NSLocalizedString(@"Enter Full Screen", @"");
		anItem.state = NSControlStateValueOff;
		return enabled;
	}
	if (anItem.action == @selector(changeSlideshowInterval:) || anItem.action == @selector(customSlideshowInterval:)) {
		[self validateSlideshowIntervalItem:anItem];
		return YES;
	}
	if (anItem.action == @selector(slideshow:)) {
		anItem.title = timer ? NSLocalizedString(@"Stop Slideshow", @"") : NSLocalizedString(@"Start Slideshow", @"");
		if (window.isKeyWindow && !grid) [self updateShortcut:anItem action:17];
		else anItem.keyEquivalent = @"";
		return !grid && window.isKeyWindow;
	} else if (anItem.action == @selector(editBookmark:)) {
		return !grid;
	} else if (anItem.action == @selector(openTheLastPage:)) {
		anItem.title = currentBookPath ? NSLocalizedString(@"Open the last page", @"") : NSLocalizedString(@"Open Previous Item", @"");
		return [self commandForAction:COViewerResume] != nil;
	} else if (anItem.action == @selector(confirmResetReadingSettings:)) {
		return window.isVisible && currentBookPath && !loader.showsEmptyPlaceholder && !thumController.awaitingFolderItems;
	} else if (anItem.action == @selector(changeReadModeMenu:)) {
		if (thumController.awaitingFolderItems) return NO;
		int mode = source.readMode;
		BOOL spreads = exploration.followsReader || loader.supportsSpreads;
		int selected = spreads ? mode : mode & 1;
		anItem.state = window.isVisible && anItem.tag == selected ? NSControlStateValueOn : NSControlStateValueOff;
		return window.isVisible && !anItem.hidden && (spreads || anItem.tag < 2);
	} else if (anItem.action == @selector(changeSortModeMenu:)) {
		if (thumController.awaitingFolderItems) return NO;
		int order = source.sortMode;
		BOOL descending = source.sortDescending;
		BOOL checked = order == 1 ? anItem.tag == 1 : anItem.tag == 4 ? !descending :
			anItem.tag == 5 ? descending : anItem.tag == order;
		anItem.state = window.isVisible && checked ? NSControlStateValueOn : NSControlStateValueOff;
		if (!window.isVisible || anItem.hidden) return NO;
		return (anItem.tag != 2 && anItem.tag != 3) || source.canSortByDate;
	} else if (anItem.action == @selector(fitToScreen:) || anItem.action == @selector(fitToScreenWidth:) ||
		anItem.action == @selector(noScale:) || anItem.action == @selector(fitToScreenWidthDivide:)) {
		int mode = anItem.action == @selector(fitToScreen:) ? 0 : anItem.action == @selector(fitToScreenWidth:) ? 1 :
			anItem.action == @selector(noScale:) ? 2 : 3;
		if (mode == 3) anItem.title = imageLoader.supportsSpreads ? NSLocalizedString(@"Split Spread", @"") : NSLocalizedString(@"Split Image", @"");
		anItem.state = window.isVisible && !self.isBookShelf && mode == fitScreenMode ? NSControlStateValueOn : NSControlStateValueOff;
		return !grid && window.isKeyWindow && !self.isBookShelf;
	} else if (anItem.action == @selector(rotateLeft:) || anItem.action == @selector(rotateRight:)) {
		return !grid && window.isKeyWindow && !self.isBookShelf;
	}
	if (anItem.action != @selector(contextAction:)) return YES;
	if (grid || (pointerActions && !pointerActions.current)) return NO;

	// Keep the context menu's action stable across localization and title changes.
	BOOL right = NSApp.currentEvent.locationInWindow.x >= NSMidX(window.contentView.bounds);
	BOOL forward = right == self.readFromLeft;
	switch (anItem.tag) {
		case 4: case 5:
			anItem.tag = forward ? 4 : 5;
			anItem.title = COReadingActionTitle(kind, anItem.tag, NO, NO);
			break;
		case 6: case 7:
			anItem.tag = forward ? 6 : 7;
			anItem.title = forward ? NSLocalizedString(@"Next Bookmark", @"") : NSLocalizedString(@"Previous Bookmark", @"");
			return [self commandForAction:(int)anItem.tag] != nil;
		case COViewerNextFolder: case COViewerPreviousFolder:
			anItem.tag = forward ? COViewerNextFolder : COViewerPreviousFolder;
			anItem.title = forward ? NSLocalizedString(@"Next Folder", @"") : NSLocalizedString(@"Previous Folder", @"");
			return [self commandForAction:(int)anItem.tag] != nil;
		case 10:
			if (![pointerPosition belongsTo:readingSequence]) return NO;
			anItem.title = [self isBookmarkedPage:pointerPosition.index + 1] ?
				NSLocalizedString(@"Remove Bookmark", @"") : NSLocalizedString(@"Add Bookmark", @"");
			break;
		case 15: case 16:
			anItem.tag = right ? 15 : 16;
			return [pointerPosition belongsTo:readingSequence];
		case 17:
			anItem.title = timer ? NSLocalizedString(@"Stop Slideshow", @"") : NSLocalizedString(@"Start Slideshow", @"");
			break;
		case 22:
			return [pointerPosition belongsTo:readingSequence];
	}
	return YES;
}

- (void)applyBookmarkEdits:(NSDictionary *)edited original:(NSDictionary *)original
{
	if (self.activeGrid) return;
	NSString *currentKey = nil;
	if (currentBookPath) [self bookSettingsAtPath:currentBookPath key:&currentKey loader:imageLoader];
	BOOL conflict = NO;
	for (NSString *key in original) {
		NSArray *before = original[key][@"bookmarks"];
		NSArray *after = edited[key][@"bookmarks"];
		if (!before || [before isEqual:after]) continue;
		if ([key isEqual:currentKey]) after = [self searchBookmarksForSaving:after];
		if (![self.bookRecords replaceBookmarks:after basedOn:[COBookmarkRevision revisionOfRecord:original[key]]
			forKey:key reference:nil]) conflict = YES;
		if ([key isEqual:currentKey]) [self reloadBookmarksFromRecord:[defaults dictionaryForKey:@"BookSettings"][key]];
	}
	if (conflict) [self setInfoString:NSLocalizedString(@"Bookmarks changed. Check the updated list.", @"")];
}

- (void)removeBookmarkPageItems
{
	for (NSMenuItem *item in bookmarkMenuItem.itemArray) {
		if (item.action == @selector(goBookmark:)) [bookmarkMenuItem removeItem:item];
	}
}

- (NSUndoManager *)bookmarkUndoManager
{
	if (!bookmarkUndoManager) {
		bookmarkUndoManager = [NSUndoManager new];
		bookmarkUndoManager.groupsByEvent = NO;
	}
	return bookmarkUndoManager;
}

- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)sender
{
	return sender == window && !self.activeGrid ? self.bookmarkUndoManager : nil;
}

- (void)setBookmarkMenu
{
	[exploration projectBookmarksFrom:self];
	[self refreshShortcutGuide];
	if (![window isVisible]) {
		return;
	}
	
	[self removeBookmarkPageItems];
	
	for (NSDictionary *mark in self.displayContext.bookmarkArray) {
		NSMenuItem *menuItem = [[[NSMenuItem alloc] initWithTitle:mark[@"name"]
			action:@selector(goBookmark:) keyEquivalent:@""] autorelease];
		menuItem.target = self;
		menuItem.representedObject = mark;
		[bookmarkMenuItem addItem:menuItem];
	}
}


- (void)installSiblingOrder:(COSiblingOrder *)order
{
	NSArray *paths = order.paths;
	BOOL reuse = paths == siblingOrder.paths;
	[siblingOrder release];
	siblingOrder = [order retain];
	[self refreshShortcutGuide];
	if (!reuse) {
		[lastSameFolderMenuUpdate release];
		lastSameFolderMenuUpdate = [[NSDate date] retain];
	}
	if (!openSameFolderMenuItem) return;
	// The thumbnail panel may already hold this menu while discovery finishes.
	NSMenu *menu = openSameFolderMenuItem.submenu ?: [[[NSMenu alloc] init] autorelease];
	if (reuse && [[menu.itemArray valueForKey:@"representedObject"] isEqualToArray:order.paths]) {
		for (NSInteger i = 0; i < menu.numberOfItems; ++i)
			[menu itemAtIndex:i].state = i == order.current;
		return;
	}
	[menu removeAllItems];
	menu.autoenablesItems = NO;
	COSearchRoute *route = self.navigationRoute;
	for (NSString *path in order.paths) {
		NSString *title = [route isVolumeRoot:self.navigationSequence.loader] ? [route.results nameForPath:path] : path.lastPathComponent;
		NSMenuItem *item = [menu addItemWithTitle:title action:@selector(openFromSameDir:) keyEquivalent:@""];
		item.target = self;
		item.representedObject = path;
		item.state = menu.numberOfItems - 1 == order.current;
	}
	if (openSameFolderMenuItem.submenu != menu) openSameFolderMenuItem.submenu = menu;
}

- (void)setSameFolderMenu
{
	[self setSameFolderMenu:NO];
}

- (void)cancelSiblingScan
{
	[siblingScan cancel];
	[siblingScan release];
	siblingScan = nil;
}

- (void)invalidateSiblingMenu
{
	[self cancelSiblingScan];
	[siblingOrder release];
	siblingOrder = nil;
	[openSameFolderMenuItem.submenu removeAllItems];
	[self refreshShortcutGuide];
}

// A recursive reader can show a chapter several levels below its root.
// Never climb beyond the opened volume, or out of an unrelated listing.
- (NSArray *)siblingLevelsForSequence:(COReadingSequence *)source
{
	NSString *child = source.root;
	if (!child.length) return @[];
	NSMutableArray *levels = [NSMutableArray arrayWithObject:child];
	NSString *boundary = self.navigationRoute.volume;
	if (boundary && CODirectChild(boundary, child)) {
		while ((child = child.stringByDeletingLastPathComponent).length > boundary.length) [levels addObject:child];
		return levels;
	}
	if (!exploration.readingSequence || !readingSequence.recursive || !imageLoader.usesImagePages) return levels;
	NSString *volume = readingSequence.root;
	while (!COPathsEqualForHistoryLookup(child, volume)) {
		NSString *parent = child.stringByDeletingLastPathComponent;
		if (!parent.length || parent.length >= child.length) return @[source.root];
		[levels addObject:parent];
		child = parent;
	}
	return levels;
}

- (void)setSameFolderMenu:(BOOL)force
{
	COReadingSequence *source = self.navigationSequence;
	COSearchRoute *route = self.navigationRoute;
	if (source.loader.searchResults || [route isVolumeRoot:source.loader]) {
		[self cancelSiblingScan];
		[self installSiblingOrder:[[[COSiblingOrder alloc] initWithSearchRoute:route] autorelease]];
		[self openPendingSiblingIfReady];
		return;
	}
	NSString *parent = source.root.stringByDeletingLastPathComponent;
	if (!COPathsEqualForHistoryLookup(parentOrder.path, parent)) {
		[parentOrder release];
		parentOrder = parent ? [[self folderOrderForPath:parent] retain] : nil;
	}
	NSArray *levels = [self siblingLevelsForSequence:source];
	if (!smartQuery && !route && !force && levels.count == 1 && COPathsEqualForHistoryLookup(siblingOrder.paths.firstObject.stringByDeletingLastPathComponent, parent)) {
		[self cancelSiblingScan];
		[self installSiblingOrder:[[[COSiblingOrder alloc] initWithPaths:siblingOrder.paths currentPath:source.root] autorelease]];
		return;
	}
	COSiblingOrder *cached = force || smartQuery || route ? nil : [[siblingOrder retain] autorelease];
	[self invalidateSiblingMenu];
	if (!source || (!openSameFolderMenuItem && !siblingMove)) return;
	if (!openSameFolderMenuItem.submenu && openSameFolderMenuItem)
		openSameFolderMenuItem.submenu = [[[NSMenu alloc] init] autorelease];
	COImageLoader *loader = source.loader;
	NSMutableArray *orders = [NSMutableArray arrayWithObject:[parentOrder orderWithSmartQuery:smartQuery]];
	for (NSUInteger i = 1; i < levels.count; ++i)
		[orders addObject:[[self folderOrderForPath:[levels[i] stringByDeletingLastPathComponent]] orderWithSmartQuery:smartQuery]];
	NSArray *images = levels.count > 1 && exploration.followsReader ? readingSequence.items : nil;
	NSBlockOperation *scan = [NSBlockOperation new];
	siblingScan = scan;
	__block NSOperation *owner = scan;
	[scan addExecutionBlock:^{
		@autoreleasepool {
			COSiblingOrder *chain = route.volume && CODirectChild(route.volume, source.root) ?
				[[[COSiblingOrder alloc] initWithSearchRoute:route] autorelease] : nil;
			for (NSInteger i = (NSInteger)levels.count - 1; i >= 0; --i) {
				if (owner.cancelled) return;
				COFolderOrder *order = orders[i];
				COSiblingOrder *prior = cached;
				while (prior && !COPathsEqualForHistoryLookup(prior.paths.firstObject.stringByDeletingLastPathComponent, order.path))
					prior = prior.outer;
				NSArray *paths = prior.paths;
				if (!paths) {
					paths = i ? [loader siblingBookPathsOf:levels[i] operation:owner] : [loader siblingBookPathsForOperation:owner];
					if (owner.cancelled) return;
					paths = [order orderedPaths:paths];
				}
				chain = [order siblingOrderWithOrderedPaths:paths currentPath:levels[i] outer:chain images:images operation:owner];
				if (owner.cancelled) return;
			}
			NSOperation *completed = owner;
			[NSOperationQueue.mainQueue addOperationWithBlock:^{
				if (siblingScan != completed || !COPathsEqualForHistoryLookup(loader.filePath, self.navigationSequence.root)) return;
				[self cancelSiblingScan];
				COSiblingOrder *order = chain.outer && route.volume && route != self.navigationRoute ?
					[chain updatingSearchRoute:self.navigationRoute] : chain;
				[self installSiblingOrder:order];
				[self openPendingSiblingIfReady];
			}];
		}
	}];
	[scan setQualityOfService:NSQualityOfServiceUtility];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [scan start]; });
}

static NSString *CORecentLocation(NSDictionary *entry, NSDictionary *names)
{
	if ([entry[@"lastWasShelf"] boolValue] || entry[@"smartFolder"]) {
		NSString *path = entry[@"shelfItem"][@"temppath"];
		return path ? names[path] ?: path.lastPathComponent : nil;
	}
	NSNumber *index = [entry[@"imageFolderBook"] boolValue] ? entry[@"imageFolderPage"][@"page"] : entry[@"page"];
	if (!index) return nil;
	int page = index.intValue + 1;
	if (COReadingKindForRecord(entry) == COReadingImages) {
		NSString *item = entry[@"pageItem"][@"temppath"];
		NSString *root = [entry[@"temppath"] stringByAppendingString:@"/"];
		NSString *relative = root && [item hasPrefix:root] ? [item substringFromIndex:root.length] : item.lastPathComponent;
		return relative.length ? relative : [NSString stringWithFormat:NSLocalizedString(@"Image %i", @""), page];
	}
	return [NSString stringWithFormat:NSLocalizedString(@"Page %@", @""), @(page)];
}

- (void)setOpenRecentMenu
{
	NSMenu *menu = openRecentMenuItem.submenu;
	while (menu.numberOfItems > 2) [menu removeItemAtIndex:0];
	BOOL marked = NO;
	NSInteger index = 0;
	NSArray *history = [defaults arrayForKey:@"RecentItems"];
	NSMutableSet *paths = [NSMutableSet set];
	for (NSDictionary *entry in history) {
		if (entry[@"temppath"]) [paths addObject:entry[@"temppath"]];
		if (entry[@"smartFolder"] && entry[@"shelfItem"][@"temppath"]) [paths addObject:entry[@"shelfItem"][@"temppath"]];
	}
	NSDictionary *names = CODistinctNames(paths.allObjects, nil);
	for (NSDictionary *entry in history) {
		NSString *path = [self pathForBookEntry:entry];
		BOOL available = path.length && [NSFileManager.defaultManager fileExistsAtPath:path];
		NSString *title = available ? names[path] ?: COBookDisplayName(path) : path ?: NSLocalizedString(@"File unavailable", @"");
		NSString *location = path ? CORecentLocation(entry, names) : nil;
		if (location.length) title = [NSString stringWithFormat:@"%@  —  %@", title, location];
		NSMenuItem *item = [menu insertItemWithTitle:title action:@selector(openFromOpenRecent:) keyEquivalent:@"" atIndex:index++];
		item.target = self;
		item.representedObject = entry;
		// The first row need not be the open book after a failed reference
		// lookup or an explicit edit of the history.
		BOOL current = !marked && available && (searchRoute ? COPathsEqualForHistoryLookup(path, searchRoute.results.path) :
			entry[@"fileIdentity"] && currentBookReference[@"fileIdentity"]
			? [entry[@"fileIdentity"] isEqual:currentBookReference[@"fileIdentity"]]
			: COPathsEqualForHistoryLookup(path, currentBookPath));
		item.enabled = available && !current;
		if (current) {
			item.state = NSControlStateValueOn;
			marked = YES;
		}
	}
}

- (IBAction)clearRecent:(id)sender
{
	[self.bookRecords limitRecentsToCount:0];
	[defaults synchronize];
	[self setOpenRecentMenu];
}


#pragma mark -


- (void)setPageTextField
{
	[self refreshShortcutGuide];
	[imageView setPageString:[self pageTextFieldString]];
}

- (NSString *)readerItemNameAtIndex:(int)index
{
	NSString *item = completeMutableArray[index];
	return [imageLoader displayNameForItem:item] ?: item.lastPathComponent;
}

- (NSString *)pageTextFieldString
{
	int first = self.co_firstImagePageIndex;
	if (!numberSwitch || imageLoader.showsEmptyPlaceholder || first < 0 || nowPage > self.pageCount) return nil;
	NSString *name = [self readerItemNameAtIndex:first];
	if (!secondImage) return [NSString stringWithFormat:@"#%d/%d (%@)", nowPage, self.pageCount, name];
	NSString *other = [self readerItemNameAtIndex:first + 1];
	return [NSString stringWithFormat:@"#%d-%d/%d (%@ | %@)", first + 1, nowPage, self.pageCount,
		self.readFromLeft ? name : other, self.readFromLeft ? other : name];
}

- (IBAction)changeReadModeMenu:(NSMenuItem *)sender
{
	[self.displayActions selectReadingMode:(int)sender.tag];
}

- (IBAction)changeSortModeMenu:(NSMenuItem *)sender
{
	[self.displayActions selectSort:sender.tag];
}

- (void)changeDisplayedSort:(NSInteger)tag toggleShuffle:(BOOL)toggle
{
	id<COReadingContext> source = self.displayContext;
	if (!source.readingSequence || source.readingSequence.loader.showsEmptyPlaceholder || tag < 0 || tag > 5 || ((tag == 2 || tag == 3) && !source.canSortByDate)) return;
	if (_temporaryGridSelection && ![[self searchGridAnchor] isEqual:_temporaryGridSelection.anchor])
		self.temporaryGridSelection = nil;
	BOOL direction = tag == 4 || tag == 5;
	BOOL unshuffle = toggle && tag == 1 && source.sortMode == 1;
	int order = direction || unshuffle ? source.unshuffledSortMode : (int)tag;
	BOOL descending = direction ? tag == 5 : source.sortDescending;
	COReadingFilter *projection = [[source.readingSequence.loader.readingFilter retain] autorelease];
	COGridExploration *panel = source != self && !exploration.followsReader ? exploration : nil;
	if (projection) {
		// Sort the whole book, then map the original selection into its new order.
		int anchor = panel ? self.filterAnchor : self.readerFilterAnchor;
		NSString *item = projection.source[anchor];
		[self projectFilter:nil onGrid:panel anchor:anchor display:NO];
		if (panel) [panel sortBy:order descending:descending];
		else [self applyReaderSort:order descending:descending page:-1];
		COImageLoader *loader = source.readingSequence.loader;
		NSUInteger index = [loader.pathArray indexOfObject:item];
		COReadingFilter *next = COProjection(loader, projection.query, projection.matches);
		[self projectFilter:next onGrid:panel anchor:index == NSNotFound ? 0 : (int)index display:!panel];
		if (!panel && self.activeGrid) [self refreshSortedGrid];
	} else if (source != self && !exploration.followsReader) {
		[exploration sortBy:order descending:descending];
	} else if (unshuffle) {
		// Leaving a temporary shuffle must not pin the inherited sort as an override.
		COReadingPosition *selection = [self positionAtIndex:self.navigationPageIndex];
		[self applyReaderSort:order descending:descending page:-1];
		NSUInteger index = COIndexOfPath(completeMutableArray, _temporarySelection.item ?: selection.item);
		[self goTo:index == NSNotFound ? 0 : (int)index array:nil];
	} else {
		[self applyReaderSort:order descending:descending page:0];
	}
	if (exploration) {
		if (exploration.followsReader) [self synchronizeImageListing];
		if (order != 1 && !unshuffle)
			[self recordReadingChanges:@{@"sortMode":@(order), @"sortDescending":@(descending)} context:exploration];
		[self refreshExplorationOrder];
	}
}

- (BOOL)canGoToBookmarkPage:(int)page
{
	return page > 0 && page <= [self pageCount] && !imageLoader.showsEmptyPlaceholder;
}

- (BOOL)bookmark:(NSDictionary *)bookmark matchesPage:(int)page
{
	if (page <= 0 || [bookmark[@"page"] intValue] != page || [bookmark[@"unresolvedImagePage"] boolValue]) return NO;
	// Outside the current range a saved number remains editable, never actionable.
	return ![self canGoToBookmarkPage:page] || [readingSequence containsBookmark:bookmark];
}

- (int)pageForBookmarkMenuItem:(NSMenuItem *)item
{
	if (!item.menu || item.menu != bookmarkMenuItem) return 0;
	NSDictionary *bookmark = item.representedObject;
	id<COReadingContext> source = self.displayContext;
	if (!source.readingSequence || ![bookmark isKindOfClass:NSDictionary.class] ||
		[source.bookmarkArray indexOfObjectIdenticalTo:bookmark] == NSNotFound) return 0;
	return [source.readingSequence containsBookmark:bookmark] ? [bookmark[@"page"] intValue] : 0;
}

- (NSArray<NSDictionary *> *)availableBookmarks
{
	return imageLoader.showsEmptyPlaceholder ? @[] :
		[readingSequence availableBookmarks:bookmarkArray] ?: @[];
}

- (void)goBookmark:(id)sender
{
	[self.displayActions selectBookmarkItem:sender];
}

- (NSString *)displayedBookmarkKey
{
	COReadingSequence *sequence = self.displayContext.readingSequence;
	NSString *key = nil;
	if (sequence) [self bookSettingsAtPath:sequence.root key:&key loader:sequence.loader];
	return key;
}

- (NSArray *)bookmarkDraftForDisplayedRecord:(NSDictionary *)record
{
	COImageLoader *loader = self.displayContext.readingSequence.loader;
	if (!record[@"bookmarks"] || (loader.mode != COImageLoaderModeDirectory && !loader.searchResults)) return nil;
	return [self bookmarksForLoader:loader settings:record];
}

- (NSDictionary *)bookmarkItemForKey:(NSString *)key page:(int)page
{
	COReadingSequence *sequence = self.displayContext.readingSequence;
	if ((sequence.loader.mode != COImageLoaderModeDirectory && !sequence.loader.searchResults) || ![key isEqual:self.displayedBookmarkKey]) return nil;
	return [self shelfItemForPosition:[sequence positionAtIndex:page - 1]];
}

- (IBAction)editBookmark:(id)sender
{
	if (self.activeGrid) return;
	[self stopSlideshow];
	if (bookmarkMove) [self cancelPendingNavigation];
	[self saveCurrentBookSettingsResettingOverrides:NO];
	[bookmarkController editBookmarksSelectingKey:self.displayedBookmarkKey];
}


- (COReadingSettings)readingSettingsForCurrentBook
{
	NSMutableDictionary *overrides = [NSMutableDictionary dictionaryWithDictionary:
		[self searchFromBookSettings:currentBookPath key:NULL] ?: @{}];
	[overrides addEntriesFromDictionary:currentBookSetting];
	COFolderViewState *state = imageLoader.listsFolderItems ?
		[readingSession stateForFolder:currentBookPath reference:currentBookReference] : nil;
	return COResolveViewSettings(defaults, overrides, imageLoader, state);
}

- (void)applyReadingDefaultsResettingOverrides:(BOOL)reset
{
	BOOL changed = NO;
	if (!reset && exploration.readingSequence && !exploration.followsReader) {
		NSDictionary *record = [self bookSettingsAtPath:exploration.root key:NULL loader:exploration.readingSequence.loader];
		changed = [self applySettingsFromRecord:record toGrid:exploration];
		if (exploration.readingSequence.loader.usesDocumentPages) [self saveOverrides:nil reset:NO context:exploration];
	}
	// The layout snapshots both the item order and the actual reader
	// spread. Wait for both to adopt the new defaults before rebuilding it.
	COReadingSequence *before = [[readingSequence retain] autorelease];
	int previous = readMode;
	[self applyReaderDefaultsResettingOverrides:reset];
	if (!reset && imageLoader.usesDocumentPages) [self saveOverrides:nil reset:NO context:self];
	if (exploration.followsReader) {
		changed = [self synchronizeImageListing];
		[self publishFolderOrder:exploration];
		if (before != readingSequence && readingSequence.recursive) [self setSameFolderMenu];
	}
	if (changed || (exploration.readingSequence.listing && imageLoader.usesImagePages &&
		(previous != readMode || before != readingSequence))) {
		[self setBookmarkMenu];
		[thumController refreshReadingSettings];
	}
}

- (void)applyReaderDefaultsResettingOverrides:(BOOL)reset
{
	COReadingSettings values = reset ? COResolveReadingSettings(defaults, nil, imageLoader) : self.readingSettingsForCurrentBook;
	if (!reset && (sortMode == 1 || (sortMode == values.sortMode && sortDescending == values.descending))) {
		BOOL refresh = readMode != values.readMode || self.unshuffledSortMode != values.sortMode || sortDescending != values.descending;
		// Editing preferences while shuffled only changes the order to return to.
		if (sortMode == 1) {
			preShuffleSortMode = values.sortMode;
			[readingSession.bookShuffle useSavedOrderDescending:values.descending];
		}
		sortDescending = values.descending;
		[self applyReaderMode:values.readMode];
		if (refresh && self.displayContext == self) [thumController refreshReadingSettings];
		return;
	}

	int page = [self restorePageForCurrentDisplay];
	COReadingPosition *anchor = [self positionAtIndex:page];
	if (reset) {
		if (readingSession.bookShuffle) {
			[self endBookShuffle];
			[self setBookmarkMenu];
		}
		readingSession.imagePairings = nil;
		[marksArray removeAllObjects];
	}
	readMode = values.readMode;
	[self applyReaderSort:values.sortMode descending:values.descending page:-1];
	NSUInteger index = COIndexOfPath(completeMutableArray, _temporarySelection.item ?: anchor.item);
	[self goTo:index == NSNotFound ? MIN(page, MAX(0, self.pageCount - 1)) : (int)index array:nil];
	if (reset) {
		[self saveCurrentBookSettingsResettingOverrides:YES];
		[self setInfoString:NSLocalizedString(@"Defaults Restored", @"")];
	}
}

- (IBAction)deleteSettings:(id)sender
{
	[self.displayActions resetSettings];
}

- (void)resetDisplayedSettings
{
	if (!currentBookPath || self.awaitingFolderItems) return;
	[readingSession updateFolderSettings:nil saved:YES sequence:self.displayContext.readingSequence
		reference:[self referenceForLoader:self.displayContext.readingSequence.loader]];
	if (exploration.followsReader || (!exploration && imageLoader.usesImagePages))
		[self resetFolderListingSettings];
	if (exploration && !exploration.followsReader) {
		COImageLoader *loader = exploration.readingSequence.loader;
		COReadingSettings values = COResolveReadingSettings(defaults, nil, loader);
		exploration.readMode = values.readMode;
		[exploration sortBy:values.sortMode descending:values.descending];
		exploration.pairings = @[];
		[self saveOverrides:nil reset:YES context:exploration];
		[self refreshExplorationOrder];
		[self setInfoString:NSLocalizedString(@"Defaults Restored", @"")];
		return;
	}
	[self applyReadingDefaultsResettingOverrides:YES];
}

- (IBAction)confirmResetReadingSettings:(id)sender
{
	if (!currentBookPath) return;
	id<COViewerActions> target = self.displayActions;
	COReadingSequence *sequence = target.context.readingSequence;
	if (!sequence) return;
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"Restore Defaults?", @"");
	switch (COReadingKindForLoader(exploration.followsReader ? imageLoader : sequence.loader)) {
		case COReadingFolder: alert.informativeText = NSLocalizedString(@"Reset folder settings", @""); break;
		case COReadingImages: alert.informativeText = NSLocalizedString(@"Reset image settings", @""); break;
		default: alert.informativeText = NSLocalizedString(@"Reset book settings", @""); break;
	}
	[alert addButtonWithTitle:NSLocalizedString(@"Restore Defaults", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")].keyEquivalent = @"\e";
	if ([alert runModal] == NSAlertFirstButtonReturn) [target resetSettings];
}

#pragma mark -
// A shelf temporarily uses the whole window. Restore the reader's scroll view
// before the next book is laid out, without redisplaying the departing book.
- (void)setDisplayFitMode:(int)mode
{
	if (mode == fitScreenMode) return;
	if (mode == 0) {
		[window.contentView replaceSubview:imageView.enclosingScrollView with:imageView];
	} else if (fitScreenMode == 0) {
		NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:window.contentView.frame] autorelease];
		scroll.autoresizingMask = imageView.autoresizingMask;
		scroll.backgroundColor = window.backgroundColor;
		[imageView retain];
		[window.contentView replaceSubview:imageView with:scroll];
		scroll.documentView = imageView;
		[imageView release];
	}
	fitScreenMode = mode;
	[imageView setScreenFitMode:mode];
	[self refreshShortcutGuide];
}

- (void)changeFitMode:(int)mode message:(NSString *)message
{
	if (!self.readerActions || self.isBookShelf || fitScreenMode == mode) return;
	[self setDisplayFitMode:mode];
	if (secondImage) [self composeImage];
	else [imageView setImage:firstImage];
	if (bufferingMode == 0) [self lookaheadAndCompose];
	[imageView setInfoString:message];
}

- (IBAction)fitToScreen:(id)sender { [self changeFitMode:0 message:NSLocalizedString(@"Fit to Screen", @"")]; }
- (IBAction)fitToScreenWidth:(id)sender { [self changeFitMode:1 message:NSLocalizedString(@"Fit to Screen Width", @"")]; }
- (IBAction)fitToScreenWidthDivide:(id)sender
{
	[self changeFitMode:3 message:imageLoader.supportsSpreads ? NSLocalizedString(@"Split Spread", @"") : NSLocalizedString(@"Split Image", @"")];
}
- (IBAction)noScale:(id)sender { [self changeFitMode:2 message:NSLocalizedString(@"No Scale", @"")]; }

- (IBAction)rotateRight:(id)sender
{
	if (!self.readerActions || self.isBookShelf) return;
	rotateMode--;
	if (rotateMode < 0) {
		rotateMode = 3;
	}
	[imageView rotateRight];
}
- (IBAction)rotateLeft:(id)sender
{
	if (!self.readerActions || self.isBookShelf) return;
	rotateMode++;
	if (rotateMode > 3) {
		rotateMode = 0;
	}
	[imageView rotateLeft];
}

- (IBAction)showFilterPanel:(id)sender
{
    IKImageEditPanel *editor = [IKImageEditPanel sharedImageEditPanel];
    [editor makeKeyAndOrderFront:nil];
}

#pragma mark -


- (BOOL)isFullScreen
{
	return [window isFullScreen];
}

- (IBAction)fullscreen:(id)sender
{
	BOOL enabled = !self.isFullScreen;
	[window setFullScreen:enabled];
	if (readingQuery.length) [self updateReadingFilterUI];
	[sender setState:enabled ? NSControlStateValueOn : NSControlStateValueOff];
	[defaults setBool:enabled forKey:@"Fullscreen"];

	if (bufferingMode == 0) {
		if (secondImage) {
			[self composeImage];
			[self lookaheadAndCompose];
		} else {
			[imageView setImage:firstImage];
			[self lookaheadAndCompose];
		}
    } else {
        if (secondImage) {
            [imageView setImages:secondImage];
        } else {
            [imageView setImage:firstImage];
        }
    }
	[self co_updateSecondaryDisplayCoverWindows];
}


-(void)viewSet
{
	[imageView wheelSetting:wheelSensitivity];
	[thumController wheelSetting:wheelSensitivity];
}



- (void)windowWillClose:(NSNotification *)aNotofication
{
	[self resetSmartFilter];
	[self cancelSearch];
	[self dismissExploration];
	[documentBrowser release];
	documentBrowser = nil;
	[shortcutGuide dismiss];
	[bookmarkUndoManager removeAllActions];
	[parentPreview cancel];
	[self endKeyRepeats];
	[self cancelPendingNavigation];
	[self cancelSiblingScan];
	[siblingOrder release];
	siblingOrder = nil;
	[parentOrder release];
	parentOrder = nil;
	[readingAnchor release];
	readingAnchor = nil;
	[readingSession remember:nil];
	[self cancelViewerActivation];
	[self cancelRemoteInput];
	[imageView cancelPointerInteraction];
	[imageView cancelPageEntry];
	[self cancelWheelMove];
	[parentShelf release];
	parentShelf = nil;
	[progressIndicator stopAnimation:self];
	[self stopSlideshow];
	[[imageView accessoryView] resetTransientAccessories];
	[self co_removeSecondaryDisplayCoverWindows];
	if (imageLoader || [window isVisible]) {
		[self clearShelfCovers];
		[thumController setImageLoader:nil];
		[self removeBookmarkPageItems];
		int iA;
		for (iA=0; iA<[[openSameFolderMenuItem submenu] numberOfItems]; iA++) {
			if ([[[openSameFolderMenuItem submenu] itemAtIndex:iA] state] == NSControlStateValueOn) {
				[[[openSameFolderMenuItem submenu] itemAtIndex:iA] setState:NSControlStateValueOff];
				break;
			}
		}
		[self saveCurrentBookSelectingPath:nil];
		[archiveNavigationStack removeAllObjects];
		[self cancelInFlightLoad];
		[defaults synchronize];

		[imageView setPageString:nil];
		[NSCursor setHiddenUntilMouseMoves:NO];
		[self clearDisplayedPages];
		
		[completeMutableArray release];
		completeMutableArray = nil;
		[self setCurrentBookPath:nil];
		[searchRoute release];
		searchRoute = nil;
		self.temporarySelection = nil;
		self.temporaryGridSelection = nil;
		[readingSequence release];
		readingSequence = nil;
		[currentBookSetting removeAllObjects];
		[imageMutableArray removeAllObjects];
		[bookmarkArray removeAllObjects];
		[marksArray removeAllObjects];
		[self setOpenRecentMenu];

		[cacheArray removeAll];
		[screenCacheArray removeAll];
		if (imageLoader) {
			[imageLoader release];
			imageLoader = nil;
		}
	}
	[readingSession release];
	readingSession = nil;
}

- (void)windowDidMove:(NSNotification *)aNotification
{
	if (![window isFullScreen]) [window saveFrameUsingName:@"NormalWindow"];
	[self co_updateSecondaryDisplayCoverWindows];
}
- (void)windowDidResize:(NSNotification *)aNotification
{
	if (![window isFullScreen]) [window saveFrameUsingName:@"NormalWindow"];
}

- (void)windowDidMiniaturize:(NSNotification *)notification
{
	[imageView finishShelfMotion];
	[self co_removeSecondaryDisplayCoverWindows];
}

- (void)windowDidDeminiaturize:(NSNotification *)notification
{
	[self co_updateSecondaryDisplayCoverWindows];
}

- (void)applicationWillTerminate:(NSNotification *)notification
{
	[COPreviewCache.sharedCache invalidate];
	[parentPreview cancel];
	[parentPreview release];
	parentPreview = nil;
	[self saveCurrentBookSelectingPath:nil];
	[self co_removeSecondaryDisplayCoverWindows];
	[defaults synchronize];
}
- (void)applicationDidBecomeActive:(NSNotification *)aNotification {
	[self checkCurrentFolderUpdated];
	if (pendingViewerActivation) {
		[self scheduleBringViewerToFront];
	} else if ((window.isKeyWindow || !NSApp.keyWindow) && window.isVisible && thumController.isVisible && !NSApp.modalWindow) {
		// A panel hidden on deactivation can return above a key reader, or with no key window.
		[thumController.thumbnailWindow makeKeyWindow];
	}
	[self co_updateSecondaryDisplayCoverWindows];
}




- (void)viewDidEndLiveResize:(NSNotification *)aNotification
{
    if (bufferingMode == 0) {
        if (secondImage) {
            [self composeImage];
            [self lookaheadAndCompose];
        } else {
            [imageView setImage:firstImage];
            [self lookaheadAndCompose];
        }
    } else {
        if (secondImage) {
            [imageView setImages:secondImage];
        } else {
            [imageView setImage:firstImage];
        }
    }
}

- (void)openLink:(NSURL *)url
{
	if (openLinkMode == 2 || !url) return;
	if (openLinkMode == 0 && !COConfirm(NSLocalizedString(@"Open URL", @""),
		[NSString localizedStringWithFormat:NSLocalizedString(@"Open '%@' in default browser?", @""), url])) return;
	if (![NSWorkspace.sharedWorkspace openURL:url]) [self setInfoString:NSLocalizedString(@"Could not open the link.", @"")];
}


#pragma mark -
#pragma mark return


-(int)maxEnlargement
{
	return maxEnlargement;
}
-(int)readMode
{
	return readMode;
}

-(BOOL)readFromLeft
{
	if (readMode == 1 || readMode == 3) {
		return YES;
	} else {
		return NO;
	}
}

-(BOOL)firstImage
{
	if (secondImage) {
		return YES;
	} else {
		return NO;
	}
}
-(id)image1
{
	return firstImage;
}
-(id)image2
{
	return secondImage;
}
-(BOOL)indicator
{
	return pageBar && !imageLoader.showsEmptyPlaceholder;
}

-(float)nowPar
{
	int count = self.pageCount;
	if (!count || imageLoader.showsEmptyPlaceholder || nowPage > count) return 0;
	return (float)nowPage / count;
}

-(int)nowPage
{
	int temp;
	if (secondImage) {
		temp = nowPage;
		temp--;
	} else {
		temp = nowPage;
	}
	return temp;
}

// -imageDisplay/-returnComposeImage:and: lay a spread out using the raw
// `nowPage` ivar, not the -nowPage accessor above (which is offset by one in
// spread mode) - these mirror that same raw-ivar arithmetic so callers don't
// have to know which "nowPage" is the right one to use.
-(int)co_firstImagePageIndex
{
	return secondImage ? (nowPage - 2) : (nowPage - 1);
}

-(int)co_secondImagePageIndex
{
	return nowPage - 1;
}

-(int)pageCount
{
	return (int)[completeMutableArray count];
}

-(NSArray*)bookmarkArray
{
	return bookmarkArray;
}

- (NSMenu *)openSameFolderMenuItem
{
	return [openSameFolderMenuItem submenu];
}

- (int)sortMode
{
	return sortMode;
}

- (int)unshuffledSortMode
{
	return sortMode == 1 ? preShuffleSortMode : sortMode;
}

- (BOOL)sortDescending
{
	return sortDescending;
}

- (BOOL)canSortByDate { return imageLoader.canSortByDate; }

- (void)updateReadingMenus
{
	[self refreshShortcutGuide];
	COImageLoader *loader = exploration.followsReader ? imageLoader : self.displayContext.readingSequence.loader;
	COReadingKind kind = COReadingKindForLoader(loader);
	NSArray *titles = COReadingModes(kind);
	readingDirectionMenu.title = COReadingDirectionTitle(kind);
	NSMenu *parent = readingDirectionMenu.supermenu;
	NSInteger parentIndex = [parent indexOfItemWithSubmenu:readingDirectionMenu];
	if (parentIndex >= 0 && parentIndex < parent.numberOfItems) [parent itemAtIndex:parentIndex].title = readingDirectionMenu.title;
	for (NSMenuItem *item in readingDirectionMenu.itemArray) {
		item.hidden = item.tag >= (NSInteger)titles.count;
		if (!item.hidden) item.title = titles[item.tag];
	}
	// A file can participate in a spread and still have its own dates.
	for (NSMenuItem *item in readingSortMenu.itemArray) {
		if (item.tag == 4) {
			item.title = loader.canSortByDate ? NSLocalizedString(@"Ascending", @"") : NSLocalizedString(@"Page Order (Ascending)", @"");
			continue;
		}
		if (item.tag == 5) {
			item.title = loader.canSortByDate ? NSLocalizedString(@"Descending", @"") : NSLocalizedString(@"Page Order (Descending)", @"");
			break;
		}
		item.hidden = !loader.canSortByDate;
	}
}

- (int)openLinkMode
{
	return openLinkMode;
}


#pragma mark -


#pragma mark Alias
- (void)setCurrentBookPath:(NSString *)path
{
	[lastReadingLocation release];
	lastReadingLocation = nil;
	[path retain];
	[currentBookPath release];
	[currentBookName release];
	[currentBookReference release];
	preservedCoverPage = 0;
	currentBookPath = path;
	currentBookName = [[self displayNameForBookAtPath:path] retain];
	currentBookReference = [[self bookReferenceForPath:path] retain];
}

- (NSDictionary *)bookReferenceForPath:(NSString *)path
{
	NSData *alias = [self aliasDataFromPath:path];
	if (!alias) return nil;
	NSMutableDictionary *reference = [NSMutableDictionary dictionaryWithObjectsAndKeys:
		alias, @"alias", COPathForHistoryLookup(path), @"temppath", nil];
	if (COIsRegularSavedSearch(path)) reference[@"smartFolder"] = @YES;
	else reference[@"fileIdentity"] = COBookFileIdentity(path);
	return reference;
}

- (NSString *)pathForBookEntry:(NSDictionary *)entry
{
	if (![entry isKindOfClass:NSDictionary.class]) return nil;
	NSString *search = entry[@"temppath"];
	if (COIsSavedSearchPath(search) && (entry[@"smartFolder"] || ![self isDirectoryAtPath:search]))
		return COIsRegularSavedSearch(search) ? search : nil;
	NSString *path = [self pathFromAliasData:entry[@"alias"]];
	NSDictionary *identity = entry[@"fileIdentity"];
	if (!path || !identity) return path;
	NSString *stored = entry[@"temppath"];
	if (![identity isKindOfClass:NSDictionary.class] || (stored && ![stored isKindOfClass:NSString.class])) return nil;
	if (stored.isAbsolutePath && ![stored isEqual:path] &&
		COPathsEqualForHistoryLookup(stored.lastPathComponent, path.lastPathComponent) &&
		COPathsEqualForHistoryLookup(stored.stringByDeletingLastPathComponent.stringByStandardizingPath,
			path.stringByDeletingLastPathComponent.stringByStandardizingPath)) path = stored;
	if ([identity isEqual:COBookFileIdentity(path)]) return path;
	NSString *renamed = CORenamedBookPath(entry);
	if (renamed) return renamed;
	// Never adopt a replacement at the original name. A missing leaf can
	// still be used for confirmed recovery or checked by settings cleanup.
	struct stat info;
	return lstat(path.fileSystemRepresentation, &info) < 0 && errno == ENOENT ? path : nil;
}

- (NSString *)pathFromAliasData:(NSData *)data
{
	return COBookReferencePath(data);
}

- (NSData *)aliasDataFromPath:(NSString *)path
{
	return COBookReferenceData(path);
}

#pragma mark searchFrom

- (BOOL)bookEntry:(NSDictionary *)entry matchesPath:(NSString *)path loader:(COImageLoader *)loader
{
	return [self bookEntry:entry matchesPath:path identity:[self currentIdentityForPath:path loader:loader]];
}

- (NSDictionary *)currentIdentityForPath:(NSString *)path loader:(COImageLoader *)loader
{
	if (!loader || ![loader.filePath isEqual:path]) return nil;
	return [self referenceForLoader:loader][@"fileIdentity"];
}

- (BOOL)bookEntry:(NSDictionary *)entry matchesPath:(NSString *)path identity:(NSDictionary *)currentIdentity
{
	if (COIsRegularSavedSearch(path)) return COPathsEqualForHistoryLookup(entry[@"temppath"], path);
	NSDictionary *identity = entry[@"fileIdentity"];
	// The outgoing loader still owns its original identity after a rename.
	// A new loader at the same path must resolve its own settings and history.
	if (identity && currentIdentity) {
		if (![identity isEqual:currentIdentity]) return NO;
		if (COPathsEqualForHistoryLookup(entry[@"temppath"], path)) return YES;
	}
	NSString *resolved = [self pathForBookEntry:entry];
	return COPathsEqualForHistoryLookup(resolved, path) ||
		COPathsEqualForHistoryLookup(resolved.stringByStandardizingPath, path.stringByStandardizingPath);
}

- (NSDictionary *)bookEntry:(NSDictionary *)entry updatedForPath:(NSString *)path
{
	if (COPathsEqualForHistoryLookup(entry[@"temppath"], path)) return entry;
	NSMutableDictionary *updated = [NSMutableDictionary dictionaryWithDictionary:entry];
	updated[@"temppath"] = COPathForHistoryLookup(path);
	return updated;
}

// Lookup is also used while a different book is still on screen. Do not
// repair stale aliases or change recents until the move is accepted.
- (NSDictionary *)bookSettingsAtPath:(NSString *)path key:(NSString **)key loader:(COImageLoader *)loader
{
	return [self bookSettingsAtPath:path key:key loader:loader recursive:readSubFolder
		identity:[self currentIdentityForPath:path loader:loader]];
}

- (NSDictionary *)bookSettingsAtPath:(NSString *)path key:(NSString **)key loader:(COImageLoader *)loader
						  recursive:(BOOL)recursive identity:(NSDictionary *)identity
{
	NSDictionary *books = [defaults dictionaryForKey:@"BookSettings"];
	if (key) *key = nil;
	for (int pass = 0; pass < 2; pass++) {
		for (NSString *name in books) {
			NSDictionary *book = books[name];
			if (loader ? ![COReadingSequence settings:book matchLoader:loader defaultRecursive:recursive] :
				(book[@"imageFolderBook"] || book[@"photoSequence"] || book[@"shelfReadSubFolder"] ||
				 (book[@"directoryRecursive"] && [book[@"directoryRecursive"] boolValue] != recursive))) continue;
			if (COPathsEqualForHistoryLookup(book[@"temppath"], path) != (pass == 0)) continue;
			if (![self bookEntry:book matchesPath:path identity:identity]) continue;
			if (key) *key = name;
			return book;
		}
	}
	return nil;
}

- (id)searchFromBookSettings:(NSString *)path key:(NSString **)key
{
	COImageLoader *loader = [path isEqualToString:currentBookPath] ? imageLoader : nil;
	NSDictionary *book = [self bookSettingsAtPath:path key:key loader:loader];
	return book ? [self bookEntry:book updatedForPath:path] : nil;
}

- (NSDictionary *)historyEntry:(NSString *)list path:(NSString *)path loader:(COImageLoader *)loader index:(int *)index
{
	NSArray *items = [defaults arrayForKey:list];
	if (index) *index = -1;
	for (int pass = 0; pass < 2; pass++) {
		for (NSUInteger i = 0; i < items.count; i++) {
			NSDictionary *entry = items[i];
			if (COPathsEqualForHistoryLookup(entry[@"temppath"], path) != (pass == 0)) continue;
			if (![self bookEntry:entry matchesPath:path loader:loader]) continue;
			if (index) *index = (int)i;
			return entry;
		}
	}
	return nil;
}

- (id)searchHistory:(NSString *)list path:(NSString *)path index:(int *)index
{
	NSDictionary *entry = [self historyEntry:list path:path loader:imageLoader index:index];
	return entry ? [self bookEntry:entry updatedForPath:path] : nil;
}

- (id)searchFromRecentItems:(NSString *)path index:(int *)index
{
	return [self searchHistory:@"RecentItems" path:path index:index];
}

- (id)searchFromLastPages:(NSString *)path index:(int *)index
{
	return [self searchHistory:@"LastPages" path:path index:index];
}

- (COBookPresentation *)presentationForLoader:(COImageLoader *)loader overrides:(NSDictionary *)overrides
{
	NSString *path = loader.filePath, *key = nil, *recovery = nil;
	NSDictionary *settings = [self bookSettingsAtPath:path key:&key loader:loader];
	if (overrides.count) {
		NSMutableDictionary *effective = [NSMutableDictionary dictionaryWithDictionary:settings ?: self.referenceForCurrentSettings];
		[effective addEntriesFromDictionary:overrides];
		if (!settings) effective[COPagesListFoldersKey] = @YES;
		settings = effective;
	}
	if (!settings && !loader.searchResults) {
		NSDictionary *books = [defaults dictionaryForKey:@"BookSettings"];
		for (NSString *name in books) {
			NSDictionary *saved = books[name];
			if (![COReadingSequence settings:saved matchLoader:loader defaultRecursive:readSubFolder]) continue;
			if (saved[@"temppath"] && !COPathsEqualForHistoryLookup([saved[@"temppath"] lastPathComponent], path.lastPathComponent)) continue;
			NSString *previous = [self pathForBookEntry:saved];
			if (!COPathsEqualForHistoryLookup(previous.lastPathComponent, path.lastPathComponent) ||
				[NSFileManager.defaultManager fileExistsAtPath:previous]) continue;

			if (!COConfirm(NSLocalizedString(@"Setting is not found", @""), [NSString localizedStringWithFormat:
				NSLocalizedString(@"Setting of %@ is not found.\nDo you want to use a setting of %@ ?", @""), path, previous])) continue;
			NSDictionary *latest = [defaults dictionaryForKey:@"BookSettings"][name];
			if (![[self pathForBookEntry:latest] isEqual:previous] ||
				[NSFileManager.defaultManager fileExistsAtPath:previous]) continue;
			key = name;
			settings = latest;
			recovery = previous;
			break;
		}
	}
	return [self presentationForLoader:loader settings:settings key:key recovery:recovery];
}

- (COBookPresentation *)presentationForLoader:(COImageLoader *)loader settings:(NSDictionary *)settings
										 key:(NSString *)key recovery:(NSString *)recovery
{
	NSString *path = loader.filePath;
	NSDictionary *reference = loader == imageLoader ? currentBookReference : nil;
	COFolderViewState *state = loader.listsFolderItems ?
		[readingSession stateForFolder:path reference:reference] : nil;
	COBookPresentation *presentation = [[[COBookPresentation alloc] initWithLoader:loader settings:settings
		defaults:defaults folderState:state] autorelease];
	if (recovery || COBookReferenceIsLegacy(settings[@"alias"]) || !COPathsEqualForHistoryLookup(settings[@"temppath"], path))
		presentation.settingsKeyToRepair = key;
	presentation.recoveryPath = recovery;
	return presentation;
}

- (void)commitSettingsForPresentation:(COBookPresentation *)presentation
{
	NSString *name = presentation.settingsKeyToRepair;
	if (!name || !currentBookReference) return;
	if (![self.bookRecords repairReference:currentBookReference forKey:name fromRecord:presentation.settings]) return;
	if (!presentation.recoveryPath) return;
	for (NSString *list in @[@"LastPages", @"RecentItems"]) {
		int index;
		NSDictionary *entry = [self historyEntry:list path:presentation.recoveryPath loader:nil index:&index];
		if (entry) [self.bookRecords repairHistoryReference:currentBookReference inList:list atIndex:index fromRecord:entry];
	}
}
@end

@implementation COBoundViewerActions {
	__weak Controller *_controller;
	__weak ThumbnailController *_grid;
	__weak FullImagePanel *_original;
	NSUInteger _originalGeneration;
	__weak id<COReadingContext> _context;
	__weak COReadingSequence *_sequence;
	BOOL _hadSequence;
	NSUInteger _generation;
	int _restorePage;
}

- (instancetype)initWithController:(Controller *)controller grid:(ThumbnailController *)grid original:(FullImagePanel *)panel
{
	if ((self = [super init])) {
		_controller = controller;
		_grid = grid;
		_original = panel;
		_surface = grid ? COInputThumbnails : panel ? COInputOriginal : COInputReader;
		if (panel) _originalGeneration = [controller generationForOriginalPanel:panel];
		_generation = controller.inputGeneration;
		_context = controller.displayContext;
		_sequence = _context.readingSequence;
		_hadSequence = _sequence != nil;
		if (_surface == COInputReader) _restorePage = controller.restorePageForCurrentDisplay;
	}
	return self;
}

// A view can be reused for the same book, and a sort can replace the
// sequence without replacing its owner. Check both before every operation.
- (Controller *)currentController
{
	Controller *controller = _controller;
	ThumbnailController *grid = controller.activeGrid;
	if (!controller || (grid != nil) != (_surface == COInputThumbnails) ||
		(_surface == COInputOriginal && _originalGeneration != [controller generationForOriginalPanel:_original]) ||
		grid != _grid || controller.inputGeneration != _generation || (_hadSequence && !_sequence) ||
		controller.displayContext != _context || _context.readingSequence != _sequence) return nil;
	return controller;
}

- (BOOL)isCurrent { return self.currentController != nil; }
- (id<COReadingContext>)context { return self.currentController.displayContext; }

- (COViewerCommand *)commandForAction:(int)action
{
	return [self.currentController commandForAction:action];
}

- (BOOL)performAction:(int)action repeating:(BOOL)repeating
{
	return [self performAction:action binding:nil slideshow:NO repeating:repeating];
}

- (BOOL)performAction:(int)action binding:(NSDictionary *)binding slideshow:(BOOL)slideshow repeating:(BOOL)repeating
{
	Controller *controller = self.currentController;
	COViewerCommand *command = [controller commandForAction:action];
	if (command.state == COCommandUnavailable) return NO;
	ThumbnailController *grid = _grid;
	action = command.action;
	if (grid && repeating && (action == 18 || action == 19 || action == 45 || action == 47 || COIsBookNavigation(action))) return NO;
	if (grid && action != 18 && controller.awaitingFolderItems) {
		if (repeating || action == COViewerOpenSelectedItem) return NO;
		BOOL counted = action == COViewerNextFolder || action == COViewerPreviousFolder;
		return [grid deferAction:counted ? action : 0 untilListed:^(ThumbnailController *listed) {
			[listed performGridAction:action repeating:NO];
		}];
	}
	if (COIsBookNavigation(action)) {
		BOOL accepted = [controller performNavigationCommand:command];
		if (accepted && grid && action == COViewerOpenSelectedItem && command.position.sequence.listing && !command.position.cover)
			[grid.thumbnailWindow performClose:grid];
		return accepted;
	}
	switch (action) {
		case 19: [self cycleReadingMode]; break;
		case 45: [self cycleSort]; break;
		case 47: [self shuffle]; break;
		default:
			if (grid) [grid performGridCommand:command repeating:repeating];
			else [controller performReaderCommand:command binding:binding slideshow:slideshow];
			break;
	}
	return YES;
}

- (void)performMouseAction:(int)mouse binding:(NSDictionary *)binding forward:(BOOL)forward primaryClick:(BOOL)primary
				  position:(COReadingPosition *)position
{
	Controller *controller = self.currentController;
	if (!controller) return;
	if (_surface == COInputReader) {
		if (mouse == 59) { [controller co_performContextMenu]; return; }
		if (mouse == 27 || mouse == 30 || mouse == 54) {
			if (![position belongsTo:_sequence]) return;
			if (mouse == 27) [controller showOriginal:position onRight:!forward];
			if (mouse == 30) [controller revealPosition:position];
			if (mouse == 54) [controller trashPosition:position];
			return;
		}
		if (controller.isBookShelf && mouse == COMouseOpenSelectedItem) {
			[self openReaderPosition:position];
			return;
		}
		if (controller.isBookShelf && mouse == 0 && primary) {
			if (![position belongsTo:_sequence]) return;
			int step = position.index - controller.co_firstImagePageIndex;
			if (step && ![controller stepShelfBy:step scrollToEnd:NO]) [controller goTo:position.index array:nil];
			return;
		}
	}
	int action = [ViewerActionResolver viewerActionForMouse:mouse forward:forward];
	if (action >= 0) [self performAction:action binding:binding slideshow:NO repeating:NO];
}

- (void)performContextAction:(int)action position:(COReadingPosition *)position slideshow:(BOOL)slideshow
{
	Controller *controller = self.currentController;
	if (!controller || _surface != COInputReader) return;
	[controller collectReadyPages];
	if (!self.current) return;
	switch (action) {
		case 10:
			if (![position belongsTo:_sequence]) return;
			if ([controller isBookmarkedPage:position.index + 1]) [controller removeBookmarkAtPosition:position];
			else [controller addBookmarkAtPosition:position];
			break;
		case 15: case 16: [controller showOriginal:position onRight:action == 15]; break;
		case 22: [controller revealPosition:position]; break;
		default: [self performAction:action binding:nil slideshow:slideshow repeating:NO]; break;
	}
}

- (void)moveOriginalForward:(BOOL)forward
{
	if (_surface != COInputOriginal) return;
	if (forward) [self.currentController nextOriginal];
	else [self.currentController prevOriginal];
}

- (void)cancelOrClose
{
	Controller *controller = self.currentController;
	if (!controller || _surface != COInputReader || [controller dismissReaderEntry]) return;
	[self performAction:46 repeating:NO];
}

- (void)jumpToFraction:(float)fraction
{
	if (_surface == COInputReader) [self.currentController goToPar:fraction];
}

- (BOOL)openReaderPosition:(COReadingPosition *)position
{
	Controller *controller = self.currentController;
	if (!controller || _surface != COInputReader || ![position belongsTo:_sequence]) return NO;
	return [controller openPosition:position restorePage:controller.isBookShelf ? position.index : _restorePage];
}

- (void)selectReadingMode:(int)mode { [self.currentController changeDisplayedReadMode:mode]; }
- (void)selectSort:(NSInteger)tag { [self.currentController changeDisplayedSort:tag toggleShuffle:YES]; }
- (void)resetSettings { [self.currentController resetDisplayedSettings]; }
- (void)shuffle { [self.currentController changeDisplayedSort:1 toggleShuffle:NO]; }

- (void)selectBookmarkItem:(NSMenuItem *)item
{
	Controller *controller = self.currentController;
	int page = [controller pageForBookmarkMenuItem:item];
	if (!page) return;
	[controller stopSlideshow];
	if (_surface == COInputThumbnails) [_grid refreshGridAtPage:page];
	else {
		[controller goTo:page - 1 array:nil];
		[controller setInfoString:item.title];
	}
}

- (void)selectSiblingItem:(NSMenuItem *)item
{
	Controller *controller = self.currentController;
	if (!controller || !item.menu || item.menu != controller.openSameFolderMenuItem) return;
	NSString *path = item.representedObject;
	if (![path isKindOfClass:NSString.class] || !path.length || COPathsEqualForHistoryLookup(path, controller.navigationSequence.root)) return;
	// Discovery replaces the provisional sequence. Carry the accepted path
	// into that panel's first grid, without carrying over the old selection.
	if ([_grid deferMoveUntilListed:^(ThumbnailController *listed) {
		if ([controller actionsForGrid:listed]) [controller openSiblingPath:path move:nil];
	}]) return;
	[controller openSiblingPath:path move:nil];
}

- (void)cycleReadingMode
{
	Controller *controller = self.currentController;
	if (_surface == COInputReader) [controller collectReadyPages];
	[controller cycleDisplayedReadMode];
}

- (void)cycleSort
{
	id<COReadingContext> source = self.context;
	int mode = [ViewerSortModeTransition nextWithCurrent:source.sortMode canSortByDate:source.canSortByDate];
	[self.currentController changeDisplayedSort:mode toggleShuffle:NO];
}

- (COReadingStep)stepFromRange:(NSRange)range count:(int)count forward:(BOOL)forward
{
	Controller *controller = self.currentController;
	if (_surface != COInputThumbnails || !controller) return (COReadingStep){ .kind = COStay };
	return [controller stepFromRange:range count:count forward:forward];
}

- (void)crossBoundary:(COReadingStep)step
{
	if (_surface == COInputThumbnails) [self.currentController crossBoundary:step from:_surface scrollToEnd:NO];
}

// Grid positions are capabilities for the actual cells, not just indexes
// in the right book. A new grid may display the same page again later.
- (COThumbnailCell *)currentCellForPosition:(COReadingPosition *)position
{
	if (!self.current || ![position belongsTo:_sequence]) return nil;
	return [_grid cellForPosition:position];
}

- (BOOL)readPosition:(COReadingPosition *)position
{
	COThumbnailCell *cell = [self currentCellForPosition:position];
	if (!cell || cell.position != position) return NO;
	return [self.currentController readThumbnail:position pairedWith:cell.pairedPosition];
}

- (BOOL)openPosition:(COReadingPosition *)position
{
	if (![self currentCellForPosition:position]) return NO;
	return [self.currentController openPosition:position restorePage:position.index];
}

- (void)revealPosition:(COReadingPosition *)position
{
	if ([self currentCellForPosition:position]) [self.currentController revealPosition:position];
}

- (void)toggleSpreadAtPosition:(COReadingPosition *)position
{
	COThumbnailCell *cell = [self currentCellForPosition:position];
	Controller *controller = self.currentController;
	if (!cell || cell.position.displayedFileHasChanged ||
		cell.pairedPosition.displayedFileHasChanged) return;
	int page = [_grid pairingPageForCell:cell];
	if (page && position == cell.pairedPosition) ++page;
	if (page) [controller changeThumbnailPairingAtPage:page paired:!cell.paired];
}
@end

@implementation Controller (FolderUpdates)
- (void)checkCurrentFolderUpdated
{
	if (self.navigationRoute || changeCurrentFolderMode == 2 || !currentBookPath || !currentBookReference) return;
	NSString *bookPath = [[currentBookPath copy] autorelease];
	NSDictionary *reference = [[currentBookReference copy] autorelease];
	NSDate *lastUpdate = [[lastSameFolderMenuUpdate copy] autorelease];
	COReadingSequence *sequence = readingSequence;
	NSString *oldSuperPath = [bookPath stringByDeletingLastPathComponent];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		NSString *tmpCurrentPath = [self pathForBookEntry:reference];
		if (!tmpCurrentPath.isAbsolutePath) return;
		NSString *superPath = [tmpCurrentPath stringByDeletingLastPathComponent];
		BOOL moved = ![oldSuperPath isEqualToString:superPath];
		BOOL modified = NO;
		if (!moved) {
			NSDate *updateDate = [[[NSFileManager defaultManager] attributesOfItemAtPath:[superPath stringByResolvingSymlinksInPath] error:nil] fileModificationDate];
			modified = [lastUpdate compare:updateDate] == NSOrderedAscending;
		}
		if (!moved && !modified) return;
		[NSOperationQueue.mainQueue addOperationWithBlock:^{
			if (readingSequence != sequence || ![currentBookPath isEqualToString:bookPath]) return;
			BOOL updateMenu = modified;
			if (moved) {
				BOOL follow = changeCurrentFolderMode != 0 || COConfirm(NSLocalizedString(@"Change current folder", @""),
					NSLocalizedString(@"The current opening book was moved. Are you sure you want to change current folder?", @""));
				if (readingSequence != sequence || ![currentBookPath isEqualToString:bookPath]) return;
				if (follow) {
					updateMenu = YES;
				} else {
					for (NSMenuItem *object in openSameFolderMenuItem.submenu.itemArray) {
						if (object.state == NSControlStateValueOn) {
							object.enabled = NO;
							break;
						}
					}
				}
			}
			if (updateMenu) [self setSameFolderMenu:YES];
		}];
	});
}

@end
