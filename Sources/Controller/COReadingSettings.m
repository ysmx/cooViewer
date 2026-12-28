#import "COReadingSettings.h"
#import "COImageLoader.h"

// Keep the on-disk key from the original image-folder preference.
NSString *const COOpenImageFoldersAsBooksKey = @"OpenImageFoldersAsBooks";

BOOL COStartsReadingFolders(NSUserDefaults *defaults)
{
	return [[defaults objectForKey:COOpenImageFoldersAsBooksKey] ?: @YES boolValue];
}

COReadingKind COReadingKindForLoader(COImageLoader *loader)
{
	if (!loader || loader.supportsSpreads) return COReadingBook;
	if (loader.listsFolderItems) return COReadingFolder;
	return COReadingImages;
}

COReadingKind COReadingKindForRecord(NSDictionary *record)
{
	if ([record[@"smartFolder"] boolValue]) return [record[@"searchPhoto"] boolValue] ? COReadingImages : COReadingFolder;
	if ([record[@"imageFolderBook"] boolValue]) return COReadingBook;
	if ([record[@"lastWasShelf"] boolValue]) return COReadingFolder;
	if ([record[@"photoSequence"] boolValue] || record[@"pageItem"] ||
		([record[@"directoryRecursive"] boolValue] && !record[@"shelfReadSubFolder"])) return COReadingImages;
	if (record[@"shelfReadSubFolder"] || record[@"shelfItem"] || record[@"directoryRecursive"]) return COReadingFolder;
	return COReadingBook;
}

BOOL COCanPair(NSSize originalSize, int page, BOOL previous, NSArray *marksArray, int singleSetting)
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

BOOL COReadsSpreads(COImageLoader *loader, int readMode)
{
	return loader.supportsSpreads && readMode < 2;
}

// 1 is shuffle, which is only valid for a live viewing session.
static BOOL COStoredSortModeIsValid(NSInteger mode)
{
	return mode == 0 || mode == 2 || mode == 3;
}

COReadingSettings COReadingDefaults(NSUserDefaults *defaults)
{
	NSInteger sort = [defaults integerForKey:@"SortMode"];
	return (COReadingSettings){
		.readMode = (int)[defaults integerForKey:@"ReadMode"] & 3,
		.sortMode = COStoredSortModeIsValid(sort) ? (int)sort : 0,
		.descending = [defaults boolForKey:@"SortDescending"]
	};
}

void COSaveReadingDefaults(NSUserDefaults *defaults, COReadingSettings settings)
{
	[defaults setInteger:settings.readMode & 3 forKey:@"ReadMode"];
	[defaults setInteger:COStoredSortModeIsValid(settings.sortMode) ? settings.sortMode : 0 forKey:@"SortMode"];
	[defaults setBool:settings.descending forKey:@"SortDescending"];
}

COReadingSettings COResolveReadingSettings(NSUserDefaults *defaults, NSDictionary *overrides, COImageLoader *loader)
{
	COReadingSettings values = COReadingDefaults(defaults);
	if (overrides[@"readMode"]) {
		int saved = [overrides[@"readMode"] intValue] & 3;
		// Earlier photo views only offered a direction. Their forced single
		// bit was not a choice about spreads.
		if (loader.isPhotoSequence && ![overrides[@"explicitImageMode"] boolValue])
			saved = (values.readMode & 2) | (saved & 1);
		values.readMode = saved;
	}
	NSNumber *sort = overrides[@"sortMode"];
	if (!sort || COStoredSortModeIsValid(sort.integerValue)) {
		if (sort) values.sortMode = sort.intValue;
		if (overrides[@"sortDescending"]) values.descending = [overrides[@"sortDescending"] boolValue];
	}
	// A parent listing can be ordered before its loader exists.
	if (loader) {
		if (!loader.supportsSpreads && !loader.isBookShelf) values.readMode |= 2;
		if (!loader.canSortByDate) values.sortMode = 0;
	}
	return values;
}

NSArray<NSString *> *COReadingDirections(void)
{
	return @[NSLocalizedString(@"Right to Left", @""), NSLocalizedString(@"Left to Right", @"")];
}

NSArray<NSString *> *COReadingModes(COReadingKind kind)
{
	if (kind != COReadingBook) return COReadingDirections();
	return @[NSLocalizedString(@"Right to Left (Spread)", @""), NSLocalizedString(@"Left to Right (Spread)", @""),
		NSLocalizedString(@"Right to Left (single)", @""), NSLocalizedString(@"Left to Right (single)", @"")];
}

NSString *COReadingDirectionTitle(COReadingKind kind)
{
	if (kind == COReadingFolder) return NSLocalizedString(@"Layout Direction", @"");
	if (kind == COReadingImages) return NSLocalizedString(@"Image Direction", @"");
	return NSLocalizedString(@"Reading Direction and Spreads", @"");
}

NSString *COReadingNumberTitle(COReadingKind kind)
{
	if (kind == COReadingFolder) return NSLocalizedString(@"Item Number", @"");
	if (kind == COReadingImages) return NSLocalizedString(@"Image Number", @"");
	return NSLocalizedString(@"Page Number", @"");
}

NSString *COReadingActionTitle(COReadingKind kind, NSInteger action, BOOL grid, BOOL numbersVisible)
{
	// Only navigation steps operate on whole grids. Numbers identify the underlying entry.
	static NSString *const titles[][4] = {
		{@"Next Item", @"Next Page", @"Next Image", @"Next Grid"},
		{@"Previous Item", @"Previous Page", @"Previous Image", @"Previous Grid"},
		{@"First Item", @"First Page", @"First Image", @"First Grid"},
		{@"Last Item", @"Last Page", @"Last Image", @"Last Grid"},
		{@"Go to Item…", @"Go to Page…", @"Go to Image…"},
		{@"Show Item Number", @"Show Page Number", @"Show Image Number"},
		{@"Hide Item Number", @"Hide Page Number", @"Hide Image Number"},
		{@"Reverse Layout Direction", @"Cycle Reading Mode", @"Reverse Image Direction"}
	};
	NSInteger row;
	switch (action) {
		case 0: row = 0; break;
		case 1: row = 1; break;
		case 5: row = 2; break;
		case 4: row = 3; break;
		case 21: row = 4; break;
		case 12: row = numbersVisible ? 6 : 5; break;
		case 19: row = 7; break;
		default: return nil;
	}
	return NSLocalizedString(titles[row][grid && row < 4 ? 3 : kind], @"");
}
