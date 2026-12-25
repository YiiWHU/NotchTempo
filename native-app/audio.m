#import "audio.h"
#import <AppKit/NSRunningApplication.h>
#import <CoreAudio/CoreAudio.h>
#import <AudioToolbox/AudioHardwareService.h>
#import <math.h>

static AudioObjectPropertyAddress audioAddress(AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    return (AudioObjectPropertyAddress){selector, scope, kAudioObjectPropertyElementMain};
}

static UInt32 audioNumber(AudioObjectID object, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress address = audioAddress(selector, scope);
    UInt32 result = 0;
    UInt32 size = sizeof(result);
    return AudioObjectGetPropertyData(object, &address, 0, NULL, &size, &result) == noErr ? result : 0;
}

static NSString *audioString(AudioObjectID object, AudioObjectPropertySelector selector) {
    AudioObjectPropertyAddress address = audioAddress(selector, kAudioObjectPropertyScopeGlobal);
    CFStringRef name = NULL;
    UInt32 size = sizeof(name);
    if (AudioObjectGetPropertyData(object, &address, 0, NULL, &size, &name) != noErr) return nil;
    return CFBridgingRelease(name);
}

static NSString *audioName(AudioObjectID object) {
    return audioString(object, kAudioObjectPropertyName);
}

static NSData *audioObjects(AudioObjectID object, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress address = audioAddress(selector, scope);
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(object, &address, 0, NULL, &size) != noErr || size == 0) return nil;
    NSMutableData *objects = [NSMutableData dataWithLength:size];
    if (AudioObjectGetPropertyData(object, &address, 0, NULL, &size, objects.mutableBytes) != noErr) return nil;
    objects.length = size;
    return objects;
}

static NSString *outputSourceName(AudioDeviceID device) {
    AudioObjectPropertyAddress address = audioAddress(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput);
    UInt32 source = 0;
    UInt32 size = sizeof(source);
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &source) != noErr) return nil;
    address.mSelector = kAudioDevicePropertyDataSourceNameForIDCFString;
    CFStringRef name = NULL;
    AudioValueTranslation translation = {&source, sizeof(source), &name, sizeof(name)};
    size = sizeof(translation);
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &translation) != noErr) return nil;
    return CFBridgingRelease(name);
}

static UInt32 outputTerminals(AudioDeviceID device) {
    NSData *data = audioObjects(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput);
    const AudioStreamID *streams = data.bytes;
    UInt32 terminals = 0;
    for (NSUInteger i = 0; i < data.length / sizeof(*streams); i++) {
        AudioStreamID stream = streams[i];
        if (!audioNumber(stream, kAudioStreamPropertyIsActive, kAudioObjectPropertyScopeGlobal)) continue;
        switch (audioNumber(stream, kAudioStreamPropertyTerminalType, kAudioObjectPropertyScopeGlobal)) {
            case kAudioStreamTerminalTypeHeadphones: terminals |= 1; break;
            case kAudioStreamTerminalTypeSpeaker:
            case kAudioStreamTerminalTypeReceiverSpeaker:
            case kAudioStreamTerminalTypeLFESpeaker: terminals |= 2; break;
            default: break;
        }
    }
    return terminals;
}

static NSDictionary *describeDevice(AudioDeviceID device) {
    NSString *name = audioName(device);
    NSString *source = outputSourceName(device);
    UInt32 transport = audioNumber(device, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal);
    UInt32 terminals = outputTerminals(device);
    NSString *deviceLabel = [[NSString stringWithFormat:@"%@ %@", name ?: @"", source ?: @""] lowercaseString];
    BOOL headphoneName = [deviceLabel containsString:@"airpods"] || [deviceLabel containsString:@"headphone"] ||
        [deviceLabel containsString:@"headset"] || [deviceLabel containsString:@"earbud"] ||
        [deviceLabel containsString:@"耳机"] || [deviceLabel containsString:@"耳機"];

    NSString *kind = @"device";
    if (transport == kAudioDeviceTransportTypeAirPlay) kind = @"airplay";
    else if (transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort) kind = @"display";
    else if (headphoneName || terminals == 1) kind = @"headphones";
    else if (terminals == 2 || transport == kAudioDeviceTransportTypeBuiltIn ||
             [deviceLabel containsString:@"speaker"] || [deviceLabel containsString:@"扬声器"] ||
             [deviceLabel containsString:@"喇叭"]) kind = @"speaker";
    else if (transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE) kind = @"bluetooth";

    // On Macs with a shared built-in audio device, the source distinguishes its jack from the speakers.
    NSString *label = transport == kAudioDeviceTransportTypeBuiltIn && source.length ? source : name;
    return @{@"kind": kind, @"name": label ?: @""};
}

