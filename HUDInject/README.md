# 系统级悬浮窗（跨 App）实现说明

## 目标
在任意 App 上层显示一行：`跳点:X 免流:Y`

## 架构（与 TrollSpeed 相同）
```
TrollStore 安装的 App（配置页）
        │ 写入 UserDefaults / 共享文件
        ▼
LaunchDaemon（常驻后台，定时请求 flow.mxzu.net）
        │ 写回最新跳点/免流
        ▼
SpringBoard 注入 dylib（画悬浮窗）
```

## 三个组件

### 1. 数据守护进程 daemon
- 位置：`/Library/LaunchDaemons/com.yg.flowhud.plist`
- 可执行文件：`/usr/bin/flowhud`
- 职责：每 N 秒请求 `http://flow.mxzu.net/api/get-info`，把结果写 `/var/mobile/Library/Preferences/com.yg.flowhud.plist`

### 2. 注入 dylib
- 路径：`/Library/MobileSubstrate/DynamicLibraries/FlowHUD.dylib`（TrollStore 用 `TweakInject`）
- 过滤：`Bundles = (com.apple.springboard)`
- 职责：在 SpringBoard 里创建 UIWindow，读 daemon 写的文件，渲染 HUD

### 3. 配置 App
- 填手机号 / 密码 / 刷新间隔
- 写配置供 daemon 读

## 关键代码

### HUD 视图（Objective-C）
```objc
@interface FlowHUDView : UIView
@property (nonatomic, strong) UILabel *label;
@end

@implementation FlowHUDView
- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
        self.layer.cornerRadius = 7;
        self.userInteractionEnabled = NO;

        _label = [[UILabel alloc] initWithFrame:self.bounds];
        _label.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
        _label.textColor = UIColor.whiteColor;
        _label.textAlignment = NSTextAlignmentCenter;
        _label.text = @"跳点:0KB 免流:0KB";
        [self addSubview:_label];
    }
    return self;
}

- (void)updateWithJump:(NSString *)jump free:(NSString *)free {
    self.label.text = [NSString stringWithFormat:@"跳点:%@ 免流:%@", jump, free];
    [self.label sizeToFit];
    CGRect f = self.frame;
    f.size.width = self.label.frame.size.width + 16;
    f.size.height = 22;
    self.frame = f;
}
@end
```

### SpringBoard 注入入口
```objc
#import <SpringBoard/SpringBoard.h>

static FlowHUDView *hud = nil;

static void setupHUD(void) {
    UIWindow *win = [[UIWindow alloc] initWithFrame:CGRectMake(0, 60, 200, 22)];
    win.windowLevel = UIWindowLevelAlert + 100;
    win.backgroundColor = UIColor.clearColor;
    win.rootViewController = [UIViewController new];
    win.hidden = NO;

    hud = [[FlowHUDView alloc] initWithFrame:CGRectMake(0, 0, 200, 22)];
    [win.rootViewController.view addSubview:hud];
}

%ctor {
    // SpringBoard 启动后延迟创建
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC),
                   dispatch_get_main_queue(), ^{ setupHUD(); });
}
```

### daemon 轮询（Swift / 纯 C 均可）
```objc
// 每 refresh 秒请求一次
NSString *url = [NSString stringWithFormat:
    @"http://flow.mxzu.net/api/get-info?mobile=%@&password=%@", mobile, sign];
// 解析不同 JSON 字段：differentFlow / differentFreeFlow
// 写入 /var/mobile/Library/Preferences/com.yg.flowhud.plist
```

## 签名与安装
- 用 `ldid -S<entitlements>` 给 daemon 签 `platform-application`
- dylib 放 TrollStore 的 TweakInject 目录
- daemon plist 放 LaunchDaemons，`launchctl load`

## 编译前提
**必须有 macOS + Xcode**（或 Theos on macOS）。
Theos 可在 Linux 用，但仍需 iOS SDK 与 TrollStore 的签名工具链，实测成功率低。

## 最省事的替代
直接改 TrollSpeed 源码（lessica/TrollSpeed，开源）：
1. 它已有 daemon + 注入 + HUD 全套
2. 把 `netSpeed` 数据源换成 `flow.mxzu.net` 轮询
3. HUD 文案改成 `跳点:%@ 免流:%@`
4. 去掉上下行两行

改动约 2 个文件、100 行以内。
