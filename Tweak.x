#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import <objc/runtime.h>
#import <string.h>
#import <math.h>

static BOOL turboFPS = NO;
static BOOL blockAds = NO;
static BOOL freezeValues = NO;
static NSInteger modeScan = 0; // 0 = Int32, 1 = Float, 2 = Texte
static NSUInteger longueurTexteInitial = 0;
static int32_t valeurFreezeInt = 0;
static float valeurFreezeFloat = 0.0f;

static UIView *menuPanel = nil;
static UISegmentedControl *segmentType = nil;
static UITextField *champValeur = nil;
static UILabel *labelStatut = nil;
static NSMutableArray<NSNumber *> *adressesTrouvees = nil;
static UIImage *imagePersonnalisee = nil;

// ==========================================
// 1. HOOKS : 120 FPS + ANTI-PUBS
// ==========================================
static void (*orig_setPreferredFramesPerSecond)(id, SEL, NSInteger);
static void custom_setPreferredFramesPerSecond(id self, SEL _cmd, NSInteger fps) {
    if (orig_setPreferredFramesPerSecond) {
        orig_setPreferredFramesPerSecond(self, _cmd, turboFPS ? 120 : fps);
    }
}

static void (*orig_presentViewController)(id, SEL, UIViewController *, BOOL, void (^)(void));
static void custom_presentViewController(id self, SEL _cmd, UIViewController *vc, BOOL flag, void (^completion)(void)) {
    if (blockAds && vc) {
        NSString *clsName = NSStringFromClass([vc class]);
        if ([clsName containsString:@"GAD"] || [clsName containsString:@"AdMob"] ||
            [clsName containsString:@"UnityAds"] || [clsName containsString:@"UADS"] ||
            [clsName containsString:@"ALInterstitial"] || [clsName containsString:@"ISAd"]) {
            if (completion) completion();
            return;
        }
    }
    if (orig_presentViewController) {
        orig_presentViewController(self, _cmd, vc, flag, completion);
    }
}
// ==========================================
// 2. SCANNER MÉMOIRE UNIVERSEL (INT / FLOAT / TEXTE)
// ==========================================
static void scannerMemoire(NSString *saisie, BOOL affiner) {
    mach_port_t task = mach_task_self();

    if (modeScan == 0) { // INT32
        int32_t cible = [saisie intValue];
        if (!affiner || !adressesTrouvees) {
            adressesTrouvees = [NSMutableArray array];
            vm_address_t addr = 0;
            vm_size_t size = 0;
            while (true) {
                vm_region_basic_info_data_64_t info;
                mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
                mach_port_t obj;
                if (vm_region_64(task, &addr, &size, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &obj) != KERN_SUCCESS) break;
                if ((info.protection & VM_PROT_READ) && (info.protection & VM_PROT_WRITE) && size > 0 && size <= 64*1024*1024) {
                    uint8_t *buf = (uint8_t *)malloc(size);
                    if (buf) {
                        vm_size_t read = 0;
                        if (vm_read_overwrite(task, addr, size, (vm_address_t)buf, &read) == KERN_SUCCESS) {
                            for (vm_size_t i = 0; i + 4 <= read; i += 4) {
                                if (*(int32_t *)(buf + i) == cible) {
                                    [adressesTrouvees addObject:@(addr + i)];
                                    if (adressesTrouvees.count >= 50000) break;
                                }
                            }
                        }
                        free(buf);
                    }
                }
                addr += size;
                if (adressesTrouvees.count >= 50000) break;
            }
        } else {
            NSMutableArray *res = [NSMutableArray array];
            for (NSNumber *n in adressesTrouvees) {
                int32_t val = 0;
                vm_size_t read = 0;
                if (vm_read_overwrite(task, [n unsignedLongLongValue], 4, (vm_address_t)&val, &read) == KERN_SUCCESS && val == cible) {
                    [res addObject:n];
                }
            }
            adressesTrouvees = res;
        }
    }
    else if (modeScan == 1) { // FLOAT
        float cible = [saisie floatValue];
        if (!affiner || !adressesTrouvees) {
            adressesTrouvees = [NSMutableArray array];
            vm_address_t addr = 0;
            vm_size_t size = 0;
            while (true) {
                vm_region_basic_info_data_64_t info;
                mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
                mach_port_t obj;
                if (vm_region_64(task, &addr, &size, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &obj) != KERN_SUCCESS) break;
                if ((info.protection & VM_PROT_READ) && (info.protection & VM_PROT_WRITE) && size > 0 && size <= 64*1024*1024) {
                    uint8_t *buf = (uint8_t *)malloc(size);
                    if (buf) {
                        vm_size_t read = 0;
                        if (vm_read_overwrite(task, addr, size, (vm_address_t)buf, &read) == KERN_SUCCESS) {
                            for (vm_size_t i = 0; i + 4 <= read; i += 4) {
                                float val = *(float *)(buf + i);
                                if (fabsf(val - cible) < 0.01f) {
                                    [adressesTrouvees addObject:@(addr + i)];
                                    if (adressesTrouvees.count >= 50000) break;
                                }
                            }
                        }
                        free(buf);
                    }
                }
                addr += size;
                if (adressesTrouvees.count >= 50000) break;
            }
        } else {
            NSMutableArray *res = [NSMutableArray array];
            for (NSNumber *n in adressesTrouvees) {
                float val = 0;
                vm_size_t read = 0;
                if (vm_read_overwrite(task, [n unsignedLongLongValue], 4, (vm_address_t)&val, &read) == KERN_SUCCESS && fabsf(val - cible) < 0.01f) {
                    [res addObject:n];
                }
            }
            adressesTrouvees = res;
        }
    }
    else { // TEXTE UTF-8
        const char *cStr = [saisie UTF8String];
        if (!cStr) return;
        size_t len = strlen(cStr);
        if (len == 0) return;

        if (!affiner || !adressesTrouvees) {
            adressesTrouvees = [NSMutableArray array];
            longueurTexteInitial = len;
            vm_address_t addr = 0;
            vm_size_t size = 0;
            while (true) {
                vm_region_basic_info_data_64_t info;
                mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
                mach_port_t obj;
                if (vm_region_64(task, &addr, &size, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &obj) != KERN_SUCCESS) break;
                if ((info.protection & VM_PROT_READ) && (info.protection & VM_PROT_WRITE) && size >= len && size <= 64*1024*1024) {
                    uint8_t *buf = (uint8_t *)malloc(size);
                    if (buf) {
                        vm_size_t read = 0;
                        if (vm_read_overwrite(task, addr, size, (vm_address_t)buf, &read) == KERN_SUCCESS) {
                            for (vm_size_t i = 0; i + len <= read; i++) {
                                if (buf[i] == (uint8_t)cStr[0] && memcmp(buf + i, cStr, len) == 0) {
                                    [adressesTrouvees addObject:@(addr + i)];
                                    if (adressesTrouvees.count >= 20000) break;
                                }
                            }
                        }
                        free(buf);
                    }
                }
                addr += size;
                if (adressesTrouvees.count >= 20000) break;
            }
        } else {
            NSMutableArray *res = [NSMutableArray array];
            uint8_t *chk = (uint8_t *)malloc(len);
            if (!chk) return;
            for (NSNumber *n in adressesTrouvees) {
                vm_size_t read = 0;
                if (vm_read_overwrite(task, [n unsignedLongLongValue], len, (vm_address_t)chk, &read) == KERN_SUCCESS && read == len && memcmp(chk, cStr, len) == 0) {
                    [res addObject:n];
                }
            }
            free(chk);
            adressesTrouvees = res;
        }
    }
}

