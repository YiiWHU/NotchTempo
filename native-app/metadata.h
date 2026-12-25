#import <Foundation/Foundation.h>

// Only the current QQ Music row is queried, including when its window is closed.
NSDictionary *PulseQQMetadata(NSURL *database, NSDictionary *visibleTrack, NSDate *launched);
NSURL *PulseQQDatabase(void);
NSURL *PulseAlbumURL(NSString *albumMID);
NSString *PulseThumbnail(NSData *bytes);
NSData *PulseMusicArtwork(pid_t pid, NSDictionary *track);

// Main queue. Always return the text and controls immediately. Cover bytes
// already in memory are included in the snapshot, otherwise delivered later.
void PulsePrepareArtwork(NSMutableDictionary *snapshot, pid_t pid,
                         void (^ready)(NSString *token, NSString *url));
