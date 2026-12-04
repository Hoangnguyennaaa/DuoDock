#import "Tweak.h"

// MARK: - Device & Safe KVC Helpers
static inline BOOL isPadDevice(void) {
    return ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad);
}

static inline id safeValueForKey(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (NSException *e) {
        return nil;
    }
}

static inline BOOL isLandscapeForView(UIView *view) {
    if (view && view.window) {
        if (@available(iOS 13.0, *)) {
            UIWindowScene *scene = view.window.windowScene;
            if (scene && scene.interfaceOrientation != UIInterfaceOrientationUnknown) {
                return UIInterfaceOrientationIsLandscape(scene.interfaceOrientation);
            }
        }
        CGSize wb = view.window.bounds.size;
        if (wb.width > 0 && wb.height > 0 && fabs(wb.width - wb.height) > 1.0) {
            return wb.width > wb.height;
        }
    }
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                if (ws.activationState == UISceneActivationStateForegroundActive &&
                    ws.interfaceOrientation != UIInterfaceOrientationUnknown) {
                    return UIInterfaceOrientationIsLandscape(ws.interfaceOrientation);
                }
            }
        }
    }
    CGSize sb = [UIScreen mainScreen].bounds.size;
    return sb.width > sb.height;
}

// MARK: - Global Configurations
static BOOL kEnabled = YES;
static NSInteger kDockSide = 1; // 0 = Trái (Left), 1 = Phải (Right)
static NSInteger kDockIconCount = 6;
static CGFloat kDockIconScale = 0.88;
static CGFloat kDockWidth = 82.0;
static CGFloat kDockHeightPortrait = 480.0;
static CGFloat kDockHeightLandscape = 380.0;
static BOOL kAutoOrientationAdapt = YES;
static CGFloat kEdgeMargin = 14.0;
static CGFloat kVerticalOffset = 0.0;
static CGFloat kCornerRadius = 41.0;

// iPad Specific Behavior
static BOOL kShowRecentApps = NO;
static BOOL kDockInApps = YES;

// Deep Dock Styling (Solo & Liquid Glass)
static BOOL kDockBlurEnabled = YES;
static NSInteger kDockBlurStyle = 4; // 0=Tối, 1=Sáng, 2=Siêu Mỏng, 3=Trong Suốt, 4=Liquid Glass (Solo)
static CGFloat kDockBlurAlpha = 0.86;
static BOOL kDockBorderEnabled = YES;
static CGFloat kDockBorderWidth = 1.0;
static BOOL kDockShadowEnabled = YES;
static BOOL kHideDockLabels = YES;
static BOOL kHideHomeLabels = NO;

// Home Screen Layout (Portrait & Landscape optimized for iPad Gen 9)
static BOOL kHomeCompressGrid = YES;
static CGFloat kHomeSideInsetPortrait = 104.0;
static CGFloat kHomeSideInsetLandscape = 104.0;
static BOOL kExpandBottomRows = YES;

// Spotlight Search Button
static BOOL kShowSearchButton = YES;
static NSInteger kSearchButtonPosition = 0; // 0 = Tự động, 1 = Dưới Dock, 2 = Trên Dock
static CGFloat kSearchButtonSize = 52.0;
static CGFloat kSearchButtonOffsetY = 0.0;
static BOOL kSearchSyncWithDock = YES;
static NSInteger kSearchIconColor = 0; // 0=Trắng, 1=Đen, 2=Xám, 3=Xanh, 4=Đỏ, 5=Tự Động

// Solo-Inspired Top Carousel Hub
static BOOL kCarouselEnabled = YES;
static BOOL kCarouselShowInLandscape = YES;
static CGFloat kCarouselHeightPortrait = 78.0;
static CGFloat kCarouselHeightLandscape = 66.0;

// Tags & Weak Runtime State
static const NSInteger kDuoDockPlatterTag = 998811;
static const NSInteger kDuoDockSearchButtonTag = 998822;
static const NSInteger kDuoDockCarouselTag = 998833;

static __weak DuoDockSearchButton *gDuoDockSearchButton = nil;
static __weak DuoDockCarouselView *gDuoDockCarousel = nil;
static __weak SBFloatingDockViewController *gFloatingDockVC = nil;
static __weak UIViewController *gFloatingDockRootVC = nil;
static CGRect gLastAppleDockFrame = {0};
static BOOL gHasAppleDockFrame = NO;
static BOOL gApplyingDockFrame = NO;

// MARK: - MediaRemote Dynamic Loader
typedef void (*MRGetNowPlayingInfoFunc)(dispatch_queue_t queue, void (^completion)(CFDictionaryRef information));
typedef Boolean (*MRSendCommandFunc)(uint32_t command, CFDictionaryRef options);
typedef void (*MRRegisterNotificationsFunc)(dispatch_queue_t queue);

static MRGetNowPlayingInfoFunc fnMRGetNowPlayingInfo = NULL;
static MRSendCommandFunc fnMRSendCommand = NULL;
static MRRegisterNotificationsFunc fnMRRegisterNotifications = NULL;

static void initMediaRemote(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (handle) {
            fnMRGetNowPlayingInfo = (MRGetNowPlayingInfoFunc)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
            fnMRSendCommand = (MRSendCommandFunc)dlsym(handle, "MRMediaRemoteSendCommand");
            fnMRRegisterNotifications = (MRRegisterNotificationsFunc)dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications");
            if (fnMRRegisterNotifications) {
                fnMRRegisterNotifications(dispatch_get_main_queue());
            }
        }
    });
}

// MARK: - Preference Helpers
static id getPref(NSString *key, id defaultVal) {
    CFPreferencesAppSynchronize(PREF_DOMAIN);
    CFPropertyListRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, PREF_DOMAIN);
    if (val) {
        return (__bridge_transfer id)val;
    }
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:PREF_PATH_ROOTLESS]
                      ?: [NSDictionary dictionaryWithContentsOfFile:PREF_PATH_ROOTHIDE]
                      ?: [NSDictionary dictionaryWithContentsOfFile:PREF_PATH_ROOTFUL];
    if (dict && dict[key] != nil) {
        return dict[key];
    }
    return defaultVal;
}

static void savePref(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, PREF_DOMAIN);
    CFPreferencesAppSynchronize(PREF_DOMAIN);
    
    NSString *path = PREF_PATH_ROOTLESS;
    NSString *dir = [path stringByDeletingLastPathComponent];
    if (![[NSFileManager defaultManager] fileExistsAtPath:dir]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithContentsOfFile:path] ?: [NSMutableDictionary dictionary];
    if (value) {
        settings[key] = value;
    } else {
        [settings removeObjectForKey:key];
    }
    [settings writeToFile:path atomically:YES];
}

static void loadPreferences(void) {
    BOOL pad = isPadDevice();
    
    kEnabled = [getPref(@"enabled", @YES) boolValue];
    kDockSide = [getPref(@"dockSide", @1) integerValue];
    kDockIconCount = [getPref(@"dockIconCount", pad ? @6 : @4) integerValue];
    kDockIconScale = [getPref(@"dockIconScale", pad ? @(0.88) : @(0.85)) doubleValue];
    kDockWidth = [getPref(@"dockWidth", pad ? @(82.0) : @(74.0)) doubleValue];
    
    id legacyHeight = getPref(@"dockHeight", nil);
    kDockHeightPortrait = [getPref(@"dockHeightPortrait", legacyHeight ?: (pad ? @(480.0) : @(320.0))) doubleValue];
    kDockHeightLandscape = [getPref(@"dockHeightLandscape", pad ? @(380.0) : @(240.0)) doubleValue];
    kAutoOrientationAdapt = [getPref(@"autoOrientationAdapt", @YES) boolValue];
    
    id legacyMargin = getPref(@"rightMargin", nil);
    kEdgeMargin = [getPref(@"edgeMargin", legacyMargin ?: (pad ? @(14.0) : @(10.0))) doubleValue];
    kVerticalOffset = [getPref(@"verticalOffset", @(0.0)) doubleValue];
    kCornerRadius = [getPref(@"cornerRadius", pad ? @(41.0) : @(37.0)) doubleValue];
    
    kShowRecentApps = [getPref(@"showRecentApps", @NO) boolValue];
    kDockInApps = [getPref(@"dockInApps", @YES) boolValue];
    
    kDockBlurEnabled = [getPref(@"dockBlurEnabled", @YES) boolValue];
    kDockBlurStyle = [getPref(@"dockBlurStyle", @4) integerValue];
    kDockBlurAlpha = [getPref(@"dockBlurAlpha", @(0.86)) doubleValue];
    kDockBorderEnabled = [getPref(@"dockBorderEnabled", @YES) boolValue];
    kDockBorderWidth = [getPref(@"dockBorderWidth", @(1.0)) doubleValue];
    kDockShadowEnabled = [getPref(@"dockShadowEnabled", @YES) boolValue];
    kHideDockLabels = [getPref(@"hideDockLabels", @YES) boolValue];
    kHideHomeLabels = [getPref(@"hideHomeLabels", @NO) boolValue];
    
    kHomeCompressGrid = [getPref(@"homeCompressGrid", @YES) boolValue];
    id legacyInset = getPref(@"homeRightInset", nil);
    kHomeSideInsetPortrait = [getPref(@"homeSideInsetPortrait", legacyInset ?: (pad ? @(104.0) : @(84.0))) doubleValue];
    kHomeSideInsetLandscape = [getPref(@"homeSideInsetLandscape", legacyInset ?: (pad ? @(104.0) : @(84.0))) doubleValue];
    kExpandBottomRows = [getPref(@"expandBottomRows", @YES) boolValue];
    
    kShowSearchButton = [getPref(@"showSearchButton", @YES) boolValue];
    kSearchButtonPosition = [getPref(@"searchButtonPosition", @0) integerValue];
    kSearchButtonSize = [getPref(@"searchButtonSize", pad ? @(52.0) : @(48.0)) doubleValue];
    kSearchButtonOffsetY = [getPref(@"searchButtonOffsetY", @(0.0)) doubleValue];
    kSearchSyncWithDock = [getPref(@"searchSyncWithDock", @YES) boolValue];
    kSearchIconColor = [getPref(@"searchIconColor", @0) integerValue];
    
    kCarouselEnabled = [getPref(@"carouselEnabled", @YES) boolValue];
    kCarouselShowInLandscape = [getPref(@"carouselShowInLandscape", @YES) boolValue];
    kCarouselHeightPortrait = [getPref(@"carouselHeightPortrait", pad ? @(78.0) : @(76.0)) doubleValue];
    kCarouselHeightLandscape = [getPref(@"carouselHeightLandscape", pad ? @(66.0) : @(62.0)) doubleValue];
}

// MARK: - Respring Implementation
static void triggerRespring(void) {
    pid_t pid;
    const char *args_sbreload_rootless[] = {"/var/jb/usr/bin/sbreload", NULL};
    if (access("/var/jb/usr/bin/sbreload", X_OK) == 0) {
        posix_spawn(&pid, "/var/jb/usr/bin/sbreload", NULL, NULL, (char *const *)args_sbreload_rootless, NULL);
        return;
    }
    const char *args_sbreload[] = {"/usr/bin/sbreload", NULL};
    if (access("/usr/bin/sbreload", X_OK) == 0) {
        posix_spawn(&pid, "/usr/bin/sbreload", NULL, NULL, (char *const *)args_sbreload, NULL);
        return;
    }
    const char *args_killall[] = {"/var/jb/usr/bin/killall", "-9", "SpringBoard", NULL};
    if (access("/var/jb/usr/bin/killall", X_OK) == 0) {
        posix_spawn(&pid, "/var/jb/usr/bin/killall", NULL, NULL, (char *const *)args_killall, NULL);
        return;
    }
    const char *args_killall_sys[] = {"/usr/bin/killall", "-9", "SpringBoard", NULL};
    posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, (char *const *)args_killall_sys, NULL);
    exit(0);
}

