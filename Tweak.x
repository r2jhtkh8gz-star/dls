#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import <objc/runtime.h>
#import <string.h>
#import <math.h>

#import <Foundation/Foundation.h>
#import <Security/Security.h>

static unsigned long hashCodeVIP(NSString *str) {
    unsigned long hash = 5381;
    const char *cStr = [[str lowercaseString] UTF8String];
    if (!cStr) return 0;
    int c;
    while ((c = *cStr++)) {
        hash = ((hash << 5) + hash) + c;
    }
    return hash;
}

static BOOL codeDejaUtiliseVIP(unsigned long hashCode) {
    NSString *keyID = [NSString stringWithFormat:@"VIP_USED_%lu", hashCode];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:keyID]) {
        return YES;
    }
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"com.supermodmenu.vip.blacklist",
        (__bridge id)kSecAttrAccount: keyID,
        (__bridge id)kSecReturnData: @NO
    };
    return (SecItemCopyMatching((__bridge CFDictionaryRef)query, NULL) == errSecSuccess);
}

static void marquerCodeCommeUtiliseVIP(unsigned long hashCode) {
    NSString *keyID = [NSString stringWithFormat:@"VIP_USED_%lu", hashCode];
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    [prefs setBool:YES forKey:keyID];
    [prefs synchronize];
    
    NSData *val = [@"USED" dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *item = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"com.supermodmenu.vip.blacklist",
        (__bridge id)kSecAttrAccount: keyID,
        (__bridge id)kSecValueData: val
    };
    SecItemAdd((__bridge CFDictionaryRef)item, NULL);
}

