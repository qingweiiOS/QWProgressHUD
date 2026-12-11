//
/*
 *    佛              _oo0oo_         QWHUDQ
 *      主           o8888888o
 *        保         88" . "88        QWProgressHUD.m
 *          佑       (| -_- |)
 *            永     0\  =  /0        Create: 2020/12/24
 *          无     ___/`---'\___
 *         B    .' \\|     |// '.    Copyright © 2020 Mr.qing
 *       U     / \\|||  :  |||// \
 *      G     / _|||||  // |||||- \  All rights reserved.
 *            |   | \\\  -  /// |   |
 *            | \_|  ''\---/''  |_/ |
 *            \  .-\__  '-'  ___/-. /
 *          ___'. .'  /--.--\  `. .'___
 *       ."" '<  `.___\_<|>_/___.' >' "".
 *      | | :  `- \`.;`\ _ /`;.`/ - ` : | |
 *      \  \ `_.   \_ __\ /__ _/   .-` /  /
 *  =====`-.____`.___ \_____/___.-`___.-'=====
 */

#import "QWProgressHUD.h"
///获取当前前台 Scene 的 key window（兼容多 Scene / 多窗口）
static UIWindow *QWKeyWindow(void) {
    UIWindow *fallbackWindow = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState != UISceneActivationStateForegroundActive &&
            windowScene.activationState != UISceneActivationStateForegroundInactive) {
            continue;
        }
        for (UIWindow *window in windowScene.windows) {
            if (window.isKeyWindow) {
                return window;
            }
            if (!fallbackWindow && !window.isHidden) {
                fallbackWindow = window;
            }
        }
    }
    return fallbackWindow;
}
///保证 UI 操作在主线程执行
static inline void QWDispatchMain(dispatch_block_t block) {
    if ([NSThread isMainThread]) {
        block();
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}
#define QLIGHTColor [UIColor whiteColor]
#define QDARKColor  [UIColor blackColor]
///默认高度宽度
#define HUDWIDTH 80
///最大宽度
#define MAXWIDTH 200
///消息提示距安全区的边距
#define MESSAGEMARGIN 20

typedef NS_ENUM(NSInteger, QWProgressHUDShowType) {
    ///无
    QWProgressHUDNone,
    ///转圈圈
    QWProgressHUDOngoing,
    QWProgressHUDOngoingOrStatus,
    ///Success
    QWProgressHUDSuccess,
    QWProgressHUDSuccessOrStatus,
    /// Error
    QWProgressHUDError,
    QWProgressHUDErrorOrStatus,
    /// Progress
    QWProgressHUDProgress,
    QWProgressHUDProgressOrStatus,
    /// Message
    QWProgressHUDMessage,
};

@interface QWProgressHUD()
@property (strong, nonatomic)  UIView *contentView;
@property (strong, nonatomic)  UILabel *titleLab;
@property (strong, nonatomic)  UIVisualEffectView *hudView;
@property (assign, nonatomic)  UIBlurEffectStyle blurEffectStyle;
@property (nonatomic, strong)  CAShapeLayer *shapeLayer,*progressLayer;
@property (nonatomic, copy)    NSString *messageStr;
@property (nonatomic, strong)  UIColor * strokeColor;
@property (nonatomic, assign)  NSTimeInterval showTime;
@property (nonatomic, assign)  CGFloat radius;
@property (nonatomic, assign)  BOOL isDisplay;
@property (nonatomic, strong)  NSTimer *delayTimer;
@property (nonatomic, assign)  NSTimeInterval delayTime;
@property (nonatomic, assign)  QWProgressHUDShowType showType;
@property (nonatomic, assign)  QWProgressHUDShowType  lastTimeType;
///文字提示的显示位置
@property (nonatomic, assign)  QWProgressHUDMessagePosition messagePosition;
@property (nonatomic, assign)  BOOL isResetAnimation;
///每次显示自增，用于识别淡出过程中是否被重新显示
@property (nonatomic, assign)  NSUInteger showToken;
@end
@implementation QWProgressHUD

+ (QWProgressHUD *)instance
{
    static QWProgressHUD *progressView = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        progressView = [QWProgressHUD new];
        [progressView initUI];
        if (@available(iOS 13.0, *)) {
            UIUserInterfaceStyle mode = UITraitCollection.currentTraitCollection.userInterfaceStyle;
            if (mode == UIUserInterfaceStyleDark) {
                //暗黑模式
                [progressView setHudStyle:QWProgressHUDStyleDark];
            }else{
                [progressView setHudStyle:QWProgressHUDStyleLight];
            }
        } else {
            [progressView setHudStyle:QWProgressHUDStyleLight];
        }
        progressView.showTime = 3.0;
    });
    return progressView;
}
- (NSTimer *)delayTimer
{
    if(!_delayTimer){
        _delayTimer = [NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(checkHiddenTime) userInfo:nil repeats:YES];
        //加入 common modes，滚动等 Tracking 模式下也能正常计时
        [[NSRunLoop mainRunLoop] addTimer:_delayTimer forMode:NSRunLoopCommonModes];
        //暂停
        [_delayTimer setFireDate:[NSDate distantFuture]];
    }
    return _delayTimer;
}
- (void)setHudStyle:(QWProgressHUDStyle)hudStyle{
    if(hudStyle == QWProgressHUDStyleLight){
        //背景和内容相反
        self.titleLab.textColor = QDARKColor;
        self.strokeColor = QDARKColor;
        self.hudView.backgroundColor = [QLIGHTColor colorWithAlphaComponent:0.7];
        _blurEffectStyle = UIBlurEffectStyleLight;
    }else{
        self.titleLab.textColor = QLIGHTColor;
        self.strokeColor = QLIGHTColor;
        self.hudView.backgroundColor = [QDARKColor colorWithAlphaComponent:0.7];
        _blurEffectStyle = UIBlurEffectStyleDark;
    }
    //样式切换时同步已绘制图形的颜色与模糊效果
    self.hudView.effect = [UIBlurEffect effectWithStyle:_blurEffectStyle];
    if (self.showType == QWProgressHUDProgress || self.showType == QWProgressHUDProgressOrStatus) {
        //进度 HUD：底环低透明度，进度环使用主题色
        self.shapeLayer.strokeColor = [self.strokeColor colorWithAlphaComponent:0.3].CGColor;
        self.progressLayer.strokeColor = self.strokeColor.CGColor;
    } else {
        self.shapeLayer.strokeColor = self.strokeColor.CGColor;
    }
}
- (void)initUI{
    self.frame = CGRectMake(0, 0, HUDWIDTH, HUDWIDTH);
    self.layer.cornerRadius = 10.0;
    self.layer.masksToBounds = YES;
    self.backgroundColor = [UIColor clearColor];
    self.hudView = [[UIVisualEffectView alloc] initWithFrame:self.bounds];
    [self addSubview:self.hudView];
    self.titleLab = [UILabel new];
    self.titleLab.frame = CGRectMake(0, self.frame.size.height-20, self.frame.size.width, 20);
    self.titleLab.font = [UIFont systemFontOfSize:15];
    self.titleLab.numberOfLines = 0;
    self.titleLab.textAlignment = NSTextAlignmentCenter;
    [self addSubview:self.titleLab];
    self.contentView = [UIView new];
    [self addSubview:self.contentView];
    self.contentView.frame = CGRectMake(0, 0, self.frame.size.width, self.frame.size.height-20);
}
- (void)updateUI{
    self.titleLab.text = self.messageStr;
  
    if(self.messageStr.length){
      CGSize maxSize =   [self calculate];
        if(maxSize.height<21){
            //+10 ??? titleLab 到两边的距离和
            self.frame = CGRectMake(0, 0, ((maxSize.width+10)>HUDWIDTH)?(maxSize.width+10):HUDWIDTH, HUDWIDTH);
        }else{
            self.frame = CGRectMake(0, 0, MAXWIDTH+10, HUDWIDTH+maxSize.height-20);
        }
        self.titleLab.frame = CGRectMake(5, HUDWIDTH - 25, self.frame.size.width-10, self.frame.size.height-HUDWIDTH+20);
        self.contentView.frame = CGRectMake(0, 0, HUDWIDTH, HUDWIDTH-20);
        self.contentView.center = CGPointMake(self.frame.size.width/2, HUDWIDTH/2-10);
    }else{
        self.frame = CGRectMake(0, 0, HUDWIDTH, HUDWIDTH);
        self.titleLab.frame = CGRectMake(0, self.frame.size.height-20, self.frame.size.width, 0);
        self.contentView.frame = CGRectMake(0, 0, self.frame.size.width, self.frame.size.height);
    }
    UIBlurEffect *blurEffect = [UIBlurEffect effectWithStyle:_blurEffectStyle];
    self.hudView.effect = blurEffect;
    self.hudView.frame = self.bounds;
}
#pragma mark - Private Methods
- (void)resetConfig{
    self.titleLab.text = @"";
    [self removeFromSuperview];
    [self.contentView.layer removeAllAnimations];
    [self.shapeLayer removeFromSuperlayer];
    [self.shapeLayer removeAllAnimations];
    [self.progressLayer removeFromSuperlayer];
    [self.progressLayer removeAllAnimations];
    [self.layer removeAllAnimations];
    self.shapeLayer = nil;
    self.progressLayer = nil;
    self.isDisplay = NO;
    [self.delayTimer setFireDate:[NSDate distantFuture]];
}
- (void)showTitle:(NSString *)msg{
    
    if(_lastTimeType != _showType){
        [self resetConfig];
        self.isResetAnimation = YES;
    }else{
        self.isResetAnimation = NO;
    }
    _lastTimeType = _showType;
    _isDisplay = YES;
    _messageStr = msg;
    [self updateUI];
    [self show];
}
- (void)showMessage:(NSString *)msg{
    if(msg.length == 0){
        return;
    }
    [self resetConfig];
    //同步当前展示类型，避免之后 showError/showSuccess 误判为同一类型而跳过重绘
    _lastTimeType = _showType;
    _isDisplay = YES;
    _messageStr = msg;
    [self updateMessageUI];
    [self show];
    
}
- (void)show{
    UIWindow *keyWindow = QWKeyWindow();
    if (!keyWindow) {
        return;
    }
    //标记本次显示，若正处于淡出动画中则中止淡出并恢复透明度
    _showToken++;
    [self.layer removeAllAnimations];
    self.alpha = 1.0;
    self.center = [self centerInWindow:keyWindow];
    [keyWindow addSubview:self];
}
///根据提示位置计算在窗口中的中心点
- (CGPoint)centerInWindow:(UIWindow *)window{
    CGFloat width = window.bounds.size.width;
    CGFloat height = window.bounds.size.height;
    if (_showType == QWProgressHUDMessage && _messagePosition != QWProgressHUDMessagePositionCenter) {
        UIEdgeInsets safeArea = window.safeAreaInsets;
        if (_messagePosition == QWProgressHUDMessagePositionTop) {
            return CGPointMake(width/2, safeArea.top + self.bounds.size.height/2 + MESSAGEMARGIN);
        }
        return CGPointMake(width/2, height - safeArea.bottom - self.bounds.size.height/2 - MESSAGEMARGIN);
    }
    return CGPointMake(width/2, height/2);
}
- (void)updateMessageUI{
    self.titleLab.text = self.messageStr;
    CGSize maxSize = [self calculate];
    CGFloat height,width;
    height = maxSize.height+20;
    
    if(maxSize.height<21){
        width = ((maxSize.width+20)>HUDWIDTH)?(maxSize.width+20):HUDWIDTH;
        
    }else{
        width =  MAXWIDTH+20;
    }
    self.frame = CGRectMake(0, 0, width, height);
    self.titleLab.frame = CGRectMake(10, 10, width-20, height-20);
    self.contentView.frame = CGRectZero;
    UIBlurEffect *blurEffect = [UIBlurEffect effectWithStyle:_blurEffectStyle];
    self.hudView.effect = blurEffect;
    self.hudView.frame = self.bounds;
    
}
- (void)dismiss{
    
    self.delayTime = 0.0;
    self.lastTimeType = QWProgressHUDNone;
    self.isDisplay = NO;
    //立即停止自动消失计时，避免淡出期间重复触发 dismiss
    [self.delayTimer setFireDate:[NSDate distantFuture]];
    NSUInteger token = _showToken;
    [UIView animateWithDuration:0.5 animations:^{
        self.alpha = 0.0;
    } completion:^(BOOL finished) {
        if (token != self.showToken) {
            //淡出期间又被重新显示，放弃本次清理
            self.alpha = 1.0;
            return;
        }
        self.alpha = 1.0;
        self.transform = CGAffineTransformIdentity;
        if(finished){
            [self resetConfig];
        }
    }];
}
#pragma mark - 根据需要展示的文字 计算内容大小
- (CGSize)calculate{
    NSMutableParagraphStyle *npgStyle = [[NSMutableParagraphStyle alloc] init];
    npgStyle.alignment = NSTextAlignmentCenter;
    npgStyle.maximumLineHeight = 20;
    npgStyle.minimumLineHeight = 20;
    NSDictionary *attr = @{NSFontAttributeName:[UIFont systemFontOfSize:15],NSParagraphStyleAttributeName:npgStyle};
    CGSize size = CGSizeMake(MAXWIDTH, MAXFLOAT);
    NSString *displayStr = self.messageStr;
    CGSize maxSize = [displayStr boundingRectWithSize:size
                                              options:NSStringDrawingTruncatesLastVisibleLine | NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                           attributes:attr context:nil].size;
    return maxSize;
}

