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

static BOOL COCanPair(NSSize originalSize, int page, NSArray *marksArray, int singleSetting);
static NSImage *COComposeSpread(NSImage *image1, NSImage *image2, NSRect fullscreenRect,
	int fitScreenMode, int maxEnlargement, int interpolation, int readMode);

static NSMenu *COFindSortMenu(NSMenu *menu)
{
	NSEnumerator *enu = [[menu itemArray] objectEnumerator];
	NSMenuItem *item;
	while (item = [enu nextObject]) {
		if ([item action] == @selector(changeSortModeMenu:)) {
			return menu;
		}
		if ([item submenu]) {
			NSMenu *foundMenu = COFindSortMenu([item submenu]);
			if (foundMenu) {
				return foundMenu;
			}
		}
	}
	return nil;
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
	COPositionKeyboard *positionKeyboard;
}
- (void)clearShelfCovers;
- (COBookPresentation *)presentationForLoader:(COImageLoader *)loader;
- (void)commitSettingsForPresentation:(COBookPresentation *)presentation;
- (NSDictionary *)historyEntry:(NSString *)list path:(NSString *)path index:(int *)index;
- (void)openPageLoadDidFinish:(NSDictionary *)loadInfo;
- (void)applyLayoutSettings;
- (void)updateReadingLocation;
- (void)setDisplayFitMode:(int)mode;
- (void)setCurrentBookPath:(NSString *)path;
- (BOOL)co_sortModeSupportsDescending:(int)mode;
- (void)co_installSortMenuIfNeeded;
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
	[self co_installSortMenuIfNeeded];
	[self installSlideshowIntervalsInMenu:[[NSApp.mainMenu itemWithTitle:NSLocalizedString(@"Slideshow", @"")] submenu]];
	
	fitScreenMode = 0;
	rotateMode=0;
	
	if (![defaults arrayForKey:@"KeyArray"]) [PreferenceController setDefaultKeyArray];
	if (![defaults arrayForKey:@"KeyArrayMode2"]) [PreferenceController setDefaultKeyArrayMode2];
	if (![defaults arrayForKey:@"KeyArrayMode3"]) [PreferenceController setDefaultKeyArrayMode3];
	[PreferenceController installSwitchbackKeyBindingsIfNeededInDefaults:defaults];
	[PreferenceController migrateVerticalKeyBindingsIfNeededInDefaults:defaults];
	[PreferenceController installHierarchyKeyBindingsIfNeededInDefaults:defaults];
	keyArray = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArray"]];
	keyArrayMode2 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArrayMode2"]];
	keyArrayMode3 = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArrayMode3"]];
	if (![defaults boolForKey:@"DidInstallFullscreenKeyBindingV160"]) {
		[PreferenceController addDefaultFullscreenKeyBindingIfPossibleToArray:keyArray];
		[defaults setObject:keyArray forKey:@"KeyArray"];
		[defaults setBool:YES forKey:@"DidInstallFullscreenKeyBindingV160"];
	}
	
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
	
	NSEnumerator *enu = [keyArray objectEnumerator];
	id dic;
	id newDic;
	while (dic = [enu nextObject]) {
		if (![dic valueForKey:@"value"]) {
			switch ([[dic objectForKey:@"action"] intValue]) {
				case 13: case 14:
					newDic = [NSMutableDictionary dictionaryWithDictionary:dic];
					[newDic setObject:[NSNumber numberWithInt:skipPage] forKey:@"value"];
					[keyArray replaceObjectAtIndex:[keyArray indexOfObject:dic] withObject:newDic];
					break;
				default:
					break;
			}
		}
	}
	[defaults setObject:keyArray forKey:@"KeyArray"];
	enu = [mouseArray objectEnumerator];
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
	
	
	readMode = (int)[defaults integerForKey:@"ReadMode"];
	[defaults setInteger:readMode forKey:@"ReadMode"];
	

	
	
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
		unichar plus = kRemoteButtonPlus;
		unichar minus = kRemoteButtonMinus;
		unichar menu = kRemoteButtonMenu;
		unichar play = kRemoteButtonPlay;
		unichar right = kRemoteButtonRight;
		unichar left = kRemoteButtonLeft;
		 NSArray *numericKeyArray = [[NSMutableArray alloc] initWithObjects:
			 [NSDictionary dictionaryWithObjectsAndKeys:
				 [NSNumber numberWithInt:39],@"action",@"0",@"keyname", [NSString stringWithFormat:@"0"],@"key",
				 [NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:0],@"value",
				 nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"1",@"keyname", [NSString stringWithFormat:@"1"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:10],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"2",@"keyname", [NSString stringWithFormat:@"2"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:20],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"3",@"keyname", [NSString stringWithFormat:@"3"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:30],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"4",@"keyname", [NSString stringWithFormat:@"4"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:40],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"5",@"keyname", [NSString stringWithFormat:@"5"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:50],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"6",@"keyname", [NSString stringWithFormat:@"6"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:60],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"7",@"keyname", [NSString stringWithFormat:@"7"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:70],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"8",@"keyname", [NSString stringWithFormat:@"8"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:80],@"value",
				nil],
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:39],@"action",@"9",@"keyname", [NSString stringWithFormat:@"9"],@"key",
				[NSNumber numberWithInt:0],@"modifier",[NSNumber numberWithInt:90],@"value",
				nil],
			 
			 [NSDictionary dictionaryWithObjectsAndKeys:
				 [NSNumber numberWithInt:7],@"action",
				 @"AppleRemote Volume up",@"keyname", [NSString stringWithCharacters:&plus length:1],@"key",
				 [NSNumber numberWithInt:100],@"modifier",
				 nil],
			 [NSDictionary dictionaryWithObjectsAndKeys:
				 [NSNumber numberWithInt:6],@"action",
				 @"AppleRemote Volume down",@"keyname", [NSString stringWithCharacters:&minus length:1],@"key",
				 [NSNumber numberWithInt:100],@"modifier",
				 nil],
			 [NSDictionary dictionaryWithObjectsAndKeys:
				 [NSNumber numberWithInt:18],@"action",
				 @"AppleRemote Menu",@"keyname", [NSString stringWithCharacters:&menu length:1],@"key",
				 [NSNumber numberWithInt:100],@"modifier",
				 nil],
			 [NSDictionary dictionaryWithObjectsAndKeys:
				 [NSNumber numberWithInt:17],@"action",
				 @"AppleRemote Play",@"keyname", [NSString stringWithCharacters:&play length:1],@"key",
				 [NSNumber numberWithInt:100],@"modifier",
				 nil],
			 [NSDictionary dictionaryWithObjectsAndKeys:
				 [NSNumber numberWithInt:1],@"action",
				 @"AppleRemote Right",@"keyname", [NSString stringWithCharacters:&right length:1],@"key",
				 [NSNumber numberWithInt:100],@"modifier",
				 [NSNumber numberWithBool:YES],@"switchAction",
				 nil],
			 [NSDictionary dictionaryWithObjectsAndKeys:
				 [NSNumber numberWithInt:0],@"action",
				 @"AppleRemote Left",@"keyname", [NSString stringWithCharacters:&left length:1],@"key",
				 [NSNumber numberWithInt:100],@"modifier",
				 [NSNumber numberWithBool:YES],@"switchAction",
				 nil],
			nil];
		 [keyArray addObjectsFromArray:numericKeyArray];
		 [defaults setObject:keyArray forKey:@"KeyArray"];
		 [numericKeyArray release];
		 
		 if ([defaults objectForKey:@"PageBarBGColor"]) {
			 [defaults setObject:[NSArchiver archivedDataWithRootObject:
				 [[NSUnarchiver unarchiveObjectWithData:[defaults objectForKey:@"PageBarBGColor"]] colorWithAlphaComponent:0.8]] forKey:@"PageBarBGColor"];
		 }
	}
	if ([@"1.2b17" versionCompare:oldVersion] == NSOrderedDescending && [defaults stringForKey:@"Version"]) {
		[mouseArray addObject:
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:59],@"action",
				[NSNumber numberWithInt:1],@"button",
				[NSNumber numberWithInt:0],@"modifier",
				nil]];
		[mouseArray addObject:
			[NSDictionary dictionaryWithObjectsAndKeys:
				[NSNumber numberWithInt:59],@"action",
				[NSNumber numberWithInt:0],@"button",
				[NSNumber numberWithInt:4],@"modifier",
				nil]];
		[defaults setObject:mouseArray forKey:@"MouseArray"];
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


 - (void)applicationDidFinishLaunching:(NSNotification *)notification
{		
	NSEnumerator *enu = [keyArray objectEnumerator];
	id object;
	NSMutableArray *array = [NSMutableArray arrayWithArray:keyArray];
	[fullImagePanel setPageKey:array];
	[thumController setPageKey:array];
	
	NSMutableArray *array2 = [NSMutableArray array];
	enu = [mouseArrayMode2 objectEnumerator];
	while (object = [enu nextObject]) {
		if ([[object objectForKey:@"action"] intValue] == 41) {
			[array2 addObject:object];
		}
	}
	[imageView setDragScroll:array2 mode:1];
	
	NSMutableArray *array3 = [NSMutableArray array];
	enu = [mouseArrayMode3 objectEnumerator];
	while (object = [enu nextObject]) {
		if ([[object objectForKey:@"action"] intValue] == 41) {
			[array3 addObject:object];
		}
	}
	[imageView setDragScroll:array3 mode:2];
	[imageView setDragScroll:array3 mode:3];
	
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
	NSString *path = item[@"alias"] ? [self pathForBookEntry:item] : item[@"temppath"];
	if (!path.isAbsolutePath) return -1;
	if (item[@"fileIdentity"] && ![item[@"fileIdentity"] isEqual:COBookFileIdentity(path)]) return -1;
	NSUInteger found = COIndexOfPath(loader.pathArray, path);
	return found == NSNotFound ? -1 : (int)found;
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
	return preservedCoverPage ? @(preservedCoverPage) : [self savedPageForLoader:imageLoader historyPath:nil];
}