static NSTimeInterval dureePourCodeVIP(NSString *saisie, unsigned long *outHash) {
    NSString *clean = [saisie stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    unsigned long h = hashCodeVIP(clean);
    if (outHash) *outHash = h;
    
    NSTimeInterval duree = 0;
    if (h == hashCodeVIP(@"Hamid"))          duree = -1;
    else if (h == hashCodeVIP(@"Max"))       duree = 7200;
    else if (h == hashCodeVIP(@"Hassan"))    duree = 86400;
    else if (h == hashCodeVIP(@"Oumar"))     duree = 3600;
    else if (h == hashCodeVIP(@"Abdoullay")) duree = 172800;
    else if (h == hashCodeVIP(@"Tougoud"))   duree = 600;
    else if (h == hashCodeVIP(@"Kerim"))     duree = 2592000;
    else return 0;
    
    if (duree > 0 && codeDejaUtiliseVIP(h)) {
        return -2;
    }
    return duree;
}

static BOOL horlogeValideVIP(void) {
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    NSTimeInterval maintenant = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval derniereHeure = [prefs doubleForKey:@"VIP_LastTimestamp"];
    
    if (derniereHeure > 0 && maintenant < (derniereHeure - 60)) {
        return NO;
    }
    [prefs setDouble:maintenant forKey:@"VIP_LastTimestamp"];
    [prefs synchronize];
    return YES;
}


static BOOL turboFPS = NO;
static BOOL blockAds = NO;
static BOOL freezeValues = NO;
static NSInteger modeScan = 0;   // 0 = Int32, 1 = Int16, 2 = Float, 3 = Texte
static NSInteger indexTheme = 0; // 0 = Or, 1 = Cyan, 2 = Emeraude, 3 = Rouge

static NSUInteger longueurTexteInitial = 0;
static int32_t valeurFreezeInt = 0;
static int16_t valeurFreezeInt16 = 0;
static float valeurFreezeFloat = 0.0f;

static UIButton *floatBtn = nil;
static UIView *menuPanel = nil;
static UIView *listePanel = nil;
static UIView *gtaPanel = nil;
static UITableView *tableAdresses = nil;
static UISegmentedControl *segmentType = nil;
static UITextField *champValeur = nil;
static UILabel *labelStatut = nil;
static UIButton *btnTheme = nil;

static NSMutableArray<NSNumber *> *adressesTrouvees = nil;

static UIColor *couleurThemeActuel(void) {
    switch (indexTheme) {
        case 1: return [UIColor colorWithRed:0.0 green:0.82 blue:0.95 alpha:1.0]; // Cyan Neon
        case 2: return [UIColor colorWithRed:0.12 green:0.80 blue:0.42 alpha:1.0]; // Emeraude
        case 3: return [UIColor colorWithRed:0.92 green:0.22 blue:0.25 alpha:1.0]; // Rouge Racing
        default: return [UIColor colorWithRed:0.95 green:0.75 blue:0.15 alpha:1.0]; // Or VIP
    }
}
// ==========================================
// 1. HOOKS : 120 FPS + DOUBLE ANTI-PUB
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

static void (*orig_didAddSubview)(id, SEL, UIView *);
static void custom_didAddSubview(id self, SEL _cmd, UIView *subview) {
    if (orig_didAddSubview) {
        orig_didAddSubview(self, _cmd, subview);
    }
    if (blockAds && subview) {
        NSString *clsName = NSStringFromClass([subview class]);
        if ([clsName containsString:@"GADBanner"] || [clsName containsString:@"GADAdView"] ||
            [clsName containsString:@"ALAdView"] || [clsName containsString:@"MPAdView"] ||
            [clsName containsString:@"UnityAdsBanner"]) {
            subview.hidden = YES;
            subview.alpha = 0.0;
        }
    }
}

// ==========================================
// 2. ENVOI DES CODES DE TRICHE GTA (CLAVIER INTERNE)
// ==========================================
static void injecterFrappeClavier(UIView *racine, NSString *code) {
    for (UIView *sub in racine.subviews) {
        if ([sub conformsToProtocol:@protocol(UIKeyInput)] && sub != champValeur) {
            id<UIKeyInput> input = (id<UIKeyInput>)sub;
            for (NSUInteger i = 0; i < code.length; i++) {
                NSString *lettre = [code substringWithRange:NSMakeRange(i, 1)];
                [input insertText:lettre];
            }
        }
        injecterFrappeClavier(sub, code);
    }
}
// ==========================================
// 3. SCANNER MÉMOIRE : INT32 & INT16 (GTA)
// ==========================================
static void scannerMemoire(NSString *saisie, BOOL affiner) {
    mach_port_t task = mach_task_self();

    if (modeScan == 0) { // INT32 (4 octets)
        int32_t cible = [saisie intValue];
        if (!affiner || !adressesTrouvees) {
            adressesTrouvees = [NSMutableArray array];
            vm_address_t addr = 0; vm_size_t size = 0;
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
                int32_t val = 0; vm_size_t read = 0;
                if (vm_read_overwrite(task, [n unsignedLongLongValue], 4, (vm_address_t)&val, &read) == KERN_SUCCESS && val == cible) {
                    [res addObject:n];
                }
            }
            adressesTrouvees = res;
        }
    }
    else if (modeScan == 1) { // INT16 (2 octets - Munitions GTA)
        int16_t cible = (int16_t)[saisie intValue];
        if (!affiner || !adressesTrouvees) {
            adressesTrouvees = [NSMutableArray array];
            vm_address_t addr = 0; vm_size_t size = 0;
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
                            for (vm_size_t i = 0; i + 2 <= read; i += 2) {
                                if (*(int16_t *)(buf + i) == cible) {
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
                int16_t val = 0; vm_size_t read = 0;
                if (vm_read_overwrite(task, [n unsignedLongLongValue], 2, (vm_address_t)&val, &read) == KERN_SUCCESS && val == cible) {
                    [res addObject:n];
                }
            }
            adressesTrouvees = res;
        }
    }

    else if (modeScan == 2) { // FLOAT (Décimal)
        float cible = [saisie floatValue];
        if (!affiner || !adressesTrouvees) {
            adressesTrouvees = [NSMutableArray array];
            vm_address_t addr = 0; vm_size_t size = 0;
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
                float val = 0; vm_size_t read = 0;
                if (vm_read_overwrite(task, [n unsignedLongLongValue], 4, (vm_address_t)&val, &read) == KERN_SUCCESS && fabsf(val - cible) < 0.01f) {
                    [res addObject:n];
                }
            }
            adressesTrouvees = res;
        }
    }
    else { // TEXTE UTF-8 (Mode 3)
        const char *cStr = [saisie UTF8String];
        if (!cStr) return;
        size_t len = strlen(cStr);
        if (len == 0) return;

        if (!affiner || !adressesTrouvees) {
            adressesTrouvees = [NSMutableArray array];
            longueurTexteInitial = len;
            vm_address_t addr = 0; vm_size_t size = 0;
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

static void ecrireUneAdresse(vm_address_t addr) {
    mach_port_t task = mach_task_self();
    if (modeScan == 0) {
        vm_write(task, addr, (vm_offset_t)&valeurFreezeInt, sizeof(int32_t));
    } else if (modeScan == 1) {
        vm_write(task, addr, (vm_offset_t)&valeurFreezeInt16, sizeof(int16_t));
    } else if (modeScan == 2) {
        vm_write(task, addr, (vm_offset_t)&valeurFreezeFloat, sizeof(float));
    }
}

static void ecrireToutesAdresses(void) {
    if (!adressesTrouvees || adressesTrouvees.count == 0) return;
    for (NSNumber *n in adressesTrouvees) {
        ecrireUneAdresse([n unsignedLongLongValue]);
    }
}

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
// 4. CONTRÔLEUR PRINCIPAL & LISTE DES ADRESSES
// ==========================================
@interface SuperModController : NSObject <UINavigationControllerDelegate, UIImagePickerControllerDelegate, UITableViewDataSource, UITableViewDelegate>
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

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!adressesTrouvees) return 0;
    return MIN(adressesTrouvees.count, 150);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"AddrCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"AddrCell"];
        cell.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1.0];
        cell.textLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightBold];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:10];
        cell.detailTextLabel.textColor = [UIColor lightGrayColor];
    }

    vm_address_t addr = [adressesTrouvees[indexPath.row] unsignedLongLongValue];
    cell.textLabel.textColor = couleurThemeActuel();
    cell.textLabel.text = [NSString stringWithFormat:@"#%ld  0x%llX", (long)(indexPath.row + 1), (unsigned long long)addr];

    mach_port_t task = mach_task_self();
    vm_size_t read = 0;
    if (modeScan == 0) {
        int32_t v = 0;
        vm_read_overwrite(task, addr, 4, (vm_address_t)&v, &read);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"Int32 actuel : %d  (Appuyer pour modifier)", v];
    } else if (modeScan == 1) {
        int16_t v = 0;
        vm_read_overwrite(task, addr, 2, (vm_address_t)&v, &read);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"Int16 actuel : %d  (Appuyer pour modifier)", v];
    } else if (modeScan == 2) {
        float v = 0;
        vm_read_overwrite(task, addr, 4, (vm_address_t)&v, &read);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"Float actuel : %.2f  (Appuyer pour modifier)", v];
    } else {
        char buf[32] = {0};
        size_t l = MIN(longueurTexteInitial, 31);
        vm_read_overwrite(task, addr, l, (vm_address_t)buf, &read);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"Texte : %s", buf];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (champValeur.text.length == 0) {
        labelStatut.text = @"Entrez d'abord la nouvelle valeur en haut !";
        return;
    }

    vm_address_t addr = [adressesTrouvees[indexPath.row] unsignedLongLongValue];
    if (modeScan == 3) {
        const char *newStr = [champValeur.text UTF8String];
        size_t newLen = strlen(newStr);
        if (newLen > longueurTexteInitial) {
            labelStatut.text = [NSString stringWithFormat:@"Max %lu lettres !", (unsigned long)longueurTexteInitial];
            return;
        }
        uint8_t *buf = (uint8_t *)calloc(longueurTexteInitial, 1);
        memcpy(buf, newStr, newLen);
        vm_write(mach_task_self(), addr, (vm_offset_t)buf, (mach_msg_type_number_t)longueurTexteInitial);
        free(buf);
    } else {
        valeurFreezeInt = [champValeur.text intValue];
        valeurFreezeInt16 = (int16_t)[champValeur.text intValue];
        valeurFreezeFloat = [champValeur.text floatValue];
        ecrireUneAdresse(addr);
    }

    [tableAdresses reloadData];
    labelStatut.text = [NSString stringWithFormat:@"Adresse 0x%llX modifiée !", (unsigned long long)addr];
}

