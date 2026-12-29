#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES3/gl.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <stdlib.h>
#import <unistd.h>

#ifndef GL_BGRA
#define GL_BGRA 0x80E1
#endif

#define DYLD_INTERPOSE(_replacement, _replacee) \
   __attribute__((used)) static struct { const void* replacement; const void* replacee; } _interpose_##_replacee \
   __attribute__ ((section ("__DATA,__interpose"))) = { (const void*)(unsigned long)&_replacement, (const void*)(unsigned long)&_replacee };

// Variables globales
static BOOL g_moteurPret = YES;
static BOOL g_extractionActive = YES;
static BOOL g_remplacementActif = YES;
static BOOL g_bouclierExitActif = NO;

static NSInteger g_compteurTextures = 0;
static NSString *g_derniereTextureSelectionnee = nil;
static NSMutableSet *g_texturesTraitees = nil;
static NSMutableArray *g_listeTexturesNoms = nil;
static dispatch_queue_t g_queuePack = nil;

// Dossiers LiveContainer
static NSString *DossierDocumentsBase(void) {
    return [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
}

static NSString *ObtenirDossierExtrait(void) {
    NSString *chemin = [DossierDocumentsBase() stringByAppendingPathComponent:@"DLS_3D_Extrait"];
    [[NSFileManager defaultManager] createDirectoryAtPath:chemin withIntermediateDirectories:YES attributes:nil error:nil];
    return chemin;
}

static NSString *ObtenirCheminNouveauPack(void) {
    return [DossierDocumentsBase() stringByAppendingPathComponent:@"nouveau_models.pack"];
}

static NSString *ObtenirDossierMod(void) {
    NSString *chemin = [DossierDocumentsBase() stringByAppendingPathComponent:@"DLS_3D_Mod"];
    [[NSFileManager defaultManager] createDirectoryAtPath:chemin withIntermediateDirectories:YES attributes:nil error:nil];
    return chemin;
}

static NSString *ObtenirCheminGalerieHTML(void) {
    return [ObtenirDossierExtrait() stringByAppendingPathComponent:@"galerie_3D.html"];
}

// Bouclier Anti-Fermeture
void bouclier_exit(int status) {
    if (g_bouclierExitActif && status != 0) return;
    _exit(status);
}
DYLD_INTERPOSE(bouclier_exit, exit)
// ============================================================================
// BLOC 2 / 4 : ARCHIVE (.PACK), CATALOGUE HTML & GALERIE PHOTOS FORCÉE (PHPICKER)
// ============================================================================

static void MettreAJourGalerieHTML(void) {
    if (!g_listeTexturesNoms || g_listeTexturesNoms.count == 0) return;
    NSMutableString *html = [NSMutableString stringWithString:
        @"<!DOCTYPE html><html lang='fr'><head><meta charset='UTF-8'><meta name='viewport' content='width=device-width,initial-scale=1.0'>"
        "<style>body{background:#121212;color:#fff;font-family:-apple-system,sans-serif;margin:12px;}h2{color:#00e676;font-size:18px;}"
        ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(140px,1fr));gap:10px;}"
        ".card{background:#1e1e1e;border:1px solid #333;border-radius:10px;padding:8px;text-align:center;}"
        ".card img{width:100%;height:110px;object-fit:contain;background:#000;border-radius:6px;}"
        ".name{font-size:10px;color:#00e676;word-break:break-all;margin-top:6px;font-weight:bold;}</style></head><body>"
        "<h2>Textures 3D Extraites</h2><div class='grid'>"
    ];
    for (NSString *nom in [g_listeTexturesNoms copy]) {
        [html appendFormat:@"<div class='card'><img src='%@' loading='lazy'><div class='name'>%@</div></div>", nom, nom];
    }
    [html appendString:@"</div></body></html>"];
    [html writeToFile:ObtenirCheminGalerieHTML() atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static void EnregistrerDansNouveauPack(NSString *nomFichier, NSData *donneesPNG) {
    if (!donneesPNG || donneesPNG.length == 0) return;
    if (!g_queuePack) g_queuePack = dispatch_queue_create("com.mod3d.packbuilder", DISPATCH_QUEUE_SERIAL);

    dispatch_async(g_queuePack, ^{
        if (!g_texturesTraitees) g_texturesTraitees = [NSMutableSet set];
        if (!g_listeTexturesNoms) g_listeTexturesNoms = [NSMutableArray array];
        if ([g_texturesTraitees containsObject:nomFichier]) return;

        [g_texturesTraitees addObject:nomFichier];
        [g_listeTexturesNoms addObject:nomFichier];

        NSString *cheminPNG = [ObtenirDossierExtrait() stringByAppendingPathComponent:nomFichier];
        [donneesPNG writeToFile:cheminPNG atomically:YES];

        uint8_t header[512] = {0};
        strncpy((char *)header, [nomFichier UTF8String], 99);
        snprintf((char *)(header + 100), 8, "%07o", 0644);
        snprintf((char *)(header + 108), 8, "%07o", 0);
        snprintf((char *)(header + 116), 8, "%07o", 0);
        snprintf((char *)(header + 124), 12, "%011lo", (unsigned long)donneesPNG.length);
        snprintf((char *)(header + 136), 12, "%011lo", (unsigned long)[[NSDate date] timeIntervalSince1970]);
        memset(header + 148, ' ', 8);
        header[156] = '0';
        unsigned int checksum = 0;
        for (int i = 0; i < 512; i++) checksum += header[i];
        snprintf((char *)(header + 148), 7, "%06o", checksum);
        header[155] = ' ';

        NSString *packPath = ObtenirCheminNouveauPack();
        if (![[NSFileManager defaultManager] fileExistsAtPath:packPath]) {
            [[NSData data] writeToFile:packPath atomically:YES];
        }
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:packPath];
        if (handle) {
            [handle seekToEndOfFile];
            [handle writeData:[NSData dataWithBytes:header length:512]];
            [handle writeData:donneesPNG];
            size_t pad = (512 - (donneesPNG.length % 512)) % 512;
            if (pad > 0) {
                uint8_t z[512] = {0};
                [handle writeData:[NSData dataWithBytes:z length:pad]];
            }
            [handle closeFile];
        }
        g_compteurTextures++;
        if (g_compteurTextures % 3 == 0 || g_compteurTextures == 1) MettreAJourGalerieHTML();
    });
}

