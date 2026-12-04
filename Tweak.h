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
@class SBFloatingDockRootViewController, SBFloatingDockController, SBFloatingDockPlatterView;
@class SBIconListView, SBIconView, SBIconController;
@class SBIconListGridLayoutConfiguration, SBIconListGridLayout, SBHDefaultIconListLayoutProvider;

@interface SBIconView : UIView
@property (nonatomic, assign) BOOL labelHidden;
- (void)setLabelHidden:(BOOL)hidden;
@end

@interface SBIconListGridLayoutConfiguration : NSObject
@property (nonatomic, assign) UIEdgeInsets portraitLayoutInsets;
@property (nonatomic, assign) UIEdgeInsets landscapeLayoutInsets;
@end

@interface SBIconListGridLayout : NSObject
- (SBIconListGridLayoutConfiguration *)layoutConfiguration;
@end

@interface SBHDefaultIconListLayoutProvider : NSObject
- (id)layoutForIconLocation:(NSString *)location;
@end

@interface SBIconListView : UIView
@property (nonatomic, copy) NSString *iconLocation;
@property (nonatomic, readonly) BOOL isDock;
- (NSArray<SBIconView *> *)displayedIconViews;
- (NSUInteger)maximumIconCount;
- (UIEdgeInsets)layoutInsetsForOrientation:(NSInteger)orientation;
- (void)layoutIconsNow;
- (void)layoutSubviews;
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
@property (nonatomic, readonly) UIScrollView *scrollView;
@property (nonatomic, readonly) NSInteger currentPageIndex;
@property (nonatomic, readonly) NSInteger firstIconPageIndex;
@property (nonatomic, readonly) NSInteger lastIconPageIndex;
- (CGRect)_frameForDockView;
- (void)layoutSubviews;
- (void)scrollViewDidScroll:(UIScrollView *)scrollView;
@end

@interface SBFloatingDockPlatterView : UIView
@property (nonatomic, retain) UIView *backgroundView;
- (void)layoutSubviews;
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

@interface SBFloatingDockRootViewController : UIViewController
@property (nonatomic, readonly) SBFloatingDockViewController *floatingDockViewController;
@property (nonatomic, readonly) CGFloat presentedProgress;
@property (nonatomic, readonly, getter=isFloatingDockPresented) BOOL floatingDockPresented;
- (void)viewDidLayoutSubviews;
@end

@interface SBFloatingDockController : NSObject
@property (nonatomic, readonly) SBFloatingDockViewController *floatingDockViewController;
@property (nonatomic, readonly, getter=isFloatingDockPresented) BOOL floatingDockPresented;
@property (nonatomic, readonly, getter=isFloatingDockFullyPresented) BOOL floatingDockFullyPresented;
@end

@interface SBIconController : UIViewController
+ (id)sharedInstance;
- (void)relayout;
- (SBRootFolderView *)_rootFolderView;
- (SBRootFolderView *)rootFolderView;
- (id)iconManager;
- (SBFloatingDockViewController *)floatingDockViewController;
- (SBFloatingDockController *)floatingDockController;
- (BOOL)isModalAppLibraryShowing;
- (BOOL)isShowingSpotlightOrLeadingCustomView;
- (BOOL)presentSpotlightFromSource:(unsigned long long)arg1 animated:(BOOL)arg2 completionHandler:(id)arg3;
- (BOOL)dismissSpotlightAnimated:(BOOL)arg1 completionHandler:(id)arg2;
- (void)presentSpotlightAnimated:(BOOL)animated;
@end

@interface SBUIController : NSObject
+ (id)sharedInstance;
- (int)batteryCapacityAsPercentage;
- (BOOL)isOnAC;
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
@property (nonatomic, assign) NSInteger savedPage;
- (void)updateLayoutForContainerBounds:(CGRect)bounds dockFrame:(CGRect)dockFrame;
- (void)updateAppearance;
- (void)refreshClockAndBattery;
- (void)refreshNowPlayingInfo;
@end
