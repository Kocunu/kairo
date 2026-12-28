#import "cloud.h"
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

extern BOOL KSafePath(NSString *);
extern NSString *KPack(NSString *,NSString *);
extern NSString *KUnpack(NSString *,NSString *);
extern NSDictionary<NSString *, NSNumber *> *KSaveInventory(NSString *);

#define FM NSFileManager.defaultManager
static NSString *const unsafe = @"SORA · Unsicherer oder unlesbarer Speicherpfad";
static NSString *const failure = @"SORA · Lokale Sicherung nicht verifiziert";
static NSString *const blank = @"SORA · Leere Spieldaten nach vorhandenem Spielstand · Sicherungen prüfen";
static NSString *join(NSString *p,NSString *c) { return [p stringByAppendingPathComponent:c]; }

static BOOL safe(NSString *path) {
    return path.length>1 && path.isAbsolutePath &&
        [path rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound &&
        ![path.pathComponents containsObject:@".."] && ![path.pathComponents containsObject:@"."] &&
        KSafePath(path);
}

static BOOL hex(NSString *s,NSUInteger n) {
    return s.length==n && [s rangeOfCharacterFromSet:
        [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet].location==NSNotFound;
}

static NSArray *names(NSString *path) {
    if (!safe(path)) return nil;
    struct stat s;
    if (lstat(path.fileSystemRepresentation,&s)) return errno==ENOENT ? @[] : nil;
    if (!S_ISDIR(s.st_mode)) return nil;
    return [FM contentsOfDirectoryAtPath:path error:nil];
}

// Mirrors SORA's title/slot and movie filename convention. A matching title
// is enough to preserve a copy. Only SORA can check the running core identity.
static BOOL slot(NSString *name,NSString *title) {
    NSArray *parts = [name componentsSeparatedByString:@"."];
    if (parts.count!=3 && parts.count!=4) return NO;
    if (![parts[0] isEqual:title] || ![parts.lastObject isEqual:@"CST"]) return NO;
    if (parts.count==4) {
        NSString *movie=parts[1];
        if (![movie hasPrefix:@"MOVIE"] || !hex([movie substringFromIndex:5],16)) return NO;
    }
    NSString *number=parts[parts.count-2];
    return number.length==2 && number.integerValue>=0 && number.integerValue<=13 &&
        [number isEqual:[NSString stringWithFormat:@"%02ld",(long)number.integerValue]];
}

static BOOL header(NSString *path,NSString *title) {
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC);
    if (fd<0) return NO;
    struct stat s;
    unsigned char h[256];
    BOOL ok=!fstat(fd,&s) && S_ISREG(s.st_mode) && s.st_size>256 && s.st_size<=(1LL<<30) &&
        read(fd,h,sizeof(h))==sizeof(h) && !memcmp(h,"CST\x1b",4);
    close(fd);
    if (!ok) return NO;
    uint64_t id;
    memcpy(&id,h+4,8);
    return CFSwapInt64LittleToHost(id)==strtoull(title.UTF8String,NULL,16);
}

// RecoveryStore.entries in SoraSaveRecovery.swift. Recovery folders are
// independent evidence and are never applied or merged by Kairo.
static NSUInteger recoveries(NSString *sora,NSString *title,NSUInteger *bad) {
    NSString *base=join(join(sora,@"Backups"),title);
    NSArray *folders=names(base);
    if (!folders) { ++*bad; return 0; }
    NSUInteger count=0;
    for (NSString *folder in folders) @autoreleasepool {
        if (folder.length!=13 || ![folder isEqual:@(folder.longLongValue).stringValue]) continue;
        NSDictionary *inventory=KSaveInventory(join(join(base,folder),@"data"));
        if (!inventory) ++*bad;
        else if ([inventory.allValues containsObject:@YES]) ++count;
    }
    return count;
}

static NSString *summary(NSDictionary *slots,NSUInteger stock,NSUInteger adapter,NSUInteger bad,NSUInteger copies) {
    NSString *status = !slots.count ? @"Kein Ingame-Spielstand" :
        [slots.allValues containsObject:@YES] ? @"Spieldaten vorhanden" : @"Noch kein Spielstand";
    NSString *recovery=copies ? [NSString stringWithFormat:@" · %lu SORA-Backup%@",(unsigned long)copies,copies==1?@"":@"s"] : @"";
    return [NSString stringWithFormat:@"%@ · Savestates: %lu SORA, %lu Kairo%@%@",status,
            (unsigned long)stock,(unsigned long)adapter,recovery,bad ? @" · ungeprüft" : @""];
}

// Every generation is an immutable directory keyed by the SHA-256 of its
// canonical manifest. Compare slot evidence across history, never mtimes.
static NSString *checkGame(NSString *base,NSString *title,NSDictionary *slots,BOOL primary) {
    NSArray *generations=names(base);
    if (!generations) return unsafe;
    BOOL any=[slots.allValues containsObject:@YES];
    for (NSString *key in generations) @autoreleasepool {
        if ([key hasPrefix:@"."]) continue;
        NSString *path=join(join(base,key),@"manifest.json");
        struct stat st;
        if (!hex(key,64) || !safe(path) || lstat(path.fileSystemRepresentation,&st) ||
            !S_ISREG(st.st_mode) || st.st_size>(32LL<<20) || ![KSHA256(path) isEqual:key]) return failure;
        NSData *bytes=[NSData dataWithContentsOfFile:path];
        id record=bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil] : nil;
        if (![record isKindOfClass:NSDictionary.class] || ![record[@"schema"] isEqual:@1] ||
            ![record[@"title"] isKindOfClass:NSString.class] || !hex(record[@"title"],16) ||
            ![record[@"sha256"] isKindOfClass:NSDictionary.class] ||
            ![record[@"slots"] isKindOfClass:NSDictionary.class]) return failure;
        if (![record[@"title"] isEqual:title]) {
            if (primary) return failure;
            continue;
        }
        for (NSString *name in record[@"slots"]) {
            if (![record[@"slots"][name] isEqual:@YES]) continue;
            if ([slots[name] isEqual:@NO] || !any) return blank;
        }
    }
    return nil;
}

