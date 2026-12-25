#import <Foundation/Foundation.h>

// Match the decimal units used by Finder and NSByteCountFormatter.
static const NSUInteger COPreviewMegabyte = 1000000;

// A disposable store for rendered previews. A generation is captured before
// reading the original, so a late result cannot populate a cleared cache.
@interface COPreviewCache : NSObject
+ (instancetype)sharedCache;
- (instancetype)initWithDirectory:(NSURL *)directory defaults:(NSUserDefaults *)defaults;
- (instancetype)initWithDirectory:(NSURL *)directory byteLimit:(NSUInteger)byteLimit defaults:(NSUserDefaults *)defaults;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@property (nonatomic) NSUInteger byteLimit;
@property (nonatomic, readonly) NSObject *generation;
- (NSObject *)generationForOperation:(NSOperation *)operation;

// Only preview workers look up records. Compression and writes run separately.
- (NSDictionary *)recordForKey:(NSArray *)key generation:(NSObject *)generation;
- (void)storeForKey:(NSArray *)key generation:(NSObject *)generation cost:(NSUInteger)cost produce:(NSDictionary *(^)(void))produce;

// Completions run on the main thread. A negative size indicates an I/O error.
- (void)measureWithCompletion:(void (^)(int64_t bytes))completion;
- (void)clearWithCompletion:(void (^)(BOOL success))completion;
// End this store's lifetime without changing preferences or deleting previews.
// Already queued encodes can finish, but cannot reopen the database.
- (void)invalidate;
@end
