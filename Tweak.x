#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES2/glext.h>
#import <OpenGLES/ES3/gl.h>
#import <OpenGLES/ES3/glext.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Photos/Photos.h>
#import <objc/runtime.h>
#import <stdlib.h>
#import <unistd.h>

// Sécurité de compilation : garantit que GL_BGRA est toujours reconnu par le compilateur
#ifndef GL_BGRA
#define GL_BGRA 0x80E1
#endif

// Macro officielle Apple pour intercepter les fonctions C / OpenGL sans jailbreak
#define DYLD_INTERPOSE(_replacement, _replacee) \
   __attribute__((used)) static struct { const void* replacement; const void* replacee; } _interpose_##_replacee \
   __attribute__ ((section ("__DATA,__interpose"))) = { (const void*)(unsigned long)&_replacement, (const void*)(unsigned long)&_replacee };

// ============================================================================
// VARIABLES GLOBALES D'ÉTAT (PARTAGÉES ENTRE LES 6 BLOCS)
// ============================================================================
static BOOL g_moteurPret = NO;              // Devient YES après 5 secondes (Safe Boot)
static BOOL g_extractionActive = YES;       // Active/désactive la capture des textures 3D
static BOOL g_remplacementActif = YES;      // Active/désactive l'injection des textures modifiées
static BOOL g_bouclierExitActif = YES;      // Empêche le jeu de quitter tout seul (Anti-Tamper)
static BOOL g_exportGalerieAuto = NO;       // Envoi automatique vers Photos (désactivé par défaut pour ne pas saturer la galerie)

static NSInteger g_compteurTextures = 0;
static NSString *g_derniereTextureSelectionnee = nil; // Mémorise la texture choisie pour l'import depuis la Galerie

static NSMutableSet *g_texturesTraitees = nil;
static NSMutableArray *g_listeTexturesNoms = nil;
static dispatch_queue_t g_queuePack = nil;

