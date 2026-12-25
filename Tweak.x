#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import <objc/runtime.h>
#import <string.h>

static BOOL turboFPS = NO;
static BOOL modeTexte = NO;
static NSUInteger longueurTexteInitial = 0;

static UIView *menuPanel = nil;
static UISegmentedControl *segmentType = nil;
static UITextField *champValeur = nil;
static UILabel *labelStatut = nil;
static NSMutableArray<NSNumber *> *adressesTrouvees = nil;

// ==========================================
// 1. HOOK RUNTIME PUR POUR LES 120 FPS
// ==========================================
static void (*orig_setPreferredFramesPerSecond)(id, SEL, NSInteger);

static void custom_setPreferredFramesPerSecond(id self, SEL _cmd, NSInteger fps) {
    if (turboFPS) {
        orig_setPreferredFramesPerSecond(self, _cmd, 120);
    } else {
        orig_setPreferredFramesPerSecond(self, _cmd, fps);
    }
}

// ==========================================
// 2. SCANNER MÉMOIRE : NOMBRES (INT32)
// ==========================================
static void rechercherNombre(int32_t cible, BOOL affiner) {
    mach_port_t task = mach_task_self();
    if (!affiner || adressesTrouvees == nil) {
        adressesTrouvees = [NSMutableArray array];
        vm_address_t addr = 0;
        vm_size_t size = 0;

        while (true) {
            vm_region_basic_info_data_64_t info;
            mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
            mach_port_t object_name;
            kern_return_t kr = vm_region_64(task, &addr, &size, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &object_name);
            if (kr != KERN_SUCCESS) break;

            if ((info.protection & VM_PROT_READ) && (info.protection & VM_PROT_WRITE) && size > 0 && size <= (64 * 1024 * 1024)) {
                uint8_t *buffer = (uint8_t *)malloc(size);
                if (buffer) {
                    vm_size_t bytesRead = 0;
                    if (vm_read_overwrite(task, addr, size, (vm_address_t)buffer, &bytesRead) == KERN_SUCCESS) {
                        for (vm_size_t i = 0; i + sizeof(int32_t) <= bytesRead; i += 4) {
                            int32_t val = *(int32_t *)(buffer + i);
                            if (val == cible) {
                                [adressesTrouvees addObject:@(addr + i)];
                                if (adressesTrouvees.count >= 50000) break;
                            }
                        }
                    }
                    free(buffer);
                }
            }
            addr += size;
            if (adressesTrouvees.count >= 50000) break;
        }
    } else {
        NSMutableArray<NSNumber *> *nouvellesAdresses = [NSMutableArray array];
        for (NSNumber *numAddr in adressesTrouvees) {
            vm_address_t addr = (vm_address_t)[numAddr unsignedLongLongValue];
            int32_t val = 0;
            vm_size_t bytesRead = 0;
            if (vm_read_overwrite(task, addr, sizeof(int32_t), (vm_address_t)&val, &bytesRead) == KERN_SUCCESS) {
                if (val == cible) {
                    [nouvellesAdresses addObject:numAddr];
                }
            }
        }
        adressesTrouvees = nouvellesAdresses;
    }
}

static void modifierNombres(int32_t nouvelleValeur) {
    mach_port_t task = mach_task_self();
    for (NSNumber *numAddr in adressesTrouvees) {
        vm_address_t addr = (vm_address_t)[numAddr unsignedLongLongValue];
        vm_write(task, addr, (vm_offset_t)&nouvelleValeur, sizeof(int32_t));
    }
}

