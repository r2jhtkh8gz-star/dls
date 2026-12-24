#import <UIKit/UIKit.h>

static UIButton *boutonMenu = nil;

static UIViewController *controleurActuel(void) {
    UIWindow *fenetre = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) { fenetre = w; break; }
            }
        }
        if (fenetre) break;
    }
    UIViewController *vc = fenetre.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

@interface GestionMenu : NSObject
+ (instancetype)partage;
- (void)ouvrirMenu;
- (void)deplacer:(UIPanGestureRecognizer *)geste;
@end

@implementation GestionMenu
+ (instancetype)partage {
    static GestionMenu *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [GestionMenu new]; });
    return instance;
}
- (void)ouvrirMenu {
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:@"Mon Menu"
        message:@"Choisis une option"
        preferredStyle:UIAlertControllerStyleActionSheet];
    [menu addAction:[UIAlertAction actionWithTitle:@"Option 1" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSLog(@"[MonMenu] Option 1");
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Option 2" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSLog(@"[MonMenu] Option 2");
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Fermer" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *vc = controleurActuel();
    menu.popoverPresentationController.sourceView = boutonMenu;
    menu.popoverPresentationController.sourceRect = boutonMenu.bounds;
    [vc presentViewController:menu animated:YES completion:nil];
}
- (void)deplacer:(UIPanGestureRecognizer *)geste {
    CGPoint p = [geste translationInView:boutonMenu.superview];
    boutonMenu.center = CGPointMake(boutonMenu.center.x + p.x, boutonMenu.center.y + p.y);
    [geste setTranslation:CGPointZero inView:boutonMenu.superview];
}
@end

static void installerBouton(void) {
    if (boutonMenu) return;
    UIWindow *fenetre = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                if (w.isKeyWindow) { fenetre = w; break; }
            }
        }
        if (fenetre) break;
    }
    if (!fenetre) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
            dispatch_get_main_queue(), ^{ installerBouton(); });
        return;
    }
    boutonMenu = [UIButton buttonWithType:UIButtonTypeCustom];
    boutonMenu.frame = CGRectMake(20, 120, 56, 56);
    boutonMenu.backgroundColor = [UIColor systemBlueColor];
    boutonMenu.layer.cornerRadius = 28;
    [boutonMenu setTitle:@"MM" forState:UIControlStateNormal];
    [boutonMenu setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    boutonMenu.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    [boutonMenu addTarget:[GestionMenu partage] action:@selector(ouvrirMenu)
        forControlEvents:UIControlEventTouchUpInside];
    [boutonMenu addGestureRecognizer:[[UIPanGestureRecognizer alloc]
        initWithTarget:[GestionMenu partage] action:@selector(deplacer:)]];
    [fenetre addSubview:boutonMenu];
}

__attribute__((constructor))
static void demarrage(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{ installerBouton(); });
}
