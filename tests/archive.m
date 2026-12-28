#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#include <assert.h>
#include <unistd.h>
NSString *KPack(NSString *,NSString *);
NSString *KUnpack(NSString *,NSString *);
NSString *KList(NSString *);

static void check(NSString *error) {
    if (error) { NSLog(@"%@",error); exit(1); }
}
static void put(NSString *path, NSString *value) {
    assert([value writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
}
static NSString *get(NSString *path) {
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
}

int main(void) {
    @autoreleasepool {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *dir = [root stringByAppendingPathComponent:@"data"];
        NSString *sub = [dir stringByAppendingPathComponent:@"ab"];
        NSString *save = [sub stringByAppendingPathComponent:@"spiel.sav"];
        NSString *first = [root stringByAppendingPathComponent:@"1"];
        NSString *second = [root stringByAppendingPathComponent:@"2"];
        NSString *other = [root stringByAppendingPathComponent:@"other"];
        assert([KPack(dir,first) isEqual:@"Leer"]);
        assert([KList(dir) isEqual:@""]);
        assert([fm createDirectoryAtPath:sub withIntermediateDirectories:YES attributes:nil error:nil]);
        put(save,@"Hallo");
        put([dir stringByAppendingPathComponent:@"Übung"],@"");
        check(KPack(dir,first));
        check(KPack(dir,second));
        assert(KPack(dir,first));
        assert([fm contentsEqualAtPath:first andPath:second]);
        assert([KList(root) isEqual:@"1\n2"]);
        put(save,@"Änderung");
        check(KUnpack(first,dir));
        assert([get(save) isEqual:@"Hallo"]);
        BOOL found = NO;
        for (NSString *name in [fm contentsOfDirectoryAtPath:root error:nil]) {
            if (![name hasPrefix:@"Kairo-Backup-"]) continue;
            NSString *saved = [[root stringByAppendingPathComponent:name] stringByAppendingPathComponent:@"ab/spiel.sav"];
            found = [get(saved) isEqual:@"Änderung"];
        }
        assert(found);
        check(KUnpack(first,other));
        assert([get([other stringByAppendingPathComponent:@"ab/spiel.sav"]) isEqual:@"Hallo"]);
        put(save,@"Aktuell");
        NSMutableData *archive = [[NSData dataWithContentsOfFile:first] mutableCopy];
        ((char *)archive.mutableBytes)[archive.length-1] ^= 1;
        assert([archive writeToFile:second atomically:YES]);
        assert(KUnpack(second,dir));
        assert([get(save) isEqual:@"Aktuell"]);
        // A valid digest must not make an unsafe directory name acceptable.
        NSRange range = [archive rangeOfData:[@"ab" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0,archive.length-32)];
        assert(range.location != NSNotFound);
        memcpy((char *)archive.mutableBytes+range.location,"..",2);
        CC_SHA256(archive.bytes,(CC_LONG)archive.length-32,(unsigned char *)archive.mutableBytes+archive.length-32);
        assert([archive writeToFile:second atomically:YES]);
        assert(KUnpack(second,dir));
        assert([get(save) isEqual:@"Aktuell"]);
        NSString *link = [dir stringByAppendingPathComponent:@"symlink"];
        assert(!symlink(first.fileSystemRepresentation,link.fileSystemRepresentation));
        assert(KPack(dir,[root stringByAppendingPathComponent:@"3"]));
        assert(KUnpack(first,link));
        assert(KUnpack(link,dir));
        assert([fm removeItemAtPath:link error:nil]);
        assert(!truncate(save.fileSystemRepresentation, (512LL<<20)+1));
        assert(KPack(dir,[root stringByAppendingPathComponent:@"4"]));
        assert([fm removeItemAtPath:root error:nil]);
        NSLog(@"Archive PASS");
    }
}
