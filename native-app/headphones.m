#import "headphones.h"
#import "audio.h"
#import <AppKit/AppKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <IOBluetooth/IOBluetooth.h>

static NSString *const savedKey = @"lastBluetoothHeadphones";

// Core Audio uses "AA-BB-CC-DD-EE-FF:output". IOBluetooth can use either separator.
static NSString *deviceAddress(NSString *value) {
    if (value.length < 17) return nil;
    NSString *address = [[[value substringToIndex:17] uppercaseString] stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEF"].invertedSet;
    NSArray *parts = [address componentsSeparatedByString:@"-"];
    if (parts.count != 6) return nil;
    for (NSString *part in parts)
        if (part.length != 2 || [part rangeOfCharacterFromSet:invalid].location != NSNotFound) return nil;
    return address;
}

static BOOL isHeadset(IOBluetoothDevice *device) {
    if (device.deviceClassMajor != kBluetoothDeviceClassMajorAudio) return NO;
    return device.deviceClassMinor == kBluetoothDeviceClassMinorAudioHeadphones ||
           device.deviceClassMinor == kBluetoothDeviceClassMinorAudioHeadset ||
           device.deviceClassMinor == kBluetoothDeviceClassMinorAudioHandsFree;
}

static IOBluetoothDevice *pairedTarget(NSDictionary *last, NSArray<IOBluetoothDevice *> *paired) {
    IOBluetoothDevice *best = nil;
    NSUInteger names = 0;
    for (IOBluetoothDevice *device in paired) {
        NSString *address = deviceAddress(device.addressString);
        if (!address || !device.isPaired) continue;
        if ([last[@"address"] length]) {
            if ([address isEqual:last[@"address"]]) return device;
            continue; // Never substitute another device for a missing remembered pair.
        }
        if (!isHeadset(device)) continue;
        if ([last[@"name"] length]) {
            if ([device.name isEqual:last[@"name"]]) { best = device; ++names; }
        } else if (device.recentAccessDate &&
                   (!best || [device.recentAccessDate compare:best.recentAccessDate] == NSOrderedDescending)) {
            best = device;
        }
    }
    return names > 1 ? nil : best;
}

typedef NS_ENUM(NSUInteger, ConnectionState) {
    Idle, Authorizing, Connecting, Retry, PrivacySettings, BluetoothSettings
};

@interface PulseHeadphones () <CBCentralManagerDelegate>
@property NSUserDefaults *defaults;
@property CBCentralManager *central;
@property IOBluetoothDevice *target;
@property NSTimer *timer;
@property NSNumber *initialOutput;
@property NSTimeInterval deadline;
@property ConnectionState state;
@property BOOL selectionRequested;
@property (readwrite) BOOL hidden;
@end

@implementation PulseHeadphones

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    if ((self = [super init])) _defaults = defaults;
    return self;
}

- (BOOL)hasSavedDevice { return [self.defaults dictionaryForKey:savedKey].count > 0; }
- (BOOL)busy { return self.state == Authorizing || self.state == Connecting; }
- (NSString *)title {
    switch (self.state) {
        case Authorizing: return @"等待授权";
        case Connecting: return @"连接中…";
        case Retry: return @"重试连接";
        case PrivacySettings: return @"蓝牙权限";
        case BluetoothSettings: return @"蓝牙设置";
        default: return @"连接耳机";
    }
}

- (NSString *)help {
    NSString *name = self.target.name ?: [self.defaults dictionaryForKey:savedKey][@"name"];
    if (!name.length) name = @"上次使用的蓝牙耳机";
    switch (self.state) {
        case Authorizing: return @"请允许 NotchTempo 使用蓝牙";
        case Connecting: return [@"正在连接 " stringByAppendingString:name];
        case Retry: return [NSString stringWithFormat:@"未能连接 %@，请确认耳机已开机且在附近，点击重试",name];
        case PrivacySettings: return @"在系统设置中允许 NotchTempo 使用蓝牙";
        case BluetoothSettings: return @"检查蓝牙是否已开启，或重新连接已配对的耳机";
        default: return [@"连接 " stringByAppendingString:name];
    }
}

- (void)notify { if (self.onChange) self.onChange(); }
- (void)stop {
    [self.timer invalidate];
    self.timer = nil;
    self.central.delegate = nil;
    self.central = nil;
    self.target = nil;
    self.initialOutput = nil;
    self.selectionRequested = NO;
    self.state = Idle;
}

