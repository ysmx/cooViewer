#import "Controller.h"
#import "cooViewer-Swift.h"
#import "CustomWindow.h"
#import "BookmarkController.h"
#import "CustomImageView.h"
#import "AccessoryView.h"
#import "COFolderPreview.h"
#import "COShelfCache.h"
#import "COParentPreview.h"
#import "COPositionKeyboard.h"
#import "FullImagePanel.h"
#import "FullImageView.h"
#import "ThumbnailController.h"
#import "PreferenceController.h"
#include <sys/fsgetpath.h>
#include <sys/mount.h>
#include <sys/stat.h>

static BOOL COCanPair(NSSize originalSize, int page, BOOL previous, NSArray *marksArray, int singleSetting);
static NSImage *COComposeSpread(NSImage *image1, NSImage *image2, NSRect fullscreenRect,
	int fitScreenMode, int maxEnlargement, int interpolation, int readMode);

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
	NSUInteger index = [paths indexOfObject:path];
	if (index != NSNotFound) return index;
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
	if (!folder.length || statfs(folder.fileSystemRepresentation, &volume) != 0 || !(volume.f_flags & MNT_LOCAL)) return nil;

	char buffer[PATH_MAX];
	if (fsgetpath(buffer, sizeof(buffer), &volume.f_fsid, [identity[@"file"] unsignedLongLongValue]) <= 0) return nil;
	NSString *candidate = [NSFileManager.defaultManager stringWithFileSystemRepresentation:buffer length:strlen(buffer)];
	// A move to another directory still uses the existing alias / confirmation flow.
	if (!COPathsEqualForHistoryLookup(candidate.stringByDeletingLastPathComponent.stringByStandardizingPath,
									 folder.stringByStandardizingPath)) return nil;
	return [identity isEqual:COBookFileIdentity(candidate)] ? candidate : nil;
}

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
	COBookmarkMove *bookmarkMove;
	COPositionKeyboard *positionKeyboard;
	BOOL shortcutRefreshPending;
}
- (void)clearShelfCovers;
- (COBookPresentation *)presentationForLoader:(COImageLoader *)loader;
- (COBookPresentation *)presentationForLoader:(COImageLoader *)loader settings:(NSDictionary *)settings
										 key:(NSString *)key recovery:(NSString *)recovery;
- (void)commitSettingsForPresentation:(COBookPresentation *)presentation;
- (NSDictionary *)historyEntry:(NSString *)list path:(NSString *)path index:(int *)index;
- (void)openPageLoadDidFinish:(NSDictionary *)loadInfo;
- (NSRange)rangeForLocation:(COReadingLocation *)location loader:(COImageLoader *)loader relocating:(BOOL)relocate;
- (void)applyLayoutSettings;
- (void)offerShortcutChanges;
- (void)configureShortcutGuide;
- (COReadingSettings)readingSettingsForCurrentBook;
- (void)applyReadingDefaultsResettingOverrides:(BOOL)reset;
- (void)updateReadingLocation;
- (void)setDisplayFitMode:(int)mode;
- (void)setCurrentBookPath:(NSString *)path;
- (BOOL)co_sortModeSupportsDescending:(int)mode;
- (BOOL)co_syncSecondaryDisplayBackground;
- (NSColor *)co_viewBackgroundColor;
- (NSColor *)co_effectiveSecondaryDisplayColor;
- (BOOL)co_shouldShowSecondaryDisplayCover;
- (void)co_removeSecondaryDisplayCoverWindows;
- (void)co_updateSecondaryDisplayCoverWindows;
- (void)co_applicationDidChangeScreenParameters:(NSNotification *)notification;
@end

@implementation Controller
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
	NSData *data = [defaults dataForKey:@"ViewBackGroundColor"];
	NSColor *color = data.length ? [NSUnarchiver unarchiveObjectWithData:data] : nil;
	return color ?: NSColor.blackColor;
}

