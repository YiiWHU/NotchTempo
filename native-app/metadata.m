#import "metadata.h"
#import "players.h"
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>
#import <sqlite3.h>

NSURL *PulseQQDatabase(void) {
    return [NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:
        @"Library/Containers/com.tencent.QQMusicMac/Data/Library/Application Support/QQMusicMac/qqmusic.sqlite"]];
}

static NSString *column(sqlite3_stmt *statement, int index) {
    const unsigned char *bytes = sqlite3_column_text(statement, index);
    if (!bytes || sqlite3_column_bytes(statement, index) > 4096) return @"";
    return [NSString stringWithUTF8String:(const char *)bytes] ?: @"";
}

static NSString *normalized(NSString *value) {
    return [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
}

NSDictionary *PulseQQMetadata(NSURL *database, NSDictionary *visibleTrack, NSDate *launched) {
    // QQ Music 11.12 inserts into folder 5 ("最近播放") at playback start.
    // addtime is a per-session counter and can reset from 18 to 1 on a
    // new queue. Pick the last inserted playlist row before the metadata
    // join, so a pending song cannot fall through to an older song.
    NSDate *modified = nil;
    if (![database getResourceValue:&modified forKey:NSURLContentModificationDateKey error:nil] ||
        (launched && [modified timeIntervalSinceDate:launched] < -2)) return visibleTrack;
    sqlite3 *db = NULL;
    int opened = sqlite3_open_v2(database.fileSystemRepresentation, &db,
                                 SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, NULL);
    if (opened != SQLITE_OK) {
        if (db) sqlite3_close(db);
        return visibleTrack;
    }
    sqlite3_busy_timeout(db, 35);
    sqlite3_stmt *query = NULL;
    const char *sql =
        "SELECT s.name,s.singer,s.album,s.K_SONG_RESERVE9 "
        "FROM (SELECT f.id,f.type FROM NEWFOLDERSONGS f JOIN NEWFOLDERS l ON l.seq=f.seq "
        "WHERE l.foldertype=0 AND l.folderid=5 ORDER BY f.rowid DESC LIMIT 1) current "
        "JOIN SONGS s ON s.id=current.id AND s.type=current.type LIMIT 1";
    NSDictionary *result = visibleTrack;
    if (sqlite3_prepare_v2(db, sql, -1, &query, NULL) == SQLITE_OK && sqlite3_step(query) == SQLITE_ROW) {
        NSString *title = column(query,0), *artist = column(query,1);
        // The live transport is authoritative during a switch. Never combine
        // the previous row's album or art with a newly observed song.
        BOOL match = !visibleTrack || ([normalized(visibleTrack[@"title"]) isEqual:normalized(title)] &&
            (![visibleTrack[@"artist"] length] || [normalized(visibleTrack[@"artist"]) isEqual:normalized(artist)]));
        if (title.length && match) {
            result = @{@"title":title, @"artist":artist, @"album":column(query,2), @"albumMID":column(query,3)};
        }
    }
    sqlite3_finalize(query);
    sqlite3_close(db);
    return result;
}

NSURL *PulseAlbumURL(NSString *albumMID) {
    if (![albumMID isKindOfClass:NSString.class] || albumMID.length != 14) return nil;
    NSCharacterSet *valid = [NSCharacterSet characterSetWithCharactersInString:
        @"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"];
    if ([albumMID rangeOfCharacterFromSet:valid.invertedSet].location != NSNotFound) return nil;
    return [NSURL URLWithString:[NSString stringWithFormat:
        @"https://y.gtimg.cn/music/photo_new/T002R300x300M000%@.jpg",albumMID]];
}

NSString *PulseThumbnail(NSData *bytes) {
    if (!bytes.length || bytes.length > 16 * 1024 * 1024) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)bytes,NULL);
    if (!source) return nil;
    NSDictionary *options = @{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@144,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES};
    CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumb) return nil;
    NSMutableData *jpeg = [NSMutableData data];
    CGImageDestinationRef output = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpeg,CFSTR("public.jpeg"),1,NULL);
    BOOL ok = NO;
    if (output) {
        CGImageDestinationAddImage(output,thumb,(__bridge CFDictionaryRef)@{
            (__bridge NSString *)kCGImageDestinationLossyCompressionQuality:@0.88});
        ok = CGImageDestinationFinalize(output);
        CFRelease(output);
    }
    CGImageRelease(thumb);
    return ok ? [@"data:image/jpeg;base64," stringByAppendingString:[jpeg base64EncodedStringWithOptions:0]] : nil;
}

