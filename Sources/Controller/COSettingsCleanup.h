#import <Foundation/Foundation.h>

typedef NSString *(^COBookPathResolver)(NSDictionary *entry);
typedef NSUInteger (^COApplyMissingRecords)(NSDictionary *books, NSCountedSet *pages);

// A cleanup is tied to its original store. Each step scans one record.
// The last step rechecks absence and commits the surviving deletions once.
@interface COSettingsCleanup : NSObject
@property (nonatomic, readonly) NSUInteger count, processed, removed, deferred;
- (instancetype)initWithBooks:(NSDictionary *)books pages:(NSArray *)pages apply:(COApplyMissingRecords)apply;
- (BOOL)advanceWithResolver:(COBookPathResolver)resolve;
- (void)cancel;
@end
