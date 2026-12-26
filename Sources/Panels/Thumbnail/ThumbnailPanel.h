/* ThumbnailPanel */

#import <Cocoa/Cocoa.h>
#import "ThumbnailController.h"
#import "ThumbnailMatrix.h"

@class CustomWindow;

@interface ThumbnailPanel : NSPanel
{
	IBOutlet CustomWindow *viewerWindow;
    IBOutlet ThumbnailMatrix *matrix;
	ThumbnailController *target;
	float setting;
}
- (void)fitToViewer;
- (void)setTarget:(ThumbnailController *)controller;
- (void)wheelSetting:(float)value;
@end