static void ConvertirPixelsEnPNG(size_t width, size_t height, BOOL estBGRA, const void *pixels, size_t bytesPerRow, NSString *nomFichier) {
    if (!pixels || width < 64 || height < 64) return;
    size_t rowBytes = bytesPerRow > 0 ? bytesPerRow : (width * 4);
    size_t taille = rowBytes * height;
    NSData *copie = [NSData dataWithBytes:pixels length:taille];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGBitmapInfo info = estBGRA ? (kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst) : (kCGBitmapByteOrderDefault | kCGImageAlphaPremultipliedLast);
        CGContextRef ctx = CGBitmapContextCreate((void *)copie.bytes, width, height, 8, rowBytes, cs, info);
        if (ctx) {
            CGImageRef cgImg = CGBitmapContextCreateImage(ctx);
            if (cgImg) {
                NSData *png = UIImagePNGRepresentation([UIImage imageWithCGImage:cgImg]);
                if (png) EnregistrerDansNouveauPack(nomFichier, png);
                CGImageRelease(cgImg);
            }
            CGContextRelease(ctx);
        }
        CGColorSpaceRelease(cs);
    });
}

static void ExporterToutVersGaleriePhotos(void) {
    NSString *dossier = ObtenirDossierExtrait();
    NSArray *fichiers = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dossier error:nil];
    if (fichiers.count == 0) return;

    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
            for (NSString *nom in fichiers) {
                if ([nom.lowercaseString hasSuffix:@".png"]) {
                    UIImage *img = [UIImage imageWithContentsOfFile:[dossier stringByAppendingPathComponent:nom]];
                    if (img) {
                        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                            [PHAssetChangeRequest creationRequestForAssetFromImage:img];
                        } completionHandler:nil];
                    }
                }
            }
        }
    }];
}

// Sélecteur moderne PHPicker forcé sur notre propre fenêtre Overlay
@interface SelecteurGalerie3D : NSObject <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
+ (instancetype)partage;
- (void)ouvrirGalerieForcéeDepuisVC:(UIViewController *)vc pourTexture:(NSString *)nomCible;
- (void)ouvrirExplorateurDepuisVC:(UIViewController *)vc;
@end

