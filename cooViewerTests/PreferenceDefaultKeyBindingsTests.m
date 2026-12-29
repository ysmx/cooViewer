#import <XCTest/XCTest.h>
#import "PreferenceController.h"

#import "COSettingsCleanup.h"
#import "COBookRecords.h"

@interface PreferenceController (CleanupTesting)
@property (nonatomic, readonly) COSettingsCleanup *cleanup;
- (void)beginSettingsCleanup;
- (void)scheduleSettingsCleanup:(COSettingsCleanup *)job;
- (void)disposeSettingMethod:(COSettingsCleanup *)job;
@end

@interface PreferenceController (LayoutTesting)
- (void)co_installAppearanceLayoutIfNeeded;
- (void)co_installLayoutMenus;
- (void)co_loadLayoutSettings;
- (void)co_saveLayoutSettings;
@end

@interface CleanupSchedulingProbe : PreferenceController
@property NSInteger steps;
@end

@implementation CleanupSchedulingProbe
- (void)disposeSettingMethod:(COSettingsCleanup *)job
{
	if (++self.steps == 1) [self scheduleSettingsCleanup:job];
}
@end

@interface PreferenceDefaultKeyBindingsTests : XCTestCase
@end

@implementation PreferenceDefaultKeyBindingsTests

- (void)testLayoutMenusFitTheAppearancePaneAndUseColumnFirstOrder
{
	PreferenceController *preferences = [(id)NSApp.delegate valueForKey:@"prefController"];
	[preferences co_installAppearanceLayoutIfNeeded];
	NSBox *box = [preferences valueForKey:@"layoutBox"];
	NSPopUpButton *shelf = [preferences valueForKey:@"shelfColumnsButton"];
	NSPopUpButton *columns = [preferences valueForKey:@"thumbnailColumnsButton"];
	NSPopUpButton *rows = [preferences valueForKey:@"thumbnailRowsButton"];
	XCTAssertEqualObjects([shelf.itemArray valueForKey:@"tag"], (@[@1, @3, @5]));
	XCTAssertEqualObjects([columns.itemArray valueForKey:@"tag"], (@[@1, @2, @3, @4, @5]));
	XCTAssertEqualObjects([rows.itemArray valueForKey:@"tag"], (@[@1, @2, @3]));
	if (!box || !shelf || !columns || !rows) return;
	[box layoutSubtreeIfNeeded];
	BOOL japanese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"];
	XCTAssertEqualObjects(shelf.accessibilityLabel, japanese ? @"フォルダブラウザの表示枠数" : @"Folder Browser slots");
	XCTAssertEqualObjects(columns.accessibilityLabel, japanese ? @"サムネイル一覧の列数" : @"Thumbnail columns");
	XCTAssertEqualObjects(rows.accessibilityLabel, japanese ? @"サムネイル一覧の段数" : @"Thumbnail rows");
	NSView *grid = shelf.superview;
	NSString *browser = japanese ? @"フォルダブラウザ：" : @"Folder Browser:";
	BOOL found = NO;
	for (NSTextField *field in grid.subviews) {
		if (![field isKindOfClass:NSTextField.class]) continue;
		if ([field.stringValue isEqual:browser]) found = YES;
		XCTAssertLessThanOrEqual(field.intrinsicContentSize.width, NSWidth(field.frame) + 0.5, @"%@", field.stringValue);
	}
	XCTAssertTrue(found);
	XCTAssertTrue(NSContainsRect(box.contentView.bounds, grid.frame), @"%@", NSStringFromRect(grid.frame));
	for (NSPopUpButton *menu in @[shelf, columns, rows]) {
		XCTAssertGreaterThan(menu.accessibilityLabel.length, 0U);
		XCTAssertFalse(NSIsEmptyRect(menu.frame));
		XCTAssertTrue(NSContainsRect(grid.bounds, menu.frame));
		for (NSMenuItem *item in menu.itemArray) XCTAssertEqualObjects(item.title, @(item.tag).stringValue);
		for (NSView *other in grid.subviews) {
			if (other != menu) XCTAssertFalse(NSIntersectsRect(other.frame, menu.frame));
		}
	}
	XCTAssertEqualWithAccuracy(NSMidX(shelf.frame), NSMidX(columns.frame), 1);
	XCTAssertLessThan(NSMaxX(columns.frame), NSMinX(rows.frame));
	XCTAssertEqualWithAccuracy(NSMidY(columns.frame), NSMidY(rows.frame), 1);
}

