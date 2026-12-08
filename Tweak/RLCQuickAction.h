#import <UIKit/UIKit.h>

// Adds a "Location" entry to an app icon's home-screen menu.
//
// The entry is added as an application shortcut item, not as a UIMenu child: that
// is the interface SpringBoard's own icon machinery reads, and its items are placed
// where Apple puts an app's declared shortcuts rather than wherever an array index
// happens to fall. Going through UIContextMenuConfiguration's child list instead put
// the row above Delete or below the last tweak's, because that menu renders its
// children in reverse and every tweak fights over the same array.
//
// Choicy, which does the same thing, hooks -[SBIconView applicationShortcutItems]
// and appends an SBSApplicationShortcutItem; those still work on iOS 16.5. The
// alternative name for this interface, SBUIAppIconForceTouchControllerDataProvider,
// is the pre-iOS 14 class and no longer exists.
// C linkage: Tweak.xm is Objective-C++ and this file is Objective-C, so without
// the marker the two names would be mangled differently and the linker would
// report the declaration as missing.
#ifdef __cplusplus
extern "C"
#endif
void RLCInstallQuickActions(void);
