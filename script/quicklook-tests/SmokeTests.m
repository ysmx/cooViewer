#import <AppKit/AppKit.h>
#import <Quartz/Quartz.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
#import "COComicArchive.h"

@interface COPreviewViewController : NSViewController <QLPreviewingController>
@property(readonly) NSImageView *imageView;
@property(readonly) COComicArchive *comic;
@property(readonly) COComicArchive *thumbnailReader;
@property(readonly) NSArray<NSNumber *> *pageIndexes;
@property(readonly) NSArray<NSButton *> *pageButtons;
@property(readonly) NSScrollView *sidebar;
@property(readonly) NSView *pageList;
@property(readonly) dispatch_queue_t readerQueue;
@property(readonly) dispatch_queue_t thumbnailQueue;
- (void)loadVisibleThumbnails;
@property(readonly) NSUInteger selectedPage;
@property(readonly) NSUInteger fullImageDecodeCount;
- (void)selectPageAtIndex:(NSUInteger)index;
@end
@interface COThumbnailProvider : QLThumbnailProvider
@end
@interface COTestThumbnailRequest : NSObject
@property NSURL *fileURL;
@property CGSize maximumSize;
@property CGFloat scale;
@end
@implementation COTestThumbnailRequest
@end

// Count actual requests for a filesystem path without opening a real user's file.
@interface COTestArchiveURL : NSObject <NSCopying>
@property NSURL *fileURL;
@property NSUInteger pathReads;
@property NSUInteger completions;
@property NSError *error;
@property BOOL failRead;
@end
@implementation COTestArchiveURL
- (NSString *)path {
    self.pathReads++;
    if (self.failRead) [NSException raise:NSFileHandleOperationException format:@"Synthetic read failure"];
    return self.fileURL.path;
}
- (NSString *)pathExtension { return self.fileURL.pathExtension; }
- (BOOL)isFileURL { return YES; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

static void check(BOOL ok, NSString *message) {
    if (!ok) { NSLog(@"FAIL: %@", message); exit(1); }
    printf("PASS: %s\n", message.UTF8String);
}
static BOOL waitFor(BOOL (^condition)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:15];
    while (!condition() && deadline.timeIntervalSinceNow > 0)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return condition();
}

static void testSupersededPreviews(NSURL *directory) {
    COPreviewViewController *controller = [COPreviewViewController new];
    controller.view.frame = NSMakeRect(0,0,300,360);
    NSMutableArray<COTestArchiveURL *> *requests = [NSMutableArray array];
    __block NSUInteger completions = 0;
    dispatch_suspend(controller.readerQueue);
    for (NSString *name in @[@"normal.zip", @"normal.rar", @"normal.cbz"]) {
        COTestArchiveURL *request = [COTestArchiveURL new];
        request.fileURL = [directory URLByAppendingPathComponent:name];
        [requests addObject:request];
        [controller preparePreviewOfFileAtURL:(id)request completionHandler:^(NSError *error) {
            check(NSThread.isMainThread, @"preview completion delivered on main thread");
            request.completions++;
            request.error = error;
            completions++;
        }];
    }
    dispatch_resume(controller.readerQueue);
    check(waitFor(^BOOL { return completions == 3; }), @"all three queued requests complete");
    for (NSUInteger i=0; i<2; i++) {
        NSError *error = requests[i].error;
        check(requests[i].completions == 1 && [error.domain isEqual:NSCocoaErrorDomain] &&
              error.code == NSUserCancelledError && requests[i].pathReads == 0,
              @"superseded preview cancelled before inspecting the file");
    }
    check(requests.lastObject.completions == 1 && !requests.lastObject.error && requests.lastObject.pathReads > 0 &&
          controller.imageView.image && controller.fullImageDecodeCount == 1,
          @"only the last queued preview reads its archive and displays the cover");

    NSError *error = nil;
    COComicArchive *comic = [[COComicArchive alloc] initWithURL:[directory URLByAppendingPathComponent:@"fallback.zip"] error:&error];
    NSImage *cover = [comic firstReadableImageWithMaxPixelSize:1600 page:NULL
        cancelled:^BOOL { return comic.imageReadAttempts > 0; } error:&error];
    check(!cover && comic.imageReadAttempts == 1 && error.code == NSUserCancelledError,
          @"cancellation during cover search stops before the next candidate");
}