static void ecrireValeursMemoire(void) {
    if (!adressesTrouvees || adressesTrouvees.count == 0) return;
    mach_port_t task = mach_task_self();
    for (NSNumber *n in adressesTrouvees) {
        vm_address_t addr = [n unsignedLongLongValue];
        if (modeScan == 0) {
            vm_write(task, addr, (vm_offset_t)&valeurFreezeInt, sizeof(int32_t));
        } else if (modeScan == 1) {
            vm_write(task, addr, (vm_offset_t)&valeurFreezeFloat, sizeof(float));
        }
    }
}

// ==========================================
// 3. REMPLACEMENT D'IMAGES À L'ÉCRAN
// ==========================================
static void remplacerImagesDansVue(UIView *vue, UIImage *nouvelleImg) {
    for (UIView *sub in vue.subviews) {
        if ([sub isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)sub;
            if (iv.image && iv.bounds.size.width > 20 && iv.bounds.size.height > 20) {
                iv.image = nouvelleImg;
            }
        }
        remplacerImagesDansVue(sub, nouvelleImg);
    }
}
// ==========================================
// 4. CONTRÔLEUR DU SUPER MENU (INTERFACE)
// ==========================================
@interface SuperModController : NSObject <UINavigationControllerDelegate, UIImagePickerControllerDelegate>
+ (instancetype)shared;
- (void)setupUI;
@end

