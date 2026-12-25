#import <Cocoa/Cocoa.h>

// AppKit appearance preferences written by older releases use typed streams.
// Only this boundary needs to know how to read and migrate those values.
FOUNDATION_EXPORT NSColor *COStoredColor(NSUserDefaults *defaults, NSString *key, NSColor *fallback);
FOUNDATION_EXPORT NSFont *COStoredFont(NSUserDefaults *defaults, NSString *key, NSFont *fallback);
FOUNDATION_EXPORT BOOL COStoreAppearance(NSUserDefaults *defaults, NSString *key, id value);
