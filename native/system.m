#import <AppKit/AppKit.h>
#import <sys/stat.h>
#import "cloud.h"
extern BOOL KSafePath(NSString *);
#define FM NSFileManager.defaultManager
static NSString *join(NSString *a,NSString *b){return [a stringByAppendingPathComponent:b];}
static BOOL directory(NSString *p) {
    BOOL dir=NO;
    return p.isAbsolutePath && KSafePath(p) && [FM fileExistsAtPath:p isDirectory:&dir] && dir;
}
// Capacity accounting is requested by a foreground action, never a timer.
// Do not hydrate cloud contents or follow symlinks for accounting.
static uint64_t bytes(NSString *base,BOOL *partial) {
    if(!directory(base))return 0;
    NSArray *keys=@[NSURLIsSymbolicLinkKey,NSURLIsRegularFileKey,NSURLFileSizeKey];
    NSDirectoryEnumerator *walk=[FM enumeratorAtURL:[NSURL fileURLWithPath:base] includingPropertiesForKeys:keys options:0 errorHandler:^BOOL(NSURL *url,NSError *error){ (void)url; (void)error; *partial=YES; return YES; }];
    uint64_t count=0;
    for(NSURL *file in walk) @autoreleasepool {
        NSDictionary *v=[file resourceValuesForKeys:keys error:nil];
        if(!v){*partial=YES;continue;}
        if([v[NSURLIsSymbolicLinkKey] boolValue])continue;
        if([v[NSURLIsRegularFileKey] boolValue])count+=[v[NSURLFileSizeKey] unsignedLongLongValue];
    }
    return count;
}
static NSString *usage(NSString *root,NSString *folder){
    NSString *cache=NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"]?join(root,@"Cache"):join(NSHomeDirectory(),@"Library/Caches/Kairo");
    BOOL partial=NO;
    uint64_t games=bytes(join(cache,@"Games"),&partial);
    uint64_t all=bytes(cache,&partial);
    uint64_t archive=bytes(join(root,@"NativeBackups"),&partial)+bytes(join(root,@"Versions"),&partial)+bytes(join(root,@"Vault"),&partial);
    uint64_t art=bytes(join(root,@"NXIcons"),&partial)+bytes(join(root,@"Artwork"),&partial)+bytes(join(root,@"Catalog"),&partial);
    uint64_t sizes[]={games,bytes(join(root,@"Sessions"),&partial),archive,bytes(join(root,@"Packs"),&partial),art,all>games?all-games:0};
    uint64_t total=0;
    for(int i=0;i<6;i++)total+=sizes[i];
    NSMutableArray *out=[NSMutableArray array];
    for(int i=0;i<6;i++){
        [out addObject:sizes[i]?[NSByteCountFormatter stringFromByteCount:sizes[i] countStyle:NSByteCountFormatterCountStyleFile]:@"0 B"];
        [out addObject:@(total?(long long)((double)sizes[i]/total*10000):0).stringValue];
    }
    [out addObject:[NSByteCountFormatter stringFromByteCount:total countStyle:NSByteCountFormatterCountStyleFile]];
    [out addObject:folder.length?[NSByteCountFormatter stringFromByteCount:bytes(join(folder,@"Games"),&partial) countStyle:NSByteCountFormatterCountStyleFile]:@"–"];
    [out addObject:NSProcessInfo.processInfo.hostName];
    [out addObject:NSProcessInfo.processInfo.operatingSystemVersionString];
    [out addObject:partial?@"Teilweise erfasst":@"Dateigrößen"];
    return [out componentsJoinedByString:@"\t"];
}
NSString *KSystem(NSString *root,NSArray<NSString*> *parts){
    NSString *op=parts[0],*a=parts.count>1?parts[1]:@"",*b=parts.count>2?parts[2]:@"";
    // A display hint only. Loading a game always uses the coordinated
    // storage path and recomputes integrity before launching.
    if([op isEqual:@"system"] && [a isEqual:@"hint"]){
        struct stat st;
        if(!b.isAbsolutePath || lstat(b.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode))return @"";
        if((st.st_flags & SF_DATALESS) || [b containsString:@"/Library/Mobile Documents/"] || [b containsString:@"/Library/CloudStorage/"])
            return KStatus(b);
        return @"Lokal gespeichert";
    }
    if([a isEqual:@"online"])return NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"]?@"0":@"1";
    if([op isEqual:@"system"] && [a isEqual:@"usage"])return usage(root,b);
    if([op isEqual:@"system"] && [a isEqual:@"legacy"]) {
        if(!KSafePath(b))return @"Profilordner prüfen";
        NSString *old=join(b,@"Game.sav"),*dir=join(b,@"Saves"),*dest=join(dir,@"Game.sav");
        if(!KSafePath(dir)||!KSafePath(dest))return @"Speicherpfad prüfen";
        if(![FM createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil])return @"Speicherordner gesperrt";
        if([FM fileExistsAtPath:old] && ![FM fileExistsAtPath:dest]){
            if(!KSafePath(old))return @"Alte Sicherung prüfen";
            NSString *digest=KSHA256(old);
            if(!digest.length || KStage(old,dest,digest))return @"mGBA-Sicherung nicht kopiert";
        }
        return @"";
    }
    if([op isEqual:@"idle"]){
        if(!a.isAbsolutePath)return @"0";
        for(NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications)
            if([app.executableURL.path.stringByResolvingSymlinksInPath isEqual:a.stringByResolvingSymlinksInPath])return @"0";
        return @"1";
    }
    if([op isEqual:@"overlap"]){
        NSString *first=[a.stringByResolvingSymlinksInPath.lowercaseString stringByAppendingString:@"/"];
        NSString *second=[b.stringByResolvingSymlinksInPath.lowercaseString stringByAppendingString:@"/"];
        return [first hasPrefix:second]||[second hasPrefix:first]?@"1":@"0";
    }
    if([op isEqual:@"dedicated"]){
        NSString *path=a.lowercaseString;
        if(![@[@"save",@"saves",@"saved games",@"savedata",@"savegames",@"spielstände"] containsObject:path.lastPathComponent])return @"0";
        for(NSString *component in path.pathComponents)
            if([component hasSuffix:@".app"] || [@[@"sora",@"ren",@"nxnative",@"mobile documents",@"cloudstorage",@"sdmc"] containsObject:component])return @"0";
        if([path hasPrefix:@"/system/"] || [path hasPrefix:@"/library/"] || [path hasPrefix:@"/applications/"])return @"0";
        if(![path isEqual:a.stringByStandardizingPath.lowercaseString])return @"0";
        for(NSString *leaf in [FM contentsOfDirectoryAtPath:a error:nil]){
            if([@[@"plist",@"ini",@"cfg",@"app",@"exe",@"dylib",@"3ds",@"gba"] containsObject:leaf.pathExtension.lowercaseString])return @"0";
        }
        if(!directory(a)||a.pathComponents.count<5 || [a hasSuffix:@".app"])return @"0";
        for(NSString *other in @[root,NSHomeDirectory(),join(NSHomeDirectory(),@"Library/Application Support")])
            if([other.lowercaseString hasPrefix:a.lowercaseString] || [a.lowercaseString hasPrefix:root.lowercaseString])return @"0";
        return @"1";
    }
    if([op isEqual:@"appVersion"]){
        NSBundle *bundle=[NSBundle bundleWithPath:a.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent];
        return [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]?:@"";
    }
    if([op isEqual:@"versionKey"]){
        if(!a.length||!b.length)return @"";
        NSCharacterSet *set=[NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz.+-"];
        return [[[a stringByAppendingFormat:@"-%@",b] componentsSeparatedByCharactersInSet:set.invertedSet] componentsJoinedByString:@"_"];
    }
    return @"";
}
