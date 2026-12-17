/* BookmarkPanel */

#import <Cocoa/Cocoa.h>

@interface BookmarkPanel : NSPanel
{
	id target;
	SEL selector;
}
- (void)setTarget:(id)target;
- (void)setAction:(SEL)action;
@end