// ==========================================
// 3. SCANNER MÉMOIRE : TEXTE (UTF-8)
// ==========================================
static void rechercherTexte(NSString *texteCible, BOOL affiner) {
    const char *cStr = [texteCible UTF8String];
    if (!cStr) return;
    size_t len = strlen(cStr);
    if (len == 0) return;

    mach_port_t task = mach_task_self();

    if (!affiner || adressesTrouvees == nil) {
        adressesTrouvees = [NSMutableArray array];
        longueurTexteInitial = len;
        vm_address_t addr = 0;
        vm_size_t size = 0;

        while (true) {
            vm_region_basic_info_data_64_t info;
            mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
            mach_port_t object_name;
            kern_return_t kr = vm_region_64(task, &addr, &size, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &count, &object_name);
            if (kr != KERN_SUCCESS) break;

            if ((info.protection & VM_PROT_READ) && (info.protection & VM_PROT_WRITE) && size >= len && size <= (64 * 1024 * 1024)) {
                uint8_t *buffer = (uint8_t *)malloc(size);
                if (buffer) {
                    vm_size_t bytesRead = 0;
                    if (vm_read_overwrite(task, addr, size, (vm_address_t)buffer, &bytesRead) == KERN_SUCCESS) {
                        for (vm_size_t i = 0; i + len <= bytesRead; i++) {
                            if (buffer[i] == (uint8_t)cStr[0] && memcmp(buffer + i, cStr, len) == 0) {
                                [adressesTrouvees addObject:@(addr + i)];
                                if (adressesTrouvees.count >= 20000) break;
                            }
                        }
                    }
                    free(buffer);
                }
            }
            addr += size;
            if (adressesTrouvees.count >= 20000) break;
        }
    } else {
        NSMutableArray<NSNumber *> *nouvellesAdresses = [NSMutableArray array];
        uint8_t *checkBuf = (uint8_t *)malloc(len);
        if (!checkBuf) return;

        for (NSNumber *numAddr in adressesTrouvees) {
            vm_address_t addr = (vm_address_t)[numAddr unsignedLongLongValue];
            vm_size_t bytesRead = 0;
            if (vm_read_overwrite(task, addr, len, (vm_address_t)checkBuf, &bytesRead) == KERN_SUCCESS && bytesRead == len) {
                if (memcmp(checkBuf, cStr, len) == 0) {
                    [nouvellesAdresses addObject:numAddr];
                }
            }
        }
        free(checkBuf);
        adressesTrouvees = nouvellesAdresses;
    }
}

static BOOL modifierTextes(NSString *nouveauTexte, NSString **erreurMsg) {
    const char *newStr = [nouveauTexte UTF8String];
    if (!newStr) return NO;
    size_t newLen = strlen(newStr);

    if (newLen > longueurTexteInitial) {
        if (erreurMsg) {
            *erreurMsg = [NSString stringWithFormat:@"Max %lu caractères !", (unsigned long)longueurTexteInitial];
        }
        return NO;
    }

    uint8_t *writeBuf = (uint8_t *)calloc(longueurTexteInitial, 1);
    if (!writeBuf) return NO;
    memcpy(writeBuf, newStr, newLen);

    mach_port_t task = mach_task_self();
    for (NSNumber *numAddr in adressesTrouvees) {
        vm_address_t addr = (vm_address_t)[numAddr unsignedLongLongValue];
        vm_write(task, addr, (vm_offset_t)writeBuf, (mach_msg_type_number_t)longueurTexteInitial);
    }

    free(writeBuf);
    return YES;
}

// ==========================================
// 4. INTERFACE DU MENU FLOTTANT
// ==========================================
@interface ModMenuController : NSObject
+ (instancetype)shared;
- (void)setupUI;
@end

@implementation ModMenuController

