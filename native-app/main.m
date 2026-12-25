#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>
#import <os/log.h>
#import <math.h>
#import "audio.h"
#import "headphones.h"
#import "players.h"
#import "metadata.h"

static const CGFloat panelWidth = 368;
static const CGFloat glassCornerRadius = 32;
static const NSTimeInterval hoverDelay = 0.10;
static const NSTimeInterval closeDelay = 0.24;
static const NSTimeInterval menuEntryDelay = 1.8;
static NSString *const reduceTransparencyKey = @"reduceBackgroundTransparency";

static NSNumber *screenID(NSScreen *screen) {
    return screen.deviceDescription[@"NSScreenNumber"];
}

static NSRect notchTrigger(NSScreen *screen) {
    NSRect left = screen.auxiliaryTopLeftArea;
    NSRect right = screen.auxiliaryTopRightArea;
    CGFloat top = NSMaxY(screen.frame);
    CGFloat base = top - screen.safeAreaInsets.top;
    CGFloat width = NSMinX(right) - NSMaxX(left);
    if (screen.safeAreaInsets.top <= 0 || NSIsEmptyRect(left) || NSIsEmptyRect(right) || width <= 0) {
        return NSZeroRect;
    }
    // Include the housing as well as the visible strip below it. The cursor can
    // reach the top edge even when its image is hidden behind the housing.
    const CGFloat belowNotch = 22;
    const CGFloat sideMargin = 12;
    return NSMakeRect(NSMaxX(left) - sideMargin, base - belowNotch,
        width + 2 * sideMargin, top - base + belowNotch + 1);
}

static NSScreen *screenAtPoint(NSPoint point) {
    for (NSScreen *screen in NSScreen.screens) {
        if (NSPointInRect(point, screen.frame)) return screen;
    }
    return NSScreen.mainScreen ?: NSScreen.screens.firstObject;
}

static NSImage *roundedMaterialMask(CGFloat radius) {
    NSSize size = NSMakeSize(2 * radius + 1, 2 * radius + 1);
    NSImage *mask = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.whiteColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
        return YES;
    }];
    mask.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    return mask;
}

// Soften the wallpaper behind the entire card, including the native volume row.
// Keep the system material, the highlights and every control at full opacity.
@interface PulseShade : NSView
@end

@implementation PulseShade
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    [[NSColor.windowBackgroundColor colorWithAlphaComponent:0.16] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:glassCornerRadius yRadius:glassCornerRadius] fill];
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}
- (NSView *)hitTest:(NSPoint)point {
    (void)point;
    return nil;
}
@end

// A nonactivating borderless panel gets a dark hairline from the window
// shadow. Catch the light just inside it without tinting the backdrop.
@interface PulseRim : NSView
@property CAGradientLayer *light;
@end

@implementation PulseRim
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.wantsLayer = YES;
    CAGradientLayer *light = [CAGradientLayer layer];
    light.startPoint = CGPointMake(0.35, 1);
    light.endPoint = CGPointMake(0.65, 0);
    light.colors = @[(id)[NSColor colorWithWhite:1 alpha:0.68].CGColor,
                     (id)[NSColor colorWithWhite:1 alpha:0.12].CGColor,
                     (id)[NSColor colorWithWhite:1 alpha:0.10].CGColor,
                     (id)[NSColor colorWithWhite:1 alpha:0.46].CGColor];
    light.locations = @[@0, @0.32, @0.71, @1];
    CALayer *rim = [CALayer layer];
    rim.cornerCurve = kCACornerCurveContinuous;
    rim.cornerRadius = glassCornerRadius;
    rim.borderColor = NSColor.whiteColor.CGColor;
    rim.borderWidth = 1;
    light.mask = rim;
    self.light = light;
    [self.layer addSublayer:light];
    return self;
}

- (void)layout {
    [super layout];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.light.frame = self.bounds;
    self.light.mask.frame = self.light.bounds;
    self.light.mask.contentsScale = self.window.backingScaleFactor ?: 2;
    [CATransaction commit];
}

- (NSView *)hitTest:(NSPoint)point {
    (void)point;
    return nil;
}
@end

