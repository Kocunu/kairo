#import "../native/cloud.h"
#include <assert.h>

static void check(NSString *error) {
    if (error) { NSLog(@"%@",error); exit(1); }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        BOOL live = argc == 2 && !strcmp(argv[1], "--icloud");
        NSString *name = [@"Kairo-Test-" stringByAppendingString:NSUUID.UUID.UUIDString];
        NSString *local = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *folder = [local stringByAppendingPathComponent:@"Replica"];
        if (live) {
            NSString *drive = [@"~/Library/Mobile Documents/com~apple~CloudDocs" stringByExpandingTildeInPath];
            if (![fm isUbiquitousItemAtURL:[NSURL fileURLWithPath:drive]]) {
                NSLog(@"Keine iCloud Drive-Verbindung"); return 2;
            }
            folder = [drive stringByAppendingPathComponent:name];
        }
        assert([fm createDirectoryAtPath:local withIntermediateDirectories:NO attributes:nil error:nil]);
        NSString *src = [local stringByAppendingPathComponent:@"fixture.bin"];
        NSString *dst = [folder stringByAppendingPathComponent:@"Games/test/Game/fixture.bin"];
        NSString *cache = [local stringByAppendingPathComponent:@"Cache/fixture.bin"];
        NSString *sha = @"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
        assert([@"abc" writeToFile:src atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        assert([KSHA256(src) isEqual:sha]);
        assert(KStage(dst,cache,sha));
        NSTimeInterval started = NSProcessInfo.processInfo.systemUptime;
        check(KPublish(src,dst));
        NSLog(@"%@ • %@ • publish %.2f ms",name,KStatus(dst),
            (NSProcessInfo.processInfo.systemUptime-started)*1000);
        check(KPublish(src,dst));
        assert([@"bad" writeToFile:src atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        assert(KPublish(src,dst));
        assert(KStage(dst,cache,KSHA256(src)));
        assert(![fm fileExistsAtPath:cache]);
        assert([KSHA256(dst) isEqual:sha]);
        if (live) {
            NSURL *url = [NSURL fileURLWithPath:dst];
            for (int i=0; i<45 && ![KStatus(dst) isEqual:@"Upload bestätigt"]; ++i)
                [NSThread sleepForTimeInterval:1];
            NSLog(@"%@",KStatus(dst));
            if ([KStatus(dst) isEqual:@"Upload bestätigt"]) {
                NSError *err = nil;
                if ([fm evictUbiquitousItemAtURL:url error:&err]) {
                    for (int i=0; i<10 && ![KStatus(dst) isEqual:@"Nur in iCloud"]; ++i)
                        [NSThread sleepForTimeInterval:0.5];
                    NSLog(@"After eviction • %@",KStatus(dst));
                } else NSLog(@"Eviction unavailable (%ld)",(long)err.code);
            }
        }
        started = NSProcessInfo.processInfo.systemUptime;
        check(KStage(dst,cache,sha));
        NSLog(@"Stage %.2f ms • %@",(NSProcessInfo.processInfo.systemUptime-started)*1000,KStatus(dst));
        assert([KSHA256(cache) isEqual:sha]);
        check(KStage([local stringByAppendingPathComponent:@"missing"],cache,sha));
        assert(KStage(src,cache,KSHA256(src)));
        assert([KSHA256(cache) isEqual:sha]);
        assert([fm removeItemAtPath:local error:nil]);
        NSLog(@"PASS");
    }
}