@implementation SuperModController

+ (instancetype)shared {
    static SuperModController *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[SuperModController alloc] init]; });
    return inst;
}

- (UIWindow *)getKeyWindow {
    for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive) {
            for (UIWindow *w in scene.windows) {
                if (w.isKeyWindow) return w;
            }
        }
    }
    return nil;
}

- (void)setupUI {
    UIWindow *win = [self getKeyWindow];
    if (!win) return;

    [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer * _Nonnull timer) {
        if (freezeValues && (modeScan == 0 || modeScan == 1)) {
            ecrireValeursMemoire();
        }
    }];

    UIButton *floatBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    floatBtn.frame = CGRectMake(20, 75, 92, 34);
    floatBtn.backgroundColor = [UIColor colorWithRed:0.05 green:0.45 blue:0.95 alpha:0.92];
    floatBtn.layer.cornerRadius = 17;
    floatBtn.layer.borderWidth = 1.5;
    floatBtn.layer.borderColor = [UIColor whiteColor].CGColor;
    [floatBtn setTitle:@"MOD MENU" forState:UIControlStateNormal];
    floatBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [floatBtn addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *panBtn = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragView:)];
    [floatBtn addGestureRecognizer:panBtn];
    [win addSubview:floatBtn];

    menuPanel = [[UIView alloc] initWithFrame:CGRectMake(25, 115, 290, 325)];
    menuPanel.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.95];
    menuPanel.layer.cornerRadius = 14;
    menuPanel.layer.borderWidth = 1.5;
    menuPanel.layer.borderColor = [UIColor colorWithRed:0.05 green:0.45 blue:0.95 alpha:1.0].CGColor;
    menuPanel.hidden = YES;

    UIPanGestureRecognizer *panMenu = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragView:)];
    [menuPanel addGestureRecognizer:panMenu];

    UILabel *titre = [[UILabel alloc] initWithFrame:CGRectMake(0, 6, 290, 22)];
    titre.text = @"SUPER MOD MENU v2.0";
    titre.textColor = [UIColor whiteColor];
    titre.textAlignment = NSTextAlignmentCenter;
    titre.font = [UIFont boldSystemFontOfSize:13];
    [menuPanel addSubview:titre];

    UILabel *lblOpts = [[UILabel alloc] initWithFrame:CGRectMake(12, 32, 266, 18)];
    lblOpts.text = @"120 FPS              Anti-Pub             Gel (Infini)";
    lblOpts.textColor = [UIColor lightGrayColor];
    lblOpts.font = [UIFont boldSystemFontOfSize:10];
    [menuPanel addSubview:lblOpts];

    UISwitch *swFps = [[UISwitch alloc] initWithFrame:CGRectMake(12, 50, 50, 28)];
    swFps.transform = CGAffineTransformMakeScale(0.75, 0.75);
    [swFps addTarget:self action:@selector(toggleFPS:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:swFps];

    UISwitch *swAds = [[UISwitch alloc] initWithFrame:CGRectMake(112, 50, 50, 28)];
    swAds.transform = CGAffineTransformMakeScale(0.75, 0.75);
    [swAds addTarget:self action:@selector(toggleAds:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:swAds];

    UISwitch *swFreeze = [[UISwitch alloc] initWithFrame:CGRectMake(212, 50, 50, 28)];
    swFreeze.transform = CGAffineTransformMakeScale(0.75, 0.75);
    [swFreeze addTarget:self action:@selector(toggleFreeze:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:swFreeze];

    segmentType = [[UISegmentedControl alloc] initWithItems:@[@"Nombre (Int)", @"Décimal (Float)", @"Texte (Nom)"]];
    segmentType.frame = CGRectMake(12, 86, 266, 26);
    segmentType.selectedSegmentIndex = 0;
    segmentType.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    [segmentType setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor], NSFontAttributeName: [UIFont boldSystemFontOfSize:10]} forState:UIControlStateNormal];
    [segmentType setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor blackColor], NSFontAttributeName: [UIFont boldSystemFontOfSize:10]} forState:UIControlStateSelected];
    [segmentType addTarget:self action:@selector(changeMode:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:segmentType];

    champValeur = [[UITextField alloc] initWithFrame:CGRectMake(12, 118, 266, 32)];
    champValeur.backgroundColor = [UIColor whiteColor];
    champValeur.textColor = [UIColor blackColor];
    champValeur.placeholder = @"Entrez la valeur actuelle...";
    champValeur.keyboardType = UIKeyboardTypeNumberPad;
    champValeur.autocorrectionType = UITextAutocorrectionTypeNo;
    champValeur.autocapitalizationType = UITextAutocapitalizationTypeNone;
    champValeur.borderStyle = UITextBorderStyleRoundedRect;
    champValeur.font = [UIFont systemFontOfSize:13];

    UIToolbar *tb = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 38)];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithTitle:@"Fermer Clavier" style:UIBarButtonItemStyleDone target:champValeur action:@selector(resignFirstResponder)];
    tb.items = @[flex, done];
    champValeur.inputAccessoryView = tb;
    [menuPanel addSubview:champValeur];

    UIButton *btnChercher = [UIButton buttonWithType:UIButtonTypeSystem];
    btnChercher.frame = CGRectMake(12, 156, 128, 32);
    btnChercher.backgroundColor = [UIColor colorWithRed:0.1 green:0.5 blue:0.9 alpha:1.0];
    btnChercher.layer.cornerRadius = 7;
    [btnChercher setTitle:@"1. Chercher" forState:UIControlStateNormal];
    [btnChercher setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnChercher.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [btnChercher addTarget:self action:@selector(actionChercher) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnChercher];

    UIButton *btnAffiner = [UIButton buttonWithType:UIButtonTypeSystem];
    btnAffiner.frame = CGRectMake(150, 156, 128, 32);
    btnAffiner.backgroundColor = [UIColor colorWithRed:0.9 green:0.55 blue:0.1 alpha:1.0];
    btnAffiner.layer.cornerRadius = 7;
    [btnAffiner setTitle:@"2. Affiner" forState:UIControlStateNormal];
    [btnAffiner setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnAffiner.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [btnAffiner addTarget:self action:@selector(actionAffiner) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnAffiner];

    UIButton *btnModifier = [UIButton buttonWithType:UIButtonTypeSystem];
    btnModifier.frame = CGRectMake(12, 194, 266, 34);
    btnModifier.backgroundColor = [UIColor colorWithRed:0.15 green:0.75 blue:0.3 alpha:1.0];
    btnModifier.layer.cornerRadius = 7;
    [btnModifier setTitle:@"3. Modifier les résultats" forState:UIControlStateNormal];
    [btnModifier setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnModifier.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [btnModifier addTarget:self action:@selector(actionModifier) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnModifier];

    UIButton *btnImage = [UIButton buttonWithType:UIButtonTypeSystem];
    btnImage.frame = CGRectMake(12, 234, 180, 30);
    btnImage.backgroundColor = [UIColor colorWithRed:0.55 green:0.25 blue:0.85 alpha:1.0];
    btnImage.layer.cornerRadius = 7;
    [btnImage setTitle:@"Changer Image (Galerie)" forState:UIControlStateNormal];
    [btnImage setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnImage.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnImage addTarget:self action:@selector(choisirImageGalerie) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnImage];

    UIButton *btnReset = [UIButton buttonWithType:UIButtonTypeSystem];
    btnReset.frame = CGRectMake(198, 234, 80, 30);
    btnReset.backgroundColor = [UIColor colorWithRed:0.8 green:0.2 blue:0.2 alpha:1.0];
    btnReset.layer.cornerRadius = 7;
    [btnReset setTitle:@"Reset" forState:UIControlStateNormal];
    [btnReset setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnReset.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnReset addTarget:self action:@selector(actionReset) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnReset];

    labelStatut = [[UILabel alloc] initWithFrame:CGRectMake(12, 270, 266, 45)];
    labelStatut.text = @"Prêt. Choisissez Nombre, Décimal ou Texte.";
    labelStatut.textColor = [UIColor lightGrayColor];
    labelStatut.textAlignment = NSTextAlignmentCenter;
    labelStatut.numberOfLines = 2;
    labelStatut.font = [UIFont systemFontOfSize:10];
    [menuPanel addSubview:labelStatut];

    [win addSubview:menuPanel];
}
- (void)dragView:(UIPanGestureRecognizer *)pan {
    UIView *sv = pan.view.superview;
    CGPoint t = [pan translationInView:sv];
    pan.view.center = CGPointMake(pan.view.center.x + t.x, pan.view.center.y + t.y);
    [pan setTranslation:CGPointZero inView:sv];
}

- (void)toggleMenu {
    [champValeur resignFirstResponder];
    menuPanel.hidden = !menuPanel.hidden;
}

- (void)toggleFPS:(UISwitch *)s { turboFPS = s.isOn; }
- (void)toggleAds:(UISwitch *)s { blockAds = s.isOn; }
- (void)toggleFreeze:(UISwitch *)s { freezeValues = s.isOn; }

- (void)changeMode:(UISegmentedControl *)s {
    [champValeur resignFirstResponder];
    adressesTrouvees = nil;
    champValeur.text = @"";
    modeScan = s.selectedSegmentIndex;
    if (modeScan == 0) {
        champValeur.keyboardType = UIKeyboardTypeNumberPad;
        champValeur.placeholder = @"Ex: 98306 ou 203...";
        labelStatut.text = @"Mode Nombre entier (Int32).";
    } else if (modeScan == 1) {
        champValeur.keyboardType = UIKeyboardTypeDecimalPad;
        champValeur.placeholder = @"Ex: 382.5 ou 1.5...";
        labelStatut.text = @"Mode Décimal (Float).";
    } else {
        champValeur.keyboardType = UIKeyboardTypeDefault;
        champValeur.placeholder = @"Ex: MOON ou Nom joueur...";
        labelStatut.text = @"Mode Texte (respecter majuscules).";
    }
    [champValeur reloadInputViews];
}

- (void)actionReset {
    adressesTrouvees = nil;
    longueurTexteInitial = 0;
    freezeValues = NO;
    champValeur.text = @"";
    labelStatut.text = @"Scan réinitialisé.";
}

- (void)actionChercher {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0) return;
    NSString *s = champValeur.text;
    labelStatut.text = @"Scan mémoire en cours...";
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        scannerMemoire(s, NO);
        dispatch_async(dispatch_get_main_queue(), ^{
            labelStatut.text = [NSString stringWithFormat:@"Trouvé : %lu adresses", (unsigned long)adressesTrouvees.count];
        });
    });
}

