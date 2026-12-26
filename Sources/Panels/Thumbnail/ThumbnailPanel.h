/* ThumbnailPanel */

#import <Cocoa/Cocoa.h>
#import "ThumbnailController.h"
#import "ThumbnailMatrix.h"

@interface ThumbnailPanel : NSPanel
{
    IBOutlet ThumbnailMatrix *matrix;
	ThumbnailController *target;
	float setting;
}
+ (NSRect)frameForScreen:(NSScreen *)screen;
- (void)setTarget:(ThumbnailController *)controller;
- (void)wheelSetting:(float)value;
@end
