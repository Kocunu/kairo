#import <Foundation/Foundation.h>
#include <assert.h>

extern NSString *KPacks(NSString *,NSArray<NSString*> *);
#define FM NSFileManager.defaultManager
#define PATH(a,b) [(a) stringByAppendingPathComponent:(b)]
#define CALL(op,arg) KPacks(root,@[@"packs",op,game,tid,arg])
static void create(NSString *file,NSData *contents) {
    assert([FM createDirectoryAtPath:file.stringByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]);
    assert([contents writeToFile:file options:NSDataWritingWithoutOverwriting error:nil]);
}
static NSData *str(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }
static void check(NSString *error) { if (error) NSLog(@"%@",error); assert(!error); }
int main(int argc, const char **argv) {
 @autoreleasepool {
    NSString *base=PATH(NSTemporaryDirectory(),NSUUID.UUID.UUIDString);
    NSString *root=PATH(base,@"Kairo-Test");
    NSString *game=[@"" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0];
    NSString *tid=@"000400000009c000";
    NSString *sora=PATH(PATH(PATH(root,@"Sessions"),game),@"load");
    NSString *on=PATH(sora,@"textures/000400000009C000");
    NSString *off=PATH(PATH(PATH(root,@"Packs"),game),@"textures");
    NSString *folder=PATH(base,@"Fixture");
    NSString *source=PATH(folder,@"art/tex1_16x16_0123456789ABCDEF_0.png");
    NSData *image=[[NSData alloc] initWithBase64EncodedString:@"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=" options:0];
    create(source,image);
    create(PATH(folder,@"pack.json"),str(@"{\"version\":\"1.2\",\"options\":{\"flip_png_files\":true,\"skip_mipmap\":false,\"use_new_hash\":true}}"));
    assert(CALL(@"importPack",@"/"));
    assert(KPacks(root,(@[@"packs",@"importPack",@"..",tid,folder])));
    NSString *wrong=PATH(base,@"0004000000000001");
    assert([FM copyItemAtPath:folder toPath:wrong error:nil]);
    assert(CALL(@"importPack",wrong));
    NSString *link=PATH(base,@"Link");
    assert([FM createSymbolicLinkAtPath:link withDestinationPath:folder error:nil]);
    assert(CALL(@"importPack",link));
    NSString *malicious=PATH(base,@"Malformed");
    create(PATH(malicious,@"pack.json"),str(@"{}"));
    assert(CALL(@"importPack",malicious));
    NSString *nested=PATH(folder,@"nested-link");
    assert([FM createSymbolicLinkAtPath:nested withDestinationPath:base error:nil]);
    assert(CALL(@"importPack",folder));
    assert([FM removeItemAtPath:nested error:nil]);
    check(CALL(@"importPack",folder));
    assert(CALL(@"importPack",folder));
    assert([CALL(@"inspect",@"") hasPrefix:@"Fixture\t1.2\t"]);
    check(CALL(@"enablePack",@""));
    check(CALL(@"prepare",@""));
    assert([FM fileExistsAtPath:on] && ![FM fileExistsAtPath:off]);
    NSString *target=PATH(on,@"art/tex1_16x16_0123456789ABCDEF_0.png");
    assert([[NSData dataWithContentsOfFile:target] isEqual:image]);
    NSString *marker=PATH(on,@".kairo-pack");
    NSData *original=[NSData dataWithContentsOfFile:marker];
    assert([str(@"{}") writeToFile:marker atomically:YES]);
    assert(CALL(@"prepare",@""));
    assert([original writeToFile:marker atomically:YES]);
    check(CALL(@"prepare",@""));
    assert([FM createSymbolicLinkAtPath:PATH(on,@"escaped") withDestinationPath:base error:nil]);
    assert(CALL(@"prepare",@""));
    check(CALL(@"disablePack",@""));
    assert(![FM fileExistsAtPath:on] && [FM fileExistsAtPath:off]);
    assert(CALL(@"enablePack",@""));
    check(CALL(@"removePack",@""));
    assert(![FM fileExistsAtPath:off]);
    assert([[NSData dataWithContentsOfFile:source] isEqual:image]);
    NSString *external=PATH(on,@"original.dat");
    create(external,str(@"unchanged"));
    assert(CALL(@"importPack",folder));
    assert(CALL(@"removePack",@""));
    assert([[NSData dataWithContentsOfFile:external] isEqual:str(@"unchanged")]);
    NSString *mods=PATH(base,@"Mod");
    create(PATH(mods,@"romfs/synthetic.bin"),str(@"test"));
    check(CALL(@"importMod",mods));
    check(CALL(@"enableMod",@""));
    check(CALL(@"prepare",@""));
    assert([FM fileExistsAtPath:PATH(sora,@"mods/000400000009C000/romfs/synthetic.bin")]);
    check(CALL(@"disableMod",@""));
    check(CALL(@"removeMod",@""));
    if (argc==2) {
        root=PATH(base,@"Kairo-Test-Local");
        NSString *real=[NSString stringWithUTF8String:argv[1]];
        double start=NSProcessInfo.processInfo.systemUptime;
        check(CALL(@"importPack",real));
        double imported=NSProcessInfo.processInfo.systemUptime;
        check(CALL(@"enablePack",@""));
        check(CALL(@"prepare",@""));
        NSLog(@"Local texture test %@ • import %.2fs • enable and prepare %.2fs",
              CALL(@"inspect",@""),imported-start,NSProcessInfo.processInfo.systemUptime-imported);
        check(CALL(@"disablePack",@""));
        check(CALL(@"removePack",@""));
    }
    assert([FM removeItemAtPath:base error:nil]);
    NSLog(@"Packs PASS");
 }
}