- (void)testLayoutDefaultsAndSavingPreserveIndependentDimensions
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	PreferenceController *preferences = [PreferenceController new];
	NSBox *box = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, 285, 87)];
	[preferences setValue:box forKey:@"layoutBox"];
	[preferences setValue:settings forKey:@"defaults"];
	[preferences co_installLayoutMenus];
	[preferences co_loadLayoutSettings];
	NSPopUpButton *shelf = [preferences valueForKey:@"shelfColumnsButton"];
	NSPopUpButton *columns = [preferences valueForKey:@"thumbnailColumnsButton"];
	NSPopUpButton *rows = [preferences valueForKey:@"thumbnailRowsButton"];
	XCTAssertEqual(shelf.selectedTag, 3);
	XCTAssertEqual(columns.selectedTag, 3);
	XCTAssertEqual(rows.selectedTag, 2);
	[settings setObject:@{@"column": @"4", @"row": @100} forKey:@"Thumbnail"];
	[settings setInteger:8 forKey:@"ShelfColumns"];
	[preferences co_loadLayoutSettings];
	XCTAssertEqual(shelf.selectedTag, 5);
	XCTAssertEqual(columns.selectedTag, 4);
	XCTAssertEqual(rows.selectedTag, 3);
	[shelf selectItemWithTag:5];
	[columns selectItemWithTag:2];
	[rows selectItemWithTag:3];
	XCTAssertEqualObjects([settings dictionaryForKey:@"Thumbnail"][@"row"], @100);
	[preferences co_saveLayoutSettings];
	[shelf selectItemWithTag:1];
	[columns selectItemWithTag:5];
	[rows selectItemWithTag:1];
	[preferences co_loadLayoutSettings];
	XCTAssertEqual(shelf.selectedTag, 5);
	XCTAssertEqual(columns.selectedTag, 2);
	XCTAssertEqual(rows.selectedTag, 3);
	XCTAssertEqualObjects([settings dictionaryForKey:@"Thumbnail"], (@{@"column": @2, @"row": @3}));
	[settings removePersistentDomainForName:suite];
}

- (void)testSettingsCleanupAdvancesInPreferencesModalLoop
{
	CleanupSchedulingProbe *probe = [CleanupSchedulingProbe new];
	[probe scheduleSettingsCleanup:nil];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1];
	while (probe.steps < 2 && deadline.timeIntervalSinceNow > 0) {
		[[NSRunLoop currentRunLoop] runMode:NSModalPanelRunLoopMode
								beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
	}
	XCTAssertEqual(probe.steps, 2);
}

- (void)testNewInstallationKeepsTheNewLayoutOnRelaunch
{
	NSString *suite = NSUUID.UUID.UUIDString;
	NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
	for (int launch = 0; launch < 2; launch++) {
		XCTAssertNil([PreferenceController installMissingKeyArraysInDefaults:settings]);
		NSDictionary *record = [settings dictionaryForKey:@"KeyboardTransition18"];
		XCTAssertEqualObjects(record[@"standard"], @"1.8");
		XCTAssertEqualObjects(record[@"edits"], @[]);
		XCTAssertNil(record[@"original"]);
		[settings setObject:@"1.8.0" forKey:@"Version"];
		XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], [PreferenceController defaultKeyArray]);
		XCTAssertEqualObjects([settings arrayForKey:@"KeyArrayMode2"], [PreferenceController defaultKeyArrayMode2]);
		XCTAssertEqualObjects([settings arrayForKey:@"KeyArrayMode3"], [PreferenceController defaultKeyArrayMode3]);
	}
	[settings removePersistentDomainForName:suite];
}

