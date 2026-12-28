#import "FFMenu.h"
#import "FFGame.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

@interface FFOverlayRootView : UIView
@end

@implementation FFOverlayRootView

/* Returning nil for the empty background lets touches fall through to the game's window. */
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}

@end

@interface FFMenuController : UIViewController
@property (nonatomic, strong) UIButton *fab;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIButton *dumpButton;
@property (nonatomic, strong) UILabel *status;
@property (nonatomic, assign) CGPoint dragOrigin;
@property (nonatomic, assign) BOOL dragged;
@property (nonatomic, assign) NSTimeInterval lastDragEnd;
@end

@implementation FFMenuController

- (void)loadView {
    self.view = [[FFOverlayRootView alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.view.backgroundColor = UIColor.clearColor;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self buildFab];
    [self buildPanel];
    self.panel.hidden = YES;
    [self.view addSubview:self.panel];
    self.panel.center = self.view.center;
}

- (UILabel *)labelWithText:(NSString *)text frame:(CGRect)frame font:(UIFont *)font color:(UIColor *)color {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.text = text;
    label.font = font;
    label.textColor = color;
    label.backgroundColor = UIColor.clearColor;
    return label;
}

- (void)buildFab {
    UIButton *fab = [UIButton buttonWithType:UIButtonTypeCustom];
    fab.frame = CGRectMake(18, 120, 54, 54);
    fab.layer.cornerRadius = 27;
    fab.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.9];
    fab.layer.borderWidth = 1.5;
    fab.layer.borderColor = UIColor.systemGreenColor.CGColor;
    [fab setTitle:@"FF" forState:UIControlStateNormal];
    [fab setTitleColor:UIColor.systemGreenColor forState:UIControlStateNormal];
    fab.titleLabel.font = [UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightBold];
    [fab addTarget:self action:@selector(fabTapped) forControlEvents:UIControlEventTouchUpInside];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(fabPanned:)];
    pan.cancelsTouchesInView = NO;
    [fab addGestureRecognizer:pan];
    self.fab = fab;
    [self.view addSubview:fab];
}

- (void)fabPanned:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.dragOrigin = v.center;
        self.dragged = NO;
    }
    CGPoint t = [pan translationInView:self.view];
    if (fabs(t.x) > 4.0 || fabs(t.y) > 4.0) {
        self.dragged = YES;
    }
    v.center = CGPointMake(self.dragOrigin.x + t.x, self.dragOrigin.y + t.y);
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (self.dragged) {
            self.lastDragEnd = CACurrentMediaTime();
        }
        CGRect b = self.view.bounds;
        CGFloat hw = v.bounds.size.width / 2.0;
        CGFloat hh = v.bounds.size.height / 2.0;
        CGFloat top = self.view.safeAreaInsets.top + hh + 8.0;
        CGFloat bottom = b.size.height - hh - 8.0 - self.view.safeAreaInsets.bottom;
        CGPoint c = v.center;
        c.x = MAX(hw + 8.0, MIN(b.size.width - hw - 8.0, c.x));
        c.y = MAX(top, MIN(MAX(top, bottom), c.y));
        v.center = c;
    }
}

- (void)fabTapped {
    /* A drag ends with the same touch-up; don't toggle the panel right after moving the button. */
    if (CACurrentMediaTime() - self.lastDragEnd < 0.2) {
        return;
    }
    self.panel.hidden = !self.panel.hidden;
    if (!self.panel.hidden) {
        self.panel.center = self.view.center;
    }
}

- (UIView *)rowWithTitle:(NSString *)title y:(CGFloat)y action:(SEL)action on:(BOOL)on {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, y, 292, 48)];
    UILabel *label = [self labelWithText:title
                                   frame:CGRectMake(18, 0, 190, 48)
                                    font:[UIFont systemFontOfSize:16 weight:UIFontWeightMedium]
                                   color:UIColor.whiteColor];
    [row addSubview:label];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
    [sw sizeToFit];
    sw.center = CGPointMake(292.0 - 18.0 - sw.bounds.size.width / 2.0, 24);
    sw.on = on;
    sw.onTintColor = UIColor.systemGreenColor;
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];
    return row;
}