@implementation SelecteurGalerie3D

+ (instancetype)partage {
    static SelecteurGalerie3D *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[SelecteurGalerie3D alloc] init]; });
    return inst;
}

- (void)ouvrirGalerieForcéeDepuisVC:(UIViewController *)vc pourTexture:(NSString *)nomCible {
    if (!vc || nomCible.length == 0) return;
    g_derniereTextureSelectionnee = [nomCible copy];

    dispatch_async(dispatch_get_main_queue(), ^{
        PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
        config.selectionLimit = 1;
        config.filter = [PHPickerFilter imagesFilter];

        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = self;
        picker.modalPresentationStyle = UIModalPresentationFullScreen;
        [vc presentViewController:picker animated:YES completion:nil];
    });
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *res = results.firstObject;
    if (!res || !g_derniereTextureSelectionnee) return;

    if ([res.itemProvider canLoadObjectOfClass:[UIImage class]]) {
        [res.itemProvider loadObjectOfClass:[UIImage class] completionHandler:^(__kindof id<NSItemProviderReading> _Nullable object, NSError * _Nullable error) {
            UIImage *img = (UIImage *)object;
            if (img) {
                NSData *png = UIImagePNGRepresentation(img);
                if (png) {
                    NSString *dest = [ObtenirDossierMod() stringByAppendingPathComponent:g_derniereTextureSelectionnee];
                    [png writeToFile:dest atomically:YES];
                }
            }
        }];
    }
}

- (void)ouvrirExplorateurDepuisVC:(UIViewController *)vc {
    if (!vc) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIDocumentPickerViewController *docPicker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData, UTTypeImage] asCopy:YES];
        docPicker.delegate = self;
        docPicker.modalPresentationStyle = UIModalPresentationFormSheet;
        [vc presentViewController:docPicker animated:YES completion:nil];
    });
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    NSString *nom = [url lastPathComponent];
    NSString *cible = [nom.lowercaseString hasSuffix:@".pack"] ? DossierDocumentsBase() : ObtenirDossierMod();
    NSString *dest = [cible stringByAppendingPathComponent:nom];
    [[NSFileManager defaultManager] removeItemAtPath:dest error:nil];
    [[NSFileManager defaultManager] copyItemAtURL:url toURL:[NSURL fileURLWithPath:dest] error:nil];
}

@end
// ============================================================================
// BLOC 3 / 4 : MOTEUR 3D UNIVERSEL (UNITY IMAGEIO + APPLE METAL + OPENGL ES)
// ============================================================================

static NSString *CalculerNomTexture(size_t width, size_t height, const void *pixels, size_t totalBytes) {
    uint32_t sig = 2166136261u;
    const uint8_t *b = (const uint8_t *)pixels;
    size_t pas = totalBytes > 1024 ? (totalBytes / 256) : 4;
    for (size_t i = 0; i < totalBytes; i += pas) {
        sig ^= b[i];
        sig *= 16777619u;
    }
    return [NSString stringWithFormat:@"tex_%zux%zu_%u.png", width, height, sig];
}

// Redimensionne automatiquement ton image modifiée aux dimensions exactes du jeu (Auto-Resize)
static void *PreparerPixelsModifies(NSString *cheminMod, size_t width, size_t height, BOOL estBGRA, size_t bytesPerRow) {
    UIImage *imgMod = [UIImage imageWithContentsOfFile:cheminMod];
    if (!imgMod || !imgMod.CGImage) return NULL;

    size_t rowBytes = bytesPerRow > 0 ? bytesPerRow : (width * 4);
    void *buf = calloc(rowBytes * height, 1);
    if (!buf) return NULL;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo info = estBGRA 
        ? (kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst) 
        : (kCGBitmapByteOrderDefault | kCGImageAlphaPremultipliedLast);

    CGContextRef ctx = CGBitmapContextCreate(buf, width, height, 8, rowBytes, cs, info);
    if (ctx) {
        CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
        CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), imgMod.CGImage);
        CGContextRelease(ctx);
    } else {
        free(buf);
        buf = NULL;
    }
    CGColorSpaceRelease(cs);
    return buf;
}

