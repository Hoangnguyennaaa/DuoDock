#import "Tweak.h"

// MARK: - Device Helper
static inline BOOL isPadDevice(void) {
    return ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad);
}

static inline id safeValueForKey(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try {
        SEL sel = NSSelectorFromString(key);
        if ([obj respondsToSelector:sel]) {
            return [obj valueForKey:key];
        }
        return [obj valueForKey:key];
    } @catch (NSException *e) {
        return nil;
    }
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
static BOOL kShowRecentApps = NO;      // Hiển thị Recent/Suggested Apps trên Dock iPad
static BOOL kDockInApps = YES;         // Cho phép trượt Dock dọc khi vuốt lên trong App trên iPad

// Deep Dock Styling (Solo & Liquid Glass)
static BOOL kDockBlurEnabled = YES;
static NSInteger kDockBlurStyle = 4;   // 0=Tối, 1=Sáng, 2=Siêu Mỏng, 3=Trong Suốt, 4=Liquid Glass (Solo)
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
static CGFloat kCarouselHeightPortrait = 104.0;
static CGFloat kCarouselHeightLandscape = 82.0;

// Tags & Weak Global References
static const NSInteger kDuoDockPlatterTag = 998811;
static const NSInteger kDuoDockSearchButtonTag = 998822;
static const NSInteger kDuoDockCarouselTag = 998833;

static __weak DuoDockSearchButton *gDuoDockSearchButton = nil;
static __weak DuoDockCarouselView *gDuoDockCarousel = nil;
static __weak SBFloatingDockViewController *gFloatingDockVC = nil;

// MARK: - MediaRemote Dynamic Loader (Solo Media Card)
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

// MARK: - Helper to Read & Write Preferences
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

// MARK: - Preference Loader (With Smart iPad Gen 9 vs iPhone Defaults)
static void loadPreferences(void) {
    BOOL pad = isPadDevice();
    
    kEnabled = [getPref(@"enabled", @YES) boolValue];
    kDockSide = [getPref(@"dockSide", @1) integerValue];
    kDockIconCount = [getPref(@"dockIconCount", pad ? @6 : @4) integerValue];
    kDockIconScale = [getPref(@"dockIconScale", pad ? @(0.88) : @(0.85)) doubleValue];
    kDockWidth = [getPref(@"dockWidth", pad ? @(82.0) : @(74.0)) doubleValue];
    
    // Backward compatibility with legacy "dockHeight" and "rightMargin" keys
    id legacyHeight = getPref(@"dockHeight", nil);
    id portraitHeightPref = getPref(@"dockHeightPortrait", legacyHeight ?: (pad ? @(480.0) : @(320.0)));
    id landscapeHeightPref = getPref(@"dockHeightLandscape", pad ? @(380.0) : @(240.0));
    kDockHeightPortrait = [portraitHeightPref doubleValue];
    kDockHeightLandscape = [landscapeHeightPref doubleValue];
    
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
    kCarouselHeightPortrait = [getPref(@"carouselHeightPortrait", pad ? @(104.0) : @(92.0)) doubleValue];
    kCarouselHeightLandscape = [getPref(@"carouselHeightLandscape", pad ? @(82.0) : @(76.0)) doubleValue];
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

// MARK: - Glass Styling Helper (Shared across Dock, Search Button & Solo Carousel)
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
    
    // Border
    if (useBorder) {
        if (style == 4) { // Solo Liquid Glass luminous specular rim
            hostView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.42].CGColor;
            hostView.layer.borderWidth = MAX(borderW, 0.9);
        } else if (style == 1) { // Kính Sáng
            hostView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;
            hostView.layer.borderWidth = borderW;
        } else {
            hostView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.30].CGColor;
            hostView.layer.borderWidth = borderW;
        }
    } else {
        hostView.layer.borderWidth = 0.0;
    }
    
    // 3D Shadow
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
    
    // Blur Material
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
            
            if (style == 1) { // Kính Sáng
                blurEffectStyle = UIBlurEffectStyleSystemChromeMaterialLight;
                tintOverlay = [UIColor colorWithWhite:1.0 alpha:0.28];
            } else if (style == 2) { // Siêu Mỏng
                blurEffectStyle = UIBlurEffectStyleSystemUltraThinMaterial;
                tintOverlay = [UIColor colorWithWhite:0.5 alpha:0.10];
            } else if (style == 4) { // Liquid Glass (Solo iOS 18+ aesthetic)
                blurEffectStyle = UIBlurEffectStyleSystemUltraThinMaterial;
                tintOverlay = [UIColor colorWithWhite:1.0 alpha:0.14];
            } else { // Kính Tối
                blurEffectStyle = UIBlurEffectStyleSystemChromeMaterialDark;
                tintOverlay = [UIColor colorWithWhite:0.0 alpha:0.28];
            }
            blurView.effect = [UIBlurEffect effectWithStyle:blurEffectStyle];
            blurView.contentView.backgroundColor = tintOverlay;
        }
    }
}