#pragma mark - animation
///构建✅路径
- (void)drawSuccess{
    CGPoint center = CGPointMake(self.contentView.frame.size.width/2, self.contentView.frame.size.height/2);
    UIBezierPath *circlePath = [UIBezierPath bezierPath];
    [circlePath moveToPoint:CGPointMake(center.x-20, center.y-5)];
    [circlePath addLineToPoint:CGPointMake(center.x-5, center.y+10)];
    [circlePath addLineToPoint:CGPointMake(center.x+20, center.y-15)];
    CAShapeLayer * shapeLayer = [CAShapeLayer layer];
    shapeLayer.path = circlePath.CGPath;
    shapeLayer.strokeColor = self.strokeColor.CGColor;
    shapeLayer.fillColor =   [UIColor clearColor].CGColor;
    shapeLayer.lineWidth = 3.0;
    shapeLayer.lineCap = kCALineCapRound;
    shapeLayer.lineJoin = kCALineCapRound;
    self.shapeLayer = shapeLayer;
    [self.contentView.layer addSublayer:self.shapeLayer];
    [self strokeEndAnimation:1];
}
///构建❎路径
- (void)drawError{
    CGPoint center = CGPointMake(self.contentView.frame.size.width/2, self.contentView.frame.size.height/2);
    UIBezierPath *circlePath = [UIBezierPath bezierPath];
    [circlePath moveToPoint:CGPointMake(center.x-15, center.y-15)];
    [circlePath addLineToPoint:CGPointMake(center.x+15, center.y+15)];
    [circlePath moveToPoint:CGPointMake(center.x-15, center.y+15)];
    [circlePath addLineToPoint:CGPointMake(center.x+15, center.y-15)];
    CAShapeLayer * shapeLayer = [CAShapeLayer layer];
    shapeLayer.path = circlePath.CGPath;
    shapeLayer.strokeColor = self.strokeColor.CGColor;
    shapeLayer.fillColor =   [UIColor clearColor].CGColor;
    shapeLayer.lineWidth = 3.0;
    shapeLayer.lineCap = kCALineCapRound;
    shapeLayer.lineJoin = kCALineCapRound;
    self.shapeLayer = shapeLayer;
    [self.contentView.layer addSublayer:self.shapeLayer];
    [self strokeEndAnimation:1];
    
}
///绘制路径
- (void)strokeEndAnimation:(CGFloat)toValue{
    ///strokeEnd 绘制路径
    CABasicAnimation *strokeEndAnimation = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    strokeEndAnimation.duration = 0.75;
    strokeEndAnimation.fromValue = @0;
    strokeEndAnimation.toValue = @(toValue);
    strokeEndAnimation.removedOnCompletion = YES;
    strokeEndAnimation.fillMode = kCAFillModeForwards;
    strokeEndAnimation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [self.shapeLayer addAnimation:strokeEndAnimation forKey:@"strokeEnd-layer"];
    
}
///进行中动画
- (void)drawOngoing{
    self.shapeLayer = [self drawArc:2.0 storkColor:self.strokeColor startAngle:-M_PI_2 endAngle:M_PI+M_PI_4];
    [self ongoingAnimation];
}
///
///构建一个⭕️路径
- (CAShapeLayer *)drawArc:(CGFloat)lineWith storkColor:(UIColor *)storkColor startAngle:(CGFloat)startAngle endAngle:(CGFloat)endAngle {
    CGPoint center = CGPointMake(self.contentView.frame.size.width/2, self.contentView.frame.size.height/2);
    _radius = HUDWIDTH/2-15;
    if(_messageStr.length>0){
        _radius-=5;
    }
    UIBezierPath *circlePath = [UIBezierPath bezierPathWithArcCenter:center radius:_radius startAngle:startAngle endAngle:endAngle clockwise:YES];
    CAShapeLayer * shapeLayer = [CAShapeLayer layer];
    shapeLayer.path = circlePath.CGPath;
    shapeLayer.strokeColor = storkColor.CGColor;
    shapeLayer.fillColor =   [UIColor clearColor].CGColor;
    shapeLayer.lineWidth = lineWith;
    shapeLayer.lineCap = kCALineCapRound;
    [self.contentView.layer addSublayer:shapeLayer];
    return  shapeLayer;
}
///进度HUD
- (void)drawProgress:(CGFloat)progress{
    [self.shapeLayer removeFromSuperlayer];
    [self.shapeLayer removeAllAnimations];
    [self.progressLayer removeFromSuperlayer];
    [self.progressLayer removeAllAnimations];
    self.shapeLayer = nil;
    self.progressLayer = nil;
    //底环（同主题色低透明度）
    self.shapeLayer = [self drawArc:3.0 storkColor:[self.strokeColor colorWithAlphaComponent:0.3] startAngle:-M_PI_2 endAngle:M_PI+M_PI_2];
    //进度环
    self.progressLayer = [self drawArc:4.0 storkColor:self.strokeColor startAngle:-M_PI_2 endAngle:-M_PI_2+M_PI*2*progress] ;
}
- (void)ongoingAnimation{
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    animation.duration = 1.0; // 动画持续时间
    animation.repeatCount = MAXFLOAT; // 重复次数
    animation.fromValue = [NSNumber numberWithFloat:0.0];
    animation.toValue = [NSNumber numberWithFloat:M_PI*2];
    [self.contentView.layer addAnimation:animation forKey:@"rotate-layer"];
}
- (void)delayDismiss:(NSTimeInterval)delay{
    if(!self.isDisplay){
        return;
    }
    if(delay<=0){
        [self dismiss];
        return;
    }
    _delayTime = self.showTime - delay;
    [self.delayTimer setFireDate:[NSDate distantPast]];
}

