#import <Foundation/Foundation.h>
#import "COSettingsCleanup.h"

// "alias" holds a URL bookmark for new records. Older Carbon aliases are
// converted only for resolution, without mutating the stored record on lookup.
FOUNDATION_EXPORT NSData *COBookReferenceData(NSString *path);
FOUNDATION_EXPORT NSString *COBookReferencePath(NSData *data);
FOUNDATION_EXPORT BOOL COBookReferenceIsLegacy(NSData *data);

// Keep unavailable pages and the stored number type intact across permutations.
FOUNDATION_EXPORT NSArray *COMapBookmarkPages(NSArray *bookmarks, NSUInteger count, NSUInteger (^map)(NSUInteger index));
FOUNDATION_EXPORT NSArray *COReversedBookmarks(NSArray *bookmarks, NSUInteger count);
FOUNDATION_EXPORT NSArray *COReversedPairings(NSArray *pairings, NSUInteger count);

// An opaque edit base for one list. Other fields of the book can change
// independently while that list is being edited.
@interface COBookmarkRevision : NSObject
+ (instancetype)revisionOfRecord:(NSDictionary *)record;
- (BOOL)matches:(NSDictionary *)record reference:(NSDictionary *)reference;
@end

// Main-thread mutations. Each operation updates only the fields it owns.
@interface COBookRecords : NSObject
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
- (void)migrateLegacyPathsWithResolver:(COBookPathResolver)resolve;
- (COSettingsCleanup *)settingsCleanup;
- (void)limitRecentsToCount:(NSUInteger)count;
- (void)saveOverrides:(NSDictionary *)changes reset:(BOOL)reset forKey:(NSString *)key
		reference:(NSDictionary *)reference reversingPages:(NSUInteger)count;
- (BOOL)replaceBookmarks:(NSArray *)bookmarks basedOn:(COBookmarkRevision *)revision
				  forKey:(NSString *)key reference:(NSDictionary *)reference;
- (void)migrateNumberingForKey:(NSString *)key fromRecord:(NSDictionary *)record
				bookmarkPages:(NSArray *)bookmarks pairings:(NSArray *)pairings;
// Both parts replace the record in one write. Each keeps only what it can use.
- (void)splitRecordForKey:(NSString *)key fromRecord:(NSDictionary *)record
				  images:(NSDictionary *)images items:(NSDictionary *)items;
- (void)replaceHistoryEntry:(NSDictionary *)entry with:(NSDictionary *)updated inList:(NSString *)list;
- (BOOL)repairReference:(NSDictionary *)reference forKey:(NSString *)key fromRecord:(NSDictionary *)record;
- (void)repairHistoryReference:(NSDictionary *)reference inList:(NSString *)list
					  atIndex:(NSUInteger)index fromRecord:(NSDictionary *)record;
- (void)recordPage:(NSDictionary *)entry replacingIndex:(NSNumber *)index;
- (void)recordRecent:(NSDictionary *)entry replacingIndex:(NSNumber *)index limit:(int)limit;
- (void)recordSearch:(NSDictionary *)search replacingIndex:(NSNumber *)searchIndex
				book:(NSDictionary *)book replacingIndex:(NSNumber *)bookIndex limit:(int)limit;
@end
