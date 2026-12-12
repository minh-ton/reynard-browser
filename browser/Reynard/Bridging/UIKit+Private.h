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