// ============================================================================
// GESTION DES DOSSIERS LIVECONTAINER (CRÉATION AUTOMATIQUE SÉCURISÉE)
// ============================================================================
static NSString *DossierDocumentsBase(void) {
    return [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
}

// 1. Dossier où toutes les images 3D extraites sont sauvegardées en PNG
static NSString *ObtenirDossierExtrait(void) {
    NSString *chemin = [DossierDocumentsBase() stringByAppendingPathComponent:@"DLS_3D_Extrait"];
    [[NSFileManager defaultManager] createDirectoryAtPath:chemin withIntermediateDirectories:YES attributes:nil error:nil];
    return chemin;
}

// 2. Archive unique non chiffrée (ouvrable en renommant .pack en .tar)
static NSString *ObtenirCheminNouveauPack(void) {
    return [DossierDocumentsBase() stringByAppendingPathComponent:@"nouveau_models.pack"];
}

// 3. Dossier où tu places tes images modifiées pour les voir en 3D dans le jeu
static NSString *ObtenirDossierMod(void) {
    NSString *chemin = [DossierDocumentsBase() stringByAppendingPathComponent:@"DLS_3D_Mod"];
    [[NSFileManager defaultManager] createDirectoryAtPath:chemin withIntermediateDirectories:YES attributes:nil error:nil];
    return chemin;
}

// 4. Catalogue visuel HTML pour voir les noms et tailles des textures sur téléphone
static NSString *ObtenirCheminGalerieHTML(void) {
    return [ObtenirDossierExtrait() stringByAppendingPathComponent:@"galerie_3D.html"];
}

// ============================================================================
// BOUCLIER ANTI-FERMETURE (EMPÊCHE LE JEU DE QUITTER TOUT SEUL)
// ============================================================================
void bouclier_exit(int status) {
    if (g_moteurPret && g_bouclierExitActif && status != 0) {
        NSLog(@"[MOD 3D] Fermeture forcee exit(%d) bloquee par le bouclier.", status);
        return;
    }
    _exit(status);
}

void bouclier_abort(void) {
    if (g_moteurPret && g_bouclierExitActif) {
        NSLog(@"[MOD 3D] Fermeture forcee abort() bloquee par le bouclier.");
        return;
    }
    _exit(1);
}

DYLD_INTERPOSE(bouclier_exit, exit)
DYLD_INTERPOSE(bouclier_abort, abort)

// ============================================================================
// BLOC 2 : MOTEUR D'ARCHIVE (NOUVEAU_MODELS.PACK) & CATALOGUE VISUEL HTML
// ============================================================================

// Met à jour la page galerie_3D.html pour visualiser toutes les textures sur téléphone
static void MettreAJourGalerieHTML(void) {
    if (!g_listeTexturesNoms || g_listeTexturesNoms.count == 0) return;

    NSMutableString *html = [NSMutableString stringWithString:
        @"<!DOCTYPE html><html lang='fr'><head><meta charset='UTF-8'>"
        "<meta name='viewport' content='width=device-width, initial-scale=1.0'>"
        "<title>Galerie Textures 3D</title>"
        "<style>"
        "body{background:#121212;color:#fff;font-family:-apple-system,sans-serif;margin:12px;}"
        "h2{color:#00e676;font-size:18px;margin-bottom:4px;}"
        "p{color:#aaa;font-size:12px;margin-top:0;}"
        ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(140px,1fr));gap:10px;}"
        ".card{background:#1e1e1e;border:1px solid #333;border-radius:10px;padding:8px;text-align:center;}"
        ".card img{width:100%;height:110px;object-fit:contain;background:#000;border-radius:6px;}"
        ".name{font-size:10px;color:#00e676;word-break:break-all;margin-top:6px;font-weight:bold;}"
        "</style></head><body>"
        "<h2>Textures 3D Extraites</h2>"
        "<p>Copiez le nom exact de l'image pour la remplacer dans DLS_3D_Mod</p>"
        "<div class='grid'>"
    ];

    NSArray *copieListe = [g_listeTexturesNoms copy];
    for (NSString *nom in copieListe) {
        [html appendFormat:@"<div class='card'><img src='%@' loading='lazy'><div class='name'>%@</div></div>", nom, nom];
    }

    [html appendString:@"</div></body></html>"];
    [html writeToFile:ObtenirCheminGalerieHTML() atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// Ajoute silencieusement chaque fichier extrait dans Documents/DLS_3D_Extrait ET dans nouveau_models.pack
static void EnregistrerDansNouveauPack(NSString *nomFichier, NSData *donneesPNG) {
    if (!donneesPNG || donneesPNG.length == 0) return;

    dispatch_async(g_queuePack, ^{
        if (!g_texturesTraitees) g_texturesTraitees = [NSMutableSet set];
        if (!g_listeTexturesNoms) g_listeTexturesNoms = [NSMutableArray array];

        if ([g_texturesTraitees containsObject:nomFichier]) {
            return;
        }
        [g_texturesTraitees addObject:nomFichier];
        [g_listeTexturesNoms addObject:nomFichier];

        // 1. Sauvegarde en PNG clair dans Documents/DLS_3D_Extrait
        NSString *cheminPNG = [ObtenirDossierExtrait() stringByAppendingPathComponent:nomFichier];
        [donneesPNG writeToFile:cheminPNG atomically:YES];

        // 2. Empaquetage dans l'archive non chiffrée Documents/nouveau_models.pack (format TAR)
        uint8_t header[512];
        memset(header, 0, 512);

        const char *cName = [nomFichier UTF8String];
        strncpy((char *)header, cName, 99);
        snprintf((char *)(header + 100), 8, "%07o", 0644);
        snprintf((char *)(header + 108), 8, "%07o", 0);
        snprintf((char *)(header + 116), 8, "%07o", 0);
        snprintf((char *)(header + 124), 12, "%011lo", (unsigned long)donneesPNG.length);
        snprintf((char *)(header + 136), 12, "%011lo", (unsigned long)[[NSDate date] timeIntervalSince1970]);
        memset(header + 148, ' ', 8);
        header[156] = '0';

        unsigned int checksum = 0;
        for (int i = 0; i < 512; i++) {
            checksum += header[i];
        }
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

            size_t paddingLen = (512 - (donneesPNG.length % 512)) % 512;
            if (paddingLen > 0) {
                uint8_t padding[512] = {0};
                [handle writeData:[NSData dataWithBytes:padding length:paddingLen]];
            }
            [handle closeFile];
        }

        g_compteurTextures++;

        // 3. Met à jour la page galerie_3D.html toutes les 5 textures pour économiser la batterie
        if (g_compteurTextures % 5 == 0 || g_compteurTextures == 1) {
            MettreAJourGalerieHTML();
        }
    });
}

