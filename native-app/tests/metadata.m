// Local fixtures only. No account, library, remote image or play commands required.
#import "../metadata.m"
#import <assert.h>
int main(void) {
    @autoreleasepool {
        NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
        sqlite3 *db = NULL;
        assert(sqlite3_open(file.fileSystemRepresentation,&db) == SQLITE_OK);
        assert(sqlite3_exec(db,
            "CREATE TABLE NEWFOLDERS(seq,foldertype,folderid);"
            "CREATE TABLE NEWFOLDERSONGS(seq,id,type,addtime);"
            "CREATE TABLE SONGS(id,type,name,singer,album,K_SONG_RESERVE9);"
            "INSERT INTO NEWFOLDERS VALUES(4,0,5),(7,1,9);"
            "INSERT INTO NEWFOLDERSONGS VALUES(4,33,1,18),(4,12,1,1),(4,7,1,2),(7,88,1,42);"
            "INSERT INTO SONGS VALUES(7,1,'Current','Artist','Album','00123456789abc'),"
            "(33,1,'Previous','Artist','First','00000000000000'),"
            "(12,1,'Skipped','Artist','Next','00000000000002'),"
            "(88,1,'Unrelated','Other','Other','00000000000001');",
            NULL,NULL,NULL) == SQLITE_OK);
        sqlite3_close(db);
        NSDictionary *found = PulseQQMetadata(file,nil,NSDate.distantPast);
        assert([found[@"title"] isEqual:@"Current"] && [found[@"album"] isEqual:@"Album"]);
        assert(PulseAlbumURL(found[@"albumMID"]) && !PulseAlbumURL(@"1234567890123/"));
        NSDictionary *live = @{@"title":@"New song", @"artist":@"Artist"};
        assert(PulseQQMetadata(file,live,nil) == live);
        assert(PulseQQMetadata(file,nil,NSDate.distantFuture) == nil);
        assert(sqlite3_open(file.fileSystemRepresentation,&db)==SQLITE_OK);
        assert(sqlite3_exec(db,"INSERT INTO NEWFOLDERSONGS VALUES(4,19,1,3)",NULL,NULL,NULL)==SQLITE_OK);
        sqlite3_close(db);
        assert(!PulseQQMetadata(file,nil,nil));
        assert(PulseQQMetadata(file,live,nil)==live);
        puts("PASS reset 18 to 1, automatic skip to 2 and pending metadata without stale fallback");
        [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        assert(PulseQQMetadata(file,live,nil) == live);
        assert(![NSFileManager.defaultManager fileExistsAtPath:file.path]);
        puts("PASS background track lookup, live title precedence, album ID safety, expired and missing DB");
        assert(!PulseThumbnail([@"invalid" dataUsingEncoding:NSUTF8StringEncoding]));
        assert(!PulseMusicArtwork(0,found));
        AED *current = property('pTrk',nil);
        AED *first = objectSpec('cArt',formAbsolutePosition,[AED descriptorWithInt32:1],current);
        AED *raw = property('pRaw',first);
        assert(raw.descriptorType==typeObjectSpecifier);
        assert([raw descriptorForKeyword:keyAEKeyData].typeCodeValue=='pRaw');
        assert([[raw descriptorForKeyword:keyAEContainer] descriptorForKeyword:keyAEDesiredClass].typeCodeValue=='cArt');
        assert([current descriptorForKeyword:keyAEKeyData].typeCodeValue=='pTrk');
        puts("PASS Music artwork specifier, absent player and invalid image");
    }
}
