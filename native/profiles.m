#import <AppKit/AppKit.h>
#import <sys/file.h>
#import <unistd.h>

static BOOL safeExecutable(NSString *path) {
    return path.isAbsolutePath && ![path containsString:@"|"] &&
        [path rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound &&
        [NSFileManager.defaultManager isExecutableFileAtPath:path];
}

static NSString *mgba(void) {
    for (NSString *dir in @[@"/Applications", [@"~/Applications" stringByExpandingTildeInPath]]) {
        NSBundle *app=[NSBundle bundleWithPath:[dir stringByAppendingPathComponent:@"mGBA.app"]];
        if (safeExecutable(app.executablePath))
            return app.executablePath;
    }
    return @"";
}

// Each line is a separate argument, passed verbatim without a shell.
NSString *KChooseProfile(NSString *exe) {
    if (!safeExecutable(exe)) return nil;
    NSAlert *prompt=[NSAlert new];
    prompt.messageText=@"Eigenes Emulatorprofil";
    prompt.informativeText=@"Ein Argument pro Zeile. Das Zeichen | ist reserviert. {rom} steht für die lokale Spieldatei, {root} für den eigenen Datenordner. Die automatische SORA-Sicherung ist für eigene Profile aus.";
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,370,96)];
    NSTextView *text=[[NSTextView alloc] initWithFrame:scroll.bounds];
    text.richText=NO; text.string=@"{rom}";
    scroll.documentView=text; scroll.hasVerticalScroller=YES; prompt.accessoryView=scroll;
    [prompt addButtonWithTitle:@"Profil speichern"]; [prompt addButtonWithTitle:@"Abbrechen"];
    if ([prompt runModal]!=NSAlertFirstButtonReturn || ![text.string containsString:@"{rom}"] || [text.string containsString:@"|"]) return nil;
    return [NSString stringWithFormat:@"%@|%@",exe,[[text.string componentsSeparatedByString:@"\n"] componentsJoinedByString:@"|"]];
}

NSString *KProfile(NSArray<NSString *> *parts) {
    if (parts.count<3) return @"";
    NSString *op=parts[1], *profile=parts[2];
    if ([op isEqual:@"mgba"]) return mgba();
    if ([op isEqual:@"bundle"]) {
        NSString *path=[NSBundle bundleWithPath:profile].executablePath;
        return safeExecutable(path) ? path : @"";
    }
    NSArray *fields=[profile componentsSeparatedByString:@"|"];
    NSString *exe=fields.firstObject;
    if (!safeExecutable(exe)) return @"";
    if ([op isEqual:@"validate"]) {
        for (NSUInteger i=1;i<fields.count;i++) if ([fields[i] containsString:@"{rom}"]) return @"1";
        return @"";
    }
    if ([op isEqual:@"name"]) return exe.lastPathComponent;
    if (![op isEqual:@"run"] || parts.count!=5) return @"";
    NSString *rom=parts[3], *root=parts[4];
    NSMutableArray *args=[NSMutableArray array];
    for (NSUInteger i=1;i<fields.count;i++) {
        NSString *arg=[fields[i] stringByReplacingOccurrencesOfString:@"{root}" withString:root];
        [args addObject:[arg stringByReplacingOccurrencesOfString:@"{rom}" withString:rom]];
    }
    NSTask *task=[NSTask new]; task.executableURL=[NSURL fileURLWithPath:exe];
    task.currentDirectoryURL=[NSURL fileURLWithPath:root];
    NSMutableDictionary *environment=[NSProcessInfo.processInfo.environment mutableCopy];
    for (NSString *key in environment.allKeys) if ([key hasPrefix:@"KAIRO_"]) [environment removeObjectForKey:key];
    task.environment=environment;
    task.arguments=args; task.standardOutput=NSFileHandle.fileHandleWithNullDevice;
    task.standardError=NSFileHandle.fileHandleWithNullDevice;
    double start=NSProcessInfo.processInfo.systemUptime;
    if (![task launchAndReturnError:nil]) return @"";
    [task waitUntilExit];
    return [NSString stringWithFormat:@"%lld\t%d",(long long)(NSProcessInfo.processInfo.systemUptime-start),task.terminationStatus];
}
