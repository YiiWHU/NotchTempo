#import <Foundation/Foundation.h>

// All callbacks run on the main queue. A reconnect starts only on a click.
@interface PulseHeadphones : NSObject
@property (readonly) BOOL hidden;
@property (readonly) BOOL busy;
@property (readonly) BOOL hasSavedDevice;
@property (readonly, copy) NSString *title;
@property (readonly, copy) NSString *help;
@property (copy) void (^onChange)(void);
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
- (void)refresh;
- (void)connect;
- (void)stop;
@end