- (void)testSavedShortcutsSurviveMissingOrEmptyZoomTables
{
	NSArray *saved = @[@{@"key":@"b", @"modifier":@0, @"action":@54},
		@{@"key":@"b", @"modifier":@2, @"action":@53},
		@{@"key":@"a", @"modifier":@0, @"action":@10},
		@{@"key":@"c", @"modifier":@0, @"action":@6},
		@{@"key":@"w", @"modifier":@0, @"action":@15},
		@{@"key":@"v", @"modifier":@0, @"action":@12}];
	for (NSString *empty in @[@"KeyArrayMode2", @"KeyArrayMode3"]) {
		NSString *suite = NSUUID.UUID.UUIDString;
		NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
		[settings setObject:saved forKey:@"KeyArray"];
		[settings setObject:@[] forKey:empty];
		NSString *missing = [empty isEqual:@"KeyArrayMode2"] ? @"KeyArrayMode3" : @"KeyArrayMode2";
		for (int launch = 0; launch < 2; launch++) {
			XCTAssertNil([PreferenceController installMissingKeyArraysInDefaults:settings]);
			[settings setObject:@"1.8.0" forKey:@"Version"];
			XCTAssertNil([settings dictionaryForKey:@"KeyboardTransition18"][@"original"]);
			XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], saved);
			XCTAssertEqualObjects([settings arrayForKey:empty], @[]);
			NSArray *keys = [[settings arrayForKey:missing] valueForKey:@"key"];
			XCTAssertTrue([keys containsObject:@"\uF700"]);
			for (NSString *key in @[@"w",@"a",@"s",@"d"]) XCTAssertFalse([keys containsObject:key]);
		}
		[settings removePersistentDomainForName:suite];
	}
}

- (void)testDefaultBindingsContainFullscreenToggleOnF
{
	NSArray *bindings = [PreferenceController defaultKeyArray];
	NSPredicate *predicate = [NSPredicate predicateWithBlock:^BOOL(NSDictionary *binding, NSDictionary *bindingsByVariable) {
		return [[binding objectForKey:@"action"] intValue] == 49 &&
			[[binding objectForKey:@"key"] isEqualToString:@"f"] &&
			[[binding objectForKey:@"modifier"] intValue] == 0;
	}];

	XCTAssertEqual([[bindings filteredArrayUsingPredicate:predicate] count], 1U);
}

- (void)testIncompleteLayoutsDoNotAcquireUnrequestedKeysOnRelaunch
{
	for (NSString *key in @[@"f", @"c", @"b", @"v", @"\177", @"\uF700"]) {
		NSString *suite = NSUUID.UUID.UUIDString;
		NSUserDefaults *settings = [[NSUserDefaults alloc] initWithSuiteName:suite];
		NSArray *custom = @[@{@"key": key, @"action": @17, @"modifier": @0}];
		[settings setObject:@"1.7.9" forKey:@"Version"];
		[settings setObject:custom forKey:@"KeyArray"];
		[settings setObject:@[] forKey:@"KeyArrayMode2"];
		[settings setObject:@[] forKey:@"KeyArrayMode3"];
		for (int launch = 0; launch < 2; launch++) {
			[PreferenceController installMissingKeyArraysInDefaults:settings];
			XCTAssertEqualObjects([settings arrayForKey:@"KeyArray"], custom);
			XCTAssertNil([settings objectForKey:@"KeyboardBeforeNavigationShortcuts"]);
		}
		[settings removePersistentDomainForName:suite];
	}
}

@end

@interface SteppedCleanup : PreferenceController
@end

@implementation SteppedCleanup
- (void)scheduleSettingsCleanup:(COSettingsCleanup *)job {} // Tests control the gap before commit.
@end

@interface CleanupViewer : Controller
@property (nonatomic, copy) NSString *(^resolve)(NSDictionary *);
@end

@implementation CleanupViewer
- (NSString *)pathForBookEntry:(NSDictionary *)entry
{
	return self.resolve ? self.resolve(entry) : [super pathForBookEntry:entry];
}
@end

@interface SettingsCleanupTests : XCTestCase
@property (nonatomic, strong) SteppedCleanup *preferences;
@property (nonatomic, strong) CleanupViewer *viewer;
@property (nonatomic, strong) NSUserDefaults *settings;
@property (nonatomic, copy) NSString *suite, *directory;
@end

@implementation SettingsCleanupTests

