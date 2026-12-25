// Run as a separate test app with its own bundle ID. Mock both music apps,
// app launches, permissions and audio devices. Never send real playback commands.
#import "../players.m"
#import <assert.h>

static NSMutableArray *received;
static BOOL paused;
static BOOL needsPermission;
static NSString *fixture;
static BOOL switched;

static NSDictionary *fakeQQ(pid_t pid, NSString *action, BOOL active) {
    (void)active;
    if (!pid) return @{@"status":@"closed"};
    if (needsPermission) return @{@"status":@"playing", @"active":@YES, @"needsAccess":@YES,
                                  @"title":@"后台曲目", @"artist":@"歌手", @"artwork":fixture};
    if (![action isEqual:@"status"]) [received addObject:action];
    if ([action isEqual:@"toggle"]) paused = !paused;
    if ([action isEqual:@"previous"]) switched = YES;
    return @{@"status":paused ? @"paused" : @"playing", @"title":switched ? @"另一首" : @"测试 - 标题",
             @"artID":switched ? @"new" : @"first", @"artwork":switched ? @"" : fixture,
             @"artist":@"测试歌手", @"canNext":@YES, @"canToggle":@YES, @"canPrevious":@YES};
}
static BOOL fakeRequest(BOOL prompt) {
    if (prompt) [received addObject:@"authorize"];
    return NO;
}

#define PulseQQPlayer fakeQQ
#define PulseQQAccess fakeRequest
#define main productionMain
#import "../main.m"
#undef main
#define PANEL_CHECK
#import "volume.m"

@interface MusicTest : PulseHost
@property NSUInteger step;
@property NSArray<NSString *> *checks;
@property BOOL failSettings;
@property BOOL bothClosed;
@end

