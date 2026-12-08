#import "Preferences.h"
#import <roothide.h>
#import "RLCBinaryPath.h"
#import "RLCAppListController.h"
#import "RLCAppSettingsController.h"

@implementation RLCPrefsListController

- (instancetype)init {
    self = [super init];

    if (self) {
        HBPreferences *prefs = [[HBPreferences alloc] initWithIdentifier:@"com.jzksnsjswkw.relocate"];
        [prefs registerPreferenceChangeBlock:^() {
            [self reloadSpecifierID:@"enabled" animated:YES];
        }];
    }

    return self;
}

- (id)specifiers {
    if(_specifiers == nil) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Prefs" target:self];
    }
    return _specifiers;
}

// Deep link from a home screen icon's menu.
//
// The argument is not an NSURL. Preferences' PSURLManager parses the URL and hands
// each controller a dictionary of the parts it matched; by the time this runs the
// value is that dictionary. Passing it to NSURLComponents was what crashed the app
// earlier - CF asked it for a selector it did not implement and the exception went
// uncaught.
//
// The scheme decides what arrives:
//
//   App-prefs:root=Relocate&path=x   -> { root = "Relocate#-92" }      path dropped
//   prefs:root=Relocate&path=x       -> { root = Relocate, path = x }  both kept
//
// App-prefs: resolves the root to a specifier index and discards everything after,
// so a deep link has to use prefs:. Both are the same private scheme in practice;
// only prefs: carries a path through.
- (void)handleURL:(NSURL *)url {
    [super handleURL:url];

    if (![url isKindOfClass:[NSDictionary class]]) return;

    NSDictionary *parts = (NSDictionary *)url;
    NSString *path = parts[@"path"];
    if (!path.length) return;

    // "AppSettings/com.tencent.xin" names both the page and the app; a bare bundle
    // id means just the app.
    NSString *bundle = path;
    if ([path rangeOfString:@"/"].location != NSNotFound) {
        bundle = [path componentsSeparatedByString:@"/"].lastObject;
    }
    if (!bundle.length) return;

    // Straight to the app's page, with the pane's front page underneath.
    //
    // This used to push the app list and let it push the app page from
    // -viewDidAppear:. Two pushes during one transition do not survive: UIKit
    // merges them and the navigation titles end up on the wrong controllers — the
    // root page showed the app's name, the app page showed nothing, and the back
    // button of the list beneath read as the app. One push, one transition.
    //
    // Going via the list was never necessary for the link: the page only needs the
    // bundle id, and that is set on the class before it is created.
    UINavigationController *nav = self.navigationController;
    [nav popToRootViewControllerAnimated:NO];

    [RLCAppSettingsController setNextApplicationID:bundle];

    RLCAppSettingsController *page = [[RLCAppSettingsController alloc] init];
    [self pushController:page animate:NO];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];

    CGRect frame = self.table.bounds;
    frame.origin.y = -frame.size.height;
        
    [self.navigationController.navigationController.navigationBar setShadowImage: [UIImage new]];
    self.navigationController.navigationController.navigationBar.translucent = YES;
}

- (void)resetPrefs:(id)sender {
    HBPreferences *prefs = [[HBPreferences alloc] initWithIdentifier:@"com.jzksnsjswkw.relocate"];
    [prefs removeAllObjects];
    
    [self respring:sender];
}

// The links at the bottom of the page.
//
// They used to be HBLinkTableCells, which come from CepheiPrefs and are not
// available here; a PSButtonCell plus an action opens the same URL.
//
// Two rows rather than one, because they answer different questions: where this
// build came from, and where its source is. Pointing a single row at the upstream
// repository left the reader no way to reach the code that actually produced what
// they installed.
//
// The upstream URL's owner is "NepetaDev", not "Nepeta" — the latter is the display
// name, and the wrong one 404s.
- (void)openUpstreamRepo:(id)sender {
    [self rlc_openURL:@"https://github.com/NepetaDev/Relocate"];
}

// This fork's own repository, which is where the iOS 15+ build and the source of
// these settings actually live.
- (void)openGitHub:(id)sender {
    [self rlc_openURL:@"https://github.com/jzksnsjswkw/Relocate-rootless"];
}

- (void)rlc_openURL:(NSString *)string {
    NSURL *url = [NSURL URLWithString:string];
    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(openURL:options:completionHandler:)]) {
        [app openURL:url options:@{} completionHandler:nil];
    } else {
        [app openURL:url];
    }
}

- (void)respring:(id)sender {
    NSTask *t = [[NSTask alloc] init];
    [t setLaunchPath:RLCBinaryPath(@"/usr/bin/killall")];
    [t setArguments:[NSArray arrayWithObjects:@"backboardd", nil]];
    [t launch];
}
@end