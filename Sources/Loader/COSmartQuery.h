#import <Foundation/Foundation.h>

@interface COSmartQuery : NSObject
- (instancetype)initWithString:(NSString *)query;
// Set only during the initial, single-worker scan. Clear before sharing the query.
@property (nonatomic, copy) void (^didInspectItem)(void);
// Background only. -1 unknown/cancelled, 0 absent, 1 direct, 2 descendant.
- (NSInteger)matchPath:(NSString *)path operation:(NSOperation *)op;
// No filesystem access. Pass nil for loose images.
- (BOOL)matchesPage:(NSString *)item inBook:(NSString *)book;
- (BOOL)allowsDescentInto:(NSString *)path;
@end