// Two different cartridge dumps can share SORA's title-keyed SDMC path.
// Check evidence from both histories without linking or copying the saves.
static NSString *checkHistory(NSString *base,NSString *title,NSDictionary *slots) {
    NSString *parent=base.stringByDeletingLastPathComponent;
    NSArray *games=names(parent);
    if (!games) return unsafe;
    for (NSString *game in games) {
        if (!hex(game,64)) continue;
        BOOL primary=[game.lowercaseString isEqual:base.lastPathComponent];
        NSString *issue=checkGame(join(parent,game),title,slots,primary);
        if (issue) return issue;
    }
    return nil;
}

static NSString *snapshot(NSString *data,NSDictionary *files,NSDictionary *slots,
                          NSString *title,NSString *base,NSString *stage) {
    NSMutableDictionary *hashes=[NSMutableDictionary dictionary];
    NSString *archive=join(stage,@"data.sav");
    NSString *error=KPack(data,archive);
    if (error && ![error isEqual:@"Leer"]) return error;
    if (!error) {
        // A verified, freshly extracted copy must contain the same slot map.
        NSString *probe=join(stage,@"verify");
        NSString *digest=KSHA256(archive);
        if (!digest || KUnpack(archive,probe) || ![KSaveInventory(probe) isEqual:slots] ||
            ![FM removeItemAtPath:probe error:nil]) return failure;
        NSString *again=join(stage,@"verify.sav");
        if (KPack(data,again) || ![KSHA256(again) isEqual:digest] ||
            ![FM removeItemAtPath:again error:nil]) return failure;
        hashes[@"data.sav"]=digest;
    }
    for (NSString *name in files) @autoreleasepool {
        NSString *source=files[name];
        NSString *digest=KSHA256(source);
        if (!digest || KStage(source,join(stage,name),digest)) return failure;
        hashes[name]=digest;
    }
    if (!hashes.count) return slots.count ? failure : @"";
    for (NSString *name in files) {
        if (![KSHA256(files[name]) isEqual:hashes[name]]) return failure;
    }
    if (![KSaveInventory(data) isEqual:slots]) return failure;
    NSDictionary *record=@{@"schema":@1,@"title":title,@"slots":slots,@"sha256":hashes};
    NSData *encoded=[NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingSortedKeys error:nil];
    NSString *manifest=join(stage,@"manifest.json");
    if (encoded.length>(32ULL<<20) || ![encoded writeToFile:manifest options:NSDataWritingWithoutOverwriting error:nil] ||
        ![[NSData dataWithContentsOfFile:manifest] isEqual:encoded]) return failure;
    NSString *key=KSHA256(manifest);
    if (!key) return failure;
    NSString *dest=join(base,key);
    if (!safe(dest)) return unsafe;
    if (renamex_np(stage.fileSystemRepresentation,dest.fileSystemRepresentation,RENAME_EXCL) && errno!=EEXIST)
        return failure;
    if (!safe(join(dest,@"manifest.json")) || ![KSHA256(join(dest,@"manifest.json")) isEqual:key]) return failure;
    for (NSString *name in hashes) {
        NSString *path=join(dest,name);
        if (!safe(path) || ![KSHA256(path) isEqual:hashes[name]]) return failure;
    }
    return @"";
}