- (void)setupUI {
    UIWindow *win = [self getKeyWindow];
    if (!win) return;

    [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer * _Nonnull timer) {
        if (freezeValues && modeScan != 3) {
            ecrireToutesAdresses();
        }
    }];

    UIColor *theme = couleurThemeActuel();

    floatBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    floatBtn.frame = CGRectMake(20, 70, 96, 34);
    floatBtn.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.94];
    floatBtn.layer.cornerRadius = 17;
    floatBtn.layer.borderWidth = 2.0;
    floatBtn.layer.borderColor = theme.CGColor;
    [floatBtn setTitle:@"VIP MENU" forState:UIControlStateNormal];
    [floatBtn setTitleColor:theme forState:UIControlStateNormal];
    floatBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [floatBtn addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *panBtn = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragView:)];
    [floatBtn addGestureRecognizer:panBtn];
    [win addSubview:floatBtn];

    menuPanel = [[UIView alloc] initWithFrame:CGRectMake(20, 110, 305, 365)];
    menuPanel.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.96];
    menuPanel.layer.cornerRadius = 15;
    menuPanel.layer.borderWidth = 2.0;
    menuPanel.layer.borderColor = theme.CGColor;
    menuPanel.hidden = YES;

    UIPanGestureRecognizer *panMenu = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragView:)];
    [menuPanel addGestureRecognizer:panMenu];

    UILabel *titre = [[UILabel alloc] initWithFrame:CGRectMake(12, 6, 200, 22)];
    titre.text = @"SUPER MOD MENU v3.0 VIP";
    titre.textColor = theme;
    titre.tag = 999;
    titre.font = [UIFont boldSystemFontOfSize:13];
    [menuPanel addSubview:titre];

    btnTheme = [UIButton buttonWithType:UIButtonTypeSystem];
    btnTheme.frame = CGRectMake(225, 5, 68, 24);
    btnTheme.backgroundColor = theme;
    btnTheme.layer.cornerRadius = 6;
    [btnTheme setTitle:@"Thème" forState:UIControlStateNormal];
    [btnTheme setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    btnTheme.titleLabel.font = [UIFont boldSystemFontOfSize:10];
    [btnTheme addTarget:self action:@selector(changerTheme) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnTheme];

    UILabel *lblOpts = [[UILabel alloc] initWithFrame:CGRectMake(14, 34, 277, 16)];
    lblOpts.text = @"120 FPS                Anti-Pub               Gel (Infini)";
    lblOpts.textColor = [UIColor lightGrayColor];
    lblOpts.font = [UIFont boldSystemFontOfSize:10];
    [menuPanel addSubview:lblOpts];

    UISwitch *swFps = [[UISwitch alloc] initWithFrame:CGRectMake(14, 52, 50, 28)];
    swFps.transform = CGAffineTransformMakeScale(0.75, 0.75);
    [swFps addTarget:self action:@selector(toggleFPS:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:swFps];

    UISwitch *swAds = [[UISwitch alloc] initWithFrame:CGRectMake(122, 52, 50, 28)];
    swAds.transform = CGAffineTransformMakeScale(0.75, 0.75);
    [swAds addTarget:self action:@selector(toggleAds:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:swAds];

    UISwitch *swFreeze = [[UISwitch alloc] initWithFrame:CGRectMake(228, 52, 50, 28)];
    swFreeze.transform = CGAffineTransformMakeScale(0.75, 0.75);
    [swFreeze addTarget:self action:@selector(toggleFreeze:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:swFreeze];

    segmentType = [[UISegmentedControl alloc] initWithItems:@[@"Int32", @"Int16 (GTA)", @"Float", @"Texte"]];
    segmentType.frame = CGRectMake(12, 86, 281, 26);
    segmentType.selectedSegmentIndex = 0;
    segmentType.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1.0];
    [segmentType setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor], NSFontAttributeName: [UIFont boldSystemFontOfSize:10]} forState:UIControlStateNormal];
    [segmentType setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor blackColor], NSFontAttributeName: [UIFont boldSystemFontOfSize:10]} forState:UIControlStateSelected];
    [segmentType addTarget:self action:@selector(changeMode:) forControlEvents:UIControlEventValueChanged];
    [menuPanel addSubview:segmentType];

    champValeur = [[UITextField alloc] initWithFrame:CGRectMake(12, 118, 281, 32)];
    champValeur.backgroundColor = [UIColor whiteColor];
    champValeur.textColor = [UIColor blackColor];
    champValeur.placeholder = @"Entrez la valeur ou le nom...";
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

    // Ligne 1 : Chercher | Affiner
    UIButton *btnChercher = [UIButton buttonWithType:UIButtonTypeSystem];
    btnChercher.frame = CGRectMake(12, 156, 136, 30);
    btnChercher.backgroundColor = [UIColor colorWithRed:0.1 green:0.48 blue:0.88 alpha:1.0];
    btnChercher.layer.cornerRadius = 7;
    [btnChercher setTitle:@"1. Chercher" forState:UIControlStateNormal];
    [btnChercher setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnChercher.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnChercher addTarget:self action:@selector(actionChercher) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnChercher];

    UIButton *btnAffiner = [UIButton buttonWithType:UIButtonTypeSystem];
    btnAffiner.frame = CGRectMake(157, 156, 136, 30);
    btnAffiner.backgroundColor = [UIColor colorWithRed:0.88 green:0.52 blue:0.08 alpha:1.0];
    btnAffiner.layer.cornerRadius = 7;
    [btnAffiner setTitle:@"2. Affiner" forState:UIControlStateNormal];
    [btnAffiner setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnAffiner.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnAffiner addTarget:self action:@selector(actionAffiner) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnAffiner];

    // Ligne 2 : Modifier Tout | Voir Adresses
    UIButton *btnModifier = [UIButton buttonWithType:UIButtonTypeSystem];
    btnModifier.frame = CGRectMake(12, 192, 165, 32);
    btnModifier.backgroundColor = [UIColor colorWithRed:0.14 green:0.72 blue:0.32 alpha:1.0];
    btnModifier.layer.cornerRadius = 7;
    [btnModifier setTitle:@"3. Modifier Tout" forState:UIControlStateNormal];
    [btnModifier setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnModifier.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnModifier addTarget:self action:@selector(actionModifier) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnModifier];

    UIButton *btnVoirAddr = [UIButton buttonWithType:UIButtonTypeSystem];
    btnVoirAddr.frame = CGRectMake(183, 192, 110, 32);
    btnVoirAddr.backgroundColor = [UIColor colorWithWhite:0.22 alpha:1.0];
    btnVoirAddr.layer.cornerRadius = 7;
    [btnVoirAddr setTitle:@"Voir Adresses" forState:UIControlStateNormal];
    [btnVoirAddr setTitleColor:theme forState:UIControlStateNormal];
    btnVoirAddr.tag = 998;
    btnVoirAddr.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnVoirAddr addTarget:self action:@selector(toggleListeAdresses) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnVoirAddr];

    // Ligne 3 : Auto-Essence/Vie | Codes GTA
    UIButton *btnAuto = [UIButton buttonWithType:UIButtonTypeSystem];
    btnAuto.frame = CGRectMake(12, 230, 165, 30);
    btnAuto.backgroundColor = [UIColor colorWithRed:0.85 green:0.35 blue:0.15 alpha:1.0];
    btnAuto.layer.cornerRadius = 7;
    [btnAuto setTitle:@"Auto-Essence / Vie" forState:UIControlStateNormal];
    [btnAuto setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnAuto.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnAuto addTarget:self action:@selector(actionAutoInfini) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnAuto];

    UIButton *btnGTA = [UIButton buttonWithType:UIButtonTypeSystem];
    btnGTA.frame = CGRectMake(183, 230, 110, 30);
    btnGTA.backgroundColor = [UIColor colorWithRed:0.35 green:0.25 blue:0.75 alpha:1.0];
    btnGTA.layer.cornerRadius = 7;
    [btnGTA setTitle:@"Codes GTA" forState:UIControlStateNormal];
    [btnGTA setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnGTA.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnGTA addTarget:self action:@selector(togglePanneauGTA) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnGTA];

    // Ligne 4 : Image (Galerie) | Save | RAZ
    UIButton *btnImage = [UIButton buttonWithType:UIButtonTypeSystem];
    btnImage.frame = CGRectMake(12, 266, 155, 30);
    btnImage.backgroundColor = [UIColor colorWithRed:0.55 green:0.22 blue:0.82 alpha:1.0];
    btnImage.layer.cornerRadius = 7;
    [btnImage setTitle:@"Image (Galerie)" forState:UIControlStateNormal];
    [btnImage setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnImage.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnImage addTarget:self action:@selector(choisirImageGalerie) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnImage];

    UIButton *btnSave = [UIButton buttonWithType:UIButtonTypeSystem];
    btnSave.frame = CGRectMake(173, 266, 58, 30);
    btnSave.backgroundColor = [UIColor colorWithRed:0.08 green:0.62 blue:0.62 alpha:1.0];
    btnSave.layer.cornerRadius = 7;
    [btnSave setTitle:@"Save" forState:UIControlStateNormal];
    [btnSave setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnSave.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnSave addTarget:self action:@selector(actionSauvegarder) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnSave];

    UIButton *btnReset = [UIButton buttonWithType:UIButtonTypeSystem];
    btnReset.frame = CGRectMake(236, 266, 57, 30);
    btnReset.backgroundColor = [UIColor colorWithRed:0.82 green:0.18 blue:0.22 alpha:1.0];
    btnReset.layer.cornerRadius = 7;
    [btnReset setTitle:@"RAZ" forState:UIControlStateNormal];
    [btnReset setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnReset.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnReset addTarget:self action:@selector(actionReset) forControlEvents:UIControlEventTouchUpInside];
    [menuPanel addSubview:btnReset];

    labelStatut = [[UILabel alloc] initWithFrame:CGRectMake(12, 302, 281, 52)];
    labelStatut.text = @"VIP v3.0 prêt. Choisissez un mode.";
    labelStatut.textColor = [UIColor lightGrayColor];
    labelStatut.textAlignment = NSTextAlignmentCenter;
    labelStatut.numberOfLines = 2;
    labelStatut.font = [UIFont systemFontOfSize:10];
    [menuPanel addSubview:labelStatut];

    [win addSubview:menuPanel];

    // Panneau secondaire 1 : Liste des adresses
    listePanel = [[UIView alloc] initWithFrame:CGRectMake(35, 115, 290, 290)];
    listePanel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.97];
    listePanel.layer.cornerRadius = 12;
    listePanel.layer.borderWidth = 1.5;
    listePanel.layer.borderColor = theme.CGColor;
    listePanel.hidden = YES;

    UILabel *lblListe = [[UILabel alloc] initWithFrame:CGRectMake(10, 6, 210, 24)];
    lblListe.text = @"Adresses Trouvées (Cliquez 1)";
    lblListe.textColor = [UIColor whiteColor];
    lblListe.font = [UIFont boldSystemFontOfSize:11];
    [listePanel addSubview:lblListe];

    UIButton *btnFermerListe = [UIButton buttonWithType:UIButtonTypeSystem];
    btnFermerListe.frame = CGRectMake(230, 5, 52, 24);
    [btnFermerListe setTitle:@"Fermer" forState:UIControlStateNormal];
    [btnFermerListe setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    btnFermerListe.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnFermerListe addTarget:self action:@selector(toggleListeAdresses) forControlEvents:UIControlEventTouchUpInside];
    [listePanel addSubview:btnFermerListe];

    tableAdresses = [[UITableView alloc] initWithFrame:CGRectMake(6, 34, 278, 248) style:UITableViewStylePlain];
    tableAdresses.backgroundColor = [UIColor colorWithWhite:0.1 alpha:1.0];
    tableAdresses.dataSource = self;
    tableAdresses.delegate = self;
    tableAdresses.rowHeight = 40;
    [listePanel addSubview:tableAdresses];
    [win addSubview:listePanel];

    // Panneau secondaire 2 : Codes GTA
    gtaPanel = [[UIView alloc] initWithFrame:CGRectMake(40, 120, 280, 240)];
    gtaPanel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.97];
    gtaPanel.layer.cornerRadius = 12;
    gtaPanel.layer.borderWidth = 1.5;
    gtaPanel.layer.borderColor = theme.CGColor;
    gtaPanel.hidden = YES;

    UILabel *lblGTA = [[UILabel alloc] initWithFrame:CGRectMake(12, 6, 190, 24)];
    lblGTA.text = @"CODES DE TRICHE GTA";
    lblGTA.textColor = [UIColor whiteColor];
    lblGTA.font = [UIFont boldSystemFontOfSize:12];
    [gtaPanel addSubview:lblGTA];

    UIButton *btnFermerGTA = [UIButton buttonWithType:UIButtonTypeSystem];
    btnFermerGTA.frame = CGRectMake(218, 5, 54, 24);
    [btnFermerGTA setTitle:@"Fermer" forState:UIControlStateNormal];
    [btnFermerGTA setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    btnFermerGTA.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [btnFermerGTA addTarget:self action:@selector(togglePanneauGTA) forControlEvents:UIControlEventTouchUpInside];
    [gtaPanel addSubview:btnFermerGTA];

    NSArray *codesGTA = @[@"HESOYAM", @"ASNAEB", @"JUMPJET", @"UZUMYMW", @"AEZAKMI", @"BAGUVIX"];
    NSArray *titresGTA = @[@"HESOYAM (Vie/Armure/$)", @"ASNAEB (0 Étoile)", @"JUMPJET (Avion Chasse)", @"UZUMYMW (Armes Pro)", @"AEZAKMI (Jamais Recherché)", @"BAGUVIX (Vie Infinie)"];

    for (NSInteger i = 0; i < codesGTA.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(12, 36 + (i * 32), 256, 27);
        b.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1.0];
        b.layer.cornerRadius = 6;
        b.tag = i;
        [b setTitle:titresGTA[i] forState:UIControlStateNormal];
        [b setTitleColor:theme forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:11];
        [b addTarget:self action:@selector(executerCodeGTA:) forControlEvents:UIControlEventTouchUpInside];
        [gtaPanel addSubview:b];
    }
    [win addSubview:gtaPanel];
        // Bandeau du chronomètre VIP dans le menu principal
    labelChronoVIP = [[UILabel alloc] initWithFrame:CGRectMake(12, 342, 281, 18)];
    labelChronoVIP.text = @"Statut : Vérification...";
    labelChronoVIP.textColor = theme;
    labelChronoVIP.textAlignment = NSTextAlignmentCenter;
    labelChronoVIP.font = [UIFont boldSystemFontOfSize:10];
    [menuPanel addSubview:labelChronoVIP];

    // Panneau de verrouillage par Code VIP
    loginPanel = [[UIView alloc] initWithFrame:CGRectMake(35, 115, 280, 215)];
    loginPanel.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.98];
    loginPanel.layer.cornerRadius = 15;
    loginPanel.layer.borderWidth = 2.0;
    loginPanel.layer.borderColor = theme.CGColor;
    loginPanel.hidden = YES;

    UIPanGestureRecognizer *panLogin = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragView:)];
    [loginPanel addGestureRecognizer:panLogin];

    UILabel *lblLock = [[UILabel alloc] initWithFrame:CGRectMake(10, 12, 260, 24)];
    lblLock.text = @"ACTIVATION VIP REQUISE";
    lblLock.textColor = theme;
    lblLock.textAlignment = NSTextAlignmentCenter;
    lblLock.font = [UIFont boldSystemFontOfSize:14];
    [loginPanel addSubview:lblLock];

    UILabel *lblSubLock = [[UILabel alloc] initWithFrame:CGRectMake(15, 38, 250, 30)];
    lblSubLock.text = @"Entrez votre clé d'accès personnelle pour débloquer le menu.";
    lblSubLock.textColor = [UIColor lightGrayColor];
    lblSubLock.textAlignment = NSTextAlignmentCenter;
    lblSubLock.numberOfLines = 2;
    lblSubLock.font = [UIFont systemFontOfSize:11];
    [loginPanel addSubview:lblSubLock];

    champCodeVIP = [[UITextField alloc] initWithFrame:CGRectMake(20, 76, 240, 36)];
    champCodeVIP.backgroundColor = [UIColor whiteColor];
    champCodeVIP.textColor = [UIColor blackColor];
    champCodeVIP.placeholder = @"Entrez votre code VIP...";
    champCodeVIP.autocorrectionType = UITextAutocorrectionTypeNo;
    champCodeVIP.autocapitalizationType = UITextAutocapitalizationTypeWords;
    champCodeVIP.borderStyle = UITextBorderStyleRoundedRect;
    champCodeVIP.textAlignment = NSTextAlignmentCenter;
    champCodeVIP.font = [UIFont boldSystemFontOfSize:14];

    UIToolbar *tbVIP = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 38)];
    UIBarButtonItem *flexVIP = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *doneVIP = [[UIBarButtonItem alloc] initWithTitle:@"Fermer Clavier" style:UIBarButtonItemStyleDone target:champCodeVIP action:@selector(resignFirstResponder)];
    tbVIP.items = @[flexVIP, doneVIP];
    champCodeVIP.inputAccessoryView = tbVIP;
    [loginPanel addSubview:champCodeVIP];

    UIButton *btnValiderCode = [UIButton buttonWithType:UIButtonTypeSystem];
    btnValiderCode.frame = CGRectMake(20, 122, 240, 38);
    btnValiderCode.backgroundColor = theme;
    btnValiderCode.layer.cornerRadius = 8;
    [btnValiderCode setTitle:@"ACTIVER LE MENU" forState:UIControlStateNormal];
    [btnValiderCode setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    btnValiderCode.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [btnValiderCode addTarget:self action:@selector(validerCodeVIP) forControlEvents:UIControlEventTouchUpInside];
    [loginPanel addSubview:btnValiderCode];

    labelErreurVIP = [[UILabel alloc] initWithFrame:CGRectMake(15, 168, 250, 34)];
    labelErreurVIP.text = @"";
    labelErreurVIP.textColor = [UIColor systemRedColor];
    labelErreurVIP.textAlignment = NSTextAlignmentCenter;
    labelErreurVIP.numberOfLines = 2;
    labelErreurVIP.font = [UIFont boldSystemFontOfSize:11];
    [loginPanel addSubview:labelErreurVIP];

    [win addSubview:loginPanel];

    // Vérification initiale de la licence + minuteur chaque seconde
    [self verifierLicenceEnDirect];
    [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
        [self verifierLicenceEnDirect];
    }];

}
- (void)verifierLicenceEnDirect {
    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    NSString *codeActif = [prefs stringForKey:@"VIP_ActiveCode"];

    if (!codeActif || codeActif.length == 0) {
        licenceActive = NO;
        estProprietaire = NO;
        return;
    }

    if ([codeActif isEqualToString:@"Hamid"]) {
        licenceActive = YES;
        estProprietaire = YES;
        if (labelChronoVIP) {
            labelChronoVIP.text = @"VIP : Propriétaire Hamid (Illimité)";
        }
        return;
    }

    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval lastSeen = [prefs doubleForKey:@"VIP_LastTimestamp"];
    NSTimeInterval expireAt = [prefs doubleForKey:@"VIP_ExpireTimestamp"];

    if (lastSeen > 0 && (now + 60.0) < lastSeen) {
        expireAt = 0;
    }

    if (now >= expireAt || expireAt <= 0) {
        NSMutableArray *expires = [[prefs arrayForKey:@"VIP_ExpiredList"] mutableCopy] ?: [NSMutableArray array];
        if (![expires containsObject:codeActif]) {
            [expires addObject:codeActif];
            [prefs setObject:expires forKey:@"VIP_ExpiredList"];
        }
        [prefs removeObjectForKey:@"VIP_ActiveCode"];
        [prefs removeObjectForKey:@"VIP_ExpireTimestamp"];
        [prefs synchronize];

        licenceActive = NO;
        estProprietaire = NO;
        freezeValues = NO;
        menuPanel.hidden = YES;
        listePanel.hidden = YES;
        gtaPanel.hidden = YES;
        loginPanel.hidden = NO;
        labelErreurVIP.text = [NSString stringWithFormat:@"Le code '%@' a expiré définitivement !", codeActif];
        return;
    }

    [prefs setDouble:now forKey:@"VIP_LastTimestamp"];
    licenceActive = YES;
    estProprietaire = NO;

    NSInteger restant = (NSInteger)(expireAt - now);
    NSInteger jours = restant / 86400;
    NSInteger heures = (restant % 86400) / 3600;
    NSInteger minutes = (restant % 3600) / 60;
    NSInteger secondes = restant % 60;

    if (labelChronoVIP) {
        if (jours > 0) {
            labelChronoVIP.text = [NSString stringWithFormat:@"%@ : %ldj %02ldh %02ldm %02lds", codeActif, (long)jours, (long)heures, (long)minutes, (long)secondes];
        } else {
            labelChronoVIP.text = [NSString stringWithFormat:@"%@ : %02ldh %02ldm %02lds", codeActif, (long)heures, (long)minutes, (long)secondes];
        }
    }
}

