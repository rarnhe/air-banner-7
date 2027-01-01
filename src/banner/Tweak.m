#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import <objc/runtime.h>
#include <substrate.h>
#include <notify.h>
#include <sys/stat.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <time.h>

#include "banner_core.h"

static NSString *const kBannerBundleID = @"com.local.airbanner7";
static NSString *const kAppBundlePath = @"/Applications/AirBanner7.app";
static NSString *const kDefaultBannerDir = @"/var/mobile/Library/AirBanner7";
static const char *kNotifyToggle = "com.local.airbanner7.toggle";
static const char *kNotifyStateSync = "com.local.airbanner7.state";
static int gToggleWatchToken = NOTIFY_TOKEN_INVALID;
static BOOL gEnabled = NO;
static CFAbsoluteTime gLastToggleAt = 0;

static UIImage *(*orig_SBApplicationIcon_generateIconImage)(id, SEL, int) = NULL;
static void (*orig_SBApplicationIcon_launchFromLocation)(id, SEL, int) = NULL;
static void (*orig_SBApplicationIcon_launchFromLocationContext)(id, SEL, int, id) = NULL;
static id (*orig_SBApplicationIcon_badgeNumberOrString)(id, SEL) = NULL;
static BOOL (*orig_SBApplicationIcon_allowsUninstall)(id, SEL) = NULL;
static BOOL (*orig_SBLeafIcon_allowsUninstall)(id, SEL) = NULL;
static BOOL (*orig_SBIcon_allowsUninstall)(id, SEL) = NULL;
static BOOL (*orig_SBApplication_iconAllowsUninstall)(id, SEL, id) = NULL;
static void (*orig_SBIconView_updateCloseBoxAnimated)(id, SEL, BOOL) = NULL;
static void (*orig_SBIconController_iconTapped)(id, SEL, id) = NULL;
static void (*orig_SBIconController_launchIcon)(id, SEL, id) = NULL;
static void (*orig_SBUIController_activateApplicationAnimated)(id, SEL, id) = NULL;


/* Bottom banner hijack state */
static ab7_banner_config_t gBannerConfig;
static ab7_banner_phase_t gBannerPhase = AB7_BANNER_PHASE_IDLE;
static BOOL gBannerAnimating = NO;
static BOOL gBannerDragging = NO;
static BOOL gInBannerUpdate = NO;
static BOOL gLoggedBannerHierarchy = NO;
static __weak UIView *gActiveBannerContainerView = nil;
static __weak UIView *gActiveBannerView = nil;
static __weak UIViewController *gActiveBannerViewController = nil;
static BOOL gKeyboardObserversInstalled = NO;

static void (*orig_SBBannerContainerView_layoutSubviews)(id, SEL) = NULL;
static void (*orig_SBBannerContainerView_handlePanGesture)(id, SEL, id) = NULL;
static void (*orig_SBBannerContainerView_handlePan)(id, SEL, id) = NULL;
static void (*orig_SBBannerContainerVC_viewDidLoad)(id, SEL) = NULL;
static void (*orig_SBBannerContainerVC_viewWillAppear)(id, SEL, BOOL) = NULL;
static void (*orig_SBBannerContainerVC_viewDidAppear)(id, SEL, BOOL) = NULL;
static void (*orig_SBBannerContainerVC_viewDidLayoutSubviews)(id, SEL) = NULL;
static void (*orig_SBBannerContainerVC_willAnimateRotation)(id, SEL, UIInterfaceOrientation, NSTimeInterval) = NULL;
static void (*orig_SBBannerContainerVC_handleBannerPan)(id, SEL, id) = NULL;
static void (*orig_SBBannerContainerVC_handlePan)(id, SEL, id) = NULL;
static void (*orig_SBBannerContainerVC_presentBannerView)(id, SEL, id, id) = NULL;
static void (*orig_SBBannerContainerVC_dismissBannerWithReason)(id, SEL, NSInteger, id) = NULL;
static void (*orig_SBBannerContainerVC_tryToDismiss)(id, SEL, BOOL, NSInteger) = NULL;

/* iOS 7 SpringBoard banner hooks (SBBannerController / SBBannerContextView) */
static void (*orig_SBBannerContextView_setFrame)(id, SEL, CGRect) = NULL;
static void (*orig_SBBannerContextView_setCenter)(id, SEL, CGPoint) = NULL;
static void (*orig_SBBannerContextView_layoutSubviews)(id, SEL) = NULL;
static void (*orig_SBBannerContextView_didMoveToWindow)(id, SEL) = NULL;

static CGRect (*orig_SBBannerController_bannerFrameForOrientation)(id, SEL, long long) = NULL;
static void (*orig_SBBannerController_presentBannerForContext)(id, SEL, id, long long) = NULL;
static void (*orig_SBBannerController_performTransition)(id, SEL, long long, BOOL, id, long long, id) = NULL;
static void (*orig_SBBannerController_dismissBannerWithAnimation)(id, SEL, BOOL, long long, BOOL, id) = NULL;
static void (*orig_SBBannerController_tearDownViewWithReason)(id, SEL, long long) = NULL;
static void (*orig_SBBannerController_handleBannerPanGesture)(id, SEL, id) = NULL;

static ab7_banner_store_t gBannerStore;
static BOOL gBannerJsonLoadedOnce = NO;
static BOOL gBannerJsonAttempted = NO;
static time_t gBannerJsonMtime = 0;
static BOOL gActiveBannerMatchesApp = NO;

static void (*orig_SBDefaultBannerTextView_setPrimaryText)(id, SEL, id) = NULL;
static void (*orig_SBDefaultBannerTextView_setSecondaryText)(id, SEL, id) = NULL;
static void (*orig_SBDefaultBannerTextView_setSecondaryTextItalic)(id, SEL, id, BOOL) = NULL;
static id (*orig_SBDefaultBannerTextView_primaryAttributedString)(id, SEL) = NULL;
static void (*orig_SBDefaultBannerTextView_layoutSubviews)(id, SEL) = NULL;

static void (*orig_SBDefaultBannerView_didMoveToWindow)(id, SEL) = NULL;
static void (*orig_SBDefaultBannerView_layoutSubviews)(id, SEL) = NULL;

static NSString *GetBannerDirPath(void) {
    return kDefaultBannerDir;
}

static NSString *GetStateFilePath(void) {
    return [GetBannerDirPath() stringByAppendingPathComponent:@"state"];
}

static NSString *GetBannerLogPath(void) {
    return [GetBannerDirPath() stringByAppendingPathComponent:@"banner.log"];
}

static NSString *GetBannerJsonPath(void) {
    return [GetBannerDirPath() stringByAppendingPathComponent:@"banner.json"];
}

static double ClampBannerRatio(double r) {
    if (!(r >= 0.0)) {
        return (r < 0.0) ? 0.0 : AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO;
    }
    if (r > 1.0) {
        return 1.0;
    }
    return r;
}

static void ParseBannerDefaultsDictInto(NSDictionary *entry, ab7_banner_defaults_t *defaults) {
    if (!entry || !defaults) return;
    ab7_banner_defaults_init(defaults);

    id ratioVal = entry[@"top_offset_ratio"];
    if ([ratioVal respondsToSelector:@selector(doubleValue)]) {
        defaults->top_offset_ratio = ClampBannerRatio([ratioVal doubleValue]);
    }
    id titleVal = entry[@"show_title"] ?: entry[@"title"];
    if ([titleVal respondsToSelector:@selector(boolValue)]) {
        defaults->show_title = [titleVal boolValue] ? true : false;
    } else if ([titleVal respondsToSelector:@selector(doubleValue)]) {
        defaults->show_title = ([titleVal doubleValue] != 0.0);
    }
    id fontSize = entry[@"font_size"];
    if ([fontSize respondsToSelector:@selector(doubleValue)]) {
        double fs = [fontSize doubleValue];
        if (fs >= 0.0) {
            defaults->font_size = fs;
        }
    }
    id fontName = entry[@"font_name"];
    if ([fontName isKindOfClass:[NSString class]]) {
        snprintf(defaults->font_name, sizeof(defaults->font_name), "%s", [(NSString *)fontName UTF8String] ?: "");
    } else if ([fontName respondsToSelector:@selector(stringValue)]) {
        snprintf(defaults->font_name, sizeof(defaults->font_name), "%s", [[fontName stringValue] UTF8String] ?: "");
    }
}

static void ParseBannerOverrideDictInto(NSDictionary *entry, NSString *appName, ab7_banner_app_override_t *ov) {
    if (!entry || !ov) return;
    memset(ov, 0, sizeof(*ov));
    snprintf(ov->app_name, sizeof(ov->app_name), "%s", [appName UTF8String] ?: "");

    id ratioVal = entry[@"top_offset_ratio"];
    if (ratioVal != nil && [ratioVal respondsToSelector:@selector(doubleValue)]) {
        ov->field_mask |= AB7_BANNER_FIELD_TOP_OFFSET_RATIO;
        ov->top_offset_ratio = ClampBannerRatio([ratioVal doubleValue]);
    }
    id titleVal = entry[@"show_title"] ?: entry[@"title"];
    if (titleVal != nil) {
        if ([titleVal respondsToSelector:@selector(boolValue)]) {
            ov->field_mask |= AB7_BANNER_FIELD_SHOW_TITLE;
            ov->show_title = [titleVal boolValue] ? true : false;
        } else if ([titleVal respondsToSelector:@selector(doubleValue)]) {
            ov->field_mask |= AB7_BANNER_FIELD_SHOW_TITLE;
            ov->show_title = ([titleVal doubleValue] != 0.0);
        }
    }
    id fontSize = entry[@"font_size"];
    if (fontSize != nil && [fontSize respondsToSelector:@selector(doubleValue)]) {
        double fs = [fontSize doubleValue];
        if (fs >= 0.0) {
            ov->field_mask |= AB7_BANNER_FIELD_FONT_SIZE;
            ov->font_size = fs;
        }
    }
    id fontName = entry[@"font_name"];
    if (fontName != nil) {
        if ([fontName isKindOfClass:[NSString class]]) {
            ov->field_mask |= AB7_BANNER_FIELD_FONT_NAME;
            snprintf(ov->font_name, sizeof(ov->font_name), "%s", [(NSString *)fontName UTF8String] ?: "");
        } else if ([fontName respondsToSelector:@selector(stringValue)]) {
            ov->field_mask |= AB7_BANNER_FIELD_FONT_NAME;
            snprintf(ov->font_name, sizeof(ov->font_name), "%s", [[fontName stringValue] UTF8String] ?: "");
        }
    }
}

static void TweakAppendLog(NSString *line);