// MARK: - Glass Styling Helper
static void applyDuoDockGlassStyleToView(UIView *hostView, UIVisualEffectView *blurView, CGFloat cornerRadius, BOOL isPillEdgeShadow, BOOL syncWithDock) {
    if (!hostView) return;
    
    hostView.layer.cornerRadius = cornerRadius;
    if (@available(iOS 13.0, *)) {
        hostView.layer.cornerCurve = kCACornerCurveContinuous;
    }
    
    BOOL useBorder = syncWithDock ? kDockBorderEnabled : YES;
    CGFloat borderW = syncWithDock ? kDockBorderWidth : 0.8;
    BOOL useShadow = syncWithDock ? kDockShadowEnabled : YES;
    BOOL useBlur = syncWithDock ? kDockBlurEnabled : YES;
    NSInteger style = syncWithDock ? kDockBlurStyle : 0;
    CGFloat alpha = syncWithDock ? kDockBlurAlpha : 0.85;
    
    if (useBorder) {
        if (style == 4) {
            hostView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.42].CGColor;
            hostView.layer.borderWidth = MAX(borderW, 0.9);
        } else if (style == 1) {
            hostView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;
            hostView.layer.borderWidth = borderW;
        } else {
            hostView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.30].CGColor;
            hostView.layer.borderWidth = borderW;
        }
    } else {
        hostView.layer.borderWidth = 0.0;
    }
    
    if (useShadow) {
        hostView.layer.shadowColor = [UIColor blackColor].CGColor;
        hostView.layer.shadowOpacity = (style == 4) ? 0.28 : 0.35;
        hostView.layer.shadowRadius = (style == 4) ? 14.0 : 10.0;
        CGFloat offsetX = isPillEdgeShadow ? (kDockSide == 0 ? 3.0 : -3.0) : 0.0;
        hostView.layer.shadowOffset = CGSizeMake(offsetX, 4.0);
        hostView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:hostView.bounds cornerRadius:cornerRadius].CGPath;
    } else {
        hostView.layer.shadowOpacity = 0.0;
    }
    
    if (blurView) {
        blurView.frame = hostView.bounds;
        blurView.layer.cornerRadius = cornerRadius;
        if (@available(iOS 13.0, *)) {
            blurView.layer.cornerCurve = kCACornerCurveContinuous;
        }
        blurView.layer.masksToBounds = YES;
        blurView.clipsToBounds = YES;
        
        if (!useBlur || style == 3) {
            blurView.hidden = YES;
        } else {
            blurView.hidden = NO;
            blurView.alpha = alpha;
            
            UIBlurEffectStyle blurEffectStyle = UIBlurEffectStyleSystemChromeMaterialDark;
            UIColor *tintOverlay = [UIColor colorWithWhite:0.0 alpha:0.26];
            
            if (style == 1) {
                blurEffectStyle = UIBlurEffectStyleSystemChromeMaterialLight;
                tintOverlay = [UIColor colorWithWhite:1.0 alpha:0.28];
            } else if (style == 2) {
                blurEffectStyle = UIBlurEffectStyleSystemUltraThinMaterial;
                tintOverlay = [UIColor colorWithWhite:0.5 alpha:0.10];
            } else if (style == 4) {
                blurEffectStyle = UIBlurEffectStyleSystemUltraThinMaterial;
                tintOverlay = [UIColor colorWithWhite:1.0 alpha:0.14];
            } else {
                blurEffectStyle = UIBlurEffectStyleSystemChromeMaterialDark;
                tintOverlay = [UIColor colorWithWhite:0.0 alpha:0.28];
            }
            blurView.effect = [UIBlurEffect effectWithStyle:blurEffectStyle];
            blurView.contentView.backgroundColor = tintOverlay;
        }
    }
}

// MARK: - Active Bounds, State & Page Detection
static UIView *resolveRootFolderView(UIView *candidate) {
    Class rfvClass = objc_getClass("SBRootFolderView");
    if (rfvClass && candidate && [candidate isKindOfClass:rfvClass]) {
        return candidate;
    }
    UIView *curr = candidate;
    while (curr) {
        if (rfvClass && [curr isKindOfClass:rfvClass]) return curr;
        curr = curr.superview;
    }
    @try {
        Class icClass = objc_getClass("SBIconController");
        if (icClass) {
            id ic = [icClass performSelector:@selector(sharedInstance)];
            UIView *rfv = safeValueForKey(ic, @"_rootFolderView") ?: safeValueForKey(ic, @"rootFolderView");
            if (rfv) return rfv;
        }
    } @catch (NSException *e) {}
    return nil;
}

static CGRect getActiveContainerBounds(UIView *preferredView) {
    BOOL landscape = isLandscapeForView(preferredView);
    CGRect result = CGRectZero;
    
    if (preferredView && preferredView.window && preferredView.window.bounds.size.width > 100.0 && preferredView.window.bounds.size.height > 100.0) {
        result = preferredView.window.bounds;
    } else if (preferredView && preferredView.bounds.size.width > 100.0 && preferredView.bounds.size.height > 100.0) {
        result = preferredView.bounds;
    } else {
        UIView *rfv = resolveRootFolderView(nil);
        if (rfv && rfv.bounds.size.width > 100.0 && rfv.bounds.size.height > 100.0) {
            result = rfv.bounds;
        } else {
            result = [UIScreen mainScreen].bounds;
        }
    }
    
    // Enforce exact orientation dimensions during rotation transitions
    CGFloat w = result.size.width;
    CGFloat h = result.size.height;
    if ((landscape && w < h) || (!landscape && w > h)) {
        result.size = CGSizeMake(h, w);
    }
    result.origin = CGPointZero;
    return result;
}

static BOOL isAppFrontMost(void) {
    @try {
        UIApplication *app = [UIApplication sharedApplication];
        SEL frontSel = NSSelectorFromString(@"_accessibilityFrontMostApplication");
        if ([app respondsToSelector:frontSel]) {
            id frontApp = ((id (*)(id, SEL))objc_msgSend)(app, frontSel);
            if (frontApp != nil) return YES;
        }
    } @catch (NSException *e) {}
    return NO;
}

static BOOL isSpotlightCurrentlyShowing(void) {
    @try {
        Class icClass = objc_getClass("SBIconController");
        if (!icClass) return NO;
        id ic = [icClass performSelector:@selector(sharedInstance)];
        id iconManager = safeValueForKey(ic, @"iconManager");
        id target = iconManager ?: ic;
        if ([target respondsToSelector:@selector(isShowingSpotlightOrLeadingCustomView)]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(target, @selector(isShowingSpotlightOrLeadingCustomView));
        }
        if ([target respondsToSelector:@selector(isShowingPullDownSearch)]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(target, @selector(isShowingPullDownSearch));
        }
    } @catch (NSException *e) {}
    return NO;
}

static void checkRootPageContext(UIView *rfv, BOOL *outInTodayView, BOOL *outInAppLibrary) {
    if (outInTodayView) *outInTodayView = NO;
    if (outInAppLibrary) *outInAppLibrary = NO;
    
    @try {
        Class icClass = objc_getClass("SBIconController");
        if (icClass) {
            id ic = [icClass performSelector:@selector(sharedInstance)];
            if ([ic respondsToSelector:@selector(isModalAppLibraryShowing)]) {
                BOOL modal = ((BOOL (*)(id, SEL))objc_msgSend)(ic, @selector(isModalAppLibraryShowing));
                if (modal && outInAppLibrary) *outInAppLibrary = YES;
            }
            id iconMgr = safeValueForKey(ic, @"iconManager");
            if (iconMgr && [iconMgr respondsToSelector:@selector(isShowingLeadingCustomView)]) {
                BOOL lead = ((BOOL (*)(id, SEL))objc_msgSend)(iconMgr, @selector(isShowingLeadingCustomView));
                if (lead && outInTodayView) *outInTodayView = YES;
            }
        }
        
        if (rfv) {
            id curObj = safeValueForKey(rfv, @"currentPageIndex");
            id firstObj = safeValueForKey(rfv, @"firstIconPageIndex");
            id lastObj = safeValueForKey(rfv, @"lastIconPageIndex");
            if (curObj && firstObj && lastObj) {
                NSInteger cur = [curObj integerValue];
                NSInteger first = [firstObj integerValue];
                NSInteger last = [lastObj integerValue];
                if (cur < first && outInTodayView) *outInTodayView = YES;
                if (cur > last && outInAppLibrary) *outInAppLibrary = YES;
            }
            
            UIScrollView *sv = safeValueForKey(rfv, @"scrollView") ?: safeValueForKey(rfv, @"_scrollView");
            if (sv && [sv isKindOfClass:[UIScrollView class]] && sv.bounds.size.width > 50.0 && firstObj && lastObj) {
                NSInteger first = [firstObj integerValue];
                NSInteger last = [lastObj integerValue];
                CGFloat pageW = sv.bounds.size.width;
                CGFloat offsetX = sv.contentOffset.x;
                BOOL isRTL = (rfv.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft);
                if (!isRTL) {
                    if (offsetX < (first * pageW - pageW * 0.25) && outInTodayView) *outInTodayView = YES;
                    if (offsetX > (last * pageW + pageW * 0.25) && outInAppLibrary) *outInAppLibrary = YES;
                }
            }
        }
    } @catch (NSException *e) {}
}

// Authoritative query across iPadOS 15-18 Floating Dock Controllers
static void queryFloatingDockPresentation(UIView *dockView, CGRect containerBounds, BOOL *outInApp, BOOL *outShouldShow, CGFloat *outProgress) {
    BOOL inApp = isAppFrontMost();
    CGFloat progress = 1.0;
    BOOL hasPresentedSignal = NO;
    BOOL explicitlyDismissed = NO;
    
    id rootVC = gFloatingDockRootVC ?: gFloatingDockVC.parentViewController;
    id dockCtrl = nil;
    @try {
        Class icClass = objc_getClass("SBIconController");
        if (icClass) {
            id ic = [icClass performSelector:@selector(sharedInstance)];
            dockCtrl = safeValueForKey(ic, @"floatingDockController") ?: safeValueForKey([UIApplication sharedApplication], @"floatingDockController");
        }
    } @catch (NSException *e) {}
    
    NSArray *candidates = @[
        gFloatingDockVC ?: [NSNull null],
        rootVC ?: [NSNull null],
        dockCtrl ?: [NSNull null]
    ];
    
    for (id obj in candidates) {
        if (obj == [NSNull null]) continue;
        if ([obj respondsToSelector:@selector(presentedProgress)]) {
            CGFloat p = ((CGFloat (*)(id, SEL))objc_msgSend)(obj, @selector(presentedProgress));
            if (!hasPresentedSignal || p < progress) {
                progress = p;
            }
            hasPresentedSignal = YES;
        }
        if ([obj respondsToSelector:@selector(isFloatingDockPresented)]) {
            BOOL pres = ((BOOL (*)(id, SEL))objc_msgSend)(obj, @selector(isFloatingDockPresented));
            if (!pres) {
                explicitlyDismissed = YES;
            }
        }
    }
    
    // If Apple's native frame was pushed below screen bottom while an app is open, dock is dismissed
    if (gHasAppleDockFrame && containerBounds.size.height > 200.0) {
        if (gLastAppleDockFrame.origin.y >= containerBounds.size.height - 22.0) {
            if (inApp || explicitlyDismissed || (hasPresentedSignal && progress < 0.1)) {
                explicitlyDismissed = YES;
                progress = 0.0;
            }
        }
    }
    
    if (explicitlyDismissed && progress < 0.05) {
        progress = 0.0;
    }
    
    BOOL shouldShow = YES;
    if (inApp) {
        if (!kDockInApps || progress <= 0.03 || explicitlyDismissed) {
            shouldShow = NO;
        }
    } else if (explicitlyDismissed && hasPresentedSignal && progress <= 0.03) {
        shouldShow = NO;
    }
    
    if (outInApp) *outInApp = inApp;
    if (outShouldShow) *outShouldShow = shouldShow;
    if (outProgress) *outProgress = progress;
}

// MARK: - Orientation-Aware Frame Calculation
static CGRect calculateDuoDockFrameForBounds(CGRect containerBounds) {
    if (containerBounds.size.width <= 1.0 || containerBounds.size.height <= 1.0) {
        containerBounds = [UIScreen mainScreen].bounds;
    }
    
    BOOL isLandscape = (containerBounds.size.width > containerBounds.size.height);
    BOOL pad = isPadDevice();
    
    CGFloat w = kDockWidth;
    if (w < 48.0) w = 48.0;
    if (w > 120.0) w = 120.0;
    
    CGFloat targetH = isLandscape ? kDockHeightLandscape : kDockHeightPortrait;
    if (kAutoOrientationAdapt && !isLandscape && pad && targetH < 400.0) {
        targetH = 440.0;
    }
    
    CGFloat topSafe = pad ? 28.0 : 44.0;
    CGFloat bottomSafe = pad ? 28.0 : 28.0;
    CGFloat maxAllowedH = containerBounds.size.height - topSafe - bottomSafe;
    if (kShowSearchButton && maxAllowedH > 220.0) {
        CGFloat btnReserve = kSearchButtonSize + 20.0;
        if (targetH > maxAllowedH - btnReserve) {
            targetH = maxAllowedH - btnReserve;
        }
    }
    if (targetH > maxAllowedH) targetH = maxAllowedH;
    if (targetH < 140.0) targetH = 140.0;
    
    CGFloat x = (kDockSide == 0) ? kEdgeMargin : (containerBounds.size.width - w - kEdgeMargin);
    if (x < 4.0) x = 4.0;
    if (x + w > containerBounds.size.width - 4.0) x = containerBounds.size.width - w - 4.0;
    
    CGFloat y = ((containerBounds.size.height - targetH) / 2.0) + kVerticalOffset;
    if (y < topSafe) y = topSafe;
    if (y + targetH > containerBounds.size.height - bottomSafe) {
        y = containerBounds.size.height - targetH - bottomSafe;
    }
    
    return CGRectMake(round(x), round(y), round(w), round(targetH));
}

// MARK: - Vertical Icon Layout Engine
static BOOL isDockIconList(SBIconListView *listView) {
    if (!listView) return NO;
    @try {
        if ([listView respondsToSelector:@selector(isDock)] && listView.isDock) {
            return YES;
        }
        NSString *loc = listView.iconLocation ?: @"";
        if ([loc containsString:@"Dock"] && ![loc containsString:@"Suggestions"] && ![loc containsString:@"Recent"]) {
            return YES;
        }
    } @catch (NSException *e) {}
    return NO;
}

