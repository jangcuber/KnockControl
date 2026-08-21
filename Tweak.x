#import <AudioToolbox/AudioToolbox.h>
#import <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

#define KU_LOG(fmt, ...) NSLog(@"[KnockControl] " fmt, ##__VA_ARGS__)
#define PREFS_DOMAIN CFSTR("com.jangcuber.knockcontrol")
#define PREFS_CHANGED CFSTR("com.jangcuber.knockcontrol/prefsChanged")
#define PREFS_PATH @"/var/mobile/Library/Preferences/com.jangcuber.knockcontrol.plist"

// ============================================================================
// Interfaces
// ============================================================================

@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly) BOOL isUILocked;
- (BOOL)unlockUIFromSource:(int)source withOptions:(NSDictionary *)options;
@end

@interface SBTapToWakeController : NSObject
- (BOOL)shouldTapToWake;
- (void)tapToWakeDidRecognize:(id)gestureRecognizer;
- (void)tapToWake:(id)arg1;
@end

@interface SBCoverSheetSlidingViewController : UIViewController
- (void)_handlePan:(UIPanGestureRecognizer *)gr;
- (void)_handlePanGestureRecognizer:(UIPanGestureRecognizer *)gr;
@end

@interface CSCoverSheetViewController : UIViewController
@property (nonatomic, readonly) BOOL authenticated;
- (void)setAuthenticated:(BOOL)authenticated;
@end

@interface SBLockScreenBiometricAuthenticationCoordinator : NSObject
@end

@interface SBCoverSheetPresentationManager : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly, getter=isPresented) BOOL presented;
- (void)setCoverSheetPresented:(BOOL)presented animated:(BOOL)animated withCompletion:(void (^)(void))completion;
@end

@interface SpringBoard : UIApplication
@end

@interface SBFolderView : UIView
@end

@interface SBRootFolderView : UIView
@end

@interface _WGWidgetListScrollView : UIScrollView
@end

@interface CSMainPageView : UIView
@end

@interface _UIStatusBar : UIView
@end

@interface SBHomeScreenButton : UIView
@end


// ============================================================================
// Preferences
// ============================================================================

typedef NS_ENUM(NSInteger, DTLSurface) {
    DTLSurfaceHome = 1,
    DTLSurfaceLockScreen,
    DTLSurfaceStatusBar,
    DTLSurfaceDoneButton,
};

// KnockOn Preferences
static BOOL prefKnockOn = YES;
static BOOL prefSwipeToUnlock = YES;

// KnockOff Preferences
typedef struct {
    BOOL homeEnabled;
    BOOL lockEnabled;
    BOOL statusEnabled;
    BOOL doneEnabled;
    BOOL threeEnabled;
    BOOL hapticEnabled;
} DTLPreferences;

static DTLPreferences DTLCurrentPreferences;
static NSHashTable<UITapGestureRecognizer *> *DTLTrackedRecognizers;

static BOOL DTLBooleanValue(CFStringRef key, NSDictionary<NSString *, id> *filePreferences, BOOL defaultVal) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(key, PREFS_DOMAIN);
    if (value != NULL) {
        id object = (__bridge id)value;
        BOOL enabled = [object respondsToSelector:@selector(boolValue)] ? [object boolValue] : defaultVal;
        CFRelease(value);
        return enabled;
    }
    id fallback = filePreferences[(__bridge NSString *)key];
    if (fallback != nil && [fallback respondsToSelector:@selector(boolValue)]) {
        return [fallback boolValue];
    }
    return defaultVal;
}

static void DTLLoadPreferences(void) {
    NSDictionary<NSString *, id> *filePreferences = [NSDictionary dictionaryWithContentsOfFile:PREFS_PATH];
    CFPreferencesAppSynchronize(PREFS_DOMAIN);

    // KnockOn
    prefKnockOn = DTLBooleanValue(CFSTR("knockOn"), filePreferences, YES);
    prefSwipeToUnlock = DTLBooleanValue(CFSTR("swipeToUnlock"), filePreferences, YES);

    // KnockOff
    DTLPreferences preferences = {
        .homeEnabled = DTLBooleanValue(CFSTR("homeEnabled"), filePreferences, YES),
        .lockEnabled = DTLBooleanValue(CFSTR("lockEnabled"), filePreferences, YES),
        .statusEnabled = DTLBooleanValue(CFSTR("statusEnabled"), filePreferences, YES),
        .doneEnabled = DTLBooleanValue(CFSTR("doneEnabled"), filePreferences, NO),
        .threeEnabled = DTLBooleanValue(CFSTR("threeEnabled"), filePreferences, NO),
        .hapticEnabled = DTLBooleanValue(CFSTR("hapticEnabled"), filePreferences, NO),
    };
    DTLCurrentPreferences = preferences;
    
    KU_LOG(@"Prefs loaded: knockOn=%d, swipeUnlock=%d", prefKnockOn, prefSwipeToUnlock);
}