- (void)validerCodeVIP {
    [champCodeVIP resignFirstResponder];
    NSString *saisie = [champCodeVIP.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (saisie.length == 0) {
        labelErreurVIP.text = @"Veuillez entrer un code.";
        return;
    }

    NSUserDefaults *prefs = [NSUserDefaults standardUserDefaults];
    NSArray *expires = [prefs arrayForKey:@"VIP_ExpiredList"];
    if (expires && [expires containsObject:saisie] && ![saisie isEqualToString:@"Hamid"]) {
        labelErreurVIP.text = @"Ce code a déjà expiré et est bloqué à vie !";
        return;
    }

    NSTimeInterval duree = dureePourCode(saisie);
    if (duree == 0) {
        labelErreurVIP.text = @"Code invalide ou inconnu.";
        return;
    }

    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    [prefs setObject:saisie forKey:@"VIP_ActiveCode"];
    [prefs setDouble:now forKey:@"VIP_LastTimestamp"];

    if (duree > 0) {
        [prefs setDouble:(now + duree) forKey:@"VIP_ExpireTimestamp"];
    } else {
        [prefs removeObjectForKey:@"VIP_ExpireTimestamp"];
    }
    [prefs synchronize];

    labelErreurVIP.text = @"";
    champCodeVIP.text = @"";
    [self verifierLicenceEnDirect];

    loginPanel.hidden = YES;
    menuPanel.hidden = NO;
}

- (void)dragView:(UIPanGestureRecognizer *)pan {
    UIView *sv = pan.view.superview;
    CGPoint t = [pan translationInView:sv];
    pan.view.center = CGPointMake(pan.view.center.x + t.x, pan.view.center.y + t.y);
    [pan setTranslation:CGPointZero inView:sv];
}

- (void)toggleMenu {
    [champValeur resignFirstResponder];
    [champCodeVIP resignFirstResponder];
    [self verifierLicenceEnDirect];

    if (!licenceActive) {
        menuPanel.hidden = YES;
        listePanel.hidden = YES;
        gtaPanel.hidden = YES;
        loginPanel.hidden = !loginPanel.hidden;
        return;
    }

    loginPanel.hidden = YES;
    menuPanel.hidden = !menuPanel.hidden;
    if (menuPanel.hidden) {
        listePanel.hidden = YES;
        gtaPanel.hidden = YES;
    }
}


- (void)toggleListeAdresses {
    listePanel.hidden = !listePanel.hidden;
    if (!listePanel.hidden) {
        gtaPanel.hidden = YES;
        [tableAdresses reloadData];
    }
}

- (void)togglePanneauGTA {
    gtaPanel.hidden = !gtaPanel.hidden;
    if (!gtaPanel.hidden) {
        listePanel.hidden = YES;
    }
}

- (void)changerTheme {
    indexTheme = (indexTheme + 1) % 4;
    UIColor *theme = couleurThemeActuel();
    floatBtn.layer.borderColor = theme.CGColor;
    [floatBtn setTitleColor:theme forState:UIControlStateNormal];
    menuPanel.layer.borderColor = theme.CGColor;
    listePanel.layer.borderColor = theme.CGColor;
    gtaPanel.layer.borderColor = theme.CGColor;
    btnTheme.backgroundColor = theme;

    UILabel *titre = (UILabel *)[menuPanel viewWithTag:999];
    if (titre) titre.textColor = theme;
    UIButton *btnVoir = (UIButton *)[menuPanel viewWithTag:998];
    if (btnVoir) [btnVoir setTitleColor:theme forState:UIControlStateNormal];

    for (UIView *sub in gtaPanel.subviews) {
        if ([sub isKindOfClass:[UIButton class]] && sub.frame.origin.y > 30) {
            [(UIButton *)sub setTitleColor:theme forState:UIControlStateNormal];
        }
    }
    [tableAdresses reloadData];
    labelStatut.text = @"Thème de couleur mis à jour !";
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
        champValeur.placeholder = @"Ex: 98306 (Int32)...";
        labelStatut.text = @"Mode Int32 (Argent, Pièces, Scores).";
    } else if (modeScan == 1) {
        champValeur.keyboardType = UIKeyboardTypeNumberPad;
        champValeur.placeholder = @"Ex: 12 (Munitions GTA)...";
        labelStatut.text = @"Mode Int16 (Max 30000 - Spécial GTA).";
    } else if (modeScan == 2) {
        champValeur.keyboardType = UIKeyboardTypeDecimalPad;
        champValeur.placeholder = @"Ex: 100.0 ou 1.5...";
        labelStatut.text = @"Mode Float (Essence, Vie, Distance).";
    } else {
        champValeur.keyboardType = UIKeyboardTypeDefault;
        champValeur.placeholder = @"Ex: FAMILY CAR ou Nom...";
        labelStatut.text = @"Mode Texte (Respecter majuscules).";
    }
    [champValeur reloadInputViews];
}