- (int)resumeIndexForLoader:(COImageLoader *)loader historyPath:(NSString *)path
{
	if (goToLastPageMode >= 2) return 0;
	int page = [self savedPageForLoader:loader historyPath:path].intValue;
	if (page <= 0 || page >= loader.itemCount) return 0;
	return goToLastPageMode == 0 && ![self confirmResumeAtPage:page] ? 0 : page;
}

- (NSArray *)bookmarksForLoader:(COImageLoader *)loader settings:(NSDictionary *)settings
{
	NSArray *bookmarks = settings[@"bookmarks"] ?: @[];
	if (![settings[COPagesListFoldersKey] boolValue]) bookmarks = [self bookmarksCountingFolders:bookmarks loader:loader];
	return loader.mode == COImageLoaderModeDirectory ? [self mappedShelfBookmarks:bookmarks loader:loader] : bookmarks;
}

- (BOOL)confirmResumeAtPage:(int)page
{
	NSInteger result = NSRunAlertPanel(NSLocalizedString(@"Go to the last page", @""),
		NSLocalizedString(@"Do you want to go to %i page?", @""),
		NSLocalizedString(@"OK", @""), NSLocalizedString(@"Cancel", @""), nil, page + 1);
	return result == NSAlertDefaultReturn || result == NSAlertFirstButtonReturn;
}

- (IBAction)openTheLastPage:(id)sender
{
	if ([imageView image]) {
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
	NSDictionary *item = bookmark[@"shelfItem"];
	NSNumber *recursive = item[@"recursive"] ?: settings[@"directoryRecursive"] ?: settings[@"shelfReadSubFolder"];
	BOOL photos = [item[@"photoSequence"] boolValue] || [settings[@"photoSequence"] boolValue] ||
		(recursive.boolValue && !settings[@"shelfReadSubFolder"] && (!item || [COImageLoader isPhotoPath:item[@"temppath"]]));
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": @[], @"readSubFolder": recursive ?: @NO, @"photoSequence": @(photos)
	}];
	if (bookmark[@"shelfItem"]) request[@"shelfItem"] = bookmark[@"shelfItem"];
	else if (bookmark) {
		request[@"requirePage"] = @YES;
		request[@"page"] = @([bookmark[@"page"] intValue] - 1);
	}
	[self startOpeningBookAtPath:path request:request];
}

- (void)endPendingNavigation
{
	@synchronized (self) { openPageLoadPending = NO; }
	[siblingMove.preparation cancel];
	[siblingMove release];
	siblingMove = nil;
	[openingFromPosition release];
	openingFromPosition = nil;
}

- (void)cancelPendingNavigation
{
	if (openPageLoadPending) [progressIndicator stopAnimation:self];
	[self endPendingNavigation];
}

- (void)cancelNavigationFrom:(COInputSurface)surface
{
	if (siblingMove && siblingMove.surface == surface) [self cancelPendingNavigation];
}