// Resolve the user's Music icon and transport symbols on this Mac. The web
// content can use their alpha as a mask without baking in a light/dark color.
static NSString *imageURL(NSImage *image, CGFloat side) {
    if (!image) return nil;
    NSInteger pixels = (NSInteger)(side * 2);
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:pixels pixelsHigh:pixels bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    if (!bitmap) return nil;
    bitmap.size = NSMakeSize(side, side);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    NSSize size = image.size;
    CGFloat scale = side / MAX(1, MAX(size.width, size.height));
    CGFloat w = size.width * scale, h = size.height * scale;
    [image drawInRect:NSMakeRect((side - w) / 2, (side - h) / 2, w, h)
        fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (!png.length) return nil;
    return [@"url(data:image/png;base64," stringByAppendingFormat:@"%@)", [png base64EncodedStringWithOptions:0]];
}

static NSURL *playerURL(NSString *identifier) {
    // The installer volume can still be mounted with a second QQMusic.app.
    if ([identifier isEqual:PulseQQ]) {
        NSURL *installed = [NSURL fileURLWithPath:@"/Applications/QQMusic.app" isDirectory:YES];
        if ([[NSBundle bundleWithURL:installed].bundleIdentifier isEqual:PulseQQ]) return installed;
    }
    return [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:identifier];
}

static WKUserScript *panelAssets(void) {
    NSMutableDictionary *icons = [NSMutableDictionary dictionary];
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSURL *music = playerURL(PulseApple);
    if (music) icons[@"music"] = imageURL([workspace iconForFile:music.path], 48);
    NSURL *qq = playerURL(PulseQQ);
    if (qq) icons[@"qq"] = imageURL([workspace iconForFile:qq.path], 48);
    NSDictionary *symbols = @{@"previous": @"backward.fill", @"next": @"forward.fill",
                              @"play": @"play.fill", @"pause": @"pause.fill"};
    for (NSString *key in symbols) {
        NSImage *symbol = [NSImage imageWithSystemSymbolName:symbols[key] accessibilityDescription:nil];
        icons[key] = imageURL(symbol, 22);
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:icons options:0 error:nil];
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *source = [NSString stringWithFormat:
        @"for (const [name, url] of Object.entries(%@)) {"
         "document.documentElement.style.setProperty('--icon-' + name, url);"
         "document.documentElement.classList.add('has-' + name);}", json];
    return [[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentEnd
        forMainFrameOnly:YES];
}

@interface PulseHost : NSObject <NSApplicationDelegate, NSMenuDelegate, WKNavigationDelegate,
                                 WKScriptMessageHandlerWithReply>
@property NSPanel *panel;
@property WKWebView *webView;
@property PulseShade *shade;
@property PulseVolume *volume;
@property NSSlider *volumeSlider;
@property NSImageView *volumeIcon;
@property NSTextField *volumeLabel;
@property PulseHeadphones *headphones;
@property NSButton *connectButton;
@property NSStatusItem *statusItem;
@property NSMenuItem *visibilityItem;
@property NSMenu *sourceMenu;
@property NSMenu *defaultPlayerMenu;
@property NSString *preferredPlayer;
@property NSString *defaultPlayer;
@property NSString *recentPlayer;
@property NSURL *panelURL;
@property NSNumber *hoverScreenID;
@property NSNumber *visibleScreenID;
@property NSTimer *pointerTimer;
@property NSTimeInterval enteredAt;
@property NSTimeInterval leftAt;
@property CGFloat contentHeight;
@property BOOL ready;
@property NSTimeInterval menuEntryDeadline;
@end

@implementation PulseHost

- (void)installVolumeControls {
    // Keep the slider outside the WebKit tree so a metrics refresh cannot
    // interrupt dragging or replace the focused accessibility element.
    NSView *parent = self.webView.superview;
    CGFloat width = NSWidth(parent.bounds) - 48;
    NSView *row = [[NSView alloc] initWithFrame:NSMakeRect(24, 11, width, 26)];
    row.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;
    self.volumeIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 3, 21, 20)];
    self.volumeIcon.contentTintColor = NSColor.labelColor;
    self.volumeSlider = [NSSlider sliderWithValue:0 minValue:0 maxValue:100 target:self
        action:@selector(adjustVolume:)];
    self.volumeSlider.frame = NSMakeRect(28, 2, width - 71, 22);
    self.volumeSlider.autoresizingMask = NSViewWidthSizable;
    self.volumeSlider.continuous = YES;
    self.volumeSlider.accessibilityLabel = @"系统输出音量";
    self.volumeLabel = [NSTextField labelWithString:@"—"];
    self.volumeLabel.frame = NSMakeRect(width - 39, 5, 40, 16);
    self.volumeLabel.autoresizingMask = NSViewMinXMargin;
    self.volumeLabel.alignment = NSTextAlignmentRight;
    self.volumeLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
    [row addSubview:self.volumeIcon];
    [row addSubview:self.volumeSlider];
    [row addSubview:self.volumeLabel];
    NSImage *headset = [NSImage imageWithSystemSymbolName:@"headphones" accessibilityDescription:nil];
    self.connectButton = [NSButton buttonWithTitle:@"连接耳机" image:headset target:self action:@selector(connectHeadphones:)];
    self.connectButton.bezelStyle = NSBezelStyleAccessoryBarAction;
    self.connectButton.controlSize = NSControlSizeSmall;
    self.connectButton.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    self.connectButton.imagePosition = NSImageLeading;
    self.connectButton.imageScaling = NSImageScaleProportionallyDown;
    self.connectButton.frame = NSMakeRect(width - 92, 1, 92, 24);
    self.connectButton.autoresizingMask = NSViewMinXMargin;
    self.connectButton.hidden = YES;
    [row addSubview:self.connectButton];
    [parent addSubview:row];

    self.volume = [[PulseVolume alloc] init];
    self.headphones = [[PulseHeadphones alloc] initWithDefaults:NSUserDefaults.standardUserDefaults];
    __weak PulseHost *weakSelf = self;
    self.headphones.onChange = ^{ [weakSelf displayHeadphones]; };
    self.volume.onRoutesChange = ^{ [weakSelf.headphones refresh]; };
    self.volume.onChange = ^(NSInteger percent) {
        [weakSelf displayVolume:percent];
    };
    [self displayVolume:-1];
    [self.volume start];
}