// MARK: - Active Bounds & Orientation Helpers (iPad Gen 9 Portrait & Landscape)
static CGRect getActiveContainerBounds(UIView *preferredView) {
    if (preferredView && preferredView.bounds.size.width > 100.0 && preferredView.bounds.size.height > 100.0) {
        return preferredView.bounds;
    }
    @try {
        Class icClass = objc_getClass("SBIconController");
        if (icClass) {
            id ic = [icClass performSelector:@selector(sharedInstance)];
            UIView *rfv = safeValueForKey(ic, @"_rootFolderView") ?: safeValueForKey(ic, @"rootFolderView");
            if (rfv && rfv.bounds.size.width > 100.0 && rfv.bounds.size.height > 100.0) {
                return rfv.bounds;
            }
        }
    } @catch (NSException *e) {}
    return [UIScreen mainScreen].bounds;
}

static BOOL isAppFrontMost(void) {
    @try {
        UIApplication *app = [UIApplication sharedApplication];
        SEL frontSel = NSSelectorFromString(@"_accessibilityFrontMostApplication");
        if ([app respondsToSelector:frontSel]) {
            id frontApp = ((id (*)(id, SEL))objc_msgSend)(app, frontSel);
            return (frontApp != nil);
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
        // Reserve breathing room for Spotlight button when needed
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

static CGRect calculateDuoDockFrame(void) {
    return calculateDuoDockFrameForBounds(getActiveContainerBounds(nil));
}

// MARK: - Vertical Icon Layout (Supports iOS 15-18 & iPadOS 18.6.2 SBFloatingDockIconListView)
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
    if (!listView) return;
    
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
        
        // Reset transform before measuring intrinsic icon bounds
        iconView.transform = CGAffineTransformIdentity;
        
        CGFloat baseW = iconView.bounds.size.width;
        CGFloat baseH = iconView.bounds.size.height;
        if (baseW < 20.0) baseW = pad ? 64.0 : 60.0;
        if (baseH < 20.0) baseH = baseW;
        
        CGFloat maxFitW = (dockW - 12.0) / baseW;
        CGFloat maxFitH = (slotHeight - 4.0) / baseH;
        CGFloat scale = MIN(kDockIconScale, MIN(maxFitW, maxFitH));
        if (scale < 0.42) scale = 0.42;
        if (scale > 1.25) scale = 1.25;
        
        CGFloat centerY = topPadding + (i * slotHeight) + (slotHeight / 2.0);
        CGFloat centerX = dockW / 2.0;
        
        iconView.center = CGPointMake(centerX, centerY);
        iconView.transform = CGAffineTransformMakeScale(scale, scale);
    }
}

// MARK: - Spotlight Search Trigger (iOS 15 - iPadOS 18.6.2)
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
            
            // Fallback for newer SpringBoard Spotlight controllers (iOS 17/18)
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

// MARK: - Solo-Inspired Floating Carousel Hub (Clock/Battery, Media Card, Quick Actions)
static void updateAllLayoutsAnimated(void);

@implementation DuoDockCarouselView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        initMediaRemote();
        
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
        _pageControl.transform = CGAffineTransformMakeScale(0.75, 0.75);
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
        
        [[UIDevice currentDevice] setBatteryMonitoringEnabled:YES];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshClockAndBattery)
                                                     name:UIDeviceBatteryLevelDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(refreshClockAndBattery)
                                                     name:UIDeviceBatteryStateDidChangeNotification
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
    btn.layer.cornerRadius = 14.0;
    if (@available(iOS 13.0, *)) {
        btn.layer.cornerCurve = kCACornerCurveContinuous;
    }
    btn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    btn.layer.borderWidth = 0.7;
    
    UIImage *img = [UIImage systemImageNamed:symbol];
    if (@available(iOS 13.0, *)) {
        img = [img imageWithConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16.0 weight:UIImageSymbolWeightSemibold]];
    }
    [btn setImage:img forState:UIControlStateNormal];
    [btn setTitle:[NSString stringWithFormat:@" %@", title] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
    btn.tintColor = [UIColor whiteColor];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)buildPages {
    // Page 1: Solo Clock, Date & Battery Status
    UIView *page1 = [[UIView alloc] initWithFrame:CGRectZero];
    
    _timeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:34.0 weight:UIFontWeightBold];
    _timeLabel.textColor = [UIColor whiteColor];
    [page1 addSubview:_timeLabel];
    
    _dateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _dateLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    _dateLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
    [page1 addSubview:_dateLabel];
    
    _batteryIconView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _batteryIconView.contentMode = UIViewContentModeScaleAspectFit;
    _batteryIconView.tintColor = [UIColor systemGreenColor];
    [page1 addSubview:_batteryIconView];
    
    _batteryLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _batteryLabel.font = [UIFont monospacedDigitSystemFontOfSize:14.0 weight:UIFontWeightSemibold];
    _batteryLabel.textColor = [UIColor whiteColor];
    _batteryLabel.textAlignment = NSTextAlignmentRight;
    [page1 addSubview:_batteryLabel];
    
    // Page 2: Solo Media Player Card
    UIView *page2 = [[UIView alloc] initWithFrame:CGRectZero];
    
    _artworkImageView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _artworkImageView.contentMode = UIViewContentModeScaleAspectFill;
    _artworkImageView.layer.cornerRadius = 12.0;
    if (@available(iOS 13.0, *)) {
        _artworkImageView.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _artworkImageView.clipsToBounds = YES;
    _artworkImageView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    [page2 addSubview:_artworkImageView];
    
    _trackTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _trackTitleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightBold];
    _trackTitleLabel.textColor = [UIColor whiteColor];
    _trackTitleLabel.text = @"Không có nhạc đang phát";
    [page2 addSubview:_trackTitleLabel];
    
    _trackArtistLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _trackArtistLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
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
    CGFloat pageWidth = scrollView.bounds.size.width;
    if (pageWidth > 1.0) {
        NSInteger page = (NSInteger)llround(scrollView.contentOffset.x / pageWidth);
        if (page < 0) page = 0;
        if (page >= (NSInteger)_pages.count) page = _pages.count - 1;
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
        [dateFmt setDateFormat:@"EEEE, dd 'Th'MM"];
    });
    
    _timeLabel.text = [timeFmt stringFromDate:now];
    NSString *dateStr = [dateFmt stringFromDate:now];
    if (dateStr.length > 0) {
        dateStr = [[[dateStr substringToIndex:1] uppercaseString] stringByAppendingString:[dateStr substringFromIndex:1]];
    }
    _dateLabel.text = dateStr;
    
    [[UIDevice currentDevice] setBatteryMonitoringEnabled:YES];
    float level = [UIDevice currentDevice].batteryLevel;
    UIDeviceBatteryState state = [UIDevice currentDevice].batteryState;
    if (level < 0.0f) {
        _batteryLabel.text = @"--%";
        _batteryIconView.image = [UIImage systemImageNamed:@"battery.100"];
    } else {
        int pct = (int)llroundf(level * 100.0f);
        _batteryLabel.text = [NSString stringWithFormat:@"%d%%", pct];
        NSString *iconName = @"battery.100";
        if (state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull) {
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

// Media Controls (MRMediaRemoteCommand: 2 = TogglePlayPause, 4 = NextTrack, 5 = PreviousTrack)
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

// Shortcut Actions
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
    CGFloat radius = MIN(self.bounds.size.height / 2.6, 26.0);
    if (radius < 18.0) radius = 18.0;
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
    BOOL isLandscape = (bounds.size.width > bounds.size.height);
    BOOL pad = isPadDevice();
    
    CGFloat dockOccupied = (dockFrame.size.width > 10.0) ? (dockFrame.size.width + kEdgeMargin + 14.0) : (isLandscape ? kHomeSideInsetLandscape : kHomeSideInsetPortrait);
    CGFloat leftMargin = (kDockSide == 0) ? (dockOccupied + 12.0) : (pad ? 26.0 : 16.0);
    CGFloat rightMargin = (kDockSide == 1) ? (dockOccupied + 12.0) : (pad ? 26.0 : 16.0);
    
    CGFloat availW = bounds.size.width - leftMargin - rightMargin;
    if (availW < 220.0) availW = 220.0;
    CGFloat cardW = pad ? MIN(availW, isLandscape ? 620.0 : 580.0) : availW;
    CGFloat cardH = isLandscape ? kCarouselHeightLandscape : kCarouselHeightPortrait;
    if (cardH < 64.0) cardH = 64.0;
    if (cardH > 140.0) cardH = 140.0;
    
    CGFloat cardX = leftMargin + (availW - cardW) / 2.0;
    CGFloat cardY = pad ? (isLandscape ? 26.0 : 30.0) : 52.0;
    
    CGRect targetFrame = CGRectMake(round(cardX), round(cardY), round(cardW), round(cardH));
    if (fabs(self.frame.origin.x - targetFrame.origin.x) > 0.5 ||
        fabs(self.frame.origin.y - targetFrame.origin.y) > 0.5 ||
        fabs(self.frame.size.width - targetFrame.size.width) > 0.5 ||
        fabs(self.frame.size.height - targetFrame.size.height) > 0.5) {
        self.frame = targetFrame;
    }
    
    CGFloat pageCtrlH = 14.0;
    _scrollView.frame = CGRectMake(0, 0, cardW, cardH - 10.0);
    _scrollView.contentSize = CGSizeMake(cardW * _pages.count, cardH - 10.0);
    _pageControl.frame = CGRectMake(0, cardH - pageCtrlH - 2.0, cardW, pageCtrlH);
    
    CGFloat pageH = _scrollView.bounds.size.height;
    for (NSUInteger i = 0; i < _pages.count; i++) {
        _pages[i].frame = CGRectMake(i * cardW, 0, cardW, pageH);
    }
    
    // Layout Page 1 (Clock + Date + Battery)
    CGFloat padX = 22.0;
    CGFloat fontSize = (cardH < 90.0) ? 28.0 : 36.0;
    _timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:fontSize weight:UIFontWeightBold];
    _timeLabel.frame = CGRectMake(padX, (cardH < 90.0) ? 8.0 : 12.0, cardW * 0.55, fontSize + 4.0);
    _dateLabel.frame = CGRectMake(padX + 2.0, CGRectGetMaxY(_timeLabel.frame) - 2.0, cardW * 0.65, 20.0);
    
    _batteryLabel.frame = CGRectMake(cardW - padX - 58.0, (pageH - 22.0) / 2.0, 58.0, 22.0);
    _batteryIconView.frame = CGRectMake(CGRectGetMinX(_batteryLabel.frame) - 30.0, (pageH - 22.0) / 2.0, 26.0, 22.0);
    
    // Layout Page 2 (Now Playing Media)
    CGFloat artSize = MAX(pageH - 24.0, 44.0);
    _artworkImageView.frame = CGRectMake(18.0, (pageH - artSize) / 2.0, artSize, artSize);
    CGFloat controlsW = 122.0;
    CGFloat textX = CGRectGetMaxX(_artworkImageView.frame) + 12.0;
    CGFloat textW = MAX(cardW - textX - controlsW - 14.0, 80.0);
    _trackTitleLabel.frame = CGRectMake(textX, (pageH / 2.0) - 20.0, textW, 22.0);
    _trackArtistLabel.frame = CGRectMake(textX, (pageH / 2.0) + 2.0, textW, 18.0);
    
    UIView *page2 = _pages[1];
    UIView *prevBtn = [page2 viewWithTag:101];
    UIView *nextBtn = [page2 viewWithTag:103];
    CGFloat btnY = (pageH - 36.0) / 2.0;
    prevBtn.frame = CGRectMake(cardW - controlsW - 8.0, btnY, 36.0, 36.0);
    _playPauseButton.frame = CGRectMake(cardW - controlsW + 34.0, btnY, 38.0, 36.0);
    nextBtn.frame = CGRectMake(cardW - controlsW + 78.0, btnY, 36.0, 36.0);
    
    // Layout Page 3 (4 Quick Shortcut Pills)
    UIView *page3 = _pages[2];
    CGFloat gap = 8.0;
    CGFloat marginX = 16.0;
    CGFloat btnW = (cardW - (marginX * 2.0) - (gap * 3.0)) / 4.0;
    CGFloat btnH = MIN(pageH - 22.0, 46.0);
    CGFloat rowY = (pageH - btnH) / 2.0;
    for (NSInteger i = 0; i < 4; i++) {
        UIView *b = [page3 viewWithTag:(201 + i)];
        b.frame = CGRectMake(marginX + i * (btnW + gap), rowY, btnW, btnH);
    }
    
    [self updateAppearance];
}

