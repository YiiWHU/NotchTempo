#import "players.h"
#import "metadata.h"
#import <ApplicationServices/ApplicationServices.h>
#import <AppKit/NSRunningApplication.h>
#import <dlfcn.h>

NSString *const PulseQQ = @"com.tencent.QQMusicMac";
NSString *const PulseApple = @"com.apple.Music";

NSString *PulseSelectPlayer(NSString *preference, NSString *recent, NSString *launch,
                            BOOL qqRunning, BOOL appleRunning, BOOL qqOutput, BOOL appleOutput) {
    if (!qqRunning && !appleRunning) {
        if ([launch isEqual:PulseQQ] || [launch isEqual:PulseApple]) return launch;
        return [recent isEqual:PulseQQ] ? PulseQQ : PulseApple;
    }
    if ([preference isEqual:PulseQQ] || [preference isEqual:PulseApple]) return preference;
    if (qqOutput != appleOutput) return qqOutput ? PulseQQ : PulseApple;
    if (qqRunning != appleRunning) return qqRunning ? PulseQQ : PulseApple;
    if ([recent isEqual:PulseQQ] || [recent isEqual:PulseApple]) return recent;
    return qqRunning ? PulseQQ : PulseApple;
}

BOOL PulseQQAccess(BOOL prompt) {
    NSMutableDictionary *options = [@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @(prompt)} mutableCopy];
    // The installed 27.2 SDK predates the public target option added in 27.3.
    // Resolve it at runtime so older releases keep their original AX behavior.
    if (@available(macOS 27.3, *)) {
        static NSString *targetKey;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            CFStringRef *key = dlsym(RTLD_DEFAULT, "kAXTrustedCheckOptionTargetBundleIdentifier");
            if (key) targetKey = (__bridge NSString *)*key;
        });
        if (targetKey) options[targetKey] = PulseQQ;
    }
    return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}

static id attribute(id element, CFStringRef key) {
    if (!element) return nil;
    CFTypeRef value = NULL;
    if (AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, key, &value) != kAXErrorSuccess)
        return nil;
    return CFBridgingRelease(value);
}

static NSString *label(id element) {
    for (NSString *key in @[@"AXTitle", @"AXDescription", @"AXValue", @"AXHelp"]) {
        id value = attribute(element, (__bridge CFStringRef)key);
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
    }
    return @"";
}

static NSArray *children(id element) {
    id array = attribute(element, kAXChildrenAttribute);
    return [array isKindOfClass:NSArray.class] ? array : @[];
}

static NSDictionary *parseTrack(NSString *text) {
    // QQ Music 11 exposes a single accessible label for the song and singer.
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern = [NSRegularExpression regularExpressionWithPattern:
            @"^\\s*(?:歌曲名|歌名|歌曲名称)\\s*[:：]\\s*(.+?)\\s*[-–—]\\s*(?:歌手名|歌手|歌手名称)\\s*[:：]\\s*(.*?)\\s*$"
            options:0 error:NULL];
    });
    NSTextCheckingResult *match = [pattern firstMatchInString:text options:0 range:NSMakeRange(0,text.length)];
    if (!match) return nil;
    return @{@"title":[text substringWithRange:[match rangeAtIndex:1]],
             @"artist":[text substringWithRange:[match rangeAtIndex:2]]};
}

static NSString *buttonAction(NSString *text) {
    if ([text isEqual:@"上一首"] || [text isEqual:@"上一曲"]) return @"previous";
    if ([text isEqual:@"下一首"] || [text isEqual:@"下一曲"]) return @"next";
    if ([@[@"暂停播放", @"暂停", @"播放", @"开始播放", @"继续播放", @"播放/暂停"] containsObject:text])
        return @"toggle";
    return nil;
}

static BOOL canPress(id element) {
    if (!element) return NO;
    id enabled = attribute(element, kAXEnabledAttribute);
    if (enabled && ![enabled boolValue]) return NO;
    CFArrayRef actions = NULL;
    if (AXUIElementCopyActionNames((__bridge AXUIElementRef)element, &actions) != kAXErrorSuccess)
        return NO;
    return [(NSArray *)CFBridgingRelease(actions) containsObject:(__bridge NSString *)kAXPressAction];
}