// Convertit les pixels bruts OpenGL (RGBA ou BGRA) en PNG propre en arrière-plan
static void ConvertirPixelsEnPNG(GLsizei width, GLsizei height, GLenum format, const GLvoid *pixels, NSString *nomFichier) {
    size_t tailleOctets = (size_t)width * (size_t)height * 4;
    NSData *copiePixels = [NSData dataWithBytes:pixels length:tailleOctets];
    BOOL estBGRA = (format == GL_BGRA);

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
        CGBitmapInfo bitmapInfo = estBGRA 
            ? (kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst) 
            : (kCGBitmapByteOrderDefault | kCGImageAlphaPremultipliedLast);

        CGContextRef context = CGBitmapContextCreate((void *)copiePixels.bytes, width, height, 8, width * 4, colorSpace, bitmapInfo);
        
        if (context) {
            CGImageRef cgImage = CGBitmapContextCreateImage(context);
            if (cgImage) {
                UIImage *image = [UIImage imageWithCGImage:cgImage];
                NSData *pngData = UIImagePNGRepresentation(image);
                if (pngData) {
                    EnregistrerDansNouveauPack(nomFichier, pngData);
                }
                CGImageRelease(cgImage);
            }
            CGContextRelease(context);
        }
        CGColorSpaceRelease(colorSpace);
    });
}

// ============================================================================
// BLOC 3 : PONT DIRECT AVEC LA GALERIE PHOTOS IPHONE (EXPORT & IMPORT)
// ============================================================================

// 1. Sauvegarde toutes les images extraites dans l'application Photos de l'iPhone
static void ExporterToutVersGaleriePhotos(void) {
    NSString *dossier = ObtenirDossierExtrait();
    NSArray *fichiers = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dossier error:nil];
    if (fichiers.count == 0) return;

    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus status) {
        if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
            for (NSString *nom in fichiers) {
                if ([nom.lowercaseString hasSuffix:@".png"]) {
                    NSString *chemin = [dossier stringByAppendingPathComponent:nom];
                    UIImage *img = [UIImage imageWithContentsOfFile:chemin];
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

// 2. Contrôleur pour choisir une image retouchée depuis ta Galerie Photos
@interface SelecteurGalerie3D : NSObject <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
+ (instancetype)partage;
- (void)ouvrirGaleriePourTexture:(NSString *)nomCible;
@end

@implementation SelecteurGalerie3D

+ (instancetype)partage {
    static SelecteurGalerie3D *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[SelecteurGalerie3D alloc] init];
    });
    return instance;
}