typedef NSAppleEventDescriptor AED;
static AED *objectSpec(DescType type, DescType form, AED *selector, AED *container) {
    AED *spec = [AED recordDescriptor];
    [spec setDescriptor:[AED descriptorWithTypeCode:type] forKeyword:keyAEDesiredClass];
    [spec setDescriptor:[AED descriptorWithEnumCode:form] forKeyword:keyAEKeyForm];
    [spec setDescriptor:selector forKeyword:keyAEKeyData];
    [spec setDescriptor:container ?: [AED nullDescriptor] forKeyword:keyAEContainer];
    return [spec coerceToDescriptorType:typeObjectSpecifier];
}

static AED *property(DescType code, AED *container) {
    return objectSpec(typeProperty,formPropertyID,[AED descriptorWithTypeCode:code],container);
}

static AED *readAppleProperty(pid_t pid, AED *spec) {
    AED *request = [AED appleEventWithEventClass:kAECoreSuite eventID:kAEGetData
        targetDescriptor:[AED descriptorWithProcessIdentifier:pid] returnID:kAutoGenerateReturnID
        transactionID:kAnyTransactionID];
    [request setParamDescriptor:spec forKeyword:keyDirectObject];
    AED *reply = [request sendEventWithOptions:NSAppleEventSendWaitForReply | NSAppleEventSendNeverInteract
        timeout:2 error:nil];
    return [reply paramDescriptorForKeyword:keyDirectObject];
}

NSData *PulseMusicArtwork(pid_t pid, NSDictionary *track) {
    if (pid <= 0 || ![[NSRunningApplication runningApplicationWithProcessIdentifier:pid].bundleIdentifier isEqual:PulseApple])
        return nil;
    // Music.sdef: raw data of artwork 1 of current track. No app launch,
    // playback commands or external lookups. Check identity after the read.
    AED *current = property('pTrk',nil);
    AED *art = objectSpec('cArt',formAbsolutePosition,[AED descriptorWithInt32:1],current);
    NSData *data = readAppleProperty(pid,property('pRaw',art)).data;
    if (!data.length || ![readAppleProperty(pid,property('pnam',current)).stringValue isEqual:track[@"title"]]) return nil;
    if ([track[@"artist"] length] && ![readAppleProperty(pid,property('pArt',current)).stringValue isEqual:track[@"artist"]]) return nil;
    if ([track[@"album"] length] && ![readAppleProperty(pid,property('pAlb',current)).stringValue isEqual:track[@"album"]]) return nil;
    return data;
}

@interface PulseCover : NSObject
@property NSString *token;
@property NSString *image;
@property NSDate *retry;
@end
@implementation PulseCover
@end

void PulsePrepareArtwork(NSMutableDictionary *snapshot, pid_t pid, void (^ready)(NSString *,NSString *)) {
    if (![snapshot[@"title"] length] || (![snapshot[@"status"] isEqual:@"playing"] &&
        ![snapshot[@"status"] isEqual:@"paused"])) return;
    BOOL qq = [snapshot[@"player"] isEqual:PulseQQ];
    NSURL *url = qq ? PulseAlbumURL(snapshot[@"albumMID"]) : nil;
    if ((qq && !url) || (!qq && ![snapshot[@"player"] isEqual:PulseApple])) return;
    static NSCache *cache;
    static NSURLSession *session;
    if (!cache) {
        cache = [NSCache new];
        cache.countLimit = 24;
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.HTTPCookieStorage = nil;
        config.URLCache = nil;
        config.URLCredentialStorage = nil;
        config.timeoutIntervalForResource = 6;
        config.HTTPMaximumConnectionsPerHost = 2;
        session = [NSURLSession sessionWithConfiguration:config];
    }
    NSArray *key = qq ? @[PulseQQ,snapshot[@"albumMID"]] :
        @[PulseApple,@(pid),snapshot[@"title"],snapshot[@"artist"] ?: @"",snapshot[@"album"] ?: @""];
    PulseCover *entry = [cache objectForKey:key];
    if (entry && !(entry.retry && entry.retry.timeIntervalSinceNow <= 0)) {
        snapshot[@"artID"] = entry.token;
        snapshot[@"artwork"] = entry.image;
        return;
    }
    entry = [PulseCover new];
    entry.token = NSUUID.UUID.UUIDString;
    [cache setObject:entry forKey:key];
    snapshot[@"artID"] = entry.token;
    void (^finish)(NSData *) = ^(NSData *bytes) {
        NSString *image = PulseThumbnail(bytes);
        dispatch_async(dispatch_get_main_queue(), ^{
            entry.image = image;
            if (image) ready(entry.token,image);
            else entry.retry = [NSDate dateWithTimeIntervalSinceNow:qq ? 25 : 8];
        });
    };
    if (qq) {
        [[session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            BOOL valid = !error && [(NSHTTPURLResponse *)response statusCode] == 200 &&
                [response.URL.host isEqual:url.host] && [response.MIMEType hasPrefix:@"image/"];
            finish(valid ? data : nil);
        }] resume];
    } else {
        NSDictionary *track = [snapshot copy];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{ finish(PulseMusicArtwork(pid,track)); });
    }
}