- (void)setUp
{
	[super setUp];
	self.suite = NSUUID.UUID.UUIDString;
	self.settings = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
	self.viewer = [CleanupViewer new];
	self.preferences = [SteppedCleanup new];
	[self.preferences setValue:self.settings forKey:@"defaults"];
	[self.preferences setValue:self.viewer forKey:@"controller"];
	self.directory = [NSTemporaryDirectory().stringByResolvingSymlinksInPath stringByAppendingPathComponent:self.suite];
	XCTAssertTrue([NSFileManager.defaultManager createDirectoryAtPath:self.directory withIntermediateDirectories:NO attributes:nil error:nil]);
}

- (void)tearDown
{
	self.viewer.resolve = nil;
	[self.settings removePersistentDomainForName:self.suite];
	XCTAssertTrue([NSFileManager.defaultManager removeItemAtPath:self.directory error:nil]);
	[super tearDown];
}

- (NSDictionary *)record:(NSString *)name deleted:(BOOL)deleted
{
	NSString *path = [self.directory stringByAppendingPathComponent:name];
	NSFileManager *files = NSFileManager.defaultManager;
	XCTAssertTrue([files createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]);
	XCTAssertTrue([NSData.data writeToFile:path atomically:YES]);
	NSMutableDictionary *record = [@{@"temppath":path, @"page":@1, @"bookmarks":@[@{@"name":@"Mark", @"page":@"1"}]} mutableCopy];
	record[@"alias"] = [self.viewer aliasDataFromPath:path];
	record[@"fileIdentity"] = COBookFileIdentity(path);
	XCTAssertNotNil(record[@"alias"]);
	XCTAssertEqualObjects([self.viewer pathForBookEntry:record], path);
	if (deleted) XCTAssertTrue([files removeItemAtPath:path error:nil]);
	return record;
}

- (COSettingsCleanup *)scanBooks:(NSDictionary *)books pages:(NSArray *)pages
{
	[self.settings setObject:books forKey:@"BookSettings"];
	[self.settings setObject:pages forKey:@"LastPages"];
	[self.preferences beginSettingsCleanup];
	COSettingsCleanup *job = self.preferences.cleanup;
	XCTAssertEqual(job.count, books.count + pages.count);
	for (NSUInteger i = 0; i < job.count; i++) [self.preferences disposeSettingMethod:job];
	XCTAssertEqual(job.processed, job.count);
	XCTAssertEqualObjects([self.settings dictionaryForKey:@"BookSettings"], books);
	XCTAssertEqualObjects([self.settings arrayForKey:@"LastPages"], pages);
	return job;
}

- (void)finish:(COSettingsCleanup *)job books:(NSDictionary *)books pages:(NSArray *)pages
{
	[self.preferences disposeSettingMethod:job];
	XCTAssertNil(self.preferences.cleanup);
	NSUserDefaults *fresh = [[NSUserDefaults alloc] initWithSuiteName:self.suite];
	NSDictionary *stored = [fresh persistentDomainForName:self.suite];
	XCTAssertEqualObjects(stored[@"BookSettings"], books);
	XCTAssertEqualObjects(stored[@"LastPages"], pages);
}