- (void)startOpeningBookAtPath:(NSString *)path request:(NSMutableDictionary *)loadInfo
{
	if (![path length]) return;
	if (siblingMove && siblingMove != loadInfo[@"move"]) [self cancelPendingNavigation];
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
	// Retain what was chosen before a single image is resolved to its parent folder.
	NSString *target = loadInfo[@"selectedImage"] ?: loadInfo[@"child"] ?: path;
	loadInfo[@"original"] = [[[COOriginalFile alloc] initWithPath:target] autorelease];
	[self endKeyRepeats];
	// Changing books from the original-size panel must not make it resign and close.
	if (![fullImagePanel isKeyWindow] && ![thumController isVisible]) [window makeKeyAndOrderFront:self];
	[progressIndicator startAnimation:self];
	[progressIndicator displayIfNeeded];

	BOOL directory = NO;
	[NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory];
	if (!directory && [COImageLoader isPhotoPath:path]) {
		loadInfo[@"selectedImage"] = path;
		path = [path stringByDeletingLastPathComponent];
	}
	if (loadInfo[@"selectedImage"]) loadInfo[@"photoSequence"] = @YES;
	loadInfo[@"sequence"] = @(sequence);
	loadInfo[@"path"] = path;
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
	NSString *path = [loadInfo objectForKey:@"path"];
	BOOL loadReadSubFolder = [[loadInfo objectForKey:@"readSubFolder"] boolValue];
	COImageLoader *newImageLoader = [loadInfo[@"photoSequence"] boolValue]
		? [[COImageLoader alloc] initForPhotosInDirectory:path readSubFolder:loadReadSubFolder controller:self]
		: [[COImageLoader alloc] initWithPath:path readSubFolder:loadReadSubFolder controller:self];
	// An explicitly opened nested book gets a new loader for a temporary
	// extraction, potentially from a password-protected outer archive.
	for (NSDictionary *parent in loadInfo[@"parents"]) {
		if (parent[@"owner"]) { [newImageLoader setInTempDir:YES]; break; }
	}
	NSMutableDictionary *resultInfo = [NSMutableDictionary dictionaryWithDictionary:loadInfo];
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
	COImageLoader *loader = info[@"loader"];
	if (move && (move != siblingMove || move.source != readingSequence || ![self isCurrentOpenPageLoadSequence:info[@"sequence"]])) return;
	if (!move || !loader || loader.mode < 0 || loader.itemCount < 1 || loader.showsEmptyPlaceholder || ![loader checkPassword]) {
		[self openPageLoadDidFinish:info];
		return;
	}
	COOriginalFile *original = info[@"original"];
	if (original && !original.isUnchanged) { [self cancelPendingNavigation]; return; }

	COBookPresentation *incoming = [self presentationForLoader:loader];
	NSDictionary *settings = incoming.settings;
	BOOL last = move.start == COSiblingLastPage;
	incoming.anchor = last ? loader.itemCount - 1 : move.start == COSiblingResume ?
		[self resumeIndexForLoader:loader historyPath:incoming.recoveryPath] : 0;
	// Restoring settings or asking to resume can run a nested event loop.
	if (move != siblingMove || ![self isCurrentOpenPageLoadSequence:info[@"sequence"]]) return;
	incoming.bookmarks = [self bookmarksForLoader:loader settings:settings];
	info[@"presentation"] = incoming;
	COReadingSequence *sequence = [[[COReadingSequence alloc] initWithLoader:loader outerArchive:nil] autorelease];
	NSOperation *read;
	if (thumController.isVisible) {
		NSMutableArray *marks = [NSMutableArray arrayWithArray:settings[@"marks"] ?: @[]];
		[Controller removeSupersededPagePairingsFrom:marks];
		int limit = singleSetting;
		read = [thumController prepareGridFor:sequence presentation:incoming fromEnd:last canPair:^BOOL(NSSize size, int page) {
			return COCanPair(size, page, marks, limit);
		}];
	} else if (loader.isBookShelf) {
		NSBlockOperation *cover = [loader.requests newPreviewOperation];
		__block NSOperation *owner = cover;
		[cover addExecutionBlock:^{
			incoming.cover = [loader.requests shelfCoverForItem:sequence.items[incoming.anchor] priority:COReadSelected owner:owner];
		}];
		read = [cover autorelease];
	} else {
		NSUInteger width = loader.supportsSpreads && incoming.readMode < 2 ? MIN(2, loader.itemCount) : 1;
		int first = last ? loader.itemCount - (int)width : incoming.anchor;
		read = [[[COReaderLoad alloc] initWithSequence:sequence index:first initial:@[] count:width prefetch:NO] autorelease];
	}
	move.preparation = read;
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
	if (move && (move != siblingMove || move.source != readingSequence)) return;
	COOriginalFile *original = loadInfo[@"original"];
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
		if (loadInfo[@"switchbackItems"] || move) NSBeep();
		if (!currentBookPath) [window performClose:self];
		return;
	}

	// A bookmark requires its exact destination. Ordinary opens may fall back to the first page.
	// A switchback also requires the remembered images, wherever this book now orders them.
	NSDictionary *shelfItem = loadInfo[@"shelfItem"];
	int shelfIndex = [self indexForShelfItem:shelfItem loader:newImageLoader];
	NSArray *switchbackItems = shelfItem ? nil : loadInfo[@"switchbackItems"];
	BOOL missingSwitchbackItems = switchbackItems && !newImageLoader.showsEmptyPlaceholder &&
		![[NSSet setWithArray:switchbackItems] isSubsetOfSet:[NSSet setWithArray:COItemsRelativeToBook([newImageLoader pathArray], loadInfo[@"path"])]];
	NSString *child = loadInfo[@"child"];
	NSString *target = selectedImage ?: child;
	NSUInteger targetIndex = COIndexOfPath(newImageLoader.pathArray, target);
	BOOL olderNumbering = loadInfo[@"pageRecord"] && ![loadInfo[@"pageRecord"][COPagesListFoldersKey] boolValue];
	int availablePages = newImageLoader.itemCount - (olderNumbering ? (int)newImageLoader.listedFolders.count : 0);
	if ((shelfItem && shelfIndex < 0) ||
		(target && targetIndex == NSNotFound) ||
		([loadInfo[@"requireContent"] boolValue] && newImageLoader.showsEmptyPlaceholder) ||
		([loadInfo[@"requirePage"] boolValue] && (missingSwitchbackItems || newImageLoader.showsEmptyPlaceholder || (!shelfItem && (page < 0 || page >= availablePages))))) {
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
	// Keep the switchback positions aside while the books change; sorting the new book must not clear them.
	NSRange previousRange = switchbackRange, previousReturnRange = switchbackReturnRange;
	NSDictionary *previousBook = [[switchbackBook retain] autorelease];
	NSDictionary *previousReturnBook = [[switchbackReturnBook retain] autorelease];
	[self clearSwitchback];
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
		if (enteringChild && self.isBookShelf && !selectedImage) {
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
	
	sortMode = preShuffleSortMode = incoming.sortMode;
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
	NSRange switchbackTarget = NSMakeRange(0, 0);
	NSDictionary *switchbackDestination = [loadInfo[@"switchbackToReturn"] boolValue] ? previousReturnBook : previousBook;
	if (shelfItem && loadInfo[@"switchbackItems"]) {
		switchbackTarget = NSMakeRange(page, 1);
		if ([loadInfo[@"switchbackToReturn"] boolValue]) previousReturnRange = switchbackTarget;
		else previousRange = switchbackTarget;
	} else if (switchbackItems) {
		NSArray *items = COItemsRelativeToBook(completeMutableArray, currentBookPath);
		NSUInteger first = [items indexOfObject:switchbackItems.firstObject];
		NSRange found = NSMakeRange(first, switchbackItems.count);
		if (first != NSNotFound && NSMaxRange(found) <= items.count &&
			[[items subarrayWithRange:found] isEqualToArray:switchbackItems]) {
			switchbackTarget = found;
			page = (int)found.location;
			if ([loadInfo[@"switchbackToReturn"] boolValue]) previousReturnRange = found;
			else previousRange = found;
		}
	}
	if (loadInfo[@"switchbackReturn"]) {
		previousReturnBook = loadInfo[@"switchbackReturn"];
		previousReturnRange = [loadInfo[@"switchbackReturnRange"] rangeValue];
	}
	[self setSwitchbackBook:previousBook range:[self validSwitchbackRange:previousRange inBook:previousBook]];
	if (switchbackRange.length) {
		[self setSwitchbackReturnBook:previousReturnBook range:[self validSwitchbackRange:previousReturnRange inBook:previousReturnBook]];
	}

	if (child) page = (int)[completeMutableArray indexOfObject:child];
	if (selectedImage) page = (int)[completeMutableArray indexOfObject:selectedImage];
	nowPage = !last && page >= 0 && page < [self pageCount] ? page : 0;
	readMode = incoming.readMode;
	BOOL earlier = ![settings[COPagesListFoldersKey] boolValue];
	[marksArray setArray:earlier ? [self marksCountingFolders:settings[@"marks"]] : settings[@"marks"] ?: @[]];
	[Controller removeSupersededPagePairingsFrom:marksArray];
	[bookmarkArray setArray:incoming.bookmarks ?: [self bookmarksForLoader:imageLoader settings:settings]];

	[imageView setPageString:nil];
	[window setTitle:currentBookName];
	
	[composedImage release];
	composedImage = nil;
	
	
	[self setBookmarkMenu];
	
	[thumController setImageLoader:imageLoader];
	[thumController setmaxCacheCount:(int)[defaults integerForKey:@"ThumbnailCache"]];
	
	
	[progressIndicator stopAnimation:self];
	//[imageView displayRect:rect];
	[window updateTrackingRect];
	[self viewSet];
	if (incoming.pages.count) {
		nowPage = last ? self.pageCount - (int)incoming.pages.count : incoming.anchor;
		[imageMutableArray setArray:incoming.pages];
		for (int i = 0; i < incoming.pages.count; ++i)
			[self co_insertImageCacheEntryForIndex:nowPage + i image:incoming.pages[i]];
		if (last && incoming.pages.count == 2 && ![self bufferFormsPair]) {
			[imageMutableArray removeObjectAtIndex:0];
			nowPage++;
		}
		[self imageDisplay];
		if (last) [self goToLast];
	} else if (last) {
		// The destination book's reading mode and pairing overrides are now available.
		[self goToLast];
	} else if (switchbackTarget.length) {
		[self requestExactRange:switchbackTarget completion:^(BOOL success) {
			if (success) [self restoreScrollOfSwitchbackBook:switchbackDestination];
			else {
				NSBeep();
				[self goTo:(int)switchbackTarget.location array:nil];
			}
		}];
	} else {
		if (switchbackItems) NSBeep();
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
	
	if ([thumController isVisible] || (!selectedImage && [defaults boolForKey:@"ShowThumbnailWhenOpen"]))
		[thumController showThumbnail:self.thumbnailAnchorPage prepared:incoming.grid];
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
	
	if (![imageView image]) {
		NSMenuItem *menuItem;
		menuItem=[[NSMenuItem alloc] init];
		[menuItem setTitle:NSLocalizedString(@"Open the last page", @"")];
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
	[readingAnchor release];
	readingAnchor = nil;
	[self endKeyRepeats];
	NSString *outer = nil;
	for (NSDictionary *entry in archiveNavigationStack) {
		if (entry[@"owner"]) { outer = entry[@"path"]; break; }
	}
	[readingSequence release];
	readingSequence = [[COReadingSequence alloc] initWithLoader:imageLoader outerArchive:outer];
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
	[lastSameFolderMenuUpdate release];
	[siblingOrder release];
	[parentOrder release];
	[siblingMove release];
	[readingAnchor release];
	[positionKeyboard release];
	[super dealloc];
}

- (void)positionKeyboardChanged:(NSNotification *)notification
{
	[self endKeyRepeats];
	[positionKeyboard release];
	positionKeyboard = nil;
	[thumController refreshPositionKeys];
	[imageView refreshMovingShelfKeys];
	[imageView setNeedsDisplay:YES];
}

- (BOOL)showsPositionKeys
{
	return ![defaults boolForKey:@"HidePositionKeys"];
}

- (IBAction)togglePositionKeys:(id)sender
{
	[defaults setBool:self.showsPositionKeys forKey:@"HidePositionKeys"];
	[imageView refreshMovingShelfKeys];
	[imageView setNeedsDisplay:YES];
	[thumController updatePositionKeyVisibility];
}

- (BOOL)openSelectedItem
{
	return [self openPosition:self.selectedPosition restorePage:self.restorePageForCurrentDisplay];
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

- (COParentListing *)parentListing
{
	NSDictionary *archive = [self enclosingArchive];
	NSString *child = archive ? currentBookPath : [self parentChildPath];
	if (!child) return nil;
	NSString *path = archive[@"path"] ?: child.stringByDeletingLastPathComponent;
	COFolderOrder *order = COPathsEqualForHistoryLookup(path, parentOrder.path) ? parentOrder :
		[[[COFolderOrder alloc] initWithPath:path defaults:defaults] autorelease];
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
	[self startOpeningBookAtPath:child.stringByDeletingLastPathComponent request:
		[NSMutableDictionary dictionaryWithDictionary:@{@"parents": @[], @"child": child, @"page": @0, @"requireContent": @YES, @"readSubFolder": @NO}]];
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
	return imageLoader.supportsSpreads && readMode < 2;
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
	[imageView finishShelfMotion];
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
			if (!COCanPair(left.size, page, pairings, limit) || !COCanPair(right.size, page + 1, pairings, limit)) return nil;
			return COComposeSpread(right, left, screen, fit, enlargement, quality, mode);
		};
	}
	if (!prefetch) {
		// Preserve the visible page's identity (including hit tests) until
		// the new originals arrive. A newly opened book has no previous page.
		if (nowPage > 0) preservedCoverPage = 0;
		nowPage = displayedEnd ?: nowPage + 1;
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

- (void)collectReadyPages
{
	if (!readerLoad.finished) return;
	COReaderLoad *load = [readerLoad autorelease];
	readerLoad = nil;
	if (load.cancelled || load.sequence != readingSequence ||
		(load.prefetch && load.index != nowPage)) return;
	// A book chosen while a spread was loading supersedes any deferred
	// keystrokes. Keep the page itself available if opening that book fails.
	if (self.isOpeningBook) {
		load.step = COReaderStay;
		load.pairOnArrival = NO;
		load.scrollToEnd = NO;
		load.showOriginal = NO;
	}
	if (load.exactCount) {
		if (load.exactCount != load.pages.count) {
			load.exactCompletion(NO);
			return;
		}
		[self cancelWheelMove];
	}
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
		if (load.backwardPair && imageMutableArray.count >= 2 &&
			(![self isSmallImage:imageMutableArray[0] page:nowPage + 1] ||
			 ![self isSmallImage:imageMutableArray[1] page:nowPage + 2])) {
			[imageMutableArray removeObjectAtIndex:0];
			nowPage++;
			[self clearComposedImage];
		}
		NSUInteger width = load.exactCount ?: ([self bufferFormsPair] ? 2 : 1);
		// Resolve a deferred step once, using the actual spread. Publish the
		// edge before leaving so a rejected move keeps the right page.
		COReadingStep step = { .kind = COStay };
		if (load.step && !load.pairOnArrival && !load.exactCount) {
			NSRange range = NSMakeRange(nowPage, load.step == COReaderHalfNext ? 1 : width);
			step = [self stepFromRange:range count:self.pageCount forward:load.step > 0];
			if (step.kind == COMoveWithin) {
				if (step.forward) [self goTo:step.index array:nil];
				else [self displayPreviousRange:[ViewerPageNavigation previousRangeEndingAt:step.index
					spread:self.readsSpreads half:load.step == COReaderHalfPrevious] scrollToEnd:load.scrollToEnd];
				return;
			}
		}
		if (load.exactCount) {
			[self displayBufferedPages:load.exactCount composed:nil];
			load.exactCompletion(YES);
		} else [self displayBufferedPages:width composed:composedImage];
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
	return [self isSmallImageOfSize:image.size page:page];
}

- (BOOL)isSmallImageOfSize:(NSSize)originalSize page:(int)page
{
	return imageLoader.supportsSpreads && COCanPair(originalSize, page, marksArray, singleSetting);
}

static BOOL COCanPair(NSSize originalSize, int page, NSArray *marksArray, int singleSetting)
{
	if ([marksArray count] > 0 && page >= 0) {
		if ([marksArray containsObject:[NSString stringWithFormat:@"%i",page]]) {
			return NO;
		}
		if ([marksArray containsObject:[NSString stringWithFormat:@"%i-%i",page,page+1]]) {
			return YES;
		}
		if ([marksArray containsObject:[NSString stringWithFormat:@"%i-%i",page-1,page]]) {
			return YES;
		}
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
	displayedEnd = 0;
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
	displayedEnd = nowPage;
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
		[self isSmallImage:imageMutableArray[0] page:nowPage + 1] &&
		[self isSmallImage:imageMutableArray[1] page:nowPage + 2];
}

- (void)acceptMoveToPage:(int)index
{
	// Compare intentions here. A delayed decode must never cancel an open
	// issued after that decode was scheduled.
	[readingAnchor release];
	readingAnchor = nil;
	if (siblingMove || (openingFromPosition &&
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

static NSString *COPageNumbers(NSRange pages)
{
	if (pages.length == 1) return @(pages.location + 1).stringValue;
	return [NSString stringWithFormat:@"%lu–%lu", (unsigned long)pages.location + 1, (unsigned long)NSMaxRange(pages)];
}

- (NSRange)currentDisplayRange
{
	if ((!firstImage && !self.isBookShelf) || !imageLoader || imageLoader.showsEmptyPlaceholder || [imageView pageMover]) return NSMakeRange(0, 0);
	if (window && (!window.isKeyWindow || [window.firstResponder isKindOfClass:NSText.class])) return NSMakeRange(0, 0);
	int first = [self co_firstImagePageIndex];
	if (first < 0 || nowPage > [self pageCount]) return NSMakeRange(0, 0);
	return NSMakeRange(first, secondImage ? 2 : 1);
}

// Page items carry the book's path, which changes when the book is renamed.
static NSArray *COItemsRelativeToBook(NSArray *items, NSString *bookPath)
{
	NSString *prefix = [bookPath stringByAppendingString:@"/"];
	NSMutableArray *relative = [NSMutableArray arrayWithCapacity:items.count];
	for (id item in items) {
		BOOL inBook = [item isKindOfClass:NSString.class] && [item hasPrefix:prefix];
		[relative addObject:inBook ? [item substringFromIndex:prefix.length] : item];
	}
	return relative;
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

- (NSDictionary *)switchbackBookForRange:(NSRange)range
{
	if (!currentBookPath || NSMaxRange(range) > completeMutableArray.count) return nil;
	NSMutableDictionary *book = [NSMutableDictionary dictionaryWithDictionary:@{
		@"path": currentBookPath,
		@"name": COShortBookTitle(currentBookName ?: currentBookPath.lastPathComponent),
		@"parents": [[archiveNavigationStack copy] autorelease],
		@"items": COItemsRelativeToBook([completeMutableArray subarrayWithRange:range], currentBookPath)
	}];
	if (currentBookReference) book[@"reference"] = currentBookReference;
	if (self.isBookShelf) book[@"shelfItem"] = [self shelfItemAtIndex:(int)range.location];
	if (imageLoader.isPhotoSequence) book[@"photoSequence"] = @YES;
	if (imageLoader.mode == COImageLoaderModeDirectory) book[@"readSubFolder"] = @(imageLoader.readSubFolder);
	book[@"fitScreenMode"] = @(fitScreenMode);
	NSValue *scroll = [imageView scrollFraction];
	if (scroll) book[@"scroll"] = scroll;
	return book;
}

// The scroll position is restored only in the display mode it was recorded in.
- (void)restoreScrollOfSwitchbackBook:(NSDictionary *)book
{
	NSValue *scroll = book[@"scroll"];
	if (scroll && [book[@"fitScreenMode"] intValue] == fitScreenMode) [imageView scrollToFraction:scroll.pointValue];
}

// Only ⌥B sets the remembered position. B never replaces it.
- (void)setSwitchbackBook:(NSDictionary *)book range:(NSRange)range
{
	if (!range.length) book = nil;
	[book retain];
	[switchbackBook release];
	switchbackBook = book;
	switchbackRange = book ? range : NSMakeRange(0, 0);
	if (!book) [self setSwitchbackReturnBook:nil range:NSMakeRange(0, 0)];
}

// The position B left to reach the remembered one, and where B leads from there.
- (void)setSwitchbackReturnBook:(NSDictionary *)book range:(NSRange)range
{
	if (!range.length) book = nil;
	[book retain];
	[switchbackReturnBook release];
	switchbackReturnBook = book;
	switchbackReturnRange = book ? range : NSMakeRange(0, 0);
}

- (void)clearSwitchback
{
	[self setSwitchbackBook:nil range:NSMakeRange(0, 0)];
}

// A position in another book survives; one in this book survives only if its pages are unchanged.
- (NSRange)validSwitchbackRange:(NSRange)range inBook:(NSDictionary *)book
{
	if (!book || !range.length) return NSMakeRange(0, 0);
	if (![self switchbackBook:book isBookAtPath:currentBookPath parents:archiveNavigationStack]) return range;
	if (book[@"shelfItem"]) {
		int index = [self indexForShelfItem:book[@"shelfItem"] loader:imageLoader];
		return index < 0 ? NSMakeRange(0, 0) : NSMakeRange(index, 1);
	}
	if (NSMaxRange(range) > completeMutableArray.count) return NSMakeRange(0, 0);
	NSArray *items = COItemsRelativeToBook([completeMutableArray subarrayWithRange:range], currentBookPath);
	return [book[@"items"] isEqualToArray:items] ? range : NSMakeRange(0, 0);
}

- (void)remapShelfPositions
{
	[bookmarkArray setArray:[self mappedShelfBookmarks:bookmarkArray]];
	[self setBookmarkMenu];
	[self setSwitchbackBook:switchbackBook range:[self validSwitchbackRange:switchbackRange inBook:switchbackBook]];
	if (switchbackRange.length)
		[self setSwitchbackReturnBook:switchbackReturnBook range:[self validSwitchbackRange:switchbackReturnRange inBook:switchbackReturnBook]];
}

- (void)forgetSwitchbackPositionsInCurrentBook
{
	if ([self switchbackBookIsCurrent]) [self clearSwitchback];
	else if ([self switchbackBook:switchbackReturnBook isBookAtPath:currentBookPath parents:archiveNavigationStack]) {
		[self setSwitchbackReturnBook:nil range:NSMakeRange(0, 0)];
	}
}

- (BOOL)switchbackBook:(NSDictionary *)book isBookAtPath:(NSString *)path parents:(NSArray *)parents
{
	if (!book || !path) return NO;
	if ((book[@"shelfItem"] != nil) != self.isBookShelf) return NO;
	if ([book[@"photoSequence"] boolValue] != imageLoader.isPhotoSequence) return NO;
	if (book[@"readSubFolder"] && [book[@"readSubFolder"] boolValue] != imageLoader.readSubFolder) return NO;
	if (![COArchiveParentPaths(book[@"parents"]) isEqualToArray:COArchiveParentPaths(parents)]) return NO;
	NSDictionary *reference = book[@"reference"];
	return reference ? [self bookEntry:reference matchesPath:path] : [book[@"path"] isEqualToString:path];
}

- (BOOL)switchbackBookIsCurrent
{
	return [self switchbackBook:switchbackBook isBookAtPath:currentBookPath parents:archiveNavigationStack];
}

- (NSString *)pathForSwitchbackBook:(NSDictionary *)book
{
	// Nested archives are reopened through their parents, so their extracted path is kept as is.
	NSDictionary *reference = [book[@"parents"] count] ? nil : book[@"reference"];
	NSString *path = reference ? [self pathForBookEntry:reference] : nil;
	return [NSFileManager.defaultManager fileExistsAtPath:path] ? path : book[@"path"];
}

- (void)rememberCurrentPosition
{
	NSRange current = [self currentDisplayRange];
	if (!current.length) return;
	[self setSwitchbackBook:[self switchbackBookForRange:current] range:current];
	[self setSwitchbackReturnBook:nil range:NSMakeRange(0, 0)];
	NSString *format = current.length == 2 ? NSLocalizedString(@"Remembered pages %@", @"") : NSLocalizedString(@"Remembered page %@", @"");
	[self setInfoString:[NSString stringWithFormat:format, COPageNumbers(current)]];
}

- (NSString *)switchbackMenuTitle
{
	if (!switchbackRange.length) return NSLocalizedString(@"Switchback", @"");
	BOOL back = [self isAtSwitchbackPosition] && switchbackReturnRange.length;
	NSDictionary *book = back ? switchbackReturnBook : switchbackBook;
	NSRange range = back ? switchbackReturnRange : switchbackRange;
	if (![self switchbackBook:book isBookAtPath:currentBookPath parents:archiveNavigationStack]) {
		NSString *format = range.length == 2 ? NSLocalizedString(@"Switchback (%@, Pages %@)", @"") : NSLocalizedString(@"Switchback (%@, Page %@)", @"");
		return [NSString stringWithFormat:format, book[@"name"], COPageNumbers(range)];
	}
	NSString *format = range.length == 2 ? NSLocalizedString(@"Switchback (Pages %@)", @"") : NSLocalizedString(@"Switchback (Page %@)", @"");
	return [NSString stringWithFormat:format, COPageNumbers(range)];
}

- (BOOL)isAtSwitchbackPosition
{
	return [self switchbackBookIsCurrent] && NSEqualRanges([self currentDisplayRange], switchbackRange);
}

- (void)requestExactRange:(NSRange)range completion:(void (^)(BOOL))completion
{
	if (!range.length || (range.length > 1 && !imageLoader.supportsSpreads) || NSMaxRange(range) > readingSequence.items.count) {
		completion(NO);
		return;
	}
	[self cancelInFlightLoad];
	[self acceptMoveToPage:(int)range.location];
	// B identifies a specific page or pair. Validate the files on the same
	// disk queue as ordinary reading before replacing the visible pages.
	readerLoad = [[COReaderLoad alloc] initWithSequence:readingSequence index:(int)range.location
		initial:@[] count:range.length prefetch:NO];
	readerLoad.exactCount = range.length;
	readerLoad.exactCompletion = completion;
	if (!displayedEnd) nowPage = (int)range.location + 1;
	[self startReaderLoad];
}

- (void)performSwitchback
{
	NSRange current = [self currentDisplayRange];
	if (!current.length || !switchbackRange.length) return;
	// From the remembered position B goes back to where it was left; elsewhere it goes to the remembered position.
	BOOL back = [self isAtSwitchbackPosition];
	NSDictionary *book = back ? switchbackReturnBook : switchbackBook;
	NSRange range = back ? switchbackReturnRange : switchbackRange;
	if (!range.length) {
		// B while still showing the remembered spread retracts a pending
		// move away from it. Only a displayed page can be a return point.
		if (back && readerLoad && !readerLoad.prefetch) [self cancelInFlightLoad];
		return;
	}
	NSDictionary *returnBook = back ? nil : [self switchbackBookForRange:current];
	if ([self switchbackBook:book isBookAtPath:currentBookPath parents:archiveNavigationStack]) {
		if (NSEqualRanges(current, range)) return;
		if (self.isBookShelf && [self indexForShelfItem:book[@"shelfItem"] loader:imageLoader] != (int)range.location) {
			NSBeep();
			return;
		}
		[self requestExactRange:range completion:^(BOOL success) {
			if (!success) { NSBeep(); return; }
			[self restoreScrollOfSwitchbackBook:book];
			if (returnBook) [self setSwitchbackReturnBook:returnBook range:current];
		}];
		return;
	}
	// The current book stays open until the destination pages are confirmed in the other book.
	NSMutableDictionary *request = [NSMutableDictionary dictionaryWithDictionary:@{
		@"parents": book[@"parents"] ?: @[], @"page": @(range.location), @"requirePage": @YES,
		@"switchbackItems": book[@"items"], @"switchbackToReturn": @(back)
	}];
	if (book[@"shelfItem"]) request[@"shelfItem"] = book[@"shelfItem"];
	if (book[@"photoSequence"]) request[@"photoSequence"] = book[@"photoSequence"];
	if (book[@"readSubFolder"]) request[@"readSubFolder"] = book[@"readSubFolder"];
	if (returnBook) {
		request[@"switchbackReturn"] = returnBook;
		request[@"switchbackReturnRange"] = [NSValue valueWithRange:current];
	}
	[self startOpeningBookAtPath:[self pathForSwitchbackBook:book] request:request];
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
	[prefController preferences];
}

- (void)setPreferences
{
	[keyArray release];
	[keyArrayMode2 release];
	[keyArrayMode3 release];
	[mouseArray release];
	[mouseArrayMode2 release];
	[mouseArrayMode3 release];
	keyArray = [[NSMutableArray alloc] initWithArray:[defaults arrayForKey:@"KeyArray"]];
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
	
	if ([imageView image]) {
		NSDictionary *saved = [self searchFromBookSettings:currentBookPath key:NULL];
		if (!currentBookSetting[@"readMode"] && !saved[@"readMode"] && readMode != [defaults integerForKey:@"ReadMode"]) {
			[self applyReadMode:(int)[defaults integerForKey:@"ReadMode"] rememberForBook:NO];
		}
		if (!currentBookSetting[@"sortMode"] && !currentBookSetting[@"sortDescending"] &&
			!saved[@"sortMode"] && !saved[@"sortDescending"] &&
			(sortMode != [defaults integerForKey:@"SortMode"] || sortDescending != [defaults boolForKey:@"SortDescending"])) {
			[self setSortMode:(int)[defaults integerForKey:@"SortMode"] descending:[defaults boolForKey:@"SortDescending"] page:-1];
			[self goTo:0 array:nil];
		}
	}
	if (singleSetting != [defaults integerForKey:@"SingleSetting"]) {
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
	
	NSEnumerator *enu = [keyArray objectEnumerator];
	id object;
	/*
	 NSMutableArray *array = [NSMutableArray array];
	while (object = [enu nextObject]) {
		if ([[object objectForKey:@"action"] intValue] < 2) {
			[array addObject:object];
		}
	}
	 */
	NSMutableArray *array = [NSMutableArray arrayWithArray:keyArray];

	[fullImagePanel setPageKey:array];
	[thumController setPageKey:array];
	
	NSMutableArray *array2 = [NSMutableArray array];
	enu = [mouseArrayMode2 objectEnumerator];
	while (object = [enu nextObject]) {
		if ([[object objectForKey:@"action"] intValue] == 41) {
			[array2 addObject:object];
		}
	}
	[imageView setDragScroll:array2 mode:1];
	
	NSMutableArray *array3 = [NSMutableArray array];
	enu = [mouseArrayMode3 objectEnumerator];
	while (object = [enu nextObject]) {
		if ([[object objectForKey:@"action"] intValue] == 41) {
			[array3 addObject:object];
		}
	}
	[imageView setDragScroll:array3 mode:2];
	[imageView setDragScroll:array3 mode:3];
}

#pragma mark menu



- (void)updateShortcut:(NSMenuItem *)item action:(int)action
{
	// Even a disabled menu shortcut can consume a panel's keystroke.
	if (NSApp.keyWindow && !window.isKeyWindow) {
		item.keyEquivalent = @"";
		item.keyEquivalentModifierMask = 0;
		return;
	}
	NSArray *modeBindings = fitScreenMode == 1 ? keyArrayMode2 : (fitScreenMode >= 2 ? keyArrayMode3 : nil);
	NSArray *bindings = modeBindings ? [modeBindings arrayByAddingObjectsFromArray:keyArray] : keyArray;
	NSDictionary *binding = [ViewerActionResolver menuBindingWithAction:action bindings:bindings ?: @[]
														  readFromLeft:[self readFromLeft]];
	int modifier = [binding[@"modifier"] intValue];
	NSEventModifierFlags flags = 0;
	if (modifier & COKeyModifierShift) flags |= NSEventModifierFlagShift;
	if (modifier & COKeyModifierOption) flags |= NSEventModifierFlagOption;
	if (modifier & COKeyModifierControl) flags |= NSEventModifierFlagControl;
	if (modifier & COKeyModifierCommand) flags |= NSEventModifierFlagCommand;
	if (modifier & COKeyModifierNumeric) flags |= NSEventModifierFlagNumericPad;
	item.keyEquivalent = [binding[@"key"] lowercaseString] ?: @"";
	item.keyEquivalentModifierMask = flags;
}

- (BOOL)currentSpreadHasBookmark
{
	return [self isBookmarkedPage:nowPage] || (secondImage && [self isBookmarkedPage:nowPage - 1]);
}

- (BOOL)validateMenuItem:(NSMenuItem *)anItem
{
	if (anItem.action == @selector(togglePositionKeys:)) {
		anItem.state = self.showsPositionKeys ? NSControlStateValueOn : NSControlStateValueOff;
		return YES;
	}
	if (!imageLoader.supportsSpreads && anItem.action == @selector(switchSingle:)) return NO;
	if (self.isBookShelf && (anItem.action == @selector(fitToScreen:) ||
		anItem.action == @selector(fitToScreenWidth:) || anItem.action == @selector(fitToScreenWidthDivide:) ||
		anItem.action == @selector(noScale:) || anItem.action == @selector(rotateRight:) || anItem.action == @selector(rotateLeft:))) return NO;
	if (anItem.action == @selector(goBookmark:)) {
		return window.isVisible && [self pageForBookmarkMenuItem:anItem] > 0;
	}
	if (anItem.action == @selector(performViewerMenuAction:)) {
		if (anItem.tag == COViewerRememberPosition || anItem.tag == COViewerSwitchback) {
			if (anItem.tag == COViewerSwitchback) anItem.title = [self switchbackMenuTitle];
			if (!window.isKeyWindow || ![self currentDisplayRange].length) {
				anItem.keyEquivalent = @"";
				anItem.keyEquivalentModifierMask = 0;
				return NO;
			}
			[self updateShortcut:anItem action:(int)anItem.tag];
			return anItem.tag == COViewerRememberPosition || switchbackRange.length > 0;
		}
		[self updateShortcut:anItem action:(int)anItem.tag];
		switch (anItem.tag) {
			case 15: case 22: case 43:
				return window.isKeyWindow && [imageView positionForSlot:COShelfRight] != nil;
			case 16: case 23: case 44:
				return window.isKeyWindow && [imageView positionForSlot:COShelfLeft] != nil;
			case 11: return window.isKeyWindow && imageLoader.supportsSpreads;
			case 40: case 41: case 42: case 51: case 52:
				if (self.isBookShelf) return NO;
				break;
			case 21:
				// Leave Return to keyAction: on a cover. A menu click still starts page entry.
				if (window.isKeyWindow && ![imageView pageMover] && self.selectedPosition.openPath &&
					([anItem.keyEquivalent isEqual:@"\r"] || [anItem.keyEquivalent isEqual:@"\003"]))
					anItem.keyEquivalent = @"";
				break;
			case COViewerOpenSelectedItem:
				return window.isKeyWindow && self.selectedPosition.openPath != nil;
			case COViewerParentFolder:
				return window.isKeyWindow && ![imageView pageMover] && ([self enclosingArchive] || [self parentChildPath]);
			case 35: case 36:
				return window.isKeyWindow && [imageLoader hasMultipleFolders];
			case COViewerNextFolder: case COViewerPreviousFolder: case COViewerFirstFolder: case COViewerLastFolder:
				return window.isKeyWindow && currentBookPath && siblingOrder && [siblingOrder indexForAction:anItem.tag] != NSNotFound;
			case 6:
			case 7:
				return window.isKeyWindow && [self bookmarkPageForward:anItem.tag == 6] != nil;
			case 10:
				if (imageLoader.showsEmptyPlaceholder) return NO;
				anItem.title = [self currentSpreadHasBookmark] ? NSLocalizedString(@"Remove Bookmark", @"") : NSLocalizedString(@"Add Bookmark", @"");
				break;
			case 12: anItem.state = numberSwitch; break;
			case 20: anItem.state = pageBar; break;
			case 34: anItem.state = [imageView isLoupeVisible]; break;
		}
		return window.isKeyWindow;
	}
	if (anItem.action == @selector(switchSingle:)) {
		[self updateShortcut:anItem action:11];
		return window.isKeyWindow;
	}
	if (anItem.action == @selector(fullscreen:)) {
		[self updateShortcut:anItem action:49];
		anItem.state = self.isFullScreen ? NSControlStateValueOn : NSControlStateValueOff;
		return window.isVisible ? window.isKeyWindow : !window.isMiniaturized;
	}
	if (anItem.action == @selector(changeSlideshowInterval:) || anItem.action == @selector(customSlideshowInterval:)) {
		[self validateSlideshowIntervalItem:anItem];
		return YES;
	}
	if (anItem.action == @selector(slideshow:)) {
		[self updateShortcut:anItem action:17];
		return window.isKeyWindow;
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Edit Bookmark...", @"")] == YES) {
		if ([window isVisible]) {
			return YES;
		} else {
			//	return NO;
			return YES;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Open the last page", @"")] == YES) {
		if ([window isVisible] || [window isMiniaturized]) return [self savedPageForCurrentBook] != nil;
		return [defaults arrayForKey:@"RecentItems"].count > 0;
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Delete Settings", @"")] == YES) {
		if ([window isVisible]) {
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Right to Left", @"")] == YES) {
		if (!self.isBookShelf && !imageLoader.supportsSpreads) { anItem.state = NSControlStateValueOff; return NO; }
		if ([window isVisible]) {
			if (self.isBookShelf ? !self.readFromLeft : readMode == 0) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Left to Right", @"")] == YES) {
		if (!self.isBookShelf && !imageLoader.supportsSpreads) { anItem.state = NSControlStateValueOff; return NO; }
		if ([window isVisible]) {
			if (self.isBookShelf ? self.readFromLeft : readMode == 1) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Right to Left (single)", @"")] == YES) {
		if (self.isBookShelf) { anItem.state = NSControlStateValueOff; return NO; }
		if ([window isVisible]) {
			if (readMode == 2) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Left to Right (single)", @"")] == YES) {
		if (self.isBookShelf) { anItem.state = NSControlStateValueOff; return NO; }
		if ([window isVisible]) {
			if (readMode == 3) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Fit to Screen", @"")] == YES) {
		if ([window isVisible]) {
			if (fitScreenMode == 0) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Fit to Screen Width", @"")] == YES) {
		if ([window isVisible]) {
			if (fitScreenMode == 1) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"No Scale", @"")] == YES) {
		if ([window isVisible]) {
			if (fitScreenMode == 2) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Fit to Screen Width(divide)", @"")] == YES) {
		if ([window isVisible]) {
			if (fitScreenMode == 3) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Rotate Left", @"")] == YES) {
		if ([window isVisible]) {
			return YES;
		} else {
			return NO;
		}	
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Rotate Right", @"")] == YES) {
		if ([window isVisible]) {
			return YES;
		} else {
			return NO;
		}
		
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Name", @"")] == YES) {
		if ([window isVisible]) {
			// While shuffling, show checkmark on the pre-shuffle sort mode
			int displayMode = (sortMode == 1) ? preShuffleSortMode : sortMode;
			[anItem setState:(displayMode == 0) ? NSControlStateValueOn : NSControlStateValueOff];
			return sortMode != 1;  // grayed out while shuffle is active
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Shuffle", @"")] == YES) {
		if ([window isVisible]) {
			if (sortMode == 1) {
				[anItem setState:NSControlStateValueOn];
			} else {
				[anItem setState:NSControlStateValueOff];
			}
			return YES;
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Creation Date", @"")] == YES) {
		if ([window isVisible]) {
			int displayMode = (sortMode == 1) ? preShuffleSortMode : sortMode;
			[anItem setState:(displayMode == 2) ? NSControlStateValueOn : NSControlStateValueOff];
			if (sortMode == 1) {
				return NO;  // grayed out while shuffle is active
			}
			return [imageLoader canSortByDate];
		} else {
			return NO;
		}
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Modification Date", @"")] == YES) {
		if ([window isVisible]) {
			int displayMode = (sortMode == 1) ? preShuffleSortMode : sortMode;
			[anItem setState:(displayMode == 3) ? NSControlStateValueOn : NSControlStateValueOff];
			if (sortMode == 1) {
				return NO;  // grayed out while shuffle is active
			}
			return [imageLoader canSortByDate];
		} else {
			return NO;
		} 
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Ascending", @"Sort order")] == YES) {
		[anItem setState:sortDescending ? NSControlStateValueOff : NSControlStateValueOn];
		return [window isVisible] && [self co_sortModeSupportsDescending:sortMode];
	} else if ([[anItem title] isEqualToString:NSLocalizedString(@"Descending", @"Sort order")] == YES) {
		[anItem setState:sortDescending ? NSControlStateValueOn : NSControlStateValueOff];
		return [window isVisible] && [self co_sortModeSupportsDescending:sortMode];
	} else {
		/*contextMenu*/
		if (anItem.action == @selector(contextAction:)) {
			if ([anItem.title isEqualToString:NSLocalizedString(@"View at Original Size", @"")] ||
				[anItem.title isEqualToString:NSLocalizedString(@"Show in Finder", @"")])
				return [pointerPosition belongsTo:readingSequence];
			if ([anItem.title isEqualToString:NSLocalizedString(@"Add Bookmark", @"")] ||
				[anItem.title isEqualToString:NSLocalizedString(@"Remove Bookmark", @"")]) {
				anItem.title = [self isBookmarkedPage:pointerPosition.index + 1] ? NSLocalizedString(@"Remove Bookmark", @"") : NSLocalizedString(@"Add Bookmark", @"");
				return [pointerPosition belongsTo:readingSequence];
			}
		}
		NSRect left,right;
		if (![self readFromLeft]) {
			NSDivideRect ([[window contentView] frame], &left, &right, [[window contentView] frame].size.width/2, NSMinXEdge);
		} else {
			NSDivideRect ([[window contentView] frame], &right, &left, [[window contentView] frame].size.width/2, NSMinXEdge);
		}
		if ([[anItem title]  isEqualToString:NSLocalizedString(@"Add Bookmark", @"")] 
			|| [[anItem title]  isEqualToString:NSLocalizedString(@"Remove Bookmark", @"")]) {
			BOOL bookmarked = [self currentSpreadHasBookmark];
			if (bookmarked && [[anItem title]  isEqualToString:NSLocalizedString(@"Add Bookmark", @"")]) {
				[anItem setTitle:NSLocalizedString(@"Remove Bookmark", @"")];
			} else if (!bookmarked && [[anItem title]  isEqualToString:NSLocalizedString(@"Remove Bookmark", @"")]) {
				[anItem setTitle:NSLocalizedString(@"Add Bookmark", @"")];
			}
		}
		

		if (NSPointInRect([[NSApp currentEvent] locationInWindow], left)) {
			if ([[anItem title]  isEqualToString:NSLocalizedString(@"Previous Bookmark", @"")] ){
				[anItem setTitle:NSLocalizedString(@"Next Bookmark", @"")];
			} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"Go to FirstPage", @"")]) {
				[anItem setTitle:NSLocalizedString(@"Go to LastPage", @"")];
			} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"Previous Folder", @"")]) {
				[anItem setTitle:NSLocalizedString(@"Next Folder", @"")];
			} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"View at Original Size", @"")]) {
				[anItem setTag:1];
			} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"Show in Finder", @"")]) {
				[anItem setTag:1];
			}
		} else {
			if ([[anItem title]  isEqualToString:NSLocalizedString(@"Next Bookmark", @"")] ){
				[anItem setTitle:NSLocalizedString(@"Previous Bookmark", @"")];
			} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"Go to LastPage", @"")]) {
				[anItem setTitle:NSLocalizedString(@"Go to FirstPage", @"")];
			} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"Next Folder", @"")]) {
				[anItem setTitle:NSLocalizedString(@"Previous Folder", @"")];
			} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"View at Original Size", @"")]) {
				[anItem setTag:0];
			} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"Show in Finder", @"")]) {
				[anItem setTag:0];
			}
		}
		if ([[anItem title]  isEqualToString:NSLocalizedString(@"Start Slideshow", @"")]) {
			if (timer) [anItem setTitle:NSLocalizedString(@"Stop Slideshow", @"")];
		} else if ([[anItem title]  isEqualToString:NSLocalizedString(@"Stop Slideshow", @"")]) {
			if (!timer) [anItem setTitle:NSLocalizedString(@"Start Slideshow", @"")];
		}
		return YES;
	}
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