NSDictionary *PulseAudioRoute(pid_t pid) {
    NSMutableArray *devices = [NSMutableArray array];
    if (@available(macOS 14.2, *)) {
        if (pid > 0) {
            AudioObjectPropertyAddress address = audioAddress(kAudioHardwarePropertyTranslatePIDToProcessObject,
                kAudioObjectPropertyScopeGlobal);
            AudioObjectID process = kAudioObjectUnknown;
            UInt32 size = sizeof(process);
            if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, sizeof(pid), &pid, &size, &process) == noErr &&
                process != kAudioObjectUnknown &&
                audioNumber(process, kAudioProcessPropertyIsRunningOutput, kAudioObjectPropertyScopeGlobal)) {
                NSData *outputs = audioObjects(process, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput);
                const AudioDeviceID *ids = outputs.bytes;
                for (NSUInteger i = 0; i < outputs.length / sizeof(*ids); i++) {
                    if (ids[i] == kAudioObjectUnknown) continue;
                    NSDictionary *description = describeDevice(ids[i]);
                    if (![devices containsObject:description]) [devices addObject:description];
                }
            }
        }
    }
    if (devices.count) return @{@"source": @"music", @"devices": devices};

    AudioDeviceID device = audioNumber(kAudioObjectSystemObject, kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal);
    if (device != kAudioObjectUnknown) [devices addObject:describeDevice(device)];
    return @{@"source": @"system", @"devices": devices};
}

static AudioDeviceID defaultOutput(void) {
    return audioNumber(kAudioObjectSystemObject, kAudioHardwarePropertyDefaultOutputDevice,
                       kAudioObjectPropertyScopeGlobal);
}

// Read the HAL, including headphones connected but not selected. Accessing
// the Bluetooth radio itself is deferred until a user presses the button.
NSDictionary *PulseHeadphoneOutputs(void) {
    AudioDeviceID current = defaultOutput();
    NSData *list = audioObjects(kAudioObjectSystemObject, kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
    const AudioDeviceID *ids = list.bytes;
    NSMutableArray *outputs = [NSMutableArray array];
    for (NSUInteger i = 0; i <= list.length / sizeof(*ids); i++) {
        AudioDeviceID device = i ? ids[i-1] : current;
        if (!device || (i && device == current)) continue;
        if (i && (!audioNumber(device,kAudioDevicePropertyDeviceIsAlive,kAudioObjectPropertyScopeGlobal) ||
                  !audioObjects(device,kAudioDevicePropertyStreams,kAudioObjectPropertyScopeOutput).length)) continue;
        NSDictionary *info = describeDevice(device);
        if (![info[@"kind"] isEqual:@"headphones"]) continue;
        UInt32 transport = audioNumber(device, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal);
        BOOL wireless = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE;
        NSString *uid = wireless ? audioString(device,kAudioDevicePropertyDeviceUID) : nil;
        [outputs addObject:@{@"id":@(device), @"wireless":@(wireless), @"uid":uid ?: @"", @"name":info[@"name"]}];
    }
    return @{@"output":@(current), @"headphones":outputs};
}

static BOOL writable(AudioDeviceID device, AudioObjectPropertyAddress address) {
    Boolean canWrite = false;
    return AudioObjectIsPropertySettable(device, &address, &canWrite) == noErr && canWrite;
}

BOOL PulseSelectHeadphoneOutput(NSDictionary *target, NSNumber *previousOutput) {
    // A different output chosen while connecting always wins.
    AudioDeviceID device = [target[@"id"] unsignedIntValue];
    if (!device || ![target[@"wireless"] boolValue] || ![target[@"uid"] length] ||
        ![audioString(device,kAudioDevicePropertyDeviceUID) isEqual:target[@"uid"]]) return NO;
    AudioObjectPropertyAddress address = audioAddress(kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal);
    if (!writable(kAudioObjectSystemObject,address) || defaultOutput() != previousOutput.unsignedIntValue) return NO;
    return AudioObjectSetPropertyData(kAudioObjectSystemObject,&address,0,NULL,sizeof(device),&device) == noErr;
}

// Virtual main volume also handles separate left/right controls without
// changing their balance. Some drivers only expose a single scalar instead.
static AudioObjectPropertyAddress volumeControl(AudioDeviceID device) {
    AudioObjectPropertyAddress address = audioAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                     kAudioDevicePropertyScopeOutput);
    if (!writable(device, address)) address.mSelector = kAudioDevicePropertyVolumeScalar;
    return address;
}

static NSInteger readVolume(AudioDeviceID device) {
    if (!device) return -1;
    AudioObjectPropertyAddress address = volumeControl(device);
    Float32 scalar = 0;
    UInt32 size = sizeof(scalar);
    if (!writable(device, address) ||
        AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &scalar) != noErr ||
        !isfinite(scalar)) return -1;
    if (audioNumber(device, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)) return 0;
    return lroundf(100 * fminf(1, fmaxf(0, scalar)));
}

static BOOL writeVolume(AudioDeviceID device, NSInteger percent) {
    if (!device || percent < 0 || percent > 100) return NO;
    AudioObjectPropertyAddress volume = volumeControl(device);
    AudioObjectPropertyAddress mute = audioAddress(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput);
    Float32 scalar = (Float32)percent / 100;
    if (device != defaultOutput()) return NO;
    BOOL changed = writable(device, volume) &&
        AudioObjectSetPropertyData(device, &volume, 0, NULL, sizeof(scalar), &scalar) == noErr;
    if (percent > 0 && !changed) return NO;
    // Only unmute after a successful nonzero write. A mute-only output can
    // still be silenced on disconnect.
    if (!changed || (percent > 0 && audioNumber(device, mute.mSelector, mute.mScope))) {
        UInt32 muted = percent == 0;
        return device == defaultOutput() && writable(device, mute) &&
            AudioObjectSetPropertyData(device, &mute, 0, NULL, sizeof(muted), &muted) == noErr;
    }
    return YES;
}

