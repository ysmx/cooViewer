#import <Cocoa/Cocoa.h>

// Positions follow physical keys. Only their legends and collisions with
// character shortcuts depend on the current input source.
@interface COPositionKeyboard : NSObject
- (instancetype)initWithLayoutData:(NSData *)data keyboardType:(UInt32)type;
- (unichar)characterForCode:(unsigned short)code;
@end