// Only inspect the native transport bar and Playback menu. The menu can
// outlive the window, in which case it has actions but no song label.
static NSDictionary *transport(id app) {
    NSMutableDictionary *controls = [NSMutableDictionary dictionary];
    NSMutableOrderedSet *windows = [NSMutableOrderedSet orderedSet];
    id main = attribute(app, kAXMainWindowAttribute) ?: attribute(app, kAXFocusedWindowAttribute);
    if (main) [windows addObject:main];
    [windows addObjectsFromArray:attribute(app, kAXWindowsAttribute) ?: @[]];
    for (id window in windows) {
        for (id group in children(window)) {
            if (![[label(group) stringByReplacingOccurrencesOfString:@" " withString:@""] isEqual:@"播放控制栏"]) continue;
            for (id item in children(group)) {
                // QQMusic 11.12 exposes these native controls as AXUnknown.
                // The description is stable even when the window list is empty.
                NSString *text = label(item);
                NSDictionary *track = parseTrack(text);
                if (track) controls[@"track"] = track;
                NSString *action = buttonAction(text);
                if (action) controls[action] = item;
                if ([action isEqual:@"toggle"]) controls[@"toggleLabel"] = text;
            }
            if (controls[@"toggle"]) break;
        }
        if (controls[@"toggle"]) break;
    }
    // Prefer the standard menu actions for control, including while minimized.
    for (id group in children(attribute(app, kAXMenuBarAttribute))) {
        if (![label(group) isEqual:@"播放控制"]) continue;
        for (id menu in children(group)) {
            for (id item in children(menu)) {
                NSString *action = buttonAction(label(item));
                if (action && canPress(item)) controls[action] = item;
            }
        }
        break;
    }
    return controls;
}

NSDictionary *PulseQQPlayer(pid_t pid, NSString *action, BOOL producingAudio) {
    NSRunningApplication *player = pid > 0 ? [NSRunningApplication runningApplicationWithProcessIdentifier:pid] : nil;
    if (![player.bundleIdentifier isEqual:PulseQQ])
        return @{@"status":@"closed"};
    if (!PulseQQAccess(NO)) {
        // Playback metadata and permission to operate the app are independent.
        // Never send an AX message here. Reuse only a readable current-session
        // row while Core Audio confirms QQ Music itself is producing audio.
        NSDictionary *now = producingAudio ? PulseQQMetadata(PulseQQDatabase(),nil,player.launchDate) : nil;
        NSMutableDictionary *status = [NSMutableDictionary dictionaryWithDictionary:now ?: @{}];
        status[@"status"] = now ? @"playing" : @"permission";
        status[@"needsAccess"] = @YES;
        status[@"active"] = @(producingAudio);
        return status;
    }
    AXUIElementRef ref = AXUIElementCreateApplication(pid);
    AXUIElementSetMessagingTimeout(ref, 0.35);
    id app = CFBridgingRelease(ref);
    NSDictionary *controls = transport(app);
    if (![action isEqual:@"status"]) {
        if (![@[@"toggle", @"previous", @"next"] containsObject:action]) return @{@"status":@"unavailable"};
        id target = controls[action];
        // Send exactly one targeted press. Never send a global media key,
        // including when a response times out or the source changes.
        if (!canPress(target) || AXUIElementPerformAction((__bridge AXUIElementRef)target, kAXPressAction) != kAXErrorSuccess)
            return @{@"status":@"qqUnavailable"};
        [NSThread sleepForTimeInterval:0.25];
        controls = transport(app);
    }
    if (!controls[@"toggle"]) return @{@"status":@"qqUnavailable"};
    NSString *toggle = controls[@"toggleLabel"] ?: label(controls[@"toggle"]);
    BOOL playing = [toggle isEqual:@"播放/暂停"] ? producingAudio : [toggle hasPrefix:@"暂停"];
    NSDictionary *track = PulseQQMetadata(PulseQQDatabase(),controls[@"track"],player.launchDate);
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary:track ?: @{}];
    result[@"status"] = playing ? @"playing" : (result[@"title"] ? @"paused" : @"stopped");
    result[@"canToggle"] = @(canPress(controls[@"toggle"]));
    result[@"canNext"] = @(canPress(controls[@"next"]));
    result[@"canPrevious"] = @(canPress(controls[@"previous"]));
    return result;
}