// ============================================================================
// KnockOn Logic (Double-Tap to Wake & Instant Unlock)
// ============================================================================

static NSTimeInterval _lastTapTime = 0;
static CGPoint _lastTapLocation = {-9999, -9999};
static const NSTimeInterval kDoubleTapWindow = 0.4;
static const CGFloat kDoubleTapMaxDistance = 70.0;

static CGFloat tapDistance(CGPoint a, CGPoint b) {
    CGFloat dx = a.x - b.x;
    CGFloat dy = a.y - b.y;
    return sqrt(dx * dx + dy * dy);
}

static CGPoint getTapLocation(id gestureRecognizer) {
    if ([gestureRecognizer respondsToSelector:@selector(locationInView:)]) {
        return [(UIGestureRecognizer *)gestureRecognizer locationInView:nil];
    }
    return CGPointMake(-9999, -9999);
}

static BOOL _unlockInProgress = NO;

static void performInstantUnlock(void) {
    if (_unlockInProgress) return;

    Class cls = objc_getClass("SBLockScreenManager");
    if (!cls) return;
    SBLockScreenManager *mgr = [cls sharedInstance];
    if (!mgr || ![mgr isUILocked]) return;

    _unlockInProgress = YES;
    KU_LOG(@">>> performInstantUnlock");

    [mgr unlockUIFromSource:17 withOptions:nil];

    Class pmCls = objc_getClass("SBCoverSheetPresentationManager");
    if (pmCls && [pmCls respondsToSelector:@selector(sharedInstance)]) {
        SBCoverSheetPresentationManager *pm = [pmCls sharedInstance];
        if ([pm isPresented]) {
            [pm setCoverSheetPresented:NO animated:YES withCompletion:nil];
        }
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        _unlockInProgress = NO;
    });
}


%group KnockOn
%hook SBTapToWakeController
- (BOOL)shouldTapToWake {
    if (!prefKnockOn) return %orig;
    return YES;
}
- (void)tapToWakeDidRecognize:(id)gestureRecognizer {
    if (!prefKnockOn) {
        %orig;
        return;
    }
    NSTimeInterval now = CACurrentMediaTime();
    NSTimeInterval elapsed = now - _lastTapTime;
    CGPoint location = getTapLocation(gestureRecognizer);
    if (elapsed > 0.05 && elapsed < kDoubleTapWindow) {
        CGFloat dist = tapDistance(location, _lastTapLocation);
        if (dist < kDoubleTapMaxDistance) {
            _lastTapTime = 0;
            _lastTapLocation = CGPointMake(-9999, -9999);
            %orig;
        } else {
            _lastTapTime = now;
            _lastTapLocation = location;
        }
    } else {
        _lastTapTime = now;
        _lastTapLocation = location;
    }
}
- (void)tapToWake:(id)arg1 {
    if (!prefKnockOn) {
        %orig;
        return;
    }
    NSTimeInterval now = CACurrentMediaTime();
    NSTimeInterval elapsed = now - _lastTapTime;
    CGPoint location = getTapLocation(arg1);
    if (elapsed > 0.05 && elapsed < kDoubleTapWindow) {
        CGFloat dist = tapDistance(location, _lastTapLocation);
        if (dist < kDoubleTapMaxDistance) {
            _lastTapTime = 0;
            _lastTapLocation = CGPointMake(-9999, -9999);
            %orig;
        } else {
            _lastTapTime = now;
            _lastTapLocation = location;
        }
    } else {
        _lastTapTime = now;
        _lastTapLocation = location;
    }
}
%end
%end // group KnockOn

%group KnockOn_Delegate
%hook SBLockScreenManager
- (void)tapToWakeControllerDidRecognizeWakeGesture:(id)controller {
    %orig;
}
%end
%end // group KnockOn_Delegate