- (void)ouvrirGaleriePourTexture:(NSString *)nomCible {
    if (!nomCible || nomCible.length == 0) return;
    g_derniereTextureSelectionnee = [nomCible copy];

    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *rootVC = nil;
        for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive) {
                for (UIWindow *w in scene.windows) {
                    if (w.isKeyWindow && w.rootViewController) {
                        rootVC = w.rootViewController;
                        break;
                    }
                }
            }
        }
        if (!rootVC) return;

        while (rootVC.presentedViewController) {
            rootVC = rootVC.presentedViewController;
        }

        UIImagePickerController *picker = [[UIImagePickerController alloc] init];
        picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        picker.delegate = self;
        picker.allowsEditing = NO;
        [rootVC presentViewController:picker animated:YES completion:nil];
    });
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info {
    UIImage *imageChoisie = info[UIImagePickerControllerOriginalImage];
    if (imageChoisie && g_derniereTextureSelectionnee) {
        NSData *pngData = UIImagePNGRepresentation(imageChoisie);
        if (pngData) {
            NSString *cheminDestination = [ObtenirDossierMod() stringByAppendingPathComponent:g_derniereTextureSelectionnee];
            [pngData writeToFile:cheminDestination atomically:YES];
        }
    }
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

@end

// ============================================================================
// BLOC 4 : MOTEUR 3D OPENGL ES (CAPTURE + AUTO-RESIZE + REMPLACEMENT UIKIT)
// ============================================================================

// Génère un identifiant unique et stable pour chaque texture 3D
static NSString *CalculerNomTexture(GLsizei width, GLsizei height, const GLvoid *pixels) {
    uint32_t signature = 2166136261u;
    const uint8_t *bytes = (const uint8_t *)pixels;
    size_t totalBytes = (size_t)width * (size_t)height * 4;
    size_t pas = totalBytes > 1024 ? (totalBytes / 256) : 4;

    for (size_t i = 0; i < totalBytes; i += pas) {
        signature ^= bytes[i];
        signature *= 16777619u;
    }
    return [NSString stringWithFormat:@"tex_%dx%d_%u.png", width, height, signature];
}

// Redimensionne automatiquement ton image modifiée (Auto-Resize) pour éviter tout crash OpenGL
static void *PreparerPixelsModifies(NSString *cheminMod, GLsizei width, GLsizei height, GLenum format) {
    UIImage *imgMod = [UIImage imageWithContentsOfFile:cheminMod];
    if (!imgMod || !imgMod.CGImage) return NULL;

    size_t tailleOctets = (size_t)width * (size_t)height * 4;
    void *bufferPixels = calloc(tailleOctets, 1);
    if (!bufferPixels) return NULL;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    BOOL estBGRA = (format == GL_BGRA);
    CGBitmapInfo bitmapInfo = estBGRA
        ? (kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst)
        : (kCGBitmapByteOrderDefault | kCGImageAlphaPremultipliedLast);

    CGContextRef context = CGBitmapContextCreate(bufferPixels, width, height, 8, width * 4, colorSpace, bitmapInfo);
    if (context) {
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        CGContextDrawImage(context, CGRectMake(0, 0, width, height), imgMod.CGImage);
        CGContextRelease(context);
    } else {
        free(bufferPixels);
        bufferPixels = NULL;
    }
    CGColorSpaceRelease(colorSpace);
    return bufferPixels;
}

// 1. Hook principal : glTexImage2D (textures complètes)
void mod3d_glTexImage2D(GLenum target, GLint level, GLint internalformat, GLsizei width, GLsizei height, GLint border, GLenum format, GLenum type, const GLvoid *pixels) {
    if (g_moteurPret && pixels != NULL && level == 0 && (format == GL_RGBA || format == GL_BGRA) && type == GL_UNSIGNED_BYTE && width >= 64 && height >= 64) {
        NSString *nomTexture = CalculerNomTexture(width, height, pixels);

        // A. Remplacement en direct si activé
        if (g_remplacementActif) {
            NSString *cheminMod = [ObtenirDossierMod() stringByAppendingPathComponent:nomTexture];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cheminMod]) {
                void *nouveauxPixels = PreparerPixelsModifies(cheminMod, width, height, format);
                if (nouveauxPixels) {
                    glTexImage2D(target, level, internalformat, width, height, border, format, type, nouveauxPixels);
                    free(nouveauxPixels);
                    return;
                }
            }
        }

        // B. Extraction silencieuse vers nouveau_models.pack si activée
        if (g_extractionActive) {
            ConvertirPixelsEnPNG(width, height, format, pixels, nomTexture);
        }
    }

    glTexImage2D(target, level, internalformat, width, height, border, format, type, pixels);
}

