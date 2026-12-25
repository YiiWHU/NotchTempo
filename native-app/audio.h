#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSDictionary *PulseAudioRoute(pid_t pid);
FOUNDATION_EXPORT NSDictionary *PulseHeadphoneOutputs(void);
FOUNDATION_EXPORT BOOL PulseSelectHeadphoneOutput(NSDictionary *target, NSNumber *previousOutput);

// Main-queue controller for the macOS default output, independent of Music.
@interface PulseVolume : NSObject
@property (nonatomic, readonly) NSInteger percent; // -1 for a fixed-volume output
@property (nonatomic, copy) void (^onChange)(NSInteger percent);
@property (nonatomic, copy) void (^onRoutesChange)(void);
- (void)start;
- (void)stop;
- (void)refresh;
- (void)setOutputPercent:(NSInteger)percent;
@end
