#import "COPositionKeyboard.h"
#import <Carbon/Carbon.h>

@implementation COPositionKeyboard {
	unichar _characters[128];
}

- (instancetype)init
{
	TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
	NSData *data = source ? (__bridge NSData *)TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) : nil;
	if (!data) {
		if (source) CFRelease(source);
		source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
		data = source ? (__bridge NSData *)TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) : nil;
	}
	self = [self initWithLayoutData:data keyboardType:LMGetKbdType()];
	if (source) CFRelease(source);
	return self;
}

- (instancetype)initWithLayoutData:(NSData *)data keyboardType:(UInt32)type
{
	if (!(self = [super init])) return nil;
	const UCKeyboardLayout *layout = data.bytes;
	if (!layout) return self;
	for (UInt16 code = 0; code <= kVK_ANSI_Grave; ++code) {
		UInt32 dead = 0;
		UniChar label[4];
		UniCharCount length = 0;
		OSStatus status = UCKeyTranslate(layout, code, kUCKeyActionDown, 0, type, 0, &dead, 4, &length, label);
		if (status || dead || length != 1 || label[0] <= ' ') continue;
		_characters[code] = label[0];
	}
	return self;
}

- (unichar)characterForCode:(unsigned short)code
{
	return code < sizeof(_characters) / sizeof(*_characters) ? _characters[code] : 0;
}
@end