- (NSColor *)co_effectiveSecondaryDisplayColor
{
	if ([self co_syncSecondaryDisplayBackground]) {
		return [[self co_viewBackgroundColor] colorUsingColorSpaceName:NSDeviceRGBColorSpace] ?: NSColor.blackColor;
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

	primaryScreen = [window screen];
	if (primaryScreen == nil) {
		primaryScreen = [NSScreen mainScreen];
	}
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

- (void)bringViewerToFront
{
	if (!pendingViewerActivation || window == nil) {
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
	[window orderFrontRegardless];
	[window makeKeyAndOrderFront:self];
	[window makeMainWindow];
	[window makeKeyWindow];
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
static NSMutableArray *COCommonKeys(NSUserDefaults *settings)
{
	NSMutableArray *bindings = [[settings arrayForKey:@"KeyArray"] mutableCopy];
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
	
	[PreferenceController installMissingKeyArraysInDefaults:defaults];
	keyArray = [COCommonKeys(defaults) retain];
	keyArrayMode2 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArrayMode2"]];
	keyArrayMode3 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArrayMode3"]];
	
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
	 if (![defaults dictionaryForKey:@"BookSettings"]) {
		 [defaults setObject:[NSMutableDictionary dictionary] forKey:@"BookSettings"];
	 }
	 //bookSettings = [[NSMutableDictionary dictionaryWithDictionary:[defaults dictionaryForKey:@"BookSettings"]] retain];
	 if (![defaults arrayForKey:@"RecentItems"]) {
		 [defaults setObject:[NSMutableArray array] forKey:@"RecentItems"];
	 }
	 //recentItems = [[NSMutableArray arrayWithArray:[defaults arrayForKey:@"BookSettings"]] retain];
		 
	 
	interpolation = (int)[defaults integerForKey:@"Interpolation"];
	[imageView setInterpolation:interpolation];
	[defaults setInteger:interpolation forKey:@"Interpolation"];
    BOOL useCalayer = [defaults boolForKey:@"UseCALayer"];
    [imageView setUseCalayer:useCalayer];
    [defaults setBool:useCalayer forKey:@"UseCALayer"];
	
	
	cacheSize = (int)[defaults integerForKey:@"ImageCache"];
	[defaults setInteger:cacheSize forKey:@"ImageCache"];
	screenCache = (int)[defaults integerForKey:@"ScreenCache"];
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
    viewBackGround = [viewBackGround colorWithAlphaComponent:1];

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
	NSString *nowVersion = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleVersion"];
#pragma mark only under 1.2b10
	if (![defaults stringForKey:@"Version"]) {
		if ([defaults dictionaryForKey:@"BookSettings"]) {
			NSMutableDictionary *newBookSettings = [NSMutableDictionary dictionaryWithDictionary:[defaults dictionaryForKey:@"BookSettings"]];
			NSEnumerator *settingKeyEnu = [[defaults dictionaryForKey:@"BookSettings"] keyEnumerator];
			
			id settingKey;
			id setting;
			while (settingKey = [settingKeyEnu nextObject]) {
				setting = [newBookSettings objectForKey:settingKey];
				NSMutableDictionary *newSetting = [NSMutableDictionary dictionaryWithDictionary:setting];
				[newSetting setObject:COPathForHistoryLookup([self pathForBookEntry:setting]) forKey:@"temppath"];
				[newBookSettings setObject:newSetting forKey:settingKey];
			}
			[defaults setObject:newBookSettings forKey:@"BookSettings"];
		}
		
		if ([defaults arrayForKey:@"LastPages"]) {
			NSMutableArray *newLastPages = [NSMutableArray arrayWithArray:[defaults arrayForKey:@"LastPages"]];
			
			NSEnumerator *enu = [[defaults arrayForKey:@"LastPages"] objectEnumerator];
			id object;
			while (object = [enu nextObject]) {
				int index = (int)[newLastPages indexOfObject:object];
				if ([[object objectForKey:@"page"] intValue] == 0) {
					[newLastPages removeObjectAtIndex:index];
				} else {
					NSMutableDictionary *newInnerDic = [NSMutableDictionary dictionaryWithDictionary:object];
					[newLastPages removeObjectAtIndex:index];
					[newInnerDic setObject:COPathForHistoryLookup([self pathForBookEntry:object]) forKey:@"temppath"];
					[newLastPages addObject:newInnerDic];
				}
			}
			[defaults setObject:newLastPages forKey:@"LastPages"];
		}
		
		if ([defaults arrayForKey:@"RecentItems"]) {
			NSMutableArray *newRecentItems = [NSMutableArray arrayWithArray:[defaults arrayForKey:@"RecentItems"]];
			
			NSEnumerator *enu = [[defaults arrayForKey:@"RecentItems"] objectEnumerator];
			id object;
			while (object = [enu nextObject]) {
				NSMutableDictionary *newInnerDic = [NSMutableDictionary dictionaryWithDictionary:object];
				int index = (int)[[defaults arrayForKey:@"RecentItems"] indexOfObject:object];
				[newRecentItems removeObjectAtIndex:index];
				[newInnerDic setObject:COPathForHistoryLookup([self pathForBookEntry:object]) forKey:@"temppath"];
				[newRecentItems insertObject:newInnerDic atIndex:index];
			}
			[defaults setObject:newRecentItems forKey:@"RecentItems"];
		}
		
	}
#pragma mark only under 1.2b14
	if ([@"1.2b14" versionCompare:oldVersion] == NSOrderedDescending && [defaults stringForKey:@"Version"]) {
		 if ([defaults objectForKey:@"PageBarBGColor"]) {
			 [defaults setObject:[NSArchiver archivedDataWithRootObject:
				 [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarBGColor"]] colorWithAlphaComponent:0.8]] forKey:@"PageBarBGColor"];
		 }
	}
	if ([@"1.2b23" versionCompare:oldVersion] == NSOrderedDescending && [defaults stringForKey:@"Version"]) {
		NSArray *multiTouchMouseArray = [[NSMutableArray alloc] initWithObjects:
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
#pragma mark versionCompareTest
	//versionCompare_test
	//1.2b10〜
	/*
	NSString *plist = oldVersion;
	NSString *nowVer = nowVersion;
	plist = @"";
	nowVer = @"1.2b14";
	NSComparisonResult result = [nowVer versionCompare:plist];
	
	if (result == NSOrderedAscending) {
		NSLog(@"%@ %@ left is small",nowVer,plist);
	} else if (result == NSOrderedSame) {
		NSLog(@"%@ %@ equal",nowVer,plist);
	} else if (result == NSOrderedDescending) {
		NSLog(@"%@ %@ left is big",nowVer,plist);
	} else {
		NSLog(@"%@ %@ err",nowVer,plist);
	}*/
#pragma mark set Version
	if ([nowVersion versionCompare:oldVersion] == NSOrderedDescending) {
		//NSLog(@"%@ %@ left is big",nowVer,plist);
		[defaults setObject:[[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleVersion"] forKey:@"Version"];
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

 - (void)applicationDidFinishLaunching:(NSNotification *)notification
{		
	[self applyInputBindings];
	
	if ([defaults boolForKey:@"OpenLastFolder"] == YES) {
		if (![window isVisible]) {
			[self openTheLastPage:self];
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
// The shelf selection and the last photo in a directory are independent.
- (NSDictionary *)shelfItemAtIndex:(int)index
{
	COReadingPosition *position = [self positionAtIndex:index];
	if (!position || imageLoader.mode != COImageLoaderModeDirectory) return nil;
	NSString *path = position.item;
	NSMutableDictionary *item = [NSMutableDictionary dictionaryWithDictionary:
		[self bookReferenceForPath:path] ?: @{@"temppath":path}];
	item[@"recursive"] = @(position.sequence.recursive);
	if (imageLoader.isPhotoSequence) item[@"photoSequence"] = @YES;
	return item;
}

- (int)indexForShelfItem:(NSDictionary *)item loader:(COImageLoader *)loader
{
	if (!item || loader.mode != COImageLoaderModeDirectory || loader.showsEmptyPlaceholder) return -1;
	if ([item[@"photoSequence"] boolValue] && !loader.isPhotoSequence) return -1;
	if (loader.isPhotoSequence && item[@"recursive"] && [item[@"recursive"] boolValue] != loader.readSubFolder) return -1;
	// An alias can canonicalize an ancestor (e.g. /var). Keep the original
	// spelling when the file ID confirms it. Older records rely on the alias.
	NSDictionary *identity = item[@"fileIdentity"];
	NSString *stored = item[@"temppath"];
	if (identity && stored.isAbsolutePath) {
		NSUInteger index = COIndexOfPath(loader.pathArray, stored);
		if (index != NSNotFound && [identity isEqual:COBookFileIdentity(loader.pathArray[index])]) return (int)index;
	}
	NSString *path = item[@"alias"] ? [self pathForBookEntry:item] : stored;
	if (!path.isAbsolutePath) return -1;
	NSUInteger found = COIndexOfPath(loader.pathArray, path);
	if (found == NSNotFound && loader.isBookShelf) {
		NSString *listed = [loader.filePath stringByAppendingPathComponent:path.lastPathComponent];
		if (identity || COPathsEqualForHistoryLookup(listed.stringByResolvingSymlinksInPath, path.stringByResolvingSymlinksInPath))
			found = COIndexOfPath(loader.pathArray, listed);
	}
	if (found == NSNotFound) return -1;
	NSString *candidate = loader.pathArray[found];
	if (identity) return [identity isEqual:COBookFileIdentity(candidate)] ? (int)found : -1;
	return [NSFileManager.defaultManager fileExistsAtPath:candidate] ? (int)found : -1;
}

- (NSArray *)mappedShelfBookmarks:(NSArray *)bookmarks
{
	return [self mappedShelfBookmarks:bookmarks loader:imageLoader];
}

- (NSArray *)mappedShelfBookmarks:(NSArray *)bookmarks loader:(COImageLoader *)loader
{
	NSMutableArray *result = [NSMutableArray arrayWithCapacity:bookmarks.count];
	for (NSDictionary *bookmark in bookmarks) {
		NSMutableDictionary *mark = [NSMutableDictionary dictionaryWithDictionary:bookmark];
		NSDictionary *item = mark[@"shelfItem"];
		if (item) {
			// A missing entry remains editable. An old number can only remain
			// if it is outside the current sequence, so it can never select a replacement.
			int index = [self indexForShelfItem:item loader:loader];
			int page = [mark[@"page"] intValue];
			if (index >= 0 || (page > 0 && page <= loader.itemCount && !loader.showsEmptyPlaceholder))
				mark[@"page"] = @(index + 1).stringValue;
		}
		[result addObject:mark];
	}
	return result;
}

- (NSDictionary *)positionRecordForPath:(NSString *)path shelf:(BOOL)shelf
{
	NSString *key = shelf ? @"shelfItem" : @"page";
	if (!path) return nil;
	NSDictionary *entry = [self historyEntry:@"RecentItems" path:path index:NULL];
	if (!entry[key]) entry = [self historyEntry:@"LastPages" path:path index:NULL];
	return entry[key] ? [self bookEntry:entry updatedForPath:path] : nil;
}

- (NSDictionary *)savedPageEntryForBookAtPath:(NSString *)path
{
	return [self positionRecordForPath:path shelf:NO];
}

- (NSNumber *)savedPageForBookAtPath:(NSString *)path
{
	return [self savedPageEntryForBookAtPath:path][@"page"];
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

- (NSArray *)marksCountingFolders:(NSArray *)marks
{
	NSMutableArray *converted = [NSMutableArray array];
	for (id mark in marks) {
		int first = [mark isKindOfClass:NSString.class] ? [mark intValue] : 0;
		if (first < 1) { [converted addObject:mark]; continue; }
		int moved = [self pageCountingFolders:first - 1 loader:imageLoader] + 1;
		if (!moved) continue;
		BOOL paired = [mark containsString:@"-"];
		[converted addObject:paired ? [NSString stringWithFormat:@"%d-%d", moved, moved + 1] : @(moved).stringValue];
	}
	return converted;
}

// Older shelves could flatten whole subtrees. A direct shelf remembers
// the first child on that route, never a page number from the flat list.
- (NSDictionary *)shelfSelectionFromRecord:(NSDictionary *)record root:(NSString *)root
{
	NSDictionary *item = record[@"shelfItem"];
	if (![item[@"recursive"] boolValue]) return item;
	if (record[@"alternateShelfItem"]) return record[@"alternateShelfItem"];
	NSString *path = COPathForHistoryLookup(item[@"temppath"]);
	NSString *prefix = [COPathForHistoryLookup(root) stringByAppendingString:@"/"];
	if (!prefix.length || ![path hasPrefix:prefix]) return item;
	NSArray *components = [path substringFromIndex:prefix.length].pathComponents;
	if (components.count < 2) return item;
	return @{@"temppath":[root stringByAppendingPathComponent:components.firstObject], @"recursive":@NO};
}

- (int)savedShelfIndexFromRecord:(NSDictionary *)record
{
	return [self indexForShelfItem:[self shelfSelectionFromRecord:record root:currentBookPath] loader:imageLoader];
}

- (NSNumber *)savedPageForLoader:(COImageLoader *)loader historyPath:(NSString *)path
{
	if (!path) path = loader.filePath;
	if (loader.isBookShelf) {
		NSDictionary *record = [self positionRecordForPath:path shelf:YES];
		int index = [self indexForShelfItem:[self shelfSelectionFromRecord:record root:path] loader:loader];
		if (index >= 0) return @(index);
		if (record || (readSubFolder && loader.hasSubfolderContent)) return nil;
	}
	NSDictionary *record = [self savedPageEntryForBookAtPath:path];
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
	NSNumber *page = [self savedPageForLoader:imageLoader historyPath:nil];
	return page && readingSession.bookShuffle ? @([readingSession.bookShuffle displayIndexForSavedIndex:page.intValue]) : page;
}

- (int)resumeIndexForLoader:(COImageLoader *)loader historyPath:(NSString *)path
{
	if (goToLastPageMode >= 2) return 0;
	int page = [self savedPageForLoader:loader historyPath:path].intValue;
	if (page <= 0 || page >= loader.itemCount) return 0;
	return goToLastPageMode == 0 && ![self confirmResumeAtPage:page kind:COReadingKindForLoader(loader)] ? 0 : page;
}

- (NSArray *)bookmarksForLoader:(COImageLoader *)loader settings:(NSDictionary *)settings
{
	NSArray *bookmarks = settings[@"bookmarks"] ?: @[];
	if (![settings[COPagesListFoldersKey] boolValue]) bookmarks = [self bookmarksCountingFolders:bookmarks loader:loader];
	return loader.mode == COImageLoaderModeDirectory ? [self mappedShelfBookmarks:bookmarks loader:loader] : bookmarks;
}

- (BOOL)confirmResumeAtPage:(int)page kind:(COReadingKind)kind
{
	NSString *question = kind == COReadingImages ? NSLocalizedString(@"Resume at image %i?", @"") :
		kind == COReadingFolder ? NSLocalizedString(@"Resume at item %i?", @"") : NSLocalizedString(@"Resume at page %i?", @"");
	NSInteger result = NSRunAlertPanel(NSLocalizedString(@"Resume Reading", @""), question,
		NSLocalizedString(@"OK", @""), NSLocalizedString(@"Cancel", @""), nil, page + 1);
	return result == NSAlertDefaultReturn || result == NSAlertFirstButtonReturn;
}

- (IBAction)openTheLastPage:(id)sender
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
	[self stopSlideshow];
	
	[self openBookAtPath:filename page:nil last:NO];
	[self scheduleBringViewerToFront];
	return YES;
}


-(IBAction)open:(id)sender
{
	[self stopSlideshow];
	NSOpenPanel *openPanel = [NSOpenPanel openPanel];
	NSModalResponse openPanelResult;
	
	[openPanel setCanChooseDirectories:YES];
	[openPanel setAllowedFileTypes:[[COImageLoader fileTypes] arrayByAddingObjectsFromArray:[NSImage imageFileTypes]]];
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
	return COStepFromRange(range, count, forward, loopCheck);
}

- (void)crossBoundary:(COReadingStep)step from:(COInputSurface)surface scrollToEnd:(BOOL)scroll
{
	if (step.kind != COMoveToSibling) return;
	[self requestSibling:step.forward ? COViewerNextFolder : COViewerPreviousFolder start:step.start
		surface:surface crossing:YES scrollToEnd:scroll];
}

- (void)requestSibling:(COSiblingAction)action start:(COSiblingStart)start surface:(COInputSurface)surface
			  crossing:(BOOL)crossing scrollToEnd:(BOOL)scroll
{
	if (!readingSequence) return;
	if (siblingMove.source == readingSequence && siblingMove.action == action && siblingMove.surface == surface &&
		siblingMove.start == start && siblingMove.crossing == crossing) return;
	[self cancelSwitchback];
	[self cancelPendingNavigation];
	[thumController cancelDeferredMove];
	readerLoad.step = COReaderStay;
	[self endKeyRepeats];
	siblingMove = [[COSiblingMove alloc] initFrom:readingSequence surface:surface action:action
		start:start crossing:crossing scrollToEnd:scroll];
	if (!siblingOrder && !siblingScan) [self setSameFolderMenu:YES];
	[self openPendingSiblingIfReady];
}

- (void)openSiblingPath:(NSString *)path move:(COSiblingMove *)move
{
	NSArray *parents = [self enclosingArchive] ? archiveNavigationStack : @[];
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": [[parents copy] autorelease], @"requireContent": @YES,
		@"readSubFolder": @(readingSequence.recursive)
	}];
	if (move) request[@"move"] = move;
	[self startOpeningBookAtPath:path request:request];
}

- (void)openFromSameDir:(id)sender
{
	NSString *path = [sender representedObject];
	if (!path.length || COPathsEqualForHistoryLookup(path, currentBookPath)) return;
	[self openSiblingPath:path move:nil];
}

// Discovery and the last cover can finish in either order. Only the active
// move may start a read. A reversal replaces it even after a read has begun.
- (void)openPendingSiblingIfReady
{
	if (!siblingMove || siblingScan || openPageLoadPending) return;
	if (siblingMove.source != readingSequence) { [self cancelPendingNavigation]; return; }
	if (siblingMove.crossing && siblingMove.surface == COInputReader && self.isBookShelf &&
		(imageView.isShelfMoving || !firstImage)) return;
	NSString *path = [siblingMove takeNextCandidateInOrder:siblingOrder];
	if (path) [self openSiblingPath:path move:siblingMove];
	else [self cancelPendingNavigation];
}

- (BOOL)openSiblingAfterRejected:(NSDictionary *)request
{
	COSiblingMove *move = request[@"move"];
	if (!move || move.source != readingSequence) return NO;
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
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{@"parents": @[], @"last": @NO, @"scrollToEnd": @NO}];
	NSString *path = [self pathForBookEntry:book];
	if ([book[@"lastWasShelf"] boolValue]) {
		request[@"shelfItem"] = [self shelfSelectionFromRecord:book root:path];
	} else if (book[@"pageItem"]) {
		request[@"shelfItem"] = book[@"pageItem"];
		request[@"readSubFolder"] = book[@"pageItem"][@"recursive"];
		if ([book[@"pageItem"][@"photoSequence"] boolValue] || [COImageLoader isPhotoPath:book[@"pageItem"][@"temppath"]])
			request[@"photoSequence"] = @YES;
		else if ([book[@"pageItem"][@"recursive"] boolValue])
			request[@"shelfItem"] = [self shelfSelectionFromRecord:@{@"shelfItem":book[@"pageItem"]} root:path];
	} else if (book[@"page"]) [request addEntriesFromDictionary:@{@"page": book[@"page"], @"pageRecord": book}];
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

- (void)openBookmarkAtPath:(NSString *)path page:(int)page
{
	if (page < 1) return;
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": @[], @"page": @(page - 1), @"requirePage": @YES,
		@"pageRecord": [self searchFromBookSettings:path key:NULL] ?: @{}
	}];
	[self startOpeningBookAtPath:path request:request];
}

- (void)openDirectoryAtPath:(NSString *)path bookmark:(NSDictionary *)bookmark settings:(NSDictionary *)settings
{
	NSMutableDictionary *request = [self directoryRequestForBookmark:bookmark settings:settings];
	if (bookmark[@"shelfItem"]) request[@"shelfItem"] = bookmark[@"shelfItem"];
	else if (bookmark) {
		request[@"requirePage"] = @YES;
		request[@"page"] = @([bookmark[@"page"] intValue] - 1);
	}
	[self startOpeningBookAtPath:path request:request];
}

- (NSMutableDictionary *)directoryRequestForBookmark:(NSDictionary *)bookmark settings:(NSDictionary *)settings
{
	NSDictionary *item = bookmark[@"shelfItem"];
	NSNumber *recursive = item[@"recursive"] ?: settings[@"directoryRecursive"] ?: settings[@"shelfReadSubFolder"];
	BOOL photos = [item[@"photoSequence"] boolValue] || [settings[@"photoSequence"] boolValue] ||
		(recursive.boolValue && !settings[@"shelfReadSubFolder"] && (!item || [COImageLoader isPhotoPath:item[@"temppath"]]));
	return [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": @[], @"readSubFolder": recursive ?: @NO, @"photoSequence": @(photos)
	}];
}

// Menu validation works from the open file's captured identity. Resolving
// other books' aliases (including offline volumes) belongs to the disk worker.
- (BOOL)isCurrentBookmarkRecord:(NSDictionary *)record
{
	if (!readingSequence) return NO;
	if (![COReadingSequence settings:record matchLoader:imageLoader defaultRecursive:readSubFolder]) return NO;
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
		int page = bookmarkMove.source ? [[bookmarkMove firstBookmarkIn:self.availableBookmarks][@"page"] intValue] : 0;
		[self cancelPendingNavigation];
		if (page && page != self.nowPage) [self co_jumpToBookmarkPage:page];
		return;
	}
	NSMutableDictionary *request = [self directoryRequestForBookmark:nil settings:record];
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
		current = [ViewerBookSettingsKey resolvedKeyWithExistingKeys:books.allKeys existingKey:current baseName:currentBookName];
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
	[siblingMove.preparation cancel];
	[siblingMove release];
	siblingMove = nil;
	[bookmarkMove.preparation cancel];
	[bookmarkMove release];
	bookmarkMove = nil;
	[openingFromPosition release];
	openingFromPosition = nil;
}

- (void)cancelPendingNavigation
{
	if (openPageLoadPending) {
		[progressIndicator stopAnimation:self];
		[readingSession cancelSwitchback];
	}
	[self endPendingNavigation];
}

- (void)cancelNavigationFrom:(COInputSurface)surface
{
	if ((siblingMove && siblingMove.surface == surface) || (bookmarkMove && surface == COInputReader))
		[self cancelPendingNavigation];
	if (surface == COInputReader) [self cancelSwitchback];
}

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
	if (loadInfo[@"selectedImage"]) loadInfo[@"photoSequence"] = @YES;
	loadInfo[@"path"] = path;
	[self startOpeningBookWithRequest:loadInfo];
}

- (void)startOpeningBookWithRequest:(NSMutableDictionary *)loadInfo
{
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
	[openingFromPosition release];
	openingFromPosition = [[self positionAtIndex:self.co_firstImagePageIndex] retain];
	[self endKeyRepeats];
	// Resolve a saved bookmark before presenting a new window. Every candidate may be offline.
	if (!(bookmarkMove && !bookmarkMove.source) && !fullImagePanel.isKeyWindow && !thumController.isVisible)
		[window makeKeyAndOrderFront:self];
	[progressIndicator startAnimation:self];
	[progressIndicator displayIfNeeded];

	loadInfo[@"sequence"] = @(sequence);
	if (loadInfo[@"child"] && parentShelf) loadInfo[@"parentShelf"] = parentShelf;
	if (!loadInfo[@"readSubFolder"]) loadInfo[@"readSubFolder"] = @(readSubFolder);
	loadInfo[@"startTime"] = @(openPageStartTime);
	NSBlockOperation *open = [NSBlockOperation blockOperationWithBlock:^{
		if ([self isCurrentOpenPageLoadSequence:loadInfo[@"sequence"]]) [self openPageLoadThread:loadInfo];
	}];
	[COImageRequests enqueueRead:open priority:COReadSelected];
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
	BOOL loadReadSubFolder = [[loadInfo objectForKey:@"readSubFolder"] boolValue];
	COImageLoader *newImageLoader = !path ? nil : [loadInfo[@"photoSequence"] boolValue]
		? [[COImageLoader alloc] initForPhotosInDirectory:path readSubFolder:loadReadSubFolder controller:self]
		: [[COImageLoader alloc] initWithPath:path readSubFolder:loadReadSubFolder controller:self];
	// An explicitly opened nested book gets a new loader for a temporary
	// extraction, potentially from a password-protected outer archive.
	for (NSDictionary *parent in loadInfo[@"parents"]) {
		if (parent[@"owner"]) { [newImageLoader setInTempDir:YES]; break; }
	}
	if (newImageLoader) {
		[resultInfo setObject:newImageLoader forKey:@"loader"];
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
	COSiblingMove *move = info[@"move"];
	COSwitchbackMove *jump = info[@"switchback"];
	COBookmarkMove *bookmarks = info[@"bookmarkMove"];
	COImageLoader *loader = info[@"loader"];
	if (move && (move != siblingMove || move.source != readingSequence)) return;
	if (bookmarks && (bookmarks != bookmarkMove || bookmarks.source != readingSequence)) return;
	if (jump && jump != readingSession.pending) return;
	if ((move || jump || bookmarks) && ![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
	if ((!move && !jump && !bookmarks) || !loader || loader.mode < 0 || loader.itemCount < 1 || loader.showsEmptyPlaceholder || ![loader checkPassword]) {
		[self openPageLoadDidFinish:info];
		return;
	}
	COOriginalFile *original = info[@"original"];
	if (bookmarks && (!original.isUnchanged ||
		![COReadingSequence settings:info[@"bookmarkRecord"] matchLoader:loader defaultRecursive:readSubFolder])) {
		[self openPageLoadDidFinish:info];
		return;
	}
	if (original && !original.isUnchanged) { [self cancelPendingNavigation]; return; }
	NSDictionary *identity = jump.destination.reference[@"fileIdentity"];
	if (identity && ![identity isEqual:COBookFileIdentity(loader.filePath)]) {
		[self openPageLoadDidFinish:info];
		return;
	}

	// An explicit bookmark already identified its settings. Never ask to
	// adopt another book's settings or resume its last page during a cycle.
	COBookPresentation *incoming = bookmarks ? [self presentationForLoader:loader settings:info[@"bookmarkRecord"]
		key:info[@"bookmarkKey"] recovery:nil] : [self presentationForLoader:loader];
	NSDictionary *settings = incoming.settings;
	BOOL last = move.start == COSiblingLastPage;
	incoming.anchor = last ? loader.itemCount - 1 : move.start == COSiblingResume ?
		[self resumeIndexForLoader:loader historyPath:incoming.recoveryPath] : 0;
	// Restoring settings or asking to resume can run a nested event loop.
	if (move != siblingMove || (jump && jump != readingSession.pending) || ![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
	if (jump) {
		if (jump.destination.shuffled && loader.supportsSpreads) incoming.orderedBookPages = loader.pathArray;
		[jump.destination restoreOrderInLoader:loader];
		NSRange range = [self rangeForLocation:jump.destination loader:loader relocating:YES];
		if (!range.length) {
			[self openPageLoadDidFinish:info];
			return;
		}
		incoming.anchor = (int)range.location;
	}
	incoming.bookmarks = [self bookmarksForLoader:loader settings:settings];
	if (bookmarks) {
		NSArray *available = [COReadingSequence availableBookmarks:incoming.bookmarks inItems:loader.pathArray];
		NSDictionary *mark = [bookmarks firstBookmarkIn:available];
		if (!mark) {
			[self openPageLoadDidFinish:info];
			return;
		}
		incoming.anchor = [mark[@"page"] intValue] - 1;
		info[@"bookmark"] = mark;
	}
	info[@"presentation"] = incoming;
	if (jump && loader.isBookShelf) {
		[self openPageLoadDidFinish:info];
		return;
	}
	COReadingSequence *sequence = [[[COReadingSequence alloc] initWithLoader:loader outerArchive:nil] autorelease];
	if (jump) {
		[self prepareSwitchback:jump sequence:sequence index:incoming.anchor opening:info];
		return;
	}
	NSOperation *read;
	if (thumController.isVisible) {
		NSMutableArray *marks = [NSMutableArray arrayWithArray:settings[@"marks"] ?: @[]];
		[Controller removeSupersededPagePairingsFrom:marks];
		int limit = singleSetting;
		read = [thumController prepareGridFor:sequence presentation:incoming fromEnd:last canPair:^BOOL(NSSize size, int page, BOOL previous) {
			return COCanPair(size, page, previous, marks, limit);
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
		int first = last ? loader.itemCount - (int)width : incoming.anchor;
		read = [[[COReaderLoad alloc] initWithSequence:sequence index:first initial:@[] count:width prefetch:NO] autorelease];
	}
	move.preparation = read;
	bookmarks.preparation = read;
	// Keep the read alive until its result is consumed, including when the
	// operation was cancelled between decoding and the next main-loop turn.
	NSBlockOperation *publish = [NSBlockOperation blockOperationWithBlock:^{
		if (read.cancelled || move != siblingMove || ![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
		if ([read isKindOfClass:COReaderLoad.class]) incoming.pages = ((COReaderLoad *)read).pages;
		[self openPageLoadDidFinish:info];
	}];
	[publish addDependency:read];
	[NSOperationQueue.mainQueue addOperation:publish];
	[lookaheadQueue addOperation:read];
}

- (BOOL)isCurrentOpenPageLoadSequence:(NSNumber *)sequenceNumber
{
	if (!sequenceNumber) return YES;
	@synchronized (self) { return openPageLoadPending && sequenceNumber.unsignedLongValue == openPageLoadSequence; }
}

- (void)saveCurrentBookSettingsResettingOverrides:(BOOL)reset
{
	if (!currentBookPath || !currentBookReference) return;

	NSString *key = nil;
	NSDictionary *previous = [self searchFromBookSettings:currentBookPath key:&key];
	// Deleting individual rows in the editor can leave an explicitly registered empty book.
	BOOL keepEmptyList = [previous[@"bookmarks"] isEqual:@[]];
	NSArray *bookmarks = bookmarkArray.count || keepEmptyList ? bookmarkArray : nil;
	if (readingSession.bookShuffle) bookmarks = [readingSession.bookShuffle bookmarksForSaving:bookmarks];
	NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithDictionary:previous ?: @{}];
	if (reset) {
		[settings removeObjectsForKeys:@[@"readMode", @"sortMode", @"sortDescending", @"marks"]];
	} else {
		if (![previous[COPagesListFoldersKey] boolValue] && !currentBookSetting[@"marks"] && settings[@"marks"])
			settings[@"marks"] = [self marksCountingFolders:settings[@"marks"]];
		[settings addEntriesFromDictionary:currentBookSetting];
	}
	[currentBookSetting removeAllObjects];
	[settings addEntriesFromDictionary:currentBookReference];
	settings[@"shelfReadSubFolder"] = imageLoader.mode == COImageLoaderModeDirectory && !imageLoader.isPhotoSequence ? @NO : nil;
	settings[@"photoSequence"] = imageLoader.isPhotoSequence ? @YES : nil;
	settings[@"directoryRecursive"] = imageLoader.hasSubfolderContent || imageLoader.isPhotoSequence ? @(readingSequence.recursive) : nil;
	NSDictionary *updated = [ViewerBookmarkBookList book:settings replacingBookmarks:bookmarks];
	if (updated) {
		NSMutableDictionary *numbered = [[updated mutableCopy] autorelease];
		numbered[COPagesListFoldersKey] = @YES;
		updated = numbered;
	}
	if (!updated && !key) return;
	if ([previous isEqual:updated]) return;

	NSMutableDictionary *books = [NSMutableDictionary dictionaryWithDictionary:[defaults dictionaryForKey:@"BookSettings"] ?: @{}];
	key = [ViewerBookSettingsKey resolvedKeyWithExistingKeys:books.allKeys existingKey:key baseName:currentBookName];
	books[key] = updated;
	[defaults setObject:books forKey:@"BookSettings"];
}

- (void)saveCurrentBookSelectingPath:(NSString *)selectedPath
{
	if (!currentBookPath || !currentBookReference) return;
	[self saveCurrentBookSettingsResettingOverrides:NO];

	// A confirmed thumbnail may be in a different row from the cover behind the panel.
	NSUInteger selected = readingSequence.listing && selectedPath ? [completeMutableArray indexOfObject:selectedPath] : NSNotFound;
	int page = selected != NSNotFound ? (int)selected : (preservedCoverPage ?: [self restorePageForCurrentDisplay]);
	if (readingSession.bookShuffle) page = [readingSession.bookShuffle savedIndexForDisplayIndex:page];
	NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:currentBookReference];
	NSDictionary *shelf = [self positionRecordForPath:currentBookPath shelf:YES];
	entry[@"alternateShelfItem"] = shelf[@"alternateShelfItem"];
	if (readingSequence.listing) {
		NSDictionary *reading = [self savedPageEntryForBookAtPath:currentBookPath];
		entry[@"pageItem"] = reading[@"pageItem"];
		entry[@"page"] = reading[@"page"];
		entry[COPagesListFoldersKey] = reading[COPagesListFoldersKey];
		// Recents reopen the last view. A direct shelf and a recursive shelf can
		// have completely different entries at the same directory path.
		if (!imageLoader.hasSubfolderContent)
			[entry removeObjectForKey:@"alternateShelfItem"];
		else if (shelf && [shelf[@"shelfItem"][@"recursive"] boolValue] != imageLoader.readSubFolder)
			entry[@"alternateShelfItem"] = shelf[@"shelfItem"];
		entry[@"shelfItem"] = [self shelfItemAtIndex:page];
		entry[@"lastWasShelf"] = @YES;
	} else {
		entry[@"page"] = @(page);
		entry[@"pageItem"] = [self shelfItemAtIndex:page];
		entry[COPagesListFoldersKey] = @YES;
		entry[@"shelfItem"] = shelf[@"shelfItem"];
	}
	int index;
	if (openRecentLimit > 0) {
		NSNumber *existing = [self searchFromRecentItems:currentBookPath index:&index] ? @(index) : nil;
		NSArray *items = [ViewerRecentItems updatedWithItems:[defaults arrayForKey:@"RecentItems"] ?: @[]
			removingIndex:existing newEntry:entry cap:openRecentLimit];
		[defaults setObject:items forKey:@"RecentItems"];
	} else {
		[defaults removeObjectForKey:@"RecentItems"];
	}

	if (selected == NSNotFound && preservedCoverPage && !alwaysRememberLastPage) return;
	NSNumber *existing = [self searchFromLastPages:currentBookPath index:&index] ? @(index) : nil;
	NSArray *pages = [ViewerLastPages updatedWithItems:[defaults arrayForKey:@"LastPages"] ?: @[]
		removingIndex:existing newEntry:alwaysRememberLastPage && (page > 0 || entry[@"shelfItem"]) ? entry : nil];
	[defaults setObject:pages forKey:@"LastPages"];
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
	if (move && (move != siblingMove || move.source != readingSequence)) return;
	if (bookmarks && (bookmarks != bookmarkMove || bookmarks.source != readingSequence)) return;
	if (jump && jump != readingSession.pending) return;
	if (jump && !loadInfo[@"presentation"]) {
		[self cancelPendingNavigation];
		NSBeep();
		return;
	}
	COOriginalFile *original = loadInfo[@"original"];
	if (bookmarks) {
		if (!bookmarks.source && ![self canStartWithoutWindow]) { [self cancelPendingNavigation]; return; }
		COImageLoader *loader = loadInfo[@"loader"];
		NSDictionary *record = [defaults dictionaryForKey:@"BookSettings"][loadInfo[@"bookmarkKey"]];
		if (loader && ![loader checkPassword]) { [self cancelPendingNavigation]; return; }
		if (!loadInfo[@"presentation"] || !original.isUnchanged || ![record isEqual:loadInfo[@"bookmarkRecord"]] ||
			![COReadingSequence bookmark:loadInfo[@"bookmark"] belongsToItems:loader.pathArray]) {
			[self continueBookmarkMove];
			return;
		}
	}
	if (original && !original.isUnchanged) {
		[self cancelPendingNavigation];
		if (!currentBookPath) [window performClose:self];
		return;
	}
	[self endPendingNavigation];
	COImageLoader *newImageLoader = [[loadInfo objectForKey:@"loader"] retain];
	int page = [[loadInfo objectForKey:@"page"] intValue];
	BOOL last = move ? move.start == COSiblingLastPage : [loadInfo[@"last"] boolValue];
	NSString *selectedImage = loadInfo[@"selectedImage"];
	NSTimeInterval openPageStartTime = [[loadInfo objectForKey:@"startTime"] doubleValue];
	NSTimeInterval openPageElapsed = [NSDate timeIntervalSinceReferenceDate] - openPageStartTime;
	if (openPageElapsed >= 1.0) {
		NSLog(@"cooViewer openPage slow loader: path=%@ elapsed=%.3f mode=%d count=%d",
			  [loadInfo objectForKey:@"path"],
			  openPageElapsed,
			  newImageLoader ? [newImageLoader mode] : -1,
			  newImageLoader ? [newImageLoader itemCount] : 0);
	}

	//NSLog(@"controller mode=%i count=%i",[newImageLoader mode],[newImageLoader itemCount]);
	if (!newImageLoader || ![newImageLoader checkPassword] || [newImageLoader mode] < 0 || [newImageLoader itemCount] < 1) {
		NSLog(@"cooViewer openPage failed loader: path=%@ mode=%d count=%d hasImage=%d",
			  [loadInfo objectForKey:@"path"],
			  newImageLoader ? [newImageLoader mode] : -1,
			  newImageLoader ? [newImageLoader itemCount] : 0,
			  [imageView image] ? 1 : 0);
		BOOL locked = newImageLoader && newImageLoader.mode >= 0 && newImageLoader.itemCount > 0;
		[newImageLoader release];
		[progressIndicator stopAnimation:self];
		// A declined password ends the move; trying the next archive could ask again.
		if (!locked && [self openSiblingAfterRejected:loadInfo]) return;
		if (jump) [readingSession cancelSwitchback];
		if (jump || move) NSBeep();
		if (!currentBookPath) [window performClose:self];
		return;
	}

	// A bookmark requires its exact destination. Ordinary opens may fall back to the first page.
	NSDictionary *shelfItem = loadInfo[@"shelfItem"];
	int shelfIndex = [self indexForShelfItem:shelfItem loader:newImageLoader];
	NSString *child = loadInfo[@"child"];
	NSString *target = selectedImage ?: child;
	NSUInteger targetIndex = COIndexOfPath(newImageLoader.pathArray, target);
	BOOL olderNumbering = loadInfo[@"pageRecord"] && ![loadInfo[@"pageRecord"][COPagesListFoldersKey] boolValue];
	int availablePages = newImageLoader.itemCount - (olderNumbering ? (int)newImageLoader.listedFolders.count : 0);
	if ((shelfItem && shelfIndex < 0) ||
		(target && targetIndex == NSNotFound) ||
		([loadInfo[@"requireContent"] boolValue] && newImageLoader.showsEmptyPlaceholder) ||
		([loadInfo[@"requirePage"] boolValue] && (newImageLoader.showsEmptyPlaceholder || (!shelfItem && (page < 0 || page >= availablePages))))) {
		BOOL empty = newImageLoader.showsEmptyPlaceholder;
		[newImageLoader release];
		[progressIndicator stopAnimation:self];
		if (empty && [self openSiblingAfterRejected:loadInfo]) return;
		if (!currentBookPath) [window performClose:self];
		NSBeep();
		return;
	}

	if (selectedImage) selectedImage = newImageLoader.pathArray[targetIndex];
	else if (child) child = newImageLoader.pathArray[targetIndex];

	// Only the winning request may replace the displayed book.
	[self cancelRemoteInput];
	[imageView cancelPointerInteraction];
	[imageView cancelPageEntry];
	[self cancelWheelMove];
	[[imageView accessoryView] resetTransientAccessories];
	// Saving the departing book can evict the destination from a short recent list.
	BOOL siblingCover = move && move.start == COSiblingFirstPage;
	NSDictionary *priorRecord = siblingCover ? [self positionRecordForPath:loadInfo[@"path"] shelf:newImageLoader.isBookShelf] : nil;
	int priorPage = [priorRecord[@"page"] intValue];
	if (imageLoader) {
		NSDictionary *parent = [loadInfo[@"parents"] lastObject];
		BOOL enteringChild = [parent[@"path"] isEqual:currentBookPath] ||
			(self.isBookShelf && selectedImage && [loadInfo[@"path"] isEqual:currentBookPath]);
		NSString *selection = selectedImage ?: loadInfo[@"path"];
		[self saveCurrentBookSelectingPath:enteringChild ? selection : nil];
		if (enteringChild && self.isBookShelf) {
			[parentOrder release];
			parentOrder = [[COFolderOrder alloc] initWithShelf:readingSequence sort:sortMode
				descending:sortDescending readFromLeft:self.readFromLeft];
		}
		[parentShelf release];
		parentShelf = enteringChild ? [[recentShelf snapshotForLoader:imageLoader selection:selection
			folders:folderPreviews] retain] : nil;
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
	preservedCoverPage = 0;
	[archiveNavigationStack setArray:[loadInfo objectForKey:@"parents"]];
	[self setCurrentBookPath:[loadInfo objectForKey:@"path"]];

	imageLoader = newImageLoader;
	[self clearDisplayedPages];
	[currentBookSetting removeAllObjects];
	COBookPresentation *incoming = loadInfo[@"presentation"];
	BOOL resumes = !incoming && !siblingCover && !last && !selectedImage && !loadInfo[@"page"];
	if (incoming) page = incoming.anchor;
	else if (siblingCover) page = 0;
	if (!incoming) incoming = [self presentationForLoader:imageLoader];
	[self commitSettingsForPresentation:incoming];
	NSDictionary *settings = incoming.settings;
	if (openRecentLimit > 0 && currentBookReference) {
		int index;
		NSDictionary *recent = [self searchFromRecentItems:currentBookPath index:&index];
		NSDictionary *entry = recent;
		if (!entry && alwaysRememberLastPage) entry = [self searchFromLastPages:currentBookPath index:NULL];
		if (!entry) entry = currentBookReference;
		if (priorRecord && !recent) entry = priorRecord;
		else if (!newImageLoader.isBookShelf && priorPage > 0 && !recent[@"page"]) {
			NSMutableDictionary *restored = [NSMutableDictionary dictionaryWithDictionary:currentBookReference];
			restored[@"page"] = @(priorPage);
			restored[@"pageItem"] = priorRecord[@"pageItem"];
			if (priorRecord[COPagesListFoldersKey]) restored[COPagesListFoldersKey] = priorRecord[COPagesListFoldersKey];
			entry = restored;
		}
		NSArray *items = [ViewerRecentItems updatedWithItems:[defaults arrayForKey:@"RecentItems"] ?: @[]
			removingIndex:recent ? @(index) : nil newEntry:entry cap:-1];
		[defaults setObject:items forKey:@"RecentItems"];
	} else if (openRecentLimit <= 0) {
		[defaults removeObjectForKey:@"RecentItems"];
	}
	[self setOpenRecentMenu];
	NSMenu *menu=[openRecentMenuItem submenu];
	[[menu itemAtIndex:0] setState:NSControlStateValueOn];
	[[menu itemAtIndex:0] setEnabled:NO];
	
	[defaults synchronize];
	
	
	
	if (self.isBookShelf && fitScreenMode) {
		suspendedFitScreenMode = fitScreenMode;
		[self setDisplayFitMode:0];
	} else if (!self.isBookShelf && suspendedFitScreenMode) {
		[self setDisplayFitMode:suspendedFitScreenMode];
		suspendedFitScreenMode = 0;
	}
	completeMutableArray = [[imageLoader pathArray] retain];
	
	preShuffleSortMode = incoming.unshuffledSortMode;
	sortMode = incoming.folderShuffled || jump.destination.shuffled ? 1 : preShuffleSortMode;
	sortDescending = incoming.descending;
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
		: priorRecord[@"pageItem"] ? [self indexForShelfItem:priorRecord[@"pageItem"] loader:imageLoader]
		: [self savedPage:priorPage from:priorRecord]);
	if (loadInfo[@"pageRecord"]) page = [self savedPage:page from:loadInfo[@"pageRecord"]];
	if (shelfItem) {
		page = [self indexForShelfItem:shelfItem loader:imageLoader];
	} else if (resumes) {
		page = [self resumeIndexForLoader:imageLoader historyPath:nil];
	}
	if (!jump) {
		[self revalidateLocation:readingSession.remembered];
		[self revalidateLocation:readingSession.returnLocation];
	}

	if (child) page = (int)[completeMutableArray indexOfObject:child];
	if (selectedImage) page = (int)[completeMutableArray indexOfObject:selectedImage];
	nowPage = !last && page >= 0 && page < [self pageCount] ? page : 0;
	readMode = incoming.readMode;
	[self updateReadingMenus];
	BOOL earlier = ![settings[COPagesListFoldersKey] boolValue];
	[marksArray setArray:earlier ? [self marksCountingFolders:settings[@"marks"]] : settings[@"marks"] ?: @[]];
	[Controller removeSupersededPagePairingsFrom:marksArray];
	[bookmarkUndoManager removeAllActions];
	[bookmarkArray setArray:incoming.bookmarks ?: [self bookmarksForLoader:imageLoader settings:settings]];
	[self beginBookShuffleFromPages:incoming.orderedBookPages pairings:jump.destination.shuffledPairings];

	[imageView setPageString:nil];
	[window setTitle:currentBookName];
	
	[composedImage release];
	composedImage = nil;

	if (bookmarks && !bookmarks.source) [window makeKeyAndOrderFront:self];
	[self setBookmarkMenu];
	
	[thumController setImageLoader:imageLoader];
	[thumController setmaxCacheCount:(int)[defaults integerForKey:@"ThumbnailCache"]];
	
	
	[progressIndicator stopAnimation:self];
	//[imageView displayRect:rect];
	[self viewSet];
	if (jump || incoming.pages.count) {
		int start = last ? self.pageCount - (int)incoming.pages.count : incoming.anchor;
		[self displayPreparedPages:incoming.pages ?: @[] atIndex:start switchback:jump last:last];
	} else if (last) {
		// The destination book's reading mode and pairing overrides are now available.
		[self goToLast];
	} else {
		[self lookahead];
		[self imageDisplay];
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
	
	if (bookmarks) [self setInfoString:loadInfo[@"bookmark"][@"name"]];
	if ([thumController isVisible] || (!jump && !bookmarks && !selectedImage && [defaults boolForKey:@"ShowThumbnailWhenOpen"]))
		[thumController showThumbnail:self.thumbnailAnchorPage prepared:incoming.grid];
	[self offerShortcutChanges];
	[self refreshShortcutGuide];
	/*
	if ([defaults boolForKey:@"ChangeCreator"]) {
		NSString *tempPath = currentBookPath;
		if (fromFileName) tempPath = fromFileName;
		
		if ([[tempPath pathExtension] compare:@"savedSearch" options:NSCaseInsensitiveSearch] == NSOrderedSame) return;
		BOOL isDir;
		NSFileManager *manager = [NSFileManager defaultManager];
		if ([manager fileExistsAtPath:tempPath isDirectory:&isDir]) {
			if (isDir) {
				if (![[NSWorkspace sharedWorkspace] isFilePackageAtPath:tempPath]) {
					NSLog(@"isDir");
				}
			}
			NSMutableDictionary *newAttr = [NSMutableDictionary dictionaryWithDictionary:[manager fileAttributesAtPath:tempPath traverseLink:YES]];
			NSString *creatorCodeString = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleSignature"];
			NSNumber *creatorCode = [NSNumber numberWithUnsignedLong:
				NSHFSTypeCodeFromFileType([NSString stringWithFormat:@"'%@'",creatorCodeString])];
			[newAttr setObject:creatorCode forKey:NSFileHFSCreatorCode];
			[manager changeFileAttributes:newAttr atPath:tempPath];
			[[NSWorkspace sharedWorkspace] noteFileSystemChanged:tempPath];
		}
	}*/
	/*
	if ([defaults boolForKey:@"ChangeOpenWith"]) {
		NSString *tempPath = currentBookPath;
		if (fromFileName) tempPath = fromFileName;
		if ([[tempPath pathExtension] compare:@"savedSearch" options:NSCaseInsensitiveSearch] == NSOrderedSame) return;		
		BOOL isDir;
		if ([[NSFileManager defaultManager] fileExistsAtPath:tempPath isDirectory:&isDir]) {
			if (isDir && ![[NSWorkspace sharedWorkspace] isFilePackageAtPath:tempPath]) return;
			
			FSRef pathRef;
			FSRef appPathRef;
			OSStatus pathErr = noErr;
			OSStatus appPathErr = noErr;
			pathErr = FSPathMakeRef((const UInt8 *)[tempPath fileSystemRepresentation],&pathRef,NULL);
			appPathErr = FSPathMakeRef((const UInt8 *)[[[NSBundle mainBundle] bundlePath] fileSystemRepresentation],&appPathRef,NULL);
			if (pathErr == noErr && appPathErr == noErr) {
				OSStatus bindErr = noErr;
				bindErr = _LSSetStrongBindingForRef(&pathRef,&appPathRef);
				if (bindErr != noErr) {
					NSLog(@"ApplicationBindingErr");
					return;
				}
			}
			
			NSMutableDictionary *newAttr = [NSMutableDictionary dictionaryWithDictionary:[[NSFileManager defaultManager] fileAttributesAtPath:tempPath traverseLink:YES]];
			NSString *creatorCodeString = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleSignature"];
			NSNumber *creatorCode = [NSNumber numberWithUnsignedLong:
				NSHFSTypeCodeFromFileType([NSString stringWithFormat:@"'%@'",creatorCodeString])];
			//NSLog(@"%@",creatorCodeString);
			[newAttr setObject:creatorCode forKey:NSFileHFSCreatorCode];
			[[NSFileManager defaultManager] changeFileAttributes:newAttr atPath:tempPath];
			[[NSWorkspace sharedWorkspace] noteFileSystemChanged:tempPath];
		}
	}
    */
	
	[self co_updateSecondaryDisplayCoverWindows];
}
- (void)askInArchivePassword:(COImageLoader *)loader
{
	NSNumber *sequence = [[[NSThread currentThread] threadDictionary] objectForKey:@"COOpenPageLoadSequence"];
	void (^prompt)(void) = ^{
		while ([self isCurrentOpenPageLoadSequence:sequence]) {
			[passPanel setTitle:[[loader displayPath] lastPathComponent]];
			NSInteger result = [NSApp runModalForWindow:passPanel];
			[passPanel orderOut:self];
			[passPanel setTitle:@"Password"];
			if (result != DIALOG_OK || ![self isCurrentOpenPageLoadSequence:sequence]) break;
			if ([loader checkAndSetPassword:[passTextField stringValue]]) break;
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
	NSString *extension = [[path pathExtension] lowercaseString];
	BOOL isDirectory = NO;
	if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDirectory]) return NO;
	if (isDirectory) return imageLoader.mode == COImageLoaderModeDirectory &&
		COPathsEqualForHistoryLookup(path.stringByDeletingLastPathComponent, currentBookPath);
	return [[COImageLoader fileTypes] containsObject:extension];
}

- (void)renewReadingSequence
{
	[self cancelPendingNavigation];
	if (!readingSession) readingSession = [COReadingSession new];
	[readingSession resetViewport];
	[readingAnchor release];
	readingAnchor = nil;
	[self endKeyRepeats];
	NSString *outer = nil;
	for (NSDictionary *entry in archiveNavigationStack) {
		if (entry[@"owner"]) { outer = entry[@"path"]; break; }
	}
	[readingSequence release];
	readingSequence = [[COReadingSequence alloc] initWithLoader:imageLoader outerArchive:outer];
	// Only a published listing or an explicit re-sort can update the session.
	[readingSession setFolderShuffled:sortMode == 1 sequence:readingSequence reference:currentBookReference];
}

- (COReadingSequence *)readingSequence { return readingSequence; }

- (COReadingPosition *)positionAtIndex:(int)index
{
	return [readingSequence positionAtIndex:index];
}

- (COReadingPosition *)displayedPositionAtIndex:(int)index
{
	if (self.isBookShelf) return [self positionAtIndex:[imageView visibleShelfIndexForSlot:index]];
	if (!firstImage) return nil;
	if (index < 0 || index > (secondImage ? 1 : 0)) return nil;
	return [self positionAtIndex:self.co_firstImagePageIndex + index];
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
	if (![position belongsTo:readingSequence] || !position.openPath) return NO;
	if (self.isBookShelf && !position.cover) {
		// Rebuild the list on the disk queue. A photo has a different index
		// once books and folders are removed, or subfolders are expanded.
		[self startOpeningBookAtPath:currentBookPath request:[NSMutableDictionary dictionaryWithDictionary:@{
			@"parents": @[], @"selectedImage": position.item
		}]];
		return YES;
	}
	return [self openArchiveAtPath:position.openPath restorePage:page];
}

- (BOOL)openShelfBookAtIndex:(int)index
{
	return self.isBookShelf && [self openPosition:[self positionAtIndex:index] restorePage:index];
}

- (void)readThumbnail:(COReadingPosition *)position pairedWith:(COReadingPosition *)other
{
	if (![position belongsTo:readingSequence] || (other && ![other belongsTo:readingSequence])) return;
	[self cancelPendingNavigation];
	if (self.isBookShelf && !position.cover) {
		[self openPosition:position restorePage:position.index];
		return;
	}
	[self goTo:position.index array:completeMutableArray];
}

- (COPositionKeyboard *)positionKeyboard
{
	if (!positionKeyboard) positionKeyboard = [COPositionKeyboard new];
	return positionKeyboard;
}

- (void)dealloc
{
	[readingSession release];
	[lastSameFolderMenuUpdate release];
	[siblingOrder release];
	[parentOrder release];
	[siblingMove release];
	[bookmarkMove release];
	[readingAnchor release];
	[positionKeyboard release];
	[shortcutGuide dismiss];
	[shortcutGuide release];
	[bookmarkUndoManager release];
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

- (BOOL)openSelectedItem
{
	return [self performNavigationCommand:[self commandForAction:COViewerOpenSelectedItem grid:nil]];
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
	NSMutableDictionary *parent = [NSMutableDictionary dictionaryWithDictionary:@{@"path": currentBookPath, @"page": @(restorePage), @"readSubFolder": @(readingSequence.recursive)}];
	// The outer loader owns the temporary files of nested archives.
	if (imageLoader.mode == COImageLoaderModeArchive) parent[@"owner"] = imageLoader;
	NSArray *parents = [(archiveNavigationStack ?: @[]) arrayByAddingObject:parent];
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": parents, @"requireContent": @YES
	}];
	// A folder mosaic previews one entry per child. Opening it must show the same level.
	request[@"readSubFolder"] = @([imageLoader.listedFolders containsObject:path] ? NO : readingSequence.recursive);
	[self startOpeningBookAtPath:path request:request];
	return YES;
}

- (NSDictionary *)enclosingArchive
{
	NSDictionary *entry = archiveNavigationStack.lastObject;
	BOOL directory = NO;
	return entry && [NSFileManager.defaultManager fileExistsAtPath:entry[@"path"] isDirectory:&directory] && !directory ? entry : nil;
}

- (NSString *)parentChildPath
{
	if (imageLoader.isPhotoSequence) return [self positionAtIndex:self.co_firstImagePageIndex].item;
	NSString *path = [self pathForBookEntry:currentBookReference] ?: currentBookPath;
	NSString *parent = path.stringByDeletingLastPathComponent;
	BOOL directory = NO;
	if (archiveNavigationStack.lastObject[@"owner"] || !path.isAbsolutePath || !parent.length || [parent isEqualToString:@"/"] || [parent isEqualToString:path] ||
		![NSFileManager.defaultManager fileExistsAtPath:parent isDirectory:&directory] || !directory) return nil;
	return path;
}

- (NSString *)parentBookName
{
	if (imageLoader.isPhotoSequence) return self.parentChildPath.stringByDeletingLastPathComponent.lastPathComponent;
	// A nested archive lives in a temporary directory owned by the enclosing book.
	NSDictionary *entry = archiveNavigationStack.lastObject;
	if (entry[@"owner"]) return [entry[@"path"] lastPathComponent];
	NSString *parent = currentBookPath.stringByDeletingLastPathComponent;
	return currentBookPath.isAbsolutePath && ![parent isEqualToString:@"/"] ? parent.lastPathComponent : nil;
}

- (NSView *)parentPreviewHostForWindow:(NSWindow *)keyWindow
{
	if (!keyWindow || !imageLoader || openPageLoadPending || self.isSlideshowRunning ||
		keyWindow.attachedSheet || [keyWindow.firstResponder isKindOfClass:NSTextView.class]) return nil;
	if (thumController.isVisible) return keyWindow == thumController.thumbnailWindow ? keyWindow.contentView : nil;
	if (keyWindow != window || imageView.pageMover || imageView.isLoupeVisible || imageView.accessoryView.showsBarPreview) return nil;
	return imageView.accessoryView;
}

- (COFolderOrder *)folderOrderForPath:(NSString *)path
{
	return [[[COFolderOrder alloc] initWithPath:path defaults:defaults
		shuffledNames:[readingSession shuffledNamesForFolder:path reference:nil]] autorelease];
}

- (COParentListing *)parentListing
{
	NSDictionary *archive = [self enclosingArchive];
	NSString *child = archive ? currentBookPath : [self parentChildPath];
	if (!child) return nil;
	NSString *path = archive[@"path"] ?: child.stringByDeletingLastPathComponent;
	COFolderOrder *order = COPathsEqualForHistoryLookup(path, parentOrder.path) ? parentOrder : [self folderOrderForPath:path];
	return [[[COParentListing alloc] initWithChild:child archive:archive order:order] autorelease];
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
	if ([self enclosingArchive]) return [self restorePreviousArchiveNavigation];
	NSString *child = [self parentChildPath];
	if (!child) return NO;
	NSString *parentPath = child.stringByDeletingLastPathComponent;
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": @[], @"child": child, @"page": @0, @"requireContent": @YES, @"readSubFolder": @NO
	}];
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
		[self startOpeningBookAtPath:path request:[NSMutableDictionary dictionaryWithDictionary:@{
			@"parents": parents, @"page": entry[@"page"] ?: @0, @"requirePage": @YES,
			@"readSubFolder": entry[@"readSubFolder"] ?: @(readSubFolder)
		}]];
		return YES;
	}
	return NO;
}

- (NSImage*)loadThumbnailImage:(int)index
{
	return [thumController barImageAtIndex:index inView:imageView.accessoryView];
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
	return [imageLoader isCoverAtIndex:index] ? [completeMutableArray[index] lastPathComponent] : nil;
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

- (CGImageRef)shelfBitmapForImage:(NSImage *)image pixelBounds:(NSSize)bounds interpolation:(NSImageInterpolation)interpolation
{
	return [recentShelf bitmapForImage:image pixelBounds:bounds interpolation:interpolation];
}

// Only the display pass can promote a recent image to a visible cover.
- (NSImage *)readyShelfCoverAtIndex:(int)index
{
	if (!self.isBookShelf || index < 0 || index >= self.pageCount) return nil;
	NSString *item = completeMutableArray[index];
	if (shelfCovers && !shelfStep) return shelfCovers[item];
	return shelfCovers[item] ?: [recentShelf imageForItem:item];
}

- (COFolderPreview *)folderPreviewAtIndex:(int)index inView:(NSView *)view
{
	return [self folderPreviewAtIndex:index inView:view cover:nil];
}

- (COFolderPreview *)folderPreviewAtIndex:(int)index inView:(NSView *)view cover:(COImageSource *)cover
{
	if (!imageLoader.listedFolders.count) return nil;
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
	return [folderPreviews previewAtIndex:index loader:imageLoader inView:view cover:cover start:start];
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
	NSImageInterpolation interpolation = imageView.imageInterpolation;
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
				NSImage *cover = source.image ?: [NSImage imageNamed:@"broken"];
				COShelfRaster *raster = position.folder ? nil : [COShelfRaster prepareImage:source.image
					bounds:coverBounds scale:density interpolation:interpolation];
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
						[cacheArray trimToCapacity:cacheSize + 4];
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

/*
 Stores an original using its name in the current sequence.
 Does not trim the array - callers that need the cacheSize+4 cap trim it
 themselves afterward, matching the original per-call-site behavior.
 */
- (void)co_insertImageCacheEntryForIndex:(int)index image:(NSImage *)image
{
	if (!image || cacheSize == 0 || [image isKindOfClass:COStoredCover.class]) return;
	[cacheArray insert:image forKey:[completeMutableArray objectAtIndex:index]];
}

/*
 The "page" key screenCacheArray entries are stored/looked-up under for a
 composed two-page spread ending at `page`: readMode determines whether the
 higher or lower page number comes first in the "%i-%i" string, shared by
 -lookaheadAndCompose and -composeImage.
 Returns nil for any readMode other than the four recognized values.
 */
- (NSString *)co_screenCacheKeyForPage:(int)page
{
	if (readMode == 0 || readMode == 2) {
		return [NSString stringWithFormat:@"%i-%i", page, page-1];
	} else if (readMode == 1 || readMode == 3) {
		return [NSString stringWithFormat:@"%i-%i", page-1, page];
	}
	return nil;
}

/*
 Searches screenCacheArray for an entry matching (page, fitScreenMode) and,
 if found, touches it to the end of the array (LRU) before returning its
 composed image. Returns nil on no match. fitScreenMode is folded into the
 lookup key since ImageBufferCache only keys on a single string.
 */
- (NSImage *)co_screenCacheEntryForPage:(int)page
{
	NSString *key = [self co_screenCacheKeyForPage:page];
	if (!key) return nil;
	NSString *fullKey = [NSString stringWithFormat:@"%@#%d", key, fitScreenMode];
	return [screenCacheArray imageForKey:fullKey];
}

/*
 Stores `composedImg` into screenCacheArray under the key for `page` (unless
 nil or fitScreenMode isn't cacheable), then trims the array back down to
 screenCache+2 entries — mirroring the insert/trim step duplicated across
 -lookaheadAndCompose and -composeImage.
 */
- (void)co_insertScreenCacheEntryForPage:(int)page composedImage:(NSImage *)composedImg
{
	if (!composedImg) return;
	if (screenCache > 0) {
		NSString *key = [self co_screenCacheKeyForPage:page];
		if (key) {
			NSString *fullKey = [NSString stringWithFormat:@"%@#%d", key, fitScreenMode];
			[screenCacheArray insert:composedImg forKey:fullKey];
		}
	}
	[screenCacheArray trimToCapacity:screenCache+2];
}

// The buffer and cursor belong to the main thread. Workers receive a
// sequence snapshot and return a proposal that can be dropped without a join.
- (void)lookahead
{
	NSUInteger capacity = self.isBookShelf ? 1 : 2;
	while (imageMutableArray.count < capacity) {
		int index = nowPage + (int)imageMutableArray.count;
		if (index < 0 || index >= self.pageCount) break;
		NSImage *image = [self readyShelfCoverAtIndex:index] ?: [self co_cachedImageForIndex:index];
		if (imageLoader.showsEmptyPlaceholder) image = [NSImage imageNamed:@"empty"];
		else if (!image && !self.isBookShelf) image = [imageLoader.requests recentSourceForItem:completeMutableArray[index]].image;
		if (!image) break;
		[imageMutableArray addObject:image];
	}
}

- (void)requestPages:(NSUInteger)count prefetch:(BOOL)prefetch compose:(BOOL)compose
{
	[self cancelInFlightLoad];
	if (nowPage < 0 || nowPage >= readingSequence.items.count) return;
	readerLoad = [[COReaderLoad alloc] initWithSequence:readingSequence index:nowPage
		initial:imageMutableArray count:count prefetch:prefetch];
	if (compose && bufferingMode == 0 && self.readsSpreads && nowPage + 1 < self.pageCount) {
		int page = nowPage + 1, limit = singleSetting, fit = fitScreenMode, enlargement = maxEnlargement;
		int quality = interpolation, mode = readMode;
		NSRect screen = NSScreen.mainScreen.frame;
		NSArray *pairings = [[marksArray copy] autorelease];
		NSImage *cached = screenCache > 0 ? [self co_screenCacheEntryForPage:page + 1] : nil;
		readerLoad.compose = ^NSImage *(NSImage *first, NSImage *second) {
			if (cached) return cached;
			NSImage *left = COImageForRendering(first), *right = COImageForRendering(second);
			if (!COCanPair(left.size, page, NO, pairings, limit) || !COCanPair(right.size, page + 1, YES, pairings, limit)) return nil;
			return COComposeSpread(right, left, screen, fit, enlargement, quality, mode);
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
	[cacheArray trimToCapacity:cacheSize + 4];
	if (jump) {
		[self acceptMoveToPage:index];
		// A folder selection can be published before its artwork arrives.
		if (self.isBookShelf) [self lookahead];
		[self displayBufferedPages:self.isBookShelf ? 1 : pages.count composed:nil];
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
	if (!previous || previous == [NSImage imageNamed:@"broken"]) return;
	[self clearComposedImage];
	nowPage -= 2;
	[imageMutableArray setArray:@[previous, firstImage]];
	[self co_insertImageCacheEntryForIndex:nowPage image:previous];
	[cacheArray trimToCapacity:cacheSize + 4];
	[self recordPairingAtPage:nowPage + 1 paired:YES];
	[self displayBufferedPages:2 composed:nil];
}

- (void)pairWithPreviousPage
{
	if (nowPage < 2 || nowPage != self.pageCount || !firstImage || secondImage ||
		firstImage == [NSImage imageNamed:@"broken"]) return;
	[self cancelInFlightLoad];
	NSImage *previous = [self co_cachedImageForIndex:nowPage - 2] ?:
		[imageLoader.requests recentSourceForItem:readingSequence.items[nowPage - 2]].image;
	if (previous && previous != [NSImage imageNamed:@"broken"]) {
		[self displayPairEndingHereWithImage:previous];
		return;
	}
	readerLoad = [[COReaderLoad alloc] initPairingPreviousIn:readingSequence endingWith:firstImage];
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
	[cacheArray trimToCapacity:cacheSize + 4];
	if (load.spread) {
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
				if (step.forward) [self goTo:step.index array:nil];
				else [self displayPreviousRange:[ViewerPageNavigation previousRangeEndingAt:step.index
					spread:self.readsSpreads half:load.step == COReaderHalfPrevious] scrollToEnd:load.scrollToEnd];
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

- (BOOL)canPairSize:(NSSize)size page:(int)page withPrevious:(BOOL)previous
{
	return imageLoader.supportsSpreads && COCanPair(size, page, previous, marksArray, singleSetting);
}

static BOOL COCanPair(NSSize originalSize, int page, BOOL previous, NSArray *marksArray, int singleSetting)
{
	if ([marksArray count] > 0 && page >= 0) {
		if ([marksArray containsObject:[NSString stringWithFormat:@"%i",page]]) {
			return NO;
		}
		// A manual pair names its partner. Neither page can also be
		// consumed by a different spread approached from the other side.
		if ([marksArray containsObject:[NSString stringWithFormat:@"%i-%i",page,page+1]]) return !previous;
		if ([marksArray containsObject:[NSString stringWithFormat:@"%i-%i",page-1,page]]) return previous;
	}
	int width = (int)originalSize.width;
	int height = (int)originalSize.height;
	return height > 0 && (float)width / height <= (float)singleSetting / 1000;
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
		if (screenCache>0) {
			NSImage *cached = [self co_screenCacheEntryForPage:nowPage];
			if (cached) {
				[imageView setImage:cached];
				return;
			}
		}
		id image = [self returnComposeImage:secondImage and:firstImage];
		[imageView setImage:image];
		[self co_insertScreenCacheEntryForPage:nowPage composedImage:image];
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
	readingSession.displayedRange = NSMakeRange(nowPage - count, count);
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
	} else if (spread) {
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
	if (siblingMove || bookmarkMove || (openingFromPosition &&
		(![openingFromPosition belongsTo:readingSequence] || index != openingFromPosition.index)))
		[self cancelPendingNavigation];
}

- (void)imageDisplay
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
		NSUInteger required = MIN(self.pageCount - nowPage, self.readsSpreads ? 2 : 1);
		if (!self.isBookShelf && imageMutableArray.count < required && !imageLoader.showsEmptyPlaceholder) {
			[self requestPages:required prefetch:NO compose:self.readsSpreads];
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
	[self displayBufferedPages:[self bufferFormsPair] ? 2 : 1 composed:useComposedImage ? composedImage : nil];
}

#pragma mark Switchback

static NSString *COSwitchbackLocationLabel(COReadingLocation *location)
{
	NSRange range = location.labelRange;
	NSString *numbers = range.length == 1 ? @(range.location + 1).stringValue :
		[NSString stringWithFormat:@"%lu–%lu", (unsigned long)range.location + 1, (unsigned long)NSMaxRange(range)];
	NSString *format = location.kind == COReadingImages ? NSLocalizedString(@"Image %@", @"") :
		location.kind == COReadingFolder ? NSLocalizedString(@"Item %@", @"") :
		range.length == 2 ? NSLocalizedString(@"Pages %@", @"") : NSLocalizedString(@"Page %@", @"");
	return [NSString stringWithFormat:format, numbers];
}

- (NSRange)currentDisplayRange
{
	if (!imageLoader || imageLoader.showsEmptyPlaceholder || [imageView pageMover]) return NSMakeRange(0, 0);
	if (window && (!window.isKeyWindow || [window.firstResponder isKindOfClass:NSText.class])) return NSMakeRange(0, 0);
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
	location.name = COShortBookTitle(currentBookName ?: currentBookPath.lastPathComponent);
	location.reference = currentBookReference;
	location.parents = archiveNavigationStack;
	if (self.isBookShelf) location.shelfItem = [self shelfItemAtIndex:(int)range.location];
	location.fitMode = fitScreenMode;
	if (readingSession.bookShuffle) location.shuffledPairings = marksArray;
	location.targetsLastPage = self.targetsLastPage && NSMaxRange(range) == self.pageCount;
	if (readingSession.displayedRange.length) location.scroll = [imageView scrollFraction];
	else if (range.length == 2) {
		// A later jump may cancel this read before its width is known. Keep
		// the original pairing rules so switchback can still resolve the same spread.
		NSArray *marks = [[marksArray copy] autorelease];
		int first = (int)range.location + 1, limit = singleSetting;
		location.backwardPair = readerLoad.backwardPair;
		location.canPair = ^BOOL(NSSize size, int offset) {
			return COCanPair(size, first + offset, offset == 1, marks, limit);
		};
	}
	return location;
}

- (BOOL)isCurrentLocationBook:(COReadingLocation *)location
{
	if (![location matchesModeOfLoader:imageLoader] || !currentBookPath) return NO;
	if (![COArchiveParentPaths(location.parents) isEqualToArray:COArchiveParentPaths(archiveNavigationStack)]) return NO;
	return location.reference ? [self bookEntry:location.reference matchesPath:currentBookPath] :
		[location.path isEqualToString:currentBookPath];
}

- (NSRange)rangeForLocation:(COReadingLocation *)location loader:(COImageLoader *)loader relocating:(BOOL)relocate
{
	if (![location matchesModeOfLoader:loader]) return NSMakeRange(0, 0);
	if (!loader.isBookShelf) return [location rangeInLoader:loader allowRelocation:relocate];
	int index = [self indexForShelfItem:location.shelfItem loader:loader];
	return index < 0 ? NSMakeRange(0, 0) : NSMakeRange(index, 1);
}

- (void)revalidateLocation:(COReadingLocation *)location
{
	if (![self isCurrentLocationBook:location]) return;
	NSRange range = [self rangeForLocation:location loader:imageLoader relocating:NO];
	if (!range.length) [readingSession forget:location];
	else [location bindToSequence:readingSequence range:range shuffled:sortMode == 1];
}

- (void)remapShelfPositions
{
	[bookmarkArray setArray:[self mappedShelfBookmarks:bookmarkArray]];
	[self setBookmarkMenu];
	[self revalidateLocation:readingSession.remembered];
	[self revalidateLocation:readingSession.returnLocation];
}

- (void)beginBookShuffleFromPages:(NSArray *)pages pairings:(NSArray *)pairings
{
	readingSession.bookShuffle = pages ? [[[COBookShuffle alloc] initWithOrderedPages:pages
		descending:sortDescending displayedPages:readingSequence.items pairings:marksArray] autorelease] : nil;
	if (!readingSession.bookShuffle) return;
	[bookmarkArray setArray:[readingSession.bookShuffle bookmarksForDisplay:bookmarkArray]];
	// A temporary descending order may differ from the one used on reopen.
	if (!rememberBookSettings) [readingSession.bookShuffle useSavedOrderDescending:self.readingSettingsForCurrentBook.descending];
	// A pair joins neighbors in one order only. Never apply it to two
	// unrelated pages that happen to have the same numbers in a shuffle.
	[marksArray setArray:pairings ?: @[]];
}

- (void)endBookShuffle
{
	COBookShuffle *shuffle = readingSession.bookShuffle;
	if (!shuffle) return;
	[bookmarkArray setArray:[shuffle bookmarksForSaving:bookmarkArray]];
	[marksArray setArray:shuffle.orderedPairings];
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

- (void)performSwitchback
{
	NSRange current = [self currentDisplayRange];
	if (!current.length || !readingSession.remembered) return;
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
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": destination.parents ?: @[], @"switchback": move,
		@"photoSequence": @(destination.photoSequence),
		@"readSubFolder": @(destination.recursive)
	}];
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
	return host == window || host == fullImagePanel || host == thumController.thumbnailWindow ? host : nil;
}

- (NSDictionary *)shortcutBindings
{
	return @{@"KeyArray":keyArray ?: @[], @"KeyArrayMode2":keyArrayMode2 ?: @[], @"KeyArrayMode3":keyArrayMode3 ?: @[]};
}

- (void)configureShortcutGuide
{
	if (!shortcutGuide) return;
	[shortcutGuide configure:prefController.keyActions arrays:self.shortcutBindings];
	[self refreshShortcutGuide];
}

- (void)populateReaderPositions:(ShortcutContext *)context
{
	NSMutableArray *keys = [NSMutableArray array];
	if (self.isBookShelf) {
		NSMutableArray *reserved = [NSMutableArray array];
		int span = self.shelfColumns / 2;
		for (int n = -span; n <= span; n++) {
			COShelfSlot slot = COShelfSlotForOffset(n);
			unichar key = [self positionKeyForShelfSlot:slot];
			NSString *label = key ? [NSString stringWithCharacters:&key length:1].uppercaseString : @"";
			// Empty positions consume the same physical keys until a cover arrives.
			if ([imageView visibleShelfIndexForSlot:slot] < 0) {
				if (key) [reserved addObject:label];
				label = @"";
			}
			[keys addObject:label];
		}
		context.reservedPositions = reserved;
	} else {
		for (int i = 0; i <= (secondImage ? 1 : 0); ++i) {
			unichar key = [self positionKeyForDisplayedImageAtIndex:i];
			if (key) [keys insertObject:[NSString stringWithCharacters:&key length:1].uppercaseString
				atIndex:self.readFromLeft ? keys.count : 0];
		}
	}
	context.positions = @[keys];
}

- (ShortcutContext *)shortcutContextForWindow:(NSWindow *)host
{
	ShortcutContext *context = [[[ShortcutContext alloc] init] autorelease];
	context.mode = fitScreenMode;
	context.readFromLeft = self.readFromLeft;
	context.grid = host == thumController.thumbnailWindow;
	context.original = host == fullImagePanel;
	context.shelf = !context.original && self.isBookShelf;
	context.enteringNumber = host == window && imageView.pageMover;
	COReadingKind kind = context.original ? COReadingImages : COReadingKindForLoader(imageLoader);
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
		if (bookmarkUndoManager.canUndo) context.undoTitle = bookmarkUndoManager.undoMenuItemTitle;
		if (bookmarkUndoManager.canRedo) context.redoTitle = bookmarkUndoManager.redoMenuItemTitle;
		NSMutableIndexSet *available = [NSMutableIndexSet indexSet];
		NSMutableDictionary *aliases = [NSMutableDictionary dictionary];
		for (int i = 0; i <= COViewerParentFolder; ++i) {
			COViewerCommand *command = [self commandForAction:i grid:context.grid ? thumController : nil];
			if (command.state == COCommandUnavailable) continue;
			[available addIndex:i];
			if (command.action != i) aliases[@(i)] = @(command.action);
		}
		context.aliases = aliases;
		context.opensSelection = [available containsIndex:COViewerOpenSelectedItem];
		if (context.grid) {
			context.gridActions = available;
			context.positions = thumController.shortcutPositionRows;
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

- (void)presentShortcutGuide:(NSWindow *)host changes:(BOOL)changes
{
	if (!host.contentView || !prefController.keyActions) return;
	if (!shortcutGuide) {
		shortcutGuide = [[ShortcutGuide alloc] initWithFrame:NSZeroRect];
		[self configureShortcutGuide];
		[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(shortcutMenuAction:)
			name:NSMenuWillSendActionNotification object:nil];
	}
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

- (void)offerShortcutChanges
{
	if (!currentBookPath || ![ShortcutMigration changesPending:defaults]) return;
	NSWindow *host = [self shortcutHost];
	if (!host || !host.visible || openPageLoadPending) return;
	[self presentShortcutGuide:host changes:YES];
	if (shortcutGuide.showingChanges) [ShortcutMigration dismissChanges:defaults];
}

- (void)shortcutFocusChanged:(NSNotification *)notification
{
	if (notification.object != window && notification.object != thumController.thumbnailWindow &&
		notification.object != fullImagePanel) return;
	[self offerShortcutChanges];
	[self refreshShortcutGuide];
}

- (IBAction)toggleShortcutGuide:(id)sender
{
	if (shortcutGuide.visible) [shortcutGuide dismiss];
	else [self presentShortcutGuide:[self shortcutHost] changes:NO];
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
	if (!host || index < 0) return;
	// Only show the equivalent while tracking. A permanent menu equivalent
	// would also match text fields, the capture sheet and customized profiles.
	NSMenuItem *item = [menu itemAtIndex:index];
	ShortcutContext *context = [self shortcutContextForWindow:host];
	BOOL available = [ShortcutGuide canUseQuestionMark:context arrays:self.shortcutBindings event:nil];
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
	if ([text isEqual:@"?"] && !(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption))) {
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

- (void)setPreferences
{
	[keyArray release];
	[keyArrayMode2 release];
	[keyArrayMode3 release];
	[mouseArray release];
	[mouseArrayMode2 release];
	[mouseArrayMode3 release];
	keyArray = [COCommonKeys(defaults) retain];
	keyArrayMode2 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArrayMode2"]];
	keyArrayMode3 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArrayMode3"]];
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
	if (oldOpenRecentLimit!=openRecentLimit) {
		if (openRecentLimit>0) {
			int tmpOpenRecentLimit = openRecentLimit;
			if ([imageView image]) {
				tmpOpenRecentLimit++;
			}
			NSMutableArray *array;
			if (![defaults arrayForKey:@"RecentItems"]) {
				array = [NSMutableArray array];
			} else {
				array = [NSMutableArray arrayWithArray:[defaults arrayForKey:@"RecentItems"]];
			}
			while ([array count] > tmpOpenRecentLimit) {
				[array removeLastObject];
			}
			[defaults setObject:array forKey:@"RecentItems"];
			[self setOpenRecentMenu];
			if ([imageView image]) {
				NSMenu *menu=[openRecentMenuItem submenu];
				[[menu itemAtIndex:0] setState:NSControlStateValueOn];
				[[menu itemAtIndex:0] setEnabled:NO];
			}
		} else {
			[defaults removeObjectForKey:@"RecentItems"];
			[self setOpenRecentMenu];
		}
	}
	
	/*cache*/
	cacheSize = (int)[defaults integerForKey:@"ImageCache"];
	[cacheArray trimToCapacity:cacheSize+4];
	screenCache = (int)[defaults integerForKey:@"ScreenCache"];
	[screenCacheArray trimToCapacity:screenCache+2];
	[thumController setmaxCacheCount:(int)[defaults integerForKey:@"ThumbnailCache"]];
	
	[fullImagePanel setFitMode:[defaults boolForKey:@"FitOriginal"]];
	
	bufferingMode = (int)[defaults integerForKey:@"BufferingMode"];
	
	

	
	[window disableFlushWindow];
	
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
	
	if (imageLoader && currentBookPath) [self applyReadingDefaultsResettingOverrides:NO];
	if (singleSetting != [defaults integerForKey:@"SingleSetting"]) {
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
	
	if (interpolation != [defaults integerForKey:@"Interpolation"]) {
		if (maxEnlargement != [defaults integerForKey:@"MaxEnlargement"] ){
			maxEnlargement = (int)[defaults integerForKey:@"MaxEnlargement"];
		}
		interpolation = (int)[defaults integerForKey:@"Interpolation"];
		[imageView setInterpolation:interpolation];
		if ([imageView image]) {
			if (secondImage) {
				[self composeImage];
			} else {
				[imageView setImage:firstImage];
			}
			[self lookaheadAndCompose];
		}
	} else if (maxEnlargement != [defaults integerForKey:@"MaxEnlargement"]) {
		maxEnlargement = (int)[defaults integerForKey:@"MaxEnlargement"];
		if ([imageView image]) {
			if (secondImage) {
				[self composeImage];
			} else {
				[imageView setImage:firstImage];
			}
			[self lookaheadAndCompose];
		}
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
	[window enableFlushWindow];
	[self co_updateSecondaryDisplayCoverWindows];
	
	
	
	wheelSensitivity = [defaults floatForKey:@"WheelSensitivity"];
		[imageView wheelSetting:wheelSensitivity];
		[thumController wheelSetting:wheelSensitivity];
	
	[self applyInputBindings];
}

#pragma mark Commands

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
			if (record[@"page"] || (self.isBookShelf && record[@"shelfItem"])) return YES;
		}
	}
	return NO;
}

// The grid owns its own selection. Passing it explicitly also keeps the
// reader's current page out of a thumbnail command while the panel is open.
- (COViewerCommand *)commandForAction:(int)action grid:(ThumbnailController *)grid
{
	COInputSurface surface = grid ? COInputThumbnails : COInputReader;
	BOOL waiting = NO;
	COReadingPosition *position = nil;
	if (grid && !COIsBookNavigation(action)) {
		switch (action) {
			case 0: case 1: waiting = grid.awaitingGridRange; break;
			case 4: case 5: case 18: break;
			case 19: if (!self.isBookShelf) return nil; break;
			case 35: case 36: if (!grid.canMoveBetweenSections) return nil; break;
			case 46: action = 18; break;
			default: return nil;
		}
	} else {
		switch (action) {
			case COViewerNextFolder: case COViewerPreviousFolder: case COViewerFirstFolder: case COViewerLastFolder:
				if (!currentBookPath || !readingSequence) return nil;
				if (siblingOrder && [siblingOrder indexForAction:action] == NSNotFound) return nil;
				waiting = !siblingOrder;
				break;
			case COViewerOpenSelectedItem:
				if (!grid && imageView.pageMover) return nil;
				position = grid ? grid.selectedOpenPosition : self.selectedPosition;
				if (!position.openPath) return nil;
				break;
			case COViewerParentFolder:
				if ((!grid && imageView.pageMover) || !self.parentBookName.length) return nil;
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
				if (![self currentDisplayRange].length || (action == COViewerSwitchback && !readingSession.remembered)) return nil;
				break;
			case 10: if (imageLoader.showsEmptyPlaceholder) return nil; break;
			case 11:
				if (!imageLoader.supportsSpreads || self.pageCount < 2) return nil;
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
		case COViewerNextFolder: case COViewerPreviousFolder: case COViewerFirstFolder: case COViewerLastFolder:
			[self requestSibling:command.action start:COSiblingFirstPage surface:command.surface crossing:NO scrollToEnd:NO];
			return YES;
		default: return NO;
	}
}

#pragma mark menu



- (BOOL)thumbnailMenuActive
{
	return thumController.isVisible && (!NSApp.keyWindow || thumController.thumbnailWindow == NSApp.keyWindow);
}

- (void)openFirstBookmark:(id)sender
{
	[self moveToBookmarkForward:YES];
}

- (void)openLastBookmark:(id)sender
{
	[self moveToBookmarkForward:NO];
}

// With no key window there is no keyDown: responder. AppKit asks the menu
// delegate even before the menu has been opened and its shortcuts displayed.
- (BOOL)menuHasKeyEquivalent:(NSMenu *)menu forEvent:(NSEvent *)event target:(id *)target action:(SEL *)action
{
	if (menu != bookmarkMenuItem || ![self canStartWithoutWindow] || event.window ||
		event.type != NSEventTypeKeyDown || event.isARepeat || !event.charactersIgnoringModifiers.length) return NO;
	unichar code = [ViewerActionResolver keyboardCode:[event.charactersIgnoringModifiers characterAtIndex:0]
		surface:InputTriggerKindKeyboard];
	ViewerActionResolution *match = [ViewerActionResolver resolveKeyActionWithCharacter:code
		modifier:[ViewerActionResolver keyboardMask:event.modifierFlags code:code] bindings:keyArray ?: @[]
		readFromLeft:(COReadingDefaults(defaults).readMode & 1)];
	if (!match.executable) return NO;
	COViewerCommand *command = [self commandForAction:match.action grid:nil];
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
	BOOL grid = self.thumbnailMenuActive;
	BOOL start = !readingSequence && (action == COViewerNextBookmark || action == COViewerPreviousBookmark);
	if (!grid && NSApp.keyWindow && !window.isKeyWindow) {
		item.keyEquivalent = @"";
		item.keyEquivalentModifierMask = 0;
		return;
	}
	int layer = start ? 0 : [ViewerActionResolver layerForKind:(grid ? InputTriggerKindThumbnail : InputTriggerKindKeyboard) mode:fitScreenMode];
	NSArray *modeBindings = layer == 1 ? keyArrayMode2 : (layer == 2 ? keyArrayMode3 : nil);
	NSArray *bindings = modeBindings ? [modeBindings arrayByAddingObjectsFromArray:keyArray] : keyArray;
	NSDictionary *binding = [ViewerActionResolver menuBindingWithAction:action bindings:bindings ?: @[]
		readFromLeft:start ? (COReadingDefaults(defaults).readMode & 1) : self.readFromLeft
		canUndo:bookmarkUndoManager.canUndo canRedo:bookmarkUndoManager.canRedo grid:grid];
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
	int page = grid ? thumController.gridPage : nowPage - (!forward && secondImage ? 1 : 0);
	if (page < 1 || page > self.pageCount || !imageLoader.hasMultipleFolders) return title;
	int target = forward ? [imageLoader nextFolder:page] : [imageLoader prevFolder:page];
	if (target < 0 || target >= completeMutableArray.count) return title;
	NSString *path = completeMutableArray[target];
	NSString *folder = path.stringByDeletingLastPathComponent;
	NSString *prefix = [imageLoader.filePath stringByAppendingString:@"/"];
	if (sortMode != 0 || !folder.length || [folder isEqual:imageLoader.filePath]) {
		NSString *relative = [path hasPrefix:prefix] ? [path substringFromIndex:prefix.length] : path;
		return [NSString stringWithFormat:forward ? NSLocalizedString(@"Forward to %@", @"") : NSLocalizedString(@"Back to %@", @""), relative];
	}
	if (!forward && target < page - 1 && [folder isEqual:[completeMutableArray[page - 1] stringByDeletingLastPathComponent]])
		return NSLocalizedString(@"Start of This Subfolder", @"");
	return title;
}

- (BOOL)validateMenuItem:(NSMenuItem *)anItem
{
	COReadingKind kind = COReadingKindForLoader(imageLoader);
	BOOL grid = self.thumbnailMenuActive;
	if (anItem.action == @selector(toggleShortcutGuide:)) {
		anItem.state = shortcutGuide.visible ? NSControlStateValueOn : NSControlStateValueOff;
		return [self shortcutHost] != nil;
	}
	if (anItem.action == @selector(goBookmark:)) {
		return window.isVisible && [self pageForBookmarkMenuItem:anItem] > 0;
	}
	if (anItem.action == @selector(performViewerMenuAction:)) {
		COViewerCommand *command = [self commandForAction:(int)anItem.tag grid:grid ? thumController : nil];
		NSString *label = COReadingActionTitle(kind, anItem.tag, grid, numberSwitch);
		if (anItem.tag == 10) label = [self currentSpreadHasBookmark] ? NSLocalizedString(@"Remove Bookmark", @"") : NSLocalizedString(@"Add Bookmark", @"");
		if (anItem.tag == 11) label = !command ? NSLocalizedString(@"Toggle Spread", @"") :
			secondImage ? NSLocalizedString(@"Show This Page Alone", @"") :
			nowPage == self.pageCount ? NSLocalizedString(@"Pair with Previous Page", @"") : NSLocalizedString(@"Pair with Next Page", @"");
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
			(grid || command.surface == COInputApplication || window.isKeyWindow);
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
		return window.isKeyWindow;
	} else if (anItem.action == @selector(editBookmark:)) {
		return YES;
	} else if (anItem.action == @selector(openTheLastPage:)) {
		anItem.title = currentBookPath ? NSLocalizedString(@"Open the last page", @"") : NSLocalizedString(@"Open Previous Item", @"");
		return [self commandForAction:COViewerResume grid:grid ? thumController : nil] != nil;
	} else if (anItem.action == @selector(confirmResetReadingSettings:)) {
		return window.isVisible && currentBookPath && !imageLoader.showsEmptyPlaceholder;
	} else if (anItem.action == @selector(changeReadModeMenu:)) {
		int selected = imageLoader.supportsSpreads ? readMode : readMode & 1;
		anItem.state = window.isVisible && anItem.tag == selected ? NSControlStateValueOn : NSControlStateValueOff;
		return window.isVisible && !anItem.hidden && (imageLoader.supportsSpreads || anItem.tag < 2);
	} else if (anItem.action == @selector(changeSortModeMenu:)) {
		BOOL checked = sortMode == 1 ? anItem.tag == 1 : anItem.tag == 4 ? !sortDescending :
			anItem.tag == 5 ? sortDescending : anItem.tag == sortMode;
		anItem.state = window.isVisible && checked ? NSControlStateValueOn : NSControlStateValueOff;
		if (!window.isVisible || anItem.hidden) return NO;
		return (anItem.tag != 2 && anItem.tag != 3) || imageLoader.canSortByDate;
	} else if (anItem.action == @selector(fitToScreen:) || anItem.action == @selector(fitToScreenWidth:) ||
		anItem.action == @selector(noScale:) || anItem.action == @selector(fitToScreenWidthDivide:)) {
		int mode = anItem.action == @selector(fitToScreen:) ? 0 : anItem.action == @selector(fitToScreenWidth:) ? 1 :
			anItem.action == @selector(noScale:) ? 2 : 3;
		if (mode == 3) anItem.title = imageLoader.supportsSpreads ? NSLocalizedString(@"Split Spread", @"") : NSLocalizedString(@"Split Image", @"");
		anItem.state = window.isVisible && !self.isBookShelf && mode == fitScreenMode ? NSControlStateValueOn : NSControlStateValueOff;
		return window.isKeyWindow && !self.isBookShelf;
	} else if (anItem.action == @selector(rotateLeft:) || anItem.action == @selector(rotateRight:)) {
		return window.isKeyWindow && !self.isBookShelf;
	}
	if (anItem.action != @selector(contextAction:)) return YES;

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
			return [self commandForAction:(int)anItem.tag grid:nil] != nil;
		case COViewerNextFolder: case COViewerPreviousFolder:
			anItem.tag = forward ? COViewerNextFolder : COViewerPreviousFolder;
			anItem.title = forward ? NSLocalizedString(@"Next Folder", @"") : NSLocalizedString(@"Previous Folder", @"");
			return [self commandForAction:(int)anItem.tag grid:nil] != nil;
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
	// Opening a book from the panel can save a different book while the editor is open.
	NSString *currentKey = nil;
	if (currentBookPath) [self searchFromBookSettings:currentBookPath key:&currentKey];
	NSMutableDictionary *books = nil;
	for (NSString *key in original) {
		NSArray *before = original[key][@"bookmarks"];
		NSArray *after = edited[key][@"bookmarks"];
		if (!before || [before isEqual:after]) continue;

		if (!books) books = [NSMutableDictionary dictionaryWithDictionary:[defaults dictionaryForKey:@"BookSettings"] ?: @{}];
		if (!books[key]) continue;
		NSDictionary *identity = original[key][@"fileIdentity"];
		if (identity && ![identity isEqual:books[key][@"fileIdentity"]]) continue;
		books[key] = [ViewerBookmarkBookList book:books[key] replacingBookmarks:after];
		if ([key isEqualToString:currentKey]) {
			[bookmarkUndoManager removeAllActions];
			if (readingSession.bookShuffle) after = [readingSession.bookShuffle bookmarksForDisplay:after];
			[bookmarkArray setArray:imageLoader.mode == COImageLoaderModeDirectory ? [self mappedShelfBookmarks:after] : (after ?: @[])];
			[self setBookmarkMenu];
		}
	}
	if (books) [defaults setObject:books forKey:@"BookSettings"];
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
	return sender == window ? self.bookmarkUndoManager : nil;
}

- (void)setBookmarkMenu
{
	[self refreshShortcutGuide];
	if (![window isVisible]) {
		return;
	}
	
	[self removeBookmarkPageItems];
	
	int i;
	for (i=0; i<[bookmarkArray count]; i++)	{
		NSMenuItem*	menuItem;
		menuItem = [[NSMenuItem alloc] 
                initWithTitle:[[bookmarkArray objectAtIndex:i] objectForKey:@"name"] 
					   action:@selector(goBookmark:) 
                keyEquivalent:@""];
		[menuItem autorelease];
		[menuItem setTarget:self];
		menuItem.representedObject = bookmarkArray[i];
		[bookmarkMenuItem addItem:menuItem];
	}
}


- (void)installSiblingPaths:(NSArray *)paths
{
	BOOL reuse = paths && paths == siblingOrder.paths;
	COSiblingOrder *order = [[COSiblingOrder alloc] initWithPaths:paths currentPath:currentBookPath];
	[siblingOrder release];
	siblingOrder = order;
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
	for (NSString *path in order.paths) {
		NSMenuItem *item = [menu addItemWithTitle:path.lastPathComponent action:@selector(openFromSameDir:) keyEquivalent:@""];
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

- (void)setSameFolderMenu:(BOOL)force
{
	[self cancelSiblingScan];
	NSString *parent = currentBookPath.stringByDeletingLastPathComponent;
	if (!COPathsEqualForHistoryLookup(parentOrder.path, parent)) {
		[parentOrder release];
		parentOrder = parent ? [[self folderOrderForPath:parent] retain] : nil;
	}
	if (!force && COPathsEqualForHistoryLookup(siblingOrder.paths.firstObject.stringByDeletingLastPathComponent, parent)) {
		[self installSiblingPaths:siblingOrder.paths];
		return;
	}
	[siblingOrder release];
	siblingOrder = nil;
	[self refreshShortcutGuide];
	if (openSameFolderMenuItem) [openSameFolderMenuItem.submenu removeAllItems];
	if (!currentBookPath || (!openSameFolderMenuItem && !siblingMove)) return;
	if (!openSameFolderMenuItem.submenu && openSameFolderMenuItem)
		openSameFolderMenuItem.submenu = [[[NSMenu alloc] init] autorelease];
	COImageLoader *loader = imageLoader;
	COFolderOrder *order = parentOrder;
	NSBlockOperation *scan = [NSBlockOperation new];
	siblingScan = scan;
	__block NSOperation *owner = scan;
	[scan addExecutionBlock:^{
		@autoreleasepool {
			NSArray *paths = [loader siblingBookPathsForOperation:owner];
			if (owner.cancelled) return;
			paths = [order orderedPaths:paths];
			if (owner.cancelled) return;
			NSOperation *completed = owner;
			[NSOperationQueue.mainQueue addOperationWithBlock:^{
				if (siblingScan != completed || loader != imageLoader) return;
				[self cancelSiblingScan];
				[self installSiblingPaths:paths];
				[self openPendingSiblingIfReady];
			}];
		}
	}];
	[scan setQualityOfService:NSQualityOfServiceUtility];
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [scan start]; });
}

-(void)setOpenRecentMenu
{
	NSMutableArray *array;
	if (![defaults arrayForKey:@"RecentItems"]) {
		array = [NSMutableArray array];
	} else {
		array = [NSMutableArray arrayWithArray:[defaults arrayForKey:@"RecentItems"]];
	}
	NSMenu *menu=[openRecentMenuItem submenu];
	while ([menu numberOfItems] > 2) {
		[menu removeItemAtIndex:0];
	}
	NSEnumerator *enumerator = [array reverseObjectEnumerator];
	id object;
	while (object = [enumerator nextObject]) {
		NSString *path = [self pathForBookEntry:object];
		if (path) {
			if ([path isEqualToString:@"file not found"]) {
				NSMenuItem *menuItem = [[NSMenuItem alloc] 
                initWithTitle:[NSString stringWithFormat:@"file not found"]
					   action:nil 
                keyEquivalent:@""];
				[menuItem setEnabled:NO];
				[menuItem autorelease];
				[menu insertItem:menuItem atIndex:0];
			} else if ([object[@"lastWasShelf"] boolValue]) {
				NSString *title = [NSString stringWithFormat:@"%@  —  %@", path.lastPathComponent, [object[@"shelfItem"][@"temppath"] lastPathComponent]];
				NSMenuItem *item = [menu insertItemWithTitle:title action:@selector(openFromOpenRecent:) keyEquivalent:@"" atIndex:0];
				item.target = self;
				item.representedObject = object;
			} else if ([object objectForKey:@"page"]) {
				int page = [object[@"page"] intValue] + 1;
				NSString *location = [NSString stringWithFormat:@"(P%i)", page];
				if (COReadingKindForRecord(object) == COReadingImages) {
					NSString *item = object[@"pageItem"][@"temppath"];
					NSString *root = [object[@"temppath"] stringByAppendingString:@"/"];
					NSString *relative = root && [item hasPrefix:root] ? [item substringFromIndex:root.length] : item.lastPathComponent;
					location = [@"—  " stringByAppendingString:relative.length ? relative : [NSString stringWithFormat:NSLocalizedString(@"Image %i", @""), page]];
				}
				NSMenuItem *menuItem;
				SEL selector = @selector(openFromOpenRecent:);
				if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
					menuItem = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"%@ %@",path.lastPathComponent,location]
														  action:selector
												   keyEquivalent:@""];
				} else {
					menuItem = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"%@ %@",path,location]
														  action:selector
												   keyEquivalent:@""];
					[menuItem setEnabled:NO];
				}
				[menuItem setRepresentedObject:object];
				[menuItem autorelease];
				[menuItem setTarget:self];
				[menu insertItem:menuItem atIndex:0];
			} else {
				NSMenuItem *menuItem = [[NSMenuItem alloc] 
                initWithTitle:[NSString stringWithFormat:@"%@ (-)",[path lastPathComponent]]
					   action:nil 
                keyEquivalent:@""];
				[menuItem autorelease];
				[menu insertItem:menuItem atIndex:0];
			}
		} else {
			[array removeObject:object];
			[defaults setObject:array forKey:@"RecentItems"];
			[defaults synchronize];
		}
	}
}
- (IBAction)clearRecent:(id)sender
{
	[defaults removeObjectForKey:@"RecentItems"];
	[defaults synchronize];
	[self setOpenRecentMenu];
}


#pragma mark -


- (void)setPageTextField
{
	[self refreshShortcutGuide];
	/*
	if (timer) {
		[imageView setSlideshow:YES];
	} else {
		[imageView setSlideshow:NO];
	}*/
	[imageView setPageString:[self pageTextFieldString]];
}

- (NSString*)pageTextFieldString
{
	if (numberSwitch && [self co_firstImagePageIndex] >= 0 && nowPage <= [self pageCount]) {
		if (!secondImage) {
			int i = nowPage - 1;
			return [NSString stringWithFormat:@"#%d/%d (%@)",
					nowPage,
					(int)[completeMutableArray count],
					[[completeMutableArray objectAtIndex:i] lastPathComponent]];
		} else if (secondImage) {
			int i = nowPage - 1;
			int iS = i - 1;
			if (readMode == 1 || readMode == 3) {
				return [NSString stringWithFormat:@"#%d-%d/%d (%@ | %@)",
						i,
						nowPage,
						(int)[completeMutableArray count],
						[[completeMutableArray objectAtIndex:iS] lastPathComponent],
						[[completeMutableArray objectAtIndex:i] lastPathComponent]];
			} else {
				return [NSString stringWithFormat:@"#%d-%d/%d (%@ | %@)",
						i,
						nowPage,
						(int)[completeMutableArray count],
						[[completeMutableArray objectAtIndex:i] lastPathComponent],
						[[completeMutableArray objectAtIndex:iS] lastPathComponent]];
			}
		}
	}
	return nil;
}


- (IBAction)changeReadModeMenu:(NSMenuItem *)sender
{
	if (sender.tag < 0 || sender.tag >= (imageLoader.supportsSpreads ? 4 : 2)) return;
	[self changeReadMode:(int)sender.tag];
}

- (IBAction)changeSortModeMenu:(NSMenuItem *)sender
{
	switch (sender.tag) {
		case 0: case 2: case 3:
			if (sender.tag == 0 || imageLoader.canSortByDate) [self setSortMode:(int)sender.tag page:0];
			return;
		case 4: case 5:
			if (sortMode == 1) [self setSortMode:preShuffleSortMode descending:sender.tag == 5 page:0];
			else [self setSortDescending:sender.tag == 5 page:0];
			return;
		case 1: break;
		default: return;
	}
	if (sortMode == 1) {
		// Leaving a temporary shuffle must not pin the inherited sort as an override.
		COReadingPosition *selection = [self positionAtIndex:self.navigationPageIndex];
		[self setSortMode:preShuffleSortMode page:-1];
		NSUInteger index = selection ? [completeMutableArray indexOfObject:selection.item] : NSNotFound;
		[self goTo:index == NSNotFound ? 0 : (int)index array:nil];
	} else {
		[self setSortMode:1 page:0];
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
	return ![self canGoToBookmarkPage:page] || [COReadingSequence bookmark:bookmark belongsToItems:completeMutableArray];
}

- (int)pageForBookmarkMenuItem:(NSMenuItem *)item
{
	NSDictionary *bookmark = item.representedObject;
	if (![bookmark isKindOfClass:NSDictionary.class] || [bookmarkArray indexOfObjectIdenticalTo:bookmark] == NSNotFound) return 0;
	int page = [bookmark[@"page"] intValue];
	return [self canGoToBookmarkPage:page] && [self bookmark:bookmark matchesPage:page] ? page : 0;
}

- (NSArray<NSDictionary *> *)availableBookmarks
{
	return imageLoader.showsEmptyPlaceholder ? @[] :
		[COReadingSequence availableBookmarks:bookmarkArray inItems:completeMutableArray];
}

- (void)goBookmark:(id)sender
{
	int page = [self pageForBookmarkMenuItem:sender];
	if (!page) return;
	[self stopSlideshow];
	[self goTo:page - 1 array:nil];
	[imageView setInfoString:[sender title]];
}

- (IBAction)editBookmark:(id)sender
{
	[self stopSlideshow];
	if (bookmarkMove) [self cancelPendingNavigation];
	[self saveCurrentBookSettingsResettingOverrides:NO];
	[bookmarkController editAllBookmark:([imageView image] ? currentBookPath : nil)];
}


- (COReadingSettings)readingSettingsForCurrentBook
{
	NSMutableDictionary *overrides = [NSMutableDictionary dictionaryWithDictionary:
		[self searchFromBookSettings:currentBookPath key:NULL] ?: @{}];
	[overrides addEntriesFromDictionary:currentBookSetting];
	return COResolveReadingSettings(defaults, overrides, imageLoader);
}

- (void)applyReadingDefaultsResettingOverrides:(BOOL)reset
{
	COReadingSettings values = reset ? COResolveReadingSettings(defaults, nil, imageLoader) : self.readingSettingsForCurrentBook;
	[readingSession.bookShuffle useSavedOrderDescending:values.descending];
	if (!reset && (sortMode == 1 || (sortMode == values.sortMode && sortDescending == values.descending))) {
		BOOL refresh = readMode != values.readMode || self.unshuffledSortMode != values.sortMode || sortDescending != values.descending;
		// Editing preferences while shuffled only changes the order to return to.
		if (sortMode == 1) preShuffleSortMode = values.sortMode;
		sortDescending = values.descending;
		[self applyReadMode:values.readMode rememberForBook:NO];
		if (refresh) [thumController refreshReadingSettings];
		return;
	}

	int page = [self restorePageForCurrentDisplay];
	COReadingPosition *anchor = [self positionAtIndex:page];
	if (reset) {
		if (readingSession.bookShuffle) {
			[self endBookShuffle];
			[self setBookmarkMenu];
		}
		[marksArray removeAllObjects];
	}
	readMode = values.readMode;
	[self setSortMode:values.sortMode descending:values.descending page:-1];
	NSUInteger index = anchor ? [completeMutableArray indexOfObject:anchor.item] : NSNotFound;
	[self goTo:index == NSNotFound ? MIN(page, MAX(0, self.pageCount - 1)) : (int)index array:nil];
	if (reset) {
		[self saveCurrentBookSettingsResettingOverrides:YES];
		[self setInfoString:NSLocalizedString(@"Defaults Restored", @"")];
	}
}

- (IBAction)deleteSettings:(id)sender
{
	if (!currentBookPath) return;
	[self applyReadingDefaultsResettingOverrides:YES];
}

- (IBAction)confirmResetReadingSettings:(id)sender
{
	if (!currentBookPath) return;
	COReadingSequence *sequence = [[readingSequence retain] autorelease];
	NSAlert *alert = [[[NSAlert alloc] init] autorelease];
	alert.messageText = NSLocalizedString(@"Restore Defaults?", @"");
	switch (COReadingKindForLoader(imageLoader)) {
		case COReadingFolder: alert.informativeText = NSLocalizedString(@"Reset folder settings", @""); break;
		case COReadingImages: alert.informativeText = NSLocalizedString(@"Reset image settings", @""); break;
		default: alert.informativeText = NSLocalizedString(@"Reset book settings", @""); break;
	}
	[alert addButtonWithTitle:NSLocalizedString(@"Restore Defaults", @"")];
	[alert addButtonWithTitle:NSLocalizedString(@"Cancel", @"")].keyEquivalent = @"\e";
	if ([alert runModal] == NSAlertFirstButtonReturn && sequence == readingSequence) [self deleteSettings:sender];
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
	if (self.isBookShelf || fitScreenMode == mode) return;
	[window disableFlushWindow];
	[self setDisplayFitMode:mode];
	if (secondImage) [self composeImage];
	else [imageView setImage:firstImage];
	if (bufferingMode == 0) [self lookaheadAndCompose];
	[window enableFlushWindow];
	[window flushWindowIfNeeded];
	[imageView setInfoString:message];
}

- (IBAction)fitToScreen:(id)sender { [self changeFitMode:0 message:@"Fit to Screen"]; }
- (IBAction)fitToScreenWidth:(id)sender { [self changeFitMode:1 message:@"Fit to Screen Width"]; }
- (IBAction)fitToScreenWidthDivide:(id)sender { [self changeFitMode:3 message:@"Fit to Screen Width(Divide)"]; }
- (IBAction)noScale:(id)sender { [self changeFitMode:2 message:@"No Scale"]; }

- (IBAction)rotateRight:(id)sender
{
	if (self.isBookShelf) return;
	rotateMode--;
	if (rotateMode < 0) {
		rotateMode = 3;
	}
	[imageView rotateRight];
}
- (IBAction)rotateLeft:(id)sender
{
	if (self.isBookShelf) return;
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
	[archiveNavigationStack removeAllObjects];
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
		[self cancelInFlightLoad];
		[defaults synchronize];

		[imageView setPageString:nil];
		[NSCursor setHiddenUntilMouseMoves:NO];
		[self clearDisplayedPages];
		
		[completeMutableArray release];
		completeMutableArray = nil;
		[self setCurrentBookPath:nil];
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
	if (openLinkMode==2) return;
	
	int result;
	if (openLinkMode==0) {
		result = (int)NSRunAlertPanel(NSLocalizedString(@"Open URL",@""),
									 NSLocalizedString(@"Open '%@' in default browser?",@""),
									 NSLocalizedString(@"OK",@""), 
									 NSLocalizedString(@"Cancel",@""), 
									 nil,
                                     url);
	} else {
		result = NSAlertDefaultReturn;
	}
	
	if(result == NSAlertDefaultReturn || result == NSAlertFirstButtonReturn) {
		 [[NSWorkspace sharedWorkspace] openURL:url];
	}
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
	return pageBar;
}

-(float)nowPar
{
	float count = [completeMutableArray count];
	float temp = nowPage;
	float par = temp/count;
	if (par > 1) {
		par = 0.0;
	}
	return par;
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

- (id)openSameFolderMenuItem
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

- (BOOL)co_sortModeSupportsDescending:(int)mode
{
	return mode != 1;
}

- (void)updateReadingMenus
{
	[self refreshShortcutGuide];
	COReadingKind kind = COReadingKindForLoader(imageLoader);
	NSArray *titles = COReadingModes(kind);
	readingDirectionMenu.title = COReadingDirectionTitle(kind);
	NSMenu *parent = readingDirectionMenu.supermenu;
	NSInteger parentIndex = [parent indexOfItemWithSubmenu:readingDirectionMenu];
	if (parentIndex >= 0 && parentIndex < parent.numberOfItems) [parent itemAtIndex:parentIndex].title = readingDirectionMenu.title;
	for (NSMenuItem *item in readingDirectionMenu.itemArray) {
		item.hidden = item.tag >= (NSInteger)titles.count;
		if (!item.hidden) item.title = titles[item.tag];
	}
	// Only a book's page order can be reversed. Date fields belong to files.
	for (NSMenuItem *item in readingSortMenu.itemArray) {
		if (item.tag == 4) {
			item.title = kind == COReadingBook ? NSLocalizedString(@"Page Order (Ascending)", @"") : NSLocalizedString(@"Ascending", @"");
			continue;
		}
		if (item.tag == 5) {
			item.title = kind == COReadingBook ? NSLocalizedString(@"Page Order (Descending)", @"") : NSLocalizedString(@"Descending", @"");
			break;
		}
		item.hidden = kind == COReadingBook;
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
	currentBookName = [[path lastPathComponent] retain];
	currentBookReference = [[self bookReferenceForPath:path] retain];
}

- (NSDictionary *)bookReferenceForPath:(NSString *)path
{
	NSData *alias = [self aliasDataFromPath:path];
	if (!alias) return nil;
	NSMutableDictionary *reference = [NSMutableDictionary dictionaryWithObjectsAndKeys:
		alias, @"alias", COPathForHistoryLookup(path), @"temppath", nil];
	reference[@"fileIdentity"] = COBookFileIdentity(path);
	return reference;
}

- (NSString *)pathForBookEntry:(NSDictionary *)entry
{
	NSString *path = [self pathFromAliasData:entry[@"alias"]];
	NSDictionary *identity = entry[@"fileIdentity"];
	if (!identity || !path || [identity isEqual:COBookFileIdentity(path)]) return path;
	NSString *renamed = CORenamedBookPath(entry);
	if (renamed) return renamed;
	// A missing path may still be useful for the user-confirmed recovery of a moved book.
	return [NSFileManager.defaultManager fileExistsAtPath:path] ? @"file not found" : path;
}

- (NSString*)pathFromAliasData:(NSData*)data
{
	return data.length ? [self pathFromAlias:[self aliasFromData:data]] : nil;
}
- (NSData*)aliasDataFromPath:(NSString*)path
{
	if (path == nil) {
		return nil;
	}
	return [self dataFromAlias:[self aliasFromPath:path]];
}
- (AliasHandle)aliasFromPath:(NSString *)fullPath
{
	if (fullPath == nil) {
		return nil;
	}
    OSStatus	anErr = noErr;
    FSRef		ref;
    
    CFURLRef	tempURL = NULL;
    Boolean	gotRef = false;
    
    tempURL = CFURLCreateWithFileSystemPath(kCFAllocatorDefault, (CFStringRef)fullPath,
                                            kCFURLPOSIXPathStyle, false);
    
    if (tempURL == NULL) {
        return nil;
    }
    
    gotRef = CFURLGetFSRef(tempURL, &ref);
    
    CFRelease(tempURL);
    
    if (gotRef == false) {
        return nil;
    }
	
    AliasHandle	alias = NULL;
    
    anErr = FSNewAlias(NULL, &ref, &alias);
    
    if (anErr != noErr) {
        return nil;
    }
    return alias;
}

- (NSData *)dataFromAlias:(AliasHandle)alias
{	
	CFDataRef	data = NULL;
    CFIndex	len;
    SInt8	handleState;
    
    if (alias == NULL) {
        return NULL;
    }
    
    len = GetHandleSize((Handle)alias);
    
    handleState = HGetState((Handle)alias);
    
    HLock((Handle)alias);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *) *alias, len);
    
    HSetState((Handle)alias, handleState);
    
	DisposeHandle((Handle) alias);
	
    return [(NSData*)data autorelease];
}


- (AliasHandle)aliasFromData:(NSData*)data
{
	CFIndex	len;
    Handle	handle = NULL;
    
    if (data == NULL) {
        return NULL;
    }
    /*
    len = CFDataGetLength((CFDataRef)data);
    
    handle = NewHandle(len);
    
    if ((handle != NULL) && (len > 0)) {
        HLock(handle);
        //BlockMoveData(CFDataGetBytePtr((CFDataRef)data), *handle, len);
        memmove((void *)CFDataGetBytePtr((CFDataRef)data), (void *)*handle, len);
        HUnlock(handle);
    }
    */
    len = CFDataGetLength((CFDataRef)data);
    
    PtrToHand(CFDataGetBytePtr((CFDataRef)data), (Handle*)&handle, len);
    
    return (AliasHandle)handle;
}
- (NSString *)pathFromAlias:(AliasHandle)alias
{
	if (!alias) return nil;
	FSRef ref;
	Boolean changed;
	CFStringRef path = NULL;
	if (FSResolveAliasWithMountFlags(NULL, alias, &ref, &changed, kResolveAliasFileNoUI) == noErr) {
		CFURLRef url = CFURLCreateFromFSRef(NULL, &ref);
		if (url) {
			path = CFURLCopyFileSystemPath(url, kCFURLPOSIXPathStyle);
			CFRelease(url);
		}
	}
	if (!path) FSCopyAliasInfo(alias, NULL, NULL, &path, NULL, NULL);
	DisposeHandle((Handle)alias);
	return path ? [(NSString *)path autorelease] : @"file not found";
}

#pragma mark searchFrom

- (BOOL)bookEntry:(NSDictionary *)entry matchesPath:(NSString *)path
{
	NSDictionary *identity = entry[@"fileIdentity"];
	if (identity && currentBookReference[@"fileIdentity"] && [currentBookPath isEqualToString:path]) {
		if (![identity isEqual:currentBookReference[@"fileIdentity"]]) return NO;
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
	NSDictionary *books = [defaults dictionaryForKey:@"BookSettings"];
	if (key) *key = nil;
	for (int pass = 0; pass < 2; pass++) {
		for (NSString *name in books) {
			NSDictionary *book = books[name];
			if (loader ? ![COReadingSequence settings:book matchLoader:loader defaultRecursive:readSubFolder] :
				(book[@"photoSequence"] || book[@"shelfReadSubFolder"] || (book[@"directoryRecursive"] && [book[@"directoryRecursive"] boolValue] != readSubFolder))) continue;
			if (COPathsEqualForHistoryLookup(book[@"temppath"], path) != (pass == 0)) continue;
			if (![self bookEntry:book matchesPath:path]) continue;
			if (key) *key = name;
			return book;
		}
	}
	return nil;
}

- (id)searchFromBookSettings:(NSString *)path key:(NSString **)key
{
	COImageLoader *loader = [path isEqualToString:currentBookPath] ? imageLoader : nil;
	NSString *name = nil;
	NSDictionary *book = [self bookSettingsAtPath:path key:&name loader:loader];
	if (key) *key = name;
	if (!book) return nil;
	NSDictionary *updated = [self bookEntry:book updatedForPath:path];
	if (updated != book) {
		NSMutableDictionary *books = [NSMutableDictionary dictionaryWithDictionary:[defaults dictionaryForKey:@"BookSettings"]];
		books[name] = updated;
		[defaults setObject:books forKey:@"BookSettings"];
	}
	return updated;
}

- (NSDictionary *)historyEntry:(NSString *)list path:(NSString *)path index:(int *)index
{
	NSArray *items = [defaults arrayForKey:list];
	if (index) *index = -1;
	for (int pass = 0; pass < 2; pass++) {
		for (NSUInteger i = 0; i < items.count; i++) {
			NSDictionary *entry = items[i];
			if (COPathsEqualForHistoryLookup(entry[@"temppath"], path) != (pass == 0)) continue;
			if (![self bookEntry:entry matchesPath:path]) continue;
			if (index) *index = (int)i;
			return entry;
		}
	}
	return nil;
}

- (id)searchHistory:(NSString *)list path:(NSString *)path index:(int *)index
{
	int found;
	NSDictionary *entry = [self historyEntry:list path:path index:&found];
	if (index) *index = found;
	if (!entry) return nil;
	NSDictionary *updated = [self bookEntry:entry updatedForPath:path];
	if (updated != entry) {
		NSMutableArray *items = [NSMutableArray arrayWithArray:[defaults arrayForKey:list]];
		items[found] = updated;
		[defaults setObject:items forKey:list];
	}
	return updated;
}

- (id)searchFromRecentItems:(NSString *)path index:(int *)index
{
	return [self searchHistory:@"RecentItems" path:path index:index];
}

- (id)searchFromLastPages:(NSString *)path index:(int *)index
{
	return [self searchHistory:@"LastPages" path:path index:index];
}

- (COBookPresentation *)presentationForLoader:(COImageLoader *)loader
{
	NSString *path = loader.filePath, *key = nil, *recovery = nil;
	NSDictionary *settings = [self bookSettingsAtPath:path key:&key loader:loader];
	if (!settings) {
		NSDictionary *books = [defaults dictionaryForKey:@"BookSettings"];
		for (NSString *name in books) {
			NSDictionary *saved = books[name];
			if (![COReadingSequence settings:saved matchLoader:loader defaultRecursive:readSubFolder]) continue;
			if (saved[@"temppath"] && !COPathsEqualForHistoryLookup([saved[@"temppath"] lastPathComponent], path.lastPathComponent)) continue;
			NSString *previous = [self pathForBookEntry:saved];
			if (!COPathsEqualForHistoryLookup(previous.lastPathComponent, path.lastPathComponent) ||
				[NSFileManager.defaultManager fileExistsAtPath:previous]) continue;

			NSInteger result = NSRunAlertPanel(NSLocalizedString(@"Setting is not found", @""),
				NSLocalizedString(@"Setting of %@ is not found.\nDo you want to use a setting of %@ ?", @""),
				NSLocalizedString(@"OK", @""), NSLocalizedString(@"Cancel", @""), nil, path, previous);
			if (result != NSAlertDefaultReturn && result != NSAlertFirstButtonReturn) continue;
			key = name;
			settings = saved;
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
	NSArray *shuffle = COReadingKindForLoader(loader) == COReadingFolder ?
		[readingSession shuffledNamesForFolder:path reference:reference] : nil;
	COBookPresentation *presentation = [[[COBookPresentation alloc] initWithLoader:loader settings:settings
		defaults:defaults folderShuffle:shuffle] autorelease];
	if (recovery || !COPathsEqualForHistoryLookup(settings[@"temppath"], path)) presentation.settingsKeyToRepair = key;
	presentation.recoveryPath = recovery;
	return presentation;
}

- (void)commitSettingsForPresentation:(COBookPresentation *)presentation
{
	NSString *name = presentation.settingsKeyToRepair;
	if (!name || !currentBookReference) return;
	NSDictionary *books = [defaults dictionaryForKey:@"BookSettings"];
	// A bookmark edit during the read must not be overwritten by the snapshot.
	if (![books[name] isEqual:presentation.settings]) return;
	if (presentation.recoveryPath) {
		for (NSString *list in @[@"LastPages", @"RecentItems"]) {
			int index;
			NSDictionary *entry = [self historyEntry:list path:presentation.recoveryPath index:&index];
			if (!entry) continue;
			NSMutableDictionary *updated = [NSMutableDictionary dictionaryWithDictionary:currentBookReference];
			updated[@"page"] = entry[@"page"];
			NSMutableArray *items = [NSMutableArray arrayWithArray:[defaults arrayForKey:list]];
			items[index] = updated;
			[defaults setObject:items forKey:list];
		}
	}
	NSMutableDictionary *book = [NSMutableDictionary dictionaryWithDictionary:presentation.settings];
	[book removeObjectForKey:@"fileIdentity"];
	[book addEntriesFromDictionary:currentBookReference];
	NSMutableDictionary *updatedBooks = [NSMutableDictionary dictionaryWithDictionary:books];
	updatedBooks[name] = book;
	[defaults setObject:updatedBooks forKey:@"BookSettings"];
}
@end

@implementation Controller(private)
- (void)checkCurrentFolderUpdated
{
	if (changeCurrentFolderMode==2) return;
	
	if (currentBookPath!=nil) {
		NSString *oldSuperPath = [currentBookPath stringByDeletingLastPathComponent];
		
		NSString *tmpCurrentPath = [self pathForBookEntry:currentBookReference];
		NSString *superPath = [tmpCurrentPath stringByDeletingLastPathComponent];
		
		BOOL updateMenu = NO;
		if (![oldSuperPath isEqualToString:superPath]) {
			
			int result;
			if (changeCurrentFolderMode==0) {
				result = (int)NSRunAlertPanel(NSLocalizedString(@"Change current folder",@""),
											 NSLocalizedString(@"The current opening book was moved. Are you sure you want to change current folder?",@""),
											 NSLocalizedString(@"OK",@""), 
											 NSLocalizedString(@"Cancel",@""), 
											 nil);
			} else {
				result = NSAlertDefaultReturn;
			}
			
			if(result == NSAlertDefaultReturn || result == NSAlertFirstButtonReturn) {
				updateMenu = YES;
			} else {
				NSEnumerator *enumerator = [[[openSameFolderMenuItem submenu] itemArray] objectEnumerator];
				id object;
				while (object = [enumerator nextObject]) {
					if ([object state] == NSControlStateValueOn){
						[object setEnabled:NO];
						break;
					}
				}
			}
		} else {
            NSDate *updateDate = [[[NSFileManager defaultManager] attributesOfItemAtPath:[superPath stringByResolvingSymlinksInPath] error:nil] fileModificationDate];
			NSComparisonResult res = [lastSameFolderMenuUpdate compare:updateDate];
			if (res == NSOrderedAscending) {
				updateMenu = YES;
			}
		}
		if (updateMenu) {
			[self setSameFolderMenu:YES];
		}
	}
	
}

@end