static COPreviewViewController *preparePreview(NSURL *url, NSSize size) {
    COPreviewViewController *controller = [COPreviewViewController new];
    controller.view.frame = (NSRect){NSZeroPoint, size};
    __block BOOL ready = NO;
    __block NSError *failure = nil;
    [controller preparePreviewOfFileAtURL:url completionHandler:^(NSError *error) {
        failure = error;
        ready = YES;
    }];
    check(waitFor(^BOOL { return ready; }) && !failure && controller.imageView.image,
          [url.lastPathComponent stringByAppendingString:@" preview prepared"]);
    return controller;
}

static void finishPreviewReads(COPreviewViewController *controller) {
    dispatch_group_t reads = dispatch_group_create();
    dispatch_group_async(reads, controller.readerQueue, ^{});
    dispatch_group_async(reads, controller.thumbnailQueue, ^{});
    __block BOOL finished = NO;
    dispatch_group_notify(reads, dispatch_get_main_queue(), ^{ finished = YES; });
    check(waitFor(^BOOL { return finished; }), @"pending image and thumbnail results delivered");
}

static void testOriginalPageNumbers(NSURL *fixture, BOOL japanese) {
    COPreviewViewController *controller = preparePreview(fixture, NSMakeSize(900,750));
    check(!controller.sidebar.hidden && [controller.pageIndexes isEqual:@[@1, @2]] &&
          controller.pageButtons.count == 2, @"visible sidebar skips the unreadable first page");
    NSString *second = japanese ? @"2ページ" : @"Page 2";
    NSString *third = japanese ? @"3ページ" : @"Page 3";
    check([controller.pageButtons[0].accessibilityLabel isEqual:second] &&
          [controller.pageButtons[1].accessibilityLabel isEqual:third] &&
          [controller.imageView.accessibilityLabel isEqual:second],
          @"sidebar and preview announce localized original page numbers");
    [controller.pageButtons[1] performClick:nil];
    finishPreviewReads(controller);
    check(controller.selectedPage == 1 && [controller.imageView.accessibilityLabel isEqual:third],
          @"selecting the second visible row announces original page three");
}

static void testTemporaryFailure(NSURL *fixture, BOOL redisplay, NSString *unavailable) {
    COPreviewViewController *controller = preparePreview(fixture, NSMakeSize(300,360));
    NSURL *offline = [fixture URLByAppendingPathExtension:@"offline"];
    NSFileManager *files = NSFileManager.defaultManager;
    NSImage *cover = controller.imageView.image;
    NSButton *second = controller.pageButtons[1];
    check([files moveItemAtURL:fixture toURL:offline error:NULL], @"temporarily move the previewed archive");
    controller.view.frame = NSMakeRect(0,0,900,750);
    [controller viewDidLayout];
    [second performClick:nil];
    finishPreviewReads(controller);
    check([files moveItemAtURL:offline toURL:fixture error:NULL], @"restore the same archive");
    check(second.enabled && [second.toolTip isEqual:unavailable] && second.image.size.width <= 1 &&
          controller.thumbnailReader.imageReadAttempts > 0,
          @"temporary image and thumbnail failures leave the page selectable");
    check(controller.imageView.image == cover && controller.selectedPage == 0 &&
          controller.pageButtons[0].state == NSControlStateValueOn && second.state == NSControlStateValueOff,
          @"failed click keeps the original image and selection");
    if (redisplay) {
        controller.view.frame = NSMakeRect(0,0,300,360);
        [controller viewDidLayout];
        controller.view.frame = NSMakeRect(0,0,900,750);
        [controller viewDidLayout];
        finishPreviewReads(controller);
        check(second.image.size.width > 1 && controller.selectedPage == 0,
              @"redisplaying the sidebar retries just the missing thumbnail");
    }
    [second performClick:nil];
    finishPreviewReads(controller);
    check(controller.selectedPage == 1 && controller.imageView.image != cover && second.enabled &&
          second.state == NSControlStateValueOn && !second.toolTip.length && second.image.size.width > 1,
          @"reselecting restores the page and thumbnail and clears the error");
}

