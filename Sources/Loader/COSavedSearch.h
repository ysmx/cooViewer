#import <Foundation/Foundation.h>

// A saved search is identified by its location. Finder replaces the plist
// when editing it. Its individual results have separate file identities.
FOUNDATION_EXPORT BOOL COIsSavedSearchPath(NSString *path);
FOUNDATION_EXPORT BOOL COIsRegularSavedSearch(NSString *path);
FOUNDATION_EXPORT NSString *COBookDisplayName(NSString *path);
FOUNDATION_EXPORT NSDictionary<NSString *, NSString *> *CODistinctNames(NSArray<NSString *> *paths, NSOperation *operation);

@interface COSavedSearch : NSObject
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) NSString *query;
@property (nonatomic, readonly) NSArray<NSString *> *scopes;
- (instancetype)initWithPath:(NSString *)path error:(NSError **)error;
- (NSArray<NSString *> *)matchesForOperation:(NSOperation *)operation error:(NSError **)error;
@end

// An immutable snapshot shared by the browser, the image sequence and
// remembered locations. It never enumerates the contents of matching folders.
@interface COSearchResults : NSObject
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) NSArray<NSString *> *paths;
@property (nonatomic, readonly) NSSet<NSString *> *folders;
@property (nonatomic, readonly) BOOL hadMatches;
@property (nonatomic, readonly) NSString *emptyMessage;
@property (nonatomic, readonly) NSString *inaccessiblePath;
- (instancetype)initWithPath:(NSString *)path matches:(NSArray<NSString *> *)matches operation:(NSOperation *)operation;
- (instancetype)initWithPath:(NSString *)path matches:(NSArray<NSString *> *)matches sort:(NSInteger)sort
				  descending:(BOOL)descending reloading:(COSearchResults *)previous operation:(NSOperation *)operation;
- (NSString *)nameForPath:(NSString *)path;
- (BOOL)containsOriginalAtPath:(NSString *)path;
- (BOOL)hasChangedHitAtPath:(NSString *)path;
- (NSArray *)sessionIdentityForPath:(NSString *)path;
- (BOOL)hasSameItem:(NSString *)path as:(COSearchResults *)other;
- (BOOL)isVolume:(NSString *)path;
- (NSArray<NSString *> *)order:(NSArray<NSString *> *)paths sort:(NSInteger)sort descending:(BOOL)descending
					operation:(NSOperation *)operation;
@end
