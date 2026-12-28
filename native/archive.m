#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

BOOL KSafePath(NSString *path) {
    if (!path.isAbsolutePath) return NO;
    for (NSString *p=path; p.length>1; p=p.stringByDeletingLastPathComponent) {
        if ([p isEqual:@"/var"] || [p isEqual:@"/tmp"]) break;
        struct stat st;
        if (!lstat(p.fileSystemRepresentation,&st)) {
            if (S_ISLNK(st.st_mode)) return NO;
        } else if (errno!=ENOENT) return NO;
    }
    return YES;
}

// KSA1: magic, BE32 entry count, sorted entries (BE32 UTF8 path length,
// path bytes, BE64 payload length or UINT64_MAX for directories, payload),
// SHA-256 over all preceding bytes. No timestamps, paths outside the root or xattrs.
static const uint64_t limit = 512ULL << 20;
static const unsigned maxEntries = 4096;

static BOOL component(NSString *s) {
    return s.length && [s lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 255 &&
        ![s isEqual:@"."] && ![s isEqual:@".."] &&
        [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound &&
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@":/\\"]].location == NSNotFound;
}

static NSArray *namesAt(NSString *directory) {
    NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:nil];
    return [names sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [a compare:b options:NSLiteralSearch];
    }];
}

NSString *KList(NSString *directory) {
    struct stat s;
    if (!KSafePath(directory)) return nil;
    if (lstat(directory.fileSystemRepresentation,&s)) return errno == ENOENT ? @"" : nil;
    if (!S_ISDIR(s.st_mode)) return nil;
    NSArray *names = namesAt(directory);
    if (!names) return nil;
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        if (lstat(path.fileSystemRepresentation,&s)) return nil;
        if (!S_ISREG(s.st_mode)) continue;
        if (!component(name)) return nil;
        [files addObject:name];
    }
    return [files componentsJoinedByString:@"\n"];
}

static BOOL walk(NSString *root, NSString *prefix, NSMutableArray *paths, unsigned depth) {
    if (depth > 32) return NO;
    NSArray *names = namesAt([root stringByAppendingPathComponent:prefix]);
    if (!names) return NO;
    for (NSString *name in names) {
        if ([name isEqual:@".DS_Store"]) continue;
        if (!component(name) || paths.count >= maxEntries) return NO;
        NSString *relative = [prefix stringByAppendingPathComponent:name];
        NSString *full = [root stringByAppendingPathComponent:relative];
        struct stat s;
        if (lstat(full.fileSystemRepresentation,&s)) return NO;
        [paths addObject:relative];
        if (S_ISDIR(s.st_mode)) {
            if (!walk(root,relative,paths,depth+1)) return NO;
        } else if (!S_ISREG(s.st_mode)) return NO;
    }
    return YES;
}