- (void)testLegacyAliasResolvesAndPersistentIdentityTracksRenamesAfterMigration
{
	NSDictionary *entry = [self record:@"Original.zip" deleted:NO];
	NSURL *url = [NSURL fileURLWithPath:entry[@"temppath"]];
	NSData *modern = entry[@"alias"];
	XCTAssertNotNil([NSURL URLByResolvingBookmarkData:modern options:NSURLBookmarkResolutionWithoutUI
		relativeToURL:nil bookmarkDataIsStale:NULL error:NULL]);
	// Generate an actual legacy record tied to this test's temporary volume.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
	FSRef ref;
	AliasHandle handle = NULL;
	XCTAssertTrue(CFURLGetFSRef((__bridge CFURLRef)url, &ref));
	XCTAssertEqual(FSNewAlias(NULL, &ref, &handle), noErr);
	if (!handle) return;
	NSData *legacy = [NSData dataWithBytes:*handle length:GetHandleSize((Handle)handle)];
	DisposeHandle((Handle)handle);
#pragma clang diagnostic pop
	XCTAssertTrue(COBookReferenceIsLegacy(legacy));
	XCTAssertFalse(COBookReferenceIsLegacy(modern));
	NSString *resolved = [self.viewer pathForBookEntry:@{@"alias":legacy}];
	XCTAssertEqualObjects(COBookFileIdentity(resolved), entry[@"fileIdentity"]);
	NSData *migrated = [self.viewer aliasDataFromPath:resolved];
	XCTAssertNotNil(migrated);
	NSString *renamed = [self.directory stringByAppendingPathComponent:@"New.zip"];
	XCTAssertTrue([NSFileManager.defaultManager moveItemAtPath:url.path toPath:renamed error:nil]);
	// Even on volumes where the Carbon record alone loses a rename, a
	// separately saved identity must still locate the book.
	NSMutableDictionary *oldRecord = [entry mutableCopy];
	oldRecord[@"alias"] = legacy;
	XCTAssertEqualObjects(COBookFileIdentity([self.viewer pathForBookEntry:oldRecord]), entry[@"fileIdentity"]);
	XCTAssertNil([self.viewer pathFromAliasData:[legacy subdataWithRange:NSMakeRange(0, 15)]]);
	for (NSData *data in @[migrated, modern]) {
		NSString *path = [self.viewer pathForBookEntry:@{@"alias":data}];
		XCTAssertEqualObjects(path.stringByStandardizingPath, renamed.stringByStandardizingPath);
		XCTAssertEqualObjects(COBookFileIdentity(path), entry[@"fileIdentity"]);
		XCTAssertNil([self.viewer pathFromAliasData:[data subdataWithRange:NSMakeRange(0, 15)]]);
	}
	XCTAssertNil([self.viewer pathFromAliasData:NSData.data]);
	XCTAssertNil([self.viewer pathForBookEntry:@{@"alias":@"malformed"}]);
}

- (void)testLegacyMigrationKeepsOfflineRecordsAndMigratesEveryOccurrenceInOrder
{
	COBookRecords *records = [[COBookRecords alloc] initWithDefaults:self.settings];
	NSDictionary *book = @{@"name":@"book", @"page":@4};
	NSDictionary *moved = @{@"name":@"book", @"page":@4, @"temppath":@"/Books/Café.zip"};
	NSDictionary *offline = @{@"name":@"offline", @"page":@2, @"temppath":@"/Volumes/Missing/A.zip"};
	NSDictionary *shelf = @{@"page":@0, @"shelfItem":offline};
	[self.settings setObject:@{@"A":book, @"B":offline} forKey:@"BookSettings"];
	[self.settings setObject:@[book, offline, book] forKey:@"RecentItems"];
	[self.settings setObject:@[@{@"page":@"0"}, book, offline, shelf, book] forKey:@"LastPages"];
	[records migrateLegacyPathsWithResolver:^NSString *(NSDictionary *entry) {
		return [entry isEqual:book] ? @"/Books/Cafe\u0301.zip" : nil;
	}];
	XCTAssertEqualObjects([self.settings dictionaryForKey:@"BookSettings"], (@{@"A":moved, @"B":offline}));
	XCTAssertEqualObjects([self.settings arrayForKey:@"RecentItems"], (@[moved, offline, moved]));
	XCTAssertEqualObjects([self.settings arrayForKey:@"LastPages"], (@[moved, offline, shelf, moved]));
	[self.settings setObject:@"1.8.0b16" forKey:@"Version"];
	[records migrateLegacyPathsWithResolver:^NSString *(NSDictionary *entry) {
		XCTFail(@"A versioned store must not be migrated again");
		return nil;
	}];
}

