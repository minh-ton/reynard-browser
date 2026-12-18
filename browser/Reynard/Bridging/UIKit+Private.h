//
//  UIKit+Private.h
//  Reynard
//
//  Created by Minh Ton on 10/3/26.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    UIRectEdge attachment;
    UIRectEdge alignment;
    CGFloat attachmentOffset;
    CGFloat alignmentOffset;
    NSInteger gravity;
} ContextMenuAnchor;

@interface _UIContextMenuStyle : NSObject
+ (instancetype)defaultStyle;
@property(nonatomic) ContextMenuAnchor _preferredAnchor;
@end

@interface UIMenuElement (ReaderSettings)
@property(nonatomic, copy, nullable) NSAttributedString *attributedTitle;
@end

API_AVAILABLE(ios(15.0))
@interface UISheetPresentationControllerDetent (ReaderSettings)
+ (instancetype)_detentWithIdentifier:(NSString *)identifier
                             constant:(double)constant;
@end

@interface UIPanGestureRecognizer (TabOverview)
- (void)_setCanPanHorizontally:(BOOL)canPanHorizontally;
- (void)_setCanPanVertically:(BOOL)canPanVertically;
- (void)_setHysteresis:(CGFloat)hysteresis;
@end

@protocol _UIScrollToTopView <NSObject>
- (BOOL)isScrollEnabled;
- (void)_scrollToTopFromTouchAtScreenLocation:(CGPoint)location resultHandler:(nullable void (^)(BOOL success))resultHandler;
@end

@interface UIWindow (TabOverview)
- (void)_registerScrollToTopView:(UIView<_UIScrollToTopView> *)view;
- (void)_unregisterScrollToTopView:(UIView<_UIScrollToTopView> *)view;
@end

@interface UIView (TabOverview)
+ (void)_animateUsingSpringWithDuration:(NSTimeInterval)duration
                                  delay:(NSTimeInterval)delay
                                options:(UIViewAnimationOptions)options
                                   mass:(CGFloat)mass
                              stiffness:(CGFloat)stiffness
                                damping:(CGFloat)damping
                        initialVelocity:(CGFloat)initialVelocity
                             animations:(void (^)(void))animations
                             completion:(nullable void (^)(BOOL finished))completion;
@end

@interface UIDragInteraction (TabBar)
- (void)_immediatelyBeginDragWithTouch:(UITouch *)touch completion:(nullable void (^)(void))completion;
@end

@interface UIScrollView (TabBar)
- (void)setTracksImmediatelyWhileDecelerating:(BOOL)tracksImmediatelyWhileDecelerating;
- (void)_setAutoScrollTouchInsets:(UIEdgeInsets)insets;
@end

@interface CALayer (TabBar)
@property(nonatomic) BOOL hitTestsAsOpaque;
@end

@interface UISpringLoadedInteraction (TabBar)
+ (id<UISpringLoadedInteractionBehavior>)_defaultInteractionBehavior;
+ (id<UISpringLoadedInteractionEffect>)_blinkEffect;
@end

@interface UIViewController (TabBar)
- (NSArray<NSValue *> *)_multitaskingDragExclusionRects;
- (nullable UIViewController *)_childViewControllerForMultitaskingDragExclusionRects;
- (void)_setNeedsUpdateOfMultitaskingDragExclusionRects;
@end

@interface UIView (AddressBarGestures)
+ (void)_animateUsingDefaultDampedSpringWithDelay:(NSTimeInterval)delay
                            initialSpringVelocity:(CGFloat)velocity
                                          options:(UIViewAnimationOptions)options
                                       animations:(void (^)(void))animations
                                       completion:(nullable void (^)(BOOL finished))completion;
+ (void)_modifyAnimationsWithPreferredFrameRateRange:(CAFrameRateRange)range
                                        updateReason:(uint32_t)updateReason
                                          animations:(void (^)(void))animations API_AVAILABLE(ios(15.0));
@end

typedef struct {
    uint32_t flags;
    int32_t minimumFrameRate;
    int32_t maximumFrameRate;
    int32_t preferredFrameRate;
} _UIUpdateRequest;

extern void _UIUpdateRequestActivate(_UIUpdateRequest *request, uint32_t reason);
extern void _UIUpdateRequestDeactivate(_UIUpdateRequest *request, uint32_t reason);

@interface _UIViewControllerTransitionContext
    : NSObject <UIViewControllerContextTransitioning>
- (id<UIViewControllerTransitionCoordinator>)_transitionCoordinator;
- (void)_setTransitionIsInFlight:(BOOL)flag;
@property(nonatomic, assign, nullable, setter=_setAnimator:)
    id<UIViewControllerAnimatedTransitioning>
        _animator;
