#import <AppKit/AppKit.h>
#import "cloud.h"
extern BOOL KSafePath(NSString *);
extern NSString *KROM(NSString *,NSString *);
extern NSString *KSaveGuard(NSString *,NSArray *);
#define FM NSFileManager.defaultManager
static NSString *join(NSString *p,NSString *c) {return [p stringByAppendingPathComponent:c];}
static BOOL clean(NSString *p) {
    return p.length && [p rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound;
}
static NSDictionary *environment(void) {return NSProcessInfo.processInfo.environment;}
static BOOL test(void) {return environment()[@"KAIRO_TEST_ROOT"]!=nil;}
static NSString *dataPath(NSString *root) {
    return test()?join(root,@"SORA"):join(NSHomeDirectory(),@"Library/Application Support/SORA");
}
static BOOL directory(NSString *p) {
    BOOL dir=NO;
    return clean(p) && [FM fileExistsAtPath:p isDirectory:&dir] && dir && KSafePath(p);
}
static NSBundle *bundle(NSString *path,NSString *bid) {
    if(!clean(path) || !path.isAbsolutePath) return nil;
    if (![path.pathExtension isEqual:@"app"])
        path=path.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
    NSBundle *b=[NSBundle bundleWithPath:path];
    return [b.bundleIdentifier isEqual:bid] && [FM isExecutableFileAtPath:b.executablePath] ? b:nil;
}
static NSBundle *stock(NSString *root,NSString *selected) {
    NSString *bid=@"com.kocunu.sora";
    if(test()) return bundle(join(root,@"SORA.app"),bid);
    if(selected.length) return bundle(selected,bid);
    NSBundle *b=bundle(@"/Applications/SORA.app",bid) ?: bundle(join(NSHomeDirectory(),@"Applications/SORA.app"),bid);
    return b ?: bundle([NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bid].path,bid);
}
static NSBundle *adapter(NSString *selected) {
    NSString *bid=@"com.kocunu.sora.kairo.native";
    NSArray *paths=test()?@[environment()[@"KAIRO_SORA_ADAPTER"] ?: @""]:
        (selected.length?@[selected]:@[@"~/Applications/SORA-021.app",@"/Applications/SORA-021.app",@"~/fun/sora-kairo/build/bundle/SORA-021.app"]);
    for (NSString *p in paths) {
        NSBundle *b=bundle(p.stringByExpandingTildeInPath,bid);
        if([[b objectForInfoDictionaryKey:@"KairoProfileProtocol"] integerValue]==1) return b;
    }
    return nil;
}
static NSDictionary *prefs(NSString *root) {
    return test()?[NSDictionary dictionaryWithContentsOfFile:join(root,@"SORA.plist")]:
        [NSUserDefaults.standardUserDefaults persistentDomainForName:@"com.kocunu.sora"];
}
static BOOL hasContents(NSString *path) {
    if(!directory(path))return NO;
    for(NSString *n in [FM contentsOfDirectoryAtPath:path error:nil]) if(![n hasPrefix:@"."])return YES;
    return NO;
}
static NSString *version(NSBundle *b) {
    return [b objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
}
static BOOL compatible(NSBundle *a,NSBundle *b) {
    if(!a || !b || !version(a).length)return NO;
    return [version(a) isEqual:version(b)] &&
        [[a objectForInfoDictionaryKey:@"CFBundleVersion"] isEqual:[b objectForInfoDictionaryKey:@"CFBundleVersion"]];
}
// Keep paths derived on the local Mac. Neither the game manifest nor SQLite can
// redirect an existing profile to a different data directory.
NSString *KSora(NSString *root,NSArray<NSString*> *parts) {
    if(parts.count<2)return nil;
    NSString *op=parts[1], *x=parts.count>2?parts[2]:@"", *y=parts.count>3?parts[3]:@"";
    NSString *base=dataPath(root);
    if([op isEqual:@"identify"]) {
        if(bundle(x,@"com.kocunu.sora")) return @"stock";
        if([adapter(x).executablePath isEqual:x])return @"adapter";
        return @"";
    }
    if([op isEqual:@"installed"]) return (directory(base) || stock(root,@""))?@"1":@"0";
    if([op isEqual:@"overview"] || [op isEqual:@"preflight"]) {
        NSBundle *a=stock(root,x),*b=adapter(y);
        if(!test() && !y.length && [[a objectForInfoDictionaryKey:@"SORALaunchProtocol"] integerValue]==1)b=a;
        NSDictionary *settings=prefs(root);
        if([op isEqual:@"preflight"]) {
            if(!directory(base))return @"SORA-Datenordner fehlt · Profil prüfen";
            if(!b)return @"Startadapter für bestehende SORA-Profile fehlt";
            if(!test() && !settings)return @"SORA-Konfiguration fehlt · SORA zuerst einrichten";
            if(!test() && !a)return @"SORA-Installation nicht gefunden";
            if(a && !compatible(a,b))return @"SORA-Version und Startadapter passen nicht zusammen";
            if(test() && (!KSafePath(join(root,@"SORA.plist")) || !settings))return @"Testprofil fehlt";
            if(!test())for(NSString *bid in @[@"com.kocunu.sora",@"com.kocunu.sora.kairo.native"])
                if([NSRunningApplication runningApplicationsWithBundleIdentifier:bid].count)
                    return @"SORA zuerst beenden · Spielstand ist in Verwendung";
            return @"";
        }
        NSUInteger kb=0,games=0;
        for(NSString *key in settings){
            if([key hasPrefix:@"fuji.controls.keyboard."])kb++;
            if([key hasPrefix:@"fuji.pergame."])games++;
        }
        NSString *domain=test()?join(root,@"SORA.plist"):join(NSHomeDirectory(),@"Library/Preferences/com.kocunu.sora.plist");
        return [@[base,a.bundlePath?:@"",version(a),b.executablePath?:@"",version(b),domain,@(kb).stringValue,@(games).stringValue,compatible(a,b)?@"1":@"0"] componentsJoinedByString:@"\t"];
    }
    if([op isEqual:@"original"]) {
        if(parts.count<5 || !x.isAbsolutePath || !KSafePath(x) || ![KStatus(x) isEqual:@"Lokal gespeichert"])return @"";
        return [KROM(x,nil) isEqual:parts[4]] && [KSHA256(x) isEqual:y]?x:@"";
    }
    if([op isEqual:@"game"] && parts.count>=5) {
        if(x.length!=64 || y.length!=16 || [[x stringByAppendingString:y] rangeOfCharacterFromSet:
           [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet].location!=NSNotFound)return nil;
        BOOL native=[parts[4] isEqual:@"native"];
        if(!native)base=join(join(root,@"Sessions"),x);
        NSString *tid=y.uppercaseString;
        NSString *textures=join(join(base,@"load/textures"),tid);
        NSString *mods=join(join(base,@"load/mods"),tid);
        NSDictionary *over=native?prefs(root)[[@"fuji.pergame." stringByAppendingString:tid]]:nil;
        if(![over isKindOfClass:NSDictionary.class])over=nil;
        NSString *enabled=@"Nicht gefunden";
        if(hasContents(textures)){
            enabled=@"Vorhanden";
            if([over[@"useCustomTextures"] isKindOfClass:NSNumber.class])
                enabled=[over[@"useCustomTextures"] boolValue]?@"Aktiv laut SORA":@"In SORA deaktiviert";
        }
        NSString *desc=KSaveGuard(root,@[@"guard",native?@"inspect":@"inspectIsolated",base,x,y]) ?: @"Keine Daten";
        return [@[desc,enabled,hasContents(mods)?@"Vorhanden":@"Nicht gefunden",
            over.count?@"Eigene Einstellungen":@"Standard",textures,mods,join(base,@"states"),
            join(join(root,@"NativeBackups"),x)] componentsJoinedByString:@"\t"];
    }
    return nil;
}