- (void)finish:(ConnectionState)state {
    [self stop];
    self.state = state;
    [self notify];
}

- (NSDictionary *)outputs { return PulseHeadphoneOutputs(); }

- (void)refresh {
    NSDictionary *routes = [self outputs];
    NSNumber *current = routes[@"output"];
    NSArray *headsets = routes[@"headphones"];
    NSDictionary *active = nil;
    NSDictionary *match = nil;
    for (NSDictionary *entry in headsets) {
        if ([entry[@"id"] isEqual:current]) active = entry;
        if (![entry[@"wireless"] boolValue]) continue;
        NSString *address = deviceAddress(entry[@"uid"]);
        if (active == entry && (address || [entry[@"name"] length])) {
            NSDictionary *last = @{@"address":address ?: @"", @"name":entry[@"name"] ?: @""};
            if (![last isEqual:[self.defaults dictionaryForKey:savedKey]])
                [self.defaults setObject:last forKey:savedKey];
        }
        if (self.target && [address isEqual:deviceAddress(self.target.addressString)]) match = entry;
    }

    if (self.busy && !active && current.unsignedIntValue && [current isEqual:self.initialOutput]) {
        if (match) {
            if (!self.selectionRequested) {
                self.selectionRequested = YES;
                if (!PulseSelectHeadphoneOutput(match,current)) [self finish:Retry];
            }
            return;
        }
        if (!headsets.count) return;
    }
    if (self.busy && !current.unsignedIntValue) return;
    self.hidden = headsets.count > 0;
    if (self.busy || self.hidden) [self finish:Idle];
    else [self notify];
}

- (void)checkProgress {
    [self refresh];
    if (self.busy && NSProcessInfo.processInfo.systemUptime >= self.deadline)
        [self finish:Retry];
}

- (void)connect {
    if (self.busy) return;
    [self refresh];
    if (self.hidden) return;
    if (self.state == PrivacySettings && CBManager.authorization == CBManagerAuthorizationDenied) {
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
            @"x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"]];
        return;
    }
    if (self.state == BluetoothSettings) {
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
            @"x-apple.systempreferences:com.apple.BluetoothSettings"]];
        [self finish:Idle];
        return;
    }
    self.initialOutput = [self outputs][@"output"];
    self.state = Authorizing;
    self.deadline = NSProcessInfo.processInfo.systemUptime + 45;
    [self notify];
    __weak PulseHeadphones *weakSelf = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:.4 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        [weakSelf checkProgress];
    }];
    [self requestBluetooth];
}

- (void)requestBluetooth {
    // This is the first Bluetooth access, never triggered by hover or startup.
    self.central = [[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue()
        options:@{CBCentralManagerOptionShowPowerAlertKey:@NO}];
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (central != self.central || !self.busy) return;
    switch (central.state) {
        case CBManagerStateUnknown:
        case CBManagerStateResetting: return;
        case CBManagerStateUnauthorized: [self finish:PrivacySettings]; return;
        case CBManagerStatePoweredOn: break;
        default: [self finish:BluetoothSettings]; return;
    }
    if (self.state != Authorizing) return;
    [self refresh];
    if (self.state != Authorizing) return;
    [self startConnection:[IOBluetoothDevice pairedDevices]];
}

- (void)startConnection:(NSArray<IOBluetoothDevice *> *)devices {
    self.target = pairedTarget([self.defaults dictionaryForKey:savedKey],devices);
    if (!self.target) { [self finish:BluetoothSettings]; return; }
    self.state = Connecting;
    self.deadline = NSProcessInfo.processInfo.systemUptime + 12;
    [self notify];
    // One authenticated, asynchronous request for a paired device only.
    // Wait for the actual audio output before declaring success.
    if (!self.target.isConnected &&
        [self.target openConnection:self withPageTimeout:0x2000 authenticationRequired:YES] != kIOReturnSuccess &&
        !self.target.isConnected) [self finish:Retry];
}

- (void)connectionComplete:(IOBluetoothDevice *)device status:(IOReturn)status {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (device != self.target || self.state != Connecting) return;
        if (status != kIOReturnSuccess && !device.isConnected) [self finish:Retry];
        else [self checkProgress];
    });
}
@end