// 2. Hook secondaire : glTexSubImage2D (textures mises à jour dynamiquement en match)
void mod3d_glTexSubImage2D(GLenum target, GLint level, GLint xoffset, GLint yoffset, GLsizei width, GLsizei height, GLenum format, GLenum type, const GLvoid *pixels) {
    if (g_moteurPret && pixels != NULL && level == 0 && (format == GL_RGBA || format == GL_BGRA) && type == GL_UNSIGNED_BYTE && width >= 64 && height >= 64) {
        NSString *nomTexture = CalculerNomTexture(width, height, pixels);

        if (g_remplacementActif) {
            NSString *cheminMod = [ObtenirDossierMod() stringByAppendingPathComponent:nomTexture];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cheminMod]) {
                void *nouveauxPixels = PreparerPixelsModifies(cheminMod, width, height, format);
                if (nouveauxPixels) {
                    glTexSubImage2D(target, level, xoffset, yoffset, width, height, format, type, nouveauxPixels);
                    free(nouveauxPixels);
                    return;
                }
            }
        }

        if (g_extractionActive) {
            ConvertirPixelsEnPNG(width, height, format, pixels, nomTexture);
        }
    }

    glTexSubImage2D(target, level, xoffset, yoffset, width, height, format, type, pixels);
}

DYLD_INTERPOSE(mod3d_glTexImage2D, glTexImage2D)
DYLD_INTERPOSE(mod3d_glTexSubImage2D, glTexSubImage2D)

// 3. Hook Interface 2D (UIImage) pour changer aussi les logos et icônes du menu
@implementation UIImage (Mod3DInterface)
+ (UIImage *)mod3d_imageNamed:(NSString *)name {
    if (g_moteurPret && g_remplacementActif && name.length > 0) {
        NSString *nomFichier = [name hasSuffix:@".png"] ? name : [name stringByAppendingString:@".png"];
        NSString *cheminMod = [ObtenirDossierMod() stringByAppendingPathComponent:nomFichier];
        if ([[NSFileManager defaultManager] fileExistsAtPath:cheminMod]) {
            UIImage *imgCustom = [UIImage imageWithContentsOfFile:cheminMod];
            if (imgCustom) return imgCustom;
        }
    }
    return [self mod3d_imageNamed:name];
}
@end
// ============================================================================
// BLOC 5 : INTERFACE FLOTTANTE NON-BLOQUANTE (APPARAÎTRE / DISPARAÎTRE)
// ============================================================================

// Fenêtre transparente qui laisse passer tous les clics vers le jeu en dehors du menu
@interface FenetrePassthrough3D : UIWindow
@end

@implementation FenetrePassthrough3D
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hitView = [super hitTest:point withEvent:event];
    if (hitView == self || hitView == self.rootViewController.view) {
        return nil; // Laisse passer le toucher vers le jeu !
    }
    return hitView;
}
@end

@interface GestionnaireMenu3D : NSObject
@property (nonatomic, strong) FenetrePassthrough3D *fenetreOverlay;
@property (nonatomic, strong) UIButton *bulleFlottante;
@property (nonatomic, strong) UIView *panneauMenu;
@property (nonatomic, strong) UILabel *labelCompteur;
@property (nonatomic, strong) UISwitch *switchExtraction;
@property (nonatomic, strong) UISwitch *switchRemplacement;
@property (nonatomic, strong) NSTimer *timerMiseAJour;
+ (instancetype)partage;
- (void)construireInterface;
@end

