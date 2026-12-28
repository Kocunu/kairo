#import <Foundation/Foundation.h>
#include <assert.h>

extern NSString *KSwitchArt(NSString *,NSArray *);

#ifndef KAIRO_LIVE_CATALOG
static NSString *const titleID=@"01000000000aa000";
static NSString *const filename=@"0123456789abcdef0123456789abcdef";
static NSUInteger requests;
static NSDictionary *reply;
NSData *KSwitchJSON(NSString *url) {
    ++requests;
    assert([url isEqual:@"https://search.nintendo-europe.com/de/select?q=application_id_s:01000000000aa000&fq=type:GAME&rows=10&wt=json"]);
    return reply ? [NSJSONSerialization dataWithJSONObject:reply options:0 error:nil] : nil;
}
NSString *KSwitchImage(NSString *dir,NSString *url) {
    assert([url isEqual:@"https://www.nintendo.com/eu/media/images/test.jpg"]);
    NSString *path=[dir stringByAppendingPathComponent:filename];
    assert([@"fixture" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    return filename;
}
static NSArray *request(NSString *root,NSString *op) {
    NSString *result=KSwitchArt(root,@[@"switchArt",op,titleID.uppercaseString,@"Private title"]);
    return [result componentsSeparatedByString:@"\t"];
}
int main(void) {
    @autoreleasepool {
        NSFileManager *fm=NSFileManager.defaultManager;
        NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        assert([fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:nil]);
        assert(!request(root,@"info"));
        assert(!KSwitchArt(root,(@[@"switchArt",@"fetch",@"../../etc/passwd",@""])));
        assert(!KSwitchArt(root,(@[@"switchArt",@"fetch",@"0004000000000000",@""])));
        assert(requests==0);
        NSMutableDictionary *doc=[@{@"title":@"Sample\nGame",@"application_id_s":@"04000000000aa000",
            @"pretty_game_categories_txt":@[@"Puzzle",@"Arcade"],@"publisher":@"Demo",
            @"date_from":@"2026-03-05T00:00:00Z",@"image_url_sq_s":@"https://www.nintendo.com/eu/media/images/test_image500w.jpg",
            @"url":@"/de-de/Spiele/Nintendo-Switch-Spiele/Sample.html",@"image_url_h2x1_s":@"https://example.org/private"} mutableCopy];
        reply=@{@"response":@{@"numFound":@1,@"docs":@[doc]}};
        assert(!request(root,@"fetch"));
        doc[@"application_id_s"]=titleID;
        reply=@{@"response":@{@"numFound":@2,@"docs":@[doc]}};
        assert(!request(root,@"fetch"));
        reply=@{@"response":@{@"numFound":@1,@"docs":@[doc]}};
        doc[@"url"]=@"/de-de/Spiele/Nintendo-3DS-Spiele/Sample.html";
        assert(!request(root,@"fetch"));
        doc[@"url"]=@"/de-de/Spiele/Nintendo-Switch-Spiele/Sample.html";
        NSArray *record=request(root,@"fetch");
        assert(record.count==11 && [record[0] isEqual:@"Sample Game"] && [record[1] hasSuffix:filename]);
        assert([record[2] isEqual:@""] && [record[3] isEqual:@""] && [record[6] isEqual:@"2026-03-05"]);
        assert([record[8] isEqual:@"Nintendo Switch"] && [record[9] isEqual:@"Demo"]);
        assert([request(root,@"info") isEqual:record] && requests==4);
        reply=nil;
        assert([request(root,@"fetch") isEqual:record]);
        assert([fm removeItemAtPath:record[1] error:nil]);
        assert([fm createSymbolicLinkAtPath:record[1] withDestinationPath:@"/etc/hosts" error:nil]);
        assert([request(root,@"info")[1] isEqual:@""]);
        NSString *cache=[root stringByAppendingPathComponent:@"Catalog/Switch"];
        assert([fm removeItemAtPath:cache error:nil]);
        assert([fm createSymbolicLinkAtPath:cache withDestinationPath:root error:nil]);
        assert(!request(root,@"fetch") && requests==5);
        assert([fm removeItemAtPath:root error:nil]);
        puts("Switch catalog tests passed");
    }
}
#else
int main(int argc,char **argv) {
    @autoreleasepool {
        if(argc<3 || ![[@(argv[1]) lastPathComponent] hasPrefix:@"Kairo-Test-"])return 2;
        for(int i=2;i<argc;i++){
            NSString *row=KSwitchArt(@(argv[1]),@[@"switchArt",@"fetch",@(argv[i]),@""]);
            if (!row.length) return 1;
            puts(row.UTF8String);
        }
    }
}
#endif
