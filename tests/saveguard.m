#import "../native/cloud.h"
#import <assert.h>
#import <unistd.h>

extern NSString *KSaveGuard(NSString *,NSArray *);
extern NSString *KSavePayload(NSString *);
extern NSString *KSaveCompared(NSString *,NSString *);
extern NSString *KPack(NSString *,NSString *);
extern NSString *KUnpack(NSString *,NSString *);
#define FM NSFileManager.defaultManager
static NSString *const title=@"0004000000abcdef";
static NSString *const game=@"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
static NSString *join(NSString *p,NSString *c) { return [p stringByAppendingPathComponent:c]; }
static void mkdirs(NSString *p) {
    assert([FM createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:nil]);
}
static void put(NSString *p,NSData *bytes) {
    mkdirs(p.stringByDeletingLastPathComponent);
    assert([bytes writeToFile:p atomically:YES]);
}
static NSArray *names(NSString *path) {
    NSArray *a=[FM contentsOfDirectoryAtPath:path error:nil];
    assert(a);
    return a;
}
static NSString *guard(NSString *root,NSString *op) {
    return KSaveGuard(root,@[@"guard",op,join(root,@"SORA"),game,title]);
}
static NSData *blob(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }
static NSData *readFile(NSString *path) { return [NSData dataWithContentsOfFile:path]; }
static void erase(NSString *path) { assert([FM removeItemAtPath:path error:nil]); }

static void restoreTest(NSString *root) {
    NSString *staged=join(root,@"saved"), *work=join(root,@"working");
    NSString *name=@"00000001/slot.bin";
    put(join(work,name),blob(@"progress"));
    NSString *head=join(root,@"head.sav");
    assert(!KPack(work,head));
    assert(!KSaveCompared(work,head));
    assert(KSaveCompared(work,join(root,@"missing.sav")));
    put(join(staged,@"00000001.metadata"),blob(@"format"));
    assert([KSavePayload(staged) isEqual:@"empty"]);
    for (int i=0;i<4;i++) {
        if (i==1) put(join(staged,name),NSData.data);
        if (i==2) put(join(staged,name),[NSMutableData dataWithLength:70001]);
        if (i==3) put(join(staged,@"00000001/global"),blob(@"global"));
        NSString *file=join(root,[NSString stringWithFormat:@"%d.sav",i]);
        assert(!KPack(staged,file));
        NSUInteger count=names(root).count;
        assert([KSaveCompared(staged,head) containsString:@"Leerdaten"]);
        assert(names(root).count==count);
        assert([KUnpack(file,work) containsString:@"Leerdaten"]);
        assert([readFile(join(work,name)) isEqual:blob(@"progress")]);
    }
    put(join(staged,name),blob(@"older"));
    assert(!KSaveCompared(staged,head));
    put(head,blob(@"damaged"));
    assert(KSaveCompared(staged,head));
    NSString *other=join(root,@"older.sav");
    assert(!KPack(staged,other) && !KUnpack(other,work));
    assert([readFile(join(work,name)) isEqual:blob(@"older")]);
}