- (void)testPathMigrationCannotRollBackAnEditOrRestoreClearedRecents
{
	COBookRecords *records = [[COBookRecords alloc] initWithDefaults:self.settings];
	NSDictionary *old = @{@"page":@3};
	NSDictionary *edited = @{@"page":@3, @"bookmarks":@[@{@"page":@2, @"name":@"Edited"}]};
	NSDictionary *recent = @{@"page":@8};
	[self.settings setObject:@{@"A":old} forKey:@"BookSettings"];
	[self.settings setObject:@[recent] forKey:@"RecentItems"];
	[self.settings setObject:@[@{@"page":@4}] forKey:@"LastPages"];
	[records migrateLegacyPathsWithResolver:^NSString *(NSDictionary *entry) {
		if ([entry isEqual:old]) [self.settings setObject:@{@"A":edited} forKey:@"BookSettings"];
		if ([entry isEqual:recent]) [records limitRecentsToCount:0];
		return @"/Books/A.zip";
	}];
	XCTAssertEqualObjects([self.settings dictionaryForKey:@"BookSettings"], (@{@"A":edited}));
	XCTAssertNil([self.settings arrayForKey:@"RecentItems"]);
	XCTAssertEqualObjects([self.settings arrayForKey:@"LastPages"].firstObject[@"temppath"], @"/Books/A.zip");
}

- (void)testTrimmingRecentsDoesNotChangeReadingPositionsOrBookmarks
{
	COBookRecords *records = [[COBookRecords alloc] initWithDefaults:self.settings];
	NSArray *entries = @[@{@"page":@1}, @{@"page":@2}, @{@"page":@3}];
	NSDictionary *books = @{@"A":@{@"bookmarks":entries}};
	[self.settings setObject:books forKey:@"BookSettings"];
	[self.settings setObject:entries forKey:@"RecentItems"];
	[self.settings setObject:entries forKey:@"LastPages"];
	[records limitRecentsToCount:2];
	XCTAssertEqualObjects([self.settings arrayForKey:@"RecentItems"], [entries subarrayWithRange:NSMakeRange(0, 2)]);
	[records limitRecentsToCount:0];
	XCTAssertNil([self.settings arrayForKey:@"RecentItems"]);
	XCTAssertEqualObjects([self.settings arrayForKey:@"LastPages"], entries);
	XCTAssertEqualObjects([self.settings dictionaryForKey:@"BookSettings"], books);
}

- (void)testRecentMenuShowsTheActualCurrentBookAndAllowsOpeningAnEntryWithoutAPage
{
	NSDictionary *other = [self record:@"Other.zip" deleted:NO];
	NSDictionary *active = [self record:@"Current.zip" deleted:NO];
	NSMutableDictionary *unread = [[self record:@"New.zip" deleted:NO] mutableCopy];
	[unread removeObjectForKey:@"page"];
	NSDictionary *gone = [self record:@"Removed.zip" deleted:YES];
	NSMenuItem *root = [NSMenuItem new];
	NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Recent"];
	root.submenu = menu;
	menu.autoenablesItems = NO;
	[menu addItem:NSMenuItem.separatorItem];
	[menu addItemWithTitle:@"Clear" action:@selector(clearRecent:) keyEquivalent:@""];
	[self.viewer setValue:root forKey:@"openRecentMenuItem"];
	[self.viewer setValue:self.settings forKey:@"defaults"];
	[self.viewer setValue:active[@"temppath"] forKey:@"currentBookPath"];
	[self.settings setObject:@[other, active, unread, gone] forKey:@"RecentItems"];
	[self.viewer setOpenRecentMenu];
	XCTAssertEqual(menu.numberOfItems, 6);
	XCTAssertEqual([menu itemAtIndex:0].state, NSControlStateValueOff);
	XCTAssertTrue([menu itemAtIndex:0].enabled);
	XCTAssertEqual([menu itemAtIndex:1].state, NSControlStateValueOn);
	XCTAssertFalse([menu itemAtIndex:1].enabled);
	XCTAssertEqual([menu itemAtIndex:2].action, @selector(openFromOpenRecent:));
	XCTAssertEqualObjects([menu itemAtIndex:2].representedObject, unread);
	XCTAssertTrue([menu itemAtIndex:2].enabled);
	XCTAssertFalse([menu itemAtIndex:3].enabled);
	[self.viewer clearRecent:nil];
	XCTAssertEqual(menu.numberOfItems, 2);
	XCTAssertTrue([menu itemAtIndex:0].separatorItem);
	XCTAssertEqual([menu itemAtIndex:0].state, NSControlStateValueOff);
}