+ (instancetype)shared {
    static ModMenuController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[ModMenuController alloc] init]; });
    return instance;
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

    UIButton *floatBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    floatBtn.frame = CGRectMake(25, 110, 88, 36);
    floatBtn.backgroundColor = [UIColor colorWithRed:0.05 green:0.45 blue:0.95 alpha:0.92];
    floatBtn.layer.cornerRadius = 18;
    floatBtn.layer.borderWidth = 1.5;
    floatBtn.layer.borderColor = [UIColor whiteColor].CGColor;
    [floatBtn setTitle:@"MOD MENU" forState:UIControlStateNormal];
    floatBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [floatBtn addTarget:self action:@selector(ouvrirFermerMenu) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(deplacerVue:)];
    [floatBtn addGestureRecognizer:pan];
    [win addSubview:floatBtn];

    menuPanel = [[UIView alloc] initWithFrame:CGRectMake(30, 155, 270, 298)];
    menuPanel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.95];
    menuPanel.layer.cornerRadius = 14;
    menuPanel.layer.borderWidth = 1.5;
    menuPanel.layer.borderColor = [UIColor colorWithRed:0.05 green:0.45 blue:0.95 alpha:1.0].CGColor;
    menuPanel.hidden = YES;

    UIPanGestureRecognizer *panMenu = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(deplacerVue:)];
    [menuPanel addGestureRecognizer:panMenu];

    UILabel *titre = [[UILabel alloc] initWithFrame:CGRectMake(0, 8, 270, 24)];
    titre.text = @"MOD MENU UNIVERSEL";
    titre.textColor = [UIColor whiteColor];
    titre.textAlignment = NSTextAlignmentCenter;
    titre.font = [UIFont boldSystemFontOfSize:14];
    [menuPanel addSubview:titre];

    UILabel *lblFps = [[UILabel alloc] initWithFrame:CGRectMake(15, 38, 175, 28)];
    lblFps.text = @"Turbo Fluidité (120 FPS)";
    lblFps.textColor = [UIColor whiteColor];
    lblFps.font = [UIFont systemFontOfSize:12];
    [menuPanel addSubview:lblFps];

    UISwitch *swFps = [[UISwitch alloc] initWithFrame:CGRectMake(200, 36, 50, 28)];
    [swFps addTarget:self action:@selector(basculerFPS:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:swFps];
        // Sélecteur : Nombre vs Texte
    segmentType = [[UISegmentedControl alloc] initWithItems:@[@"Nombre (Int)", @"Texte (UTF-8)"]];
    segmentType.frame = CGRectMake(15, 74, 240, 28);
    segmentType.selectedSegmentIndex = 0;
    segmentType.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    [segmentType setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor]} forState:UIControlStateNormal];
    [segmentType setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor blackColor]} forState:UIControlStateSelected];
    [segmentType addTarget:self action:@selector(changerTypeRecherche:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:segmentType];

    champValeur = [[UITextField alloc] initWithFrame:CGRectMake(15, 110, 240, 34)];
    champValeur.backgroundColor = [UIColor whiteColor];
    champValeur.textColor = [UIColor blackColor];
    champValeur.placeholder = @"Ex: 100 puis 500...";
    champValeur.keyboardType = UIKeyboardTypeNumberPad;
    champValeur.autocorrectionType = UITextAutocorrectionTypeNo;
    champValeur.autocapitalizationType = UITextAutocapitalizationTypeNone;
    champValeur.borderStyle = UITextBorderStyleRoundedRect;
    champValeur.font = [UIFont systemFontOfSize:14];

    UIToolbar *toolbar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 40)];
    UIBarButtonItem *flex = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *doneBtn = [[UIBarButtonItem alloc] initWithTitle:@"Fermer Clavier" style:UIBarButtonItemStyleDone target:champValeur action:@selector(resignFirstResponder)];
    toolbar.items = @[flex, doneBtn];
    champValeur.inputAccessoryView = toolbar;
    [menuPanel addSubview:champValeur];

    UIButton *btnChercher = [UIButton buttonWithType:UIButtonTypeSystem];
    btnChercher.frame = CGRectMake(15, 152, 115, 34);
    btnChercher.backgroundColor = [UIColor colorWithRed:0.1 green:0.5 blue:0.9 alpha:1.0];
    btnChercher.layer.cornerRadius = 8;
    [btnChercher setTitle:@"1. Chercher" forState:UIControlStateNormal];
    [btnChercher setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnChercher.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [btnChercher addTarget:self action:@selector(actionChercher) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnChercher];

    UIButton *btnAffiner = [UIButton buttonWithType:UIButtonTypeSystem];
    btnAffiner.frame = CGRectMake(140, 152, 115, 34);
    btnAffiner.backgroundColor = [UIColor colorWithRed:0.9 green:0.55 blue:0.1 alpha:1.0];
    btnAffiner.layer.cornerRadius = 8;
    [btnAffiner setTitle:@"2. Affiner" forState:UIControlStateNormal];
    [btnAffiner setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnAffiner.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [btnAffiner addTarget:self action:@selector(actionAffiner) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnAffiner];

    UIButton *btnModifier = [UIButton buttonWithType:UIButtonTypeSystem];
    btnModifier.frame = CGRectMake(15, 194, 240, 36);
    btnModifier.backgroundColor = [UIColor colorWithRed:0.15 green:0.75 blue:0.3 alpha:1.0];
    btnModifier.layer.cornerRadius = 8;
    [btnModifier setTitle:@"3. Modifier les résultats" forState:UIControlStateNormal];
    [btnModifier setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnModifier.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [btnModifier addTarget:self action:@selector(actionModifier) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnModifier];

    UIButton *btnReset = [UIButton buttonWithType:UIButtonTypeSystem];
    btnReset.frame = CGRectMake(15, 236, 240, 24);
    [btnReset setTitle:@"Réinitialiser le scan" forState:UIControlStateNormal];
    [btnReset setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    btnReset.titleLabel.font = [UIFont systemFontOfSize:11];
    [btnReset addTarget:self action:@selector(actionReset) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnReset];

    labelStatut = [[UILabel alloc] initWithFrame:CGRectMake(15, 264, 240, 24)];
    labelStatut.text = @"Prêt. Entrez un montant ou un texte.";
    labelStatut.textColor = [UIColor lightGrayColor];
    labelStatut.textAlignment = NSTextAlignmentCenter;
    labelStatut.font = [UIFont systemFontOfSize:11];
    [menuPanel addSubview:labelStatut];

    [win addSubview:menuPanel];
}

- (void)changerTypeRecherche:(UISegmentedControl *)sender {
    [champValeur resignFirstResponder];
    adressesTrouvees = nil;
    champValeur.text = @"";
    modeTexte = (sender.selectedSegmentIndex == 1);
    if (modeTexte) {
        champValeur.keyboardType = UIKeyboardTypeDefault;
        champValeur.placeholder = @"Ex: Nom joueur / club...";
        labelStatut.text = @"Mode Texte actif (sensible majuscules).";
    } else {
        champValeur.keyboardType = UIKeyboardTypeNumberPad;
        champValeur.placeholder = @"Ex: 100 puis 500...";
        labelStatut.text = @"Mode Nombre actif.";
    }
    [champValeur reloadInputViews];
}

- (void)deplacerVue:(UIPanGestureRecognizer *)pan {
    UIView *superv = pan.view.superview;
    CGPoint translation = [pan translationInView:superv];
    pan.view.center = CGPointMake(pan.view.center.x + translation.x, pan.view.center.y + translation.y);
    [pan setTranslation:CGPointZero inView:superv];
}

- (void)ouvrirFermerMenu {
    [champValeur resignFirstResponder];
    menuPanel.hidden = !menuPanel.hidden;
}

- (void)basculerFPS:(UISwitch *)sender {
    turboFPS = sender.isOn;
}

- (void)actionReset {
    adressesTrouvees = nil;
    longueurTexteInitial = 0;
    champValeur.text = @"";
    labelStatut.text = @"Scan réinitialisé.";
}

- (void)actionChercher {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0) return;
    NSString *saisie = champValeur.text;
    labelStatut.text = @"Recherche en cours...";
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        if (modeTexte) {
            rechercherTexte(saisie, NO);
        } else {
            rechercherNombre([saisie intValue], NO);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            labelStatut.text = [NSString stringWithFormat:@"Trouvé : %lu adresses", (unsigned long)adressesTrouvees.count];
        });
    });
}