@implementation MusicTest
- (pid_t)playerPID:(NSString *)identifier {
    return !self.bothClosed && [identifier isEqual:PulseQQ] ? 1234 : 0;
}
- (void)chooseLaunchPlayer:(NSInteger)index {
    NSUInteger count = received.count;
    [self.defaultPlayerMenu performActionForItemAtIndex:index];
    [self menuNeedsUpdate:self.statusItem.menu];
    NSMenuItem *choice = [self.defaultPlayerMenu itemAtIndex:index];
    assert(choice.state == NSControlStateValueOn);
    assert([self.preferredPlayer isEqual:@"auto"]);
    assert([self.sourceMenu itemAtIndex:0].state == NSControlStateValueOn);
    assert([[NSUserDefaults.standardUserDefaults stringForKey:@"defaultPlayer"] isEqual:choice.representedObject]);
    assert(count == received.count);
    [self showPanelOnScreen:NSScreen.screens.firstObject];
}
- (BOOL)openPrivacyPane:(NSURL *)url {
    assert([url.absoluteString isEqual:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]);
    assert([received.lastObject isEqual:@"authorize"]);
    [received addObject:@"openSettings"];
    if (self.failSettings) return NO;
    return getenv("PULSE_TEST_SHOW_SETTINGS") ? [super openPrivacyPane:url] : YES;
}
- (void)showQQSettingsHelp { [received addObject:@"manualHelp"]; }
- (void)openApplication:(NSString *)identifier dismissPanel:(BOOL)dismiss reply:(void (^)(id, NSString *))reply {
    (void)dismiss;
    [received addObject:identifier];
    reply(@"",nil);
}
- (void)runTask:(NSURL *)executable arguments:(NSArray<NSString *> *)arguments timeout:(NSTimeInterval)timeout
        reply:(void (^)(id, NSString *))reply {
    (void)timeout;
    if ([executable.lastPathComponent isEqual:@"osascript"]) {
        assert([arguments.lastObject isEqual:@"status"]);
        reply(@"{\"status\":\"closed\"}",nil);
    } else reply(@"{}",nil);
}
- (void)check {
    if (!self.ready) { [self performSelector:@selector(check) withObject:nil afterDelay:.05]; return; }
    NSString *script = [NSString stringWithFormat:
        @"(()=>{const el=s=>document.querySelector(s), click=s=>{let b=el(s);"
        "if(!b || b.disabled) return false; b.click(); return true};"
        "return !actionPending && !musicPoll && (%@)})()",self.checks[self.step]];
    [self.webView evaluateJavaScript:script completionHandler:^(id value,NSError *error) {
        if (error || ![value boolValue]) {
            NSLog(@"step %lu: %@ (%@)",self.step,self.checks[self.step],error);
            exit(1);
        }
        [self performSelector:@selector(advance) withObject:nil afterDelay:.1];
    }];
}
- (void)advance {
    if (++self.step == 5) {
        assert(([received isEqual:@[@"previous",@"toggle",@"toggle",@"next",PulseQQ]]));
        puts("PASS QQ title, singer, device, cover, late image rejection, previous, pause, resume and next");
        needsPermission = YES;
        [self hidePanel];
        [self showPanelOnScreen:NSScreen.screens.firstObject];
    } else if (self.step == 6) {
        assert([received.lastObject isEqual:@"openSettings"]);
        assert(!self.panel.visible);
        puts("PASS denied trust still opens the intended settings pane");
        self.failSettings = YES;
        [self.sourceMenu performActionForItemAtIndex:self.sourceMenu.numberOfItems-1];
        assert([received.lastObject isEqual:@"manualHelp"]);
        assert([self.preferredPlayer isEqual:PulseQQ]);
        puts("PASS menu shortcut and settings failure instructions without changing source");
        [self selectPlayer:[self.sourceMenu itemAtIndex:2]];
        [self showPanelOnScreen:NSScreen.screens.firstObject];
    } else if (self.step == 7) {
        assert([received.lastObject isEqual:PulseApple]);
        [self.webView evaluateJavaScript:@"dispatch({type:'music',data:{player:'com.apple.Music',status:'playing',"
            "title:'Apple fixture',artist:'Test',artID:'apple'}});window.applyPulseCover('apple',window.testArt)"
            completionHandler:nil];
    } else if (self.step == 8) {
        assert(self.volumeSlider && !writes);
        puts("PASS Apple Music selection, cover, icon routing and volume unchanged");
        self.bothClosed = YES;
        self.recentPlayer = PulseApple;
        [self.sourceMenu performActionForItemAtIndex:0];
        [self chooseLaunchPlayer:1];
    } else if (self.step == 9) {
        assert([received.lastObject isEqual:PulseQQ]);
        self.recentPlayer = PulseQQ;
        [self chooseLaunchPlayer:2];
    } else if (self.step == 10) {
        assert([received.lastObject isEqual:PulseApple]);
        [self chooseLaunchPlayer:0];
    } else if (self.step == self.checks.count) {
        assert([received.lastObject isEqual:PulseQQ]);
        [self.defaultPlayerMenu performActionForItemAtIndex:1];
        puts("PASS closed-player icon, launch buttons, last played, independent menu checks and saved choice");
        [NSApp terminate:nil];
        return;
    }
    [self performSelector:@selector(check) withObject:nil afterDelay:.20];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [super applicationDidFinishLaunching:note];
    [self.pointerTimer invalidate];
    self.panel.alphaValue = 0;
    self.panel.ignoresMouseEvents = YES;
    self.statusItem.visible = NO;
    assert([NSBundle.mainBundle.bundleIdentifier hasSuffix:@".check.music"]);
    assert([self.statusItem.menu itemWithTitle:@"默认播放器"].submenu == self.defaultPlayerMenu);
    NSMenuItem *shadeItem = [self.statusItem.menu itemWithTitle:@"降低背景透明度"];
    assert(shadeItem && self.shade.superview == self.webView.superview);
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--check-restart"]) {
        [self menuNeedsUpdate:self.statusItem.menu];
        assert(!self.shade.hidden && shadeItem.state == NSControlStateValueOn);
        [self.statusItem.menu performActionForItemAtIndex:[self.statusItem.menu indexOfItem:shadeItem]];
        assert(self.shade.hidden && shadeItem.state == NSControlStateValueOff);
        puts("PASS background preference restored after relaunch and toggled off");
        assert([self.defaultPlayer isEqual:PulseQQ] && [self.preferredPlayer isEqual:@"auto"]);
        assert([self.defaultPlayerMenu itemAtIndex:1].state == NSControlStateValueOn);
        puts("PASS default player and auto source restored after relaunch");
        dispatch_async(dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
        return;
    }
    if (!self.shade.hidden) [self.statusItem.menu performActionForItemAtIndex:[self.statusItem.menu indexOfItem:shadeItem]];
    [self.statusItem.menu performActionForItemAtIndex:[self.statusItem.menu indexOfItem:shadeItem]];
    assert(!self.shade.hidden && shadeItem.state == NSControlStateValueOn);
    assert([NSUserDefaults.standardUserDefaults boolForKey:reduceTransparencyKey]);
    assert(![self.shade hitTest:NSMakePoint(100,100)]);
    puts("PASS background toggle and hit testing");
    received = [NSMutableArray array];
    NSString *png = imageURL([NSWorkspace.sharedWorkspace iconForFile:@"/System/Applications/Music.app"],72);
    NSString *base64 = [[png componentsSeparatedByString:@","] lastObject];
    fixture = PulseThumbnail([[NSData alloc] initWithBase64EncodedString:base64 options:NSDataBase64DecodingIgnoreUnknownCharacters]);
    assert(fixture.length);
    [self selectPlayer:[self.sourceMenu itemAtIndex:1]];
    [self showPanelOnScreen:NSScreen.screens.firstObject];
    self.checks = @[
        (@"el('.dp-player').dataset.player==='qq' && el('.dp-cover').title==='打开 QQ 音乐' && "
         "el('.dp-track').textContent==='测试 - 标题' && el('.dp-artist').textContent==='测试歌手' && "
         "el('.dp-output').textContent.includes('AirPods') && el('.dp-cover img').naturalWidth===144 && "
         "(window.testArt=el('.dp-cover img').src) && click('[title=上一首]')"),
        (@"el('.dp-track').textContent==='另一首' && (window.applyPulseCover('first',window.testArt),"
         "!el('.dp-cover img')) && click('[title=暂停]')"),
        @"(window.applyPulseCover('new',window.testArt),!!el('.dp-cover img')) && click('[title=播放]')",
        @"el('.dp-primary').title==='暂停' && click('[title=下一首]')",
        @"click('.dp-cover')",
        @"el('.dp-track').textContent==='后台曲目' && el('.dp-cover img').naturalWidth===144 && click('[title=打开设置]')",
        @"el('.dp-player').dataset.player==='apple' && !el('.dp-cover img') && click('.dp-cover')",
        @"el('.dp-cover img').naturalWidth===144 && el('.dp-cover').title==='打开 Apple Music'",
        @"el('.dp-player').dataset.player==='qq' && el('.dp-cover').title==='打开 QQ 音乐' && click('.dp-cover')",
        @"el('.dp-player').dataset.player==='apple' && el('.dp-cover').title==='打开 Apple Music' && click('.dp-text-button')",
        @"el('.dp-player').dataset.player==='qq' && el('.dp-text-button').title==='打开 QQ 音乐' && click('.dp-text-button')"
    ];
    [self performSelector:@selector(check) withObject:nil afterDelay:.7];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC),dispatch_get_main_queue(),^{ exit(2); });
}
@end

