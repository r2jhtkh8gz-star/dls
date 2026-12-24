#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>

#define MAX_RES 1000000
#define BLOC (1024 * 1024)

static BOOL turboFPS = NO;
static BOOL occupe = NO;
static UIView *menuPanel = nil;
static UITextField *champValeur = nil;
static UILabel *labelStatut = nil;
static NSMutableData *res = nil;

@interface UIWindow (Menu)
- (void)ouvrirFermerMenu;
- (void)deplacerBouton:(UIPanGestureRecognizer *)pan;
- (void)basculerFPS:(UISwitch *)sender;
- (void)actionChercher;
- (void)actionAffiner;
- (void)actionModifier;
- (void)lancerRecherche:(BOOL)affiner;
@end

static NSUInteger nbRes(void) { return res.length / sizeof(vm_address_t); }

static NSMapTable *liens(void) {
    static NSMapTable *t;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [NSMapTable weakToStrongObjectsMapTable]; });
    return t;
}

%hook CADisplayLink
+ (CADisplayLink *)displayLinkWithTarget:(id)target selector:(SEL)sel {
    CADisplayLink *link = %orig;
    [liens() setObject:@0 forKey:link];
    if (turboFPS) link.preferredFramesPerSecond = 0;
    return link;
}
- (void)setPreferredFramesPerSecond:(NSInteger)fps {
    [liens() setObject:@(fps) forKey:self];
    %orig(turboFPS ? 120 : fps);
}
%end

static void rechercherValeur(int32_t cible, BOOL affiner) {
    mach_port_t task = mach_task_self();
    NSMutableData *nouveau = [NSMutableData data];

    if (affiner) {
        const vm_address_t *a = (const vm_address_t *)res.bytes;
        for (NSUInteger i = 0; i < nbRes(); i++) {
            int32_t v = 0; vm_size_t lu = 0;
            if (vm_read_overwrite(task, a[i], sizeof(v), (vm_address_t)&v, &lu) == KERN_SUCCESS && v == cible)
                [nouveau appendBytes:&a[i] length:sizeof(a[i])];
        }
    } else {
        uint8_t *buf = (uint8_t *)malloc(BLOC);
        if (!buf) return;
        vm_address_t addr = 0; vm_size_t size = 0;
        while (nouveau.length / sizeof(vm_address_t) < MAX_RES) {
            vm_region_basic_info_data_64_t info;
            mach_msg_type_number_t n = VM_REGION_BASIC_INFO_COUNT_64;
            mach_port_t obj;
            if (vm_region_64(task, &addr, &size, VM_REGION_BASIC_INFO_64,
                             (vm_region_info_t)&info, &n, &obj) != KERN_SUCCESS) break;
            if ((info.protection & VM_PROT_READ) && (info.protection & VM_PROT_WRITE)) {
                for (vm_size_t off = 0; off < size; off += BLOC) {
                    vm_size_t lu = 0, len = MIN((vm_size_t)BLOC, size - off);
                    if (vm_read_overwrite(task, addr + off, len, (vm_address_t)buf, &lu) != KERN_SUCCESS) continue;
                    for (vm_size_t i = 0; i + 4 <= lu; i += 4) {
                        vm_address_t x = addr + off + i;
                        if (x >= (vm_address_t)buf && x < (vm_address_t)buf + BLOC) continue;
                        if (*(int32_t *)(buf + i) == cible && nouveau.length / sizeof(x) < MAX_RES)
                            [nouveau appendBytes:&x length:sizeof(x)];
                    }
                }
            }
            addr += size;
        }
        free(buf);
    }
    res = nouveau;
}

static void modifierValeurs(int32_t v) {
    const vm_address_t *a = (const vm_address_t *)res.bytes;
    for (NSUInteger i = 0; i < nbRes(); i++)
        vm_write(mach_task_self(), a[i], (vm_offset_t)&v, sizeof(v));
}

