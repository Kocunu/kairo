// SORA's load directory is the on/off switch. Only move directories with our
// own receipt. Callers hold the per-game session lock throughout mutations.
#import <Foundation/Foundation.h>
#include <sys/clonefile.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>

#define FM NSFileManager.defaultManager
#define PATH(a,b) [(a) stringByAppendingPathComponent:(b)]
#define EQ(a,b) [(a) isEqual:(b)]
static NSString *const marker = @".kairo-pack";
static NSString *const unsafe = @"Unsicherer Paketpfad oder unlesbare Datei";
static NSString *const unmanaged = @"Vorhandener Ordner bleibt geschützt";
static NSString *const invalid = @"Paket passt nicht zu diesem Spiel";
static BOOL hex(NSString *s, NSUInteger n) {
    return s.length==n && [s rangeOfCharacterFromSet:
        [NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFabcdef"].invertedSet].location==NSNotFound;
}
static BOOL clean(NSString *s) {
    return [s isKindOfClass:NSString.class] && s.length<=255 &&
           [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound;
}
// Missing components are fine for a new destination. Never traverse a symlink.
static BOOL trusted(NSString *path) {
    if (!path.isAbsolutePath || [path.pathComponents containsObject:@".."]) return NO;
    for (NSString *p=path; p.length>1; p=p.stringByDeletingLastPathComponent) {
        if (EQ(p,@"/var") || EQ(p,@"/tmp")) break;
        struct stat st;
        if (lstat(p.fileSystemRepresentation,&st)==0) {
            if (S_ISLNK(st.st_mode)) return NO;
        } else if (errno!=ENOENT) return NO;
    }
    return YES;
}
static BOOL mkdirs(NSString *p) {
    return trusted(p) && [FM createDirectoryAtPath:p withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:nil];
}
static BOOL moveExclusive(NSString *src,NSString *dst) {
    return trusted(src) && mkdirs(dst.stringByDeletingLastPathComponent) &&
        renamex_np(src.fileSystemRepresentation,dst.fileSystemRepresentation,RENAME_EXCL)==0;
}
static NSDictionary *json(NSString *path) {
    struct stat s;
    if (lstat(path.fileSystemRepresentation,&s)) return errno==ENOENT ? @{} : nil;
    if (!S_ISREG(s.st_mode) || s.st_size>8*1024*1024) return nil;
    NSData *data=[NSData dataWithContentsOfFile:path];
    id obj=data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [obj isKindOfClass:NSDictionary.class] ? obj : nil;
}
static NSString *sizeLabel(uint64_t n) {
    if (n<1024) return [NSString stringWithFormat:@"%llu B",n];
    double v=(double)n/1024;
    NSString *unit=@"KiB";
    if (v>=1024) { v/=1024; unit=@"MiB"; }
    if (v>=1024) { v/=1024; unit=@"GiB"; }
    return [[NSString stringWithFormat:@"%.1f %@",v,unit] stringByReplacingOccurrencesOfString:@"." withString:@","];
}
static BOOL signature(NSString *path,NSString *ext) {
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK);
    if (fd<0) return NO;
    uint8_t bytes[24];
    ssize_t n=read(fd,bytes,sizeof(bytes)); close(fd);
    if (n!=sizeof(bytes)) return NO;
    if (EQ(ext,@"dds")) return !memcmp(bytes,"DDS ",4);
    if (EQ(ext,@"ktx")) return !memcmp(bytes,"\xabKTX 11\xbb\r\n\x1a\n",12);
    return !memcmp(bytes,"\x89PNG\r\n\x1a\n",8) && !memcmp(bytes+12,"IHDR",4);
}
static BOOL otherTitle(NSString *part,NSString *tid) {
    return hex(part,16) && [part hasPrefix:@"0004"] && !EQ(part.uppercaseString,tid);
}
// Recheck file types on the private copy and whenever it is prepared for launch.
static NSString *scan(NSString *dir,NSString *tid,BOOL mod,uint64_t *size,NSString **version) {
    NSUInteger count=0;
    BOOL found=NO,dds=NO;
    *size=0; *version=@"";
    NSDictionary *manifest=json(PATH(dir,@"pack.json"));
    NSMutableSet *mapped=[NSMutableSet set];
    if (!manifest) return @"pack.json ist ungültig";
    if (manifest.count || [FM fileExistsAtPath:PATH(dir,@"pack.json")]) {
        if (manifest[@"version"]) {
            NSString *v=[manifest[@"version"] description];
            if (!clean(v) || v.length>64) return invalid;
            *version=v;
        }
        id title=manifest[@"title_id"] ?: manifest[@"titleId"];
        if (title && (!clean(title) || !EQ([title uppercaseString],tid))) return invalid;
        if (!mod) {
            NSDictionary *options=manifest[@"options"], *map=manifest[@"textures"];
            if (![options isKindOfClass:NSDictionary.class]) return invalid;
            for (NSString *key in @[@"flip_png_files",@"skip_mipmap",@"use_new_hash"]) {
                if (!options[key] || CFGetTypeID((__bridge CFTypeRef)options[key])!=CFBooleanGetTypeID()) return invalid;
            }
            if (map && ![map isKindOfClass:NSDictionary.class]) return invalid;
            for (NSString *key in map) {
                NSString *k=[key.lowercaseString hasPrefix:@"0x"] ? [key substringFromIndex:2] : key;
                if (!k.length || k.length>16 || !hex(k,k.length)) return invalid;
                NSArray *files=[map[key] isKindOfClass:NSArray.class] ? map[key] : @[map[key]];
                for (NSString *name in files) {
                    if (!clean(name) || !EQ(name,name.lastPathComponent)) return invalid;
                    [mapped addObject:name];
                }
            }
        }
    }
    __block BOOL failed=NO;
    NSDirectoryEnumerator *walk=[FM enumeratorAtURL:[NSURL fileURLWithPath:dir]
        includingPropertiesForKeys:nil options:0 errorHandler:^BOOL(NSURL *u,NSError *error) {
            (void)u; (void)error; failed=YES; return NO;
        }];
    if (!walk) return unsafe;
    for (NSURL *file in walk) {
        @autoreleasepool {
            NSString *name=file.lastPathComponent;
            struct stat st;
            if (++count>100000 || walk.level>=36 || !clean(name) ||
                lstat(file.fileSystemRepresentation,&st)) return unsafe;
            if (S_ISDIR(st.st_mode)) {
                if (otherTitle(name,tid)) return invalid;
                continue;
            }
            if (!S_ISREG(st.st_mode)) return unsafe;
            if (EQ(name,@".DS_Store") || EQ(name,@".sora-pack") || EQ(name,marker)) continue;
            *size+=(uint64_t)st.st_size;
            if (*size>(8ULL<<30)) return @"Paket ist größer als 8 GiB";
            if (mod) {
                NSString *part=file.path.pathComponents[file.path.pathComponents.count-walk.level];
                if ((walk.level>1 && [@[@"romfs",@"romfs_ext",@"exefs"] containsObject:part]) ||
                    (walk.level==1 && [@[@"code.ips",@"code.bps",@"exheader.bin",@"code.bin"] containsObject:name]))
                    found=YES;
            } else if ([@[@"png",@"ktx",@"dds"] containsObject:file.pathExtension]) {
                if (EQ(file.pathExtension,@"dds")) dds=YES;
                if ([name componentsSeparatedByString:@"."].count>3) continue;
                unsigned int width,height,format;
                unsigned long long hash;
                if ([mapped containsObject:name] ||
                    sscanf(name.UTF8String,"tex1_%ux%u_%llX_%u",&width,&height,&hash,&format)==4) {
                    if (!signature(file.path,file.pathExtension)) return @"Texturheader unlesbar";
                    found=YES;
                }
            }
        }
    }
    if (failed) return unsafe;
    if (dds && (!manifest.count || [manifest[@"options"][@"skip_mipmap"] boolValue]))
        return @"DDS erfordert pack.json mit skip_mipmap = false";
    if (!found) return mod ? @"Kein SORA-Mod im gewählten Ordner" : @"Keine kompatiblen SORA-Texturen";
    return nil;
}
static NSDictionary *receipt(NSString *p,NSString *idKey,NSString *tid,NSString *type) {
    if (!trusted(PATH(p,marker))) return nil;
    NSDictionary *d=json(PATH(p,marker));
    if (!EQ(d[@"game"],idKey) || !EQ(d[@"title"],tid) || !EQ(d[@"type"],type) ||
        !clean(d[@"name"]) || !clean(d[@"version"]) || ![d[@"bytes"] isKindOfClass:NSNumber.class]) return nil;
    return d;
}
// SORA uses the base title's mods directory for update program IDs.
static NSString *modID(NSString *tid) {
    if (![[tid substringWithRange:NSMakeRange(6,2)] isEqualToString:@"0E"]) return tid;
    return [tid stringByReplacingCharactersInRange:NSMakeRange(6,2) withString:@"00"];
}
static NSString *copyPack(NSString *source,NSString *dest,NSString *game,NSString *tid,NSString *type) {
    BOOL mod=EQ(type,@"mods");
    if (!trusted(source) || source.length<2 || !clean(source.lastPathComponent)) return unsafe;
    struct stat input;
    if (lstat(source.fileSystemRepresentation,&input) || !S_ISDIR(input.st_mode)) return unsafe;
    for (NSString *part in source.pathComponents) if (otherTitle(part,tid)) return invalid;
    if ([dest.lowercaseString hasPrefix:[source.lowercaseString stringByAppendingString:@"/"]]) return unsafe;
    for (NSString *p=dest; p.length>1; p=p.stringByDeletingLastPathComponent) {
        struct stat st;
        if (!lstat(p.fileSystemRepresentation,&st) && st.st_dev==input.st_dev && st.st_ino==input.st_ino)
            return unsafe;
    }
    uint64_t bytes=0;
    NSString *version;
    NSString *error=scan(source,tid,mod,&bytes,&version);
    if (error) return error;
    if ([FM fileExistsAtPath:PATH(source,marker)]) return @"Dieses Paket wird bereits verwaltet";
    NSString *parent=dest.stringByDeletingLastPathComponent;
    if (!mkdirs(parent)) return unsafe;
    NSString *stage=PATH(parent,NSUUID.UUID.UUIDString);
    if (clonefile(source.fileSystemRepresentation,stage.fileSystemRepresentation,CLONE_NOFOLLOW)!=0 &&
        ![FM copyItemAtPath:source toPath:stage error:nil]) return @"Import fehlgeschlagen · Speicher und Zugriff prüfen";
    NSString *name=source.lastPathComponent;
    if (hex(name,16)) name=mod ? @"SORA-Mod" : @"HD-Texturen";
    uint64_t copied=0;
    NSString *v;
    error=scan(stage,tid,mod,&copied,&v);
    if (error || copied!=bytes || !EQ(version,v)) return error ?: @"Quelldaten wurden verändert";
    NSDictionary *d=@{@"game":game,@"title":tid,@"type":type,@"name":name,@"bytes":@(bytes),@"version":v};
    NSData *receiptData=[NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
    if (![receiptData writeToFile:PATH(stage,marker) options:NSDataWritingWithoutOverwriting error:nil] ||
        !moveExclusive(stage,dest)) return @"Paket konnte nicht registriert werden";
    return nil;
}
static NSString *operate(NSString *root,NSArray<NSString*> *parts) {
    if (parts.count<4 || !trusted(root)) return unsafe;
    NSString *op=parts[1], *game=parts[2], *tid=parts[3].uppercaseString;
    if (!hex(game,64) || !hex(tid,16) || EQ(tid,@"0000000000000000")) return invalid;
    NSString *session=PATH(PATH(root,@"Sessions"),game), *shelf=PATH(PATH(root,@"Packs"),game);
    NSString *pack=@"", *version=@"", *size=@"", *active=@"0", *mod=@"", *enabled=@"0", *note=@"";
    for (NSString *type in @[@"textures",@"mods"]) {
        BOOL isMod=EQ(type,@"mods");
        if (!EQ(op,@"inspect") && !EQ(op,@"prepare") && isMod!=[op hasSuffix:@"Mod"]) continue;
        NSString *target=isMod ? modID(tid) : tid;
        NSString *off=PATH(shelf,type), *on=PATH(PATH(PATH(session,@"load"),type),target);
        if (!trusted(off) || !trusted(on)) return unsafe;
        BOOL live=[FM fileExistsAtPath:on], stored=[FM fileExistsAtPath:off];
        NSString *path=live ? on:off;
        NSDictionary *d=live || stored ? receipt(path,game,tid,type) : nil;
        if (EQ(op,@"inspect")) {
            if ((live || stored) && (!d || (live && stored))) note=unmanaged;
            if (!d) continue;
            if (isMod) { mod=d[@"name"]; enabled=live ? @"1":@"0"; }
            else {
                pack=d[@"name"]; version=d[@"version"]; size=sizeLabel([d[@"bytes"] unsignedLongLongValue]);
                active=live ? @"1":@"0";
            }
            continue;
        }
        if (EQ(op,@"prepare")) {
            if (live && !d) {
                struct stat st;
                if (lstat(PATH(on,marker).fileSystemRepresentation,&st)==0 || errno!=ENOENT)
                    return @"Paketregistrierung beschädigt";
            }
            if (live && d) {
                uint64_t bytes; NSString *v;
                NSString *err=scan(on,tid,isMod,&bytes,&v);
                if (err || bytes!=[d[@"bytes"] unsignedLongLongValue]) return err ?: @"Paket wurde verändert";
            }
            continue;
        }
        if ((live || stored) && (!d || (live && stored))) return unmanaged;
        if (EQ(op,@"importPack") || EQ(op,@"importMod")) {
            if (live || stored) return @"Vorheriges Paket zuerst entfernen";
            if (parts.count!=5) return invalid;
            return copyPack(parts[4],off,game,tid,type);
        }
        if (!d) return @"Kein Paket importiert";
        if (EQ(op,@"enablePack") || EQ(op,@"enableMod")) {
            if (live) return nil;
            uint64_t bytes; NSString *v;
            NSString *err=scan(off,tid,isMod,&bytes,&v);
            if (err || bytes!=[d[@"bytes"] unsignedLongLongValue]) return err ?: @"Paket wurde verändert";
            return moveExclusive(off,on) ? nil : unmanaged;
        }
        if (EQ(op,@"disablePack") || EQ(op,@"disableMod")) return !live || moveExclusive(on,off) ? nil : unmanaged;
        if (EQ(op,@"removePack") || EQ(op,@"removeMod")) {
            NSString *old=PATH(PATH(root,@"RemovedPacks"),NSUUID.UUID.UUIDString);
            return moveExclusive(path,old) ? nil : @"Paket konnte nicht archiviert werden";
        }
    }
    if (EQ(op,@"inspect"))
        return [@[pack,version,size,active,mod,enabled,note] componentsJoinedByString:@"\t"];
    return EQ(op,@"prepare") ? nil : @"Unbekannte Paketaktion";
}

NSString *KPacks(NSString *root,NSArray<NSString*> *parts) {
    NSString *status=operate(root,parts);
    if (parts.count>1 && EQ(parts[1],@"inspect") && ![status containsString:@"\t"])
        return [@"\t\t\t0\t\t0\t" stringByAppendingString:status ?: invalid];
    return status;
}
