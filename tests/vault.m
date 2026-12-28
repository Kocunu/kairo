#import "../native/cloud.h"
#import <assert.h>
#include <sys/file.h>
#include <unistd.h>

extern NSString *KVault(NSString *,NSArray *);
#define FM NSFileManager.defaultManager
static NSString *const game=@"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
static NSString *root,*cloud;
static NSString *join(NSString *p,NSString *c) { return [p stringByAppendingPathComponent:c]; }
static NSString *base(NSString *d) { return join(join(root,d),@"Library"); }
static NSString *working(NSString *d) { return join(join(root,d),@"Runtime/save"); }
static NSString *vault(NSString *d) { return join(join(join(base(d),@"Vault"),game),@"nx/1.0/native"); }
static NSString *slot(NSString *d) { return join(working(d),@"world/auto"); }
static NSArray *args(NSString *d,NSString *op,NSString *value) {
    return @[@"vault",op,game,@"nx",@"1.0",@"native",d,working(d),cloud ?: @"",value ?: @""];
}
static NSString *call(NSString *d,NSString *op,NSString *value) {
    return KVault(base(d),args(d,op,value));
}
static void ok(NSString *d,NSString *op,NSString *arg) {
    NSString *err=call(d,op,arg);
    if (err) NSLog(@"%@ %@ %@",d,op,err);
    assert(!err);
}
static NSArray *history(NSString *d) {
    NSString *rows=call(d,@"history",nil);
    if (!rows.length) return @[];
    NSArray *lines=[rows componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) assert([line componentsSeparatedByString:@"\t"].count==7);
    return lines;
}
static NSString *current(NSString *d) {
    return [NSString stringWithContentsOfFile:join(vault(d),@"Current") encoding:NSUTF8StringEncoding error:nil];
}
static void mkdirs(NSString *p) {
    assert([FM createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:nil]);
}
static void put(NSString *p,NSString *s) {
    mkdirs(p.stringByDeletingLastPathComponent);
    assert([s writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil]);
}
static NSString *get(NSString *p) {
    return [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
}
static void removeTestFile(NSString *p) {
    assert([p hasPrefix:root] && [FM removeItemAtPath:p error:nil]);
}
static NSUInteger count(NSString *p) {
    NSArray *entries=[FM contentsOfDirectoryAtPath:p error:nil];
    assert(entries);
    return entries.count;
}
static void localTest(void) {
    ok(@"A",@"before",nil);
    put(slot(@"A"),@"");
    put(join(working(@"A"),@"00000001.metadata"),@"format");
    ok(@"A",@"after",nil);
    ok(@"A",@"before",nil);
    removeTestFile(join(working(@"A"),@"00000001.metadata"));
    assert(!history(@"A").count);
    put(slot(@"A"),@"original");
    put(join(working(@"A"),@"world/main"),@"common");
    put(join(working(@"A"),@"EnhancedInputUserSettings.sav"),@"private");
    mkdirs(join(working(@"A"),@"world/empty"));
    ok(@"A",@"backup",nil);
    NSString *first=current(@"A");
    assert(first.length==64 && history(@"A").count==1);
    NSString *objects=join(vault(@"A"),@"Objects");
    assert(count(objects)==2);
    ok(@"A",@"backup",nil);
    assert(history(@"A").count==1);
    put(slot(@"A"),@"changed");
    put(join(working(@"A"),@"EnhancedInputUserSettings.sav"),@"local");
    ok(@"A",@"before",nil);
    assert(history(@"A").count==2 && count(objects)==3);
    NSString *second=current(@"A");
    ok(@"A",@"restore",first);
    assert(history(@"A").count==3 && count(objects)==3);
    assert([get(slot(@"A")) isEqual:@"original"]);
    assert([FM fileExistsAtPath:join(working(@"A"),@"world/empty")]);
    assert([get(join(working(@"A"),@"EnhancedInputUserSettings.sav")) isEqual:@"local"]);
    assert(count(working(@"A").stringByDeletingLastPathComponent)>=3);
    ok(@"A",@"restore",second);
    assert([get(slot(@"A")) isEqual:@"changed"]);
    ok(@"A",@"export",first);
    NSString *dir=join(join(join(base(@"A"),@"Exports"),game),first);
    NSString *json=get(join(dir,@"manifest.json"));
    assert(json && ![json containsString:@"EnhancedInput"] && ![json containsString:root]);
    put(slot(@"B"),@"before import");
    ok(@"B",@"import",dir);
    assert([get(slot(@"B")) isEqual:@"original"] && history(@"B").count==2);
    for (NSUInteger i=2;i<=5;i++) {
        NSMutableArray *wrong=[args(@"B",@"import",dir) mutableCopy];
        wrong[i]=i==2 ? [game stringByReplacingOccurrencesOfString:@"0" withString:@"1"] : @"other";
        assert(KVault(base(@"B"),wrong).length);
    }
    put(join(dir,@"manifest.json"),@"bad");
    assert(call(@"B",@"import",dir).length);
    assert([get(slot(@"B")) isEqual:@"original"]);
    put(slot(@"A"),@"");
    assert([call(@"A",@"after",nil) containsString:@"Leere"]);
    ok(@"A",@"restore",second);
    assert([get(slot(@"A")) isEqual:@"changed"]);
    int fd=open([working(@"A") stringByAppendingString:@".lock"].fileSystemRepresentation,O_RDWR);
    assert(fd>=0 && !flock(fd,LOCK_EX|LOCK_NB));
    assert(call(@"A",@"before",nil).length);
    close(fd);
    NSString *bad=join(objects,[KSHA256(slot(@"B")) stringByAppendingString:@".bin"]);
    put(bad,@"corrupt");
    assert(call(@"A",@"restore",first).length);
    assert([get(slot(@"A")) isEqual:@"changed"]);
}
static void remoteTest(void) {
    cloud=join(root,@"Shared");
    mkdirs(cloud);
    put(slot(@"C"),@"first");
    ok(@"C",@"before",nil);
    assert(![call(@"C",@"status",nil) containsString:@"Upload bestätigt"]);
    ok(@"D",@"before",nil);
    assert([get(slot(@"D")) isEqual:@"first"]);
    put(slot(@"D"),@"second");
    ok(@"D",@"after",nil);
    ok(@"C",@"sync",nil);
    assert([get(slot(@"C")) isEqual:@"second"]);
    NSString *folder=cloud;
    cloud=join(root,@"Offline");
    put(slot(@"C"),@"offline");
    ok(@"C",@"before",nil);
    assert([call(@"C",@"status",nil) containsString:@"vorgemerkt"]);
    NSString *choice=current(@"C");
    cloud=folder;
    put(slot(@"D"),@"remote");
    ok(@"D",@"after",nil);
    assert([call(@"C",@"sync",nil) containsString:@"konflikt"]);
    assert([get(slot(@"C")) isEqual:@"offline"]);
    assert([call(@"D",@"before",nil) containsString:@"konflikt"]);
    assert([get(slot(@"D")) isEqual:@"remote"]);
    assert(history(@"C").count==4 && history(@"D").count==4);
    ok(@"D",@"restore",choice);
    ok(@"C",@"before",nil);
    assert([get(slot(@"C")) isEqual:@"offline"] && [get(slot(@"D")) isEqual:@"offline"]);
    assert(history(@"C").count==5);
    NSString *remote=join(join(join(cloud,@"Games"),game),@"Vault/nx/1.0/native");
    NSString *sha=KSHA256(slot(@"C"));
    NSString *file=join(join(remote,@"Objects"),[sha stringByAppendingString:@".bin"]);
    put(file,@"tampered");
    assert(call(@"E",@"before",nil).length);
    assert(![FM fileExistsAtPath:slot(@"E")]);
    put(file,@"offline");
    ok(@"E",@"before",nil);
    assert([get(slot(@"E")) isEqual:@"offline"]);
    NSString *marker=join(join(remote,@"History"),[current(@"E") stringByAppendingString:@".json"]);
    put(marker,@"bad");
    assert(call(@"F",@"before",nil).length);
    assert(![FM fileExistsAtPath:slot(@"F")]);
    cloud=nil;
}
static void safetyTest(void) {
    NSMutableArray *sora=[args(@"S",@"before",nil) mutableCopy];
    [sora addObject:@"0004000000abcdef"];
    sora[3]=@"sora";
    sora[5]=@"native";
    put(join(working(@"S"),@"00000001.metadata"),@"format");
    for (NSString *name in @[@"a",@"b",@"c",@"d"])
        assert([[NSMutableData dataWithLength:10000] writeToFile:join(working(@"S"),name) atomically:YES]);
    assert(!KVault(base(@"S"),sora));
    put(join(working(@"S"),@"a"),@"progress");
    put(join(working(@"S"),@"b"),@"progress");
    assert(!KVault(base(@"S"),sora));
    put(join(working(@"S"),@"b"),@"");
    assert([KVault(base(@"S"),sora) containsString:@"Leere"]);
    put(slot(@"G"),@"progress");
    ok(@"G",@"backup",nil);
    NSString *id0=current(@"G");
    put(slot(@"G"),@"next");
    put(join(vault(@"G"),@"Pending"),@"not a journal");
    assert(call(@"G",@"before",nil).length);
    assert([current(@"G") isEqual:id0]);
    removeTestFile(join(vault(@"G"),@"Pending"));
    NSString *link=join(working(@"G"),@"link");
    assert(!symlink(slot(@"A").fileSystemRepresentation,link.fileSystemRepresentation));
    assert(call(@"G",@"backup",nil).length);
    removeTestFile(link);
    assert([current(@"G") isEqual:id0]);
    NSMutableArray *unsafe=[args(@"G",@"before",nil) mutableCopy];
    unsafe[8]=base(@"G");
    assert(KVault(base(@"G"),unsafe).length);
    unsafe[8]=@"";
    unsafe[5]=@"../escape";
    assert(KVault(base(@"G"),unsafe).length);
    assert(call(@"G",@"restore",@"../escape").length);
    assert([get(slot(@"G")) isEqual:@"next"]);
}
static void acknowledged(NSString *d) {
    for (unsigned i=0;i<75;i++) {
        if ([call(d,@"status",nil) isEqual:@"Upload bestätigt"]) return;
        sleep(1);
    }
    NSLog(@"iCloud status %@",call(d,@"status",nil));
    assert(!"No upload acknowledgement");
}
static void liveTest(void) {
    NSString *drive=[@"~/Library/Mobile Documents/com~apple~CloudDocs" stringByExpandingTildeInPath];
    assert([FM isUbiquitousItemAtURL:[NSURL fileURLWithPath:drive]]);
    cloud=join(drive,root.lastPathComponent);
    assert([FM createDirectoryAtPath:cloud withIntermediateDirectories:NO attributes:nil error:nil]);
    NSLog(@"Synthetic iCloud Drive test %@",cloud.lastPathComponent);
    NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
    put(slot(@"A"),@"synthetic checkpoint A");
    ok(@"A",@"before",nil);
    acknowledged(@"A");
    NSString *initial=current(@"A");
    NSString *remote=join(join(join(cloud,@"Games"),game),@"Vault/nx/1.0/native");
    NSString *sha=KSHA256(slot(@"A"));
    NSString *object=join(join(remote,@"Objects"),[sha stringByAppendingString:@".bin"]);
    assert([FM evictUbiquitousItemAtURL:[NSURL fileURLWithPath:object] error:nil]);
    for (int i=0;i<20 && ![KStatus(object) isEqual:@"Nur in iCloud"];i++) usleep(300000);
    assert([KStatus(object) isEqual:@"Nur in iCloud"]);
    ok(@"B",@"before",nil);
    assert([KSHA256(slot(@"B")) isEqual:sha]);
    put(slot(@"B"),@"synthetic checkpoint B");
    ok(@"B",@"after",nil);
    acknowledged(@"B");
    ok(@"A",@"sync",nil);
    assert([get(slot(@"A")) isEqual:@"synthetic checkpoint B"]);
    ok(@"A",@"restore",initial);
    acknowledged(@"A");
    ok(@"B",@"sync",nil);
    assert([get(slot(@"B")) isEqual:@"synthetic checkpoint A"]);
    NSLog(@"iCloud upload, hydration and rollback PASS • %.3f s",NSProcessInfo.processInfo.systemUptime-start);
}
int main(int argc,char **argv) {
    @autoreleasepool {
        root=join(NSTemporaryDirectory(),[@"Kairo-Test-" stringByAppendingString:NSUUID.UUID.UUIDString]);
        mkdirs(root);
        if (argc==2 && !strcmp(argv[1],"--icloud")) liveTest();
        else {
            localTest();
            remoteTest();
            safetyTest();
        }
        assert([FM removeItemAtPath:root error:nil]);
        NSLog(@"Vault PASS");
    }
}