%group SwipeToUnlock
%hook CSCoverSheetViewController
- (BOOL)authenticated {
    if (prefSwipeToUnlock) return YES;
    return %orig;
}
%end
%hook SBCoverSheetSlidingViewController
- (void)_handlePan:(UIPanGestureRecognizer *)gr {
    if (prefSwipeToUnlock) {
        Class cls = objc_getClass("SBLockScreenManager");
        SBLockScreenManager *mgr = cls ? [cls sharedInstance] : nil;
        if (mgr && [mgr isUILocked] && gr.state == UIGestureRecognizerStateEnded) {
            CGPoint vel = [gr velocityInView:gr.view];
            CGPoint trans = [gr translationInView:gr.view];
            if (vel.y < -100 || trans.y < -30) {
                performInstantUnlock();
            }
        }
    }
    %orig;
}
- (void)_handlePanGestureRecognizer:(UIPanGestureRecognizer *)gr {
    if (prefSwipeToUnlock) {
        Class cls = objc_getClass("SBLockScreenManager");
        SBLockScreenManager *mgr = cls ? [cls sharedInstance] : nil;
        if (mgr && [mgr isUILocked] && gr.state == UIGestureRecognizerStateEnded) {
            CGPoint vel = [gr velocityInView:gr.view];
            CGPoint trans = [gr translationInView:gr.view];
            if (vel.y < -100 || trans.y < -30) {
                performInstantUnlock();
            }
        }
    }
    %orig;
}
%end
%end // group SwipeToUnlock

%group FaceIDAutoUnlock
%hook SBLockScreenBiometricAuthenticationCoordinator
- (void)biometricResource:(id)resource observeEvent:(unsigned long long)event {
    %orig;
    if (prefSwipeToUnlock && (event == 1 || event == 2)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            performInstantUnlock();
        });
    }
}
- (void)_handleBiometricEvent:(unsigned long long)event {
    %orig;
    if (prefSwipeToUnlock && (event == 1 || event == 2)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            performInstantUnlock();
        });
    }
}
%end
%end // group FaceIDAutoUnlock

%group FaceIDIntent
%hook SBLockScreenManager
- (BOOL)biometricAuthenticationCoordinator:(id)coordinator requestsUnlockWithIntent:(int)intent {
    if (prefSwipeToUnlock) {
        dispatch_async(dispatch_get_main_queue(), ^{
            performInstantUnlock();
        });
        return YES;
    }
    return %orig;
}
%end
%end // group FaceIDIntent


// ============================================================================
// KnockOff Logic (DoubleTapToLock)
// ============================================================================

static NSTimeInterval DTLLastLockTime = 0.0;
static BOOL DTLDispatchingStatusEvent = NO;
static BOOL DTLObservedLockDuringStatusEvent = NO;

static const void *DTLRecognizerSurfaceKey = &DTLRecognizerSurfaceKey;
static const void *DTLDoubleRecognizerKey = &DTLDoubleRecognizerKey;
static const void *DTLTripleRecognizerKey = &DTLTripleRecognizerKey;

static void DTLRefreshRecognizerStates(void);

static BOOL DTLDoubleTapEnabledForSurface(DTLSurface surface) {
    switch (surface) {
        case DTLSurfaceHome: return DTLCurrentPreferences.homeEnabled || DTLCurrentPreferences.hapticEnabled;
        case DTLSurfaceLockScreen: return DTLCurrentPreferences.lockEnabled || DTLCurrentPreferences.hapticEnabled;
        case DTLSurfaceStatusBar: return DTLCurrentPreferences.statusEnabled || DTLCurrentPreferences.hapticEnabled;
        case DTLSurfaceDoneButton: return DTLCurrentPreferences.doneEnabled;
    }
    return NO;
}

static BOOL DTLTripleTapEnabledForSurface(DTLSurface surface) {
    return surface != DTLSurfaceDoneButton && DTLCurrentPreferences.threeEnabled;
}

static void DTLRefreshRecognizerStates(void) {
    for (UITapGestureRecognizer *recognizer in DTLTrackedRecognizers) {
        NSNumber *surfaceValue = objc_getAssociatedObject(recognizer, DTLRecognizerSurfaceKey);
        DTLSurface surface = (DTLSurface)surfaceValue.integerValue;
        if (recognizer.numberOfTapsRequired == 3) {
            recognizer.enabled = DTLTripleTapEnabledForSurface(surface);
        } else {
            recognizer.enabled = DTLDoubleTapEnabledForSurface(surface);
        }
    }
}

static void DTLPerformLock(BOOL playHaptic) {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now - DTLLastLockTime < 0.45) return;

    UIApplication *application = UIApplication.sharedApplication;
    SEL selector = NSSelectorFromString(@"_simulateLockButtonPress");
    if (![application respondsToSelector:selector]) return;

    DTLLastLockTime = now;
    ((void (*)(id, SEL))objc_msgSend)(application, selector);

    if (playHaptic) {
        AudioServicesPlaySystemSound(1519);
    }
}