static void ReloadBannerConfigFromDiskIfChanged(void) {
    NSString *jsonPath = GetBannerJsonPath();
    struct stat st;
    if (stat([jsonPath UTF8String], &st) != 0) {
        if (gBannerJsonLoadedOnce || gBannerJsonAttempted) {
            ab7_banner_store_init_defaults(&gBannerStore);
            double kb = gBannerConfig.keyboard_height;
            ab7_banner_config_init(&gBannerConfig);
            gBannerConfig.keyboard_height = kb;
            gBannerJsonLoadedOnce = NO;
            gBannerJsonAttempted = NO;
            gBannerJsonMtime = 0;
        }
        return;
    }
    if (gBannerJsonAttempted && st.st_mtime == gBannerJsonMtime) {
        return;
    }

    NSError *readErr = nil;
    NSData *data = [NSData dataWithContentsOfFile:jsonPath options:0 error:&readErr];
    if (!data) {
        TweakAppendLog([NSString stringWithFormat:@"Failed to read banner.json at %@ (%@); keeping previous config",
                        jsonPath, readErr.localizedDescription ?: @"unknown error"]);
        gBannerJsonAttempted = YES;
        gBannerJsonMtime = st.st_mtime;
        return;
    }

    NSError *jsonErr = nil;
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr];
    if (jsonErr || ![parsed isKindOfClass:[NSDictionary class]]) {
        TweakAppendLog([NSString stringWithFormat:@"Invalid banner.json at %@ (%@); keeping previous config",
                        jsonPath, jsonErr.localizedDescription ?: @"root is not a JSON object"]);
        gBannerJsonAttempted = YES;
        gBannerJsonMtime = st.st_mtime;
        return;
    }

    NSDictionary *dict = (NSDictionary *)parsed;
    ab7_banner_store_t newStore;
    ab7_banner_store_init_defaults(&newStore);

    id bannerObj = dict[@"banner"];
    if ([bannerObj isKindOfClass:[NSDictionary class]]) {
        ParseBannerDefaultsDictInto((NSDictionary *)bannerObj, &newStore.banner);
    }
    id appsObj = dict[@"apps"];
    if ([appsObj isKindOfClass:[NSDictionary class]]) {
        newStore.count = 0;
        NSDictionary *appsDict = (NSDictionary *)appsObj;
        for (id key in appsDict) {
            id val = appsDict[key];
            if ([key isKindOfClass:[NSString class]] && [val isKindOfClass:[NSDictionary class]]) {
                if (newStore.count < AB7_BANNER_MAX_APPS) {
                    ParseBannerOverrideDictInto((NSDictionary *)val, (NSString *)key, &newStore.apps[newStore.count]);
                    if (newStore.apps[newStore.count].app_name[0] != '\0') {
                        newStore.count++;
                    }
                }
            }
        }
    }

    gBannerStore = newStore;
    gBannerJsonLoadedOnce = YES;
    gBannerJsonAttempted = YES;
    gBannerJsonMtime = st.st_mtime;
}

static NSString *ExtractSectionIDFromBannerContext(id context) {
    if (!context) return nil;
    id item = nil;
    SEL itemSel = NSSelectorFromString(@"item");
    if ([context respondsToSelector:itemSel]) {
        item = ((id (*)(id, SEL))[context methodForSelector:itemSel])(context, itemSel);
    }
    if (!item) {
        Ivar itemIvar = class_getInstanceVariable(object_getClass(context), "_item");
        if (itemIvar) item = object_getIvar(context, itemIvar);
    }
    if (!item) return nil;

    id bulletin = nil;
    SEL seedSel = NSSelectorFromString(@"seedBulletin");
    if ([item respondsToSelector:seedSel]) {
        bulletin = ((id (*)(id, SEL))[item methodForSelector:seedSel])(item, seedSel);
    }
    if (!bulletin) {
        Ivar seedIvar = class_getInstanceVariable(object_getClass(item), "_seedBulletin");
        if (seedIvar) bulletin = object_getIvar(item, seedIvar);
    }
    if (bulletin) {
        SEL secSel = NSSelectorFromString(@"sectionID");
        if ([bulletin respondsToSelector:secSel]) {
            id sec = ((id (*)(id, SEL))[bulletin methodForSelector:secSel])(bulletin, secSel);
            if ([sec isKindOfClass:[NSString class]] && [(NSString *)sec length] > 0) {
                return (NSString *)sec;
            }
        }
        Ivar secIvar = class_getInstanceVariable(object_getClass(bulletin), "_sectionID");
        if (secIvar) {
            id sec = object_getIvar(bulletin, secIvar);
            if ([sec isKindOfClass:[NSString class]] && [(NSString *)sec length] > 0) {
                return (NSString *)sec;
            }
        }
    }
    SEL appNameSel = NSSelectorFromString(@"_appName");
    if ([item respondsToSelector:appNameSel]) {
        id app = ((id (*)(id, SEL))[item methodForSelector:appNameSel])(item, appNameSel);
        if ([app isKindOfClass:[NSString class]] && [(NSString *)app length] > 0) {
            return (NSString *)app;
        }
    }
    return nil;
}

static BOOL IsBannerContextMatchingApp(id context) {
    if (!gEnabled) return NO;
    ReloadBannerConfigFromDiskIfChanged();
    if (!context) {
        return gActiveBannerMatchesApp;
    }
    NSString *secID = ExtractSectionIDFromBannerContext(context);
    double savedKb = gBannerConfig.keyboard_height;
    if (!ab7_banner_store_resolve(&gBannerStore, [secID UTF8String], &gBannerConfig)) {
        gBannerConfig.keyboard_height = savedKb;
        return NO;
    }
    gBannerConfig.keyboard_height = savedKb;
    return YES;
}

static id FindBannerContextInViewHierarchy(UIView *view) {
    SEL ctxSel = NSSelectorFromString(@"bannerContext");
    for (UIView *cur = view; cur != nil; cur = cur.superview) {
        if ([cur respondsToSelector:ctxSel]) {
            id ctx = ((id (*)(id, SEL))[cur methodForSelector:ctxSel])(cur, ctxSel);
            if (ctx) return ctx;
        }
        Ivar ctxIvar = class_getInstanceVariable(object_getClass(cur), "_context");
        if (ctxIvar) {
            id ctx = object_getIvar(cur, ctxIvar);
            if (ctx) return ctx;
        }
    }
    return nil;
}

static BOOL IsBannerViewMatchingApp(UIView *view) {
    if (!gEnabled) return NO;
    ReloadBannerConfigFromDiskIfChanged();
    id ctx = FindBannerContextInViewHierarchy(view);
    if (ctx) {
        return IsBannerContextMatchingApp(ctx);
    }
    return gActiveBannerMatchesApp;
}

static void TweakAppendLog(NSString *msg) {
    if (!msg) return;
    FILE *fp = fopen([GetBannerLogPath() UTF8String], "a");
    if (!fp) return;
    time_t now = time(NULL);
    struct tm tmBuf;
    localtime_r(&now, &tmBuf);
    char ts[32];
    strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tmBuf);
    fprintf(fp, "%s [airbanner7:SpringBoard] %s\n", ts, [msg UTF8String] ?: "");
    fclose(fp);
}

@interface NSObject (BannerSpringBoardPrivate)
+ (instancetype)sharedInstance;
+ (instancetype)sharedInstanceIfExists;
- (id)model;
- (BOOL)isEditing;
- (id)icon;
- (void)setHighlighted:(BOOL)highlighted;
- (id)expectedIconForDisplayIdentifier:(NSString *)identifier;
- (id)applicationIconForDisplayIdentifier:(NSString *)identifier;
- (NSString *)applicationBundleID;
- (NSString *)leafIdentifier;
- (NSString *)bundleIdentifier;
- (NSString *)displayIdentifier;
- (void)reloadIconImage;
- (void)reloadIconImagePurgingImageCache:(BOOL)purge;
- (UIView *)bannerView;
- (id)bannerContextView;
- (void)_dismissBanner:(id)banner withReason:(NSInteger)reason;
- (void)dismissBannerViewWithReason:(NSInteger)reason completion:(id)completion;
- (void)_tryToDismissWithAnimation:(BOOL)animated reason:(NSInteger)reason;
@end

static BOOL ReadDiskState(void) {
    NSError *err = nil;
    NSString *raw = [NSString stringWithContentsOfFile:GetStateFilePath() encoding:NSUTF8StringEncoding error:&err];
    if (!raw || err) return NO;
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [trimmed isEqualToString:@"1"];
}

static BOOL IsBannerIcon(id icon) {
    if (!icon) return NO;
    if ([icon respondsToSelector:@selector(applicationBundleID)]) {
        NSString *bid = [icon applicationBundleID];
        if (bid && [bid isEqualToString:kBannerBundleID]) return YES;
    }
    if ([icon respondsToSelector:@selector(leafIdentifier)]) {
        NSString *leaf = [icon leafIdentifier];
        if (leaf && [leaf isEqualToString:kBannerBundleID]) return YES;
    }
    return NO;
}

static BOOL IsBannerApplication(id app) {
    if (!app) return NO;
    if ([app respondsToSelector:@selector(bundleIdentifier)]) {
        NSString *bid = [app bundleIdentifier];
        if (bid && [bid isEqualToString:kBannerBundleID]) return YES;
    }
    if ([app respondsToSelector:@selector(displayIdentifier)]) {
        NSString *did = [app displayIdentifier];
        if (did && [did isEqualToString:kBannerBundleID]) return YES;
    }
    return NO;
}

static NSString *ResolveBannerAppBundlePath(id icon) {
    if (icon) {
        SEL appSel = NSSelectorFromString(@"application");
        if ([icon respondsToSelector:appSel]) {
            id app = ((id (*)(id, SEL))[icon methodForSelector:appSel])(icon, appSel);
            if (app) {
                SEL pathSel = NSSelectorFromString(@"path");
                if ([app respondsToSelector:pathSel]) {
                    id p = ((id (*)(id, SEL))[app methodForSelector:pathSel])(app, pathSel);
                    if ([p isKindOfClass:[NSString class]] && ((NSString *)p).length > 0) {
                        return (NSString *)p;
                    }
                }
                SEL bundleSel = NSSelectorFromString(@"bundle");
                if ([app respondsToSelector:bundleSel]) {
                    id b = ((id (*)(id, SEL))[app methodForSelector:bundleSel])(app, bundleSel);
                    if ([b isKindOfClass:[NSBundle class]] && ((NSBundle *)b).bundlePath.length > 0) {
                        return ((NSBundle *)b).bundlePath;
                    }
                }
            }
        }
    }
    dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY);
    Class proxyCls = objc_getClass("LSApplicationProxy");
    SEL proxySel = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (proxyCls && [proxyCls respondsToSelector:proxySel]) {
        id proxy = ((id (*)(id, SEL, id))[proxyCls methodForSelector:proxySel])(proxyCls, proxySel, kBannerBundleID);
        SEL urlSel = NSSelectorFromString(@"bundleURL");
        if (proxy && [proxy respondsToSelector:urlSel]) {
            NSURL *u = ((id (*)(id, SEL))[proxy methodForSelector:urlSel])(proxy, urlSel);
            if ([u isKindOfClass:[NSURL class]] && u.path.length > 0) {
                return u.path;
            }
        }
    }
    return kAppBundlePath;
}

static UIImage *LoadMaskedIconImage(id icon, BOOL isOn, UIImage *origImg) {
    NSArray *candidates = isOn
        ? @[@"Icon-On-76@2x.png", @"Icon-On-76.png", @"Icon-On-60@2x.png"]
        : @[@"Icon-76@2x.png", @"Icon-76.png", @"Icon-60@2x.png"];

    NSString *bundlePath = ResolveBannerAppBundlePath(icon);
    UIImage *customImg = nil;
    for (NSString *name in candidates) {
        NSString *fullPath = [bundlePath stringByAppendingPathComponent:name];
        customImg = [UIImage imageWithContentsOfFile:fullPath];
        if (!customImg && ![bundlePath isEqualToString:kAppBundlePath]) {
            customImg = [UIImage imageWithContentsOfFile:[kAppBundlePath stringByAppendingPathComponent:name]];
        }
        if (customImg) break;
    }

    if (!customImg) return origImg;
    if (!origImg || origImg.size.width <= 0 || origImg.size.height <= 0) return customImg;

    UIGraphicsBeginImageContextWithOptions(origImg.size, NO, origImg.scale);
    CGRect rect = CGRectMake(0, 0, origImg.size.width, origImg.size.height);
    [customImg drawInRect:rect];
    [origImg drawInRect:rect blendMode:kCGBlendModeDestinationIn alpha:1.0];
    UIImage *masked = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return masked ?: customImg;
}

static void ReloadIconObject(id icon) {
    if (!icon) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([icon respondsToSelector:@selector(reloadIconImagePurgingImageCache:)]) {
            [icon reloadIconImagePurgingImageCache:YES];
        } else if ([icon respondsToSelector:@selector(reloadIconImage)]) {
            [icon reloadIconImage];
        }
    });
}

