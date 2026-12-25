// No radio, hardware or application settings. One simulated paired device is
// identified by the UID format returned by Core Audio on this Mac.
#import "../headphones.m"
#import <assert.h>

static NSNumber *output;
static NSArray *connected;
static NSUInteger selections;
NSDictionary *PulseHeadphoneOutputs(void) {
    return @{@"output":output,@"headphones":connected};
}
BOOL PulseSelectHeadphoneOutput(NSDictionary *target, NSNumber *previous) {
    assert([previous isEqual:output] && [target[@"id"] isEqual:@20]);
    ++selections;
    return YES;
}

@interface TestPair : NSObject
@property NSString *name;
@property NSString *addressString;
@property BOOL isPaired;
@property BOOL isConnected;
@property NSDate *recentAccessDate;
@property NSUInteger requests;
@property BluetoothDeviceClassMinor deviceClassMinor;
@end

@implementation TestPair
- (BluetoothDeviceClassMajor)deviceClassMajor { return kBluetoothDeviceClassMajorAudio; }
- (IOReturn)openConnection:(id)receiver withPageTimeout:(BluetoothHCIPageTimeout)timeout authenticationRequired:(BOOL)auth {
    assert(receiver && timeout && auth);
    self.requests++;
    return kIOReturnSuccess;
}
@end

@interface TestHeadphones : PulseHeadphones
@property NSArray *devices;
@end
@implementation TestHeadphones
- (void)requestBluetooth { [self startConnection:self.devices]; }
@end

int main(void) {
    @autoreleasepool {
        NSString *suite = [@"local.notchtempo.tests." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
        TestHeadphones *control = [[TestHeadphones alloc] initWithDefaults:defaults];
        TestPair *pair = [TestPair new];
        pair.name = @"Test Headphones";
        pair.addressString = @"00:11:22:33:44:55";
        pair.isPaired = YES;
        pair.deviceClassMinor = kBluetoothDeviceClassMinorAudioHeadphones;
        pair.recentAccessDate = NSDate.distantPast;
        TestPair *speaker = [TestPair new];
        speaker.addressString = @"00:11:22:33:44:66";
        speaker.isPaired = YES;
        speaker.deviceClassMinor = kBluetoothDeviceClassMinorAudioLoudspeaker;
        speaker.recentAccessDate = NSDate.date;
        control.devices = @[speaker,pair];
        assert((id)pairedTarget(nil,control.devices) == pair);
        NSDictionary *headphones = @{@"uid":@"00-11-22-33-44-55:output",@"id":@20,
            @"name":pair.name,@"wireless":@YES};
        output = @20; connected = @[headphones];
        [control refresh];
        assert(control.hidden && control.hasSavedDevice && !pair.requests);
        output = @10; connected = @[];
        [control refresh];
        assert(!control.hidden && [control.help containsString:pair.name]);
        [control connect]; [control connect];
        assert(pair.requests==1 && control.busy && !speaker.requests && !selections);
        pair.isConnected = YES;
        [control checkProgress];
        assert(control.busy); // A baseband link is not a usable audio device.
        connected = @[headphones];
        [control checkProgress]; [control checkProgress];
        assert(selections==1);
        output = @20;
        [control checkProgress];
        assert(!control.busy && control.hidden && !control.timer);
        puts("PASS paired headphones, single click, no speaker, wait for audio, single output switch");

        output = @10; connected = @[]; pair.isConnected = NO;
        [control connect];
        control.deadline = 0;
        [control checkProgress];
        assert(control.state == Retry && !control.busy && !control.timer);
        [control connect];
        output = @12;
        [control checkProgress];
        assert(!control.busy && selections==1);
        pair.isPaired = NO;
        [control connect];
        assert(control.state==BluetoothSettings && !speaker.requests && pair.requests==3);
        [control stop];
        TestHeadphones *reloaded = [[TestHeadphones alloc] initWithDefaults:defaults];
        assert(reloaded.hasSavedDevice && [reloaded.help containsString:pair.name]);
        [defaults removePersistentDomainForName:suite];
        puts("PASS timeout, retry, manual route change, missing pair, remembered across restart");
    }
}
