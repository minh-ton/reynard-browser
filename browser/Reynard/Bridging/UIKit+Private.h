//
//  UIKit+Private.h
//  Reynard
//
//  Created by Minh Ton on 10/3/26.
//

#import <UIKit/UIKit.h>

typedef struct {
    UIRectEdge attachment;
    UIRectEdge alignment;
    CGFloat attachmentOffset;
    CGFloat alignmentOffset;
    NSInteger gravity;
} ContextMenuAnchor;

@interface _UIContextMenuStyle : NSObject
+ (nonnull instancetype)defaultStyle;
@property(nonatomic) ContextMenuAnchor _preferredAnchor;
@end

@interface UIMenuElement (ReaderSettings)
@property(nonatomic, copy) NSAttributedString *attributedTitle;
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
- (void)_scrollToTopFromTouchAtScreenLocation:(CGPoint)location resultHandler:(void (^)(BOOL success))resultHandler;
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
                             completion:(void (^)(BOOL finished))completion;
@end

@interface UIView (AddressBarGestures)
+ (void)_animateUsingDefaultDampedSpringWithDelay:(NSTimeInterval)delay
                            initialSpringVelocity:(CGFloat)velocity
                                          options:(UIViewAnimationOptions)options
                                       animations:(void (^)(void))animations
                                       completion:(void (^)(BOOL finished))completion;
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
@property(nonatomic, assign, setter=_setAnimator:)
    id<UIViewControllerAnimatedTransitioning>
        _animator;
@property(nonatomic, assign, setter=_setContainerView:) UIView *containerView;
@property(nonatomic, assign, setter=_setInteractor:)
    id<UIViewControllerInteractiveTransitioning>
        _interactor;
@property(nonatomic, copy, setter=_setCompletionHandler:)
    void (^_completionHandler)
        (_UIViewControllerTransitionContext *context, BOOL transitionCompleted);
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
- (nonnull instancetype)initWithCurrentOperation:
    (UINavigationControllerOperation)operation;
@end

@protocol _UINavigationInteractiveTransitionBaseDelegate;

@interface _UINavigationInteractiveTransitionBase
    : UIPercentDrivenInteractiveTransition <UIGestureRecognizerDelegate>
- (nonnull instancetype)
    initWithGestureRecognizerView:(UIView *)gestureRecognizerView
                         animator:
                             (id<UIViewControllerAnimatedTransitioning>)animator
                         delegate:
                             (id<_UINavigationInteractiveTransitionBaseDelegate>)
                                 delegate;
@property(nonatomic, weak) UIPanGestureRecognizer *gestureRecognizer;
@property(nonatomic, assign) BOOL shouldReverseTranslation;
@property(nonatomic, retain)
    _UINavigationParallaxTransition *animationController;
@property(nonatomic, readonly)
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
- (nonnull instancetype)initWithSourceView:(UIView *)sourceView;
@property(nonatomic) BOOL hidesSourceView;
@end