static void ReloadBannerIconFromModel(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class icClass = objc_getClass("SBIconController");
        if (!icClass || ![icClass respondsToSelector:@selector(sharedInstance)]) return;
        id controller = [icClass sharedInstance];
        if (!controller || ![controller respondsToSelector:@selector(model)]) return;
        id model = [controller model];
        if (!model) return;

        id icon = nil;
        if ([model respondsToSelector:@selector(expectedIconForDisplayIdentifier:)]) {
            icon = [model expectedIconForDisplayIdentifier:kBannerBundleID];
        }
        if (!icon && [model respondsToSelector:@selector(applicationIconForDisplayIdentifier:)]) {
            icon = [model applicationIconForDisplayIdentifier:kBannerBundleID];
        }
        if (icon) {
            ReloadIconObject(icon);
        }
    });
}

static void HandleBannerToggle(id icon) {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - gLastToggleAt < 0.25) {
        return;
    }
    gLastToggleAt = now;

    notify_post(kNotifyToggle);
    BOOL nextState = !gEnabled;
    AudioServicesPlaySystemSound(nextState != 0 ? 1104 : 1105);
    if (icon) {
        ReloadIconObject(icon);
    } else {
        ReloadBannerIconFromModel();
    }

}

/* ==================== Icon & Launch Hooks (No-UI Toggle) ==================== */

static UIImage *hook_SBApplicationIcon_generateIconImage(id self, SEL _cmd, int type) {
    UIImage *orig = orig_SBApplicationIcon_generateIconImage
        ? orig_SBApplicationIcon_generateIconImage(self, _cmd, type)
        : nil;
    if (!IsBannerIcon(self)) {
        return orig;
    }
    return LoadMaskedIconImage(self, gEnabled, orig);
}

static void hook_SBApplicationIcon_launchFromLocation(id self, SEL _cmd, int location) {
    if (IsBannerIcon(self)) {
        HandleBannerToggle(self);
        return;
    }
    if (orig_SBApplicationIcon_launchFromLocation) {
        orig_SBApplicationIcon_launchFromLocation(self, _cmd, location);
    }
}

static void hook_SBApplicationIcon_launchFromLocationContext(id self, SEL _cmd, int location, id context) {
    if (IsBannerIcon(self)) {
        HandleBannerToggle(self);
        return;
    }
    if (orig_SBApplicationIcon_launchFromLocationContext) {
        orig_SBApplicationIcon_launchFromLocationContext(self, _cmd, location, context);
    }
}

static id hook_SBApplicationIcon_badgeNumberOrString(id self, SEL _cmd) {
    if (IsBannerIcon(self)) {
        return nil;
    }
    return orig_SBApplicationIcon_badgeNumberOrString
        ? orig_SBApplicationIcon_badgeNumberOrString(self, _cmd)
        : nil;
}

static BOOL hook_SBApplicationIcon_allowsUninstall(id self, SEL _cmd) {
    if (IsBannerIcon(self)) {
        return NO;
    }
    return orig_SBApplicationIcon_allowsUninstall
        ? orig_SBApplicationIcon_allowsUninstall(self, _cmd)
        : YES;
}

static BOOL hook_SBIcon_allowsUninstall(id self, SEL _cmd) {
    if (IsBannerIcon(self)) {
        return NO;
    }
    return orig_SBIcon_allowsUninstall
        ? orig_SBIcon_allowsUninstall(self, _cmd)
        : YES;
}

static BOOL hook_SBLeafIcon_allowsUninstall(id self, SEL _cmd) {
    if (IsBannerIcon(self)) {
        return NO;
    }
    return orig_SBLeafIcon_allowsUninstall
        ? orig_SBLeafIcon_allowsUninstall(self, _cmd)
        : YES;
}

static BOOL hook_SBApplication_iconAllowsUninstall(id self, SEL _cmd, id icon) {
    if (IsBannerApplication(self) || IsBannerIcon(icon)) {
        return NO;
    }
    return orig_SBApplication_iconAllowsUninstall
        ? orig_SBApplication_iconAllowsUninstall(self, _cmd, icon)
        : YES;
}

static void hook_SBIconView_updateCloseBoxAnimated(id self, SEL _cmd, BOOL animated) {
    if (orig_SBIconView_updateCloseBoxAnimated) {
        orig_SBIconView_updateCloseBoxAnimated(self, _cmd, animated);
    }
    id icon = [self respondsToSelector:@selector(icon)] ? [self icon] : nil;
    if (IsBannerIcon(icon)) {
        Ivar cbIvar = class_getInstanceVariable(object_getClass(self), "_closeBox");
        if (cbIvar) {
            id cbObj = object_getIvar(self, cbIvar);
            if ([cbObj isKindOfClass:[UIView class]]) {
                UIView *cbView = (UIView *)cbObj;
                cbView.hidden = YES;
                cbView.userInteractionEnabled = NO;
                cbView.alpha = 0.0f;
            }
        }
    }
}

static void hook_SBIconController_iconTapped(id self, SEL _cmd, id iconView) {
    BOOL editing = [self respondsToSelector:@selector(isEditing)] && [self isEditing];
    if (!editing && iconView && [iconView respondsToSelector:@selector(icon)]) {
        id icon = [iconView icon];
        if (IsBannerIcon(icon)) {
            if ([iconView respondsToSelector:@selector(setHighlighted:)]) {
                [iconView setHighlighted:NO];
            }
            HandleBannerToggle(icon);
            return;
        }
    }
    if (orig_SBIconController_iconTapped) {
        orig_SBIconController_iconTapped(self, _cmd, iconView);
    }
}

static void hook_SBIconController_launchIcon(id self, SEL _cmd, id icon) {
    if (IsBannerIcon(icon)) {
        HandleBannerToggle(icon);
        return;
    }
    if (orig_SBIconController_launchIcon) {
        orig_SBIconController_launchIcon(self, _cmd, icon);
    }
}

static void hook_SBUIController_activateApplicationAnimated(id self, SEL _cmd, id app) {
    if (IsBannerApplication(app)) {
        HandleBannerToggle(nil);
        return;
    }
    if (orig_SBUIController_activateApplicationAnimated) {
        orig_SBUIController_activateApplicationAnimated(self, _cmd, app);
    }
}

/* ==================== Bottom Banner Hijack (SBBannerContainerView / VC) ==================== */

static UIView *ExtractBannerSubview(UIView *container) {
    if (!container) return nil;
    if ([container respondsToSelector:@selector(bannerView)]) {
        UIView *v = [container bannerView];
        if ([v isKindOfClass:[UIView class]]) return v;
    }
    if ([container respondsToSelector:@selector(bannerContextView)]) {
        id v = [container bannerContextView];
        if ([v isKindOfClass:[UIView class]]) return (UIView *)v;
    }
    for (UIView *sub in container.subviews) {
        NSString *clsName = NSStringFromClass([sub class]);
        if ([clsName rangeOfString:@"Banner"].location != NSNotFound) {
            return sub;
        }
    }
    return container.subviews.firstObject;
}

static void ApplyBottomBannerLayout(UIView *container) {
    if (!IsBannerViewMatchingApp(container)) return;
    if (!container) return;
    gActiveBannerContainerView = container;

    UIView *bannerView = ExtractBannerSubview(container);
    if (!bannerView) return;

    CGRect superBounds = container.bounds;
    CGRect frame = bannerView.frame;
    if (superBounds.size.height <= 0 || frame.size.height <= 0) return;

    /* While an enter/exit UIView animation is actively interpolating, don't snap out from under it */
    if (gBannerAnimating && gBannerPhase == AB7_BANNER_PHASE_PRESENTING) {
        return;
    }

    ab7_size_t cSize = { (double)superBounds.size.width, (double)superBounds.size.height };
    ab7_size_t bSize = { (double)frame.size.width, (double)frame.size.height };
    ab7_rect_t target = ab7_banner_compute_shown_frame(cSize, bSize, &gBannerConfig);

    if (gBannerPhase == AB7_BANNER_PHASE_DISMISSING || gBannerPhase == AB7_BANNER_PHASE_IDLE) {
        target.y = ab7_banner_target_y_for_phase(gBannerPhase, cSize, bSize.height, &gBannerConfig);
    }

    bannerView.frame = CGRectMake((CGFloat)target.x,
                                  (CGFloat)target.y,
                                  (CGFloat)target.width,
                                  (CGFloat)target.height);
}

static ab7_size_t OrientationAwareScreenSize(void) {
    CGRect screenBounds = [UIScreen mainScreen].bounds;
    CGFloat w = screenBounds.size.width;
    CGFloat h = screenBounds.size.height;
    CGFloat minDim = (w < h) ? w : h;
    CGFloat maxDim = (w > h) ? w : h;
    UIInterfaceOrientation orient = UIInterfaceOrientationPortrait;
    if ([UIApplication sharedApplication]) {
        orient = [[UIApplication sharedApplication] statusBarOrientation];
    }
    if (UIInterfaceOrientationIsLandscape(orient)) {
        return (ab7_size_t){ (double)maxDim, (double)minDim };
    }
    return (ab7_size_t){ (double)minDim, (double)maxDim };
}

static CGRect ComputeStripWindowBottomFrame(UIWindow *win, const ab7_banner_config_t *cfg) {
    CGRect screenBounds = [UIScreen mainScreen].bounds;
    CGFloat sw = screenBounds.size.width;
    CGFloat sh = screenBounds.size.height;
    CGFloat bw = win.bounds.size.width;
    CGFloat bh = win.bounds.size.height;

    UIInterfaceOrientation orient = [UIApplication sharedApplication]
        ? [[UIApplication sharedApplication] statusBarOrientation]
        : UIInterfaceOrientationPortrait;

    if (orient == UIInterfaceOrientationPortraitUpsideDown) {
        ab7_size_t scr = { (double)sw, (double)sh };
        CGFloat shownY = (CGFloat)ab7_banner_compute_shown_y(scr, (double)bh, cfg);
        CGFloat y = sh - bh - shownY;
        if (y < 0.0f) y = 0.0f;
        return CGRectMake((sw - bw) * 0.5f, y, bw, bh);
    }
    if (orient == UIInterfaceOrientationLandscapeRight) {
        ab7_size_t scr = { (double)sh, (double)sw };
        CGFloat shownY = (CGFloat)ab7_banner_compute_shown_y(scr, (double)bh, cfg);
        CGFloat x = sw - bh - shownY;
        if (x < 0.0f) x = 0.0f;
        return CGRectMake(x, (sh - bw) * 0.5f, bh, bw);
    }
    if (orient == UIInterfaceOrientationLandscapeLeft) {
        ab7_size_t scr = { (double)sh, (double)sw };
        CGFloat shownY = (CGFloat)ab7_banner_compute_shown_y(scr, (double)bh, cfg);
        CGFloat x = shownY;
        if (x + bh > sw) x = sw - bh;
        return CGRectMake(x, (sh - bw) * 0.5f, bh, bw);
    }

    ab7_size_t scr = { (double)sw, (double)sh };
    CGFloat y = (CGFloat)ab7_banner_compute_shown_y(scr, (double)bh, cfg);
    if (y + bh > sh) y = sh - bh;
    if (y < 0.0f) y = 0.0f;
    return CGRectMake((sw - bw) * 0.5f, y, bw, bh);
}

static void LogBannerHierarchyOnce(UIView *view) {
    if (gLoggedBannerHierarchy || !view) return;
    gLoggedBannerHierarchy = YES;
    UIView *sv = view.superview;
    UIWindow *win = view.window;
    UIInterfaceOrientation orient = [UIApplication sharedApplication]
        ? [[UIApplication sharedApplication] statusBarOrientation]
        : UIInterfaceOrientationPortrait;
    TweakAppendLog([NSString stringWithFormat:
        @"Banner hierarchy: self=%@(frame=%@ bounds=%@) super=%@(frame=%@ bounds=%@) win=%@(frame=%@ bounds=%@) orient=%ld",
        NSStringFromClass([view class]),
        NSStringFromCGRect(view.frame),
        NSStringFromCGRect(view.bounds),
        sv ? NSStringFromClass([sv class]) : @"nil",
        sv ? NSStringFromCGRect(sv.frame) : @"nil",
        sv ? NSStringFromCGRect(sv.bounds) : @"nil",
        win ? NSStringFromClass([win class]) : @"nil",
        win ? NSStringFromCGRect(win.frame) : @"nil",
        win ? NSStringFromCGRect(win.bounds) : @"nil",
        (long)orient]);
}

