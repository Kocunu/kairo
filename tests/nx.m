#import <Foundation/Foundation.h>
#import <sys/file.h>
#import <unistd.h>
#import <assert.h>

extern NSString *KNX(NSString *,NSArray *);
void KProgress(NSString *message){assert(message.length);}

static NSString *at(NSString *folder,NSString *path){
    return [folder stringByAppendingPathComponent:path];
}
static void put(NSString *path,NSString *value){
    assert([NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent
                                  withIntermediateDirectories:YES attributes:nil error:nil]);
    assert([value writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
}
// This executable doubles as a launcher fixture with a custom REN namespace.
static int child(void){
    NSDictionary *env=NSProcessInfo.processInfo.environment;
    NSString *base=env[@"HOME"];
    if(!base.length||![base.lastPathComponent hasPrefix:@"Kairo-Test-"])return 2;
    NSString *save=at(base,@"Library/Application Support/REN Test/0100000000000001/save");
    assert([env[@"DM_SAVE"] isEqual:save]);
    assert([env[@"DM_SAVE_SYNC"] isEqual:@"0"]);
    assert([env[@"DM_USER"] isEqual:@"1"]);
    assert([env[@"CFFIXED_USER_HOME"] isEqual:base]);
    if([NSFileManager.defaultManager fileExistsAtPath:at(base,@"cancel")])return 0;
    BOOL crashed=[NSFileManager.defaultManager fileExistsAtPath:at(base,@"crash")];
    NSString *first=@"{\"schema\":1,\"ev\":\"start\",\"t\":123,\"title_id\":\"0100000000000001\",\"pid\":501}\n";
    NSString *last=[NSString stringWithFormat:@"{\"schema\":1,\"ev\":\"end\",\"t\":146,\"pid\":501,\"outcome\":\"%@\"}\n",crashed?@"crash":@"quit"];
    put(env[@"DM_EVENTS"],[first stringByAppendingString:last]);
    return crashed?9:0;
}
static NSArray *scan(NSString *root){
    NSString *result=KNX(root,@[@"nx",@"scan"]);
    assert(result.length);
    return [result componentsSeparatedByString:@"\n"];
}
int main(int argc,char **argv){@autoreleasepool{
    if(argc==2&&!strcmp(argv[1],"--no-launcher"))return child();
    // Literal interpreted by the fixture's front-end protocol.
    static const char *volatile pattern="%s/Library/Application Support/REN Test/%s";
    assert(strlen(pattern)>1);
    NSFileManager *fm=NSFileManager.defaultManager;
    char *tmp=strdup(at(NSTemporaryDirectory(),@"Kairo-Test-XXXXXX").fileSystemRepresentation);
    assert(mkdtemp(tmp));NSString *root=@(tmp).stringByResolvingSymlinksInPath;free(tmp);
    assert(!setenv("KAIRO_TEST_ROOT",root.fileSystemRepresentation,1));
    // Never fall back to the real catalog if Foundation cached the environment.
    if(![NSProcessInfo.processInfo.environment[@"KAIRO_TEST_ROOT"] isEqual:root]){
        assert([fm removeItemAtPath:root error:nil]);
        return 2;
    }
    NSString *apps=at(root,@"Applications");
    NSString *app=at(apps,@"Fixture '$(noop)'.app");
    NSString *contents=at(app,@"Contents");
    NSString *launcher=at(contents,@"MacOS/nxnative");
    NSString *host=at(contents,@"MacOS/dmhost");
    NSString *module=at(contents,@"Resources/dm/test.bin");
    put(module,@"fixture");
    put(at(contents,@"Resources/romfs.img"),@"fixture");
    assert([fm createDirectoryAtPath:launcher.stringByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]);
    for(NSString *path in @[launcher,host])assert([fm copyItemAtPath:@(argv[0]) toPath:path error:nil]);
    NSMutableDictionary *info=[@{@"CFBundleName":@"REN – Just Test",@"CFBundleIdentifier":@"org.example.synthetic",
        @"CFBundleExecutable":@"nxnative",@"CFBundlePackageType":@"APPL",@"CFBundleShortVersionString":@"1.0",
        @"DMTitleID":@"0100000000000001",@"DMModuleFiles":@[@"test.bin"],@"RENVersion":@"0.1"} mutableCopy];
    NSString *plist=at(contents,@"Info.plist");
    assert([info writeToFile:plist atomically:YES]);
    assert(!symlink(app.fileSystemRepresentation,at(apps,@"Alias.app").fileSystemRepresentation));
    assert(scan(root).count==1);
    NSArray *fields=[scan(root)[0] componentsSeparatedByString:@"\t"];
    assert(fields.count==13 && [fields[1] isEqual:@"Just Test"] && [fields[7] isEqual:@"1"]);
    assert([fields[11] isEqual:@"0"] && [fields[12] length]==64);
    NSString *key=fields[0],*save=fields[6],*lock=[save stringByAppendingString:@".lock"];
    assert([save isEqual:at(root,@"Library/Application Support/REN Test/0100000000000001/save")]);
    assert([KNX(root,@[@"nx",@"idle",key]) isEqual:@"1"]);
    put(at(save,@"profile/slot"),@"progress");
    put(lock,@"");
    int fd=open(lock.fileSystemRepresentation,O_RDONLY);
    assert(fd>=0&&!flock(fd,LOCK_EX|LOCK_NB));
    assert([KNX(root,@[@"nx",@"idle",key]) isEqual:@"0"]);
    assert(![KNX(root,@[@"nx",@"launch",key]) containsString:@"\t"]);
    close(fd);
    assert([KNX(root,@[@"nx",@"launch",key]) isEqual:@"23\t0"]);
    put(at(root,@"crash"),@"");
    assert([KNX(root,@[@"nx",@"launch",key]) isEqual:@"23\t9"]);
    put(at(root,@"cancel"),@"");
    assert(![KNX(root,@[@"nx",@"launch",key]) containsString:@"\t"]);
    assert([[NSString stringWithContentsOfFile:at(save,@"profile/slot") encoding:NSUTF8StringEncoding error:nil] isEqual:@"progress"]);
    NSString *second=at(apps,@"Duplicate.app");
    assert([fm copyItemAtPath:app toPath:second error:nil]);
    assert(scan(root).count==2);
    for(NSString *line in scan(root))assert([[line componentsSeparatedByString:@"\t"][12] isEqual:fields[12]]);
    assert([fm removeItemAtPath:second error:nil]);
    NSString *override=at(save.stringByDeletingLastPathComponent,@"env.txt");
    put(override,@"DM_SAVE=/tmp/ignored\n");
    assert(![[scan(root)[0] componentsSeparatedByString:@"\t"][6] length]);
    assert([fm removeItemAtPath:override error:nil]);
    put(at([save stringByAppendingString:@"_user2"],@"slot"),@"other account");
    assert([KNX(root,@[@"nx",@"idle",key]) isEqual:@"0"]);
    assert([fm removeItemAtPath:module error:nil]);
    assert([[scan(root)[0] componentsSeparatedByString:@"\t"][7] isEqual:@"0"]);
    info[@"DMTitleID"]=@"../../invalid";
    assert([info writeToFile:plist atomically:YES]);
    assert(!KNX(root,@[@"nx",@"resolve",key]));
    assert(![KNX(root,@[@"nx",@"scan"]) length]);
    assert([fm removeItemAtPath:root error:nil]);
    NSLog(@"NXNative fixture PASS");
    return 0;
}}
