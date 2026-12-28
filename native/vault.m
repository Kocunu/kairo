#import "cloud.h"
#import <CommonCrypto/CommonDigest.h>
#include <fcntl.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

extern BOOL KSafePath(NSString *);
extern NSDictionary *KSaveInventory(NSString *);

// Worker only. Blood selects the local runtime and save scope. Remote manifests
// never choose a program, account, working directory or absolute path.
#define FM NSFileManager.defaultManager
static NSString *const invalid = @"Sicherung nicht verifiziert";
static NSString *const unsafe = @"Unsicherer Spielstandpfad";
static NSString *const busy = @"Spielstand wird verwendet oder hat sich geändert";
static NSString *const conflict = @"Synchronisationskonflikt";
static NSString *const pending = @"Zur Synchronisation vorgemerkt";
static NSString *const locked = @"Speicherplatz oder Schreibrechte prüfen";
static NSString *const blank = @"Leere Daten würden einen Spielstand ersetzen";
static NSString *const incomplete = @"Unvollständige Versionshistorie";
static NSString *join(NSString *p,NSString *c) { return [p stringByAppendingPathComponent:c]; }
static BOOL kind(id x, Class c) { return [x isKindOfClass:c]; }
static BOOL token(id x) {
    if (!kind(x,NSString.class) || ![x length] || [x length]>128 || [x hasPrefix:@"."]) return NO;
    NSCharacterSet *set=[NSCharacterSet characterSetWithCharactersInString:
        @"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-+._"];
    return [x rangeOfCharacterFromSet:set.invertedSet].location==NSNotFound;
}
static BOOL digest(id x) {
    if (!kind(x,NSString.class) || [x length]!=64) return NO;
    return [x rangeOfCharacterFromSet:
        [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location==NSNotFound;
}
static BOOL clean(NSString *path) {
    return path.length>1 && path.isAbsolutePath && ![path.pathComponents containsObject:@".."] &&
        ![path.pathComponents containsObject:@"."] &&
        [path rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound && KSafePath(path);
}
static BOOL overlap(NSString *a,NSString *b) {
    NSString *left=[a.stringByResolvingSymlinksInPath.lowercaseString stringByAppendingString:@"/"];
    NSString *right=[b.stringByResolvingSymlinksInPath.lowercaseString stringByAppendingString:@"/"];
    return [left hasPrefix:right] || [right hasPrefix:left];
}
static BOOL local(NSString *path) {
    while (path.length>1 && ![FM fileExistsAtPath:path]) path=path.stringByDeletingLastPathComponent;
    return ![FM isUbiquitousItemAtURL:[NSURL fileURLWithPath:path]];
}
static BOOL regular(NSString *p,NSUInteger limit) {
    struct stat s;
    return clean(p) && !lstat(p.fileSystemRepresentation,&s) && S_ISREG(s.st_mode) &&
        s.st_nlink==1 && s.st_size>=0 && (uint64_t)s.st_size<=limit;
}
static BOOL mkdirs(NSString *p) {
    return clean(p) && [FM createDirectoryAtPath:p withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:nil];
}
static NSString *hash(NSData *bytes) {
    unsigned char h[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes,(CC_LONG)bytes.length,h);
    NSMutableString *s=[NSMutableString string];
    for (unsigned i=0;i<sizeof(h);i++) [s appendFormat:@"%02x",h[i]];
    return s;
}
static NSData *encode(NSDictionary *m) {
    return [NSJSONSerialization dataWithJSONObject:m options:NSJSONWritingSortedKeys error:nil];
}
static NSString *record(NSString *base,NSString *key) {
    return join(join(base,@"History"),[key stringByAppendingString:@".json"]);
}
static NSString *blob(NSString *base,NSString *key) {
    return join(join(base,@"Objects"),[key stringByAppendingString:@".bin"]);
}
static BOOL deviceFile(NSString *name) {
    return [@[@"enhancedinputusersettings",@"enhancedinputusersettings.sav",@"optionsavedata",
        @"optionsavedata.sav",@".ds_store"] containsObject:name.lowercaseString];
}
static BOOL relative(id path) {
    if (!kind(path,NSString.class) || ![path length] || [path length]>1023 || [path hasPrefix:@"/"] ||
        [path rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound ||
        [path rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@":\\"]].location!=NSNotFound)
        return NO;
    NSArray *parts=[path componentsSeparatedByString:@"/"];
    if (parts.count>32 || deviceFile(parts.firstObject)) return NO;
    for (NSString *p in parts)
        if (!p.length || [p isEqual:@"."] || [p isEqual:@".."] || [p isEqual:@".DS_Store"] ||
            [p lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>255) return NO;
    return YES;
}

// A map entry is [] for directories or [sha256, byteCount, containsPayload].
// Use the existing inventory bounds and blank-slot detector before reading.
static NSDictionary *tree(NSString *path) {
    NSDictionary *slots=KSaveInventory(path);
    if (!slots) return nil;
    if (![FM fileExistsAtPath:path]) return @{};
    NSMutableDictionary *files=[NSMutableDictionary dictionary];
    NSMutableArray *queue=[NSMutableArray arrayWithObject:@""];
    for (NSUInteger i=0;i<queue.count;i++) {
        NSString *dir=queue[i];
        NSArray *children=[FM contentsOfDirectoryAtPath:join(path,dir) error:nil];
        if (!children) return nil;
        for (NSString *child in children) @autoreleasepool {
            if ([child isEqual:@".DS_Store"]) continue;
            NSString *key=dir.length ? join(dir,child) : child;
            NSString *file=join(path,key);
            struct stat st;
            if (lstat(file.fileSystemRepresentation,&st) || files.count>=4096) return nil;
            if (deviceFile(key) && S_ISREG(st.st_mode)) continue;
            if (!relative(key)) return nil;
            if (S_ISDIR(st.st_mode)) {
                files[key]=@[];
                [queue addObject:key];
            } else {
                if (!S_ISREG(st.st_mode) || st.st_nlink!=1 || !local(file)) return nil;
                NSString *sha=KSHA256(file);
                if (!sha) return nil;
                NSString *slot=key.lowercaseString.precomposedStringWithCanonicalMapping;
                files[key]=@[sha,@(st.st_size),slots[slot] ?: @NO];
            }
        }
    }
    return files;
}
static BOOL validMap(NSDictionary *map) {
    if (!kind(map,NSDictionary.class) || map.count>4096) return NO;
    NSMutableSet *seen=[NSMutableSet set];
    int64_t left=512LL<<20;
    for (NSString *name in map) {
        if (!relative(name)) return NO;
        NSString *canon=name.lowercaseString.precomposedStringWithCanonicalMapping;
        if ([seen containsObject:canon]) return NO;
        [seen addObject:canon];
        NSString *parent=name.stringByDeletingLastPathComponent;
        if (parent.length && ![map[parent] isEqual:@[]]) return NO;
        NSArray *entry=map[name];
        if (!kind(entry,NSArray.class)) return NO;
        if (!entry.count) continue;
        if (entry.count!=3 || !digest(entry[0]) || !kind(entry[1],NSNumber.class) ||
            !kind(entry[2],NSNumber.class) || [entry[1] longLongValue]<0 ||
            [entry[1] longLongValue]>left) return NO;
        left-=[entry[1] longLongValue];
    }
    return YES;
}
static BOOL playable(NSDictionary *map) {
    for (NSArray *v in map.allValues) if (v.count && [v[2] boolValue]) return YES;
    return NO;
}
static BOOL downgrade(NSDictionary *old, NSDictionary *next, BOOL automated) {
    if (playable(old) && !playable(next)) return YES;
    NSMutableDictionary *incoming=[NSMutableDictionary dictionary];
    for (NSString *name in next) incoming[name.lowercaseString.precomposedStringWithCanonicalMapping]=next[name];
    for (NSString *name in old) {
        NSArray *a=old[name], *b=incoming[name.lowercaseString.precomposedStringWithCanonicalMapping];
        if (a.count && [a[2] boolValue] && (b || automated) && (!b.count || ![b[2] boolValue])) return YES;
    }
    return NO;
}
#if defined(__arm64__)
static NSString *const arch=@"arm64";
#elif defined(__x86_64__)
static NSString *const arch=@"x86_64";
#else
static NSString *const arch=@"unknown";
#endif
static BOOL valid(NSDictionary *m,NSDictionary *scope) {
    if (!kind(m,NSDictionary.class) || ![m[@"scope"] isEqual:scope] || ![m[@"schema"] isEqual:@1] ||
        !token(m[@"device"]) || !digest(m[@"installation"]) || ![m[@"architecture"] isEqual:arch] ||
        !kind(m[@"created"],NSNumber.class) || [m[@"created"] doubleValue]<=0 ||
        [m[@"created"] doubleValue]>32503680000.0 || !kind(m[@"parents"],NSArray.class) ||
        [m[@"parents"] count]>128 || !validMap(m[@"files"]) || !playable(m[@"files"])) return NO;
    for (id p in m[@"parents"]) if (!digest(p)) return NO;
    return YES;
}
static NSDictionary *readRecord(NSString *p, NSString *key,NSDictionary *scope) {
    if (!regular(p,8<<20)) return nil;
    NSData *bytes=[NSData dataWithContentsOfFile:p];
    if (!bytes || ![hash(bytes) isEqual:key]) return nil;
    NSDictionary *m=[NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil];
    return valid(m,scope)?m:nil;
}
static NSArray *tips(NSDictionary *all) {
    NSMutableSet *set=[NSMutableSet setWithArray:all.allKeys];
    for (NSDictionary *m in all.allValues) {
        for (NSString *key in m[@"parents"]) {
            if (!all[key]) return nil;
            [set removeObject:key];
        }
    }
    return [set.allObjects sortedArrayUsingSelector:@selector(compare:)];
}
static NSString *copyObject(NSString *from,NSString *to,NSString *key,BOOL upload) {
    if (!clean(from) || !clean(to)) return unsafe;
    if ([FM fileExistsAtPath:to] && !upload)
        return regular(to,512<<20) && [KSHA256(to) isEqual:key] ? nil:invalid;
    return upload ? KPublishVerified(from,to,key) : KStage(from,to,key);
}
static NSString *objects(NSDictionary *files,NSString *from,NSString *to,BOOL upload,BOOL working) {
    NSMutableSet *done=[NSMutableSet set];
    for (NSString *name in files) @autoreleasepool {
        NSArray *entry=files[name];
        if (!entry.count || [done containsObject:entry[0]]) continue;
        NSString *key=entry[0], *src=working ? join(from,name) : blob(from,key);
        NSString *err=copyObject(src,blob(to,key),key,upload);
        if (err) return err;
        [done addObject:key];
    }
    return nil;
}

// Stage records by digest. A missing parent, corrupt object or provider
// conflict prevents application. Publish objects first, then the manifest.
static NSString *collect(NSString *base,NSString *remote,NSDictionary *scope,NSMutableDictionary *all) {
    NSString *source=remote ?: base;
    NSString *dir=join(source,@"History");
    if (!clean(dir)) return unsafe;
    if (![FM fileExistsAtPath:dir]) return nil;
    NSArray *names=[FM contentsOfDirectoryAtPath:dir error:nil];
    if (!names || names.count>20000) return incomplete;
    NSMutableArray *incoming=[NSMutableArray array];
    for (NSString *name in names) @autoreleasepool {
        if ([name isEqual:@".DS_Store"] || [name hasPrefix:@".kairo-"]) continue;
        NSString *key=name.stringByDeletingPathExtension;
        if (!digest(key) || ![name.pathExtension isEqual:@"json"]) return incomplete;
        NSString *src=record(source,key);
        if (!clean(src)) return unsafe;
        if (remote) {
            NSString *state=KStatus(src);
            if ([state isEqual:conflict]) return conflict;
            if (all[key]) {
                if ([state isEqual:@"Lokal gespeichert"] && ![readRecord(src,key,scope) isEqual:all[key]]) return invalid;
                continue;
            }
            NSString *err=KFetch(src);
            if (err) return err;
        }
        NSDictionary *m=readRecord(src,key,scope);
        if (!m) return invalid;
        if (remote) {
            NSString *err=objects(m[@"files"],source,base,NO,NO);
            if (err) return err;
            [incoming addObject:key];
        }
        all[key]=m;
    }
    if (!tips(all)) return incomplete;
    // Install parents first. A stopped download must leave a usable local graph.
    NSMutableSet *waiting=[NSMutableSet setWithArray:incoming];
    while (waiting.count) {
        NSUInteger start=waiting.count;
        for (NSString *key in waiting.allObjects) {
            BOOL ready=YES;
            for (NSString *parent in all[key][@"parents"]) if ([waiting containsObject:parent]) ready=NO;
            if (!ready) continue;
            NSString *err=copyObject(record(source,key),record(base,key),key,NO);
            if (err) return err;
            [waiting removeObject:key];
        }
        if (start==waiting.count) return incomplete;
    }
    return nil;
}
static NSString *publish(NSString *base, NSString *remote, NSDictionary *all) {
    for (NSString *key in all) @autoreleasepool {
        NSString *dst=record(remote,key);
        if (!clean(dst)) return unsafe;
        if ([FM fileExistsAtPath:dst]) {
            if ([KStatus(dst) isEqual:conflict]) return conflict;
            for (NSArray *v in [all[key][@"files"] allValues]) {
                if (!v.count) continue;
                NSString *p=blob(remote,v[0]);
                if (!clean(p)) return unsafe;
                if (![FM fileExistsAtPath:p]) {
                    NSString *err=copyObject(blob(base,v[0]),p,v[0],YES);
                    if (err) return err;
                }
            }
            continue;
        }
        NSString *err=objects(all[key][@"files"],base,remote,YES,NO);
        if (!err) err=copyObject(record(base,key),dst,key,YES);
        if (err) return err;
    }
    return nil;
}
static NSString *observation(NSString *remote, NSString *key,NSDictionary *m) {
    if (!remote) return @"Lokal gespeichert";
    NSString *marker=record(remote,key);
    if (!clean(marker) || ![FM fileExistsAtPath:marker]) return pending;
    NSString *status=KStatus(marker);
    if (![status isEqual:@"Upload bestätigt"]) return status;
    for (NSArray *v in [m[@"files"] allValues]) {
        if (!v.count) continue;
        NSString *path=blob(remote,v[0]);
        if (!clean(path)) return unsafe;
        status=KStatus(path);
        if (![status isEqual:@"Upload bestätigt"]) return status;
    }
    return status;
}
static NSString *history(NSString *remote,NSDictionary *all,NSString *current) {
    NSArray *order=[all.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *x,NSString *y) {
        NSComparisonResult r=[all[y][@"created"] compare:all[x][@"created"]];
        return r==NSOrderedSame?[x compare:y]:r;
    }];
    NSMutableArray *rows=[NSMutableArray array];
    NSDateFormatter *fmt=[NSDateFormatter new];
    fmt.locale=[NSLocale localeWithLocaleIdentifier:@"de_DE"];
    fmt.dateFormat=@"dd.MM.yyyy HH:mm:ss";
    NSArray *branches=tips(all);
    for (NSString *key in order) {
        NSDictionary *m=all[key];
        int64_t size=0;
        for (NSArray *v in [m[@"files"] allValues]) if (v.count) size+=[v[1] longLongValue];
        NSString *status=observation(remote,key,m);
        if (branches.count>1 && [branches containsObject:key]) status=[@"Zweig · " stringByAppendingString:status];
        if ([key isEqual:current]) status=[@"Aktiv · " stringByAppendingString:status];
        NSString *stamp=[fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:[m[@"created"] doubleValue]]];
        NSString *bytes=[NSByteCountFormatter stringFromByteCount:size countStyle:NSByteCountFormatterCountStyleFile];
        NSString *parents=[m[@"parents"] count] ? [m[@"parents"] componentsJoinedByString:@","] : @"-";
        [rows addObject:[@[key,stamp,bytes,m[@"device"],m[@"scope"][@"version"],status,parents]
            componentsJoinedByString:@"\t"]];
    }
    return [rows componentsJoinedByString:@"\n"];
}
static NSDictionary *snapshot(NSDictionary *scope,NSString *device,NSDictionary *files,NSArray *parents) {
    NSString *identity=[NSString stringWithFormat:@"%@/%@/%@",device,scope[@"game"],scope[@"runtime"]];

    return @{@"schema":@1,@"scope":scope,@"installation":hash([identity dataUsingEncoding:NSUTF8StringEncoding]),
             @"architecture":arch,@"device":device,@"created":@(NSDate.date.timeIntervalSince1970),
             @"parents":parents,@"files":files};
}
static NSString *setCurrent(NSString *base,NSString *key) {
    NSString *cursor=join(base,@"Current");
    return clean(cursor) && [key writeToFile:cursor atomically:YES encoding:NSUTF8StringEncoding error:nil] ? nil:locked;
}
static NSString *commit(NSString *base,NSDictionary *scope,NSMutableDictionary *all,NSDictionary *m) {
    if (!valid(m,scope)) return invalid;
    NSData *bytes=encode(m);
    if (!bytes || bytes.length>(8<<20)) return invalid;
    NSString *key=hash(bytes),*dest=record(base,key);
    if (!mkdirs(dest.stringByDeletingLastPathComponent) || !clean(dest)) return unsafe;
    if (![FM fileExistsAtPath:dest] &&
        ![bytes writeToFile:dest options:NSDataWritingWithoutOverwriting error:nil]) return locked;
    if (![readRecord(dest,key,scope) isEqual:m]) return invalid;
    all[key]=m;
    return setCurrent(base,key);
}
static NSString *stageFiles(NSString *base,NSDictionary *files,NSString *stage) {
    for (NSString *name in files) @autoreleasepool {
        NSString *dest=join(stage,name);
        NSArray *entry=files[name];
        if (!entry.count) {
            if (!mkdirs(dest)) return locked;
            continue;
        }
        NSString *src=blob(base,entry[0]);
        if (!regular(src,512<<20)) return invalid;
        NSString *error=copyObject(src,dest,entry[0],NO);
        if (error) return error;
    }
    // Repeat the independent blank-slot and whole-tree checks on disk.
    if (![tree(stage) isEqual:files]) return invalid;
    return nil;
}
static NSString *replace(NSString *base,NSString *data,NSDictionary *prior,NSDictionary *next,
                         NSDictionary *scope,NSMutableDictionary *all,NSString *existing) {
    if (downgrade(prior,next[@"files"],existing!=nil)) return blank;
    NSString *parent=data.stringByDeletingLastPathComponent;
    if (!mkdirs(parent)) return locked;
    NSString *stage=join(parent, [@"Kairo-Backup-" stringByAppendingString:NSUUID.UUID.UUIDString]);
    if (mkdir(stage.fileSystemRepresentation,0700)) return locked;
    BOOL replaced=NO;
    @try {
        NSString *err=stageFiles(base,next[@"files"],stage);
        if (err) return err;
        BOOL had=[FM fileExistsAtPath:data];
        if (had) {
            NSArray *names=[FM contentsOfDirectoryAtPath:data error:nil];
            if (!names) return busy;
            for (NSString *name in names) if (deviceFile(name)) {
                NSString *p=join(data,name);
                if (!regular(p,512<<20) || ![FM copyItemAtPath:p toPath:join(stage,name) error:nil] ||
                    ![KSHA256(p) isEqual:KSHA256(join(stage,name))]) return busy;
            }
        }
        if (![tree(data) isEqual:prior]) return busy;
        NSString *journal=join(base,@"Pending");
        NSData *bytes=encode(@{@"record":next,@"id":existing ?: @""});
        if (!bytes || !clean(journal) || ![bytes writeToFile:journal options:NSDataWritingWithoutOverwriting error:nil])
            return locked;
        if (renamex_np(stage.fileSystemRepresentation,data.fileSystemRepresentation,had?RENAME_SWAP:RENAME_EXCL)) {
            unlink(journal.fileSystemRepresentation);
            return locked;
        }
        replaced=YES;
        if (had && ![tree(stage) isEqual:prior]) {
            if ([tree(data) isEqual:next[@"files"]] &&
                !renamex_np(stage.fileSystemRepresentation,data.fileSystemRepresentation,RENAME_SWAP))
                unlink(journal.fileSystemRepresentation);
            return busy;
        }
        if (![tree(data) isEqual:next[@"files"]]) return invalid;
        err=existing ? setCurrent(base,existing) : commit(base,scope,all,next);
        if (err) return err;
        return unlink(journal.fileSystemRepresentation) ? locked:nil;
    } @finally {
        if (!replaced) [FM removeItemAtPath:stage error:nil];
    }
}

static NSString *run(NSString *root,NSArray *p,NSDictionary *scope,NSString *base,NSString *remote) {
    NSString *op=p[1], *device=p[6], *data=p[7], *value=p[9];
    NSString *cursor=join(base,@"Current"), *journal=join(base,@"Pending");
    if (!clean(cursor) || !clean(journal)) return unsafe;
    NSMutableDictionary *all=[NSMutableDictionary dictionary];
    NSString *err=collect(base,nil,scope,all);
    if (err) return err;
    NSString *active=nil;
    if ([FM fileExistsAtPath:cursor]) {
        if (!regular(cursor,64)) return invalid;
        active=[NSString stringWithContentsOfFile:cursor encoding:NSUTF8StringEncoding error:nil];
        if (!digest(active) || !all[active]) return incomplete;
    }
    BOOL interrupted=[FM fileExistsAtPath:journal];
    if ([op isEqual:@"audit"]) {
        if (interrupted) return @"Wiederherstellung prüfen";
        if (!active) return nil;
        NSDictionary *live=tree(data);
        if (!live) return unsafe;
        return [live isEqual:all[active][@"files"]] ? nil : @"Lokale Änderungen · Sicherung prüfen";
    }
    if ([op isEqual:@"status"]) {
        if (interrupted) return @"Wiederherstellung prüfen";
        if (tips(all).count>1) return conflict;
        return active?observation(remote,active,all[active]):@"Noch keine Sicherung";
    }
    if ([op isEqual:@"history"]) return history(remote,all,active);
    if ([op isEqual:@"export"]) {
        if (!digest(value) || !all[value]) return invalid;
        NSString *target=join(join(join(root,@"Exports"),p[2]),value);
        if (!clean(target) || overlap(target,data)) return unsafe;
        err=objects(all[value][@"files"],base,target,NO,NO);
        if (err) return err;
        return copyObject(record(base,value),join(target,@"manifest.json"),value,NO);
    }
    BOOL restore=[op isEqual:@"restore"], importing=[op isEqual:@"import"];
    BOOL preflight=[op isEqual:@"before"] || [op isEqual:@"sync"];
    if (restore && (!digest(value) || !all[value])) return invalid;
    if (!mkdirs(base)) return locked;
    NSDictionary *working=tree(data);
    if (!working || !validMap(working)) return unsafe;
    if (interrupted) {
        if (!regular(journal,9<<20)) return invalid;
        NSData *bytes=[NSData dataWithContentsOfFile:journal];
        NSDictionary *j=bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil] : nil;
        if (!kind(j,NSDictionary.class) || !valid(j[@"record"],scope) || !kind(j[@"id"],NSString.class)) return invalid;
        NSDictionary *m=j[@"record"];
        for (NSString *parent in m[@"parents"]) if (!all[parent]) return incomplete;
        if ([working isEqual:m[@"files"]]) {
            if ([j[@"id"] length]) {
                if (![all[j[@"id"]] isEqual:m]) return invalid;
                active=j[@"id"];
                err=setCurrent(base,active);
            } else {
                err=commit(base,scope,all,m);
                active=hash(encode(m));
            }
            if (err) return err;
        } else if (active ? ![working isEqual:all[active][@"files"]] : playable(working)) {
            return @"Wiederherstellung unterbrochen · Daten manuell prüfen";
        }
        if (unlink(journal.fileSystemRepresentation)) return locked;
    }
    NSDictionary *previous=active ? all[active][@"files"] : nil;
    BOOL degraded=downgrade(previous,working,NO);
    if (degraded && !restore) return blank;
    // Explicit recovery keeps the outgoing tree beside the restored one.
    // A partially empty checkpoint must never become a branch or sync head.
    if (!degraded && playable(working)) {
        // Re-hash existing local objects as well as newly copied files.
        err=objects(working,data,base,NO,YES);
        if (err) return err;
        if (![working isEqual:previous]) {
            [NSThread sleepForTimeInterval:0.15];
            if (![tree(data) isEqual:working]) return busy;
            NSDictionary *snapshotRecord=snapshot(scope,device,working,active ? @[active] : @[]);
            err=commit(base,scope,all,snapshotRecord);
            if (err) return err;
            active=hash(encode(snapshotRecord));
        }
    }
    // Restores resolve only the locally inspected branches. Concurrent remote
    // writes stay independent and must be fetched before they can be resolved.
    if (restore || importing) {
        NSDictionary *selected=all[value];
        if (importing) {
            if (!clean(value) || !digest(value.lastPathComponent) || overlap(value,data)) return unsafe;
            if (tips(all).count>1) return conflict;
            selected=readRecord(join(value,@"manifest.json"),value.lastPathComponent,scope);
            if (!selected) return @"Sicherung beschädigt oder inkompatibel";
            err=objects(selected[@"files"],value,base,NO,NO);
            if (err) return err;
        }
        NSDictionary *next=snapshot(scope,device,selected[@"files"],tips(all));
        if (!valid(next,scope)) return invalid;
        err=replace(base,data,working,next,scope,all,nil);
        if (err) return err;
        active=hash(encode(next));
        working=next[@"files"];
    }
    BOOL available=remote && [FM fileExistsAtPath:p[8]];
    if (available) {
        err=collect(base,remote,scope,all);
        if (err) return err;
        err=publish(base,remote,all);
        if (err) return err;
    } else if (remote && [op isEqual:@"sync"]) {
        return pending;
    }
    NSArray *heads=tips(all);
    if (!heads) return incomplete;
    if (heads.count>1) return conflict;
    if (preflight && available && heads.count && ![heads.firstObject isEqual:active]) {
        NSString *key=heads.firstObject;
        NSDictionary *next=all[key];
        if ([next[@"files"] isEqual:working]) return setCurrent(base,key);
        return replace(base,data,working,next,scope,all,key);
    }
    return nil;
}

// The caller holds the Kairo worker lock and checks external process activity.
// REN additionally serializes its own commits with an adjacent save.lock.
NSString *KVault(NSString *root,NSArray<NSString *> *parts) {
    if ((parts.count!=10 && parts.count!=11) || ![parts[0] isEqual:@"vault"] || !digest(parts[2]) ||
        !clean(root) || !local(root) || !clean(parts[7]) || !local(parts[7])) return unsafe;
    NSString *op=parts[1], *data=parts[7], *cloud=parts[8];
    if (![@[@"before",@"after",@"backup",@"sync",@"restore",@"export",@"import",@"history",@"status",@"audit"]
        containsObject:op]) return @"Unbekannte Sicherungsaktion";
    for (NSUInteger i=3;i<=6;i++) if (!token(parts[i])) return @"Spielprofil nicht eindeutig";
    NSString *edition=parts.count==11 ? parts[10] : parts[2];
    if (!token(edition)) return unsafe;
    NSDictionary *scope=@{@"game":parts[2],@"edition":edition,@"runtime":parts[3],
                          @"version":parts[4],@"profile":parts[5],@"type":@"in-game"};
    NSString *suffix=join(join(parts[3],parts[4]),parts[5]);
    NSString *base=join(join(join(root,@"Vault"),parts[2]),suffix);
    NSString *remote=cloud.length ? join(join(join(join(cloud,@"Games"),parts[2]),@"Vault"),suffix) : nil;
    if (!clean(base) || overlap(join(root,@"Vault"),data) || overlap(join(root,@"Exports"),data) ||
        (remote && (!clean(cloud) || !clean(remote) || overlap(cloud,root) || overlap(cloud,data)))) return unsafe;
    NSString *leaf=data.lastPathComponent.lowercaseString;
    BOOL nx=[leaf isEqual:@"save"] || [leaf hasPrefix:@"save_user"];
    BOOL reading=[@[@"status",@"history",@"export",@"audit"] containsObject:op];
    if (!reading && nx && [FM fileExistsAtPath:data.stringByDeletingLastPathComponent]) {
        NSString *path=[data stringByAppendingString:@".lock"];
        if (!clean(path)) return unsafe;
        int fd=open(path.fileSystemRepresentation,O_RDWR|O_CREAT|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK,0600);
        if (fd<0) return busy;
        @try {
            if (!regular(path,1024) || flock(fd,LOCK_EX|LOCK_NB)) return busy;
            return run(root,parts,scope,base,remote);
        } @finally { close(fd); }
    }
    return run(root,parts,scope,base,remote);
}