@end

// MARK: - Overlay Management on SBRootFolderView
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

static void updateDuoDockSearchButton(UIView *containerView, CGRect dockFrame) {
    containerView = resolveRootFolderView(containerView);
    if (!containerView) return;
    
    for (UIView *subview in [containerView.subviews copy]) {
        if (subview.tag == kDuoDockSearchButtonTag && subview != gDuoDockSearchButton) {
            [subview removeFromSuperview];
        }
    }
    
    if (!kEnabled || !kShowSearchButton || isAppFrontMost() || isSpotlightCurrentlyShowing()) {
        if (gDuoDockSearchButton) {
            gDuoDockSearchButton.hidden = YES;
        }
        return;
    }
    
    DuoDockSearchButton *btn = gDuoDockSearchButton;
    if (!btn || btn.superview != containerView) {
        if (btn) [btn removeFromSuperview];
        btn = (DuoDockSearchButton *)[containerView viewWithTag:kDuoDockSearchButtonTag];
        if (!btn) {
            CGRect initialFrame = calculateDuoDockSearchButtonFrame(dockFrame, containerView.bounds);
            btn = [[DuoDockSearchButton alloc] initWithFrame:initialFrame];
            btn.tag = kDuoDockSearchButtonTag;
            [containerView addSubview:btn];
        }
        gDuoDockSearchButton = btn;
    }
    
    btn.tag = kDuoDockSearchButtonTag;
    btn.hidden = NO;
    btn.userInteractionEnabled = YES;
    [containerView bringSubviewToFront:btn];
    [btn updateAppearanceWithDockFrame:dockFrame containerBounds:containerView.bounds];
}