int main(void) {
 @autoreleasepool {
    NSString *root=join(NSTemporaryDirectory().stringByResolvingSymlinksInPath,NSUUID.UUID.UUIDString);
    NSString *sora=join(root,@"SORA");
    NSString *dir=join(sora,@"sdmc/Nintendo 3DS/00000000000000000000000000000000/00000000000000000000000000000000/title/00040000/00abcdef/data");
    NSString *slot=join(dir,@"00000001/slot.bin");
    NSString *base=join(join(root,@"NativeBackups"),game);
    NSString *state=join(sora,@"states/0004000000ABCDEF.01.cst");
    mkdirs(sora);
    assert([KSavePayload(dir) isEqual:@"empty"]);
    assert([guard(root,@"inspect") containsString:@"Kein Ingame"]);
    assert(![FM fileExistsAtPath:base]);
    assert(!guard(root,@"before").length);
    assert(!names(base).count);
    assert(KSaveGuard(root,@[@"guard",@"before",sora,@"../",title]).length);
    assert(KSaveGuard(root,@[@"guard",@"before",sora,game,@"0000000000000000"]).length);
    assert(KSaveGuard(root,@[@"guard",@"before",join(sora,@"../SORA"),game,title]).length);
    assert(KSaveGuard(sora,@[@"guard",@"before",sora,game,title]).length);
    assert(guard(root,@"remove").length);
    put(join(dir,@"00000001.metadata"),blob(@"synthetic format"));
    put(slot,[NSMutableData dataWithLength:90000]);
    assert([KSavePayload(dir) isEqual:@"zero"]);
    assert([guard(root,@"inspect") containsString:@"Noch kein Spielstand"]);
    assert(!guard(root,@"before").length);
    assert(names(base).count==1);
    put(slot,blob(@"progress"));
    NSMutableData *header=[NSMutableData dataWithLength:257];
    memcpy(header.mutableBytes,"CST\x1b",4);
    uint64_t id=CFSwapInt64HostToLittle(0x0004000000abcdefULL);
    memcpy((char *)header.mutableBytes+4,&id,8);
    put(state,header);
    put([state stringByAppendingString:@".png"],blob(@"preview"));
    put(join(sora,@"states/0004000000000001.01.cst"),blob(@"other game"));
    assert([guard(root,@"inspect") containsString:@"1 SORA, 0 Kairo"]);
    NSString *alias=join(sora,@"KairoStates/0004000000ABCDEF.01.cst");
    NSMutableData *adapter=[header mutableCopy];
    [adapter appendData:blob(@"adapter")];
    put(alias,adapter);
    put([alias stringByAppendingString:@".png"],blob(@"preview2"));
    put(join(sora,@"KairoStates/0004000000ABCDEF.13.cst"),adapter);
    assert([guard(root,@"inspect") containsString:@"1 SORA, 2 Kairo"]);
    put(join(sora,@"Backups/0004000000ABCDEF/1700000000000/data/00000001/slot.bin"),blob(@"backup"));
    put(join(sora,@"Backups/0004000000ABCDEF/1700000000001/data/00000001/slot.bin"),NSData.data);
    put(join(sora,@"Backups/0004000000ABCDEF/1700000000002/extdata/slot.bin"),blob(@"unrelated"));
    assert([guard(root,@"inspect") containsString:@"1 SORA-Backup"]);
    assert(guard(root,@"inspect").length<=95);
    NSString *movie=join(sora,@"KairoStates/0004000000ABCDEF.movie0000000012345678.11.cst");
    put(movie,adapter);
    assert([guard(root,@"inspect") containsString:@"1 SORA, 3 Kairo"]);
    NSMutableData *wrong=[header mutableCopy];
    ((unsigned char *)wrong.mutableBytes)[4]^=1;
    put(movie,wrong);
    assert([guard(root,@"inspect") containsString:@"ungeprüft"]);
    assert(guard(root,@"before").length);
    erase(movie);
    NSString *separate=join(sora,@"KairoStates"),*original=join(sora,@"states");
    NSString *old=join(root,@"old");
    assert([FM moveItemAtPath:separate toPath:old error:nil]);
    assert(!symlink(original.fileSystemRepresentation,separate.fileSystemRepresentation));
    assert(guard(root,@"before").length);
    erase(separate);
    assert([FM moveItemAtPath:old toPath:separate error:nil]);
    assert(!guard(root,@"after").length);
    assert(!guard(root,@"before").length);
    assert(names(base).count==2);
    NSString *latest=nil;
    for (NSString *name in names(base)) {
        NSString *p=join(base,name);
        assert([KSHA256(join(p,@"manifest.json")) isEqual:name]);
        if ([FM fileExistsAtPath:join(p,state.lastPathComponent)]) latest=p;
    }
    assert(latest && names(latest).count==7);
    assert([readFile(join(latest,@"adapter-0004000000ABCDEF.01.cst")) isEqual:adapter]);
    assert([readFile(join(latest,@"adapter-0004000000ABCDEF.13.cst")) isEqual:adapter]);
    assert([readFile(join(latest,@"adapter-0004000000ABCDEF.01.cst.png")) isEqual:blob(@"preview2")]);
    NSString *copy=join(latest,state.lastPathComponent);
    assert([readFile(copy) isEqual:header]);
    NSString *archive=join(latest,@"data.sav");
    NSString *restore=join(root,@"roundtrip");
    assert(!KUnpack(archive,restore));
    assert([readFile(join(restore,@"00000001/slot.bin")) isEqual:blob(@"progress")]);
    put(slot,NSData.data);
    assert([guard(root,@"after") containsString:@"Leere"]);
    NSString *alternate=[@"f" stringByPaddingToLength:64 withString:@"f" startingAtIndex:0];
    assert([KSaveGuard(root,@[@"guard",@"before",sora,alternate,title]) containsString:@"Leere"]);
    assert(!KSaveGuard(root,@[@"guard",@"before",sora,alternate,@"0004000000000002"]).length);
    put(join(dir,@"00000001/other"),blob(@"nonempty"));
    assert([guard(root,@"inspect") containsString:@"Leere"]);
    assert(![guard(root,@"inspectIsolated") containsString:@"Leere"]);
    assert([guard(root,@"before") containsString:@"Leere"]);
    erase(join(dir,@"00000001"));
    assert([guard(root,@"inspect") containsString:@"Leere"]);
    assert(![guard(root,@"inspectIsolated") containsString:@"Leere"]);
    assert([guard(root,@"before") containsString:@"Leere"]);
    assert(names(base).count==2);
    put(slot,blob(@"progress"));
    put(state,blob(@"bad"));
    assert([guard(root,@"inspect") containsString:@"ungeprüft"]);
    assert(guard(root,@"before").length);
    erase(state);
    assert(!symlink(copy.fileSystemRepresentation,state.fileSystemRepresentation));
    assert(guard(root,@"before").length);
    erase(state);
    put(state,header);
    put(copy,blob(@"damaged"));
    assert(guard(root,@"before").length);
    assert([readFile(copy) isEqual:blob(@"damaged")]);
    assert([readFile(state) isEqual:header]);
    erase(slot);
    assert(!symlink(state.fileSystemRepresentation,slot.fileSystemRepresentation));
    assert([KSavePayload(dir) isEqual:@"error"]);
    assert(guard(root,@"before").length);
    erase(slot);
    NSString *redirect=join(root,@"redirect");
    mkdirs(redirect);
    NSString *path=join(root,@"NativeBackups");
    assert([FM moveItemAtPath:path toPath:join(root,@"prior") error:nil]);
    assert(!symlink(redirect.fileSystemRepresentation,path.fileSystemRepresentation));
    assert(guard(root,@"before").length && names(redirect).count==0);
    restoreTest(root);
    erase(root);
    NSLog(@"Save guard PASS");
 }
}