static BOOL isRecentDockIconList(SBIconListView *listView) {
    if (!listView) return NO;
    @try {
        NSString *loc = listView.iconLocation ?: @"";
        if ([loc containsString:@"Suggestions"] || [loc containsString:@"Recent"]) {
            return YES;
        }
    } @catch (NSException *e) {}
    return NO;
}

static NSArray<UIView *> *collectOrderedIconViews(UIView *listView) {
    if (!listView) return @[];
    
    if ([listView respondsToSelector:@selector(displayedIconViews)]) {
        @try {
            NSArray *displayed = [(SBIconListView *)listView displayedIconViews];
            if (displayed && displayed.count > 0) {
                return displayed;
            }
        } @catch (NSException *e) {}
    }
    
    Class iconViewClass = objc_getClass("SBIconView");
    NSMutableArray<UIView *> *icons = [NSMutableArray array];
    for (UIView *sub in listView.subviews) {
        if (iconViewClass && [sub isKindOfClass:iconViewClass]) {
            [icons addObject:sub];
        }
    }
    return icons;
}

static void applyVerticalIconLayoutInRect(UIView *listView, CGRect zoneBounds) {
    if (!listView || zoneBounds.size.width < 20.0 || zoneBounds.size.height < 40.0) return;
    
    listView.clipsToBounds = NO;
    listView.layer.masksToBounds = NO;
    
    NSArray<UIView *> *icons = collectOrderedIconViews(listView);
    NSUInteger count = icons.count;
    if (count == 0) return;
    
    BOOL pad = isPadDevice();
    CGFloat dockW = zoneBounds.size.width;
    CGFloat dockH = zoneBounds.size.height;
    CGFloat topPadding = pad ? 14.0 : 12.0;
    CGFloat bottomPadding = pad ? 14.0 : 12.0;
    CGFloat availableHeight = MAX(dockH - topPadding - bottomPadding, 40.0);
    CGFloat slotHeight = availableHeight / (CGFloat)count;
    
    for (NSUInteger i = 0; i < count; i++) {
        UIView *iconView = icons[i];
        
        if ([iconView respondsToSelector:@selector(setLabelHidden:)]) {
            [((SBIconView *)iconView) setLabelHidden:kHideDockLabels];
        }
        
        iconView.hidden = NO;
        iconView.alpha = 1.0;
        iconView.transform = CGAffineTransformIdentity;
        
        CGFloat baseW = iconView.bounds.size.width;
        CGFloat baseH = iconView.bounds.size.height;
        if (baseW < 20.0) baseW = pad ? 64.0 : 60.0;
        if (baseH < 20.0) baseH = baseW;
        
        CGFloat maxFitW = (dockW - 14.0) / baseW;
        CGFloat maxFitH = (slotHeight - 6.0) / baseH;
        CGFloat scale = MIN(kDockIconScale, MIN(maxFitW, maxFitH));
        if (scale < 0.42) scale = 0.42;
        if (scale > 1.25) scale = 1.25;
        
        CGFloat centerY = topPadding + (i * slotHeight) + (slotHeight / 2.0);
        CGFloat centerX = dockW / 2.0;
        
        iconView.center = CGPointMake(centerX, centerY);
        iconView.transform = CGAffineTransformMakeScale(scale, scale);
    }
}

// MARK: - Spotlight Search Trigger
static void triggerSpotlightSearch(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            Class iconControllerClass = objc_getClass("SBIconController");
            if (!iconControllerClass) return;
            
            id iconController = [iconControllerClass performSelector:@selector(sharedInstance)];
            if (!iconController) return;
            
            id iconManager = safeValueForKey(iconController, @"iconManager");
            id target = iconManager ?: iconController;
            
            if (isSpotlightCurrentlyShowing()) {
                if ([target respondsToSelector:@selector(dismissSpotlightAnimated:completionHandler:)]) {
                    ((BOOL (*)(id, SEL, BOOL, id))objc_msgSend)(target, @selector(dismissSpotlightAnimated:completionHandler:), YES, nil);
                    return;
                }
                if ([iconController respondsToSelector:@selector(dismissSpotlightAnimated:completionHandler:)]) {
                    ((BOOL (*)(id, SEL, BOOL, id))objc_msgSend)(iconController, @selector(dismissSpotlightAnimated:completionHandler:), YES, nil);
                    return;
                }
                if ([target respondsToSelector:@selector(dismissSpotlightAnimated:)]) {
                    ((BOOL (*)(id, SEL, BOOL))objc_msgSend)(target, @selector(dismissSpotlightAnimated:), YES);
                    return;
                }
            }
            
            if ([target respondsToSelector:@selector(presentSpotlightFromSource:animated:completionHandler:)]) {
                ((BOOL (*)(id, SEL, unsigned long long, BOOL, id))objc_msgSend)(target, @selector(presentSpotlightFromSource:animated:completionHandler:), 0, YES, nil);
                return;
            }
            if ([iconController respondsToSelector:@selector(presentSpotlightFromSource:animated:completionHandler:)]) {
                ((BOOL (*)(id, SEL, unsigned long long, BOOL, id))objc_msgSend)(iconController, @selector(presentSpotlightFromSource:animated:completionHandler:), 0, YES, nil);
                return;
            }
            if ([iconController respondsToSelector:@selector(presentSpotlightFromSource:fromBreadcrumb:animated:completionHandler:)]) {
                ((BOOL (*)(id, SEL, unsigned long long, BOOL, BOOL, id))objc_msgSend)(iconController, @selector(presentSpotlightFromSource:fromBreadcrumb:animated:completionHandler:), 0, NO, YES, nil);
                return;
            }
            if ([target respondsToSelector:@selector(presentSpotlightAnimated:)]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(target, @selector(presentSpotlightAnimated:), YES);
                return;
            }
            if ([iconController respondsToSelector:@selector(presentSpotlightAnimated:)]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(iconController, @selector(presentSpotlightAnimated:), YES);
                return;
            }
            if ([iconController respondsToSelector:@selector(_presentTopEdgeSpotlight:completionHandler:)]) {
                ((BOOL (*)(id, SEL, BOOL, id))objc_msgSend)(iconController, @selector(_presentTopEdgeSpotlight:completionHandler:), YES, nil);
                return;
            }
            
            Class spotlightMgrClass = objc_getClass("SBSpotlightDelegateManager") ?: objc_getClass("SBSpotlightController");
            if (spotlightMgrClass && [spotlightMgrClass respondsToSelector:@selector(sharedInstance)]) {
                id spotCtrl = [spotlightMgrClass performSelector:@selector(sharedInstance)];
                if ([spotCtrl respondsToSelector:@selector(presentSpotlightAnimated:)]) {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(spotCtrl, @selector(presentSpotlightAnimated:), YES);
                    return;
                }
            }
        } @catch (NSException *e) {}
    });
}

// MARK: - DuoDockSearchButton
static CGRect calculateDuoDockSearchButtonFrame(CGRect dockFrame, CGRect containerBounds) {
    CGFloat buttonSize = kSearchButtonSize;
    if (buttonSize < 36.0) buttonSize = 36.0;
    if (buttonSize > 68.0) buttonSize = 68.0;
    
    CGFloat centerX = CGRectGetMidX(dockFrame);
    CGFloat buttonX = centerX - (buttonSize / 2.0);
    if (buttonX < 6.0) buttonX = 6.0;
    if (buttonX + buttonSize > containerBounds.size.width - 6.0) {
        buttonX = containerBounds.size.width - buttonSize - 6.0;
    }
    
    CGFloat spaceBelow = containerBounds.size.height - CGRectGetMaxY(dockFrame);
    CGFloat spaceAbove = dockFrame.origin.y;
    
    BOOL placeAbove = NO;
    if (kSearchButtonPosition == 2) {
        placeAbove = YES;
    } else if (kSearchButtonPosition == 1) {
        placeAbove = NO;
    } else {
        if (spaceBelow < (buttonSize + 24.0) && spaceAbove >= (buttonSize + 24.0)) {
            placeAbove = YES;
        } else if (spaceBelow < (buttonSize + 12.0)) {
            placeAbove = YES;
        } else {
            placeAbove = NO;
        }
    }
    
    CGFloat buttonY = 0.0;
    CGFloat topSafe = isPadDevice() ? 28.0 : 32.0;
    CGFloat bottomSafe = isPadDevice() ? 22.0 : 14.0;
    
    if (placeAbove) {
        CGFloat preferredTopY = dockFrame.origin.y - buttonSize - 14.0 + kSearchButtonOffsetY;
        buttonY = preferredTopY;
        if (buttonY < topSafe) buttonY = topSafe;
        if (buttonY + buttonSize > dockFrame.origin.y - 8.0) {
            buttonY = dockFrame.origin.y - buttonSize - 8.0;
        }
    } else {
        CGFloat bottomMargin = (isPadDevice() ? 26.0 : 32.0) - kSearchButtonOffsetY;
        if (bottomMargin < bottomSafe) bottomMargin = bottomSafe;
        
        CGFloat preferredBottomY = containerBounds.size.height - buttonSize - bottomMargin;
        CGFloat minTopY = CGRectGetMaxY(dockFrame) + 12.0;
        
        buttonY = preferredBottomY;
        if (buttonY < minTopY) buttonY = minTopY;
        if (buttonY + buttonSize > containerBounds.size.height - bottomSafe) {
            buttonY = containerBounds.size.height - buttonSize - bottomSafe;
        }
    }
    
    return CGRectMake(round(buttonX), round(buttonY), round(buttonSize), round(buttonSize));
}

@implementation DuoDockSearchButton

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.masksToBounds = NO;
        self.clipsToBounds = NO;
        
        UIBlurEffect *blurEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blurEffect];
        _blurView.frame = self.bounds;
        _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _blurView.userInteractionEnabled = NO;
        [self addSubview:_blurView];
        
        _iconImageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _iconImageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _iconImageView.contentMode = UIViewContentModeCenter;
        _iconImageView.userInteractionEnabled = NO;
        [self addSubview:_iconImageView];
        
        [self addTarget:self action:@selector(touchDownAction) forControlEvents:UIControlEventTouchDown];
        [self addTarget:self action:@selector(touchUpInsideAction) forControlEvents:UIControlEventTouchUpInside];
        [self addTarget:self action:@selector(touchUpOutsideAction) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    }
    return self;
}

- (void)touchDownAction {
    [UIView animateWithDuration:0.12 delay:0.0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.transform = CGAffineTransformMakeScale(0.88, 0.88);
        self.alpha = 0.85;
    } completion:nil];
}

- (void)touchUpInsideAction {
    [UIView animateWithDuration:0.35 delay:0.0 usingSpringWithDamping:0.55 initialSpringVelocity:0.8 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.transform = CGAffineTransformIdentity;
        self.alpha = 1.0;
    } completion:nil];
    
    if (!isPadDevice()) {
        @try {
            UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [feedback prepare];
            [feedback impactOccurred];
        } @catch (NSException *e) {}
    }
    
    triggerSpotlightSearch();
}

- (void)touchUpOutsideAction {
    [UIView animateWithDuration:0.25 delay:0.0 usingSpringWithDamping:0.7 initialSpringVelocity:0.5 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.transform = CGAffineTransformIdentity;
        self.alpha = 1.0;
    } completion:nil];
}

- (void)updateAppearanceWithDockFrame:(CGRect)dockFrame containerBounds:(CGRect)containerBounds {
    CGRect btnFrame = calculateDuoDockSearchButtonFrame(dockFrame, containerBounds);
    if (fabs(self.frame.origin.x - btnFrame.origin.x) > 0.5 ||
        fabs(self.frame.origin.y - btnFrame.origin.y) > 0.5 ||
        fabs(self.frame.size.width - btnFrame.size.width) > 0.5 ||
        fabs(self.frame.size.height - btnFrame.size.height) > 0.5) {
        self.frame = btnFrame;
    }
    
    CGFloat radius = btnFrame.size.width / 2.0;
    applyDuoDockGlassStyleToView(self, self.blurView, radius, YES, kSearchSyncWithDock);
    
    self.iconImageView.frame = self.bounds;
    UIImage *searchImg = [UIImage systemImageNamed:@"magnifyingglass"];
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:(btnFrame.size.width * 0.40) weight:UIImageSymbolWeightSemibold];
        searchImg = [searchImg imageWithConfiguration:config];
    }
    searchImg = [searchImg imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    self.iconImageView.image = searchImg;
    
    UIColor *iconColor = [UIColor whiteColor];
    switch (kSearchIconColor) {
        case 1: iconColor = [UIColor blackColor]; break;
        case 2: iconColor = [UIColor systemGrayColor]; break;
        case 3: iconColor = [UIColor systemBlueColor]; break;
        case 4: iconColor = [UIColor systemRedColor]; break;
        case 5: {
            if (kSearchSyncWithDock && kDockBlurStyle == 1) {
                iconColor = [UIColor colorWithWhite:0.1 alpha:0.92];
            } else {
                iconColor = [UIColor whiteColor];
            }
            break;
        }
        case 0:
        default: iconColor = [UIColor whiteColor]; break;
    }
    self.iconImageView.tintColor = iconColor;
}

@end

// MARK: - Solo-Inspired Floating Carousel Hub
static void updateAllLayoutsAnimated(void);