// 1. Hook ImageIO (Décodeur d'images Unity / UIKit / WebP / PNG)
CGImageRef mod3d_CGImageSourceCreateImageAtIndex(CGImageSourceRef isrc, size_t index, CFDictionaryRef options) {
    CGImageRef orig = CGImageSourceCreateImageAtIndex(isrc, index, options);
    if (!orig) return NULL;

    size_t w = CGImageGetWidth(orig);
    size_t h = CGImageGetHeight(orig);

    if (g_moteurPret && w >= 64 && h >= 64) {
        NSString *nom = [NSString stringWithFormat:@"unity_%zux%zu_%zu.png", w, h, (w * 31 + h * 17 + index)];
        if (g_remplacementActif) {
            NSString *cheminMod = [ObtenirDossierMod() stringByAppendingPathComponent:nom];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cheminMod]) {
                UIImage *imgMod = [UIImage imageWithContentsOfFile:cheminMod];
                if (imgMod && imgMod.CGImage) {
                    CGImageRelease(orig);
                    return CGImageRetain(imgMod.CGImage);
                }
            }
        }
        if (g_extractionActive) {
            NSData *png = UIImagePNGRepresentation([UIImage imageWithCGImage:orig]);
            if (png) EnregistrerDansNouveauPack(nom, png);
        }
    }
    return orig;
}
DYLD_INTERPOSE(mod3d_CGImageSourceCreateImageAtIndex, CGImageSourceCreateImageAtIndex)

// 2. Hook OpenGL ES (DLS 2019, GTA San Andreas, etc.)
void mod3d_glTexImage2D(GLenum target, GLint level, GLint internalformat, GLsizei width, GLsizei height, GLint border, GLenum format, GLenum type, const GLvoid *pixels) {
    if (g_moteurPret && pixels && level == 0 && (format == GL_RGBA || format == GL_BGRA) && type == GL_UNSIGNED_BYTE && width >= 64 && height >= 64) {
        NSString *nom = CalculerNomTexture(width, height, pixels, (size_t)width * height * 4);
        BOOL estBGRA = (format == GL_BGRA);

        if (g_remplacementActif) {
            NSString *cheminMod = [ObtenirDossierMod() stringByAppendingPathComponent:nom];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cheminMod]) {
                void *buf = PreparerPixelsModifies(cheminMod, width, height, estBGRA, width * 4);
                if (buf) {
                    glTexImage2D(target, level, internalformat, width, height, border, format, type, buf);
                    free(buf);
                    return;
                }
            }
        }
        if (g_extractionActive) {
            ConvertirPixelsEnPNG(width, height, estBGRA, pixels, width * 4, nom);
        }
    }
    glTexImage2D(target, level, internalformat, width, height, border, format, type, pixels);
}
DYLD_INTERPOSE(mod3d_glTexImage2D, glTexImage2D)

// 3. Hook Apple Metal (Subway Surfers, Unity Metal, jeux iOS modernes)
static IMP orig_mtlReplaceRegion = NULL;
static void mod3d_mtlReplaceRegion(id self, SEL _cmd, MTLRegion region, NSUInteger level, const void *pixelBytes, NSUInteger bytesPerRow) {
    if (g_moteurPret && pixelBytes && level == 0 && region.size.width >= 64 && region.size.height >= 64 && bytesPerRow >= region.size.width * 4) {
        size_t w = region.size.width;
        size_t h = region.size.height;
        NSString *nom = CalculerNomTexture(w, h, pixelBytes, bytesPerRow * h);

        if (g_remplacementActif) {
            NSString *cheminMod = [ObtenirDossierMod() stringByAppendingPathComponent:nom];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cheminMod]) {
                void *buf = PreparerPixelsModifies(cheminMod, w, h, YES, bytesPerRow);
                if (buf) {
                    ((void (*)(id, SEL, MTLRegion, NSUInteger, const void *, NSUInteger))orig_mtlReplaceRegion)(self, _cmd, region, level, buf, bytesPerRow);
                    free(buf);
                    return;
                }
            }
        }
        if (g_extractionActive) {
            ConvertirPixelsEnPNG(w, h, YES, pixelBytes, bytesPerRow, nom);
        }
    }
    ((void (*)(id, SEL, MTLRegion, NSUInteger, const void *, NSUInteger))orig_mtlReplaceRegion)(self, _cmd, region, level, pixelBytes, bytesPerRow);
}