// A nonzero byte is evidence of payload, not proof of game-specific validity.
// Reuse the archive walker and its path, depth and entry limits. A missing
// directory is a new game. An unreadable directory must never look empty.
NSDictionary<NSString *, NSNumber *> *KSaveInventory(NSString *directory) {
    if (!KSafePath(directory) || [directory.pathComponents containsObject:@".."] ||
        [directory.pathComponents containsObject:@"."]) return nil;
    struct stat s;
    if (lstat(directory.fileSystemRepresentation,&s)) return errno==ENOENT ? @{} : nil;
    NSMutableArray *paths = [NSMutableArray array];
    if (!S_ISDIR(s.st_mode) || !walk(directory,@"",paths,1)) return nil;
    NSMutableDictionary *slots = [NSMutableDictionary dictionary];
    uint64_t remaining = limit;
    for (NSString *relative in paths) {
        NSString *file = [directory stringByAppendingPathComponent:relative];
        if (lstat(file.fileSystemRepresentation,&s)) return nil;
        if (S_ISDIR(s.st_mode)) continue;
        if (!S_ISREG(s.st_mode) || s.st_size<0 || (uint64_t)s.st_size>remaining) return nil;
        remaining -= s.st_size;
        NSString *slot = relative.lowercaseString.precomposedStringWithCanonicalMapping;
        if ([slot isEqual:@"00000001.metadata"]) continue;
        if (slots[slot]) return nil;
        int fd = open(file.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
        if (fd<0) return nil;
        struct stat opened;
        BOOL ok = !fstat(fd,&opened) && opened.st_ino==s.st_ino && opened.st_dev==s.st_dev &&
                  S_ISREG(opened.st_mode) && opened.st_size==s.st_size;
        BOOL found = NO;
        off_t left = s.st_size;
        unsigned char buf[65536];
        while (ok && left && !found) {
            ssize_t n=read(fd,buf,MIN((size_t)left,sizeof(buf)));
            if (n<0 && errno==EINTR) continue;
            if (n<=0) { ok=NO; break; }
            left -= n;
            for (ssize_t i=0; i<n; i++) if (buf[i]) { found=YES; break; }
        }
        if (close(fd) || !ok) return nil;
        slots[slot] = @(found);
    }
    return slots;
}

NSString *KSavePayload(NSString *directory) {
    NSDictionary *slots = KSaveInventory(directory);
    if (!slots) return @"error";
    if (!slots.count) return @"empty";
    return [slots.allValues containsObject:@YES] ? @"valid" : @"zero";
}

// A restored archive can contain both a nonzero global file and a blank
// chapter. Reject that downgrade before swapping either directory.
static NSString *replacementIssue(NSString *oldPath,NSString *staged) {
    NSDictionary *old = KSaveInventory(oldPath), *incoming = KSaveInventory(staged);
    if (!old || !incoming) return @"Spielstand nicht sicher prüfbar";
    BOOL any = [incoming.allValues containsObject:@YES];
    for (NSString *relative in old) {
        if (![old[relative] boolValue]) continue;
        if (!any || [incoming[relative] isEqual:@NO])
            return @"Gestoppt · Leerdaten würden Spielstand ersetzen";
    }
    return nil;
}

typedef struct {
    FILE *stream;
    BOOL packing;
    CC_SHA256_CTX hash;
} Archive;

static BOOL field(Archive *a, void *bytes, size_t n) {
    if (a->packing ? fwrite(bytes,1,n,a->stream)!=n : fread(bytes,1,n,a->stream)!=n) return NO;
    CC_SHA256_Update(&a->hash, bytes, (CC_LONG)n);
    return YES;
}

static BOOL payload(Archive *a, NSString *path, uint64_t size) {
    int flags = a->packing ? O_RDONLY | O_NONBLOCK : O_WRONLY | O_CREAT | O_EXCL;
    int fd = open(path.fileSystemRepresentation,flags | O_CLOEXEC | O_NOFOLLOW,0600);
    if (fd < 0) return NO;
    struct stat before, after;
    BOOL ok = !fstat(fd,&before) && S_ISREG(before.st_mode);
    unsigned char buf[65536];
    while (ok && size) {
        ssize_t n = MIN(size,sizeof(buf));
        if (a->packing) ok = read(fd,buf,n)==n && field(a,buf,n);
        else ok = field(a,buf,n) && write(fd,buf,n)==n;
        size -= n;
    }
    if (ok && a->packing)
        ok = !fstat(fd,&after) && before.st_size==after.st_size &&
             before.st_mtimespec.tv_sec==after.st_mtimespec.tv_sec &&
             before.st_mtimespec.tv_nsec==after.st_mtimespec.tv_nsec && read(fd,buf,1)==0;
    if (!a->packing && fsync(fd)) ok = NO;
    return !close(fd) && ok;
}

static BOOL processArchive(Archive *a, NSString *root, NSArray *paths) {
    CC_SHA256_Init(&a->hash);
    char magic[] = "KSA1";
    uint32_t count = htonl((uint32_t)paths.count);
    if (!field(a,magic,4) || memcmp(magic,"KSA1",4) || !field(a,&count,4)) return NO;
    count = ntohl(count);
    if (count > maxEntries) return NO;
    uint64_t remaining = limit;
    for (uint32_t i=0; i<count; i++) @autoreleasepool {
        char buf[1024] = {0};
        size_t len = a->packing ? [paths[i] lengthOfBytesUsingEncoding:NSUTF8StringEncoding] : 0;
        if (len >= sizeof(buf)) return NO;
        if (a->packing) memcpy(buf,[paths[i] UTF8String],len);
        uint32_t n = htonl((uint32_t)len);
        if (!field(a,&n,4)) return NO;
        n = ntohl(n);
        if (!n || n >= sizeof(buf) || !field(a,buf,n)) return NO;
        NSString *relative = [[NSString alloc] initWithBytes:buf length:n encoding:NSUTF8StringEncoding];
        NSArray *parts = [relative componentsSeparatedByString:@"/"];
        if (!parts.count || parts.count > 32 ||
            ![[relative dataUsingEncoding:NSUTF8StringEncoding] isEqual:[NSData dataWithBytes:buf length:n]]) return NO;
        for (NSString *part in parts) if (!component(part)) return NO;
        NSString *path = [root stringByAppendingPathComponent:relative];
        uint64_t size = 0;
        if (a->packing) {
            struct stat s;
            if (lstat(path.fileSystemRepresentation,&s)) return NO;
            if (S_ISDIR(s.st_mode)) size = UINT64_MAX;
            else if (S_ISREG(s.st_mode)) size = CFSwapInt64HostToBig(s.st_size);
            else return NO;
        }
        if (!field(a,&size,8)) return NO;
        size = CFSwapInt64BigToHost(size);
        if (size == UINT64_MAX) {
            if (!a->packing && mkdir(path.fileSystemRepresentation,0700)) return NO;
        } else {
            if (size > remaining || !payload(a,path,size)) return NO;
            remaining -= size;
        }
    }
    unsigned char hash[32], expected[32];
    CC_SHA256_Final(hash,&a->hash);
    if (a->packing) return fwrite(hash,1,32,a->stream)==32 && !fflush(a->stream) && !fsync(fileno(a->stream));
    return fread(expected,1,32,a->stream)==32 && !memcmp(hash,expected,32) &&
           fgetc(a->stream)==EOF && !ferror(a->stream);
}

static NSString *sibling(NSString *path) {
    return [path.stringByDeletingLastPathComponent stringByAppendingPathComponent:
            [@"Kairo-Backup-" stringByAppendingString:NSUUID.UUID.UUIDString]];
}

NSString *KPack(NSString *directory, NSString *file) {
    if (!KSafePath(directory) || !KSafePath(file)) return @"Unsicherer Sicherungspfad";
    if (!directory.isAbsolutePath || !file.isAbsolutePath) return @"Ungültiger Pfad";
    struct stat s;
    if (lstat(directory.fileSystemRepresentation,&s))
        return errno == ENOENT ? @"Leer" : @"Spielstand nicht lesbar";
    NSMutableArray *paths = [NSMutableArray array];
    if (!S_ISDIR(s.st_mode) || !walk(directory,@"",paths,1)) return @"Unsicherer oder unlesbarer Spielstand";
    if (![NSFileManager.defaultManager createDirectoryAtPath:file.stringByDeletingLastPathComponent
          withIntermediateDirectories:YES attributes:nil error:nil]) return @"Zielordner nicht verfügbar";
    NSString *tmp = sibling(file);
    int fd = open(tmp.fileSystemRepresentation,O_CLOEXEC|O_CREAT|O_WRONLY|O_EXCL,0600);
    if (fd < 0) return @"Sicherung konnte nicht angelegt werden";
    Archive a = {.packing=YES, .stream=fdopen(fd,"wb")};
    if (!a.stream) {
        close(fd);
        unlink(tmp.fileSystemRepresentation);
        return @"Sicherung konnte nicht geöffnet werden";
    }
    NSMutableArray *after = [NSMutableArray array];
    BOOL ok = processArchive(&a,directory,paths) && walk(directory,@"",after,1) && [after isEqual:paths];
    if (!fclose(a.stream) && ok && !renamex_np(tmp.fileSystemRepresentation,file.fileSystemRepresentation,RENAME_EXCL))
        return nil;
    unlink(tmp.fileSystemRepresentation);
    return @"Sicherung fehlgeschlagen. Größe, Speicherplatz und Ziel prüfen.";
}

NSString *KUnpack(NSString *file, NSString *directory) {
    if (!KSafePath(directory) || !KSafePath(file)) return @"Unsicherer Sicherungspfad";
    if (!directory.isAbsolutePath || !file.isAbsolutePath || !component(directory.lastPathComponent))
        return @"Ungültiger Pfad";
    NSFileManager *fm = NSFileManager.defaultManager;
    struct stat s;
    BOOL exists = !lstat(directory.fileSystemRepresentation,&s);
    if (exists ? !S_ISDIR(s.st_mode) : errno != ENOENT) return @"Ungültiger Zielordner";
    if (![fm createDirectoryAtPath:directory.stringByDeletingLastPathComponent
          withIntermediateDirectories:YES attributes:nil error:nil]) return @"Zielordner nicht verfügbar";
    int fd = open(file.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    if (fd < 0) return @"Sicherung nicht lesbar";
    Archive a = {0};
    if (fstat(fd,&s) || !S_ISREG(s.st_mode) || !(a.stream=fdopen(fd,"rb"))) {
        close(fd); return @"Ungültige Sicherung";
    }
    NSString *tmp = sibling(directory);
    if (mkdir(tmp.fileSystemRepresentation,0700)) { fclose(a.stream); return @"Zielordner gesperrt"; }
    BOOL ok = processArchive(&a,tmp,nil);
    if (fclose(a.stream)) ok=NO;
    NSString *issue = ok && exists ? replacementIssue(directory,tmp) : nil;
    if (ok && !issue && !renamex_np(tmp.fileSystemRepresentation,directory.fileSystemRepresentation,
                                                exists ? RENAME_SWAP : RENAME_EXCL)) return nil;
    [fm removeItemAtPath:tmp error:nil];
    return issue ?: @"Wiederherstellung fehlgeschlagen. Sicherung und Speicherplatz prüfen.";
}

// Compare an isolated working tree against its verified local head before
// publication. Never unpack into the working tree or cloud storage.
NSString *KSaveCompared(NSString *directory, NSString *headArchive) {
    if (!KSafePath(directory) || !KSafePath(headArchive) ||
        [headArchive.pathComponents containsObject:@".."] ||
        [headArchive.pathComponents containsObject:@"."] || !component(headArchive.lastPathComponent))
        return @"Unsicherer Sicherungspfad";
    NSString *stage=sibling(headArchive);
    if (mkdir(stage.fileSystemRepresentation,0700)) return @"Prüfordner gesperrt";
    NSString *previous=[stage stringByAppendingPathComponent:@"previous"];
    NSString *issue=KUnpack(headArchive,previous);
    if (issue) issue=@"Vorherige Sicherung nicht prüfbar";
    else issue=replacementIssue(previous,directory);
    if (![NSFileManager.defaultManager removeItemAtPath:stage error:nil])
        return @"Prüfordner nicht entfernt";
    return issue;
}
