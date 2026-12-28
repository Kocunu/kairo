#import "cloud.h"
#import <CommonCrypto/CommonDigest.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

// Standalone native tests link this adapter without the UI bridge.
__attribute__((weak)) void KProgress(NSString *message) { (void)message; }

static id resource(NSURL *url, NSURLResourceKey key) {
    id value = nil;
    return [url getResourceValue:&value forKey:key error:nil] ? value : nil;
}

static BOOL conflicts(NSURL *url) {
    return [resource(url, NSURLUbiquitousItemHasUnresolvedConflictsKey) boolValue] ||
        [NSFileVersion unresolvedConflictVersionsOfItemAtURL:url].count > 0;
}

NSString *KStatus(NSString *path) {
    if (!path.isAbsolutePath) return @"Fehler · Pfad fehlt";
    NSURL *url = [NSURL fileURLWithPath:path];
    if (![url checkResourceIsReachableAndReturnError:nil]) return @"Datei nicht verfügbar";
    if (![resource(url, NSURLIsUbiquitousItemKey) boolValue]) return @"Lokal gespeichert";
    if (conflicts(url)) return @"Synchronisationskonflikt";
    if (resource(url, NSURLUbiquitousItemUploadingErrorKey)) return @"Fehler beim Upload";
    if (resource(url, NSURLUbiquitousItemDownloadingErrorKey)) return @"Fehler beim Download";
    if (@available(macOS 11.3, *)) {
        if ([resource(url, NSURLUbiquitousItemIsExcludedFromSyncKey) boolValue])
            return @"Von Synchronisation ausgeschlossen";
    }
    if ([resource(url, NSURLUbiquitousItemIsDownloadingKey) boolValue]) return @"Download läuft";
    if ([resource(url, NSURLUbiquitousItemDownloadingStatusKey)
            isEqual:NSURLUbiquitousItemDownloadingStatusNotDownloaded]) return @"Nur in iCloud";
    if ([resource(url, NSURLUbiquitousItemIsUploadingKey) boolValue]) return @"Upload läuft";
    if ([resource(url, NSURLUbiquitousItemIsUploadedKey) boolValue]) return @"Upload bestätigt";
    return @"In iCloud-Ordner geschrieben";
}

NSString *KFetch(NSString *source) {
    if (!source.isAbsolutePath) return @"Ungültiger Quellpfad";
    NSURL *url = [NSURL fileURLWithPath:source];
    if (![url checkResourceIsReachableAndReturnError:nil]) return @"Datei nicht verfügbar";
    if (![resource(url, NSURLIsUbiquitousItemKey) boolValue]) return nil;
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 45;
    BOOL requested = NO;
    do {
        [url removeAllCachedResourceValues];
        if (conflicts(url)) return @"Synchronisationskonflikt";
        if ([resource(url, NSURLUbiquitousItemDownloadingStatusKey)
                isEqual:NSURLUbiquitousItemDownloadingStatusCurrent]) return nil;
        if (!requested) {
            if (![NSFileManager.defaultManager startDownloadingUbiquitousItemAtURL:url error:nil])
                return @"iCloud-Download nicht möglich";
            requested = YES;
            KProgress(@"Download aus iCloud läuft …");
        } else if (resource(url, NSURLUbiquitousItemDownloadingErrorKey)) {
            return @"iCloud-Download fehlgeschlagen";
        }
        {
            NSMetadataItem *item = [[NSMetadataItem alloc] initWithURL:url];
            NSNumber *percent = [item valueForAttribute:NSMetadataUbiquitousItemPercentDownloadedKey];
            if (percent && percent.doubleValue >= 0 && percent.doubleValue < 100)
                KProgress([NSString stringWithFormat:@"Download aus iCloud · %.0f %%", floor(percent.doubleValue)]);
        }
        [NSThread sleepForTimeInterval:0.5];
    } while (NSProcessInfo.processInfo.systemUptime < deadline);
    return @"Download noch nicht abgeschlossen. Bitte erneut versuchen.";
}

