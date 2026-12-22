/* COPopUpTextField */

#import <Cocoa/Cocoa.h>

@interface COPopUpTextField : NSTextField
{
	NSPopUpButton *pb;
	NSButton *parentButton;
}
- (void)setParentName:(NSString *)parent currentName:(NSString *)name maxWidth:(CGFloat)width
			   target:(id)target action:(SEL)action;

@end