static void EnsureBannerWindowAndClippingSafe(UIView *view) {
    if (!view) return;
    UIView *sv = view.superview;
    if (sv && sv.bounds.size.height < 300.0f) {
        sv.clipsToBounds = NO;
    }
    UIWindow *win = view.window;
    if (win && win.bounds.size.height > 0.0f && win.bounds.size.height < 200.0f) {
        win.clipsToBounds = NO;
        CGRect targetWinFrame = ComputeStripWindowBottomFrame(win, &gBannerConfig);
        if (!CGRectEqualToRect(win.frame, targetWinFrame)) {
            BOOL prev = gInBannerUpdate;
            gInBannerUpdate = YES;
            win.frame = targetWinFrame;
            gInBannerUpdate = prev;
        }
    }
}

static ab7_size_t ContainerSizeForBannerView(UIView *view, BOOL *outIsStripWindow) {
    if (outIsStripWindow) *outIsStripWindow = NO;
    UIView *sv = view ? view.superview : nil;
    UIWindow *win = view ? view.window : nil;
    if (win && win.bounds.size.height > 0.0f && win.bounds.size.height < 200.0f) {
        if (outIsStripWindow) *outIsStripWindow = YES;
        return (ab7_size_t){ (double)win.bounds.size.width, (double)win.bounds.size.height };
    }
    if (sv && sv.bounds.size.height >= 300.0f) {
        return (ab7_size_t){ (double)sv.bounds.size.width, (double)sv.bounds.size.height };
    }
    if (win && win.bounds.size.height >= 300.0f) {
        return (ab7_size_t){ (double)win.bounds.size.width, (double)win.bounds.size.height };
    }
    return OrientationAwareScreenSize();
}

static CGRect RemapBannerFrameForView(UIView *view, CGRect proposed) {
    ReloadBannerConfigFromDiskIfChanged();
    if (proposed.size.height <= 0.0f) {
        return proposed;
    }
    BOOL isStripWindow = NO;
    ab7_size_t cSize = ContainerSizeForBannerView(view, &isStripWindow);
    ab7_rect_t pRect = {
        (double)proposed.origin.x,
        (double)proposed.origin.y,
        (double)proposed.size.width,
        (double)proposed.size.height
    };
    ab7_rect_t mapped;
    if (isStripWindow) {
        ab7_banner_config_t stripCfg = gBannerConfig;
        stripCfg.bottom_margin = 0.0;
        stripCfg.keyboard_height = 0.0;
        stripCfg.top_offset_ratio = (gBannerConfig.top_offset_ratio > 0.0) ? 1.0 : 0.0;
        mapped = ab7_banner_remap_top_frame_to_bottom(pRect, cSize, &stripCfg);
    } else {
        mapped = ab7_banner_remap_top_frame_to_bottom(pRect, cSize, &gBannerConfig);
    }
    return CGRectMake((CGFloat)mapped.x,
                      (CGFloat)mapped.y,
                      (CGFloat)mapped.width,
                      (CGFloat)mapped.height);
}

static void SetBannerViewFrameDirect(UIView *view, CGRect frame) {
    if (!view) return;
    BOOL prev = gInBannerUpdate;
    gInBannerUpdate = YES;
    view.frame = frame;
    gInBannerUpdate = prev;
}

static void ApplyIOS7BannerShownLayout(UIView *bannerView) {
    ReloadBannerConfigFromDiskIfChanged();
    if (!bannerView || gBannerDragging) return;
    if (gBannerPhase == AB7_BANNER_PHASE_DISMISSING || gBannerPhase == AB7_BANNER_PHASE_IDLE) {
        return;
    }
    EnsureBannerWindowAndClippingSafe(bannerView);
    CGRect cur = bannerView.frame;
    if (cur.size.height <= 0.0f) return;

    BOOL isStripWindow = NO;
    ab7_size_t cSize = ContainerSizeForBannerView(bannerView, &isStripWindow);
    if (isStripWindow) {
        if (cur.origin.y < 0.0f) {
            cur.origin.y = 0.0f;
            SetBannerViewFrameDirect(bannerView, cur);
        }
        return;
    }
    double shownY = ab7_banner_compute_shown_y(cSize, (double)cur.size.height, &gBannerConfig);
    if (fabs((double)cur.origin.y - shownY) > 0.5) {
        cur.origin.y = (CGFloat)shownY;
        SetBannerViewFrameDirect(bannerView, cur);
    }
}

static void HandleKeyboardNotification(NSNotification *note, BOOL showing) {
    if (!gEnabled) return;
    NSDictionary *info = note.userInfo;
    CGRect kbScreenFrame = CGRectZero;
    if (info[UIKeyboardFrameEndUserInfoKey]) {
        kbScreenFrame = [info[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    }

    UIView *container = gActiveBannerContainerView;
    UIView *ios7Banner = gActiveBannerView;
    UIView *refView = container ?: (ios7Banner.window ?: ios7Banner.superview);

    if (!showing || CGRectIsEmpty(kbScreenFrame)) {
        gBannerConfig.keyboard_height = 0.0;
    } else if (!refView) {
        gBannerConfig.keyboard_height = (double)kbScreenFrame.size.height;
    } else {
        UIView *coordView = (refView.bounds.size.height >= 300.0f) ? refView : (refView.window ?: refView);
        if (coordView && coordView.bounds.size.height >= 300.0f) {
            CGRect kbInContainer = [coordView convertRect:kbScreenFrame fromView:nil];
            ab7_rect_t cRect = {
                (double)coordView.bounds.origin.x,
                (double)coordView.bounds.origin.y,
                (double)coordView.bounds.size.width,
                (double)coordView.bounds.size.height
            };
            ab7_rect_t kRect = {
                (double)kbInContainer.origin.x,
                (double)kbInContainer.origin.y,
                (double)kbInContainer.size.width,
                (double)kbInContainer.size.height
            };
            gBannerConfig.keyboard_height = ab7_banner_keyboard_overlap_height(cRect, kRect, YES);
        } else {
            ab7_size_t scr = OrientationAwareScreenSize();
            UIInterfaceOrientation orient = [UIApplication sharedApplication]
                ? [[UIApplication sharedApplication] statusBarOrientation]
                : UIInterfaceOrientationPortrait;
            double kbH = UIInterfaceOrientationIsLandscape(orient)
                ? (double)kbScreenFrame.size.width
                : (double)kbScreenFrame.size.height;
            if (kbH > scr.height * 0.7) kbH = (double)kbScreenFrame.size.height;
            gBannerConfig.keyboard_height = kbH;
        }
    }

    NSTimeInterval dur = 0.25;
    if (info[UIKeyboardAnimationDurationUserInfoKey]) {
        dur = [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    }

    if (container && gBannerPhase == AB7_BANNER_PHASE_SHOWN) {
        [UIView animateWithDuration:dur animations:^{
            ApplyBottomBannerLayout(container);
        }];
    } else if (ios7Banner && (gBannerPhase == AB7_BANNER_PHASE_SHOWN || gBannerPhase == AB7_BANNER_PHASE_PRESENTING)) {
        [UIView animateWithDuration:dur animations:^{
            ApplyIOS7BannerShownLayout(ios7Banner);
        }];
    }
}

static void EnsureKeyboardObserversInstalled(void) {
    if (gKeyboardObserversInstalled) return;
    gKeyboardObserversInstalled = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:UIKeyboardWillShowNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        HandleKeyboardNotification(note, YES);
    }];
    [nc addObserverForName:UIKeyboardWillHideNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        HandleKeyboardNotification(note, NO);
    }];
}

static void AnimateBottomBannerOut(UIView *container, UIView *bannerView, BOOL fromCurrentY, void (^afterBlock)(void)) {
    if (!container || !bannerView) {
        if (afterBlock) afterBlock();
        return;
    }
    gBannerPhase = AB7_BANNER_PHASE_DISMISSING;
    gBannerAnimating = YES;

    ab7_size_t cSize = { (double)container.bounds.size.width, (double)container.bounds.size.height };
    ab7_size_t bSize = { (double)bannerView.frame.size.width, (double)bannerView.frame.size.height };
    double startY = 0.0, endY = 0.0;
    ab7_banner_compute_transition(cSize, bSize, &gBannerConfig, false, &startY, &endY);

    [bannerView.layer removeAllAnimations];
    if (!fromCurrentY) {
        CGRect f = bannerView.frame;
        f.origin.y = (CGFloat)startY;
        bannerView.frame = f;
    }

    [UIView animateWithDuration:0.22
                          delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn
                     animations:^{
        CGRect f = bannerView.frame;
        f.origin.y = (CGFloat)endY;
        bannerView.frame = f;
    } completion:^(BOOL finished) {
        (void)finished;
        CGRect f = bannerView.frame;
        f.origin.y = (CGFloat)ab7_banner_compute_hidden_y(cSize);
        bannerView.frame = f;
        gBannerAnimating = NO;
        gBannerPhase = AB7_BANNER_PHASE_IDLE;
        if (afterBlock) afterBlock();
    }];
}

static void DismissIOS7BannerController(id controller);

static void DismissActiveBannerFromController(id controllerOrView, UIView *container, UIView *bannerView) {
    gBannerPhase = AB7_BANNER_PHASE_DISMISSING;
    CGFloat currentY = bannerView ? bannerView.frame.origin.y : 0.0f;

    if (controllerOrView) {
        if ([controllerOrView respondsToSelector:@selector(dismissBannerViewWithReason:completion:)]) {
            [controllerOrView dismissBannerViewWithReason:1 completion:nil];
            if (bannerView) {
                CGRect f = bannerView.frame;
                f.origin.y = currentY;
                bannerView.frame = f;
                AnimateBottomBannerOut(container, bannerView, YES, nil);
            }
            return;
        }
        if ([controllerOrView respondsToSelector:@selector(_tryToDismissWithAnimation:reason:)]) {
            [controllerOrView _tryToDismissWithAnimation:YES reason:1];
            if (bannerView) {
                CGRect f = bannerView.frame;
                f.origin.y = currentY;
                bannerView.frame = f;
                AnimateBottomBannerOut(container, bannerView, YES, nil);
            }
            return;
        }
    }

    AnimateBottomBannerOut(container, bannerView, YES, nil);
    DismissIOS7BannerController(nil);
}

static BOOL ProcessBottomBannerPan(id selfObj, UIPanGestureRecognizer *pan) {
    if (![pan isKindOfClass:[UIPanGestureRecognizer class]]) {
        return NO;
    }
    UIView *container = [selfObj isKindOfClass:[UIView class]]
        ? (UIView *)selfObj
        : ([selfObj isKindOfClass:[UIViewController class]] ? [(UIViewController *)selfObj view] : gActiveBannerContainerView);
    if (!container) return NO;
    UIView *bannerView = ExtractBannerSubview(container);
    if (!bannerView || !IsBannerViewMatchingApp(bannerView)) return NO;

    CGPoint translation = [pan translationInView:container];
    CGPoint velocity = [pan velocityInView:container];
    ab7_size_t cSize = { (double)container.bounds.size.width, (double)container.bounds.size.height };
    double shownY = ab7_banner_compute_shown_y(cSize, (double)bannerView.frame.size.height, &gBannerConfig);

    if (pan.state == UIGestureRecognizerStateChanged) {
        CGRect f = bannerView.frame;
        f.origin.y = (CGFloat)ab7_banner_clamp_drag_y(shownY, (double)translation.y);
        bannerView.frame = f;
        return YES;
    }
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (ab7_banner_should_dismiss_for_pan((double)translation.y,
                                              (double)velocity.y,
                                              gBannerConfig.dismiss_swipe_threshold)) {
            DismissActiveBannerFromController(selfObj, container, bannerView);
        } else {
            [UIView animateWithDuration:0.20 animations:^{
                CGRect f = bannerView.frame;
                f.origin.y = (CGFloat)shownY;
                bannerView.frame = f;
            }];
        }
        return YES;
    }
    return YES;
}