static void updateSoloCarousel(UIView *containerView, CGRect dockFrame) {
    containerView = resolveRootFolderView(containerView);
    if (!containerView) return;
    
    for (UIView *subview in [containerView.subviews copy]) {
        if (subview.tag == kDuoDockCarouselTag && subview != gDuoDockCarousel) {
            [subview removeFromSuperview];
        }
    }
    
    BOOL isLandscape = (containerView.bounds.size.width > containerView.bounds.size.height);
    BOOL shouldHide = (!kEnabled || !kCarouselEnabled || (isLandscape && !kCarouselShowInLandscape) || isAppFrontMost() || isSpotlightCurrentlyShowing());
    
    if (shouldHide) {
        if (gDuoDockCarousel) {
            gDuoDockCarousel.hidden = YES;
        }
        return;
    }
    
    DuoDockCarouselView *carousel = gDuoDockCarousel;
    if (!carousel || carousel.superview != containerView) {
        if (carousel) [carousel removeFromSuperview];
        carousel = (DuoDockCarouselView *)[containerView viewWithTag:kDuoDockCarouselTag];
        if (!carousel) {
            carousel = [[DuoDockCarouselView alloc] initWithFrame:CGRectMake(20, 30, 300, 96)];
            carousel.tag = kDuoDockCarouselTag;
            [containerView addSubview:carousel];
        }
        gDuoDockCarousel = carousel;
    }
    
    carousel.tag = kDuoDockCarouselTag;
    carousel.hidden = NO;
    carousel.userInteractionEnabled = YES;
    [containerView bringSubviewToFront:carousel];
    [carousel updateLayoutForContainerBounds:containerView.bounds dockFrame:dockFrame];
}