- (void)checkHiddenTime{
    if(!self.isDisplay){
        return;
    }
    _delayTime+=0.5;
    if(_delayTime>=self.showTime){
        [self dismiss];
    }
}
#pragma mark - Public Methods
+ (void)show{
    QWDispatchMain(^{
        [self showStatus:@""];
    });
}
+ (void)showStatus:(NSString *)status{
    QWDispatchMain(^{
        [self instance].showType = status.length?QWProgressHUDOngoingOrStatus:QWProgressHUDOngoing;
        [[self instance] showTitle:status];
        if([[self instance] isResetAnimation])
        {
            [[self instance] drawOngoing];
        }
    });
}
///画个✅
+ (void)showSuccess:(NSString *)status{
    QWDispatchMain(^{
        [self showSuccess:status delayDismiss:[self instance].showTime];
    });
}
+ (void)showSuccess:(NSString *)status delayDismiss:(NSTimeInterval)delay{
    QWDispatchMain(^{
        [self instance].showType = status.length?QWProgressHUDSuccessOrStatus:QWProgressHUDSuccess ;
        [[self instance] showTitle:status];
        if([[self instance] isResetAnimation]) {
            [[self instance] drawSuccess];
        }
        [[self instance] delayDismiss:delay];
    });
}
///画个❎
+ (void)showError:(NSString *)status{
    QWDispatchMain(^{
        [self showError:status delayDismiss:[self instance].showTime];
    });
}
+ (void)showError:(NSString *)status delayDismiss:(NSTimeInterval)delay{
    QWDispatchMain(^{
        [self instance].showType =  status.length?QWProgressHUDErrorOrStatus:QWProgressHUDError;
        [[self instance] showTitle:status];
        if([[self instance] isResetAnimation])
        {
            [[self instance] drawError];
        }
        [[self instance] delayDismiss:delay];
    });
}

