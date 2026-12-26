#import <Cocoa/Cocoa.h>
#import <Quartz/Quartz.h>

@interface COPDFImageRep : NSPDFImageRep

@property (nonatomic, readonly) NSData *documentData;
@property (nonatomic, readonly) BOOL encrypted;

+ (instancetype)imageRepWithContentsOfFile:(NSString *)filename error:(NSError **)error;
- (COPDFImageRep *)representationForPage:(NSInteger)page;
- (NSArray *)linkListAtPage:(NSInteger)page;

@end