static void updateAllLayoutsAnimated(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            Class iconControllerClass = objc_getClass("SBIconController");
            if (iconControllerClass) {
                id iconController = [iconControllerClass performSelector:@selector(sharedInstance)];
                UIView *rootView = resolveRootFolderView(nil);
                CGRect bounds = getActiveContainerBounds(rootView);
                CGRect dockFrame = calculateDuoDockFrameForBounds(bounds);
                
                if (rootView) {
                    updateDuoDockSearchButton(rootView, dockFrame);
                    updateSoloCarousel(rootView, dockFrame);
                }
                
                if (gFloatingDockVC) {
                    [gFloatingDockVC.view setNeedsLayout];
                    [gFloatingDockVC.floatingDockView setNeedsLayout];
                }
                
                if ([iconController respondsToSelector:@selector(relayout)]) {
                    [UIView animateWithDuration:0.35 delay:0.0 usingSpringWithDamping:0.86 initialSpringVelocity:0.4 options:UIViewAnimationOptionCurveEaseInOut animations:^{
                        [iconController performSelector:@selector(relayout)];
                        if (gFloatingDockVC && gFloatingDockVC.floatingDockView) {
                            [gFloatingDockVC.floatingDockView layoutIfNeeded];
                        }
                        if (rootView) {
                            [rootView layoutIfNeeded];
                        }
                    } completion:nil];
                }
            }
        } @catch (NSException *e) {}
    });
}

// MARK: - Notifications Callbacks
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

// MARK: - Safe Swizzle Helper (ARM64 & ARM64e)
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

