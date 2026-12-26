#import "COAppearanceStore.h"

BOOL COStoreAppearance(NSUserDefaults *defaults, NSString *key, id value)
{
	if (![value isKindOfClass:NSColor.class] && ![value isKindOfClass:NSFont.class]) return NO;
	NSError *error = nil;
	NSData *data = [NSKeyedArchiver archivedDataWithRootObject:value requiringSecureCoding:YES error:&error];
	if (!data || error) return NO;
	[defaults setObject:data forKey:key];
	return YES;
}

static id COReadAppearance(NSUserDefaults *defaults, NSString *key, Class type)
{
	NSData *data = [defaults dataForKey:key];
	if (!data.length) return nil;
	@try {
		// NSArchiver writes a byte order signature before its class table.
		// Never retry corrupt keyed archives with the legacy decoder.
		const unsigned char *bytes = data.bytes;
		BOOL legacy = data.length > 13 && bytes[1] == 11 &&
			(!memcmp(bytes + 2, "streamtyped", 11) || !memcmp(bytes + 2, "typedstream", 11));
		if (!legacy) {
			// Foundation may return a property-list scalar (e.g. NSString)
			// even when a different root class was requested.
			id value = [NSKeyedUnarchiver unarchivedObjectOfClass:type fromData:data error:nil];
			return [value isKindOfClass:type] ? value : nil;
		}
		// Only the pre-1.8 preference format requires this decoder. Keep an
		// unreadable value intact so another version can still recover it.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
		id value = [NSUnarchiver unarchiveObjectWithData:data];
#pragma clang diagnostic pop
		if (![value isKindOfClass:type]) return nil;
		if ([data isEqual:[defaults dataForKey:key]]) COStoreAppearance(defaults, key, value);
		return value;
	} @catch (NSException *exception) {
		return nil;
	}
}

NSColor *COStoredColor(NSUserDefaults *defaults, NSString *key, NSColor *fallback)
{
	return COReadAppearance(defaults, key, NSColor.class) ?: fallback;
}

NSFont *COStoredFont(NSUserDefaults *defaults, NSString *key, NSFont *fallback)
{
	return COReadAppearance(defaults, key, NSFont.class) ?: fallback;
}
