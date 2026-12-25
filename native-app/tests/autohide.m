// Run inside a test copy of NotchTempo.app with the mock audio HAL from volume.m.
// Exercise real NSPanel visibility and a running timer without moving the cursor.
#define main productionMain
#import "../main.m"
#undef main
#define PANEL_CHECK
#import "volume.m"

@interface HideTest : PulseHost
@property BOOL buttonHeld;
@property NSPoint testPointer;
@end

@implementation HideTest
- (pid_t)playerPID:(NSString *)identifier {
    (void)identifier;
    return 0;
}
- (BOOL)primaryButtonDown { return self.buttonHeld; }
- (void)checkPointer:(NSTimer *)timer {
    (void)timer;
    [self checkPointerAt:self.testPointer time:NSProcessInfo.processInfo.systemUptime];
}
- (void)runTask:(NSURL *)executable arguments:(NSArray<NSString *> *)arguments timeout:(NSTimeInterval)timeout
        reply:(void (^)(id, NSString *))reply {
    (void)arguments; (void)timeout;
    reply([executable.lastPathComponent isEqual:@"osascript"] ? @"{\"status\":\"closed\"}" : @"{}", nil);
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [super applicationDidFinishLaunching:note];
    assert(self.headphones.hasSavedDevice && self.connectButton.hidden);
    CGFloat width = self.volumeSlider.frame.size.width;
    route = 10;
    [self.volume refresh];
    assert(!self.connectButton.hidden && self.connectButton.enabled && self.volume.percent == 0);
    assert([self.connectButton.title isEqual:@"连接耳机"] && [self.connectButton.toolTip containsString:@"AirPods"]);
    assert(NSMaxX(self.volumeLabel.frame) < NSMinX(self.connectButton.frame));
    assert(NSMaxX(self.volumeSlider.frame) < NSMinX(self.volumeLabel.frame));
    assert(NSWidth(self.volumeSlider.frame)>130 && self.connectButton.fittingSize.width<=NSWidth(self.connectButton.frame));
    route = 20;
    [self.volume refresh];
    assert(self.connectButton.hidden && self.volume.percent == 25 && self.volumeSlider.frame.size.width == width);
    puts("PASS native reconnect button layout, visibility, remembered headset, 0 and 25 percent");
    NSScreen *screen = NSScreen.screens.firstObject;
    for (NSScreen *candidate in NSScreen.screens) {
        if (!NSIsEmptyRect(notchTrigger(candidate))) { screen = candidate; break; }
    }
    NSPoint outside = NSMakePoint(NSMidX(screen.frame), NSMinY(screen.frame) + 5);
    self.testPointer = outside;
    NSRect trigger = notchTrigger(screen);
    if (!NSIsEmptyRect(trigger)) {
        NSPoint notch = NSMakePoint(NSMidX(trigger), NSMinY(trigger)+6);
        [self checkPointerAt:notch time:10];
        [self checkPointerAt:notch time:10.15];
        assert(self.panel.visible);
        [self checkPointerAt:notch time:10.5];
        assert(self.panel.visible);
        puts("PASS notch hover");
    } else [self showPanelOnScreen:screen];

    NSPoint inside = NSMakePoint(NSMidX(self.panel.frame), NSMidY(self.panel.frame));
    [self checkPointerAt:outside time:11];
    [self checkPointerAt:outside time:11.20];
    assert(self.panel.visible);
    [self checkPointerAt:inside time:11.21];
    [self checkPointerAt:outside time:11.4];
    assert(self.panel.visible);
    [self checkPointerAt:outside time:11.7];
    assert(!self.panel.visible);
    puts("PASS brief exit, return, subsequent exit");

    [self showPanelOnScreen:screen];
    self.volumeSlider.highlighted = YES;
    self.buttonHeld = YES;
    [self checkPointerAt:outside time:12];
    [self checkPointerAt:outside time:13];
    assert(self.panel.visible);
    self.buttonHeld = NO;
    [self checkPointerAt:outside time:13.1];
    [self checkPointerAt:outside time:13.4];
    assert(!self.panel.visible);
    puts("PASS drag outside stays open, release closes despite retained highlight");

    [self toggleFromMenu:nil];
    NSTimeInterval deadline = self.menuEntryDeadline;
    [self checkPointerAt:outside time:deadline - .1];
    assert(self.panel.visible);
    [self checkPointerAt:outside time:deadline + .1];
    [self checkPointerAt:outside time:deadline + .4];
    assert(!self.panel.visible);
    [self toggleFromMenu:nil];
    deadline = self.menuEntryDeadline;
    inside = NSMakePoint(NSMidX(self.panel.frame), NSMidY(self.panel.frame));
    [self checkPointerAt:inside time:deadline - 1.4];
    [self checkPointerAt:outside time:deadline - 1.3];
    [self checkPointerAt:outside time:deadline - 1];
    assert(!self.panel.visible);
    puts("PASS menu grace expires and entry cancels grace");

    [self showPanelOnScreen:screen];
    self.volumeSlider.highlighted = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        assert(self.pointerTimer.valid && !self.panel.visible);
        puts("PASS live timer automatically dismissed window");
        [NSApp terminate:nil];
    });
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        HideTest *host = [HideTest new];
        app.delegate = host;
        [app run];
    }
    return 0;
}