// MARK: - Helper to Apply Custom Glass Platter on SBFloatingDockView (iPadOS 15-18.6.2)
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
        if (protected1 && [protected1 isDescendantOfView:platter]) {
            platter.frame = dockView.bounds;
            platter.hidden = NO;
            platter.alpha = 1.0;
            platter.backgroundColor = [UIColor clearColor];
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

// MARK: - SBFloatingDockView Hooks (Core Engine for iPadOS 18.6.2!)
static void (*orig_SBFloatingDockView_layoutSubviews)(id, SEL);
static void custom_SBFloatingDockView_layoutSubviews(SBFloatingDockView *self, SEL _cmd) {
    if (orig_SBFloatingDockView_layoutSubviews) {
        orig_SBFloatingDockView_layoutSubviews(self, _cmd);
    }
    if (!kEnabled) return;
    
    // Trên iPhone: vô hiệu hóa SBFloatingDockView nếu có tweak khác bật (giữ hành vi cũ)
    if (!isPadDevice()) {
        @try {
            self.hidden = YES;
            self.alpha = 0.0;
            self.userInteractionEnabled = NO;
        } @catch (NSException *e) {}
        return;
    }
    
    // Trên iPad (iPadOS 18.6.2 / iPad Gen 9): SBFloatingDockView CHÍNH LÀ Dock gốc!
    @try {
        BOOL inApp = isAppFrontMost();
        CGFloat presentedProgress = 1.0;
        if (gFloatingDockVC && [gFloatingDockVC respondsToSelector:@selector(presentedProgress)]) {
            presentedProgress = ((CGFloat (*)(id, SEL))objc_msgSend)(gFloatingDockVC, @selector(presentedProgress));
        }
        
        if (inApp && (!kDockInApps || presentedProgress <= 0.03)) {
            self.hidden = YES;
            self.alpha = 0.0;
            self.userInteractionEnabled = NO;
            return;
        }
        
        self.hidden = NO;
        self.alpha = inApp ? MIN(1.0, presentedProgress * 1.15) : 1.0;
        self.userInteractionEnabled = YES;
        self.clipsToBounds = NO;
        self.layer.masksToBounds = NO;
        
        CGRect containerBounds = getActiveContainerBounds(self.superview);
        CGRect dockFrame = calculateDuoDockFrameForBounds(containerBounds);
        
        // Hiệu ứng trượt ngang mượt từ mép màn hình khi vuốt gọi Dock trong App
        if (inApp && presentedProgress < 0.99) {
            CGFloat slideDist = (dockFrame.size.width + kEdgeMargin + 20.0) * (1.0 - presentedProgress);
            dockFrame.origin.x += (kDockSide == 0 ? -slideDist : slideDist);
        }
        
        if (fabs(self.frame.origin.x - dockFrame.origin.x) > 0.5 ||
            fabs(self.frame.origin.y - dockFrame.origin.y) > 0.5 ||
            fabs(self.frame.size.width - dockFrame.size.width) > 0.5 ||
            fabs(self.frame.size.height - dockFrame.size.height) > 0.5) {
            self.frame = dockFrame;
        }
        
        CGFloat radius = (kCornerRadius > 0) ? MIN(kCornerRadius, dockFrame.size.width / 2.0) : (dockFrame.size.width / 2.0);
        
        UIView *userList = safeValueForKey(self, @"userIconListView") ?: safeValueForKey(self, @"_userIconListView");
        UIView *recentList = safeValueForKey(self, @"recentIconListView") ?: safeValueForKey(self, @"_recentIconListView");
        UIView *divider = safeValueForKey(self, @"dividerView") ?: safeValueForKey(self, @"_dividerView");
        
        // Tìm dự phòng nếu KVC tên biến thay đổi trên iPadOS 18.6.2
        if (!userList) {
            Class iconListCls = objc_getClass("SBIconListView");
            for (UIView *sub in self.subviews) {
                if (iconListCls && [sub isKindOfClass:iconListCls]) {
                    NSString *loc = safeValueForKey(sub, @"iconLocation") ?: @"";
                    if ([loc containsString:@"Suggestions"] || [loc containsString:@"Recent"]) {
                        if (!recentList) recentList = sub;
                    } else {
                        userList = sub;
                    }
                }
            }
        }
        
        styleDuoDockPlatterInView(self, radius, userList, recentList);
        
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
                userList.frame = self.bounds;
                applyVerticalIconLayoutInRect(userList, self.bounds);
            }
        }
        
        UIView *rfv = resolveRootFolderView(nil);
        if (rfv) {
            updateDuoDockSearchButton(rfv, dockFrame);
            updateSoloCarousel(rfv, dockFrame);
        }
    } @catch (NSException *e) {}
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

