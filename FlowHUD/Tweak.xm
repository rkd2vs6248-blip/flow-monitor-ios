// FlowHUD — SpringBoard 注入，跨 App 显示「跳点 / 免流」
// 依赖：TrollStore TweakInject 或越狱环境

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>

#define kPrefsPath @"/var/mobile/Library/Preferences/com.yg.flowhud.plist"

static UIWindow *gHUDWindow = nil;
static void showConfigAlert(void);
static void refreshHUD(void);

@interface FlowHUDTarget : NSObject
+ (instancetype)shared;
- (void)onDoubleTap:(UITapGestureRecognizer *)g;
@end

@implementation FlowHUDTarget
+ (instancetype)shared {
    static FlowHUDTarget *o; static dispatch_once_t once;
    dispatch_once(&once, ^{ o = [FlowHUDTarget new]; });
    return o;
}
- (void)onDoubleTap:(UITapGestureRecognizer *)g { showConfigAlert(); }
@end
static UILabel *gLabel = nil;
static NSTimer *gTimer = nil;

#pragma mark - 工具

static NSString *md5hex(NSString *s) {
    const char *c = [s UTF8String];
    unsigned char d[CC_MD5_DIGEST_LENGTH];
    CC_MD5(c, (CC_LONG)strlen(c), d);
    NSMutableString *out = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", d[i]];
    return out;
}

// sign(p) = md5( md5(p) + "qwert!@#$%" + md5(p) )
static NSString *flowSign(NSString *pwd) {
    NSString *h = md5hex(pwd);
    return md5hex([NSString stringWithFormat:@"%@qwert!@#$%%%@", h, h]);
}

static NSString *fmtMB(id v) {
    double mb = [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0;
    if (mb >= 1024 * 1024) return [NSString stringWithFormat:@"%.2f TB", mb / 1024 / 1024];
    if (mb >= 1024) return [NSString stringWithFormat:@"%.2f GB", mb / 1024];
    if (mb >= 1) return [NSString stringWithFormat:@"%.0f MB", mb];
    return [NSString stringWithFormat:@"%.0f KB", mb * 1024];
}

#pragma mark - 数据

static void refreshHUD(void) {
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
    NSString *mobile = prefs[@"mobile"];
    NSString *pwd = prefs[@"password"];
    NSString *host = prefs[@"host"] ?: @"http://flow.mxzu.net";
    if (!mobile.length || !pwd.length) {
        gLabel.text = @"双击配置账号";
        return;
    }
    NSString *urlStr = [NSString stringWithFormat:@"%@/api/get-info?mobile=%@&password=%@",
                        host, mobile, flowSign(pwd)];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) return;

    NSURLSessionDataTask *t = [[NSURLSession sharedSession]
        dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            if (!data) return;
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![json isKindOfClass:[NSDictionary class]]) return;
            NSDictionary *d = json[@"data"] ?: json;
            NSDictionary *now = d[@"now"] ?: d;
            id jump = d[@"differentFlow"] ?: now[@"differentFlow"] ?: @0;
            id free = d[@"differentFreeFlow"] ?: now[@"differentFreeFlow"] ?: @0;
            dispatch_async(dispatch_get_main_queue(), ^{
                gLabel.text = [NSString stringWithFormat:@"跳点:%@ 免流:%@", fmtMB(jump), fmtMB(free)];
                [gLabel sizeToFit];
                CGRect f = gHUDWindow.frame;
                f.size.width = gLabel.bounds.size.width + 16;
                f.size.height = 22;
                gHUDWindow.frame = f;
            });
        }];
    [t resume];
}

#pragma mark - HUD

static void setupHUD(void) {
    if (gHUDWindow) return;

    CGRect screen = [UIScreen mainScreen].bounds;
    gHUDWindow = [[UIWindow alloc] initWithFrame:CGRectMake(screen.size.width - 160, 60, 150, 22)];
    gHUDWindow.windowLevel = UIWindowLevelAlert + 1000;
    gHUDWindow.backgroundColor = [UIColor clearColor];
    gHUDWindow.userInteractionEnabled = YES;     // 允许双击配置
    gHUDWindow.rootViewController = [[UIViewController alloc] init];
    gHUDWindow.hidden = NO;

    gLabel = [[UILabel alloc] initWithFrame:gHUDWindow.bounds];
    gLabel.text = @"跳点:-- 免流:--";
    gLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    gLabel.textColor = [UIColor whiteColor];
    gLabel.textAlignment = NSTextAlignmentCenter;
    gLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    gLabel.layer.cornerRadius = 7;
    gLabel.layer.masksToBounds = YES;
    [gHUDWindow.rootViewController.view addSubview:gLabel];

    // 首次立即刷新，之后按配置间隔
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
    double interval = [prefs[@"refresh"] doubleValue];
    if (interval < 30) interval = 180;
    attachDoubleTap();
    refreshHUD();
    gTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer *t) {
        refreshHUD();
    }];

    // App 登录后写入新账号，立刻刷新
    [[NSNotificationCenter defaultCenter] addObserverForName:@"FlowHUDAccountChanged"
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *n) {
        refreshHUD();
    }];
}

#pragma mark - 配置弹窗（双击悬浮窗）

static void savePrefs(NSString *mobile, NSString *pwd) {
    NSDictionary *prefs = @{@"mobile": mobile ?: @"",
                            @"password": pwd ?: @"",
                            @"refresh": @180};
    [prefs writeToFile:kPrefsPath atomically:YES];
    refreshHUD();
}

static void showConfigAlert(void) {
    UIViewController *root = gHUDWindow.rootViewController;
    if (!root || root.presentedViewController) return;

    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"流量悬浮窗"
                          message:@"填写手机号与查询密码（与网页版同一套）"
                   preferredStyle:UIAlertControllerStyleAlert];

    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"手机号（11 位）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        NSDictionary *p = [NSDictionary dictionaryWithContentsOfFile:kPrefsPath];
        tf.text = p[@"mobile"];
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"查询密码";
        tf.secureTextEntry = YES;
    }];

    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        NSString *m = alert.textFields.firstObject.text ?: @"";
        NSString *p = alert.textFields.lastObject.text ?: @"";
        if (m.length >= 11 && p.length > 0) savePrefs(m, p);
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    [root presentViewController:alert animated:YES completion:nil];
}

static void attachDoubleTap(void) {
    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc] initWithTarget:[FlowHUDTarget shared]
                                                action:@selector(onDoubleTap:)];
    tap.numberOfTapsRequired = 2;
    [gHUDWindow addGestureRecognizer:tap];
}

#pragma mark - 注入

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC),
                   dispatch_get_main_queue(), ^{ setupHUD(); });
}
%end

%ctor {
    // 兼容部分系统不触发 hook 的情况
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC),
                   dispatch_get_main_queue(), ^{
        if (!gHUDWindow) setupHUD();
    });
}