// ============================================================================
// BLOC 4A / 3 : FENÊTRE NON-BLOQUANTE & BULLE FLOTTANTE
// ============================================================================

@interface FenetrePassthrough3D : UIWindow
@end
@implementation FenetrePassthrough3D
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return (v == self || v == self.rootViewController.view) ? nil : v;
}
@end

@interface GestionnaireMenu3D : NSObject
@property (nonatomic, strong) FenetrePassthrough3D *fenetreOverlay;
@property (nonatomic, strong) UIButton *bulleFlottante;
@property (nonatomic, strong) UIView *panneauMenu;
@property (nonatomic, strong) UILabel *labelCompteur;
@property (nonatomic, strong) NSTimer *timerMiseAJour;
+ (instancetype)partage;
- (void)construireInterface;
@end

@implementation GestionnaireMenu3D

+ (instancetype)partage {
    static GestionnaireMenu3D *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[GestionnaireMenu3D alloc] init]; });
    return inst;
}

- (void)construireInterface {
    if (self.fenetreOverlay) return;

    UIWindowScene *sceneActive = nil;
    for (UIWindowScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (s.activationState == UISceneActivationStateForegroundActive) {
            sceneActive = s;
            break;
        }
    }

    self.fenetreOverlay = sceneActive 
        ? [[FenetrePassthrough3D alloc] initWithWindowScene:sceneActive] 
        : [[FenetrePassthrough3D alloc] initWithFrame:[UIScreen mainScreen].bounds];

    self.fenetreOverlay.windowLevel = UIWindowLevelAlert + 100;
    self.fenetreOverlay.backgroundColor = [UIColor clearColor];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor clearColor];
    self.fenetreOverlay.rootViewController = vc;
    self.fenetreOverlay.hidden = NO;

    self.bulleFlottante = [UIButton buttonWithType:UIButtonTypeCustom];
    self.bulleFlottante.frame = CGRectMake(20, 60, 52, 52);
    self.bulleFlottante.backgroundColor = [UIColor colorWithRed:0.08 green:0.08 blue:0.10 alpha:0.90];
    self.bulleFlottante.layer.cornerRadius = 26;
    self.bulleFlottante.layer.borderWidth = 2.0;
    self.bulleFlottante.layer.borderColor = [UIColor colorWithRed:0.0 green:0.90 blue:0.46 alpha:1.0].CGColor;
    [self.bulleFlottante setTitle:@"3D" forState:UIControlStateNormal];
    [self.bulleFlottante setTitleColor:[UIColor colorWithRed:0.0 green:0.90 blue:0.46 alpha:1.0] forState:UIControlStateNormal];
    self.bulleFlottante.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [self.bulleFlottante addTarget:self action:@selector(basculerPanneau) forControlEvents:UIControlEventTouchUpInside];
    [self.bulleFlottante addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(deplacerBulle:)]];
    [vc.view addSubview:self.bulleFlottante];

    UITapGestureRecognizer *tripleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(basculerVisibiliteBulle)];
    tripleTap.numberOfTapsRequired = 3;
    tripleTap.numberOfTouchesRequired = 3;
    tripleTap.cancelsTouchesInView = NO;
    UIWindow *fenetreJeu = sceneActive ? sceneActive.windows.firstObject : nil;
    [fenetreJeu addGestureRecognizer:tripleTap];
    // ========================================================================
    // BLOC 4B / 3 : PANNEAU DE CONTRÔLE & BOUTONS GALERIE / PACK
    // ========================================================================
    CGFloat w = 280, h = 395;
    CGRect scr = [UIScreen mainScreen].bounds;
    self.panneauMenu = [[UIView alloc] initWithFrame:CGRectMake((scr.size.width - w)/2, (scr.size.height - h)/2, w, h)];
    self.panneauMenu.backgroundColor = [UIColor colorWithRed:0.09 green:0.09 blue:0.11 alpha:0.95];
    self.panneauMenu.layer.cornerRadius = 16;
    self.panneauMenu.layer.borderWidth = 1.5;
    self.panneauMenu.layer.borderColor = [UIColor colorWithRed:0.0 green:0.90 blue:0.46 alpha:0.8].CGColor;
    self.panneauMenu.hidden = YES;
    [vc.view addSubview:self.panneauMenu];

    UILabel *titre = [[UILabel alloc] initWithFrame:CGRectMake(15, 12, 200, 24)];
    titre.text = @"MOD 3D & PACK STUDIO";
    titre.textColor = [UIColor colorWithRed:0.0 green:0.90 blue:0.46 alpha:1.0];
    titre.font = [UIFont boldSystemFontOfSize:14];
    [self.panneauMenu addSubview:titre];

    UIButton *btnX = [UIButton buttonWithType:UIButtonTypeSystem];
    btnX.frame = CGRectMake(w - 40, 10, 28, 28);
    [btnX setTitle:@"✕" forState:UIControlStateNormal];
    [btnX setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [btnX addTarget:self action:@selector(basculerPanneau) forControlEvents:UIControlEventTouchUpInside];
    [self.panneauMenu addSubview:btnX];

    self.labelCompteur = [[UILabel alloc] initWithFrame:CGRectMake(15, 40, w - 30, 20)];
    self.labelCompteur.text = @"Textures 3D extraites : 0";
    self.labelCompteur.textColor = [UIColor lightGrayColor];
    self.labelCompteur.font = [UIFont systemFontOfSize:12];
    [self.panneauMenu addSubview:self.labelCompteur];

    UILabel *l1 = [[UILabel alloc] initWithFrame:CGRectMake(15, 72, 180, 24)];
    l1.text = @"Extraction & .pack"; l1.textColor = [UIColor whiteColor]; l1.font = [UIFont systemFontOfSize:13];
    [self.panneauMenu addSubview:l1];
    UISwitch *s1 = [[UISwitch alloc] initWithFrame:CGRectMake(w - 65, 68, 50, 30)];
    s1.on = g_extractionActive; [s1 addTarget:self action:@selector(changerExtraction:) forControlEvents:UIControlEventValueChanged];
    [self.panneauMenu addSubview:s1];

    UILabel *l2 = [[UILabel alloc] initWithFrame:CGRectMake(15, 112, 180, 24)];
    l2.text = @"Activer Mods 3D"; l2.textColor = [UIColor whiteColor]; l2.font = [UIFont systemFontOfSize:13];
    [self.panneauMenu addSubview:l2];
    UISwitch *s2 = [[UISwitch alloc] initWithFrame:CGRectMake(w - 65, 108, 50, 30)];
    s2.on = g_remplacementActif; [s2 addTarget:self action:@selector(changerRemplacement:) forControlEvents:UIControlEventValueChanged];
    [self.panneauMenu addSubview:s2];

    [self.panneauMenu addSubview:[self btn:@"Sauvegarder dans Galerie Photos" y:155 c:[UIColor colorWithRed:0.15 green:0.45 blue:0.85 alpha:1.0] a:@selector(actionExporterPhotos)]];
    [self.panneauMenu addSubview:[self btn:@"Importer image depuis Galerie" y:198 c:[UIColor colorWithRed:0.0 green:0.65 blue:0.35 alpha:1.0] a:@selector(actionImporterDepuisGalerie)]];
    [self.panneauMenu addSubview:[self btn:@"Charger fichier / .pack modifié" y:241 c:[UIColor colorWithRed:0.55 green:0.20 blue:0.85 alpha:1.0] a:@selector(actionChargerFichierPack)]];
    [self.panneauMenu addSubview:[self btn:@"Vider le cache d'extraction" y:284 c:[UIColor colorWithRed:0.75 green:0.20 blue:0.20 alpha:1.0] a:@selector(actionViderCache)]];
    [self.panneauMenu addSubview:[self btn:@"Masquer bulle (3 doigts x3 = revoir)" y:330 c:[UIColor darkGrayColor] a:@selector(basculerVisibiliteBulle)]];

    self.timerMiseAJour = [NSTimer scheduledTimerWithTimeInterval:1.5 target:self selector:@selector(actualiserCompteur) userInfo:nil repeats:YES];

     }