- (void)actionReset {
    adressesTrouvees = nil;
    longueurTexteInitial = 0;
    freezeValues = NO;
    champValeur.text = @"";
    [tableAdresses reloadData];
    labelStatut.text = @"Scan et Gel réinitialisés.";
}

- (void)actionSauvegarder {
    [champValeur resignFirstResponder];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationWillResignActiveNotification object:[UIApplication sharedApplication]];
    [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidBecomeActiveNotification object:[UIApplication sharedApplication]];
    labelStatut.text = @"Sauvegarde forcée sur le disque !";
}

- (void)actionChercher {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0) return;
    NSString *s = champValeur.text;
    labelStatut.text = @"Scan mémoire en cours...";
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        scannerMemoire(s, NO);
        dispatch_async(dispatch_get_main_queue(), ^{
            [tableAdresses reloadData];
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
            [tableAdresses reloadData];
            labelStatut.text = [NSString stringWithFormat:@"Restant : %lu adresses", (unsigned long)adressesTrouvees.count];
        });
    });
}

- (void)actionModifier {
    [champValeur resignFirstResponder];
    if (champValeur.text.length == 0 || adressesTrouvees.count == 0) return;
    if (adressesTrouvees.count > 40) {
        labelStatut.text = @"Trop de résultats (>40) ! Utilisez Voir Adresses.";
        return;
    }

    if (modeScan == 3) {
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
        valeurFreezeInt16 = (int16_t)[champValeur.text intValue];
        valeurFreezeFloat = [champValeur.text floatValue];
        ecrireToutesAdresses();
        [tableAdresses reloadData];
        labelStatut.text = [NSString stringWithFormat:@"Modifié en %@ !", champValeur.text];
    }
}

