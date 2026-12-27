/* BookmarkController */

#import <Cocoa/Cocoa.h>
#import "Controller.h"
#import "BookmarkPanel.h"

@interface BookmarkController : NSObject <NSMenuItemValidation>
{
	IBOutlet Controller *controller;

    IBOutlet BookmarkPanel *allBookmarkPanel;
    IBOutlet NSTableView *allBookmarkTableView;
    IBOutlet NSTableView *allBookNameTableView;
	IBOutlet NSSplitView *allBookmarkSplitView;

    IBOutlet NSMenu *contextMenuItem;

    IBOutlet NSButton *deleteAllBookmarkButton;
    IBOutlet NSButton *addAllBookmarkButton;
    IBOutlet NSButton *openInSelfButton;

	NSUserDefaults *defaults;

	NSMutableDictionary *allBookmark;
	NSMutableArray *bookNameArray;

}

- (void)setSplitViewPosition:(NSSplitView *)splitView position:(NSString *)position;

// A folder's items and its images can have different records at the same path.
- (void)editBookmarksSelectingKey:(NSString *)key;
- (BOOL)validateMenuItem:(NSMenuItem *)anItem;

- (IBAction)deleteRow:(id)sender;
- (IBAction)deleteBookRow:(id)sender;
- (IBAction)ok:(id)sender;
- (IBAction)cancel:(id)sender;
- (IBAction)addNewBookmark:(id)sender;
- (IBAction)openInFinder:(id)sender;
- (IBAction)openInSelf:(id)sender;
@end