// ============================================================================
// BLOC 4C / 3 : ACTIONS DES BOUTONS & POINT D'ENTRÉE METAL / UNITY
// ============================================================================

- (UIButton *)btn:(NSString *)t y:(CGFloat)y c:(UIColor *)c a:(SEL)a {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(15, y, 250, 36);
    b.backgroundColor = c;
    b.layer.cornerRadius = 8;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)deplacerBulle:(UIPanGestureRecognizer *)pan {
    CGPoint t = [pan translationInView:self.fenetreOverlay.rootViewController.view];
    self.bulleFlottante.center = CGPointMake(self.bulleFlottante.center.x + t.x, self.bulleFlottante.center.y + t.y);
    [pan setTranslation:CGPointZero inView:self.fenetreOverlay.rootViewController.view];
}

- (void)basculerPanneau {
    self.panneauMenu.hidden = !self.panneauMenu.hidden;
}

- (void)basculerVisibiliteBulle {
    self.bulleFlottante.hidden = !self.bulleFlottante.hidden;
    if (self.bulleFlottante.hidden) {
        self.panneauMenu.hidden = YES;
    }
}

- (void)changerExtraction:(UISwitch *)s {
    g_extractionActive = s.isOn;
}

- (void)changerRemplacement:(UISwitch *)s {
    g_remplacementActif = s.isOn;
}

