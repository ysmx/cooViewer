#import <Foundation/Foundation.h>

@class XADItem;

@interface XADWrapper : NSObject

- (instancetype)initWithPath:(NSString *)path;
- (instancetype)initWithPath:(NSString *)path error:(NSError **)error;
@property (nonatomic, readonly) NSArray<XADItem *> *contents;
@property (nonatomic, readonly) BOOL crypted;
- (void)setPassword:(NSString *)password;
- (BOOL)checkPassword;
- (NSData *)itemForPath:(NSString *)path;

@end