@implementation DuoDockCarouselView {
    BOOL _isUpdatingLayout;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        initMediaRemote();
        _savedPage = 0;
        _isUpdatingLayout = NO;
        
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;
        self.layer.masksToBounds = NO;
        
        _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        _blurView.frame = self.bounds;
        _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _blurView.userInteractionEnabled = NO;
        [self addSubview:_blurView];
        
        _scrollView = [[UIScrollView alloc] initWithFrame:self.bounds];
        _scrollView.pagingEnabled = YES;
        _scrollView.showsHorizontalScrollIndicator = NO;
        _scrollView.showsVerticalScrollIndicator = NO;
        _scrollView.bounces = YES;
        _scrollView.delegate = self;
        _scrollView.backgroundColor = [UIColor clearColor];
        [self addSubview:_scrollView];
        
        _pageControl = [[UIPageControl alloc] initWithFrame:CGRectZero];
        _pageControl.numberOfPages = 3;
        _pageControl.currentPage = 0;
        _pageControl.userInteractionEnabled = NO;
        _pageControl.transform = CGAffineTransformMakeScale(0.70, 0.70);
        [self addSubview:_pageControl];
        
        [self buildPages];
        [self refreshClockAndBattery];
        [self refreshNowPlayingInfo];
        
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshNowPlayingInfo)
                                                     name:@"kMRMediaRemoteNowPlayingInfoDidChangeNotification"
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshNowPlayingInfo)
                                                     name:@"kMRMediaRemoteNowPlayingPlaybackStateDidChangeNotification"
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshClockAndBattery)
                                                     name:UIApplicationSignificantTimeChangeNotification
                                                   object:nil];
        
        __weak DuoDockCarouselView *weakTimerSelf = self;
        _clockTimer = [NSTimer scheduledTimerWithTimeInterval:15.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
            DuoDockCarouselView *strongSelf = weakTimerSelf;
            if (strongSelf) {
                [strongSelf refreshClockAndBattery];
            } else {
                [timer invalidate];
            }
        }];
    }
    return self;
}

- (void)dealloc {
    [_clockTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIButton *)createShortcutButtonWithSymbol:(NSString *)symbol title:(NSString *)title selector:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    btn.layer.cornerRadius = 12.0;
    if (@available(iOS 13.0, *)) {
        btn.layer.cornerCurve = kCACornerCurveContinuous;
    }
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    btn.layer.borderWidth = 0.7;
    
    UIImage *img = [UIImage systemImageNamed:symbol];
    if (@available(iOS 13.0, *)) {
        img = [img imageWithConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightSemibold]];
    }
    [btn setImage:img forState:UIControlStateNormal];
    [btn setTitle:[NSString stringWithFormat:@" %@", title] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    btn.tintColor = [UIColor whiteColor];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)buildPages {
    // Page 1: Solo Clock, Date & Battery Status
    UIView *page1 = [[UIView alloc] initWithFrame:CGRectZero];
    
    _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:28.0 weight:UIFontWeightBold];
    _timeLabel.textColor = [UIColor whiteColor];
    [page1 addSubview:_timeLabel];
    
    _dateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _dateLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    _dateLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
    [page1 addSubview:_dateLabel];
    
    _batteryIconView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _batteryIconView.contentMode = UIViewContentModeScaleAspectFit;
    _batteryIconView.tintColor = [UIColor systemGreenColor];
    [page1 addSubview:_batteryIconView];
    
    _batteryLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _batteryLabel.font = [UIFont monospacedDigitSystemFontOfSize:13.5 weight:UIFontWeightSemibold];
    _batteryLabel.textColor = [UIColor whiteColor];
    _batteryLabel.textAlignment = NSTextAlignmentRight;
    [page1 addSubview:_batteryLabel];
    
    // Page 2: Solo Media Player Card
    UIView *page2 = [[UIView alloc] initWithFrame:CGRectZero];
    
    _artworkImageView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _artworkImageView.contentMode = UIViewContentModeScaleAspectFill;
    _artworkImageView.layer.cornerRadius = 10.0;
    if (@available(iOS 13.0, *)) {
        _artworkImageView.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _artworkImageView.clipsToBounds = YES;
    _artworkImageView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    [page2 addSubview:_artworkImageView];
    
    _trackTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _trackTitleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightBold];
    _trackTitleLabel.textColor = [UIColor whiteColor];
    _trackTitleLabel.text = @"Không có nhạc đang phát";
    [page2 addSubview:_trackTitleLabel];
    
    _trackArtistLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _trackArtistLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    _trackArtistLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.75];
    _trackArtistLabel.text = @"Vuốt để chuyển trang Solo Hub";
    [page2 addSubview:_trackArtistLabel];
    
    UIButton *prevBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    prevBtn.tag = 101;
    [prevBtn setImage:[UIImage systemImageNamed:@"backward.fill"] forState:UIControlStateNormal];
    prevBtn.tintColor = [UIColor whiteColor];
    [prevBtn addTarget:self action:@selector(mediaPrevTapped) forControlEvents:UIControlEventTouchUpInside];
    [page2 addSubview:prevBtn];
    
    _playPauseButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _playPauseButton.tag = 102;
    [_playPauseButton setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    _playPauseButton.tintColor = [UIColor whiteColor];
    [_playPauseButton addTarget:self action:@selector(mediaPlayPauseTapped) forControlEvents:UIControlEventTouchUpInside];
    [page2 addSubview:_playPauseButton];
    
    UIButton *nextBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    nextBtn.tag = 103;
    [nextBtn setImage:[UIImage systemImageNamed:@"forward.fill"] forState:UIControlStateNormal];
    nextBtn.tintColor = [UIColor whiteColor];
    [nextBtn addTarget:self action:@selector(mediaNextTapped) forControlEvents:UIControlEventTouchUpInside];
    [page2 addSubview:nextBtn];
    
    // Page 3: Solo Quick Shortcuts Hub
    UIView *page3 = [[UIView alloc] initWithFrame:CGRectZero];
    UIButton *spotBtn = [self createShortcutButtonWithSymbol:@"magnifyingglass" title:@"Tìm kiếm" selector:@selector(shortcutSpotlightTapped)];
    spotBtn.tag = 201;
    UIButton *flipBtn = [self createShortcutButtonWithSymbol:@"rectangle.lefthalf.inset.filled.arrow.left" title:@"Đảo cạnh" selector:@selector(shortcutFlipDockTapped)];
    flipBtn.tag = 202;
    UIButton *switchBtn = [self createShortcutButtonWithSymbol:@"square.stack.3d.up" title:@"Đa nhiệm" selector:@selector(shortcutSwitcherTapped)];
    switchBtn.tag = 203;
    UIButton *lockBtn = [self createShortcutButtonWithSymbol:@"lock.fill" title:@"Khóa" selector:@selector(shortcutLockTapped)];
    lockBtn.tag = 204;
    [page3 addSubview:spotBtn];
    [page3 addSubview:flipBtn];
    [page3 addSubview:switchBtn];
    [page3 addSubview:lockBtn];
    
    _pages = @[page1, page2, page3];
    for (UIView *p in _pages) {
        [_scrollView addSubview:p];
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (_isUpdatingLayout) return;
    CGFloat pageWidth = scrollView.bounds.size.width;
    if (pageWidth > 1.0 && (scrollView.isDragging || scrollView.isDecelerating || scrollView.isTracking)) {
        NSInteger page = (NSInteger)llround(scrollView.contentOffset.x / pageWidth);
        if (page < 0) page = 0;
        if (page >= (NSInteger)_pages.count) page = _pages.count - 1;
        _savedPage = page;
        _pageControl.currentPage = page;
    }
}

- (void)refreshClockAndBattery {
    NSDate *now = [NSDate date];
    static NSDateFormatter *timeFmt = nil;
    static NSDateFormatter *dateFmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        timeFmt = [[NSDateFormatter alloc] init];
        [timeFmt setDateFormat:@"HH:mm"];
        dateFmt = [[NSDateFormatter alloc] init];
        [dateFmt setLocale:[NSLocale localeWithLocaleIdentifier:@"vi_VN"]];
        [dateFmt setDateFormat:@"EEEE, dd/MM"];
    });
    
    _timeLabel.text = [timeFmt stringFromDate:now];
    NSString *dateStr = [dateFmt stringFromDate:now];
    if (dateStr.length > 0) {
        dateStr = [[[dateStr substringToIndex:1] uppercaseString] stringByAppendingString:[dateStr substringFromIndex:1]];
    }
    _dateLabel.text = dateStr;
    
    // Safe battery lookup via SBUIController (avoids UIDevice.batteryMonitoringEnabled re-entrancy on iOS 17/18)
    int pct = -1;
    BOOL charging = NO;
    @try {
        Class sbuiCls = objc_getClass("SBUIController");
        if (sbuiCls && [sbuiCls respondsToSelector:@selector(sharedInstance)]) {
            id sbui = [sbuiCls performSelector:@selector(sharedInstance)];
            if ([sbui respondsToSelector:@selector(batteryCapacityAsPercentage)]) {
                pct = ((int (*)(id, SEL))objc_msgSend)(sbui, @selector(batteryCapacityAsPercentage));
            }
            if ([sbui respondsToSelector:@selector(isOnAC)]) {
                charging = ((BOOL (*)(id, SEL))objc_msgSend)(sbui, @selector(isOnAC));
            }
        }
    } @catch (NSException *e) {}
    
    if (pct < 0 || pct > 100) {
        _batteryLabel.text = @"--%";
        _batteryIconView.image = [UIImage systemImageNamed:@"battery.100"];
    } else {
        _batteryLabel.text = [NSString stringWithFormat:@"%d%%", pct];
        NSString *iconName = @"battery.100";
        if (charging) {
            iconName = @"battery.100.bolt";
            _batteryIconView.tintColor = [UIColor systemGreenColor];
        } else if (pct <= 20) {
            iconName = @"battery.25";
            _batteryIconView.tintColor = [UIColor systemRedColor];
        } else if (pct <= 55) {
            iconName = @"battery.50";
            _batteryIconView.tintColor = [UIColor systemYellowColor];
        } else {
            iconName = @"battery.75";
            _batteryIconView.tintColor = [UIColor systemGreenColor];
        }
        _batteryIconView.image = [UIImage systemImageNamed:iconName];
    }
}

- (void)refreshNowPlayingInfo {
    if (!fnMRGetNowPlayingInfo) return;
    __weak DuoDockCarouselView *weakSelf = self;
    fnMRGetNowPlayingInfo(dispatch_get_main_queue(), ^(CFDictionaryRef information) {
        DuoDockCarouselView *strongSelf = weakSelf;
        if (!strongSelf) return;
        NSDictionary *info = (__bridge NSDictionary *)information;
        if (!info || info.count == 0) {
            strongSelf.trackTitleLabel.text = @"Không có nhạc đang phát";
            strongSelf.trackArtistLabel.text = @"Mở Apple Music / Spotify / YouTube";
            strongSelf.artworkImageView.image = [UIImage systemImageNamed:@"music.note"];
            strongSelf.artworkImageView.contentMode = UIViewContentModeCenter;
            [strongSelf.playPauseButton setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
            return;
        }
        
        NSString *title = info[@"kMRMediaRemoteNowPlayingInfoTitle"];
        NSString *artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
        NSData *artworkData = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
        NSNumber *rate = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
        
        strongSelf.trackTitleLabel.text = (title.length > 0) ? title : @"Đang phát phương tiện";
        strongSelf.trackArtistLabel.text = (artist.length > 0) ? artist : @"Now Playing";
        
        if (artworkData) {
            UIImage *art = [UIImage imageWithData:artworkData];
            if (art) {
                strongSelf.artworkImageView.image = art;
                strongSelf.artworkImageView.contentMode = UIViewContentModeScaleAspectFill;
            }
        } else {
            strongSelf.artworkImageView.image = [UIImage systemImageNamed:@"music.note"];
            strongSelf.artworkImageView.contentMode = UIViewContentModeCenter;
        }
        
        BOOL isPlaying = (rate && [rate floatValue] > 0.01f);
        [strongSelf.playPauseButton setImage:[UIImage systemImageNamed:(isPlaying ? @"pause.fill" : @"play.fill")] forState:UIControlStateNormal];
    });
}

- (void)mediaPrevTapped {
    if (fnMRSendCommand) fnMRSendCommand(5, NULL);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self refreshNowPlayingInfo]; });
}

- (void)mediaPlayPauseTapped {
    if (fnMRSendCommand) fnMRSendCommand(2, NULL);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self refreshNowPlayingInfo]; });
}

- (void)mediaNextTapped {
    if (fnMRSendCommand) fnMRSendCommand(4, NULL);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self refreshNowPlayingInfo]; });
}

- (void)shortcutSpotlightTapped {
    triggerSpotlightSearch();
}

- (void)shortcutFlipDockTapped {
    kDockSide = (kDockSide == 0) ? 1 : 0;
    savePref(@"dockSide", @(kDockSide));
    updateAllLayoutsAnimated();
}

- (void)shortcutSwitcherTapped {
    @try {
        Class switcherCls = objc_getClass("SBMainSwitcherViewController");
        if (switcherCls && [switcherCls respondsToSelector:@selector(sharedInstance)]) {
            id sw = [switcherCls performSelector:@selector(sharedInstance)];
            if ([sw respondsToSelector:@selector(toggleSwitcherNoninteractiveWithSource:animated:)]) {
                ((BOOL (*)(id, SEL, long long, BOOL))objc_msgSend)(sw, @selector(toggleSwitcherNoninteractiveWithSource:animated:), 0, YES);
            }
        }
    } @catch (NSException *e) {}
}