- (void)actualiserCompteur {
    self.labelCompteur.text = [NSString stringWithFormat:@"Textures 3D extraites : %ld", (long)g_compteurTextures];
}

- (void)actionExporterPhotos {
    ExporterToutVersGaleriePhotos();
    self.labelCompteur.text = @"Exportation vers Photos lancee !";
}

- (void)actionChargerFichierPack {
    self.panneauMenu.hidden = YES;
    [[SelecteurGalerie3D partage] ouvrirExplorateurDepuisVC:self.fenetreOverlay.rootViewController];
}

- (void)actionImporterDepuisGalerie {
    self.panneauMenu.hidden = YES;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Remplacer texture 3D"
                                                                   message:@"Nom exact de l'image (ex: tex_512x512_...png) :"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        if (g_listeTexturesNoms.count > 0) tf.text = [g_listeTexturesNoms lastObject];
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Ouvrir ma Galerie" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act) {
        NSString *nomSaisi = a.textFields.firstObject.text;
        if (nomSaisi.length > 0) {
            [[SelecteurGalerie3D partage] ouvrirGalerieForcéeDepuisVC:self.fenetreOverlay.rootViewController pourTexture:nomSaisi];
        }
    }]];
    [self.fenetreOverlay.rootViewController presentViewController:a animated:YES completion:nil];
}

- (void)actionViderCache {
    [[NSFileManager defaultManager] removeItemAtPath:ObtenirDossierExtrait() error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:ObtenirCheminNouveauPack() error:nil];
    [g_texturesTraitees removeAllObjects];
    [g_listeTexturesNoms removeAllObjects];
    g_compteurTextures = 0;
    ObtenirDossierExtrait();
    self.labelCompteur.text = @"Cache vide (0 texture)";
}

@end

// ============================================================================
// POINT D'ENTRÉE (ACTIVATION METAL + UNITY + INTERFACE)
// ============================================================================
__attribute__((constructor))
static void InitialiserMod3DComplet(void) {
    g_queuePack = dispatch_queue_create("com.mod3d.packbuilder", DISPATCH_QUEUE_SERIAL);
    ObtenirDossierExtrait();
    ObtenirDossierMod();

    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (device) {
        MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:16 height:16 mipmapped:NO];
        id<MTLTexture> dummyTex = [device newTextureWithDescriptor:desc];
        if (dummyTex) {
            Class mtlClass = [dummyTex class];
            SEL sel = @selector(replaceRegion:mipmapLevel:withBytes:bytesPerRow:);
            Method m = class_getInstanceMethod(mtlClass, sel);
            if (m) {
                orig_mtlReplaceRegion = method_getImplementation(m);
                method_setImplementation(m, (IMP)mod3d_mtlReplaceRegion);
            }
        }
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        g_bouclierExitActif = YES;
        [[GestionnaireMenu3D partage] construireInterface];
    });
}