@implementation GestionnaireMenu3D

+ (instancetype)partage {
    static GestionnaireMenu3D *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[GestionnaireMenu3D alloc] init];
    });
    return instance;
}

- (void)construireInterface {
    if (self.fenetreOverlay) return;

    UIWindowScene *sceneActive = nil;
    for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive) {
            sceneActive = scene;
            break;
        }
    }

    if (sceneActive) {
        self.fenetreOverlay = [[FenetrePassthrough3D alloc] initWithWindowScene:sceneActive];
    } else {
        self.fenetreOverlay = [[FenetrePassthrough3D alloc] initWithFrame:[UIScreen mainScreen].bounds];
    }

    self.fenetreOverlay.windowLevel = UIWindowLevelAlert + 100;
    self.fenetreOverlay.backgroundColor = [UIColor clearColor];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor clearColor];
    self.fenetreOverlay.rootViewController = vc;
    self.fenetreOverlay.hidden = NO;

    // 1. Bulle flottante déplaçable au doigt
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

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(deplacerBulle:)];
    [self.bulleFlottante addGestureRecognizer:pan];
    [vc.view addSubview:self.bulleFlottante];

    // 2. Geste secret (Triple-tap à 3 doigts sur le jeu) pour faire apparaître/disparaître la bulle
    UITapGestureRecognizer *tripleTap3Doigts = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(basculerVisibiliteBulle)];
    tripleTap3Doigts.numberOfTapsRequired = 3;
    tripleTap3Doigts.numberOfTouchesRequired = 3;
    tripleTap3Doigts.cancelsTouchesInView = NO; // Ne bloque pas le jeu
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *fenetreJeu = [UIApplication sharedApplication].windows.firstObject;
        [fenetreJeu addGestureRecognizer:tripleTap3Doigts];
    });

    // 3. Panneau de contrôle compact (Carbon Black)
    CGFloat largeurMenu = 280;
    CGFloat hauteurMenu = 350;
    CGRect ecran = [UIScreen mainScreen].bounds;
    self.panneauMenu = [[UIView alloc] initWithFrame:CGRectMake((ecran.size.width - largeurMenu)/2, (ecran.size.height - hauteurMenu)/2, largeurMenu, hauteurMenu)];
    self.panneauMenu.backgroundColor = [UIColor colorWithRed:0.09 green:0.09 blue:0.11 alpha:0.95];
    self.panneauMenu.layer.cornerRadius = 16;
    self.panneauMenu.layer.borderWidth = 1.5;
    self.panneauMenu.layer.borderColor = [UIColor colorWithRed:0.0 green:0.90 blue:0.46 alpha:0.8].CGColor;
    self.panneauMenu.hidden = YES;
    [vc.view addSubview:self.panneauMenu];

    // Titre & Bouton Fermer (X)
    UILabel *titre = [[UILabel alloc] initWithFrame:CGRectMake(15, 12, 200, 24)];
    titre.text = @"MOD 3D & PACK STUDIO";
    titre.textColor = [UIColor colorWithRed:0.0 green:0.90 blue:0.46 alpha:1.0];
    titre.font = [UIFont boldSystemFontOfSize:14];
    [self.panneauMenu addSubview:titre];

    UIButton *btnFermer = [UIButton buttonWithType:UIButtonTypeSystem];
    btnFermer.frame = CGRectMake(largeurMenu - 40, 10, 28, 28);
    [btnFermer setTitle:@"✕" forState:UIControlStateNormal];
    [btnFermer setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btnFermer.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [btnFermer addTarget:self action:@selector(basculerPanneau) forControlEvents:UIControlEventTouchUpInside];
    [self.panneauMenu addSubview:btnFermer];

    // Compteur en direct
    self.labelCompteur = [[UILabel alloc] initWithFrame:CGRectMake(15, 40, largeurMenu - 30, 20)];
    self.labelCompteur.text = @"Textures 3D extraites : 0";
    self.labelCompteur.textColor = [UIColor lightGrayColor];
    self.labelCompteur.font = [UIFont systemFontOfSize:12];
    [self.panneauMenu addSubview:self.labelCompteur];

    // Switch 1 : Extraction + nouveau_models.pack
    UILabel *lblExt = [[UILabel alloc] initWithFrame:CGRectMake(15, 72, 180, 24)];
    lblExt.text = @"Extraction & .pack";
    lblExt.textColor = [UIColor whiteColor];
    lblExt.font = [UIFont systemFontOfSize:13];
    [self.panneauMenu addSubview:lblExt];

    self.switchExtraction = [[UISwitch alloc] initWithFrame:CGRectMake(largeurMenu - 65, 68, 50, 30)];
    self.switchExtraction.on = g_extractionActive;
    self.switchExtraction.onTintColor = [UIColor colorWithRed:0.0 green:0.80 blue:0.40 alpha:1.0];
    [self.switchExtraction addTarget:self action:@selector(changerExtraction:) forControlEvents:UIControlEventValueChanged];
    [self.panneauMenu addSubview:self.switchExtraction];

    // Switch 2 : Remplacement 3D en direct
    UILabel *lblRemp = [[UILabel alloc] initWithFrame:CGRectMake(15, 112, 180, 24)];
    lblRemp.text = @"Activer Mods 3D";
    lblRemp.textColor = [UIColor whiteColor];
    lblRemp.font = [UIFont systemFontOfSize:13];
    [self.panneauMenu addSubview:lblRemp];

    self.switchRemplacement = [[UISwitch alloc] initWithFrame:CGRectMake(largeurMenu - 65, 108, 50, 30)];
    self.switchRemplacement.on = g_remplacementActif;
    self.switchRemplacement.onTintColor = [UIColor colorWithRed:0.0 green:0.80 blue:0.40 alpha:1.0];
    [self.switchRemplacement addTarget:self action:@selector(changerRemplacement:) forControlEvents:UIControlEventValueChanged];
    [self.panneauMenu addSubview:self.switchRemplacement];

    // Bouton 1 : Exporter vers Galerie Photos iPhone
    UIButton *btnExportPhotos = [self creerBoutonAction:@"Sauvegarder dans Galerie Photos" y:155 couleur:[UIColor colorWithRed:0.15 green:0.45 blue:0.85 alpha:1.0] action:@selector(actionExporterPhotos)];
    [self.panneauMenu addSubview:btnExportPhotos];

    // Bouton 2 : Importer depuis Galerie Photos iPhone
    UIButton *btnImportPhotos = [self creerBoutonAction:@"Importer image depuis Galerie" y:198 couleur:[UIColor colorWithRed:0.0 green:0.65 blue:0.35 alpha:1.0] action:@selector(actionImporterDepuisGalerie)];
    [self.panneauMenu addSubview:btnImportPhotos];

    // Bouton 3 : Vider le cache
    UIButton *btnVider = [self creerBoutonAction:@"Vider le cache d'extraction" y:241 couleur:[UIColor colorWithRed:0.75 green:0.20 blue:0.20 alpha:1.0] action:@selector(actionViderCache)];
    [self.panneauMenu addSubview:btnVider];

    // Bouton 4 : Masquer complètement la bulle (Triple-tap 3 doigts pour revoir)
    UIButton *btnMasquer = [self creerBoutonAction:@"Masquer bulle (3 doigts x3 = revoir)" y:288 couleur:[UIColor darkGrayColor] action:@selector(basculerVisibiliteBulle)];
    [self.panneauMenu addSubview:btnMasquer];

    // Actualisation du compteur toutes les 1.5 secondes
    self.timerMiseAJour = [NSTimer scheduledTimerWithTimeInterval:1.5 target:self selector:@selector(actualiserCompteur) userInfo:nil repeats:YES];
}

