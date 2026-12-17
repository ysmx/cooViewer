
#import <Cocoa/Cocoa.h>
#import "Controller.h"


@interface FullImagePanel : NSPanel {
	NSArray *keyArray;
	Controller *target;
	BOOL fitMode;
}
- (void)setFitMode:(BOOL)yes;
- (void)setTarget:(Controller *)target;
- (void)setPageKey:(NSArray *)array;
-(void)setSelfMaxSize;
@end
