#import "cloud.h"
#import <sys/stat.h>
#import <unistd.h>

extern BOOL KSafePath(NSString *);
extern NSString *KROM(NSString *, NSString *);
#define FM NSFileManager.defaultManager
static NSString *join(NSString *p, NSString *c) { return [p stringByAppendingPathComponent:c]; }
static BOOL exists(NSString *p) { return p.length && [FM fileExistsAtPath:p]; }
static BOOL clean(id s) {
    return [s isKindOfClass:NSString.class] && [s length] &&
        [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}
static BOOL hexString(id s, NSUInteger n) {
    return clean(s) && [s length] == n &&
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location == NSNotFound;
}
static BOOL allowed(NSString *ext) { return [@[@"3ds",@"cci"] containsObject:ext]; }
static BOOL validRoot(NSString *folder) {
    BOOL dir;
    return clean(folder) && KSafePath(folder) && [FM fileExistsAtPath:folder isDirectory:&dir] && dir;
}
static BOOL regular(NSString *p, struct stat *st) {
    return !lstat(p.fileSystemRepresentation,st) && S_ISREG(st->st_mode);
}
static unsigned long long bytes(NSString *p) {
    struct stat s;
    return regular(p,&s) ? (unsigned long long)s.st_size : 0;
}
static unsigned long long tree(NSString *path) {
    if (!exists(path) || !KSafePath(path)) return 0;
    unsigned long long size=0;
    for (NSString *name in [FM enumeratorAtPath:path]) {
        @autoreleasepool { size+=bytes(join(path,name)); }
    }
    return size;
}
static NSString *display(unsigned long long n) {
    if (n>=(1ull<<30)) return [NSString stringWithFormat:@"%.2f GiB",n/1073741824.0];
    if (n>=(1ull<<20)) return [NSString stringWithFormat:@"%.1f MiB",n/1048576.0];
    if (n>=1024) return [NSString stringWithFormat:@"%.1f KiB",n/1024.0];
    return [NSString stringWithFormat:@"%llu B",n];
}
static NSString *romPath(NSString *cloud, NSString *game, NSString *ext) {
    return join(join(join(join(cloud,@"Games"),game),@"Game"),[@"cartridge." stringByAppendingString:ext]);
}
static NSString *manifestPath(NSString *cloud, NSString *game) {
    return join(join(cloud,@"Manifests"),[game stringByAppendingString:@".json"]);
}

// Only a digest and a whitelisted extension participate in path construction.
// A manifest can describe a game without hydrating its cartridge.
static NSString *discover(NSString *cloud) {
    if (!validRoot(cloud)) return @"";
    NSString *dir=join(cloud,@"Manifests");
    if (!validRoot(dir)) return @"";
    NSMutableArray *rows=[NSMutableArray array];
    for (NSString *name in [FM contentsOfDirectoryAtPath:dir error:nil]) {
        @autoreleasepool {
            NSString *game=name.stringByDeletingPathExtension;
            if (![name.pathExtension isEqual:@"json"] || !hexString(game,64)) continue;
            NSString *path=join(dir,name);
            if (!KSafePath(path) || bytes(path)>8192 || KFetch(path) || !bytes(path) || bytes(path)>8192) continue;
            NSData *data=[NSData dataWithContentsOfFile:path];
            NSDictionary *m=data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (![m isKindOfClass:NSDictionary.class] || ![m[@"schema"] isEqual:@1] ||
                ![m[@"sha256"] isEqual:game] || !allowed(m[@"ext"]) || !hexString(m[@"tid"],16) ||
                !clean(m[@"title"]) || [m[@"title"] length]>512) continue;
            NSString *rom=romPath(cloud,game,m[@"ext"]);
            if (!KSafePath(rom)) continue;
            [rows addObject:[@[game,rom,m[@"title"],m[@"tid"]] componentsJoinedByString:@"\t"]];
        }
    }
    return [rows componentsJoinedByString:@"\n"];
}
static NSString *publish(NSString *root, NSString *cloud, NSString *game, NSString *file, NSString *title) {
    if (!validRoot(cloud) || !clean(title) || title.length>512 || title.isAbsolutePath) return @"Zielordner und Titel prüfen";
    NSString *ext=file.pathExtension.lowercaseString;
    NSString *rom=romPath(cloud,game,ext), *manifest=manifestPath(cloud,game);
    if (!KSafePath(rom) || !KSafePath(manifest) || !KSafePath(file)) return @"Unsicherer Zielpfad";
    KProgress(@"Spieldatei prüfen …");
    NSString *error=KFetch(file);
    if (error) return error;
    if (![KSHA256(file) isEqual:game]) return @"Quelle wurde verändert · Import prüfen";
    NSString *tid=KROM(file,nil);
    if (!hexString(tid,16)) return @"Ungültiges Spiel";
    KProgress(@"Spieldatei kopieren …");
    if (![file isEqual:rom] && (error=KPublishVerified(file,rom,game))) return error;
    NSDictionary *m=@{@"schema":@1,@"sha256":game,@"ext":ext,@"title":title,@"tid":tid};
    NSData *data=[NSJSONSerialization dataWithJSONObject:m options:NSJSONWritingSortedKeys error:nil];
    NSString *tmp=join(root,NSUUID.UUID.UUIDString);
    if (![data writeToFile:tmp options:NSDataWritingWithoutOverwriting error:nil])
        return @"Manifest konnte nicht erstellt werden";
    error=KPublish(tmp,manifest);
    unlink(tmp.fileSystemRepresentation);
    if (error) return [@"Manifest · " stringByAppendingString:error];
    NSString *a=KStatus(rom), *b=KStatus(manifest);
    return [a isEqual:@"Upload bestätigt"] ? b : a;
}

static NSString *cacheDirectory(NSString *root) {
    NSString *base = NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"] ? join(root,@"Cache") :
        join(NSHomeDirectory(),@"Library/Caches/Kairo");
    return join(base,@"Games");
}
static BOOL localRegular(NSString *path) {
    struct stat s;
    return regular(path,&s) && s.st_nlink==1 && KSafePath(path) &&
           ![FM isUbiquitousItemAtURL:[NSURL fileURLWithPath:path]];
}
// A user may import from the cache itself. Never remove the sole verified copy.
// Blood command() owns the per-session flock for all mutating operations.
static NSString *releaseCopy(NSString *file, NSString *other, NSString *game) {
    if (!exists(file)) return @"Keine lokale Kopie";
    if (!localRegular(file) || ![KSHA256(file) isEqual:game]) return @"Lokale Kopie geschützt";
    struct stat a,b;
    if (!regular(file,&a) || !regular(other,&b) || (a.st_dev==b.st_dev && a.st_ino==b.st_ino))
        return @"Original nicht verfügbar · Kopie bleibt erhalten";
    NSString *status=KStatus(other);
    if (!([status isEqual:@"Lokal gespeichert"] || [status isEqual:@"Upload bestätigt"] ||
          [status isEqual:@"Nur in iCloud"])) return @"Original noch nicht bestätigt";
    if (KFetch(other) || ![KSHA256(other) isEqual:game]) return @"Original nicht verifiziert";
    struct stat current;
    BOOL ok=localRegular(file) && regular(file,&current) && current.st_dev==a.st_dev &&
        current.st_ino==a.st_ino && !unlink(file.fileSystemRepresentation);
    return ok ? @"Lokale Kopie freigegeben" : @"Freigabe fehlgeschlagen";
}

static NSString *stage(NSString *source, NSString *cache, NSString *game,
                       NSString *expectedTitle, NSString *games, long long limit) {
    if (!exists(cache) && limit>0) {
        unsigned long long size=bytes(source), used=tree(games);
        if (!size) return @"Quelldatei nicht verfügbar";
        if (size+used>((unsigned long long)limit<<20)) return @"Cache-Limit erreicht · Speicherverwaltung öffnen";
    }
    KProgress(@"Lokale Kopie vorbereiten …");
    NSString *error=KStage(source,cache,game);
    if (error) return error;
    if (expectedTitle.length && ![KROM(cache,nil) isEqual:expectedTitle]) return @"Titel-ID stimmt nicht überein";
    return @"";
}

NSString *KStorage(NSString *root, NSArray<NSString *> *parts) {
    if (parts.count<2 || !validRoot(root)) return @"Speicher nicht verfügbar";
    NSString *op=parts[1], *cloud=parts.count>2?parts[2]:@"";
    if ([op isEqual:@"discover"]) return discover(cloud);
    NSString *games=cacheDirectory(root), *pins=join(root,@"Pinned"), *versions=join(root,@"Versions");
    NSString *pref=join(root,@"cache-limit-mib");
    if (!KSafePath(pref)) return @"Unsicherer Speicherpfad";
    long long limit=[[NSString stringWithContentsOfFile:pref encoding:NSUTF8StringEncoding error:nil] longLongValue];
    NSString *value=parts.count>6?parts[6]:@"";
    if ([op isEqual:@"totals"]) return [NSString stringWithFormat:@"%@\t%@\t%lld",
        display(tree(games)+tree(pins)),display(tree(versions)),limit];
    if ([op isEqual:@"limit"]) {
        long long amount=value.longLongValue;
        if (amount<0 || amount>10485760 || ![value isEqual:@(amount).stringValue]) return @"Ungültiges Cache-Limit";
        if (![value writeToFile:pref atomically:YES encoding:NSUTF8StringEncoding error:nil]) return @"Schreiben fehlgeschlagen";
        return amount ? @"Cache-Limit gespeichert" : @"Cache-Limit aufgehoben";
    }
    if (parts.count<6 || !hexString(parts[3],64)) return @"Ungültige Spiel-ID";
    NSString *game=parts[3], *source=parts[4], *cache=parts[5];
    if ([op isEqual:@"export"]) {
        NSString *dir=join(versions,game);
        if (![source.stringByDeletingLastPathComponent isEqual:dir] || !KSafePath(source) ||
            !(hexString(value,24)||hexString(value,32))) return @"Ungültige Sicherung";
        NSString *dest=join(join(join(root,@"Exports"),game),[value stringByAppendingString:@".sav"]);
        if (!KSafePath(dest)) return @"Unsicheres Exportziel";
        return KPublish(source,dest) ?: @"";
    }
    NSString *ext=source.pathExtension.lowercaseString;
    if (!allowed(ext) || !source.isAbsolutePath) return @"Nicht unterstütztes Format";
    NSString *name=[game stringByAppendingPathExtension:ext];
    NSString *pin=join(pins,name);
    if (![cache isEqual:join(games,name)] || !KSafePath(cache) || !KSafePath(pin)) return @"Unsicherer Cache-Pfad";
    BOOL pinned=exists(pin), cached=exists(cache);
    NSString *remote=cloud.length?romPath(cloud,game,ext):@"";
    BOOL shared=exists(remote) && KSafePath(remote);
    if ([op isEqual:@"inspect"]) {
        NSString *status=shared?KStatus(remote):KStatus(source);
        if ([status isEqual:@"Upload bestätigt"]) status=@"iCloud · Upload bestätigt";
        if ([status isEqual:@"Datei nicht verfügbar"]) status=@"Offline · Quelle fehlt";
        if (pinned) status=[@"Offline behalten · " stringByAppendingString:status];
        return [NSString stringWithFormat:@"%@\t%@\t%@\t%d",status,
             display(bytes(cached?cache:(pinned?pin:(shared?remote:source)))),display(tree(join(versions,game))),pinned];
    }
    if ([op isEqual:@"publishGame"]) return publish(root,cloud,game,source,value);
    NSString *origin=exists(source) || !shared ? source : remote;
    if ([op isEqual:@"evict"]) {
        if (pinned) return @"Geschützt · Zuerst Offline-Schutz aufheben";
        return releaseCopy(cache,origin,game);
    }
    if ([op isEqual:@"unpin"]) {
        if (!pinned) return @"Kein Offline-Schutz";
        NSString *e=stage(pin,cache,game,@"",games,limit);
        if (e.length) return e;
        return releaseCopy(pin,cache,game);
    }
    if ([op isEqual:@"pin"] || [op isEqual:@"download"] || [op isEqual:@"stage"]) {
        NSString *error=stage(pinned?pin:origin,cache,game,[op isEqual:@"stage"]?value:@"",games,pinned?0:limit);
        if (error.length || [op isEqual:@"stage"]) return error;
        if ([op isEqual:@"pin"]) return KStage(cache,pin,game) ?: @"Für Offline-Nutzung gesichert";
        return @"Lokale Kopie geprüft";
    }
    return @"Unbekannte Speicheraktion";
}
