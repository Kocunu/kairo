#import <AppKit/AppKit.h>
#import "cloud.h"
#import <sys/file.h>
#import <unistd.h>
#import <ImageIO/ImageIO.h>
#import <os/log.h>

extern BOOL KSafePath(NSString *);
extern NSString *KROM(NSString *,NSString *);
extern NSString *KPack(NSString *,NSString *);
extern NSString *KUnpack(NSString *,NSString *);
extern NSString *KList(NSString *);
#define FM NSFileManager.defaultManager
#define PATH(a,b) [(a) stringByAppendingPathComponent:(b)]
static NSString *root(void) {
    return NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"] ?: PATH(NSHomeDirectory(),@"Library/Application Support/Kairo");
}
static BOOL mkdirs(NSString *p) {
    return [FM createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:NULL];
}
static NSString *str(const void *p,size_t n) {
    return [[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding];
}
static BOOL clean(NSString *s) {
    return [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound;
}
static NSString *pending;
static BOOL working;
static NSString *choose(NSString *kind) {
    if ([kind isEqual:@"rename"]) {
        NSAlert *a=[NSAlert new]; a.messageText=@"Titel ändern";
        NSTextField *f=[[NSTextField alloc] initWithFrame:NSMakeRect(0,0,350,28)];
        a.accessoryView=f; a.window.initialFirstResponder=f;
        [a addButtonWithTitle:@"Speichern"]; [a addButtonWithTitle:@"Abbrechen"];
        return [a runModal]==NSAlertFirstButtonReturn ? f.stringValue : nil;
    }
    NSOpenPanel *p=NSOpenPanel.openPanel;
    p.canChooseDirectories=[kind isEqual:@"cloud"] || [kind isEqual:@"folder"];
    p.canCreateDirectories=[kind isEqual:@"cloud"];
    p.canChooseFiles=!p.canChooseDirectories;
    p.prompt=@"Auswählen";
    if ([p runModal]!=NSModalResponseOK) return nil;
    if ([kind isEqual:@"emulator"]) return [NSBundle bundleWithURL:p.URL].executablePath ?: p.URL.path;
    return p.URL.path;
}
static void submit(NSString *kind,NSString *game,NSString *value) {
    if (working) return;
    if ([@[@"rename",@"cloud",@"emulator",@"import",@"folder",@"cover"] containsObject:kind]) {
        value=choose(kind);
        if (!value.length) return;
    }
    if (!clean(value)) { pending=@"status\tUngültige Eingabe"; return; }
    working=YES;
    pending=[kind isEqual:@"play"] ? @"busy\tSpiel wird geprüft und ausgeführt …" : @"busy\tBibliothek wird aktualisiert …";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        @autoreleasepool {
            NSTask *task=[NSTask new];
            task.executableURL=NSBundle.mainBundle.executableURL;
            task.arguments=@[@"--worker",kind,game,value];
            NSPipe *pipe=NSPipe.pipe; task.standardOutput=pipe;
            NSString *reply=nil;
            if ([task launchAndReturnError:NULL]) {
                NSData *out=pipe.fileHandleForReading.readDataToEndOfFile;
                [task waitUntilExit];
                if (!task.terminationStatus) reply=str(out.bytes,out.length);
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                pending=reply.length ? reply : @"status\tFehler beim Bibliothekszugriff";
                working=NO;
            });
        }
    });
}
uint8_t kairo_theme(void) {
    return [[NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua,NSAppearanceNameAqua]] isEqual:NSAppearanceNameDarkAqua];
}
uint8_t kairo_image(const void *p,size_t n,void *out,size_t len) {
    @autoreleasepool {
        static NSCache *images; static NSMutableSet *loading;
        if (!images) { images=[NSCache new]; images.countLimit=64; loading=[NSMutableSet set]; }
        NSString *key=str(p,n);
        if (!key.length || len!=384*384*4) return 0;
        NSData *bytes=[images objectForKey:key];
        if (bytes.length==len) { memcpy(out,bytes.bytes,len); return 1; }
        if (bytes || [loading containsObject:key] || loading.count>=6) return 0;
        [loading addObject:key];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            @autoreleasepool {
                NSMutableData *data=[NSMutableData data];
                CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:key],NULL);
                if (src) {
                    NSDictionary *opt=@{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge id)kCGImageSourceThumbnailMaxPixelSize:@768,(__bridge id)kCGImageSourceCreateThumbnailWithTransform:@YES};
                    CGImageRef pic=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opt);
                    CFRelease(src);
                    if (pic) {
                        data.length=len;
                        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
                        CGContextRef ctx=CGBitmapContextCreate(data.mutableBytes,384,384,8,1536,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
                        CGFloat w=CGImageGetWidth(pic), h=CGImageGetHeight(pic), scale=384/MAX(w,h);
                        CGContextSetInterpolationQuality(ctx,w<=64?kCGInterpolationNone:kCGInterpolationHigh);
                        CGContextDrawImage(ctx,CGRectMake((384-w*scale)/2,(384-h*scale)/2,w*scale,h*scale),pic);
                        CGContextRelease(ctx); CGColorSpaceRelease(space); CGImageRelease(pic);
                    }
                }
                dispatch_async(dispatch_get_main_queue(), ^{ [images setObject:data forKey:key]; [loading removeObject:key]; });
            }
        });
        return 0;
    }
}
static NSString *launch(NSString *exe,NSString *rom,NSString *dir) {
    NSTask *task=[NSTask new]; task.executableURL=[NSURL fileURLWithPath:exe];
    task.arguments=@[@"--kairo-rom",rom,@"--kairo-root",dir];
    NSPipe *pipe=NSPipe.pipe; task.standardOutput=pipe; task.standardError=NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:NULL]) return @"";
    NSFileHandle *read=pipe.fileHandleForReading;
    double start=0;
    NSMutableData *buf=[NSMutableData data];
    NSData *tag=[@"KAIRO_STARTED" dataUsingEncoding:NSUTF8StringEncoding];
    while (YES) {
        @autoreleasepool {
            NSData *d=read.availableData;
            if (!d.length) break;
            if (start==0) {
                [buf appendData:d];
                if ([buf rangeOfData:tag options:0 range:NSMakeRange(0,buf.length)].location!=NSNotFound)
                    start=NSProcessInfo.processInfo.systemUptime;
                if (buf.length>65536) [buf replaceBytesInRange:NSMakeRange(0,buf.length-32) withBytes:NULL length:0];
            }
        }
    }
    [task waitUntilExit];
    if (!start) return @"";
    return [NSString stringWithFormat:@"%lld\t%d",(long long)(NSProcessInfo.processInfo.systemUptime-start),task.terminationStatus];
}
static int sessionFD=-1;
static NSString *request(NSArray<NSString *> *parts) {
    if (!parts.count) return nil;
    NSString *op=parts[0], *a=parts.count>1?parts[1]:@"", *b=parts.count>2?parts[2]:@"", *c=parts.count>3?parts[3]:@"";
#define IS(x) [op isEqual:@x]
    if (IS("reduce")) return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion?@"1":@"0";
    if (IS("contrast")) return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast?@"1":@"0";
    if (IS("dbError")) {
        os_log_error(OS_LOG_DEFAULT,"Kairo library transaction or response failed");
        return nil;
    }
    if (IS("playID")) {
        NSArray *args=NSProcessInfo.processInfo.arguments;
        return args.count==3 && [args[1] isEqual:@"--play"] ? args[2] : nil;
    }
    if (IS("snapshot")) return NSProcessInfo.processInfo.environment[@"KAIRO_SNAPSHOT"];
    if (IS("route")) return NSProcessInfo.processInfo.environment[@"KAIRO_ROUTE"];
    if (IS("poll")) {
        static BOOL initial;
        if (!initial) { initial=YES; submit(@"load",@"",@""); }
        NSString *s=pending; pending=nil; return s;
    }
    if (IS("action")) { submit(a,b,c); return nil; }
    if (IS("root")) {
        static int fd;
        if (!mkdirs(root())) return nil;
        fd=open(PATH(root(),@".lock").fileSystemRepresentation,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
        return (fd>=0 && !flock(fd,LOCK_EX|LOCK_NB))?root():nil;
    }
    if (IS("cache")) return NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"] ? PATH(root(),@"Cache") : PATH(NSHomeDirectory(),@"Library/Caches/Kairo");
    if (IS("default")) return PATH(NSHomeDirectory(),@"fun/sora-kairo/build/bundle/SORA.app/Contents/MacOS/SORA");
    if (IS("check")) {
        NSBundle *bundle=[NSBundle bundleWithPath:a.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent];
        if (![bundle.bundleIdentifier isEqual:@"com.kocunu.sora.kairo"] || ![bundle.executablePath isEqual:a] || ![FM isExecutableFileAtPath:a]) return nil;
        return [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    }
    if (IS("date")) {
        NSDateFormatter *fmt=[NSDateFormatter new]; fmt.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        fmt.dateFormat=@"yyyy-MM-dd HH:mm:ss"; fmt.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0]; return [fmt stringFromDate:NSDate.date];
    }
    if (IS("uuid")) return NSUUID.UUID.UUIDString.lowercaseString;
    if (IS("scan")) {
        NSMutableArray *out=[NSMutableArray array];
        for (NSString *rel in [FM enumeratorAtPath:a]) {
            if (clean(rel) && [@[@"3ds",@"cci"] containsObject:rel.pathExtension.lowercaseString]) [out addObject:PATH(a,rel)];
        }
        return [out componentsJoinedByString:@"\n"];
    }
    if (IS("exists")) return [FM fileExistsAtPath:a]?@"1":@"0";
    if (IS("size")) return @([FM attributesOfItemAtPath:a error:NULL].fileSize).stringValue;
    if (IS("name")) return a.lastPathComponent.stringByDeletingPathExtension;
    if (IS("ext")) return a.pathExtension.lowercaseString;
    if (IS("mkdir")) return mkdirs(a)?@"1":@"0";
    if (IS("reveal")) { [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:a]]]; return nil; }
    if (IS("art")) {
        CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:a],NULL);
        if (!src) return @"Bild nicht lesbar";
        NSDictionary *opt=@{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge id)kCGImageSourceThumbnailMaxPixelSize:@64};
        CGImageRef image=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opt);
        CFRelease(src);
        if (!image) return @"Bild nicht lesbar";
        CGImageRelease(image); return KPublish(a,b);
    }
    if (IS("rom")) return KROM(a,b);
    if (IS("hash")) return KSHA256(a);
    if (IS("fetch")) return KFetch(a);
    if (IS("stage")) return KStage(a,b,c);
    if (IS("publish")) return KSafePath(a) && KSafePath(b) ? KPublish(a,b) : @"Unsicherer Pfad";
    if (IS("status")) return KStatus(a);
    if (IS("list")) return KList(a) ?: @"!";
    if (IS("discard")) {
        NSString *file=a.stringByStandardizingPath;
        if ([file.stringByDeletingLastPathComponent isEqual:PATH(root(),@"Versions/Pending")] && file.lastPathComponent.length==32) unlink(file.fileSystemRepresentation);
        return nil;
    }
    if (IS("pack")) return KPack(a,b);
    if (IS("unpack")) return KUnpack(a,b);
    if (IS("lock")) {
        if (!KSafePath(a) || !mkdirs(a)) return @"0";
        sessionFD=open(PATH(a,@".sora-session.lock").fileSystemRepresentation,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
        return (sessionFD>=0 && !flock(sessionFD,LOCK_EX|LOCK_NB))?@"1":@"0";
    }
    if (IS("unlock")) {
        if (sessionFD>=0) { close(sessionFD); sessionFD=-1; }
        return nil;
    }
    if (IS("launch")) return launch(a,b,c);
    return @"Unbekannter Systemaufruf";
}
static NSData *result;
size_t kairo_request(const void *p,size_t n) {
    @autoreleasepool {
        result=[request([str(p,n) componentsSeparatedByString:@"\t"]) dataUsingEncoding:NSUTF8StringEncoding];
        return result.length;
    }
}
void kairo_read(void *out,size_t n) {
    if (n==result.length) memcpy(out,result.bytes,n);
    result=nil;
}