- (void)actionAutoInfini {
    labelStatut.text = @"Roulez/Jouez ! Analyse jauge (2.5s)...";
    modeScan = 2;
    segmentType.selectedSegmentIndex = 2;

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        mach_port_t task = mach_task_self();
        NSMutableArray *candidats = [NSMutableArray array];
        NSMutableArray *valeursInit = [NSMutableArray array];

        vm_address_t addr = 0; vm_size_t size = 0;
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
                            if ((val > 0.1f && val <= 1.0f) || (val > 10.0f && val <= 100.0f)) {
                                [candidats addObject:@(addr + i)];
                                [valeursInit addObject:@(val)];
                                if (candidats.count >= 60000) break;
                            }
                        }
                    }
                    free(buf);
                }
            }
            addr += size;
            if (candidats.count >= 60000) break;
        }

        [NSThread sleepForTimeInterval:2.5];

        NSMutableArray *trouvees = [NSMutableArray array];
        for (NSUInteger idx = 0; idx < candidats.count; idx++) {
            vm_address_t a = [candidats[idx] unsignedLongLongValue];
            float oldV = [valeursInit[idx] floatValue];
            float newV = 0; vm_size_t read = 0;
            if (vm_read_overwrite(task, a, 4, (vm_address_t)&newV, &read) == KERN_SUCCESS) {
                if (newV > 0.0f && newV < oldV && (oldV - newV) < 25.0f) {
                    [trouvees addObject:@(a)];
                }
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            adressesTrouvees = trouvees;
            [tableAdresses reloadData];
            if (trouvees.count > 0 && trouvees.count <= 80) {
                valeurFreezeFloat = 100.0f;
                freezeValues = YES;
                ecrireToutesAdresses();
                labelStatut.text = [NSString stringWithFormat:@"Auto-Infini actif sur %lu jauges !", (unsigned long)trouvees.count];
            } else {
                labelStatut.text = [NSString stringWithFormat:@"%lu jauges détectées. Réessayez en mouvement.", (unsigned long)trouvees.count];
            }
        });
    });
}

- (void)executerCodeGTA:(UIButton *)sender {
    NSArray *codesGTA = @[@"HESOYAM", @"ASNAEB", @"JUMPJET", @"UZUMYMW", @"AEZAKMI", @"BAGUVIX"];
    if (sender.tag < 0 || sender.tag >= codesGTA.count) return;
    NSString *code = codesGTA[sender.tag];

    UIWindow *win = [self getKeyWindow];
    if (win) injecterFrappeClavier(win, code);
    [UIPasteboard generalPasteboard].string = code;
    labelStatut.text = [NSString stringWithFormat:@"Code %@ envoyé (et copié) !", code];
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
            UIWindow *win = [self getKeyWindow];
            remplacerImagesDansVue(win, img);
            labelStatut.text = @"Image appliquée !";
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
static void initSuperModMenuVIP() {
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

    Class viewClass = objc_getClass("UIView");
    Method m3 = class_getInstanceMethod(viewClass, sel_registerName("didAddSubview:"));
    if (m3) {
        orig_didAddSubview = (void (*)(id, SEL, UIView *))method_getImplementation(m3);
        method_setImplementation(m3, (IMP)custom_didAddSubview);
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[SuperModController shared] setupUI];
    });
}