NSString *KSHA256(NSString *path) {
    if (!path.isAbsolutePath) return nil;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return nil;
    struct stat s;
    if (fstat(fd, &s) || !S_ISREG(s.st_mode)) { close(fd); return nil; }
    int last = -10;
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    unsigned char data[65536], digest[CC_SHA256_DIGEST_LENGTH];
    ssize_t length;
    off_t total = 0;
    while ((length = read(fd, data, sizeof(data))) > 0) {
        CC_SHA256_Update(&ctx, data, (CC_LONG)length);
        total += length;
        if (s.st_size >= 64 * 1024 * 1024) {
            int percent = (int)(100.0 * total / s.st_size);
            if (percent >= last + 10) {
                KProgress([NSString stringWithFormat:@"Integrität prüfen · %d %%",percent]);
                last = percent;
            }
        }
    }
    close(fd);
    if (length < 0 || total != s.st_size) return nil;
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString stringWithCapacity:64];
    for (size_t i = 0; i < sizeof(digest); i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

// The destination is a unique version or a content-addressed cache entry.
// Never repair a mismatch by replacing an existing file.
static NSString *transfer(NSString *source, NSString *dest, NSString *expected, BOOL stage) {
    if (!dest.isAbsolutePath || !source.isAbsolutePath || [source isEqual:dest])
        return @"Ungültiger Dateipfad";
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *parent = dest.stringByDeletingLastPathComponent;
    if (![fm createDirectoryAtPath:parent withIntermediateDirectories:YES attributes:nil error:nil])
        return @"Zielordner nicht verfügbar";
    if (stage) {
        if ([fm isUbiquitousItemAtURL:[NSURL fileURLWithPath:parent]])
            return @"Cache muss lokal sein";
        if ([KSHA256(dest) isEqual:expected]) return nil;
    }
    NSString *issue = KFetch(source);
    if (issue) return issue;
    NSURL *from = [NSURL fileURLWithPath:source];
    NSURL *to = [NSURL fileURLWithPath:dest];
    NSError *coordinationError = nil;
    __block NSString *failure = @"Dateiübertragung fehlgeschlagen";
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:from options:0 writingItemAtURL:to options:0
        error:&coordinationError byAccessor:^(NSURL *src, NSURL *dst) {
        if (![dst isEqual:to] || ![src isEqual:from]) { failure = @"Datei verschoben"; return; }
        if (conflicts(src) || ([fm fileExistsAtPath:dest] && conflicts(dst))) {
            failure = @"Synchronisationskonflikt"; return;
        }
        NSString *digest = expected ?: KSHA256(source);
        if (!digest) { failure = @"Quelle nicht lesbar"; return; }
        if ([fm fileExistsAtPath:dest]) {
            failure = [KSHA256(dest) isEqual:digest] ? nil : @"Zieldatei weicht ab";
            return;
        }
        NSString *tmp = [parent stringByAppendingPathComponent:
            [@".kairo-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        if (![resource(src, NSURLIsRegularFileKey) boolValue] ||
            [resource(src, NSURLIsSymbolicLinkKey) boolValue]) return;
        if (![fm copyItemAtPath:source toPath:tmp error:nil]) {
            failure = @"Kopie fehlgeschlagen. Speicherplatz und Zugriffsrechte prüfen.";
            return;
        }
        if (![KSHA256(tmp) isEqual:digest]) failure = @"Prüfsumme stimmt nicht überein";
        else if (!renamex_np(tmp.fileSystemRepresentation, dest.fileSystemRepresentation, RENAME_EXCL)) {
            failure = nil;
            return;
        }
        [fm removeItemAtPath:tmp error:nil];
    }];
    return coordinationError ? @"Dateizugriff konnte nicht koordiniert werden" : failure;
}

NSString *KStage(NSString *source, NSString *dest, NSString *expectedSHA256) {
    if (expectedSHA256.length != 64) return @"Ungültige Prüfsumme";
    return transfer(source, dest, expectedSHA256.lowercaseString, YES);
}

NSString *KPublish(NSString *source, NSString *dest) {
    return transfer(source, dest, nil, NO);
}

NSString *KPublishVerified(NSString *source, NSString *dest, NSString *expectedSHA256) {
    if (expectedSHA256.length != 64) return @"Ungültige Prüfsumme";
    return transfer(source, dest, expectedSHA256.lowercaseString, NO);
}
