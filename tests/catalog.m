#import "../native/catalog.h"
#import <assert.h>

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc==5 && !strcmp(argv[1],"--fetch")) {
            NSString *root=@(argv[2]),*tid=@(argv[3]);
            NSLog(@"%@", KCatalog(root,tid,@"fetch",@(argv[4])));
            NSString *info=KCatalog(root,tid,@"info",@"");
            printf("%s\n",info.UTF8String);
            return [info componentsSeparatedByString:@"\t"].count==13?0:1;
        }
        NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *tid=@"0004000000abcdef";
        assert(!KCatalog(root,tid,@"info",@"").length);
        assert(!KCatalog(root,@"../escape", @"fetch",@"/").length);
        assert([KCatalog(root,tid,@"fetch",@"/dev/null") isEqual:@"Kein eindeutiger Produktcode"]);
        assert(![NSFileManager.defaultManager fileExistsAtPath:root]);
        NSFileManager *fm=NSFileManager.defaultManager;
        NSString *dir=[[root stringByAppendingPathComponent:@"Catalog"] stringByAppendingPathComponent:tid];
        assert([fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *rom=[root stringByAppendingPathComponent:@"fixture.3ds"];
        unsigned char bytes[512]={0};
        memcpy(bytes+0x100,"NCCH",4);
        memcpy(bytes+0x150,"CTR-P-ABCE",10);
        assert([[NSData dataWithBytes:bytes length:sizeof bytes] writeToFile:rom atomically:YES]);
        assert([KCatalog(root,tid,@"fetch",rom) isEqual:@"Kein eindeutiger Produktcode"]);
        NSString *cache=[dir stringByAppendingPathComponent:@"index.json"];
        NSString *name=@"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
        NSString *image=[dir stringByAppendingPathComponent:name];
        assert([@"cache" writeToFile:image atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        NSDictionary *record=@{@"title":@"A\tB\nC",@"covers":@[@"../bad",name],@"year":@"2026"};
        NSData *manifest=[NSJSONSerialization dataWithJSONObject:record options:0 error:NULL];
        assert([manifest writeToFile:cache atomically:YES]);
        NSArray *fields=[KCatalog(root,tid,@"info",@"") componentsSeparatedByString:@"\t"];
        assert(fields.count==13 && [fields[0] isEqual:@"A B C"] && [fields[7] isEqual:image]);
        assert([KCatalog(root,tid,@"covers",@"") isEqual:image]);
        assert([KCatalog(root,tid,@"fetch",@"") isEqual:@"Metadaten im Cache"]);
        NSString *art=[root stringByAppendingPathComponent:@"Artwork"];
        assert([fm createDirectoryAtPath:art withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *choice=[art stringByAppendingPathComponent:@"choice.image"];
        assert([fm copyItemAtPath:image toPath:choice error:NULL]);
        assert([KCatalog(root,tid,@"selected",choice) isEqual:image]);
        assert(!KCatalog(root,tid,@"selected",image).length);
        assert([@"other" writeToFile:choice atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        assert(!KCatalog(root,tid,@"selected",choice).length);
        assert([fm removeItemAtPath:choice error:NULL]);
        assert([fm createSymbolicLinkAtPath:choice withDestinationPath:image error:NULL]);
        assert(!KCatalog(root,tid,@"selected",choice).length);
        assert([fm removeItemAtPath:image error:NULL]);
        assert([fm createSymbolicLinkAtPath:image withDestinationPath:rom error:NULL]);
        assert(!KCatalog(root,tid,@"covers",@"").length);
        assert([[NSData data] writeToFile:cache atomically:YES]);
        assert(!KCatalog(root,tid,@"info",@"").length);
        assert([fm removeItemAtPath:root error:NULL]);
        puts("Catalog tests passed");
    }
}