// MARK: - SBFloatingDockViewController Hooks (Ensure Superview & Rotation Sync on iPadOS 18.6.2)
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
            [dockView setNeedsLayout];
            [dockView layoutIfNeeded];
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
            [dockView setNeedsLayout];
            [dockView layoutIfNeeded];
        }
    } @catch (NSException *e) {}
}

static void (*orig_SBFloatingDockVC_viewWillTransition)(id, SEL, CGSize, id);
static void custom_SBFloatingDockVC_viewWillTransition(SBFloatingDockViewController *self, SEL _cmd, CGSize size, id<UIViewControllerTransitionCoordinator> coordinator) {
    if (orig_SBFloatingDockVC_viewWillTransition) {
        orig_SBFloatingDockVC_viewWillTransition(self, _cmd, size, coordinator);
    }
    if (!kEnabled || !isPadDevice()) return;
    
    if (coordinator) {
        [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            @try {
                SBFloatingDockView *dockView = safeValueForKey(self, @"floatingDockView") ?: safeValueForKey(self, @"_dockView");
                if (dockView) {
                    [dockView setNeedsLayout];
                    [dockView layoutIfNeeded];
                }
            } @catch (NSException *e) {}
        } completion:nil];
    }
}

// MARK: - SBDockView Hooks (iPhone iOS 15 - 18 Support)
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
        
        if (self.superview && ![self.superview isKindOfClass:objc_getClass("SBRootFolderView")]) {
            UIView *straySearch = [self.superview viewWithTag:kDuoDockSearchButtonTag];
            if (straySearch) [straySearch removeFromSuperview];
            UIView *strayCarousel = [self.superview viewWithTag:kDuoDockCarouselTag];
            if (strayCarousel) [strayCarousel removeFromSuperview];
        }
        
        UIView *rfv = resolveRootFolderView(self.superview);
        if (rfv) {
            updateDuoDockSearchButton(rfv, dockFrame);
            updateSoloCarousel(rfv, dockFrame);
        }
    } @catch (NSException *e) {}
}

// MARK: - SBRootFolderView & SBIconController Hooks (Rotation + Overlays)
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
    
    @try {
        CGRect dockFrame = CGRectZero;
        if (isPadDevice() && gFloatingDockVC) {
            SBFloatingDockView *fdv = safeValueForKey(gFloatingDockVC, @"floatingDockView") ?: safeValueForKey(gFloatingDockVC, @"_dockView");
            if (fdv && !fdv.hidden) {
                dockFrame = fdv.frame;
            }
        }
        if (CGRectIsEmpty(dockFrame)) {
            SBDockView *dock = safeValueForKey(self, @"dockView");
            if (dock && !isPadDevice()) {
                dockFrame = dock.frame;
            } else {
                dockFrame = calculateDuoDockFrameForBounds(self.bounds);
            }
        }
        updateDuoDockSearchButton(self, dockFrame);
        updateSoloCarousel(self, dockFrame);
    } @catch (NSException *e) {}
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
                UIView *rfv = resolveRootFolderView(nil);
                CGRect bounds = getActiveContainerBounds(rfv);
                CGRect dockFrame = calculateDuoDockFrameForBounds(bounds);
                if (rfv) {
                    updateDuoDockSearchButton(rfv, dockFrame);
                    updateSoloCarousel(rfv, dockFrame);
                }
                if ([self respondsToSelector:@selector(relayout)]) {
                    [self performSelector:@selector(relayout)];
                }
            } @catch (NSException *e) {}
        } completion:nil];
    }
}

// MARK: - SBIconListView Hooks (Dock Icon Capacity + Anti-Overlap Portrait/Landscape Grid)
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
        BOOL isRootGrid = !isDockIconList(self) && ([loc isEqualToString:@"SBIconLocationRoot"] || [loc hasPrefix:@"SBIconLocationRoot"]);
        if (isRootGrid) {
            BOOL isLandscape = (orientation == UIInterfaceOrientationLandscapeLeft || orientation == UIInterfaceOrientationLandscapeRight);
            BOOL pad = isPadDevice();
            
            if (kHomeCompressGrid) {
                CGFloat configuredInset = isLandscape ? kHomeSideInsetLandscape : kHomeSideInsetPortrait;
                CGFloat dockOccupied = (configuredInset > 0) ? configuredInset : (kDockWidth + kEdgeMargin + 12.0);
                if (kDockSide == 0) {
                    insets.left += dockOccupied;
                } else {
                    insets.right += dockOccupied;
                }
            }
            
            if (kCarouselEnabled && (!isLandscape || kCarouselShowInLandscape)) {
                CGFloat carH = isLandscape ? kCarouselHeightLandscape : kCarouselHeightPortrait;
                CGFloat topPad = (pad ? 28.0 : 48.0) + carH + 12.0;
                if (insets.top < topPad) {
                    insets.top = topPad;
                }
            }
            
            if (kExpandBottomRows) {
                insets.bottom = pad ? (isLandscape ? 32.0 : 38.0) : 12.0;
            }
        }
    } @catch (NSException *e) {}
    
    return insets;
}