- (void)shortcutLockTapped {
    @try {
        Class lockCls = objc_getClass("SBLockScreenManager");
        if (lockCls && [lockCls respondsToSelector:@selector(sharedInstance)]) {
            id mgr = [lockCls performSelector:@selector(sharedInstance)];
            if ([mgr respondsToSelector:@selector(lockUIFromSource:withOptions:)]) {
                ((void (*)(id, SEL, int, id))objc_msgSend)(mgr, @selector(lockUIFromSource:withOptions:), 1, nil);
            }
        }
    } @catch (NSException *e) {}
}

- (void)updateAppearance {
    CGFloat radius = MIN(self.bounds.size.height / 2.6, 22.0);
    if (radius < 16.0) radius = 16.0;
    applyDuoDockGlassStyleToView(self, _blurView, radius, NO, YES);
    
    BOOL lightGlass = (kDockBlurStyle == 1);
    UIColor *primaryText = lightGlass ? [UIColor colorWithWhite:0.08 alpha:0.95] : [UIColor whiteColor];
    UIColor *secondaryText = lightGlass ? [UIColor colorWithWhite:0.15 alpha:0.70] : [UIColor colorWithWhite:1.0 alpha:0.75];
    
    _timeLabel.textColor = primaryText;
    _dateLabel.textColor = secondaryText;
    _batteryLabel.textColor = primaryText;
    _trackTitleLabel.textColor = primaryText;
    _trackArtistLabel.textColor = secondaryText;
    _artworkImageView.tintColor = primaryText;
    
    UIView *page2 = _pages[1];
    for (UIView *sub in page2.subviews) {
        if ([sub isKindOfClass:[UIButton class]]) {
            sub.tintColor = primaryText;
        }
    }
    UIView *page3 = _pages[2];
    for (UIView *sub in page3.subviews) {
        if ([sub isKindOfClass:[UIButton class]]) {
            UIButton *b = (UIButton *)sub;
            b.tintColor = primaryText;
            [b setTitleColor:primaryText forState:UIControlStateNormal];
            b.backgroundColor = lightGlass ? [UIColor colorWithWhite:0.0 alpha:0.08] : [UIColor colorWithWhite:1.0 alpha:0.14];
        }
    }
    _pageControl.currentPageIndicatorTintColor = primaryText;
    _pageControl.pageIndicatorTintColor = [primaryText colorWithAlphaComponent:0.30];
}

- (void)updateLayoutForContainerBounds:(CGRect)bounds dockFrame:(CGRect)dockFrame {
    _isUpdatingLayout = YES;
    
    BOOL isLandscape = (bounds.size.width > bounds.size.height);
    BOOL pad = isPadDevice();
    
    CGFloat dockOccupied = (dockFrame.size.width > 10.0) ? (dockFrame.size.width + kEdgeMargin + 14.0) : (isLandscape ? kHomeSideInsetLandscape : kHomeSideInsetPortrait);
    CGFloat leftMargin = (kDockSide == 0) ? (dockOccupied + 12.0) : (pad ? 26.0 : 16.0);
    CGFloat rightMargin = (kDockSide == 1) ? (dockOccupied + 12.0) : (pad ? 26.0 : 16.0);
    
    CGFloat availW = bounds.size.width - leftMargin - rightMargin;
    if (availW < 220.0) availW = 220.0;
    CGFloat cardW = pad ? MIN(availW, isLandscape ? 580.0 : 540.0) : availW;
    CGFloat cardH = isLandscape ? kCarouselHeightLandscape : kCarouselHeightPortrait;
    if (cardH < 56.0) cardH = 56.0;
    if (cardH > 136.0) cardH = 136.0;
    
    CGFloat cardX = leftMargin + (availW - cardW) / 2.0;
    CGFloat cardY = pad ? (isLandscape ? 24.0 : 28.0) : 50.0;
    
    CGRect targetFrame = CGRectMake(round(cardX), round(cardY), round(cardW), round(cardH));
    if (fabs(self.frame.origin.x - targetFrame.origin.x) > 0.5 ||
        fabs(self.frame.origin.y - targetFrame.origin.y) > 0.5 ||
        fabs(self.frame.size.width - targetFrame.size.width) > 0.5 ||
        fabs(self.frame.size.height - targetFrame.size.height) > 0.5) {
        self.frame = targetFrame;
    }
    
    CGFloat pageCtrlH = 12.0;
    _scrollView.frame = CGRectMake(0, 0, cardW, cardH - 8.0);
    _scrollView.contentSize = CGSizeMake(cardW * _pages.count, cardH - 8.0);
    _pageControl.frame = CGRectMake(0, cardH - pageCtrlH - 1.0, cardW, pageCtrlH);
    
    CGFloat pageH = _scrollView.bounds.size.height;
    for (NSUInteger i = 0; i < _pages.count; i++) {
        _pages[i].frame = CGRectMake(i * cardW, 0, cardW, pageH);
    }
    
    // Keep pinned on saved page (defaults to Page 0 Clock/Battery)
    [_scrollView setContentOffset:CGPointMake(_savedPage * cardW, 0) animated:NO];
    _pageControl.currentPage = _savedPage;
    
    // Page 1: Clock + Date + Battery
    CGFloat padX = 20.0;
    CGFloat fontSize = (cardH < 72.0) ? 24.0 : 30.0;
    _timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:fontSize weight:UIFontWeightBold];
    _timeLabel.frame = CGRectMake(padX, (cardH < 72.0) ? 6.0 : 8.0, cardW * 0.52, fontSize + 2.0);
    _dateLabel.frame = CGRectMake(padX + 2.0, CGRectGetMaxY(_timeLabel.frame) - 2.0, cardW * 0.62, 18.0);
    _batteryLabel.frame = CGRectMake(cardW - padX - 54.0, (pageH - 22.0) / 2.0, 54.0, 22.0);
    _batteryIconView.frame = CGRectMake(CGRectGetMinX(_batteryLabel.frame) - 28.0, (pageH - 22.0) / 2.0, 24.0, 22.0);
    
    // Page 2: Media Card
    CGFloat artSize = MAX(pageH - 18.0, 38.0);
    _artworkImageView.frame = CGRectMake(16.0, (pageH - artSize) / 2.0, artSize, artSize);
    CGFloat controlsW = 116.0;
    CGFloat textX = CGRectGetMaxX(_artworkImageView.frame) + 12.0;
    CGFloat textW = MAX(cardW - textX - controlsW - 12.0, 80.0);
    _trackTitleLabel.frame = CGRectMake(textX, (pageH / 2.0) - 18.0, textW, 20.0);
    _trackArtistLabel.frame = CGRectMake(textX, (pageH / 2.0) + 1.0, textW, 17.0);
    
    UIView *page2 = _pages[1];
    UIView *prevBtn = [page2 viewWithTag:101];
    UIView *nextBtn = [page2 viewWithTag:103];
    CGFloat btnY = (pageH - 34.0) / 2.0;
    prevBtn.frame = CGRectMake(cardW - controlsW - 6.0, btnY, 34.0, 34.0);
    _playPauseButton.frame = CGRectMake(cardW - controlsW + 34.0, btnY, 36.0, 34.0);
    nextBtn.frame = CGRectMake(cardW - controlsW + 76.0, btnY, 34.0, 34.0);
    
    // Page 3: 4 Quick Shortcut Pills
    UIView *page3 = _pages[2];
    CGFloat gap = 8.0;
    CGFloat marginX = 14.0;
    CGFloat btnW = (cardW - (marginX * 2.0) - (gap * 3.0)) / 4.0;
    CGFloat btnH = MIN(pageH - 16.0, 42.0);
    CGFloat rowY = (pageH - btnH) / 2.0;
    for (NSInteger i = 0; i < 4; i++) {
        UIView *b = [page3 viewWithTag:(201 + i)];
        b.frame = CGRectMake(marginX + i * (btnW + gap), rowY, btnW, btnH);
    }
    
    [self updateAppearance];
    _isUpdatingLayout = NO;
}

@end

// MARK: - Overlay Management on SBRootFolderView
static void updateDuoDockOverlaysOnRootView(UIView *candidateView) {
    UIView *rfv = resolveRootFolderView(candidateView);
    if (!rfv) return;
    
    CGRect bounds = getActiveContainerBounds(rfv);
    CGRect dockFrame = calculateDuoDockFrameForBounds(bounds);
    
    BOOL inTodayView = NO;
    BOOL inAppLibrary = NO;
    checkRootPageContext(rfv, &inTodayView, &inAppLibrary);
    BOOL inApp = isAppFrontMost();
    BOOL inSpotlight = isSpotlightCurrentlyShowing();
    BOOL isLandscape = (bounds.size.width > bounds.size.height);
    
    // Cleanup duplicate overlays
    for (UIView *subview in [rfv.subviews copy]) {
        if (subview.tag == kDuoDockSearchButtonTag && subview != gDuoDockSearchButton) {
            [subview removeFromSuperview];
        }
        if (subview.tag == kDuoDockCarouselTag && subview != gDuoDockCarousel) {
            [subview removeFromSuperview];
        }
    }
    
    // 1. Spotlight Search Button (Hide in Apps, Spotlight, and App Library)
    BOOL hideSearch = (!kEnabled || !kShowSearchButton || inApp || inSpotlight || inAppLibrary);
    if (hideSearch) {
        if (gDuoDockSearchButton) gDuoDockSearchButton.hidden = YES;
    } else {
        DuoDockSearchButton *btn = gDuoDockSearchButton;
        if (!btn || btn.superview != rfv) {
            if (btn) [btn removeFromSuperview];
            btn = (DuoDockSearchButton *)[rfv viewWithTag:kDuoDockSearchButtonTag];
            if (!btn) {
                btn = [[DuoDockSearchButton alloc] initWithFrame:calculateDuoDockSearchButtonFrame(dockFrame, bounds)];
                btn.tag = kDuoDockSearchButtonTag;
                [rfv addSubview:btn];
            }
            gDuoDockSearchButton = btn;
        }
        btn.hidden = NO;
        btn.userInteractionEnabled = YES;
        [rfv bringSubviewToFront:btn];
        [btn updateAppearanceWithDockFrame:dockFrame containerBounds:bounds];
    }
    
    // 2. Solo Carousel Hub (Hide in Apps, Spotlight, Today View, App Library, or Landscape if disabled)
    BOOL hideCarousel = (!kEnabled || !kCarouselEnabled || (isLandscape && !kCarouselShowInLandscape) || inApp || inSpotlight || inTodayView || inAppLibrary);
    if (hideCarousel) {
        if (gDuoDockCarousel) gDuoDockCarousel.hidden = YES;
    } else {
        DuoDockCarouselView *carousel = gDuoDockCarousel;
        if (!carousel || carousel.superview != rfv) {
            if (carousel) [carousel removeFromSuperview];
            carousel = (DuoDockCarouselView *)[rfv viewWithTag:kDuoDockCarouselTag];
            if (!carousel) {
                carousel = [[DuoDockCarouselView alloc] initWithFrame:CGRectMake(20, 28, 300, 78)];
                carousel.tag = kDuoDockCarouselTag;
                [rfv addSubview:carousel];
            }
            gDuoDockCarousel = carousel;
        }
        carousel.hidden = NO;
        carousel.userInteractionEnabled = YES;
        [rfv bringSubviewToFront:carousel];
        [carousel updateLayoutForContainerBounds:bounds dockFrame:dockFrame];
    }
}

static void updateAllLayoutsAnimated(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            Class iconControllerClass = objc_getClass("SBIconController");
            if (iconControllerClass) {
                id iconController = [iconControllerClass performSelector:@selector(sharedInstance)];
                id iconMgr = safeValueForKey(iconController, @"iconManager");
                id provider = safeValueForKey(iconMgr, @"listLayoutProvider");
                if (provider && [provider respondsToSelector:@selector(layoutForIconLocation:)]) {
                    [provider performSelector:@selector(layoutForIconLocation:) withObject:@"SBIconLocationRoot"];
                }
                UIView *rfv = resolveRootFolderView(nil);
                
                [UIView animateWithDuration:0.32 delay:0.0 usingSpringWithDamping:0.86 initialSpringVelocity:0.4 options:UIViewAnimationOptionCurveEaseInOut animations:^{
                    if ([iconController respondsToSelector:@selector(relayout)]) {
                        [iconController performSelector:@selector(relayout)];
                    }
                    if (gFloatingDockVC) {
                        SBFloatingDockView *fdv = safeValueForKey(gFloatingDockVC, @"floatingDockView") ?: safeValueForKey(gFloatingDockVC, @"_dockView");
                        if (fdv) {
                            [fdv setNeedsLayout];
                            [fdv layoutIfNeeded];
                        }
                    }
                    if (rfv) {
                        [rfv setNeedsLayout];
                        [rfv layoutIfNeeded];
                        updateDuoDockOverlaysOnRootView(rfv);
                    }
                } completion:nil];
            }
        } @catch (NSException *e) {}
    });
}

// MARK: - Notification Callbacks
static void preferencesChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    loadPreferences();
    updateAllLayoutsAnimated();
}