static void hook_SBBannerContainerView_layoutSubviews(id self, SEL _cmd) {
    if (orig_SBBannerContainerView_layoutSubviews) {
        orig_SBBannerContainerView_layoutSubviews(self, _cmd);
    }
    ApplyBottomBannerLayout((UIView *)self);
}

static void hook_SBBannerContainerView_handlePanGesture(id self, SEL _cmd, id pan) {
    if (ProcessBottomBannerPan(self, (UIPanGestureRecognizer *)pan)) {
        return;
    }
    if (orig_SBBannerContainerView_handlePanGesture) {
        orig_SBBannerContainerView_handlePanGesture(self, _cmd, pan);
    }
}

static void hook_SBBannerContainerView_handlePan(id self, SEL _cmd, id pan) {
    if (ProcessBottomBannerPan(self, (UIPanGestureRecognizer *)pan)) {
        return;
    }
    if (orig_SBBannerContainerView_handlePan) {
        orig_SBBannerContainerView_handlePan(self, _cmd, pan);
    }
}

static void hook_SBBannerContainerVC_viewDidLoad(id self, SEL _cmd) {
    if (orig_SBBannerContainerVC_viewDidLoad) {
        orig_SBBannerContainerVC_viewDidLoad(self, _cmd);
    }
    gActiveBannerViewController = (UIViewController *)self;
    EnsureKeyboardObserversInstalled();
}

static void AnimateSlideInFromBottom(UIView *container, UIView *bannerView) {
    if (!IsBannerViewMatchingApp(bannerView)) return;
    if (!container || !bannerView) return;
    gActiveBannerContainerView = container;

    ab7_size_t cSize = { (double)container.bounds.size.width, (double)container.bounds.size.height };
    ab7_size_t bSize = { (double)bannerView.frame.size.width, (double)bannerView.frame.size.height };
    ab7_rect_t targetFrame = ab7_banner_compute_shown_frame(cSize, bSize, &gBannerConfig);
    double startY = ab7_banner_compute_hidden_y(cSize);

    gBannerPhase = AB7_BANNER_PHASE_PRESENTING;
    gBannerAnimating = YES;

    [bannerView.layer removeAllAnimations];
    [UIView performWithoutAnimation:^{
        bannerView.frame = CGRectMake((CGFloat)targetFrame.x,
                                      (CGFloat)startY,
                                      (CGFloat)targetFrame.width,
                                      (CGFloat)targetFrame.height);
    }];

    [UIView animateWithDuration:0.28
                          delay:0.0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
        bannerView.frame = CGRectMake((CGFloat)targetFrame.x,
                                      (CGFloat)targetFrame.y,
                                      (CGFloat)targetFrame.width,
                                      (CGFloat)targetFrame.height);
    } completion:^(BOOL finished) {
        (void)finished;
        gBannerAnimating = NO;
        if (gBannerPhase == AB7_BANNER_PHASE_PRESENTING) {
            gBannerPhase = AB7_BANNER_PHASE_SHOWN;
            ApplyBottomBannerLayout(container);
        }
    }];
}

static void PrepareSlideInFromBottom(UIViewController *vc) {
    if (!vc || !vc.view) return;
    gActiveBannerViewController = vc;
    UIView *bannerView = ExtractBannerSubview(vc.view);
    if (!bannerView) return;
    AnimateSlideInFromBottom(vc.view, bannerView);
}

static void hook_SBBannerContainerVC_viewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_SBBannerContainerVC_viewWillAppear) {
        orig_SBBannerContainerVC_viewWillAppear(self, _cmd, animated);
    }
    PrepareSlideInFromBottom((UIViewController *)self);
}

static void hook_SBBannerContainerVC_viewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_SBBannerContainerVC_viewDidAppear) {
        orig_SBBannerContainerVC_viewDidAppear(self, _cmd, animated);
    }
    if (!gBannerAnimating) {
        gBannerPhase = AB7_BANNER_PHASE_SHOWN;
        ApplyBottomBannerLayout([(UIViewController *)self view]);
    }
}

static void hook_SBBannerContainerVC_viewDidLayoutSubviews(id self, SEL _cmd) {
    if (orig_SBBannerContainerVC_viewDidLayoutSubviews) {
        orig_SBBannerContainerVC_viewDidLayoutSubviews(self, _cmd);
    }
    ApplyBottomBannerLayout([(UIViewController *)self view]);
}

static void hook_SBBannerContainerVC_willAnimateRotation(id self, SEL _cmd, UIInterfaceOrientation orientation, NSTimeInterval duration) {
    if (orig_SBBannerContainerVC_willAnimateRotation) {
        orig_SBBannerContainerVC_willAnimateRotation(self, _cmd, orientation, duration);
    }
    ApplyBottomBannerLayout([(UIViewController *)self view]);
}

static void hook_SBBannerContainerVC_handleBannerPan(id self, SEL _cmd, id pan) {
    if (ProcessBottomBannerPan(self, (UIPanGestureRecognizer *)pan)) {
        return;
    }
    if (orig_SBBannerContainerVC_handleBannerPan) {
        orig_SBBannerContainerVC_handleBannerPan(self, _cmd, pan);
    }
}

static void hook_SBBannerContainerVC_handlePan(id self, SEL _cmd, id pan) {
    if (ProcessBottomBannerPan(self, (UIPanGestureRecognizer *)pan)) {
        return;
    }
    if (orig_SBBannerContainerVC_handlePan) {
        orig_SBBannerContainerVC_handlePan(self, _cmd, pan);
    }
}

static void hook_SBBannerContainerVC_presentBannerView(id self, SEL _cmd, id bannerView, id completion) {
    UIViewController *vc = (UIViewController *)self;
    if (!IsBannerViewMatchingApp(([bannerView isKindOfClass:[UIView class]] ? bannerView : vc.view))) {
        if (orig_SBBannerContainerVC_presentBannerView) orig_SBBannerContainerVC_presentBannerView(self, _cmd, bannerView, completion);
        return;
    }
    gBannerPhase = AB7_BANNER_PHASE_PRESENTING;
    gBannerAnimating = YES;
    if (orig_SBBannerContainerVC_presentBannerView) {
        orig_SBBannerContainerVC_presentBannerView(self, _cmd, bannerView, completion);
    }
    UIView *bv = [bannerView isKindOfClass:[UIView class]] ? (UIView *)bannerView : ExtractBannerSubview(vc.view);
    if (vc.view && bv) {
        AnimateSlideInFromBottom(vc.view, bv);
    } else {
        gBannerAnimating = NO;
        gBannerPhase = AB7_BANNER_PHASE_SHOWN;
    }
}

static void hook_SBBannerContainerVC_dismissBannerWithReason(id self, SEL _cmd, NSInteger reason, id completion) {
    UIViewController *vc = (UIViewController *)self;
    UIView *bv = vc.view ? ExtractBannerSubview(vc.view) : nil;
    if (!IsBannerViewMatchingApp(bv)) {
        if (orig_SBBannerContainerVC_dismissBannerWithReason) orig_SBBannerContainerVC_dismissBannerWithReason(self, _cmd, reason, completion);
        return;
    }
    gBannerPhase = AB7_BANNER_PHASE_DISMISSING;
    CGFloat currentY = bv ? bv.frame.origin.y : 0.0f;

    if (orig_SBBannerContainerVC_dismissBannerWithReason) {
        orig_SBBannerContainerVC_dismissBannerWithReason(self, _cmd, reason, completion);
    }

    if (vc.view && bv) {
        BOOL preserveCurrentY = (currentY > 0.0f);
        if (preserveCurrentY) {
            CGRect f = bv.frame;
            f.origin.y = currentY;
            bv.frame = f;
        }
        AnimateBottomBannerOut(vc.view, bv, preserveCurrentY, nil);
    } else {
        gBannerAnimating = NO;
        gBannerPhase = AB7_BANNER_PHASE_IDLE;
    }
}

static void hook_SBBannerContainerVC_tryToDismiss(id self, SEL _cmd, BOOL animated, NSInteger reason) {
    UIViewController *vc = (UIViewController *)self;
    UIView *bv = vc.view ? ExtractBannerSubview(vc.view) : nil;
    if (!IsBannerViewMatchingApp(bv)) {
        if (orig_SBBannerContainerVC_tryToDismiss) orig_SBBannerContainerVC_tryToDismiss(self, _cmd, animated, reason);
        return;
    }
    gBannerPhase = AB7_BANNER_PHASE_DISMISSING;
    CGFloat currentY = bv ? bv.frame.origin.y : 0.0f;

    if (orig_SBBannerContainerVC_tryToDismiss) {
        orig_SBBannerContainerVC_tryToDismiss(self, _cmd, animated, reason);
    }

    if (vc.view && bv) {
        BOOL preserveCurrentY = (currentY > 0.0f);
        if (preserveCurrentY) {
            CGRect f = bv.frame;
            f.origin.y = currentY;
            bv.frame = f;
        }
        AnimateBottomBannerOut(vc.view, bv, preserveCurrentY, nil);
    } else {
        gBannerAnimating = NO;
        gBannerPhase = AB7_BANNER_PHASE_IDLE;
    }
}

static ab7_size_t OrientationScreenSizeForOrientation(long long orientation) {
    CGRect screenBounds = [UIScreen mainScreen].bounds;
    CGFloat w = screenBounds.size.width;
    CGFloat h = screenBounds.size.height;
    CGFloat minDim = (w < h) ? w : h;
    CGFloat maxDim = (w > h) ? w : h;
    if (UIInterfaceOrientationIsLandscape((UIInterfaceOrientation)orientation)) {
        return (ab7_size_t){ (double)maxDim, (double)minDim };
    }
    return (ab7_size_t){ (double)minDim, (double)maxDim };
}

static UIView *GetBannerViewFromSBBannerController(id ctrl) {
    if (!ctrl) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(ctrl), "_bannerView");
    if (ivar) {
        id v = object_getIvar(ctrl, ivar);
        if ([v isKindOfClass:[UIView class]]) {
            return (UIView *)v;
        }
    }
    return nil;
}

static UIView *ActiveIOS7BannerViewForPan(id controllerOrView, UIPanGestureRecognizer *pan) {
    UIView *candidate = GetBannerViewFromSBBannerController(controllerOrView);
    if (!candidate) {
        candidate = gActiveBannerView;
    }
    if (!candidate && pan && pan.view) {
        Class ctxCls = objc_getClass("SBBannerContextView");
        for (UIView *cur = pan.view; cur != nil; cur = cur.superview) {
            if (ctxCls && [cur isKindOfClass:ctxCls]) {
                candidate = cur;
                break;
            }
        }
    }
    return candidate;
}

static void DismissIOS7BannerController(id controller) {
    id ctrl = controller;
    if (!ctrl) {
        Class bannerCtrlCls = objc_getClass("SBBannerController");
        if (bannerCtrlCls && [bannerCtrlCls respondsToSelector:@selector(sharedInstanceIfExists)]) {
            ctrl = [bannerCtrlCls sharedInstanceIfExists];
        }
    }
    SEL disFullSel = NSSelectorFromString(@"_dismissBannerWithAnimation:reason:forceEvenIfBusy:completion:");
    if (ctrl && [ctrl respondsToSelector:disFullSel]) {
        ((void (*)(id, SEL, BOOL, long long, BOOL, id))[ctrl methodForSelector:disFullSel])(
            ctrl, disFullSel, YES, 1LL, NO, nil);
        return;
    }
    SEL disSel = NSSelectorFromString(@"dismissBannerWithAnimation:reason:");
    if (ctrl && [ctrl respondsToSelector:disSel]) {
        ((void (*)(id, SEL, BOOL, long long))[ctrl methodForSelector:disSel])(
            ctrl, disSel, YES, 1LL);
    }
}