- (void)actionAffiner {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0 || adressesTrouvees.count == 0) return;
    NSString *s = champValeur.text;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        scannerMemoire(s, YES);
        dispatch_async(dispatch_get_main_queue(), ^{
            labelStatut.text = [NSString stringWithFormat:@"Restant : %lu adresses", (unsigned long)adressesTrouvees.count];
        });
    });
}

- (void)actionModifier {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0 || adressesTrouvees.count == 0) return;
    if (adressesTrouvees.count > 40) {
        labelStatut.text = @"Trop de résultats (>40) ! Affinez.";
        return;
    }

    if (modeScan == 2) {
        const char *newStr = [champValeur.text UTF8String];
        if (!newStr) return;
        size_t newLen = strlen(newStr);
        if (newLen > longueurTexteInitial) {
            labelStatut.text = [NSString stringWithFormat:@"Max %lu lettres !", (unsigned long)longueurTexteInitial];
            return;
        }
        uint8_t *buf = (uint8_t *)calloc(longueurTexteInitial, 1);
        if (!buf) return;
        memcpy(buf, newStr, newLen);
        mach_port_t task = mach_task_self();
        for (NSNumber *n in adressesTrouvees) {
            vm_write(task, [n unsignedLongLongValue], (vm_offset_t)buf, (mach_msg_type_number_t)longueurTexteInitial);
        }
        free(buf);
        labelStatut.text = [NSString stringWithFormat:@"Texte modifié (%lu) !", (unsigned long)adressesTrouvees.count];
    } else {
        valeurFreezeInt = [champValeur.text intValue];
        valeurFreezeFloat = [champValeur.text floatValue];
        ecrireValeursMemoire();
        labelStatut.text = [NSString stringWithFormat:@"Modifié en %@ !", champValeur.text];
    }
}

