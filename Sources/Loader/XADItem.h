#import <Foundation/Foundation.h>
#import <XADMaster/XADArchive.h>

@interface XADItem : NSObject

- (instancetype)initWithArchive:(XADArchive *)source index:(int)entry;
@property (nonatomic, readonly) NSString *path;
@property (nonatomic, readonly) BOOL encrypted;
@property (nonatomic, readonly) BOOL empty;
- (NSData *)data;
- (BOOL)extractToPath:(NSString *)destination error:(NSError **)error;

@end
