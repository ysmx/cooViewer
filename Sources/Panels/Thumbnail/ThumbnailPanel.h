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
- (void)setTarget:(ThumbnailController *)target;
- (void)wheelSetting:(float)set;
@end