// Worker only. The caller must serialize sessions and exclude external writers.
// inspection returns a single TSV-safe field. No operation writes into SORA.
NSString *KSaveGuard(NSString *root,NSArray<NSString *> *parts) {
    if (parts.count!=5 || ![parts[0] isEqual:@"guard"] || !safe(root) ||
        !safe(parts[2]) || !hex(parts[3],64) || !hex(parts[4],16) ||
        [parts[4] isEqual:@"0000000000000000"]) return unsafe;
    NSString *op=parts[1], *sora=parts[2], *title=parts[4].uppercaseString;
    if (![@[@"inspect",@"inspectIsolated",@"before",@"after"] containsObject:op]) return unsafe;
    NSString *zeros=@"00000000000000000000000000000000";
    NSString *data=join(sora,[NSString stringWithFormat:@"sdmc/Nintendo 3DS/%@/%@/title/%@/%@/data",
        zeros,zeros,[title substringToIndex:8].lowercaseString,[title substringFromIndex:8].lowercaseString]);
    NSDictionary *slots=KSaveInventory(data);
    if (!slots) return unsafe;
    NSMutableDictionary *files=[NSMutableDictionary dictionary];
    NSUInteger stock=0,adapter=0,bad=0;
    for (NSString *folder in @[@"states",@"KairoStates"]) {
        BOOL isolated=[folder isEqual:@"KairoStates"];
        NSString *states=join(sora,folder);
        NSArray *entries=names(states);
        if (!entries) return unsafe;
        for (NSString *name in entries) {
            if (!slot(name.uppercaseString,title)) continue;
            NSString *state=join(states,name);
            if (!safe(state)) return unsafe;
            if (!header(state,title)) { ++bad; continue; }
            if (isolated) ++adapter;
            else ++stock;
            NSString *key=isolated ? [@"adapter-" stringByAppendingString:name] : name;
            files[key]=state;
            NSString *thumb=[name stringByAppendingString:@".png"];
            if (!safe(join(states,thumb))) return unsafe;
            if ([entries containsObject:thumb])
                files[[key stringByAppendingString:@".png"]]=join(states,thumb);
        }
    }
    NSString *base=join(join(root,@"NativeBackups"),parts[3].lowercaseString);
    if ([op hasPrefix:@"inspect"]) {
        if ([op isEqual:@"inspect"]) {
            NSString *issue=checkHistory(base,title,slots);
            if (issue) return issue;
        }
        NSUInteger copies=recoveries(sora,title,&bad);
        return summary(slots,stock,adapter,bad,copies);
    }
    if (bad) return @"SORA · Savestate beschädigt oder falsche Titel-ID";
    NSString *a=sora.stringByResolvingSymlinksInPath.lowercaseString;
    NSString *b=base.stringByResolvingSymlinksInPath.lowercaseString;
    if (!safe(base) || [a isEqual:b] || [b hasPrefix:[a stringByAppendingString:@"/"]] ||
        [a hasPrefix:[b stringByAppendingString:@"/"]]) return unsafe;
    NSString *problem=checkHistory(base,title,slots);
    if (problem) return problem;
    NSString *stage=join(base,[@".tmp-" stringByAppendingString:NSUUID.UUID.UUIDString]);
    if (![FM createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:nil] ||
        mkdir(stage.fileSystemRepresentation,0700)) return failure;
    NSString *issue=snapshot(data,files,slots,title,base,stage);
    [FM removeItemAtPath:stage error:nil];
    return issue;
}