- (void)buildPanel {
    UIView *p = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 292, 272)];
    p.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.95];
    p.layer.cornerRadius = 16;
    p.layer.borderWidth = 1;
    p.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;

    UILabel *title = [self labelWithText:@"FF KIT"
                                   frame:CGRectMake(18, 12, 140, 24)
                                    font:[UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightBold]
                                   color:UIColor.systemGreenColor];
    [p addSubview:title];

    UILabel *tag = [self labelWithText:@"ios / arm64"
                                 frame:CGRectMake(146, 14, 128, 20)
                                  font:[UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular]
                                 color:[UIColor colorWithWhite:1 alpha:0.45]];
    tag.textAlignment = NSTextAlignmentRight;
    [p addSubview:tag];

    [p addSubview:[self rowWithTitle:@"Location" y:50 action:@selector(locationChanged:) on:NO]];
    [p addSubview:[self rowWithTitle:@"Instant Headshot" y:98 action:@selector(headshotChanged:) on:NO]];

    UIButton *dump = [UIButton buttonWithType:UIButtonTypeSystem];
    dump.frame = CGRectMake(18, 158, 256, 42);
    dump.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    dump.layer.cornerRadius = 10;
    [dump setTitle:@"Dump il2cpp classes" forState:UIControlStateNormal];
    [dump setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    dump.titleLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightSemibold];
    [dump addTarget:self action:@selector(dumpTapped:) forControlEvents:UIControlEventTouchUpInside];
    self.dumpButton = dump;
    [p addSubview:dump];

    UILabel *status = [self labelWithText:@"Toggles are wired to FFGame flags."
                                    frame:CGRectMake(18, 210, 256, 48)
                                     font:[UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular]
                                    color:[UIColor colorWithWhite:1 alpha:0.55]];
    status.numberOfLines = 0;
    self.status = status;
    [p addSubview:status];

    self.panel = p;
}

- (void)locationChanged:(UISwitch *)sw {
    FFGameSetLocationEnabled(sw.isOn);
}

- (void)headshotChanged:(UISwitch *)sw {
    FFGameSetHeadshotEnabled(sw.isOn);
    self.status.text = sw.isOn ? @"Headshot flag on. Wire the effect in FFGame.mm." : @"Headshot flag off.";
}

- (void)dumpTapped:(UIButton *)sender {
    sender.enabled = NO;
    self.status.text = @"Dumping il2cpp classes...";
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *path = [dir stringByAppendingPathComponent:@"ff_il2cpp_dump.txt"];
    __weak typeof(self) weakSelf = self;
    FFGameDumpIl2Cpp(path, ^(BOOL ok, NSString *summary) {
        dispatch_async(dispatch_get_main_queue(), ^{
            FFMenuController *strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            strongSelf.dumpButton.enabled = YES;
            strongSelf.status.text = summary;
            if (ok) {
                [strongSelf shareFileAtPath:path];
            }
        });
    });
}

- (void)shareFileAtPath:(NSString *)path {
    NSURL *url = [NSURL fileURLWithPath:path];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url]
                                                                      applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.dumpButton;
    share.popoverPresentationController.sourceRect = self.dumpButton.bounds;
    [self presentViewController:share animated:YES completion:nil];
}

@end

static UIWindow *gOverlayWindow;

/* The scene is not connected yet when the dylib constructor runs, so retry briefly. */
static void scheduleOverlayInstall(int attempt) {
    if (gOverlayWindow || attempt > 120) {
        return;
    }
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if ([candidate isKindOfClass:UIWindowScene.class] &&
            candidate.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)candidate;
            break;
        }
    }
    if (!scene) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            scheduleOverlayInstall(attempt + 1);
        });
        return;
    }

    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.frame = scene.coordinateSpace.bounds;
    window.windowLevel = UIWindowLevelAlert + 100.0;
    window.backgroundColor = UIColor.clearColor;
    window.rootViewController = [FFMenuController new];
    /* Not makeKeyAndVisible: the game keeps keyboard focus, the overlay still gets touches. */
    window.hidden = NO;
    gOverlayWindow = window;
}

void FFHackInstall(void) {
    NSLog(@"[FFHack] dylib loaded");
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(__unused NSNotification *note) {
        scheduleOverlayInstall(0);
    }];
    scheduleOverlayInstall(0);
}

__attribute__((constructor))
static void FFHackDylibInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        FFHackInstall();
    });
}