- (void)displayHeadphones {
    NSButton *button = self.connectButton;
    button.hidden = self.headphones.hidden;
    button.enabled = !self.headphones.busy;
    button.title = self.headphones.title;
    button.toolTip = self.headphones.help;
    button.accessibilityLabel = self.headphones.help;
    CGFloat edge = NSWidth(button.superview.bounds) - (button.hidden ? 0 : NSWidth(button.frame) + 9);
    self.volumeLabel.frame = NSMakeRect(edge - 39,5,40,16);
    self.volumeSlider.frame = NSMakeRect(28,2,MAX(40,edge - 71),22);
}

- (void)connectHeadphones:(NSButton *)sender {
    (void)sender;
    [self.headphones connect];
}

- (BOOL)primaryButtonDown {
    return (NSEvent.pressedMouseButtons & 1) != 0;
}

- (BOOL)adjustingVolume {
    // A slider's visual highlight may outlive the mouse-up event.
    return self.primaryButtonDown && self.volumeSlider.highlighted;
}

- (void)displayVolume:(NSInteger)percent {
    BOOL available = percent >= 0;
    self.volumeSlider.enabled = available;
    self.volumeSlider.toolTip = available ? @"系统输出音量" : @"此设备不支持系统调音";
    if (!self.adjustingVolume) self.volumeSlider.integerValue = MAX(0, percent);
    self.volumeLabel.stringValue = available ? [NSString stringWithFormat:@"%ld%%", (long)percent] : @"—";
    NSString *symbol = !available ? @"speaker.fill" : percent == 0 ? @"speaker.slash.fill" :
        percent < 34 ? @"speaker.wave.1.fill" : percent < 67 ? @"speaker.wave.2.fill" : @"speaker.wave.3.fill";
    self.volumeIcon.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
}

- (void)adjustVolume:(NSSlider *)sender {
    NSInteger percent = lround(sender.doubleValue);
    [self displayVolume:percent];
    [self.volume setOutputPercent:percent];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    BOOL showPanel = [NSProcessInfo.processInfo.arguments containsObject:@"--show-panel"];
    if (showPanel || [NSRunningApplication runningApplicationsWithBundleIdentifier:PulseQQ].count) {
        os_log(OS_LOG_DEFAULT, "NotchTempo QQ Music controls: %{public}s",
               PulseQQAccess(NO) ? "available" : "permission needed");
    }
    self.contentHeight = 270;
    self.panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, panelWidth, self.contentHeight)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    self.panel.title = @"NotchTempo";
    self.panel.level = NSStatusWindowLevel;
    self.panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
        NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    self.panel.opaque = NO;
    self.panel.backgroundColor = NSColor.clearColor;
    self.panel.hasShadow = YES;
    self.panel.hidesOnDeactivate = NO;
    self.panel.becomesKeyOnlyIfNeeded = YES;
    self.panel.animationBehavior = NSWindowAnimationBehaviorNone;

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    [configuration.userContentController addUserScript:panelAssets()];
    // WebKit's public under-page color affects overscroll. The page canvas
    // also needs its default backing disabled to expose the AppKit material.
    if ([configuration respondsToSelector:NSSelectorFromString(@"_setDrawsBackground:")]) {
        [configuration setValue:@NO forKey:@"drawsBackground"];
        WKUserScript *style = [[WKUserScript alloc] initWithSource:
            @"document.addEventListener('DOMContentLoaded', () => document.documentElement.classList.add('native-glass'));"
            injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES];
        [configuration.userContentController addUserScript:style];
    }
    [configuration.userContentController addScriptMessageHandlerWithReply:self
        contentWorld:WKContentWorld.pageWorld name:@"pulse"];
    NSRect bounds = self.panel.contentView.bounds;
    self.webView = [[WKWebView alloc] initWithFrame:bounds configuration:configuration];
    self.webView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.webView.underPageBackgroundColor = NSColor.clearColor;
    self.webView.wantsLayer = YES;
    self.webView.layer.cornerRadius = glassCornerRadius;
    self.webView.layer.masksToBounds = YES;
    self.webView.navigationDelegate = self;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0, *)) {
        NSGlassEffectView *glass = [[NSGlassEffectView alloc] initWithFrame:bounds];
        // Let AppKit supply the backdrop and contrast in both appearances.
        glass.style = NSGlassEffectViewStyleRegular;
        glass.cornerRadius = glassCornerRadius;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
        if (@available(macOS 27.0, *)) glass.effectIsInteractive = YES;
#endif
        NSView *content = [[NSView alloc] initWithFrame:bounds];
        [content addSubview:self.webView];
        PulseRim *rim = [[PulseRim alloc] initWithFrame:bounds];
        rim.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [content addSubview:rim];
        glass.contentView = content;
        self.panel.contentView = glass;
    } else