static BOOL ProcessIOS7BannerPan(id controllerOrView, UIPanGestureRecognizer *pan) {
    ReloadBannerConfigFromDiskIfChanged();
    if (gBannerConfig.top_offset_ratio <= 0.0) {
        return NO;
    }
    if (![pan isKindOfClass:[UIPanGestureRecognizer class]]) {
        return NO;
    }
    UIView *bannerView = ActiveIOS7BannerViewForPan(controllerOrView, pan);
    if (!bannerView || !IsBannerViewMatchingApp(bannerView)) {
        return NO;
    }
    UIView *coordView = bannerView.superview ?: bannerView.window;
    if (!coordView) {
        return NO;
    }

    EnsureKeyboardObserversInstalled();
    BOOL isStripWindow = NO;
    ab7_size_t cSize = ContainerSizeForBannerView(bannerView, &isStripWindow);
    double shownY = isStripWindow
        ? 0.0
        : ab7_banner_compute_shown_y(cSize, (double)bannerView.frame.size.height, &gBannerConfig);

    CGPoint translation = [pan translationInView:coordView];
    CGPoint velocity = [pan velocityInView:coordView];

    if (pan.state == UIGestureRecognizerStateBegan) {
        gBannerDragging = YES;
        return YES;
    }
    if (pan.state == UIGestureRecognizerStateChanged) {
        gBannerDragging = YES;
        CGRect f = bannerView.frame;
        f.origin.y = (CGFloat)ab7_banner_clamp_drag_y(shownY, (double)translation.y);
        SetBannerViewFrameDirect(bannerView, f);
        return YES;
    }
    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        gBannerDragging = NO;
        if (ab7_banner_should_dismiss_for_pan((double)translation.y,
                                              (double)velocity.y,
                                              gBannerConfig.dismiss_swipe_threshold)) {
            gBannerPhase = AB7_BANNER_PHASE_DISMISSING;
            DismissIOS7BannerController(controllerOrView);
        } else {
            [UIView animateWithDuration:0.20 animations:^{
                CGRect f = bannerView.frame;
                f.origin.y = (CGFloat)shownY;
                SetBannerViewFrameDirect(bannerView, f);
            }];
        }
        return YES;
    }
    return YES;
}

static void hook_SBBannerContextView_setFrame(id self, SEL _cmd, CGRect frame) {
    UIView *v = (UIView *)self;
    if (gInBannerUpdate || gBannerDragging || !IsBannerViewMatchingApp(v)) {
        if (orig_SBBannerContextView_setFrame) {
            orig_SBBannerContextView_setFrame(self, _cmd, frame);
        }
        return;
    }
    gActiveBannerView = v;
    CGRect mapped = RemapBannerFrameForView(v, frame);
    BOOL prev = gInBannerUpdate;
    gInBannerUpdate = YES;
    if (orig_SBBannerContextView_setFrame) {
        orig_SBBannerContextView_setFrame(self, _cmd, mapped);
    }
    gInBannerUpdate = prev;
}

static void hook_SBBannerContextView_setCenter(id self, SEL _cmd, CGPoint center) {
    UIView *v = (UIView *)self;
    if (gInBannerUpdate || gBannerDragging || !IsBannerViewMatchingApp(v)) {
        if (orig_SBBannerContextView_setCenter) {
            orig_SBBannerContextView_setCenter(self, _cmd, center);
        }
        return;
    }
    gActiveBannerView = v;
    CGRect bounds = v.bounds;
    CGRect proposed = CGRectMake(center.x - bounds.size.width * 0.5f,
                                 center.y - bounds.size.height * 0.5f,
                                 bounds.size.width,
                                 bounds.size.height);
    CGRect mapped = RemapBannerFrameForView(v, proposed);
    CGPoint mappedCenter = CGPointMake(mapped.origin.x + mapped.size.width * 0.5f,
                                       mapped.origin.y + mapped.size.height * 0.5f);
    BOOL prev = gInBannerUpdate;
    gInBannerUpdate = YES;
    if (orig_SBBannerContextView_setCenter) {
        orig_SBBannerContextView_setCenter(self, _cmd, mappedCenter);
    }
    gInBannerUpdate = prev;
}

static void hook_SBBannerContextView_layoutSubviews(id self, SEL _cmd) {
    if (orig_SBBannerContextView_layoutSubviews) {
        orig_SBBannerContextView_layoutSubviews(self, _cmd);
    }
    UIView *v = (UIView *)self;
    if (!IsBannerViewMatchingApp(v)) {
        return;
    }
    gActiveBannerView = v;
    EnsureKeyboardObserversInstalled();
    LogBannerHierarchyOnce(v);
    EnsureBannerWindowAndClippingSafe(v);
    if (gBannerConfig.top_offset_ratio > 0.0 &&
        !gBannerDragging && !gBannerAnimating && gBannerPhase != AB7_BANNER_PHASE_DISMISSING) {
        BOOL isStrip = NO;
        ab7_size_t cSize = ContainerSizeForBannerView(v, &isStrip);
        if (!isStrip && (gBannerPhase == AB7_BANNER_PHASE_SHOWN ||
                         (v.frame.origin.y >= 0.0f && v.frame.origin.y < (CGFloat)(cSize.height * 0.5)))) {
            if (gBannerPhase == AB7_BANNER_PHASE_IDLE) {
                gBannerPhase = AB7_BANNER_PHASE_SHOWN;
            }
            ApplyIOS7BannerShownLayout(v);
        }
    }
}

static void hook_SBBannerContextView_didMoveToWindow(id self, SEL _cmd) {
    if (orig_SBBannerContextView_didMoveToWindow) {
        orig_SBBannerContextView_didMoveToWindow(self, _cmd);
    }
    UIView *v = (UIView *)self;
    if (!v.window || !IsBannerViewMatchingApp(v)) return;
    gActiveBannerView = v;
    EnsureKeyboardObserversInstalled();
    LogBannerHierarchyOnce(v);
    EnsureBannerWindowAndClippingSafe(v);
    if (gBannerPhase == AB7_BANNER_PHASE_IDLE) {
        gBannerPhase = AB7_BANNER_PHASE_PRESENTING;
    }
    CGRect remapped = RemapBannerFrameForView(v, v.frame);
    if (!CGRectEqualToRect(remapped, v.frame)) {
        SetBannerViewFrameDirect(v, remapped);
    }
}

static CGRect hook_SBBannerController_bannerFrameForOrientation(id self, SEL _cmd, long long orientation) {
    ReloadBannerConfigFromDiskIfChanged();
    CGRect origFrame = orig_SBBannerController_bannerFrameForOrientation
        ? orig_SBBannerController_bannerFrameForOrientation(self, _cmd, orientation)
        : CGRectZero;
    UIView *bv = GetBannerViewFromSBBannerController(self);
    BOOL matches = bv ? IsBannerViewMatchingApp(bv) : gActiveBannerMatchesApp;
    if (!matches || origFrame.size.height <= 0.0f) {
        return origFrame;
    }
    ab7_size_t orientedSize = OrientationScreenSizeForOrientation(orientation);
    ab7_rect_t proposed = {
        (double)origFrame.origin.x,
        (double)origFrame.origin.y,
        (double)origFrame.size.width,
        (double)origFrame.size.height
    };
    ab7_rect_t mapped = ab7_banner_remap_top_frame_to_bottom(proposed, orientedSize, &gBannerConfig);
    return CGRectMake((CGFloat)mapped.x,
                      (CGFloat)mapped.y,
                      (CGFloat)mapped.width,
                      (CGFloat)mapped.height);
}

static void hook_SBBannerController_presentBannerForContext(id self, SEL _cmd, id context, long long reason) {
    ReloadBannerConfigFromDiskIfChanged();
    gActiveBannerMatchesApp = IsBannerContextMatchingApp(context);
    if (gActiveBannerMatchesApp) {
        EnsureKeyboardObserversInstalled();
        gBannerPhase = AB7_BANNER_PHASE_PRESENTING;
    }
    if (orig_SBBannerController_presentBannerForContext) {
        orig_SBBannerController_presentBannerForContext(self, _cmd, context, reason);
    }
    UIView *bv = GetBannerViewFromSBBannerController(self);
    if (bv && IsBannerViewMatchingApp(bv)) {
        gActiveBannerView = bv;
        LogBannerHierarchyOnce(bv);
        EnsureBannerWindowAndClippingSafe(bv);
    }
}

static void hook_SBBannerController_performTransition(id self, SEL _cmd, long long transition, BOOL animated, id context, long long reason, id completion) {
    ReloadBannerConfigFromDiskIfChanged();
    if (context) {
        gActiveBannerMatchesApp = IsBannerContextMatchingApp(context);
    }
    UIView *bv = GetBannerViewFromSBBannerController(self);
    BOOL matches = context ? gActiveBannerMatchesApp : (bv ? IsBannerViewMatchingApp(bv) : gActiveBannerMatchesApp);
    if (matches && bv) {
        gActiveBannerView = bv;
        LogBannerHierarchyOnce(bv);
        EnsureBannerWindowAndClippingSafe(bv);
    }
    if (orig_SBBannerController_performTransition) {
        orig_SBBannerController_performTransition(self, _cmd, transition, animated, context, reason, completion);
    }
    if (matches && gBannerPhase == AB7_BANNER_PHASE_PRESENTING) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (gBannerPhase == AB7_BANNER_PHASE_PRESENTING) {
                gBannerPhase = AB7_BANNER_PHASE_SHOWN;
            }
        });
    }
}

static void hook_SBBannerController_dismissBannerWithAnimation(id self, SEL _cmd, BOOL animated, long long reason, BOOL forceEvenIfBusy, id completion) {
    UIView *bv = GetBannerViewFromSBBannerController(self);
    if (bv ? IsBannerViewMatchingApp(bv) : gActiveBannerMatchesApp) {
        gBannerPhase = AB7_BANNER_PHASE_DISMISSING;
    }
    if (orig_SBBannerController_dismissBannerWithAnimation) {
        orig_SBBannerController_dismissBannerWithAnimation(self, _cmd, animated, reason, forceEvenIfBusy, completion);
    }
}

static void hook_SBBannerController_tearDownViewWithReason(id self, SEL _cmd, long long reason) {
    if (orig_SBBannerController_tearDownViewWithReason) {
        orig_SBBannerController_tearDownViewWithReason(self, _cmd, reason);
    }
    gBannerDragging = NO;
    gBannerPhase = AB7_BANNER_PHASE_IDLE;
    gActiveBannerMatchesApp = NO;
}

static void hook_SBBannerController_handleBannerPanGesture(id self, SEL _cmd, id pan) {
    if (ProcessIOS7BannerPan(self, (UIPanGestureRecognizer *)pan)) {
        return;
    }
    if (orig_SBBannerController_handleBannerPanGesture) {
        orig_SBBannerController_handleBannerPanGesture(self, _cmd, pan);
    }
}

/* ==================== Banner Custom Font & Alternating App Icon (iOS 7) ==================== */

static BOOL ShouldCustomizeBannerFont(void) {
    return (gBannerConfig.font_name[0] != '\0' ||
            gBannerConfig.font_size > 0.0 ||
            gBannerConfig.title_font_size > 0.0);
}

static UIFont *BuildBannerFontWithConfig(CGFloat fallbackSize, BOOL isTitle) {
    double cfgSize = isTitle ? gBannerConfig.title_font_size : gBannerConfig.font_size;
    CGFloat targetSize = (cfgSize > 0.0) ? (CGFloat)cfgSize : fallbackSize;
    if (targetSize <= 0.0f) {
        targetSize = isTitle ? 16.0f : 15.0f;
    }
    if (gBannerConfig.font_name[0] != '\0') {
        NSString *name = [NSString stringWithUTF8String:gBannerConfig.font_name];
        if (name.length > 0) {
            UIFont *custom = [UIFont fontWithName:name size:targetSize];
            if (custom) {
                return custom;
            }
        }
    }
    return isTitle ? [UIFont boldSystemFontOfSize:targetSize] : [UIFont systemFontOfSize:targetSize];
}