- (UIButton *)creerBoutonAction:(NSString *)titre y:(CGFloat)y couleur:(UIColor *)couleur action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = CGRectMake(15, y, 250, 36);
    btn.backgroundColor = couleur;
    btn.layer.cornerRadius = 8;
    [btn setTitle:titre forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)deplacerBulle:(UIPanGestureRecognizer *)pan {
    CGPoint translation = [pan translationInView:self.fenetreOverlay.rootViewController.view];
    CGPoint centre = self.bulleFlottante.center;
    centre.x += translation.x;
    centre.y += translation.y;
    self.bulleFlottante.center = centre;
    [pan setTranslation:CGPointZero inView:self.fenetreOverlay.rootViewController.view];
}

- (void)basculerPanneau {
    self.panneauMenu.hidden = !self.panneauMenu.hidden;
}

- (void)basculerVisibiliteBulle {
    BOOL cacher = !self.bulleFlottante.hidden;
    self.bulleFlottante.hidden = cacher;
    if (cacher) {
        self.panneauMenu.hidden = YES;
    }
}

- (void)changerExtraction:(UISwitch *)sender {
    g_extractionActive = sender.isOn;
}

- (void)changerRemplacement:(UISwitch *)sender {
    g_remplacementActif = sender.isOn;
}

- (void)actualiserCompteur {
    self.labelCompteur.text = [NSString stringWithFormat:@"Textures 3D extraites : %ld", (long)g_compteurTextures];
}