- (void)testRebuildingRecentsDoesNotEraseAnUnresolvedReference
{
	NSArray *items = @[@{@"alias":NSData.data, @"temppath":@"/Volumes/Disconnected/Book.zip"}];
	[self.settings setObject:items forKey:@"RecentItems"];
	[self.viewer setValue:self.settings forKey:@"defaults"];
	[self.viewer setOpenRecentMenu];
	XCTAssertEqualObjects([self.settings arrayForKey:@"RecentItems"], items);
}

- (void)testCleanupKeepsInaccessibleBooksAndReadingPositions
{
	NSDictionary *offline = [self record:@"Offline/book.zip" deleted:NO];
	NSDictionary *online = [self record:@"Online/book.zip" deleted:NO];
	NSDictionary *books = @{@"first": offline, @"second": online};
	NSArray *pages = @[online, offline];
	NSString *parent = [offline[@"temppath"] stringByDeletingLastPathComponent];
	NSFileManager *files = NSFileManager.defaultManager;
	@try {
		XCTAssertTrue([files setAttributes:@{NSFilePosixPermissions:@0000} ofItemAtPath:parent error:nil]);
		NSError *error = nil;
		XCTAssertNil([files attributesOfItemAtPath:offline[@"temppath"] error:&error]);
		XCTAssertEqual(error.code, NSFileReadNoPermissionError);
		COSettingsCleanup *job = [self scanBooks:books pages:pages];
		[self finish:job books:books pages:pages];
		XCTAssertEqual(job.deferred, 2U);
		XCTAssertEqual(job.removed, 0U);
	} @finally {
		XCTAssertTrue([files setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:parent error:nil]);
	}
	XCTAssertEqualObjects([self.viewer pathForBookEntry:offline], offline[@"temppath"]);
}

- (void)testCleanupDeletesOnlyConfirmedMissingRecords
{
	XCTSkipUnless(COBookFileIdentity(self.directory), @"Requires a volume with persistent file IDs");
	NSDictionary *deleted = [self record:@"Removed.zip" deleted:YES];
	NSDictionary *active = [self record:@"Active.zip" deleted:NO];
	NSDictionary *legacy = @{@"alias":active[@"alias"], @"bookmarks":active[@"bookmarks"]};
	COSettingsCleanup *job = [self scanBooks:@{@"gone":deleted, @"kept":legacy} pages:@[active, deleted]];
	[self finish:job books:@{@"kept":legacy} pages:@[active]];
	XCTAssertEqual(job.removed, 2U);
	XCTAssertEqual(job.deferred, 0U);
}

- (void)testCleanupDefersUnknownVolumeParentOrReferenceAndFollowsMovedFileIDs
{
	NSDictionary *deleted = [self record:@"Deleted.zip" deleted:YES];
	NSDictionary *moved = [self record:@"Moved.zip" deleted:NO];
	NSDictionary *noParent = [self record:@"Missing/book.zip" deleted:YES];
	NSFileManager *files = NSFileManager.defaultManager;
	XCTAssertTrue([files removeItemAtPath:[noParent[@"temppath"] stringByDeletingLastPathComponent] error:nil]);
	XCTAssertTrue([files moveItemAtPath:moved[@"temppath"] toPath:[self.directory stringByAppendingPathComponent:@"Renamed.zip"] error:nil]);
	NSMutableDictionary *wrongVolume = [deleted mutableCopy];
	NSMutableDictionary *identity = [deleted[@"fileIdentity"] mutableCopy];
	identity[@"volume"] = NSUUID.UUID.UUIDString;
	wrongVolume[@"fileIdentity"] = identity;
	NSDictionary *legacy = @{@"alias":deleted[@"alias"], @"temppath":deleted[@"temppath"]};
	NSDictionary *unresolved = [self record:@"Unresolved.zip" deleted:YES];
	NSDictionary *relative = [self record:@"Relative.zip" deleted:YES];
	// Even if the resolver reports the old name, the moved file's ID is still live.
	self.viewer.resolve = ^NSString *(NSDictionary *entry) {
		if ([entry isEqual:unresolved]) return nil;
		if ([entry isEqual:relative]) return @"file not found";
		return entry[@"temppath"];
	};
	NSDictionary *books = @{@"wrongVolume":wrongVolume, @"moved":moved, @"parent":noParent, @"legacy":legacy,
		@"unresolved":unresolved, @"relative":relative, @"badAlias":@{@"alias":@"invalid"}};
	NSArray *pages = @[moved, legacy, @"invalid"];
	COSettingsCleanup *job = [self scanBooks:books pages:pages];
	[self finish:job books:books pages:pages];
	XCTAssertEqual(job.deferred, books.count + pages.count);
	XCTAssertEqual(job.removed, 0U);
}

