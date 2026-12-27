#import <Foundation/Foundation.h>

@class COImageLoader;

// Used for menu labels and position units only.
typedef NS_ENUM(NSInteger, COReadingKind) {
	COReadingFolder, COReadingBook, COReadingImages
};

typedef struct {
	int readMode;
	int sortMode;
	BOOL descending;
} COReadingSettings;

FOUNDATION_EXPORT COReadingKind COReadingKindForLoader(COImageLoader *loader);
FOUNDATION_EXPORT COReadingKind COReadingKindForRecord(NSDictionary *record);
FOUNDATION_EXPORT BOOL COCanPair(NSSize originalSize, int page, BOOL previous, NSArray *marks, int threshold);
FOUNDATION_EXPORT BOOL COReadsSpreads(COImageLoader *loader, int readMode);
FOUNDATION_EXPORT NSString *const COOpenImageFoldersAsBooksKey;
FOUNDATION_EXPORT BOOL COStartsReadingFolders(NSUserDefaults *defaults);
FOUNDATION_EXPORT COReadingSettings COReadingDefaults(NSUserDefaults *defaults);
FOUNDATION_EXPORT void COSaveReadingDefaults(NSUserDefaults *defaults, COReadingSettings settings);
FOUNDATION_EXPORT COReadingSettings COResolveReadingSettings(NSUserDefaults *defaults, NSDictionary *overrides, COImageLoader *loader);
FOUNDATION_EXPORT NSArray<NSString *> *COReadingDirections(void);
FOUNDATION_EXPORT NSArray<NSString *> *COReadingModes(COReadingKind kind);
FOUNDATION_EXPORT NSString *COReadingDirectionTitle(COReadingKind kind);
FOUNDATION_EXPORT NSString *COReadingNumberTitle(COReadingKind kind);
FOUNDATION_EXPORT NSString *COReadingActionTitle(COReadingKind kind, NSInteger action, BOOL grid, BOOL numbersVisible);