- (void)actionExporterPhotos {
    ExporterToutVersGaleriePhotos();
    self.labelCompteur.text = @"Exportation vers Photos lancee !";
}

- (void)actionImporterDepuisGalerie {
    self.panneauMenu.hidden = YES;
    UIAlertController *alerte = [UIAlertController alertControllerWithTitle:@"Remplacer une texture 3D"
                                                                   message:@"Entrez le nom exact de la texture (ex: tex_512x512_12345.png) visible dans galerie_3D.html :"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alerte addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"tex_512x512_...png";
        if (g_listeTexturesNoms.count > 0) {
            textField.text = [g_listeTexturesNoms lastObject];
        }
    }];
    [alerte addAction:[UIAlertAction actionWithTitle:@"Annuler" style:UIAlertActionStyleCancel handler:nil]];
    [alerte addAction:[UIAlertAction actionWithTitle:@"Choisir dans Galerie" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *nomSaisi = alerte.textFields.firstObject.text;
        if (nomSaisi.length > 0) {
            [[SelecteurGalerie3D partage] ouvrirGaleriePourTexture:nomSaisi];
        }
    }]];
    [self.fenetreOverlay.rootViewController presentViewController:alerte animated:YES completion:nil];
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
// BLOC 6 : POINT D'ENTRÉE SÉCURISÉ (SAFE BOOT 5 SECONDES) & HOOK UIIMAGE
// ============================================================================

__attribute__((constructor))
static void InitialiserMod3DComplet(void) {
    // 1. Préparation de la file d'attente en arrière-plan et des dossiers LiveContainer
    g_queuePack = dispatch_queue_create("com.mod3d.packbuilder", DISPATCH_QUEUE_SERIAL);
    ObtenirDossierExtrait();
    ObtenirDossierMod();

    // 2. Activation de l'interception des images d'interface (UIImage)
    Method origImg = class_getClassMethod([UIImage class], @selector(imageNamed:));
    Method modImg = class_getClassMethod([UIImage class], @selector(mod3d_imageNamed:));
    if (origImg && modImg) {
        method_exchangeImplementations(origImg, modImg);
    }

    // 3. Démarrage différé (Safe Boot de 5 secondes) pour éviter tout crash anti-tamper au lancement
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        g_moteurPret = YES;
        [[GestionnaireMenu3D partage] construireInterface];
    });
}