#endif
    {
        NSVisualEffectView *glass = [[NSVisualEffectView alloc] initWithFrame:bounds];
        glass.material = NSVisualEffectMaterialPopover;
        glass.blendingMode = NSVisualEffectBlendingModeBehindWindow;
        glass.state = NSVisualEffectStateActive;
        glass.maskImage = roundedMaterialMask(glassCornerRadius);
        [glass addSubview:self.webView];
        self.panel.contentView = glass;
    }
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    self.shade = [[PulseShade alloc] initWithFrame:bounds];
    self.shade.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.shade.hidden = ![defaults boolForKey:reduceTransparencyKey];
    [self.webView.superview addSubview:self.shade positioned:NSWindowBelow relativeTo:self.webView];
    [self installVolumeControls];
    self.panelURL = [NSBundle.mainBundle URLForResource:@"panel" withExtension:@"html"];
    [self.webView loadFileURL:self.panelURL allowingReadAccessToURL:self.panelURL.URLByDeletingLastPathComponent];

    self.statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    NSStatusBarButton *button = self.statusItem.button;
    button.image = [NSImage imageWithSystemSymbolName:@"waveform.path" accessibilityDescription:@"NotchTempo"];
    button.toolTip = @"NotchTempo";
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"NotchTempo"];
    menu.delegate = self;
    self.visibilityItem = [menu addItemWithTitle:@"显示面板" action:@selector(toggleFromMenu:) keyEquivalent:@""];
    self.visibilityItem.target = self;
    NSMenuItem *transparency = [menu addItemWithTitle:@"降低背景透明度"
        action:@selector(toggleTransparency:) keyEquivalent:@""];
    transparency.target = self;
    transparency.state = self.shade.hidden ? NSControlStateValueOff : NSControlStateValueOn;
    self.preferredPlayer = [defaults stringForKey:@"preferredPlayer"] ?: @"auto";
    self.recentPlayer = [defaults stringForKey:@"recentPlayer"];
    NSString *launch = [defaults stringForKey:@"defaultPlayer"];
    // Existing users who pinned a source keep its launch behavior on upgrade.
    if (!launch) {
        launch = [@[PulseQQ,PulseApple] containsObject:self.preferredPlayer] ? self.preferredPlayer : @"recent";
        [defaults setObject:launch forKey:@"defaultPlayer"];
    }
    self.defaultPlayer = [launch isEqual:PulseQQ] || [launch isEqual:PulseApple] ? launch : @"recent";
    self.sourceMenu = [self addPlayerMenu:@"音乐来源" toMenu:menu action:@selector(selectPlayer:)
        firstChoice:@"auto" title:@"自动切换"];
    [self.sourceMenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *settings = [self.sourceMenu addItemWithTitle:@"QQ 音乐控制设置…"
        action:@selector(openQQSettings:) keyEquivalent:@""];
    settings.target = self;
    self.defaultPlayerMenu = [self addPlayerMenu:@"默认播放器" toMenu:menu action:@selector(selectDefaultPlayer:)
        firstChoice:@"recent" title:@"上次播放的应用"];
    [menu itemWithTitle:@"默认播放器"].toolTip = @"两个播放器都已退出时，点击音乐栏打开的应用";
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quit = [menu addItemWithTitle:@"退出 NotchTempo" action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target = NSApp;
    self.statusItem.menu = menu;

    self.pointerTimer = [NSTimer timerWithTimeInterval:0.05 target:self selector:@selector(checkPointer:)
        userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:self.pointerTimer forMode:NSRunLoopCommonModes];
    if (showPanel) {
        os_log(OS_LOG_DEFAULT, "NotchTempo headphones: remembered=%d buttonHidden=%d",
               self.headphones.hasSavedDevice, self.connectButton.hidden);
        [self toggleFromMenu:nil];
        self.menuEntryDeadline = NSProcessInfo.processInfo.systemUptime + 5;
        // One startup check of the rendered card. Never log song names or image URLs.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4*NSEC_PER_SEC),dispatch_get_main_queue(), ^{
            if (!self.ready || !self.panel.visible) return;
            [self.webView evaluateJavaScript:
                @"({closed:state.music.status==='closed',qq:document.querySelector('.dp-player')?.dataset.player==='qq',"
                 "title:!!state.music.title,artist:!!state.music.artist,album:!!state.music.album,"
                 "cover:!!document.querySelector('.dp-cover img')?.naturalWidth})"
                completionHandler:^(NSDictionary *data, NSError *error) {
                    if (!error && [data[@"closed"] boolValue])
                        os_log(OS_LOG_DEFAULT, "NotchTempo launch button: %{public}s", [data[@"qq"] boolValue] ? "QQ" : "Apple");
                    else if (!error) os_log(OS_LOG_DEFAULT, "NotchTempo panel: title=%d artist=%d album=%d cover=%d",
                        [data[@"title"] boolValue], [data[@"artist"] boolValue],
                        [data[@"album"] boolValue], [data[@"cover"] boolValue]);
                }];
        });
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    [self.pointerTimer invalidate];
    [self.headphones stop];
    [self.volume stop];
    [self.webView.configuration.userContentController removeScriptMessageHandlerForName:@"pulse"
        contentWorld:WKContentWorld.pageWorld];
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification {
    (void)notification;
    [self hidePanel];
    self.hoverScreenID = nil;
}

- (NSMenu *)addPlayerMenu:(NSString *)title toMenu:(NSMenu *)parent action:(SEL)action
              firstChoice:(NSString *)first title:(NSString *)firstTitle {
    NSMenuItem *entry = [parent addItemWithTitle:title action:nil keyEquivalent:@""];
    NSMenu *submenu = [[NSMenu alloc] initWithTitle:title];
    entry.submenu = submenu;
    for (NSString *identifier in @[first, PulseQQ, PulseApple]) {
        NSString *name = [identifier isEqual:PulseQQ] ? @"QQ 音乐" :
            [identifier isEqual:PulseApple] ? @"Apple Music" : firstTitle;
        NSMenuItem *item = [submenu addItemWithTitle:name action:action keyEquivalent:@""];
        item.target = self;
        item.representedObject = identifier;
    }
    return submenu;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    (void)menu;
    self.visibilityItem.title = self.panel.visible ? @"收起面板" : @"显示面板";
    for (NSMenuItem *item in self.sourceMenu.itemArray) {
        item.state = [item.representedObject isEqual:self.preferredPlayer] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    for (NSMenuItem *item in self.defaultPlayerMenu.itemArray) {
        item.state = [item.representedObject isEqual:self.defaultPlayer] ? NSControlStateValueOn : NSControlStateValueOff;
    }
}

- (void)toggleTransparency:(NSMenuItem *)item {
    BOOL reduce = self.shade.hidden;
    self.shade.hidden = !reduce;
    item.state = reduce ? NSControlStateValueOn : NSControlStateValueOff;
    [NSUserDefaults.standardUserDefaults setBool:reduce forKey:reduceTransparencyKey];
}

- (void)selectPlayer:(NSMenuItem *)item {
    self.preferredPlayer = item.representedObject;
    [NSUserDefaults.standardUserDefaults setObject:self.preferredPlayer forKey:@"preferredPlayer"];
    [self resetMusicPanel];
}

- (void)selectDefaultPlayer:(NSMenuItem *)item {
    self.defaultPlayer = item.representedObject;
    [NSUserDefaults.standardUserDefaults setObject:self.defaultPlayer forKey:@"defaultPlayer"];
    [self resetMusicPanel];
}

- (void)resetMusicPanel {
    [self hidePanel];
    if (self.ready) [self.webView evaluateJavaScript:@"window.resetPulsePlayer()" completionHandler:nil];
}

- (BOOL)openPrivacyPane:(NSURL *)url {
    return [NSWorkspace.sharedWorkspace openURL:url];
}

- (void)showQQSettingsHelp {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"请在系统设置中允许 NotchTempo 控制 QQ 音乐";
    if (@available(macOS 27.3, *)) {
        alert.informativeText = @"打开「隐私与安全」中的「系统与 App 保护覆盖」，点「＋」添加 NotchTempo。"
                                 "点「选取 App」，只选择 QQ 音乐。";
    } else {
        alert.informativeText = @"打开「隐私与安全性」中的「辅助功能」，添加并启用「应用程序」中的 NotchTempo。";
    }
    [alert addButtonWithTitle:@"知道了"];
    [alert addButtonWithTitle:@"在访达中显示 NotchTempo"];
    if (@available(macOS 14.0, *)) [NSApp activate];
    else [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] == NSAlertSecondButtonReturn) {
        [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[NSBundle.mainBundle.bundleURL]];
    }
}

- (void)openQQSettings:(id)sender {
    (void)sender;
    // The trust result is a snapshot, not an acknowledgement of a visible
    // prompt. macOS can silently suppress a recent repeat request.
    PulseQQAccess(YES);
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    BOOL opened = [self openPrivacyPane:url];
    os_log(OS_LOG_DEFAULT, "NotchTempo QQ Music settings: %{public}s", opened ? "opened" : "manual instructions");
    [self hidePanel];
    if (!opened) [self showQQSettingsHelp];
}

- (void)toggleFromMenu:(id)sender {
    (void)sender;
    if (self.panel.visible) {
        [self hidePanel];
    } else {
        NSScreen *screen = screenAtPoint(NSEvent.mouseLocation);
        if (screen) {
            [self showPanelOnScreen:screen];
            self.menuEntryDeadline = NSProcessInfo.processInfo.systemUptime + menuEntryDelay;
        }
    }
}

- (void)checkPointer:(NSTimer *)timer {
    (void)timer;
    [self checkPointerAt:NSEvent.mouseLocation time:NSProcessInfo.processInfo.systemUptime];
}

- (void)checkPointerAt:(NSPoint)pointer time:(NSTimeInterval)now {
    if (self.panel.visible) {
        BOOL inside = NSPointInRect(pointer, self.panel.frame);
        for (NSScreen *screen in NSScreen.screens) {
            if ([screenID(screen) isEqual:self.visibleScreenID]) {
                inside = inside || NSPointInRect(pointer, notchTrigger(screen));
                break;
            }
        }
        if (inside || self.adjustingVolume) {
            self.menuEntryDeadline = 0;
            self.leftAt = 0;
            return;
        }
        if (now < self.menuEntryDeadline) return;
        if (self.leftAt == 0) self.leftAt = now;
        if (now - self.leftAt >= closeDelay) [self hidePanel];
        return;
    }

    for (NSScreen *screen in NSScreen.screens) {
        if (!NSPointInRect(pointer, notchTrigger(screen))) continue;
        NSNumber *identifier = screenID(screen);
        if (![identifier isEqual:self.hoverScreenID]) {
            self.hoverScreenID = identifier;
            self.enteredAt = now;
        } else if (now - self.enteredAt >= hoverDelay) {
            [self showPanelOnScreen:screen];
        }
        return;
    }
    self.hoverScreenID = nil;
}

- (void)layoutPanelOnScreen:(NSScreen *)screen {
    NSRect frame = screen.frame;
    NSRect trigger = notchTrigger(screen);
    CGFloat top = NSIsEmptyRect(trigger) ? NSMaxY(screen.visibleFrame) - 6 :
        NSMaxY(frame) - screen.safeAreaInsets.top - 6;
    CGFloat center = NSIsEmptyRect(trigger) ? NSMidX(frame) : NSMidX(trigger);
    CGFloat width = MIN(panelWidth, NSWidth(frame) - 16);
    CGFloat height = MIN(self.contentHeight, MAX(1, top - NSMinY(screen.visibleFrame) - 8));
    CGFloat x = MAX(NSMinX(frame) + 8, MIN(center - width / 2, NSMaxX(frame) - width - 8));
    [self.panel setFrame:NSMakeRect(round(x), round(top) - height, width, height)
        display:self.panel.visible];
}

- (void)showPanelOnScreen:(NSScreen *)screen {
    self.visibleScreenID = screenID(screen);
    self.menuEntryDeadline = 0;
    self.leftAt = 0;
    [self layoutPanelOnScreen:screen];
    [self.volume refresh];
    [self.panel orderFrontRegardless];
    if (self.ready) [self.webView evaluateJavaScript:@"window.setPulseVisible(true)" completionHandler:nil];
}

- (void)hidePanel {
    self.hoverScreenID = nil;
    self.visibleScreenID = nil;
    self.menuEntryDeadline = 0;
    self.leftAt = 0;
    if (!self.panel.visible) return;
    [self.panel orderOut:nil];
    if (self.ready) [self.webView evaluateJavaScript:@"window.setPulseVisible(false)" completionHandler:nil];
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
        decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    (void)webView;
    decide([action.request.URL isEqual:self.panelURL] ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self hidePanel];
    self.ready = NO;
    [webView loadFileURL:self.panelURL allowingReadAccessToURL:self.panelURL.URLByDeletingLastPathComponent];
}

- (void)runTask:(NSURL *)executable arguments:(NSArray<NSString *> *)arguments timeout:(NSTimeInterval)timeout
        reply:(void (^)(id, NSString *))reply {
    if (!executable) {
        reply(nil, @"Missing bundled helper");
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSTask *task = [[NSTask alloc] init];
        NSPipe *pipe = [NSPipe pipe];
        task.executableURL = executable;
        task.arguments = arguments;
        task.standardOutput = pipe;
        task.standardError = NSFileHandle.fileHandleWithNullDevice;
        NSError *error = nil;
        if (![task launchAndReturnError:&error]) {
            dispatch_async(dispatch_get_main_queue(), ^{ reply(nil, error.localizedDescription); });
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)),
            dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                if (task.running) [task terminate];
            });
        NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
        [task waitUntilExit];
        NSString *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (task.terminationStatus == 0 && output) reply(output, nil);
            else reply(nil, @"The helper could not finish");
        });
    });
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message
        replyHandler:(void (^)(id, NSString *))reply {
    (void)controller;
    if (!message.frameInfo.mainFrame || ![message.frameInfo.request.URL isEqual:self.panelURL] ||
        ![message.body isKindOfClass:NSDictionary.class]) {
        reply(nil, @"Unsupported message");
        return;
    }
    NSDictionary *body = message.body;
    NSString *operation = body[@"op"];
    if ([operation isEqual:@"size"] && [body[@"height"] isKindOfClass:NSNumber.class]) {
        double height = [body[@"height"] doubleValue];
        if (!isfinite(height) || height <= 0) {
            reply(nil, @"Invalid panel size");
            return;
        }
        self.contentHeight = MIN(1800, height);
        BOOL firstSize = !self.ready;
        self.ready = YES;
        for (NSScreen *screen in NSScreen.screens) {
            if ([screenID(screen) isEqual:self.visibleScreenID]) [self layoutPanelOnScreen:screen];
        }
        reply(@YES, nil);
        if (firstSize && self.panel.visible) {
            [self.webView evaluateJavaScript:@"window.setPulseVisible(true)" completionHandler:nil];
        }
        return;
    }
    if ([operation isEqual:@"hide"]) {
        [self hidePanel];
        reply(@YES, nil);
        return;
    }
    if ([operation isEqual:@"activityMonitor"]) {
        [self openApplication:@"com.apple.ActivityMonitor" dismissPanel:YES reply:reply];
        return;
    }
    if ([operation isEqual:@"metrics"]) {
        [self runTask:[NSBundle.mainBundle URLForAuxiliaryExecutable:@"metrics"] arguments:@[] timeout:5 reply:reply];
        return;
    }
    if ([operation isEqual:@"music"]) {
        NSString *action = body[@"action"];
        NSString *player = body[@"player"];
        if (![action isKindOfClass:NSString.class] ||
            ![@[@"status", @"open", @"authorize", @"previous", @"toggle", @"next"] containsObject:action]) {
            reply(nil, @"Unsupported music action");
            return;
        }
        if ([action isEqual:@"authorize"]) {
            if (![player isEqual:PulseQQ]) {
                reply(nil, @"Expected QQ Music");
                return;
            }
            [self openQQSettings:nil];
            reply(@YES, nil);
            return;
        }
        // The transport buttons always target the app shown at click time.
        // A new status poll is the only place automatic switching happens.
        if (![action isEqual:@"status"] && ![player isEqual:PulseQQ] && ![player isEqual:PulseApple]) {
            reply(nil, @"No player selected");
            return;
        }
        if ([action isEqual:@"open"]) {
            [self openApplication:player dismissPanel:YES reply:reply];
            return;
        }
        [self requestMusic:action player:player reply:reply];
        return;
    }
    reply(nil, @"Unsupported message");
}