@interface DTLGestureTarget : NSObject
+ (instancetype)sharedTarget;
- (void)handleTap:(UITapGestureRecognizer *)recognizer;
@end

@implementation DTLGestureTarget
+ (instancetype)sharedTarget {
    static DTLGestureTarget *target;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        target = [DTLGestureTarget new];
    });
    return target;
}
- (void)handleTap:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateRecognized) return;

    NSNumber *surfaceValue = objc_getAssociatedObject(recognizer, DTLRecognizerSurfaceKey);
    DTLSurface surface = (DTLSurface)surfaceValue.integerValue;

    if (recognizer.numberOfTapsRequired == 3) {
        if (DTLTripleTapEnabledForSurface(surface)) {
            DTLPerformLock(NO);
        }
        return;
    }

    if (DTLDoubleTapEnabledForSurface(surface)) {
        BOOL playHaptic = surface != DTLSurfaceDoneButton && DTLCurrentPreferences.hapticEnabled;
        DTLPerformLock(playHaptic);
    }
}
@end

static UITapGestureRecognizer *DTLCreateRecognizer(UIView *view, DTLSurface surface, NSUInteger tapCount) {
    UITapGestureRecognizer *recognizer = [[UITapGestureRecognizer alloc] initWithTarget:[DTLGestureTarget sharedTarget] action:@selector(handleTap:)];
    recognizer.numberOfTapsRequired = tapCount;
    objc_setAssociatedObject(recognizer, DTLRecognizerSurfaceKey, @(surface), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    recognizer.enabled = tapCount == 3 ? DTLTripleTapEnabledForSurface(surface) : DTLDoubleTapEnabledForSurface(surface);
    [DTLTrackedRecognizers addObject:recognizer];
    [view addGestureRecognizer:recognizer];
    return recognizer;
}

static void DTLAttachRecognizers(UIView *view, DTLSurface surface, BOOL skipDoubleTap) {
    if (view == nil) return;
    if (!skipDoubleTap && objc_getAssociatedObject(view, DTLDoubleRecognizerKey) == nil) {
        UITapGestureRecognizer *recognizer = DTLCreateRecognizer(view, surface, 2);
        objc_setAssociatedObject(view, DTLDoubleRecognizerKey, recognizer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (surface != DTLSurfaceDoneButton && objc_getAssociatedObject(view, DTLTripleRecognizerKey) == nil) {
        UITapGestureRecognizer *recognizer = DTLCreateRecognizer(view, surface, 3);
        objc_setAssociatedObject(view, DTLTripleRecognizerKey, recognizer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static BOOL DTLSnowBoardInstalled(void) {
    static BOOL installed;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *dynamicLibraries = @"/Library/MobileSubstrate/DynamicLibraries";
        NSFileManager *manager = NSFileManager.defaultManager;
        installed = [manager fileExistsAtPath:[dynamicLibraries stringByAppendingPathComponent:@"Snowboard.dylib"]] ||
                    [manager fileExistsAtPath:[dynamicLibraries stringByAppendingPathComponent:@"SnowBoard.dylib"]];
    });
    return installed;
}

static BOOL DTLPointIsInStatusBar(UITouch *touch) {
    UIWindow *window = touch.window ?: touch.view.window;
    if (window == nil) return NO;
    UIWindowScene *scene = window.windowScene;
    id<UICoordinateSpace> coordinateSpace = scene.coordinateSpace ?: window.screen.coordinateSpace;
    if (coordinateSpace == nil) return NO;
    
    CGPoint pointInWindow = [touch locationInView:window];
    CGPoint point = [window convertPoint:pointInWindow toCoordinateSpace:coordinateSpace];

    UIStatusBarManager *manager = scene.statusBarManager;
    if (manager != nil) {
        if (manager.statusBarHidden) return NO;
        if (!CGRectIsEmpty(manager.statusBarFrame)) {
            CGRect frame = CGRectIntersection(coordinateSpace.bounds, manager.statusBarFrame);
            return !CGRectIsEmpty(frame) && CGRectContainsPoint(CGRectInset(frame, -1.0, -1.0), point);
        }
    }
    for (UIView *view = touch.view; view != nil; view = view.superview) {
        NSString *className = NSStringFromClass(view.class);
        if ([className containsString:@"StatusBar"] || [className isEqualToString:@"_UIStatusBar"]) {
            return YES;
        }
    }
    NSString *windowClassName = NSStringFromClass(window.class);
    return [windowClassName containsString:@"StatusBarWindow"];
}

static BOOL DTLShouldHandleStatusEvent(UIEvent *event, BOOL *playHaptic) {
    if (event.type != UIEventTypeTouches) return NO;
    NSSet<UITouch *> *touches = event.allTouches;
    if (touches.count != 1) return NO;

    UITouch *touch = touches.anyObject;
    if (touch.type != UITouchTypeDirect || touch.phase != UITouchPhaseEnded || !DTLPointIsInStatusBar(touch)) return NO;

    if (touch.tapCount == 2 && DTLDoubleTapEnabledForSurface(DTLSurfaceStatusBar)) {
        if (playHaptic != NULL) *playHaptic = DTLCurrentPreferences.hapticEnabled;
        return YES;
    }
    if (touch.tapCount == 3 && DTLTripleTapEnabledForSurface(DTLSurfaceStatusBar)) {
        if (playHaptic != NULL) *playHaptic = NO;
        return YES;
    }
    return NO;
}


%group KnockOff
%hook SBFolderView
- (id)initWithConfiguration:(id)configuration {
    id result = %orig;
    DTLAttachRecognizers((UIView *)result, DTLSurfaceHome, DTLSnowBoardInstalled());
    return result;
}
%end
%hook SBRootFolderView
- (id)initWithConfiguration:(id)configuration {
    id result = %orig;
    DTLAttachRecognizers((UIView *)result, DTLSurfaceHome, NO);
    return result;
}
%end
%hook _WGWidgetListScrollView
- (void)setFrame:(CGRect)frame {
    %orig;
    DTLAttachRecognizers(self, DTLSurfaceHome, NO);
}
%end
%hook CSMainPageView
- (void)setFrame:(CGRect)frame {
    %orig;
    DTLAttachRecognizers(self, DTLSurfaceLockScreen, NO);
}
%end
%hook _UIStatusBar
- (void)didMoveToWindow {
    %orig;
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 17) {
        DTLAttachRecognizers(self, DTLSurfaceStatusBar, NO);
    }
}
%end
%hook SBHomeScreenButton
- (void)setFrame:(CGRect)frame {
    %orig;
    DTLAttachRecognizers(self, DTLSurfaceDoneButton, NO);
}
%end
%hook SpringBoard
- (void)sendEvent:(UIEvent *)event {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 17) {
        %orig;
        return;
    }
    BOOL playHaptic = NO;
    BOOL shouldLock = DTLShouldHandleStatusEvent(event, &playHaptic);
    if (!shouldLock) {
        %orig;
        return;
    }
    DTLDispatchingStatusEvent = YES;
    DTLObservedLockDuringStatusEvent = NO;
    %orig;
    BOOL alreadyHandled = DTLObservedLockDuringStatusEvent;
    DTLDispatchingStatusEvent = NO;
    if (!alreadyHandled) {
        DTLPerformLock(playHaptic);
    }
}
- (void)_simulateLockButtonPress {
    if (DTLDispatchingStatusEvent) {
        DTLObservedLockDuringStatusEvent = YES;
    }
    %orig;
}
%end
%end // group KnockOff


// ============================================================================
// Constructor
// ============================================================================

static void DTLPreferencesDidChange(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        DTLLoadPreferences();
        DTLRefreshRecognizerStates();
    });
}

%ctor {
    @autoreleasepool {
        DTLTrackedRecognizers = [NSHashTable weakObjectsHashTable];
        DTLLoadPreferences();

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            DTLPreferencesDidChange,
            PREFS_CHANGED,
            NULL,
            CFNotificationSuspensionBehaviorCoalesce
        );

        // Init KnockOn Features
        if (objc_getClass("SBTapToWakeController")) %init(KnockOn);
        if (class_getInstanceMethod(objc_getClass("SBLockScreenManager"), @selector(tapToWakeControllerDidRecognizeWakeGesture:))) %init(KnockOn_Delegate);
        
        // Init Swipe to Unlock
        if (objc_getClass("CSCoverSheetViewController") || objc_getClass("SBCoverSheetSlidingViewController")) %init(SwipeToUnlock);
        if (objc_getClass("SBLockScreenBiometricAuthenticationCoordinator")) %init(FaceIDAutoUnlock);
        if (objc_getClass("SBLockScreenManager")) %init(FaceIDIntent);

        // Init KnockOff Features
        %init(KnockOff);
    }
}