- (void)testCleanupRechecksFilesAndTheOriginalParentBeforeDeletion
{
	XCTSkipUnless(COBookFileIdentity(self.directory), @"Requires a volume with persistent file IDs");
	NSDictionary *recreated = [self record:@"Book.zip" deleted:YES];
	NSDictionary *changedParent = [self record:@"Library/book.zip" deleted:YES];
	NSDictionary *books = @{@"recreated":recreated, @"changedParent":changedParent};
	NSArray *pages = @[recreated, changedParent];
	COSettingsCleanup *job = [self scanBooks:books pages:pages];
	XCTAssertEqual(job.deferred, 0U);
	XCTAssertTrue([NSData.data writeToFile:recreated[@"temppath"] atomically:YES]);
	NSString *folder = [changedParent[@"temppath"] stringByDeletingLastPathComponent];
	NSFileManager *files = NSFileManager.defaultManager;
	XCTAssertTrue([files moveItemAtPath:folder toPath:[folder stringByAppendingString:@"-old"] error:nil]);
	XCTAssertTrue([files createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:nil]);
	[self finish:job books:books pages:pages];
	XCTAssertEqual(job.deferred, 4U);
	XCTAssertEqual(job.removed, 0U);
}

- (void)testCleanupMergesOnlyUnchangedDeletionsIntoTheLatestBooksAndPages
{
	XCTSkipUnless(COBookFileIdentity(self.directory), @"Requires a volume with persistent file IDs");
	NSDictionary *gone = [self record:@"Gone.zip" deleted:YES];
	NSDictionary *edited = [self record:@"Edited.zip" deleted:YES];
	NSDictionary *removedByUser = [self record:@"Active.zip" deleted:NO];
	NSDictionary *inserted = [self record:@"New.zip" deleted:NO];
	COSettingsCleanup *job = [self scanBooks:@{@"gone":gone, @"edited":edited, @"old":removedByUser}
		pages:@[removedByUser, edited, gone]];
	NSMutableDictionary *renamed = [edited mutableCopy];
	renamed[@"bookmarks"] = @[@{@"name":@"New name", @"page":@"1"}];
	NSMutableDictionary *resumed = [edited mutableCopy];
	resumed[@"page"] = @2;
	[self.settings setObject:@{@"gone":gone, @"edited":renamed, @"new":inserted} forKey:@"BookSettings"];
	[self.settings setObject:@[inserted, gone, resumed] forKey:@"LastPages"];
	[self finish:job books:@{@"edited":renamed, @"new":inserted} pages:@[inserted, resumed]];
	XCTAssertEqual(job.deferred, 2U);
	XCTAssertEqual(job.removed, 2U);
}

- (void)testCancelDiscardsAllCandidatesAndIgnoresStaleCallbacks
{
	NSDictionary *deleted = [self record:@"Deleted.zip" deleted:YES];
	NSDictionary *books = @{@"deleted":deleted};
	NSArray *pages = @[deleted];
	COSettingsCleanup *old = [self scanBooks:books pages:pages];
	[self.preferences disposeSettingsCancel:nil];
	XCTAssertNil(self.preferences.cleanup);
	[self.preferences beginSettingsCleanup];
	COSettingsCleanup *current = self.preferences.cleanup;
	[self.preferences disposeSettingMethod:old];
	XCTAssertEqual(self.preferences.cleanup, current);
	[self.preferences disposeSettingsCancel:nil];
	[self finish:current books:books pages:pages];
	XCTAssertTrue([old advanceWithResolver:^NSString *(NSDictionary *entry) {
		XCTFail(@"Cancelled work must not resolve another file");
		return nil;
	}]);
	XCTAssertEqual(old.removed, 0U);
	XCTAssertEqual(current.removed, 0U);
}
@end