static void respringNotificationReceived(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        triggerRespring();
    });
}

static void resetNotificationReceived(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    NSArray *keys = @[
        @"enabled", @"dockSide", @"dockIconCount", @"dockIconScale", @"dockWidth",
        @"dockHeight", @"dockHeightPortrait", @"dockHeightLandscape", @"autoOrientationAdapt",
        @"rightMargin", @"edgeMargin", @"verticalOffset", @"cornerRadius",
        @"showRecentApps", @"dockInApps",
        @"dockBlurEnabled", @"dockBlurStyle", @"dockBlurAlpha",
        @"dockBorderEnabled", @"dockBorderWidth", @"dockShadowEnabled",
        @"hideDockLabels", @"hideHomeLabels",
        @"homeCompressGrid", @"homeRightInset", @"homeSideInsetPortrait", @"homeSideInsetLandscape", @"expandBottomRows",
        @"showSearchButton", @"searchButtonPosition", @"searchButtonSize", @"searchButtonOffsetY",
        @"searchSyncWithDock", @"searchIconColor",
        @"carouselEnabled", @"carouselShowInLandscape", @"carouselHeightPortrait", @"carouselHeightLandscape"
    ];
    for (NSString *k in keys) {
        CFPreferencesSetAppValue((__bridge CFStringRef)k, NULL, PREF_DOMAIN);
    }
    CFPreferencesAppSynchronize(PREF_DOMAIN);
    [[NSFileManager defaultManager] removeItemAtPath:PREF_PATH_ROOTLESS error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:PREF_PATH_ROOTFUL error:nil];
    preferencesChanged(NULL, NULL, NULL, NULL, NULL);
}

// MARK: - Safe Swizzle Helper
static void SafeSwizzle(Class cls, SEL origSEL, IMP newIMP, IMP *origIMP) {
    if (!cls) return;
    Method origMethod = class_getInstanceMethod(cls, origSEL);
    if (!origMethod) return;
    
    const char *types = method_getTypeEncoding(origMethod);
    if (class_addMethod(cls, origSEL, newIMP, types)) {
        if (origIMP) {
            *origIMP = method_getImplementation(origMethod);
        }
    } else {
        if (origIMP) {
            *origIMP = method_getImplementation(origMethod);
        }
        method_setImplementation(origMethod, newIMP);
    }
}

// MARK: - Custom Glass Platter & Native Background Suppression
static void hideBackgroundMaterialsSafely(UIView *view, UIView *protectedView1, UIView *protectedView2) {
    if (!view) return;
    for (UIView *sub in view.subviews) {
        if (sub.tag == kDuoDockPlatterTag) continue;
        if (protectedView1 && ([sub isEqual:protectedView1] || [protectedView1 isDescendantOfView:sub])) continue;
        if (protectedView2 && ([sub isEqual:protectedView2] || [protectedView2 isDescendantOfView:sub])) continue;
        
        NSString *clsName = NSStringFromClass([sub class]);
        if ([clsName containsString:@"Material"] ||
            [clsName containsString:@"Backdrop"] ||
            [clsName containsString:@"VisualEffect"] ||
            [clsName containsString:@"Platter"] ||
            [clsName containsString:@"Background"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
}

static void styleDuoDockPlatterInView(UIView *dockView, CGFloat cornerRadius, UIView *protected1, UIView *protected2) {
    if (!dockView) return;
    
    UIView *platter = safeValueForKey(dockView, @"mainPlatterView")
                   ?: safeValueForKey(dockView, @"platterView")
                   ?: safeValueForKey(dockView, @"_mainPlatterView")
                   ?: safeValueForKey(dockView, @"_platterView");
    
    if (platter) {
        if ((protected1 && [protected1 isDescendantOfView:platter]) ||
            (protected2 && [protected2 isDescendantOfView:platter])) {
            platter.frame = dockView.bounds;
            platter.hidden = NO;
            platter.alpha = 1.0;
            platter.backgroundColor = [UIColor clearColor];
            platter.clipsToBounds = NO;
            UIView *platterBg = safeValueForKey(platter, @"backgroundView") ?: safeValueForKey(platter, @"_backgroundView");
            if (platterBg && platterBg != protected1 && ![protected1 isDescendantOfView:platterBg]) {
                platterBg.hidden = YES;
                platterBg.alpha = 0.0;
            }
            hideBackgroundMaterialsSafely(platter, protected1, protected2);
        } else {
            platter.hidden = YES;
            platter.alpha = 0.0;
        }
    }
    hideBackgroundMaterialsSafely(dockView, protected1, protected2);
    
    UIView *customHost = [dockView viewWithTag:kDuoDockPlatterTag];
    UIVisualEffectView *blur = nil;
    if (!customHost) {
        customHost = [[UIView alloc] initWithFrame:dockView.bounds];
        customHost.tag = kDuoDockPlatterTag;
        customHost.userInteractionEnabled = NO;
        customHost.backgroundColor = [UIColor clearColor];
        customHost.clipsToBounds = NO;
        
        blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        blur.tag = kDuoDockPlatterTag + 1;
        blur.frame = customHost.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blur.userInteractionEnabled = NO;
        [customHost addSubview:blur];
        [dockView insertSubview:customHost atIndex:0];
    } else {
        blur = (UIVisualEffectView *)[customHost viewWithTag:kDuoDockPlatterTag + 1];
        [dockView sendSubviewToBack:customHost];
    }
    
    if (!CGRectEqualToRect(customHost.frame, dockView.bounds)) {
        customHost.frame = dockView.bounds;
    }
    applyDuoDockGlassStyleToView(customHost, blur, cornerRadius, YES, YES);
}

// MARK: - SBFloatingDockPlatterView Hooks (Prevent Horizontal Light Platter Flash)
static void (*orig_SBFloatingDockPlatterView_layoutSubviews)(id, SEL);
static void custom_SBFloatingDockPlatterView_layoutSubviews(SBFloatingDockPlatterView *self, SEL _cmd) {
    if (orig_SBFloatingDockPlatterView_layoutSubviews) {
        orig_SBFloatingDockPlatterView_layoutSubviews(self, _cmd);
    }
    if (!kEnabled || !isPadDevice()) return;
    
    @try {
        UIView *bg = safeValueForKey(self, @"backgroundView") ?: safeValueForKey(self, @"_backgroundView");
        if (bg) {
            bg.hidden = YES;
            bg.alpha = 0.0;
        }
        hideBackgroundMaterialsSafely(self, nil, nil);
    } @catch (NSException *e) {}
}

// MARK: - SBFloatingDockView Hooks (iPadOS 18.6.2 Frame Lock + In-App Hide + Layout)
static void applyFloatingDockLayout(SBFloatingDockView *dockView) {
    if (!dockView || !kEnabled || !isPadDevice()) return;
    
    @try {
        CGRect containerBounds = getActiveContainerBounds(dockView.superview);
        BOOL inApp = NO;
        BOOL shouldShow = YES;
        CGFloat presentedProgress = 1.0;
        queryFloatingDockPresentation(dockView, containerBounds, &inApp, &shouldShow, &presentedProgress);
        
        if (!shouldShow) {
            dockView.hidden = YES;
            dockView.alpha = 0.0;
            dockView.userInteractionEnabled = NO;
            return;
        }
        
        dockView.hidden = NO;
        dockView.alpha = inApp ? MIN(1.0, presentedProgress * 1.15) : 1.0;
        dockView.userInteractionEnabled = YES;
        dockView.clipsToBounds = NO;
        dockView.layer.masksToBounds = NO;
        
        CGRect dockFrame = calculateDuoDockFrameForBounds(containerBounds);
        if (inApp && presentedProgress < 0.99) {
            CGFloat slideDist = (dockFrame.size.width + kEdgeMargin + 24.0) * (1.0 - presentedProgress);
            dockFrame.origin.x += (kDockSide == 0 ? -slideDist : slideDist);
        }
        
        if (fabs(dockView.frame.origin.x - dockFrame.origin.x) > 0.5 ||
            fabs(dockView.frame.origin.y - dockFrame.origin.y) > 0.5 ||
            fabs(dockView.frame.size.width - dockFrame.size.width) > 0.5 ||
            fabs(dockView.frame.size.height - dockFrame.size.height) > 0.5) {
            gApplyingDockFrame = YES;
            dockView.frame = dockFrame;
            gApplyingDockFrame = NO;
        }
        
        CGFloat radius = (kCornerRadius > 0) ? MIN(kCornerRadius, dockFrame.size.width / 2.0) : (dockFrame.size.width / 2.0);
        
        UIView *userList = safeValueForKey(dockView, @"userIconListView") ?: safeValueForKey(dockView, @"_userIconListView");
        UIView *recentList = safeValueForKey(dockView, @"recentIconListView") ?: safeValueForKey(dockView, @"_recentIconListView");
        UIView *divider = safeValueForKey(dockView, @"dividerView") ?: safeValueForKey(dockView, @"_dividerView");
        
        if (!userList) {
            Class iconListCls = objc_getClass("SBIconListView");
            for (UIView *sub in dockView.subviews) {
                if (iconListCls && [sub isKindOfClass:iconListCls]) {
                    if (isRecentDockIconList((SBIconListView *)sub)) {
                        if (!recentList) recentList = sub;
                    } else {
                        userList = sub;
                    }
                }
            }
        }
        
        styleDuoDockPlatterInView(dockView, radius, userList, recentList);
        
        NSArray *recentIcons = collectOrderedIconViews(recentList);
        BOOL showRecent = (kShowRecentApps && recentList && recentIcons.count > 0);
        
        if (showRecent) {
            CGFloat recentRatio = MIN(0.32, MAX(0.18, (CGFloat)recentIcons.count * 0.11));
            CGFloat recentH = round(dockFrame.size.height * recentRatio);
            CGFloat userH = dockFrame.size.height - recentH - 10.0;
            
            CGRect userZone = CGRectMake(0, 0, dockFrame.size.width, userH);
            CGRect recentZone = CGRectMake(0, userH + 10.0, dockFrame.size.width, recentH);
            
            if (userList) {
                userList.hidden = NO;
                userList.frame = userZone;
                applyVerticalIconLayoutInRect(userList, userZone);
            }
            if (divider) {
                divider.hidden = NO;
                divider.alpha = 0.35;
                divider.backgroundColor = [UIColor whiteColor];
                divider.frame = CGRectMake(16.0, userH + 4.5, dockFrame.size.width - 32.0, 1.0);
            }
            recentList.hidden = NO;
            recentList.alpha = 1.0;
            recentList.userInteractionEnabled = YES;
            recentList.frame = recentZone;
            applyVerticalIconLayoutInRect(recentList, recentZone);
        } else {
            if (recentList) {
                recentList.hidden = YES;
                recentList.alpha = 0.0;
                recentList.userInteractionEnabled = NO;
            }
            if (divider) {
                divider.hidden = YES;
                divider.alpha = 0.0;
            }
            if (userList) {
                userList.hidden = NO;
                userList.frame = dockView.bounds;
                applyVerticalIconLayoutInRect(userList, dockView.bounds);
            }
        }
        
        updateDuoDockOverlaysOnRootView(nil);
    } @catch (NSException *e) {
        gApplyingDockFrame = NO;
    }
}

static void (*orig_SBFloatingDockView_setFrame)(id, SEL, CGRect);
static void custom_SBFloatingDockView_setFrame(SBFloatingDockView *self, SEL _cmd, CGRect frame) {
    CGRect finalFrame = frame;
    if (!gApplyingDockFrame && kEnabled && isPadDevice()) {
        gLastAppleDockFrame = frame;
        gHasAppleDockFrame = YES;
        
        CGRect containerBounds = getActiveContainerBounds(self.superview);
        BOOL inApp = NO;
        BOOL shouldShow = YES;
        CGFloat presentedProgress = 1.0;
        queryFloatingDockPresentation(self, containerBounds, &inApp, &shouldShow, &presentedProgress);
        
        if (shouldShow) {
            finalFrame = calculateDuoDockFrameForBounds(containerBounds);
            if (inApp && presentedProgress < 0.99) {
                CGFloat slideDist = (finalFrame.size.width + kEdgeMargin + 24.0) * (1.0 - presentedProgress);
                finalFrame.origin.x += (kDockSide == 0 ? -slideDist : slideDist);
            }
        }
    }
    if (orig_SBFloatingDockView_setFrame) {
        orig_SBFloatingDockView_setFrame(self, _cmd, finalFrame);
    }
    if (!gApplyingDockFrame && kEnabled && isPadDevice()) {
        applyFloatingDockLayout(self);
    }
}

static void (*orig_SBFloatingDockView_layoutSubviews)(id, SEL);
static void custom_SBFloatingDockView_layoutSubviews(SBFloatingDockView *self, SEL _cmd) {
    if (orig_SBFloatingDockView_layoutSubviews) {
        orig_SBFloatingDockView_layoutSubviews(self, _cmd);
    }
    if (!kEnabled) return;
    
    if (!isPadDevice()) {
        @try {
            self.hidden = YES;
            self.alpha = 0.0;
            self.userInteractionEnabled = NO;
        } @catch (NSException *e) {}
        return;
    }
    
    applyFloatingDockLayout(self);
}

static UIView *(*orig_SBFloatingDockView_hitTest)(id, SEL, CGPoint, UIEvent *);
static UIView *custom_SBFloatingDockView_hitTest(UIView *self, SEL _cmd, CGPoint point, UIEvent *event) {
    if (kEnabled && isPadDevice()) {
        if (self.hidden || self.alpha < 0.05 || !self.userInteractionEnabled) {
            return nil;
        }
        if (!CGRectContainsPoint(self.bounds, point)) {
            return nil;
        }
    }
    if (orig_SBFloatingDockView_hitTest) {
        return orig_SBFloatingDockView_hitTest(self, _cmd, point, event);
    }
    return nil;
}

// MARK: - SBFloatingDockViewController & SBFloatingDockRootViewController Hooks
static void (*orig_SBFloatingDockVC_layoutFloatingDockView)(id, SEL);
static void custom_SBFloatingDockVC_layoutFloatingDockView(SBFloatingDockViewController *self, SEL _cmd) {
    if (orig_SBFloatingDockVC_layoutFloatingDockView) {
        orig_SBFloatingDockVC_layoutFloatingDockView(self, _cmd);
    }
    gFloatingDockVC = self;
    if (!kEnabled || !isPadDevice()) return;
    
    @try {
        SBFloatingDockView *dockView = safeValueForKey(self, @"floatingDockView") ?: safeValueForKey(self, @"_dockView");
        if (dockView) {
            applyFloatingDockLayout(dockView);
        }
    } @catch (NSException *e) {}
}

static void (*orig_SBFloatingDockVC_viewDidLayoutSubviews)(id, SEL);
static void custom_SBFloatingDockVC_viewDidLayoutSubviews(SBFloatingDockViewController *self, SEL _cmd) {
    if (orig_SBFloatingDockVC_viewDidLayoutSubviews) {
        orig_SBFloatingDockVC_viewDidLayoutSubviews(self, _cmd);
    }
    gFloatingDockVC = self;
    if (!kEnabled || !isPadDevice()) return;
    
    @try {
        if (self.view.superview && self.view.frame.size.height < self.view.superview.bounds.size.height * 0.9) {
            self.view.frame = self.view.superview.bounds;
        }
        SBFloatingDockView *dockView = safeValueForKey(self, @"floatingDockView") ?: safeValueForKey(self, @"_dockView");
        if (dockView) {
            applyFloatingDockLayout(dockView);
        }
    } @catch (NSException *e) {}
}

static void (*orig_SBFloatingDockVC_viewWillTransition)(id, SEL, CGSize, id);
static void custom_SBFloatingDockVC_viewWillTransition(SBFloatingDockViewController *self, SEL _cmd, CGSize size, id<UIViewControllerTransitionCoordinator> coordinator) {
    if (orig_SBFloatingDockVC_viewWillTransition) {
        orig_SBFloatingDockVC_viewWillTransition(self, _cmd, size, coordinator);
    }
    gFloatingDockVC = self;
    if (!kEnabled || !isPadDevice()) return;
    
    if (coordinator) {
        [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            @try {
                SBFloatingDockView *dockView = safeValueForKey(self, @"floatingDockView") ?: safeValueForKey(self, @"_dockView");
                if (dockView) applyFloatingDockLayout(dockView);
            } @catch (NSException *e) {}
        } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            @try {
                SBFloatingDockView *dockView = safeValueForKey(self, @"floatingDockView") ?: safeValueForKey(self, @"_dockView");
                if (dockView) applyFloatingDockLayout(dockView);
            } @catch (NSException *e) {}
        }];
    }
}

static void (*orig_SBFloatingDockRootVC_viewDidLayoutSubviews)(id, SEL);
static void custom_SBFloatingDockRootVC_viewDidLayoutSubviews(UIViewController *self, SEL _cmd) {
    if (orig_SBFloatingDockRootVC_viewDidLayoutSubviews) {
        orig_SBFloatingDockRootVC_viewDidLayoutSubviews(self, _cmd);
    }
    gFloatingDockRootVC = self;
    if (!kEnabled || !isPadDevice()) return;
    
    @try {
        SBFloatingDockViewController *vc = safeValueForKey(self, @"floatingDockViewController");
        if (vc) {
            gFloatingDockVC = vc;
            SBFloatingDockView *dockView = safeValueForKey(vc, @"floatingDockView") ?: safeValueForKey(vc, @"_dockView");
            if (dockView) applyFloatingDockLayout(dockView);
        }
    } @catch (NSException *e) {}
}

// MARK: - Classic SBDockView Hooks (iPhone iOS 15 - 18)
static void (*orig_SBDockView_layoutSubviews)(id, SEL);
static void custom_SBDockView_layoutSubviews(UIView *self, SEL _cmd) {
    if (orig_SBDockView_layoutSubviews) {
        orig_SBDockView_layoutSubviews(self, _cmd);
    }
    if (!kEnabled || isPadDevice()) return;
    
    @try {
        CGRect containerBounds = getActiveContainerBounds(self.superview);
        CGRect dockFrame = calculateDuoDockFrameForBounds(containerBounds);
        self.frame = dockFrame;
        self.clipsToBounds = NO;
        self.layer.masksToBounds = NO;
        
        CGFloat radius = (kCornerRadius > 0) ? MIN(kCornerRadius, dockFrame.size.width / 2.0) : (dockFrame.size.width / 2.0);
        
        UIView *bg = safeValueForKey(self, @"backgroundView") ?: safeValueForKey(self, @"_backgroundView");
        if (bg) {
            bg.hidden = YES;
            bg.alpha = 0.0;
        }
        
        UIView *iconListView = safeValueForKey(self, @"dockIconListView") ?: safeValueForKey(self, @"_iconListView");
        styleDuoDockPlatterInView(self, radius, iconListView, nil);
        
        if (iconListView) {
            iconListView.frame = self.bounds;
            applyVerticalIconLayoutInRect(iconListView, self.bounds);
        }
        
        updateDuoDockOverlaysOnRootView(self.superview);
    } @catch (NSException *e) {}
}

// MARK: - SBRootFolderView & SBIconController Hooks
static CGRect (*orig_SBRootFolderView_frameForDockView)(id, SEL);
static CGRect custom_SBRootFolderView_frameForDockView(UIView *self, SEL _cmd) {
    if (kEnabled && !isPadDevice()) {
        return calculateDuoDockFrameForBounds(getActiveContainerBounds(self));
    }
    if (orig_SBRootFolderView_frameForDockView) {
        return orig_SBRootFolderView_frameForDockView(self, _cmd);
    }
    return CGRectZero;
}

static void (*orig_SBRootFolderView_layoutSubviews)(id, SEL);
static void custom_SBRootFolderView_layoutSubviews(UIView *self, SEL _cmd) {
    if (orig_SBRootFolderView_layoutSubviews) {
        orig_SBRootFolderView_layoutSubviews(self, _cmd);
    }
    if (!kEnabled) return;
    updateDuoDockOverlaysOnRootView(self);
}

static void (*orig_SBRootFolderView_scrollViewDidScroll)(id, SEL, UIScrollView *);
static void custom_SBRootFolderView_scrollViewDidScroll(UIView *self, SEL _cmd, UIScrollView *scrollView) {
    if (orig_SBRootFolderView_scrollViewDidScroll) {
        orig_SBRootFolderView_scrollViewDidScroll(self, _cmd, scrollView);
    }
    if (!kEnabled) return;
    updateDuoDockOverlaysOnRootView(self);
}

static void (*orig_SBIconController_viewWillTransition)(id, SEL, CGSize, id);
static void custom_SBIconController_viewWillTransition(id self, SEL _cmd, CGSize size, id<UIViewControllerTransitionCoordinator> coordinator) {
    if (orig_SBIconController_viewWillTransition) {
        orig_SBIconController_viewWillTransition(self, _cmd, size, coordinator);
    }
    if (!kEnabled) return;
    
    if (coordinator) {
        [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            @try {
                if (gFloatingDockVC) {
                    SBFloatingDockView *fdv = safeValueForKey(gFloatingDockVC, @"floatingDockView") ?: safeValueForKey(gFloatingDockVC, @"_dockView");
                    if (fdv) applyFloatingDockLayout(fdv);
                }
                updateDuoDockOverlaysOnRootView(nil);
                if ([self respondsToSelector:@selector(relayout)]) {
                    [self performSelector:@selector(relayout)];
                }
            } @catch (NSException *e) {}
        } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            updateAllLayoutsAnimated();
        }];
    }
}

