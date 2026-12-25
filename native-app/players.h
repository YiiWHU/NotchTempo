#import <Foundation/Foundation.h>

extern NSString *const PulseQQ;
extern NSString *const PulseApple;

// The launch preference applies only when both players have quit.
NSString *PulseSelectPlayer(NSString *preference, NSString *recent, NSString *launch,
                            BOOL qqRunning, BOOL appleRunning, BOOL qqOutput, BOOL appleOutput);
NSDictionary *PulseQQPlayer(pid_t pid, NSString *action, BOOL producingAudio);
// Silent during sampling. Only an explicit user action may request access.
BOOL PulseQQAccess(BOOL prompt);