int main(void) {
    @autoreleasepool {
        assert([PulseSelectPlayer(@"auto",PulseApple,@"recent",YES,YES,YES,NO) isEqual:PulseQQ]);
        assert([PulseSelectPlayer(@"auto",PulseQQ,@"recent",YES,YES,NO,YES) isEqual:PulseApple]);
        assert([PulseSelectPlayer(PulseQQ,PulseApple,@"recent",NO,YES,NO,YES) isEqual:PulseQQ]);
        assert([PulseSelectPlayer(PulseApple,nil,@"recent",YES,NO,YES,NO) isEqual:PulseApple]);
        assert([PulseSelectPlayer(@"auto",PulseApple,@"recent",YES,NO,NO,NO) isEqual:PulseQQ]);
        assert([PulseSelectPlayer(@"auto",PulseQQ,@"recent",YES,YES,NO,NO) isEqual:PulseQQ]);
        assert([PulseSelectPlayer(@"auto",nil,@"recent",NO,NO,NO,NO) isEqual:PulseApple]);
        assert([PulseSelectPlayer(@"auto",PulseApple,PulseQQ,NO,NO,NO,NO) isEqual:PulseQQ]);
        assert([PulseSelectPlayer(@"auto",PulseQQ,PulseApple,NO,NO,NO,NO) isEqual:PulseApple]);
        assert([PulseSelectPlayer(@"auto",PulseQQ,@"recent",NO,NO,NO,NO) isEqual:PulseQQ]);
        assert([PulseSelectPlayer(@"auto",PulseQQ,PulseQQ,NO,YES,NO,NO) isEqual:PulseApple]);
        assert([PulseSelectPlayer(@"auto",PulseQQ,PulseQQ,YES,YES,NO,YES) isEqual:PulseApple]);
        assert([PulseSelectPlayer(@"auto",PulseApple,PulseApple,YES,YES,YES,NO) isEqual:PulseQQ]);
        assert([PulseSelectPlayer(PulseApple,PulseQQ,PulseQQ,YES,YES,YES,NO) isEqual:PulseApple]);
        NSDictionary *track = parseTrack(@" 歌曲名：测试 - 标题 - 歌手名：甲、乙 ");
        assert([track[@"title"] isEqual:@"测试 - 标题"] && [track[@"artist"] isEqual:@"甲、乙"]);
        assert(!parseTrack(@"无关文本"));
        assert([buttonAction(@"暂停播放") isEqual:@"toggle"] && [buttonAction(@"播放") isEqual:@"toggle"]);
        assert([buttonAction(@"下一首") isEqual:@"next"] && [buttonAction(@"上一首") isEqual:@"previous"]);
        puts("PASS playback source selection, label parsing and command mapping");
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        MusicTest *host = [MusicTest new];
        app.delegate = host;
        [app run];
    }
    return 0;
}