+ (void)dismiss{
    [self dismissDelay:0];
}

+ (void)dismissDelay:(NSTimeInterval)delay{
    QWDispatchMain(^{
        [[self instance] delayDismiss:delay];
    });
}

+ (void)setProgressStyle:(QWProgressHUDStyle)Style{
    QWDispatchMain(^{
        [[self instance] setHudStyle:Style];
    });
}

+ (BOOL)isDisplay{
    return [self instance].isDisplay;
}

+ (void)setShowTime:(NSTimeInterval)showTime{
    if(showTime<=0)showTime = 3;
    QWDispatchMain(^{
        [self instance].showTime = showTime;
    });
}

+(void)showProgress:(CGFloat)progress{
    [self showProgress:progress status:@""];
}
+ (void)showProgress:(CGFloat)progress status:(NSString *)status{
    if(progress>1.0)progress = 1.0;
    if(progress<0.0)progress = 0.0;
    QWDispatchMain(^{
        [self instance].showType = status.length?QWProgressHUDProgressOrStatus:QWProgressHUDProgress;
        [[self instance] showTitle:status];
        [[self instance] drawProgress:progress];
    });
}

+ (void)showMessage:(NSString *)status{
    QWDispatchMain(^{
        [self showMessage:status delayDismiss:[self instance].showTime];
    });
}
///显示一段文字
+ (void)showMessage:(NSString *)status delayDismiss:(NSTimeInterval)delay{
    QWDispatchMain(^{
        [self instance].showType = QWProgressHUDMessage;
        [self instance].messagePosition = QWProgressHUDMessagePositionCenter;
        [[self instance] showMessage:status];
        [[self instance] delayDismiss:delay];
    });
}
///显示一段文字（指定位置）
+ (void)showMessage:(NSString *)status position:(QWProgressHUDMessagePosition)position{
    QWDispatchMain(^{
        [self showMessage:status position:position delayDismiss:[self instance].showTime];
    });
}
+ (void)showMessage:(NSString *)status position:(QWProgressHUDMessagePosition)position delayDismiss:(NSTimeInterval)delay{
    QWDispatchMain(^{
        [self instance].showType = QWProgressHUDMessage;
        [self instance].messagePosition = position;
        [[self instance] showMessage:status];
        [[self instance] delayDismiss:delay];
    });
}
@end
