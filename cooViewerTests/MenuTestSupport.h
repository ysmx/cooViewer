#import <AppKit/AppKit.h>
#import "Controller.h"

// A missing connection should produce an assertion failure, never an
// out-of-bounds exception or a match on a translated, stateful title.
static inline NSMenuItem *COTestMenuItem(NSMenu *menu, id target, SEL action)
{
	for (NSMenuItem *item in menu.itemArray)
		if (item.target == target && item.action == action) return item;
	return nil;
}

static inline NSMenuItem *COTestMainMenuItem(SEL action)
{
	for (NSMenuItem *parent in NSApp.mainMenu.itemArray) {
		NSMenuItem *item = COTestMenuItem(parent.submenu, NSApp.delegate, action);
		if (item) return item;
	}
	return nil;
}

static inline NSMenu *COTestViewerMenu(NSInteger tag)
{
	for (NSMenuItem *parent in NSApp.mainMenu.itemArray) {
		for (NSMenuItem *item in parent.submenu.itemArray) {
			if (item.target == NSApp.delegate && item.action == @selector(performViewerMenuAction:) && item.tag == tag)
				return parent.submenu;
		}
	}
	return nil;
}

static inline NSMenuItem *COTestParentItem(NSMenu *menu)
{
	for (NSMenuItem *item in menu.supermenu.itemArray)
		if (item.submenu == menu) return item;
	return nil;
}