static NSAttributedString *AttributedStringWithCustomFont(NSAttributedString *src, BOOL isTitle, CGFloat defaultPt) {
    if (![src isKindOfClass:[NSAttributedString class]] || src.length == 0) {
        return nil;
    }
    CGFloat existingPt = defaultPt;
    NSRange effRange = NSMakeRange(0, 0);
    id existingFont = [src attribute:NSFontAttributeName atIndex:0 effectiveRange:&effRange];
    if ([existingFont isKindOfClass:[UIFont class]] && [(UIFont *)existingFont pointSize] > 0.0f) {
        existingPt = [(UIFont *)existingFont pointSize];
    }
    UIFont *font = BuildBannerFontWithConfig(existingPt, isTitle);
    if (!font) {
        return nil;
    }
    if ([existingFont isKindOfClass:[UIFont class]] &&
        [(UIFont *)existingFont isEqual:font] &&
        effRange.location == 0 &&
        effRange.length == src.length) {
        return nil;
    }
    NSMutableAttributedString *mut = [[NSMutableAttributedString alloc] initWithAttributedString:src];
    [mut addAttribute:NSFontAttributeName value:font range:NSMakeRange(0, mut.length)];
    return [mut copy];
}

static void RetainSwapObjectIvar(id target, Ivar ivar, id newVal) {
    if (!target || !ivar) return;
    ptrdiff_t off = ivar_getOffset(ivar);
    void **loc = (void **)((uint8_t *)(__bridge void *)target + off);
    void *old = *loc;
    if (old == (__bridge void *)newVal) {
        return;
    }
    *loc = newVal ? (void *)CFBridgingRetain(newVal) : NULL;
    if (old) {
        CFRelease(old);
    }
}

static void ApplyCustomFontToAttributedIvar(id target, const char *ivarName, BOOL isTitle, CGFloat defaultPt) {
    if (!target || !ivarName) return;
    Ivar ivar = class_getInstanceVariable(object_getClass(target), ivarName);
    if (!ivar) return;
    id val = object_getIvar(target, ivar);
    if ([val isKindOfClass:[NSAttributedString class]]) {
        NSAttributedString *updated = AttributedStringWithCustomFont((NSAttributedString *)val, isTitle, defaultPt);
        if (updated) {
            RetainSwapObjectIvar(target, ivar, updated);
        }
    }
}

static void ApplyFallbackFontToLabelTree(UIView *root) {
    if (!root || !ShouldCustomizeBannerFont()) return;
    UIFont *bodyFont = BuildBannerFontWithConfig(15.0f, NO);
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *lbl = (UILabel *)sub;
            if (bodyFont && (!lbl.font || ![lbl.font isEqual:bodyFont])) {
                lbl.font = bodyFont;
            }
        }
        if (sub.subviews.count > 0) {
            ApplyFallbackFontToLabelTree(sub);
        }
    }
}

static void ApplyCustomFontsToDefaultBannerTextView(UIView *textView) {
    if (!textView || !IsBannerViewMatchingApp(textView)) return;

    Ivar relIvar = class_getInstanceVariable(object_getClass(textView), "_relevanceDateLabel");
    if (relIvar) {
        id relObj = object_getIvar(textView, relIvar);
        if ([relObj isKindOfClass:[UIView class]]) {
            ((UIView *)relObj).hidden = gBannerConfig.show_title ? NO : YES;
        }
    }

    if (!gBannerConfig.show_title) {
        Ivar pIvar = class_getInstanceVariable(object_getClass(textView), "_primaryTextAttributedString");
        if (pIvar) RetainSwapObjectIvar(textView, pIvar, nil);
        Ivar pcIvar = class_getInstanceVariable(object_getClass(textView), "_primaryTextAttributedStringComponent");
        if (pcIvar) RetainSwapObjectIvar(textView, pcIvar, nil);
    }

    if (ShouldCustomizeBannerFont()) {
        if (gBannerConfig.show_title) {
            ApplyCustomFontToAttributedIvar(textView, "_primaryTextAttributedString", YES, 16.0f);
            ApplyCustomFontToAttributedIvar(textView, "_primaryTextAttributedStringComponent", YES, 16.0f);
        }
        ApplyCustomFontToAttributedIvar(textView, "_secondaryTextAttributedString", NO, 15.0f);
        ApplyFallbackFontToLabelTree(textView);
    }
    [textView setNeedsDisplay];
}

static void hook_SBDefaultBannerTextView_setPrimaryText(id self, SEL _cmd, id text) {
    if (orig_SBDefaultBannerTextView_setPrimaryText) {
        orig_SBDefaultBannerTextView_setPrimaryText(self, _cmd, text);
    }
    ApplyCustomFontsToDefaultBannerTextView((UIView *)self);
}

static void hook_SBDefaultBannerTextView_setSecondaryText(id self, SEL _cmd, id text) {
    if (orig_SBDefaultBannerTextView_setSecondaryText) {
        orig_SBDefaultBannerTextView_setSecondaryText(self, _cmd, text);
    }
    ApplyCustomFontsToDefaultBannerTextView((UIView *)self);
}

static void hook_SBDefaultBannerTextView_setSecondaryTextItalic(id self, SEL _cmd, id text, BOOL italicized) {
    if (orig_SBDefaultBannerTextView_setSecondaryTextItalic) {
        orig_SBDefaultBannerTextView_setSecondaryTextItalic(self, _cmd, text, italicized);
    }
    ApplyCustomFontsToDefaultBannerTextView((UIView *)self);
}

static id hook_SBDefaultBannerTextView_primaryAttributedString(id self, SEL _cmd) {
    if (IsBannerViewMatchingApp((UIView *)self) && !gBannerConfig.show_title) {
        return nil;
    }
    id orig = orig_SBDefaultBannerTextView_primaryAttributedString
        ? orig_SBDefaultBannerTextView_primaryAttributedString(self, _cmd)
        : nil;
    if (!IsBannerViewMatchingApp((UIView *)self) ||
        !ShouldCustomizeBannerFont() ||
        ![orig isKindOfClass:[NSAttributedString class]]) {
        return orig;
    }
    NSAttributedString *updated = AttributedStringWithCustomFont((NSAttributedString *)orig, YES, 16.0f);
    return updated ?: orig;
}

static void hook_SBDefaultBannerTextView_layoutSubviews(id self, SEL _cmd) {
    if (orig_SBDefaultBannerTextView_layoutSubviews) {
        orig_SBDefaultBannerTextView_layoutSubviews(self, _cmd);
    }
    ApplyCustomFontsToDefaultBannerTextView((UIView *)self);
}

static void ApplyNoIconAndTextLayoutToDefaultBannerView(UIView *bannerView, id context) {
    if (!bannerView) return;
    id ctx = context;
    if (!ctx) {
        Ivar ctxIvar = class_getInstanceVariable(object_getClass(bannerView), "_context");
        if (ctxIvar) {
            ctx = object_getIvar(bannerView, ctxIvar);
        }
        SEL ctxSel = NSSelectorFromString(@"bannerContext");
        if (!ctx && [bannerView respondsToSelector:ctxSel]) {
            ctx = ((id (*)(id, SEL))[bannerView methodForSelector:ctxSel])(bannerView, ctxSel);
        }
    }
    BOOL matches = ctx ? IsBannerContextMatchingApp(ctx) : IsBannerViewMatchingApp(bannerView);
    if (!matches) {
        return;
    }

    /* Completely remove notification icon for matched apps */
    Ivar iconIvar = class_getInstanceVariable(object_getClass(bannerView), "_iconImageView");
    if (iconIvar) {
        id iconObj = object_getIvar(bannerView, iconIvar);
        if ([iconObj isKindOfClass:[UIImageView class]]) {
            UIImageView *iconView = (UIImageView *)iconObj;
            iconView.hidden = YES;
            iconView.image = nil;
            iconView.frame = CGRectZero;
        }
    }

    Ivar tvIvar = class_getInstanceVariable(object_getClass(bannerView), "_textView");
    if (tvIvar) {
        id tvObj = object_getIvar(bannerView, tvIvar);
        if ([tvObj isKindOfClass:[UIView class]]) {
            UIView *textView = (UIView *)tvObj;
            ApplyCustomFontsToDefaultBannerTextView(textView);

            CGRect bBounds = bannerView.bounds;
            if (bBounds.size.width > 0.0f && bBounds.size.height > 0.0f) {
                double contentH = (double)bBounds.size.height;
                if (!gBannerConfig.show_title) {
                    Ivar secIvar = class_getInstanceVariable(object_getClass(textView), "_secondaryTextAttributedString");
                    id secAttr = secIvar ? object_getIvar(textView, secIvar) : nil;
                    double availW = (double)bBounds.size.width - 32.0;
                    if (availW < 40.0) availW = (double)bBounds.size.width;
                    if ([secAttr isKindOfClass:[NSAttributedString class]] && [(NSAttributedString *)secAttr length] > 0) {
                        CGRect measured = [(NSAttributedString *)secAttr
                            boundingRectWithSize:CGSizeMake((CGFloat)availW, bBounds.size.height)
                                         options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
                                         context:nil];
                        contentH = ceil((double)measured.size.height) + 6.0;
                    } else {
                        double fs = (gBannerConfig.font_size > 0.0) ? gBannerConfig.font_size : 15.0;
                        contentH = fs * 1.35 + 6.0;
                    }
                }
                ab7_rect_t targetRect = ab7_banner_compute_centered_text_rect(
                    (ab7_size_t){ (double)bBounds.size.width, (double)bBounds.size.height },
                    contentH,
                    16.0,
                    gBannerConfig.show_title);
                CGRect desiredFrame = CGRectMake((CGFloat)targetRect.x,
                                                 (CGFloat)targetRect.y,
                                                 (CGFloat)targetRect.width,
                                                 (CGFloat)targetRect.height);
                if (!CGRectEqualToRect(textView.frame, desiredFrame)) {
                    textView.frame = desiredFrame;
                    [textView setNeedsDisplay];
                }
            }
        }
    }
}

static void hook_SBDefaultBannerView_didMoveToWindow(id self, SEL _cmd) {
    if (orig_SBDefaultBannerView_didMoveToWindow) {
        orig_SBDefaultBannerView_didMoveToWindow(self, _cmd);
    }
    ReloadBannerConfigFromDiskIfChanged();
    ApplyNoIconAndTextLayoutToDefaultBannerView((UIView *)self, nil);
}

static void hook_SBDefaultBannerView_layoutSubviews(id self, SEL _cmd) {
    if (orig_SBDefaultBannerView_layoutSubviews) {
        orig_SBDefaultBannerView_layoutSubviews(self, _cmd);
    }
    ApplyNoIconAndTextLayoutToDefaultBannerView((UIView *)self, nil);
}

static void InstallHookIfPresent(Class cls, SEL sel, IMP hookImp, IMP *origOut) {
    if (!cls || !sel || !hookImp) return;
    if (class_getInstanceMethod(cls, sel)) {
        MSHookMessageEx(cls, sel, hookImp, origOut);
    }
}

