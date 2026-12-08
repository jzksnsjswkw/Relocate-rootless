#import "RLCQuickAction.h"
#import <objc/runtime.h>
#import <objc/message.h>

// SpringBoardHome's own classes. Declared here rather than imported: the private
// headers are not part of the SDK, and this file needs four members between them.
@interface SBIcon : NSObject
- (NSString *)applicationBundleID;
@end

@interface SBIconView : UIView
@property (nonatomic, strong) SBIcon *icon;
- (NSArray *)applicationShortcutItems;
+ (void)activateShortcut:(id)item
    withBundleIdentifier:(NSString *)bundleIdentifier
             forIconView:(SBIconView *)iconView;
@end

// SpringBoardServices' shortcut item. The private framework ships the header only
// as a stub, so the members used here are declared.
@interface SBSApplicationShortcutItem : NSObject
@property (nonatomic, copy) NSString *type;
@property (nonatomic, copy) NSString *localizedTitle;
@property (nonatomic, copy) NSString *localizedSubtitle;
@property (nonatomic, copy) NSString *bundleIdentifierToLaunch;
@property (nonatomic, strong) id icon;
@end

// An icon built from raw PNG data.
//
// An item with no icon is not rendered without one: SpringBoard draws a solid dot
// in its place, which is what this entry showed before the icon was set. This is
// the class Choicy uses for the same job.
@interface SBSApplicationShortcutCustomImageIcon : NSObject
- (instancetype)initWithImageData:(NSData *)data
                         dataType:(long long)dataType
                       isTemplate:(BOOL)isTemplate;
@end

// Opened through LSApplicationWorkspace, not -[UIApplication openURL:].
//
// SpringBoard has no scene of its own to hand a URL to, so -openURL: returns
// without doing anything. LSApplicationWorkspace is the service that performs
// launches, and -openSensitiveURL:withOptions: is the variant that accepts the
// private prefs: scheme.
@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (BOOL)openSensitiveURL:(NSURL *)url withOptions:(NSDictionary *)options;
@end

static NSString *const RLCShortcutType = @"com.jzksnsjswkw.relocate.openLocation";

// Whether the entry is shown at all.
//
// Read on every menu build rather than cached: a long press is a rare event, and
// the preference is one dictionary lookup. Caching would mean the switch did not
// take effect until SpringBoard restarted, which is exactly the kind of thing a
// setting should not require.
//
// Defaults to YES: a fresh install shows the entry, and the switch exists to turn
// it off, not to discover it.
static BOOL RLCQuickActionEnabled(void) {
    // CFPreferences, not a file read.
    //
    // Reading the plist directly looked simpler but reads a cache: cfprefsd owns
    // that file and rewrites it on its own schedule, so a switch flipped in
    // Settings can sit in the daemon's memory while the file on disk still says
    // the old thing. CFPreferencesCopyAppValue goes through the daemon and returns
    // what Settings just wrote.
    CFStringRef domain = CFSTR("com.jzksnsjswkw.relocate");
    CFPropertyListRef value = CFPreferencesCopyAppValue(CFSTR("QuickActionEnabled"),
                                                       domain);
    if (!value) return YES;      // never written: the switch defaults to on

    BOOL enabled = YES;
    if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
        enabled = CFBooleanGetValue((CFBooleanRef)value);
    } else if (CFGetTypeID(value) == CFNumberGetTypeID()) {
        enabled = [(__bridge NSNumber *)value boolValue];
    }
    CFRelease(value);
    return enabled;
}