- (void)choisirImageGalerie {
    UIWindow *win = [self getKeyWindow];
    if (!win || !win.rootViewController) return;
    menuPanel.hidden = YES;

    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.delegate = self;
    [win.rootViewController presentViewController:picker animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:^{
        menuPanel.hidden = NO;
        if (img) {
            imagePersonnalisee = img;
            UIWindow *win = [self getKeyWindow];
            remplacerImagesDansVue(win, img);
            labelStatut.text = @"Image appliquée à l'interface !";
        }
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:^{
        menuPanel.hidden = NO;
    }];
}

@end

// ==========================================
// 5. POINT D'ENTRÉE PRINCIPAL
// ==========================================
__attribute__((constructor))
static void initSuperModMenu() {
    Class dlClass = objc_getClass("CADisplayLink");
    Method m1 = class_getInstanceMethod(dlClass, sel_registerName("setPreferredFramesPerSecond:"));
    if (m1) {
        orig_setPreferredFramesPerSecond = (void (*)(id, SEL, NSInteger))method_getImplementation(m1);
        method_setImplementation(m1, (IMP)custom_setPreferredFramesPerSecond);
    }

    Class vcClass = objc_getClass("UIViewController");
    Method m2 = class_getInstanceMethod(vcClass, sel_registerName("presentViewController:animated:completion:"));
    if (m2) {
        orig_presentViewController = (void (*)(id, SEL, UIViewController *, BOOL, void (^)(void)))method_getImplementation(m2);
        method_setImplementation(m2, (IMP)custom_presentViewController);
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[SuperModController shared] setupUI];
    });
}
