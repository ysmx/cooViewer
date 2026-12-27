#import "Controller.h"

// Input adapters have bindings, the current gesture and their outlets.
// The reader session and its mutable page data live in COReaderInternal.h.
@interface Controller ()
{
	MultiClickRemoteBehavior* remoteControlBehavior;
	NSTimer *remoteRepeatTimer;
	IBOutlet PreferenceController *prefController;
	NSMutableArray *keyArray;
	NSMutableArray *keyArrayMode2;
	NSMutableArray *keyArrayMode3;
	NSMutableArray *mouseArray;
	NSMutableArray *mouseArrayMode2;
	NSMutableArray *mouseArrayMode3;
	float wheelSensitivity;
	NSTimer *wheelTimer;
	COReadingPosition *pointerPosition;
	id<COReaderActions> pointerActions; // Bound before entering a menu tracking loop.
	IBOutlet CustomImageView *imageView;
	IBOutlet CustomWindow *window;
}
@property (nonatomic, readonly) int fitScreenMode, canScrollMode;
- (BOOL)beginViewerInputStoppingSlideshow:(BOOL)stop;
@end

@interface Controller (InputBindings)
- (BOOL)getKeyAction:(unichar)character mod:(int)cMod mode:(int)mode slideshow:(BOOL)slideshow;
- (BOOL)getMouseAction:(int)button mod:(int)cMod mode:(int)mode left:(BOOL)left;
@end
