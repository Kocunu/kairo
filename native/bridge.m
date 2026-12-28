#import <AppKit/AppKit.h>
#import "cloud.h"
#import <sys/file.h>
#import <unistd.h>
#import <pwd.h>
#import <ImageIO/ImageIO.h>
#import <os/log.h>

extern NSString *KSwitchArt(NSString *,NSArray *);
extern NSString *KShare(NSString *,NSArray *);
extern NSString *KVault(NSString *,NSArray *);
extern NSString *KNX(NSString *,NSArray *);
extern NSString *KSystem(NSString *,NSArray *);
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
extern NSString *KProfile(NSArray *);
extern NSString *KChooseProfile(NSString *);
extern NSString *KPacks(NSString *,NSArray *);
extern NSString *KCatalog(NSString *,NSString *,NSString *,NSString *);
static NSString *pending;
static BOOL textures;
extern NSString *KSora(NSString *,NSArray *);
extern NSString *KSaveGuard(NSString *,NSArray *);
extern NSString *KSaveCompared(NSString *,NSString *);
extern NSString *KSavePayload(NSString *);
void KProgress(NSString *message) {
    NSString *path=NSProcessInfo.processInfo.environment[@"KAIRO_PROGRESS"];
    if (path && clean(message) && [path.stringByDeletingLastPathComponent isEqual:root()] && [path.lastPathComponent hasPrefix:@".progress-"])
        [message writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
static NSString *lastProgress;
static NSString *progressPath;
@interface KActions : NSObject
@property(copy) NSString *result;
@end
@implementation KActions
- (void)pick:(NSMenuItem *)item { self.result=item.representedObject; }
@end
static NSString *menu(NSString *list) {
    NSMenu *m=[NSMenu new]; KActions *target=[KActions new];
    for (NSString *pair in [list componentsSeparatedByString:@"|"]) {
        NSArray *kv=[pair componentsSeparatedByString:@"="];
        if (kv.count!=2) continue;
        NSMenuItem *i=[m addItemWithTitle:kv[1] action:@selector(pick:) keyEquivalent:@""];
        i.target=target; i.representedObject=kv[0];
    }
    [m popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
    return target.result;
}
static BOOL working;
static NSString *choose(NSString *kind) {
    if ([kind isEqual:@"rename"] || [kind isEqual:@"limit"]) {
        NSAlert *a=[NSAlert new]; a.messageText=[kind isEqual:@"limit"]?@"Cache-Limit in MiB · 0 für unbegrenzt":@"Titel ändern";
        NSTextField *f=[[NSTextField alloc] initWithFrame:NSMakeRect(0,0,350,28)];
        a.accessoryView=f; a.window.initialFirstResponder=f;
        [a addButtonWithTitle:@"Speichern"]; [a addButtonWithTitle:@"Abbrechen"];
        return [a runModal]==NSAlertFirstButtonReturn ? f.stringValue : nil;
    }
    NSOpenPanel *p=NSOpenPanel.openPanel;
    p.canChooseDirectories=[@[@"vault-directory",@"vaultFolder",@"vault-import"] containsObject:kind] || [kind isEqual:@"cloud"] || [kind isEqual:@"folder"] || [kind isEqual:@"importPack"] || [kind isEqual:@"importMod"];
    p.canCreateDirectories=[kind isEqual:@"vaultFolder"] || [kind isEqual:@"cloud"];
    p.canChooseFiles=!p.canChooseDirectories;
    p.prompt=@"Auswählen";
    if ([p runModal]!=NSModalResponseOK) return nil;
    if ([kind isEqual:@"newProfile"] && [p.URL.path containsString:@"|"]) return nil;
    if ([kind isEqual:@"newProfile"]) return KChooseProfile([NSBundle bundleWithURL:p.URL].executablePath ?: p.URL.path);
    if ([kind isEqual:@"emulator"]) return [NSBundle bundleWithURL:p.URL].executablePath ?: p.URL.path;
    return p.URL.path;
}
static void submit(NSString *kind,NSString *game,NSString *value) {
    if (working) return;
    if ([kind isEqual:@"credentials"]) { pending=[@"status\t" stringByAppendingString:KCatalog(root(),@"",@"credentials",@"")]; return; }
    if ([@[@"vaultFolder",@"vault-directory",@"vault-import",@"rename",@"cloud",@"emulator",@"import",@"folder",@"cover",@"newProfile",@"limit",@"importPack",@"importMod",@"manualHero",@"manualLogo",@"standalone"] containsObject:kind]) {
        value=choose(kind);
        if (!value.length) return;
    }
    if (!clean(value)) { pending=@"status\tUngültige Eingabe"; return; }
    if ([@[@"vault-restore",@"vault-import",@"vault-directory"] containsObject:kind] || ([kind isEqual:@"vault-allow"] && [value isEqual:@"1"])) {
        NSAlert *prompt=[NSAlert new];
        prompt.messageText= [kind isEqual:@"vault-directory"]?@"Nur diesen Spielstandordner verwalten?":([kind isEqual:@"vault-allow"]?@"Abgleich für dieses Spiel aktivieren?":@"Diesen Stand übernehmen?");
        prompt.informativeText=[kind isEqual:@"vault-directory"]?@"Wähle ausschließlich einen eigenen Ordner für Spielstände. Bei Wiederherstellung wird der gesamte Inhalt ersetzt.":([kind isEqual:@"vault-allow"]?@"Beim Abgleich werden kompatible Spielstände in den gewählten Ordner geschrieben und neuere Stände bei eindeutiger Historie übernommen.":@"Das Spiel muss geschlossen sein. Der aktuelle Stand wird vor dem Austausch gesichert.");
        [prompt addButtonWithTitle:@"Bestätigen"]; [prompt addButtonWithTitle:@"Abbrechen"];
        if([prompt runModal]!=NSAlertFirstButtonReturn)return;
    }
    if ([kind isEqual:@"publishGame"] || [kind isEqual:@"removePack"] || [kind isEqual:@"removeMod"]) {
        NSAlert *a=[NSAlert new];
        a.messageText=[kind isEqual:@"publishGame"]?@"Dieses Spiel in den ausgewählten Cloud-Ordner kopieren?":@"Paket deaktivieren und lokal archivieren?";
        a.informativeText=@"Das Original bleibt erhalten.";
        [a addButtonWithTitle:@"Fortfahren"]; [a addButtonWithTitle:@"Abbrechen"];
        if ([a runModal]!=NSAlertFirstButtonReturn) return;
    }
    working=YES;
    lastProgress=nil;
    progressPath=PATH(root(), [@".progress-" stringByAppendingString:NSUUID.UUID.UUIDString]);
    pending=([kind isEqual:@"play"] || [kind isEqual:@"playFresh"]) ? @"busy\tSpiel wird geprüft und ausgeführt …" : @"busy\tBibliothek wird aktualisiert …";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        @autoreleasepool {
            NSTask *task=[NSTask new];
            task.executableURL=NSBundle.mainBundle.executableURL;
            NSMutableDictionary *env=[NSProcessInfo.processInfo.environment mutableCopy];
            env[@"KAIRO_PROGRESS"]=progressPath; task.environment=env;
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
                working=NO; unlink(progressPath.fileSystemRepresentation);
            });
        }
    });
}
uint8_t kairo_theme(void) {
    NSString *override=NSProcessInfo.processInfo.environment[@"KAIRO_THEME"];
    if (override.length) return [override isEqual:@"dark"];
    return [[NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameDarkAqua,NSAppearanceNameAqua]] isEqual:NSAppearanceNameDarkAqua];
}
static NSString *launch(NSString *exe,NSString *rom,NSString *dir,BOOL native,BOOL fresh) {
    NSTask *task=[NSTask new]; task.executableURL=[NSURL fileURLWithPath:exe];
    NSMutableDictionary *env=[NSProcessInfo.processInfo.environment mutableCopy];
    [env removeObjectForKey:@"KAIRO_PROGRESS"];
    [env removeObjectsForKeys:@[@"KAIRO_NATIVE_PROFILE",@"KAIRO_TEXTURES",@"KAIRO_SORA_PREFS",@"KAIRO_FRESH_SHADERS"]];
    NSBundle *bundle=[NSBundle bundleWithPath:exe.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent];
    BOOL upstream=native && !env[@"KAIRO_TEST_ROOT"] && [bundle.bundleIdentifier isEqual:@"com.kocunu.sora"] && [[bundle objectForInfoDictionaryKey:@"SORALaunchProtocol"] integerValue]==1;
    if(native && !upstream){
        if(fresh)env[@"KAIRO_FRESH_SHADERS"]=@"1";
        env[@"KAIRO_NATIVE_PROFILE"]=@"1";
        if(env[@"KAIRO_TEST_ROOT"]){ env[@"KAIRO_SORA_PREFS"]=PATH(root(),@"SORA.plist"); env[@"HOME"]=root(); env[@"CFFIXED_USER_HOME"]=root(); }
    } else if(!upstream) env[@"KAIRO_TEXTURES"]=textures?@"1":@"0";
    task.environment=env;
    task.arguments=@[@"--kairo-rom",rom,@"--kairo-root",dir];
    if(upstream)task.arguments=fresh?@[@"--sora-rom",rom,@"--fresh-shaders"]:@[@"--sora-rom",rom];
    NSPipe *pipe=NSPipe.pipe; task.standardOutput=pipe; task.standardError=NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:NULL]) return @"";
    NSFileHandle *read=pipe.fileHandleForReading;
    double start=0;
    NSMutableData *buf=[NSMutableData data];
    NSData *tag=[(upstream?@"SORA_STARTED":@"KAIRO_STARTED") dataUsingEncoding:NSUTF8StringEncoding];
    while (YES) {
        @autoreleasepool {
            NSData *d=read.availableData;
            if (!d.length) break;
            if (start==0) {
                [buf appendData:d];
                if ([buf rangeOfData:tag options:0 range:NSMakeRange(0,buf.length)].location!=NSNotFound)
                    { start=NSProcessInfo.processInfo.systemUptime; KProgress(@"SORA läuft · Spielzeit wird erfasst"); }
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
    if (IS("switchArt")) return KSwitchArt(root(),parts);
    if (IS("nx")) return KNX(root(),parts);
    if (IS("share")) return KShare(root(),parts) ?: @"";
    if (IS("vault")) return KVault(root(),parts);
    if (IS("system") && [a isEqual:@"hint"]) return KSystem(@"",parts);
    if (IS("overlap") || IS("system") || IS("idle") || IS("versionKey") || IS("appVersion") || IS("dedicated")) return KSystem(root(),parts);
    if (IS("catalog")) return KCatalog(root(),a,b,c);
    if (IS("packs")) {
        NSString *answer=KPacks(root(),parts);
        if ([a isEqual:@"prepare"] && !answer.length) {
            NSArray *info=[KPacks(root(),@[@"packs",@"inspect",b,c,@""]) componentsSeparatedByString:@"\t"];
            textures=info.count>3 && [info[3] isEqual:@"1"];
        }
        return answer;
    }
    if (IS("storage")) return KStorage(root(),parts);
    if (IS("profile")) return KProfile(parts);
    if (IS("menu")) return menu(a);
    if (IS("progress")) { KProgress(a); return nil; }
    if (IS("frames")) return NSProcessInfo.processInfo.environment[@"KAIRO_FRAMES"];
    if (IS("frameLog")) {
        NSString *path=NSProcessInfo.processInfo.environment[@"KAIRO_FRAMES"];
        if ([path.stringByDeletingLastPathComponent isEqual:root()] && [path.lastPathComponent isEqual:@"times.txt"])
            [a writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return nil;
    }
    if (IS("resolution")) {
        CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:a],NULL);
        if (!src) return @"";
        NSDictionary *props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));
        CFRelease(src);
        return [NSString stringWithFormat:@"%@ × %@",props[(__bridge id)kCGImagePropertyPixelWidth],props[(__bridge id)kCGImagePropertyPixelHeight]];
    }
    if (IS("viewport")) return NSProcessInfo.processInfo.environment[@"KAIRO_VIEWPORT"];
    if (IS("theme")) return NSProcessInfo.processInfo.environment[@"KAIRO_THEME"];
    if (IS("screen")) {
        NSRect r=NSScreen.mainScreen.visibleFrame;
        return [NSString stringWithFormat:@"%ldx%ld",(long)r.size.width,(long)r.size.height];
    }
    if (IS("accent")) {
        NSColor *color=[NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        return @(((int)(color.redComponent*255)<<16)|((int)(color.greenComponent*255)<<8)|(int)(color.blueComponent*255)).stringValue;
    }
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
        if (!pending && working) {
            NSString *msg=[NSString stringWithContentsOfFile:progressPath encoding:NSUTF8StringEncoding error:nil];
            if (msg.length && ![lastProgress isEqual:msg]) { lastProgress=msg; return [@"busy\t" stringByAppendingString:msg]; }
        }
        NSString *s=pending; pending=nil; return s;
    }
    if (IS("action")) { submit(a,b,c); return nil; }
    if (IS("root")) {
        static int fd;
        if (NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"]) {
            struct passwd *user=getpwuid(getuid());
            if (!user || !root().isAbsolutePath || !KSafePath(root())) return nil;
            NSString *support=PATH([NSString stringWithUTF8String:user->pw_dir],@"Library/Application Support");
            NSString *path=root().stringByResolvingSymlinksInPath;
            for (NSString *live in @[support,PATH(support,@"SORA"),PATH(support,@"Kairo")])
                if ([path caseInsensitiveCompare:live]==NSOrderedSame || (![live isEqual:support] && [path.lowercaseString hasPrefix:[live.lowercaseString stringByAppendingString:@"/"]])) return nil;
        }
        if (!mkdirs(root())) return nil;
        fd=open(PATH(root(),@".lock").fileSystemRepresentation,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
        return (fd>=0 && !flock(fd,LOCK_EX|LOCK_NB))?root():nil;
    }
    if (IS("cache")) return NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"] ? PATH(root(),@"Cache") : PATH(NSHomeDirectory(),@"Library/Caches/Kairo");
    if (IS("default")) {
        for (NSString *path in @[@"~/Applications/SORA Kairo.app",@"/Applications/SORA Kairo.app",@"~/fun/sora-kairo/build/bundle/SORA.app"]) {
            NSBundle *app=[NSBundle bundleWithPath:path.stringByExpandingTildeInPath];
            if ([app.bundleIdentifier isEqual:@"com.kocunu.sora.kairo"]) return app.executablePath;
        }
        return nil;
    }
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
            if (clean(rel) && [@[@"3ds",@"cci",@"gba"] containsObject:rel.pathExtension.lowercaseString]) [out addObject:PATH(a,rel)];
        }
        return [out componentsJoinedByString:@"\n"];
    }
    if (IS("exists")) return [FM fileExistsAtPath:a]?@"1":@"0";
    if (IS("size")) return @([FM attributesOfItemAtPath:a error:NULL].fileSize).stringValue;
    if (IS("name")) return a.lastPathComponent.stringByDeletingPathExtension;
    if (IS("ext")) return a.pathExtension.lowercaseString;
    if (IS("mkdir")) return mkdirs(a)?@"1":@"0";
    if (IS("reveal")) { if (!NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"]) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:a]]]; return nil; }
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
        if ([file.stringByDeletingLastPathComponent isEqual:PATH(root(),@"Versions/Pending").stringByStandardizingPath] && file.lastPathComponent.length==32) unlink(file.fileSystemRepresentation);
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
    if (IS("launch")) return launch(a,b,c,NO,NO);
    if (IS("nativeLaunch") || IS("freshLaunch")) return launch(a,b,c,YES,IS("freshLaunch"));
    if (IS("sora")) return KSora(root(),parts);
    if (IS("guard")) return KSaveGuard(root(),parts);
    if (IS("compare")) return KSaveCompared(a,b);
    if (IS("payload")) return KSavePayload(a);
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
