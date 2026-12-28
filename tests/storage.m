#import "../native/cloud.h"
#import <assert.h>
#include <unistd.h>

static NSString *join(NSString *p, NSString *c) { return [p stringByAppendingPathComponent:c]; }
static NSUInteger progress;
void KProgress(NSString *m) { if (m.length) ++progress; }
int main(int argc, char **argv) {
 @autoreleasepool {
    BOOL live=argc==2 && !strcmp(argv[1],"--icloud");
    NSFileManager *fm=NSFileManager.defaultManager;
    NSString *name=[@"Kairo-Test-" stringByAppendingString:NSUUID.UUID.UUIDString];
    NSString *root=join(NSTemporaryDirectory().stringByResolvingSymlinksInPath,name);
    assert([fm createDirectoryAtPath:root withIntermediateDirectories:NO attributes:nil error:nil]);
    setenv("KAIRO_TEST_ROOT",root.fileSystemRepresentation,1);
    NSString *drive=live?[@"~/Library/Mobile Documents/com~apple~CloudDocs" stringByExpandingTildeInPath]:root;
    if (live) assert([fm isUbiquitousItemAtURL:[NSURL fileURLWithPath:drive]]);
    NSString *share=join(drive,name);
    assert([fm createDirectoryAtPath:share withIntermediateDirectories:NO attributes:nil error:nil]);
    NSMutableData *source=[NSMutableData dataWithLength:2<<20];
    memcpy((uint8_t *)source.mutableBytes+256,"NCCH",4);
    uint64_t tid=0x0004000000abcdef;
    memcpy((uint8_t *)source.mutableBytes+280,&tid,8);
    NSString *path=join(root,@"Fixture.3ds");
    assert([source writeToFile:path atomically:YES]);
    NSString *game=KSHA256(path);
    NSString *cache=join(join(root,@"Cache/Games"),[game stringByAppendingString:@".3ds"]);
#define OP(cmd,src,val) KStorage(root,(@[@"storage",@cmd,share,game,src,cache,val]))
    assert([OP("publishGame",path,@"Test") isEqual:live?@"Upload bestätigt":@"Lokal gespeichert"] || live);
    NSString *rows=OP("discover",path,@"");
    NSArray *m=[rows componentsSeparatedByString:@"\t"];
    assert(m.count==4 && [m[0] isEqual:game] && [m[2] isEqual:@"Test"] && [m[3] isEqual:@"0004000000abcdef"]);
    NSString *rom=m[1];
    if (live) {
        NSLog(@"%@ • %@",name,KStatus(rom));
        for (int i=0;i<60 && ![KStatus(rom) isEqual:@"Upload bestätigt"];++i) sleep(1);
        assert([KStatus(rom) isEqual:@"Upload bestätigt"]);
        assert([fm evictUbiquitousItemAtURL:[NSURL fileURLWithPath:rom] error:nil]);
        for (int i=0;i<15 && ![KStatus(rom) isEqual:@"Nur in iCloud"];++i) usleep(300000);
        NSLog(@"%@",KStatus(rom));
        assert([KStatus(rom) isEqual:@"Nur in iCloud"]);
    }
    assert([OP("limit",rom,@"1") containsString:@"gespeichert"]);
    assert([OP("stage",rom,m[3]) containsString:@"Limit"]);
    assert([OP("limit",rom,@"32") containsString:@"gespeichert"]);
    assert(!OP("stage",rom,m[3]).length && [KSHA256(cache) isEqual:game] && progress);
    assert([OP("stage",rom,@"0004000000000000") containsString:@"Titel-ID"]);
    assert([OP("pin",rom,@"") containsString:@"gesichert"]);
    assert([OP("evict",rom,@"") containsString:@"Geschützt"]);
    assert([fm removeItemAtPath:cache error:nil]); // simulate a cache purge
    assert(!OP("stage",join(root,@"offline.3ds"),m[3]).length);
    assert([OP("unpin",rom,@"") containsString:@"freigegeben"]);
    assert([OP("evict",cache,@"") containsString:@"erhalten"]);
    if (live) {
       NSLog(@"After hydrating • %@",KStatus(rom));
       for (int i=0;i<60 && ![KStatus(rom) isEqual:@"Upload bestätigt"];++i) sleep(1);
    }
    NSString *result=OP("evict",rom,@"");
    NSLog(@"%@ • %@",result,KStatus(rom));
    assert([result containsString:@"freigegeben"]);
    assert(![fm fileExistsAtPath:cache] && [KSHA256(rom) isEqual:game]);
    if (!live) {
        assert([fm createDirectoryAtPath:cache.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]);
        assert([fm createSymbolicLinkAtPath:cache withDestinationPath:rom error:nil]);
        assert([OP("evict",rom,@"") containsString:@"Unsicherer"]);
        assert([KSHA256(rom) isEqual:game]);
        NSString *manifest=join(join(share,@"Manifests"),[game stringByAppendingString:@".json"]);
        assert([@"{}" writeToFile:manifest atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        assert(!OP("discover",rom,@"").length);
    }
    NSLog(@"Storage PASS • %lu progress events",(unsigned long)progress);
    assert([fm removeItemAtPath:root error:nil]);
 }
}
