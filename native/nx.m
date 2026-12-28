// macOS NXNative/REN front-end protocol. Called synchronously by the worker.
// No builder invocation. Never interpret filenames, env.txt or a manifest as commands.
#import <AppKit/AppKit.h>
#import <CommonCrypto/CommonDigest.h>
#import <ImageIO/ImageIO.h>
#import <libproc.h>
#import <pwd.h>
#import <sys/file.h>
#import <sys/stat.h>
#import <unistd.h>

extern void KProgress(NSString *);
#define FM NSFileManager.defaultManager
static NSString *join(NSString *a,NSString *b){return [a stringByAppendingPathComponent:b];}
static BOOL test(void){return NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"]!=nil;}
static NSString *home(NSString *root){return test()?root:NSHomeDirectory();}
static BOOL text(id s){return [s isKindOfClass:NSString.class] && [s length] &&
    [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound;}
static BOOL hex(NSString *s,NSUInteger n){return text(s) && s.length==n &&
    [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet].location==NSNotFound;}
static BOOL regular(NSString *p){
    struct stat s;
    return !lstat(p.fileSystemRepresentation,&s) && S_ISREG(s.st_mode);
}
static BOOL dir(NSString *p){
    struct stat s;
    return !lstat(p.fileSystemRepresentation,&s) && S_ISDIR(s.st_mode);
}
static BOOL safe(NSString *p){
    return text(p) && p.isAbsolutePath && ![p.pathComponents containsObject:@".."] &&
           [p isEqual:p.stringByResolvingSymlinksInPath];
}
static NSData *small(NSString *p){
    struct stat s;
    if(lstat(p.fileSystemRepresentation,&s)||!S_ISREG(s.st_mode)||s.st_size>8*1024*1024)return nil;
    return [NSData dataWithContentsOfFile:p];
}
static NSString *digest(NSData *data){
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,hash);
    NSMutableString *result=[NSMutableString string];
    for(size_t i=0;i<sizeof hash;i++)[result appendFormat:@"%02x",hash[i]];
    return result;
}
// Only the small executable identities enter the installation ID. Game data
// and cache contents are not read to resolve a session.
static NSString *binary(NSString *file){
    struct stat st;
    if(lstat(file.fileSystemRepresentation,&st)||!S_ISREG(st.st_mode)||st.st_size<=0||
       st.st_size>(256LL<<20)||access(file.fileSystemRepresentation,X_OK))return @"";
    NSData *data=[NSData dataWithContentsOfFile:file options:NSDataReadingMappedIfSafe error:nil];
    return data?digest(data):@"";
}
static void add(NSMutableSet *set,NSString *folder){
    if(!dir(folder))return;
    for(NSString *file in [FM contentsOfDirectoryAtPath:folder error:nil]){
        if(![file.pathExtension.lowercaseString isEqual:@"app"] || [file hasPrefix:@"."])continue;
        NSString *p=join(folder,file).stringByResolvingSymlinksInPath;
        if(text(p) && dir(p) && [p.pathExtension.lowercaseString isEqual:@"app"])[set addObject:p];
    }
}
static NSArray *candidates(NSString *root){
    NSMutableSet *set=[NSMutableSet set];
    add(set,join(home(root),@"Applications"));
    if(!test()){
        add(set,@"/Applications");
        add(set,join(home(root),@"fun/ren-local/Apps"));
        NSString *sw=join(home(root),@"Downloads/SW");
        add(set,sw);
        for(NSString *name in [FM contentsOfDirectoryAtPath:sw error:nil])
            if(![name hasPrefix:@"."] && ![name.pathExtension.lowercaseString isEqual:@"app"])add(set,join(sw,name));
        // Limit build hints to immediate local output folders. Nothing from
        // last_build.json is executed, displayed or persisted.
        NSString *base=join(home(root),@"Library/Application Support/nxnative");
        for(NSString *tid in [FM contentsOfDirectoryAtPath:base error:nil]){
            if(!hex(tid,16))continue;
            NSData *data=small(join(join(base,tid),@"last_build.json"));
            id hint=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
            if(![hint isKindOfClass:NSDictionary.class])continue;
            for(NSString *key in @[@"inputPath",@"outputPath"]){
                NSString *p=hint[key];
                if(!text(p)||!p.isAbsolutePath)continue;
                p=p.stringByResolvingSymlinksInPath;
                if(![p hasPrefix:join(home(root),@"Downloads/")] && ![p hasPrefix:join(home(root),@"fun/")])continue;
                add(set,dir(p)&&![p.pathExtension.lowercaseString isEqual:@"app"]?p:p.stringByDeletingLastPathComponent);
            }
        }
    }
    return [set.allObjects sortedArrayUsingSelector:@selector(compare:)];
}
static NSString *icon(NSString *root,NSString *resources,NSString *file){
    if(!text(file)||![file isEqual:file.lastPathComponent])return @"";
    NSString *source=join(resources,file.pathExtension.length?file:[file stringByAppendingString:@".icns"]);
    if(!safe(source)||!regular(source))return @"";
    NSData *data=small(source);
    if(!data)return @"";
    NSString *cache=join(root,@"NXIcons");
    NSString *dst=join(cache,[digest(data) stringByAppendingString:@".png"]);
    if(!safe(cache)||!safe(dst)||![FM createDirectoryAtPath:cache withIntermediateDirectories:YES attributes:nil error:nil])return @"";
    if(regular(dst))return dst;
    CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
    if(!src)return @"";
    size_t index=0,width=0;
    for(size_t i=0;i<CGImageSourceGetCount(src);i++){
        NSDictionary *props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,i,NULL));
        size_t w=[props[(__bridge id)kCGImagePropertyPixelWidth] unsignedIntegerValue];
        if(w>width){index=i;width=w;}
    }
    NSDictionary *opt=@{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge id)kCGImageSourceThumbnailMaxPixelSize:@1024};
    CGImageRef image=CGImageSourceCreateThumbnailAtIndex(src,index,(__bridge CFDictionaryRef)opt);
    CFRelease(src);
    if(!image)return @"";
    NSData *png=[[[NSBitmapImageRep alloc] initWithCGImage:image] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    CGImageRelease(image);
    return [png writeToFile:dst options:NSDataWritingWithoutOverwriting error:nil]?dst:@"";
}
static unsigned long long bytes(NSString *base,NSUInteger *count){
    unsigned long long result=0;
    for(NSString *name in [FM enumeratorAtPath:base]){
        if([name.lastPathComponent isEqual:@".DS_Store"])continue;
        struct stat st;
        if(!lstat(join(base,name).fileSystemRepresentation,&st)&&S_ISREG(st.st_mode)){
            if(st.st_size>0)(*count)++;
            result+=st.st_size;
        }
    }
    return result;
}
static NSString *sizeText(unsigned long long length){
    return [NSByteCountFormatter stringFromByteCount:length countStyle:NSByteCountFormatterCountStyleFile];
}
// Launcher env has priority over the per-title and packaged files.
// Never resolve an arbitrary override as a managed restore destination.
static NSDictionary *environment(NSString *sup,NSString *dm){
    NSMutableDictionary *vars=[NSProcessInfo.processInfo.environment mutableCopy];
    for(NSString *p in @[join(sup,@"env.txt"),join(dm,@"env.txt")]){
        if(![FM fileExistsAtPath:p])continue;
        NSData *data=small(p);
        NSString *s=data?[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]:nil;
        if(!s||[s containsString:@"\0"])return nil;
        for(NSString *line in [s componentsSeparatedByString:@"\n"]){
            if([line lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>=4095)return nil;
            NSRange eq=[line rangeOfString:@"="];
            if(eq.location==NSNotFound)continue;
            NSString *key=[[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if([key hasPrefix:@"DM_"]&&!vars[key])vars[key]=[[line substringFromIndex:NSMaxRange(eq)] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        }
    }
    return vars;
}
// REN variants can compile a distinct support namespace without exposing it
// in the plist. Match the launcher's exact single-component template from
// dm/mac/launcher.c. Reject missing, ambiguous or non-REN custom templates.
static NSString *supportNamespace(NSString *launcher,BOOL ren){
    NSData *image=[NSData dataWithContentsOfFile:launcher options:NSDataReadingMappedIfSafe error:nil];
    NSData *start=[@"%s/Library/Application Support/" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *stop=[@"/%s" dataUsingEncoding:NSUTF8StringEncoding];
    NSString *found=nil;
    for(NSUInteger i=0;i<image.length;){
        NSRange prefix=[image rangeOfData:start options:0 range:NSMakeRange(i,image.length-i)];
        if(prefix.location==NSNotFound)break;
        i=NSMaxRange(prefix);
        NSRange suffix=[image rangeOfData:stop options:0 range:NSMakeRange(i,MIN((NSUInteger)96,image.length-i))];
        if(suffix.location==NSNotFound||NSMaxRange(suffix)>=image.length||((const char *)image.bytes)[NSMaxRange(suffix)]!=0)continue;
        NSString *name=[[NSString alloc] initWithData:[image subdataWithRange:NSMakeRange(i,suffix.location-i)] encoding:NSUTF8StringEncoding];
        NSCharacterSet *letters=[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 -_"];
        if(!text(name)||[name rangeOfCharacterFromSet:letters.invertedSet].location!=NSNotFound)continue;
        if(ren?!([name isEqual:@"REN"]||[name hasPrefix:@"REN "]):![name isEqual:@"nxnative"])continue;
        if(found&&![name isEqual:found])return nil;
        found=name;
    }
    return found;
}
static NSArray *inspect(NSString *root,NSString *app,BOOL detailed){
    NSString *contents=join(app,@"Contents"), *resources=join(contents,@"Resources"), *dm=join(resources,@"dm");
    NSData *info=small(join(contents,@"Info.plist"));
    id p=info?[NSPropertyListSerialization propertyListWithData:info options:0 format:nil error:nil]:nil;
    if(![p isKindOfClass:NSDictionary.class]||![p[@"CFBundleExecutable"] isEqual:@"nxnative"]||!hex(p[@"DMTitleID"],16))return nil;
    NSString *tid=[p[@"DMTitleID"] uppercaseString], *version=p[@"CFBundleShortVersionString"], *bid=p[@"CFBundleIdentifier"];
    NSString *title=p[@"CFBundleDisplayName"];
    if(!text(title))title=p[@"CFBundleName"];
    if(!text(title))title=app.lastPathComponent.stringByDeletingPathExtension;
    for(NSString *prefix in @[@"REN – ",@"REN - ",@"nxnative – "])
        if([title hasPrefix:prefix])title=[title substringFromIndex:prefix.length];
    if(!text(version))version=@"";
    if(version.length && [title hasSuffix:[@" " stringByAppendingString:version]])
        title=[title substringToIndex:title.length-version.length-1];
    if(!text(title))title=tid;
    BOOL ren=text(p[@"RENVersion"]);
    NSString *runtime=ren?[@"REN " stringByAppendingString:p[@"RENVersion"]]:@"NXNative";
    if(text(p[@"DMCommit"]))runtime=[runtime stringByAppendingFormat:@" · %@",p[@"DMCommit"]];
    NSString *launcher=join(contents,@"MacOS/nxnative"),*host=join(contents,@"MacOS/dmhost");
    NSString *lh=safe(launcher)?binary(launcher):@"", *hh=safe(host)?binary(host):@"";
    NSString *identity=[@[app,digest(info),lh,hh] componentsJoinedByString:@"\n"];
    NSString *identifier=digest([identity dataUsingEncoding:NSUTF8StringEncoding]);
    BOOL ok=text(bid)&&version.length&&lh.length&&hh.length&&safe(dm)&&[p[@"CFBundlePackageType"] isEqual:@"APPL"];
    id modules=p[@"DMModuleFiles"];
    if(![modules isKindOfClass:NSArray.class]||![modules count])ok=NO;
    else for(NSString *module in modules)
        if(!text(module)||![module isEqual:module.lastPathComponent]||!regular(join(dm,module)))ok=NO;
    BOOL rom=NO;
    for(NSString *folder in @[join(contents,@"PlugIns/GameData.bundle/Contents/Resources"),resources]){
        NSString *r=join(folder,@"romfs"), *marker=p[@"DMRomfsMarker"];
        if(regular(join(folder,@"romfs.img"))||(dir(r)&&(!text(marker)||regular(join(r,marker)))))rom=YES;
    }
    ok=ok&&rom;
    if(text(p[@"LSMinimumSystemVersion"]) &&
       [NSProcessInfo.processInfo.operatingSystemVersionString length]){
        NSOperatingSystemVersion hostVersion=NSProcessInfo.processInfo.operatingSystemVersion;
        NSString *hostString=[NSString stringWithFormat:@"%ld.%ld.%ld",(long)hostVersion.majorVersion,
                              (long)hostVersion.minorVersion,(long)hostVersion.patchVersion];
        if([hostString compare:p[@"LSMinimumSystemVersion"] options:NSNumericSearch]==NSOrderedAscending)ok=NO;
    }
    NSString *support=join(home(root),@"Library/Application Support");
    NSString *domain=lh.length?supportNamespace(launcher,ren):nil;
    NSString *sup=join(join(support,domain?:@"Unavailable"),tid), *save=join(sup,@"save");
    ok=ok&&domain!=nil;
    NSDictionary *vars=environment(sup,dm);
    NSDictionary *prefs=text(bid)?[NSUserDefaults.standardUserDefaults persistentDomainForName:bid]:nil;
    id user=vars[@"DM_USER"]?:prefs[@"account.user"];
    id sync=vars[@"DM_SAVE_SYNC"]?:prefs[@"cloudSaves.folder"];
    NSString *flag=!vars?@"unknown":(!sync||[sync isEqual:@""]||[sync isEqual:@"0"])?@"0":@"1";
    if(test()){user=@"1";flag=@"0";}
    BOOL supported=domain && vars && (!user||[user isEqual:@"1"]||[user isEqual:@""]) &&
                   (!vars[@"DM_SAVE"]||[vars[@"DM_SAVE"] isEqual:@""]||[vars[@"DM_SAVE"] isEqual:save]) &&
                   safe(save)&&(![FM fileExistsAtPath:save]||dir(save));
    for(int u=2;u<=8;u++)if([FM fileExistsAtPath:[save stringByAppendingFormat:@"_user%d",u]])supported=NO;
    NSUInteger files=0,all=0;
    unsigned long long amount=supported?bytes(save,&files):0;
    NSString *state=!supported?@"Eigenes Speicherprofil":files?[NSString stringWithFormat:@"%lu Datei%@ · %@",(unsigned long)files,files==1?@"":@"en",sizeText(amount)]:@"Noch kein Spielstand";
    NSString *picture=detailed?icon(root,resources,p[@"CFBundleIconFile"]):@"";
    NSString *size=detailed?sizeText(bytes(contents,&all)):@"";
    NSString *portable=@"";
    if(supported&&ok){
        NSString *scope=[@[@"nx-v1",domain,bid,tid,version,runtime,@"user1",lh,hh] componentsJoinedByString:@"\n"];
        portable=digest([scope dataUsingEncoding:NSUTF8StringEncoding]);
    }
    return @[identifier,title,tid,version,app,picture,supported?save:@"",ok?@"1":@"0",runtime,size,state,flag,portable];
}
static BOOL idle(NSArray *row){
    NSString *save=row[6];
    if(!save.length)return NO;
    NSString *lock=[save stringByAppendingString:@".lock"];
    int fd=open(lock.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    if(fd<0&&errno!=ENOENT)return NO;
    if(fd>=0){
        struct stat st;
        BOOL free=!fstat(fd,&st)&&S_ISREG(st.st_mode)&&!flock(fd,LOCK_EX|LOCK_NB);
        close(fd);
        if(!free)return NO;
    }
    // A Finder launch can be in settings or preflight before dmhost opens its
    // lock. Reject a running launcher or game host for the same title.
    int n=proc_listallpids(NULL,0)+256;
    NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)n*sizeof(pid_t)];
    pid_t *pids=data.mutableBytes;
    int count=proc_listallpids(pids,(int)data.length);
    if(count<=0||count>=n)return NO;
    for(int i=0;i<count;i++){
        char name[256],path[PROC_PIDPATHINFO_MAXSIZE];
        if(proc_name(pids[i],name,sizeof name)<=0||(strcmp(name,"nxnative")&&strcmp(name,"dmhost")))continue;
        if(proc_pidpath(pids[i],path,sizeof path)<=0)return NO;
        NSString *contents=@(path).stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
        NSData *bytes=small(join(contents,@"Info.plist"));
        id info=bytes?[NSPropertyListSerialization propertyListWithData:bytes options:0 format:nil error:nil]:nil;
        if(![info isKindOfClass:NSDictionary.class]||!hex(info[@"DMTitleID"],16)||[[info[@"DMTitleID"] uppercaseString] isEqual:row[2]])return NO;
    }
    return YES;
}
static NSString *session(NSString *file,NSString *tid,int code){
    NSData *events=small(file);
    NSString *s=events?[[NSString alloc] initWithData:events encoding:NSUTF8StringEncoding]:nil;
    NSNumber *pid=nil;
    double start=0,end=0;
    BOOL quit=NO;
    for(NSString *line in [s componentsSeparatedByString:@"\n"]){
        if(!line.length)continue;
        id obj=[NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if(![obj isKindOfClass:NSDictionary.class]||![obj[@"schema"] isEqual:@1]||
           ![obj[@"pid"] isKindOfClass:NSNumber.class]||![obj[@"t"] isKindOfClass:NSNumber.class])continue;
        if([obj[@"ev"] isEqual:@"start"]&&hex(obj[@"title_id"],16)&&[[obj[@"title_id"] uppercaseString] isEqual:tid]&&!pid){
            start=[obj[@"t"] doubleValue];
            pid=obj[@"pid"];
        }else if([obj[@"ev"] isEqual:@"end"]&&[pid isEqual:obj[@"pid"]]){
            end=[obj[@"t"] doubleValue];
            quit=[obj[@"outcome"] isEqual:@"quit"];
            break;
        }
    }
    if(!pid||!isfinite(start)||!isfinite(end)||start<=0||end<start||end-start>365*86400)
        return @"Spielsitzung nicht bestätigt";
    return [NSString stringWithFormat:@"%lld\t%d",llround(end-start),code?code:(quit?0:1)];
}
static NSString *launch(NSString *root,NSArray *row){
    if(![row[7] isEqual:@"1"]||![row[6] length]||!idle(row))return @"Laufzeit nicht bereit oder Spiel läuft bereits";
    NSString *events=join(root,[@".nx-session-" stringByAppendingString:NSUUID.UUID.UUIDString]);
    int fd=open(events.fileSystemRepresentation,O_WRONLY|O_EXCL|O_CREAT|O_CLOEXEC|O_NOFOLLOW,0600);
    if(fd<0)return @"Sitzungsprotokoll nicht verfügbar";
    close(fd);
    NSTask *task=[NSTask new];
    task.executableURL=[NSURL fileURLWithPath:join(row[4],@"Contents/MacOS/nxnative")];
    task.arguments=@[@"--no-launcher"];
    task.currentDirectoryURL=[NSURL fileURLWithPath:home(root) isDirectory:YES];
    NSMutableDictionary *vars=[NSProcessInfo.processInfo.environment mutableCopy];
    for(NSString *key in vars.allKeys)if([key hasPrefix:@"KAIRO_"])[vars removeObjectForKey:key];
    vars[@"DM_EVENTS"]=events;
    if(test()){
        vars[@"HOME"]=root;
        vars[@"CFFIXED_USER_HOME"]=root;
        vars[@"DM_SAVE"]=row[6];
        vars[@"DM_ROOT"]=[row[6] stringByDeletingLastPathComponent];
        vars[@"DM_TEMP"]=join(vars[@"DM_ROOT"],@"temp");
        vars[@"DM_SAVE_SYNC"]=@"0";
        vars[@"DM_USER"]=@"1";
        vars[@"DM_AUDIO_MUTE"]=@"1";
        vars[@"DM_NETWORK"]=@"off";
        vars[@"DM_MIC"]=@"0";
    }
    task.environment=vars;
    task.standardInput=task.standardOutput=task.standardError=NSFileHandle.fileHandleWithNullDevice;
    NSString *result=@"NXNative konnte nicht gestartet werden";
    if([task launchAndReturnError:nil]){
        KProgress(@"NXNative gestartet · Warte auf Spielende");
        [task waitUntilExit];
        result=session(events,row[2],task.terminationStatus);
    }
    unlink(events.fileSystemRepresentation);
    return result;
}
NSString *KNX(NSString *root,NSArray *parts){
    if(!safe(root)||parts.count<2)return nil;
    if(test()){
        struct passwd *pw=getpwuid(getuid());
        if(!pw||![root isEqual:NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"]]||
           [root.lowercaseString isEqual:[@(pw->pw_dir) lowercaseString]]||[root isEqual:@"/"])return nil;
    }
    NSString *op=parts[1];
    BOOL scan=[op isEqual:@"scan"];
    if(!scan&&(parts.count<3||!hex(parts[2],64)))return nil;
    // The Blood worker is serialized and short-lived. Cache only the path
    // hint during this command. Recompute the identity on every operation.
    static NSString *recentID,*recentPath,*recentRoot;
    BOOL hit=!scan && [recentRoot isEqual:root] && [recentID isEqual:parts[2]];
    NSMutableArray *out=[NSMutableArray array];
    NSArray *paths=hit?@[recentPath]:candidates(root);
    for(NSString *path in paths)@autoreleasepool{
        NSArray *row=inspect(root,path,scan||[op isEqual:@"resolve"]);
        if(!row)continue;
        if(scan)[out addObject:[row componentsJoinedByString:@"\t"]];
        else if([parts[2] isEqual:row[0]]){
            recentID=[row[0] copy];
            recentPath=[path copy];
            recentRoot=[root copy];
            if([op isEqual:@"resolve"])return [row componentsJoinedByString:@"\t"];
            if([op isEqual:@"idle"])return [row[7] isEqual:@"1"]&&idle(row)?@"1":@"0";
            if([op isEqual:@"launch"])return launch(root,row);
        }
    }
    if(scan)return [out componentsJoinedByString:@"\n"];
    return [op isEqual:@"launch"]?@"Installation fehlt oder wurde verändert":nil;
}