@property(nonatomic, assign, setter=_setContainerView:) UIView *containerView;
@property(nonatomic, assign, nullable, setter=_setInteractor:)
    id<UIViewControllerInteractiveTransitioning>
        _interactor;
@property(nonatomic, copy, nullable, setter=_setCompletionHandler:)
    void (^_completionHandler)
        (_UIViewControllerTransitionContext * _Nullable context, BOOL transitionCompleted);
@end

@interface _UIViewControllerOneToOneTransitionContext
    : _UIViewControllerTransitionContext
@property(nonatomic, assign, setter=_setFromEndFrame:) CGRect fromEndFrame;
@property(nonatomic, assign, setter=_setFromStartFrame:) CGRect fromStartFrame;
@property(nonatomic, assign, setter=_setToEndFrame:) CGRect toEndFrame;
@property(nonatomic, assign, setter=_setToStartFrame:) CGRect toStartFrame;
@property(nonatomic, retain, setter=_setFromViewController:)
    UIViewController *fromViewController;
@property(nonatomic, retain, setter=_setToViewController:)
    UIViewController *toViewController;
@end

@interface _UINavigationParallaxTransition
    : NSObject <UIViewControllerAnimatedTransitioning>
- (instancetype)initWithCurrentOperation:
    (UINavigationControllerOperation)operation;
@end

@protocol _UINavigationInteractiveTransitionBaseDelegate;

@interface _UINavigationInteractiveTransitionBase
    : UIPercentDrivenInteractiveTransition <UIGestureRecognizerDelegate>
- (instancetype)
    initWithGestureRecognizerView:(UIView *)gestureRecognizerView
                         animator:
                             (nullable id<UIViewControllerAnimatedTransitioning>)animator
                         delegate:
                             (id<_UINavigationInteractiveTransitionBaseDelegate>)
                                 delegate;
@property(nonatomic, weak, nullable) UIPanGestureRecognizer *gestureRecognizer;
@property(nonatomic, assign) BOOL shouldReverseTranslation;
@property(nonatomic, retain)
    _UINavigationParallaxTransition *animationController;
@property(nonatomic, readonly, nullable)
    UIPanGestureRecognizer *contentSwipeGestureRecognizer API_AVAILABLE(
        ios(26.0));
- (void)handleNavigationTransition:(UIPanGestureRecognizer *)gestureRecognizer;
@end

@protocol _UINavigationInteractiveTransitionBaseDelegate <NSObject>
- (void)startInteractiveTransition:
    (_UINavigationInteractiveTransitionBase *)interactiveTransition;
- (BOOL)shouldBeginInteractiveTransition:
    (_UINavigationInteractiveTransitionBase *)interactiveTransition;
- (BOOL)interactiveTransition:
            (_UINavigationInteractiveTransitionBase *)interactiveTransition
                                     gestureRecognizer:(UIGestureRecognizer *)
                                                           gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:
        (UIGestureRecognizer *)otherGestureRecognizer;
- (BOOL)interactiveTransition:
            (_UINavigationInteractiveTransitionBase *)interactiveTransition
            gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
           shouldReceiveTouch:(UITouch *)touch;
- (UIPanGestureRecognizer *)
    gestureRecognizerForInteractiveTransition:
        (_UINavigationInteractiveTransitionBase *)interactiveTransition
                                   WithTarget:(id)target
                                       action:(SEL)action;
@end

@interface _UIParallaxTransitionPanGestureRecognizer
    : UIScreenEdgePanGestureRecognizer
@end

@interface _UIPortalView : UIView
- (instancetype)initWithSourceView:(UIView *)sourceView;
@property(nonatomic) BOOL hidesSourceView;
@end

@interface UIApplication (Homepage)
- (void)_performBlockAfterCATransactionCommits:(void (^)(void))block;
@end

@interface _UIVisualEffectViewBackdropCaptureGroup : NSObject
@property(copy, nonatomic, nullable) NSString *groupName;
@end

@interface _UIVisualEffectBackdropView : UIView
@property(nonatomic) NSInteger renderMode;
@property(readonly, nonatomic) _UIVisualEffectViewBackdropCaptureGroup *captureGroup;
@end

@interface UIViewController (Homepage)
- (void)viewDidMoveToWindow:(nullable UIWindow *)window shouldAppearOrDisappear:(BOOL)shouldAppearOrDisappear;
@end

@interface UIVisualEffectView (Homepage)
- (nullable UIView *)_captureView;
- (void)_setCaptureView:(nullable UIView *)captureView;
- (void)_setGroupName:(nullable NSString *)groupName;
@end

NS_ASSUME_NONNULL_END