static void (*orig_SBIconView_setLabelHidden)(id, SEL, BOOL);
static void custom_SBIconView_setLabelHidden(SBIconView *self, SEL _cmd, BOOL hidden) {
    BOOL targetHidden = hidden;
    if (kEnabled) {
        BOOL inDock = NO;
        if (self.superview && [self.superview isKindOfClass:objc_getClass("SBIconListView")]) {
            inDock = isDockIconList((SBIconListView *)self.superview);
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

// MARK: - Preferences.app Hooks & Action Handlers (iPad Popover Safe!)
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
        
        // iPadOS Floating Dock Engine (iPadOS 15 - 18.6.2, iPad Gen 9)
        Class floatDockClass = objc_getClass("SBFloatingDockView");
        if (floatDockClass) {
            SafeSwizzle(floatDockClass, @selector(layoutSubviews), (IMP)custom_SBFloatingDockView_layoutSubviews, (IMP *)&orig_SBFloatingDockView_layoutSubviews);
            SafeSwizzle(floatDockClass, @selector(hitTest:withEvent:), (IMP)custom_SBFloatingDockView_hitTest, (IMP *)&orig_SBFloatingDockView_hitTest);
        }
        
        Class floatDockVCClass = objc_getClass("SBFloatingDockViewController");
        if (floatDockVCClass) {
            SafeSwizzle(floatDockVCClass, @selector(viewDidLayoutSubviews), (IMP)custom_SBFloatingDockVC_viewDidLayoutSubviews, (IMP *)&orig_SBFloatingDockVC_viewDidLayoutSubviews);
            SafeSwizzle(floatDockVCClass, @selector(viewWillTransitionToSize:withTransitionCoordinator:), (IMP)custom_SBFloatingDockVC_viewWillTransition, (IMP *)&orig_SBFloatingDockVC_viewWillTransition);
            SafeSwizzle(floatDockVCClass, NSSelectorFromString(@"_layoutFloatingDockView"), (IMP)custom_SBFloatingDockVC_layoutFloatingDockView, (IMP *)&orig_SBFloatingDockVC_layoutFloatingDockView);
        }
        
        // Classic iPhone Dock Engine
        Class dockViewClass = objc_getClass("SBDockView");
        if (dockViewClass) {
            SafeSwizzle(dockViewClass, @selector(layoutSubviews), (IMP)custom_SBDockView_layoutSubviews, (IMP *)&orig_SBDockView_layoutSubviews);
        }
        
        // Root Folder & Rotation Coordinator
        Class rootFolderClass = objc_getClass("SBRootFolderView");
        if (rootFolderClass) {
            SafeSwizzle(rootFolderClass, @selector(_frameForDockView), (IMP)custom_SBRootFolderView_frameForDockView, (IMP *)&orig_SBRootFolderView_frameForDockView);
            SafeSwizzle(rootFolderClass, @selector(layoutSubviews), (IMP)custom_SBRootFolderView_layoutSubviews, (IMP *)&orig_SBRootFolderView_layoutSubviews);
        }
        
        Class iconCtrlClass = objc_getClass("SBIconController");
        if (iconCtrlClass) {
            SafeSwizzle(iconCtrlClass, @selector(viewWillTransitionToSize:withTransitionCoordinator:), (IMP)custom_SBIconController_viewWillTransition, (IMP *)&orig_SBIconController_viewWillTransition);
        }
        
        // Icon List Grid & Labels
        Class iconListViewClass = objc_getClass("SBIconListView");
        if (iconListViewClass) {
            SafeSwizzle(iconListViewClass, @selector(maximumIconCount), (IMP)custom_SBIconListView_maximumIconCount, (IMP *)&orig_SBIconListView_maximumIconCount);
            SafeSwizzle(iconListViewClass, @selector(layoutInsetsForOrientation:), (IMP)custom_SBIconListView_layoutInsetsForOrientation, (IMP *)&orig_SBIconListView_layoutInsetsForOrientation);
        }
        
        Class iconViewClass = objc_getClass("SBIconView");
        if (iconViewClass) {
            SafeSwizzle(iconViewClass, @selector(setLabelHidden:), (IMP)custom_SBIconView_setLabelHidden, (IMP *)&orig_SBIconView_setLabelHidden);
        }
    }
}