static void testUnreadablePage(NSURL *fixture, NSString *unreadable) {
    COPreviewViewController *controller = preparePreview(fixture, NSMakeSize(900,750));
    NSButton *second = controller.pageButtons[1];
    [controller selectPageAtIndex:1];
    // Leave the failure queued for the main thread until the user returns to the cover.
    dispatch_sync(controller.readerQueue, ^{});
    [controller selectPageAtIndex:0];
    finishPreviewReads(controller);
    check(controller.comic.imageReadAttempts == 2 && controller.selectedPage == 0 &&
          second.enabled && !second.toolTip.length, @"a superseded failure cannot disable a page");
    [second performClick:nil];
    finishPreviewReads(controller);
    check(!second.enabled && [second.toolTip isEqual:unreadable] && controller.selectedPage == 0 &&
          second.state == NSControlStateValueOff, @"a corrupt page reports its localized permanent error");
    [controller loadVisibleThumbnails];
    finishPreviewReads(controller);
    check(controller.thumbnailReader.imageReadAttempts == 1, @"a corrupt thumbnail is not retried on every layout");
}

static void testReplacement(NSURL *fixture, NSString *changed) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSDictionary *timestamp = @{NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970:1700000000]};
    check([files setAttributes:timestamp ofItemAtPath:fixture.path error:NULL], @"set a whole-second file date");
    COPreviewViewController *controller = preparePreview(fixture, NSMakeSize(300,360));
    NSDictionary *original = [files attributesOfItemAtPath:fixture.path error:NULL];
    NSURL *moved = [fixture URLByAppendingPathExtension:NSUUID.UUID.UUIDString];
    check([files moveItemAtURL:fixture toURL:moved error:NULL] &&
          [files copyItemAtURL:moved toURL:fixture error:NULL] &&
          [files setAttributes:timestamp ofItemAtPath:fixture.path error:NULL],
          @"replace the archive with a copy that has the same length and date");
    NSDictionary *replacement = [files attributesOfItemAtPath:fixture.path error:NULL];
    check(![original[NSFileSystemFileNumber] isEqual:replacement[NSFileSystemFileNumber]] &&
          [original[NSFileModificationDate] isEqual:replacement[NSFileModificationDate]] &&
          [original[NSFileSize] isEqual:replacement[NSFileSize]], @"only the file identity differs");
    controller.view.frame = NSMakeRect(0,0,900,750);
    [controller viewDidLayout];
    [controller.pageButtons[1] performClick:nil];
    finishPreviewReads(controller);
    check(controller.selectedPage == 0 && !controller.pageButtons[1].enabled &&
          [controller.pageButtons[1].toolTip isEqual:changed] && controller.thumbnailReader.imageReadAttempts == 1 &&
          controller.pageButtons[1].image.size.width <= 1, @"both readers reject a replacement archive");
}

