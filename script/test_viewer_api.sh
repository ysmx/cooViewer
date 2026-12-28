#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Reject accidental imports of writable state, including from another header.
check_imports() {
    local header="$1" file
    shift
    while IFS= read -r file; do
        case " $* " in
            *" $file "*) ;;
            *) echo "Unexpected import of $header.h in $file" >&2; exit 1 ;;
        esac
    done < <(grep -rEl "^[[:space:]]*#[[:space:]]*(import|include).*[/<\"]$header\\.h[>\"]" Sources)
}

controller=Sources/Controller
check_imports COInputInternal "$controller/COReaderInternal.h" "$controller/Controller_input.m"
check_imports COReaderInternal "$controller/Controller.m" "$controller/Controller_reader.m"
check_imports COReadingNavigationInternal "$controller/COReadingNavigation.m" "$controller/Controller.m"
check_imports COReadingSession "$controller/COReadingSession.m" "$controller/COReadingNavigation.m" "$controller/COReaderInternal.h"
check_imports COImageOrder "$controller/Controller.m" "$controller/COReadingNavigation.m" "$controller/COReadingSession.m" Sources/Loader/COImageLoader.m

# Clang does not give "may not respond" its own warning group. Use the
# app's flags, including the exception for the bundled XADMaster C headers.
# Compile the same headers as the input adapters. Clang verifies both the
# allowed calls and each expected diagnostic. A newly visible method fails
# this test even if no UI has called it yet.
xcrun --sdk macosx clang -x objective-c -fsyntax-only -fblocks -fobjc-weak \
    -ISources/Controller -ISources/Loader -ISources/Categories -ISources/Remote \
    -Werror -Wno-error=strict-prototypes -ferror-limit=0 -Xclang -verify -Xclang -verify-ignore-unexpected=note - <<'EOF'
#import "COInputInternal.h"

void checkViewerAPI(Controller *viewer, id<COThumbnailHost> host, ThumbnailController *grid, COReadingPosition *item)
{
    [viewer.displayActions selectSort:5];
    [viewer.displayActions selectReadingMode:0];
    [[host actionsForGrid:grid] toggleSpreadAtPosition:item];
    [viewer.readerActions jumpToFraction:0.5];
    [[viewer actionsForOriginalPanel:nil] moveOriginalForward:YES];

    viewer.fitScreenMode = 1; // expected-error {{readonly property}}
    [viewer setSortMode:0 page:0]; // expected-error {{not found}}
    [viewer setSortMode:0 descending:YES page:0]; // expected-error {{not found}}
    [viewer applyReaderSort:0 descending:YES page:0]; // expected-error {{not found}}
    [viewer applySearchFilter:nil toRoute:nil]; // expected-error {{not found}}
    [viewer navigationRoute]; // expected-error {{not found}}
    [viewer changeReaderMode:1]; // expected-error {{not found}}
    [viewer changeDisplayedSort:1]; // expected-error {{not found}}
    [viewer changeDisplayedSort:1 toggleShuffle:YES]; // expected-error {{not found}}
    [viewer goTo:0 array:nil]; // expected-error {{not found}}
    [viewer setNextPageIndex:1]; // expected-error {{not found}}
    [viewer co_performNextPage]; // expected-error {{not found}}
    [viewer addBookmarkWithPage:1]; // expected-error {{not found}}
    [viewer switchBindWithPage:1]; // expected-error {{not found}}
    [viewer changeThumbnailPairingAtPage:1 paired:YES]; // expected-error {{not found}}
    [viewer readThumbnail:item pairedWith:nil]; // expected-error {{not found}}
    [viewer exploreFolder:@"/" selecting:nil]; // expected-error {{not found}}
    [viewer commitBookmarkList:@[]]; // expected-error {{not found}}
    [viewer cycleDisplayedReadMode]; // expected-error {{not found}}
    [viewer recordReadingChanges:@{} context:host.displayContext]; // expected-error {{not found}}
    [viewer openPosition:item restorePage:0]; // expected-error {{not found}}
    [viewer commandForAction:0 grid:nil]; // expected-error {{not found}}
    [viewer bookmarkUndoManager]; // expected-error {{not found}}
    [host.displayContext bookmarkUndoManager]; // expected-error {{not found}}
    [[host actionsForGrid:grid] addBookmarkAtPosition:item]; // expected-error {{not found}}
    [[host actionsForGrid:grid] removeBookmarkAtPosition:item]; // expected-error {{not found}}
    [viewer.displayActions readPosition:item]; // expected-error {{not found}}
    [viewer.readerActions addBookmarkAtPosition:item]; // expected-error {{not found}}
    [[host actionsForGrid:grid] jumpToFraction:0.5]; // expected-error {{not found}}
    [[host actionsForGrid:grid] openReaderPosition:item]; // expected-error {{not found}}
    [[viewer actionsForOriginalPanel:nil] selectSort:5]; // expected-error {{not found}}
    [host readerActions]; // expected-error {{not found}}
    [host readingSequence]; // expected-error {{not found}}
    [host canPairSize:NSZeroSize page:1 withPrevious:NO]; // expected-error {{not found}}
    [host readThumbnail:item pairedWith:nil]; // expected-error {{not found}}
    [host.displayContext storedBookmarks]; // expected-error {{not found}}
    [host.displayContext setStoredBookmarks:@[]]; // expected-error {{not found}}
    [host.displayContext setPairings:@[]]; // expected-error {{not found}}
    [host.displayContext sortBy:0 descending:YES]; // expected-error {{not found}}
    [host.displayContext setReadMode:1]; // expected-error {{not found}}
    [[COBookPresentation alloc] initWithExploration:host.displayContext settings:nil orderedPages:nil atIndex:0]; // expected-error {{not found}}
    [[COBookPresentation alloc] initWithLoader:item.sequence.loader settings:nil defaults:nil folderState:nil]; // expected-error {{not found}}
    [[COImageLoader alloc] initWithImagesInListing:item.sequence.loader recursive:NO]; // expected-error {{not found}}
    [item.sequence.loader sortBy:0 descending:YES]; // expected-error {{not found}}
    [item.sequence.loader replaceOrder:@[]]; // expected-error {{not found}}
    [item.sequence.loader applyInitialSort:0 descending:YES]; // expected-error {{not found}}
    [item.sequence.loader.pathArray removeAllObjects]; // expected-error {{may not respond}}
}
EOF
