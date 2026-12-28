#import <Cocoa/Cocoa.h>

@class Controller, COFolderOrder, COSearchRoute;

// Read-only snapshot of the destination of the existing parent command.
@interface COParentListing : NSObject
- (instancetype)initWithChild:(NSString *)child archive:(NSDictionary *)archive order:(COFolderOrder *)order;
- (instancetype)initWithChild:(NSString *)child searchRoute:(COSearchRoute *)route;
- (BOOL)prepareForOperation:(NSOperation *)operation;
@property (nonatomic, readonly) NSString *parentPath;
@property (nonatomic, readonly) NSArray<NSString *> *paths;
@property (nonatomic, readonly) NSUInteger selectedSlot, unknownCount;
@property (nonatomic, readonly) BOOL readFromLeft;
@end

@interface COParentPreview : NSObject
- (instancetype)initWithController:(Controller *)controller;
- (void)cancel;
@end