static UIButton *creerBouton(NSString *titre, CGRect cadre, UIColor *fond, id cible, SEL action) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = cadre;
    b.backgroundColor = fond;
    b.layer.cornerRadius = 8;
    [b setTitle:titre forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [b addTarget:cible action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

%hook UIWindow
- (void)makeKeyAndVisible {
    %orig;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIButton *flottant = creerBouton(@"MENU", CGRectMake(25, 60, 75, 36), [UIColor systemBlueColor], self, @selector(ouvrirFermerMenu));
            [flottant addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(deplacerBouton:)]];

            menuPanel = [[UIView alloc] initWithFrame:CGRectMake(30, 105, 270, 245)];
            menuPanel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.95];
            menuPanel.layer.cornerRadius = 14;
            menuPanel.hidden = YES;

            UILabel *lblFps = [[UILabel alloc] initWithFrame:CGRectMake(15, 25, 175, 28)];
            lblFps.text = @"Mode 120 FPS";
            lblFps.textColor = [UIColor whiteColor];
            [menuPanel addSubview:lblFps];

            UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectMake(200, 23, 50, 28)];
            [sw addTarget:self action:@selector(basculerFPS:) forControlEvents:UIControlEventValueChanged];
            [menuPanel addSubview:sw];

            champValeur = [[UITextField alloc] initWithFrame:CGRectMake(15, 70, 240, 34)];
            champValeur.backgroundColor = [UIColor whiteColor];
            champValeur.textColor = [UIColor blackColor];
            champValeur.placeholder = @"Valeur actuelle";
            champValeur.keyboardType = UIKeyboardTypeNumberPad;
            champValeur.borderStyle = UITextBorderStyleRoundedRect;
            [menuPanel addSubview:champValeur];

            [menuPanel addSubview:creerBouton(@"1. Chercher", CGRectMake(15, 115, 115, 34), [UIColor systemBlueColor], self, @selector(actionChercher))];
            [menuPanel addSubview:creerBouton(@"2. Affiner", CGRectMake(140, 115, 115, 34), [UIColor systemOrangeColor], self, @selector(actionAffiner))];
            [menuPanel addSubview:creerBouton(@"3. Modifier", CGRectMake(15, 160, 240, 36), [UIColor systemGreenColor], self, @selector(actionModifier))];

            labelStatut = [[UILabel alloc] initWithFrame:CGRectMake(15, 206, 240, 25)];
            labelStatut.text = @"Prêt";
            labelStatut.textColor = [UIColor lightGrayColor];
            labelStatut.textAlignment = NSTextAlignmentCenter;
            labelStatut.font = [UIFont systemFontOfSize:12];
            [menuPanel addSubview:labelStatut];

            [self addSubview:menuPanel];
            [self addSubview:flottant];
        });
    });
}

%new
- (void)deplacerBouton:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self];
    CGFloat x = MAX(40, MIN(self.bounds.size.width - 40, pan.view.center.x + t.x));
    CGFloat y = MAX(40, MIN(self.bounds.size.height - 40, pan.view.center.y + t.y));
    pan.view.center = CGPointMake(x, y);
    [pan setTranslation:CGPointZero inView:self];
}

%new
- (void)ouvrirFermerMenu {
    [champValeur resignFirstResponder];
    menuPanel.hidden = !menuPanel.hidden;
}

%new
- (void)basculerFPS:(UISwitch *)sender {
    turboFPS = sender.isOn;
    for (CADisplayLink *link in [[liens() keyEnumerator] allObjects]) {
        link.preferredFramesPerSecond = [[liens() objectForKey:link] integerValue];
    }
}

%new
- (void)lancerRecherche:(BOOL)affiner {
    [champValeur resignFirstResponder];
    if (occupe || champValeur.text.length == 0 || (affiner && nbRes() == 0)) return;
    int32_t val = [champValeur.text intValue];
    occupe = YES;
    labelStatut.text = @"Recherche en cours...";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        rechercherValeur(val, affiner);
        dispatch_async(dispatch_get_main_queue(), ^{
            occupe = NO;
            labelStatut.text = [NSString stringWithFormat:@"Trouvé : %lu adresses", (unsigned long)nbRes()];
        });
    });
}

%new
- (void)actionChercher { [self lancerRecherche:NO]; }

%new
- (void)actionAffiner { [self lancerRecherche:YES]; }

%new
- (void)actionModifier {
    [champValeur resignFirstResponder];
    if (occupe || champValeur.text.length == 0) return;
    if (nbRes() == 0 || nbRes() > 10) {
        labelStatut.text = @"Affinez jusqu'à 10 résultats max";
        return;
    }
    modifierValeurs([champValeur.text intValue]);
    labelStatut.text = @"Valeurs modifiées";
}
%end
