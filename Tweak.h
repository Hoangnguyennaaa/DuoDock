#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <spawn.h>
#import <dlfcn.h>

#define PREF_DOMAIN CFSTR("com.hoangnguyen.duodock")
#define PREF_PATH_ROOTLESS @"/var/jb/var/mobile/Library/Preferences/com.hoangnguyen.duodock.plist"
#define PREF_PATH_ROOTHIDE @"/var/jb/var/mobile/Library/Preferences/com.hoangnguyen.duodock.plist"
#define PREF_PATH_ROOTFUL  @"/var/mobile/Library/Preferences/com.hoangnguyen.duodock.plist"
#define PREF_CHANGED_NOTIFICATION "com.hoangnguyen.duodock/preferences.changed"
#define PREF_RESPRING_NOTIFICATION "com.hoangnguyen.duodock/respring"
#define PREF_RESET_NOTIFICATION "com.hoangnguyen.duodock/reset"

// Forward declarations (iOS 15 - iPadOS 18.6.2 SpringBoard & SpringBoardHome)
@class SBDockView, SBRootFolderView, SBFloatingDockView, SBFloatingDockViewController;
@class SBFloatingDockPlatterView, SBIconListView, SBIconView, SBIconController;

@interface SBIconView : UIView
@property (nonatomic, assign) BOOL labelHidden;
- (void)setLabelHidden:(BOOL)hidden;
@end

@interface SBIconListView : UIView
@property (nonatomic, copy) NSString *iconLocation;
@property (nonatomic, readonly) BOOL isDock;
- (NSArray<SBIconView *> *)displayedIconViews;
- (NSUInteger)maximumIconCount;
- (UIEdgeInsets)layoutInsetsForOrientation:(NSInteger)orientation;
- (void)layoutIconsNow;
@end

@interface SBDockIconListView : SBIconListView
@end

@interface SBDockView : UIView
@property (nonatomic, retain) UIView *backgroundView;
@property (nonatomic, readonly) SBDockIconListView *dockIconListView;
- (SBDockIconListView *)_iconListView;
- (double)dockHeight;
@end

@interface SBRootFolderView : UIView
@property (nonatomic, retain) SBDockView *dockView;
- (CGRect)_frameForDockView;
- (void)layoutSubviews;
- (NSArray<SBIconListView *> *)iconListViews;
@end

@interface SBFloatingDockPlatterView : UIView
@property (nonatomic, retain) UIView *backgroundView;
@end

@interface SBFloatingDockView : UIView
@property (nonatomic, retain) UIView *mainPlatterView;
@property (nonatomic, retain) UIView *platterView;
@property (nonatomic, retain) SBIconListView *userIconListView;
@property (nonatomic, retain) SBIconListView *recentIconListView;
@property (nonatomic, retain) UIView *dividerView;
- (void)layoutSubviews;
@end

@interface SBFloatingDockViewController : UIViewController
@property (nonatomic, readonly) SBFloatingDockView *floatingDockView;
@property (nonatomic, readonly) CGFloat presentedProgress;
@property (nonatomic, readonly, getter=isFloatingDockPresented) BOOL floatingDockPresented;
- (void)viewDidLayoutSubviews;
- (void)_layoutFloatingDockView;
@end

@interface SBIconController : UIViewController
+ (id)sharedInstance;
- (void)relayout;
- (SBRootFolderView *)_rootFolderView;
- (SBRootFolderView *)rootFolderView;
- (id)iconManager;
- (SBFloatingDockViewController *)floatingDockViewController;
- (BOOL)isShowingSpotlightOrLeadingCustomView;
- (BOOL)presentSpotlightFromSource:(unsigned long long)arg1 animated:(BOOL)arg2 completionHandler:(id)arg3;
- (BOOL)dismissSpotlightAnimated:(BOOL)arg1 completionHandler:(id)arg2;
- (void)presentSpotlightAnimated:(BOOL)animated;
@end

@interface SBMainSwitcherViewController : UIViewController
+ (id)sharedInstance;
- (BOOL)toggleSwitcherNoninteractiveWithSource:(long long)source animated:(BOOL)animated;
@end

@interface SBLockScreenManager : NSObject
+ (id)sharedInstance;
- (void)lockUIFromSource:(int)source withOptions:(id)options;
@end

@interface DuoDockSearchButton : UIControl
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *highlightBorderView;
@property (nonatomic, strong) UIImageView *iconImageView;
- (void)updateAppearanceWithDockFrame:(CGRect)dockFrame containerBounds:(CGRect)containerBounds;
@end

@interface DuoDockCarouselView : UIView <UIScrollViewDelegate>
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIPageControl *pageControl;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) UILabel *batteryLabel;
@property (nonatomic, strong) UIImageView *batteryIconView;
@property (nonatomic, strong) UIImageView *artworkImageView;
@property (nonatomic, strong) UILabel *trackTitleLabel;
@property (nonatomic, strong) UILabel *trackArtistLabel;
@property (nonatomic, strong) UIButton *playPauseButton;
@property (nonatomic, strong) NSTimer *clockTimer;
@property (nonatomic, strong) NSArray<UIView *> *pages;
- (void)updateLayoutForContainerBounds:(CGRect)bounds dockFrame:(CGRect)dockFrame;
- (void)updateAppearance;
- (void)refreshClockAndBattery;
- (void)refreshNowPlayingInfo;
@end