// MARK: - SBIconListView & SBHDefaultIconListLayoutProvider Hooks
static const void *kOrigPortraitInsetsKey = &kOrigPortraitInsetsKey;
static const void *kOrigLandscapeInsetsKey = &kOrigLandscapeInsetsKey;

static UIEdgeInsets computeAdjustedRootInsets(UIEdgeInsets baseInsets, BOOL isLandscape) {
    BOOL pad = isPadDevice();
    UIEdgeInsets adjusted = baseInsets;
    
    if (kHomeCompressGrid) {
        CGFloat configuredInset = isLandscape ? kHomeSideInsetLandscape : kHomeSideInsetPortrait;
        CGFloat dockOccupied = (configuredInset > 0) ? configuredInset : (kDockWidth + kEdgeMargin + 12.0);
        if (kDockSide == 0) {
            adjusted.left += dockOccupied;
        } else {
            adjusted.right += dockOccupied;
        }
    }
    
    if (kCarouselEnabled && (!isLandscape || kCarouselShowInLandscape)) {
        CGFloat carH = isLandscape ? kCarouselHeightLandscape : kCarouselHeightPortrait;
        CGFloat topPad = (pad ? 26.0 : 48.0) + carH + 10.0;
        if (adjusted.top < topPad) {
            adjusted.top = topPad;
        }
    }
    
    if (kExpandBottomRows) {
        CGFloat minBottom = pad ? (isLandscape ? 30.0 : 34.0) : 12.0;
        if (adjusted.bottom > minBottom) {
            adjusted.bottom = minBottom;
        }
    }
    return adjusted;
}