- (void)setBookmarkMenu
{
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
		parentOrder = parent ? [[COFolderOrder alloc] initWithPath:parent defaults:defaults] : nil;
	}
	if (!force && COPathsEqualForHistoryLookup(siblingOrder.paths.firstObject.stringByDeletingLastPathComponent, parent)) {
		[self installSiblingPaths:siblingOrder.paths];
		return;
	}
	[siblingOrder release];
	siblingOrder = nil;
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
				int page = [[object objectForKey:@"page"] intValue];
				NSMenuItem *menuItem;
				SEL selector = @selector(openFromOpenRecent:);
				if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
					menuItem = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"%@ (P%i)",[path lastPathComponent],page+1]
														  action:selector
												   keyEquivalent:@""];
				} else {
					menuItem = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"%@ (P%i)",path,page+1]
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


- (IBAction)changeReadModeMenu:(id)sender
{
    if ([[sender title] isEqualToString:NSLocalizedString(@"Right to Left", @"")] == YES) {
		[self changeReadMode:0];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Left to Right", @"")] == YES) {
		[self changeReadMode:1];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Right to Left (single)", @"")] == YES) {
		[self changeReadMode:2];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Left to Right (single)", @"")] == YES) {
		[self changeReadMode:3];
	}
}


- (IBAction)changeSortModeMenu:(id)sender
{
    if ([[sender title] isEqualToString:NSLocalizedString(@"Name", @"")] == YES) {
		[self setSortMode:0 page:0];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Shuffle", @"")] == YES) {
		if (sortMode == 1) {
			// Deactivate Shuffle: restore the pre-shuffle sort mode and navigate to the same image
			NSString *currentImagePath = nil;
			int displayedIdx = (nowPage > 0 && nowPage <= (int)[completeMutableArray count]) ? nowPage - 1 : 0;
			if ([completeMutableArray count] > 0) {
				currentImagePath = [[[completeMutableArray objectAtIndex:displayedIdx] retain] autorelease];
			}
			int restoreMode = preShuffleSortMode;  // restore what was active before shuffle
			[self setSortMode:restoreMode page:-1];
			// p=-1 skips the settings save inside setSortMode, so save explicitly here
			if (rememberBookSettings) {
				[currentBookSetting setObject:[NSNumber numberWithInt:restoreMode] forKey:@"sortMode"];
				[currentBookSetting setObject:[NSNumber numberWithBool:sortDescending] forKey:@"sortDescending"];
			}
			// Find the current image in the newly sorted array and go there
			if (currentImagePath) {
				NSInteger newIdx = [completeMutableArray indexOfObject:currentImagePath];
				[self goTo:(newIdx != NSNotFound ? (int)newIdx : 0) array:nil];
			} else {
				[self goTo:0 array:nil];
			}
		} else {
			// Activate Shuffle: remember current sort mode, then reshuffle
			preShuffleSortMode = sortMode;
			[self setSortMode:1 page:0];
		}
		// Restore the menu bar policy after the menu tracking loop unwinds.
		[NSObject cancelPreviousPerformRequestsWithTarget:window
												 selector:@selector(refreshMenuBarVisibility)
												   object:nil];
		[window performSelector:@selector(refreshMenuBarVisibility) withObject:nil afterDelay:0.0];
		[window performSelector:@selector(refreshMenuBarVisibility) withObject:nil afterDelay:0.5];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Creation Date", @"")] == YES) {
		[self setSortMode:2 page:0];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Modification Date", @"")] == YES) {
		[self setSortMode:3 page:0];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Ascending", @"Sort order")] == YES) {
		[self setSortDescending:NO page:0];
	} else if ([[sender title] isEqualToString:NSLocalizedString(@"Descending", @"Sort order")] == YES) {
		[self setSortDescending:YES page:0];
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
	[self saveCurrentBookSettingsResettingOverrides:NO];
	[bookmarkController editAllBookmark:([imageView image] ? currentBookPath : nil)];
}


- (IBAction)deleteSettings:(id)sender
{
	if (!currentBookPath) return;
	int page = [self restorePageForCurrentDisplay];
	[self cancelInFlightLoad];
	[marksArray removeAllObjects];
	readMode = (int)[defaults integerForKey:@"ReadMode"];
	[self setSortMode:(int)[defaults integerForKey:@"SortMode"] descending:[defaults boolForKey:@"SortDescending"] page:-1];
	[self viewSet];
	[self goTo:page array:nil];
	[self saveCurrentBookSettingsResettingOverrides:YES];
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
	[self clearSwitchback];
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

- (BOOL)sortDescending
{
	return sortDescending;
}

- (BOOL)co_sortModeSupportsDescending:(int)mode
{
	return mode != 1;
}

- (void)co_installSortMenuIfNeeded
{
	NSMenu *sortMenu = COFindSortMenu([NSApp mainMenu]);
	if (!sortMenu) {
		return;
	}
	NSString *ascendingTitle = NSLocalizedString(@"Ascending", @"Sort order");
	if ([sortMenu itemWithTitle:ascendingTitle]) {
		return;
	}
	int insertIndex = (int)[sortMenu numberOfItems];
	NSMenuItem *shuffleItem = [sortMenu itemWithTitle:NSLocalizedString(@"Shuffle", @"")];
	if (shuffleItem) {
		insertIndex = (int)[sortMenu indexOfItem:shuffleItem];
	}
	// Build: [Ascending][Descending][separator][Shuffle]
	// Insert in reverse order so each pushes the previous down
	NSString *descendingTitle = NSLocalizedString(@"Descending", @"Sort order");

	// 1. separator goes just before Shuffle
	[sortMenu insertItem:[NSMenuItem separatorItem] atIndex:insertIndex];

	// 2. Descending goes before separator
	NSMenuItem *descendingItem = [[[NSMenuItem alloc] initWithTitle:descendingTitle action:@selector(changeSortModeMenu:) keyEquivalent:@""] autorelease];
	[descendingItem setTarget:self];
	[sortMenu insertItem:descendingItem atIndex:insertIndex];

	// 3. Ascending goes before Descending
	NSMenuItem *ascendingItem = [[[NSMenuItem alloc] initWithTitle:ascendingTitle action:@selector(changeSortModeMenu:) keyEquivalent:@""] autorelease];
	[ascendingItem setTarget:self];
	[sortMenu insertItem:ascendingItem atIndex:insertIndex];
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
	COBookPresentation *presentation = [[[COBookPresentation alloc] initWithLoader:loader settings:settings defaults:defaults] autorelease];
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