- (void)actionAffiner {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0 || adressesTrouvees.count == 0) return;
    NSString *saisie = champValeur.text;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        if (modeTexte) {
            rechercherTexte(saisie, YES);
        } else {
            rechercherNombre([saisie intValue], YES);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            labelStatut.text = [NSString stringWithFormat:@"Restant : %lu adresses", (unsigned long)adressesTrouvees.count];
        });
    });
}

- (void)actionModifier {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0 || adressesTrouvees.count == 0) return;
    if (adressesTrouvees.count > 30) {
        labelStatut.text = @"Trop de résultats (>30) ! Affinez.";
        return;
    }
    if (modeTexte) {
        NSString *err = nil;
        if (modifierTextes(champValeur.text, &err)) {
            labelStatut.text = [NSString stringWithFormat:@"Texte remplacé (%lu) !", (unsigned long)adressesTrouvees.count];
        } else {
            labelStatut.text = err ?: @"Erreur de taille.";
        }
    } else {
        int32_t nouvelleVal = [champValeur.text intValue];
        modifierNombres(nouvelleVal);
        labelStatut.text = [NSString stringWithFormat:@"Modifié en %d !", nouvelleVal];
    }
}

@end

// ==========================================
// 5. POINT D'ENTRÉE (CONSTRUCTOR)
// ==========================================
__attribute__((constructor))
static void initModMenu() {
    Class displayLinkClass = objc_getClass("CADisplayLink");
    SEL fpsSel = sel_registerName("setPreferredFramesPerSecond:");
    Method m = class_getInstanceMethod(displayLinkClass, fpsSel);
    if (m) {
        orig_setPreferredFramesPerSecond = (void (*)(id, SEL, NSInteger))method_getImplementation(m);
        method_setImplementation(m, (IMP)custom_setPreferredFramesPerSecond);
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[ModMenuController shared] setupUI];
    });
}


