#import <Cocoa/Cocoa.h>
#import "Controller.h"
#import "LoupeView.h"

// Forward-declared, not #import-ed: AccessoryView.h #imports this header
// (for its own typed controller/imageView outlets), so importing
// AccessoryView.h back here would race the #import include guards. See
// CustomImageView.m for the real #import of these headers.
@class AccessoryView;
@class AccessoryWindow;

typedef NS_ENUM(NSUInteger, COPointerPhase) {
	COPointerIdle, COPointerPressed, COPointerScrollArmed, COPointerScrolling
};

@interface CustomImageView : NSImageView
{
	IBOutlet AccessoryWindow *accessoryWindow;
	IBOutlet AccessoryView *accessoryView;
	
	BOOL needFirstScroll;
	
	
	BOOL didFirst;
	NSWindow *lensWindow;
	int maxEnlargement;
	//rotate
	/*0=normal 1=left90 2=left180 3=left270(right90)*/
	int rotateMode;
	
	//lens
	int lensSize;
	float lensRate;
	NSPoint lensOldPoint;
	NSRect fRect;
	NSRect sRect;
	NSCursor *crossCursor;
	NSRect lensRect;
	
	
	/*#import <QuartzCore/QuartzCore.h>*/
	/*OTHER_LDFLAGS -weak_framework QuartzCore*/
	NSImage *_image;
	NSPoint oldPoint;
	NSPoint cursorMoved;
	BOOL rightPage;
	
	//id target; 
	Controller *target;
	SEL selector;
	double time;
	NSTimer *timer;
	float setting;
	

	
	int interpolation;
	int fitScreenMode;
	BOOL images;
	
	
	
	
	NSMutableDictionary *dragScrollDic;
	
	COPointerPhase pointerPhase;
	NSInteger pressedButton;
	
    
    id filters;
    BOOL useCalayer;
	
	@private
	NSMutableArray *urlRectArray;
	float mt_rotation;
	float mt_deltaZ;
	BOOL mt_didAction;
	COReadingPosition *pressedPosition;
	int pendingDoubleClickRestorePage;
}

-(void)setScreenFitMode:(int)mode;

-(void)setUseCalayer:(BOOL)use;
-(void)setInterpolation:(int)index;
-(void)setImages:(NSImage *)image;

-(BOOL)pageMover;
-(int)tempPageNum;
- (void)beginPageEntry;
- (void)appendPageDigit:(int)digit;
- (void)deletePageDigit;
- (void)cancelPageEntry;
- (void)cancelPointerInteraction;

-(void)drawImages:(NSImage*)image1 and:(NSImage*)image2;
-(void)drawImage:(NSImage*)image;

-(BOOL)scrollTo:(NSPoint)point;
-(void)scrollToPoint:(NSPoint)newOrigin;
-(void)_scrollToPoint:(NSPoint)point;
-(void)scrollUp;
-(void)scrollDown;
-(void)scrollToTop;
- (NSValue *)scrollFraction;
- (void)scrollToFraction:(NSPoint)fraction;
-(void)scrollToLast;

-(BOOL)next;
-(BOOL)prev;


-(void)setDragScroll:(NSArray*)array mode:(int)mode;
//-(void)setAccessory:(id)ac;

- (BOOL)isLoupeVisible;
-(void)setLoupe;
-(void)setLoupeRate;
-(void)drawLoupe;
-(BOOL)loupeIsVisible;

-(void)rotateRight;
-(void)rotateLeft;

-(void)setPageString:(NSString*)string;
-(NSString*)pageString;

-(int)displayedImageIndexAtCurrentMouseLocation;
- (int)displayedImageIndexAtWindowPoint:(NSPoint)pt;
- (NSImage *)shelfImageAtIndex:(int)index;
- (NSSize)shelfCoverBounds;
- (NSImageInterpolation)imageInterpolation;
- (NSRect)shelfRectForSlot:(COShelfSlot)slot;
- (int)visibleShelfIndexForSlot:(COShelfSlot)slot;
- (COReadingPosition *)positionForEvent:(NSEvent *)event;
- (COReadingPosition *)positionForSlot:(COShelfSlot)slot;
- (COShelfSlot)slotForSpreadImage:(int)index;
@property (nonatomic, readonly) BOOL isShelfMoving;
- (void)transitionShelfBy:(int)step;
- (void)refreshShelfKeys;
- (void)finishShelfMotion;
- (void)clearShelfLayers;
@property (nonatomic, readonly) BOOL reversesSpreadOrder;
-(void)setSlideshow:(BOOL)b;
-(void)setInfoString:(NSString*)string;

- (AccessoryView *)accessoryView;
-(void)setAccessoryWindowFrame;
@end