static void checkArchiveError(NSError *error, COComicArchiveError code, NSString *key, NSDictionary *translations) {
    NSString *expected = translations[key];
    check([error.domain isEqual:COComicArchiveErrorDomain] && error.code == code &&
          expected.length && ![expected isEqual:key] && [error.localizedDescription isEqual:expected],
          [key stringByAppendingString:@" error and translation"]);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        setbuf(stdout, NULL);
        NSString *directory = @(argv[1]);
        NSURL *(^url)(NSString *) = ^NSURL *(NSString *name) {
            return [NSURL fileURLWithPath:[directory stringByAppendingPathComponent:name]];
        };
        NSString *language = argc > 2 ? @(argv[2]) : NSBundle.mainBundle.preferredLocalizations.firstObject;
        BOOL japanese = [language isEqual:@"ja"];
        NSURL *tableURL = [NSBundle.mainBundle URLForResource:@"QuickLook" withExtension:@"strings"
                                                  subdirectory:nil localization:language];
        NSDictionary *translations = [[NSString stringWithContentsOfURL:tableURL encoding:NSUTF8StringEncoding
                                                                  error:NULL] propertyListFromStringsFileFormat];
        check(translations.count && [tableURL.URLByDeletingLastPathComponent.lastPathComponent
              isEqual:[language stringByAppendingString:@".lproj"]], @"load the requested language from the test bundle");
        testSupersededPreviews([NSURL fileURLWithPath:directory isDirectory:YES]);
        testOriginalPageNumbers(url(@"fallback-many.zip"), japanese);
        testTemporaryFailure(url(@"normal.cbz"), YES, translations[@"ArchiveUnavailable"]);
        testTemporaryFailure(url(@"normal.zip"), NO, translations[@"ArchiveUnavailable"]);
        testUnreadablePage(url(@"bad-page.cbz"), translations[@"UnreadablePage"]);
        testReplacement(url(@"replacement.cbz"), translations[@"ArchiveChanged"]);

        NSError *error = nil;
        COTestArchiveURL *failedURL = [COTestArchiveURL new];
        failedURL.fileURL = url(@"normal.cbz");
        failedURL.failRead = YES;
        check(![[COComicArchive alloc] initWithURL:(id)failedURL error:&error], @"input exception handled");
        checkArchiveError(error, COComicArchiveReadFailed, @"ArchiveReadFailed", translations);
        failedURL.failRead = NO;
        COComicArchive *interrupted = [[COComicArchive alloc] initWithURL:(id)failedURL error:&error];
        failedURL.failRead = YES;
        check(![interrupted firstReadableImageWithMaxPixelSize:160 page:NULL error:&error] &&
              interrupted.imageReadAttempts == 1 && [COComicArchive canRetryError:error],
              @"interrupted archive reads are retryable without scanning every page");
        failedURL.failRead = NO;
        check([interrupted imageAtPage:0 maxPixelSize:160 error:NULL] != nil, @"retry after input exception succeeds");
        check(![[COComicArchive alloc] initWithURL:url(@"missing.cbz") error:&error], @"missing file rejected");
        checkArchiveError(error, COComicArchiveUnavailable, @"ArchiveUnavailable", translations);
        COComicArchive *noCover = [[COComicArchive alloc] initWithURL:url(@"no-cover.cbz") error:&error];
        check(![noCover firstReadableImageWithMaxPixelSize:160 page:NULL error:&error] &&
              noCover.imageReadAttempts == 8, @"cover search stops after eight unreadable pages");
        checkArchiveError(error, COComicArchiveNoReadableCover, @"NoReadableCover", translations);
        check(![noCover imageAtPage:0 maxPixelSize:160 error:&error], @"unreadable page rejected");
        checkArchiveError(error, COComicArchiveUnreadablePage, @"UnreadablePage", translations);
        check(![noCover imageAtPage:9 maxPixelSize:160 error:&error], @"missing page rejected");
        checkArchiveError(error, COComicArchivePageOutOfRange, @"PageOutOfRange", translations);
        COComicArchive *mixedCase = [[COComicArchive alloc] initWithURL:url(@"case.CbZ") error:&error];
        check([mixedCase.pageNames isEqual:@[@"page2.PnG", @"page10.PNG"]] &&
              [mixedCase imageAtPage:0 maxPixelSize:32 error:&error] && [mixedCase imageAtPage:1 maxPixelSize:32 error:&error],
              @"mixed-case archive and page extensions preserve both original names");
        for (NSString *name in @[@"normal.cbz", @"normal.cbr", @"normal.zip", @"normal.rar", @"mixed.cbz", @"mixed.cbr", @"mixed.zip", @"mixed.rar"]) {
            NSError *error = nil;
            COComicArchive *comic = [[COComicArchive alloc] initWithURL:url(name) error:&error];
            check(comic.pageNames.count == 2 && [comic.pageNames[0] isEqual:@"page2.png"],
                  [name stringByAppendingString:@" natural order"]);
            NSImage *image = [comic imageAtPage:0 maxPixelSize:32 error:&error];
            check(image && MAX(image.size.width, image.size.height) <= 32, [name stringByAppendingString:@" bounded decode"]);
            check([comic imageAtPage:2 maxPixelSize:32 error:&error] == nil, @"out-of-range rejected");
        }
        for (NSString *ext in @[@"cbz", @"cbr", @"zip", @"rar"]) {
            NSString *name = [@"fallback." stringByAppendingString:ext];
            COComicArchive *comic = [[COComicArchive alloc] initWithURL:url(name) error:&error];
            NSUInteger page = 0;
            check([comic firstReadableImageWithMaxPixelSize:128 page:&page error:&error] && page == 1,
                  [name stringByAppendingString:@" unreadable first image fallback"]);
            for (NSString *prefix in @[@"empty.", @"broken."]) {
                NSString *badName = [prefix stringByAppendingString:ext];
                error = nil;
                check(![[COComicArchive alloc] initWithURL:url(badName) error:&error] && error,
                      [badName stringByAppendingString:@" rejected with error"]);
                if ([badName isEqual:@"empty.zip"])
                    checkArchiveError(error, COComicArchiveNoImagePages, @"NoImagePages", translations);
            }
        }
        for (NSString *name in @[@"symlink.cbz", @"large-entry.cbz", @"many.cbz", @"encrypted.cbz", @"encrypted.zip", @"oversized-wrapper.tgz", @"cover.png"]) {
            check(![[COComicArchive alloc] initWithURL:url(name) error:&error], [name stringByAppendingString:@" rejected"]);
            if ([name isEqual:@"many.cbz"])
                checkArchiveError(error, COComicArchiveUnsupported, @"UnsupportedArchive", translations);
            if ([name isEqual:@"cover.png"])
                checkArchiveError(error, COComicArchiveUnsupportedExtension, @"UnsupportedExtension", translations);
        }
        for (NSString *name in @[@"normal.tar", @"normal.tgz", @"normal.tbz2", @"normal.txz", @"normal.7z", @"normal.jar", @"normal.pax", @"normal.cpio", @"page.png.gz", @"page.png.bz2", @"page.png.xz", @"over-256MiB.zip"]) {
            NSError *formatError = nil;
            COComicArchive *archive = [[COComicArchive alloc] initWithURL:url(name) error:&formatError];
            NSImage *cover = [archive firstReadableImageWithMaxPixelSize:128 page:NULL error:&formatError];
            check(cover && archive.decodedImageCount == 1, [name stringByAppendingString:@" first image without total-size cap"]);
        }
        COComicArchive *changed = [[COComicArchive alloc] initWithURL:url(@"changed.cbz") error:&error];
        NSMutableData *changedData = [NSMutableData dataWithContentsOfURL:url(@"changed.cbz")];
        [changedData appendBytes:"x" length:1];
        [changedData writeToURL:url(@"changed.cbz") atomically:YES];
        check(changed && ![changed imageAtPage:0 maxPixelSize:32 error:&error], @"file changed after enumeration rejected");
        checkArchiveError(error, COComicArchiveChanged, @"ArchiveChanged", translations);
        COComicArchive *unsafe = [[COComicArchive alloc] initWithURL:url(@"unsafe.cbz") error:&error];
        BOOL safeNames = YES;
        for (NSString *name in unsafe.pageNames)
            if ([name hasPrefix:@"/"] || [name.pathComponents containsObject:@".."] || [name hasPrefix:@"."]) safeNames = NO;
        check(safeNames, @"unsafe archive paths rejected or sanitized by XAD (no disk extraction)");
        COThumbnailProvider *provider = [[COThumbnailProvider alloc] init];
        COTestThumbnailRequest *request = [[COTestThumbnailRequest alloc] init];
        request.maximumSize = CGSizeMake(256, 256);
        request.scale = 2;
        for (NSString *name in @[@"normal.cbz", @"normal.cbr", @"normal.zip", @"normal.rar", @"normal.tar", @"normal.tgz", @"normal.tbz2", @"normal.txz", @"normal.7z", @"normal.jar", @"normal.cpio", @"normal.pax", @"page.png.gz", @"page.png.bz2", @"page.png.xz", @"over-256MiB.zip",
                                  @"mixed.zip", @"mixed.rar", @"empty.zip", @"empty.rar", @"broken.cbz", @"broken.zip", @"broken.rar"]) {
            request.fileURL = url(name);
            __block BOOL thumbnailReady = NO;
            __block BOOL thumbnailOK = NO;
            [provider provideThumbnailForFileRequest:(QLFileThumbnailRequest *)request completionHandler:^(QLThumbnailReply *reply, NSError *err) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    BOOL expectError = [name hasPrefix:@"broken."] || [name hasPrefix:@"empty."];
                    thumbnailOK = expectError ? (!reply && err) : (reply && !err);
                    if ([name isEqual:@"empty.zip"])
                        checkArchiveError(err, COComicArchiveNoImagePages, @"NoImagePages", translations);
                    thumbnailReady = YES;
                });
            }];
            check(waitFor(^BOOL { return thumbnailReady; }) && thumbnailOK, [name stringByAppendingString:@" thumbnail provider callback"]);
        }
        for (NSString *name in @[@"normal.cbz", @"normal.cbr", @"normal.zip", @"normal.rar", @"quality.zip", @"many-pages.zip", @"fallback.zip", @"large-image.zip"]) {
            NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
            COPreviewViewController *controller = [[COPreviewViewController alloc] init];
            __block BOOL ready = NO;
            __block NSError *previewError = nil;
            [controller preparePreviewOfFileAtURL:url(name) completionHandler:^(NSError *error) { previewError=error;ready=YES; }];
            check(waitFor(^BOOL { return ready; }) && !previewError && controller.imageView.image,
                  [name stringByAppendingString:@" view preview ready"]);
            NSUInteger count = [name isEqual:@"many-pages.zip"] ? 25 : [name isEqual:@"fallback.zip"] ? 1 : 2;
            if ([name isEqual:@"fallback.zip"]) {
                NSString *expected = japanese ? @"2ページ" : @"Page 2";
                check(controller.sidebar.hidden && [controller.pageIndexes isEqual:@[@1]] &&
                      [controller.pageButtons.firstObject.accessibilityLabel isEqual:expected] &&
                      [controller.imageView.accessibilityLabel isEqual:expected],
                      @"a single readable page retains its original number with the sidebar hidden");
            }
            check(controller.pageIndexes.count==count && controller.pageButtons.count==count,
                  [name stringByAppendingString:@" at most twenty-five sidebar pages"]);
            check(controller.fullImageDecodeCount==1 && controller.comic.decodedImageCount==1,
                  [name stringByAppendingString:@" only one full image initially decoded"]);
            check(MAX(controller.imageView.image.size.width,controller.imageView.image.size.height)<=1600,
                  [name stringByAppendingString:@" full image bounded to 1600 pixels"]);
            check(controller.preferredContentSize.width==900 && controller.preferredContentSize.height==750 && controller.imageView.frame.size.height>700,
                  [name stringByAppendingString:@" original fixed layout and full-height image area"]);
            printf("Lazy view ready %s: %.3f ms fullDecoded=%lu\n",name.UTF8String,(NSProcessInfo.processInfo.systemUptime-start)*1000,(unsigned long)controller.fullImageDecodeCount);
            if(count==25) {
                check(waitFor(^BOOL { return controller.pageButtons[1].image.size.width > 1; }), @"visible sidebar thumbnails generated");
                check(controller.pageButtons[24].image.size.width <= 1, @"offscreen page 25 thumbnail is not generated initially");
                printf("Lazy visible sidebar ready %s: %.3f ms\n",name.UTF8String,(NSProcessInfo.processInfo.systemUptime-start)*1000);
            }
            if(count>1) {
                NSTimeInterval selected = NSProcessInfo.processInfo.systemUptime;
                [controller selectPageAtIndex:1];
                check(waitFor(^BOOL { return controller.selectedPage==1; }) && controller.fullImageDecodeCount==2,
                      [name stringByAppendingString:@" sidebar selection loads requested page"]);
                printf("Lazy page 2 %s: %.3f ms\n",name.UTF8String,(NSProcessInfo.processInfo.systemUptime-selected)*1000);
                selected = NSProcessInfo.processInfo.systemUptime;
                [controller selectPageAtIndex:0];
                check(controller.selectedPage==0 && controller.fullImageDecodeCount==2,
                      [name stringByAppendingString:@" cached page avoids redecoding"]);
                printf("Lazy cached page %s: %.3f ms\n",name.UTF8String,(NSProcessInfo.processInfo.systemUptime-selected)*1000);
            }
            if(count==25) {
                NSTimeInterval selected = NSProcessInfo.processInfo.systemUptime;
                [controller selectPageAtIndex:4];
                check(waitFor(^BOOL { return controller.selectedPage==4; }) && controller.fullImageDecodeCount==3,
                      @"fifth page loads without decoding intervening full images or last page");
                printf("Lazy page 5 %s: %.3f ms\n",name.UTF8String,(NSProcessInfo.processInfo.systemUptime-selected)*1000);
                check(controller.comic.imageReadAttempts==3,@"thumbnail work independent of full-image reads");
                NSClipView *clip = controller.sidebar.contentView;
                [clip scrollToPoint:NSMakePoint(0,MAX(0,controller.pageList.frame.size.height-clip.bounds.size.height))];
                [controller loadVisibleThumbnails];
                check(waitFor(^BOOL { return controller.pageButtons[24].image.size.width > 1; }),@"scrolling generates page 25 thumbnail on demand");
                [controller selectPageAtIndex:24];
                check(waitFor(^BOOL { return controller.selectedPage==24; }) && controller.fullImageDecodeCount==4,@"page 25 full image loads only when selected");
            }
            [controller selectPageAtIndex:99];
            check(controller.selectedPage<count,@"out-of-range sidebar selection ignored");
        }
        COPreviewViewController *compact = [[COPreviewViewController alloc] init];
        compact.view.frame = NSMakeRect(0,0,300,360);
        [compact viewDidLayout];
        __block BOOL compactReady=NO;
        [compact preparePreviewOfFileAtURL:url(@"many-pages.zip") completionHandler:^(NSError *error){compactReady=!error;}];
        check(waitFor(^BOOL{return compactReady;}) && compact.sidebar.hidden,@"compact Finder-style pane hides sidebar");
        check(compact.comic.imageReadAttempts==1 && compact.fullImageDecodeCount==1,@"compact pane reads only the first full image");
        BOOL noExtraThumbnails=YES;
        for(NSUInteger i=1;i<compact.pageButtons.count;i++) if(compact.pageButtons[i].image.size.width > 1) noExtraThumbnails=NO;
        check(noExtraThumbnails,@"compact pane does not generate sidebar thumbnails");
        for (NSString *name in @[@"empty.zip", @"broken.rar"]) {
            COPreviewViewController *controller = [[COPreviewViewController alloc] init];
            __block BOOL ready=NO; __block NSError *error=nil;
            [controller preparePreviewOfFileAtURL:url(name) completionHandler:^(NSError *e){error=e;ready=YES;}];
            check(waitFor(^BOOL{return ready;}) && error && !controller.imageView.image,
                  [name stringByAppendingString:@" view preview error callback"]);
            if ([name isEqual:@"empty.zip"])
                checkArchiveError(error, COComicArchiveNoImagePages, @"NoImagePages", translations);
        }

    }
    return 0;
}