__attribute__((constructor))
static void AirBanner7Init(void) {
    NSString *bundleId = [[NSBundle mainBundle] bundleIdentifier];
    if (!bundleId || ![bundleId isEqualToString:@"com.apple.springboard"]) {
        return;
    }

    ab7_banner_store_init_defaults(&gBannerStore);
    ab7_banner_config_init(&gBannerConfig);
    gEnabled = ReadDiskState();
    notify_register_dispatch(kNotifyStateSync, &gToggleWatchToken, dispatch_get_main_queue(), ^(int token) {
        gEnabled = ReadDiskState();
        if (!gEnabled) gActiveBannerMatchesApp = NO;
        ReloadBannerIconFromModel();
    });

    /* Icon & App Launch Hooks */
    Class baseIconClass = objc_getClass("SBIcon");
    SEL allowsUninstallSel = NSSelectorFromString(@"allowsUninstall");
    if (baseIconClass) {
        InstallHookIfPresent(baseIconClass, allowsUninstallSel,
                             (IMP)hook_SBIcon_allowsUninstall, (IMP *)&orig_SBIcon_allowsUninstall);
    }

    Class leafIconClass = objc_getClass("SBLeafIcon");
    if (leafIconClass) {
        Method mLeafAllows = class_getInstanceMethod(leafIconClass, allowsUninstallSel);
        Class leafSuper = class_getSuperclass(leafIconClass);
        Method mLeafSuperAllows = leafSuper ? class_getInstanceMethod(leafSuper, allowsUninstallSel) : NULL;
        if (mLeafAllows && mLeafAllows != mLeafSuperAllows) {
            MSHookMessageEx(leafIconClass, allowsUninstallSel,
                            (IMP)hook_SBLeafIcon_allowsUninstall, (IMP *)&orig_SBLeafIcon_allowsUninstall);
        }
    }

    Class iconClass = objc_getClass("SBApplicationIcon");
    if (iconClass) {
        InstallHookIfPresent(iconClass, @selector(generateIconImage:),
                             (IMP)hook_SBApplicationIcon_generateIconImage, (IMP *)&orig_SBApplicationIcon_generateIconImage);
        InstallHookIfPresent(iconClass, @selector(launchFromLocation:),
                             (IMP)hook_SBApplicationIcon_launchFromLocation, (IMP *)&orig_SBApplicationIcon_launchFromLocation);
        InstallHookIfPresent(iconClass, @selector(launchFromLocation:context:),
                             (IMP)hook_SBApplicationIcon_launchFromLocationContext, (IMP *)&orig_SBApplicationIcon_launchFromLocationContext);
        InstallHookIfPresent(iconClass, @selector(badgeNumberOrString),
                             (IMP)hook_SBApplicationIcon_badgeNumberOrString, (IMP *)&orig_SBApplicationIcon_badgeNumberOrString);
        Method mAllows = class_getInstanceMethod(iconClass, allowsUninstallSel);
        Class superCls = class_getSuperclass(iconClass);
        Method mSuperAllows = superCls ? class_getInstanceMethod(superCls, allowsUninstallSel) : NULL;
        if (mAllows && mAllows != mSuperAllows) {
            MSHookMessageEx(iconClass, allowsUninstallSel,
                            (IMP)hook_SBApplicationIcon_allowsUninstall, (IMP *)&orig_SBApplicationIcon_allowsUninstall);
        }
    }

    Class sbAppClass = objc_getClass("SBApplication");
    if (sbAppClass) {
        InstallHookIfPresent(sbAppClass, NSSelectorFromString(@"iconAllowsUninstall:"),
                             (IMP)hook_SBApplication_iconAllowsUninstall, (IMP *)&orig_SBApplication_iconAllowsUninstall);
    }

    Class sbIconViewClass = objc_getClass("SBIconView");
    if (sbIconViewClass) {
        InstallHookIfPresent(sbIconViewClass, NSSelectorFromString(@"_updateCloseBoxAnimated:"),
                             (IMP)hook_SBIconView_updateCloseBoxAnimated, (IMP *)&orig_SBIconView_updateCloseBoxAnimated);
    }


    Class iconControllerClass = objc_getClass("SBIconController");
    if (iconControllerClass) {
        InstallHookIfPresent(iconControllerClass, @selector(iconTapped:),
                             (IMP)hook_SBIconController_iconTapped, (IMP *)&orig_SBIconController_iconTapped);
        InstallHookIfPresent(iconControllerClass, @selector(_launchIcon:),
                             (IMP)hook_SBIconController_launchIcon, (IMP *)&orig_SBIconController_launchIcon);
    }

    Class uiControllerClass = objc_getClass("SBUIController");
    if (uiControllerClass) {
        InstallHookIfPresent(uiControllerClass, @selector(activateApplicationAnimated:),
                             (IMP)hook_SBUIController_activateApplicationAnimated, (IMP *)&orig_SBUIController_activateApplicationAnimated);
    }

    /* Bottom Banner Hooks */
    Class bannerViewCls = objc_getClass("SBBannerContainerView");
    if (bannerViewCls) {
        InstallHookIfPresent(bannerViewCls, @selector(layoutSubviews),
                             (IMP)hook_SBBannerContainerView_layoutSubviews, (IMP *)&orig_SBBannerContainerView_layoutSubviews);
        InstallHookIfPresent(bannerViewCls, NSSelectorFromString(@"_handlePanGesture:"),
                             (IMP)hook_SBBannerContainerView_handlePanGesture, (IMP *)&orig_SBBannerContainerView_handlePanGesture);
        InstallHookIfPresent(bannerViewCls, NSSelectorFromString(@"handlePan:"),
                             (IMP)hook_SBBannerContainerView_handlePan, (IMP *)&orig_SBBannerContainerView_handlePan);
    }

    Class bannerVCCls = objc_getClass("SBBannerContainerViewController");
    if (bannerVCCls) {
        InstallHookIfPresent(bannerVCCls, @selector(viewDidLoad),
                             (IMP)hook_SBBannerContainerVC_viewDidLoad, (IMP *)&orig_SBBannerContainerVC_viewDidLoad);
        InstallHookIfPresent(bannerVCCls, @selector(viewWillAppear:),
                             (IMP)hook_SBBannerContainerVC_viewWillAppear, (IMP *)&orig_SBBannerContainerVC_viewWillAppear);
        InstallHookIfPresent(bannerVCCls, @selector(viewDidAppear:),
                             (IMP)hook_SBBannerContainerVC_viewDidAppear, (IMP *)&orig_SBBannerContainerVC_viewDidAppear);
        InstallHookIfPresent(bannerVCCls, @selector(viewDidLayoutSubviews),
                             (IMP)hook_SBBannerContainerVC_viewDidLayoutSubviews, (IMP *)&orig_SBBannerContainerVC_viewDidLayoutSubviews);
        InstallHookIfPresent(bannerVCCls, @selector(willAnimateRotationToInterfaceOrientation:duration:),
                             (IMP)hook_SBBannerContainerVC_willAnimateRotation, (IMP *)&orig_SBBannerContainerVC_willAnimateRotation);
        InstallHookIfPresent(bannerVCCls, NSSelectorFromString(@"_handleBannerViewPanGesture:"),
                             (IMP)hook_SBBannerContainerVC_handleBannerPan, (IMP *)&orig_SBBannerContainerVC_handleBannerPan);
        InstallHookIfPresent(bannerVCCls, NSSelectorFromString(@"handlePan:"),
                             (IMP)hook_SBBannerContainerVC_handlePan, (IMP *)&orig_SBBannerContainerVC_handlePan);
        InstallHookIfPresent(bannerVCCls, NSSelectorFromString(@"presentBannerView:completion:"),
                             (IMP)hook_SBBannerContainerVC_presentBannerView, (IMP *)&orig_SBBannerContainerVC_presentBannerView);
        InstallHookIfPresent(bannerVCCls, NSSelectorFromString(@"dismissBannerViewWithReason:completion:"),
                             (IMP)hook_SBBannerContainerVC_dismissBannerWithReason, (IMP *)&orig_SBBannerContainerVC_dismissBannerWithReason);
        InstallHookIfPresent(bannerVCCls, NSSelectorFromString(@"_tryToDismissWithAnimation:reason:"),
                             (IMP)hook_SBBannerContainerVC_tryToDismiss, (IMP *)&orig_SBBannerContainerVC_tryToDismiss);
    }

    /* iOS 7 Bottom Banner Hooks (SBBannerController + SBBannerContextView) */
    Class ctxBannerCls = objc_getClass("SBBannerContextView");
    if (ctxBannerCls) {
        InstallHookIfPresent(ctxBannerCls, @selector(setFrame:),
                             (IMP)hook_SBBannerContextView_setFrame, (IMP *)&orig_SBBannerContextView_setFrame);
        InstallHookIfPresent(ctxBannerCls, @selector(setCenter:),
                             (IMP)hook_SBBannerContextView_setCenter, (IMP *)&orig_SBBannerContextView_setCenter);
        InstallHookIfPresent(ctxBannerCls, @selector(layoutSubviews),
                             (IMP)hook_SBBannerContextView_layoutSubviews, (IMP *)&orig_SBBannerContextView_layoutSubviews);
        InstallHookIfPresent(ctxBannerCls, @selector(didMoveToWindow),
                             (IMP)hook_SBBannerContextView_didMoveToWindow, (IMP *)&orig_SBBannerContextView_didMoveToWindow);
    }

    Class sbBannerCtrlCls = objc_getClass("SBBannerController");
    if (sbBannerCtrlCls) {
        InstallHookIfPresent(sbBannerCtrlCls, NSSelectorFromString(@"_bannerFrameForOrientation:"),
                             (IMP)hook_SBBannerController_bannerFrameForOrientation, (IMP *)&orig_SBBannerController_bannerFrameForOrientation);
        InstallHookIfPresent(sbBannerCtrlCls, NSSelectorFromString(@"_presentBannerForContext:reason:"),
                             (IMP)hook_SBBannerController_presentBannerForContext, (IMP *)&orig_SBBannerController_presentBannerForContext);
        InstallHookIfPresent(sbBannerCtrlCls, NSSelectorFromString(@"_performTransition:withAnimation:context:reason:completion:"),
                             (IMP)hook_SBBannerController_performTransition, (IMP *)&orig_SBBannerController_performTransition);
        InstallHookIfPresent(sbBannerCtrlCls, NSSelectorFromString(@"_dismissBannerWithAnimation:reason:forceEvenIfBusy:completion:"),
                             (IMP)hook_SBBannerController_dismissBannerWithAnimation, (IMP *)&orig_SBBannerController_dismissBannerWithAnimation);
        InstallHookIfPresent(sbBannerCtrlCls, NSSelectorFromString(@"_tearDownViewWithReason:"),
                             (IMP)hook_SBBannerController_tearDownViewWithReason, (IMP *)&orig_SBBannerController_tearDownViewWithReason);
        InstallHookIfPresent(sbBannerCtrlCls, NSSelectorFromString(@"_handleBannerPanGesture:"),
                             (IMP)hook_SBBannerController_handleBannerPanGesture, (IMP *)&orig_SBBannerController_handleBannerPanGesture);
    }

    Class defTextCls = objc_getClass("SBDefaultBannerTextView");
    if (defTextCls) {
        InstallHookIfPresent(defTextCls, NSSelectorFromString(@"setPrimaryText:"),
                             (IMP)hook_SBDefaultBannerTextView_setPrimaryText, (IMP *)&orig_SBDefaultBannerTextView_setPrimaryText);
        InstallHookIfPresent(defTextCls, NSSelectorFromString(@"setSecondaryText:"),
                             (IMP)hook_SBDefaultBannerTextView_setSecondaryText, (IMP *)&orig_SBDefaultBannerTextView_setSecondaryText);
        InstallHookIfPresent(defTextCls, NSSelectorFromString(@"setSecondaryText:italicized:"),
                             (IMP)hook_SBDefaultBannerTextView_setSecondaryTextItalic, (IMP *)&orig_SBDefaultBannerTextView_setSecondaryTextItalic);
        InstallHookIfPresent(defTextCls, NSSelectorFromString(@"_primaryTextAttributedString"),
                             (IMP)hook_SBDefaultBannerTextView_primaryAttributedString, (IMP *)&orig_SBDefaultBannerTextView_primaryAttributedString);
        InstallHookIfPresent(defTextCls, @selector(layoutSubviews),
                             (IMP)hook_SBDefaultBannerTextView_layoutSubviews, (IMP *)&orig_SBDefaultBannerTextView_layoutSubviews);
    }

    Class defBannerCls = objc_getClass("SBDefaultBannerView");
    if (defBannerCls) {
        InstallHookIfPresent(defBannerCls, @selector(didMoveToWindow),
                             (IMP)hook_SBDefaultBannerView_didMoveToWindow, (IMP *)&orig_SBDefaultBannerView_didMoveToWindow);
        InstallHookIfPresent(defBannerCls, @selector(layoutSubviews),
                             (IMP)hook_SBDefaultBannerView_layoutSubviews, (IMP *)&orig_SBDefaultBannerView_layoutSubviews);
    }

    ReloadBannerConfigFromDiskIfChanged();
}
