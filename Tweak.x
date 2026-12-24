#import <UIKit/UIKit.h>
#import <mach/mach.h>

static BOOL turboFPS = NO;
static UIView *menuPanel = nil;
static UITextField *champValeur = nil;
static UILabel *labelStatut = nil;
static NSMutableArray<NSNumber *> *adressesTrouvees = nil;

%hook CADisplayLink
- (void)setPreferredFramesPerSecond:(NSInteger)fps {
    if (turboFPS) {
        %orig(120);
    } else {
        %orig(fps);
    }
}
%end

static void rechercherValeur(int32_t cible, BOOL affiner) {
    mach_port_t task = mach_task_self();
    if (!affiner || adressesTrouvees == nil) {
        adressesTrouvees = [NSMutableArray array];
        vm_address_t addr = 0;
        vm_size_t size = 0;
        while (true) {
            vm_region_basic_info_data_64_t info;
            mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
            mach_port_t object_name;
            kern_return_t kr = vm_region_64(task, &addr, &size, VM_REGION_BASIC_INFO_COUNT_64, (vm_region_info_t)&info, &count, &object_name);
            if (kr != KERN_SUCCESS) break;

            if ((info.protection & VM_PROT_READ) && (info.protection & VM_PROT_WRITE)) {
                vm_size_t bytesRead = 0;
                uint8_t *buffer = (uint8_t *)malloc(size);
                if (buffer) {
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

static void modifierValeurs(int32_t nouvelleValeur) {
    mach_port_t task = mach_task_self();
    for (NSNumber *numAddr in adressesTrouvees) {
        vm_address_t addr = (vm_address_t)[numAddr unsignedLongLongValue];
        vm_write(task, addr, (vm_offset_t)&nouvelleValeur, sizeof(int32_t));
    }
}

%hook UIWindow
- (void)makeKeyAndVisible {
    %orig;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIButton *floatBtn = [UIButton buttonWithType:UIButtonTypeCustom];
            floatBtn.frame = CGRectMake(25, 110, 85, 36);
            floatBtn.backgroundColor = [UIColor colorWithRed:0.05 green:0.45 blue:0.95 alpha:0.92];
            floatBtn.layer.cornerRadius = 18;
            floatBtn.layer.borderWidth = 1.5;
            floatBtn.layer.borderColor = [UIColor whiteColor].CGColor;
            [floatBtn setTitle:@"MOD MENU" forState:UIControlStateNormal];
            floatBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
            
            [floatBtn addTarget:self action:@selector(ouvrirFermerMenu) forControlEvents:UIControlEventTouchUpInside];
            UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(deplacerBouton:)];
            [floatBtn addGestureRecognizer:pan];
            [self addSubview:floatBtn];

            menuPanel = [[UIView alloc] initWithFrame:CGRectMake(30, 155, 270, 245)];
            menuPanel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.95];
            menuPanel.layer.cornerRadius = 14;
            menuPanel.layer.borderWidth = 1.5;
            menuPanel.layer.borderColor = [UIColor colorWithRed:0.05 green:0.45 blue:0.95 alpha:1.0].CGColor;
            menuPanel.hidden = YES;

            UILabel *titre = [[UILabel alloc] initWithFrame:CGRectMake(0, 8, 270, 24)];
            titre.text = @"MOD MENU UNIVERSEL";
            titre.textColor = [UIColor whiteColor];
            titre.textAlignment = NSTextAlignmentCenter;
            titre.font = [UIFont boldSystemFontOfSize:14];
            [menuPanel addSubview:titre];

            UILabel *lblFps = [[UILabel alloc] initWithFrame:CGRectMake(15, 40, 175, 28)];
            lblFps.text = @"Turbo Fluidité (120 FPS)";
            lblFps.textColor = [UIColor whiteColor];
            lblFps.font = [UIFont systemFontOfSize:12];
            [menuPanel addSubview:lblFps];

            UISwitch *swFps = [[UISwitch alloc] initWithFrame:CGRectMake(200, 38, 50, 28)];
            [swFps addTarget:self action:@selector(basculerFPS:) forControlEvents:UIControlEventValueChanged];
            [menuPanel addSubview:swFps];

            champValeur = [[UITextField alloc] initWithFrame:CGRectMake(15, 78, 240, 34)];
            champValeur.backgroundColor = [UIColor whiteColor];
            champValeur.textColor = [UIColor blackColor];
            champValeur.placeholder = @"Ex: 100 puis 500...";
            champValeur.keyboardType = UIKeyboardTypeNumberPad;
            champValeur.borderStyle = UITextBorderStyleRoundedRect;
            champValeur.font = [UIFont systemFontOfSize:14];
            [menuPanel addSubview:champValeur];

            UIButton *btnChercher = [UIButton buttonWithType:UIButtonTypeSystem];
            btnChercher.frame = CGRectMake(15, 120, 115, 34);
            btnChercher.backgroundColor = [UIColor colorWithRed:0.1 green:0.5 blue:0.9 alpha:1.0];
            btnChercher.layer.cornerRadius = 8;
            [btnChercher setTitle:@"1. Chercher" forState:UIControlStateNormal];
            [btnChercher setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            btnChercher.titleLabel.font = [UIFont boldSystemFontOfSize:12];
            [btnChercher addTarget:self action:@selector(actionChercher) forControlEvents:UIControlEventTouchUpInside];
            [menuPanel addSubview:btnChercher];

            UIButton *btnAffiner = [UIButton buttonWithType:UIButtonTypeSystem];
            btnAffiner.frame = CGRectMake(140, 120, 115, 34);
            btnAffiner.backgroundColor = [UIColor colorWithRed:0.9 green:0.55 blue:0.1 alpha:1.0];
            btnAffiner.layer.cornerRadius = 8;
            [btnAffiner setTitle:@"2. Affiner" forState:UIControlStateNormal];
            [btnAffiner setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            btnAffiner.titleLabel.font = [UIFont boldSystemFontOfSize:12];
            [btnAffiner addTarget:self action:@selector(actionAffiner) forControlEvents:UIControlEventTouchUpInside];
            [menuPanel addSubview:btnAffiner];

            UIButton *btnModifier = [UIButton buttonWithType:UIButtonTypeSystem];
            btnModifier.frame = CGRectMake(15, 162, 240, 36);
            btnModifier.backgroundColor = [UIColor colorWithRed:0.15 green:0.75 blue:0.3 alpha:1.0];
            btnModifier.layer.cornerRadius = 8;
            [btnModifier setTitle:@"3. Modifier les résultats" forState:UIControlStateNormal];
            [btnModifier setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            btnModifier.titleLabel.font = [UIFont boldSystemFontOfSize:13];
            [btnModifier addTarget:self action:@selector(actionModifier) forControlEvents:UIControlEventTouchUpInside];
            [menuPanel addSubview:btnModifier];

            labelStatut = [[UILabel alloc] initWithFrame:CGRectMake(15, 206, 240, 25)];
            labelStatut.text = @"Prêt. Entrez votre montant actuel.";
            labelStatut.textColor = [UIColor lightGrayColor];
            labelStatut.textAlignment = NSTextAlignmentCenter;
            labelStatut.font = [UIFont systemFontOfSize:11];
            [menuPanel addSubview:labelStatut];

            [self addSubview:menuPanel];
        });
    });
}

%new
- (void)deplacerBouton:(UIPanGestureRecognizer *)pan {
    CGPoint translation = [pan translationInView:self];
    pan.view.center = CGPointMake(pan.view.center.x + translation.x, pan.view.center.y + translation.y);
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
}

%new
- (void)actionChercher {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0) return;
    int32_t val = [champValeur.text intValue];
    labelStatut.text = @"Recherche en cours...";
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        rechercherValeur(val, NO);
        dispatch_async(dispatch_get_main_queue(), ^{
            labelStatut.text = [NSString stringWithFormat:@"Trouvé : %lu adresses", (unsigned long)adressesTrouvees.count];
        });
    });
}

%new
- (void)actionAffiner {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0 || adressesTrouvees.count == 0) return;
    int32_t val = [champValeur.text intValue];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        rechercherValeur(val, YES);
        dispatch_async(dispatch_get_main_queue(), ^{
            labelStatut.text = [NSString stringWithFormat:@"Restant : %lu adresses", (unsigned long)adressesTrouvees.count];
        });
    });
}

%new
- (void)actionModifier {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0 || adressesTrouvees.count == 0) return;
    if (adressesTrouvees.count > 20) {
        labelStatut.text = @"Trop de résultats ! Affinez encore.";
        return;
    }
    int32_t nouvelleVal = [champValeur.text intValue];
    modifierValeurs(nouvelleVal);
    labelStatut.text = [NSString stringWithFormat:@"Modifié en %d !", nouvelleVal];
}
%end
