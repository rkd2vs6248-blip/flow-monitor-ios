// FlowHUD — SpringBoard 注入，跨 App 显示「跳点 / 免流」
// 依赖：TrollStore TweakInject 或越狱环境

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>

#define kPrefsPath @"/var/mobile/Library/Preferences/com.yg.flowhud.plist"

static UIWindow *gHUDWindow = nil;
static void refreshHUD(void);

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
        gLabel.text = @"等待 App 登录同步";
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
    gHUDWindow.userInteractionEnabled = NO;      // 触摸穿透，不拦截操作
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