static void RLCOpenLocationPage(NSString *bundleIdentifier) {
    if (!bundleIdentifier.length) return;

    // prefs:, not App-prefs:.
    //
    // Both are the private scheme Preferences registers, but they are parsed
    // differently: App-prefs:root=X&path=Y resolves X to a specifier index and
    // throws Y away, while prefs:root=X&path=Y delivers both. Measured on 16.5 by
    // logging what the pane's -handleURL: actually receives.
    NSString *encoded = [bundleIdentifier stringByAddingPercentEncodingWithAllowedCharacters:
        [NSCharacterSet URLQueryAllowedCharacterSet]];

    NSURL *url = [NSURL URLWithString:
        [NSString stringWithFormat:@"prefs:root=Relocate&path=AppSettings/%@", encoded]];
    if (!url) return;

    // Not on the main thread.
    //
    // -openSensitiveURL:withOptions: launches the target app and returns only once
    // it has handed the URL over, and that hand-off waits for the app's scene to
    // come up. Run from SpringBoard's main thread it pins the UI for the whole
    // launch. From a background queue the home screen keeps drawing.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        id workspace = [NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace];
        if (workspace) {
            SEL sensitive = @selector(openSensitiveURL:withOptions:);
            if ([workspace respondsToSelector:sensitive]) {
                ((BOOL (*)(id, SEL, id, id))objc_msgSend)(workspace, sensitive, url, @{});
            }
        }
    });
}

void RLCInstallQuickActions(void) {
    Class iconViewClass = NSClassFromString(@"SBIconView");
    if (!iconViewClass) return;

    // ---------------------------------------------------------------- items

    SEL itemsSelector = @selector(applicationShortcutItems);
    Method itemsMethod = class_getInstanceMethod(iconViewClass, itemsSelector);
    if (!itemsMethod) return;

    IMP originalItems = method_getImplementation(itemsMethod);

    method_setImplementation(itemsMethod, imp_implementationWithBlock(
        ^NSArray *(SBIconView *iconView) {

        NSArray *items = ((NSArray *(*)(id, SEL))originalItems)(iconView, itemsSelector);

        if (!RLCQuickActionEnabled()) return items;

        NSString *bundleIdentifier = iconView.icon.applicationBundleID;
        if (!bundleIdentifier.length) return items;

        Class itemClass = NSClassFromString(@"SBSApplicationShortcutItem");
        if (!itemClass) return items;

        SBSApplicationShortcutItem *entry = [[itemClass alloc] init];
        entry.type = RLCShortcutType;
        entry.localizedTitle = @"位置";
        entry.bundleIdentifierToLaunch = bundleIdentifier;

        // Without this the row gets a filled dot instead of a glyph: SpringBoard
        // does not fall back to a system symbol for an item that declares no icon.
        Class iconClass = NSClassFromString(@"SBSApplicationShortcutCustomImageIcon");
        UIImage *glyph = [UIImage systemImageNamed:@"mappin.and.ellipse"];
        if (iconClass && glyph) {
            NSData *png = UIImagePNGRepresentation([glyph imageWithRenderingMode:
                                                    UIImageRenderingModeAlwaysTemplate]);
            entry.icon = [[iconClass alloc] initWithImageData:png
                                                      dataType:0
                                                    isTemplate:YES];
        }

        // Appended, which is where an app's own declared shortcuts end up: the
        // system block (Delete, Share, Edit) is built separately from this array, so
        // it stays above regardless of position here.
        return items ? [items arrayByAddingObject:entry] : @[entry];
    }));

    // -------------------------------------------------------------- activate

    // Reading the bundle id at build time and carrying it in the handler is not an
    // option — the item is a data object, not a closure — so the tap arrives here
    // with the item and the icon view, and the bundle id comes from the item.
    SEL activateSelector = @selector(activateShortcut:withBundleIdentifier:forIconView:);
    Method activateMethod = class_getClassMethod(iconViewClass, activateSelector);
    if (!activateMethod) return;

    IMP originalActivate = method_getImplementation(activateMethod);

    method_setImplementation(activateMethod, imp_implementationWithBlock(
        ^(id self_, SBSApplicationShortcutItem *item,
          NSString *bundleIdentifier, SBIconView *iconView) {

        if ([item.type isEqualToString:RLCShortcutType]) {
            RLCOpenLocationPage(bundleIdentifier);
            return;
        }

        ((void (*)(id, SEL, id, id, id))originalActivate)(self_, activateSelector,
            item, bundleIdentifier, iconView);
    }));
}
