#import "../native/cloud.h"
#import <AppKit/AppKit.h>
#include <assert.h>

extern NSString *KShare(NSString *,NSArray *);
#define FM NSFileManager.defaultManager
static NSString *game,*root,*cloud;
static NSString *join(NSString *a,NSString *b){return [a stringByAppendingPathComponent:b];}
static void mkdirs(NSString *p){
    assert([FM createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:nil]);
}
static NSString *call(NSString *device,NSString *op,NSString *kind,NSString *value){
    return KShare(join(root,device),@[@"share",op,cloud,game,device,kind,value]);
}
static NSString *records(NSString *category){
    return join(join(join(join(join(cloud,@"Games"),game),@"Library"),category),@"Records");
}
static NSArray *files(NSString *dir){
    return [FM contentsOfDirectoryAtPath:dir error:nil];
}
static void textTest(void){
    assert(!call(@"A",@"peek",@"title",@"").length);
    assert(![FM fileExistsAtPath:records(@"title")]);
    assert([call(@"A",@"push",@"title",@"First") isEqual:@"Lokal gespeichert"]);
    assert([call(@"A",@"push",@"title",@"First") isEqual:@"Lokal gespeichert"]);
    assert(files(records(@"title")).count==1);
    assert([call(@"B",@"peek",@"title",@"") isEqual:@"Lokal gespeichert\tFirst"]);
    assert([call(@"B",@"push",@"title",@"Other") containsString:@"Abweichende"]);
    assert(!call(@"B",@"accept",@"title",@"First"));
    assert([call(@"B",@"push",@"title",@"Second") isEqual:@"Lokal gespeichert"]);
    assert([call(@"A",@"push",@"title",@"Stale") containsString:@"Abweichende"]);
    assert(call(@"A",@"accept",@"title",@"First").length);
    assert([call(@"A",@"peek",@"title",@"") hasSuffix:@"\tSecond"]);
    assert(!call(@"A",@"accept",@"title",@"Second"));
    assert([call(@"A",@"push",@"title",@"Third") isEqual:@"Lokal gespeichert"]);
    assert(files(records(@"title")).count==3);
    assert([call(@"B",@"push",@"seconds",@"0") isEqual:@"Lokal gespeichert"]);
    assert([call(@"A",@"peek",@"seconds",@"") hasSuffix:@"\t0"]);
    for(NSString *bad in @[@"0.4",@"00",@"-1",@"9223372036854775808",@"invalid"])
        assert(![call(@"B",@"push",@"seconds",bad) isEqual:@"Lokal gespeichert"]);
    for(NSString *bad in @[@"",@"file:///a",@"C:/User/foo",@"prefix:/Users/private/file",@"/private/x",@"\tvalue",@"a\nb",@"~/private/x",@"C:\\User\\foo"])
        assert(![call(@"A",@"push",@"title",bad) isEqual:@"Lokal gespeichert"]);
    assert([call(@"A",@"push",@"favorite",@"1") isEqual:@"Lokal gespeichert"]);
    assert([call(@"A",@"push",@"favorite",@"0") isEqual:@"Lokal gespeichert"]);
    assert(files(records(@"favorite")).count==2);
    assert([call(@"A",@"push",@"title",@"Fourth") isEqual:@"Lokal gespeichert"]);
    for(NSString *name in files(records(@"title"))){
        NSString *record=join(records(@"title"),name);
        assert(![[NSString stringWithContentsOfFile:record encoding:NSUTF8StringEncoding error:nil] containsString:root]);
    }
}
static void artTest(void){
    NSString *dir=join(root,@"A/Artwork"); mkdirs(dir);
    NSString *image=join(dir,@"sample.png");
    NSBitmapImageRep *bitmap=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:32 pixelsHigh:48 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    memset(bitmap.bitmapData,0xff,bitmap.bytesPerRow*48);
    NSMutableData *source=[[bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}] mutableCopy];
    [source appendData:[@"SENSITIVE-SENTINEL" dataUsingEncoding:NSUTF8StringEncoding]];
    assert([source writeToFile:image atomically:YES]);
    assert([call(@"A",@"push",@"cover",image) isEqual:@"Lokal gespeichert"]);
    NSString *reply=call(@"B",@"peek",@"cover",@"");
    assert([reply hasPrefix:@"Lokal gespeichert\t"]);
    NSString *value=[reply componentsSeparatedByString:@"\t"].lastObject;
    assert([value hasPrefix:join(root,@"B/Artwork/Shared/")] && [FM fileExistsAtPath:value]);
    assert(!call(@"B",@"accept",@"cover",value));
    NSString *images=join(records(@"cover").stringByDeletingLastPathComponent,@"Images");
    assert(files(images).count==1);
    NSString *remote=join(images,files(images).firstObject);
    NSData *clean=[NSData dataWithContentsOfFile:remote];
    assert([clean rangeOfData:[@"SENSITIVE-SENTINEL" dataUsingEncoding:NSUTF8StringEncoding]
        options:0 range:NSMakeRange(0,clean.length)].location==NSNotFound);
    assert(![call(@"A",@"push",@"hero",value) isEqual:@"Lokal gespeichert"]);
    NSString *alias=join(dir,@"alias.jpg");
    assert([FM createSymbolicLinkAtPath:alias withDestinationPath:image error:nil]);
    assert(![call(@"A",@"push",@"hero",alias) isEqual:@"Lokal gespeichert"]);
    assert([@"bad" writeToFile:remote atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    assert(![call(@"B",@"peek",@"cover",@"") containsString:@"\t"]);
}
static void missingAncestor(void) {
    NSString *dir=records(@"favorite");
    NSString *original=nil;
    for(NSString *file in files(dir)){
        NSString *path=join(dir,file);
        NSDictionary *record=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:path] options:0 error:nil];
        if([record[@"parent"] isEqual:@"-"])original=path;
    }
    NSString *away=join(root,@"offline");
    assert(original && [FM moveItemAtPath:original toPath:away error:nil]);
    assert([call(@"B",@"peek",@"favorite",@"") containsString:@"unvollständig"]);
    assert([call(@"A",@"push",@"favorite",@"1") containsString:@"unvollständig"]);
    assert([FM moveItemAtPath:away toPath:original error:nil]);
    assert([call(@"B",@"peek",@"favorite",@"") hasSuffix:@"\t0"]);
}
static void forks(void) {
    NSString *main=cloud;
    cloud=join(root,@"Other"); mkdirs(cloud);
    assert([call(@"B",@"push",@"title",@"Concurrent") isEqual:@"Lokal gespeichert"]);
    NSString *other=records(@"title");
    cloud=main;
    NSString *name=files(other).firstObject;
    assert([FM copyItemAtPath:join(other,name) toPath:join(records(@"title"),name) error:nil]);
    assert([call(@"B",@"peek",@"title",@"") containsString:@"konflikt"]);
    assert([call(@"A",@"push",@"title",@"Bad") containsString:@"konflikt"]);
    NSString *record=join(records(@"seconds"),files(records(@"seconds")).firstObject);
    assert([@"bad" writeToFile:record atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    assert(![call(@"A",@"peek",@"seconds",@"") containsString:@"\t"]);
}
int main(void){
    @autoreleasepool {
        root=join(NSTemporaryDirectory(),[@"Kairo-Test-" stringByAppendingString:NSUUID.UUID.UUIDString]);
        cloud=join(root,@"Shared");
        game=[@"a" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0];
        mkdirs(cloud);mkdirs(join(root,@"A"));mkdirs(join(root,@"B"));
        textTest(); artTest(); missingAncestor(); forks();
        assert([FM removeItemAtPath:root error:nil]);
        NSLog(@"Scoped library sharing PASS");
    }
}