- (pid_t)playerPID:(NSString *)identifier {
    return [NSRunningApplication runningApplicationsWithBundleIdentifier:identifier].firstObject.processIdentifier;
}

- (void)requestMusic:(NSString *)action player:(NSString *)player reply:(void (^)(id, NSString *))reply {
    NSString *preference = self.preferredPlayer;
    NSString *launch = self.defaultPlayer;
    NSString *recent = self.recentPlayer;
    pid_t qq = [self playerPID:PulseQQ];
    pid_t apple = [self playerPID:PulseApple];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *qqRoute = qq ? PulseAudioRoute(qq) : nil;
        NSDictionary *appleRoute = apple ? PulseAudioRoute(apple) : nil;
        BOOL qqPlaying = [qqRoute[@"source"] isEqual:@"music"];
        BOOL applePlaying = [appleRoute[@"source"] isEqual:@"music"];
        NSString *target = [action isEqual:@"status"] ?
            PulseSelectPlayer(preference, recent, launch, qq > 0, apple > 0, qqPlaying, applePlaying) : player;
        BOOL isQQ = [target isEqual:PulseQQ];
        NSDictionary *route = (isQQ ? qqRoute : appleRoute) ?: PulseAudioRoute(0);
        NSDictionary *qqData = isQQ ? PulseQQPlayer(qq, action, qqPlaying) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            void (^finish)(NSDictionary *) = ^(NSDictionary *info) {
                if (![preference isEqual:self.preferredPlayer] || ![launch isEqual:self.defaultPlayer]) {
                    [self requestMusic:@"status" player:nil reply:reply];
                    return;
                }
                NSMutableDictionary *snapshot = [info mutableCopy] ?: [@{@"status":@"unavailable"} mutableCopy];
                snapshot[@"player"] = target;
                snapshot[@"route"] = route;
                __weak PulseHost *weakHost = self;
                PulsePrepareArtwork(snapshot, isQQ ? qq : apple, ^(NSString *token, NSString *image) {
                    PulseHost *host = weakHost;
                    if (!host.ready || !host.panel.visible) return;
                    [host.webView callAsyncJavaScript:@"window.applyPulseCover(token, image)"
                        arguments:@{@"token":token, @"image":image} inFrame:nil
                        inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
                });
                [snapshot removeObjectForKey:@"albumMID"];
                if (![target isEqual:self.recentPlayer] &&
                    ([snapshot[@"status"] isEqual:@"playing"] || [snapshot[@"active"] boolValue])) {
                    self.recentPlayer = target;
                    [NSUserDefaults.standardUserDefaults setObject:target forKey:@"recentPlayer"];
                }
                reply(snapshot, nil);
            };
            if (isQQ) {
                finish(qqData);
            } else if (!apple) {
                finish(@{@"status":@"closed"});
            } else {
                NSString *script = [NSBundle.mainBundle pathForResource:@"music" ofType:@"jxa"];
                if (!script) { finish(nil); return; }
                [self runTask:[NSURL fileURLWithPath:@"/usr/bin/osascript"]
                    arguments:@[@"-l", @"JavaScript", script, action] timeout:45
                    reply:^(NSString *output, NSString *error) {
                        NSData *data = [output dataUsingEncoding:NSUTF8StringEncoding];
                        id result = !error && data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
                        finish([result isKindOfClass:NSDictionary.class] ? result : nil);
                    }];
            }
        });
    });
}

- (void)openApplication:(NSString *)identifier dismissPanel:(BOOL)dismiss reply:(void (^)(id, NSString *))reply {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSURL *url = playerURL(identifier);
    if (!url) {
        reply(nil, @"System application not found");
        return;
    }
    [workspace openApplicationAtURL:url configuration:NSWorkspaceOpenConfiguration.configuration
        completionHandler:^(NSRunningApplication *application, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!application) {
                    reply(nil, error.localizedDescription ?: @"Could not open the application");
                    return;
                }
                reply(@"", nil);
                if (dismiss) [self hidePanel];
            });
        }];
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        // The workspace build and installed copy must not both control audio.
        NSString *identifier = NSBundle.mainBundle.bundleIdentifier;
        if (identifier.length) {
            for (NSRunningApplication *other in [NSRunningApplication runningApplicationsWithBundleIdentifier:identifier]) {
                if (other.processIdentifier != NSProcessInfo.processInfo.processIdentifier && !other.terminated) return 0;
            }
        }
        [application setActivationPolicy:NSApplicationActivationPolicyAccessory];
        PulseHost *host = [[PulseHost alloc] init];
        application.delegate = host;
        [application run];
    }
    return 0;
}