static void listenForAudio(AudioObjectID object, AudioObjectPropertySelector selector,
                           AudioObjectPropertyListenerBlock block, BOOL enable) {
    if (!object || !block) return;
    AudioObjectPropertyAddress address = audioAddress(selector, object == kAudioObjectSystemObject
        ? kAudioObjectPropertyScopeGlobal : kAudioDevicePropertyScopeOutput);
    if (enable) {
        if (AudioObjectHasProperty(object, &address))
            AudioObjectAddPropertyListenerBlock(object, &address, dispatch_get_main_queue(), block);
    } else {
        AudioObjectRemovePropertyListenerBlock(object, &address, dispatch_get_main_queue(), block);
    }
}

@implementation PulseVolume {
    AudioDeviceID _device;
    BOOL _headphones;
    NSUInteger _generation;
    AudioObjectPropertyListenerBlock _routeListener;
    AudioObjectPropertyListenerBlock _levelListener;
}

- (void)watchDevice:(BOOL)enable {
    listenForAudio(_device, kAudioDevicePropertyDataSource, _routeListener, enable);
    listenForAudio(_device, kAudioDevicePropertyJackIsConnected, _routeListener, enable);
    listenForAudio(_device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, _levelListener, enable);
    listenForAudio(_device, kAudioDevicePropertyVolumeScalar, _levelListener, enable);
    listenForAudio(_device, kAudioDevicePropertyMute, _levelListener, enable);
}

- (void)start {
    if (_routeListener) return;
    __weak PulseVolume *weakSelf = self;
    _routeListener = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        (void)count; (void)addresses;
        [weakSelf refresh];
    };
    _levelListener = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        (void)count; (void)addresses;
        [weakSelf reportVolume];
    };
    listenForAudio(kAudioObjectSystemObject, kAudioHardwarePropertyDefaultOutputDevice, _routeListener, YES);
    listenForAudio(kAudioObjectSystemObject, kAudioHardwarePropertyDevices, _routeListener, YES);
    [self refresh];
}

- (void)stop {
    ++_generation;
    listenForAudio(kAudioObjectSystemObject, kAudioHardwarePropertyDefaultOutputDevice, _routeListener, NO);
    listenForAudio(kAudioObjectSystemObject, kAudioHardwarePropertyDevices, _routeListener, NO);
    [self watchDevice:NO];
    _routeListener = nil;
    _levelListener = nil;
    _device = kAudioObjectUnknown;
}

- (void)reportVolume {
    _percent = readVolume(_device);
    if (self.onChange) self.onChange(_percent);
}

- (void)refresh {
    [self refreshWithRetries:5];
}

- (void)refreshWithRetries:(NSUInteger)remaining {
    if (!_routeListener) return;
    AudioDeviceID device = defaultOutput();
    // Bluetooth changes can briefly leave the system without any output.
    // Keep the previous route until a real replacement appears.
    NSDictionary *info = device ? describeDevice(device) : nil;
    if (!device || (![info[@"name"] length] && [info[@"kind"] isEqual:@"device"])) {
        NSUInteger generation = _generation;
        if (remaining) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC),
            dispatch_get_main_queue(), ^{
                if (generation == self->_generation) [self refreshWithRetries:remaining - 1];
            });
        return;
    }
    BOOL headphones = [info[@"kind"] isEqual:@"headphones"];
    BOOL changedDevice = device != _device;
    if (changedDevice || headphones != _headphones) {
        BOOL hadDevice = _device != kAudioObjectUnknown;
        BOOL leftHeadphones = _headphones && !headphones;
        ++_generation;
        if (changedDevice) {
            [self watchDevice:NO];
            _device = device;
            [self watchDevice:YES];
        }
        _headphones = headphones;
        // The first observation is a baseline, never a connection event.
        if (hadDevice && (headphones || leftHeadphones)) {
            [self applyPreset:headphones ? 25 : 0 retries:4];
        }
    }
    [self reportVolume];
    if (self.onRoutesChange) self.onRoutesChange();
}

- (void)applyPreset:(NSInteger)percent retries:(NSUInteger)remaining {
    if (_device != defaultOutput() || writeVolume(_device, percent) || !remaining) return;
    // An output may be selected before its driver accepts volume changes.
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation != self->_generation) return;
        [self applyPreset:percent retries:remaining - 1];
        [self reportVolume];
    });
}

- (void)setOutputPercent:(NSInteger)percent {
    ++_generation; // Cancel driver retries as soon as the user takes control.
    if (!_device || _device != defaultOutput()) {
        [self refresh];
        return;
    }
    if (!writeVolume(_device, percent)) [self reportVolume];
}
@end
