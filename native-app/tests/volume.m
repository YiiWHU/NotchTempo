// Build with clang -fobjc-arc -framework AppKit -framework CoreAudio volume.m -o /tmp/pulse-volume-test
// Stand in for the HAL so this test never writes to the Mac's sound devices.
#import <AppKit/AppKit.h>
#import <CoreAudio/CoreAudio.h>
#import <AudioToolbox/AudioHardwareService.h>
#import <assert.h>

static AudioDeviceID route = 20;
static Float32 level = 0.20;
static UInt32 muted;
static BOOL wired, locked;
static int writes;
static AudioObjectPropertyListenerBlock notifyRoute, notifyLevel, notifySource;

static OSStatus getValue(AudioObjectID object, const AudioObjectPropertyAddress *a, void *data) {
    switch (a->mSelector) {
        case kAudioHardwarePropertyDefaultOutputDevice: *(UInt32 *)data = route; break;
        case kAudioDevicePropertyTransportType:
            *(UInt32 *)data = object == 20 ? kAudioDeviceTransportTypeBluetooth : kAudioDeviceTransportTypeBuiltIn;
            break;
        case kAudioDevicePropertyDeviceUID:
            *(CFStringRef *)data = CFBridgingRetain(@"00-11-22-33-44-55:output"); break;
        case kAudioObjectPropertyName:
            *(CFStringRef *)data = CFBridgingRetain(object == 20 ? @"AirPods Pro" :
                (object == 21 ? @"USB Headphones" : (wired ? @"耳机" : @"扬声器"))); break;
        case kAudioDevicePropertyMute: *(UInt32 *)data = muted; break;
        case kAudioHardwareServiceDeviceProperty_VirtualMainVolume: *(Float32 *)data = level; break;
        default: return -1;
    }
    return noErr;
}

static OSStatus setValue(AudioObjectID object, const AudioObjectPropertyAddress *a, const void *data) {
    assert(object == route && !locked);
    if (a->mSelector == kAudioHardwareServiceDeviceProperty_VirtualMainVolume) {
        level = *(const Float32 *)data;
        ++writes;
    } else if (a->mSelector == kAudioDevicePropertyMute) muted = *(const UInt32 *)data;
    else return -1;
    return noErr;
}

static void observe(const AudioObjectPropertyAddress *a, AudioObjectPropertyListenerBlock block) {
    if (a->mSelector == kAudioHardwarePropertyDefaultOutputDevice) notifyRoute = block;
    if (a->mSelector == kAudioHardwareServiceDeviceProperty_VirtualMainVolume) notifyLevel = block;
    if (a->mSelector == kAudioDevicePropertyDataSource) notifySource = block;
}

#define AudioObjectGetPropertyData(obj,addr,qs,q,size,data) ((void)(qs),(void)(q),(void)(size),getValue(obj,addr,data))
#define AudioObjectSetPropertyData(obj,addr,qs,q,size,data) setValue(obj,addr,data)
#define AudioObjectGetPropertyDataSize(obj,addr,qs,q,size) ((void)(obj),(void)(addr),-1)
#define AudioObjectIsPropertySettable(obj,addr,w) ((void)(obj),(void)(addr),*(w)=!locked,noErr)
#define AudioObjectHasProperty(obj,addr) YES
#define AudioObjectAddPropertyListenerBlock(obj,addr,q,block) observe(addr,block)
#define AudioObjectRemovePropertyListenerBlock(obj,addr,q,block) observe(addr,nil)
#import "../audio.m"

#ifndef PANEL_CHECK
static void selectOutput(UInt32 next) {
    route = next;
    notifyRoute(1,&(AudioObjectPropertyAddress){0});
}

int main(void) {
    @autoreleasepool {
        PulseVolume *volume = [PulseVolume new];
        [volume start];
        assert(volume.percent == 20 && writes == 0);
        selectOutput(0);
        selectOutput(10);
        assert(volume.percent == 0 && writes == 1);
        muted = 1;
        selectOutput(20);
        assert(volume.percent == 25 && !muted && writes == 2);
        [volume setOutputPercent:42];
        notifyLevel(1,&(AudioObjectPropertyAddress){0});
        selectOutput(20);
        [volume refresh];
        assert(volume.percent == 42 && writes == 3);
        level = .18;
        notifyLevel(1,&(AudioObjectPropertyAddress){0});
        assert(volume.percent == 18 && writes == 3);
        selectOutput(21);
        assert(volume.percent == 25 && writes == 4);
        selectOutput(10);
        assert(volume.percent == 0 && writes == 5);
        wired = YES;
        notifySource(1,&(AudioObjectPropertyAddress){0});
        assert(volume.percent == 25);
        wired = NO;
        notifySource(1,&(AudioObjectPropertyAddress){0});
        assert(volume.percent == 0);
        locked = YES;
        selectOutput(20);
        assert(volume.percent == -1);
        locked = NO;
        selectOutput(10);
        [volume setOutputPercent:13];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.4]];
        [volume refresh];
        assert(volume.percent == 13);
        locked = YES;
        selectOutput(20);
        locked = NO;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.4]];
        assert(volume.percent == 25);
        [volume stop];
        assert(!notifyLevel && !notifyRoute && !notifySource);
        puts("PASS: baseline, transitions, mute, manual changes, wired, delayed driver, stale retries, cleanup");
    }
}
#endif
