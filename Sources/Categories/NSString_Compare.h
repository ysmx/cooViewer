#import <Foundation/Foundation.h>

@interface NSString (AddingCompare)

- (NSComparisonResult)finderCompareS:(NSString *)aString;

- (NSComparisonResult)versionCompare:(NSString *)aString;
@end
