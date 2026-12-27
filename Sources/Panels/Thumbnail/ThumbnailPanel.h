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
// Window coordinates; empty on displays without one.
@property (nonatomic, readonly) NSRect cameraHousing;
- (void)fitToViewer;
- (void)setTarget:(ThumbnailController *)controller;
- (void)wheelSetting:(float)value;
@end