static id (*orig_SBHLayoutProvider_layoutForIconLocation)(id, SEL, NSString *);
static id custom_SBHLayoutProvider_layoutForIconLocation(id self, SEL _cmd, NSString *location) {
    id layout = nil;
    if (orig_SBHLayoutProvider_layoutForIconLocation) {
        layout = orig_SBHLayoutProvider_layoutForIconLocation(self, _cmd, location);
    }
    if (!layout || !location) return layout;
    
    if ([location isEqualToString:@"SBIconLocationRoot"]) {
        @try {
            SBIconListGridLayoutConfiguration *cfg = nil;
            if ([layout respondsToSelector:@selector(layoutConfiguration)]) {
                cfg = [layout layoutConfiguration];
            }
            if (cfg && [cfg respondsToSelector:@selector(portraitLayoutInsets)] && [cfg respondsToSelector:@selector(setPortraitLayoutInsets:)]) {
                NSValue *savedP = objc_getAssociatedObject(cfg, kOrigPortraitInsetsKey);
                if (!savedP) {
                    UIEdgeInsets origP = [cfg portraitLayoutInsets];
                    savedP = [NSValue valueWithUIEdgeInsets:origP];
                    objc_setAssociatedObject(cfg, kOrigPortraitInsetsKey, savedP, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                UIEdgeInsets adjP = kEnabled ? computeAdjustedRootInsets([savedP UIEdgeInsetsValue], NO) : [savedP UIEdgeInsetsValue];
                [cfg setPortraitLayoutInsets:adjP];
            }
            if (cfg && [cfg respondsToSelector:@selector(landscapeLayoutInsets)] && [cfg respondsToSelector:@selector(setLandscapeLayoutInsets:)]) {
                NSValue *savedL = objc_getAssociatedObject(cfg, kOrigLandscapeInsetsKey);
                if (!savedL) {
                    UIEdgeInsets origL = [cfg landscapeLayoutInsets];
                    savedL = [NSValue valueWithUIEdgeInsets:origL];
                    objc_setAssociatedObject(cfg, kOrigLandscapeInsetsKey, savedL, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                UIEdgeInsets adjL = kEnabled ? computeAdjustedRootInsets([savedL UIEdgeInsetsValue], YES) : [savedL UIEdgeInsetsValue];
                [cfg setLandscapeLayoutInsets:adjL];
            }
        } @catch (NSException *e) {}
    }
    return layout;
}

static NSUInteger (*orig_SBIconListView_maximumIconCount)(id, SEL);
static NSUInteger custom_SBIconListView_maximumIconCount(SBIconListView *self, SEL _cmd) {
    if (kEnabled && isDockIconList(self)) {
        return (NSUInteger)MAX(2, MIN(10, kDockIconCount));
    }
    if (orig_SBIconListView_maximumIconCount) {
        return orig_SBIconListView_maximumIconCount(self, _cmd);
    }
    return isPadDevice() ? 6 : 4;
}

static UIEdgeInsets (*orig_SBIconListView_layoutInsetsForOrientation)(id, SEL, NSInteger);
static UIEdgeInsets custom_SBIconListView_layoutInsetsForOrientation(SBIconListView *self, SEL _cmd, NSInteger orientation) {
    UIEdgeInsets insets = UIEdgeInsetsZero;
    if (orig_SBIconListView_layoutInsetsForOrientation) {
        insets = orig_SBIconListView_layoutInsetsForOrientation(self, _cmd, orientation);
    }
    if (!kEnabled) return insets;
    
    @try {
        NSString *loc = self.iconLocation ?: @"";
        BOOL isRootGrid = !isDockIconList(self) && [loc isEqualToString:@"SBIconLocationRoot"];
        if (isRootGrid) {
            BOOL isLandscape = (orientation == UIInterfaceOrientationLandscapeLeft || orientation == UIInterfaceOrientationLandscapeRight);
            return computeAdjustedRootInsets(insets, isLandscape);
        }
    } @catch (NSException *e) {}
    
    return insets;
}

// Keep Dock Icons strictly vertical even when SpringBoard calls layoutIconsNow / layoutSubviews directly!
static void enforceDockListVerticalIfApplicable(SBIconListView *listView) {
    if (!kEnabled || !listView) return;
    if (isDockIconList(listView)) {
        applyVerticalIconLayoutInRect(listView, listView.bounds);
    } else if (isRecentDockIconList(listView) && isPadDevice()) {
        if (!kShowRecentApps) {
            listView.hidden = YES;
            listView.alpha = 0.0;
        } else {
            applyVerticalIconLayoutInRect(listView, listView.bounds);
        }
    }
}

static void (*orig_SBIconListView_layoutSubviews)(id, SEL);
static void custom_SBIconListView_layoutSubviews(SBIconListView *self, SEL _cmd) {
    if (orig_SBIconListView_layoutSubviews) {
        orig_SBIconListView_layoutSubviews(self, _cmd);
    }
    enforceDockListVerticalIfApplicable(self);
}

static void (*orig_SBIconListView_layoutIconsNow)(id, SEL);
static void custom_SBIconListView_layoutIconsNow(SBIconListView *self, SEL _cmd) {
    if (orig_SBIconListView_layoutIconsNow) {
        orig_SBIconListView_layoutIconsNow(self, _cmd);
    }
    enforceDockListVerticalIfApplicable(self);
}

static void (*orig_SBIconView_setLabelHidden)(id, SEL, BOOL);
static void custom_SBIconView_setLabelHidden(SBIconView *self, SEL _cmd, BOOL hidden) {
    BOOL targetHidden = hidden;
    if (kEnabled) {
        BOOL inDock = NO;
        Class listCls = objc_getClass("SBIconListView");
        if (listCls && self.superview && [self.superview isKindOfClass:listCls]) {
            SBIconListView *lv = (SBIconListView *)self.superview;
            inDock = isDockIconList(lv) || isRecentDockIconList(lv);
        }
        if (inDock) {
            targetHidden = kHideDockLabels;
        } else if (kHideHomeLabels) {
            targetHidden = YES;
        }
    }
    if (orig_SBIconView_setLabelHidden) {
        orig_SBIconView_setLabelHidden(self, _cmd, targetHidden);
    }
}

// MARK: - Preferences.app Hooks
static void prefs_performRespring(void) {
    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR(PREF_RESPRING_NOTIFICATION),
        NULL,
        NULL,
        YES
    );
    notify_post(PREF_RESPRING_NOTIFICATION);
    
    pid_t pid;
    const char *args_sbreload[] = {"/var/jb/usr/bin/sbreload", NULL};
    if (access("/var/jb/usr/bin/sbreload", X_OK) == 0) {
        posix_spawn(&pid, "/var/jb/usr/bin/sbreload", NULL, NULL, (char *const *)args_sbreload, NULL);
    }
}

static void prefs_respringPrompt(UIViewController *controller, SEL _cmd, id sender) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"DuoDock"
                                                                   message:@"Khởi động lại SpringBoard (Respring) để áp dụng toàn bộ thay đổi ngay bây giờ?"
                                                            preferredStyle:(isPadDevice() ? UIAlertControllerStyleAlert : UIAlertControllerStyleActionSheet)];
    
    UIAlertAction *respringAction = [UIAlertAction actionWithTitle:@"Respring ngay"
                                                             style:UIAlertActionStyleDestructive
                                                           handler:^(UIAlertAction * _Nonnull action) {
        prefs_performRespring();
    }];
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"Huỷ"
                                                           style:UIAlertActionStyleCancel
                                                         handler:nil];
    [alert addAction:respringAction];
    [alert addAction:cancelAction];
    
    if (alert.popoverPresentationController) {
        if ([sender isKindOfClass:[UIBarButtonItem class]]) {
            alert.popoverPresentationController.barButtonItem = (UIBarButtonItem *)sender;
        } else if ([sender isKindOfClass:[UIView class]]) {
            alert.popoverPresentationController.sourceView = (UIView *)sender;
            alert.popoverPresentationController.sourceRect = ((UIView *)sender).bounds;
        } else {
            alert.popoverPresentationController.sourceView = controller.view;
            alert.popoverPresentationController.sourceRect = CGRectMake(controller.view.bounds.size.width / 2.0, 44.0, 1.0, 1.0);
        }
    }
    [controller presentViewController:alert animated:YES completion:nil];
}

static void prefs_resetToDefaults(UIViewController *controller, SEL _cmd, id sender) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Khôi phục mặc định"
                                                                   message:@"Đặt lại tất cả thiết lập DuoDock về chuẩn iPadOS / iOS ban đầu?"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    
    UIAlertAction *okAction = [UIAlertAction actionWithTitle:@"Đồng ý"
                                                       style:UIAlertActionStyleDestructive
                                                     handler:^(UIAlertAction * _Nonnull action) {
        resetNotificationReceived(NULL, NULL, NULL, NULL, NULL);
        notify_post(PREF_RESET_NOTIFICATION);
        if ([controller respondsToSelector:@selector(reloadSpecifiers)]) {
            [controller performSelector:@selector(reloadSpecifiers)];
        }
    }];
    UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"Huỷ"
                                                           style:UIAlertActionStyleCancel
                                                         handler:nil];
    [alert addAction:okAction];
    [alert addAction:cancelAction];
    [controller presentViewController:alert animated:YES completion:nil];
}

static void initPreferencesHooks(void) {
    Class listClass = objc_getClass("PSListController");
    if (listClass) {
        class_addMethod(listClass, @selector(respringPrompt:), (IMP)prefs_respringPrompt, "v@:@");
        class_addMethod(listClass, @selector(respringPrompt), (IMP)prefs_respringPrompt, "v@:");
        class_addMethod(listClass, @selector(respring:), (IMP)prefs_performRespring, "v@:@");
        class_addMethod(listClass, @selector(respring), (IMP)prefs_performRespring, "v@:");
        class_addMethod(listClass, @selector(resetToDefaults:), (IMP)prefs_resetToDefaults, "v@:@");
        class_addMethod(listClass, @selector(resetToDefaults), (IMP)prefs_resetToDefaults, "v@:");
    }
}

// MARK: - Constructor
__attribute__((constructor)) static void DuoDockInit(void) {
    @autoreleasepool {
        NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
        
        if ([bundleID isEqualToString:@"com.apple.Preferences"]) {
            initPreferencesHooks();
            return;
        }
        
        loadPreferences();
        
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            (CFNotificationCallback)preferencesChanged,
            CFSTR(PREF_CHANGED_NOTIFICATION),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            (CFNotificationCallback)respringNotificationReceived,
            CFSTR(PREF_RESPRING_NOTIFICATION),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            (CFNotificationCallback)resetNotificationReceived,
            CFSTR(PREF_RESET_NOTIFICATION),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
        
        // Rotation observers to guarantee iPad Portrait <-> Landscape stability
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserverForName:UIApplicationDidChangeStatusBarOrientationNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
            updateAllLayoutsAnimated();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                updateAllLayoutsAnimated();
            });
        }];
        [nc addObserverForName:UIDeviceOrientationDidChangeNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                updateAllLayoutsAnimated();
            });
        }];
        
        // iPadOS Floating Dock Engine
        Class floatDockClass = objc_getClass("SBFloatingDockView");
        if (floatDockClass) {
            SafeSwizzle(floatDockClass, @selector(setFrame:), (IMP)custom_SBFloatingDockView_setFrame, (IMP *)&orig_SBFloatingDockView_setFrame);
            SafeSwizzle(floatDockClass, @selector(layoutSubviews), (IMP)custom_SBFloatingDockView_layoutSubviews, (IMP *)&orig_SBFloatingDockView_layoutSubviews);
            SafeSwizzle(floatDockClass, @selector(hitTest:withEvent:), (IMP)custom_SBFloatingDockView_hitTest, (IMP *)&orig_SBFloatingDockView_hitTest);
        }
        
        Class platterClass = objc_getClass("SBFloatingDockPlatterView");
        if (platterClass) {
            SafeSwizzle(platterClass, @selector(layoutSubviews), (IMP)custom_SBFloatingDockPlatterView_layoutSubviews, (IMP *)&orig_SBFloatingDockPlatterView_layoutSubviews);
        }
        
        Class floatDockVCClass = objc_getClass("SBFloatingDockViewController");
        if (floatDockVCClass) {
            SafeSwizzle(floatDockVCClass, @selector(viewDidLayoutSubviews), (IMP)custom_SBFloatingDockVC_viewDidLayoutSubviews, (IMP *)&orig_SBFloatingDockVC_viewDidLayoutSubviews);
            SafeSwizzle(floatDockVCClass, @selector(viewWillTransitionToSize:withTransitionCoordinator:), (IMP)custom_SBFloatingDockVC_viewWillTransition, (IMP *)&orig_SBFloatingDockVC_viewWillTransition);
            SafeSwizzle(floatDockVCClass, NSSelectorFromString(@"_layoutFloatingDockView"), (IMP)custom_SBFloatingDockVC_layoutFloatingDockView, (IMP *)&orig_SBFloatingDockVC_layoutFloatingDockView);
        }
        
        Class floatDockRootVCClass = objc_getClass("SBFloatingDockRootViewController");
        if (floatDockRootVCClass) {
            SafeSwizzle(floatDockRootVCClass, @selector(viewDidLayoutSubviews), (IMP)custom_SBFloatingDockRootVC_viewDidLayoutSubviews, (IMP *)&orig_SBFloatingDockRootVC_viewDidLayoutSubviews);
        }
        
        // Classic iPhone Dock Engine
        Class dockViewClass = objc_getClass("SBDockView");
        if (dockViewClass) {
            SafeSwizzle(dockViewClass, @selector(layoutSubviews), (IMP)custom_SBDockView_layoutSubviews, (IMP *)&orig_SBDockView_layoutSubviews);
        }
        
        // Root Folder, Page Scroll & Rotation Coordinator
        Class rootFolderClass = objc_getClass("SBRootFolderView");
        if (rootFolderClass) {
            SafeSwizzle(rootFolderClass, @selector(_frameForDockView), (IMP)custom_SBRootFolderView_frameForDockView, (IMP *)&orig_SBRootFolderView_frameForDockView);
            SafeSwizzle(rootFolderClass, @selector(layoutSubviews), (IMP)custom_SBRootFolderView_layoutSubviews, (IMP *)&orig_SBRootFolderView_layoutSubviews);
            SafeSwizzle(rootFolderClass, @selector(scrollViewDidScroll:), (IMP)custom_SBRootFolderView_scrollViewDidScroll, (IMP *)&orig_SBRootFolderView_scrollViewDidScroll);
        }
        
        Class iconCtrlClass = objc_getClass("SBIconController");
        if (iconCtrlClass) {
            SafeSwizzle(iconCtrlClass, @selector(viewWillTransitionToSize:withTransitionCoordinator:), (IMP)custom_SBIconController_viewWillTransition, (IMP *)&orig_SBIconController_viewWillTransition);
        }
        
        // iPadOS 18 Home Grid Insets Provider
        Class layoutProviderClass = objc_getClass("SBHDefaultIconListLayoutProvider");
        if (layoutProviderClass) {
            SafeSwizzle(layoutProviderClass, @selector(layoutForIconLocation:), (IMP)custom_SBHLayoutProvider_layoutForIconLocation, (IMP *)&orig_SBHLayoutProvider_layoutForIconLocation);
        }
        
        // Icon List Views (Dock Vertical Lock + Grid Insets)
        Class iconListViewClass = objc_getClass("SBIconListView");
        if (iconListViewClass) {
            SafeSwizzle(iconListViewClass, @selector(maximumIconCount), (IMP)custom_SBIconListView_maximumIconCount, (IMP *)&orig_SBIconListView_maximumIconCount);
            SafeSwizzle(iconListViewClass, @selector(layoutInsetsForOrientation:), (IMP)custom_SBIconListView_layoutInsetsForOrientation, (IMP *)&orig_SBIconListView_layoutInsetsForOrientation);
            SafeSwizzle(iconListViewClass, @selector(layoutSubviews), (IMP)custom_SBIconListView_layoutSubviews, (IMP *)&orig_SBIconListView_layoutSubviews);
            SafeSwizzle(iconListViewClass, @selector(layoutIconsNow), (IMP)custom_SBIconListView_layoutIconsNow, (IMP *)&orig_SBIconListView_layoutIconsNow);
        }
        
        Class iconViewClass = objc_getClass("SBIconView");
        if (iconViewClass) {
            SafeSwizzle(iconViewClass, @selector(setLabelHidden:), (IMP)custom_SBIconView_setLabelHidden, (IMP *)&orig_SBIconView_setLabelHidden);
        }
    }
}
