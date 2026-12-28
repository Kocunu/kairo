#import <AppKit/AppKit.h>
#import <sys/file.h>
#import <unistd.h>

static NSString *mgba(void) {
    for (NSString *dir in @[@"/Applications", [@"~/Applications" stringByExpandingTildeInPath]]) {
        NSBundle *app=[NSBundle bundleWithPath:[dir stringByAppendingPathComponent:@"mGBA.app"]];
        if (app.executablePath && [NSFileManager.defaultManager isExecutableFileAtPath:app.executablePath])
            return app.executablePath;
    }
    return @"";
}

// Each line is a separate argument, passed verbatim without a shell.
NSString *KChooseProfile(NSString *exe) {
    NSAlert *prompt=[NSAlert new];
    prompt.messageText=@"Eigenes Emulatorprofil";
    prompt.informativeText=@"Ein Argument pro Zeile. {rom} steht für die lokale Spieldatei, {root} für den eigenen Datenordner. Die automatische SORA-Sicherung ist für eigene Profile aus.";
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(0,0,370,96)];
    NSTextView *text=[[NSTextView alloc] initWithFrame:scroll.bounds];
    text.richText=NO; text.string=@"{rom}";
    scroll.documentView=text; scroll.hasVerticalScroller=YES; prompt.accessoryView=scroll;
    [prompt addButtonWithTitle:@"Profil speichern"]; [prompt addButtonWithTitle:@"Abbrechen"];
    if ([prompt runModal]!=NSAlertFirstButtonReturn || ![text.string containsString:@"{rom}"]) return nil;
    return [NSString stringWithFormat:@"%@|%@",exe,[[text.string componentsSeparatedByString:@"\n"] componentsJoinedByString:@"|"]];
}

NSString *KProfile(NSArray<NSString *> *parts) {
    NSString *op=parts[1], *profile=parts[2];
    if ([op isEqual:@"mgba"]) return mgba();
    if ([op isEqual:@"bundle"]) return [NSBundle bundleWithPath:profile].executablePath;
    NSArray *fields=[profile componentsSeparatedByString:@"|"];
    NSString *exe=fields.firstObject;
    if (!exe.isAbsolutePath || ![NSFileManager.defaultManager isExecutableFileAtPath:exe]) return @"";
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
